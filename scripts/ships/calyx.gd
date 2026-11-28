extends ShipDefs
## Aegis Chorus Directorate Calyx-class ECM & Missile Frigate — tri-petal radial bloom.


static func build() -> Dictionary:
	var d := _new_def("calyx", "Calyx-class ECM Missile Frigate", FACTION_CHORUS, "escort", 155.0)
	d.description = "Tri-petal Chorus saturation frigate wrapped in three swept sensor-jammer booms. Carries sixty long-range torpedoes across six radial tubes and blankets friendly squadrons in heavy ECM."
	d.names = ["ACD Calyx", "ACD Lotus", "ACD Halo", "ACD Prism", "ACD Echo", "ACD Chime"]
	d.merge({"max_g": 9.0, "ang_accel": 0.40, "max_ang_vel": 0.55, "rcs_g": 0.55, "armor": 52.0,
		"torpedoes": 60, "mass_t": 14000.0, "ecm": 0.90})
	# Slender central spire + 3 huge swept radial petal nacelles (120 deg apart)
	var spire := [
		_sec(-75.0, 4.0, 4.0), _sec(-52.0, 13.0, 13.0), _sec(-10.0, 18.0, 18.0),
		_sec(38.0, 20.0, 20.0), _sec(64.0, 15.0, 15.0),
	]
	_section(d, "spire", "Central Spire")
	_in_section(d, "spire")
	_loft(d, spire, "hull", Transform3D.IDENTITY, {"round": 18, "greeble": 14})
	_collar(d, spire, -75.0, -56.0, 0.2, "stripe", 18)
	_collar(d, spire, -57.0, -56.0, 0.32, "glow", 18)
	for z: float in [-18.0, 32.0]:
		_collar(d, spire, z, z + 4.0, 0.35, "hull2", 18)
		_collar(d, spire, z + 1.6, z + 2.4, 0.5, "glow", 18)
	_shell(d, spire, -50.0, -20.0, PI * 0.5, 0.5, 0.8, "hull3")
	_shell(d, spire, -12.0, 30.0, -PI * 0.5, 0.5, 0.8, "hull3")
	# 3 radial swept petal pods (each is its own breakable structural section!)
	for k in 3:
		var a := PI * 0.5 + k * TAU / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var rb := Basis(Vector3.BACK, a - PI * 0.5)
		var sid := "petal%d" % k
		_section(d, sid, "Missile Petal %d" % (k + 1), "spire", 1.8)
		_in_section(d, sid)
		var petal := [
			_sec(-62.0, 4.0, 4.0, 22.0), _sec(-42.0, 12.0, 10.0, 26.0),
			_sec(18.0, 15.0, 12.0, 28.0), _sec(46.0, 10.0, 9.0, 24.0),
		]
		_loft(d, petal, "hull2", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.28, "greeble": 10})
		_fin(d, rad * 12.0 + Vector3(0, 0, -4.0), rad, 14.0, 42.0, 2.2, "hull3")
		_seam(d, spire, -54.0, 58.0, a + PI / 3.0, 0.5, "glow")
		# Lit spine along the petal's outer face.
		var g0 := rad * 31.1 + Vector3(0, 0, -40.0)
		var g1 := rad * 34.1 + Vector3(0, 0, 18.0)
		var g2 := rad * 28.6 + Vector3(0, 0, 45.0)
		_strip(d, g0, g1, rad, 0.2, 0.6, "glow")
		_strip(d, g1, g2, rad, 0.2, 0.6, "glow")
		_fin(d, rad * 32.0 + Vector3(0, 0, -24.0), rad + Vector3(0, 0, -0.35), 16.0, 26.0, 1.4, "accent")
		# 2 forward launch tubes per petal (6 total!)
		for off_r: float in [23.0, 29.0]:
			var tp: Vector3 = rad * float(off_r) + Vector3(0, 0, -45.0)
			_box(d, tp, Vector3(2.8, 2.8, 1.0), "dark")
			_tube(d, tp + Vector3(0, 0, -1.0))
		# 3 radial PDCs per petal + stern cover
		_pdc(d, rad * 34.0 + Vector3(0, 0, -16.0), rad + Vector3(0, 0, -0.2))
		_pdc(d, rad * 34.0 + Vector3(0, 0, 22.0), rad + Vector3(0, 0, 0.25))
		_pdc(d, rad * 24.0 + Vector3(0, 0, 46.0), rad + Vector3(0, 0, 0.8))
		_light(d, rad * 44.0 + Vector3(0, 0, -34.0), "green" if k == 0 else ("red" if k == 1 else "white"), 0.9)
		# Outboard drive thruster on each petal
		var dp := rad * 22.0
		_bell(d, dp, [[44.0, 4.2], [50.0, 5.2], [56.0, 6.0]], "engine", Basis.IDENTITY, 16)
		_ring(d, dp, [[51.0, 5.4], [51.8, 5.6]], "glow", Basis.IDENTITY, 16)
		_drive(d, dp + Vector3(0, 0, 56.0), 5.0)
	_in_section(d, "spire")
	# Main central drive bell + 1 dorsal nose PDC + keel sniper gun
	_bell(d, Vector3.ZERO, [[62.0, 6.8], [69.0, 8.0], [76.0, 9.2]], "engine", Basis.IDENTITY, 20)
	_ring(d, Vector3.ZERO, [[70.4, 8.4], [71.0, 8.5]], "glow", Basis.IDENTITY, 20)
	_drive(d, Vector3(0, 0, 76.0), 7.8)
	_pdc(d, Vector3(0, 9.5, -40.0), Vector3.UP)
	_railgun(d, "keel", Vector3(0, -2.0, -76.0), Vector3.FORWARD, RAIL_KEEL,
		Vector3(0, -2.5, -42.0), Vector3(3.6, 3.6, 40.0), 220.0)
	# Modules & crew
	_module(d, "cic", "cic", "Swarm-Link CIC", Vector3(0, 1.0, -28.0), Vector3(9.0, 9.0, 14.0), 230.0, false, 25.0)
	_module(d, "quarters", "compartment", "Crew Spire", Vector3(0, 0.0, -4.0), Vector3(11.0, 11.0, 18.0), 270.0, false, 15.0)
	_module(d, "reactor", "reactor", "Fusion Core", Vector3(0, 0.0, 26.0), Vector3(11.0, 11.0, 16.0), 340.0, false, 60.0)
	_module(d, "drive", "drive", "Tri-Petal Drives", Vector3(0, 0.0, 52.0), Vector3(15.0, 15.0, 16.0), 360.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -58.0), Vector3(9.0, 9.0, 8.0), 140.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 58.0), Vector3(15.0, 15.0, 8.0), 140.0, true, 15.0)
	_module(d, "sensors", "sensors", "Tri-Boom ECM Suite", Vector3(0, 6.0, -50.0), Vector3(10.0, 8.0, 16.0), 180.0, true, 10.0)
	_module(d, "magazine", "magazine", "Radial Torpedo Drum", Vector3(0, 0.0, -14.0), Vector3(14.0, 14.0, 16.0), 250.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2.0, -26.0))
	_crew(d, "pilot", Vector3(2.0, 1.0, -30.0))
	_crew(d, "gunner", Vector3(-2.0, 1.0, -28.0))
	_crew(d, "engineer", Vector3(0, 1.5, 26.0))
	_crew(d, "engineer", Vector3(2.5, -1.5, 48.0))
	_crew(d, "crew", Vector3(-2.0, 0.0, -4.0))
	_crew(d, "crew", Vector3(2.0, 0.0, 6.0))
	return d
