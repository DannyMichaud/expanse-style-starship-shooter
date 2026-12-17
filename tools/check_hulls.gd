extends SceneTree
## Run after importing the project:
## godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette

var _failed := false
var _started := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _process(_delta: float) -> bool:
	if _started:
		return false
	if not OS.get_cmdline_user_args().has("--autotest"):
		printerr("Run with -- --autotest --seed=3 --ship=corvette")
		quit(1)
		return false
	if current_scene == null or current_scene.name != "Battle":
		return false
	_started = true
	# Fail closed if a runtime error aborts either of the checks below.
	if _check_director(current_scene) and _check_shadows() and _check_folds() and _check_classes() \
			and _check_drive_lights(current_scene) and _check_damage(current_scene) and _check_failures(current_scene) \
			and _check_transmission(current_scene) and _check_release(current_scene) \
			and _check_chunks(current_scene) \
			and _check_crew(current_scene) and _check_venting(current_scene) and not _failed:
		print("Hull, cutaway, damage, joint and crew checks passed.")
		quit(0)
	else:
		quit(1)
	return false


## Two active ships in one formation. Give the first time to read, then
## let the second enter the shot even with much lower aggregate activity.
func _check_director(battle) -> bool:
	var director = load("res://scripts/observer_camera.gd").new(battle)
	var first = battle.ships[0]
	var second = battle.ships[1]
	director.reset(first)
	director._heat[first] = 60.0
	director._heat[second] = 9.0
	director._pick_scene()
	_check(director.subject == first, "Opening shot lost its subject")
	director._float_t = director.CLOSE_HOLD + 0.2
	director._pick_scene()
	_check(director.subject == second, "Capital monopolized the formation")
	director._pick_scene()
	_check(director.subject == second, "Director cut back immediately")
	director.manual = true
	director._start_linger(first, 0.7)
	_check(director._linger_subject == null, "A different breakup took over manual follow")
	director.reset(first)
	_check(director._heat.is_empty() and director._scene.is_empty(), "Stale scene after reset")
	# The useful escort remains clear of the foreground hull. A crossing
	# at the same midpoint only briefly establishes the relative scale.
	var lens := Vector2(0.56, 0.315)
	var neighbors := PackedVector3Array([Vector3(0, 154, -400)])
	var spans := PackedVector3Array([Vector3.RIGHT * 48.0])
	var travel := PackedVector3Array([Vector3.ZERO])
	var held: float = director.companion_score(Basis.IDENTITY, 200.0, lens, neighbors, spans, travel)
	travel[0] = Vector3.UP * 185.0
	var crossing: float = director.companion_score(Basis.IDENTITY, 200.0, lens, neighbors, spans, travel)
	_check(held > crossing and crossing > 0.0, "Director lost sustained escort separation")
	travel[0] = Vector3.ZERO
	for center: Vector3 in [Vector3(0, 0, -400), Vector3(0, 210, -400), Vector3(0, 154, 320)]:
		neighbors[0] = center
		_check(is_zero_approx(director.companion_score(Basis.IDENTITY, 200.0, lens, neighbors, spans, travel)),
				"Director rated a hidden or offscreen companion")
	var light := Vector3(0.71, 0.52, 0.48).normalized()
	_check(director.plating_light(Basis.IDENTITY, Vector3.RIGHT, light) >
			director.plating_light(Basis.IDENTITY, Vector3.LEFT, light), "Lost the sunlit flank")
	# The second ray is a constraint on the projected position, not the
	# distance between the silhouettes. Try both shoulders and aspect ratios.
	for aspect: float in [0.75, 16.0 / 9.0, 2.4]:
		var tan_y := tan(deg_to_rad(director.FORMATION_FOV * 0.5))
		for side: float in [-1.0, 1.0]:
			var eye := Vector3(side * 0.39 * aspect * tan_y, -0.16 * tan_y, -1.0) * 420.0
			var ray := Vector3(-side * 0.36 * aspect * tan_y, 0.18 * tan_y, -1.0).normalized()
			for delta: Vector3 in [Vector3(-300, 450, 200), Vector3(750, -125, -4200)]:
				var pose: Basis = director.formation_basis(delta, eye, ray)
				var far := eye + pose.transposed() * delta
				_check(is_equal_approx(pose.determinant(), 1.0) and far.z < eye.z and
						far.normalized().is_equal_approx(ray), "Formation lost the second ship")
			_check(director.formation_basis(Vector3.UP * 900.0, eye, ray) == director.NO_VIEW,
					"Vertical pair has no stable horizon")
	var cam := Camera3D.new()
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.far = battle.camera.far
	battle.add_child(cam)
	director.update_camera(cam, 1.0 / 60.0)
	_check(not director._pass_reverse and cam.global_basis.z.y > 0.33, "Opening shot lost the horizon")
	var pass_dir: Vector3 = director._pass_axis
	director.update_camera(cam, 1.0 / 30.0)
	_check(director._pass_axis == pass_dir, "Tracking pass changed shoulder between cuts")
	var heading := cam.global_basis.z
	director._start_linger(first, 0.7)
	director.update_camera(cam, 1.0 / 60.0)
	_check(heading.angle_to(cam.global_basis.z) < deg_to_rad(1.0), "Camera jumped at joint failure")
	director.reset(first)
	director._float_t = director.CLOSE_HOLD + 0.1
	director._shot_start = director._float_t
	director.update_camera(cam, 1.0 / 30.0)
	_check(director._pass_reverse and cam.fov > director.FOV_TIGHT + 11.9,
			"Reverse pass did not change focal length")
	_check(director._pass_slide.length() > 0.4 and absf(director._pass_slide.dot(director._pass_axis)) < 0.001,
			"Tracking pass lost its transverse motion")
	director.reset(first)
	director._start_linger(second, 0.7)
	director.update_camera(cam, 1.0 / 60.0)
	var eye := cam.global_position
	var start: Vector3 = first.position
	first.position += Vector3(230, -70, 300)
	first.reset_physics_interpolation()
	director.update_camera(cam, 1.0 / 60.0)
	_check(cam.global_position.distance_to(eye) < 0.02 * director._dist,
			"Motion of the previous subject dragged the camera off the wreck")
	first.position = start
	first.reset_physics_interpolation()
	director.reset(first)
	director._float_t = 2.0 * director.CLOSE_HOLD + 0.25
	director.update_camera(cam, 1.0 / 60.0)
	_check(director._establishing, "No automatic formation pass")
	var hull: AABB = first.hull_mesh.mesh.get_aabb()
	var to_eye: Transform3D = cam.global_transform.affine_inverse() * first.get_global_transform_interpolated()
	var projection := Projection.create_perspective(cam.fov, cam.get_viewport().get_visible_rect().size.aspect(),
			cam.near, cam.far)
	for i in 8:
		var point := to_eye * hull.get_endpoint(i)
		var clip := projection * Vector4(point.x, point.y, point.z, 1.0)
		_check(clip.w > 0.0 and maxf(absf(clip.x), absf(clip.y)) < clip.w and absf(clip.z) <= clip.w,
				"Automatic formation pass clipped the foreground hull")
	director.orbit(Vector2(10, 0))
	director.update_camera(cam, 1.0 / 60.0)
	_check(not director._establishing, "Manual orbit could not release the formation shot")
	cam.free()
	return not _failed


func _check_shadows() -> bool:
	var lod := load("res://scripts/render_lod.gd")
	var sun := DirectionalLight3D.new()
	var previous := 0.0
	for i in 481:
		lod._fit_shadows(sun, i * 0.1)
		var first := sun.directional_shadow_split_1
		var second := sun.directional_shadow_split_2
		_check(first >= previous and first < second and second < sun.directional_shadow_split_3,
			"Unordered directional shadow cascades")
		if i == 0:
			_check(is_equal_approx(first, 0.004), "Close-up shadow map too coarse")
		previous = first
	_check(absf(previous - 0.025) < 1e-8 and is_equal_approx(sun.shadow_blur, 1.0),
		"Zooming out did not restore the fleet shadows")
	sun.free()
	return not _failed


func _check_folds() -> bool:
	var builder := load("res://scripts/ship_builder.gd")
	var finishes := {}
	for key: String in ["hull", "hull2", "hull3", "accent"]:
		var plate: Color = builder._merge_bucket("MCRN", key)[1]
		var cover: Color = builder._merge_bucket("MCRN", "cover_" + key)[1]
		_check(plate.a > 0.5 and cover.a < 0.5 and is_equal_approx(1.0 - plate.a, cover.a),
			"Fitting lost its finish code")
		finishes[roundi(8.0 * cover.a)] = true
	_check(finishes.size() == 4, "Two materials share a coating")
	var surfaces := {}
	builder._emit_box(surfaces, "hull", Transform3D.IDENTITY, Vector3(1.0, 2.0, 3.0), true)
	var verts := PackedVector3Array(surfaces.hull[0])
	var norms := PackedVector3Array(surfaces.hull[1])
	var profile: PackedVector2Array = builder._edge_profile(verts, norms)
	_check(profile.size() == verts.size(), "Missing armor corner data")
	var edges := 0
	for i in range(0, profile.size(), 3):
		var mask := int(profile[i].y)
		for k in 3:
			var a := verts[i + (k + 1) % 3]
			var b := verts[i + (k + 2) % 3]
			var altitude := (verts[i + k] - a).cross(b - a).length() / a.distance_to(b)
			var slope := (mask >> (k * 4)) & 15
			var axis := (a - b).abs().normalized()
			var corner := axis[axis.max_axis_index()] == 1.0
			_check(slope == (15 if corner else 0), "Box edge missing or flat diagonal highlighted")
			_check(profile[i + k].is_equal_approx(Vector2(altitude, mask)), "Incorrect armor edge distance")
			if slope > 0:
				edges += 1
	_check(edges == 24, "Both sides of every box corner should reflect light")
	# One metal surface can carry both rolled edges and radial cap UVs.
	# Check the cached and freshly cut paths with the same three parts.
	var fittings := {}
	builder._emit_box(fittings, "metal", Transform3D.IDENTITY, Vector3(1, 2, 3), true)
	for sides in [6, 10]:
		builder._emit_loft(fittings, {"mat": "metal", "round": sides, "chamfer": 0.0,
			"xf": Transform3D.IDENTITY,
			"sections": [[1.5, 0.06, 0.06, 0, 0], [1.55, 0.06, 0.06, 0, 0]]})
	var stock := [PackedVector3Array(fittings.metal[0]), PackedVector3Array(fittings.metal[1])]
	var fresh := {}
	builder._merge_chunk(fresh, "MCRN", "metal", stock)
	stock.append(builder._edge_profile(stock[0], stock[1], true))
	var cached := {}
	builder._merge_chunk(cached, "MCRN", "metal", stock)
	var metal: PackedVector2Array = cached.metal[3]
	_check(metal == fresh.metal[3] and metal.size() == stock[0].size(), "Metal UVs changed on separation")
	for i in profile.size():
		_check(metal[i] == profile[i] + Vector2(0, 2), "Metal corner confused with cap coordinates")
	var caps := Vector2i.ZERO
	for i in range(profile.size(), metal.size(), 3):
		if metal[i] == Vector2(2, 0):
			caps.x += 1
		elif metal[i] == Vector2(-2, 0):
			caps.y += 1
	_check(caps == Vector2i(12, 20), "Lost a fastener cap or washer")
	return not _failed


# Reproduce the second failure on Okonkwo. Freeze the new cut in the
# pending state so the check does not depend on worker or GPU timing.
func _check_second_break(spec: Dictionary, geo: Dictionary) -> bool:
	var builder := load("res://scripts/ship_builder.gd")
	var fracture := load("res://scripts/hull_fracture.gd")
	var previous := 0b11110  # prow gone
	var remaining := 0b10110  # port sponson gone too
	var cut = fracture.new(spec, geo.sec_surf, geo.struct, previous)
	cut.run(0)
	var g := {"mesh": geo.mesh, "struct": geo.struct, "sec_surf": geo.sec_surf, "masks": {}, "tears": {},
		"frac": {previous: cut.result, remaining: true}}
	var before: ArrayMesh = builder._mask_mesh(g, spec, previous, 0)
	var pending: ArrayMesh = builder._mask_mesh(g, spec, remaining, previous)
	_check(is_equal_approx(before.get_aabb().position.z, pending.get_aabb().position.z),
		"A second failure restored the severed prow")
	_check(pending.get_aabb().position.x > before.get_aabb().position.x,
		"The lost sponson survived in the interim mesh")
	_check(g.tears.has(remaining) and g.tears[remaining].get_surface_count() == 1
		and g.tears[remaining].surface_get_array_len(0) >= cut.result.tear[0].size(),
		"Old torn edges disappeared during the second failure")
	_check(builder._surviving_cut(g, 0b00100, previous).is_empty(),
		"An isolated drive retained the main body's exposed interior")
	return not _failed


## A broken hull selects triangle ranges from the material batches that
## produced the intact ship. Compare the actual full-resolution vertices
## and the original, unmerged sections before any spatial quantization.
func _check_face_ranges(builder: GDScript, spec: Dictionary, geo: Dictionary) -> bool:
	var ranges: Array = builder._section_face_ranges(geo, spec.livery)
	var mesh: ArrayMesh = geo.mesh
	var vertices := PackedVector3Array()
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		if arrays[Mesh.ARRAY_INDEX] != null:
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if indices.size() != mesh.surface_get_array_len(i) or indices != PackedInt32Array(range(indices.size())):
				return false
		vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
	if ranges.size() != geo.sec_surf.size():
		return false
	var total := 0
	for i in ranges.size():
		var spans: PackedInt32Array = ranges[i]
		var expected := PackedVector3Array()
		for part: Array in geo.sec_surf[i].values():
			expected.append_array(part[0])
		var selected := PackedVector3Array()
		for j in range(0, spans.size(), 2):
			var first := 3 * spans[j]
			selected.append_array(vertices.slice(first, first + 3 * spans[j + 1]))
		if selected != expected:
			return false
		# A cover uses surface-local vertex IDs. It must include all
		# buckets for this section and none from its neighbours.
		var cover: Array = builder.section_vertices(mesh, spans)
		if cover.size() != mesh.get_surface_count():
			return false
		var start := 0
		var covered := 0
		for surface in cover.size():
			var length := mesh.surface_get_array_len(surface)
			var limits: Vector2i = cover[surface]
			if limits.x < 0 or limits.y < limits.x or limits.y > length:
				return false
			for j in range(0, spans.size(), 2):
				var first := 3 * spans[j] - start
				if first >= 0 and first < length and (first < limits.x or first + 3 * spans[j + 1] > limits.y):
					return false
			covered += limits.y - limits.x
			start += length
		if covered != selected.size():
			return false
		total += selected.size()
	return total == vertices.size() and total > 0


func _check_classes() -> bool:
	var defs := load("res://scripts/ship_defs.gd")
	var builder := load("res://scripts/ship_builder.gd")
	var cutaway := load("res://scripts/ship_cutaway.gd")
	var fracture := load("res://scripts/hull_fracture.gd")
	for id: String in defs.all_ids():
		var spec: Dictionary = defs.get_def(id)
		var geo: Dictionary = builder.get_geometry(spec)
		_check(_check_face_ranges(builder, spec, geo), id + " has mismatched section face ranges")
		if id == "munroe" and not _check_second_break(spec, geo):
			return false
		if not _check_liners(spec, builder) or not _check_ports(spec, geo, builder):
			return false
		if id in ["morrigan", "munroe", "leonidas", "nathan_hale", "crucible", "anvil", "borealis"]:
			if not _check_window_runs(spec, geo, builder):
				return false
		if not _check_framing(id, geo.mesh.get_aabb()):
			return false
		var shaded := false
		for i in geo.mesh.get_surface_count():
			var material := geo.mesh.surface_get_material(i) as ShaderMaterial
			if material == null or material.shader != builder._finish.SHADER:
				continue
			var map := material.get_shader_parameter(&"hull_visibility") as Texture2D
			if map == null or map.get_size() != Vector2(768, 1280) or map.resource_path.get_file() != id + ".res":
				_check(false, id + " needs a fresh exterior visibility map")
				return false
			shaded = true
		_check(shaded, id + " is missing its exterior material")
		var n: int = geo.struct.sections.size()
		_check(n > 1 and geo.struct.joints.size() >= n - 1, id + " has no complete joint tree")
		for i in n:
			_check(geo.struct.sec_has[i] and not geo.armor_faces[i].is_empty(), id + " has a section without plating")
			# A single isolated section exercises its side of each seam.
			var folds: Array = fracture.first_folds(spec, geo.sec_surf, geo.struct, 1 << i)
			var points: PackedVector3Array = folds[0]
			var normals: PackedVector3Array = folds[1]
			if id == "donnager" and i == 1:
				_check(not points.is_empty(), "Missing initial folds on the Donnager spine")
			_check(points.size() == normals.size() and points.size() == folds[2].size()
				and points.size() % 3 == 0, id + " has incomplete initial tear geometry")
			for k in range(0, points.size(), 3):
				var normal := (points[k+2]-points[k]).cross(points[k+1]-points[k])
				_check(normal.is_finite() and normal.dot(normals[k]) > 0.0,
					id + " has a collapsed or inverted initial tear face")
		var plates: TriangleMesh = builder.armor_mesh(spec, (1 << n) - 1)
		_check(not plates.get_faces().is_empty(), id + " has no plating")
		var job = cutaway.new(spec, geo)
		job.run()
		_check(job.result.skin.size() == n, id + " is missing a hull section")
		_check(job.result.extra.has("_interior") and not job.result.extra._interior[0].is_empty(),
			id + " has no exposed interior")
		for surface: Array in job.result.extra.values():
			var count: int = surface[0].size()
			_check(count % 3 == 0 and count == surface[1].size() and count == surface[2].size(),
				id + " has malformed interior triangles")
	print("Checked %d ship classes." % defs.all_ids().size())
	return not _failed


## The liner is visual geometry. Inspect it separately from the solid
## throat plate so the check can catch an accidentally capped opening.
func _check_liners(spec: Dictionary, builder: Script) -> bool:
	var count := 0
	var cores: Dictionary = builder.get_geometry(spec).drive_cores
	for drive: Dictionary in spec.drives:
		_check(cores.has(drive.pos), spec.id + " has no luminous source at drive throat")
	for part: Dictionary in spec.parts:
		if part.get("mat") != "engine" or not part.get("hollow", false):
			continue
		count += 1
		var rim: Vector3 = part.xf * (Vector3.BACK * part.sections[-1][0])
		var local: Vector3 = part.xf.affine_inverse() * cores[rim]
		_check(local.is_equal_approx(Vector3.BACK * part.sections[0][0]), spec.id + " misplaced drive source")
		var surfaces := {}
		builder._emit_liner(surfaces, part)
		var to_local: Transform3D = part.xf.affine_inverse()
		var clearance: float = part.sections[0][1] * 0.11
		for surface: Array in surfaces.values():
			var v: Array = surface[0]
			var normals: Array = surface[1]
			for i in range(0, v.size(), 3):
				var face: Vector3 = (v[i + 2] - v[i]).cross(v[i + 1] - v[i])
				for k in range(i, i + 3):
					var p: Vector3 = to_local * v[k]
					if not p.is_finite() or Vector2(p.x, p.y).length() < clearance:
						_check(false, spec.id + " obstructed drive throat")
						return false
					if not normals[k].is_normalized() or face.dot(normals[k]) <= 0.0:
						_check(false, spec.id + " malformed drive liner face")
						return false
	_check(count == spec.drives.size(), spec.id + " drive count differs from visible bells")
	return not _failed


## Independently project a rolling hull with the director's lead offset.
## Check the tight and wide ends of the zoom on very different displays.
func _check_framing(id: String, box: AABB) -> bool:
	var director := load("res://scripts/observer_camera.gd")
	for aspect: float in [0.75, 16.0 / 9.0, 2.4]:
		for lens: float in [35.0, 47.0, 50.0, 62.0]:
			var projection := Projection.create_perspective(lens, aspect, 0.5, 400000.0)
			for i in 24:
				var rot := Basis.from_euler(Vector3(0.35 * i, 0.68 * i, -0.19 * i))
				var xf := Transform3D(rot, Vector3(0.08, -0.09, -0.03) * box.size.z)
				xf.origin.z -= director.fit_distance(box, xf, lens, aspect)
				var extent := 0.0
				for j in 8:
					var p := xf * box.get_endpoint(j)
					var clip := projection * Vector4(p.x, p.y, p.z, 1.0)
					if clip.w <= 0.5:
						_check(false, id + " crosses the camera near plane")
						return false
					extent = maxf(extent, maxf(absf(clip.x), absf(clip.y)) / clip.w)
				if not is_equal_approx(extent, 0.88):
					_check(false, id + " lost framing margin at aspect %s, FOV %s" % [aspect, lens])
					return false
	return true


## Check the longitudinal pressure windows on both flanks. Project through
## the actual glass out to space, including the final trim and pods.
func _check_window_runs(spec: Dictionary, geo: Dictionary, builder: Script) -> bool:
	var shell: TriangleMesh = builder.triangle_mesh(spec)
	var sides := Vector2i.ZERO
	var words: Array[AABB] = []
	for part: Dictionary in spec.parts:
		if part.has("stencil") and not words.has(part.stencil):
			words.append(part.stencil)
	for section: Dictionary in geo.sec_surf:
		if not section.has("windows"):
			continue
		var glass: PackedVector3Array = section.windows[0]
		for k in range(0, glass.size(), 6):
			var a := glass[k]
			var b := glass[k + 1] + glass[k + 2] - a
			var n: Vector3 = section.windows[1][k]
			# Munroe has sloped bow strips. The transverse bridge on Leonidas
			# also has two thin end caps with normals pointing out to the sides.
			if spec.id in ["munroe", "leonidas"] and (absf(n.x) <= 0.92 or absf(b.z - a.z) < 0.5 * builder.PANE):
				continue
			# Include the flange outside the actual glass and both end seals.
			var rim := Vector3(0.15, 0.335 * absf(a.y - b.y), 0.12)
			var frame := AABB(a.min(b) - rim, (a - b).abs() + 2.0 * rim)
			for area: AABB in words:
				_check(not frame.intersects(area), spec.id + " window overlaps paint at " + str(area.get_center()))
			var count := roundi((b.z - a.z) / builder.PANE)
			_check(count > 0 and absf(n.x) > 0.92, spec.id + " malformed window run")
			for i in count:
				var p := a.lerp(b, 0.5)
				p += Vector3(-n.z / n.x, 0, 1) * ((i + 0.5 - count * 0.5) * builder.PANE)
				_check(shell.intersect_segment(p + n * 0.005, p + n * spec.length).is_empty(),
					spec.id + " window blocked at " + str(p))
				sides[0 if n.x < 0 else 1] += 1
	_check(mini(sides.x, sides.y) >= 3, spec.id + " missing flank glazing")
	return not _failed


func _check_ports(spec: Dictionary, geo: Dictionary, builder: Script) -> bool:
	var shell: TriangleMesh = builder.triangle_mesh(spec)
	var centers := {}
	_check(geo.rcs_ports.size() == 20, spec.id + " missing maneuvering ports")
	for port: Dictionary in geo.rcs_ports:
		var p: Vector3 = port.pos
		var n: Vector3 = port.dir
		var r: float = port.radius
		_check(not centers.has(p), spec.id + " has coincident jets")
		centers[p] = true
		var reach: float = clampf(spec.length*0.082, 3.4, 24.0)*port.scale
		_check(shell.intersect_segment(p+n*0.01,p+n*reach).is_empty(),
			spec.id + " blocked maneuvering jet at " + str(p))
		# Probe the actual rolled lip on both sides and the dark
		# recessed throat in between. All three must belong to this pod.
		var tangent := Vector3.RIGHT if n.x == 0.0 else Vector3.BACK
		for offset: float in [-1.1,0.0,1.1]:
			var q := p + tangent*r*offset
			var hit := shell.intersect_segment(q+n*r*0.2,q-n*r*1.2)
			var depth := r*0.26/0.245 if offset == 0.0 else 0.0
			_check(not hit.is_empty() and q.distance_to(hit.position+n*depth) < 0.002,
				spec.id + " has an obstructed or misaligned nozzle at " + str(p))
	return not _failed


func _check_drive_lights(battle: Node) -> bool:
	var ship = _fresh_ship(battle, "light_cruiser")
	var jets = ship._rcs_fx
	jets.step(0.05,Vector3.ONE,Vector3.ONE)
	var mask: int = ship.structure.attached
	var burning := 0
	for i in jets._count:
		if jets._intensity[i] > 0.0:
			ship.structure.attached &= ~(1 << jets._section[i])
			burning += 1
	_check(burning > 0, "Thruster release test requires a firing pod")
	jets.step(0.001,Vector3.ONE,Vector3.ONE)
	_check(not jets._vis and jets._intensity.count(0.0) == jets._count, "Plume survived its detached pod")
	ship.structure.attached = mask
	_check(ship._plumes.size() == 4, "Expected four illuminated bells")
	var cores: Dictionary = load("res://scripts/ship_builder.gd").get_geometry(ship.def).drive_cores
	for throttle: float in [1.0, 0.25, 0.0]:
		ship._throttle_vis = throttle
		ship._update_visuals(0.0)
		for enabled: bool in [true, false, true]:
			ship.set_lod(true, enabled)
			for plume in ship._plumes:
				if throttle > 0.0:
					var start: Vector3 = plume[0].transform * Vector3(0, 0.5, 0)
					_check(start.is_equal_approx(cores[plume[3]]), "Exhaust starts outside the liner throat")
					_check(start.is_equal_approx(plume[1].position) and start.is_equal_approx(plume[5].position),
						"Plume and aperture moved apart under throttle")
				var lamp: OmniLight3D = plume[7]
				var radius: float = plume[2]
				var offset: Vector3 = lamp.position - plume[3]
				_check(lamp.visible == (enabled and throttle > 0.0), "Drive light outlived its plume")
				_check(offset.x == 0.0 and offset.y == 0.0 and offset.z > 0.0 and offset.z < radius,
					"Drive light off its nozzle axis")
				if lamp.visible:
					_check(is_equal_approx(lamp.light_energy / (radius * radius), 21.0 * throttle),
						"Drive light did not recover its throttle after LOD change")
	ship.queue_free()
	return not _failed


func _check_damage(battle: Node) -> bool:
	var s = battle.player
	_check(s.class_id == "corvette", "Run with --ship=corvette")
	if _failed:
		return false
	var miss: Dictionary = s.armor_hit(Vector3(5.4, 5, -15), Vector3(5.4, 5, -9))
	_check(miss.is_empty(), "Empty space in the chamfer registered as armor")
	var start := Vector3(-60, 1, -13)
	var end := Vector3(60, 1, -13)
	var contact: Dictionary = s.armor_hit(start, end)
	_check(not contact.is_empty() and contact.normal.x < -0.9 and absf(contact.normal.z) > 0.01,
		"Forward plating should have an angled normal")
	if _failed:
		return false
	var i: int = contact.box_i
	var initial: float = s.plate(i, Vector3.RIGHT)
	for pen: float in [0.1, 37.0, 2200.0]:
		var hit := contact.duplicate()
		var scars: int = battle.effects.scar_count(s)
		s.take_kinetic(hit, pen, 38.0, 0, 0, 0, null)
		battle.effects.rail_hit(s, hit, hit.penetrated)
		_check(hit.penetrated == (pen > 1.0), "Unexpected entry at %s" % pen)
		_check(hit.through == (pen > 100.0), "Unexpected exit at %s" % pen)
		_check(hit.leak == hit.penetrated, "Pressure loss should follow the breach")
		_check(battle.effects.scar_count(s) - scars == (2 if hit.through else 1), "Wrong scar count")
		if not hit.through:
			_check(s.plate(i, Vector3.LEFT) < initial and s.plate(i, Vector3.RIGHT) == initial,
				"A stopped hit damaged the opposite face")
		else:
			_check(hit.exit_point.x > 5.0 and hit.exit_normal.x > 0.9, "Exit on wrong facet")
	# Weaken the connection from the crew deck to engineering. On failure,
	# the intact joint between the crew and flight decks keeps them together.
	var ids: Dictionary = s.structure.layout.ids
	var original: int = s.structure.attached
	var before: int = battle.effects.fragments.size()
	var seam = null
	for j in s.structure.joints:
		if j.a == ids.shoulders and j.b == ids.waist:
			seam = j
	_check(seam != null, "Missing shoulder joint")
	if seam == null:
		return false
	s.structure.damage(seam, seam.hp * 0.99, [])
	s.structure.flush()
	_check(original == s.structure.attached, "A weakened joint separated early")
	s.structure.damage(seam, seam.hp, [])
	s.structure.flush()
	var fore: int = (1 << ids.bow) | (1 << ids.shoulders)
	_check(s.structure.attached == (original & ~fore), "The wrong sections separated")
	_check(battle.effects.fragments.size() == before + 1, "Connected decks should tumble as one piece")
	_check(s.armor_wear.size() == 6 * s.hull_boxes.size(), "Plating lost alignment after breakup")
	_check(s.armor_hit(start, end).is_empty(), "Detached bow is still part of the ship")
	var piece = battle.effects.fragments.back()
	var xf: Transform3D = piece.body.global_transform
	_check(not piece.hit_test(xf * start, xf * end).is_empty(), "Detached bow lost its plating")
	_check(piece.hit_test(xf * Vector3(5.4, 5, -15), xf * Vector3(5.4, 5, -9)).is_empty(), "Wreck chamfer became solid")

	# A plain loss of the ship has no mechanical effect on the remnant.
	var attached: int = s.structure.attached
	var survivor = s.structure.joints[0]
	var hp: float = survivor.hp
	s.destroy("disabled", null)
	_check(not s.alive and s.visible and s.structure.attached == attached, "Power loss hid or split the hull")
	_check(survivor.hp == hp and battle.effects.fragments.size() == before + 1, "Power loss damaged a joint")
	return not _failed


func _fresh_ship(battle: Node, id: String):
	var s = battle.player.get_script().new()
	s.setup(load("res://scripts/ship_defs.gd").get_def(id), "Test " + id, battle)
	battle.add_child(s)
	return s


func _check_venting(battle: Node) -> bool:
	var ship = _fresh_ship(battle, "corvette")
	var fx = battle.effects
	fx.clear_all()
	var opening := Vector3(-5.7, 0.0, -11.7)
	var section: int = ship.structure.section_at(opening)
	var cs = ship.crew_sys
	var dt := 1.0 / 60.0
	var camera: Vector3 = ship.global_position
	var deck = load("res://scripts/crew_deck.gd").new(Color.ORANGE)
	var member = ship.crew[0]
	member.section_idx = section
	deck.atmosphere(cs, member, null, 0.0, Transform3D.IDENTITY)
	var air: Mesh = deck._equipment.mesh
	member.section_idx = ship.structure.layout.module_section.reactor
	deck.atmosphere(cs, member, null, dt, Transform3D.IDENTITY)
	_check(deck._equipment.mesh != air, "Engineering did not get machinery")
	member.section_idx = section
	deck.atmosphere(cs, member, null, dt * 2.0, Transform3D.IDENTITY)
	_check(deck._equipment.mesh == air, "Flight deck retained machinery")
	deck.free()

	cs.section_breaches[section] = 1
	cs.section_pressure[section] = 0.36
	for i in fx.MAX_VENTS + 1:
		fx.vent(ship, opening, Vector3.LEFT)
	_check(fx._vents.size() == fx.MAX_VENTS, "Vent limit exceeded")
	fx._step_vents(dt, camera, false)
	var pool: MultiMesh = fx._vapor.mm
	_check(pool.visible_instance_count == 0, "Hidden vent emitted vapor")
	for i in 120:
		fx._step_vents(dt, camera, true)
	_check(pool.visible_instance_count == pool.instance_count, "Vapor pool never saturated")
	cs.section_breaches[section] = 0
	fx._step_vents(dt, camera, true)
	_check(fx._vents.is_empty() and pool.visible_instance_count > 0, "Sealing erased the released cloud")
	for i in 60:
		fx._step_vents(dt, camera, true)
	_check(pool.visible_instance_count == 0, "Spent vapor still drawing")

	cs.section_breaches[section] = 1
	fx.vent(ship, opening, Vector3.LEFT)
	fx._step_vents(dt, camera, true)
	var vent = fx._vents.front()
	var joint = ship.structure.joints[0]
	ship.structure.damage(joint, joint.hp, [])
	ship.structure.flush()
	_check(vent.source == fx.fragments.back().body, "Vent did not follow its separated section")
	fx._step_vents(dt, camera, true)
	_check(vent.pressure > 0.30 and vent.pressure < 0.36, "Separation reset the vent pressure")
	for i in 300:
		fx._step_vents(dt, camera, true)
	_check(not fx._vents.has(vent), "Detached cabin supplied gas indefinitely")
	var debris = fx._get_debris_pool("MCRN", fx.Scrap.PLATE)
	fx._add_debris_piece(debris, Vector3.ZERO, Vector3.ZERO, Basis.IDENTITY, Vector3.ONE, Vector3.ONE, 2.0)
	var pools := [fx._sparks, fx._glitter, fx._streaks, fx._spray_pool, fx._cold_puffs,
			fx._ignitions, fx._flashes, fx._wakes]
	for cycle in pools:
		cycle.cycle(Transform3D.IDENTITY, Color.WHITE)
	fx.clear_all()
	_check(fx._vents.is_empty() and pool.visible_instance_count == 0, "Vapor survived battle reset")
	_check(debris.count == 0 and not debris.mmi.visible, "Debris survived battle reset")
	for cycle in pools:
		_check(cycle.mm.visible_instance_count == 0, "Timed effects survived battle reset")
		cycle.cycle(Transform3D.IDENTITY, Color.WHITE)
		_check(cycle.mm.visible_instance_count == 1, "Timed effect did not restart at slot zero")
	fx.clear_all()
	return not _failed


func _check_failures(battle: Node) -> bool:
	# The same reactor blast should strain the crew-deck joint, separate
	# the adjacent skirt and leave the bow joint untouched.
	var s = _fresh_ship(battle, "corvette")
	var ids: Dictionary = s.structure.layout.ids
	var before: int = battle.effects.fragments.size()
	var attached: int = s.structure.attached
	var joints := {}
	for j in s.structure.joints:
		joints[j.a] = j
	s._start_breach(s.mod.reactor, 0.1)
	s._update_breach(0.05)
	_check(s.alive and s.mod.shop.functional() and joints[ids.skirt].frac() == 1.0, "Blast arrived early")
	s._update_breach(0.06)
	_check(not s.alive and s.visible and s.mod.reactor.wrecked and s.mod.shop.wrecked, "Missing local reactor damage")
	_check(s.mod.cic.frac() == 1.0 and s.crew_sys.section_pressure[ids.bow] == 1.0, "Failure reached sealed bow")
	_check(joints[ids.bow].frac() == 1.0 and joints[ids.skirt].hp == 0.0, "Wrong joints affected")
	_check(joints[ids.shoulders].frac() > 0.0 and joints[ids.shoulders].frac() < 1.0, "Expected a strained joint")
	_check(s.structure.attached == (attached & ~(1 << ids.skirt)), "Only the skirt should separate")
	_check(battle.effects.fragments.size() == before + 1, "Reactor created unearned fragments")
	_check(battle.effects.fragments.back()._flare_at < 0.0, "A consumed failure scheduled a second flash")

	# A second magazine has a different position. Damage the adjacent
	# command joint but leave all sections attached, even on total loss.
	var full_hp := 0.0
	for fraction: float in [1.0, 0.25]:
		var ship = _fresh_ship(battle, "donnager")
		var original: int = ship.structure.attached
		var near = ship.structure.joints[0]
		var far = ship.structure.joints.back()
		var magazine = ship.mod.magazine2
		magazine.take_damage(magazine.hp)
		ship.torpedoes_left = 0
		ship._start_breach(magazine, 0.1, fraction)
		ship._update_breach(0.11)
		_check(not ship.alive and ship.visible and ship.structure.attached == original, "Intact wreck lost sections")
		_check(magazine.wrecked and ship.mod.reactor.frac() == 1.0, "Magazine blast on wrong deck")
		_check(near.frac() < 1.0 and near.hp > 0.0 and far.frac() == 1.0, "Magazine shock did not fall off")
		_check(battle.effects.fragments.size() == before + 1, "Intact joints spawned debris sections")
		if fraction == 1.0:
			_check(not ship.mod.quarters.functional(), "Nearby crew deck escaped a full magazine blast")
			full_hp = near.hp
		else:
			_check(near.hp > full_hp and ship.mod.quarters.functional(), "Partial magazine did full damage")

	# The same shock can finish a weakened connection. Connected sections
	# on the far side still remain together.
	var weak = _fresh_ship(battle, "donnager")
	var seam = weak.structure.joints[0]
	weak.structure.damage(seam, seam.hp * 0.99, [])
	weak.structure.flush()
	_check(not weak.structure.broken_up(), "Joint failed before detonation")
	weak._start_breach(weak.mod.magazine2, 0.1)
	weak._update_breach(0.11)
	_check(seam.hp == 0.0 and weak.structure.broken_up(), "Blast did not finish a weakened joint")
	_check(battle.effects.fragments.size() == before + 2, "Wrong number of ruptured joints")
	return not _failed


func _check_transmission(battle: Node) -> bool:
	var model := load("res://scripts/damage_model.gd")
	# A second failure can occur before the first damaged joint is flushed.
	# Exercise the same geometry either side of that connectivity change.
	for cut: bool in [false, true]:
		var s = _fresh_ship(battle, "corvette")
		var isolated = s.crew[0]
		isolated.pos = Vector3(0, 0, 2)
		var nearby = s.crew[1]
		nearby.pos = s.mod.shop.aabb.get_center()
		var seam = s.structure.joints[1]
		if cut:
			s.structure.damage(seam, seam.hp, [])
		model.blast(s, nearby.pos, 15.0, 24.0, null, true)
		_check(nearby.hp < 100.0 and s.mod.shop.frac() < 1.0, "Failure missed its own compartment")
		_check((isolated.hp == 100.0) == cut and (s.mod.quarters.frac() == 1.0) == cut,
			"Crew and equipment did not respect the severed section")
		_check((s.structure.joints[0].frac() == 1.0) == cut, "Shock crossed a failed connection")
		s.structure.flush()
		_check(s.structure.broken_up() == cut, "Structural isolation split a healthy hull")

	# On a forked hull, a short line across empty space is not a path through
	# the bridge. Pressure and crew assignments must also use the side decks.
	for id: String in ["anvil", "crucible"]:
		var ship = _fresh_ship(battle, id)
		var lay: Dictionary = ship.structure.layout
		for m in ship.modules:
			if m.type in ["compartment", "magazine"]:
				var si: int = lay.module_section[m.id]
				_check(si != lay.core and si == ship.structure.section_at(m.aabb.get_center()),
					id + " side compartment assigned to the bridge")
		for i in ship.def.crew.size():
			_check(lay.crew_section[i] == ship.structure.section_at(ship.def.crew[i].pos),
				id + " crew berth on wrong deck")
		var local = ship.mod.magazine
		var point: Vector3 = local.aabb.get_center()
		if id == "crucible":
			var opposite = ship.crew[1]
			opposite.pos = ship.mod.magazine2.aabb.get_center()
			model.blast(ship, point, 47.0, 24.0, null, true)
			_check(ship.structure.joints[0].frac() < 1.0 and ship.structure.joints[1].frac() == 1.0,
				"Shock took a shortcut across the fork")
			model.blast(ship, point, 75.0, 24.0, null, true)
			_check(opposite.hp == 100.0 and ship.mod.magazine2.frac() == 1.0,
				"Internal failure crossed empty space between side decks")
			model.blast(ship, point, 145.0, 8.0, null, true)
			_check(opposite.hp < 100.0 and ship.mod.magazine2.frac() < 1.0,
				"Connected side decks blocked all transmission")
		model.internal_blast(ship, local, 0.01, null)
		var side: int = lay.module_section[local.id]
		_check(ship.crew_sys.section_pressure[side] < 1.0 and ship.crew_sys.section_pressure[lay.core] == 1.0,
			id + " failure vented the wrong deck")
		# A pending failure leaves with the deck that owns its component.
		ship._start_breach(local, 0.1)
		for j in ship.structure.joints:
			if j.a == side:
				ship.structure.damage(j, j.hp, [])
		ship.structure.flush()
		ship._update_breach(0.2)
		_check(ship.alive and local.detached and ship.breach_timer < 0.0,
			id + " detached countdown destroyed the surviving hull")
		_check(model.internal_blast(ship, local, 1.0, null) == 0.0, id + " detached module still active")
		if not _check_fragment_flare(battle, ship, point):
			return false
	return not _failed


func _check_fragment_flare(battle: Node, ship: Node, point: Vector3) -> bool:
	var fx = battle.effects
	var count: int = fx.fragments.size()
	var piece = fx.fragments.back()
	var start: float = battle.time
	var hp: float = ship.structure.joints[0].hp
	piece.step(0.05)
	_check(is_equal_approx(piece._flare_at, start + 0.1), "Countdown lost when the deck separated")
	battle.time = start + 0.11
	piece.step(0.06)
	var light: Array = fx._light_reqs.back()
	var center: Vector3 = piece.body.global_transform * point
	_check(piece._flare_at < 0.0 and center.is_equal_approx(light[0] + light[9] * 0.06),
		"Flash missed its moving compartment")
	var drift: Vector3 = piece.velocity + piece.ang_vel.cross(center - piece.global_position)
	_check(drift.is_equal_approx(light[9]), "Flash ignored fragment spin")
	piece.step(0.02)
	_check(is_same(light, fx._light_reqs.back()), "A detached countdown triggered twice")
	piece.carry_flare({"at": start, "origin": point, "size": 5.0})
	_check(piece._flare_at < 0.0, "A stale breakup event replayed its flash")
	piece.carry_flare({"at": start + 0.2, "origin": point, "size": 5.0})
	battle.time = start + 1.0
	piece.step(0.02)
	_check(piece._flare_at < 0.0 and is_same(light, fx._light_reqs.back()), "Clock jump replayed an expired flash")
	battle.time = start
	_check(ship.alive and ship.structure.joints[0].hp == hp and fx.fragments.size() == count,
		"Detached visual changed the surviving hull")
	return not _failed


## Reliable breakups may arrive before the rendered ship reaches the seam.
## Compare a client with irregular updates against a fixed-step host in orbit.
func _check_release(battle: Node) -> bool:
	var ship = _fresh_ship(battle, "corvette")
	ship.net_remote = true
	var dt := 1.0 / Engine.physics_ticks_per_second
	var released := 0.5
	var launch := Transform3D(Basis(Vector3.UP, 0.26), Vector3(-4501, 3798, -62298))
	var vel := Vector3(-3.4, -1.7, 700.7)
	var spin := Vector3(0.013, -0.041, -0.004)
	var ids: Dictionary = ship.structure.layout.ids
	var group: int = (1 << ids.bow) | (1 << ids.shoulders)
	var motion := {group: PackedVector3Array([vel, spin])}
	var start: float = battle.time
	battle.time = 0.0
	ship.transform = launch.translated(-vel * released)
	ship.structure.apply_remote_break(ship.structure.attached & ~group, motion, {},
		{"at": released, "pose": launch})
	var piece = battle.effects.fragments.back()
	battle.time = released - dt
	ship.transform = launch.translated(-vel * dt)
	piece.step(dt)
	_check(piece.body.global_position.distance_to(ship.global_position) < 0.01, "Early release left the hull")
	var expected := launch.translated_local(piece._hull_origin)
	var exp_w := spin
	var frag_cls := load("res://scripts/ship_fragment.gd")
	for tick in range(1, 361):
		expected.origin += vel * dt
		var sp: Array = frag_cls.advance_spin(expected.basis, exp_w, piece.inertia_body, dt)
		expected.basis = sp[0]
		exp_w = sp[1]
		if tick % 11 == 0 or tick % 17 == 0:
			var sub_tick := dt * 0.37
			battle.time = released + tick * dt + sub_tick
			piece.step(dt)
			var forward: Vector3 = (frag_cls.advance_spin(expected.basis, exp_w, piece.inertia_body, sub_tick)[0] as Basis).z
			_check(piece.global_position.distance_to(expected.origin + vel * sub_tick) < 0.012,
				"Remote wreck drifted off the launch trajectory")
			_check(piece.global_basis.z.distance_to(forward) < 0.0001,
				"Remote wreck spin followed the packet arrival time")
	battle.time = start
	return not _failed


func _check_crew(battle: Node) -> bool:
	var s = _fresh_ship(battle, "corvette")
	var cs = s.crew_sys
	var tech = s.crew.back()
	tech.dest_pos = Vector3(1.3, 0.8, -13)
	tech.buckled = false
	cs._route(tech)
	_check(tech.route.size() >= 4, "Cross-deck trip skipped the lift")
	for i in 150:
		cs._step_movement(tech, 0.1, 0.0)
	_check(tech.pos.is_equal_approx(tech.dest_pos), "Crew got stranded in transit")
	var c = s.crew[0]
	var helper = s.crew[1]
	var sealed = s.crew[2]
	var far = s.crew[3]
	var site := Vector3(5.2, 0, 7.9)
	for person in [c, helper, sealed]:
		person.pos = site - Vector3.RIGHT
		person.section_idx = s.structure.section_at(person.pos)
	c.dest_pos = site
	c.buckled = false
	c.task = "transit"
	var old: Vector3 = c.pos
	cs._step_movement(c, 0.05, 0.0)
	_check(c.pos.x > old.x and c.section_idx == s.structure.section_at(site), "Crew failed to move toward repair")
	sealed.buckled = false
	sealed.pos.z += 3.0
	far.buckled = false
	far.pos = Vector3(-4, 0, 7.9)
	var count: int = battle.effects.adrift.size()
	cs.on_penetration(site, 300.0)
	_check(s.crew.has(c) and battle.effects.adrift.size() == count, "Small puncture expelled crew")
	cs.section_pressure[c.section_idx] = 0.0
	cs.blast_opening(site, 5.0, 380.0, false)
	_check(s.crew.has(c), "An evacuated compartment expelled crew")
	cs.section_pressure[c.section_idx] = 1.0
	s.velocity = Vector3(100, -500, 0)
	s.ang_vel = Vector3(0, 0, 0.1)
	s.take_blast(site, 1.9, 225.0, null)
	_check(battle.effects.adrift.size() == count + 1 and battle.effects.adrift.has(c), "Expected one crew member overboard")
	_check(s.crew.has(helper) and s.crew.has(sealed) and s.crew.has(far), "Belt, deck or distance failed to protect crew")
	_check(s.stations.captain == null and not s.crew.has(c), "Ejected crew still assigned")
	if _failed:
		return false
	var drift = battle.effects.adrift[c]
	_check(drift.velocity.x > s.velocity.x and drift.velocity.y > s.velocity.y, "Lost pressure impulse or parent rotation")
	var crossing_time: float = -drift.seconds_clear()
	var departure: Transform3D = drift.deck_pose()
	_check(crossing_time > 0.0 and departure.origin.is_equal_approx(c.pos) and departure.basis.y.is_equal_approx(Vector3.FORWARD),
		"Ejection must start at the crew member's deck location and attitude")
	drift.step(crossing_time * 0.5, Vector3.ZERO)
	var halfway: Transform3D = drift.deck_pose()
	_check(drift.seconds_clear() < 0.0, "Camera left the deck before the suit")
	drift.step(crossing_time * 0.5, Vector3.ZERO)
	var cleared: Transform3D = drift.deck_pose()
	_check(absf(drift.seconds_clear()) < 0.001 and (halfway.origin - departure.origin).is_equal_approx((cleared.origin - departure.origin) * 0.25),
		"Deck camera and accelerating body diverged during ejection")
	drift.step(1.0, Vector3.ZERO)
	var prior: Transform3D = drift.transform
	drift.step(0.5, Vector3.ZERO)
	_check((drift.position - prior.origin).distance_to(drift.velocity * 0.5) < 0.01, "Drift is not inertial")
	_check(drift.basis != prior.basis and drift.basis.is_conformal(), "Suit did not tumble rigidly")

	# Open an actual structural seam rather than an explosive hole.
	var torn = _fresh_ship(battle, "corvette")
	var free = torn.crew.back()
	free.buckled = false
	free.pos = Vector3(0, 0, 4.5)
	free.section_idx = torn.structure.section_at(free.pos)
	var joint = torn.structure.joints[1]
	torn.structure.damage(joint, joint.hp, [])
	torn.structure.flush()
	_check(battle.effects.adrift.has(free), "Torn pressure deck did not expel unrestrained crew")
	var view = load("res://scripts/crew_view.gd")
	var people = view.tracked_crew(s, battle.effects.adrift)
	_check(people.has(c) and not people.has(free), "Reopened camera lost crew or mixed ships")

	# A moving articulated rig keeps finite, independent transforms. The
	# couch disappears as its occupant leaves the station.
	var rig = load("res://scripts/crew_rig.gd").new("engineer", 2, "MCRN")
	var seated: int = rig.multimesh.visible_instance_count
	var distant = rig.multimesh.mesh
	rig.set_closeup(true)
	_check(rig.multimesh.mesh.radial_segments > distant.radial_segments, "Portrait did not refine suit geometry")
	_check(rig.multimesh.mesh.material == distant.material, "Portrait lost suit finish")
	rig.pose(0.4, "station", true)
	_check(rig._helmet.visible and rig._helmet.transform.is_finite(), "Portrait helmet not on the rig")
	_check(rig._helmet.mesh.get_surface_count() == 1, "Portrait helmet must batch as one mesh")
	var deck = load("res://scripts/crew_deck.gd").new(Color.ORANGE)
	var station := Vector3(-4.9, 2.25, -7.1)
	deck.station(station, true, 1.0, false)
	_check((deck.transform * deck._mount.position).is_equal_approx(station + Vector3.BACK * 0.94),
		"Couch left its suspension")
	var bay: Mesh = deck.mesh
	deck.station(station, false, 0.12, true)
	_check(not deck._mount.visible and deck.mesh != bay, "Climber carried a couch or floor into the lift")
	deck.free()
	rig.set_closeup(false)
	rig.pose(0.5, "station", true)
	_check(not rig._helmet.visible and rig.multimesh.visible_instance_count == seated, "Portrait leaked into cutaway")
	_check(rig.multimesh.mesh == distant and seated <= rig.multimesh.instance_count, "Invalid suit LOD or capacity")
	rig.aboard(Vector3.ZERO, Vector3.UP, "transit", false, 0.8, 1.0, 0.1, false)
	var first: float = rig._phase
	var initial := PackedVector3Array()
	for i in rig.multimesh.visible_instance_count:
		initial.append(rig.multimesh.get_instance_transform(i).origin)
	rig.aboard(Vector3.UP * 0.32, Vector3.UP, "transit", false, 0.8, 1.1, 0.1, false)
	_check(rig.multimesh.visible_instance_count < seated, "Crew carried the couch on a repair")
	_check(rig._phase > first and rig.position.y > 0, "Gait did not advance with transit")
	var articulated := 0
	for i in rig.multimesh.visible_instance_count:
		var tr: Transform3D = rig.multimesh.get_instance_transform(i)
		_check(tr.is_finite(), "Non-finite suit geometry")
		if initial[i].distance_to(tr.origin) > 0.08:
			articulated += 1
	# The dummy headless renderer always returns identity transforms.
	if DisplayServer.get_name() != "headless":
		_check(articulated > 10, "No limb articulation during transit")
	rig.free()
	return not _failed


func _check_chunks(battle: Node) -> bool:
	var builder := load("res://scripts/ship_builder.gd")
	var defs := load("res://scripts/ship_defs.gd")
	var hf_cls := load("res://scripts/hull_fracture.gd")
	# 1. Every collidable section across all 20 classes must have >= 1 CHUNK_PLATING chunk.
	for id: String in defs.all_ids():
		var def: Dictionary = defs.get_def(id)
		var g: Dictionary = builder.get_geometry(def)
		var st_lay: Dictionary = g.struct
		var chs: Array = st_lay.get("chunks", [])
		_check(not chs.is_empty(), "%s generated zero hull chunks" % id)
		for si in st_lay.sections.size():
			if not st_lay.sec_has[si]:
				continue
			var n_plate := 0
			for ci: int in st_lay.section_chunks[si]:
				if int(chs[ci].kind) == builder.CHUNK_PLATING:
					n_plate += 1
			_check(n_plate > 0, "%s section %s has zero CHUNK_PLATING chunks" % [id, st_lay.sections[si].name])
	# 2. Zero empty extract_chunk_piece chunks on corvette, amun_ra, and donnager.
	for id: String in ["corvette", "amun_ra", "donnager"]:
		var def: Dictionary = defs.get_def(id)
		var g: Dictionary = builder.get_geometry(def)
		var chs: Array = g.struct.chunks
		var empty_n := 0
		for ci in chs.size():
			var pc: Dictionary = hf_cls.extract_chunk_piece(def, g.sec_surf, g.struct, chs[ci])
			if pc.empty:
				empty_n += 1
		_check(empty_n == 0, "%s had %d/%d empty chunk extractions" % [id, empty_n, chs.size()])
	# 3. Donnager interior-vs-exterior field alignment check (must match within bounded tolerance).
	var don_def: Dictionary = defs.get_def("donnager")
	var don_g: Dictionary = builder.get_geometry(don_def)
	var don_cut: Dictionary = hf_cls.chunk_cut(don_def, don_g.struct, don_g.struct.chunks[0], 1.0)
	var max_div := 0.0
	for k in 12:
		var q: Vector3 = don_cut.c + don_cut.u * (float(k - 6) * 0.15 * float(don_cut.hu)) + don_cut.v * (float((k % 5) - 2) * 0.25 * float(don_cut.hv))
		max_div = maxf(max_div, absf(float(hf_cls._field(don_cut, q, false)) - float(hf_cls._field(don_cut, q, true))))
	_check(max_div < 3.5, "Interior/exterior fracture field diverged by %.2fm on Donnager" % max_div)
	# 4. Single and overlapping adjacent chunk wounds must produce zero exact same-normal interior duplicates.
	var cor_def: Dictionary = defs.get_def("corvette")
	var cor_g: Dictionary = builder.get_geometry(cor_def)
	var cor_chs: Array = cor_g.struct.chunks
	var pair_a := -1
	var pair_b := -1
	for ci in cor_chs.size():
		if int(cor_chs[ci].kind) != builder.CHUNK_PLATING:
			continue
		for nb: int in cor_chs[ci].neighbors:
			if int(cor_chs[nb].section) == int(cor_chs[ci].section) and int(cor_chs[nb].kind) == builder.CHUNK_PLATING:
				pair_a = ci
				pair_b = nb
				break
		if pair_a >= 0:
			break
	if pair_a >= 0 and pair_b >= 0:
		var full_m: int = (1 << cor_g.struct.sections.size()) - 1
		var hf_adj = hf_cls.new(cor_def, cor_g.sec_surf, cor_g.struct, full_m, 1.0, PackedInt32Array([pair_a, pair_b]))
		hf_adj.run(0)
		var intr: Variant = hf_adj.result.extra.get(hf_cls.INTERIOR)
		if intr is Array and not (intr[0] as PackedVector3Array).is_empty():
			var iv: PackedVector3Array = intr[0]
			var ino: PackedVector3Array = intr[1]
			var seen := {}
			var dups := 0
			for ti in range(0, iv.size(), 3):
				var p0 := Vector3i((iv[ti] * 1000.0).round())
				var p1 := Vector3i((iv[ti + 1] * 1000.0).round())
				var p2 := Vector3i((iv[ti + 2] * 1000.0).round())
				var n := Vector3i((ino[ti] * 100.0).round())
				var pts := [p0, p1, p2]
				pts.sort()
				var k := [pts, n]
				if seen.has(k):
					dups += 1
				else:
					seen[k] = true
			_check(dups == 0, "Overlapping adjacent chunk wounds produced %d duplicate interior triangles" % dups)
	# 4b. Unrelated chunk loss must never allow armor_hit() to bypass intact plating on opposite flank.
	var s_bp = _fresh_ship(battle, "corvette")
	s_bp.structure.damage_chunk(0, s_bp.structure.chunk_bond_max[0] * 2.0, [], Vector3.RIGHT, true)
	s_bp.structure.flush()
	var bp_hit: Dictionary = s_bp.armor_hit(Vector3(-8.89, -4.0, 14.0), Vector3(0.0, -4.0, 14.0))
	_check(not bp_hit.is_empty() and not bool(bp_hit.get("open_breach", false)) and (bp_hit.point as Vector3).x < -4.5,
		"Unrelated chunk breach bypassed intact opposite-flank armor")
	# 4c. Detached macro fragment preserves missing plating hole in collision mesh.
	var bp_fr_before: int = battle.effects.fragments.size()
	var bp_j0 = s_bp.structure.joints[0]
	s_bp.structure.damage(bp_j0, bp_j0.hp, [])
	s_bp.structure.flush()
	if battle.effects.fragments.size() > bp_fr_before:
		var bow_f = battle.effects.fragments[bp_fr_before]
		var ch0_c: Vector3 = s_bp.structure.layout.chunks[0].center
		var hole_hit: Dictionary = bow_f.hit_test(s_bp.global_transform * (ch0_c + Vector3(8.0, 0, 0)),
			s_bp.global_transform * (ch0_c - Vector3(1.5, 0, 0)))
		_check(hole_hit.is_empty(), "Detached bow fragment retained invisible plating collision across missing chunk hole")
	# 5. Live ship standalone chunk detachment, joint weakening, normal advance() venting, open-breach ballistics.
	var s = _fresh_ship(battle, "corvette")
	var orig_mod_count: int = s.modules.size()
	var chunks: Array = s.structure.layout.chunks
	var target_ci := -1
	for ci in chunks.size():
		var ch: Dictionary = chunks[ci]
		if int(ch.kind) == builder.CHUNK_PLATING and bool(ch.hab) and not (ch.joint_weights as Dictionary).is_empty():
			target_ci = ci
			break
	_check(target_ci >= 0, "Expected habitable joint-bordering plating chunk on corvette")
	if target_ci < 0:
		return false
	var ch: Dictionary = chunks[target_ci]
	var si: int = ch.section
	var linked_ji: int = (ch.joint_weights as Dictionary).keys()[0]
	var linked_j = null
	for j in s.structure.joints:
		if j.index == linked_ji:
			linked_j = j
			break
	s.structure.damage_chunk(target_ci, s.structure.chunk_bond_max[target_ci] * 2.0, [], ch.normal, true)
	s.structure.flush()
	_check(not s.structure.has_chunk(target_ci), "Damaged chunk failed to detach")
	_check((s.structure.chunk_mask[target_ci >> 3] & (1 << (target_ci & 7))) == 0, "chunk_mask bit stayed set")
	_check(s.modules.size() == orig_mod_count, "ship.modules changed length on chunk loss")
	_check(s.crew_sys.section_open_area[si] > 0.0, "Habitable plating loss did not open unpatchable vacuum aperture")
	if linked_j != null:
		_check(linked_j.structural_cap_frac < 1.0, "Chunk loss did not reduce adjacent joint structural capacity")
	# Normal crew_sys.advance() ticks must vent a standalone open-chunk compartment all the way to 0.0!
	s.crew_sys.section_breaches[si] = 0
	s.crew_sys.section_pressure[si] = 0.55
	for _t in 180:
		s.crew_sys.advance(0.1, 0.0, true)
	_check(s.crew_sys.section_pressure[si] <= 0.001, "Open-chunk compartment failed to vent to 0.0 under normal advance() (p=%.3f)" % s.crew_sys.section_pressure[si])
	# Short-segment open-breach armor_hit() must NEVER return impacts past lb!
	var n_out: Vector3 = ch.normal
	var seg_a: Vector3 = (ch.center as Vector3) + n_out * 3.0
	var seg_b: Vector3 = (ch.center as Vector3) - n_out * 0.25
	var short_hit: Dictionary = s.armor_hit(seg_a, seg_b)
	if not short_hit.is_empty():
		var along := (short_hit.point as Vector3 - seg_a).dot((seg_b - seg_a).normalized())
		_check(along <= seg_a.distance_to(seg_b) + 0.05, "Short-segment open-breach armor_hit returned impact beyond lb (%.2f > %.2f)" % [along, seg_a.distance_to(seg_b)])
	# Laconian self-healing must never regrow detached chunks.
	s.hull_regen = 2.0
	s._update_repairs(5.0)
	_check(not s.structure.has_chunk(target_ci), "hull_regen regrew a detached chunk")
	# 6. Rider-bearing chunk detachment creates a hittable ShipFragment even on headless!
	var s2 = _fresh_ship(battle, "corvette")
	var pdc_ci := -1
	for ci in s2._pdc_chunk:
		if ci >= 0:
			pdc_ci = ci
			break
	if pdc_ci >= 0:
		var fr_before: int = battle.effects.fragments.size()
		s2.structure.damage_chunk(pdc_ci, s2.structure.chunk_bond_max[pdc_ci] * 2.0, [], Vector3.RIGHT, true)
		s2.structure.flush()
		_check(battle.effects.fragments.size() == fr_before + 1, "Rider-bearing chunk did not spawn physical ShipFragment on headless")
		if battle.effects.fragments.size() > fr_before:
			var cfrag = battle.effects.fragments.back()
			var cpos: Vector3 = cfrag.global_position
			var fhit: Dictionary = cfrag.hit_test(cpos + Vector3.RIGHT * 20.0, cpos - Vector3.RIGHT * 20.0)
			_check(not fhit.is_empty(), "Chunk ShipFragment with _armor_mesh == null was unhittable")
	# 7. Simultaneous joint + weakened chunk failure removes PDCs/opens vacuum cleanly.
	var s3 = _fresh_ship(battle, "corvette")
	var j0 = s3.structure.joints[0]
	var jc_entry: Dictionary = s3.structure.layout.joint_chunks[j0.index]
	var keep_side_c := -1
	for ci: int in jc_entry.a:
		if int(s3.structure.layout.chunks[ci].kind) == builder.CHUNK_PLATING and bool(s3.structure.layout.chunks[ci].hab):
			keep_side_c = ci
			break
	if keep_side_c < 0:
		for ci: int in jc_entry.b:
			if int(s3.structure.layout.chunks[ci].kind) == builder.CHUNK_PLATING and bool(s3.structure.layout.chunks[ci].hab):
				keep_side_c = ci
				break
	if keep_side_c >= 0:
		var ksec: int = s3.structure.layout.chunks[keep_side_c].section
		s3.structure.chunk_bond[keep_side_c] = s3.structure.chunk_bond_max[keep_side_c] * 0.2
		s3.structure.damage(j0, j0.hp, [])
		s3.structure.flush()
		if s3.structure.has_section(ksec):
			_check(s3.crew_sys.section_open_area[ksec] > 0.0, "Simultaneous joint + seam chunk detachment skipped open_area consequences")
	# 8. Silent late-join chunk removal must free detached turret riders (no orphan nodes).
	var s4 = _fresh_ship(battle, "corvette")
	var s4_ci := -1
	for ci in s4._pdc_chunk:
		if ci >= 0:
			s4_ci = ci
			break
	if s4_ci >= 0:
		var pdcs_before: int = s4.pdcs.size()
		var mask4: PackedByteArray = s4.structure.chunk_mask.duplicate()
		mask4[s4_ci >> 3] = mask4[s4_ci >> 3] & ~(1 << (s4_ci & 7))
		s4.structure.apply_chunk_mask_silent(mask4)
		_check(s4.pdcs.size() < pdcs_before, "Silent chunk mask did not detach PDC on missing chunk")
	# 9. Multi-tick split-path ray through an open breach still hits internal components (even 1 mm inside).
	var s5 = _fresh_ship(battle, "corvette")
	s5.structure.damage_chunk(0, s5.structure.chunk_bond_max[0] * 2.0, [], Vector3.RIGHT, true)
	s5.structure.flush()
	var h5_cont: Dictionary = s5.armor_hit(Vector3(14.0, -1.8, -17.5), Vector3(-14.0, -1.8, -17.5))
	for split_x: float in [4.5375, 4.7775, 4.7865]:
		var h5_seg2: Dictionary = s5.armor_hit(Vector3(split_x, -1.8, -17.5), Vector3(-14.0, -1.8, -17.5))
		_check(not h5_cont.is_empty() and not h5_seg2.is_empty() and bool(h5_seg2.get("open_breach", false))
			and absf((h5_seg2.point as Vector3).x - (h5_cont.point as Vector3).x) < 0.05,
			"Split-path projectile at x=%.4f crossing an open breach skipped internal component" % split_x)
	# 9b. Starting directly ON an unrelated intact exterior surface (6,0,0) must NEVER bypass armor.
	var h5_surf: Dictionary = s5.armor_hit(Vector3(6.0, 0.0, 0.0), Vector3(-6.0, 0.0, 0.0))
	_check(not h5_surf.is_empty() and not bool(h5_surf.get("open_breach", false))
		and absf((h5_surf.point as Vector3).x - 6.0) < 0.05,
		"Starting directly on intact exterior surface (6,0,0) bypassed armor")
	# 10. Removing Donnager chunk 22 must NOT bypass visibly intact armor outside its wound.
	var s6 = _fresh_ship(battle, "donnager")
	var h6_before: Dictionary = s6.armor_hit(Vector3(475.0, 37.5258, -36.65), Vector3(-475.0, 37.5258, -36.65))
	s6.structure.damage_chunk(22, s6.structure.chunk_bond_max[22] * 2.0, [], Vector3.UP, true)
	s6.structure.flush()
	var h6_after: Dictionary = s6.armor_hit(Vector3(475.0, 37.5258, -36.65), Vector3(-475.0, 37.5258, -36.65))
	var p6_after: float = s6.plate(h6_after.box_i, h6_after.normal, h6_after.point) if not h6_after.is_empty() else 0.0
	_check(not h6_after.is_empty() and p6_after >= 100.0
		and absf((h6_after.point as Vector3).x - (h6_before.point as Vector3).x) < 0.1,
		"Removing Donnager chunk 22 bypassed intact armor outside its cut volume")
	# 11. Corvette appendage chunk 9 extracts its full visible outer face (not a tiny sliver).
	var cor_spec: Dictionary = defs.get_def("corvette")
	var cor_geo: Dictionary = builder.get_geometry(cor_spec)
	var pc9: Dictionary = hf_cls.extract_chunk_piece(cor_spec, cor_geo.sec_surf, cor_geo.struct, cor_geo.struct.chunks[9])
	var ext_area9 := 0.0
	var intr_mat9: Material = builder.material(cor_spec.livery, hf_cls.INTERIOR)
	var m9: ArrayMesh = pc9.mesh
	for si9 in m9.get_surface_count():
		if m9.surface_get_material(si9) == intr_mat9:
			continue
		var vs9: PackedVector3Array = m9.surface_get_arrays(si9)[Mesh.ARRAY_VERTEX]
		for ti9 in range(0, vs9.size(), 3):
			ext_area9 += (vs9[ti9 + 1] - vs9[ti9]).cross(vs9[ti9 + 2] - vs9[ti9]).length() * 0.5
	_check(ext_area9 > 1.5, "Corvette chunk 9 extracted exterior area too small (%.3f m^2)" % ext_area9)
	return not _failed
