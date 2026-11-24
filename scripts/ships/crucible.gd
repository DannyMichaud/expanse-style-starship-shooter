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
	_band(d, center, -10.0, -2.0, "accent", 0.8, 0.14)
	_band(d, center, 24.0, 30.0, "stripe", 0.8, 0.14)
	# Heavy dorsal & ventral turrets on the cross-bridge
	_railgun(d, "turret", Vector3(0, 16.5, 4.0), Vector3.UP, RAIL_MEDIUM, Vector3(0, 20.0, 4.0), Vector3(14, 8, 24), 340.0)
	_railgun(d, "turret", Vector3(0, -16.5, 4.0), Vector3.DOWN, RAIL_MEDIUM, Vector3(0, -20.0, 4.0), Vector3(14, 8, 24), 340.0)
	for side in [-1.0, 1.0]:
		_in_section(d, "port_hull" if side < 0 else "stbd_hull")
		var hull := [
			_sec(-110.0, 16.0, 20.0, 0.0, side * 32.0),
			_sec(-96.0, 24.0, 28.0, 0.0, side * 32.0),
			_sec(80.0, 26.0, 30.0, 0.0, side * 32.0),
			_sec(100.0, 22.0, 26.0, 0.0, side * 32.0),
		]
		_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.16, "greeble": 32})
		# Thick industrial bow bumper & hazard stripes
		_box(d, Vector3(side * 32.0, 0.0, -110.5), Vector3(18.0, 22.0, 2.5), "accent", true)
		_band(d, hull, -82.0, -76.0, "accent", 0.7, 0.16)
		_band(d, hull, -20.0, -14.0, "stripe", 0.7, 0.16)
		_band(d, hull, 66.0, 72.0, "accent", 0.7, 0.16)
		# Forward & aft structural cross-trusses tying the twin hulls together!
		_truss(d, Vector3(0.0, 0.0, -78.0), Vector3(side * 22.0, 0.0, -78.0), Vector3(0, 1, 0), 6.0, 1.2, 6.0)
		_truss(d, Vector3(0.0, 0.0, 74.0), Vector3(side * 22.0, 0.0, 74.0), Vector3(0, 1, 0), 6.0, 1.2, 6.0)
		# Broadside flank coilgun turret on each outer hull!
		_railgun(d, "turret", Vector3(side * 46.0, 0.0, -28.0), Vector3(side, 0, 0), RAIL_MEDIUM,
			Vector3(side * 49.0, 0.0, -28.0), Vector3(14, 8, 24), 340.0)
		# Twin drive bells per hull (4 total!)
		for sy in [-1.0, 1.0]:
			var dp := Vector3(side * 32.0, sy * 7.5, 0.0)
			_bell(d, dp, [[98.0, 7.0], [105.0, 8.2], [112.0, 9.5]], "engine", Basis.IDENTITY, 16)
			_ring(d, dp, [[106.0, 8.5], [108.0, 8.9]], "accent", Basis.IDENTITY, 16)
			_drive(d, dp + Vector3(0, 0, 112.0), 8.2)
		# Bow torpedo racks
		for ty in [-5.0, 5.0]:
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
	_module(d, "quarters", "compartment", "Port Habitation", Vector3(-32.0, 0.0, -30.0), Vector3(16, 18, 42), 540.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Stbd Habitation", Vector3(32.0, 0.0, -30.0), Vector3(16, 18, 42), 540.0, false, 15.0)
	_module(d, "reactor", "reactor", "Twin He-3 Reactors", Vector3(0, 0.0, 22.0), Vector3(26, 20, 26), 720.0, false, 60.0)
	_module(d, "drive", "drive", "Industrial Drives", Vector3(0, 0.0, 82.0), Vector3(76, 24, 24), 760.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -96.0), Vector3(76, 24, 14), 250.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 92.0), Vector3(76, 24, 14), 250.0, true, 15.0)
	_module(d, "sensors", "sensors", "Bridge Array", Vector3(0, 15.0, -26.0), Vector3(18, 6, 12), 220.0, true, 10.0)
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
