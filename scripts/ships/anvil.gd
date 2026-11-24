extends ShipDefs
## Jovian Free Syndicate Anvil-class Assault Gunboat — twin-pronged catamaran brawler.


static func build() -> Dictionary:
	var d := _new_def("anvil", "Anvil-class Assault Gunboat", FACTION_JOVIAN, "strike", 68.0)
	d.description = "Brutish Ganymede foundry gunboat built around twin armored pontoons and a pair of rapid-cycling industrial coilguns. Charges straight into knife-fight range behind thick slag-tungsten bow plates."
	d.names = ["JFS Anvil", "JFS Sledge", "JFS Slag Runner", "JFS Iron Wedge", "JFS Foundry Dog", "JFS Callisto Hammer"]
	d.merge({"max_g": 10.0, "ang_accel": 0.72, "max_ang_vel": 0.92, "rcs_g": 0.70, "armor": 52.0,
		"torpedoes": 8, "mass_t": 3400.0, "ecm": 0.60})
	# Central bridge block + twin heavy forward catamaran hulls with angled slab armor
	var bridge := [_sec(-12.0, 12.0, 9.0), _sec(20.0, 14.0, 10.5), _sec(26.0, 11.0, 9.0)]
	_section(d, "bridge", "Central Reactor Core")
	_section(d, "port_hull", "Port Coilgun Pontoon", "bridge", 1.8)
	_section(d, "stbd_hull", "Stbd Coilgun Pontoon", "bridge", 1.8)
	_in_section(d, "bridge")
	_loft(d, bridge, "hull2", Transform3D.IDENTITY, {"chamfer": 0.12, "greeble": 18})
	_band(d, bridge, -4.0, 2.0, "accent", 0.3, 0.12)
	for side in [-1.0, 1.0]:
		_in_section(d, "port_hull" if side < 0 else "stbd_hull")
		var pon := [
			_sec(-34.0, 7.2, 8.6, 0.0, side * 10.5),
			_sec(-28.0, 9.4, 11.0, 0.0, side * 11.0),
			_sec(16.0, 9.8, 11.2, 0.0, side * 11.0),
			_sec(28.0, 8.0, 9.4, 0.0, side * 10.5),
		]
		_loft(d, pon, "hull", Transform3D.IDENTITY, {"chamfer": 0.16, "greeble": 14})
		# Thick industrial hazard-gold bow ram-shield plate
		_box(d, Vector3(side * 10.5, 0.0, -34.2), Vector3(8.4, 9.6, 1.4), "accent", true)
		_band(d, pon, -24.0, -21.0, "stripe", 0.35, 0.16)
		_band(d, pon, 10.0, 13.0, "accent", 0.35, 0.16)
		# Truss struts joining pontoon to central bridge
		_truss(d, Vector3(side * 6.0, 3.0, -4.0), Vector3(side * 6.0, 3.0, 14.0), Vector3(0, 1, 0), 2.5, 0.5, 4.0)
		# Heavy twin external coilgun barrel running along each pontoon's inner flank!
		_bell(d, Vector3(side * 7.2, -1.5, -36.0), [[-6.0, 0.8], [10.0, 0.95]], "metal", Basis.IDENTITY, 10)
		_railgun(d, "keel", Vector3(side * 7.2, -1.5, -42.0), Vector3.FORWARD, RAIL_COIL_RAPID,
			Vector3(side * 10.0, -1.5, -14.0), Vector3(3.2, 3.2, 26.0), 190.0)
		# Twin industrial drive bells (one per pontoon!)
		var dp := Vector3(side * 10.5, 0.0, 0.0)
		_bell(d, dp, [[27.0, 3.8], [31.0, 4.6], [34.0, 5.2]], "engine", Basis.IDENTITY, 16)
		_ring(d, dp, [[31.5, 4.8], [32.3, 5.0]], "accent", Basis.IDENTITY, 16)
		_drive(d, dp + Vector3(0, 0, 34.0), 4.4)
		# Torpedo tube + side PDCs
		_box(d, Vector3(side * 10.5, 4.2, -29.0), Vector3(2.0, 2.0, 0.8), "dark")
		_tube(d, Vector3(side * 10.5, 4.2, -30.0))
		_pdc(d, Vector3(side * 16.2, 0.0, -16.0), Vector3(side, 0.15, 0.0))
		_pdc(d, Vector3(side * 16.2, 0.0, 12.0), Vector3(side, -0.15, 0.2))
		_light(d, Vector3(side * 16.0, 4.5, -26.0), "red" if side < 0 else "green", 0.5)
	_in_section(d, "bridge")
	_pdc(d, Vector3(0.0, 5.8, 4.0), Vector3.UP)
	_pdc(d, Vector3(0.0, -5.8, 4.0), Vector3.DOWN)
	_light(d, Vector3(0.0, 6.2, 18.0), "white", 0.5)
	# Modules & crew
	_module(d, "cic", "cic", "Armored Bridge", Vector3(0, 1.0, -4.0), Vector3(8.0, 6.0, 10.0), 170.0, false, 25.0)
	_module(d, "quarters", "compartment", "Crew Bunks", Vector3(-10.5, 0.0, -4.0), Vector3(6.5, 7.0, 14.0), 190.0, false, 15.0)
	_module(d, "reactor", "reactor", "He-3 Fusion Core", Vector3(0, 0.0, 10.0), Vector3(9.0, 7.0, 10.0), 230.0, false, 60.0)
	_module(d, "drive", "drive", "Foundry Drives", Vector3(0, 0.0, 22.0), Vector3(24.0, 8.0, 9.0), 250.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Bow Thrusters", Vector3(0, 0.0, -30.0), Vector3(26.0, 9.0, 6.0), 100.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Stern Thrusters", Vector3(0, 0.0, 24.0), Vector3(26.0, 9.0, 6.0), 100.0, true, 15.0)
	_module(d, "sensors", "sensors", "Foundry Radar", Vector3(0, 5.2, -10.0), Vector3(5.0, 3.0, 6.0), 90.0, true, 10.0)
	_module(d, "magazine", "magazine", "Missile Rack", Vector3(10.5, 2.0, -18.0), Vector3(6.0, 5.0, 10.0), 140.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 1.5, -3.0))
	_crew(d, "pilot", Vector3(1.8, 1.0, -6.0))
	_crew(d, "gunner", Vector3(-1.8, 1.0, -5.0))
	_crew(d, "engineer", Vector3(0, 0.5, 10.0))
	_crew(d, "crew", Vector3(-10.0, 0.0, -4.0))
	return d
