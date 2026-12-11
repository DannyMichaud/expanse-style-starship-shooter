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
	_loft(d, spine.slice(0, 4), "hull", Transform3D.IDENTITY, {"chamfer": 0.14, "greeble": 62})
	# Armour: overlapping belts down the flanks, deck and belly slabs.
	for f in ["left", "right"]:
		_plate(d, spine, -180.0, -100.0, f, -0.75, 0.75, 2.4, "hull3", 0.14)
		_plate(d, spine, -95.0, 10.0, f, -0.8, 0.6, 2.0, "hull2", 0.14)
		_plate(d, spine, 15.0, 120.0, f, -0.75, 0.75, 2.4, "hull3", 0.14)
		_windows(d, spine, -170.0, 150.0, [0.5, 0.2, -0.2], 1.2, 0.14, 3 if f == "left" else 4)
	_plate(d, spine, -190.0, -110.0, "top", -0.75, 0.75, 1.6, "hull2", 0.14)
	_plate(d, spine, -100.0, 30.0, "top", -0.55, 0.55, 1.4, "hull3", 0.14)
	_plate(d, spine, -150.0, 60.0, "bottom", -0.7, 0.7, 1.6, "hull2", 0.14)
	for z: float in [-140.0, 40.0]:
		_band(d, spine, z, z + 2.0, "accent", 1.2, 0.14)
	_band(d, spine, -60.0, -54.0, "stripe", 1.2, 0.14)
	for sx: float in [-1.0, 1.0]:
		var f := "left" if sx < 0 else "right"
		_text(d, "JFS", hull_point(spine, -150.0, f, 0.35, 0.14, 2.6), Vector3(sx, 0, 0), Vector3.UP, 9.0)
		_text(d, "BOREALIS", hull_point(spine, 60.0, f, 0.55, 0.14, 2.6), Vector3(sx, 0, 0), Vector3.UP, 6.0)
	# Command tower amidships, radiators aft.
	var tw := _tier(d, spine, [[-110.0, 20.0, 1.0], [-104.0, 30.0, 12.0], [-80.0, 32.0, 13.0], [-74.0, 22.0, 2.0]], 1.0, "hull",
		{"chamfer": 0.25})
	_tier(d, tw, [[-106.0, 18.0, 0.5], [-102.0, 22.0, 6.0], [-90.0, 22.0, 6.0], [-86.0, 16.0, 0.5]], 1.0, "hull2", {"chamfer": 0.3})
	_strip(d, Vector3(-11.0, 47.5, -104.3), Vector3(11.0, 47.5, -104.3), Vector3(0, 0.3, -1), 0.4, 1.6, "window")
	for sx: float in [-1.0, 1.0]:
		_radiator(d, hull_point(spine, 135.0, "top", sx * 0.5, 0.14, 0.0), Vector3.UP, Vector3.BACK, 12, 4.0, 9.0, 16.0)
	# Siege-driver muzzle: a heavy collar block with stacked coil rings.
	_bell(d, Vector3(0, 0, -214.0), [[-12.0, 8.5], [14.0, 10.5]], "metal", Basis.IDENTITY, 12)
	for k in 4:
		_ring(d, Vector3(0, 0, -220.0), [[-8.0 + k * 5.0, 11.2], [-6.0 + k * 5.0, 11.2]], "hull2", Basis.IDENTITY, 12)
	_chevrons(d, Vector3(0, -17.0, -210.2), Vector3.FORWARD, Vector3.RIGHT, 30.0, 4.0, 9)
	# Twin colossal flanking bastion hulls
	for side: float in [-1.0, 1.0]:
		_in_section(d, "port_sponson" if side < 0 else "stbd_sponson")
		var sp := [
			_sec(-175.0, 26.0, 44.0, 0.0, side * 66.0),
			_sec(-150.0, 38.0, 62.0, 0.0, side * 68.0),
			_sec(120.0, 42.0, 66.0, 0.0, side * 70.0),
			_sec(150.0, 32.0, 52.0, 0.0, side * 66.0),
		]
		_loft(d, sp, "hull2", Transform3D.IDENTITY, {"chamfer": 0.16, "greeble": 36})
		var outer := "left" if side < 0 else "right"
		# Stepped bow ram and layered bastion armour.
		var ram := [_sec(-182.0, 20.0, 34.0, 0.0, side * 66.0), _sec(-178.0, 32.0, 54.0, 0.0, side * 67.0),
			_sec(-160.0, 40.4, 64.4, 0.0, side * 68.0), _sec(-150.0, 40.4, 64.4, 0.0, side * 68.0)]
		_loft(d, ram, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "collide": true})
		_chevrons(d, Vector3(side * 66.0, -13.0, -182.15), Vector3.FORWARD, Vector3.RIGHT, 18.0, 3.6, 7)
		_plate(d, sp, -140.0, -40.0, outer, -0.8, 0.8, 2.2, "hull", 0.16)
		_plate(d, sp, -35.0, 60.0, outer, -0.75, 0.55, 2.0, "hull3", 0.16)
		_plate(d, sp, 65.0, 130.0, outer, -0.8, 0.8, 2.2, "hull", 0.16)
		_plate(d, sp, -140.0, 100.0, "top", -0.6, 0.6, 1.4, "hull", 0.16)
		_band(d, sp, -120.0, -117.0, "stripe", 1.0, 0.16)
		_band(d, sp, 135.0, 137.0, "accent", 1.0, 0.16)
		_windows(d, sp, -130.0, 120.0, [0.45, 0.1, -0.3], 1.1, 0.16, 5 + int(side))
		_text(d, "21" if side < 0 else "12", hull_point(sp, 95.0, outer, 0.3, 0.16, 2.4), Vector3(side, 0, 0), Vector3.UP, 10.0)
		for tz: float in [-110.0, -10.0, 90.0]:
			_truss(d, Vector3(side * 34.0, 14.0, tz), Vector3(side * 52.0, 14.0, tz), Vector3(0, 0, 1), 10.0, 2.0, 8.0)
			_truss(d, Vector3(side * 34.0, -14.0, tz), Vector3(side * 52.0, -14.0, tz), Vector3(0, 0, 1), 10.0, 2.0, 8.0)
		# Forward torpedo batteries in each bastion bow
		for ty: float in [-14.0, 0.0, 14.0]:
			_box(d, Vector3(side * 66.0, ty, -178.2), Vector3(6.0, 6.0, 1.0), "dark")
			_tube(d, Vector3(side * 66.0, ty, -179.0))
		# Sponson drive bell
		var sdp := Vector3(side * 68.0, 0.0, 0.0)
		_bell(d, sdp, [[148.0, 15.0], [160.0, 18.0], [174.0, 21.0]], "engine", Basis.IDENTITY, 18)
		_drive(d, sdp + Vector3(0, 0, 174.0), 18.0)
		_light(d, Vector3(side * 90.0, 24.0, -150.0), "red" if side < 0 else "green", 2.4)
	# Main stern 4-bell foundry drive bank
	_in_section(d, "stern")
	_loft(d, spine.slice(3), "hull", Transform3D.IDENTITY, {"chamfer": 0.14, "greeble": 8})
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var dp := Vector3(sx * 24.0, sy * 24.0, 0.0)
			_bell(d, dp, [[196.0, 14.0], [208.0, 17.0], [220.0, 20.0]], "engine", Basis.IDENTITY, 18)
			_bell(d, dp, [[192.0, 15.0], [197.0, 16.0], [198.0, 13.5]], "hull2", Basis.IDENTITY, 18)
			_ring(d, dp, [[210.0, 17.8], [211.5, 18.1]], "metal", Basis.IDENTITY, 18)
			_drive(d, dp + Vector3(0, 0, 220.0), 17.5)
	_in_section(d, "")
	# Weapons: 1 colossal Spinal Siege Mass-Driver + 3 heavy turrets!
	_railgun(d, "keel", Vector3(0.0, 0.0, -228.0), Vector3.FORWARD, RAIL_SIEGE_DRIVER,
		Vector3(0.0, 0.0, -135.0), Vector3(20.0, 20.0, 140.0), 720.0)
	_railgun(d, "turret", Vector3(0, 39.0, -65.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 43.0, -65.0), Vector3(22, 12, 36), 520.0)
	_railgun(d, "turret", Vector3(0, 41.0, 55.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 45.0, 55.0), Vector3(22, 12, 36), 520.0)
	_railgun(d, "turret", Vector3(0, -39.0, 0.0), Vector3.DOWN, RAIL_HEAVY, Vector3(0, -43.0, 0.0), Vector3(22, 12, 36), 520.0)
	# 18 rugged PDCs
	for side: float in [-1.0, 1.0]:
		for z: float in [-140.0, -55.0, 30.0, 110.0]:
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
