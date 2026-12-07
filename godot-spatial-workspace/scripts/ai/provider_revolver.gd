class_name ProviderRevolver
extends RefCounted
## Multi-provider router with Free Tier Revolver (HTTP 429 failover) and live
## Cost Control across Gemini, Model Ark, MiniMax, and local Edge fallback.

signal slot_selected(slot: Dictionary, reason: String)
signal revolver_rotated(from_slot_id: String, to_slot_id: String, reason: String)
signal cost_updated(summary: Dictionary)
signal budget_alert(level: String, spent_usd: float, cap_usd: float)

const DEFAULT_SLOT_DEFS := [
	{
		"id": "gemini_free",
		"provider": "gemini",
		"display": "Gemini 2.5 Flash (Free)",
		"model": "gemini-2.5-flash",
		"free_tier": true,
		"rpm_limit": 15,
		"rpd_limit": 1500,
		"cost_in_per_1m": 0.0,
		"cost_out_per_1m": 0.0,
		"baseline_paid_per_1m": 0.60,
	},
	{
		"id": "ark_free",
		"provider": "model_ark",
		"display": "Model Ark Coding (Free Quota)",
		"model": "ark-code-latest",
		"free_tier": true,
		"rpm_limit": 20,
		"rpd_limit": 1000,
		"cost_in_per_1m": 0.0,
		"cost_out_per_1m": 0.0,
		"baseline_paid_per_1m": 0.80,
	},
	{
		"id": "minimax_free",
		"provider": "minimax",
		"display": "MiniMax M3.1-Flash (Free Burst)",
		"model": "m3.1-flash",
		"free_tier": true,
		"rpm_limit": 25,
		"rpd_limit": 1200,
		"cost_in_per_1m": 0.0,
		"cost_out_per_1m": 0.0,
		"baseline_paid_per_1m": 0.50,
	},
	{
		"id": "gemini_paid",
		"provider": "gemini",
		"display": "Gemini 2.5 Pro (Paid)",
		"model": "gemini-2.5-pro",
		"free_tier": false,
		"rpm_limit": 60,
		"rpd_limit": 10000,
		"cost_in_per_1m": 1.25,
		"cost_out_per_1m": 5.00,
		"baseline_paid_per_1m": 3.00,
	},
	{
		"id": "ark_paid",
		"provider": "model_ark",
		"display": "Model Ark Doubao Pro (Paid)",
		"model": "doubao-1.5-pro-32k",
		"free_tier": false,
		"rpm_limit": 60,
		"rpd_limit": 10000,
		"cost_in_per_1m": 0.40,
		"cost_out_per_1m": 1.20,
		"baseline_paid_per_1m": 0.80,
	},
	{
		"id": "minimax_paid",
		"provider": "minimax",
		"display": "MiniMax Text-01 (Paid)",
		"model": "MiniMax-Text-01",
		"free_tier": false,
		"rpm_limit": 60,
		"rpd_limit": 10000,
		"cost_in_per_1m": 0.20,
		"cost_out_per_1m": 1.10,
		"baseline_paid_per_1m": 0.65,
	},
	{
		"id": "edge_local",
		"provider": "local",
		"display": "Edge Fallback (On-Device)",
		"model": "needle-3-local",
		"free_tier": true,
		"rpm_limit": 999,
		"rpd_limit": 999999,
		"cost_in_per_1m": 0.0,
		"cost_out_per_1m": 0.0,
		"baseline_paid_per_1m": 0.40,
	},
]

const FREE_REVOLVER_ORDER := ["gemini_free", "ark_free", "minimax_free"]

var routing_mode: String = "free_revolver"
var daily_budget_usd: float = 1.00
var session_spent_usd: float = 0.0
var estimated_saved_usd: float = 0.0
var total_tokens_in: int = 0
var total_tokens_out: int = 0
var total_requests: int = 0
var failover_count: int = 0
var prefer_free_tier: bool = true
var hard_cap_enabled: bool = true

var _slots: Array[Dictionary] = []
var _slot_by_id: Dictionary = {}
var _revolver_index: int = 0
var _active_slot_id: String = "gemini_free"
var _last_alert_level: String = ""


func _init() -> void:
	_reset_slots()


func _reset_slots() -> void:
	_slots.clear()
	_slot_by_id.clear()
	for raw_def in DEFAULT_SLOT_DEFS:
		var slot: Dictionary = raw_def.duplicate(true)
		slot["status"] = "READY"
		slot["rpm_used"] = 0
		slot["rpd_used"] = 0
		slot["cooldown_until_ms"] = 0
		slot["requests"] = 0
		slot["tokens_in"] = 0
		slot["tokens_out"] = 0
		slot["spent_usd"] = 0.0
		slot["saved_usd"] = 0.0
		_slots.append(slot)
		_slot_by_id[String(slot["id"])] = slot


func set_routing_mode(mode: String) -> void:
	var cleaned := mode.strip_edges().to_lower()
	if cleaned not in ["free_revolver", "gemini", "model_ark", "minimax"]:
		cleaned = "free_revolver"
	routing_mode = cleaned
	var active := acquire_slot("routing_switch", 0)
	cost_updated.emit(get_cost_summary())
	if not active.is_empty():
		_active_slot_id = String(active["id"])


func set_budget_cap(usd: float, hard_cap: bool = true) -> void:
	daily_budget_usd = maxf(0.0, usd)
	hard_cap_enabled = hard_cap
	_last_alert_level = ""
	if hard_cap_enabled and session_spent_usd >= daily_budget_usd:
		budget_alert.emit("HARD_CAP", session_spent_usd, daily_budget_usd)
	cost_updated.emit(get_cost_summary())


func reset_cooldowns() -> void:
	for slot in _slots:
		slot["status"] = "READY"
		slot["cooldown_until_ms"] = 0
		slot["rpm_used"] = 0
	cost_updated.emit(get_cost_summary())


func reset_cost_counters() -> void:
	session_spent_usd = 0.0
	estimated_saved_usd = 0.0
	total_tokens_in = 0
	total_tokens_out = 0
	total_requests = 0
	failover_count = 0
	_last_alert_level = ""
	for slot in _slots:
		slot["requests"] = 0
		slot["tokens_in"] = 0
		slot["tokens_out"] = 0
		slot["spent_usd"] = 0.0
		slot["saved_usd"] = 0.0
	cost_updated.emit(get_cost_summary())


func acquire_slot(task_kind: String = "general", estimated_tokens: int = 1200) -> Dictionary:
	_refresh_expired_cooldowns()
	var prev_id := _active_slot_id
	var cap_reached := hard_cap_enabled and session_spent_usd >= daily_budget_usd
	var chosen: Dictionary = {}
	var reason := ""

	if routing_mode == "free_revolver" or (not prefer_free_tier and cap_reached):
		if not prefer_free_tier and cap_reached:
			budget_alert.emit("HARD_CAP", session_spent_usd, daily_budget_usd)
			reason = "Hard Cap ($%.2f) bloqueó tier pago -> Free Revolver" % daily_budget_usd
		else:
			reason = "Free Tier Revolver (%s)" % task_kind
		chosen = _pick_next_free_revolver_slot()
	else:
		var free_slot := _find_slot_for_provider(routing_mode, true)
		var paid_slot := _find_slot_for_provider(routing_mode, false)
		if (prefer_free_tier or cap_reached) and _is_slot_healthy(free_slot):
			chosen = free_slot
			reason = "%s Free Quota (%s)" % [routing_mode, task_kind]
		elif not cap_reached and _is_slot_healthy(paid_slot) and not prefer_free_tier:
			chosen = paid_slot
			reason = "%s Paid Tier (%s)" % [routing_mode, task_kind]
		elif _is_slot_healthy(free_slot):
			chosen = free_slot
			reason = "%s Free Fallback (%s)" % [routing_mode, task_kind]
		elif not cap_reached and _is_slot_healthy(paid_slot):
			chosen = paid_slot
			reason = "%s Paid Failover (%s)" % [routing_mode, task_kind]
		else:
			if cap_reached:
				budget_alert.emit("HARD_CAP", session_spent_usd, daily_budget_usd)
			chosen = _pick_next_free_revolver_slot()
			reason = "Failover %s -> %s" % [routing_mode, String(chosen.get("id", ""))]

	if chosen.is_empty():
		chosen = _slot_by_id.get("edge_local", {})
		reason = "Edge Fallback Local"

	var next_id := String(chosen.get("id", "edge_local"))
	if estimated_tokens > 0:
		chosen["rpm_used"] = int(chosen.get("rpm_used", 0)) + 1

	_active_slot_id = next_id
	if not prev_id.is_empty() and prev_id != next_id and _slot_by_id.has(prev_id) and String(_slot_by_id[prev_id].get("status", "")) == "RATE_LIMITED_429":
		revolver_rotated.emit(prev_id, next_id, reason)
	slot_selected.emit(chosen.duplicate(true), reason)
	return chosen.duplicate(true)


func report_rate_limit(slot_id: String, cooldown_sec: float = 20.0) -> Dictionary:
	var target_id := slot_id if _slot_by_id.has(slot_id) else _active_slot_id
	if not _slot_by_id.has(target_id):
		return {}

	var limited_slot: Dictionary = _slot_by_id[target_id]
	limited_slot["status"] = "RATE_LIMITED_429"
	limited_slot["cooldown_until_ms"] = Time.get_ticks_msec() + int(maxf(1.0, cooldown_sec) * 1000.0)
	failover_count += 1

	var free_idx := FREE_REVOLVER_ORDER.find(target_id)
	if free_idx >= 0:
		_revolver_index = (free_idx + 1) % FREE_REVOLVER_ORDER.size()

	var next_slot := _pick_next_free_revolver_slot()
	var next_id := String(next_slot.get("id", "edge_local"))
	_active_slot_id = next_id

	var reason := "429 Rate Limit en %s -> rotado a %s" % [
		String(limited_slot.get("display", target_id)),
		String(next_slot.get("display", next_id)),
	]
	revolver_rotated.emit(target_id, next_id, reason)
	slot_selected.emit(next_slot.duplicate(true), reason)
	cost_updated.emit(get_cost_summary())
	return next_slot.duplicate(true)


func simulate_rate_limit_failover() -> Dictionary:
	return report_rate_limit(_active_slot_id, 18.0)


func record_usage(slot_id: String, input_tokens: int, output_tokens: int) -> Dictionary:
	var target_id := slot_id if _slot_by_id.has(slot_id) else _active_slot_id
	var slot: Dictionary = _slot_by_id.get(target_id, _slot_by_id.get("edge_local", {}))
	var in_tok := maxi(0, input_tokens)
	var out_tok := maxi(0, output_tokens)

	total_requests += 1
	total_tokens_in += in_tok
	total_tokens_out += out_tok

	var delta_usd := 0.0
	var saved_usd := 0.0
	if bool(slot.get("free_tier", true)):
		saved_usd = (float(in_tok + out_tok) / 1_000_000.0) * float(slot.get("baseline_paid_per_1m", 0.60))
		estimated_saved_usd += saved_usd
		slot["saved_usd"] = float(slot.get("saved_usd", 0.0)) + saved_usd
	else:
		delta_usd = (float(in_tok) / 1_000_000.0) * float(slot.get("cost_in_per_1m", 0.0)) + (float(out_tok) / 1_000_000.0) * float(slot.get("cost_out_per_1m", 0.0))
		session_spent_usd += delta_usd
		slot["spent_usd"] = float(slot.get("spent_usd", 0.0)) + delta_usd

	slot["requests"] = int(slot.get("requests", 0)) + 1
	slot["rpd_used"] = int(slot.get("rpd_used", 0)) + 1
	slot["tokens_in"] = int(slot.get("tokens_in", 0)) + in_tok
	slot["tokens_out"] = int(slot.get("tokens_out", 0)) + out_tok

	if daily_budget_usd > 0.0:
		var ratio := session_spent_usd / daily_budget_usd
		if ratio >= 1.0 and _last_alert_level != "HARD_CAP":
			_last_alert_level = "HARD_CAP"
			budget_alert.emit("HARD_CAP", session_spent_usd, daily_budget_usd)
		elif ratio >= 0.8 and _last_alert_level.is_empty():
			_last_alert_level = "SOFT_80"
			budget_alert.emit("SOFT_80", session_spent_usd, daily_budget_usd)

	var summary := get_cost_summary()
	cost_updated.emit(summary)
	return {
		"slot_id": target_id,
		"cost_usd": delta_usd,
		"saved_usd": saved_usd,
		"summary": summary,
	}


func get_active_slot() -> Dictionary:
	_refresh_expired_cooldowns()
	var slot: Dictionary = _slot_by_id.get(_active_slot_id, _slot_by_id.get("gemini_free", {}))
	return slot.duplicate(true)


func get_slots_snapshot() -> Array[Dictionary]:
	_refresh_expired_cooldowns()
	var out: Array[Dictionary] = []
	for slot in _slots:
		out.append(slot.duplicate(true))
	return out


func get_cost_summary() -> Dictionary:
	var active := get_active_slot()
	return {
		"routing_mode": routing_mode,
		"active_slot_id": String(active.get("id", "")),
		"active_provider": String(active.get("provider", "")),
		"active_display": String(active.get("display", "")),
		"active_model": String(active.get("model", "")),
		"active_free_tier": bool(active.get("free_tier", true)),
		"daily_budget_usd": daily_budget_usd,
		"session_spent_usd": session_spent_usd,
		"estimated_saved_usd": estimated_saved_usd,
		"total_tokens_in": total_tokens_in,
		"total_tokens_out": total_tokens_out,
		"total_requests": total_requests,
		"failover_count": failover_count,
		"prefer_free_tier": prefer_free_tier,
		"hard_cap_enabled": hard_cap_enabled,
	}


func _refresh_expired_cooldowns() -> void:
	var now_ms := Time.get_ticks_msec()
	for slot in _slots:
		if String(slot.get("status", "READY")) == "RATE_LIMITED_429" and now_ms >= int(slot.get("cooldown_until_ms", 0)):
			slot["status"] = "READY"
			slot["cooldown_until_ms"] = 0
			slot["rpm_used"] = 0


func _is_slot_healthy(slot: Dictionary) -> bool:
	if slot.is_empty():
		return false
	if String(slot.get("status", "READY")) == "RATE_LIMITED_429":
		return false
	return int(slot.get("rpm_used", 0)) < int(slot.get("rpm_limit", 1))


func _find_slot_for_provider(provider_name: String, free_tier: bool) -> Dictionary:
	for slot in _slots:
		if String(slot.get("provider", "")) == provider_name and bool(slot.get("free_tier", false)) == free_tier:
			return slot
	return {}


func _pick_next_free_revolver_slot() -> Dictionary:
	var count := FREE_REVOLVER_ORDER.size()
	for offset in range(count):
		var idx := (_revolver_index + offset) % count
		var sid: String = str(FREE_REVOLVER_ORDER[idx])
		var candidate: Dictionary = _slot_by_id.get(sid, {})
		if _is_slot_healthy(candidate):
			_revolver_index = (idx + 1) % count
			return candidate
	return _slot_by_id.get("edge_local", {})
