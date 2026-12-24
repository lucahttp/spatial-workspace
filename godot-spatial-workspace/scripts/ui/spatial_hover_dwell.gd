class_name SpatialHoverDwell
extends RefCounted
## Shared 4-state progressive-disclosure hover dwell coordinator.
##
## States (matching the Penpot "Regla · Hover dwell (+8s)" spec):
##   0 · REST            : simplified resting surface (no secondary data/ornaments/tethers)
##   1 · BRIEF_HOVER     : >= 0.25 s hover -> contextual chrome / ornament opacity reveal only
##   2 · PROLONGED_DWELL : >= detail_delay_sec (default 8.0 s, 5..10 s) -> non-modal detail overlay
##   3 · FOCUSED         : explicit click / keyboard focus / "…" overflow pin (survives leave)
##
## Enforces a single active prolonged dwell across the whole workspace via WeakRef.

signal state_changed(new_state: int, prev_state: int)
signal brief_hover_changed(active: bool)
signal detail_expanded_changed(expanded: bool, reason: String)

enum DwellState {
	REST = 0,
	BRIEF_HOVER = 1,
	PROLONGED_DWELL = 2,
	FOCUSED = 3,
}

const DEFAULT_BRIEF_HOVER_SEC := 0.25
const DEFAULT_DETAIL_DWELL_SEC := 8.0
const MIN_DETAIL_DWELL_SEC := 5.0
const MAX_DETAIL_DWELL_SEC := 10.0
const CANCEL_MOVE_PX := 120.0

static var _active_owner_ref: WeakRef = null

var _state: int = DwellState.REST
var _brief_delay_sec: float = DEFAULT_BRIEF_HOVER_SEC
var _detail_delay_sec: float = DEFAULT_DETAIL_DWELL_SEC
var _exempt: bool = false
var _hovering: bool = false
var _brief_elapsed: float = 0.0
var _detail_elapsed: float = 0.0
var _anchor_px: Vector2 = Vector2(-1.0, -1.0)


# --- Workspace-wide single active dwell coordinator -------------------------

static func claim_active_dwell(owner: SpatialHoverDwell) -> void:
	if owner == null:
		return
	var current: SpatialHoverDwell = get_active_dwell_owner()
	if current != null and current != owner:
		current.collapse_from_preemption()
	_active_owner_ref = weakref(owner)


static func release_active_dwell(owner: SpatialHoverDwell) -> void:
	if _active_owner_ref == null:
		return
	var current: Variant = _active_owner_ref.get_ref()
	if current == null or current == owner:
		_active_owner_ref = null


static func get_active_dwell_owner() -> SpatialHoverDwell:
	if _active_owner_ref == null:
		return null
	var obj: Variant = _active_owner_ref.get_ref()
	if obj is SpatialHoverDwell:
		return obj as SpatialHoverDwell
	_active_owner_ref = null
	return null


static func clear_active_dwell_for_tests() -> void:
	var current: SpatialHoverDwell = get_active_dwell_owner()
	if current != null:
		current.collapse_from_preemption()
	_active_owner_ref = null


# --- Configuration ----------------------------------------------------------

func set_detail_delay_sec(sec: float) -> void:
	_detail_delay_sec = clampf(sec, MIN_DETAIL_DWELL_SEC, MAX_DETAIL_DWELL_SEC)


func get_detail_delay_sec() -> float:
	return _detail_delay_sec


func set_brief_delay_sec(sec: float) -> void:
	_brief_delay_sec = clampf(sec, 0.0, 2.0)


func get_brief_delay_sec() -> float:
	return _brief_delay_sec


func set_exempt(exempt: bool) -> void:
	if _exempt == exempt:
		return
	_exempt = exempt
	if _exempt and is_detail_expanded():
		release_active_dwell(self)
		var prev := _state
		_state = DwellState.REST
		_brief_elapsed = 0.0
		_detail_elapsed = 0.0
		detail_expanded_changed.emit(false, "exempt")
		if prev >= DwellState.BRIEF_HOVER:
			brief_hover_changed.emit(false)
		state_changed.emit(_state, prev)


func is_exempt() -> bool:
	return _exempt


# --- State machine ----------------------------------------------------------

func set_hovering(hovering: bool, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if hovering == _hovering:
		if hovering and pointer_px.x >= 0.0 and _anchor_px.x < 0.0:
			_anchor_px = pointer_px
		return
	_hovering = hovering
	if _hovering:
		_anchor_px = pointer_px
		if _state != DwellState.FOCUSED:
			_brief_elapsed = 0.0
			_detail_elapsed = 0.0
		return
	# Pointer left surface.
	_anchor_px = Vector2(-1.0, -1.0)
	_brief_elapsed = 0.0
	_detail_elapsed = 0.0
	if _state == DwellState.FOCUSED:
		return
	var prev: int = _state
	if prev == DwellState.PROLONGED_DWELL:
		release_active_dwell(self)
		_state = DwellState.REST
		detail_expanded_changed.emit(false, "leave")
		brief_hover_changed.emit(false)
		state_changed.emit(_state, prev)
	elif prev == DwellState.BRIEF_HOVER:
		_state = DwellState.REST
		brief_hover_changed.emit(false)
		state_changed.emit(_state, prev)


func step(delta: float, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> int:
	if delta <= 0.0 or _exempt or not _hovering or _state == DwellState.FOCUSED:
		return _state
	if pointer_px.x >= 0.0:
		if _anchor_px.x < 0.0:
			_anchor_px = pointer_px
		elif pointer_px.distance_to(_anchor_px) > CANCEL_MOVE_PX:
			_anchor_px = pointer_px
			_detail_elapsed = 0.0
			if _state == DwellState.PROLONGED_DWELL:
				var prev_move: int = _state
				release_active_dwell(self)
				_state = DwellState.BRIEF_HOVER
				detail_expanded_changed.emit(false, "move_cancel")
				state_changed.emit(_state, prev_move)
	_brief_elapsed += delta
	_detail_elapsed += delta
	if _state == DwellState.REST and _brief_elapsed >= _brief_delay_sec:
		var prev_brief: int = _state
		_state = DwellState.BRIEF_HOVER
		brief_hover_changed.emit(true)
		state_changed.emit(_state, prev_brief)
	if _state == DwellState.BRIEF_HOVER and _detail_elapsed >= _detail_delay_sec:
		var prev_dwell: int = _state
		claim_active_dwell(self)
		_state = DwellState.PROLONGED_DWELL
		detail_expanded_changed.emit(true, "dwell")
		state_changed.emit(_state, prev_dwell)
	return _state


func set_focused_detail(focused: bool, reason: String = "focus") -> void:
	if focused:
		if _exempt:
			return
		var prev: int = _state
		var was_brief: bool = is_brief_hover_active()
		var was_expanded: bool = is_detail_expanded()
		claim_active_dwell(self)
		_state = DwellState.FOCUSED
		if not was_brief:
			brief_hover_changed.emit(true)
		if not was_expanded:
			detail_expanded_changed.emit(true, reason)
		if prev != _state:
			state_changed.emit(_state, prev)
		return
	# Collapsing explicit focus/detail.
	var prev_off: int = _state
	var was_brief_off: bool = is_brief_hover_active()
	var was_expanded_off: bool = is_detail_expanded()
	release_active_dwell(self)
	_detail_elapsed = 0.0
	if _hovering and _brief_elapsed >= _brief_delay_sec:
		_state = DwellState.BRIEF_HOVER
	else:
		_state = DwellState.REST
	if was_expanded_off:
		detail_expanded_changed.emit(false, reason)
	if was_brief_off and not is_brief_hover_active():
		brief_hover_changed.emit(false)
	if prev_off != _state:
		state_changed.emit(_state, prev_off)


func toggle_focused_detail(reason: String = "overflow") -> bool:
	var next: bool = not is_detail_expanded()
	set_focused_detail(next, reason)
	return is_detail_expanded()


func collapse_from_preemption() -> void:
	if not is_detail_expanded():
		return
	var prev: int = _state
	var was_brief: bool = is_brief_hover_active()
	_detail_elapsed = 0.0
	if _hovering and _brief_elapsed >= _brief_delay_sec:
		_state = DwellState.BRIEF_HOVER
	else:
		_state = DwellState.REST
	detail_expanded_changed.emit(false, "preempted")
	if was_brief and not is_brief_hover_active():
		brief_hover_changed.emit(false)
	if prev != _state:
		state_changed.emit(_state, prev)


# --- Accessors --------------------------------------------------------------

func get_state() -> int:
	return _state


func get_state_name() -> String:
	match _state:
		DwellState.BRIEF_HOVER:
			return "brief_hover"
		DwellState.PROLONGED_DWELL:
			return "prolonged_dwell"
		DwellState.FOCUSED:
			return "focused"
		_:
			return "rest"


func is_hovering() -> bool:
	return _hovering


func is_brief_hover_active() -> bool:
	return _state == DwellState.BRIEF_HOVER or _state == DwellState.PROLONGED_DWELL or _state == DwellState.FOCUSED


func is_detail_expanded() -> bool:
	return _state == DwellState.PROLONGED_DWELL or _state == DwellState.FOCUSED


func get_dwell_progress() -> float:
	if _detail_delay_sec <= 0.0:
		return 1.0 if is_detail_expanded() else 0.0
	return clampf(_detail_elapsed / _detail_delay_sec, 0.0, 1.0)
