class_name Warmup
extends RefCounted
## Time-sliced background prewarmer for WebGL2 / WASM seamless performance:
##   1. Compiles all battle & hull WebGL2 shaders one small batch per frame in a
##      tiny 32x32 offscreen SubViewport during menu idle so first clicks, first
##      weapon fire, first hits, and first explosions never stall the browser.
##   2. Incrementally synthesizes battle SFX buffers (<= 4 ms/frame).
##   3. Pre-builds ShipBuilder hull geometries & triangle BVHs for menu & battle
##      classes in the background so switching ships and entering battle are instant.
##   4. Pre-builds shared ShipAI neural networks.
##
## Skips automatically in headless / dedicated-server / autotest runs.

const SHADER_STAGE_COUNT := 13

static var shaders_warmed := false
static var _shader_stage := 0
static var _sfx_done := false
static var _ai_done := false
static var _geom_queue: Array[String] = []
static var _tri_queue: Array[String] = []
static var _queues_ready := false

# Keep the optional web resources alive for ResourceLoader's weak cache.
# No offscreen crew draw here. A single cold WebGL link can block input
# longer than the entire mesh load, even in a 32 px viewport.
const CREW_FILES := [
	"res://web_cache/bridge.res",
	"res://web_cache/suits.res",
	"res://web_cache/deck.res",
	"res://shaders/cabin_radiance.gdshader",
	"res://shaders/suit_glove.gdshader",
	"res://shaders/suit_garment.gdshader",
	"res://shaders/cabin_lining.gdshader",
	"res://shaders/equipment.gdshader",
]
static var _crew_cache: Array[Resource] = []
var _crew_pointer := Vector2.INF

# Live offscreen SubViewport used to compile WebGL2 shaders 1 batch per frame.
var _vp: SubViewport = null
var _root: Node3D = null
var _vig_rect: ColorRect = null
var _frame_delay := 2


func _init() -> void:
	pass


static func _init_queues(priority_ids: Array[String] = []) -> void:
	if _queues_ready:
		return
	_queues_ready = true
	var ordered: Array[String] = []
	for id in priority_ids:
		if not ordered.has(id):
			ordered.append(id)
	# Default MCRN & UNN fleets first so clicking Launch Sortie is instant.
	for id in ["corvette", "morrigan", "donnager", "munroe", "truman",
			"scirocco", "light_cruiser", "heavy_frigate", "leonidas", "amun_ra", "nathan_hale"]:
		if not ordered.has(id):
			ordered.append(id)
	for id_v in ShipDefs.all_ids():
		var id := String(id_v)
		if not ordered.has(id):
			ordered.append(id)
	_geom_queue = ordered.duplicate()
	_tri_queue = ordered.duplicate()


## Call once per rendered frame from MainMenu._process().
## Keeps per-frame CPU/GPU work tiny so the menu stays locked at 60 FPS.
func step_menu(host: Node, priority_ids: Array[String] = [], budget_usec := 4000) -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	if _frame_delay > 0:
		_frame_delay -= 1
		return false
	_init_queues(priority_ids)

	# 1. Pre-compile WebGL2 shaders one small batch per frame (13 frames total).
	if not shaders_warmed:
		_step_shader_stage(host)
		return false

	# 2. Incrementally synthesize battle SFX within the frame budget.
	if not _sfx_done:
		_sfx_done = Sfx.warm_step(budget_usec)
		return false

	# 3. Build shared ShipAI neural nets once.
	if not _ai_done:
		_ai_done = true
		if ShipAI._shared_evasion_net == null:
			ShipAI._shared_evasion_net = AIWeights.build_evasion_net()
		if ShipAI._shared_tactical_net == null:
			ShipAI._shared_tactical_net = AIWeights.build_tactical_net()
		return false

	# 4. Pre-build ship hull geometry + turret meshes (1 class per frame).
	var t0 := Time.get_ticks_usec()
	while not _geom_queue.is_empty():
		var cid: String = _geom_queue.pop_front()
		var def: Dictionary = ShipDefs.get_def(cid)
		if not ShipBuilder._geom_cache.has(cid):
			ShipBuilder.get_geometry(def)
			ShipBuilder.turret_meshes("pdc", String(def.livery))
			if not (def.railguns as Array).is_empty():
				ShipBuilder.turret_meshes("rail", String(def.livery))
			if Time.get_ticks_usec() - t0 >= budget_usec:
				return false

	# 5. Pre-build hull TriangleMesh BVHs (1 class per frame).
	while not _tri_queue.is_empty():
		var cid: String = _tri_queue.pop_front()
		var def: Dictionary = ShipDefs.get_def(cid)
		var g: Dictionary = ShipBuilder.get_geometry(def)
		var full: int = (1 << g.struct.sections.size()) - 1
		if not g.tris.has(full):
			ShipBuilder.triangle_mesh(def)
			if Time.get_ticks_usec() - t0 >= budget_usec:
				return false

	# Never extend the launch burst or overlap these with hull assembly.
	if OS.has_feature("web"):
		return _step_web_crew(host)
	return true


func _step_web_crew(host: Node) -> bool:
	if _crew_cache.size() == CREW_FILES.size():
		return true
	var pointer := host.get_viewport().get_mouse_position()
	if pointer != _crew_pointer or Input.is_anything_pressed():
		_crew_pointer = pointer
		_frame_delay = 6
		return false
	var path: String = CREW_FILES[_crew_cache.size()]
	# The bundled fleet template links programs only on first draw.
	# Stock Web can link every variant immediately on get_rid().
	if path.ends_with(".gdshader") and not ClassDB.class_exists(&"FleetBroadphase"):
		return true
	if not ResourceLoader.exists(path):
		return true
	var start := Time.get_ticks_usec()
	var asset := load(path)
	if asset == null:
		return true
	if asset is Shader:
		asset.get_rid()
	_crew_cache.append(asset)
	# The bridge is roughly a quarter the size of the next two reads.
	# If it runs slowly, leave the larger meshes for a later visit.
	var limit := 8000 if _crew_cache.size() == 1 else 25000
	_frame_delay = 3
	return _crew_cache.size() == CREW_FILES.size() or Time.get_ticks_usec() - start > limit


## Fallback for when the player launches a battle immediately before menu warmup
## completed: compiles all remaining battle shaders in a single offscreen pass.
static func create_battle_shader_burst(host: Node) -> SubViewport:
	if shaders_warmed or DisplayServer.get_name() == "headless":
		return null
	var vp := _make_warmup_viewport(host)
	var root: Node3D = vp.get_node("WarmRoot")
	for st in range(_shader_stage, SHADER_STAGE_COUNT):
		_populate_stage(root, vp, st)
	_shader_stage = SHADER_STAGE_COUNT
	shaders_warmed = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	return vp


func cleanup() -> void:
	if _vp != null and is_instance_valid(_vp):
		_vp.queue_free()
	_vp = null
	_root = null
	_vig_rect = null


func _step_shader_stage(host: Node) -> void:
	if _vp == null or not is_instance_valid(_vp):
		_vp = _make_warmup_viewport(host)
		_root = _vp.get_node("WarmRoot")
	else:
		for c in _root.get_children():
			c.queue_free()
		if _vig_rect != null and is_instance_valid(_vig_rect):
			_vig_rect.queue_free()
			_vig_rect = null
	if _shader_stage >= SHADER_STAGE_COUNT:
		shaders_warmed = true
		cleanup()
		return
	_populate_stage(_root, _vp, _shader_stage)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_shader_stage += 1
	if _shader_stage >= SHADER_STAGE_COUNT:
		# Free on the next frame after UPDATE_ONCE draws.
		RenderingServer.frame_post_draw.connect(func():
			shaders_warmed = true
			cleanup(), CONNECT_ONE_SHOT)


static func _lazy_web() -> bool:
	return OS.has_feature("web") and ClassDB.class_exists(&"FleetBroadphase")


static func _make_warmup_viewport(host: Node) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = "ShaderWarmupVP"
	vp.size = Vector2i(32, 32)
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	var lazy := _lazy_web()
	if lazy:
		# GLES3 specializes scene programs for radiance, directional
		# shadows and the presence of a second, unshadowed light.
		env.sky = Sky.new()
		env.sky.radiance_size = Sky.RADIANCE_SIZE_32
		SpaceSky.apply_lighting(env)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = lazy
	vp.add_child(sun)
	var omni := OmniLight3D.new()
	if lazy:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_blend_splits = true
		var earthshine := DirectionalLight3D.new()
		earthshine.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		vp.add_child(earthshine)
		omni.light_cull_mask = 2
	omni.position = Vector3(1, 1, -2)
	omni.omni_range = 12.0
	vp.add_child(omni)
	var cam := Camera3D.new()
	cam.near = 0.1
	cam.far = 100.0
	vp.add_child(cam)
	var root := Node3D.new()
	root.name = "WarmRoot"
	root.position = Vector3(0.0, 0.0, -4.0)
	vp.add_child(root)
	host.add_child(vp)
	return vp


static func _mm_node(mesh: Mesh, mat: Material = null, custom_data := true) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom_data
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D.IDENTITY)
	if custom_data:
		mm.set_instance_custom_data(0, Color(1.0, 1.0, 1.0, 1.0))
	mm.visible_instance_count = 1
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


static func _vc_tri_mesh() -> ArrayMesh:
	var m := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, -0.5, 0), Vector3(0.5, -0.5, 0), Vector3(0, 0.5, 0)])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# A passing flash toggles DISABLE_LIGHT_OMNI even on unshaded programs.
# Only the combat effects that cross this boundary need a second draw.
static func _flash_pair(root: Node3D, sample: GeometryInstance3D) -> void:
	if _lazy_web():
		var lit := sample.duplicate(0) as GeometryInstance3D
		lit.layers = 2
		root.add_child(lit)
	root.add_child(sample)


static func _populate_stage(root: Node3D, vp: SubViewport, stage: int) -> void:
	match stage:
		0:
			# Hull PBR material permutations (vertex-colored triplanar, paint, nav lights, torn interiors, windows, metal/engine/dark).
			var vcm := _vc_tri_mesh()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.4, 0.4, 0.4)
			for key: String in ShipBuilder.VC_BUCKETS:
				var mi := MeshInstance3D.new()
				mi.mesh = vcm
				mi.material_override = ShipBuilder.material("LACONIA" if key == "_alien" else "MCRN", key)
				root.add_child(mi)
			# Torn hull edges (HullFracture / ShipBuilder.tear_glow).
			var tm := MeshInstance3D.new()
			tm.mesh = vcm
			var tsm := ShaderMaterial.new()
			tsm.shader = ShipBuilder.TEAR_SHADER
			tm.material_override = tsm
			_flash_pair(root, tm)
			for key in ["metal", "engine", "dark", "window", "windows", "hull", "hull2"]:
				var mi := MeshInstance3D.new()
				mi.mesh = bm
				mi.material_override = ShipBuilder.material("MCRN", key)
				root.add_child(mi)
		1:
			# Match the ship drive path, including the WebGL 2 material uniforms.
			var p := MeshInstance3D.new()
			p.mesh = ShipBuilder.plume_mesh(1.0, false)
			p.material_override = ShipBuilder.epstein_plume_material()
			ShipBuilder.set_effect_parameter(p, &"params", Vector4(0.6, 0.5, 0.0, 0.1))
			root.add_child(p)
			var f := MeshInstance3D.new()
			f.mesh = ShipBuilder.unit_quad()
			f.material_override = ShipBuilder.drive_flare_material()
			ShipBuilder.set_effect_parameter(f, &"tint", Vector3(0.5, 0.7, 1.0))
			root.add_child(f)
		2:
			# Torpedo plume + wake head shaders.
			var pm := CylinderMesh.new()
			pm.top_radius = 0.2; pm.bottom_radius = 0.5; pm.height = 1.0
			pm.radial_segments = 6; pm.cap_top = false; pm.cap_bottom = false
			var sm := ShaderMaterial.new()
			sm.shader = preload("res://shaders/plume.gdshader")
			var mi := MeshInstance3D.new()
			mi.mesh = pm
			mi.material_override = sm
			_flash_pair(root, mi)
			var wm := QuadMesh.new()
			wm.size = Vector2.ONE
			var ws := ShaderMaterial.new()
			ws.shader = preload("res://shaders/torp_wake_head.gdshader")
			wm.material = ws
			var whi := MeshInstance3D.new()
			whi.mesh = wm
			ShipBuilder.set_effect_parameter(whi, &"drift", Vector3.ZERO)
			ShipBuilder.set_effect_parameter(whi, &"tail", Vector4(0.0, 0.0, -4.0, 0.0))
			_flash_pair(root, whi)
		3:
			# RCS cold-gas plume MultiMesh shader.
			var rm := ShaderMaterial.new()
			rm.shader = preload("res://shaders/rcs_plume.gdshader")
			var qm := QuadMesh.new()
			qm.size = Vector2.ONE
			root.add_child(_mm_node(qm, rm, true))
			if _lazy_web():
				# The shearing skin first appears inside a flash.
				var cover := MeshInstance3D.new()
				var mat := ShaderMaterial.new()
				mat.shader = preload("res://shaders/shearing_skin.gdshader")
				mat.set_shader_parameter(&"duration", 1.0)
				mat.set_shader_parameter(&"depth", 1.0)
				mat.set_shader_parameter(&"extent", Vector2.ONE)
				cover.mesh = _vc_tri_mesh()
				cover.material_override = mat
				cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				cover.layers = 2
				root.add_child(cover)
		4:
			# PDC tracer MultiMesh shader.
			var tm := ShaderMaterial.new()
			tm.shader = preload("res://shaders/tracer.gdshader")
			var quad := QuadMesh.new()
			quad.size = Vector2.ONE
			_flash_pair(root, _mm_node(quad, tm, true))
		5:
			# Railgun slug MultiMesh shader.
			var sm := ShaderMaterial.new()
			sm.shader = preload("res://shaders/rail_slug.gdshader")
			var qm := QuadMesh.new()
			qm.size = Vector2.ONE
			qm.material = sm
			_flash_pair(root, _mm_node(qm, null, true))
		6:
			# Glow burst MultiMesh shader (sparks, glitter, cold puffs, ignitions).
			var gm := ShaderMaterial.new()
			gm.shader = preload("res://shaders/glow_burst.gdshader")
			gm.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
			var qm := QuadMesh.new()
			qm.size = Vector2.ONE
			qm.material = gm
			_flash_pair(root, _mm_node(qm, null, true))
		7:
			# Spark streak MultiMesh shader (ricochets, slag, warhead ejecta).
			var sm := ShaderMaterial.new()
			sm.shader = preload("res://shaders/spark_streak.gdshader")
			var qm := QuadMesh.new()
			qm.size = Vector2.ONE
			qm.material = sm
			_flash_pair(root, _mm_node(qm, null, true))
			if _lazy_web():
				_flash_pair(root, _mm_node(Effects._spray_mesh()))
		8:
			# Flash pool MultiMesh shader (explosions, muzzle flashes, anamorphic streaks).
			var fm := ShaderMaterial.new()
			fm.shader = preload("res://shaders/flash_pool.gdshader")
			fm.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
			var qm := QuadMesh.new()
			qm.size = Vector2.ONE
			qm.material = fm
			_flash_pair(root, _mm_node(qm, null, true))
		9:
			# Torpedo wake MultiMesh shader.
			var wm := ShaderMaterial.new()
			wm.shader = preload("res://shaders/torp_wake.gdshader")
			var qm := QuadMesh.new()
			qm.size = Vector2.ONE
			qm.material = wm
			_flash_pair(root, _mm_node(qm, null, true))
			if _lazy_web():
				# Draw with shadow casting enabled for the discard mask.
				var armor := MeshInstance3D.new()
				armor.mesh = _vc_tri_mesh()
				var pierced := ShipBuilder.material("MCRN", "_hull_panel").duplicate() as ShaderMaterial
				pierced.shader = Effects.pierced_hull_shader()
				armor.material_override = pierced
				_flash_pair(root, armor)
		10:
			# Hull scar MultiMesh shader.
			var sm := ShaderMaterial.new()
			sm.shader = preload("res://shaders/hull_scar.gdshader")
			var qm := QuadMesh.new()
			qm.size = Vector2.ONE
			qm.material = sm
			_flash_pair(root, _mm_node(qm, null, true))
		11:
			# Shockwave shell + DriveGlowPool MultiMesh shaders.
			var sw := ShaderMaterial.new()
			sw.shader = preload("res://shaders/shockwave.gdshader")
			var sph := SphereMesh.new()
			sph.radial_segments = 8; sph.rings = 4
			var mi := MeshInstance3D.new()
			mi.mesh = sph
			mi.material_override = sw
			_flash_pair(root, mi)
			var dg := ShaderMaterial.new()
			dg.shader = preload("res://shaders/drive_glow_pool.gdshader")
			dg.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
			root.add_child(_mm_node(ShipBuilder.unit_quad(), dg, true))
		12:
			# Use the live trail shader and both sets of ribbon coordinates.
			var im := ImmediateMesh.new()
			im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			im.surface_set_color(Color.WHITE)
			im.surface_set_uv(Vector2(-1, -1))
			im.surface_set_uv2(Vector2(-1, 0))
			im.surface_add_vertex(Vector3(-0.2, -0.2, 0))
			im.surface_set_uv(Vector2(1, -1))
			im.surface_add_vertex(Vector3(0.2, -0.2, 0))
			im.surface_set_uv(Vector2(0, -1))
			im.surface_add_vertex(Vector3(0.0, 0.2, 0))
			im.surface_end()
			var imm := ShaderMaterial.new()
			imm.shader = preload("res://shaders/light_trail.gdshader")
			var mi_im := MeshInstance3D.new()
			mi_im.mesh = im
			mi_im.material_override = imm
			root.add_child(mi_im)
			var sph := SphereMesh.new()
			sph.radial_segments = 8; sph.rings = 4
			var mi_ex := MeshInstance3D.new()
			mi_ex.mesh = sph
			var cloud := ShaderMaterial.new()
			cloud.shader = Effects.EJECTA_SHADER
			cloud.set_shader_parameter(&"turbulence", Effects.NOISE.noise_map())
			mi_ex.material_override = cloud
			_flash_pair(root, mi_ex)
			# The live vents are instanced quads. Creating a CPU particle
			# emitter here also consumed random values in seeded replays.
			_flash_pair(root, _mm_node(Effects.vent_quad()))
			var dm := BoxMesh.new()
			dm.size = Vector3(0.3, 0.3, 0.3)
			dm.material = ShipBuilder.material("MCRN", "hull")
			_flash_pair(root, _mm_node(dm, null, false))
			# 2D vignette shader warmup inside the offscreen viewport.
			var vr := ColorRect.new()
			vr.size = Vector2(32, 32)
			var vsm := ShaderMaterial.new()
			vsm.shader = preload("res://shaders/vignette.gdshader")
			vsm.set_shader_parameter("g_amount", 0.1)
			vr.material = vsm
			vp.add_child(vr)
