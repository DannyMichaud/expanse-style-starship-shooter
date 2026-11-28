extends ShipDefs
## Laconian Imperial Navy Magnetar-class Dreadnought: an 850 m hull grown by
## the alien construction platform over Laconia, then fitted out for human
## crews. The grown hull's bow parts into two great jaws around the Axial
## Magnetic Field Projector (a spindle wound in lit coils), carapace sponsons
## swell along its flanks and six drives sit in a fluted crown at the stern.
## Everything human is bolted on in panelled plate: the command block on its
## back, gun barbettes, habitat decks on the sponsons, PDC mounts and masts.


static func build() -> Dictionary:
	var d := _new_def("magnetar", "Magnetar-class Dreadnought", FACTION_LACONIA, "capital", 850.0)
	d.description = "The dreaded apex predator of the Laconian Empire. Grown in orbital alien shipyards, this 850-meter leviathan regenerates its carbon-silicate hull under fire and mounts the apocalyptic Axial Magnetic Field Projector between the jaws of its split bow."
	d.names = ["LIN Heart of the Tempest", "LIN Eye of the Typhoon", "LIN Voice of the Whirlwind"]
	d.merge({"max_g": 4.8, "ang_accel": 0.038, "max_ang_vel": 0.095, "rcs_g": 0.14, "armor": 225.0,
		"torpedoes": 80, "mass_t": 900000.0, "ecm": 0.90, "hull_regen": 2.2})
	var body := _smooth([
		_sec(-170, 60, 44, 0), _sec(-140, 104, 78, 0), _sec(-90, 136, 102, 0), _sec(-10, 160, 118, 0),
		_sec(90, 166, 120, 0), _sec(190, 150, 112, 0), _sec(270, 124, 98, 0), _sec(320, 108, 90, 0),
		_sec(352, 100, 86, 0)], 4)
	_section(d, "core", "Vertebral Citadel")
	_section(d, "arch_top", "Dorsal Jaw", "core", 2.8)
	_section(d, "arch_bot", "Ventral Jaw", "core", 2.8)
	_section(d, "port_wing", "Port Carapace Sponson", "core", 2.4)
	_section(d, "stbd_wing", "Starboard Carapace Sponson", "core", 2.4)
	_section(d, "stern", "Drive Crown", "core", 2.6)
	_loft(d, _span(body, -170.0, 300.0), "alien", Transform3D.IDENTITY, {"round": 32, "section": "core"})
	_loft(d, _span(body, 300.0, 352.0), "alien", Transform3D.IDENTITY, {"round": 32, "section": "stern"})

	_in_section(d, "core")
	# Carapace: overlapping grown scales down the back and belly.
	var scales := [[-150.0, -40.0, 0.56], [-70.0, 50.0, 0.62], [20.0, 140.0, 0.6], [110.0, 230.0, 0.56], [200.0, 300.0, 0.48]]
	for sc: Array in scales:
		_shell(d, body, sc[0], sc[1], PI * 0.5, sc[2], 4.0, "alien2")
		_shell(d, body, sc[0] + 10.0, sc[1] + 10.0, -PI * 0.5, sc[2] * 0.9, 3.4, "alien2")
	# Dorsal and ventral crests carrying the turret mounds; spines along them.
	for dir: float in [1.0, -1.0]:
		_tier(d, body, [[-120, 1.0, 1.0], [-90, 10, 6], [-40, 16, 10], [40, 16, 11], [150, 14, 10], [230, 10, 7],
			[270, 1.0, 1.0]], dir, "alien2", {"round": 14, "collide": false})
	var mounds := [[-20.0, 1.0], [110.0, 1.0], [-10.0, -1.0], [120.0, -1.0]]
	for m: Array in mounds:
		var z: float = m[0]
		var dir: float = m[1]
		# Human gun barbettes bolted down onto the grown hull.
		var bb := _tier(d, body, [[z - 30, 26, 2.0], [z - 24, 34, 13], [z + 24, 36, 13.5], [z + 30, 28, 2.0]], dir, "hull2",
			{"chamfer": 0.3, "greeble": 10, "collide": false})
		_band(d, bb, z - 20.0, z - 18.0, "stripe", 0.5, 0.3)
		var p := round_point(body, z, PI * 0.5 * dir)
		_railgun(d, "turret", p + Vector3(0, dir * 13.5, 0), Vector3.UP * dir, RAIL_LACONIAN_HEAVY,
			p + Vector3(0, dir * 8.0, 0), Vector3(26, 14, 42), 680.0)
	for z: float in [30.0, 60.0, 220.0, 250.0]:
		var p := round_point(body, z, PI * 0.5, 8.0)
		_fin(d, p, Vector3(0, 1.0, 0.7), 22.0 - absf(z - 120.0) * 0.04, 26.0, 3.0, "alien2")
	# Human command block astride the dorsal crest, bridge on its prow.
	var cmd := _tier(d, body, [[140.0, 22.0, 2.0], [146.0, 34.0, 20.0], [196.0, 34.0, 19.0], [202.0, 24.0, 2.0]], 1.0, "hull",
		{"chamfer": 0.25, "greeble": 14})
	var brg := _tier(d, cmd, [[148.0, 16.0, 0.5], [152.0, 24.0, 8.0], [176.0, 24.0, 8.0], [180.0, 18.0, 0.5]], 1.0, "hull2",
		{"chamfer": 0.3})
	_plate(d, cmd, 150.0, 194.0, "top", -0.85, 0.85, 0.6, "hull3", 0.25)
	_band(d, cmd, 186.0, 188.0, "stripe", 0.6, 0.25)
	_windows(d, cmd, 146.0, 196.0, [0.45, 0.0], 1.2, 0.25, 7)
	_windows(d, brg, 153.0, 176.0, [0.3], 1.0, 0.3, 8)
	_mast(d, hull_point(brg, 166.0, "top", 0.4, 0.3), 16.0, 0.6)
	_mast(d, hull_point(brg, 170.0, "top", -0.5, 0.3), 10.0, 0.5)
	for sx: float in [-1.0, 1.0]:
		var f := "left" if sx < 0 else "right"
		_text(d, "LIN", hull_point(cmd, 176.0, f, -0.4, 0.25, 0.6), Vector3(sx, 0, 0), Vector3.UP, 7.0)
	_hatch(d, round_point(body, 40.0, -PI * 0.5, 0.2), Vector3.DOWN, 34.0, 22.0, 1.4)
	# Lit seams along the flanks, crest bases and gills aft.
	for sx: float in [-1.0, 1.0]:
		var f := 0.0 if sx > 0 else PI
		for a: float in [0.62, -0.62]:
			_seam(d, body, -120.0, 270.0, f + sx * a, 1.6, "glow")
		_seam(d, body, -150.0, 300.0, PI * 0.5 - sx * 0.2, 1.4, "glow")
		_seam(d, body, -150.0, 300.0, -PI * 0.5 + sx * 0.2, 1.4, "glow")
		for g in 5:
			var z0 := 250.0 + g * 14.0
			_seam(d, body, z0, z0 + 22.0, f - sx * (0.95 - g * 0.08), 1.4, "glow", 0.0, 8)
	_light(d, round_point(body, 60.0, PI * 0.5, 13.0), "white", 3.5)

	# The jaws, reaching far past the head around the projector.
	for dir: float in [1.0, -1.0]:
		_in_section(d, "arch_top" if dir > 0 else "arch_bot")
		var jaw := _smooth([
			_sec(-100, 120, 50, dir * 26), _sec(-170, 104, 50, dir * 44), _sec(-250, 84, 44, dir * 58),
			_sec(-330, 62, 34, dir * 54), _sec(-390, 38, 20, dir * 40), _sec(-425, 12, 7, dir * 28),
			_sec(-436, 2, 1.5, dir * 24)], 4)
		_loft(d, jaw, "alien", Transform3D.IDENTITY, {"round": 28})
		_shell(d, jaw, -400.0, -150.0, PI * 0.5 * dir, 0.6, 3.0, "alien2")
		_seam(d, jaw, -420.0, -150.0, -PI * 0.5 * dir, 2.0, "glow")
		for sx: float in [-1.0, 1.0]:
			var f := 0.0 if sx > 0 else PI
			_seam(d, jaw, -410.0, -120.0, f + sx * dir * 0.35, 3.0, "alien2", 0.6)
			_seam(d, jaw, -400.0, -140.0, f - sx * dir * 0.2, 1.2, "glow")
			_light(d, round_point(jaw, -420.0, f, 0.6), "red" if sx < 0 else "green", 3.2)
		# Human PDC mounts on plated pedestals.
		for z: float in [-340.0, -240.0, -150.0]:
			var p := round_point(jaw, z, PI * 0.5 * dir, 0.0)
			_box(d, p + Vector3(0, dir * 1.6, 0), Vector3(5.0, 4.0, 6.0), "hull2")
			_pdc(d, p + Vector3(0, dir * 4.0, 0), Vector3(0, dir, -0.25))
		for sx: float in [-1.0, 1.0]:
			_pdc(d, round_point(jaw, -210.0, PI * 0.5 * dir - sx * dir * 0.9, 1.0), Vector3(sx * 0.6, dir * 0.8, 0.0))

	# The Axial Magnetic Field Projector: a spindle wound in lit coils.
	_in_section(d, "core")
	_bell(d, Vector3.ZERO, [[-330.0, 4.0], [-312.0, 12.0], [-250.0, 18.0], [-180.0, 24.0], [-150.0, 30.0]], "alien2", Basis.IDENTITY, 24)
	for k in 7:
		var rz := -300.0 + k * 22.0
		var rr := 26.0 + k * 2.2
		_ring(d, Vector3.ZERO, [[rz - 4.0, rr], [rz + 4.0, rr + 1.5]], "alien", Basis.IDENTITY, 28)
		_ring(d, Vector3.ZERO, [[rz - 1.2, rr - 1.2], [rz + 1.2, rr - 1.2]], "glow", Basis.IDENTITY, 28)
	_bell(d, Vector3.ZERO, [[-336.0, 2.0], [-330.0, 5.0]], "glow", Basis.IDENTITY, 16)
	for a: float in [0.0, PI * 0.5, PI, PI * 1.5]:
		var r := Vector3(cos(a), sin(a), 0.0)
		_strip(d, r * 22.0 + Vector3(0, 0, -300.0), r * 30.0 + Vector3(0, 0, -150.0), r.cross(Vector3.BACK), 2.0, 4.0, "alien2")
	_railgun(d, "keel", Vector3(0.0, 0.0, -340.0), Vector3.FORWARD, RAIL_MAGNETIC,
		Vector3(0.0, 0.0, -230.0), Vector3(34.0, 34.0, 120.0), 1400.0)

	# Carapace sponsons swelling along the flanks: torpedo vaults and PDC galleries.
	for sx: float in [-1.0, 1.0]:
		_in_section(d, "port_wing" if sx < 0 else "stbd_wing")
		var spon := _smooth([
			_sec(-150, 16, 18, 0, sx * 64), _sec(-110, 44, 50, 0, sx * 86), _sec(-20, 58, 62, 0, sx * 100),
			_sec(110, 58, 62, 0, sx * 104), _sec(210, 40, 44, 0, sx * 94), _sec(260, 14, 16, 0, sx * 78)], 4)
		_loft(d, spon, "alien", Transform3D.IDENTITY, {"round": 24})
		_shell(d, spon, -120.0, 200.0, 0.0 if sx > 0 else PI, 0.6, 3.0, "alien2")
		var f := 0.0 if sx > 0 else PI
		# Human habitat deck strapped along the sponson's back.
		var hab := _tier(d, spon, [[-56.0, 18.0, 1.0], [-50.0, 28.0, 10.0], [70.0, 28.0, 10.0], [76.0, 18.0, 1.0]], 1.0, "hull",
			{"chamfer": 0.3, "greeble": 16})
		_plate(d, hab, -44.0, 64.0, "top", -0.8, 0.8, 0.5, "hull3", 0.3)
		_band(d, hab, -40.0, -38.0, "stripe", 0.5, 0.3)
		_windows(d, hab, -48.0, 68.0, [0.25], 1.0, 0.3, 10 + int(sx))
		_text(d, "21" if sx < 0 else "12", hull_point(hab, 40.0, "left" if sx < 0 else "right", 0.0, 0.3, 0.5),
			Vector3(sx, 0, 0), Vector3.UP, 5.0)
		for z: float in [-30.0, 40.0]:
			_hatch(d, hull_point(hab, z, "top", 0.0, 0.3, 0.3), Vector3.UP, 8.0, 6.0, 0.6)
		_seam(d, spon, -130.0, 240.0, f + 0.5 * sx, 1.4, "glow")
		_seam(d, spon, -130.0, 240.0, f - 0.5 * sx, 1.4, "glow")
		_wing(d, spon, sx, [[-60, 0.0, 6.0], [20, 18.0, 6.0], [140, 50.0, 4.6], [200, 62.0, 3.4], [222, 4.0, 2.0]], "alien", -6.0)
		_wing(d, spon, sx, [[0, 0.0, 2.4], [80, 20.0, 2.4], [170, 44.0, 2.0], [196, 2.0, 1.0]], "alien2", -3.0)
		# Forward torpedo battery in the sponson's brow.
		for k in 5:
			var a := f + (float(k) - 2.0) * 0.32
			var p := round_point(spon, -112.0, a, -1.0)
			_box(d, p, Vector3(5.0, 5.0, 3.0), "dark")
			_tube(d, p + Vector3(0, 0, -3.0))
		for z: float in [-60.0, 30.0, 120.0, 200.0]:
			for a: float in [0.7, -0.7]:
				_pdc(d, round_point(spon, z, f + a * sx, 1.0), Vector3(sx, a, 0.0))

	# Six drives in a fluted crown at the stern.
	_in_section(d, "stern")
	_bell(d, Vector3.ZERO, [[330.0, 46.0], [356.0, 60.0], [372.0, 78.0], [378.0, 80.0]], "alien2", Basis.IDENTITY, 36)
	for k in 6:
		var a := PI * 0.5 + k * PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var np := rad * 54.0
		_bell(d, np, [[360.0, 17.0], [376.0, 20.0], [382.0, 19.0]], "alien", Basis.IDENTITY, 20)
		_bell(d, np, [[378.0, 16.0], [394.0, 21.0], [410.0, 25.0]], "engine", Basis.IDENTITY, 24)
		# Human Epstein drives seated in the grown nozzle rims.
		_ring(d, np, [[381.0, 18.6], [383.0, 19.0]], "metal", Basis.IDENTITY, 24)
		_ring(d, np, [[376.0, 20.2], [377.0, 20.3]], "glow", Basis.IDENTITY, 20)
		_drive(d, np + Vector3(0, 0, 410.0), 22.0)
		_fin(d, rad.rotated(Vector3.BACK, PI / 6.0) * 74.0 + Vector3(0, 0, 340.0),
			rad.rotated(Vector3.BACK, PI / 6.0) + Vector3(0, 0, 0.5), 30.0, 46.0, 4.0, "alien")
	for k in [0, 2, 4]:
		var a: float = PI * 0.5 + float(k) * PI / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		_pdc(d, rad * 82.0 + Vector3(0, 0, 370.0), rad + Vector3(0, 0, 0.8))
	_in_section(d, "")

	_module(d, "cic", "cic", "Imperial War Room", Vector3(0, 8.0, -20.0), Vector3(36, 26, 48), 1400.0, false, 30.0)
	_module(d, "quarters", "compartment", "Fore Citadel Decks", Vector3(0, 26.0, 50.0), Vector3(60, 38, 70), 1600.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Aft Citadel Decks", Vector3(0, -26.0, 60.0), Vector3(60, 38, 70), 1600.0, false, 15.0)
	_module(d, "engineering", "compartment", "Alien Matter Foundry", Vector3(0, 0.0, 165.0), Vector3(72, 64, 65), 1800.0, false, 30.0)
	_module(d, "reactor", "reactor", "Antimatter Singularity Core", Vector3(0, 0.0, 245.0), Vector3(58, 56, 60), 2400.0, false, 70.0)
	_module(d, "drive", "drive", "Imperial Epstein Crown", Vector3(0, 0.0, 318.0), Vector3(78, 70, 52), 2200.0, false, 65.0)
	_module(d, "rcs_fore", "rcs", "Jaw Thrusters", Vector3(0, 0.0, -380.0), Vector3(54, 120, 24), 650.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Stern Thrusters", Vector3(0, 0.0, 350.0), Vector3(110, 110, 24), 650.0, true, 15.0)
	_module(d, "sensors", "sensors", "Protomolecule Sensor Web", Vector3(0, 58.0, -150.0), Vector3(44, 18, 54), 620.0, true, 12.0)
	_module(d, "magazine", "magazine", "Port Torpedo Vault", Vector3(-100.0, 0.0, 20.0), Vector3(36, 36, 90), 1100.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Vault", Vector3(100.0, 0.0, 20.0), Vector3(36, 36, 90), 1100.0, false, 30.0, true)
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
