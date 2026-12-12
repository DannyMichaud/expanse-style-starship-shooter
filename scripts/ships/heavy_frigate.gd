extends ShipDefs
## MCRN heavy frigate (unnamed class, the Serrio Mal's).


static func build() -> Dictionary:
	var d := _new_def("heavy_frigate", "MCRN Heavy Frigate", FACTION_MCRN, "strike", 96.0)
	d.description = "Bigger sister of the corvette built as a torpedo boat: a blade-prowed hull over one big Epstein drive, six launchers and a forty-bird magazine, no railgun."
	d.names = ["MCRN Serrio Mal", "MCRN Panshin", "MCRN Arsia", "MCRN Pavonis", "MCRN Ascraeus", "MCRN Noctis"]
	d.merge({"max_g": 10.0, "ang_accel": 0.5, "max_ang_vel": 0.7, "rcs_g": 0.6, "armor": 40.0,
		"torpedoes": 40, "mass_t": 5000.0, "ecm": 0.75})
	# Long "house"-section hull: a ridged roof runs out along a blade prow that
	# slopes down to a blunt nose, launcher boxes ride the upper flanks and the
	# hull flares aft into an octagonal housing around one big drive bell.
	var ch := 0.15
	var hc := 0.42
	var body := [_sec(-47, 6, 5, -1.0), _sec(-39, 11, 10, -0.5), _sec(-24, 15, 14, -0.5), _sec(16, 15, 14, -0.5)]
	var roof := [_sec(-46, 5, 3, 0.4), _sec(-24, 15, 9, 6.5), _sec(16, 15, 9, 6.5)]
	var hous := [_sec(14, 15, 17, 1.5), _sec(24, 23, 23, 1.0), _sec(40, 23, 23, 1.0), _sec(43, 20, 20, 1.0)]
	_section(d, "fore", "Fore Hull")
	_section(d, "aft", "Drive Housing", "fore")
	_loft(d, body, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 18, "section": "fore"})
	_coupling(d.parts[-1], Vector3(-7.69, 0.85, 8.55), Vector3.LEFT)
	for side: float in [-1, 1]:
		# A low waist rib ties the two shoulders together. Step up
		# around the number panel instead of running a full-height slab.
		_skin(d.parts[-1], [_sec(-19, 0.9, 2, -0.7, side * 7.6), _sec(-16, 2.4, 3.7, -0.1, side * 8.1),
			_sec(-11, 2.2, 3.2, 0.6, side * 8.1), _sec(-2, 2, 2.2, 1, side * 8.2),
			_sec(6, 1.1, 1.2, 1.4, side * 7.65)], "hull", 0.63)
		_skin(d.parts[-1], [_sec(-16, 0.54, 0.72, 0.1, side * 9.14), _sec(-10, 0.46, 1, 0.54, side * 9.21),
			_sec(-4, 0.37, 0.63, 0.87, side * 9.12)], "metal")
	_loft(d, roof, "hull", Transform3D.IDENTITY, {"chamfer": 1.0, "section": "fore"})
	# A low, swept bridge cowl interrupts the ridgeline. The cap is
	# biased to port, leaving a narrow exposed ledge on its starboard side.
	_skin(d.parts[-1], [_sec(-26, 3.5, 2, 9.5), _sec(-21, 8, 5, 10.9),
		_sec(-15, 9, 4.6, 11), _sec(-7, 6, 1.7, 10.7)], "hull3", 0.72)
	_skin(d.parts[-1], [_sec(-23, 2, 1, 12, -1), _sec(-19, 4.4, 1.8, 13.7, -1),
		_sec(-12, 3.3, 1.2, 12.6, -1)], "hull2")
	# Sweep the roof saddles into the spine and down across the shoulders.
	for side: float in [-1, 1]:
		_skin(d.parts[-1], [_sec(-22.4, 2, 1, 8.4, side * 5.4), _sec(-18, 6.3, 3.9, 9.3, side * 6.5),
			_sec(-10, 6.8, 4, 9.1, side * 6.7), _sec(-4, 5.4, 4, 9, side * 6.2),
			_sec(4, 2.8, 2.4, 8.4, side * 5.1)], "hull", 0.73)
		_skin(d.parts[-1], [_sec(-6, 1.5, 1, 10.3, side * 2.9), _sec(-1, 3.4, 4.5, 11.3, side * 3.9),
			_sec(6, 4.3, 6.1, 12.3, side * 3.8), _sec(11, 3.8, 5, 12.85, side * 3.6),
			_sec(15, 2.7, 2.4, 11, side * 2.3)], "hull2", 0.67)
		_skin(d.parts[-1], [_sec(-6, 3.4, 1.5, 6.6, side * 8.78), _sec(-3, 5.1, 5.4, 6.9, side * 8.08),
			_sec(2, 4.2, 3.8, 7.5, side * 7.6), _sec(10, 1.4, 1.8, 8.2, side * 5.85)], "hull2", 0.73)
	_loft(d, hous, "hull", Transform3D.IDENTITY, {"chamfer": hc, "greeble": 16, "section": "aft"})
	_drive_cheeks(d.parts[-1])
	# Paired swept shoulders straddle the dorsal access run. Stand the
	# upper rails off the housing on two feet so the sky shows through.
	for side: float in [-1.0, 1.0]:
		_skin(d.parts[-1], [_sec(17, 2.1, 1.7, 9.1, side * 4.9), _sec(23, 4.8, 4.7, 11.4, side * 7.0),
			_sec(28, 4.1, 6.1, 12.7, side * 7.8), _sec(30, 3.5, 4.3, 11.8, side * 8.1)], "hull2", 0.55)
		_skin(d.parts[-1], [_sec(34, 3.3, 4.6, 11.9, side * 8.4), _sec(36, 3.8, 6.6, 13.0, side * 8.25),
			_sec(39, 3.7, 4.2, 11.9, side * 7.8), _sec(42, 2.8, 2.4, 10.0, side * 6.6)], "hull2", 0.55)
		_skin(d.parts[-1], [_sec(22, 2.6, 1.1, 12.4, side * 6.6), _sec(28, 3.2, 2.2, 15.3, side * 7.8),
			_sec(36.25, 3.1, 2.9, 16.2, side * 8.25), _sec(41, 2.9, 1.8, 14.7, side * 8.3),
			_sec(44, 2.3, 0.95, 13.0, side * 8.3)], "hull3", 0.63)
		_skin(d.parts[-1], [_sec(26, 0.4, 0.35, 14.65, side * 8.9),
			_sec(29, 0.5, 0.63, 15.52, side * 9.37), _sec(36, 0.52, 0.75, 16.15, side * 9.78),
			_sec(42.6, 0.43, 0.32, 13.85, side * 9.54)], "accent")
		for i in 6:
			var z := 29.2 + 1.08 * i
			var y := 16.52 + 0.163 * i
			var x := side * (7.86 + i * 0.06)
			_skin(d.parts[-1], [_sec(z, 1.65, 0.35, y, x),
				_sec(z + 0.65, 1.71, 0.43, y + 0.26, x)], "metal")
	# Livery: pale roof plates rimmed in orange, orange keel chamfers, black flanks
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var fu := "top_" + f
		var fl := "bottom_" + f
		_plate(d, roof, -44.0, -25.0, fu, -0.75, 0.75, 0.3, "metal", 1.0)
		_plate(d, roof, -45.5, 14.0, fu, 0.8, 0.98, 0.35, "accent", 1.0)
		_plate(d, body, -46.0, 14.0, fl, -0.9, 0.9, 0.3, "accent", ch)
		_plate(d, body, -46.5, -24.0, fu, -1.0, 1.0, 0.4, "accent", ch)
		_plate(d, body, -20.0, 12.0, f, -0.8, 0.5, 0.25, "hull2", ch)
		_plate(d, hous, 25.0, 39.0, fu, -0.9, 0.9, 0.3, "hull2", hc)
		_plate(d, hous, 25.0, 39.0, fl, -0.9, 0.9, 0.3, "accent", hc)
		_plate(d, hous, 25.0, 39.0, f, -0.8, 0.8, 0.3, "hull2", hc)
		# Top-side launcher boxes on the upper flanks, MCRN on their faces
		var bx := [_sec(-20, 4, 5, 7.0, 8.8 * side), _sec(-4, 4, 5, 7.0, 8.8 * side)]
		_loft(d, bx, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4})
		_riding_hood(d.parts[-1], side)
		_plate(d, bx, -19.0, -5.0, "top", -0.9, 0.9, 0.2, "hull3", 0.4)
		_text(d, "MCRN", Vector3(10.95 * side, 7.0, -12.0), Vector3(side, 0, 0), Vector3.UP, 2.2)
		_text(d, "72", hull_point(body, -10.2, f, -0.37, ch, 0.2), Vector3(side, 0, 0), Vector3.UP, 1.6)
		_box(d, Vector3(8.8 * side, 7.0, -20.2), Vector3(2.4, 2.4, 0.4), "dark")
		_tube(d, Vector3(8.8 * side, 7.0, -20.8))
		# Lower flank sponsons amidships
		var sp := [_sec(-5, 4, 5, -5.0, 8.8 * side), _sec(13, 4, 5, -5.0, 8.8 * side)]
		_loft(d, sp, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4})
		# Carry the cheek down around the belly and lean it back into
		# the drive housing. The thin return stripe follows the new chine.
		_skin(d.parts[-1], [_sec(-16, 1.4, 1.5, -6, side * 6.9), _sec(-8, 5.1, 4.6, -5.4, side * 8.05),
			_sec(-4, 6.4, 6.6, -5.6, side * 8.56), _sec(4, 7.3, 7.5, -5.65, side * 8.55),
			_sec(11, 6.8, 6.5, -5.3, side * 8.35), _sec(15, 5.1, 5.6, -4.7, side * 8.52),
			_sec(20, 2.8, 2.4, -3.55, side * 8.8)], "hull", 0.64)
		_skin(d.parts[-1], [_sec(-13, 1.1, 0.6, -5.5, side * 8.35), _sec(-8, 1.4, 1, -5.2, side * 10.12),
			_sec(-4, 1.4, 1.25, -5, side * 11.24), _sec(4, 1.2, 1.3, -5, side * 11.8),
			_sec(11, 1.3, 1.1, -4.7, side * 11.3), _sec(16, 1, 0.6, -4.2, side * 10.55)], "accent")
		_skin(d.parts[-1], [_sec(-7, 1, 1, -6.7, side * 10), _sec(2, 2.4, 2.5, -7.7, side * 10.64),
			_sec(9, 2.6, 2.3, -7.15, side * 10.47), _sec(17, 1.2, 1, -5.7, side * 9.82)], "hull2", 0.72)
		_plate(d, sp, -4.0, 12.0, f, -0.7, 0.7, 0.2, "accent", 0.4)
		# Twin antenna prongs off the nose
		_box(d, Vector3(3.2 * side, -0.8, -42.0), Vector3(1.4, 1.6, 4.0), "hull2")
		for py in [-0.4, -1.2]:
			_box(d, Vector3(3.2 * side, py, -47.0), Vector3(0.25, 0.25, 8.0), "metal")
		_light(d, Vector3(11.8 * side, 0.5, 30.0), "red" if side < 0 else "green", 0.5)
	_band(d, body, -47.0, -46.2, "accent", 0.2, ch)
	_band(d, hous, 22.0, 23.0, "accent", 0.3, hc)
	_band(d, hous, 39.0, 40.0, "hull3", 0.3, hc)
	_hatch(d, hull_point(body, 4.0, "bottom", 0.0, ch, 0.1), Vector3.DOWN, 3.0, 2.4, 0.3)
	_mast(d, hull_point(hous, 28.0, "top", 0.3, hc), 4.0, 0.2)
	_box(d, Vector3(0, -1.2, -47.1), Vector3(3.0, 1.2, 0.3), "dark")
	# Top-centre launcher hump: four doors in its front face
	var hump := [_sec(-3, 7, 5, 13.0), _sec(11, 7, 5, 13.0)]
	_loft(d, hump, "hull2", Transform3D.IDENTITY, {"chamfer": 0.35})
	_plate(d, hump, -2.0, 10.0, "top", -0.8, 0.8, 0.25, "hull3", 0.35)
	for tx in [-1.6, 1.6]:
		for ty in [12.0, 14.3]:
			_box(d, Vector3(tx, ty, -3.2), Vector3(1.9, 1.7, 0.4), "dark")
			_tube(d, Vector3(tx, ty, -3.8))
	# Drive: one big bell filling the housing's aft face
	_bell(d, Vector3(0, 1.0, 0), [[40.5, 10.8], [42.0, 11.0], [43.2, 8.6]], "hull2", Basis.IDENTITY, 16)
	_bell(d, Vector3(0, 1.0, 0), [[42.5, 6.8], [44.0, 7.8], [46.0, 9.0], [48.0, 9.8]], "engine", Basis.IDENTITY, 20)
	_ring(d, Vector3(0, 1.0, 0), [[45.0, 8.5], [45.8, 8.9]], "metal", Basis.IDENTITY, 20)
	_drive(d, Vector3(0, 1.0, 48.0), 8.5)
	_rcs_ring(d, body, [-34.0], 0.6, ["left", "right", "bottom"], ch)
	_rcs_ring(d, hous, [33.0], 0.8, ["top", "bottom", "left", "right"], hc)
	_light(d, Vector3(0, 12.7, 39.0), "white", 0.5)
	# PDCs: dorsal prow and chin mounts on short stalks, one atop the housing,
	# two on its lower chamfers
	_box(d, Vector3(0, 9.0, -30.0), Vector3(1.4, 1.6, 1.6), "hull2")
	_pdc(d, Vector3(0, 9.9, -30.0), Vector3.UP)
	_box(d, Vector3(0, -6.8, -36.0), Vector3(1.4, 1.8, 1.6), "hull2")
	_pdc(d, Vector3(0, -7.8, -36.0), Vector3.DOWN)
	_pdc(d, hull_point(hous, 36.0, "top", 0.0, hc, 0.3), Vector3.UP)
	for side in [-1.0, 1.0]:
		var fl := "bottom_left" if side < 0 else "bottom_right"
		var n: Vector3 = FACE_NORMALS[fl]
		var p := hull_point(hous, 36.0, fl, 0.0, hc, 0.0)
		_box(d, p + n * 0.8, Vector3(1.8, 1.6, 2.4), "hull2", false, Basis(Vector3.BACK, atan2(-n.x, n.y)))
		_pdc(d, p + n * 1.7, n)
	# Modules
	_module(d, "cic", "cic", "Ops Deck", Vector3(0, 3.0, -20.0), Vector3(6.0, 5.0, 8.0), 150.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Deck", Vector3(0, -2.0, -8.0), Vector3(12.0, 8.0, 12.0), 180.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, -1.0, 8.0), Vector3(12.0, 12.0, 10.0), 180.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 1.0, 20.0), Vector3(9.0, 9.0, 8.0), 250.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 1.0, 33.0), Vector3(12.0, 12.0, 12.0), 230.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -34.0), Vector3(9.0, 9.0, 4.0), 80.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 1.0, 33.0), Vector3(22.0, 22.0, 3.0), 80.0, true, 15.0)
	_module(d, "sensors", "sensors", "Prow Sensors", Vector3(0, 0, -43.0), Vector3(6.0, 5.0, 6.0), 70.0, true, 10.0)
	_module(d, "magazine", "magazine", "Dorsal Magazine", Vector3(0, 7.0, 2.0), Vector3(8.0, 5.0, 18.0), 130.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Flank Magazines", Vector3(0, 5.0, -14.0), Vector3(14.0, 4.0, 10.0), 110.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 3.5, -19.0))
	_crew(d, "pilot", Vector3(1.2, 3.0, -23.0))
	_crew(d, "gunner", Vector3(-1.2, 3.0, -23.0))
	_crew(d, "engineer", Vector3(0, 0, 19.0))
	_crew(d, "engineer", Vector3(2.0, -2.0, 8.0))
	_crew(d, "crew", Vector3(-2.0, -3.0, -8.0))
	_crew(d, "crew", Vector3(2.0, -3.0, -5.0))
	return d


## A low chin ahead of the upper pod and an overhanging hood. The outer
## flange follows the roof back down, framing the flat name panel.
static func _riding_hood(pod: Dictionary, s: float) -> void:
	_skin(pod, [_sec(-28.4, 1.7, 1.1, 3.82, 6.4 * s), _sec(-23.4, 3.6, 1.9, 4.3, 8.4 * s),
		_sec(-19, 5.7, 2.35, 4.53, 9.15 * s), _sec(-14, 5.4, 2.1, 4.52, 9.16 * s),
		_sec(-8, 4.5, 1.6, 4.7, 8.9 * s), _sec(-2.8, 2.8, 1.1, 5.12, 7.52 * s)], "hull", 0.7)
	_skin(pod, [_sec(-21.4, 3.3, 0.9, 9.41, 8.4 * s), _sec(-18.5, 5.5, 2.5, 9.96, 8.83 * s),
		_sec(-11, 6.3, 3.15, 10.26, 8.84 * s), _sec(-5.4, 5.4, 2.85, 10.08, 8.73 * s),
		_sec(-1, 4, 1.72, 9.46, 7.66 * s), _sec(5.8, 1.5, 1.42, 8.52, 5.74 * s)], "hull", 0.7)
	_skin(pod, [_sec(-19.5, 1, 0.71, 9.53, 10.64 * s), _sec(-16.1, 1.26, 1.16, 9.88, 11.5 * s),
		_sec(-9, 1.54, 1.23, 10.38, 11.74 * s), _sec(-5.3, 1.28, 1.03, 10.1, 11.33 * s),
		_sec(-1, 0.94, 0.55, 9.52, 9.46 * s)], "hull3", 0.61)
	# An inset and two different shoes return the hood to the chin.
	for z: float in [-18.05, -5.94]:
		var spread := 1.42 if z < -10 else 0.81
		_skin(pod, [_sec(z - spread, 1.2, 4.7, 6.85, 10.73 * s), _sec(z - 0.4, 2.1, 6.52, 7.2, 11.14 * s),
			_sec(z + 0.41, 2.2, 6.18, 7.25, 11.16 * s), _sec(z + spread, 1.3, 4.6, 7.2, 10.7 * s)], "hull2", 0.67)
		if z > -10:
			continue
		_skin(pod, [_sec(z - 0.28, 0.49, 1.64, 7, 12.22 * s),
			_sec(z + 0.28, 0.49, 1.64, 7, 12.22 * s)], "accent")
	_skin(pod, [_sec(-23.64, 0.62, 0.72, 4.41, s * 9.65), _sec(-20.24, 0.73, 1.07, 4.49, s * 11.54),
		_sec(-17.75, 0.36, 0.51, 4.48, s * 11.93)], "accent")
	_raceway(pod, Vector3(s * 11.96, 4.4, -19.5), Vector3(s * 11.3, 4.61, -9.2),
		Vector3(s, 0, 0), 0.96, 0.33, "metal", "hull2")


## Short outriggers carry a curved guard over the exposed return line.
## Clear the two side thruster seats at the centre of each housing.
static func _drive_cheeks(housing: Dictionary) -> void:
	for s: float in [-1, 1]:
		_skin(housing, [_sec(15.2, 1.8, 2.9, 4.6, 7.9 * s), _sec(23, 4.4, 6.4, 5.7, 11 * s),
			_sec(25, 4.6, 6.6, 5.94, 11.2 * s), _sec(27, 3.1, 4.8, 6.1, 11.05 * s)], "hull", 0.63)
		_skin(housing, [_sec(35.4, 3.5, 3.2, 6.63, 11.5 * s), _sec(37.2, 4, 5.82, 6.05, 11.9 * s),
			_sec(39.3, 4.34, 6.3, 5.96, 11.7 * s), _sec(42.8, 2.3, 3.9, 5, 9.82 * s)], "hull", 0.67)
		_skin(housing, [_sec(19, 0.93, 1.28, 5.8, 11.15 * s), _sec(25, 2.7, 3.21, 6.51, 13.8 * s),
			_sec(31.4, 2.56, 2.83, 6.96, 14.21 * s), _sec(38, 2.54, 3.22, 6.55, 13.9 * s),
			_sec(42.15, 1.17, 2.1, 5.85, 11.26 * s)], "hull2", 0.69)
		_skin(housing, [_sec(23.3, 0.52, 0.72, 6.31, 14.13 * s), _sec(26, 0.51, 1.1, 6.5, 15.22 * s),
			_sec(31.4, 0.62, 1.11, 6.95, 15.43 * s), _sec(37.2, 0.37, 0.41, 6.7, 15.16 * s)], "hull3")
		_raceway(housing, Vector3(11.64 * s, 5.35, 26.7), Vector3(11.64 * s, 5.35, 36.54),
			Vector3(s, 0, 0), 1.66, 0.48, "metal", "accent")
