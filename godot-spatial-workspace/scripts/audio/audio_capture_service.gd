class_name AudioCaptureService
extends Node
## Hardware microphone capture, real-time energy metering, and Voice Activity Detection (VAD).
##
## Manages the "Record" AudioBus, attaches an AudioEffectCapture and AudioStreamMicrophone,
## and provides live volume levels and speech onset/offset events for VR voice agents.

signal volume_meter_updated(level: float)
signal speech_detected()
signal speech_finished()
signal permission_granted(granted: bool)
signal pcm_chunk_captured(pcm16_24khz: PackedByteArray)

const BUS_NAME := "Record"
const SPEECH_THRESHOLD := 0.035
const SILENCE_THRESHOLD := 0.015
const MIN_SPEECH_DURATION := 0.25
const SILENCE_TIMEOUT := 1.2
const TARGET_PCM_RATE := 24000.0

var _capture_effect: AudioEffectCapture
var _mic_player: AudioStreamPlayer
var _is_speaking := false
var _speech_timer := 0.0
var _silence_timer := 0.0
var _smoothed_volume := 0.0
var _active := true
var _stream_pcm_enabled: bool = false
var speech_threshold: float = SPEECH_THRESHOLD
var silence_timeout: float = SILENCE_TIMEOUT


func apply_settings(settings: Dictionary) -> void:
	if settings.has("mic_vad_threshold"):
		speech_threshold = clampf(float(settings.get("mic_vad_threshold", SPEECH_THRESHOLD)), 0.010, 0.150)
	if settings.has("mic_silence_timeout_sec"):
		silence_timeout = clampf(float(settings.get("mic_silence_timeout_sec", SILENCE_TIMEOUT)), 0.4, 3.0)


func _ready() -> void:
	_request_os_permissions()
	_setup_audio_bus()
	_setup_mic_player()


func _request_os_permissions() -> void:
	if OS.get_name() == "Android":
		var tree := get_tree()
		if tree != null and tree.has_signal("on_request_permissions_result"):
			if not tree.is_connected("on_request_permissions_result", _on_request_permissions_result):
				tree.connect("on_request_permissions_result", _on_request_permissions_result)
		var perms := OS.get_granted_permissions()
		if perms.has("android.permission.RECORD_AUDIO"):
			permission_granted.emit(true)
		else:
			OS.request_permissions()


func _on_request_permissions_result(permission: String, granted: bool) -> void:
	if permission != "android.permission.RECORD_AUDIO":
		return
	permission_granted.emit(granted)
	if granted and _mic_player != null and not _mic_player.playing:
		_mic_player.play()


func _setup_audio_bus() -> void:
	var idx := AudioServer.get_bus_index(BUS_NAME)
	if idx < 0:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, BUS_NAME)
		AudioServer.set_bus_mute(idx, true) # Prevent feedback howling into speakers

	# Find or add AudioEffectCapture
	_capture_effect = null
	for effect_idx in range(AudioServer.get_bus_effect_count(idx)):
		var effect := AudioServer.get_bus_effect(idx, effect_idx)
		if effect is AudioEffectCapture:
			_capture_effect = effect
			break

	if _capture_effect == null:
		_capture_effect = AudioEffectCapture.new()
		_capture_effect.buffer_length = 0.5
		AudioServer.add_bus_effect(idx, _capture_effect)


func _setup_mic_player() -> void:
	_mic_player = AudioStreamPlayer.new()
	_mic_player.bus = BUS_NAME
	_mic_player.stream = AudioStreamMicrophone.new()
	add_child(_mic_player)
	_mic_player.play()


func _process(delta: float) -> void:
	if not _active or _capture_effect == null:
		return

	var frames_avail: int = _capture_effect.get_frames_available()
	var current_energy := 0.0

	if frames_avail > 0:
		var buffer: PackedVector2Array = _capture_effect.get_buffer(frames_avail)
		current_energy = calculate_rms_energy(buffer)
		if _stream_pcm_enabled:
			var pcm: PackedByteArray = resample_stereo_to_pcm16_24k(buffer, float(AudioServer.get_mix_rate()))
			if not pcm.is_empty():
				pcm_chunk_captured.emit(pcm)

	# Smooth volume meter for UI equalizer
	_smoothed_volume = lerpf(_smoothed_volume, current_energy * 6.0, 0.35)
	_smoothed_volume = clampf(_smoothed_volume, 0.0, 1.0)
	volume_meter_updated.emit(_smoothed_volume)

	# VAD State Machine
	if _smoothed_volume >= speech_threshold:
		_silence_timer = 0.0
		_speech_timer += delta
		if not _is_speaking and _speech_timer >= MIN_SPEECH_DURATION:
			_is_speaking = true
			speech_detected.emit()
	else:
		_speech_timer = 0.0
		if _is_speaking:
			_silence_timer += delta
			if _silence_timer >= silence_timeout:
				_is_speaking = false
				speech_finished.emit()


func calculate_rms_energy(buffer: PackedVector2Array) -> float:
	var count := buffer.size()
	if count == 0:
		return 0.0
	var sum_squares := 0.0
	for sample in buffer:
		sum_squares += (sample.x * sample.x + sample.y * sample.y) * 0.5
	return sqrt(sum_squares / float(count))


func get_current_volume() -> float:
	return _smoothed_volume


func is_speech_active() -> bool:
	return _is_speaking


func set_active(active: bool) -> void:
	_active = active
	if not _active:
		_is_speaking = false
		_smoothed_volume = 0.0
		volume_meter_updated.emit(0.0)


func set_pcm_streaming(enabled: bool) -> void:
	_stream_pcm_enabled = enabled


func is_pcm_streaming() -> bool:
	return _stream_pcm_enabled


## Resamples stereo float audio frames to mono PCM16 24,000 Hz little-endian bytes for OpenAI Realtime.
static func resample_stereo_to_pcm16_24k(buffer: PackedVector2Array, src_rate: float) -> PackedByteArray:
	if buffer.is_empty() or src_rate <= 0.0:
		return PackedByteArray()
	var in_count: int = buffer.size()
	var ratio: float = src_rate / TARGET_PCM_RATE
	var out_count: int = maxi(1, int(floor(float(in_count) / ratio)))
	var pcm := PackedByteArray()
	pcm.resize(out_count * 2)
	for i in range(out_count):
		var src_pos: float = float(i) * ratio
		var idx0: int = clampi(int(floor(src_pos)), 0, in_count - 1)
		var idx1: int = clampi(idx0 + 1, 0, in_count - 1)
		var frac: float = src_pos - float(idx0)
		var s0: Vector2 = buffer[idx0]
		var s1: Vector2 = buffer[idx1]
		var m0: float = (s0.x + s0.y) * 0.5
		var m1: float = (s1.x + s1.y) * 0.5
		var mono: float = lerpf(m0, m1, frac)
		var sample_i: int = clampi(int(round(mono * 32767.0)), -32768, 32767)
		pcm[i * 2] = sample_i & 0xFF
		pcm[i * 2 + 1] = (sample_i >> 8) & 0xFF
	return pcm
