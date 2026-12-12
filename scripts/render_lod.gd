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
const DRIVE_LIGHT_RANGE := 3500.0
const PLUME_LOD_DIST := 4500.0
const SHADOW_MAX_DIST := 2600.0
const CLOSE_SHADOW_RANGE := 46.0
const TORP_BODY_RANGE := 2500.0
const MAX_GLOW_INSTANCES := 1024

static var _last_frame := -1
static var _last_battle_id := 0
# ship instance_id -> [manage_params, pdc_vis, rail_vis, rcs_vis, shadow_on, plume_lo,
#                      last_t, last_dmg, seed_val, light_on, last_lod_near]
static var _ship_st: Dictionary = {}
static var _torp_init: Dictionary = {}
static var _light_cands: Array = []
static var _glow_mmi: MultiMeshInstance3D = null
static var _glow_mm: MultiMesh = null
static var _glow_mat: ShaderMaterial = null
static var _glow_lin_color := Color(0.82 * 2.2, 0.92 * 2.2, 1.0 * 2.2, 1.0).srgb_to_linear()


static func _reset(battle_id: int) -> void:
	_last_battle_id = battle_id
	_ship_st.clear()
	_torp_init.clear()
	_light_cands.clear()
	_glow_mmi = null
	_glow_mm = null


## Releases all static node/resource references during scene exit (before
## RenderingServer shuts down) so quit() and restarts exit cleanly with 0 errors.
static func cleanup() -> void:
	_last_frame = -1
	_last_battle_id = 0
	_ship_st.clear()
	_torp_init.clear()
	_light_cands.clear()
	_glow_mmi = null
	_glow_mm = null
	_glow_mat = null
	ShipBuilder.clear_render_cache()


static func _create_glow_pool(battle: Node) -> void:
	if _glow_mat == null:
		_glow_mat = ShaderMaterial.new()
		_glow_mat.shader = preload("res://shaders/drive_glow_pool.gdshader")
		_glow_mat.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
	var quad := ShipBuilder.unit_quad()
	_glow_mm = ShipBuilder.pooled_multimesh(quad, MAX_GLOW_INSTANCES, true)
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


static func _init_ship_visuals(ship: Ship, st: Array, epstein_mat: ShaderMaterial, flare_mat: ShaderMaterial) -> void:
	if ShipBuilder.compatibility_effects or not ship._instanced_plumes:
		st[0] = false
		return
	var seed_val: float = st[8]
	var swapped := false
	for p in ship._plumes:
		var plume: MeshInstance3D = p[0]
		if plume.material_override != epstein_mat:
			plume.material_override = epstein_mat
			plume.mesh = ShipBuilder.plume_mesh(float(p[2]), false)
			plume.set_instance_shader_parameter(&"params", Vector4(0.32, 0.0, 0.0, seed_val))
			swapped = true
		var flare: MeshInstance3D = p[5]
		if flare.material_override != flare_mat:
			flare.material_override = flare_mat
			flare.set_instance_shader_parameter(&"tint", Vector3.ZERO)
			swapped = true
	# st[0] = true only when RenderLod swapped legacy materials and must mirror
	# Ship._vis_throttle/_vis_drive_dmg/flare_mat into instance uniforms.
	st[0] = swapped


static func _apply_ship_lod(ship: Ship, st: Array, near: bool, light_on: bool) -> void:
	if near != st[10] or light_on != st[9]:
		st[10] = near
		st[9] = light_on
		ship.set_lod(near, light_on)


## The normal 75 m cascade is too coarse to resolve a centimeter-wide
## shadow at arm's length. Concentrate the existing maps near the lens
## on close passes. Leave the far limit and the fleet view unchanged.
static func _fit_shadows(sun: DirectionalLight3D, gap: float) -> void:
	var near_weight := 1.0 - smoothstep(5.0, CLOSE_SHADOW_RANGE, gap)
	var first := lerpf(0.025, 0.004, near_weight)
	# The default absolute epsilon would stop the last few millimetres
	# short of the original cascade on the way back out.
	if absf(sun.directional_shadow_split_1 - first) < 1e-8:
		return
	sun.directional_shadow_split_1 = first
	sun.directional_shadow_split_2 = lerpf(0.11, 0.025, near_weight)
	sun.directional_shadow_split_3 = lerpf(0.42, 0.21, near_weight)
	sun.shadow_blur = 1.0 + 0.52 * near_weight


## Updates dynamic visual LOD for all ships & torpedoes in `battle`. Safe to call
## multiple times per rendered frame (deduplicated via Engine.get_process_frames()).
static func update(battle: Node, _dt: float) -> void:
	if battle == null or not is_instance_valid(battle) or not battle.is_inside_tree():
		return
	var cam: Camera3D = battle.camera
	if cam == null or not is_instance_valid(cam):
		return
	var frame := Engine.get_process_frames()
	if frame == _last_frame:
		return
	_last_frame = frame
	var bid := battle.get_instance_id()
	if bid != _last_battle_id:
		_reset(bid)
	var t0 := Prof.begin()

	# In observer mode (player == null), ensure the full-screen g-LOC vignette
	# ColorRect stays hidden so hint_screen_texture never triggers a screen copy.
	if battle.player == null and battle.hud != null and battle.hud._vignette != null and battle.hud._vignette.visible:
		battle.hud._vignette.visible = false

	# One-time culling setup for sub-pixel 0.55m torpedo body capsules (their
	# blazing golden plumes & wakes stay 100% visible at ALL ranges!).
	for t in battle.torpedoes:
		var tp: Node3D = t
		var tid := tp.get_instance_id()
		if not _torp_init.has(tid):
			_torp_init[tid] = true
			if tp.get_child_count() > 0:
				var body := tp.get_child(0) as MeshInstance3D
				if body != null:
					body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					body.visibility_range_end = TORP_BODY_RANGE
	if _torp_init.size() > 1024:
		_torp_init.clear()

	var cp := cam.global_position
	var cfwd := -cam.global_basis.z
	var vp := cam.get_viewport()
	var vp_sz := vp.get_visible_rect().size if vp != null else Vector2(1600.0, 900.0)
	var aspect := vp_sz.x / maxf(vp_sz.y, 1.0)
	var half_v := deg_to_rad(cam.fov * 0.5)
	var tv := tan(half_v)
	var th := tv * aspect
	var half_diag := atan(sqrt(tv * tv + th * th)) + deg_to_rad(8.0)
	var cos_cone := cos(minf(half_diag, PI * 0.49))

	var is_web := OS.has_feature("web")
	var epstein_mat: ShaderMaterial = null if is_web else ShipBuilder.epstein_plume_material()
	var flare_mat: ShaderMaterial = null if is_web else ShipBuilder.drive_flare_material()
	var plume_lod_sq := PLUME_LOD_DIST * PLUME_LOD_DIST
	var glow_count := 0
	_light_cands.clear()
	var sun: DirectionalLight3D = battle.detail_sun
	var lens := vp.get_camera_3d() if vp != null else null
	var eye := lens.global_position if lens != null else cp
	var nearest := CLOSE_SHADOW_RANGE

	for s in battle.ships:
		var ship: Ship = s
		var sid := ship.get_instance_id()
		var st: Array = _ship_st.get(sid, [])
		if st.is_empty():
			var seed_val := float(hash(ship.ship_name) & 1023) * 0.017
			st = [false, true, true, true, true, false, -2.0, -2.0, seed_val, true, true]
			_ship_st[sid] = st
			_init_ship_visuals(ship, st, epstein_mat, flare_mat)

		var rel := ship.position - cp
		var dist_sq := rel.length_squared()
		var rad := ship.radius
		if sun != null and ship.visible and nearest > 0.0:
			var reach := rad + nearest
			if eye.distance_squared_to(ship.position) < reach * reach:
				var local := ship.to_local(eye)
				var box := ship.hull_bounds
				nearest = minf(nearest, local.distance_to(local.clamp(box.position, box.end)))
		var dot_fwd := rel.dot(cfwd)
		var near_cam_r := rad * 2.5
		var in_view := true
		if dist_sq > near_cam_r * near_cam_r:
			var dist := sqrt(dist_sq)
			if dot_fwd < dist * cos_cone - rad * 1.6:
				in_view = false

		# 1. Directional shadow casting only inside the sun's shadow range.
		var sh_r := SHADOW_MAX_DIST + rad
		var want_shadow := ship.visible and in_view and dist_sq <= sh_r * sh_r
		if want_shadow != st[4]:
			st[4] = want_shadow
			ship.hull_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 2. Sub-pixel PDC turret rig culling (tracers in ProjectileManager stay 100% visible).
		var pdc_r := clampf(ship.length * 14.0, 2600.0, 4200.0)
		var want_pdc := ship.visible and in_view and dist_sq <= pdc_r * pdc_r
		if want_pdc != st[1]:
			st[1] = want_pdc
			for p in ship.pdcs:
				p._rig.set_lod_visible(want_pdc)
				if want_pdc:
					p._rig.sync_pose(p.aim_local)

		# 3. Railgun turret rig culling at longer range (large capital mounts).
		var rail_r := clampf(ship.length * 28.0, 6000.0, 12000.0)
		var want_rail := ship.visible and in_view and dist_sq <= rail_r * rail_r
		if want_rail != st[2]:
			st[2] = want_rail
			for r in ship.railguns:
				var rig: TurretRig = r.rig()
				if rig != null:
					rig.set_lod_visible(want_rail)
					if want_rail:
						rig.sync_pose(r.aim_local)

		# 4. Cold-gas RCS MultiMesh culling beyond ~3.2-6 km or off-screen.
		var rcs_r := clampf(ship.length * 24.0, 3200.0, 6000.0)
		var want_rcs := ship.alive and ship.visible and in_view and dist_sq <= rcs_r * rcs_r
		if want_rcs != st[3]:
			st[3] = want_rcs
			if ship._rcs_fx != null:
				ship._rcs_fx.set_lod_enabled(want_rcs)

		var ship_near := want_pdc or want_rcs
		# Keep mid-range visible capital railgun turrets traversing smoothly even
		# when ship_near is false (6-12 km band where PDCs/RCS are culled).
		if want_rail and not ship_near:
			for r in ship.railguns:
				var rig: TurretRig = r.rig()
				if rig != null:
					rig.sync_pose(r.aim_local)

		# 5. Epstein drive plumes, flares & nozzle glows: 100% visible at ALL ranges!
		# Swap plume cone to low-poly mesh past 4.5 km and sync instanced uniforms on change.
		var want_lo := dist_sq > plume_lod_sq
		if want_lo != st[5]:
			st[5] = want_lo
			for p in ship._plumes:
				var plume: MeshInstance3D = p[0]
				plume.mesh = ShipBuilder.plume_mesh(float(p[2]), want_lo)

		if st[0]:
			var vis_t: float = ship._vis_throttle
			var vis_d: float = ship._vis_drive_dmg
			if vis_t != st[6] or vis_d != st[7]:
				st[6] = vis_t
				st[7] = vis_d
				if ship._vis_lit:
					var intensity := clampf(0.32 + vis_t * 0.68, 0.0, 1.05)
					var params := Vector4(intensity, vis_t, vis_d, float(st[8]))
					for p in ship._plumes:
						var plume: MeshInstance3D = p[0]
						plume.set_instance_shader_parameter(&"params", params)
						var flare: MeshInstance3D = p[5]
						if flare.visible:
							var fm: Variant = p[6]
							if fm is StandardMaterial3D:
								var lin := (fm as StandardMaterial3D).albedo_color.srgb_to_linear()
								flare.set_instance_shader_parameter(&"tint", Vector3(lin.r, lin.g, lin.b))

		# Batch Sprite3D nozzle glows into 1 MultiMesh draw call while preserving exact look.
		if not ship._instanced_plumes and ship.visible and ship._vis_lit and not ship._plumes.is_empty():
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
		var lamp_dist := eye.distance_squared_to(ship.position)
		if ship.alive and ship.visible and ship._vis_lit and lamp_dist <= lr * lr and not ship._plumes.is_empty() \
				and (lens != cam or dot_fwd > -rad * 2.5):
			_light_cands.append([lamp_dist, ship, st, ship_near])
		else:
			_apply_ship_lod(ship, st, ship_near, false)

	if sun != null:
		_fit_shadows(sun, nearest)
	if is_instance_valid(_glow_mmi):
		_glow_mm.visible_instance_count = glow_count
		_glow_mmi.visible = glow_count > 0

	var nc := _light_cands.size()
	if nc > 1:
		_light_cands.sort_custom(func(a, b): return a[0] < b[0])
	# Admit whole clusters. Never light just half of a visible stern.
	var remaining := MAX_DRIVE_LIGHTS
	for c: Array in _light_cands:
		var c_ship: Ship = c[1]
		var c_st: Array = c[2]
		var cost := c_ship._plumes.size()
		var admit := cost <= remaining
		if admit:
			remaining -= cost
		_apply_ship_lod(c_ship, c_st, bool(c[3]), admit)
	_light_cands.clear()

	Prof.end(&"frame.lod", t0)
