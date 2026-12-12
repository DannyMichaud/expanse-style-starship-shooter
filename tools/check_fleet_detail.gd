extends SceneTree
## Measure triangles submitted for the same ship at two focal lengths.
## Run with a Forward+ display, --audio-driver Dummy and --fixed-fps 60.
var _view := SubViewport.new()
var _ship := MeshInstance3D.new()
var _camera := Camera3D.new()
var _classes: Array
var _frame := 0
var _full := 0
var _distant := 0
var _sum_full := 0
var _sum_distant := 0


func _initialize() -> void:
	_classes = ShipDefs.all_ids()
	_view.size = Vector2i(1280, 720)
	_view.world_3d = World3D.new()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_ship.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_view.add_child(_ship)
	_camera.near = 1.0
	_camera.far = 70000.0
	_view.add_child(_camera)


func _count() -> int:
	return RenderingServer.viewport_get_render_info(_view.get_viewport_rid(),
		RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
		RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)


func _process(_dt: float) -> bool:
	var index := _frame / 12
	var step := _frame % 12
	_frame += 1
	if index >= _classes.size():
		if _sum_distant >= _sum_full:
			push_error("No distant hull reduction")
			quit(1)
		else:
			print("Fleet detail passed on %d ships, %d full, %d distant" % [
				_classes.size(), _sum_full, _sum_distant])
			quit()
		return false
	# Allow time for the rendering thread to present the changed lens.
	var id: String = _classes[index]
	if step == 0:
		var spec := ShipDefs.get_def(id)
		_ship.mesh = load("res://scripts/ship_builder.gd").get_geometry(spec).mesh
		_camera.look_at_from_position(Vector3(12, 4, 3) * spec.length, Vector3.ZERO, Vector3.UP)
		_camera.fov = 72.0
		_view.mesh_lod_threshold = 0.0
	elif step == 3:
		_full = _count()
		_view.mesh_lod_threshold = 1.0
	elif step == 7:
		_distant = _count()
		_camera.fov = 8.0
	elif step == 11:
		var zoom := _count()
		var triangles := _ship.mesh.get_faces().size() / 3
		print("%s full %d distant %d zoom %d" % [id, _full, _distant, zoom])
		if _full != triangles or zoom != _full or _distant <= 0 or _distant > _full:
			push_error("Unexpected triangle counts for " + id)
			quit(1)
		_sum_full += _full
		_sum_distant += _distant
	return false
