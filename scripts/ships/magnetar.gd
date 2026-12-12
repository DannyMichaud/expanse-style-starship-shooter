extends ShipDefs
## Laconian Imperial Navy Magnetar-class Dreadnought: an 850 m hull grown by
## the alien construction platform over Laconia, then fitted out for human
## crews. The grown hull's bow parts into two great jaws around the Axial
## Magnetic Field Projector (a spindle wound in lit coils), carapace sponsons
## swell along its flanks and six drives sit in a fluted crown at the stern.
## Everything human is bolted on in panelled plate: the command block on its
## back, gun barbettes, habitat decks on the sponsons, PDC mounts and masts.

const BELL_PROFILE := [[378.3, 16.0], [394.0, 21.0], [410.0, 25.0]]


# A ridge follows the ellipse around a loft as it tapers. The leading end
# grows out of the skin and the broader trailing lip casts a shadow into
# the channel behind it. Local coordinates let the same form wrap a spur.
static func _rib(d: Dictionary, hull: Array, z0: float, z1: float, a0: float, a1: float,
		width: float, lift: float, mat: String, xf := Transform3D.IDENTITY) -> void:
	var rings: Array = []
	var n := 12 if z1 - z0 > 120.0 else 6
	for i in n + 1:
		var t := float(i) / n
		var k := maxf(0.035, sin(t * PI) * (0.8 + 0.46 * t))
		var ang := lerpf(a0, a1, smoothstep(0.0, 1.0, t))
		var pt := round_point(hull, lerpf(z0, z1, t), ang, lift * k - width * 0.12)
		rings.append(_sec(pt.z, width * k, width * k, pt.y, pt.x))
	_loft(d, rings, mat, xf, {"round": 5 if width < 5.0 else 6, "collide": false})


# Align the scale to the surface normal midway through its turn. A
# round loft has a fixed frame, so a wide ellipse can stick out through
# the skin edge-on as the hull curves away from it. Account for its
# projected thickness at each station, burying both ends in the shell.
static func _scute(d: Dictionary, surface: Array, start: float, length: float,
		inlet: float, outlet: float, width: float, depth: float, split: bool,
		parent := Transform3D.IDENTITY) -> void:
	var phase := start * 0.047 + inlet * 2.3 + outlet * 1.7
	var bias := sin(phase)
	var mid := lerpf(inlet, outlet, 0.51 + 0.07 * bias)
	var size := hull_extent(surface, start + 0.5 * length)
	var rot := Basis(Vector3.BACK, atan2(sin(mid) * size[0], cos(mid) * size[1]))
	var inv := rot.transposed()
	var xf := parent * Transform3D(rot, Vector3.ZERO)
	var layers := [[], [], [], []]
	var count := 11 if length > 90.0 else 9
	for i in count:
		var t := float(i) / (count - 1)
		var lobe := 0.5 + 0.5 * cos(phase + t * 5.73)
		var spread := maxf(0.025, sin(t * PI))
		var turn := lerpf(t, smoothstep(0.0, 1.0, t), 0.62 + bias * 0.2)
		var angle := lerpf(inlet, outlet, turn) + (0.041 + 0.03 * bias) * spread * sin(phase + 4.7 * t)
		var radial := Vector2.from_angle(angle)
		var z := start + length * t
		var e := hull_extent(surface, z)
		var at := inv * Vector3(e[3] + 0.5 * e[0] * radial.x, e[2] + 0.5 * e[1] * radial.y, z)
		var normal := inv * Vector3(radial.x * e[1], radial.y * e[0], 0.0).normalized()
		# Narrow the leading edge and roll the trailing shoulder into
		# the underlying skin before its tangent diverges too far.
		# At the two shoulders the section turns away from the frame.
		# Pull in the unsupported side before its edge can cut across
		# the next scale. The widest part stays on the local tangent.
		var reach := 1.0 - smoothstep(0.09, 0.56, absf(normal.y))
		var broad := width * pow(spread, 0.96 + 0.21 * bias) * (0.67 + 0.35 * lobe + 0.13 * bias)
		broad *= 0.62 + 0.38 * reach
		var thick := depth * spread * (0.66 + 0.37 * t + 0.34 * lobe + 0.17 * bias)
		var extent := Vector2(thick * normal.x, broad * normal.y).length() * 0.5
		var lift := thick * (0.44 + 0.34 * spread + 0.14 * reach) - 1.47
		var centre := at + normal * (lift - extent)
		# The underlying ligament lies in shadow. Half as many
		# stations suffice here. Both sample counts include each end.
		if i % 2 == 0:
			var bed := centre - normal * (extent * 0.62)
			layers[0].append(_sec(z, thick * 1.36, broad * 0.89, bed.y, bed.x))
		layers[1].append(_sec(z, thick, broad, centre.y, centre.x))
		# Trace the outside of the parent ellipse. The ridge crests
		# once and the thinner branch rejoins it before the tip.
		var fork := smoothstep(0.08, 0.56, t) * spread
		var ridge := (lobe - 0.5) * 0.32 + bias * 0.11
		var shift := signf(outlet - inlet) * (0.21 + 0.29 * lobe) * fork
		for j in (2 if split else 1):
			# Sample the slender secondary branch at the same cadence
			# as the buried ligament under the shell.
			if j == 1 and i % 2:
				continue
			var u := ridge + (shift if j == 0 else -shift)
			var y := centre.y + 0.5 * broad * u
			var x := centre.x + 0.5 * thick * sqrt(1.0 - u * u)
			var k := (0.31 if j == 0 else 0.21) * spread
			# Seat the tips within the parent on convex turns.
			var seat := 0.31 * (1.0 - spread) + 0.074 * thick * k
			layers[2 + j].append(_sec(z, thick * k, broad * k * 0.84, y, x - seat))
	var materials := ["cover_alien2", "alien" if bias < 0.14 else "alien2", "alien2",
			"cover_alien2" if bias > 0.18 else "alien2"]
	var sides := [4, 8 if width < 24.0 else 10, 4 if width < 29.0 else 5, 4]
	# Narrow folds have no overhang. The pressure skin itself
	# backs them, so they need no separate underlayer.
	for i in range(1 if width < 24.0 else 0, 4 if split else 3):
		_loft(d, layers[i], materials[i], xf, {"round": sides[i], "collide": false, "open": true})
	if width > 19.0 and bias < 0.42:
		_lamellae(d, layers[1], xf, signf(inlet - outlet), phase, 4 if width > 29 else 3)


# Small overlapping leaves grow up one shoulder of a scale. Sweep around
# the parent ellipse from the buried edge towards its crest. Both tips
# tuck into the same slab, even where the scale bends over the flank.
static func _lamellae(d: Dictionary, scale: Array, xf: Transform3D, side: float,
		phase: float, count: int) -> void:
	var start: float = scale.front()[0]
	var span: float = scale.back()[0] - start
	for i in count:
		var sweep := sin(phase + 1.67 * i)
		var u := float(i) / (count - 1)
		var z0 := 0.096 + 0.42 * u + 0.029 * cos(phase + i)
		var length := 0.35 + sweep * 0.068 - 0.031 * u
		var leaf: Array = []
		for j in 7:
			var t := j / 6.0
			var z := start + span * (z0 + length * t)
			var e := hull_extent(scale, z)
			var spread := maxf(0.025, sin(t * PI))
			# Follow one shoulder, with the tips on separate meridians.
			# Cross the parent's slope only inside the buried end caps.
			var angle := side * (1.19 - 0.37 * t - u * 0.46 + 0.067 * sweep * spread)
			var w: float = minf(6.1, e[1] * (0.21 + 0.06 * sweep)) * spread
			var h: float = e[0] * spread * (0.31 + 0.09 * sweep)
			var x: float = e[3] + e[0] * 0.5 * cos(angle) - 0.63 + 0.083 * h
			var y: float = e[2] + e[1] * 0.5 * sin(angle)
			leaf.append(_sec(z, h, w, y, x))
		_loft(d, leaf, "alien" if sweep < -0.43 else "alien2", xf,
				{"round": 5, "collide": false, "open": true})


# Two fans fold back from the inner lip. Wider spacing on the short
# jaw leaves more dark mineral exposed between the leaves.
static func _inner_lip(d: Dictionary, jaw: Array, dir: float) -> void:
	var xf := Transform3D(axes(Vector3.DOWN * dir, Vector3.BACK), Vector3.ZERO)
	var rim: Array = []
	for i in 22:
		var t := i / 21.0
		var z := lerpf(-395.0, -122.0, t)
		var e := hull_extent(jaw, z)
		var spread := pow(maxf(0.01, sin(PI * t)), 0.62)
		var height := (11.9 + 2.6 * sin(t * 7.8 + dir * 0.61)) * spread
		var x: float = e[1] * 0.5 - dir * e[2] - 1.9
		rim.append(_sec(z, height, e[0] * 0.67 * spread, 0.0, x))
	_loft(d, rim, "alien", xf, {"round": 14, "collide": false})
	# Each leaf curls across the palate. Stagger the left and right
	# fans and fold the ends into the rim, leaving a dark valley along
	# the centre. The youngest leaves near the tip are short and thin.
	var count := 10 if dir > 0.0 else 7
	for side: float in [-1.0, 1.0]:
		for i in count:
			var u := float(i) / (count - 1)
			var curl := sin(1.41 * i + dir * 1.35 + side * 0.81)
			var z0 := -373.0 + 162.0 * u - 8.0 * sin(PI * u) + 3.1 * curl + 2.7 * side
			var length := 42.0 + 25.0 * u + 7.5 * curl
			var leaf: Array = []
			for j in 7:
				var t := j / 6.0
				var z := z0 + length * t
				var e := hull_extent(rim, z)
				var k := maxf(0.022, sin(PI * t))
				var angle := 1.39 - 1.27 * t - 0.13 * k * curl
				var height: float = e[0] * k * (0.48 + 0.11 * curl)
				var width: float = minf(10.6, e[1] * 0.26) * k * (0.79 + 0.31 * t)
				var y: float = side * e[1] * 0.5 * sin(angle)
				var x: float = e[3] + e[0] * 0.5 * cos(angle) + 0.23 * height - 0.78
				leaf.append(_sec(z, height, width, y, x))
			_loft(d, leaf, "alien" if curl < -0.49 else "alien2", xf,
					{"round": 5, "collide": false, "open": true})


# The blue light at the bow sits inside a cupped rosette. Its round
# surface and the thin filaments share the same translucent mineral.
# The leaves overlap at their roots and open towards the brightest end.
static func _rosette(d: Dictionary) -> void:
	_bell(d, Vector3.ZERO, [[-336.4, 0.1], [-336.2, 1.17], [-335.6, 2.19],
			[-334.5, 2.95], [-332.8, 3.47], [-330.1, 3.94], [-328.4, 3.95]],
			"cover_alien", Basis.IDENTITY, 36)
	_bell(d, Vector3.ZERO, [[-331.1, 3.63], [-330.6, 4.24], [-328.7, 5.06],
			[-325.6, 6.36], [-317.8, 9.37], [-314.0, 10.82]], "alien", Basis.IDENTITY, 36)
	for i in 9:
		var a := TAU * i / 9.0
		var curl := sin(a * 3.0 + 0.91)
		var xf := Transform3D(Basis(Vector3.BACK, a), Vector3.ZERO)
		var petal: Array = []
		var rim: Array = []
		# Station, radius, width and thickness on a curve turning
		# inwards where the growth meets the dark ridges behind it.
		for key: Array in [[-334.7, 2.59, 0.21, 0.23], [-333.4, 3.46, 0.70, 0.69],
				[-330.6, 4.28, 2, 0.92], [-327.2, 5.81, 3.95, 1.22],
				[-321.9, 8.33, 5.13, 1.86], [-317.6, 9.67, 4.9, 1.76],
				[-313.4, 11.2, 3.52, 1.54], [-308.6, 11.2, 0.14, 0.2]]:
			var t := inverse_lerp(-334.7, -308.6, key[0])
			var shift := 0.82 * curl * (1.0 - smoothstep(0.0, 0.43, t))
			var z: float = key[0] + shift
			var x: float = key[1] + shift * 0.39
			var y := sin(t * PI) * (0.66 * curl + 1.89 * t)
			petal.append(_sec(z, key[3], key[2], y, x))
			rim.append(_sec(z, key[3] * 0.48, key[2] * 0.24, y + key[2] * 0.28, x + key[3] * 0.38))
		_loft(d, petal, "alien2" if curl < 0.44 else "alien", xf, {"round": 8, "collide": false})
		_loft(d, rim, "alien2", xf, {"round": 5, "collide": false})


# The long side crease carries the converging scale tips. Follow the
# changing radius of the flank when placing the paired lips. Taper each
# one into the body before the base of the arch breaks the silhouette.
static func _lateral_fold(d: Dictionary, spon: Array, side: float) -> void:
	var axis := 0.0 if side > 0 else PI
	var paths := [[], [], [], [], []]
	for i in 53:
		var t := i / 52.0
		var z := lerpf(-101.0, 227.0, t)
		var swell := pow(maxf(0.014, sin(t * PI)), 0.52)
		# A long anterior fold opens like a shell valve. Behind that,
		# one shorter lobe curls under the heel of the arch. The bend
		# and both edges share these contours, including the return
		# into the shoulder, so a lip can't cross the central fissure.
		var fore := smoothstep(0.018, 0.21, t) * (1.0 - smoothstep(0.23, 0.54, t))
		var rear := smoothstep(0.49, 0.69, t) * (1.0 - smoothstep(0.71, 0.92, t))
		var wave := sin(t * 11.0 + 0.4 * side + 0.43 * rear)
		var arch := smoothstep(-53.0, 39.0, z) * (1.0 - smoothstep(150.0, 224.0, z))
		var bend := 0.12 * wave + 0.093 * sin(t * 5.6) + arch * 0.33 - 0.16 * fore + 0.081 * rear
		var gap := clampf(0.87 * fore + 0.45 * rear + 0.12 * (1.0 + cos(t * 21.2 + side)), 0.0, 1.0)
		var base := round_point(spon, z, axis + side * bend)
		# Seat the filament on the crest of the root at every station.
		var reach := (9.8 + 5.1 * fore + 2.6 * rear) * swell
		var edge := base.x + side * (reach - 1.7)
		var half_gap := (0.86 + gap * 3.34) * swell
		paths[0].append(_sec(z, reach, 12.4 * swell, base.y, edge - side * reach * 0.5))
		paths[1].append(_sec(z, 0.69 * swell, (0.34 + gap * gap * 1.89) * swell, base.y, edge))
		paths[2].append(_sec(z, 1.36 * reach, 28 * swell, base.y, edge - side * reach * 0.99))
		for j in 2:
			var offset := 1.0 if j == 0 else -1.0
			var mantle := fore if j == 1 else rear
			var radius := (5.1 + 0.96 * offset * wave + 1.8 * mantle) * swell
			# On the crest leave the upper rebate clear of the tall lip.
			var cut := smoothstep(85.0, 119.0, z) * (1.0 - smoothstep(119.0, 149.0, z))
			var height := (5.3 + 1.7 * offset * wave + 3.5 * mantle - (2.1 * cut if j == 0 else 0.0)) * swell
			var lift := (1.8 + 1.04 * offset * wave + 1.8 * mantle) * swell - 0.41 * half_gap
			paths[3 + j].append(_sec(z, radius * 2.0, height * 2.0,
					base.y + offset * (height + half_gap), edge + side * (lift - radius)))
	for i in 5:
		var mat: String = ["cover_alien2", "cover_alien", "cover_alien2", "alien2", "alien"][i]
		_loft(d, paths[i], mat, Transform3D.IDENTITY, {"round": 4 if i == 1 else 8, "collide": false, "open": true})
	_comb(d, paths[1], Transform3D.IDENTITY, side, 13)


# Short enamel fins alternate along the sides of a recess.
# Sample the same curved centreline as the vein and bury their
# roots between its lips. Leave the centre of the fold exposed.
static func _comb(d: Dictionary, path: Array, xf: Transform3D, side: float, count: int) -> void:
	var z0: float = path.front()[0]
	var span: float = path.back()[0] - z0
	for i in count:
		var t := (i + 0.5) / count
		var phase := 1.83 * i + 0.8 * side + 0.031 * z0
		var sign_y := 1.0 if i % 2 == 0 else -1.0
		var bow := sin(phase)
		var start := z0 + span * (0.044 + 0.79 * t) + 2.2 * bow
		var depth := minf(z0 + span - start, span * (1.47 + 0.35 * cos(phase)) / count)
		var size := 0.47 + 0.49 * sin(PI * t) + 0.17 * bow
		var rib: Array = []
		var lip: Array = []
		# The root runs down the fold and narrows to a hooked tip.
		for key: Array in [[0, 8.2, -3.3, 0.2], [0.17, 6.9, -1.2, 3.2],
				[0.36, 5.4, 0.22, 4.1], [0.61, 3.6, 0.54, 2.8],
				[0.82, 2.2, 0.42, 1.59], [0.95, 1.6, -0.14, 0.68], [1, 1.3, -1.2, 0.08]]:
			var z: float = start + depth * key[0]
			var e := hull_extent(path, z)
			var width: float = key[3] * size
			var reach: float = key[1] + key[3] * (0.19 * bow + 0.36 * cos(phase))
			var x: float = e[3] + side * (key[2] + width * 0.21 * bow)
			var y: float = e[2] + sign_y * maxf(reach, 0.67 * width + 0.5 * e[1] + 0.12)
			rib.append(_sec(z, width * 1.10, width * 1.35, y, x))
			lip.append(_sec(z, width * 0.41, width * 0.39, y + sign_y * width * 0.35,
					x + side * width * 0.41))
		_loft(d, rib, "alien" if bow < 0.51 else "alien2", xf, {"round": 6, "collide": false, "open": true})
		if bow < 0.51:
			_loft(d, lip, "alien2", xf, {"round": 5, "collide": false, "open": true})


# At each exposed deck insert the living shell recedes into a dark
# pocket. The widely spaced growths on either side of the opening
# taper into the same curved surface as the parent scale. In this
# frame X is outwards, Y runs around the shell and Z follows its rake.
static func _inlay(d: Dictionary, hull: Array, z: float, angle: float, lift: float) -> void:
	var at := round_point(hull, z, angle, lift)
	var slope := round_point(hull, z + 4.0, angle) - round_point(hull, z - 4.0, angle)
	var normal := Vector3(cos(angle), sin(angle), 0.0)
	var xf := Transform3D(axes(normal, slope), at)
	var frame := Transform3D(axes(xf.basis.z, xf.basis.x), at)
	var inv := xf.affine_inverse()
	var skirt: Array = []
	var lips := [[], []]
	# The same metal inserts sit in different stages of shell growth.
	# One roll climbs over the rim while its opposite pulls away.
	var phase := z * 0.023 + 0.84 * angle
	var sweep := 0.81 * sin(phase) + 0.32 * cos(angle * 2.0)
	# Distance along the hull, half width, thickness, lift.
	for p: Array in [[-18, 0.4, 0.6, -1], [-10, 3.3, 3, 1.1], [-6, 5.6, 6, 2.2],
			[-2, 6.8, 7, 2.5], [3, 6.6, 7, 2.6], [9, 4.6, 6, 2.2],
			[17, 2.7, 4, 1.7], [25, 0.4, 0.6, -1]]:
		var pt := inv * round_point(hull, z + p[0], angle)
		var blend := smoothstep(5.0, 17.0, absf(p[0]))
		var radius: float = p[1] * 0.91
		var height: float = p[2]
		var x: float = lerpf(-1.6, pt.x, blend) + p[3]
		var y: float = pt.y * blend + sweep * smoothstep(-7.0, 18.0, p[0]) * 4.0
		skirt.append(_sec(pt.z, height, radius * 2.3, y, x - 0.5 * height))
		for i in 2:
			var side := -1.0 if i == 0 else 1.0
			var shoulder := 0.6 + side * 0.42 * sweep
			var tuck := sin(phase + 0.076 * pt.z) * 0.09
			var roll := height * (0.23 + 0.41 * shoulder)
			lips[i].append(_sec(pt.z, roll, radius * (0.29 + 0.41 * shoulder),
					y + side * radius * (0.83 - 0.23 * shoulder + tuck), x + roll * (0.28 * shoulder - 0.36)))
	_loft(d, skirt, "cover_alien2", xf, {"round": 6, "collide": false})
	for i in 2:
		_loft(d, _smooth(lips[i], 2), "alien2" if i == 0 else "alien", xf, {"round": 6, "collide": false})
	# A chamfered graphite seal and a narrow worn metal rebate meet
	# the smaller round metalwork inside the much larger grown fold.
	_loft(d, [_sec(-2.1, 11.0, 9.2), _sec(1.12, 9.8, 8.2), _sec(1.38, 9.2, 7.6)],
			"hull2", frame, {"chamfer": 0.53, "collide": false})
	_bell(d, at, [[1.32, 2.78], [1.57, 2.47]], "dark", frame.basis, 12)
	_loft(d, [_sec(1.34, 6.6, 5.8, 0.32 * sweep), _sec(1.58, 5.8, 5.2, 0.12 * sweep),
			_sec(1.65, 5.1, 4.9)], "hull2" if sweep < -0.18 else "hull3", frame, {"round": 12, "open": true, "collide": false})
	# Broken arcs of the recessed seal emerge between the rollers.
	# Thicker lands sit on the open side and vanish under the shell.
	var arc := PI * (0.73 + 0.18 * cos(phase))
	var start := -arc * 0.5 + (PI if sweep > 0.0 else 0.0) + 0.83 * sin(angle + phase)
	for i in 5:
		var turn := start + arc * ((i + 0.5) / 5.0)
		var rot := frame.basis * Basis(Vector3.BACK, turn)
		var thickness := 0.51 + 0.24 * cos(phase + i * 1.3)
		_box(d, at + rot * Vector3(3.28, 0, 1.51), Vector3(thickness, 0.53 * arc, 0.29),
				"accent" if i == 2 else "hull3", false, rot)


# The pressure skin ends several metres short of the leading point.
# Wrap its flat end in a recurved keel, with a dark inner face and
# a thin polished edge that splits to follow the two sides of the jaw.
static func _prow(d: Dictionary, jaw: Array, dir: float) -> void:
	var tip: float = jaw.front()[0]
	var keel: Array = []
	var lip: Array = []
	for p: Array in [[-13, 0.14, 0.12, -5.7], [-10, 1.8, 1.1, -3.8], [-6, 3.5, 2.6, -1.8],
			[-2, 5.7, 3.9, -0.5], [0, 6.9, 4.8, 0.0], [5, 8.0, 5.6, 0.8],
			[12, 8, 6.5, 1.1], [25, 11, 8, 1.7], [44, 13, 9, 1.5], [68, 7, 6, 0], [83, 1, 1, -2]]:
		var z: float = tip + p[0]
		var e := hull_extent(jaw, z)
		var w: float = p[1]
		var h: float = p[2]
		var turn := smoothstep(0.0, 24.0, p[0])
		var y: float = e[2] + dir * (p[3] + turn * (e[1] - h) * 0.5)
		keel.append(_sec(z, w, h, y))
		lip.append(_sec(z, w * 0.33, h * 0.36, y + dir * h * 0.40))
	_loft(d, _smooth(keel, 2), "alien", Transform3D.IDENTITY, {"round": 12, "collide": false})
	_loft(d, _smooth(lip, 2), "alien2", Transform3D.IDENTITY, {"round": 8, "collide": false})
	for side: float in [-1.0, 1.0]:
		var vane: Array = []
		for i in 17:
			var t := i / 16.0
			var z := tip + 1.0 + 146.0 * t
			var k := maxf(0.03, sin(PI * t))
			var a := PI * 0.5 - side * (0.35 + 1.82 * smoothstep(0.0, 0.86, t))
			var pt := round_point(jaw, z, dir * a, 1.25 * k - 0.5)
			vane.append(_sec(z, k * 6.5, k * 5.1, pt.y, pt.x))
		_loft(d, vane, "alien", Transform3D.IDENTITY, {"round": 8, "collide": false, "open": true})


# The cheek plates continue up onto the brow. Each fork starts at
# the centreline, cups the base of a fitting, and runs back into a
# lateral scale. Work in the jaw's cross section so that the leading
# edges follow its changing camber, even on the shorter lower jaw.
static func _brow(d: Dictionary, jaw: Array, dir: float, stations: Array) -> void:
	for i in stations.size():
		var z: float = stations[i]
		var skin := round_point(jaw, z, dir * PI * 0.5)
		# Low metal insert in a larger oval of dark mineral.
		var xf := Transform3D(axes(Vector3.RIGHT, Vector3.UP * dir), skin)
		_loft(d, [_sec(-2, 11, 18), _sec(2.9, 10, 14), _sec(4.8, 7, 8)],
			"cover_alien2", xf, {"round": 12, "collide": false})
		_loft(d, [_sec(4.3, 6.6, 6.6), _sec(5.2, 5.7, 5.7), _sec(5.8, 4.7, 4.7)],
			"hull2", xf, {"chamfer": 0.68, "collide": false})
		var end := minf(z + 96.0, -60.0)
		_shell(d, jaw, z - 10.0, end - 12.0, dir * PI * 0.5, 0.34, 5.0, "alien2", 12)
		_rib(d, jaw, z - 7.0, end - 9.0, dir * PI * 0.5, dir * PI * 0.5 + 0.06 * sin(i + dir), 5.4, 3.1, "alien")
		for side: float in [-1.0, 1.0]:
			var phase := side * dir + i * 1.82
			var start := z - 42.0 - 9.0 * cos(phase)
			var paths := [[], [], []]
			for j in 17:
				var t := j / 16.0
				var at := lerpf(start, end - 7.0 + 5.0 * sin(phase), t)
				var e := hull_extent(jaw, at)
				var k := maxf(0.025, sin(PI * t))
				# The outer edge flares at the trailing end of each cup.
				var flare := smoothstep(z - 13.0, end, at)
				var span: float = 0.5 * e[0] * (0.61 + 0.06 * sin(phase))
				var width: float = k * (10.0 + 0.13 * e[0] * flare)
				var depth := k * (5.0 + 3.6 * flare)
				var x := side * (k * 8.0 + flare * span)
				var y: float = 0.5 * e[1] * sqrt(maxf(0.0, 1.0 - pow(2.0 * x / e[0], 2)))
				var crown: float = e[2] + dir * (y + 1.84 * k - 0.84)
				if j % 2 == 0:
					paths[0].append(_sec(at, width * 1.3, depth * 1.5, crown - dir * depth * 0.46, x))
				paths[1].append(_sec(at, width, depth, crown, x))
				paths[2].append(_sec(at, width * 0.33, depth * 0.42, crown + dir * depth * 0.38,
					x - side * width * 0.19))
			_loft(d, paths[0], "cover_alien2", Transform3D.IDENTITY, {"round": 6, "collide": false, "open": true})
			_loft(d, paths[1], "alien2", Transform3D.IDENTITY, {"round": 10, "collide": false, "open": true})
			_loft(d, paths[2], "alien", Transform3D.IDENTITY, {"round": 6, "collide": false, "open": true})


# A rolled edge follows the retreating jaw over the rising shoulder.
# Evaluate both elliptical surfaces at each height. A smooth maximum
# rounds the crease where the visible surface changes from jaw to body.
static func _cheek(d: Dictionary, jaw: Array, body: Array, side: float, dir: float) -> void:
	var layers := [[], [], []]
	for i in 19:
		var t := i / 18.0
		var z := lerpf(-167.0, -61.0, t)
		var y := dir * (49.0 - 23.0 * smoothstep(0.0, 0.79, t) + 4.0 * t)
		var widths: Array[float] = []
		for surface: Array in [jaw, body]:
			var e := hull_extent(surface, z)
			widths.append(0.5 * e[0] * sqrt(maxf(0.0, 1.0 - pow(2.0 * (y - e[2]) / e[1], 2.0))))
		var x := maxf(widths[0], widths[1]) + 3.2 * pow(maxf(0.0, 1.0 - absf(widths[0] - widths[1]) / 12.8), 2)
		var k := maxf(0.025, sin(t * PI))
		var outside := x + k * 3.2 - 1.6
		layers[0].append(_sec(z, k * 16, k * 26, y, side * (outside - 8.0 * k)))
		layers[1].append(_sec(z, k * 8.4, k * 14, y - dir * 5.7 * k, side * (outside - 3.1 * k)))
		layers[2].append(_sec(z, k * 4.1, k * 5.5, y - dir * 9.3 * k, side * (outside - k)))
	for i in layers.size():
		_loft(d, layers[i], "alien" if i == 2 else "alien2", Transform3D.IDENTITY, {"round": 10, "collide": false})


# A deep fold on each cheek opens out under the brow. The longer jaw
# has a high, swept hood. Its counterpart is narrower and opens aft.
# Keep the fan on its own jaw so that it moves with the outer scales.
static func _gill(d: Dictionary, jaw: Array, side: float, dir: float) -> void:
	var upper := dir > 0.0
	var start := (-352.0 if upper else -304.0) + 3.2 * side
	var span := 167.0 if upper else 133.0
	var bed: Array = []
	var hood: Array = []
	var lip: Array = []
	var sill: Array = []
	for i in 27:
		var t := i / 26.0
		var z := start + span * t
		var e := hull_extent(jaw, z)
		var swell := maxf(0.015, sin(PI * t))
		var k := pow(swell, 0.72) * (1.22 - 0.59 * t if upper else 0.49 + 0.74 * t)
		var climb := sin(t * 5.6 + 0.25 * side + (0.0 if upper else 1.3))
		var x: float = e[0] * 0.5 + 9.0 * k - 2.1
		var y: float = e[2] + dir * (2.4 + 5.2 * climb)
		var gap := k * (6.1 + 1.6 * sin(9.4 * t - side))
		var rise := k * (10.0 + 2.9 * climb)
		bed.append(_sec(z, 15 * k, 3.4 * gap, y, side * (x - 7.5 * k)))
		hood.append(_sec(z, 13 * k, rise, y + dir * (gap + 0.39 * rise), side * (x - 3.4 * k)))
		lip.append(_sec(z, 5 * k, 0.36 * rise, y + dir * (gap + rise * 0.1), side * (x + 1.5 * k)))
		sill.append(_sec(z, 9.6 * k, 7.1 * k, y - dir * (gap + 2.7 * k), side * (x - 3.3 * k)))
	var xf := Transform3D.IDENTITY
	_loft(d, bed, "cover_alien2", xf, {"round": 8, "collide": false})
	_loft(d, hood, "alien", xf, {"round": 10, "collide": false})
	_loft(d, lip, "alien2", xf, {"round": 7, "collide": false})
	_loft(d, sill, "alien2" if upper else "alien", xf, {"round": 8, "collide": false})

	# The blades flare from a crowded root. Each bears a small, pale
	# inclusion tucked inside the shadow of the neighbouring blade.
	var count := 14 if upper else 9
	for j in count:
		var u := float(j) / (count - 1)
		var curl := sin(4.8 * u + side)
		var z0 := start + span * (0.14 + 0.45 * u + 0.13 * u * u)
		var sweep := 11.0 + 12.0 * u + 5.0 * curl
		var blade: Array = []
		var pearl: Array = []
		for i in 8:
			var t := i / 7.0
			var z := z0 + sweep * t
			var e := hull_extent(bed, z)
			var k := maxf(0.04, sin(PI * t))
			var arc := (0.84 - 1.61 * t - 0.34 * k * curl + 0.12 * k * sin(1.73 * j)) * dir
			var w: float = e[0] * k * (0.22 + 0.09 * cos(1.17 * j))
			var x: float = e[3] + side * (0.5 * e[0] * cos(arc) - 0.8 + 0.78 * k)
			var y: float = e[2] + 0.5 * e[1] * sin(arc)
			blade.append(_sec(z, w, w * 1.25, y, x))
			if i > 1 and i < 6:
				var size := w * (0.34 if i == 3 or i == 4 else 0.03)
				pearl.append(_sec(z, size, size, y + 0.23 * dir * w, x + side * w * 0.46))
		_loft(d, blade, "alien2" if j % 4 == 0 else "alien", xf, {"round": 6, "collide": false, "open": true})
		if j % 5 != 1:
			_loft(d, pearl, "cover_alien", xf, {"round": 4, "collide": false, "open": true})


# The bed and filament both have a vertex at the crown of their
# cross section (+X in this frame). Bury half the filament in the bed
# so no daylight is visible beneath the light along a grazing ray.
static func _lit_ridge(d: Dictionary, path: Array, xf: Transform3D, depth: float) -> void:
	var bed := []
	var core: Array = []
	for row: Array in path:
		var size: float = row[1]
		bed.append(_sec(row[0], size * depth, size * 8.5, row[3], row[4] - size * depth * 0.5))
		core.append(_sec(row[0], row[1] * 0.62, row[2] * 0.62, row[3], row[4]))
	_loft(d, bed, "cover_alien2", xf, {"round": 6, "collide": false})
	_loft(d, core, "cover_alien", xf, {"round": 4, "collide": false})


static func _filaments(d: Dictionary, hull: Array, z0: float, z1: float, angle: float, side: float) -> void:
	var xf := Transform3D(Basis(Vector3.BACK, angle), Vector3.ZERO)
	var inv := xf.basis.transposed()
	var stem := []
	var profile: Array[Vector2] = []
	var lips := [[], []]
	for i in 41:
		var t := i / 40.0
		var z := lerpf(z0, z1, t)
		var bend := angle + side * (0.14 * sin(5.1 * t + angle) - 0.085 * cos(8.3 * t + side))
		var taper := smoothstep(0.0, 0.28, 1.0 - t) * smoothstep(0.0, 0.10, t + 0.039)
		var k := maxf((0.51 + 0.56 * sin(t * PI)) * taper, 0.035)
		var height := 4.11 * k - 0.8
		var vein := inv * round_point(hull, z, bend, height)
		profile.append(Vector2(bend, height))
		stem.append(_sec(z, 0.64 * k, 0.64 * k, vein.y, vein.x))
		for j in 2:
			var shift := side * (-1.0 if j == 0 else 1.0)
			var off := 0.12 + 0.062 * sin(14.0 * t + shift * 1.48)
			var lift := 1.8 * k - 0.6 if j == 0 else k - 0.92
			var lip := round_point(hull, z, bend + off * shift, lift)
			lips[j].append(_sec(z, 3.8 * k, 3.8 * k, lip.y, lip.x))
	_lit_ridge(d, stem, xf, 8.5)
	for lip: Array in lips:
		_loft(d, lip, "alien2", Transform3D.IDENTITY, {"round": 6, "collide": false})

	# Branch at a station of the stem. Follow its tangent at
	# first, then arc over one lip and disappear under a cheek plate.
	for i in 3:
		var branch := []
		var start := 4 + i * 8
		var count := 9
		var reach := (0.40 + 0.11 * sin(i + angle)) * side
		for j in count + 1:
			var t := float(j) / count
			var parent: Array = stem[start + j]
			var anchor := profile[start + j]
			var a := anchor.x + reach * smoothstep(0.0, 1.0, t)
			var lift := lerpf(anchor.y, -1.4, smoothstep(0.34, 0.91, t)) - 0.29 * sin(PI * t)
			var pt := inv * round_point(hull, parent[0], a, lift)
			var width: float = maxf(0.025, parent[1] * 0.72 * (1.0 - t * t))
			branch.append(_sec(pt.z, width, width, pt.y, pt.x))
		_lit_ridge(d, branch, xf, 14.0)
		_rib(d, hull, stem[start][0], stem[start + count][0], angle - 0.11 * side, angle - 0.53 * side, 4.2, 0.8, "alien2")


# Follow the stations of the bent arch. The vein sits halfway into
# the crown of a darker, much broader tendon.
static func _arch_vein(d: Dictionary, lead: Array, xf: Transform3D, side: float, scale: float) -> void:
	var roll := Basis(Vector3.BACK, side * PI * 0.5)
	var inv := roll.transposed()
	var mount := xf * Transform3D(roll, Vector3.ZERO)
	var layers := [[], [], [], []]
	for i in (lead.size() - 1) * 2:
		var a: Array = lead[i / 2]
		var b: Array = lead[i / 2 + 1]
		var z: float = lerpf(a[0], b[0], 0.5 * (i % 2))
		var t := z / (177.0 * scale)
		var taper := maxf(0.04, sin(t * PI))
		var k := pow(taper, 0.72) * (1.08 - 0.41 * t)
		var pitch := 1.21 + 0.78 * smoothstep(0.07, 0.91, t) + 0.11 * sin(11.0 * t + side)
		var at := inv * round_point(lead, z, side * pitch)
		# Bury the first bend under the lateral channel. The two
		# illuminated threads occupy separate creases where they cross.
		var crest := at.x + 6.9 * k - 1.1 - 3.1 * (1.0 - smoothstep(0.23, 0.42, t))
		var thickness := 10.3 * k
		layers[0].append(_sec(z, thickness, 17.2 * k, at.y, crest - thickness * 0.5))
		var vein := k * (0.78 + 0.19 * sin(t * 24.0 + side))
		layers[1].append(_sec(z, vein, vein, at.y, crest))
		# Both lips thicken at the fan, then diverge asymmetrically
		# before they sweep in under the thread at the tip.
		for j in 2:
			var sign_y := 1.0 if j == 0 else -1.0
			var flare := 0.5 + 0.5 * cos(10.4 * t - sign_y * 1.8 + side * 0.86)
			var span := (6.5 + 4.5 * flare) * k
			var y := at.y + sign_y * (span * 0.5 + 1.9 * k)
			var x := crest - (4.8 - 1.65 * flare) * k
			layers[2 + j].append(_sec(z, 7.2 * k, span, y, x))
	_comb(d, layers[1], mount, 1.0, 7)
	var materials := ["cover_alien2", "cover_alien", "alien2", "alien"]
	for i in 4:
		_loft(d, layers[i], materials[i], mount, {"round": 4 if i == 1 else 8, "collide": false, "open": true})


# A narrow crown overlaps the tip of the arch, extending its sweep
# into a finer, slightly hooked point. Its trailing edge branches off
# into a shorter vane. Both pieces stay with the parent arch in a tear.
static func _arch_tip(d: Dictionary, lead: Array, xf: Transform3D, scale: float, chord: float) -> void:
	var crown: Array = []
	var edge: Array = []
	# Station, width, height, camber and sweep in the local arch frame.
	for p: Array in [[111, 4, 2, 9, 68], [124, 28, 16, 9, 93], [140, 30, 19, 8, 119],
			[155, 27, 15.5, 6, 141], [168, 19, 8.7, 3, 155], [177, 9, 4.7, 0, 163],
			[181, 5.3, 2.7, -1.2, 166], [184, 2.2, 1.4, -2.6, 168], [187, 0.14, 0.11, -4.3, 169]]:
		var z: float = p[0] * scale
		var w: float = p[1] * chord
		var h: float = p[2]
		var x: float = p[4] * chord
		crown.append(_sec(z, w, h, p[3], x))
		edge.append(_sec(z, w * 0.26, h * 0.56, p[3], x + w * 0.41))
	_loft(d, _smooth(crown, 3), "alien", xf, {"round": 12, "collide": false})
	_loft(d, _smooth(edge, 3), "alien2", xf, {"round": 8, "collide": false})
	var vane: Array = []
	for p: Array in [[80, 1, 0], [99, 8, -1], [120, 11, 2], [138, 10, 3], [149, 8, 5],
			[157, 6, 8], [164, 3, 11], [169, 0.14, 14]]:
		var pt := round_point(lead, p[0] * scale, 0.0)
		vane.append(_sec(pt.z, p[1] * chord, p[1] * 0.64, pt.y, pt.x + p[2] * chord))
	_loft(d, _smooth(vane, 3), "alien2", xf, {"round": 8, "collide": false})


# A narrow lobe grows from the back of the arch. It leaves the main
# sweep at the turn, opening a sliver of sky between the two edges.
static func _arch_fork(d: Dictionary, xf: Transform3D, scale: float, chord: float) -> void:
	# The dorsal branch curls towards the outer arch. The two on
	# the flanks open out further, with unequal trailing lobes.
	var stem: Array = []
	var keel: Array = []
	var profile := [[41,66,4,1], [56,76,5,14], [73,82,6,24], [87,98,7,27],
			[100,122,6,18], [110,144,3,12], [121,158,0,6], [133,165,-2,0.2]]
	if xf.basis.z.y > 0.5:
		profile = [[41,66,4,1], [56,76,5,14], [73,85,6,26], [87,109,8,30],
				[98,135,8,23], [111,152,4,16], [126,161,-1,9], [148,157,-6,0.2]]
	elif xf.basis.z.x < 0.0:
		profile = [[41,66,4,1], [56,76,5,14], [73,85,6,24], [84,102,9,22],
				[93,123,6,18], [99,146,3,15], [103,160,0,8], [111,173,-2,0.2]]
	for key: Array in profile:
		var z: float = key[0] * scale
		var x: float = key[1] * chord
		var width: float = key[3]
		stem.append(_sec(z, width * chord, width * 0.81, key[2], x))
		keel.append(_sec(z, width * chord * 0.42, width * 0.35, key[2], x + width * chord * 0.41))
	_loft(d, _smooth(stem, 3), "alien", xf, {"round": 10, "collide": false})
	_loft(d, _smooth(keel, 3), "alien2", xf, {"round": 6, "collide": false})


# Two roots grow together around an open fenestra, then sweep back into
# one hooked tip. The three processes differ in length, rake and camber.
# Local Z grows out from the axis, local X points toward the drive crown.
static func _vertebral_arch(d: Dictionary, axis: Vector3, root: Vector3, scale: float, chord: float) -> void:
	var xf := Transform3D(axes(Vector3.BACK, axis), root)
	var lead := _smooth([
		_sec(0, 84 * chord, 56, 0, -55 * chord),
		_sec(40 * scale, 71 * chord, 48, 2, -31 * chord),
		_sec(87 * scale, 52 * chord, 31, 9, 25 * chord),
		_sec(120 * scale, 67 * chord, 23, 10, 81 * chord),
		_sec(150 * scale, 37 * chord, 14, 8, 132 * chord),
		_sec(177 * scale, 3, 2, 0, 163 * chord)], 3)
	var trailing := _smooth([
		_sec(0, 61 * chord, 45, 0, 74 * chord),
		_sec(38 * scale, 39 * chord, 36, 2, 67 * chord),
		_sec(67 * scale, 32 * chord, 24, 5, 69 * chord),
		_sec(98 * scale, 38 * chord, 21, 8, 82 * chord),
		_sec(126 * scale, 25 * chord, 15, 9, 93 * chord)], 3)
	_loft(d, lead, "alien2", xf, {"round": 14})
	_loft(d, trailing, "alien2", xf, {"round": 12})
	_arch_tip(d, lead, xf, scale, chord)
	_arch_fork(d, xf, scale, chord)
	for side: float in [-1.0, 1.0]:
		_arch_vein(d, lead, xf, side, scale)
		# A shallow fork sweeps from the leading edge down towards
		# the vein. Its short inner lobe curls in towards the root.
		var roll := 0.18 * sin(3.4 * scale + side)
		_scute(d, lead, 7 * scale, 116 * scale, side * (2.95 + roll), side * 2.04,
				23.0 * chord, 5.8, true, xf)
		_scute(d, lead, 36 * scale, 60 * scale, side * 2.69, side * (1.89 - roll),
				11.0 * chord, 4.2, false, xf)
		_rib(d, lead, 3.0, 133 * scale, side * 2.3, side * 2.65, 9, 1.2, "alien2", xf)
		_rib(d, trailing, 8.0, 116 * scale, side * 1.75, side * 1.02, 13, 2, "alien2", xf)
		# The thick root contains a smaller fan of tapered tendon ridges.
		for i in 5:
			var t := i / 4.0
			var bow := sin(PI * t + side * 0.74)
			var start := (7.0 + i * 9.0 + 4.0 * bow) * scale
			var end := (43.0 + i * 13.0 + 8.0 * bow) * scale
			var a0 := side * (2.75 - 0.25 * t)
			var a1 := side * (1.29 + 0.21 * bow)
			_rib(d, trailing, start, end, a0, a1, 9.0 - t * 4.0, 1.6, "alien", xf)
			_rib(d, trailing, start + 2, end - 2, a0, a1, 3.9 - t * 1.4, 4.4 - t * 2.0, "alien2", xf)
		for i in 6:
			var bow := sin(i * 1.23 + side * scale)
			var z := (9.0 + i * 13.0 + 4.0 * bow) * scale
			_rib(d, lead, z, z + (46 + 7 * bow) * scale, side * (2.84 + 0.12 * bow), side * 2.01,
					5.1 - i * 0.39, 0.5, "alien2", xf)


# The shell rises at either end of an inserted pressure deck and recedes
# below the viewports. Both shoulders follow the supporting hull's camber
# and lateral drift, including the off-axis sponsons.
static func _shoulders(d: Dictionary, hull: Array, deck: Array, dir: float, rise: float) -> void:
	var z0: float = deck.front()[0]
	var z1: float = deck.back()[0]
	var half_width: float = deck[1][1] * 0.5
	# Axial station, lateral offset, beam, height of lip and depth of root.
	var profile := [
		[z0 - 15, 0.66, 0.12, -0.04, 0.18], [z0 - 4, 0.79, 0.94, 0.47, 1.12],
		[z0 + 6, 0.92, 1.04, 0.84, 1.44], [z0 + 16, 1.15, 0.79, 0.19, 0.89],
		[z1 - 21, 1.19, 0.78, 0.08, 0.79], [z1 - 6, 0.95, 1.20, 0.75, 1.36],
		[z1 + 3, 0.69, 1.01, 0.51, 1.15], [z1 + 22, 0.45, 0.14, -0.06, 0.24]]
	for side: float in [-1.0, 1.0]:
		var keys: Array = []
		var webs: Array = []
		var ledge: Array = []
		for p: Array in profile:
			var pt := round_point(hull, p[0], PI * 0.5 * dir)
			keys.append(_sec(pt.z, half_width * p[2], rise * p[4],
				pt.y + dir * rise * (p[3] - p[4] * 0.5), pt.x + side * half_width * p[1]))
			# Buttress the overhang at the sides of the pressure deck. The
			# thin second lip follows the outside of the roll into the skin.
			var x: float = pt.x + side * half_width * p[1]
			webs.append(_sec(pt.z, half_width * p[2] * 1.65, rise * p[4] * 1.56,
				pt.y + dir * rise * (p[3] - p[4] * 0.98), x))
			ledge.append(_sec(pt.z, half_width * p[2] * 0.39, rise * p[4] * 0.29,
				pt.y + dir * rise * (p[3] - p[4] * 0.30), x + side * half_width * 0.41 * p[2]))
		_loft(d, _smooth(webs, 2), "alien", Transform3D.IDENTITY, {"round": 8, "collide": false})
		_loft(d, _smooth(keys, 2), "alien2", Transform3D.IDENTITY, {"round": 8, "collide": false})
		_loft(d, _smooth(ledge, 2), "alien", Transform3D.IDENTITY, {"round": 6, "collide": false})


# The high dorsal and ventral shoulders sweep back into the shell.
# Each crest follows the curvature of the pressure hull, sweeping past
# the raised human deck and leaving the centre of the deck clear.
static func _mantle(d: Dictionary, hull: Array, z: float, dir: float) -> void:
	# The forward crest rolls over in a single wave. The broader rear
	# shoulder opens into two lobes, the larger wrapping up to the deck.
	var profile := [
		[-73,41,3,-4,3],[-52,35,16,2,16],[-39,30,22,10,20],
		[-26,27,24,19,24],[-15,24,22,21,22],[-4,21,17,19,19],
		[11,23,19,19,21],[23,24,21,20,23],[34,19,17,16,17],[56,9,3,-3,4]]
	if z > 0.0:
		profile = [
			[-71,37,3,-4,3],[-47,30,15,6,14],[-34,26,18,14,21],
			[-25,23,19,16,20],[-12,24,16,14,17],[1,30,20,16,20],
			[17,29,22,22,23],[29,22,19,23,24],[45,12,14,13,18],[61,7,3,-3,4]]
	for side: float in [-1.0, 1.0]:
		var sweep := 0.99 + 0.08 * dir * side + 0.09 * sin(z)
		var root: Array = []
		var fold: Array = []
		var ridge: Array = []
		# Station, lateral offset, width, height and thickness.
		for p: Array in profile:
			var z_at: float = z + p[0] * sweep
			var e := hull_extent(hull, z_at)
			var x: float = e[3] + p[1] * side
			# The ends lie far enough off-axis that the keel height
			# leaves them hanging above the curved shell.
			var ratio: float = 2.0 * p[1] / e[0]
			var bed: float = e[2] + dir * 0.5 * e[1] * sqrt(maxf(0.0, 1.0 - ratio * ratio))
			var wave := sin(0.082 * z_at + 0.51 * side)
			var y: float = bed + p[3] * dir * (sweep - 0.08 + 0.078 * wave)
			root.append(_sec(z_at, p[2] * 1.15, p[4] * 1.34, y - dir * p[4] * 0.54, x + side * p[2] * 0.13))
			fold.append(_sec(z_at, p[2], p[4], y, x))
			ridge.append(_sec(z_at, p[2] * (0.27 + 0.10 * wave), p[4] * (0.33 + 0.11 * wave),
					y + dir * p[4] * (0.29 - 0.08 * wave), x + side * p[2] * (0.31 + 0.095 * wave)))
		var xf := Transform3D.IDENTITY
		var base := _smooth(root, 2)
		_loft(d, base, "cover_alien2", xf, {"round": 10, "collide": false})
		var crest := _smooth(fold, 3)
		_loft(d, crest, "alien", xf, {"round": 14, "collide": false})
		_loft(d, _smooth(ridge, 2), "alien2", xf, {"round": 8, "collide": false})
		_mantle_lip(d, crest, z, side, dir, sweep)
		_flutes(d, crest, base, z, side, dir, sweep)


# A second growth curls over the crest. Its thin margin lifts away in
# the middle, exposing a dark undercut before it rejoins the shoulder.
static func _mantle_lip(d: Dictionary, crest: Array, z: float, side: float, dir: float, sweep: float) -> void:
	var web: Array = []
	var margin: Array = []
	var bead: Array = []
	var aft := z > 0.0
	# Axial station, breadth, lift above the parent surface and roll.
	var keys := [[-56,0.5,-2,0.24],[-44,5,0,0.19],[-30,9,1,0.24],[-19,10,3.8,0.31],
			[-8,8,5.6,0.34],[5,7,4,0.31],[21,6,1,0.26],[35,3,0,0.17],[42,0.4,-2,0.13]]
	if aft:
		keys = [[-47,0.5,-2,0.17],[-33,5,0,0.27],[-17,7,2,0.34],[-6,9,1.6,0.31],
				[8,12,2,0.24],[24,10,5,0.33],[34,8,4.5,0.37],[45,4,1,0.32],[53,0.4,-2,0.27]]
	for p: Array in keys:
		var at_z: float = z + p[0] * sweep
		var e := hull_extent(crest, at_z)
		var width: float = p[1]
		var lift: float = p[2] * (1.03 + 0.16 * side * dir)
		var x: float = e[3] + side * e[0] * p[3]
		var y: float = e[2] + dir * 0.5 * e[1] * sqrt(1.0 - 4.0 * p[3] * p[3])
		web.append(_sec(at_z, width, width * 0.76, y + dir * (0.5 * lift - 1.4), x))
		margin.append(_sec(at_z, width * 0.81, width * 0.45, y + dir * lift, x + side * width * 0.24))
		bead.append(_sec(at_z, width * 0.23, width * 0.18, y + dir * (lift + width * 0.08),
				x + side * width * 0.60))
	var xf := Transform3D.IDENTITY
	var bed := _smooth(web, 2)
	_loft(d, bed, "cover_alien2", xf, {"round": 8, "collide": false})
	_loft(d, _smooth(margin, 3), "alien2", xf, {"round": 10, "collide": false})
	_loft(d, _smooth(bead, 2), "alien", xf, {"round": 6, "collide": false})
	# A fine strand shows through the undercut only where the outer
	# enamel lifts. Bury both ends in the dark supporting membrane.
	var vein: Array = []
	for i in range(2, 15):
		var row: Array = bed[i]
		var t := (i - 2) / 12.0
		var phase := t * 9.5 + side * dir + z * 0.09
		var width := 0.05 + 0.33 * sin(PI * t)
		var x: float = row[4] + side * (0.50 * row[1] + 0.14 * sin(phase) + width - 0.42)
		var y: float = row[3] + dir * 0.08 * row[2] * cos(phase)
		vein.append(_sec(row[0], width, width, y, x))
	_loft(d, vein, "cover_alien", xf, {"round": 4, "collide": false})


# Span the shoulder from its shadowed root to the overhanging lip.
# Sample both surfaces at the height of each cross-section. The seam
# follows whichever surface is exposed as the two merge.
static func _flutes(d: Dictionary, crest: Array, base: Array, z: float, side: float, dir: float, sweep: float) -> void:
	var local := Transform3D(axes(Vector3.RIGHT * side, Vector3.UP * dir), Vector3.BACK * z)
	var count := 8 if z > 0.0 else 5
	for j in count:
		var t := float(j) / (count - 1)
		# The widest part of the rolled shoulder carries one thick fin.
		# Lesser folds cluster against its root. A common rake keeps the
		# tips in order on the inside of the curve.
		var peak := 0.55 + 0.19 * side * dir
		var swell := exp(-pow((t - peak) * 4.3, 2.0))
		var axial := z + (-26.0 + 51.0 * t + 2.9 * sin(6.0 * (t - peak))) * sweep
		var shape := hull_extent(crest, axial)
		var flute: Array = []
		var edge: Array = []
		var rake := 8.0 + 10.0 * t if z > 0.0 else 17.0 + 8.0 * t
		var curve := sin(PI * t + 0.24 * dir * side)
		var curl := cos(1.78 * j + 0.071 * z)
		# The high end runs down the face of the rolled crest even
		# if the sweep places it well forward of the flute's root.
		var high := hull_extent(crest, axial - rake * 0.49)
		var toe: float = dir * shape[2] - shape[1] * (0.66 + 0.25 * curve)
		var tip: float = dir * high[2] + high[1] * (0.26 + 0.11 * curl)
		for k in 11:
			var u := k / 10.0
			var amp := maxf(0.035, sin(u * PI))
			var at_z := axial + rake * (0.51 - u) - (3.1 + 2.0 * swell + 0.61 * curl) * amp
			var height := lerpf(toe, tip, u)
			var x := 0.0
			for surface: Array in [base, crest]:
				var e := hull_extent(surface, at_z)
				var h: float = 2.0 * (height - e[2] * dir) / e[1]
				x = maxf(x, e[3] * side + 0.5 * e[0] * sqrt(maxf(0.0, 1.0 - h * h)))
			var y := (z - at_z) * side * dir
			var width := amp * (5.6 + 4.2 * swell + 0.8 * curve + 1.5 * curl)
			var outer := x + (3.8 + 2.8 * swell + 1.38 * curl) * amp - 1.71
			flute.append(_sec(height, width * 0.72, width, y, outer - width * 0.36))
			edge.append(_sec(height, width * 0.39, width * (0.25 + 0.13 * u),
					y + side * dir * width * (0.27 - 0.15 * u), outer - width * 0.16))
		_loft(d, flute, "cover_alien2", local, {"round": 6, "collide": false, "open": true})
		_loft(d, edge, "alien2", local, {"round": 6, "collide": false, "open": true})


# Wrap the flat end of each sponson and turn inward toward the narrow
# waist. The shell and its tapered lips travel with the flank in a tear.
static func _haunch(d: Dictionary, spon: Array, side: float) -> void:
	var keys: Array = []
	for p: Array in [[216, 21, 32, -1, -4], [235, 34, 33, -2, -2], [249, 30, 28, -1, -1],
			[261, 24, 21, 0, 0], [271, 21, 15, 3, -6], [282, 18, 12, 7, -15],
			[295, 9, 6, 9, -25], [300, 2, 2, 9, -32]]:
		var e := hull_extent(spon, minf(p[0], 260.0))
		keys.append(_sec(p[0], p[1], p[2], p[3], e[3] + side * p[4]))
	var fold := _smooth(keys, 3)
	_loft(d, fold, "alien2", Transform3D.IDENTITY, {"round": 16, "collide": false})
	var angle := 0.0 if side > 0.0 else PI
	for i in 3:
		var offset := i - 1.0
		_rib(d, fold, 221.0 + i * 4.0, 299, angle + side * (offset * 0.89 + 0.27),
			angle + side * (0.34 * offset - 0.61), 7.0 - absf(offset), 1.1, "alien")


# The living shell folds around the pressure deck like two eyelids.
# Both use the actual window line as datum, leaving a clear opening even
# where the hull swells up under the sill. The top turns onto the roof
# and the lower lip continues down the side of the carapace.
static func _deck_rim(d: Dictionary, hab: Array, spon: Array, side: float) -> void:
	for dir: float in [-1.0, 1.0]:
		var paths := [[], [], [], [], []]
		var face := "left" if dir < 0.0 else "right"
		# Z, axial sweep of the shoulder, width, brow, sill and roof.
		var profile := [
			[-98, -2, 1, -1, 0, 0.1], [-79, -1, 6, -1.4, 1.2, 2.4], [-63, 0, 10, -1.6, 2.3, 4.1],
			[-53, 0, 12, -2, 3, 5.5], [-48, 0, 12, -1, 2, 7],
			[-42, 0, 11, 1, 0, 7], [-34, 1, 10, 2, -2, 6], [-14, 2.7, 9, 2.4, -2.2, 5],
			[11, 3, 8, 2.1, -2.1, 5.4], [33, 2, 9, 2, -1.9, 5.9], [49, 2, 11, 1.6, -1.6, 6.6],
			[56, 1, 11, 0.4, 0, 6.8], [63, 0, 12, -2, 2, 7.3], [74, 0, 11, -2, 2, 5],
			[86, 0, 9, -1, 1, 4], [99, -1, 6, -1, 0, 1.5], [116, 0, 1, -0.1, 0, 0.3]]
		for p: Array in profile:
			var z: float = p[0]
			var pt := hull_point(hab, clampf(z, -50.0, 70.0), face, 0.61, 0.3)
			# Both ends peel away from the straight gallery and slide
			# down onto the sponson as the two lips merge into the skin.
			var fade := smoothstep(0.0, 1.0, maxf((-z - 43.0) / 55.0, (z - 56.0) / 60.0))
			var root := round_point(spon, z, PI * 0.5 - dir * (0.30 + 0.44 * fade), -5.0 * fade)
			pt = pt.lerp(root, fade)
			pt.z = z
			var wave := 0.51 * dir * side * sin(pt.z * 0.077)
			var x: float = pt.x + dir * (p[1] + wave)
			var brow: float = pt.y + p[3]
			var sill: float = pt.y + p[4]
			var rise: float = p[5] - p[3]
			var width: float = p[2]
			paths[0].append(_sec(pt.z, width * 1.73, rise + 1.1, brow + rise * 0.5 + 0.8, x - width * 0.33 * dir))
			paths[1].append(_sec(pt.z, width * 0.71, rise * 0.71, brow + rise * 0.49, x + dir * width * 0.31))
			paths[2].append(_sec(pt.z, width * 0.54, rise * 0.38, brow + rise * 0.12, x + dir * width * 0.15))
			paths[3].append(_sec(pt.z, width * 1.45, width * 1.15, sill - width * 0.575, x + 0.6 * dir))
			paths[4].append(_sec(pt.z, width * 0.81, width * 0.22, sill - width * 0.092, x + dir * width * 0.28))
		var mats := ["alien2", "alien", "cover_alien2", "alien2", "alien"]
		var sides := [10, 8, 6, 10, 8]
		for i in paths.size():
			# The thinner lips can follow the primary stations directly.
			var profile_path: Array = paths[i] if i == 2 or i == 4 else _smooth(paths[i], 2)
			_loft(d, profile_path, mats[i], Transform3D.IDENTITY, {"round": sides[i], "collide": false})
			if i == 1 and dir == side:
				_gallery_coaming(d.parts.back(), dir)


# The pressure gallery is fixed to the upper lip by three lengths
# of metal coaming. Leave the slot above each swept support open.
# Sample the roll at each joint to bury the inboard half of its shoe.
static func _gallery_coaming(part: Dictionary, side: float) -> void:
	for limits: Vector2 in [Vector2(-36.5, -17.8), Vector2(-10.4, 14.8), Vector2(22.3, 47.5)]:
		var shoe: Array = []
		var cap: Array = []
		var span := limits.y - limits.x
		var stations := [0.0, 0.46, 1.85, span * 0.5, span - 1.85, span - 0.46, span]
		for i in stations.size():
			var z: float = limits.x + stations[i]
			var e := hull_extent(part.sections, z)
			var x: float = e[3] + side * e[0] * 0.5
			var y: float = e[2] - 0.14
			var end := i == 0 or i == stations.size() - 1
			shoe.append(_sec(z, 1.54 if end else 1.93, 0.42 if end else 0.88, y, x - side * 0.65))
			cap.append(_sec(z, 0.38 if end else 0.72, 0.12 if end else 0.26, y, x + side * 0.088))
			if i == 2 or i == stations.size() - 3:
				_skin(part, [_sec(z - 0.24, 2.12, 1.14, y, x - side * 0.52),
						_sec(z + 0.24, 2.12, 1.14, y, x - side * 0.52)], "hull3", 0.36)
		_skin(part, shoe, "dark", 0.33)
		_skin(part, cap, "metal", 0.43)


# The smaller aft gallery follows the falling roof of the sponson.
# Its closely spaced lights give the long flank scale. Both lips meet
# at the end of the glazing, then turn down into the growing shell.
static func _aft_gallery(d: Dictionary, spon: Array) -> void:
	var aft := _tier(d, spon, [[115, 3, 0.5], [129, 20, 6.5], [189, 20, 6], [207, 3, 0.2]],
			1.0, "hull2", {"chamfer": 0.24, "collide": false})
	_gallery(d, aft, 135, 183, 0.51, 0.24)
	var hood: Array = []
	for row: Array in [[96, 4, 2, -4], [116, 19, 8, -1], [129, 28, 7, 2],
			[142, 27, 3, 1], [171, 24, 3, 1], [187, 27, 5, 1], [201, 18, 8, -1], [222, 2, 1, -3]]:
		var pt := round_point(spon, row[0], PI * 0.5)
		var roof := hull_point(aft, row[0], "top")
		var y := maxf(pt.y, roof.y) if row[0] > 115 and row[0] < 207 else pt.y
		hood.append(_sec(pt.z, row[1], row[2], y + row[3], pt.x))
	_loft(d, _smooth(hood, 3), "alien2", Transform3D.IDENTITY, {"round": 14, "collide": false})
	for dir: float in [-1.0, 1.0]:
		var sill: Array = []
		for p: Array in [[101, 2, 1, -8], [116, 7, 6, -4], [128, 11, 10, 2.2],
				[137, 12, 7, -1.7], [157, 12, 5.7, -2.0], [179, 12, 8, -1.8],
				[191, 10, 11, 1.3], [202, 8, 7, -1.4], [219, 1, 1, -6]]:
			var pt := hull_point(aft, p[0], "top", 0.0)
			var y := hull_point(aft, p[0], "right", 0.51, 0.24).y
			if p[0] < 115 or p[0] > 207:
				pt = round_point(spon, p[0], PI * 0.5)
				y = pt.y
			sill.append(_sec(p[0], p[2] * 1.5, p[2], y + p[3] - p[2] * 0.5, pt.x + dir * p[1]))
		_loft(d, _smooth(sill, 3), "alien2", Transform3D.IDENTITY, {"round": 10, "collide": false})


# Narrow pressure windows set back under a continuous brow. Sills and
# struts are physical pieces so the strip goes dark when viewed on edge.
static func _gallery(d: Dictionary, deck: Array, z0: float, z1: float, level: float, chamfer: float) -> void:
	for face in ["left", "right"]:
		var normal: Vector3 = FACE_NORMALS[face]
		var a := hull_point(deck, z0, face, level, chamfer)
		var b := hull_point(deck, z1, face, level, chamfer)
		_strip(d, a, b, normal, 0.46, 2.37, "dark")
		var lip := Vector3.UP * 1.12 + normal * 0.44
		_strip(d, a + lip, b + lip, normal, 0.96, 0.31, "hull2")
		var sill := Vector3.DOWN * 0.90 + normal * 0.41
		_strip(d, a + sill, b + sill, normal, 0.58, 0.21, "metal")
		var bays := maxi(2, roundi((z1 - z0) / 6.7))
		var long_deck := bays > 8
		for i in bays:
			var left := a.lerp(b, float(i) / bays)
			var right := a.lerp(b, float(i + 1) / bays)
			var recess := normal * 0.37
			if long_deck and i % 5 == 3:
				# A swept structural web between banks of pressure panes.
				var mid := left.lerp(right, 0.5)
				var web := [Vector2(-4.7, -0.93), Vector2(0, -0.32), Vector2(4.7, 1.23)]
				var xf := Transform3D(axes(normal, Vector3.UP), mid)
				var arch: Array = []
				for v: Vector2 in web:
					var root := absf(v.x) * 0.68
					arch.append(_sec(v.x, 3.4 + root, 1.25 + root, -normal.x * v.y, 0.83))
				_loft(d, _smooth(arch, 5), "hull2", xf, {"chamfer": 0.52, "collide": false})
			elif long_deck or (i + int(z0)) % 5 != 1:
				_strip(d, left.lerp(right, 0.12) + recess, left.lerp(right, 0.90) + recess, normal, 0.23, 1.34, "windows")
				# Keep the service lamps under the overhang and clear of
				# the glazing. Short runs are separated by unlit frames.
				if i % 4 == 1 or i % 7 == 2:
					var rail := normal * 0.69 + Vector3.UP * 0.88
					var l := left.lerp(right, 0.22) + rail
					var r := left.lerp(right, 0.75) + rail
					_strip(d, l, r, normal, 0.59, 0.39, "metal")
					var lamp := normal * 0.30 + Vector3.DOWN * 0.05
					_strip(d, l.lerp(r, 0.12) + lamp, l.lerp(r, 0.88) + lamp, normal, 0.08, 0.21, "light_white")
			var frame := 0.68 if i % 4 == 0 else 0.34
			_strip(d, left + lip, left + sill, normal, 0.85, frame, "hull2")


# One swept shell spans the command galleries, with the masts emerging
# through its crown. A lip wraps each side above the darker pressure hull.
static func _canopy(d: Dictionary, hull: Array) -> void:
	var keys: Array = []
	for p: Array in [[140, 6, 9, 9], [147, 25, 24, 10], [153, 29, 30, 5.5],
			[164, 32, 32, 6.6], [175, 29, 30, 5.7], [185, 35, 26, 9],
			[196, 40, 23, 13], [205, 30, 14, 16], [224, 3, -1, 3]]:
		var pt := round_point(hull, p[0], PI * 0.5)
		keys.append(_sec(pt.z, p[1], p[3], pt.y + p[2] - p[3] * 0.5, pt.x))
	var roof := _smooth(keys, 3)
	_loft(d, roof, "alien2", Transform3D.IDENTITY, {"round": 14, "collide": false})
	for side: float in [-1.0, 1.0]:
		var lip: Array = []
		var inset: Array = []
		var filament: Array = []
		for i in roof.size():
			var row: Array = roof[i]
			lip.append(_sec(row[0], maxf(row[1] * 0.13, 0.25), row[2] * 0.38,
				row[3] - row[2] * 0.18, row[4] + side * row[1] * 0.46))
			var t := float(i) / (roof.size() - 1)
			var ang := PI * 0.5 - side * (0.62 + 0.35 * sin(5.8 * t))
			var pt := round_point(roof, row[0], ang)
			var k := maxf(0.03, sin(t * PI))
			inset.append(_sec(pt.z, 2.5 * k, 1.7 * k, pt.y - 0.20, pt.x))
			filament.append(_sec(pt.z, 0.46 * k, 0.47 * k, pt.y + 0.58 * k - 0.20, pt.x))
		_loft(d, lip, "cover_alien2", Transform3D.IDENTITY, {"round": 6, "collide": false})
		_loft(d, inset, "cover_alien2", Transform3D.IDENTITY, {"round": 6, "collide": false})
		_loft(d, filament, "glow", Transform3D.IDENTITY, {"round": 4, "collide": false})
		# The broad, sloping shoulder of the human deck forms the
		# seat of a thinner, swept sill below the upper gallery.
		var sill: Array = []
		var gasket: Array = []
		for key: Array in [[144, 6, 8, 16, 7], [151, 14, 13, 20, 7],
				[161, 16, 10, 19, 3.7], [173, 16, 10, 18, 3.4],
				[181, 17, 11, 17, 5.2], [188, 18, 14, 14, 13],
				[198, 14, 13, 8, 10], [210, 9, 2, 2, 1]]:
			var pt := round_point(hull, key[0], PI * 0.5)
			sill.append(_sec(pt.z, key[2], key[4], pt.y + key[3], pt.x + side * key[1]))
			gasket.append(_sec(pt.z, key[2] * 0.28, key[4] * 0.31, pt.y + key[3] - key[4] * 0.34,
					pt.x + side * (key[1] + key[2] * 0.34)))
		_loft(d, _smooth(sill, 3), "alien2", Transform3D.IDENTITY, {"round": 10, "collide": false})
		_loft(d, _smooth(gasket, 3), "cover_alien2", Transform3D.IDENTITY, {"round": 6, "collide": false})


# A mantle fans out ahead of the crown. Follow the narrowing ellipse
# back over the joint, then turn the long edge into a rising fold.
static func _crown_fan(d: Dictionary, skin: Array, angle: float, sweep: float, side: float) -> void:
	var rot := Basis(Vector3.BACK, angle)
	var inv := rot.transposed()
	var xf := Transform3D(rot, Vector3.ZERO)
	var wing: Array = []
	var ridge: Array = []
	var lip: Array = []
	var bow := sin(2.13 * angle + 0.42)
	# Grow beside the roll on its way to the rim. Use that same spiral
	# all the way through the narrow waist, leaving a sheltered groove
	# between the roll and the raised shell. The upper two fans flare
	# early and the lower pair open just before the first exposed liner.
	for i in 25:
		var t := i / 24.0
		var z := lerpf(244.0 + 12.0 * bow, 354.0 + 6.0 * bow, t)
		var span := maxf(0.017, sin(t * PI))
		var lobe := smoothstep(-0.91, 0.94, sin(6.4 * t + 2.61 * angle))
		var width := span * (20.1 + 3.6 * bow + 5.9 * lobe)
		var h := span * (9.3 - 2.5 * bow + 4.2 * lobe)
		var root := angle - sweep * (1.0 - smoothstep(300.0, 367.0, z))
		var offset := 0.235 + 0.158 * sin(PI * (t - 0.14)) + 0.046 * bow
		var pt := inv * round_point(skin, z, root + side * offset, 0.29 * h - 1.85)
		# Fold the margin back under at the narrow ends. Keep its darker
		# partner tangent to the enamel, even at maximum breadth.
		var roll := 0.21 + 0.12 * sin(4.8 * t + bow) - 0.14 * t
		var y := pt.y - width * side * roll
		var x := pt.x + 0.5 * h * sqrt(1.0 - 4.0 * roll * roll) - 0.67 * (1.0 - span)
		wing.append(_sec(z, h, width, pt.y, pt.x))
		ridge.append(_sec(z, 0.51 * h, 0.49 * width, y, x - 0.05 * h))
		lip.append(_sec(z, 0.14 * h, 0.088 * width, y - 0.11 * width * side,
				x + (0.18 * span - 0.031) * h))
	_loft(d, wing, "alien", xf, {"round": 10, "collide": false})
	_loft(d, ridge, "alien2", xf, {"round": 8, "collide": false})
	_loft(d, lip, "cover_alien2", xf, {"round": 5, "collide": false, "open": true})
	_lamellae(d, wing, xf, side, angle, 4 if bow < 0.0 else 3)


# A swept roll follows the waist into the drive crown. Its root
# hugs the original collar and the broad end cups the metal liner.
static func _drive_root(d: Dictionary, collar: Array, angle: float, sweep: float, raised: bool) -> void:
	var rot := Basis(Vector3.BACK, angle)
	var inv := rot.transposed()
	var roll: Array = []
	for key: Array in [[294, 1, 2, -2], [312, 11, 17, 1], [333, 14, 25, 1],
			[353, 15, 26, 2], [366, 14, 28, 2], [372, 12, 28, 2],
			[378, 11, 24, 1], [384, 11, 21, 2], [391, 9, 17, 3.6],
			[398, 7, 14, 4], [403, 4, 10, 2.5], [407, 1, 4, 1.9]]:
		var z: float = key[0]
		var u := smoothstep(300.0, 367.0, z)
		var lift: float = key[3] + (1.1 if raised else -0.55) * u * (1.0 - smoothstep(393.0, 406.0, z))
		var pt := inv * round_point(collar, minf(z, 378.0), angle - sweep * (1.0 - u), lift)
		var curl := smoothstep(367.0, 401.0, z) * (4.7 if raised else -4.7)
		roll.append(_sec(z, key[1], key[2], pt.y + curl, pt.x))
	var xf := Transform3D(rot, Vector3.ZERO)
	var fold := _smooth(roll, 2)
	_loft(d, fold, "alien2", xf, {"round": 10, "collide": false})
	# Short leaves gather at alternate sides of the high and low folds.
	# Keep their roots on the collar as it separates from the waist.
	_lamellae(d, fold, xf, -1.0 if raised else 1.0, angle, 3 if raised else 4)
	# The root divides to clasp the outer half of the bell. Grow both
	# branches around its surface, keeping the inner face clear.
	for side: float in [-1.0, 1.0]:
		var clasp: Array = []
		var edge: Array = []
		var long := (side > 0.0) == raised
		for p: Array in [[341, -0.19, 0.6, 1], [351, 0.08, 7, 9], [361, 0.23, 11, 12], [372, 0.48, 14, 15],
				[378, 0.64, 13, 12], [386, 0.86, 12, 9], [395, 0.98, 10, 7],
				[401, 1.06, 7, 4], [406, 1.15, 2, 1]]:
			var z: float = p[0] - (0.0 if long else 4.8 * smoothstep(381.0, 406.0, p[0]))
			var theta: float = side * p[1]
			# Seat the inner tangent of each elliptical section on the
			# expanding liner. A fixed centreline clips its widest rows.
			var extent := 0.5 * Vector2(p[2] * cos(theta), p[3] * sin(theta)).length()
			var radius := _bell_radius(z) + extent + 0.38
			radius *= smoothstep(341.0, 373.0, z)
			var x := 54.0 + cos(theta) * radius
			var y := sin(theta) * radius
			clasp.append(_sec(z, p[2], p[3], y, x))
			edge.append(_sec(z, p[2] * 0.32, p[3] * 0.48, y + side * p[3] * 0.34, x + p[2] * 0.28))
		_loft(d, _smooth(clasp, 2), "alien", xf, {"round": 8, "collide": false})
		_loft(d, _smooth(edge, 2), "alien2", xf, {"round": 6, "collide": false})


static func _bell_radius(z: float) -> float:
	# Continue the first slope forward into the buried part of the root.
	var i := 0 if z < BELL_PROFILE[1][0] else 1
	var a: Array = BELL_PROFILE[i]
	var b: Array = BELL_PROFILE[i + 1]
	return lerpf(a[1], b[1], inverse_lerp(a[0], b[0], z))


# The trailing light follows one surface of the waist, keeping a
# continuous seat as the cross section changes from oval to circular.
static func _drive_vein(d: Dictionary, collar: Array, angle: float, sweep: float) -> void:
	var xf := Transform3D(Basis(Vector3.BACK, angle), Vector3.ZERO)
	var inv := xf.basis.transposed()
	var path: Array = []
	for i in 25:
		var t := i / 24.0
		var k := maxf(0.045, sin(t * PI)) * (0.87 + 0.34 * t)
		var bend := angle - sweep * (1.0 - smoothstep(0.0, 1.0, t))
		var pt := inv * round_point(collar, 298.0 + 80.0 * t, bend, 7.2 * k - 1.1)
		path.append(_sec(pt.z, k, k, pt.y, pt.x))
	_lit_ridge(d, path, xf, 11.0)


# Looking aft, each fluted septum winds out from the hub, narrows to pass
# between adjacent bells and then opens into a wider lip. Local Z runs
# radially outward and X points aft. The ribs stay on the detached crown.
static func _septum(d: Dictionary, angle: float, raised: bool) -> void:
	var xf := Transform3D(axes(Vector3.BACK, Vector3(cos(angle), sin(angle), 0)), Vector3.BACK * 378.0)
	var arch: Array = []
	var lip: Array = []
	var thread: Array = []
	var twist := 1.0 if raised else 0.76
	# Radius, half depth, beam, tangential sweep and height behind the hub.
	for row: Array in [[3, 6, 3, -1, 8], [13, 11, 15, -5, 17], [23, 10, 17, -4, 19],
			[34, 11, 12, -1, 14], [46, 12, 9, 0, 10], [57, 14, 10, 1, 13],
			[68, 17, 17, 2, 22], [75, 14, 22, 4, 23], [81, 7, 14, 5, 10], [84, 1, 3, 4, 1]]:
		var r: float = row[0]
		var depth: float = row[1]
		var beam: float = row[2]
		var y: float = row[3] * twist
		var x: float = row[4] * twist
		arch.append(_sec(r, depth * 2.0, beam, y, x - depth))
		lip.append(_sec(r, depth * 0.42, beam * 0.34, y, x - depth * 0.094))
		var size := 0.47 * pow(maxf(0.018, sin(PI * (r - 3.0) / 81.0)), 0.7)
		thread.append(_sec(r, size, size, y, x + depth * 0.116))
	_loft(d, _smooth(arch, 3), "alien2", xf, {"round": 10, "collide": false})
	_loft(d, _smooth(lip, 3), "cover_alien2", xf, {"round": 8, "collide": false})
	_loft(d, _smooth(thread, 3), "cover_alien", xf, {"round": 4, "collide": false})


static func build() -> Dictionary:
	var d := _new_def("magnetar", "Magnetar-class Dreadnought", FACTION_LACONIA, "capital", 850.0)
	d.description = "Three asymmetric arches rise from the self-repairing carbon-silicate shell of this 850 m dreadnought. Its split bow cradles the Axial Magnetic Field Projector."
	d.names = ["LIN Heart of the Tempest", "LIN Eye of the Typhoon", "LIN Voice of the Whirlwind"]
	d.merge({"max_g": 4.8, "ang_accel": 0.038, "max_ang_vel": 0.095, "rcs_g": 0.14, "armor": 225.0,
		"torpedoes": 80, "mass_t": 900000.0, "ecm": 0.90, "hull_regen": 2.2})
	var body := _smooth([
		_sec(-170, 60, 44, 0), _sec(-140, 100, 85, 0), _sec(-90, 145, 115, 0), _sec(-10, 180, 141, 0),
		_sec(90, 182, 138, 0), _sec(190, 149, 122, 0), _sec(270, 115, 98, 0), _sec(320, 108, 90, 0),
		_sec(352, 100, 86, 0)], 4)
	_section(d, "core", "Vertebral Citadel")
	_section(d, "arch_top", "Dorsal Jaw", "core", 2.8)
	_section(d, "arch_bot", "Ventral Jaw", "core", 2.8)
	_section(d, "port_wing", "Port Carapace Sponson", "core", 2.4)
	_section(d, "stbd_wing", "Starboard Carapace Sponson", "core", 2.4)
	_section(d, "stern", "Drive Crown", "core", 2.6)
	_loft(d, _span(body, -170.0, 300.0), "alien", Transform3D.IDENTITY, {"round": 32, "section": "core"})
	_loft(d, _span(body, 300.0, 352.0), "alien", Transform3D.IDENTITY, {"round": 32, "section": "stern"})

	_in_section(d, "core")
	# Carapace: overlapping grown scales down the back and belly.
	var scales := [[-150.0, -40.0, 0.56], [-70.0, 50.0, 0.62], [20.0, 140.0, 0.6], [110.0, 230.0, 0.56], [200.0, 300.0, 0.48]]
	for sc: Array in scales:
		for dir: float in [-1.0, 1.0]:
			# Taper the breadth before the plate drops into the keel.
			# A flat plate extending to the full beam overhangs the
			# curved hull at both sides, exposing a blunt trailing edge.
			var plate: Array = []
			for i in 15:
				var t := i / 14.0
				var z := lerpf(sc[0], sc[1], t) + (10.0 if dir < 0.0 else 0.0)
				var e := hull_extent(body, z)
				var wave := maxf(0.02, sin(t * PI))
				var beam: float = e[0] * sc[2] * 0.64 * wave
				var height := wave * (27.0 + dir)
				var rise := wave * (6.1 + dir * 0.6) - 1.6
				plate.append(_sec(z, beam, height, e[2] + dir * (e[1] * 0.5 + rise - 0.5 * height)))
			_loft(d, plate, "alien2", Transform3D.IDENTITY, {"round": 14, "collide": false})
	# Dorsal and ventral crests carrying the turret mounds; spines along them.
	for dir: float in [1.0, -1.0]:
		_tier(d, body, [[-120, 1.0, 1.0], [-90, 10, 6], [-40, 16, 10], [40, 16, 11], [150, 14, 10], [230, 10, 7],
			[270, 1.0, 1.0]], dir, "alien2", {"round": 14, "collide": false})
	var mounds := [[-20.0, 1.0], [110.0, 1.0], [-10.0, -1.0], [120.0, -1.0]]
	for m: Array in mounds:
		var z: float = m[0]
		var dir: float = m[1]
		# Human gun barbettes bolted down onto the grown hull.
		var bb := _tier(d, body, [[z - 30, 26, 2.0], [z - 24, 34, 13], [z + 24, 36, 13.5], [z + 30, 28, 2.0]], dir, "hull2",
			{"chamfer": 0.3, "greeble": 10, "collide": false})
		_shoulders(d, body, bb, dir, 13.0)
		_mantle(d, body, z, dir)
		_band(d, bb, z - 20.0, z - 18.0, "stripe", 0.5, 0.3)
		var p := round_point(body, z, PI * 0.5 * dir)
		_railgun(d, "turret", p + Vector3(0, dir * 13.5, 0), Vector3.UP * dir, RAIL_LACONIAN_HEAVY,
			p + Vector3(0, dir * 8.0, 0), Vector3(26, 14, 42), 680.0)
	_vertebral_arch(d, Vector3(-0.17, 1, 0), Vector3(0, 39, 273), 0.90, 0.73)
	# Human command block astride the dorsal crest, bridge on its prow.
	var cmd := _tier(d, body, [[140.0, 22.0, 2.0], [146.0, 34.0, 20.0], [196.0, 34.0, 19.0], [202.0, 24.0, 2.0]], 1.0, "hull2",
		{"chamfer": 0.25})
	var brg := _tier(d, cmd, [[148.0, 16.0, 0.5], [152.0, 24.0, 8.0], [176.0, 24.0, 8.0], [180.0, 18.0, 0.5]], 1.0, "hull2",
		{"chamfer": 0.3})
	_plate(d, cmd, 150.0, 194.0, "top", -0.85, 0.85, 0.6, "hull3", 0.25)
	_band(d, cmd, 186.0, 188.0, "stripe", 0.6, 0.25)
	_shoulders(d, body, cmd, 1.0, 20.0)
	_canopy(d, body)
	_gallery(d, cmd, 150.0, 185.0, 0.66, 0.25)
	_gallery(d, cmd, 154.0, 183.0, 0.30, 0.25)
	_gallery(d, brg, 153.0, 175.0, 0.23, 0.3)
	_mast(d, hull_point(brg, 166.0, "top", 0.4, 0.3), 16.0, 0.6)
	_mast(d, hull_point(brg, 170.0, "top", -0.5, 0.3), 10.0, 0.5)
	for sx: float in [-1.0, 1.0]:
		var f := "left" if sx < 0 else "right"
		_text(d, "LIN", hull_point(cmd, 170.0, f, 0.91, 0.25, 0.1), Vector3(sx, 0, 0), Vector3.UP, 1.6)
	_hatch(d, round_point(body, 40.0, -PI * 0.5, 0.2), Vector3.DOWN, 34.0, 22.0, 1.4)
	# Diagonal segments leave a dark, luminous channel between the two
	# layers of the carapace. The last ribs narrow as the waist contracts.
	for sx: float in [-1.0, 1.0]:
		var f := 0.0 if sx > 0 else PI
		for sy: float in [-1.0, 1.0]:
			var side := sx * sy
			# The tendons converge at different points along the waist.
			for k in 3:
				var sag := sin(1.78 * k + 1.20 * sx + sy)
				var theta := f + side * (0.11 + 0.29 * k)
				# Tuck the short tendon under the last scale before the crown.
				var start := 174.0 if k == 2 else 165.0 + k * 17
				var stop := 225.0 + 6.0 * sag if k == 2 else 284.0 + 16.0 * sag
				_rib(d, body, start, stop, theta,
						theta + side * (0.20 - 0.11 * sag), 8.0 - k + 2.8 * sag, 1.7, "alien2")
			var phase := 1.7 * sx + 0.8 * sy
			for i in 10:
				var u := i / 9.0
				var curve := sin(u * PI)
				var fan := sin(u * 8.7 + phase)
				var z := -146.0 + u * 336.0 + sy * 4.0 + 13.0 * fan
				# A short scale settles into the dark bed between two
				# sweeping plates, leaving a step in their trailing edge.
				var lobe := sin(2.17 * i + 0.85 * phase)
				var len := 88.0 + 41.0 * curve + 29.0 * lobe
				var rake := 1.46 - 0.24 * u + 0.14 * fan
				var end := 0.35 + 0.17 * u + 0.10 * sin(i * 1.17 - phase) - 0.13 * lobe
				# Tuck the final row into the waist before the four crown
				# fans rise out of it. Only the long tendons bridge this gap.
				_scute(d, body, z, minf(len, 253.0 - z), f + side * rake, f + side * end,
					29.0 + 14.0 * curve + 14.0 * lobe, 7.5 + 4.2 * curve + 2.8 * lobe, lobe > -0.25)
	# Carry the running light down into the dorsal crest between the folds.
	var beacon := round_point(body, 60.0, PI * 0.5, 13.0)
	_loft(d, [_sec(-7.0, 8, 17), _sec(-2.3, 6, 8), _sec(-0.5, 4, 5)], "alien2",
		Transform3D(axes(Vector3.RIGHT, Vector3.UP), beacon), {"round": 10, "collide": false})
	_light(d, beacon, "white", 3.5)

	# The jaws, reaching far past the head around the projector.
	for dir: float in [1.0, -1.0]:
		_in_section(d, "arch_top" if dir > 0 else "arch_bot")
		# Keep the profile ordered bow to stern for hull_extent and all
		# surface attachments. The lower lip ends short of the upper one.
		var tip := -436.0 if dir > 0 else -419.0
		var jaw := _smooth([
			_sec(tip, 5, 3, dir * 20), _sec(-400, 37, 16, dir * 32),
			_sec(-349, 78, 34, dir * 54), _sec(-280, 108, 49, dir * 72),
			_sec(-208, 137, 63, dir * 72), _sec(-149, 138, 60, dir * 49),
			_sec(-96, 85, 35, dir * 28)], 4)
		_loft(d, jaw, "alien2", Transform3D.IDENTITY, {"round": 28})
		_prow(d, jaw, dir)
		var stations := [-340.0, -240.0, -150.0]
		_inner_lip(d, jaw, dir)
		# The cheek grows down into the shoulder, overlapping the central
		# hull. Its tail stays with the jaw when this joint opens.
		var hinge := _smooth([_sec(-208, 28, 8, dir * 93), _sec(-158, 104, 22, dir * 72),
			_sec(-117, 113, 30, dir * 58), _sec(-80, 90, 29, dir * 54),
			_sec(-39, 19, 8, dir * 61)], 3)
		_loft(d, hinge, "alien2", Transform3D.IDENTITY, {"round": 16, "collide": false})
		# Continue the brow over the hinge where it overtakes the jaw.
		var brow := _span(jaw, tip, -150.0)
		brow.append_array(_span(hinge, -139.0, -39.0))
		_brow(d, brow, dir, stations)
		for sx: float in [-1.0, 1.0]:
			var f := 0.0 if sx > 0 else PI
			var side := dir * sx
			_cheek(d, jaw, body, sx, dir)
			_gill(d, jaw, sx, dir)
			_filaments(d, jaw, tip + 25, -150, f - side * 0.46, side)
			var phase := sx * 1.51 + dir * 0.93
			for i in 9:
				if i == 4 or (dir > 0.0 and i == 3):
					continue
				var u := i / 8.0
				var fan := sin(phase + u * 7.4)
				var z := -400.0 + u * (171.0 + u * 23.0) + 4.2 * fan
				var flare := 0.27 + (0.68 + 0.16 * fan + 0.15 * cos(i * 1.8 + phase)) * sin(u * 2.35)
				var len := minf(53.0 + 59.0 * sin(u * 2.58) - fan * 9.0, -98.0 - z)
				_scute(d, jaw, z, len, f + side * (0.89 + 0.37 * u + fan * 0.15 + 0.12 * sin(i * 1.57 - phase)),
					f - side * (0.09 + 0.14 * cos(u * 9.0 + phase)), (21.0 + 3.7 * fan) * flare, 6.8 * flare, i > 2)
			# Swept secondary scales turn back around the inside of the lip.
			for i in 5:
				var z := -374.0 + i * 35.0 + 8.0 * sin(phase + i)
				_scute(d, jaw, z, 68 + i * 8, f - side * 1.32, f - side * (0.68 + 0.15 * sin(i)),
					10.0 + i * 2, 4.3 + i * 0.51, false)
			for i in 4:
				var z := -204.0 + i * 20.0 + 3.8 * sin(phase + i)
				_scute(d, hinge, z, -82.0 - z + 11 * i, f + side * (1.46 - i * 0.22),
					f + side * (0.08 + i * 0.15), 15 + i * 2.0, 5.5 + 1.5 * sin(phase + i), true)
			# Overlapping tendons draw the rim around the soft hinge.
			for j in 3:
				var wave := sin(phase + 2.27 * j)
				var size := 10.7 - 1.8 * j + 2.4 * wave
				var angle := f + side * (0.14 + 0.21 * j + 0.042 * wave)
				var start := -259.0 + 21.0 * j + 8.0 * sin(phase)
				# Let the outer strand disappear under the cheek early.
				var end := -142.0 + 9.0 * wave if j == 2 else -107.0 - 4.0 * j
				_rib(d, jaw, start, end, angle, angle - side * (0.62 + 0.06 * j), size,
						1.3 + 0.7 * wave, "alien" if j == 1 else "alien2")
			_light(d, round_point(jaw, tip + 15, f, 0.6), "red" if sx < 0 else "green", 2.6)
		for z: float in stations:
			var p := round_point(jaw, z, PI * 0.5 * dir, 2.2)
			_pdc(d, p + Vector3(0, dir * 4.0, 0), Vector3(0, dir, -0.25))
		for sx: float in [-1.0, 1.0]:
			_inlay(d, jaw, -210.0, PI * 0.5 * dir - sx * dir * 0.9, 3.0)
			_pdc(d, round_point(jaw, -210.0, PI * 0.5 * dir - sx * dir * 0.9, 3.0), Vector3(sx * 0.6, dir * 0.8, 0.0))

	# The Axial Magnetic Field Projector: a spindle wound in lit coils.
	_in_section(d, "core")
	_bell(d, Vector3.ZERO, [[-330.0, 4.0], [-312.0, 12.0], [-250.0, 18.0], [-180.0, 24.0], [-150.0, 30.0]], "alien2", Basis.IDENTITY, 24)
	# Uneven oval collars grow out from the centre towards the two jaw
	# roots. Their thin luminous rims retreat inside the outer lip.
	for k in 7:
		var t := k / 6.0
		var z := -304.0 + t * (147.0 - t * 26.0)
		var radius := 21.0 + t * 17.0
		var depth := 3.8 + 1.9 * sin(t * PI)
		var span := radius * 2.0
		var height := span * (1.08 + 0.12 * sin(4.9 * t))
		var xf := Transform3D(Basis(Vector3.BACK, -0.29 + t * 0.68), Vector3.ZERO)
		# Roll the enamel over the leading edge, then taper back onto
		# the inner sleeve. The sleeve and lip share both boundaries.
		var fore := _sec(z - depth - 0.69, span - 6.8, height - 6.8)
		var aft := _sec(z + depth, span - 3.8, height - 3.8)
		var roll := [fore, _sec(z - depth, span - 4.2, height - 4.2),
			_sec(z - 0.70 * depth, span - 2.25, height - 2.25),
			_sec(z - 0.53 * depth, span - 1.66, height - 1.66)]
		var lip := [_sec(z - 0.53 * depth + 0.66, span - 1.36, height - 1.36),
			_sec(z + 0.03 * depth, span, height),
			_sec(z + 0.50 * depth, span - 0.17, height - 0.17),
			_sec(z + 0.86 * depth, span - 1.77, height - 1.77), aft]
		_loft(d, roll, "alien2", xf, {"round": 64, "open": true, "collide": false})
		_loft(d, lip, "alien", xf, {"round": 64, "open": true, "collide": false})
		var sleeve := [fore, _sec(z + 0.5, span - 6.9, height - 6.9), aft]
		_loft(d, sleeve, "cover_alien2", xf, {"round": 64, "open": true, "hollow": true, "collide": false})
		_loft(d, [roll.back(), lip[0]], "cover_alien", xf, {"round": 64, "open": true, "collide": false})
	_rosette(d)
	for i in 5:
		var angle := TAU * i / 5.0 + 0.21
		# Spiral webs meet every collar, emerging from the spindle and
		# returning to the core. Sample at the same stations as the rims.
		var web := [_sec(-319, 3.2, 3.2, sin(angle) * 8.0, cos(angle) * 8.0)]
		for j in 7:
			var t := j / 6.0
			var a := angle + t * 0.58
			var r := 19.0 + t * 17.0
			var w := 5.4 + 4.0 * sin(t * PI)
			web.append(_sec(-304.0 + t * (147.0 - t * 26.0), w, 0.84 * w, sin(a) * r, cos(a) * r))
		web.append(_sec(-146, 5, 5, sin(angle + 0.67) * 25, cos(angle + 0.67) * 25))
		# A thinner ridge rides the exposed face. Slip under the skin
		# at either end where the webs merge back into the core.
		var bead: Array = []
		for j in web.size():
			var row: Array = web[j]
			var t := j / float(web.size() - 1)
			var lift := sin(t * PI)
			var a := angle + 0.51 * t - 0.43 * cos(5.2 * t + angle)
			var w: float = row[1] * (0.05 + 0.36 * lift)
			var r: float = row[1] * (0.22 + 0.24 * lift)
			bead.append(_sec(row[0], w, w, row[3] + 0.84 * r * sin(a), row[4] + r * cos(a)))
		_loft(d, _smooth(web, 2), "alien", Transform3D.IDENTITY, {"round": 10, "collide": false})
		_loft(d, _smooth(bead, 2), "alien2", Transform3D.IDENTITY, {"round": 6, "collide": false})
	_railgun(d, "keel", Vector3(0.0, 0.0, -340.0), Vector3.FORWARD, RAIL_MAGNETIC,
		Vector3(0.0, 0.0, -230.0), Vector3(34.0, 34.0, 120.0), 1400.0)

	# Carapace sponsons swelling along the flanks: torpedo vaults and PDC galleries.
	for sx: float in [-1.0, 1.0]:
		_in_section(d, "port_wing" if sx < 0 else "stbd_wing")
		var spon := _smooth([
			_sec(-150, 16, 18, 0, sx * 64), _sec(-110, 54, 59, 0, sx * 86), _sec(-20, 74, 84, 0, sx * 100),
			_sec(110, 78, 81, 0, sx * 104), _sec(210, 53, 54, 0, sx * 94), _sec(260, 14, 16, 0, sx * 78)], 4)
		_loft(d, spon, "alien", Transform3D.IDENTITY, {"round": 24})
		var f := 0.0 if sx > 0 else PI
		# Human habitat deck strapped along the sponson's back.
		var hab := _tier(d, spon, [[-56.0, 18.0, 1.0], [-50.0, 28.0, 10.0], [70.0, 28.0, 10.0], [76.0, 18.0, 1.0]], 1.0, "hull2",
			{"chamfer": 0.3})
		_plate(d, hab, -44.0, 64.0, "top", -0.8, 0.8, 0.5, "hull3", 0.3)
		_band(d, hab, -40.0, -38.0, "stripe", 0.5, 0.3)
		_deck_rim(d, hab, spon, sx)
		_gallery(d, hab, -37.0, 48.0, 0.61, 0.3)
		_text(d, "21" if sx < 0 else "12", hull_point(hab, 12.0, "top", 0.0, 0.3, 0.55),
			Vector3.UP, Vector3.FORWARD, 4.0)
		for z: float in [-30.0, 40.0]:
			_hatch(d, hull_point(hab, z, "top", 0.0, 0.3, 0.3), Vector3.UP, 8.0, 6.0, 0.6)
		_aft_gallery(d, spon)
		# These scales fit the widening prow of each sponson and sweep
		# inward beneath the habitat, keeping its upper face readable.
		for i in 3:
			var a := f + sx * (0.42 + 0.26 * i)
			_rib(d, spon, -148.0, -37.0 + i * 6, a, a + sx * 0.53, 8.0, 1.6, "alien2")
		# Stagger both rows around a sinuous lateral line. The two sides
		# have different rhythms but share the same underlying pressure hull.
		_lateral_fold(d, spon, sx)
		_haunch(d, spon, sx)
		# Both rows stream aft from the forward shoulder. On the upper
		# row the ridge turns under the sill, then follows the back of
		# the arch clear of the illuminated fold.
		for i in 8:
			var swell := sin(PI * i / 7.0)
			var roll := sin(i * 1.13 + sx * 1.68)
			var z := -139.0 + i * 36 + 6.0 * roll
			_scute(d, spon, z, 109.0 + 9.0 * swell + 12 * roll, f + sx * (1.04 + 0.08 * roll),
				f + sx * (0.39 + 0.19 * swell + 0.07 * sin(i * 0.72 - sx)), 21.0 + 6.0 * swell + 4.0 * roll,
				5.2 + 0.85 * roll, i % 3 != 1)
		_vertebral_arch(d, Vector3(sx, -0.34, 0), Vector3(sx * 112, -7, 86), 0.96 + sx * 0.075, 1.08)
		for i in 9:
			var skew := sin(i * 0.91 - sx)
			var z := -134.0 + i * 36 + 6.0 * skew
			_scute(d, spon, z, 104.0 + skew * 13.0, f - sx * (1.00 + 0.13 * skew),
				f + sx * (-0.27 + 0.11 * sin(i * 0.59) + 0.084 * skew), 21.0 + 5.0 * skew, 5.4, i % 3 == 1)
		# Forward torpedo battery in the sponson's brow.
		for k in 5:
			var a := f + (float(k) - 2.0) * 0.32
			var p := round_point(spon, -112.0, a, 1.0)
			# The dark oval is set into a swept nacre cuff, buried aft
			# in the expanding shoulder of the sponson.
			var xf := Transform3D(Basis(Vector3.BACK, a), p)
			var cuff := [_sec(-2.1, 5.6, 5.8), _sec(0.0, 7.8, 7.2), _sec(5.0, 8.6, 7.8, 0, 1.6)]
			# Turn the trailing lobes away from the lateral vein. Follow
			# the expanding shell back into the first row of scales.
			for j in 5:
				var t := float(j + 1) / 5.0
				var dz := 5.0 + t * (15.0 + 9.5 * absf(k - 2.0))
				var bend := 0.095 * (k - 2.0) * smoothstep(0.0, 1.0, t)
				var h := 2.3 - 4.7 * t
				var pt := xf.affine_inverse() * round_point(spon, p.z + dz, a + bend, h)
				var width := maxf(0.18, 8.1 * (1.0 - t * t))
				cuff.append(_sec(dz, width, width * 0.95, pt.y, pt.x))
			_loft(d, cuff, "alien2", xf, {"round": 10, "collide": false})
			_loft(d, [_sec(-2.6, 4.5, 4.5), _sec(0, 4.8, 4.8)], "dark", xf, {"round": 10, "collide": false})
			_tube(d, p + Vector3(0, 0, -3.0))
		for z: float in [-60.0, 30.0, 120.0, 200.0]:
			for a: float in [0.7, -0.7]:
				_inlay(d, spon, z, f + a * sx, 1.0)
				_pdc(d, round_point(spon, z, f + a * sx, 1.0), Vector3(sx, a, 0.0))

	# Six drives in a fluted crown at the stern.
	_in_section(d, "stern")
	var crown := _smooth([_sec(317, 97, 82), _sec(345, 110, 104),
		_sec(369, 145, 145), _sec(378, 153, 153)], 3)
	_loft(d, crown, "alien2", Transform3D.IDENTITY, {"round": 30})
	# The root of each fold laps over the narrow waist and widens onto
	# the bell skirt. Keep the entire fold on the detachable drive crown.
	var collar := _span(body, 226, 331)
	collar.append_array(_span(crown, 341, 378))
	_bell(d, Vector3.ZERO, [[373, 26], [381, 26], [388, 19], [391, 12], [393, 4]], "cover_alien2", Basis.IDENTITY, 24)
	for k in 6:
		var a := PI * 0.5 + k * PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var np := rad * 54.0
		# Keep the solid root in front of the liner and its dished throat.
		_bell(d, np, [[360.0, 17.0], [374.0, 21.0], [377.9, 20.0]], "alien", Basis.IDENTITY, 20)
		_bell(d, np, BELL_PROFILE, "engine", Basis.IDENTITY, 24)
		# Human Epstein drives seated in the grown nozzle rims.
		_ring(d, np, [[377.5, 20.3], [380.0, 20.2], [381.0, 19.1], [383.0, 19.0]], "metal", Basis.IDENTITY, 24)
		_ring(d, np, [[379.7, 20.3], [380.15, 20.18]], "glow", Basis.IDENTITY, 20)
		_drive(d, np + Vector3(0, 0, 410.0), 22.0)
		var b := a + PI / 6.0
		var sweep := 0.21 + 0.14 * sin(2.0 * a)
		if absf(rad.x) > 0.5:
			_crown_fan(d, collar, a, sweep, signf(rad.x * rad.y))
		_drive_root(d, collar, a, sweep, k % 2 == 0)
		_septum(d, b, k % 2 == 0)
		_drive_vein(d, collar, b, sweep)
		_rib(d, collar, 296, 364, a - sweep * 1.8, a - 0.13, 7.3, 1.2, "alien2")
		_ring(d, np, [[386, 19.1], [391, 21.6], [398, 23.2], [403, 23.9]], "alien2", Basis.IDENTITY, 24)
		_ring(d, np, [[405, 24.0], [406, 24.7], [407, 24.5]], "metal", Basis.IDENTITY, 24)
	for k in [0, 2, 4]:
		var a: float = PI * 0.5 + float(k) * PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		_pdc(d, rad * 82.0 + Vector3(0, 0, 370.0), rad + Vector3(0, 0, 0.8))
	_in_section(d, "")

	_module(d, "cic", "cic", "Imperial War Room", Vector3(0, 8.0, -20.0), Vector3(36, 26, 48), 1400.0, false, 30.0)
	_module(d, "quarters", "compartment", "Fore Citadel Decks", Vector3(0, 26.0, 50.0), Vector3(60, 38, 70), 1600.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Aft Citadel Decks", Vector3(0, -26.0, 60.0), Vector3(60, 38, 70), 1600.0, false, 15.0)
	_module(d, "engineering", "compartment", "Alien Matter Foundry", Vector3(0, 0.0, 165.0), Vector3(72, 64, 65), 1800.0, false, 30.0)
	_module(d, "reactor", "reactor", "Antimatter Singularity Core", Vector3(0, 0.0, 245.0), Vector3(58, 56, 60), 2400.0, false, 70.0)
	_module(d, "drive", "drive", "Imperial Epstein Crown", Vector3(0, 0.0, 318.0), Vector3(78, 70, 52), 2200.0, false, 65.0)
	_module(d, "rcs_fore", "rcs", "Jaw Thrusters", Vector3(0, 0.0, -380.0), Vector3(54, 120, 24), 650.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Stern Thrusters", Vector3(0, 0.0, 350.0), Vector3(110, 110, 24), 650.0, true, 15.0)
	_module(d, "sensors", "sensors", "Protomolecule Sensor Web", Vector3(0, 58.0, -150.0), Vector3(44, 18, 54), 620.0, true, 12.0)
	_module(d, "magazine", "magazine", "Port Torpedo Vault", Vector3(-100.0, 0.0, 20.0), Vector3(36, 36, 90), 1100.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Vault", Vector3(100.0, 0.0, 20.0), Vector3(36, 36, 90), 1100.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 12.0, -18.0))
	_crew(d, "pilot", Vector3(6.0, 8.0, -28.0))
	_crew(d, "gunner", Vector3(-6.0, 8.0, -26.0))
	_crew(d, "gunner", Vector3(-10.0, 4.0, -12.0))
	_crew(d, "gunner", Vector3(10.0, 4.0, -12.0))
	_crew(d, "engineer", Vector3(0, 14.0, 240.0))
	_crew(d, "engineer", Vector3(14.0, -10.0, 170.0))
	_crew(d, "engineer", Vector3(-14.0, 10.0, 310.0))
	_crew(d, "crew", Vector3(0, 26.0, 50.0))
	_crew(d, "crew", Vector3(14.0, -24.0, 60.0))
	_crew(d, "crew", Vector3(-16.0, 22.0, 90.0))
	_crew(d, "crew", Vector3(16.0, 18.0, 130.0))
	# Smooth only the continuously grown skin. Fabricated rims and hollow
	# collars retain the hard transitions between their machined sections.
	for part: Dictionary in d.parts:
		if part.mat in ["alien", "alien2", "cover_alien", "cover_alien2"] and not part.hollow:
			part.smooth_sweep = true
	return d
