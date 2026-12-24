class_name SpatialManipulationMath
extends RefCounted
## Pure, stateless manipulation math shared by spatial panels and volumes.
##
## Every function is deterministic and free of scene-tree dependencies so the
## ergonomics of spatial dragging can be unit tested headlessly.

## Radius of the thumb-sized precision zone where PRISM / Scaled HOMER keeps a
## 1:1 mapping between hand radial motion and reel depth.
const REEL_LINEAR_ZONE_M := 0.04


## Projects [param target_point] onto a spherical shell of [param shell_radius]
## around [param head_pos], clamping the radius outside the forbidden near/mid
## gap. Returns the projected position, the yaw facing the head and the radius.
static func compute_spherical_orbit_pose(
	head_pos: Vector3,
	target_point: Vector3,
	shell_radius: float,
	min_radius: float = 0.85,
	max_radius: float = 3.2
) -> Dictionary:
	var safe_min: float = maxf(min_radius, 0.0)
	var safe_max: float = maxf(max_radius, safe_min)
	var radius: float = maxf(safe_min, clampf(shell_radius, safe_min, safe_max))
	var direction: Vector3 = target_point - head_pos
	if direction.length_squared() < 0.000001:
		direction = Vector3(0.0, 0.0, -1.0)
	else:
		direction = direction.normalized()
	var position: Vector3 = head_pos + direction * radius
	var to_head: Vector3 = head_pos - position
	var yaw: float = 0.0
	if to_head.x * to_head.x + to_head.z * to_head.z > 0.000001:
		yaw = atan2(to_head.x, to_head.z)
	return {"position": position, "yaw": yaw, "radius": radius}


## Scales UI proportionally around [param distance_m] / [param ref_distance_m],
## clamped so angular readability stays consistent across distances.
static func compute_dynamic_angular_scale(
	distance_m: float,
	ref_distance_m: float = 1.25,
	min_scale: float = 0.68,
	max_scale: float = 2.15
) -> float:
	var safe_ref: float = maxf(ref_distance_m, 0.001)
	var safe_min: float = maxf(min_scale, 0.01)
	var safe_max: float = maxf(max_scale, safe_min)
	return clampf(distance_m / safe_ref, safe_min, safe_max)


## PRISM / Scaled HOMER depth reel: 1:1 precision inside [constant REEL_LINEAR_ZONE_M]
## and smooth quadratic acceleration beyond it, clamped to the depth range.
static func compute_nonlinear_reel_depth(
	start_depth: float,
	hand_radial_delta: float,
	min_depth: float = 0.55,
	max_depth: float = 3.6,
	gain: float = 1.8
) -> float:
	var safe_min: float = maxf(min_depth, 0.05)
	var safe_max: float = maxf(max_depth, safe_min)
	var magnitude: float = absf(hand_radial_delta)
	var offset: float = 0.0
	if magnitude <= REEL_LINEAR_ZONE_M:
		offset = hand_radial_delta
	else:
		var sign_dir: float = signf(hand_radial_delta)
		var excess: float = magnitude - REEL_LINEAR_ZONE_M
		var safe_gain: float = maxf(gain, 0.0)
		offset = sign_dir * (REEL_LINEAR_ZONE_M + excess + safe_gain * excess * excess)
	return clampf(start_depth + offset, safe_min, safe_max)


## Ergonomic direct-manipulation pose: pulls the object in front of the palm
## (about 0.42 m reach) and yaws it to face the head.
static func compute_force_pull_target(
	head_pos: Vector3,
	hand_pos: Vector3,
	hand_fwd: Vector3,
	obj_radius: float = 0.18
) -> Dictionary:
	var fwd: Vector3 = hand_fwd
	if fwd.length_squared() < 0.000001:
		fwd = hand_pos - head_pos
		fwd.y = 0.0
		if fwd.length_squared() < 0.000001:
			fwd = Vector3(0.0, 0.0, -1.0)
	fwd = fwd.normalized()
	var safe_radius: float = clampf(obj_radius, 0.0, 0.6)
	var reach: float = clampf(0.42 + maxf(safe_radius - 0.18, 0.0) * 0.35, 0.36, 0.70)
	var position: Vector3 = hand_pos + fwd * reach
	var to_head: Vector3 = head_pos - position
	var yaw: float = 0.0
	if to_head.x * to_head.x + to_head.z * to_head.z > 0.000001:
		yaw = atan2(to_head.x, to_head.z)
	return {"position": position, "yaw": yaw}


## Anchor-preserving bimanual transform: span scaling, shortest-arc swing yaw
## delta and midpoint translation around the two grip points.
static func compute_anchor_bimanual(
	a0: Vector3,
	b0: Vector3,
	a1: Vector3,
	b1: Vector3,
	start_pos: Vector3,
	start_yaw: float,
	start_scale: Vector3,
	min_scale: float = 0.45,
	max_scale: float = 2.6
) -> Dictionary:
	var safe_min: float = maxf(min_scale, 0.01)
	var safe_max: float = maxf(max_scale, safe_min)
	var span0: float = a0.distance_to(b0)
	var span1: float = a1.distance_to(b1)
	var raw_ratio: float = span1 / maxf(span0, 0.0001)
	var span_ratio: float = clampf(raw_ratio, safe_min, safe_max)
	var scale_out := Vector3(
		clampf(start_scale.x * span_ratio, safe_min, safe_max),
		clampf(start_scale.y * span_ratio, safe_min, safe_max),
		clampf(start_scale.z * span_ratio, safe_min, safe_max)
	)
	var yaw0: float = atan2(b0.x - a0.x, b0.z - a0.z)
	var yaw1: float = atan2(b1.x - a1.x, b1.z - a1.z)
	var angle_delta: float = wrapf(yaw1 - yaw0, -PI, PI)
	var yaw_out: float = wrapf(start_yaw + angle_delta, -PI, PI)
	var mid_delta: Vector3 = ((a1 + b1) - (a0 + b0)) * 0.5
	var position: Vector3 = start_pos + mid_delta
	return {
		"position": position,
		"yaw": yaw_out,
		"scale": scale_out,
		"span_ratio": span_ratio,
		"angle_delta": angle_delta,
	}


## Virtual trackball / arcball delta around [param center], with cardinal axis
## snapping. Returns Vector2(yaw_delta, pitch_delta) in radians.
static func compute_arcball_yaw_pitch(
	center: Vector3,
	radius: float,
	prev_pt: Vector3,
	cur_pt: Vector3,
	axis_snap_deg: float = 15.0
) -> Vector2:
	var safe_radius: float = maxf(radius, 0.001)
	var v0: Vector3 = prev_pt - center
	var v1: Vector3 = cur_pt - center
	if v0.length_squared() < 0.000001 or v1.length_squared() < 0.000001:
		return Vector2.ZERO
	var p0: Vector3 = v0
	var p1: Vector3 = v1
	if p0.length() > safe_radius:
		p0 = p0.normalized() * safe_radius
	if p1.length() > safe_radius:
		p1 = p1.normalized() * safe_radius
	var yaw_delta: float = wrapf(atan2(p1.x, p1.z) - atan2(p0.x, p0.z), -PI, PI)
	var el0: float = asin(clampf(p0.y / safe_radius, -1.0, 1.0))
	var el1: float = asin(clampf(p1.y / safe_radius, -1.0, 1.0))
	var pitch_delta: float = el1 - el0
	if absf(yaw_delta) < 0.000001 and absf(pitch_delta) < 0.000001:
		return Vector2.ZERO
	var snap_deg: float = maxf(axis_snap_deg, 0.0)
	if snap_deg > 0.0:
		var motion_angle: float = atan2(pitch_delta, yaw_delta)
		var quarter: float = PI * 0.5
		var nearest: float = round(motion_angle / quarter) * quarter
		var deviation: float = absf(wrapf(motion_angle - nearest, -PI, PI))
		if deviation <= deg_to_rad(snap_deg):
			var cardinal: int = int(round(nearest / quarter)) & 3
			if cardinal == 0 or cardinal == 2:
				pitch_delta = 0.0
			else:
				yaw_delta = 0.0
	return Vector2(yaw_delta, pitch_delta)


## One step of a critically damped spring-damper (c = 2 * omega, k = omega^2)
## with clamped acceleration and a physical tether limit.
static func step_pd_spring_velocity(
	current_pos: Vector3,
	current_vel: Vector3,
	target_pos: Vector3,
	dt: float,
	omega: float = 22.0,
	max_accel: float = 45.0,
	tether_max_m: float = 0.65
) -> Dictionary:
	var safe_dt: float = clampf(dt, 0.0, 0.1)
	var safe_omega: float = maxf(omega, 0.0)
	var k: float = safe_omega * safe_omega
	var c: float = 2.0 * safe_omega
	var displacement: Vector3 = target_pos - current_pos
	var accel: Vector3 = displacement * k - current_vel * c
	var safe_max_accel: float = maxf(max_accel, 0.0)
	if safe_max_accel <= 0.0:
		accel = Vector3.ZERO
	elif accel.length() > safe_max_accel:
		accel = accel.normalized() * safe_max_accel
	var next_vel: Vector3 = current_vel + accel * safe_dt
	var next_pos: Vector3 = current_pos + next_vel * safe_dt
	var detached: bool = current_pos.distance_to(target_pos) > tether_max_m \
		or next_pos.distance_to(target_pos) > tether_max_m
	return {"velocity": next_vel, "next_pos": next_pos, "detached": detached}


## Removes the normal component of a displacement-derived velocity so only the
## tangential sliding motion of a poking finger drives object spin.
static func compute_tangential_velocity(delta_pos: Vector3, dt: float, normal: Vector3) -> Vector3:
	var safe_dt: float = clampf(dt, 0.001, 0.1)
	if not delta_pos.is_finite():
		return Vector3.ZERO
	var v: Vector3 = delta_pos / safe_dt
	if normal.is_finite() and normal.length_squared() > 1e-8:
		var n: Vector3 = normal.normalized()
		v -= n * v.dot(n)
	return v


## Scale-linked gain: larger objects get slightly higher angular gain so a
## finger swipe feels similar across small dioramas and big volumes.
static func scale_linked_gain(uniform_scale: float, reference_scale: float = 1.0, min_gain: float = 0.5, max_gain: float = 2.0) -> float:
	var s: float = maxf(absf(uniform_scale), 0.01)
	var ref_s: float = maxf(absf(reference_scale), 0.01)
	return clampf(sqrt(s / ref_s), minf(min_gain, max_gain), maxf(min_gain, max_gain))


## Angular velocity impulse from a tangential finger push ("momentum poke"):
## omega = gain * (r x v_t) / max(|r|^2, r_min^2), clamped to max_speed.
static func compute_poke_angular_velocity(
	contact_offset: Vector3,
	tangential_velocity: Vector3,
	object_radius: float,
	reference_radius: float = 0.18,
	max_speed: float = 6.0
) -> Vector3:
	if not contact_offset.is_finite() or not tangential_velocity.is_finite():
		return Vector3.ZERO
	if tangential_velocity.length_squared() < 1e-8:
		return Vector3.ZERO
	var gain: float = scale_linked_gain(object_radius, reference_radius)
	var denom: float = maxf(contact_offset.length_squared(), 0.0009)
	var omega: Vector3 = contact_offset.cross(tangential_velocity) * (gain / denom)
	var speed: float = omega.length()
	var cap: float = maxf(max_speed, 0.0)
	if speed > cap and speed > 1e-8:
		omega = omega * (cap / speed)
	return omega


## Exponential damping step with a stop threshold to settle inertia cleanly.
static func step_angular_momentum(omega: Vector3, dt: float, damping: float = 2.0, min_speed: float = 0.05) -> Vector3:
	if not omega.is_finite():
		return Vector3.ZERO
	var safe_dt: float = clampf(dt, 0.0, 0.1)
	var factor: float = exp(-maxf(damping, 0.0) * safe_dt)
	var next_omega: Vector3 = omega * factor
	if next_omega.length() < maxf(min_speed, 0.0):
		return Vector3.ZERO
	return next_omega


## Smoothly accumulates the target angular velocity while the finger is in
## contact with the object (PICO momentum poke: inject on release, not while
## dragging). tau_sec ~70 ms keeps direction changes responsive but stable.
static func accumulate_poke_angular_velocity(current_accum: Vector3, target_omega: Vector3, dt: float, tau_sec: float = 0.07) -> Vector3:
	if not current_accum.is_finite() or not target_omega.is_finite():
		return Vector3.ZERO
	var safe_dt: float = clampf(dt, 0.0, 0.1)
	var alpha: float = 1.0 - exp(-safe_dt / maxf(tau_sec, 0.001))
	return current_accum.lerp(target_omega, clampf(alpha, 0.0, 1.0))


## Converts the accumulated poke spin into the released angular velocity:
## clamped to max_speed and settled to zero below min_speed.
static func finalize_poke_release(accum_omega: Vector3, max_speed: float = 6.0, min_speed: float = 0.05) -> Vector3:
	if not accum_omega.is_finite():
		return Vector3.ZERO
	var speed: float = accum_omega.length()
	if speed < maxf(min_speed, 0.0):
		return Vector3.ZERO
	var out: Vector3 = accum_omega
	var cap: float = maxf(max_speed, 0.0)
	if speed > cap and speed > 1e-8:
		out = out * (cap / speed)
	return out


## True when a fresh finger touch should act as a brake on an already spinning
## object instead of starting a new flick.
static func poke_contact_should_brake(existing_speed: float, tangent_speed: float, spin_threshold: float = 0.15, slow_touch_max: float = 0.16) -> bool:
	if not is_finite(existing_speed) or not is_finite(tangent_speed):
		return false
	return existing_speed > spin_threshold and tangent_speed < slow_touch_max
