#!/usr/bin/env python3
"""Spatial STT LAN sidecar (OpenAI-compatible /v1/audio/transcriptions).

Zero-dependency Python 3.12 standard-library HTTP service that exposes:
  * ``GET  /health``
  * ``POST /v1/audio/transcriptions`` (OpenAI-compatible multipart)

Pluggable local backends are tried in order until one returns text:
  1. ``whisper_cpp``     – proxy to whisper-server.exe (e.g. Vulkan RX 6800 XT)
  2. ``onnx_asr``        – optional Python ``onnx_asr`` (Parakeet v3 / Cohere Transcribe)
  3. ``faster_whisper``  – optional ``faster_whisper`` (large-v3-turbo INT8 on AVX-512 CPU)
  4. ``cloud_openai`` / ``cloud_groq`` – optional upstream cloud relay when no local engine runs

Configuration is read exclusively from environment variables. No secrets are
stored in this file. Binding to a non-loopback interface requires
``STT_LAN_TOKEN`` unless explicitly overridden with ``STT_ALLOW_UNAUTH_LAN=1``.
"""

from __future__ import annotations

import argparse
import hmac
import importlib.util
import json
import os
import tempfile
import threading
import urllib.error
import urllib.parse
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SERVICE_NAME = "spatial-stt-sidecar"
DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 8178

MAX_BODY_BYTES = 32 * 1024 * 1024  # 32 MB (~16 min of 16 kHz mono PCM16)
MAX_UPSTREAM_RESPONSE_BYTES = 4 * 1024 * 1024

DEFAULT_WHISPER_CPP_URL = "http://127.0.0.1:8179"
DEFAULT_ONNX_MODEL = "nvidia/parakeet-tdt-0.6b-v3"
DEFAULT_FASTER_WHISPER_MODEL = "large-v3-turbo"
DEFAULT_OPENAI_URL = "https://api.openai.com/v1/audio/transcriptions"
DEFAULT_OPENAI_MODEL = "gpt-4o-mini-transcribe"
DEFAULT_GROQ_URL = "https://api.groq.com/openai/v1/audio/transcriptions"
DEFAULT_GROQ_MODEL = "whisper-large-v3-turbo"
DEFAULT_BILINGUAL_PROMPT = (
    "Godot, GDScript, OpenXR, PICO 4 Ultra, OpenCode, DeepSeek, MCP, WebView, "
    "OpenSCAD, diff, commit, branch, terminal, chequeá, abrí, cerrá, mové, escalá."
)

_DEBUG = bool(os.environ.get("STT_SIDECAR_VERBOSE"))


def _vlog(message: str) -> None:
    if _DEBUG:
        print(f"[{SERVICE_NAME}] {message}", flush=True)


def _env_bool(env, key: str, default: bool) -> bool:
    raw = env.get(key)
    if raw is None:
        return default
    return str(raw).strip().lower() in ("1", "true", "yes", "on")


def _env_int(env, key: str, default: int) -> int:
    raw = env.get(key)
    if raw is None or str(raw).strip() == "":
        return default
    try:
        return int(str(raw).strip())
    except (TypeError, ValueError):
        return default


def _env_float(env, key: str, default: float) -> float:
    raw = env.get(key)
    if raw is None or str(raw).strip() == "":
        return default
    try:
        return float(str(raw).strip())
    except (TypeError, ValueError):
        return default


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------


def is_loopback_host(host: str) -> bool:
    h = (host or "").strip().lower()
    return h in ("127.0.0.1", "localhost", "::1")


class SttConfig:
    """Runtime configuration sourced from environment variables (with test overrides)."""

    def __init__(
        self,
        env=None,
        host=None,
        port=None,
        token=None,
        allow_unauth_lan=None,
        whisper_cpp_url=None,
        whisper_cpp_api_key=None,
        onnx_model=None,
        enable_onnx_asr=None,
        faster_whisper_model=None,
        faster_whisper_device=None,
        faster_whisper_compute_type=None,
        faster_whisper_cpu_threads=None,
        enable_faster_whisper=None,
        openai_api_key=None,
        openai_url=None,
        openai_model=None,
        groq_api_key=None,
        groq_url=None,
        groq_model=None,
        cloud_provider=None,
        timeout_s=None,
        max_body_bytes=None,
    ):
        env = os.environ if env is None else env
        self.host = (
            host if host is not None else (env.get("STT_SIDECAR_HOST") or env.get("STT_HOST") or DEFAULT_HOST)
        ) or DEFAULT_HOST
        raw_port = port if port is not None else (env.get("STT_SIDECAR_PORT") or env.get("STT_PORT") or DEFAULT_PORT)
        try:
            self.port = int(raw_port)
        except (TypeError, ValueError):
            self.port = DEFAULT_PORT
        if self.port < 0 or self.port > 65535:
            self.port = DEFAULT_PORT

        tok = token if token is not None else env.get("STT_LAN_TOKEN", "")
        self.lan_token = (tok or "").strip()
        if allow_unauth_lan is not None:
            self.allow_unauth_lan = bool(allow_unauth_lan)
        else:
            self.allow_unauth_lan = _env_bool(env, "STT_ALLOW_UNAUTH_LAN", False)

        self.whisper_cpp_url = (
            whisper_cpp_url if whisper_cpp_url is not None else env.get("WHISPER_CPP_URL", DEFAULT_WHISPER_CPP_URL)
        )
        self.whisper_cpp_url = (self.whisper_cpp_url or "").strip().rstrip("/")
        self.whisper_cpp_api_key = (
            whisper_cpp_api_key if whisper_cpp_api_key is not None else env.get("WHISPER_CPP_API_KEY", "")
        )
        self.whisper_cpp_api_key = (self.whisper_cpp_api_key or "").strip()

        self.onnx_model = (
            onnx_model if onnx_model is not None else env.get("STT_ONNX_MODEL", DEFAULT_ONNX_MODEL)
        )
        self.onnx_model = (self.onnx_model or "").strip()
        self.enable_onnx_asr = (
            bool(enable_onnx_asr)
            if enable_onnx_asr is not None
            else _env_bool(env, "STT_ENABLE_ONNX_ASR", True)
        )
        self.enable_faster_whisper = (
            bool(enable_faster_whisper)
            if enable_faster_whisper is not None
            else _env_bool(env, "STT_ENABLE_FASTER_WHISPER", True)
        )

        self.faster_whisper_model = (
            faster_whisper_model
            if faster_whisper_model is not None
            else env.get("FASTER_WHISPER_MODEL", DEFAULT_FASTER_WHISPER_MODEL)
        )
        self.faster_whisper_model = (self.faster_whisper_model or "").strip()
        self.faster_whisper_device = (
            faster_whisper_device
            if faster_whisper_device is not None
            else env.get("FASTER_WHISPER_DEVICE", "cpu")
        )
        self.faster_whisper_device = (self.faster_whisper_device or "cpu").strip()
        self.faster_whisper_compute_type = (
            faster_whisper_compute_type
            if faster_whisper_compute_type is not None
            else env.get("FASTER_WHISPER_COMPUTE_TYPE", "int8")
        )
        self.faster_whisper_compute_type = (self.faster_whisper_compute_type or "int8").strip()
        if faster_whisper_cpu_threads is not None:
            self.faster_whisper_cpu_threads = int(faster_whisper_cpu_threads)
        else:
            self.faster_whisper_cpu_threads = _env_int(env, "FASTER_WHISPER_CPU_THREADS", 0)

        self.openai_api_key = (
            openai_api_key if openai_api_key is not None else env.get("OPENAI_API_KEY", "")
        )
        self.openai_api_key = (self.openai_api_key or "").strip()
        self.openai_url = (
            openai_url if openai_url is not None else env.get("OPENAI_STT_URL", DEFAULT_OPENAI_URL)
        )
        self.openai_url = (self.openai_url or DEFAULT_OPENAI_URL).strip()
        self.openai_model = (
            openai_model if openai_model is not None else env.get("OPENAI_STT_MODEL", DEFAULT_OPENAI_MODEL)
        )
        self.openai_model = (self.openai_model or DEFAULT_OPENAI_MODEL).strip()

        self.groq_api_key = groq_api_key if groq_api_key is not None else env.get("GROQ_API_KEY", "")
        self.groq_api_key = (self.groq_api_key or "").strip()
        self.groq_url = groq_url if groq_url is not None else env.get("GROQ_STT_URL", DEFAULT_GROQ_URL)
        self.groq_url = (self.groq_url or DEFAULT_GROQ_URL).strip()
        self.groq_model = groq_model if groq_model is not None else env.get("GROQ_STT_MODEL", DEFAULT_GROQ_MODEL)
        self.groq_model = (self.groq_model or DEFAULT_GROQ_MODEL).strip()

        cloud_pref = cloud_provider if cloud_provider is not None else env.get("STT_CLOUD_PROVIDER", "auto")
        self.cloud_provider = (cloud_pref or "auto").strip().lower()

        self.timeout_s = (
            float(timeout_s) if timeout_s is not None else _env_float(env, "STT_UPSTREAM_TIMEOUT", 60.0)
        )
        if self.timeout_s <= 0:
            self.timeout_s = 60.0
        self.max_body_bytes = int(max_body_bytes) if max_body_bytes is not None else MAX_BODY_BYTES


# ---------------------------------------------------------------------------
# Errors
# ---------------------------------------------------------------------------


class ApiError(Exception):
    def __init__(self, status: int, message: str, extra: dict | None = None):
        super().__init__(message)
        self.status = status
        self.message = message
        self.extra = dict(extra or {})


class BackendError(Exception):
    pass


# ---------------------------------------------------------------------------
# Multipart parsing / building helpers (pure, unit-testable)
# ---------------------------------------------------------------------------


def extract_boundary(content_type: str) -> str:
    if not content_type:
        return ""
    parts = [p.strip() for p in content_type.split(";")]
    if not parts or parts[0].lower() != "multipart/form-data":
        return ""
    for part in parts[1:]:
        if "=" not in part:
            continue
        key, value = part.split("=", 1)
        if key.strip().lower() != "boundary":
            continue
        value = value.strip()
        if len(value) >= 2 and value[0] == '"' and value[-1] == '"':
            value = value[1:-1]
        return value
    return ""


def _parse_content_disposition(value: str) -> dict:
    params = {}
    for part in value.split(";")[1:]:
        if "=" not in part:
            continue
        key, val = part.split("=", 1)
        key = key.strip().lower()
        val = val.strip()
        if len(val) >= 2 and val[0] == '"' and val[-1] == '"':
            val = val[1:-1]
        params[key] = val
    return params


def parse_multipart(content_type: str, body: bytes) -> tuple[dict, dict]:
    """Parse a multipart/form-data body into ``(fields, files)``.

    ``fields`` maps field name -> UTF-8 string.
    ``files`` maps field name -> ``{"filename", "content_type", "data"}``.
    Raises ``ValueError`` when the boundary/parts are malformed.
    """
    boundary = extract_boundary(content_type)
    if not boundary:
        raise ValueError("missing_boundary")
    delim = b"--" + boundary.encode("latin-1")
    segments = body.split(delim)
    if len(segments) < 2:
        raise ValueError("invalid_multipart_body")
    fields: dict = {}
    files: dict = {}
    saw_closing = False
    for seg in segments[1:]:
        if seg.startswith(b"--"):
            saw_closing = True
            break
        if seg.startswith(b"\r\n"):
            seg = seg[2:]
        elif seg.startswith(b"\n"):
            seg = seg[1:]
        sep_idx = seg.find(b"\r\n\r\n")
        sep_len = 4
        if sep_idx < 0:
            sep_idx = seg.find(b"\n\n")
            sep_len = 2
        if sep_idx < 0:
            raise ValueError("missing_part_headers")
        headers_blob = seg[:sep_idx].decode("utf-8", errors="replace")
        content = seg[sep_idx + sep_len :]
        if content.endswith(b"\r\n"):
            content = content[:-2]
        elif content.endswith(b"\n"):
            content = content[:-1]
        disposition = ""
        part_content_type = ""
        for line in headers_blob.splitlines():
            if ":" not in line:
                continue
            hkey, hval = line.split(":", 1)
            hl = hkey.strip().lower()
            if hl == "content-disposition":
                disposition = hval.strip()
            elif hl == "content-type":
                part_content_type = hval.strip()
        if not disposition:
            continue
        params = _parse_content_disposition(disposition)
        name = params.get("name")
        if not name:
            continue
        if "filename" in params:
            files[name] = {
                "filename": params.get("filename") or "audio.wav",
                "content_type": part_content_type or "application/octet-stream",
                "data": content,
            }
        else:
            fields[name] = content.decode("utf-8", errors="replace")
    if not saw_closing:
        # Some clients omit the trailing closing delimiter; accept a well-formed body anyway.
        if not fields and not files:
            raise ValueError("empty_multipart_body")
    return fields, files


def _escape_multipart(value: str) -> str:
    return str(value).replace("\r", "").replace("\n", "").replace('"', "'")


def build_multipart_body(
    boundary: str,
    fields: dict,
    file_field: str = "file",
    filename: str = "audio.wav",
    file_bytes: bytes = b"",
    file_content_type: str = "audio/wav",
) -> bytes:
    b = boundary.encode("latin-1")
    out = bytearray()
    for key, value in fields.items():
        if value is None:
            continue
        text_val = str(value)
        if text_val == "":
            continue
        out += b"--" + b + b"\r\n"
        out += (
            f'Content-Disposition: form-data; name="{_escape_multipart(key)}"\r\n\r\n'
        ).encode("utf-8")
        out += text_val.encode("utf-8") + b"\r\n"
    out += b"--" + b + b"\r\n"
    out += (
        f'Content-Disposition: form-data; name="{_escape_multipart(file_field)}"; '
        f'filename="{_escape_multipart(filename)}"\r\n'
    ).encode("utf-8")
    out += f"Content-Type: {file_content_type or 'application/octet-stream'}\r\n\r\n".encode("utf-8")
    out += file_bytes + b"\r\n"
    out += b"--" + b + b"--\r\n"
    return bytes(out)


def extract_transcription_text(raw: bytes) -> str:
    text = raw.decode("utf-8", errors="replace").strip()
    if not text:
        return ""
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        return "" if text.startswith("<") else text
    if isinstance(data, dict):
        for key in ("text", "transcript", "result"):
            val = data.get(key)
            if isinstance(val, str):
                return val.strip()
        return ""
    if isinstance(data, str):
        return data.strip()
    return ""


def _http_post(url: str, data: bytes, headers: dict, timeout: float) -> bytes:
    req = urllib.request.Request(url, data=data, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read(MAX_UPSTREAM_RESPONSE_BYTES + 1)
            if len(raw) > MAX_UPSTREAM_RESPONSE_BYTES:
                raise BackendError("upstream_response_too_large")
            return raw
    except urllib.error.HTTPError as exc:
        detail = ""
        try:
            detail = exc.read(256).decode("utf-8", errors="replace")
        except Exception:
            detail = ""
        _vlog(f"upstream HTTP {exc.code}: {detail}")
        raise BackendError(f"upstream_http_{exc.code}") from None
    except urllib.error.URLError as exc:
        _vlog(f"upstream connection error: {exc.reason}")
        raise BackendError("upstream_unreachable") from None
    except TimeoutError:
        raise BackendError("upstream_timeout") from None
    except OSError:
        raise BackendError("upstream_network_error") from None


def join_upstream_url(base_url: str, path: str) -> str:
    base = (base_url or "").strip().rstrip("/")
    if not base:
        return ""
    parsed = urllib.parse.urlsplit(base)
    if parsed.path and parsed.path != "/":
        return base
    return base + path


def _write_temp_audio(data: bytes, filename: str) -> str:
    suffix = ".wav"
    lower = (filename or "").lower()
    for ext in (".wav", ".mp3", ".ogg", ".flac", ".m4a", ".webm", ".opus"):
        if lower.endswith(ext):
            suffix = ext
            break
    tmp = tempfile.NamedTemporaryFile(suffix=suffix, delete=False)
    try:
        tmp.write(data)
        tmp.flush()
        return tmp.name
    finally:
        tmp.close()


def _remove_temp_audio(path: str) -> None:
    try:
        os.unlink(path)
    except OSError:
        pass


# ---------------------------------------------------------------------------
# Backends
# ---------------------------------------------------------------------------


class WhisperCppBackend:
    """Proxies the multipart request to a whisper.cpp ``whisper-server`` instance."""

    name = "whisper_cpp"

    def __init__(self, config: SttConfig):
        self.config = config

    def available(self) -> bool:
        return bool(self.config.whisper_cpp_url)

    def transcribe(self, fields: dict, upload: dict) -> str:
        if not self.config.whisper_cpp_url:
            raise BackendError("whisper_cpp_not_configured")
        url = join_upstream_url(self.config.whisper_cpp_url, "/v1/audio/transcriptions")
        forwarded = {}
        for key in ("language", "prompt", "response_format", "temperature"):
            val = fields.get(key)
            if isinstance(val, str) and val.strip():
                forwarded[key] = val
        model = (fields.get("model") or "").strip()
        if model and model != "whisper-1":
            forwarded["model"] = model
        boundary = f"----SpatialSttProxy{uuid.uuid4().hex}"
        body = build_multipart_body(
            boundary,
            forwarded,
            "file",
            upload.get("filename") or "audio.wav",
            upload.get("data") or b"",
            upload.get("content_type") or "audio/wav",
        )
        headers = {
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Accept": "application/json",
        }
        if self.config.whisper_cpp_api_key:
            headers["Authorization"] = "Bearer " + self.config.whisper_cpp_api_key
        raw = _http_post(url, body, headers, self.config.timeout_s)
        text = extract_transcription_text(raw)
        if not text:
            raise BackendError("whisper_cpp_empty_response")
        return text


class OnnxAsrBackend:
    """Optional ``onnx_asr`` runtime (nvidia/parakeet-tdt-0.6b-v3 or Cohere Transcribe)."""

    name = "onnx_asr"

    def __init__(self, config: SttConfig):
        self.config = config
        self._lock = threading.Lock()
        self._model = None
        self._load_failed = False

    def available(self) -> bool:
        if not self.config.enable_onnx_asr or not self.config.onnx_model:
            return False
        return importlib.util.find_spec("onnx_asr") is not None

    def _get_model(self):
        if self._model is not None:
            return self._model
        if self._load_failed:
            raise BackendError("onnx_asr_load_failed")
        try:
            import onnx_asr

            self._model = onnx_asr.load_model(self.config.onnx_model)
            return self._model
        except Exception as exc:
            self._load_failed = True
            _vlog(f"onnx_asr load failed: {exc!r}")
            raise BackendError("onnx_asr_load_failed") from None

    def transcribe(self, fields: dict, upload: dict) -> str:
        with self._lock:
            model = self._get_model()
            tmp_path = _write_temp_audio(upload.get("data") or b"", upload.get("filename") or "audio.wav")
            try:
                lang = (fields.get("language") or "").strip()
                kwargs = {}
                if lang and lang.lower() != "auto":
                    kwargs["language"] = lang
                try:
                    result = model.recognize(tmp_path, **kwargs)
                except TypeError:
                    result = model.recognize(tmp_path)
                if isinstance(result, str):
                    text = result.strip()
                elif hasattr(result, "text"):
                    text = str(getattr(result, "text")).strip()
                else:
                    text = str(result).strip()
                if not text:
                    raise BackendError("onnx_asr_empty_response")
                return text
            finally:
                _remove_temp_audio(tmp_path)


class FasterWhisperBackend:
    """Optional ``faster_whisper`` runtime (large-v3-turbo INT8 on Ryzen AVX-512)."""

    name = "faster_whisper"

    def __init__(self, config: SttConfig):
        self.config = config
        self._lock = threading.Lock()
        self._model = None
        self._load_failed = False

    def available(self) -> bool:
        if not self.config.enable_faster_whisper or not self.config.faster_whisper_model:
            return False
        return importlib.util.find_spec("faster_whisper") is not None

    def _get_model(self):
        if self._model is not None:
            return self._model
        if self._load_failed:
            raise BackendError("faster_whisper_load_failed")
        try:
            from faster_whisper import WhisperModel

            kwargs = {
                "device": self.config.faster_whisper_device,
                "compute_type": self.config.faster_whisper_compute_type,
            }
            if self.config.faster_whisper_cpu_threads > 0:
                kwargs["cpu_threads"] = self.config.faster_whisper_cpu_threads
            self._model = WhisperModel(self.config.faster_whisper_model, **kwargs)
            return self._model
        except Exception as exc:
            self._load_failed = True
            _vlog(f"faster_whisper load failed: {exc!r}")
            raise BackendError("faster_whisper_load_failed") from None

    def transcribe(self, fields: dict, upload: dict) -> str:
        with self._lock:
            model = self._get_model()
            tmp_path = _write_temp_audio(upload.get("data") or b"", upload.get("filename") or "audio.wav")
            try:
                kwargs = {"beam_size": 5, "vad_filter": False}
                lang = (fields.get("language") or "").strip()
                if lang and lang.lower() != "auto":
                    kwargs["language"] = lang
                prompt = (fields.get("prompt") or "").strip()
                if prompt:
                    kwargs["initial_prompt"] = prompt
                segments, _info = model.transcribe(tmp_path, **kwargs)
                text = "".join(getattr(seg, "text", "") for seg in segments).strip()
                if not text:
                    raise BackendError("faster_whisper_empty_response")
                return text
            finally:
                _remove_temp_audio(tmp_path)


class CloudRelayBackend:
    """Optional upstream cloud relay (OpenAI / Groq OpenAI-compatible transcriptions)."""

    def __init__(self, config: SttConfig, provider: str):
        self.config = config
        self.provider = provider
        self.name = f"cloud_{provider}"

    def available(self) -> bool:
        if self.provider == "openai":
            return bool(self.config.openai_api_key and self.config.openai_url)
        if self.provider == "groq":
            return bool(self.config.groq_api_key and self.config.groq_url)
        return False

    def transcribe(self, fields: dict, upload: dict) -> str:
        if self.provider == "openai":
            url = self.config.openai_url
            api_key = self.config.openai_api_key
            model = self.config.openai_model
        elif self.provider == "groq":
            url = self.config.groq_url
            api_key = self.config.groq_api_key
            model = self.config.groq_model
        else:
            raise BackendError("unknown_cloud_provider")
        if not url or not api_key:
            raise BackendError(f"{self.name}_not_configured")
        forwarded = {"model": model, "response_format": "json"}
        lang = (fields.get("language") or "").strip()
        if lang and lang.lower() != "auto":
            forwarded["language"] = lang
        prompt = (fields.get("prompt") or "").strip()
        if prompt:
            forwarded["prompt"] = prompt
        boundary = f"----SpatialSttRelay{uuid.uuid4().hex}"
        body = build_multipart_body(
            boundary,
            forwarded,
            "file",
            upload.get("filename") or "audio.wav",
            upload.get("data") or b"",
            upload.get("content_type") or "audio/wav",
        )
        headers = {
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Accept": "application/json",
            "Authorization": "Bearer " + api_key,
        }
        raw = _http_post(url, body, headers, self.config.timeout_s)
        text = extract_transcription_text(raw)
        if not text:
            raise BackendError(f"{self.name}_empty_response")
        return text


# ---------------------------------------------------------------------------
# Sidecar application state and request logic
# ---------------------------------------------------------------------------


class SttSidecar:
    """In-process wrapper around ThreadingHTTPServer plus backend failover."""

    def __init__(
        self,
        host=None,
        port=None,
        token=None,
        config=None,
        env=None,
        allow_unauth_lan=None,
        backends=None,
    ):
        if config is None:
            config = SttConfig(
                env=env,
                host=host,
                port=port,
                token=token,
                allow_unauth_lan=allow_unauth_lan,
            )
        else:
            if host is not None:
                config.host = host
            if port is not None:
                config.port = int(port)
            if token is not None:
                config.lan_token = (token or "").strip()
            if allow_unauth_lan is not None:
                config.allow_unauth_lan = bool(allow_unauth_lan)
        if not is_loopback_host(config.host) and not config.lan_token and not config.allow_unauth_lan:
            raise ValueError(
                "Binding spatial-stt-sidecar to a non-loopback host requires STT_LAN_TOKEN "
                "(or explicit STT_ALLOW_UNAUTH_LAN=1)."
            )
        self.config = config
        self._errors_lock = threading.Lock()
        self._last_errors: dict = {}
        if backends is None:
            backends = self._build_default_backends()
        self.backends = list(backends)

        self.httpd = _SttHTTPServer((config.host, config.port), _SttRequestHandler)
        self.httpd.sidecar = self
        self.host = self.httpd.server_address[0]
        self.port = self.httpd.server_address[1]
        self._thread = None
        self._serving = False
        self._closed = False

    def _build_default_backends(self) -> list:
        backends = [
            WhisperCppBackend(self.config),
            OnnxAsrBackend(self.config),
            FasterWhisperBackend(self.config),
        ]
        cloud = []
        if self.config.openai_api_key:
            cloud.append(CloudRelayBackend(self.config, "openai"))
        if self.config.groq_api_key:
            cloud.append(CloudRelayBackend(self.config, "groq"))
        if self.config.cloud_provider == "groq":
            cloud.reverse()
        backends.extend(cloud)
        return backends

    # -- lifecycle ---------------------------------------------------------

    def _serve_loop(self):
        self._serving = True
        try:
            self.httpd.serve_forever()
        finally:
            self._serving = False

    def start(self):
        if self._thread is not None:
            return self
        self._serving = True
        self._thread = threading.Thread(
            target=self._serve_loop,
            name="spatial-stt-sidecar",
            daemon=True,
        )
        self._thread.start()
        return self

    def serve_forever(self):
        self._serve_loop()

    def shutdown(self):
        if self._closed:
            return
        self._closed = True
        if self._serving:
            # Must be called from a thread other than the serve_forever loop.
            self.httpd.shutdown()
        if self._thread is not None:
            self._thread.join(timeout=5.0)
            self._thread = None
        self.httpd.server_close()

    @property
    def base_url(self) -> str:
        host = self.host
        if host in ("0.0.0.0", "::", ""):
            host = "127.0.0.1"
        return f"http://{host}:{self.port}"

    # -- state helpers -----------------------------------------------------

    def health(self) -> dict:
        with self._errors_lock:
            last_errors = dict(self._last_errors)
        return {
            "ok": True,
            "service": SERVICE_NAME,
            "backends": {
                "whisper_cpp": bool(self.config.whisper_cpp_url),
                "onnx_asr": bool(
                    self.config.enable_onnx_asr
                    and self.config.onnx_model
                    and importlib.util.find_spec("onnx_asr") is not None
                ),
                "faster_whisper": bool(
                    self.config.enable_faster_whisper
                    and self.config.faster_whisper_model
                    and importlib.util.find_spec("faster_whisper") is not None
                ),
                "cloud_openai": bool(self.config.openai_api_key),
                "cloud_groq": bool(self.config.groq_api_key),
            },
            "backend_order": [getattr(b, "name", type(b).__name__) for b in self.backends],
            "models": {
                "whisper_cpp_url": self.config.whisper_cpp_url,
                "onnx_asr": self.config.onnx_model,
                "faster_whisper": self.config.faster_whisper_model,
                "openai": self.config.openai_model,
                "groq": self.config.groq_model,
            },
            "cloud_provider": self.config.cloud_provider,
            "auth_required": bool(self.config.lan_token),
            "last_errors": last_errors,
        }

    # -- request logic -----------------------------------------------------

    def handle_transcription(self, fields: dict, files: dict) -> dict:
        upload = files.get("file")
        if upload is None:
            if not files:
                raise ApiError(400, "missing_file")
            upload = next(iter(files.values()))
        data = upload.get("data") or b""
        if not data:
            raise ApiError(400, "empty_file")
        requested_model = (fields.get("model") or "").strip()
        errors: dict = {}
        for backend in self.backends:
            backend_name = getattr(backend, "name", type(backend).__name__)
            try:
                if not backend.available():
                    continue
                text = backend.transcribe(fields, upload)
            except BackendError as exc:
                errors[backend_name] = str(exc)
                continue
            except Exception as exc:  # pragma: no cover - defensive safety net
                _vlog(f"backend {backend_name} crashed: {exc!r}")
                errors[backend_name] = "backend_error"
                continue
            text = (text or "").strip() if isinstance(text, str) else str(text).strip()
            if not text:
                errors[backend_name] = "empty_text"
                continue
            with self._errors_lock:
                self._last_errors = errors
            return {
                "text": text,
                "model": requested_model or "spatial-stt-local",
                "backend": backend_name,
                "ok": True,
            }
        with self._errors_lock:
            self._last_errors = errors
        raise ApiError(502, "all_stt_backends_failed", extra={"attempts": errors})


# ---------------------------------------------------------------------------
# HTTP layer
# ---------------------------------------------------------------------------


class _SttHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 64

    def __init__(self, server_address, handler_class):
        self.sidecar = None
        super().__init__(server_address, handler_class)

    def handle_error(self, request, client_address):
        if _DEBUG:
            super().handle_error(request, client_address)


class _SttRequestHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "SpatialSttSidecar/1.0"
    sys_version = ""

    def log_message(self, fmt, *args):
        if _DEBUG:
            super().log_message(fmt, *args)

    # -- output helpers ----------------------------------------------------

    def _cors_headers(self):
        return {
            "Access-Control-Allow-Origin": "*",
            "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers": "Authorization, Content-Type",
            "Access-Control-Max-Age": "86400",
        }

    def _send_json(self, status: int, payload: dict, extra_headers=None):
        body = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        self._response_started = True
        self.send_response(status)
        for key, value in self._cors_headers().items():
            self.send_header(key, value)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        if extra_headers:
            for key, value in extra_headers.items():
                self.send_header(key, value)
        self.end_headers()
        self.close_connection = True
        if self.command != "HEAD":
            try:
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass

    def _send_empty(self, status: int):
        self._response_started = True
        self.send_response(status)
        for key, value in self._cors_headers().items():
            self.send_header(key, value)
        self.send_header("Content-Length", "0")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True

    # -- request parsing ---------------------------------------------------

    def _read_body(self, sidecar) -> bytes:
        transfer = (self.headers.get("Transfer-Encoding") or "").lower()
        if "chunked" in transfer:
            raise ApiError(400, "chunked_body_not_supported_use_content_length")
        raw_len = self.headers.get("Content-Length")
        if raw_len is None:
            raise ApiError(400, "missing_content_length")
        try:
            length = int(raw_len)
        except (TypeError, ValueError):
            raise ApiError(400, "invalid_content_length") from None
        if length < 0:
            raise ApiError(400, "invalid_content_length")
        max_bytes = sidecar.config.max_body_bytes
        if length > max_bytes:
            raise ApiError(413, "payload_too_large", extra={"max_bytes": max_bytes})
        if length == 0:
            raise ApiError(400, "empty_body")
        body = self.rfile.read(length)
        if len(body) != length:
            raise ApiError(400, "incomplete_body")
        return body

    def _authorized(self, sidecar) -> bool:
        token = sidecar.config.lan_token
        if not token:
            return True
        header = self.headers.get("Authorization") or ""
        parts = header.split(None, 1)
        if len(parts) == 2 and parts[0].lower() == "bearer":
            presented = parts[1].strip()
            try:
                return hmac.compare_digest(presented.encode("utf-8"), token.encode("utf-8"))
            except Exception:
                return False
        return False

    # -- dispatch ----------------------------------------------------------

    def _path(self) -> str:
        path = urllib.parse.urlsplit(self.path).path or "/"
        if path != "/":
            path = path.rstrip("/") or "/"
        return path

    def _dispatch(self, method: str):
        sidecar = self.server.sidecar
        path = self._path()

        if method == "OPTIONS":
            self._send_empty(204)
            return

        # Health is intentionally reachable for LAN discovery even with a token.
        if method == "GET" and path == "/health":
            self._send_json(200, sidecar.health())
            return

        if not self._authorized(sidecar):
            self._send_json(
                401,
                {"ok": False, "error": "unauthorized"},
                extra_headers={"WWW-Authenticate": "Bearer"},
            )
            return

        if method == "GET":
            raise ApiError(404, "not_found")

        if method == "POST":
            if path == "/v1/audio/transcriptions":
                body = self._read_body(sidecar)
                content_type = self.headers.get("Content-Type") or ""
                try:
                    fields, files = parse_multipart(content_type, body)
                except ValueError as exc:
                    raise ApiError(400, f"invalid_multipart:{exc}") from None
                result = sidecar.handle_transcription(fields, files)
                self._send_json(200, result)
                return
            raise ApiError(404, "not_found")

        raise ApiError(405, "method_not_allowed")

    def _handle_method(self, method: str):
        self._response_started = False
        try:
            self._dispatch(method)
        except ApiError as exc:
            if exc.status == 413:
                self.close_connection = True
            if not self._response_started:
                payload = {"ok": False, "error": exc.message}
                payload.update(exc.extra)
                self._send_json(exc.status, payload)
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True
        except Exception as exc:  # pragma: no cover - defensive safety net
            _vlog(f"unhandled error: {exc!r}")
            if not self._response_started:
                try:
                    self._send_json(500, {"ok": False, "error": "internal_error"})
                except Exception:
                    self.close_connection = True

    def do_GET(self):
        self._handle_method("GET")

    def do_POST(self):
        self._handle_method("POST")

    def do_OPTIONS(self):
        self._handle_method("OPTIONS")

    def do_PUT(self):
        self._handle_method("PUT")

    def do_DELETE(self):
        self._handle_method("DELETE")

    def do_PATCH(self):
        self._handle_method("PATCH")

    def do_HEAD(self):
        self._handle_method("GET")


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Spatial STT LAN sidecar (Python 3.12 stdlib only)")
    parser.add_argument(
        "--host",
        default=os.environ.get("STT_SIDECAR_HOST") or os.environ.get("STT_HOST") or DEFAULT_HOST,
        help="Bind host (default: 127.0.0.1; non-loopback requires STT_LAN_TOKEN)",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=int(os.environ.get("STT_SIDECAR_PORT") or os.environ.get("STT_PORT") or DEFAULT_PORT),
        help="Bind port (default: 8178 or STT_SIDECAR_PORT)",
    )
    parser.add_argument(
        "--allow-unauthenticated-lan",
        action="store_true",
        default=False,
        help="Explicitly allow binding to a non-loopback interface without STT_LAN_TOKEN",
    )
    args = parser.parse_args(argv)

    sidecar = SttSidecar(
        host=args.host,
        port=args.port,
        allow_unauth_lan=args.allow_unauthenticated_lan,
    )
    backends = ",".join(
        getattr(b, "name", type(b).__name__) for b in sidecar.backends if b.available()
    ) or "none"
    print(
        f"[{SERVICE_NAME}] listening on http://{sidecar.host}:{sidecar.port} "
        f"(backends={backends}, whisper_cpp={sidecar.config.whisper_cpp_url or 'off'}, "
        f"auth={'on' if sidecar.config.lan_token else 'off'})",
        flush=True,
    )
    try:
        sidecar.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        sidecar.shutdown()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
