extends RefCounted
## Short-lived view of one ship or wreck while its cut faces are exposed.
## A worker can finish either half first. Cover it with the original panels
## until the other half has arrived, then uncover both along the actual cut.

const FINISH := preload("res://shaders/hull_finish.gdshader")
const COMPOSITE := preload("res://shaders/grown_shell.gdshader")
const GLASS := preload("res://shaders/gallery.gdshader")
const EDGE := preload("res://shaders/torn_metal.gdshader")
const FITTINGS := preload("res://shaders/shearing_skin.gdshader")
const PROFILE_SIZE := 24
const MAX_FACES := 12  # four vec4s per face in shearing_skin.gdshaderinc
static var _shaders := {}


class Face:
	var source: Node3D
	var hull: MeshInstance3D
	var glow: MeshInstance3D
	var joint: ShipStructure.Joint
	var section: int
	var livery: String
	var geometry: Dictionary
	var mask: int
	var cut: Dictionary
	var started := -1.0
	var duration: float
	var ready := false


var faces: Array[Face] = []
var _hull: MeshInstance3D
var _glow: MeshInstance3D
var _edge: Material
var _shells: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
var _profiles: ImageTexture


## Only the temporary materials use discard. Leave intact ships on their
## normal shader and share the same variants with the menu warmup draws.
static func variant(base: Shader) -> Shader:
	if not _shaders.has(base):
		var shader := Shader.new()
		shader.code = "#define SHEARING_SKIN\n" + base.code
		_shaders[base] = shader
	return _shaders[base]


func _init(active: Array[Face]) -> void:
	faces = active
	_hull = faces[0].hull
	_glow = faces[0].glow
	var table := Image.create(PROFILE_SIZE, PROFILE_SIZE * faces.size(), false, Image.FORMAT_RGH)
	for i in faces.size():
		_write_profile(table, i, faces[i].cut)
	_profiles = ImageTexture.create_from_image(table)
	var g := faces[0].geometry
	var livery := faces[0].livery
	if not g.has("face_ranges"):
		g.face_ranges = ShipBuilder._section_face_ranges(g, livery)
	var ranges := ShipBuilder._section_face_ranges(g, livery, faces[0].mask)
	if g.face_ranges.is_empty() or ranges.is_empty():
		return
	# Cover each section once, even when both ends are coming apart.
	var bits := {}
	var spans := []
	for i in faces.size():
		var section := faces[i].section
		bits[section] = int(bits.get(section, 0)) | (1 << i)
		spans.append(ShipBuilder.section_vertices(_hull.mesh, ranges[section]))
	for section: int in bits:
		_cover(g.mesh, g.face_ranges[section], bits[section])
	# The scorch extends well past the folds. Restrict the clip to the
	# same section on the finished mesh so a nearby pod stays visible.
	var shared := ShipBuilder.section_vertices(_hull.mesh, ranges.back())
	for i in _hull.mesh.get_surface_count():
		if _hull.get_surface_override_material(i) != null:
			continue
		var limits := PackedVector2Array()
		var affected := shared[i] != Vector2i.ZERO
		for part: Array in spans:
			limits.append(Vector2(part[i]))
			affected = affected or part[i] != Vector2i.ZERO
		if not affected:
			continue
		var base := _hull.mesh.surface_get_material(i)
		if base is StandardMaterial3D or (base is ShaderMaterial and base.shader in [FINISH, COMPOSITE, GLASS]):
			var mat := _material(base)
			limits.resize(MAX_FACES)
			mat.set_shader_parameter(&"face_vertices", limits)
			mat.set_shader_parameter(&"section_vertices", Vector2(shared[i]))
			_hull.set_surface_override_material(i, mat)
	_edge = _glow.material_override
	_glow.material_override = _material(_edge)
	_glow.material_override.set_shader_parameter(&"section_vertices", Vector2(0.0, 1e9))
	sync_time()


static func _write_profile(table: Image, index: int, cut: Dictionary) -> void:
	var extent := Vector2(cut.hu, cut.hv) * 1.25
	for j in PROFILE_SIZE:
		for i in PROFILE_SIZE:
			var uv := (Vector2(i, j) + Vector2(0.5, 0.5)) * (2.0 / PROFILE_SIZE) - Vector2.ONE
			var p: Vector3 = cut.c + cut.u * (uv.x * extent.x) + cut.v * (uv.y * extent.y)
			var depth := HullFracture._field(cut, p)
			var release := clampf(0.82 + uv.y * 0.13 + 0.12 * (depth - float(cut.d0)) / maxf(cut.amp, 0.001), 0.55, 0.99)
			table.set_pixel(i, j + index * PROFILE_SIZE, Color(depth, release, 0))


func _cover(mesh: ArrayMesh, ranges: PackedInt32Array, bits: int) -> void:
	var spans := ShipBuilder.section_vertices(mesh, ranges)
	var shell := ShipBuilder.HullLayer.new()
	shell.mesh = mesh
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ship := faces[0].source as Ship
	var unpowered := ship == null or not ship.alive
	var livery := faces[0].livery
	for i in spans.size():
		var base := mesh.surface_get_material(i)
		if unpowered and base in [ShipBuilder.material(livery, "_nav_light"), ShipBuilder.material(livery, "windows")]:
			base = ShipBuilder.material(livery, "dark")
		var mat := _material(base)
		mat.set_shader_parameter(&"cover_bits", bits)
		mat.set_shader_parameter(&"section_vertices", Vector2(spans[i]))
		shell.set_surface_override_material(i, mat)
	faces[0].source.add_child(shell)
	_shells.append(shell)


func _material(base: Material) -> ShaderMaterial:
	var mat: ShaderMaterial
	if base is ShaderMaterial and base.shader in [FINISH, COMPOSITE, GLASS, EDGE]:
		mat = base.duplicate()
		mat.shader = variant(base.shader)
	else:
		mat = ShaderMaterial.new()
		mat.shader = FITTINGS
		if base is StandardMaterial3D:
			mat.set_shader_parameter(&"base", base.albedo_color)
			mat.set_shader_parameter(&"finish", Vector2(base.metallic, base.roughness))
			mat.set_shader_parameter(&"nav_light", base.vertex_color_use_as_albedo)
	mat.set_shader_parameter(&"seam_profiles", _profiles)
	mat.set_shader_parameter(&"seam_count", faces.size())
	_materials.append(mat)
	return mat


func sync_time() -> void:
	var frames := PackedVector4Array()
	for face in faces:
		var cut := face.cut
		var c: Vector3 = cut.c
		var u: Vector3 = cut.u / (1.25 * float(cut.hu))
		var v: Vector3 = cut.v / (1.25 * float(cut.hv))
		var n: Vector3 = cut.n
		frames.append(Vector4(c.x, c.y, c.z, float(cut.d0) + float(cut.amp)))
		frames.append(Vector4(u.x, u.y, u.z, maxf(float(cut.t) * 13.0, float(cut.amp) * 1.24 + 2.8)))
		frames.append(Vector4(v.x, v.y, v.z, face.started if face.started >= 0.0 else 1e9))
		frames.append(Vector4(n.x, n.y, n.z, 1.0 / face.duration))
	frames.resize(4 * MAX_FACES)
	for mat in _materials:
		mat.set_shader_parameter(&"seam_frames", frames)


func clear() -> void:
	if is_instance_valid(_hull):
		for i in _hull.get_surface_override_material_count():
			var mat := _hull.get_surface_override_material(i) as ShaderMaterial
			if mat != null and mat in _materials:
				_hull.set_surface_override_material(i, null)
	if is_instance_valid(_glow) and _glow.material_override in _materials:
		_glow.material_override = _edge
	for shell in _shells:
		if is_instance_valid(shell):
			shell.queue_free()
