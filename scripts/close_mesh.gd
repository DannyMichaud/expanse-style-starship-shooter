extends RefCounted
## One opaque mesh for a collection of small manufactured parts. UV carries
## face coordinates and the spare colour channel selects a surface finish.
const PAINT := 0.0
const STEEL := 0.1
const RUBBER := 0.2
const LIGHT := 0.3
const DISPLAY := 0.4
const TREAD := 0.5
const HAZARD := 0.6
const GLASS := 0.7
const GRILLE := 0.8
const TRIM := 0.9

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _uv := PackedVector2Array()
var _idx := PackedInt32Array()


func build() -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _v
	a[Mesh.ARRAY_NORMAL] = _n
	a[Mesh.ARRAY_COLOR] = _c
	a[Mesh.ARRAY_TEX_UV] = _uv
	a[Mesh.ARRAY_INDEX] = _idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m


func _point(p: Vector3, n: Vector3, uv: Vector2, tint: Color) -> void:
	_v.append(p)
	_n.append(n)
	_uv.append(uv)
	_c.append(tint)


func _face(a: int, b: int, c: int, d: int) -> void:
	if (_v[b] - _v[a]).cross(_v[c] - _v[a]).dot(_n[a]) > 0.0:
		_idx.append_array(PackedInt32Array([a, c, b, a, d, c]))
	else:
		_idx.append_array(PackedInt32Array([a, b, c, a, c, d]))


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color, direction: Vector3) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.dot(direction) < 0.0:
		n = -n
	var i := _v.size()
	_point(a, n, Vector2.ZERO, tint)
	_point(b, n, Vector2.RIGHT, tint)
	_point(c, n, Vector2.ONE, tint)
	_point(d, n, Vector2.DOWN, tint)
	_face(i, i + 1, i + 2, i + 3)


## Eight clipped corners around the face plus a separate machined bevel.
## The front of a box is local +Z. Sizes are full extents in metres.
func box(p: Vector3, size: Vector3, color: Color, kind := PAINT, bevel := 0.005, rot := Basis.IDENTITY) -> void:
	var tint := Color(color, kind)
	var h := size * 0.5
	var cut := minf(bevel, minf(h.x, h.y) * 0.66)
	var rim := minf(cut * 0.54, h.z * 0.52)
	var xf := Transform3D(rot, p)
	var prev := PackedVector3Array()
	for layer in (3 if cut > 0.0 else 2):
		var lip := rim if layer == 2 else 0.0
		var x := h.x - lip
		var y := h.y - lip
		var z := -h.z if layer == 0 else h.z - rim + lip
		var r := cut - lip * 0.59
		var loop := PackedVector3Array([Vector3(-x+r,y,z),Vector3(x-r,y,z),Vector3(x,y-r,z),Vector3(x,-y+r,z),
			Vector3(x-r,-y,z),Vector3(-x+r,-y,z),Vector3(-x,-y+r,z),Vector3(-x,y-r,z)])
		if cut == 0.0:
			loop = PackedVector3Array([loop[0], loop[1], loop[4], loop[5]])
		var ring := xf * loop
		if layer == 0 or is_equal_approx(z, h.z):
			var start := _v.size()
			for j in loop.size():
				var v := loop[j]
				_point(ring[j], rot.z * signf(z), Vector2(v.x / x, -v.y / y) * 0.5 + Vector2.ONE * 0.5, tint)
			for j in range(2, loop.size()):
				if z > 0:
					_idx.append_array(PackedInt32Array([start, start + j - 1, start + j]))
				else:
					_idx.append_array(PackedInt32Array([start, start + j, start + j - 1]))
		if layer > 0:
			for j in ring.size():
				quad(prev[j - 1], prev[j], ring[j], ring[j - 1], tint, (prev[j] + prev[j-1]) * 0.5 - p - rot.z * (prev[j] - p).dot(rot.z))
		prev = ring


## Sweep a row of points with individual normals, e.g. a curved glazing
## panel, a cylinder or a pressure ring. Rows include the final seam vertex.
func row(points: PackedVector3Array, normals: PackedVector3Array, tint: Color, v: float, first: bool) -> void:
	var w := points.size()
	for i in w:
		var j := _v.size()
		_point(points[i], normals[i], Vector2(float(i) / (w - 1), v), tint)
		if not first and i > 0:
			_face(j - w - 1, j - w, j, j - 1)


func pipe(a: Vector3, b: Vector3, radius: float, color: Color, kind := STEEL, sides := 10, cap_end := false) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.89 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	var rim := PackedVector3Array()
	var normals := PackedVector3Array()
	for i in sides + 1:
		var angle := TAU * float(i) / sides
		var n := u * cos(angle) + v * sin(angle)
		rim.append(a + radius * n)
		normals.append(n)
	row(rim, normals, Color(color, kind), 0.0, true)
	for i in rim.size():
		rim[i] += b - a
	row(rim, normals, Color(color, kind), 1.0, false)
	if cap_end:
		# A flat end needs its own normals, particularly on stepped
		# flanges where most of the face is hidden by the next ring.
		var start := _v.size()
		for i in sides:
			var uv := Vector2(normals[i].dot(u), normals[i].dot(v))
			_point(rim[i], axis, uv * 0.5 + Vector2(0.5,0.5), Color(color,kind))
		for i in range(2,sides):
			_idx.append_array(PackedInt32Array([start, start + i, start + i - 1]))


static func finish(trim: Color, detail_scale := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/equipment.gdshader")
	m.set_shader_parameter(&"trim", trim)
	m.set_shader_parameter(&"detail_scale", detail_scale)
	m.set_shader_parameter(&"coating", preload("res://assets/finishes/blue_metal_plate_diff_1k.jpg"))
	m.set_shader_parameter(&"scuff", preload("res://assets/finishes/blue_metal_plate_rough_1k.jpg"))
	return m
