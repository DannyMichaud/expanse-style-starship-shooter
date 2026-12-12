extends ShipDefs
## Jovian Free Syndicate Crucible-class Broadside Cruiser — heavy twin-hull industrial catamaran.


static func build() -> Dictionary:
	var d := _new_def("crucible", "Crucible-class Broadside Cruiser", FACTION_JOVIAN, "escort", 220.0)
	d.description = "Twin-hull Ganymede catamaran cruiser linked by a heavily armored reactor bridge. Packs four traversing coilgun turrets for crushing broadside fire and thick slag-composite armor plating."
	d.names = ["JFS Crucible", "JFS Smelter", "JFS Europa Forge", "JFS Kiln", "JFS Io Hammer", "JFS Orebreaker"]
	d.merge({"max_g": 6.5, "ang_accel": 0.16, "max_ang_vel": 0.28, "rcs_g": 0.28, "armor": 135.0,
		"torpedoes": 24, "mass_t": 72000.0, "ecm": 0.65})
	# Central cross-bridge + twin colossal parallel armored hulls (separated by 52m!)
	var center := [_sec(-32.0, 44.0, 28.0), _sec(38.0, 46.0, 30.0), _sec(54.0, 38.0, 26.0)]
	_section(d, "center", "Reactor Cross-Bridge")
	_section(d, "port_hull", "Port Armament Hull", "center", 2.4)
	_section(d, "stbd_hull", "Starboard Armament Hull", "center", 2.4)
	_in_section(d, "center")
	_loft(d, center, "hull2", Transform3D.IDENTITY, {"chamfer": 0.14, "greeble": 28})
	_band(d, center, -6.0, -4.5, "accent", 0.8, 0.14)
	_band(d, center, 26.0, 29.0, "stripe", 0.8, 0.14)
	for f in ["top", "bottom"]:
		_plate(d, center, 12.0, 50.0, f, -0.7, 0.7, 1.0, "hull", 0.14)
	# Armoured bridge forward of the dorsal turret: a raised block with a lit visor.
	var br := _tier(d, center, [[-31.0, 18.0, 0.5], [-28.0, 24.0, 6.0], [-10.0, 26.0, 6.5], [-6.0, 18.0, 1.0]], 1.0, "hull",
		{"chamfer": 0.25})
	_strip(d, Vector3(-9.0, 18.6, -28.6), Vector3(9.0, 18.6, -28.6), Vector3(0, 0.3, -1), 0.3, 1.2, "window")
	_plate(d, br, -27.0, -11.0, "top", -0.6, 0.6, 0.6, "hull3", 0.25)
	_text(d, "JFS", Vector3(0, 7.0, -32.2), Vector3.FORWARD, Vector3.UP, 4.0)
	# Heavy dorsal & ventral turrets on the cross-bridge
	_railgun(d, "turret", Vector3(0, 16.5, 4.0), Vector3.UP, RAIL_MEDIUM, Vector3(0, 20.0, 4.0), Vector3(14, 8, 24), 340.0)
	_railgun(d, "turret", Vector3(0, -16.5, 4.0), Vector3.DOWN, RAIL_MEDIUM, Vector3(0, -20.0, 4.0), Vector3(14, 8, 24), 340.0)
	for side: float in [-1.0, 1.0]:
		_in_section(d, "port_hull" if side < 0 else "stbd_hull")
		var hull := [
			_sec(-110.0, 16.0, 20.0, 0.0, side * 32.0),
			_sec(-96.0, 24.0, 28.0, 0.0, side * 32.0),
			_sec(80.0, 26.0, 30.0, 0.0, side * 32.0),
			_sec(100.0, 22.0, 26.0, 0.0, side * 32.0),
		]
		_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.16, "greeble": 32})
		_outrigger(d.parts[-1], side)
		var outer := "left" if side < 0 else "right"
		var inner := "right" if side < 0 else "left"
		# Ram armour over the bow: stepped slabs, chevrons on the face.
		var ram := [_sec(-117.0, 12.0, 15.0, 0.0, side * 32.0), _sec(-111.0, 20.0, 24.0, 0.0, side * 32.0),
			_sec(-98.0, 27.4, 31.4, 0.0, side * 32.0), _sec(-92.0, 27.4, 31.4, 0.0, side * 32.0)]
		_loft(d, ram, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "collide": true})
		_chevrons(d, Vector3(side * 32.0, -5.6, -117.15), Vector3.FORWARD, Vector3.RIGHT, 11.0, 2.2, 7)
		# Layered armour belts down the flanks and over the deck.
		_plate(d, hull, -88.0, -34.0, outer, -0.75, 0.75, 1.4, "hull3", 0.16)
		_plate(d, hull, -30.0, 28.0, outer, -0.8, 0.55, 1.2, "hull2", 0.16)
		_plate(d, hull, 32.0, 76.0, outer, -0.75, 0.75, 1.4, "hull3", 0.16)
		_plate(d, hull, -90.0, -56.0, "top", -0.8, 0.8, 0.9, "hull2", 0.16)
		_plate(d, hull, -50.0, 10.0, "top", -0.7, 0.7, 0.8, "hull3", 0.16)
		_plate(d, hull, -60.0, 40.0, "bottom", -0.7, 0.7, 0.8, "hull2", 0.16)
		_band(d, hull, -80.0, -78.5, "accent", 0.9, 0.16)
		_band(d, hull, -20.0, -17.0, "stripe", 0.9, 0.16)
		_band(d, hull, 78.0, 79.5, "accent", 0.9, 0.16)
		_windows(d, hull, -86.0, 70.0, [0.42, 0.12], 0.7, 0.16, int(side + 2.0))
		_text(d, "JFS", hull_point(hull, -60.0, outer, 0.5, 0.16, 1.5), Vector3(side, 0, 0), Vector3.UP, 4.2)
		_text(d, "07" if side < 0 else "70", hull_point(hull, 50.0, outer, 0.45, 0.16, 1.5), Vector3(side, 0, 0), Vector3.UP, 4.2)
		# Heat radiators on the hull's back aft; feed pipes down its inner flank.
		var rt := hull_point(hull, 46.0, "top", 0.0, 0.16, 0.0)
		_radiator(d, rt, Vector3.UP, Vector3.BACK, 9, 3.4, 5.5, 13.0)
		for py: float in [5.0, -5.0]:
			var ip := hull_point(hull, 0.0, inner, py / 15.0, 0.16, 0.9)
			_bell(d, Vector3(ip.x, ip.y, 0.0), [[-88.0, 0.9], [78.0, 0.9]], "metal", Basis.IDENTITY, 8)
		# Forward & aft structural cross-trusses tying the twin hulls together!
		_truss(d, Vector3(0.0, 0.0, -78.0), Vector3(side * 22.0, 0.0, -78.0), Vector3(0, 1, 0), 6.0, 1.2, 6.0)
		_truss(d, Vector3(0.0, 0.0, 74.0), Vector3(side * 22.0, 0.0, 74.0), Vector3(0, 1, 0), 6.0, 1.2, 6.0)
		# Broadside flank coilgun turret on each outer hull!
		_railgun(d, "turret", Vector3(side * 46.0, 0.0, -28.0), Vector3(side, 0, 0), RAIL_MEDIUM,
			Vector3(side * 49.0, 0.0, -28.0), Vector3(14, 8, 24), 340.0)
		# Twin drive bells per hull (4 total!)
		for sy: float in [-1.0, 1.0]:
			var dp := Vector3(side * 32.0, sy * 7.5, 0.0)
			_bell(d, dp, [[96.0, 7.6], [100.0, 8.0], [101.0, 7.0]], "hull2", Basis.IDENTITY, 16)
			_bell(d, dp, [[99.0, 6.6], [105.0, 8.2], [112.0, 9.5]], "engine", Basis.IDENTITY, 16)
			_ring(d, dp, [[106.0, 8.5], [107.0, 8.7]], "metal", Basis.IDENTITY, 16)
			_drive(d, dp + Vector3(0, 0, 112.0), 8.2)
		# Bow torpedo racks
		for ty: float in [-5.0, 5.0]:
			_box(d, Vector3(side * 32.0, ty, -112.0), Vector3(3.6, 3.6, 1.0), "dark")
			_tube(d, Vector3(side * 32.0, ty, -113.0))
		# 6 PDCs per hull (12 total!)
		_pdc(d, Vector3(side * 45.0, 9.0, -82.0), Vector3(side, 0.4, -0.2))
		_pdc(d, Vector3(side * 45.0, -9.0, -82.0), Vector3(side, -0.4, -0.2))
		_pdc(d, Vector3(side * 32.0, 16.0, -45.0), Vector3.UP)
		_pdc(d, Vector3(side * 32.0, -16.0, -45.0), Vector3.DOWN)
		_pdc(d, Vector3(side * 45.0, 8.0, 58.0), Vector3(side, 0.3, 0.3))
		_pdc(d, Vector3(side * 45.0, -8.0, 58.0), Vector3(side, -0.3, 0.3))
		_light(d, Vector3(side * 46.0, 12.0, -94.0), "red" if side < 0 else "green", 1.4)
	_in_section(d, "center")
	_light(d, Vector3(0, 17.0, 38.0), "white", 1.4)
	# Modules & crew
	_module(d, "cic", "cic", "Armored Bridge", Vector3(0, 4.0, -14.0), Vector3(18, 12, 20), 460.0, false, 25.0)
	_in_section(d, "")
	_module(d, "quarters", "compartment", "Port Habitation", Vector3(-32.0, 0.0, -30.0), Vector3(16, 18, 42), 540.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Stbd Habitation", Vector3(32.0, 0.0, -30.0), Vector3(16, 18, 42), 540.0, false, 15.0)
	_in_section(d, "center")
	_module(d, "reactor", "reactor", "Twin He-3 Reactors", Vector3(0, 0.0, 22.0), Vector3(26, 20, 26), 720.0, false, 60.0)
	_module(d, "drive", "drive", "Industrial Drives", Vector3(0, 0.0, 82.0), Vector3(76, 24, 24), 760.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -96.0), Vector3(76, 24, 14), 250.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 92.0), Vector3(76, 24, 14), 250.0, true, 15.0)
	_module(d, "sensors", "sensors", "Bridge Array", Vector3(0, 15.0, -26.0), Vector3(18, 6, 12), 220.0, true, 10.0)
	_in_section(d, "")
	_module(d, "magazine", "magazine", "Port Magazine", Vector3(-32.0, 0.0, -78.0), Vector3(14, 14, 24), 380.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Magazine", Vector3(32.0, 0.0, -78.0), Vector3(14, 14, 24), 380.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 5.0, -12.0))
	_crew(d, "pilot", Vector3(4.0, 4.0, -18.0))
	_crew(d, "gunner", Vector3(-4.0, 4.0, -16.0))
	_crew(d, "gunner", Vector3(-6.0, 2.0, -8.0))
	_crew(d, "engineer", Vector3(0, 4.0, 22.0))
	_crew(d, "engineer", Vector3(8.0, -2.0, 28.0))
	_crew(d, "crew", Vector3(-32.0, 0.0, -30.0))
	_crew(d, "crew", Vector3(32.0, 0.0, -30.0))
	_crew(d, "crew", Vector3(0, -4.0, 4.0))
	return d


## Reinforce each end of the existing transverse trusses. The lower
## chords meet at the centerline, so a broken hull takes its own half.
static func _crosshead(hull: Dictionary, s: float, z: float) -> void:
	var seat := Transform3D(axes(Vector3.FORWARD * s, Vector3.RIGHT * s), Vector3(0, 0, z))
	_skin(hull, [_sec(0, 6.1, 4.5, -3), _sec(3, 4.2, 3.1, -3),
		_sec(13, 4.2, 3.1, -3), _sec(21, 10, 6, -3)], "hull2")
	hull.skins[-1].xf = seat
	_skin(hull, [_sec(0, 2.6, 1.8, -5), _sec(14, 1.75, 1.34, -4.5),
		_sec(20, 4.9, 2.23, -5.4)], "metal")
	hull.skins[-1].xf = seat
	_skin(hull, [_sec(13, 5, 9, 1), _sec(17, 8, 16, 1),
		_sec(23, 17, 22)], "hull", 0.34)
	hull.skins[-1].xf = seat
	for d: float in [1, 14.5]:
		_skin(hull, [_sec(d, 7, 13, 0.8), _sec(d + 1.5, 7, 13, 0.8)], "hull3")
		hull.skins[-1].xf = seat
		_skin(hull, [_sec(d + 0.2, 7.18, 13.18, 0.8),
			_sec(d + 0.7, 7.18, 13.18, 0.8)], "stripe")
		hull.skins[-1].xf = seat
	for i in 3:
		var u := 2.5 + i * 3.7
		_skin(hull, [_sec(u, 1.6, 1.4, 0.1), _sec(u + 3.6, 1.6, 1.4, -3.5)], "metal", 0)
		hull.skins[-1].xf = seat
	if z > 0:
		_skin(hull, [_sec(0, 4.4, 3, 7), _sec(8, 4.4, 3, 7),
			_sec(14, 6.5, 3.4, 7)], "hull3")
		hull.skins[-1].xf = seat


## Two unequal banks of sloped plating overlap the lower cheek. The
## service spaces in the center open onto different sides of the ship.
static func _outrigger(hull: Dictionary, s: float) -> void:
	_crosshead(hull, s, -78)
	_crosshead(hull, s, 74)
	var x := 32 * s
	for h: float in [-1, 1]:
		_skin(hull, [_sec(-113, 5, 3, 9 * h, x + 5 * s), _sec(-102, 9, 7.4, 13 * h, x + 6 * s),
			_sec(-95, 9.5, 8.6, 14 * h, x + 7 * s), _sec(-74, 5, 4, 13.4 * h, x + 7 * s)],
			"hull", 0.58)
		_skin(hull, [_sec(-107, 1.5, 1.7, 14 * h, x + 6 * s), _sec(-97, 4, 2, 18 * h, x + 7 * s),
			_sec(-81, 2.7, 2, 16 * h, x + 7 * s)], "hull3")
		_skin(hull, [_sec(-89, 9, 3.4, 15.3 * h, x - 3 * s),
			_sec(-78, 14.3, 9.3, 16 * h, x - 2 * s),
			_sec(-62, 13.8, 8.7, 16.2 * h, x - 2 * s),
			_sec(-51, 7, 3, 14 * h, x - 3 * s)], "hull2")
		_skin(hull, [_sec(-83, 9, 2.1, 18 * h, x - 2 * s), _sec(-77, 8.7, 2.6, 20 * h, x - 2 * s),
			_sec(-63, 8, 2.4, 20 * h, x - 2 * s)], "hull3")
		_raceway(hull, Vector3(x - 3 * s, h * 21.2, -77), Vector3(x - 3 * s, h * 21.1, -63),
			Vector3.UP * h, 3.1, 1.22, "hull", "stripe")
	# Keep the outer side windows and their armor shutters exposed.
	_skin(hull, [_sec(-70, 4.75, 3, -11, 42 * s), _sec(-54, 8, 7, -13, 44 * s),
		_sec(-26, 6.45, 9, -15, 44 * s), _sec(-2, 4.45, 4, -14, 42 * s)], "hull3")
	_skin(hull, [_sec(-46, 2.7, 2, -16, 44 * s), _sec(-28, 4.7, 3, -19, 44 * s),
		_sec(-13, 4.4, 2, -17, 43 * s)], "hull2")
	_skin(hull, [_sec(-15, 7, 4, -13, 41 * s), _sec(15, 8, 12, -15, 42 * s),
		_sec(38, 9, 12, -15, 42 * s), _sec(49, 4, 5, -13, 41 * s)], "hull")
	_raceway(hull, Vector3(42 * s, -20.96, 15), Vector3(42 * s, -20.96, 38),
		Vector3.DOWN, 4.8, 1.39, "metal", "hull2")
	_skin(hull, [_sec(-30, 10, 3, 14, x), _sec(-20, 21, 8, 16, x),
		_sec(1, 18, 9, 16.5, x), _sec(18, 11, 4, 15, x)], "hull", 0.55)
	var deck := Vector3(x + 2 * s, 20.48, -9.6)
	var under := Vector3(x - 5 * s, -15.39, 4 * s)
	hull.inspection_walks = [{"xf": Transform3D(Basis.IDENTITY, deck), "span": 27, "glazed": false},
		{"xf": Transform3D(Basis(Vector3.BACK, PI), under), "span": 49, "glazed": false}]
	if s < 0:
		_skin(hull, [_sec(-37, 7, 5, -15, x - 3), _sec(-26, 11, 9, -17, x - 2),
			_sec(14, 9, 16, -20, x - 2), _sec(29, 6, 5, -16, x - 2)], "hull3")
		_skin(hull, [_sec(-27, 7, 1.7, -21, x - 2), _sec(13, 6, 3, -27, x - 2)], "hull2")
		for i in 9:
			var z := -22.0 + 3.8 * i
			var y := -22.4 - 0.16 * (z + 22)
			_skin(hull, [_sec(z, 4.8, 1, y, x - 2),
				_sec(z + 2, 4.6, 1, y - 1.8, x - 2)], "metal", 0.6)
	else:
		var cx := x + 2.7
		_skin(hull, [_sec(-35, 3, 3, -15, cx), _sec(-29, 7, 7, -21, cx),
			_sec(-24, 10, 10, -21, cx), _sec(3, 10, 10, -21, cx),
			_sec(11, 5, 5, -21, cx), _sec(16, 4.4, 4.4, -15, cx)], "hull3")
		hull.skins[-1].round = 12
		for z: float in [-24, -20, 1]:
			_skin(hull, [_sec(z, 11.8, 11.8, -21, cx), _sec(z + 1.6, 11.8, 11.8, -21, cx)],
				"hull2" if z != -20 else "stripe")
			hull.skins[-1].round = 12
		_raceway(hull, Vector3(cx, -26, -18), Vector3(cx, -26, 1), Vector3.DOWN, 2, 0.95, "metal")
	# Stern service collar and a smaller return leg running to the inner beam.
	var mid := 53.0 + 8 * s
	_skin(hull, [_sec(mid - 19, 9, 3, -15, x), _sec(mid - 9, 19, 9, -17, x),
		_sec(mid + 8, 20, 9, -17, x), _sec(mid + 22, 10, 3, -15, x)], "hull2")
	_skin(hull, [_sec(mid - 8, 11, 3, -22, x), _sec(mid + 7, 11, 3, -22, x)], "hull")
	_coupling(hull, Vector3(x, -23.49, mid), Vector3.DOWN)
	_skin(hull, [_sec(mid - 7, 3, 3, -20, x - 7 * s),
		_sec(mid + 1, 3, 3, -22, x - 7 * s), _sec(74, 3, 3, -12, x - 12 * s)], "metal")
