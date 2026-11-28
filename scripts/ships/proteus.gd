extends ShipDefs
## Laconian Imperial Navy Proteus-class battlecruiser: an MCRN capital-ship
## layout grown to 320 m, a stepped citadel over a long plated hull with
## missile sponsons along its flanks. Protomolecule tech shows where the
## Laconian yards seeded it: a grown sensor eye in the prow, growths knitting
## the drive section together and blue veins running forward through the
## armour.


static func build() -> Dictionary:
	var d := _new_def("proteus", "Proteus-class Battlecruiser", FACTION_LACONIA, "capital", 320.0)
	d.description = "First-generation Laconian capital ship on an enlarged MCRN battlecruiser frame. Protomolecule growths self-repair its armor; a grown sensor eye in the prow directs two heavy hypervelocity turrets and flank missile sponsons."
	d.names = ["LIN Proteus", "LIN Whirlwind Fang", "LIN Sovereign Will", "LIN Pale Crown", "LIN Laconia's Spear"]
	d.merge({"max_g": 7.5, "ang_accel": 0.14, "max_ang_vel": 0.24, "rcs_g": 0.30, "armor": 135.0,
		"torpedoes": 36, "mass_t": 95000.0, "ecm": 0.85, "hull_regen": 1.4})
	var ch := 0.22
	var hc := 0.4
	var body := [_sec(-150, 26, 18, -2.0), _sec(-132, 46, 34, -1.0), _sec(-96, 60, 44, 0.0), _sec(84, 64, 46, 0.0),
		_sec(112, 56, 42, 0.0)]
	var hous := [_sec(106, 58, 46, 0.0), _sec(120, 72, 56, 0.0), _sec(150, 72, 56, 0.0), _sec(156, 64, 50, 0.0)]
	_section(d, "spine", "Main Hull")
	_section(d, "port_mandible", "Port Missile Sponson", "spine", 2.0)
	_section(d, "stbd_mandible", "Starboard Missile Sponson", "spine", 2.0)
	_section(d, "aft", "Drive Section", "spine", 2.0)
	_loft(d, body, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 60, "section": "spine"})
	_loft(d, hous, "hull", Transform3D.IDENTITY, {"chamfer": hc, "greeble": 30, "section": "aft"})

	_in_section(d, "spine")
	# Stepped citadel: a long armoured deck, the bridge block on its prow.
	var deck := _tier(d, body, [[-120.0, 24.0, 1.0], [-112.0, 38.0, 9.0], [10.0, 42.0, 10.0], [22.0, 30.0, 1.0]], 1.0, "hull",
		{"chamfer": 0.3, "greeble": 16})
	var bridge := _tier(d, deck, [[-110.0, 16.0, 0.5], [-104.0, 24.0, 8.0], [-74.0, 26.0, 8.0], [-68.0, 18.0, 0.5]], 1.0, "hull2",
		{"chamfer": 0.3})
	_plate(d, bridge, -102.0, -76.0, "top", -0.7, 0.7, 0.6, "hull3", 0.3)
	_strip(d, Vector3(-10.0, 36.6, -104.6), Vector3(10.0, 36.6, -104.6), Vector3(0, 0.4, -1), 0.4, 1.4, "window")
	_plate(d, deck, -100.0, 8.0, "top", -0.85, 0.85, 0.6, "hull3", 0.3)
	_mast(d, hull_point(bridge, -84.0, "top", 0.4, 0.3), 12.0, 0.5)
	_mast(d, hull_point(bridge, -90.0, "top", -0.5, 0.3), 8.0, 0.4)
	for side: float in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var fu := "top_" + f
		var fl := "bottom_" + f
		_plate(d, body, -146.0, 110.0, fu, 0.82, 0.98, 0.6, "stripe", ch)
		_plate(d, body, -128.0, -40.0, f, -0.8, 0.8, 0.8, "hull3", ch)
		_plate(d, body, -34.0, 50.0, f, -0.85, 0.55, 0.7, "hull2", ch)
		_plate(d, body, 56.0, 104.0, f, -0.8, 0.8, 0.8, "hull3", ch)
		_plate(d, body, -140.0, 100.0, fl, -0.9, 0.9, 0.6, "hull2", ch)
		_windows(d, body, -126.0, 100.0, [0.86, 0.42], 1.0, ch, int(side + 2.0))
		_windows(d, deck, -108.0, 16.0, [0.2], 0.8, 0.3, int(side + 5.0))
		_text(d, "LIN", hull_point(body, -86.0, f, 0.62, ch, 0.9), Vector3(side, 0, 0), Vector3.UP, 6.0)
		_text(d, "PROTEUS", hull_point(body, 72.0, f, 0.1, ch, 0.9), Vector3(side, 0, 0), Vector3.UP, 4.2)
		# Protomolecule veins working forward from the drive section.
		_vein(d, body, -60.0, 106.0, f, 0.55, 0.25, ch, 0.8, 2.5, side)
		_vein(d, body, -20.0, 106.0, fu, 0.0, 0.4, ch, 0.7, 1.5, side * 2.0)
		_vein(d, body, 0.0, 106.0, fl, 0.1, 0.5, ch, 0.7, 1.2, side * 3.0)
		_light(d, hull_point(body, -120.0, fu, 0.9, ch, 1.0), "red" if side < 0 else "green", 2.0)
	_band(d, body, -150.0, -148.6, "stripe", 0.6, ch)
	_hatch(d, hull_point(body, -40.0, "bottom", 0.0, ch, 0.1), Vector3.DOWN, 10.0, 7.0, 0.8)
	_rcs_ring(d, body, [-128.0], 1.6, ["left", "right", "top", "bottom"], ch)

	# The sensor eye: a grown lens pushed out through the prow plating.
	_bell(d, Vector3(0, -2.0, 0), [[-147.0, 11.0], [-152.0, 10.0], [-156.0, 7.5], [-158.0, 3.0]], "alien", Basis.IDENTITY, 24)
	for k in 3:
		var rz := -151.0 - k * 2.2
		_ring(d, Vector3(0, -2.0, 0), [[rz - 0.4, 10.4 - k * 2.0], [rz + 0.4, 10.4 - k * 2.0]], "glow", Basis.IDENTITY, 24)
	_bell(d, Vector3(0, -2.0, 0), [[-158.2, 2.6], [-158.6, 0.5]], "glow", Basis.IDENTITY, 16)
	for f: String in ["top", "bottom", "left", "right"]:
		_growth(d, body, -151.0, -126.0, f, -0.6, 0.6, 2.4, ch)

	# Heavy turrets on armoured barbettes behind the citadel and under the keel.
	var tops := _tier(d, body, [[24.0, 6.0, 1.0], [30.0, 24.0, 5.0], [54.0, 24.0, 5.0], [60.0, 6.0, 1.0]], 1.0, "hull2",
		{"chamfer": 0.35})
	var bots := _tier(d, body, [[6.0, 6.0, 1.0], [12.0, 24.0, 5.0], [36.0, 24.0, 5.0], [42.0, 6.0, 1.0]], -1.0, "hull2",
		{"chamfer": 0.35})
	var top := hull_point(tops, 42.0, "top", 0.0, 0.35)
	var bot := hull_point(bots, 24.0, "bottom", 0.0, 0.35)
	_railgun(d, "turret", top + Vector3(0, 3.2, 0), Vector3.UP, RAIL_LACONIAN_HEAVY, top + Vector3(0, -2.0, 0), Vector3(18, 10, 30), 460.0)
	_railgun(d, "turret", bot - Vector3(0, 3.2, 0), Vector3.DOWN, RAIL_LACONIAN_HEAVY, bot - Vector3(0, -2.0, 0), Vector3(18, 10, 30), 460.0)
	_pdc(d, hull_point(deck, -60.0, "top", 0.0, 0.3, 0.6), Vector3.UP)
	_pdc(d, hull_point(deck, -10.0, "top", 0.0, 0.3, 0.6), Vector3.UP)
	_pdc(d, hull_point(body, -110.0, "bottom", 0.0, ch, 0.6), Vector3.DOWN)
	_pdc(d, hull_point(body, 70.0, "bottom", 0.0, ch, 0.6), Vector3.DOWN)

	# Missile sponsons along the lower flanks, launchers in their bows.
	for sx: float in [-1.0, 1.0]:
		_in_section(d, "port_mandible" if sx < 0 else "stbd_mandible")
		var f := "left" if sx < 0 else "right"
		var sp := [_sec(-128, 8, 12, -4.0, sx * 31.0), _sec(-114, 16, 22, -4.0, sx * 36.0), _sec(30, 16, 22, -4.0, sx * 36.0),
			_sec(46, 10, 14, -4.0, sx * 33.0)]
		_loft(d, sp, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 16})
		_plate(d, sp, -110.0, 26.0, f, -0.8, 0.8, 0.6, "hull", 0.3)
		_plate(d, sp, -110.0, 26.0, "top", -0.8, 0.8, 0.5, "hull3", 0.3)
		_band(d, sp, -112.0, -110.5, "stripe", 0.4, 0.3)
		_vein(d, sp, -100.0, 30.0, f, -0.4, 0.3, 0.3, 0.6, 2.0, sx)
		for k in 3:
			var p := Vector3(sx * 36.0, -4.0 + (float(k) - 1.0) * 6.0, -114.2)
			_box(d, p, Vector3(6.0, 4.0, 0.6), "dark")
			_tube(d, p + Vector3(0, 0, -1.0))
		_pdc(d, hull_point(sp, -80.0, "top", 0.0, 0.3, 0.4), Vector3(sx * 0.5, 1.0, 0.0))
		_pdc(d, hull_point(sp, 0.0, "bottom", 0.0, 0.3, 0.4), Vector3(sx * 0.5, -1.0, 0.0))
		_module(d, "magazine" if sx < 0 else "magazine2", "magazine", ("Port" if sx < 0 else "Stbd") + " Missile Sponson",
			Vector3(sx * 36.0, -4.0, -50.0), Vector3(12.0, 16.0, 80.0), 420.0, false, 30.0, true)

	# Drive section, the growths thickest here where the yards seeded it.
	_in_section(d, "aft")
	_band(d, hous, 118.0, 120.0, "stripe", 0.6, hc)
	_band(d, hous, 150.0, 152.0, "hull3", 0.6, hc)
	for side: float in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		_plate(d, hous, 124.0, 148.0, "top_" + f, -0.9, 0.9, 0.6, "hull2", hc)
		_growth(d, hous, 104.0, 150.0, f, -0.7, 0.5, 4.0, hc)
		_growth(d, hous, 110.0, 154.0, "bottom_" + f, -0.8, 0.6, 3.0, hc)
		_growth(d, hous, 100.0, 140.0, "top_" + f, 0.3, 0.9, 2.6, hc)
		_vein(d, hous, 106.0, 152.0, f, 0.6, 0.2, hc, 0.7, 1.0, side)
		var fl := "bottom_" + f
		var n: Vector3 = FACE_NORMALS[fl]
		var p := hull_point(hous, 140.0, fl, 0.0, hc, 0.0)
		_box(d, p + n * 1.6, Vector3(4.0, 3.2, 5.0), "hull2", false, Basis(Vector3.BACK, atan2(-n.x, n.y)))
		_pdc(d, p + n * 3.4, n)
	_growth(d, hous, 100.0, 146.0, "top", -0.6, 0.6, 3.6, hc)
	_pdc(d, hull_point(hous, 144.0, "top", 0.0, hc, 0.6), Vector3.UP)
	_rcs_ring(d, hous, [136.0], 1.8, ["top", "bottom", "left", "right"], hc)
	_light(d, hull_point(hous, 152.0, "top", 0.0, hc, 1.0), "white", 2.0)
	for k in 3:
		var a := PI * 0.5 + k * TAU / 3.0
		var dp := Vector3(cos(a) * 18.0, sin(a) * 15.0, 0.0)
		_bell(d, dp, [[153.0, 12.6], [156.5, 13.0], [158.0, 10.4]], "hull2", Basis.IDENTITY, 18)
		_bell(d, dp, [[157.0, 8.4], [161.0, 9.8], [166.0, 11.2], [171.0, 12.2]], "engine", Basis.IDENTITY, 22)
		_ring(d, dp, [[162.0, 10.2], [163.0, 10.6]], "metal", Basis.IDENTITY, 22)
		_drive(d, dp + Vector3(0, 0, 171.0), 10.5)
	_in_section(d, "")

	_module(d, "cic", "cic", "Imperial CIC", Vector3(0, 4.0, -40.0), Vector3(18.0, 14.0, 24.0), 560.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fore Crew Decks", Vector3(0, 3.0, -10.0), Vector3(26.0, 20.0, 28.0), 650.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0.0, 50.0), Vector3(30.0, 26.0, 30.0), 720.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Core", Vector3(0, 0.0, 88.0), Vector3(24.0, 24.0, 26.0), 860.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0.0, 132.0), Vector3(30.0, 24.0, 22.0), 900.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -128.0), Vector3(30.0, 14.0, 10.0), 280.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 146.0), Vector3(44.0, 40.0, 12.0), 280.0, true, 15.0)
	_module(d, "sensors", "sensors", "Grown Sensor Eye", Vector3(0, -2.0, -150.0), Vector3(14.0, 12.0, 10.0), 280.0, true, 10.0)
	_crew(d, "captain", Vector3(0, 30.0, -90.0))
	_crew(d, "pilot", Vector3(3.0, 30.0, -96.0))
	_crew(d, "gunner", Vector3(-3.0, 30.0, -94.0))
	_crew(d, "gunner", Vector3(-4.0, 4.0, -36.0))
	_crew(d, "engineer", Vector3(0, 4.0, 88.0))
	_crew(d, "engineer", Vector3(6.0, -4.0, 50.0))
	_crew(d, "crew", Vector3(0, 6.0, -10.0))
	_crew(d, "crew", Vector3(-8.0, 2.0, 16.0))
	_crew(d, "crew", Vector3(8.0, -2.0, 16.0))
	_crew(d, "crew", Vector3(0, 0.0, 112.0))
	return d
