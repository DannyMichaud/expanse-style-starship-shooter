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
var flight_assist: FlightAssist = FlightAssist.new()
var fire_control: FireControl = FireControl.new()
# Expanse Newtonian camera feel: G-load pull-back, airframe vibration, angular
# flip-and-burn inertia, directional impact/recoil springs, and zoom optics.
var _g_smooth := 0.0
var _accel_lag := Vector3.ZERO
var _ang_lag := Vector3.ZERO
var _roll_lag := 0.0
var _vib_phase := 0.0
var _optic_stab := 0.0
var _jolt_pos := Vector3.ZERO
var _jolt_vel := Vector3.ZERO
var _jolt_rot := Vector2.ZERO
var _jolt_rvel := Vector2.ZERO
var _last_vs: Ship = null
var _last_rail_shots := PackedInt32Array()


func setup(p_battle: Node, p_ship: Ship, p_cam: Camera3D) -> void:
	# Run camera updates BEFORE RenderLod, ShipFragment, and Effects so every
	# camera cut in observer mode has exact Frame-0 LOD and view-focus priority.
	process_priority = -2
	battle = p_battle
	ship = p_ship
	camera = p_cam
	flight_assist.reset()
	fire_control.reset()
	if ship != null:
		aim_basis = ship.global_basis
		_cam_dist = ship.radius * 2.4 + 40.0
		throttle_g = minf(3.0, ship.def.max_g)
	update_camera(0.0)
	if camera != null:
		var hero0: Node = battle.director.active_subject() if (battle.observer and battle.director != null) else battle.player
		ShipBuilder.set_view_focus(camera.global_position, hero0)
		RenderLod.update(battle, 0.0, true)


## The ship the camera and HUD readouts are on: the director's subject when
## observing, else your ship, else (once it is lost) a spectated survivor.
func view_ship() -> Ship:
	if battle.ships.is_empty():
		return ship
	if battle.observer:
		var act: Ship = battle.director.active_subject()
		if act != null:
			return act
		return ship if ship != null else battle.ships[0]
	if ship == null:
		return battle.ships[0]
	if ship.alive:
		return ship
	if spectate == null or not is_instance_valid(spectate) or not spectate.alive:
		spectate = null
		# Prefer a surviving friendly, then anything still flying.
		for s in battle.ships:
			if is_instance_valid(s) and s.alive and s != ship and (spectate == null or (s.faction_id == ship.faction_id and spectate.faction_id != ship.faction_id)):
				spectate = s
	return spectate if spectate != null else ship


func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 2.0)


## Directional impact kick in world space (pushes camera along impact vector
## with a crisp spring-damped recovery, paired with structural tremor).
func add_impact_jolt(world_push_dir: Vector3, amount: float) -> void:
	add_shake(amount * 0.7)
	var cd := _cam_dist * _cam_zoom_mul
	var local_d := Vector3(0.0, 0.0, 1.0)
	if camera != null and world_push_dir.length_squared() > 1e-6:
		local_d = (camera.global_basis.inverse() * world_push_dir).normalized()
	_jolt_vel += local_d * (amount * cd * 0.24)
	_jolt_rvel += Vector2(-local_d.y, local_d.x) * (amount * 0.22)


## Tactile railgun firing recoil kick along the negative fire axis.
func add_recoil(world_fire_dir: Vector3, strength := 1.0) -> void:
	var s := clampf(strength, 0.3, 2.0)
	var cd := _cam_dist * _cam_zoom_mul
	var local_back := Vector3(0.0, 0.0, 1.0)
	if camera != null and world_fire_dir.length_squared() > 1e-6:
		local_back = (camera.global_basis.inverse() * (-world_fire_dir)).normalized()
	_jolt_vel += local_back * (s * cd * 0.14)
	_jolt_rvel += Vector2(0.09 * s, randf_range(-0.02, 0.02) * s)
	add_shake(0.12 * s)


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
	var ui_blocking: bool = battle.hud != null and (
		battle.hud.show_help or battle.hud.show_tactical or battle.hud.show_weapon_config
		or (battle.hud.mp_hud != null and battle.hud.mp_hud.show_squadrons)
		or (battle.hud.menus != null and battle.hud.menus.is_any_open())
	)
	if InputMap.has_action("free_cursor") and ev.is_action_pressed("free_cursor") and not ui_blocking and not battle.ended and not test_mode:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if InputMap.has_action("free_cursor") and ev.is_action_released("free_cursor") and not ui_blocking and not battle.ended and not test_mode:
		battle.capture_flight_input()
		return
	if ev is InputEventMouseButton and ev.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not battle.ended and not test_mode and not ui_blocking:
		if not (InputMap.has_action("free_cursor") and Input.is_action_pressed("free_cursor")):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if flight_assist.handle_input(ev, self, ship, battle.hud):
		return
	if ev.is_action_pressed("cam_in"):
		_cam_zoom_mul = maxf(0.35, _cam_zoom_mul / 1.15)
		return
	elif ev.is_action_pressed("cam_out"):
		_cam_zoom_mul = minf(12.0, _cam_zoom_mul * 1.15)
		return
	if fire_control.handle_input(ev, self, ship, battle):
		return
	if ev.is_action_pressed("pdc_mode"):
		if Net.is_client():
			if battle.sfx != null:
				battle.sfx.play("ui_toggle", -3.0, 1.04)
			Net.send_action_to_server("pdc_mode")
		else:
			_cycle_pdc_mode()
	elif ev.is_action_pressed("pdc_vip"):
		if Net.is_client():
			if battle.sfx != null:
				battle.sfx.play("ui_lock", -3.0, 1.02)
			var ally_id := _crosshair_ally_net_id()
			Net.send_action_to_server("pdc_vip", ally_id)
		else:
			_command_pdc_vip()
	elif ev.is_action_pressed("juice"):
		if Net.is_client():
			if battle.sfx != null:
				battle.sfx.play("ui_toggle", -2.0, 1.0)
			Net.send_action_to_server("juice")
		else:
			ship.juice = not ship.juice
			if battle.sfx != null:
				battle.sfx.play("ui_toggle", -2.0, 1.06 if ship.juice else 0.92)
			battle.hud.flash("Juice: %s" % ("ON" if ship.juice else "OFF"))
	elif ev.is_action_pressed("brace_crew"):
		if Net.is_client():
			if battle.sfx != null:
				battle.sfx.play("ui_toggle", -2.0, 0.96)
			Net.send_action_to_server("brace_crew")
		else:
			_toggle_brace()
	elif ev.is_action_pressed("fleet_autopilot"):
		battle.player_autopilot = not battle.player_autopilot
		if battle.sfx != null:
			battle.sfx.play("ui_toggle", -2.0, 1.04 if battle.player_autopilot else 0.9)
		battle.hud.flash("Fleet Autopilot: %s" % ("ON" if battle.player_autopilot else "OFF — Manual Control"))
	elif ev.is_action_pressed("free_look"):
		if not free_look and not flight_assist.free_look_returning:
			_locked_face = ship.ctl_face
			_locked_up = ship.ctl_up
		free_look = true
		flight_assist.cancel_free_look_return()
	elif ev.is_action_released("free_look"):
		free_look = false
		flight_assist.begin_free_look_return(self)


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
	zoom = Input.is_action_pressed("zoom") and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or test_mode)
	var roll := Input.get_action_strength("roll_right") - Input.get_action_strength("roll_left")
	if roll != 0.0:
		aim_basis = (aim_basis * Basis(Vector3.FORWARD, roll * 0.9 * dt)).orthonormalized()
	if Net.is_client():
		# Thin client front-end: keep local throttle ramp responsive; server runs physics & weapons.
		if ship.alive and not ship.derelict:
			flight_assist._update_throttle_ramp(dt, self, ship, FlightAssist._ship_max_g(ship))
		return
	if not ship.alive or ship.derelict:
		ship.pdc_manual_fire = false
		ship.pdc_manual_override = false
		flight_assist.reset()
		fire_control.update(dt, self, ship, battle, false)
		return
	if battle.player_autopilot:
		ship.pdc_manual_fire = false
		ship.pdc_manual_override = false
		aim_basis = aim_basis.slerp(Basis.looking_at(ship.forward(), ship.global_basis.y), minf(1.0, dt * 2.0))
		flight_assist.apply(dt, self, ship)
		fire_control.update(dt, self, ship, battle, false)
		return
	flight_assist.apply(dt, self, ship)
	var mouse_ok := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or test_mode
	fire_control.update(dt, self, ship, battle, mouse_ok)


func set_pdc_mode_direct(target_mode: int) -> void:
	if ship == null or ship.is_out():
		return
	var n_modes := Ship.PDC_MODE_LABEL.size()
	var mode := clampi(target_mode, 0, n_modes - 1)
	if Net.is_client():
		var steps := (mode - ship.pdc_mode + n_modes) % n_modes
		if steps > 0:
			if battle.sfx != null:
				battle.sfx.play("ui_toggle", -3.0, 0.94 + float(mode) * 0.06)
			for _k in steps:
				Net.send_action_to_server("pdc_mode")
		return
	ship.set_pdc_mode(mode)
	if battle.sfx != null:
		battle.sfx.play("ui_toggle", -2.0, 0.94 + float(mode) * 0.06)
	var msg := ""
	match mode:
		Ship.PdcMode.NET_AUTO:
			if ship.pdc_net_node != null:
				msg = "PDC: Networked (%s)" % ship.pdc_net_node.cmd_ship.ship_name
			else:
				msg = "PDC: Networked (Local)"
		Ship.PdcMode.FULL_AUTO:
			msg = "PDC: Free Fire (Defense + Hull)"
		Ship.PdcMode.DEFENSIVE:
			msg = "PDC: Defense Only (Anti-Torpedo)"
		Ship.PdcMode.MANUAL:
			msg = "PDC: Manual (Hold Z or LMB to fire)"
	battle.hud.flash(msg)


func _cycle_pdc_mode() -> void:
	if ship == null or ship.is_out():
		return
	set_pdc_mode_direct((ship.pdc_mode + 1) % Ship.PDC_MODE_LABEL.size())


func _crosshair_ally_net_id() -> int:
	if ship == null:
		return 0
	var aim := -aim_basis.z
	var best_id := 0
	var best_a := 0.16
	var cam_p := camera.global_position if camera != null else ship.sim_pos
	for s in battle.ships:
		var sh: Ship = s
		if sh == ship or sh.faction_id != ship.faction_id or sh.is_out():
			continue
		var rel := sh.sim_pos - cam_p
		if rel.length_squared() < 1.0:
			continue
		var a := aim.angle_to(rel.normalized())
		if a < best_a:
			best_a = a
			best_id = sh.net_id
	return best_id


func _command_pdc_vip() -> void:
	if ship == null or ship.is_out():
		return
	var cmd: FleetCommander = battle.commanders[ship.faction_id]
	if cmd == null or cmd.pdc_net == null:
		return
	# Check for a friendly ship under the crosshair first.
	var aim := -aim_basis.z
	var best: Ship = null
	var best_a := 0.16
	var cam_p := camera.global_position if camera != null else ship.sim_pos
	for s in battle.ships:
		var sh: Ship = s
		if sh.faction_id != ship.faction_id or sh.is_out():
			continue
		var rel := sh.sim_pos - cam_p
		if rel.length_squared() < 1.0:
			continue
		var a := aim.angle_to(rel.normalized())
		if a < best_a:
			best_a = a
			best = sh
	if best != null and best != ship:
		var msg := cmd.pdc_net.set_custom_vip(ship, best)
		if msg != "":
			battle.hud.flash(msg)
		return
	battle.hud.flash(cmd.pdc_net.cycle_cover_policy(ship, cmd.flagship))


func _update_manual_pdc(mouse_ok: bool) -> void:
	var aim := -aim_basis.z if not free_look else _locked_face
	var cam_p := camera.global_position if camera != null else ship.sim_pos
	ship.pdc_manual_dir = aim
	ship.pdc_manual_torp = null
	ship.pdc_manual_ship = null
	ship.pdc_manual_snap = false
	ship.pdc_manual_point = cam_p + aim * 3000.0
	var fid := ship.faction_id
	var spos := ship.position
	var svel := ship.velocity
	# 1. Check enemy torpedoes near crosshair (or near their PDC lead pip).
	var best_t: Torpedo = null
	var best_ang := 0.14
	var best_lead := Vector3.ZERO
	var max_r2 := (PDC.RANGE_TORP * 1.15) * (PDC.RANGE_TORP * 1.15)
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive or tp.faction_id == fid:
			continue
		var rel_s := tp.position - spos
		if rel_s.length_squared() > max_r2:
			continue
		var lead := Ballistics.lead_dir(spos, svel, tp.position, tp.velocity, tp.accel_vec, PDC.MUZZLE)
		var rel_c := tp.position - cam_p
		var a_pos := aim.angle_to(rel_c.normalized()) if rel_c.length_squared() > 1.0 else PI
		var a_lead := aim.angle_to(lead) if lead != Vector3.ZERO else PI
		var ang := minf(a_pos, a_lead)
		if ang < best_ang:
			best_ang = ang
			best_t = tp
			best_lead = lead
	if best_t != null:
		ship.pdc_manual_torp = best_t
		if best_lead != Vector3.ZERO:
			var a_l := aim.angle_to(best_lead)
			ship.pdc_manual_snap = a_l < 0.06
			var rp := best_t.position - spos
			var rv := best_t.velocity - svel
			var tt := Ballistics.intercept_time(rp, rv, best_t.accel_vec, PDC.MUZZLE)
			if tt >= 0.0 and ship.pdc_manual_snap:
				ship.pdc_manual_point = spos + Ballistics.aim_offset(rp, rv, best_t.accel_vec, tt)
	else:
		# 2. Check locked target (within PDC hull range + margin).
		var tgt := ship.target
		if tgt != null and not tgt.is_out() and tgt.faction_id != fid:
			var ap := tgt.aim_point()
			var d2 := spos.distance_squared_to(ap)
			if d2 < (PDC.RANGE_SHIP * 1.2) * (PDC.RANGE_SHIP * 1.2):
				var lead := Ballistics.lead_dir(spos, svel, ap, tgt.velocity, tgt.accel, PDC.MUZZLE)
				if lead != Vector3.ZERO and aim.angle_to(lead) < 0.07:
					ship.pdc_manual_ship = tgt
					ship.pdc_manual_snap = true
					var rp := ap - spos
					var rv := tgt.velocity - svel
					var tt := Ballistics.intercept_time(rp, rv, tgt.accel, PDC.MUZZLE)
					if tt >= 0.0:
						ship.pdc_manual_point = spos + Ballistics.aim_offset(rp, rv, tgt.accel, tt)
	var pdc_trigger := Input.is_action_pressed("fire_pdc") or Input.is_action_pressed("fire_railgun")
	ship.pdc_manual_fire = pdc_trigger and mouse_ok


## World-space PDC lead pip for HUD display in Manual PDC mode.
func pdc_lead_point() -> Vector3:
	return fire_control.pdc_lead_point(ship)


## Aim direction for a railgun: snaps to the target's lead solution when the
## player's aim is within a few degrees of it.
func aim_assist(r: Railgun) -> Vector3:
	return fire_control.aim_assist(r, self, ship)


func lead_point(r: Railgun) -> Vector3:
	return fire_control.lead_point(r, ship)


## Shared launch preconditions for single shots and salvos; flashes why not.
func _torpedo_ready() -> bool:
	if ship.is_out():
		return false
	if ship.target == null or ship.target.is_out():
		battle.hud.flash("No target locked — aim at an enemy or press T / Y / MMB")
		return false
	if not ship.can_launch_torpedo():
		var reason := ship.torpedo_block_reason()
		battle.hud.flash(reason if not reason.is_empty() else "Torpedoes unavailable")
		return false
	return true


func _launch_torpedo() -> void:
	fire_control.launch_single(ship, battle.hud)


## One bird from every tube (or selected salvo preset), ripple-fired as tubes
## come free, to saturate the target's PDCs the way the fleet's salvos do.
func _launch_salvo() -> void:
	fire_control.launch_salvo(ship, battle.hud)


func _toggle_brace() -> void:
	if ship == null or ship.is_out():
		return
	var cs: Variant = ship.get("crew_sys") if "crew_sys" in ship else null
	if cs != null and cs.has_method("set_brace_order"):
		var next := not bool(cs.get("brace_order"))
		cs.call("set_brace_order", next)
		if battle.sfx != null:
			battle.sfx.play("ui_toggle", -2.0, 1.05 if next else 0.92)
		battle.hud.flash("Brace: ON — Crew to couches" if next else "Brace: OFF — Crew back on deck")
	else:
		var next := not bool(ship.get_meta("brace_order", false))
		ship.set_meta("brace_order", next)
		if battle.sfx != null:
			battle.sfx.play("ui_toggle", -2.0, 1.05 if next else 0.92)
		battle.hud.flash("Brace: ON — Crew to couches" if next else "Brace: OFF — Crew back on deck")


func _enemies() -> Array:
	var out: Array = []
	for s in battle.ships:
		if s.faction_id != ship.faction_id and not s.gone():
			out.append(s)
	out.sort_custom(func(a, b): return a.sim_pos.distance_to(ship.sim_pos) < b.sim_pos.distance_to(ship.sim_pos))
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
	fire_control.lock_nearest(ship, battle, null)


func _target_under_crosshair() -> void:
	var aim := -aim_basis.z
	var best: Ship = null
	var best_a := 0.2
	for s in battle.ships:
		if s == ship or s.is_out():
			continue
		var a := aim.angle_to((s.sim_pos - camera.global_position).normalized())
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
		var hero: Node = battle.director.active_subject() if (battle.observer and battle.director != null) else battle.player
		ShipBuilder.set_view_focus(camera.global_position, hero)
		RenderLod.update(battle, dt)


## Chase camera, updated every rendered frame from interpolated ship
## transforms (the camera itself opts out of physics interpolation).
func update_camera(dt: float) -> void:
	if battle.observer:
		battle.director.update_camera(camera, dt)
		return
	var vs := view_ship()
	if vs == null:
		return
	if vs != _last_vs:
		_last_vs = vs
		_g_smooth = vs.g_load if vs != null else 0.0
		_accel_lag = Vector3.ZERO
		_ang_lag = Vector3.ZERO
		_roll_lag = 0.0
		_jolt_pos = Vector3.ZERO
		_jolt_vel = Vector3.ZERO
		_jolt_rot = Vector2.ZERO
		_jolt_rvel = Vector2.ZERO
		_sync_rail_shots(vs)
	if vs != ship:
		_cam_dist = vs.radius * 2.4 + 40.0
	_detect_rail_recoil(vs)
	if dt > 0.0 and not free_look and flight_assist.free_look_returning:
		flight_assist.step_free_look_return(dt, self)

	var cd := _cam_dist * _cam_zoom_mul
	var b := aim_basis * view_offset
	var side_shot := not view_offset.is_equal_approx(Basis.IDENTITY)
	var feel_scale := 0.25 if side_shot else 1.0

	# Optic gyro-stabilization when holding RMB zoom.
	var stab_target := 1.0 if zoom else 0.0
	_optic_stab = lerpf(_optic_stab, stab_target, minf(1.0, dt * 14.0)) if dt > 0.0 else stab_target
	var stab_keep := 1.0 - _optic_stab * 0.85

	# Dynamic G-load pull-back & FOV breathing (dead smooth at 0g on the float).
	var g_now := vs.g_load if vs.alive and not vs.derelict else 0.0
	_g_smooth = lerpf(_g_smooth, g_now, minf(1.0, dt * 4.5)) if dt > 0.0 else g_now
	var g_norm := clampf(_g_smooth / maxf(vs.def.max_g, 1.0), 0.0, 1.0)
	var fov_normal_g := FOV_NORMAL + 4.0 * smoothstep(0.1, 1.0, g_norm) * feel_scale
	var fov_target := FOV_ZOOM if zoom else fov_normal_g
	camera.fov = lerpf(camera.fov, fov_target, minf(1.0, dt * (14.0 if zoom else 9.0))) if dt > 0.0 else fov_target

	# Newtonian acceleration inertia in camera space.
	var inv_b := b.inverse()
	var local_a := inv_b * vs.accel
	var max_a := maxf(vs.def.max_g, 1.0) * G
	var want_alag := Vector3(
		clampf(-local_a.x / maxf(vs.rcs_accel * 3.0, 15.0), -1.0, 1.0),
		clampf(-local_a.y / maxf(vs.rcs_accel * 3.0, 15.0), -1.0, 1.0),
		clampf(-local_a.z / max_a, -0.35, 1.15))
	_accel_lag = _accel_lag.lerp(want_alag, minf(1.0, dt * 3.8)) if dt > 0.0 else want_alag
	var g_pull_z := cd * 0.14 * maxf(_accel_lag.z, 0.0) * (1.0 - _optic_stab * 0.78) * feel_scale
	var lat_inertia := Vector3(_accel_lag.x, _accel_lag.y, 0.0) * (cd * 0.035 * stab_keep * feel_scale)

	# Angular inertia & subtle roll-lag during high-rate flip-and-burn maneuvers.
	var local_w := inv_b * vs.ang_vel
	_ang_lag = _ang_lag.lerp(local_w, minf(1.0, dt * 5.0)) if dt > 0.0 else local_w
	var want_roll := clampf(-_ang_lag.y * 0.06 - _ang_lag.z * 0.08, -0.065, 0.065) * stab_keep * feel_scale
	_roll_lag = lerpf(_roll_lag, want_roll, minf(1.0, dt * 6.0)) if dt > 0.0 else want_roll
	var ang_off := Vector3(
		clampf(_ang_lag.y * cd * 0.04, -cd * 0.06, cd * 0.06),
		clampf(-_ang_lag.x * cd * 0.04, -cd * 0.05, cd * 0.05),
		0.0) * stab_keep * feel_scale

	# Tactile airframe micro-vibration: zero on the float, rattling at 6-10g.
	var vib_off := Vector3.ZERO
	var vib_roll := 0.0
	if _g_smooth > 0.35 and dt > 0.0:
		var g_ex := maxf(0.0, _g_smooth - 0.35)
		_vib_phase += dt * (1.0 + _g_smooth * 0.14)
		var amp := (pow(clampf(g_ex / 9.5, 0.0, 1.3), 1.65) * 0.0042 + clampf(g_ex / 12.0, 0.0, 1.0) * 0.0008) * cd * stab_keep * feel_scale
		var vx := sin(_vib_phase * 43.0) * 0.55 + sin(_vib_phase * 71.3) * 0.30 + sin(_vib_phase * 113.7) * 0.15
		var vy := sin(_vib_phase * 47.7 + 1.3) * 0.55 + sin(_vib_phase * 79.1 + 2.1) * 0.30 + sin(_vib_phase * 107.3) * 0.15
		vib_off = Vector3(vx, vy, 0.0) * amp
		vib_roll = (sin(_vib_phase * 53.0 + 0.7) * 0.6 + sin(_vib_phase * 89.0) * 0.4) * clampf(g_ex / 10.0, 0.0, 1.0) * 0.0028 * stab_keep * feel_scale

	# Spring-damped directional impact jolt & railgun recoil kick.
	var sdt := clampf(dt, 0.0, 0.05)
	if sdt > 0.0:
		_jolt_vel += (-140.0 * _jolt_pos - 18.0 * _jolt_vel) * sdt
		_jolt_pos = (_jolt_pos + _jolt_vel * sdt).limit_length(cd * 0.08)
		_jolt_rvel += (-160.0 * _jolt_rot - 20.0 * _jolt_rvel) * sdt
		_jolt_rot = (_jolt_rot + _jolt_rvel * sdt).limit_length(0.045)

	var jolt_scale := 1.0 - _optic_stab * 0.45
	var local_pos := Vector3(0.0, cd * 0.28, cd + g_pull_z) + lat_inertia + ang_off + vib_off + _jolt_pos * jolt_scale
	if _shake > 0.0:
		var j := _shake * cd * 0.01 * jolt_scale
		local_pos += Vector3(randf_range(-j, j), randf_range(-j, j), 0.0)
		_shake = maxf(0.0, _shake - dt * 2.5)
	var cam_b := (b * Basis(Vector3.FORWARD, _roll_lag + vib_roll) * Basis(Vector3.RIGHT, _jolt_rot.x * jolt_scale) * Basis(Vector3.UP, _jolt_rot.y * jolt_scale)).orthonormalized()
	var pos := vs.get_global_transform_interpolated().origin + b * local_pos
	camera.global_transform = Transform3D(cam_b, pos)


func _sync_rail_shots(vs: Ship) -> void:
	if vs == null:
		_last_rail_shots.clear()
		return
	_last_rail_shots.resize(vs.railguns.size())
	for i in vs.railguns.size():
		_last_rail_shots[i] = vs.railguns[i].shots


func _detect_rail_recoil(vs: Ship) -> void:
	if vs == null:
		return
	if _last_rail_shots.size() != vs.railguns.size():
		_sync_rail_shots(vs)
		return
	for i in vs.railguns.size():
		var r: Railgun = vs.railguns[i]
		if r.shots > _last_rail_shots[i]:
			_last_rail_shots[i] = r.shots
			add_recoil(r.world_dir(), clampf(r.dmg / 380.0, 0.7, 1.5))
