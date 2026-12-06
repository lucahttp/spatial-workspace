#!/usr/bin/env bash
set -euo pipefail

# Convert an ONNX/TFLite/PyTorch model (e.g. Depth-Anything-V2-Small or YOLOv11)
# into a Qualcomm QNN `.serialized.bin` binary for PICO 4 Ultra SecureMR NPU execution.
#
# Usage:
#   ./convert_ondevice_models_qnn.sh path/to/model.onnx [custom_io.yaml]
#
# After conversion, push to your PICO 4 Ultra (matches user://models/ in PicoOnDeviceAiManager):
#   adb push depth_anything_v2_small.serialized.bin \
#     /sdcard/Android/data/com.spatialworkspace.pico/files/models/

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <model.onnx|model.tflite|model.pt> [custom_io.yaml]"
  exit 1
fi

MODEL_PATH="$1"
CUSTOM_IO="${2:-}"

if [ ! -f "$MODEL_PATH" ]; then
  echo "ERROR: Model file not found: $MODEL_PATH"
  exit 1
fi

MODEL_DIR="$(cd "$(dirname "$MODEL_PATH")" && pwd)"
MODEL_FILE="$(basename "$MODEL_PATH")"
CUSTOM_IO_ARG=""

if [ -n "$CUSTOM_IO" ]; then
  if [ ! -f "$CUSTOM_IO" ]; then
    echo "ERROR: custom_io file not found: $CUSTOM_IO"
    exit 1
  fi
  CUSTOM_IO_FILE="$(basename "$CUSTOM_IO")"
  cp "$CUSTOM_IO" "$MODEL_DIR/$CUSTOM_IO_FILE" 2>/dev/null || true
  CUSTOM_IO_ARG="-i /app/$CUSTOM_IO_FILE"
fi

echo "Compiling $MODEL_FILE using PICO SecureMR QNN 2.29 toolchain..."
docker run --rm --platform=linux/amd64 \
  -v "$MODEL_DIR:/app" \
  ghcr.io/pico-developer/securemr_tool:v0 \
  bash -c "source /opt/qnn/2.29.0.241129/bin/envsetup.sh && \
           source /opt/qnn/2.29.0.241129/qnn229_env/bin/activate && \
           /opt/scripts/compile.sh -m /app/$MODEL_FILE $CUSTOM_IO_ARG"

echo "Done! Check $MODEL_DIR for the generated .serialized.bin and push it via ADB:"
echo "  adb shell mkdir -p /sdcard/Android/data/com.spatialworkspace.pico/files/models"
echo "  adb push \"$MODEL_DIR/<model>.serialized.bin\" /sdcard/Android/data/com.spatialworkspace.pico/files/models/"
