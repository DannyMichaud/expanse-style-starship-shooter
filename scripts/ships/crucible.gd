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
