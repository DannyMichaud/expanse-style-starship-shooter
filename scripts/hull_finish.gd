extends RefCounted
## One set of seamless, metre-scaled PBR maps for the fleet. Generate once with
## native rectangle fills, including recesses too small to model individually.
const SIZE := 1024
const SHADER := preload("res://shaders/hull_finish.gdshader")
static var _surface: ImageTexture
static var _relief: ImageTexture
static var _noise: ImageTexture

var _rng := RandomNumberGenerator.new()
var _map := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
var _height := Image.create(SIZE, SIZE, false, Image.FORMAT_L8)


static func noise_map() -> ImageTexture:
	if _noise == null:
		var noise := FastNoiseLite.new()
		noise.seed = 1948
		noise.frequency = 0.022
		noise.fractal_octaves = 6
		var image := noise.get_seamless_image(512, 512)
		image.generate_mipmaps()
		_noise = ImageTexture.create_from_image(image)
	return _noise


func material(base: Color, roughness: float, metal: float, vertex_paint: bool, scale_m: float) -> ShaderMaterial:
	if _surface == null:
		_rng.seed = 1337
		_split(Rect2i(0, 0, SIZE, SIZE))
		_height.bump_map_to_normal_map(2.6)
		_height.generate_mipmaps()
		_map.generate_mipmaps()
		_relief = ImageTexture.create_from_image(_height)
		_surface = ImageTexture.create_from_image(_map)
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter(&"plates", _surface)
	m.set_shader_parameter(&"relief", _relief)
	m.set_shader_parameter(&"grain", noise_map())
	m.set_shader_parameter(&"base", base)
	m.set_shader_parameter(&"vertex_paint", vertex_paint)
	m.set_shader_parameter(&"finish", Vector3(roughness, metal, scale_m))
	return m


# R = paint value / occlusion, G = roughness, B = exposed metal.
func _stamp(r: Rect2i, color: Color, height: float) -> void:
	_map.fill_rect(r, color)
	_height.fill_rect(r, Color(height, height, height))


func _split(r: Rect2i) -> void:
	var w := r.size.x
	var h := r.size.y
	if maxi(w, h) > 158 or (maxi(w, h) > 88 and _rng.randf() < 0.52):
		var axis := 0 if w > h else 1
		var a := r
		a.size[axis] = roundi(r.size[axis] * _rng.randf_range(0.34, 0.66))
		var b := r
		b.position[axis] += a.size[axis]
		b.size[axis] -= a.size[axis]
		_split(a)
		_split(b)
		return
	var z := _rng.randf_range(0.52, 0.68)
	var paint := Color(_rng.randf_range(0.56, 0.98), _rng.randf_range(0.32, 0.87), 0.0)
	_stamp(r, Color(0.095, 0.94, 0), 0.18)
	_stamp(r.grow(-1), Color(0.46, 0.48, 0.13), z - 0.14)
	_stamp(r.grow(-2), paint, z)
	var x := r.position.x
	var y := r.position.y
	if _rng.randf() < 0.62:
		for px in [x + 5, x + w - 8]:
			for py in [y + 5, y + h - 8]:
				_stamp(Rect2i(px, py, 3, 3), Color(0.11, 0.38, 0.04), z - 0.22)
				_stamp(Rect2i(px + 1, py + 1, 1, 1), Color(0.8, 0.3, 0.65), z)
	var roll := _rng.randf()
	var well := Color(0.075, 0.85, 0.0)
	if roll < 0.15:
		# Louver cassette with a metal lip and dark gaps between slats.
		var width := mini(w - 22, 48)
		var height := mini(h - 22, 52)
		_stamp(Rect2i(x + 9, y + 9, width + 4, height + 4), Color(0.58, 0.4, 0.32), z + 0.1)
		_stamp(Rect2i(x + 11, y + 11, width, height), well, 0.08)
		for i in range(13, height + 9, 5):
			_stamp(Rect2i(x + 12, y + i, width - 2, 2), Color(0.42, 0.5, 0.24), z)
	elif roll < 0.39:
		var hatch := r.grow(-_rng.randi_range(9, 13))
		_stamp(hatch, well, 0.26)
		_stamp(hatch.grow(-2), Color(paint.r * 0.75, 0.36, 0.04), z - 0.06)
		_stamp(Rect2i(hatch.position + Vector2i(4, 4), Vector2i(4, 7)), well, z - 0.2)
	elif roll < 0.68:
		# Inspection stencils, paired latch tabs and a recessed stringer.
		_stamp(Rect2i(x + 10, y + 9, 5, 9), Color(0.91, 0.6, 0.96), z)
		for i in 3:
			_stamp(Rect2i(x + 18, y + 9 + i * 3, _rng.randi_range(5, 15), 1), Color(0.9, 0.6, 0.85), z)
		_stamp(Rect2i(x + 8, y + h - 13, w - 16, 3), well, z - 0.18)
		for i in [12, w - 18]:
			_stamp(Rect2i(x + i, y + h - 15, 6, 7), Color(0.65, 0.38, 0.32), z + 0.1)
