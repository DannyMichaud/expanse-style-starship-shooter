extends ShipDefs
## UNN Leonidas-class battleship.


static func build() -> Dictionary:
	var d := _new_def("leonidas", "Leonidas-class Battleship", FACTION_UNN, "capital", 270.0)
	d.description = "The UN Navy's failed modernization: small and underpowered for a battleship, its Dawson railguns can't traverse under thrust — but thirty missile tubes and twenty-one PDCs make it a torpedo fortress."
	d.hint = "Anchor of the line — its turrets can't traverse under thrust, so coast to bring them to bear and let the missile grids do the rest."
	d.names = ["UNN Leonidas", "UNN Thermopylae", "UNN Pericles", "UNN Themistocles", "UNN Aristides"]
	d.merge({"max_g": 3.5, "ang_accel": 0.06, "max_ang_vel": 0.14, "rcs_g": 0.15, "armor": 110.0,
		"torpedoes": 60, "mass_t": 140000.0, "ecm": 0.5, "turrets_coast_only": true})
	# A wide blue hammerhead plate at the bow under a tiered bridge, a fore
	# body of open truss bays carrying the dorsal and ventral missile grids,
	# the turret block, a big rounded Marine troop module, the ventral turret
	# pod and five drive nacelles in a ring.
	var ch := 0.3
	var plate := [_sec(-129, 50, 6, -5), _sec(-125, 68, 10, -5), _sec(-106, 68, 10, -5), _sec(-100, 44, 8, -5)]
	var bridge := [_sec(-126, 30, 9, 4.5), _sec(-122, 40, 12, 6), _sec(-94, 40, 12, 6), _sec(-90, 32, 10, 5)]
	var tier := [_sec(-120, 22, 5, 14.5), _sec(-117, 30, 8, 16), _sec(-99, 30, 8, 16), _sec(-96, 24, 6, 15)]
	var core := [_sec(-100, 24, 24), _sec(-38, 24, 24)]
	var deck := [_sec(-104, 34, 5, 9.5), _sec(-40, 36, 5, 9.5)]
	var keel := [_sec(-104, 34, 5, -9.5), _sec(-40, 36, 5, -9.5)]
	var vls := [_sec(-86, 30, 8, 15.5), _sec(-50, 30, 8, 15.5)]
	var vls2 := [_sec(-86, 30, 8, -15.5), _sec(-50, 30, 8, -15.5)]
	var block := [_sec(-42, 36, 30), _sec(-36, 42, 34), _sec(-8, 42, 34)]
	var troop := [_sec(-12, 46, 40, 2), _sec(-6, 58, 52, 2), _sec(40, 58, 52, 2), _sec(46, 48, 42, 2)]
	var eng := [_sec(44, 40, 38), _sec(74, 40, 38)]
	var pod := [_sec(30, 24, 14, -27), _sec(70, 24, 14, -27)]
	var aft := [_sec(72, 30, 30), _sec(122, 26, 26)]
	_section(d, "bow", "Fore Hull")
	_section(d, "mid", "Troop Module", "bow")
	_section(d, "eng", "Engineering", "mid")
	_in_section(d, "bow")
	_loft(d, plate, "accent", Transform3D.IDENTITY, {"chamfer": 0.35, "greeble": 10})
	_loft(d, bridge, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 8})
	_loft(d, tier, "hull3", Transform3D.IDENTITY, {"chamfer": ch})
	_loft(d, core, "hull2", Transform3D.IDENTITY, {"chamfer": 0.2, "greeble": 16})
	_loft(d, deck, "hull", Transform3D.IDENTITY, {"chamfer": 0.3})
	_loft(d, keel, "hull", Transform3D.IDENTITY, {"chamfer": 0.3})
	_loft(d, vls, "accent", Transform3D.IDENTITY, {"chamfer": 0.3})
	_loft(d, vls2, "accent", Transform3D.IDENTITY, {"chamfer": 0.3})
	_in_section(d, "mid")
	_loft(d, block, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 14})
	_loft(d, troop, "hull", Transform3D.IDENTITY, {"chamfer": 0.4})
	_in_section(d, "eng")
	_loft(d, eng, "hull2", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 16})
	_loft(d, pod, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 6})
	_loft(d, aft, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3})
	_in_section(d, "")
	# Hammerhead: pale deck strakes on the blue plate, antenna prongs ahead
	for t in [-0.62, 0.62]:
		_plate(d, plate, -124.0, -107.0, "top", t - 0.22, t + 0.22, 0.5, "hull3", 0.35)
	_plate(d, plate, -124.0, -107.0, "bottom", -0.8, 0.8, 0.5, "hull2", 0.35)
	_band(d, plate, -106.0, -104.0, "stripe", 0.6, 0.35)
	_strip(d, Vector3(-21.0, -5.0, -129.1), Vector3(21.0, -5.0, -129.1), Vector3.FORWARD, 0.2, 1.4, "windows")
	for px in [-26.0, -15.0, -7.0, 7.0, 15.0, 26.0]:
		var ln := 7.0 if absf(px) > 20.0 else (5.0 if absf(px) > 10.0 else 8.0)
		_box(d, Vector3(px, -4.0, -128.0 - ln * 0.5), Vector3(0.5, 0.5, ln), "metal")
		_box(d, Vector3(px, -4.0, -127.0 - ln * 0.6), Vector3(2.2, 0.3, 0.3), "metal")
	# Bridge: two tiers with lit galleries, a sensor crown and forward masts
	_strip(d, Vector3(-12, 6.5, -126.3), Vector3(12, 6.5, -126.3), Vector3.FORWARD, 0.2, 1.8, "window")
	_strip(d, Vector3(-8, 15.2, -120.3), Vector3(8, 15.2, -120.3), Vector3.FORWARD, 0.2, 1.4, "window")
	_windows(d, bridge, -120.0, -94.0, [0.2], 1.1, ch, 1)
	_windows(d, tier, -116.0, -99.0, [0.1], 1.0, ch, 2)
	_loft(d, [_sec(-113, 12, 3, 21.0), _sec(-110, 16, 5, 22.0), _sec(-102, 16, 5, 22.0)], "hull2", Transform3D.IDENTITY,
		{"chamfer": 0.3, "collide": false})
	_dish(d, Vector3(4.0, 24.6, -104.0), Vector3(0.2, 1, -0.4), 2.6)
	for mx in [-5.0, -2.0, 1.0]:
		_box(d, Vector3(mx, 23.0 + absf(mx) * 0.2, -121.0 + absf(mx)), Vector3(0.35, 0.35, 16.0 - absf(mx)), "metal")
	_mast(d, Vector3(-4.0, 24.5, -106.0), 6.0, 0.35)
	_band(d, bridge, -96.0, -94.0, "stripe", 0.6, ch)
	# Fore body: dark core between the deck and keel girders, open truss bays
	for side in [-1.0, 1.0]:
		_truss(d, Vector3(17.2 * side, 7.0, -98.0), Vector3(17.2 * side, 7.0, -42.0), Vector3(0, -1, 0), 14.0, 1.1, 7.0,
			Vector3(side, 0, 0))
		_truss(d, Vector3(12.4 * side, 7.0, -98.0), Vector3(12.4 * side, 7.0, -42.0), Vector3(0, -1, 0), 14.0, 0.8, 14.0,
			Vector3(side, 0, 0))
		var f := "left" if side < 0 else "right"
		_plate(d, deck, -100.0, -44.0, f, -0.6, 0.6, 0.4, "accent", 0.3)
		_plate(d, keel, -100.0, -44.0, f, -0.6, 0.6, 0.4, "accent", 0.3)
	_band(d, deck, -46.0, -44.0, "stripe", 0.5, 0.3)
	_band(d, keel, -46.0, -44.0, "stripe", 0.5, 0.3)
	# Missile grids: fifteen vertical-launch hatches on each of the blue blocks
	for sy in [1.0, -1.0]:
		var sec: Array = vls if sy > 0 else vls2
		_plate(d, sec, -85.0, -51.0, "top" if sy > 0 else "bottom", -0.9, 0.9, 0.4, "hull2", 0.3)
		for ix in 3:
			for iz in 5:
				var p := Vector3(-8.5 + ix * 8.5, sy * 20.0, -79.0 + iz * 6.5)
				_box(d, p, Vector3(5.0, 0.3, 4.6), "hull3")
				_box(d, p + Vector3(0, sy * 0.1, 0), Vector3(3.8, 0.3, 3.6), "dark")
				_tube(d, p + Vector3(0, sy * 0.3, 0), Vector3(0, sy, 0))
	# Turret block and the dorsal Dawson turret's barbette
	_band(d, block, -36.0, -34.0, "stripe", 0.6, ch)
	for f in ["left", "right"]:
		_plate(d, block, -32.0, -12.0, f, -0.7, 0.7, 0.5, "hull3", ch)
	_box(d, Vector3(0, 19.5, -22.0), Vector3(18.0, 5.0, 20.0), "hull2", true)
	_bell(d, Vector3(0, 22.0, -22.0), [[0.0, 8.0], [0.6, 8.0]], "metal", Basis(Vector3.RIGHT, -PI * 0.5), 12)
	# Troop module: dropship bay doors 1 and 2 on the roof, UN-blue NAVY
	# panels and UNMC lettering on the flanks, yellow edge bands
	for i in 2:
		var z0 := -1.0 + i * 21.0
		_plate(d, troop, z0, z0 + 17.0, "top", -0.72, 0.72, 0.5, "hull2", 0.4)
		_text(d, str(i + 1), hull_point(troop, z0 + 8.5, "top", 0.0, 0.4, 0.8), Vector3.UP, Vector3.FORWARD, 11.0, "hull3")
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var n := Vector3(side, 0, 0)
		_plate(d, troop, -5.0, 9.0, f, -0.2, 0.95, 0.5, "accent", 0.4)
		_text(d, "NAVY", hull_point(troop, 2.0, f, 0.72, 0.4, 0.8), n, Vector3.UP, 3.6, "hull3")
		_seal(d, hull_point(troop, 2.0, f, 0.2, 0.4, 0.5), n, 3.4)
		_text(d, "UNMC", hull_point(troop, 21.0, f, 0.35, 0.4, 0.4), n, Vector3.UP, 6.5)
		_plate(d, troop, 12.0, 36.0, f, -0.9, -0.1, 0.4, "hull3", 0.4)
		for z in [14.0, 22.0, 30.0]:
			_strip(d, hull_point(troop, z, f, -0.85, 0.4, 0.6), hull_point(troop, z, f, -0.15, 0.4, 0.6), n, 0.3, 0.8, "hull2")
	_band(d, troop, -6.0, -3.0, "stripe", 0.6, 0.4)
	_band(d, troop, 37.0, 40.0, "stripe", 0.6, 0.4)
	_windows(d, troop, -4.0, 38.0, [0.72], 1.0, 0.4, 3)
	# Engineering and the ventral "307" turret pod
	_band(d, eng, 58.0, 60.0, "stripe", 0.6, ch)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var n := Vector3(side, 0, 0)
		_plate(d, pod, 56.0, 68.0, f, -0.9, 0.9, 0.4, "accent", 0.3)
		_seal(d, hull_point(pod, 62.0, f, 0.0, 0.3, 0.5), n, 3.2)
		_text(d, "307", hull_point(pod, 48.0, f, -0.15, 0.3, 0.4), n, Vector3.UP, 4.5)
	_box(d, Vector3(0, -35.5, 52.0), Vector3(16.0, 3.0, 18.0), "hull2", true)
	# Drive nacelles: five in a ring around the aft core, one drive each
	for k in 5:
		var a := PI * 0.5 + k * TAU / 5.0
		var rb := Basis(Vector3.BACK, a - PI * 0.5)   # local +Y points radially out
		# Each hangs off engineering by a narrow root: torpedoes can tear one away.
		_section(d, "nac%d" % k, "Drive Nacelle %d" % (k + 1), "eng")
		_in_section(d, "nac%d" % k)
		var nac := [_sec(70, 12, 10, 25), _sec(80, 18, 18, 25), _sec(124, 18, 18, 25)]
		_loft(d, nac, "hull", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.3, "greeble": 5})
		var radial := Vector3(cos(a), sin(a), 0)
		var tang := Vector3(-sin(a), cos(a), 0)
		_strip(d, radial * 34.4 + Vector3(0, 0, 84), radial * 34.4 + Vector3(0, 0, 100), radial, 0.6, 12.0, "hull3")
		_strip(d, radial * 34.5 + Vector3(0, 0, 104), radial * 34.5 + Vector3(0, 0, 120), radial, 0.6, 12.0, "accent")
		for sg in [-1.0, 1.0]:
			_strip(d, radial * 25.0 + tang * sg * 9.3 + Vector3(0, 0, 100), radial * 25.0 + tang * sg * 9.3 + Vector3(0, 0, 103),
				tang * sg, 0.6, 18.4, "stripe")
		var np := radial * 25.0
		_bell(d, np, [[122, 8.4], [126, 8.8], [127, 6.6]], "hull2", Basis.IDENTITY, 14)
		_bell(d, np, [[127, 5.8], [130, 6.6], [135, 7.6]], "engine", Basis.IDENTITY, 16)
		_drive(d, np + Vector3(0, 0, 135), 7.0)
		_in_section(d, "")
	_bell(d, Vector3.ZERO, [[122, 11], [126, 9]], "hull2", Basis.IDENTITY, 10)
	_rcs_ring(d, bridge, [-108.0], 1.8, ["left", "right"], ch)
	_rcs_ring(d, eng, [66.0], 2.2, ["top", "left", "right"], ch)
	_light(d, Vector3(-34.6, -5.0, -115.0), "red", 1.4)
	_light(d, Vector3(34.6, -5.0, -115.0), "green", 1.4)
	_light(d, Vector3(0, 28.4, 20.0), "white", 1.4)
	# Weapons: dorsal turret ahead of the troop module, ventral turret on the pod
	_railgun(d, "turret", Vector3(0, 22.1, -22.0), Vector3.UP, RAIL_MEDIUM, Vector3(0, 23.5, -22.0), Vector3(16, 8, 24), 400.0)
	_railgun(d, "turret", Vector3(0, -37.1, 52.0), Vector3.DOWN, RAIL_MEDIUM, Vector3(0, -38.5, 52.0), Vector3(16, 8, 24), 400.0)
	# PDCs: four on the bridge tier, two on the hammerhead tips, two under it
	for side in [-1.0, 1.0]:
		for z in [-114.0, -100.0]:
			_pdc(d, hull_corner(tier, z, side, 1.0, ch, 0.4), Vector3(side, 1, -0.3 if z < -110.0 else 0.0))
		_pdc(d, Vector3(34.4 * side, -5.0, -118.0), Vector3(side, 0, -0.4))
		_pdc(d, Vector3(20.0 * side, -10.4, -121.0), Vector3(0.3 * side, -1, -0.25))
	# Four around each turret
	for side in [-1.0, 1.0]:
		_pdc(d, hull_corner(block, -34.0, side, 1.0, ch, 0.4), Vector3(side, 1, -0.3))
		_pdc(d, hull_corner(troop, -1.0, side, 1.0, 0.4, 0.4), Vector3(side, 1, 0))
		for z in [34.0, 66.0]:
			_pdc(d, hull_corner(pod, z, side, -1.0, 0.3, 0.4), Vector3(side, -1, 0))
	# One on each nacelle
	for k in 5:
		var a := PI * 0.5 + k * TAU / 5.0
		var radial := Vector3(cos(a), sin(a), 0)
		_pdc(d, radial * 34.4 + Vector3(0, 0, 114), radial + Vector3(0, 0, 0.25))
	# Modules
	_module(d, "cic", "cic", "Combat Information Center", Vector3(0, 0, -70), Vector3(18, 16, 22), 420.0, false, 25.0)
	_module(d, "quarters", "compartment", "Crew Decks", Vector3(0, 6, -110), Vector3(30, 10, 22), 380.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Marine Barracks", Vector3(0, -8, 18), Vector3(46, 26, 44), 650.0, false, 15.0)
	_module(d, "hangar", "compartment", "Dropship Bays", Vector3(0, 16, 18), Vector3(40, 16, 44), 700.0, false, 5.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 58), Vector3(32, 30, 24), 560.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 88), Vector3(22, 22, 22), 700.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0, 112), Vector3(26, 26, 18), 750.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, -5, -118), Vector3(40, 8, 12), 250.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 66), Vector3(40, 38, 6), 250.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Crown", Vector3(0, 21.5, -107), Vector3(16, 5, 12), 220.0, true, 10.0)
	_module(d, "magazine", "magazine", "Dorsal Missile Magazine", Vector3(0, 15, -68), Vector3(26, 7, 34), 480.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Ventral Missile Magazine", Vector3(0, -15, -68), Vector3(26, 7, 34), 480.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2, -68))
	_crew(d, "pilot", Vector3(4, 0, -74))
	_crew(d, "gunner", Vector3(-4, 0, -74))
	_crew(d, "engineer", Vector3(0, 4, 58))
	_crew(d, "engineer", Vector3(6, -4, 88))
	_crew(d, "engineer", Vector3(-4, 2, 112))
	_crew(d, "crew", Vector3(0, 6, -108))
	_crew(d, "crew", Vector3(10, -8, 10))
	_crew(d, "crew", Vector3(-10, -8, 26))
	_crew(d, "crew", Vector3(0, 16, 18))
	_crew(d, "crew", Vector3(0, -26, 50))
	_crew(d, "crew", Vector3(-6, 14, -66))
	return d
