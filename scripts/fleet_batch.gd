class_name FleetBatch
extends RefCounted
## Orchestrates native C++/WASM batch simulation kernels in FleetBroadphase
## (kinematics, incoming-railgun evasion, threat scanning, and PDC stepping)
## using pre-allocated Packed*Arrays for zero per-tick heap churn.

const G := 9.81

static var _EMPTY_V3 := PackedVector3Array()
var _EMPTY_I32 := PackedInt32Array()
var _EMPTY_F32 := PackedFloat32Array()

var has_kinematics := false
var has_kinematics_v2 := false
var has_evade_rail := false
var has_threats := false
var has_pdc_step := false
var has_pdc_fleet := false
var has_pilot_evade := false
var has_pilot_sync := false
var has_sweep_box := false
var _has_hit_box_idx := false
var _has_kinetic_surf := false
var _has_kinetic_eval := false
var _has_pdc_prepass := false
var _has_pdc_prepass_v2 := false
var _has_dmg_res := false
var _has_pdc_eval_batch := false
var _has_pdc_lost_cuts := false
var _has_pdc_spall_only := false
var _has_pdc_hull_tri := false
var has_mlp_batch := false
var _has_kinetic_ray_ship := false
var _surf_cls_map: Dictionary = {}
var _surf_cls_inited: Dictionary = {}
var has_torp_step := false
var has_crew_fleet := false
var has_railguns := false
var has_rail_fleet := false
var has_ai_fleet := false
var pdc_fleet_ready := false
var rail_fleet_ready := false
var crew_fleet_ready := false
var ai_fleet_ready := false
var fleet_pose_valid := false
var _pf_kin_synced := false
var _k_aim_off := PackedVector3Array()
var _k_box_ver := PackedInt32Array()
var _k_unpack_ids := PackedInt32Array()
var _k_pose_one_ok := false
var _k_pose_batch_ok := false

# --- Batch railgun scratch buffers ---
var _rg_refs: Array[Railgun] = []
var _rg_ships: Array[Ship] = []
var _rg_sidx := PackedInt32Array()
var _rg_flags := PackedInt32Array()
var _rg_sc := PackedFloat32Array()
var _rg_aim := PackedVector3Array()
var _rg_cmd := PackedVector3Array()
var _rg_norm := PackedVector3Array()
var _rg_stow := PackedVector3Array()
var _rg_lpos := PackedVector3Array()
var _rg_mounts: Array[Railgun] = []
var _rg_dirty: Array[Railgun] = []
var _rg_sh_flags := PackedInt32Array()
var _rg_sh_pwr := PackedFloat32Array()
var _rg_sh_gf := PackedFloat32Array()
var _rg_d_ids := PackedInt32Array()
var _rg_d_chg := PackedFloat32Array()
var _rg_d_eff := PackedFloat32Array()
var _rg_d_cmd := PackedVector3Array()
var _rg_d_fl := PackedInt32Array()
var _rg_tick := 0

# --- Persistent CrewFleet buffers ---
var _cf_sh_idxs := PackedInt32Array()
var _cf_sh_refs: Array[Ship] = []
var _cf_dts := PackedFloat64Array()
var _cf_gs := PackedFloat32Array()
var _cf_juiced := PackedInt32Array()
var _cf_mrecs := PackedFloat32Array()
var _cf_vacs := PackedInt32Array()
var _cf_sync_flts := PackedFloat32Array()
var _cf_sync_flags := PackedInt32Array()
var _cf_ship_cnt := PackedInt32Array()
var _cf_ship_cap := PackedInt32Array()

# --- Pilot + Evade scratch buffers ---
var _pe_ships: Array[Ship] = []
var _pe_dirty_ships: Array[Ship] = []
var _pe_dt_arr := PackedFloat32Array([0.0])
var _pe_all_idx := PackedInt32Array()
var _pe_all_fl := PackedInt32Array()
var _pe_cache_n := 0
var _pe_mpos := PackedVector3Array()
var _pe_mvel := PackedVector3Array()
var _pe_gface := PackedVector3Array()
var _pe_wup := PackedVector3Array()
var _pe_avoid := PackedVector3Array()
var _pe_jloc := PackedVector3Array()
var _pe_flags := PackedInt32Array()
var _pe_sp := PackedFloat32Array()

# --- Persistent PdcFleet buffers ---
var _pf_mounts: Array[PDC] = []
var _pf_ship_off := PackedInt32Array()
var _pf_ship_cnt := PackedInt32Array()
var _pf_box_ver := PackedInt32Array()
var _pf_pdc_ver := PackedInt32Array()
var _pf_tick := 0
var _pf_acc := PackedVector3Array()
var _pf_aim := PackedVector3Array()
var _pf_bx := PackedVector3Array()
var _pf_by := PackedVector3Array()
var _pf_bz := PackedVector3Array()
var _pf_prot := PackedInt32Array()
var _pf_flags := PackedInt32Array()
var _pf_sc := PackedFloat32Array()
var _pf_sync_ids := PackedInt32Array()
var _pf_sync_eff := PackedFloat32Array()
var _pf_sync_ammo := PackedInt32Array()
var _pf_tri_ids := PackedInt32Array()
var _pf_tri_ok := PackedInt32Array()

# --- Kinematics scratch buffers ---
var _k_pos := PackedVector3Array()
var _k_bx := PackedVector3Array()
var _k_by := PackedVector3Array()
var _k_bz := PackedVector3Array()
var _k_vel := PackedVector3Array()
var _k_ang := PackedVector3Array()
var _k_pf := PackedVector3Array()
var _k_cf := PackedVector3Array()
var _k_cu := PackedVector3Array()
var _k_cr := PackedVector3Array()
var _k_flags := PackedInt32Array()
var _k_sc := PackedFloat32Array()

# --- Railgun evasion scratch buffers ---
var _ev_ships: Array[Ship] = []
var _ev_pos := PackedVector3Array()
var _ev_vel := PackedVector3Array()
var _ev_bx := PackedVector3Array()
var _ev_by := PackedVector3Array()
var _ev_bz := PackedVector3Array()
var _ev_aplan := PackedVector3Array()
var _ev_fac := PackedInt32Array()
var _ev_idx := PackedInt32Array()
var _ev_sp := PackedFloat32Array()

# --- Threat scan scratch buffers ---
var _th_ships: Array[Ship] = []
var _th_sidx := PackedInt32Array()
var _th_fac := PackedInt32Array()
var _th_prot := PackedInt32Array()
var _th_flags := PackedInt32Array()
var _th_ally := PackedFloat32Array()
var _th_reach := PackedFloat32Array()
var _th_sh_out := PackedInt32Array()

# --- PDC batch step scratch buffers ---
var _ps_ships: Array[Ship] = []
var _ps_pos := PackedVector3Array()
var _ps_vel := PackedVector3Array()
var _ps_bx := PackedVector3Array()
var _ps_by := PackedVector3Array()
var _ps_bz := PackedVector3Array()
var _ps_dlo := PackedVector3Array()
var _ps_dhi := PackedVector3Array()
var _ps_boff := PackedInt32Array()
var _ps_bcnt := PackedInt32Array()
var _ps_rad := PackedFloat32Array()
var _ps_sq := PackedFloat32Array()
var _ps_box_lo := PackedVector3Array()
var _ps_box_hi := PackedVector3Array()

var _pm_mounts: Array[PDC] = []
var _pm_ship := PackedInt32Array()
var _pm_norm := PackedVector3Array()
var _pm_stow := PackedVector3Array()
var _pm_piv := PackedVector3Array()
var _pm_aim := PackedVector3Array()
var _pm_cwant := PackedVector3Array()
var _pm_lcdir := PackedVector3Array()
var _pm_tpos := PackedVector3Array()
var _pm_tvel := PackedVector3Array()
var _pm_tacc := PackedVector3Array()
var _pm_lposed := PackedVector3Array()
var _pm_flags := PackedInt32Array()
var _pm_ints := PackedInt32Array()
var _pm_flts := PackedFloat32Array()

# --- Torpedo batch step scratch buffers ---
var _tp_pos := PackedVector3Array()
var _tp_vel := PackedVector3Array()
var _tp_jink := PackedVector3Array()
var _tp_sc := PackedFloat32Array()
var _tp_int := PackedInt32Array()
var _tp_sh_pos := PackedVector3Array()
var _tp_sh_prev := PackedVector3Array()
var _tp_sh_vel := PackedVector3Array()
var _tp_sh_acc := PackedVector3Array()
var _tp_sh_aim := PackedVector3Array()
var _tp_sh_sc := PackedFloat32Array()
var _tp_sh_fl := PackedInt32Array()
var _tp_dirty_ships: Array[Ship] = []
var _tp_fr_pos := PackedVector3Array()
var _tp_fr_rad := PackedFloat32Array()
var _kin_tick := 0
var _k_push_one_ok := false
var _k_pos_vel_ok := false
var _pf_export_ok := false


func _init() -> void:
	refresh_caps()


func refresh_caps() -> void:
	if OS.get_environment("FLIP_NO_NATIVE") == "1" or not ClassDB.class_exists(&"FleetBroadphase"):
		has_kinematics = false
		has_kinematics_v2 = false
		has_evade_rail = false
		has_threats = false
		has_pdc_step = false
		has_pdc_fleet = false
		has_pilot_evade = false
		has_pilot_sync = false
		has_sweep_box = false
		has_torp_step = false
		has_crew_fleet = false
		has_railguns = false
		has_rail_fleet = false
		_has_pdc_lost_cuts = false
		_has_pdc_spall_only = false
		_has_pdc_hull_tri = false
		has_mlp_batch = false
		return
	has_kinematics = ClassDB.class_has_method(&"FleetBroadphase", &"batch_kinematics")
	has_kinematics_v2 = ClassDB.class_has_method(&"FleetBroadphase", &"batch_kinematics_v2")
	has_evade_rail = ClassDB.class_has_method(&"FleetBroadphase", &"batch_evade_rail")
	has_threats = ClassDB.class_has_method(&"FleetBroadphase", &"batch_threats")
	has_pdc_step = ClassDB.class_has_method(&"FleetBroadphase", &"batch_pdc_step")
	has_pdc_fleet = ClassDB.class_has_method(&"FleetBroadphase", &"pdc_step_fleet")
	has_pilot_evade = ClassDB.class_has_method(&"FleetBroadphase", &"batch_pilot_and_evade")
	has_pilot_sync = ClassDB.class_has_method(&"FleetBroadphase", &"pilot_sync")
	has_sweep_box = ClassDB.class_has_method(&"FleetBroadphase", &"sweep_ship_box")
	_has_hit_box_idx = ClassDB.class_has_method(&"FleetBroadphase", &"hit_box_index")
	_has_kinetic_surf = ClassDB.class_has_method(&"FleetBroadphase", &"kinetic_surface_query") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_register_class_chunks") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_sync_ship_surface")
	_has_kinetic_ray_ship = ClassDB.class_has_method(&"FleetBroadphase", &"kinetic_ray_path_ship") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_sync_ship_ray")
	_has_kinetic_eval = _has_kinetic_surf and _has_kinetic_ray_ship \
		and ClassDB.class_has_method(&"FleetBroadphase", &"kinetic_eval_entry") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"kinetic_far_and_spall")
	_has_pdc_prepass = _has_kinetic_eval \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_register_class_mesh") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_sync_ship_chunks") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_sync_ship_mesh") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"batch_pdc_prepass") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"kinetic_spall_one")
	_has_pdc_prepass_v2 = _has_pdc_prepass \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_register_class_solids") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"batch_pdc_prepass_v2") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_eval_pre_entry") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_eval_pre_far_spall")
	_has_pdc_eval_batch = _has_pdc_prepass_v2 \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_eval_pre_entries_batch")
	_has_pdc_lost_cuts = _has_pdc_eval_batch \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_sync_ship_lost_cuts")
	_has_pdc_spall_only = _has_pdc_prepass_v2 \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_eval_spall_only")
	_has_dmg_res = _has_pdc_spall_only \
		and ClassDB.class_has_method(&"FleetBroadphase", &"dmg_init_ship") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"dmg_sync_dyn")
	_has_pdc_hull_tri = has_pdc_fleet \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_register_class_hull_tri") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_set_ship_cls_ids")
	has_mlp_batch = ClassDB.class_has_method(&"FleetBroadphase", &"mlp_forward_batch")
	has_torp_step = ClassDB.class_has_method(&"FleetBroadphase", &"batch_step_torpedoes")
	has_crew_fleet = ClassDB.class_has_method(&"FleetBroadphase", &"crew_step_fleet")
	has_railguns = ClassDB.class_has_method(&"FleetBroadphase", &"batch_railguns")
	has_rail_fleet = ClassDB.class_has_method(&"FleetBroadphase", &"rail_init_fleet") and ClassDB.class_has_method(&"FleetBroadphase", &"rail_step_fleet")
	has_ai_fleet = has_rail_fleet and has_pdc_fleet \
		and ClassDB.class_has_method(&"FleetBroadphase", &"ai_init_fleet") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"ai_sync_state") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"ai_sync_rail_shots") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"ai_step_tactical_batch")
	_k_pose_one_ok = ClassDB.class_has_method(&"FleetBroadphase", &"fleet_pose_one")
	_k_pose_batch_ok = ClassDB.class_has_method(&"FleetBroadphase", &"fleet_pose_batch")
	_k_push_one_ok = ClassDB.class_has_method(&"FleetBroadphase", &"fleet_pose_push_one")
	_k_pos_vel_ok = ClassDB.class_has_method(&"FleetBroadphase", &"fleet_pose_pos_vel")
	_pf_export_ok = ClassDB.class_has_method(&"FleetBroadphase", &"pdc_export_ship")


## Pulls a single ship's exact kinematics pose from C++ g_fleet_pose on demand.
func sync_ship_pose(s: Ship, sync_node := false) -> void:
	if not fleet_pose_valid or not _k_pose_one_ok or s.battle_idx < 0:
		return
	var in_phys := Engine.is_in_physics_frame()
	var was_stale := s._xf_stale or s._prev_stale or (s._pose_tick < _kin_tick - 1)
	if s._pose_tick == _kin_tick and not s._prev_stale:
		if sync_node and (s._xf_stale or s._proc_interp_hold):
			if in_phys:
				if s._proc_interp_hold:
					s._proc_interp_hold = false
					s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
					_suppress_shutter_if_near(s)
				s.transform = Transform3D(s.prev_basis, s.prev_position)
				s.reset_physics_interpolation()
				s.transform = Transform3D(s.sim_basis, s.sim_pos)
				s._xf_stale = false
			else:
				var frac := Engine.get_physics_interpolation_fraction()
				var ib := s.prev_basis if frac <= 0.0 else (s.sim_basis if frac >= 1.0 else (Basis(s.prev_basis.get_rotation_quaternion().slerp(s.sim_basis.get_rotation_quaternion(), frac)) if s.prev_basis != s.sim_basis else s.sim_basis))
				if not s._proc_interp_hold:
					s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
					s._proc_interp_hold = true
				s.transform = Transform3D(ib, s.prev_position.lerp(s.sim_pos, frac))
				s._xf_stale = false
		return
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"fleet_pose_one", s.battle_idx)
	if not (res is PackedVector3Array) or (res as PackedVector3Array).size() < 10:
		return
	var v3: PackedVector3Array = res
	var np := v3[0]
	var nb := Basis(v3[1], v3[2], v3[3])
	var prev_p := v3[6]
	var prev_b := Basis(v3[10], v3[11], v3[12]) if v3.size() >= 13 else nb
	s.prev_position = prev_p
	s.prev_basis = prev_b
	s.sim_pos = np
	s.sim_basis = nb
	s.sim_inv_basis = nb.transposed()
	s.velocity = v3[4]
	s.ang_vel = v3[5]
	s.accel = v3[7]
	var scv := v3[8]
	s.g_load = scv.x
	s.drive_g = scv.y
	s._throttle_vis = scv.z
	s._ang_accel_local = v3[9]
	s._pose_tick = _kin_tick
	s._prev_stale = false
	s._sim_synced = true
	if sync_node:
		if in_phys:
			var need_rst := was_stale or s._proc_interp_hold
			if s._proc_interp_hold:
				s._proc_interp_hold = false
				s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
				_suppress_shutter_if_near(s)
			if need_rst:
				s.transform = Transform3D(prev_b, prev_p)
				s.reset_physics_interpolation()
			s.transform = Transform3D(nb, np)
			s._xf_stale = false
		else:
			var frac := Engine.get_physics_interpolation_fraction()
			var ib := prev_b if frac <= 0.0 else (nb if frac >= 1.0 else (Basis(prev_b.get_rotation_quaternion().slerp(nb.get_rotation_quaternion(), frac)) if prev_b != nb else nb))
			if not s._proc_interp_hold:
				s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
				s._proc_interp_hold = true
			s.transform = Transform3D(ib, prev_p.lerp(np, frac))
			s._xf_stale = false
	else:
		s._xf_stale = true


## Computes a ship's exact interpolated world Transform3D from C++ g_fleet_pose
## without mutating Node3D.transform or calling reset_physics_interpolation() in _process.
func get_ship_interpolated_pose(s: Ship) -> Transform3D:
	if not fleet_pose_valid or not _k_pose_one_ok or s.battle_idx < 0:
		return s.get_global_transform_interpolated() if s.is_physics_interpolated_and_enabled() else s.global_transform
	if s._pose_tick != _kin_tick or s._prev_stale:
		sync_ship_pose(s, false)
	var frac := Engine.get_physics_interpolation_fraction()
	var ib := s.prev_basis if frac <= 0.0 else (s.sim_basis if frac >= 1.0 else (Basis(s.prev_basis.get_rotation_quaternion().slerp(s.sim_basis.get_rotation_quaternion(), frac)) if s.prev_basis != s.sim_basis else s.sim_basis))
	return Transform3D(ib, s.prev_position.lerp(s.sim_pos, frac))


func _suppress_shutter_if_near(s: Ship) -> void:
	if s.battle != null and s.battle.camera != null and s.sim_pos.distance_squared_to(s.battle.camera.global_position) < 25000000.0:
		ShipBuilder._ORBITAL_LENS.suppress_shutter(2)


## Pushes a single modified ship's pose/velocity/ang_vel into authoritative C++
## g_fleet_pose + g_pm_pose without invalidating or rewinding the rest of the fleet.
func push_ship_pose(s: Ship) -> void:
	if not fleet_pose_valid or s.battle_idx < 0:
		return
	var si := s.battle_idx
	if (s._prev_stale or s._pose_tick != _kin_tick) and _k_pose_one_ok:
		var pres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"fleet_pose_one", si)
		if pres is PackedVector3Array and (pres as PackedVector3Array).size() >= 10:
			var pv3: PackedVector3Array = pres
			s.prev_position = pv3[6]
			s.prev_basis = Basis(pv3[10], pv3[11], pv3[12]) if pv3.size() >= 13 else Basis(pv3[1], pv3[2], pv3[3])
			s._prev_stale = false
	if si < _k_flags.size():
		var fl := _k_flags[si]
		if s.alive: fl |= 1
		else: fl &= ~1
		if s.derelict: fl |= 2
		else: fl &= ~2
		_k_flags[si] = fl
	if si < _pf_flags.size():
		if not s.alive:
			_pf_flags[si] = 2 | 64
		elif s.derelict:
			_pf_flags[si] |= 2
	if si < _rg_sh_flags.size():
		if not s.alive or s.derelict:
			_rg_sh_flags[si] = 0
		for r in s.railguns:
			if r._rg_id >= 0:
				r._rg_dirty_mask |= 4
				mark_rail_dirty(r)
	RenderLod.mark_ship_dirty(s)
	if _k_push_one_ok:
		var gb := s.sim_basis
		var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"fleet_pose_push_one",
			si, s.sim_pos, s.prev_position, s.velocity,
			gb.x, gb.y, gb.z, s.ang_vel, s._prev_face, s._aim_offset)
		if res is PackedInt32Array and (res as PackedInt32Array).size() == 1 and res[0] != 0:
			s._pose_tick = _kin_tick
			return
	if s.battle != null:
		sync_all_sim_poses(s.battle.ships)
	fleet_pose_valid = false


var _pb_ids := PackedInt32Array()

## Pulls exact [pos, basis, vel, ang_vel] for a subset of ships in 1 native call
## (keeps distant AI ships at 0.0 deg orientation error before parallel AI workers).
func sync_ship_poses_batch(ships_list: Array[Ship]) -> void:
	if not fleet_pose_valid or not _k_pose_batch_ok or ships_list.is_empty():
		return
	var k_n := ships_list.size()
	_pb_ids.resize(k_n)
	var kt := _kin_tick
	var need := 0
	for i in k_n:
		var s := ships_list[i]
		if s._pose_tick != kt and s.battle_idx >= 0:
			_pb_ids[need] = s.battle_idx
			need += 1
	if need == 0:
		return
	if need != k_n:
		_pb_ids.resize(need)
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"fleet_pose_batch", _pb_ids)
	if not (res is PackedVector3Array) or (res as PackedVector3Array).size() != need * 6:
		return
	var v3: PackedVector3Array = res
	var wi := 0
	for i in k_n:
		var s := ships_list[i]
		if s._pose_tick == kt or s.battle_idx < 0:
			continue
		var o := wi * 6
		wi += 1
		var nb := Basis(v3[o + 1], v3[o + 2], v3[o + 3])
		s.sim_pos = v3[o]
		s.sim_basis = nb
		s.sim_inv_basis = nb.transposed()
		s.velocity = v3[o + 4]
		s.ang_vel = v3[o + 5]
		s._pose_tick = kt
		s._sim_synced = true
		s._xf_stale = true
		s._prev_stale = true


## Pulls authoritative sim_pos + velocity for all ships in 1 contiguous C++ memcpy
## (used by ShipIndex.rebuild so spatial queries, commander, HUD, and torpedoes stay exact).
func fetch_all_pos_vel(n: int) -> PackedVector3Array:
	if not fleet_pose_valid or not _k_pos_vel_ok or n <= 0:
		return _EMPTY_V3
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"fleet_pose_pos_vel")
	if res is PackedVector3Array and (res as PackedVector3Array).size() == n * 2:
		return res
	return _EMPTY_V3


func sync_all_sim_poses(ships: Array[Ship]) -> void:
	if not fleet_pose_valid or not _k_pos_vel_ok:
		return
	var n := ships.size()
	if n == 0:
		return
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"fleet_pose_pos_vel")
	if not (res is PackedVector3Array) or (res as PackedVector3Array).size() != n * 2:
		return
	var v3: PackedVector3Array = res
	for i in n:
		var s := ships[i]
		s.sim_pos = v3[i]
		s.velocity = v3[n + i]
		s._sim_synced = true


## Synchronizes native PDC mount state across multiplayer ownership handoffs.
func sync_pdc_ownership(s: Ship, to_human: bool) -> void:
	if not pdc_fleet_ready or s == null or s.battle_idx < 0 or s.battle_idx >= _pf_ship_off.size():
		return
	var si := s.battle_idx
	var moff := _pf_ship_off[si]
	var mcnt := _pf_ship_cnt[si]
	if mcnt <= 0:
		return
	if to_human:
		if not _pf_export_ok:
			return
		var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_export_ship", si)
		if res is PackedFloat32Array and (res as PackedFloat32Array).size() == mcnt * 5:
			var out: PackedFloat32Array = res
			for k in mcnt:
				var p := _pf_mounts[moff + k]
				var o := k * 5
				p.ammo = int(out[o])
				p._cd = out[o + 1]
				p.aim_local = Vector3(out[o + 2], out[o + 3], out[o + 4])
				p._pose_dirty_vis = true
	else:
		var ids := PackedInt32Array(); ids.resize(mcnt)
		var effs := PackedFloat32Array(); effs.resize(mcnt)
		var ammos := PackedInt32Array(); ammos.resize(mcnt)
		var intact_bus := s.structure.attached == s._full_mask
		for k in mcnt:
			var mi := moff + k
			var p := _pf_mounts[mi]
			ids[k] = mi
			effs[k] = -1.0 if p.module.detached else (p.module.efficiency() if (intact_bus or s.has_reactor_power(p.mount_section)) else 0.0)
			ammos[k] = p.ammo
		ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_mounts", ids, effs, ammos)


## Batch-integrates rotation & translation for all ships in 1 native call.
func run_kinematics(ships: Array[Ship], dt: float, sh_pos_out := PackedVector3Array(), sh_vel_out := PackedVector3Array(), hold_ctl := false) -> bool:
	if not has_kinematics:
		return false
	var n := ships.size()
	if n == 0:
		fleet_pose_valid = false
		return true
	var need_init_aim := _k_pos.size() != n or _k_aim_off.size() != n or _k_box_ver.size() != n
	if need_init_aim:
		_k_pos.resize(n); _k_bx.resize(n); _k_by.resize(n); _k_bz.resize(n)
		_k_vel.resize(n); _k_ang.resize(n); _k_pf.resize(n)
		_k_cf.resize(n); _k_cu.resize(n); _k_cr.resize(n)
		_k_aim_off.resize(n); _k_box_ver.resize(n)
		_k_flags.resize(n); _k_sc.resize(n * 8)
		for i in n:
			_k_aim_off[i] = ships[i]._aim_offset
			_k_box_ver[i] = ships[i]._boxes_ver
	_kin_tick += 1
	var kt := _kin_tick
	var use_v2 := has_kinematics_v2
	var use_pose_in := use_v2 and fleet_pose_valid and not need_init_aim and not Net.is_multiplayer()
	var super_n := n >= 600
	var sparse_in := super_n and use_pose_in and (hold_ctl or n >= 1200)
	var ref_mask := 15 if super_n else 7
	if sparse_in:
		# Fast super-fleet input pass: refresh rotating 1/32 (1k) or 1/16 efficiency slice + player ship.
		var sp_step := 32 if n >= 1200 else 16
		var sp_mask := sp_step - 1
		for i in range(kt & sp_mask, n, sp_step):
			var s := ships[i]
			if s._boxes_ver != _k_box_ver[i]:
				_k_box_ver[i] = s._boxes_ver
				_k_aim_off[i] = s._aim_offset
			var off := i * 8
			if s.alive and not s.derelict:
				_k_flags[i] = (_k_flags[i] & ~3) | 1
				s._kin_cache_tick = kt
				var pilot: float = s.crew_sys._pilot_factor
				var p := 0.0
				var mr := s._mod_reactor
				if not s.reactor_scrammed and mr != null and mr.hp > 0.0 and not mr.offline and not mr.detached:
					p = 1.0 if mr.hp >= mr.max_hp else (0.35 + 0.65 * (mr.hp / mr.max_hp))
				var mf := s._mod_rcs_fore
				var rf := 1.0 if mf == null else (0.0 if (mf.hp <= 0.0 or mf.offline or mf.detached) else (1.0 if mf.hp >= mf.max_hp else (0.35 + 0.65 * (mf.hp / mf.max_hp))))
				var ma := s._mod_rcs_aft
				var ra := 1.0 if ma == null else (0.0 if (ma.hp <= 0.0 or ma.offline or ma.detached) else (1.0 if ma.hp >= ma.max_hp else (0.35 + 0.65 * (ma.hp / ma.max_hp))))
				var rcs_eff := (rf + ra) * 0.5
				var pf := 0.3 if pilot <= 0.0 else clampf(0.65 + 0.35 * pilot, 0.6, 1.08)
				var amax := 0.0
				if pilot > 0.0 and p > 0.0:
					var eng: float = 0.92 + 0.08 * s.crew_sys._eng_factor
					var md := s._mod_drive
					var deff := 1.0 if md == null else (0.0 if (md.hp <= 0.0 or md.offline or md.detached) else (1.0 if md.hp >= md.max_hp else (0.35 + 0.65 * (md.hp / md.max_hp))))
					amax = s.max_accel * deff * minf(1.0, p * 1.2) * s.thrust_left * eng * clampf(0.75 + 0.25 * pilot, 0.7, 1.05)
				s._kin_ang_a = s.ang_accel * rcs_eff * pf
				s._kin_amax = amax
				s._kin_rcs_a = s.rcs_accel * rcs_eff
				s._kin_has_pwr = 1.0 if (p > 0.0 and pilot > 0.0) else 0.0
				s._kin_power = p
				var ms := s._mod_sensors
				var seff := 1.0 if ms == null else (0.0 if (ms.hp <= 0.0 or ms.offline or ms.detached) else (1.0 if ms.hp >= ms.max_hp else (0.35 + 0.65 * (ms.hp / ms.max_hp))))
				var mc := s._mod_cic
				var ceff := 1.0 if mc == null else (0.0 if (mc.hp <= 0.0 or mc.offline or mc.detached) else (1.0 if mc.hp >= mc.max_hp else (0.35 + 0.65 * (mc.hp / mc.max_hp))))
				var gf: float = s.crew_sys._wpn_st_factor
				s._sensor_qual_cached = maxf(0.25, seff * (0.6 + 0.4 * ceff) * (0.92 + 0.08 * clampf(gf, 0.0, 1.2)))
				s._ecm_cached = s._ecm_base * seff * (0.4 + 0.6 * gf) if p > 0.0 else 0.0
				_k_sc[off + 1] = s._kin_ang_a
				_k_sc[off + 2] = s.max_ang_vel
				_k_sc[off + 3] = s._kin_amax
				_k_sc[off + 4] = s._kin_rcs_a
				_k_sc[off + 5] = s.max_accel
				_k_sc[off + 7] = s._kin_has_pwr
				if _tp_sh_sc.size() == n * 2:
					_tp_sh_sc[i * 2] = s.radius
					_tp_sh_sc[i * 2 + 1] = s._ecm_cached
					_tp_sh_fl[i] = (1 if s.alive else 0) | (2 if s.hidden else 0) | ((s.faction_id & 1) << 2)
			else:
				_k_flags[i] = (1 if s.alive else 0) | (2 if s.derelict else 0)
				s._ecm_cached = 0.0
				s._kin_power = 0.0
				_k_sc[off] = 0.0; _k_sc[off + 1] = 0.0; _k_sc[off + 3] = 0.0; _k_sc[off + 4] = 0.0; _k_sc[off + 7] = 0.0
				if _tp_sh_sc.size() == n * 2:
					_tp_sh_sc[i * 2] = s.radius
					_tp_sh_sc[i * 2 + 1] = 0.0
					_tp_sh_fl[i] = (1 if s.alive else 0) | (2 if s.hidden else 0) | ((s.faction_id & 1) << 2)
		var pl_sh: Ship = ships[0].battle.player if (n > 0 and ships[0].battle != null) else null
		if pl_sh != null and pl_sh.battle_idx >= 0 and pl_sh.battle_idx < n and not pl_sh.battle.player_autopilot:
			var pi := pl_sh.battle_idx
			if pl_sh.ai != null:
				pl_sh.ai._plt_ctl_cached = false
			var pfl := (1 if pl_sh.alive else 0) | (2 if pl_sh.derelict else 0) | (4 if pl_sh.ctl_steer else 0)
			_k_flags[pi] = pfl
			_k_cf[pi] = pl_sh.ctl_face
			_k_cu[pi] = pl_sh.ctl_up
			_k_cr[pi] = pl_sh.ctl_rcs
			_k_sc[pi * 8] = pl_sh.ctl_burn_g
	else:
		for i in n:
			var s := ships[i]
			s.prev_position = s.sim_pos
			if not super_n or s._lod_in_view or s.is_player:
				s.prev_basis = s.sim_basis
			if s._boxes_ver != _k_box_ver[i]:
				_k_box_ver[i] = s._boxes_ver
				_k_aim_off[i] = s._aim_offset
			if not use_pose_in:
				_k_aim_off[i] = s._aim_offset
				var gb := s.sim_basis
				_k_pos[i] = s.sim_pos
				_k_bx[i] = gb.x
				_k_by[i] = gb.y
				_k_bz[i] = gb.z
				_k_vel[i] = s.velocity
				_k_ang[i] = s.ang_vel
				_k_pf[i] = s._prev_face
			var fl := ((s._ortho_tick & 15) << 5) | 16 if (use_v2 and need_init_aim) else (0 if use_v2 else ((s._ortho_tick & 15) << 4))
			var manual_pl: bool = s.is_player and s.battle != null and not s.battle.player_autopilot
			if manual_pl and s.ai != null:
				s.ai._plt_ctl_cached = false
			var use_cached: bool = not manual_pl and s.ai != null and s.ai._plt_ctl_cached
			if use_cached:
				if not hold_ctl and not super_n:
					s.ai._plt_ctl_cached = false
				fl |= 8
			else:
				_k_cf[i] = s.ctl_face
				_k_cu[i] = s.ctl_up
				_k_cr[i] = s.ctl_rcs
				if s.ctl_steer:
					fl |= 4
			if s.alive:
				fl |= 1
			if s.derelict:
				fl |= 2
				s.ctl_burn_g = 0.0
				s.ctl_rcs = Vector3.ZERO
				s.ctl_steer = false
			_k_flags[i] = fl
			var off := i * 8
			if s.alive and not s.derelict:
				var do_ref := need_init_aim or s._kin_cache_tick < 0 or s.crew_sys._did_step or ((kt + i) & ref_mask) == 0 or s.is_player
				if do_ref:
					s._kin_cache_tick = kt
					var pilot: float = s.crew_sys._pilot_factor
					var p := 0.0
					if not s.reactor_scrammed and s._mod_reactor != null:
						p = s._mod_reactor.efficiency()
					var rf: float = s._mod_rcs_fore.efficiency() if s._mod_rcs_fore != null else 1.0
					var ra: float = s._mod_rcs_aft.efficiency() if s._mod_rcs_aft != null else 1.0
					var rcs_eff := (rf + ra) * 0.5
					var pf := 0.3 if pilot <= 0.0 else clampf(0.65 + 0.35 * pilot, 0.6, 1.08)
					var amax := 0.0
					if pilot > 0.0 and p > 0.0:
						var eng: float = 0.92 + 0.08 * s.crew_sys._eng_factor
						var deff: float = s._mod_drive.efficiency() if s._mod_drive != null else 1.0
						amax = s.max_accel * deff * minf(1.0, p * 1.2) * s.thrust_left * eng * clampf(0.75 + 0.25 * pilot, 0.7, 1.05)
					s._kin_ang_a = s.ang_accel * rcs_eff * pf
					s._kin_amax = amax
					s._kin_rcs_a = s.rcs_accel * rcs_eff
					s._kin_has_pwr = 1.0 if (p > 0.0 and pilot > 0.0) else 0.0
					s._kin_power = p
					var seff: float = s._mod_sensors.efficiency() if s._mod_sensors != null else 1.0
					var ceff: float = s._mod_cic.efficiency() if s._mod_cic != null else 1.0
					var gf: float = s.crew_sys._gunner_factor if s.crew_sys._gunner_factor > 0.0 else s.weapons_station_factor()
					s._sensor_qual_cached = maxf(0.25, seff * (0.6 + 0.4 * ceff) * (0.92 + 0.08 * clampf(gf, 0.0, 1.2)))
					s._ecm_cached = s._ecm_base * seff * (0.4 + 0.6 * gf) if p > 0.0 else 0.0
					_k_sc[off + 1] = s._kin_ang_a
					_k_sc[off + 2] = s.max_ang_vel
					_k_sc[off + 3] = s._kin_amax
					_k_sc[off + 4] = s._kin_rcs_a
					_k_sc[off + 5] = s.max_accel
					_k_sc[off + 7] = s._kin_has_pwr
					if _tp_sh_sc.size() == n * 2:
						_tp_sh_sc[i * 2] = s.radius
						_tp_sh_sc[i * 2 + 1] = s._ecm_cached
						_tp_sh_fl[i] = (1 if s.alive else 0) | (2 if s.hidden else 0) | ((s.faction_id & 1) << 2)
				if not use_cached:
					_k_sc[off] = s.ctl_burn_g
				if not use_pose_in:
					_k_sc[off + 6] = s._throttle_vis
			else:
				s._ecm_cached = 0.0
				s._kin_power = 0.0
				_k_sc[off] = 0.0; _k_sc[off + 1] = 0.0; _k_sc[off + 2] = s.max_ang_vel
				_k_sc[off + 3] = 0.0; _k_sc[off + 4] = 0.0; _k_sc[off + 5] = s.max_accel
				_k_sc[off + 6] = s._throttle_vis; _k_sc[off + 7] = 0.0
				if _tp_sh_sc.size() == n * 2:
					_tp_sh_sc[i * 2] = s.radius
					_tp_sh_sc[i * 2 + 1] = 0.0
					_tp_sh_fl[i] = (1 if s.alive else 0) | (2 if s.hidden else 0) | ((s.faction_id & 1) << 2)
	var write_roster := sh_pos_out.size() == n and sh_vel_out.size() == n
	if use_v2:
		var bnode: Node = ships[0].battle if n > 0 else null
		var rlod: Variant = bnode._render_lod if bnode != null else null
		var lod_nat: bool = rlod != null and int(rlod._lod_inited_bid) == bnode.get_instance_id()
		var use_sparse_out: bool = super_n and use_pose_in and not need_init_aim and rlod != null and (lod_nat or (not (rlod.visible_ships as PackedInt32Array).is_empty() and int(rlod._vis_battle_id) == bnode.get_instance_id()))
		if use_sparse_out:
			var vis: PackedInt32Array = rlod.near_node_ships if lod_nat else rlod.visible_ships
			var vn := vis.size()
			var slice_m := kt % 10
			var slice_cnt := 0 if lod_nat else ((n - 1 - slice_m) / 10 + 1 if slice_m < n else 0)
			_k_unpack_ids.resize(vn + slice_cnt)
			for vi in vn:
				_k_unpack_ids[vi] = vis[vi]
			if not lod_nat:
				var wi := vn
				for si in range(slice_m, n, 10):
					_k_unpack_ids[wi] = si
					wi += 1
			var pl_u: Ship = ships[0].battle.player
			if pl_u != null and pl_u.battle_idx >= 0 and pl_u.battle_idx < n:
				_k_unpack_ids.append(pl_u.battle_idx)
			var dir_u = ships[0].battle.director
			if dir_u != null:
				var d_sub: Ship = dir_u.subject
				if d_sub != null and d_sub.battle_idx >= 0 and d_sub.battle_idx < n:
					_k_unpack_ids.append(d_sub.battle_idx)
				var d_ling: Ship = dir_u._linger_subject
				if d_ling != null and d_ling != d_sub and d_ling.battle_idx >= 0 and d_ling.battle_idx < n:
					_k_unpack_ids.append(d_ling.battle_idx)
			var un := _k_unpack_ids.size()
			if un == 0:
				_k_unpack_ids.append(0)
				un = 1
			var res_s: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_kinematics_v2",
				dt, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3,
				_k_cf, _k_cu, _k_cr, _k_aim_off, _k_flags, _k_sc, _k_unpack_ids)
			if res_s is PackedVector3Array and (res_s as PackedVector3Array).size() == un * 10:
				var v3s: PackedVector3Array = res_s
				fleet_pose_valid = true
				_pf_kin_synced = true
				for k in un:
					var si := _k_unpack_ids[k]
					var s := ships[si]
					if s._pose_tick == kt:
						continue
					var o := k * 10
					var np := v3s[o]
					var nb := Basis(v3s[o + 1], v3s[o + 2], v3s[o + 3])
					var nv := v3s[o + 4]
					var was_stale := s._xf_stale or s._prev_stale or (s._pose_tick < kt - 1)
					var need_rst := was_stale or s._proc_interp_hold
					var in_v := s._lod_in_view or s.is_player
					s.prev_position = v3s[o + 6]
					if in_v:
						s.prev_basis = nb if s._prev_stale else s.sim_basis
					s.sim_pos = np
					s.sim_basis = nb
					s.sim_inv_basis = nb.transposed()
					s.velocity = nv
					s.ang_vel = v3s[o + 5]
					if s.lod_near or s.is_player:
						s._ang_accel_local = v3s[o + 7]
					s.accel = v3s[o + 8]
					var scv := v3s[o + 9]
					s.g_load = scv.x
					s.drive_g = scv.y
					s._throttle_vis = scv.z
					s._pose_tick = kt
					if in_v:
						if s._proc_interp_hold:
							s._proc_interp_hold = false
							s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
							_suppress_shutter_if_near(s)
						if need_rst:
							s.transform = Transform3D(s.prev_basis, s.prev_position)
							s.reset_physics_interpolation()
						s.transform = Transform3D(nb, np)
						s._xf_stale = false
						s._prev_stale = false
					else:
						if s._proc_interp_hold:
							s._proc_interp_hold = false
							s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
						s._xf_stale = true
						s._prev_stale = true
					s._sim_synced = true
					if write_roster:
						sh_pos_out[si] = np
						sh_vel_out[si] = nv
				return true
		var res2: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_kinematics_v2",
			dt,
			_EMPTY_V3 if use_pose_in else _k_pos,
			_EMPTY_V3 if use_pose_in else _k_bx,
			_EMPTY_V3 if use_pose_in else _k_by,
			_EMPTY_V3 if use_pose_in else _k_bz,
			_EMPTY_V3 if use_pose_in else _k_vel,
			_EMPTY_V3 if use_pose_in else _k_ang,
			_EMPTY_V3 if use_pose_in else _k_pf,
			_k_cf, _k_cu, _k_cr, _k_aim_off, _k_flags, _k_sc)
		if res2 is PackedVector3Array and (res2 as PackedVector3Array).size() == n * 10:
			var v3: PackedVector3Array = res2
			fleet_pose_valid = true
			_pf_kin_synced = true
			var slice_m := kt % 10
			for i in n:
				var s := ships[i]
				var in_v := not super_n or s._lod_in_view or s.is_player
				if super_n and not in_v and not need_init_aim and (i % 10) != slice_m:
					s._xf_stale = true
					continue
				var o := i * 10
				var np := v3[o]
				var nb := Basis(v3[o + 1], v3[o + 2], v3[o + 3])
				var nv := v3[o + 4]
				if sparse_in:
					s.prev_position = s.sim_pos
					if in_v:
						s.prev_basis = s.sim_basis
				s.sim_pos = np
				s.sim_basis = nb
				s.sim_inv_basis = nb.transposed()
				s.velocity = nv
				s.ang_vel = v3[o + 5]
				if s.lod_near or s.is_player:
					s._ang_accel_local = v3[o + 7]
				s.accel = v3[o + 8]
				var scv := v3[o + 9]
				s.g_load = scv.x
				s.drive_g = scv.y
				s._throttle_vis = scv.z
				s._pose_tick = kt
				if in_v:
					s.transform = Transform3D(nb, np)
					s._xf_stale = false
				else:
					s._xf_stale = true
				s._sim_synced = true
				if write_roster:
					sh_pos_out[i] = np
					sh_vel_out[i] = nv
			return true
	fleet_pose_valid = false
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_kinematics",
		dt, _k_pos, _k_bx, _k_by, _k_bz, _k_vel, _k_ang, _k_pf, _k_cf, _k_cu, _k_cr, _k_flags, _k_sc)
	if not (res is PackedFloat32Array) or res.size() != n * 31:
		return false
	var out: PackedFloat32Array = res
	var sync_pf := pdc_fleet_ready and _pf_bx.size() == n
	_pf_kin_synced = sync_pf
	for i in n:
		var s := ships[i]
		var o := i * 31
		var np := Vector3(out[o], out[o + 1], out[o + 2])
		var bx := Vector3(out[o + 3], out[o + 4], out[o + 5])
		var by := Vector3(out[o + 6], out[o + 7], out[o + 8])
		var bz := Vector3(out[o + 9], out[o + 10], out[o + 11])
		var nb := Basis(bx, by, bz)
		var nv := Vector3(out[o + 12], out[o + 13], out[o + 14])
		s.sim_pos = np
		s.sim_basis = nb
		s.sim_inv_basis = nb.transposed()
		s.velocity = nv
		s.ang_vel = Vector3(out[o + 15], out[o + 16], out[o + 17])
		s._prev_face = Vector3(out[o + 18], out[o + 19], out[o + 20])
		if s.lod_near or s.is_player:
			s._ang_accel_local = Vector3(out[o + 21], out[o + 22], out[o + 23])
		var acc := Vector3(out[o + 24], out[o + 25], out[o + 26])
		s.accel = acc
		s.g_load = out[o + 27]
		s.drive_g = out[o + 28]
		s._throttle_vis = out[o + 29]
		s._ortho_tick = int(out[o + 30])
		s.transform = Transform3D(nb, np)
		s._sim_synced = true
		if write_roster:
			sh_pos_out[i] = np
			sh_vel_out[i] = nv
		if sync_pf:
			_pf_bx[i] = bx
			_pf_by[i] = by
			_pf_bz[i] = bz
			_pf_acc[i] = acc
			_pf_aim[i] = np + nb * s._aim_offset
	return true


var _pe_stride_pair := PackedInt32Array([0, 1])
var _pe_empty_i32 := PackedInt32Array()

## Zero-GDScript-loop C++ stride Pilot + Railgun Evade for super-fleets (600+ ships).
## Syncs ONLY `dirty_ships` (the ~110 ships whose ShipAI.update ran this tick) into
## persistent C++ g_pilot_cache, then steps (parity, stride) directly in native C++17!
func run_pilot_stride(battle: Node3D, dirty_ships: Array[Ship], dt: float, parity: int, stride: int) -> bool:
	if not has_pilot_evade or not has_pilot_sync or not fleet_pose_valid:
		return false
	var ships: Array[Ship] = battle.ships
	var total_n := ships.size()
	if total_n == 0:
		return true
	var pm: ProjectileManager = battle.projectiles
	var rdir_in: PackedVector3Array = battle.index.motion_dir if (battle.index.motion_dir.size() == pm.rail_vel.size() and battle._mega_phase == 0) else _EMPTY_V3
	var force_all := _pe_cache_n != total_n
	_pe_cache_n = total_n
	var src_list: Array[Ship] = battle._ai_list if force_all else dirty_ships
	var dn := src_list.size()
	if dn > 0:
		_pe_mpos.resize(dn); _pe_mvel.resize(dn); _pe_gface.resize(dn)
		_pe_wup.resize(dn); _pe_jloc.resize(dn)
		_ev_fac.resize(dn); _ev_idx.resize(dn); _pe_flags.resize(dn)
		_pe_sp.resize(dn * 18)
		var wi := 0
		for i in dn:
			var s := src_list[i]
			if s.is_out():
				continue
			var ai: ShipAI = s.ai
			if ai == null:
				continue
			ai._pe_dirty = false
			ai._plt_ctl_cached = true
			if s.battle_idx < _k_flags.size():
				_k_flags[s.battle_idx] |= 8
			_pe_mpos[wi] = ai._move_pos
			_pe_mvel[wi] = ai._move_vel
			var gf := ai._plt_gun_face
			_pe_gface[wi] = gf
			_pe_wup[wi] = ai._desired_up
			_pe_jloc[wi] = ai._jink_local
			_ev_fac[wi] = s.faction_id
			_ev_idx[wi] = s.battle_idx
			var fl := 0
			if ai._emcon_active: fl |= 1
			if ai._move_slash: fl |= 2
			if ai._plt_coast_block: fl |= 4
			if ai._plt_urgent_torp: fl |= 8
			if s.juice: fl |= 16
			if ai._shooter != null: fl |= 32
			if gf != Vector3.ZERO: fl |= 64
			if s.lod_near or s.is_player: fl |= 128
			_pe_flags[wi] = fl
			var sq := s._sensor_qual_cached if s._kin_cache_tick >= 0 else s.sensor_quality()
			var react_t := lerpf(0.22, 0.45, clampf(s.length / 420.0, 0.0, 1.0)) / maxf(sq, 0.35)
			var half_beam := maxf(s.hull_bounds.size.x, s.hull_bounds.size.y) * 0.55
			var o := wi * 18
			_pe_sp[o] = ai._plt_amax
			_pe_sp[o + 1] = ai._plt_stealth_amax
			_pe_sp[o + 2] = ai._cached_flip_t
			_pe_sp[o + 3] = s.rcs_accel
			_pe_sp[o + 4] = ai._move_speed
			_pe_sp[o + 5] = ai._move_urgency
			_pe_sp[o + 6] = ai._fire_commit
			_pe_sp[o + 7] = ai._jink_amp
			_pe_sp[o + 8] = ai._size_scale
			_pe_sp[o + 9] = s.length
			_pe_sp[o + 10] = ai._shooter_dist
			_pe_sp[o + 11] = ai._rail_phase
			_pe_sp[o + 12] = ai._def_max_g
			_pe_sp[o + 13] = ai._plt_g_limit
			_pe_sp[o + 14] = react_t
			_pe_sp[o + 15] = half_beam
			_pe_sp[o + 16] = s.radius
			_pe_sp[o + 17] = float(s.incoming)
			wi += 1
		if wi > 0:
			if wi != dn:
				_pe_mpos.resize(wi); _pe_mvel.resize(wi); _pe_gface.resize(wi)
				_pe_wup.resize(wi); _pe_jloc.resize(wi)
				_ev_fac.resize(wi); _ev_idx.resize(wi); _pe_flags.resize(wi)
				_pe_sp.resize(wi * 18)
			ClassDB.class_call_static(&"FleetBroadphase", &"pilot_sync",
				total_n, _ev_idx, _ev_fac, _pe_flags, _pe_mpos, _pe_mvel, _pe_gface, _pe_wup, _pe_jloc, _pe_sp)
	_pe_stride_pair[0] = parity
	_pe_stride_pair[1] = stride
	_pe_dt_arr[0] = dt
	var res_c: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_pilot_and_evade",
		total_n, pm.rail_pos, pm.rail_vel, rdir_in, pm.rail_fac, pm.rail_uid, pm.rail_age,
		_EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3,
		_EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3,
		_pe_stride_pair, _pe_stride_pair, _pe_empty_i32, _pe_dt_arr)
	if res_c is PackedFloat32Array:
		var out_c: PackedFloat32Array = res_c
		var kc := 0
		var lim_c := out_c.size()
		while kc + 12 <= lim_c:
			var s := ships[int(out_c[kc])]
			s.ctl_burn_g = out_c[kc + 1]
			s.ctl_steer = out_c[kc + 2] > 0.5
			s.ctl_face = Vector3(out_c[kc + 3], out_c[kc + 4], out_c[kc + 5])
			s.ctl_up = Vector3(out_c[kc + 6], out_c[kc + 7], out_c[kc + 8])
			s.ctl_rcs = Vector3(out_c[kc + 9], out_c[kc + 10], out_c[kc + 11])
			kc += 12
		return true
	_pe_cache_n = 0
	return false


## Batch-runs Pilot flight execution + jink/pulse modulation + railgun evasion
## across all AI ships in ONE native call, caching ctl_* in C++ for kinematics.
func run_pilot_and_evade(battle: Node3D, ai_list: Array[Ship], dt := 0.01666667) -> bool:
	if not has_pilot_evade:
		return false
	_pe_ships.clear()
	for s in ai_list:
		if s.ai._plt_ready:
			s.ai._plt_ready = false
			_pe_ships.append(s)
	var sn := _pe_ships.size()
	var total_n: int = battle.ships.size()
	var pm: ProjectileManager = battle.projectiles
	var rdir_in: PackedVector3Array = battle.index.motion_dir if (battle.index.motion_dir.size() == pm.rail_vel.size() and battle._mega_phase == 0) else _EMPTY_V3
	if sn == 0:
		ClassDB.class_call_static(&"FleetBroadphase", &"batch_pilot_and_evade",
			total_n, pm.rail_pos, pm.rail_vel, rdir_in, pm.rail_fac, pm.rail_uid, pm.rail_age,
			_EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3,
			_EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3,
			_ev_fac.slice(0, 0), _ev_idx.slice(0, 0), _pe_flags.slice(0, 0), _pe_sp.slice(0, 0))
		return true
	var use_pose := fleet_pose_valid and _k_pos.size() == total_n
	var is_srv := battle.net_sync != null and Net.is_server()
	# Fast sparse cached path: only pack ships whose ShipAI.update() actually ran this tick!
	if use_pose and has_pilot_sync and battle.index._has_batch_avoid:
		var force_all := _pe_cache_n != total_n
		_pe_cache_n = total_n
		_pe_dirty_ships.clear()
		if _pe_all_idx.size() != sn:
			_pe_all_idx.resize(sn)
			_pe_all_fl.resize(sn)
		for i in sn:
			var s := _pe_ships[i]
			var ai: ShipAI = s.ai
			_pe_all_idx[i] = s.battle_idx
			var afl := (mini(s.incoming, 63) << 9)
			if s.lod_near or s.is_player or is_srv:
				afl |= 128
			if force_all or ai._pe_dirty:
				ai._pe_dirty = false
				_pe_dirty_ships.append(s)
			else:
				afl |= 256 # C++ advances cached mpos += mvel * dt
			_pe_all_fl[i] = afl
			ai._plt_ctl_cached = true
			if s.battle_idx < _k_flags.size():
				_k_flags[s.battle_idx] |= 8
		var dn := _pe_dirty_ships.size()
		if dn > 0:
			_pe_mpos.resize(dn); _pe_mvel.resize(dn); _pe_gface.resize(dn)
			_pe_wup.resize(dn); _pe_jloc.resize(dn)
			_ev_fac.resize(dn); _ev_idx.resize(dn); _pe_flags.resize(dn)
			_pe_sp.resize(dn * 18)
			for i in dn:
				var s := _pe_dirty_ships[i]
				var ai: ShipAI = s.ai
				_pe_mpos[i] = ai._move_pos
				_pe_mvel[i] = ai._move_vel
				var gf := ai._plt_gun_face
				_pe_gface[i] = gf
				_pe_wup[i] = ai._desired_up
				_pe_jloc[i] = ai._jink_local
				_ev_fac[i] = s.faction_id
				_ev_idx[i] = s.battle_idx
				var fl := 0
				if ai._emcon_active: fl |= 1
				if ai._move_slash: fl |= 2
				if ai._plt_coast_block: fl |= 4
				if ai._plt_urgent_torp: fl |= 8
				if s.juice: fl |= 16
				if ai._shooter != null: fl |= 32
				if gf != Vector3.ZERO: fl |= 64
				_pe_flags[i] = fl
				var sq := s._sensor_qual_cached if s._kin_cache_tick >= 0 else s.sensor_quality()
				var react_t := lerpf(0.22, 0.45, clampf(s.length / 420.0, 0.0, 1.0)) / maxf(sq, 0.35)
				var half_beam := maxf(s.hull_bounds.size.x, s.hull_bounds.size.y) * 0.55
				var o := i * 18
				_pe_sp[o] = ai._plt_amax
				_pe_sp[o + 1] = ai._plt_stealth_amax
				_pe_sp[o + 2] = ai._cached_flip_t
				_pe_sp[o + 3] = s.rcs_accel
				_pe_sp[o + 4] = ai._move_speed
				_pe_sp[o + 5] = ai._move_urgency
				_pe_sp[o + 6] = ai._fire_commit
				_pe_sp[o + 7] = ai._jink_amp
				_pe_sp[o + 8] = ai._size_scale
				_pe_sp[o + 9] = s.length
				_pe_sp[o + 10] = ai._shooter_dist
				_pe_sp[o + 11] = ai._rail_phase
				_pe_sp[o + 12] = ai._def_max_g
				_pe_sp[o + 13] = ai._plt_g_limit
				_pe_sp[o + 14] = react_t
				_pe_sp[o + 15] = half_beam
				_pe_sp[o + 16] = s.radius
				_pe_sp[o + 17] = float(s.incoming)
			ClassDB.class_call_static(&"FleetBroadphase", &"pilot_sync",
				total_n, _ev_idx, _ev_fac, _pe_flags, _pe_mpos, _pe_mvel, _pe_gface, _pe_wup, _pe_jloc, _pe_sp)
		_pe_dt_arr[0] = dt
		var res_c: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_pilot_and_evade",
			total_n, pm.rail_pos, pm.rail_vel, rdir_in, pm.rail_fac, pm.rail_uid, pm.rail_age,
			_EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3,
			_EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3, _EMPTY_V3,
			_pe_all_idx, _pe_all_idx, _pe_all_fl, _pe_dt_arr)
		if res_c is PackedFloat32Array:
			var out_c: PackedFloat32Array = res_c
			var kc := 0
			var lim_c := out_c.size()
			while kc + 12 <= lim_c:
				var s := _pe_ships[int(out_c[kc])]
				s.ctl_burn_g = out_c[kc + 1]
				s.ctl_steer = out_c[kc + 2] > 0.5
				s.ctl_face = Vector3(out_c[kc + 3], out_c[kc + 4], out_c[kc + 5])
				s.ctl_up = Vector3(out_c[kc + 6], out_c[kc + 7], out_c[kc + 8])
				s.ctl_rcs = Vector3(out_c[kc + 9], out_c[kc + 10], out_c[kc + 11])
				kc += 12
			return true
		# Fallback if native call failed
		_pe_cache_n = 0
	if not use_pose:
		_ev_pos.resize(sn); _ev_vel.resize(sn)
		_ev_bx.resize(sn); _ev_by.resize(sn); _ev_bz.resize(sn)
	_pe_mpos.resize(sn); _pe_mvel.resize(sn); _pe_gface.resize(sn)
	_pe_wup.resize(sn); _pe_avoid.resize(sn); _pe_jloc.resize(sn)
	_ev_fac.resize(sn); _ev_idx.resize(sn); _pe_flags.resize(sn)
	_pe_sp.resize(sn * 18)
	for i in sn:
		var s := _pe_ships[i]
		var ai: ShipAI = s.ai
		if not use_pose:
			var gb := s.sim_basis
			_ev_pos[i] = s.sim_pos
			_ev_vel[i] = s.velocity
			_ev_bx[i] = gb.x; _ev_by[i] = gb.y; _ev_bz[i] = gb.z
		_pe_mpos[i] = ai._move_pos
		_pe_mvel[i] = ai._move_vel
		var gf := ai._plt_gun_face
		_pe_gface[i] = gf
		_pe_wup[i] = ai._desired_up
		_pe_avoid[i] = ai._cached_avoid
		_pe_jloc[i] = ai._jink_local
		_ev_fac[i] = s.faction_id
		_ev_idx[i] = s.battle_idx
		var fl := 0
		if ai._emcon_active: fl |= 1
		if ai._move_slash: fl |= 2
		if ai._plt_coast_block: fl |= 4
		if ai._plt_urgent_torp: fl |= 8
		if s.juice: fl |= 16
		if ai._shooter != null: fl |= 32
		if gf != Vector3.ZERO: fl |= 64
		if s.lod_near or s.is_player or is_srv: fl |= 128
		_pe_flags[i] = fl
		var sq := s._sensor_qual_cached if s._kin_cache_tick >= 0 else s.sensor_quality()
		var react_t := lerpf(0.22, 0.45, clampf(s.length / 420.0, 0.0, 1.0)) / maxf(sq, 0.35)
		var half_beam := maxf(s.hull_bounds.size.x, s.hull_bounds.size.y) * 0.55
		var o := i * 18
		_pe_sp[o] = ai._plt_amax
		_pe_sp[o + 1] = ai._plt_stealth_amax
		_pe_sp[o + 2] = ai._cached_flip_t
		_pe_sp[o + 3] = s.rcs_accel
		_pe_sp[o + 4] = ai._move_speed
		_pe_sp[o + 5] = ai._move_urgency
		_pe_sp[o + 6] = ai._fire_commit
		_pe_sp[o + 7] = ai._jink_amp
		_pe_sp[o + 8] = ai._size_scale
		_pe_sp[o + 9] = s.length
		_pe_sp[o + 10] = ai._shooter_dist
		_pe_sp[o + 11] = ai._rail_phase
		_pe_sp[o + 12] = ai._def_max_g
		_pe_sp[o + 13] = ai._plt_g_limit
		_pe_sp[o + 14] = react_t
		_pe_sp[o + 15] = half_beam
		_pe_sp[o + 16] = s.radius
		_pe_sp[o + 17] = float(s.incoming)
		ai._plt_ctl_cached = true
		if s.battle_idx < _k_flags.size():
			_k_flags[s.battle_idx] |= 8
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_pilot_and_evade",
		total_n, pm.rail_pos, pm.rail_vel, rdir_in, pm.rail_fac, pm.rail_uid, pm.rail_age,
		_EMPTY_V3 if use_pose else _ev_pos, _EMPTY_V3 if use_pose else _ev_vel,
		_EMPTY_V3 if use_pose else _ev_bx, _EMPTY_V3 if use_pose else _ev_by, _EMPTY_V3 if use_pose else _ev_bz,
		_pe_mpos, _pe_mvel, _pe_gface, _pe_wup, _pe_avoid, _pe_jloc,
		_ev_fac, _ev_idx, _pe_flags, _pe_sp)
	if not (res is PackedFloat32Array):
		for s in _pe_ships:
			s.ai._plt_ctl_cached = false
		return false
	var out: PackedFloat32Array = res
	var k := 0
	var lim := out.size()
	while k + 12 <= lim:
		var s := _pe_ships[int(out[k])]
		s.ctl_burn_g = out[k + 1]
		s.ctl_steer = out[k + 2] > 0.5
		s.ctl_face = Vector3(out[k + 3], out[k + 4], out[k + 5])
		s.ctl_up = Vector3(out[k + 6], out[k + 7], out[k + 8])
		s.ctl_rcs = Vector3(out[k + 9], out[k + 10], out[k + 11])
		k += 12
	return true


## Batch-evaluates incoming railgun slug evasion across all AI ships in 1 native call.
func run_evade_rail(battle: Node3D, ai_list: Array[Ship]) -> bool:
	if not has_evade_rail:
		return false
	var pm: ProjectileManager = battle.projectiles
	var rpos: PackedVector3Array = pm.rail_pos
	if rpos.is_empty():
		for s in ai_list:
			s.ai._ev_need = false
		return true
	_ev_ships.clear()
	for s in ai_list:
		if s.ai._ev_need:
			s.ai._ev_need = false
			_ev_ships.append(s)
	var sn := _ev_ships.size()
	if sn == 0:
		return true
	_ev_pos.resize(sn); _ev_vel.resize(sn)
	_ev_bx.resize(sn); _ev_by.resize(sn); _ev_bz.resize(sn)
	_ev_aplan.resize(sn); _ev_fac.resize(sn); _ev_idx.resize(sn)
	_ev_sp.resize(sn * 8)
	for i in sn:
		var s := _ev_ships[i]
		var ai: ShipAI = s.ai
		var gb := s.sim_basis
		var fwd := -gb.z
		var amax := ai._ev_amax
		var plan_burn := minf(s.ctl_burn_g * G, amax)
		var a_plan := fwd * plan_burn
		if s.ctl_rcs != Vector3.ZERO:
			a_plan += gb * s.ctl_rcs.limit_length(1.0) * s.rcs_accel
		var sq := s.sensor_quality()
		var react_t := lerpf(0.22, 0.45, clampf(s.length / 420.0, 0.0, 1.0)) / maxf(sq, 0.35)
		var half_beam := maxf(s.hull_bounds.size.x, s.hull_bounds.size.y) * 0.55
		var surge_g := minf(ai._def_max_g, maxf(ai._ev_g_limit, 7.0 if s.juice else 3.2))
		_ev_pos[i] = s.sim_pos
		_ev_vel[i] = s.velocity
		_ev_bx[i] = gb.x
		_ev_by[i] = gb.y
		_ev_bz[i] = gb.z
		_ev_aplan[i] = a_plan
		_ev_fac[i] = s.faction_id
		_ev_idx[i] = s.battle_idx
		var o := i * 8
		_ev_sp[o] = react_t
		_ev_sp[o + 1] = half_beam
		_ev_sp[o + 2] = s.radius
		_ev_sp[o + 3] = surge_g
		_ev_sp[o + 4] = amax
		_ev_sp[o + 5] = s.rcs_accel
		_ev_sp[o + 6] = 1.0 if ai._ev_urgent_torp else 0.0
		_ev_sp[o + 7] = 0.0
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_evade_rail",
		rpos, pm.rail_vel, battle.index.motion_dir, pm.rail_fac, pm.rail_uid, pm.rail_age,
		_ev_pos, _ev_vel, _ev_bx, _ev_by, _ev_bz, _ev_aplan, _ev_fac, _ev_idx, _ev_sp)
	if not (res is PackedFloat32Array):
		return false
	var out: PackedFloat32Array = res
	var k := 0
	var lim := out.size()
	while k + 9 <= lim:
		var s := _ev_ships[int(out[k])]
		s.ctl_burn_g = out[k + 1]
		s.ctl_rcs = Vector3(out[k + 2], out[k + 3], out[k + 4])
		if out[k + 5] > 0.5:
			s.ctl_face = Vector3(out[k + 6], out[k + 7], out[k + 8])
			s.ctl_steer = true
		k += 9
	return true


## Batch-runs threat & close-enemy scans for all alive ships whose threat timer fired.
func run_threats(battle: Node3D, ships: Array[Ship], dt: float) -> bool:
	if not has_threats:
		return false
	_th_ships.clear()
	for s in ships:
		if not s.alive:
			continue
		s._threat_timer -= dt
		if s._threat_timer <= 0.0:
			s._threat_timer += Ship.THREAT_PERIOD
			_th_ships.append(s)
	var qn := _th_ships.size()
	if qn == 0:
		return true
	_th_sidx.resize(qn); _th_fac.resize(qn); _th_prot.resize(qn)
	_th_flags.resize(qn); _th_ally.resize(qn); _th_reach.resize(qn)
	for i in qn:
		var s := _th_ships[i]
		_th_sidx[i] = s.battle_idx
		_th_fac[i] = s.faction_id
		var prot := -1
		if s.ai != null and s.ai._ord_protect != null:
			prot = s.ai._ord_protect.battle_idx
		_th_prot[i] = prot
		var fl := 0
		if s._net_active_cached:
			fl |= 1
		if s.pdc_offensive and not s.pdcs.is_empty():
			fl |= 2
		_th_flags[i] = fl
		_th_ally[i] = s._ally_pri_scale
		_th_reach[i] = PDC.RANGE_SHIP + s.radius + 50.0
	var sh_out_b: PackedByteArray = battle.sh_out
	var sn := sh_out_b.size()
	if _th_sh_out.size() != sn:
		_th_sh_out.resize(sn)
	for i in sn:
		_th_sh_out[i] = sh_out_b[i]
	var idx: ShipIndex = battle.index
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_threats",
		_th_sidx, _th_fac, _th_prot, _th_flags, _th_ally, _th_reach,
		battle.sh_pos, battle.sh_vel, battle.sh_fac, _th_sh_out, battle.sh_vip_w,
		battle.tp_pos, battle.tp_vel, battle.tp_fac, battle.tp_tgt_idx,
		idx.seen_pos[0], idx.seen_vel[0], idx.seen_rad[0],
		idx.seen_pos[1], idx.seen_vel[1], idx.seen_rad[1],
		idx.max_radius, idx.max_speed, Ship.THREAT_PERIOD)
	if not (res is PackedInt32Array):
		return false
	var out: PackedInt32Array = res
	var tp_list: Array = battle.tp_list
	var seen0: Array = idx.seen[0]
	var seen1: Array = idx.seen[1]
	var off := 0
	for i in qn:
		var s := _th_ships[i]
		if not s.threats.is_empty():
			s.threats.clear()
		if not s.pdc_assign.is_empty():
			s.pdc_assign.clear()
		if not s.close_enemies.is_empty():
			s.close_enemies.clear()
		s.incoming = out[off]
		var nt := out[off + 1]
		off += 2
		for _j in nt:
			var ti := out[off]
			var pri := float(out[off + 1]) * 0.0001
			off += 2
			s.threats.append([pri, tp_list[ti], ti])
		var nc := out[off]
		off += 1
		if nc > 0:
			var eships := seen1 if s.faction_id == 0 else seen0
			for _j in nc:
				s.close_enemies.append(eships[out[off]])
				off += 1
	return true


## Batch-steps all active auto PDC mounts across the fleet in 1 native call.
func run_pdc_step(battle: Node3D, ships: Array[Ship], dt: float) -> bool:
	if not has_pdc_step:
		return false
	_ps_ships.clear()
	_pm_mounts.clear()
	_ps_box_lo.clear()
	_ps_box_hi.clear()
	var m_ship_tmp := PackedInt32Array()

	for s in ships:
		if not s.alive or s.pdcs.is_empty():
			continue
		var manual := s.pdc_mode == Ship.PdcMode.MANUAL or s.pdc_manual_override
		if manual:
			PDC.update_all(s.pdcs, dt, s.sim_basis, s.sim_pos, true, false)
			continue
		if s._pdcs_idle and s.threats.is_empty() and (not s.pdc_offensive or s.close_enemies.is_empty()):
			continue
		var out := s.is_out()
		var no_targets := s.threats.is_empty() and (not s.pdc_offensive or s.close_enemies.is_empty())
		var xf := Transform3D(s.sim_basis, s.sim_pos)
		var inv := s.sim_inv_basis
		var si := -1
		var all_idle := true
		for p in s.pdcs:
			if p._parked and not out and p.module.functional():
				var rem := p._retarget - dt
				if rem > 0.0 or no_targets:
					p._retarget = rem if rem > 0.0 else p._next_retarget()
					p._cd = maxf(p._cd - dt, 0.0)
					if p._cd > 0.0:
						all_idle = false
					continue
			p.firing = false
			var eff := p.module.efficiency()
			if eff <= 0.0 or out:
				if p._claimed_uid >= 0:
					p.release_network_claim()
				p._parked = p.target_torp == null and p.target_ship == null and p.aim_local == p._stow
				if not p._parked or p._cd > 0.0:
					all_idle = false
				continue
			if p.target_torp != null and not p.target_torp.alive:
				p._set_torp_target(null, false, false)
			p._retarget -= dt
			if p._retarget_ship_cd > 0.0:
				p._retarget_ship_cd -= dt
			if p._retarget <= 0.0:
				p._retarget = p._next_retarget()
				p._choose_target(xf, inv, false)
			if si < 0:
				si = _ps_ships.size()
				_ps_ships.append(s)
				var boff := _ps_box_lo.size()
				var hboxes := s.hull_boxes
				var bcnt := hboxes.size()
				if bcnt > 0:
					_ps_box_lo.resize(boff + bcnt)
					_ps_box_hi.resize(boff + bcnt)
					for bi in bcnt:
						var hb := hboxes[bi]
						_ps_box_lo[boff + bi] = hb.position
						_ps_box_hi[boff + bi] = hb.end
				_ps_boff.resize(si + 1)
				_ps_bcnt.resize(si + 1)
				_ps_boff[si] = boff
				_ps_bcnt[si] = bcnt
			_pm_mounts.append(p)
			m_ship_tmp.append(si)
			all_idle = false
		s._pdcs_idle = all_idle

	var sn := _ps_ships.size()
	var mn := _pm_mounts.size()
	if mn == 0:
		return true

	_ps_pos.resize(sn); _ps_vel.resize(sn)
	_ps_bx.resize(sn); _ps_by.resize(sn); _ps_bz.resize(sn)
	_ps_dlo.resize(sn); _ps_dhi.resize(sn)
	_ps_rad.resize(sn); _ps_sq.resize(sn)
	for i in sn:
		var s := _ps_ships[i]
		var gb := s.sim_basis
		_ps_pos[i] = s.sim_pos
		_ps_vel[i] = s.velocity
		_ps_bx[i] = gb.x; _ps_by[i] = gb.y; _ps_bz[i] = gb.z
		_ps_dlo[i] = s._drawn_aabb.position
		_ps_dhi[i] = s._drawn_aabb.end
		_ps_rad[i] = s.radius
		_ps_sq[i] = s.sensor_quality()

	_pm_ship = m_ship_tmp
	_pm_norm.resize(mn); _pm_stow.resize(mn); _pm_piv.resize(mn)
	_pm_aim.resize(mn); _pm_cwant.resize(mn); _pm_lcdir.resize(mn)
	_pm_tpos.resize(mn); _pm_tvel.resize(mn); _pm_tacc.resize(mn)
	_pm_lposed.resize(mn); _pm_flags.resize(mn)
	_pm_ints.resize(mn * 4); _pm_flts.resize(mn * 7)

	for i in mn:
		var p := _pm_mounts[i]
		var s := p.ship
		var has_torp := p.target_torp != null and p.target_torp.alive
		var has_ship := not has_torp and p.target_ship != null and not p.target_ship.is_out()
		var cur_tid := 0
		if has_torp:
			var tp := p.target_torp
			cur_tid = tp.uid
			_pm_tpos[i] = tp.sim_pos
			_pm_tvel[i] = tp.velocity
			_pm_tacc[i] = tp.accel_vec
		elif has_ship:
			var ts := p.target_ship
			cur_tid = ts.battle_idx + 1000000
			# Only compute pdc_aim when lead is actually due this tick!
			if p._lead_cd - dt <= 0.0 or cur_tid != p._cached_tgt_id or (p._cd - dt <= 0.0 and p._cached_in_range and p.ammo > 0):
				_pm_tpos[i] = s.pdc_aim(ts, p.mount_idx, false)
			else:
				_pm_tpos[i] = ts.sim_pos
			_pm_tvel[i] = ts.velocity
			_pm_tacc[i] = ts.accel
		else:
			_pm_tpos[i] = Vector3.ZERO
			_pm_tvel[i] = Vector3.ZERO
			_pm_tacc[i] = Vector3.ZERO
		var fl := 0
		if has_torp: fl |= 1
		if has_ship: fl |= 2
		if p._cached_in_range: fl |= 4
		if p._lc_ok: fl |= 8
		if s.structure.attached == p._lc_mask: fl |= 16
		if s.lod_near: fl |= 32
		_pm_flags[i] = fl
		_pm_norm[i] = p.normal
		_pm_stow[i] = p._stow
		_pm_piv[i] = p._rig._pivot
		_pm_aim[i] = p.aim_local
		_pm_cwant[i] = p._cached_want
		_pm_lcdir[i] = p._lc_dir
		_pm_lposed[i] = p._last_posed
		var io := i * 4
		_pm_ints[io] = p.ammo
		_pm_ints[io + 1] = p._cached_tgt_id
		_pm_ints[io + 2] = cur_tid
		_pm_ints[io + 3] = p._retarget_rng
		var fo := i * 7
		_pm_flts[fo] = p._rig._barrel
		_pm_flts[fo + 1] = p.module.efficiency()
		_pm_flts[fo + 2] = p._cd
		_pm_flts[fo + 3] = p._lead_cd
		_pm_flts[fo + 4] = p._cached_dist
		_pm_flts[fo + 5] = p._tech_spread
		_pm_flts[fo + 6] = p._lc_reach

	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_pdc_step",
		dt, _ps_pos, _ps_vel, _ps_bx, _ps_by, _ps_bz, _ps_dlo, _ps_dhi,
		_ps_boff, _ps_bcnt, _ps_rad, _ps_sq, _ps_box_lo, _ps_box_hi,
		_pm_ship, _pm_norm, _pm_stow, _pm_piv, _pm_aim, _pm_cwant, _pm_lcdir,
		_pm_tpos, _pm_tvel, _pm_tacc, _pm_lposed, _pm_flags, _pm_ints, _pm_flts)
	if not (res is PackedFloat32Array) or res.size() < mn * 14 + 1:
		return false
	var out: PackedFloat32Array = res
	var projs: ProjectileManager = battle.projectiles
	var btime: float = battle.time

	# 1. Apply per-mount state updates & resolve rare hull-triangle checks.
	for i in mn:
		var p := _pm_mounts[i]
		var s := p.ship
		var o := i * 14
		var aim := Vector3(out[o], out[o + 1], out[o + 2])
		p.aim_local = aim
		p._cached_want = Vector3(out[o + 3], out[o + 4], out[o + 5])
		p._cd = out[o + 6]
		p._lead_cd = out[o + 7]
		p._cached_dist = out[o + 8]
		var ofl := int(out[o + 9])
		p._cached_in_range = (ofl & 1) != 0
		p.firing = (ofl & 2) != 0
		p.ammo = int(out[o + 10])
		p._retarget_rng = int(out[o + 11]) | (int(out[o + 12]) << 16)
		p._cached_tgt_id = int(out[o + 13])

		if (ofl & 16) != 0: # lc_updated_clear
			p._lc_dir = aim
			p._lc_reach = p._cached_dist
			p._lc_mask = s.structure.attached
			p._lc_ok = true

		if (ofl & 8) != 0: # need_tri_check (ray intersected hull AABB box)
			var ok := p._aim_line_clear(aim, p._cached_dist)
			if not ok:
				p._cd = maxf(p._cd, 0.0)
				ofl |= 4
			else:
				p.firing = true
				s.reveal(Ship.REVEAL_PDC)
				if p._cd <= 0.0:
					var mp := s.sim_pos + s.sim_basis * (p._rig._pivot + aim * p._rig._barrel)
					var wd := s.sim_basis * aim
					var eff := p.module.efficiency()
					var spread := PDC.SPREAD * p._tech_spread * (2.0 - eff) * (1.0 + (1.0 - s.sensor_quality()) * 2.0)
					var sh_vel := s.velocity
					while p._cd <= 0.0 and p.ammo > 0:
						p._cd += PDC.INTERVAL
						p.ammo -= 1
						var d := p._perturb_local(wd, spread)
						projs.spawn_pdc(mp + d * 2.0, sh_vel + d * PDC.MUZZLE, s, p.target_torp)
		elif p.firing:
			s.reveal(Ship.REVEAL_PDC)

		if (ofl & 4) != 0: # masked (blocked by own hull)
			p._retarget = minf(p._retarget, 0.05)
			var has_torp := p.target_torp != null and p.target_torp.alive
			var m_tgt: Variant = p.target_torp if has_torp else p.target_ship
			if m_tgt != null:
				p._masked_id = m_tgt.get_instance_id()
				p._masked_until = btime + PDC.MASK_MEMORY
			if has_torp:
				if s.pdc_assign.has(p.target_torp):
					s.pdc_assign[p.target_torp] = maxi(0, s.pdc_assign[p.target_torp] - 1)
				p.release_network_claim()

		if (ofl & 32) != 0 or (s.is_player and s.lod_near and aim != p._last_posed): # pose_dirty
			p._pose_dirty_vis = true
		p._parked = p.target_torp == null and p.target_ship == null and aim == p._stow
		if s.lod_near and (p._pose_dirty_vis or p.firing):
			p.commit_visuals()

	# 2. Spawn all shots emitted by the native kernel.
	var shot_n := int(out[mn * 14])
	var so := mn * 14 + 1
	for _k in shot_n:
		var p := _pm_mounts[int(out[so])]
		projs.spawn_pdc(
			Vector3(out[so + 1], out[so + 2], out[so + 3]),
			Vector3(out[so + 4], out[so + 5], out[so + 6]),
			p.ship, p.target_torp)
		so += 7

	# 3. Update per-ship idle flags for ships whose mounts were processed.
	for s in _ps_ships:
		var idle := true
		for p in s.pdcs:
			if not p._parked or p._cd > 0.0:
				idle = false
				break
		s._pdcs_idle = idle
	return true


## Registers all ships' static hull boxes & PDC mounts once at battle start in C++.
func init_pdc_fleet(ships: Array[Ship]) -> void:
	pdc_fleet_ready = false
	_pf_mounts.clear()
	if not has_pdc_fleet or ships.is_empty():
		return
	var sn := ships.size()
	var sh_rad := PackedFloat32Array(); sh_rad.resize(sn)
	var sh_dlo := PackedVector3Array(); sh_dlo.resize(sn)
	var sh_dhi := PackedVector3Array(); sh_dhi.resize(sn)
	var sh_att := PackedInt32Array(); sh_att.resize(sn)
	var sh_boff := PackedInt32Array(); sh_boff.resize(sn)
	var sh_bcnt := PackedInt32Array(); sh_bcnt.resize(sn)
	var box_lo := PackedVector3Array()
	var box_hi := PackedVector3Array()
	_pf_ship_off.resize(sn)
	_pf_ship_cnt.resize(sn)
	_pf_box_ver.resize(sn)
	_pf_pdc_ver.resize(sn)
	var total_m := 0
	for i in sn:
		total_m += ships[i].pdcs.size()
	var m_ship := PackedInt32Array(); m_ship.resize(total_m)
	var m_midx := PackedInt32Array(); m_midx.resize(total_m)
	var m_pos := PackedVector3Array(); m_pos.resize(total_m)
	var m_norm := PackedVector3Array(); m_norm.resize(total_m)
	var m_stow := PackedVector3Array(); m_stow.resize(total_m)
	var m_piv := PackedVector3Array(); m_piv.resize(total_m)
	var m_flts := PackedFloat32Array(); m_flts.resize(total_m * 4)
	var m_ints := PackedInt32Array(); m_ints.resize(total_m * 2)
	var mi := 0
	for si in sn:
		var s := ships[si]
		sh_rad[si] = s.radius
		sh_dlo[si] = s._drawn_aabb.position
		sh_dhi[si] = s._drawn_aabb.end
		sh_att[si] = s.structure.attached
		_pf_box_ver[si] = s._boxes_ver
		_pf_pdc_ver[si] = s._pdc_eff_ver
		var boff := box_lo.size()
		var bcnt := s.hull_boxes.size()
		sh_boff[si] = boff
		sh_bcnt[si] = bcnt
		if bcnt > 0:
			box_lo.resize(boff + bcnt)
			box_hi.resize(boff + bcnt)
			for bi in bcnt:
				var hb := s.hull_boxes[bi]
				box_lo[boff + bi] = hb.position
				box_hi[boff + bi] = hb.end
		_pf_ship_off[si] = mi
		_pf_ship_cnt[si] = s.pdcs.size()
		for p in s.pdcs:
			_pf_mounts.append(p)
			m_ship[mi] = si
			m_midx[mi] = p.mount_idx
			m_pos[mi] = p.mount_pos
			m_norm[mi] = p.normal
			m_stow[mi] = p._stow
			m_piv[mi] = p._rig._pivot
			var fo := mi * 4
			m_flts[fo] = p._rig._barrel
			m_flts[fo + 1] = p._tech_spread
			m_flts[fo + 2] = p._retarget
			m_flts[fo + 3] = p.module.efficiency()
			var io := mi * 2
			m_ints[io] = p.ammo
			m_ints[io + 1] = p._retarget_rng
			mi += 1
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_init",
		sh_rad, sh_dlo, sh_dhi, sh_att, sh_boff, sh_bcnt, box_lo, box_hi,
		m_ship, m_midx, m_pos, m_norm, m_stow, m_piv, m_flts, m_ints)
	if res is PackedInt32Array and res.size() == 1 and res[0] == total_m:
		pdc_fleet_ready = true
		_surf_cls_map.clear()
		_surf_cls_inited.clear()
		_pf_acc.resize(sn); _pf_aim.resize(sn)
		_pf_bx.resize(sn); _pf_by.resize(sn); _pf_bz.resize(sn)
		_pf_prot.resize(sn); _pf_flags.resize(sn); _pf_sc.resize(sn * 5)
		if _has_pdc_hull_tri and sn > 0:
			var sh_cids := PackedInt32Array()
			sh_cids.resize(sn)
			var sh_fmask := PackedInt32Array()
			sh_fmask.resize(sn)
			var hull_tri_done := {}
			for si in sn:
				var s := ships[si]
				var cid_key := str(s.def.id)
				var cid: int = _surf_cls_map.get(cid_key, -1)
				if cid < 0:
					cid = _surf_cls_map.size()
					_surf_cls_map[cid_key] = cid
				if not hull_tri_done.has(cid) and s.hull_tri != null and s.structure != null and s.structure.attached == s._full_mask:
					ClassDB.class_call_static(&"FleetBroadphase", &"pdc_register_class_hull_tri", cid, s.hull_tri.get_faces())
					hull_tri_done[cid] = true
				sh_cids[si] = cid
				sh_fmask[si] = s._full_mask
			ClassDB.class_call_static(&"FleetBroadphase", &"pdc_set_ship_cls_ids", sh_cids, sh_fmask)


## Ensures ship `s` has its class chunk table and external-module bounds synced
## into C++ g_pdc_ships[si] for O(1) native kinetic_surface_query().
func ensure_ship_surface(s: Ship) -> bool:
	if not pdc_fleet_ready or not _has_kinetic_surf or s.battle_idx < 0:
		return false
	var st := s.structure
	if st == null:
		return false
	var surf_ver: int = s._mod_detach_ver ^ (s._boxes_ver << 16)
	if s._surf_sync_ver == surf_ver and s._surf_batch_id == get_instance_id():
		return true
	var cid_key: String = str(s.def.id)
	var cls_id: int = _surf_cls_map.get(cid_key, -1)
	if cls_id < 0:
		cls_id = _surf_cls_map.size()
		_surf_cls_map[cid_key] = cls_id
		if _has_pdc_hull_tri and s.hull_tri != null and st.attached == s._full_mask:
			ClassDB.class_call_static(&"FleetBroadphase", &"pdc_register_class_hull_tri", cls_id, s.hull_tri.get_faces())
	if not _surf_cls_inited.has(cid_key):
		var nb := st._box_app_chunk.size()
		var box_off := PackedInt32Array(); box_off.resize(nb)
		var box_cnt := PackedInt32Array(); box_cnt.resize(nb)
		var total_c := 0
		for bi in nb:
			var arr: PackedInt32Array = st._box_chunks[bi]
			box_off[bi] = total_c
			box_cnt[bi] = arr.size()
			total_c += arr.size()
		var box_cands := PackedInt32Array(); box_cands.resize(total_c)
		var wi := 0
		for bi in nb:
			var arr: PackedInt32Array = st._box_chunks[bi]
			for ci in arr:
				box_cands[wi] = ci
				wi += 1
		var r_cls: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_register_class_chunks",
			cls_id, st._box_app_chunk, box_off, box_cnt, box_cands,
			st._ch_lo, st._ch_hi, st._ch_norm, st._ch_kind)
		if not (r_cls is PackedInt32Array) or (r_cls as PackedInt32Array).size() != 1:
			return false
		if _has_pdc_prepass:
			var full_mesh: TriangleMesh = s.armor_mesh if (s.armor_mesh != null and st.attached == s._full_mask) else ShipBuilder.armor_mesh(s.def, s._full_mask)
			if full_mesh != null:
				ClassDB.class_call_static(&"FleetBroadphase", &"pdc_register_class_mesh", cls_id, full_mesh.get_faces())
		if _has_pdc_prepass_v2:
			_register_class_solids(cls_id, s.def)
		_surf_cls_inited[cid_key] = true
	var exts := s.external_modules
	var ne := exts.size()
	var elo := PackedVector3Array(); elo.resize(ne)
	var ehi := PackedVector3Array(); ehi.resize(ne)
	for ei in ne:
		var eb := exts[ei].aabb
		elo[ei] = eb.position
		ehi[ei] = eb.end
	var r_sh: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_ship_surface",
		s.battle_idx, cls_id, elo, ehi, s._ext_bounds.position, s._ext_bounds.end,
		1 if (s._has_ext_bounds and ne > 0) else 0,
		s._box_orig_i, s._wear_per_dmg, st._deck_min, st._deck_max, st._deck_centres, st._deck_sections,
		s.armor, s.length, s.crew_radius, s.hull_bounds.position, s.hull_bounds.end, st.chunk_mask)
	if r_sh is PackedInt32Array and (r_sh as PackedInt32Array).size() == 1:
		s._surf_sync_ver = surf_ver
		s._surf_batch_id = get_instance_id()
		s._chunk_sync_ver = st.chunk_ver
		_sync_ship_lost_cuts(s)
		return true
	return false


func _sync_ship_lost_cuts(s: Ship) -> void:
	if not _has_pdc_lost_cuts or s.battle_idx < 0:
		return
	var st := s.structure
	if st == null or not st.has_lost_chunks():
		ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_ship_lost_cuts",
			s.battle_idx, _EMPTY_I32, _EMPTY_V3, _EMPTY_V3, _EMPTY_I32, _EMPTY_I32, _EMPTY_I32, _EMPTY_F32, _EMPTY_I32)
		return
	if st._lost_ver != st.chunk_ver:
		st._rebuild_lost_index()
	var nsec := st._lost_by_sec.size()
	var sec_lo := PackedVector3Array(); sec_lo.resize(nsec)
	var sec_hi := PackedVector3Array(); sec_hi.resize(nsec)
	var sec_has := PackedInt32Array(); sec_has.resize(nsec)
	var sec_off := PackedInt32Array(); sec_off.resize(nsec)
	var sec_cnt := PackedInt32Array(); sec_cnt.resize(nsec)
	var all_cuts: Array = []
	for si in nsec:
		var has_s := st._lost_sec_has[si]
		sec_has[si] = has_s
		sec_off[si] = all_cuts.size()
		if has_s != 0:
			var bb: AABB = st._lost_sec_bounds[si]
			sec_lo[si] = bb.position
			sec_hi[si] = bb.end
			var clist: Array = st._lost_by_sec[si]
			sec_cnt[si] = clist.size()
			for c in clist:
				all_cuts.append(c)
		else:
			sec_cnt[si] = 0
	if all_cuts.is_empty():
		ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_ship_lost_cuts",
			s.battle_idx, _EMPTY_I32, _EMPTY_V3, _EMPTY_V3, _EMPTY_I32, _EMPTY_I32, _EMPTY_I32, _EMPTY_F32, _EMPTY_I32)
		return
	var packed := HullFracture._pack_cuts(all_cuts)
	ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_ship_lost_cuts",
		s.battle_idx, st.layout.box_section, sec_lo, sec_hi, sec_has, sec_off, sec_cnt,
		packed[0] as PackedFloat32Array, packed[1] as PackedInt32Array)


func _register_class_solids(cls_id: int, def: Dictionary) -> void:
	# Trigger ShipBuilder's cached solids build once per class and upload to C++.
	ShipBuilder.point_inside_hull(def, 0, Vector3.ZERO, 0.0)
	var g := ShipBuilder.get_geometry(def)
	var lay: Dictionary = g.struct
	var solids_arr: Array = g.solids
	var nsec: int = lay.sections.size()
	var sec_lo := PackedVector3Array(); sec_lo.resize(nsec)
	var sec_hi := PackedVector3Array(); sec_hi.resize(nsec)
	var sec_has := PackedInt32Array(); sec_has.resize(nsec)
	for si in nsec:
		var sb: AABB = lay.sec_boxes[si]
		sec_lo[si] = sb.position
		sec_hi[si] = sb.end
		sec_has[si] = 1 if bool(lay.sec_has[si]) else 0
	var sol_sec := PackedInt32Array()
	var sol_lo := PackedVector3Array()
	var sol_hi := PackedVector3Array()
	var inv_bx := PackedVector3Array()
	var inv_by := PackedVector3Array()
	var inv_bz := PackedVector3Array()
	var inv_o := PackedVector3Array()
	var params := PackedFloat32Array()
	for si in solids_arr.size():
		for e: Array in solids_arr[si]:
			var ab: AABB = e[0]
			var inv: Transform3D = e[1]
			var s0: Array = e[2]
			var s1: Array = e[3]
			sol_sec.append(si)
			sol_lo.append(ab.position)
			sol_hi.append(ab.end)
			inv_bx.append(inv.basis.x)
			inv_by.append(inv.basis.y)
			inv_bz.append(inv.basis.z)
			inv_o.append(inv.origin)
			params.append(float(s0[0])); params.append(float(s1[0]))
			params.append(float(s0[1])); params.append(float(s1[1]))
			params.append(float(s0[2])); params.append(float(s1[2]))
			params.append(float(s0[4])); params.append(float(s1[4]))
			params.append(float(s0[3])); params.append(float(s1[3]))
			params.append(float(int(e[4]))); params.append(float(e[5]))
	ClassDB.class_call_static(&"FleetBroadphase", &"pdc_register_class_solids",
		cls_id, sec_lo, sec_hi, sec_has, sol_sec, sol_lo, sol_hi, inv_bx, inv_by, inv_bz, inv_o, params)


func ensure_ship_chunks(s: Ship) -> bool:
	var st := s.structure
	if st == null or not _has_pdc_prepass or s.battle_idx < 0:
		return false
	if s._chunk_sync_ver == st.chunk_ver and s._surf_batch_id == get_instance_id():
		return true
	var r: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_ship_chunks", s.battle_idx, st.chunk_mask)
	if r is PackedInt32Array and (r as PackedInt32Array).size() == 1:
		s._chunk_sync_ver = st.chunk_ver
		_sync_ship_lost_cuts(s)
		return true
	return false


func ensure_ship_mesh(s: Ship) -> bool:
	var st := s.structure
	if st == null or not _has_pdc_prepass or s.battle_idx < 0 or s.armor_mesh == null:
		return false
	var intact := st.attached == s._full_mask
	var want_ver := 0 if intact else (s._boxes_ver + 1)
	if intact and s._mesh_sync_ver <= 0:
		s._mesh_sync_ver = 0
		return true
	if s._mesh_sync_ver == want_ver and s._surf_batch_id == get_instance_id():
		return true
	var faces: PackedVector3Array = _EMPTY_V3 if intact else s.armor_mesh.get_faces()
	var r: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_ship_mesh", s.battle_idx, faces)
	if r is PackedInt32Array and (r as PackedInt32Array).size() == 1:
		s._mesh_sync_ver = want_ver
		return true
	return false


## Ensures ship `s` has its persistent module/joint/crew ray tables synced into
## C++ g_pdc_ships[si] so kinetic_ray_path_ship() avoids 7 PackedArray marshals per hit.
func ensure_ship_ray(s: Ship) -> bool:
	if not pdc_fleet_ready or not _has_kinetic_ray_ship or s.battle_idx < 0:
		return false
	var bid := get_instance_id()
	var same_b := s._ray_sync_batch_id == bid
	var ray_key: int = s.structure.attached ^ (s._mod_detach_ver << 16)
	var cs := s.crew_sys
	var cver := cs._crew_ver if cs != null else -2
	var need_mj := not same_b or s._ray_sync_jnt_ver != ray_key or s._jnt_ver != ray_key or s._mod_lo.size() != s.modules.size()
	var need_cr := not same_b or cs == null or s._ray_sync_crew_ver != cver or s._crew_ray_ver != cver or s._crew_pos_buf.size() != s.crew.size()
	if not need_mj and not need_cr:
		return true
	DamageModel._sync_ray_cache(s)
	var flags := (1 if need_mj else 0) | (2 if need_cr else 0)
	var r: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_ship_ray",
		s.battle_idx, flags,
		s._mod_lo if need_mj else _EMPTY_V3,
		s._mod_hi if need_mj else _EMPTY_V3,
		s._mod_skip if need_mj else _EMPTY_I32,
		s._jnt_lo if need_mj else _EMPTY_V3,
		s._jnt_hi if need_mj else _EMPTY_V3,
		s._crew_pos_buf if need_cr else _EMPTY_V3,
		s._crew_dead_buf if need_cr else _EMPTY_I32)
	if r is PackedInt32Array and (r as PackedInt32Array).size() == 1:
		s._ray_sync_jnt_ver = ray_key
		s._ray_sync_crew_ver = cver
		s._ray_sync_batch_id = bid
		return true
	return false


var _dmg_mmax := PackedFloat64Array()
var _dmg_msh := PackedFloat64Array()
var _dmg_mden := PackedFloat64Array()
var _dmg_mhol := PackedFloat64Array()
var _dmg_mwpn := PackedInt32Array()
var _dmg_eidx := PackedInt32Array()
var _dmg_jmax := PackedFloat64Array()
var _dmg_cknd := PackedInt32Array()
var _dmg_csec := PackedInt32Array()
var _dmg_mhp := PackedFloat64Array()
var _dmg_mfl := PackedInt32Array()
var _dmg_jhp := PackedFloat64Array()
var _dmg_jkt := PackedFloat64Array()
var _dmg_jpr := PackedInt32Array()
var _dmg_catt := PackedInt32Array()
var _dmg_cexp := PackedFloat64Array()
var _dmg_sbr := PackedInt32Array()
var _dmg_spr := PackedFloat32Array()


## Wave-4 W1: Keeps resident C++ ShipDmgState synchronized with Ship for in-place PDC resolution.
func sync_ship_dmg(s: Ship) -> void:
	if not _has_dmg_res or s.battle_idx < 0 or s.structure == null:
		return
	var bid := get_instance_id()
	var st := s.structure
	var init_key := s._mod_detach_ver ^ (s._boxes_ver << 12) ^ (st.chunk_ver << 24)
	var need_init := s._dmg_init_bid != bid or s._dmg_init_ver != init_key
	if not need_init and not s._dmg_dyn_dirty:
		if s._dmg_pres_dirty and s.crew_sys != null:
			var cs_p := s.crew_sys
			var nsp := cs_p.section_breaches.size()
			_dmg_sbr.resize(nsp); _dmg_spr.resize(nsp)
			for i in nsp:
				_dmg_sbr[i] = cs_p.section_breaches[i]
				_dmg_spr[i] = cs_p.section_pressure[i]
			var rp_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"dmg_sync_pres",
				s.battle_idx, _dmg_sbr, _dmg_spr)
			if rp_v is PackedInt32Array and not (rp_v as PackedInt32Array).is_empty():
				s._dmg_pres_dirty = false
		return
	var mods := s.modules
	var nm := mods.size()
	var jnts := st.joints
	var nj := jnts.size()
	var nc := st._ch_kind.size()
	if need_init:
		_dmg_mmax.resize(nm); _dmg_msh.resize(nm); _dmg_mden.resize(nm); _dmg_mhol.resize(nm); _dmg_mwpn.resize(nm)
		var mod_map := {}
		for i in nm:
			var m := mods[i]
			_dmg_mmax[i] = m.max_hp
			_dmg_msh[i] = m.shielding
			_dmg_mden[i] = m.density
			_dmg_mhol[i] = m._hole_factor
			_dmg_mwpn[i] = (1 if m._is_wpn else 0) | (16 if m.type == "pdc" else 0)
			mod_map[m] = i
		var exts := s.external_modules
		var ne := exts.size()
		_dmg_eidx.resize(ne)
		for i in ne:
			_dmg_eidx[i] = int(mod_map.get(exts[i], -1))
		_dmg_jmax.resize(nj)
		for i in nj:
			_dmg_jmax[i] = jnts[i].max_hp
		_dmg_cknd.resize(nc); _dmg_csec.resize(nc); _dmg_catt.resize(nc); _dmg_cexp.resize(nc)
		for i in nc:
			var ck_i := st._ch_kind[i]
			_dmg_cknd[i] = ck_i
			_dmg_csec[i] = st._ch_sec[i]
			_dmg_catt[i] = 1 if st.has_chunk(i) else 0
			_dmg_cexp[i] = st.struct_exposure(i) if ck_i == ShipBuilder.CHUNK_STRUCTURE else 0.0
		var ri: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"dmg_init_ship",
			s.battle_idx, s.armor, _dmg_mmax, _dmg_msh, _dmg_mden, _dmg_mhol, _dmg_mwpn,
			_dmg_eidx, _dmg_jmax, _dmg_cknd, _dmg_csec, _dmg_catt, _dmg_cexp)
		if not (ri is PackedInt32Array) or (ri as PackedInt32Array).is_empty():
			return
		s._dmg_init_bid = bid
		s._dmg_init_ver = init_key
		s._dmg_dyn_dirty = true
	if s._dmg_dyn_dirty:
		_dmg_mhp.resize(nm); _dmg_mfl.resize(nm)
		for i in nm:
			var m := mods[i]
			_dmg_mhp[i] = m.hp
			_dmg_mfl[i] = (2 if m.offline else 0) | (4 if m.detached else 0) | (8 if (m.wrecked and m.hp <= 0.0) else 0)
		_dmg_jhp.resize(nj); _dmg_jkt.resize(nj); _dmg_jpr.resize(nj)
		for i in nj:
			var jj := jnts[i]
			_dmg_jhp[i] = jj.hp
			_dmg_jkt[i] = jj._kt_cached
			_dmg_jpr[i] = 1 if jj.prefetched else 0
		var cs := s.crew_sys
		var nsec := cs.section_breaches.size() if cs != null else 0
		_dmg_sbr.resize(nsec); _dmg_spr.resize(nsec)
		for i in nsec:
			_dmg_sbr[i] = cs.section_breaches[i]
			_dmg_spr[i] = cs.section_pressure[i]
		var rd: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"dmg_sync_dyn",
			s.battle_idx, st.attached, _dmg_mhp, _dmg_mfl, _dmg_jhp, _dmg_jkt, _dmg_jpr,
			st.chunk_bond, _dmg_sbr, _dmg_spr, s.armor_wear, st.chunk_wear, s._max_wear_mm, s._last_pdc_scar_t)
		if rd is PackedInt32Array and not (rd as PackedInt32Array).is_empty():
			s._dmg_dyn_dirty = false
			s._dmg_pres_dirty = false


## Immediately syncs a ship's hull boxes into C++ after structural breakup
## so sweep_ship_box and pdc_step_fleet stay exact even mid-tick.
func sync_ship_boxes(s: Ship) -> void:
	if not pdc_fleet_ready:
		return
	var si := s.battle_idx
	if si < 0 or si >= _pf_box_ver.size():
		return
	_pf_box_ver[si] = s._boxes_ver
	var bcnt := s.hull_boxes.size()
	var blo := PackedVector3Array(); blo.resize(bcnt)
	var bhi := PackedVector3Array(); bhi.resize(bcnt)
	for bi in bcnt:
		var hb := s.hull_boxes[bi]
		blo[bi] = hb.position
		bhi[bi] = hb.end
	ClassDB.class_call_static(&"FleetBroadphase", &"pdc_update_ship",
		si, s.structure.attached, s.radius, s._drawn_aabb.position, s._drawn_aabb.end, blo, bhi)
	var moff := _pf_ship_off[si]
	var mcnt := _pf_ship_cnt[si]
	if mcnt > 0:
		var ids := PackedInt32Array(); ids.resize(mcnt)
		var effs := PackedFloat32Array(); effs.resize(mcnt)
		var ammos := PackedInt32Array(); ammos.resize(mcnt)
		for k in mcnt:
			var mi := moff + k
			var p := _pf_mounts[mi]
			ids[k] = mi
			effs[k] = -1.0 if p.module.detached else p.module.efficiency()
			ammos[k] = -1
		ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_mounts", ids, effs, ammos)


## Steps threats + all 1,800+ PDC mounts in 1 persistent C++ call with sparse I/O!
func run_pdc_fleet(battle: Node3D, ships: Array[Ship], dt: float, parity := -1, stride := 2) -> bool:
	if not pdc_fleet_ready:
		return false
	var sn := ships.size()
	if sn != _pf_ship_off.size():
		init_pdc_fleet(ships)
		if not pdc_fleet_ready:
			return false
	_pf_tick += 1
	_pf_sync_ids.clear()
	_pf_sync_eff.clear()
	_pf_sync_ammo.clear()

	var use_pose := fleet_pose_valid and _k_pos.size() == sn
	var need_pf_pose := not _pf_kin_synced and not use_pose
	_pf_kin_synced = false
	var use_par := parity >= 0 and parity < stride and _pf_tick > 1 and not need_pf_pose
	var si_start := parity if use_par else 0
	var si_step := stride if use_par else 1
	var th_period := 0.50 if sn >= 600 else Ship.THREAT_PERIOD
	var sparse_pf := sn >= 600 and use_pose and _pf_tick > 1 and not Net.is_multiplayer() and not Game.autotest
	var pf_prep_step := (16 if sn >= 1200 else 8) if sparse_pf else si_step
	var pf_prep_start := (_pf_tick % pf_prep_step) if sparse_pf else si_start
	for si in range(pf_prep_start, sn, pf_prep_step):
		var s := ships[si]
		var fl := 0
		var need_th := false
		var skip_pdc := false
		if s.alive:
			fl |= 1
			if sparse_pf:
				fl |= 1024 # C++ decrements internal threat_timer
			else:
				s._threat_timer -= dt
				if s._threat_timer <= 0.0:
					s._threat_timer += th_period
					need_th = true
					fl |= 128
			var is_out: bool = battle.sh_out[si] != 0
			var has_pwr := (s._kin_power if s._kin_cache_tick >= 0 else s.power()) > 0.0
			if is_out or not has_pwr: fl |= 2
			if s.pdc_offensive: fl |= 4
			if s._net_active_cached: fl |= 8
			if s.lod_near: fl |= 16
			if s.is_player: fl |= 32
			if s.is_player or s.owner_peer_id > 0 or s.pdc_mode == Ship.PdcMode.MANUAL or s.pdc_manual_override:
				skip_pdc = true
				fl |= 64
			# Sync structural breakups (rare) or immediate damage/periodic repair efficiency changes
			var broke := s._boxes_ver != _pf_box_ver[si]
			if broke:
				_pf_box_ver[si] = s._boxes_ver
				var bcnt := s.hull_boxes.size()
				var blo := PackedVector3Array(); blo.resize(bcnt)
				var bhi := PackedVector3Array(); bhi.resize(bcnt)
				for bi in bcnt:
					var hb := s.hull_boxes[bi]
					blo[bi] = hb.position
					bhi[bi] = hb.end
				ClassDB.class_call_static(&"FleetBroadphase", &"pdc_update_ship",
					si, s.structure.attached, s.radius, s._drawn_aabb.position, s._drawn_aabb.end, blo, bhi)
			var pdc_dirty := s._pdc_eff_ver != _pf_pdc_ver[si]
			if not skip_pdc and (broke or pdc_dirty):
				_pf_pdc_ver[si] = s._pdc_eff_ver
				var intact_bus := s.structure.attached == s._full_mask
				var moff := _pf_ship_off[si]
				var mcnt := _pf_ship_cnt[si]
				for k in mcnt:
					var mi := moff + k
					var p := _pf_mounts[mi]
					var eff := -1.0 if p.module.detached else (p.module.efficiency() if (intact_bus or s.has_reactor_power(p.mount_section)) else 0.0)
					_pf_sync_ids.append(mi)
					_pf_sync_eff.append(eff)
					_pf_sync_ammo.append(-1)
		else:
			fl |= 2 | 64
		_pf_flags[si] = fl
		if need_pf_pose:
			var gb := s.sim_basis
			_pf_acc[si] = s.accel
			_pf_aim[si] = s.sim_pos + gb * s._aim_offset
			_pf_bx[si] = gb.x
			_pf_by[si] = gb.y
			_pf_bz[si] = gb.z
		var prot := -1
		if (need_th or sparse_pf) and s.ai != null and s.ai._ord_protect != null:
			prot = s.ai._ord_protect.battle_idx
		_pf_prot[si] = prot
		if need_th or sparse_pf or _pf_tick == 1 or s._kin_cache_tick == _kin_tick or s.is_player:
			var so := si * 5
			_pf_sc[so] = s._sensor_qual_cached if s._kin_cache_tick >= 0 else s.sensor_quality()
			_pf_sc[so + 1] = s._ally_pri_scale
			_pf_sc[so + 2] = s._net_spread_penalty
			_pf_sc[so + 3] = battle.sh_vip_w[si]
			_pf_sc[so + 4] = s.radius
	if sparse_pf and RenderLod._lod_inited_bid == battle.get_instance_id():
		for nsi in RenderLod.near_node_ships:
			var ns_sh := ships[nsi]
			if ns_sh.alive:
				var fl_n := _pf_flags[nsi]
				if ns_sh.lod_near: fl_n |= 16
				else: fl_n &= ~16
				_pf_flags[nsi] = fl_n
				var broke_n := ns_sh._boxes_ver != _pf_box_ver[nsi]
				var pdc_d_n := ns_sh._pdc_eff_ver != _pf_pdc_ver[nsi]
				if broke_n:
					_pf_box_ver[nsi] = ns_sh._boxes_ver
					var bcnt_n := ns_sh.hull_boxes.size()
					var blo_n := PackedVector3Array(); blo_n.resize(bcnt_n)
					var bhi_n := PackedVector3Array(); bhi_n.resize(bcnt_n)
					for bi in bcnt_n:
						var hb_n := ns_sh.hull_boxes[bi]
						blo_n[bi] = hb_n.position; bhi_n[bi] = hb_n.end
					ClassDB.class_call_static(&"FleetBroadphase", &"pdc_update_ship",
						nsi, ns_sh.structure.attached, ns_sh.radius, ns_sh._drawn_aabb.position, ns_sh._drawn_aabb.end, blo_n, bhi_n)
				if (broke_n or pdc_d_n) and (_pf_flags[nsi] & 64) == 0:
					_pf_pdc_ver[nsi] = ns_sh._pdc_eff_ver
					var intact_n := ns_sh.structure.attached == ns_sh._full_mask
					var moff_n := _pf_ship_off[nsi]
					for k in _pf_ship_cnt[nsi]:
						var mi_n := moff_n + k
						var pm_n := _pf_mounts[mi_n]
						_pf_sync_ids.append(mi_n)
						_pf_sync_eff.append(-1.0 if pm_n.module.detached else (pm_n.module.efficiency() if (intact_n or ns_sh.has_reactor_power(pm_n.mount_section)) else 0.0))
						_pf_sync_ammo.append(-1)
	if _pf_tick == 1 and sn >= 600 and use_pose and not Net.is_multiplayer() and not Game.autotest:
		for si in sn:
			if (_pf_flags[si] & 1) != 0:
				_pf_flags[si] |= 1024

	if not _pf_sync_ids.is_empty():
		ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_mounts", _pf_sync_ids, _pf_sync_eff, _pf_sync_ammo)

	var idx: ShipIndex = battle.index
	var btime: float = battle.time
	var t_pf := Prof.begin()
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_step_fleet",
		dt, btime, battle.sh_pos, battle.sh_vel,
		_EMPTY_V3 if use_pose else _pf_acc, _EMPTY_V3 if use_pose else _pf_aim,
		_EMPTY_V3 if use_pose else _pf_bx, _EMPTY_V3 if use_pose else _pf_by, _EMPTY_V3 if use_pose else _pf_bz,
		battle.sh_fac, _pf_prot, _pf_flags, _pf_sc,
		battle.tp_pos, battle.tp_vel, battle.tp_acc, battle.tp_fac, battle.tp_tgt_idx, battle.tp_uid,
		battle.tp_net_cnt0, battle.tp_net_cnt1,
		idx.seen_pos[0], idx.seen_vel[0], idx.seen_rad[0], idx.seen_bidx[0],
		idx.seen_pos[1], idx.seen_vel[1], idx.seen_rad[1], idx.seen_bidx[1],
		idx.max_radius, idx.max_speed, th_period, parity if use_par else -1, si_step)
	t_pf = Prof.end(&"pdc.cpp", t_pf)
	if not (res is PackedFloat32Array) or res.size() < 8:
		return false

	var out: PackedFloat32Array = res
	var n_th_ships := int(out[0])
	var th_floats := int(out[1])
	var shot_n := int(out[2])
	var pose_n := int(out[3])
	var tri_n := int(out[4])
	var claim_n := int(out[5])
	var rev_n := int(out[6])
	var empty_n := int(out[7])

	var tp_list: Array = battle.tp_list
	var seen0: Array = idx.seen[0]
	var seen1: Array = idx.seen[1]
	var off := 8

	# 1. Threat & close-enemy updates (~22 ships/tick)
	for _i in n_th_ships:
		var s := ships[int(out[off])]
		s.incoming = int(out[off + 1])
		var nt := int(out[off + 2])
		off += 3
		if not s.threats.is_empty():
			s.threats.clear()
		if not s.pdc_assign.is_empty():
			s.pdc_assign.clear()
		for _j in nt:
			var ti := int(out[off])
			var pri := out[off + 1]
			off += 2
			s.threats.append([pri, tp_list[ti], ti])
		var nc := int(out[off])
		off += 1
		if not s.close_enemies.is_empty():
			s.close_enemies.clear()
		if nc > 0:
			var eships := seen1 if s.faction_id == 0 else seen0
			for _j in nc:
				s.close_enemies.append(eships[int(out[off])])
				off += 1
	off = 8 + th_floats
	t_pf = Prof.end(&"pdc.th", t_pf)

	# 2. Spawn all PDC bursts emitted by C++ in one batch resize
	if shot_n > 0:
		var projs: ProjectileManager = battle.projectiles
		projs.spawn_pdc_batch(ships, tp_list, out, off, shot_n)
		off += shot_n * 8
	t_pf = Prof.end(&"pdc.spawn", t_pf)

	# 3. Pose & muzzle-flash updates for lod_near ships only (~10-40 mounts)
	for _k in pose_n:
		var p := _pf_mounts[int(out[off])]
		p.aim_local = Vector3(out[off + 1], out[off + 2], out[off + 3])
		p.firing = out[off + 4] > 0.5
		p.ammo = int(out[off + 5])
		p._pose_dirty_vis = true
		p.commit_visuals()
		off += 6

	# 4. Rare hull-triangle checks (~2-10 mounts)
	if tri_n > 0:
		_pf_tri_ids.resize(tri_n)
		_pf_tri_ok.resize(tri_n)
		for k in tri_n:
			var mi := int(out[off])
			var aim := Vector3(out[off + 1], out[off + 2], out[off + 3])
			var dist := out[off + 4]
			var ti := int(out[off + 5])
			off += 6
			var p := _pf_mounts[mi]
			var s := p.ship
			p.aim_local = aim
			var ok := p._aim_line_clear(aim, dist)
			_pf_tri_ids[k] = mi
			_pf_tri_ok[k] = 1 if ok else 0
			if not ok and ti >= 0:
				p.release_network_claim()
			elif ok:
				s.reveal(Ship.REVEAL_PDC)
				if s.lod_near:
					p.firing = true
					p.commit_visuals()
		ClassDB.class_call_static(&"FleetBroadphase", &"pdc_resolve_tri", _pf_tri_ids, _pf_tri_ok, btime)
	Prof.end(&"pdc.tri", t_pf)

	# 5. Sparse PDC network claim updates (~5-20 changes)
	for _k in claim_n:
		var p := _pf_mounts[int(out[off])]
		var uid := int(out[off + 1])
		off += 2
		p.apply_network_claim(uid, p.ship.pdc_net_node if uid >= 0 else null)

	# 6. Stealth reveal for ships that fired PDCs
	for _k in rev_n:
		ships[int(out[off])].reveal(Ship.REVEAL_PDC)
		off += 1

	# 7. Sync empty-ammo mounts back to GDScript
	for _k in empty_n:
		_pf_mounts[int(out[off])].ammo = 0
		off += 1

	# 8. Step player / manual / human-controlled ships natively in GDScript for 100% exact UI/control
	# Restrict to current parity slice when parity-split is active so manual mounts step once per cycle.
	for si in range(si_start, sn, si_step):
		if (_pf_flags[si] & 65) == 65: # alive + skip_pdc
			var s := ships[si]
			if not s.pdcs.is_empty():
				PDC.update_all(s.pdcs, dt, s.sim_basis, s.sim_pos, true, false)
	return true


func mark_torp_ship_dirty(s: Ship) -> void:
	if _tp_sh_fl.size() > 0:
		_tp_dirty_ships.append(s)


## Batch-steps ZEM guidance, kinematics, and broadphase ship-hit filtering for
## all live torpedoes in 1 native C++17 call, delegating rare RNG/reacquire
## ticks and actual hit checks back to Torpedo.
func run_torpedoes(battle: Node, torps: Array[Torpedo], dt: float) -> bool:
	if not has_torp_step or torps.size() < 8:
		return false
	var nt := torps.size()
	var ships: Array[Ship] = battle.ships
	var ns := ships.size()
	if _tp_pos.size() != nt:
		_tp_pos.resize(nt); _tp_vel.resize(nt); _tp_jink.resize(nt)
		_tp_sc.resize(nt * 4); _tp_int.resize(nt * 2)
	var use_pose := fleet_pose_valid and _k_pos.size() == ns
	var tp_init := _tp_sh_sc.size() != ns * 2 or _tp_sh_fl.size() != ns
	if tp_init:
		_tp_sh_sc.resize(ns * 2); _tp_sh_fl.resize(ns)
		_tp_dirty_ships.clear()
	if not use_pose and _tp_sh_pos.size() != ns:
		_tp_sh_pos.resize(ns); _tp_sh_prev.resize(ns); _tp_sh_vel.resize(ns)
		_tp_sh_acc.resize(ns); _tp_sh_aim.resize(ns)
	if use_pose and ns >= 600 and not tp_init:
		if not _tp_dirty_ships.is_empty():
			for ds in _tp_dirty_ships:
				var si := ds.battle_idx
				if si >= 0 and si < ns:
					_tp_sh_sc[si * 2] = ds.radius
					_tp_sh_sc[si * 2 + 1] = ds._ecm_cached if ds._kin_cache_tick >= 0 else (ds.ecm_strength() if ds.alive else 0.0)
					_tp_sh_fl[si] = (1 if ds.alive else 0) | (2 if ds.hidden else 0) | ((ds.faction_id & 1) << 2)
			_tp_dirty_ships.clear()
	else:
		_tp_dirty_ships.clear()
		for si in ns:
			var s := ships[si]
			if not use_pose:
				var sp := s.sim_pos
				_tp_sh_pos[si] = sp
				_tp_sh_prev[si] = s.prev_position
				_tp_sh_vel[si] = s.velocity
				_tp_sh_acc[si] = s.accel
				_tp_sh_aim[si] = sp + s.sim_basis * s._aim_offset
			_tp_sh_sc[si * 2] = s.radius
			_tp_sh_sc[si * 2 + 1] = s._ecm_cached if s._kin_cache_tick >= 0 else (s.ecm_strength() if s.alive else 0.0)
			_tp_sh_fl[si] = (1 if s.alive else 0) | (2 if s.hidden else 0) | ((s.faction_id & 1) << 2)
	for i in nt:
		var tp := torps[i]
		_tp_pos[i] = tp.sim_pos
		_tp_vel[i] = tp.velocity
		_tp_jink[i] = tp._jink
		var o4 := i * 4
		_tp_sc[o4] = tp.age
		_tp_sc[o4 + 1] = tp.fuel
		_tp_sc[o4 + 2] = tp.lost_lock
		_tp_sc[o4 + 3] = tp._jink_t
		_tp_int[i * 2] = tp.faction_id
		var tgt := tp.target
		_tp_int[i * 2 + 1] = tgt.battle_idx if (tgt != null and not tgt.is_out()) else -1
	var fx: Effects = battle.effects
	var frags: Array = fx.fragments
	var nf := frags.size()
	_tp_fr_pos.resize(nf)
	_tp_fr_rad.resize(nf)
	var fn := 0
	for fi in nf:
		var fr: ShipFragment = frags[fi]
		if fr.alive:
			_tp_fr_pos[fn] = fr.position
			_tp_fr_rad[fn] = fr.radius + (fr.position - fr.prev_position).length()
			fn += 1
	if fn != nf:
		_tp_fr_pos.resize(fn)
		_tp_fr_rad.resize(fn)
	var has_tears := 0
	if fx._tear_free_count > 0:
		has_tears = 2 if (fx._tear_native_synced and fx._tear_native_count == fx._tear_free_count) else 1
	var tb_lo: Vector3 = fx._tear_free_bounds.position - Vector3(2.5, 2.5, 2.5) if has_tears > 0 else Vector3.ZERO
	var tb_hi: Vector3 = fx._tear_free_bounds.end + Vector3(2.5, 2.5, 2.5) if has_tears > 0 else Vector3.ZERO
	var rng_seed := randi() & 0x7FFFFFFF
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_step_torpedoes",
		_tp_pos, _tp_vel, _tp_jink, _tp_sc, _tp_int,
		_EMPTY_V3 if use_pose else _tp_sh_pos, _EMPTY_V3 if use_pose else _tp_sh_prev,
		_EMPTY_V3 if use_pose else _tp_sh_vel, _EMPTY_V3 if use_pose else _tp_sh_acc,
		_EMPTY_V3 if use_pose else _tp_sh_aim, _tp_sh_sc, _tp_sh_fl,
		dt, battle.index.max_speed, rng_seed, _tp_fr_pos, _tp_fr_rad, tb_lo, tb_hi, has_tears)
	if not res is PackedFloat32Array or (res as PackedFloat32Array).size() != nt * 16:
		return false
	var out: PackedFloat32Array = res
	for i in nt:
		var tp := torps[i]
		if not tp.alive:
			continue
		var o := i * 16
		var fl := int(out[o + 15])
		# Fall back only when C++ needs _reacquire() OR an earlier torpedo knocked out our target.
		if (fl & 1) != 0 or (_tp_int[i * 2 + 1] >= 0 and (tp.target == null or tp.target.is_out())):
			tp.step(dt)
		else:
			tp.step_from_batch(dt,
				Vector3(out[o], out[o + 1], out[o + 2]),
				Vector3(out[o + 3], out[o + 4], out[o + 5]),
				Vector3(out[o + 6], out[o + 7], out[o + 8]),
				Vector3(out[o + 9], out[o + 10], out[o + 11]),
				out[o + 12], out[o + 13], out[o + 14], fl)
	return true


## Pack a single ship's crew slots into `flts` (12 floats/crew) and `flags` (1 int/crew) at `base_idx`.
static func _pack_ship_crew(s: Ship, flts: PackedFloat32Array, flags: PackedInt32Array, base_idx: int) -> void:
	var crew := s.crew
	var cap: CrewMember = s.stations.get("captain")
	var pil: CrewMember = s.stations.get("pilot")
	var gun: CrewMember = s.stations.get("gunner")
	for i in crew.size():
		var c := crew[i]
		var idx := base_idx + i
		var o := idx * 12
		flts[o] = c.hp
		flts[o + 1] = c.fatigue
		flts[o + 2] = c.g_stress
		flts[o + 3] = c.juice_level
		flts[o + 4] = c.toxicity
		flts[o + 5] = c.morale
		flts[o + 6] = c.g_tolerance
		flts[o + 7] = c.juice_discipline
		flts[o + 8] = c.skill
		flts[o + 9] = c.oxygen
		flts[o + 10] = c.bleeding
		flts[o + 11] = c.suit_integrity
		var fl := 0
		if c.buckled: fl |= 1
		if c.unconscious: fl |= 2
		if c.pos != c.dest_pos or c.task == "brace" or c.task == "transit" or (not c.buckled and c.task == "station"):
			fl |= 4
		if c.in_vacuum: fl |= 8
		if c.base_role == "engineer": fl |= 16
		if c == cap:
			fl |= 32
			if c.base_role == "captain": fl |= 256
		if c == pil:
			fl |= 64
			if c.base_role == "pilot": fl |= 512
		if c == gun:
			fl |= 128
			if c.base_role == "gunner": fl |= 1024
		if c.injury_kind == "hypoxia": fl |= 2048
		if c.stabilized: fl |= 4096
		if c.pinned: fl |= 8192
		var si_c := c.section_idx if (c.section_idx >= 0 and c.section_idx < 64) else 255
		fl |= (si_c << 16)
		flags[idx] = fl


## Initializes persistent C++ crew physiology buffers once at battle start.
func init_crew_fleet(ships: Array[Ship]) -> void:
	crew_fleet_ready = false
	if not has_crew_fleet or ships.is_empty():
		return
	var sn := ships.size()
	var sh_off := PackedInt32Array(); sh_off.resize(sn)
	var sh_cnt := PackedInt32Array(); sh_cnt.resize(sn)
	var sh_stand := PackedFloat32Array(); sh_stand.resize(sn)
	var total_c := 0
	for si in sn:
		var s := ships[si]
		sh_off[si] = total_c
		var cn := s.crew.size()
		sh_cnt[si] = cn
		sh_stand[si] = s.crew_sys._stand_in if s.crew_sys != null else 0.72
		if sn >= 600 and not s.is_player and s.crew_sys != null:
			s.crew_sys._tick_cd = (si / 7) % 4
			s._repair_timer = float((si / 7) % 8) * 0.20
		elif sn >= 250 and not s.is_player and s.crew_sys != null:
			# Avoid gcd(CREW_STEP_TICKS, 3) == 3 lockstep waves across 3-phase crew splits.
			s.crew_sys._tick_cd = (si / 3) % 8
			s._repair_timer = float((si / 3) % 16) * 0.05
		total_c += cn
	var c_flts := PackedFloat32Array(); c_flts.resize(total_c * 12)
	var c_flags := PackedInt32Array(); c_flags.resize(total_c)
	for si in sn:
		var s := ships[si]
		_pack_ship_crew(s, c_flts, c_flags, sh_off[si])
		if s.crew_sys != null:
			s.crew_sys._c_dirty = false
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"crew_init",
		sh_off, sh_cnt, sh_stand, c_flts, c_flags)
	if res is PackedInt32Array and (res as PackedInt32Array).size() == 1 and res[0] == total_c:
		_cf_ship_cnt = sh_cnt
		_cf_ship_cap = sh_cnt.duplicate()
		crew_fleet_ready = true


## Pushes a ship's GDScript crew state into C++ after injury/station/movement mutation.
func sync_crew_ship(s: Ship) -> bool:
	if not crew_fleet_ready or s.battle_idx < 0 or s.battle_idx >= _cf_ship_cap.size():
		return false
	var cn := s.crew.size()
	if cn > _cf_ship_cap[s.battle_idx]:
		if s.crew_sys != null:
			s.crew_sys._c_native_disabled = true
			s.crew_sys._c_in_native = false
		return false
	_cf_sync_flts.resize(cn * 12)
	_cf_sync_flags.resize(cn)
	_pack_ship_crew(s, _cf_sync_flts, _cf_sync_flags, 0)
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"crew_sync_ship", s.battle_idx, _cf_sync_flts, _cf_sync_flags)
	var ok: bool = res is PackedInt32Array and (res as PackedInt32Array).size() == 1 and int((res as PackedInt32Array)[0]) == 1
	if s.crew_sys != null:
		if ok:
			_cf_ship_cnt[s.battle_idx] = cn
			s.crew_sys._c_dirty = false
		else:
			s.crew_sys._c_native_disabled = true
			s.crew_sys._c_in_native = false
	return ok


func init_rail_fleet(ships: Array[Ship]) -> void:
	rail_fleet_ready = false
	_rg_mounts.clear()
	_rg_dirty.clear()
	_rg_tick = 0
	if not has_rail_fleet or ships.is_empty():
		return
	var sn := ships.size()
	var m_ship := PackedInt32Array()
	var m_fl := PackedInt32Array()
	var m_inv := PackedFloat32Array()
	var m_norm := PackedVector3Array()
	var m_stow := PackedVector3Array()
	var m_chg := PackedFloat32Array()
	for si in sn:
		var s := ships[si]
		for r in s.railguns:
			var mi := _rg_mounts.size()
			r._rg_id = mi
			r._rg_dirty_mask = 0
			r._rg_queued = false
			_rg_mounts.append(r)
			m_ship.append(si)
			m_fl.append((1 if r._is_turret else 0) | (2 if r.coast_only else 0))
			m_inv.append(r._inv_reload)
			m_norm.append(r.normal)
			m_stow.append(r._stow)
			m_chg.append(r.charge)
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"rail_init_fleet",
		m_ship, m_fl, m_inv, m_norm, m_stow, m_chg)
	if res is PackedInt32Array and (res as PackedInt32Array).size() == 1 and res[0] == _rg_mounts.size():
		_rg_sh_flags.resize(sn); _rg_sh_pwr.resize(sn); _rg_sh_gf.resize(sn)
		for si in sn:
			var s := ships[si]
			_rg_sh_flags[si] = (1 if (s.alive and not s.derelict) else 0) | (2 if s.lod_near else 0) | (4 if s.is_player else 0)
			_rg_sh_pwr[si] = 1.0
			_rg_sh_gf[si] = 1.0
		rail_fleet_ready = true


func mark_rail_dirty(r: Railgun) -> void:
	if rail_fleet_ready and r._rg_id >= 0 and not r._rg_queued:
		r._rg_queued = true
		_rg_dirty.append(r)


## Batch-steps all active railgun mounts across the fleet in 1 C++ call using g_fleet_pose.
func run_railguns(ships: Array[Ship], dt: float, parity := -1, stride := 1) -> bool:
	if not has_railguns or not fleet_pose_valid:
		return false
	var sn := ships.size()
	if rail_fleet_ready and sn >= 250 and _rg_sh_flags.size() == sn and not Net.is_multiplayer() and not Game.autotest:
		_rg_tick += 1
		var full_sync := (_rg_tick == 1)
		var bnode: Node = ships[0].battle if sn > 0 else null
		# Refresh 1/8th rotating ship power/gunner/lod_near slice + near_node_ships + player
		var s_start := 0 if full_sync else (_rg_tick & 7)
		var s_step := 1 if full_sync else 8
		for si in range(s_start, sn, s_step):
			var s := ships[si]
			if s.railguns.is_empty():
				continue
			if s.alive and not s.derelict:
				var p := s._kin_power if s._kin_cache_tick >= 0 else s.power()
				var gf := 0.0
				if p > 0.0:
					gf = s.crew_sys._wpn_st_factor if s.crew_sys != null else s.weapons_station_factor()
				_rg_sh_flags[si] = 1 | (2 if s.lod_near else 0) | (4 if s.is_player else 0)
				_rg_sh_pwr[si] = p
				_rg_sh_gf[si] = gf
			else:
				_rg_sh_flags[si] = 0
				_rg_sh_pwr[si] = 0.0
				_rg_sh_gf[si] = 0.0
		if not full_sync and bnode != null and RenderLod._lod_inited_bid == bnode.get_instance_id():
			for nsi in RenderLod.near_node_ships:
				var ns_s := ships[nsi]
				if ns_s.railguns.is_empty():
					continue
				if ns_s.alive and not ns_s.derelict:
					var p_n := ns_s._kin_power if ns_s._kin_cache_tick >= 0 else ns_s.power()
					var gf_n := 0.0
					if p_n > 0.0:
						gf_n = ns_s.crew_sys._wpn_st_factor if ns_s.crew_sys != null else ns_s.weapons_station_factor()
					_rg_sh_flags[nsi] = 1 | (2 if ns_s.lod_near else 0) | (4 if ns_s.is_player else 0)
					_rg_sh_pwr[nsi] = p_n
					_rg_sh_gf[nsi] = gf_n
				else:
					_rg_sh_flags[nsi] = 0
		if bnode != null and bnode.player != null and bnode.player.alive:
			var pl: Ship = bnode.player
			for pr in pl.railguns:
				if pr._rg_id >= 0:
					pr._rg_dirty_mask |= 8 | 4
					mark_rail_dirty(pr)
		var dn := _rg_dirty.size()
		_rg_d_ids.resize(dn); _rg_d_chg.resize(dn); _rg_d_eff.resize(dn)
		_rg_d_cmd.resize(dn); _rg_d_fl.resize(dn)
		for k in dn:
			var r := _rg_dirty[k]
			r._rg_queued = false
			var dm := r._rg_dirty_mask
			r._rg_dirty_mask = 0
			var s := r.ship
			var psec := s.structure == null or s.structure.attached == s._full_mask or s.has_reactor_power(r.mount_section)
			_rg_d_ids[k] = r._rg_id
			_rg_d_chg[k] = r.charge
			_rg_d_eff[k] = r.module.efficiency()
			_rg_d_cmd[k] = r.cmd_dir
			_rg_d_fl[k] = (1 if psec else 0) | (dm & 14)
		_rg_dirty.clear()
		var res_rf: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"rail_step_fleet",
			dt, parity if stride > 1 else -1, stride, _rg_sh_flags, _rg_sh_pwr, _rg_sh_gf,
			_rg_d_ids, _rg_d_chg, _rg_d_eff, _rg_d_cmd, _rg_d_fl)
		if res_rf is PackedFloat32Array:
			var out_rf: PackedFloat32Array = res_rf
			var nf := out_rf.size()
			var j := 0
			while j + 6 <= nf:
				var r := _rg_mounts[int(out_rf[j])]
				var ofl := int(out_rf[j + 5])
				r.charge = out_rf[j + 1]
				if (ofl & 1) != 0:
					r.aim_local = Vector3(out_rf[j + 2], out_rf[j + 3], out_rf[j + 4])
				if (ofl & 2) != 0 and r._rig != null and not r.module.detached:
					r._last_posed = r.aim_local
					r._rig.pose(r.aim_local)
				if (ofl & 4) != 0:
					r.ship.battle.effects.rail_charging(r)
				j += 6
			return true
	_rg_refs.clear()
	_rg_ships.clear()
	var si_start := parity if (parity >= 0 and stride > 1) else 0
	var si_step := stride if (parity >= 0 and stride > 1) else 1
	var ng := 0
	for si in range(si_start, sn, si_step):
		var s := ships[si]
		if not s.alive or s.derelict or s._rails_idle or s.railguns.is_empty():
			continue
		for r in s.railguns:
			if r.charge < 1.0 or r.cmd_dir != Vector3.ZERO or (r._is_turret and r.aim_local.distance_squared_to(r._stow) > 1e-6) or (s.lod_near and r._is_turret and r._last_posed != r.aim_local):
				ng += 1
	if ng == 0:
		return true
	_rg_refs.resize(ng)
	_rg_ships.resize(ng)
	if _rg_sidx.size() != ng:
		_rg_sidx.resize(ng); _rg_flags.resize(ng); _rg_sc.resize(ng * 5)
		_rg_aim.resize(ng); _rg_cmd.resize(ng); _rg_norm.resize(ng)
		_rg_stow.resize(ng); _rg_lpos.resize(ng)
	var k := 0
	for si in range(si_start, sn, si_step):
		var s := ships[si]
		if not s.alive or s.derelict or s._rails_idle or s.railguns.is_empty():
			continue
		var any_active := false
		for r in s.railguns:
			if r.charge < 1.0 or r.cmd_dir != Vector3.ZERO or (r._is_turret and r.aim_local.distance_squared_to(r._stow) > 1e-6) or (s.lod_near and r._is_turret and r._last_posed != r.aim_local):
				any_active = true
				break
		if not any_active:
			continue
		var p := s._kin_power if s._kin_cache_tick >= 0 else s.power()
		var gf := 0.0
		if p > 0.0:
			gf = s.crew_sys._gunner_factor if (s.crew_sys != null and s.crew_sys._gunner_factor > 0.0) else s.weapons_station_factor()
		var pose_vis := s.lod_near
		var is_pl := s.is_player
		var dg := s.drive_g
		var intact_bus := s.structure != null and s.structure.attached == s._full_mask
		var bidx := s.battle_idx
		s._rails_idle = true
		for r in s.railguns:
			var cmd := r.cmd_dir
			if not (r.charge < 1.0 or cmd != Vector3.ZERO or (r._is_turret and r.aim_local.distance_squared_to(r._stow) > 1e-6) or (pose_vis and r._is_turret and r._last_posed != r.aim_local)):
				if r._is_turret and p > 0.0 and (intact_bus or s.has_reactor_power(r.mount_section)):
					s._rails_idle = false
				continue
			_rg_refs[k] = r
			_rg_ships[k] = s
			_rg_sidx[k] = bidx
			var fl := 0
			var powered := p > 0.0 and (intact_bus or s.has_reactor_power(r.mount_section))
			if powered: fl |= 1
			if r._is_turret: fl |= 2
			if r.coast_only and dg > Railgun.COAST_G: fl |= 4
			if cmd != Vector3.ZERO: fl |= 8
			if pose_vis: fl |= 16
			if is_pl: fl |= 32
			_rg_flags[k] = fl
			var o := k * 5
			_rg_sc[o] = r.charge
			_rg_sc[o + 1] = r._inv_reload
			_rg_sc[o + 2] = p
			_rg_sc[o + 3] = gf
			_rg_sc[o + 4] = r.module.efficiency()
			_rg_aim[k] = r.aim_local
			_rg_cmd[k] = cmd
			_rg_norm[k] = r.normal
			_rg_stow[k] = r._stow
			_rg_lpos[k] = r._last_posed
			k += 1
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_railguns",
		dt, _rg_sidx, _rg_flags, _rg_sc, _rg_aim, _rg_cmd, _rg_norm, _rg_stow, _rg_lpos)
	if not (res is PackedFloat32Array) or (res as PackedFloat32Array).size() != ng * 5:
		for i in ng:
			_rg_ships[i]._rails_idle = false
		return false
	var out: PackedFloat32Array = res
	for i in ng:
		var r := _rg_refs[i]
		var s := _rg_ships[i]
		var o := i * 5
		r.charge = out[o]
		var ofl := int(out[o + 4])
		if (ofl & 8) != 0:
			s._rails_idle = false
		if (ofl & 1) != 0:
			r.aim_local = Vector3(out[o + 1], out[o + 2], out[o + 3])
		if (ofl & 2) != 0 and r._rig != null:
			r._last_posed = r.aim_local
			r._rig.pose(r.aim_local)
		if (ofl & 4) != 0:
			s.battle.effects.rail_charging(r)
	return true


## Pulls C++ crew physiology fields back into GDScript CrewMember objects (no-op if clean).
func pull_crew_ship(s: Ship) -> void:
	if not crew_fleet_ready or s == null or s.battle_idx < 0:
		return
	var cs := s.crew_sys
	if cs != null and not cs._c_in_native:
		return
	if cs != null:
		cs._c_in_native = false
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"crew_pull_ship", s.battle_idx)
	if not (res is PackedFloat32Array) or (res as PackedFloat32Array).is_empty():
		return
	var out: PackedFloat32Array = res
	var crew := s.crew
	var cn := mini(crew.size(), out.size() / 9)
	for i in cn:
		var c := crew[i]
		var o := i * 9
		c.hp = out[o]
		c.fatigue = out[o + 1]
		c.g_stress = out[o + 2]
		c.juice_level = out[o + 3]
		c.toxicity = out[o + 4]
		c.morale = out[o + 5]
		c.oxygen = out[o + 6]
		c.bleeding = out[o + 7]
		var fl := int(out[o + 8])
		c.in_vacuum = (fl & 8) != 0
		c.stabilized = (fl & 4096) != 0
		c.pinned = (fl & 8192) != 0
		if (fl & 16384) != 0:
			c.injury_kind = "bleeding"
	if cs != null:
		cs._c_any_bleed = false


## Steps all advancing seated/pressurized AI ships' crew physiology in 1 C++ call.
## Returns any ship that triggered a blackout/stroke/toxicity/medical event so caller
## runs exact GDScript step_body_serial() with zero RNG/event drift!
## When `parity >= 0` (0..stride-1), steps only ships matching `(si % stride) == parity`
## so mega-battles split crew load evenly across pipelined 60 Hz ticks.
func run_crew_fleet(ships: Array[Ship], dt: float, parity := -1, stride := 2) -> void:
	_cf_sh_refs.clear()
	_cf_sh_idxs.clear()
	_cf_dts.clear()
	_cf_gs.clear()
	_cf_juiced.clear()
	_cf_mrecs.clear()
	_cf_vacs.clear()
	var sn_c := ships.size()
	var crew_step_ticks := 1 if (not OS.has_feature("web") and sn_c >= 1200 and stride >= 36) else (2 if (not OS.has_feature("web") and sn_c >= 1200 and stride >= 14) else (4 if (not OS.has_feature("web") and sn_c >= 600) else (8 if (not OS.has_feature("web") and sn_c >= 250) else (CrewSystem.CREW_STEP_TICKS_WEB if (OS.has_feature("web") or sn_c >= 120) else CrewSystem.CREW_STEP_TICKS))))
	var rep_period := 2.40 if sn_c >= 1200 else (1.60 if sn_c >= 600 else (0.80 if sn_c >= 240 else (0.60 if sn_c >= 120 else Ship.REPAIR_PERIOD)))
	var i_start := parity if parity >= 0 else 0
	var i_step := stride if parity >= 0 else 1
	for si in range(i_start, sn_c, i_step):
		var s := ships[si]
		var hull_ok := s.hull_tri != null or not s._hull_sec_tris.is_empty()
		if not s.alive:
			if not hull_ok:
				s.step_body_serial(dt)
			elif s.crew_sys._any_breach:
				var has_pr := false
				for pr in s.crew_sys.section_pressure:
					if pr > 0.005:
						has_pr = true
						break
				if has_pr:
					s.step_body_serial(dt)
			continue
		if s.is_player or not hull_ok or s.breach_timer >= 0.0:
			if crew_fleet_ready and s.crew_sys._c_in_native:
				pull_crew_ship(s)
			s.step_body_serial(dt)
			if crew_fleet_ready and s.crew_sys != null:
				s.crew_sys._c_dirty = true
			continue
		var cs := s.crew_sys
		if cs._tick_cd > 1:
			cs._stat_accum_dt += dt
			cs._accum_dt += dt
			cs._accum_g_dt += s.g_load * dt
			cs._tick_cd -= 1
			cs._did_step = false
			s._repair_timer -= dt
			if s._repair_timer <= 0.0:
				var dmg_t := s.last_damage_time
				if (dmg_t < 0.0 or dmg_t == cs._repairs_idle_dmg_t) and not cs._any_breach and not cs._any_low_pressure \
						and cs._capable_count == cs._last_cond_cap and dmg_t == cs._last_cond_dmg_t \
						and s._pdc_eff_ver == cs._last_cond_pdc_v and s.torpedoes_left == cs._last_cond_torps \
						and not s.reactor_scrammed and cs._unbuckled_count == 0 and cs._job_kind.is_empty():
					s._repair_timer += rep_period
				else:
					cs.update_repairs(0.0)
			continue
		# Physiology tick fires this frame! Check if eligible for zero-overhead C++ batch path.
		# When not brace_order and (_unbuckled_count == 0 or ctl_burn_g <= AUTO_BRACE_G), _update_auto_brace() is a no-op.
		var step_dt := cs._accum_dt + dt
		var auto_brace_noop := not cs.brace_order and (cs._unbuckled_count == 0 or s.ctl_burn_g <= CrewSystem.AUTO_BRACE_G)
		var pred_vac := 0
		if cs._any_breach or cs._any_low_pressure:
			if cs._seated and not cs._any_moving and auto_brace_noop:
				var att := s.structure.attached
				var vols: PackedFloat32Array = s.structure.layout.volume
				var has_pwr := s.power() > 0.0
				var any_low_p := false
				for sec_i in cs.section_pressure.size():
					if not (att & (1 << sec_i)):
						pred_vac |= 1 << sec_i
						continue
					var p_after := cs.section_pressure[sec_i]
					var b_cnt := cs.section_breaches[sec_i]
					var oa := cs.section_open_area[sec_i] if sec_i < cs.section_open_area.size() else 0.0
					if b_cnt > 0 or oa > 0.0:
						if oa > 0.0:
							any_low_p = true
						if p_after > 0.0:
							var vent := cs.get_section_vent_rate(sec_i, b_cnt, oa, vols)
							p_after = maxf(0.0, p_after - vent * step_dt)
					elif has_pwr and p_after < 1.0:
						p_after = minf(1.0, p_after + CrewSystem.REPRESS_RATE * step_dt)
					if p_after < 1.0:
						any_low_p = true
						if p_after < 0.4:
							pred_vac |= 1 << sec_i
				if not any_low_p:
					pred_vac = 0
		var eligible := crew_fleet_ready and not cs._c_native_disabled and cs._c_reject_cd <= 0 and cs._seated and not cs._any_moving \
			and auto_brace_noop and s.battle_idx >= 0 and s.battle_idx < _cf_ship_cap.size() \
			and s.crew.size() <= _cf_ship_cap[s.battle_idx] and s.crew.size() <= 256
		if cs._c_reject_cd > 0:
			cs._c_reject_cd -= 1
		if eligible:
			var eff_g := (cs._accum_g_dt + s.g_load * dt) / maxf(step_dt, 1e-6)
			if cs._c_dirty and not sync_crew_ship(s):
				s.step_body_serial(dt)
				cs._c_dirty = true
				continue
			_cf_sh_refs.append(s)
			_cf_sh_idxs.append(s.battle_idx)
			_cf_dts.append(step_dt)
			_cf_gs.append(eff_g)
			_cf_juiced.append(1 if s.juice else 0)
			_cf_mrecs.append((0.004 + (cs._cmd_factor - 1.0) * 0.14) * step_dt)
			_cf_vacs.append(pred_vac)
			continue
		if cs._c_in_native:
			pull_crew_ship(s)
		s.step_body_serial(dt)
		cs._c_dirty = true

	var k_n := _cf_sh_refs.size()
	if k_n == 0:
		return
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"crew_step_fleet",
		_cf_sh_idxs, _cf_dts, _cf_gs, _cf_juiced, _cf_mrecs, _cf_vacs)
	if not (res is PackedFloat32Array) or (res as PackedFloat32Array).size() != k_n * 10:
		for s in _cf_sh_refs:
			pull_crew_ship(s)
			s.step_body_serial(dt)
			s.crew_sys._c_dirty = true
		return
	var out: PackedFloat32Array = res
	for k in k_n:
		var s := _cf_sh_refs[k]
		var cs := s.crew_sys
		var o := k * 10
		if out[o] > 0.5:
			# Speculative C++ dry-run hit an event/threshold: pull prior state and run exact GDScript!
			# Cooldown avoids re-packing/re-pulling chronically injured/toxic ships every visit.
			pull_crew_ship(s)
			s.step_body_serial(dt)
			cs._c_dirty = true
			cs._c_reject_cd = 4
			continue
		# Commit C++ physiology tick
		if cs._any_breach or cs._any_low_pressure:
			cs._update_atmosphere(_cf_dts[k])
		var ofl_c := int(out[o + 9])
		cs._c_in_native = true
		cs._c_any_bleed = (ofl_c & 2) != 0
		cs._stat_accum_dt = 0.0
		cs._accum_dt = 0.0
		cs._accum_g_dt = 0.0
		cs._tick_cd = crew_step_ticks
		cs._did_step = true
		cs._peak_stress = out[o + 1]
		s.max_g_stress = out[o + 1]
		cs._max_tox_cached = out[o + 2]
		if (ofl_c & 1) != 0:
			cs._avg_morale_val = out[o + 3]
			cs._eng_factor = out[o + 4]
			cs._cmd_factor = out[o + 5]
			cs._captain_factor = out[o + 6]
			cs._pilot_factor = out[o + 7]
			cs._gunner_factor = out[o + 8]
			cs._wpn_st_factor = out[o + 8] if out[o + 8] > 0.0 else (out[o + 6] * 0.75 if out[o + 6] > 0.0 else out[o + 7] * 0.55)
		s._repair_timer -= dt
		if s._repair_timer <= 0.0:
			# Fast-skip undamaged or repair-idle steady ships before pulling crew!
			var dmg_t := s.last_damage_time
			if (dmg_t < 0.0 or dmg_t == cs._repairs_idle_dmg_t) and not cs._any_breach and not cs._any_low_pressure \
					and cs._capable_count == cs._last_cond_cap and dmg_t == cs._last_cond_dmg_t \
					and cs._unbuckled_count == 0 and cs._job_kind.is_empty() \
					and s._pdc_eff_ver == cs._last_cond_pdc_v and s.torpedoes_left == cs._last_cond_torps and not s.reactor_scrammed:
				s._repair_timer += rep_period
			else:
				cs.update_repairs(0.0)


# --- Wave-3 Pillar 1: Persistent Native C++17 ShipAI Tactical Engine ---
var _ai_s_bidx := PackedInt32Array()
var _ai_s_dt := PackedFloat32Array()
var _ai_s_fl := PackedInt32Array()
var _ai_s_f := PackedFloat32Array()
var _ai_c_v := PackedVector3Array()
var _ai_c_i := PackedInt32Array()
var _ai_th_si := PackedInt32Array()
var _ai_th_ti := PackedInt32Array()
var _ai_st_b := PackedInt32Array()
var _ai_st_fl := PackedInt32Array()
var _ai_st_c := PackedFloat32Array()
var _ai_st_p := PackedInt32Array()
var _ai_st_hsz := PackedVector3Array()
var _ai_o_b := PackedInt32Array()
var _ai_o_i := PackedInt32Array()
var _ai_o_v := PackedVector3Array()
var _ai_o_f := PackedFloat32Array()
var _ai_dirty_orders: Array[Ship] = []
var _ai_ord_seen := PackedInt32Array()
var _ai_ord_gen := 0
var _ai_rs_b := PackedInt32Array()
var _ai_rs_ri := PackedInt32Array()
var _ai_rs_sh := PackedInt32Array()
var _ai_rs_tb := PackedInt32Array()
var _ai_ref_seen := PackedInt32Array()
var _ai_ref_gen := 0


static func _ai_ord_type_id(t: String) -> int:
	match t:
		"formation": return 0
		"advance": return 1
		"standoff": return 2
		"kite": return 3
		"screen": return 4
		"cover": return 5
		"flank": return 6
		"pincer": return 7
		"ambush": return 8
		"slash": return 9
		"withdraw": return 10
		_: return 11


func _flush_rail_dirty_only(ships: Array[Ship]) -> void:
	if not rail_fleet_ready or _rg_dirty.is_empty() or not fleet_pose_valid:
		return
	var dn := _rg_dirty.size()
	_rg_d_ids.resize(dn); _rg_d_chg.resize(dn); _rg_d_eff.resize(dn)
	_rg_d_cmd.resize(dn); _rg_d_fl.resize(dn)
	for k in dn:
		var r := _rg_dirty[k]
		r._rg_queued = false
		var dm := r._rg_dirty_mask
		r._rg_dirty_mask = 0
		var s := r.ship
		var pwr_sec := s.structure == null or s.structure.attached == s._full_mask or s.has_reactor_power(r.mount_section)
		_rg_d_ids[k] = r._rg_id
		_rg_d_chg[k] = r.charge
		_rg_d_eff[k] = r.module.efficiency()
		_rg_d_cmd[k] = r.cmd_dir
		_rg_d_fl[k] = (1 if pwr_sec else 0) | (dm & 14)
	_rg_dirty.clear()
	ClassDB.class_call_static(&"FleetBroadphase", &"rail_step_fleet",
		0.0, 1, 1, _rg_sh_flags, _rg_sh_pwr, _rg_sh_gf,
		_rg_d_ids, _rg_d_chg, _rg_d_eff, _rg_d_cmd, _rg_d_fl)


func init_ai_fleet(battle: Node3D) -> void:
	ai_fleet_ready = false
	if not has_ai_fleet or not rail_fleet_ready or not pdc_fleet_ready:
		return
	var ships: Array[Ship] = battle.ships
	var sn := ships.size()
	if sn == 0:
		return
	var ev_net: NeuralNet = ShipAI._shared_evasion_net
	var tc_net: NeuralNet = ShipAI._shared_tactical_net
	if ev_net == null or tc_net == null or ev_net._flat_dims.is_empty() or tc_net._flat_dims.is_empty():
		return
	var sh_i := PackedInt32Array(); sh_i.resize(sn * 12)
	var sh_f := PackedFloat32Array(); sh_f.resize(sn * 50)
	var sh_v := PackedVector3Array(); sh_v.resize(sn * 8)
	var r_i := PackedInt32Array()
	var r_f := PackedFloat32Array()
	var r_v := PackedVector3Array()
	var r_tot := 0
	for si in sn:
		var s := ships[si]
		var ai: ShipAI = s.ai
		var io := si * 12
		var fo := si * 50
		var vo := si * 8
		var r_off := r_tot
		var rn := s.railguns.size()
		var keel_ri := -1
		for ri in rn:
			var r: Railgun = s.railguns[ri]
			if r == ai._keel and keel_ri < 0:
				keel_ri = ri
			var tt: Ship = ai._turret_tgts[ri] if ri < ai._turret_tgts.size() else null
			r_i.append(r._rg_id)
			r_i.append(1 if r.kind == "keel" else 0)
			r_i.append(1 if r.coast_only else 0)
			r_i.append(1 if r.superweapon else 0)
			r_i.append(tt.battle_idx if (tt != null and is_instance_valid(tt)) else -1)
			r_i.append(r.shots)
			r_f.append(r.max_range)
			r_f.append(r.muzzle_speed)
			r_f.append(r._rig._barrel if r._rig != null else 0.0)
			r_f.append(ai._turret_tgt_t[ri] if ri < ai._turret_tgt_t.size() else 0.0)
			r_f.append(ai._turret_lead_t[ri] if ri < ai._turret_lead_t.size() else 0.0)
			r_v.append(r.mount_pos)
			r_v.append(r.normal)
			r_v.append(r._rig._pivot if r._rig != null else r.mount_pos)
			r_tot += 1
		var sfl := 0
		if ai._is_strike: sfl |= 1
		if ai._is_capital: sfl |= 2
		if s.is_player: sfl |= 4
		if ai._has_railguns: sfl |= 8
		if ai._has_turrets: sfl |= 16
		if ai._has_coast_turrets: sfl |= 32
		if s.class_id == "magnetar": sfl |= 64
		var ifl := 0
		if ai._hemi_inited: ifl |= 1
		if ai._move_inited: ifl |= 2
		if ai._perf_scram: ifl |= 4
		if ai._move_slash: ifl |= 8
		if ai._emcon_active: ifl |= 16
		if ai._enemy_near: ifl |= 32
		if ai._low_g_repair: ifl |= 64
		sh_i[io + 0] = s.faction_id
		sh_i[io + 1] = ai._aim_seed
		sh_i[io + 2] = maxi(s.torpedoes_max, 1)
		sh_i[io + 3] = keel_ri
		sh_i[io + 4] = r_off
		sh_i[io + 5] = rn
		sh_i[io + 6] = sfl
		sh_i[io + 7] = ifl
		sh_i[io + 8] = ai._shooter.battle_idx if (ai._shooter != null and is_instance_valid(ai._shooter)) else -1
		sh_i[io + 9] = ai._track_tgt.battle_idx if (ai._track_tgt != null and is_instance_valid(ai._track_tgt)) else -1
		sh_i[io + 10] = ai._cached_keel_tgt.battle_idx if (ai._cached_keel_tgt != null and is_instance_valid(ai._cached_keel_tgt)) else -1
		sh_i[io + 11] = s.target.battle_idx if (s.target != null and is_instance_valid(s.target)) else -1

		sh_f[fo + 0] = ai._def_max_g
		sh_f[fo + 1] = s.max_accel
		sh_f[fo + 2] = s.ang_accel
		sh_f[fo + 3] = s.max_ang_vel
		sh_f[fo + 4] = s.rcs_accel
		sh_f[fo + 5] = s.length
		sh_f[fo + 6] = s.radius
		sh_f[fo + 7] = s.stealth_range
		sh_f[fo + 8] = maxf(s.hull_bounds.size.x, s.hull_bounds.size.y) * 0.55
		sh_f[fo + 9] = ai._size_scale
		sh_f[fo + 10] = ai._agility
		sh_f[fo + 11] = ai._inv_pdc_total
		sh_f[fo + 12] = ai._orbit_sign
		sh_f[fo + 13] = ai._rail_phase
		sh_f[fo + 14] = ai._corkscrew_phase
		sh_f[fo + 15] = ai._ev_timer
		sh_f[fo + 16] = ai._shooter_timer
		sh_f[fo + 17] = ai._tc_timer
		sh_f[fo + 18] = ai._hemi_timer
		sh_f[fo + 19] = ai._move_timer
		sh_f[fo + 20] = ai._roll_timer
		sh_f[fo + 21] = ai._keel_lead_timer
		sh_f[fo + 22] = ai._cached_max_accel
		sh_f[fo + 23] = ai._cached_flip_t
		sh_f[fo + 24] = ai._hemi_force_timer
		sh_f[fo + 25] = ai._hemi_dmg_t
		sh_f[fo + 26] = ai._perf_dmg_t
		sh_f[fo + 27] = ai._slash_leg
		sh_f[fo + 28] = ai._slash_timer
		sh_f[fo + 29] = ai._own_pdc_frac
		sh_f[fo + 30] = ai._pdc_best_xy.x
		sh_f[fo + 31] = ai._pdc_best_xy.y
		sh_f[fo + 32] = ai._dmg_armor_xy.x
		sh_f[fo + 33] = ai._dmg_armor_xy.y
		sh_f[fo + 34] = ai._turret_best_xy.x
		sh_f[fo + 35] = ai._turret_best_xy.y
		sh_f[fo + 36] = ai._move_speed
		sh_f[fo + 37] = ai._move_urgency
		sh_f[fo + 38] = ai._shooter_dist
		sh_f[fo + 39] = ai._shooter_muzzle
		sh_f[fo + 40] = ai._min_torp_eta
		sh_f[fo + 41] = ai._jink_amp
		sh_f[fo + 42] = ai._g_limit_scale
		sh_f[fo + 43] = ai._def_roll_pref
		sh_f[fo + 44] = ai._range_aggr
		sh_f[fo + 45] = ai._fire_commit
		sh_f[fo + 46] = ai._flank_intensity
		sh_f[fo + 47] = ai._emcon_disc
		sh_f[fo + 48] = ai._max_tox
		sh_f[fo + 49] = ai._track_jerk_ema

		sh_v[vo + 0] = ai._desired_up
		sh_v[vo + 1] = s.hull_bounds.size
		sh_v[vo + 2] = ai._move_pos
		sh_v[vo + 3] = ai._move_vel
		sh_v[vo + 4] = ai._torp_dir_world
		sh_v[vo + 5] = ai._jink_local
		sh_v[vo + 6] = ai._track_accel
		sh_v[vo + 7] = ai._cached_keel_lead

	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"ai_init_fleet",
		ev_net._flat_dims, ev_net._acts, ev_net._flat_w, ev_net._flat_b,
		tc_net._flat_dims, tc_net._acts, tc_net._flat_w, tc_net._flat_b,
		sh_i, sh_f, sh_v, r_i, r_f, r_v)
	if res is PackedInt32Array and (res as PackedInt32Array).size() == 1 and res[0] == sn:
		ai_fleet_ready = true
		_ai_ref_seen.resize(sn)
		_ai_ref_seen.fill(0)
		_ai_ref_gen = 0
		_ai_c_v.resize(16)
		_ai_c_i.resize(4)
		sync_ai_state(battle, true)


func _pack_ai_order(ai: ShipAI, bidx: int, preserve_move: bool) -> void:
	_ai_o_b.append(bidx)
	_ai_o_i.append(_ai_ord_type_id(ai._ord_type))
	_ai_o_i.append(ai._ord_target.battle_idx if (ai._ord_target != null and is_instance_valid(ai._ord_target)) else -1)
	_ai_o_i.append(ai._ord_anchor.battle_idx if (ai._ord_anchor != null and is_instance_valid(ai._ord_anchor)) else -1)
	_ai_o_i.append(ai._ord_protect.battle_idx if (ai._ord_protect != null and is_instance_valid(ai._ord_protect)) else -1)
	_ai_o_i.append(ai._ord_wingman.battle_idx if (ai._ord_wingman != null and is_instance_valid(ai._ord_wingman)) else -1)
	var ofl := 0
	if ai._ord_has_offset: ofl |= 1
	if ai._ord_has_side: ofl |= 2
	if ai._ord_has_threat_axis: ofl |= 4
	if ai._ord_emcon: ofl |= 8
	if ai._ord_wing_is_wingman: ofl |= 16
	if preserve_move: ofl |= 128
	_ai_o_i.append(ofl)
	_ai_o_v.append(ai._ord_offset)
	_ai_o_v.append(ai._ord_side)
	_ai_o_v.append(ai._ord_threat_axis)
	_ai_o_v.append(ai._ord_wing_offset)
	_ai_o_f.append(ai._ord_range)
	_ai_o_f.append(ai._ord_speed)
	_ai_o_f.append(ai._ord_aggression)


func mark_ai_order_dirty(s: Ship) -> void:
	if not ai_fleet_ready or s == null:
		return
	var bi := s.battle_idx
	if bi < 0:
		return
	if bi >= _ai_ord_seen.size():
		_ai_ord_seen.resize(bi + 1)
	if _ai_ord_seen[bi] != _ai_ord_gen:
		_ai_ord_seen[bi] = _ai_ord_gen
		_ai_dirty_orders.append(s)


func pack_dirty_ai_orders() -> void:
	_ai_o_b.clear(); _ai_o_i.clear(); _ai_o_v.clear(); _ai_o_f.clear()
	if _ai_dirty_orders.is_empty():
		return
	for s in _ai_dirty_orders:
		if s == null or s.battle_idx < 0:
			continue
		var ai: ShipAI = s.ai
		if ai != null and not is_same(ai.order, ai._cached_order):
			ai._unpack_order()
			_pack_ai_order(ai, s.battle_idx, false)
	_ai_dirty_orders.clear()
	_ai_ord_gen += 1
	if _ai_ord_gen <= 0:
		_ai_ord_seen.fill(0)
		_ai_ord_gen = 1


func sync_ai_state(battle: Node3D, initial := false) -> void:
	if not ai_fleet_ready:
		return
	var ships: Array[Ship] = battle.ships
	var sn := ships.size()
	var idx: ShipIndex = battle.index
	if _ai_st_b.size() != sn:
		_ai_st_b.resize(sn); _ai_st_fl.resize(sn); _ai_st_c.resize(sn); _ai_st_p.resize(sn); _ai_st_hsz.resize(sn)
		for si in sn:
			_ai_st_b[si] = si
	_ai_o_b.clear(); _ai_o_i.clear(); _ai_o_v.clear(); _ai_o_f.clear()
	for si in sn:
		var s := ships[si]
		var fl := (1 if s.alive else 0) | (2 if s.derelict else 0) | (4 if s.hidden else 0)
		_ai_st_fl[si] = fl
		_ai_st_c[si] = s._condition
		var intact_bus := s.structure == null or s.structure.attached == s._full_mask
		_ai_st_p[si] = 0 if intact_bus else s.cached_pdc_count()
		if initial or not intact_bus:
			_ai_st_hsz[si] = s.hull_bounds.size
		var ai: ShipAI = s.ai
		if ai != null:
			if initial:
				if not is_same(ai.order, ai._cached_order):
					ai._unpack_order()
				_pack_ai_order(ai, si, true)
			elif not is_same(ai.order, ai._cached_order):
				ai._unpack_order()
				_pack_ai_order(ai, si, false)
	ClassDB.class_call_static(&"FleetBroadphase", &"ai_sync_state",
		idx.seen_pos[0], idx.seen_bidx[0], idx.seen_pos[1], idx.seen_bidx[1],
		idx.live_pos[0], idx.live_pos[1],
		idx.rail_pos[0], idx.rail_bidx[0], idx.rail_muzzle[0],
		idx.rail_pos[1], idx.rail_bidx[1], idx.rail_muzzle[1],
		_ai_st_b, _ai_st_fl, _ai_st_c, _ai_st_p, _ai_st_hsz,
		_ai_o_b, _ai_o_i, _ai_o_v, _ai_o_f)


func run_ai_tactical_batch(battle: Node3D, step_list: Array[Ship], dt_slice: float, dt_single: float) -> bool:
	if not ai_fleet_ready or not fleet_pose_valid or not rail_fleet_ready or not pdc_fleet_ready:
		return false
	var ships: Array[Ship] = battle.ships
	var sn := ships.size()
	var n := step_list.size()
	if n == 0:
		return true
	_flush_rail_dirty_only(ships)

	# 1. Sparse sync of dirty orders + exact live status of referenced targets/anchors/wingmen/flagships
	_ai_o_b.clear(); _ai_o_i.clear(); _ai_o_v.clear(); _ai_o_f.clear()
	_ai_st_b.clear(); _ai_st_fl.clear(); _ai_st_c.clear(); _ai_st_p.clear()
	_ai_ref_gen += 1
	var rgen := _ai_ref_gen
	var cmds: Array = battle.commanders
	for ci in 2:
		if ci < cmds.size() and cmds[ci] != null:
			var fc: FleetCommander = cmds[ci]
			var pt: Ship = fc.priority_target
			if pt != null and pt.battle_idx >= 0 and _ai_ref_seen[pt.battle_idx] != rgen:
				_ai_ref_seen[pt.battle_idx] = rgen
				_ai_st_b.append(pt.battle_idx)
			var fs: Ship = fc.flagship
			if fs != null and fs.battle_idx >= 0 and _ai_ref_seen[fs.battle_idx] != rgen:
				_ai_ref_seen[fs.battle_idx] = rgen
				_ai_st_b.append(fs.battle_idx)
	for i in n:
		var s := step_list[i]
		var ai: ShipAI = s.ai
		if not is_same(ai.order, ai._cached_order):
			ai._unpack_order()
			_pack_ai_order(ai, s.battle_idx, false)
		var r0 := ai._ord_target
		if r0 != null and r0.battle_idx >= 0 and _ai_ref_seen[r0.battle_idx] != rgen:
			_ai_ref_seen[r0.battle_idx] = rgen; _ai_st_b.append(r0.battle_idx)
		var r1 := ai._ord_anchor
		if r1 != null and r1.battle_idx >= 0 and _ai_ref_seen[r1.battle_idx] != rgen:
			_ai_ref_seen[r1.battle_idx] = rgen; _ai_st_b.append(r1.battle_idx)
		var r2 := ai._ord_protect
		if r2 != null and r2.battle_idx >= 0 and _ai_ref_seen[r2.battle_idx] != rgen:
			_ai_ref_seen[r2.battle_idx] = rgen; _ai_st_b.append(r2.battle_idx)
		var r3 := ai._ord_wingman
		if r3 != null and r3.battle_idx >= 0 and _ai_ref_seen[r3.battle_idx] != rgen:
			_ai_ref_seen[r3.battle_idx] = rgen; _ai_st_b.append(r3.battle_idx)
		var r4 := s.target
		if r4 != null and r4.battle_idx >= 0 and _ai_ref_seen[r4.battle_idx] != rgen:
			_ai_ref_seen[r4.battle_idx] = rgen; _ai_st_b.append(r4.battle_idx)
	if not _ai_st_b.is_empty() or not _ai_o_b.is_empty():
		var rn_st := _ai_st_b.size()
		_ai_st_fl.resize(rn_st); _ai_st_c.resize(rn_st); _ai_st_p.resize(rn_st)
		for k in rn_st:
			var rs := ships[_ai_st_b[k]]
			_ai_st_fl[k] = (1 if rs.alive else 0) | (2 if rs.derelict else 0) | (4 if rs.hidden else 0)
			_ai_st_c[k] = rs._condition
			var intact_b := rs.structure == null or rs.structure.attached == rs._full_mask
			_ai_st_p[k] = 0 if intact_b else rs.cached_pdc_count()
		ClassDB.class_call_static(&"FleetBroadphase", &"ai_sync_state",
			_EMPTY_V3, _EMPTY_I32, _EMPTY_V3, _EMPTY_I32,
			_EMPTY_V3, _EMPTY_V3,
			_EMPTY_V3, _EMPTY_I32, _EMPTY_F32,
			_EMPTY_V3, _EMPTY_I32, _EMPTY_F32,
			_ai_st_b, _ai_st_fl, _ai_st_c, _ai_st_p, _EMPTY_V3,
			_ai_o_b, _ai_o_i, _ai_o_v, _ai_o_f)

	# 2. Pack per-stepping-ship dynamic inputs + commanders + live torpedo threat pairs
	_ai_s_bidx.resize(n); _ai_s_dt.resize(n); _ai_s_fl.resize(n); _ai_s_f.resize(n * 19)
	_ai_th_si.clear(); _ai_th_ti.clear()
	var is_srv: bool = battle.net_sync != null and Net.is_server()
	for i in n:
		var s := step_list[i]
		var ai: ShipAI = s.ai
		var bidx := s.battle_idx
		_ai_s_bidx[i] = bidx
		_ai_s_dt[i] = dt_single if (s.is_player or not ai._move_inited) else dt_slice
		ai._move_inited = true
		var fl := (1 if s.alive else 0) | (2 if s.derelict else 0) | (4 if s.hidden else 0)
		var ldt := s.last_damage_time
		var cs := s.crew_sys
		var undamaged := ldt <= -50.0 and not s.reactor_scrammed
		if s.reactor_scrammed: fl |= 8
		if not (undamaged and cs != null and cs._c_in_native):
			if ai._needs_low_g_repair(): fl |= 16
		if s.lod_near: fl |= 32
		if s.lod_near or s.is_player or is_srv: fl |= 64
		fl |= (s.pdc_mode & 7) << 8
		if s.class_id == "magnetar" and not (s.has_reactor_power(1) and s.has_reactor_power(2)):
			fl |= 2048
		var fo := i * 19
		_ai_s_f[fo + 0] = ldt
		_ai_s_f[fo + 1] = s.max_g_stress
		_ai_s_f[fo + 2] = s._condition
		_ai_s_f[fo + 3] = float(s.torpedoes_left)
		_ai_s_f[fo + 4] = float(s.incoming)
		_ai_s_f[fo + 5] = cs._max_tox_cached if cs != null else ai._max_crew_toxicity()
		if undamaged and s._kin_cache_tick >= 0:
			_ai_s_f[fo + 6] = s._kin_amax
			_ai_s_f[fo + 7] = s._kin_ang_a
			_ai_s_f[fo + 8] = s._sensor_qual_cached
			_ai_s_f[fo + 9] = 1.0
			_ai_s_f[fo + 10] = 1.0
			_ai_s_f[fo + 11] = (cs._wpn_st_factor if cs != null else s.weapons_station_factor()) if ai._has_railguns else 0.0
		else:
			var rcs_f := ai._rcs_fore.efficiency() if ai._rcs_fore != null else 1.0
			var rcs_a := ai._rcs_aft.efficiency() if ai._rcs_aft != null else 1.0
			_ai_s_f[fo + 6] = s.max_accel_now()
			var pil_f := cs._pilot_factor if cs != null else s.station_factor("pilot")
			var pf_v := 0.3 if pil_f <= 0.0 else clampf(0.65 + 0.35 * pil_f, 0.6, 1.08)
			_ai_s_f[fo + 7] = (s.ang_accel * ((rcs_f + rcs_a) * 0.5) * pf_v) if (s.alive and not s.derelict) else 0.0
			var gun_f := cs._gunner_factor if cs != null else s.station_factor("gunner")
			var seff_v := s._mod_sensors.efficiency() if s._mod_sensors != null else 1.0
			var ceff_v := s._mod_cic.efficiency() if s._mod_cic != null else 1.0
			_ai_s_f[fo + 8] = maxf(0.25, seff_v * (0.6 + 0.4 * ceff_v) * (0.92 + 0.08 * clampf(gun_f, 0.0, 1.2)))
			_ai_s_f[fo + 9] = rcs_f
			_ai_s_f[fo + 10] = rcs_a
			_ai_s_f[fo + 11] = (cs._wpn_st_factor if cs != null else s.weapons_station_factor()) if ai._has_railguns else 0.0
		var st_h := s.structure
		var att_h := st_h.attached if st_h != null else s._full_mask
		var chv_h := st_h.chunk_ver if st_h != null else 0
		var r_ok_h := 1 if (not s.reactor_scrammed and s._mod_reactor != null and s._mod_reactor.hp > 0.0 and not s._mod_reactor.offline and not s._mod_reactor.detached) else 0
		var h_ver := s._pdc_eff_ver ^ (s._wpn_eff_ver << 8) ^ (chv_h << 16) ^ (s._cmd_jnt_ver << 24) ^ (s._mod_detach_ver << 32) ^ (att_h << 40) ^ (r_ok_h << 56)
		var need_gd_hemi := ldt > -50.0 and (ldt != ai._hemi_dmg_t or h_ver != ai._hemi_ver)
		if need_gd_hemi:
			ai._hemi_dmg_t = ldt
			ai._hemi_ver = h_ver
			ai._update_hemispheres()
			fl |= 128
			_ai_s_f[fo + 12] = ai._own_pdc_frac
			_ai_s_f[fo + 13] = ai._pdc_best_xy.x
			_ai_s_f[fo + 14] = ai._pdc_best_xy.y
			_ai_s_f[fo + 15] = ai._dmg_armor_xy.x
			_ai_s_f[fo + 16] = ai._dmg_armor_xy.y
			_ai_s_f[fo + 17] = ai._turret_best_xy.x
			_ai_s_f[fo + 18] = ai._turret_best_xy.y
		_ai_s_fl[i] = fl
		if not s.threats.is_empty():
			for th in s.threats:
				var tp: Torpedo = th[1]
				if tp.alive:
					_ai_th_si.append(i)
					_ai_th_ti.append(int(th[2]))

	for ci in 2:
		var vo := ci * 8
		if ci < cmds.size() and cmds[ci] != null:
			var fc: FleetCommander = cmds[ci]
			var fr := fc.frame()
			_ai_c_v[vo + 0] = fc.axis
			_ai_c_v[vo + 1] = fr.x
			_ai_c_v[vo + 2] = fr.y
			_ai_c_v[vo + 3] = fr.z
			_ai_c_v[vo + 4] = fc.up()
			_ai_c_v[vo + 5] = fc.enemy_center
			_ai_c_v[vo + 6] = fc.enemy_velocity
			_ai_c_v[vo + 7] = fc.own_velocity
			_ai_c_i[ci] = fc.priority_target.battle_idx if (fc.priority_target != null and is_instance_valid(fc.priority_target)) else -1
			_ai_c_i[2 + ci] = fc.flagship.battle_idx if (fc.flagship != null and is_instance_valid(fc.flagship)) else -1
		else:
			_ai_c_v[vo + 0] = Vector3.FORWARD
			_ai_c_v[vo + 1] = Vector3.RIGHT; _ai_c_v[vo + 2] = Vector3.UP; _ai_c_v[vo + 3] = Vector3.BACK
			_ai_c_v[vo + 4] = Vector3.UP
			_ai_c_v[vo + 5] = Vector3.ZERO; _ai_c_v[vo + 6] = Vector3.ZERO; _ai_c_v[vo + 7] = Vector3.ZERO
			_ai_c_i[ci] = -1; _ai_c_i[2 + ci] = -1

	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"ai_step_tactical_batch",
		_ai_s_bidx, _ai_s_dt, _ai_s_fl, _ai_s_f,
		_ai_c_v, _ai_c_i,
		battle.tp_pos, battle.tp_vel, battle.tp_tgt_idx,
		_ai_th_si, _ai_th_ti)
	if not (res is PackedFloat32Array) or (res as PackedFloat32Array).size() < 4:
		return false

	var out: PackedFloat32Array = res
	var n_upd := int(out[0])
	var n_fires := int(out[1])
	var n_tcmds := int(out[2])
	var n_tfb := int(out[3])
	var rp := 4
	for _u in n_upd:
		var bi := int(out[rp]); var tb := int(out[rp + 1]); var j_on := out[rp + 2] > 0.5; var wm := int(out[rp + 3])
		rp += 4
		var s := ships[bi]
		s.target = ships[tb] if (tb >= 0 and tb < sn) else null
		s.juice = j_on
		if wm >= 0 and not s.is_player:
			s.set_pdc_mode(wm)
		s.ai._pe_dirty = false
		s.ai._plt_ctl_cached = true
		if bi < _k_flags.size():
			_k_flags[bi] |= 8

	_ai_rs_ri.clear(); _ai_rs_sh.clear(); _ai_rs_tb.clear()
	var idx: ShipIndex = battle.index
	for _f in n_fires:
		var bi := int(out[rp]); var rg_id := int(out[rp + 1])
		var ld := Vector3(out[rp + 2], out[rp + 3], out[rp + 4])
		var esig := out[rp + 5]
		var mp := Vector3(out[rp + 6], out[rp + 7], out[rp + 8])
		var ap := Vector3(out[rp + 9], out[rp + 10], out[rp + 11])
		rp += 12
		if rg_id < 0 or rg_id >= _rg_mounts.size():
			continue
		var r: Railgun = _rg_mounts[rg_id]
		if r.module.detached:
			continue
		var s := ships[bi]
		sync_ship_pose(s)
		if s.ai._line_clear(mp, ap, idx, s.faction_id, true):
			if r.fire(ld, esig):
				_ai_rs_ri.append(rg_id); _ai_rs_sh.append(r.shots); _ai_rs_tb.append(-2)

	for _c in n_tcmds:
		var _bi := int(out[rp]); var rg_id := int(out[rp + 1])
		var cmd := Vector3(out[rp + 2], out[rp + 3], out[rp + 4])
		rp += 5
		if rg_id < 0 or rg_id >= _rg_mounts.size():
			continue
		var r: Railgun = _rg_mounts[rg_id]
		if r.module.detached:
			continue
		r.cmd_dir = cmd
		r._rg_dirty_mask &= ~8

	for _fb in n_tfb:
		var bi := int(out[rp]); var rg_id := int(out[rp + 1])
		rp += 2
		if rg_id < 0 or rg_id >= _rg_mounts.size():
			continue
		var r: Railgun = _rg_mounts[rg_id]
		if r.module.detached:
			continue
		var s := ships[bi]
		sync_ship_pose(s)
		var tt := s.ai._turret_target(r, s.sim_pos, s.sim_inv_basis, idx, s.faction_id, true)
		_ai_rs_ri.append(rg_id); _ai_rs_sh.append(-1)
		_ai_rs_tb.append(tt.battle_idx if (tt != null and is_instance_valid(tt)) else -1)

	if not _ai_rs_ri.is_empty():
		ClassDB.class_call_static(&"FleetBroadphase", &"ai_sync_rail_shots",
			_ai_rs_ri, _ai_rs_sh, _ai_rs_tb)
	_pe_cache_n = sn
	return true
