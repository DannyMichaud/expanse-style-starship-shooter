class_name Pilot
extends RefCounted
## Newtonian autopilot primitives shared by the AI and the player's
## flip-and-burn assist. Ships only have a main drive plus weak RCS, so
## large velocity changes mean "point the drive, then burn".

const G := 9.81


## Sets controls to reach `tpos` matching `tvel`. Returns the dv still wanted.
static func fly_to(ship: Ship, tpos: Vector3, tvel: Vector3, max_speed: float, g_limit: float,
		arrive_r := 300.0, face := Vector3.ZERO) -> Vector3:
	var r := tpos - ship.position
	var d := r.length()
	var vrel := ship.velocity - tvel
	var amax := minf(g_limit * G, ship.max_accel_now())
	var flip_t := flip_time(ship, PI)
	var speed := vrel.length()
	var stop_d := maxf(d - arrive_r, 0.0) - speed * flip_t * 0.6
	var want := 0.0
	if amax > 0.1:
		want = minf(max_speed, sqrt(2.0 * amax * 0.6 * maxf(stop_d, 0.0)))
	var v_des := r / maxf(d, 1.0) * want if d > arrive_r * 0.5 else Vector3.ZERO
	var dv := v_des - vrel + avoidance(ship)
	burn_toward(ship, dv, amax, face)
	return dv


## Time to rotate by `angle` from rest (bang-bang with angular rate cap).
static func flip_time(ship: Ship, angle: float) -> float:
	var alpha := maxf(ship.turn_alpha(), 0.002)
	var w := ship.max_ang_vel
	if angle * alpha < w * w:
		return 2.0 * sqrt(angle / alpha)
	return angle / w + w / alpha


## Achieve a velocity change `dv`: large ones with the main drive, small
## ones with RCS while facing `face` (if given).
static func burn_toward(ship: Ship, dv: Vector3, amax: float, face := Vector3.ZERO) -> void:
	var dvl := dv.length()
	var rcs_a := maxf(ship.rcs_accel, 0.01)
	ship.ctl_up = ship.global_basis.y
	if dvl > rcs_a * 2.5 and amax > 0.1:
		var dir := dv / dvl
		var align := ship.forward().dot(dir)
		ship.ctl_steer = true
		ship.ctl_face = dir
		if align > 0.985:
			ship.ctl_burn_g = minf(amax, dvl * 1.2) / G
		elif align > 0.93:
			ship.ctl_burn_g = minf(amax, dvl * 1.2) / G * 0.3
		else:
			ship.ctl_burn_g = 0.0
		var perp := dv - ship.forward() * dv.dot(ship.forward())
		ship.ctl_rcs = (ship.global_basis.inverse() * perp / rcs_a).limit_length(1.0)
	else:
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (ship.global_basis.inverse() * dv / (rcs_a * 0.6)).limit_length(1.0)
		if face != Vector3.ZERO:
			ship.ctl_steer = true
			ship.ctl_face = face
		else:
			ship.ctl_steer = true
			ship.ctl_face = ship.forward()


## Velocity nudge away from nearby ships to avoid collisions.
static func avoidance(ship: Ship) -> Vector3:
	var push := Vector3.ZERO
	var index: ShipIndex = ship.battle.index
	for s in index.near(ship.position, ship.radius + index.max_radius + 400.0):
		var o: Ship = s
		if o == ship:
			continue
		var rel := ship.position - o.position
		var d := rel.length()
		var min_d := ship.radius + o.radius + 400.0
		if d < min_d and d > 0.1:
			var closing := -(ship.velocity - o.velocity).dot(rel / d)
			push += rel / d * ((min_d - d) * 0.1 + maxf(closing, 0.0))
	return push
