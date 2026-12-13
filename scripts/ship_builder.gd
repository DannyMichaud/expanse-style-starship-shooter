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
	var boxes: Array[AABB] = lay.boxes
	var radius := 0.0
	var bounds := boxes[0]
	for b in boxes:
		bounds = bounds.merge(b)
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	var g := {"hull_boxes": boxes, "hull_bounds": bounds, "radius": radius, "struct": lay,
		"drive_cores": raw.drive_cores, "armor_faces": raw.armor_faces, "armor_meshes": {},
		"rcs_ports": raw.rcs_ports, "sec_surf": raw.sec_surf, "masks": {}, "tris": {}, "tears": {}, "frac": {}}
	var full: int = (1 << lay.sections.size()) - 1
	var mesh := ArrayMesh.new()
	var merged := _merged(raw.sec_surf, def.livery, full, {})
	_set_surfaces(mesh, def.livery, merged, _fleet_indices(raw.details, merged), def.length / 72.0)
	g.masks[full] = mesh
	g["mesh"] = mesh
	_apply_visibility(g.mesh, def.id)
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
static func _apply_visibility(mesh: ArrayMesh, id: String) -> void:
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
static func section_mesh(def: Dictionary, mask: int, previous := 0) -> ArrayMesh:
	var g := get_geometry(def)
	_start_fracture(def, g, mask)
	return _mask_mesh(g, def, mask, previous)


## A sudden failure can expose the end plates before the detailed cut
## is ready. The worker replaces these first folds in the same mesh.
static func tear_mesh(def: Dictionary, mask: int) -> ArrayMesh:
	var g := get_geometry(def)
	if not g.tears.has(mask):
		var m := ArrayMesh.new()
		g.tears[mask] = m
		var res: Variant = g.frac.get(mask)
		if res is Dictionary:
			_fill_tear_mesh(m, res)
		elif res is bool and res:
			_fill_tear_mesh(m, {"tear": HullFracture.first_folds(def, g.sec_surf, g.struct, mask)})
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


static func _start_fracture(def: Dictionary, g: Dictionary, mask: int) -> void:
	if g.frac.has(mask) or not fracture_enabled():
		return
	var layout: Dictionary = g.struct
	if HullFracture.torn_joints(layout, mask).is_empty():
		g.frac[mask] = null
		return
	var sec_surf: Array = g.sec_surf
	var job := [g, def.livery, mask, null, -1, null]
	g.frac[mask] = true   # (pending; not the job: g -> job -> g would never be freed)
	if OS.has_feature("web"):
		job[3] = HullFracture.new(def, sec_surf, layout, mask, 0.6)
	else:
		var pack := _can_pack(g.mesh)
		job[4] = WorkerThreadPool.add_task(func() -> void:
			job[5] = _build_cut(def, sec_surf, layout, mask, pack), false, "hull fracture")
	_frac_jobs.append(job)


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
static func _build_cut(def: Dictionary, sections: Array, layout: Dictionary, mask: int, pack: bool) -> Dictionary:
	var hf := HullFracture.new(def, sections, layout, mask)
	hf.run(0)
	var merged := _merged(sections, def.livery, mask, hf.result)
	var surfaces := []
	var tear := []
	var deck: CarriedSurface
	var sheet: CarriedSurface
	if pack:
		surfaces = _pack_surfaces(merged)
		for surface: Dictionary in surfaces:
			if surface.material == HullFracture.INTERIOR and hf.result.extra.has(HullFracture.INTERIOR):
				deck = CarriedSurface.make(hf.result.extra[HullFracture.INTERIOR], surface)
		if not hf.result.tear[0].is_empty():
			var edge := _pack_surface(hf.result.tear, "")
			if not edge.is_empty():
				tear.append(edge)
				sheet = CarriedSurface.make(hf.result.tear, edge)
	return {"cut": hf.result, "merged": merged if surfaces.is_empty() else {},
		"surfaces": surfaces, "tear": tear, "deck": deck, "sheet": sheet}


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


## ArrayMesh's serialized surface setter replaces all surfaces on the
## existing RID, preserving references held by active ships and wrecks.
## Notify dependents once, after the whole set and materials are valid.
static func _publish(mesh: ArrayMesh, livery: String, surfaces: Array) -> bool:
	for surface: Dictionary in surfaces:
		if surface.has("material"):
			surface.material = material(livery, surface.material)
	mesh.set(&"_surfaces", surfaces)
	if mesh.get_surface_count() != surfaces.size():
		return false
	mesh.emit_changed()
	return true


## Puts the torn hulls that have been built in place; where there are no
## threads, builds them about `budget_usec` per call. Call once per frame.
static func pump_fractures(budget_usec := 3000) -> void:
	var i := 0
	while i < _frac_jobs.size():
		var job: Array = _frac_jobs[i]
		if job[4] >= 0:
			if not WorkerThreadPool.is_task_completed(job[4]):
				i += 1
				continue
			WorkerThreadPool.wait_for_task_completion(job[4])
		elif not job[3].run(budget_usec):
			return
		_frac_jobs.remove_at(i)
		var g: Dictionary = job[0]
		var mask: int = job[2]
		var ready: Variant = job[5]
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
				_set_surfaces(g.masks[mask], job[1], merged)
		var edge: bool = ready != null and not ready.tear.is_empty()
		if edge and not g.tears.has(mask):
			g.tears[mask] = ArrayMesh.new()
		if edge and _publish(g.tears[mask], job[1], ready.tear):
			if ready.sheet != null:
				cut.tear = ready.sheet
		elif g.tears.has(mask):
			_fill_tear_mesh(g.tears[mask], cut)
		return   # one upload per frame


## The intact mesh batches triangles by material. Translate each section
## into (first face, face count) pairs in that mesh. _set_surfaces uses
## identity indices at full resolution, including surfaces with fleet LOD.
static func _section_face_ranges(g: Dictionary, livery: String) -> Array[PackedInt32Array]:
	var sizes := {}
	var pieces := []
	for section: Dictionary in g.sec_surf:
		var spans := []
		for key: String in section:
			var bucket: String = _merge_bucket(livery, key)[0]
			var count: int = section[key][0].size() / 3
			var start: int = sizes.get(bucket, 0)
			sizes[bucket] = start + count
			if count > 0:
				spans.append([bucket, start, count])
		pieces.append(spans)
	var first := 0
	var surface := 0
	var mesh: ArrayMesh = g.mesh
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
	if OS.has_feature("web") and mask == (1 << g.sec_surf.size()) - 1:
		return triangle_mesh(def)  # The source uses the original material batch order.
	var t: Variant = g.tris.get(mask)
	if t is TriangleMesh:
		return t
	if OS.has_feature("web"):
		var retained := _retained_tri(g, def.livery, mask)
		if retained != null:
			g.tris[mask] = retained
			return retained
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
		# Provisional meshes include folds from this particular break
		# sequence. A new battle may reach the same mask another way.
		job[0].frac.erase(job[2])
		job[0].masks.erase(job[2])
		job[0].tears.erase(job[2])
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


static func _mask_mesh(g: Dictionary, def: Dictionary, mask: int, previous: int) -> ArrayMesh:
	if g.masks.has(mask):
		return g.masks[mask]
	var mesh := ArrayMesh.new()
	var frac: Variant = g.frac.get(mask)
	var native := _can_pack(g.mesh)
	if frac is bool and frac:
		frac = _surviving_cut(g, mask, previous)
		if not frac.is_empty():
			# Start only the new folds. Replaying the old folds would lay
			# fresh end plates across an already open compartment.
			var sheet := HullFracture.first_folds(def, g.sec_surf, g.struct, mask, previous)
			if not g.tears.has(mask):
				g.tears[mask] = ArrayMesh.new()
			var mesh_edge: ArrayMesh = g.tears[mask]
			var reuse: bool = native and sheet[0].is_empty() and frac.tear is CarriedSurface
			if not reuse or not _publish(mesh_edge, def.livery, [frac.tear.surface]):
				var old: Array = frac.tear.unpack() if frac.tear is CarriedSurface else frac.tear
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
		if src.size() > 2 and src[2] is PackedVector2Array:
			uv.append_array(src[2])
		elif src.size() > 3 and src[3] is PackedVector2Array:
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
static func pooled_multimesh(mesh: Mesh, count: int, custom_data := false, colors := false) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom_data
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = count
	var buf := PackedFloat32Array()
	buf.resize(count * (12 + (4 if custom_data else 0) + (4 if colors else 0)))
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
