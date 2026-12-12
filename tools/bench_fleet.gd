extends SceneTree
## Launch with --autotest --observer and a fixed step. See docs/realism.md.
## Keep the cost of presenting a large software display separate from the
## cost of drawing the same number of pixels in the game viewport.
const VIEW := Vector2i(1600, 900)
const WARMUP := 90
const SAMPLES := 1458
const SHOTS := [97, 186, 280, 483, 615, 797, 945, 1087, 1135, 1274, 1399, 1507]

var _frame := 0
var _last := 0
var _wall := PackedFloat32Array()
var _gpu := PackedFloat32Array()
var _readback := PackedFloat32Array()
var _write_png := PackedFloat32Array()
var _capture_intervals := PackedFloat32Array()
var _folder := ""


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--bench-fixed-viewport":
			root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
			root.content_scale_size = VIEW
		elif arg.begins_with("--bench-dir="):
			_folder = arg.trim_prefix("--bench-dir=")
	if not _folder.is_empty() and DirAccess.make_dir_recursive_absolute(_folder) != OK:
		push_error("Cannot create screenshot directory " + _folder)
		quit(1)


func _report(label: String, times: PackedFloat32Array) -> void:
	times.sort()
	print("BENCH %s frames %d median %.2f ms p95 %.2f ms p99 %.2f ms max %.2f ms" % [
		label, times.size(), times[times.size() >> 1],
		times[floori(times.size() * 0.95)], times[floori(times.size() * 0.99)], times[-1]])


func _process(_dt: float) -> bool:
	if current_scene == null or current_scene.name != "Battle":
		return false
	_frame += 1
	if _frame == 1:
		var capitals := 0
		for ship in current_scene.ships:
			if ship.class_id == "magnetar":
				capitals += 1
		print("BENCH %d ships, %d Magnetars, window %s, captures %s" % [
			current_scene.ships.size(), capitals, root.size, not _folder.is_empty()])
	if _frame == WARMUP:
		var size := Vector2i(root.get_texture().get_size())
		print("BENCH rendered viewport ", size)
		if size != VIEW:
			push_error("Expected 1600x900. Check --resolution or use --bench-fixed-viewport.")
			quit(1)
			return false
	var now := Time.get_ticks_usec()
	if _frame > WARMUP:
		_wall.append((now - _last) * 0.001)
		_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
		# A synchronous snapshot on the previous tick is included in this interval.
		if not _folder.is_empty() and (_frame - 1) in SHOTS:
			_capture_intervals.append(_wall[-1])
	_last = now
	if not _folder.is_empty() and _frame in SHOTS:
		var start := Time.get_ticks_usec()
		var image := root.get_texture().get_image()
		var read := Time.get_ticks_usec()
		var path := _folder.path_join("fleet_%d.png" % _frame)
		if image == null or image.get_size() != VIEW or image.save_png(path) != OK:
			push_error("Failed to capture 1600x900 image at " + path)
			quit(1)
			return false
		_readback.append((read - start) * 0.001)
		_write_png.append((Time.get_ticks_usec() - read) * 0.001)
	if _wall.size() == SAMPLES:
		_report("wall", _wall)
		_report("viewport GPU", _gpu)
		if not _capture_intervals.is_empty():
			_report("readback", _readback)
			_report("PNG write", _write_png)
			_report("wall including snapshot", _capture_intervals)
		quit()
	return false
