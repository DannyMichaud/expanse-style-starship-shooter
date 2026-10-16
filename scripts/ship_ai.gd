class_name ShipAI
extends RefCounted
## Per-ship tactical AI: executes fleet orders (formation, standoff,
## screen, flank, withdraw), handles gunnery for keel and turret railguns
## and jinks unpredictably when under enemy guns.

const G := 9.81

var ship: Ship
var commander: FleetCommander
var order: Dictionary = {"type": "formation"}
var _jink_timer := 0.0
var _jink := Vector3.ZERO
var _orbit_sign := 1.0


func _init(p_ship: Ship) -> void:
	ship = p_ship
	_orbit_sign = 1.0 if randf() < 0.5 else -1.0


func update(dt: float) -> void:
	if ship.is_out():
		return
	ship.juice = ship.battle.index.enemy_within(ship.faction_id, ship.position, 90000.0)
	var g_limit := minf(ship.def.max_g, 6.0 if ship.juice else 3.0)
	# Ease off when the crew is already stressed.
	if ship.max_g_stress > 4.0:
		g_limit = minf(g_limit, 3.0)
	_select_target()
	var tgt := ship.target
	var move := _movement_goal()
	var tpos: Vector3 = move.pos
	var tvel: Vector3 = move.vel
	var max_speed: float = move.speed
	var urgency: float = move.get("urgency", 1.0)

	# Gunnery: keel guns need the whole ship pointed at the target.
	var gun_face := Vector3.ZERO
	var keel := _keel_gun()
	if tgt != null and keel != null and keel.charge > 0.8 and keel.operational():
		var mp := keel.muzzle_world()
		var dist := mp.distance_to(tgt.aim_point())
		if dist < keel.max_range:
			var lead := Ballistics.lead_dir(mp, ship.velocity, tgt.aim_point(), tgt.velocity, tgt.accel, keel.muzzle_speed)
			if lead != Vector3.ZERO:
				gun_face = lead
	# Take the shot when it doesn't cost much maneuvering: either we're
	# roughly where we want to be, or the target is already near the bow.
	var gun_mode := gun_face != Vector3.ZERO and (urgency < 0.9 or ship.forward().angle_to(gun_face) < 0.8)
	if gun_mode:
		var r := tpos - ship.position
		var dv := (r.normalized() * minf(max_speed, r.length() * 0.02) - (ship.velocity - tvel)) + Pilot.avoidance(ship)
		Pilot.burn_toward(ship, dv.limit_length(ship.rcs_accel * 2.0), 0.0, gun_face)
		ship.ctl_face = gun_face
		ship.ctl_steer = true
	else:
		Pilot.fly_to(ship, tpos, tvel, max_speed, g_limit, 400.0, gun_face)
	if order.get("type", "formation") != "withdraw" and _turret_needs_coast():
		ship.ctl_burn_g = 0.0
	_apply_jink(dt)
	_gunnery(gun_face)


## Coast-only turrets can't slew under thrust: cut the drive while one that
## is nearly charged still has to swing onto its target.
func _turret_needs_coast() -> bool:
	for r in ship.railguns:
		if r.coast_only and r.cmd_dir != Vector3.ZERO and r.charge > 0.7 and r.operational() \
				and r.aim_error(r.cmd_dir) > 0.01:
			return true
	return false


func _select_target() -> void:
	var t: Ship = order.get("target")
	if t == null or t.gone():
		t = commander.priority_target if commander else null
	if t == null or t.gone():
		var best := INF
		for s in ship.battle.index.enemies_of(ship.faction_id):
			var o: Ship = s
			var d := o.position.distance_to(ship.position)
			if d < best:
				best = d
				t = o
	ship.target = t


func _keel_gun() -> Railgun:
	for r in ship.railguns:
		if r.kind == "keel":
			return r
	return null


## Returns {"pos", "vel", "speed", "urgency"} for the current order.
func _movement_goal() -> Dictionary:
	var fc := commander
	var axis := fc.axis if fc else -ship.global_basis.z
	match order.get("type", "formation"):
		"formation":
			var anchor: Ship = order.get("anchor")
			if anchor == null or anchor.is_out() or anchor == ship:
				return {"pos": ship.position + axis * 5000.0, "vel": ship.velocity, "speed": 300.0, "urgency": 1.0}
			var frame := fc.frame()
			return {"pos": anchor.position + frame * order.offset, "vel": anchor.velocity, "speed": 900.0, "urgency": 1.0}
		"advance":
			var goal: Vector3 = fc.enemy_center - axis * float(order.get("range", 25000.0))
			return {"pos": goal, "vel": fc.enemy_velocity, "speed": float(order.get("speed", 500.0)), "urgency": 1.0}
		"standoff":
			var t: Ship = order.get("target")
			if t == null or t.gone():
				t = ship.target
			if t == null:
				return {"pos": ship.position, "vel": ship.velocity, "speed": 0.0, "urgency": 0.0}
			var rng: float = order.get("range", 18000.0)
			var away := (ship.position - t.position).normalized()
			var lateral := away.cross(fc.up()).normalized() * _orbit_sign
			var goal := t.position + (away + lateral * 0.35).normalized() * rng
			var d := ship.position.distance_to(t.position)
			var urg := clampf(absf(d - rng) / (rng * 0.5), 0.0, 1.0)
			# Pace the enemy fleet, not the target: a fast flanker or a cripple
			# running for home would drag the whole line off after it.
			return {"pos": goal, "vel": fc.enemy_velocity if fc else t.velocity, "speed": 700.0, "urgency": urg}
		"screen":
			var p: Ship = order.get("protect")
			if p == null or p.is_out():
				return {"pos": ship.position, "vel": ship.velocity, "speed": 0.0, "urgency": 0.0}
			var off: Vector3 = order.get("offset", Vector3(0, 0, 2500))
			var goal := p.position + fc.frame() * off
			var d := ship.position.distance_to(goal)
			return {"pos": goal, "vel": p.velocity, "speed": 800.0, "urgency": clampf(d / 3000.0, 0.0, 1.0)}
		"flank":
			var t: Ship = order.get("target")
			if t == null or t.gone():
				t = ship.target
			if t == null:
				return {"pos": ship.position, "vel": ship.velocity, "speed": 0.0, "urgency": 0.0}
			var side: Vector3 = order.get("side", Vector3.RIGHT)
			var rng: float = order.get("range", 7000.0)
			var goal := t.position + side * rng
			var d := ship.position.distance_to(goal)
			return {"pos": goal, "vel": t.velocity, "speed": 1600.0, "urgency": clampf(d / (rng * 1.2), 0.0, 1.0)}
		"withdraw":
			# Fall back behind the flagship (relative to the enemy) and stay there.
			var fs: Ship = fc.flagship
			if fs == null or fs == ship or fs.is_out():
				return {"pos": ship.position - axis * 2000.0, "vel": fc.own_velocity, "speed": 150.0, "urgency": 1.0}
			return {"pos": fs.position - axis * 12000.0, "vel": fs.velocity, "speed": 600.0, "urgency": 1.0}
	return {"pos": ship.position, "vel": ship.velocity, "speed": 0.0, "urgency": 0.0}


func _apply_jink(dt: float) -> void:
	if ship.length > 300.0 or not ship.battle.index.enemy_within(ship.faction_id, ship.position, 55000.0, true):
		return
	_jink_timer -= dt
	if _jink_timer <= 0.0:
		_jink_timer = randf_range(1.2, 3.5)
		_jink = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0).normalized()
	ship.ctl_rcs = (ship.ctl_rcs + _jink).limit_length(1.0)


func _gunnery(keel_face: Vector3) -> void:
	for r in ship.railguns:
		var t := ship.target
		if r.kind == "turret":
			# Turrets pick the priority target if they can bear, else anything in arc.
			t = _turret_target(r)
		if t == null:
			r.cmd_dir = Vector3.ZERO
			continue
		var mp := r.muzzle_world()
		var ap := t.aim_point()
		var dist := mp.distance_to(ap)
		var lead := Ballistics.lead_dir(mp, ship.velocity, ap, t.velocity, t.accel, r.muzzle_speed)
		if lead == Vector3.ZERO:
			continue
		r.cmd_dir = lead
		if not r.ready_to_fire():
			_dbg("not_ready")
			continue
		if dist > r.max_range:
			_dbg("range")
			continue
		var tol := maxf(atan2(t.radius * 0.35, dist), 0.0006)
		if r.aim_error(lead) >= tol:
			_dbg("aim")
			continue
		if not _line_clear(mp, t):
			_dbg("blocked")
			continue
		_dbg("fired" if r.fire(lead) else "masked")


var dbg: Dictionary = {}


func _dbg(k: String) -> void:
	if Game.autotest:
		dbg[k] = dbg.get(k, 0) + 1


func _turret_target(r: Railgun) -> Ship:
	var pt := ship.target
	var mp := r.muzzle_world()
	var inv := ship.global_basis.inverse()
	if pt != null and not pt.gone():
		var rel := pt.position - mp
		if r.turret_can_engage(inv * rel.normalized(), rel.length()):
			return pt
	var best: Ship = null
	var best_d := r.max_range
	for s in ship.battle.index.enemies_of(ship.faction_id):
		var o: Ship = s
		var d := o.position.distance_to(ship.position)
		if d < best_d:
			var rel := o.position - mp
			if r.turret_can_engage(inv * rel.normalized(), rel.length()):
				best_d = d
				best = o
	return best if best != null else pt


## Don't shoot through friendlies.
func _line_clear(from: Vector3, t: Ship) -> bool:
	var to := t.aim_point()
	for s in ship.battle.index.alive[ship.faction_id]:
		var o: Ship = s
		if o == ship:
			continue
		if Ballistics.point_segment_distance(o.position, from, to) < o.radius * 1.2:
			return false
	return true
