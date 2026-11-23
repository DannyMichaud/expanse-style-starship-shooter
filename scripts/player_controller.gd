class_name PlayerController
extends Node
## Mouse-aim flight control (War Thunder style: the ship's RCS slews the
## nose toward where you look), weapons input and the chase camera. While the
## battle is in observer mode (or there is no ship of your own) the camera and
## mouse belong to the battle's ObserverCamera instead.

const G := 9.81
const FOV_NORMAL := 70.0
const FOV_ZOOM := 14.0

var battle: Node
var ship: Ship
var camera: Camera3D
var aim_basis := Basis.IDENTITY     # -Z is the aim direction
var throttle_g := 3.0
var zoom := false
var free_look := false
var view_offset := Basis.IDENTITY   # extra camera orbit around the viewed ship (autotest side shots)
var _locked_face := Vector3.FORWARD
var _locked_up := Vector3.UP
var _shake := 0.0
var _cam_dist := 150.0
var _cam_zoom_mul := 1.0
var spectate: Ship = null
var mouse_sens := 0.0022
var test_mode := false   # autotest drives inputs without a captured mouse


func setup(p_battle: Node, p_ship: Ship, p_cam: Camera3D) -> void:
	battle = p_battle
	ship = p_ship
	camera = p_cam
	if ship != null:
		aim_basis = ship.global_basis
		_cam_dist = ship.radius * 2.4 + 40.0
		throttle_g = minf(3.0, ship.def.max_g)
	update_camera(0.0)


## The ship the camera and HUD readouts are on: the director's subject when
## observing, else your ship, else (once it is lost) a spectated survivor.
func view_ship() -> Ship:
	if battle.observer:
		if battle.director.subject != null:
			return battle.director.subject
		return ship if ship != null else battle.ships[0]
	if ship.alive:
		return ship
	if spectate == null or not spectate.alive:
		spectate = null
		# Prefer a surviving friendly, then anything still flying.
		for s in battle.ships:
			if s.alive and s != ship and (spectate == null or (s.faction_id == ship.faction_id and spectate.faction_id != ship.faction_id)):
				spectate = s
	return spectate if spectate != null else ship


func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 2.0)


func _unhandled_input(ev: InputEvent) -> void:
	if get_tree().paused:
		return
	if ev.is_action_pressed("observer_cam"):
		battle.set_observer(not battle.observer)
		return
	if battle.observer:
		_observer_input(ev)
		return
	if ev is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or test_mode):
		var sens := mouse_sens * Settings.mouse_sens * (FOV_ZOOM / FOV_NORMAL if zoom else 1.0)
		var dy: float = ev.relative.y * (-1.0 if Settings.invert_y else 1.0)
		aim_basis = (aim_basis * Basis(Vector3.UP, -ev.relative.x * sens) * Basis(Vector3.RIGHT, -dy * sens)).orthonormalized()
		return
	if ev is InputEventMouseButton and ev.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not battle.ended:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if ev.is_action_pressed("cam_in"):
		_cam_zoom_mul = maxf(0.35, _cam_zoom_mul / 1.15)
	elif ev.is_action_pressed("cam_out"):
		_cam_zoom_mul = minf(12.0, _cam_zoom_mul * 1.15)
	elif ev.is_action_pressed("throttle_up"):
		throttle_g = minf(ship.def.max_g, throttle_g + 0.5)
	elif ev.is_action_pressed("throttle_down"):
		throttle_g = maxf(0.5, throttle_g - 0.5)
	elif ev.is_action_pressed("cut_throttle"):
		throttle_g = 0.5
	elif ev.is_action_pressed("cycle_target"):
		_cycle_target()
	elif ev.is_action_pressed("nearest_target"):
		_nearest_target()
	elif ev.is_action_pressed("aim_target"):
		_target_under_crosshair()
	elif ev.is_action_pressed("pdc_mode"):
		ship.pdc_offensive = not ship.pdc_offensive
		battle.hud.flash("PDCs: %s" % ("DEFENSIVE + OFFENSIVE" if ship.pdc_offensive else "DEFENSIVE ONLY"))
	elif ev.is_action_pressed("juice"):
		ship.juice = not ship.juice
		battle.hud.flash("Juice (combat drugs): %s" % ("ON" if ship.juice else "OFF"))
	elif ev.is_action_pressed("brace_crew"):
		_toggle_brace()
	elif ev.is_action_pressed("launch_torpedo"):
		_launch_torpedo()
	elif ev.is_action_pressed("torpedo_salvo"):
		_launch_salvo()
	elif ev.is_action_pressed("fleet_autopilot"):
		battle.player_autopilot = not battle.player_autopilot
		battle.hud.flash("Fleet autopilot: %s" % ("ENGAGED — following fleet orders" if battle.player_autopilot else "OFF — manual control"))
	elif ev.is_action_pressed("free_look"):
		free_look = true
		_locked_face = ship.ctl_face
		_locked_up = ship.ctl_up
	elif ev.is_action_released("free_look"):
		free_look = false
		aim_basis = Basis.looking_at(_locked_face, _locked_up)


func _observer_input(ev: InputEvent) -> void:
	var d: ObserverCamera = battle.director
	if ev is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or test_mode):
		var rel: Vector2 = ev.relative * Settings.mouse_sens
		d.orbit(Vector2(rel.x, rel.y * (-1.0 if Settings.invert_y else 1.0)))
	elif ev is InputEventMouseButton and ev.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not battle.ended:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif ev.is_action_pressed("cam_in"):
		d.zoom(1.0 / 1.15)
	elif ev.is_action_pressed("cam_out"):
		d.zoom(1.15)
	elif ev.is_action_pressed("cycle_target"):
		d.next_subject()
		battle.hud.flash("Camera locked on %s (Y: follow the action)" % d.subject.ship_name)
	elif ev.is_action_pressed("nearest_target"):
		d.auto()
		battle.hud.flash("Camera following the action")


## Called by Battle every physics tick before ships step.
func control(dt: float) -> void:
	if ship == null:
		return
	zoom = Input.is_action_pressed("zoom") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var roll := Input.get_action_strength("roll_right") - Input.get_action_strength("roll_left")
	if roll != 0.0:
		aim_basis = (aim_basis * Basis(Vector3.FORWARD, roll * 0.9 * dt)).orthonormalized()
	if not ship.alive or ship.derelict:
		return
	if battle.player_autopilot:
		aim_basis = aim_basis.slerp(Basis.looking_at(ship.forward(), ship.global_basis.y), minf(1.0, dt * 2.0))
		return
	var aim := -aim_basis.z
	if free_look:
		ship.ctl_face = _locked_face
		ship.ctl_up = _locked_up
	else:
		ship.ctl_face = aim
		ship.ctl_up = aim_basis.y
	ship.ctl_steer = true
	ship.ctl_burn_g = throttle_g if Input.is_action_pressed("thrust") else 0.0
	var rcs := Vector3(
		Input.get_action_strength("strafe_right") - Input.get_action_strength("strafe_left"),
		Input.get_action_strength("strafe_up") - Input.get_action_strength("strafe_down"), 0.0)
	ship.ctl_rcs = rcs
	if Input.is_action_pressed("flip_burn"):
		var tv := ship.target.velocity if ship.target != null and not ship.target.is_out() else Vector3.ZERO
		var dv := tv - ship.velocity
		if dv.length() > 0.5:
			Pilot.burn_toward(ship, dv, throttle_g * G)
			ship.ctl_up = aim_basis.y
	# Weapons: turrets track the aim point (or the lead pip when near it).
	var firing := Input.is_action_pressed("fire_railgun") and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or test_mode)
	for r in ship.railguns:
		var want := aim_assist(r)
		r.cmd_dir = want
		if firing and r.ready_to_fire() and r.aim_error(want) < (0.004 if r.kind == "turret" else 0.002):
			r.fire(want)


## Aim direction for a railgun: snaps to the target's lead solution when the
## player's aim is within a few degrees of it.
func aim_assist(r: Railgun) -> Vector3:
	var aim := -aim_basis.z if not free_look else _locked_face
	if r.kind == "keel":
		aim = ship.forward()
	var t := ship.target
	if t == null or t.is_out():
		return aim
	var lead := Ballistics.lead_dir(r.muzzle_world(), ship.velocity, t.aim_point(), t.velocity, t.accel, r.muzzle_speed)
	if lead == Vector3.ZERO:
		return aim
	var snap := 0.05 if r.kind == "turret" else Railgun.KEEL_GIMBAL
	if aim.angle_to(lead) < snap:
		return lead
	return aim


func lead_point(r: Railgun) -> Vector3:
	var t := ship.target
	if t == null or t.is_out():
		return Vector3.INF
	var mp := r.muzzle_world()
	var rp := t.aim_point() - mp
	var rv := t.velocity - ship.velocity
	var tt := Ballistics.intercept_time(rp, rv, t.accel, r.muzzle_speed)
	if tt < 0.0:
		return Vector3.INF
	return mp + Ballistics.aim_offset(rp, rv, t.accel, tt)


## Shared launch preconditions for single shots and salvos; flashes why not.
func _torpedo_ready() -> bool:
	if ship.is_out():
		return false
	if ship.target == null or ship.target.is_out():
		battle.hud.flash("No target locked (T / Y / middle mouse)")
		return false
	if ship.torpedoes_left <= 0:
		battle.hud.flash("Torpedo magazine empty")
		return false
	if not ship.can_launch_torpedo():
		battle.hud.flash("Torpedoes unavailable — magazines or weapons station out")
		return false
	return true


func _launch_torpedo() -> void:
	if not _torpedo_ready():
		return
	if ship.launch_torpedo(ship.target):
		battle.hud.flash("Torpedo away — %d remaining" % ship.torpedoes_left)
	else:
		battle.hud.flash("Tubes reloading")


## One bird from every tube (at least two), ripple-fired as tubes come free,
## to saturate the target's PDCs the way the fleet's salvos do.
func _launch_salvo() -> void:
	if not _torpedo_ready():
		return
	if not ship.torp_queue.is_empty():
		battle.hud.flash("Salvo already in the tubes")
		return
	var n := ship.queue_torpedoes(ship.target, maxi(ship.tubes.size(), 2), battle.time)
	if n > 0:
		battle.hud.flash("Salvo: %d birds on %s — %d left after" % [n, ship.target.ship_name, ship.torpedoes_left - n])


func _toggle_brace() -> void:
	if ship == null or ship.is_out():
		return
	var cs: Variant = ship.get("crew_sys") if "crew_sys" in ship else null
	if cs != null and cs.has_method("set_brace_order"):
		var next := not bool(cs.get("brace_order"))
		cs.call("set_brace_order", next)
		battle.hud.flash("BRACE FOR BURN — All hands to crash couches!" if next else "Brace cleared — damage control back on deck")
	else:
		var next := not bool(ship.get_meta("brace_order", false))
		ship.set_meta("brace_order", next)
		battle.hud.flash("BRACE FOR BURN — All hands to crash couches!" if next else "Brace cleared — damage control back on deck")


func _enemies() -> Array:
	var out: Array = []
	for s in battle.ships:
		if s.faction_id != ship.faction_id and not s.gone():
			out.append(s)
	out.sort_custom(func(a, b): return a.position.distance_to(ship.position) < b.position.distance_to(ship.position))
	return out


func _cycle_target() -> void:
	if not ship.alive:
		var alive: Array = []
		for s in battle.ships:
			if s.alive:
				alive.append(s)
		if not alive.is_empty():
			var i := alive.find(spectate)
			spectate = alive[(i + 1) % alive.size()]
		return
	var es := _enemies()
	if es.is_empty():
		return
	var i := es.find(ship.target)
	ship.target = es[(i + 1) % es.size()]


func _nearest_target() -> void:
	var es := _enemies()
	if not es.is_empty():
		ship.target = es[0]


func _target_under_crosshair() -> void:
	var aim := -aim_basis.z
	var best: Ship = null
	var best_a := 0.2
	for s in battle.ships:
		if s == ship or s.is_out():
			continue
		var a := aim.angle_to((s.position - camera.global_position).normalized())
		if a < best_a:
			best_a = a
			best = s
	if best != null and best.faction_id != ship.faction_id and not best.hidden:
		ship.target = best


func _process(dt: float) -> void:
	if camera != null:
		var pt := Prof.begin()
		update_camera(dt)
		Prof.end(&"frame.camera", pt)


## Chase camera, updated every rendered frame from interpolated ship
## transforms (the camera itself opts out of physics interpolation).
func update_camera(dt: float) -> void:
	if battle.observer:
		battle.director.update_camera(camera, dt)
		return
	var vs := view_ship()
	if vs != ship:
		_cam_dist = vs.radius * 2.4 + 40.0
	var fov_target := FOV_ZOOM if zoom else FOV_NORMAL
	camera.fov = lerpf(camera.fov, fov_target, minf(1.0, dt * 10.0)) if dt > 0.0 else fov_target
	var cd := _cam_dist * _cam_zoom_mul
	var b := aim_basis * view_offset
	var pos := vs.get_global_transform_interpolated().origin + b * Vector3(0, cd * 0.28, cd)
	if _shake > 0.0:
		var j := _shake * cd * 0.01
		pos += b * Vector3(randf_range(-j, j), randf_range(-j, j), 0)
		_shake = maxf(0.0, _shake - dt * 2.5)
	camera.global_transform = Transform3D(b, pos)
