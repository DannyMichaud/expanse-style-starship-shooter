class_name SpaceSky
extends RefCounted
## The space backdrop (stars, sun, Earth; shaders/space_sky.gdshaderinc) as a
## Sky. The Earth disc depends only on view direction.
## With `bake` the surface, atmosphere and clouds are rendered
## once into a texture by an offscreen viewport and sampled from then on.

const EARTH_MAP_SIZE := 3072   # texels across; ~1.1 screen pixels per texel at 4K, 70° FOV
const EARTH_MAP_SIZE_WEB := 1024


## A Sky for these directions. With `bake`, adds the baking viewport to `host`.
static func create(host: Node, sun_dir: Vector3, earth_dir: Vector3, earth_ang_radius: float, bake := true, force_baked := false) -> Sky:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/space_sky.gdshader")
	_set_scene(mat, sun_dir, earth_dir, earth_ang_radius)
	if bake:
		var is_web := OS.has_feature("web")
		var map_size := EARTH_MAP_SIZE_WEB if is_web else EARTH_MAP_SIZE
		var bake_mat := ShaderMaterial.new()
		bake_mat.shader = preload("res://shaders/earth_bake.gdshader")
		_set_scene(bake_mat, sun_dir, earth_dir, earth_ang_radius)
		var vp := SubViewport.new()
		vp.size = Vector2i(map_size, map_size)
		vp.disable_3d = true
		vp.transparent_bg = true   # keep the alpha channel (RGBM scale)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var rect := ColorRect.new()
		rect.size = Vector2(map_size, map_size)
		rect.material = bake_mat
		vp.add_child(rect)
		host.add_child(vp)
		mat.set_shader_parameter("earth_map", vp.get_texture())
		mat.set_shader_parameter("earth_map_size", float(map_size))
		mat.set_shader_parameter("earth_force_baked", force_baked or is_web)
		# The map is drawn in the next frame; sample it from the one after.
		RenderingServer.frame_post_draw.connect(mat.set_shader_parameter.bind("earth_baked", true), CONNECT_ONE_SHOT)
	var sky := Sky.new()
	sky.sky_material = mat
	return sky


static func _set_scene(mat: ShaderMaterial, sun_dir: Vector3, earth_dir: Vector3, earth_ang_radius: float) -> void:
	var orientation := Basis(Vector3.UP, deg_to_rad(-22.0)) * Basis(Vector3.RIGHT, deg_to_rad(44.0))
	mat.set_shader_parameter("earth_rot", orientation)
	mat.set_shader_parameter("surface_map", preload("res://assets/earth/world.topo.200408.3x5400x2700.jpg"))
	mat.set_shader_parameter("cloud_map", preload("res://assets/earth/cloud_combined_2048.jpg"))
	# Keep the small all-latitude composite for WebGL and polar regions
	# outside the useful viewing angle of the geostationary satellites.
	if not OS.has_feature("web"):
		mat.set_shader_parameter("thermal_map", load("res://assets/earth/cloud_thermal_8192.jpg"))
		mat.set_shader_parameter("thermal_available", true)
	mat.set_shader_parameter("night_map", preload("res://assets/earth/land_ocean_ice_lights_2048.jpg"))
	mat.set_shader_parameter("sun_dir", sun_dir.normalized())
	mat.set_shader_parameter("earth_dir", earth_dir.normalized())
	mat.set_shader_parameter("earth_ang_radius", earth_ang_radius)


## Keep paint, shadow contrast and optical bloom consistent from the
## inspection orbit to combat. Contact shading needs the Forward+ renderer.
static func apply_lighting(env: Environment) -> void:
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# The blue Earth fills a large solid angle. Retain a diffuse contribution
	# outside its direct reflection, especially on leeward armor.
	env.ambient_light_color = Color("95add2")
	env.ambient_light_sky_contribution = 0.61
	env.ambient_light_energy = 1.07
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	# Leave headroom for grazing metal highlights before the glow pass.
	env.tonemap_agx_white = 23.0
	env.tonemap_agx_contrast = 1.17
	env.tonemap_exposure = 0.98
	env.glow_enabled = true
	env.glow_intensity = 0.525
	env.glow_bloom = 0.008
	env.glow_hdr_threshold = 1.45
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		# Bounce color between neighboring panels. Use a short radius so
		# a nearby bright ship cannot illuminate a distant formation.
		env.ssil_enabled = true
		env.ssil_radius = 3.8
		env.ssil_intensity = 0.91
		env.ssil_sharpness = 0.92
		env.ssil_normal_rejection = 1.0
		env.ssao_enabled = true
		env.ssao_radius = 1.8
		env.ssao_intensity = 3.0
		env.ssao_power = 1.55
		env.ssao_light_affect = 0.82
