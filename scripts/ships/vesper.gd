extends ShipDefs
## Aegis Chorus Directorate Vesper-class Swarm Dart — tri-wing high-G stealth interceptor.


static func build() -> Dictionary:
	var d := _new_def("vesper", "Vesper-class Swarm Dart", FACTION_CHORUS, "strike", 58.0)
	d.description = "Razor-thin tri-wing swarm interceptor capable of 14g flanking sprints. Packs twenty long-range torpedoes into three radial wing pods behind a low-observability ceramic nose."
	d.names = ["ACD Vesper", "ACD Lyra", "ACD Strix", "ACD Cygnus", "ACD Swift", "ACD Manta"]
	d.merge({"max_g": 14.0, "ang_accel": 1.1, "max_ang_vel": 1.35, "rcs_g": 0.95, "armor": 26.0,
		"torpedoes": 20, "mass_t": 1350.0, "ecm": 0.88, "stealth_range": 16000.0})
	# Sleek ceramic-ivory needle spire + 3 radial 120-degree delta blades with wing-root torpedo pods!
	var needle := [
		_sec(-29.0, 1.4, 1.4), _sec(-20.0, 5.2, 5.2), _sec(-4.0, 8.6, 8.6),
		_sec(14.0, 9.2, 9.2), _sec(24.0, 6.8, 6.8),
	]
	_section(d, "core", "Needle Core")
	_section(d, "fore", "Cockpit", "core")
	_section(d, "aft", "Drive Mount", "core")
	_loft(d, needle.slice(0, 3), "hull", Transform3D.IDENTITY, {"round": 14, "greeble": 4, "section": "fore"})
	_loft(d, needle.slice(2, 4), "hull", Transform3D.IDENTITY, {"round": 14, "greeble": 4, "section": "core"})
	_loft(d, needle.slice(3), "hull", Transform3D.IDENTITY, {"round": 14, "greeble": 2, "section": "aft"})
	_collar(d, needle, -29.0, -19.0, 0.1, "stripe", 14)
	_collar(d, needle, -19.4, -18.8, 0.16, "glow", 14)
	_collar(d, needle, -4.0, -2.6, 0.15, "hull2", 14)
	_collar(d, needle, 14.0, 15.2, 0.15, "hull2", 14)
	_collar(d, needle, 14.4, 14.8, 0.22, "glow", 14)
	_shell(d, needle, -16.0, -4.0, PI * 0.5, 0.42, 0.35, "hull3")
	_shell(d, needle, -4.0, 12.0, PI * 0.5, 0.42, 0.35, "hull3")
	# 3 radial swept delta wings (120 degrees apart) with ceramic trim & torpedo pods
	for k in 3:
		var a := PI * 0.5 + k * TAU / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		_fin(d, rad * 4.4 + Vector3(0, 0, -2.0), rad + Vector3(0, 0, 0.42), 14.5, 24.0, 1.1, "hull")
		_fin(d, rad * 4.8 + Vector3(0, 0, 1.0), rad + Vector3(0, 0, 0.5), 11.5, 16.0, 0.55, "hull3")
		for span in [[-17.0, -4.0], [-4.0, 14.0], [14.0, 20.0]]:
			_seam(d, needle, span[0], span[1], a + PI / 3.0, 0.22, "glow")
		# Wing-root torpedo launcher pod
		var tp := rad * 6.8 + Vector3(0, 0, -6.0)
		_bell(d, tp, [[-4.0, 1.3], [5.0, 1.5], [7.0, 1.1]], "hull2", Basis.IDENTITY, 10)
		_ring(d, tp, [[-3.3, 1.38], [-2.9, 1.4]], "glow", Basis.IDENTITY, 10)
		_tube(d, tp + Vector3(0, 0, -4.5))
		_pdc(d, rad * 5.2 + Vector3(0, 0, 12.0), rad + Vector3(0, 0, 0.25))
		_light(d, rad * 18.0 + Vector3(0, 0, 8.0), "green" if k == 0 else ("red" if k == 1 else "white"), 0.35)
	_pdc(d, Vector3(0, 0, -12.0) + Vector3(0, 4.4, 0), Vector3.UP)
	# High-output Epstein bell
	_bell(d, Vector3.ZERO, [[23.0, 3.2], [26.0, 4.0], [29.0, 4.8]], "engine", Basis.IDENTITY, 18)
	_bell(d, Vector3.ZERO, [[21.0, 3.6], [23.5, 3.9], [24.0, 3.2]], "hull2", Basis.IDENTITY, 18)
	_ring(d, Vector3.ZERO, [[26.6, 4.25], [27.0, 4.35]], "glow", Basis.IDENTITY, 18)
	_drive(d, Vector3(0, 0, 29.0), 4.0)
	# Light nose sniper railgun
	_bell(d, Vector3(0, -1.0, -29.0), [[-1.5, 0.45], [0.5, 0.55]], "metal", Basis.IDENTITY, 8)
	_railgun(d, "keel", Vector3(0, -1.0, -30.5), Vector3.FORWARD, RAIL_LIGHT,
		Vector3(0, -1.5, -14.0), Vector3(1.8, 1.8, 22.0), 120.0)
	# Modules & crew
	_module(d, "cic", "cic", "Neural Cockpit", Vector3(0, 0.5, -12.0), Vector3(3.6, 3.6, 6.5), 110.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crash Couches", Vector3(0, 0.0, -2.0), Vector3(5.0, 5.0, 6.5), 130.0, false, 15.0)
	_module(d, "reactor", "reactor", "High-Flux Core", Vector3(0, 0.0, 9.5), Vector3(4.8, 4.8, 5.5), 150.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0.0, 19.5), Vector3(5.2, 5.2, 6.0), 170.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -22.0), Vector3(4.5, 4.5, 4.0), 65.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 18.0), Vector3(8.0, 8.0, 3.5), 65.0, true, 15.0)
	_module(d, "sensors", "sensors", "ECM Nose Cone", Vector3(0, 1.5, -24.0), Vector3(2.8, 2.8, 7.0), 75.0, true, 10.0)
	_module(d, "magazine", "magazine", "Radial Missile Pods", Vector3(0, 0.0, -5.0), Vector3(8.5, 8.5, 7.0), 100.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 1.0, -11.0))
	_crew(d, "pilot", Vector3(0.7, 0.5, -14.0))
	_crew(d, "gunner", Vector3(-0.7, 0.5, -13.0))
	_crew(d, "engineer", Vector3(0.5, 0.0, 9.0))
	_crew(d, "crew", Vector3(-0.8, -0.8, 2.0))
	return d
