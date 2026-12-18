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

const EVASION_URGENT_PERIOD := 0.066 # 15 Hz under imminent torpedo (<4.5s)
const EVASION_CLOSE_PERIOD := 0.10   # 10 Hz under close railgun (<22 km) or torpedo threat
const EVASION_MID_PERIOD := 0.15     # ~6.7 Hz under medium/long-range railgun threat
const EVASION_CAP_PERIOD := 0.25     # 4 Hz for massive non-jinking capitals (g-limit + roll pref)
const EVASION_IDLE_PERIOD := 0.20    # 5 Hz when out of railgun/torpedo threat
const SHOOTER_SCAN_PERIOD := 0.30    # ~3.3 Hz full armed-enemy scan (O(1) dist update between scans)
const TACTICAL_PERIOD := 0.40        # 2.5 Hz neural tactical posture inference (staggered)
const HEMISPHERE_PERIOD := 0.35      # ~3 Hz crew/repair/perf check (hull scan damage-gated)
const HEMI_FORCE_PERIOD := 2.0       # periodic refresh for repairs / PDC ammo
const MOVE_GOAL_PERIOD := 0.05       # 20 Hz exact waypoint + 60 Hz dead-reckoned velocity tracking
const ROLL_PERIOD := 0.08            # 12.5 Hz defensive roll target (Ship._update_rotation tracks at 60 Hz)
const AVOID_PERIOD := 0.10           # 10 Hz when clear, 60 Hz whenever another ship is nearby
const TURRET_TGT_PERIOD := 0.35      # ~3 Hz turret target scan (invalidated immediately if dead/hidden)
const TURRET_SLEW_LEAD := 0.085      # ~12 Hz lead update while charging/slewing (>3.4° off), 60 Hz near fire
const TURRET_OOR_LEAD := 0.15        # ~6.7 Hz pre-slew when target is outside max_range
const KEEL_SLEW_LEAD := 0.066        # 15 Hz keel steering lead while >8° off target, 60 Hz when lined up

# Shared read-only trained neural networks (kept L1-cache-hot across all ships).
static var _shared_evasion_net: NeuralNet = null
static var _shared_tactical_net: NeuralNet = null

var _evasion_net: NeuralNet
var _tactical_net: NeuralNet

var ship: Ship
var commander: FleetCommander
var order: Dictionary = {"type": "formation"}
var dbg: Dictionary = {}

# Reuse a conservative candidate list for at most 160 ms. Projectile
# velocities are fixed, and a shot born after this snapshot is still
# younger than the sensor delay. Check ship motion against the snapshot
# on every use, including after collisions, changes of thrust or damage.
var _motion_uids := PackedInt32Array()
var _near_motions := PackedInt32Array()
var _motion_at := -1.0
var _motion_lifetime := 0.0
var _motion_newest := 0
var _motion_pos := Vector3.ZERO
var _motion_vel := Vector3.ZERO
var _motion_bound := 0.0
var _motion_accel := 0.0
var _motion_fac := -1

# Pre-cached immutable ship topology (computed once in _init)
var _index: ShipIndex
var _projectiles: ProjectileManager
var _def_max_g: float
var fastest_mount: Railgun = null
var _keel: Railgun = null
var _has_railguns := false
var _has_turrets := false
var _has_coast_turrets := false
var _is_strike := false
var _is_capital := false
var _size_scale := 0.0
var _agility := 0.5
var _inv_pdc_total := 1.0
var _drive_mod: ShipModule = null
var _rcs_fore: ShipModule = null
var _rcs_aft: ShipModule = null

# Per-ship deterministic phase & maneuver state
var _orbit_sign := 1.0
var _rail_phase := 0.0
var _slash_leg := 1.0            # +1 inbound attack leg, -1 outbound flip-and-burn leg
var _slash_timer := 0.0
var _corkscrew_phase := 0.0

# Staggered update timers (seeded deterministically in _init)
var _ev_timer := 0.0
var _shooter_timer := 0.0
var _tc_timer := 0.0
var _hemi_timer := 0.0
var _hemi_force_timer := 0.0
var _hemi_dmg_t := -999.0
var _hemi_inited := false
var _move_timer := 0.0
var _roll_timer := 0.0
var _avoid_timer := 0.0
var _keel_lead_timer := 0.0

# Cached ship flight performance & collision avoidance
var _cached_max_accel := 0.0
var _cached_flip_t := 4.0
var _perf_dmg_t := -999.0
var _perf_scram := false
var _cached_avoid := Vector3.ZERO
var _own_pdc_frac := 1.0

# Cached keel steering lead
var _cached_keel_lead := Vector3.ZERO
var _cached_keel_tgt: Ship = null

# Cached unpacked order fields (updated only when `order` reference changes)
var _cached_order: Dictionary = {}
var _ord_type := "formation"
var _ord_target: Ship = null
var _ord_anchor: Ship = null
var _ord_protect: Ship = null
var _ord_offset := Vector3.ZERO
var _ord_has_offset := false
var _ord_side := Vector3.ZERO
var _ord_has_side := false
var _ord_range := -1.0
var _ord_speed := 0.0
var _ord_threat_axis := Vector3.ZERO
var _ord_has_threat_axis := false
var _ord_emcon := false
var _ord_aggression := 0.52
var _ord_wingman: Ship = null
var _ord_wing_is_wingman := false
var _ord_wing_offset := Vector3.ZERO

# Zero-allocation movement goal scratch (recomputed at 20 Hz, dead-reckoned at 60 Hz)
var _move_pos := Vector3.ZERO
var _move_vel := Vector3.ZERO
var _move_speed := 0.0
var _move_urgency := 0.0
var _move_slash := false
var _move_inited := false

# Per-railgun cached turret target & charging/slewing lead timers
# Untyped Array so WorkerThreadPool writes never trigger Godot's Node::get_script() check.
var _turret_tgts: Array = []
var _turret_tgt_t := PackedFloat32Array()
var _turret_lead_t := PackedFloat32Array()

# Pre-allocated zero-allocation NN I/O buffers
var _ev_in := PackedFloat32Array()
var _tc_in := PackedFloat32Array()

# Cached threat & hull orientation state
var _shooter: Ship = null
var _shooter_dist := INF
var _shooter_muzzle := 9500.0
var _batched_shooter_i := -2
var _batched_force_ratio := -2.0
var _batched_enemy_near := -1
var _batched_fallback_tgt: Ship = null
var _torp_dir_world := Vector3.ZERO
var _min_torp_eta := INF
var _pdc_best_xy := Vector2.ZERO     # ship-local XY direction of densest intact PDCs
var _dmg_armor_xy := Vector2.ZERO    # ship-local XY direction of most damaged armor/joints
var _turret_best_xy := Vector2.ZERO  # ship-local XY direction of intact railgun turrets
var _desired_up := Vector3.UP
var _hemi_ver := -1                  # exact version key for _update_hemispheres cache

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
var _want_pdc_mode := -1
var _pending_fires: Array = []       # [[Railgun, Vector3 lead, float extra_sigma], ...] deferred during parallel AI pass
const TRACK_ACCEL_TAU := 0.45        # seconds for AI LIDAR fire-control filter to settle on target accel
var _track_tgt: Ship = null
var _track_accel := Vector3.ZERO
var _track_jerk_ema := 0.0           # smoothed target acceleration change (m/s^2)
var _aim_seed := 0
var _avoid_batch_done := false
var _defer_rail_evade := false
var _defer_pilot := false
var _plt_ready := false
var _plt_ctl_cached := false
var _pe_dirty := true
var _plt_gun_face := Vector3.ZERO
var _plt_amax := 0.0
var _plt_stealth_amax := 0.0
var _plt_g_limit := 0.0
var _plt_urgent_torp := false
var _plt_coast_block := false
var _ev_need := false
var _ev_amax := 0.0
var _ev_g_limit := 0.0
var _ev_urgent_torp := false


func _init(p_ship: Ship) -> void:
	ship = p_ship
	warm_native()
	# These objects live for the entire battle. Avoid dynamic Node
	# property lookups from every worker on every simulation tick.
	_index = ship.battle.index
	_projectiles = ship.battle.projectiles
	_def_max_g = ship.def.max_g
	if _shared_evasion_net == null:
		_shared_evasion_net = AIWeights.build_evasion_net()
	if _shared_tactical_net == null:
		_shared_tactical_net = AIWeights.build_tactical_net()
	_evasion_net = _shared_evasion_net
	_tactical_net = _shared_tactical_net
	_ev_in.resize(16)
	_ev_in.fill(0.0)
	_tc_in.resize(16)
	_tc_in.fill(0.0)

	_is_strike = ship.role == "strike"
	_is_capital = ship.role == "capital"
	_size_scale = clampf((340.0 - ship.length) / 240.0, 0.0, 1.0)
	_agility = clampf(1.0 - ship.length / 500.0, 0.05, 1.0)
	_inv_pdc_total = 1.0 / maxf(float(ship.pdcs.size()), 1.0)
	_drive_mod = ship.mod.get("drive")
	_rcs_fore = ship.mod.get("rcs_fore")
	_rcs_aft = ship.mod.get("rcs_aft")

	var rn := ship.railguns.size()
	_has_railguns = rn > 0
	_turret_tgts.resize(rn)
	_turret_tgt_t.resize(rn)
	_turret_lead_t.resize(rn)
	for i in rn:
		var r: Railgun = ship.railguns[i]
		if fastest_mount == null or r.muzzle_speed > fastest_mount.muzzle_speed:
			fastest_mount = r
		if r.kind == "keel" and _keel == null:
			_keel = r
		elif r.kind == "turret":
			_has_turrets = true
			if r.coast_only:
				_has_coast_turrets = true
		_turret_tgts[i] = null
		_turret_tgt_t[i] = 0.0
		_turret_lead_t[i] = 0.0

	# Preserve exact deterministic RNG sequence from baseline.
	_orbit_sign = 1.0 if randf() < 0.5 else -1.0
	_rail_phase = randf() * TAU
	_aim_seed = int(hash(ship.ship_name)) & 0x7FFFFFFF
	_corkscrew_phase = randf() * TAU
	_ev_timer = randf() * EVASION_URGENT_PERIOD
	_tc_timer = randf() * TACTICAL_PERIOD
	_hemi_timer = randf() * HEMISPHERE_PERIOD
	# Derive all secondary staggers deterministically without touching global RNG.
	_shooter_timer = fmod(_tc_timer * 1.37, SHOOTER_SCAN_PERIOD)
	_move_timer = fmod(_tc_timer * 5.71, MOVE_GOAL_PERIOD)
	_roll_timer = fmod(_tc_timer * 3.91, ROLL_PERIOD)
	_avoid_timer = fmod(_tc_timer * 7.13, AVOID_PERIOD)
	_keel_lead_timer = fmod(_ev_timer * 1.9, KEEL_SLEW_LEAD)
	for i in rn:
		_turret_tgt_t[i] = fmod(_tc_timer + i * 0.07, TURRET_TGT_PERIOD)
		_turret_lead_t[i] = fmod(_ev_timer + i * 0.03, TURRET_SLEW_LEAD)
	_desired_up = ship.sim_basis.y
	_cached_max_accel = ship.max_accel_now()
	_cached_flip_t = Pilot.flip_time(ship, PI)
	_perf_scram = ship.reactor_scrammed


func supports_extended_orders() -> bool:
	return true


func _unpack_order() -> void:
	_cached_order = order
	_move_inited = false
	_ord_type = String(order.get("maneuver", order.get("type", "formation")))
	_ord_target = order.get("target")
	_ord_anchor = order.get("anchor")
	_ord_protect = order.get("protect")
	if order.has("offset"):
		_ord_offset = order["offset"]
		_ord_has_offset = _ord_offset != Vector3.ZERO
	else:
		_ord_offset = Vector3.ZERO
		_ord_has_offset = false
	if order.has("side"):
		var sd: Vector3 = order["side"]
		if sd.length_squared() > 0.01:
			_ord_side = sd.normalized()
			_ord_has_side = true
		else:
			_ord_side = Vector3.ZERO
			_ord_has_side = false
	else:
		_ord_side = Vector3.ZERO
		_ord_has_side = false
	_ord_range = float(order["range"]) if order.has("range") else -1.0
	_ord_speed = float(order.get("speed", 0.0))
	if order.has("threat_axis"):
		var ta: Vector3 = order["threat_axis"]
		if ta.length_squared() > 0.01:
			_ord_threat_axis = ta.normalized()
			_ord_has_threat_axis = true
		else:
			_ord_threat_axis = Vector3.ZERO
			_ord_has_threat_axis = false
	else:
		_ord_threat_axis = Vector3.ZERO
		_ord_has_threat_axis = false
	_ord_emcon = bool(order.get("emcon", false))
	_ord_wingman = order.get("wingman")
	if _ord_wingman != null:
		var wrole: String = String(order.get("wing_role", ""))
		_ord_wing_is_wingman = wrole == "wingman" or (wrole == "" and ship.ship_name > _ord_wingman.ship_name)
		_ord_wing_offset = order.get("wing_offset", Vector3(680.0 * _orbit_sign, 180.0, 220.0))
	else:
		_ord_wing_is_wingman = false
		_ord_wing_offset = Vector3.ZERO
	if order.has("aggression"):
		_ord_aggression = clampf(float(order["aggression"]), 0.0, 1.0)
	else:
		match String(order.get("play", "")):
			"wolfpack", "brawl":
				_ord_aggression = 0.88
			"pincer":
				_ord_aggression = 0.72
			"ambush":
				_ord_aggression = 0.65
			"standoff", "phalanx":
				_ord_aggression = 0.30
			"withdraw_screen":
				_ord_aggression = 0.20
			_:
				match _ord_type:
					"slash", "pincer":
						_ord_aggression = 0.78
					"kite", "standoff", "screen", "cover", "withdraw":
						_ord_aggression = 0.32
					_:
						_ord_aggression = 0.52


func update(dt: float, ev_net: NeuralNet = null, tc_net: NeuralNet = null, parallel := false) -> void:
	if ship.is_out():
		return

	if not is_same(order, _cached_order):
		_unpack_order()
	var pos := ship.sim_pos
	var vel := ship.velocity
	var basis := ship.sim_basis
	var fwd := -basis.z
	var cur_up := basis.y
	var index := _index
	var fac := ship.faction_id

	# Target selection (fast-path O(1) when assigned target is alive and visible).
	var tgt: Ship = _ord_target
	if tgt == null or tgt.gone():
		tgt = commander.priority_target if commander else null
		if tgt == null or tgt.gone():
			if _batched_fallback_tgt != null and not _batched_fallback_tgt.gone():
				tgt = _batched_fallback_tgt
			else:
				var efac := 1 - fac
				var epos: PackedVector3Array = index.seen_pos[efac]
				var best_d2 := INF
				var best_i := -1
				for i in epos.size():
					var d2 := epos[i].distance_squared_to(pos)
					if d2 < best_d2:
						best_d2 = d2
						best_i = i
				tgt = index.seen[efac][best_i] if best_i >= 0 else null
	_batched_fallback_tgt = null
	ship.target = tgt
	var otype := _ord_type

	# Refresh hull damage, intact PDC hemispheres, crew/repair state & flight performance (~3 Hz).
	_hemi_timer -= dt
	_hemi_force_timer -= dt
	if _hemi_timer <= 0.0:
		_hemi_timer += HEMISPHERE_PERIOD
		if not _hemi_inited or ship.last_damage_time != _hemi_dmg_t or _hemi_force_timer <= 0.0:
			_hemi_inited = true
			_hemi_dmg_t = ship.last_damage_time
			_hemi_force_timer = HEMI_FORCE_PERIOD
			_update_hemispheres()
		if _batched_enemy_near >= 0:
			_enemy_near = _batched_enemy_near != 0
			_batched_enemy_near = -1
		else:
			_enemy_near = index.enemy_within(fac, pos, 90000.0)
		_max_tox = _max_crew_toxicity()
		_low_g_repair = _needs_low_g_repair()
		_cached_max_accel = ship.max_accel_now()
		_cached_flip_t = Pilot.flip_time(ship, PI)
		_perf_dmg_t = ship.last_damage_time
		_perf_scram = ship.reactor_scrammed
	elif ship.last_damage_time != _perf_dmg_t or ship.reactor_scrammed != _perf_scram:
		_cached_max_accel = ship.max_accel_now()
		_cached_flip_t = Pilot.flip_time(ship, PI)
		_perf_dmg_t = ship.last_damage_time
		_perf_scram = ship.reactor_scrammed

	# Refresh neural tactical posture (~3 Hz).
	_tc_timer -= dt
	if _tc_timer <= 0.0:
		_tc_timer += TACTICAL_PERIOD
		_eval_tactical_net(pos, vel, index, fac, tgt, tc_net)

	# Determine EMCON dark-drift state (fast-out for non-stealth ships).
	if ship.stealth_range <= 0.0 and not _ord_emcon:
		_emcon_active = false
	else:
		_emcon_active = _should_hold_emcon(pos, tgt, otype)
	if not ship.is_player:
		var want_mode := Ship.PdcMode.DEFENSIVE if _emcon_active else Ship.PdcMode.NET_AUTO
		if ship.pdc_mode != want_mode:
			if parallel:
				_want_pdc_mode = want_mode
			else:
				ship.set_pdc_mode(want_mode)

	# Advance evasion phases smoothly every tick; refresh neural evasion policy adaptively.
	var t_flight := clampf(_shooter_dist / maxf(_shooter_muzzle, 8000.0), 0.8, 5.5) if _shooter != null else 3.0
	_rail_phase = fmod(_rail_phase + TAU * dt / maxf(1.0, t_flight * 1.6), TAU)
	_corkscrew_phase = fmod(_corkscrew_phase + dt * (1.15 if _is_strike else 0.55), TAU)
	_ev_timer -= dt
	_shooter_timer -= dt
	var urgent_torp_ev := ship.incoming > 0 and _min_torp_eta < 4.5
	if _ev_timer <= 0.0 or (urgent_torp_ev and _ev_timer < EVASION_URGENT_PERIOD * 0.5):
		_update_local_threats(pos, vel, index, fac)
		var urgent_torp_now := ship.incoming > 0 and _min_torp_eta < 4.5
		var close_threat := (_shooter != null and _shooter_dist < 22000.0) or (ship.incoming > 0 and _min_torp_eta < 8.0)
		var any_threat := (_shooter != null and _shooter_dist < 50000.0) or ship.incoming > 0 or not ship.threats.is_empty()
		if urgent_torp_now:
			_ev_timer = EVASION_URGENT_PERIOD
		elif _size_scale <= 0.02:
			_ev_timer = EVASION_CAP_PERIOD
		elif close_threat:
			_ev_timer = EVASION_CLOSE_PERIOD
		elif any_threat:
			_ev_timer = EVASION_MID_PERIOD
		else:
			_ev_timer = EVASION_IDLE_PERIOD
		_eval_evasion_net(pos, vel, ship.sim_inv_basis, ev_net)

	# Crew-aware juice & g-load limit calculation (inlined).
	var tox := _max_tox
	var urgent_torp := ship.incoming > 0 and _min_torp_eta < 6.0
	ship.juice = _enemy_near and (urgent_torp or tox < 0.84) and not _emcon_active
	var def_max_g := _def_max_g
	var max_allowed := minf(def_max_g, 9.0 if ship.juice else 3.2)
	var g_limit := lerpf(2.4, max_allowed, _g_limit_scale)
	if not ship.juice and g_limit > 3.2:
		g_limit = 3.2
	var mgs := ship.max_g_stress
	if mgs > 6.4 and not urgent_torp:
		g_limit = minf(g_limit, 2.4)
	elif mgs > 4.6:
		g_limit = minf(g_limit, 3.2 if not urgent_torp else 5.0)
	elif tox > 0.72 and not urgent_torp:
		g_limit = minf(g_limit, 4.5)
	if not urgent_torp and (_low_g_repair or ship.reactor_scrammed):
		g_limit = minf(g_limit, 2.8)
	g_limit = clampf(g_limit, 1.5, def_max_g)

	# Defensive roll orientation (15 Hz target refresh; Ship._update_rotation tracks smoothly at 60 Hz).
	_roll_timer -= dt
	if _roll_timer <= 0.0:
		var rdt := ROLL_PERIOD - _roll_timer
		_roll_timer = ROLL_PERIOD
		_desired_up = _compute_defensive_up(rdt, pos, fwd, cur_up, tgt, otype)
	var want_up := _desired_up

	# Movement goal: recompute exact waypoint at 20 Hz, dead-reckon smoothly at 60 Hz.
	_move_timer -= dt
	if _move_timer <= 0.0 or not _move_inited:
		var mdt := (MOVE_GOAL_PERIOD - _move_timer) if _move_inited else dt
		_move_timer = MOVE_GOAL_PERIOD
		_move_inited = true
		_movement_goal_into(mdt, pos, vel, basis, otype, tgt)
	else:
		_move_pos += _move_vel * dt

	# Refresh collision avoidance at 10 Hz when clear, 60 Hz when another ship is nearby.
	if _avoid_batch_done:
		_avoid_batch_done = false
	else:
		_avoid_timer -= dt
		if _avoid_timer <= 0.0 or _cached_avoid != Vector3.ZERO:
			_avoid_timer = AVOID_PERIOD
			_cached_avoid = index.avoidance_push(ship)

	# Update lagged LIDAR acceleration tracker for realistic railgun lead
	# (maneuvering / RCS jinking / throttle changes genuinely defeat omniscient lead).
	if tgt != null and not tgt.gone():
		if tgt != _track_tgt:
			_track_tgt = tgt
			_track_accel = tgt.accel * 0.5
			_track_jerk_ema = 0.0
		else:
			var tau := TRACK_ACCEL_TAU * lerpf(1.65, 1.0, ship.sensor_quality())
			var alpha := clampf(dt / maxf(tau, dt), 0.0, 1.0)
			var accel_err := (tgt.accel - _track_accel).length()
			_track_jerk_ema = lerpf(_track_jerk_ema, accel_err, clampf(dt * 2.4, 0.0, 1.0))
			_track_accel = _track_accel.lerp(tgt.accel, alpha)
	else:
		_track_tgt = null
		_track_accel = Vector3.ZERO
		_track_jerk_ema = 0.0

	# Keel railgun steering lead: 15 Hz while >8 deg off target, 60 Hz once bow swings within 8 deg.
	var gun_face := Vector3.ZERO
	var keel_mp := Vector3.ZERO
	var keel_dist := INF
	var keel_lead_fresh := false
	var keel_off_bow := false
	if not _emcon_active and tgt != null and _keel != null:
		var k_thr := 0.72 if _fire_commit > 0.6 else 0.82
		if _keel.charge > k_thr and _keel.operational():
			var lined_up := _cached_keel_tgt == tgt and _cached_keel_lead != Vector3.ZERO and fwd.dot(_cached_keel_lead) > 0.99
			_keel_lead_timer -= dt
			if lined_up or _keel_lead_timer <= 0.0 or _cached_keel_tgt != tgt:
				_keel_lead_timer = KEEL_SLEW_LEAD
				_cached_keel_tgt = tgt
				keel_mp = _keel.muzzle_world()
				var tap := _ai_aim_point(tgt, 0, _keel.shots)
				var kd2 := keel_mp.distance_squared_to(tap)
				if kd2 < _keel.max_range * _keel.max_range:
					keel_dist = sqrt(kd2)
					var lead := Ballistics.lead_dir(keel_mp, vel, tap, tgt.velocity, _track_accel, _keel.muzzle_speed)
					_cached_keel_lead = lead
					keel_lead_fresh = true
					gun_face = lead
				else:
					_cached_keel_lead = Vector3.ZERO
					keel_off_bow = true
			else:
				gun_face = _cached_keel_lead
				keel_off_bow = true
		else:
			_cached_keel_lead = Vector3.ZERO
	else:
		_cached_keel_lead = Vector3.ZERO

	# Flight execution: EMCON ballistic drift vs high-g slash vs keel-gun aim vs standard fly_to.
	var amax := minf(g_limit * G, _cached_max_accel)
	if _defer_pilot:
		_plt_ready = true
		_pe_dirty = true
		_plt_gun_face = gun_face
		_plt_amax = amax
		_plt_stealth_amax = minf(minf(g_limit, 2.5) * G, _cached_max_accel)
		_plt_g_limit = g_limit
		_plt_urgent_torp = urgent_torp
		_plt_coast_block = _has_coast_turrets and otype != "withdraw" and _min_torp_eta > 4.5 and _turret_needs_coast()
		_ev_need = false
	else:
		_plt_ready = false
		if _emcon_active:
			var stealth_amax := minf(minf(g_limit, 2.5) * G, _cached_max_accel)
			Pilot.drift_to_cached(ship, pos, vel, basis, fwd, stealth_amax, _cached_avoid,
				_move_pos, _move_vel, _move_speed, gun_face, want_up)
		elif _move_slash:
			Pilot.slash_to_cached(ship, pos, vel, basis, fwd, amax, _cached_avoid,
				_move_vel, _move_pos, _move_speed, gun_face, want_up)
		else:
			var aim_cone := lerpf(0.65, 1.05, _fire_commit)
			var gun_mode := gun_face != Vector3.ZERO and (_move_urgency < lerpf(0.85, 0.96, _fire_commit) or fwd.angle_to(gun_face) < aim_cone)
			if gun_mode:
				var r := _move_pos - pos
				var rl := r.length()
				var v_des := (r / rl) * minf(_move_speed, rl * 0.025) if rl > 1e-4 else Vector3.ZERO
				var dv := (v_des - (vel - _move_vel)) + _cached_avoid
				Pilot.burn_toward_cached(ship, dv.limit_length(ship.rcs_accel * 2.0), 0.0, basis, fwd, gun_face, want_up)
				ship.ctl_face = gun_face
				ship.ctl_steer = true
			else:
				Pilot.fly_to_cached(ship, pos, vel, basis, fwd, amax, _cached_flip_t, _cached_avoid,
					_move_pos, _move_vel, _move_speed, 360.0, gun_face, want_up)

		# Coast-only turrets cannot traverse while the Epstein drive is lit.
		if _has_coast_turrets and otype != "withdraw" and _min_torp_eta > 4.5 and _turret_needs_coast():
			ship.ctl_burn_g = 0.0

		# Apply neural phase-locked 3D evasive jinking & Epstein burn modulation (fast-out inlined).
		if not _emcon_active and ((_shooter != null and _shooter_dist <= 52000.0) or ship.incoming > 0):
			var amp := _jink_amp * _size_scale
			if gun_face != Vector3.ZERO and fwd.dot(gun_face) > 0.9982005:
				amp *= 0.35
			if amp >= 0.05:
				var jink := _jink_local * amp
				if ship.length < 220.0 and _shooter != null and _shooter_dist < 46000.0:
					jink.z = sin(_rail_phase * 1.618) * 0.42 * amp
				ship.ctl_rcs = (ship.ctl_rcs + jink).limit_length(1.0)
				if ship.ctl_burn_g > 0.35 and ship.length < 220.0 and _shooter != null and _shooter_dist < 46000.0:
					var pulse := 1.0 + 0.42 * cos(_rail_phase) * amp
					ship.ctl_burn_g = clampf(ship.ctl_burn_g * pulse, 0.0, def_max_g)
			elif _shooter != null and _shooter_dist <= 48000.0 and ship.ctl_burn_g > 0.6:
				# Even heavy capitals modulate Epstein throttle under long-range railgun threat
				# so they don't ride a textbook constant-acceleration parabola for 4 seconds.
				var cap_pulse := 1.0 + 0.35 * sin(_rail_phase * 1.37)
				ship.ctl_burn_g = clampf(ship.ctl_burn_g * cap_pulse, 0.0, def_max_g)

		# Reactive incoming-slug evasion: detect railgun slugs on a collision course
		# (after realistic flash/LIDAR reaction delay) and execute an immediate
		# Newtonian break (full perpendicular RCS + drive cut/surge/lateral snap-burn).
		if not _emcon_active:
			if _defer_rail_evade:
				_ev_need = true
				_ev_amax = _cached_max_accel
				_ev_g_limit = g_limit
				_ev_urgent_torp = urgent_torp
			else:
				_evade_incoming_rail(pos, vel, basis, fwd, fac, _cached_max_accel, g_limit, def_max_g, urgent_torp)
		else:
			_ev_need = false

	# Fire railguns with neural patience/commitment threshold & EMCON gating.
	if _has_railguns:
		_gunnery(dt, pos, vel, basis, index, fac, gun_face, keel_mp, keel_dist, keel_lead_fresh, keel_off_bow, parallel)


func _nearby_motions(ids: PackedInt32Array, pos: Vector3, vel: Vector3,
		bound: float, accel: float, fac: int) -> PackedInt32Array:
	var elapsed := _index.motion_time - _motion_at
	_near_motions.clear()
	if elapsed >= 0.0 and elapsed <= _motion_lifetime and _motion_newest >= _index.motion_visible \
			and fac == _motion_fac and bound <= _motion_bound and accel <= _motion_accel \
			and _motion_vel.distance_squared_to(vel) <= 25.0 * 25.0 \
			and (_motion_pos + _motion_vel * elapsed).distance_squared_to(pos) <= 20.0 * 20.0:
		var slots := _index.motion_slots
		for uid in _motion_uids:
			var k: int = slots.get(uid, -1)
			if k >= 0:
				_near_motions.append(k)
		_near_motions.sort()     # Stable source order after slot swaps.
		return _near_motions

	# Stagger the initial refresh across the fleet without using RNG.
	_motion_lifetime = 0.016 * (1 + ship.battle_idx % 10) if elapsed > 0.18 else 0.16
	_motion_newest = _index.motion_newest
	_motion_at = _index.motion_time
	_motion_pos = pos
	_motion_vel = vel
	_motion_fac = fac
	_motion_bound = bound
	_motion_accel = accel + 12.0
	_motion_uids.clear()
	var points := _projectiles.rail_pos
	var speeds := _projectiles.rail_vel
	var uids := _projectiles.rail_uid
	# At closest approach, separation is perpendicular to relative
	# velocity. With ship speed < half the projectile speed, projecting
	# off the projectile direction retains at least sqrt(3)/2 of its
	# length. So 1.25x the AI's envelope covers unprojected separation.
	# Add 20 m drift, 25 m/s over 6 s and 50 m for float32 roundoff.
	# Relative speed >= 4 km/s bounds the change in closest time by
	# that same distance / 4000. Outliers always get the full test.
	var window := (1.25 * (bound + 18.0 * _motion_accel) + 220.0) / 4000.0
	for k in ids:
		var rp := points[k]
		var rv := speeds[k]
		var rv2 := rv.length_squared()
		if rv2 >= 7000.0 * 7000.0 and rv2 <= 40000.0 * 40000.0 and rp.length_squared() < 200000.0 * 200000.0:
			var d0 := pos - rp
			var dv := vel - rv
			var t := -d0.dot(dv) / dv.length_squared()
			if t < -window or t > 6.16 + window:
				continue
			var latest := minf(6.0, t + window)
			var reach := 1.25 * (bound + 0.5 * _motion_accel * latest * latest) + 220.0
			if (d0 + dv * t).length_squared() > reach * reach:
				continue
		_motion_uids.append(uids[k])
		_near_motions.append(k)
	return _near_motions


## Multi-slug reactive railgun evasion:
## 1. Finds live enemy railgun slugs (past realistic LIDAR/CIC reaction delay)
##    that could intersect this ship's reachable envelope.
## 2. Checks if the ship's planned trajectory (`a_plan`) is already clear of ALL
##    threatening slugs; if clear, returns immediately without disturbing flight.
## 3. Otherwise evaluates 4 Epstein throttle levels (`0`, `surge`, `45%`, `75%`)
##    simultaneously against ALL threatening slugs and picks the throttle with
##    maximum worst-case clearance — naturally breaking single-slug constant-accel
##    leads AND threading between simultaneous salvos (e.g. a 0g slug + a 5g slug!).
## 4. If bow-on to the slug line (throttle alone can't clear sideways), snap-pitches
##    the nose off-axis while firing full perpendicular RCS.
func _evade_incoming_rail(pos: Vector3, vel: Vector3, basis: Basis, fwd: Vector3, fac: int,
		amax: float, g_limit: float, def_max_g: float, urgent_torp: bool) -> void:
	var pm := _projectiles
	var rpos := pm.rail_pos
	var rn := rpos.size()
	if rn == 0:
		return
	var rvel := pm.rail_vel
	var rfac := pm.rail_fac
	var rage := pm.rail_age
	var ruid := pm.rail_uid
	# Controller and serial fire only append shots of age zero during this
	# pass. Those cannot clear the reaction delay, so the prefix still fits.
	var ids := _index.motion_ids[fac]
	var dirs := _index.motion_dir
	var packed := rn == dirs.size()
	if not packed and not _index.filter_motions and rn > dirs.size() and dirs.size() > 0:
		packed = rage[dirs.size()] == 0.0
	if packed:
		rn = ids.size()
		if rn == 0:
			return
	var sq := ship.sensor_quality()
	# Reaction delay after muzzle flash (~0.22s corvette .. ~0.45s battleship).
	var react_t := lerpf(0.22, 0.45, clampf(ship.length / 420.0, 0.0, 1.0)) / maxf(sq, 0.35)
	var half_beam := maxf(ship.hull_bounds.size.x, ship.hull_bounds.size.y) * 0.55
	# Include both margins below and one unit of rounding headroom.
	var bound := maxf(half_beam, ship.radius) * 1.35 + (32.0 + 30.0 + 1.0)
	var surge_g := minf(def_max_g, maxf(g_limit, 7.0 if ship.juice else 3.2))
	var max_a_avail := minf(surge_g * G, amax) + ship.rcs_accel
	# Only prefilter when the snapshot still matches. Small lists cost
	# less to traverse directly. A missing or stale helper falls through.
	if packed and rn >= 12 and _index.filter_motions:
		var nearby: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"filter_motions",
			ids, rpos, rvel, dirs, rage, pos, vel, react_t, bound, max_a_avail)
		if nearby is PackedInt32Array:
			ids = nearby
			rn = ids.size()
			if rn == 0:
				return
	elif packed and rn >= 12 and not _index.motion_slots.is_empty() and react_t >= ShipIndex.MOTION_MIN_DELAY \
			and vel.length_squared() <= 3000.0 * 3000.0 and pos.length_squared() < 200000.0 * 200000.0:
		ids = _nearby_motions(ids, pos, vel, bound, max_a_avail, fac)
		rn = ids.size()
		if rn == 0:
			return
	# Planned acceleration if we don't evade this tick.
	var plan_g := ship.ctl_burn_g
	var plan_burn := minf(plan_g * G, amax)
	var a_plan := fwd * plan_burn
	if ship.ctl_rcs != Vector3.ZERO:
		a_plan += basis * ship.ctl_rcs.limit_length(1.0) * ship.rcs_accel

	# Pass 1: collect up to 4 threatening slugs whose line passes within our reachable envelope.
	var cand_idx0 := -1; var cand_idx1 := -1; var cand_idx2 := -1; var cand_idx3 := -1
	var cand_tca0 := 0.0; var cand_tca1 := 0.0; var cand_tca2 := 0.0; var cand_tca3 := 0.0
	var cand_pr0 := 0.0; var cand_pr1 := 0.0; var cand_pr2 := 0.0; var cand_pr3 := 0.0
	var cand_rv0 := Vector3.ZERO; var cand_rv1 := Vector3.ZERO; var cand_rv2 := Vector3.ZERO; var cand_rv3 := Vector3.ZERO
	var n_cand := 0
	var plan_hit := false
	var worst_tca := 6.5
	var worst_esc := Vector3.ZERO
	var worst_rv_dir := Vector3.FORWARD

	for entry in rn:
		var k := ids[entry] if packed else entry
		if rage[k] < react_t or (not packed and rfac[k] == fac):
			continue
		var rp := rpos[k]
		var rv := rvel[k]
		var d0 := pos - rp
		var dv := vel - rv
		var dv2 := dv.length_squared()
		if dv2 < 100.0:
			continue
		var tca := -d0.dot(dv) / dv2
		if tca < 0.08 or tca > 6.0:
			continue
		var rv_dir := dirs[k] if packed else rv / maxf(rv.length(), 1.0)
		var half_t2 := 0.5 * tca * tca
		# Quick envelope check around zero-accel point: skip slugs completely unreachable by any burn.
		var base_miss := (pos + vel * tca) - (rp + rv * tca)
		var base_perp := base_miss - rv_dir * base_miss.dot(rv_dir)
		# Both endpoints of the projected radius fit inside this bound.
		# Reject distant pairs before evaluating the exact projection.
		var d2 := base_perp.length_squared()
		var reach := bound + max_a_avail * half_t2
		if d2 > reach * reach:
			continue
		var fd := fwd.dot(rv_dir)
		var sin_a := sqrt(maxf(0.0, 1.0 - fd * fd))
		var proj_r := lerpf(half_beam, ship.radius, sin_a) * 1.35 + 32.0
		var max_reach := proj_r + max_a_avail * half_t2 + 30.0
		if d2 > max_reach * max_reach:
			continue
		# Check planned trajectory clearance against this slug.
		var p_miss := base_miss + a_plan * half_t2
		var p_perp := p_miss - rv_dir * p_miss.dot(rv_dir)
		var p_perp2 := p_perp.length_squared()
		if p_perp2 < proj_r * proj_r:
			plan_hit = true
			if tca < worst_tca:
				worst_tca = tca
				worst_rv_dir = rv_dir
				if p_perp2 > 9.0:
					worst_esc = p_perp / sqrt(p_perp2)
				else:
					var ref := basis.y if absf(rv_dir.dot(basis.y)) < 0.85 else basis.x
					var side := rv_dir.cross(ref).normalized()
					var flip := 1.0 if ((ruid[k] ^ ship.battle_idx) & 1) == 0 else -1.0
					worst_esc = side * flip
		if n_cand == 0:
			cand_idx0 = k; cand_tca0 = tca; cand_pr0 = proj_r; cand_rv0 = rv_dir; n_cand = 1
		elif n_cand == 1:
			cand_idx1 = k; cand_tca1 = tca; cand_pr1 = proj_r; cand_rv1 = rv_dir; n_cand = 2
		elif n_cand == 2:
			cand_idx2 = k; cand_tca2 = tca; cand_pr2 = proj_r; cand_rv2 = rv_dir; n_cand = 3
		elif n_cand == 3:
			cand_idx3 = k; cand_tca3 = tca; cand_pr3 = proj_r; cand_rv3 = rv_dir; n_cand = 4

	if not plan_hit:
		return

	# Pass 2: evaluate 4 candidate Epstein throttle levels against ALL nearby slugs
	# (plus perpendicular RCS push) and pick the throttle with highest minimum clearance!
	var best_g := 0.0
	var best_min_ratio := -1.0
	var best_rcs_dir := worst_esc
	var rcs_a := ship.rcs_accel
	for ci in 4:
		var cand_g: float
		match ci:
			0: cand_g = 0.0
			1: cand_g = surge_g
			2: cand_g = surge_g * 0.45
			_: cand_g = surge_g * 0.75
		var a_main := fwd * minf(cand_g * G, amax)
		var min_ratio := INF
		var tight_esc := worst_esc
		for si in n_cand:
			var sk: int
			var stca: float
			var spr: float
			var srv: Vector3
			match si:
				0: sk = cand_idx0; stca = cand_tca0; spr = cand_pr0; srv = cand_rv0
				1: sk = cand_idx1; stca = cand_tca1; spr = cand_pr1; srv = cand_rv1
				2: sk = cand_idx2; stca = cand_tca2; spr = cand_pr2; srv = cand_rv2
				_: sk = cand_idx3; stca = cand_tca3; spr = cand_pr3; srv = cand_rv3
			var ht2 := 0.5 * stca * stca
			var miss := (pos + vel * stca + a_main * ht2) - (rpos[sk] + rvel[sk] * stca)
			var perp := miss - srv * miss.dot(srv)
			var plen := perp.length()
			# Include achievable perpendicular RCS displacement away from this slug.
			var eff_d := plen + rcs_a * ht2
			var ratio := eff_d / spr
			if ratio < min_ratio:
				min_ratio = ratio
				if plen > 3.0:
					tight_esc = perp / plen
				else:
					var ref := basis.y if absf(srv.dot(basis.y)) < 0.85 else basis.x
					var side := srv.cross(ref).normalized()
					var flip := 1.0 if ((ruid[sk] ^ ship.battle_idx) & 1) == 0 else -1.0
					tight_esc = side * flip
		if min_ratio > best_min_ratio:
			best_min_ratio = min_ratio
			best_g = cand_g
			best_rcs_dir = tight_esc

	ship.ctl_burn_g = best_g
	ship.ctl_rcs = (ship.sim_inv_basis * best_rcs_dir).normalized()
	if best_min_ratio < 1.15:
		# Throttle along current bow isn't enough (we're nearly bow-on to the slug):
		# snap-pitch off-axis toward the escape vector so Epstein thrust pushes sideways!
		if not urgent_torp and amax > 10.0 and worst_tca > 0.45:
			var fwd_perp := fwd - worst_rv_dir * fwd.dot(worst_rv_dir)
			var esc := best_rcs_dir
			if fwd_perp.length_squared() > 0.01 and fwd_perp.dot(esc) < 0.0 and best_min_ratio < 0.55:
				esc = fwd_perp.normalized()
			ship.ctl_face = (fwd * 0.25 + esc * 0.97).normalized()
			ship.ctl_steer = true
	elif best_g > 0.5:
		# Winning Epstein burn already clears all slugs: hold our heading steady so Pilot
		# doesn't swing our bow off the winning escape vector during the burn!
		if not urgent_torp:
			ship.ctl_face = fwd
			ship.ctl_steer = true


## Main-thread deterministic commit after parallel AI pass.
func commit_parallel() -> void:
	if _want_pdc_mode >= 0:
		if not ship.is_player:
			ship.set_pdc_mode(_want_pdc_mode)
		_want_pdc_mode = -1
	if not _pending_fires.is_empty():
		for f: Array in _pending_fires:
			var r: Railgun = f[0]
			var lead: Vector3 = f[1]
			var extra_sig: float = float(f[2]) if f.size() > 2 else 0.0
			if f.size() >= 5:
				if not _line_clear(f[3] as Vector3, f[4] as Vector3, _index, ship.faction_id, true):
					_dbg("blocked")
					continue
			_dbg("fired" if r.fire(lead, extra_sig) else "masked")
		_pending_fires.clear()
	if not ship.railguns.is_empty() and ship.battle != null and ship.battle._batch != null and ship.battle._batch.rail_fleet_ready:
		var bt: FleetBatch = ship.battle._batch
		for r in ship.railguns:
			if r._rg_dirty_mask != 0:
				bt.mark_rail_dirty(r)


# --- Order & Target Helpers -------------------------------------------------

func _order_type() -> String:
	if not is_same(order, _cached_order):
		_unpack_order()
	return _ord_type


func _should_hold_emcon(pos: Vector3, tgt: Ship, otype: String) -> bool:
	if not ship.hidden:
		return false
	if ship.incoming > 0 and _min_torp_eta < 8.0:
		return false
	var release_r := maxf(ship.stealth_range * 1.05, 9500.0)
	if otype == "ambush":
		var orng := _ord_range if _ord_range >= 0.0 else ship.stealth_range * 1.05
		release_r = maxf(orng, ship.stealth_range * 0.92)
	if tgt != null and pos.distance_squared_to(tgt.sim_pos) <= release_r * release_r:
		return false
	if _ord_emcon:
		return true
	return _emcon_disc > 0.56


func _turret_needs_coast() -> bool:
	for r in ship.railguns:
		if r.coast_only and r.cmd_dir != Vector3.ZERO and r.charge > 0.7 and r.operational() \
				and r.aim_error(r.cmd_dir) > 0.01:
			return true
	return false


# --- Local Threat & Hull Hemisphere Sensing ---------------------------------

func _update_local_threats(pos: Vector3, vel: Vector3, index: ShipIndex, fac: int) -> void:
	# Full scan of armed enemies at 4 Hz (or if cached shooter is gone); O(1) distance update in between.
	if _shooter_timer <= 0.0 or _shooter == null or _shooter.gone():
		_shooter_timer = SHOOTER_SCAN_PERIOD
		var efac := 1 - fac
		var rpos: PackedVector3Array = index.rail_pos[efac]
		var rn := rpos.size()
		var best_i := -1
		if _batched_shooter_i != -2:
			best_i = _batched_shooter_i
			_batched_shooter_i = -2
		elif rn >= 24 and _has_native_ai():
			var res_n: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"ai_nearest_pos", pos, rpos)
			if res_n is PackedInt32Array and (res_n as PackedInt32Array).size() == 1:
				best_i = res_n[0]
		else:
			var best_d2 := INF
			for i in rn:
				var d2 := rpos[i].distance_squared_to(pos)
				if d2 < best_d2:
					best_d2 = d2
					best_i = i
		if best_i >= 0 and best_i < rn:
			_shooter = index.rail_ships[efac][best_i]
			_shooter_dist = rpos[best_i].distance_to(pos)
			_shooter_muzzle = index.rail_muzzle[efac][best_i]
		else:
			_shooter = null
			_shooter_dist = INF
			_shooter_muzzle = 9500.0
	else:
		_batched_shooter_i = -2
		_shooter_dist = _shooter.sim_pos.distance_to(pos)

	# Dominant incoming torpedo wave direction & minimum impact ETA.
	_min_torp_eta = INF
	if ship.threats.is_empty():
		_torp_dir_world = Vector3.ZERO
		return
	var tw := Vector3.ZERO
	for th in ship.threats:
		var tp: Torpedo = th[1]
		if not tp.alive:
			continue
		var rel := tp.sim_pos - pos
		var d2 := rel.length_squared()
		if d2 < 1.0:
			continue
		var d := sqrt(d2)
		var dir := rel / d
		var closing := maxf(-(tp.velocity - vel).dot(dir), 100.0)
		var eta := d / closing
		var is_me := tp.target == ship
		var w := (2.0 if is_me else 0.7) / maxf(eta, 0.8)
		tw += dir * w
		if is_me and eta < _min_torp_eta:
			_min_torp_eta = eta
	_torp_dir_world = tw.normalized() if tw.length_squared() > 1e-6 else Vector3.ZERO


func _update_hemispheres() -> void:
	# 1. Intact PDC hemisphere vector in ship-local XY plane (roll axis is -Z).
	var pdc_v := Vector2.ZERO
	var pdc_ok := 0
	for p in ship.pdcs:
		if p.module.functional() and p.ammo > 0:
			pdc_ok += 1
			var eff := p.module.efficiency()
			pdc_v.x += p.normal.x * eff
			pdc_v.y += p.normal.y * eff
	_own_pdc_frac = clampf(float(pdc_ok) * _inv_pdc_total, 0.0, 1.0)
	_pdc_best_xy = pdc_v.normalized() if pdc_v.length_squared() > 0.04 else Vector2.ZERO

	# 2. Damaged armor boxes + weakened structural joints in ship-local XY plane.
	var dmg_v := Vector2.ZERO
	if ship.last_damage_time > -50.0:
		var inv_armor := 1.0 / maxf(ship.armor, 1.0)
		var wear_arr := ship.armor_wear
		for i in ship.hull_boxes.size():
			var j := i * 6
			dmg_v += Vector2(wear_arr[j] - wear_arr[j + 3], wear_arr[j + 1] - wear_arr[j + 4]) * inv_armor
		if ship.structure != null:
			for j in ship.structure.joints:
				var loss := 1.0 - j.frac()
				if loss > 0.15:
					var jc := j.region.get_center()
					var jxy := Vector2(jc.x, jc.y)
					if jxy.length_squared() > 0.25:
						dmg_v += jxy.normalized() * (loss * 2.5)
			# Missing hull chunks expose interior systems: roll torn cavities away from threats!
			if ship.structure.has_lost_chunks():
				var chunks: Array = ship.structure.layout.get("chunks", [])
				for ci in ship.structure.chunk_state.size():
					if ship.structure.chunk_state[ci] != ShipStructure.CHUNK_ATTACHED:
						var ch: Dictionary = chunks[ci]
						if ship.structure.has_section(int(ch.section)):
							var cn: Vector3 = ch.normal
							var cxy := Vector2(cn.x, cn.y)
							if cxy.length_squared() > 0.04:
								dmg_v += cxy.normalized() * 3.0
	_dmg_armor_xy = dmg_v.normalized() if dmg_v.length_squared() > 0.04 else Vector2.ZERO

	# 3. Intact railgun turret hemisphere (helps capital ships roll surviving dorsal/ventral turret onto target).
	var tur_v := Vector2.ZERO
	if _has_turrets:
		for r in ship.railguns:
			if r.kind == "turret" and r.operational():
				var eff := r.module.efficiency()
				tur_v.x += r.normal.x * eff
				tur_v.y += r.normal.y * eff
	_turret_best_xy = tur_v.normalized() if tur_v.length_squared() > 0.04 else Vector2.ZERO


# --- Neural Network Inference (Zero Allocation) -----------------------------

func _max_crew_toxicity() -> float:
	if ship.crew_sys != null:
		return ship.crew_sys._max_tox_cached
	var mx := 0.0
	for c in ship.crew:
		if not c.dead():
			if c.toxicity > mx:
				mx = c.toxicity
	return mx


func _eval_evasion_net(pos: Vector3, vel: Vector3, inv: Basis, ev_net: NeuralNet = null) -> void:
	var has_sh := _shooter != null and _shooter_dist < 50000.0
	var s_local := inv * ((_shooter.sim_pos - pos) / maxf(_shooter_dist, 1.0)) if has_sh else Vector3.ZERO
	var has_torp := _torp_dir_world != Vector3.ZERO and (ship.incoming > 0 or not ship.threats.is_empty())
	var t_local := inv * _torp_dir_world if has_torp else Vector3.ZERO
	var rf := _rcs_fore.efficiency() if _rcs_fore != null else 1.0
	var ra := _rcs_aft.efficiency() if _rcs_aft != null else 1.0
	var drive_rcs := clampf(0.5 * (_cached_max_accel / maxf(ship.max_accel, 1.0)) + 0.25 * (rf + ra), 0.0, 1.0)
	var rel_spd := 0.0
	if has_sh:
		rel_spd = (vel - _shooter.velocity).length()
	elif ship.target != null:
		rel_spd = (vel - ship.target.velocity).length()

	var ev := _ev_in
	ev[0] = clampf(1.0 - _shooter_dist * 0.00002, 0.0, 1.0) if has_sh else 0.0
	ev[1] = clampf(s_local.x, -1.0, 1.0)
	ev[2] = clampf(s_local.y, -1.0, 1.0)
	ev[3] = clampf(s_local.z, -1.0, 1.0)
	ev[4] = sin(_rail_phase) if has_sh else 0.0
	ev[5] = cos(_rail_phase) if has_sh else 0.0
	ev[6] = clampf(float(ship.incoming) * 0.16666667, 0.0, 1.0)
	ev[7] = clampf(1.0 - _min_torp_eta * 0.05, 0.0, 1.0) if ship.incoming > 0 and is_finite(_min_torp_eta) else 0.0
	ev[8] = clampf(t_local.x, -1.0, 1.0)
	ev[9] = clampf(t_local.y, -1.0, 1.0)
	ev[10] = clampf(ship.max_g_stress * 0.125, 0.0, 1.5)
	ev[11] = clampf(_max_tox, 0.0, 1.0)
	ev[12] = clampf(ship.condition(), 0.0, 1.0)
	ev[13] = drive_rcs
	ev[14] = clampf(rel_spd * 0.0005, 0.0, 1.5)
	ev[15] = _agility

	var res := (ev_net if ev_net != null else _evasion_net).forward(ev)
	var jv := Vector3(res[0], res[1], 0.0)
	if jv.length_squared() > 1.0:
		jv = jv.normalized()
	_jink_local = jv
	_jink_amp = clampf(0.5 * (res[2] + 1.0), 0.0, 1.0)
	_g_limit_scale = clampf(0.5 * (res[3] + 1.0), 0.0, 1.0)
	_def_roll_pref = clampf(res[4], -1.0, 1.0)


func _eval_tactical_net(pos: Vector3, vel: Vector3, index: ShipIndex, fac: int, tgt: Ship, tc_net: NeuralNet = null) -> void:
	var own_max_rail := 0.0
	var max_charge := 0.0
	for r in ship.railguns:
		if r.operational():
			if r.max_range > own_max_rail:
				own_max_rail = r.max_range
			if r.charge > max_charge:
				max_charge = r.charge

	var dist := 40000.0
	var closing := 0.0
	var t_cond := 0.8
	var t_pdc := 0.5
	var t_size := 0.5
	if tgt != null and not tgt.gone():
		var rel := tgt.sim_pos - pos
		dist = rel.length()
		if dist > 1.0:
			closing = -(tgt.velocity - vel).dot(rel / dist)
		t_cond = tgt.condition()
		t_pdc = float(tgt.functional_pdc_count()) * 0.0625
		t_size = clampf(tgt.length * 0.002, 0.05, 1.0)

	# Local numerical balance within 35 km (pre-batched in C++ when available).
	var force_ratio := 0.0
	if _batched_force_ratio > -1.5:
		force_ratio = _batched_force_ratio
		_batched_force_ratio = -2.0
	else:
		var local_f := 0.0
		var local_e := 0.0
		var r2 := 35000.0 * 35000.0
		var fpos: PackedVector3Array = index.live_pos[fac]
		for i in fpos.size():
			if fpos[i].distance_squared_to(pos) < r2:
				local_f += 1.0
		var epos: PackedVector3Array = index.seen_pos[1 - fac]
		for i in epos.size():
			if epos[i].distance_squared_to(pos) < r2:
				local_e += 1.0
		force_ratio = (local_f - local_e) / maxf(local_f + local_e, 1.0)

	var tc := _tc_in
	tc[0] = 1.0 if _is_strike else 0.0
	tc[1] = 1.0 if _is_capital else 0.0
	tc[2] = clampf(ship.condition(), 0.0, 1.0)
	tc[3] = clampf(float(ship.torpedoes_left) / maxf(float(ship.torpedoes_max), 1.0), 0.0, 1.0)
	tc[4] = clampf(max_charge, 0.0, 1.0)
	tc[5] = clampf(own_max_rail / 55000.0, 0.0, 1.0)
	tc[6] = clampf(dist * 0.00002, 0.0, 1.5)
	tc[7] = clampf(closing / 1500.0, -1.0, 1.0)
	tc[8] = clampf(t_cond, 0.0, 1.0)
	tc[9] = clampf(t_pdc, 0.0, 1.5)
	tc[10] = clampf(force_ratio, -1.0, 1.0)
	tc[11] = clampf(ship.stealth_range / 15000.0, 0.0, 1.0)
	tc[12] = 1.0 if ship.hidden else 0.0
	tc[13] = _ord_aggression
	tc[14] = _own_pdc_frac
	tc[15] = t_size

	var res := (tc_net if tc_net != null else _tactical_net).forward(tc)
	_range_aggr = clampf(res[0], -1.0, 1.0)
	_fire_commit = clampf(0.5 * (res[1] + 1.0), 0.0, 1.0)
	_flank_intensity = clampf(0.5 * (res[2] + 1.0), 0.0, 1.0)
	_emcon_disc = clampf(0.5 * (res[3] + 1.0), 0.0, 1.0)


# --- Crew-Aware Flying & Defensive Roll Orientation -------------------------

func _needs_low_g_repair() -> bool:
	if ship.reactor_scrammed:
		return true
	if _drive_mod != null and not _drive_mod.functional() and _drive_mod.recoverable():
		return true
	if ship.last_damage_time > -50.0 and ship.structure != null:
		for j in ship.structure.joints:
			if j.needs_repair() and j.frac() < 0.28:
				return true
	var csys := ship.crew_sys
	if csys != null and (csys.bleeding_count() > 0 or csys.unbuckled_count() > 0):
		return true
	return false


## Computes desired world `ctl_up` vector so the ship actively rolls:
## - Intact PDC hemisphere toward incoming torpedoes / fleet threat_axis
## - Healthy armor (away from worn hull boxes & weakened structural joints) toward railgun shooter
## - Intact dorsal/ventral railgun turret onto target when one turret is knocked out
func _compute_defensive_up(dt: float, pos: Vector3, fwd: Vector3, cur_up: Vector3, tgt: Ship, otype: String) -> Vector3:
	if _pdc_best_xy == Vector2.ZERO and _dmg_armor_xy == Vector2.ZERO and _turret_best_xy == Vector2.ZERO:
		return cur_up

	var target_world := Vector3.ZERO
	var local_align_xy := Vector2.ZERO
	var strength := 0.0

	# Priority 1: Incoming torpedo wave or screening threat_axis -> face intact PDC hemisphere!
	var torp_vec := _torp_dir_world
	if torp_vec == Vector3.ZERO and _ord_has_threat_axis and (otype == "screen" or otype == "cover"):
		torp_vec = _ord_threat_axis

	if torp_vec != Vector3.ZERO and _pdc_best_xy != Vector2.ZERO and (_def_roll_pref > 0.08 or _min_torp_eta < 12.0):
		target_world = torp_vec
		local_align_xy = _pdc_best_xy
		strength = clampf(maxf(_def_roll_pref, 0.65 if _min_torp_eta < 12.0 else 0.0), 0.25, 1.0)
	# Priority 2: Damaged armor / weakened structural joints -> roll damaged side AWAY from shooter!
	elif _dmg_armor_xy != Vector2.ZERO and _shooter != null and _shooter_dist < 45000.0 and (_def_roll_pref < -0.05 or ship.condition() < 0.75):
		target_world = (_shooter.sim_pos - pos).normalized()
		local_align_xy = -_dmg_armor_xy
		strength = clampf(maxf(-_def_roll_pref, 0.5), 0.25, 1.0)
	# Priority 3: Asymmetric surviving railgun turret -> roll intact turret toward target.
	elif _turret_best_xy != Vector2.ZERO and tgt != null:
		target_world = (tgt.sim_pos - pos).normalized()
		local_align_xy = _turret_best_xy
		strength = 0.55

	if strength <= 0.0 or target_world == Vector3.ZERO:
		return cur_up

	# Project target direction onto the plane perpendicular to ship forward (-Z).
	var fwd_n := fwd.normalized()
	var proj := target_world - fwd_n * target_world.dot(fwd_n)
	var proj2 := proj.length_squared()
	if proj2 < 1e-4:
		return cur_up
	var t_dir := proj / sqrt(proj2)
	var ang := -atan2(local_align_xy.x, local_align_xy.y)
	var ideal_up := t_dir.rotated(fwd_n, ang).normalized()
	var cur_proj := _desired_up - fwd_n * _desired_up.dot(fwd_n)
	var cp2 := cur_proj.length_squared()
	cur_proj = cur_proj / sqrt(cp2) if cp2 > 1e-4 else cur_up
	var roll_diff := cur_proj.signed_angle_to(ideal_up, fwd_n)
	var max_step := dt * (2.5 + 3.0 * strength)
	return cur_proj.rotated(fwd_n, clampf(roll_diff, -max_step, max_step)).normalized()


# --- Movement Archetypes (Classic + Extended Fleet Orders) ------------------

## Public/HUD helper (used by Hud._draw_order_marker when player flies manually).
func _movement_goal() -> Dictionary:
	if not is_same(order, _cached_order):
		_unpack_order()
	var tgt := _ord_target
	if tgt == null or tgt.gone():
		tgt = ship.target
	if tgt != null and tgt.gone():
		tgt = null
	_movement_goal_into(0.0, ship.sim_pos, ship.velocity, ship.sim_basis, _ord_type, tgt)
	return {"pos": _move_pos, "vel": _move_vel, "speed": _move_speed, "urgency": _move_urgency}


func _movement_goal_into(dt: float, pos: Vector3, vel: Vector3, basis: Basis, otype: String, tgt: Ship) -> void:
	var fc := commander
	var axis := fc.axis if fc else -basis.z
	var fr := fc.frame() if fc else basis
	var fc_up := fc.up() if fc else Vector3.UP

	# Neural range modulation: range_aggr > 0 presses closer, < 0 pulls out to standoff.
	var range_mult := clampf(1.0 - 0.28 * _range_aggr, 0.65, 1.38)
	var mpos := pos
	var mvel := vel
	var mspd := 0.0
	var murg := 0.0
	var mslash := false

	match otype:
		"formation":
			var anchor := _ord_anchor
			if anchor == null or anchor.is_out() or anchor == ship:
				mpos = pos + axis * 5000.0
				mspd = 320.0
				murg = 1.0
			else:
				mpos = anchor.sim_pos + fr * _ord_offset
				if not _emcon_active and _shooter != null and _shooter_dist > 12000.0 and _shooter_dist < 52000.0:
					var w_amp := clampf(_shooter_dist * 0.14, 1800.0, 5500.0)
					mpos += (fr.x * cos(_corkscrew_phase * 0.50) + fr.y * sin(_corkscrew_phase * 0.33)) * (w_amp * _orbit_sign)
				mvel = anchor.velocity
				mspd = 950.0
				murg = 1.0

		"advance":
			var rng := (_ord_range if _ord_range >= 0.0 else 25000.0) * range_mult
			mpos = (fc.enemy_center if fc else pos + axis * 30000.0) - axis * rng
			# Oblique ~28-deg tack under long-range railgun threat so capitals & cruisers
			# don't burn dead-nose-on down enemy railgun barrels (gives instant lateral Epstein authority).
			if not _emcon_active and _shooter != null and _shooter_dist > 12000.0 and _shooter_dist < 52000.0:
				var d_goal := pos.distance_to(mpos)
				var tack_amp := clampf(maxf(d_goal * 0.55, 4500.0), 3500.0, 14000.0)
				mpos += (fr.x * cos(_corkscrew_phase * 0.42) + fr.y * sin(_corkscrew_phase * 0.29)) * (tack_amp * _orbit_sign)
			mvel = fc.enemy_velocity if fc else Vector3.ZERO
			mspd = _ord_speed if _ord_speed > 0.0 else 520.0
			murg = 1.0

		"standoff":
			if tgt != null:
				var rng := (_ord_range if _ord_range >= 0.0 else 18000.0) * range_mult
				var away := pos - tgt.sim_pos
				var d := away.length()
				away = away / maxf(d, 1.0)
				var lateral := away.cross(fc_up)
				var lat2 := lateral.length_squared()
				lateral = (lateral / sqrt(lat2) if lat2 > 1e-4 else fr.x) * _orbit_sign
				var lat_w := lerpf(0.22, 0.55, _flank_intensity)
				mpos = tgt.sim_pos + (away + lateral * lat_w).normalized() * rng
				# Oblique tack while closing to standoff range under long-range railgun threat
				# so capitals & cruisers never burn 0-deg nose-on down enemy railgun barrels.
				if not _emcon_active and _shooter != null and _shooter_dist > 12000.0 and _shooter_dist < 52000.0:
					var d_goal := pos.distance_to(mpos)
					var tack_amp := clampf(maxf(d_goal * 0.55, 4000.0), 3500.0, 14000.0)
					mpos += (fr.x * cos(_corkscrew_phase * 0.48) + fr.y * sin(_corkscrew_phase * 0.31)) * (tack_amp * _orbit_sign)
				mvel = fc.enemy_velocity if fc else tgt.velocity
				mspd = 720.0
				murg = clampf(absf(d - rng) / maxf(rng * 0.45, 1000.0), 0.0, 1.0)

		"kite":
			if tgt != null:
				var base_rng := (_ord_range if _ord_range >= 0.0 else 24000.0) * clampf(1.0 - 0.18 * _range_aggr, 0.82, 1.35)
				var away := pos - tgt.sim_pos
				var d := away.length()
				away = away / maxf(d, 1.0)
				var lat := _ord_side if _ord_has_side else away.cross(fc_up)
				var lat2 := lat.length_squared()
				lat = (lat / sqrt(lat2) if lat2 > 1e-4 else fr.x) * _orbit_sign
				var pressed := clampf((base_rng - d) / maxf(base_rng * 0.35, 1000.0), 0.0, 1.0)
				mpos = tgt.sim_pos + (away * (1.0 + 0.6 * pressed) + lat * 0.55).normalized() * base_rng
				if not _emcon_active and _shooter != null and _shooter_dist > 12000.0 and _shooter_dist < 52000.0:
					var d_goal := pos.distance_to(mpos)
					var tack_amp := clampf(maxf(d_goal * 0.50, 3500.0), 3000.0, 12000.0)
					mpos += (fr.x * cos(_corkscrew_phase * 0.46) + fr.y * sin(_corkscrew_phase * 0.31)) * (tack_amp * _orbit_sign)
				mvel = fc.enemy_velocity if fc else tgt.velocity
				mspd = 900.0
				murg = clampf(maxf(pressed * 1.1, absf(d - base_rng) / maxf(base_rng * 0.5, 1000.0)), 0.0, 1.0)

		"screen":
			var p := _ord_protect
			if p != null and not p.is_out():
				var off := _ord_offset if _ord_has_offset else Vector3(0, 0, -2500)
				var goal := p.sim_pos + fr * off
				if _ord_has_threat_axis:
					var slot_d := clampf(off.length(), 1500.0, 4000.0)
					var ta_goal := p.sim_pos + _ord_threat_axis * slot_d
					goal = goal.lerp(ta_goal, 0.45)
				mpos = goal
				mvel = p.velocity
				mspd = 900.0
				murg = clampf(pos.distance_to(goal) / 2800.0, 0.0, 1.0)

		"cover":
			var p := _ord_protect
			if p != null and not p.is_out():
				var ta := _ord_threat_axis
				if not _ord_has_threat_axis:
					ta = (tgt.sim_pos - p.sim_pos).normalized() if tgt != null else axis
				var stand := clampf(_ord_range if _ord_range >= 0.0 else 1450.0, 900.0, 3200.0)
				var goal := p.sim_pos + ta * stand + (fr * _ord_offset * 0.25 if _ord_has_offset else Vector3.ZERO)
				mpos = goal
				mvel = p.velocity
				mspd = 1150.0
				murg = clampf(pos.distance_to(goal) / 2200.0, 0.0, 1.0)

		"flank":
			if tgt != null:
				var side := _ord_side if _ord_has_side else fr.x * _orbit_sign
				var rng := (_ord_range if _ord_range >= 0.0 else 7000.0) * range_mult
				var weave := Vector3.ZERO
				if _is_strike:
					var up_w := side.cross(axis)
					var uw2 := up_w.length_squared()
					up_w = up_w / sqrt(uw2) if uw2 > 1e-4 else fr.y
					weave = up_w * (sin(_corkscrew_phase) * rng * 0.22 * _flank_intensity)
				var goal := tgt.sim_pos + side * rng + weave
				mpos = goal
				mvel = tgt.velocity
				mspd = lerpf(1100.0, 1750.0, _flank_intensity)
				murg = clampf(pos.distance_to(goal) / maxf(rng * 1.1, 1000.0), 0.0, 1.0)

		"pincer":
			if tgt != null:
				var side := _ord_side if _ord_has_side else fr.x * _orbit_sign
				var rng := (_ord_range if _ord_range >= 0.0 else 7500.0) * range_mult
				var to_ship := (pos - tgt.sim_pos).normalized()
				var goal: Vector3
				if to_ship.dot(side) < 0.35:
					goal = tgt.sim_pos + side * (rng * 1.45)
				else:
					var stern := -tgt.forward()
					var anvil_dir := (side * 0.72 + stern * 0.28).normalized()
					goal = tgt.sim_pos + anvil_dir * rng
				mpos = goal
				mvel = tgt.velocity
				mspd = lerpf(1250.0, 1850.0, _flank_intensity)
				murg = clampf(pos.distance_to(goal) / maxf(rng * 1.2, 1200.0), 0.0, 1.0)

		"ambush":
			if tgt != null:
				var side := _ord_side if _ord_has_side else fr.x * _orbit_sign
				var rng := _ord_range if _ord_range >= 0.0 else maxf(ship.stealth_range * 0.95, 6500.0)
				var goal: Vector3
				if _emcon_active:
					goal = tgt.sim_pos + side * (rng * 0.85)
					mspd = 850.0
				else:
					goal = tgt.sim_pos + side * (rng * 0.58 * range_mult)
					mspd = 1650.0
				mpos = goal
				mvel = tgt.velocity
				murg = clampf(pos.distance_to(goal) / maxf(rng, 1000.0), 0.0, 1.0)
				mslash = not _emcon_active and _is_strike

		"slash":
			if tgt != null:
				var side := _ord_side if _ord_has_side else fr.x * _orbit_sign
				var rng := (_ord_range if _ord_range >= 0.0 else 5500.0) * range_mult
				var pass_axis := side.cross(fc_up)
				var pa2 := pass_axis.length_squared()
				pass_axis = pass_axis / sqrt(pa2) if pa2 > 1e-4 else axis
				var cork_up := side.cross(pass_axis).normalized()
				var rel_pos := pos - tgt.sim_pos
				var along := rel_pos.dot(pass_axis)
				var dist_t := rel_pos.length()
				if dt > 0.0:
					_slash_timer -= dt
					if _slash_timer <= 0.0 and ((_slash_leg > 0.0 and along > rng * 1.15) or (_slash_leg < 0.0 and along < -rng * 1.15)):
						_slash_leg = -_slash_leg
						_slash_timer = 4.0
				var cork := (side * cos(_corkscrew_phase) + cork_up * sin(_corkscrew_phase)) * (rng * 0.45 * _flank_intensity)
				mpos = tgt.sim_pos + side * (rng * 0.65) + pass_axis * (_slash_leg * rng * 1.65) + cork
				mvel = tgt.velocity
				mspd = lerpf(1350.0, 2100.0, _flank_intensity)
				murg = clampf(dist_t / maxf(rng * 1.4, 1200.0), 0.0, 1.0)
				mslash = true

		"withdraw":
			var fs: Ship = fc.flagship if fc else null
			if fs == null or fs == ship or fs.is_out():
				mpos = pos - axis * 3000.0
				mvel = fc.own_velocity if fc else Vector3.ZERO
				mspd = 260.0
				murg = 1.0
			else:
				mpos = fs.sim_pos - axis * 12000.0
				mvel = fs.velocity
				mspd = 700.0
				murg = 1.0

	if _ord_speed > 10.0:
		mspd = _ord_speed

	# 2-ship hunter-killer wingman cohesion & cross-cover!
	var wing := _ord_wingman
	if wing != null and not wing.is_out() and wing != ship:
		var wpos := wing.sim_pos
		var sep := pos.distance_to(wpos)
		if _ord_wing_is_wingman:
			var wing_slot := wpos + fr * _ord_wing_offset
			var blend := clampf((sep - 550.0) / 2800.0, 0.18, 0.65)
			mpos = mpos.lerp(wing_slot, blend)
		elif sep > 3200.0:
			mpos = mpos.lerp(wpos, 0.18)

	_move_pos = mpos
	_move_vel = mvel
	_move_speed = mspd
	_move_urgency = murg
	_move_slash = mslash


# --- Gunnery with Neural Patience & EMCON Discipline ------------------------

## Realistic hull-silhouette aim point for AI railguns: distributes shots across
## the target's hull profile instead of drilling (0,0,0) reactor core every time,
## and widens further when the target is actively maneuvering.
func _ai_aim_point(t: Ship, gun_idx: int, shot_num: int) -> Vector3:
	var base_ap := t.aim_point()
	if t.hull_bounds.size.length_squared() < 1.0:
		return base_ap
	var h0 := hash(_aim_seed ^ (gun_idx * 7919) ^ (shot_num * 104729) ^ (maxi(t.battle_idx, 0) * 65537))
	var ux := (float(h0 & 1023) / 1023.0) * 2.0 - 1.0
	var uy := (float((h0 >> 10) & 1023) / 1023.0) * 2.0 - 1.0
	var uz := (float((h0 >> 20) & 1023) / 1023.0) * 2.0 - 1.0
	var jerk := _track_jerk_ema if t == _track_tgt else (t.accel.length() * 0.35)
	var evade_scale := clampf(0.32 + jerk * 0.008 + t.ang_vel.length() * 0.12, 0.32, 0.56)
	var sz := t.hull_bounds.size
	var local_off := Vector3(ux * sz.x * 0.38, uy * sz.y * 0.38, uz * sz.z * 0.44) * evade_scale
	return base_ap + t.sim_basis * local_off


## Maneuver-responsive angular tracking error (rad) added to AI railgun shots:
## straight-line flight stays punishable, while active RCS/throttle/roll evasion
## degrades the AI's firing solution realistically.
func _ai_rail_sigma(t: Ship, dist: float, muzzle: float) -> float:
	var jerk := _track_jerk_ema if t == _track_tgt else (t.accel.length() * 0.45)
	var tof := dist / maxf(muzzle, 1000.0)
	var lateral_uncert := 0.5 * jerk * tof * tof
	var maneuver_rad := clampf((lateral_uncert / maxf(dist, 250.0)) * 0.42, 0.0, 0.0042)
	var turn_rad := minf(t.ang_vel.length() * 0.00048, 0.0010)
	var base_rad := 0.00024
	return base_rad + maneuver_rad + turn_rad


func _gunnery(dt: float, pos: Vector3, vel: Vector3, basis: Basis, index: ShipIndex, fac: int,
		keel_face: Vector3, keel_mp: Vector3, keel_dist: float, keel_lead_fresh: bool, keel_off_bow: bool, parallel := false) -> void:
	var inv_basis := ship.sim_inv_basis
	var railguns := ship.railguns
	# Owner liveness was checked at update entry. All active mounts
	# share the same station factor until the main-thread commit.
	var station_factor := -1.0
	for ri in railguns.size():
		var r: Railgun = railguns[ri]
		if not r.module.functional():
			r.cmd_dir = Vector3.ZERO
			continue

		if station_factor < 0.0 and r.charge >= 1.0 and not _emcon_active:
			station_factor = ship.weapons_station_factor()
		var ready := r.charge >= 1.0 and station_factor > 0.0
		if r.kind == "keel":
			# Keel guns never traverse (r.cmd_dir is unused); skip all lead math unless ready to fire!
			var t := ship.target
			if t == null:
				continue
			if _emcon_active:
				_dbg("emcon")
				continue
			if not ready:
				_dbg("not_ready")
				continue
			if r == _keel and keel_off_bow:
				# Already know bow is >8 deg off cached lead or target out of range; cannot fire this tick.
				_dbg("aim" if keel_face != Vector3.ZERO else "range")
				continue
			var mp: Vector3
			var dist: float
			var lead: Vector3
			var t_acc: Vector3 = _track_accel if t == _track_tgt else (t.accel * 0.55)
			if r == _keel and keel_lead_fresh:
				mp = keel_mp
				dist = keel_dist
				lead = keel_face
			else:
				mp = r.muzzle_world()
				var ap := _ai_aim_point(t, ri, r.shots)
				var d2 := mp.distance_squared_to(ap)
				if d2 > r.max_range * r.max_range:
					_dbg("range")
					continue
				dist = sqrt(d2)
				lead = Ballistics.lead_dir(mp, vel, ap, t.velocity, t_acc, r.muzzle_speed)
			if lead == Vector3.ZERO:
				continue
			if dist > r.max_range:
				_dbg("range")
				continue
			var base_tol := maxf(atan2(t.radius * 0.35, dist), 0.0006)
			var tol := base_tol * lerpf(0.65, 1.35, _fire_commit)
			if r.aim_error(lead) >= tol:
				_dbg("aim")
				continue
			if parallel:
				var extra_sig := _ai_rail_sigma(t, dist, r.muzzle_speed)
				_pending_fires.append([r, lead, extra_sig, mp, t.aim_point()])
			else:
				if not _line_clear(mp, t.aim_point(), index, fac):
					_dbg("blocked")
					continue
				var extra_sig := _ai_rail_sigma(t, dist, r.muzzle_speed)
				_dbg("fired" if r.fire(lead, extra_sig) else "masked")
		else:
			# Turret railgun: cache target selection (~3 Hz, invalidated immediately if dead/hidden).
			var t: Ship = _turret_tgts[ri]
			_turret_tgt_t[ri] -= dt
			if t == null or t.gone() or _turret_tgt_t[ri] <= 0.0:
				_turret_tgt_t[ri] = TURRET_TGT_PERIOD
				t = _turret_target(r, pos, inv_basis, index, fac)
				_turret_tgts[ri] = t
			if t == null:
				r.cmd_dir = Vector3.ZERO
				continue

			# Cheap ship-center range check before touching turret muzzle_world() or Ballistics.lead_dir()!
			var max_r := r.max_range
			var approx_d2 := pos.distance_squared_to(t.sim_pos)
			var margin_r := max_r + ship.radius + t.radius
			var out_of_range := approx_d2 > margin_r * margin_r
			var t_acc: Vector3 = _track_accel if t == _track_tgt else (t.accel * 0.55)

			# While out of range, charging (<78%), under EMCON, or slewing >3.4 deg off target:
			# update turret lead at 7-12 Hz instead of 60 Hz (0.4 rad/s traverse is completely smooth!).
			var defer_lead := out_of_range or _emcon_active or (not ready and r.charge < 0.78)
			if not defer_lead and r.cmd_dir != Vector3.ZERO:
				defer_lead = (basis * r.aim_local).dot(r.cmd_dir) < 0.9982   # > 3.4 deg
			if defer_lead:
				_turret_lead_t[ri] -= dt
				if _turret_lead_t[ri] <= 0.0:
					_turret_lead_t[ri] = TURRET_OOR_LEAD if out_of_range else TURRET_SLEW_LEAD
					var mp_c := r.muzzle_world()
					var ap_c := _ai_aim_point(t, ri, r.shots)
					var d2_c := mp_c.distance_squared_to(ap_c)
					var pre_r := max_r * 1.25
					if d2_c <= pre_r * pre_r:
						var ld_c := Ballistics.lead_dir(mp_c, vel, ap_c, t.velocity, t_acc, r.muzzle_speed)
						if ld_c != Vector3.ZERO:
							r.cmd_dir = ld_c
					elif d2_c > 1.0:
						r.cmd_dir = (ap_c - mp_c) / sqrt(d2_c)
				if _emcon_active:
					_dbg("emcon")
				elif not ready:
					_dbg("not_ready")
				elif out_of_range:
					_dbg("range")
				else:
					_dbg("aim")
				continue

			# Near firing solution (within 3.4 deg, in range, >=78% charge): full 60 Hz lagged lead!
			var mp := r.muzzle_world()
			var ap := _ai_aim_point(t, ri, r.shots)
			var d2 := mp.distance_squared_to(ap)
			var dist := sqrt(d2)
			var lead := Ballistics.lead_dir(mp, vel, ap, t.velocity, t_acc, r.muzzle_speed)
			if lead == Vector3.ZERO:
				continue
			r.cmd_dir = lead
			if not ready:
				_dbg("not_ready")
				continue
			if dist > max_r:
				_dbg("range")
				continue
			# Neural lead-patience: patient at long range vs small agile targets,
			# eager snap-fire at close range or against massive capitals.
			var base_tol := maxf(atan2(t.radius * 0.35, dist), 0.0006)
			var tol := base_tol * lerpf(0.65, 1.35, _fire_commit)
			if r.aim_error(lead) >= tol:
				_dbg("aim")
				continue
			if parallel:
				var extra_sig := _ai_rail_sigma(t, dist, r.muzzle_speed)
				_pending_fires.append([r, lead, extra_sig, mp, ap])
			else:
				if not _line_clear(mp, ap, index, fac):
					_dbg("blocked")
					continue
				var extra_sig := _ai_rail_sigma(t, dist, r.muzzle_speed)
				_dbg("fired" if r.fire(lead, extra_sig) else "masked")


func _dbg(k: String) -> void:
	if Game.autotest:
		dbg[k] = dbg.get(k, 0) + 1


static var _native_ai_checked := false
static var _native_ai_ok := false

static func warm_native() -> void:
	if not _native_ai_checked or (not _native_ai_ok and ClassDB.class_exists(&"FleetBroadphase")):
		_native_ai_checked = true
		_native_ai_ok = OS.get_environment("FLIP_NO_NATIVE") != "1" \
			and ClassDB.class_has_method(&"FleetBroadphase", &"ai_line_clear") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"ai_turret_cands") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"ai_nearest_pos")


static func _has_native_ai() -> bool:
	return _native_ai_ok


func _turret_target(r: Railgun, pos: Vector3, inv: Basis, index: ShipIndex, fac: int, allow_native := false) -> Ship:
	var pt := ship.target
	var mp := r.muzzle_world()
	if pt != null and not pt.gone():
		var rel := pt.sim_pos - mp
		var d2 := rel.length_squared()
		if d2 > 1.0:
			var d := sqrt(d2)
			if r.turret_can_engage(inv * (rel / d), d):
				return pt
	var efac := 1 - fac
	var epos: PackedVector3Array = index.seen_pos[efac]
	var eships: Array = index.seen[efac]
	var rnorm := r.normal
	var en := epos.size()
	if en >= 24 and (allow_native or not _defer_pilot) and _has_native_ai():
		var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"ai_turret_cands",
			pos, mp, inv.x, inv.y, inv.z, rnorm, Railgun.TURRET_ARC_COS, r.max_range, epos)
		if res is PackedInt32Array:
			var cands: PackedInt32Array = res
			for k in cands.size():
				var idx_e := cands[k]
				var rel := epos[idx_e] - mp
				var rd := rel.length()
				if rd > 1.0:
					var ldir := inv * (rel / rd)
					if ldir.dot(rnorm) >= Railgun.TURRET_ARC_COS and r.turret_can_engage(ldir, rd):
						return eships[idx_e]
			return pt
	var best: Ship = null
	var best_d2 := r.max_range * r.max_range
	for i in en:
		var op := epos[i]
		var d2 := op.distance_squared_to(pos)
		if d2 < best_d2:
			var rel := op - mp
			var rd2 := rel.length_squared()
			if rd2 > 1.0:
				var rd := sqrt(rd2)
				var ldir := inv * (rel / rd)
				if ldir.dot(rnorm) >= Railgun.TURRET_ARC_COS and r.turret_can_engage(ldir, rd):
					best_d2 = d2
					best = eships[i]
	return best if best != null else pt


## Don't shoot through friendlies (100% Packed*Array zero-contention segment reject).
func _line_clear(from: Vector3, to: Vector3, index: ShipIndex, fac: int, allow_native := false) -> bool:
	var apos: PackedVector3Array = index.alive_pos[fac]
	var arad: PackedFloat32Array = index.alive_rad[fac]
	var an := apos.size()
	if an >= 24 and (allow_native or not _defer_pilot) and _has_native_ai():
		var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"ai_line_clear",
			from, to, ship.sim_pos, index.max_radius, apos, arad)
		if res is PackedInt32Array and (res as PackedInt32Array).size() == 1:
			return res[0] != 0
	var ab := to - from
	var l2 := ab.length_squared()
	if l2 < 1e-6:
		return true
	var inv_l2 := 1.0 / l2
	var self_p := ship.sim_pos
	var pad := index.max_radius * 1.25
	var lo_x := minf(from.x, to.x) - pad
	var hi_x := maxf(from.x, to.x) + pad
	var lo_y := minf(from.y, to.y) - pad
	var hi_y := maxf(from.y, to.y) + pad
	var lo_z := minf(from.z, to.z) - pad
	var hi_z := maxf(from.z, to.z) + pad
	for i in an:
		var op := apos[i]
		if op.x < lo_x or op.x > hi_x or op.y < lo_y or op.y > hi_y or op.z < lo_z or op.z > hi_z:
			continue
		if op == self_p:
			continue
		var ap := op - from
		var u := clampf(ap.dot(ab) * inv_l2, 0.0, 1.0)
		var diff := ap - ab * u
		var clear_r := arad[i] * 1.2
		if diff.length_squared() < clear_r * clear_r:
			return false
	return true
