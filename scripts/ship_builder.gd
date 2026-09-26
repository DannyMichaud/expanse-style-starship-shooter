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


## Returns {"mesh": ArrayMesh, "hull_boxes": Array[AABB], "radius": float}
static func get_geometry(def: Dictionary) -> Dictionary:
	if _geom_cache.has(def.id):
		return _geom_cache[def.id]
	var surfaces: Dictionary = {}
	var boxes: Array[AABB] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(def.id)
	for part in def.parts:
		_emit_loft(surfaces, part, boxes)
		if part.greeble > 0:
			_emit_greebles(surfaces, part, rng, def.length, ShipDefs.FACTION_INFO[def.faction].greebles)
	for l in def.lights:
		var s: float = l.size
		_emit_box(surfaces, "light_" + l.kind, Transform3D(Basis.IDENTITY, l.pos), Vector3(s, s, s))
	var mesh := ArrayMesh.new()
	for key in surfaces.keys():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(surfaces[key][0])
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(surfaces[key][1])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(def.faction, key))
	var radius := 0.0
	for b in boxes:
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	var g := {"mesh": mesh, "hull_boxes": boxes, "radius": radius}
	_geom_cache[def.id] = g
	return g


## Triangle BVH of a class's visual hull (plating, greebles and all), built on
## first use. Used to seat surface decals on what is actually drawn.
static func triangle_mesh(def: Dictionary) -> TriangleMesh:
	var g := get_geometry(def)
	if not g.has("tri"):
		var mesh: ArrayMesh = g.mesh
		g["tri"] = mesh.generate_triangle_mesh()
	return g.tri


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


static func _emit_loft(surfaces: Dictionary, part: Dictionary, boxes: Array[AABB]) -> void:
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
		if part.collide:
			var bb := AABB()
			var first := true
			for p in r0:
				var v: Vector3 = xf * Vector3(p.x, p.y, z0)
				if first:
					bb = AABB(v, Vector3.ZERO)
					first = false
				else:
					bb = bb.expand(v)
			for p in r1:
				bb = bb.expand(xf * Vector3(p.x, p.y, z1))
			boxes.append(bb)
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
	var dummy: Array[AABB] = []
	_emit_loft(surfaces, part, dummy)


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


static func material(faction: String, key: String) -> Material:
	var ck := faction + ":" + key
	if _mat_cache.has(ck):
		return _mat_cache[ck]
	var info: Dictionary = ShipDefs.FACTION_INFO[faction]
	var m := StandardMaterial3D.new()
	match key:
		"hull", "hull2", "hull3", "accent":
			# hull3 = lighter trim plating for tonal breakup at scale.
			var mcrn := faction == ShipDefs.FACTION_MCRN
			m.albedo_color = info.hull.lightened(0.18 if mcrn else 0.14) if key == "hull3" else info[key]
			m.metallic = 0.3
			m.roughness = 0.75 if mcrn else 0.9
			m.albedo_texture = panel_texture()
			m.roughness_texture = panel_texture()
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE / 22.0
			# Keep tile seams off the hull's symmetry planes.
			m.uv1_offset = Vector3(0.37, 0.61, 0.23)
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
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


static func _turret_meshes(kind: String, faction: String) -> Array:
	var ck := kind + ":" + faction
	if _turret_cache.has(ck):
		return _turret_cache[ck]
	var base_s: Dictionary = {}
	var barrel_s: Dictionary = {}
	if kind == "pdc":
		_emit_loft(base_s, {"sections": [[0.0, 1.0, 1.0, 0.0, 0.0], [0.35, 0.9, 0.9, 0.0, 0.0]], "xf": Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO),
			"mat": "hull2", "chamfer": 0.0, "round": 10, "collide": false}, [] as Array[AABB])
		_emit_loft(barrel_s, {"sections": [[-0.4, 0.5, 0.5, 0.0, 0.0], [-0.1, 0.8, 0.8, 0.0, 0.0], [0.25, 0.7, 0.7, 0.0, 0.0]],
			"xf": Transform3D.IDENTITY, "mat": "metal", "chamfer": 0.3, "round": 0, "collide": false}, [] as Array[AABB])
		_emit_box(barrel_s, "metal", Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.9)), Vector3(0.18, 0.18, 1.2))
	else:
		_emit_loft(base_s, {"sections": [[-0.7, 1.0, 0.5, 0.25, 0.0], [0.7, 1.1, 0.55, 0.27, 0.0]], "xf": Transform3D.IDENTITY,
			"mat": "hull2", "chamfer": 0.3, "round": 0, "collide": false}, [] as Array[AABB])
		_emit_loft(barrel_s, {"sections": [[-0.3, 0.7, 0.45, 0.0, 0.0], [0.5, 0.8, 0.5, 0.0, 0.0]], "xf": Transform3D.IDENTITY,
			"mat": "hull", "chamfer": 0.25, "round": 0, "collide": false}, [] as Array[AABB])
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
			mesh.surface_set_material(mesh.get_surface_count() - 1, material(faction, key))
		out.append(mesh)
	_turret_cache[ck] = out
	return out


## Builds a turret: mount -> yaw -> pitch. Returns [mount, yaw, pitch, muzzle].
static func build_turret(kind: String, faction: String, pos: Vector3, normal: Vector3, scale: float) -> Array:
	var meshes := _turret_meshes(kind, faction)
	var mount := Node3D.new()
	mount.transform = Transform3D(mount_basis(normal), pos)
	mount.scale = Vector3.ONE * scale
	var yaw := Node3D.new()
	mount.add_child(yaw)
	var base := MeshInstance3D.new()
	base.mesh = meshes[0]
	yaw.add_child(base)
	var pitch := Node3D.new()
	pitch.position = Vector3(0, 0.45 if kind == "pdc" else 0.8, 0)
	yaw.add_child(pitch)
	var barrel := MeshInstance3D.new()
	barrel.mesh = meshes[1]
	pitch.add_child(barrel)
	var muzzle := Node3D.new()
	muzzle.position = Vector3(0, 0, -1.6 if kind == "pdc" else -3.7)
	pitch.add_child(muzzle)
	return [mount, yaw, pitch, muzzle]
