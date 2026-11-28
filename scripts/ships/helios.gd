extends ShipDefs
## Aegis Chorus Directorate Helios-class Arsenal Ring-Cruiser — iconic orbital launch-ring capital ship.


static func build() -> Dictionary:
	var d := _new_def("helios", "Helios-class Arsenal Ring-Cruiser", FACTION_CHORUS, "capital", 360.0)
	d.description = "Flagship missile-storm carrier of the Aegis Chorus. A giant hexagonal torpedo launch-ring wraps around a sleek high-G central spire, unleashing 120-bird multi-axis Time-on-Target barrages."
	d.names = ["ACD Helios", "ACD Corona", "ACD Solaria", "ACD Zenith"]
	d.merge({"max_g": 7.0, "ang_accel": 0.14, "max_ang_vel": 0.24, "rcs_g": 0.30, "armor": 108.0,
		"torpedoes": 120, "mass_t": 115000.0, "ecm": 0.90})
	# Sleek central needle-spire + monumental hexagonal missile ring suspended on 6 radial spokes!
	var spire := [
		_sec(-180.0, 12.0, 12.0), _sec(-140.0, 30.0, 28.0), _sec(-50.0, 42.0, 40.0),
		_sec(65.0, 46.0, 44.0), _sec(145.0, 36.0, 36.0), _sec(170.0, 28.0, 28.0),
	]
	_section(d, "spire", "Central Spire")
	_section(d, "ring_top", "Dorsal Launch Ring", "spire", 2.4)
	_section(d, "ring_bot", "Ventral Launch Ring", "spire", 2.4)
	_in_section(d, "spire")
	_loft(d, spire, "hull", Transform3D.IDENTITY, {"round": 24, "greeble": 36})
	_collar(d, spire, -180.0, -146.0, 0.4, "stripe")
	_collar(d, spire, -147.5, -146.0, 0.7, "glow")
	for z: float in [-60.0, 58.0]:
		_collar(d, spire, z, z + 8.0, 1.0, "hull2")
		_collar(d, spire, z + 3.4, z + 4.6, 1.4, "glow")
	_shell(d, spire, -140.0, -66.0, PI * 0.5, 0.5, 1.6, "hull3")
	_shell(d, spire, 70.0, 150.0, PI * 0.5, 0.5, 1.4, "hull3")
	_shell(d, spire, -130.0, 50.0, -PI * 0.5, 0.5, 1.4, "hull3")
	for a: float in [PI * 0.2, PI * 0.8, -PI * 0.2, -PI * 0.8]:
		_seam(d, spire, -140.0, 150.0, a, 0.6, "glow")
	# Hexagonal Orbital Arsenal Ring at z = -30 .. +35 (radius ~86m!)
	for k in 6:
		var a := PI * 0.5 + k * PI / 3.0
		var a_next := a + PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var p0 := rad * 82.0 + Vector3(0, 0, -4.0)
		var p1 := Vector3(cos(a_next), sin(a_next), 0.0) * 82.0 + Vector3(0, 0, -4.0)
		_in_section(d, "ring_top" if sin(a) >= -0.1 else "ring_bot")
		# Radial structural spoke from spire to ring node
		_truss(d, rad * 22.0 + Vector3(0, 0, -4.0), rad * 72.0 + Vector3(0, 0, -4.0), Vector3(0, 0, 1), 8.0, 1.8, 8.0)
		# Ring node armored missile bastion (collide=true so hits on the ring register!)
		var rb := Basis(Vector3.BACK, a - PI * 0.5)
		var node_hull := [
			_sec(-36.0, 22.0, 18.0, 82.0), _sec(-24.0, 30.0, 24.0, 84.0),
			_sec(24.0, 30.0, 24.0, 84.0), _sec(34.0, 22.0, 18.0, 82.0),
		]
		_loft(d, node_hull, "hull2", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.26, "greeble": 8})
		# Connecting ring bridge beam to next hexagon vertex
		var seg_mid := (p0 + p1) * 0.5
		var seg_dir := (p1 - p0).normalized()
		var seg_len := p0.distance_to(p1)
		var seg_b := axes(Vector3.BACK, seg_dir)
		var nm := Vector3(seg_mid.x, seg_mid.y, 0.0).normalized()
		_box(d, seg_mid, Vector3(14.0, 12.0, seg_len), "hull", false, seg_b)
		_box(d, seg_mid + nm * 6.2, Vector3(10.0, 0.6, seg_len * 0.8), "hull3", false, seg_b)
		_box(d, seg_mid + Vector3(0, 0, -7.4), Vector3(1.0, 8.0, seg_len * 0.9), "hull2", false, seg_b)
		_strip(d, p0 + nm * 6.6, p1 + nm * 6.6, nm, 0.3, 1.2, "glow")
		# Missile cells across the ring's forward face.
		for c in 6:
			var cp := p0.lerp(p1, (float(c) + 1.0) / 7.0)
			_box(d, Vector3(cp.x, cp.y, -12.0), Vector3(3.2, 3.2, 0.6), "dark")
		# 2 forward torpedo launch tubes per ring bastion (12 tubes total — massive swarm volleys!)
		for off_r: float in [78.0, 88.0]:
			var tp: Vector3 = rad * float(off_r) + Vector3(0, 0, -37.0)
			_box(d, tp, Vector3(4.5, 4.5, 1.2), "dark")
			_tube(d, tp + Vector3(0, 0, -1.5))
		# 2 outer ring PDCs per vertex (12 ring PDCs + 6 spire PDCs = 18 total!)
		_pdc(d, rad * 98.0 + Vector3(0, 0, -14.0), rad + Vector3(0, 0, -0.25))
		_pdc(d, rad * 98.0 + Vector3(0, 0, 16.0), rad + Vector3(0, 0, 0.35))
		_light(d, rad * 98.0 + Vector3(0, 0, 0.0), "red" if cos(a) < -0.2 else ("green" if cos(a) > 0.2 else "white"), 1.8)
	# Spire weapons & aft drives
	_in_section(d, "spire")
	_railgun(d, "turret", Vector3(0, 22.0, -102.0), Vector3.UP, RAIL_MEDIUM, Vector3(0, 26.0, -102.0), Vector3(16, 9, 28), 380.0)
	_railgun(d, "turret", Vector3(0, -22.0, -102.0), Vector3.DOWN, RAIL_MEDIUM, Vector3(0, -26.0, -102.0), Vector3(16, 9, 28), 380.0)
	for side: float in [-1.0, 1.0]:
		_pdc(d, Vector3(side * 22.0, 0.0, -120.0), Vector3(side, 0, -0.2))
		_pdc(d, Vector3(side * 24.0, 0.0, 110.0), Vector3(side, 0, 0.3))
	_pdc(d, Vector3(0, 22.0, 130.0), Vector3(0, 0.8, 0.6))
	_pdc(d, Vector3(0, -22.0, 130.0), Vector3(0, -0.8, 0.6))
	# Tri-cluster high-G stern drives
	for k in 3:
		var a := PI * 0.5 + k * TAU / 3.0
		var dp := Vector3(cos(a), sin(a), 0.0) * 18.0
		_bell(d, dp, [[164.0, 10.5], [174.0, 12.5], [184.0, 14.5]], "engine", Basis.IDENTITY, 18)
		_ring(d, dp, [[175.6, 12.9], [176.6, 13.1]], "glow", Basis.IDENTITY, 18)
		_drive(d, dp + Vector3(0, 0, 184.0), 12.5)
	_in_section(d, "")
	# Modules & crew
	_module(d, "cic", "cic", "Swarm Command Nexus", Vector3(0, 4.0, -76.0), Vector3(18, 16, 26), 540.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fore Spire Decks", Vector3(0, 0.0, -32.0), Vector3(26, 24, 34), 640.0, false, 15.0)
	_module(d, "engineering", "compartment", "Drive Engineering", Vector3(0, 0.0, 56.0), Vector3(28, 28, 34), 720.0, false, 25.0)
	_module(d, "reactor", "reactor", "High-Flux Reactor", Vector3(0, 0.0, 106.0), Vector3(26, 26, 30), 860.0, false, 60.0)
	_module(d, "drive", "drive", "Tri-Drive Cluster", Vector3(0, 0.0, 150.0), Vector3(32, 32, 24), 880.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -152.0), Vector3(20, 20, 16), 280.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 154.0), Vector3(34, 34, 14), 280.0, true, 15.0)
	_module(d, "sensors", "sensors", "Swarm ECM Mast", Vector3(0, 18.0, -148.0), Vector3(14, 10, 24), 280.0, true, 10.0)
	_module(d, "magazine", "magazine", "Dorsal Ring Magazine", Vector3(0, 82.0, -4.0), Vector3(24, 20, 44), 560.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Ventral Ring Magazine", Vector3(0, -82.0, -4.0), Vector3(24, 20, 44), 560.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 6.0, -74.0))
	_crew(d, "pilot", Vector3(4.0, 4.0, -80.0))
	_crew(d, "gunner", Vector3(-4.0, 4.0, -78.0))
	_crew(d, "gunner", Vector3(-6.0, 2.0, -68.0))
	_crew(d, "engineer", Vector3(0, 6.0, 106.0))
	_crew(d, "engineer", Vector3(6.0, -4.0, 56.0))
	_crew(d, "crew", Vector3(0, 6.0, -32.0))
	_crew(d, "crew", Vector3(-8.0, -2.0, -20.0))
	_crew(d, "crew", Vector3(8.0, 2.0, 20.0))
	_crew(d, "crew", Vector3(0, -6.0, 134.0))
	return d
