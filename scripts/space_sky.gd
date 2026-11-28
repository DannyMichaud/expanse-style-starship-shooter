class_name SpaceSky
extends RefCounted
## The space backdrop (stars, sun, Earth; shaders/space_sky.gdshaderinc) as a
## Sky. The procedural Earth costs dozens of noise octaves per pixel and
## depends on the view direction alone, so with `bake` its disc is rendered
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
	mat.set_shader_parameter("sun_dir", sun_dir.normalized())
	mat.set_shader_parameter("earth_dir", earth_dir.normalized())
	mat.set_shader_parameter("earth_ang_radius", earth_ang_radius)
