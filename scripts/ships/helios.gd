extends ShipDefs
## Aegis Chorus Directorate Helios-class Arsenal Ring-Cruiser — iconic orbital launch-ring capital ship.


static func build() -> Dictionary:
	var d := _new_def("helios", "Helios-class Arsenal Ring-Cruiser", FACTION_CHORUS, "capital", 360.0)
	d.description = "Flagship missile-storm carrier of the Aegis Chorus. A giant hexagonal torpedo launch-ring wraps around a sleek high-G central spire, unleashing 120-bird multi-axis Time-on-Target barrages."
	d.names = ["ACD Helios", "ACD Corona", "ACD Solaria", "ACD Zenith"]
	d.merge({"max_g": 7.0, "ang_accel": 0.14, "max_ang_vel": 0.24, "rcs_g": 0.30, "armor": 108.0,
		"torpedoes": 120, "mass_t": 115000.0, "ecm": 0.90})
	# Sleek central needle-spire + monumental hexagonal missile ring suspended on 6 radial spokes!
	var spire := [
		_sec(-180.0, 12.0, 12.0), _sec(-140.0, 30.0, 28.0), _sec(-50.0, 42.0, 40.0),
		_sec(65.0, 46.0, 44.0), _sec(145.0, 36.0, 36.0), _sec(170.0, 28.0, 28.0),
	]
	_section(d, "spire", "Central Spire")
	_section(d, "ring_top", "Dorsal Launch Ring", "spire", 2.4)
	_section(d, "ring_bot", "Ventral Launch Ring", "spire", 2.4)
	_in_section(d, "spire")
	_loft(d, spire, "hull", Transform3D.IDENTITY, {"round": 24, "greeble": 36})
	_spire_decks(d.parts[-1], spire)
	_collar(d, spire, -180.0, -146.0, 0.4, "stripe")
	_collar(d, spire, -147.5, -146.0, 0.7, "glow")
	for z: float in [-60.0, 58.0]:
		_collar(d, spire, z, z + 8.0, 1.0, "hull2")
		_collar(d, spire, z + 3.4, z + 4.6, 1.4, "glow")
	_shell(d, spire, -140.0, -66.0, PI * 0.5, 0.5, 1.6, "hull3")
	_shell(d, spire, 70.0, 150.0, PI * 0.5, 0.5, 1.4, "hull3")
	_shell(d, spire, -130.0, 50.0, -PI * 0.5, 0.5, 1.4, "hull3")
	for a: float in [PI * 0.2, PI * 0.8, -PI * 0.2, -PI * 0.8]:
		_seam(d, spire, -140.0, 150.0, a, 0.6, "glow")
	# Hexagonal Orbital Arsenal Ring at z = -30 .. +35 (radius ~86m!)
	for k in 6:
		var a := PI * 0.5 + k * PI / 3.0
		var a_next := a + PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var p0 := rad * 82.0 + Vector3(0, 0, -4.0)
		var p1 := Vector3(cos(a_next), sin(a_next), 0.0) * 82.0 + Vector3(0, 0, -4.0)
		_in_section(d, "ring_top" if sin(a) >= -0.1 else "ring_bot")
		# Radial structural spoke from spire to ring node
		_truss(d, rad * 22.0 + Vector3(0, 0, -4.0), rad * 72.0 + Vector3(0, 0, -4.0), Vector3(0, 0, 1), 8.0, 1.8, 8.0)
		# Ring node armored missile bastion (collide=true so hits on the ring register!)
		var rb := Basis(Vector3.BACK, a - PI * 0.5)
		var node_hull := [
			_sec(-36.0, 22.0, 18.0, 82.0), _sec(-24.0, 30.0, 24.0, 84.0),
			_sec(24.0, 30.0, 24.0, 84.0), _sec(34.0, 22.0, 18.0, 82.0),
		]
		_loft(d, node_hull, "hull2", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.26, "greeble": 8})
		_spoke_seat(d.parts[-1], k)
		# Connecting ring bridge beam to next hexagon vertex
		var seg_mid := (p0 + p1) * 0.5
		var seg_dir := (p1 - p0).normalized()
		var seg_len := p0.distance_to(p1)
		var seg_b := axes(Vector3.BACK, seg_dir)
		var nm := Vector3(seg_mid.x, seg_mid.y, 0.0).normalized()
		_box(d, seg_mid, Vector3(14.0, 12.0, seg_len), "hull", false, seg_b)
		_ring_span(d.parts[-1], k)
		_box(d, seg_mid + nm * 6.2, Vector3(10.0, 0.6, seg_len * 0.8), "hull3", false, seg_b)
		_box(d, seg_mid + Vector3(0, 0, -7.4), Vector3(1.0, 8.0, seg_len * 0.9), "hull2", false, seg_b)
		_strip(d, p0 + nm * 6.6, p1 + nm * 6.6, nm, 0.3, 1.2, "glow")
		# Missile cells across the ring's forward face.
		for c in 6:
			var cp := p0.lerp(p1, (float(c) + 1.0) / 7.0)
			_box(d, Vector3(cp.x, cp.y, -12.0), Vector3(3.2, 3.2, 0.6), "dark")
		# 2 forward torpedo launch tubes per ring bastion (12 tubes total — massive swarm volleys!)
		for off_r: float in [78.0, 88.0]:
			var tp: Vector3 = rad * float(off_r) + Vector3(0, 0, -37.0)
			_box(d, tp, Vector3(4.5, 4.5, 1.2), "dark")
			_tube(d, tp + Vector3(0, 0, -1.5))
		# 2 outer ring PDCs per vertex (12 ring PDCs + 6 spire PDCs = 18 total!)
		_pdc(d, rad * 98.0 + Vector3(0, 0, -14.0), rad + Vector3(0, 0, -0.25))
		_pdc(d, rad * 98.0 + Vector3(0, 0, 16.0), rad + Vector3(0, 0, 0.35))
		_light(d, rad * 98.0 + Vector3(0, 0, 0.0), "red" if cos(a) < -0.2 else ("green" if cos(a) > 0.2 else "white"), 1.8)
	# Spire weapons & aft drives
	_in_section(d, "spire")
	_railgun(d, "turret", Vector3(0, 22.0, -102.0), Vector3.UP, RAIL_MEDIUM, Vector3(0, 26.0, -102.0), Vector3(16, 9, 28), 380.0)
	_railgun(d, "turret", Vector3(0, -22.0, -102.0), Vector3.DOWN, RAIL_MEDIUM, Vector3(0, -26.0, -102.0), Vector3(16, 9, 28), 380.0)
	for side: float in [-1.0, 1.0]:
		_pdc(d, Vector3(side * 22.0, 0.0, -120.0), Vector3(side, 0, -0.2))
		_pdc(d, Vector3(side * 24.0, 0.0, 110.0), Vector3(side, 0, 0.3))
	_pdc(d, Vector3(0, 22.0, 130.0), Vector3(0, 0.8, 0.6))
	_pdc(d, Vector3(0, -22.0, 130.0), Vector3(0, -0.8, 0.6))
	# Tri-cluster high-G stern drives
	for k in 3:
		var a := PI * 0.5 + k * TAU / 3.0
		var dp := Vector3(cos(a), sin(a), 0.0) * 18.0
		_bell(d, dp, [[164.0, 10.5], [174.0, 12.5], [184.0, 14.5]], "engine", Basis.IDENTITY, 18)
		_ring(d, dp, [[175.6, 12.9], [176.6, 13.1]], "glow", Basis.IDENTITY, 18)
		_drive(d, dp + Vector3(0, 0, 184.0), 12.5)
	_in_section(d, "")
	# Modules & crew
	_module(d, "cic", "cic", "Swarm Command Nexus", Vector3(0, 4.0, -76.0), Vector3(18, 16, 26), 540.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fore Spire Decks", Vector3(0, 0.0, -32.0), Vector3(26, 24, 34), 640.0, false, 15.0)
	_module(d, "engineering", "compartment", "Drive Engineering", Vector3(0, 0.0, 56.0), Vector3(28, 28, 34), 720.0, false, 25.0)
	_module(d, "reactor", "reactor", "High-Flux Reactor", Vector3(0, 0.0, 106.0), Vector3(26, 26, 30), 860.0, false, 60.0)
	_module(d, "drive", "drive", "Tri-Drive Cluster", Vector3(0, 0.0, 150.0), Vector3(32, 32, 24), 880.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -152.0), Vector3(20, 20, 16), 280.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 154.0), Vector3(34, 34, 14), 280.0, true, 15.0)
	_module(d, "sensors", "sensors", "Swarm ECM Mast", Vector3(0, 18.0, -148.0), Vector3(14, 10, 24), 280.0, true, 10.0)
	_module(d, "magazine", "magazine", "Dorsal Ring Magazine", Vector3(0, 82.0, -4.0), Vector3(24, 20, 44), 560.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Ventral Ring Magazine", Vector3(0, -82.0, -4.0), Vector3(24, 20, 44), 560.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 6.0, -74.0))
	_crew(d, "pilot", Vector3(4.0, 4.0, -80.0))
	_crew(d, "gunner", Vector3(-4.0, 4.0, -78.0))
	_crew(d, "gunner", Vector3(-6.0, 2.0, -68.0))
	_crew(d, "engineer", Vector3(0, 6.0, 106.0))
	_crew(d, "engineer", Vector3(6.0, -4.0, 56.0))
	_crew(d, "crew", Vector3(0, 6.0, -32.0))
	_crew(d, "crew", Vector3(-8.0, -2.0, -20.0))
	_crew(d, "crew", Vector3(8.0, 2.0, 20.0))
	_crew(d, "crew", Vector3(0, -6.0, 134.0))
	return d


## Bolt each gallery to the curved pressure wall. The long deck follows
## the taper and the service lines follow the ship axis past the collars.
static func _spire_decks(part: Dictionary, spire: Array) -> void:
	part.inspection_walks = []
	for side: float in [-1, 1]:
		var radial := Vector3.RIGHT * side
		# Pressure locks in the waist. Their return flanges cut across
		# the curved hull, leaving a narrow sill below each adjoining deck.
		var waist := Transform3D(Basis(radial.cross(Vector3.BACK), radial, Vector3.BACK),
			radial * 21.2 + Vector3.FORWARD * 28.0)
		_skin(part, [_sec(-20, 7.4, 1.6), _sec(-16, 15.4, 4.6), _sec(12, 13.7, 5.2),
			_sec(17, 7.3, 1.8)], "cover_hull2")
		part.skins[-1].xf = waist
		_skin(part, [_sec(-15, 9.3, 1.2, 2.1), _sec(11, 9.3, 1.2, 2.53)], "dark")
		part.skins[-1].xf = waist
		part.inspection_walks.append({"xf": waist.translated_local(Vector3(-0.6, 2.9, -2)),
			"span": 24, "glazed": side > 0})
		for z: float in [-15, 12]:
			_skin(part, [_sec(z, 13.6, 1.7, 2.11), _sec(z+1.2, 13.6, 1.7, 2.11)], "metal")
			part.skins[-1].xf = waist
		for ends: Vector2 in [Vector2(-109, -64), Vector2(15, 54), Vector2(71, 101)]:
			var a: Vector3 = radial * hull_extent(spire, ends.x)[0] * 0.5 + Vector3.BACK * ends.x
			var b: Vector3 = radial * hull_extent(spire, ends.y)[0] * 0.5 + Vector3.BACK * ends.y
			var z := (b - a).normalized()
			var x := radial.cross(z).normalized()
			var deck := Transform3D(Basis(x, z.cross(x), z), (a + b) * 0.5)
			var h := 0.5 * a.distance_to(b)
			_skin(part, [_sec(-h, 4.1, 1.2), _sec(4.0-h, 12.6, 3.4), _sec(h-3, 12.6, 3.4),
				_sec(h, 7.1, 1.8)], "cover_hull2")
			part.skins[-1].xf = deck
			part.inspection_walks.append({"xf": deck.translated_local(Vector3(0.55, 1.65, 0)),
				"span": 2.0*h - 7.0, "glazed": ends.x < 54.0})
			_raceway(part, deck * Vector3(4.75, 1.6, 5.5-h), deck * Vector3(4.75, 1.6, h-4),
				deck.basis.y, 1.15, 0.73, "hull3")
		# Long, staggered heat shields around the return lines. The
		# gap between the shoulders exposes the darker backing below.
		for bank: float in [-1, 1]:
			var tilt := Basis(Vector3.BACK, side * PI / 3.0 + (PI if bank < 0 else 0.0))
			for span: Vector2 in [Vector2(-138, -64), Vector2(70, 151)]:
				var profile := []
				for z: float in [span.x, span.x + 10, span.y - 18, span.y]:
					var end := z == span.x or z == span.y
					var radius: float = hull_extent(spire, z)[1] * 0.5
					profile.append(_sec(z, 3.7 if end else 9.7, 1.6 if end else 4.1, radius))
				_skin(part, profile, "cover_hull3")
				part.skins[-1].xf = Transform3D(tilt, Vector3.ZERO)
				var a: Array = profile[1]
				var b: Array = profile[2]
				_raceway(part, tilt * Vector3(0, a[3]+2.0, a[0]), tilt * Vector3(0, b[3]+2.0, b[0]),
					tilt.y, 2.8, 1.05, "metal", "stripe")


## Bearing shoulders hook around the end of the open truss. Attach
## these and the radiator stack to the same ring half as its node.
static func _spoke_seat(node: Dictionary, index: int) -> void:
	_skin(node, [_sec(-21, 7, 3, 72), _sec(-11, 18, 7.6, 71), _sec(8, 18, 7.6, 71),
		_sec(19, 11, 3, 72)], "cover_hull")
	# Clipped shoulders hold a pair of heat exchangers below the
	# outer rim. Keep the central running light clear between banks.
	for side: float in [-1, 1]:
		var bank := 4.9 * side
		_skin(node, [_sec(-8, 3, 1.2, 96, bank), _sec(-6, 5.2, 2.9, 96, bank),
			_sec(6, 5.2, 2.9, 96, bank), _sec(8, 3, 1.2, 96, bank)], "cover_hull")
		_skin(node, [_sec(-5, 4.4, 0.64, 97.5, bank), _sec(5, 4.4, 0.64, 97.5, bank)], "dark")
		for i in 7:
			var z := -4.68 + i * 1.39
			_skin(node, [_sec(z, 4.0, 0.55, 98.2, bank), _sec(z + 0.68, 4.0, 0.5, 97.82, bank)],
				"metal" if i == 0 else "cover_hull3", 0.0)
		var x := 15.0 * side
		_skin(node, [_sec(-24, 2, 7, 83, x), _sec(-19, 5, 14, 83, x),
			_sec(17, 5, 14, 83, x), _sec(23, 2, 7, 83, x)], "cover_hull")
		_raceway(node, node.xf * Vector3(9*side,96,-20), node.xf * Vector3(9*side,96,19),
			node.xf.basis.y, 2.1, 1.17, "hull3")
		# Small frames flank a recessed bank of edge-on radiator plates.
		for z: float in [6.3, 20.8]:
			_skin(node, [_sec(z-0.54, 3.5, 13.4, 83, 17.7*side),
				_sec(z+0.54, 3.5, 13.4, 83, 17.7*side)], "cover_hull3")
		for i in 7:
			var z := 7.88 + i * 1.85
			_skin(node, [_sec(z, 3.2, 11.7, 83, 18.5*side),
				_sec(z+0.57, 3.2, 11.7, 83, 18.5*side)], "dark" if i%3 else "metal", 0.0)
	var offset := 2.8 if index % 2 == 0 else -2.8
	node.coupling = node.xf * Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN),
		Vector3(offset, 82, 34))


## Transverse inspection walks use the same railing height as the
## pressure decks. Keep the luminous strip visible down the center.
static func _ring_span(beam: Dictionary, index: int) -> void:
	var deck: Transform3D = beam.xf
	for side: float in [-1, 1]:
		var x := 5.65 * side
		_skin(beam, [_sec(-28, 2, 1, 6, x), _sec(-18, 2.7, 3.2, 6.4, x),
			_sec(17, 2.7, 3.2, 6.4, x), _sec(28, 2, 1, 6, x)], "cover_hull2")
		_raceway(beam, deck * Vector3(x, 7.9, -18), deck * Vector3(x, 7.9, 17),
			deck.basis.y, 1.68, 0.86, "metal")
		for z: float in [-21, -14.5, 13.5, 20.5]:
			_skin(beam, [_sec(z, 4.1, 3.7, 6.6, x), _sec(z+1.1, 4.1, 3.7, 6.6, x)],
				"stripe" if z == -14.5 else "cover_hull3")
	var rear := Transform3D(Basis(-deck.basis.y, deck.basis.x, deck.basis.z),
		deck * Vector3(7.2, 0, -0.8))
	beam.inspection_walks = [{"xf": rear, "span": 40.0, "glazed": index == 0 or index == 3}]
