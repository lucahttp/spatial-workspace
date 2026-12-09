class_name TranscriptPanel2D
extends Control
## 2D UI for Voice & Agent Reasoning transcript, GPT-Live orchestrator, and
## MiniMax Bare LLM delegation.
##
## Implements direct XR model cycling, hardware microphone capture via
## AudioCaptureService, and organic reactive feedback matching the Thinking Orb.

signal run_wzed_requested()
signal create_module_requested()
signal list_vfs_requested()
signal open_browser_requested(url: String)
signal recenter_requested()
signal mic_toggled(active: bool)
signal voice_command_submitted(utterance: String)
signal model_configured(provider_name: String, model_name: String, voice_id: String)
signal orb_state_changed(orb_state: int)
signal mic_volume_meter_updated(volume: float)
signal live_audio_delta_received(pcm16_24khz: PackedByteArray)
signal live_barge_in_requested()
signal live_tool_call_requested(call_id: String, tool_name: String, arguments: Dictionary)
signal live_user_transcript_received(text: String)
signal live_connection_changed(connected: bool)

const THEME := preload("res://assets/themes/vaporwave_sunset.tres")
const LiveModelManagerScript := preload("res://scripts/ai/live_model_manager.gd")
const RealtimeOrchestratorScript := preload("res://scripts/ai/realtime_agent_orchestrator.gd")
const AudioCaptureServiceScript := preload("res://scripts/audio/audio_capture_service.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const GptLiveClientScript := preload("res://scripts/ai/gpt_live_client.gd")
const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")

# Header Nodes
@onready var _orb_state_label: Label = %OrbStateLabel
@onready var _model_badge: Button = %ModelBadge
@onready var _eq_container: HBoxContainer = %EqualizerRow
@onready var _settings_toggle_btn: Button = %SettingsToggleBtn

# Direct Model Selector Bar
@onready var _provider_cycle_btn: Button = %ProviderCycleBtn
@onready var _model_prev_btn: Button = %ModelPrevBtn
@onready var _model_direct_label: Button = %ModelDirectLabel
@onready var _model_next_btn: Button = %ModelNextBtn
@onready var _voice_mic_btn: Button = %VoiceMicBtn

# Trigger Bar Nodes
@onready var _start_button: Button = %StartButton
@onready var _pipeline_breadcrumb: Label = %PipelineBreadcrumb
@onready var _wake_word_toggle: Button = %WakeWordToggle

# View Stack
@onready var _transcript_view: Control = %TranscriptView
@onready var _settings_view: Control = %SettingsView

# Transcript View Nodes
@onready var _transcript_label: RichTextLabel = %TranscriptText
@onready var _quick_voice_1: Button = %QuickVoice1
@onready var _quick_voice_2: Button = %QuickVoice2
@onready var _quick_voice_3: Button = %QuickVoice3
@onready var _quick_voice_4: Button = %QuickVoice4
@onready var _btn_run: Button = %BtnRun
@onready var _btn_create: Button = %BtnCreate
@onready var _btn_vfs: Button = %BtnVfs
@onready var _btn_browser: Button = %BtnBrowser

# Settings View Nodes
@onready var _prov_minimax_btn: Button = %ProvMiniMaxBtn
@onready var _prov_azure_btn: Button = %ProvAzureBtn
@onready var _prov_openai_btn: Button = %ProvOpenAIBtn
@onready var _prov_local_btn: Button = %ProvLocalBtn
@onready var _refresh_models_btn: Button = %RefreshModelsBtn
@onready var _model_chips_container: HBoxContainer = %ModelChipsContainer
@onready var _custom_model_edit: LineEdit = %CustomModelEdit
@onready var _apply_model_btn: Button = %ApplyModelBtn

@onready var _voice_moss_btn: Button = %VoiceMossBtn
@onready var _voice_qingse_btn: Button = %VoiceQingseBtn
@onready var _voice_tianmei_btn: Button = %VoiceTianmeiBtn
@onready var _voice_alloy_btn: Button = %VoiceAlloyBtn

@onready var _api_key_edit: LineEdit = %ApiKeyEdit
@onready var _show_key_btn: Button = %ShowKeyBtn
@onready var _paste_key_btn: Button = %PasteKeyBtn
@onready var _test_voice_btn: Button = %TestVoiceBtn
@onready var _test_result_label: Label = %TestResultLabel
@onready var _save_config_btn: Button = %SaveConfigBtn
@onready var _load_secrets_btn: Button = %LoadSecretsBtn
@onready var _close_settings_btn: Button = %CloseSettingsBtn

var _model_manager: LiveModelManagerScript
var _orchestrator: RealtimeOrchestratorScript
var _audio_capture: AudioCaptureServiceScript
var _gpt_live: GptLiveClientScript
var _mic_active := true
var _eq_bars: Array[ColorRect] = []
var _time := 0.0
var _is_speaking := false
var _current_mic_volume := 0.0
var _model_http: HTTPRequest
var _settings_mgr: RefCounted = null
var _ai_settings_nodes: Array[Control] = []
var _xr_settings_scroll: ScrollContainer = null
var _xr_settings_list: VBoxContainer = null
var _xr_tab_btn: Button = null
var _ai_tab_btn: Button = null
var _live_json_tab_btn: Button = null
var _live_json_panel: VBoxContainer = null
var _live_json_meta_label: Label = null
var _live_json_preview: RichTextLabel = null
var _xr_value_controls: Dictionary = {}
var _active_settings_tab: String = "xr"


func _ready() -> void:
	theme = THEME
	_model_manager = LiveModelManagerScript.new()
	_orchestrator = RealtimeOrchestratorScript.new(_model_manager)

	_setup_audio_capture()
	_setup_gpt_live()
	_setup_http()
	_setup_equalizer()
	_setup_xr_settings_ui()
	_prevent_virtual_keyboard_hijack()
	_connect_signals()
	_connect_orchestrator()
	_refresh_all_ui()
	_fetch_remote_models(_model_manager.current_provider)

	var rt_cfg: Dictionary = _model_manager.get_openai_realtime_config()
	var live_model_label: String = String(rt_cfg.get("model", "gpt-live-1"))
	var live_hint: String = "GPT-Live listo (%s, con API key)." % live_model_label if (_gpt_live != null and _gpt_live.has_credentials()) else "GPT-Live activo en modo Demo/Offline (agrega OPENAI_API_KEY o AZURE_FOUNDRY_API_KEY)."
	set_transcript([
		"● " + live_hint,
		"● Micrófono y VAD de hardware activos: habla o toca Iniciar.",
		"● Selector directo XR: usa [◀] y [▶] para cambiar modelos al instante.",
		"● Delegación lista hacia T3Code / OpenCode / Orca API + Visor de Archivos.",
	])


func _setup_audio_capture() -> void:
	_audio_capture = AudioCaptureServiceScript.new()
	add_child(_audio_capture)
	_audio_capture.volume_meter_updated.connect(_on_mic_volume_updated)
	_audio_capture.speech_detected.connect(_on_speech_detected)
	_audio_capture.speech_finished.connect(_on_speech_finished)
	_audio_capture.pcm_chunk_captured.connect(_on_pcm_chunk_captured)


func _setup_gpt_live() -> void:
	_gpt_live = GptLiveClientScript.new()
	_gpt_live.name = "GptLiveClient"
	add_child(_gpt_live)
	_sync_gpt_live_config()
	_gpt_live.connection_changed.connect(_on_gpt_live_connection_changed)
	_gpt_live.speech_started.connect(_on_gpt_live_speech_started)
	_gpt_live.speech_stopped.connect(_on_gpt_live_speech_stopped)
	_gpt_live.audio_delta_received.connect(_on_gpt_live_audio_delta)
	_gpt_live.user_transcript_received.connect(_on_gpt_live_user_transcript)
	_gpt_live.assistant_turn_finished.connect(_on_gpt_live_assistant_turn_finished)
	_gpt_live.tool_call_received.connect(_on_gpt_live_tool_call)
	_gpt_live.error_occurred.connect(_on_gpt_live_error)


func _sync_gpt_live_config() -> void:
	if _gpt_live == null or _model_manager == null:
		return
	var cfg: Dictionary = _model_manager.get_openai_realtime_config()
	var base_instr: String = String(cfg.get("instructions", "")).strip_edges()
	var merged_instr: String = base_instr
	if merged_instr.is_empty():
		merged_instr = GptLiveClientScript.DEFAULT_INSTRUCTIONS
	elif not merged_instr.contains("patch_live_interaction_json"):
		merged_instr += (
			" Todo el comportamiento de interacción, sensibilidad, física 3D y gauges de la mano derecha vive en `live_interaction_profile.json`. "
			+ "Puedes consultar el perfil con `get_live_interaction_json` / `get_settings` y modificar ajustes, reglas (`interaction_rules`) "
			+ "o los gauges visibles (`right_hand_gauges`) usando `patch_live_interaction_json` o `adjust_settings`. Confirma en voz alta lo cambiado."
		)
	_gpt_live.configure(
		String(cfg.get("api_key", "")),
		String(cfg.get("model", "gpt-4o-realtime-preview")),
		String(cfg.get("voice", "alloy")),
		merged_instr,
		String(cfg.get("url", ""))
	)


func _setup_http() -> void:
	_model_http = HTTPRequest.new()
	_model_http.timeout = 5.0
	add_child(_model_http)
	_model_http.request_completed.connect(_on_models_request_completed)


func _setup_equalizer() -> void:
	if _eq_container == null:
		return
	for child in _eq_container.get_children():
		child.queue_free()
	_eq_bars.clear()
	for i in range(5):
		var bar := ColorRect.new()
		bar.custom_minimum_size = Vector2(4, 6)
		bar.color = Color(0.22, 0.74, 0.98) # Cyan accent
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_eq_container.add_child(bar)
		_eq_bars.append(bar)


func _prevent_virtual_keyboard_hijack() -> void:
	if _api_key_edit != null:
		_api_key_edit.virtual_keyboard_enabled = false
	if _custom_model_edit != null:
		_custom_model_edit.virtual_keyboard_enabled = false


func _process(delta: float) -> void:
	_time += delta
	var target_volume := _current_mic_volume if _mic_active else 0.0
	var speed := 14.0 if _is_speaking else 8.0

	for i in range(_eq_bars.size()):
		var harmonic := absf(sin(_time * speed + float(i) * 1.2))
		var height := 4.0 + (target_volume * 22.0) + (harmonic * 6.0 if _is_speaking else 0.0)
		_eq_bars[i].custom_minimum_size.y = clampf(height, 4.0, 26.0)
		if target_volume > 0.05 or _is_speaking:
			_eq_bars[i].color = Color(0.12, 0.94, 0.58) # Active cyber green
		else:
			_eq_bars[i].color = Color(0.22, 0.74, 0.98) # Idle cyan


func _on_mic_volume_updated(volume: float) -> void:
	_current_mic_volume = volume
	mic_volume_meter_updated.emit(volume)


func _on_speech_detected() -> void:
	if not _mic_active:
		return
	if _gpt_live != null and (_gpt_live.is_live_connected() or _gpt_live.is_live_connecting()):
		return
	if _orchestrator.state == _orchestrator.State.IDLE:
		_orchestrator.trigger_wake_word("Voz detectada en hardware")
		SpatialAudioScript.play_listening_start(get_tree())


func _on_speech_finished() -> void:
	if not _mic_active:
		return
	if _gpt_live != null and (_gpt_live.is_live_connected() or _gpt_live.is_live_connecting()):
		return
	if _orchestrator.state == _orchestrator.State.LISTENING:
		_orchestrator.submit_user_utterance("Comando por voz capturado en el espacio")


func _on_pcm_chunk_captured(pcm16_24khz: PackedByteArray) -> void:
	if not _mic_active or _gpt_live == null:
		return
	if _gpt_live.is_live_connected():
		_gpt_live.send_pcm_chunk(pcm16_24khz)


func _on_gpt_live_connection_changed(connected: bool, status_text: String) -> void:
	if _audio_capture != null:
		_audio_capture.set_pcm_streaming(connected and _mic_active)
	if not connected:
		_is_speaking = false
	if _orb_state_label != null:
		_orb_state_label.text = "ESTADO: %s" % ("GPT-LIVE ACTIVO" if connected else "EN ESPERA")
	if _start_button != null:
		if connected:
			_start_button.text = "🟢 GPT-LIVE ACTIVO (DETENER)"
			_start_button.modulate = Color(0.2, 1.0, 0.7)
		elif _gpt_live != null and _gpt_live.is_live_connecting():
			_start_button.text = "⏳ CONECTANDO GPT-LIVE..."
			_start_button.modulate = Color(1.0, 0.85, 0.2)
		else:
			_start_button.text = "🔴 HEY BUDDY / INICIAR"
			_start_button.modulate = Color(1.0, 1.0, 1.0)
	orb_state_changed.emit(1 if connected else 0)
	live_connection_changed.emit(connected)
	_on_message_logged("GPT-LIVE", status_text, "#38bdf8" if connected else "#94a3b8")


func _on_gpt_live_speech_started() -> void:
	_is_speaking = false
	live_barge_in_requested.emit()
	orb_state_changed.emit(1)
	if _orb_state_label != null:
		_orb_state_label.text = "ESTADO: GPT-LIVE ESCUCHANDO"


func _on_gpt_live_speech_stopped() -> void:
	orb_state_changed.emit(2)
	if _orb_state_label != null:
		_orb_state_label.text = "ESTADO: GPT-LIVE PENSANDO"


func _on_gpt_live_audio_delta(pcm16_24khz: PackedByteArray) -> void:
	_is_speaking = true
	orb_state_changed.emit(6)
	if _orb_state_label != null:
		_orb_state_label.text = "ESTADO: GPT-LIVE HABLANDO"
	live_audio_delta_received.emit(pcm16_24khz)


func _on_gpt_live_user_transcript(text: String) -> void:
	_on_message_logged("TÚ (VOZ)", text, "#67e8f9")
	live_user_transcript_received.emit(text)


func _on_gpt_live_assistant_turn_finished(full_text: String) -> void:
	_is_speaking = false
	_on_message_logged("GPT-LIVE", "🔊 " + full_text, "#4ade80")
	var live_on: bool = _gpt_live != null and _gpt_live.is_live_connected()
	orb_state_changed.emit(1 if live_on else 0)
	if _orb_state_label != null:
		_orb_state_label.text = "ESTADO: %s" % ("GPT-LIVE ACTIVO" if live_on else "EN ESPERA")


func _on_gpt_live_tool_call(call_id: String, tool_name: String, arguments: Dictionary) -> void:
	_on_message_logged("GPT-LIVE TOOL", "🛠️ %s(%s)" % [tool_name, JSON.stringify(arguments)], "#c084fc")
	live_tool_call_requested.emit(call_id, tool_name, arguments)


func _on_gpt_live_error(message: String) -> void:
	_on_message_logged("GPT-LIVE", "⚠️ " + message, "#f87171")


func _connect_signals() -> void:
	if _settings_toggle_btn != null:
		_settings_toggle_btn.pressed.connect(toggle_settings_view)
	if _model_badge != null:
		_model_badge.pressed.connect(func() -> void: show_settings(true, "ai"))
	if _model_direct_label != null:
		_model_direct_label.pressed.connect(func() -> void: show_settings(true, "ai"))
	if _close_settings_btn != null:
		_close_settings_btn.pressed.connect(func() -> void: show_settings(false))

	# Direct Model & Provider Cycling Buttons
	if _model_prev_btn != null:
		_model_prev_btn.pressed.connect(func() -> void: _cycle_model(false))
	if _model_next_btn != null:
		_model_next_btn.pressed.connect(func() -> void: _cycle_model(true))
	if _provider_cycle_btn != null:
		_provider_cycle_btn.pressed.connect(func() -> void: _cycle_provider(true))

	if _voice_mic_btn != null:
		_voice_mic_btn.toggled.connect(func(active: bool) -> void:
			_mic_active = active
			if _audio_capture != null:
				_audio_capture.set_active(active)
				if _gpt_live != null:
					_audio_capture.set_pcm_streaming(active and _gpt_live.is_live_connected())
			_voice_mic_btn.text = "🎙️ Mic VAD" if active else "🔇 Mic Off"
		)

	# Start Button
	if _start_button != null:
		_start_button.pressed.connect(func() -> void:
			SpatialAudioScript.play_click(get_tree())
			trigger_voice_session()
		)

	# Quick speech shortcuts
	if _quick_voice_1 != null:
		_quick_voice_1.pressed.connect(func() -> void:
			_submit_or_send_text("Hey Buddy, crea tarjeta 3D con MiniMax")
		)
	if _quick_voice_2 != null:
		_quick_voice_2.pressed.connect(func() -> void:
			_submit_or_send_text("Hey Buddy, corre wZed")
		)
	if _quick_voice_3 != null:
		_quick_voice_3.pressed.connect(func() -> void:
			_submit_or_send_text("Hey Buddy, busca cómo compilar WebXR en Godot")
		)
	if _quick_voice_4 != null:
		_quick_voice_4.pressed.connect(func() -> void:
			_submit_or_send_text("Recentra el espacio")
		)

	# Action Pills
	if _btn_run != null:
		_btn_run.pressed.connect(func() -> void: run_wzed_requested.emit())
	if _btn_create != null:
		_btn_create.pressed.connect(func() -> void: create_module_requested.emit())
	if _btn_vfs != null:
		_btn_vfs.pressed.connect(func() -> void: list_vfs_requested.emit())
	if _btn_browser != null:
		_btn_browser.pressed.connect(func() -> void: open_browser_requested.emit("http://localhost:5173/preview"))

	# Provider Chips in Settings
	if _prov_minimax_btn != null:
		_prov_minimax_btn.pressed.connect(func() -> void: _select_provider(_model_manager.Provider.FREE_REVOLVER))
	if _prov_azure_btn != null:
		_prov_azure_btn.pressed.connect(func() -> void: _select_provider(_model_manager.Provider.GEMINI))
	if _prov_openai_btn != null:
		_prov_openai_btn.pressed.connect(func() -> void: _select_provider(_model_manager.Provider.MODEL_ARK))
	if _prov_local_btn != null:
		_prov_local_btn.pressed.connect(func() -> void: _select_provider(_model_manager.Provider.MINIMAX))

	# Voice Chips
	if _voice_moss_btn != null:
		_voice_moss_btn.pressed.connect(func() -> void: _select_voice("moss_audio", "MOSS (Jarvis)"))
	if _voice_qingse_btn != null:
		_voice_qingse_btn.pressed.connect(func() -> void: _select_voice("male-qn-qingse", "Qingse (Joven)"))
	if _voice_tianmei_btn != null:
		_voice_tianmei_btn.pressed.connect(func() -> void: _select_voice("female-tianmei", "Tianmei (Asistente)"))
	if _voice_alloy_btn != null:
		_voice_alloy_btn.pressed.connect(func() -> void: _select_voice("alloy", "Alloy (Natural)"))

	# Settings buttons & custom models
	if _refresh_models_btn != null:
		_refresh_models_btn.pressed.connect(func() -> void:
			SpatialAudioScript.play_click(get_tree())
			_fetch_remote_models(_model_manager.current_provider)
		)
	if _apply_model_btn != null:
		_apply_model_btn.pressed.connect(_on_apply_custom_model)
	if _custom_model_edit != null:
		_custom_model_edit.text_submitted.connect(func(_t: String) -> void: _on_apply_custom_model())

	if _show_key_btn != null:
		_show_key_btn.pressed.connect(_on_show_key_pressed)
	if _paste_key_btn != null:
		_paste_key_btn.pressed.connect(_on_paste_key_pressed)
	if _save_config_btn != null:
		_save_config_btn.pressed.connect(_on_save_config_pressed)
	if _load_secrets_btn != null:
		_load_secrets_btn.pressed.connect(_on_load_secrets_pressed)
	if _test_voice_btn != null:
		_test_voice_btn.pressed.connect(_on_test_voice_pressed)


func _connect_orchestrator() -> void:
	if _orchestrator == null:
		return
	_orchestrator.state_changed.connect(_on_orchestrator_state_changed)
	_orchestrator.message_logged.connect(_on_message_logged)
	_orchestrator.orb_state_requested.connect(func(orb_state: int) -> void: orb_state_changed.emit(orb_state))


func _cycle_model(forward: bool) -> void:
	SpatialAudioScript.play_click(get_tree())
	var new_model := _model_manager.cycle_model(forward)
	_refresh_all_ui()
	append_log("⚡ Modelo cambiado a: %s" % new_model)
	if _test_result_label != null:
		_test_result_label.text = "Modelo: %s" % new_model


func _cycle_provider(forward: bool) -> void:
	SpatialAudioScript.play_click(get_tree())
	var prov_id := _model_manager.cycle_provider(forward)
	_refresh_all_ui()
	_fetch_remote_models(prov_id)
	append_log("🌐 Proveedor cambiado a: %s (%s)" % [
		_model_manager.PROVIDER_NAMES.get(prov_id, ""),
		_model_manager.current_model
	])


func _select_provider(prov_id: int) -> void:
	SpatialAudioScript.play_click(get_tree())
	_model_manager.set_provider(prov_id as LiveModelManagerScript.Provider)
	_refresh_all_ui()
	_fetch_remote_models(prov_id)
	append_log("Proveedor activo: %s" % _model_manager.PROVIDER_NAMES.get(prov_id, ""))


func _select_model(model_name: String) -> void:
	SpatialAudioScript.play_click(get_tree())
	_model_manager.current_model = model_name
	_model_manager.save_config()
	_refresh_all_ui()
	append_log("Modelo seleccionado: %s" % model_name)


func _select_voice(voice_id: String, voice_name: String) -> void:
	SpatialAudioScript.play_click(get_tree())
	_model_manager.voice_id = voice_id
	_model_manager.save_config()
	if _test_result_label != null:
		_test_result_label.text = "Voz: %s" % voice_name


func _refresh_all_ui() -> void:
	var prov_id: int = _model_manager.current_provider
	var prov_name: String = _model_manager.PROVIDER_NAMES.get(prov_id, "MiniMax")
	var active_model: String = _model_manager.current_model

	# Header badge
	if _model_badge != null:
		_model_badge.text = "● GPT-LIVE + %s (%s)" % [prov_name.to_upper(), active_model.to_upper()]

	# Selector bar
	if _provider_cycle_btn != null:
		_provider_cycle_btn.text = "🌐 %s" % prov_name.split(" ")[0]
	if _model_direct_label != null:
		_model_direct_label.text = "⚡ %s" % active_model

	# Provider buttons highlight
	if _prov_minimax_btn != null:
		_prov_minimax_btn.modulate = Color(1.2, 1.2, 1.2) if prov_id == _model_manager.Provider.FREE_REVOLVER else Color(0.7, 0.7, 0.7)
	if _prov_azure_btn != null:
		_prov_azure_btn.modulate = Color(1.2, 1.2, 1.2) if prov_id == _model_manager.Provider.GEMINI else Color(0.7, 0.7, 0.7)
	if _prov_openai_btn != null:
		_prov_openai_btn.modulate = Color(1.2, 1.2, 1.2) if prov_id == _model_manager.Provider.MODEL_ARK else Color(0.7, 0.7, 0.7)
	if _prov_local_btn != null:
		_prov_local_btn.modulate = Color(1.2, 1.2, 1.2) if prov_id == _model_manager.Provider.MINIMAX else Color(0.7, 0.7, 0.7)

	# API Key field
	if _api_key_edit != null and not _model_manager.api_key.is_empty():
		_api_key_edit.text = _model_manager.api_key

	_rebuild_model_chips()


func _rebuild_model_chips() -> void:
	if _model_chips_container == null:
		return
	for child in _model_chips_container.get_children():
		child.queue_free()

	var models := _model_manager.get_models_for_provider(_model_manager.current_provider)
	for m in models:
		var btn := Button.new()
		btn.text = str(m)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if str(m) == _model_manager.current_model:
			btn.text = "⚡ " + str(m)
			btn.modulate = Color(0.2, 1.0, 0.8) # Active highlight
		btn.pressed.connect(func() -> void: _select_model(str(m)))
		_model_chips_container.add_child(btn)


func _on_apply_custom_model() -> void:
	if _custom_model_edit == null:
		return
	var text: String = _custom_model_edit.text.strip_edges()
	if text.is_empty():
		return
	SpatialAudioScript.play_click(get_tree())
	_model_manager.set_custom_model(text)
	_custom_model_edit.text = ""
	_refresh_all_ui()
	append_log("⚡ Modelo personalizado configurado: %s" % text)
	if _test_result_label != null:
		_test_result_label.text = "Modelo activo: %s" % text


func _fetch_remote_models(provider_id: int) -> void:
	if _model_http == null:
		return
	var req_info: Dictionary = _model_manager.get_models_endpoint_and_headers(provider_id)
	var url: String = req_info.get("url", "")
	var headers: PackedStringArray = req_info.get("headers", PackedStringArray())
	if url.is_empty():
		return
	if provider_id != _model_manager.Provider.MOCK_LOCAL and _model_manager.api_key.is_empty() and _model_manager.custom_endpoint.is_empty():
		return
	_model_http.cancel_request()
	_model_http.request(url, headers, HTTPClient.METHOD_GET)
	if _test_result_label != null:
		_test_result_label.text = "Consultando modelos en API..."


func _on_models_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var json_str := body.get_string_from_utf8()
		var provider_id: int = _model_manager.current_provider
		var fetched: Array = _model_manager.parse_and_store_models_response(provider_id, json_str)
		if fetched.size() > 0:
			if not fetched.has(_model_manager.current_model):
				if fetched.has("m3.1-flash"):
					_model_manager.current_model = "m3.1-flash"
				elif fetched.has("gpt-4o-realtime-preview"):
					_model_manager.current_model = "gpt-4o-realtime-preview"
				else:
					_model_manager.current_model = str(fetched[0])
				_model_manager.save_config()
			_refresh_all_ui()
			if _test_result_label != null:
				_test_result_label.text = "Modelos remotos: %d disponibles" % fetched.size()
			append_log("📡 Lista de modelos actualizada desde el proveedor (%d modelos)" % fetched.size())
	else:
		if _test_result_label != null and _model_manager.current_provider != _model_manager.Provider.MOCK_LOCAL:
			_test_result_label.text = "Modo offline / modelos guardados en caché."


func _on_show_key_pressed() -> void:
	if _api_key_edit != null:
		_api_key_edit.secret = not _api_key_edit.secret
		if _show_key_btn != null:
			_show_key_btn.text = "🔒" if not _api_key_edit.secret else "👁"


func _on_paste_key_pressed() -> void:
	if _api_key_edit != null:
		var clip: String = DisplayServer.clipboard_get().strip_edges()
		if not clip.is_empty():
			_api_key_edit.text = clip
			if _test_result_label != null:
				_test_result_label.text = "API Key pegada desde el portapapeles."


func _on_save_config_pressed() -> void:
	if _api_key_edit != null:
		var entered_key: String = _api_key_edit.text.strip_edges()
		_model_manager.api_key = entered_key
		if _model_manager.current_provider == _model_manager.Provider.OPENAI_REALTIME or entered_key.begins_with("sk-"):
			_model_manager.openai_api_key = entered_key
	var ok: bool = _model_manager.save_config()
	_sync_gpt_live_config()
	_refresh_all_ui()
	_fetch_remote_models(_model_manager.current_provider)
	if _test_result_label != null:
		_test_result_label.text = "✅ Guardado en %s" % LiveModelManagerScript.CONFIG_PATH if ok else "❌ Error al guardar"
	append_log("Configuración guardada: %s (%s)" % [_model_manager.get_badge_text(), _model_manager.current_model])


func _on_load_secrets_pressed() -> void:
	var result: Dictionary = _model_manager.scan_and_import_secrets()
	_sync_gpt_live_config()
	if result.get("success", false):
		_refresh_all_ui()
		_fetch_remote_models(_model_manager.current_provider)
		if _test_result_label != null:
			_test_result_label.text = "✅ " + str(result.get("message", ""))
		append_log("Secretos importados: %s" % str(result.get("message", "")))
	else:
		if _test_result_label != null:
			_test_result_label.text = "⚠️ " + str(result.get("message", ""))


func _on_test_voice_pressed() -> void:
	SpatialAudioScript.play_voice_response(get_tree())
	if _test_result_label != null:
		_test_result_label.text = "🔊 Probando voz %s..." % _model_manager.voice_id
	_orchestrator.submit_user_utterance("Prueba de voz en el orbe espacial")


func _on_orchestrator_state_changed(_new_state: int, state_name: String) -> void:
	if _orb_state_label != null:
		_orb_state_label.text = "ESTADO: %s" % state_name.to_upper()
	_is_speaking = _new_state == _orchestrator.State.SPEAKING
	if _start_button != null:
		match _new_state:
			_orchestrator.State.IDLE:
				_start_button.text = "🔴 HEY BUDDY / INICIAR"
				_start_button.modulate = Color(1.0, 1.0, 1.0)
			_orchestrator.State.LISTENING:
				_start_button.text = "🎙️ ESCUCHANDO..."
				_start_button.modulate = Color(0.2, 1.0, 0.6)
			_orchestrator.State.GPT_LIVE_THINKING:
				_start_button.text = "🧠 GPT-LIVE PENSANDO..."
				_start_button.modulate = Color(0.8, 0.4, 1.0)
			_orchestrator.State.DELEGATING:
				_start_button.text = "⚡ DELEGANDO A MINIMAX..."
				_start_button.modulate = Color(1.0, 0.8, 0.2)
			_orchestrator.State.EXPERT_EXECUTING:
				_start_button.text = "⚙️ MINIMAX EJECUTANDO..."
				_start_button.modulate = Color(0.9, 0.6, 0.2)
			_orchestrator.State.SPEAKING:
				_start_button.text = "🔊 GPT-LIVE HABLANDO..."
				_start_button.modulate = Color(0.2, 0.9, 1.0)


func _on_message_logged(speaker: String, text: String, color_hex: String) -> void:
	if _transcript_label == null:
		return
	var time := Time.get_time_string_from_system()
	_transcript_label.append_text("[color=#64748b][%s][/color] [color=%s][b]%s:[/b][/color] %s\n" % [time, color_hex, speaker, text])


func toggle_settings_view() -> void:
	show_settings(_transcript_view.visible)


func show_settings(show: bool, tab: String = "") -> void:
	if show and not tab.is_empty():
		_switch_settings_tab(tab)
	elif show:
		_switch_settings_tab(_active_settings_tab)
	if _transcript_view != null:
		_transcript_view.visible = not show
	if _settings_view != null:
		_settings_view.visible = show
	if _settings_toggle_btn != null:
		_settings_toggle_btn.text = "◀" if show else "⚙️"
	if show:
		_refresh_xr_settings_ui()


func _setup_xr_settings_ui() -> void:
	if _settings_view == null or _xr_settings_scroll != null:
		return
	for child in _settings_view.get_children():
		if child is Control:
			_ai_settings_nodes.append(child as Control)

	var tab_row := HBoxContainer.new()
	tab_row.name = "SettingsTabsRow"
	tab_row.add_theme_constant_override("separation", 6)

	_xr_tab_btn = Button.new()
	_xr_tab_btn.text = "✋ Manos y XR (Voz)"
	_xr_tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xr_tab_btn.custom_minimum_size = Vector2(0, 34)
	_xr_tab_btn.focus_mode = Control.FOCUS_NONE
	_xr_tab_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree())
		_switch_settings_tab("xr")
	)
	tab_row.add_child(_xr_tab_btn)

	_ai_tab_btn = Button.new()
	_ai_tab_btn.text = "🤖 Voz IA y Modelos"
	_ai_tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_tab_btn.custom_minimum_size = Vector2(0, 34)
	_ai_tab_btn.focus_mode = Control.FOCUS_NONE
	_ai_tab_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree())
		_switch_settings_tab("ai")
	)
	tab_row.add_child(_ai_tab_btn)

	_live_json_tab_btn = Button.new()
	_live_json_tab_btn.text = "📄 Live JSON"
	_live_json_tab_btn.custom_minimum_size = Vector2(114, 34)
	_live_json_tab_btn.focus_mode = Control.FOCUS_NONE
	_live_json_tab_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree())
		_switch_settings_tab("json")
	)
	tab_row.add_child(_live_json_tab_btn)

	var voice_quick_btn := Button.new()
	voice_quick_btn.text = "🎙️ Voz Live"
	voice_quick_btn.custom_minimum_size = Vector2(110, 34)
	voice_quick_btn.focus_mode = Control.FOCUS_NONE
	voice_quick_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree())
		trigger_voice_session()
	)
	tab_row.add_child(voice_quick_btn)

	var back_top_btn := Button.new()
	back_top_btn.text = "◀ Volver"
	back_top_btn.custom_minimum_size = Vector2(88, 34)
	back_top_btn.focus_mode = Control.FOCUS_NONE
	back_top_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree())
		show_settings(false)
	)
	tab_row.add_child(back_top_btn)

	_settings_view.add_child(tab_row)
	_settings_view.move_child(tab_row, 0)

	_live_json_panel = VBoxContainer.new()
	_live_json_panel.name = "LiveJsonPanel"
	_live_json_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_live_json_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_live_json_panel.add_theme_constant_override("separation", 6)
	_live_json_panel.visible = false
	_settings_view.add_child(_live_json_panel)

	var json_toolbar := HBoxContainer.new()
	json_toolbar.add_theme_constant_override("separation", 6)
	_live_json_meta_label = Label.new()
	_live_json_meta_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_live_json_meta_label.text = "Perfil JSON en vivo · rev 0"
	_live_json_meta_label.add_theme_font_size_override("font_size", 13)
	_live_json_meta_label.add_theme_color_override("font_color", Color(0.55, 0.90, 1.0, 0.95))
	json_toolbar.add_child(_live_json_meta_label)

	var reload_json_btn := Button.new()
	reload_json_btn.text = "↻ Recargar Archivo"
	reload_json_btn.custom_minimum_size = Vector2(142, 32)
	reload_json_btn.focus_mode = Control.FOCUS_NONE
	reload_json_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree())
		var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
		if mgr.has_method("poll_external_live_json"):
			mgr.call("poll_external_live_json")
		_refresh_live_json_ui()
	)
	json_toolbar.add_child(reload_json_btn)

	var reset_json_btn := Button.new()
	reset_json_btn.text = "↺ Reset JSON"
	reset_json_btn.custom_minimum_size = Vector2(112, 32)
	reset_json_btn.focus_mode = Control.FOCUS_NONE
	reset_json_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree())
		var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
		mgr.reset_defaults(true)
		_refresh_live_json_ui()
	)
	json_toolbar.add_child(reset_json_btn)
	_live_json_panel.add_child(json_toolbar)

	_live_json_preview = RichTextLabel.new()
	_live_json_preview.name = "LiveJsonPreview"
	_live_json_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_live_json_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_live_json_preview.selection_enabled = true
	_live_json_preview.scroll_following = false
	_live_json_preview.add_theme_font_size_override("normal_font_size", 12)
	_live_json_preview.add_theme_color_override("default_color", Color(0.78, 0.94, 1.0, 0.96))
	_live_json_panel.add_child(_live_json_preview)

	_xr_settings_scroll = ScrollContainer.new()
	_xr_settings_scroll.name = "XrSettingsScroll"
	_xr_settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_xr_settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xr_settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_view.add_child(_xr_settings_scroll)

	_xr_settings_list = VBoxContainer.new()
	_xr_settings_list.name = "XrSettingsList"
	_xr_settings_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xr_settings_list.add_theme_constant_override("separation", 6)
	_xr_settings_scroll.add_child(_xr_settings_list)

	var hint_lbl := Label.new()
	hint_lbl.text = "🗣️ Ajusta todo por voz: 'subí sensibilidad de pinza', 'modo preciso', 'ocultá el rayo', 'baja suavizado'"
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.add_theme_color_override("font_color", Color(0.55, 0.90, 1.0, 0.95))
	hint_lbl.add_theme_font_size_override("font_size", 14)
	_xr_settings_list.add_child(hint_lbl)

	var presets_row := HBoxContainer.new()
	presets_row.add_theme_constant_override("separation", 6)
	var preset_defs := [
		{"id": "preciso", "label": "🎯 Preciso"},
		{"id": "balanceado", "label": "⚖️ Balanceado"},
		{"id": "rapido", "label": "⚡ Rápido"},
		{"id": "minimalista", "label": "🪶 Minimalista"},
		{"id": "reset", "label": "↺ Reset"},
	]
	for p_item in preset_defs:
		var p_btn := Button.new()
		p_btn.text = str(p_item["label"])
		p_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p_btn.custom_minimum_size = Vector2(0, 34)
		p_btn.focus_mode = Control.FOCUS_NONE
		var p_id: String = str(p_item["id"])
		p_btn.pressed.connect(func() -> void:
			SpatialAudioScript.play_click(get_tree())
			var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
			if p_id == "reset":
				mgr.reset_defaults()
			else:
				mgr.apply_preset(p_id)
		)
		presets_row.add_child(p_btn)
	_xr_settings_list.add_child(presets_row)

	var ordered_keys: Array[String] = [
		"pinch_sensitivity",
		"grip_sensitivity",
		"pointer_smoothing",
		"pinch_lock_strength",
		"pinch_drag_threshold_cm",
		"direct_grab_radius_cm",
		"hand_skeleton_opacity",
		"ray_visible",
		"reticle_visible",
		"near_field_enabled",
		"near_field_poke_cm",
		"palm_menu_enabled",
		"palm_menu_hold_sec",
		"panel_wall_snap",
		"panel_auto_face_user",
		"grab_bar_visible",
		"passthrough_enabled",
		"room_mesh_mode",
		"bimanual_auto_recenter",
		"haptic_strength",
		"reduced_motion",
		"audio_volume",
		"audio_muted",
		"mic_vad_threshold",
		"mic_silence_timeout_sec",
	]
	for s_key in ordered_keys:
		if not SpatialSettingsManagerScript.SETTING_SPECS.has(s_key):
			continue
		var spec: Dictionary = SpatialSettingsManagerScript.SETTING_SPECS[s_key]
		var s_type: String = str(spec.get("type", "float"))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var lbl := Label.new()
		lbl.text = "%s · %s" % [str(spec.get("category", "XR")), str(spec.get("label_es", s_key))]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 14)
		row.add_child(lbl)

		if s_type == "bool":
			var t_btn := Button.new()
			t_btn.custom_minimum_size = Vector2(138, 32)
			t_btn.focus_mode = Control.FOCUS_NONE
			var key_c: String = s_key
			t_btn.pressed.connect(func() -> void:
				SpatialAudioScript.play_click(get_tree())
				var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
				mgr.set_setting(key_c, not mgr.get_bool(key_c))
			)
			row.add_child(t_btn)
			_xr_value_controls[s_key] = t_btn
		elif s_type == "enum":
			var e_btn := Button.new()
			e_btn.custom_minimum_size = Vector2(138, 32)
			e_btn.focus_mode = Control.FOCUS_NONE
			var key_e: String = s_key
			e_btn.pressed.connect(func() -> void:
				SpatialAudioScript.play_click(get_tree())
				var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
				mgr.step_setting(key_e, 1, 1)
			)
			row.add_child(e_btn)
			_xr_value_controls[s_key] = e_btn
		else:
			var dec_btn := Button.new()
			dec_btn.text = "－"
			dec_btn.custom_minimum_size = Vector2(40, 32)
			dec_btn.focus_mode = Control.FOCUS_NONE
			var key_d: String = s_key
			dec_btn.pressed.connect(func() -> void:
				SpatialAudioScript.play_click(get_tree())
				var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
				mgr.step_setting(key_d, -1, 1)
			)
			row.add_child(dec_btn)

			var val_lbl := Label.new()
			val_lbl.custom_minimum_size = Vector2(74, 32)
			val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			val_lbl.add_theme_font_size_override("font_size", 14)
			row.add_child(val_lbl)
			_xr_value_controls[s_key] = val_lbl

			var inc_btn := Button.new()
			inc_btn.text = "＋"
			inc_btn.custom_minimum_size = Vector2(40, 32)
			inc_btn.focus_mode = Control.FOCUS_NONE
			var key_i: String = s_key
			inc_btn.pressed.connect(func() -> void:
				SpatialAudioScript.play_click(get_tree())
				var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
				mgr.step_setting(key_i, 1, 1)
			)
			row.add_child(inc_btn)

		_xr_settings_list.add_child(row)

	_switch_settings_tab(_active_settings_tab)


func _ensure_settings_mgr() -> SpatialSettingsManagerScript:
	if _settings_mgr == null:
		_settings_mgr = SpatialSettingsManagerScript.new(true)
	return _settings_mgr as SpatialSettingsManagerScript


func bind_settings_manager(mgr: RefCounted) -> void:
	if mgr == null:
		return
	_settings_mgr = mgr
	if mgr.has_signal("settings_changed") and not mgr.is_connected("settings_changed", _on_bound_settings_changed):
		mgr.connect("settings_changed", _on_bound_settings_changed)
	if mgr.has_signal("live_json_updated") and not mgr.is_connected("live_json_updated", _on_bound_live_json_updated):
		mgr.connect("live_json_updated", _on_bound_live_json_updated)
	_refresh_xr_settings_ui()
	_refresh_live_json_ui()


func _on_bound_settings_changed(_changed_keys: PackedStringArray, _snapshot: Dictionary) -> void:
	_refresh_xr_settings_ui()
	_refresh_live_json_ui()


func _on_bound_live_json_updated(_changed_keys: PackedStringArray, _document: Dictionary, _actor: String) -> void:
	_refresh_xr_settings_ui()
	_refresh_live_json_ui()


func _switch_settings_tab(tab_name: String) -> void:
	if tab_name == "ai" or tab_name == "json" or tab_name == "xr":
		_active_settings_tab = tab_name
	else:
		_active_settings_tab = "xr"
	var show_xr: bool = (_active_settings_tab == "xr")
	var show_ai: bool = (_active_settings_tab == "ai")
	var show_json: bool = (_active_settings_tab == "json")
	if _xr_settings_scroll != null:
		_xr_settings_scroll.visible = show_xr
	for ctrl in _ai_settings_nodes:
		if ctrl != null and is_instance_valid(ctrl):
			ctrl.visible = show_ai
	if _live_json_panel != null:
		_live_json_panel.visible = show_json
	if _xr_tab_btn != null:
		_xr_tab_btn.modulate = Color(0.35, 1.0, 0.82) if show_xr else Color(0.72, 0.78, 0.88)
	if _ai_tab_btn != null:
		_ai_tab_btn.modulate = Color(0.35, 1.0, 0.82) if show_ai else Color(0.72, 0.78, 0.88)
	if _live_json_tab_btn != null:
		_live_json_tab_btn.modulate = Color(0.35, 1.0, 0.82) if show_json else Color(0.72, 0.78, 0.88)
	if show_xr:
		_refresh_xr_settings_ui()
	elif show_json:
		_refresh_live_json_ui()


func _refresh_live_json_ui() -> void:
	if _live_json_preview == null or not is_instance_valid(_live_json_preview):
		return
	var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
	var doc: Dictionary = mgr.get_live_document()
	var profile_name: String = str(doc.get("profile_name", "balanceado"))
	var updated_by: String = str(doc.get("updated_by", "system"))
	var gauges: Array[String] = mgr.get_right_hand_gauges()
	var adaptive_d: Dictionary = doc.get("adaptive_model", {})
	var hist_arr: Array = adaptive_d.get("history", [])
	if _live_json_meta_label != null and is_instance_valid(_live_json_meta_label):
		_live_json_meta_label.text = "perfil: %s · por: %s · cambios: %d · gauges derecha: %d · %s" % [
			profile_name,
			updated_by,
			hist_arr.size(),
			gauges.size(),
			SpatialSettingsManagerScript.LIVE_JSON_PATH,
		]
	_live_json_preview.text = mgr.get_live_json_string(true)


func _refresh_xr_settings_ui() -> void:
	if _xr_value_controls.is_empty():
		return
	var mgr: SpatialSettingsManagerScript = _ensure_settings_mgr()
	for k_var in _xr_value_controls.keys():
		var k: String = str(k_var)
		var ctrl_var: Variant = _xr_value_controls[k]
		if not (ctrl_var is Control) or not is_instance_valid(ctrl_var as Control):
			continue
		var spec: Dictionary = SpatialSettingsManagerScript.SETTING_SPECS.get(k, {})
		var s_type: String = str(spec.get("type", "float"))
		if s_type == "bool" and ctrl_var is Button:
			var b: bool = mgr.get_bool(k)
			var btn := ctrl_var as Button
			btn.text = "✅ ON" if b else "⭕ OFF"
			btn.modulate = Color(0.42, 1.0, 0.72) if b else Color(0.85, 0.72, 0.72)
		elif s_type == "enum" and ctrl_var is Button:
			(ctrl_var as Button).text = mgr.format_value(k)
		elif ctrl_var is Label:
			(ctrl_var as Label).text = mgr.format_value(k)


func get_audio_capture() -> AudioCaptureServiceScript:
	return _audio_capture


func set_transcript(lines: Array) -> void:
	if _transcript_label == null:
		return
	_transcript_label.clear()
	for line in lines:
		_transcript_label.append_text("• %s\n" % str(line))


func append_log(text: String) -> void:
	if _transcript_label != null:
		_transcript_label.append_text("  %s\n" % text)


func get_orchestrator() -> RealtimeOrchestratorScript:
	return _orchestrator


func get_gpt_live_client() -> GptLiveClientScript:
	return _gpt_live


## Toggles a real OpenAI GPT Live WebSocket session when an OPENAI_API_KEY is available,
## otherwise falls back to the local RealtimeAgentOrchestrator demo pipeline.
func trigger_voice_session() -> void:
	_sync_gpt_live_config()
	if _gpt_live != null:
		if _gpt_live.is_live_connected() or _gpt_live.is_live_connecting():
			_gpt_live.disconnect_live()
			live_barge_in_requested.emit()
			return
		if _gpt_live.has_credentials():
			if _gpt_live.connect_live():
				return
	if _orchestrator != null:
		_orchestrator.trigger_start_button()


func _submit_or_send_text(text: String) -> void:
	if _gpt_live != null and _gpt_live.is_live_connected():
		_on_message_logged("TÚ", text, "#67e8f9")
		_gpt_live.send_text_turn(text)
	elif _orchestrator != null:
		_orchestrator.submit_user_utterance(text)
