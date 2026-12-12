extends RefCounted
## One set of seamless, metre-scaled PBR maps for the fleet. Generate once with
## native rectangle fills, including recesses too small to model individually.
const SIZE := 1024
const SHADER := preload("res://shaders/hull_finish.gdshader")
static var _surface: ImageTexture
static var _relief: ImageTexture
static var _noise: ImageTexture
static var _abrasion: ImageTexture
static var _strakes: ImageTexture

var _rng := RandomNumberGenerator.new()
var _repair := RandomNumberGenerator.new()
var _map := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
var _height := Image.create(SIZE, SIZE, false, Image.FORMAT_L8)


# Small hex heads and their washers end in six and ten triangle fans.
# Store the cap in radius units in the same frame as the shader, positive
# U for heads, negative for washers. Leave the edge codes of larger parts intact.
static func stamp_fasteners(uv: PackedVector2Array, points: PackedVector3Array, normals: PackedVector3Array) -> void:
	for i in range(0, points.size() - 17, 3):
		var center := points[i]
		if points[i + 15] != center or points[i + 3] != center or (i > 0 and points[i - 3] == center):
			continue
		var radius := center.distance_to(points[i + 1])
		if radius < 0.01 or radius > 0.06:
			continue
		var end := i
		while end < points.size() and points[end] == center:
			end += 3
		if end - i != 18 and end - i != 30:
			continue
		# The perimeter must close. A clipped rectangular part can have
		# six triangles sharing a corner instead of a radial cap.
		if points[i + 1] != points[end - 1] and points[i + 2] != points[end - 2]:
			continue
		var offset := 2.0 if end - i == 18 else -2.0
		var n := normals[i]
		var axis := n.abs().max_axis_index()
		var u := Vector3.UP if axis == Vector3.AXIS_X else Vector3.RIGHT
		u = u.slide(n).normalized()
		var v := n.cross(u)
		if v.dot(Vector3.UP if axis == Vector3.AXIS_Z else Vector3.BACK) < 0.0:
			v = -v
		for j in range(i, end):
			var p := (points[j] - center) / radius
			uv[j] = Vector2(offset + p.dot(u), p.dot(v))


# The octagonal loft in ShipDefs._lace collapses to a hexagon at
# full chamfer. Each flat top is four triangles sharing one corner.
# Tag only intact outer faces, never the wider foot or a clipped fan.
# UV.y below -4 distinguishes local metres from the usual fold code.
static func stamp_ceramic(uv: PackedVector2Array, points: PackedVector3Array, normals: PackedVector3Array) -> void:
	# A six-metre cell tapers from 1.8 to 1.1 cell lengths at the face.
	const LENGTH := 6.0 * 1.1
	const HEIGHT := 0.6 * LENGTH
	for i in range(0, points.size() - 11, 3):
		var a := points[i]
		if points[i + 9] != a or points[i + 3] != a or points[i + 6] != a or absf(normals[i].x) < 0.999:
			continue
		var lo := a
		var hi := a
		for j in range(i + 1, i + 12):
			lo = lo.min(points[j])
			hi = hi.max(points[j])
		var span := hi - lo
		if span.x > 0.001 or absf(span.y - HEIGHT) > 0.01 or absf(span.z - LENGTH) > 0.01:
			continue
		var center := (lo + hi) * 0.5
		# Winding, section order and mesh splits must not change the lot.
		var lot := hash(Vector3i((center * 10.0).round())) & 15
		for j in range(i, i + 12):
			var local := points[j] - center
			uv[j] = Vector2(local.y + lot * 8.0, local.z - 8.0)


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
	for i in 530:
		var center := Vector2i(_rng.randi_range(0, SIZE - 1), _rng.randi_range(0, SIZE - 1))
		var extent := _rng.randf()
		var drift := Vector2.from_angle(_rng.randf_range(-PI, PI))
		# A slipped tool often leaves several broken parallel tracks. Vary
		# their reach, opening angle and the spacing between adjacent scars.
		var count := 1 if extent < 0.8 else _rng.randi_range(2, 4)
		for track in count:
			var steps := 1 + int(_rng.randf_range(21.0, 74.0) * pow(extent, 6.0))
			var grain := _rng.randf_range(0.4, 1.0)
			var direction := drift.rotated(_rng.randf_range(-0.05, 0.05))
			var offset := drift.orthogonal() * track * _rng.randf_range(1.7, 4.3)
			for j in steps:
				var pixel := (center + Vector2i.ONE * SIZE + Vector2i((direction * j + offset).round())) % SIZE
				var v := grain * _rng.randf_range(0.26, 1.0) * (1.0 - 0.76 * float(j) / steps)
				img.set_pixelv(pixel, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# Capital ships carry long runs of armor above the pressure shell. The
# fine atlas would disappear into its mip chain long before these joints
# became subpixel. Store two slopes, reflectance and gloss in one sample.
static func _rolled_edge(img: Image, r: Rect2i, slope: float, value: float) -> void:
	var x := r.position.x
	var y := r.position.y
	img.fill_rect(Rect2i(x, y, 1, r.size.y), Color(0.5 - slope, 0.5, value, 0.76))
	img.fill_rect(Rect2i(r.end.x - 1, y, 1, r.size.y), Color(0.5 + slope, 0.5, value, 0.76))
	img.fill_rect(Rect2i(x, y, r.size.x, 1), Color(0.5, 0.5 - slope, value, 0.76))
	img.fill_rect(Rect2i(x, r.end.y - 1, r.size.x, 1), Color(0.5, 0.5 + slope, value, 0.76))


# The long panels on a capital ship carry shorter runs of replaceable
# ceramic tiles. Mark the bed, lip and slope separately so the hardware
# still breaks up reflections as individual fasteners disappear into mips.
static func _tile_run(img: Image, rng: RandomNumberGenerator, bay: Rect2i, coating: Color) -> void:
	var pitch := rng.randi_range(21, mini(36, (bay.size.y - 14) / 2))
	var left := rng.randf() < 0.5
	var width := rng.randi_range(19, 31)
	var x := bay.position.x + 4 if left else bay.end.x - 4 - width
	var count := rng.randi_range(2, (bay.size.y - 14) / pitch)
	var top := rng.randi_range(bay.position.y + 5, bay.end.y - 5 - count * pitch)
	var underlay := Color(0.5, 0.5, 0.17, 0.21)
	var bed := Rect2i(x, top, width, pitch * count)
	img.fill_rect(bed, underlay)
	var weathering := rng.randf_range(0.53, 0.92)
	for i in count:
		var r := Rect2i(x + 2, top + pitch * i + 1, width - 4, pitch - 2)
		var value := coating.b * weathering * rng.randf_range(0.76, 1.19)
		img.fill_rect(r, Color(coating.r, rng.randf_range(0.475, 0.525), value, coating.a * 0.53))
		_rolled_edge(img, r, 0.28, value * 1.15)
		for px in [r.position.x + 2, r.end.x - 4]:
			img.fill_rect(Rect2i(px, r.position.y + 3, 2, 3), underlay)
	var seam := Rect2i(bed.end.x if left else bed.position.x - 3, top, 3, bed.size.y)
	_rolled_edge(img, seam, -0.43, coating.b * 0.41)


# The edge of a broad sheet sits flush with the support. Pressure forming
# leaves a shallow crown across its middle. Pack the slopes into the same
# atlas as the stock, with a narrow contact line below the raised seam.
static func _draw_sheet(img: Image, bay: Rect2i, skin: Color, replacement: bool) -> void:
	var face := bay.grow(-1)
	var bow := 0.016 if replacement else 0.029
	for i in 16:
		var x := face.position.x + i * face.size.x / 16
		var end := face.position.x + (i+1) * face.size.x / 16
		var across := (i-7.5)/7.5
		var roll := skin
		roll.r += across * bow
		roll.b *= 1.0 - 0.096 * pow(absf(across), 4.0)
		roll.a *= 1.0 - 0.18 * absf(across)
		img.fill_rect(Rect2i(x,face.position.y,end-x,face.size.y),roll)
	# Oxide collects in the lap. The overlap shields a clean strip,
	# while the oxide thins with distance from the bend.
	if not replacement:
		for band in 6:
			var fade := 1.0 - float(band) / 6.0
			var edge := Color(skin.r, skin.g + 0.040 * fade,
				skin.b * (1.0 - 0.42 * fade * fade), skin.a * (1.0 - 0.58 * fade))
			img.fill_rect(Rect2i(face.position.x+3,face.position.y+1+2*band,face.size.x-4,2), edge)
	_rolled_edge(img, face, 0.36 if replacement else 0.23, skin.b * 0.73)
	_rolled_edge(img, face.grow(-1), 0.096, skin.b * 1.15)


static func _strake_map() -> ImageTexture:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 85274
	var repair := RandomNumberGenerator.new()
	repair.seed = 54001
	var gasket := Color(0.5, 0.5, 0.09, 0.10)
	img.fill(gasket)
	var x := 0
	while x < SIZE:
		# A welded run crosses several ribs. Service lanes between
		# these runs have short, independently removable covers.
		var service := rng.randf() < 0.39
		var w := rng.randi_range(51, 82) if service else rng.randi_range(80, 144)
		var lot := rng.randf_range(0.68, 0.83)
		var binder := rng.randf_range(0.26, 0.61)
		if SIZE - x - w < 54:
			w = SIZE - x
		var y := 0
		while y < SIZE:
			var h := rng.randi_range(78, 170) if service else rng.randi_range(163, 309)
			if SIZE - y - h < 68:
				h = SIZE - y
			var bay := Rect2i(x, y, w, h)
			# A replacement sheet sits slightly proud with a smoother
			# top coat. Vary the tilt between adjacent sheets.
			var replacement := rng.randf() < (0.23 if service else 0.11)
			var gloss := rng.randf_range(0.67, 0.89) if replacement else binder + rng.randf_range(-0.08, 0.08)
			var value := lot + rng.randf_range(-0.06, 0.06)
			var camber := rng.randf_range(-0.026, 0.026)
			# Use the bay dimensions for the fore/aft cant. The independent
			# slope keeps parallel specular highlights from marching in rows.
			var tilt := 0.024 * sin(w * 1.43 + h * 1.92)
			var skin := Color(0.5 + camber, 0.5 + tilt, value, gloss)
			_draw_sheet(img, bay, skin, replacement)
			# Recessed tie-downs at the two short ends of a removable
			# panel. A few seal strips extend along the longitudinal lap.
			if service and rng.randf() < 0.66:
				for py in [y + 7, y + h - 12]:
					for px in [x + 7, x + w - 19]:
						var latch := Rect2i(px, py, 12, 5)
						img.fill_rect(latch, gasket)
						_rolled_edge(img, latch, -0.28, value * 0.82)
						img.fill_rect(latch.grow(-2), Color(0.5, 0.5, 0.64, 0.91))
			if rng.randf() < 0.32:
				var lip := Rect2i(x + 4, y + 17, 4, h - 34)
				img.fill_rect(lip, Color(0.5, 0.5, value * 0.61, 0.58))
				_rolled_edge(img, lip, 0.27, value)
				for py in range(y + 19, y + h - 19, 8):
					img.fill_rect(Rect2i(x + 5, py, 2, 2), gasket)
			if not service and repair.randf() < 0.43:
				_tile_run(img, repair, bay, skin)
			y += h
		x += w
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func material(base: Color, roughness: float, metal: float, vertex_paint: bool, scale_m: float) -> ShaderMaterial:
	if _surface == null:
		_rng.seed = 1337
		_repair.seed = 19016
		_split(Rect2i(0, 0, SIZE, SIZE))
		_abrasion = _abrasions()
		_strakes = _strake_map()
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
	m.set_shader_parameter(&"strakes", _strakes)
	m.set_shader_parameter(&"relief", _relief)
	m.set_shader_parameter(&"grain", noise_map())
	m.set_shader_parameter(&"abrasion", _abrasion)
	m.set_shader_parameter(&"base", base)
	m.set_shader_parameter(&"vertex_paint", vertex_paint)
	m.set_shader_parameter(&"finish", Vector3(roughness, metal, scale_m))
	return m


# R = paint value / occlusion, G = roughness, B = exposed metal,
# A = proximity to a seam, latch or other frequently handled edge.
func _stamp(r: Rect2i, color: Color, height: float) -> void:
	_map.fill_rect(r, color)
	_height.fill_rect(r, Color(height, height, height))


# Clip the corners of the riveted doubler. Leave a fine witness line
# where the new metal meets the original sheet.
func _doubler(patch: Rect2i, along: int, fresh: Color, z: float) -> void:
	var across := 1 - along
	var length := patch.size[along]
	var width := patch.size[across]
	var start := patch.position[along]
	var top := patch.position[across]
	var row := Rect2i()
	row.size[across] = 1
	for i in width:
		var inset := maxi(0, 4 - mini(i, width - 1 - i))
		row.position[across] = top + i
		row.position[along] = start + inset
		row.size[along] = length - 2 * inset
		_stamp(row, Color(0.17, 0.86, 0.02, 0.6), z - 0.05)
		if i > 0 and i < width - 1:
			row.position[along] += 1
			row.size[along] -= 2
			_stamp(row, fresh, z + 0.09)
	for i in [top + 3, top + width - 4]:
		for j in range(start + 5, start + length - 3, 9):
			var head := Vector2i()
			head[along] = j
			head[across] = i
			_stamp(Rect2i(head, Vector2i.ONE), Color(0.72, 0.43, 0.71), z + 0.12)


# Local repairs follow the long dimension of the sheet. Build the sanded
# margin first, then a run of overlapping paint passes with different ends.
# Independent random state keeps the surrounding plate and bolt layout fixed.
func _refinish(face: Rect2i, coat: Color, z: float) -> void:
	var along := 0 if face.size.x > face.size.y else 1
	var across := 1 - along
	var length := _repair.randi_range(19, mini(76, face.size[along] - 6))
	var width := _repair.randi_range(8, mini(34, face.size[across] - 4))
	var start := _repair.randi_range(face.position[along] + 3, face.end[along] - length - 3)
	var top := _repair.randi_range(face.position[across] + 2, face.end[across] - width - 2)
	var fresh := Color(coat.r * _repair.randf_range(0.56, 0.86), 0.41, 0.0, 0.03)
	var sanded := Color(coat.r * 0.85, 0.78, 0.014, 0.23)
	var row := Rect2i()
	if length >= 32 and width >= 16 and (start + width) % 4 == 0:
		row.position[across] = top
		row.position[along] = start
		row.size[across] = width
		row.size[along] = length
		_doubler(row, along, fresh, z)
		return
	row.size[across] = 1
	var left := 0
	var right := 0
	for i in range(-2, width + 2):
		if i % 4 == 0:
			left = _repair.randi_range(0, 5)
			right = _repair.randi_range(0, 4)
		row.position[across] = top + i
		var taper := maxi(0, 3 - mini(i, width - i))
		row.position[along] = start + left - 2 + taper
		row.size[along] = maxi(3, length - left - right + 4 - 2 * taper)
		_map.fill_rect(row, sanded)
		if i >= 0 and i < width:
			row.position[along] += _repair.randi_range(1, 3)
			row.size[along] = maxi(1, row.size[along] - _repair.randi_range(3, 5))
			var scuff := 0.24 if i % 4 == 0 else 0.0
			_map.fill_rect(row, fresh.lerp(sanded, scuff))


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
	var paint := Color(_rng.randf_range(0.68, 0.99), _rng.randf_range(0.29, 0.87), 0.0)
	# Recent enamel repairs have narrow, intact shoulders. The duller
	# sheets have a wider worn patch near the edge of the coating.
	var age := smoothstep(0.36, 0.81, paint.g)
	var rub := 0.18 + 0.75 * age
	_stamp(r, Color(0.19, 0.89, 0), 0.24)
	_stamp(r.grow(-1), Color(0.49, 0.57, 0.018), z - 0.13)
	# A slightly proud pressed shoulder catches light beyond the recess.
	_stamp(r.grow(-2), Color(paint.r, 0.36, 0.11 * rub, rub), z + 0.095)
	_height.fill_rect(r.grow(-3), Color(z, z, z))
	# 15.625 mm per texel. Fade the handling zone into the undisturbed
	# enamel over 5–24 cm. Leave the height map flat across that zone.
	var width := 3 + roundi(age * 8.0) + (w + h) % 5
	for i in width + 1:
		_map.fill_rect(r.grow(-3 - i), Color(paint, rub * pow(1.0 - float(i) / width, 2.0)))
	if mini(w, h) > 62 and _repair.randf() < 0.46:
		_refinish(r.grow(-15), paint, z)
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
			_stamp(hatch.grow(-2), Color(paint.r * 0.92, 0.39, 0.03, 0.18), z - 0.06)
			_stamp(Rect2i(hatch.position + Vector2i(4, 4), Vector2i(4, 7)), well, z - 0.2)
	elif roll < 0.68:
		# Inspection stencils, paired latch tabs and a recessed stringer.
		_stamp(Rect2i(x + 10, y + 9, 4, 7), Color(0.87, 0.6, 0.33), z)
		for i in 3:
			_stamp(Rect2i(x + 18, y + 9 + i * 3, _rng.randi_range(5, 15), 1), Color(0.9, 0.6, 0.33), z)
		_stamp(Rect2i(x + 8, y + h - 13, w - 16, 3), well, z - 0.18)
		for i in [12, w - 18]:
			_stamp(Rect2i(x + i, y + h - 15, 6, 7), Color(0.65, 0.38, 0.32), z + 0.1)
