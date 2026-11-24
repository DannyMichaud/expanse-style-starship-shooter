extends ShipDefs
## Laconian Imperial Navy Proteus-class battlecruiser — twin-mandible organic predator.


static func build() -> Dictionary:
	var d := _new_def("proteus", "Proteus-class Battlecruiser", FACTION_LACONIA, "capital", 320.0)
	d.description = "First-generation Laconian orbital shipyard warship. Twin sweeping forward mandibles frame a bioluminescent sensor well, backed by heavy hypervelocity railgun turrets and self-healing carbon-silicate armor."
	d.names = ["LIN Proteus", "LIN Whirlwind Fang", "LIN Sovereign Will", "LIN Pale Crown", "LIN Laconia's Spear"]
	d.merge({"max_g": 7.5, "ang_accel": 0.14, "max_ang_vel": 0.24, "rcs_g": 0.30, "armor": 135.0,
		"torpedoes": 36, "mass_t": 95000.0, "ecm": 0.85, "hull_regen": 1.4})
	# Swept organic central spine + twin curved forward mandibles + ribbed stern nacelle ring
	var spine := [
		_sec(-75.0, 26.0, 24.0, 0.0), _sec(-40.0, 46.0, 40.0, 2.0), _sec(20.0, 56.0, 48.0, 1.0),
		_sec(90.0, 50.0, 44.0, 0.0), _sec(145.0, 38.0, 36.0, 0.0),
	]
	_section(d, "spine", "Vertebral Spine")
	_section(d, "port_mandible", "Port Mandible", "spine", 2.0)
	_section(d, "stbd_mandible", "Starboard Mandible", "spine", 2.0)
	_section(d, "aft", "Engine Carapace", "spine", 2.0)
	_in_section(d, "spine")
	_loft(d, spine, "hull", Transform3D.IDENTITY, {"round": 14, "greeble": 28})
	# Bioluminescent vertebral rib rings along the spine
	for z in [-55.0, -25.0, 5.0, 35.0, 65.0, 95.0]:
		var e := hull_extent(spine, z)
		_ring(d, Vector3(0, e[2], 0), [[z - 3.0, e[0] * 0.53], [z + 3.0, e[0] * 0.55]], "hull2", Basis.IDENTITY, 16)
		_ring(d, Vector3(0, e[2], 0), [[z - 0.8, e[0] * 0.56], [z + 0.8, e[0] * 0.56]], "stripe", Basis.IDENTITY, 16)
	# Twin iconic forward curved mandibles reaching to z=-160m
	for side in [-1.0, 1.0]:
		var sid := "port_mandible" if side < 0 else "stbd_mandible"
		_in_section(d, sid)
		var mand := [
			_sec(-160.0, 5.0, 8.0, 0.0, side * 14.0),
			_sec(-130.0, 14.0, 18.0, 1.0, side * 26.0),
			_sec(-90.0, 20.0, 24.0, 2.0, side * 28.0),
			_sec(-42.0, 22.0, 26.0, 1.0, side * 20.0),
		]
		_loft(d, mand, "hull", Transform3D.IDENTITY, {"round": 10, "greeble": 12})
		_fin(d, Vector3(side * 26.0, 0.0, -108.0), Vector3(side * 1.0, 0.12, 0.45), 24.0, 54.0, 2.8, "hull2")
		_fin(d, Vector3(side * 28.0, 0.0, -96.0), Vector3(side * 1.0, -0.15, 0.5), 18.0, 38.0, 1.6, "accent")
		_light(d, Vector3(side * 16.0, 4.0, -158.0), "red" if side < 0 else "green", 1.6)
		# Forward torpedo battery tucked into mandible roots
		for ty in [-6.0, 0.0, 6.0]:
			_box(d, Vector3(side * 26.0, ty, -131.0), Vector3(4.0, 4.0, 1.0), "dark")
			_tube(d, Vector3(side * 26.0, ty, -132.0))
	# Glowing recessed protomolecule sensor node between the mandibles
	_in_section(d, "spine")
	_bell(d, Vector3(0, 0, 0), [[-84.0, 10.0], [-74.0, 14.0], [-68.0, 10.0]], "accent", Basis.IDENTITY, 16)
	# Swept dorsal/ventral crests
	_fin(d, Vector3(0, 22.0, -8.0), Vector3(0, 1.0, 0.42), 26.0, 95.0, 4.2, "hull2")
	_fin(d, Vector3(0, -21.0, 12.0), Vector3(0, -1.0, 0.42), 24.0, 88.0, 3.8, "hull2")
	# Aft organic 3-pod radial drive cluster
	_in_section(d, "aft")
	for k in 3:
		var a := PI * 0.5 + k * TAU / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var pod_p := rad * 26.0
		_bell(d, pod_p, [[110.0, 14.0], [142.0, 15.0], [148.0, 11.0]], "hull2", Basis.IDENTITY, 16)
		_bell(d, pod_p, [[148.0, 10.0], [156.0, 12.5], [164.0, 14.0]], "engine", Basis.IDENTITY, 18)
		_ring(d, pod_p, [[156.0, 12.8], [158.0, 13.3]], "accent", Basis.IDENTITY, 18)
		_drive(d, pod_p + Vector3(0, 0, 164.0), 12.0)
		_fin(d, rad * 36.0 + Vector3(0, 0, 126.0), rad + Vector3(0, 0, 0.5), 24.0, 36.0, 3.0, "hull")
	_in_section(d, "")
	# Weapons: 2 heavy Laconian dorsal/ventral turrets + 16 precision PDCs
	_railgun(d, "turret", Vector3(0, 26.0, 10.0), Vector3.UP, RAIL_LACONIAN_HEAVY, Vector3(0, 29.0, 10.0), Vector3(18, 10, 30), 460.0)
	_railgun(d, "turret", Vector3(0, -25.0, 24.0), Vector3.DOWN, RAIL_LACONIAN_HEAVY, Vector3(0, -28.0, 24.0), Vector3(18, 10, 30), 460.0)
	for side in [-1.0, 1.0]:
		_pdc(d, Vector3(side * 34.0, 6.0, -110.0), Vector3(side, 0.3, -0.2))
		_pdc(d, Vector3(side * 34.0, -6.0, -110.0), Vector3(side, -0.3, -0.2))
		_pdc(d, Vector3(side * 28.0, 14.0, -20.0), Vector3(side, 0.5, 0.0))
		_pdc(d, Vector3(side * 28.0, -14.0, -20.0), Vector3(side, -0.5, 0.0))
		_pdc(d, Vector3(side * 28.0, 14.0, 65.0), Vector3(side, 0.5, 0.2))
		_pdc(d, Vector3(side * 28.0, -14.0, 65.0), Vector3(side, -0.5, 0.2))
	_pdc(d, Vector3(0, 25.0, -40.0), Vector3.UP)
	_pdc(d, Vector3(0, -24.0, -40.0), Vector3.DOWN)
	_pdc(d, Vector3(0, 24.0, 105.0), Vector3(0, 0.8, 0.6))
	_pdc(d, Vector3(0, -24.0, 105.0), Vector3(0, -0.8, 0.6))
	_light(d, Vector3(0, 32.0, 80.0), "white", 1.8)
	# Modules & crew
	_module(d, "cic", "cic", "Imperial CIC", Vector3(0, 2.0, -32.0), Vector3(18.0, 14.0, 24.0), 560.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fore Crew Decks", Vector3(0, 4.0, -6.0), Vector3(26.0, 20.0, 28.0), 650.0, false, 15.0)
	_module(d, "engineering", "compartment", "Protomolecule Foundry", Vector3(0, 0.0, 56.0), Vector3(30.0, 26.0, 30.0), 720.0, false, 25.0)
	_module(d, "reactor", "reactor", "Anti-Matter Core", Vector3(0, 0.0, 96.0), Vector3(24.0, 24.0, 28.0), 860.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0.0, 134.0), Vector3(32.0, 30.0, 22.0), 900.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -120.0), Vector3(36.0, 20.0, 16.0), 280.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 138.0), Vector3(44.0, 44.0, 14.0), 280.0, true, 15.0)
	_module(d, "sensors", "sensors", "Deep Array", Vector3(0, 0.0, -76.0), Vector3(18.0, 18.0, 14.0), 280.0, true, 10.0)
	_module(d, "magazine", "magazine", "Port Missile Well", Vector3(-24.0, 0.0, -100.0), Vector3(14.0, 14.0, 26.0), 480.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Missile Well", Vector3(24.0, 0.0, -100.0), Vector3(14.0, 14.0, 26.0), 480.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 4.0, -30.0))
	_crew(d, "pilot", Vector3(3.0, 2.0, -36.0))
	_crew(d, "gunner", Vector3(-3.0, 2.0, -34.0))
	_crew(d, "gunner", Vector3(-4.0, 0.0, -24.0))
	_crew(d, "engineer", Vector3(0, 4.0, 96.0))
	_crew(d, "engineer", Vector3(6.0, -4.0, 56.0))
	_crew(d, "crew", Vector3(0, 6.0, -6.0))
	_crew(d, "crew", Vector3(-8.0, 2.0, 20.0))
	_crew(d, "crew", Vector3(8.0, -2.0, 20.0))
	_crew(d, "crew", Vector3(0, 0.0, 120.0))
	return d
