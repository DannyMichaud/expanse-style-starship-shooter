## Build the optional extension first, then run
## godot --headless -s tools/check_fracture_surfaces.gd
extends SceneTree

var _interior: String


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var pool = load("res://scripts/projectile_manager.gd").new()
	pool.setup(null)
	var native: bool = pool._native_scan
	pool.free()
	if not native or not ClassDB.class_has_method(&"FleetBroadphase", &"pack_surface") \
			or not ClassDB.class_has_method(&"FleetBroadphase", &"edge_profile"):
		printerr("Build the optional extension with tools/build_broadphase.sh before running this test.")
		quit(1)
		return
	_interior = load("res://scripts/hull_fracture.gd").INTERIOR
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
	print("PASS native and engine hull and tear surfaces match for %d classes, including edge profiles" % tested)
	quit(0 if tested > 0 else 1)


func _check(builder, spec: Dictionary, geo: Dictionary, mask: int) -> bool:
	var result := [null]
	var job := WorkerThreadPool.add_task(func() -> void:
		result[0] = builder._build_cut(spec, geo.sec_surf, geo.struct, mask, true))
	WorkerThreadPool.wait_for_task_completion(job)
	var ready: Dictionary = result[0]
	if ready.surfaces.is_empty() or not _check_profiles(builder, spec, geo, ready.cut):
		return false
	var reference := ArrayMesh.new()
	var merged: Dictionary = builder._merged(geo.sec_surf, spec.livery, mask, ready.cut)
	builder._set_surfaces(reference, spec.livery, merged)
	var live := ArrayMesh.new()
	builder._set_surfaces(live, spec.livery, builder._merged(geo.sec_surf, spec.livery, mask, {}))
	if not _replace(builder, spec.livery, live, ready.surfaces, reference):
		return false
	# A later joint can expose more of the ship while leaving this deck
	# intact. Reusing it must preserve both upload bytes and source arrays.
	if spec.id == "munroe" and not _check_second_break(builder, spec, geo, mask, ready):
		return false
	if ready.deck != null:
		if ready.deck.unpack() != ready.cut.extra[_interior]:
			return false
		ready.cut.extra[_interior] = ready.deck
		var reused: Dictionary = builder._merged(geo.sec_surf, spec.livery, mask, ready.cut)
		if not _replace(builder, spec.livery, live, builder._pack_surfaces(reused), reference):
			return false
		builder._set_surfaces(live, spec.livery, reused)
		if live.get("_surfaces") != reference.get("_surfaces"):
			return false
	if ready.sheet != null and ready.sheet.unpack() != ready.cut.tear:
		return false
	if ready.cut.tear[0].is_empty():
		return ready.tear.is_empty()
	var edge := ArrayMesh.new()
	builder._fill_tear_mesh(edge, ready.cut)
	return not ready.tear.is_empty() and _replace(builder, spec.livery, ArrayMesh.new(), ready.tear, edge)


# Hold the worker result pending, as in check_hulls. One loss reuses the
# entire surviving edge, the other must append new folds to the same edge.
func _check_second_break(builder, spec: Dictionary, geo: Dictionary, previous: int, ready: Dictionary) -> bool:
	if ready.deck == null or ready.sheet == null:
		return false
	# The time-sliced builder still uses small tasks. Finish the same
	# cut and populate the same edge profiles as the one-shot worker.
	var sliced = load("res://scripts/hull_fracture.gd").new(spec, geo.sec_surf, geo.struct, previous)
	while not sliced.run(2000):
		pass
	builder._merged(geo.sec_surf, spec.livery, previous, sliced.result)
	if sliced.result != ready.cut:
		printerr("FAIL sliced and worker fracture geometry differs")
		return false
	var cached: Dictionary = ready.cut.duplicate()
	cached.extra = cached.extra.duplicate()
	cached.extra[_interior] = ready.deck
	cached.tear = ready.sheet
	for mask in [0b10110, 0b11010]:
		var expected := []
		for cut in [ready.cut, cached]:
			var g := {"mesh": geo.mesh, "struct": geo.struct, "sec_surf": geo.sec_surf,
				"masks": {}, "tears": {}, "frac": {previous: cut, mask: true}}
			var hull: ArrayMesh = builder._mask_mesh(g, spec, mask, previous)
			if not g.tears.has(mask):
				return false
			var surfaces := [hull.get("_surfaces"), g.tears[mask].get("_surfaces")]
			if not expected.is_empty() and expected != surfaces:
				return false
			expected = surfaces
	return true


func _replace(builder, livery: String, live: ArrayMesh, packed: Array, expected: ArrayMesh) -> bool:
	var instance := MeshInstance3D.new()
	instance.mesh = live
	var rid := live.get_rid()
	var ok: bool = builder._publish(live, livery, packed)
	ok = ok and instance.mesh == live and live.get_rid() == rid
	instance.free()
	return ok and expected.get("_surfaces") == live.get("_surfaces") and expected.get_aabb().is_equal_approx(live.get_aabb())


## Compare raw bytes before applying the fastener and ceramic markings,
## including vertices that belong to a newly exposed crease.
func _check_profiles(builder, spec: Dictionary, geo: Dictionary, cut: Dictionary) -> bool:
	for section: Dictionary in geo.sec_surf + cut.skin.values() + [cut.extra]:
		for key: String in section:
			if not builder._merge_bucket(spec.livery, key)[0] in ["metal", "_hull_panel"]:
				continue
			var data: Array = section[key]
			var scripted: PackedVector2Array = builder._edge_uv(data[0], data[1], key == "metal")
			var native: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"edge_profile", data[0], data[1], int(key == "metal"))
			if not native is PackedVector2Array or native.to_byte_array() != scripted.to_byte_array():
				printerr("Mismatched edge profile for ", spec.id, " / ", key)
				return false
	return true
