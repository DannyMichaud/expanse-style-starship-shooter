extends Node3D
# Throwaway: renders each ship from several angles into a contact sheet.
var ids := ["corvette", "morrigan", "donnager", "munroe", "truman"]
var views := [Vector3(1, 0.05, 0), Vector3(0.7, 0.45, -0.6), Vector3(0.6, 0.35, 0.75), Vector3(0.0001, 1, 0.0), Vector3(-0.8, -0.35, -0.5)]
var out_dir := ""

func _ready():
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out_dir = a.substr(6)
		if a.begins_with("--only="): ids = [a.substr(7)]
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.33, 0.4)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)
	var sun := DirectionalLight3D.new(); sun.light_energy = 2.2; sun.shadow_enabled = true
	add_child(sun); sun.global_basis = Basis.looking_at(-Vector3(0.62, 0.52, -0.6).normalized(), Vector3.UP)
	var cam := Camera3D.new(); add_child(cam); cam.current = true; cam.fov = 40
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	for id in ids:
		var def := ShipDefs.get_def(id)
		var geo := ShipBuilder.get_geometry(def)
		var tris := 0
		for s in geo.mesh.get_surface_count():
			tris += geo.mesh.surface_get_array_len(s) / 3
		print(id, " tris=", tris, " boxes=", geo.hull_boxes.size(), " r=", geo.radius)
		var root := Node3D.new(); add_child(root)
		var mi := MeshInstance3D.new(); mi.mesh = geo.mesh; root.add_child(mi)
		for p in def.pdcs:
			var n := ShipBuilder.build_turret("pdc", def.faction, p.pos, p.normal, clampf(def.length * 0.012, 1.2, 4.0) * 1.1); root.add_child(n[0])
		for r in def.railguns:
			if r.kind == "turret":
				var ms: Vector3 = Vector3.ONE
				for m in def.modules:
					if m.id == r.module: ms = m.size
				var n := ShipBuilder.build_turret("rail", def.faction, r.pos, r.normal, ms.x / 1.1 * 0.85); root.add_child(n[0])
		var imgs := []
		for v in views:
			var d: Vector3 = v.normalized()
			cam.position = d * geo.radius * 2.3
			cam.look_at(Vector3.ZERO, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)
			cam.far = geo.radius * 20
			for i in 3: await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(640, 360)
			imgs.append(img)
		var sheet := Image.create(640 * 3, 360 * 2, false, imgs[0].get_format())
		for i in imgs.size():
			sheet.blit_rect(imgs[i], Rect2i(0, 0, 640, 360), Vector2i((i % 3) * 640, (i / 3) * 360))
		sheet.save_png(out_dir.path_join("sheet_" + id + ".png"))
		root.queue_free()
		await get_tree().process_frame
	print("done ", Time.get_ticks_msec() - t0, "ms")
	get_tree().quit()
