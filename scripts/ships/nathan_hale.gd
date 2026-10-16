extends ShipDefs
## UNN Nathan Hale-class command ship.


static func build() -> Dictionary:
	var d := _new_def("nathan_hale", "Nathan Hale-class Command Ship", FACTION_UNN, "capital", 290.0)
	d.description = "Newest hull in the UN Navy, built to carry the fleet's command: carbon-silicate lace armor from protomolecule research, two Farren-pattern railguns, six bow launchers and sixteen PDCs."
	d.names = ["UNN Zenobia", "UNN Boudica", "UNN Tomyris", "UNN Artemisia", "UNN Nzinga", "UNN Tamar"]
	d.merge({"max_g": 6.0, "ang_accel": 0.08, "max_ang_vel": 0.16, "rcs_g": 0.2, "armor": 160.0,
		"torpedoes": 30, "mass_t": 120000.0, "ecm": 0.9})
	# Long boxy fore hull sheathed in lace armor, a raised bow with the prow
	# tower and launcher column, an open truss midsection over the big ventral
	# skiff module, and the engine block with four drive pods on the diagonals.
	var ch := 0.45
	var bow := [_sec(-145, 34, 40, 3), _sec(-140, 44, 54, 3), _sec(-118, 44, 54, 3)]
	var fore := [_sec(-120, 44, 48), _sec(-10, 44, 48)]
	var tower := [_sec(-146, 8, 8, 33), _sec(-142, 12, 16, 36), _sec(-124, 12, 16, 36), _sec(-120, 8, 10, 33)]
	var spine := [_sec(-12, 20, 20), _sec(50, 20, 20)]
	var frame := [_sec(8, 46, 46), _sec(14, 46, 46)]
	var hexmod := [_sec(-36, 28, 16, -38), _sec(-28, 42, 32, -40), _sec(18, 42, 32, -40), _sec(26, 28, 16, -38)]
	var core := [_sec(42, 34, 34), _sec(48, 40, 40), _sec(128, 40, 40)]
	# The narrow spine is the weak point: the open lattice around it is all
	# that braces the engine block to the rest.
	_section(d, "fore", "Fore Hull")
	_section(d, "mid", "Spine and Skiff Module", "fore")
	_section(d, "aft", "Engine Block", "mid", 2.0)
	_loft(d, bow, "hull", Transform3D.IDENTITY, {"chamfer": ch, "section": "fore"})
	_loft(d, fore, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 10, "section": "fore"})
	_loft(d, tower, "hull3", Transform3D.IDENTITY, {"chamfer": 0.3, "section": "fore"})
	_loft(d, spine, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 10, "section": "mid"})
	_loft(d, frame, "hull3", Transform3D.IDENTITY, {"chamfer": 0.2, "section": "mid"})
	_loft(d, hexmod, "hull2", Transform3D.IDENTITY, {"chamfer": 0.35, "greeble": 10, "section": "mid"})
	_loft(d, core, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 16, "section": "aft"})
	# Lace armor: the tall bow plate and three square plates down each flank,
	# pale detailed keel strip below, dark plating on the upper chamfers
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var n := Vector3(side, 0, 0)
		_lace(d, bow, -139.0, -120.0, f, -0.9, 0.9, ch)
		for z0 in [-117.0, -90.0, -63.0]:
			_lace(d, fore, z0, z0 + 26.0, f, -0.95, 0.95, ch)
		_plate(d, fore, -118.0, -12.0, "bottom_left" if side < 0 else "bottom_right", -1.0, 1.0, 0.5, "hull3", ch)
		_plate(d, fore, -118.0, -12.0, "top_left" if side < 0 else "top_right", -0.9, 0.9, 0.6, "hull2", ch)
		# Aft of the plates: the ornate airlock panel and a lit window grid
		_plate(d, fore, -29.0, -15.0, f, -0.75, 0.9, 0.8, "hull3", ch)
		_text(d, "M", hull_point(fore, -22.0, f, 0.35, ch, 0.8), n, Vector3.DOWN, 9.0, "hull2")
		_ring(d, hull_point(fore, -22.0, f, -0.4, ch, 0.8), [[-0.3, 2.2], [0.3, 2.2]], "dark", Basis(Vector3.UP, PI * 0.5), 10)
		for wy in [-0.05, 0.4]:
			for wz in [-35.0, -31.5]:
				_strip(d, hull_point(fore, wz - 1.3, f, wy, ch, 0.3), hull_point(fore, wz + 1.3, f, wy, ch, 0.3), n, 0.2, 6.0, "window")
		_windows(d, fore, -116.0, -14.0, [-0.7], 0.8, ch, 1)
	for f in ["top", "bottom"]:
		_plate(d, fore, -116.0, -14.0, f, -0.8, 0.8, 0.5, "hull3", ch)
	_band(d, fore, -118.0, -116.0, "stripe", 0.8, ch)
	_band(d, fore, -12.0, -10.0, "stripe", 0.8, ch)
	# Bow: launcher column on a raised rib, the lit prow tower and sensor prongs
	_box(d, Vector3(0, -2.0, -145.4), Vector3(7.0, 32.0, 1.0), "hull2")
	for i in 6:
		var p := Vector3(0, -14.5 + i * 5.2, -146.0)
		_bell(d, p, [[0.4, 2.1], [-0.6, 2.1], [-1.0, 1.4]], "hull3", Basis.IDENTITY, 10)
		_tube(d, p + Vector3(0, 0, -1.0))
	_strip(d, Vector3(0, 40.0, -146.2), Vector3(0, 35.0, -146.2), Vector3.FORWARD, 0.2, 3.0, "window")
	for sx in [-1.0, 1.0]:
		_strip(d, Vector3(3.2 * sx, 42.0, -146.2), Vector3(3.2 * sx, 31.0, -146.2), Vector3.FORWARD, 0.3, 1.2, "dark")
		_light(d, Vector3(8.0 * sx, 31.0, -141.0), "white", 1.2)
		_box(d, Vector3(10.0 * sx, 30.8, -141.0), Vector3(0.4, 0.4, 14.0), "metal")
		_box(d, Vector3(16.0 * sx, 29.5, -141.5), Vector3(0.4, 0.4, 10.0), "metal")
	# Dorsal equipment deck: sensor dish, comms boxes, the dorsal ring mount
	_dish(d, Vector3(8.0, 25.5, -62.0), Vector3(0.2, 1, 0.1), 5.0)
	_box(d, Vector3(-8.0, 26.0, -62.0), Vector3(12.0, 4.0, 14.0), "hull3")
	_box(d, Vector3(0, 25.5, -40.0), Vector3(22.0, 3.0, 14.0), "hull2")
	_box(d, Vector3(0, 27.0, -40.0), Vector3(10.0, 2.0, 8.0), "accent")
	_mast(d, Vector3(-10.0, 24.5, -82.0), 8.0, 0.4)
	# Midsection: open lattice around the spine, the bulkhead frame, and the
	# ventral skiff module with lit corner windows
	for k in 4:
		var a := k * PI * 0.5
		var u := Vector3(cos(a), sin(a), 0)
		var v := Vector3(-sin(a), cos(a), 0)
		_truss(d, u * 20.0 - v * 20.0 + Vector3(0, 0, -10), u * 20.0 - v * 20.0 + Vector3(0, 0, 44), v, 40.0, 1.2, 9.0, u)
	_band(d, frame, 9.0, 13.0, "stripe", 0.5, 0.2)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var c := Vector3(sx * 19.0, -40.0, -4.0 + sz * 26.0)
			_strip(d, c + Vector3(0, 6, 0), c + Vector3(0, -6, 0), Vector3(sx, 0, sz), 0.4, 5.0, "accent")
			_strip(d, c + Vector3(0, 3, 0) + Vector3(sx, 0, sz) * 0.4, c + Vector3(0, -3, 0) + Vector3(sx, 0, sz) * 0.4,
				Vector3(sx, 0, sz), 0.2, 2.0, "window")
	for f in ["left", "right", "bottom"]:
		_plate(d, hexmod, -26.0, 16.0, f, -0.75, 0.75, 0.5, "hull", 0.35)
	_windows(d, hexmod, -24.0, 14.0, [0.55], 0.9, 0.35, 2)
	_light(d, Vector3(0, -56.6, -4.0), "white", 1.4)
	# Engine block: four diagonal pods with blue top/bottom panels and lace
	# flanks, dark-blue webs between them, one drive each
	_band(d, core, 48.0, 51.0, "stripe", 0.6, 0.3)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var pk := int(sx + 1.0) + int(sy + 1.0) / 2
			_section(d, "pod%d" % pk, "Drive Pod %d" % (pk + 1), "aft")
			_in_section(d, "pod%d" % pk)
			var pod := [_sec(48, 18, 18, 21 * sy, 21 * sx), _sec(58, 26, 26, 21 * sy, 21 * sx), _sec(128, 26, 26, 21 * sy, 21 * sx)]
			_loft(d, pod, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 6})
			_plate(d, pod, 60.0, 126.0, "top" if sy > 0 else "bottom", -0.95, 0.95, 0.6, "accent", 0.3)
			_lace(d, pod, 64.0, 122.0, "left" if sx < 0 else "right", -0.9, 0.9, 0.3)
			_band(d, pod, 96.0, 98.0, "stripe", 0.5, 0.3)
			var np := Vector3(21 * sx, 21 * sy, 0)
			_bell(d, np, [[126, 11], [130, 11.5], [131, 9.0]], "hull2", Basis.IDENTITY, 18)
			_bell(d, np, [[131, 8.2], [136, 9.0], [145, 10.6]], "engine", Basis.IDENTITY, 18)
			_ring(d, np, [[139.0, 10.0], [140.5, 10.3]], "metal", Basis.IDENTITY, 18)
			_drive(d, np + Vector3(0, 0, 145), 9.5)
			_light(d, np + Vector3(sx * 13.6, 0, 70), "red" if sx < 0 else "green", 1.2)
			_in_section(d, "")
	for k in 4:
		var a := k * PI * 0.5
		var rb := Basis(Vector3.BACK, a - PI * 0.5)   # local +Y points radially out
		_loft(d, [_sec(56, 10, 10, 23), _sec(126, 14, 14, 26)], "accent", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.5, "section": "aft"})
	_rcs_ring(d, bow, [-130.0], 2.2, ["top", "bottom"], ch)
	_rcs_ring(d, core, [52.0], 2.4, ["top", "bottom", "left", "right"], 0.3)
	# Weapons: dorsal and ventral Farren turrets on ring mounts near the bow
	for sy in [1.0, -1.0]:
		var z := -104.0 if sy > 0 else -92.0
		_loft(d, [_sec(0, 18, 18), _sec(5, 18, 18), _sec(7, 15, 15)], "hull3",
			Transform3D(Basis(Vector3.RIGHT, -PI * 0.5 * sy), Vector3(0, 24.0 * sy, z)), {"round": 14})
		_ring(d, Vector3(0, 27.0 * sy, z), [[-0.6, 9.3], [0.6, 9.3]], "hull2", Basis(Vector3.RIGHT, -PI * 0.5), 14)
		_railgun(d, "turret", Vector3(0, 31.1 * sy, z), Vector3(0, sy, 0), RAIL_MEDIUM, Vector3(0, 33.0 * sy, z),
			Vector3(16, 8, 24), 420.0)
	# PDCs: four down each flank, four around the midsection bulkhead and
	# skiff module, one between each pair of drives
	for side in [-1.0, 1.0]:
		var zs := [[-132.0, 1.0], [-104.0, -1.0], [-76.0, 1.0], [-48.0, -1.0]]
		for zz in zs:
			var sec: Array = bow if zz[0] < -120.0 else fore
			_pdc(d, hull_corner(sec, zz[0], side, zz[1], ch, 0.4), Vector3(side, zz[1], 0))
		_pdc(d, Vector3(23.4 * side, 0, 11.0), Vector3(side, 0, 0))
	_pdc(d, Vector3(0, 23.4, 11.0), Vector3.UP)
	_pdc(d, Vector3(0, -56.4, -4.0), Vector3.DOWN)
	for k in 4:
		var a := k * PI * 0.5
		var u := Vector3(cos(a), sin(a), 0)
		_pdc(d, u * 33.4 + Vector3(0, 0, 118), u + Vector3(0, 0, 0.3))
	# Modules
	_module(d, "cic", "cic", "Flag CIC", Vector3(0, 2, -44), Vector3(20, 16, 20), 480.0, false, 25.0)
	_module(d, "quarters", "compartment", "Crew Decks", Vector3(0, 0, -80), Vector3(32, 30, 34), 520.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Flag Quarters", Vector3(0, 6, -24), Vector3(30, 22, 20), 380.0, false, 15.0)
	_module(d, "hangar", "compartment", "Skiff Bay", Vector3(0, -40, -5), Vector3(34, 26, 40), 600.0, false, 5.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 62), Vector3(30, 30, 20), 560.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 90), Vector3(26, 26, 26), 750.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0, 116), Vector3(34, 34, 18), 800.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 3, -136), Vector3(34, 30, 8), 260.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 52), Vector3(60, 60, 6), 260.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Suite", Vector3(0, 25, -62), Vector3(24, 4, 16), 240.0, true, 10.0)
	_module(d, "magazine", "magazine", "Bow Magazine", Vector3(0, -2, -128), Vector3(20, 30, 18), 450.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 3, -44))
	_crew(d, "pilot", Vector3(4, 1, -50))
	_crew(d, "gunner", Vector3(-4, 1, -50))
	_crew(d, "engineer", Vector3(0, 2, 62))
	_crew(d, "engineer", Vector3(6, -4, 90))
	_crew(d, "engineer", Vector3(-6, 4, 116))
	_crew(d, "crew", Vector3(0, 0, -80))
	_crew(d, "crew", Vector3(8, 4, -24))
	_crew(d, "crew", Vector3(-8, -40, -5))
	_crew(d, "crew", Vector3(0, -4, -128))
	_crew(d, "crew", Vector3(0, 0, 20))
	_crew(d, "crew", Vector3(-10, 6, -100))
	return d
