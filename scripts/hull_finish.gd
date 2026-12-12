extends RefCounted
## One set of seamless, metre-scaled PBR maps for the fleet. Generate once with
## native rectangle fills, including recesses too small to model individually.
const SIZE := 1024
const SHADER := preload("res://shaders/hull_finish.gdshader")
static var _surface: ImageTexture
static var _relief: ImageTexture
static var _noise: ImageTexture
static var _abrasion: ImageTexture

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


# Sparse impact pits, paired tool scratches and scuffs. Keep them on a
# separate scale from the plate relief so large parts do not repeat marks.
func _abrasions() -> ImageTexture:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_L8)
	for i in 1320:
		var center := Vector2i(_rng.randi_range(0, SIZE - 1), _rng.randi_range(0, SIZE - 1))
		var extent := _rng.randf()
		var steps := 1 + int(58.0 * pow(extent, 8.0))
		var drift := Vector2.from_angle(_rng.randf_range(-PI, PI))
		var grain := _rng.randf_range(0.22, 1.0)
		for j in steps:
			var pixel := (center + Vector2i.ONE * SIZE + Vector2i((drift * j).round())) % SIZE
			var v := grain * _rng.randf_range(0.51, 1.0) * (1.0 - 0.76 * float(j) / steps)
			img.set_pixelv(pixel, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func material(base: Color, roughness: float, metal: float, vertex_paint: bool, scale_m: float) -> ShaderMaterial:
	if _surface == null:
		_rng.seed = 1337
		_split(Rect2i(0, 0, SIZE, SIZE))
		_abrasion = _abrasions()
		_height.bump_map_to_normal_map(1.8)
		_height.generate_mipmaps()
		_map.generate_mipmaps()
		_relief = ImageTexture.create_from_image(_height)
		_surface = ImageTexture.create_from_image(_map)
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter(&"coating", preload("res://assets/finishes/blue_metal_plate_diff_1k.jpg"))
	m.set_shader_parameter(&"scuff", preload("res://assets/finishes/blue_metal_plate_rough_1k.jpg"))
	m.set_shader_parameter(&"rolled", preload("res://assets/finishes/blue_metal_plate_nor_gl_1k.jpg"))
	m.set_shader_parameter(&"plates", _surface)
	m.set_shader_parameter(&"relief", _relief)
	m.set_shader_parameter(&"grain", noise_map())
	m.set_shader_parameter(&"abrasion", _abrasion)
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
	if maxi(w, h) > 257 or (maxi(w, h) > 121 and _rng.randf() < 0.52):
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
	var paint := Color(_rng.randf_range(0.77, 0.99), _rng.randf_range(0.38, 0.8), 0.0)
	_stamp(r, Color(0.14, 0.94, 0), 0.18)
	_stamp(r.grow(-1), Color(0.48, 0.54, 0.035), z - 0.12)
	# A slightly proud pressed shoulder catches light beyond the recess.
	_stamp(r.grow(-2), Color(paint.r, 0.34, 0.09), z + 0.095)
	_stamp(r.grow(-3), paint, z)
	var x := r.position.x
	var y := r.position.y
	# Pressed corner gussets and narrow fastener strips are part of the
	# relief map. The alternating heights catch grazing sunlight.
	if w > 50 and h > 50 and _rng.randf() < 0.44:
		for flip in [false, true]:
			var py := y + (h - 7 if flip else 5)
			_stamp(Rect2i(x + 11, py, w - 22, 2), Color(0.35, 0.72, 0.02), z - 0.048)
			for px in range(x + 14, x + w - 12, 10):
				_stamp(Rect2i(px, py, 2, 2), Color(0.72, 0.49, 0.28), z + 0.025)
	if _rng.randf() < 0.62:
		for px in [x + 5, x + w - 8]:
			for py in [y + 5, y + h - 8]:
				_stamp(Rect2i(px, py, 3, 3), Color(0.11, 0.38, 0.04), z - 0.22)
				_stamp(Rect2i(px + 1, py + 1, 1, 1), Color(0.8, 0.3, 0.65), z)
	var roll := _rng.randf()
	var well := Color(0.075, 0.85, 0.0)
	if roll < 0.15:
		# Place narrow louvres parallel to the longer plate edge. Leave
		# some bays blank so a bank of vents reads as a distinct fitting.
		if roll < 0.061 and mini(w, h) > 45:
			var along := 0 if w > h else 1
			var bank := r.grow(-12)
			bank.size[along] = mini(bank.size[along], 41 + (w + h) % 58)
			bank.size[1 - along] = mini(bank.size[1 - along], 13 + w % 11)
			if h % 2 == 0:
				bank.position[1 - along] = r.end[1 - along] - bank.size[1 - along] - 12
			_stamp(bank.grow(2), Color(0.69, 0.4, 0.13), z + 0.055)
			_stamp(bank, well, 0.12)
			var vane := bank.grow(-1)
			vane.size[along] = 2
			for i in range(1, bank.size[along] - 2, 5):
				vane.position[along] = bank.position[along] + i
				_stamp(vane, Color(0.53, 0.43, 0.14), z)
	elif roll < 0.39:
		var hatch := r.grow(-_rng.randi_range(9, 13))
		if roll < 0.27:
			var across := 0 if w < h else 1
			hatch.size[across] = maxi(13, hatch.size[across] * (4 + h % 4) / 9)
			if w % 2 == 0:
				hatch.position[across] = r.end[across] - hatch.size[across] - 11
			_stamp(hatch, Color(0.24, 0.66, 0.0), 0.30)
			_stamp(hatch.grow(-2), Color(paint.r * 0.92, 0.39, 0.03), z - 0.06)
			_stamp(Rect2i(hatch.position + Vector2i(4, 4), Vector2i(4, 7)), well, z - 0.2)
	elif roll < 0.68:
		# Inspection stencils, paired latch tabs and a recessed stringer.
		_stamp(Rect2i(x + 10, y + 9, 4, 7), Color(0.87, 0.6, 0.33), z)
		for i in 3:
			_stamp(Rect2i(x + 18, y + 9 + i * 3, _rng.randi_range(5, 15), 1), Color(0.9, 0.6, 0.33), z)
		_stamp(Rect2i(x + 8, y + h - 13, w - 16, 3), well, z - 0.18)
		for i in [12, w - 18]:
			_stamp(Rect2i(x + i, y + h - 15, 6, 7), Color(0.65, 0.38, 0.32), z + 0.1)
