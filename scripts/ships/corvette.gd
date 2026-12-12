extends ShipDefs
## MCRN Corvette-class light frigate (Tachi / Rocinante).


static func build() -> Dictionary:
	var d := _new_def("corvette", "Corvette-class Light Frigate", FACTION_MCRN, "strike", 46.0)
	d.description = "Fast-attack light frigate with a keel-mounted railgun and PDC outriggers. Brutally agile — the same class as the Tachi, later known as the Rocinante."
	d.names = ["MCRN Tachi", "MCRN Hecate", "MCRN Serrano", "MCRN Kestrel", "MCRN Sabre", "MCRN Raptor"]
	d.merge({"max_g": 12.0, "ang_accel": 0.9, "max_ang_vel": 1.1, "rcs_g": 0.8, "armor": 32.0,
		"torpedoes": 12, "mass_t": 1500.0, "ecm": 0.8})
	# Octagonal hull in four stepped sections: a faceted prow, the armored
	# shoulders carrying the PDC outriggers, a machinery waist and the boxy
	# engineering skirt over a squat drive bell.
	var ch := 0.58
	var fwd := [
		_sec(-22.0, 4.8, 4.0, -0.3), _sec(-19.6, 8.6, 7.4, -0.1), _sec(-14.0, 11.2, 9.9), _sec(-8.0, 11.8, 10.6),
	]
	var sh := [_sec(-8.4, 11.8, 10.6), _sec(-7.2, 12.0, 11.6), _sec(2.6, 12.0, 11.6), _sec(3.6, 11.0, 10.6)]
	var waist := [_sec(3.4, 10.4, 10.0), _sec(12.2, 10.4, 10.0)]
	var skirt := [_sec(11.9, 11.0, 10.6), _sec(12.8, 12.6, 12.2), _sec(19.4, 12.6, 12.2), _sec(20.6, 10.4, 10.0)]
	_section(d, "bow", "Flight Deck", "shoulders")
	_section(d, "shoulders", "Crew Deck", "waist")
	_section(d, "waist", "Engineering")
	_section(d, "skirt", "Drive Skirt", "waist")
	_in_section(d, "bow")
	_loft(d, fwd, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 10})
	_in_section(d, "shoulders")
	_loft(d, sh, "hull", Transform3D.IDENTITY, {"chamfer": ch})
	_in_section(d, "waist")
	_loft(d, waist, "hull2", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 34})
	_in_section(d, "skirt")
	_loft(d, skirt, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 8})
	_skirt_petals(d.parts[-1])
	_in_section(d, "")
	var diag := ["top_left", "top_right", "bottom_left", "bottom_right"]
	# Prow: black decks framed by orange on the outer facets and nose rim
	_band(d, fwd, -22.0, -21.2, "accent", 0.12, ch)
	for f in diag:
		_plate(d, fwd, -21.2, -8.6, f, -0.1, 0.94, 0.16, "accent", ch)
		_plate(d, fwd, -20.6, -8.6, f, -0.94, -0.12, 0.16, "hull2", ch)
		_plate(d, fwd, -15.5, -12.5, f, 0.1, 0.8, 0.24, "hull2", ch)
	for f in ["top", "bottom", "left", "right"]:
		_plate(d, fwd, -20.5, -8.8, f, -0.8, 0.8, 0.2, "hull2", ch)
	for f in ["left", "right"]:
		_plate(d, fwd, -20.8, -8.6, f, -0.28, 0.28, 0.28, "accent", ch)
		_bow_covers(d.parts[-1])
	for f in ["top", "bottom"]:
		_plate(d, fwd, -18.0, -12.8, f, -0.5, 0.5, 0.3, "hull3", ch)
	var sill := hull_point(fwd, -10.6, "top", 0.0, ch, 0.13)
	_hatch(d, sill, Vector3.UP, 2.4, 2.2, 0.3)
	d.parts[-1]["escape_hatch"] = Transform3D(Basis.IDENTITY, sill + Vector3.UP * 0.15)
	_tier(d, fwd, [[-20.4, 1.8, 0.2], [-19.4, 2.6, 0.7], [-15.4, 2.8, 0.7], [-14.6, 2.0, 0.2]], 1.0, "hull3",
		{"collide": false, "chamfer": 0.3})
	_box(d, Vector3(0, -0.3, -22.1), Vector3(2.2, 1.4, 0.4), "dark")
	# Sensor masts off the nose and a dorsal cable run back to the shoulders
	_plate(d, fwd, -21.0, -8.8, "top_left", -0.55, -0.25, 0.6, "hull2", ch)
	_sensor_boom(d, Vector3(-1.6, 1.2, -23.1), 4.8)
	_bell(d, Vector3(-1.6, 1.2, -26.6), [[-0.60, 0.018], [-0.18, 0.04],
		[0.18, 0.04], [0.60, 0.018]], "metal", Basis(Vector3.UP, PI * 0.5), 6)
	_sensor_boom(d, Vector3(1.6, 1.1, -22.9), 3.0)
	# Shoulders: grey chevron glacis, black deck with MCRN lettering, orange
	# armor pads on the flanks carrying the PDC outriggers
	for f in diag:
		_plate(d, sh, -6.6, 2.4, f, -0.92, 0.92, 0.18, "hull2", ch)
		# Carry the tether rail across the crew deck and the machinery
		# waist in two lengths so each ship section retains its own run.
		var rail := hull_point(sh, -2.08, f, -0.06, ch, 0.08)
		d.parts[-1]["tether"] = Transform3D(d.parts[-1].xf.basis, rail)
		_plate(d, sh, -6.6, -4.2, f, -0.92, 0.92, 0.26, "hull3", ch)
	for f in ["top", "bottom"]:
		_plate(d, sh, -6.5, 2.3, f, -0.9, 0.9, 0.18, "hull2", ch)
	_plate(d, sh, -7.6, -6.6, "top", -0.9, 0.9, 0.3, "hull3", ch)
	var letters := "MCRN"
	for i in letters.length():
		_text(d, letters[i], hull_point(sh, -4.6 + i * 1.9, "top", 0.0, ch, 0.08), Vector3.UP, Vector3.FORWARD, 1.35)
	for side in [-1.0, 1.0]:
		_text(d, "158", hull_point(sh, -2.0, "top", 0.72 * side, ch, 0.08), Vector3.UP, Vector3(side, 0, 0), 0.7)
		# The backing shoe sinks into the diagonal hull facets. Its outer
		# face stays flat for the lettering between two folded shoulders.
		var pad := [_sec(-7.76, 1.55, 3.7, 0, 5.38 * side), _sec(-7.16, 1.92, 5.48, 0, 5.67 * side),
			_sec(-6.0, 2.64, 7.48, 0, 5.78 * side), _sec(0.94, 2.64, 7.48, 0, 5.78 * side),
			_sec(2.31, 2.2, 6.34, 0, 5.73 * side), _sec(3.18, 1.64, 3.94, 0, 5.26 * side)]
		_loft(d, pad, "accent", Transform3D.IDENTITY, {"chamfer": 0.59, "collide": false})
		_shoulder_return(d.parts[-1], side)
		for sy: float in [-1, 1]:
			var n := Vector3(side, sy, 0).normalized()
			# Center on the pad's 45-degree face. Sink both flanges
			# clear of the breaks between that face and the flat sides.
			var root := Vector3(6.69 * side, 3.33 * sy, 0)
			_raceway(d.parts[-1], root + Vector3.FORWARD * 5.97, root + Vector3.BACK * 0.91,
				n, 1.19, 0.41, "accent", "hull2")
			d.parts[-1].raceways[-1]["split_clips"] = true
		var f := "left" if side < 0 else "right"
		_plate(d, pad, -5.32, 0.92, f, -0.75, 0.75, 0.15, "hull2", 0.59)
		_text(d, "NAVY", hull_point(pad, -0.5, f, 0.0, 0.59, 0.06), Vector3(side, 0, 0), Vector3.UP, 0.8)
	# Waist: machinery bay with orange side panels and the lower airlock
	for f in ["left", "right"]:
		_plate(d, waist, 4.2, 11.4, f, -0.8, 0.8, 0.2, "accent", ch)
		_plate(d, waist, 6.0, 9.0, f, -0.5, 0.5, 0.3, "hull2", ch)
	_plate(d, waist, 3.8, 6.6, "top", -0.4, 0.4, 0.2, "accent", ch)
	_plate(d, waist, 7.0, 11.8, "top", -0.7, 0.7, 0.4, "hull3", ch)
	_hatch(d, hull_point(waist, 7.5, "bottom", 0.0, ch, 0.12), Vector3.DOWN, 2.6, 2.2, 0.3)
	for f in diag:
		_plate(d, waist, 4.0, 11.6, f, -0.3, 0.3, 0.33, "hull2", ch)
		var rail := hull_point(waist, 7.8, f, 0.0, ch, 0.23)
		d.parts[-1]["tether"] = Transform3D(d.parts[-1].xf.basis, rail)
		var tp := hull_point(waist, 7.4, f, 0.75, ch, 0.9)
		# Rolled pressure jackets. The dished ends sit back from the
		# protective hoops, with a flush socket inside each rim.
		_bell(d, tp, [[-3.19, 0.22], [-3.14, 0.4], [-3.04, 0.54], [-2.92, 0.61],
			[-2.81, 0.62], [2.81, 0.62], [2.92, 0.61], [3.04, 0.54],
			[3.14, 0.4], [3.19, 0.22]], "accent", Basis.IDENTITY, 22)
		d.parts[-1]["smooth_sweep"] = true
		d.parts[-1]["saddle"] = FACE_NORMALS[f] * 0.9
		for end: float in [-1.0, 1.0]:
			var cap := Basis(Vector3.UP, PI if end < 0 else 0.0)
			_bell(d, tp, [[2.76, 0.615], [2.79, 0.647], [2.87, 0.647], [2.92, 0.6]], "metal", cap, 22)
			_bell(d, tp, [[3.154, 0.24], [3.203, 0.24], [3.226, 0.19]], "hull2", cap, 16)
			_bell(d, tp, [[3.221, 0.12], [3.249, 0.11]], "metal", cap, 6)
	# Engineering skirt: black block with an orange spine stripe
	for f in ["top", "bottom", "left", "right"]:
		_plate(d, skirt, 13.4, 18.8, f, -0.85, 0.85, 0.16, "hull2", ch)
		_plate(d, skirt, 12.9, 19.3, f, -0.3, 0.3, 0.24, "accent", ch)
	_band(d, skirt, 12.8, 13.3, "hull3", 0.14, ch)
	_band(d, skirt, 18.9, 19.4, "hull3", 0.14, ch)
	# Drive: banded Epstein bell hung from the skirt on struts
	_bell(d, Vector3.ZERO, [[20.2, 4.4], [20.7, 3.4], [20.74, 2.94],
		[20.93, 2.96], [20.99, 2.70]], "hull2", Basis.IDENTITY, 24)
	_bell(d, Vector3.ZERO, [[20.8, 2.7], [21.4, 3.0], [22.2, 3.5], [23.2, 4.2], [24.3, 4.8]], "engine", Basis.IDENTITY, 24)
	for rz in [[21.6, 3.12], [22.6, 3.8], [23.6, 4.45]]:
		_ring(d, Vector3.ZERO, [[rz[0] - 0.22, rz[1] + 0.06], [rz[0] + 0.22, rz[1] + 0.14]], "metal", Basis.IDENTITY, 24)
	_ring(d, Vector3.ZERO, [[24.1, 4.78], [24.4, 4.92]], "metal", Basis.IDENTITY, 24)
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		var dir := Vector3(cos(a), sin(a), 0)
		_strip(d, dir * 4.8 + Vector3(0, 0, 20.4), dir * 3.79 + Vector3(0, 0, 22.45), dir, 0.3, 0.35, "metal")
		# Spread each foot into the skirt, with a second ferrule over
		# the joint at the bell. Both ride the original brace.
		var brace: Dictionary = d.parts[-1]
		_skin(brace, [_sec(-1.46, 0.74, 0.82), _sec(-1.04, 0.6, 0.72),
			_sec(-0.86, 0.38, 0.44)], "cover_hull", 0.52)
		_skin(brace, [_sec(0.87, 0.38, 0.43), _sec(1.14, 0.48, 0.55)], "cover_hull2", 0.38)
	_drive(d, Vector3(0, 0, 24.3), 4.0)
	# Keel railgun: runs the length of the keel and fires from under the nose
	_bell(d, Vector3(0, -1.3, -22.0), [[-0.9, 0.55], [0.4, 0.62]], "metal", Basis.IDENTITY, 10)
	_railgun(d, "keel", Vector3(0, -1.3, -23.0), Vector3.FORWARD, RAIL_LIGHT, Vector3(0, -2.4, -9.5), Vector3(1.8, 1.8, 26), 140.0)
	# PDCs: nose pair, shoulder outriggers, dorsal and ventral waist mounts
	for side in [-1.0, 1.0]:
		_box(d, Vector3(5.6 * side, 0.3, -16.0), Vector3(1.0, 1.4, 1.6), "hull2")
		_pdc(d, Vector3(6.3 * side, 0.3, -16.0), Vector3(side, 0.25, 0))
		_box(d, Vector3(7.8 * side, 0.0, -3.0), Vector3(2.2, 1.2, 1.8), "hull2", true)
		_box(d, Vector3(7.3 * side, 0.0, -3.0), Vector3(1.0, 2.6, 1.0), "hull3")
		_pdc(d, Vector3(9.2 * side, 0.0, -3.0), Vector3(side, 0, 0))
		_light(d, Vector3(8.0 * side, 0.9, -2.0), "red" if side < 0 else "green", 0.3)
	for sy in [1.0, -1.0]:
		_box(d, Vector3(0, 5.1 * sy, 8.5), Vector3(1.4, 1.6, 1.6), "hull2")
		_pdc(d, Vector3(0, 6.0 * sy, 8.5), Vector3(0, sy, 0))
	# Torpedo tubes in the shoulder glacis
	for side in [-1.0, 1.0]:
		_box(d, Vector3(3.3 * side, 3.9, -7.7), Vector3(1.3, 1.3, 0.6), "dark")
		_tube(d, Vector3(3.3 * side, 3.9, -8.2))
	# Control thrusters, lights
	_rcs_ring(d, fwd, [-19.5], 0.35, ["top", "bottom", "left", "right"], ch)
	_rcs_ring(d, skirt, [14.2], 0.45, ["top", "bottom", "left", "right"], ch)
	_light(d, hull_point(skirt, 18.0, "top", 0.0, ch, 0.3), "white", 0.3)
	# Modules
	_module(d, "cic", "cic", "Ops Deck", Vector3(0, 1.0, -14.0), Vector3(4.0, 4.0, 7.0), 120.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Deck", Vector3(0, -0.8, -2.5), Vector3(6.0, 5.4, 7.0), 150.0, false, 15.0)
	_module(d, "shop", "compartment", "Machine Shop", Vector3(0, -0.5, 5.4), Vector3(5.6, 6.0, 4.6), 150.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0.2, 9.8), Vector3(5.0, 5.2, 4.4), 160.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0, 16.6), Vector3(5.4, 6.0, 5.0), 180.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -19.5), Vector3(4.0, 4.0, 3.0), 70.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 14.2), Vector3(8.0, 10.0, 2.5), 70.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Mast", Vector3(-1.8, 1.6, -21.0), Vector3(1.8, 1.8, 9.0), 60.0, true, 10.0)
	_module(d, "magazine", "magazine", "Torpedo Magazine", Vector3(0, 3.0, -5.5), Vector3(5.0, 2.6, 6.0), 100.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 1.4, -12.5))
	_crew(d, "pilot", Vector3(0.8, 1.2, -15.8))
	_crew(d, "gunner", Vector3(-0.8, 1.2, -14.2))
	_crew(d, "engineer", Vector3(0.8, 0.5, 8.0))
	_crew(d, "crew", Vector3(-1.0, -1.0, 4.6))
	return d


## The telescoping tubes nest into a boot which overlaps the bow
## chamfer. Keep the terminal and cross-yard at their original stations.
static func _sensor_boom(d: Dictionary, foot: Vector3, length: float) -> void:
	_loft(d, [_sec(0.0, 0.39, 0.39), _sec(0.15, 0.62, 0.62), _sec(0.78, 0.7, 0.7),
		_sec(1.46, 0.92, 0.82)], "hull2", Transform3D(Basis.IDENTITY, foot), {"collide": false, "chamfer": 0.6})
	_bell(d, foot, [[-length, 0.034], [-length + 0.47, 0.046], [-length + 0.51, 0.075],
		[-length * 0.4, 0.081], [-length * 0.4 + 0.09, 0.114],
		[-0.37, 0.124], [-0.27, 0.183], [0.05, 0.185]], "metal", Basis.IDENTITY, 8)
	_skin(d.parts[-1], [_sec(-0.17, 0.44, 0.44), _sec(-0.08, 0.44, 0.44)], "cover_accent", 0.61)


## A recessed bed and three replaceable covers along the back of the
## bow stripe. Seat each part against the taper of the existing plate.
## All pieces use the parent section and leave the contact hull intact.
static func _bow_covers(plate: Dictionary) -> void:
	var cuts := [-13.93, -12.74, -10.16, -8.68]
	var bed := []
	for z: float in [cuts[0], cuts[-1]]:
		var p := _plate_top(plate, z)
		bed.append(_sec(z, p.x * 0.97, 0.042, p.y + 0.003))
	_skin(plate, bed, "hull2")
	for i in cuts.size() - 1:
		var a: float = cuts[i] + 0.018
		var b: float = cuts[i + 1] - 0.018
		var rim := []
		for z: float in [a, a + 0.044, b - 0.044, b]:
			var p := _plate_top(plate, z)
			var drop := 0.036 if z == a or z == b else 0.0
			rim.append(_sec(z, p.x * 0.92 - 2.0 * drop, 0.086 - drop, p.y + 0.052 - drop * 0.5))
		_skin(plate, rim, "cover_accent", 0.81)
		for z: float in [a + 0.114, b - 0.114]:
			var p := _plate_top(plate, z)
			if i == 1:
				# A folding grip at each end of the long centre panel.
				_skin(plate, [_sec(z - 0.063, 0.47, 0.026, p.y + 0.099),
					_sec(z + 0.063, 0.47, 0.026, p.y + 0.099)], "dark", 0.65)
				_skin(plate, [_sec(z - 0.023, 0.38, 0.025, p.y + 0.15),
					_sec(z + 0.023, 0.38, 0.025, p.y + 0.15)], "metal", 0.8)
			for side: float in [-1.0, 1.0]:
				if i == 1:
					_skin(plate, [_sec(z - 0.042, 0.057, 0.061, p.y + 0.13, side * 0.176),
						_sec(z + 0.042, 0.057, 0.061, p.y + 0.13, side * 0.176)], "hull2", 0.48)
				var x := (p.x * 0.46 - 0.104) * side
				var seat := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(x, p.y, z))
				seat.basis = seat.basis.rotated(Vector3.UP, z * side)
				# The washer disappears into the paint. The hexagonal
				# head sits inside its lip, slightly proud of the panel.
				plate.skins.append({"xf": plate.xf * seat, "mat": "metal", "chamfer": 0.0, "round": 10,
					"sections": [_sec(0.086, 0.092, 0.092), _sec(0.104, 0.084, 0.084)]})
				plate.skins.append({"xf": plate.xf * seat, "mat": "metal", "chamfer": 0.0, "round": 6,
					"sections": [_sec(0.098, 0.061, 0.061), _sec(0.119, 0.053, 0.053)]})


static func _plate_top(plate: Dictionary, z: float) -> Vector2:
	var size := hull_extent(plate.sections, z)
	return Vector2(size[0], size[2] + size[1] * 0.5)


## The orange shoe folds into a narrow stepped return, with a handhold
## and two hinges set into the edge facing the machinery waist.
static func _shoulder_return(pad: Dictionary, s: float) -> void:
	_skin(pad, [_sec(0.98, 0.43, 4.54, 0, s * 7.03), _sec(1.23, 0.62, 5.25, 0, s * 7.15),
		_sec(1.79, 0.57, 4.98, 0, s * 7.09), _sec(2.66, 0.42, 3.41, 0, s * 6.21)], "cover_accent", 0.56)
	_skin(pad, [_sec(1.34, 0.18, 2.15, -0.13, s * 7.4), _sec(1.72, 0.19, 2.08, -0.13, s * 7.36)], "dark")
	_skin(pad, [_sec(1.49, 0.09, 1.25, -0.13, s * 7.61), _sec(1.58, 0.09, 1.25, -0.13, s * 7.61)], "metal", 0.61)
	for edge: float in [-1, 1]:
		_skin(pad, [_sec(1.42, 0.24, 0.17, -0.13 + 0.58 * edge, s * 7.52),
			_sec(1.65, 0.24, 0.17, -0.13 + 0.58 * edge, s * 7.52)], "cover_hull3")
		_skin(pad, [_sec(1.14, 0.33, 0.46, 1.82 * edge, s * 7.26), _sec(1.6, 0.49, 0.44, 1.78 * edge, s * 7.27),
			_sec(2.07, 0.42, 0.38, 1.68 * edge, s * 6.98)], "cover_hull2", 0.47)
		_skin(pad, [_sec(1.26, 0.16, 0.16, 1.81 * edge, s * 7.46),
			_sec(1.72, 0.16, 0.16, 1.78 * edge, s * 7.47)], "metal", 0.71)
	# Turn the leading edge of the shoe back toward the flight deck.
	_skin(pad, [_sec(-7.8, 0.45, 2.93, 0, s * 5.91), _sec(-6.49, 0.84, 5.05, 0, s * 6.97),
		_sec(-5.81, 0.72, 4.74, 0, s * 7.08), _sec(-5.48, 0.42, 3.82, 0, s * 7.02)], "cover_hull2", 0.6)
	_skin(pad, [_sec(-6.46, 0.33, 2.67, 0.07, s * 7.31), _sec(-5.96, 0.31, 2.73, 0.07, s * 7.36)], "cover_accent")


## Four flared shields overlap the aft bevel. Stop short of the bell
## struts so a strip of the illuminated inner flange remains visible.
static func _skirt_petals(skirt: Dictionary) -> void:
	for sx: float in [-1, 1]:
		for sy: float in [-1, 1]:
			var frame := Transform3D(Basis(Vector3.BACK, atan2(-sx, sy)), Vector3.ZERO)
			_skin(skirt, [_sec(18.81, 2.45, 0.35, 6.2), _sec(19.32, 3.65, 0.64, 6.32),
				_sec(20.13, 3.87, 1, 6.02), _sec(20.91, 3.63, 0.86, 5.46),
				_sec(21.21, 3.08, 0.35, 5.13)], "cover_hull2", 0.62)
			skirt.skins[-1].xf = frame
			_skin(skirt, [_sec(19.36, 2.18, 0.22, 6.63), _sec(20.1, 2.74, 0.24, 6.55),
				_sec(20.94, 2.38, 0.2, 5.88)], "cover_hull", 0.62)
			skirt.skins[-1].xf = frame
			for edge: float in [-1, 1]:
				_skin(skirt, [_sec(19.64, 0.19, 0.14, 6.72, edge * 0.89),
					_sec(20.09, 0.21, 0.18, 6.7, edge * 0.92), _sec(20.69, 0.16, 0.13, 6.23, edge * 0.88)], "metal")
				skirt.skins[-1].xf = frame
