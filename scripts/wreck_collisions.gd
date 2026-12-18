class_name WreckCollisions
## Ships running into wreckage (Effects.fragments): box-vs-box contact
## between the ship's hull boxes and the piece's, pushed apart and bounced
## off each other by mass, the ship taking damage from the energy of a hard
## impact. Run on the authoritative side once ships and wreckage have moved
## (Battle._physics_process).

const RESTITUTION := 0.25
const DMG_PER_MJ := 2.0          # hull damage per MJ the collision absorbs
const DMG_MAX := 2500.0
const HARM_SPEED := 2.0          # closing speed (m/s) below which a bump does no harm
const MAX_PUSH := 1.5            # most a contact separates the bodies in one tick (m): no popping

const FRAG_CELL := 400.0
static var _cands: Array = []
static var _frag_grid: Dictionary = {}   # Vector3i -> Array[int] (indices into frag_copy)
static var _seen_pairs: Dictionary = {}  # int pair key -> true (dedup across cell boundaries)
static var _native_checked := false
static var _native_ok := false
static var _sh_rad := PackedFloat32Array()
static var _sh_bmin := PackedVector3Array()
static var _sh_bmax := PackedVector3Array()
static var _sh_bver := PackedInt32Array()
static var _fr_pos := PackedVector3Array()
static var _fr_bx := PackedVector3Array()
static var _fr_by := PackedVector3Array()
static var _fr_bz := PackedVector3Array()
static var _fr_rad := PackedFloat32Array()
static var _fr_bmin := PackedVector3Array()
static var _fr_bmax := PackedVector3Array()
static var _fr_boff := PackedInt32Array()
static var _fr_bcnt := PackedInt32Array()
static var _fr_box_lo := PackedVector3Array()
static var _fr_box_hi := PackedVector3Array()
static var _fr_parent := PackedInt32Array()
static var _fr_origin := PackedInt32Array()
static var _fr_cache_ver := -1
static var _fr_cache_n := -1
static var _last_battle_id := -1
static var _last_any_box_ver := -1
static var _dirty_box_ships: Array[Ship] = []
static var _origin_map: Dictionary = {}
static var _tc_refs: Array = []
static var _tc_pos := PackedVector3Array()
static var _tc_bx := PackedVector3Array()
static var _tc_by := PackedVector3Array()
static var _tc_bz := PackedVector3Array()
static var _tc_lcen := PackedVector3Array()
static var _tc_hext := PackedVector3Array()
static var _tc_rad := PackedFloat32Array()
static var _tc_ps_a := PackedInt32Array()
static var _tc_ps_b := PackedInt32Array()
static var _tc_pf_a := PackedInt32Array()
static var _tc_pf_b := PackedInt32Array()
static var _frag_idx_map: Dictionary = {}
static var _native_tear_checked := false
static var _native_tear_ok := false


static func _has_native(battle: Node) -> bool:
	if not _native_checked or (not _native_ok and ClassDB.class_exists(&"FleetBroadphase")):
		_native_checked = true
		_native_ok = OS.get_environment("FLIP_NO_NATIVE") != "1" \
			and ClassDB.class_has_method(&"FleetBroadphase", &"batch_wreck_contacts")
	return _native_ok and battle._batch != null and battle._batch.pdc_fleet_ready


static func mark_ship_boxes_dirty(s: Ship) -> void:
	if _last_battle_id >= 0:
		_dirty_box_ships.append(s)


static func _sync_ship_boxes(battle: Node) -> void:
	var ships: Array[Ship] = battle.ships
	var ns := ships.size()
	var bid := battle.get_instance_id()
	var full_sync := false
	if bid != _last_battle_id:
		_last_battle_id = bid
		_last_any_box_ver = -1
		_sh_bver.clear()
		_dirty_box_ships.clear()
		_fr_cache_ver = -1
		_fr_cache_n = -1
		full_sync = true
	if _sh_rad.size() != ns or _sh_bver.size() != ns:
		_sh_rad.resize(ns); _sh_bmin.resize(ns); _sh_bmax.resize(ns)
		_sh_bver.resize(ns); _sh_bver.fill(-1)
		_last_any_box_ver = -1
		_dirty_box_ships.clear()
		full_sync = true
	if Ship._any_box_ver == _last_any_box_ver:
		return
	_last_any_box_ver = Ship._any_box_ver
	if full_sync:
		for si in ns:
			var o := ships[si]
			if o._boxes_ver != _sh_bver[si]:
				_sh_bver[si] = o._boxes_ver
				_sh_rad[si] = o.radius
				_sh_bmin[si] = o.hull_bounds.position
				_sh_bmax[si] = o.hull_bounds.end
	else:
		for o in _dirty_box_ships:
			if not is_instance_valid(o):
				continue
			var si := o.battle_idx
			if si >= 0 and si < ns and o._boxes_ver != _sh_bver[si]:
				_sh_bver[si] = o._boxes_ver
				_sh_rad[si] = o.radius
				_sh_bmin[si] = o.hull_bounds.position
				_sh_bmax[si] = o.hull_bounds.end
		_dirty_box_ships.clear()


## Resolves this tick's contacts. `dt`: the tick, for how far ships can have
## moved since the ship index was built.
static func resolve(battle: Node, dt: float) -> void:
	var effects: Node = battle.effects
	var frags: Array = effects.fragments
	var has_frags := not frags.is_empty()
	var has_tcs := int(effects._tear_free_count) > 0
	if not has_frags and not has_tcs:
		return
	var index: ShipIndex = battle.index
	var pad := index.max_radius + index.max_speed * dt
	# 1. Ship vs ShipFragment & 2. ShipFragment vs ShipFragment.
	var frag_copy: Array = []
	var built_frag_grid := false
	if has_frags:
		var nf := frags.size()
		var used_native := false
		if _has_native(battle):
			_sync_ship_boxes(battle)
			var ships: Array[Ship] = battle.ships
			var ns := ships.size()
			var fb_batch: FleetBatch = battle._batch
			# Fragment boxes & local bounds are immutable per fragment: rebuild only when fragments_ver changes!
			var fver: int = effects.fragments_ver
			var rebuild_fbox := fver != _fr_cache_ver or nf != _fr_cache_n
			if rebuild_fbox:
				_fr_cache_ver = fver
				_fr_cache_n = nf
				_fr_pos.resize(nf); _fr_bx.resize(nf); _fr_by.resize(nf); _fr_bz.resize(nf)
				_fr_rad.resize(nf); _fr_bmin.resize(nf); _fr_bmax.resize(nf)
				_fr_boff.resize(nf); _fr_bcnt.resize(nf); _fr_parent.resize(nf); _fr_origin.resize(nf)
				var tot_fb := 0
				for fi in nf:
					var fr: ShipFragment = frags[fi]
					if fr.alive and not fr.hull_boxes.is_empty():
						tot_fb += fr.hull_boxes.size()
				_fr_box_lo.resize(tot_fb)
				_fr_box_hi.resize(tot_fb)
				var bo := 0
				for fi in nf:
					var fr: ShipFragment = frags[fi]
					if not fr.alive or fr.hull_boxes.is_empty():
						_fr_bcnt[fi] = 0; _fr_boff[fi] = bo
						continue
					_fr_rad[fi] = fr.radius
					_fr_bmin[fi] = fr.hull_bounds.position
					_fr_bmax[fi] = fr.hull_bounds.end
					_fr_boff[fi] = bo
					var fbs := fr.hull_boxes
					var fbc := fbs.size()
					_fr_bcnt[fi] = fbc
					for bi in fbc:
						var bx: AABB = fbs[bi]
						_fr_box_lo[bo + bi] = bx.position
						_fr_box_hi[bo + bi] = bx.end
					bo += fbc
			_origin_map.clear()
			var next_og := 1
			for fi in nf:
				var fr: ShipFragment = frags[fi]
				if not fr.alive or fr.hull_boxes.is_empty():
					_fr_bcnt[fi] = 0; _fr_parent[fi] = -1; _fr_origin[fi] = 0
					continue
				_fr_pos[fi] = fr.position
				var fb := fr.basis
				_fr_bx[fi] = fb.x; _fr_by[fi] = fb.y; _fr_bz[fi] = fb.z
				_fr_parent[fi] = fr.parent.battle_idx if (fr.parent != null and fr.parent.battle_idx >= 0) else -1
				if fr.sibling_ignore.is_empty() or fr.origin_ship_id == 0:
					_fr_origin[fi] = 0
				else:
					var oid := fr.origin_ship_id
					var og: int = _origin_map.get(oid, 0)
					if og == 0:
						og = next_og
						next_og += 1
						_origin_map[oid] = og
					_fr_origin[fi] = og
			var use_pose := fb_batch.fleet_pose_valid
			var empty_v3 := FleetBatch._EMPTY_V3
			if not use_pose:
				if fb_batch._pf_bx.size() != ns:
					fb_batch._pf_bx.resize(ns); fb_batch._pf_by.resize(ns); fb_batch._pf_bz.resize(ns)
				for si in ns:
					var sb := ships[si].sim_basis
					fb_batch._pf_bx[si] = sb.x; fb_batch._pf_by[si] = sb.y; fb_batch._pf_bz[si] = sb.z
			var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_wreck_contacts",
				empty_v3 if use_pose else battle.sh_pos,
				empty_v3 if use_pose else fb_batch._pf_bx,
				empty_v3 if use_pose else fb_batch._pf_by,
				empty_v3 if use_pose else fb_batch._pf_bz,
				_sh_rad, _sh_bmin, _sh_bmax,
				_fr_pos, _fr_bx, _fr_by, _fr_bz, _fr_rad, _fr_bmin, _fr_bmax,
				_fr_boff, _fr_bcnt, _fr_box_lo, _fr_box_hi, _fr_parent, _fr_origin)
			if res is PackedFloat32Array:
				used_native = true
				var out: PackedFloat32Array = res
				var ne := out.size() / 10
				if ne > 0:
					for k in ne:
						var off := k * 10
						var kind := int(out[off])
						var ia := int(out[off + 1])
						var ib := int(out[off + 2])
						if kind == 1:
							var fr: ShipFragment = frags[ib] if frag_copy.is_empty() else frag_copy[ib]
							if fr.parent == ships[ia]:
								fr.parent = null
						elif kind == 3:
							var fa: ShipFragment = frags[ia] if frag_copy.is_empty() else frag_copy[ia]
							var fb: ShipFragment = frags[ib] if frag_copy.is_empty() else frag_copy[ib]
							fa.sibling_ignore.erase(fb.get_instance_id())
							fb.sibling_ignore.erase(fa.get_instance_id())
						elif kind == 0:
							if frag_copy.is_empty():
								frag_copy = frags.duplicate()
							var o := ships[ia]
							var fr: ShipFragment = frag_copy[ib]
							if fr.alive and o != fr.parent:
								_respond(battle, o, fr, {
									"n": Vector3(out[off + 3], out[off + 4], out[off + 5]),
									"p": Vector3(out[off + 6], out[off + 7], out[off + 8]),
									"depth": out[off + 9],
								})
						elif kind == 2:
							if frag_copy.is_empty():
								frag_copy = frags.duplicate()
							var fa: ShipFragment = frag_copy[ia]
							var fb: ShipFragment = frag_copy[ib]
							if fa.alive and fb.alive and not fa.sibling_ignore.has(fb.get_instance_id()):
								_respond_frags(battle, fa, fb, {
									"n": Vector3(out[off + 3], out[off + 4], out[off + 5]),
									"p": Vector3(out[off + 6], out[off + 7], out[off + 8]),
									"depth": out[off + 9],
								})
		if not used_native:
			frag_copy = frags.duplicate()
			for fr: ShipFragment in frag_copy:
				if not fr.alive or fr.hull_boxes.is_empty():
					continue
				var center := fr.position
				var radius := fr.radius
				if not index.query_near(center, radius + pad, _cands):
					continue
				for s in _cands:
					var o: Ship = s
					var reach := o.radius + radius
					if o.sim_pos.distance_squared_to(center) > reach * reach:
						continue
					var c := _contact(o, fr)
					if o == fr.parent:
						if c.is_empty():
							fr.parent = null
						continue
					if not c.is_empty():
						_respond(battle, o, fr, c)
						if not fr.alive:
							break
						center = fr.position
						radius = fr.radius
			_frag_grid.clear()
			_seen_pairs.clear()
			built_frag_grid = true
			var inv_fc := 1.0 / FRAG_CELL
			for i in nf:
				var fi: ShipFragment = frag_copy[i]
				if not fi.alive or fi.hull_boxes.is_empty():
					continue
				var fp := fi.position
				var frad := fi.radius + 35.0
				var lo := Vector3i(floori((fp.x - frad) * inv_fc), floori((fp.y - frad) * inv_fc), floori((fp.z - frad) * inv_fc))
				var hi := Vector3i(floori((fp.x + frad) * inv_fc), floori((fp.y + frad) * inv_fc), floori((fp.z + frad) * inv_fc))
				for cx in range(lo.x, hi.x + 1):
					for cy in range(lo.y, hi.y + 1):
						for cz in range(lo.z, hi.z + 1):
							var key := Vector3i(cx, cy, cz)
							var bkt: Variant = _frag_grid.get(key)
							if bkt == null:
								_frag_grid[key] = [i]
							else:
								(bkt as Array).append(i)
			for bkt_v in _frag_grid.values():
				var bkt: Array = bkt_v
				var bn := bkt.size()
				if bn < 2:
					continue
				for bi in bn:
					var i: int = bkt[bi]
					var fa: ShipFragment = frag_copy[i]
					if not fa.alive or fa.hull_boxes.is_empty():
						continue
					var fa_id := fa.get_instance_id()
					for bj in range(bi + 1, bn):
						var j: int = bkt[bj]
						var pkey := (i << 16) | j if i < j else (j << 16) | i
						if _seen_pairs.has(pkey):
							continue
						_seen_pairs[pkey] = true
						var fb: ShipFragment = frag_copy[j]
						if not fb.alive or fb.hull_boxes.is_empty():
							continue
						var reach := fa.radius + fb.radius
						if fa.position.distance_squared_to(fb.position) > reach * reach:
							if fa.sibling_ignore.has(fb.get_instance_id()):
								fa.sibling_ignore.erase(fb.get_instance_id())
								fb.sibling_ignore.erase(fa_id)
							continue
						var cf := _contact_frags(fa, fb)
						var fb_id := fb.get_instance_id()
						if fa.sibling_ignore.has(fb_id):
							if cf.is_empty():
								fa.sibling_ignore.erase(fb_id)
								fb.sibling_ignore.erase(fa_id)
							continue
						if not cf.is_empty():
							_respond_frags(battle, fa, fb, cf)
	# 3. Free-tumbling TearChunks (detached armor plating & seam tear-out plates)
	#    vs Ships and vs ShipFragments (native C++ OBB SAT when available).
	if has_tcs:
		var tcs: Array = effects._tear_chunks
		var used_nat_tear := false
		if _has_native(battle) and battle._batch.fleet_pose_valid:
			if not _native_tear_checked:
				_native_tear_checked = true
				_native_tear_ok = ClassDB.class_has_method(&"FleetBroadphase", &"batch_tear_contacts")
			if _native_tear_ok:
				_sync_ship_boxes(battle)
				var ships_t: Array[Ship] = battle.ships
				var nf_t := frags.size()
				if not has_frags:
					_fr_pos.resize(0); _fr_bx.resize(0); _fr_by.resize(0); _fr_bz.resize(0)
					_fr_rad.resize(0); _fr_bmin.resize(0); _fr_bmax.resize(0)
					_fr_boff.resize(0); _fr_bcnt.resize(0)
				_tc_refs.clear()
				var any_pfrag := false
				for tc in tcs:
					if tc.state == 1 and is_instance_valid(tc.root) and tc.age < tc.life:
						_tc_refs.append(tc)
						if tc.parent_frag != null or tc.parent_frag_b != null:
							any_pfrag = true
				var nt := _tc_refs.size()
				if nt > 0:
					if any_pfrag:
						_frag_idx_map.clear()
						for fi in nf_t:
							_frag_idx_map[frags[fi]] = fi
					_tc_pos.resize(nt); _tc_bx.resize(nt); _tc_by.resize(nt); _tc_bz.resize(nt)
					_tc_lcen.resize(nt); _tc_hext.resize(nt); _tc_rad.resize(nt)
					_tc_ps_a.resize(nt); _tc_ps_b.resize(nt); _tc_pf_a.resize(nt); _tc_pf_b.resize(nt)
					for ti in nt:
						var tc = _tc_refs[ti]
						var tp: Transform3D = tc.curr_pose
						_tc_pos[ti] = tp.origin
						_tc_bx[ti] = tp.basis.x; _tc_by[ti] = tp.basis.y; _tc_bz[ti] = tp.basis.z
						_tc_lcen[ti] = tc.local_center
						_tc_hext[ti] = tc.half_ext
						_tc_rad[ti] = tc.radius
						var psa_raw: Variant = tc.parent_ship
						var psb_raw: Variant = tc.parent_ship_b
						var psa: Ship = psa_raw if (psa_raw != null and is_instance_valid(psa_raw)) else null
						var psb: Ship = psb_raw if (psb_raw != null and is_instance_valid(psb_raw)) else null
						if psa == null: tc.parent_ship = null
						if psb == null: tc.parent_ship_b = null
						_tc_ps_a[ti] = psa.battle_idx if (psa != null and psa.battle_idx >= 0) else -1
						_tc_ps_b[ti] = psb.battle_idx if (psb != null and psb.battle_idx >= 0) else -1
						var pfa_raw: Variant = tc.parent_frag
						var pfb_raw: Variant = tc.parent_frag_b
						var pfa: ShipFragment = pfa_raw if (pfa_raw != null and is_instance_valid(pfa_raw)) else null
						var pfb: ShipFragment = pfb_raw if (pfb_raw != null and is_instance_valid(pfb_raw)) else null
						if pfa == null: tc.parent_frag = null
						if pfb == null: tc.parent_frag_b = null
						_tc_pf_a[ti] = int(_frag_idx_map.get(pfa, -1)) if pfa != null else -1
						_tc_pf_b[ti] = int(_frag_idx_map.get(pfb, -1)) if pfb != null else -1
					var res_t: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"batch_tear_contacts",
						_sh_rad, _sh_bmin, _sh_bmax,
						_fr_pos, _fr_bx, _fr_by, _fr_bz, _fr_rad, _fr_bmin, _fr_bmax,
						_fr_boff, _fr_bcnt, _fr_box_lo, _fr_box_hi,
						_tc_pos, _tc_bx, _tc_by, _tc_bz, _tc_lcen, _tc_hext, _tc_rad,
						_tc_ps_a, _tc_ps_b, _tc_pf_a, _tc_pf_b)
					if res_t is PackedFloat32Array:
						used_nat_tear = true
						var out_t: PackedFloat32Array = res_t
						var ne_t := out_t.size() / 10
						for k in ne_t:
							var off := k * 10
							var kind := int(out_t[off])
							var ti := int(out_t[off + 1])
							var oi := int(out_t[off + 2])
							var tc = _tc_refs[ti]
							if kind == 1:
								tc.parent_ship = null
							elif kind == 2:
								tc.parent_ship_b = null
							elif kind == 4:
								tc.parent_frag = null
							elif kind == 5:
								tc.parent_frag_b = null
							elif kind == 0:
								_respond_ship_tear_chunk(battle, ships_t[oi], tc, {
									"n": Vector3(out_t[off + 3], out_t[off + 4], out_t[off + 5]),
									"p": Vector3(out_t[off + 6], out_t[off + 7], out_t[off + 8]),
									"depth": out_t[off + 9],
								})
							elif kind == 3:
								var fr_t: ShipFragment = frags[oi] if frag_copy.is_empty() else frag_copy[oi]
								if fr_t.alive:
									_respond_frag_tear_chunk(battle, fr_t, tc, {
										"n": Vector3(out_t[off + 3], out_t[off + 4], out_t[off + 5]),
										"p": Vector3(out_t[off + 6], out_t[off + 7], out_t[off + 8]),
										"depth": out_t[off + 9],
									})
				else:
					used_nat_tear = true
		if not used_nat_tear:
			if has_frags and not built_frag_grid:
				if frag_copy.is_empty():
					frag_copy = frags.duplicate()
				_frag_grid.clear()
				var inv_fc_t := 1.0 / FRAG_CELL
				for i in frag_copy.size():
					var fi: ShipFragment = frag_copy[i]
					if not fi.alive or fi.hull_boxes.is_empty():
						continue
					var fp := fi.position
					var frad := fi.radius + 35.0
					var lo := Vector3i(floori((fp.x - frad) * inv_fc_t), floori((fp.y - frad) * inv_fc_t), floori((fp.z - frad) * inv_fc_t))
					var hi := Vector3i(floori((fp.x + frad) * inv_fc_t), floori((fp.y + frad) * inv_fc_t), floori((fp.z + frad) * inv_fc_t))
					for cx in range(lo.x, hi.x + 1):
						for cy in range(lo.y, hi.y + 1):
							for cz in range(lo.z, hi.z + 1):
								var key := Vector3i(cx, cy, cz)
								var bkt: Variant = _frag_grid.get(key)
								if bkt == null:
									_frag_grid[key] = [i]
								else:
									(bkt as Array).append(i)
			var inv_fc2 := 1.0 / FRAG_CELL
			for tc in tcs:
				if tc.state != 1 or not is_instance_valid(tc.root) or tc.age >= tc.life:
					continue
				var tc_pos: Vector3 = tc.curr_pose.origin
				var tc_rad: float = tc.radius
				if tc.parent_frag != null and (not is_instance_valid(tc.parent_frag) or not tc.parent_frag.alive or tc.parent_frag.position.distance_squared_to(tc_pos) > (tc.parent_frag.radius + tc_rad) * (tc.parent_frag.radius + tc_rad)):
					tc.parent_frag = null
				if tc.parent_frag_b != null and (not is_instance_valid(tc.parent_frag_b) or not tc.parent_frag_b.alive or tc.parent_frag_b.position.distance_squared_to(tc_pos) > (tc.parent_frag_b.radius + tc_rad) * (tc.parent_frag_b.radius + tc_rad)):
					tc.parent_frag_b = null
				if index.query_near(tc_pos, tc_rad + pad, _cands):
					for s in _cands:
						var o: Ship = s
						var reach := o.radius + tc_rad
						if o.sim_pos.distance_squared_to(tc_pos) > reach * reach:
							if o == tc.parent_ship:
								tc.parent_ship = null
							if o == tc.parent_ship_b:
								tc.parent_ship_b = null
							continue
						var ct := _contact_ship_tear_chunk(o, tc)
						if o == tc.parent_ship or o == tc.parent_ship_b:
							if ct.is_empty():
								if o == tc.parent_ship:
									tc.parent_ship = null
								if o == tc.parent_ship_b:
									tc.parent_ship_b = null
							continue
						if not ct.is_empty():
							_respond_ship_tear_chunk(battle, o, tc, ct)
							tc_pos = tc.curr_pose.origin
				if has_frags and not _frag_grid.is_empty():
					var fkey := Vector3i(floori(tc_pos.x * inv_fc2), floori(tc_pos.y * inv_fc2), floori(tc_pos.z * inv_fc2))
					var fbkt: Variant = _frag_grid.get(fkey)
					if fbkt != null:
						for fi_idx: int in fbkt:
							var fr: ShipFragment = frag_copy[fi_idx]
							if not fr.alive or fr.hull_boxes.is_empty():
								continue
							var reach_f := fr.radius + tc_rad
							if fr.position.distance_squared_to(tc_pos) > reach_f * reach_f:
								continue
							var cft := _contact_frag_tear_chunk(fr, tc)
							if fr == tc.parent_frag or fr == tc.parent_frag_b:
								if cft.is_empty():
									if fr == tc.parent_frag:
										tc.parent_frag = null
									if fr == tc.parent_frag_b:
										tc.parent_frag_b = null
								continue
							if not cft.is_empty():
								_respond_frag_tear_chunk(battle, fr, tc, cft)
								tc_pos = tc.curr_pose.origin
	_cands.clear()


## Deepest overlap between ship `o`'s hull boxes and piece `fr`'s, in ship
## space: {"n": normal from the ship into the piece, "depth", "p": contact
## point}; {} if they don't touch.
static func _contact(o: Ship, fr: ShipFragment) -> Dictionary:
	var ib := o.sim_inv_basis
	var rb := ib * fr.basis
	var fo := ib * (fr.position - o.sim_pos)
	var u: Array[Vector3] = [rb.x, rb.y, rb.z]
	# Every box pair in this contact has the same relative orientation.
	var axes: Array[Vector3] = []
	var best_depth := 0.0
	var best_n := Vector3.ZERO
	var best_fc := Vector3.ZERO
	var best_fe := Vector3.ZERO
	for fb in fr.hull_boxes:
		var fc := fo + rb * fb.get_center()
		var fe := fb.size * 0.5
		var reach := fe.length()
		if not o.hull_bounds.grow(reach).has_point(fc):
			continue
		for sb in o.hull_boxes:
			if not sb.grow(reach).has_point(fc):
				continue
			var r := _sat(sb.get_center(), sb.size * 0.5, fc, u, fe, axes)
			if r.w > best_depth:
				best_depth = r.w
				best_n = Vector3(r.x, r.y, r.z)
				best_fc = fc
				best_fe = fe
	if best_depth <= 0.0:
		return {}
	# Contact: the piece's corner deepest into the ship, backed out half the overlap.
	var p := best_fc
	for k in 3:
		p -= u[k] * best_fe[k] * signf(u[k].dot(best_n))
	return {"n": best_n, "depth": best_depth, "p": p + best_n * best_depth * 0.5}


## Separating-axis test of an axis-aligned box (centre `ac`, half-size `ae`)
## against an oriented one (centre `bc`, unit axes `u`, half-size `be`).
## Returns (normal from a to b, overlap) along the axis of least overlap, or
## w <= 0 if they are apart.
static func _sat(ac: Vector3, ae: Vector3, bc: Vector3, u: Array[Vector3], be: Vector3, axes: Array[Vector3]) -> Vector4:
	var d := bc - ac
	var best := INF
	var best_l := Vector3.ZERO
	if axes.is_empty():
		axes.append_array([Vector3.RIGHT, Vector3.UP, Vector3.BACK, u[0], u[1], u[2]])
		for i in 3:
			var e := axes[i]
			for k in 3:
				var cr := e.cross(u[k])
				if cr.length_squared() > 1e-8:
					axes.append(cr.normalized())
	for l in axes:
		var ra := ae.x * absf(l.x) + ae.y * absf(l.y) + ae.z * absf(l.z)
		var rb := be.x * absf(l.dot(u[0])) + be.y * absf(l.dot(u[1])) + be.z * absf(l.dot(u[2]))
		var dist := d.dot(l)
		var overlap := ra + rb - absf(dist)
		if overlap <= 0.0:
			return Vector4(0, 0, 0, -1.0)
		if overlap < best:
			best = overlap
			best_l = l if dist >= 0.0 else -l
	return Vector4(best_l.x, best_l.y, best_l.z, best)


## Pushes ship and piece apart, bounces them off each other and, past a
## walking-pace bump, damages the ship by the energy the impact absorbed.
static func _respond(battle: Node, o: Ship, fr: ShipFragment, c: Dictionary) -> void:
	if battle._batch != null and battle._batch.fleet_pose_valid:
		battle._batch.sync_ship_pose(o)
	var n: Vector3 = o.sim_basis * (c.n as Vector3)
	var p: Vector3 = o.sim_pos + o.sim_basis * (c.p as Vector3)
	var depth: float = minf(c.depth, MAX_PUSH)
	var ms := maxf(o.mass_of(o.structure.attached) - o.structure.lost_chunk_mass_attached(), 1.0)
	var mf := fr.mass_t
	var is_ := ms * o.length * o.length / 12.0
	# Out of each other, the lighter body moving further.
	var share := mf / (ms + mf)
	o.sim_pos -= n * depth * share
	o.position = o.sim_pos
	o._sim_synced = true
	fr.position += n * depth * (1.0 - share)
	var rs := p - o.sim_pos
	var rf := p - fr.position
	var v_rel := (fr.velocity + fr.ang_vel.cross(rf)) - (o.velocity + o.ang_vel.cross(rs))
	var vn := v_rel.dot(n)
	if vn >= 0.0:
		if battle._batch != null:
			battle._batch.push_ship_pose(o)
		return   # already separating
	var k := 1.0 / ms + 1.0 / mf + rs.cross(n).length_squared() / is_ + rf.cross(n).length_squared() / fr.inertia
	var j := n * (-(1.0 + RESTITUTION) * vn / k)
	var vt := v_rel - n * vn
	var vt_len := vt.length()
	var m_red := 1.0 / (1.0 / ms + 1.0 / mf)
	var jt := Vector3.ZERO
	if vt_len > 0.5:
		var jt_mag := minf(0.30 * j.length(), m_red * vt_len)
		jt = -vt / vt_len * jt_mag
	o.velocity -= (j + jt) / ms
	o.ang_vel -= rs.cross(j + jt) / is_
	if battle._batch != null:
		battle._batch.push_ship_pose(o)
	fr.impulse(j + jt, p)
	if battle.net_sync != null and fr.net_key.x > 0:
		battle.net_sync.server_on_frag_impulse(fr)
	if -vn < HARM_SPEED and vt_len < HARM_SPEED * 2.5:
		return
	var e_mj := 0.5 * m_red * (vn * vn * (1.0 - RESTITUTION * RESTITUTION) + 0.18 * vt_len * vt_len) * 0.001
	battle.effects.debris(p, o.velocity, 8, clampf(sqrt(e_mj) * 0.2, 0.6, 4.0), fr.livery)
	battle.effects.spark(p)
	if o.alive:
		var patch_r := clampf(sqrt(e_mj) * 1.6 + 3.0, 3.0, 28.0)
		var shear_load := minf(e_mj * DMG_PER_MJ * 1.4, DMG_MAX)
		var scrape_local: Vector3 = o.sim_inv_basis * (-vt.normalized() if vt_len > 0.5 else -n)
		o.structure.collision_chunks(c.p, patch_r, shear_load, [], scrape_local)
		if -vn >= HARM_SPEED:
			o.take_blast(c.p, clampf(sqrt(e_mj) * 2.0 + 5.0, 6.0, 60.0), minf(e_mj * DMG_PER_MJ, DMG_MAX), null)
		else:
			o.structure.flush()


## Deepest overlap between two ShipFragments (in fa's local frame).
static func _contact_frags(fa: ShipFragment, fb: ShipFragment) -> Dictionary:
	var ib := fa.basis.transposed()
	var rb := ib * fb.basis
	var fo := ib * (fb.position - fa.position)
	var u: Array[Vector3] = [rb.x, rb.y, rb.z]
	var axes: Array[Vector3] = []
	var best_depth := 0.0
	var best_n := Vector3.ZERO
	var best_fc := Vector3.ZERO
	var best_fe := Vector3.ZERO
	for b_box in fb.hull_boxes:
		var fc := fo + rb * b_box.get_center()
		var fe := b_box.size * 0.5
		var reach := fe.length()
		if not fa.hull_bounds.grow(reach).has_point(fc):
			continue
		for a_box in fa.hull_boxes:
			if not a_box.grow(reach).has_point(fc):
				continue
			var r := _sat(a_box.get_center(), a_box.size * 0.5, fc, u, fe, axes)
			if r.w > best_depth:
				best_depth = r.w
				best_n = Vector3(r.x, r.y, r.z)
				best_fc = fc
				best_fe = fe
	if best_depth <= 0.0:
		return {}
	var p := best_fc
	for k in 3:
		p -= u[k] * best_fe[k] * signf(u[k].dot(best_n))
	return {"n": best_n, "depth": best_depth, "p": p + best_n * best_depth * 0.5}


static func _respond_frags(battle: Node, fa: ShipFragment, fb: ShipFragment, c: Dictionary) -> void:
	var n: Vector3 = fa.basis * (c.n as Vector3)
	var p: Vector3 = fa.position + fa.basis * (c.p as Vector3)
	var depth: float = minf(c.depth, MAX_PUSH)
	var ma := maxf(fa.mass_t, 1.0)
	var mb := maxf(fb.mass_t, 1.0)
	var share := mb / (ma + mb)
	fa.position -= n * depth * share
	fb.position += n * depth * (1.0 - share)
	var ra := p - fa.position
	var rb := p - fb.position
	var v_rel := (fb.velocity + fb.ang_vel.cross(rb)) - (fa.velocity + fa.ang_vel.cross(ra))
	var vn := v_rel.dot(n)
	if vn >= 0.0:
		return
	var k := 1.0 / ma + 1.0 / mb + ra.cross(n).length_squared() / maxf(fa.inertia, 1.0) + rb.cross(n).length_squared() / maxf(fb.inertia, 1.0)
	var j := n * (-(1.0 + RESTITUTION) * vn / k)
	var vt := v_rel - n * vn
	var vt_len := vt.length()
	var m_red := 1.0 / (1.0 / ma + 1.0 / mb)
	var jt := Vector3.ZERO
	if vt_len > 0.5:
		var jt_mag := minf(0.28 * j.length(), m_red * vt_len)
		jt = -vt / vt_len * jt_mag
	fa.impulse(-(j + jt), p)
	fb.impulse(j + jt, p)
	if battle.net_sync != null:
		if fa.net_key.x > 0:
			battle.net_sync.server_on_frag_impulse(fa)
		if fb.net_key.x > 0:
			battle.net_sync.server_on_frag_impulse(fb)
	if -vn >= HARM_SPEED * 1.5:
		var e_mj := 0.5 * m_red * vn * vn * (1.0 - RESTITUTION * RESTITUTION) * 0.001
		battle.effects.spark(p)
		if e_mj >= 0.4 and not fa.livery.is_empty():
			battle.effects.debris(p, (fa.velocity + fb.velocity) * 0.5, 5, clampf(sqrt(e_mj) * 0.18, 0.5, 2.5), fa.livery)


## Deepest overlap between ship `o`'s hull boxes and a free TearChunk OBB (in ship space).
static func _contact_ship_tear_chunk(o: Ship, tc: Variant) -> Dictionary:
	var ib := o.sim_inv_basis
	var tpose: Transform3D = tc.curr_pose
	var rb := ib * tpose.basis
	var fc := ib * ((tpose.origin + tpose.basis * (tc.local_center as Vector3)) - o.sim_pos)
	var fe: Vector3 = tc.half_ext
	var reach := fe.length()
	if not o.hull_bounds.grow(reach).has_point(fc):
		return {}
	var u: Array[Vector3] = [rb.x, rb.y, rb.z]
	var axes: Array[Vector3] = []
	var best_depth := 0.0
	var best_n := Vector3.ZERO
	for sb in o.hull_boxes:
		if not sb.grow(reach).has_point(fc):
			continue
		var r := _sat(sb.get_center(), sb.size * 0.5, fc, u, fe, axes)
		if r.w > best_depth:
			best_depth = r.w
			best_n = Vector3(r.x, r.y, r.z)
	if best_depth <= 0.0:
		return {}
	var p := fc
	for k in 3:
		p -= u[k] * fe[k] * signf(u[k].dot(best_n))
	return {"n": best_n, "depth": best_depth, "p": p + best_n * best_depth * 0.5}


static func _respond_ship_tear_chunk(battle: Node, o: Ship, tc: Variant, c: Dictionary) -> void:
	if battle._batch != null and battle._batch.fleet_pose_valid:
		battle._batch.sync_ship_pose(o)
	var n: Vector3 = o.sim_basis * (c.n as Vector3)
	var p: Vector3 = o.sim_pos + o.sim_basis * (c.p as Vector3)
	var depth: float = minf(c.depth, MAX_PUSH)
	var ms := maxf(o.mass_of(o.structure.attached) - o.structure.lost_chunk_mass_attached(), 1.0)
	var mt: float = maxf(float(tc.mass_t), 0.5)
	var is_ := ms * o.length * o.length / 12.0
	var it_ := maxf(maxf(float(tc.inertia_body.x), float(tc.inertia_body.y)), maxf(float(tc.inertia_body.z), 0.5))
	var share := mt / (ms + mt)
	o.sim_pos -= n * depth * share
	o.position = o.sim_pos
	o._sim_synced = true
	tc.curr_pose.origin += n * depth * (1.0 - share)
	var rs := p - o.sim_pos
	var rt: Vector3 = p - (tc.curr_pose.origin as Vector3)
	var v_rel: Vector3 = ((tc.velocity as Vector3) + (tc.ang_vel as Vector3).cross(rt)) - (o.velocity + o.ang_vel.cross(rs))
	var vn := v_rel.dot(n)
	if vn >= 0.0:
		if battle._batch != null:
			battle._batch.push_ship_pose(o)
		return
	var k := 1.0 / ms + 1.0 / mt + rs.cross(n).length_squared() / is_ + rt.cross(n).length_squared() / it_
	var j := n * (-(1.0 + RESTITUTION + 0.1) * vn / k)
	var vt := v_rel - n * vn
	var vt_len := vt.length()
	var m_red := 1.0 / (1.0 / ms + 1.0 / mt)
	var jt := Vector3.ZERO
	if vt_len > 0.5:
		var jt_mag := minf(0.26 * j.length(), m_red * vt_len)
		jt = -vt / vt_len * jt_mag
	o.velocity -= (j + jt) / ms
	o.ang_vel -= rs.cross(j + jt) / is_
	if battle._batch != null:
		battle._batch.push_ship_pose(o)
	tc.impulse(j + jt, p)
	if -vn < HARM_SPEED and vt_len < HARM_SPEED * 2.5:
		return
	var e_mj := 0.5 * m_red * (vn * vn * (1.0 - RESTITUTION * RESTITUTION) + 0.16 * vt_len * vt_len) * 0.001
	battle.effects.spark(p)
	if e_mj >= 0.15 and not tc.livery.is_empty():
		battle.effects.debris(p, o.velocity, 5, clampf(sqrt(e_mj) * 0.18, 0.45, 2.2), tc.livery)
	if o.alive and e_mj >= 0.25:
		var patch_r := clampf(sqrt(e_mj) * 1.4 + 2.2, 2.2, 16.0)
		var shear_load := minf(e_mj * DMG_PER_MJ * 1.15, DMG_MAX * 0.45)
		var scrape_local: Vector3 = o.sim_inv_basis * (-vt.normalized() if vt_len > 0.5 else -n)
		o.structure.collision_chunks(c.p, patch_r, shear_load, [], scrape_local)
		if -vn >= HARM_SPEED * 1.5:
			o.take_blast(c.p, clampf(sqrt(e_mj) * 1.6 + 3.5, 4.0, 28.0), minf(e_mj * DMG_PER_MJ, DMG_MAX * 0.45), null)
		else:
			o.structure.flush()


static func _contact_frag_tear_chunk(fr: ShipFragment, tc: Variant) -> Dictionary:
	var ib := fr.basis.transposed()
	var tpose: Transform3D = tc.curr_pose
	var rb := ib * tpose.basis
	var fc := ib * ((tpose.origin + tpose.basis * (tc.local_center as Vector3)) - fr.position)
	var fe: Vector3 = tc.half_ext
	var reach := fe.length()
	if not fr.hull_bounds.grow(reach).has_point(fc):
		return {}
	var u: Array[Vector3] = [rb.x, rb.y, rb.z]
	var axes: Array[Vector3] = []
	var best_depth := 0.0
	var best_n := Vector3.ZERO
	for fb in fr.hull_boxes:
		if not fb.grow(reach).has_point(fc):
			continue
		var r := _sat(fb.get_center(), fb.size * 0.5, fc, u, fe, axes)
		if r.w > best_depth:
			best_depth = r.w
			best_n = Vector3(r.x, r.y, r.z)
	if best_depth <= 0.0:
		return {}
	var p := fc
	for k in 3:
		p -= u[k] * fe[k] * signf(u[k].dot(best_n))
	return {"n": best_n, "depth": best_depth, "p": p + best_n * best_depth * 0.5}


static func _respond_frag_tear_chunk(battle: Node, fr: ShipFragment, tc: Variant, c: Dictionary) -> void:
	var n: Vector3 = fr.basis * (c.n as Vector3)
	var p: Vector3 = fr.position + fr.basis * (c.p as Vector3)
	var depth: float = minf(c.depth, MAX_PUSH)
	var mf := maxf(fr.mass_t, 1.0)
	var mt: float = maxf(float(tc.mass_t), 0.5)
	var it_ := maxf(maxf(float(tc.inertia_body.x), float(tc.inertia_body.y)), maxf(float(tc.inertia_body.z), 0.5))
	var share := mt / (mf + mt)
	fr.position -= n * depth * share
	tc.curr_pose.origin += n * depth * (1.0 - share)
	var rf := p - fr.position
	var rt: Vector3 = p - (tc.curr_pose.origin as Vector3)
	var v_rel: Vector3 = ((tc.velocity as Vector3) + (tc.ang_vel as Vector3).cross(rt)) - (fr.velocity + fr.ang_vel.cross(rf))
	var vn := v_rel.dot(n)
	if vn >= 0.0:
		return
	var k := 1.0 / mf + 1.0 / mt + rf.cross(n).length_squared() / maxf(fr.inertia, 1.0) + rt.cross(n).length_squared() / it_
	var j := n * (-(1.0 + RESTITUTION + 0.1) * vn / k)
	fr.impulse(-j, p)
	tc.impulse(j, p)
	if -vn >= HARM_SPEED * 1.5:
		battle.effects.spark(p)
