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
	_fuselage(d.parts[0], d.parts[1], d.parts[2])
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
		var tip := _fin(d, rad * 4.4 + Vector3(0, 0, -2.0), rad + Vector3(0, 0, 0.42), 14.5, 24.0, 1.1, "hull")
		_blade_ribs(d.parts[-1])
		_fin(d, rad * 4.8 + Vector3(0, 0, 1.0), rad + Vector3(0, 0, 0.5), 11.5, 16.0, 0.55, "hull3")
		for span in [[-17.0, -4.0], [-4.0, 14.0], [14.0, 20.0]]:
			_seam(d, needle, span[0], span[1], a + PI / 3.0, 0.22, "glow")
		# Wing-root torpedo launcher pod
		var tp := rad * 6.8 + Vector3(0, 0, -6.0)
		_bell(d, tp, [[-4.0, 1.3], [5.0, 1.5], [7.0, 1.1]], "hull2", Basis.IDENTITY, 10)
		_ring(d, tp, [[-3.3, 1.38], [-2.9, 1.4]], "glow", Basis.IDENTITY, 10)
		_tube(d, tp + Vector3(0, 0, -4.5))
		_pdc(d, rad * 5.2 + Vector3(0, 0, 12.0), rad + Vector3(0, 0, 0.25))
		_light(d, tip, "green" if k == 0 else ("red" if k == 1 else "white"), 0.35)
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


## Between each pair of vanes the ceramic nose ends in a pair of
## faceted lips. Place each length on its own side of the hull seam.
static func _fuselage(fore: Dictionary, core: Dictionary, aft: Dictionary) -> void:
	for i in 3:
		var rb := Basis(Vector3.BACK, i * TAU / 3.0)
		var first: int = fore.get("skins", []).size()
		_skin(fore, [_sec(-26.7, 0.57, 0.31, 1.21), _sec(-21.3, 1.54, 0.65, 2.38),
			_sec(-19.46, 1.92, 0.7, 2.74)], "hull3", 0.65)
		_skin(fore, [_sec(-18.82, 1.13, 0.78, 2.64), _sec(-14, 3.2, 1.92, 3.37),
			_sec(-9, 3.87, 2.34, 3.68), _sec(-5.7, 3.24, 1.69, 3.95), _sec(-4, 1.65, 1.42, 4)], "hull2", 0.67)
		for s: float in [-1, 1]:
			_skin(fore, [_sec(-17, 0.51, 0.4, 2.94, s * 0.61), _sec(-11, 1.41, 1.31, 3.55, s * 1.63),
				_sec(-8.57, 1.51, 1.55, 3.71, s * 1.81), _sec(-4.37, 0.66, 0.81, 3.91, s * 1.61)], "hull3", 0.69)
		for j in range(first, fore.skins.size()):
			fore.skins[j].xf = Transform3D(rb, Vector3.ZERO)
		first = core.get("skins", []).size()
		_skin(core, [_sec(-3.95, 2.71, 2.24, 4.29), _sec(-1.1, 4.89, 3.61, 4.65),
			_sec(4.74, 4.35, 2.94, 4.93), _sec(9, 2.54, 1.63, 4.45)], "hull2", 0.74)
		for s: float in [-1, 1]:
			_skin(core, [_sec(-3.5, 0.78, 0.67, 4.74, s * 1.44), _sec(1, 1.73, 2.56, 5.11, s * 2.11),
				_sec(6.43, 1.33, 1.81, 5.08, s * 1.77), _sec(10, 0.67, 0.7, 4.53, s * 1.21)], "hull", 0.65)
			_raceway(core, rb * Vector3(s * 2.56, 5.14, -0.58), rb * Vector3(s * 2.54, 5, 6),
				rb.x * s, 0.73, 0.42, "metal", "hull2")
		# A small raised heel at the trailing end of the wing fills
		# the step between the round skin and the outer hardware.
		_skin(core, [_sec(6.12, 1.31, 1.2, 4.61), _sec(10.13, 3.22, 2.16, 4.67),
			_sec(12.97, 3.26, 1.57, 4.62), _sec(13.8, 2.37, 0.83, 4.41)], "hull2", 0.67)
		for j in range(first, core.skins.size()):
			core.skins[j].xf = Transform3D(rb, Vector3.ZERO)
		first = aft.get("skins", []).size()
		_skin(aft, [_sec(14.84, 3.08, 1, 4.38), _sec(17.53, 4.25, 2.18, 4.44),
			_sec(22, 4.36, 2.36, 4.14), _sec(24.8, 2.54, 1.26, 3.6)], "hull2", 0.67)
		_skin(aft, [_sec(17, 2.93, 0.26, 5.2), _sec(22.34, 3.02, 0.38, 5.16)], "dark")
		for k in 5:
			var z := 17.5 + k * 0.9
			_skin(aft, [_sec(z, 2.77, 0.27, 5.18), _sec(z + 0.31, 2.68, 0.32, 5.68)], "metal", 0.55)
		_skin(aft, [_sec(24.1, 2.07, 1.05, 3.86), _sec(25.9, 1.81, 1.42, 4.3),
			_sec(28.5, 1.31, 0.76, 4.64)], "hull3", 0.67)
		for j in range(first, aft.skins.size()):
			aft.skins[j].xf = Transform3D(rb, Vector3.ZERO)
	# A recessed service lock on the unobstructed belly.
	_skin(core, [_sec(-2.46, 3.63, 1.28, -3.62), _sec(-0.72, 6.64, 2.26, -3.44),
		_sec(10.7, 6.66, 2.28, -3.44), _sec(12.95, 4.43, 1.6, -3.65)], "hull3", 0.69)
	_coupling(core, Vector3(0, -4.53, 5.1), Vector3.DOWN)


## The pale leading spar carries the beacon. Two thin skins overlap the
## trailing edge, leaving a dark channel between spar and control surface.
static func _blade_ribs(blade: Dictionary) -> void:
	_skin(blade, [_sec(-0.9, 6.21, 3.2, 0, 1.47), _sec(1.32, 11.45, 4.1, 0, 2.24),
		_sec(4.3, 9.68, 2.43, 0, 3.87), _sec(8.91, 2.32, 1.03, 0, 6.36)], "hull2", 0.65)
	_skin(blade, [_sec(0.42, 4.04, 1.64, 0, -8.63), _sec(6.2, 3.47, 1.54, 0, -2.74),
		_sec(10.2, 1.91, 1.21, 0, 1.54), _sec(14.34, 0.63, 0.71, 0, 6.97)], "hull3", 0.62)
	_skin(blade, [_sec(3.1, 1.31, 1.77, 0, -6.16),
		_sec(8, 0.88, 1.69, 0, -0.99), _sec(11.48, 0.51, 1.32, 0, 3.1)], "accent", 0.68)
	_skin(blade, [_sec(2.37, 2.45, 1.35, 0, 9.53), _sec(9.36, 2.37, 1.25, 0, 8.24),
		_sec(12.71, 0.84, 0.84, 0, 7.83)], "hull2", 0.38)
	_skin(blade, [_sec(4.25, 6.95, 1.24, 0, 0.6), _sec(8.55, 4.15, 1.09, 0, 3.26),
		_sec(11.81, 1.19, 0.98, 0, 5.41)], "hull", 0.57)
	for s: float in [-1, 1]:
		_skin(blade, [_sec(1.38, 4.8, 0.37, s * 1.94, 2.8), _sec(4.12, 3.72, 0.48, s * 1.32, 3.67),
			_sec(7.43, 1.31, 0.27, s * 0.77, 5.46)], "accent", 0.64)
