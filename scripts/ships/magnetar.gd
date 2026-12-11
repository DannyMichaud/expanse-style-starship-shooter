extends ShipDefs
## Laconian Imperial Navy Magnetar-class Dreadnought: an 850 m hull grown by
## the alien construction platform over Laconia, then fitted out for human
## crews. The grown hull's bow parts into two great jaws around the Axial
## Magnetic Field Projector (a spindle wound in lit coils), carapace sponsons
## swell along its flanks and six drives sit in a fluted crown at the stern.
## Everything human is bolted on in panelled plate: the command block on its
## back, gun barbettes, habitat decks on the sponsons, PDC mounts and masts.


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


# Interleave fans of scales along the axis. A broad skirt beds the scale
# into the skin, and a smaller ridge peels off along one side of its crown.
# Each fan follows its own slow curve instead of stamping a repeated tooth.
static func _scute(d: Dictionary, surface: Array, start: float, length: float,
		inlet: float, outlet: float, width: float, depth: float, split: bool) -> void:
	var phase := start * 0.047 + inlet * 2.3 + outlet * 1.7
	var bias := sin(phase)
	var rot := Basis(Vector3.BACK, lerpf(inlet, outlet, 0.54 + 0.07 * bias))
	var inv := rot.transposed()
	var xf := Transform3D(rot, Vector3.ZERO)
	var layers := [[], [], [], []]
	for i in 10:
		var t := i / 9.0
		# A long secondary lobe grows out of the shoulder of the wide
		# scales. Narrow scales taper early and expose the underlying ribs.
		var lobe := 0.5 + 0.5 * cos(phase + t * 5.73)
		var spread := pow(maxf(0.01, sin(t * PI)), 0.71 + 0.28 * bias)
		var turn := lerpf(t, smoothstep(0.0, 1.0, t), 0.57 + bias * 0.24)
		var angle := lerpf(inlet, outlet, turn) + (0.054 + 0.041 * bias) * spread * sin(phase + 4.7 * t)
		var at := round_point(surface, start + length * t, angle)
		var normal := Vector3(cos(angle), sin(angle), 0)
		var tangent := Vector3(-normal.y, normal.x, 0) * signf(outlet - inlet)
		var broad := width * spread * (0.83 + 0.48 * lobe + 0.11 * bias)
		var height := depth * spread * (0.46 + 0.57 * t + 0.26 * lobe + 0.14 * bias)
		var root := at - normal * 1.1
		var a := inv * (root - normal * height * 0.07 - tangent * broad * 0.035)
		layers[0].append(_sec(a.z, height * 1.24, broad * 1.17, a.y, a.x))
		var b := inv * (root + normal * height * 0.40 + tangent * broad * (lobe - 0.5) * 0.19)
		layers[1].append(_sec(b.z, height * 1.19, broad * 0.93, b.y, b.x))
		var crest := root + normal * height * 0.94
		var fork := smoothstep(0.26 + bias * 0.13, 0.93, t)
		var c := inv * (crest + tangent * broad * (0.12 * bias + (0.08 + 0.25 * lobe) * fork))
		layers[2].append(_sec(c.z, height * 0.39, broad * 0.21, c.y, c.x))
		if split:
			var e := inv * (crest - tangent * broad * (0.04 + 0.26 * (1.0 - lobe) * fork))
			layers[3].append(_sec(e.z, height * 0.27, broad * 0.105, e.y, e.x))
	# Both ends of every layer turn into the solid beneath it. Spend the
	# caps' triangle budget on a smoother silhouette of the outer scale.
	var materials := ["cover_alien2", "alien2", "alien2", "cover_alien2" if bias > 0.18 else "alien2"]
	# Opposed vertices keep the thin roots from folding their normals
	# over as the crest rolls around the hull.
	var sides := [4, 10, 6, 4]
	for i in (4 if split else 3):
		_loft(d, layers[i], materials[i], xf, {"round": sides[i], "collide": false, "open": true})


# A long fold in the flank links the roots of the paired fans. The two
# lips open and close around a fine, recessed vein. They share a centre
# line, so the exposed stretches of vein follow the local hull curvature.
static func _lateral_fold(d: Dictionary, spon: Array, side: float) -> void:
	var axis := 0.0 if side > 0 else PI
	var paths := [[], [], [], []]
	for i in 36:
		var t := i / 35.0
		var z := lerpf(-137.0, 241.0, t)
		var swell := pow(maxf(0.006, sin(t * PI)), 0.52)
		var wave := sin(t * 11.0 + 0.4 * side)
		var gap := smoothstep(-0.75, 0.68, cos(t * 20.0 + side + wave))
		var base := round_point(spon, z, axis + side * (0.108 * wave + 0.076 * sin(t * 6.0)))
		var edge := base.x + side * (5.0 * swell - 1.7)
		paths[0].append(_sec(z, 12 * swell, 24 * swell, base.y, edge - side * 4.0))
		paths[1].append(_sec(z, 1.2 * swell, 0.83 * swell, base.y, edge + side * 2.1 * swell))
		for j in 2:
			var offset := 1.0 if j == 0 else -1.0
			var depth := 10.0 + offset * wave * 2.7
			paths[2 + j].append(_sec(z, depth * swell, (11.0 + 2.4 * wave * offset) * swell,
				base.y + offset * (3.9 + gap * 4.2) * swell, edge + side * (gap - 0.64)))
	for i in 4:
		var mat: String = ["cover_alien2", "glow", "alien2", "alien2"][i]
		_loft(d, paths[i], mat, Transform3D.IDENTITY, {"round": 4 if i == 1 else 8, "collide": false, "open": true})


# A fine strand runs along a shallow fold, disappearing and forking at
# intervals. Its root, groove and branching tip always share a section.
static func _filaments(d: Dictionary, hull: Array, z0: float, z1: float, angle: float, side: float) -> void:
	var bend := func(u: float) -> float:
		return angle + side * (0.13 * sin(4.8 * u + angle) - 0.08 * cos(8.3 * u + side))
	for i in 5:
		var u := i / 5.0
		var a := lerpf(z0, z1, u)
		var b := lerpf(z0, z1, u + 0.24)
		var start: float = bend.call(u)
		var end: float = bend.call(u + 0.24)
		_rib(d, hull, a, b, start, end, 7.4, 1.7, "alien")
		_rib(d, hull, a, b, start, end, 0.75 + 0.38 * cos(i + side), 4.55, "glow")
		if i % 2 == 0:
			_rib(d, hull, lerpf(a, b, 0.33), b, lerpf(start, end, 0.28), end + side * 0.24, 2.8, 2.6, "alien2")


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
	for side: float in [-1.0, 1.0]:
		_rib(d, lead, 5.0, 158 * scale, side * 1.15, side * 1.94, 13, 1.2, "alien", xf)
		_rib(d, lead, 14.0, 150 * scale, side * 1.15, side * 1.94, 1.6, 6.0, "glow", xf)
		_rib(d, lead, 3.0, 133 * scale, side * 2.3, side * 2.65, 9, 1.2, "alien2", xf)
		_rib(d, trailing, 8.0, 116 * scale, side * 1.75, side * 1.02, 13, 2, "alien2", xf)
		# The thick root contains a smaller fan of tapered tendon ridges.
		for i in 5:
			var t := i / 4.0
			var start := (7.0 + i * 9.0) * scale
			var end := (43.0 + i * 13.0) * scale
			_rib(d, trailing, start, end, side * 2.69, side * 1.24, 9.0 - t * 4.0, 1.6, "alien", xf)
			_rib(d, trailing, start + 2, end - 2, side * 2.69, side * 1.24, 3.9 - t * 1.4, 4.4 - t * 2.0, "alien2", xf)
		for i in 6:
			var z := (6.0 + i * 14.0) * scale
			_rib(d, lead, z, z + 44 * scale, side * 2.87, side * 1.98, 6.0 - i * 0.4, 0.7, "alien2", xf)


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
		[z0 + 6, 0.92, 1.04, 0.94, 1.44], [z0 + 16, 1.15, 0.81, 0.46, 0.99],
		[z1 - 21, 1.22, 0.89, 0.33, 0.87], [z1 - 6, 0.95, 1.20, 0.82, 1.36],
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
		_loft(d, _smooth(ledge, 2), "alien2", Transform3D.IDENTITY, {"round": 6, "collide": false})


# The high dorsal and ventral shoulders sweep back into the shell.
# Each crest follows the curvature of the pressure hull, sweeping past
# the raised human deck and leaving the centre of the deck clear.
static func _mantle(d: Dictionary, hull: Array, z: float, dir: float) -> void:
	for side: float in [-1.0, 1.0]:
		var sweep := 0.99 + 0.08 * dir * side + 0.09 * sin(z)
		var shoulder := 1.0 if z > 0.0 else -1.0
		var root: Array = []
		var fold: Array = []
		var ridge: Array = []
		# Station, lateral offset, width, height and thickness.
		for p: Array in [[-73,43,3,-4,3],[-52,34,18,3,17],[-34,26,22,10,25],
				[-21,21,23,16,23],[-8,22,21,18,16],[5,24,18,18,17],
				[19,22,16,22,22],[31,18,16,22,23],[45,12,14,13,18],[61,7,3,0,4]]:
			var pt := round_point(hull,z + p[0] * sweep,PI * 0.5 * dir)
			var x: float = pt.x + p[1] * side
			var y: float = pt.y + p[3] * dir * (sweep - 0.073 + shoulder * 0.21 * sin(p[0] * 0.047))
			root.append(_sec(pt.z,p[2] * 1.24,p[4] * 1.41,y - dir * p[4] * 0.54,x + side * p[2] * 0.16))
			fold.append(_sec(pt.z,p[2],p[4],y,x))
			ridge.append(_sec(pt.z,p[2] * 0.3,p[4] * 0.39,y + dir * p[4] * 0.29,x + side * p[2] * 0.33))
		var xf := Transform3D.IDENTITY
		_loft(d, root, "cover_alien2", xf, {"round": 8, "collide": false})
		_loft(d, _smooth(fold,2), "alien2", xf, {"round": 10, "collide": false})
		_loft(d, _smooth(ridge,2), "alien2", xf, {"round": 6, "collide": false})


# The sponson skin curls back over the edges of the pressure deck.
# Leave the central escape hatches and the windows below the rim exposed.
static func _deck_rim(d: Dictionary, hab: Array, side: float) -> void:
	# Station, distance from the deck centre, width, lift and thickness.
	var profile := [
		[-56, 4, 4, -1, 3], [-51, 6, 16, 0, 7], [-43, 8, 15, 2, 7],
		[-32, 12, 13, 2, 5], [-15, 13, 9, 1, 4], [8, 11, 12, 2, 6],
		[34, 11, 11, 1, 4], [49, 12, 12, 2, 6], [64, 7, 16, 3, 8],
		[70, 5, 13, 2, 6], [76, 3, 4, -1, 3]]
	for dir: float in [-1.0, 1.0]:
		var rim: Array = []
		var crest: Array = []
		for p: Array in profile:
			var pt := hull_point(hab, p[0], "top")
			# Outer lips turn in sooner, following the sweep of the fin.
			var shift: float = dir * side * sin(p[0] * 0.055)
			var x: float = pt.x + dir * (p[1] + shift)
			var y: float = pt.y + p[3] + shift * 0.7
			rim.append(_sec(pt.z, p[2], p[4], y, x))
			crest.append(_sec(pt.z, p[2] * 0.35, p[4] * 0.36,
				y + p[4] * 0.41, x + dir * p[2] * 0.25))
		_loft(d, _smooth(rim, 2), "alien", Transform3D.IDENTITY, {"round": 10, "collide": false})
		_loft(d, _smooth(crest, 2), "alien2", Transform3D.IDENTITY, {"round": 6, "collide": false})


# Narrow pressure windows set back under a continuous brow. Sills and
# struts are physical pieces so the strip goes dark when viewed on edge.
static func _gallery(d: Dictionary, deck: Array, z0: float, z1: float, level: float, chamfer: float) -> void:
	for face in ["left", "right"]:
		var normal: Vector3 = FACE_NORMALS[face]
		var a := hull_point(deck, z0, face, level, chamfer)
		var b := hull_point(deck, z1, face, level, chamfer)
		_strip(d, a, b, normal, 0.32, 1.75, "dark")
		var lip := Vector3.UP * 0.85 + normal * 0.36
		_strip(d, a + lip, b + lip, normal, 0.96, 0.31, "hull2")
		var sill := Vector3.DOWN * 0.69 + normal * 0.23
		_strip(d, a + sill, b + sill, normal, 0.58, 0.21, "metal")
		var bays := maxi(2, roundi((z1 - z0) / 6.7))
		for i in bays:
			var left := a.lerp(b, float(i) / bays)
			var right := a.lerp(b, float(i + 1) / bays)
			var recess := normal * 0.16
			if (i + int(z0)) % 5 != 1:
				_strip(d, left.lerp(right, 0.12) + recess, left.lerp(right, 0.90) + recess, normal, 0.19, 0.61, "windows")
			_strip(d, left + lip, left + sill, normal, 0.64, 0.33, "hull2")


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
		_shell(d, body, sc[0], sc[1], PI * 0.5, sc[2], 6.0, "alien2")
		_shell(d, body, sc[0] + 10.0, sc[1] + 10.0, -PI * 0.5, sc[2] * 0.9, 5.0, "alien2")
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
			# Root tendons under the arches fade into the drive collar.
			for k in 3:
				var theta := f + side*(0.11 + 0.29*k)
				_rib(d, body, 165.0+k*17, 300.0, theta, theta+side*0.22, 9.0-k, 1.4, "alien2")
			var phase := 1.7 * sx + 0.8 * sy
			for i in 10:
				var u := i / 9.0
				var curve := sin(u * PI)
				var fan := sin(u * 8.7 + phase)
				var z := -146.0 + u * 336.0 + sy * 4.0 + 13.0 * fan
				var len := 95.0 + 47.0 * curve + 19.0 * cos(i * 1.71 + phase)
				var rake := 1.46 - 0.24 * u + 0.14 * fan
				var end := 0.28 + 0.2 * u + 0.104 * sin(i * 1.17 - phase)
				_scute(d, body, z, minf(len, 300.0 - z), f + side * rake, f + side * end,
					31.0 + 20.0 * curve + 8.0 * fan, 7.5 + 4.2 * curve + 1.8 * fan, i % 3 != 0)
	_light(d, round_point(body, 60.0, PI * 0.5, 13.0), "white", 3.5)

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
		_shell(d, jaw, -402.0, -116.0, PI * 0.5 * dir, 0.62, 4.0, "alien2")
		_shell(d, jaw, -395.0, -122.0, -PI * 0.5 * dir, 0.72, 5.5, "alien")
		# The cheek grows down into the shoulder, overlapping the central
		# hull. Its tail stays with the jaw when this joint opens.
		var hinge := _smooth([_sec(-208, 28, 8, dir * 93), _sec(-158, 104, 22, dir * 72),
			_sec(-117, 113, 30, dir * 58), _sec(-80, 90, 29, dir * 54),
			_sec(-39, 19, 8, dir * 61)], 3)
		_loft(d, hinge, "alien2", Transform3D.IDENTITY, {"round": 16, "collide": false})
		for sx: float in [-1.0, 1.0]:
			var f := 0.0 if sx > 0 else PI
			var side := dir * sx
			_filaments(d, jaw, tip + 25, -150, f - side * 0.46, side)
			var phase := sx * 1.51 + dir * 0.93
			for i in 9:
				var u := i / 8.0
				var fan := sin(phase + u * 7.4)
				var z := -400.0 + u * (182.0 + u * 11.0) + 7.2 * fan
				var flare := 0.32 + 0.75 * sin(u * 2.35)
				var len := minf(53.0 + 59.0 * sin(u * 2.58) - fan * 9.0, -98.0 - z)
				_scute(d, jaw, z, len, f + side * (1.08 + 0.24 * u + fan * 0.16),
					f - side * (0.17 + 0.13 * cos(u * 9.0 + phase)), (21.0 + 3.7 * fan) * flare, 7.7 * flare, i > 2)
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
				var size := 12.0 - 2.2 * j
				var angle := f + side * (0.14 + 0.21 * j)
				var start := -259.0 + 21.0 * j + 8.0 * sin(phase)
				_rib(d, jaw, start, -103.0, angle, angle - side * 0.73, size, 2.0, "alien2")
			_light(d, round_point(jaw, tip + 15, f, 0.6), "red" if sx < 0 else "green", 2.6)
		# Human PDC mounts on plated pedestals.
		for z: float in [-340.0, -240.0, -150.0]:
			var p := round_point(jaw, z, PI * 0.5 * dir, 2.2)
			_box(d, p + Vector3(0, dir * 1.6, 0), Vector3(5.0, 4.0, 6.0), "hull2")
			_pdc(d, p + Vector3(0, dir * 4.0, 0), Vector3(0, dir, -0.25))
		for sx: float in [-1.0, 1.0]:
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
		var lip := [_sec(z - depth, span - 5.0, height - 4.0), _sec(z, span, height),
			_sec(z + depth, span - 1.0, height - 1.0)]
		_loft(d, lip, "alien", xf, {"round": 20, "open": true, "hollow": true, "collide": false})
		_ring(d, Vector3.ZERO, [[z - depth - 0.94, radius - 3.3], [z - depth, radius - 3.2]], "glow", Basis.IDENTITY, 16)
	_bell(d, Vector3.ZERO, [[-336.0, 2.0], [-330.0, 5.0]], "glow", Basis.IDENTITY, 16)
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
		_loft(d, web, "alien2", Transform3D.IDENTITY, {"round": 6, "collide": false})
	_railgun(d, "keel", Vector3(0.0, 0.0, -340.0), Vector3.FORWARD, RAIL_MAGNETIC,
		Vector3(0.0, 0.0, -230.0), Vector3(34.0, 34.0, 120.0), 1400.0)

	# Carapace sponsons swelling along the flanks: torpedo vaults and PDC galleries.
	for sx: float in [-1.0, 1.0]:
		_in_section(d, "port_wing" if sx < 0 else "stbd_wing")
		var spon := _smooth([
			_sec(-150, 16, 18, 0, sx * 64), _sec(-110, 54, 59, 0, sx * 86), _sec(-20, 74, 84, 0, sx * 100),
			_sec(110, 78, 81, 0, sx * 104), _sec(210, 53, 54, 0, sx * 94), _sec(260, 14, 16, 0, sx * 78)], 4)
		_loft(d, spon, "alien", Transform3D.IDENTITY, {"round": 24})
		_shell(d, spon, -120.0, 200.0, 0.0 if sx > 0 else PI, 0.65, 5.0, "cover_alien2")
		var f := 0.0 if sx > 0 else PI
		# Human habitat deck strapped along the sponson's back.
		var hab := _tier(d, spon, [[-56.0, 18.0, 1.0], [-50.0, 28.0, 10.0], [70.0, 28.0, 10.0], [76.0, 18.0, 1.0]], 1.0, "hull2",
			{"chamfer": 0.3})
		_plate(d, hab, -44.0, 64.0, "top", -0.8, 0.8, 0.5, "hull3", 0.3)
		_band(d, hab, -40.0, -38.0, "stripe", 0.5, 0.3)
		_shoulders(d, spon, hab, 1.0, 10.0)
		_deck_rim(d, hab, sx)
		_gallery(d, hab, -42.0, 61.0, 0.61, 0.3)
		_text(d, "21" if sx < 0 else "12", hull_point(hab, 40.0, "left" if sx < 0 else "right", 0.0, 0.3, 0.5),
			Vector3(sx, 0, 0), Vector3.UP, 5.0)
		for z: float in [-30.0, 40.0]:
			_hatch(d, hull_point(hab, z, "top", 0.0, 0.3, 0.3), Vector3.UP, 8.0, 6.0, 0.6)
		# These scales fit the widening prow of each sponson and sweep
		# inward beneath the habitat, keeping its upper face readable.
		for i in 3:
			var a := f + sx * (0.42 + 0.26 * i)
			_rib(d, spon, -148.0, -37.0 + i * 6, a, a + sx * 0.53, 8.0, 1.6, "alien2")
		# Stagger both rows around a sinuous lateral line. The two sides
		# have different rhythms but share the same underlying pressure hull.
		_lateral_fold(d, spon, sx)
		# Short folds span the gaps between neighbouring scales. On the
		# underside they turn forward, under the upper row's trailing tips.
		for j in 7:
			var t := j / 6.0
			var start := -127.0 + 246.0 * t + 9.0 * sin(t * 8.2 + sx)
			var tip := start + 85.0 + 23.0 * sin(t * 10.1 - sx)
			_rib(d, spon, start, tip, f + sx * 0.04, f - sx * (0.67 + 0.22 * t), 6.5, 2.6, "alien2")
			_rib(d, spon, start + 8.0, tip, f + sx * (0.38 + 0.22 * t), f + sx * 0.05, 5.2, 2.9, "alien2")
		for i in 8:
			var swell := sin(PI * i / 7.0)
			var roll := sin(i * 1.13 + sx * 1.68)
			var z := -130.0 + i * 36 + 9.0 * roll
			_scute(d, spon, z, 82.0 + 34.0 * swell + 20 * roll, f + sx * (1.26 + 0.14 * roll),
				f + sx * (0.15 + 0.21 * sin(i * 0.72 - sx)), 22.0 + 12.0 * swell + 6.0 * roll, 8.1 + 1.6 * roll, i % 3 != 1)
		_vertebral_arch(d, Vector3(sx, -0.34, 0), Vector3(sx * 112, -7, 86), 0.96 + sx * 0.075, 1.08)
		for i in 9:
			var skew := sin(i * 0.91 - sx)
			var z := -129.0 + i * 36 + 7.0 * skew
			_scute(d, spon, z, 80.0 + skew * 20.0, f - sx * (1.31 + 0.11 * skew),
				f + sx * (-0.09 + 0.19 * skew), 25.0 + 8.0 * skew, 6.6, i % 3 == 1)
		# Forward torpedo battery in the sponson's brow.
		for k in 5:
			var a := f + (float(k) - 2.0) * 0.32
			var p := round_point(spon, -112.0, a, 1.0)
			_box(d, p, Vector3(5.0, 5.0, 3.0), "dark")
			_tube(d, p + Vector3(0, 0, -3.0))
		for z: float in [-60.0, 30.0, 120.0, 200.0]:
			for a: float in [0.7, -0.7]:
				_pdc(d, round_point(spon, z, f + a * sx, 1.0), Vector3(sx, a, 0.0))

	# Six drives in a fluted crown at the stern.
	_in_section(d, "stern")
	var crown := _smooth([_sec(317, 97, 82), _sec(345, 110, 104),
		_sec(369, 145, 145), _sec(378, 153, 153)], 3)
	_loft(d, crown, "alien2", Transform3D.IDENTITY, {"round": 30})
	# The root of each fold laps over the narrow waist and widens onto
	# the bell skirt. Keep the entire fold on the detachable drive crown.
	var collar := _span(body, 292, 331)
	collar.append_array(_span(crown, 341, 378))
	for k in 6:
		var a := PI * 0.5 + k * PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var np := rad * 54.0
		_bell(d, np, [[360.0, 17.0], [376.0, 20.0], [382.0, 19.0]], "alien", Basis.IDENTITY, 20)
		_bell(d, np, [[378.0, 16.0], [394.0, 21.0], [410.0, 25.0]], "engine", Basis.IDENTITY, 24)
		# Human Epstein drives seated in the grown nozzle rims.
		_ring(d, np, [[381.0, 18.6], [383.0, 19.0]], "metal", Basis.IDENTITY, 24)
		_ring(d, np, [[376.0, 20.2], [377.0, 20.3]], "glow", Basis.IDENTITY, 20)
		_drive(d, np + Vector3(0, 0, 410.0), 22.0)
		var b := a + PI / 6.0
		var sweep := 0.21 + 0.14 * sin(2.0 * a)
		_rib(d, collar, 294, 378, a - sweep, a, 24, 5.7, "alien2")
		_rib(d, collar, 300, 378, b - sweep, b, 14, 2.1, "alien")
		_rib(d, collar, 301, 375, b - sweep, b, 1.42, 7.8, "glow")
		_rib(d, collar, 296, 364, a - sweep * 1.8, a - 0.13, 7.3, 1.2, "alien2")
		for z in [389.0, 400.0, 407.0]:
			var radius: float = 22 + (z - 394) * 0.26
			_ring(d, np, [[z - 1.5, radius], [z + 1.5, radius + 0.6]], "metal", Basis.IDENTITY, 24)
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
		if part.mat in ["alien", "alien2", "cover_alien2"] and not part.hollow:
			part.smooth_sweep = true
	return d
