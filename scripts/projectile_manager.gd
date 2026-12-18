class_name ProjectileManager
extends Node3D
## Data-oriented pool for PDC rounds and railgun slugs: packed arrays,
## swept-segment hit tests against ships/torpedoes, and GPU-flown MultiMesh
## tracers (shaders/tracer.gdshader): a round's tracer slot is written when it
## is fired and freed when it is removed, never per tick.
##
## A tick runs in two passes. The scan (_scan_all) is pure: from the tick-start
## snapshot it finds, for every round, whether it crosses the torpedo it was
## fired at and whether any enemy ship is near its path, spread over worker
## threads when there are many rounds. The serial pass then moves every round
## and resolves only the flagged ones, in the same order and with the same
## tests as a single pass would, so results don't depend on the threading.

const KIND_PDC := 0
const KIND_RAIL := 1
const PDC_LIFE := 5.0
const PDC_LIFE_TORP_SUPER := 3.8
const PDC_LIFE_SHIP := 2.6
const RAIL_LIFE := 8.0
const TORP_HIT_R := 5.0
const TORP_HIT_R2 := TORP_HIT_R * TORP_HIT_R
const MAX_PDC_VIS := 96000
const MAX_RAIL_VIS := 4096
# Broadphase for round-vs-ship tests: a uniform grid per fleet rebuilt every
# tick. Each ship is listed in every cell its hit reach (hull radius + its
# motion this tick + GRID_STEP) overlaps, so a round moving at most GRID_STEP
# per tick can only hit enemy ships listed in the cell of its end point.
# Longer sweeps sample overlapping cells along the segment.
const GRID_CELL := 360.0
const INV_CELL := 1.0 / GRID_CELL
# Wrap each axis separately for a direct array lookup with no capacity
# limit on occupied cells. Distant cells share a list and are rejected
# by the ordinary squared-distance test.
const GRID_BITS := 5
const GRID_MASK := (1 << GRID_BITS) - 1
const GRID_VOLUME := 1 << (3 * GRID_BITS)
const GRID_STEP := 95.0          # covers all PDC rounds up to 2850 m/s at 30 Hz and 5700 m/s at 60 Hz
const TORP_HASH_SIZE := 2048     # lock-free flat torpedo uid -> index hash (power of 2)
const SCAN_CHUNK := 512          # minimum rounds per scan task
const MAX_SCAN_TASKS := 28
const SCAN_WORKERS := 7          # let a worker take multiple chunks in dense battles
# Scan flags (_scan_range): any of them puts a round in the serial pass.
const F_TORP := 1                # crosses its torpedo's path (if it's still alive)
const F_LOST := 2                # fired at a torpedo that is gone
const F_NEAR := 4                # the segment intersects a candidate hull box
const F_GONE := 8                # out of life
const F_TRAIL := 16              # draws a slug line
const F_MULTI := 1 << 29         # segment intersects >= 2 enemy hull boxes (needs secondary scan on chamfer miss)
const F_TEAR := 1 << 30          # segment may intersect a free TearChunk sphere (synced via pdc_sync_tears)
const TORP_SHIFT := 5            # (flags & ~(F_MULTI | F_TEAR)) >> TORP_SHIFT: index of its torpedo in _torps + 1
const RAIL_SLUG_T := 0.01          # slug mass (t): the momentum it hands wreckage it hits
const PDC_ROUND_T := 0.0002


## One scan task: rounds [start, end) and their _scan_range() results.
## Zero-copy design: pos/vel/t0/expire are immutable after spawn, so workers
## only emit the tiny subset (~1-2%) of flagged rounds into todo/todo_flags/todo_ship!
class Scan:
	var start := 0
	var end := 0
	var todo := PackedInt32Array()       # flagged round indices, ascending
	var todo_flags := PackedInt32Array() # parallel scan flags for todo
	var todo_ship := PackedInt32Array()  # parallel hit ship index (or -1)

var battle: Node
var pos := PackedVector3Array()    # immutable launch origin (p(t) = pos + vel * (t - t0))
var vel := PackedVector3Array()
var v_step := PackedFloat32Array() # precomputed vel.length() * dt (zero sqrt in scan loop!)
var t0 := PackedFloat64Array()     # launch battle time (exact 64-bit)
var expire := PackedFloat64Array() # expiration battle time (t0 + lifetime)
var kind := PackedInt32Array()
var fac := PackedInt32Array()
var pen := PackedFloat32Array()
var dmg := PackedFloat32Array()
var src: Array = []
var aim := PackedInt32Array()      # uid of the torpedo a PDC round was fired at, or -1
var trail := PackedInt32Array()    # Effects rail-trail id, or -1
var slot := PackedInt32Array()     # tracer instance in its kind's pool, or -1 (pool full)

# Per-tick snapshot for step(): 100% flat Packed*Arrays so worker threads suffer
# ZERO Dictionary/Array/RefCounted atomic contention across CPU cores.
var _grid_head := PackedInt32Array()
var _grid_ship := PackedInt32Array()
var _grid_next := PackedInt32Array()
var _grid_count := 0
var _alive0 := PackedInt32Array()          # bodies fleet 1 rounds can hit (fleet 0 ships + wreckage), ascending
var _alive1 := PackedInt32Array()          # bodies fleet 0 rounds can hit (fleet 1 ships + wreckage), ascending
# Bodies rounds can hit: battle.ships, then the pieces torn off ships
# (Effects.fragments). The _ship_* arrays below are indexed the same way.
var _bodies: Array = []
var _n_ships := 0
var _use_pose_snap := false
var _snap_tick := 0
var _alive_cache_ver := -1
var _alive_cache_n := -1
var _alive0_ships := PackedInt32Array()
var _alive1_ships := PackedInt32Array()
var _ship_box_end := 0                     # _box_min/_box_max: ships' boxes end here, wreckage's follow
var _cached_frag_ver := -1                 # Effects.fragments_ver the wreckage boxes were copied at
var _chamfer_sync_tick := -1               # kin_tick when chamfer fallback synced all sim_pos
var _hit_wp := Vector3.ZERO                # world impact point of the last _hit_body() hit
var _ship_pos := PackedVector3Array()      # by body index
var _ship_prev := PackedVector3Array()
var _ship_rad := PackedFloat64Array()
var _ship_move := PackedFloat64Array()     # distance moved this tick
var _ship_ix := PackedVector3Array()       # rows of sim_inv_basis (x, y, z)
var _ship_iy := PackedVector3Array()
var _ship_iz := PackedVector3Array()
var _ship_bmin := PackedVector3Array()     # hull_bounds.position
var _ship_bmax := PackedVector3Array()     # hull_bounds.end
var _ship_box_off := PackedInt32Array()    # start index in _box_min/_box_max
var _ship_box_cnt := PackedInt32Array()    # number of hull boxes
var _ship_box_cap := PackedInt32Array()    # allocated slot capacity per ship for O(1) in-place updates
var _box_min := PackedVector3Array()
var _box_max := PackedVector3Array()
var _cached_box_ver := PackedInt32Array()    # skips copying static hull boxes unless a ship broke up
var _torps: Array[Torpedo] = []            # alive at the start of the step
var _th_uid := PackedInt32Array()          # lock-free torpedo uid hash table
var _th_idx := PackedInt32Array()
var _th_used := PackedInt32Array()
var _torp_pos := PackedVector3Array()
var _torp_prev := PackedVector3Array()
var _torp_live := PackedByteArray()        # cleared when a round kills it this step
var _tracers: Array[GpuPool] = []          # indexed by kind
var _scans: Array[Scan] = []
var _native_scan := false
var _native_grid := false
var _use_native_pool := false
var _native_n := 0
var _sh_fac_buf := PackedInt32Array()
var _tp_uid_buf := PackedInt32Array()
var _np_pid_buf := PackedInt32Array()
var _np_sid_buf := PackedInt32Array()
var _np_u_bidx := PackedInt32Array()
var _np_u_flags := PackedInt32Array()
var _np_u_aw: Array = []
var _np_u_cw: Array = []
var _np_u_bver := PackedInt32Array()
var _np_u_cver := PackedInt32Array()
var _np_u_dver := PackedInt32Array()
var _np_u_kver := PackedInt32Array()
var _np_dirty_buf := PackedInt32Array()
var _scan_dt := 0.0
var _scan_now := 0.0
var _last_dt := 1.0 / 60.0
var _todo_buf := PackedInt32Array()
var _todo_flags_buf := PackedInt32Array()
var _todo_ship_buf := PackedInt32Array()
var _todo_pre_buf := PackedInt32Array()
var _pre_round := PackedInt32Array()
var _pre_ship := PackedInt32Array()
var _pre_flags := PackedInt32Array()
var _pre_bver := PackedInt32Array()
var _pre_cver := PackedInt32Array()
var _pre_dver := PackedInt32Array()
var _pre_kver := PackedInt32Array()
var _pre_todo_idx := PackedInt32Array()
var _pre_eb_idx := PackedInt32Array()
var _eb_pc := PackedInt32Array()
var _eb_u := PackedInt32Array()
var _eb_seq := PackedInt32Array()
var _eb_pen := PackedFloat32Array()
var _eb_dmg := PackedFloat32Array()
var _eb_flags := PackedInt32Array()
var _eb_u_cnt := PackedInt32Array()
var _eb_aw_arr: Array = []
var _eb_cw_arr: Array = []
var _pre_gen := 0
var _cam_pos := Vector3.ZERO
var _have_cam := false
var _last_tr_cam_pos := Vector3.INF
# Tiny lock-free snapshot of active railgun slugs for parallel ShipAI reactive evasion.
var rail_pos := PackedVector3Array()
var rail_vel := PackedVector3Array()
var rail_fac := PackedInt32Array()
var rail_age := PackedFloat32Array()
var rail_uid := PackedInt32Array()
var stats := {"pdc_fired": 0, "rail_fired": 0, "rail_hits": 0, "pdc_torp_kills": 0, "wreck_hits": 0}


func setup(p_battle: Node) -> void:
	battle = p_battle
	_native_scan = _load_native_scan()
	_native_grid = _native_scan and ClassDB.class_has_method(&"FleetBroadphase", &"build_grid")
	_use_native_pool = _native_scan and _native_grid and not Net.is_multiplayer() and not Game.autotest \
		and ClassDB.class_has_method(&"FleetBroadphase", &"proj_cursor_step")
	if _use_native_pool:
		ClassDB.class_call_static(&"FleetBroadphase", &"proj_clear")
		_native_n = 0
	_grid_head.resize(GRID_VOLUME * 2)
	_grid_head.fill(-1)
	_th_uid.resize(TORP_HASH_SIZE); _th_uid.fill(-1)
	_th_idx.resize(TORP_HASH_SIZE); _th_idx.fill(-1)
	_tracers.resize(2)
	var large_battle := Net.is_multiplayer() or Game.squadrons > 3
	var pdc_vis := MAX_PDC_VIS if large_battle else 4096
	var rail_vis := MAX_RAIL_VIS if large_battle else 256
	# PDC tracers stay near the glow threshold: a burst reads as a crisp
	# incandescent dashed stream (as on the show) and dense crossfire blooms.
	_tracers[KIND_PDC] = GpuPool.new(self, _tracer_mesh(Color(1.0, 0.78, 0.42), 1.4, 0.22, 0.00075, 11.0, 0.0045), pdc_vis)
	if Game.squadrons >= 120:
		var pdc_mat := _tracers[KIND_PDC].mm.mesh.surface_get_material(0) as ShaderMaterial
		if pdc_mat != null:
			pdc_mat.set_shader_parameter(&"far_fade_start", 15000.0)
			pdc_mat.set_shader_parameter(&"far_fade_end", 19500.0)
	# Slugs: a cyan-white teardrop in a violet halo; Effects draws the line
	# from the muzzle.
	var slug_mat := ShaderMaterial.new()
	slug_mat.shader = preload("res://shaders/rail_slug.gdshader")
	var slug_mesh := QuadMesh.new()
	slug_mesh.size = Vector2.ONE
	slug_mesh.material = slug_mat
	_tracers[KIND_RAIL] = GpuPool.new(self, slug_mesh, rail_vis)


## A single camera-facing streak per live slot, including the end-on glow.
static func _tracer_mesh(color: Color, energy: float, min_w: float, w_per_m: float, min_l: float, l_per_m: float) -> Mesh:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/tracer.gdshader")
	material.set_shader_parameter(&"color", Color(color.r * energy, color.g * energy, color.b * energy, 1.0))
	material.set_shader_parameter(&"min_width", min_w)
	material.set_shader_parameter(&"width_per_m", w_per_m)
	material.set_shader_parameter(&"min_length", min_l)
	material.set_shader_parameter(&"length_per_m", l_per_m)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = material
	return quad


func spawn_pdc(p: Vector3, v: Vector3, shooter: Ship, torp: Torpedo) -> void:
	_add(p, v, PDC_LIFE, KIND_PDC, shooter, PDC.PEN, PDC.DMG, torp)
	stats.pdc_fired += 1
	if battle != null and battle.net_sync != null and Net.is_server():
		battle.net_sync.server_record_pdc_visual(p, v, shooter.velocity)


func live_count() -> int:
	return _native_n if _use_native_pool else pos.size()


## Batch-spawns `shot_n` PDC rounds from a flat native output buffer with ONE
## resize per Packed*Array instead of `shot_n * 13` dynamic appends.
func spawn_pdc_batch(ships: Array[Ship], tp_list: Array, out: PackedFloat32Array, off: int, shot_n: int) -> void:
	if shot_n <= 0:
		return
	var is_srv := battle != null and battle.net_sync != null and Net.is_server()
	if _use_native_pool and not is_srv:
		var sn := ships.size()
		if _sh_fac_buf.size() != sn:
			_sh_fac_buf.resize(sn)
			for si in sn:
				_sh_fac_buf[si] = ships[si].faction_id
		var tn := tp_list.size()
		if _tp_uid_buf.size() != tn:
			_tp_uid_buf.resize(tn)
		for ti in tn:
			_tp_uid_buf[ti] = (tp_list[ti] as Torpedo).uid
		var dt_n := _last_dt
		var t_launch_n: float = battle.time - dt_n
		var exp_tn := t_launch_n + (PDC_LIFE_TORP_SUPER if sn >= 600 else PDC_LIFE)
		var exp_ts := t_launch_n + PDC_LIFE_SHIP
		var cull_far_n := sn >= 600 and _have_cam
		var cp_trn := _last_tr_cam_pos if _last_tr_cam_pos != Vector3.INF else _cam_pos
		var res_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"proj_spawn_pdc_batch",
			out, off, shot_n, t_launch_n, dt_n, exp_tn, exp_ts, PDC.PEN, PDC.DMG,
			_sh_fac_buf, _tp_uid_buf, 1 if cull_far_n else 0, cp_trn)
		if res_v is PackedFloat32Array and (res_v as PackedFloat32Array).size() >= 3:
			var res: PackedFloat32Array = res_v
			stats.pdc_fired += int(res[0])
			_native_n = int(res[1])
			var oc := int(res[2])
			if oc > 0:
				var tr_n := _tracers[KIND_PDC]
				var cust_n := Color(t_launch_n, 1.0, 0.0, 0.0)
				var use_pose_v: bool = battle != null and battle._batch != null and battle._batch.fleet_pose_valid
				if _np_pid_buf.size() < oc:
					_np_pid_buf.resize(oc)
					_np_sid_buf.resize(oc)
				var ro := 3
				for oi in oc:
					var pk := int(res[ro])
					var si_o := int(res[ro + 1])
					var p_o := Vector3(res[ro + 2], res[ro + 3], res[ro + 4])
					var v_o := Vector3(res[ro + 5], res[ro + 6], res[ro + 7])
					var rv_o := Vector3(res[ro + 8], res[ro + 9], res[ro + 10]) if use_pose_v else (v_o - ships[si_o].velocity)
					ro += 11
					_np_pid_buf[oi] = pk
					_np_sid_buf[oi] = tr_n.open(Transform3D(Basis(v_o, rv_o, Vector3.ZERO), p_o), cust_n)
				var pid_a := _np_pid_buf if oc == _np_pid_buf.size() else _np_pid_buf.slice(0, oc)
				var sid_a := _np_sid_buf if oc == _np_sid_buf.size() else _np_sid_buf.slice(0, oc)
				ClassDB.class_call_static(&"FleetBroadphase", &"proj_set_slots", pid_a, sid_a)
			return
	var old_n := pos.size()
	var new_n := old_n + shot_n
	pos.resize(new_n); vel.resize(new_n); v_step.resize(new_n)
	t0.resize(new_n); expire.resize(new_n); kind.resize(new_n)
	fac.resize(new_n); pen.resize(new_n); dmg.resize(new_n)
	src.resize(new_n); aim.resize(new_n); trail.resize(new_n); slot.resize(new_n)
	var dt := _last_dt
	var t_launch: float = battle.time - dt
	var exp_t := t_launch + (PDC_LIFE_TORP_SUPER if ships.size() >= 600 else PDC_LIFE)
	var exp_t_ship := t_launch + PDC_LIFE_SHIP
	var tracer := _tracers[KIND_PDC]
	var cust := Color(t_launch, 1.0, 0.0, 0.0)
	var cull_far_tr := ships.size() >= 600 and _have_cam
	var cp_tr := _last_tr_cam_pos if _last_tr_cam_pos != Vector3.INF else _cam_pos
	var k := old_n
	var o := off
	var fired_cnt := 0
	for _i in shot_n:
		var shooter := ships[int(out[o])]
		var ti_enc := int(out[o + 1])
		var p := Vector3(out[o + 2], out[o + 3], out[o + 4])
		var v := Vector3(out[o + 5], out[o + 6], out[o + 7])
		o += 8
		var ti := (ti_enc & 0xFFFF) if ti_enc >= 0 else -1
		var mult := ((ti_enc >> 16) + 1) if ti_enc >= 0 else (-ti_enc if ti_enc <= -2 else 1)
		var v_len := v.length()
		var exp_i := exp_t_ship if (ti < 0 and mult > 1) else exp_t
		pos[k] = p
		vel[k] = v
		v_step[k] = v_len * dt
		t0[k] = t_launch
		expire[k] = exp_i
		kind[k] = KIND_PDC
		fac[k] = shooter.faction_id
		pen[k] = PDC.PEN
		dmg[k] = PDC.DMG * float(mult)
		src[k] = shooter
		aim[k] = (tp_list[ti] as Torpedo).uid if ti >= 0 else -1
		trail[k] = -1
		# Exact triangle-inequality cull: any round starting beyond (far_fade_end 19.5 km + 600 m
		# camera-backfill margin + v_len * full_life) can never enter the 19.5 km visible fade zone.
		var tr_reach := 20100.0 + v_len * (exp_i - t_launch)
		if cull_far_tr and p.distance_squared_to(cp_tr) > tr_reach * tr_reach:
			slot[k] = -1
		else:
			slot[k] = tracer.open(Transform3D(Basis(v, v - shooter.velocity, Vector3.ZERO), p), cust)
		if is_srv:
			battle.net_sync.server_record_pdc_visual(p, v, shooter.velocity)
		fired_cnt += mult
		k += 1
	stats.pdc_fired += fired_cnt


func spawn_rail(p: Vector3, v: Vector3, shooter: Ship, p_pen: float, p_dmg: float, superweapon := false) -> void:
	var tid: int = battle.effects.rail_trail(p, superweapon)
	_add(p, v, RAIL_LIFE, KIND_RAIL, shooter, p_pen, p_dmg, null, tid)
	rail_pos.append(p)
	rail_vel.append(v)
	rail_fac.append(shooter.faction_id)
	rail_age.append(0.0)
	rail_uid.append(tid)
	stats.rail_fired += 1
	if battle != null and battle.net_sync != null and Net.is_server():
		battle.net_sync.server_on_rail_fired(shooter, 0, p, v)


## Client-side visual-only GPU tracer (zero collision or damage simulation).
func spawn_visual_only(p: Vector3, v: Vector3, shooter_vel: Vector3, k: int, life: float) -> void:
	var t_launch: float = battle.time
	pos.append(p)
	vel.append(v)
	v_step.append(0.0)
	t0.append(t_launch)
	expire.append(t_launch + life)
	kind.append(k)
	fac.append(0)
	pen.append(0.0)
	dmg.append(0.0)
	src.append(null)
	aim.append(-1)
	trail.append(-1)
	slot.append(_tracers[k].open(Transform3D(Basis(v, v - shooter_vel, Vector3.ZERO), p), Color(t_launch, 1.0, 0.0, 0.0)))


## Client-side tracer lifetime expiry without running any hit detection.
func step_visual_only() -> void:
	var n := pos.size()
	if n == 0:
		return
	var now: float = battle.time
	var alive_n := n
	var i := 0
	while i < alive_n:
		if now >= expire[i]:
			alive_n -= 1
			_swap_slot(i, alive_n)
		else:
			i += 1
	if alive_n != n:
		_shrink_all(alive_n)


## Clears all active rounds and releases all GPU tracer slots (round resets).
func clear_all() -> void:
	if _use_native_pool:
		var pairs_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"proj_clear")
		if pairs_v is PackedInt32Array:
			var pairs: PackedInt32Array = pairs_v
			var pn := pairs.size()
			var pi := 0
			while pi + 1 < pn:
				_tracers[pairs[pi]].close(pairs[pi + 1])
				pi += 2
		_native_n = 0
	var n := pos.size()
	for i in n:
		if slot[i] >= 0:
			_tracers[kind[i]].close(slot[i])
	_shrink_all(0)
	rail_pos.resize(0); rail_vel.resize(0); rail_fac.resize(0); rail_age.resize(0); rail_uid.resize(0)


func _add(p: Vector3, v: Vector3, l: float, k: int, shooter: Ship, p_pen: float, p_dmg: float, torp: Torpedo, p_trail := -1) -> void:
	var t_launch: float = battle.time - _last_dt
	var sl := _tracers[k].open(Transform3D(Basis(v, v - shooter.velocity, Vector3.ZERO), p), Color(t_launch, 1.0, 0.0, 0.0))
	if _use_native_pool:
		var sb_i: int = shooter.battle_idx if shooter != null else -1
		var res_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"proj_add_one",
			p, v, v.length() * _last_dt, t_launch, t_launch + l, k, shooter.faction_id,
			p_pen, p_dmg, sb_i, torp.uid if torp != null else -1, p_trail, sl)
		if res_v is PackedInt32Array and not (res_v as PackedInt32Array).is_empty():
			_native_n = (res_v as PackedInt32Array)[0]
		return
	pos.append(p)
	vel.append(v)
	v_step.append(v.length() * _last_dt)
	t0.append(t_launch)
	expire.append(t_launch + l)
	kind.append(k)
	fac.append(shooter.faction_id)
	pen.append(p_pen)
	dmg.append(p_dmg)
	src.append(shooter)
	aim.append(torp.uid if torp != null else -1)
	trail.append(p_trail)
	slot.append(sl)


func _swap_slot(i: int, last: int) -> void:
	if slot[i] >= 0:
		_tracers[kind[i]].close(slot[i])
	if i != last:
		pos[i] = pos[last]
		vel[i] = vel[last]
		v_step[i] = v_step[last]
		t0[i] = t0[last]
		expire[i] = expire[last]
		kind[i] = kind[last]
		fac[i] = fac[last]
		pen[i] = pen[last]
		dmg[i] = dmg[last]
		src[i] = src[last]
		aim[i] = aim[last]
		trail[i] = trail[last]
		slot[i] = slot[last]


func _shrink_all(new_n: int) -> void:
	pos.resize(new_n)
	vel.resize(new_n)
	v_step.resize(new_n)
	t0.resize(new_n)
	expire.resize(new_n)
	kind.resize(new_n)
	fac.resize(new_n)
	pen.resize(new_n)
	dmg.resize(new_n)
	src.resize(new_n)
	aim.resize(new_n)
	trail.resize(new_n)
	slot.resize(new_n)


func sync_camera_tracers(cp: Vector3) -> void:
	_cam_pos = cp
	_have_cam = true
	if _last_tr_cam_pos == Vector3.INF:
		_last_tr_cam_pos = cp
		return
	if cp.distance_squared_to(_last_tr_cam_pos) <= 250000.0:
		return
	_last_tr_cam_pos = cp
	if _use_native_pool:
		if _native_n == 0 or _tracers.is_empty():
			return
		var res_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"proj_cam_tracers", cp, battle.time, _last_dt)
		if res_v is PackedFloat32Array and not (res_v as PackedFloat32Array).is_empty():
			var res: PackedFloat32Array = res_v
			var oc := int(res[0])
			if oc > 0:
				var tr_n: GpuPool = _tracers[KIND_PDC]
				var use_pose_v: bool = battle != null and battle._batch != null and battle._batch.fleet_pose_valid
				var ships_c: Array = battle.ships if battle != null else []
				var sn_c := ships_c.size()
				if _np_pid_buf.size() < oc:
					_np_pid_buf.resize(oc)
					_np_sid_buf.resize(oc)
				var ro := 1
				for oi in oc:
					var pk := int(res[ro])
					var si_o := int(res[ro + 1])
					var p_o := Vector3(res[ro + 2], res[ro + 3], res[ro + 4])
					var v_o := Vector3(res[ro + 5], res[ro + 6], res[ro + 7])
					var rv_o: Vector3
					if use_pose_v:
						rv_o = Vector3(res[ro + 8], res[ro + 9], res[ro + 10])
					else:
						var s_ref: Ship = ships_c[si_o] if (si_o >= 0 and si_o < sn_c and is_instance_valid(ships_c[si_o])) else null
						rv_o = v_o - (s_ref.velocity if s_ref != null else Vector3.ZERO)
					var t0_o := res[ro + 11]
					ro += 12
					_np_pid_buf[oi] = pk
					_np_sid_buf[oi] = tr_n.open(Transform3D(Basis(v_o, rv_o, Vector3.ZERO), p_o), Color(t0_o, 1.0, 0.0, 0.0))
				var pid_a := _np_pid_buf if oc == _np_pid_buf.size() else _np_pid_buf.slice(0, oc)
				var sid_a := _np_sid_buf if oc == _np_sid_buf.size() else _np_sid_buf.slice(0, oc)
				ClassDB.class_call_static(&"FleetBroadphase", &"proj_set_slots", pid_a, sid_a)
		return
	var n := pos.size()
	if n == 0 or _tracers.is_empty():
		return
	var now: float = battle.time
	var dt_pad := _last_dt
	var tracer: GpuPool = _tracers[KIND_PDC]
	for i in n:
		if slot[i] >= 0 or kind[i] != KIND_PDC:
			continue
		var rem := expire[i] - now
		if rem <= 0.0:
			continue
		var v := vel[i]
		var p_cur := pos[i] + v * (now - t0[i])
		var tr_reach := 20100.0 + v.length() * (rem + dt_pad)
		if p_cur.distance_squared_to(cp) <= tr_reach * tr_reach:
			var s_ref: Ship = src[i] if is_instance_valid(src[i]) else null
			var sv := s_ref.velocity if s_ref != null else Vector3.ZERO
			slot[i] = tracer.open(Transform3D(Basis(v, v - sv, Vector3.ZERO), pos[i]), Color(t0[i], 1.0, 0.0, 0.0))


func step(dt: float) -> void:
	_last_dt = dt
	if _use_native_pool:
		_step_native_pool(dt)
		return
	var n := pos.size()
	if n == 0:
		if not rail_pos.is_empty():
			rail_pos.resize(0); rail_vel.resize(0); rail_fac.resize(0); rail_age.resize(0); rail_uid.resize(0)
		return
	var now: float = battle.time
	var cam: Camera3D = battle.camera
	_have_cam = cam != null
	if _have_cam:
		_cam_pos = cam.global_position
	var t_pm := Prof.begin()
	_snapshot(battle.ships, battle.effects.fragments, battle.effects.fragments_ver)
	_snapshot_torps()
	t_pm = Prof.end(&"pm.snap", t_pm)
	_scan_all(dt, now, n)
	t_pm = Prof.end(&"pm.scan", t_pm)
	var todo := _todo_buf
	var todo_flags := _todo_flags_buf
	var todo_ship := _todo_ship_buf
	var grid_v2 := (GRID_STEP / dt) * (GRID_STEP / dt)   # rounds faster than this skip the grid
	# Resolve only the flagged rounds in ascending order (swapping removed slots
	# with `last`; if `last` is also flagged it is guaranteed to be todo[hi - 1]).
	var lo := 0
	var hi := todo.size()
	var alive_n := n
	# 4-thread C++17 BVH + path + far-wall pre-pass for eligible F_NEAR PDC rounds (intact & broken ships!).
	var t_pre := Prof.begin()
	var pre_data := PackedFloat32Array()
	var pre_st := PackedInt32Array()
	var eb_data := PackedFloat64Array()
	var has_pre := false
	var has_pre_v2 := false
	var has_eb := false
	var cur_pg := _pre_gen
	var batch: FleetBatch = battle._batch if battle != null else null
	if hi > 0 and _use_pose_snap and batch != null and batch._has_pdc_prepass and batch.fleet_pose_valid:
		_todo_pre_buf.resize(hi)
		_todo_pre_buf.fill(-1)
		if _pre_round.size() < hi:
			_pre_round.resize(hi); _pre_ship.resize(hi); _pre_flags.resize(hi)
			_pre_bver.resize(hi); _pre_cver.resize(hi); _pre_dver.resize(hi); _pre_kver.resize(hi)
			_pre_todo_idx.resize(hi)
		var bid := batch.get_instance_id()
		_pre_gen += 1
		cur_pg = _pre_gen
		var pc := 0
		for ti_p in hi:
			var sc_p := todo_flags[ti_p]
			if (sc_p & F_NEAR) == 0:
				continue
			var hj_p := todo_ship[ti_p]
			if hj_p < 0 or hj_p >= _n_ships:
				continue
			var ri_p := todo[ti_p]
			if kind[ri_p] != KIND_PDC or dmg[ri_p] > 12.0:
				continue
			var o_p: Ship = _bodies[hj_p]
			if o_p.is_player or o_p.structure == null or o_p.armor_mesh == null:
				continue
			var cs_p := o_p.crew_sys
			if cs_p == null:
				continue
			if o_p._pre_ready_tick != cur_pg:
				if o_p.battle_idx < 0 or o_p.battle_idx >= batch._pf_box_ver.size():
					continue
				if o_p._boxes_ver != batch._pf_box_ver[o_p.battle_idx]:
					batch.sync_ship_boxes(o_p)
				if o_p._surf_batch_id != bid or o_p._surf_sync_ver != (o_p._mod_detach_ver ^ (o_p._boxes_ver << 16)):
					if not batch.ensure_ship_surface(o_p):
						continue
				if o_p._chunk_sync_ver != o_p.structure.chunk_ver:
					if not batch.ensure_ship_chunks(o_p):
						continue
				var want_mv := 0 if o_p.structure.attached == o_p._full_mask else (o_p._boxes_ver + 1)
				if o_p._mesh_sync_ver != want_mv:
					if not batch.ensure_ship_mesh(o_p):
						continue
				var cver_check := cs_p._crew_ver
				var rkey_p: int = o_p.structure.attached ^ (o_p._mod_detach_ver << 16)
				if o_p._ray_sync_batch_id != bid or o_p._ray_sync_jnt_ver != rkey_p or o_p._jnt_ver != rkey_p \
						or o_p._ray_sync_crew_ver != cver_check or o_p._crew_ray_ver != cver_check \
						or o_p._mod_lo.size() != o_p.modules.size() or o_p._crew_pos_buf.size() != o_p.crew.size():
					if not batch.ensure_ship_ray(o_p):
						continue
				o_p._pre_ready_tick = cur_pg
			_todo_pre_buf[ti_p] = pc
			_pre_todo_idx[pc] = ti_p
			_pre_round[pc] = ri_p
			_pre_ship[pc] = o_p.battle_idx
			_pre_flags[pc] = (1 if o_p.structure.has_lost_chunks() else 0) | (2 if o_p.alive else 0)
			_pre_bver[pc] = o_p._boxes_ver
			_pre_cver[pc] = o_p.structure.chunk_ver
			_pre_dver[pc] = o_p._mod_detach_ver
			_pre_kver[pc] = cs_p._crew_ver
			pc += 1
		if pc > 0:
			var pr_arg := _pre_round if pc == _pre_round.size() else _pre_round.slice(0, pc)
			var ps_arg := _pre_ship if pc == _pre_ship.size() else _pre_ship.slice(0, pc)
			var pf_arg := _pre_flags if pc == _pre_flags.size() else _pre_flags.slice(0, pc)
			if batch._has_pdc_prepass_v2:
				var pres2: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_pdc_prepass_v2",
					dt, now, pr_arg, ps_arg, pf_arg, pos, vel, t0)
				if pres2 is PackedInt32Array and (pres2 as PackedInt32Array).size() == pc:
					pre_st = pres2
					has_pre = true
					has_pre_v2 = true
					if batch._has_pdc_eval_batch:
						if _pre_eb_idx.size() < pc:
							_pre_eb_idx.resize(pc)
						if _eb_pc.size() < pc:
							_eb_pc.resize(pc); _eb_u.resize(pc); _eb_seq.resize(pc); _eb_pen.resize(pc); _eb_dmg.resize(pc)
							_eb_flags.resize(pc); _eb_u_cnt.resize(pc)
						_eb_aw_arr.clear()
						_eb_cw_arr.clear()
						var nh := 0
						var nu := 0
						for pk in pc:
							if pre_st[pk] <= 0:
								_pre_eb_idx[pk] = -1
								continue
							var ti_e := _pre_todo_idx[pk]
							var ri_e := _pre_round[pk]
							var o_eb: Ship = _bodies[todo_ship[ti_e]]
							var u: int
							if o_eb._pm_batch_gen != cur_pg:
								o_eb._pm_batch_gen = cur_pg
								u = nu
								o_eb._pm_batch_u = u
								o_eb._pm_seq_cur = 0
								nu += 1
								_eb_flags[u] = _pre_flags[pk]
								_eb_u_cnt[u] = 0
								_eb_aw_arr.append(o_eb.armor_wear)
								_eb_cw_arr.append(o_eb.structure.chunk_wear)
							else:
								u = o_eb._pm_batch_u
							if (todo_flags[ti_e] & F_TORP) != 0:
								_eb_flags[u] = _eb_flags[u] | 4
							_pre_eb_idx[pk] = nh
							_eb_pc[nh] = pk
							_eb_u[nh] = u
							var sq := _eb_u_cnt[u]
							_eb_seq[nh] = sq
							_eb_u_cnt[u] = sq + 1
							_eb_pen[nh] = pen[ri_e]
							_eb_dmg[nh] = dmg[ri_e]
							nh += 1
						if nh > 0:
							var eb_pc_a := _eb_pc if nh == _eb_pc.size() else _eb_pc.slice(0, nh)
							var eb_u_a := _eb_u if nh == _eb_u.size() else _eb_u.slice(0, nh)
							var eb_pen_a := _eb_pen if nh == _eb_pen.size() else _eb_pen.slice(0, nh)
							var eb_dmg_a := _eb_dmg if nh == _eb_dmg.size() else _eb_dmg.slice(0, nh)
							var eb_fl_a := _eb_flags if nu == _eb_flags.size() else _eb_flags.slice(0, nu)
							var ebres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_eval_pre_entries_batch",
								eb_pc_a, eb_u_a, eb_pen_a, eb_dmg_a, eb_fl_a, _eb_aw_arr, _eb_cw_arr)
							if ebres is PackedFloat64Array and (ebres as PackedFloat64Array).size() >= nh:
								eb_data = ebres
								has_eb = true
			else:
				var pres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_pdc_prepass",
					dt, now, pr_arg, ps_arg, pf_arg, pos, vel, t0)
				if pres is PackedFloat32Array and (pres as PackedFloat32Array).size() >= pc:
					pre_data = pres
					has_pre = true
	Prof.end(&"pm.pre", t_pre)
	var fx_ref: Effects = battle.effects
	var tear_cnt: int = fx_ref._tear_free_count
	var tear_use_flag: bool = tear_cnt > 0 and _last_scan_native and fx_ref._tear_native_synced and fx_ref._tear_native_count == tear_cnt
	var tb_lo: Vector3 = fx_ref._tear_free_bounds.position - Vector3(2.5, 2.5, 2.5) if tear_cnt > 0 else Vector3.ZERO
	var tb_hi: Vector3 = fx_ref._tear_free_bounds.end + Vector3(2.5, 2.5, 2.5) if tear_cnt > 0 else Vector3.ZERO
	rail_pos.resize(0)
	rail_vel.resize(0)
	rail_fac.resize(0)
	rail_age.resize(0)
	rail_uid.resize(0)
	while lo < hi:
		var i := todo[lo]
		var sc := todo_flags[lo]
		# Ultra-fast path for pure F_NEAR misses already proven by 4-thread C++ BVH prepass.
		if sc == F_NEAR and has_pre and (tear_cnt == 0 or tear_use_flag):
			var pc_m := _todo_pre_buf[lo]
			if pc_m >= 0 and (pre_st[pc_m] == 0 if has_pre_v2 else pre_data[pc_m] == 0.0):
				var o_pm: Ship = _bodies[todo_ship[lo]]
				if o_pm._boxes_ver == _pre_bver[pc_m] and o_pm.structure.chunk_ver == _pre_cver[pc_m]:
					lo += 1
					continue
		# Ultra-fast path for expired rounds with no hit, torpedo intercept, or rail trail.
		# Preserve exact plate-collision parity when tracked/lost anti-torp rounds expire while plates exist.
		if sc == F_GONE or ((tear_cnt == 0 or (tear_use_flag and (sc & F_TEAR) == 0)) and (sc & (F_TORP | F_NEAR | F_TRAIL)) == 0 and (sc & F_GONE) != 0):
			var last_e := alive_n - 1
			_swap_slot(i, last_e)
			alive_n = last_e
			if last_e != i and todo[hi - 1] == last_e:
				todo_flags[lo] = todo_flags[hi - 1]
				todo_ship[lo] = todo_ship[hi - 1]
				if has_pre:
					_todo_pre_buf[lo] = _todo_pre_buf[hi - 1]
				hi -= 1
			else:
				lo += 1
			continue
		if sc == F_LOST:
			aim[i] = -1
			lo += 1
			continue
		if sc == F_TRAIL:
			var vt := vel[i]
			var aget := now - t0[i]
			var p1t := pos[i] + vt * aget
			var tear_miss := true
			if tear_cnt > 0 and not tear_use_flag:
				var p0t := p1t - vt * dt
				if maxf(p0t.x, p1t.x) >= tb_lo.x and minf(p0t.x, p1t.x) <= tb_hi.x \
						and maxf(p0t.y, p1t.y) >= tb_lo.y and minf(p0t.y, p1t.y) <= tb_hi.y \
						and maxf(p0t.z, p1t.z) >= tb_lo.z and minf(p0t.z, p1t.z) <= tb_hi.z:
					tear_miss = false
			if tear_miss:
				var tr_id := trail[i]
				fx_ref.update_rail_trail(tr_id, p1t, false)
				rail_pos.append(p1t)
				rail_vel.append(vt)
				rail_fac.append(fac[i])
				rail_age.append(aget)
				rail_uid.append(tr_id)
				lo += 1
				continue
		var v := vel[i]
		var age := now - t0[i]
		var p1 := pos[i] + v * age
		var p0 := p1 - v * dt
		var hit := false
		var hit_point := p1
		var k := kind[i]
		# PDC round vs the torpedo it was aimed at (relative-motion sweep).
		if k == KIND_PDC:
			var tu := aim[i]
			if tu >= 0:
				var ti := ((sc & ~(F_MULTI | F_TEAR)) >> TORP_SHIFT) - 1
				if ti >= 0 and _torp_live[ti] == 1:
					if sc & F_TORP:
						var tp := _torps[ti]
						var torp_ok := true
						if _scan_torp_r > TORP_HIT_R and dmg[i] <= PDC.DMG * 1.5:
							# Uncoalesced 1x shot (e.g. player PDC): enforce exact 5.0m radius.
							var rel1 := p1 - _torp_pos[ti]
							var rel0 := p0 - _torp_prev[ti]
							var drel := rel1 - rel0
							var drel2 := drel.length_squared()
							var d_sq := rel0.length_squared() if drel2 < 1e-9 else (rel0 + drel * clampf(-rel0.dot(drel) / drel2, 0.0, 1.0)).length_squared()
							torp_ok = d_sq < TORP_HIT_R2
						if torp_ok:
							_torp_live[ti] = 0
							tp.kill(false)
							stats.pdc_torp_kills += 1
							battle.on_torpedo_intercepted(tp, src[i])
							hit = true
				else:
					aim[i] = -1   # its torpedo is gone: stop checking
		if not hit and sc & F_NEAR:
			var hj := todo_ship[lo]
			var pre_handled := false
			if has_pre and hj >= 0:
				var pc_i := _todo_pre_buf[lo]
				if pc_i >= 0:
					var st_v := pre_st[pc_i] if has_pre_v2 else (0 if pre_data[pc_i] == 0.0 else (1 if pre_data[pc_i] > 0.0 else -1))
					if st_v == 0:
						var o_pm: Ship = _bodies[hj]
						if o_pm._boxes_ver == _pre_bver[pc_i] and o_pm.structure.chunk_ver == _pre_cver[pc_i]:
							pre_handled = true
					elif st_v > 0:
						var o_pr: Ship = _bodies[hj]
						var cs_pr := o_pr.crew_sys
						var kver_pr := cs_pr._crew_ver if cs_pr != null else -2
						if o_pr._boxes_ver == _pre_bver[pc_i] and o_pr.structure.chunk_ver == _pre_cver[pc_i] \
								and o_pr._mod_detach_ver == _pre_dver[pc_i] and kver_pr == _pre_kver[pc_i]:
							if o_pr._pose_tick != batch._kin_tick or o_pr._prev_stale:
								batch.sync_ship_pose(o_pr)
							var shooter_pr: Ship = src[i] if is_instance_valid(src[i]) else null
							var b_off := -1
							var b_pass_miss := false
							if has_eb and o_pr._pm_wear_dirty_gen != cur_pg:
								var hk_pr := _pre_eb_idx[pc_i]
								if hk_pr >= 0:
									if _eb_seq[hk_pr] == o_pr._pm_seq_cur:
										o_pr._pm_seq_cur += 1
										var b_val := int(eb_data[hk_pr])
										if b_val == -2:
											b_pass_miss = true
										else:
											b_off = b_val
									else:
										o_pr._pm_wear_dirty_gen = cur_pg
							if b_pass_miss:
								pre_handled = true
							elif b_off >= 0 and int(eb_data[b_off]) <= 1 and int(eb_data[b_off + 6]) == 0 and int(eb_data[b_off + 23]) == 0 and (int(eb_data[b_off + 10]) & 16) == 0:
								# Inline ultra-fast path for clean non-penetrating armor bounces (0 FFI, 0 alloc, bit-exact wear).
								var was_alive_b := o_pr.alive
								if was_alive_b:
									o_pr.last_damage_time = now
									o_pr.last_attacker = shooter_pr
									o_pr.revealed_until = maxf(o_pr.revealed_until, now + Ship.REVEAL_TIME)
								else:
									stats.wreck_hits += 1
								o_pr.armor_wear[int(eb_data[b_off + 1])] = eb_data[b_off + 2]
								var b_ci_w := int(eb_data[b_off + 3])
								if b_ci_w >= 0:
									o_pr.structure.chunk_wear[b_ci_w] = eb_data[b_off + 4]
								if eb_data[b_off + 5] > o_pr._max_wear_mm:
									o_pr._max_wear_mm = eb_data[b_off + 5]
								var b_p := Vector3(eb_data[b_off + 14], eb_data[b_off + 15], eb_data[b_off + 16])
								var sb_b := o_pr.sim_basis
								var wp_b := o_pr.sim_pos + sb_b * b_p
								_hit_wp = wp_b
								pre_handled = true
								hit = true
								hit_point = wp_b
								var cam_d2_b := wp_b.distance_squared_to(_cam_pos) if _have_cam else 0.0
								if not was_alive_b:
									if not _have_cam or cam_d2_b < 484000000.0:
										fx_ref.spark(wp_b)
								else:
									var spark_lim_b := 16000000.0 if _n_ships >= 600 else (64000000.0 if _n_ships >= 120 else 484000000.0)
									if not _have_cam or cam_d2_b < spark_lim_b:
										fx_ref.spark(wp_b)
									if _have_cam and cam_d2_b < 6250000.0:
										var close_cam_b := cam_d2_b < 810000.0
										var scar_cd_b := 0.025 if close_cam_b else 0.06
										if _n_ships < 120 or now - o_pr._last_pdc_scar_t >= scar_cd_b:
											o_pr._last_pdc_scar_t = now
											var b_dir := Vector3(eb_data[b_off + 17], eb_data[b_off + 18], eb_data[b_off + 19])
											var b_fn := Vector3(eb_data[b_off + 20], eb_data[b_off + 21], eb_data[b_off + 22])
											var b_n := -b_fn if b_fn.dot(b_dir) > 0.0 else b_fn
											var b_bi := int(eb_data[b_off + 11])
											var b_box := o_pr.hull_boxes[b_bi] if (b_bi >= 0 and b_bi < o_pr.hull_boxes.size()) else o_pr.hull_bounds
											fx_ref.small_impact(o_pr, {"point": b_p, "dir": b_dir, "normal": b_n, "face_normal": b_fn,
												"box": b_box, "box_i": b_bi, "penetrated": false, "bounced": true,
												"through": false, "leak": false, "exit_leak": false}, close_cam_b)
									var ric_lim_b := 9000000.0 if _n_ships >= 600 else (25000000.0 if _n_ships >= 120 else 64000000.0)
									if not _have_cam or cam_d2_b <= ric_lim_b:
										var b_dir_r := Vector3(eb_data[b_off + 17], eb_data[b_off + 18], eb_data[b_off + 19])
										var b_fn_r := Vector3(eb_data[b_off + 20], eb_data[b_off + 21], eb_data[b_off + 22])
										var b_n_r := -b_fn_r if b_fn_r.dot(b_dir_r) > 0.0 else b_fn_r
										var wn_b := sb_b * b_n_r
										fx_ref.ricochet(wp_b, (sb_b * b_dir_r).bounce(wn_b), wn_b, o_pr.velocity, false)
							else:
								var prc := o_pr.pdc_hit_prepassed_v2(pc_i, p1, pen[i], dmg[i], shooter_pr, self, _have_cam, _cam_pos, _n_ships, eb_data, b_off) if has_pre_v2 \
									else o_pr.pdc_hit_prepassed(pre_data, int(pre_data[pc_i]), p1, pen[i], dmg[i], shooter_pr, self, _have_cam, _cam_pos, _n_ships)
								if prc < 0:
									o_pr._pm_wear_dirty_gen = cur_pg
								if prc >= 0:
									pre_handled = true
									if prc > 0:
										hit = true
										hit_point = _hit_wp
			if not pre_handled and hj >= 0:
				if _hit_body(hj, i, k, p0, p1):
					if hj < _n_ships:
						(_bodies[hj] as Ship)._pm_wear_dirty_gen = cur_pg
					hit = true
					hit_point = _hit_wp
			elif not hit and (sc & F_MULTI) != 0:
				# The worker tests boxes. When >= 2 enemy boxes intersect the
				# segment, a miss on the first chamfer can still reach the next hull.
				var enemy := 1 - fac[i]
				var step_len := v.length() * dt
				var use_all := v.length_squared() > grid_v2
				if use_all:
					var drift_pad := maxf(200.0, battle.index.max_speed * 0.25 + 200.0) if _use_pose_snap else 200.0
					var al := _alive0 if enemy == 0 else _alive1
					for ai_k in al.size():
						var j := al[ai_k]
						if j == hj:
							continue
						var sp: Vector3
						var pp: Vector3
						var mv: float
						if _use_pose_snap:
							if j < _n_ships:
								var os: Ship = _bodies[j]
								var cr := _ship_rad[j] + step_len + drift_pad
								if p1.distance_squared_to(os.sim_pos) > cr * cr:
									continue
								battle._batch.sync_ship_pose(os)
								sp = os.sim_pos; pp = os.prev_position; mv = sp.distance_to(pp)
							else:
								var fk := j - _n_ships
								sp = _ship_pos[fk]; pp = _ship_prev[fk]; mv = _ship_move[fk]
						else:
							sp = _ship_pos[j]; pp = _ship_prev[j]; mv = _ship_move[j]
						var rad := _ship_rad[j]
						var reach := rad + step_len + mv
						if p1.distance_squared_to(sp) > reach * reach:
							continue
						var a := p0 + (sp - pp)
						if Ballistics.point_segment_distance(sp, a, p1) > rad:
							continue
						if not _hit_body(j, i, k, p0, p1):
							continue
						hit = true
						hit_point = _hit_wp
						break
				else:
					var drift_pad2 := maxf(200.0, battle.index.max_speed * 0.25 + 200.0) if _use_pose_snap else 200.0
					var cx := floori(p1.x * INV_CELL)
					var cy := floori(p1.y * INV_CELL)
					var cz := floori(p1.z * INV_CELL)
					var cell := enemy * GRID_VOLUME | ((cx & GRID_MASK) << (2 * GRID_BITS)) | ((cy & GRID_MASK) << GRID_BITS) | (cz & GRID_MASK)
					var e := _grid_head[cell]
					while e >= 0:
						var j := _grid_ship[e]
						e = _grid_next[e]
						if j == hj:
							continue
						var sp: Vector3
						var pp: Vector3
						var mv: float
						if _use_pose_snap:
							if j < _n_ships:
								var os: Ship = _bodies[j]
								var cr := _ship_rad[j] + step_len + drift_pad2
								if p1.distance_squared_to(os.sim_pos) > cr * cr:
									continue
								battle._batch.sync_ship_pose(os)
								sp = os.sim_pos; pp = os.prev_position; mv = sp.distance_to(pp)
							else:
								var fk := j - _n_ships
								sp = _ship_pos[fk]; pp = _ship_prev[fk]; mv = _ship_move[fk]
						else:
							sp = _ship_pos[j]; pp = _ship_prev[j]; mv = _ship_move[j]
						var rad := _ship_rad[j]
						var reach := rad + step_len + mv
						if p1.distance_squared_to(sp) > reach * reach:
							continue
						var a := p0 + (sp - pp)
						if Ballistics.point_segment_distance(sp, a, p1) > rad:
							continue
						if not _hit_body(j, i, k, p0, p1):
							continue
						hit = true
						hit_point = _hit_wp
						break
		if not hit and tear_cnt > 0 and (not tear_use_flag or (sc & F_TEAR) != 0):
			if tear_use_flag or (maxf(p0.x, p1.x) >= tb_lo.x and minf(p0.x, p1.x) <= tb_hi.x \
					and maxf(p0.y, p1.y) >= tb_lo.y and minf(p0.y, p1.y) <= tb_hi.y \
					and maxf(p0.z, p1.z) >= tb_lo.z and minf(p0.z, p1.z) <= tb_hi.z):
				var tc_wp: Vector3 = fx_ref.hit_tear_chunk(p0, p1, k, v, dt, src[i] if is_instance_valid(src[i]) else null, false, true)
				if tc_wp != Vector3.INF:
					stats.wreck_hits += 1
					hit = true
					hit_point = tc_wp
		var expired := (sc & F_GONE) != 0
		if trail[i] >= 0:
			battle.effects.update_rail_trail(trail[i], hit_point, hit or expired)
			if not hit and not expired:
				rail_pos.append(p1)
				rail_vel.append(v)
				rail_fac.append(fac[i])
				rail_age.append(age)
				rail_uid.append(trail[i])
		if not (hit or expired):
			lo += 1
			continue
		var last := alive_n - 1
		_swap_slot(i, last)
		alive_n = last
		if last != i and todo[hi - 1] == last:
			todo_flags[lo] = todo_flags[hi - 1]
			todo_ship[lo] = todo_ship[hi - 1]
			if has_pre:
				_todo_pre_buf[lo] = _todo_pre_buf[hi - 1]
			hi -= 1   # the moved round is flagged too: it comes up next, in slot i
		else:
			lo += 1
	if alive_n != n:
		_shrink_all(alive_n)
	Prof.end(&"pm.serial", t_pm)


## Resident C++17 pool step: scans + prepasses + fast-skips in C++, pausing ONLY
## on actionable events while preserving bit-exact swap/wear/RNG/FX ordering.
func _step_native_pool(dt: float) -> void:
	var n := _native_n
	if n == 0:
		if not rail_pos.is_empty():
			rail_pos.resize(0); rail_vel.resize(0); rail_fac.resize(0); rail_age.resize(0); rail_uid.resize(0)
		return
	var now: float = battle.time
	var cam: Camera3D = battle.camera
	_have_cam = cam != null
	if _have_cam:
		_cam_pos = cam.global_position
	var t_pm := Prof.begin()
	_snapshot(battle.ships, battle.effects.fragments, battle.effects.fragments_ver, false, true)
	_snapshot_torps()
	t_pm = Prof.end(&"pm.snap", t_pm)
	var super_coal: bool = _n_ships >= 600 and not Net.is_multiplayer() and not Game.autotest
	_scan_torp_r = TORP_HIT_R * 1.55 if super_coal else TORP_HIT_R
	_scan_torp_r2 = _scan_torp_r * _scan_torp_r
	_last_scan_native = true
	var scan_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"proj_scan_begin",
		dt, now, GRID_BITS, INV_CELL, GRID_STEP, _scan_torp_r,
		_ship_pos, _ship_prev, _ship_rad, _ship_move, _ship_ix, _ship_iy, _ship_iz,
		_ship_bmin, _ship_bmax, _ship_box_off, _ship_box_cnt, _box_min, _box_max,
		_alive0, _alive1, _torp_pos, _torp_prev, _th_uid, _th_idx, _n_ships)
	t_pm = Prof.end(&"pm.scan", t_pm)
	if not (scan_v is PackedInt32Array) or (scan_v as PackedInt32Array).is_empty():
		Prof.end(&"pm.serial", t_pm)
		return
	var scan_res: PackedInt32Array = scan_v
	var hi := scan_res[0]
	rail_pos.resize(0)
	rail_vel.resize(0)
	rail_fac.resize(0)
	rail_age.resize(0)
	rail_uid.resize(0)
	if hi == 0:
		Prof.end(&"pm.serial", t_pm)
		return
	var t_pre := Prof.begin()
	var fx_ref: Effects = battle.effects
	var tear_cnt: int = fx_ref._tear_free_count
	var tear_use_flag: bool = tear_cnt > 0 and fx_ref._tear_native_synced and fx_ref._tear_native_count == tear_cnt
	var tb_lo: Vector3 = fx_ref._tear_free_bounds.position - Vector3(2.5, 2.5, 2.5) if tear_cnt > 0 else Vector3.ZERO
	var tb_hi: Vector3 = fx_ref._tear_free_bounds.end + Vector3(2.5, 2.5, 2.5) if tear_cnt > 0 else Vector3.ZERO
	var batch: FleetBatch = battle._batch if battle != null else null
	var n_uniq := scan_res.size() - 1
	var nu := 0
	_pre_gen += 1
	var cur_pg := _pre_gen
	_np_u_aw.clear()
	_np_u_cw.clear()
	if n_uniq > 0 and _use_pose_snap and batch != null and batch._has_pdc_prepass and batch._has_pdc_prepass_v2 and batch.fleet_pose_valid:
		if _np_u_bidx.size() < n_uniq:
			_np_u_bidx.resize(n_uniq); _np_u_flags.resize(n_uniq)
			_np_u_bver.resize(n_uniq); _np_u_cver.resize(n_uniq); _np_u_dver.resize(n_uniq); _np_u_kver.resize(n_uniq)
		var bid := batch.get_instance_id()
		for uk in range(1, scan_res.size()):
			var hj_u := scan_res[uk]
			var o_p: Ship = _bodies[hj_u]
			if o_p.is_player or o_p.structure == null or o_p.armor_mesh == null:
				continue
			var cs_p := o_p.crew_sys
			if cs_p == null:
				continue
			if o_p.battle_idx < 0 or o_p.battle_idx >= batch._pf_box_ver.size():
				continue
			if o_p._boxes_ver != batch._pf_box_ver[o_p.battle_idx]:
				batch.sync_ship_boxes(o_p)
			if o_p._surf_batch_id != bid or o_p._surf_sync_ver != (o_p._mod_detach_ver ^ (o_p._boxes_ver << 16)):
				if not batch.ensure_ship_surface(o_p):
					continue
			if o_p._chunk_sync_ver != o_p.structure.chunk_ver:
				if not batch.ensure_ship_chunks(o_p):
					continue
			var want_mv := 0 if o_p.structure.attached == o_p._full_mask else (o_p._boxes_ver + 1)
			if o_p._mesh_sync_ver != want_mv:
				if not batch.ensure_ship_mesh(o_p):
					continue
			var cver_check := cs_p._crew_ver
			var rkey_p: int = o_p.structure.attached ^ (o_p._mod_detach_ver << 16)
			if o_p._ray_sync_batch_id != bid or o_p._ray_sync_jnt_ver != rkey_p or o_p._jnt_ver != rkey_p \
					or o_p._ray_sync_crew_ver != cver_check or o_p._crew_ray_ver != cver_check \
					or o_p._mod_lo.size() != o_p.modules.size() or o_p._crew_pos_buf.size() != o_p.crew.size():
				if not batch.ensure_ship_ray(o_p):
					continue
			if batch._has_dmg_res:
				if o_p._dmg_dyn_dirty or o_p._dmg_pres_dirty or o_p._dmg_init_bid != bid \
						or o_p._dmg_init_ver != (o_p._mod_detach_ver ^ (o_p._boxes_ver << 12) ^ (o_p.structure.chunk_ver << 24)):
					batch.sync_ship_dmg(o_p)
			o_p._pm_batch_gen = cur_pg
			o_p._pm_batch_u = nu
			_np_u_bidx[nu] = hj_u
			_np_u_flags[nu] = (1 if o_p.structure.has_lost_chunks() else 0) | (2 if o_p.alive else 0)
			_np_u_bver[nu] = o_p._boxes_ver
			_np_u_cver[nu] = o_p.structure.chunk_ver
			_np_u_dver[nu] = o_p._mod_detach_ver
			_np_u_kver[nu] = cver_check
			_np_u_aw.append(o_p.armor_wear)
			_np_u_cw.append(o_p.structure.chunk_wear)
			nu += 1
	var ub_arg := _np_u_bidx if nu == _np_u_bidx.size() else _np_u_bidx.slice(0, nu)
	var uf_arg := _np_u_flags if nu == _np_u_flags.size() else _np_u_flags.slice(0, nu)
	ClassDB.class_call_static(&"FleetBroadphase", &"proj_prepass_eval",
		ub_arg, uf_arg, _np_u_aw, _np_u_cw,
		tear_cnt, 1 if tear_use_flag else 0, tb_lo, tb_hi, _cam_pos, 1 if _have_cam else 0)
	Prof.end(&"pm.pre", t_pre)
	var prev_action := -1
	var clear_aim_i := -1
	var tr_pdc := _tracers[KIND_PDC]
	var tr_rail := _tracers[KIND_RAIL]
	var grid_v2 := (GRID_STEP / dt) * (GRID_STEP / dt)
	var use_pose := _use_pose_snap
	_np_dirty_buf.resize(0)
	while true:
		var res_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"proj_cursor_step",
			prev_action, _np_dirty_buf, clear_aim_i)
		prev_action = 2
		_np_dirty_buf.resize(0)
		clear_aim_i = -1
		if not (res_v is PackedFloat64Array) or (res_v as PackedFloat64Array).size() < 13:
			break
		var res: PackedFloat64Array = res_v
		var n_ev := int(res[0])
		var tail_pend := int(res[1]) != 0
		var is_done := int(res[2]) != 0
		var n_cp := int(res[3])
		var n_cr := int(res[4])
		var n_tr := int(res[5])
		var n_bn := int(res[6])
		var alive_n := int(res[7])
		var n_sparks := int(res[8])
		var n_rics := int(res[9])
		var n_dflush := int(res[10])
		var n_br_esc := int(res[11])
		var n_spall_esc := int(res[12])
		var rp := 13
		for _c in n_cp:
			tr_pdc.close(int(res[rp]))
			rp += 1
		for _c in n_cr:
			tr_rail.close(int(res[rp]))
			rp += 1
		for _t in n_tr:
			var tid := int(res[rp])
			var p1t := Vector3(res[rp + 1], res[rp + 2], res[rp + 3])
			var vt := Vector3(res[rp + 4], res[rp + 5], res[rp + 6])
			var ft := int(res[rp + 7])
			var aget := res[rp + 8]
			rp += 9
			fx_ref.update_rail_trail(tid, p1t, false)
			rail_pos.append(p1t); rail_vel.append(vt); rail_fac.append(ft); rail_age.append(aget); rail_uid.append(tid)
		for _b in n_bn:
			var b_si := int(res[rp])
			var b_face := int(res[rp + 1])
			var b_nw := res[rp + 2]
			var b_ciw := int(res[rp + 3])
			var b_ncw := res[rp + 4]
			var b_mw := res[rp + 5]
			var b_src := int(res[rp + 6])
			var b_alive := int(res[rp + 7]) != 0
			rp += 8
			var o_b: Ship = _bodies[b_si]
			if b_alive:
				o_b.last_damage_time = now
				o_b.last_attacker = _bodies[b_src] if (b_src >= 0 and b_src < _n_ships) else null
				o_b.revealed_until = maxf(o_b.revealed_until, now + Ship.REVEAL_TIME)
			else:
				stats.wreck_hits += 1
			o_b.armor_wear[b_face] = b_nw
			if b_ciw >= 0:
				o_b.structure.chunk_wear[b_ciw] = b_ncw
			if b_mw > o_b._max_wear_mm:
				o_b._max_wear_mm = b_mw
		for _sk in n_sparks:
			fx_ref.spark(Vector3(res[rp], res[rp + 1], res[rp + 2]))
			rp += 3
		for _rc in n_rics:
			fx_ref.ricochet(Vector3(res[rp], res[rp + 1], res[rp + 2]),
				Vector3(res[rp + 3], res[rp + 4], res[rp + 5]),
				Vector3(res[rp + 6], res[rp + 7], res[rp + 8]),
				Vector3(res[rp + 9], res[rp + 10], res[rp + 11]), false)
			rp += 12
		for _df in n_dflush:
			var d_si := int(res[rp])
			var d_src := int(res[rp + 1])
			var d_at := int(res[rp + 2]) != 0
			var d_wh := int(res[rp + 3])
			var d_mw := res[rp + 4]
			var d_jv := int(res[rp + 5])
			var d_pv := int(res[rp + 6])
			var d_rv := int(res[rp + 7])
			var d_gl := res[rp + 8]
			var n_aw := int(res[rp + 9])
			var n_cw := int(res[rp + 10])
			var n_cb := int(res[rp + 11])
			var n_dm := int(res[rp + 12])
			var n_dj := int(res[rp + 13])
			var n_dr := int(res[rp + 14])
			rp += 15
			var o_d: Ship = _bodies[d_si]
			if d_gl >= 0.0:
				o_d.g_load = d_gl
			if d_at:
				o_d.last_damage_time = now
				o_d.last_attacker = _bodies[d_src] if (d_src >= 0 and d_src < _n_ships and is_instance_valid(_bodies[d_src])) else null
				o_d.revealed_until = maxf(o_d.revealed_until, now + Ship.REVEAL_TIME)
			if d_wh > 0:
				stats.wreck_hits += d_wh
			if d_mw > o_d._max_wear_mm:
				o_d._max_wear_mm = d_mw
			if d_jv > 0:
				o_d._cmd_jnt_ver += d_jv
			if d_pv > 0:
				o_d._pdc_eff_ver += d_pv
				o_d._wpn_eff_ver += d_pv
			if d_rv > 0:
				o_d._wpn_eff_ver += d_rv
			var d_aw := o_d.armor_wear
			for _ak in n_aw:
				d_aw[int(res[rp])] = res[rp + 1]
				rp += 2
			var d_st := o_d.structure
			var d_cw := d_st.chunk_wear
			for _ck in n_cw:
				d_cw[int(res[rp])] = res[rp + 1]
				rp += 2
			var d_cb := d_st.chunk_bond
			for _bk in n_cb:
				d_cb[int(res[rp])] = res[rp + 1]
				rp += 2
			if n_dm > 0:
				var d_mods := o_d.modules
				for _mk in n_dm:
					var dm := d_mods[int(res[rp])]
					dm.hp = res[rp + 1]
					dm.last_hit = now
					rp += 2
			if n_dj > 0:
				var d_jnts := d_st.joints
				for _jk in n_dj:
					var dj := d_jnts[int(res[rp])]
					dj.hp = res[rp + 1]
					dj.last_hit = now
					var jl := Vector3(res[rp + 2], res[rp + 3], res[rp + 4])
					if jl != Vector3.ZERO:
						dj.last_hit_local = jl
					rp += 5
			if n_dr > 0 and batch != null and batch.rail_fleet_ready:
				var d_mods_r := o_d.modules
				var d_rails := o_d.railguns
				for _rk in n_dr:
					var rm := d_mods_r[int(res[rp])]
					rp += 1
					for rg in d_rails:
						if rg.module == rm:
							rg._rg_dirty_mask |= 4
							batch.mark_rail_dirty(rg)
			elif n_dr > 0:
				rp += n_dr
		for _be in n_br_esc:
			var be_si := int(res[rp])
			var be_sec := int(res[rp + 1])
			var be_p := Vector3(res[rp + 2], res[rp + 3], res[rp + 4])
			rp += 5
			var o_be: Ship = _bodies[be_si]
			if o_be.crew_sys != null:
				var was_d := o_be._dmg_dyn_dirty
				o_be.crew_sys.apply_pdc_breach(be_sec, be_p)
				o_be._dmg_dyn_dirty = was_d
		for _se in n_spall_esc:
			var se_si := int(res[rp])
			var se_type := int(res[rp + 1])
			var se_idx := int(res[rp + 2])
			var se_src := int(res[rp + 3])
			rp += 5
			var o_se: Ship = _bodies[se_si]
			var sh_se: Ship = _bodies[se_src] if (se_src >= 0 and se_src < _n_ships and is_instance_valid(_bodies[se_src])) else null
			var eff_se: Ship = sh_se if o_se.alive else null
			var u_se := o_se._pm_batch_u
			var cs_se := o_se.crew_sys
			if se_type == 1 and se_idx < o_se.crew.size():
				var cm_se: CrewMember = o_se.crew[se_idx]
				if not cm_se.dead():
					o_se.damage_crew(cm_se, 6.0 * 1.6, eff_se, DamageModel._EMPTY_REPORT, true)
			elif se_type == 0 and se_idx < o_se.modules.size():
				o_se.damage_module(o_se.modules[se_idx], 6.0, eff_se, DamageModel._EMPTY_REPORT)
			var kv_se := cs_se._crew_ver if cs_se != null else -2
			if o_se._pm_batch_gen == cur_pg and (o_se._boxes_ver != _np_u_bver[u_se] or o_se.structure.chunk_ver != _np_u_cver[u_se] \
					or o_se._mod_detach_ver != _np_u_dver[u_se] or kv_se != _np_u_kver[u_se] \
					or (o_se.alive != ((_np_u_flags[u_se] & 2) != 0))):
				_np_dirty_buf.append(se_si | (1 << 24))
			elif se_type == 0:
				if batch != null and batch._has_dmg_res:
					batch.sync_ship_dmg(o_se)
				else:
					_np_dirty_buf.append(se_si | (1 << 25))
		for ei in n_ev:
			var is_tail := tail_pend and (ei == n_ev - 1)
			var ev_i := int(res[rp])
			var sc := int(res[rp + 1])
			var hj := int(res[rp + 2])
			var pc_i := int(res[rp + 3])
			var pre_st_v := int(res[rp + 4])
			var eb_st_v := int(res[rp + 5])
			var p0 := Vector3(res[rp + 6], res[rp + 7], res[rp + 8])
			var p1 := Vector3(res[rp + 9], res[rp + 10], res[rp + 11])
			var v := Vector3(res[rp + 12], res[rp + 13], res[rp + 14])
			var age := res[rp + 15]
			var k := int(res[rp + 16])
			var f_id := int(res[rp + 17])
			var p_pen := res[rp + 18]
			var p_dmg := res[rp + 19]
			var src_bi := int(res[rp + 20])
			var tu := int(res[rp + 21])
			var tr_id := int(res[rp + 22])
			var ev_wp := Vector3(res[rp + 23], res[rp + 24], res[rp + 25])
			var ev_gl := res[rp + 26]
			var eb_len := int(res[rp + 27])
			var eb_off := rp + 28
			rp = eb_off + eb_len
			var shooter: Ship = _bodies[src_bi] if (src_bi >= 0 and src_bi < _n_ships and is_instance_valid(_bodies[src_bi])) else null
			if not is_tail:
				# Guaranteed-hit prepassed PDC event (already removed in C++ in exact swap order).
				var o_g: Ship = _bodies[hj]
				var u_g := o_g._pm_batch_u
				var cs_g := o_g.crew_sys
				var prc_g := o_g.pdc_hit_prepassed_v2(pc_i, p1, p_pen, p_dmg, shooter, self,
					_have_cam, _cam_pos, _n_ships, res, eb_off, ev_wp, ev_gl)
				var kver_ag := cs_g._crew_ver if cs_g != null else -2
				if o_g._boxes_ver != _np_u_bver[u_g] or o_g.structure.chunk_ver != _np_u_cver[u_g] \
						or o_g._mod_detach_ver != _np_u_dver[u_g] or kver_ag != _np_u_kver[u_g] \
						or (o_g.alive != ((_np_u_flags[u_g] & 2) != 0)):
					_np_dirty_buf.append(hj | (1 << 24))
				elif batch != null and batch._has_dmg_res:
					batch.sync_ship_dmg(o_g)
					_np_dirty_buf.append(hj | (1 << 26))
				elif prc_g < 0:
					_np_dirty_buf.append(hj)
				else:
					_np_dirty_buf.append(hj | (1 << 25))
				continue
			var hit := false
			var hit_point := p1
			if k == KIND_PDC and tu >= 0:
				var ti := ((sc & ~(F_MULTI | F_TEAR)) >> TORP_SHIFT) - 1
				if ti >= 0 and _torp_live[ti] == 1:
					if sc & F_TORP:
						var tp := _torps[ti]
						var torp_ok := true
						if _scan_torp_r > TORP_HIT_R and p_dmg <= PDC.DMG * 1.5:
							var rel1 := p1 - _torp_pos[ti]
							var rel0 := p0 - _torp_prev[ti]
							var drel := rel1 - rel0
							var drel2 := drel.length_squared()
							var d_sq := rel0.length_squared() if drel2 < 1e-9 else (rel0 + drel * clampf(-rel0.dot(drel) / drel2, 0.0, 1.0)).length_squared()
							torp_ok = d_sq < TORP_HIT_R2
						if torp_ok:
							_torp_live[ti] = 0
							tp.kill(false)
							stats.pdc_torp_kills += 1
							battle.on_torpedo_intercepted(tp, shooter)
							hit = true
							if (sc & F_NEAR) != 0 and hj >= 0 and hj < _n_ships:
								_np_dirty_buf.append(hj)
				else:
					clear_aim_i = ev_i
			if not hit and (sc & F_NEAR) != 0:
				var pre_handled := false
				if pc_i >= 0 and hj >= 0 and hj < _n_ships:
					var o_pr: Ship = _bodies[hj]
					if pre_st_v == 0:
						if o_pr._pm_batch_gen == cur_pg:
							var u_m := o_pr._pm_batch_u
							if o_pr._boxes_ver == _np_u_bver[u_m] and o_pr.structure.chunk_ver == _np_u_cver[u_m]:
								pre_handled = true
					elif pre_st_v > 0 and o_pr._pm_batch_gen == cur_pg:
						var u_p := o_pr._pm_batch_u
						var cs_pr := o_pr.crew_sys
						var kver_pr := cs_pr._crew_ver if cs_pr != null else -2
						if o_pr._boxes_ver == _np_u_bver[u_p] and o_pr.structure.chunk_ver == _np_u_cver[u_p] \
								and o_pr._mod_detach_ver == _np_u_dver[u_p] and kver_pr == _np_u_kver[u_p]:
							if eb_st_v == -2:
								pre_handled = true
							else:
								var prc := o_pr.pdc_hit_prepassed_v2(pc_i, p1, p_pen, p_dmg, shooter, self,
									_have_cam, _cam_pos, _n_ships,
									res if eb_st_v == 1 else Ship._EMPTY_F64,
									eb_off if eb_st_v == 1 else -1,
									ev_wp, ev_gl)
								var kver_after := cs_pr._crew_ver if cs_pr != null else -2
								if o_pr._boxes_ver != _np_u_bver[u_p] or o_pr.structure.chunk_ver != _np_u_cver[u_p] \
										or o_pr._mod_detach_ver != _np_u_dver[u_p] or kver_after != _np_u_kver[u_p] \
										or (o_pr.alive != ((_np_u_flags[u_p] & 2) != 0)):
									_np_dirty_buf.append(hj | (1 << 24))
								elif batch != null and batch._has_dmg_res:
									batch.sync_ship_dmg(o_pr)
									_np_dirty_buf.append(hj | (1 << 26))
								elif prc < 0:
									_np_dirty_buf.append(hj)
								elif prc > 0:
									_np_dirty_buf.append(hj | (1 << 25))
								if prc >= 0:
									pre_handled = true
									if prc > 0:
										hit = true
										hit_point = _hit_wp
				if not pre_handled and hj >= 0:
					if _hit_body_vals(hj, k, p0, p1, v, p_pen, p_dmg, shooter):
						if hj < _n_ships:
							var o_fb: Ship = _bodies[hj]
							if o_fb._pm_batch_gen == cur_pg:
								var u_f := o_fb._pm_batch_u
								var kv_f := o_fb.crew_sys._crew_ver if o_fb.crew_sys != null else -2
								if o_fb._boxes_ver != _np_u_bver[u_f] or o_fb.structure.chunk_ver != _np_u_cver[u_f] \
										or o_fb._mod_detach_ver != _np_u_dver[u_f] or kv_f != _np_u_kver[u_f] \
										or (o_fb.alive != ((_np_u_flags[u_f] & 2) != 0)):
									_np_dirty_buf.append(hj | (1 << 24))
								elif batch != null and batch._has_dmg_res:
									batch.sync_ship_dmg(o_fb)
									_np_dirty_buf.append(hj | (1 << 26))
								else:
									_np_dirty_buf.append(hj)
						hit = true
						hit_point = _hit_wp
				elif not hit and (sc & F_MULTI) != 0:
					var enemy := 1 - f_id
					var step_len := v.length() * dt
					var use_all := v.length_squared() > grid_v2
					var drift_pad := maxf(200.0, battle.index.max_speed * 0.25 + 200.0) if use_pose else 200.0
					var cands: PackedInt32Array
					if use_all:
						cands = _alive0 if enemy == 0 else _alive1
					else:
						var gc_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"proj_grid_cell",
							enemy, floori(p1.x * INV_CELL), floori(p1.y * INV_CELL), floori(p1.z * INV_CELL))
						cands = gc_v if gc_v is PackedInt32Array else PackedInt32Array()
					for ci_m in cands.size():
						var j := cands[ci_m]
						if j == hj:
							continue
						var sp: Vector3
						var pp: Vector3
						var mv: float
						if use_pose:
							if j < _n_ships:
								var os: Ship = _bodies[j]
								var cr := _ship_rad[j] + step_len + drift_pad
								if p1.distance_squared_to(os.sim_pos) > cr * cr:
									continue
								batch.sync_ship_pose(os)
								sp = os.sim_pos; pp = os.prev_position; mv = sp.distance_to(pp)
							else:
								var fk := j - _n_ships
								sp = _ship_pos[fk]; pp = _ship_prev[fk]; mv = _ship_move[fk]
						else:
							sp = _ship_pos[j]; pp = _ship_prev[j]; mv = _ship_move[j]
						var rad := _ship_rad[j]
						var reach := rad + step_len + mv
						if p1.distance_squared_to(sp) > reach * reach:
							continue
						var pa_m := p0 + (sp - pp)
						if Ballistics.point_segment_distance(sp, pa_m, p1) > rad:
							continue
						if not _hit_body_vals(j, k, p0, p1, v, p_pen, p_dmg, shooter):
							continue
						if j < _n_ships:
							_np_dirty_buf.append(j | (1 << 24))
						hit = true
						hit_point = _hit_wp
						break
			if not hit and tear_cnt > 0 and (not tear_use_flag or (sc & F_TEAR) != 0):
				if tear_use_flag or (maxf(p0.x, p1.x) >= tb_lo.x and minf(p0.x, p1.x) <= tb_hi.x \
						and maxf(p0.y, p1.y) >= tb_lo.y and minf(p0.y, p1.y) <= tb_hi.y \
						and maxf(p0.z, p1.z) >= tb_lo.z and minf(p0.z, p1.z) <= tb_hi.z):
					var tc_wp: Vector3 = fx_ref.hit_tear_chunk(p0, p1, k, v, dt, shooter, false, true)
					if tc_wp != Vector3.INF:
						stats.wreck_hits += 1
						hit = true
						hit_point = tc_wp
			var expired := (sc & F_GONE) != 0
			if tr_id >= 0:
				fx_ref.update_rail_trail(tr_id, hit_point, hit or expired)
				if not hit and not expired:
					rail_pos.append(p1); rail_vel.append(v); rail_fac.append(f_id); rail_age.append(age); rail_uid.append(tr_id)
			prev_action = 1 if (hit or expired) else 0
		if is_done:
			_native_n = alive_n
			break
	Prof.end(&"pm.serial", t_pm)


## Sweeps round (p0 -> p1) against body j using explicit values (shared by native pool & GDScript pool).
func _hit_body_vals(j: int, k: int, p0: Vector3, p1: Vector3, p_vel: Vector3, p_pen: float, p_dmg: float, shooter: Ship) -> bool:
	if j < _n_ships:
		var o: Ship = _bodies[j]
		if _use_pose_snap and (o._pose_tick != battle._batch._kin_tick or o._prev_stale):
			battle._batch.sync_ship_pose(o)
		if k == KIND_PDC and not o.is_player and p_dmg <= 12.0:
			var fast_rc := o.pdc_hit_fast(p0, p1, p_pen, p_dmg, shooter, self, _have_cam, _cam_pos, _n_ships)
			if fast_rc >= 0:
				return fast_rc > 0
		var h := o.hit_test(p0, p1)
		if h.is_empty():
			return false
		if o.alive:
			o._pm_wear_dirty_gen = _pre_gen
			_hit_wp = _resolve_ship_hit_vals(k, o, h, p_pen, p_dmg, shooter)
		else:
			o._pm_wear_dirty_gen = _pre_gen
			_hit_wp = o.sim_pos + o.sim_basis * (h.point as Vector3)
			stats.wreck_hits += 1
			o.take_kinetic(h, p_pen, p_dmg, 0, 0, 0, null)
			if not _have_cam or _hit_wp.distance_squared_to(_cam_pos) < 22000.0 * 22000.0:
				battle.effects.spark(_hit_wp)
			if k == KIND_RAIL:
				battle.effects.rail_hit(o, h, h.penetrated)
		return true
	var fr: ShipFragment = _bodies[j]
	if not fr.alive:
		return false
	var hf := fr.hit_test(p0, p1)
	if hf.is_empty():
		return false
	_hit_wp = _resolve_fragment_hit_vals(k, fr, hf, p_vel)
	return true


## Sweeps round i (p0 -> p1) against body j, a ship or a piece of wreckage; on
## a hit resolves it and leaves the impact point in _hit_wp.
func _hit_body(j: int, i: int, k: int, p0: Vector3, p1: Vector3) -> bool:
	var shooter: Ship = src[i] if is_instance_valid(src[i]) else null
	return _hit_body_vals(j, k, p0, p1, vel[i], pen[i], dmg[i], shooter)


## A round strikes wreckage: sparks (a slug blows debris off it) and the
## piece takes the round's momentum.
func _resolve_fragment_hit_vals(k: int, fr: ShipFragment, h: Dictionary, p_vel: Vector3) -> Vector3:
	var wp: Vector3 = fr.position + fr.basis * (h.point as Vector3)
	stats.wreck_hits += 1
	fr.impulse((p_vel - fr.velocity) * (RAIL_SLUG_T if k == KIND_RAIL else PDC_ROUND_T), wp)
	battle.effects.spark(wp)
	if k == KIND_RAIL:
		battle.effects.debris(wp, fr.velocity, 6, 0.8, fr.livery)
	return wp


func _resolve_ship_hit_vals(k: int, o: Ship, h: Dictionary, p_pen: float, p_dmg: float, shooter: Ship) -> Vector3:
	var sb := o.sim_basis
	var wp: Vector3 = o.sim_pos + sb * (h.point as Vector3)
	if k == KIND_RAIL:
		stats.rail_hits += 1
		if shooter != null:
			shooter.rail_hits += 1
		var rep := o.take_kinetic(h, p_pen, p_dmg, 8, maxf(12.0, o.length * 0.15), 30.0, shooter)
		var penetrated: bool = h.penetrated
		battle.effects.rail_hit(o, h, penetrated)
		if penetrated:
			battle.effects.debris(wp, o.velocity, 6, 0.8, o.def.livery)
		else:
			var wn := sb * (h.normal as Vector3)
			var refl := (sb * (h.dir as Vector3)).bounce(wn)
			battle.effects.ricochet(wp, refl, wn, o.velocity, true)
		battle.on_kinetic_hit(o, shooter, rep, true, h)
	else:
		var need_rep := o.is_player
		var hits := maxi(1, roundi(p_dmg / PDC.DMG)) if p_dmg > 12.0 else 1
		var rep := o.take_kinetic(h, p_pen, PDC.DMG if hits > 1 else p_dmg, 1, 4.0, 6.0, shooter, need_rep, hits)
		var cam_d2 := wp.distance_squared_to(_cam_pos) if _have_cam else 0.0
		var spark_lim := 16000000.0 if _n_ships >= 600 else (64000000.0 if _n_ships >= 120 else 484000000.0)
		if not _have_cam or cam_d2 < spark_lim:
			battle.effects.spark(wp)
		if _have_cam and cam_d2 < 6250000.0:
			var close_cam := cam_d2 < 810000.0 # < 900 m: full-res mesh-raycast PDC decals
			var scar_cd := 0.025 if close_cam else 0.06
			if need_rep or _n_ships < 120 or battle.time - o._last_pdc_scar_t >= scar_cd:
				o._last_pdc_scar_t = battle.time
				battle.effects.small_impact(o, h, close_cam or need_rep)
		var bounced: bool = h.get("bounced", false)
		var ric_lim := 9000000.0 if _n_ships >= 600 else (25000000.0 if _n_ships >= 120 else 64000000.0)
		if (not _have_cam or cam_d2 <= ric_lim) and bounced:
			var wn := sb * (h.normal as Vector3)
			var refl := (sb * (h.dir as Vector3)).bounce(wn)
			battle.effects.ricochet(wp, refl, wn, o.velocity, false)
		if need_rep:
			battle.on_kinetic_hit(o, shooter, rep, false, h)
	return wp


# Optional local build (tools/build_broadphase.sh). No extension class reference
# at parse time, so a stock editor or unaccelerated export runs the same script.
func _load_native_scan() -> bool:
	if OS.get_environment("FLIP_NO_NATIVE") == "1":
		return false
	if OS.has_feature("web"):
		# A static WebAssembly build can register the same class at startup.
		return ClassDB.class_exists(&"FleetBroadphase") and ClassDB.class_has_method(&"FleetBroadphase", &"scan")
	if not OS.has_feature("linux"):
		return false
	if not OS.has_feature("x86_64") or not OS.has_feature("single"):
		return false
	var base := "res://.godot" if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	var path := base.path_join("broadphase/scan.gdextension")
	if ClassDB.class_exists(&"FleetBroadphase"):
		return ClassDB.class_has_method(&"FleetBroadphase", &"scan")
	if not GDExtensionManager.is_extension_loaded(path):
		if not FileAccess.file_exists(path) or not FileAccess.file_exists(base.path_join("broadphase/scan.so")):
			return false
		if GDExtensionManager.load_extension(path) != GDExtensionManager.LOAD_STATUS_OK:
			return false
	return ClassDB.class_exists(&"FleetBroadphase") and ClassDB.class_has_method(&"FleetBroadphase", &"scan")


var _scan_torp_r := TORP_HIT_R
var _scan_torp_r2 := TORP_HIT_R2
var _last_scan_native := false

func _scan_native(dt: float, now: float, n: int) -> bool:
	var result: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"scan",
		dt, now, n, GRID_BITS, INV_CELL, GRID_STEP, _scan_torp_r,
		pos, vel, v_step, t0, expire, fac, aim, trail,
		_grid_head, _grid_next, _grid_ship, _alive0, _alive1,
		_ship_pos, _ship_prev, _ship_rad, _ship_move, _ship_ix, _ship_iy, _ship_iz,
		_ship_bmin, _ship_bmax, _ship_box_off, _ship_box_cnt, _box_min, _box_max,
		_torp_pos, _torp_prev, _th_uid, _th_idx)
	if not result is PackedInt32Array or result.size() % 3 != 0:
		_native_scan = false
		return false
	var packed: PackedInt32Array = result
	# The native result stores three parallel columns in one packed array.
	@warning_ignore("integer_division")
	var count := packed.size() / 3
	_todo_buf = packed.slice(0, count)
	_todo_flags_buf = packed.slice(count, count * 2)
	_todo_ship_buf = packed.slice(count * 2)
	return true


static var _vm_scan_warmed := false


## The optional native and threaded GDScript paths scan the same immutable
## data. Only flagged entries are passed to the serial step, in index order.
func _scan_all(dt: float, now: float, n: int) -> void:
	_scan_dt = dt
	_scan_now = now
	var super_coal: bool = _n_ships >= 600 and not Net.is_multiplayer() and not Game.autotest
	_scan_torp_r = TORP_HIT_R * 1.55 if super_coal else TORP_HIT_R
	_scan_torp_r2 = _scan_torp_r * _scan_torp_r
	_last_scan_native = false
	if _native_scan and _scan_native(dt, now, n):
		_last_scan_native = true
		return
	if _use_pose_snap:
		_snapshot(battle.ships, battle.effects.fragments, battle.effects.fragments_ver, true)
	var chunk := maxi(1, n) if OS.has_feature("web") else maxi(SCAN_CHUNK, ceili(float(n) / float(MAX_SCAN_TASKS)))
	var tasks := maxi(1, ceili(float(n) / float(chunk)))
	while _scans.size() < tasks:
		_scans.append(Scan.new())
	for c in tasks:
		_scans[c].start = c * chunk
		_scans[c].end = mini(n, (c + 1) * chunk)
	if tasks == 1 or not _vm_scan_warmed:
		_vm_scan_warmed = true
		for c in tasks:
			_scan_task(c)
	else:
		var gid := WorkerThreadPool.add_group_task(_scan_task, tasks, mini(tasks, SCAN_WORKERS), true, "PDC round scan")
		WorkerThreadPool.wait_for_group_task_completion(gid)
	# The previous result may share worker zero's arrays. Clearing it now
	# would erase the new prefix. Extend the prefix in scan order instead.
	var todo := _scans[0].todo
	var tflags := _scans[0].todo_flags
	var tship := _scans[0].todo_ship
	for c in range(1, tasks):
		var sc := _scans[c]
		if not sc.todo.is_empty():
			todo.append_array(sc.todo)
			tflags.append_array(sc.todo_flags)
			tship.append_array(sc.todo_ship)
	_todo_buf = todo
	_todo_flags_buf = tflags
	_todo_ship_buf = tship


func _scan_task(c: int) -> void:
	_scan_range(_scans[c])


## Read only the packed snapshot. Append flagged results to the worker's own arrays.
func _scan_range(sc: Scan) -> void:
	var todo := sc.todo
	var tflags := sc.todo_flags
	var tship := sc.todo_ship
	todo.resize(0)
	tflags.resize(0)
	tship.resize(0)
	var dt := _scan_dt
	var now := _scan_now
	var heads := _grid_head
	var links := _grid_next
	var bodies := _grid_ship
	var s_pos := _ship_pos
	var s_prev := _ship_prev
	var s_rad := _ship_rad
	var s_move := _ship_move
	var s_ix := _ship_ix
	var s_iy := _ship_iy
	var s_iz := _ship_iz
	var s_bmin := _ship_bmin
	var s_bmax := _ship_bmax
	var s_boff := _ship_box_off
	var s_bcnt := _ship_box_cnt
	var b_min := _box_min
	var b_max := _box_max
	var p_orig := pos
	var p_vel := vel
	var p_vstep := v_step
	var p_t0 := t0
	var p_exp := expire
	var p_fac := fac
	var p_aim := aim
	var p_trail := trail
	var t_pos := _torp_pos
	var t_prev := _torp_prev
	var th_uid := _th_uid
	var th_mask := th_uid.size() - 1
	var th_idx := _th_idx
	var has_torps := not t_pos.is_empty()
	# Most slots have no target and finish the step in an empty cell.
	# Keep per-slot temporaries for the occupied paths. Grid coordinates
	# still use scalar multiplication and floor, including below zero.
	for i in range(sc.start, sc.end):
		var p1 := p_orig[i] + p_vel[i] * (now - p_t0[i])
		var hit_j := -1
		var f := 0
		if p_aim[i] >= 0:
			var tu := p_aim[i]
			var ti := -1
			if has_torps:
				var th := tu & th_mask
				while th_uid[th] != -1:
					if th_uid[th] == tu:
						ti = th_idx[th]
						break
					th = (th + 1) & th_mask
			f = (ti + 1) << TORP_SHIFT
			if ti < 0:
				f |= F_LOST
			else:
				var rel1 := p1 - t_pos[ti]
				var rel0 := (p1 - p_vel[i] * dt) - t_prev[ti]
				var drel := rel1 - rel0
				var d1_2 := rel1.length_squared()
				var drel2 := drel.length_squared()
				if d1_2 <= 2.0 * (_scan_torp_r2 + drel2):
					var reach := _scan_torp_r + sqrt(drel2)
					if d1_2 <= reach * reach:
						var d_sq: float
						if drel2 < 1e-9:
							d_sq = rel0.length_squared()
						else:
							var t_p := clampf(-rel0.dot(drel) / drel2, 0.0, 1.0)
							d_sq = (rel0 + drel * t_p).length_squared()
						if d_sq < _scan_torp_r2:
							f |= F_TORP
		if p_vstep[i] > GRID_STEP:
			hit_j = _long_sweep(1 - p_fac[i], p1 - p_vel[i] * dt, p1, p_vstep[i])
			if hit_j >= 0:
				f |= F_NEAR | F_MULTI
		else:
			var e := heads[(1 - p_fac[i]) * GRID_VOLUME
				| ((floori(p1.x * INV_CELL) & GRID_MASK) << (2 * GRID_BITS))
				| ((floori(p1.y * INV_CELL) & GRID_MASK) << GRID_BITS)
				| (floori(p1.z * INV_CELL) & GRID_MASK)]
			if e >= 0:
				var step_len := p_vstep[i]
				while e >= 0:
					var j := bodies[e]
					e = links[e]
					var sp := s_pos[j]
					var rad := s_rad[j]
					var reach := rad + step_len + s_move[j]
					if p1.distance_squared_to(sp) > reach * reach:
						continue
					var pa := (p1 - p_vel[i] * dt) + (sp - s_prev[j])
					var ab := p1 - pa
					var abl2 := ab.length_squared()
					var ps_d2: float
					if abl2 < 1e-9:
						ps_d2 = sp.distance_squared_to(pa)
					else:
						var tt := clampf((sp - pa).dot(ab) / abl2, 0.0, 1.0)
						ps_d2 = sp.distance_squared_to(pa + ab * tt)
					if ps_d2 > rad * rad:
						continue
					if _local_boxes_hit(pa - sp, p1 - sp, s_ix[j], s_iy[j], s_iz[j], s_bmin[j], s_bmax[j], s_boff[j], s_bcnt[j], b_min, b_max):
						f |= F_NEAR | F_MULTI
						hit_j = j
						break
		if now >= p_exp[i]:
			f |= F_GONE
		if p_trail[i] >= 0:
			f |= F_TRAIL
		if f & (F_TORP | F_LOST | F_NEAR | F_GONE | F_TRAIL):
			todo.append(i)
			tflags.append(f)
			tship.append(hit_j)
	sc.todo = todo
	sc.todo_flags = tflags
	sc.todo_ship = tship


## Only the infrequent long sweeps need more than one cell. Each probe
## covers a piece shorter than two grid margins. Any point of contact
## is within one margin of a probe, plus the body's own tick movement.
## Preserve the ascending body order of the exhaustive scan, even when
## two bodies lie in different cells or a cell wraps onto another.
func _long_sweep(enemy: int, p0: Vector3, p1: Vector3, step_len: float) -> int:
	var probes := maxi(1, ceili(p0.distance_to(p1) / (GRID_STEP * 1.8)))
	var last := -1
	var best := -1
	for sample in probes:
		var p := p0.lerp(p1, (sample + 0.5) / probes)
		var cell := enemy * GRID_VOLUME | ((floori(p.x * INV_CELL) & GRID_MASK) << (2 * GRID_BITS)) \
				| ((floori(p.y * INV_CELL) & GRID_MASK) << GRID_BITS) | (floori(p.z * INV_CELL) & GRID_MASK)
		if cell == last:
			continue
		last = cell
		var e := _grid_head[cell]
		while e >= 0:
			var j := _grid_ship[e]
			e = _grid_next[e]
			if best >= 0 and j >= best:
				continue
			var sp := _ship_pos[j]
			var rad := _ship_rad[j]
			var reach := rad + step_len + _ship_move[j]
			if p1.distance_squared_to(sp) > reach * reach:
				continue
			var pa := p0 + (sp - _ship_prev[j])
			var ab := p1 - pa
			var d2 := ab.length_squared()
			var u := clampf((sp - pa).dot(ab) / d2, 0.0, 1.0) if d2 >= 1e-9 else 0.0
			if sp.distance_squared_to(pa + ab * u) > rad * rad:
				continue
			if _local_boxes_hit(pa - sp, p1 - sp, _ship_ix[j], _ship_iy[j], _ship_iz[j],
					_ship_bmin[j], _ship_bmax[j], _ship_box_off[j], _ship_box_cnt[j], _box_min, _box_max):
				best = j
	return best


## Lock-free local-space slab test against ship hull_bounds + flattened hull_boxes
## (precomputes 1/dir once for all boxes and inlines slab math with zero inner calls).
static func _local_boxes_hit(da: Vector3, db: Vector3, ix: Vector3, iy: Vector3, iz: Vector3,
		bmin: Vector3, bmax: Vector3, boff: int, bcnt: int, boxes_min: PackedVector3Array, boxes_max: PackedVector3Array) -> bool:
	var la := Vector3(ix.dot(da), iy.dot(da), iz.dot(da))
	var lb := Vector3(ix.dot(db), iy.dot(db), iz.dot(db))
	var seg := lb - la
	var seg_len2 := seg.length_squared()
	if seg_len2 < 1e-12:
		return false
	var seg_len := sqrt(seg_len2)
	var inv_len := 1.0 / seg_len
	var dx := seg.x * inv_len
	var dy := seg.y * inv_len
	var dz := seg.z * inv_len
	var has_x := absf(dx) >= 1e-9
	var has_y := absf(dy) >= 1e-9
	var has_z := absf(dz) >= 1e-9
	var inv_x := (1.0 / dx) if has_x else 0.0
	var inv_y := (1.0 / dy) if has_y else 0.0
	var inv_z := (1.0 / dz) if has_z else 0.0
	var ox := la.x
	var oy := la.y
	var oz := la.z
	# Union bounds slab reject.
	var tmin := 0.0
	var tmax := seg_len
	if not has_x:
		if ox < bmin.x or ox > bmax.x:
			return false
	else:
		var t1 := (bmin.x - ox) * inv_x
		var t2 := (bmax.x - ox) * inv_x
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	if not has_y:
		if oy < bmin.y or oy > bmax.y:
			return false
	else:
		var t1 := (bmin.y - oy) * inv_y
		var t2 := (bmax.y - oy) * inv_y
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	if not has_z:
		if oz < bmin.z or oz > bmax.z:
			return false
	else:
		var t1 := (bmin.z - oz) * inv_z
		var t2 := (bmax.z - oz) * inv_z
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	var end_b := boff + bcnt
	for bi in range(boff, end_b):
		var lo := boxes_min[bi]
		var hi := boxes_max[bi]
		var bt0 := 0.0
		var bt1 := seg_len
		if not has_x:
			if ox < lo.x or ox > hi.x:
				continue
		else:
			var t1 := (lo.x - ox) * inv_x
			var t2 := (hi.x - ox) * inv_x
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1:
				continue
		if not has_y:
			if oy < lo.y or oy > hi.y:
				continue
		else:
			var t1 := (lo.y - oy) * inv_y
			var t2 := (hi.y - oy) * inv_y
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1:
				continue
		if not has_z:
			if oz < lo.z or oz > hi.z:
				continue
		else:
			var t1 := (lo.z - oz) * inv_z
			var t2 := (hi.z - oz) * inv_z
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1:
				continue
		return true
	return false


## Takes the per-tick lock-free Packed*Array snapshot of ships and torpedoes.
func _snapshot(ships: Array, frags: Array[ShipFragment], frags_ver: int, force_full := false, skip_grid := false) -> void:
	var n := ships.size()
	var nb := n + frags.size()
	_n_ships = n
	_bodies.clear()
	_bodies.append_array(ships)
	_bodies.append_array(frags)
	var nf := frags.size()
	var use_pose: bool = not force_full and n >= 600 and _native_grid and _native_scan and battle != null and battle._batch != null and battle._batch.fleet_pose_valid
	_use_pose_snap = use_pose
	var pose_len := nf if use_pose else nb
	if _ship_rad.size() != nb:
		_ship_rad.resize(nb)
		_ship_bmin.resize(nb)
		_ship_bmax.resize(nb)
		_ship_box_off.resize(nb)
		_ship_box_cnt.resize(nb)
	if _ship_pos.size() != pose_len:
		_ship_pos.resize(pose_len)
		_ship_prev.resize(pose_len)
		_ship_move.resize(pose_len)
		_ship_ix.resize(pose_len)
		_ship_iy.resize(pose_len)
		_ship_iz.resize(pose_len)
	_alive0.resize(0)
	_alive1.resize(0)
	if not _native_grid:
		_grid_head.fill(-1)
	_grid_count = 0
	var full_rebuild := _cached_box_ver.size() != n or _ship_box_cap.size() != n
	_snap_tick += 1
	if not full_rebuild:
		if use_pose:
			# Stagger breakup-box checks 1/4 per tick in 500v500 (on-demand sync still catches hits).
			for j in range(_snap_tick & 3, n, 4):
				var o: Ship = ships[j]
				if o._boxes_ver != _cached_box_ver[j]:
					if o.hull_boxes.size() <= _ship_box_cap[j]:
						_cached_box_ver[j] = o._boxes_ver
						_ship_rad[j] = o.radius
						_put_boxes(j, _ship_box_off[j], o.hull_boxes, o.hull_bounds)
					else:
						full_rebuild = true
						break
		else:
			for j in n:
				var o: Ship = ships[j]
				if o._boxes_ver != _cached_box_ver[j]:
					if o.hull_boxes.size() <= _ship_box_cap[j]:
						_cached_box_ver[j] = o._boxes_ver
						_put_boxes(j, _ship_box_off[j], o.hull_boxes, o.hull_bounds)
					else:
						full_rebuild = true
						break
	if full_rebuild:
		_cached_box_ver.resize(n)
		_ship_box_cap.resize(n)
		var box_cnt := 0
		if _box_min.size() < n * 10:
			_box_min.resize(n * 10)
			_box_max.resize(n * 10)
		for j in n:
			var o: Ship = ships[j]
			_cached_box_ver[j] = o._boxes_ver
			_ship_rad[j] = o.radius
			var bsz := o.hull_boxes.size()
			_ship_box_cap[j] = bsz
			_put_boxes(j, box_cnt, o.hull_boxes, o.hull_bounds)
			box_cnt += bsz
		_ship_box_end = box_cnt
	# Wreckage boxes after the ships' (fixed per piece: recopied when the set changes).
	if full_rebuild or frags_ver != _cached_frag_ver:
		_cached_frag_ver = frags_ver
		var fbox := _ship_box_end
		for q in nf:
			var fr := frags[q]
			_put_boxes(n + q, fbox, fr.hull_boxes, fr.hull_bounds)
			fbox += fr.hull_boxes.size()
	if not _native_grid and _grid_ship.size() < nb * 16:
		_grid_ship.resize(nb * 16)
		_grid_next.resize(nb * 16)
	if use_pose:
		# Zero-copy C++ path: g_pm_pose[0..n-1] already has exact 60 Hz ship poses!
		# Cache ship alive lists until a ship dies (zero 1000-ship GDScript loop per tick!).
		var aver: int = battle._alive_ver
		if aver != _alive_cache_ver or n != _alive_cache_n:
			_alive_cache_ver = aver
			_alive_cache_n = n
			_alive0_ships.resize(0)
			_alive1_ships.resize(0)
			for j in n:
				var o: Ship = ships[j]
				if not o.alive or o.faction_id == 0:
					_alive0_ships.append(j)
				if not o.alive or o.faction_id == 1:
					_alive1_ships.append(j)
		_alive0 = _alive0_ships.duplicate()
		_alive1 = _alive1_ships.duplicate()
		for q in nf:
			var fr := frags[q]
			if not fr.alive or fr.hull_boxes.is_empty():
				continue
			var j := n + q
			var fp := fr.position
			var fpp := fr.prev_position
			var fb := fr.basis
			_ship_pos[q] = fp
			_ship_prev[q] = fpp
			_ship_rad[j] = fr.radius
			_ship_move[q] = fp.distance_to(fpp)
			_ship_ix[q] = fb.x
			_ship_iy[q] = fb.y
			_ship_iz[q] = fb.z
			_alive0.append(j)
			_alive1.append(j)
	else:
		for j in n:
			var o: Ship = ships[j]
			var sp := o.sim_pos
			var pp := o.prev_position
			var rad := o.radius
			var mv := sp.distance_to(pp)
			_ship_pos[j] = sp
			_ship_prev[j] = pp
			_ship_rad[j] = rad
			_ship_move[j] = mv
			var sb := o.sim_basis
			_ship_ix[j] = sb.x
			_ship_iy[j] = sb.y
			_ship_iz[j] = sb.z
			var r := rad + mv + GRID_STEP
			if not o.alive or o.faction_id == 0:
				_alive0.append(j)
				if not _native_grid:
					_grid_add(0, j, sp, r)
			if not o.alive or o.faction_id == 1:
				_alive1.append(j)
				if not _native_grid:
					_grid_add(1, j, sp, r)
		# Wreckage stops either fleet's rounds.
		for q in nf:
			var fr := frags[q]
			if not fr.alive or fr.hull_boxes.is_empty():
				continue
			var j := n + q
			var r := _put_body(j, fr.position, fr.prev_position, fr.radius, fr.basis)
			_alive0.append(j)
			_alive1.append(j)
			if not _native_grid:
				_grid_add(0, j, fr.position, r)
				_grid_add(1, j, fr.position, r)
	if _native_grid and not skip_grid and not _build_native_grid():
		# Retry this read-only snapshot once with the portable builder.
		_native_grid = false
		_snapshot(ships, frags, frags_ver)


# Native result concatenates the two fleets' heads, occupied body slots and
# their next links. Only the active prefix of each list is used by the scan.
func _build_native_grid() -> bool:
	var result: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"build_grid",
		GRID_BITS, INV_CELL, GRID_STEP, _ship_pos, _ship_rad, _ship_move, _alive0, _alive1)
	if not result is PackedInt32Array:
		return false
	var packed: PackedInt32Array = result
	var length := packed.size() - 2 * GRID_VOLUME
	if length < 0 or length % 2 != 0:
		return false
	_grid_count = length >> 1
	_grid_head = packed.slice(0, 2 * GRID_VOLUME)
	_grid_ship = packed.slice(2 * GRID_VOLUME, 2 * GRID_VOLUME + _grid_count)
	_grid_next = packed.slice(2 * GRID_VOLUME + _grid_count)
	return true


## Copies body j's hit boxes into _box_min/_box_max from `off`.
func _put_boxes(j: int, off: int, boxes: Array[AABB], bounds: AABB) -> void:
	_ship_bmin[j] = bounds.position
	_ship_bmax[j] = bounds.end
	_ship_box_off[j] = off
	_ship_box_cnt[j] = boxes.size()
	if off + boxes.size() > _box_min.size():
		var nsz := (off + boxes.size()) * 2
		_box_min.resize(nsz)
		_box_max.resize(nsz)
	for bi in boxes.size():
		var b: AABB = boxes[bi]
		_box_min[off + bi] = b.position
		_box_max[off + bi] = b.end


## Snapshots body j's motion this tick; returns the radius its grid cells
## must cover.
func _put_body(j: int, p: Vector3, pv: Vector3, radius: float, b: Basis) -> float:
	var move := (p - pv).length()
	_ship_pos[j] = p
	_ship_prev[j] = pv
	_ship_rad[j] = radius
	_ship_move[j] = move
	# Rows of the inverse basis (= columns of b) so row.dot(v) == b.inverse() * v.
	_ship_ix[j] = b.x
	_ship_iy[j] = b.y
	_ship_iz[j] = b.z
	return radius + move + GRID_STEP


## Lists body j in every cell of fleet f's grid within r of p.
func _grid_add(f: int, j: int, p: Vector3, r: float) -> void:
	var count := _grid_count
	var lx := floori((p.x - r) * INV_CELL)
	var ly := floori((p.y - r) * INV_CELL)
	var lz := floori((p.z - r) * INV_CELL)
	# A very large displacement only needs one visit to each wrapped cell.
	var hx := mini(lx + GRID_MASK, floori((p.x + r) * INV_CELL))
	var hy := mini(ly + GRID_MASK, floori((p.y + r) * INV_CELL))
	var hz := mini(lz + GRID_MASK, floori((p.z + r) * INV_CELL))
	var need := (hx - lx + 1) * (hy - ly + 1) * (hz - lz + 1)
	if count + need > _grid_ship.size():
		var capacity := (count + need) * 2
		_grid_ship.resize(capacity)
		_grid_next.resize(capacity)
	var base := f * GRID_VOLUME
	for x in range(lx, hx + 1):
		var row := base | ((x & GRID_MASK) << (2 * GRID_BITS))
		for y in range(ly, hy + 1):
			var column := row | ((y & GRID_MASK) << GRID_BITS)
			for z in range(lz, hz + 1):
				var cell := column | (z & GRID_MASK)
				_grid_ship[count] = j
				_grid_next[count] = _grid_head[cell]
				_grid_head[cell] = count
				count += 1
	_grid_count = count


func _snapshot_torps() -> void:
	_torps.clear()
	for slot in _th_used:
		_th_uid[slot] = -1
		_th_idx[slot] = -1
	_th_used.resize(0)
	var b_torps: Array = battle.torpedoes
	var tn_max := b_torps.size()
	# Every failed lookup needs an empty slot to terminate. Keep occupancy
	# at or below half even when a large fleet launches at the same time.
	if tn_max * 2 > _th_uid.size():
		var capacity := nearest_po2(tn_max * 2)
		_th_uid.resize(capacity)
		_th_uid.fill(-1)
		_th_idx.resize(capacity)
	var th_mask := _th_uid.size() - 1
	_torp_pos.resize(tn_max)
	_torp_prev.resize(tn_max)
	_torp_live.resize(tn_max)
	var tn := 0
	for t in b_torps:
		var tp: Torpedo = t
		if tp.alive:
			var tu := tp.uid
			var th := tu & th_mask
			while _th_uid[th] != -1:
				th = (th + 1) & th_mask
			_th_uid[th] = tu
			_th_idx[th] = tn
			_th_used.append(th)
			_torps.append(tp)
			_torp_pos[tn] = tp.sim_pos
			_torp_prev[tn] = tp.prev_position
			_torp_live[tn] = 1
			tn += 1
	_torp_pos.resize(tn)
	_torp_prev.resize(tn)
	_torp_live.resize(tn)


func count_pdc() -> int:
	if _use_native_pool:
		return maxi(0, _native_n - rail_pos.size())
	var n := 0
	for k in kind:
		if k == KIND_PDC:
			n += 1
	return n
