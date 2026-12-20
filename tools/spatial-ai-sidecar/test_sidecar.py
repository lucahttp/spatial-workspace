#!/usr/bin/env python3
"""In-process integration tests for the Spatial AI LAN sidecar.

Uses only the Python standard library. Starts the server on 127.0.0.1 with an
OS-assigned ephemeral port, exercises all endpoints without any network/model
credentials, and exits 0 printing SPATIAL_SIDECAR_TESTS_OK on success.
"""

from __future__ import annotations

import base64
import copy
import http.client
import json
import os
import sys
import traceback
import urllib.error
import urllib.request

# Ensure the sibling server module is importable regardless of cwd.
HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

from server import MAX_BODY_BYTES, SidecarConfig, SidecarServer  # noqa: E402

CONFIG_ENV_KEYS = (
    "SPATIAL_SIDECAR_HOST",
    "SPATIAL_SIDECAR_PORT",
    "SPATIAL_LAN_TOKEN",
    "SPATIAL_ALLOW_UNAUTH_LAN",
    "SPATIAL_VLM_BASE_URL",
    "SPATIAL_VLM_MODEL",
    "SPATIAL_VLM_API_KEY",
    "GEMINI_API_KEY",
    "GEMINI_SPATIAL_MODEL",
    "SPATIAL_3D_UPSTREAM_URL",
)


def expect(condition, message):
    if not condition:
        raise AssertionError(message)


def http_request(base_url, method, path, payload=None, raw_body=None, headers=None, timeout=10):
    hdrs = dict(headers or {})
    data = None
    if raw_body is not None:
        data = raw_body
        hdrs.setdefault("Content-Type", "application/json")
    elif payload is not None:
        data = json.dumps(payload).encode("utf-8")
        hdrs.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(base_url + path, data=data, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            body = resp.read()
            return resp.status, dict(resp.headers.items()), body
    except urllib.error.HTTPError as exc:
        body = exc.read()
        return exc.code, dict(exc.headers.items()), body


def parse_json(body, label):
    try:
        return json.loads(body.decode("utf-8"))
    except Exception as exc:
        raise AssertionError(f"{label}: response was not valid JSON: {exc}; body={body[:200]!r}")


def header(headers, name):
    for key, value in headers.items():
        if key.lower() == name.lower():
            return value
    return None


def make_observation():
    return {
        "schema": "xr.observation.v1",
        "timestamp_ms": 1797261123456,
        "session_id": "s_test_sidecar",
        "image_jpeg_base64": base64.b64encode(b"\xff\xd8\xff\xd9").decode("ascii"),
        "camera_pose": {
            "translation_m": [0.0, 1.6, 0.0],
            "rotation_xyzw": [0.0, 0.0, 0.0, 1.0],
        },
        "intrinsics": {
            "fx": 640.0,
            "fy": 640.0,
            "cx": 640.0,
            "cy": 360.0,
            "width": 1280,
            "height": 720,
        },
        "local_tracks": [
            {
                "local_id": "local-table",
                "label": "table",
                "center_m": [0.0, 0.75, 1.9],
                "size_m": [1.2, 0.75, 1.4],
                "confidence": 0.95,
            },
            {
                "local_id": "local-cup",
                "label": "cup",
                "center_m": [0.12, 1.17, 1.6],
                "size_m": [0.08, 0.09, 0.08],
                "confidence": 0.90,
            },
            {
                "local_id": "local-bottle",
                "label": "bottle",
                "center_m": [-0.18, 1.235, 1.8],
                "size_m": [0.07, 0.22, 0.07],
                "confidence": 0.88,
            },
            {
                "local_id": "local-lamp",
                "label": "lamp",
                "center_m": [0.12, 1.375, 2.3],
                "size_m": [0.20, 0.50, 0.20],
                "confidence": 0.86,
            },
        ],
        "tasks": ["detect_and_ground"],
    }


def run_tests():
    saved_env = {key: os.environ.get(key) for key in CONFIG_ENV_KEYS}
    servers = []
    token_server = None
    try:
        # Keep tests hermetic: no real providers or pre-existing auth token.
        for key in CONFIG_ENV_KEYS:
            os.environ.pop(key, None)
        os.environ["SPATIAL_SIDECAR_HOST"] = "127.0.0.1"

        server = SidecarServer(host="127.0.0.1", port=0)
        servers.append(server)
        server.start()
        base = f"http://127.0.0.1:{server.port}"
        expect(isinstance(server.port, int) and server.port > 0, "ephemeral port was not assigned")

        # --- GET /health -------------------------------------------------
        status, hdrs, body = http_request(base, "GET", "/health")
        expect(status == 200, f"/health expected 200, got {status}")
        expect(header(hdrs, "Access-Control-Allow-Origin") == "*", "/health missing CORS origin")
        health = parse_json(body, "/health")
        expect(health.get("ok") is True, "/health ok must be true")
        expect(health.get("service") == "spatial-ai-sidecar", "/health service mismatch")
        backends = health.get("backends") or {}
        expect(set(backends.keys()) == {"vlm_lan", "gemini_cloud", "spatial_3d"}, "health backends keys")
        expect(health.get("scene_graph_version") == 0, "initial scene graph version must be 0")
        expect(health.get("objects_count") == 0, "initial objects_count must be 0")
        print("ok health")

        # --- OPTIONS /v1/observe (CORS preflight) ------------------------
        status, hdrs, body = http_request(base, "OPTIONS", "/v1/observe")
        expect(status == 204, f"OPTIONS expected 204, got {status}")
        expect(header(hdrs, "Access-Control-Allow-Origin") == "*", "OPTIONS missing CORS origin")
        allow_headers = (header(hdrs, "Access-Control-Allow-Headers") or "").lower()
        expect("authorization" in allow_headers and "content-type" in allow_headers, "OPTIONS allow headers")
        allow_methods = (header(hdrs, "Access-Control-Allow-Methods") or "").upper()
        expect("POST" in allow_methods and "GET" in allow_methods, "OPTIONS allow methods")
        print("ok options-cors")

        # --- First observation -------------------------------------------
        observation = make_observation()
        status, hdrs, body = http_request(base, "POST", "/v1/observe", payload=observation)
        expect(status == 200, f"POST /v1/observe expected 200, got {status}: {body[:300]!r}")
        expect(header(hdrs, "Access-Control-Allow-Origin") == "*", "observe missing CORS origin")
        result1 = parse_json(body, "observe#1")
        expect(result1.get("ok") is True, "observe ok must be true")
        expect(result1.get("schema") == "xr.observation.result.v1", "observe schema mismatch")
        expect(result1.get("cached") is False, "first observe must not be cached")
        expect(isinstance(result1.get("source"), str) and result1["source"], "observe source missing")
        expect(isinstance(result1.get("detections_2d"), list), "detections_2d must be a list")
        objects_3d = result1.get("objects_3d")
        expect(isinstance(objects_3d, list) and len(objects_3d) == 4, "objects_3d should contain 4 local objects")
        version1 = result1.get("scene_graph_version")
        expect(isinstance(version1, int) and version1 >= 1, "scene_graph_version must be >= 1")
        relations = result1.get("relations")
        expect(isinstance(relations, list) and len(relations) > 0, "relations must be non-empty")
        rel_types = {rel.get("relation") for rel in relations}
        expect("on_top_of" in rel_types, "expected on_top_of relation from synthetic tracks")
        expect("under" in rel_types, "expected under relation from synthetic tracks")
        expect("next_to" in rel_types, "expected next_to relation from synthetic tracks")
        expect("in_front_of" in rel_types, "expected in_front_of relation from synthetic tracks")
        for node in objects_3d:
            expect(node.get("geometry_authority") == "local", "local tracks must keep metric authority")
            expect(isinstance(node.get("center_m"), list) and len(node["center_m"]) == 3, "node center_m shape")
            expect(isinstance(node.get("size_m"), list) and len(node["size_m"]) == 3, "node size_m shape")
            expect(isinstance(node.get("confidence"), (int, float)), "node confidence")
        print("ok observe-initial")

        # --- Second identical observation: pose-gated cache --------------
        status, _hdrs, body = http_request(base, "POST", "/v1/observe", payload=copy.deepcopy(observation))
        expect(status == 200, f"second observe expected 200, got {status}")
        result2 = parse_json(body, "observe#2")
        expect(result2.get("cached") is True, "second identical observe must hit pose-gated cache")
        expect(result2.get("scene_graph_version") == version1, "cached observe must not bump version")
        expect(len(result2.get("objects_3d", [])) == 4, "cached observe objects_3d mismatch")
        print("ok observe-cached")

        # --- Force bypasses cache and keeps stable object ids ------------
        forced = copy.deepcopy(observation)
        forced["force"] = True
        status, _hdrs, body = http_request(base, "POST", "/v1/observe", payload=forced)
        expect(status == 200, f"forced observe expected 200, got {status}")
        result3 = parse_json(body, "observe#3")
        expect(result3.get("cached") is False, "force:true must bypass cache")
        version3 = result3.get("scene_graph_version")
        expect(version3 == version1 + 1, "forced observe should increment scene graph version")
        ids_before = {n["id"] for n in objects_3d}
        ids_after = {n["id"] for n in result3.get("objects_3d", [])}
        expect(ids_before == ids_after, "local track fusion must preserve object ids")
        print("ok observe-force")

        # --- GET /v1/scene-graph -----------------------------------------
        status, _hdrs, body = http_request(base, "GET", "/v1/scene-graph")
        expect(status == 200, f"GET /v1/scene-graph expected 200, got {status}")
        graph = parse_json(body, "scene-graph")
        expect(graph.get("ok") is True, "scene graph ok must be true")
        expect(graph.get("version") == version3, "scene graph version mismatch")
        expect(isinstance(graph.get("updated_ms"), int) and graph["updated_ms"] > 0, "updated_ms missing")
        expect(len(graph.get("nodes", [])) == 4, "scene graph nodes count")
        expect(len(graph.get("relations", [])) == len(result3.get("relations", [])), "scene graph relations count")
        print("ok scene-graph")

        # --- POST /v1/spatiallm and /v1/reconstruct (local fallback) -----
        status, _hdrs, body = http_request(base, "POST", "/v1/spatiallm", payload={"room_id": "test"})
        expect(status == 200, f"POST /v1/spatiallm expected 200, got {status}")
        spatial = parse_json(body, "spatiallm")
        expect(spatial.get("ok") is True, "spatiallm ok must be true")
        expect(isinstance(spatial.get("walls"), list) and len(spatial["walls"]) == 4, "spatiallm walls")
        expect(isinstance(spatial.get("doors"), list), "spatiallm doors list")
        expect(isinstance(spatial.get("windows"), list), "spatiallm windows list")
        expect(isinstance(spatial.get("objects"), list) and len(spatial["objects"]) == 4, "spatiallm objects")
        for wall in spatial["walls"]:
            expect(isinstance(wall.get("center_m"), list) and len(wall["center_m"]) == 3, "wall center")
            expect(isinstance(wall.get("size_m"), list) and len(wall["size_m"]) == 3, "wall size")
        status, _hdrs, body = http_request(base, "POST", "/v1/reconstruct", payload={})
        expect(status == 200, f"POST /v1/reconstruct expected 200, got {status}")
        recon = parse_json(body, "reconstruct")
        expect(recon.get("ok") is True and len(recon.get("walls", [])) == 4, "reconstruct layout")
        expect(isinstance(recon.get("objects"), list), "reconstruct objects")
        print("ok spatiallm-reconstruct")

        # --- Reset -------------------------------------------------------
        status, _hdrs, body = http_request(base, "POST", "/v1/scene-graph/reset")
        expect(status == 200, f"POST /v1/scene-graph/reset expected 200, got {status}")
        reset = parse_json(body, "reset")
        expect(reset.get("ok") is True, "reset ok must be true")
        reset_version = reset.get("version")
        expect(isinstance(reset_version, int) and reset_version == version3 + 1, "reset should increment version")
        status, _hdrs, body = http_request(base, "GET", "/v1/scene-graph")
        graph_after = parse_json(body, "scene-graph-after-reset")
        expect(graph_after.get("version") == reset_version, "version after reset")
        expect(graph_after.get("nodes") == [], "nodes after reset")
        expect(graph_after.get("relations") == [], "relations after reset")
        # Reset clears keyframe cache too.
        status, _hdrs, body = http_request(base, "POST", "/v1/observe", payload=copy.deepcopy(observation))
        expect(status == 200, "observe after reset expected 200")
        result_after_reset = parse_json(body, "observe-after-reset")
        expect(result_after_reset.get("cached") is False, "cache must be cleared on reset")
        expect(result_after_reset.get("scene_graph_version") == reset_version + 1, "version after reset observe")
        expect(len(result_after_reset.get("objects_3d", [])) == 4, "objects after reset observe")
        print("ok reset")

        # --- Invalid JSON / schema -> 400 --------------------------------
        status, _hdrs, body = http_request(
            base, "POST", "/v1/observe", raw_body=b"{not valid json", headers={"Content-Type": "application/json"}
        )
        expect(status == 400, f"invalid JSON expected 400, got {status}")
        err = parse_json(body, "invalid-json")
        expect(err.get("ok") is False, "invalid JSON must return ok:false")
        bad_schema = make_observation()
        bad_schema["schema"] = "xr.observation.v0"
        status, _hdrs, body = http_request(base, "POST", "/v1/observe", payload=bad_schema)
        expect(status == 400, f"invalid schema expected 400, got {status}")
        err2 = parse_json(body, "invalid-schema")
        expect(err2.get("ok") is False, "invalid schema must return ok:false")
        status, _hdrs, body = http_request(base, "POST", "/v1/observe", raw_body=b"[]")
        expect(status == 400, f"non-object JSON expected 400, got {status}")
        print("ok bad-requests")

        # --- 413 body limit (send only oversized Content-Length header) --
        # Raw socket/HTTPConnection avoids allocating >10 MB in the test.
        conn = http.client.HTTPConnection("127.0.0.1", server.port, timeout=10)
        try:
            conn.putrequest("POST", "/v1/observe")
            conn.putheader("Content-Type", "application/json")
            conn.putheader("Authorization", "Bearer unused")
            conn.putheader("Content-Length", str(MAX_BODY_BYTES + 1))
            conn.endheaders()
            resp = conn.getresponse()
            expect(resp.status == 413, f"oversized body expected 413, got {resp.status}")
            resp.read()
        finally:
            conn.close()
        print("ok payload-limit")

        # --- Bearer token guard (SPATIAL_LAN_TOKEN) ----------------------
        os.environ["SPATIAL_LAN_TOKEN"] = "lan-test-token-9f2a"
        token_server = SidecarServer(host="127.0.0.1", port=0)
        servers.append(token_server)
        token_server.start()
        tbase = f"http://127.0.0.1:{token_server.port}"
        expect(token_server.config.lan_token == "lan-test-token-9f2a", "token env not picked up")

        status, hdrs, _body = http_request(tbase, "GET", "/v1/scene-graph")
        expect(status == 401, f"unauthorized GET meant 401, got {status}")
        expect((header(hdrs, "WWW-Authenticate") or "").lower().startswith("bearer"), "401 missing WWW-Authenticate")
        expect(header(hdrs, "Access-Control-Allow-Origin") == "*", "401 missing CORS headers")

        status, _hdrs, _body = http_request(tbase, "POST", "/v1/observe", payload=make_observation())
        expect(status == 401, f"unauthorized POST meant 401, got {status}")

        status, _hdrs, _body = http_request(
            tbase, "GET", "/v1/scene-graph", headers={"Authorization": "Bearer wrong-token"}
        )
        expect(status == 401, f"wrong token expected 401, got {status}")

        status, _hdrs, body = http_request(
            tbase, "GET", "/v1/scene-graph", headers={"Authorization": "Bearer lan-test-token-9f2a"}
        )
        expect(status == 200, f"authorized GET expected 200, got {status}")
        auth_graph = parse_json(body, "token-scene-graph")
        expect(auth_graph.get("ok") is True, "authorized scene graph ok")

        status, _hdrs, body = http_request(
            tbase, "POST", "/v1/observe", payload=make_observation(),
            headers={"Authorization": "Bearer lan-test-token-9f2a"},
        )
        expect(status == 200, f"authorized observe expected 200, got {status}")
        auth_obs = parse_json(body, "token-observe")
        expect(auth_obs.get("ok") is True and len(auth_obs.get("objects_3d", [])) == 4, "authorized observe result")

        status, _hdrs, _body = http_request(tbase, "OPTIONS", "/v1/observe")
        expect(status == 204, f"OPTIONS must stay unauthenticated 204, got {status}")

        status, _hdrs, body = http_request(tbase, "GET", "/health")
        expect(status == 200, f"health should remain reachable, got {status}")
        print("ok auth-token")

        # --- Security defaults: loopback default & LAN requires token ----
        default_cfg = SidecarConfig(env={})
        expect(default_cfg.host == "127.0.0.1", f"default host must be 127.0.0.1, got {default_cfg.host}")
        lan_rejected = False
        try:
            SidecarServer(host="0.0.0.0", port=0, env={})
        except ValueError:
            lan_rejected = True
        expect(lan_rejected, "binding 0.0.0.0 without SPATIAL_LAN_TOKEN must raise ValueError")
        lan_with_token = SidecarServer(host="0.0.0.0", port=0, token="lan-required-token", env={})
        servers.append(lan_with_token)
        expect(lan_with_token.config.lan_token == "lan-required-token", "LAN server with token allowed")
        print("ok security-defaults")

    finally:
        for srv in reversed(servers):
            try:
                srv.shutdown()
            except Exception:
                traceback.print_exc()
        for key, value in saved_env.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value


def main():
    try:
        run_tests()
    except Exception as exc:
        print(f"SPATIAL_SIDECAR_TESTS_FAILED: {exc}", file=sys.stderr)
        traceback.print_exc()
        return 1
    print("SPATIAL_SIDECAR_TESTS_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
