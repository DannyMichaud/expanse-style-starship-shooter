extends RefCounted
## Opt-in wall time in both editor and exported builds. Fixed FPS constrains
## simulated time only, so derive throughput from the real frame intervals.
const WARMUP := 90
const WINDOW := 10.0

var _frames := 0
var _wall := PackedFloat64Array()
var _gpu := PackedFloat64Array()
var _windows := PackedInt32Array()
var _start := 0.0
var _end := 0.0
var _csv_path := ""
var _sample_times := PackedFloat64Array()


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bench-frames="):
			_csv_path = arg.trim_prefix("--bench-frames=")


func frame(battle: Node, interval_us: int) -> void:
	_frames += 1
	var vp := battle.get_viewport()
	if _frames == 10:
		# Canvas stretch can change the size reported by ViewportTexture.
		# Check the actual render target during warmup, outside the samples.
		var size := Vector2i.ZERO
		if DisplayServer.get_name() != "headless":
			size = vp.get_texture().get_image().get_size()
		print("FLEET ships=%d pixels=%dx%d scale=%.3f physics=%d warmup=%d" % [
			battle.ships.size(), size.x, size.y, vp.scaling_3d_scale,
			Engine.physics_ticks_per_second, WARMUP])
		var accelerated: bool = "_native_scan" in battle.projectiles and battle.projectiles._native_scan
		print("FLEET renderer=%s msaa_3d=%d screen_space_aa=%d native_scan=%s audio=%s" % [
			RenderingServer.get_current_rendering_method(), vp.msaa_3d, vp.screen_space_aa, accelerated, AudioServer.get_driver_name()])
	if _frames <= WARMUP:
		_start = battle.time
		return
	_wall.append(interval_us * 0.001)
	_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()))
	# The CSV records microseconds. Apply the same precision to the
	# window boundary so repeated 1/60 steps cannot move a sample to
	# the preceding window in the console alone.
	_end = roundf(battle.time * 1_000_000.0) / 1_000_000.0
	_windows.append(floori(_end / WINDOW))
	if not _csv_path.is_empty():
		_sample_times.append(_end)


func report() -> void:
	if _wall.is_empty():
		print("FLEET no samples after warmup")
		return
	# Defer sorting and printing until all measurements are in.
	var first := 0
	for i in range(1, _windows.size() + 1):
		if i == _windows.size() or _windows[i] != _windows[first]:
			_print_range(str(int(_windows[first] * WINDOW)), first, i)
			first = i
	_print_range("total", 0, _wall.size())
	if not _csv_path.is_empty():
		var file := FileAccess.open(_csv_path, FileAccess.WRITE)
		if file == null:
			push_error("Cannot write frame timings to %s (%d)" % [_csv_path, FileAccess.get_open_error()])
			return
		file.store_line("simulation_s,frame_ms,gpu_ms")
		for i in _wall.size():
			file.store_line("%.6f,%.3f,%.3f" % [_sample_times[i], _wall[i], _gpu[i]])
		file.close()


func _print_range(label: String, first: int, end: int) -> void:
	var times := _wall.slice(first, end)
	times.sort()
	var n := times.size()
	var total := 0.0
	var gpu := 0.0
	var late := 0
	for i in range(first, end):
		total += _wall[i]
		gpu += _gpu[i]
		if _wall[i] > 1000.0 / 60.0:
			late += 1
	print("FLEET %s frames=%d fps=%.2f mean=%.3f median=%.3f p95=%.3f p99=%.3f max=%.3f over_budget=%.2f%% gpu=%.3f" % [
		label, n, 1000.0*n/total, total/n, times[n >> 1], times[floori(0.95*n)],
		times[floori(0.99*n)], times[-1], 100.0*late/n, gpu/n])
	if label == "total":
		print("FLEET simulated=%.3f wall=%.3f" % [_end - _start, total * 0.001])
