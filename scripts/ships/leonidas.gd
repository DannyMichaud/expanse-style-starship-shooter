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
	_bow_wings(d.parts[-1])
	_loft(d, bridge, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 8})
	_loft(d, tier, "hull3", Transform3D.IDENTITY, {"chamfer": ch})
	_loft(d, core, "hull2", Transform3D.IDENTITY, {"chamfer": 0.2, "greeble": 16})
	_fore_bays(d.parts[-1])
	_loft(d, deck, "hull", Transform3D.IDENTITY, {"chamfer": 0.3})
	_loft(d, keel, "hull", Transform3D.IDENTITY, {"chamfer": 0.3})
	_loft(d, vls, "accent", Transform3D.IDENTITY, {"chamfer": 0.3})
	_loft(d, vls2, "accent", Transform3D.IDENTITY, {"chamfer": 0.3})
	_in_section(d, "mid")
	_loft(d, block, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 14})
	_transit(d.parts[-1])
	_loft(d, troop, "hull", Transform3D.IDENTITY, {"chamfer": 0.4})
	_hangar(d.parts[-1])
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
		_jacket(d.parts[-1], k)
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


## Each wing of the bow has a swept underside. Leave the middle and
## the outer corners open for the existing lights, sensors and jets.
static func _bow_wings(plate: Dictionary) -> void:
	for s: float in [-1, 1]:
		var x := 10 * s
		_skin(plate, [_sec(-129, 4, 3, -7, x), _sec(-123, 8, 6, -10, x),
			_sec(-106, 11, 8, -11, 1.24 * x), _sec(-96, 7, 3, -10, 1.4 * x)], "hull2")
		_skin(plate, [_sec(-123, 5.6, 2.2, -13, x), _sec(-108, 7.4, 2.3, -14.6, 1.21 * x),
			_sec(-102, 3, 1, -13, 1.25 * x)], "hull3")
		_raceway(plate, Vector3(x, -14.02, -123), Vector3(1.2 * x, -15.7, -108),
			Vector3.DOWN, 3.1, 1.27, "metal", "accent")
		_skin(plate, [_sec(-127, 4, 2, -8, 27 * s), _sec(-119, 7, 6, -10, 29 * s),
			_sec(-108, 10, 8, -11, 28 * s), _sec(-101, 6, 5, -7, 22 * s)], "hull")
		_skin(plate, [_sec(-124, 3, 2, -11, 28 * s), _sec(-109, 6, 3, -14, 28 * s),
			_sec(-105, 3, 2, -12, 26 * s)], "accent")
		_skin(plate, [_sec(-123, 6, 3, -1, 26 * s), _sec(-115, 9, 5, 0, 26 * s),
			_sec(-105, 7, 4, -0.3, 24 * s)], "hull3")
	# The long forward aperture is divided by structural jambs at the
	# same stations as the antennae.
	for x: float in [-16.8, -10.5, -4.2, 4.2, 10.5, 16.8]:
		_skin(plate, [_sec(-129.63, 0.62, 2.16, -5, x), _sec(-128.8, 1.32, 3, -5, x)], "hull2")


## Tie the upper and lower beams back to the inner bulkhead, leaving
## the cross braces and pipes visible through the side openings.
static func _fore_bays(core: Dictionary) -> void:
	for side: float in [-1, 1]:
		var x := 15 * side
		for h: float in [-1, 1]:
			_skin(core, [_sec(-98, 3.5, 3, 7 * h, x), _sec(-86, 5, 5, 11 * h, 18 * side),
				_sec(-55, 5.8, 6.3, 11 * h, 18 * side), _sec(-40, 4, 4, 8 * h, x)], "hull")
			_skin(core, [_sec(-85, 1.7, 2.8, 11 * h, 20 * side),
				_sec(-63, 1.8, 3.2, 11 * h, 20 * side)], "accent")
			_skin(core, [_sec(-92, 1.4, 1.4, 1.8 * h, 11 * side),
				_sec(-88, 1.4, 1.4, 3.3 * h, x), _sec(-52, 1.4, 1.4, 3.3 * h, x),
				_sec(-46, 1.4, 1.4, 1.8 * h, 11 * side)], "metal")
			core.skins[-1].round = 6
			# A raised edge and short dogs alongside the flat central bays.
			var line := 13.5 * side
			_skin(core, [_sec(-88, 3, 3, 15 * h, line), _sec(-82, 4, 5, 19 * h, line),
				_sec(-53, 4, 5, 19 * h, line), _sec(-48, 3, 3, 15 * h, line)], "hull2")
			for z: float in [-81, -65.5, -55]:
				_skin(core, [_sec(z, 4.53, 4.3, 20 * h, line),
					_sec(z + 1.64, 4.53, 4.3, 20 * h, line)], "hull3")
		var split := -68 + 7 * side
		for z: float in [-88, split, -47]:
			_skin(core, [_sec(z - 1.6, 6, 17, 0, 15 * side),
				_sec(z + 1.6, 7, 22, 0, 15 * side)], "hull2")
			_skin(core, [_sec(z - 0.8, 2, 15, 0, 18.6 * side),
				_sec(z + 0.8, 2, 15, 0, 18.6 * side)], "metal")
		_skin(core, [_sec(split - 8, 2, 5, 0, 17 * side), _sec(split - 2, 4, 10, 0, 19 * side),
			_sec(split + 7, 4, 9, 0, 19 * side), _sec(split + 9, 2, 4, 0, 17 * side)], "accent")
		_raceway(core, Vector3(20.95 * side, -1, split - 2), Vector3(20.95 * side, -1, split + 7),
			Vector3.RIGHT * side, 3.2, 1.13, "hull3", "metal")


## Two pressurized passageways lead through the wider collar. Each has
## its own sill and handrail. Step the lower shield into the next deck.
static func _transit(block: Dictionary) -> void:
	block.inspection_walks = []
	for side: float in [-1, 1]:
		var out := Vector3.RIGHT * side
		var frame := Basis(out.cross(Vector3.BACK), out, Vector3.BACK)
		block.inspection_walks.append({"xf": Transform3D(frame, Vector3(21.5 * side, 1.5, -21.8)),
			"span": 21.4, "glazed": true})
		_skin(block, [_sec(-40, 5, 4, -11, 15 * side), _sec(-33, 9, 10, -13, 19 * side),
			_sec(-17, 9.4, 13.1, -13.5, 20 * side), _sec(-10, 7, 11, -13, 19 * side)], "hull")
		_skin(block, [_sec(-35, 4, 4, -16, 18 * side), _sec(-16, 6, 4, -20, 20 * side),
			_sec(-11, 5, 2, -18, 20 * side)], "hull2")
	_skin(block, [_sec(-41, 12, 4, -14), _sec(-35, 24, 8, -16),
		_sec(-18, 22, 13, -17), _sec(-9, 16, 9, -17)], "hull2", 0.59)
	_skin(block, [_sec(-35, 13, 2, -20), _sec(-18, 15, 2.4, -23.3)], "dark")
	for i in 6:
		var z := -34.0 + 2.55 * i
		var y := -20.32 - i * 0.52
		_skin(block, [_sec(z, 12, 1, y), _sec(z + 1.5, 12, 1.24, y - 2.9)], "hull3")


## Dropship doors run between two projecting sills. Each leaf has a
## recessed step and a sliding latch at its outboard edge. Preserve the
## numbers, centerline running light and blue side panels.
static func _hangar(troop: Dictionary) -> void:
	troop.inspection_walks = []
	for s: float in [-1, 1]:
		var x := 16.5 * s
		_skin(troop, [_sec(-4, 3, 5, 24, x), _sec(3, 6.5, 7, 28.5, x),
			_sec(34, 6.5, 7, 28.5, x), _sec(42, 4, 5, 23, x)], "hull2")
		_skin(troop, [_sec(2, 3, 2, 31.35, x), _sec(35, 3, 2, 31.35, x)], "metal")
		for z: float in [7.5, 28.5]:
			_skin(troop, [_sec(z - 6, 2.4, 1.7, 28.8, 11.9 * s),
				_sec(z + 6, 2.4, 1.7, 28.8, 11.9 * s)], "hull")
			_skin(troop, [_sec(z - 4, 5, 2.5, 30.3, 13 * s),
				_sec(z, 8.6, 4, 31, 14 * s), _sec(z + 3.6, 5, 2.3, 30.3, 13 * s)], "hull3")
			_skin(troop, [_sec(z - 1.4, 5, 1.5, 32.5, 15 * s),
				_sec(z + 0.6, 5, 1.5, 32.5, 15 * s)], "stripe")
			for dz: float in [-6.8, 5.5]:
				_skin(troop, [_sec(z + dz, 7, 2, 28.7, 8.8 * s),
					_sec(z + dz + 1.3, 7, 2, 28.7, 8.8 * s)], "metal")
		# The catwalk follows the chamfer above the lettered pressure wall.
		var normal := Vector3(s, 1, 0).normalized()
		var walk := Basis(normal.cross(Vector3.BACK), normal, Vector3.BACK)
		troop.inspection_walks.append({"xf": Transform3D(walk, Vector3(23.74 * s, 22.93, 21)),
			"span": 30, "glazed": false})
		_skin(troop, [_sec(-5, 5, 5, -14, 24 * s), _sec(1, 9.75, 11, -14, 28 * s),
			_sec(27, 8.1, 13.4, -14.9, 28 * s), _sec(39, 5, 7, -13, 26 * s)], "hull")
		_skin(troop, [_sec(0, 2, 6, -14, 31 * s), _sec(7, 4, 9, -14, 32 * s),
			_sec(24, 4, 9, -15, 32 * s), _sec(34, 3, 6, -14, 29 * s)], "accent")
		_raceway(troop, Vector3(33.94 * s, -14, 7), Vector3(33.94 * s, -15, 24),
			Vector3.RIGHT * s, 4, 1.39, "hull3", "metal")
		var z0 := 11.0 if s > 0 else 21.0
		_skin(troop, [_sec(z0, 9.65, 11.8, -14.46, 30 * s),
			_sec(z0 + 1.8, 9.65, 11.8, -14.46, 30 * s)], "hull2", 0.58)
	# Underside transfer lock with its own large leaves and crew wickets.
	_skin(troop, [_sec(-5, 10, 4, -23, -4), _sec(1, 21, 8, -24, -4),
		_sec(27, 21, 8, -24, -4), _sec(32, 18, 6, -24, -4)], "hull2")
	_skin(troop, [_sec(-1, 18, 3, -28, -4), _sec(30, 18, 3, -28, -4)], "dark")
	for s: float in [-1, 1]:
		var x := -4 + 10 * s
		_skin(troop, [_sec(-5, 3, 4, -24, x), _sec(1, 6, 9, -28, x),
			_sec(18, 7, 10, -28, x), _sec(30, 4, 5, -28, x)], "hull3")
		_raceway(troop, Vector3(x, -32.4, 1), Vector3(x, -32.96, 18), Vector3.DOWN, 3, 1.32, "metal")
	troop.shutter_frame = Transform3D(Basis(Vector3.BACK, PI), Vector3(-4, -27.45, 14))
	_skin(troop, [_sec(-6, 5, 4, -22, 12), _sec(4, 10, 6, -25, 13),
		_sec(24, 10, 6, -25, 13), _sec(38, 6, 4, -22, 15)], "hull")
	_coupling(troop, Vector3(13, -27.94, 14), Vector3.DOWN)


## Taper each cooling jacket into the root of its own radial nacelle.
## The long fins shade a narrow return pipe, with a cutout around the
## existing outboard fitting. Nothing reaches past the nozzle seat.
static func _jacket(nacelle: Dictionary, index: int) -> void:
	var s := -1.0 if index % 2 == 0 else 1.0
	var head := 76.0 + (index % 3) * 2.8
	_skin(nacelle, [_sec(72, 7, 4, 29), _sec(head + 4, 13, 6, 33),
		_sec(98, 14, 6, 33), _sec(107, 11, 4, 33)], "hull2")
	_skin(nacelle, [_sec(head, 6, 3, 32), _sec(head + 7, 8.8, 2, 36),
		_sec(98, 10, 2, 36)], "dark")
	for i in 5:
		var z := 97.0 - 2.31 * i
		_skin(nacelle, [_sec(z - 1, 7.8, 0.87, 36.61),
			_sec(z, 7.8, 0.86, 38.44)], "metal", 0.22)
	for edge: float in [-1, 1]:
		var x := edge * 6.2
		var end := 118.0 if edge == s else 104.0
		_skin(nacelle, [_sec(head, 2, 4, 30, x), _sec(88, 4, 7, 35, x),
			_sec(98, 4, 8, 35, x), _sec(end, 3, 4, 32, x)], "hull3")
		_skin(nacelle, [_sec(84, 1.6, 1.6, 35, x), _sec(96, 2.6, 2, 39, x),
			_sec(99, 2.1, 1.2, 38.7, x)], "accent")
	_skin(nacelle, [_sec(78, 2.8, 4, 26, 7 * s), _sec(90, 4.2, 7, 24, 9 * s),
		_sec(100, 3, 5, 24, 10 * s), _sec(119, 3, 5, 24, 9 * s),
		_sec(123, 2, 2, 24, 8 * s)], "hull2")
	_skin(nacelle, [_sec(90, 1.42, 1.42, 24, 10.7 * s),
		_sec(100, 1.42, 1.42, 24, 11.69 * s), _sec(118, 1.42, 1.42, 24, 10.5 * s)], "metal")
	nacelle.skins[-1].round = 6
	_skin(nacelle, [_sec(100, 3.8, 7, 24, 10 * s),
		_sec(102.4, 3.8, 7, 24, 10 * s)], "stripe")
