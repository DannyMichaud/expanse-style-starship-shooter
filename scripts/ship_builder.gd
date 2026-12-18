class_name ShipBuilder
extends RefCounted
## Procedural mesh generation for ships: lofted hull sections, greebles,
## turrets and shared materials. Geometry is cached per ship class.

static var _geom_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}
static var _finish := preload("res://scripts/hull_finish.gd").new()
static var _glow_tex: Texture2D
static var _turret_cache: Dictionary = {}
static var _epstein_plume_mat: ShaderMaterial
static var _drive_flare_mat: ShaderMaterial
static var compatibility_effects := RenderingServer.get_current_rendering_method() == "gl_compatibility"
static var _drive_glow_mat: StandardMaterial3D
static var _plume_meshes_hi: Dictionary = {}
static var _plume_meshes_lo: Dictionary = {}
static var _unit_quad: QuadMesh
static var _frac_jobs: Array = []   # [geometry, livery, mask, web builder, task or -1, finished data]
static var _inst_frac_jobs: Array = []  # per-ship local-chunk fracture builds
static var _cache_mutex := Mutex.new()  # protects lazy per-section TriangleMesh & packed surface caches

const CHUNK_APPENDAGE := 0
const CHUNK_APPLIQUE := 1
const CHUNK_PLATING := 2
const CHUNK_STRUCTURE := 3

const TEAR_SHADER := preload("res://shaders/torn_metal.gdshader")
## Buckets drawn with vertex colours (each vertex its own colour).
const VC_BUCKETS := ["engine", "_hull_panel", "_paint", "_nav_light", "_interior", "_alien"]


## Returns {"mesh": ArrayMesh, "hull_boxes": Array[AABB], "hull_bounds": AABB,
## "radius": float, "struct": structural layout (see _layout)}.
static func get_geometry(def: Dictionary) -> Dictionary:
	if _geom_cache.has(def.id):
		return _geom_cache[def.id]
	var lay := _layout(def)
	var raw := _read_web_hull(def.id) if OS.has_feature("web") else {}
	if raw.is_empty():
		raw = _build_sections(def, lay)
	var g := _assemble(def, lay, raw)
	_geom_cache[def.id] = g
	return g


## The Web exporter caches the same section arrays used for impacts and
## tears. Keep the joint graph, damage state and renderer resources live.
static func _read_web_hull(id: String) -> Dictionary:
	var file := FileAccess.open("res://web_cache/%s.hull" % id, FileAccess.READ)
	if file == null or file.get_length() <= 4:
		return {}
	var length := file.get_32()
	if length == 0 or length > 64 * 1024 * 1024:
		return {}
	var payload := file.get_buffer(file.get_length() - 4)
	var raw := payload.decompress(length, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != length:
		return {}
	var hull: Variant = bytes_to_var(raw)
	return hull if hull is Dictionary and hull.get("id") == id else {}


static func _assemble(def: Dictionary, lay: Dictionary, raw: Dictionary) -> Dictionary:
	if not lay.has("chunks"):
		_build_chunks(def, lay, raw.armor_faces)
	var boxes: Array[AABB] = lay.boxes
	var radius := 0.0
	var bounds := boxes[0]
	for b in boxes:
		bounds = bounds.merge(b)
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	var g := {"hull_boxes": boxes, "hull_bounds": bounds, "radius": radius, "struct": lay,
		"drive_cores": raw.drive_cores, "armor_faces": raw.armor_faces, "armor_meshes": {},
		"rcs_ports": raw.rcs_ports, "sec_surf": raw.sec_surf, "masks": {}, "tris": {}, "tears": {}, "frac": {},
		"unpowered": {}, "chunk_pieces": {}, "seam_pieces": {}, "solids": [],
		"sec_tris": [], "sec_tri_boxes": [], "sec_packed": [], "vis_mats": {}, "livery": def.livery}
	var full: int = (1 << lay.sections.size()) - 1
	var mesh := ArrayMesh.new()
	var merged := _merged(raw.sec_surf, def.livery, full, {})
	_set_surfaces(mesh, def.livery, merged, _fleet_indices(raw.details, merged), def.length / 72.0)
	g.masks[full] = mesh
	g["mesh"] = mesh
	_apply_visibility(g.mesh, def.id, g.vis_mats)
	return g


static func _build_sections(def: Dictionary, lay: Dictionary) -> Dictionary:
	var drive_cores: Dictionary[Vector3, Vector3] = {}
	var armor_faces: Array[PackedVector3Array] = []
	var sec_surf: Array = []   # material -> [vertices, normals, optional distant omissions]
	var footprint: float = def.length / 72.0
	for i in lay.sections.size():
		sec_surf.append({})
		armor_faces.append(PackedVector3Array())
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(def.id)
	var reserved := _fixture_clearance(def)
	var fabricated: bool = not ShipDefs.LIVERIES[def.livery].has("alien")
	var end_clearance := reserved.duplicate()
	end_clearance.append_array(lay.boxes)
	if fabricated:
		for fitting: Dictionary in def.parts:
			if fitting.round > 0:
				end_clearance.append_array(_loft_boxes(fitting))
	var strokes := []
	var glazing: Array[int] = []
	var fittings := []
	var keep_detail := {}
	for si in sec_surf.size():
		fittings.append({})
	for pi in def.parts.size():
		var part: Dictionary = def.parts[pi]
		if part.has("stencil"):
			strokes.append(part)
			continue
		# The long straight galleries below share a single pressure wall.
		# Keep the authored strips for fixture clearance and the tapered bow.
		if part.mat == "windows" and not part.collide:
			if def.id == "pulsar" and part.xf.basis.z.is_equal_approx(Vector3.BACK):
				continue
			if def.id == "donnager" and lay.part_section[pi] == lay.ids.spine:
				continue
			if fabricated and absf(part.xf.basis.x.x) > 0.92:
				glazing.append(pi)
				continue
		var sf: Dictionary = sec_surf[lay.part_section[pi]]
		var hardware: Dictionary = fittings[lay.part_section[pi]]
		# Major fittings get first pick of each facet. Smaller covers must
		# not occupy a tray or overlap each other on this loft.
		var cells := reserved.duplicate() if fabricated and part.greeble > 0 else reserved
		if part.has("skins"):
			for skin: Dictionary in part.skins:
				_emit_loft(sf, skin, true)
		if part.has("port"):
			_emit_port(hardware, Transform3D(part.xf.basis, part.port))
		if part.has("coupling"):
			_emit_coupling(hardware, part.coupling)
		if part.has("tether"):
			_emit_tether(hardware, part.tether, lay.part_section[pi] == lay.ids.waist)
		if part.has("escape_hatch"):
			_emit_escape_hatch(hardware, part.escape_hatch)
		if part.has("raceways"):
			for run: Dictionary in part.raceways:
				_emit_raceway(hardware, run)
		if part.has("shutter_frame"):
			_emit_shutters(hardware, part.shutter_frame)
		if part.has("service_deck"):
			_emit_service_deck(hardware, part.service_deck)
		if part.has("pod_deck"):
			_emit_pod_deck(hardware, part.pod_deck)
		if part.has("inspection_walks"):
			for walk: Dictionary in part.inspection_walks:
				_emit_inspection_walk(hardware, walk.xf, walk.span, walk.glazed)
		if part.has("expansion_joint"):
			_emit_expansion_joint(hardware, part.expansion_joint)
		if part.has("fleet_mark"):
			_cover_mark(hardware, part.fleet_mark, part.xf.basis.y, "UNN", 4.85)
		if part.has("saddle"):
			keep_detail[lay.part_section[pi]] = true
			_emit_saddles(hardware, part)
			# This is a rolled jacket. Keep the armor grid and hatch
			# stencils on the plate below it, clear of both end caps.
			_emit_loft(hardware, part, true)
			continue
		if part.has("fin_pitch"):
			keep_detail[lay.part_section[pi]] = true
			_emit_fin(hardware, part, fabricated)
			continue
		if part.has("radiator"):
			_emit_headers(hardware, part)
		var verts: Array = _surf(sf, part.mat)[0]
		var first := verts.size()
		_emit_loft(sf, part, fabricated and not part.collide)
		if part.collide:
			armor_faces[lay.part_section[pi]].append_array(PackedVector3Array(verts.slice(first)))
		elif part.mat in ["alien", "alien2", "cover_alien", "cover_alien2"] and not part.hollow:
			# Fine swept veins follow the larger uninterrupted shell. Only
			# drop one if every cross section is narrower than one pixel.
			var width := 0.0
			for ring: Array in part.sections:
				width = maxf(width, maxf(ring[1], ring[2]))
			if width < footprint:
				_mark_detail(sf[part.mat], first, verts.size())
		if part.mat == "windows":
			_emit_sills(sf, part)
		if part.mat == "engine" and part.hollow and part.round > 0:
			_emit_liner(sf, part)
			# Drive positions are the exit rims. The light and column
			# begin at the first ring, deep inside the actual liner.
			var rim: Vector3 = part.xf * (Vector3.BACK * part.sections[-1][0])
			drive_cores[rim] = part.xf * (Vector3.BACK * part.sections[0][0])
		elif part.chamfer > 0 and ((part.collide and part.mat in ["hull", "hull2", "hull3"]) or part.mat == "accent"):
			_emit_fittings(hardware, part, def.length, cells, fabricated)
			if fabricated and part.collide and part.round == 0:
				_emit_headframes(hardware, part, end_clearance)
		elif fabricated and part.round == 0 and part.chamfer > 0.0 and part.mat in ["hull", "hull2", "hull3"]:
			_emit_splines(hardware, part, reserved)
		if part.greeble > 0:
			_emit_greebles(hardware, part, rng, def.length, ShipDefs.LIVERIES[def.livery].greebles, cells, fabricated)
	_paint_letters(sec_surf, strokes, def.length)
	if def.id == "donnager":
		_emit_spine_decks(fittings[lay.ids.spine], fittings[lay.ids.hub])
	elif def.id == "pulsar":
		_emit_prow_decks(fittings[lay.ids.prow])
	for l: Dictionary in def.lights:
		_emit_beacon(sec_surf[_item_section(lay, l, "pos")], l)
	var exterior := _port_clearance(sec_surf, fittings)
	# Keep the skin, lights, engine rims, radiator fins and rolled jackets
	# at every distance. Only omit the surface fittings, as whole assemblies.
	# Jets and glazing are added after these ranges and stay on the ship.
	for si in fittings.size():
		if keep_detail.has(si):
			continue
		for key: String in fittings[si]:
			var src: Array = fittings[si][key]
			src.append(src[0].size())
	var ports := _emit_ports(def, lay, fittings, exterior)
	if not glazing.is_empty():
		_fit_windows(def, lay, glazing, fittings, exterior, ports)
	# Keep the finish flag with the section through fracturing. Final
	# batching folds the covers back into the same coloured hull surface.
	for si in fittings.size():
		for key: String in fittings[si]:
			var src: Array = fittings[si][key]
			var dst := _surf(sec_surf[si], "cover_" + key if key in ["hull","hull2","hull3","accent"] else key)
			if src.size() > 2:
				var start: int = dst[0].size()
				_mark_detail(dst, start, start + int(src[2]))
			dst[0].append_array(src[0])
			dst[1].append_array(src[1])
	# Kept per section: once a ship loses sections, what is left and what
	# broke away are drawn from the same arrays (section_mesh).
	var packed: Array = []
	for sf: Dictionary in sec_surf:
		var pk := {}
		for key in sf:
			pk[key] = [PackedVector3Array(sf[key][0]), PackedVector3Array(sf[key][1])]
			# Compute once per class. Reusing a section in a new mask must
			# never run edge matching on the frame that a joint gives way.
			if _merge_bucket(def.livery, key)[0] in ["_hull_panel", "metal"]:
				pk[key].append(_edge_profile(pk[key][0], pk[key][1], key == "metal", key == "hull2"))
		packed.append(pk)
	return {"id": def.id, "drive_cores": drive_cores, "armor_faces": armor_faces, "rcs_ports": ports,
		"sec_surf": packed, "details": _fleet_spans(sec_surf, def.livery)}


## A single map is shared by every intact ship of this class. Section
## meshes keep the standard materials so departed parts leave no shadow.
static func _apply_visibility(mesh: ArrayMesh, id: String, vis_mats: Dictionary = {}) -> void:
	var path := "res://assets/visibility/" + id + ".res"
	if not ResourceLoader.exists(path):
		return
	var texture := load(path) as Texture2D
	var bounds := mesh.get_aabb()
	var count := 0
	for i in mesh.get_surface_count():
		count += mesh.surface_get_array_len(i) / 3
	if texture == null or texture.get_meta(&"triangles") != count or not bounds.is_equal_approx(texture.get_meta(&"box")):
		return
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as ShaderMaterial
		if mat == null or mat.shader not in [_finish.SHADER, preload("res://shaders/grown_shell.gdshader")]:
			continue
		var fitted := mat.duplicate() as ShaderMaterial
		fitted.set_shader_parameter(&"hull_visibility", texture)
		fitted.set_shader_parameter(&"hull_min", bounds.position)
		fitted.set_shader_parameter(&"hull_span_inv", Vector3.ONE / bounds.size)
		mesh.surface_set_material(i, fitted)
		vis_mats[mat] = fitted


## Exact load-bearing plating for contact tests. Keep antennae, lettering,
## cable trays and lighting out of damage resolution. One BVH per section mask.
static func armor_mesh(def: Dictionary, mask: int) -> TriangleMesh:
	var g := get_geometry(def)
	if not g.armor_meshes.has(mask):
		var faces := PackedVector3Array()
		for i in g.armor_faces.size():
			if mask & (1 << i):
				faces.append_array(g.armor_faces[i])
		var mesh := TriangleMesh.new()
		mesh.create_from_faces(faces)
		g.armor_meshes[mask] = mesh
	return g.armor_meshes[mask]


## Analytic point-in-hull check against attached collidable lofts (matches
## HullFracture._inside). Independent of TriangleMesh normal orientation so
## multi-tick projectiles crossing an open breach never skip internal modules.
static func point_inside_hull(def: Dictionary, attached_mask: int, p: Vector3, inset := 0.0) -> bool:
	var g := get_geometry(def)
	var lay: Dictionary = g.struct
	var solids_arr: Array = g.solids
	if solids_arr.is_empty():
		var nsec: int = lay.sections.size()
		for _si in nsec:
			solids_arr.append([])
		for pi in def.parts.size():
			var part: Dictionary = def.parts[pi]
			if not part.collide or part.get("hollow", false) or part.get("open", false):
				continue
			var si: int = lay.part_section[pi]
			var secs: Array = part.sections
			var inv: Transform3D = (part.xf as Transform3D).affine_inverse()
			var boxes := _loft_boxes(part)
			var dst: Array = solids_arr[si]
			for k in boxes.size():
				dst.append([boxes[k], inv, secs[k], secs[k + 1], part.round, part.chamfer])
	for si in solids_arr.size():
		if (attached_mask & (1 << si)) == 0 or not lay.sec_has[si]:
			continue
		if not (lay.sec_boxes[si] as AABB).grow(0.002).has_point(p):
			continue
		for e: Array in solids_arr[si]:
			if not (e[0] as AABB).grow(0.002).has_point(p):
				continue
			var lp: Vector3 = (e[1] as Transform3D) * p
			var s0: Array = e[2]
			var s1: Array = e[3]
			var z0: float = s0[0]
			var z1: float = s1[0]
			if lp.z < minf(z0, z1) + inset or lp.z > maxf(z0, z1) - inset:
				continue
			var f := 0.0 if absf(z1 - z0) < 1e-5 else (lp.z - z0) / (z1 - z0)
			var w := lerpf(maxf(s0[1], 0.02), maxf(s1[1], 0.02), f) * 0.5 - inset
			var h := lerpf(maxf(s0[2], 0.02), maxf(s1[2], 0.02), f) * 0.5 - inset
			if w <= 0.0 or h <= 0.0:
				continue
			var dx := absf(lp.x - lerpf(s0[4], s1[4], f))
			var dy := absf(lp.y - lerpf(s0[3], s1[3], f))
			if int(e[4]) > 0:
				if (dx * dx) / (w * w) + (dy * dy) / (h * h) <= 1.0:
					return true
			elif dx <= w and dy <= h and (float(e[5]) <= 0.0 or dx + dy <= w + h - float(e[5]) * minf(w, h)):
				return true
	return false


## Rebuilds the lightweight collidable plating BVH omitting detached appendage
## boxes (~0.08 ms), and optionally clipping out missing plating chunk wounds
## for detached ShipFragment wrecks so shots fly cleanly through visible holes.
static func armor_mesh_filtered(def: Dictionary, mask: int, excluded_boxes: Array[AABB],
		lost_chunks: PackedInt32Array = PackedInt32Array()) -> TriangleMesh:
	if excluded_boxes.is_empty() and lost_chunks.is_empty():
		return armor_mesh(def, mask)
	var g := get_geometry(def)
	return _armor_mesh_filtered_geom(def, g.armor_faces, g.struct, mask, excluded_boxes, lost_chunks)


## Thread-safe worker helper that builds a filtered armor TriangleMesh from
## pre-captured geometry arrays without touching static `_geom_cache`.
static func _armor_mesh_filtered_geom(def: Dictionary, armor_faces: Array, layout: Dictionary,
		mask: int, excluded_boxes: Array[AABB],
		lost_chunks: PackedInt32Array = PackedInt32Array()) -> TriangleMesh:
	var cuts_by_sec := {}
	if not lost_chunks.is_empty():
		var chunks: Array = layout.get("chunks", [])
		for ci in lost_chunks:
			if ci < 0 or ci >= chunks.size():
				continue
			var ch: Dictionary = chunks[ci]
			var csi: int = ch.section
			if mask & (1 << csi) == 0:
				continue
			if not cuts_by_sec.has(csi):
				cuts_by_sec[csi] = []
			cuts_by_sec[csi].append(HullFracture.chunk_cut(def, layout, ch, 1.0))
	var faces := PackedVector3Array()
	for i in armor_faces.size():
		if mask & (1 << i) == 0:
			continue
		var src: PackedVector3Array = armor_faces[i]
		var scuts: Array = cuts_by_sec.get(i, [])
		var nsc := scuts.size()
		var cx0 := PackedFloat32Array(); cx0.resize(nsc)
		var cx1 := PackedFloat32Array(); cx1.resize(nsc)
		var cy0 := PackedFloat32Array(); cy0.resize(nsc)
		var cy1 := PackedFloat32Array(); cy1.resize(nsc)
		var cz0 := PackedFloat32Array(); cz0.resize(nsc)
		var cz1 := PackedFloat32Array(); cz1.resize(nsc)
		var ux0 := INF; var uy0 := INF; var uz0 := INF
		var ux1 := -INF; var uy1 := -INF; var uz1 := -INF
		for ci in nsc:
			var cb: AABB = scuts[ci].box
			cx0[ci] = cb.position.x; cx1[ci] = cb.end.x
			cy0[ci] = cb.position.y; cy1[ci] = cb.end.y
			cz0[ci] = cb.position.z; cz1[ci] = cb.end.z
			ux0 = minf(ux0, cb.position.x); ux1 = maxf(ux1, cb.end.x)
			uy0 = minf(uy0, cb.position.y); uy1 = maxf(uy1, cb.end.y)
			uz0 = minf(uz0, cb.position.z); uz1 = maxf(uz1, cb.end.z)
		var active_cuts: Array = []
		var stack: Array = []
		for t in range(0, src.size(), 3):
			var a := src[t]
			var b := src[t + 1]
			var c := src[t + 2]
			if not excluded_boxes.is_empty():
				var mid := (a + b + c) * (1.0 / 3.0)
				var drop := false
				for eb in excluded_boxes:
					if eb.grow(0.08).has_point(mid):
						drop = true
						break
				if drop:
					continue
			if nsc == 0:
				faces.append(a); faces.append(b); faces.append(c)
				continue
			var tx0 := minf(a.x, minf(b.x, c.x))
			var tx1 := maxf(a.x, maxf(b.x, c.x))
			var ty0 := minf(a.y, minf(b.y, c.y))
			var ty1 := maxf(a.y, maxf(b.y, c.y))
			var tz0 := minf(a.z, minf(b.z, c.z))
			var tz1 := maxf(a.z, maxf(b.z, c.z))
			if tx1 < ux0 or tx0 > ux1 or ty1 < uy0 or ty0 > uy1 or tz1 < uz0 or tz0 > uz1:
				faces.append(a); faces.append(b); faces.append(c)
				continue
			active_cuts.clear()
			var tri_drop := false
			var tbb_made := false
			var tbb := AABB()
			for ci in nsc:
				if tx1 < cx0[ci] or tx0 > cx1[ci] or ty1 < cy0[ci] or ty0 > cy1[ci] or tz1 < cz0[ci] or tz0 > cz1[ci]:
					continue
				if not tbb_made:
					tbb = AABB(Vector3(tx0, ty0, tz0), Vector3(tx1 - tx0, ty1 - ty0, tz1 - tz0))
					tbb_made = true
				var cls := HullFracture._tri_classify_cut(scuts[ci], a, b, c, tbb)
				if cls > 0:
					tri_drop = true
					break
				if cls == 0:
					active_cuts.append(scuts[ci])
			if tri_drop:
				continue
			if active_cuts.is_empty():
				faces.append(a); faces.append(b); faces.append(c)
				continue
			# Exact-resolution per-cut clip against detached chunk wounds:
			# convex separating-axis pruning + cached vertex field values (only
			# 1 midpoint eval per halve instead of 3!).
			var sa0 := HullFracture.FAR; var sb0 := HullFracture.FAR; var sc0 := HullFracture.FAR
			var local_emax := INF
			var local_amp := 0.35
			var min_r := INF
			var min_big := INF
			for cut: Dictionary in active_cuts:
				var cr := minf(float(cut.hu), float(cut.hv))
				local_emax = minf(local_emax, minf(float(cut.cell) * 0.45, cr * 0.40))
				local_amp = maxf(local_amp, float(cut.amp) * 1.15)
				min_r = minf(min_r, cr)
				min_big = minf(min_big, float(cut.big))
				sa0 = maxf(sa0, HullFracture._field_in_box(cut, a))
				sb0 = maxf(sb0, HullFracture._field_in_box(cut, b))
				sc0 = maxf(sc0, HullFracture._field_in_box(cut, c))
			var emax := clampf(local_emax, 0.30, 3.6)
			var emax2 := emax * emax
			var ch_lim2 := (min_r * 0.25) * (min_r * 0.25)
			var big_cut := -min_big * 0.85
			var classify_lim2 := emax2 * 9.0
			stack.clear()
			stack.append([a, b, c, sa0, sb0, sc0])
			var splits := 0
			while not stack.is_empty():
				var tri: Array = stack.pop_back()
				var pa: Vector3 = tri[0]
				var pb: Vector3 = tri[1]
				var pc: Vector3 = tri[2]
				var sa: float = tri[3]
				var sb: float = tri[4]
				var sc: float = tri[5]
				var smax := maxf(sa, maxf(sb, sc))
				var smin := minf(sa, minf(sb, sc))
				if smin > local_amp:
					continue
				var lab := pa.distance_squared_to(pb)
				var lbc := pb.distance_squared_to(pc)
				var lca := pc.distance_squared_to(pa)
				var l2 := maxf(lab, maxf(lbc, lca))
				if l2 > classify_lim2:
					var sub_bb := AABB(pa, Vector3.ZERO).expand(pb).expand(pc)
					var any_zero := false
					var sub_drop := false
					for cut: Dictionary in active_cuts:
						var cls := HullFracture._tri_classify_cut(cut, pa, pb, pc, sub_bb)
						if cls > 0:
							sub_drop = true
							break
						if cls == 0:
							any_zero = true
					if sub_drop:
						continue
					if not any_zero:
						faces.append(pa); faces.append(pb); faces.append(pc)
						continue
				if l2 > emax2 and splits < 8192:
					splits += 1
					if lab >= lbc and lab >= lca:
						var m := (pa + pb) * 0.5
						var sm := HullFracture.FAR
						for cut: Dictionary in active_cuts:
							sm = maxf(sm, HullFracture._field_in_box(cut, m))
						stack.append([pa, m, pc, sa, sm, sc]); stack.append([m, pb, pc, sm, sb, sc])
					elif lbc >= lca:
						var m := (pb + pc) * 0.5
						var sm := HullFracture.FAR
						for cut: Dictionary in active_cuts:
							sm = maxf(sm, HullFracture._field_in_box(cut, m))
						stack.append([pa, pb, m, sa, sb, sm]); stack.append([pa, m, pc, sa, sm, sc])
					else:
						var m := (pc + pa) * 0.5
						var sm := HullFracture.FAR
						for cut: Dictionary in active_cuts:
							sm = maxf(sm, HullFracture._field_in_box(cut, m))
						stack.append([pa, pb, m, sa, sb, sm]); stack.append([m, pb, pc, sm, sb, sc])
					continue
				if smax <= 0.0:
					if l2 > emax2 * 0.12 and splits < 8192:
						var hit_in := false
						for pt: Vector3 in [(pa + pb + pc) * (1.0 / 3.0), (pa + pb) * 0.5, (pb + pc) * 0.5, (pc + pa) * 0.5]:
							for cut: Dictionary in active_cuts:
								if HullFracture._field_in_box(cut, pt) >= 0.0:
									hit_in = true
									break
							if hit_in:
								break
						if hit_in:
							splits += 1
							if lab >= lbc and lab >= lca:
								var m := (pa + pb) * 0.5
								var sm := HullFracture.FAR
								for cut: Dictionary in active_cuts:
									sm = maxf(sm, HullFracture._field_in_box(cut, m))
								stack.append([pa, m, pc, sa, sm, sc]); stack.append([m, pb, pc, sm, sb, sc])
							elif lbc >= lca:
								var m := (pb + pc) * 0.5
								var sm := HullFracture.FAR
								for cut: Dictionary in active_cuts:
									sm = maxf(sm, HullFracture._field_in_box(cut, m))
								stack.append([pa, pb, m, sa, sb, sm]); stack.append([pa, m, pc, sa, sm, sc])
							else:
								var m := (pc + pa) * 0.5
								var sm := HullFracture.FAR
								for cut: Dictionary in active_cuts:
									sm = maxf(sm, HullFracture._field_in_box(cut, m))
								stack.append([pa, pb, m, sa, sb, sm]); stack.append([m, pb, pc, sm, sb, sc])
							continue
					faces.append(pa); faces.append(pb); faces.append(pc)
					continue
				if smin >= 0.0:
					continue
				var pp: Array[Vector3] = []
				var sarr := [sa, sb, sc]
				for k in 3:
					var kn := (k + 1) % 3
					var sk: float = sarr[k]
					var skn: float = sarr[kn]
					var pk: Vector3 = tri[k]
					if sk < 0.0:
						pp.append(pk)
					if (sk < 0.0) != (skn < 0.0):
						pp.append(pk.lerp(tri[kn], HullFracture._cross_t_cuts(active_cuts, pk, tri[kn], sk, skn)))
				for k in range(1, pp.size() - 1):
					faces.append(pp[0]); faces.append(pp[k]); faces.append(pp[k + 1])
	if faces.is_empty():
		return null
	var mesh := TriangleMesh.new()
	mesh.create_from_faces(faces)
	return mesh


static func has_cached_chunk(def: Dictionary, chunk_id: int,
		already_removed: PackedInt32Array = PackedInt32Array()) -> bool:
	if not fracture_enabled():
		return true
	var g := get_geometry(def)
	if not g.chunk_pieces.has(chunk_id):
		return false
	var chunks: Array = g.struct.get("chunks", [])
	if chunk_id < 0 or chunk_id >= chunks.size():
		return true
	if already_removed.is_empty():
		return true
	var ch: Dictionary = chunks[chunk_id]
	var ab: AABB = (ch.aabb as AABB).grow(1.5)
	for rci in already_removed:
		if rci != chunk_id and rci >= 0 and rci < chunks.size() and int(chunks[rci].section) == int(ch.section):
			if ab.intersects(chunks[rci].aabb):
				return false
	return true


const MAX_ACTIVE_EXTRACT_WORKERS := 4
static var _extract_queue: Array[Dictionary] = []
static var _fracture_vm_warmed := false


## Populates Godot 4.7 GDScript OPCODE_OPERATOR inline caches single-threadedly
## once per process before any WorkerThreadPool fracture/extraction task runs,
## avoiding Godot's lock-free reader race on first bytecode operator execution.
static func warm_fracture_vm() -> void:
	if _fracture_vm_warmed or OS.has_feature("web"):
		return
	_fracture_vm_warmed = true
	var def := ShipDefs.get_def("corvette")
	if def.is_empty():
		return
	var g := get_geometry(def)
	var pack := _can_pack(g.mesh)
	var chunks: Array = g.struct.get("chunks", [])
	var c0 := PackedInt32Array([0]) if not chunks.is_empty() else PackedInt32Array()
	var c1 := PackedInt32Array([1]) if chunks.size() > 1 else PackedInt32Array()
	var s2 := _build_cut(def, g.sec_surf, g.struct, 1, pack, c0, true, [], 1.0, false)
	var base_ex: Dictionary = {}
	var base_tr: Variant = []
	if s2.has("cut") and s2.cut is Dictionary:
		base_ex = (s2.cut.extra as Dictionary).duplicate()
		if s2.get("deck") != null:
			base_ex[HullFracture.INTERIOR] = s2.deck
		base_tr = s2.sheet if s2.get("sheet") != null else s2.cut.tear
	var _s1 := _build_cut(def, g.sec_surf, g.struct, 1, pack, c0, false, [], 0.75, true, base_ex, base_tr)
	var _ar := _armor_mesh_filtered_geom(def, g.armor_faces, g.struct, 1, [AABB(Vector3.ZERO, Vector3.ONE)], c0)
	if not chunks.is_empty():
		var _p := HullFracture.extract_chunk_piece(def, g.sec_surf, g.struct, chunks[0], c1, true)
	if not g.struct.joints.is_empty():
		var _sm := HullFracture.extract_seam_chunks(def, g.sec_surf, g.struct, 0, 1, c0, Vector3.ZERO, true)


static func _max_extract_workers() -> int:
	if Game != null and Game.squadrons >= 25:
		return 1
	if Game != null and Game.squadrons >= 15:
		return 2
	return MAX_ACTIVE_EXTRACT_WORKERS


static func _schedule_extract_workers() -> void:
	if OS.has_feature("web") or _extract_queue.is_empty():
		return
	if not _fracture_vm_warmed:
		warm_fracture_vm()
	var active := 0
	var i := 0
	while i < _extract_queue.size():
		var aj: Dictionary = _extract_queue[i]
		var tid: int = int(aj.get("task", -1))
		if tid == -1:
			_extract_queue.remove_at(i)
			continue
		if tid >= 0:
			if WorkerThreadPool.is_task_completed(tid):
				_extract_queue.remove_at(i)
				continue
			active += 1
		i += 1
	var max_ex := _max_extract_workers()
	while active < max_ex:
		var best_aj: Dictionary = {}
		var best_score := INF
		for aj: Dictionary in _extract_queue:
			if int(aj.get("task", -1)) != -2:
				continue
			var sc := _extract_job_priority(aj)
			if sc < best_score:
				best_score = sc
				best_aj = aj
		if best_aj.is_empty():
			break
		var fn: Callable = best_aj.get("fn", Callable())
		if fn.is_valid():
			# Keep async fracture/extract work low-priority so per-tick high-priority
			# ShipAI group tasks never stall behind 30-150ms mesh builds.
			best_aj.task = WorkerThreadPool.add_task(fn, false, str(best_aj.get("label", "chunk extract")))
			best_aj.fn = Callable()
			active += 1
		else:
			best_aj.task = -1


static func _extract_job_priority(aj: Dictionary) -> float:
	var owner_raw: Variant = aj.get("owner")
	if owner_raw == null or not is_instance_valid(owner_raw):
		return 1e14
	var oid: int = owner_raw.get_instance_id()
	if _hero_owner_id != 0:
		if oid == _hero_owner_id:
			return -2e12
		if owner_raw is ShipFragment and (owner_raw as ShipFragment).origin_ship_id == _hero_owner_id:
			return -1.5e12
		if owner_raw is Node and (owner_raw as Node).get_parent() is ShipFragment \
				and ((owner_raw as Node).get_parent() as ShipFragment).origin_ship_id == _hero_owner_id:
			return -1.5e12
	if _has_view and owner_raw is Node3D:
		var op: Vector3 = (owner_raw as Ship).sim_pos if owner_raw is Ship else (owner_raw as Node3D).global_position
		return op.distance_squared_to(_view_pos)
	return 0.0


static func is_async_extract_done(aj: Dictionary) -> bool:
	var tid: int = int(aj.get("task", -1))
	if tid == -2:
		_schedule_extract_workers()
		tid = int(aj.get("task", -1))
		if tid == -2:
			return false
	if tid >= 0:
		if not WorkerThreadPool.is_task_completed(tid):
			return false
		_schedule_extract_workers()
	return true


static func cancel_async_extract(aj: Dictionary) -> int:
	var tid: int = int(aj.get("task", -1))
	aj.fn = Callable()
	if tid == -2:
		aj.task = -1
		_extract_queue.erase(aj)
		return -1
	if tid >= 0:
		aj.task = -1
		_extract_queue.erase(aj)
		return tid
	return -1


static func start_async_chunk_extract(def: Dictionary, chunk_id: int,
		already_removed: PackedInt32Array = PackedInt32Array(), owner_node: Node = null) -> Dictionary:
	var g := get_geometry(def)
	var chunks: Array = g.struct.get("chunks", [])
	if chunk_id < 0 or chunk_id >= chunks.size():
		return {"empty": true, "task": -1, "raw": {"empty": true, "tri_count": 0}}
	var ch: Dictionary = chunks[chunk_id]
	var clean := true
	if not already_removed.is_empty():
		var ab: AABB = (ch.aabb as AABB).grow(1.5)
		for rci in already_removed:
			if rci != chunk_id and rci >= 0 and rci < chunks.size() and int(chunks[rci].section) == int(ch.section):
				if ab.intersects(chunks[rci].aabb):
					clean = false
					break
	var rem_copy := already_removed.duplicate()
	var sec_surf: Array = g.sec_surf
	var layout: Dictionary = g.struct
	var worker_out := {"raw": {"empty": true, "tri_count": 0}}
	var aj := {
		"g": g, "chunk_id": chunk_id, "clean": clean, "livery": def.livery,
		"owner": owner_node, "out": worker_out, "task": -2, "label": "chunk extract",
		"fn": func() -> void:
			worker_out.raw = HullFracture.extract_chunk_piece(def, sec_surf, layout, ch, rem_copy, true),
	}
	_extract_queue.append(aj)
	_schedule_extract_workers()
	return aj


static func finish_async_chunk_extract(aj: Dictionary) -> Dictionary:
	var tid: int = int(aj.get("task", -1))
	if tid == -2:
		var fn: Callable = aj.get("fn", Callable())
		aj.task = -1
		aj.fn = Callable()
		_extract_queue.erase(aj)
		if fn.is_valid():
			fn.call()
	elif tid >= 0:
		WorkerThreadPool.wait_for_task_completion(tid)
		aj.task = -1
		_extract_queue.erase(aj)
	_schedule_extract_workers()
	var raw: Dictionary = aj.out.raw
	if raw.get("empty", true):
		return {"empty": true, "tri_count": 0}
	var fin := HullFracture.finalize_piece(aj.livery, raw)
	if bool(aj.clean) and not fin.get("empty", true):
		aj.g.chunk_pieces[int(aj.chunk_id)] = fin
	return fin


## Builds a solid two-sided 3D chunk piece from `sec_surf`, caching untouched
## class pieces when no earlier chunk wounds overlap it.
static func extract_chunk_piece(def: Dictionary, chunk_id: int,
		already_removed: PackedInt32Array = PackedInt32Array()) -> Dictionary:
	if not fracture_enabled():
		return {"empty": true, "tri_count": 0}
	var g := get_geometry(def)
	var chunks: Array = g.struct.get("chunks", [])
	if chunk_id < 0 or chunk_id >= chunks.size():
		return {"empty": true, "tri_count": 0}
	var ch: Dictionary = chunks[chunk_id]
	var clean := true
	if not already_removed.is_empty():
		var ab: AABB = (ch.aabb as AABB).grow(1.5)
		for rci in already_removed:
			if rci != chunk_id and rci >= 0 and rci < chunks.size() and int(chunks[rci].section) == int(ch.section):
				if ab.intersects(chunks[rci].aabb):
					clean = false
					break
	if clean and g.chunk_pieces.has(chunk_id):
		return g.chunk_pieces[chunk_id]
	var piece := HullFracture.extract_chunk_piece(def, g.sec_surf, g.struct, ch, already_removed)
	if clean:
		g.chunk_pieces[chunk_id] = piece
	return piece


## Returns whether seam extraction for `(ji, side)` can hit the cached geometry
## immediately (zero synchronous extraction cost).
static func has_cached_seam(def: Dictionary, ji: int, side: int,
		already_removed: PackedInt32Array = PackedInt32Array()) -> bool:
	if not fracture_enabled():
		return true
	var g := get_geometry(def)
	var key := (ji << 8) | side
	if not g.seam_pieces.has(key):
		return false
	if already_removed.is_empty():
		return true
	var cut := HullFracture.visual_cut(def, g.struct, g.struct.joints[ji], ji, side, 1.0)
	var chunks: Array = g.struct.get("chunks", [])
	var box: AABB = cut.box
	for rci in already_removed:
		if rci >= 0 and rci < chunks.size() and int(chunks[rci].section) == side:
			if (chunks[rci].aabb as AABB).grow(0.5).intersects(box):
				return false
	return true


## Extracts 4-8 real solid 3D hull chunks directly from the removed seam band
## on `side` of joint `ji` so joint failures physically tear chunks out.
static func extract_seam_chunks(def: Dictionary, ji: int, side: int,
		already_removed: PackedInt32Array = PackedInt32Array(), hit_local := Vector3.ZERO) -> Array[Dictionary]:
	if not fracture_enabled():
		return []
	var g := get_geometry(def)
	var cut := HullFracture.visual_cut(def, g.struct, g.struct.joints[ji], ji, side, 1.0)
	var clean := true
	if not already_removed.is_empty():
		var chunks: Array = g.struct.get("chunks", [])
		var box: AABB = cut.box
		for rci in already_removed:
			if rci >= 0 and rci < chunks.size() and int(chunks[rci].section) == side:
				if (chunks[rci].aabb as AABB).grow(0.5).intersects(box):
					clean = false
					break
	var key := (ji << 8) | side
	if clean and g.seam_pieces.has(key):
		return HullFracture.retarget_seam_modes(g.seam_pieces[key], cut, hit_local)
	var pieces := HullFracture.extract_seam_chunks(def, g.sec_surf, g.struct, ji, side, already_removed, hit_local)
	if clean:
		g.seam_pieces[key] = pieces
	return pieces


## Starts asynchronous WorkerThreadPool extraction for an uncached seam side
## so catastrophic breakups incur ZERO synchronous main-thread seam stall.
static func start_async_seam_extract(def: Dictionary, ji: int, side: int,
		already_removed: PackedInt32Array = PackedInt32Array(), hit_local := Vector3.ZERO,
		owner_node: Node = null) -> Dictionary:
	var g := get_geometry(def)
	var cut := HullFracture.visual_cut(def, g.struct, g.struct.joints[ji], ji, side, 1.0)
	var clean := true
	if not already_removed.is_empty():
		var chunks: Array = g.struct.get("chunks", [])
		var box: AABB = cut.box
		for rci in already_removed:
			if rci >= 0 and rci < chunks.size() and int(chunks[rci].section) == side:
				if (chunks[rci].aabb as AABB).grow(0.5).intersects(box):
					clean = false
					break
	var key := (ji << 8) | side
	var rem_copy := already_removed.duplicate()
	var sec_surf: Array = g.sec_surf
	var layout: Dictionary = g.struct
	var worker_out := {"raw": [] as Array[Dictionary]}
	var aj := {
		"g": g, "key": key, "clean": clean, "livery": def.livery, "owner": owner_node,
		"cut": cut, "hit_local": hit_local, "out": worker_out, "task": -2, "label": "seam extract",
		"fn": func() -> void:
			worker_out.raw = HullFracture.extract_seam_chunks(def, sec_surf, layout, ji, side, rem_copy, hit_local, true),
	}
	_extract_queue.append(aj)
	_schedule_extract_workers()
	return aj


## Finalizes a completed async seam extraction into live ArrayMeshes (~0.5 ms)
## and caches clean class seam pieces for instant future reuse.
static func finish_async_seam_extract(aj: Dictionary) -> Array[Dictionary]:
	var tid: int = int(aj.get("task", -1))
	if tid == -2:
		var fn: Callable = aj.get("fn", Callable())
		aj.task = -1
		aj.fn = Callable()
		_extract_queue.erase(aj)
		if fn.is_valid():
			fn.call()
	elif tid >= 0:
		WorkerThreadPool.wait_for_task_completion(tid)
		aj.task = -1
		_extract_queue.erase(aj)
	_schedule_extract_workers()
	var out: Array[Dictionary] = []
	var livery: String = aj.livery
	for raw_p: Dictionary in aj.out.raw:
		var fin := HullFracture.finalize_piece(livery, raw_p)
		if not fin.get("empty", true):
			out.append(fin)
	if bool(aj.clean) and not out.is_empty():
		aj.g.seam_pieces[int(aj.key)] = out
	return out


static func _merge_extra_into(dst_ex: Dictionary, src_ex: Dictionary) -> void:
	for ek: String in src_ex:
		var src_v: Variant = src_ex[ek]
		var src_a: Array = (src_v as CarriedSurface).unpack() if src_v is CarriedSurface else (src_v as Array if src_v is Array else [])
		if src_a.size() < 3 or (src_a[0] as PackedVector3Array).is_empty():
			continue
		var sv: PackedVector3Array = src_a[0]
		var sn: PackedVector3Array = src_a[1]
		var sc: PackedColorArray = src_a[2]
		if not dst_ex.has(ek):
			dst_ex[ek] = [sv.duplicate(), sn.duplicate(), sc.duplicate()]
		else:
			var da: Array = dst_ex[ek]
			var dv: PackedVector3Array = da[0]
			var dn: PackedVector3Array = da[1]
			var dc: PackedColorArray = da[2]
			dv.append_array(sv)
			dn.append_array(sn)
			dc.append_array(sc)
			da[0] = dv
			da[1] = dn
			da[2] = dc


static func _merge_tear_into(dst_tear: Array, src_tear: Variant) -> void:
	var tear_a: Array = (src_tear as CarriedSurface).unpack() if src_tear is CarriedSurface else (src_tear as Array if src_tear is Array else [])
	if tear_a.size() < 3 or (tear_a[0] as PackedVector3Array).is_empty():
		return
	var tv: PackedVector3Array = dst_tear[0]
	var tn: PackedVector3Array = dst_tear[1]
	var tc: PackedColorArray = dst_tear[2]
	tv.append_array(tear_a[0])
	tn.append_array(tear_a[1])
	tc.append_array(tear_a[2])
	dst_tear[0] = tv
	dst_tear[1] = tn
	dst_tear[2] = tc


## Collects cached per-section Stage-2 interior geometry for surviving sections in `mask`.
static func merge_sec_cache_extra(sec_cache: Dictionary, mask: int) -> Dictionary:
	var out := {}
	for si_v in sec_cache:
		var si: int = int(si_v)
		if (mask & (1 << si)) == 0:
			continue
		var ent: Variant = sec_cache[si_v]
		if ent is Dictionary and (ent as Dictionary).has("extra"):
			_merge_extra_into(out, (ent as Dictionary).extra)
	return out


## Collects cached per-section Stage-2 tear rim geometry for surviving sections in `mask`.
static func merge_sec_cache_tear(sec_cache: Dictionary, mask: int) -> Array:
	var out := [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
	for si_v in sec_cache:
		var si: int = int(si_v)
		if (mask & (1 << si)) == 0:
			continue
		var ent: Variant = sec_cache[si_v]
		if ent is Dictionary and (ent as Dictionary).has("tear"):
			_merge_tear_into(out, (ent as Dictionary).tear)
	return out if not (out[0] as PackedVector3Array).is_empty() else []


## Exact cache key for a single cut section `si` given `(mask, local_chunks, detail, skin_only)`.
static func _sec_cache_key(layout: Dictionary, mask: int, si: int, local_chunks: PackedInt32Array,
		detail: float, skin_only: bool) -> String:
	var torn_bits := 0
	var joints: Array = layout.joints
	for ji in joints.size():
		var jd: Dictionary = joints[ji]
		var ja: int = int(jd.a)
		var jb: int = int(jd.b)
		if ja != si and jb != si:
			continue
		if (mask & (1 << ja) != 0) != (mask & (1 << jb) != 0):
			torn_bits |= (1 << ji)
	var chunks: Array = layout.get("chunks", [])
	var sec_ch: Array[int] = []
	for ci in local_chunks:
		if ci >= 0 and ci < chunks.size() and int(chunks[ci].section) == si:
			sec_ch.append(ci)
	sec_ch.sort()
	var parts := PackedStringArray()
	parts.resize(sec_ch.size())
	for idx in sec_ch.size():
		parts[idx] = str(sec_ch[idx])
	var global_cap_flag := 1 if local_chunks.size() >= 4 else 0
	return "%d|%s|%d|%d|%d" % [torn_bits, ",".join(parts), int(round(detail * 100.0)), 1 if skin_only else 0, global_cap_flag]


## Thread-safe pure-CPU provisional skin cut (can run in WorkerThreadPool group
## tasks across multiple broken sections in parallel on Frame 0).
static func compute_provisional_chunk_cut(def: Dictionary, g: Dictionary, mask: int,
		local_chunks: PackedInt32Array, pack: bool, base_skin: Dictionary = {},
		inc_joints: PackedInt32Array = PackedInt32Array(),
		base_extra: Dictionary = {}, base_tear: Variant = []) -> Dictionary:
	if not _fracture_vm_warmed:
		warm_fracture_vm()
	var hf := HullFracture.new(def, g.sec_surf, g.struct, mask, 0.75, local_chunks, true, base_skin, [], inc_joints)
	hf.run(0)
	if not base_extra.is_empty():
		_merge_extra_into(hf.result.extra, base_extra)
	_merge_tear_into(hf.result.tear, base_tear)
	var merged := _merged(g.sec_surf, def.livery, mask, hf.result)
	var fast := _pack_merged_cached(g.sec_surf, def.livery, mask, hf.result, g.sec_packed) if pack else []
	var pt := {}
	var tear_data: Variant = hf.result.get("tear")
	if pack and tear_data is Array and not tear_data[0].is_empty():
		pt = _pack_surface(tear_data, "")
	return {"merged": merged, "fast": fast, "result": hf.result, "pt": pt, "mask": mask}


## Uploads a precomputed provisional cut onto `hull_mi` and `tear_mi` (~0.3 ms).
static func publish_provisional_chunk_cut(def: Dictionary, pre: Dictionary,
		hull_mi: MeshInstance3D, tear_mi: MeshInstance3D, darken := false) -> void:
	if not is_instance_valid(hull_mi) or pre.is_empty():
		return
	var g := get_geometry(def)
	var full_mask: int = (1 << g.sec_surf.size()) - 1
	var vis_m: Dictionary = g.vis_mats if int(pre.get("mask", 0)) == full_mask else {}
	var mesh := ArrayMesh.new()
	var fast: Array = pre.fast
	if fast.is_empty() or not _publish(mesh, def.livery, fast, vis_m):
		_set_surfaces(mesh, def.livery, pre.merged)
		if not vis_m.is_empty():
			_apply_vis_mats(mesh, vis_m)
	hull_mi.mesh = mesh
	if darken:
		_darken_surfaces(hull_mi, def.livery)
	if is_instance_valid(tear_mi):
		var tear_mesh := ArrayMesh.new()
		var pt: Dictionary = pre.pt
		var published := false
		if not pt.is_empty():
			published = _publish(tear_mesh, def.livery, [pt])
		if not published:
			_fill_tear_mesh(tear_mesh, pre.result)
		tear_mi.mesh = tear_mesh


## Immediately republishes already-cut surviving sections from `saved_skin` for a
## new `mask` (~2-4 ms pure array merge, zero re-cutting) so previously opened
## chunk wounds never momentarily close during a joint break or reactor wave.
static func publish_existing_skin(def: Dictionary, mask: int, saved_skin: Dictionary,
		hull_mi: MeshInstance3D, darken := false, saved_extra: Dictionary = {}) -> bool:
	if saved_skin.is_empty() or not is_instance_valid(hull_mi):
		return false
	var g := get_geometry(def)
	var livery: String = def.livery
	var full_mask: int = (1 << g.sec_surf.size()) - 1
	var vis_m: Dictionary = g.vis_mats if mask == full_mask else {}
	var mesh := ArrayMesh.new()
	var frac_ex := {"skin": saved_skin, "extra": saved_extra}
	var fast := _pack_merged_cached(g.sec_surf, livery, mask, frac_ex, g.sec_packed) if _can_pack(g.mesh) else []
	if fast.is_empty() or not _publish(mesh, livery, fast, vis_m):
		var merged := _merged(g.sec_surf, livery, mask, frac_ex)
		_set_surfaces(mesh, livery, merged)
		if not vis_m.is_empty():
			_apply_vis_mats(mesh, vis_m)
	hull_mi.mesh = mesh
	if darken:
		_darken_surfaces(hull_mi, livery)
	return true


## Immediately hides/clips detached chunk outer faces on Frame 0 so a newly
## detached chunk never renders duplicated on top of an intact parent hull
## while the full interior HullFracture worker finishes asynchronously.
static func apply_provisional_chunk_cut(def: Dictionary, mask: int, local_chunks: PackedInt32Array,
		hull_mi: MeshInstance3D, tear_mi: MeshInstance3D, darken := false,
		pre: Dictionary = {}, base_skin: Dictionary = {},
		inc_joints: PackedInt32Array = PackedInt32Array(),
		base_extra: Dictionary = {}, base_tear: Variant = []) -> Dictionary:
	if not fracture_enabled() or not is_instance_valid(hull_mi) or (local_chunks.is_empty() and base_skin.is_empty()):
		return {}
	if not pre.is_empty():
		publish_provisional_chunk_cut(def, pre, hull_mi, tear_mi, darken)
		return pre.get("result", {}).get("skin", {})
	var g := get_geometry(def)
	var computed := compute_provisional_chunk_cut(def, g, mask, local_chunks, _can_pack(g.mesh), base_skin, inc_joints, base_extra, base_tear)
	publish_provisional_chunk_cut(def, computed, hull_mi, tear_mi, darken)
	return computed.result.skin


const MAX_ACTIVE_INST_WORKERS := 8
const MAX_ACTIVE_STAGE2_WORKERS := 6
const MAX_ACTIVE_CLASS_WORKERS := 4
static var _view_pos := Vector3.ZERO
static var _has_view := false
static var _view_zoom_scale := 1.0
static var _hero_owner_id := 0
static var _hero_def_id := ""


static func _max_inst_workers() -> int:
	if Game != null and Game.squadrons >= 25:
		return 2
	if Game != null and Game.squadrons >= 15:
		return 3
	return clampi(OS.get_processor_count() >> 1, 5, MAX_ACTIVE_INST_WORKERS)


static func _max_stage2_workers() -> int:
	if Game != null and Game.squadrons >= 15:
		return 1
	return clampi((OS.get_processor_count() >> 1) - 1, 3, MAX_ACTIVE_STAGE2_WORKERS)


static func set_view_focus(cam_pos: Vector3, hero: Node = null) -> void:
	_view_pos = cam_pos
	_has_view = true
	_hero_owner_id = hero.get_instance_id() if (hero != null and is_instance_valid(hero)) else 0
	_hero_def_id = str(hero.def.id) if (hero != null and is_instance_valid(hero) and "def" in hero) else ""


static func set_view_zoom(zoom_scale: float) -> void:
	_view_zoom_scale = clampf(zoom_scale, 1.0, 4.0)


## Ultra-fast (~2-4 ms) zero-subdivision centroid hole cut for massive capital
## multi-chunk salvos right in front of the camera so openings appear on Frame 0
## while the full interior HullFracture worker builds asynchronously.
static func apply_fast_chunk_cut(def: Dictionary, mask: int, local_chunks: PackedInt32Array,
		hull_mi: MeshInstance3D, tear_mi: MeshInstance3D, darken := false,
		base_skin: Dictionary = {}) -> Dictionary:
	if not fracture_enabled() or not is_instance_valid(hull_mi) or local_chunks.is_empty():
		return {}
	var g := get_geometry(def)
	var lay: Dictionary = g.struct
	var chunks: Array = lay.get("chunks", [])
	var by_sec := {}
	for ci in local_chunks:
		if ci < 0 or ci >= chunks.size():
			continue
		var ch: Dictionary = chunks[ci]
		var si: int = int(ch.section)
		if mask & (1 << si) == 0:
			continue
		if not by_sec.has(si):
			by_sec[si] = []
		by_sec[si].append(HullFracture.chunk_cut(def, lay, ch, 0.75))
	if by_sec.is_empty():
		return {}
	var skin: Dictionary = base_skin.duplicate() if not base_skin.is_empty() else {}
	var livery: String = def.livery
	var sec_surf: Array = g.sec_surf
	for si: int in by_sec:
		var cuts: Array = by_sec[si]
		var ncuts := cuts.size()
		var c_x0 := PackedFloat32Array(); c_x0.resize(ncuts)
		var c_x1 := PackedFloat32Array(); c_x1.resize(ncuts)
		var c_y0 := PackedFloat32Array(); c_y0.resize(ncuts)
		var c_y1 := PackedFloat32Array(); c_y1.resize(ncuts)
		var c_z0 := PackedFloat32Array(); c_z0.resize(ncuts)
		var c_z1 := PackedFloat32Array(); c_z1.resize(ncuts)
		for ci in ncuts:
			var cb: AABB = cuts[ci].box
			c_x0[ci] = cb.position.x; c_x1[ci] = cb.end.x
			c_y0[ci] = cb.position.y; c_y1[ci] = cb.end.y
			c_z0[ci] = cb.position.z; c_z1[ci] = cb.end.z
		var src_dict: Dictionary = skin[si] if skin.has(si) else sec_surf[si]
		var dst_sec := {}
		for key: String in src_dict:
			var src: Array = src_dict[key]
			var verts: PackedVector3Array = src[0]
			var norms: PackedVector3Array = src[1]
			var has_c: bool = src.size() >= 3 and src[2] is PackedColorArray and (src[2] as PackedColorArray).size() == verts.size()
			var cols: PackedColorArray = src[2] if has_c else PackedColorArray()
			var src_uv := PackedVector2Array()
			if _merge_bucket(livery, key)[0] in ["_hull_panel", "metal"]:
				if src.size() > 2 and src[2] is PackedVector2Array and (src[2] as PackedVector2Array).size() == verts.size():
					src_uv = src[2]
				elif src.size() > 3 and src[3] is PackedVector2Array and (src[3] as PackedVector2Array).size() == verts.size():
					src_uv = src[3]
			var has_uv := not src_uv.is_empty()
			var base: Color = _merge_bucket(livery, key)[1]
			var ov := PackedVector3Array()
			var on := PackedVector3Array()
			var oc := PackedColorArray()
			var ouv := PackedVector2Array()
			var ntri := verts.size() / 3
			var run := -1
			for t in ntri:
				var mid := (verts[t * 3] + verts[t * 3 + 1] + verts[t * 3 + 2]) * (1.0 / 3.0)
				var kill := false
				for ci in ncuts:
					if mid.x >= c_x0[ci] and mid.x <= c_x1[ci] and mid.y >= c_y0[ci] and mid.y <= c_y1[ci] and mid.z >= c_z0[ci] and mid.z <= c_z1[ci]:
						if HullFracture._field(cuts[ci], mid) >= 0.0:
							kill = true
							break
				if kill:
					if run >= 0:
						ov.append_array(verts.slice(run * 3, t * 3))
						on.append_array(norms.slice(run * 3, t * 3))
						if has_c:
							oc.append_array(cols.slice(run * 3, t * 3))
						else:
							var add := PackedColorArray(); add.resize((t - run) * 3); add.fill(base); oc.append_array(add)
						if has_uv:
							ouv.append_array(src_uv.slice(run * 3, t * 3))
						run = -1
				elif run < 0:
					run = t
			if run >= 0:
				ov.append_array(verts.slice(run * 3, ntri * 3))
				on.append_array(norms.slice(run * 3, ntri * 3))
				if has_c:
					oc.append_array(cols.slice(run * 3, ntri * 3))
				else:
					var add := PackedColorArray(); add.resize((ntri - run) * 3); add.fill(base); oc.append_array(add)
				if has_uv:
					ouv.append_array(src_uv.slice(run * 3, ntri * 3))
			dst_sec[key] = [ov, on, oc, ouv] if has_uv else [ov, on, oc]
		skin[si] = dst_sec
	var full_mask: int = (1 << sec_surf.size()) - 1
	var vis_m: Dictionary = g.vis_mats if mask == full_mask else {}
	var mesh := ArrayMesh.new()
	var frac_fast := {"skin": skin, "extra": {}}
	var fast := _pack_merged_cached(sec_surf, livery, mask, frac_fast, g.sec_packed) if _can_pack(g.mesh) else []
	if fast.is_empty() or not _publish(mesh, livery, fast, vis_m):
		var merged := _merged(sec_surf, livery, mask, frac_fast)
		_set_surfaces(mesh, livery, merged)
		if not vis_m.is_empty():
			_apply_vis_mats(mesh, vis_m)
	hull_mi.mesh = mesh
	if darken:
		_darken_surfaces(hull_mi, livery)
	if is_instance_valid(tear_mi) and tear_mi.mesh == null:
		tear_mi.mesh = ArrayMesh.new()
	return skin


static func is_owner_close(owner_node: Node, max_dist := 5500.0) -> bool:
	if owner_node == null or not is_instance_valid(owner_node):
		return false
	if _hero_owner_id != 0:
		var oid := owner_node.get_instance_id()
		if oid == _hero_owner_id:
			return true
		if owner_node is ShipFragment and (owner_node as ShipFragment).origin_ship_id == _hero_owner_id:
			return true
	if not _has_view:
		return true
	if owner_node is Node3D:
		var op: Vector3 = (owner_node as Ship).sim_pos if owner_node is Ship else (owner_node as Node3D).global_position
		return op.distance_squared_to(_view_pos) <= max_dist * max_dist
	return true


static func _inst_job_priority(j: Dictionary) -> float:
	var owner_raw: Variant = j.owner
	if not is_instance_valid(owner_raw):
		return INF
	var is_upgrade := bool(j.get("upgrade", false))
	var oid: int = owner_raw.get_instance_id()
	if _hero_owner_id != 0:
		if oid == _hero_owner_id:
			return -8e11 if is_upgrade else -2e12
		if owner_raw is ShipFragment and (owner_raw as ShipFragment).origin_ship_id == _hero_owner_id:
			return -5e11 if is_upgrade else -1.5e12
	var d2 := ((owner_raw as Ship).sim_pos if owner_raw is Ship else (owner_raw as Node3D).global_position).distance_squared_to(_view_pos) if (_has_view and owner_raw is Node3D) else 0.0
	if is_upgrade:
		var vis_r := 12000.0 * _view_zoom_scale
		return (1e8 + d2) if d2 <= vis_r * vis_r else (1e12 + d2)
	return d2


static func _launch_inst_job(job: Dictionary, _hi_pri := false) -> void:
	if OS.has_feature("web") or int(job.task) >= 0:
		return
	if not _fracture_vm_warmed:
		warm_fracture_vm()
	var def: Dictionary = job.def
	var sec_surf: Array = job.sec_surf
	var layout: Dictionary = job.layout
	var armor_faces: Array = job.armor_faces
	var mask: int = int(job.mask)
	var pack: bool = bool(job.pack)
	var chunks_copy: PackedInt32Array = job.chunks
	var excl_copy: Array[AABB] = job.excl
	var want_tri: bool = bool(job.want_tri)
	var want_armor: bool = bool(job.want_armor)
	var detail: float = float(job.get("detail", 1.0))
	var skin_only: bool = bool(job.get("skin_only", false))
	var base_extra: Dictionary = {}
	var base_tear: Variant = []
	var owner_sec_cache: Dictionary = {}
	if is_instance_valid(job.owner) and job.owner is Ship:
		var so := job.owner as Ship
		if not so._sec_frac_cache.is_empty():
			owner_sec_cache = so._sec_frac_cache.duplicate(false)
		if skin_only:
			if not so._sec_frac_cache.is_empty():
				base_extra = merge_sec_cache_extra(so._sec_frac_cache, mask)
				base_tear = merge_sec_cache_tear(so._sec_frac_cache, mask)
			elif so._uploaded_mask == mask and not so._uploaded_extra.is_empty():
				base_extra = so._uploaded_extra.duplicate(false)
				base_tear = so._uploaded_tear
	if skin_only and base_extra.is_empty():
		var gf: Variant = job.g.frac.get(mask)
		if gf is Dictionary:
			base_extra = ((gf as Dictionary).get("extra", {}) as Dictionary).duplicate()
			base_tear = (gf as Dictionary).get("tear", [])
	var worker_out: Dictionary = job.out
	var cancel: Array = job.cancel
	var g_ref: Dictionary = job.g
	var sec_packed: Array = g_ref.sec_packed
	var sec_tris_c: Array = g_ref.sec_tris
	var sec_boxes_c: Array = g_ref.sec_tri_boxes
	job.task = WorkerThreadPool.add_task(func() -> void:
		worker_out.ready = _build_cut(def, sec_surf, layout, mask, pack, chunks_copy, want_tri, cancel, detail, skin_only, base_extra, base_tear, sec_packed, sec_tris_c, sec_boxes_c, true, owner_sec_cache)
		if want_armor and not bool(cancel[0]):
			worker_out.armor = _armor_mesh_filtered_geom(def, armor_faces, layout, mask, excl_copy, chunks_copy),
		false, "chunk fracture")


static func _schedule_inst_workers() -> void:
	if OS.has_feature("web"):
		return
	var max_w := _max_inst_workers()
	var max_s2 := _max_stage2_workers()
	var active := 0
	var active_s2 := 0
	var busy_owners := {}
	for j: Dictionary in _inst_frac_jobs:
		if int(j.task) >= 0:
			var done_waiting := WorkerThreadPool.is_task_completed(j.task)
			if not done_waiting:
				active += 1
				if bool(j.get("upgrade", false)):
					active_s2 += 1
			if is_instance_valid(j.owner) and not bool(j.cancel[0]):
				busy_owners[j.owner.get_instance_id()] = true
	while active < max_w:
		var best_j: Dictionary = {}
		var best_score := INF
		for j: Dictionary in _inst_frac_jobs:
			if int(j.task) >= 0 or j.web != null:
				continue
			if not is_instance_valid(j.owner) or not is_instance_valid(j.hull_mi):
				continue
			var oid: int = j.owner.get_instance_id()
			if busy_owners.has(oid):
				continue
			var is_hero_j := _hero_owner_id != 0 and (oid == _hero_owner_id or (j.owner is ShipFragment and (j.owner as ShipFragment).origin_ship_id == _hero_owner_id))
			if bool(j.get("upgrade", false)) and active_s2 >= (max_s2 + 1 if is_hero_j else max_s2):
				continue
			var sc := _inst_job_priority(j)
			if sc < best_score:
				best_score = sc
				best_j = j
		if best_j.is_empty():
			return
		var hi_pri := best_score < -1e11
		_launch_inst_job(best_j, hi_pri)
		busy_owners[best_j.owner.get_instance_id()] = true
		active += 1
		if bool(best_j.get("upgrade", false)):
			active_s2 += 1


## Builds an instance-owned damaged hull + tear mesh for a ship (or wreck)
## carrying standalone local chunk wounds on still-attached sections. Never
## pollutes the shared class `g.masks[mask]` cache. Lets same-mask active
## workers finish progressively while coalescing newer wounds into one follow-up
## job; cancels active workers immediately when the section mask changes.
static func request_instance_fracture(def: Dictionary, mask: int, local_chunks: PackedInt32Array,
		hull_mi: MeshInstance3D, tear_mi: MeshInstance3D, owner_node: Node, rev: int,
		darken := false, excl_boxes: Array[AABB] = []) -> void:
	if not fracture_enabled() or not is_instance_valid(hull_mi):
		return
	var k := _inst_frac_jobs.size() - 1
	while k >= 0:
		var prev_j: Dictionary = _inst_frac_jobs[k]
		if prev_j.owner == owner_node:
			if int(prev_j.task) >= 0:
				# Cancel an in-flight worker if the section mask changed OR if it is a
				# Stage-2 background interior upgrade superseded by a brand-new wound.
				# Let active non-upgrade jobs on the same mask finish & upload progressively!
				if int(prev_j.mask) != mask or bool(prev_j.get("upgrade", false)):
					prev_j.cancel[0] = true
			else:
				_inst_frac_jobs.remove_at(k)
		k -= 1
	var g := get_geometry(def)
	var sec_surf: Array = g.sec_surf
	var layout: Dictionary = g.struct
	var armor_faces: Array = g.armor_faces
	var chunks_copy := local_chunks.duplicate()
	var excl_copy: Array[AABB] = excl_boxes.duplicate()
	# Direct Stage-2 async fracture on desktop Ships & Fragments:
	# - With native C++17 cut_skin_stage2 + emit_tris_stage2, full furnished
	#   Stage-2 builds in ~85-150 ms (single/salvo) to ~450 ms (25-chunk blasts)
	#   across 5 workers, eliminating hollow Stage-1 cavities on both close-up
	#   and exploding ships anywhere on the battlefield.
	# - Only fall back to lightweight Stage-1 for distant live ships (> 6.5 km)
	#   when the instance queue is already heavily loaded (>= 8 queued jobs).
	var is_close := is_owner_close(owner_node, 9000.0 * _view_zoom_scale)
	var has_torn := not HullFracture.torn_joints(layout, mask).is_empty()
	var has_cached_joint := g.frac.get(mask) is Dictionary
	var cold_joint := has_torn and (not has_cached_joint)
	var is_distant_mm: bool = owner_node is Ship and (owner_node as Ship)._lod_mm_active and Game != null and Game.squadrons >= 120
	var two_stage := (not OS.has_feature("web")) and (owner_node is Ship or owner_node is ShipFragment) \
		and (not cold_joint) and (is_distant_mm or ((not is_close) and (not darken) and _inst_frac_jobs.size() >= 16))
	var want_tri := (owner_node is Ship) and (not two_stage)
	var want_armor := owner_node is ShipFragment and not chunks_copy.is_empty()
	var worker_out := {"ready": null, "armor": null}
	var cancel := [false]
	var job := {
		"def": def, "g": g, "livery": def.livery, "mask": mask, "chunks": chunks_copy, "excl": excl_copy,
		"hull_mi": hull_mi, "tear_mi": tear_mi, "owner": owner_node, "rev": rev, "darken": darken,
		"stage": 1 if two_stage else 2, "detail": 0.75 if two_stage else 1.0, "skin_only": two_stage,
		"want_tri": want_tri, "want_armor": want_armor, "web": null, "task": -1, "out": worker_out,
		"cancel": cancel, "sec_surf": sec_surf, "layout": layout, "armor_faces": armor_faces,
		"pack": _can_pack(g.mesh),
	}
	if OS.has_feature("web"):
		job.web = HullFracture.new(def, sec_surf, layout, mask, 0.6, chunks_copy)
	_inst_frac_jobs.append(job)
	_schedule_inst_workers()


## Enqueues a Stage-2 full furnished interior + exact hull_tri upgrade for a
## ship that received Stage-1 damage while distant and has now entered view.
static func request_stage2_upgrade(def: Dictionary, mask: int, local_chunks: PackedInt32Array,
		hull_mi: MeshInstance3D, tear_mi: MeshInstance3D, owner_node: Node, rev: int,
		darken := false) -> void:
	if OS.has_feature("web") or not fracture_enabled() or not is_instance_valid(hull_mi):
		return
	for pj: Dictionary in _inst_frac_jobs:
		if pj.owner == owner_node and int(pj.rev) >= rev:
			return
	var g := get_geometry(def)
	var s2_job := {
		"def": def, "g": g, "livery": def.livery, "mask": mask,
		"chunks": local_chunks.duplicate(), "excl": [] as Array[AABB],
		"hull_mi": hull_mi, "tear_mi": tear_mi, "owner": owner_node,
		"rev": rev, "darken": darken,
		"stage": 2, "detail": 1.0, "skin_only": false, "upgrade": true,
		"want_tri": true, "want_armor": false, "web": null, "task": -1,
		"out": {"ready": null, "armor": null}, "cancel": [false],
		"sec_surf": g.sec_surf, "layout": g.struct,
		"armor_faces": g.armor_faces, "pack": _can_pack(g.mesh),
	}
	_inst_frac_jobs.append(s2_job)
	_schedule_inst_workers()


## True while `owner_node` still has an un-uploaded hole-opening instance chunk
## fracture job queued (ignoring optional background Stage-2 interior upgrades
## unless `include_upgrades` is true), so detached chunks publish on Stage 1.
static func has_pending_instance_fracture(owner_node: Node, include_upgrades := false) -> bool:
	if owner_node == null or not is_instance_valid(owner_node):
		return false
	var par := owner_node.get_parent()
	for job: Dictionary in _inst_frac_jobs:
		if not include_upgrades and bool(job.get("upgrade", false)):
			continue
		if job.owner == owner_node or (par != null and job.owner == par):
			return true
	return false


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
## surviving sections with their previous cuts. The worker replaces the
## provisional geometry in place, including the matching torn edges.
static func section_mesh(def: Dictionary, mask: int, previous := 0, fast_cut := true, start_worker := true, owner_node: Node = null) -> ArrayMesh:
	var g := get_geometry(def)
	if start_worker:
		_start_fracture(def, g, mask, owner_node)
	return _mask_mesh(g, def, mask, previous, fast_cut)


## An upload can add a whole surface of exposed deck lights or change
## the order of the batches. Reapply the override only to wrecks still
## using this mesh. A live sister ship can share the same geometry.
static func darken_hull(def: Dictionary, mask: int, mi: MeshInstance3D) -> void:
	var g := get_geometry(def)
	if g.frac.get(mask) is bool:
		if not g.unpowered.has(mask):
			g.unpowered[mask] = []
		if mi not in g.unpowered[mask]:
			g.unpowered[mask].append(mi)
	_darken_surfaces(mi, def.livery)


static func _darken_surfaces(mi: MeshInstance3D, livery: String) -> void:
	var lights := material(livery, "_nav_light")
	var windows := material(livery, "windows")
	var dark := material(livery, "dark")
	for i in mi.mesh.get_surface_count():
		var mat := mi.mesh.surface_get_material(i)
		if mat == lights or mat == windows:
			mi.set_surface_override_material(i, dark)
		elif mi.get_surface_override_material(i) == dark:
			mi.set_surface_override_material(i, null)


## A sudden failure can expose the end plates before the detailed cut
## is ready. The worker replaces these first folds in the same mesh.
static func tear_mesh(def: Dictionary, mask: int, fast_cut := true) -> ArrayMesh:
	var g := get_geometry(def)
	if not g.tears.has(mask):
		var m := ArrayMesh.new()
		g.tears[mask] = m
		var res: Variant = g.frac.get(mask)
		if res is Dictionary:
			_fill_tear_mesh(m, res)
		elif fast_cut and res is bool and res:
			_fill_tear_mesh(m, {"tear": HullFracture.first_folds(def, g.sec_surf, g.struct, mask)})
	return g.tears[mask]


## A mesh added between physics ticks misses the scene tree's interpolation
## pass for that frame. Follow the visible parent until the first tick can
## take over. Leaving an offset in the local transform would apply it twice.
class HullLayer extends MeshInstance3D:
	func _ready() -> void:
		if Engine.is_in_physics_frame() or not is_physics_interpolated_and_enabled():
			set_process(false)
			set_physics_process(false)
			return
		top_level = true
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_process(0.0)

	func _process(_dt: float) -> void:
		global_transform = get_parent().get_global_transform_interpolated()

	func _physics_process(_dt: float) -> void:
		set_process(false)
		set_physics_process(false)
		top_level = false
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		transform = Transform3D.IDENTITY
		reset_physics_interpolation()


## The torn edges of section_mesh(def, mask) as a node: glowing hot from
## battle time `now` (when it tore), cooling over the next half minute.
static func tear_glow(def: Dictionary, mask: int, now: float, fast_cut := true) -> MeshInstance3D:
	var mi := HullLayer.new()
	mi.mesh = tear_mesh(def, mask, fast_cut)
	var m := ShaderMaterial.new()
	m.shader = TEAR_SHADER
	m.set_shader_parameter(&"break_time", now)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 22000.0
	return mi


## Torn hulls are drawn only where something is drawn at all.
static func fracture_enabled() -> bool:
	return DisplayServer.get_name() != "headless"


## Starts building the torn hulls for the masks a ship may soon break into
## (ShipStructure, as a joint weakens), so they are ready when it does.
static func prefetch_fracture(def: Dictionary, masks: Array) -> void:
	if masks.size() < 2 or not fracture_enabled():
		return
	# The first group stays with the ship. Start its collision tree on a
	# worker now, but collect it on exactly the same simulation tick as
	# a cold build. Web builds construct the tree synchronously on demand.
	if not OS.has_feature("web"):
		section_tri(def, masks[0], false)
	var g := get_geometry(def)
	for m: int in masks:
		_start_fracture(def, g, m)


static func _max_class_workers() -> int:
	if Game != null and Game.squadrons >= 25:
		return 1
	return MAX_ACTIVE_CLASS_WORKERS


static func _schedule_class_workers() -> void:
	if OS.has_feature("web"):
		return
	if not _fracture_vm_warmed:
		warm_fracture_vm()
	var active := 0
	for j: Array in _frac_jobs:
		if int(j[4]) >= 0:
			active += 1
	var max_cw := _max_class_workers()
	while active < max_cw:
		var best_i := -1
		var best_pri := INF
		for idx in _frac_jobs.size():
			var j: Array = _frac_jobs[idx]
			if int(j[4]) != -2:
				continue
			var on_screen: bool = (j[0] as Dictionary).masks.has(j[2])
			var is_hero: bool = not _hero_def_id.is_empty() and str((j[6] as Dictionary).id) == _hero_def_id
			var owner_ref: Variant = j[11] if j.size() > 11 else null
			var pri := 0.0
			if on_screen and is_hero:
				pri = -2e12
			elif on_screen:
				pri = (owner_ref as Node3D).global_position.distance_squared_to(_view_pos) if (_has_view and is_instance_valid(owner_ref) and owner_ref is Node3D) else 1e9
			elif is_hero:
				pri = 1e12
			else:
				pri = 2e12
			if pri < best_pri:
				best_pri = pri
				best_i = idx
				if pri <= -2e12:
					break
		if best_i < 0:
			return
		var job: Array = _frac_jobs[best_i]
		var def: Dictionary = job[6]
		var sec_surf: Array = job[7]
		var layout: Dictionary = job[8]
		var mask: int = int(job[2])
		var pack: bool = bool(job[9])
		var out_box: Array = job[5]
		var cancel: Array = job[10]
		var g_cls: Dictionary = job[0]
		var sp_cls: Array = g_cls.sec_packed
		job[4] = WorkerThreadPool.add_task(func() -> void:
			out_box[0] = _build_cut(def, sec_surf, layout, mask, pack, PackedInt32Array(), false, cancel, 1.0, false, {}, [], sp_cls),
			false, "hull fracture")
		active += 1


static func _start_fracture(def: Dictionary, g: Dictionary, mask: int, owner_node: Node = null) -> void:
	if g.frac.has(mask) or not fracture_enabled():
		if owner_node != null and g.frac.get(mask) is bool:
			for fj: Array in _frac_jobs:
				if fj[0] == g and int(fj[2]) == mask and fj.size() > 11 and (fj[11] == null or not is_instance_valid(fj[11])):
					fj[11] = owner_node
					break
		return
	var layout: Dictionary = g.struct
	if HullFracture.torn_joints(layout, mask).is_empty():
		g.frac[mask] = null
		return
	var sec_surf: Array = g.sec_surf
	var out_box := [null]
	var cancel := [false]
	var job := [g, def.livery, mask, null, -2, out_box, def, sec_surf, layout, _can_pack(g.mesh), cancel, owner_node]
	g.frac[mask] = true   # (pending; not the job: g -> job -> g would never be freed)
	if OS.has_feature("web"):
		job[3] = HullFracture.new(def, sec_surf, layout, mask, 0.6)
		job[4] = -1
	_frac_jobs.append(job)
	_schedule_class_workers()


## A second failure can leave an entire exposed interior and its curled
## edge unchanged. Retain their upload streams instead of repacking on
## the physics tick. Positions are already lossless in vertex_data. Keep
## the other source arrays compressed for new folds and engine fallback.
class CarriedSurface:
	var surface: Dictionary
	var normals: PackedByteArray
	var colors: PackedByteArray

	static func make(src: Array, packed: Dictionary) -> CarriedSurface:
		if packed.vertex_count != src[0].size() or packed.format != (FRAME_FORMAT | Mesh.ARRAY_FORMAT_COLOR):
			return null
		var saved := CarriedSurface.new()
		saved.normals = src[1].to_byte_array().compress()
		saved.colors = src[2].to_byte_array().compress()
		if saved.normals.is_empty() or saved.colors.is_empty():
			return null
		# Never exceed the source's 40 bytes/vertex. Packed positions,
		# tangent frames and color total 24 bytes/vertex.
		if saved.normals.size() + saved.colors.size() >= 16 * packed.vertex_count:
			return null
		saved.surface = packed.duplicate()
		return saved

	func unpack() -> Array:
		var count: int = surface.vertex_count
		return [surface.vertex_data.slice(0, count * 12).to_vector3_array(),
			normals.decompress(count * 12).to_vector3_array(),
			colors.decompress(count * 16).to_color_array()]


## The private builder owns large temporary edge maps and bound tasks.
## Let the worker reclaim these as well. Only the result and upload data
## survive. No resource lookups, materials, meshes or RIDs on the worker.
static func _build_cut(def: Dictionary, sections: Array, layout: Dictionary, mask: int, pack: bool,
		local_chunks: PackedInt32Array = PackedInt32Array(), build_tri := false,
		cancel: Array = [], detail := 1.0, skin_only := false,
		base_extra: Dictionary = {}, base_tear: Variant = [],
		sec_packed: Array = [], sec_tris_cache: Array = [], sec_boxes_cache: Array = [],
		use_sec_tris := false, owner_sec_cache: Dictionary = {}) -> Dictionary:
	# Per-section fracture cache: reuse cut skin, interior, tear, packed buffers,
	# and section BVH for any damaged section whose joints & chunks did not change.
	var skip_sections := {}
	var sec_keys := {}
	var cached_packed_ov := {}
	if not skin_only and not owner_sec_cache.is_empty():
		var cut_sec_set := {}
		for jd: Dictionary in layout.joints:
			var ja: int = int(jd.a)
			var jb: int = int(jd.b)
			if (mask & (1 << ja) != 0) != (mask & (1 << jb) != 0):
				cut_sec_set[ja if (mask & (1 << ja) != 0) else jb] = true
		var lay_ch: Array = layout.get("chunks", [])
		for ci in local_chunks:
			if ci >= 0 and ci < lay_ch.size():
				var csi: int = int(lay_ch[ci].section)
				if (mask & (1 << csi)) != 0:
					cut_sec_set[csi] = true
		for si_v in cut_sec_set:
			var si: int = int(si_v)
			var sk := _sec_cache_key(layout, mask, si, local_chunks, detail, false)
			sec_keys[si] = sk
			var ent: Variant = owner_sec_cache.get(si)
			if ent is Dictionary and String((ent as Dictionary).get("key", "")) == sk:
				skip_sections[si] = ent
				var p_ov: Variant = (ent as Dictionary).get("packed")
				if p_ov is Dictionary and not (p_ov as Dictionary).is_empty():
					cached_packed_ov[si] = p_ov
	var hf := HullFracture.new(def, sections, layout, mask, detail, local_chunks, skin_only, {}, cancel, PackedInt32Array(), skip_sections)
	hf.run(0, false)
	if not cancel.is_empty() and bool(cancel[0]):
		return {}
	# Merge reused cached sections into hf.result.
	if not skip_sections.is_empty():
		for si_v in skip_sections:
			var si: int = int(si_v)
			var ent: Dictionary = skip_sections[si_v]
			if ent.has("skin") and ent.skin is Dictionary:
				hf.result.skin[si] = ent.skin
			if ent.has("extra") and ent.extra is Dictionary:
				_merge_extra_into(hf.result.extra, ent.extra)
			if ent.has("tear") and ent.tear is Array:
				_merge_tear_into(hf.result.tear, ent.tear)
	if skin_only and not base_extra.is_empty():
		_merge_extra_into(hf.result.extra, base_extra)
		_merge_tear_into(hf.result.tear, base_tear)
	var surfaces := []
	var merged := {}
	var sec_packed_out := {}
	var sec_boxes_out := {}
	if pack:
		surfaces = _pack_merged_cached(sections, def.livery, mask, hf.result, sec_packed, cached_packed_ov, sec_packed_out, sec_boxes_out)
	if surfaces.is_empty():
		merged = _merged(sections, def.livery, mask, hf.result)
		if pack:
			surfaces = _pack_surfaces(merged)
	if not cancel.is_empty() and bool(cancel[0]):
		return {}
	var tri: TriangleMesh = null
	var cut_sec_tris := {}
	if build_tri:
		if use_sec_tris:
			# Per-section TriangleMesh: only rebuild BVHs for sections actually cut,
			# reuse cached damaged-section BVHs, and lazily cache intact sections!
			_ensure_intact_sec_tris(sections, def.livery, sec_tris_cache, sec_boxes_cache, mask, hf.result.skin)
			for si_v in hf.result.skin:
				var si: int = int(si_v)
				if mask & (1 << si) == 0:
					continue
				if not cancel.is_empty() and bool(cancel[0]):
					return {}
				if skip_sections.has(si):
					var ce: Dictionary = skip_sections[si]
					if ce.has("tri_pair"):
						cut_sec_tris[si] = ce.tri_pair
						continue
				var sfaces := PackedVector3Array()
				var spk: Dictionary = hf.result.skin[si]
				for k: String in spk:
					var bk: String = _merge_bucket(def.livery, k)[0]
					if bk == HullFracture.INTERIOR or bk == HullFracture.GLOW:
						continue
					var part: Variant = spk[k]
					if part is Array and not (part[0] as PackedVector3Array).is_empty():
						sfaces.append_array(part[0])
				if not sfaces.is_empty():
					var stm := TriangleMesh.new()
					stm.create_from_faces(sfaces)
					var sbox: AABB = sec_boxes_out[si] if sec_boxes_out.has(si) else _faces_aabb(sfaces)
					cut_sec_tris[si] = [stm, sbox]
				else:
					cut_sec_tris[si] = [null, AABB()]
		else:
			if merged.is_empty():
				merged = _merged(sections, def.livery, mask, hf.result)
			var faces := PackedVector3Array()
			for bkey: String in merged:
				if bkey == HullFracture.INTERIOR or bkey == HullFracture.GLOW:
					continue
				var part: Variant = merged[bkey]
				if part is Array and not (part[0] as PackedVector3Array).is_empty():
					faces.append_array(part[0])
			if not faces.is_empty():
				tri = TriangleMesh.new()
				tri.create_from_faces(faces)
	if not cancel.is_empty() and bool(cancel[0]):
		return {}
	# Publish immutable per-section Stage-2 cache entries for future hits on other sections.
	var new_sec_cache := {}
	if not skin_only and not OS.has_feature("web") and not hf.result.skin.is_empty():
		var se_all: Dictionary = hf.result.get("sec_extra", {})
		var st_all: Dictionary = hf.result.get("sec_tear", {})
		for si_v in hf.result.skin:
			var si: int = int(si_v)
			if mask & (1 << si) == 0:
				continue
			if skip_sections.has(si):
				new_sec_cache[si] = skip_sections[si]
				continue
			var sk: String = sec_keys.get(si, _sec_cache_key(layout, mask, si, local_chunks, detail, false))
			var ent := {
				"key": sk,
				"skin": hf.result.skin[si],
				"extra": se_all.get(si, {}),
				"tear": st_all.get(si, []),
				"packed": sec_packed_out.get(si, {}),
			}
			if cut_sec_tris.has(si):
				ent["tri_pair"] = cut_sec_tris[si]
			new_sec_cache[si] = ent
	var tear := []
	var deck: CarriedSurface
	var sheet: CarriedSurface
	if pack and not surfaces.is_empty():
		for surface: Dictionary in surfaces:
			if surface.material == HullFracture.INTERIOR and hf.result.extra.has(HullFracture.INTERIOR):
				deck = CarriedSurface.make(hf.result.extra[HullFracture.INTERIOR], surface)
		if not hf.result.tear[0].is_empty():
			var edge := _pack_surface(hf.result.tear, "")
			if not edge.is_empty():
				tear.append(edge)
				sheet = CarriedSurface.make(hf.result.tear, edge)
	return {"cut": hf.result, "merged": merged if surfaces.is_empty() else {},
		"surfaces": surfaces, "tear": tear, "deck": deck, "sheet": sheet,
		"tri": tri, "sec_tris": cut_sec_tris, "sec_cache": new_sec_cache}


static func _faces_aabb(faces: PackedVector3Array) -> AABB:
	var n := faces.size()
	if n == 0:
		return AABB()
	var p0 := faces[0]
	var lx := p0.x; var ly := p0.y; var lz := p0.z
	var hx := p0.x; var hy := p0.y; var hz := p0.z
	for i in range(1, n):
		var p := faces[i]
		if p.x < lx: lx = p.x
		elif p.x > hx: hx = p.x
		if p.y < ly: ly = p.y
		elif p.y > hy: hy = p.y
		if p.z < lz: lz = p.z
		elif p.z > hz: hz = p.z
	return AABB(Vector3(lx - 0.05, ly - 0.05, lz - 0.05), Vector3(hx - lx + 0.10, hy - ly + 0.10, hz - lz + 0.10))


static func _ensure_intact_sec_tris(sections: Array, livery: String, sec_tris_cache: Array, sec_boxes_cache: Array,
		mask: int, cut_skin: Dictionary = {}) -> void:
	var nsec := sections.size()
	_cache_mutex.lock()
	if sec_tris_cache.size() != nsec:
		sec_tris_cache.resize(nsec)
		sec_boxes_cache.resize(nsec)
		for i in nsec:
			sec_tris_cache[i] = null
			sec_boxes_cache[i] = AABB()
	var missing: Array[int] = []
	for si in nsec:
		if (mask & (1 << si)) != 0 and not cut_skin.has(si) and sec_tris_cache[si] == null:
			missing.append(si)
	_cache_mutex.unlock()
	for si in missing:
		var sfaces := PackedVector3Array()
		var pk: Dictionary = sections[si]
		for k: String in pk:
			var bk: String = _merge_bucket(livery, k)[0]
			if bk == HullFracture.INTERIOR or bk == HullFracture.GLOW:
				continue
			var part: Variant = pk[k]
			if part is Array and not (part[0] as PackedVector3Array).is_empty():
				sfaces.append_array(part[0])
		var tm: TriangleMesh = null
		var bb := AABB()
		if not sfaces.is_empty():
			tm = TriangleMesh.new()
			tm.create_from_faces(sfaces)
			bb = _faces_aabb(sfaces)
		_cache_mutex.lock()
		if sec_tris_cache[si] == null:
			sec_tris_cache[si] = tm
			sec_boxes_cache[si] = bb
		_cache_mutex.unlock()


## Returns cached intact per-section `[sec_tris, sec_boxes]` for a class geometry.
## Pass `skip_sections` (e.g. already-rebuilt `cut_sec_tris`) so main-thread upload
## never synchronously constructs intact BVHs for sections about to be replaced.
static func get_intact_sec_tris(g: Dictionary, mask := -1, livery := "", skip_sections: Dictionary = {}) -> Array:
	var sections: Array = g.sec_surf
	var full: int = (1 << sections.size()) - 1
	var liv: String = livery if not livery.is_empty() else str(g.get("livery", "mcrn"))
	_ensure_intact_sec_tris(sections, liv, g.sec_tris, g.sec_tri_boxes, full if mask < 0 else mask, skip_sections)
	return [g.sec_tris, g.sec_tri_boxes]


static func _pack_surface_parts(part: Array, key: String) -> Dictionary:
	var points: PackedVector3Array = part[0]
	var colors: PackedColorArray = PackedColorArray() if part[2] == null else part[2]
	var uv := _surface_uv(part, key)
	var count := points.size()
	var format := FRAME_FORMAT
	if not colors.is_empty():
		format |= Mesh.ARRAY_FORMAT_COLOR
	if not uv.is_empty():
		format |= Mesh.ARRAY_FORMAT_TEX_UV
	if ClassDB.class_has_method(&"FleetBroadphase", &"pack_surface_parts"):
		var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pack_surface_parts", points, part[1], colors, uv)
		if res is Array and (res as Array).size() == 3:
			var b: PackedFloat32Array = res[2]
			return {
				"vbytes": points.to_byte_array(),
				"fbytes": res[0],
				"abytes": res[1],
				"count": count,
				"lo": Vector3(b[0], b[1], b[2]),
				"hi": Vector3(b[3], b[4], b[5]),
				"format": format,
			}
	var result: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pack_surface", points, part[1], colors, uv)
	if not result is PackedInt32Array or result.size() != 6 + count * 2 + colors.size() + uv.size() * 2:
		return {}
	var buffer: PackedByteArray = result.to_byte_array()
	var lower := Vector3(buffer.decode_float(0), buffer.decode_float(4), buffer.decode_float(8))
	var extent := Vector3(buffer.decode_float(12), buffer.decode_float(16), buffer.decode_float(20))
	var end := 24 + count * 8
	return {
		"vbytes": points.to_byte_array(),
		"fbytes": buffer.slice(24, end),
		"abytes": buffer.slice(end) if buffer.size() > end else PackedByteArray(),
		"count": count,
		"lo": lower,
		"hi": lower + extent,
		"format": format,
	}


static func _pack_section_dict(pk: Dictionary, livery: String) -> Dictionary:
	var sec_merged := {}
	for key: String in pk:
		_merge_chunk(sec_merged, livery, key, pk[key])
	var packed := {}
	for bkey: String in sec_merged:
		var part: Array = sec_merged[bkey]
		if (part[0] as PackedVector3Array).is_empty():
			continue
		var pp := _pack_surface_parts(part, bkey)
		if pp.is_empty():
			return {}
		packed[bkey] = pp
	return packed


## Packs merged surfaces for `mask` using cached packed buffers for intact
## sections (`sec_packed`), avoiding re-encoding 80%+ untouched vertices.
static func _pack_merged_cached(sections: Array, livery: String, mask: int, frac: Dictionary, sec_packed: Array,
		sec_packed_override: Dictionary = {}, sec_packed_out: Dictionary = {}, sec_boxes_out: Dictionary = {}) -> Array:
	if not ClassDB.class_exists(&"FleetBroadphase") or not ClassDB.class_has_method(&"FleetBroadphase", &"pack_surface"):
		return []
	var nsec := sections.size()
	var use_cache := sec_packed != null
	if use_cache:
		_cache_mutex.lock()
		if sec_packed.size() != nsec:
			sec_packed.resize(nsec)
			for i in nsec:
				sec_packed[i] = null
		_cache_mutex.unlock()
	var skin: Dictionary = frac.get("skin", {})
	var buckets := {} # bkey -> [v_parts, f_parts, a_parts, total_count, lo, hi, format]
	for si in nsec:
		if mask & (1 << si) == 0:
			continue
		var sp: Variant = null
		var is_cut_sec := skin.has(si)
		if is_cut_sec:
			if sec_packed_override.has(si):
				sp = sec_packed_override[si]
			else:
				sp = _pack_section_dict(skin[si], livery)
				if (sp as Dictionary).is_empty() and not (skin[si] as Dictionary).is_empty():
					return []
			sec_packed_out[si] = sp
		else:
			if use_cache:
				_cache_mutex.lock()
				sp = sec_packed[si]
				_cache_mutex.unlock()
			if sp == null:
				sp = _pack_section_dict(sections[si], livery)
				if (sp as Dictionary).is_empty() and not (sections[si] as Dictionary).is_empty():
					return []
				if use_cache:
					_cache_mutex.lock()
					if sec_packed[si] == null:
						sec_packed[si] = sp
					_cache_mutex.unlock()
		var has_sbox := false
		var slo := Vector3.ZERO
		var shi := Vector3.ZERO
		for bkey: String in (sp as Dictionary):
			var pp: Dictionary = (sp as Dictionary)[bkey]
			if is_cut_sec and bkey != HullFracture.INTERIOR and bkey != HullFracture.GLOW:
				if not has_sbox:
					slo = pp.lo as Vector3; shi = pp.hi as Vector3; has_sbox = true
				else:
					slo = slo.min(pp.lo as Vector3); shi = shi.max(pp.hi as Vector3)
			if not buckets.has(bkey):
				buckets[bkey] = [[pp.vbytes], [pp.fbytes], [pp.abytes], int(pp.count), pp.lo as Vector3, pp.hi as Vector3, int(pp.format)]
			else:
				var b: Array = buckets[bkey]
				(b[0] as Array).append(pp.vbytes)
				(b[1] as Array).append(pp.fbytes)
				(b[2] as Array).append(pp.abytes)
				b[3] = int(b[3]) + int(pp.count)
				b[4] = (b[4] as Vector3).min(pp.lo as Vector3)
				b[5] = (b[5] as Vector3).max(pp.hi as Vector3)
		if is_cut_sec and has_sbox:
			sec_boxes_out[si] = AABB(slo, shi - slo)
	var extra: Dictionary = frac.get("extra", {})
	var carried_out := {}
	if not extra.is_empty():
		var extra_raw := {}
		for key: String in extra:
			if extra[key] is CarriedSurface:
				carried_out[key] = extra[key].surface.duplicate()
			else:
				extra_raw[key] = extra[key]
		if not extra_raw.is_empty():
			var ep := _pack_section_dict(extra_raw, livery)
			if ep.is_empty():
				return []
			for bkey: String in ep:
				var pp: Dictionary = ep[bkey]
				if not buckets.has(bkey):
					buckets[bkey] = [[pp.vbytes], [pp.fbytes], [pp.abytes], int(pp.count), pp.lo as Vector3, pp.hi as Vector3, int(pp.format)]
				else:
					var b: Array = buckets[bkey]
					(b[0] as Array).append(pp.vbytes)
					(b[1] as Array).append(pp.fbytes)
					(b[2] as Array).append(pp.abytes)
					b[3] = int(b[3]) + int(pp.count)
					b[4] = (b[4] as Vector3).min(pp.lo as Vector3)
					b[5] = (b[5] as Vector3).max(pp.hi as Vector3)
	var surfaces := []
	for bkey: String in buckets:
		var b: Array = buckets[bkey]
		var v_parts: Array = b[0]
		var f_parts: Array = b[1]
		var a_parts: Array = b[2]
		var vdata := PackedByteArray()
		for vp: PackedByteArray in v_parts:
			vdata.append_array(vp)
		for fp: PackedByteArray in f_parts:
			vdata.append_array(fp)
		var lo: Vector3 = b[4]
		var hi: Vector3 = b[5]
		var surface := {
			"primitive": Mesh.PRIMITIVE_TRIANGLES,
			"format": int(b[6]),
			"vertex_count": int(b[3]),
			"vertex_data": vdata,
			"aabb": AABB(lo, (hi - lo).max(Vector3.ONE * 0.00001)),
			"material": bkey,
		}
		var has_attr := false
		for ap: PackedByteArray in a_parts:
			if not ap.is_empty():
				has_attr = true
				break
		if has_attr:
			var adata := PackedByteArray()
			for ap: PackedByteArray in a_parts:
				if not ap.is_empty():
					adata.append_array(ap)
			surface["attribute_data"] = adata
		surfaces.append(surface)
	for ckey: String in carried_out:
		surfaces.append(carried_out[ckey])
	return surfaces


## Match the single-precision Godot 4.7 ArrayMesh serialization format.
## Use the ordinary add_surface_from_arrays path on other builds or when
## the optional local extension does not include the packing helper.
const SURFACE_VERSION := RenderingServer.ARRAY_FLAG_FORMAT_VERSION_2
const FRAME_FORMAT := SURFACE_VERSION | Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT


static func _can_pack(mesh: ArrayMesh) -> bool:
	if not ClassDB.class_exists(&"FleetBroadphase") or not ClassDB.class_has_method(&"FleetBroadphase", &"pack_surface"):
		return false
	var engine := Engine.get_version_info()
	if engine.major != 4 or engine.minor != 7 or OS.get_environment("FLIP_NO_NATIVE") == "1":
		return false
	if not OS.has_feature("single") or (not OS.has_feature("x86_64") and not OS.has_feature("web")) or not mesh.has_method(&"_set_surfaces"):
		return false
	if RenderingServer.ARRAY_FLAG_FORMAT_CURRENT_VERSION != SURFACE_VERSION or not mesh.get_surface_count():
		return false
	var version_mask := RenderingServer.ARRAY_FLAG_FORMAT_VERSION_MASK << RenderingServer.ARRAY_FLAG_FORMAT_VERSION_SHIFT
	if mesh.surface_get_format(0) & version_mask != SURFACE_VERSION:
		return false
	var format := FRAME_FORMAT | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV
	return (RenderingServer.mesh_surface_get_format_vertex_stride(format, 3) == 12
		and RenderingServer.mesh_surface_get_format_normal_tangent_stride(format, 3) == 8
		and RenderingServer.mesh_surface_get_format_attribute_stride(format, 3) == 12)


static func _pack_surfaces(merged: Dictionary) -> Array:
	var surfaces := []
	for key: String in merged:
		if merged[key] is CarriedSurface:
			surfaces.append(merged[key].surface.duplicate())
			continue
		var part: Array = merged[key]
		if part[0].is_empty():
			continue
		var surface := _pack_surface(part, key)
		if surface.is_empty():
			return []
		surfaces.append(surface)
	return surfaces


static func _pack_surface(part: Array, key: String) -> Dictionary:
	var points: PackedVector3Array = part[0]
	var colors: PackedColorArray = PackedColorArray() if part[2] == null else part[2]
	var uv := _surface_uv(part, key)
	var result: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pack_surface", points, part[1], colors, uv)
	var count := points.size()
	# Six float32 bounds and a pair of octahedral directions per vertex.
	# Optional RGBA8 and two float32 UV coordinates share a second stream.
	if not result is PackedInt32Array or result.size() != 6 + count * 2 + colors.size() + uv.size() * 2:
		return {}
	var buffer: PackedByteArray = result.to_byte_array()
	var lower := Vector3(buffer.decode_float(0), buffer.decode_float(4), buffer.decode_float(8))
	var extent := Vector3(buffer.decode_float(12), buffer.decode_float(16), buffer.decode_float(20))
	var data := points.to_byte_array()
	var end := 24 + count * 8
	data.append_array(buffer.slice(24, end))
	var format := FRAME_FORMAT
	if not colors.is_empty():
		format |= Mesh.ARRAY_FORMAT_COLOR
	if not uv.is_empty():
		format |= Mesh.ARRAY_FORMAT_TEX_UV
	var surface := {"primitive": Mesh.PRIMITIVE_TRIANGLES, "format": format,
		"vertex_count": count, "vertex_data": data, "aabb": AABB(lower, extent.max(Vector3.ONE * 0.00001))}
	if buffer.size() > end:
		surface.attribute_data = buffer.slice(end)
	if not key.is_empty():
		surface.material = key  # Resolved on the main thread.
	return surface


static func _apply_vis_mats(mesh: ArrayMesh, vis_mats: Dictionary) -> void:
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i)
		if vis_mats.has(mat):
			mesh.surface_set_material(i, vis_mats[mat])


## ArrayMesh's serialized surface setter replaces all surfaces on the
const _ORBITAL_LENS = preload("res://scripts/orbital_lens.gd")


## existing RID, preserving references held by active ships and wrecks.
## Notify dependents once, after the whole set and materials are valid.
static func _publish(mesh: ArrayMesh, livery: String, surfaces: Array, vis_mats: Dictionary = {}) -> bool:
	for surface: Dictionary in surfaces:
		if surface.has("material"):
			var base_m: Material = material(livery, surface.material)
			surface.material = vis_mats.get(base_m, base_m)
	mesh.set(&"_surfaces", surfaces)
	if mesh.get_surface_count() != surfaces.size():
		return false
	mesh.emit_changed()
	_ORBITAL_LENS.suppress_shutter()
	return true


## Cancels and joins every outstanding WorkerThreadPool fracture/BVH task so
## battle resets and process shutdown never leave active GDScript worker lambdas.
static func shutdown_workers() -> void:
	# Signal cooperative cancellation on ALL active instance and class fracture
	# workers first so every worker aborts in parallel before we join them!
	for job: Dictionary in _inst_frac_jobs:
		var c: Array = job.get("cancel", [])
		if not c.is_empty():
			c[0] = true
	for fj: Array in _frac_jobs:
		if fj.size() > 10 and fj[10] is Array and not (fj[10] as Array).is_empty():
			(fj[10] as Array)[0] = true
	for aj: Dictionary in _extract_queue:
		aj.fn = Callable()
		var etid: int = int(aj.get("task", -1))
		if etid >= 0:
			WorkerThreadPool.wait_for_task_completion(etid)
		aj.task = -1
	_extract_queue.clear()
	for job: Dictionary in _inst_frac_jobs:
		var tid: int = int(job.get("task", -1))
		if tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)
			job.task = -1
	_inst_frac_jobs.clear()
	for fj: Array in _frac_jobs:
		var ftid: int = int(fj[4])
		if ftid >= 0:
			WorkerThreadPool.wait_for_task_completion(ftid)
			fj[4] = -1
		# Erase pending `g.frac[mask] = true` sentinels so subsequent battles
		# re-queue class fractures instead of stalling on stale pending flags.
		fj[0].frac.erase(fj[2])
		fj[0].masks.erase(fj[2])
		fj[0].tears.erase(fj[2])
		fj[0].unpowered.erase(fj[2])
	_frac_jobs.clear()
	for g in _geom_cache.values():
		if g is Dictionary and g.has("tris"):
			var tris: Dictionary = g.tris
			for mk in tris.keys():
				var tv: Variant = tris[mk]
				if tv is Dictionary and int(tv.get("task", -1)) >= 0:
					WorkerThreadPool.wait_for_task_completion(int(tv.task))
					tv.task = -1
					if tv.tri is TriangleMesh:
						tris[mk] = tv.tri
					else:
						tris.erase(mk)


## Puts the torn hulls that have been built in place; where there are no
## threads, builds them about `budget_usec` per call. Call once per frame.
## Returns true when any instance or class fracture mesh uploaded this frame.
static func pump_fractures(budget_usec := 3000) -> bool:
	_schedule_extract_workers()
	# Always pump completed instance chunk-wound upgrades AND visible class mask
	# fractures without one starving the other!
	var uploaded := _pump_instance_fractures(budget_usec)
	var i := 0
	# The single-threaded browser works on one cut at a time. Finish
	# meshes already on screen before speculative cuts for weak joints.
	if OS.has_feature("web") and _frac_jobs.size() > 1:
		for j in _frac_jobs.size():
			var pending: Array = _frac_jobs[j]
			if pending[0].masks.has(pending[2]):
				i = j
				break
	_schedule_class_workers()
	var t_cls := Time.get_ticks_usec()
	while i < _frac_jobs.size():
		if uploaded and Time.get_ticks_usec() - t_cls >= budget_usec:
			break
		var job: Array = _frac_jobs[i]
		if int(job[4]) == -2:
			i += 1
			continue
		if job[4] >= 0:
			if not WorkerThreadPool.is_task_completed(job[4]):
				i += 1
				continue
			WorkerThreadPool.wait_for_task_completion(job[4])
		elif not job[3].run(budget_usec):
			return uploaded
		_frac_jobs.remove_at(i)
		_schedule_class_workers()
		var g: Dictionary = job[0]
		var mask: int = job[2]
		var ready: Variant = job[5][0] if job[5] is Array else job[5]
		if ready is Dictionary and ready.is_empty():
			continue
		var cut: Dictionary = ready.cut if ready != null else job[3].result
		g.frac[mask] = cut
		# Retain prefetched meshes so a subsequent failure needs no upload.
		if ready != null and not g.masks.has(mask):
			g.masks[mask] = ArrayMesh.new()
		if g.masks.has(mask):
			var packed: bool = ready != null and not ready.surfaces.is_empty()
			if packed and _publish(g.masks[mask], job[1], ready.surfaces):
				if ready.deck != null:
					cut.extra[HullFracture.INTERIOR] = ready.deck
			else:
				var merged: Dictionary = ready.merged if ready != null and not packed else _merged(g.sec_surf, job[1], mask, cut)
				var fast := _pack_surfaces(merged) if _can_pack(g.mesh) else []
				if fast.is_empty() or not _publish(g.masks[mask], job[1], fast):
					_set_surfaces(g.masks[mask], job[1], merged)
		if g.unpowered.has(mask):
			for target in g.unpowered[mask]:
				if is_instance_valid(target) and target.mesh == g.masks[mask]:
					_darken_surfaces(target, job[1])
			g.unpowered.erase(mask)
		var edge: bool = ready != null and not ready.tear.is_empty()
		if edge and not g.tears.has(mask):
			g.tears[mask] = ArrayMesh.new()
		if edge and _publish(g.tears[mask], job[1], ready.tear):
			if ready.sheet != null:
				cut.tear = ready.sheet
		elif g.tears.has(mask):
			var tear_data: Variant = cut.get("tear")
			var published_tear := false
			if tear_data is Array and not tear_data[0].is_empty() and _can_pack(g.mesh):
				var packed_tear := _pack_surface(tear_data, "")
				if not packed_tear.is_empty():
					published_tear = _publish(g.tears[mask], job[1], [packed_tear])
			if not published_tear:
				_fill_tear_mesh(g.tears[mask], cut)
		return true   # one class upload per frame
	return uploaded


static func _pump_instance_fractures(budget_usec: int) -> bool:
	if _inst_frac_jobs.is_empty():
		return false
	_schedule_inst_workers()
	var t_start := Time.get_ticks_usec()
	var uploaded := 0
	var need_resched := false
	var i := 0
	while i < _inst_frac_jobs.size():
		var job: Dictionary = _inst_frac_jobs[i]
		var owner_raw: Variant = job.owner
		var hull_raw: Variant = job.hull_mi
		var stale := not is_instance_valid(owner_raw) or not is_instance_valid(hull_raw)
		var j_stage: int = int(job.get("stage", 2))
		if not stale and owner_raw is Ship:
			var so := owner_raw as Ship
			if so.structure.attached != int(job.mask) or int(job.rev) < so._uploaded_chunk_rev \
					or (int(job.rev) == so._uploaded_chunk_rev and j_stage <= so._uploaded_chunk_stage):
				stale = true
		elif not stale and owner_raw.has_method(&"get_chunk_rev") and int(owner_raw.call(&"get_chunk_rev")) != int(job.rev):
			stale = true
		if stale and int(job.task) >= 0:
			job.cancel[0] = true
		if job.task >= 0:
			if not WorkerThreadPool.is_task_completed(job.task):
				i += 1
				continue
			# Hold hull upload by 1 frame if any detached plate mesh for this owner's
			# newly opening chunks is still finishing on a worker, so hole + plate
			# publish atomically in the exact same rendered frame!
			if not stale:
				var fx_ref: Effects = null
				if owner_raw is Ship and (owner_raw as Ship).battle != null:
					fx_ref = (owner_raw as Ship).battle.effects
				elif owner_raw is ShipFragment and (owner_raw as ShipFragment).get_parent() is Effects:
					fx_ref = (owner_raw as ShipFragment).get_parent() as Effects
				if fx_ref != null and not fx_ref.are_chunk_extracts_ready(owner_raw, job.chunks):
					i += 1
					continue
			WorkerThreadPool.wait_for_task_completion(job.task)
		elif stale:
			_inst_frac_jobs.remove_at(i)
			need_resched = true
			continue
		elif job.web == null:
			i += 1
			continue
		elif not job.web.run(budget_usec):
			return true
		_inst_frac_jobs.remove_at(i)
		need_resched = true
		# Re-check staleness after completion/wait in case topology changed while queued.
		if not is_instance_valid(owner_raw) or not is_instance_valid(hull_raw):
			continue
		if owner_raw is Ship:
			var so := owner_raw as Ship
			if so.structure.attached != int(job.mask) or int(job.rev) < so._uploaded_chunk_rev \
					or (int(job.rev) == so._uploaded_chunk_rev and j_stage <= so._uploaded_chunk_stage):
				continue
			# Under continuous fire, never overwrite hull_mi.mesh with an older
			# revision that omits any hole already visibly opened on this ship!
			if not so._visible_holes.is_empty():
				var job_set := {}
				for jci in job.chunks:
					job_set[int(jci)] = true
				var missing_open := false
				var lay_ch: Array = so.structure.layout.get("chunks", [])
				for oci: int in so._visible_holes:
					if oci >= 0 and oci < lay_ch.size() and (so.structure.attached & (1 << int(lay_ch[oci].section))) != 0:
						if not job_set.has(oci):
							missing_open = true
							break
				if missing_open:
					continue
		elif owner_raw.has_method(&"get_chunk_rev") and int(owner_raw.call(&"get_chunk_rev")) != int(job.rev):
			continue
		var g: Dictionary = job.g
		var ready: Variant = job.out.ready
		if ready is Dictionary and ready.is_empty():
			continue
		var cut: Dictionary = ready.cut if ready != null else job.web.result
		var hull_mi: MeshInstance3D = hull_raw
		var full_mask: int = (1 << g.sec_surf.size()) - 1
		var vis_m: Dictionary = g.vis_mats if int(job.mask) == full_mask else {}
		var mesh := ArrayMesh.new()
		var packed: bool = ready != null and not ready.surfaces.is_empty()
		if not packed or not _publish(mesh, job.livery, ready.surfaces, vis_m):
			var merged: Dictionary = ready.merged if ready != null and not packed else _merged(g.sec_surf, job.livery, job.mask, cut)
			var fast := _pack_surfaces(merged) if _can_pack(g.mesh) else []
			if fast.is_empty() or not _publish(mesh, job.livery, fast, vis_m):
				_set_surfaces(mesh, job.livery, merged)
				if not vis_m.is_empty():
					_apply_vis_mats(mesh, vis_m)
		hull_mi.mesh = mesh
		if job.darken:
			_darken_surfaces(hull_mi, job.livery)
		if owner_raw is Ship:
			var ship_owner := owner_raw as Ship
			ship_owner._uploaded_chunk_rev = int(job.rev)
			ship_owner._uploaded_chunk_stage = j_stage
			ship_owner._lod_promo_pending = false
			RenderLod.mark_ship_dirty(ship_owner)
			if cut.has("skin") and cut.skin is Dictionary and not (cut.skin as Dictionary).is_empty():
				ship_owner._uploaded_skin = cut.skin
			if j_stage >= 2:
				ship_owner._uploaded_mask = int(job.mask)
				if cut.has("extra") and cut.extra is Dictionary:
					ship_owner._uploaded_extra = cut.extra
				if cut.has("tear") and cut.tear is Array:
					ship_owner._uploaded_tear = cut.tear
				var new_sc: Variant = ready.get("sec_cache") if ready != null else null
				if new_sc is Dictionary and not (new_sc as Dictionary).is_empty():
					ship_owner._sec_frac_cache = (new_sc as Dictionary).duplicate(false)
			for ci in job.chunks:
				ship_owner._visible_holes[ci] = true
			var ready_sec_tris: Variant = ready.get("sec_tris") if ready != null else null
			var ready_tri: Variant = ready.get("tri") if ready != null else null
			if ready_sec_tris is Dictionary and not (ready_sec_tris as Dictionary).is_empty():
				ship_owner.apply_cut_sec_tris(g, int(job.mask), ready_sec_tris as Dictionary)
			elif ready_tri is TriangleMesh:
				ship_owner.hull_tri = ready_tri
				ship_owner._hull_sec_tris.clear()
				ship_owner._hull_tri_ver += 1
			elif j_stage >= 2 and not OS.has_feature("web"):
				ship_owner.hull_tri = mesh.generate_triangle_mesh()
				ship_owner._hull_sec_tris.clear()
				ship_owner._hull_tri_ver += 1
			# Always enqueue a low-priority background Stage-2 upgrade (throttled to
			# MAX_ACTIVE_STAGE2_WORKERS=1 for non-hero ships and distance-sorted) so
			# idle worker capacity finishes distant ships before the camera cuts to them!
			if j_stage == 1 and not OS.has_feature("web") and not (ship_owner._lod_mm_active and Game != null and Game.squadrons >= 120):
				var has_newer := false
				for pj: Dictionary in _inst_frac_jobs:
					if pj.owner == owner_raw and int(pj.rev) >= int(job.rev):
						has_newer = true
						break
				if not has_newer:
					var s2_job := {
						"def": job.def, "g": g, "livery": job.livery, "mask": job.mask,
						"chunks": job.chunks, "excl": job.excl,
						"hull_mi": hull_mi, "tear_mi": job.tear_mi, "owner": owner_raw,
						"rev": job.rev, "darken": job.darken,
						"stage": 2, "detail": 1.0, "skin_only": false, "upgrade": true,
						"want_tri": true, "want_armor": false, "web": null, "task": -1,
						"out": {"ready": null, "armor": null}, "cancel": [false],
						"sec_surf": job.sec_surf, "layout": job.layout,
						"armor_faces": job.armor_faces, "pack": job.pack,
					}
					_inst_frac_jobs.append(s2_job)
					_schedule_inst_workers()
		elif owner_raw is ShipFragment:
			if bool(job.get("want_armor", false)):
				var ready_armor: Variant = job.out.armor
				if ready_armor == null and OS.has_feature("web"):
					ready_armor = armor_mesh_filtered(job.def, int(job.mask), job.excl, job.chunks)
				if ready_armor is TriangleMesh:
					(owner_raw as ShipFragment).apply_clipped_armor(ready_armor)
			if j_stage == 1 and not OS.has_feature("web"):
				var has_newer_f := false
				for pj: Dictionary in _inst_frac_jobs:
					if pj.owner == owner_raw and int(pj.rev) >= int(job.rev):
						has_newer_f = true
						break
				if not has_newer_f:
					var s2_frag := {
						"def": job.def, "g": g, "livery": job.livery, "mask": job.mask,
						"chunks": job.chunks, "excl": job.excl,
						"hull_mi": hull_mi, "tear_mi": job.tear_mi, "owner": owner_raw,
						"rev": job.rev, "darken": job.darken,
						"stage": 2, "detail": 1.0, "skin_only": false, "upgrade": true,
						"want_tri": false, "want_armor": false, "web": null, "task": -1,
						"out": {"ready": null, "armor": null}, "cancel": [false],
						"sec_surf": job.sec_surf, "layout": job.layout,
						"armor_faces": job.armor_faces, "pack": job.pack,
					}
					_inst_frac_jobs.append(s2_frag)
					_schedule_inst_workers()
		var tear_raw: Variant = job.tear_mi
		if is_instance_valid(tear_raw):
			var tear_mi: MeshInstance3D = tear_raw
			var tear_mesh := ArrayMesh.new()
			var edge: bool = ready != null and not ready.tear.is_empty()
			if not edge or not _publish(tear_mesh, job.livery, ready.tear):
				var tear_data: Variant = cut.get("tear")
				var published := false
				if tear_data is Array and not tear_data[0].is_empty() and _can_pack(g.mesh):
					var pt := _pack_surface(tear_data, "")
					if not pt.is_empty():
						published = _publish(tear_mesh, job.livery, [pt])
				if not published:
					_fill_tear_mesh(tear_mesh, cut)
			tear_mi.mesh = tear_mesh
			# Rebase `break_time` only for live, newly opened tears (never background
			# Stage-2 upgrades, darkened/cooled wrecks, or already-cooled seams > 2s old)
			# so worker latency doesn't consume the initial incandescent flash.
			if not bool(job.get("upgrade", false)) and not bool(job.get("darken", false)) and tear_mi.material_override is ShaderMaterial:
				var b_time := -1.0
				if owner_raw is Ship and (owner_raw as Ship).battle != null:
					b_time = float((owner_raw as Ship).battle.time)
				elif owner_raw is ShipFragment and (owner_raw as ShipFragment).get_parent() is Effects:
					var fx_p := (owner_raw as ShipFragment).get_parent() as Effects
					if fx_p.battle != null:
						b_time = float(fx_p.battle.time)
				if b_time >= 0.0:
					var tmat := tear_mi.material_override as ShaderMaterial
					var prev_bt: Variant = tmat.get_shader_parameter(&"break_time")
					if prev_bt is float and b_time - float(prev_bt) >= 0.0 and b_time - float(prev_bt) < 2.0:
						tmat.set_shader_parameter(&"break_time", b_time)
		var post_fx: Effects = null
		if owner_raw is Ship and (owner_raw as Ship).battle != null:
			post_fx = (owner_raw as Ship).battle.effects
		elif owner_raw is ShipFragment and (owner_raw as ShipFragment).get_parent() is Effects:
			post_fx = (owner_raw as ShipFragment).get_parent() as Effects
		if post_fx != null and not post_fx._pending_chunks.is_empty():
			post_fx._drain_pending_chunks(false)
		uploaded += 1
		if uploaded >= 6 or (budget_usec > 0 and Time.get_ticks_usec() - t_start >= budget_usec):
			if need_resched:
				_schedule_inst_workers()
			return true
	if need_resched:
		_schedule_inst_workers()
	return uploaded > 0


## The intact mesh batches triangles by material. Translate each section
## into (first face, face count) pairs in that mesh. _set_surfaces uses
## identity indices at full resolution, including surfaces with fleet LOD.
static func _section_face_ranges(g: Dictionary, livery: String, mask := -1) -> Array[PackedInt32Array]:
	var mesh: ArrayMesh = g.mesh if mask == -1 else g.masks[mask]
	var sections: Array = g.sec_surf
	if mask != -1:
		# Cut geometry is batched in the same order as the intact hull.
		# Include the shared interior as a separate, final range.
		var cut: Variant = g.frac.get(mask)
		if not cut is Dictionary:
			cut = g.frac.get(mesh.get_meta(&"carried_mask", 0), {})
		sections = []
		for i in g.sec_surf.size():
			sections.append(cut.get("skin", {}).get(i, g.sec_surf[i]) if mask & (1 << i) else {})
		sections.append(cut.get("extra", {}))
	var sizes := {}
	var pieces := []
	for section: Dictionary in sections:
		var spans := []
		for key: String in section:
			var bucket: String = _merge_bucket(livery, key)[0]
			var chunk: Variant = section[key]
			var count: int = (chunk.surface.vertex_count if chunk is CarriedSurface else chunk[0].size()) / 3
			var start: int = sizes.get(bucket, 0)
			sizes[bucket] = start + count
			if count > 0:
				spans.append([bucket, start, count])
		pieces.append(spans)
	var first := 0
	var surface := 0
	for bucket: String in sizes:
		var count: int = sizes[bucket]
		if count == 0:
			continue
		if surface >= mesh.get_surface_count() or mesh.surface_get_array_len(surface) != 3 * count:
			return []
		sizes[bucket] = first
		first += count
		surface += 1
	if surface != mesh.get_surface_count():
		return []
	var result: Array[PackedInt32Array] = []
	for spans: Array in pieces:
		var ranges := PackedInt32Array()
		for span: Array in spans:
			ranges.append(sizes[span[0]] + span[1])
			ranges.append(span[2])
		result.append(ranges)
	return result


## In each surface the triangles of a given section are contiguous.
## The temporary skin at a break can reuse the intact mesh on the GPU
## without drawing a neighbouring section or rebuilding a mesh on impact.
static func section_vertices(mesh: ArrayMesh, ranges: PackedInt32Array) -> Array[Vector2i]:
	var bounds: Array[Vector2i] = []
	var start := 0
	for i in mesh.get_surface_count():
		var count := mesh.surface_get_array_len(i)
		var low := count
		var high := 0
		for j in range(0, ranges.size(), 2):
			var first := 3 * ranges[j] - start
			if first >= 0 and first < count:
				low = mini(low, first)
				high = maxi(high, first + 3 * ranges[j + 1])
		bounds.append(Vector2i(low, high) if high > 0 else Vector2i.ZERO)
		start += count
	return bounds


## Web has no background worker. Reuse the exact leaf data but sort the
## surviving faces in section order, just like a fresh collision tree.
static func _retained_tri(g: Dictionary, livery: String, mask: int) -> TriangleMesh:
	var src: TriangleMesh = g.tris.get((1 << g.sec_surf.size()) - 1)
	if src == null or not src.has_method(&"subset_faces"):
		return null
	if not g.has("face_ranges"):
		g.face_ranges = _section_face_ranges(g, livery)
	var ranges := PackedInt32Array()
	for i in g.face_ranges.size():
		if mask & (1 << i):
			ranges.append_array(g.face_ranges[i])
	if ranges.is_empty():
		return null
	return src.call(&"subset_faces", ranges)


## Triangle BVH of section_mesh(def, mask). The first call starts building it
## on a worker thread; until a call with `wait` (which blocks until it is
## done) collects it, calls return null. Never "whenever the thread happens
## to finish": that would make battles play out differently run to run.
static func section_tri(def: Dictionary, mask: int, wait := false) -> TriangleMesh:
	var g := get_geometry(def)
	if OS.has_feature("web"):
		var full_mask: int = (1 << g.sec_surf.size()) - 1
		if mask == full_mask:
			return triangle_mesh(def)
		# Single-threaded Web cannot spend 15-125 ms building a visual BVH mid-battle;
		# the exact surviving plating BVH builds in ~0.1 ms with zero detached sections.
		var am := armor_mesh(def, mask)
		g.tris[mask] = am
		return am
	var t: Variant = g.tris.get(mask)
	if t is TriangleMesh:
		return t
	if t == null:
		# Reserve both keys before dispatch. The worker may publish the
		# mesh before add_task returns, so the dictionary must not resize.
		var job := {"tri": null, "task": -1}
		var sec_surf: Array = g.sec_surf
		job["task"] = WorkerThreadPool.add_task(func() -> void:
			var faces := PackedVector3Array()
			for si in sec_surf.size():
				if mask & (1 << si) != 0:
					for key in sec_surf[si]:
						faces.append_array(sec_surf[si][key][0])
			var tm := TriangleMesh.new()
			tm.create_from_faces(faces)
			job.tri = tm, false, "section bvh")   # low priority: never starve per-tick high-priority ShipAI group tasks
		g.tris[mask] = job
		t = job
	if wait:
		WorkerThreadPool.wait_for_task_completion(t.task)
		g.tris[mask] = t.tri
		return t.tri
	return null


## Non-blocking poll for a worker-built section BVH: returns the TriangleMesh
## as soon as the worker finishes without ever stalling the main thread.
static func section_tri_ready(def: Dictionary, mask: int) -> TriangleMesh:
	var g := get_geometry(def)
	var t: Variant = g.tris.get(mask)
	if t is TriangleMesh:
		return t
	if OS.has_feature("web"):
		return section_tri(def, mask, false)
	if t is Dictionary and WorkerThreadPool.is_task_completed(t.task):
		WorkerThreadPool.wait_for_task_completion(t.task)
		g.tris[mask] = t.tri
		return t.tri
	return null


## Releases dynamic render-cache resources and drains any pending WorkerThreadPool
## section_tri jobs before engine shutdown so static refs never outlive
## RenderingServer or WorkerThreadPool.
static func clear_render_cache() -> void:
	for job: Array in _frac_jobs:
		if job.size() > 10 and job[10] is Array and not (job[10] as Array).is_empty():
			(job[10] as Array)[0] = true
	for job: Dictionary in _inst_frac_jobs:
		if job.has("cancel"):
			(job.cancel as Array)[0] = true
	for job: Array in _frac_jobs:
		if job[4] >= 0:
			WorkerThreadPool.wait_for_task_completion(job[4])
		# Provisional meshes include folds from this particular break
		# sequence. A new battle may reach the same mask another way.
		job[0].frac.erase(job[2])
		job[0].masks.erase(job[2])
		job[0].tears.erase(job[2])
		job[0].unpowered.erase(job[2])
	_frac_jobs.clear()
	for aj: Dictionary in _extract_queue:
		aj.fn = Callable()
		var etid: int = int(aj.get("task", -1))
		if etid >= 0:
			WorkerThreadPool.wait_for_task_completion(etid)
		aj.task = -1
	_extract_queue.clear()
	for job: Dictionary in _inst_frac_jobs:
		if int(job.task) >= 0:
			WorkerThreadPool.wait_for_task_completion(int(job.task))
	_inst_frac_jobs.clear()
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


## Keep the four armor finishes in one draw. Their alpha values step down
## from one in eighths. Reflecting about 0.5 marks hardware above the plate.
## Both the cutaway and freshly torn sections copy these colors verbatim.
static func _merge_bucket(livery: String, key: String) -> Array:
	var info: Dictionary = ShipDefs.LIVERIES[livery]
	if key.begins_with("cover_"):
		var painted := _merge_bucket(livery, key.trim_prefix("cover_"))
		return [painted[0], Color(painted[1], 1.0 - painted[1].a)]
	match key:
		"engine":
			return ["engine", Color(0.21, 0.22, 0.24)]
		"oxide":
			return ["engine", Color(0.33, 0.275, 0.218)]
		"scorched":
			return ["engine", Color(0.106, 0.099, 0.108)]
		"hull":
			return ["_hull_panel", info.hull]
		"hull2":
			return ["_hull_panel", Color(info.hull2, 0.875)]
		"hull3":
			return ["_hull_panel", Color(info.hull.lightened(info.trim), 0.75)]
		"accent":
			return ["_hull_panel", Color(info.accent, 0.625)]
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


## Ultra-fast (~1-5 ms) zero-subdivision centroid trim for cold joint breaks
## while the full WorkerThreadPool HullFracture runs asynchronously.
static func _fast_mask_skin(def: Dictionary, sec_surf: Array, lay: Dictionary,
		mask: int, previous: int, carried: Dictionary) -> Dictionary:
	var skin: Dictionary = carried.get("skin", {}).duplicate() if not carried.is_empty() else {}
	var by_sec := {}
	for ji in HullFracture.torn_joints(lay, mask):
		var jd: Dictionary = lay.joints[ji]
		var pair := (1 << int(jd.a)) | (1 << int(jd.b))
		if previous > 0 and (pair & previous) != pair:
			continue
		var side: int = jd.a if (mask & (1 << jd.a)) != 0 else jd.b
		if not by_sec.has(side):
			by_sec[side] = []
		by_sec[side].append(HullFracture.visual_cut(def, lay, jd, ji, side, 0.75))
	var livery: String = def.livery
	for si: int in by_sec:
		var cuts: Array = by_sec[si]
		var ncuts := cuts.size()
		var c_x0 := PackedFloat32Array(); c_x0.resize(ncuts)
		var c_x1 := PackedFloat32Array(); c_x1.resize(ncuts)
		var c_y0 := PackedFloat32Array(); c_y0.resize(ncuts)
		var c_y1 := PackedFloat32Array(); c_y1.resize(ncuts)
		var c_z0 := PackedFloat32Array(); c_z0.resize(ncuts)
		var c_z1 := PackedFloat32Array(); c_z1.resize(ncuts)
		var c_tr := PackedByteArray(); c_tr.resize(ncuts)
		var c_cz := PackedFloat32Array(); c_cz.resize(ncuts)
		var c_nz := PackedFloat32Array(); c_nz.resize(ncuts)
		var c_lim := PackedFloat32Array(); c_lim.resize(ncuts)
		var c_keep := PackedFloat32Array(); c_keep.resize(ncuts)
		for ci in ncuts:
			var cut: Dictionary = cuts[ci]
			var cb: AABB = cut.box
			c_x0[ci] = cb.position.x; c_x1[ci] = cb.end.x
			c_y0[ci] = cb.position.y; c_y1[ci] = cb.end.y
			c_z0[ci] = cb.position.z; c_z1[ci] = cb.end.z
			if cut.transverse:
				c_tr[ci] = 1
				c_cz[ci] = (cut.c as Vector3).z
				c_nz[ci] = (cut.n as Vector3).z
				c_lim[ci] = c_cz[ci] * c_nz[ci] - (float(cut.d0) - 0.59 * float(cut.amp))
				c_keep[ci] = c_cz[ci] * c_nz[ci] - (float(cut.d0) + 1.15 * float(cut.amp))
		var src_dict: Dictionary = skin[si] if skin.has(si) else sec_surf[si]
		var dst_sec := {}
		for key: String in src_dict:
			var src: Array = src_dict[key]
			var verts: PackedVector3Array = src[0]
			var norms: PackedVector3Array = src[1]
			var has_c: bool = src.size() >= 3 and src[2] is PackedColorArray and not (src[2] as PackedColorArray).is_empty()
			var cols: PackedColorArray = src[2] if has_c else PackedColorArray()
			var src_uv := PackedVector2Array()
			if _merge_bucket(livery, key)[0] in ["_hull_panel", "metal"]:
				if src.size() > 2 and src[2] is PackedVector2Array and (src[2] as PackedVector2Array).size() == verts.size():
					src_uv = src[2]
				elif src.size() > 3 and src[3] is PackedVector2Array and (src[3] as PackedVector2Array).size() == verts.size():
					src_uv = src[3]
			var has_uv := not src_uv.is_empty()
			var base: Color = _merge_bucket(livery, key)[1]
			var ov := PackedVector3Array()
			var on := PackedVector3Array()
			var oc := PackedColorArray()
			var ouv := PackedVector2Array()
			var ntri := verts.size() / 3
			var run := -1
			for t in ntri:
				var a := verts[t * 3]
				var b := verts[t * 3 + 1]
				var c := verts[t * 3 + 2]
				var mid := (a + b + c) * (1.0 / 3.0)
				var kill := false
				for ci in ncuts:
					if c_tr[ci] != 0:
						var zn := mid.z * c_nz[ci]
						if zn >= c_lim[ci]:
							kill = true
							break
						if zn > c_keep[ci]:
							if HullFracture._field(cuts[ci], mid) >= 0.0:
								kill = true
								break
					elif mid.x >= c_x0[ci] and mid.x <= c_x1[ci] and mid.y >= c_y0[ci] and mid.y <= c_y1[ci] and mid.z >= c_z0[ci] and mid.z <= c_z1[ci]:
						if HullFracture._field(cuts[ci], mid) >= 0.0:
							kill = true
							break
				if kill:
					if run >= 0:
						ov.append_array(verts.slice(run * 3, t * 3))
						on.append_array(norms.slice(run * 3, t * 3))
						if has_c:
							oc.append_array(cols.slice(run * 3, t * 3))
						else:
							var add := PackedColorArray(); add.resize((t - run) * 3); add.fill(base); oc.append_array(add)
						if has_uv:
							ouv.append_array(src_uv.slice(run * 3, t * 3))
						run = -1
				elif run < 0:
					run = t
			if run >= 0:
				ov.append_array(verts.slice(run * 3, ntri * 3))
				on.append_array(norms.slice(run * 3, ntri * 3))
				if has_c:
					oc.append_array(cols.slice(run * 3, ntri * 3))
				else:
					var add := PackedColorArray(); add.resize((ntri - run) * 3); add.fill(base); oc.append_array(add)
				if has_uv:
					ouv.append_array(src_uv.slice(run * 3, ntri * 3))
			dst_sec[key] = [ov, on, oc, ouv] if has_uv else [ov, on, oc]
		skin[si] = dst_sec
	return skin


static func _mask_mesh(g: Dictionary, def: Dictionary, mask: int, previous: int, fast_cut := true) -> ArrayMesh:
	if g.masks.has(mask):
		return g.masks[mask]
	var mesh := ArrayMesh.new()
	var frac: Variant = g.frac.get(mask)
	var native := _can_pack(g.mesh)
	if frac is bool and frac:
		var carried := _surviving_cut(g, mask, previous)
		var sheet := HullFracture.first_folds(def, g.sec_surf, g.struct, mask, previous)
		if fast_cut and fracture_enabled():
			var fast_skin := _fast_mask_skin(def, g.sec_surf, g.struct, mask, previous, carried)
			frac = {"skin": fast_skin, "extra": carried.get("extra", {})}
		else:
			frac = carried
		if not carried.is_empty():
			mesh.set_meta(&"carried_mask", previous)
		if not g.tears.has(mask):
			g.tears[mask] = ArrayMesh.new()
		var mesh_edge: ArrayMesh = g.tears[mask]
		var has_carried_tear: bool = not carried.is_empty() and carried.has("tear")
		var reuse: bool = native and sheet[0].is_empty() and has_carried_tear and carried.tear is CarriedSurface
		if not reuse or not _publish(mesh_edge, def.livery, [carried.tear.surface]):
			if has_carried_tear:
				var old: Array = carried.tear.unpack() if carried.tear is CarriedSurface else carried.tear
				for i in sheet.size():
					sheet[i].append_array(old[i])
			var edge := _pack_surface(sheet, "") if native and not sheet[0].is_empty() else {}
			if edge.is_empty() or not _publish(mesh_edge, def.livery, [edge]):
				_fill_tear_mesh(mesh_edge, {"tear": sheet})
	# A sudden failure can beat the worker. Show the correct surviving
	# geometry on this tick, using the same packing as the final cut.
	var merged := _merged(g.sec_surf, def.livery, mask, frac if frac is Dictionary else {})
	var packed := _pack_surfaces(merged) if native else []
	if packed.is_empty() or not _publish(mesh, def.livery, packed):
		_set_surfaces(mesh, def.livery, merged)
	g.masks[mask] = mesh
	return mesh


## Interiors and curled edges are batched across all torn sections. Carry
## them over only when every old cut is on a section that is still aboard.
static func _surviving_cut(g: Dictionary, mask: int, previous: int) -> Dictionary:
	var old: Variant = g.frac.get(previous)
	if not old is Dictionary or (mask & previous) != mask:
		return {}
	for ji in HullFracture.torn_joints(g.struct, previous):
		var joint: Dictionary = g.struct.joints[ji]
		if mask & ((1 << joint.a) | (1 << joint.b)) == 0:
			return {}
	return old


## The surfaces of the sections in `mask` (per section `sec_surf`), torn
## open as HullFracture result `frac` has them if given: bucket key ->
## [verts, normals, colours or null, optional edge profiles]. A previous
## cut may supply the interior as a CarriedSurface on the main thread.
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
		if extra[key] is CarriedSurface:
			merged[key] = extra[key]
		else:
			_merge_chunk(merged, livery, key, extra[key])
	return merged


## The armor is an unindexed triangle list. Match opposite half-edges by
## position and measure the change of slope across each convex fold. An
## interior diagonal, an open cut or a smooth tube needs no bevel.
static func _edge_profile(points: PackedVector3Array, normals: PackedVector3Array,
		hardware := false, ceramic := false) -> PackedVector2Array:
	var uv := PackedVector2Array()
	if OS.has_feature("single") and ClassDB.class_exists(&"FleetBroadphase") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"edge_profile") and OS.get_environment("FLIP_NO_NATIVE") != "1":
		var native: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"edge_profile", points, normals, int(hardware))
		if native is PackedVector2Array and native.size() == points.size():
			uv = native
	if uv.size() != points.size():
		uv = _edge_uv(points, normals, hardware)
	if hardware:
		_finish.stamp_fasteners(uv, points, normals)
	elif ceramic:
		_finish.stamp_ceramic(uv, points, normals)
	return uv


static func _edge_uv(points: PackedVector3Array, normals: PackedVector3Array, hardware: bool) -> PackedVector2Array:
	var vertices: Dictionary[Vector3, int] = {}
	var waiting: Dictionary[int, int] = {}
	var folds := PackedInt32Array()
	folds.resize(points.size() / 3)
	for i in range(0, points.size(), 3):
		if normals[i] != normals[i + 1] or normals[i] != normals[i + 2]:
			continue
		# Tiny fasteners have their own radial profile. Avoid entering
		# their fans into the adjacency table for the surrounding rails.
		if hardware and points[i].distance_squared_to(points[i + 1]) < 0.01 and points[i].distance_squared_to(points[i + 2]) < 0.01:
			continue
		var a: int = vertices.get_or_add(points[i], vertices.size())
		var b: int = vertices.get_or_add(points[i + 1], vertices.size())
		var c: int = vertices.get_or_add(points[i + 2], vertices.size())
		for k in 3:
			var j: int = waiting.get((c << 32) | b, -1)
			if j < 0:
				waiting[(b << 32) | c] = i + k
			else:
				waiting.erase((c << 32) | b)
				var cosine := normals[i].dot(normals[j])
				if cosine < 0.986 and cosine > -0.84 and (points[j] - points[i + k]).dot(normals[i]) < -0.0001:
					# tan(half dihedral angle), quantized to four bits.
					var slope := mini(15, roundi(15.0 * sqrt((1.0 - cosine) / (1.0 + cosine))))
					folds[i / 3] |= slope << (k * 4)
					folds[j / 3] |= slope << ((j % 3) * 4)
			var next := a
			a = b
			b = c
			c = next
	var uv := PackedVector2Array()
	uv.resize(points.size())
	for t in folds.size():
		if folds[t] == 0:
			continue
		var i := t * 3
		var ab := points[i + 1] - points[i]
		var ac := points[i + 2] - points[i]
		var area := ab.cross(ac).length()
		# UV.y in [-1,1] on metal is reserved for radial fastener
		# coordinates. Offset the fold code on all three vertices.
		if hardware:
			folds[t] += 2
		# A vertex's altitude interpolates to zero at its opposite edge.
		uv[i] = Vector2(area / maxf((ac - ab).length(), 0.00001), folds[t])
		uv[i + 1] = Vector2(area / maxf(ac.length(), 0.00001), folds[t])
		uv[i + 2] = Vector2(area / maxf(ab.length(), 0.00001), folds[t])
	return uv


static func _mark_detail(surface: Array, first: int, end: int) -> void:
	if end <= first:
		return
	if surface.size() == 2:
		surface.append([])
	var spans: Array = surface[2]
	if not spans.is_empty() and spans[-1].y == first:
		spans[-1].y = end
	else:
		spans.append(Vector2i(first, end))


## Store only the ranges to omit, in the same order as _merged.
## The renderer picks it from projected size, so even a long lens at a
## great distance can show the full ship. Contact queries and the visibility
## baker always get the original triangles. Torn sections use full detail.
static func _fleet_spans(sections: Array, livery: String) -> Dictionary:
	var spans := {}
	var counts := {}
	for section: Dictionary in sections:
		for key: String in section:
			var src: Array = section[key]
			var bucket: String = _merge_bucket(livery, key)[0]
			var first: int = counts.get(bucket, 0)
			counts[bucket] = first + src[0].size()
			if src.size() > 2:
				for span: Vector2i in src[2]:
					spans.get_or_add(bucket, []).append(span + Vector2i(first, first))
	return spans


static func _fleet_indices(spans: Dictionary, merged: Dictionary) -> Dictionary:
	var result := {}
	for bucket: String in spans:
		var total: int = merged[bucket][0].size()
		var distant := PackedInt32Array()
		var at := 0
		for span: Vector2i in spans[bucket]:
			if span.x > at:
				distant.append_array(PackedInt32Array(range(at, span.x)))
			at = span.y
		if at < total:
			distant.append_array(PackedInt32Array(range(at, total)))
		if not distant.is_empty() and distant.size() < total * 0.85:
			result[bucket] = distant
	return result


static func _surface_uv(part: Array, key: String) -> PackedVector2Array:
	if key == "windows":
		return _window_uv(part[0], part[1])
	if key in ["_hull_panel", "metal"]:
		return part[3]
	return PackedVector2Array()


static func _set_surfaces(mesh: ArrayMesh, livery: String, merged: Dictionary,
		fleet := {}, threshold := 0.0) -> void:
	mesh.clear_surfaces()
	for bkey_v in merged:
		var bkey: String = bkey_v
		var dst: Array = merged[bkey].unpack() if merged[bkey] is CarriedSurface else merged[bkey]
		if (dst[0] as PackedVector3Array).is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = dst[0]
		arrays[Mesh.ARRAY_NORMAL] = dst[1]
		if dst[2] != null:
			arrays[Mesh.ARRAY_COLOR] = dst[2]
		var uv := _surface_uv(dst, bkey)
		if not uv.is_empty():
			arrays[Mesh.ARRAY_TEX_UV] = uv
		var lods := {}
		if fleet.has(bkey):
			arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(range(dst[0].size()))
			lods[threshold] = fleet[bkey]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(livery, bkey))


## Adds surface arrays `src` ([verts, normals, optional colours or profile])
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
		if bkey in ["_hull_panel", "metal"]:
			merged[bkey].append(PackedVector2Array())
	var dst: Array = merged[bkey]
	var dv: PackedVector3Array = dst[0]   # (typed locals share the array; `as` would copy it)
	var dn: PackedVector3Array = dst[1]
	dv.append_array(verts)
	dn.append_array(norms)
	if bkey in ["_hull_panel", "metal"]:
		# Original surfaces already have a profile. Match new topology on
		# the cut sections only, as part of the existing fracture job.
		var uv: PackedVector2Array = dst[3]
		if src.size() > 2 and src[2] is PackedVector2Array and (src[2] as PackedVector2Array).size() == verts.size():
			uv.append_array(src[2])
		elif src.size() > 3 and src[3] is PackedVector2Array and (src[3] as PackedVector2Array).size() == verts.size():
			uv.append_array(src[3])
		else:
			var profile := _edge_profile(verts, norms, bkey == "metal", key == "hull2")
			# A cut has colors in slot two. Keep its own edge profile in
			# slot three so a later failure can carry that cut forward
			# without repeating edge matching during the physics tick.
			if src.size() == 3 and src[2] is PackedColorArray:
				src.append(profile)
			uv.append_array(profile)
	if not use_vc:
		return
	var vc: PackedColorArray = dst[2]
	if src.size() > 2 and src[2] is PackedColorArray and src[2].size() == verts.size():
		vc.append_array(src[2])
	else:
		var add := PackedColorArray()
		add.resize(verts.size())
		add.fill(mb[1])
		vc.append_array(add)


static func _fill_tear_mesh(mesh: ArrayMesh, res: Dictionary) -> void:
	mesh.clear_surfaces()
	var t: Array = res.tear.unpack() if res.tear is CarriedSurface else res.tear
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


## Deterministic class-level partition of exterior hull into individually
## detachable HullChunks: reserves primary plating coverage for EVERY collidable
## section FIRST (snapped to real `armor_faces` surface triangles so tapered or
## thin hulls never emit empty chunks), then allocates remaining IDs (<= 248)
## to appendages and applique armor.
static func _build_chunks(def: Dictionary, lay: Dictionary, armor_faces: Array) -> void:
	var chunks: Array = []
	var section_chunks: Array = []
	for si in lay.sections.size():
		section_chunks.append(PackedInt32Array())
	var box_appendage := PackedInt32Array()
	box_appendage.resize(lay.boxes.size())
	box_appendage.fill(-1)
	var pitch := HullFracture.deck_pitch(float(def.length))
	var n_sec: int = maxi(lay.sections.size(), 1)
	var max_bays := clampi(int(128 / (n_sec * 4)), 1, 4)
	var bay_len := clampf(pitch * 2.5, maxf(5.0, float(def.length) * 0.07), maxf(24.0, float(def.length) * 0.18))
	var min_app_size := maxf(2.0, float(def.length) * 0.026)
	# Track which lay.boxes belong to each part and pre-identify collidable appendages.
	var part_box_start := PackedInt32Array()
	var part_box_count := PackedInt32Array()
	var bi_cur := 0
	for pi in def.parts.size():
		var part: Dictionary = def.parts[pi]
		part_box_start.append(bi_cur)
		if part.collide:
			var cnt := _loft_boxes(part).size()
			part_box_count.append(cnt)
			bi_cur += cnt
		else:
			part_box_count.append(0)
	var pending_parts: Array = []
	var app_box_reserved := PackedByteArray()
	app_box_reserved.resize(lay.boxes.size())
	for pi in def.parts.size():
		var part: Dictionary = def.parts[pi]
		if part.has("stencil") or part.mat == "windows":
			continue
		if part.mat == "engine" and part.get("hollow", false) and int(part.round) > 0:
			continue
		var pboxes := _loft_boxes(part)
		if pboxes.is_empty():
			continue
		var bb := pboxes[0]
		for k in range(1, pboxes.size()):
			bb = bb.merge(pboxes[k])
		var si: int = lay.part_section[pi]
		var sec_bb: AABB = lay.sec_boxes[si] if lay.sec_has[si] else bb
		var sec_vol: float = maxf(float(lay.volume[si]), 1.0)
		var kind := -1
		if part.has("fin_pitch") or part.has("radiator") or part.has("saddle"):
			kind = CHUNK_APPENDAGE
		elif not part.collide and part.mat in ["hull", "hull2", "hull3", "accent", "alien", "alien2", "metal", "engine"]:
			if bb.size.length() >= min_app_size:
				var protrudes := not sec_bb.grow(0.45).encloses(bb)
				kind = CHUNK_APPENDAGE if protrudes else CHUNK_APPLIQUE
		elif part.collide and bb.get_volume() < sec_vol * 0.14 and pboxes.size() <= 3:
			var off := (bb.get_center() - sec_bb.get_center()).abs()
			if (off.x > sec_bb.size.x * 0.28 or off.y > sec_bb.size.y * 0.28) and bb.size.length() >= min_app_size:
				var has_vital := false
				for md in def.modules:
					if md.type in ["reactor", "drive", "cic"] and bb.has_point(md.center):
						has_vital = true
						break
				if not has_vital:
					kind = CHUNK_APPENDAGE
					for k in part_box_count[pi]:
						var bi := part_box_start[pi] + k
						if bi < app_box_reserved.size():
							app_box_reserved[bi] = 1
		if kind >= 0:
			pending_parts.append({"pi": pi, "si": si, "kind": kind, "bb": bb, "collide": bool(part.collide), "vol": bb.size.length()})
	# Step 1 FIRST: Primary CHUNK_PLATING across EVERY collidable section,
	# snapped to actual `armor_faces[si]` triangles so zero empty chunks are created.
	for si in lay.sections.size():
		if lay.sec_has[si] == 0:
			continue
		var sec_boxes: Array[AABB] = []
		for bi in lay.boxes.size():
			if lay.box_section[bi] == si and app_box_reserved[bi] == 0:
				sec_boxes.append(lay.boxes[bi])
		if sec_boxes.is_empty():
			for bi in lay.boxes.size():
				if lay.box_section[bi] == si:
					sec_boxes.append(lay.boxes[bi])
		if sec_boxes.is_empty():
			continue
		var sb := sec_boxes[0]
		for k in range(1, sec_boxes.size()):
			sb = sb.merge(sec_boxes[k])
		var hab := HullFracture.habitable(def, lay, si)
		var afaces: PackedVector3Array = armor_faces[si] if si < armor_faces.size() else PackedVector3Array()
		var nz := clampi(int(round(sb.size.z / bay_len)), 1, max_bays)
		var dz := sb.size.z / float(nz)
		var flank_normals: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]
		var made_for_sec := 0
		for iz in nz:
			var z0 := sb.position.z + float(iz) * dz
			var z1 := z0 + dz
			var bay_bb := AABB()
			var has_bay := false
			for b in sec_boxes:
				if b.end.z <= z0 + 0.05 or b.position.z >= z1 - 0.05:
					continue
				var cz0 := maxf(b.position.z, z0)
				var cz1 := minf(b.end.z, z1)
				var clipped := AABB(Vector3(b.position.x, b.position.y, cz0), Vector3(b.size.x, b.size.y, maxf(cz1 - cz0, 0.1)))
				bay_bb = clipped if not has_bay else bay_bb.merge(clipped)
				has_bay = true
			if not has_bay:
				continue
			for n in flank_normals:
				if chunks.size() >= 148:
					break
				var is_x := absf(n.x) > 0.5
				var u := Vector3.UP if is_x else Vector3.RIGHT
				var v := Vector3.BACK
				# Snap face position & extents directly to the OUTERMOST visible armor tier
				# facing `n` in this Z bay (never averaging down into recessed bays on stepped capital hulls).
				var cand_tris: Array = []
				var surf_n_max := -INF
				for ti in range(0, afaces.size(), 3):
					var a := afaces[ti]
					var b_v := afaces[ti + 1]
					var c_v := afaces[ti + 2]
					var mid := (a + b_v + c_v) / 3.0
					if mid.z < z0 - 0.35 or mid.z > z1 + 0.35:
						continue
					var cross_v := (c_v - a).cross(b_v - a)
					var ar2 := cross_v.length()
					if ar2 < 1e-4:
						continue
					var tn := cross_v / ar2
					if tn.dot(n) < 0.28:
						continue
					var tri_n_mid := mid.dot(n)
					surf_n_max = maxf(surf_n_max, tri_n_mid)
					cand_tris.append([a, b_v, c_v, tri_n_mid, ar2])
				if cand_tris.is_empty():
					continue
				var thick := bay_bb.size.x if is_x else bay_bb.size.y
				var tier_band := maxf(thick * 0.16, 2.5)
				var surf_n_sum := 0.0
				var surf_w := 0.0
				var u_lo := INF
				var u_hi := -INF
				var v_lo := INF
				var v_hi := -INF
				var hit_tris := 0
				for ct: Array in cand_tris:
					if float(ct[3]) < surf_n_max - tier_band:
						continue
					var a: Vector3 = ct[0]
					var b_v: Vector3 = ct[1]
					var c_v: Vector3 = ct[2]
					var ar2: float = ct[4]
					hit_tris += 1
					surf_n_sum += float(ct[3]) * ar2
					surf_w += ar2
					for pt: Vector3 in [a, b_v, c_v]:
						var pu := pt.dot(u)
						var pv := clampf(pt.dot(v), z0, z1)
						u_lo = minf(u_lo, pu)
						u_hi = maxf(u_hi, pu)
						v_lo = minf(v_lo, pv)
						v_hi = maxf(v_hi, pv)
				if hit_tris == 0 or surf_w < 0.25:
					continue
				var width := maxf(u_hi - u_lo, 0.8)
				var span_z := maxf(v_hi - v_lo, 0.8)
				if width < 0.7 or span_z < 0.7 or thick < 0.45:
					continue
				var hu := width * 0.48
				var hv := span_z * 0.49
				var depth := clampf(minf(thick * 0.34, maxf(0.85, minf(hu, hv) * 0.42)), 0.40, 6.5)
				var face_n := surf_n_sum / surf_w
				var fc := u * ((u_lo + u_hi) * 0.5) + v * ((v_lo + v_hi) * 0.5) + n * face_n
				var ext := (u.abs() * hu + v.abs() * hv)
				var out_pad := maxf(surf_n_max - face_n + 0.65, 0.65)
				var a_lo := fc - ext - (n.abs() * (depth if (n.x + n.y) > 0.0 else out_pad))
				var a_hi := fc + ext + (n.abs() * (out_pad if (n.x + n.y) > 0.0 else depth))
				var slab := AABB(a_lo.min(a_hi), (a_hi - a_lo).abs().max(Vector3.ONE * 0.25))
				var cid := chunks.size()
				var area := 4.0 * hu * hv
				chunks.append({
					"id": cid, "section": si, "kind": CHUNK_PLATING, "aabb": slab,
					"center": fc, "normal": n, "u": u, "v": v, "hu": hu, "hv": hv,
					"depth": depth, "area": area, "root_area": area,
					"hab": hab, "seed": hash([def.id, "pl", cid]),
					"neighbors": PackedInt32Array(), "joint_weights": {},
					"appendage_boxes": [] as Array[AABB],
				})
				section_chunks[si].append(cid)
				made_for_sec += 1
		# Guarantee every collidable section has at least one real plating chunk.
		if made_for_sec == 0 and not afaces.is_empty():
			var mid_s := Vector3.ZERO
			var n_s := Vector3.ZERO
			var w_s := 0.0
			for ti in range(0, afaces.size(), 3):
				var a := afaces[ti]
				var b_v := afaces[ti + 1]
				var c_v := afaces[ti + 2]
				var cr := (c_v - a).cross(b_v - a)
				var ar := cr.length()
				if ar > 1e-4:
					mid_s += ((a + b_v + c_v) / 3.0) * ar
					n_s += cr
					w_s += ar
			if w_s > 0.0:
				var fc := mid_s / w_s
				var n := n_s.normalized() if n_s.length_squared() > 1e-4 else Vector3.RIGHT
				var u := n.cross(Vector3.BACK)
				if u.length_squared() < 0.1:
					u = n.cross(Vector3.UP)
				u = u.normalized()
				var v := n.cross(u).normalized()
				var hu := maxf(sb.size.length() * 0.24, 0.8)
				var hv := hu
				var cid := chunks.size()
				chunks.append({
					"id": cid, "section": si, "kind": CHUNK_PLATING, "aabb": sb,
					"center": fc, "normal": n, "u": u, "v": v, "hu": hu, "hv": hv,
					"depth": clampf(sb.size.length() * 0.18, 0.45, 5.0),
					"area": 4.0 * hu * hv, "root_area": 4.0 * hu * hv,
					"hab": hab, "seed": hash([def.id, "pl", cid]),
					"neighbors": PackedInt32Array(), "joint_weights": {},
					"appendage_boxes": [] as Array[AABB],
				})
				section_chunks[si].append(cid)
	# Step 1B: Volumetric CHUNK_STRUCTURE internal hull/frame/keel blocks tiling
	# EVERY collidable section symmetrically (and split laterally into port/keel/starboard
	# on wide main hulls) so torpedoes hitting exposed sections carve deep craters
	# through the ship's silhouette and sever connectivity ANYWHERE on the hull.
	var struct_chunks := PackedInt32Array()
	var struct_bay_len := clampf(pitch * 2.6, maxf(5.5, float(def.length) * 0.095), maxf(34.0, float(def.length) * 0.165))
	var max_sbays := clampi(int(44 / maxi(n_sec, 1)), 2, 4)
	# Pre-pass: compute symmetric (nz_s, nx_s) per section and trim uniformly if > 56 blocks
	# so aft/starboard sections and drive pods are never starved by a global cap.
	var sec_plans: Array = []
	var total_plan := 0
	for si in lay.sections.size():
		if lay.sec_has[si] == 0:
			continue
		var sboxes: Array[AABB] = []
		for bi in lay.boxes.size():
			if lay.box_section[bi] == si and app_box_reserved[bi] == 0:
				sboxes.append(lay.boxes[bi])
		if sboxes.is_empty():
			for bi in lay.boxes.size():
				if lay.box_section[bi] == si:
					sboxes.append(lay.boxes[bi])
		if sboxes.is_empty():
			continue
		var sb := sboxes[0]
		for k in range(1, sboxes.size()):
			sb = sb.merge(sboxes[k])
		var sname := String(lay.sections[si].name).to_lower()
		var is_sub := sname.contains("pod") or sname.contains("nacelle") \
			or sname.contains("slab") or sname.contains("pylon")
		var nz_s := clampi(int(round(sb.size.z / struct_bay_len)), 1, max_sbays)
		var nx_s := 1
		if not is_sub:
			if sb.size.x >= 40.0:
				nx_s = 3
			elif sb.size.x >= 26.0:
				nx_s = 2
		elif sb.size.x >= 55.0:
			nx_s = 2
		sec_plans.append({"si": si, "sboxes": sboxes, "sb": sb, "nz": nz_s, "nx": nx_s, "is_sub": is_sub})
		total_plan += nz_s * nx_s
	const MAX_STRUCT_PLAN := 56
	while total_plan > MAX_STRUCT_PLAN:
		var best_pi := -1
		var best_score := 0
		for pi in sec_plans.size():
			var pl: Dictionary = sec_plans[pi]
			var c: int = int(pl.nz) * int(pl.nx)
			if c > best_score and (int(pl.nz) > 1 or int(pl.nx) > 1):
				best_score = c
				best_pi = pi
		if best_pi < 0:
			break
		var pl: Dictionary = sec_plans[best_pi]
		if int(pl.nx) > 1 and (bool(pl.is_sub) or int(pl.nx) >= int(pl.nz)):
			total_plan -= int(pl.nz)
			pl.nx = int(pl.nx) - 1
		elif int(pl.nz) > 1:
			total_plan -= int(pl.nx)
			pl.nz = int(pl.nz) - 1
		else:
			break
	for pl: Dictionary in sec_plans:
		var si: int = int(pl.si)
		var sboxes: Array[AABB] = pl.sboxes
		var sb: AABB = pl.sb
		var nz_s: int = int(pl.nz)
		var nx_s_plan: int = int(pl.nx)
		var hab := HullFracture.habitable(def, lay, si)
		var afaces: PackedVector3Array = armor_faces[si] if si < armor_faces.size() else PackedVector3Array()
		var dz_s := sb.size.z / float(nz_s)
		var made_s := 0
		for iz in nz_s:
			if chunks.size() >= 216:
				break
			var z0 := sb.position.z + float(iz) * dz_s
			var z1 := z0 + dz_s
			var bay_boxes: Array[AABB] = []
			var bay_bb := AABB()
			for b in sboxes:
				if b.end.z <= z0 + 0.05 or b.position.z >= z1 - 0.05:
					continue
				var cz0 := maxf(b.position.z, z0)
				var cz1 := minf(b.end.z, z1)
				var cb := AABB(Vector3(b.position.x, b.position.y, cz0), Vector3(b.size.x, b.size.y, maxf(cz1 - cz0, 0.1)))
				bay_bb = cb if bay_boxes.is_empty() else bay_bb.merge(cb)
				bay_boxes.append(cb)
			if bay_boxes.is_empty():
				continue
			# Subdivide wide capital hulls laterally (port / keel / starboard) so
			# a flank blast bites out one side while the keel/opposite side holds.
			var nx_s := mini(nx_s_plan, 3 if bay_bb.size.x >= 40.0 else (2 if bay_bb.size.x >= 26.0 else 1))
			var dx_s := bay_bb.size.x / float(nx_s)
			for ix in nx_s:
				if chunks.size() >= 216:
					break
				var x0 := bay_bb.position.x + float(ix) * dx_s
				var x1 := x0 + dx_s
				var cell_bb := AABB()
				var has_cell := false
				for cb in bay_boxes:
					if cb.end.x <= x0 + 0.05 or cb.position.x >= x1 - 0.05:
						continue
					var cx0 := maxf(cb.position.x, x0)
					var cx1 := minf(cb.end.x, x1)
					var sub := AABB(Vector3(cx0, cb.position.y, cb.position.z), Vector3(maxf(cx1 - cx0, 0.1), cb.size.y, cb.size.z))
					cell_bb = sub if not has_cell else cell_bb.merge(sub)
					has_cell = true
				if not has_cell or cell_bb.get_volume() < 0.25:
					continue
				# Verify real armor triangles intersect this structural cell so no empty chunk exists.
				var check_bb := cell_bb.grow(0.45)
				var has_tri := false
				for ti in range(0, afaces.size(), 3):
					var mid := (afaces[ti] + afaces[ti + 1] + afaces[ti + 2]) / 3.0
					if check_bb.has_point(mid):
						has_tri = true
						break
				if not has_tri and nx_s > 1:
					continue
				var cen := cell_bb.get_center()
				var hx := maxf(cell_bb.size.x * 0.5, 0.45)
				var hy := maxf(cell_bb.size.y * 0.5, 0.45)
				var hz := maxf(cell_bb.size.z * 0.5, 0.45)
				var rad_n := Vector3(cen.x, cen.y, 0.0)
				var out_n := rad_n.normalized() if rad_n.length_squared() > 0.25 else Vector3.UP
				var u := out_n.cross(Vector3.BACK)
				if u.length_squared() < 0.1:
					u = out_n.cross(Vector3.UP)
				u = u.normalized()
				var v := out_n.cross(u).normalized()
				var cid := chunks.size()
				var is_keel := nx_s == 1 or absf(cen.x) <= bay_bb.size.x * 0.22
				var surf_area := 2.0 * (hx * hy + hy * hz + hx * hz) * 2.0
				chunks.append({
					"id": cid, "section": si, "kind": CHUNK_STRUCTURE, "aabb": cell_bb,
					"center": cen, "normal": out_n, "u": u, "v": v,
					"hu": maxf(hx, hy), "hv": hz, "hx": hx, "hy": hy, "hz": hz,
					"depth": minf(hx, hy) * 1.8, "area": surf_area, "root_area": 4.0 * hx * hy,
					"vol": cell_bb.get_volume(), "is_keel": is_keel,
					"hab": hab, "seed": hash([def.id, "st", cid]),
					"cover_chunks": PackedInt32Array(), "parent_struct": cid,
					"neighbors": PackedInt32Array(), "joint_weights": {},
					"appendage_boxes": [] as Array[AABB],
				})
				section_chunks[si].append(cid)
				struct_chunks.append(cid)
				made_s += 1
		# Guarantee every collidable section has at least one CHUNK_STRUCTURE node.
		if made_s == 0:
			var cen := sb.get_center()
			var hx := maxf(sb.size.x * 0.5, 0.45)
			var hy := maxf(sb.size.y * 0.5, 0.45)
			var hz := maxf(sb.size.z * 0.5, 0.45)
			var cid := chunks.size()
			chunks.append({
				"id": cid, "section": si, "kind": CHUNK_STRUCTURE, "aabb": sb,
				"center": cen, "normal": Vector3.UP, "u": Vector3.RIGHT, "v": Vector3.BACK,
				"hu": maxf(hx, hy), "hv": hz, "hx": hx, "hy": hy, "hz": hz,
				"depth": minf(hx, hy) * 1.8, "area": 4.0 * (hx * hy + hy * hz + hx * hz),
				"root_area": 4.0 * hx * hy, "vol": maxf(sb.get_volume(), 1.0), "is_keel": true,
				"hab": hab, "seed": hash([def.id, "st", cid]),
				"cover_chunks": PackedInt32Array(), "parent_struct": cid,
				"neighbors": PackedInt32Array(), "joint_weights": {},
				"appendage_boxes": [] as Array[AABB],
			})
			section_chunks[si].append(cid)
			struct_chunks.append(cid)
	# Step 2 SECOND: Allocate remaining IDs (up to 248) to largest appendages first, then applique.
	pending_parts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.kind) != int(b.kind):
			return int(a.kind) < int(b.kind)
		return float(a.vol) > float(b.vol))
	for item: Dictionary in pending_parts:
		if chunks.size() >= 248:
			break
		var pi: int = item.pi
		var si: int = item.si
		var kind: int = item.kind
		var bb: AABB = item.bb
		var sec_bb: AABB = lay.sec_boxes[si] if lay.sec_has[si] else bb
		var cen := bb.get_center()
		var out_v := cen - sec_bb.get_center()
		out_v.z *= 0.25
		var n := out_v.normalized() if out_v.length_squared() > 1e-4 else Vector3.RIGHT
		var u := n.cross(Vector3.BACK)
		if u.length_squared() < 0.1:
			u = n.cross(Vector3.UP)
		u = u.normalized()
		var v := n.cross(u).normalized()
		var hu := 0.0
		var hv := 0.0
		var hn := 0.0
		for e in 8:
			var q := bb.get_endpoint(e) - cen
			hu = maxf(hu, absf(q.dot(u)))
			hv = maxf(hv, absf(q.dot(v)))
			hn = maxf(hn, absf(q.dot(n)))
		var cid := chunks.size()
		var area := maxf(4.0 * hu * hv, 1.0)
		var ch := {
			"id": cid, "section": si, "kind": kind, "aabb": bb,
			"center": cen, "normal": n, "u": u, "v": v,
			"hu": maxf(hu, 0.5), "hv": maxf(hv, 0.5),
			"depth": clampf(hn * 1.4, 0.4, 4.0),
			"area": area, "root_area": area * (0.35 if kind == CHUNK_APPENDAGE else 0.75),
			"hab": false, "seed": hash([def.id, "ch", cid]),
			"neighbors": PackedInt32Array(), "joint_weights": {},
			"appendage_boxes": [] as Array[AABB],
		}
		if kind == CHUNK_APPENDAGE and bool(item.collide):
			for k in part_box_count[pi]:
				var bi := part_box_start[pi] + k
				if bi < box_appendage.size():
					box_appendage[bi] = cid
					ch.appendage_boxes.append(lay.boxes[bi])
		chunks.append(ch)
		section_chunks[si].append(cid)
	# Step 3: Mass distribution (~35% exterior chunks, ~65% structural blocks),
	# parent_struct / cover_chunks links, 3D area-weighted structural connectivity graph.
	var total_w := 0.0
	var total_svol := 0.0
	for ch: Dictionary in chunks:
		if int(ch.kind) == CHUNK_STRUCTURE:
			total_svol += maxf(float(ch.vol), 1.0)
		else:
			var dens := 0.55 if int(ch.kind) == CHUNK_APPENDAGE else (0.75 if int(ch.kind) == CHUNK_APPLIQUE else 1.0)
			total_w += float(ch.area) * dens
	var chunk_mass_budget := float(def.mass_t) * 0.35
	var struct_mass_budget := float(def.mass_t) * 0.65
	for ch: Dictionary in chunks:
		if int(ch.kind) == CHUNK_STRUCTURE:
			ch["mass_t"] = maxf(4.0, struct_mass_budget * (maxf(float(ch.vol), 1.0) / maxf(total_svol, 1.0)))
		else:
			var dens := 0.55 if int(ch.kind) == CHUNK_APPENDAGE else (0.75 if int(ch.kind) == CHUNK_APPLIQUE else 1.0)
			ch["mass_t"] = maxf(1.5, chunk_mass_budget * (float(ch.area) * dens / maxf(total_w, 1.0)))
	# Map every exterior chunk to its owning CHUNK_STRUCTURE block and record cover plating.
	var chunk_struct := PackedInt32Array()
	chunk_struct.resize(chunks.size())
	chunk_struct.fill(-1)
	var struct_children := {}
	for scid in struct_chunks:
		chunk_struct[scid] = scid
		struct_children[scid] = PackedInt32Array()
	for ci in chunks.size():
		var ch: Dictionary = chunks[ci]
		if int(ch.kind) == CHUNK_STRUCTURE:
			continue
		var csi: int = int(ch.section)
		var ccen: Vector3 = ch.center
		var cbb: AABB = (ch.aabb as AABB).grow(0.85)
		var best_sc := -1
		var best_d := INF
		for scid in struct_chunks:
			var sch: Dictionary = chunks[scid]
			if int(sch.section) != csi:
				continue
			var d := Ship.aabb_distance(sch.aabb, ccen)
			if d < best_d:
				best_d = d
				best_sc = scid
			if int(ch.kind) == CHUNK_PLATING and cbb.intersects(sch.aabb):
				var cc: PackedInt32Array = sch.cover_chunks
				if ci not in cc:
					cc.append(ci)
					sch.cover_chunks = cc
		if best_sc < 0 and not struct_chunks.is_empty():
			for scid in struct_chunks:
				var d := Ship.aabb_distance(chunks[scid].aabb, ccen)
				if d < best_d:
					best_d = d
					best_sc = scid
		chunk_struct[ci] = best_sc
		ch["parent_struct"] = best_sc
		if best_sc >= 0:
			var kids: PackedInt32Array = struct_children[best_sc]
			kids.append(ci)
			struct_children[best_sc] = kids
			if int(ch.kind) == CHUNK_PLATING:
				var cc2: PackedInt32Array = chunks[best_sc].cover_chunks
				if ci not in cc2:
					cc2.append(ci)
					chunks[best_sc].cover_chunks = cc2
	# Build the area-weighted 3D Structural Connectivity Graph between CHUNK_STRUCTURE blocks.
	# No hard-coded break seams: link strength comes purely from contact cross-section area,
	# hull armor, section strength, and keel spine continuity!
	var core_pos := Vector3.ZERO
	var found_reactor := false
	for md in def.modules:
		if md.id == "reactor" or md.type == "reactor":
			core_pos = md.center
			found_reactor = true
			break
	var core_chunk := struct_chunks[0] if not struct_chunks.is_empty() else -1
	if found_reactor and not struct_chunks.is_empty():
		var best_cd := INF
		for scid in struct_chunks:
			var d := Ship.aabb_distance(chunks[scid].aabb, core_pos)
			if int(chunks[scid].section) == int(lay.core):
				d -= 0.01
			if d < best_cd:
				best_cd = d
				core_chunk = scid
	var struct_links: Array = []
	var link_margin := clampf(float(def.length) * 0.014, 0.9, 3.8)
	var ns_cnt := struct_chunks.size()
	var adj := {}
	for scid in struct_chunks:
		adj[scid] = []
	for ai_i in ns_cnt:
		var ca: int = struct_chunks[ai_i]
		var cha: Dictionary = chunks[ca]
		var ba: AABB = (cha.aabb as AABB).grow(link_margin)
		var sa_str := float(lay.sections[int(cha.section)].strength)
		for bi_i in range(ai_i + 1, ns_cnt):
			var cb: int = struct_chunks[bi_i]
			var chb: Dictionary = chunks[cb]
			var bb: AABB = (chb.aabb as AABB).grow(link_margin)
			var ov := ba.intersection(bb)
			if not ov.has_volume():
				continue
			var s := ov.size
			var ar := s.x * s.y * s.z / maxf(minf(s.x, minf(s.y, s.z)), 1e-3)
			var sb_str := float(lay.sections[int(chb.section)].strength)
			var keel_b := 1.35 if (bool(cha.is_keel) and bool(chb.is_keel)) else (0.78 if (not bool(cha.is_keel) and not bool(chb.is_keel)) else 1.0)
			var lid := struct_links.size()
			struct_links.append({
				"id": lid, "a": ca, "b": cb, "area": ar,
				"center": ov.get_center(), "region": ov,
				"strength": minf(sa_str, sb_str) * keel_b,
				"cross_sec": int(cha.section) != int(chb.section),
			})
			adj[ca].append(cb)
			adj[cb].append(ca)
	# Ensure every structural block starts reachable from core_chunk (bridges visual gaps on forked hulls).
	if core_chunk >= 0:
		var reached := {core_chunk: true}
		var q: Array[int] = [core_chunk]
		while not q.is_empty():
			var u: int = q.pop_front()
			for v: int in adj[u]:
				if not reached.has(v):
					reached[v] = true
					q.append(v)
		while reached.size() < ns_cnt:
			var best_u := -1
			var best_v := -1
			var best_d := INF
			for scid in struct_chunks:
				if reached.has(scid):
					continue
				var cv: Vector3 = chunks[scid].center
				for ru: int in reached:
					var d := cv.distance_squared_to(chunks[ru].center)
					if d < best_d:
						best_d = d
						best_u = ru
						best_v = scid
			if best_u < 0 or best_v < 0:
				break
			var chu: Dictionary = chunks[best_u]
			var chv: Dictionary = chunks[best_v]
			var pa := (chv.center as Vector3).clamp((chu.aabb as AABB).position, (chu.aabb as AABB).end)
			var pb := pa.clamp((chv.aabb as AABB).position, (chv.aabb as AABB).end)
			var mid := (pa + pb) * 0.5
			var ar := minf(float(chu.root_area), float(chv.root_area)) * 0.45
			var lid := struct_links.size()
			struct_links.append({
				"id": lid, "a": best_u, "b": best_v, "area": maxf(ar, 4.0),
				"center": mid, "region": AABB(mid, Vector3.ZERO).grow(link_margin),
				"strength": minf(float(lay.sections[int(chu.section)].strength), float(lay.sections[int(chv.section)].strength)) * 0.85,
				"cross_sec": int(chu.section) != int(chv.section),
			})
			adj[best_u].append(best_v)
			adj[best_v].append(best_u)
			reached[best_v] = true
			q.append(best_v)
			while not q.is_empty():
				var u: int = q.pop_front()
				for v: int in adj[u]:
					if not reached.has(v):
						reached[v] = true
						q.append(v)
	var pad := maxf(0.85, pitch * 0.35)
	for i in chunks.size():
		var abi: AABB = (chunks[i].aabb as AABB).grow(pad)
		var nb: PackedInt32Array = chunks[i].neighbors
		for j in range(i + 1, chunks.size()):
			if abi.intersects(chunks[j].aabb):
				nb.append(j)
				(chunks[j].neighbors as PackedInt32Array).append(i)
	var box_chunks: Array = []
	for bi in lay.boxes.size():
		var arr := PackedInt32Array()
		var bb: AABB = (lay.boxes[bi] as AABB).grow(0.55)
		var bsi: int = lay.box_section[bi]
		for cid in section_chunks[bsi]:
			if bb.intersects(chunks[cid].aabb):
				arr.append(cid)
		box_chunks.append(arr)
	var joint_chunks: Array = []
	for ji in lay.joints.size():
		var jd: Dictionary = lay.joints[ji]
		var band := maxf(4.0, 0.5 * sqrt(float(jd.area)))
		var jreg: AABB = (jd.region as AABB).grow(band)
		var jcen: Vector3 = jd.center
		var sa := PackedInt32Array()
		var sb := PackedInt32Array()
		var raw_w := {}
		var w_sum := 0.0
		for side: int in [int(jd.a), int(jd.b)]:
			for cid in section_chunks[side]:
				var ch: Dictionary = chunks[cid]
				if not jreg.intersects(ch.aabb):
					continue
				if side == int(jd.a):
					sa.append(cid)
				else:
					sb.append(cid)
				if int(ch.kind) == CHUNK_PLATING:
					var w := sqrt(float(ch.area)) * maxf(1.0, (ch.center as Vector3).distance_to(jcen))
					raw_w[cid] = w
					w_sum += w
		var weights := {}
		if w_sum > 0.0:
			for cid: int in raw_w:
				var alpha := 0.60 * float(raw_w[cid]) / w_sum
				weights[cid] = alpha
				chunks[cid].joint_weights[ji] = alpha
		joint_chunks.append({"a": sa, "b": sb, "weights": weights})
	var nearest_chunk := func(pos: Vector3, si: int, max_dist: float) -> int:
		var best := max_dist
		var best_c := -1
		for cid in section_chunks[si]:
			if int(chunks[cid].kind) == CHUNK_STRUCTURE:
				continue
			var d := Ship.aabb_distance(chunks[cid].aabb, pos)
			if d < best:
				best = d
				best_c = cid
		return best_c
	var nearest_struct := func(pos: Vector3, si: int) -> int:
		var best := INF
		var best_c := -1
		for scid in struct_chunks:
			if int(chunks[scid].section) != si:
				continue
			var d := Ship.aabb_distance(chunks[scid].aabb, pos)
			if d < best:
				best = d
				best_c = scid
		if best_c < 0:
			for scid in struct_chunks:
				var d := Ship.aabb_distance(chunks[scid].aabb, pos)
				if d < best:
					best = d
					best_c = scid
		return best_c
	var mod_struct := {}
	for md in def.modules:
		mod_struct[md.id] = nearest_struct.call(md.center, lay.module_section[md.id])
	var pdc_struct := PackedInt32Array()
	for i in def.pdcs.size():
		pdc_struct.append(nearest_struct.call(def.pdcs[i].pos, lay.pdc_section[i]))
	var rail_struct := PackedInt32Array()
	for i in def.railguns.size():
		rail_struct.append(nearest_struct.call(def.railguns[i].pos, lay.rail_section[i]))
	var tube_struct := PackedInt32Array()
	for i in def.tubes.size():
		tube_struct.append(nearest_struct.call(def.tubes[i].pos, lay.tube_section[i]))
	var drive_struct := PackedInt32Array()
	for i in def.drives.size():
		drive_struct.append(nearest_struct.call(def.drives[i].pos, lay.drive_section[i]))
	var pdc_chunk := PackedInt32Array()
	for i in def.pdcs.size():
		pdc_chunk.append(nearest_chunk.call(def.pdcs[i].pos, lay.pdc_section[i], 2.2))
	var rail_chunk := PackedInt32Array()
	for i in def.railguns.size():
		var r: Dictionary = def.railguns[i]
		# Only external turret railguns detach with a single hull chunk; axial keel guns stay on the core spine.
		var is_turret: bool = bool(r.get("turret", false)) or (r.has("arc") and float(r.arc) > 0.35)
		rail_chunk.append(nearest_chunk.call(r.pos, lay.rail_section[i], 2.4) if is_turret else -1)
	var tube_chunk := PackedInt32Array()
	for i in def.tubes.size():
		tube_chunk.append(nearest_chunk.call(def.tubes[i].pos, lay.tube_section[i], 2.2))
	var drive_chunk := PackedInt32Array()
	for i in def.drives.size():
		drive_chunk.append(-1)
	lay["chunks"] = chunks
	lay["section_chunks"] = section_chunks
	lay["box_chunks"] = box_chunks
	lay["joint_chunks"] = joint_chunks
	lay["box_appendage_chunk"] = box_appendage
	lay["pdc_chunk"] = pdc_chunk
	lay["rail_chunk"] = rail_chunk
	lay["tube_chunk"] = tube_chunk
	lay["drive_chunk"] = drive_chunk
	lay["struct_chunks"] = struct_chunks
	lay["struct_links"] = struct_links
	lay["core_chunk"] = core_chunk
	lay["chunk_struct"] = chunk_struct
	lay["struct_children"] = struct_children
	lay["module_struct"] = mod_struct
	lay["pdc_struct"] = pdc_struct
	lay["rail_struct"] = rail_struct
	lay["tube_struct"] = tube_struct
	lay["drive_struct"] = drive_struct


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


# --- Running lights and maneuvering pods -----------------------------------

# The glass is a small lens between two retaining rings, on a flared
# pedestal. Keep the optical centre at the authored beacon position.
static func _emit_beacon(sf: Dictionary, light: Dictionary) -> void:
	var size := minf(1.42, 0.44*light.size + 0.13)
	var axis := Vector3.UP if light.kind == "white" else Vector3.RIGHT * signf(light.pos.x)
	if axis == Vector3.ZERO:
		axis = Vector3.UP
	var frame := Transform3D(ShipDefs.axes(Vector3.BACK, axis), light.pos)
	var inset: float = 0.55 * light.size + 0.29 * size
	_emit_loft(sf, {"mat":"dark", "xf":frame, "round":8, "chamfer":0.0, "sections":[
		[-inset,1.3*size,1.3*size,0,0],[-0.39*size,1.12*size,1.12*size,0,0],
		[-0.28*size,0.86*size,0.86*size,0,0]]})
	_emit_loft(sf, {"mat":"light_"+light.kind, "xf":frame, "round":10, "chamfer":0.0, "open":true, "sections":[
		[-0.26*size,0.69*size,0.69*size,0,0],[0.02*size,0.78*size,0.78*size,0,0],
		[0.28*size,0.66*size,0.66*size,0,0]]})
	for side in [-1.0,1.0]:
		_emit_loft(sf, {"mat":"metal", "xf":frame, "round":10, "chamfer":0.0, "sections":[
			[(side*0.28-0.058)*size,0.86*size,0.86*size,0,0],
			[(side*0.28+0.058)*size,0.86*size,0.86*size,0,0]]})
	# A smaller end window stays visible when looking down the housing.
	_emit_loft(sf, {"mat":"light_"+light.kind, "xf":frame, "round":8, "chamfer":0.0, "sections":[
		[0.33*size,0.67*size,0.67*size,0,0],[0.422*size,0.53*size,0.53*size,0,0]]})


# Search the finished exterior once per class. A roll jet can clear the
# underlying armor yet pass through a raised radiator or deck further out.
static func _port_clearance(sec_surf: Array, fittings: Array) -> TriangleMesh:
	var triangles := PackedVector3Array()
	for group: Array in [sec_surf,fittings]:
		for section: Dictionary in group:
			for surface: Array in section.values():
				triangles.append_array(PackedVector3Array(surface[0]))
	var exterior := TriangleMesh.new()
	exterior.create_from_faces(triangles)
	return exterior


static func _open_cone(exterior: TriangleMesh, root: Vector3, axis: Vector3,
		width: float, reach: float) -> bool:
	if not exterior.intersect_segment(root,root+axis*reach).is_empty():
		return false
	var across := Vector3.RIGHT if axis.x == 0.0 else Vector3.BACK
	var up := axis.cross(across)
	for i in 8:
		var rim := root + (across*cos(i*TAU/8.0) + up*sin(i*TAU/8.0))*width
		if not exterior.intersect_segment(rim,rim+axis*reach).is_empty():
			return false
	return true


static func _clear_site(exterior: TriangleMesh, center: Vector3, axis: Vector3,
		s: float, sign_z: float, reach: float) -> bool:
	var top := center + axis * (0.15*s)
	if not _open_cone(exterior,top,axis,0.29*s,reach+1.6*s):
		return false
	if axis.x != 0.0:
		var hub := center+axis*(0.82*s)
		for dir: Vector3 in [Vector3.UP,Vector3.DOWN,Vector3.BACK*sign_z]:
			if not _open_cone(exterior,hub,dir,0.26*s,reach+s):
				return false
	return true


static func _fit_site(exterior: TriangleMesh, target: Vector3, axis: Vector3,
		s: float, sign_z: float, reach: float) -> Vector3:
	if _clear_site(exterior,target,axis,s,sign_z,reach):
		return target
	# Project a spiral of candidate pads onto the skin. Prefer the
	# original station, and reject grazing faces with no footing.
	var across := axis.cross(Vector3.BACK)
	var span := axis*maxf(12.0*s,reach)
	for ring in 13:
		var radius := s * ring
		for k in maxi(1,ring*6):
			var angle := TAU*k/maxi(1,ring*6)
			var q := target + (cos(angle)*Vector3.BACK + sin(angle)*across)*radius
			var hit := exterior.intersect_segment(q+span,q-span)
			if hit.is_empty() or hit.normal.dot(axis) < 0.66:
				continue
			var p: Vector3 = hit.position
			if absf((p-target).dot(axis)) > (3.0+ring)*s:
				continue
			if _clear_site(exterior,p,axis,s,sign_z,reach):
				return p
	return target


# Locate a missing mount on actual armor. This also covers split bows
# where the centreline at the forward station lies in open space.
static func _pod_seat(def: Dictionary, lay: Dictionary, exterior: TriangleMesh,
		z: float, axis: Vector3, fore: bool) -> Dictionary:
	for mount: Dictionary in def.rcs_mounts:
		if mount.dir == axis and (mount.pos.z < 0.0) == fore:
			return mount
	var probe := Vector3.ZERO
	var best := -INF
	for box: AABB in lay.boxes:
		var q := box.get_center()
		q.z = clampf(z,box.position.z + 0.01*box.size.z,box.end.z - 0.01*box.size.z)
		var score := q.dot(axis) + 0.5*box.size.dot(axis.abs()) - 3.0*absf(z-q.z)
		if score > best:
			probe = q
			best = score
	var reach: Vector3 = axis * def.length
	var hit := exterior.intersect_segment(probe + reach, probe - reach)
	var size := clampf(def.length*0.009,0.29,3.5)
	return {"pos":hit.get("position",probe), "dir":axis, "size":size}


# Geometry and plume share a single exit plane per outlet. Tangential
# and axial jets leave the sides of the flank pod, clear of the hull.
static func _emit_ports(def: Dictionary, lay: Dictionary, fittings: Array, exterior: TriangleMesh) -> Array[Dictionary]:
	var organic: bool = ShipDefs.LIVERIES[def.livery].has("alien")
	var stations: Vector2 = Vector2(-0.35,0.32) * def.length
	for module: Dictionary in def.modules:
		if module.id == "rcs_fore":
			stations.x = module.center.z
		if module.id == "rcs_aft":
			stations.y = module.center.z
	var ports: Array[Dictionary] = []
	for fore in [true,false]:
		var z := stations.x if fore else stations.y
		var sign_z := -1.0 if fore else 1.0
		for axis: Vector3 in [Vector3.UP,Vector3.DOWN,Vector3.RIGHT,Vector3.LEFT]:
			var seat := _pod_seat(def,lay,exterior,z,axis,fore)
			var origin := _fit_site(exterior,seat.pos,axis,seat.size,sign_z,clampf(def.length*0.082,3.4,24.0))
			var si := nearest_section(lay,origin)
			var sf: Dictionary = fittings[si]
			var side := axis.x != 0.0
			var s: float = seat.size
			var frame := Transform3D(ShipDefs.axes(Vector3.BACK,axis),origin)
			var height := (1.32 if side else 0.57)*s
			_emit_loft(sf, {"mat":"alien2" if organic else "hull3", "xf":frame,
				"round":12 if organic else 0, "chamfer":0.52, "sections":[
				[-0.64*s,2.08*s,1.68*s,0,0],[0.16*s,1.72*s,1.50*s,0,0],
				[0.30*s,1.33*s,1.13*s,0,0]]},true)
			# The steel retaining band wraps around the front
			# of the pod above its transverse ports.
			if side:
				_emit_loft(sf, {"mat":"metal", "xf":frame, "round":16 if organic else 0, "chamfer":0.34, "open":true, "sections":[
					[1.119*s,1.13*s,1.05*s,0,0],[1.179*s,1.13*s,1.05*s,0,0],
					[1.218*s,1.06*s,0.98*s,0,0]]})
			_emit_loft(sf, {"mat":"dark", "xf":frame, "round":16 if organic else 0, "chamfer":0.34, "sections":[
				[0.25*s,1.11*s,1.03*s,0,0],[height-0.11*s,1.11*s,1.03*s,0,0],
				[height,0.90*s,0.83*s,0,0]]},true)
			var torque := Vector3(axis.y,-axis.x,0)*sign_z
			_emit_outlet(sf,ports,si,fore,origin+axis*height,axis,torque,-axis,s,1.0)
			if side:
				var hub := origin+axis*(0.82*s)
				for jet: Vector3 in [Vector3.UP,Vector3.DOWN]:
					_emit_outlet(sf,ports,si,fore,hub+jet*(0.515*s),jet,
						jet.cross(axis),Vector3.ZERO,s,0.78)
				var axial := Vector3.BACK*sign_z
				_emit_outlet(sf,ports,si,fore,hub+axial*(0.555*s),axial,
					Vector3.ZERO,-axial,s,0.88)
	return ports


static func _emit_outlet(sf: Dictionary, ports: Array[Dictionary], si: int, fore: bool,
		base: Vector3, axis: Vector3, torque: Vector3, trans: Vector3, s: float, scale: float) -> void:
	var frame := Transform3D(ShipDefs.axes(Vector3.RIGHT if axis.x == 0.0 else Vector3.BACK,axis),base)
	var r := s*scale
	var lip := 0.28*r
	var mouth := 0.49*r
	# A turned shoulder catches a narrow highlight before the flat exit rim.
	var sides := 20 if r > 1.5 else 12
	_emit_loft(sf, {"mat":"metal", "xf":frame, "round":sides, "chamfer":0.0, "open":true, "sections":[
		[-0.036*r,0.74*r,0.74*r,0,0],[0.247*r,0.69*r,0.69*r,0,0],[lip,0.63*r,0.63*r,0,0]]})
	_emit_loft(sf, {"mat":"dark", "xf":frame, "round":sides, "chamfer":0.0, "hollow":true, "sections":[
		[0.02*r,0.28*r,0.28*r,0,0],[lip,mouth,mouth,0,0]]})
	var rim := _surf(sf,"metal")
	for i in sides:
		var u := Vector3(cos(TAU*i/sides),sin(TAU*i/sides),0.0)
		var v := Vector3(cos(TAU*(i+1)/sides),sin(TAU*(i+1)/sides),0.0)
		var c := Vector3.BACK*lip
		_tri(rim,frame,c+u*mouth*0.5,c+v*mouth*0.5,c+u*r*0.315,Vector3.BACK)
		_tri(rim,frame,c+v*mouth*0.5,c+v*r*0.315,c+u*r*0.315,Vector3.BACK)
	ports.append({"pos":base + axis*lip, "dir":axis, "section":si, "fore":fore,
		"torque":torque, "trans":trans, "scale":scale, "radius":mouth*0.5})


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


## A swept ellipse has two independent tangents. Share one normal at each
## station so highlights flow continuously over curved, tapering ridges.
static func _sweep_normals(secs: Array, rings: Array, n: int) -> PackedVector3Array:
	var result := PackedVector3Array()
	result.resize(secs.size() * n)
	for i in secs.size():
		var lo := maxi(0, i - 1)
		var hi := mini(secs.size() - 1, i + 1)
		var dz: float = secs[hi][0] - secs[lo][0]
		var ring: PackedVector2Array = rings[i]
		for k in n:
			var across := ring[(k + 1) % n] - ring[k - 1]
			var along: Vector2 = rings[hi][k] - rings[lo][k]
			var slope := across.cross(along) / dz if absf(dz) > 0.0001 else 0.0
			result[i * n + k] = Vector3(across.y, -across.x, slope).normalized()
	return result


static func _emit_loft(surfaces: Dictionary, part: Dictionary, compact_caps := false) -> void:
	var secs: Array = part.sections
	var xf: Transform3D = part.xf
	var sf := _surf(surfaces, part.mat)
	var rings: Array = []
	for s in secs:
		rings.append(_section_pts(s, part.chamfer, part.round))
	var n: int = rings[0].size()
	var smooth: bool = part.round > 0
	var sweep := _sweep_normals(secs, rings, n) if smooth and part.get("smooth_sweep", false) else PackedVector3Array()
	var hollow: bool = part.get("hollow", false)   # open exit, interior walls visible
	var bell: bool = hollow and part.mat == "engine"
	var inside := _surf(surfaces, "dark") if bell else sf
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
			if not sweep.is_empty():
				var j := i * n
				_tri(sf, xf, a, b, c, out, sweep[j + k], sweep[j + k2], sweep[j + n + k2])
				_tri(sf, xf, a, c, d, out, sweep[j + k], sweep[j + n + k2], sweep[j + n + k])
			elif smooth:
				var c0 := Vector3(secs[i][4], secs[i][3], 0)
				var c1 := Vector3(secs[i + 1][4], secs[i + 1][3], 0)
				var na := Vector3(a.x - c0.x, a.y - c0.y, 0).normalized()
				var nb := Vector3(b.x - c0.x, b.y - c0.y, 0).normalized()
				var nc := Vector3(c.x - c1.x, c.y - c1.y, 0).normalized()
				var nd := Vector3(d.x - c1.x, d.y - c1.y, 0).normalized()
				# Account for the axial slope of tapered rings in specular highlights.
				if absf(z1 - z0) > 0.0001:
					na.z = -na.dot(d - a) / (z1 - z0)
					nb.z = -nb.dot(c - b) / (z1 - z0)
					nc.z = nb.z
					nd.z = na.z
				_tri(sf, xf, a, b, c, out, na, nb, nc)
				_tri(sf, xf, a, c, d, out, na, nc, nd)
				if hollow:
					_tri(inside, xf, a, b, c, -out, -na, -nb, -nc)
					_tri(inside, xf, a, c, d, -out, -na, -nc, -nd)
			else:
				_tri(sf, xf, a, b, c, out)
				_tri(sf, xf, a, c, d, out)
	# Caps (none for open rings)
	var caps: Array = [] if part.get("open", false) else ([0] if hollow else [0, secs.size() - 1])
	for end in caps:
		var s: Array = secs[end]
		var ring: PackedVector2Array = rings[end]
		var zc: float = _liner_seat(secs) if bell else s[0]
		var ctr := Vector3(s[4], s[3], zc)
		var out := Vector3(0, 0, -1) if end == 0 else Vector3(0, 0, 1)
		if hollow:
			out = Vector3(0, 0, 1)   # throat plate seen from inside the nozzle
		# Flat convex caps need no centre vertex. Keep the original
		# tessellation on all contact geometry and curved surfaces.
		if compact_caps and not smooth:
			var first := Vector3(ring[0].x, ring[0].y, zc)
			for k in range(1, n - 1):
				_tri(sf, xf, first, Vector3(ring[k].x, ring[k].y, zc), Vector3(ring[k + 1].x, ring[k + 1].y, zc), out)
			continue
		for k in n:
			var k2 := (k + 1) % n
			_tri(inside, xf, ctr, Vector3(ring[k].x, ring[k].y, zc), Vector3(ring[k2].x, ring[k2].y, zc), out)


static func _emit_box(surfaces: Dictionary, key: String, xf: Transform3D, size: Vector3, compact_caps := false) -> void:
	var part := {
		"sections": [[-size.z * 0.5, size.x, size.y, 0.0, 0.0], [size.z * 0.5, size.x, size.y, 0.0, 0.0]],
		"xf": xf, "mat": key, "chamfer": 0.0, "round": 0, "collide": false,
	}
	_emit_loft(surfaces, part, compact_caps)


## The glyphs are defined as strips, with local X along the projection ray.
## Paint the clipped footprints directly onto the sloping armour of each
## section. A decal straddling a failed joint then tears with its substrate.
static func _paint_letters(surfaces: Array, strokes: Array, length: float) -> void:
	if strokes.is_empty():
		return
	var bias := clampf(length * 0.000026, 0.0015, 0.022)
	for sf: Dictionary in surfaces:
		# Reject most triangles once per word before clipping the strokes.
		var candidates := {}
		for stroke: Dictionary in strokes:
			var area: AABB = stroke.stencil
			if not candidates.has(area):
				var faces := []
				for key in ["hull", "hull2", "hull3", "accent", "alien", "alien2"]:
					if not sf.has(key):
						continue
					var v: Array = sf[key][0]
					for j in range(0, v.size(), 3):
						var bounds := AABB(v[j], Vector3.ZERO).expand(v[j + 1]).expand(v[j + 2])
						if bounds.intersects(area):
							faces.append([v[j], v[j + 1], v[j + 2]])
				candidates[area] = faces
			var xf: Transform3D = stroke.xf
			var half := Vector3(stroke.depth, stroke.sections[0][2] * 0.5, stroke.sections[1][0])
			var inv := xf.inverse()
			for face: Array in candidates[area]:
				var a: Vector3 = inv * face[0]
				var b: Vector3 = inv * face[1]
				var c: Vector3 = inv * face[2]
				var normal := (c - a).cross(b - a).normalized()
				if normal.x < 0.72:
					continue
				var poly := [a, b, c]
				for axis in [Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
					poly = _clip_stroke(poly, axis, half.dot(axis.abs()))
					if poly.size() < 3:
						break
				var lifted := xf.translated_local(normal * bias)
				for i in range(2, poly.size()):
					_tri(_surf(sf, stroke.mat), lifted, poly[0], poly[i - 1], poly[i], normal)


static func _clip_stroke(poly: Array, axis: Vector3, boundary: float) -> Array:
	var result := []
	var prev: Vector3 = poly[-1]
	var d := prev.dot(axis) - boundary
	for p: Vector3 in poly:
		var side := p.dot(axis) - boundary
		if (d > 0.0) != (side > 0.0):
			result.append(prev.lerp(p, d / (d - side)))
		if side <= 0.0:
			result.append(p)
		d = side
		prev = p
	return result


## Authored features get priority over generated hardware. Compute the
## clearance volumes only once per class, all in ship space.
static func _fixture_clearance(def: Dictionary) -> Array[AABB]:
	var boxes: Array[AABB] = []
	for part: Dictionary in def.parts:
		if part.has("skins"):
			for skin: Dictionary in part.skins:
				boxes.append_array(_loft_boxes(skin))
		if part.has("coupling"):
			boxes.append(part.coupling * AABB(Vector3(-3.3, -0.35, -5.9), Vector3(6.6, 2.2, 11.8)))
		if part.has("inspection_walks"):
			for walk: Dictionary in part.inspection_walks:
				boxes.append(walk.xf * AABB(Vector3(-3.9, -0.55, -walk.span * 0.5 - 3.0), Vector3(9.6, 5.6, walk.span + 4)))
		if part.has("raceways"):
			for run: Dictionary in part.raceways:
				# Reserve just the exposed flanges. The buried foot would also
				# exclude cover plates on the neighbouring flat.
				boxes.append(run.xf * AABB(Vector3(-run.w * 0.5, 0, 0), Vector3(run.w, 1.14 * run.h, run.span)))
		if part.mat in ["text", "windows", "window", "dark"]:
			boxes.append_array(_loft_boxes(part))
	for m: Dictionary in def.modules:
		if m.type in ["pdc", "railgun"]:
			boxes.append(AABB(m.center - m.size * 0.5, m.size))
	for mount: Dictionary in def.rcs_mounts:
		boxes.append(AABB(mount.pos, Vector3.ZERO).grow(mount.size))
	for light: Dictionary in def.lights:
		boxes.append(AABB(light.pos, Vector3.ZERO).grow(light.size))
	return boxes


static func _fits(boxes: Array[AABB], xf: Transform3D, w: float, h: float, l: float, occupy := false) -> bool:
	var region := xf * AABB(Vector3(-w * 0.5, -h * 0.15, -l * 0.5), Vector3(w, h * 1.35, l))
	for box in boxes:
		if region.intersects(box):
			return false
	if occupy:
		boxes.append(region)
	return true


## The escape hatch has a raised coaming with a seam underneath the
## lip. Its foot penetrates the sloping deck below the flat mounting pad.
static func _emit_escape_hatch(sf: Dictionary, xf: Transform3D) -> void:
	var dark := _surf(sf, "dark")
	var metal := _surf(sf, "metal")
	var rim := _surf(sf, "cover_hull")
	var base := _panel_loop(3.03, 2.63, -0.36)
	var ledge := _panel_loop(2.72, 2.31, -0.014)
	_panel_band(rim, xf, base, ledge)
	_panel_band(metal, xf, ledge, _panel_loop(2.38, 2.14, -0.012))
	var socket := xf * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO)
	_turn_profile(socket, 1.0, 24, PackedVector2Array([
		Vector2(0.75, 0.01), Vector2(0.79, 0.16), Vector2(0.84, 0.17),
		Vector2(0.91, 0.17), Vector2(1.03, 0.08), Vector2(1.08, -0.06)]),
		[dark, metal, rim, metal, rim])
	_emit_loft(sf, {"xf": socket, "mat": "cover_hull3", "chamfer": 0.0, "round": 24,
		"sections": [[-0.018, 1.47, 1.47, 0, 0], [0.075, 1.42, 1.42, 0, 0]]})
	_lid_detail(sf, xf.translated_local(Vector3.UP * 0.075), 1.07, 1.1)
	for side: float in [-1, 1]:
		var hand := xf.translated_local(Vector3.RIGHT * side * 1.18)
		for dz: float in [-0.29, 0.29]:
			_emit_box(sf, "cover_hull2", hand.translated_local(Vector3(0, 0.064, dz)), Vector3(0.13, 0.19, 0.115), true)
		_emit_box(sf, "metal", hand.translated_local(Vector3.UP * 0.153), Vector3(0.044, 0.05, 0.65), true)
	for i in 8:
		var latch := xf.rotated_local(Vector3.UP, i * TAU / 8.0).translated_local(Vector3(0.856, 0.156, 0))
		_emit_box(sf, "cover_accent" if i % 4 == 0 else "cover_hull2", latch, Vector3(0.16, 0.072, 0.092), true)


## Two sliding shoes ride a continuous track with a retaining lip on
## either side. The grab rail stands clear of the removable covers.
static func _emit_tether(sf: Dictionary, xf: Transform3D, machinery: bool) -> void:
	_emit_box(sf, "dark", xf, Vector3(0.98, 0.2, 7.36), true)
	var offset := 0.81 if machinery else -1.17
	for side: float in [-1, 1]:
		_emit_box(sf, "metal", xf.translated_local(Vector3(0.22 + 0.097 * side, 0.115, 0)),
			Vector3(0.06, 0.094, 7.28), true)
		var shoe := xf.translated_local(Vector3(0.22, 0.147, offset + side * 1.73))
		_sheet(sf, shoe, "cover_hull", 0.32, 0.51, 0.078)
		_emit_box(sf, "cover_accent", shoe.translated_local(Vector3.UP * 0.079), Vector3(0.26, 0.042, 0.075), true)
		_emit_box(sf, "cover_hull3", xf.translated_local(Vector3(0.22, 0.157, 3.53 * side)), Vector3(0.37, 0.15, 0.16), true)
	var edges := [-3.65, -1.82, 1.09, 3.65] if machinery else [-3.65, -2.61, -0.83, 1.8, 3.65]
	for i in edges.size() - 1:
		var z: float = (edges[i] + edges[i + 1]) * 0.5
		var lid := xf.translated_local(Vector3(-0.194, 0.09, z))
		_sheet(sf, lid, "cover_hull3" if i == 0 else "cover_hull", 0.486, edges[i + 1] - edges[i] - 0.09, 0.081)
	var grips := [-2.66, 2.67] if machinery else [-1.92, -0.13, 1.28]
	for z: float in grips:
		var hand := xf.translated_local(Vector3(-0.19, 0.156, z))
		for sign_z: float in [-1, 1]:
			_emit_box(sf, "cover_hull2", hand.translated_local(Vector3(0, 0.062, sign_z * 0.32)),
				Vector3(0.15, 0.138, 0.11), true)
		_emit_box(sf, "metal", hand.translated_local(Vector3.UP * 0.124), Vector3(0.043, 0.047, 0.69), true)


## The two feet penetrate the facet. Seat the collars on the same
## angular grid as the rolled jacket so their narrow lips stay flush.
static func _emit_saddles(surfaces: Dictionary, part: Dictionary) -> void:
	var r := 0.0
	for section: Array in part.sections:
		r = maxf(r, section[1] * 0.5)
	var axis: Vector3 = part.xf.basis.z
	var normal: Vector3 = part.saddle.normalized()
	var drop: float = part.saddle.length()
	var metal := _surf(surfaces, "metal")
	var seal := _surf(surfaces, "dark")
	var band := _surf(surfaces, "cover_hull")
	var shell := _surf(surfaces, "cover_accent")
	# Fit a small inventory plate to the outboard face, legible from
	# the side. Its corners enter the jacket on both sides of the crown.
	var out := Vector3.RIGHT * signf(normal.x)
	var plate := Transform3D(Basis(out.cross(axis), out, axis), part.xf.origin + out * r + axis * 0.18)
	_sheet(surfaces, plate, "cover_hull", 0.278, 0.81, 0.027)
	var number := (1 if normal.y > 0 else 2) + (2 if normal.x > 0 else 0)
	_cover_mark(surfaces, plate.origin + out * 0.018, out, "C%d" % number, 0.152)
	for z: float in [-0.296, 0.296]:
		_emit_box(surfaces, "metal", plate.translated_local(Vector3(0, 0.027, z)), Vector3(0.158, 0.017, 0.024), true)
	for seam: float in [-0.86, 1.22]:
		var joint: Transform3D = part.xf.translated_local(Vector3.BACK * seam)
		_turn_profile(joint, r, part.round, PackedVector2Array([
			Vector2(0.99, 0.088), Vector2(1.021, 0.047), Vector2(1.021, -0.047), Vector2(0.99, -0.088)]),
			[shell, band, shell])
	for side: float in [-1.0, 1.0]:
		var anchor: Vector3 = part.xf.origin + axis * side * part.sections[-1][0] * 0.62
		var xf := Transform3D(Basis(normal.cross(axis), normal, axis), anchor)
		var shoe := xf.translated_local(Vector3.DOWN * drop * 0.6)
		_emit_box(surfaces, "hull2", shoe, Vector3(1.54 * r, drop, 0.72 * r))
		_emit_box(surfaces, "metal", xf.translated_local(Vector3.DOWN * drop * 0.93),
			Vector3(2.1 * r, drop * 0.27, r * 0.95))
		var hoop := Transform3D(part.xf.basis, anchor)
		_turn_profile(hoop, r, part.round, PackedVector2Array([
			Vector2(0.98, 0.178), Vector2(1.032, 0.152), Vector2(1.032, 0.111),
			Vector2(1.064, 0.091), Vector2(1.064, -0.091), Vector2(1.032, -0.111),
			Vector2(1.032, -0.152), Vector2(0.98, -0.178)]), [seal, seal, metal, band, metal, seal, seal])
		var lock := xf.translated_local(Vector3.UP * r * 1.06)
		_emit_box(surfaces, "metal", lock, Vector3(0.318, 0.068, 0.126), true)
		for x: float in [-0.096, 0.096]:
			_emit_box(surfaces, "cover_hull2", lock.translated_local(Vector3(x, 0.013, 0)), Vector3(0.078, 0.124, 0.17), true)
	# A narrow feed line clips into both shoes and bends back under the end caps.
	var feed := Transform3D(Basis(normal.cross(axis), normal, axis), part.xf.origin)
	feed = feed.translated_local(Vector3(0.57, -0.46, 0))
	_emit_loft(surfaces, {"xf": feed, "mat": "metal", "chamfer": 0.0, "round": 8,
		"sections": [[-2.83, 0.089, 0.089, -0.5, 0], [-2.54, 0.089, 0.089, 0, 0],
			[2.42, 0.089, 0.089, 0, 0], [2.79, 0.089, 0.089, -0.5, 0]]})
	for z: float in [-1.98, 1.98]:
		_emit_box(surfaces, "cover_hull", feed.translated_local(Vector3(-0.08, -0.095, z)), Vector3(0.34, 0.34, 0.145), true)
	for z: float in [-2.78, 2.72]:
		var inlet := feed.translated_local(Vector3(0, -0.434, z))
		_emit_box(surfaces, "cover_hull", inlet, Vector3(0.29, 0.19, 0.32), true)
		_emit_box(surfaces, "metal", inlet.translated_local(Vector3(0, 0.111, -signf(z) * 0.062)),
			Vector3(0.156, 0.088, 0.19), true)


## Fold the blades across the pitch instead of drawing straight thin
## boxes. A change of slope, a rolled leading edge and a darker underside
## give the bank depth even when the camera looks straight down a slot.
static func _emit_fin(surfaces: Dictionary, part: Dictionary, fabricated: bool) -> void:
	# A longer bank uses more vanes between its original two headers.
	# Keep the bend on the existing spine even when the pitch changes.
	var count := clampi(roundi(part.fin_pitch / 1.48), 1, 2) if fabricated else 1
	var pitch: float = part.fin_pitch / count
	var half: float = part.sections[1][0]
	var height: float = part.sections[0][2]
	var xf: Transform3D = part.xf
	var profile := PackedVector2Array([
		Vector2(-0.41, -0.53), Vector2(-0.23, -0.53), Vector2(0.37, 0.31),
		Vector2(0.37, 0.46), Vector2(0.21, 0.5), Vector2(0.02, 0.5), Vector2(-0.41, -0.29)])
	var rim := PackedVector3Array()
	for p in profile:
		rim.append(Vector3(p.x * pitch, p.y * height, -half))
	var face := _surf(surfaces, "hull2")
	var edge := _surf(surfaces, part.mat)
	# The two folded spans meet under the spine, with both open ends
	# buried in the headers. No unseen caps.
	var apex := Vector3(part.fin_pitch * 0.93, height * 0.06, half)
	for vane in count:
		var seat := xf.translated_local(Vector3.RIGHT * (vane - 0.5 * (count - 1)) * pitch)
		for span: Vector3 in [apex, Vector3.BACK * half * 2.0 - apex]:
			for i in range(1, rim.size()):
				var a := rim[i]
				var b := rim[(i + 1) % rim.size()]
				var n := (b - a).cross(span)
				var sf := edge if i in [2, 3, 4] else face
				_tri(sf, seat, a, b, b + span, n)
				_tri(sf, seat, a, b + span, a + span, n)
			seat = seat.translated_local(span)


## Clamp both ends into a return manifold. A cross brace at the
## expansion joint ties the headers to the spine.
static func _emit_headers(surfaces: Dictionary, part: Dictionary) -> void:
	var pitch: float = part.radiator.x
	var height: float = part.radiator.y
	var length: float = part.radiator.z
	var width: float = part.sections[0][1]
	var xf: Transform3D = part.xf.translated_local(Vector3.DOWN * 0.2)
	for side: float in [-1.0, 1.0]:
		var rail := xf.translated_local(Vector3(0, height * 0.46, length * 0.489 * side))
		_emit_box(surfaces, "dark", rail, Vector3(width, height * 1.04, pitch * 0.43))
		_emit_box(surfaces, "hull3", rail.translated_local(Vector3.UP * height * 0.5),
			Vector3(width * 1.01, height * 0.17, pitch * 0.58))
	var spine := xf.translated_local(Vector3(pitch * 0.94, height * 0.55, 0))
	_emit_box(surfaces, "hull", spine, Vector3(width, height * 1.14, pitch * 0.47))
	_emit_box(surfaces, "metal", spine.translated_local(Vector3.UP * height * 0.56),
		Vector3(width * 0.93, height * 0.1, pitch * 0.24))
	var bridge := xf.translated_local(Vector3(width * 0.16, height * 1.02, 0))
	_emit_box(surfaces, "hull", bridge, Vector3(pitch * 0.6, height * 0.27, length * 1.04))
	_emit_box(surfaces, "metal", bridge.translated_local(Vector3.UP * height * 0.13),
		Vector3(pitch * 0.3, height * 0.08, length * 0.71))


## A stepped loft can leave a large, abrupt end face. Seat raised
## coamings just inside the four straight edges. Probe outside the cap,
## skipping any run hidden under the next block or crossing a fixture.
static func _emit_headframes(surfaces: Dictionary, part: Dictionary, occupied: Array[AABB]) -> void:
	for end in [0, -1]:
		var s: Array = part.sections[end]
		var size := minf(s[1], s[2])
		if size < 9.4:
			continue
		var ring := _section_pts(s, part.chamfer, 0)
		var center := Vector3(s[4], s[3], s[0])
		var up := Vector3.FORWARD if end == 0 else Vector3.BACK
		for i in range(0, 8, 2):
			var a := Vector3(ring[i].x, ring[i].y, s[0])
			var b := Vector3(ring[i + 1].x, ring[i + 1].y, s[0])
			var span := a.distance_to(b) * 0.935
			var w := minf(2.04, minf(size * 0.081, span * 0.22))
			if w < 0.48:
				continue
			var h := w * 0.33
			var along := (b - a).normalized()
			var across := up.cross(along)
			var mid := (a + b) * 0.5
			mid += across * signf(across.dot(center - mid)) * w * 0.74
			var xf: Transform3D = part.xf * Transform3D(Basis(across, up, along), mid)
			if not _fits(occupied, xf.translated_local(Vector3.UP * h * 0.17), w, h, span):
				continue
			var shoulder := _panel_loop(w, span, -h * 0.12)
			var cap := _panel_loop(w * 0.76, span - h * 1.33, h)
			var shell := _surf(surfaces, "hull2" if i % 4 == 0 else "hull3")
			_panel_band(shell, xf, shoulder, cap)
			for j in range(1, 7):
				_tri(shell, xf, cap[0], cap[j], cap[j + 1], Vector3.UP)
			# A dark stripe between two keeper plates.
			var groove := xf.translated_local(Vector3.UP * h * 1.015)
			var x := Vector3.RIGHT * w * 0.145
			var z := Vector3.BACK * span * 0.35
			var dark := _surf(surfaces, "dark")
			_tri(dark, groove, x + z, -x + z, x - z, Vector3.UP)
			_tri(dark, groove, -x + z, -x - z, x - z, Vector3.UP)
			for side: float in [-1.0, 1.0]:
				var lug := groove.translated_local(Vector3(0, 0, side * span * 0.27))
				_emit_box(surfaces, "metal", lug, Vector3(w * 0.58, h * 0.34, h * 0.65))
		# Clear, exposed forward faces can carry a paired access hatch.
		if end != 0 or size < 17.0:
			continue
		var w := minf(size * 0.24, 3.05)
		var mount: Transform3D = part.xf * Transform3D(Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up)), center)
		if _fits(occupied, mount.translated_local(Vector3.UP * w * 0.04), 2.4 * w, w * 0.22, w * 1.88):
			_emit_box(surfaces, "dark", mount, Vector3(w * 2.18, w * 0.11, w * 1.8))
			for side: float in [-1.0, 1.0]:
				var half := mount.translated_local(Vector3(side * w * 0.52, w * 0.041, 0))
				_emit_service_bay(surfaces, half, w, w * 1.65, w * 0.15, 2 if side < 0.0 else 1)



## A long raised plate has a pair of longitudinal locking rails on its
## outer (+Y) face. Follow each knot in the parent loft independently.
## Feet enter the plate and the cap overlaps them along the full span.
static func _emit_splines(surfaces: Dictionary, part: Dictionary, reserved: Array[AABB]) -> void:
	var sections: Array = part.sections
	for j in range(1, sections.size()):
		var a: Array = sections[j - 1]
		var b: Array = sections[j]
		var w := minf(a[1], b[1]) - maxf(a[2], b[2]) * float(part.chamfer)
		var thickness := minf(a[2], b[2])
		var run: float = b[0] - a[0]
		if w > 15.0 and thickness >= 0.78 and run > 27.0 and maxf(a[2], b[2]) < 3.4:
			_edge_rail(surfaces, part.xf, a, b, w, reserved)
		if thickness < 0.48 or w < 2.1 * thickness or b[0] - a[0] < maxf(8.0, 1.48 * w):
			continue
		var u := minf(0.42, minf(w * 0.059, thickness * 0.75))
		# The parent skin may cover equipment on the structural loft.
		# Seat a small group directly on exposed, broad cover plates.
		if w > 11.0 and b[0] - a[0] > 34:
			var p := Vector3(a[4], a[3] + a[2] * 0.5, a[0])
			var q := Vector3(b[4], b[3] + b[2] * 0.5, b[0])
			var phase := posmod(roundi(a[0] + a[3] + a[4] + part.xf.origin.z), 7)
			var seat := Transform3D(ShipDefs.axes(Vector3.RIGHT, q - p), p.lerp(q, 0.32 + 0.06 * phase))
			_fit_cooling_bank(surfaces, part.xf * seat, minf(9.2, w * 0.56), minf(23, p.distance_to(q) * 0.49),
				phase, reserved, false)
		for side: float in [-1.0, 1.0]:
			var start := Vector3(a[4] + side * w * 0.36, a[3] + a[2] * 0.5, a[0])
			var end := Vector3(b[4] + side * w * 0.36, b[3] + b[2] * 0.5, b[0])
			var axis := (end - start).normalized()
			var up := axis.cross(Vector3.RIGHT).normalized()
			var xf: Transform3D = part.xf * Transform3D(Basis(up.cross(axis), up, axis), (start + end) * 0.5)
			var span := start.distance_to(end) * 0.88
			if not _fits(reserved, xf, u * 3.7, u * 1.68, span):
				continue
			_emit_box(surfaces, "dark", xf.translated_local(Vector3.UP * u * 0.34), Vector3(2.1 * u, 0.82 * u, span))
			var key := "hull" if part.mat == "hull2" else "hull2"
			_emit_loft(surfaces, {"xf": xf, "mat": key, "chamfer": 0.45, "round": 0,
				"sections": [[-span * 0.49, 1.53 * u, 0.48 * u, 0.71 * u, 0.0],
					[-span * 0.39, 1.95 * u, 1.08 * u, 0.92 * u, 0.0],
					[span * 0.42, 1.95 * u, 1.08 * u, 0.92 * u, 0.0],
					[span * 0.49, 1.65 * u, 0.66 * u, 0.80 * u, 0.0]]})
			for t: float in [-0.31, 0.24]:
				var shoe := xf.translated_local(Vector3(0, u * 0.78, span * t))
				_emit_box(surfaces, "metal", shoe, Vector3(2.95, 1.68, 0.87) * u)


## Each wide plate has its own service rail. Space the support feet in
## metres so the run on a capital ship reads as many individual decks.
## Leave gaps where the rail would cross a hatch, stencil or window.
static func _edge_rail(sf: Dictionary, frame: Transform3D, a: Array, b: Array, w: float,
		reserved: Array[AABB]) -> void:
	var seed_value := roundi(a[0] + a[3] + a[4])
	var side := -1.0 if seed_value % 2 else 1.0
	var x := side * (w * 0.5 - 1.53)
	var p := Vector3(x + a[4], a[3] + 0.5 * a[2], a[0])
	var q := Vector3(x + b[4], b[3] + 0.5 * b[2], b[0])
	var span := p.distance_to(q)
	var axis := ShipDefs.axes(Vector3.RIGHT, q - p)
	var count := floori((span - 2.4) / 9.0)
	var pitch := minf(11.2, (span - 2.4) / count)
	var foot := frame * Transform3D(axis, (p + q) * 0.5)
	for i in count:
		var seat := foot.translated_local(Vector3.BACK * (i - (count - 1) * 0.5) * pitch)
		if not _fits(reserved, seat, 2.64, 1.1, pitch):
			continue
		var l := pitch - 0.22
		var phase := posmod(i + seed_value, 5)
		var ledge := seat.translated_local(Vector3(0, 0.04, 0))
		_emit_box(sf, "dark", ledge, Vector3(1.68, 0.32, l), true)
		# A continuous return on the inside. The other side is open
		# between the diagonal braces, so the deck is visible below it.
		_emit_box(sf, "hull2", seat.translated_local(Vector3(-0.68 * side, 0.37, 0)),
			Vector3(0.27, 0.93, l), true)
		_emit_box(sf, "metal", seat.translated_local(Vector3(0.68 * side, 0.81, 0)),
			Vector3(0.19, 0.16, l), true)
		for s: float in [-1, 1]:
			var shoe := seat.translated_local(Vector3(0.05 * side, 0.41, s * (l * 0.5 - 0.23)))
			_emit_box(sf, "hull3", shoe, Vector3(2.11, 1.03, 0.32), true)
			var brace := seat.translated_local(Vector3(0.68 * side, 0.48, s * (l * 0.5 - 1.09)))
			_emit_box(sf, "metal", brace.rotated_local(Vector3.RIGHT, -0.41 * s),
				Vector3(0.15, 0.17, 1.87), true)
		if phase in [0, 1, 4]:
			var z := (0.21 if phase == 1 else -0.11) * l
			var cover := seat.translated_local(Vector3(0, 0.77, z))
			_sheet(sf, cover, "hull3" if phase == 0 else "hull", 1.91, l * (0.46 if phase else 0.62), 0.32)
		else:
			var bridge := seat.translated_local(Vector3(0, 0.84, 0))
			_emit_box(sf, "stripe", bridge, Vector3(1.75, 0.19, 0.31), true)


## Fit paired conduits, armored saddles and cooling cassettes to the actual
## slope of the large hull facets. These share the plating's section, so
## they cast shadows, take decals and are cut back by HullFracture too.
static func _emit_fittings(surfaces: Dictionary, part: Dictionary, length: float, reserved: Array[AABB], fabricated: bool) -> void:
	var secs: Array = part.sections
	var unit := clampf(length * 0.0028, 0.13, 0.78)
	var round_hull: bool = part.round > 0
	var occupy: bool = fabricated and part.greeble > 0
	var pad: bool = part.mat == "accent"
	var offsets := [0.5] if round_hull else ([0.089, 0.911] if pad else [0.21, 0.84])
	for j in range(1, secs.size()):
		var a: Array = secs[j - 1]
		var b: Array = secs[j]
		if b[0] - a[0] < unit * 26.0:
			continue
		if pad and minf(minf(a[1], a[2]), minf(b[1], b[2])) < unit * 7.0:
			continue
		var ra := _section_pts(a, part.chamfer, part.round)
		var rb := _section_pts(b, part.chamfer, part.round)
		# Round lofts wind counterclockwise. Keep the same outward +Y
		# mounting frame for both hull shapes.
		if part.round > 0:
			ra.reverse()
			rb.reverse()
		for i in ra.size():
			var k := (i + 1) % ra.size()
			var width := minf(ra[i].distance_to(ra[k]), rb[i].distance_to(rb[k]))
			if round_hull and i % 3 != 0:
				continue
			if width < unit * (6.0 if round_hull else 14.0):
				continue
			var across := (ra[k] - ra[i]).normalized()
			# Stagger armored inspection hatches and radiator wells away
			# from the face centerline used for lettering and hardpoints.
			var pattern := posmod(i * 3 + j + floori(a[0] / (unit * 5.0)), 6)
			for offset: float in offsets:
				var pa := ra[i].lerp(ra[k], offset)
				var pb := rb[i].lerp(rb[k], offset)
				var front := Vector3(pa.x, pa.y, a[0])
				var back := Vector3(pb.x, pb.y, b[0])
				var along := (back - front).normalized()
				var normal := along.cross(Vector3(across.x, across.y, 0)).normalized()
				var face := Basis(normal.cross(along), normal, along)
				var xf: Transform3D = part.xf * Transform3D(face, (front + back) * 0.5)
				var span := front.distance_to(back)
				if not pad and offset > 0.5:
					var u := minf(width * 0.043, unit * 1.35)
					if fabricated:
						u = minf(0.34, u)
					if _fits(reserved, xf, 4.8 * u, 2.6 * u, span * 0.87, occupy):
						_emit_tray(surfaces, xf, span * 0.87, u, (i + j) % 2 == 0, fabricated)
					elif fabricated and span > 70.0 * unit and span > 36.0:
						# Leave the obstructed portion clear. Short exchanger
						# modules can still fit beyond a window or stencil.
						for side: float in [-1.0, 1.0]:
							var end := xf.translated_local(Vector3.BACK * (span * 0.29 * side))
							if _fits(reserved, end, 4.8 * u, 2.6 * u, span * 0.28, occupy):
								_emit_tray(surfaces, end, span * 0.28, u, false, fabricated)
								break
					continue
				var w := minf(width * (0.81 if round_hull else 0.33), unit * 21.0)
				var l := minf(span * 0.76, w * 3.4)
				if pad:
					w = width * 0.138
					l = span * 0.84
				xf = xf.translated_local(Vector3.BACK * span * (-0.04 if pattern < 2 else 0.04))
				var depth := minf(w * 0.22, unit * 2.56)
				if fabricated and w >= 3.6 and l >= 7.4 and not pad and (pattern + i) % 3 == 0:
					# Use the available run for separate units. Never stretch
					# a single access panel to the length of an entire deck.
					_fit_cooling_bank(surfaces, xf, w, l, pattern + j, reserved, occupy)
					continue
				if fabricated:
					w = minf(3.6, w)
					l = minf(7.1, l)
					depth = minf(0.5, depth)
				if _fits(reserved, xf, w, depth, l, occupy):
					if pad or pattern >= 3:
						_emit_armor_plates(surfaces, xf, part.mat, w, l, depth)
					else:
						_emit_service_bay(surfaces, xf, w, l, depth, pattern)


## Seat each cooler on the facet with a separate return channel or a
## run of removable shields. Test each footprint independently so one
## obstruction does not wipe out the whole group.
static func _fit_cooling_bank(sf: Dictionary, xf: Transform3D, width: float, span: float,
		pattern: int, reserved: Array[AABB], occupy: bool) -> void:
	var side := -1.0 if pattern % 2 else 1.0
	var tandem := width > 9.5 and pattern % 2 == 0
	var w := minf(5.76, width)
	var length := minf(span, 11.8 if pattern % 3 else 9.2)
	var free := span - length
	var front := xf.translated_local(Vector3(-1.84 * side if tandem else 0.0, 0, -0.38 * free))
	if _fits(reserved, front, w, 1.04, length, occupy):
		_emit_cooler(sf, front.rotated_local(Vector3.UP, PI if side < 0 else 0), w, length, pattern)
	if tandem:
		var service := xf.translated_local(Vector3(3.0 * side, 0, 0.16 * free))
		var run := minf(span - 0.32 * free, 21.0)
		if _fits(reserved, service, 3.35, 1.12, run, occupy):
			_emit_service_trench(sf, service, run)
	if free > 6.4 and not tandem and pattern % 3 != 1:
		var l := minf(free * 0.79, 11.8)
		var end := front.translated_local(Vector3(0, 0, (l + length) * 0.5 + 0.33))
		if _fits(reserved, end, w, 0.49, l, occupy):
			for i in 3:
				var plate := end.translated_local(Vector3(w * (0.015 if i == 1 else -0.06), 0, (i - 1) * l / 3.0))
				_sheet(sf, plate, "hull2" if i == 1 else "hull3", w * (0.91 if i == 1 else 0.75), l * 0.3, 0.23)


## A deep return behind a machined rim. The shutter covers one end of
## the opening, leaving the louvres and the return lines in shadow.
static func _emit_cooler(sf: Dictionary, xf: Transform3D, w: float, l: float, pattern: int) -> void:
	var dark := _surf(sf, "dark")
	var trim := _surf(sf, "metal")
	var cap := _surf(sf, "hull3" if pattern % 3 == 1 else "hull")
	var h := 0.83
	var foot := _panel_loop(w, l, -0.21)
	var bevel := _panel_loop(w - 0.24, l - 0.38, h - 0.14)
	var top := _panel_loop(w - 0.55, l - 0.88, h)
	var edge := _panel_loop(w - 1.13, l - 1.55, h)
	var bed := _panel_loop(w - 1.42, l - 1.94, 0.09)
	_panel_band(_surf(sf, "hull2"), xf, foot, bevel)
	_panel_band(cap, xf, bevel, top)
	_panel_band(trim, xf, top, edge)
	_panel_band(dark, xf, edge, bed)
	for i in range(1, 7):
		_tri(dark, xf, bed[0], bed[i], bed[i + 1], Vector3.UP)
	var x := w * 0.5
	var z := l * 0.5
	var lip := xf.translated_local(Vector3(0, h - 0.045, z * 0.48))
	_sheet(sf, lip, "hull2", w - 0.79, l * 0.34, 0.191)
	_lid_detail(sf, lip.translated_local(Vector3.UP * 0.191), w - 0.79, l * 0.34)
	var split := -x + 1.63
	for i in 2:
		var pipe := xf.translated_local(Vector3(split - 0.27 - i * 0.34, 0.411, 0))
		_emit_loft(sf, {"xf": pipe, "open": true, "round": 6, "chamfer": 0.0, "mat": "stripe" if i else "metal",
			"sections": [[0.49 - z, 0.211, 0.211, 0, 0], [z - 0.49, 0.211, 0.211, 0, 0]]})
		var clip := pipe.translated_local(Vector3(-0.16 + 0.34 * i, -0.064, 1.67 - z + i * (z - 2.08)))
		_emit_box(sf, "hull3", clip, Vector3(1.04, 0.55, 0.18), true)
	_emit_box(sf, "hull3", xf.translated_local(Vector3(split, 0.39, 0)), Vector3(0.115, 0.74, l - 0.92), true)
	var behind := 0.12 * z
	var start := 1.06 - z
	var count := clampi(roundi((behind - start) / 0.36), 7, 14)
	var pitch := (behind - start) / count
	var across := Vector3.RIGHT * (x - split - 0.56)
	for i in count:
		var a := Vector3(split, 0.1, start + pitch * i)
		var b := a + Vector3(0, 0.55, pitch * 0.75)
		var c := b + Vector3.BACK * 0.083
		_tri(cap, xf, a, b, a + across, Vector3.UP)
		_tri(cap, xf, b, b + across, a + across, Vector3.UP)
		_tri(trim, xf, b, c, b + across, Vector3.UP)
		_tri(trim, xf, c, c + across, b + across, Vector3.UP)
	if across.x > 2.23:
		var rib := xf.translated_local(Vector3(split + across.x * 0.41, 0.36, (behind + start) * 0.5))
		_emit_box(sf, "hull2", rib, Vector3(0.12, 0.71, behind - start + 0.26), true)


static func _emit_tray(surfaces: Dictionary, xf: Transform3D, span: float, u: float,
		pipes: bool, fabricated: bool) -> void:
	_emit_box(surfaces, "dark", xf.translated_local(Vector3.UP * u * 0.62), Vector3(4.5 * u, 1.5 * u, span), fabricated)
	# A long run of open pipe keeps its diameter and clamp size.
	# Reserve the small shutter banks for shorter lengths.
	if pipes or (fabricated and span > 31.0):
		for side in [-1.0, 1.0]:
			var pipe := xf.translated_local(Vector3(side * u, 1.65 * u, 0))
			var key := "metal" if side > 0 else "hull3"
			if fabricated:
				_emit_loft(surfaces, {"xf": pipe, "mat": key, "chamfer": 0.0, "round": 8,
					"sections": [[-span * 0.49, u * 1.14, u * 1.14, 0, 0], [span * 0.49, u * 1.14, u * 1.14, 0, 0]]})
			else:
				_emit_box(surfaces, key, pipe, Vector3(u, u, span * 0.98))
		var count := clampi(roundi(span / (u * 14.0)), 3, 7)
		for s in count:
			var dz := span * (float(s) / (count - 1) - 0.5) * 0.92
			_emit_box(surfaces, "hull", xf.translated_local(Vector3(0, 1.33 * u, dz)), Vector3(4.8, 2.45, 1.25) * u, fabricated)
	else:
		_emit_exchanger(surfaces, xf, span, u, fabricated)


## The cooling bank sits on the same dark bed as a pipe tray. Fold each
## blade into a shallow V and extend its edges into the two load rails,
## so a grazing view sees the recess and sidewalls instead of open ends.
static func _emit_exchanger(surfaces: Dictionary, xf: Transform3D, span: float, u: float, fabricated: bool) -> void:
	var metal := _surf(surfaces, "metal")
	var armor := _surf(surfaces, "hull2")
	var skin := _surf(surfaces, "hull3")
	var split := span * 0.09
	var end := span * 0.49
	var z := (split - end) * 0.5
	var length := split + end
	# The leading shroud rises from a dark gasket to a clipped shoulder.
	var apron := _panel_loop(4.64 * u, length, 1.21 * u, z)
	var middle := _panel_loop(4.6 * u, length - 0.32 * u, 1.83 * u, z)
	var cap := _panel_loop(3.54 * u, length - 1.64 * u, 2.48 * u, z)
	_panel_band(armor, xf, apron, middle)
	_panel_band(skin, xf, middle, cap)
	for i in range(1, 7):
		_tri(armor, xf, cap[0], cap[i], cap[i + 1], Vector3.UP)
	# A guide strip between two narrow raised lips, with a key at its end.
	var guide := xf.translated_local(Vector3(0, 2.48 * u, z))
	_emit_box(surfaces, "dark", guide, Vector3(1.05 * u, 0.074 * u, length * 0.75), fabricated)
	for side: float in [-1.0, 1.0]:
		var strip := guide.translated_local(Vector3(side * 0.49, 0.087, 0) * u)
		_emit_box(surfaces, "metal", strip, Vector3(0.19 * u, 0.24 * u, length * 0.76), fabricated)
		var rail := xf.translated_local(Vector3(1.96 * side * u, 1.62 * u, (end + split) * 0.5))
		_emit_box(surfaces, "hull", rail, Vector3(0.49 * u, 1.56 * u, end - split), fabricated)
	var lock := guide.translated_local(Vector3(0, 0.16 * u, length * 0.28))
	_emit_box(surfaces, "hull3", lock, Vector3(1.73, 0.26, 0.72) * u, fabricated)
	var count := clampi(roundi((end - split) / (1.32 * u)), 6, 13)
	var pitch := (end - split) / count
	var banks := 2 if fabricated else 1
	if fabricated:
		var spine := xf.translated_local(Vector3(0, 1.81 * u, (end + split) * 0.5))
		_emit_box(surfaces, "metal", spine, Vector3(0.24 * u, 1.14 * u, end - split), fabricated)
		pitch = (end - split) / (count + 0.27)
	for bank in banks:
		var across := Vector3.RIGHT * (3.62 * u / banks)
		for i in count:
			var origin := split + i * pitch + (pitch * 0.27 if bank else 0.0)
			var a := Vector3(-1.81 * u + bank * 1.81 * u, 1.34 * u, origin + 0.03 * pitch)
			var b := Vector3(a.x, 2.24 * u, origin + 0.57 * pitch)
			var c := Vector3(a.x, 2.24 * u, origin + 0.71 * pitch)
			var d := Vector3(a.x, 1.34 * u, origin + 0.88 * pitch)
			_tri(armor, xf, a, b, a + across, Vector3.UP)
			_tri(armor, xf, a + across, b, b + across, Vector3.UP)
			_tri(metal, xf, b, c, b + across, Vector3.UP)
			_tri(metal, xf, b + across, c, c + across, Vector3.UP)
			_tri(armor, xf, c, d, c + across, Vector3.UP)
			_tri(armor, xf, c + across, d, d + across, Vector3.UP)


## Recessed crew port with an overhanging coaming and shaded mullions.
static func _emit_port(surfaces: Dictionary, xf: Transform3D) -> void:
	var outer := _panel_loop(2.25, 4.35, -0.32)
	var rim := _panel_loop(1.72, 3.45, 0.47)
	var bed := _panel_loop(0.88, 2.67, 0.18)
	_panel_band(_surf(surfaces, "hull2"), xf, outer, rim)
	_panel_band(_surf(surfaces, "metal"), xf, rim, bed)
	var dark := _surf(surfaces, "dark")
	for i in range(1, 7):
		_tri(dark, xf, bed[0], bed[i], bed[i + 1], Vector3.UP)
	for i in [-1, 0, 1]:
		var pane := xf.translated_local(Vector3(0, 0.18, i * 0.71))
		_emit_box(surfaces, "window", pane, Vector3(0.46, 0.08, 0.56), true)


## A personnel transfer collar. Keep the 2.1 m door and four docking
## shoes the same size on every hull, with the face set below the seal.
static func _emit_coupling(surfaces: Dictionary, xf: Transform3D) -> void:
	var metal := _surf(surfaces, "metal")
	var dark := _surf(surfaces, "dark")
	var door := _surf(surfaces, "hull3")
	var rim := _surf(surfaces, "hull2")
	var base := _panel_loop(6.6, 11.8, -0.35)
	var lip := _panel_loop(6.2, 11.2, 0.36)
	var deck := _panel_loop(5.35, 10.22, 0.85)
	_panel_band(dark, xf, base, lip)
	_panel_band(rim, xf, lip, deck)
	for i in range(1, 7):
		_tri(rim, xf, deck[0], deck[i], deck[i + 1], Vector3.UP)
	var socket := xf.translated_local(Vector3.FORWARD * 1.95)
	var edge := [Vector2(2.30, 0.8), Vector2(1.94, 1.35), Vector2(1.81, 1.59),
		Vector2(1.32, 1.59), Vector2(1.16, 1.1), Vector2(1.05, 1.15)]
	var bands := [dark, metal, door, metal, dark]
	for i in 16:
		var a := Vector3.RIGHT.rotated(Vector3.UP, (i - 0.5) * TAU / 16)
		var b := Vector3.RIGHT.rotated(Vector3.UP, (i + 0.5) * TAU / 16)
		for j in bands.size():
			var lo: Vector2 = edge[j]
			var hi: Vector2 = edge[j + 1]
			var p := a * lo.x + Vector3.UP * lo.y
			var q := b * lo.x + Vector3.UP * lo.y
			var r := a * hi.x + Vector3.UP * hi.y
			var s := b * hi.x + Vector3.UP * hi.y
			var normal := (a + b).normalized() * (hi.y - lo.y) + Vector3.UP * (lo.x - hi.x)
			var finish: Array = metal if j == 2 and i % 4 == 0 else bands[j]
			_tri(finish, socket, p, q, r, normal)
			_tri(finish, socket, r, q, s, normal)
		var center := Vector3.UP * 1.15
		_tri(door, socket, center, center + a * 1.05, center + b * 1.05, Vector3.UP)
		if i % 4 == 0:
			var shoe := socket * Transform3D(Basis(a, Vector3.UP, a.cross(Vector3.UP)), a * 1.83 + Vector3.UP * 1.46)
			_emit_box(surfaces, "stripe", shoe, Vector3(0.69, 0.51, 0.38), true)
	_emit_box(surfaces, "dark", socket.translated_local(Vector3.UP * 1.15), Vector3(0.06, 0.08, 2.08), true)
	var hatch := xf.translated_local(Vector3.BACK * 2.47 + Vector3.UP * 0.83)
	_emit_service_bay(surfaces, hatch, 3.35, 3.54, 0.57, 1)


## Fold two unequal flanges over a recessed metal conduit. Carry their
## profile down the end ramps so the channel closes into the parent skin.
## The notch makes the end caps concave. Triangulate the profile once.
static func _emit_raceway(surfaces: Dictionary, run: Dictionary) -> void:
	var w := minf(4.6, run.w)
	var h := minf(1.55, run.h)
	var span: float = run.span
	var xf: Transform3D = run.xf
	var dark := _surf(surfaces, "dark")
	var metal := _surf(surfaces, "metal")
	var shell := _surf(surfaces, run.mat)
	var profile := PackedVector2Array([
		Vector2(-0.46, -0.24), Vector2(-0.50, 0.23), Vector2(-0.46, 0.54),
		Vector2(-0.32, 0.92), Vector2(-0.12, 1.0), Vector2(-0.1, 0.43),
		Vector2(-0.055, 0.43), Vector2(-0.038, 0.67), Vector2(0.038, 0.67),
		Vector2(0.055, 0.43), Vector2(0.10, 0.43), Vector2(0.13, 0.86),
		Vector2(0.26, 0.86), Vector2(0.47, 0.49), Vector2(0.5, 0.23), Vector2(0.46, -0.24)])
	var finishes := [dark, metal, shell, shell, dark, dark, metal, metal, metal, dark, dark, shell, shell, shell, dark, dark]
	var cap := Geometry2D.triangulate_polygon(profile)
	var prev := PackedVector3Array()
	for step: Vector3 in [Vector3(0.53, 0.23, 0), Vector3(1, 1, 0.18), Vector3(1, 1, 0.87), Vector3(0.72, 0.46, 1)]:
		var ring := PackedVector3Array()
		for p in profile:
			ring.append(Vector3(p.x * w * step.x, p.y * h * step.y, step.z * span))
		for i in profile.size():
			var j := (i + 1) % profile.size()
			if not prev.is_empty():
				var out := Vector3.BACK.cross(ring[j] - ring[i])
				_tri(finishes[i], xf, prev[i], prev[j], ring[j], out)
				_tri(finishes[i], xf, prev[i], ring[j], ring[i], out)
		if step.z == 0.0 or step.z == 1.0:
			var out := Vector3.FORWARD if step.z == 0.0 else Vector3.BACK
			for i in range(0, cap.size(), 3):
				_tri(shell, xf, ring[cap[i]], ring[cap[i + 1]], ring[cap[i + 2]], out)
		prev = ring
	# Clamps are separate raised bridges with their feet inside the flanges.
	if run.get("split_clips", false):
		for t: float in [0.238, 0.773]:
			var bridge := xf.translated_local(Vector3(-0.03 * w, h * 0.97, t * span))
			for side: float in [-1, 1]:
				var shoe := bridge.translated_local(Vector3(side * 0.273, -0.036, 0))
				_emit_box(surfaces, run.clips, shoe, Vector3(0.132, 0.21, 0.199), true)
				_emit_box(surfaces, "metal", shoe.translated_local(Vector3.UP * 0.113), Vector3(0.065, 0.043, 0.079), true)
			_emit_box(surfaces, "metal", bridge, Vector3(0.51, 0.055, 0.098), true)
		for t: float in [0.33, 0.46, 0.65]:
			var splice := xf.translated_local(Vector3(0, h * 0.65, t * span))
			_emit_box(surfaces, run.clips, splice, Vector3(0.156, 0.117, 0.086), true)
		return
	var length := minf(w * 0.19, span * 0.053)
	if run.w > 4.6:
		length = minf(0.48, length)
	for t: float in [0.245, 0.735]:
		var mount := xf.translated_local(Vector3(-0.03 * w, h * 0.88, t * span))
		_emit_loft(surfaces, {"xf": mount, "mat": run.clips, "round": 0, "chamfer": 0.68, "sections": [
			[-length * 0.5, 0.72 * w, 0.5 * h, 0.0, 0.0], [length * 0.5, 0.72 * w, 0.5 * h, 0.0, 0.0]]}, true)


## Crew galleries share the same 1.8 m frame spacing as the glass shader.
## The glazing sits at the back of a flared opening between sloping cheeks.
## A mullion every three panes breaks up the long strips at grazing angles.
static func _emit_gallery(sf: Dictionary, xf: Transform3D, panes: int) -> void:
	var span := 1.8 * panes
	var skin := _surf(sf, "hull3")
	var dark := _surf(sf, "dark")
	var base := _panel_loop(2.45, span + 1.6, -0.29)
	var bevel := _panel_loop(2.28, span + 1.44, 0.46)
	var crown := _panel_loop(1.99, span + 1.09, 0.62)
	var rim := _panel_loop(1.34, span + 0.63, 0.62)
	var back := _panel_loop(0.99, span + 0.25, 0.14)
	_panel_band(dark, xf, base, bevel)
	_panel_band(skin, xf, bevel, crown)
	_panel_band(_surf(sf, "hull2"), xf, crown, rim)
	_panel_band(_surf(sf, "metal"), xf, rim, back)
	for i in range(1, 7):
		_tri(dark, xf, back[0], back[i], back[i + 1], Vector3.UP)
	var glass := _surf(sf, "windows")
	var a := Vector3(-0.44, 0.16, -span * 0.5)
	var x := Vector3.RIGHT * 0.88
	var z := Vector3.BACK * span
	_tri(glass, xf, a, a + z, a + x, Vector3.UP)
	_tri(glass, xf, a + x, a + z, a + z + x, Vector3.UP)
	for i in range(3, panes - 1, 3):
		var at := xf.translated_local(Vector3(0, 0.414, i * 1.8 - span * 0.5))
		_emit_box(sf, "hull", at, Vector3(1.54, 0.54, 0.23), true)


## A service trench with paired supply lines, folded lips and cross straps.
## The pipes sit below the rim and are exposed between the removable lids.
static func _emit_service_trench(sf: Dictionary, xf: Transform3D, span: float) -> void:
	var dark := _surf(sf, "dark")
	var outer := _panel_loop(3.28, span, -0.25)
	var edge := _panel_loop(2.91, span - 0.3, 0.87)
	var rim := _panel_loop(2.35, span - 0.94, 0.87)
	var bed := _panel_loop(2.0, span - 1.32, 0.08)
	_panel_band(_surf(sf, "hull2"), xf, outer, edge)
	_panel_band(_surf(sf, "hull3"), xf, edge, rim)
	_panel_band(dark, xf, rim, bed)
	for i in range(1, 7):
		_tri(dark, xf, bed[0], bed[i], bed[i + 1], Vector3.UP)
	for side: float in [-1, 1]:
		var pipe := xf.translated_local(Vector3(side * 0.43, 0.39, 0))
		var diameter := 0.57 if side < 0 else 0.36
		var end := span * 0.5 - 0.5
		_emit_loft(sf, {"xf": pipe, "round": 8, "chamfer": 0.0, "open": true,
			"mat": "metal" if side < 0 else "engine", "sections": [
				[-end, diameter, diameter, 0, 0], [end, diameter, diameter, 0, 0]]})
	for t: float in [-0.38, -0.13, 0.11, 0.39]:
		var at := xf.translated_local(Vector3(0, 0.79, t * span))
		_emit_box(sf, "metal", at, Vector3(2.62, 0.25, 0.26), true)
	for t: float in [-0.26, 0.26]:
		var lid := xf.translated_local(Vector3(0, 0.91, t * span))
		var length := (0.155 if t < 0 else 0.077) * span
		_emit_box(sf, "hull", lid, Vector3(2.78, 0.22, length), true)
		if t < 0:
			_lid_detail(sf, lid.translated_local(Vector3.UP * 0.11), 2.78, length)
		else:
			var latch := lid.translated_local(Vector3(0.91, 0.11, -length * 0.32))
			_emit_box(sf, "stripe", latch, Vector3(0.5, 0.07, 0.19), true)


## Two short runs of grab rail along the sides of the standard lock. The
## uprights pass through the backing plate, clear of the four docking shoes.
static func _emit_transfer_station(sf: Dictionary, xf: Transform3D) -> void:
	_emit_coupling(sf, xf)
	for edge: float in [-1, 1]:
		var at := xf.translated_local(Vector3(edge * 2.61, 0, -0.55))
		for z: float in [-3.45, -1.15, 1.15, 3.45]:
			var foot := at.translated_local(Vector3(0, 0.81, z))
			_emit_box(sf, "hull3", foot, Vector3(0.16, 0.94, 0.21), true)
		_emit_box(sf, "metal", at.translated_local(Vector3.UP * 1.28), Vector3(0.12, 0.13, 7.1), true)
		_emit_box(sf, "stripe", at.translated_local(Vector3(0, 1.28, -2.3)), Vector3(0.15, 0.16, 0.76), true)


## In the straight portion of the Pulsar prow the deck sits between the
## upper and lower armour belts. Leave the two stencils clear of the lock.
static func _emit_prow_decks(sf: Dictionary) -> void:
	for signum: float in [-1, 1]:
		var n := Vector3.RIGHT * signum
		var side := Transform3D(Basis(n.cross(Vector3.BACK), n, Vector3.BACK), n * 12.0)
		for z: float in [-33.3, -2.7, 9.9]:
			_emit_gallery(sf, side.translated(Vector3(0, 5.03, z)), 5)
		_emit_gallery(sf, side.translated(Vector3(0, 5.03, -17.1)), 7)
		_emit_transfer_station(sf, side.translated(Vector3(0, 0.12, -14.6) + n * 0.25))
		_emit_service_trench(sf, side.translated(Vector3(0, 1.45, 3.8) + n * 0.25), 21.8)
		var coaming := side.translated(Vector3.UP * 10.5 + n * 4.2)
		_emit_raceway(sf, {"xf": coaming.translated(Vector3.FORWARD * 33), "w": 2.7, "h": 0.93,
			"span": 14.9, "mat": "hull3", "clips": "stripe"})
		_emit_service_bay(sf, coaming.translated(Vector3.FORWARD * 14.3), 3.22, 6.25, 0.57, 0)


## Donnager's working deck lies behind the truss on the spine. The upper
## row stands proud of the bonded skin and the gap between the rows carries
## a standard personnel lock. The flared hub is a separate breakaway piece.
static func _emit_spine_decks(spine: Dictionary, hub: Dictionary) -> void:
	for signum: float in [-1, 1]:
		var n := Vector3.RIGHT * signum
		var side := Transform3D(Basis(n.cross(Vector3.BACK), n, Vector3.BACK), n * 41.5)
		for z: float in [-110.7, -94.5, -78.3, -62.1]:
			_emit_gallery(spine, side.translated(Vector3(0, 2, z)), 7)
		var station := side.translated(Vector3.FORWARD * 38.8)
		_emit_transfer_station(spine, station)
		for edge: float in [-1, 1]:
			var support := station.translated(Vector3.UP * edge * 4.38)
			_emit_armor_plates(spine, support, "hull3", 1.65, 13.8, 0.43)
		for z: float in [-117, -97.2, -63, -45]:
			_emit_gallery(spine, side.translated(Vector3(0, 27, z) - n * 0.4), 8)
		# The hub rises 21 metres across the 100 m flare. Follow both that
		# pitch and the outward sweep of the two rails bordering the stencil.
		var normal := (n - Vector3.BACK * 0.21).normalized()
		for edge: float in [-1, 1]:
			var up := Vector3.UP * edge
			var along := (Vector3.BACK + n * 0.21 + up * 0.058).normalized()
			var slope := Basis(normal.cross(along), normal, along)
			for z: float in [5, 39]:
				var p := n * (43.0 + (z + 18.0) * 0.21) + up * (12.35 + z * 0.058) + Vector3.BACK * z
				_emit_service_trench(hub, Transform3D(slope, p), 24.0 if z < 10 else 38.0)
			# Move the service lids to the steeper leading slope, clear
			# of the copper trim and the open walk on the longer aft face.
			var shoulder := (Vector3.BACK * 21 + n * 7.5 + up * 3).normalized()
			var face := (n * 21 - Vector3.BACK * 7.5).normalized()
			var crest := n * 58.25 + up * 23.7 + Vector3.BACK * 14.5
			var mount := Transform3D(Basis(face.cross(shoulder), face, shoulder), crest)
			_emit_service_bay(hub, mount, 3.55, 16.3, 0.71, 1 if edge > 0 else 0)


## A thin folded cover with a clipped corner for the neighbouring fastener.
## The hem turns inward over a darker flange. Omit the buried back.
static func _sheet(sf: Dictionary, xf: Transform3D, finish: String, w: float, l: float, h: float) -> void:
	var skin := _surf(sf, finish)
	var under := _surf(sf, "hull2")
	var bevel := minf(0.14, h * 0.4)
	var notch := minf(minf(w, l) * 0.25, 0.68)
	var x := w * 0.5
	var z := l * 0.5
	var top := PackedVector3Array([Vector3(-x, h, -z), Vector3(x - notch, h, -z),
		Vector3(x, h, notch - z), Vector3(x, h, z), Vector3(-x, h, z)])
	for i in 5:
		var a := top[i]
		var b := top[(i + 1) % 5]
		var c := a + Vector3(signf(a.x), -1, signf(a.z)) * bevel
		var d := b + Vector3(signf(b.x), -1, signf(b.z)) * bevel
		var e := Vector3(c.x, -0.06, c.z)
		var f := Vector3(d.x, -0.06, d.z)
		var normal := Vector3.UP.cross(b - a)
		_tri(skin, xf, a, c, b, normal)
		_tri(skin, xf, b, c, d, normal)
		_tri(under, xf, c, e, d, normal)
		_tri(under, xf, d, e, f, normal)
	for i in range(1, 4):
		_tri(skin, xf, top[0], top[i], top[i + 1], Vector3.UP)


## A flat cover has a known seating plane. Use the same strokes as the
## hull stencils without projecting them through to the plate beneath.
static func _cover_mark(sf: Dictionary, p: Vector3, normal: Vector3, label: String, height: float) -> void:
	var stamp := {"parts": []}
	ShipDefs._text(stamp, label, p + normal * 0.018, normal, Vector3.UP, height)
	var paint := _surf(sf, "text")
	for stroke: Dictionary in stamp.parts:
		var y: Vector3 = Vector3.UP * (stroke.sections[0][2] * 0.5)
		var z: Vector3 = Vector3.BACK * stroke.sections[1][0]
		_tri(paint, stroke.xf, -y - z, y - z, y + z, Vector3.RIGHT)
		_tri(paint, stroke.xf, -y - z, y + z, -y + z, Vector3.RIGHT)


## A hinged personnel door with a sight glass and a two-piece locking bar.
## The 2.1 metre leaf opens inside a recessed seal, independently of the
## much larger sliding leaves.
static func _emit_wicket(sf: Dictionary, xf: Transform3D) -> void:
	var base := _panel_loop(2.88, 2.24, -0.09)
	var rim := _panel_loop(2.67, 2.07, 0.31)
	var seal := _panel_loop(2.31, 1.67, 0.31)
	var bed := _panel_loop(2.18, 1.53, 0.065)
	_panel_band(_surf(sf, "metal"), xf, base, rim)
	_panel_band(_surf(sf, "accent"), xf, rim, seal)
	_panel_band(_surf(sf, "dark"), xf, seal, bed)
	_sheet(sf, xf, "hull3", 2.1, 1.41, 0.11)
	var pane := xf.translated_local(Vector3(0.49, 0.12, -0.05))
	_emit_box(sf, "dark", pane, Vector3(0.4, 0.09, 0.58), true)
	_emit_box(sf, "light_white", pane.translated_local(Vector3.UP * 0.046), Vector3(0.14, 0.018, 0.26), true)
	for s: float in [-1, 1]:
		var hinge := xf.translated_local(Vector3(s * 0.65, 0.24, 0.71))
		_emit_box(sf, "hull2", hinge, Vector3(0.28, 0.28, 0.36), true)
		var foot := xf.translated_local(Vector3(-0.18, 0.18, -0.42 + s * 0.16))
		_emit_box(sf, "metal", foot, Vector3(0.1, 0.16, 0.08), true)
	_emit_box(sf, "stripe", xf.translated_local(Vector3(-0.18, 0.26, -0.42)), Vector3(0.08, 0.075, 0.48), true)


## The door leaves ride beneath the fixed lintel. Short staggered sheets
## are individually replaceable without disturbing the centre gasket.
static func _emit_shutters(sf: Dictionary, xf: Transform3D) -> void:
	for s: float in [-1, 1]:
		var leaf := xf.translated_local(Vector3.UP * 2.15)
		for i in 4:
			var z: float = [2.95, 6.5, 11.5, 15.57][i]
			var length: float = [1.55, 4.28, 4.28, 2.22][i]
			var joint := s * (3.3 if i % 2 else -1.7)
			for end: float in [-1, 1]:
				var width := 8.55 - end * joint
				var at := leaf.translated_local(Vector3(joint + end * width * 0.5, 0, s * z))
				var rise := 0.32 if end < 0 else 0.46
				_sheet(sf, at, "hull" if i == 0 or end == s else "metal", width - 0.37, length, rise)
				if i == 1 and end == s:
					var door := at.translated_local(Vector3.UP * rise)
					if xf.basis.x.y < 0:
						door = door.rotated_local(Vector3.UP, PI)
					_emit_wicket(sf, door)
				elif i == 2 and end == s:
					_lid_detail(sf, at.translated_local(Vector3.UP * rise), width - 0.5, length)
					var mark := at * Vector3(-end * 2.21, rise, 0)
					_cover_mark(sf, mark, xf.basis.y, "01" if s < 0 else "02", 1.57)
		# A narrow line of sight to the recessed seal between the leaves.
		for x: float in [-6.8, -2.3, 2.3, 6.8]:
			var shoe := leaf.translated_local(Vector3(x, 0.36, s * 1.04))
			_sheet(sf, shoe, "hull2", 3.94, 0.87, 0.23)
			_emit_box(sf, "stripe", shoe.translated_local(Vector3(1.36, 0.24, 0)), Vector3(0.22, 0.05, 0.73), true)


## Return an overhanging sheet to the pressure wall at both ends. The folded
## lip hides the top seam of the glass. A shorter lower sill catches the sun.
static func _gallery_shade(sf: Dictionary, xf: Transform3D, length: float, edge: float) -> void:
	var hood := edge > 0
	var skin := _surf(sf, "hull")
	var under := _surf(sf, "hull2")
	var profile := [Vector2(2.65, -0.18), Vector2(2.24, 0.63), Vector2(1.39, 1.48),
		Vector2(0.97, 1.48), Vector2(0.91, 1.17), Vector2(1.09, 1.08), Vector2(1.09, -0.18)]
	var prev := PackedVector3Array()
	for stop: float in [-length * 0.5, -length * 0.5 + 2.3, length * 0.5 - 3.7, length * 0.5]:
		var end := absf(stop) == length * 0.5
		var ring := PackedVector3Array()
		for p: Vector2 in profile:
			var x := p.x if hood else 1.0 + (p.x - 1.0) * 0.52
			var y := p.y * (1.0 if hood else 0.48)
			ring.append(Vector3(edge * x, -0.04 if end else y, stop))
		if not prev.is_empty():
			for i in range(1, profile.size()):
				var out := (ring[i] - ring[i - 1]).cross(Vector3.BACK) * edge
				var finish := skin if i < 4 else under
				_tri(finish, xf, prev[i - 1], ring[i - 1], ring[i], out)
				_tri(finish, xf, prev[i - 1], ring[i], prev[i], out)
		prev = ring


## An open landing at the sill of the small door. Local X runs up the wall,
## Y reaches out from it. Leave a gap at the end of the handrail for access.
static func _emit_landing(sf: Dictionary, door: Transform3D) -> void:
	var at := door.translated_local(Vector3(-1.23, 0, 0))
	var deck := at.translated_local(Vector3(-0.09, 0.93, 0))
	_emit_box(sf, "hull2", deck, Vector3(0.18, 2.03, 3.73), true)
	_emit_box(sf, "stripe", at.translated_local(Vector3(0, 1.96, 0)), Vector3(0.18, 0.1, 3.79), true)
	# Small raised treads and folded, tapered brackets under the grating.
	for i in 9:
		var p := at.translated_local(Vector3(0, 1.07, (i - 4) * 0.39))
		_emit_box(sf, "metal", p, Vector3(0.05, 1.62, 0.24), true)
	for offset: float in [-1.53, 0.66]:
		var foot := at.translated_local(Vector3(-0.18, 0, offset))
		var brace := foot * Transform3D(Basis(Vector3.LEFT, Vector3.BACK, Vector3.UP), Vector3.ZERO)
		_emit_loft(sf, {"xf": brace, "chamfer": 0.0,
			"round": 0, "mat": "hull3", "sections": [[-0.05, 0.78, 0.14, 0, 0.39], [1.81, 0.1, 0.14, 0, 0.05]]}, true)
		_emit_box(sf, "metal", at.translated_local(Vector3(0.47, 1.96, offset)), Vector3(1.08, 0.085, 0.085), true)
	var rail := at.translated_local(Vector3(1, 1.96, -0.435))
	_emit_box(sf, "stripe", rail, Vector3(0.085, 0.085, 2.3), true)
	_emit_box(sf, "metal", rail.translated_local(Vector3.LEFT * 0.47), Vector3(0.052, 0.052, 2.22), true)
	# Recess the reader beside the latch, within reach from the grating.
	var cabinet := at.translated_local(Vector3(1.24, 0, -1.52))
	_sheet(sf, cabinet, "hull3", 1.48, 0.66, 0.19)
	_emit_box(sf, "dark", cabinet.translated_local(Vector3(0.13, 0.19, 0)), Vector3(0.85, 0.085, 0.53), true)
	_emit_box(sf, "stripe", cabinet.translated_local(Vector3(0.34, 0.24, 0)), Vector3(0.11, 0.035, 0.33), true)
	_emit_box(sf, "metal", cabinet.translated_local(Vector3(-0.14, 0.26, 0)), Vector3(0.14, 0.12, 0.29), true)
	var tag := at.translated_local(Vector3(1.24, 0, -2.83))
	_sheet(sf, tag, "hull", 0.98, 1.44, 0.075)
	_cover_mark(sf, tag * Vector3(0, 0.075, 0), tag.basis.y,
		"A1" if tag.basis.y.x < 0 else "A2", 0.57)


## The service deck has a canted, overhanging upper hood. Three conduits
## return to the overhead through the exposed part of the forward wall.
static func _emit_service_deck(sf: Dictionary, xf: Transform3D) -> void:
	var side := signf(-xf.basis.y.x)
	for signum: float in [-1, 1]:
		var wall := xf.translated_local(Vector3(signum * 15.96, 28, 0))
		for edge: float in [-1, 1]:
			# End the rolled edges before each interruption in the window row.
			if side == signum:
				_gallery_shade(sf, wall.translated_local(Vector3.FORWARD * 73), 37.0, edge)
				_gallery_shade(sf, wall.translated_local(Vector3.FORWARD * 109.5), 14.5, edge)
			else:
				_gallery_shade(sf, wall.translated_local(Vector3.FORWARD * 69), 16.0, edge)
				_gallery_shade(sf, wall.translated_local(Vector3.FORWARD * 117), 30.0, edge)
	# Turn the casing into a stepped end cap at the leading bulkhead.
	for i in 3:
		var end := xf.translated_local(Vector3((i - 1) * 4.12, 29.48, -90.8))
		_sheet(sf, end, "hull3" if i == 1 else "hull2", 3.63, 3.88, 0.71)
		if i == 1:
			_lid_detail(sf, end.translated_local(Vector3.UP * 0.71), 3.63, 3.88)
	for z: float in [-82, -66]:
		var bay := xf.translated_local(Vector3(0, 31.35, z))
		var base := _panel_loop(12.85, 10.88, -0.32)
		var rim := _panel_loop(12.35, 10.37, 1.62)
		var opening := _panel_loop(10.82, 8.98, 1.62)
		var back := _panel_loop(10.35, 8.52, -0.03)
		_panel_band(_surf(sf, "hull2"), bay, base, rim)
		_panel_band(_surf(sf, "hull"), bay, rim, opening)
		_panel_band(_surf(sf, "metal"), bay, opening, back)
		if z == -82:
			# Cut-outs follow the conduits where they turn into the deck.
			for i in 3:
				var line := bay.translated_local(Vector3(0, 0.52 + i * 0.085, -2.7 + 0.66 * i))
				var sections := []
				for p: Vector2 in [Vector2(-5.6, 0), Vector2(-2.7, 0), Vector2(-2.41, -0.08),
						Vector2(-1.64, -0.78), Vector2(-1.33, -0.87), Vector2(5.6, -0.87)]:
					sections.append([p.x, 0.38, 0.38, 0, p.y])
				var sweep := line.rotated_local(Vector3.UP, PI * 0.5)
				_emit_loft(sf, {"xf": sweep, "sections": sections, "open": true, "round": 7,
					"chamfer": 0.0, "mat": "metal" if i != 1 else "stripe", "smooth_sweep": true})
			for x: float in [-3.6, 3.2]:
				var shoe := bay.translated_local(Vector3(x, 0.49, -1.56))
				_emit_box(sf, "hull3", shoe, Vector3(0.27, 1.04, 4.1), true)
			_sheet(sf, bay.translated_local(Vector3(0, 0, 2.15)), "hull", 9.72, 3.76, 1.22)
			var shroud := bay.translated_local(Vector3(side * 3, 1.16, 0))
			_sheet(sf, shroud, "hull3", 3.46, 7.79, 0.55)
			_lid_detail(sf, shroud.translated_local(Vector3.UP * 0.55), 3.46, 7.79)
		else:
			_sheet(sf, bay.translated_local(Vector3(-side * 3.1, 0, 0)), "hull", 3.58, 8.01, 0.85)
			_sheet(sf, bay.translated_local(Vector3(side * 1.95, 0, 0)), "hull2", 5.8, 8.07, 0.46)
			var door := bay.translated_local(Vector3(side * 0.62, 0.46, side * 1.98))
			if side < 0:
				door = door.rotated_local(Vector3.UP, PI)
			_emit_wicket(sf, door)
			_emit_landing(sf, door)
			_emit_gallery(sf, bay.translated_local(Vector3(side * 3.32, 0.46, 0)), 3)
			_lid_detail(sf, bay.translated_local(Vector3(-side * 3.1, 0.85, 0)), 3.58, 8.01)


## The pod skin rises only ten centimetres across its long flat. The
## inspection sheets sit outboard, leaving the central deck unobstructed.
static func _emit_pod_deck(sf: Dictionary, xf: Transform3D) -> void:
	var deck := xf.translated_local(Vector3(0, 64.55, 124)).rotated_local(Vector3.RIGHT, -atan(0.1 / 49))
	for side: float in [-1, 1]:
		var at := deck.translated_local(Vector3(side * 5.37, 0, 0))
		var joint := 2.4 * side
		_sheet(sf, at.translated_local(Vector3.BACK * (joint - 14) * 0.5), "hull", 4.32, 13.51 + joint, 0.47)
		_sheet(sf, at.translated_local(Vector3.BACK * (joint + 13) * 0.5), "hull2", 4.32, 12.5 - joint, 0.28)
		_sheet(sf, at.translated_local(Vector3(0, 0.14, joint)), "metal", 4.6, 3.06, 0.62)
		if side > 0:
			_lid_detail(sf, at.translated_local(Vector3(0, 0.76, joint)), 4.6, 3.06)


## An exposed walkway between the lip of a projecting hood and a narrow
## sill. The open span stays clear under the cantilever. Crew decks have
## a glazed wall, machinery decks carry the two exposed supply lines.
static func _emit_inspection_walk(sf: Dictionary, xf: Transform3D, span: float, glazed: bool) -> void:
	var h := span * 0.5
	_emit_box(sf, "dark", xf.translated_local(Vector3.DOWN * 0.19), Vector3(6.8, 1.12, span - 2), true)
	var wall := xf.translated_local(Vector3(0.13, 0.36, -1.92))
	if glazed:
		_emit_gallery(sf, wall, floori((span - 9.2) / 1.8))
	else:
		_emit_service_trench(sf, wall, span - 8.0)
	var cabinet := xf.translated_local(Vector3(0, 0.34, h - 3.38))
	_sheet(sf, cabinet, "hull3", 3.56, 4.15, 1.37)
	_lid_detail(sf, cabinet.translated_local(Vector3.UP * 1.37), 3.56, 4.15)
	# The flared upper rail turns down over the wall. Its tapered
	# leading end projects beyond the sill to break the rectangular edge.
	_emit_loft(sf, {"xf": xf, "mat": "hull", "round": 0, "chamfer": 0.38, "sections": [
		[-h - 2.9, 1.5, 1.9, 0.14, 2.67], [-h + 2.33, 2.95, 4.5, 1.38, 3.12],
		[h - 6, 3.81, 5.88, 1.97, 3.72], [h + 0.87, 1.58, 2.52, 0.59, 2.54]]}, true)
	_emit_loft(sf, {"xf": xf, "mat": "hull3", "round": 0, "chamfer": 0.52, "sections": [
		[-h + 0.3, 1.86, 1.7, 0.24, -2.6], [-h + 4, 1.36, 3.84, 1.32, -2.8],
		[h - 4, 1.31, 3.84, 1.32, -2.8], [h, 2.13, 2.57, 0.62, -2.35]]}, true)
	var overhang := xf.translated_local(Vector3(1.94, 3.56, -1.73))
	overhang = overhang.rotated_local(Vector3.RIGHT, -atan(1.28 / (span - 8.33)))
	_sheet(sf, overhang, "hull2", 1.43, span - 8.68, 0.21)
	_emit_box(sf, "metal", overhang.translated_local(Vector3(-0.48, 0.22, 0)),
		Vector3(0.14, 0.123, span - 9.3), true)
	# The rail is one metre off the deck. Its uprights are embedded
	# in the outer lip. Short metal knees descend behind it to the wall.
	var length := span - 9
	var steps := ceili(length / 3.24)
	for i in steps + 1:
		var z := length * (float(i) / steps - 0.5)
		_emit_box(sf, "metal", xf.translated_local(Vector3(-1.67, 2.91, z)), Vector3(1.16, 0.117, 0.112), true)
		if i % 3 == 0:
			var knee := xf.translated_local(Vector3(-2.97, 1.48, z)).rotated_local(Vector3.BACK, -0.49)
			_emit_box(sf, "hull2", knee, Vector3(0.53, 4.05, 0.41), true)
	_emit_box(sf, "stripe", xf.translated_local(Vector3(-1.13, 2.91, 0)), Vector3(0.134, 0.141, length + 0.1), true)
	for z: float in [-h + 1.19, h - 1.12]:
		_emit_box(sf, "hull2", xf.translated_local(Vector3(0, 0.84, z)), Vector3(6.19, 2.8, 1.11), true)


## Rolled covers on either side of the deep expansion slot behind the
## Truman's collar. The steel ribs enter both seats independently.
static func _emit_expansion_joint(sf: Dictionary, xf: Transform3D) -> void:
	var metal := _surf(sf, "metal")
	var liner := _surf(sf, "dark")
	var plate := _surf(sf, "hull3")
	_turn_profile(xf, 1.0, 48, PackedVector2Array([
		Vector2(34, 9), Vector2(38.3, 6.8), Vector2(39.2, 5.9), Vector2(39.2, 4.87),
		Vector2(36.23, 4.46), Vector2(36.23, 2.56), Vector2(37.28, 2.18),
		Vector2(37.28, 1.49), Vector2(35.7, 1.11), Vector2(35.7, -4.3),
		Vector2(37.81, -4.77), Vector2(37.81, -5.62), Vector2(34, -7.5)]),
		[plate, metal, plate, metal, liner, metal, plate, metal, liner, metal, plate, metal])
	for i in 24:
		var seat := xf.rotated_local(Vector3.BACK, TAU * i / 24.0)
		var edge := seat.translated_local(Vector3(0, 37.68, 0))
		if i % 3 == 0:
			_sheet(sf, edge, "hull2", 4.83, 12.31, 2.11)
			_sheet(sf, edge.translated_local(Vector3(0, 2.1, -1.6)), "hull", 3.25, 5.16, 0.44)
		else:
			_emit_box(sf, "metal", edge, Vector3(1.25, 4.22, 10.45), true)
			_emit_box(sf, "stripe", edge.translated_local(Vector3(0, 2.1, 1.76)), Vector3(1.31, 0.21, 1.01), true)
		for x: float in [3.45, 4.51]:
			var pipe := seat.translated_local(Vector3(x, 36.08, -1.61))
			_emit_loft(sf, {"xf": pipe, "round": 6, "chamfer": 0.0, "mat": "metal", "open": true,
				"sections": [[-3.59, 0.58, 0.58, 0, 0], [3.56, 0.58, 0.58, 0, 0]]})


## Eight edges around a panel on the local XZ mounting plane. A clipped
## leading corner and a narrower trailing end catch the sun as the hull rolls.
static func _panel_loop(w: float, l: float, height: float, dz := 0.0) -> PackedVector3Array:
	var x := w * 0.5
	var a := dz - l * 0.5
	var b := dz + l * 0.5
	var r := minf(w, l) * 0.16
	return PackedVector3Array([
		Vector3(-x + r, height, a), Vector3(x - r, height, a),
		Vector3(x, height, a + r), Vector3(x, height, b - r * 1.7),
		Vector3(x - r * 0.7, height, b), Vector3(-x + r * 0.7, height, b),
		Vector3(-x, height, b - r * 1.7), Vector3(-x, height, a + r)])


## Join successive loops from the outside inward. Consistent winding follows
## the walls down into the opening as well as up over the beveled shoulder.
static func _panel_band(sf: Array, xf: Transform3D, a: PackedVector3Array, b: PackedVector3Array) -> void:
	for i in 8:
		var j := (i + 1) % 8
		var out := (b[i] - a[i]).cross(a[j] - a[i])
		_tri(sf, xf, a[i], b[i], a[j], out)
		_tri(sf, xf, a[j], b[i], b[j], out)


## A flush receiver, two feet and the raised bail of a handhold. In front
## of it a painted triangular service mark and three inventory bars.
## The grip and lettering stay within the parent lid's mounting footprint.
static func _lid_detail(sf: Dictionary, xf: Transform3D, w: float, l: float) -> void:
	var u := minf(0.34, minf(w, l) * 0.145)
	if u < 0.061:
		return
	var grip := xf.translated_local(Vector3(0.0, 0.0, 0.23 * l))
	_emit_box(sf, "dark", grip, Vector3(2.41,0.073,0.83) * u)
	for side: float in [-1.0,1.0]:
		var at := grip.translated_local(Vector3(0.86 * side,0.19,0) * u)
		_emit_box(sf,"metal",at,Vector3(0.36,0.38,0.56) * u)
	var rail := grip.translated_local(Vector3.UP * (0.371 * u))
	_emit_box(sf,"hull3",rail,Vector3(2.07,0.15,0.23) * u)
	var tag := xf.translated_local(Vector3(-0.24 * w,0.035 * u,-0.29 * l))
	var paint := _surf(sf, "stripe")
	_tri(paint, tag, Vector3(-0.42,0,0.32) * u, Vector3(0.42,0,0.32) * u, Vector3(0,0,-0.43) * u, Vector3.UP)
	for j in 3:
		var x := Vector3.RIGHT * (1.45 - 0.29 * j) * u
		var z := Vector3.BACK * (0.115 * u)
		var a := Vector3(0.61,0,-0.3+j*0.23) * u
		_tri(paint,tag,a,a+x,a+z,Vector3.UP)
		_tri(paint,tag,a+z,a+x,a+x+z,Vector3.UP)


## Unequal overlapping armor scales with a dark undercut and a rolled edge.
static func _emit_armor_plates(surfaces: Dictionary, xf: Transform3D, mat: String, w: float, l: float, h: float) -> void:
	var shell := _surf(surfaces, mat)
	var dark := _surf(surfaces, "dark")
	for aft in 2:
		var z := l * (0.27 if aft else -0.21)
		var span := l * (0.46 if aft else 0.58)
		var lift := h * (0.74 if aft else 1.0)
		var base := _panel_loop(w * 0.94, span, -h * 0.1, z)
		var shoulder := _panel_loop(w, span - h * 0.2, lift * 0.62, z)
		var rim := _panel_loop(w - h * 0.8, span - h, lift, z)
		_panel_band(dark, xf, base, shoulder)
		_panel_band(shell, xf, shoulder, rim)
		for i in range(1, 7):
			_tri(shell, xf, rim[0], rim[i], rim[i + 1], Vector3.UP)
		if aft == 0:
			_lid_detail(surfaces, xf.translated_local(Vector3(0,lift,z)), w - h * 0.8, span - h)


## A raised armored surround with a real recessed well, bolted cover or
## angled louver bank. All parts stay in the parent section's mesh buckets.
static func _emit_service_bay(surfaces: Dictionary, xf: Transform3D, w: float, l: float, h: float, pattern: int) -> void:
	var vents := pattern < 2
	var shell := _surf(surfaces, "hull3" if pattern == 2 else "hull2")
	var metal := _surf(surfaces, "metal")
	var dark := _surf(surfaces, "dark")
	var dz := l * (-0.18 if pattern == 1 else 0.18)
	var slot := minf(w * 1.35, l * 0.46)
	var base := _panel_loop(w, l, -h * 0.13)
	var shoulder := _panel_loop(w * 0.98, l - h * 0.22, h * 0.66)
	var rim := _panel_loop(w - h * 0.85, l - h * 1.12, h)
	var lip := _panel_loop(w * 0.68, slot, h, dz)
	var bed := _panel_loop(w * 0.6, slot - h * 0.36, h * 0.41, dz)
	_panel_band(dark, xf, base, shoulder)
	_panel_band(shell, xf, shoulder, rim)
	_panel_band(shell, xf, rim, lip)
	_panel_band(metal, xf, lip, bed)
	for i in range(1, 7):
		_tri(dark, xf, bed[0], bed[i], bed[i + 1], Vector3.UP)
	if vents:
		var pitch := (slot - h * 0.52) / 6.0
		for i in 6:
			var z := dz + (i - 2.5) * pitch
			var a := Vector3(-w * 0.34, h * 0.52, z - pitch * 0.36)
			var b := Vector3(-w * 0.34, h * 0.91, z + pitch * 0.36)
			var across := Vector3.RIGHT * (w * 0.68)
			_tri(metal, xf, a, b, a + across, Vector3.UP)
			_tri(metal, xf, a + across, b, b + across, Vector3.UP)
			var fold := b - Vector3.UP * (h * 0.15)
			_tri(metal, xf, b, fold, b + across, Vector3.BACK)
			_tri(metal, xf, b + across, fold, fold + across, Vector3.BACK)
	else:
		_emit_box(surfaces, "hull", xf.translated_local(Vector3(0, h * 0.62, dz)),
			Vector3(w * 0.49, h * 0.47, slot * 0.69))
		for side: float in [-1.0, 1.0]:
			_emit_box(surfaces, "metal", xf.translated_local(Vector3(w * side * 0.24, h * 0.84, dz)),
				Vector3(w * 0.13, h * 0.37, slot * 0.17))
	# A contrasting latch is visible on the blank end of the cover.
	var latch := xf.translated_local(Vector3(0, h * 1.05, -dz * 1.33))
	_emit_box(surfaces, "metal", latch, Vector3(w * 0.47, h * 0.21, h * 0.4))


## Turn a sheet profile around the drive axis. Coordinates are (radius,
## distance aft) in units of the reference radius. Walk from the inside out
## so that the face normals follow the rolled edge all the way around.
static func _turn_profile(xf: Transform3D, radius: float, sides: int, profile: PackedVector2Array, bands: Array) -> void:
	assert(profile.size() == bands.size() + 1)
	var axis := Vector3.BACK
	var a := Vector3.RIGHT
	for i in sides:
		var angle := TAU * ((i + 1) % sides) / sides
		var b := Vector3(cos(angle), sin(angle), 0.0)
		var p := radius * (profile[0].x * a + profile[0].y * axis)
		var q := radius * (profile[0].x * b + profile[0].y * axis)
		for j in bands.size():
			var end := profile[j + 1]
			var r := radius * (end.x * a + end.y * axis)
			var s := radius * (end.x * b + end.y * axis)
			var step := end - profile[j]
			var n0 := axis * step.x - a * step.y
			var n1 := axis * step.x - b * step.y
			_tri(bands[j], xf, p, q, s, n0, n0, n1, n1)
			_tri(bands[j], xf, p, s, r, n0, n0, n1, n0)
			p = r
			q = s
		a = b


## The structural stern plate can overlap the start of an engine bell.
## Seat the visible backing plate inside the flare. The exhaust source,
## first ring and drive mount stay at their authored positions.
static func _liner_seat(secs: Array) -> float:
	return lerpf(secs[0][0], secs[-1][0], 0.31)


## Root tiles lap the dished chamber. Each raised edge returns to its
## bed in shadow. The offsets clock the hottest sectors around a cluster.
static func _liner_tiles(xf: Transform3D, radius: float, sides: int, phase: int,
		liner: Array, oxide: Array, groove: Array) -> void:
	var arc := TAU / sides
	for i in sides:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, i * arc)
		var b := a.rotated(Vector3.BACK, 0.87 * arc)
		var k := (i + phase) % 7
		var lip := 0.032 if k == 2 else 0.0
		var u := radius * (0.47 * a + (0.086 + lip) * Vector3.BACK)
		var v := radius * (0.47 * b + 0.071 * Vector3.BACK)
		var w := radius * (0.84 * a.rotated(Vector3.BACK, 0.26 * arc) + (0.164 + lip) * Vector3.BACK)
		var z := radius * (0.84 * b.rotated(Vector3.BACK, 0.26 * arc) + 0.115 * Vector3.BACK)
		var drop := radius * 0.103 * Vector3.BACK
		var face := oxide if k == 1 or k == 2 else liner
		_tri(face, xf, u, w, v, Vector3.BACK)
		_tri(face, xf, v, w, z, Vector3.BACK)
		var tangent := a.cross(Vector3.BACK)
		_tri(groove, xf, u, w, u - drop, tangent)
		_tri(groove, xf, w, w - drop, u - drop, tangent)
		_tri(liner, xf, w, z, w - drop, a)
		_tri(liner, xf, z, z - drop, w - drop, a)


## A row of folded refractory panels. Follow the actual wall profile
## and roll each free end back into the dark outer shell. The staggered
## joint reveals the backing at a different depth in adjacent panels.
static func _liner_row(xf: Transform3D, secs: Array, a: Vector3, b: Vector3,
		front: float, back: float, inset: float, tile: Array, edge: Array, groove: Array) -> void:
	var r0: float = ShipDefs.hull_extent(secs, front)[0] * 0.5
	var r1: float = ShipDefs.hull_extent(secs, back)[0] * 0.5
	var pa := a * (r0 - inset) + Vector3.BACK * front
	var pb := b * (r0 - inset) + Vector3.BACK * front
	var qa := a * (r1 - inset) + Vector3.BACK * back
	var qb := b * (r1 - inset) + Vector3.BACK * back
	var inward := -(a + b).normalized()
	var tangent := inward.cross(Vector3.BACK)
	_tri(tile, xf, pa, pb, qa, inward)
	_tri(tile, xf, qa, pb, qb, inward)
	_tri(groove, xf, pa, qa, qa + a * inset, -tangent)
	_tri(groove, xf, pa, qa + a * inset, pa + a * inset, -tangent)
	var ret := Vector3.BACK * (0.29 * inset)
	_tri(edge, xf, qa, qb, qa + a * inset + ret, Vector3.BACK)
	_tri(edge, xf, qb, qb + b * inset + ret, qa + a * inset + ret, Vector3.BACK)


static func _emit_liner(surfaces: Dictionary, part: Dictionary) -> void:
	var secs: Array = part.sections
	var xf: Transform3D = part.xf
	var radius: float = secs[-1][1] * 0.5
	var sides: int = part.round
	var rim: float = secs[-1][0]
	var seat := _liner_seat(secs)
	var depth := rim - seat
	var bore: float = ShipDefs.hull_extent(secs, seat)[0] * 0.5
	var metal := _surf(surfaces, "metal")
	var liner := _surf(surfaces, "engine")
	var oxide := _surf(surfaces, "oxide")
	var charred := _surf(surfaces, "scorched")
	var groove := _surf(surfaces, "dark")
	# Keep the silhouette, the throat recess and the dark backing at
	# fleet distance. Only the thin overlaps and clips need to drop out.
	_turn_profile(xf.translated_local(Vector3.BACK * rim), radius, sides * 2,
		PackedVector2Array([Vector2(0.921, -0.091), Vector2(0.933, 0.015), Vector2(0.953, 0.033),
			Vector2(0.976, 0.033), Vector2(0.986, 0.012), Vector2(1.018, 0.014),
			Vector2(1.026, -0.061), Vector2(0.921, -0.091)]),
		[charred, liner, oxide, groove, liner, liner, charred])
	var root := xf.translated_local(Vector3.BACK * seat)
	var rise := minf(1.0, depth / bore)
	_turn_profile(root, bore, sides * 2,
		PackedVector2Array([Vector2(0.23, -0.012), Vector2(0.25, 0.186 * rise),
			Vector2(0.284, 0.219 * rise), Vector2(0.339, 0.219 * rise), Vector2(0.411, 0.038 * rise),
			Vector2(0.49, 0.028 * rise), Vector2(0.838, 0.017 * rise),
			Vector2(0.872, 0.11 * rise), Vector2(0.94, 0.137 * rise), Vector2(1.0, 0.0)]),
		[groove, liner, oxide, charred, liner, groove, charred, liner, groove])
	var layers := [liner, oxide, charred, metal, groove]
	var starts := PackedInt32Array()
	for layer: Array in layers:
		starts.append(layer[0].size())
	var phase := posmod(roundi(xf.origin.x * 1.67 + xf.origin.y * 2.47 + rim * 0.17), sides)
	_liner_tiles(root.scaled_local(Vector3(1, 1, rise)), bore, sides, phase, charred, liner, groove)
	var arc := TAU / sides
	for i in sides:
		var angle := arc * (i + 0.5)
		var radial := Vector3(cos(angle), sin(angle), 0)
		var a := radial.rotated(Vector3.BACK, 0.07 * arc)
		var b := radial.rotated(Vector3.BACK, 0.95 * arc)
		var k := (i + phase) % 7
		var cut := seat + depth * (0.47 + 0.086 * (k % 3))
		var inset := minf(radius * 0.063, depth * 0.13)
		_liner_row(xf, secs, a, b, seat, cut, inset, charred if k != 4 else liner,
			oxide if k == 3 or k == 4 else liner, groove)
		_liner_row(xf, secs, a, b, cut + depth * 0.037, rim - depth * 0.08, inset * 0.77,
			liner if k in [0, 3, 5] else charred, liner, groove)
		if k == 0 or k == 3 or k == 6:
			# Raised clips bridge the overlapping root panels.
			var clip := root.rotated_local(Vector3.BACK, angle).scaled_local(Vector3(bore, bore, bore * rise))
			_emit_box(surfaces, "engine", clip.translated_local(Vector3(0.798, 0, 0.139)), Vector3(0.137, 0.072, 0.08), true)
			_emit_box(surfaces, "oxide", clip.translated_local(Vector3(0.817, 0, 0.18)), Vector3(0.05, 0.041, 0.013), true)
		# Saddle the edge with a tapered keeper and a metal tongue.
		var lock := Transform3D(Basis(Vector3.BACK, angle), radial * radius + Vector3.BACK * rim)
		var keeper := [[-0.112, 0.082, 0.101, 0, 0], [-0.014, 0.080, 0.105, 0, 0.018],
			[0.043, 0.047, 0.081, 0, 0.008]]
		var mount := xf * lock.scaled_local(Vector3.ONE * radius)
		_emit_loft(surfaces, {"sections": keeper, "xf": mount, "round": 0, "chamfer": 0.0, "mat": "engine"}, true)
		_emit_box(surfaces, "metal", mount.translated_local(Vector3(0.011, 0, 0.043)), Vector3(0.022, 0.052, 0.009), true)
	for i in layers.size():
		_mark_detail(layers[i], starts[i], layers[i][0].size())


## Surface-mounted equipment covers. The foot follows the slope between
## the two mounting points and the outer bevel catches grazing light.
static func _emit_greebles(surfaces: Dictionary, part: Dictionary, rng: RandomNumberGenerator, length: float,
		mats: Array, reserved: Array[AABB], fabricated: bool) -> void:
	var secs: Array = part.sections
	var z0: float = secs[0][0]
	var span: float = secs.back()[0] - z0
	var xf: Transform3D = part.xf
	var scale_length := minf(length, 115.0) if fabricated else length
	for i in part.greeble:
		var z := z0 + span * rng.randf_range(0.12, 0.92)
		var sz := scale_length * rng.randf_range(0.006, 0.022)
		var w := sz * rng.randf_range(0.6, 2.0)
		var h := sz * rng.randf_range(0.25, 0.6)
		var l := minf(sz * rng.randf_range(0.8, 3.0), span * 0.14)
		var face := rng.randi() % 4
		var offset := rng.randf_range(-0.80, 0.80) * (1.0 - float(part.chamfer))
		var roll := rng.randf()
		var key: String = mats[0] if roll < 0.55 else (mats[1] if roll < 0.75 else mats[2])
		var normal: Vector3 = [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT][face]
		var across := normal.cross(Vector3.BACK)
		var front := z - l * 0.5
		var back := z + l * 0.5
		if fabricated:
			var start := ShipDefs.hull_extent(secs, front)
			var end := ShipDefs.hull_extent(secs, back)
			var width := minf(start[0], end[0])
			var height := minf(start[1], end[1])
			if part.round > 0:
				# Snap to the centre of a real facet. The cosine is the
				# apothem, not the outer radius. Scale the two tangent
				# components independently on elliptical sections.
				var step := TAU / float(part.round)
				var angle := atan2(normal.y, normal.x) - atan(offset)
				angle = (floorf(angle / step) + 0.5) * step
				normal = Vector3(cos(angle), sin(angle), 0) * cos(step * 0.5)
				across = Vector3(normal.y * (start[0] + end[0]), -normal.x * (start[1] + end[1]), 0).normalized()
				offset = 0.0
				w = minf(w, minf(width, height) * sin(step * 0.5) * 0.93)
			else:
				# Keep the entire foot inside the flat, even at the narrow
				# end of a taper. Preserve the original random sequence.
				var span_across := width if face < 2 else height
				var cut := minf(width, height) * float(part.chamfer)
				w = minf(w, (span_across - cut) * 0.85)
				var limit := maxf(0.0, 1.0 - (cut + w) / maxf(0.01, span_across))
				offset = clampf(offset, -limit, limit)
			if w < 0.12:
				continue
			if length > 65.0:
				h = minf(0.49, minf(h, minf(w, l) * 0.36))
			else:
				h = minf(h, minf(w, l) * 0.63)
		var a := _foot(secs, front, normal, across, offset)
		var b := _foot(secs, back, normal, across, offset)
		var up := (b - a).cross(across).normalized()
		var base := xf * Transform3D(Basis(across, up, across.cross(up)), (a + b) * 0.5)
		# Don't bridge a corner on a strongly tapered nose.
		var mid := _foot(secs, z, normal, across, offset)
		if absf(up.dot(mid - (a + b) * 0.5)) > h * 0.27:
			continue
		if not _fits(reserved, base, w, h, l, fabricated):
			continue
		# Thin folded sheets fill the gaps between the larger fittings.
		if fabricated and length > 130.0 and i % 2 == 0:
			_sheet(surfaces, base, key, w * 0.89, l * 0.89, h * 0.8)
			continue
		# Break up the larger featureless covers. The slatted heat sinks
		# and recessed inspection wells follow the same mounting plane.
		if minf(l, w) > 0.48 and i % 5 in [1, 2, 4]:
			_emit_service_bay(surfaces, base, w, l, minf(h, minf(l, w) * 0.26), i % 3)
			continue
		var outer := _panel_loop(w, l, -h * 0.17)
		var shoulder := _panel_loop(w, l, h * 0.64)
		var lid := _panel_loop(w * 0.86, l * 0.88, h)
		var skin := _surf(surfaces, key)
		_panel_band(_surf(surfaces, "dark"), base, outer, shoulder)
		_panel_band(skin, base, shoulder, lid)
		for j in range(1, 7):
			_tri(skin, base, lid[0], lid[j], lid[j + 1], Vector3.UP)
		if i % 3 == 0:
			_lid_detail(surfaces, base.translated_local(Vector3.UP*h), w*0.86, l*0.88)


static func _foot(sections: Array, z: float, normal: Vector3, across: Vector3, t: float) -> Vector3:
	var e := ShipDefs.hull_extent(sections, z)
	var extent := Vector3(e[0], e[1], 0.0) * 0.5
	return Vector3(e[3], e[2], z) + extent * (normal + across * t)


# --- Materials -------------------------------------------------------------

## The window strips in the plans follow the pressure hull. The final
## skin may be several metres farther out, and some decks run behind
## another section. Only install whole panes on a clear, continuous face.
const PANE := 1.8


static func _fit_windows(def: Dictionary, lay: Dictionary, strips: Array[int],
		fittings: Array, shell: TriangleMesh, ports: Array[Dictionary]) -> void:
	# Paint sits flush with the shell, so a flatness test alone can seat
	# a pressure window across a letter. Reserve each complete word once.
	var avoid: Array[AABB] = []
	for part: Dictionary in def.parts:
		if part.has("stencil") and not avoid.has(part.stencil):
			avoid.append(part.stencil)
	for jet: Dictionary in ports:
		var end: Vector3 = jet.pos + jet.dir * clampf(def.length * 0.082, 3.4, 24.0)
		avoid.append(AABB(jet.pos, Vector3.ZERO).expand(end).grow(jet.radius * 2.8))
	var occupied := {}
	for index: int in strips:
		var part: Dictionary = def.parts[index]
		var sf: Dictionary = fittings[lay.part_section[index]]
		var xf: Transform3D = part.xf
		var a: Vector3 = xf * (Vector3.BACK * part.sections[0][0])
		var b: Vector3 = xf * (Vector3.BACK * part.sections[1][0])
		var normal := xf.basis.x
		var h := clampf(part.sections[0][2], 0.48, 0.95)
		var first := ceili(a.z / PANE - 0.08)
		var last := floori(b.z / PANE + 0.08)
		var start := first
		var offset := -INF
		for i in range(first, last + 1):
			var p := a.lerp(b, ((i + 0.5) * PANE - a.z) / (b.z - a.z))
			var depth := -INF
			if i < last:
				var hit := shell.intersect_segment(p + normal * def.length, p - normal * 0.35)
				if not hit.is_empty() and normal.dot(hit.normal) > 0.994:
					var at: Vector3 = hit.position
					var slot := Vector3i((at * 2.0).round())
					if p.distance_to(at) < 2.62 and not occupied.has(slot) and _pane_fits(shell, at, xf.basis, h, avoid):
						occupied[slot] = true
						depth = normal.dot(at - p)
			if depth == offset or absf(depth - offset) < 0.025:
				continue
			if is_finite(offset):
				var center := a.lerp(b, ((start + i) * 0.5 * PANE - a.z) / (b.z - a.z))
				var seat := Transform3D(Basis(-xf.basis.y, normal, xf.basis.z), center + normal * offset)
				_emit_panes(sf, seat, i - start, h, PANE / xf.basis.z.z)
			offset = depth
			start = i


static func _pane_fits(shell: TriangleMesh, p: Vector3, frame: Basis, h: float, avoid: Array[AABB]) -> bool:
	var box := AABB(p, Vector3.ZERO).grow(1.02)
	for area: AABB in avoid:
		if box.intersects(area):
			return false
	# Reject a plate edge, lettering or a service rail across the opening.
	var n := frame.x
	for side: float in [-1.0, 1.0]:
		for end: float in [-1.0, 1.0]:
			var q := p + frame.z * (end * 0.78) + frame.y * (side * h * 0.54)
			var hit := shell.intersect_segment(q + n * 0.53, q - n * 0.12)
			if hit.is_empty() or q.distance_squared_to(hit.position) > 0.005:
				return false
	return true


## Sloped titanium returns frame a dark pressure seal. The shade is
## deeper over the top edge, with raised ribs at the frame boundaries.
static func _emit_panes(sf: Dictionary, xf: Transform3D, count: int, h: float, pitch: float) -> void:
	var span := pitch * count
	var flange := _panel_loop(h * 1.67, span - 0.02, -0.13)
	var lip := _panel_loop(h * 1.42, span - 0.08, 0.32 * h)
	var inner := _panel_loop(h * 1.13, span - 0.20, 0.32 * h)
	var seal := _panel_loop(h, span - 0.27, 0.14 * h)
	for i in 8:
		var overhang := 0.16 * h if xf.basis.x.y * lip[i].x > 0 else 0.0
		lip[i].y += overhang
		inner[i].y += overhang
	_panel_band(_surf(sf, "hull2"), xf, flange, lip)
	_panel_band(_surf(sf, "metal"), xf, lip, inner)
	_panel_band(_surf(sf, "dark"), xf, inner, seal)
	var glass := _surf(sf, "windows")
	var a := Vector3(-h * 0.5, 0.14 * h, -span * 0.5 + 0.122)
	var x := Vector3.RIGHT * h
	var z := Vector3.BACK * (span - 0.244)
	_tri(glass, xf, a, a + z, a + x, Vector3.UP)
	_tri(glass, xf, a + x, a + z, a + z + x, Vector3.UP)
	for i in range(2, count, 3):
		var at := xf.translated_local(Vector3(0, h * 0.27, pitch * (i - count * 0.5)))
		_emit_box(sf, "hull3", at, Vector3(h * 1.51, h * 0.54, 0.146), true)


## Fold a sunshade and a lower lip over each gallery, in the same
## section as the window. Recess the glass between the two returns.
static func _emit_sills(surfaces: Dictionary, part: Dictionary) -> void:
	var xf: Transform3D = part.xf
	var size: Array = part.sections[0]
	var height: float = size[2]
	var length: float = part.sections[1][0] - size[0]
	for side: float in [-1.0,1.0]:
		var depth := minf(0.245, height * (0.29 if side > 0 else 0.18))
		var centre := xf * Vector3(0, side * height * 0.467, 0)
		_emit_box(surfaces, "dark", Transform3D(xf.basis,centre),
			Vector3(size[1] + depth,height * 0.112,length),true)


## Keep the pane lines in metres even across successive angled segments.
## Transverse rows use X, longitudinal rows use Z. Exclude the narrow caps.
static func _window_uv(vertices: PackedVector3Array, normals: PackedVector3Array) -> PackedVector2Array:
	var uv := PackedVector2Array()
	uv.resize(vertices.size())
	for i in range(0, vertices.size(), 3):
		var axis := 0 if absf(normals[i].z) > absf(normals[i].x) else 2
		var a := vertices[i]
		var b := vertices[i+1]
		var c := vertices[i+2]
		var span := maxf(a[axis], maxf(b[axis], c[axis])) - minf(a[axis], minf(b[axis], c[axis]))
		var mid := 0.5 * (maxf(a.y, maxf(b.y,c.y)) + minf(a.y, minf(b.y,c.y)))
		for j in range(i, i+3):
			var v := 1.0 if vertices[j].y > mid else 0.0
			# Both vertices carry the same deck so a bay has one lamp
			# colour even when its glass straddles a deck boundary.
			var row := 2.0 * (floorf(mid * 0.25) + 256.0)
			uv[j] = Vector2(vertices[j][axis], -1.0 if span < 0.64 or absf(normals[i].y) > 0.65 else row + v)
	return uv


static func glow_texture() -> Texture2D:
	if _glow_tex:
		return _glow_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.105, Color(1, 1, 1, 0.78))
	g.add_point(0.23, Color(1, 1, 1, 0.31))
	g.add_point(0.4, Color(1, 1, 1, 0.09))
	g.add_point(0.62, Color(1, 1, 1, 0.022))
	g.add_point(0.84, Color(1, 1, 1, 0.004))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.use_hdr = not OS.has_feature("web")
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
	if key in ["_hull_panel", "_paint", "_fairing", "hull", "hull2", "hull3", "accent", "_interior", "metal", "engine"]:
		var vc := key in ["engine", "_hull_panel", "_interior", "_paint"]
		var base := Color.WHITE
		var metal: float = info.get("metallic", 0.3)
		var rough: float = info.roughness
		var span := 16.0
		match key:
			"metal", "engine":
				base = Color(0.44, 0.46, 0.49) if key == "metal" else Color(0.21, 0.22, 0.24)
				metal = 0.74
				rough = 0.57
				span = 8.0
			"_fairing":
				# Smaller pressed panels around moving hardware, finished
				# to match the surrounding hull rather than bare aluminum.
				base = info.hull.lerp(Color(0.36, 0.38, 0.42), 0.44)
				metal = 0.52
				rough = 0.61
				span = 3.3
			"_paint":
				metal = 0.025
				rough = 0.72
			"_interior":
				metal = 0.23
				rough = 0.8
				span = 6.0
			"hull3":
				base = info.hull.lightened(info.trim)
			"hull", "hull2", "accent":
				base = info[key]
		_mat_cache[ck] = _finish.material(base, rough, metal, vc, span)
		var coating := _mat_cache[ck] as ShaderMaterial
		if key == "_interior":
			coating.set_shader_parameter(&"panel_depth", 0.12)
		elif key == "_paint":
			# The stencil follows the same plate seams, fasteners and rolled
			# metal as its substrate, even though its pigment is different.
			coating.set_shader_parameter(&"marking", true)
		elif key in ["engine", "metal"]:
			coating.set_shader_parameter(&"panel_depth", 0.035)
			coating.set_shader_parameter(&"heat_treated", key == "engine")
		return _mat_cache[ck]
	if key == "windows":
		var glass := ShaderMaterial.new()
		glass.shader = preload("res://shaders/gallery.gdshader")
		_mat_cache[ck] = glass
		return glass
	if key == "_alien":
		var composite := ShaderMaterial.new()
		composite.shader = preload("res://shaders/grown_shell.gdshader")
		composite.set_shader_parameter(&"grain", _finish.noise_map())
		_mat_cache[ck] = composite
		return composite
	var m := StandardMaterial3D.new()
	match key:
		"_nav_light":
			m.albedo_color = Color(9.0, 9.0, 9.0).linear_to_srgb()
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"text", "stripe":
			# Painted livery: lettering and hazard/trim banding.
			m.albedo_color = info[key]
			m.metallic = 0.1
			m.roughness = 0.6
		"dark":
			m.albedo_color = Color(0.035, 0.035, 0.04)
			m.metallic = 0.2
			m.roughness = 0.85
		"window":
			m.albedo_color = Color(1.0, 0.85, 0.55)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.8, 0.5)
			m.emission_energy_multiplier = 4.0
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


## MultiMesh pool of `count` instances (3D transforms, optional custom data)
## drawn through `visible_instance_count`, with every slot zeroed up front.
## Godot leaves never-written slots as uninitialized memory yet still folds all
## `instance_count` slots into the MultiMesh AABB; garbage there makes the
## AABB inf/NaN, which breaks the renderer's transparent depth sort ("bad
## comparison function"). Zeroed slots are harmless points at the origin.
static func pooled_multimesh(mesh: Mesh, count: int, custom_data := false, colors := false, interp := true) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom_data
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = count
	var buf := PackedFloat32Array()
	buf.resize(count * (12 + (4 if custom_data else 0) + (4 if colors else 0)))
	buf.fill(0.0)
	if not interp:
		RenderingServer.multimesh_set_physics_interpolated(mm.get_rid(), false)
	mm.buffer = buf
	if interp:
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


## GLES stores all instance uniforms in a single hardware-limited buffer.
## Give each drive or wake head a private material there, sharing shader,
## mesh and textures. Other renderers retain their batched instance data.
static func set_effect_parameter(node: MeshInstance3D, key: StringName, value: Variant) -> void:
	if not compatibility_effects:
		node.set_instance_shader_parameter(key, value)
		return
	var mat := node.material_override as ShaderMaterial
	if mat == null or mat == _epstein_plume_mat or mat == _drive_flare_mat:
		mat = node.get_active_material(0).duplicate() as ShaderMaterial
		node.material_override = mat
	mat.set_shader_parameter(key, value)


## Shared hardware-instanced Epstein drive plume shader material (uses per-instance
## `params` uniform so all ships' plumes batch into shared draw calls).
static func epstein_plume_material() -> ShaderMaterial:
	if _epstein_plume_mat == null:
		_epstein_plume_mat = ShaderMaterial.new()
		_epstein_plume_mat.shader = preload("res://shaders/epstein_plume.gdshader")
		_epstein_plume_mat.set_shader_parameter(&"flow", _finish.noise_map())
	return _epstein_plume_mat


## Shared hardware-instanced anamorphic flare / glow quad shader material (uses
## per-instance `tint` uniform so all burning drives batch into 1 draw call).
static func drive_flare_material() -> ShaderMaterial:
	if _drive_flare_mat == null:
		_drive_flare_mat = ShaderMaterial.new()
		_drive_flare_mat.shader = preload("res://shaders/drive_flare.gdshader")
		_drive_flare_mat.set_shader_parameter(&"glow", glow_texture())
		_drive_flare_mat.set_shader_parameter(&"flow", _finish.noise_map())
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


## Carry the scalloped profile of the Laconian shell over its moving
## exterior fittings. Both halves share the shell material.
static func _enamel(surfaces: Dictionary, rings: Array, material_key: String) -> void:
	_emit_loft(surfaces, {"sections": rings, "xf": Transform3D.IDENTITY,
		"mat": material_key, "chamfer": 0.0, "round": 16, "smooth_sweep": true}, true)


static func _grown_fairings(lower: Dictionary, upper: Dictionary) -> void:
	_enamel(lower, [[-0.81, 0.34, 0.16, 0.13, 0], [-0.62, 0.92, 0.43, 0.21, 0],
		[-0.21, 1.21, 0.63, 0.27, 0], [0.24, 1.28, 0.69, 0.27, 0],
		[0.61, 1.09, 0.53, 0.24, 0], [0.88, 0.44, 0.22, 0.16, 0]], "hull2")
	_enamel(upper, [[-0.72, 0.44, 0.31, 0, 0], [-0.46, 0.71, 0.42, 0, 0],
		[-0.13, 0.89, 0.53, 0, 0], [0.27, 0.91, 0.62, 0.025, 0],
		[0.61, 0.65, 0.46, 0.03, 0], [0.92, 0.17, 0.11, -0.04, 0]], "hull")
	for side: float in [-1, 1]:
		_enamel(upper, [[-3.55, 0.07, 0.13, 0.0, side * 0.18],
			[-3.29, 0.13, 0.24, 0.025, side * 0.18], [-2.71, 0.15, 0.29, 0.05, side * 0.18],
			[-1.52, 0.21, 0.34, 0.055, side * 0.19], [-0.58, 0.23, 0.37, 0.02, side * 0.245],
			[-0.23, 0.22, 0.32, -0.02, side * 0.36], [0.19, 0.24, 0.27, -0.04, side * 0.395],
			[0.64, 0.08, 0.09, 0, side * 0.28]], "hull")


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
	elif livery == "LACONIA":
		_grown_fairings(base_s, barrel_s)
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
			var finish: String = "_alien" if livery == "LACONIA" and kind != "pdc" else key
			if finish == "metal":
				finish = "_fairing"
			if finish in ["hull", "hull2", "_fairing"]:
				arrays[Mesh.ARRAY_TEX_UV] = _edge_profile(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_NORMAL])
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(mesh.get_surface_count() - 1, material(livery, finish))
		out.append(mesh)
	_turret_cache[ck] = out
	return out
