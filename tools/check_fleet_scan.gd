## Exercise the single-worker → multi-worker transition on the same pool.
## godot --headless -s tools/check_fleet_scan.gd
extends SceneTree


class StubBattle extends Node:
	var torpedoes: Array = []


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var pool = load("res://scripts/projectile_manager.gd").new()
	pool.setup(null)
	var native: bool = pool._native_scan
	var ok := _check(pool) and _check_targets(pool) and _check_grid(pool)
	if "--require-native" in OS.get_cmdline_user_args():
		if not native or not pool._native_grid or not _check_motions():
			printerr("FAIL native fleet helpers unavailable or results did not match")
			ok = false
	if native != pool._native_scan:
		printerr("FAIL native scan fell back during the test")
		ok = false
	pool.free()
	if ok:
		print("PASS fleet scan preserves order, flags and hits across worker-count changes, grid wraps and table growth")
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


## A lookup that misses must always find a free slot, even after the first
## 1024 targets. Reuse the same table with fewer targets on the next tick.
func _check_targets(pool) -> bool:
	var stub := StubBattle.new()
	pool.battle = stub
	var code = load("res://scripts/torpedo.gd")
	for i in 1093:
		var target = code.new()
		target.uid = 1024 * (i % 2) + (i >> 1)
		stub.torpedoes.append(target)
	pool._snapshot_torps()
	pool.aim[0] = stub.torpedoes[-1].uid
	pool.aim[1] = 100000
	pool._scan_all(1.0 / 60.0, 1.0, 2)
	var ok: bool = pool._todo_flags_buf[0] & pool.F_TORP and pool._todo_flags_buf[1] & pool.F_LOST
	stub.torpedoes[-1].alive = false
	pool._snapshot_torps()
	pool._scan_all(1.0 / 60.0, 1.0, 2)
	ok = ok and pool._todo_flags_buf[0] & pool.F_LOST
	for target in stub.torpedoes:
		target.free()
	stub.free()
	if not ok:
		printerr("FAIL target table lookup after growth or removal")
	return ok


## A long sweep crosses two ships in separate cells. The first ship in
## simulation order wins. Short sweeps encounter the wrapped (far) link
## first, which must be rejected by the exact geometric test.
func _check_grid(pool) -> bool:
	var fragments := Array([], TYPE_OBJECT, &"Node3D", load("res://scripts/ship_fragment.gd"))
	var hulls := []
	var code = load("res://scripts/ship.gd")
	for x in [450.0, -50.0, 450.0 + 32 * 360.0]:
		var hull = code.new()
		hull.sim_pos = Vector3(x, 0, 0)
		hull.prev_position = hull.sim_pos
		hull.faction_id = 1
		hull.radius = 10.0
		hull.hull_bounds = AABB(-Vector3.ONE * 5.0, Vector3.ONE * 10.0)
		hull.hull_boxes.append(hull.hull_bounds)
		hulls.append(hull)
	pool._snapshot(hulls, fragments, 0)
	for i in 2:
		pool.aim[i] = -1
		pool.pos[i] = Vector3(460, 0, 0)
		pool.t0[i] = 1.0
		pool.v_step[i] = 600.0 if i == 0 else 20.0
		pool.vel[i] = Vector3.RIGHT * pool.v_step[i] * 60.0
	pool._scan_all(1.0 / 60.0, 1.0, 2)
	var ok: bool = pool._todo_ship_buf == PackedInt32Array([0, 0])
	if pool._native_grid:
		# Check shared wrecks, a sweep spanning the grid, and relinking.
		hulls[1].alive = false
		hulls[2].prev_position -= Vector3(13000.0, 0.0, 0.0)
		pool._snapshot(hulls, fragments, 0)
		ok = ok and pool._native_grid
		var heads: PackedInt32Array = pool._grid_head
		var bodies: PackedInt32Array = pool._grid_ship
		var links: PackedInt32Array = pool._grid_next
		pool._native_grid = false
		pool._snapshot(hulls, fragments, 0)
		ok = ok and heads == pool._grid_head and links.size() == pool._grid_count
		ok = ok and links == pool._grid_next.slice(0, pool._grid_count)
		ok = ok and bodies == pool._grid_ship.slice(0, pool._grid_count)
		pool._native_grid = true
	for hull in hulls:
		hull.free()
	if not ok:
		printerr("FAIL grid changed ordered body selection")
	return ok


## Include a tangent, a gap outside the radius, a receding point and a
## recent point. Survivors keep source order, even for nonmonotonic IDs.
func _check_motions() -> bool:
	if not ClassDB.class_has_method(&"FleetBroadphase", &"filter_motions"):
		return false
	var ids := PackedInt32Array([4, 1, 2, 0, 3])
	var p := PackedVector3Array([Vector3(-80, 2, 0), Vector3(-80, 2.01, 0), Vector3(80, 0, 0),
		Vector3(-80, 1, 0), Vector3(-80, 0, 1)])
	var v := PackedVector3Array()
	var dirs := PackedVector3Array()
	v.resize(p.size())
	dirs.resize(p.size())
	v.fill(Vector3.RIGHT * 100.0)
	dirs.fill(Vector3.RIGHT)
	var age := PackedFloat32Array([1, 1, 1, 0, 1])
	var subset: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"filter_motions",
		ids, p, v, dirs, age, Vector3.ZERO, Vector3.ZERO, 0.1, 2.0, 0.0)
	return subset is PackedInt32Array and subset == PackedInt32Array([4, 0])
