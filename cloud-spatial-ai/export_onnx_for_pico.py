#!/usr/bin/env python3
"""Export Depth-Anything-V2-Small and YOLOv11-Det as static NHWC ONNX models
ready for Qualcomm QNN compilation (`ghcr.io/pico-developer/securemr_tool:v0`)
and on-device Hexagon NPU inference in Godot via `PicoOnDeviceAiManager`.

Both exported wrappers accept NHWC float32 inputs in [0.0, 255.0] directly so
PICO SecureMR (`RECTIFIED_VST_ACCESS_PICO` + `ASSIGNMENT_PICO` u8->fp32) feeds
frames with normalization baked into the NPU graph.
"""

from __future__ import annotations

import argparse
import inspect
import json
from pathlib import Path


def _write_custom_io_yaml(path: Path, input_name: str) -> None:
    content = (
        "Converted Model Format: QNN\n"
        "Input Tensor Configuration:\n"
        f"  - Name: {input_name}\n"
        "    Src Model Parameters:\n"
        "      DataType: float32\n"
        "      Layout: NHWC\n"
        "    Desired Model Parameters:\n"
        "      DataType: float32\n"
        "      Layout: NHWC\n"
    )
    path.write_text(content, encoding="utf-8")


def _export_onnx(module, dummy_input, onnx_path: Path, input_names: list[str], output_names: list[str], opset: int) -> None:
    import torch

    kwargs = {
        "export_params": True,
        "opset_version": opset,
        "do_constant_folding": True,
        "input_names": input_names,
        "output_names": output_names,
    }
    sig = inspect.signature(torch.onnx.export)
    if "dynamo" in sig.parameters:
        kwargs["dynamo"] = False

    torch.onnx.export(module, dummy_input, str(onnx_path), **kwargs)


def export_depth_anything_v2_small(out_dir: Path, size: int, opset: int) -> None:
    try:
        import torch
        import torch.nn as nn
        import torch.nn.functional as F
        from transformers import AutoModelForDepthEstimation
    except ImportError as exc:
        raise SystemExit(
            f"Missing dependency ({exc}). Install locally with:\n"
            "  pip install torch torchvision transformers onnx"
        ) from exc

    model_id = "depth-anything/Depth-Anything-V2-Small-hf"
    print(f"[Depth] Loading {model_id}...")
    base_model = AutoModelForDepthEstimation.from_pretrained(model_id)
    base_model.eval()

    class DepthAnythingV2NhwcWrapper(nn.Module):
        def __init__(self, backbone: nn.Module, out_size: int) -> None:
            super().__init__()
            self.backbone = backbone
            self.out_size = out_size
            self.register_buffer("mean", torch.tensor([0.485, 0.456, 0.406]).view(1, 1, 1, 3))
            self.register_buffer("std", torch.tensor([0.229, 0.224, 0.225]).view(1, 1, 1, 3))

        def forward(self, image_nhwc: torch.Tensor) -> torch.Tensor:
            x = (image_nhwc / 255.0 - self.mean) / self.std
            x = x.permute(0, 3, 1, 2).contiguous()
            out = self.backbone(pixel_values=x).predicted_depth
            if out.dim() == 3:
                out = out.unsqueeze(1)
            if out.shape[-2] != self.out_size or out.shape[-1] != self.out_size:
                out = F.interpolate(out, size=(self.out_size, self.out_size), mode="bilinear", align_corners=False)
            return out.squeeze(1)

    wrapper = DepthAnythingV2NhwcWrapper(base_model, size).eval()
    dummy = torch.zeros((1, size, size, 3), dtype=torch.float32)

    onnx_path = out_dir / "depth_anything_v2_small.onnx"
    sidecar_path = out_dir / "depth_anything_v2_small.json"
    yaml_path = out_dir / "depth_anything_v2_small_custom_io.yaml"

    print(f"[Depth] Exporting static NHWC ONNX ({size}x{size}) -> {onnx_path}")
    _export_onnx(wrapper, dummy, onnx_path, ["image"], ["depth"], opset)
    sidecar_path.write_text(
        json.dumps(
            {
                "width": size,
                "height": size,
                "input_node_name": "image",
                "output_node_name": "depth",
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    _write_custom_io_yaml(yaml_path, "image")
    print(f"[Depth] Wrote {onnx_path.name}, {sidecar_path.name}, {yaml_path.name}")


def export_yolov11_det(out_dir: Path, weights: str, opset: int) -> None:
    try:
        import torch
        import torch.nn as nn
        from ultralytics import YOLO
    except ImportError as exc:
        raise SystemExit(
            f"Missing dependency ({exc}). Install locally with:\n"
            "  pip install torch torchvision ultralytics onnx"
        ) from exc

    img_size = 640
    print(f"[YOLO] Loading {weights}...")
    yolo = YOLO(weights)
    det_model = yolo.model
    det_model.eval()

    class YoloV11NhwcWrapper(nn.Module):
        def __init__(self, inner: nn.Module) -> None:
            super().__init__()
            self.inner = inner

        def forward(self, images_nhwc: torch.Tensor) -> torch.Tensor:
            x = (images_nhwc / 255.0).permute(0, 3, 1, 2).contiguous()
            raw = self.inner(x)
            preds = raw[0] if isinstance(raw, (tuple, list)) else raw
            # Transpose [1, 84, 8400] -> [1, 8400, 84] to match SecureMR channels=84 layout.
            return preds.transpose(1, 2).contiguous()

    wrapper = YoloV11NhwcWrapper(det_model).eval()
    dummy = torch.zeros((1, img_size, img_size, 3), dtype=torch.float32)

    with torch.no_grad():
        sample_out = wrapper(dummy)
    num_boxes = int(sample_out.shape[1])
    box_channels = int(sample_out.shape[2])

    onnx_path = out_dir / "yolov11_det.onnx"
    sidecar_path = out_dir / "yolov11_det.json"
    yaml_path = out_dir / "yolov11_det_custom_io.yaml"

    print(f"[YOLO] Exporting static NHWC ONNX (640x640 -> [1, {num_boxes}, {box_channels}]) -> {onnx_path}")
    _export_onnx(wrapper, dummy, onnx_path, ["images"], ["output0"], opset)
    sidecar_path.write_text(
        json.dumps(
            {
                "width": img_size,
                "height": img_size,
                "input_node_name": "images",
                "output_node_name": "output0",
                "num_boxes": num_boxes,
                "box_channels": box_channels,
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    _write_custom_io_yaml(yaml_path, "images")
    print(f"[YOLO] Wrote {onnx_path.name}, {sidecar_path.name}, {yaml_path.name}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Export Depth-Anything-V2-Small and YOLOv11 to PICO SecureMR ONNX")
    parser.add_argument("--model", choices=["depth", "yolo", "all"], default="all")
    parser.add_argument("--out-dir", type=Path, default=Path("./pico-models"))
    parser.add_argument("--depth-size", type=int, default=518)
    parser.add_argument("--yolo-weights", type=str, default="yolo11n.pt")
    parser.add_argument("--opset", type=int, default=17)
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)
    if args.model in ("depth", "all"):
        export_depth_anything_v2_small(args.out_dir, args.depth_size, args.opset)
    if args.model in ("yolo", "all"):
        export_yolov11_det(args.out_dir, args.yolo_weights, args.opset)


if __name__ == "__main__":
    main()
