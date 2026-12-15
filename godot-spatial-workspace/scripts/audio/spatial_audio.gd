class_name SpatialAudio
extends Node
## Procedural spatial audio service for XR interactions.
## Zero external audio assets, 100% synthesized offline via AudioStreamWAV.

## Sentinel for "play this one non-spatially (2D)". Any finite position -
## including Vector3.ZERO / the world origin - is treated as a real 3D position.
const NON_SPATIAL := Vector3(INF, INF, INF)

static var _click_stream: AudioStreamWAV
static var _grab_stream: AudioStreamWAV
static var _release_stream: AudioStreamWAV
static var _chime_stream: AudioStreamWAV
static var _trash_stream: AudioStreamWAV
static var _spotlight_stream: AudioStreamWAV
static var _undock_stream: AudioStreamWAV
static var _poke_stream: AudioStreamWAV
static var _mode_switch_stream: AudioStreamWAV
static var _invalid_stream: AudioStreamWAV
static var _snap_lock_stream: AudioStreamWAV
static var _hover_tick_stream: AudioStreamWAV
static var _microgesture_tap_stream: AudioStreamWAV
static var _microgesture_swipe_stream: AudioStreamWAV
static var _force_pull_stream: AudioStreamWAV
static var _snap_preview_stream: AudioStreamWAV
static var sfx_volume: float = 1.0
static var sfx_muted: bool = false
## R11 gesture guidance (Meta/PICO): hover ticks fatigue users when they fire
## continuously, so hover audio stays OFF unless the user opts in.
static var hover_audio_enabled: bool = false


static func apply_settings(settings: Dictionary) -> void:
	if settings.has("audio_volume"):
		sfx_volume = clampf(float(settings.get("audio_volume", 1.0)), 0.0, 1.5)
	if settings.has("audio_muted"):
		sfx_muted = bool(settings.get("audio_muted", false))
	if settings.has("hover_audio_enabled"):
		hover_audio_enabled = bool(settings.get("hover_audio_enabled", false))
	elif settings.has("hover_audio"):
		hover_audio_enabled = bool(settings.get("hover_audio", false))


static func is_sfx_muted() -> bool:
	return sfx_muted


static func get_sfx_volume() -> float:
	return sfx_volume


static func _ensure_streams() -> void:
	if _click_stream != null:
		return
	_click_stream = _synth_sine(800.0, 400.0, 0.05, 0.15)
	_grab_stream = _synth_sine(700.0, 380.0, 0.08, 0.18)
	_release_stream = _synth_sine(320.0, 200.0, 0.06, 0.14)
	_chime_stream = _synth_triad([587.33, 880.0, 1174.66], 0.35, 0.16)
	_trash_stream = _synth_sine(180.0, 45.0, 0.28, 0.18)
	_spotlight_stream = _synth_triad([440.0, 659.25, 880.0], 0.38, 0.14)
	_undock_stream = _synth_sine(350.0, 750.0, 0.12, 0.16)
	# Gesture feedback family (non-haptic): crisp contact, soft mode ping,
	# grave invalid thud, snap-lock double tick and a tiny opt-in hover tick.
	_poke_stream = _synth_sine(950.0, 620.0, 0.06, 0.16)
	_mode_switch_stream = _synth_sine(520.0, 780.0, 0.10, 0.14)
	_invalid_stream = _synth_sine(150.0, 80.0, 0.16, 0.18)
	_snap_lock_stream = _synth_double(680.0, 800.0, 780.0, 920.0, 0.045, 0.03, 0.16)
	_hover_tick_stream = _synth_sine(1100.0, 980.0, 0.018, 0.05)
	# Microgesture / precision interaction family.
	_microgesture_tap_stream = _synth_sine(1080.0, 780.0, 0.05, 0.15)
	_microgesture_swipe_stream = _synth_sine(580.0, 860.0, 0.09, 0.13)
	_force_pull_stream = _synth_sine(420.0, 660.0, 0.12, 0.14)
	_snap_preview_stream = _synth_sine(720.0, 820.0, 0.035, 0.11)


static func play_click(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _click_stream, at_pos)


static func play_grab(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _grab_stream, at_pos)


static func play_release(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _release_stream, at_pos)


static func play_chime(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _chime_stream, at_pos)


static func play_archive(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _chime_stream, at_pos)


static func play_trash(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _trash_stream, at_pos)


static func play_spotlight(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _spotlight_stream, at_pos)


static func play_voice_response(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _spotlight_stream, at_pos)


static func play_listening_start(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _chime_stream, at_pos)


static func play_undock(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _undock_stream, at_pos)


## Crisp, short contact for a direct index poke on a surface.
static func play_poke_contact(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _poke_stream, at_pos)


## Soft ascending ping when a mode / preset / page actually changes.
static func play_mode_switch(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _mode_switch_stream, at_pos)


## Grave thud for a rejected action (disabled target, invalid gesture).
static func play_invalid(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _invalid_stream, at_pos)


## Double tick confirming a snap-to-wall / snap-lock placement.
static func play_snap_lock(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _snap_lock_stream, at_pos)


## Very quiet hover tick. Silent unless the user opted into hover audio.
static func play_hover_tick(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	if not hover_audio_enabled:
		return
	_ensure_streams()
	_play_stream(tree, _hover_tick_stream, at_pos)


## Subtle short percussive click confirming a thumb-index microgesture tap.
static func play_microgesture_tap(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _microgesture_tap_stream, at_pos)


## Light directional chirp confirming a thumb-index microgesture swipe.
static func play_microgesture_swipe(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _microgesture_swipe_stream, at_pos)


## Soft magnetic draw tone while force-pulling content toward the hand.
static func play_force_pull(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _force_pull_stream, at_pos)


## Delicate soft tick previewing a snap target before committing it.
static func play_snap_preview(tree: SceneTree, at_pos: Vector3 = NON_SPATIAL) -> void:
	_ensure_streams()
	_play_stream(tree, _snap_preview_stream, at_pos)


static func _play_stream(tree: SceneTree, stream: AudioStreamWAV, at_pos: Vector3) -> void:
	if sfx_muted or sfx_volume <= 0.001:
		return
	if tree == null or stream == null:
		return
	var root := tree.current_scene
	if root == null:
		return
	var vol_db: float = linear_to_db(clampf(sfx_volume, 0.01, 1.5))

	if at_pos.is_finite():
		var player3d := AudioStreamPlayer3D.new()
		player3d.stream = stream
		player3d.position = at_pos
		player3d.unit_size = 1.5
		player3d.max_distance = 6.0
		player3d.volume_db = vol_db
		player3d.bus = &"Master"
		root.call_deferred("add_child", player3d)
		player3d.call_deferred("play")
		player3d.finished.connect(player3d.queue_free)
	else:
		var player := AudioStreamPlayer.new()
		player.stream = stream
		player.volume_db = vol_db
		player.bus = &"Master"
		root.call_deferred("add_child", player)
		player.call_deferred("play")
		player.finished.connect(player.queue_free)


## Synthesizes a mono 16-bit PCM sweep from freq_start to freq_end.
static func _synth_sine(freq_start: float, freq_end: float, duration: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(duration * rate)
	var data := PackedByteArray()
	data.resize(count * 2)

	var phase := 0.0
	for i in range(count):
		var t := float(i) / float(count)
		var freq := lerpf(freq_start, freq_end, t)
		var envelope := (1.0 - t) * (1.0 - t)
		phase += freq * (TAU / rate)
		var sample := sin(phase) * volume * envelope
		var i16 := clampi(int(sample * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, i16)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


## Synthesizes two short swept ticks separated by a silent gap (snap / lock).
static func _synth_double(
	f1_start: float,
	f1_end: float,
	f2_start: float,
	f2_end: float,
	seg_duration: float,
	gap_duration: float,
	volume: float
) -> AudioStreamWAV:
	var rate := 22050
	var seg_count := int(seg_duration * rate)
	var gap_count := int(gap_duration * rate)
	var total := seg_count * 2 + gap_count
	var data := PackedByteArray()
	data.resize(total * 2)
	data.fill(0)

	var phase := 0.0
	var cursor := 0
	for tick in range(2):
		var f_start: float = f1_start if tick == 0 else f2_start
		var f_end: float = f1_end if tick == 0 else f2_end
		for i in range(seg_count):
			var t := float(i) / float(seg_count)
			phase += lerpf(f_start, f_end, t) * (TAU / rate)
			var envelope := (1.0 - t) * (1.0 - t)
			var sample := sin(phase) * volume * envelope
			var i16 := clampi(int(sample * 32767.0), -32768, 32767)
			data.encode_s16((cursor + i) * 2, i16)
		cursor += seg_count + gap_count

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


## Synthesizes a sequential harmonic chime triad.
static func _synth_triad(freqs: Array[float], duration: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(duration * rate)
	var data := PackedByteArray()
	data.resize(count * 2)

	var note_duration := duration / float(freqs.size())
	var samples_per_note := int(note_duration * rate)

	var phase := 0.0
	for i in range(count):
		var note_idx := clampi(int(i / samples_per_note), 0, freqs.size() - 1)
		var freq := freqs[note_idx]
		var note_t := float(i % samples_per_note) / float(samples_per_note)
		var env := (1.0 - note_t)
		phase += freq * (TAU / rate)
		var sample := sin(phase) * volume * env
		var i16 := clampi(int(sample * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, i16)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav
