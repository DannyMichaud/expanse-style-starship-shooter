class_name ShipAI
extends RefCounted
## Per-ship tactical AI powered by trained pure-GDScript neural networks
## (evasion_net + tactical_net) for Newtonian Expanse combat:
## - Phase-locked 3D railgun evasion defeating constant-accel lead prediction
## - Dynamic armor & intact PDC hemisphere roll orientation (ctl_up)
## - Full classic + extended fleet maneuver archetypes (formation, advance,
##   standoff, screen, flank, withdraw, pincer, ambush, cover, kite, slash)
## - 2-ship wingman cohesion & cross-cover
## - Crew-aware g-load, juice toxicity, and emergency low-g repair windows

const G := 9.81
const SUPPORTS_EXTENDED_ORDERS := true

const EVASION_PERIOD := 0.066   # ~15 Hz neural evasion inference (staggered per ship)
const TACTICAL_PERIOD := 0.25   # 4 Hz neural tactical posture inference (staggered)
const HEMISPHERE_PERIOD := 0.25 # 4 Hz intact-PDC / damaged-armor vector refresh

# Per-ship trained neural networks (freed cleanly with ShipAI on battle teardown).
var _evasion_net: NeuralNet
var _tactical_net: NeuralNet

var ship: Ship
var commander: FleetCommander
var order: Dictionary = {"type": "formation"}
var dbg: Dictionary = {}

# Per-ship deterministic phase & maneuver state
var _orbit_sign := 1.0
var _rail_phase := 0.0
var _slash_leg := 1.0            # +1 inbound attack leg, -1 outbound flip-and-burn leg
var _slash_timer := 0.0
var _corkscrew_phase := 0.0

# Staggered update timers (seeded deterministically in _init)
var _ev_timer := 0.0
var _tc_timer := 0.0
var _hemi_timer := 0.0

# Pre-allocated zero-allocation NN I/O buffers
var _ev_in := PackedFloat32Array()
var _ev_out := PackedFloat32Array()
var _tc_in := PackedFloat32Array()
var _tc_out := PackedFloat32Array()

# Cached threat & hull orientation state
var _shooter: Ship = null
var _shooter_dist := INF
var _shooter_muzzle := 9500.0
var _torp_dir_world := Vector3.ZERO
var _min_torp_eta := INF
var _pdc_best_xy := Vector2.ZERO     # ship-local XY direction of densest intact PDCs
var _dmg_armor_xy := Vector2.ZERO    # ship-local XY direction of most damaged armor/joints
var _turret_best_xy := Vector2.ZERO  # ship-local XY direction of intact railgun turrets
var _desired_up := Vector3.UP

# Cached decoded NN outputs
var _jink_local := Vector3.ZERO
var _jink_amp := 0.0
var _g_limit_scale := 0.5
var _def_roll_pref := 0.0

var _range_aggr := 0.0
var _fire_commit := 0.55
var _flank_intensity := 0.4
var _emcon_disc := 0.0

var _emcon_active := false
var _enemy_near := false
var _max_tox := 0.0
var _low_g_repair := false


func _init(p_ship: Ship) -> void:
	ship = p_ship
	_evasion_net = AIWeights.build_evasion_net()
	_tactical_net = AIWeights.build_tactical_net()
	_ev_in.resize(16)
	_ev_in.fill(0.0)
	_ev_out.resize(5)
	_ev_out.fill(0.0)
	_tc_in.resize(16)
	_tc_in.fill(0.0)
	_tc_out.resize(4)
	_tc_out.fill(0.0)

	_orbit_sign = 1.0 if randf() < 0.5 else -1.0
	_rail_phase = randf() * TAU
	_corkscrew_phase = randf() * TAU
	_ev_timer = randf() * EVASION_PERIOD
	_tc_timer = randf() * TACTICAL_PERIOD
	_hemi_timer = randf() * HEMISPHERE_PERIOD
	_desired_up = ship.global_basis.y


func supports_extended_orders() -> bool:
	return true


func update(dt: float) -> void:
	if ship.is_out():
		return

	_select_target()
	var tgt := ship.target
	var otype := _order_type()

	# Refresh hull damage, intact PDC hemispheres, and crew/repair state periodically (4 Hz).
	_hemi_timer -= dt
	if _hemi_timer <= 0.0:
		_hemi_timer += HEMISPHERE_PERIOD
		_update_hemispheres()
		_enemy_near = ship.battle.index.enemy_within(ship.faction_id, ship.position, 90000.0)
		_max_tox = _max_crew_toxicity()
		_low_g_repair = _needs_low_g_repair()

	# Refresh neural tactical posture (4 Hz).
	_tc_timer -= dt
	if _tc_timer <= 0.0:
		_tc_timer += TACTICAL_PERIOD
		_eval_tactical_net(tgt, otype)

	# Determine EMCON dark-drift state (order.emcon OR stealth ship tactical_net discipline).
	_emcon_active = _should_hold_emcon(tgt, otype)
	# Stealth vessels in EMCON hold offensive PDC fire so they don't break stealth.
	ship.pdc_offensive = not _emcon_active

	# Refresh local railgun/torpedo threat geometry and neural evasion policy (~15 Hz).
	_ev_timer -= dt
	var t_flight := clampf(_shooter_dist / maxf(_shooter_muzzle, 8000.0), 0.8, 5.5) if _shooter != null else 3.0
	_rail_phase = fmod(_rail_phase + TAU * dt / maxf(1.0, t_flight * 1.6), TAU)
	_corkscrew_phase = fmod(_corkscrew_phase + dt * (1.15 if ship.role == "strike" else 0.55), TAU)
	if _ev_timer <= 0.0 or (ship.incoming > 0 and _min_torp_eta < 4.5 and _ev_timer < EVASION_PERIOD * 0.5):
		_ev_timer = EVASION_PERIOD
		_scan_local_threats()
		_eval_evasion_net()

	# Crew-aware juice & g-load limit calculation.
	var g_limit := _compute_crew_aware_g_limit()

	# Defensive roll orientation: align intact PDCs toward torpedoes or healthy armor toward shooter.
	var want_up := _compute_defensive_up(dt, tgt, otype)

	# Compute movement goal for all classic + extended orders.
	var move := _movement_goal(dt, otype, tgt)
	var tpos: Vector3 = move.pos
	var tvel: Vector3 = move.vel
	var max_speed: float = move.speed
	var urgency: float = move.get("urgency", 1.0)
	var is_slash: bool = move.get("slash", false)

	# Gunnery lead solution for keel railguns (suppressed while holding dark EMCON).
	var gun_face := Vector3.ZERO
	var keel := _keel_gun()
	if not _emcon_active and tgt != null and keel != null and keel.charge > (0.72 if _fire_commit > 0.6 else 0.82) and keel.operational():
		var mp := keel.muzzle_world()
		var dist := mp.distance_to(tgt.aim_point())
		if dist < keel.max_range:
			var lead := Ballistics.lead_dir(mp, ship.velocity, tgt.aim_point(), tgt.velocity, tgt.accel, keel.muzzle_speed)
			if lead != Vector3.ZERO:
				gun_face = lead

	# Flight execution: EMCON ballistic drift vs high-g slash vs keel-gun aim vs standard fly_to.
	if _emcon_active:
		var stealth_g := minf(g_limit, 2.5)
		Pilot.drift_to(ship, tpos, tvel, max_speed, stealth_g, gun_face, want_up)
	elif is_slash:
		Pilot.slash_to(ship, tgt.position if tgt != null else tpos, tvel, tpos, max_speed, g_limit, gun_face, want_up)
	else:
		var aim_cone := lerpf(0.65, 1.05, _fire_commit)
		var gun_mode := gun_face != Vector3.ZERO and (urgency < lerpf(0.85, 0.96, _fire_commit) or ship.forward().angle_to(gun_face) < aim_cone)
		if gun_mode:
			var r := tpos - ship.position
			var dv := (r.normalized() * minf(max_speed, r.length() * 0.025) - (ship.velocity - tvel)) + Pilot.avoidance(ship)
			Pilot.burn_toward(ship, dv.limit_length(ship.rcs_accel * 2.0), 0.0, gun_face, want_up)
			ship.ctl_face = gun_face
			ship.ctl_steer = true
		else:
			Pilot.fly_to(ship, tpos, tvel, max_speed, g_limit, 360.0, gun_face, want_up)

	# Coast-only turrets cannot traverse while the Epstein drive is lit.
	if otype != "withdraw" and _turret_needs_coast() and _min_torp_eta > 4.5:
		ship.ctl_burn_g = 0.0

	# Apply neural phase-locked 3D evasive jinking & micro-burn modulation.
	_apply_neural_evasion(gun_face)

	# Fire railguns with neural patience/commitment threshold & EMCON gating.
	_gunnery(gun_face)


# --- Order & Target Helpers -------------------------------------------------

func _order_type() -> String:
	return String(order.get("maneuver", order.get("type", "formation")))


func _order_aggression() -> float:
	if order.has("aggression"):
		return clampf(float(order["aggression"]), 0.0, 1.0)
	match String(order.get("play", "")):
		"wolfpack", "brawl":
			return 0.88
		"pincer":
			return 0.72
		"ambush":
			return 0.65
		"standoff", "phalanx":
			return 0.30
		"withdraw_screen":
			return 0.20
	match _order_type():
		"slash", "pincer":
			return 0.78
		"kite", "standoff", "screen", "cover", "withdraw":
			return 0.32
	return 0.52


func _should_hold_emcon(tgt: Ship, otype: String) -> bool:
	if ship.stealth_range <= 0.0 and not bool(order.get("emcon", false)):
		return false
	if not ship.hidden:
		return false
	if ship.incoming > 0 and _min_torp_eta < 8.0:
		return false
	var dist := ship.position.distance_to(tgt.position) if tgt != null else INF
	var release_r := maxf(ship.stealth_range * 1.05, 9500.0)
	if otype == "ambush":
		release_r = maxf(float(order.get("range", ship.stealth_range * 1.05)), ship.stealth_range * 0.92)
	if dist <= release_r:
		return false
	if bool(order.get("emcon", false)):
		return true
	return _emcon_disc > 0.56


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


# --- Local Threat & Hull Hemisphere Sensing ---------------------------------

func _scan_local_threats() -> void:
	_shooter = null
	_shooter_dist = INF
	_shooter_muzzle = 9500.0
	var pos := ship.position
	for s in ship.battle.index.enemies_of(ship.faction_id):
		var o: Ship = s
		if o.railguns.is_empty():
			continue
		var d2 := o.position.distance_squared_to(pos)
		if d2 < _shooter_dist * _shooter_dist:
			# Verify at least one operational railgun on this enemy.
			var has_op := false
			var mz := 9500.0
			for r in o.railguns:
				if r.operational():
					has_op = true
					mz = maxf(mz, r.muzzle_speed)
			if has_op:
				_shooter = o
				_shooter_dist = sqrt(d2)
				_shooter_muzzle = mz

	# Dominant incoming torpedo wave direction & minimum impact ETA.
	_min_torp_eta = INF
	var tw := Vector3.ZERO
	for th in ship.threats:
		var tp: Torpedo = th[1]
		if not tp.alive:
			continue
		var rel := tp.position - pos
		var d := rel.length()
		if d < 1.0:
			continue
		var rv := tp.velocity - ship.velocity
		var closing := maxf(-rv.dot(rel / d), 100.0)
		var eta := d / closing
		var w := (2.0 if tp.target == ship else 0.7) / maxf(eta, 0.8)
		tw += (rel / d) * w
		if tp.target == ship and eta < _min_torp_eta:
			_min_torp_eta = eta
	_torp_dir_world = tw.normalized() if tw.length_squared() > 1e-6 else Vector3.ZERO


func _update_hemispheres() -> void:
	# 1. Intact PDC hemisphere vector in ship-local XY plane (roll axis is -Z).
	var pdc_v := Vector2.ZERO
	for p in ship.pdcs:
		if p.module.functional() and p.ammo > 0:
			var eff := p.module.efficiency()
			pdc_v.x += p.normal.x * eff
			pdc_v.y += p.normal.y * eff
	_pdc_best_xy = pdc_v.normalized() if pdc_v.length_squared() > 0.04 else Vector2.ZERO

	# 2. Damaged armor boxes + weakened structural joints in ship-local XY plane.
	var dmg_v := Vector2.ZERO
	var inv_armor := 1.0 / maxf(ship.armor, 1.0)
	for i in ship.hull_boxes.size():
		var wear := ship.armor_wear[i] * inv_armor
		if wear > 0.08:
			var c := ship.hull_boxes[i].get_center()
			var xy := Vector2(c.x, c.y)
			if xy.length_squared() > 0.25:
				dmg_v += xy.normalized() * wear
	if ship.structure != null:
		for j in ship.structure.joints:
			var loss := 1.0 - j.frac()
			if loss > 0.15:
				var jc := j.region.get_center()
				var jxy := Vector2(jc.x, jc.y)
				if jxy.length_squared() > 0.25:
					dmg_v += jxy.normalized() * (loss * 2.5)
	_dmg_armor_xy = dmg_v.normalized() if dmg_v.length_squared() > 0.04 else Vector2.ZERO

	# 3. Intact railgun turret hemisphere (helps capital ships roll surviving dorsal/ventral turret onto target).
	var tur_v := Vector2.ZERO
	for r in ship.railguns:
		if r.kind == "turret" and r.operational():
			var eff := r.module.efficiency()
			tur_v.x += r.normal.x * eff
			tur_v.y += r.normal.y * eff
	_turret_best_xy = tur_v.normalized() if tur_v.length_squared() > 0.04 else Vector2.ZERO


# --- Neural Network Inference (Zero Allocation) -----------------------------

func _max_crew_toxicity() -> float:
	var mx := 0.0
	for c in ship.crew:
		if not c.dead():
			mx = maxf(mx, c.toxicity)
	return mx


func _eval_evasion_net() -> void:
	var inv := ship.global_basis.inverse()
	var has_sh := _shooter != null and _shooter_dist < 50000.0
	var s_local := inv * ((_shooter.position - ship.position) / maxf(_shooter_dist, 1.0)) if has_sh else Vector3.ZERO
	var has_torp := _torp_dir_world != Vector3.ZERO and (ship.incoming > 0 or not ship.threats.is_empty())
	var t_local := inv * _torp_dir_world if has_torp else Vector3.ZERO
	var rcs_eff := (ship.module_eff("rcs_fore") + ship.module_eff("rcs_aft")) * 0.5
	var drive_rcs := clampf(0.5 * ship.drive_capability() + 0.5 * rcs_eff, 0.0, 1.0)
	var rel_spd := 0.0
	if has_sh:
		rel_spd = (ship.velocity - _shooter.velocity).length()
	elif ship.target != null:
		rel_spd = (ship.velocity - ship.target.velocity).length()
	var agility := clampf(1.0 - ship.length / 500.0, 0.05, 1.0)

	_ev_in[0] = NeuralNet.prox_norm(_shooter_dist, 50000.0) if has_sh else 0.0
	_ev_in[1] = NeuralNet.safe_clamp(s_local.x, -1.0, 1.0)
	_ev_in[2] = NeuralNet.safe_clamp(s_local.y, -1.0, 1.0)
	_ev_in[3] = NeuralNet.safe_clamp(s_local.z, -1.0, 1.0)
	_ev_in[4] = sin(_rail_phase) if has_sh else 0.0
	_ev_in[5] = cos(_rail_phase) if has_sh else 0.0
	_ev_in[6] = NeuralNet.safe_norm(float(ship.incoming), 6.0, 0.0, 1.0)
	_ev_in[7] = NeuralNet.prox_norm(_min_torp_eta, 20.0) if ship.incoming > 0 else 0.0
	_ev_in[8] = NeuralNet.safe_clamp(t_local.x, -1.0, 1.0)
	_ev_in[9] = NeuralNet.safe_clamp(t_local.y, -1.0, 1.0)
	_ev_in[10] = NeuralNet.safe_norm(ship.max_g_stress, 8.0, 0.0, 1.5)
	_ev_in[11] = NeuralNet.safe_clamp(_max_tox, 0.0, 1.0)
	_ev_in[12] = NeuralNet.safe_clamp(ship.condition(), 0.0, 1.0)
	_ev_in[13] = drive_rcs
	_ev_in[14] = NeuralNet.safe_norm(rel_spd, 2000.0, 0.0, 1.5)
	_ev_in[15] = agility

	_evasion_net.forward_into(_ev_in, _ev_out)
	var jv := Vector3(_ev_out[0], _ev_out[1], 0.0)
	if jv.length_squared() > 1.0:
		jv = jv.normalized()
	_jink_local = jv
	_jink_amp = NeuralNet.unit(_ev_out[2])
	_g_limit_scale = NeuralNet.unit(_ev_out[3])
	_def_roll_pref = NeuralNet.safe_clamp(_ev_out[4], -1.0, 1.0)


func _eval_tactical_net(tgt: Ship, _otype: String) -> void:
	var own_max_rail := 0.0
	var max_charge := 0.0
	for r in ship.railguns:
		if r.operational():
			own_max_rail = maxf(own_max_rail, r.max_range)
			max_charge = maxf(max_charge, r.charge)

	var dist := 40000.0
	var closing := 0.0
	var t_cond := 0.8
	var t_pdc := 0.5
	var t_size := 0.5
	if tgt != null and not tgt.gone():
		var rel := tgt.position - ship.position
		dist = rel.length()
		if dist > 1.0:
			closing = -(tgt.velocity - ship.velocity).dot(rel / dist)
		t_cond = tgt.condition()
		t_pdc = float(tgt.functional_pdc_count()) / 16.0
		t_size = clampf(tgt.length / 500.0, 0.05, 1.0)

	# Local numerical balance within 35 km.
	var local_f := 0.0
	var local_e := 0.0
	var r2 := 35000.0 * 35000.0
	for s in ship.battle.index.live[ship.faction_id]:
		var o: Ship = s
		if o.position.distance_squared_to(ship.position) < r2:
			local_f += 1.0
	for s in ship.battle.index.enemies_of(ship.faction_id):
		var o: Ship = s
		if o.position.distance_squared_to(ship.position) < r2:
			local_e += 1.0
	var force_ratio := (local_f - local_e) / maxf(local_f + local_e, 1.0)

	_tc_in[0] = 1.0 if ship.role == "strike" else 0.0
	_tc_in[1] = 1.0 if ship.role == "capital" else 0.0
	_tc_in[2] = NeuralNet.safe_clamp(ship.condition(), 0.0, 1.0)
	_tc_in[3] = NeuralNet.safe_norm(float(ship.torpedoes_left), maxf(float(ship.torpedoes_max), 1.0), 0.0, 1.0)
	_tc_in[4] = NeuralNet.safe_clamp(max_charge, 0.0, 1.0)
	_tc_in[5] = NeuralNet.safe_norm(own_max_rail, 55000.0, 0.0, 1.0)
	_tc_in[6] = NeuralNet.safe_norm(dist, 50000.0, 0.0, 1.5)
	_tc_in[7] = NeuralNet.safe_norm(closing, 1500.0, -1.0, 1.0)
	_tc_in[8] = NeuralNet.safe_clamp(t_cond, 0.0, 1.0)
	_tc_in[9] = NeuralNet.safe_clamp(t_pdc, 0.0, 1.5)
	_tc_in[10] = NeuralNet.safe_clamp(force_ratio, -1.0, 1.0)
	_tc_in[11] = NeuralNet.safe_norm(ship.stealth_range, 15000.0, 0.0, 1.0)
	_tc_in[12] = 1.0 if ship.hidden else 0.0
	_tc_in[13] = _order_aggression()
	_tc_in[14] = NeuralNet.safe_norm(float(ship.functional_pdc_count()), maxf(float(ship.pdcs.size()), 1.0), 0.0, 1.0)
	_tc_in[15] = t_size

	_tactical_net.forward_into(_tc_in, _tc_out)
	_range_aggr = NeuralNet.safe_clamp(_tc_out[0], -1.0, 1.0)
	_fire_commit = NeuralNet.unit(_tc_out[1])
	_flank_intensity = NeuralNet.unit(_tc_out[2])
	_emcon_disc = NeuralNet.unit(_tc_out[3])


# --- Crew-Aware Flying & Defensive Roll Orientation -------------------------

func _needs_low_g_repair() -> bool:
	if ship.reactor_scrammed:
		return true
	if ship.mod.has("drive"):
		var dm: ShipModule = ship.mod["drive"]
		if not dm.functional() and dm.recoverable():
			return true
	if ship.structure != null:
		for j in ship.structure.joints:
			if j.needs_repair() and j.frac() < 0.28:
				return true
	# Optional integration with CrewSystem (from crew-sim branch when merged):
	var csys: Variant = ship.get("crew_sys")
	if csys != null and csys.has_method("bleeding_count"):
		if csys.bleeding_count() > 0 or (csys.has_method("unbuckled_count") and csys.unbuckled_count() > 0):
			return true
	return false


func _compute_crew_aware_g_limit() -> float:
	var tox := _max_tox
	var urgent_torp := ship.incoming > 0 and _min_torp_eta < 6.0
	# Use juice in combat, but flush toxicity when safe or critically toxic without immediate torps.
	ship.juice = _enemy_near and (urgent_torp or tox < 0.84) and not _emcon_active

	var max_allowed := minf(ship.def.max_g, 9.0 if ship.juice else 3.2)
	var g_limit := lerpf(2.4, max_allowed, _g_limit_scale)
	# Hard ceiling when not juiced.
	if not ship.juice:
		g_limit = minf(g_limit, 3.2)

	# Respect crew g-stress & juice toxicity to prevent pilot g-LOC blackouts.
	if ship.max_g_stress > 6.4 and not urgent_torp:
		g_limit = minf(g_limit, 2.4)
	elif ship.max_g_stress > 4.6:
		g_limit = minf(g_limit, 3.2 if not urgent_torp else 5.0)
	elif tox > 0.72 and not urgent_torp:
		g_limit = minf(g_limit, 4.5)

	# Drop below 3.0g briefly so engineers can restart a scrammed reactor, brace
	# a critically weakened joint, or stabilize wounded/unbuckled crew (unless a
	# torpedo is seconds from impact).
	if not urgent_torp and (_low_g_repair or ship.reactor_scrammed):
		g_limit = minf(g_limit, 2.8)

	return clampf(g_limit, 1.5, ship.def.max_g)


## Computes desired world `ctl_up` vector so the ship actively rolls:
## - Intact PDC hemisphere toward incoming torpedoes / fleet threat_axis
## - Healthy armor (away from worn hull boxes & weakened structural joints) toward railgun shooter
## - Intact dorsal/ventral railgun turret onto target when one turret is knocked out
func _compute_defensive_up(dt: float, tgt: Ship, otype: String) -> Vector3:
	var fwd := ship.forward()
	var cur_up := ship.global_basis.y
	var target_world := Vector3.ZERO
	var local_align_xy := Vector2.ZERO
	var strength := 0.0

	# Priority 1: Incoming torpedo wave or screening threat_axis -> face intact PDC hemisphere!
	var torp_vec := _torp_dir_world
	if torp_vec == Vector3.ZERO and (otype == "screen" or otype == "cover"):
		var ta: Vector3 = order.get("threat_axis", Vector3.ZERO)
		if ta.length_squared() > 0.01:
			torp_vec = ta.normalized()

	if torp_vec != Vector3.ZERO and _pdc_best_xy != Vector2.ZERO and (_def_roll_pref > 0.08 or _min_torp_eta < 12.0):
		target_world = torp_vec
		local_align_xy = _pdc_best_xy
		strength = clampf(maxf(_def_roll_pref, 0.65 if _min_torp_eta < 12.0 else 0.0), 0.25, 1.0)
	# Priority 2: Damaged armor / weakened structural joints -> roll damaged side AWAY from shooter!
	elif _shooter != null and _shooter_dist < 45000.0 and _dmg_armor_xy != Vector2.ZERO and (_def_roll_pref < -0.05 or ship.condition() < 0.75):
		target_world = (_shooter.position - ship.position).normalized()
		local_align_xy = -_dmg_armor_xy
		strength = clampf(maxf(-_def_roll_pref, 0.5), 0.25, 1.0)
	# Priority 3: Asymmetric surviving railgun turret -> roll intact turret toward target.
	elif tgt != null and _turret_best_xy != Vector2.ZERO:
		target_world = (tgt.position - ship.position).normalized()
		local_align_xy = _turret_best_xy
		strength = 0.55

	if strength <= 0.0 or target_world == Vector3.ZERO:
		_desired_up = cur_up
		return cur_up

	# Project target direction onto the plane perpendicular to ship forward (-Z).
	var proj := target_world - fwd * target_world.dot(fwd)
	if proj.length_squared() < 1e-4:
		_desired_up = cur_up
		return cur_up
	var t_dir := proj.normalized()
	# We want ship's local XY vector `local_align_xy = (lx, ly)` to point along `t_dir`.
	# Local +X = right, +Y = up, fwd = -Z; rotating t_dir by -atan2(lx, ly) around fwd aligns +Y.
	var ang := -atan2(local_align_xy.x, local_align_xy.y)
	var ideal_up := t_dir.rotated(fwd, ang).normalized()
	var cur_proj := _desired_up - fwd * _desired_up.dot(fwd)
	cur_proj = cur_proj.normalized() if cur_proj.length_squared() > 1e-4 else cur_up
	var roll_diff := cur_proj.signed_angle_to(ideal_up, fwd)
	var max_step := dt * (2.5 + 3.0 * strength)
	_desired_up = cur_proj.rotated(fwd, clampf(roll_diff, -max_step, max_step)).normalized()
	return _desired_up


# --- Movement Archetypes (Classic + Extended Fleet Orders) ------------------

func _movement_goal(dt := 0.0, otype := "", tgt: Ship = null) -> Dictionary:
	if otype == "":
		otype = _order_type()
	if tgt == null:
		tgt = order.get("target")
		if tgt == null or tgt.gone():
			tgt = ship.target
	var fc := commander
	var axis := fc.axis if fc else -ship.global_basis.z
	var fr := fc.frame() if fc else ship.global_basis
	var spd_override: float = float(order.get("speed", 0.0))

	# Neural range modulation: range_aggr > 0 presses closer, < 0 pulls out to standoff.
	var range_mult := clampf(1.0 - 0.28 * _range_aggr, 0.65, 1.38)
	var out := {"pos": ship.position, "vel": ship.velocity, "speed": 0.0, "urgency": 0.0, "slash": false}

	match otype:
		"formation":
			var anchor: Ship = order.get("anchor")
			if anchor == null or anchor.is_out() or anchor == ship:
				out = {"pos": ship.position + axis * 5000.0, "vel": ship.velocity, "speed": 320.0, "urgency": 1.0, "slash": false}
			else:
				var off: Vector3 = order.get("offset", Vector3.ZERO)
				out = {"pos": anchor.position + fr * off, "vel": anchor.velocity, "speed": 950.0, "urgency": 1.0, "slash": false}

		"advance":
			var rng := float(order.get("range", 25000.0)) * range_mult
			var goal: Vector3 = (fc.enemy_center if fc else ship.position + axis * 30000.0) - axis * rng
			var v_e: Vector3 = fc.enemy_velocity if fc else Vector3.ZERO
			out = {"pos": goal, "vel": v_e, "speed": float(order.get("speed", 520.0)), "urgency": 1.0, "slash": false}

		"standoff":
			if tgt == null:
				return out
			var rng: float = float(order.get("range", 18000.0)) * range_mult
			var away := (ship.position - tgt.position)
			var d := away.length()
			away = away / maxf(d, 1.0)
			var lateral := away.cross(fc.up() if fc else Vector3.UP)
			lateral = (lateral.normalized() if lateral.length_squared() > 1e-4 else fr.x) * _orbit_sign
			var lat_w := lerpf(0.22, 0.55, _flank_intensity)
			var goal := tgt.position + (away + lateral * lat_w).normalized() * rng
			var urg := clampf(absf(d - rng) / maxf(rng * 0.45, 1000.0), 0.0, 1.0)
			out = {"pos": goal, "vel": fc.enemy_velocity if fc else tgt.velocity, "speed": 720.0, "urgency": urg, "slash": false}

		"kite":
			if tgt == null:
				return out
			# Active standoff kiting: holds outside enemy reach, slips smoothly back when pressed.
			var base_rng: float = float(order.get("range", 24000.0)) * clampf(1.0 - 0.18 * _range_aggr, 0.82, 1.35)
			var away := ship.position - tgt.position
			var d := away.length()
			away = away / maxf(d, 1.0)
			var side_hint: Vector3 = order.get("side", Vector3.ZERO)
			var lat := side_hint if side_hint.length_squared() > 0.01 else away.cross(fc.up() if fc else Vector3.UP)
			lat = (lat.normalized() if lat.length_squared() > 1e-4 else fr.x) * _orbit_sign
			var pressed := clampf((base_rng - d) / maxf(base_rng * 0.35, 1000.0), 0.0, 1.0)
			var goal := tgt.position + (away * (1.0 + 0.6 * pressed) + lat * 0.38).normalized() * base_rng
			var urg := clampf(maxf(pressed * 1.1, absf(d - base_rng) / maxf(base_rng * 0.5, 1000.0)), 0.0, 1.0)
			out = {"pos": goal, "vel": fc.enemy_velocity if fc else tgt.velocity, "speed": 900.0, "urgency": urg, "slash": false}

		"screen":
			var p: Ship = order.get("protect")
			if p == null or p.is_out():
				return out
			var off: Vector3 = order.get("offset", Vector3(0, 0, -2500))
			var goal := p.position + fr * off
			# Dynamically shift screen toward live threat_axis or torpedoes threatening `p`.
			var ta: Vector3 = order.get("threat_axis", Vector3.ZERO)
			if ta.length_squared() > 0.01:
				var slot_d := clampf(off.length(), 1500.0, 4000.0)
				var ta_goal := p.position + ta.normalized() * slot_d
				goal = goal.lerp(ta_goal, 0.45)
			var d := ship.position.distance_to(goal)
			out = {"pos": goal, "vel": p.velocity, "speed": 900.0, "urgency": clampf(d / 2800.0, 0.0, 1.0), "slash": false}

		"cover":
			# Rescue / covering withdrawal: interpose squarely between `protect` and primary threat!
			var p: Ship = order.get("protect")
			if p == null or p.is_out():
				return out
			var ta: Vector3 = order.get("threat_axis", Vector3.ZERO)
			if ta.length_squared() < 0.01:
				if tgt != null:
					ta = (tgt.position - p.position).normalized()
				else:
					ta = axis
			else:
				ta = ta.normalized()
			var stand := clampf(float(order.get("range", 1450.0)), 900.0, 3200.0)
			var off: Vector3 = order.get("offset", Vector3.ZERO)
			var goal := p.position + ta * stand + (fr * off * 0.25 if off != Vector3.ZERO else Vector3.ZERO)
			var d := ship.position.distance_to(goal)
			out = {"pos": goal, "vel": p.velocity, "speed": 1150.0, "urgency": clampf(d / 2200.0, 0.0, 1.0), "slash": false}

		"flank":
			if tgt == null:
				return out
			var side: Vector3 = order.get("side", fr.x * _orbit_sign)
			if side.length_squared() < 0.01:
				side = fr.x * _orbit_sign
			var rng: float = float(order.get("range", 7000.0)) * range_mult
			# Add dynamic 3D corkscrew vertical weave for strike craft flanking!
			var weave := Vector3.ZERO
			if ship.role == "strike":
				var up_w := side.cross(axis)
				up_w = up_w.normalized() if up_w.length_squared() > 1e-4 else fr.y
				weave = up_w * sin(_corkscrew_phase) * (rng * 0.22 * _flank_intensity)
			var goal := tgt.position + side.normalized() * rng + weave
			var d := ship.position.distance_to(goal)
			var spd := lerpf(1100.0, 1750.0, _flank_intensity)
			out = {"pos": goal, "vel": tgt.velocity, "speed": spd, "urgency": clampf(d / maxf(rng * 1.1, 1000.0), 0.0, 1.0), "slash": false}

		"pincer":
			if tgt == null:
				return out
			# 3D Hammer & Anvil pincer: swing wide along 3D `side` first, then close onto target's flank/stern!
			var side: Vector3 = order.get("side", fr.x * _orbit_sign)
			side = side.normalized() if side.length_squared() > 0.01 else fr.x * _orbit_sign
			var rng: float = float(order.get("range", 7500.0)) * range_mult
			var to_ship := (ship.position - tgt.position).normalized()
			var flank_align := to_ship.dot(side)
			var goal: Vector3
			if flank_align < 0.35:
				# Arc wide to reach the 3D pincer bearing before collapsing inward.
				goal = tgt.position + side * (rng * 1.45)
			else:
				# In position on the flank: tighten pincer onto target's vulnerable flank/drive pods.
				var stern := -tgt.forward()
				var anvil_dir := (side * 0.72 + stern * 0.28).normalized()
				goal = tgt.position + anvil_dir * rng
			var d := ship.position.distance_to(goal)
			var spd := lerpf(1250.0, 1850.0, _flank_intensity)
			out = {"pos": goal, "vel": tgt.velocity, "speed": spd, "urgency": clampf(d / maxf(rng * 1.2, 1200.0), 0.0, 1.0), "slash": false}

		"ambush":
			if tgt == null:
				return out
			var side: Vector3 = order.get("side", fr.x * _orbit_sign)
			side = side.normalized() if side.length_squared() > 0.01 else fr.x * _orbit_sign
			var rng: float = float(order.get("range", maxf(ship.stealth_range * 0.95, 6500.0)))
			var goal: Vector3
			var spd: float
			if _emcon_active:
				# Drift silently on an off-axis ballistic intercept toward ambush staging point.
				goal = tgt.position + side * (rng * 0.85)
				spd = 850.0
			else:
				# Ambush sprung! Close fast into slashing/spine-gun kill range.
				goal = tgt.position + side * (rng * 0.58 * range_mult)
				spd = 1650.0
			var d := ship.position.distance_to(goal)
			out = {"pos": goal, "vel": tgt.velocity, "speed": spd, "urgency": clampf(d / maxf(rng, 1000.0), 0.0, 1.0), "slash": not _emcon_active and ship.role == "strike"}

		"slash":
			if tgt == null:
				return out
			# High-g Expanse slashing run with corkscrew approach & flip-and-burn reversal!
			var side: Vector3 = order.get("side", fr.x * _orbit_sign)
			side = side.normalized() if side.length_squared() > 0.01 else fr.x * _orbit_sign
			var rng: float = float(order.get("range", 5500.0)) * range_mult
			var pass_axis := side.cross(fc.up() if fc else Vector3.UP)
			pass_axis = pass_axis.normalized() if pass_axis.length_squared() > 1e-4 else axis
			var cork_up := side.cross(pass_axis).normalized()
			var rel_pos := ship.position - tgt.position
			var along := rel_pos.dot(pass_axis)
			var dist_t := rel_pos.length()
			if dt > 0.0:
				_slash_timer -= dt
				# Flip attack leg once we blast well past the target or timer expires.
				if _slash_timer <= 0.0 and ((_slash_leg > 0.0 and along > rng * 1.15) or (_slash_leg < 0.0 and along < -rng * 1.15)):
					_slash_leg = -_slash_leg
					_slash_timer = 4.0
			var cork := (side * cos(_corkscrew_phase) + cork_up * sin(_corkscrew_phase)) * (rng * 0.45 * _flank_intensity)
			var pass_pt := tgt.position + side * (rng * 0.65) + pass_axis * (_slash_leg * rng * 1.65) + cork
			var spd := lerpf(1350.0, 2100.0, _flank_intensity)
			out = {
				"pos": pass_pt,
				"vel": tgt.velocity,
				"speed": spd,
				"urgency": clampf(dist_t / maxf(rng * 1.4, 1200.0), 0.0, 1.0),
				"slash": true,
			}

		"withdraw":
			var fs: Ship = fc.flagship if fc else null
			if fs == null or fs == ship or fs.is_out():
				out = {"pos": ship.position - axis * 3000.0, "vel": fc.own_velocity if fc else Vector3.ZERO, "speed": 260.0, "urgency": 1.0, "slash": false}
			else:
				out = {"pos": fs.position - axis * 12000.0, "vel": fs.velocity, "speed": 700.0, "urgency": 1.0, "slash": false}

	# Apply optional speed override from fleet order.
	if spd_override > 10.0:
		out["speed"] = spd_override

	# 2-ship hunter-killer wingman cohesion & cross-cover!
	var wing: Ship = order.get("wingman")
	if wing != null and not wing.is_out() and wing != ship:
		var wrole: String = String(order.get("wing_role", ""))
		var is_wingman := wrole == "wingman" or (wrole == "" and ship.ship_name > wing.ship_name)
		var woff: Vector3 = order.get("wing_offset", Vector3(680.0 * _orbit_sign, 180.0, 220.0))
		var sep := ship.position.distance_to(wing.position)
		if is_wingman:
			var wing_slot := wing.position + fr * woff
			var blend := clampf((sep - 550.0) / 2800.0, 0.18, 0.65)
			out["pos"] = (out["pos"] as Vector3).lerp(wing_slot, blend)
		elif sep > 3200.0:
			# Leader eases slightly toward lagging wingman so the pair stays inside mutual PDC range.
			out["pos"] = (out["pos"] as Vector3).lerp(wing.position, 0.18)

	return out


# --- Neural Phase-Locked Evasion & Micro-Burn Modulation --------------------

func _apply_neural_evasion(gun_face: Vector3) -> void:
	if _emcon_active:
		return
	if _shooter == null or _shooter_dist > 52000.0:
		if ship.incoming <= 0:
			return
	# Massive capitals don't waste RCS jitter, though mid-sized escorts and strike craft jink actively.
	var size_scale := clampf((340.0 - ship.length) / 240.0, 0.0, 1.0)
	if size_scale <= 0.02:
		return
	var amp := _jink_amp * size_scale
	# Dampen jink slightly right as our own keel gun is about to squeeze off a shot.
	if gun_face != Vector3.ZERO and ship.forward().angle_to(gun_face) < 0.06:
		amp *= 0.35
	if amp < 0.05:
		return

	var jink := _jink_local * amp
	# Combine lateral/vertical neural jink with subtle longitudinal RCS cadence to
	# defeat Ballistics.lead_dir's constant-acceleration quadratic prediction.
	if ship.length < 160.0 and _shooter != null and _shooter_dist < 42000.0:
		jink.z = sin(_rail_phase * 1.5) * 0.35 * amp
	ship.ctl_rcs = (ship.ctl_rcs + jink).limit_length(1.0)

	# Agile strike/escort ships modulate main-drive micro-burn slightly out of phase
	# with incoming railgun flight time when already burning (breaks quadratic lead!).
	if ship.ctl_burn_g > 0.8 and ship.length < 160.0 and _shooter != null and _shooter_dist < 38000.0:
		var pulse := 1.0 + 0.28 * cos(_rail_phase) * amp
		ship.ctl_burn_g = clampf(ship.ctl_burn_g * pulse, 0.0, ship.def.max_g)


# --- Gunnery with Neural Patience & EMCON Discipline ------------------------

func _gunnery(_keel_face: Vector3) -> void:
	for r in ship.railguns:
		var t := ship.target
		if r.kind == "turret":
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
		if _emcon_active:
			_dbg("emcon")
			continue
		if not r.ready_to_fire():
			_dbg("not_ready")
			continue
		if dist > r.max_range:
			_dbg("range")
			continue
		# Neural lead-patience: patient at long range vs small agile targets,
		# eager snap-fire at close range or against massive capitals.
		var base_tol := maxf(atan2(t.radius * 0.35, dist), 0.0006)
		var tol := base_tol * lerpf(0.65, 1.35, _fire_commit)
		if r.aim_error(lead) >= tol:
			_dbg("aim")
			continue
		if not _line_clear(mp, t):
			_dbg("blocked")
			continue
		_dbg("fired" if r.fire(lead) else "masked")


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
