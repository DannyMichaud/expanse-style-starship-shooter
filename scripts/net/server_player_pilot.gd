class_name ServerPlayerPilot
extends RefCounted
## Authoritative server-side pilot controller for one human multiplayer player.
##
## Consumes compact client input frames (aim basis, throttle, thrust/flip/strafe,
## weapons/PDC triggers, modes) and drives the player's assigned Ship using the
## exact same Expanse physics, G-safety, railgun fire-control, and torpedo rules
## as single-player — with zero client trust.

const G := 9.81
const INV_G := 1.0 / G

var peer_id: int = 0
var faction_id: int = 0
var ship: Ship = null
var last_input_seq: int = 0

# Latest authoritative control inputs from client.
var aim_basis: Basis = Basis.IDENTITY
var throttle_g: float = 3.0
var thrust_held: bool = false
var flip_held: bool = false
var strafe: Vector2 = Vector2.ZERO
var roll_input: float = 0.0
var free_look: bool = false
var locked_face: Vector3 = Vector3.FORWARD
var locked_up: Vector3 = Vector3.UP
var cruise_burn: bool = false
var evasive_jink: bool = false
var fire_railgun: bool = false
var fire_pdc: bool = false
var zoom: bool = false
var autopilot: bool = false
var rail_mode: int = FireControl.RailMode.ASSIST
var salvo_mode: int = 2

# Server-computed flight assist telemetry sent back to this client.
var match_state: String = "IDLE"
var match_dv: float = 0.0
var match_eta: float = 0.0
var _match_in_rcs: bool = false
var _match_in_done: bool = false
var _trigger_buf: float = 0.0
var _was_fire_rail: bool = false


func bind_ship(s: Ship) -> void:
	ship = s
	if ship != null:
		faction_id = ship.faction_id
		aim_basis = ship.global_basis
		throttle_g = minf(3.0, float(ship.def.max_g))
		locked_face = ship.forward()
		locked_up = ship.global_basis.y
	cruise_burn = false
	evasive_jink = false
	autopilot = false
	match_state = "IDLE"
	match_dv = 0.0
	match_eta = 0.0
	_match_in_rcs = false
	_match_in_done = false
	_trigger_buf = 0.0


func apply_input_frame(seq: int, aim_q: Quaternion, req_g: float, flags: int, p_strafe: Vector2, p_roll: float,
		p_rail_mode: int, p_salvo_mode: int, p_tgt_net_id: int, p_subsys_idx: int,
		p_has_custom: bool, p_custom_local: Vector3, battle: Node, sync: Node) -> void:
	if seq <= last_input_seq and last_input_seq - seq < 10000:
		return
	last_input_seq = seq
	if aim_q.length_squared() > 0.01:
		aim_basis = Basis(aim_q.normalized()).orthonormalized()
	var max_g := float(ship.def.max_g) if ship != null else 12.0
	throttle_g = clampf(req_g, FlightAssist.MIN_THROTTLE_G, maxf(FlightAssist.MIN_THROTTLE_G, max_g))
	thrust_held = (flags & 1) != 0
	flip_held = (flags & 2) != 0
	var new_fl := (flags & 4) != 0
	if new_fl and not free_look and ship != null:
		locked_face = ship.ctl_face
		locked_up = ship.ctl_up
	free_look = new_fl
	cruise_burn = (flags & 8) != 0
	evasive_jink = (flags & 16) != 0
	fire_railgun = (flags & 32) != 0
	fire_pdc = (flags & 64) != 0
	zoom = (flags & 128) != 0
	autopilot = (flags & 256) != 0
	if fire_railgun and not _was_fire_rail:
		_trigger_buf = FireControl.TRIGGER_BUFFER_SEC
	_was_fire_rail = fire_railgun
	strafe = p_strafe.limit_length(1.0)
	roll_input = clampf(p_roll, -1.0, 1.0)
	rail_mode = clampi(p_rail_mode, 0, FireControl.RAIL_MODE_LABELS.size() - 1)
	salvo_mode = clampi(p_salvo_mode, 0, FireControl.SALVO_PRESETS.size() - 1)

	if ship != null and not ship.is_out():
		if p_tgt_net_id > 0:
			var tgt: Ship = sync.get_ship_by_net_id(p_tgt_net_id)
			if tgt != null and tgt.alive and tgt.faction_id != ship.faction_id and not tgt.hidden:
				ship.target = tgt
		elif p_tgt_net_id == 0:
			ship.target = null
		if p_has_custom:
			ship.target_subsystem = "custom"
			ship.target_aim_local = p_custom_local
			ship.target_has_custom_aim = true
			ship.target_aim_label = "PINNED"
		elif p_subsys_idx >= 0 and p_subsys_idx < FireControl.SUBSYSTEMS.size():
			ship.target_subsystem = FireControl.SUBSYSTEMS[p_subsys_idx]
			ship.target_has_custom_aim = false
			ship.target_aim_label = ""


func handle_action(action_name: String, arg: Variant, battle: Node, sync: Node) -> void:
	if ship == null or ship.is_out():
		return
	match action_name:
		"launch_torpedo":
			var tgt := ship.target
			if (tgt == null or tgt.is_out()) and (arg is int or arg is float) and int(arg) > 0:
				var c: Ship = sync.get_ship_by_net_id(int(arg))
				if c != null and not c.is_out() and c.faction_id != ship.faction_id and not c.hidden:
					ship.target = c
					tgt = c
			if tgt != null and not tgt.is_out() and ship.can_launch_torpedo() and ship.torpedoes_left > 0:
				ship.launch_torpedo(tgt)
		"torpedo_salvo":
			var tgt := ship.target
			if (tgt == null or tgt.is_out()) and (arg is int or arg is float) and int(arg) > 0:
				var c: Ship = sync.get_ship_by_net_id(int(arg))
				if c != null and not c.is_out() and c.faction_id != ship.faction_id and not c.hidden:
					ship.target = c
					tgt = c
			if tgt != null and not tgt.is_out() and ship.can_launch_torpedo() and ship.torpedoes_left > 0:
				var preset: int = FireControl.SALVO_PRESETS[clampi(salvo_mode, 0, FireControl.SALVO_PRESETS.size() - 1)]
				var want := maxi(ship.tubes.size(), 2) if preset <= 0 else preset
				var count := mini(want, ship.torpedoes_left)
				var now_t: float = float(battle.time)
				for k in count:
					ship.torp_queue.append({"target": tgt, "at": now_t + float(k) * 0.25})
		"juice":
			ship.juice = not ship.juice
		"brace_crew":
			if ship.crew_sys != null:
				ship.crew_sys.set_brace_order(not ship.crew_sys.brace_order)
		"pdc_mode":
			var next := (ship.pdc_mode + 1) % Ship.PDC_MODE_LABEL.size()
			ship.set_pdc_mode(next)
		"pdc_vip":
			var cmd: FleetCommander = battle.commanders[ship.faction_id]
			if cmd != null and cmd.pdc_net != null:
				var ally_id := int(arg) if (arg is int or arg is float) else 0
				var ally: Ship = sync.get_ship_by_net_id(ally_id) if ally_id > 0 else null
				if ally != null and ally != ship and ally.faction_id == ship.faction_id and not ally.is_out():
					cmd.pdc_net.set_custom_vip(ship, ally)
				else:
					cmd.pdc_net.cycle_cover_policy(ship, cmd.flagship)


## Steps flight & weapons control for this human player's ship on the server.
func step(dt: float, battle: Node) -> void:
	if _trigger_buf > 0.0:
		_trigger_buf = maxf(0.0, _trigger_buf - dt)
	if ship == null or ship.is_out():
		match_state = "IDLE"
		match_dv = 0.0
		match_eta = 0.0
		return
	if autopilot:
		ship.pdc_manual_fire = false
		ship.pdc_manual_override = false
		match_state = "IDLE"
		return

	# 1. Attitude & Newtonian Flight Control
	var aim := -aim_basis.z
	if free_look:
		ship.ctl_face = locked_face
		ship.ctl_up = locked_up
	else:
		ship.ctl_face = aim
		ship.ctl_up = aim_basis.y
	ship.ctl_steer = true

	if flip_held:
		cruise_burn = false
		_apply_flip_match()
	else:
		match_state = "IDLE"
		match_dv = 0.0
		match_eta = 0.0
		_match_in_rcs = false
		_match_in_done = false
		ship.ctl_burn_g = throttle_g if (thrust_held or cruise_burn) else 0.0
		_apply_rcs()

	# 2. Railgun Aiming & Smart Trigger (Server-Authoritative)
	var armed := fire_railgun or _trigger_buf > 0.0
	var aim_dir := locked_face if free_look else aim
	var tgt := ship.target
	var has_tgt := tgt != null and not tgt.is_out()
	for r in ship.railguns:
		var want := _rail_aim_dir(r, aim_dir, tgt if has_tgt else null)
		if r.kind == "turret":
			r.cmd_dir = want
		if armed and r.ready_to_fire() and r.aim_clear():
			var tol := FireControl.RAIL_TOL_TURRET if r.kind == "turret" else FireControl.RAIL_TOL_KEEL
			if r.aim_error(want) < tol:
				r.fire(want)
				_trigger_buf = 0.0

	# 3. Manual PDC Aiming & Firing (Server-Authoritative; Z overrides any mode)
	ship.pdc_manual_override = fire_pdc and ship.pdc_mode != Ship.PdcMode.MANUAL
	if ship.pdc_mode == Ship.PdcMode.MANUAL or ship.pdc_manual_override:
		_update_manual_pdc(aim_dir, battle)
	else:
		ship.pdc_manual_fire = false
		ship.pdc_manual_snap = false
		ship.pdc_manual_torp = null
		ship.pdc_manual_ship = null
		ship.pdc_manual_arcs = 0


func _rail_aim_dir(r: Railgun, aim_dir: Vector3, tgt: Ship) -> Vector3:
	if rail_mode == FireControl.RailMode.MANUAL or tgt == null:
		return aim_dir
	var mp := r.muzzle_world()
	var ap := tgt.aim_point()
	var sq := ship.sensor_quality()
	var sub_id := ship.target_subsystem
	if sub_id != "auto":
		var is_area := sub_id == "bow" or sub_id == "midship" or sub_id == "aft" or sub_id == "custom"
		if is_area or sq > FireControl.SENSOR_SUBSYS_MIN:
			var lp_loc := tgt.area_aim_local(sub_id, ship.target_aim_local, ship.target_has_custom_aim)
			if lp_loc != Vector3.INF:
				ap = tgt.global_transform * lp_loc
			else:
				var m: ShipModule = tgt.subsystem_module(sub_id)
				if m != null:
					ap = tgt.global_transform * m.aabb.get_center()
	var rp := ap - mp
	var rv := tgt.velocity - ship.velocity
	var t := Ballistics.intercept_time(rp, rv, tgt.accel, r.muzzle_speed)
	if t < 0.0:
		return aim_dir
	var lead := (Ballistics.aim_offset(rp, rv, tgt.accel, t)).normalized()
	if rail_mode == FireControl.RailMode.AUTO_TRACK and r.kind == "turret":
		return lead
	var snap := FireControl.RAIL_SNAP_TURRET if r.kind == "turret" else Railgun.KEEL_GIMBAL
	return lead if aim_dir.angle_to(lead) < snap else aim_dir


func _update_manual_pdc(aim: Vector3, battle: Node) -> void:
	var spos := ship.position
	var svel := ship.velocity
	var fid := ship.faction_id
	ship.pdc_manual_dir = aim
	ship.pdc_manual_torp = null
	ship.pdc_manual_ship = null
	ship.pdc_manual_snap = false
	ship.pdc_manual_point = spos + aim * 3000.0
	var best_t: Torpedo = null
	var best_ang := 0.14
	var best_lead := Vector3.ZERO
	var max_r2 := (PDC.RANGE_TORP * 1.15) * (PDC.RANGE_TORP * 1.15)
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive or tp.faction_id == fid:
			continue
		var rel := tp.position - spos
		if rel.length_squared() > max_r2:
			continue
		var lead := Ballistics.lead_dir(spos, svel, tp.position, tp.velocity, tp.accel_vec, PDC.MUZZLE)
		var a_pos := aim.angle_to(rel.normalized()) if rel.length_squared() > 1.0 else PI
		var a_lead := aim.angle_to(lead) if lead != Vector3.ZERO else PI
		var ang := minf(a_pos, a_lead)
		if ang < best_ang:
			best_ang = ang
			best_t = tp
			best_lead = lead
	if best_t != null:
		ship.pdc_manual_torp = best_t
		if best_lead != Vector3.ZERO and aim.angle_to(best_lead) < 0.06:
			ship.pdc_manual_snap = true
			var rp := best_t.position - spos
			var rv := best_t.velocity - svel
			var tt := Ballistics.intercept_time(rp, rv, best_t.accel_vec, PDC.MUZZLE)
			if tt >= 0.0:
				ship.pdc_manual_point = spos + Ballistics.aim_offset(rp, rv, best_t.accel_vec, tt)
	else:
		var ship_max_r2 := (PDC.RANGE_SHIP * 1.35) * (PDC.RANGE_SHIP * 1.35)
		var cand: Ship = null
		var cand_ap := Vector3.ZERO
		var tgt := ship.target
		if tgt != null and not tgt.is_out() and tgt.faction_id != fid and not tgt.hidden:
			var ap := FireControl.target_aim_point(ship, tgt)
			var d2 := spos.distance_squared_to(ap)
			if d2 < ship_max_r2:
				var lead := Ballistics.lead_dir(spos, svel, ap, tgt.velocity, tgt.accel, PDC.MUZZLE)
				var rel_s := ap - spos
				var a_hull := aim.angle_to(rel_s.normalized()) if rel_s.length_squared() > 1.0 else PI
				var a_lead := aim.angle_to(lead) if lead != Vector3.ZERO else PI
				if a_lead < 0.11 or a_hull < 0.09:
					cand = tgt
					cand_ap = ap
				elif a_hull < 0.35:
					ship.pdc_manual_point = spos + aim * clampf(sqrt(d2), 200.0, 4000.0)
		if cand == null:
			var best_ship_ang := 0.11
			for s in battle.ships:
				var e: Ship = s
				if e == ship or e.faction_id == fid or e.gone():
					continue
				var ap := e.aim_point()
				if spos.distance_squared_to(ap) >= ship_max_r2:
					continue
				var lead := Ballistics.lead_dir(spos, svel, ap, e.velocity, e.accel, PDC.MUZZLE)
				var rel_s := ap - spos
				var a_hull := aim.angle_to(rel_s.normalized()) if rel_s.length_squared() > 1.0 else PI
				var a_lead := aim.angle_to(lead) if lead != Vector3.ZERO else PI
				var ang := minf(a_lead, a_hull)
				if ang < best_ship_ang:
					best_ship_ang = ang
					cand = e
					cand_ap = ap
		if cand != null:
			ship.pdc_manual_ship = cand
			ship.pdc_manual_snap = true
			var rp := cand_ap - spos
			var rv := cand.velocity - svel
			var tt := Ballistics.intercept_time(rp, rv, cand.accel, PDC.MUZZLE)
			if tt >= 0.0:
				ship.pdc_manual_point = spos + Ballistics.aim_offset(rp, rv, cand.accel, tt)
			else:
				ship.pdc_manual_point = cand_ap
	ship.pdc_manual_fire = fire_pdc or (fire_railgun and ship.pdc_mode == Ship.PdcMode.MANUAL)


func _apply_flip_match() -> void:
	var ref_vel := Vector3.ZERO
	if ship.target != null and not ship.target.is_out():
		ref_vel = ship.target.velocity
	var dv := ref_vel - ship.velocity
	var dv_mag := dv.length()
	match_dv = dv_mag
	var basis := ship.global_basis
	var fwd := -basis.z
	var amax := minf(throttle_g * G, ship.max_accel_now())
	var rf := ship._mod_rcs_fore.efficiency() if ship._mod_rcs_fore != null else 1.0
	var ra := ship._mod_rcs_aft.efficiency() if ship._mod_rcs_aft != null else 1.0
	var rcs_a := maxf(ship.rcs_accel * (rf + ra) * 0.5, 0.01)

	if dv_mag < FlightAssist.MATCH_DONE_DV or (_match_in_done and dv_mag < FlightAssist.MATCH_DONE_EXIT_DV):
		_match_in_rcs = true
		_match_in_done = true
		match_state = "MATCHED"
		match_eta = 0.0
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.transposed() * (dv / maxf(rcs_a * 0.5, 0.05))).limit_length(0.5)
		return
	_match_in_done = false
	if amax <= 0.1 or dv_mag < FlightAssist.MATCH_RCS_ENTER_DV:
		_match_in_rcs = true
	elif dv_mag > FlightAssist.MATCH_RCS_EXIT_DV:
		_match_in_rcs = false
	if _match_in_rcs:
		match_state = "RCS NULL"
		match_eta = dv_mag / maxf(rcs_a, 0.1)
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.transposed() * (dv / maxf(rcs_a * 0.5, 0.05))).limit_length(1.0)
		return
	var dir := dv / dv_mag
	var align := clampf(fwd.dot(dir), -1.0, 1.0)
	var angle := acos(align)
	ship.ctl_steer = true
	ship.ctl_face = dir
	ship.ctl_up = aim_basis.y
	var perp := dv - fwd * dv.dot(fwd)
	ship.ctl_rcs = (basis.transposed() * (perp / maxf(rcs_a, 0.05))).limit_length(1.0)
	if align > 0.985:
		ship.ctl_burn_g = minf(amax, dv_mag * 1.6) * INV_G
		match_state = "BRAKING"
		match_eta = dv_mag / maxf(amax, 0.1)
	elif align > 0.93:
		ship.ctl_burn_g = minf(amax, dv_mag * 1.2) * 0.35 * INV_G
		match_state = "BRAKING"
		match_eta = Pilot.flip_time(ship, angle) * 0.5 + dv_mag / maxf(amax, 0.1)
	else:
		ship.ctl_burn_g = 0.0
		match_state = "FLIPPING"
		match_eta = Pilot.flip_time(ship, angle) + dv_mag / maxf(amax, 0.1)


func _apply_rcs() -> void:
	if not evasive_jink:
		ship.ctl_rcs = Vector3(strafe.x, strafe.y, 0.0).limit_length(1.0)
		return
	var t: float = ship.time() if ship.battle != null else 0.0
	var phase: float = float(hash(ship.ship_name) & 255) * 0.02454369
	var raw_x: float = sin(t * 1.45 + phase) * 0.72 + cos(t * 2.63 + phase * 1.7) * 0.38
	var raw_y: float = cos(t * 1.13 + phase * 0.8) * 0.72 + sin(t * 2.19 + phase * 2.3) * 0.38
	var jv := Vector2(raw_x, raw_y).limit_length(1.0)
	var rx := clampf(strafe.x + jv.x * (1.0 - minf(1.0, absf(strafe.x))), -1.0, 1.0)
	var ry := clampf(strafe.y + jv.y * (1.0 - minf(1.0, absf(strafe.y))), -1.0, 1.0)
	ship.ctl_rcs = Vector3(rx, ry, 0.0).limit_length(1.0)
