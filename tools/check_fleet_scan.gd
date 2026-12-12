## Exercise the single-worker → multi-worker transition on the same pool.
## godot --headless -s tools/check_fleet_scan.gd
extends SceneTree


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var pool = load("res://scripts/projectile_manager.gd").new()
	pool.setup(null)
	var ok := _check(pool)
	pool.free()
	if ok:
		print("PASS fleet scan preserves order, flags and hits across worker-count changes")
	quit(0 if ok else 1)


func _check(pool) -> bool:
	for count in [600, 600, 180, 600, 600, 512, 513, 16387, 0, 513]:
		for field in [&"pos", &"vel", &"t0", &"v_step", &"expire", &"fac", &"aim", &"trail"]:
			var values = pool.get(field)
			values.resize(count)
			pool.set(field, values)
		pool.aim.fill(-1)
		pool.trail.fill(-1)
		pool.expire.fill(0.0)
		for i in range(0, count, 3):
			pool.trail[i] = i
		pool._scan_all(1.0 / 60.0, 1.0, count)
		for field in [&"_todo_buf", &"_todo_flags_buf", &"_todo_ship_buf"]:
			var size: int = pool.get(field).size()
			if size != count:
				printerr("FAIL %s returned %d of %d" % [field, size, count])
				return false
		for i in count:
			var flags: int = pool.F_GONE | (pool.F_TRAIL if i % 3 == 0 else 0)
			if pool._todo_buf[i] != i or pool._todo_flags_buf[i] != flags or pool._todo_ship_buf[i] != -1:
				printerr("FAIL inconsistent result %d of %d" % [i, count])
				return false
	return true
