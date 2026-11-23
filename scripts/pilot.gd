class_name Pilot
extends RefCounted
## Newtonian autopilot primitives shared by the AI and the player's
## flip-and-burn assist. Ships only have a main drive plus weak RCS, so
## large velocity changes mean "point the drive, then burn".

const G := 9.81


## Sets controls to reach `tpos` matching `tvel`. Returns the dv still wanted.
## Optional `desired_up` allows defensive armor/PDC hemisphere roll control
## during both coasting and main-drive burns.
static func fly_to(ship: Ship, tpos: Vector3, tvel: Vector3, max_speed: float, g_limit: float,
		arrive_r := 300.0, face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var r := tpos - ship.position
	var d := r.length()
	var vrel := ship.velocity - tvel
	var amax := minf(g_limit * G, ship.max_accel_now())
	var flip_t := flip_time(ship, PI)
	var speed := vrel.length()
	var stop_d := maxf(d - arrive_r, 0.0) - speed * flip_t * 0.55
	var want := 0.0
	if amax > 0.1:
		want = minf(max_speed, sqrt(2.0 * amax * 0.62 * maxf(stop_d, 0.0)))
	var v_des := r / maxf(d, 1.0) * want if d > arrive_r * 0.5 else Vector3.ZERO
	var dv := v_des - vrel + avoidance(ship)
	burn_toward(ship, dv, amax, face, desired_up)
	return dv


## Low-signature ballistic EMCON drift: aligns onto an intercept trajectory
## using gentle RCS corrections and only fires a brief low-g Epstein correction
## if grossly off-course or opening away from the goal.
static func drift_to(ship: Ship, tpos: Vector3, tvel: Vector3, max_speed: float, g_limit: float,
		face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var r := tpos - ship.position
	var d := r.length()
	var dir := r / maxf(d, 1.0)
	var vrel := ship.velocity - tvel
	var closing := vrel.dot(dir)
	var want_spd := clampf(d * 0.04, 180.0, max_speed)
	var v_des := dir * want_spd
	var dv := v_des - vrel + avoidance(ship)
	var rcs_a := maxf(ship.rcs_accel, 0.01)
	var basis := ship.global_basis
	var fwd := -basis.z
	ship.ctl_up = desired_up if desired_up.length_squared() > 1e-4 else basis.y
	# Only light the main drive if we are opening or badly off-vector (> 220 m/s error).
	var need_drive := closing < 120.0 or dv.length() > maxf(220.0, rcs_a * 20.0)
	var amax := minf(g_limit * G, ship.max_accel_now())
	if need_drive and amax > 0.1:
		var burn_dir := dv.normalized()
		var align := fwd.dot(burn_dir)
		ship.ctl_steer = true
		ship.ctl_face = burn_dir
		if align > 0.98:
			ship.ctl_burn_g = minf(amax, dv.length() * 0.6) / G
		elif align > 0.92:
			ship.ctl_burn_g = minf(amax, dv.length() * 0.6) / G * 0.25
		else:
			ship.ctl_burn_g = 0.0
		var perp := dv - fwd * dv.dot(fwd)
		ship.ctl_rcs = (basis.inverse() * perp / rcs_a).limit_length(0.6)
	else:
		# Silent ballistic coast: zero main drive, gentle RCS trim.
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.inverse() * dv / (rcs_a * 1.4)).limit_length(0.55)
		ship.ctl_steer = true
		ship.ctl_face = face if face != Vector3.ZERO else dir
	return dv


## High-g Expanse slashing pass: accelerates through a high-speed lateral pass
## offset from `target_pos`, snapping the bow onto `gun_face` during the pass
## window, then executing a crisp flip-and-burn reversal once past the target.
static func slash_to(ship: Ship, target_pos: Vector3, target_vel: Vector3, pass_point: Vector3,
		pass_speed: float, g_limit: float, gun_face := Vector3.ZERO, desired_up := Vector3.ZERO) -> Vector3:
	var r_pass := pass_point - ship.position
	var d_pass := r_pass.length()
	var vrel := ship.velocity - target_vel
	var amax := minf(g_limit * G, ship.max_accel_now())
	# Target a crisp pass velocity toward pass_point without early braking.
	var v_des := (r_pass / maxf(d_pass, 1.0)) * pass_speed
	var dv := v_des - vrel + avoidance(ship)
	# If the keel gun is almost lined up and our velocity vector is already close
	# enough to the slash line, coast briefly on RCS to take the shot cleanly.
	if gun_face != Vector3.ZERO and ship.forward().angle_to(gun_face) < 0.42 and dv.length() < pass_speed * 0.45:
		burn_toward(ship, dv.limit_length(ship.rcs_accel * 2.2), 0.0, gun_face, desired_up)
		ship.ctl_face = gun_face
		ship.ctl_steer = true
		return dv
	burn_toward(ship, dv, amax, gun_face, desired_up)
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
	var dvl := dv.length()
	var rcs_a := maxf(ship.rcs_accel, 0.01)
	var basis := ship.global_basis
	var fwd := -basis.z
	ship.ctl_up = desired_up if desired_up.length_squared() > 1e-4 else basis.y
	if dvl > rcs_a * 2.5 and amax > 0.1:
		var dir := dv / dvl
		var align := fwd.dot(dir)
		ship.ctl_steer = true
		ship.ctl_face = dir
		if align > 0.985:
			ship.ctl_burn_g = minf(amax, dvl * 1.2) / G
		elif align > 0.93:
			ship.ctl_burn_g = minf(amax, dvl * 1.2) / G * 0.3
		else:
			ship.ctl_burn_g = 0.0
		var perp := dv - fwd * dv.dot(fwd)
		ship.ctl_rcs = (basis.inverse() * perp / rcs_a).limit_length(1.0)
	else:
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.inverse() * dv / (rcs_a * 0.6)).limit_length(1.0)
		ship.ctl_steer = true
		ship.ctl_face = face if face != Vector3.ZERO else fwd


## Velocity nudge away from nearby ships to avoid collisions.
static func avoidance(ship: Ship) -> Vector3:
	var push := Vector3.ZERO
	var index: ShipIndex = ship.battle.index
	for s in index.near(ship.position, ship.radius + index.max_radius + 450.0):
		var o: Ship = s
		if o == ship:
			continue
		var rel := ship.position - o.position
		var d := rel.length()
		var min_d := ship.radius + o.radius + 420.0
		if d < min_d and d > 0.1:
			var n := rel / d
			var closing := -(ship.velocity - o.velocity).dot(n)
			push += n * ((min_d - d) * 0.14 + maxf(closing, 0.0) * 1.15)
	return push
