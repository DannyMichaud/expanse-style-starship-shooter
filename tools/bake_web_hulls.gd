## Run before a Web export. Rebuild and check the exact sources for both
## the renderer and the damage model, including the distant detail ranges.
extends SceneTree

const ROOT := "res://web_cache"


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	if DirAccess.make_dir_recursive_absolute(ROOT) != OK:
		printerr("Cannot create ", ROOT)
		quit(1)
		return
	var defs := load("res://scripts/ship_defs.gd")
	var builder := load("res://scripts/ship_builder.gd")
	var total := 0
	var count := 0
	for id: String in defs.all_ids():
		var spec: Dictionary = defs.get_def(id)
		var lay: Dictionary = builder._layout(spec)
		var src: Dictionary = builder._build_sections(spec, lay)
		var bytes := var_to_bytes(src)
		var compressed := bytes.compress(FileAccess.COMPRESSION_ZSTD)
		var file := FileAccess.open("%s/%s.hull" % [ROOT, id], FileAccess.WRITE)
		if file == null or compressed.is_empty() or not file.store_32(bytes.size()) or not file.store_buffer(compressed):
			printerr("Could not write hull for ", id)
			quit(1)
			return
		file.close()
		var restored: Dictionary = builder._read_web_hull(id)
		if restored != src or var_to_bytes(restored) != bytes:
			printerr("Web hull round-trip failed for ", id)
			quit(1)
			return
		total += compressed.size() + 4
		count += 1
	print("Web hulls verified for %d classes, %d bytes" % [count, total])
	quit(0 if count > 0 else 1)
