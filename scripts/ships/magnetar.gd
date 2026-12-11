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
	var n := 11 if z1 - z0 > 120.0 else 6
	for i in n + 1:
		var t := float(i)/n
		var k := maxf(0.06, sin(t * 2.66)) if t < 1.0 else 0.08
		var ang := lerpf(a0, a1, smoothstep(0.0, 1.0, t))
		var pt := round_point(hull, lerpf(z0, z1, t), ang, lift * k - width * 0.12)
		rings.append(_sec(pt.z, width * k, width * k, pt.y, pt.x))
	_loft(d, rings, mat, xf, {"round": 7, "collide": false})


# Sweep a broad, flattened lamella around an elliptical flank. A dark
# undercut follows the outer plate. The pale spine splits near its tip,
# leaving the smaller growth lines sheltered between the two ridges.
static func _scute(d: Dictionary, surface: Array, start: float, length: float,
		inlet: float, outlet: float, width: float, depth: float, split: bool) -> void:
	var mid := (inlet + outlet) * 0.5
	var rot := Basis(Vector3.BACK, mid)
	var xf := Transform3D(rot, Vector3.ZERO)
	var layers := [[],[],[],[]]
	for i in 10:
		var t := float(i)/9.0
		var spread := pow(maxf(0.01, sin(t*PI)), 0.67)
		var stem := spread * (0.64 + 0.63 * t)
		var turn := smoothstep(0.0, 1.0, t)
		var angle := lerpf(inlet, outlet, 0.65 * turn + t * 0.35)
		var at := round_point(surface, start + length * t, angle)
		var normal := Vector3(cos(angle), sin(angle), 0)
		var tangent := Vector3(-normal.y, normal.x, 0) * signf(outlet-inlet)
		var root := at + normal * (depth * 0.32 * stem - 0.84)
		var broad := width * spread
		var height := depth * stem
		var a := rot.inverse() * root
		layers[0].append(_sec(a.z, maxf(0.1,height*1.23), broad*1.13, a.y,a.x))
		var b := rot.inverse() * (root + normal * (height * 0.37) + tangent * (broad * 0.035))
		layers[1].append(_sec(b.z, maxf(0.1,height), broad, b.y,b.x))
		var crest := root + normal * (height * 0.73)
		var c := rot.inverse() * (crest + tangent * (broad * (0.13 + t * 0.091)))
		layers[2].append(_sec(c.z, maxf(0.07,height*0.48), broad*0.196, c.y,c.x))
		if split:
			var branch := smoothstep(0.18,0.87,t)
			var e := rot.inverse() * (crest + tangent * (broad * (0.16 - 0.51 * branch)))
			layers[3].append(_sec(e.z, maxf(0.06,height*0.42),broad*0.137, e.y,e.x))
	# Spend the extra subdivisions on the outer scale alone. Narrow
	# spines and the recessed basal layer share a lighter tessellation.
	var materials := ["alien", "alien2", "metal", "accent"]
	for i in (4 if split else 3):
		_loft(d, layers[i], materials[i], xf, {"round": 9 if i==1 else 5, "collide": false, "chamfer": 0.0})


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
		_rib(d, lead, 3.0, 133 * scale, side * 2.3, side * 2.65, 9, 1.2, "text", xf)
		_rib(d, trailing, 8.0, 116 * scale, side * 1.75, side * 1.02, 13, 2, "metal", xf)
		# The thick root contains a smaller fan of tapered tendon ridges.
		for i in 5:
			var t := i / 4.0
			_rib(d, trailing, (7.0 + i*9.0)*scale, (43.0 + i*13.0)*scale, side*2.69, side*1.24, 9.0-t*4.0, 1.6, "alien", xf)
			_rib(d, trailing, (9.0 + i*9.0)*scale, (41.0 + i*13.0)*scale, side*2.69, side*1.24, 3.9-t*1.4, 4.4-t*2.0, "metal", xf)
		for i in 6:
			var z := (6.0 + i * 14.0) * scale
			_rib(d, lead, z, z + 44 * scale, side * 2.87, side * 1.98, 6.0 - i * 0.4, 0.7, "accent", xf)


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
		_band(d, bb, z - 20.0, z - 18.0, "stripe", 0.5, 0.3)
		var p := round_point(body, z, PI * 0.5 * dir)
		_railgun(d, "turret", p + Vector3(0, dir * 13.5, 0), Vector3.UP * dir, RAIL_LACONIAN_HEAVY,
			p + Vector3(0, dir * 8.0, 0), Vector3(26, 14, 42), 680.0)
	_vertebral_arch(d, Vector3(-0.17, 1, 0), Vector3(0, 39, 273), 0.90, 0.73)
	# Human command block astride the dorsal crest, bridge on its prow.
	var cmd := _tier(d, body, [[140.0, 22.0, 2.0], [146.0, 34.0, 20.0], [196.0, 34.0, 19.0], [202.0, 24.0, 2.0]], 1.0, "hull",
		{"chamfer": 0.25, "greeble": 14})
	var brg := _tier(d, cmd, [[148.0, 16.0, 0.5], [152.0, 24.0, 8.0], [176.0, 24.0, 8.0], [180.0, 18.0, 0.5]], 1.0, "hull2",
		{"chamfer": 0.3})
	_plate(d, cmd, 150.0, 194.0, "top", -0.85, 0.85, 0.6, "hull3", 0.25)
	_band(d, cmd, 186.0, 188.0, "stripe", 0.6, 0.25)
	_windows(d, cmd, 146.0, 196.0, [0.45, 0.0], 1.2, 0.25, 7)
	_windows(d, brg, 153.0, 176.0, [0.3], 1.0, 0.3, 8)
	_mast(d, hull_point(brg, 166.0, "top", 0.4, 0.3), 16.0, 0.6)
	_mast(d, hull_point(brg, 170.0, "top", -0.5, 0.3), 10.0, 0.5)
	for sx: float in [-1.0, 1.0]:
		var f := "left" if sx < 0 else "right"
		_text(d, "LIN", hull_point(cmd, 176.0, f, -0.4, 0.25, 0.6), Vector3(sx, 0, 0), Vector3.UP, 7.0)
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
			_rib(d, body, -146, 297, f + side * 0.29, f + side * 0.62, 4, 2, "glow")
			for i in 11:
				var u := float(i) / 10.0
				var curve := sin(u * PI)
				var z := -146.0 + i * 34.5 + sy * 4.0 - 8.0*sin(u*TAU)
				var len := 68.0 + 43.0 * curve + 7.0 * cos(i * 1.71)
				var rake := 1.38 - 0.24 * u
				var end := 0.31 + 0.17 * u + 0.034 * sin(i * 1.71)
				_scute(d, body, z, len, f + side*rake, f + side*end,
					24.0 + 15.0*curve, 7.5 + 4.2*curve, i % 3 != 0)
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
		_shell(d, jaw, -402.0, -116.0, PI * 0.5 * dir, 0.62, 4.0, "accent")
		_shell(d, jaw, -395.0, -122.0, -PI * 0.5 * dir, 0.72, 5.5, "alien")
		_seam(d, jaw, -408.0, -143.0, -PI * 0.5 * dir, 2.1, "glow", 3.3)
		for sx: float in [-1.0, 1.0]:
			var f := 0.0 if sx > 0 else PI
			var side := dir * sx
			_rib(d, jaw, -411, -108, f - side * 0.25, f - side * 0.71, 16, 0.7, "alien")
			_rib(d, jaw, -403, -125, f - side * 0.25, f - side * 0.71, 2.1, 7.6, "glow")
			for i in 10:
				var u := float(i)/9.0
				var z := -403.0 + u*(185.0 + u*24.0)
				var flare := 0.23 + 0.77 * sin(u*2.35)
				var len := 48.0 + 59.0 * sin(u * 2.58)
				_scute(d, jaw, z, len, f + side*(1.12+0.21*u), f-side*0.147,
					21.0*flare, 8.2*flare, i>2)
			# Layered cheek ridges run back toward the jaw hinge.
			for i in 3:
				var cheek := f + side * (0.71 + i*0.18)
				var root := f + side * (0.21 + i*0.23)
				var z := -261.0 + i * 19.0
				_rib(d, jaw, z, -118.0, cheek, root, 13.0 - i * 1.6, 2.9, "alien")
				_rib(d, jaw, z, -119.0, cheek, root, 6.9 - i * 1.3, 7.3 - i*0.64, "alien2")
			# Slender return ribs close the gill fan into the shoulder.
			for i in 4:
				var z := -207.0 + i*13.0
				var start := f + side*(1.19 - 0.107*i)
				var end := f + side*(0.031 + 0.069*i)
				_rib(d, jaw, z, -124.0 + i*4.1, start, end, 10.0 - i, 1.0, "alien")
				_rib(d, jaw, z, -124.0 + i*4.1, start, end, 4.7 - i*0.6, 5.0 - i*0.49, "metal")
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
	for k in 7:
		var rz := -300.0 + k * 22.0
		var rr := 26.0 + k * 2.2
		_ring(d, Vector3.ZERO, [[rz - 4.0, rr], [rz + 4.0, rr + 1.5]], "alien", Basis.IDENTITY, 28)
		_ring(d, Vector3.ZERO, [[rz - 1.2, rr - 1.2], [rz + 1.2, rr - 1.2]], "glow", Basis.IDENTITY, 28)
	_bell(d, Vector3.ZERO, [[-336.0, 2.0], [-330.0, 5.0]], "glow", Basis.IDENTITY, 16)
	for a: float in [0.0, PI * 0.5, PI, PI * 1.5]:
		var r := Vector3(cos(a), sin(a), 0.0)
		_strip(d, r * 22.0 + Vector3(0, 0, -300.0), r * 30.0 + Vector3(0, 0, -150.0), r.cross(Vector3.BACK), 2.0, 4.0, "alien2")
	_railgun(d, "keel", Vector3(0.0, 0.0, -340.0), Vector3.FORWARD, RAIL_MAGNETIC,
		Vector3(0.0, 0.0, -230.0), Vector3(34.0, 34.0, 120.0), 1400.0)

	# Carapace sponsons swelling along the flanks: torpedo vaults and PDC galleries.
	for sx: float in [-1.0, 1.0]:
		_in_section(d, "port_wing" if sx < 0 else "stbd_wing")
		var spon := _smooth([
			_sec(-150, 16, 18, 0, sx * 64), _sec(-110, 54, 59, 0, sx * 86), _sec(-20, 74, 84, 0, sx * 100),
			_sec(110, 78, 81, 0, sx * 104), _sec(210, 53, 54, 0, sx * 94), _sec(260, 14, 16, 0, sx * 78)], 4)
		_loft(d, spon, "alien", Transform3D.IDENTITY, {"round": 24})
		_shell(d, spon, -120.0, 200.0, 0.0 if sx > 0 else PI, 0.65, 5.0, "alien")
		var f := 0.0 if sx > 0 else PI
		# Human habitat deck strapped along the sponson's back.
		var hab := _tier(d, spon, [[-56.0, 18.0, 1.0], [-50.0, 28.0, 10.0], [70.0, 28.0, 10.0], [76.0, 18.0, 1.0]], 1.0, "hull",
			{"chamfer": 0.3, "greeble": 16})
		_plate(d, hab, -44.0, 64.0, "top", -0.8, 0.8, 0.5, "hull3", 0.3)
		_band(d, hab, -40.0, -38.0, "stripe", 0.5, 0.3)
		_windows(d, hab, -48.0, 68.0, [0.25], 1.0, 0.3, 10 + int(sx))
		_text(d, "21" if sx < 0 else "12", hull_point(hab, 40.0, "left" if sx < 0 else "right", 0.0, 0.3, 0.5),
			Vector3(sx, 0, 0), Vector3.UP, 5.0)
		for z: float in [-30.0, 40.0]:
			_hatch(d, hull_point(hab, z, "top", 0.0, 0.3, 0.3), Vector3.UP, 8.0, 6.0, 0.6)
		# Recessed longitudinal gill. Each plate bridges a dark socket,
		# leaving the fine blue filament visible along its lower edge.
		_seam(d, spon, -130, 244, f + 0.32 * sx, 2.0, "glow", 4.0, 22)
		for i in 7:
			var z := -129.0 + i * 43
			var ang := f + sx * 0.42
			var swell := sin(PI * i / 6.0)
			_scute(d, spon, z, 69.0+23.0*swell, f+sx*1.14, ang,
				19.0+9.0*swell, 7.2+2.1*swell, i % 2 == 1)
			_rib(d, spon, z + 35, z + 76, f + sx * 0.42, f + sx * 0.2, 10, 2.9, "dark")
			_rib(d, spon, z + 41, z + 70, f + sx * 0.4, f + sx * 0.23, 1.5, 7.1, "glow")
		_vertebral_arch(d, Vector3(sx, -0.34, 0), Vector3(sx * 112, -7, 86), 0.96 + sx * 0.075, 1.08)
		for i in 9:
			var z := -123 + i * 36
			var skew := sin(i*0.74)
			_scute(d, spon, z, 74.0 + skew * 9.0, f-sx*1.35, f+sx*(0.18+0.08*skew),
				19.0+4.0*skew, 7.3, i % 3 == 1)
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
		_rib(d, crown, 320, 378, a - 0.12, a, 27, 7, "metal")
		_rib(d, crown, 321, 378, b - 0.12, b, 13, 2, "accent")
		_rib(d, crown, 324, 374, b - 0.12, b, 2, 7.6, "glow")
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
	return d
