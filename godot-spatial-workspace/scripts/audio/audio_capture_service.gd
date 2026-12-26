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
signal dictation_started()
signal dictation_wav_ready(wav_bytes: PackedByteArray, duration_sec: float)
signal dictation_cancelled(reason: String)

const BUS_NAME := "Record"
const SPEECH_THRESHOLD := 0.035
const SILENCE_THRESHOLD := 0.015
const MIN_SPEECH_DURATION := 0.25
const SILENCE_TIMEOUT := 1.2
const TARGET_PCM_RATE := 24000.0
const DICTATION_SAMPLE_RATE := 16000
const TARGET_PCM_RATE_16K := 16000.0
const DICTATION_MIN_DURATION := 0.30
const DICTATION_MIN_RMS := 0.003
const DICTATION_DEFAULT_SILENCE_SEC := 0.9
const DICTATION_DEFAULT_MAX_SEC := 45.0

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

# Dictation (16 kHz mono PCM16 WAV utterance capture for STT)
var _dictating: bool = false
var _dictation_use_vad_autostop: bool = true
var _dictation_silence_sec: float = DICTATION_DEFAULT_SILENCE_SEC
var _dictation_max_sec: float = DICTATION_DEFAULT_MAX_SEC
var _dictation_pcm: PackedByteArray = PackedByteArray()
var _dictation_duration: float = 0.0
var _dictation_peak_rms: float = 0.0
var _dictation_speech_seen: bool = false
var _dictation_silence_timer: float = 0.0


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
		if _dictating:
			_ingest_dictation_buffer(buffer, current_energy)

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
		if _dictating:
			cancel_dictation()
		volume_meter_updated.emit(0.0)


func is_active() -> bool:
	return _active


func set_pcm_streaming(enabled: bool) -> void:
	_stream_pcm_enabled = enabled


func is_pcm_streaming() -> bool:
	return _stream_pcm_enabled


## Starts a 16 kHz mono dictation utterance capture for STT.
## Use `use_vad_autostop = false` for Push-to-Talk (call `stop_dictation()` on release),
## or `true` for tap-to-dictate with automatic stop after `silence_sec` of silence.
func start_dictation(use_vad_autostop: bool = true, silence_sec: float = DICTATION_DEFAULT_SILENCE_SEC, max_sec: float = DICTATION_DEFAULT_MAX_SEC) -> bool:
	if _capture_effect == null or not _active:
		return false
	if _dictating:
		cancel_dictation()
	if _capture_effect.has_method("clear_buffer"):
		_capture_effect.clear_buffer()
	_dictating = true
	_dictation_use_vad_autostop = use_vad_autostop
	_dictation_silence_sec = clampf(silence_sec, 0.2, 5.0)
	_dictation_max_sec = clampf(max_sec, 1.0, 180.0)
	_reset_dictation_state()
	dictation_started.emit()
	return true


## Stops dictation and returns a valid 16 kHz PCM16 WAV, or an empty array when the
## clip was rejected by the anti-hallucination gate (shorter than 0.30 s or too quiet).
func stop_dictation(emit_if_valid: bool = true) -> PackedByteArray:
	if not _dictating:
		return PackedByteArray()
	_dictating = false
	var duration: float = _dictation_duration
	var peak_rms: float = _dictation_peak_rms
	var pcm: PackedByteArray = _dictation_pcm
	_reset_dictation_state()
	if pcm.is_empty():
		if emit_if_valid:
			dictation_cancelled.emit("empty")
		return PackedByteArray()
	if duration < DICTATION_MIN_DURATION:
		if emit_if_valid:
			dictation_cancelled.emit("too_short")
		return PackedByteArray()
	if peak_rms < _dictation_rms_threshold():
		if emit_if_valid:
			dictation_cancelled.emit("silence")
		return PackedByteArray()
	var wav: PackedByteArray = encode_wav_pcm16_mono(pcm, DICTATION_SAMPLE_RATE)
	if emit_if_valid:
		dictation_wav_ready.emit(wav, duration)
	return wav


func cancel_dictation() -> void:
	if not _dictating:
		return
	_dictating = false
	_reset_dictation_state()
	dictation_cancelled.emit("cancelled")


func is_dictating() -> bool:
	return _dictating


func _reset_dictation_state() -> void:
	_dictation_pcm = PackedByteArray()
	_dictation_duration = 0.0
	_dictation_peak_rms = 0.0
	_dictation_speech_seen = false
	_dictation_silence_timer = 0.0


func _dictation_rms_threshold() -> float:
	# Existing VAD compares `rms * 6.0` against `speech_threshold`; keep the same
	# effective sensitivity here while guarding against a near-zero threshold.
	return maxf(DICTATION_MIN_RMS, speech_threshold / 6.0)


func _ingest_dictation_buffer(buffer: PackedVector2Array, raw_rms: float) -> void:
	if buffer.is_empty():
		return
	var mix_rate: float = float(AudioServer.get_mix_rate())
	if mix_rate <= 0.0:
		mix_rate = 48000.0
	var chunk: PackedByteArray = resample_stereo_to_pcm16_16k(buffer, mix_rate)
	if not chunk.is_empty():
		_dictation_pcm.append_array(chunk)
	var chunk_sec: float = float(buffer.size()) / mix_rate
	_dictation_duration += chunk_sec
	_dictation_peak_rms = maxf(_dictation_peak_rms, raw_rms)
	if raw_rms >= _dictation_rms_threshold():
		_dictation_speech_seen = true
		_dictation_silence_timer = 0.0
	elif _dictation_use_vad_autostop and _dictation_speech_seen:
		_dictation_silence_timer += chunk_sec
	if _dictation_duration >= _dictation_max_sec:
		stop_dictation(true)
	elif (
		_dictation_use_vad_autostop
		and _dictation_speech_seen
		and _dictation_silence_timer >= _dictation_silence_sec
	):
		stop_dictation(true)


## Box-averaging decimation of stereo float frames to mono PCM16 16 kHz little-endian bytes.
## Averaging each output window acts as a simple low-pass filter to prevent aliasing
## when source_rate > 16000 (e.g. 48000 -> 16000 averages 3 input frames per output sample).
static func resample_stereo_to_pcm16_16k(buffer: PackedVector2Array, source_rate: float) -> PackedByteArray:
	if buffer.is_empty() or source_rate <= 0.0:
		return PackedByteArray()
	var in_count: int = buffer.size()
	var ratio: float = source_rate / TARGET_PCM_RATE_16K
	if ratio <= 1.0:
		var out_count_near: int = maxi(1, int(floor(float(in_count) * TARGET_PCM_RATE_16K / source_rate)))
		var pcm_near := PackedByteArray()
		pcm_near.resize(out_count_near * 2)
		for i in range(out_count_near):
			var src_pos_near: float = float(i) * ratio
			var idx_near: int = clampi(int(round(src_pos_near)), 0, in_count - 1)
			var s_near: Vector2 = buffer[idx_near]
			var mono_near: float = clampf((s_near.x + s_near.y) * 0.5, -1.0, 1.0)
			var sample_near: int = clampi(int(round(mono_near * 32767.0)), -32768, 32767)
			pcm_near[i * 2] = sample_near & 0xFF
			pcm_near[i * 2 + 1] = (sample_near >> 8) & 0xFF
		return pcm_near
	var out_count: int = int(floor(float(in_count) / ratio))
	if out_count <= 0:
		return PackedByteArray()
	var pcm := PackedByteArray()
	pcm.resize(out_count * 2)
	for i in range(out_count):
		var start_pos: float = float(i) * ratio
		var end_pos: float = float(i + 1) * ratio
		var idx_start: int = clampi(int(floor(start_pos)), 0, in_count - 1)
		var idx_end: int = clampi(int(ceil(end_pos)) - 1, idx_start, in_count - 1)
		var acc: float = 0.0
		var count: int = 0
		for j in range(idx_start, idx_end + 1):
			var s: Vector2 = buffer[j]
			acc += (s.x + s.y) * 0.5
			count += 1
		var mono: float = acc / float(maxi(count, 1))
		mono = clampf(mono, -1.0, 1.0)
		var sample_i: int = clampi(int(round(mono * 32767.0)), -32768, 32767)
		pcm[i * 2] = sample_i & 0xFF
		pcm[i * 2 + 1] = (sample_i >> 8) & 0xFF
	return pcm


## Encodes raw mono PCM16 little-endian bytes into a canonical 44-byte RIFF/WAVE container.
static func encode_wav_pcm16_mono(pcm16: PackedByteArray, sample_rate: int = 16000) -> PackedByteArray:
	var rate: int = maxi(sample_rate, 1)
	var data_size: int = pcm16.size() - (pcm16.size() % 2)
	var header := PackedByteArray()
	header.resize(44)
	_write_ascii(header, 0, "RIFF")
	_write_u32_le(header, 4, 36 + data_size)
	_write_ascii(header, 8, "WAVE")
	_write_ascii(header, 12, "fmt ")
	_write_u32_le(header, 16, 16) # fmt chunk size (PCM)
	_write_u16_le(header, 20, 1) # AudioFormat = 1 (PCM)
	_write_u16_le(header, 22, 1) # NumChannels = mono
	_write_u32_le(header, 24, rate) # SampleRate
	_write_u32_le(header, 28, rate * 2) # ByteRate = SampleRate * BlockAlign
	_write_u16_le(header, 32, 2) # BlockAlign = NumChannels * 2 bytes
	_write_u16_le(header, 34, 16) # BitsPerSample
	_write_ascii(header, 36, "data")
	_write_u32_le(header, 40, data_size)
	var wav := PackedByteArray()
	wav.append_array(header)
	if data_size > 0:
		wav.append_array(pcm16.slice(0, data_size))
	return wav


static func _write_u16_le(dst: PackedByteArray, offset: int, value: int) -> void:
	dst[offset] = value & 0xFF
	dst[offset + 1] = (value >> 8) & 0xFF


static func _write_u32_le(dst: PackedByteArray, offset: int, value: int) -> void:
	dst[offset] = value & 0xFF
	dst[offset + 1] = (value >> 8) & 0xFF
	dst[offset + 2] = (value >> 16) & 0xFF
	dst[offset + 3] = (value >> 24) & 0xFF


static func _write_ascii(dst: PackedByteArray, offset: int, text: String) -> void:
	var bytes: PackedByteArray = text.to_ascii_buffer()
	for i in range(bytes.size()):
		dst[offset + i] = bytes[i]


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
