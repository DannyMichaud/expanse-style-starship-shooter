## Build the optional extension first, then run
## godot --headless -s tools/check_fracture_surfaces.gd
extends SceneTree


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var pool = load("res://scripts/projectile_manager.gd").new()
	pool.setup(null)
	var native: bool = pool._native_scan
	pool.free()
	if not native or not ClassDB.class_has_method(&"FleetBroadphase", &"pack_surface"):
		printerr("Build the optional extension with tools/build_broadphase.sh before running this test.")
		quit(1)
		return
	var defs := load("res://scripts/ship_defs.gd")
	var builder := load("res://scripts/ship_builder.gd")
	var tested := 0
	for id: String in defs.all_ids():
		var spec: Dictionary = defs.get_def(id)
		var geo: Dictionary = builder.get_geometry(spec)
		var full: int = (1 << geo.struct.sections.size()) - 1
		if full == 1:
			continue
		if not builder._can_pack(geo.mesh) or not _check(builder, spec, geo, full ^ 1):
			printerr("FAIL fracture surfaces for ", id)
			quit(1)
			return
		tested += 1
	print("PASS native and engine hull and tear surfaces match for %d classes" % tested)
	quit(0 if tested > 0 else 1)


func _check(builder, spec: Dictionary, geo: Dictionary, mask: int) -> bool:
	var result := [null]
	var job := WorkerThreadPool.add_task(func() -> void:
		result[0] = builder._build_cut(spec, geo.sec_surf, geo.struct, mask, true))
	WorkerThreadPool.wait_for_task_completion(job)
	var ready: Dictionary = result[0]
	if ready.surfaces.is_empty():
		return false
	var reference := ArrayMesh.new()
	var merged: Dictionary = builder._merged(geo.sec_surf, spec.livery, mask, ready.cut)
	builder._set_surfaces(reference, spec.livery, merged)
	var live := ArrayMesh.new()
	builder._set_surfaces(live, spec.livery, builder._merged(geo.sec_surf, spec.livery, mask, {}))
	if not _replace(builder, spec.livery, live, ready.surfaces, reference):
		return false
	if ready.cut.tear[0].is_empty():
		return ready.tear.is_empty()
	var edge := ArrayMesh.new()
	builder._fill_tear_mesh(edge, ready.cut)
	return not ready.tear.is_empty() and _replace(builder, spec.livery, ArrayMesh.new(), ready.tear, edge)


func _replace(builder, livery: String, live: ArrayMesh, packed: Array, expected: ArrayMesh) -> bool:
	var instance := MeshInstance3D.new()
	instance.mesh = live
	var rid := live.get_rid()
	var ok: bool = builder._publish(live, livery, packed)
	ok = ok and instance.mesh == live and live.get_rid() == rid
	instance.free()
	return ok and expected.get("_surfaces") == live.get("_surfaces") and expected.get_aabb().is_equal_approx(live.get_aabb())
