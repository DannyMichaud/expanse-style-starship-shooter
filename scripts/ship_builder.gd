class_name ShipBuilder
extends RefCounted
## Procedural mesh generation for ships: lofted hull sections, greebles,
## turrets and shared materials. Geometry is cached per ship class.

static var _geom_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}
static var _panel_tex: ImageTexture
static var _glow_tex: Texture2D
static var _window_tex: ImageTexture
static var _turret_cache: Dictionary = {}
static var _epstein_plume_mat: ShaderMaterial
static var _drive_flare_mat: ShaderMaterial
static var _drive_glow_mat: StandardMaterial3D
static var _plume_meshes_hi: Dictionary = {}
static var _plume_meshes_lo: Dictionary = {}
static var _unit_quad: QuadMesh
static var _frac_jobs: Array = []   # torn hulls being built: [geometry, livery, mask, HullFracture, task or -1, surfaces]

const TEAR_SHADER := preload("res://shaders/torn_metal.gdshader")
## Buckets drawn with vertex colours (each vertex its own colour).
const VC_BUCKETS := ["_hull_panel", "_paint", "_nav_light", "_interior", "_alien"]


## Returns {"mesh": ArrayMesh, "hull_boxes": Array[AABB], "hull_bounds": AABB,
## "radius": float, "struct": structural layout (see _layout)}.
static func get_geometry(def: Dictionary) -> Dictionary:
	if _geom_cache.has(def.id):
		return _geom_cache[def.id]
	var lay := _layout(def)
	var sec_surf: Array = []   # per section: material -> [vertices, normals]
	for i in lay.sections.size():
		sec_surf.append({})
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(def.id)
	for pi in def.parts.size():
		var part: Dictionary = def.parts[pi]
		var sf: Dictionary = sec_surf[lay.part_section[pi]]
		_emit_loft(sf, part)
		if part.greeble > 0:
			_emit_greebles(sf, part, rng, def.length, ShipDefs.LIVERIES[def.livery].greebles)
	for l in def.lights:
		var s: float = l.size
		_emit_box(sec_surf[_item_section(lay, l, "pos")], "light_" + l.kind, Transform3D(Basis.IDENTITY, l.pos), Vector3(s, s, s))
	# Kept per section: once a ship loses sections, what is left and what
	# broke away are drawn from the same arrays (section_mesh).
	var packed: Array = []
	for sf: Dictionary in sec_surf:
		var pk := {}
		for key in sf:
			pk[key] = [PackedVector3Array(sf[key][0]), PackedVector3Array(sf[key][1])]
		packed.append(pk)
	var boxes: Array[AABB] = lay.boxes
	var radius := 0.0
	var bounds := boxes[0]
	for b in boxes:
		bounds = bounds.merge(b)
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	var g := {"hull_boxes": boxes, "hull_bounds": bounds, "radius": radius, "struct": lay,
		"sec_surf": packed, "masks": {}, "tris": {}, "tears": {}, "frac": {}}
	g["mesh"] = _mask_mesh(g, def.livery, (1 << lay.sections.size()) - 1)
	_geom_cache[def.id] = g
	return g


## Triangle BVH of a class's visual hull (plating, greebles and all), built on
## first use. Used to seat surface decals on what is actually drawn.
static func triangle_mesh(def: Dictionary) -> TriangleMesh:
	var g := get_geometry(def)
	var full: int = (1 << g.struct.sections.size()) - 1
	if not g.tris.has(full):
		g.tris[full] = g.mesh.generate_triangle_mesh()
	return g.tris[full]


## The drawn hull of the sections in bitmask `mask` (cached per mask). Where
## the mask leaves a joint torn, the hull is torn open there (HullFracture):
## that is built in the background, and until it is done the mesh shows the
## plain sections. It is rebuilt in place when it is, so whoever holds the
## mesh needn't ask again.
static func section_mesh(def: Dictionary, mask: int) -> ArrayMesh:
	var g := get_geometry(def)
	_start_fracture(def, g, mask)
	return _mask_mesh(g, def.livery, mask)


## The hot torn edges of section_mesh(def, mask), to draw with tear_material()
## (empty until the torn hull is built, or if nothing in the mask is torn).
static func tear_mesh(def: Dictionary, mask: int) -> ArrayMesh:
	var g := get_geometry(def)
	if not g.tears.has(mask):
		var m := ArrayMesh.new()
		g.tears[mask] = m
		var res: Variant = g.frac.get(mask)
		if res is Dictionary:
			_fill_tear_mesh(m, res)
	return g.tears[mask]


## The torn edges of section_mesh(def, mask) as a node: glowing hot from
## battle time `now` (when it tore), cooling over the next half minute.
static func tear_glow(def: Dictionary, mask: int, now: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = tear_mesh(def, mask)
	var m := ShaderMaterial.new()
	m.shader = TEAR_SHADER
	m.set_shader_parameter(&"break_time", now)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 9000.0
	return mi


## Torn hulls are drawn only where something is drawn at all.
static func fracture_enabled() -> bool:
	return DisplayServer.get_name() != "headless"


## Starts building the torn hulls for the masks a ship may soon break into
## (ShipStructure, as a joint weakens), so they are ready when it does.
static func prefetch_fracture(def: Dictionary, masks: Array) -> void:
	var g := get_geometry(def)
	for m: int in masks:
		_start_fracture(def, g, m)


static func _start_fracture(def: Dictionary, g: Dictionary, mask: int) -> void:
	if g.frac.has(mask) or not fracture_enabled():
		return
	var web := OS.has_feature("web")
	var hf := HullFracture.new(def, g.sec_surf, g.struct, mask, 0.6 if web else 1.0)
	if hf.idle():
		g.frac[mask] = null
		return
	var livery: String = def.livery
	var sec_surf: Array = g.sec_surf
	var job := [g, livery, mask, hf, -1, null]
	g.frac[mask] = true   # (pending; not the job: g -> job -> g would never be freed)
	if not web:
		# Surfaces merged on the worker too: putting them in place is then
		# only the upload.
		job[4] = WorkerThreadPool.add_task(func() -> void:
			hf.run(0)
			job[5] = _merged(sec_surf, livery, mask, hf.result), false, "hull fracture")
	_frac_jobs.append(job)


## Puts the torn hulls that have been built in place; where there are no
## threads, builds them about `budget_usec` per call. Call once per frame.
static func pump_fractures(budget_usec := 3000) -> void:
	var i := 0
	while i < _frac_jobs.size():
		var job: Array = _frac_jobs[i]
		var hf: HullFracture = job[3]
		if job[4] >= 0:
			if not WorkerThreadPool.is_task_completed(job[4]):
				i += 1
				continue
			WorkerThreadPool.wait_for_task_completion(job[4])
		elif not hf.run(budget_usec):
			return
		_frac_jobs.remove_at(i)
		var g: Dictionary = job[0]
		var mask: int = job[2]
		g.frac[mask] = hf.result
		if g.masks.has(mask):
			var merged: Dictionary = job[5] if job[5] != null else _merged(g.sec_surf, job[1], mask, hf.result)
			_set_surfaces(g.masks[mask], job[1], merged)
		if g.tears.has(mask):
			_fill_tear_mesh(g.tears[mask], hf.result)
		return   # one upload per frame


## Triangle BVH of section_mesh(def, mask). The first call starts building it
## on a worker thread; until a call with `wait` (which blocks until it is
## done) collects it, calls return null. Never "whenever the thread happens
## to finish": that would make battles play out differently run to run.
static func section_tri(def: Dictionary, mask: int, wait := false) -> TriangleMesh:
	var g := get_geometry(def)
	var t: Variant = g.tris.get(mask)
	if t is TriangleMesh:
		return t
	if OS.has_feature("web"):
		var faces := PackedVector3Array()
		var sec_surf: Array = g.sec_surf
		for si in sec_surf.size():
			if mask & (1 << si) != 0:
				for key in sec_surf[si]:
					faces.append_array(sec_surf[si][key][0])
		var tm := TriangleMesh.new()
		tm.create_from_faces(faces)
		g.tris[mask] = tm
		return tm
	if t == null:
		var job := {"tri": null}
		var sec_surf: Array = g.sec_surf
		job["task"] = WorkerThreadPool.add_task(func() -> void:
			var faces := PackedVector3Array()
			for si in sec_surf.size():
				if mask & (1 << si) != 0:
					for key in sec_surf[si]:
						faces.append_array(sec_surf[si][key][0])
			var tm := TriangleMesh.new()
			tm.create_from_faces(faces)
			job.tri = tm, true, "section bvh")   # high priority: never queued behind torn hulls (low priority)
		g.tris[mask] = job
		t = job
	if wait:
		WorkerThreadPool.wait_for_task_completion(t.task)
		g.tris[mask] = t.tri
		return t.tri
	return null


## Releases dynamic render-cache resources and drains any pending WorkerThreadPool
## section_tri jobs before engine shutdown so static refs never outlive
## RenderingServer or WorkerThreadPool.
static func clear_render_cache() -> void:
	for job: Array in _frac_jobs:
		if job[4] >= 0:
			WorkerThreadPool.wait_for_task_completion(job[4])
	_frac_jobs.clear()
	for g_v in _geom_cache.values():
		var g: Dictionary = g_v
		var tris: Dictionary = g.tris
		for mask_v in tris.keys():
			var t: Variant = tris[mask_v]
			if t is Dictionary and t.has("task"):
				WorkerThreadPool.wait_for_task_completion(int(t.task))
				tris[mask_v] = t.tri
	_epstein_plume_mat = null
	_drive_flare_mat = null
	_drive_glow_mat = null
	_plume_meshes_hi.clear()
	_plume_meshes_lo.clear()
	_unit_quad = null


## Maps color-only material keys onto a single merged vertex-colored bucket so
## each ship hull uses ~6 surfaces instead of ~12 (exact same PBR shading, ~2x fewer
## hull draw calls & render objects across 100 ships).
static func _merge_bucket(livery: String, key: String) -> Array:
	var info: Dictionary = ShipDefs.LIVERIES[livery]
	match key:
		"hull":
			return ["_hull_panel", info.hull]
		"hull2":
			return ["_hull_panel", info.hull2]
		"hull3":
			return ["_hull_panel", info.hull.lightened(info.trim)]
		"accent":
			return ["_hull_panel", info.accent]
		"text":
			return ["_paint", info.text]
		"stripe":
			return ["_paint", info.stripe]
		"light_red":
			return ["_nav_light", Color(1.0, 0.1, 0.05)]
		"light_green":
			return ["_nav_light", Color(0.1, 1.0, 0.2)]
		"light_white":
			return ["_nav_light", Color(1.0, 1.0, 1.0)]
		"glow":
			# Lit seams and veins in the livery's own glow colour.
			return ["_nav_light", info.get("glow", Color(0.3, 0.6, 1.0))]
		"alien":
			return ["_alien", info.get("alien", info.hull2)]
		"alien2":
			return ["_alien", (info.get("alien", info.hull2) as Color).lightened(0.06)]
		_:
			return [key, Color.WHITE]


static func _mask_mesh(g: Dictionary, livery: String, mask: int) -> ArrayMesh:
	if g.masks.has(mask):
		return g.masks[mask]
	var mesh := ArrayMesh.new()
	_fill_mask_mesh(mesh, g, livery, mask)
	g.masks[mask] = mesh
	return mesh


## (Re)builds `mesh` as the sections in `mask`, torn open where the mask
## tears them if that has been built.
static func _fill_mask_mesh(mesh: ArrayMesh, g: Dictionary, livery: String, mask: int) -> void:
	var frac: Variant = g.frac.get(mask)
	_set_surfaces(mesh, livery, _merged(g.sec_surf, livery, mask, frac if frac is Dictionary else {}))


## The surfaces of the sections in `mask` (per section `sec_surf`), torn
## open as HullFracture result `frac` has them if given: bucket key ->
## [verts, normals, colours or null]. Plain arrays only (runs on workers).
static func _merged(sec_surf: Array, livery: String, mask: int, frac: Dictionary) -> Dictionary:
	var skin: Dictionary = frac.get("skin", {})
	var merged := {}
	for si in sec_surf.size():
		if mask & (1 << si) == 0:
			continue
		var pk: Dictionary = skin.get(si, sec_surf[si])
		for key: String in pk:
			_merge_chunk(merged, livery, key, pk[key])
	var extra: Dictionary = frac.get("extra", {})
	for key: String in extra:
		_merge_chunk(merged, livery, key, extra[key])
	return merged


static func _set_surfaces(mesh: ArrayMesh, livery: String, merged: Dictionary) -> void:
	mesh.clear_surfaces()
	for bkey_v in merged:
		var bkey: String = bkey_v
		var dst: Array = merged[bkey]
		if (dst[0] as PackedVector3Array).is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = dst[0]
		arrays[Mesh.ARRAY_NORMAL] = dst[1]
		if dst[2] != null:
			arrays[Mesh.ARRAY_COLOR] = dst[2]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(livery, bkey))


## Adds surface arrays `src` ([verts, normals] or [verts, normals, colours])
## of material `key` to its bucket in `merged`; vertex-coloured buckets take
## the colours given, else the bucket's own.
static func _merge_chunk(merged: Dictionary, livery: String, key: String, src: Array) -> void:
	var mb: Array = _merge_bucket(livery, key)
	var bkey: String = mb[0]
	var use_vc: bool = bkey in VC_BUCKETS
	var verts: PackedVector3Array = src[0]
	var norms: PackedVector3Array = src[1]
	if not merged.has(bkey):
		merged[bkey] = [PackedVector3Array(), PackedVector3Array(), PackedColorArray() if use_vc else null]
	var dst: Array = merged[bkey]
	var dv: PackedVector3Array = dst[0]   # (typed locals share the array; `as` would copy it)
	var dn: PackedVector3Array = dst[1]
	dv.append_array(verts)
	dn.append_array(norms)
	if not use_vc:
		return
	var vc: PackedColorArray = dst[2]
	if src.size() > 2 and (src[2] as PackedColorArray).size() == verts.size():
		vc.append_array(src[2])
	else:
		var add := PackedColorArray()
		add.resize(verts.size())
		add.fill(mb[1])
		vc.append_array(add)


static func _fill_tear_mesh(mesh: ArrayMesh, res: Dictionary) -> void:
	mesh.clear_surfaces()
	var t: Array = res.tear
	if (t[0] as PackedVector3Array).is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = t[0]
	arrays[Mesh.ARRAY_NORMAL] = t[1]
	arrays[Mesh.ARRAY_COLOR] = t[2]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


# --- Structure ----------------------------------------------------------------

## A class's structural layout: its sections (ShipDefs._section; one "Hull"
## if it declares none), the hull boxes and the section of each, the section
## of every part and component, the joints between sections and the section
## holding the reactor ("core": what stays the ship when it breaks up).
## Untagged parts and components go to the section of the nearest tagged hull.
static func _layout(def: Dictionary) -> Dictionary:
	var sections: Array = []
	var ids := {}
	for sd in def.sections:
		ids[sd.id] = sections.size()
		sections.append({"id": sd.id, "name": sd.name, "parent": -1, "strength": sd.strength})
	if sections.is_empty():
		sections.append({"id": "", "name": "Hull", "parent": -1, "strength": 1.0})
	for i in def.sections.size():
		var par: String = def.sections[i].parent
		if par != "":
			sections[i].parent = ids[par]
	var lay := {"sections": sections, "tagged": [], "boxes": [] as Array[AABB],
		"box_section": PackedInt32Array(), "part_section": PackedInt32Array()}
	for part in def.parts:
		if part.collide and part.section != "":
			if not ids.has(part.section):
				push_error("%s: unknown section '%s'" % [def.id, part.section])
				continue
			for b in _loft_boxes(part):
				lay.tagged.append([b, ids[part.section]])
	lay["ids"] = ids
	for part in def.parts:
		var si := 0
		if ids.has(part.section):
			si = ids[part.section]
		else:
			var bb := AABB()
			var first := true
			for b in _loft_boxes(part):
				bb = b if first else bb.merge(b)
				first = false
			si = nearest_section(lay, bb.get_center())
		lay.part_section.append(si)
		if part.collide:
			for b in _loft_boxes(part):
				lay.boxes.append(b)
				lay.box_section.append(si)
	var at := func(items: Array, key: String) -> PackedInt32Array:
		var out := PackedInt32Array()
		for it in items:
			out.append(_item_section(lay, it, key))
		return out
	var mod_sec := {}
	for md in def.modules:
		mod_sec[md.id] = _item_section(lay, md, "center")
	lay["module_section"] = mod_sec
	lay["pdc_section"] = at.call(def.pdcs, "pos")
	lay["rail_section"] = at.call(def.railguns, "pos")
	lay["tube_section"] = at.call(def.tubes, "pos")
	lay["crew_section"] = at.call(def.crew, "pos")
	lay["drive_section"] = at.call(def.drives, "pos")
	lay["core"] = mod_sec.get("reactor", 0)
	var vol := PackedFloat32Array()
	vol.resize(sections.size())
	var sec_boxes: Array[AABB] = []
	var sec_has := PackedByteArray()
	sec_boxes.resize(sections.size())
	sec_has.resize(sections.size())
	for i in lay.boxes.size():
		var si: int = lay.box_section[i]
		var b: AABB = lay.boxes[i]
		vol[si] += b.get_volume()
		if sec_has[si] == 0:
			sec_boxes[si] = b
			sec_has[si] = 1
		else:
			sec_boxes[si] = sec_boxes[si].merge(b)
	lay["volume"] = vol
	lay["sec_boxes"] = sec_boxes
	lay["sec_has"] = sec_has
	lay["joints"] = []
	for i in sections.size():
		if sections[i].parent >= 0:
			lay.joints.append(_joint(lay, i, sections[i].parent, clampf(def.length * 0.012, 1.0, 4.0)))
	return lay


## Where sections `a` and `b` meet: the overlap of their hull boxes, each
## grown by `margin` (hull parts that merely touch, or nearly). Its contact
## area (the two largest extents of each overlap, summed) sets how strong the
## joint is. Sections that don't come that close are joined at the gap
## between their nearest boxes, by a token area.
static func _joint(lay: Dictionary, a: int, b: int, margin: float) -> Dictionary:
	var area := 0.0
	var cen := Vector3.ZERO
	var region := AABB()
	var near_d := INF
	var near_p := Vector3.ZERO
	for i in lay.boxes.size():
		if lay.box_section[i] != a:
			continue
		var ba: AABB = lay.boxes[i]
		for k in lay.boxes.size():
			if lay.box_section[k] != b:
				continue
			var bb: AABB = lay.boxes[k]
			var x := ba.grow(margin).intersection(bb.grow(margin))
			if x.has_volume():
				var s := x.size
				var ar := s.x * s.y * s.z / maxf(minf(s.x, minf(s.y, s.z)), 1e-3)   # two largest extents
				region = x if area == 0.0 else region.merge(x)
				area += ar
				cen += x.get_center() * ar
			else:
				var pa := bb.get_center().clamp(ba.position, ba.end)
				var pb := pa.clamp(bb.position, bb.end)
				if pa.distance_to(pb) < near_d:
					near_d = pa.distance_to(pb)
					near_p = (pa + pb) * 0.5
	if area <= 0.0:
		area = margin * margin * 4.0
		region = AABB(near_p, Vector3.ZERO).grow(margin)
		cen = near_p * area
	return {"a": a, "b": b, "area": area, "center": cen / area, "region": region}


## Section of a part or component `it` placed at it[key]: the one it was
## added in, else the nearest.
static func _item_section(lay: Dictionary, it: Dictionary, key: String) -> int:
	return lay.ids.get(it.get("section", ""), nearest_section(lay, it[key]))


## Section of the tagged hull nearest local point `p` (inside several: the one
## whose box centre is nearest).
static func nearest_section(lay: Dictionary, p: Vector3) -> int:
	var best := INF
	var best_c := INF
	var si := 0
	for t in lay.tagged:
		var b: AABB = t[0]
		var d := Ship.aabb_distance(b, p)
		var c := b.get_center().distance_squared_to(p)
		if d < best - 1e-4 or (d < best + 1e-4 and c < best_c):
			best = d
			best_c = c
			si = t[1]
	return si


## Per-segment bounding boxes of a loft (ship space).
static func _loft_boxes(part: Dictionary) -> Array[AABB]:
	var secs: Array = part.sections
	var xf: Transform3D = part.xf
	var out: Array[AABB] = []
	var prev := PackedVector2Array()
	for i in secs.size():
		var ring := _section_pts(secs[i], part.chamfer, part.round)
		if i > 0:
			var bb := AABB(xf * Vector3(ring[0].x, ring[0].y, secs[i][0]), Vector3.ZERO)
			for p in prev:
				bb = bb.expand(xf * Vector3(p.x, p.y, secs[i - 1][0]))
			for p in ring:
				bb = bb.expand(xf * Vector3(p.x, p.y, secs[i][0]))
			out.append(bb)
		prev = ring
	return out


# --- Loft emission ----------------------------------------------------------

static func _section_pts(s: Array, chamfer: float, round_sides: int) -> PackedVector2Array:
	var w: float = maxf(s[1], 0.02) * 0.5
	var h: float = maxf(s[2], 0.02) * 0.5
	var cy: float = s[3]
	var cx: float = s[4]
	var pts := PackedVector2Array()
	if round_sides > 0:
		for i in round_sides:
			var a := TAU * float(i) / float(round_sides)
			pts.append(Vector2(cx + cos(a) * w, cy + sin(a) * h))
	elif chamfer <= 0.0:
		pts.append_array([Vector2(cx - w, cy + h), Vector2(cx + w, cy + h), Vector2(cx + w, cy - h), Vector2(cx - w, cy - h)])
	else:
		var c := chamfer * minf(w, h)
		pts.append_array([
			Vector2(cx - w + c, cy + h), Vector2(cx + w - c, cy + h), Vector2(cx + w, cy + h - c), Vector2(cx + w, cy - h + c),
			Vector2(cx + w - c, cy - h), Vector2(cx - w + c, cy - h), Vector2(cx - w, cy - h + c), Vector2(cx - w, cy + h - c),
		])
	return pts


static func _surf(surfaces: Dictionary, key: String) -> Array:
	if not surfaces.has(key):
		surfaces[key] = [[], []]
	return surfaces[key]


## Emits one triangle with Godot's clockwise front-face winding, facing `out`.
static func _tri(sf: Array, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, out: Vector3,
		na := Vector3.ZERO, nb := Vector3.ZERO, nc := Vector3.ZERO) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	if n.dot(out) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
		n = -n
	var fn := -n.normalized()
	var verts: Array = sf[0]
	var norms: Array = sf[1]
	verts.append(xf * a)
	verts.append(xf * b)
	verts.append(xf * c)
	if na != Vector3.ZERO:
		norms.append((xf.basis * na).normalized())
		norms.append((xf.basis * nb).normalized())
		norms.append((xf.basis * nc).normalized())
	else:
		var wn := (xf.basis * fn).normalized()
		norms.append(wn)
		norms.append(wn)
		norms.append(wn)


static func _emit_loft(surfaces: Dictionary, part: Dictionary) -> void:
	var secs: Array = part.sections
	var xf: Transform3D = part.xf
	var sf := _surf(surfaces, part.mat)
	var rings: Array = []
	for s in secs:
		rings.append(_section_pts(s, part.chamfer, part.round))
	var n: int = rings[0].size()
	var smooth: bool = part.round > 0
	var hollow: bool = part.get("hollow", false)   # open exit, interior walls visible
	for i in range(secs.size() - 1):
		var z0: float = secs[i][0]
		var z1: float = secs[i + 1][0]
		var r0: PackedVector2Array = rings[i]
		var r1: PackedVector2Array = rings[i + 1]
		var axis := Vector3((secs[i][4] + secs[i + 1][4]) * 0.5, (secs[i][3] + secs[i + 1][3]) * 0.5, (z0 + z1) * 0.5)
		for k in n:
			var k2 := (k + 1) % n
			var a := Vector3(r0[k].x, r0[k].y, z0)
			var b := Vector3(r0[k2].x, r0[k2].y, z0)
			var c := Vector3(r1[k2].x, r1[k2].y, z1)
			var d := Vector3(r1[k].x, r1[k].y, z1)
			var out := (a + b + c + d) * 0.25 - axis
			if smooth:
				var c0 := Vector3(secs[i][4], secs[i][3], 0)
				var c1 := Vector3(secs[i + 1][4], secs[i + 1][3], 0)
				var na := Vector3(a.x - c0.x, a.y - c0.y, 0).normalized()
				var nb := Vector3(b.x - c0.x, b.y - c0.y, 0).normalized()
				var nc := Vector3(c.x - c1.x, c.y - c1.y, 0).normalized()
				var nd := Vector3(d.x - c1.x, d.y - c1.y, 0).normalized()
				_tri(sf, xf, a, b, c, out, na, nb, nc)
				_tri(sf, xf, a, c, d, out, na, nc, nd)
				if hollow:
					_tri(sf, xf, a, b, c, -out, -na, -nb, -nc)
					_tri(sf, xf, a, c, d, -out, -na, -nc, -nd)
			else:
				_tri(sf, xf, a, b, c, out)
				_tri(sf, xf, a, c, d, out)
	# Caps (none for open rings)
	var caps: Array = [] if part.get("open", false) else ([0] if hollow else [0, secs.size() - 1])
	for end in caps:
		var s: Array = secs[end]
		var ring: PackedVector2Array = rings[end]
		var zc: float = s[0]
		var ctr := Vector3(s[4], s[3], zc)
		var out := Vector3(0, 0, -1) if end == 0 else Vector3(0, 0, 1)
		if hollow:
			out = Vector3(0, 0, 1)   # throat plate seen from inside the nozzle
		for k in n:
			var k2 := (k + 1) % n
			_tri(sf, xf, ctr, Vector3(ring[k].x, ring[k].y, zc), Vector3(ring[k2].x, ring[k2].y, zc), out)


static func _emit_box(surfaces: Dictionary, key: String, xf: Transform3D, size: Vector3) -> void:
	var part := {
		"sections": [[-size.z * 0.5, size.x, size.y, 0.0, 0.0], [size.z * 0.5, size.x, size.y, 0.0, 0.0]],
		"xf": xf, "mat": key, "chamfer": 0.0, "round": 0, "collide": false,
	}
	_emit_loft(surfaces, part)


## `mats`: greeble materials for 55% / 20% / 25% of the boxes.
static func _emit_greebles(surfaces: Dictionary, part: Dictionary, rng: RandomNumberGenerator, length: float, mats: Array) -> void:
	var secs: Array = part.sections
	var z0: float = secs[0][0]
	var z1: float = secs[secs.size() - 1][0]
	var span := z1 - z0
	var xf: Transform3D = part.xf
	for i in part.greeble:
		var z := z0 + span * rng.randf_range(0.12, 0.92)
		var e := ShipDefs.hull_extent(secs, z)
		var w: float = e[0] * 0.5
		var h: float = e[1] * 0.5
		var cy: float = e[2]
		var cx: float = e[3]
		var inset: float = 1.0 - part.chamfer
		var sz := length * rng.randf_range(0.006, 0.022)
		var box_size := Vector3(sz * rng.randf_range(0.6, 2.0), sz * rng.randf_range(0.25, 0.6), sz * rng.randf_range(0.8, 3.0))
		var p: Vector3
		var face := rng.randi() % 4
		match face:
			0:
				p = Vector3(cx + rng.randf_range(-w, w) * inset * 0.8, cy + h + box_size.y * 0.4, z)
			1:
				p = Vector3(cx + rng.randf_range(-w, w) * inset * 0.8, cy - h - box_size.y * 0.4, z)
			2:
				box_size = Vector3(box_size.y, box_size.x, box_size.z)
				p = Vector3(cx - w - box_size.x * 0.4, cy + rng.randf_range(-h, h) * inset * 0.8, z)
			_:
				box_size = Vector3(box_size.y, box_size.x, box_size.z)
				p = Vector3(cx + w + box_size.x * 0.4, cy + rng.randf_range(-h, h) * inset * 0.8, z)
		var roll := rng.randf()
		var key: String = mats[0] if roll < 0.55 else (mats[1] if roll < 0.75 else mats[2])
		_emit_box(surfaces, key, xf * Transform3D(Basis.IDENTITY, p), box_size)


# --- Materials -------------------------------------------------------------

static func panel_texture() -> ImageTexture:
	if _panel_tex:
		return _panel_tex
	var size := 512
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	img.fill(Color(0.45, 0.45, 0.45))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var stack: Array = [[Rect2i(0, 0, size, size), 0]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var r: Rect2i = item[0]
		var depth: int = item[1]
		if depth >= 6 or (depth >= 3 and rng.randf() < 0.3) or r.size.x < 24 or r.size.y < 24:
			var v := rng.randf_range(0.74, 0.92)
			img.fill_rect(Rect2i(r.position + Vector2i(2, 2), r.size - Vector2i(3, 3)), Color(v, v, v))
			if rng.randf() < 0.12:
				var inner := Rect2i(r.position + r.size / 4, r.size / 2)
				var v2 := v - 0.06
				img.fill_rect(inner, Color(v2, v2, v2))
			continue
		if r.size.x >= r.size.y:
			var cut := int(r.size.x * rng.randf_range(0.3, 0.7))
			stack.append([Rect2i(r.position, Vector2i(cut, r.size.y)), depth + 1])
			stack.append([Rect2i(r.position + Vector2i(cut, 0), Vector2i(r.size.x - cut, r.size.y)), depth + 1])
		else:
			var cut := int(r.size.y * rng.randf_range(0.3, 0.7))
			stack.append([Rect2i(r.position, Vector2i(r.size.x, cut)), depth + 1])
			stack.append([Rect2i(r.position + Vector2i(0, cut), Vector2i(r.size.x, r.size.y - cut)), depth + 1])
	img.generate_mipmaps()
	_panel_tex = ImageTexture.create_from_image(img)
	return _panel_tex


## 1-D pane pattern for window strips: lit panes separated by dark mullions.
static func window_texture() -> ImageTexture:
	if _window_tex:
		return _window_tex
	var img := Image.create(32, 4, false, Image.FORMAT_RGB8)
	for x in 32:
		var lit := x >= 8 and x < 20
		for y in 4:
			img.set_pixel(x, y, Color.WHITE if lit else Color(0.02, 0.02, 0.02))
	img.generate_mipmaps()
	_window_tex = ImageTexture.create_from_image(img)
	return _window_tex


static func glow_texture() -> Texture2D:
	if _glow_tex:
		return _glow_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.25, Color(1, 1, 1, 0.55))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 128
	t.height = 128
	_glow_tex = t
	return t


static func material(livery: String, key: String) -> Material:
	# Livery-independent materials are shared across all factions to maximize
	# GPU batching and minimize material state switches.
	var ck := (":" + key) if key in ["_paint", "_nav_light", "_interior", "_alien", "metal", "engine", "dark", "window", "windows", "light_red", "light_green", "light_white"] else (livery + ":" + key)
	if _mat_cache.has(ck):
		return _mat_cache[ck]
	var info: Dictionary = ShipDefs.LIVERIES[livery]
	var m := StandardMaterial3D.new()
	match key:
		"_hull_panel":
			m.albedo_color = Color.WHITE
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			_hull_finish(m, info)
		"_paint":
			m.albedo_color = Color.WHITE
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.metallic = 0.1
			m.roughness = 0.6
		"_alien":
			# Protomolecule-grown carbon-silicate: seamless, glossy, faintly
			# iridescent at grazing angles (colour per vertex).
			m.albedo_color = Color.WHITE
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.metallic = 0.4
			m.roughness = 0.38
			m.clearcoat_enabled = true
			m.clearcoat = 0.35
			m.clearcoat_roughness = 0.2
			m.rim_enabled = true
			m.rim = 0.35
			m.rim_tint = 0.8
		"_interior":
			# Inside a torn hull: decks, bulkheads, machinery (colour per vertex).
			m.albedo_color = Color.WHITE
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.metallic = 0.35
			m.roughness = 0.8
			m.albedo_texture = panel_texture()
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE / 6.0
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		"_nav_light":
			m.albedo_color = Color(11.0, 11.0, 11.0).linear_to_srgb()
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"hull", "hull2", "hull3", "accent":
			m.albedo_color = info.hull.lightened(info.trim) if key == "hull3" else info[key]
			_hull_finish(m, info)
		"text", "stripe":
			# Painted livery: lettering and hazard/trim banding.
			m.albedo_color = info[key]
			m.metallic = 0.1
			m.roughness = 0.6
		"metal":
			m.albedo_color = Color(0.36, 0.36, 0.38)
			m.metallic = 0.6
			m.roughness = 0.42
		"engine":
			m.albedo_color = Color(0.1, 0.1, 0.11)
			m.metallic = 0.9
			m.roughness = 0.45
		"dark":
			m.albedo_color = Color(0.035, 0.035, 0.04)
			m.metallic = 0.2
			m.roughness = 0.85
		"window":
			m.albedo_color = Color(1.0, 0.85, 0.55)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.8, 0.5)
			m.emission_energy_multiplier = 4.0
		"windows":
			# Dashed strip: the texture varies along the hull (triplanar u = z on
			# the flanks), so any strip reads as a row of separate panes.
			m.albedo_color = Color(0.9, 0.8, 0.6)
			m.albedo_texture = window_texture()
			m.emission_enabled = true
			m.emission = Color(1.0, 0.78, 0.48)
			m.emission_texture = window_texture()
			m.emission_energy_multiplier = 1.5
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE / 1.8
			m.roughness = 0.3
		"light_red", "light_green", "light_white":
			var c := Color(1, 0.1, 0.05)
			if key == "light_green":
				c = Color(0.1, 1, 0.2)
			elif key == "light_white":
				c = Color(1, 1, 1)
			m.albedo_color = c
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 10.0
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_:
			m.albedo_color = Color(1, 0, 1)
	_mat_cache[ck] = m
	return m


## Panelled hull plating in livery `info`'s finish ("metallic", "roughness").
static func _hull_finish(m: StandardMaterial3D, info: Dictionary) -> void:
	m.metallic = info.get("metallic", 0.3)
	m.roughness = info.roughness
	m.albedo_texture = panel_texture()
	m.roughness_texture = panel_texture()
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / 22.0
	# Keep tile seams off the hull's symmetry planes.
	m.uv1_offset = Vector3(0.37, 0.61, 0.23)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


## MultiMesh pool of `count` instances (3D transforms, optional custom data)
## drawn through `visible_instance_count`, with every slot zeroed up front.
## Godot leaves never-written slots as uninitialized memory yet still folds all
## `instance_count` slots into the MultiMesh AABB; garbage there makes the
## AABB inf/NaN, which breaks the renderer's transparent depth sort ("bad
## comparison function"). Zeroed slots are harmless points at the origin.
static func pooled_multimesh(mesh: Mesh, count: int, custom_data := false) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom_data
	mm.mesh = mesh
	mm.instance_count = count
	var buf := PackedFloat32Array()
	buf.resize(count * (16 if custom_data else 12))
	buf.fill(0.0)
	mm.buffer = buf
	mm.reset_instances_physics_interpolation()
	mm.visible_instance_count = 0
	return mm


static func additive_material(color: Color, energy := 1.0, fixed_size := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.no_depth_test = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(color.r * energy, color.g * energy, color.b * energy, color.a)
	m.disable_receive_shadows = true
	m.fixed_size = fixed_size
	return m


static func glow_sprite_material(color: Color, energy := 1.0, fixed_size := false) -> StandardMaterial3D:
	var m := additive_material(color, energy, fixed_size)
	m.albedo_texture = glow_texture()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return m


## Shared unit QuadMesh for billboards, flares and GPU pools.
static func unit_quad() -> QuadMesh:
	if _unit_quad == null:
		_unit_quad = QuadMesh.new()
		_unit_quad.size = Vector2.ONE
	return _unit_quad


## Shared hardware-instanced Epstein drive plume shader material (uses per-instance
## `params` uniform so all ships' plumes batch into shared draw calls).
static func epstein_plume_material() -> ShaderMaterial:
	if _epstein_plume_mat == null:
		_epstein_plume_mat = ShaderMaterial.new()
		_epstein_plume_mat.shader = preload("res://shaders/epstein_plume.gdshader")
	return _epstein_plume_mat


## Shared hardware-instanced anamorphic flare / glow quad shader material (uses
## per-instance `tint` uniform so all burning drives batch into 1 draw call).
static func drive_flare_material() -> ShaderMaterial:
	if _drive_flare_mat == null:
		_drive_flare_mat = ShaderMaterial.new()
		_drive_flare_mat.shader = preload("res://shaders/drive_flare.gdshader")
		_drive_flare_mat.set_shader_parameter(&"glow", glow_texture())
	return _drive_flare_mat


## Shared nozzle glow material (immutable across ships).
static func drive_glow_material() -> StandardMaterial3D:
	if _drive_glow_mat == null:
		_drive_glow_mat = glow_sprite_material(Color(0.82, 0.92, 1.0), 2.2)
	return _drive_glow_mat


## Cached CylinderMesh for a drive nozzle of `radius` (shared across ships of
## matching nozzle size; `low_detail` uses 8x3 segments for distant LOD > 4.5 km).
static func plume_mesh(radius: float, low_detail := false) -> CylinderMesh:
	var key := int(roundf(radius * 10.0))
	var cache := _plume_meshes_lo if low_detail else _plume_meshes_hi
	if cache.has(key):
		return cache[key]
	var r := float(key) * 0.1
	var cm := CylinderMesh.new()
	cm.top_radius = r * 0.52
	cm.bottom_radius = r * 1.65
	cm.height = 1.0
	cm.radial_segments = 8 if low_detail else 16
	cm.rings = 3 if low_detail else 8
	cm.cap_top = false
	cm.cap_bottom = false
	cache[key] = cm
	return cm


# --- Turrets ----------------------------------------------------------------

## Mount basis whose +Y is `normal` and whose rest barrel (-Z) points toward the bow.
static func mount_basis(normal: Vector3) -> Basis:
	var y := normal.normalized()
	var fwd := Vector3.FORWARD
	var f := fwd - y * fwd.dot(y)
	if f.length_squared() < 1e-4:
		f = Vector3.UP - y * Vector3.UP.dot(y)
	f = f.normalized()
	var z := -f
	var x := y.cross(z)
	return Basis(x, y, z)


## [carriage mesh, barrel mesh] for a TurretRig, shared by every gun of a kind and livery.
static func turret_meshes(kind: String, livery: String) -> Array:
	var ck := kind + ":" + livery
	if _turret_cache.has(ck):
		return _turret_cache[ck]
	var base_s: Dictionary = {}
	var barrel_s: Dictionary = {}
	if kind == "pdc":
		_emit_loft(base_s, {"sections": [[0.0, 1.0, 1.0, 0.0, 0.0], [0.35, 0.9, 0.9, 0.0, 0.0]], "xf": Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO),
			"mat": "hull2", "chamfer": 0.0, "round": 10, "collide": false})
		_emit_loft(barrel_s, {"sections": [[-0.4, 0.5, 0.5, 0.0, 0.0], [-0.1, 0.8, 0.8, 0.0, 0.0], [0.25, 0.7, 0.7, 0.0, 0.0]],
			"xf": Transform3D.IDENTITY, "mat": "metal", "chamfer": 0.3, "round": 0, "collide": false})
		_emit_box(barrel_s, "metal", Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.9)), Vector3(0.18, 0.18, 1.2))
	else:
		_emit_loft(base_s, {"sections": [[-0.7, 1.0, 0.5, 0.25, 0.0], [0.7, 1.1, 0.55, 0.27, 0.0]], "xf": Transform3D.IDENTITY,
			"mat": "hull2", "chamfer": 0.3, "round": 0, "collide": false})
		_emit_loft(barrel_s, {"sections": [[-0.3, 0.7, 0.45, 0.0, 0.0], [0.5, 0.8, 0.5, 0.0, 0.0]], "xf": Transform3D.IDENTITY,
			"mat": "hull", "chamfer": 0.25, "round": 0, "collide": false})
		for sx in [-0.14, 0.14]:
			_emit_box(barrel_s, "metal", Transform3D(Basis.IDENTITY, Vector3(sx, 0, -1.9)), Vector3(0.1, 0.22, 3.4))
		for bz in [-1.4, -2.5]:
			_emit_box(barrel_s, "hull2", Transform3D(Basis.IDENTITY, Vector3(0, 0, bz)), Vector3(0.42, 0.34, 0.16))
		_emit_box(barrel_s, "hull2", Transform3D(Basis.IDENTITY, Vector3(0, 0, -3.5)), Vector3(0.45, 0.3, 0.2))
	var out := []
	for s in [base_s, barrel_s]:
		var mesh := ArrayMesh.new()
		for key in s.keys():
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(s[key][0])
			arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(s[key][1])
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(mesh.get_surface_count() - 1, material(livery, key))
		out.append(mesh)
	_turret_cache[ck] = out
	return out
