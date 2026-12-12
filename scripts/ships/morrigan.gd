extends ShipDefs
## MCRN Morrigan-class patrol destroyer.


static func build() -> Dictionary:
	var d := _new_def("morrigan", "Morrigan-class Patrol Destroyer", FACTION_MCRN, "escort", 120.0)
	d.description = "Mass-produced Martian patrol destroyer: part torpedo boat, part frigate. Keel railgun, heavy torpedo sponsons and a dense PDC screen."
	d.names = ["MCRN Hyperion", "MCRN Kittur", "MCRN Scipio Africanus", "MCRN Barkeith", "MCRN Iapetus", "MCRN Deimos"]
	d.merge({"max_g": 8.0, "ang_accel": 0.3, "max_ang_vel": 0.5, "rcs_g": 0.4, "armor": 55.0,
		"torpedoes": 20, "mass_t": 22000.0, "ecm": 0.7})
	# Long flat-sided hull with a raked chisel bow (the deck leads, the keel
	# trails), a raised aft superstructure and a drum-shrouded drive.
	var ch := 0.2
	var fwd := [_sec(-60, 18, 2, 9), _sec(-52.5, 22, 24, -2), _sec(-8, 24, 24, -2)]
	var aft := [_sec(-10, 24, 24, -2), _sec(48, 24, 26, -1), _sec(51, 20, 22, -1)]
	_section(d, "fore", "Fore Hull")
	_section(d, "aft", "Aft Hull", "fore")
	_loft(d, fwd, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 24, "section": "fore"})
	# The recessed well sits between two raised coamings on the flat deck.
	_skin(d.parts[-1], [_sec(-42, 4, 0.46, 10.2), _sec(-38, 10.2, 0.56, 10.24),
		_sec(-25, 10.2, 0.56, 10.24), _sec(-19, 4.6, 0.46, 10.2)], "dark")
	for edge: float in [-1, 1]:
		_skin(d.parts[-1], [_sec(-43, 1.9, 1, 10, 1.45 * edge), _sec(-38, 2.2, 2.8, 10.8, 4.7 * edge),
			_sec(-25, 2.6, 3, 10.95, 4.7 * edge), _sec(-17, 1.6, 1.1, 10.05, 1.75 * edge)], "hull2", 0.61)
	_skin(d.parts[-1], [_sec(-42, 0.8, 1.4, 10.45), _sec(-37, 1.2, 2.4, 10.8),
		_sec(-24, 1.4, 2.6, 10.88), _sec(-18, 0.55, 1.2, 10.2)], "hull3", 0.6)
	for i in 11:
		var z := -37.75 + 1.22 * i
		_skin(d.parts[-1], [_sec(z, 8.9, 0.3, 10.41), _sec(z + 0.58, 8.78, 0.4, 11.46),
			_sec(z + 0.73, 8.78, 0.4, 11.44)], "metal", 0.37)
	# Folded gunwales rise above the forward well deck. The exposed
	# leading knuckles break their outline just behind the chisel bow.
	for s: float in [-1, 1]:
		_skin(d.parts[-1], [_sec(-59.6, 2.3, 1.2, 9.7, s * 8), _sec(-51, 4.6, 5, 9, s * 9.4),
			_sec(-37, 5.8, 6, 10.5, s * 9.8), _sec(-29, 5, 6, 10.3, s * 10),
			_sec(-13, 3.6, 3.1, 9.4, s * 10)], "hull3", 0.68)
		_skin(d.parts[-1], [_sec(-52, 1.1, 1, 10.3, s * 10.4), _sec(-43, 2.2, 1.8, 12.2, s * 10.4),
			_sec(-34, 1.6, 1.3, 13.4, s * 10.5), _sec(-26, 1, 0.6, 12.4, s * 10.3)], "accent")
		_skin(d.parts[-1], [_sec(-48, 0.4, 0.5, 9.7, s * 11.76), _sec(-37, 0.57, 1.1, 10.6, s * 12.72),
			_sec(-30, 0.5, 0.84, 10.4, s * 12.52), _sec(-21, 0.43, 0.4, 9.7, s * 12.1)], "dark")
		for post in [Vector3(11.93, 9.99, -46), Vector3(12.52, 10.55, -39), Vector3(12.4, 10.2, -27)]:
			_skin(d.parts[-1], [_sec(post.z - 0.43, 1, 1.74, post.y, post.x * s),
				_sec(post.z + 0.43, 1, 1.74, post.y, post.x * s)], "metal", 0.57)
	_loft(d, aft, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 30, "section": "aft"})
	_coupling(d.parts[-1], Vector3(-12.32, 2.6, 12.4), Vector3.LEFT)
	# Taper the deep aft keel up into the annular drive shroud.
	_skin(d.parts[-1], [_sec(15, 7, 2, -13.4), _sec(26, 18, 6, -14),
		_sec(37, 19, 7, -14), _sec(47, 12, 4, -13.5), _sec(51, 7, 2, -11.8)], "hull2", 0.68)
	var deck := _tier(d, aft, [[-12, 14, 0.5], [-2, 20, 8.0], [40, 20, 8.0], [48, 16, 5.0]], 1.0, "hull2",
		{"greeble": 10, "chamfer": 0.25, "section": "aft"})
	for s: float in [-1, 1]:
		_skin(d.parts[-1], [_sec(-6, 3, 3, 11, s * 8.4), _sec(5, 5.4, 7.4, 12.5, s * 10.4),
			_sec(17, 5.6, 6, 13, s * 10.9), _sec(27, 4, 4, 13.6, s * 10),
			_sec(32, 2, 2, 13, s * 9.5)], "hull2", 0.69)
		_skin(d.parts[-1], [_sec(2, 1.5, 1, 14, s * 11.5), _sec(9, 2.7, 2.4, 15.6, s * 11.8),
			_sec(18, 2.8, 2.5, 15.8, s * 11.9), _sec(26, 1.5, 1, 14.9, s * 10.3)], "hull3", 0.55)
	var bridge := _tier(d, deck, [[0, 8, 0.5], [4, 12, 2.4], [16, 12, 2.4], [20, 8, 0.5]], 1.0, "hull3", {"collide": false, "chamfer": 0.3})
	_strip(d, hull_point(bridge, 1.0, "top", 0.0, 0.3, 0.05), hull_point(bridge, 3.6, "top", 0.0, 0.3, 0.05),
		Vector3(0, 1, -0.6), 0.15, 7.0, "window")
	# Livery: orange bow and flank panels, grey chisel face, black lower belt
	_plate(d, fwd, -60.0, -52.6, "bottom", -0.85, 0.85, 0.3, "hull3", ch)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		# Orange bow flanks broken by a grey band, black keel belt; orange
		# panel blocks aft (Scipio Africanus livery)
		_plate(d, fwd, -52.4, -16.0, f, -0.12, 0.92, 0.3, "accent", ch)
		_plate(d, fwd, -16.0, -12.0, f, -0.92, 0.92, 0.3, "hull3", ch)
		_plate(d, fwd, -50.0, -18.0, f, -0.3, -0.18, 0.3, "hull3", ch)
		_plate(d, fwd, -46.0, -30.0, f, -0.9, -0.42, 0.34, "hull2", ch)
		_plate(d, fwd, -52.0, -16.0, "bottom_" + f, -0.9, 0.9, 0.3, "accent", ch)
		_plate(d, aft, -6.0, -3.0, f, -0.9, 0.9, 0.3, "accent", ch)
		_plate(d, aft, 30.0, 46.0, f, 0.45, 0.9, 0.3, "accent", ch)
		_plate(d, aft, 6.0, 30.0, f, 0.2, 0.8, 0.4, "hull2", ch)
		_plate(d, aft, 8.0, 28.0, f, -0.6, -0.1, 0.3, "accent", ch)
		_plate(d, deck, 4.0, 14.0, f, -0.4, 0.4, 0.3, "accent", 0.25)
		_plate(d, deck, 16.0, 38.0, f, -0.8, 0.6, 0.3, "hull3", 0.25)
		_text(d, "MCRN", hull_point(fwd, -30.0, f, 0.55, ch, 0.2), Vector3(side, 0, 0), Vector3.UP, 3.0)
		_text(d, "512", hull_point(aft, 38.0, f, 0.67, ch, 0.2), Vector3(side, 0, 0), Vector3.UP, 2.4)
		_text(d, "512", hull_point(fwd, -26.0, f, -0.62, ch, 0.2), Vector3(side, 0, 0), Vector3.UP, 2.0)
		_windows(d, fwd, -50.0, -12.0, [0.1], 0.5, ch, 1)
		# Torpedo sponsons along the lower flanks
		var spk := "spon_" + f
		_section(d, spk, ("Port" if side < 0 else "Starboard") + " Sponson", "fore")
		_in_section(d, spk)
		var sp := [_sec(-35, 3, 5, -9, 12.4 * side), _sec(-32, 5, 8, -9, 13.2 * side), _sec(18, 5, 8, -9, 13.2 * side),
			_sec(22, 3, 5, -9, 12.4 * side)]
		_loft(d, sp, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 6})
		_gallery(d.parts[-1], side)
		_plate(d, sp, -30.0, 16.0, f, -0.7, 0.7, 0.15, "hull3", 0.3)
		for ty in [-7.4, -10.6]:
			_box(d, Vector3(13.2 * side, ty, -32.2), Vector3(2.6, 2.2, 0.4), "dark")
			_tube(d, Vector3(13.2 * side, ty, -32.8))
		_in_section(d, "")
	_plate(d, fwd, -58.0, -12.0, "top", -0.9, 0.9, 0.3, "hull3", ch)
	_plate(d, fwd, -50.0, -12.0, "bottom", -0.9, 0.9, 0.3, "hull2", ch)
	_band(d, aft, 46.0, 48.0, "accent", 0.3, ch)
	_mast(d, hull_point(bridge, 12.0, "top", 0.0, 0.3), 5.0, 0.22)
	_dish(d, hull_point(deck, 30.0, "top", 0.5, 0.25), Vector3(0, 1, 0.3), 1.8)
	# Drive: armored drum shroud over the bell
	_bell(d, Vector3(0, -1, 0), [[49.0, 10.4], [51.0, 11.0], [58.0, 11.0], [59.5, 10.2]], "hull2", Basis.IDENTITY, 20)
	_drum_jacket(d.parts[-1])
	_ring(d, Vector3(0, -1, 0), [[52.5, 11.1], [54.0, 11.1]], "accent", Basis.IDENTITY, 20)
	_bell(d, Vector3(0, -1, 0), [[56.0, 5.5], [58.0, 6.5], [61.0, 8.0], [63.0, 8.6]], "engine", Basis.IDENTITY, 20)
	_drive(d, Vector3(0, -1, 63.0), 7.5)
	# Keel railgun: barrel runs the keel and projects from the foot of the bow
	_box(d, Vector3(0, -11.0, -62.0), Vector3(1.2, 1.2, 22.0), "metal")
	_box(d, Vector3(0, -11.0, -72.6), Vector3(1.8, 1.8, 1.2), "metal")
	_box(d, Vector3(0, -11.0, -53.0), Vector3(3.2, 3.2, 3.0), "hull2")
	_railgun(d, "keel", Vector3(0, -11.0, -73.5), Vector3.FORWARD, RAIL_KEEL, Vector3(0, -10.0, -6.0), Vector3(3.4, 3.4, 96), 260.0)
	_rcs_ring(d, fwd, [-46.0], 0.9, ["top", "left", "right"], ch)
	_rcs_ring(d, aft, [44.0], 1.0, ["top", "bottom", "left", "right"], ch)
	_light(d, Vector3(-12.6, 4.0, 40.0), "red", 0.8)
	_light(d, Vector3(12.6, 4.0, 40.0), "green", 0.8)
	_light(d, hull_point(bridge, 18.0, "top", 0.0, 0.3, 0.4), "white", 0.8)
	# PDCs: dorsal turret, ventral mount and flank pairs fore and aft
	_pdc(d, hull_point(deck, 26.0, "top", 0.0, 0.25, 0.4), Vector3.UP)
	_pdc(d, hull_point(aft, 20.0, "bottom", 0.0, ch, 0.4), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		_pdc(d, hull_point(fwd, -40.0, f, 0.7, ch, 0.4), Vector3(side, 0.35, 0))
		_pdc(d, hull_point(aft, 34.0, f, -0.1, ch, 0.4), Vector3(side, -0.2, 0))
	_module(d, "cic", "cic", "CIC", Vector3(0, 4.0, -30.0), Vector3(6.0, 6.0, 10.0), 250.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Quarters", Vector3(0, 2.0, -12.0), Vector3(12.0, 14.0, 14.0), 300.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, -3.0, 8.0), Vector3(12.0, 10.0, 12.0), 300.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 24.0), Vector3(8.0, 9.0, 9.0), 430.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, -1.0, 42.0), Vector3(10.0, 10.0, 12.0), 360.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -46.0), Vector3(8.0, 10.0, 6.0), 130.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 44.0), Vector3(16.0, 18.0, 4.0), 130.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Array", Vector3(0, 19.0, 12.0), Vector3(8.0, 3.0, 16.0), 120.0, true, 10.0)
	_module(d, "magazine", "magazine", "Port Torpedo Magazine", Vector3(-11.5, -8.0, -6.0), Vector3(4.0, 7.0, 36.0), 180.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Magazine", Vector3(11.5, -8.0, -6.0), Vector3(4.0, 7.0, 36.0), 180.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 4.5, -28.0))
	_crew(d, "pilot", Vector3(1.2, 4.0, -33.0))
	_crew(d, "gunner", Vector3(-1.2, 4.0, -33.0))
	_crew(d, "engineer", Vector3(0, 1.0, 20.0))
	_crew(d, "engineer", Vector3(2.0, -2.0, 10.0))
	_crew(d, "crew", Vector3(-2.0, 3.0, -12.0))
	_crew(d, "crew", Vector3(2.0, -3.0, 4.0))
	_crew(d, "crew", Vector3(0, 12.0, 12.0))
	return d


## Return the long side gallery to the keel at either end. The upper rail
## projects over a recessed bed and the vanes cant towards the stern.
static func _gallery(part: Dictionary, side: float) -> void:
	_skin(part, [_sec(-32, 1.7, 4, -9.2, 14 * side), _sec(-28, 4.5, 7.6, -9.6, 14.2 * side),
		_sec(-19, 6.2, 10, -9.9, 13.6 * side), _sec(-9, 5.8, 10.8, -9.6, 13.65 * side),
		_sec(5, 4.7, 8.7, -8.8, 13.8 * side), _sec(16, 4, 6, -8, 13.65 * side),
		_sec(26, 2, 2, -6.3, 11.8 * side)], "hull", 0.67)
	_skin(part, [_sec(-28, 2, 1.4, -6.4, 14.8 * side), _sec(-17, 4, 3.2, -5.7, 15.4 * side),
		_sec(-7, 4.5, 3.9, -5, 15.7 * side), _sec(1, 4.2, 3.2, -5.1, 15.65 * side),
		_sec(16, 2.8, 2.1, -5.9, 14.6 * side), _sec(24, 1.5, 1, -6, 11.9 * side)], "hull2", 0.62)
	_skin(part, [_sec(-23, 2, 2, -9.6, 15.8 * side), _sec(-19, 2, 5.9, -9.4, 16 * side),
		_sec(-5, 2, 5.6, -9.2, 16 * side), _sec(4, 2, 3.6, -8.4, 15.7 * side),
		_sec(9, 1, 2, -7.8, 15.5 * side)], "dark", 0.36)
	_skin(part, [_sec(-26, 2.3, 2, -11, 15 * side), _sec(-19, 4, 3.5, -12.6, 15.35 * side),
		_sec(-9, 4.2, 3.8, -12.9, 15.45 * side), _sec(3, 3.5, 2.4, -11.1, 15.1 * side),
		_sec(13, 2, 1.5, -9.5, 14.9 * side)], "hull3", 0.67)
	# A cross-brace spans the gap between banks. The downturned
	# sill covers the outer edges of the vanes when viewed from below.
	_skin(part, [_sec(-11.9, 1.2, 5.4, -9.2, 16.8 * side), _sec(-10.9, 2, 6.7, -9.1, 17 * side),
		_sec(-10.2, 2, 6.7, -9.1, 17 * side), _sec(-9.9, 1, 5.7, -9, 16.8 * side)], "hull2", 0.69)
	_skin(part, [_sec(-22, 1, 1, -10.9, 16.13 * side), _sec(-18, 1.6, 1.2, -11.1, 16.96 * side),
		_sec(-9, 1.7, 1.4, -11.39, 16.98 * side), _sec(2, 1.6, 1.2, -10.16, 16.61 * side),
		_sec(7, 1, 1, -9.3, 15.77 * side)], "hull2", 0.51)
	for i in 12:
		var z := -19.75 + i * 1.67 + (2.34 if i > 4 else 0.0)
		var y := -9.15 + maxf(0, z + 7) * 0.067
		var h := 4.2 - maxf(0, z + 7) * 0.15
		_skin(part, [_sec(z, 0.48, h, y, 16.54 * side),
			_sec(z + 0.78, 0.31, h, y, 17.46 * side), _sec(z + 0.96, 0.26, h, y, 17.42 * side)], "metal", 0.8)


## A fluted drum of overlapping heat shields. Four long saddles stand
## proud of the shorter petals and carry a rail over the inspection gap.
static func _drum_jacket(drum: Dictionary) -> void:
	for i in 20:
		var frame: Transform3D = drum.xf * Transform3D(Basis(Vector3.BACK, (i + 0.5) * TAU / 20.0), Vector3.ZERO)
		var raised := i % 5 == 2
		var start: int = drum.get("skins", []).size()
		var h := 12.6 if raised else 11.37
		var end := 60.7 if raised else 59.1
		_skin(drum, [_sec(50, 2.42, 0.54, 10.52), _sec(52.2, 3.12, 1.06, 11.16),
			_sec(54.4, 3.13, h - 10.5, (h + 11.05) * 0.5), _sec(57.8, 3.21, h - 10.3, (h + 11.05) * 0.5),
			_sec(end, 2.7, 0.65, 10.82)], "hull3" if raised else "hull", 0.43)
		_skin(drum, [_sec(54.85, 2.45, 0.22, h + 0.22), _sec(57.65, 2.48, 0.25, h + 0.31)], "dark")
		if raised:
			for side: float in [-1.0, 1.0]:
				_skin(drum, [_sec(52.1, 0.51, 0.62, 11.28, side), _sec(54.45, 0.56, 0.64, 13.08, side),
					_sec(57.97, 0.58, 0.53, 13.24, side), _sec(60.56, 0.51, 0.67, 10.96, side)], "metal")
		else:
			_skin(drum, [_sec(52.51, 3.04, 0.17, 11.62),
				_sec(53.93, 3.08, 0.17, 11.64)], "accent", 0.13)
			for k in 3:
				var z := 55.0 + 0.76 * k
				_skin(drum, [_sec(z, 2.26, 0.17, 11.64), _sec(z + 0.41, 2.29, 0.19, 11.96)], "metal", 0.1)
		for j in range(start, drum.skins.size()):
			drum.skins[j].xf = frame
