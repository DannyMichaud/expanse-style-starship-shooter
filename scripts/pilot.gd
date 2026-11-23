class_name Pilot
extends RefCounted
## Newtonian autopilot primitives shared by the AI and the player's
## flip-and-burn assist. Ships only have a main drive plus weak RCS, so
## large velocity changes mean "point the drive, then burn".

const G := 9.81
const INV_G := 1.0 / G


## Sets controls to reach `tpos` matching `tvel`. Returns the dv still wanted.
## Optional `desired_up` allows defensive armor/PDC hemisphere roll control
## during both coasting and main-drive burns.
static func fly_to(ship: Ship, tpos: Vector3, tvel: Vector3, max_speed: float, g_limit: float,
		arrive_r := 300.0, face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var basis := ship.global_basis
	return fly_to_cached(ship, ship.position, ship.velocity, basis, -basis.z,
		minf(g_limit * G, ship.max_accel_now()), flip_time(ship, PI), avoidance(ship),
		tpos, tvel, max_speed, arrive_r, face, desired_up)


## Fast-path fly_to for ShipAI using pre-fetched transform, accel, flip_t, and avoidance.
static func fly_to_cached(ship: Ship, pos: Vector3, vel: Vector3, basis: Basis, fwd: Vector3,
		amax: float, flip_t: float, avoid: Vector3, tpos: Vector3, tvel: Vector3,
		max_speed: float, arrive_r := 300.0, face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var r := tpos - pos
	var d := r.length()
	var vrel := vel - tvel
	var speed := vrel.length()
	var stop_d := maxf(d - arrive_r, 0.0) - speed * flip_t * 0.55
	var want := 0.0
	if amax > 0.1 and stop_d > 0.0:
		want = minf(max_speed, sqrt(2.0 * amax * 0.62 * stop_d))
	var v_des := r * (want / maxf(d, 1.0)) if d > arrive_r * 0.5 else Vector3.ZERO
	var dv := v_des - vrel + avoid
	var rcs_a := maxf(ship.rcs_accel, 0.01)
	ship.ctl_up = desired_up if desired_up.length_squared() > 1e-4 else basis.y
	var thr := rcs_a * 2.5
	var dvl2 := dv.length_squared()
	if amax > 0.1 and dvl2 > thr * thr:
		var dvl := sqrt(dvl2)
		var dir := dv / dvl
		var align := fwd.dot(dir)
		ship.ctl_steer = true
		ship.ctl_face = dir
		if align > 0.985:
			ship.ctl_burn_g = minf(amax, dvl * 1.2) * INV_G
		elif align > 0.93:
			ship.ctl_burn_g = minf(amax, dvl * 1.2) * (0.3 * INV_G)
		else:
			ship.ctl_burn_g = 0.0
		var perp := dv - fwd * dv.dot(fwd)
		ship.ctl_rcs = (basis.transposed() * (perp / rcs_a)).limit_length(1.0)
	else:
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.transposed() * (dv / (rcs_a * 0.6))).limit_length(1.0)
		ship.ctl_steer = true
		ship.ctl_face = face if face != Vector3.ZERO else fwd
	return dv


## Low-signature ballistic EMCON drift: aligns onto an intercept trajectory
## using gentle RCS corrections and only fires a brief low-g Epstein correction
## if grossly off-course or opening away from the goal.
static func drift_to(ship: Ship, tpos: Vector3, tvel: Vector3, max_speed: float, g_limit: float,
		face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var basis := ship.global_basis
	return drift_to_cached(ship, ship.position, ship.velocity, basis, -basis.z,
		minf(g_limit * G, ship.max_accel_now()), avoidance(ship), tpos, tvel, max_speed, face, desired_up)


static func drift_to_cached(ship: Ship, pos: Vector3, vel: Vector3, basis: Basis, fwd: Vector3,
		amax: float, avoid: Vector3, tpos: Vector3, tvel: Vector3, max_speed: float,
		face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var r := tpos - pos
	var d := r.length()
	var dir := r / maxf(d, 1.0)
	var vrel := vel - tvel
	var closing := vrel.dot(dir)
	var want_spd := clampf(d * 0.04, 180.0, max_speed)
	var dv := dir * want_spd - vrel + avoid
	var rcs_a := maxf(ship.rcs_accel, 0.01)
	ship.ctl_up = desired_up if desired_up.length_squared() > 1e-4 else basis.y
	# Only light the main drive if we are opening or badly off-vector (> 220 m/s error).
	var dvl_thr := maxf(220.0, rcs_a * 20.0)
	var dvl2 := dv.length_squared()
	var need_drive := closing < 120.0 or dvl2 > dvl_thr * dvl_thr
	if need_drive and amax > 0.1 and dvl2 > 1e-8:
		var dvl := sqrt(dvl2)
		var burn_dir := dv / dvl
		var align := fwd.dot(burn_dir)
		ship.ctl_steer = true
		ship.ctl_face = burn_dir
		if align > 0.98:
			ship.ctl_burn_g = minf(amax, dvl * 0.6) * INV_G
		elif align > 0.92:
			ship.ctl_burn_g = minf(amax, dvl * 0.6) * (0.25 * INV_G)
		else:
			ship.ctl_burn_g = 0.0
		var perp := dv - fwd * dv.dot(fwd)
		ship.ctl_rcs = (basis.transposed() * (perp / rcs_a)).limit_length(0.6)
	else:
		# Silent ballistic coast: zero main drive, gentle RCS trim.
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.transposed() * (dv / (rcs_a * 1.4))).limit_length(0.55)
		ship.ctl_steer = true
		ship.ctl_face = face if face != Vector3.ZERO else dir
	return dv


## High-g Expanse slashing pass: accelerates through a high-speed lateral pass
## offset from `target_pos`, snapping the bow onto `gun_face` during the pass
## window, then executing a crisp flip-and-burn reversal once past the target.
static func slash_to(ship: Ship, _target_pos: Vector3, target_vel: Vector3, pass_point: Vector3,
		pass_speed: float, g_limit: float, gun_face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var basis := ship.global_basis
	return slash_to_cached(ship, ship.position, ship.velocity, basis, -basis.z,
		minf(g_limit * G, ship.max_accel_now()), avoidance(ship), target_vel, pass_point,
		pass_speed, gun_face, desired_up)


static func slash_to_cached(ship: Ship, pos: Vector3, vel: Vector3, basis: Basis, fwd: Vector3,
		amax: float, avoid: Vector3, target_vel: Vector3, pass_point: Vector3,
		pass_speed: float, gun_face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var r_pass := pass_point - pos
	var d_pass := r_pass.length()
	var vrel := vel - target_vel
	# Target a crisp pass velocity toward pass_point without early braking.
	var v_des := r_pass * (pass_speed / maxf(d_pass, 1.0))
	var dv := v_des - vrel + avoid
	# If the keel gun is almost lined up and our velocity vector is already close
	# enough to the slash line, coast briefly on RCS to take the shot cleanly.
	var coast_thr := pass_speed * 0.45
	if gun_face != Vector3.ZERO and fwd.dot(gun_face) > 0.91308894 and dv.length_squared() < coast_thr * coast_thr:
		burn_toward_cached(ship, dv.limit_length(ship.rcs_accel * 2.2), 0.0, basis, fwd, gun_face, desired_up)
		ship.ctl_face = gun_face
		ship.ctl_steer = true
		return dv
	burn_toward_cached(ship, dv, amax, basis, fwd, gun_face, desired_up)
	return dv


## Time to rotate by `angle` from rest (bang-bang with angular rate cap).
static func flip_time(ship: Ship, angle: float) -> float:
	var alpha := maxf(ship.turn_alpha(), 0.002)
	var w := ship.max_ang_vel
	if angle * alpha < w * w:
		return 2.0 * sqrt(angle / alpha)
	return angle / w + w / alpha


## Achieve a velocity change `dv`: large ones with the main drive, small
## ones with RCS while facing `face` (if given), rolling toward `desired_up`.
static func burn_toward(ship: Ship, dv: Vector3, amax: float, face := Vector3.ZERO,
		desired_up := Vector3.ZERO) -> void:
	var basis := ship.global_basis
	burn_toward_cached(ship, dv, amax, basis, -basis.z, face, desired_up)


static func burn_toward_cached(ship: Ship, dv: Vector3, amax: float, basis: Basis, fwd: Vector3,
		face := Vector3.ZERO, desired_up := Vector3.ZERO) -> void:
	var rcs_a := maxf(ship.rcs_accel, 0.01)
	ship.ctl_up = desired_up if desired_up.length_squared() > 1e-4 else basis.y
	var thr := rcs_a * 2.5
	var dvl2 := dv.length_squared()
	if amax > 0.1 and dvl2 > thr * thr:
		var dvl := sqrt(dvl2)
		var dir := dv / dvl
		var align := fwd.dot(dir)
		ship.ctl_steer = true
		ship.ctl_face = dir
		if align > 0.985:
			ship.ctl_burn_g = minf(amax, dvl * 1.2) * INV_G
		elif align > 0.93:
			ship.ctl_burn_g = minf(amax, dvl * 1.2) * (0.3 * INV_G)
		else:
			ship.ctl_burn_g = 0.0
		var perp := dv - fwd * dv.dot(fwd)
		ship.ctl_rcs = (basis.transposed() * (perp / rcs_a)).limit_length(1.0)
	else:
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.transposed() * (dv / (rcs_a * 0.6))).limit_length(1.0)
		ship.ctl_steer = true
		ship.ctl_face = face if face != Vector3.ZERO else fwd


## Velocity nudge away from nearby ships to avoid collisions.
static func avoidance(ship: Ship) -> Vector3:
	return ship.battle.index.avoidance_push(ship)
