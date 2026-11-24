extends ShipDefs
## Laconian Imperial Navy Magnetar-class Dreadnought — THE dreaded alien-grown leviathan
## (Heart of the Tempest / Eye of the Typhoon / Voice of the Whirlwind).


static func build() -> Dictionary:
	var d := _new_def("magnetar", "Magnetar-class Dreadnought", FACTION_LACONIA, "capital", 850.0)
	d.description = "The dreaded apex predator of the Laconian Empire. Grown in orbital alien shipyards, this 850-meter whale-ribbed leviathan regenerates its carbon-silicate hull under fire and mounts the apocalyptic Axial Magnetic Field Projector inside its split bow."
	d.names = ["LIN Heart of the Tempest", "LIN Eye of the Typhoon", "LIN Voice of the Whirlwind"]
	d.merge({"max_g": 4.8, "ang_accel": 0.038, "max_ang_vel": 0.095, "rcs_g": 0.14, "armor": 225.0,
		"torpedoes": 80, "mass_t": 900000.0, "ecm": 0.90, "hull_regen": 2.2})
	# Monumental organic vertebral spine (z = -420 .. +410) split forward into two sweeping
	# cranial arches framing the glowing central Magnetic Field Projector ring!
	var mid_spine := [
		_sec(-125.0, 88.0, 82.0, 0.0), _sec(-60.0, 134.0, 118.0, 4.0), _sec(40.0, 152.0, 132.0, 2.0),
		_sec(160.0, 140.0, 122.0, 0.0), _sec(275.0, 110.0, 102.0, 0.0), _sec(355.0, 84.0, 82.0, 0.0),
	]
	_section(d, "core", "Vertebral Citadel")
	_section(d, "arch_top", "Dorsal Cranial Arch", "core", 2.8)
	_section(d, "arch_bot", "Ventral Cranial Arch", "core", 2.8)
	_section(d, "port_wing", "Port Rib Carapace", "core", 2.4)
	_section(d, "stbd_wing", "Starboard Rib Carapace", "core", 2.4)
	_section(d, "stern", "Drive Citadel", "core", 2.6)

	_in_section(d, "core")
	_loft(d, mid_spine, "hull", Transform3D.IDENTITY, {"round": 16, "greeble": 60})
	# Dramatic giant segmented organic vertebra rings wrapping the 850m body
	for z in [-90.0, -35.0, 20.0, 75.0, 130.0, 185.0, 240.0, 295.0]:
		var e := hull_extent(mid_spine, z)
		_ring(d, Vector3(0, e[2], 0), [[z - 7.5, e[0] * 0.53], [z + 7.5, e[0] * 0.56]], "hull2", Basis.IDENTITY, 20)
		_ring(d, Vector3(0, e[2], 0), [[z - 2.2, e[0] * 0.57], [z + 2.2, e[0] * 0.57]], "accent", Basis.IDENTITY, 20)

	# Iconic split dorsal & ventral sweeping organic arches embracing the Magnetic Projector maw!
	for sy in [1.0, -1.0]:
		_in_section(d, "arch_top" if sy > 0 else "arch_bot")
		var arch := [
			_sec(-420.0, 18.0, 14.0, sy * 22.0),
			_sec(-360.0, 44.0, 28.0, sy * 54.0),
			_sec(-270.0, 68.0, 36.0, sy * 74.0),
			_sec(-180.0, 80.0, 38.0, sy * 62.0),
			_sec(-105.0, 84.0, 40.0, sy * 36.0),
		]
		_loft(d, arch, "hull", Transform3D.IDENTITY, {"round": 12, "greeble": 24})
		for z in [-340.0, -275.0, -210.0, -145.0]:
			var ae := hull_extent(arch, z)
			_box(d, Vector3(0.0, ae[2] + sy * (ae[1] * 0.45), z), Vector3(ae[0] * 0.9, 5.0, 10.0), "hull2")
			_box(d, Vector3(0.0, ae[2] - sy * (ae[1] * 0.45), z), Vector3(ae[0] * 0.55, 3.5, 16.0), "stripe")
		_fin(d, Vector3(0.0, sy * 84.0, -240.0), Vector3(0.0, sy * 1.0, 0.48), 55.0, 150.0, 8.0, "hull2")

	# Luminous Central Magnetic Field Projector Core Ring floating inside the split bow!
	_in_section(d, "core")
	for rz in [-295.0, -255.0, -215.0, -175.0]:
		var rr := 42.0 - absf(rz + 235.0) * 0.22
		_ring(d, Vector3.ZERO, [[rz - 4.0, rr], [rz + 4.0, rr + 2.5]], "accent", Basis.IDENTITY, 24)
		_ring(d, Vector3.ZERO, [[rz - 1.5, rr - 3.0], [rz + 1.5, rr - 3.0]], "stripe", Basis.IDENTITY, 24)
	_bell(d, Vector3.ZERO, [[-240.0, 14.0], [-195.0, 24.0], [-130.0, 34.0]], "hull2", Basis.IDENTITY, 20)
	_bell(d, Vector3.ZERO, [[-255.0, 8.0], [-235.0, 15.0]], "stripe", Basis.IDENTITY, 16)

	# Sweeping lateral organic rib-wings carrying broadside missile banks & PDC domes
	for side in [-1.0, 1.0]:
		_in_section(d, "port_wing" if side < 0 else "stbd_wing")
		var wing := [
			_sec(-110.0, 22.0, 34.0, 0.0, side * 72.0),
			_sec(-20.0, 48.0, 56.0, 0.0, side * 102.0),
			_sec(110.0, 54.0, 60.0, 0.0, side * 108.0),
			_sec(215.0, 34.0, 42.0, 0.0, side * 86.0),
		]
		_loft(d, wing, "hull", Transform3D.IDENTITY, {"round": 12, "greeble": 22})
		_fin(d, Vector3(side * 124.0, 0.0, 40.0), Vector3(side * 1.0, 0.08, 0.52), 72.0, 165.0, 8.0, "hull2")
		_fin(d, Vector3(side * 120.0, 0.0, 60.0), Vector3(side * 1.0, -0.14, 0.58), 54.0, 110.0, 4.0, "accent")
		_light(d, Vector3(side * 185.0, 8.0, 115.0), "red" if side < 0 else "green", 3.2)
		# Forward heavy torpedo banks along the rib-wings (10 tubes total!)
		for ty in [-16.0, -6.0, 6.0, 16.0]:
			_box(d, Vector3(side * 86.0, ty, -112.0), Vector3(6.5, 6.5, 1.5), "dark")
			_tube(d, Vector3(side * 86.0, ty, -114.0))

	# Six colossal radial organic drive bells in a hexagonal alien crown
	_in_section(d, "stern")
	for k in 6:
		var a := PI * 0.5 + k * PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var np := rad * 56.0
		_bell(d, np, [[310.0, 24.0], [358.0, 26.0], [368.0, 20.0]], "hull2", Basis.IDENTITY, 18)
		_bell(d, np, [[368.0, 18.0], [386.0, 23.0], [406.0, 28.0]], "engine", Basis.IDENTITY, 20)
		_ring(d, np, [[388.0, 24.0], [392.0, 25.0]], "accent", Basis.IDENTITY, 20)
		_drive(d, np + Vector3(0, 0, 406.0), 24.0)
		_fin(d, rad * 76.0 + Vector3(0, 0, 345.0), rad + Vector3(0, 0, 0.45), 48.0, 66.0, 5.0, "hull")
	_in_section(d, "")

	# SUPERWEAPON: Axial Magnetic Field Projector firing right down the split vertebral maw!
	_railgun(d, "keel", Vector3(0.0, 0.0, -310.0), Vector3.FORWARD, RAIL_MAGNETIC,
		Vector3(0.0, 0.0, -210.0), Vector3(34.0, 34.0, 95.0), 1400.0)
	# 4 heavy Laconian dorsal/ventral turrets backing up the Magnetic Field Projector
	_railgun(d, "turret", Vector3(0, 68.0, -20.0), Vector3.UP, RAIL_LACONIAN_HEAVY, Vector3(0, 74.0, -20.0), Vector3(26, 14, 42), 680.0)
	_railgun(d, "turret", Vector3(0, 68.0, 110.0), Vector3.UP, RAIL_LACONIAN_HEAVY, Vector3(0, 74.0, 110.0), Vector3(26, 14, 42), 680.0)
	_railgun(d, "turret", Vector3(0, -66.0, -10.0), Vector3.DOWN, RAIL_LACONIAN_HEAVY, Vector3(0, -72.0, -10.0), Vector3(26, 14, 42), 680.0)
	_railgun(d, "turret", Vector3(0, -66.0, 120.0), Vector3.DOWN, RAIL_LACONIAN_HEAVY, Vector3(0, -72.0, 120.0), Vector3(26, 14, 42), 680.0)

	# 28 overlapping precision PDCs covering every hemisphere
	for sy in [1.0, -1.0]:
		for z in [-340.0, -240.0, -140.0]:
			_pdc(d, Vector3(0.0, sy * 92.0, z), Vector3(0.0, sy, -0.25))
		_pdc(d, Vector3(-42.0, sy * 78.0, -210.0), Vector3(-0.6, sy * 0.8, 0.0))
		_pdc(d, Vector3(42.0, sy * 78.0, -210.0), Vector3(0.6, sy * 0.8, 0.0))
	for side in [-1.0, 1.0]:
		for z in [-60.0, 30.0, 120.0, 200.0]:
			_pdc(d, Vector3(side * 134.0, 18.0, z), Vector3(side, 0.35, 0.0))
			_pdc(d, Vector3(side * 134.0, -18.0, z), Vector3(side, -0.35, 0.0))
	for k in [0, 2, 4]:
		var a: float = PI * 0.5 + float(k) * PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		_pdc(d, rad * 84.0 + Vector3(0, 0, 365.0), rad + Vector3(0, 0, 0.8))
	_pdc(d, Vector3(0, 62.0, 240.0), Vector3(0, 0.9, 0.4))
	_pdc(d, Vector3(0, -62.0, 240.0), Vector3(0, -0.9, 0.4))
	_light(d, Vector3(0, 96.0, 60.0), "white", 3.5)

	# Deeply armored internal citadel modules
	_module(d, "cic", "cic", "Imperial War Room", Vector3(0, 8.0, -20.0), Vector3(36, 26, 48), 1400.0, false, 30.0)
	_module(d, "quarters", "compartment", "Fore Citadel Decks", Vector3(0, 26.0, 50.0), Vector3(60, 38, 70), 1600.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Aft Citadel Decks", Vector3(0, -26.0, 60.0), Vector3(60, 38, 70), 1600.0, false, 15.0)
	_module(d, "engineering", "compartment", "Alien Matter Foundry", Vector3(0, 0.0, 165.0), Vector3(72, 64, 65), 1800.0, false, 30.0)
	_module(d, "reactor", "reactor", "Antimatter Singularity Core", Vector3(0, 0.0, 245.0), Vector3(58, 56, 60), 2400.0, false, 70.0)
	_module(d, "drive", "drive", "Imperial Epstein Crown", Vector3(0, 0.0, 330.0), Vector3(78, 76, 52), 2200.0, false, 65.0)
	_module(d, "rcs_fore", "rcs", "Cranial Thrusters", Vector3(0, 0.0, -350.0), Vector3(54, 120, 24), 650.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Stern Thrusters", Vector3(0, 0.0, 355.0), Vector3(110, 110, 24), 650.0, true, 15.0)
	_module(d, "sensors", "sensors", "Protomolecule Sensor Web", Vector3(0, 62.0, -140.0), Vector3(44, 18, 54), 620.0, true, 12.0)
	_module(d, "magazine", "magazine", "Port Torpedo Vault", Vector3(-92.0, 0.0, 20.0), Vector3(36, 36, 90), 1100.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Vault", Vector3(92.0, 0.0, 20.0), Vector3(36, 36, 90), 1100.0, false, 30.0, true)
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
