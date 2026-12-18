class_name ShipIndex
extends RefCounted
## Per-tick snapshot of the fleets for the AI's many "which ships are near /
## hostile" questions, so they don't each walk the whole ship list (quadratic
## in fleet size). Rebuilt by Battle at the start of every physics tick; ships
## move little within a tick, and callers still apply their exact tests to
## what the index returns.

const CELL := 2000.0
const INV_CELL := 1.0 / CELL
const CELL_BIAS := 524288        # supports +/- 1,000,000 km with 20 bits per axis
const HASH_SIZE := 1024          # lock-free flat spatial hash slots (power of 2)
const _EMPTY: Array = []

var live: Array = [[], []]       # per faction: ships still in the fight (not is_out)
var seen: Array = [[], []]       # per faction: its live ships the other side can see
var alive: Array = [[], []]      # per faction: ships not destroyed (derelicts included)
var live_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var seen_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var seen_vel: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var seen_rad: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var seen_bidx: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
var alive_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var alive_rad: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var rail_ships: Array = [[], []] # per faction: seen ships with >=1 operational railgun
var rail_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var rail_bidx: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
var rail_muzzle: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]

# Preserve the original order within each side of the motion snapshot.
# The AI uses the original packed buffers and only needs these indices.
# IDs follow a shot through projectile-pool compaction. The positions
# being indexed were published at the end of the previous physics tick.
var motion_slots: Dictionary[int, int] = {}
var motion_time := 0.0
var motion_newest := 0
var motion_visible := 0
const MOTION_MIN_DELAY := 0.20
var _last_tick := 0.0
var filter_motions := false
var motion_dir := PackedVector3Array()
var motion_ids: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]

var max_radius := 0.0            # largest hull radius, including wrecks
var max_speed := 0.0             # fastest hull (m/s)
var _cells: Dictionary = {}      # int packed cell key -> Array of hulls in that cell (main-thread queries)
var _cell_pool: Array[Array] = []
var _cell_used := 0
var _cells_dirty := false
var _last_ships: Array = []
var _filter_motions_checked := false
var _has_filter_motions := false
# Lock-free flat Packed*Array mirror of alive ships, wreckage & cells for zero-contention parallel avoidance_push().
var _all_cnt := 0
var _all_ship_n := 0
var _all_pv_deferred := false
var _fr_pos := PackedVector3Array()
var _fr_vel := PackedVector3Array()
var _EMPTY_V3 := PackedVector3Array()
var _avoid_rad := 0.0            # largest radius in the mirror (ships and wreckage)
var _hash_mask := HASH_SIZE - 1
var _h_key := PackedInt64Array()
var _h_head := PackedInt32Array()
var _h_next := PackedInt32Array()
var _all_pos := PackedVector3Array()
var _all_vel := PackedVector3Array()
var _all_rad := PackedFloat32Array()
var _all_id := PackedInt64Array()
var _all_bid := PackedInt32Array()
var _q_pos := PackedVector3Array()
var _q_vel := PackedVector3Array()
var _q_rad := PackedFloat32Array()
var _q_bid := PackedInt32Array()
var _q_ai: Array[ShipAI] = []
var _h_built := false
var _has_batch_avoid := false
var _batch_avoid_checked := false
var _stealth_tick := 0
var _deferred_pv_buf := PackedVector3Array()
var _ai_sync_fused := false
var _idx_v2_checked := false
var _has_idx_v2 := false
var _idx_nat_bid := 0
var _idx_nat_n := -1
var _idx_sh_fl := PackedInt32Array()
var _idx_sh_rad := PackedFloat32Array()
var _idx_rev_u := PackedFloat32Array()
var _idx_rail_mz := PackedFloat32Array()
var _idx_ai_cond := PackedFloat32Array()
var _idx_ai_pdc := PackedInt32Array()
var _idx_hsz_i := PackedInt32Array()
var _idx_hsz_v := PackedVector3Array()


func _init() -> void:
	_h_key.resize(HASH_SIZE); _h_key.fill(-1)
	_h_head.resize(HASH_SIZE); _h_head.fill(-1)


static func cell_of(p: Vector3, size: float) -> Vector3i:
	var inv := 1.0 / size
	return Vector3i(floori(p.x * inv), floori(p.y * inv), floori(p.z * inv))


static func _cell_key(cx: int, cy: int, cz: int) -> int:
	return ((cx + CELL_BIAS) << 40) | ((cy + CELL_BIAS) << 20) | (cz + CELL_BIAS)


## `wreck`: pieces torn off ships (Effects.fragments), mirrored for
## avoidance_push() only, so the AI steers around them too.
func rebuild(ships: Array, now: float, wreck: Array[ShipFragment] = []) -> void:
	live[0].clear()
	live[1].clear()
	seen[0].clear()
	seen[1].clear()
	alive[0].clear()
	alive[1].clear()
	rail_ships[0].clear()
	rail_ships[1].clear()
	for f in 2:
		alive_pos[f].resize(ships.size())
		alive_rad[f].resize(ships.size())
		live_pos[f].resize(ships.size())
	var al_n0 := 0
	var al_n1 := 0
	var lv_n0 := 0
	var lv_n1 := 0
	var al0: Array = alive[0]; var al1: Array = alive[1]
	var ap0: PackedVector3Array = alive_pos[0]; var ap1: PackedVector3Array = alive_pos[1]
	var ar0: PackedFloat32Array = alive_rad[0]; var ar1: PackedFloat32Array = alive_rad[1]
	var lv0: Array = live[0]; var lv1: Array = live[1]
	var lp0: PackedVector3Array = live_pos[0]; var lp1: PackedVector3Array = live_pos[1]
	max_radius = 0.0
	var max_speed2 := 0.0
	_cells_dirty = true
	_last_ships = ships
	var total_n := ships.size() + wreck.size()
	if not _batch_avoid_checked:
		_batch_avoid_checked = true
		_has_batch_avoid = OS.get_environment("FLIP_NO_NATIVE") != "1" and ClassDB.class_has_method(&"FleetBroadphase", &"batch_avoidance")
	var build_hash := not _has_batch_avoid
	_h_built = build_hash
	if build_hash:
		if total_n * 2 > _h_key.size():
			var capacity := nearest_po2(total_n * 2)
			_h_key.resize(capacity)
			_h_head.resize(capacity)
			_hash_mask = capacity - 1
		_h_key.fill(-1)
		_h_head.fill(-1)
	if _all_pos.size() < total_n:
		_h_next.resize(total_n)
		_all_pos.resize(total_n)
		_all_vel.resize(total_n)
		_all_rad.resize(total_n)
		_all_id.resize(total_n)
		_all_bid.resize(total_n)
	_all_cnt = 0

	# One pass fills both grids and the packed team snapshots. Hulls must
	# precede all fragments to preserve the query order and cell buckets.
	var num_ships := ships.size()
	_all_ship_n = num_ships
	_fr_pos.resize(0)
	_fr_vel.resize(0)
	var wreck_max := 0.0
	var use_pose_idx := false
	var pv_buf := PackedVector3Array()
	var has_pv_buf := false
	if num_ships > 0:
		var s0: Ship = ships[0]
		if s0.battle != null and s0.battle._batch != null and s0.battle._batch.fleet_pose_valid:
			pv_buf = s0.battle._batch.fetch_all_pos_vel(num_ships)
			has_pv_buf = pv_buf.size() == num_ships * 2
			if not has_pv_buf:
				s0.battle._batch.sync_all_sim_poses(ships)
			use_pose_idx = not build_hash
	_ai_sync_fused = false
	var defer_pv := use_pose_idx and has_pv_buf
	_all_pv_deferred = defer_pv
	if defer_pv:
		_deferred_pv_buf = pv_buf
	else:
		_deferred_pv_buf.resize(0)
	if not _idx_v2_checked:
		_idx_v2_checked = true
		_has_idx_v2 = OS.get_environment("FLIP_NO_NATIVE") != "1" \
			and ClassDB.class_exists(&"FleetBroadphase") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"index_rebuild_and_sync_ai") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"index_get_v3")
	if defer_pv and _has_idx_v2 and num_ships >= 16:
		var s0_b: Ship = ships[0]
		var b_node: Node = s0_b.battle
		var bid_cur := b_node.get_instance_id()
		var batch: FleetBatch = b_node._batch
		var need_init := _idx_nat_bid != bid_cur or _idx_nat_n != num_ships
		if need_init:
			var fac_a := PackedInt32Array(); fac_a.resize(num_ships)
			var rad_a := PackedFloat32Array(); rad_a.resize(num_ships)
			var stl_a := PackedFloat32Array(); stl_a.resize(num_ships)
			var hid_a := PackedInt32Array(); hid_a.resize(num_ships)
			for i in num_ships:
				var os: Ship = ships[i]
				fac_a[i] = os.faction_id
				rad_a[i] = os.radius
				stl_a[i] = os.stealth_range
				hid_a[i] = 1 if os.hidden else 0
			var ri_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"index_init_fleet", fac_a, rad_a, stl_a, hid_a)
			if ri_v is PackedInt32Array and (ri_v as PackedInt32Array).size() == 1 and (ri_v as PackedInt32Array)[0] == num_ships:
				_idx_nat_bid = bid_cur
				_idx_nat_n = num_ships
				_idx_sh_fl.resize(num_ships); _idx_sh_rad.resize(num_ships)
				_idx_rev_u.resize(num_ships); _idx_rail_mz.resize(num_ships)
				_idx_ai_cond.resize(num_ships); _idx_ai_pdc.resize(num_ships)
		if _idx_nat_bid == bid_cur and _idx_nat_n == num_ships:
			var do_sync_ai: bool = batch != null and batch.ai_fleet_ready
			_idx_hsz_i.resize(0); _idx_hsz_v.resize(0)
			for i in num_ships:
				var o: Ship = ships[i]
				var p := pv_buf[i]
				var velocity := pv_buf[num_ships + i]
				o.sim_pos = p
				o.velocity = velocity
				o._sim_synced = true
				var radius := o.radius
				_all_rad[i] = radius
				_all_bid[i] = o.battle_idx + 1 if o.battle_idx >= 0 else 0
				_idx_sh_rad[i] = radius
				var fl := (1 if o.alive else 0) | (2 if o.derelict else 0)
				_idx_sh_fl[i] = fl
				_idx_rev_u[i] = o.revealed_until
				if fl == 1:
					if o.faction_id == 0:
						al0.append(o); lv0.append(o)
					else:
						al1.append(o); lv1.append(o)
					if not o.railguns.is_empty():
						var wv := o._wpn_eff_ver ^ (o._mod_detach_ver << 12)
						if o._idx_mz_ver != wv:
							o._idx_mz_ver = wv
							var top := o.ai.fastest_mount if o.ai != null else null
							var mz_v := 0.0
							if top != null and top.module.functional():
								mz_v = maxf(top.muzzle_speed, 9500.0)
							else:
								for r in o.railguns:
									if r.module.functional():
										mz_v = maxf(mz_v, maxf(r.muzzle_speed, 9500.0))
							o._idx_mz_cached = mz_v
						_idx_rail_mz[i] = o._idx_mz_cached
					else:
						_idx_rail_mz[i] = 0.0
				elif (fl & 1) != 0:
					if o.faction_id == 0: al0.append(o)
					else: al1.append(o)
					_idx_rail_mz[i] = 0.0
				else:
					_idx_rail_mz[i] = 0.0
				if do_sync_ai:
					_idx_ai_cond[i] = o._condition
					var intact_bus := o.structure == null or o.structure.attached == o._full_mask
					_idx_ai_pdc[i] = 0 if intact_bus else o.cached_pdc_count()
					if not intact_bus:
						_idx_hsz_i.append(i)
						_idx_hsz_v.append(o.hull_bounds.size)
			_all_cnt = num_ships
			for wi in wreck.size():
				var fr := wreck[wi]
				if not fr.alive or fr.hull_boxes.is_empty():
					continue
				var fp := fr.position
				var fv := fr.velocity
				var frad := fr.radius
				wreck_max = maxf(wreck_max, frad)
				_fr_pos.append(fp)
				_fr_vel.append(fv)
				var ai_k := _all_cnt
				_all_cnt += 1
				_all_pos[ai_k] = fp
				_all_vel[ai_k] = fv
				_all_rad[ai_k] = frad
				_all_bid[ai_k] = (fr.parent.battle_idx + 1) if (fr.parent != null and fr.parent.battle_idx >= 0) else 0
			if do_sync_ai:
				batch.pack_dirty_ai_orders()
			var r_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"index_rebuild_and_sync_ai",
				now, 1 if do_sync_ai else 0, _idx_sh_fl, _idx_sh_rad, _idx_rev_u, _idx_rail_mz,
				_idx_ai_cond, _idx_ai_pdc, _idx_hsz_i, _idx_hsz_v,
				batch._ai_o_b if do_sync_ai else PackedInt32Array(),
				batch._ai_o_i if do_sync_ai else PackedInt32Array(),
				batch._ai_o_v if do_sync_ai else _EMPTY_V3,
				batch._ai_o_f if do_sync_ai else PackedFloat32Array())
			if r_v is PackedFloat32Array and (r_v as PackedFloat32Array).size() == 3:
				var rh: PackedFloat32Array = r_v
				max_radius = rh[0]
				max_speed = rh[1]
				_avoid_rad = maxf(max_radius, wreck_max)
				_ai_sync_fused = do_sync_ai
				_stealth_tick += 1
				if int(rh[2]) > 0:
					var hflips: PackedInt32Array = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_i32", 4)
					for hk in hflips.size():
						var hv := hflips[hk]
						var hsi := hv >> 1
						var hsh: Ship = ships[hsi]
						hsh.hidden = (hv & 1) != 0
						RenderLod.mark_ship_dirty(hsh)
						batch.mark_torp_ship_dirty(hsh)
				alive_pos[0] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 0)
				alive_pos[1] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 1)
				live_pos[0] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 2)
				live_pos[1] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 3)
				seen_pos[0] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 4)
				seen_pos[1] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 5)
				seen_vel[0] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 6)
				seen_vel[1] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 7)
				rail_pos[0] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 8)
				rail_pos[1] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_v3", 9)
				alive_rad[0] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_f32", 0)
				alive_rad[1] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_f32", 1)
				seen_rad[0] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_f32", 2)
				seen_rad[1] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_f32", 3)
				rail_muzzle[0] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_f32", 4)
				rail_muzzle[1] = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_f32", 5)
				var sb0_n: PackedInt32Array = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_i32", 0)
				var sb1_n: PackedInt32Array = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_i32", 1)
				var rb0_n: PackedInt32Array = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_i32", 2)
				var rb1_n: PackedInt32Array = ClassDB.class_call_static(&"FleetBroadphase", &"index_get_i32", 3)
				seen_bidx[0] = sb0_n; seen_bidx[1] = sb1_n
				rail_bidx[0] = rb0_n; rail_bidx[1] = rb1_n
				if sb0_n.size() == lv0.size():
					seen[0] = lv0.duplicate()
				else:
					var sf0: Array = seen[0]
					for sk in sb0_n.size(): sf0.append(ships[sb0_n[sk]])
				if sb1_n.size() == lv1.size():
					seen[1] = lv1.duplicate()
				else:
					var sf1: Array = seen[1]
					for sk in sb1_n.size(): sf1.append(ships[sb1_n[sk]])
				var rf0: Array = rail_ships[0]
				for rk in rb0_n.size(): rf0.append(ships[rb0_n[rk]])
				var rf1: Array = rail_ships[1]
				for rk in rb1_n.size(): rf1.append(ships[rb1_n[rk]])
				if s0_b.battle != null and s0_b.battle.projectiles != null:
					motion_time = _last_tick
					_last_tick = now
					_pack_motions(s0_b.battle.projectiles)
				else:
					motion_dir.clear()
				return
			# Fall back to legacy pass if native call failed
			al0.clear(); al1.clear(); lv0.clear(); lv1.clear()
			_all_cnt = 0; _fr_pos.resize(0); _fr_vel.resize(0); wreck_max = 0.0
	var has_st0 := false
	var has_st1 := false
	for i in total_n:
		var o: Ship = null
		var p: Vector3
		var velocity: Vector3
		var radius: float
		var id := 0
		var bid := 0
		if i < num_ships:
			o = ships[i]
			if build_hash:
				id = o.get_instance_id()
			bid = o.battle_idx + 1 if o.battle_idx >= 0 else 0
			if has_pv_buf:
				p = pv_buf[i]
				velocity = pv_buf[num_ships + i]
				o.sim_pos = p
				o.velocity = velocity
				o._sim_synced = true
			elif o._sim_synced:
				p = o.sim_pos
				velocity = o.velocity
			else:
				p = o.position
				var b := o.basis
				o.sim_pos = p
				o.sim_basis = b
				o.sim_inv_basis = b.transposed()
				velocity = o.velocity
			radius = o.radius
			# Pack live and alive snapshots in fleet order on this pass.
			if o.alive:
				if o.faction_id == 0:
					al0.append(o)
					ap0[al_n0] = p
					ar0[al_n0] = radius
					al_n0 += 1
					if not o.derelict:
						lv0.append(o)
						lp0[lv_n0] = p
						lv_n0 += 1
						if o.stealth_range > 0.0:
							has_st0 = true
				else:
					al1.append(o)
					ap1[al_n1] = p
					ar1[al_n1] = radius
					al_n1 += 1
					if not o.derelict:
						lv1.append(o)
						lp1[lv_n1] = p
						lv_n1 += 1
						if o.stealth_range > 0.0:
							has_st1 = true
			max_radius = maxf(max_radius, radius)
			max_speed2 = maxf(max_speed2, velocity.length_squared())
		else:
			var fr := wreck[i - num_ships]
			if not fr.alive or fr.hull_boxes.is_empty():
				continue
			p = fr.position
			velocity = fr.velocity
			radius = fr.radius
			wreck_max = maxf(wreck_max, radius)
			# While the piece still overlaps its source, only that ship ignores it.
			if build_hash:
				id = fr.parent.get_instance_id() if fr.parent != null else 0
			bid = (fr.parent.battle_idx + 1) if (fr.parent != null and fr.parent.battle_idx >= 0) else 0
			if use_pose_idx:
				_fr_pos.append(p)
				_fr_vel.append(velocity)

		var ai := _all_cnt
		_all_cnt += 1
		if not defer_pv or i >= num_ships:
			_all_pos[ai] = p
			_all_vel[ai] = velocity
		_all_rad[ai] = radius
		if build_hash:
			_all_id[ai] = id
			var cx := floori(p.x * INV_CELL)
			var cy := floori(p.y * INV_CELL)
			var cz := floori(p.z * INV_CELL)
			var key := ((cx + CELL_BIAS) << 40) | ((cy + CELL_BIAS) << 20) | (cz + CELL_BIAS)
			var h := ((cx * 73856093) ^ (cy * 19349663) ^ (cz * 83492791)) & _hash_mask
			while _h_key[h] != -1 and _h_key[h] != key:
				h = (h + 1) & _hash_mask
			if _h_key[h] == -1:
				_h_key[h] = key
			_h_next[ai] = _h_head[h]
			_h_head[h] = ai
		_all_bid[ai] = bid

	ap0.resize(al_n0); ar0.resize(al_n0); lp0.resize(lv_n0)
	ap1.resize(al_n1); ar1.resize(al_n1); lp1.resize(lv_n1)
	max_speed = sqrt(max_speed2)
	_avoid_rad = maxf(max_radius, wreck_max)

	var use_nat_stealth: bool = OS.get_environment("FLIP_NO_NATIVE") != "1" \
		and ClassDB.class_exists(&"FleetBroadphase") and ClassDB.class_has_method(&"FleetBroadphase", &"index_stealth_detect")
	_stealth_tick += 1
	var st_t := _stealth_tick
	for f in 2:
		var lf: Array = live[f]
		var lp := live_pos[f]
		var sf: Array = seen[f]
		var rf: Array = rail_ships[f]
		var enemy_lp: PackedVector3Array = live_pos[1 - f]
		var sp: PackedVector3Array = seen_pos[f]
		var sv: PackedVector3Array = seen_vel[f]
		var sr: PackedFloat32Array = seen_rad[f]
		var sb: PackedInt32Array = seen_bidx[f]
		var rp: PackedVector3Array = rail_pos[f]
		var rb: PackedInt32Array = rail_bidx[f]
		var rm: PackedFloat32Array = rail_muzzle[f]
		var ln := lf.size()
		sp.resize(ln)
		sv.resize(ln)
		sr.resize(ln)
		sb.resize(ln)
		rp.resize(ln)
		rb.resize(ln)
		rm.resize(ln)
		var f_has_st := has_st0 if f == 0 else has_st1
		var st_seen := PackedInt32Array()
		if f_has_st and use_nat_stealth and ln >= 16 and not enemy_lp.is_empty():
			var st_ranges := PackedFloat32Array(); st_ranges.resize(ln)
			var any_st := false
			for i in ln:
				var o: Ship = lf[i]
				if o.stealth_range > 0.0 and now >= o.revealed_until:
					st_ranges[i] = o.stealth_range
					any_st = true
				else:
					st_ranges[i] = 0.0
			if any_st:
				var res_st: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"index_stealth_detect",
					lp, st_ranges, enemy_lp)
				if res_st is PackedInt32Array and (res_st as PackedInt32Array).size() == ln:
					st_seen = res_st
		var has_st_nat := st_seen.size() == ln
		var sn := 0
		var rn := 0
		for i in ln:
			var o: Ship = lf[i]
			var op := lp[i]
			var prev_hid := o.hidden
			if f_has_st and o.stealth_range > 0.0:
				if now < o.revealed_until:
					o.hidden = false
				elif has_st_nat:
					o.hidden = st_seen[i] == 0
				elif st_t == 1 or ((st_t + i) & 3) == 0 or ln < 60:
					o.hidden = not _enemy_near_pos(op, o.stealth_range, enemy_lp)
			else:
				o.hidden = false
			if o.hidden != prev_hid:
				RenderLod.mark_ship_dirty(o)
				if o.battle != null and o.battle._batch != null:
					o.battle._batch.mark_torp_ship_dirty(o)
			if not o.hidden:
				sf.append(o)
				sp[sn] = op
				sv[sn] = o.velocity
				sr[sn] = o.radius
				sb[sn] = o.battle_idx
				sn += 1
				if not o.railguns.is_empty():
					var mz: float
					var wv := o._wpn_eff_ver ^ (o._mod_detach_ver << 12)
					if o._idx_mz_ver == wv:
						mz = o._idx_mz_cached
					else:
						o._idx_mz_ver = wv
						var top := o.ai.fastest_mount if o.ai != null else null
						mz = 0.0
						if top != null and top.module.functional():
							mz = maxf(top.muzzle_speed, 9500.0)
						else:
							for r in o.railguns:
								if r.module.functional():
									mz = maxf(mz, maxf(r.muzzle_speed, 9500.0))
						o._idx_mz_cached = mz
					if mz > 0.0:
						rf.append(o)
						rp[rn] = op
						rb[rn] = o.battle_idx
						rm[rn] = mz
						rn += 1
		sp.resize(sn)
		sv.resize(sn)
		sr.resize(sn)
		sb.resize(sn)
		rp.resize(rn)
		rb.resize(rn)
		rm.resize(rn)

	# Rebuild before the parallel pass. A stand-alone index without a
	# battle still supports all ordinary spatial queries.
	var first: Ship = ships[0] if not ships.is_empty() else null
	if first != null and first.battle != null and first.battle.projectiles != null:
		motion_time = _last_tick
		_last_tick = now
		_pack_motions(first.battle.projectiles)
	else:
		motion_dir.clear()


func _pack_motions(pm: ProjectileManager) -> void:
	if not _filter_motions_checked:
		_filter_motions_checked = true
		_has_filter_motions = ClassDB.class_has_method(&"FleetBroadphase", &"filter_motions")
	filter_motions = pm._native_scan and _has_filter_motions
	var vel := pm.rail_vel
	var fac := pm.rail_fac
	motion_dir.resize(vel.size())
	var team_0 := motion_ids[0]
	var team_1 := motion_ids[1]
	team_0.clear()
	team_1.clear()
	motion_slots.clear()
	motion_newest = 0
	motion_visible = 0
	if not filter_motions and vel.size() >= 12:
		# IDs increase in launch order. Guard against a fresh shot already
		# old enough to matter, even if physics time jumps between updates.
		var ids := pm.rail_uid
		var ages := pm.rail_age
		for k in ids.size():
			var uid := ids[k]
			motion_slots[uid] = k
			motion_newest = maxi(motion_newest, uid)
			if ages[k] >= MOTION_MIN_DELAY:
				motion_visible = maxi(motion_visible, uid)
	for k in vel.size():
		var v := vel[k]
		motion_dir[k] = v / maxf(v.length(), 1.0)
		if fac[k] != 0:
			team_0.append(k)
		if fac[k] != 1:
			team_1.append(k)


## Whether an enemy still in the fight is within `stealth_range` of `pos`.
static func _enemy_near_pos(pos: Vector3, stealth_range: float, enemy_positions: PackedVector3Array) -> bool:
	var r2 := stealth_range * stealth_range
	for i in enemy_positions.size():
		if enemy_positions[i].distance_squared_to(pos) < r2:
			return true
	return false


## Enemies of a faction still in the fight that it can see.
func enemies_of(faction_id: int) -> Array:
	return seen[1 - faction_id]


## Whether any visible enemy still in the fight (only railgun-armed ones if
## `railgun_armed`) is within `r` of `p`.
func enemy_within(faction_id: int, p: Vector3, r: float, railgun_armed := false) -> bool:
	var r2 := r * r
	var pts: PackedVector3Array = rail_pos[1 - faction_id] if railgun_armed else seen_pos[1 - faction_id]
	for i in pts.size():
		if pts[i].distance_squared_to(p) < r2:
			return true
	return false


func _materialize_all_pv() -> void:
	if not _all_pv_deferred:
		return
	_all_pv_deferred = false
	var ns := mini(_all_ship_n, _last_ships.size())
	if _deferred_pv_buf.size() >= ns * 2:
		var pv := _deferred_pv_buf
		for i in ns:
			_all_pos[i] = pv[i]
			_all_vel[i] = pv[ns + i]
		_deferred_pv_buf.resize(0)
	else:
		for i in ns:
			var os: Ship = _last_ships[i]
			if is_instance_valid(os):
				_all_pos[i] = os.sim_pos
				_all_vel[i] = os.velocity


func _ensure_cells() -> void:
	if not _cells_dirty:
		return
	_cells_dirty = false
	_cells.clear()
	for i in _cell_used:
		_cell_pool[i].clear()
	_cell_used = 0
	var ns := _last_ships.size()
	_materialize_all_pv()
	for i in ns:
		var o: Ship = _last_ships[i]
		var p := _all_pos[i]
		var cx := floori(p.x * INV_CELL)
		var cy := floori(p.y * INV_CELL)
		var cz := floori(p.z * INV_CELL)
		var key := ((cx + CELL_BIAS) << 40) | ((cy + CELL_BIAS) << 20) | (cz + CELL_BIAS)
		var bucket: Variant = _cells.get(key)
		if bucket == null:
			var bkt: Array
			if _cell_used < _cell_pool.size():
				bkt = _cell_pool[_cell_used]
			else:
				bkt = []
				_cell_pool.append(bkt)
			_cell_used += 1
			bkt.append(o)
			_cells[key] = bkt
		else:
			(bucket as Array).append(o)


## Hulls (including wrecks) whose position may lie within `r` of `p` (a superset: every
## ship in a grid cell the sphere touches). Callers do the exact test.
func near(p: Vector3, r: float) -> Array:
	_ensure_cells()
	var lx := floori((p.x - r) * INV_CELL)
	var ly := floori((p.y - r) * INV_CELL)
	var lz := floori((p.z - r) * INV_CELL)
	var hx := floori((p.x + r) * INV_CELL)
	var hy := floori((p.y + r) * INV_CELL)
	var hz := floori((p.z + r) * INV_CELL)
	if lx == hx and ly == hy and lz == hz:
		var one: Variant = _cells.get(_cell_key(lx, ly, lz))
		return one as Array if one != null else _EMPTY
	var out: Array = []
	for x in range(lx, hx + 1):
		var kx := (x + CELL_BIAS) << 40
		for y in range(ly, hy + 1):
			var kxy := kx | ((y + CELL_BIAS) << 20)
			for z in range(lz, hz + 1):
				var list: Variant = _cells.get(kxy | (z + CELL_BIAS))
				if list != null:
					out.append_array(list as Array)
	return out


## Zero-allocation version of near(): clears `out` and appends ships in all
## cells touched by the sphere `(p, r)`. Returns true if at least one ship was found.
func query_near(p: Vector3, r: float, out: Array) -> bool:
	_ensure_cells()
	var lx := floori((p.x - r) * INV_CELL)
	var ly := floori((p.y - r) * INV_CELL)
	var lz := floori((p.z - r) * INV_CELL)
	var hx := floori((p.x + r) * INV_CELL)
	var hy := floori((p.y + r) * INV_CELL)
	var hz := floori((p.z + r) * INV_CELL)
	if lx == hx and ly == hy and lz == hz:
		var one: Variant = _cells.get(_cell_key(lx, ly, lz))
		if one == null:
			return false
		out.clear()
		out.append_array(one as Array)
		return true
	var found := false
	for x in range(lx, hx + 1):
		var kx := (x + CELL_BIAS) << 40
		for y in range(ly, hy + 1):
			var kxy := kx | ((y + CELL_BIAS) << 20)
			for z in range(lz, hz + 1):
				var list: Variant = _cells.get(kxy | (z + CELL_BIAS))
				if list != null:
					if not found:
						out.clear()
						found = true
					out.append_array(list as Array)
	return found


## Zero-allocation, lock-free collision-avoidance velocity nudge for `ship` (100% Packed*Array).
func avoidance_push(ship: Ship) -> Vector3:
	if not _h_built:
		return Vector3.ZERO
	var pos := ship.sim_pos
	var vel := ship.velocity
	var sr := ship.radius
	var sid := ship.get_instance_id()
	var r := sr + _avoid_rad + 450.0
	var lx := floori((pos.x - r) * INV_CELL)
	var ly := floori((pos.y - r) * INV_CELL)
	var lz := floori((pos.z - r) * INV_CELL)
	var hx := floori((pos.x + r) * INV_CELL)
	var hy := floori((pos.y + r) * INV_CELL)
	var hz := floori((pos.z + r) * INV_CELL)
	var push := Vector3.ZERO
	var h_key := _h_key
	var h_head := _h_head
	var h_next := _h_next
	var all_pos := _all_pos
	var all_vel := _all_vel
	var all_rad := _all_rad
	var all_id := _all_id
	for x in range(lx, hx + 1):
		var kx := (x + CELL_BIAS) << 40
		var hx_c := x * 73856093
		for y in range(ly, hy + 1):
			var kxy := kx | ((y + CELL_BIAS) << 20)
			var hxy := hx_c ^ (y * 19349663)
			for z in range(lz, hz + 1):
				var ckey := kxy | (z + CELL_BIAS)
				var h := (hxy ^ (z * 83492791)) & _hash_mask
				while h_key[h] != -1 and h_key[h] != ckey:
					h = (h + 1) & _hash_mask
				if h_key[h] != ckey:
					continue
				var ai := h_head[h]
				while ai >= 0:
					if all_id[ai] != sid:
						var rel := pos - all_pos[ai]
						var min_d := sr + all_rad[ai] + 420.0
						var d2 := rel.length_squared()
						if d2 < min_d * min_d and d2 > 0.01:
							var d := sqrt(d2)
							var n := rel / d
							var closing := -(vel - all_vel[ai]).dot(n)
							push += n * ((min_d - d) * 0.14 + maxf(closing, 0.0) * 1.15)
					ai = h_next[ai]
	return push


var _stride_id := PackedInt32Array([-999999, 0, 1])
var _stride_dt := PackedFloat32Array([0.0])

## Zero-GDScript-loop C++ stride collision avoidance for large fleets (uses cached
## spatial hash & persistent g_pilot_cache/g_pilot_avoid directly in native memory).
func batch_avoidance_stride(parity: int, stride: int, dt: float) -> bool:
	if not _batch_avoid_checked:
		_batch_avoid_checked = true
		_has_batch_avoid = OS.get_environment("FLIP_NO_NATIVE") != "1" and ClassDB.class_has_method(&"FleetBroadphase", &"batch_avoidance")
	if not _has_batch_avoid or _all_cnt == 0:
		return false
	var m := _all_cnt
	var ar := _all_rad if _all_rad.size() == m else _all_rad.slice(0, m)
	var ab := _all_bid if _all_bid.size() == m else _all_bid.slice(0, m)
	_stride_id[0] = -999999
	_stride_id[1] = parity
	_stride_id[2] = stride
	_stride_dt[0] = dt
	ClassDB.class_call_static(&"FleetBroadphase", &"batch_avoidance",
		_fr_pos, _fr_vel, ar, ab, _avoid_rad, _EMPTY_V3, _EMPTY_V3, _stride_dt, _stride_id)
	return true


## Batch-computes collision avoidance for all ships in `ai_list` whose avoid timer
## expires this tick, using the native C++/WASM spatial hash kernel in 1 call.
func batch_avoidance_push(ai_list: Array[Ship], dt: float) -> bool:
	if not _batch_avoid_checked:
		_batch_avoid_checked = true
		_has_batch_avoid = OS.get_environment("FLIP_NO_NATIVE") != "1" and ClassDB.class_has_method(&"FleetBroadphase", &"batch_avoidance")
	if not _has_batch_avoid or _all_cnt == 0:
		return false
	_q_ai.clear()
	for s in ai_list:
		var ai: ShipAI = s.ai
		ai._avoid_timer -= dt
		if ai._avoid_timer <= 0.0 or ai._cached_avoid != Vector3.ZERO:
			ai._avoid_timer = ShipAI.AVOID_PERIOD
			_q_ai.append(ai)
		ai._avoid_batch_done = true
	var qn := _q_ai.size()
	if qn == 0:
		return true
	var b0: Node = _q_ai[0].ship.battle
	var use_pose: bool = b0 != null and b0._batch != null and b0._batch.fleet_pose_valid and _all_ship_n == b0.ships.size() and (_all_ship_n + _fr_pos.size() == _all_cnt)
	_q_rad.resize(qn)
	_q_bid.resize(qn)
	if use_pose:
		for i in qn:
			var s: Ship = _q_ai[i].ship
			_q_rad[i] = s.radius
			_q_bid[i] = s.battle_idx + 1
	else:
		_q_pos.resize(qn)
		_q_vel.resize(qn)
		for i in qn:
			var s: Ship = _q_ai[i].ship
			_q_pos[i] = s.sim_pos
			_q_vel[i] = s.velocity
			_q_rad[i] = s.radius
			_q_bid[i] = s.battle_idx + 1
	var m := _all_cnt
	if not use_pose:
		_materialize_all_pv()
	var ap: PackedVector3Array = _fr_pos if use_pose else (_all_pos if _all_pos.size() == m else _all_pos.slice(0, m))
	var av: PackedVector3Array = _fr_vel if use_pose else (_all_vel if _all_vel.size() == m else _all_vel.slice(0, m))
	var ar := _all_rad if _all_rad.size() == m else _all_rad.slice(0, m)
	var ab := _all_bid if _all_bid.size() == m else _all_bid.slice(0, m)
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_avoidance",
		ap, av, ar, ab, _avoid_rad, _EMPTY_V3 if use_pose else _q_pos, _EMPTY_V3 if use_pose else _q_vel, _q_rad, _q_bid)
	if res is PackedVector3Array and res.size() == qn:
		for i in qn:
			_q_ai[i]._cached_avoid = res[i]
		_q_ai.clear()
		return true
	for ai in _q_ai:
		ai._avoid_batch_done = false
	_q_ai.clear()
	return false
