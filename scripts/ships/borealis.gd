extends ShipDefs
## Jovian Free Syndicate Borealis-class Siege Monitor — colossal triple-keel armored dreadnought.


static func build() -> Dictionary:
	var d := _new_def("borealis", "Borealis-class Siege Monitor", FACTION_JOVIAN, "capital", 430.0)
	d.description = "Converted orbital ore-foundry dreadnought armored in 175 mm of slag-tungsten composite. Its trident bow conceals an immense spinal siege mass-driver backed by three heavy turrets and massive broadside armor."
	d.names = ["JFS Borealis", "JFS Titan Foundry", "JFS Ganymede Iron"]
	d.merge({"max_g": 4.4, "ang_accel": 0.048, "max_ang_vel": 0.11, "rcs_g": 0.16, "armor": 175.0,
		"torpedoes": 40, "mass_t": 310000.0, "ecm": 0.65})
	# Heavy central siege spine + twin massive armored flank sponsons forming a brutal trident!
	var spine := [
		_sec(-210.0, 44.0, 48.0), _sec(-185.0, 62.0, 64.0), _sec(40.0, 72.0, 74.0),
		_sec(165.0, 86.0, 84.0), _sec(200.0, 76.0, 74.0),
	]
	_section(d, "spine", "Siege Spine Citadel")
	_section(d, "port_sponson", "Port Bastion Hull", "spine", 2.8)
	_section(d, "stbd_sponson", "Starboard Bastion Hull", "spine", 2.8)
	_section(d, "stern", "Foundry Drive Block", "spine", 2.6)
	_in_section(d, "spine")
	_loft(d, spine, "hull", Transform3D.IDENTITY, {"chamfer": 0.14, "greeble": 70})
	# Industrial hazard bands & massive external siege-barrel collar along the bow
	for z in [-165.0, -90.0, 15.0, 110.0]:
		_band(d, spine, z, z + 8.0, "accent", 1.2, 0.14)
	_bell(d, Vector3(0, 0, -214.0), [[-12.0, 8.5], [14.0, 10.5]], "metal", Basis.IDENTITY, 12)
	_ring(d, Vector3(0, 0, -220.0), [[-2.0, 11.2], [2.0, 11.2]], "accent", Basis.IDENTITY, 12)
	# Twin colossal flanking bastion hulls
	for side in [-1.0, 1.0]:
		_in_section(d, "port_sponson" if side < 0 else "stbd_sponson")
		var sp := [
			_sec(-175.0, 26.0, 44.0, 0.0, side * 66.0),
			_sec(-150.0, 38.0, 62.0, 0.0, side * 68.0),
			_sec(120.0, 42.0, 66.0, 0.0, side * 70.0),
			_sec(150.0, 32.0, 52.0, 0.0, side * 66.0),
		]
		_loft(d, sp, "hull2", Transform3D.IDENTITY, {"chamfer": 0.16, "greeble": 36})
		# Thick gold-painted bow slab shields & heavy bridge trusses
		_box(d, Vector3(side * 66.0, 0.0, -176.0), Vector3(30.0, 50.0, 4.0), "accent", true)
		_band(d, sp, -125.0, -115.0, "stripe", 1.0, 0.16)
		_band(d, sp, 45.0, 55.0, "accent", 1.0, 0.16)
		for tz in [-110.0, -10.0, 90.0]:
			_truss(d, Vector3(side * 34.0, 14.0, tz), Vector3(side * 52.0, 14.0, tz), Vector3(0, 0, 1), 10.0, 2.0, 8.0)
			_truss(d, Vector3(side * 34.0, -14.0, tz), Vector3(side * 52.0, -14.0, tz), Vector3(0, 0, 1), 10.0, 2.0, 8.0)
		# Forward torpedo batteries in each bastion bow
		for ty in [-14.0, 0.0, 14.0]:
			_box(d, Vector3(side * 66.0, ty, -178.2), Vector3(6.0, 6.0, 1.0), "dark")
			_tube(d, Vector3(side * 66.0, ty, -179.0))
		# Sponson drive bell
		var sdp := Vector3(side * 68.0, 0.0, 0.0)
		_bell(d, sdp, [[148.0, 15.0], [160.0, 18.0], [174.0, 21.0]], "engine", Basis.IDENTITY, 18)
		_drive(d, sdp + Vector3(0, 0, 174.0), 18.0)
		_light(d, Vector3(side * 90.0, 24.0, -150.0), "red" if side < 0 else "green", 2.4)
	# Main stern 4-bell foundry drive bank
	_in_section(d, "stern")
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var dp := Vector3(sx * 24.0, sy * 24.0, 0.0)
			_bell(d, dp, [[196.0, 14.0], [208.0, 17.0], [220.0, 20.0]], "engine", Basis.IDENTITY, 18)
			_ring(d, dp, [[210.0, 17.8], [213.0, 18.5]], "accent", Basis.IDENTITY, 18)
			_drive(d, dp + Vector3(0, 0, 220.0), 17.5)
	_in_section(d, "")
	# Weapons: 1 colossal Spinal Siege Mass-Driver + 3 heavy turrets!
	_railgun(d, "keel", Vector3(0.0, 0.0, -228.0), Vector3.FORWARD, RAIL_SIEGE_DRIVER,
		Vector3(0.0, 0.0, -135.0), Vector3(20.0, 20.0, 140.0), 720.0)
	_railgun(d, "turret", Vector3(0, 39.0, -65.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 43.0, -65.0), Vector3(22, 12, 36), 520.0)
	_railgun(d, "turret", Vector3(0, 41.0, 55.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 45.0, 55.0), Vector3(22, 12, 36), 520.0)
	_railgun(d, "turret", Vector3(0, -39.0, 0.0), Vector3.DOWN, RAIL_HEAVY, Vector3(0, -43.0, 0.0), Vector3(22, 12, 36), 520.0)
	# 18 rugged PDCs
	for side in [-1.0, 1.0]:
		for z in [-140.0, -55.0, 30.0, 110.0]:
			_pdc(d, Vector3(side * 91.0, 16.0, z), Vector3(side, 0.3, 0.0))
			_pdc(d, Vector3(side * 91.0, -16.0, z), Vector3(side, -0.3, 0.0))
	_pdc(d, Vector3(0, 39.0, -145.0), Vector3.UP)
	_pdc(d, Vector3(0, -39.0, -145.0), Vector3.DOWN)
	_light(d, Vector3(0, 44.0, 150.0), "white", 2.4)
	# Modules & crew
	_module(d, "cic", "cic", "Foundry Command Citadel", Vector3(0, 8.0, -30.0), Vector3(28, 22, 34), 860.0, false, 30.0)
	_module(d, "quarters", "compartment", "Port Bastion Decks", Vector3(-68.0, 0.0, -30.0), Vector3(28, 36, 70), 950.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Stbd Bastion Decks", Vector3(68.0, 0.0, -30.0), Vector3(28, 36, 70), 950.0, false, 15.0)
	_module(d, "engineering", "compartment", "Smelter Core", Vector3(0, 0.0, 80.0), Vector3(48, 48, 44), 1050.0, false, 25.0)
	_module(d, "reactor", "reactor", "Industrial He-3 Core", Vector3(0, 0.0, 140.0), Vector3(44, 44, 42), 1350.0, false, 65.0)
	_module(d, "drive", "drive", "Foundry Drive Bank", Vector3(0, 0.0, 185.0), Vector3(56, 56, 32), 1300.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Bow Thrusters", Vector3(0, 0.0, -185.0), Vector3(44, 44, 20), 450.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Stern Thrusters", Vector3(0, 0.0, 195.0), Vector3(72, 72, 18), 450.0, true, 15.0)
	_module(d, "sensors", "sensors", "Siege Targeting Mast", Vector3(0, 36.0, -160.0), Vector3(24, 10, 26), 360.0, true, 10.0)
	_module(d, "magazine", "magazine", "Port Torpedo Silo", Vector3(-68.0, 0.0, -125.0), Vector3(24, 30, 48), 760.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Silo", Vector3(68.0, 0.0, -125.0), Vector3(24, 30, 48), 760.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 10.0, -28.0))
	_crew(d, "pilot", Vector3(5.0, 8.0, -36.0))
	_crew(d, "gunner", Vector3(-5.0, 8.0, -34.0))
	_crew(d, "gunner", Vector3(-8.0, 4.0, -22.0))
	_crew(d, "engineer", Vector3(0, 10.0, 138.0))
	_crew(d, "engineer", Vector3(10.0, -8.0, 80.0))
	_crew(d, "engineer", Vector3(-10.0, 6.0, 175.0))
	_crew(d, "crew", Vector3(-68.0, 4.0, -30.0))
	_crew(d, "crew", Vector3(68.0, -4.0, -30.0))
	_crew(d, "crew", Vector3(0, -10.0, 20.0))
	_crew(d, "crew", Vector3(-68.0, -6.0, -120.0))
	_crew(d, "crew", Vector3(68.0, 6.0, -120.0))
	return d
