class_name SpatialSttClient
extends Node
## Unified 3-tier bilingual ES/EN Speech-to-Text client with automatic failover:
##   Tier 1 (`on_device`): PICO 4 Ultra Sherpa-ONNX Parakeet TDT 0.6B v3 via
##       `SpatialAndroidSurfaceBridge.transcribePcm16` (reflection-safe optional AAR).
##   Tier 2 (`lan`): OpenAI-compatible multipart POST to the PC LAN STT sidecar
##       (`<stt_lan_url>/v1/audio/transcriptions`, whisper-server Vulkan / ONNX / faster-whisper).
##   Tier 3 (`cloud`): direct OpenAI `gpt-4o-mini-transcribe` or Groq `whisper-large-v3-turbo`.
##
## Configuration is loaded from `spatial_workspace_secrets.json`, `cloud_ai_config.json`,
## `SpatialSettingsManager` keys (`stt_provider_mode`, `stt_lan_url`, `stt_model`) and
## environment variables (`STT_LAN_URL`, `STT_LAN_TOKEN`, `OPENAI_API_KEY`, `GROQ_API_KEY`).
## No secrets are stored in this file.

signal transcription_started(tier: String)
signal transcription_ready(text: String, tier: String, latency_ms: int)
signal transcription_failed(reason: String)

const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")

const DEFAULT_PROVIDER_MODE := "auto"
const DEFAULT_LAN_URL := "http://127.0.0.1:8178"
const DEFAULT_LAN_MODEL := "whisper-large-v3-turbo"
const DEFAULT_LAN_TIMEOUT_SEC := 12.0
const DEFAULT_CLOUD_TIMEOUT_SEC := 45.0

const OPENAI_TRANSCRIBE_URL := "https://api.openai.com/v1/audio/transcriptions"
const DEFAULT_OPENAI_MODEL := "gpt-4o-mini-transcribe"
const GROQ_TRANSCRIBE_URL := "https://api.groq.com/openai/v1/audio/transcriptions"
const DEFAULT_GROQ_MODEL := "whisper-large-v3-turbo"

const BILINGUAL_PROMPT := "Godot, GDScript, OpenXR, PICO 4 Ultra, OpenCode, DeepSeek, MCP, WebView, OpenSCAD, diff, commit, branch, terminal, chequeá, abrí, cerrá, mové, escalá."
const ONDEVICE_SAMPLE_RATE := 16000
const TRANSCRIPTIONS_PATH := "/v1/audio/transcriptions"
const ANDROID_BRIDGE_CLASS := "com.godot.game.SpatialAndroidSurfaceBridge"
const ANDROID_SINGLETON_NAME := "SpatialAndroidSurface"

const SECRETS_PATHS := [
	"user://spatial_workspace_secrets.json",
	"/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/spatial_workspace_secrets.json",
	"/sdcard/spatial_workspace_secrets.json",
	"/sdcard/Download/spatial_workspace_secrets.json",
	"/sdcard/Download/spatial_secrets.json",
	"res://secrets.json",
]

const CLOUD_CONFIG_PATHS := [
	"user://cloud_ai_config.json",
	"/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/cloud_ai_config.json",
]

# --- Public configuration -------------------------------------------------
var stt_provider_mode: String = DEFAULT_PROVIDER_MODE
var stt_lan_url: String = DEFAULT_LAN_URL
var stt_lan_token: String = ""
var stt_model: String = DEFAULT_LAN_MODEL
var stt_prompt: String = BILINGUAL_PROMPT
var stt_language: String = "auto"
var stt_cloud_provider: String = "auto"
var openai_api_key: String = ""
var openai_stt_url: String = OPENAI_TRANSCRIBE_URL
var openai_stt_model: String = DEFAULT_OPENAI_MODEL
var groq_api_key: String = ""
var groq_stt_url: String = GROQ_TRANSCRIBE_URL
var groq_stt_model: String = DEFAULT_GROQ_MODEL
var stt_lan_timeout_sec: float = DEFAULT_LAN_TIMEOUT_SEC
var stt_cloud_timeout_sec: float = DEFAULT_CLOUD_TIMEOUT_SEC

# --- Internal state -------------------------------------------------------
var _config_loaded: bool = false
var _android_bridge: Object = null

var _in_flight: bool = false
var _attempts: Array[Dictionary] = []
var _attempt_index: int = 0
var _attempt_errors: PackedStringArray = PackedStringArray()
var _active_http: HTTPRequest = null
var _wav_bytes: PackedByteArray = PackedByteArray()
var _context_hint: String = ""
var _request_started_ms: int = 0
var _current_tier: String = ""
var _current_provider: String = ""
var _last_tier: String = ""
var _last_text: String = ""
var _last_error: String = ""


func _ready() -> void:
	if not _config_loaded:
		reload_config()


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------


func _reset_config_defaults() -> void:
	stt_provider_mode = DEFAULT_PROVIDER_MODE
	stt_lan_url = DEFAULT_LAN_URL
	stt_lan_token = ""
	stt_model = DEFAULT_LAN_MODEL
	stt_prompt = BILINGUAL_PROMPT
	stt_language = "auto"
	stt_cloud_provider = "auto"
	openai_api_key = ""
	openai_stt_url = OPENAI_TRANSCRIBE_URL
	openai_stt_model = DEFAULT_OPENAI_MODEL
	groq_api_key = ""
	groq_stt_url = GROQ_TRANSCRIBE_URL
	groq_stt_model = DEFAULT_GROQ_MODEL
	stt_lan_timeout_sec = DEFAULT_LAN_TIMEOUT_SEC
	stt_cloud_timeout_sec = DEFAULT_CLOUD_TIMEOUT_SEC


## Reloads configuration from SpatialSettingsManager, cloud/secrets JSON files and env vars.
func reload_config() -> void:
	_reset_config_defaults()
	var settings_cfg: Dictionary = _load_settings_manager_dict()
	if not settings_cfg.is_empty():
		_apply_config_dict(settings_cfg)
	for path_var in CLOUD_CONFIG_PATHS:
		_merge_config_file(str(path_var))
	for path_var in SECRETS_PATHS:
		_merge_config_file(str(path_var))
	_apply_env_overrides()
	_config_loaded = true


## Programmatically overrides any subset of configuration keys (see README / `_apply_config_dict`).
func configure(cfg: Dictionary) -> void:
	_apply_config_dict(cfg)
	_config_loaded = true


func _apply_env_overrides() -> void:
	var v: String = OS.get_environment("STT_LAN_URL").strip_edges()
	if not v.is_empty():
		stt_lan_url = _normalize_base_url(v)
	v = OS.get_environment("STT_LAN_TOKEN").strip_edges()
	if not v.is_empty():
		stt_lan_token = v
	v = OS.get_environment("OPENAI_API_KEY").strip_edges()
	if not v.is_empty():
		openai_api_key = v
	v = OS.get_environment("GROQ_API_KEY").strip_edges()
	if not v.is_empty():
		groq_api_key = v
	v = OS.get_environment("STT_PROVIDER_MODE").strip_edges()
	if not v.is_empty():
		stt_provider_mode = v.to_lower()
	v = OS.get_environment("STT_MODEL").strip_edges()
	if not v.is_empty():
		stt_model = v
	v = OS.get_environment("STT_LAN_MODEL").strip_edges()
	if not v.is_empty():
		stt_model = v
	v = OS.get_environment("STT_CLOUD_PROVIDER").strip_edges()
	if not v.is_empty():
		stt_cloud_provider = v.to_lower()
	v = OS.get_environment("OPENAI_STT_MODEL").strip_edges()
	if not v.is_empty():
		openai_stt_model = v
	v = OS.get_environment("GROQ_STT_MODEL").strip_edges()
	if not v.is_empty():
		groq_stt_model = v
	v = OS.get_environment("OPENAI_STT_URL").strip_edges()
	if not v.is_empty():
		openai_stt_url = v
	v = OS.get_environment("GROQ_STT_URL").strip_edges()
	if not v.is_empty():
		groq_stt_url = v


func _load_settings_manager_dict() -> Dictionary:
	var out: Dictionary = {}
	if SpatialSettingsManagerScript == null:
		return out
	var mgr: Variant = SpatialSettingsManagerScript.new(false)
	if mgr == null or not (mgr is Object):
		return out
	var mgr_obj: Object = mgr as Object
	if not mgr_obj.has_method("get_setting"):
		return out
	for key_var in ["stt_provider_mode", "stt_lan_url", "stt_model"]:
		var key: String = str(key_var)
		var val: Variant = mgr_obj.call("get_setting", key, "")
		if val != null and not str(val).strip_edges().is_empty():
			out[key] = str(val).strip_edges()
	return out


func _merge_config_file(path: String) -> void:
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var raw: String = FileAccess.get_file_as_string(path)
	if raw.strip_edges().is_empty():
		return
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		_apply_config_dict(parsed as Dictionary)
		return
	# Tolerate KEY=VALUE .env style secret files.
	var env_dict: Dictionary = {}
	for line_var in raw.split("\n"):
		var line: String = str(line_var).strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var eq: int = line.find("=")
		if eq <= 0:
			continue
		var key: String = line.substr(0, eq).strip_edges()
		var val: String = line.substr(eq + 1).strip_edges()
		if val.length() >= 2:
			var quoted_double: bool = val.begins_with("\"") and val.ends_with("\"")
			var quoted_single: bool = val.begins_with("'") and val.ends_with("'")
			if quoted_double or quoted_single:
				val = val.substr(1, val.length() - 2)
		env_dict[key] = val
	if not env_dict.is_empty():
		_apply_config_dict(env_dict)


func _apply_config_dict(data: Dictionary) -> void:
	var norm: Dictionary = {}
	for k_var in data.keys():
		norm[str(k_var).strip_edges().to_lower()] = data[k_var]

	var v: String = _cfg_pick(norm, ["stt_provider_mode", "provider_mode", "stt_mode"])
	if not v.is_empty():
		stt_provider_mode = v.to_lower()
	v = _cfg_pick(norm, ["stt_lan_url", "lan_stt_url", "stt_url", "stt_lan_endpoint"])
	if not v.is_empty():
		stt_lan_url = _normalize_base_url(v)
	v = _cfg_pick(norm, ["stt_lan_token", "lan_stt_token", "stt_token"])
	if not v.is_empty():
		stt_lan_token = v
	v = _cfg_pick(norm, ["stt_model", "stt_lan_model", "lan_stt_model", "whisper_model"])
	if not v.is_empty():
		stt_model = v
	v = _cfg_pick(norm, ["stt_prompt"])
	if not v.is_empty():
		stt_prompt = v
	v = _cfg_pick(norm, ["stt_language"])
	if not v.is_empty():
		stt_language = v
	v = _cfg_pick(norm, ["stt_cloud_provider", "cloud_stt_provider"])
	if not v.is_empty():
		stt_cloud_provider = v.to_lower()
	v = _cfg_pick(norm, ["openai_api_key"])
	if not v.is_empty():
		openai_api_key = v
	v = _cfg_pick(norm, ["openai_stt_url", "stt_openai_url"])
	if not v.is_empty():
		openai_stt_url = v
	v = _cfg_pick(norm, ["openai_stt_model", "stt_openai_model"])
	if not v.is_empty():
		openai_stt_model = v
	v = _cfg_pick(norm, ["groq_api_key"])
	if not v.is_empty():
		groq_api_key = v
	v = _cfg_pick(norm, ["groq_stt_url", "stt_groq_url"])
	if not v.is_empty():
		groq_stt_url = v
	v = _cfg_pick(norm, ["groq_stt_model", "stt_groq_model"])
	if not v.is_empty():
		groq_stt_model = v
	var t: String = _cfg_pick(norm, ["stt_lan_timeout_sec"])
	if not t.is_empty() and t.is_valid_float():
		stt_lan_timeout_sec = clampf(t.to_float(), 1.0, 120.0)
	t = _cfg_pick(norm, ["stt_cloud_timeout_sec"])
	if not t.is_empty() and t.is_valid_float():
		stt_cloud_timeout_sec = clampf(t.to_float(), 2.0, 180.0)


static func _cfg_pick(data: Dictionary, keys: Array) -> String:
	for key_var in keys:
		var key: String = str(key_var)
		if data.has(key):
			var val: Variant = data[key]
			if val == null:
				continue
			var s: String = str(val).strip_edges()
			if not s.is_empty():
				return s
	return ""


static func _normalize_base_url(url: String) -> String:
	var u: String = url.strip_edges()
	if u.is_empty():
		return ""
	while u.ends_with("/"):
		u = u.substr(0, u.length() - 1)
	if not u.contains("://"):
		u = "http://" + u
	return u


static func build_transcriptions_url(base_url: String) -> String:
	var base: String = _normalize_base_url(base_url)
	if base.is_empty():
		return ""
	var lower: String = base.to_lower()
	if lower.ends_with(TRANSCRIPTIONS_PATH) or lower.ends_with("/audio/transcriptions"):
		return base
	return base + TRANSCRIPTIONS_PATH


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------


func is_transcribing() -> bool:
	return _in_flight


func transcribe_wav(wav_bytes: PackedByteArray, context_hint: String = "") -> void:
	if wav_bytes.is_empty():
		transcription_failed.emit("empty_audio")
		return
	if _in_flight:
		transcription_failed.emit("busy")
		return
	if not _config_loaded:
		reload_config()
	_wav_bytes = wav_bytes
	_context_hint = context_hint.strip_edges()
	_attempts = _build_attempt_plan()
	_attempt_index = 0
	_attempt_errors = PackedStringArray()
	_in_flight = true
	_request_started_ms = Time.get_ticks_msec()
	_try_next_attempt()


func get_status() -> Dictionary:
	var on_device_available: bool = is_on_device_available()
	return {
		"ok": true,
		"in_flight": _in_flight,
		"provider_mode": stt_provider_mode,
		"on_device": {
			"available": on_device_available,
			"sample_rate": ONDEVICE_SAMPLE_RATE,
			"model": "parakeet-tdt-0.6b-v3",
		},
		"lan": {
			"configured": not stt_lan_url.is_empty(),
			"url": build_transcriptions_url(stt_lan_url),
			"model": stt_model,
			"has_token": not stt_lan_token.is_empty(),
		},
		"cloud": {
			"openai_configured": not openai_api_key.is_empty(),
			"openai_model": openai_stt_model,
			"groq_configured": not groq_api_key.is_empty(),
			"groq_model": groq_stt_model,
			"preference": stt_cloud_provider,
		},
		"tiers_in_order": _plan_tier_names(_build_attempt_plan()),
		"prompt": stt_prompt,
		"language": stt_language,
		"last_tier": _last_tier,
		"last_text": _last_text,
		"last_error": _last_error,
	}


# ---------------------------------------------------------------------------
# Tier 1: on-device PICO Sherpa-ONNX Parakeet (Android bridge)
# ---------------------------------------------------------------------------


func _get_on_device_bridge() -> Variant:
	if OS.get_name() != "Android":
		return null
	if Engine.has_singleton(ANDROID_SINGLETON_NAME):
		var singleton: Variant = Engine.get_singleton(ANDROID_SINGLETON_NAME)
		if singleton != null and singleton is Object:
			var s_obj: Object = singleton as Object
			if s_obj.has_method("isOnDeviceSttAvailable") or s_obj.has_method("transcribePcm16"):
				return s_obj
	if _android_bridge == null:
		var wrapped: Variant = JavaClassWrapper.wrap(ANDROID_BRIDGE_CLASS)
		if wrapped is Object:
			_android_bridge = wrapped as Object
	return _android_bridge


func is_on_device_available() -> bool:
	var bridge: Variant = _get_on_device_bridge()
	if bridge == null or not (bridge is Object):
		return false
	var bridge_obj: Object = bridge as Object
	if not bridge_obj.has_method("isOnDeviceSttAvailable"):
		return false
	return bool(bridge_obj.call("isOnDeviceSttAvailable"))


func _transcribe_on_device(pcm16: PackedByteArray) -> String:
	var bridge: Variant = _get_on_device_bridge()
	if bridge == null or not (bridge is Object):
		return ""
	var bridge_obj: Object = bridge as Object
	if not bridge_obj.has_method("transcribePcm16"):
		return ""
	var result: Variant = bridge_obj.call("transcribePcm16", pcm16, ONDEVICE_SAMPLE_RATE)
	if result == null:
		return ""
	return str(result).strip_edges()


## Extracts raw PCM16 bytes from a RIFF/WAVE buffer (or returns the input unchanged
## when it is already raw PCM16).
static func extract_pcm16_from_wav(wav_bytes: PackedByteArray) -> PackedByteArray:
	if wav_bytes.is_empty():
		return PackedByteArray()
	if wav_bytes.size() < 12:
		return PackedByteArray()
	var is_riff: bool = wav_bytes[0] == 0x52 and wav_bytes[1] == 0x49 and wav_bytes[2] == 0x46 and wav_bytes[3] == 0x46
	var is_wave: bool = wav_bytes[8] == 0x57 and wav_bytes[9] == 0x41 and wav_bytes[10] == 0x56 and wav_bytes[11] == 0x45
	if not is_riff or not is_wave:
		return wav_bytes
	var offset: int = 12
	while offset + 8 <= wav_bytes.size():
		var is_data: bool = wav_bytes[offset] == 0x64 and wav_bytes[offset + 1] == 0x61 and wav_bytes[offset + 2] == 0x74 and wav_bytes[offset + 3] == 0x61
		var chunk_size: int = _read_u32_le(wav_bytes, offset + 4)
		if is_data:
			var start: int = offset + 8
			var avail: int = wav_bytes.size() - start
			if avail <= 0:
				return PackedByteArray()
			var take: int = mini(chunk_size, avail)
			if take <= 0:
				return PackedByteArray()
			return wav_bytes.slice(start, start + take)
		var advance: int = 8 + chunk_size
		if advance <= 0:
			break
		offset += advance + (advance % 2)
	return PackedByteArray()


static func _read_u32_le(src: PackedByteArray, offset: int) -> int:
	if offset + 4 > src.size():
		return 0
	return int(src[offset]) | (int(src[offset + 1]) << 8) | (int(src[offset + 2]) << 16) | (int(src[offset + 3]) << 24)


# ---------------------------------------------------------------------------
# Attempt planning & failover state machine
# ---------------------------------------------------------------------------


func _build_attempt_plan() -> Array[Dictionary]:
	var attempts: Array[Dictionary] = []
	var mode: String = stt_provider_mode.strip_edges().to_lower()
	if mode.is_empty():
		mode = "auto"
	var include_device: bool = mode in ["auto", "on_device", "device", "local", "hybrid", "pico"]
	var include_lan: bool = mode in ["auto", "on_device", "device", "local", "hybrid", "pico", "lan"]
	var include_cloud: bool = not (mode in ["on_device_only", "device_only", "lan_only"])
	if mode in ["on_device_only", "device_only"]:
		include_lan = false
		include_cloud = false
	elif mode == "lan_only":
		include_lan = true
		include_cloud = false
	elif mode == "local_only":
		include_cloud = false

	if include_device:
		attempts.append({"tier": "on_device", "kind": "on_device"})

	if include_lan:
		attempts.append({
			"tier": "lan",
			"kind": "http",
			"provider": "lan",
			"url": build_transcriptions_url(stt_lan_url),
			"model": stt_model,
			"token": stt_lan_token,
			"timeout_sec": stt_lan_timeout_sec,
			"include_temperature": true,
		})

	if include_cloud:
		var cloud_attempts: Array[Dictionary] = []
		if not openai_api_key.is_empty():
			cloud_attempts.append({
				"tier": "cloud",
				"kind": "http",
				"provider": "openai",
				"url": openai_stt_url,
				"model": openai_stt_model,
				"token": openai_api_key,
				"timeout_sec": stt_cloud_timeout_sec,
				"include_temperature": false,
			})
		if not groq_api_key.is_empty():
			cloud_attempts.append({
				"tier": "cloud",
				"kind": "http",
				"provider": "groq",
				"url": groq_stt_url,
				"model": groq_stt_model,
				"token": groq_api_key,
				"timeout_sec": stt_cloud_timeout_sec,
				"include_temperature": false,
			})
		if stt_cloud_provider.to_lower() == "groq":
			cloud_attempts.reverse()
		attempts.append_array(cloud_attempts)
	return attempts


static func _plan_tier_names(attempts: Array[Dictionary]) -> Array:
	var out: Array = []
	for attempt in attempts:
		out.append(str(attempt.get("tier", "")))
	return out


func _try_next_attempt() -> void:
	while _attempt_index < _attempts.size():
		var attempt: Dictionary = _attempts[_attempt_index]
		_attempt_index += 1
		var tier: String = str(attempt.get("tier", "lan"))
		if tier == "on_device":
			if not is_on_device_available():
				_record_attempt_failure(tier, "on_device_unavailable")
				continue
			_begin_attempt(tier, "on_device")
			var pcm16: PackedByteArray = extract_pcm16_from_wav(_wav_bytes)
			if pcm16.is_empty():
				_record_attempt_failure(tier, "on_device_empty_pcm")
				continue
			var text: String = _transcribe_on_device(pcm16)
			if text.strip_edges().is_empty():
				_record_attempt_failure(tier, "on_device_empty_text")
				continue
			_finish_success(text.strip_edges(), tier)
			return
		var url: String = str(attempt.get("url", ""))
		if not url.begins_with("http://") and not url.begins_with("https://"):
			_record_attempt_failure(tier, tier + "_not_configured")
			continue
		_begin_attempt(tier, str(attempt.get("provider", "")))
		if not _start_http_attempt(attempt):
			continue
		return
	var reason: String = "no_stt_backend_available"
	if not _attempt_errors.is_empty():
		reason = "; ".join(_attempt_errors)
	_finish_failure(reason)


func _begin_attempt(tier: String, provider: String) -> void:
	_current_tier = tier
	_current_provider = provider
	transcription_started.emit(tier)


func _record_attempt_failure(tier: String, reason: String) -> void:
	var entry: String = reason
	if not tier.is_empty() and not reason.begins_with(tier):
		entry = "%s:%s" % [tier, reason]
	if not _attempt_errors.has(entry):
		_attempt_errors.append(entry)
	_last_error = entry


func _build_fields_for_attempt(attempt: Dictionary) -> Dictionary:
	var fields: Dictionary = {}
	var prompt_text: String = _build_prompt_text()
	if not prompt_text.is_empty():
		fields["prompt"] = prompt_text
	var lang: String = stt_language.strip_edges()
	if not lang.is_empty() and lang.to_lower() != "auto":
		fields["language"] = lang
	fields["response_format"] = "json"
	if bool(attempt.get("include_temperature", false)):
		fields["temperature"] = "0"
	return fields


func _build_prompt_text() -> String:
	var base: String = stt_prompt.strip_edges()
	if _context_hint.is_empty():
		return base
	if base.is_empty():
		return _context_hint
	return base + " " + _context_hint


func _start_http_attempt(attempt: Dictionary) -> bool:
	var tier: String = str(attempt.get("tier", "lan"))
	var url: String = str(attempt.get("url", ""))
	var fields: Dictionary = _build_fields_for_attempt(attempt)
	var model: String = str(attempt.get("model", "")).strip_edges()
	if not model.is_empty():
		fields["model"] = model
	var boundary: String = "----SpatialSttBoundary%s" % str(Time.get_ticks_usec())
	var body: PackedByteArray = build_multipart_body(boundary, fields, "file", "audio.wav", _wav_bytes)
	var headers := PackedStringArray()
	headers.append("Content-Type: multipart/form-data; boundary=%s" % boundary)
	headers.append("Accept: application/json")
	var token: String = str(attempt.get("token", "")).strip_edges()
	if not token.is_empty():
		headers.append("Authorization: Bearer %s" % token)

	var http := HTTPRequest.new()
	http.timeout = float(attempt.get("timeout_sec", DEFAULT_LAN_TIMEOUT_SEC))
	http.use_threads = true
	add_child(http)
	_active_http = http
	http.request_completed.connect(_on_http_request_completed)
	var err: Error = http.request_raw(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		_active_http = null
		http.queue_free()
		_record_attempt_failure(tier, "%s_request_error_%d" % [tier, err])
		return false
	return true


func _on_http_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var http: HTTPRequest = _active_http
	_active_http = null
	if http != null and is_instance_valid(http):
		http.queue_free()
	var tier: String = _current_tier
	if result != HTTPRequest.RESULT_SUCCESS:
		_record_attempt_failure(tier, "%s_http_result_%d" % [tier, result])
		_try_next_attempt()
		return
	var raw_text: String = body.get_string_from_utf8()
	if response_code < 200 or response_code >= 300:
		_record_attempt_failure(tier, "%s_http_%d" % [tier, response_code])
		_try_next_attempt()
		return
	var parsed_text: String = parse_transcription_response(raw_text)
	if parsed_text.strip_edges().is_empty():
		_record_attempt_failure(tier, tier + "_empty_text")
		_try_next_attempt()
		return
	_finish_success(parsed_text.strip_edges(), tier)


func _finish_success(text: String, tier: String) -> void:
	var latency_ms: int = maxi(0, Time.get_ticks_msec() - _request_started_ms)
	_last_tier = tier
	_last_text = text
	_last_error = ""
	_reset_request_state()
	transcription_ready.emit(text, tier, latency_ms)


func _finish_failure(reason: String) -> void:
	_last_error = reason
	_reset_request_state()
	transcription_failed.emit(reason)


func _reset_request_state() -> void:
	_in_flight = false
	_active_http = null
	_attempts.clear()
	_attempt_index = 0
	_attempt_errors = PackedStringArray()
	_wav_bytes = PackedByteArray()
	_context_hint = ""
	_current_tier = ""
	_current_provider = ""


# ---------------------------------------------------------------------------
# Multipart builder & response parsing (pure static helpers)
# ---------------------------------------------------------------------------


## Builds an OpenAI-compatible `multipart/form-data` body with text `fields` and one
## WAV file part. Pure and deterministic so it can be unit tested headlessly.
static func build_multipart_body(
	boundary: String,
	fields: Dictionary,
	file_field: String,
	filename: String,
	file_bytes: PackedByteArray
) -> PackedByteArray:
	var b: String = boundary if not boundary.is_empty() else "----SpatialSttBoundary"
	var out := PackedByteArray()
	for key_var in fields.keys():
		var key: String = str(key_var)
		var val: Variant = fields[key_var]
		if val == null:
			continue
		var text_val: String = str(val)
		if text_val.is_empty():
			continue
		var part_header: String = "--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n" % [b, _escape_header_value(key)]
		out.append_array(part_header.to_utf8_buffer())
		out.append_array(text_val.to_utf8_buffer())
		out.append_array("\r\n".to_utf8_buffer())
	var file_header: String = "--%s\r\nContent-Disposition: form-data; name=\"%s\"; filename=\"%s\"\r\nContent-Type: audio/wav\r\n\r\n" % [
		b,
		_escape_header_value(file_field if not file_field.is_empty() else "file"),
		_escape_header_value(filename if not filename.is_empty() else "audio.wav"),
	]
	out.append_array(file_header.to_utf8_buffer())
	out.append_array(file_bytes)
	out.append_array("\r\n".to_utf8_buffer())
	out.append_array(("--%s--\r\n" % b).to_utf8_buffer())
	return out


static func _escape_header_value(value: String) -> String:
	return value.replace("\r", "").replace("\n", "").replace("\"", "'")


static func parse_transcription_response(raw: String) -> String:
	var text: String = raw.strip_edges()
	if text.is_empty():
		return ""
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var d: Dictionary = parsed
		for key in ["text", "transcript", "result"]:
			if d.has(key) and d.get(key) != null:
				return str(d.get(key)).strip_edges()
		return ""
	if parsed is String:
		return (parsed as String).strip_edges()
	if text.begins_with("<"):
		return ""
	return text
