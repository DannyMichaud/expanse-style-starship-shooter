class_name RenderLod
extends RefCounted
## Dynamic distance & frustum visual LOD manager for large battles (50v50+).
## Runs once per rendered frame (called from Battle._process, with a standalone
## fallback in Effects._process) and keeps full visual fidelity while slashing
## draw calls, active render objects, OmniLight3Ds and shadow-pass work:
##   - Dynamic OmniLight3D budget: 10 nearest active bells within 3.5 km
##   - Hardware-instanced Epstein drive plumes, anamorphic flares & batched glows
##     (100% visible at ALL ranges; low-poly cone mesh past 4.5 km)
##   - Sub-pixel turret rig culling (PDCs past ~2.6-4.2 km, rail turrets past ~6-12 km)
##   - Sub-pixel torpedo body culling past 2.5 km (plumes & wakes stay 100% visible!)
##   - RCS cold-gas MultiMesh distance/frustum culling past ~3.2-6 km
##   - Directional hull shadow casting restricted to shadow frustum (~2.6 km)

const MAX_DRIVE_LIGHTS := 10
const MAX_DRIVE_LIGHTS_FWD := 24
const DRIVE_LIGHT_RANGE := 3500.0
const PLUME_LOD_DIST := 6500.0
# Outside the longest mount range, all per-ship transitions are done.
# The engine still draws the hull and every active drive at any distance.
const OUTER_RANGE := 12000.0
const SHADOW_MAX_DIST := 3080.0
const CLOSE_SHADOW_RANGE := 46.0
const TORP_BODY_RANGE := 4200.0
const MAX_GLOW_INSTANCES := 4096
const _TORP_BODY_BASIS := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)) # rotate_x(+PI/2)
const _TORP_PLUME_BASIS := Basis(Vector3(1, 0, 0), Vector3(0, 0, -Torpedo.PLUME_LENGTH), Vector3(0, 1, 0)) # rotate_x(-PI/2) * scale(1, L, 1)
const _TORP_PLUME_OFF := Vector3(0.0, 0.0, Torpedo.BODY_LENGTH * 0.5 + Torpedo.PLUME_LENGTH * 0.5)
const _TORP_WAKE_OFF := Vector3(0.0, 0.0, Torpedo.BODY_LENGTH * 0.5)

static var _last_frame := -1
static var _last_battle_id := 0
static var _light_cands: Array = []
static var visible_ships := PackedInt32Array()
static var near_node_ships := PackedInt32Array()
static var _vis_battle_id := -1
static var _lod_inited_bid := -1
static var _lod_has_nat := false
static var _lod_has_near_nat := false
static var _lod_has_torp_nat := false
static var _lod_nat_checked := false
static var _lod_sync_cursor := 0
static var _lod_last_sync_pf := -1
static var _lod_last_torp_pf := -1
static var _lod_torp_synced_n := 0
static var _lt_ppos := PackedVector3Array()
static var _lt_spos := PackedVector3Array()
static var _lt_bx := PackedVector3Array()
static var _lt_by := PackedVector3Array()
static var _lt_bz := PackedVector3Array()
static var _lt_wdr := PackedVector3Array()
static var _lt_wat := PackedVector3Array()
static var _lt_wt := PackedFloat32Array()
static var _lt_fl := PackedInt32Array()
static var _last_near_kin_tick := -1
static var _hold_ships: Array[Ship] = []
static var _active_light_ships: Array[Ship] = []
static var _active_light_seen: Dictionary = {}
static var _hull_mmis: Array[MultiMeshInstance3D] = []
static var _hull_mms: Array[MultiMesh] = []
static var _dirty_ships: Array[Ship] = []
static var _dirty_set: Dictionary = {}
static var _pending_turret_shows: Array[Ship] = []
static var _pending_turret_mask: Dictionary = {}
static var _sync_ids := PackedInt32Array()
static var _sync_fl := PackedInt32Array()
static var _sync_dmg := PackedFloat32Array()
static var _glow_mmi: MultiMeshInstance3D = null
static var _glow_mm: MultiMesh = null
static var _glow_mat: ShaderMaterial = null
static var _glow_lin_color := Color(0.82 * 2.2, 0.92 * 2.2, 1.0 * 2.2, 1.0).srgb_to_linear()
# Shared torpedo MultiMesh pools (3 draw calls total for all live torpedoes).
static var _torp_body_mmi: MultiMeshInstance3D = null
static var _torp_body_mm: MultiMesh = null
static var _torp_plume_mmi: MultiMeshInstance3D = null
static var _torp_plume_mm: MultiMesh = null
static var _torp_wake_mmi: MultiMeshInstance3D = null
static var _torp_wake_mm: MultiMesh = null
# Shared Epstein drive MultiMesh pools for WebGL2 / Compatibility (3 draw calls total for all 200 ships).
static var _plume_hi_mmi: MultiMeshInstance3D = null
static var _plume_hi_mm: MultiMesh = null
static var _plume_lo_mmi: MultiMeshInstance3D = null
static var _plume_lo_mm: MultiMesh = null
static var _plume_pool_mat: ShaderMaterial = null
static var _flare_mmi: MultiMeshInstance3D = null
static var _flare_mm: MultiMesh = null
static var _flare_pool_mat: ShaderMaterial = null
static var _unit_plume_hi: CylinderMesh = null
static var _unit_plume_lo: CylinderMesh = null


static func _reset(battle_id: int) -> void:
	_last_battle_id = battle_id
	_light_cands.clear()
	visible_ships.resize(0)
	near_node_ships.resize(0)
	_vis_battle_id = -1
	_lod_inited_bid = -1
	_lod_sync_cursor = 0
	_lod_last_sync_pf = -1
	_lod_last_torp_pf = -1
	_lod_torp_synced_n = 0
	_last_near_kin_tick = -1
	_hold_ships.clear()
	_active_light_ships.clear()
	_active_light_seen.clear()
	_hull_mmis.clear()
	_hull_mms.clear()
	_dirty_ships.clear()
	_dirty_set.clear()
	_pending_turret_shows.clear()
	_pending_turret_mask.clear()
	_glow_mmi = null
	_glow_mm = null
	_torp_body_mmi = null
	_torp_body_mm = null
	_torp_plume_mmi = null
	_torp_plume_mm = null
	_torp_wake_mmi = null
	_torp_wake_mm = null
	_plume_hi_mmi = null
	_plume_hi_mm = null
	_plume_lo_mmi = null
	_plume_lo_mm = null
	_flare_mmi = null
	_flare_mm = null


## Releases all static node/resource references during scene exit (before
## RenderingServer shuts down) so quit() and restarts exit cleanly with 0 errors.
static func cleanup() -> void:
	_last_frame = -1
	_last_battle_id = 0
	_light_cands.clear()
	visible_ships.resize(0)
	near_node_ships.resize(0)
	_vis_battle_id = -1
	_lod_inited_bid = -1
	_lod_sync_cursor = 0
	_lod_last_sync_pf = -1
	_lod_last_torp_pf = -1
	_lod_torp_synced_n = 0
	_last_near_kin_tick = -1
	_hold_ships.clear()
	_active_light_ships.clear()
	_active_light_seen.clear()
	_hull_mmis.clear()
	_hull_mms.clear()
	_dirty_ships.clear()
	_dirty_set.clear()
	_pending_turret_shows.clear()
	_pending_turret_mask.clear()
	_glow_mmi = null
	_glow_mm = null
	_glow_mat = null
	_torp_body_mmi = null
	_torp_body_mm = null
	_torp_plume_mmi = null
	_torp_plume_mm = null
	_torp_wake_mmi = null
	_torp_wake_mm = null
	_plume_hi_mmi = null
	_plume_hi_mm = null
	_plume_lo_mmi = null
	_plume_lo_mm = null
	_plume_pool_mat = null
	_flare_mmi = null
	_flare_mm = null
	_flare_pool_mat = null
	_unit_plume_hi = null
	_unit_plume_lo = null
	ShipBuilder.clear_render_cache()


static func _make_pool_mmi(host: Node, label: String, mesh: Mesh, mat: Material, cap: int, use_custom: bool) -> Array:
	var mm := ShipBuilder.pooled_multimesh(mesh, cap, use_custom, false, false)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = label
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mmi.visible = false
	host.add_child(mmi)
	return [mmi, mm]


static func mark_ship_dirty(s: Ship) -> void:
	if _lod_inited_bid < 0 or s == null or s.battle_idx < 0:
		return
	var bi := s.battle_idx
	if not _dirty_set.has(bi):
		_dirty_set[bi] = true
		_dirty_ships.append(s)


static func update_ship_plumes(s: Ship) -> void:
	if _lod_inited_bid < 0 or s == null or s.battle_idx < 0:
		return
	mark_ship_dirty(s)
	if _lod_has_nat and ClassDB.class_has_method(&"FleetBroadphase", &"lod_update_plumes"):
		var pr := PackedFloat32Array()
		var pdp := PackedVector3Array()
		for p in s._plumes:
			pr.append(float(p[2]))
			pdp.append(p[8] as Vector3)
		ClassDB.class_call_static(&"FleetBroadphase", &"lod_update_plumes", s.battle_idx, pr, pdp)


static func _sphere_in_frustum(planes: Array[Plane], p: Vector3, r: float) -> bool:
	for pl in planes:
		if pl.distance_to(p) > r:
			return false
	return true


static func _apply_sync_provisional_cut(s: Ship, lost_p: PackedInt32Array) -> void:
	var use_inc := not s._prov_skin.is_empty() and s._uploaded_mask == s.structure.attached
	var base_ex: Dictionary = s._uploaded_extra if s._uploaded_mask == s.structure.attached else ShipBuilder.merge_sec_cache_extra(s._sec_frac_cache, s.structure.attached)
	var base_tr: Array = s._uploaded_tear if s._uploaded_mask == s.structure.attached else ShipBuilder.merge_sec_cache_tear(s._sec_frac_cache, s.structure.attached)
	var res_skin := ShipBuilder.apply_provisional_chunk_cut(s.def, s.structure.attached, lost_p,
		s.hull_mesh, s._tear_glow, not s.alive, {}, s._prov_skin if use_inc else {},
		PackedInt32Array(), base_ex, base_tr)
	if not res_skin.is_empty():
		s._prov_skin = res_skin
	for ci in lost_p:
		s._prov_skin_chunks[ci] = true
		s._visible_holes[ci] = true
	s._uploaded_chunk_rev = s._chunk_rev
	s._uploaded_chunk_stage = 1
	s._uploaded_mask = s.structure.attached
	s._lod_promo_pending = false
	mark_ship_dirty(s)
	if not ShipBuilder.has_pending_instance_fracture(s, true):
		s.request_stage2_upgrade()


static func _ship_lod_flags(s: Ship) -> int:
	var alive := s.alive
	var shown := s.visible
	var full_sil := s.structure == null or s.structure.attached == s._full_mask
	var can_mm := alive and shown and not s._has_hull_mod and s._chunk_rev == 0 and not s.is_player and full_sil
	var can_far_mm := shown and not s.is_player and full_sil and not can_mm
	var is_spec := s._lod_promo_pending or (s._uploaded_chunk_stage == 1 and s._uploaded_chunk_rev == s._chunk_rev and not s._visible_holes.is_empty())
	# Never substitute the intact full-ship MultiMesh for broken multi-section wrecks in view
	# (off-screen wrecks >3 km still drop Node3D updates via native offscreen_far).
	return (1 if alive else 0) | (2 if shown else 0) | (4 if s._vis_flare else 0) \
		| (8 if can_mm else 0) | (16 if can_far_mm else 0) \
		| (64 if s.faction_id != 0 else 0) | (128 if s.derelict else 0) \
		| (256 if s.hidden else 0) | (512 if s._vis_lit else 0) | (1024 if is_spec else 0)


static func _init_native_lod(battle: Node, bid: int) -> bool:
	var ships: Array[Ship] = battle.ships
	var sn := ships.size()
	if sn == 0:
		return false
	_hull_mmis.clear()
	_hull_mms.clear()
	var host: Node = battle.effects if battle.effects != null else battle
	var cls_map: Dictionary = {}
	var cls_counts: Array[int] = []
	var sh_cls := PackedInt32Array(); sh_cls.resize(sn)
	var sh_rad := PackedFloat32Array(); sh_rad.resize(sn)
	var sh_len := PackedFloat32Array(); sh_len.resize(sn)
	var sh_pseed := PackedFloat32Array(); sh_pseed.resize(sn)
	var sh_tint := PackedVector3Array(); sh_tint.resize(sn)
	var sh_fl := PackedInt32Array(); sh_fl.resize(sn)
	var p_ship := PackedInt32Array()
	var p_r := PackedFloat32Array()
	var p_dp := PackedVector3Array()
	for si in sn:
		var s := ships[si]
		var did: String = String(s.def.id)
		var cid: int = cls_map.get(did, -1)
		if cid < 0:
			cid = _hull_mms.size()
			cls_map[did] = cid
			cls_counts.append(0)
			var geo := ShipBuilder.get_geometry(s.def)
			var m := _make_pool_mmi(host, "HullPool_" + did, geo.mesh, null, 64, false)
			_hull_mmis.append(m[0] as MultiMeshInstance3D)
			_hull_mms.append(m[1] as MultiMesh)
		cls_counts[cid] += 1
		sh_cls[si] = cid
		sh_rad[si] = s.radius
		sh_len[si] = s.length
		sh_pseed[si] = s._plume_seed
		var dtint: Color = s._drive_tint
		sh_tint[si] = Vector3(dtint.r, dtint.g, dtint.b)
		sh_fl[si] = _ship_lod_flags(s) \
			| ((1 if s._lod_shadow else 0) << 11) \
			| ((1 if s._lod_pdc else 0) << 12) \
			| ((1 if s._lod_rail else 0) << 13) \
			| ((1 if s._lod_rcs else 0) << 14) \
			| ((1 if s.lod_near else 0) << 15)
		for p in s._plumes:
			p_ship.append(si)
			p_r.append(float(p[2]))
			p_dp.append(p[8] as Vector3)
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"lod_init",
		sh_cls, sh_rad, sh_len, sh_pseed, sh_tint, sh_fl, p_ship, p_r, p_dp, _hull_mms.size())
	if res is PackedInt32Array and (res as PackedInt32Array).size() == 1 and int(res[0]) == sn:
		_lod_inited_bid = bid
		_lod_sync_cursor = 0
		_dirty_ships.clear()
		_dirty_set.clear()
		return true
	return false


static func _upload_lod_mm(mm: MultiMesh, mmi: MultiMeshInstance3D, kind: int, cnt: int) -> void:
	if cnt <= 0:
		mm.visible_instance_count = 0
		mmi.visible = false
		return
	_ensure_cap(mm, cnt)
	var buf: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"lod_get_buf", kind, mm.instance_count)
	if buf is PackedFloat32Array and not (buf as PackedFloat32Array).is_empty():
		RenderingServer.multimesh_set_buffer(mm.get_rid(), buf as PackedFloat32Array)
		mm.visible_instance_count = cnt
		mmi.visible = true
	else:
		mm.visible_instance_count = 0
		mmi.visible = false


static func _ensure_cap(mm: MultiMesh, needed: int) -> void:
	if needed > mm.instance_count:
		var next_cap := maxi(mm.instance_count * 2, needed + 64)
		mm.instance_count = next_cap
		RenderingServer.multimesh_set_physics_interpolated(mm.get_rid(), false)


static func _ensure_torp_pools(battle: Node) -> void:
	if is_instance_valid(_torp_plume_mmi):
		return
	Torpedo.prepare_meshes()
	var host: Node = battle.effects if battle.effects != null else battle
	var b := _make_pool_mmi(host, "TorpBodyPool", Torpedo._body_mesh, null, 256, false)
	_torp_body_mmi = b[0]; _torp_body_mm = b[1]
	var p := _make_pool_mmi(host, "TorpPlumePool", Torpedo._plume_mesh, Torpedo._plume_mat, 1024, false)
	_torp_plume_mmi = p[0]; _torp_plume_mm = p[1]
	var w := _make_pool_mmi(host, "TorpWakeHeadPool", ShipBuilder.unit_quad(), Torpedo._wake_head_pool_mat, 1024, true)
	_torp_wake_mmi = w[0]; _torp_wake_mm = w[1]


static func _ensure_drive_pools(battle: Node) -> void:
	if is_instance_valid(_plume_hi_mmi):
		return
	if _unit_plume_hi == null:
		_unit_plume_hi = ShipBuilder.plume_mesh(1.0, false)
		_unit_plume_lo = ShipBuilder.plume_mesh(1.0, true)
	if _plume_pool_mat == null:
		_plume_pool_mat = ShaderMaterial.new()
		_plume_pool_mat.shader = preload("res://shaders/epstein_plume_pool.gdshader")
		_plume_pool_mat.set_shader_parameter(&"flow", preload("res://scripts/hull_finish.gd").noise_map())
	if _flare_pool_mat == null:
		_flare_pool_mat = ShaderMaterial.new()
		_flare_pool_mat.shader = preload("res://shaders/drive_flare_pool.gdshader")
		_flare_pool_mat.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
		_flare_pool_mat.set_shader_parameter(&"flow", preload("res://scripts/hull_finish.gd").noise_map())
	var host: Node = battle.effects if battle.effects != null else battle
	var ph := _make_pool_mmi(host, "DrivePlumeHiPool", _unit_plume_hi, _plume_pool_mat, 512, true)
	_plume_hi_mmi = ph[0]; _plume_hi_mm = ph[1]
	var pl := _make_pool_mmi(host, "DrivePlumeLoPool", _unit_plume_lo, _plume_pool_mat, 1024, true)
	_plume_lo_mmi = pl[0]; _plume_lo_mm = pl[1]
	var fl := _make_pool_mmi(host, "DriveFlarePool", ShipBuilder.unit_quad(), _flare_pool_mat, 1536, true)
	_flare_mmi = fl[0]; _flare_mm = fl[1]


static func _create_glow_pool(battle: Node) -> void:
	if _glow_mat == null:
		_glow_mat = ShaderMaterial.new()
		_glow_mat.shader = preload("res://shaders/drive_glow_pool.gdshader")
		_glow_mat.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
	var quad := ShipBuilder.unit_quad()
	_glow_mm = ShipBuilder.pooled_multimesh(quad, MAX_GLOW_INSTANCES, true, false, false)
	_glow_mmi = MultiMeshInstance3D.new()
	_glow_mmi.name = "DriveGlowPool"
	_glow_mmi.multimesh = _glow_mm
	_glow_mmi.material_override = _glow_mat
	_glow_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow_mmi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	_glow_mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_glow_mmi.visible = false
	var host: Node = battle.effects if battle.effects != null else battle
	host.add_child(_glow_mmi)


## Hidden Node3D descendants still propagate transforms to the renderer
## whenever the ship moves. Disconnect the hidden subtree from propagation
## but keep its exact local pose, avoiding a world-space round trip at 60 km.
## Restore inheritance before showing it or transferring it to a fragment.
static func track_parent(node: Node3D, enabled: bool) -> void:
	if node.top_level != enabled:
		return
	var pose := node.transform
	node.top_level = not enabled
	node.transform = pose
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT if enabled else Node.PHYSICS_INTERPOLATION_MODE_OFF
	if enabled:
		node.reset_physics_interpolation()


## Shows or hides a ship's PDC/railgun turret rigs. When showing turrets on an
## already-interpolating Ship mid-tick (during _process), display them immediately
## via TurretRig.hold_world_pose() at the ship's exact interpolated pose (zero
## bare-hull pop-in) and hand them back to normal parent interpolation at the
## next physics boundary in flush_pending_turrets() (zero Godot 4.7 child jump).
static func _set_ship_pdc_vis(ship: Ship, want: bool) -> void:
	ship._lod_pdc = want
	if want and ship.is_physics_interpolated_and_enabled() and not Engine.is_in_physics_frame():
		var m: int = _pending_turret_mask.get(ship, 0)
		if m == 0:
			_pending_turret_shows.append(ship)
		_pending_turret_mask[ship] = m | 1
		var sxf := ship.get_global_transform_interpolated()
		for p in ship.pdcs:
			if p._rig != null and is_instance_valid(p._rig.yaw) and p._rig.yaw.get_parent() == ship:
				p._rig.hold_world_pose(sxf, p.aim_local)
		return
	if _pending_turret_mask.has(ship):
		var nm: int = int(_pending_turret_mask[ship]) & ~1
		if nm == 0:
			_pending_turret_mask.erase(ship)
		else:
			_pending_turret_mask[ship] = nm
	for p in ship.pdcs:
		if p._rig != null and is_instance_valid(p._rig.yaw) and p._rig.yaw.get_parent() == ship:
			if p._rig._world_hold:
				p._rig.set_lod_visible(want)
			else:
				track_parent(p._rig.yaw, want)
				p._rig.set_lod_visible(want)
			if want:
				p._rig.sync_pose(p.aim_local)


static func _set_ship_rail_vis(ship: Ship, want: bool) -> void:
	ship._lod_rail = want
	if want and ship.is_physics_interpolated_and_enabled() and not Engine.is_in_physics_frame():
		var m: int = _pending_turret_mask.get(ship, 0)
		if m == 0:
			_pending_turret_shows.append(ship)
		_pending_turret_mask[ship] = m | 2
		var sxf := ship.get_global_transform_interpolated()
		for r in ship.railguns:
			var rig: TurretRig = r.rig()
			if rig != null and is_instance_valid(rig.yaw) and rig.yaw.get_parent() == ship:
				rig.hold_world_pose(sxf, r.aim_local)
		return
	if _pending_turret_mask.has(ship):
		var nm: int = int(_pending_turret_mask[ship]) & ~2
		if nm == 0:
			_pending_turret_mask.erase(ship)
		else:
			_pending_turret_mask[ship] = nm
	for r in ship.railguns:
		var rig: TurretRig = r.rig()
		if rig != null and is_instance_valid(rig.yaw) and rig.yaw.get_parent() == ship:
			if rig._world_hold:
				rig.set_lod_visible(want)
			else:
				track_parent(rig.yaw, want)
				rig.set_lod_visible(want)
			if want:
				rig.sync_pose(r.aim_local)


## Updates any mid-tick world-held turrets on intervening _process() draws so
## they track the ship's exact interpolated pose continuously before handoff.
static func _update_pending_turrets() -> void:
	if _pending_turret_shows.is_empty():
		return
	for ship in _pending_turret_shows:
		if not is_instance_valid(ship) or not ship.is_inside_tree() or ship._lod_mm_active:
			continue
		var mask: int = _pending_turret_mask.get(ship, 0)
		if mask == 0:
			continue
		var sxf: Transform3D = ship.get_global_transform_interpolated() if ship.is_physics_interpolated_and_enabled() else ship.global_transform
		if (mask & 1) != 0 and ship._lod_pdc:
			for p in ship.pdcs:
				if p._rig != null and p._rig._world_hold and is_instance_valid(p._rig.yaw) and p._rig.yaw.get_parent() == ship:
					p._rig.hold_world_pose(sxf, p.aim_local)
		if (mask & 2) != 0 and ship._lod_rail:
			for r in ship.railguns:
				var rig: TurretRig = r.rig()
				if rig != null and rig._world_hold and is_instance_valid(rig.yaw) and rig.yaw.get_parent() == ship:
					rig.hold_world_pose(sxf, r.aim_local)


## Hands mid-tick world-held turrets back to parent interpolation on the physics
## tick boundary (zero jump, zero reversal).
static func flush_pending_turrets() -> void:
	if _pending_turret_shows.is_empty():
		return
	for ship in _pending_turret_shows:
		if not is_instance_valid(ship) or not ship.is_inside_tree():
			continue
		var mask: int = _pending_turret_mask.get(ship, 0)
		if (mask & 1) != 0 and ship._lod_pdc and not ship._lod_mm_active:
			for p in ship.pdcs:
				if p._rig != null and p._rig._world_hold and is_instance_valid(p._rig.yaw) and p._rig.yaw.get_parent() == ship:
					p._rig.end_world_hold(p.aim_local)
		if (mask & 2) != 0 and ship._lod_rail and not ship._lod_mm_active:
			for r in ship.railguns:
				var rig: TurretRig = r.rig()
				if rig != null and rig._world_hold and is_instance_valid(rig.yaw) and rig.yaw.get_parent() == ship:
					rig.end_world_hold(r.aim_local)
	_pending_turret_shows.clear()
	_pending_turret_mask.clear()


## The normal 75 m cascade is too coarse to resolve a centimeter-wide
## shadow at arm's length. Concentrate the existing maps near the lens
## on close passes. Leave the far limit and the fleet view unchanged.
static func _fit_shadows(sun: DirectionalLight3D, gap: float, shadow_zoom := 1.0) -> void:
	var near_weight := 1.0 - smoothstep(5.0, CLOSE_SHADOW_RANGE, gap)
	var max_dist := lerpf(3000.0 * shadow_zoom, 3000.0, near_weight)
	var first := lerpf(0.025 / maxf(shadow_zoom, 1.0), 0.004, near_weight)
	# The default absolute epsilon would stop the last few millimetres
	# short of the original cascade on the way back out.
	if absf(sun.directional_shadow_split_1 - first) < 1e-8 and absf(sun.directional_shadow_max_distance - max_dist) < 1.0:
		return
	sun.directional_shadow_max_distance = max_dist
	sun.directional_shadow_fade_start = 0.78
	sun.directional_shadow_split_1 = first
	sun.directional_shadow_split_2 = lerpf(0.11 / sqrt(maxf(shadow_zoom, 1.0)), 0.025, near_weight)
	sun.directional_shadow_split_3 = lerpf(0.42, 0.21, near_weight)
	sun.shadow_blur = 1.0 + 0.52 * near_weight


## Updates dynamic visual LOD for all ships & torpedoes in `battle`. Safe to call
## multiple times per rendered frame (deduplicated via Engine.get_process_frames()).
static func update(battle: Node, dt: float, force := false) -> void:
	if battle == null or not is_instance_valid(battle) or not battle.is_inside_tree():
		return
	var cam: Camera3D = battle.camera
	if cam == null or not is_instance_valid(cam):
		return
	var frame := Engine.get_process_frames()
	if not force and frame == _last_frame:
		return
	if not force:
		_last_frame = frame
	var bid := battle.get_instance_id()
	if bid != _last_battle_id:
		_reset(bid)
	var t0 := Prof.begin()

	# In observer mode (player == null), ensure the full-screen g-LOC vignette
	# ColorRect stays hidden so hint_screen_texture never triggers a screen copy.
	if battle.player == null and battle.hud != null and battle.hud._vignette != null and battle.hud._vignette.visible:
		battle.hud._vignette.visible = false

	var cp := cam.global_position
	if battle.projectiles != null and battle.ships.size() >= 600:
		battle.projectiles.sync_camera_tracers(cp)
	var cfwd := -cam.global_basis.z
	var vp := cam.get_viewport()
	var vp_sz := vp.get_visible_rect().size if vp != null else Vector2(1600.0, 900.0)
	var aspect := vp_sz.x / maxf(vp_sz.y, 1.0)
	var half_v := deg_to_rad(cam.fov * 0.5)
	var tv := tan(half_v)
	var th := tv * aspect
	var half_diag := atan(sqrt(tv * tv + th * th)) + deg_to_rad(8.0)
	var cos_cone := cos(minf(half_diag, PI * 0.49))
	# Telephoto observer lenses (16-35 deg) magnify distant ships 1.4-3.1x on
	# screen. Scale LOD cutoffs proportionally so turrets, RCS plumes, and hull
	# shadows never pop out on large foreground/formation hulls.
	var zoom_scale := clampf(50.0 / maxf(cam.fov, 10.0), 1.0, 3.2)
	var shadow_zoom := clampf(zoom_scale, 1.0, 2.2)

	# Batch all live torpedoes (body within 2.5 km * zoom, blazing plume & wake head at ALL ranges)
	# into 3 shared MultiMeshInstance3D draw calls with smooth physics interpolation.
	var flights: Array = battle.torpedoes
	var tn := flights.size()
	var cur_pf := Engine.get_physics_frames()
	if not _lod_nat_checked:
		_lod_nat_checked = true
		_lod_has_nat = OS.get_environment("FLIP_NO_NATIVE") != "1" \
			and ClassDB.class_exists(&"FleetBroadphase") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"lod_step_fleet") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"lod_get_buf")
		_lod_has_near_nat = _lod_has_nat and ClassDB.class_has_method(&"FleetBroadphase", &"lod_eval_near")
		_lod_has_torp_nat = _lod_has_nat and ClassDB.class_has_method(&"FleetBroadphase", &"lod_torp_step")
	if tn > 0:
		_ensure_torp_pools(battle)
		_ensure_cap(_torp_body_mm, tn)
		_ensure_cap(_torp_plume_mm, tn)
		_ensure_cap(_torp_wake_mm, tn)
		var frac := Engine.get_physics_interpolation_fraction()
		var body_r := TORP_BODY_RANGE * zoom_scale
		var body_r_sq := body_r * body_r
		var bi := 0
		var pi := 0
		var wi := 0
		var used_nat_torp := false
		if _lod_has_torp_nat:
			if cur_pf != _lod_last_torp_pf or tn != _lod_torp_synced_n:
				_lod_last_torp_pf = cur_pf
				_lod_torp_synced_n = tn
				_lt_ppos.resize(tn); _lt_spos.resize(tn)
				_lt_bx.resize(tn); _lt_by.resize(tn); _lt_bz.resize(tn)
				_lt_wdr.resize(tn); _lt_wat.resize(tn); _lt_wt.resize(tn); _lt_fl.resize(tn)
				for i in tn:
					var tp: Torpedo = flights[i]
					var fl_t := (1 if (tp.alive and tp.visible) else 0) | (2 if tp.burning else 0) \
						| (4 if tp.alive else 0) | ((tp.faction_id & 1) << 3) | (16 if tp.lost_lock > 0.0 else 0)
					_lt_fl[i] = fl_t
					if (fl_t & 5) != 0:
						_lt_ppos[i] = tp.prev_position
						_lt_spos[i] = tp.sim_pos
						if (fl_t & 1) != 0:
							var gb := tp.sim_basis
							_lt_bx[i] = gb.x; _lt_by[i] = gb.y; _lt_bz[i] = gb.z
							_lt_wdr[i] = tp._wake_drift
							_lt_wat[i] = tp._wake_at
							_lt_wt[i] = tp._wake_t
				ClassDB.class_call_static(&"FleetBroadphase", &"lod_torp_sync",
					_lt_ppos, _lt_spos, _lt_bx, _lt_by, _lt_bz, _lt_wdr, _lt_wat, _lt_wt, _lt_fl)
			var tr_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"lod_torp_step",
				cp, cfwd, cos_cone, frac, body_r_sq, Torpedo.PLUME_LENGTH,
				_TORP_PLUME_OFF.z, _TORP_WAKE_OFF.z)
			if tr_v is PackedInt32Array and (tr_v as PackedInt32Array).size() == 3:
				used_nat_torp = true
				var tc: PackedInt32Array = tr_v
				bi = tc[0]; pi = tc[1]; wi = tc[2]
				if bi > 0:
					_torp_body_mm.buffer = ClassDB.class_call_static(&"FleetBroadphase", &"lod_get_buf", -4, _torp_body_mm.instance_count)
				if pi > 0:
					_torp_plume_mm.buffer = ClassDB.class_call_static(&"FleetBroadphase", &"lod_get_buf", -5, _torp_plume_mm.instance_count)
				if wi > 0:
					_torp_wake_mm.buffer = ClassDB.class_call_static(&"FleetBroadphase", &"lod_get_buf", -6, _torp_wake_mm.instance_count)
		if not used_nat_torp:
			for i in tn:
				var tp: Torpedo = flights[i]
				if not tp.alive or not tp.visible:
					continue
				var ip := tp.prev_position.lerp(tp.sim_pos, frac)
				var rel := ip - cp
				var d2 := rel.length_squared()
				var gb := tp.sim_basis
				if d2 <= body_r_sq:
					_torp_body_mm.set_instance_transform(bi, Transform3D(gb * _TORP_BODY_BASIS, ip))
					bi += 1
				if tp.burning:
					# Plume & wake head stay 100% visible at ALL ranges inside the frustum cone.
					var in_cone := d2 <= 250000.0 or rel.dot(cfwd) >= sqrt(d2) * cos_cone - 60.0
					if in_cone:
						_torp_plume_mm.set_instance_transform(pi, Transform3D(gb * _TORP_PLUME_BASIS, ip + gb * _TORP_PLUME_OFF))
						pi += 1
					if tp._wake_t >= 0.0:
						_torp_wake_mm.set_instance_transform(wi, Transform3D(Basis(tp._wake_drift, Vector3.UP, Vector3.BACK), ip + gb * _TORP_WAKE_OFF))
						_torp_wake_mm.set_instance_custom_data(wi, Color(tp._wake_at.x, tp._wake_at.y, tp._wake_at.z, tp._wake_t))
						wi += 1
		_torp_body_mm.visible_instance_count = bi
		_torp_body_mmi.visible = bi > 0
		_torp_plume_mm.visible_instance_count = pi
		_torp_plume_mmi.visible = pi > 0
		_torp_wake_mm.visible_instance_count = wi
		_torp_wake_mmi.visible = wi > 0
	elif is_instance_valid(_torp_plume_mmi):
		_torp_body_mm.visible_instance_count = 0; _torp_body_mmi.visible = false
		_torp_plume_mm.visible_instance_count = 0; _torp_plume_mmi.visible = false
		_torp_wake_mm.visible_instance_count = 0; _torp_wake_mmi.visible = false
		_lod_torp_synced_n = 0

	var plume_lod_r := PLUME_LOD_DIST * zoom_scale
	var outer_r := OUTER_RANGE * zoom_scale
	var s2_r := minf(7500.0 * zoom_scale, 13000.0)
	var s2_r_sq := s2_r * s2_r
	ShipBuilder.set_view_zoom(zoom_scale)
	var glow_count := 0
	var ph_cnt := 0
	var pl_cnt := 0
	var fl_cnt := 0
	var pooled_drives := ShipBuilder.compatibility_effects or Game.squadrons >= 10
	if pooled_drives:
		_ensure_drive_pools(battle)
	_light_cands.clear()
	var sun: DirectionalLight3D = battle.detail_sun
	var lens := vp.get_camera_3d() if vp != null else null
	var eye := lens.global_position if lens != null else cp
	var nearest := CLOSE_SHADOW_RANGE
	var single_eye := eye == cp

	var hero_subj: Node = battle.director.active_subject() if (battle.observer and battle.director != null) else battle.player
	var obs_scene: Array = battle.director._scene if (battle.observer and battle.director != null) else []
	var bsn: int = battle.ships.size()
	var super_n := bsn >= 600
	if not _lod_nat_checked:
		_lod_nat_checked = true
		_lod_has_nat = OS.get_environment("FLIP_NO_NATIVE") != "1" \
			and ClassDB.class_exists(&"FleetBroadphase") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"lod_step_fleet") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"lod_get_buf")
		_lod_has_near_nat = _lod_has_nat and ClassDB.class_has_method(&"FleetBroadphase", &"lod_eval_near")
	var use_nat_lod: bool = super_n and pooled_drives and _lod_has_nat and battle._batch != null and battle._batch.fleet_pose_valid
	if use_nat_lod and _lod_inited_bid != bid:
		use_nat_lod = _init_native_lod(battle, bid)

	if use_nat_lod:
		# Sparse sync: flush dirty ships immediately on any draw frame; gate the rotating
		# 1/32 safety slice to physics-tick boundaries (30 Hz instead of 120 Hz).
		var ships_arr: Array[Ship] = battle.ships
		var dn := _dirty_ships.size()
		var do_slice := cur_pf != _lod_last_sync_pf
		if dn > 0 or do_slice:
			_sync_ids.resize(0); _sync_fl.resize(0); _sync_dmg.resize(0)
			if dn > 0:
				for k in dn:
					var ds := _dirty_ships[k]
					if ds != null and ds.battle_idx >= 0:
						_sync_ids.append(ds.battle_idx)
						_sync_fl.append(_ship_lod_flags(ds))
						_sync_dmg.append(ds._vis_drive_dmg)
				_dirty_ships.clear()
				_dirty_set.clear()
			if do_slice:
				_lod_last_sync_pf = cur_pf
				var slice_off := _lod_sync_cursor & 31
				_lod_sync_cursor += 1
				for si in range(slice_off, bsn, 32):
					var ss := ships_arr[si]
					_sync_ids.append(si)
					_sync_fl.append(_ship_lod_flags(ss))
					_sync_dmg.append(ss._vis_drive_dmg)
			if not _sync_ids.is_empty():
				ClassDB.class_call_static(&"FleetBroadphase", &"lod_sync_ships", _sync_ids, _sync_fl, _sync_dmg)
		var hero_idx: int = hero_subj.battle_idx if (hero_subj is Ship) else -1
		var frac := Engine.get_physics_interpolation_fraction()
		var res_l: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"lod_step_fleet",
			cp, cfwd, cos_cone, frac, zoom_scale, plume_lod_r, 3200.0, hero_idx, 1 if single_eye else 0)
		if res_l is PackedInt32Array and (res_l as PackedInt32Array).size() >= 7:
			var hdr: PackedInt32Array = res_l
			var n_near := hdr[0]
			var n_vis := hdr[1]
			var n_tog := hdr[2]
			ph_cnt = hdr[3]
			pl_cnt = hdr[4]
			fl_cnt = hdr[5]
			var n_cls := hdr[6]
			var off_l := 7 + n_cls
			near_node_ships = hdr.slice(off_l, off_l + n_near)
			off_l += n_near
			visible_ships = hdr.slice(off_l, off_l + n_vis)
			off_l += n_vis
			_vis_battle_id = bid
			# Apply MultiMesh enter/exit toggles this frame.
			# Prioritize hero & truly in-frustum wounded promotions so off-screen padded-cone
			# ships can never starve visible hulls into displaying an intact mesh on promotion.
			var frust_planes: Array[Plane] = []
			var promo_wounded: Array = []
			for tk in n_tog:
				var tid := hdr[off_l + tk]
				if tid >= 0:
					var s := ships_arr[tid]
					s._lod_mm_active = true
					s._lod_far = true
					s._lod_in_view = false
					s._lod_promo_pending = false
					s._xf_stale = true
					if s._proc_interp_hold:
						s._proc_interp_hold = false
						s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
					if is_instance_valid(s.hull_mesh):
						s.hull_mesh.visible = false
					if s._tear_glow != null and is_instance_valid(s._tear_glow):
						s._tear_glow.visible = false
					if s._lod_shadow:
						s._lod_shadow = false
						if is_instance_valid(s.hull_mesh):
							s.hull_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					if s._lod_pdc:
						_set_ship_pdc_vis(s, false)
					if s._lod_rail:
						_set_ship_rail_vis(s, false)
					if s._lod_rcs:
						s._lod_rcs = false
						if s._rcs_fx != null:
							s._rcs_fx.set_lod_enabled(false)
					if s.lod_near or s.lod_drive_light or s._drive_light_fade > 0.0:
						s.set_lod(false, false, 0.0, 0.0)
				else:
					var si := -tid - 1
					var s := ships_arr[si]
					s._lod_mm_active = false
					s._lod_far = false
					s._lod_in_view = true
					s._xf_stale = true
					s._prev_stale = true
					battle._batch.sync_ship_pose(s, true)
					if s._proc_interp_hold and not _hold_ships.has(s):
						_hold_ships.append(s)
					if s.structure != null and s._chunk_rev > s._uploaded_chunk_rev:
						var lost_p := s.structure.attached_lost_chunks()
						if lost_p.is_empty():
							if s._uploaded_mask != s.structure.attached and is_instance_valid(s.hull_mesh):
								s.hull_mesh.mesh = ShipBuilder.section_mesh(s.def, s.structure.attached, s._full_mask, false, true, s)
								if not s.alive:
									ShipBuilder.darken_hull(s.def, s.structure.attached, s.hull_mesh)
								s._uploaded_mask = s.structure.attached
								s._uploaded_chunk_stage = 2
								s._uploaded_extra = {}
								s._uploaded_tear = []
								s._uploaded_skin = {}
								s._prov_skin = {}
								s._prov_skin_chunks = {}
							s._uploaded_chunk_rev = s._chunk_rev
						elif is_instance_valid(s.hull_mesh):
							if frust_planes.is_empty():
								frust_planes = cam.get_frustum()
							var ip_p := s.get_interpolated_pose().origin
							var d2_p := ip_p.distance_squared_to(cp)
							var is_hero_p := s == hero_subj
							var in_frust_p := is_hero_p or d2_p < s.radius * s.radius * 9.0 or _sphere_in_frustum(frust_planes, ip_p, s.radius * 1.25)
							promo_wounded.append([0 if is_hero_p else (1 if in_frust_p else 2), d2_p, s, lost_p, in_frust_p])
					if is_instance_valid(s.hull_mesh):
						s.hull_mesh.visible = true
					if s._tear_glow != null and is_instance_valid(s._tear_glow):
						s._tear_glow.visible = true
					if s.sim_pos.distance_squared_to(cp) < 25000000.0:
						ShipBuilder._ORBITAL_LENS.suppress_shutter(2)
			if not promo_wounded.is_empty():
				if promo_wounded.size() > 1:
					promo_wounded.sort_custom(func(a, b): return (a[0] < b[0]) if a[0] != b[0] else (a[1] < b[1]))
				for pw: Array in promo_wounded:
					var s_pw: Ship = pw[2]
					var lost_pw: PackedInt32Array = pw[3]
					var in_frust_pw: bool = pw[4]
					if in_frust_pw:
						_apply_sync_provisional_cut(s_pw, lost_pw)
					else:
						s_pw._lod_promo_pending = true
						mark_ship_dirty(s_pw)
						if not ShipBuilder.has_pending_instance_fracture(s_pw):
							ShipBuilder.request_instance_fracture(s_pw.def, s_pw.structure.attached, lost_pw,
								s_pw.hull_mesh, s_pw._tear_glow, s_pw, s_pw._chunk_rev, not s_pw.alive)
			# Bulk-upload MultiMesh buffers directly from C++ (0 GDScript transform loops!).
			for ci in n_cls:
				_upload_lod_mm(_hull_mms[ci], _hull_mmis[ci], ci, hdr[7 + ci])
			_upload_lod_mm(_plume_hi_mm, _plume_hi_mmi, -1, ph_cnt)
			_upload_lod_mm(_plume_lo_mm, _plume_lo_mmi, -2, pl_cnt)
			_upload_lod_mm(_flare_mm, _flare_mmi, -3, fl_cnt)
			# Run close/damaged Node3D LOD (turrets, RCS, shadows, Stage-2 fractures, lights).
			# Wave-3 Pillar 4B: C++ lod_eval_near evaluates all near_node_ships and emits ONLY
			# changed LOD deltas, active light candidates, distant rail-pose rigs, specials & sun-near!
			var near_handled := false
			if _lod_has_near_nat and n_near > 0:
				var kt_now: int = battle._batch._kin_tick
				if kt_now != _last_near_kin_tick:
					_last_near_kin_tick = kt_now
					for ni in n_near:
						var sn_p := ships_arr[near_node_ships[ni]]
						sn_p._lod_far = false
						sn_p._lod_in_view = true
						if sn_p._proc_interp_hold or sn_p._xf_stale or sn_p._prev_stale or sn_p._pose_tick != kt_now:
							battle._batch.sync_ship_pose(sn_p, true)
							if sn_p._proc_interp_hold and not _hold_ships.has(sn_p):
								_hold_ships.append(sn_p)
				elif not _hold_ships.is_empty():
					var hi_w := 0
					for hi_r in _hold_ships.size():
						var hs := _hold_ships[hi_r]
						if is_instance_valid(hs) and hs._proc_interp_hold and not hs._lod_mm_active:
							battle._batch.sync_ship_pose(hs, true)
							if hs._proc_interp_hold:
								_hold_ships[hi_w] = hs
								hi_w += 1
					_hold_ships.resize(hi_w)
				var nr_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"lod_eval_near",
					cp, cfwd, eye, cos_cone, zoom_scale, shadow_zoom,
					1 if single_eye else 0, 1 if sun != null else 0, 1 if lens == cam else 0,
					DRIVE_LIGHT_RANGE, CLOSE_SHADOW_RANGE)
				if nr_v is PackedFloat32Array and (nr_v as PackedFloat32Array).size() >= 5:
					near_handled = true
					var nr: PackedFloat32Array = nr_v
					var n_del := int(nr[0])
					var n_lgt := int(nr[1])
					var n_rp := int(nr[2])
					var n_sp := int(nr[3])
					var n_sun := int(nr[4])
					var np := 5
					for _di in n_del:
						var sd := ships_arr[int(nr[np])]
						var nb := int(nr[np + 1])
						np += 2
						var w_sh := (nb & 1) != 0
						if w_sh != sd._lod_shadow:
							sd._lod_shadow = w_sh
							if is_instance_valid(sd.hull_mesh):
								sd.hull_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if w_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						var w_pdc := (nb & 2) != 0
						if w_pdc != sd._lod_pdc:
							_set_ship_pdc_vis(sd, w_pdc)
						var w_rail := (nb & 4) != 0
						if w_rail != sd._lod_rail:
							_set_ship_rail_vis(sd, w_rail)
						var w_rcs := (nb & 8) != 0
						if w_rcs != sd._lod_rcs:
							sd._lod_rcs = w_rcs
							if sd._rcs_fx != null:
								sd._rcs_fx.set_lod_enabled(w_rcs)
					_active_light_seen.clear()
					for _li in n_lgt:
						var sl := ships_arr[int(nr[np])]
						var ldist2 := nr[np + 1]
						var s_near := nr[np + 2] > 0.5
						var lfade := nr[np + 3]
						np += 4
						_active_light_seen[sl] = true
						if lfade > 0.01:
							_light_cands.append([ldist2, sl, s_near, lfade])
						elif sl.lod_near != s_near or sl.lod_drive_light or sl._drive_light_fade > 0.0:
							sl.set_lod(s_near, false, 0.0, dt)
					for _ri in n_rp:
						var sr := ships_arr[int(nr[np])]
						np += 1
						for r in sr.railguns:
							var rig: TurretRig = r.rig()
							if rig != null:
								rig.pose(r.aim_local)
					for _si in n_sp:
						var sp_s := ships_arr[int(nr[np])]
						var sp_d2 := nr[np + 1]
						var sp_iv := nr[np + 2] > 0.5
						np += 3
						if sp_s._lod_promo_pending and sp_s.structure != null and sp_s._chunk_rev > sp_s._uploaded_chunk_rev and is_instance_valid(sp_s.hull_mesh):
							var lost_n := sp_s.structure.attached_lost_chunks()
							if lost_n.is_empty():
								if sp_s._uploaded_mask != sp_s.structure.attached:
									sp_s.hull_mesh.mesh = ShipBuilder.section_mesh(sp_s.def, sp_s.structure.attached, sp_s._full_mask, false, true, sp_s)
									if not sp_s.alive:
										ShipBuilder.darken_hull(sp_s.def, sp_s.structure.attached, sp_s.hull_mesh)
									sp_s._uploaded_mask = sp_s.structure.attached
									sp_s._uploaded_chunk_stage = 2
									sp_s._uploaded_extra = {}
									sp_s._uploaded_tear = []
									sp_s._uploaded_skin = {}
									sp_s._prov_skin = {}
									sp_s._prov_skin_chunks = {}
								sp_s._uploaded_chunk_rev = sp_s._chunk_rev
								sp_s._lod_promo_pending = false
								mark_ship_dirty(sp_s)
							elif sp_s == hero_subj or sp_d2 < sp_s.radius * sp_s.radius * 9.0:
								_apply_sync_provisional_cut(sp_s, lost_n)
							else:
								if frust_planes.is_empty():
									frust_planes = cam.get_frustum()
								if _sphere_in_frustum(frust_planes, sp_s.get_interpolated_pose().origin, sp_s.radius * 1.25):
									_apply_sync_provisional_cut(sp_s, lost_n)
						elif sp_s._lod_promo_pending:
							sp_s._lod_promo_pending = false
							mark_ship_dirty(sp_s)
						if sp_s._uploaded_chunk_stage == 1 and sp_s._uploaded_chunk_rev == sp_s._chunk_rev and not sp_s._visible_holes.is_empty():
							if (sp_s == hero_subj or (sp_iv and sp_d2 < s2_r_sq) or (not obs_scene.is_empty() and obs_scene.has(sp_s))) \
									and not ShipBuilder.has_pending_instance_fracture(sp_s, true):
								sp_s.request_stage2_upgrade()
					if sun != null and nearest > 0.0:
						for _ui in n_sun:
							var su := ships_arr[int(nr[np])]
							var u_ld2 := nr[np + 1]
							np += 2
							var u_reach := su.radius + nearest
							if u_ld2 < u_reach * u_reach:
								var u_local := su.sim_inv_basis * (eye - su.sim_pos)
								var u_box := su.hull_bounds
								nearest = minf(nearest, u_local.distance_to(u_local.clamp(u_box.position, u_box.end)))
					# Fade out any previously active drive lights no longer in v_lights.
					if not _active_light_ships.is_empty():
						var lw := 0
						for lr_i in _active_light_ships.size():
							var al_s := _active_light_ships[lr_i]
							if not is_instance_valid(al_s) or al_s._lod_mm_active:
								continue
							if not _active_light_seen.has(al_s):
								if al_s.lod_drive_light or al_s._drive_light_fade > 0.0:
									al_s.set_lod(al_s.lod_near, false, 0.0, dt)
							if al_s.lod_drive_light or al_s._drive_light_fade > 0.0:
								_active_light_ships[lw] = al_s
								lw += 1
						_active_light_ships.resize(lw)
			if not near_handled:
				for ni in n_near:
					var si := near_node_ships[ni]
					var ship := ships_arr[si]
					ship._lod_far = false
					ship._lod_in_view = true
					if ship._proc_interp_hold or ship._xf_stale or ship._prev_stale or ship._pose_tick != battle._batch._kin_tick:
						battle._batch.sync_ship_pose(ship, true)
					var pos := ship.sim_pos
					var rel := pos - cp
					var dist_sq := rel.length_squared()
					var rad := ship.radius
					var shown := ship.visible
					var lamp_dist := dist_sq if single_eye else eye.distance_squared_to(pos)
					if sun != null and shown and nearest > 0.0:
						var reach := rad + nearest
						if lamp_dist < reach * reach:
							var local := ship.sim_inv_basis * (eye - pos)
							var box := ship.hull_bounds
							nearest = minf(nearest, local.distance_to(local.clamp(box.position, box.end)))
					var dot_fwd := rel.dot(cfwd)
					var near_cam_r := rad * 2.5
					var in_view := true
					if dist_sq > near_cam_r * near_cam_r:
						var dist := sqrt(dist_sq)
						if dot_fwd < dist * cos_cone - rad * 1.6:
							in_view = false
					if ship._lod_promo_pending and ship.structure != null and ship._chunk_rev > ship._uploaded_chunk_rev and is_instance_valid(ship.hull_mesh):
						var lost_n := ship.structure.attached_lost_chunks()
						if lost_n.is_empty():
							if ship._uploaded_mask != ship.structure.attached:
								ship.hull_mesh.mesh = ShipBuilder.section_mesh(ship.def, ship.structure.attached, ship._full_mask, false, true, ship)
								if not ship.alive:
									ShipBuilder.darken_hull(ship.def, ship.structure.attached, ship.hull_mesh)
								ship._uploaded_mask = ship.structure.attached
								ship._uploaded_chunk_stage = 2
								ship._uploaded_extra = {}
								ship._uploaded_tear = []
								ship._uploaded_skin = {}
								ship._prov_skin = {}
								ship._prov_skin_chunks = {}
							ship._uploaded_chunk_rev = ship._chunk_rev
							ship._lod_promo_pending = false
						elif ship == hero_subj or dist_sq < rad * rad * 9.0:
							_apply_sync_provisional_cut(ship, lost_n)
						else:
							if frust_planes.is_empty():
								frust_planes = cam.get_frustum()
							if _sphere_in_frustum(frust_planes, ship.get_interpolated_pose().origin, rad * 1.25):
								_apply_sync_provisional_cut(ship, lost_n)
					elif ship._lod_promo_pending:
						ship._lod_promo_pending = false
					if ship._uploaded_chunk_stage == 1 and ship._uploaded_chunk_rev == ship._chunk_rev and not ship._visible_holes.is_empty():
						if (ship == hero_subj or (in_view and dist_sq < s2_r_sq) or (not obs_scene.is_empty() and obs_scene.has(ship))) \
								and not ShipBuilder.has_pending_instance_fracture(ship, true):
							ship.request_stage2_upgrade()
					var mega_lod := ships_arr.size() >= 600
					var sh_base := 2200.0 if mega_lod else SHADOW_MAX_DIST
					var sh_r := (sh_base * shadow_zoom + rad) * (1.08 if ship._lod_shadow else 1.0)
					var want_shadow := shown and in_view and dist_sq <= sh_r * sh_r
					if want_shadow != ship._lod_shadow:
						ship._lod_shadow = want_shadow
						ship.hull_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					var pdc_r := (clampf(ship.length * 10.0, 1800.0, 2800.0) if mega_lod else clampf(ship.length * 14.0, 2600.0, 4200.0)) * zoom_scale * (1.08 if ship._lod_pdc else 1.0)
					var want_pdc := shown and in_view and dist_sq <= pdc_r * pdc_r
					if want_pdc != ship._lod_pdc:
						_set_ship_pdc_vis(ship, want_pdc)
					var rail_r := (clampf(ship.length * 18.0, 4200.0, 8500.0) if mega_lod else clampf(ship.length * 28.0, 6000.0, OUTER_RANGE)) * zoom_scale * (1.08 if ship._lod_rail else 1.0)
					var want_rail := shown and in_view and dist_sq <= rail_r * rail_r
					if want_rail != ship._lod_rail:
						_set_ship_rail_vis(ship, want_rail)
					var rcs_r := clampf(ship.length * 24.0, 3200.0, 6000.0) * zoom_scale * (1.08 if ship._lod_rcs else 1.0)
					var want_rcs := ship.alive and shown and in_view and dist_sq <= rcs_r * rcs_r
					if want_rcs != ship._lod_rcs:
						ship._lod_rcs = want_rcs
						if ship._rcs_fx != null:
							ship._rcs_fx.set_lod_enabled(want_rcs)
					var ship_near := want_pdc or want_rcs
					if want_rail and not ship_near:
						for r in ship.railguns:
							var rig: TurretRig = r.rig()
							if rig != null:
								rig.pose(r.aim_local)
					var lr := DRIVE_LIGHT_RANGE + rad
					if ship.alive and shown and ship._vis_lit and lamp_dist <= lr * lr and not ship._plumes.is_empty() \
							and (lens != cam or dot_fwd > -rad * 2.5):
						var ldist := sqrt(lamp_dist)
						var lfade := 1.0 - smoothstep(DRIVE_LIGHT_RANGE * 0.62, lr, ldist)
						if lfade > 0.01:
							_light_cands.append([lamp_dist, ship, ship_near, lfade])
						elif ship.lod_near != ship_near or ship.lod_drive_light or ship._drive_light_fade > 0.0:
							ship.set_lod(ship_near, false, 0.0, dt)
					elif ship.lod_near != ship_near or ship.lod_drive_light or ship._drive_light_fade > 0.0:
						ship.set_lod(ship_near, false, 0.0, dt)
			_update_pending_turrets()
			if sun != null:
				_fit_shadows(sun, nearest, shadow_zoom)
			var nc_n := _light_cands.size()
			if nc_n > 1:
				_light_cands.sort_custom(func(a, b): return a[0] < b[0])
			var rem_l := MAX_DRIVE_LIGHTS if (ShipBuilder.compatibility_effects or OS.has_feature("mobile")) else MAX_DRIVE_LIGHTS_FWD
			for c: Array in _light_cands:
				var c_ship: Ship = c[1]
				var cost := c_ship._plumes.size()
				var admit := cost <= rem_l
				if admit:
					rem_l -= cost
				c_ship.set_lod(c[2], admit, float(c[3]) if admit else 0.0, dt)
				if near_handled and (c_ship.lod_drive_light or c_ship._drive_light_fade > 0.0) and not _active_light_ships.has(c_ship):
					_active_light_ships.append(c_ship)
			_light_cands.clear()
			Prof.end(&"frame.lod", t0)
			return

	if super_n:
		visible_ships.resize(0)
		_vis_battle_id = bid
	var f_mod := frame & 3
	for si in bsn:
		var ship: Ship = battle.ships[si]
		var pos := ship.sim_pos
		var rel := pos - cp
		var dist_sq := rel.length_squared()
		var far_lim := outer_r * (0.94 if ship._lod_far else 1.04)
		var distant := dist_sq > far_lim * far_lim and single_eye and ship._instanced_plumes
		if distant and ship._lod_far:
			var d_in := rel.dot(cfwd) >= sqrt(dist_sq) * cos_cone - ship.radius * 3.0
			ship._lod_in_view = d_in and dist_sq <= 400000000.0
			if super_n and ship._lod_in_view:
				visible_ships.append(si)
				if ship._xf_stale:
					ship.transform = Transform3D(ship.sim_basis, ship.sim_pos)
					ship.prev_basis = ship.sim_basis
					ship.reset_physics_interpolation()
					ship._xf_stale = false
			if d_in and ship._pooled_drives and ship.visible and ship._vis_lit and not ship._plumes.is_empty():
				var res_c := _emit_pooled_drives(ship, true, ph_cnt, pl_cnt, fl_cnt)
				ph_cnt = res_c.x; pl_cnt = res_c.y; fl_cnt = res_c.z
			continue
		ship._lod_far = distant
		var rad := ship.radius
		var shown := ship.visible
		var lamp_dist := dist_sq if single_eye else eye.distance_squared_to(pos)
		if sun != null and shown and nearest > 0.0:
			var reach := rad + nearest
			if lamp_dist < reach * reach:
				var local := ship.sim_inv_basis * (eye - pos)
				var box := ship.hull_bounds
				nearest = minf(nearest, local.distance_to(local.clamp(box.position, box.end)))
		var dot_fwd := rel.dot(cfwd)
		var near_cam_r := rad * 2.5
		var in_view := true
		if dist_sq > near_cam_r * near_cam_r:
			var dist := sqrt(dist_sq)
			if dot_fwd < dist * cos_cone - rad * 1.6:
				in_view = false
		ship._lod_in_view = in_view or dist_sq <= 12250000.0
		if super_n and ship._lod_in_view:
			visible_ships.append(si)
			if ship._xf_stale:
				ship.transform = Transform3D(ship.sim_basis, ship.sim_pos)
				ship.prev_basis = ship.sim_basis
				ship.reset_physics_interpolation()
				ship._xf_stale = false
		if ship._uploaded_chunk_stage == 1 and ship._uploaded_chunk_rev == ship._chunk_rev and not ship._visible_holes.is_empty():
			if (ship == hero_subj or (in_view and dist_sq < s2_r_sq) or (not obs_scene.is_empty() and obs_scene.has(ship))) \
					and not ShipBuilder.has_pending_instance_fracture(ship, true):
				ship.request_stage2_upgrade()

		# In 500v500 super-fleets, stagger far (> 4 km) non-drive LOD hysteresis to 15 Hz.
		if super_n and dist_sq > 16000000.0 and (si & 3) != f_mod and not ship._lod_pdc and not ship._lod_rcs and not ship._lod_shadow:
			if ship._pooled_drives and shown and in_view and ship._vis_lit and not ship._plumes.is_empty():
				var res_s := _emit_pooled_drives(ship, dist_sq > plume_lod_r * plume_lod_r, ph_cnt, pl_cnt, fl_cnt)
				ph_cnt = res_s.x; pl_cnt = res_s.y; fl_cnt = res_s.z
			continue

		# 1. Directional shadow casting only inside the sun's shadow range (with FOV zoom & hysteresis).
		var sh_r := (SHADOW_MAX_DIST * shadow_zoom + rad) * (1.08 if ship._lod_shadow else 1.0)
		var want_shadow := shown and in_view and dist_sq <= sh_r * sh_r
		if want_shadow != ship._lod_shadow:
			ship._lod_shadow = want_shadow
			ship.hull_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 2. Sub-pixel PDC turret rig culling (tracers in ProjectileManager stay 100% visible).
		var pdc_r := clampf(ship.length * 14.0, 2600.0, 4200.0) * zoom_scale * (1.08 if ship._lod_pdc else 1.0)
		var want_pdc := shown and in_view and dist_sq <= pdc_r * pdc_r
		if want_pdc != ship._lod_pdc:
			_set_ship_pdc_vis(ship, want_pdc)

		# 3. Railgun turret rig culling at longer range (large capital mounts).
		var rail_r := clampf(ship.length * 28.0, 6000.0, OUTER_RANGE) * zoom_scale * (1.08 if ship._lod_rail else 1.0)
		var want_rail := shown and in_view and dist_sq <= rail_r * rail_r
		if want_rail != ship._lod_rail:
			_set_ship_rail_vis(ship, want_rail)

		# 4. Cold-gas RCS MultiMesh culling beyond ~3.2-6 km * zoom or off-screen.
		var rcs_r := clampf(ship.length * 24.0, 3200.0, 6000.0) * zoom_scale * (1.08 if ship._lod_rcs else 1.0)
		var want_rcs := ship.alive and shown and in_view and dist_sq <= rcs_r * rcs_r
		if want_rcs != ship._lod_rcs:
			ship._lod_rcs = want_rcs
			if ship._rcs_fx != null:
				ship._rcs_fx.set_lod_enabled(want_rcs)

		var ship_near := want_pdc or want_rcs
		# Keep mid-range visible capital railgun turrets traversing smoothly even
		# when ship_near is false (6-12 km band where PDCs/RCS are culled).
		if want_rail and not ship_near:
			for r in ship.railguns:
				var rig: TurretRig = r.rig()
				if rig != null:
					rig.pose(r.aim_local)

		# 5. Epstein drive plumes, flares & nozzle glows: 100% visible at ALL ranges!
		var p_lim := plume_lod_r * (0.94 if ship._lod_plume_lo else 1.06)
		var want_lo := dist_sq > p_lim * p_lim
		if ship._pooled_drives:
			if shown and in_view and ship._vis_lit and not ship._plumes.is_empty():
				var res_c := _emit_pooled_drives(ship, want_lo, ph_cnt, pl_cnt, fl_cnt)
				ph_cnt = res_c.x; pl_cnt = res_c.y; fl_cnt = res_c.z
		elif want_lo != ship._lod_plume_lo:
			ship._lod_plume_lo = want_lo
			for p in ship._plumes:
				var plume: MeshInstance3D = p[0]
				if plume != null:
					plume.mesh = ShipBuilder.plume_mesh(float(p[2]), want_lo)

		# Batch Sprite3D nozzle glows into 1 MultiMesh draw call while preserving exact look.
		if not ship._instanced_plumes and shown and ship._vis_lit and not ship._plumes.is_empty():
			var have_xf := false
			var xf_interp := Transform3D.IDENTITY
			for p in ship._plumes:
				var glow: Node3D = p[1]
				if glow is Sprite3D:
					if glow.visible:
						glow.visible = false
					if in_view and glow_count < MAX_GLOW_INSTANCES:
						if not have_xf:
							have_xf = true
							xf_interp = ship.get_global_transform_interpolated()
							if not is_instance_valid(_glow_mmi):
								_create_glow_pool(battle)
						var wp := xf_interp * glow.position
						var sz := float(p[2]) * 2.6
						_glow_mm.set_instance_transform(glow_count, Transform3D(Basis(Vector3(sz, 0.0, 0.0), Vector3.UP, Vector3.BACK), wp))
						_glow_mm.set_instance_custom_data(glow_count, _glow_lin_color)
						glow_count += 1

		# 6. Collect OmniLight3D budget candidates (nearest burning ships within 3.5 km).
		var lr := DRIVE_LIGHT_RANGE + rad
		if ship.alive and shown and ship._vis_lit and lamp_dist <= lr * lr and not ship._plumes.is_empty() \
				and (lens != cam or dot_fwd > -rad * 2.5):
			var ldist := sqrt(lamp_dist)
			var lfade := 1.0 - smoothstep(DRIVE_LIGHT_RANGE * 0.62, lr, ldist)
			if lfade > 0.01:
				_light_cands.append([lamp_dist, ship, ship_near, lfade])
			elif ship.lod_near != ship_near or ship.lod_drive_light or ship._drive_light_fade > 0.0:
				ship.set_lod(ship_near, false, 0.0, dt)
		elif ship.lod_near != ship_near or ship.lod_drive_light or ship._drive_light_fade > 0.0:
			ship.set_lod(ship_near, false, 0.0, dt)

	_update_pending_turrets()
	if sun != null:
		_fit_shadows(sun, nearest, shadow_zoom)
	if is_instance_valid(_glow_mmi):
		_glow_mm.visible_instance_count = glow_count
		_glow_mmi.visible = glow_count > 0
	if pooled_drives and is_instance_valid(_plume_hi_mmi):
		_plume_hi_mm.visible_instance_count = ph_cnt
		_plume_hi_mmi.visible = ph_cnt > 0
		_plume_lo_mm.visible_instance_count = pl_cnt
		_plume_lo_mmi.visible = pl_cnt > 0
		_flare_mm.visible_instance_count = fl_cnt
		_flare_mmi.visible = fl_cnt > 0

	var nc := _light_cands.size()
	if nc > 1:
		_light_cands.sort_custom(func(a, b): return a[0] < b[0])
	# Admit whole clusters. Never light just half of a visible stern.
	var remaining := MAX_DRIVE_LIGHTS if (ShipBuilder.compatibility_effects or OS.has_feature("mobile")) else MAX_DRIVE_LIGHTS_FWD
	for c: Array in _light_cands:
		var c_ship: Ship = c[1]
		var cost := c_ship._plumes.size()
		var admit := cost <= remaining
		if admit:
			remaining -= cost
		c_ship.set_lod(c[2], admit, float(c[3]) if admit else 0.0, dt)
	_light_cands.clear()

	Prof.end(&"frame.lod", t0)


static func _emit_pooled_drives(ship: Ship, low_detail: bool, ph_cnt: int, pl_cnt: int, fl_cnt: int) -> Vector3i:
	var frac := Engine.get_physics_interpolation_fraction()
	var ib: Basis = Basis(ship.prev_basis.get_rotation_quaternion().slerp(ship.sim_basis.get_rotation_quaternion(), frac)) if ship.prev_basis != ship.sim_basis else ship.sim_basis
	var xf := Transform3D(ib, ship.prev_position.lerp(ship.sim_pos, frac))
	var t := ship._vis_throttle
	var dmg := ship._vis_drive_dmg
	var show_flare := ship._vis_flare
	var flare_t := clampf((t - 0.16) / 0.84, 0.0, 1.0)
	var glow_alpha := clampf(0.45 + t * 0.85, 0.0, 1.0)
	var fe := pow(flare_t, 1.15) * (1.24 - dmg * 0.65) if show_flare else 0.0
	var intensity := clampf(0.32 + t * 0.68, 0.0, 1.05)
	var glin := ship._drive_tint * glow_alpha
	var flin := Color(0.36 * fe, 0.70 * fe, 1.0 * fe, 1.0).srgb_to_linear() if show_flare else Color.BLACK
	var pseed := ship._plume_seed
	var np := ship._plumes.size()
	if low_detail:
		_ensure_cap(_plume_lo_mm, pl_cnt + np)
	else:
		_ensure_cap(_plume_hi_mm, ph_cnt + np)
	_ensure_cap(_flare_mm, fl_cnt + np * (2 if show_flare else 1))
	for p in ship._plumes:
		var r: float = p[2]
		var dp: Vector3 = p[8]
		var plen := r * (7.0 + 26.0 * t)
		var bseed := pseed + dp.x * 0.091 + dp.y * 0.137
		var p_xf := xf * Transform3D(Basis(Vector3(r, 0.0, 0.0), Vector3(0.0, 0.0, -plen), Vector3(0.0, r, 0.0)), dp + Vector3.BACK * (plen * 0.5))
		var p_cust := Color(intensity, t, dmg, bseed)
		if low_detail:
			_plume_lo_mm.set_instance_transform(pl_cnt, p_xf)
			_plume_lo_mm.set_instance_custom_data(pl_cnt, p_cust)
			pl_cnt += 1
		else:
			_plume_hi_mm.set_instance_transform(ph_cnt, p_xf)
			_plume_hi_mm.set_instance_custom_data(ph_cnt, p_cust)
			ph_cnt += 1
		var g_sz := r * 2.6
		_flare_mm.set_instance_transform(fl_cnt, xf * Transform3D(Basis(Vector3(g_sz, 0.0, 0.0), Vector3(0.0, g_sz, 0.0), Vector3.BACK), dp))
		_flare_mm.set_instance_custom_data(fl_cnt, Color(glin.r, glin.g, glin.b, bseed))
		fl_cnt += 1
		if show_flare:
			var fsx := r * (5.0 + 9.0 * flare_t)
			var fsy := r * (0.09 + 0.085 * flare_t)
			_flare_mm.set_instance_transform(fl_cnt, xf * Transform3D(Basis(Vector3(fsx, 0.0, 0.0), Vector3(0.0, fsy, 0.0), Vector3.BACK), dp))
			_flare_mm.set_instance_custom_data(fl_cnt, Color(flin.r, flin.g, flin.b, 0.0))
			fl_cnt += 1
	return Vector3i(ph_cnt, pl_cnt, fl_cnt)
