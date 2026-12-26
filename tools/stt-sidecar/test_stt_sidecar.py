#!/usr/bin/env python3
"""Unit and integration tests for the Spatial STT LAN sidecar.

Standard library only. Run with either:
    python -m unittest -v test_stt_sidecar          (from tools/stt-sidecar)
    python -m unittest discover -s tools/stt-sidecar -p "test_stt_sidecar.py" -v
"""

from __future__ import annotations

import http.client
import json
import os
import socket
import sys
import threading
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

from server import (  # noqa: E402
    SERVICE_NAME,
    BackendError,
    CloudRelayBackend,
    SttConfig,
    SttSidecar,
    WhisperCppBackend,
    build_multipart_body,
    extract_boundary,
    extract_transcription_text,
    join_upstream_url,
    parse_multipart,
)

FAKE_WAV = b"RIFF" + b"\x24\x00\x00\x00" + b"WAVEfmt " + b"\x10\x00\x00\x00" + b"\x01\x00\x01\x00" + b"\x80\x3e\x00\x00" + b"\x00\x7d\x00\x00" + b"\x02\x00\x10\x00" + b"data" + b"\x00\x00\x00\x00"
BINARY_PAYLOAD = b"RIFF\xff\x00\r\nbinary\x00payload\xfe\xed"


def make_multipart(fields, file_bytes=FAKE_WAV, filename="audio.wav", file_field="file", boundary="----TestBoundary7MA4YWxk"):
    out = bytearray()
    for key, value in fields.items():
        out += f"--{boundary}\r\n".encode("utf-8")
        out += f'Content-Disposition: form-data; name="{key}"\r\n\r\n'.encode("utf-8")
        out += str(value).encode("utf-8") + b"\r\n"
    if file_bytes is not None:
        out += f"--{boundary}\r\n".encode("utf-8")
        out += (
            f'Content-Disposition: form-data; name="{file_field}"; filename="{filename}"\r\n'
            "Content-Type: audio/wav\r\n\r\n"
        ).encode("utf-8")
        out += file_bytes + b"\r\n"
    out += f"--{boundary}--\r\n".encode("utf-8")
    content_type = f"multipart/form-data; boundary={boundary}"
    return content_type, bytes(out)


def header(headers, name):
    for key, value in headers.items():
        if key.lower() == name.lower():
            return value
    return None


class MockBackend:
    def __init__(self, name="mock_backend", text="hola mundo", error=None):
        self.name = name
        self.text = text
        self.error = error
        self.calls = []

    def available(self):
        return True

    def transcribe(self, fields, upload):
        self.calls.append({"fields": dict(fields), "upload": upload})
        if self.error is not None:
            raise BackendError(self.error)
        return self.text


class _CaptureHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or "0")
        body = self.rfile.read(length)
        ctype = self.headers.get("Content-Type") or ""
        try:
            fields, files = parse_multipart(ctype, body)
        except ValueError:
            fields, files = {}, {}
        state = self.server.state
        state["requests"].append(
            {
                "path": self.path,
                "headers": {k.lower(): v for k, v in self.headers.items()},
                "fields": fields,
                "files": files,
                "raw_body": body,
            }
        )
        status, payload = self.server.responder(fields, files, self.headers, state)
        data = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def _dead_local_port():
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]
    finally:
        sock.close()


class MultipartUnitTests(unittest.TestCase):
    def test_extract_boundary_plain_and_quoted(self):
        self.assertEqual(extract_boundary("multipart/form-data; boundary=abc123"), "abc123")
        self.assertEqual(extract_boundary('multipart/form-data; boundary="quoted-b"; charset=utf-8'), "quoted-b")
        self.assertEqual(extract_boundary("application/json"), "")
        self.assertEqual(extract_boundary(""), "")

    def test_parse_valid_multipart_with_binary_payload(self):
        ctype, body = make_multipart(
            {"model": "whisper-large-v3-turbo", "prompt": "chequeá, abrí", "language": "es"},
            file_bytes=BINARY_PAYLOAD,
            filename="dictado.wav",
        )
        fields, files = parse_multipart(ctype, body)
        self.assertEqual(fields["model"], "whisper-large-v3-turbo")
        self.assertEqual(fields["prompt"], "chequeá, abrí")
        self.assertEqual(fields["language"], "es")
        self.assertIn("file", files)
        self.assertEqual(files["file"]["filename"], "dictado.wav")
        self.assertEqual(files["file"]["content_type"], "audio/wav")
        self.assertEqual(files["file"]["data"], BINARY_PAYLOAD)

    def test_parse_quoted_boundary(self):
        boundary = "quoted-boundary-42"
        body = (
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="model"\r\n\r\n'
            "parakeet\r\n"
            f"--{boundary}--\r\n"
        ).encode("utf-8")
        fields, files = parse_multipart(f'Multipart/Form-Data; boundary="{boundary}"', body)
        self.assertEqual(fields, {"model": "parakeet"})
        self.assertEqual(files, {})

    def test_parse_missing_boundary_raises(self):
        with self.assertRaises(ValueError):
            parse_multipart("application/json", b'{"a": 1}')

    def test_parse_malformed_body_raises(self):
        with self.assertRaises(ValueError):
            parse_multipart("multipart/form-data; boundary=abc", b"this is not multipart")

    def test_build_multipart_roundtrip(self):
        fields = {"model": "gpt-4o-mini-transcribe", "prompt": "Godot, abrí", "empty": ""}
        body = build_multipart_body("----RoundTripBoundary", fields, "file", "audio.wav", FAKE_WAV)
        parsed_fields, parsed_files = parse_multipart(
            "multipart/form-data; boundary=----RoundTripBoundary", body
        )
        self.assertEqual(parsed_fields["model"], "gpt-4o-mini-transcribe")
        self.assertEqual(parsed_fields["prompt"], "Godot, abrí")
        self.assertNotIn("empty", parsed_fields)
        self.assertEqual(parsed_files["file"]["data"], FAKE_WAV)
        self.assertEqual(parsed_files["file"]["filename"], "audio.wav")

    def test_extract_transcription_text_variants(self):
        self.assertEqual(extract_transcription_text(b'{"text":"hooola"}'), "hooola")
        self.assertEqual(extract_transcription_text(b'{"transcript":"hello"}'), "hello")
        self.assertEqual(extract_transcription_text(b"plain text transcript"), "plain text transcript")
        self.assertEqual(extract_transcription_text(b"<html>error</html>"), "")
        self.assertEqual(extract_transcription_text(b""), "")
        self.assertEqual(extract_transcription_text(b'{"error":"bad"}'), "")

    def test_join_upstream_url(self):
        self.assertEqual(
            join_upstream_url("http://127.0.0.1:8179", "/v1/audio/transcriptions"),
            "http://127.0.0.1:8179/v1/audio/transcriptions",
        )
        self.assertEqual(
            join_upstream_url("http://127.0.0.1:8179/", "/v1/audio/transcriptions"),
            "http://127.0.0.1:8179/v1/audio/transcriptions",
        )
        self.assertEqual(
            join_upstream_url("http://127.0.0.1:8179/inference", "/v1/audio/transcriptions"),
            "http://127.0.0.1:8179/inference",
        )
        self.assertEqual(join_upstream_url("", "/v1/audio/transcriptions"), "")


class _ServerTestCase(unittest.TestCase):
    def setUp(self):
        self._servers = []
        self._capture_servers = []

    def tearDown(self):
        for srv in reversed(self._servers):
            try:
                srv.shutdown()
            except Exception:
                pass
        for httpd, _thread in reversed(self._capture_servers):
            try:
                httpd.shutdown()
                httpd.server_close()
            except Exception:
                pass

    def start_sidecar(self, **kwargs):
        srv = SttSidecar(port=0, **kwargs)
        self._servers.append(srv)
        srv.start()
        return srv

    def start_capture_server(self, responder):
        state = {"requests": []}
        httpd = ThreadingHTTPServer(("127.0.0.1", 0), _CaptureHandler)
        httpd.daemon_threads = True
        httpd.state = state
        httpd.responder = responder
        thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        thread.start()
        self._capture_servers.append((httpd, thread))
        return f"http://127.0.0.1:{httpd.server_address[1]}", state


def http_request(base_url, method, path, body=None, headers=None, timeout=10):
    hdrs = dict(headers or {})
    data = body
    req = urllib.request.Request(base_url + path, data=data, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, dict(resp.headers.items()), resp.read()
    except urllib.error.HTTPError as exc:
        return exc.code, dict(exc.headers.items()), exc.read()


class SecurityConfigTests(_ServerTestCase):
    def test_default_loopback_and_port(self):
        cfg = SttConfig(env={})
        self.assertEqual(cfg.host, "127.0.0.1")
        self.assertEqual(cfg.port, 8178)
        self.assertEqual(cfg.lan_token, "")
        self.assertFalse(cfg.allow_unauth_lan)

    def test_non_loopback_requires_token(self):
        with self.assertRaises(ValueError):
            SttSidecar(host="0.0.0.0", port=0, env={})
        with self.assertRaises(ValueError):
            SttSidecar(host="192.168.1.10", port=0, env={})

        srv = SttSidecar(host="0.0.0.0", port=0, token="lan-required-token", env={})
        self._servers.append(srv)
        self.assertEqual(srv.config.lan_token, "lan-required-token")

        srv2 = SttSidecar(host="0.0.0.0", port=0, env={}, allow_unauth_lan=True)
        self._servers.append(srv2)
        self.assertTrue(srv2.config.allow_unauth_lan)

    def test_token_from_env_allows_non_loopback(self):
        cfg = SttConfig(env={"STT_LAN_TOKEN": "env-token-xyz"}, host="0.0.0.0")
        self.assertEqual(cfg.lan_token, "env-token-xyz")
        srv = SttSidecar(config=cfg, port=0)
        self._servers.append(srv)
        self.assertTrue(srv.config.lan_token)

    def test_health_cors_and_auth_enforcement(self):
        backend = MockBackend("mock_ok", "texto autorizado")
        srv = self.start_sidecar(token="secret-lan-token", backends=[backend], env={})
        base = srv.base_url

        # Health stays reachable without auth.
        status, hdrs, body = http_request(base, "GET", "/health")
        self.assertEqual(status, 200)
        self.assertEqual(header(hdrs, "Access-Control-Allow-Origin"), "*")
        health = json.loads(body.decode("utf-8"))
        self.assertTrue(health["ok"])
        self.assertEqual(health["service"], SERVICE_NAME)
        self.assertTrue(health["auth_required"])
        self.assertEqual(health["backend_order"], ["mock_ok"])

        # OPTIONS preflight stays open.
        status, hdrs, _body = http_request(base, "OPTIONS", "/v1/audio/transcriptions")
        self.assertEqual(status, 204)
        self.assertEqual(header(hdrs, "Access-Control-Allow-Origin"), "*")

        ctype, mp_body = make_multipart({"model": "whisper-large-v3-turbo"})
        post_headers = {"Content-Type": ctype}

        status, hdrs, body = http_request(base, "POST", "/v1/audio/transcriptions", body=mp_body, headers=post_headers)
        self.assertEqual(status, 401)
        self.assertTrue((header(hdrs, "WWW-Authenticate") or "").lower().startswith("bearer"))
        self.assertFalse(json.loads(body.decode("utf-8"))["ok"])

        bad_headers = dict(post_headers)
        bad_headers["Authorization"] = "Bearer wrong-token"
        status, _hdrs, _body = http_request(base, "POST", "/v1/audio/transcriptions", body=mp_body, headers=bad_headers)
        self.assertEqual(status, 401)
        self.assertEqual(len(backend.calls), 0)

        ok_headers = dict(post_headers)
        ok_headers["Authorization"] = "Bearer secret-lan-token"
        status, _hdrs, body = http_request(base, "POST", "/v1/audio/transcriptions", body=mp_body, headers=ok_headers)
        self.assertEqual(status, 200)
        result = json.loads(body.decode("utf-8"))
        self.assertEqual(result["text"], "texto autorizado")
        self.assertEqual(result["backend"], "mock_ok")
        self.assertEqual(len(backend.calls), 1)


class TranscriptionFlowTests(_ServerTestCase):
    def test_mock_transcription_flow(self):
        backend = MockBackend("mock_ok", "abrí el webview")
        srv = self.start_sidecar(backends=[backend], env={})
        base = srv.base_url

        status, hdrs, body = http_request(base, "GET", "/health")
        self.assertEqual(status, 200)
        health = json.loads(body.decode("utf-8"))
        self.assertTrue(health["ok"])
        self.assertEqual(health["service"], SERVICE_NAME)
        self.assertIn("whisper_cpp", health["backends"])
        self.assertIn("onnx_asr", health["backends"])
        self.assertIn("faster_whisper", health["backends"])

        ctype, mp_body = make_multipart(
            {
                "model": "whisper-large-v3-turbo",
                "prompt": "Godot, GDScript",
                "response_format": "json",
            }
        )
        status, _hdrs, body = http_request(
            base,
            "POST",
            "/v1/audio/transcriptions",
            body=mp_body,
            headers={"Content-Type": ctype, "Accept": "application/json"},
        )
        self.assertEqual(status, 200)
        result = json.loads(body.decode("utf-8"))
        self.assertEqual(result["text"], "abrí el webview")
        self.assertEqual(result["backend"], "mock_ok")
        self.assertEqual(result["model"], "whisper-large-v3-turbo")
        self.assertTrue(result["ok"])
        self.assertEqual(len(backend.calls), 1)
        call = backend.calls[0]
        self.assertEqual(call["fields"]["model"], "whisper-large-v3-turbo")
        self.assertEqual(call["fields"]["prompt"], "Godot, GDScript")
        self.assertEqual(call["upload"]["data"], FAKE_WAV)
        self.assertEqual(call["upload"]["filename"], "audio.wav")

    def test_failover_to_second_backend(self):
        failing = MockBackend("first_fail", error="upstream_unreachable")
        second = MockBackend("second_ok", "texto de respaldo")
        srv = self.start_sidecar(backends=[failing, second], env={})
        ctype, mp_body = make_multipart({"model": "whisper-large-v3-turbo"})
        status, _hdrs, body = http_request(
            srv.base_url,
            "POST",
            "/v1/audio/transcriptions",
            body=mp_body,
            headers={"Content-Type": ctype},
        )
        self.assertEqual(status, 200)
        result = json.loads(body.decode("utf-8"))
        self.assertEqual(result["text"], "texto de respaldo")
        self.assertEqual(result["backend"], "second_ok")
        self.assertEqual(len(failing.calls), 1)
        self.assertEqual(len(second.calls), 1)

        status, _hdrs, body = http_request(srv.base_url, "GET", "/health")
        health = json.loads(body.decode("utf-8"))
        self.assertEqual(health["last_errors"].get("first_fail"), "upstream_unreachable")

    def test_all_backends_fail_returns_502(self):
        failing = MockBackend("only_fail", error="boom")
        srv = self.start_sidecar(backends=[failing], env={})
        ctype, mp_body = make_multipart({"model": "whisper-large-v3-turbo"})
        status, _hdrs, body = http_request(
            srv.base_url,
            "POST",
            "/v1/audio/transcriptions",
            body=mp_body,
            headers={"Content-Type": ctype},
        )
        self.assertEqual(status, 502)
        result = json.loads(body.decode("utf-8"))
        self.assertFalse(result["ok"])
        self.assertEqual(result["error"], "all_stt_backends_failed")
        self.assertEqual(result["attempts"].get("only_fail"), "boom")

    def test_missing_file_returns_400(self):
        backend = MockBackend("mock_ok")
        srv = self.start_sidecar(backends=[backend], env={})
        ctype, mp_body = make_multipart({"model": "whisper"}, file_bytes=None)
        status, _hdrs, body = http_request(
            srv.base_url,
            "POST",
            "/v1/audio/transcriptions",
            body=mp_body,
            headers={"Content-Type": ctype},
        )
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(body.decode("utf-8"))["error"], "missing_file")
        self.assertEqual(len(backend.calls), 0)

    def test_empty_file_returns_400(self):
        srv = self.start_sidecar(backends=[MockBackend()], env={})
        ctype, mp_body = make_multipart({"model": "whisper"}, file_bytes=b"")
        status, _hdrs, body = http_request(
            srv.base_url,
            "POST",
            "/v1/audio/transcriptions",
            body=mp_body,
            headers={"Content-Type": ctype},
        )
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(body.decode("utf-8"))["error"], "empty_file")

    def test_wrong_content_type_and_unknown_paths(self):
        srv = self.start_sidecar(backends=[MockBackend()], env={})
        status, _hdrs, body = http_request(
            srv.base_url,
            "POST",
            "/v1/audio/transcriptions",
            body=b'{"not":"multipart"}',
            headers={"Content-Type": "application/json"},
        )
        self.assertEqual(status, 400)
        self.assertIn("invalid_multipart", json.loads(body.decode("utf-8"))["error"])

        status, _hdrs, _body = http_request(srv.base_url, "GET", "/v1/unknown")
        self.assertEqual(status, 404)
        status, _hdrs, _body = http_request(srv.base_url, "PUT", "/v1/audio/transcriptions", body=b"")
        self.assertEqual(status, 405)

    def test_payload_too_large_returns_413(self):
        cfg = SttConfig(env={}, max_body_bytes=1024)
        srv = SttSidecar(config=cfg, port=0, backends=[MockBackend()])
        self._servers.append(srv)
        srv.start()
        conn = http.client.HTTPConnection("127.0.0.1", srv.port, timeout=10)
        try:
            conn.putrequest("POST", "/v1/audio/transcriptions")
            conn.putheader("Content-Type", "multipart/form-data; boundary=abc")
            conn.putheader("Content-Length", "4096")
            conn.endheaders()
            resp = conn.getresponse()
            self.assertEqual(resp.status, 413)
            payload = json.loads(resp.read().decode("utf-8"))
            self.assertEqual(payload["error"], "payload_too_large")
            self.assertEqual(payload["max_bytes"], 1024)
        finally:
            conn.close()


class UpstreamBackendTests(_ServerTestCase):
    def test_whisper_cpp_proxy_flow(self):
        def responder(fields, files, headers, state):
            return 200, {"text": "texto desde whisper vulkan"}

        upstream_url, state = self.start_capture_server(responder)
        cfg = SttConfig(
            env={},
            whisper_cpp_url=upstream_url,
            whisper_cpp_api_key="whisper-secret",
            enable_onnx_asr=False,
            enable_faster_whisper=False,
        )
        srv = self.start_sidecar(config=cfg, backends=None)
        ctype, mp_body = make_multipart(
            {
                "model": "whisper-large-v3-turbo",
                "prompt": "Godot, OpenXR, chequeá",
                "response_format": "json",
                "temperature": "0",
            }
        )
        status, _hdrs, body = http_request(
            srv.base_url,
            "POST",
            "/v1/audio/transcriptions",
            body=mp_body,
            headers={"Content-Type": ctype},
        )
        self.assertEqual(status, 200)
        result = json.loads(body.decode("utf-8"))
        self.assertEqual(result["text"], "texto desde whisper vulkan")
        self.assertEqual(result["backend"], "whisper_cpp")
        self.assertEqual(result["model"], "whisper-large-v3-turbo")

        self.assertEqual(len(state["requests"]), 1)
        req = state["requests"][0]
        self.assertEqual(req["path"], "/v1/audio/transcriptions")
        self.assertEqual(req["headers"].get("authorization"), "Bearer whisper-secret")
        self.assertEqual(req["fields"].get("prompt"), "Godot, OpenXR, chequeá")
        self.assertEqual(req["fields"].get("model"), "whisper-large-v3-turbo")
        self.assertNotIn("language", req["fields"])
        self.assertEqual(req["files"]["file"]["data"], FAKE_WAV)
        self.assertEqual(req["files"]["file"]["filename"], "audio.wav")

    def test_default_backend_order_and_health(self):
        upstream_url, _state = self.start_capture_server(lambda f, fl, h, s: (200, {"text": "ok"}))
        cfg = SttConfig(
            env={},
            whisper_cpp_url=upstream_url,
            enable_onnx_asr=False,
            enable_faster_whisper=False,
            openai_api_key="oa-key",
            groq_api_key="gq-key",
        )
        srv = self.start_sidecar(config=cfg, backends=None)
        health = srv.health()
        self.assertEqual(
            health["backend_order"],
            ["whisper_cpp", "onnx_asr", "faster_whisper", "cloud_openai", "cloud_groq"],
        )
        self.assertEqual(
            health["backends"],
            {
                "whisper_cpp": True,
                "onnx_asr": False,
                "faster_whisper": False,
                "cloud_openai": True,
                "cloud_groq": True,
            },
        )
        cfg_groq = SttConfig(env={}, cloud_provider="groq", openai_api_key="oa", groq_api_key="gq")
        srv_groq = self.start_sidecar(config=cfg_groq, backends=None)
        order = srv_groq.health()["backend_order"]
        self.assertLess(order.index("cloud_groq"), order.index("cloud_openai"))

    def test_cloud_relay_failover_openai_to_groq(self):
        def openai_responder(fields, files, headers, state):
            return 500, {"error": {"message": "simulated openai failure"}}

        def groq_responder(fields, files, headers, state):
            return 200, {"text": "respuesta desde groq"}

        openai_url, openai_state = self.start_capture_server(openai_responder)
        groq_url, groq_state = self.start_capture_server(groq_responder)
        dead_port = _dead_local_port()
        cfg = SttConfig(
            env={},
            whisper_cpp_url=f"http://127.0.0.1:{dead_port}",
            enable_onnx_asr=False,
            enable_faster_whisper=False,
            openai_api_key="oa-secret",
            openai_url=openai_url + "/v1/audio/transcriptions",
            groq_api_key="gq-secret",
            groq_url=groq_url + "/openai/v1/audio/transcriptions",
            timeout_s=5.0,
        )
        backends = [
            WhisperCppBackend(cfg),
            CloudRelayBackend(cfg, "openai"),
            CloudRelayBackend(cfg, "groq"),
        ]
        srv = self.start_sidecar(config=cfg, backends=backends)
        ctype, mp_body = make_multipart(
            {
                "model": "whisper-large-v3-turbo",
                "prompt": "Godot, MCP, abrí",
                "language": "es",
            }
        )
        status, _hdrs, body = http_request(
            srv.base_url,
            "POST",
            "/v1/audio/transcriptions",
            body=mp_body,
            headers={"Content-Type": ctype},
        )
        self.assertEqual(status, 200)
        result = json.loads(body.decode("utf-8"))
        self.assertEqual(result["text"], "respuesta desde groq")
        self.assertEqual(result["backend"], "cloud_groq")

        self.assertEqual(len(openai_state["requests"]), 1)
        oa_req = openai_state["requests"][0]
        self.assertEqual(oa_req["path"], "/v1/audio/transcriptions")
        self.assertEqual(oa_req["headers"].get("authorization"), "Bearer oa-secret")
        self.assertEqual(oa_req["fields"].get("model"), "gpt-4o-mini-transcribe")
        self.assertEqual(oa_req["fields"].get("prompt"), "Godot, MCP, abrí")
        self.assertEqual(oa_req["fields"].get("language"), "es")
        self.assertEqual(oa_req["files"]["file"]["data"], FAKE_WAV)

        self.assertEqual(len(groq_state["requests"]), 1)
        gq_req = groq_state["requests"][0]
        self.assertEqual(gq_req["path"], "/openai/v1/audio/transcriptions")
        self.assertEqual(gq_req["headers"].get("authorization"), "Bearer gq-secret")
        self.assertEqual(gq_req["fields"].get("model"), "whisper-large-v3-turbo")
        self.assertEqual(gq_req["fields"].get("language"), "es")
        self.assertEqual(gq_req["files"]["file"]["data"], FAKE_WAV)

    def test_cloud_relay_auto_language_omitted(self):
        def openai_responder(fields, files, headers, state):
            return 200, {"text": "cloud openai ok"}

        openai_url, openai_state = self.start_capture_server(openai_responder)
        cfg = SttConfig(
            env={},
            whisper_cpp_url="",
            enable_onnx_asr=False,
            enable_faster_whisper=False,
            openai_api_key="oa-secret",
            openai_url=openai_url + "/v1/audio/transcriptions",
            timeout_s=5.0,
        )
        srv = self.start_sidecar(config=cfg, backends=None)
        ctype, mp_body = make_multipart({"model": "gpt-4o-mini-transcribe", "language": "auto"})
        status, _hdrs, body = http_request(
            srv.base_url,
            "POST",
            "/v1/audio/transcriptions",
            body=mp_body,
            headers={"Content-Type": ctype},
        )
        self.assertEqual(status, 200)
        result = json.loads(body.decode("utf-8"))
        self.assertEqual(result["text"], "cloud openai ok")
        self.assertEqual(result["backend"], "cloud_openai")
        self.assertEqual(len(openai_state["requests"]), 1)
        self.assertNotIn("language", openai_state["requests"][0]["fields"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
