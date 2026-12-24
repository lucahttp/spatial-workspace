class_name PicoErgonomics
extends RefCounted
## Pure ergonomics math for PICO 4 Ultra spatial UI.
##
## Every helper is static and node-free so launcher/carousel ergonomics can be
## unit tested headlessly and reused by 3D volumes and 2D overlays alike.
##
## Budgets come from the PICO OS spatial design guidance (see
## reports/pico-ux-research-2026-12/):
##   - primary content inside +/-33.5 deg H and +/-20 deg V;
##   - absolute maximum +/-42 deg H and +/-22.5 deg V;
##   - interactive targets >= 3 deg, never below 2.5 deg;
##   - avoid the 0.5-0.8 m near-field band for reading surfaces;
##   - 1.75 m is the recommended default panel distance.
##
## Unless a name says "half" or "component", angles are FULL angular sizes
## (both edges). "component" is the half-angle from the view axis, which is the
## value that must be compared against the +/- FOV budgets.

# --- FOV budgets (half-angles, degrees) --------------------------------------
const FOV_SAFE_HALF_H_DEG := 33.5
const FOV_SAFE_HALF_V_DEG := 20.0
const FOV_MAX_HALF_H_DEG := 42.0
const FOV_MAX_HALF_V_DEG := 22.5

# --- Target / distance budgets ----------------------------------------------
const MIN_TARGET_ANGLE_DEG := 3.0
const HARD_FLOOR_TARGET_ANGLE_DEG := 2.5
const NEAR_FIELD_WARN_MIN_M := 0.5
const NEAR_FIELD_WARN_MAX_M := 0.8
const RECOMMENDED_PANEL_DISTANCE_M := 1.75
const SNACK_BOTTOM_MARGIN_DP := 32.0

# Reference geometry used when callers do not pass their own (mirrors the
# launcher defaults so launcher_tile_metrics(scale) works standalone).
const REF_TILE_W_M := 0.228
const REF_TILE_H_M := 0.072
const REF_TILE_DISTANCE_M := 1.18
const REF_TILE_HIT_SCALE_Y := 1.20


# --- Angular primitives -------------------------------------------------------

## Full angular size (degrees) subtended by [param size_m] at [param dist_m].
## Returns 0 for non-finite or non-positive inputs so callers stay safe.
static func angular_size_deg(size_m: float, dist_m: float) -> float:
	if not is_finite(size_m) or not is_finite(dist_m):
		return 0.0
	if size_m <= 0.0 or dist_m <= 0.0:
		return 0.0
	return rad_to_deg(2.0 * atan(size_m / (2.0 * dist_m)))


## Half-angle (degrees) from the view axis to one edge of [param size_m] at
## [param dist_m]. Compare directly against the +/- FOV budgets.
static func angular_component_deg(size_m: float, dist_m: float) -> float:
	if not is_finite(size_m) or not is_finite(dist_m):
		return 0.0
	if size_m <= 0.0 or dist_m <= 0.0:
		return 0.0
	return rad_to_deg(atan(size_m / (2.0 * dist_m)))


# --- FOV / targets / distance -------------------------------------------------

## Classifies a content half-extent against the PICO FOV budgets.
## Inputs are half-angles in degrees (use [method angular_component_deg]).
## Returns "safe", "max" or "outside".
static func fov_status(angle_h_deg: float, angle_v_deg: float) -> String:
	var h: float = absf(angle_h_deg) if is_finite(angle_h_deg) else INF
	var v: float = absf(angle_v_deg) if is_finite(angle_v_deg) else INF
	if h <= FOV_SAFE_HALF_H_DEG and v <= FOV_SAFE_HALF_V_DEG:
		return "safe"
	if h <= FOV_MAX_HALF_H_DEG and v <= FOV_MAX_HALF_V_DEG:
		return "max"
	return "outside"


## Angular size (degrees) of an interactive target [param size_m] at
## [param dist_m]. This is the metric the >= 3 deg rule is about.
static func hit_target_angle_deg(size_m: float, dist_m: float) -> float:
	return angular_size_deg(size_m, dist_m)


## True when an interactive target keeps the >= [param min_deg] budget
## (PICO wants 3 deg; 2.5 deg is the absolute floor).
static func hit_target_ok(size_m: float, dist_m: float, min_deg: float = MIN_TARGET_ANGLE_DEG) -> bool:
	return hit_target_angle_deg(size_m, dist_m) >= maxf(min_deg, 0.0)


## Status of a working distance: "warn" inside the uncomfortable 0.5-0.8 m
## near-field band, "ok" elsewhere.
static func distance_band_status(dist_m: float) -> String:
	if not is_finite(dist_m):
		return "warn"
	if dist_m >= NEAR_FIELD_WARN_MIN_M and dist_m <= NEAR_FIELD_WARN_MAX_M:
		return "warn"
	return "ok"


## Recommended default distance for a primary panel (PICO: 1.75 m).
static func recommended_panel_distance_m() -> float:
	return RECOMMENDED_PANEL_DISTANCE_M


## World-space size needed for a target to subtend [param min_deg] at
## [param dist_m]. Useful to derive hit-area padding.
static func min_target_size_m(dist_m: float, min_deg: float = MIN_TARGET_ANGLE_DEG) -> float:
	if not is_finite(dist_m) or dist_m <= 0.0:
		return 0.0
	return 2.0 * dist_m * tan(deg_to_rad(maxf(min_deg, 0.0)) * 0.5)


## Rectangle metrics for [param size_m] at [param dist_m]: full angles, half
## angles, FOV classification, hit target and distance band.
static func panel_metrics(size_m: Vector2, dist_m: float) -> Dictionary:
	var angle_h: float = angular_size_deg(size_m.x, dist_m)
	var angle_v: float = angular_size_deg(size_m.y, dist_m)
	var half_h: float = angular_component_deg(size_m.x, dist_m)
	var half_v: float = angular_component_deg(size_m.y, dist_m)
	var smallest: float = minf(size_m.x, size_m.y)
	return {
		"size_m": size_m,
		"distance_m": dist_m,
		"angle_h_deg": angle_h,
		"angle_v_deg": angle_v,
		"half_h_deg": half_h,
		"half_v_deg": half_v,
		"fov_status": fov_status(half_h, half_v),
		"distance_band": distance_band_status(dist_m),
		"hit_ok": hit_target_ok(smallest, dist_m),
	}


# --- Launcher ----------------------------------------------------------------

## Angular metrics for a launcher tile at a given uniform volume [param scale_factor].
## The tile hit area is intentionally taller than the visual tile
## ([param hit_scale_y]) so the minimum scale keeps a >= 3 deg touch target.
static func launcher_tile_metrics(
	scale_factor: float,
	tile_w_m: float = REF_TILE_W_M,
	tile_h_m: float = REF_TILE_H_M,
	dist_m: float = REF_TILE_DISTANCE_M,
	hit_scale_y: float = REF_TILE_HIT_SCALE_Y
) -> Dictionary:
	var s: float = maxf(scale_factor, 0.01)
	var w: float = maxf(tile_w_m, 0.0) * s
	var h: float = maxf(tile_h_m, 0.0) * s
	var hit_h: float = h * maxf(hit_scale_y, 1.0)
	var angle_w: float = angular_size_deg(w, dist_m)
	var angle_h: float = angular_size_deg(h, dist_m)
	var hit_angle_h: float = angular_size_deg(hit_h, dist_m)
	return {
		"scale": s,
		"distance_m": dist_m,
		"tile_w_m": w,
		"tile_h_m": h,
		"hit_h_m": hit_h,
		"angle_w_deg": angle_w,
		"angle_h_deg": angle_h,
		"hit_angle_h_deg": hit_angle_h,
		"visual_ok": angle_h >= HARD_FLOOR_TARGET_ANGLE_DEG,
		"hit_ok": hit_target_ok(hit_h, dist_m),
		"fov_status": fov_status(angular_component_deg(w, dist_m), angular_component_deg(hit_h, dist_m)),
	}


# --- Carousel ----------------------------------------------------------------

## Metrics for a cylindrical card ring seen from a viewer located
## [param hub_distance_m] in front of the ring hub.
##
## Card [param index] sits at `(index - mid) * step` around the cylinder; the
## returned bearing is the horizontal angle from the view axis, so it can be
## compared against the +/-33.5 deg primary cone directly.
static func carousel_card_angles(
	radius_m: float,
	step_rad: float,
	card_w_m: float,
	card_h_m: float,
	hub_distance_m: float = 0.42,
	card_count: int = 5
) -> Dictionary:
	var radius: float = maxf(radius_m, 0.01)
	var step: float = maxf(step_rad, 0.0)
	var hub: float = maxf(hub_distance_m, 0.0)
	var count: int = maxi(card_count, 1)
	var mid: float = float(count - 1) * 0.5
	var cards: Array[Dictionary] = []
	var max_bearing: float = 0.0
	var max_edge_bearing: float = 0.0
	var min_distance: float = INF
	var max_half_h: float = 0.0
	var max_half_v: float = 0.0
	var all_safe: bool = true
	var near_field: bool = false
	for index in count:
		var local_angle: float = (float(index) - mid) * step
		var lateral: float = sin(local_angle) * radius
		var forward: float = hub + cos(local_angle) * radius
		var distance: float = sqrt(lateral * lateral + forward * forward)
		var bearing: float = rad_to_deg(atan2(absf(lateral), maxf(forward, 0.0001)))
		var half_h: float = angular_component_deg(card_w_m, distance)
		var half_v: float = angular_component_deg(card_h_m, distance)
		var edge_bearing: float = bearing + half_h
		var status: String = fov_status(bearing, half_v)
		cards.append({
			"index": index,
			"offset": float(index) - mid,
			"local_angle_deg": rad_to_deg(local_angle),
			"bearing_deg": bearing,
			"edge_bearing_deg": edge_bearing,
			"distance_m": distance,
			"angle_w_deg": angular_size_deg(card_w_m, distance),
			"angle_h_deg": angular_size_deg(card_h_m, distance),
			"fov_status": status,
		})
		max_bearing = maxf(max_bearing, bearing)
		max_edge_bearing = maxf(max_edge_bearing, edge_bearing)
		min_distance = minf(min_distance, distance)
		max_half_h = maxf(max_half_h, half_h)
		max_half_v = maxf(max_half_v, half_v)
		if status != "safe":
			all_safe = false
		if distance_band_status(distance) == "warn":
			near_field = true
	return {
		"radius_m": radius,
		"step_rad": step,
		"step_deg": rad_to_deg(step),
		"card_count": count,
		"hub_distance_m": hub,
		"cards": cards,
		"front_distance_m": hub + radius,
		"min_distance_m": min_distance,
		"max_bearing_deg": max_bearing,
		"max_edge_bearing_deg": max_edge_bearing,
		"max_half_h_deg": max_half_h,
		"max_half_v_deg": max_half_v,
		"all_in_safe_cone": all_safe,
		"near_field": near_field,
	}


# --- 2D chrome ---------------------------------------------------------------

## Checks that a Snack anchor sits ~32 dp above the bottom edge.
## [param anchor_y] / [param bottom_y] are 2D UI coordinates (y grows down).
static func snack_anchor_ok(
	anchor_y: float,
	bottom_y: float,
	target_dp: float = SNACK_BOTTOM_MARGIN_DP,
	tolerance_dp: float = 4.0
) -> bool:
	if not is_finite(anchor_y) or not is_finite(bottom_y):
		return false
	var margin: float = bottom_y - anchor_y
	return absf(margin - target_dp) <= maxf(tolerance_dp, 0.0)
