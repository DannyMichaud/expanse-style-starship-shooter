extends ShipDefs
## MCRN light cruiser (unnamed class, the Pella's).


static func build() -> Dictionary:
	var d := _new_def("light_cruiser", "MCRN Light Cruiser", FACTION_MCRN, "escort", 89.0)
	d.description = "Compact missile cruiser in the Donnager's image: four drive nacelles on diagonal arms, nine bow launchers and nine PDCs — the class Marco Inaros's Pella came from."
	d.names = ["MCRN Pella", "MCRN Ceraunius", "MCRN Tyrrhena", "MCRN Hellas", "MCRN Elysium", "MCRN Utopia"]
	d.merge({"max_g": 9.0, "ang_accel": 0.45, "max_ang_vel": 0.6, "rcs_g": 0.5, "armor": 50.0,
		"torpedoes": 160, "mass_t": 9000.0, "ecm": 0.85})
	# A Donnager in miniature: a boxy launcher head over a ventral launcher
	# block, an octagonal midbody, and a square engineering hub with four
	# drive nacelles on the diagonals.
	var ch := 0.3
	var head := [_sec(-44.5, 14.0, 12.5, 1.0), _sec(-42.0, 17.0, 16.0, 1.0), _sec(-12.0, 17.0, 16.0, 1.0),
		_sec(-8.5, 14.0, 13.0, 0.5)]
	var chin := [_sec(-43.5, 11.0, 3.0, -8.0), _sec(-41.0, 14.0, 6.5, -9.5), _sec(-23.0, 14.0, 6.5, -9.5),
		_sec(-19.0, 10.0, 2.0, -7.5)]
	var mid := [_sec(-10.0, 13.0, 12.5, 0.5), _sec(-6.5, 16.0, 15.5, 0.5), _sec(11.0, 16.0, 15.5, 0.5)]
	var hub := [_sec(9.0, 20.0, 20.0), _sec(34.5, 20.0, 20.0), _sec(37.0, 16.0, 16.0)]
	_section(d, "head", "Launcher Head")
	_section(d, "mid", "Midbody", "head")
	_section(d, "hub", "Engineering Hub", "mid")
	_in_section(d, "head")
	_loft(d, head, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 14})
	_loft(d, chin, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 4})
	_loft(d, mid, "hull", Transform3D.IDENTITY, {"chamfer": 0.45, "greeble": 12, "section": "mid"})
	_loft(d, hub, "hull2", Transform3D.IDENTITY, {"chamfer": 0.22, "greeble": 12, "section": "hub"})
	_in_section(d, "")
	var diag := ["top_left", "top_right", "bottom_left", "bottom_right"]
	# Head: shoulder plates on the flanks, orange-edged crown, launcher face
	for f in diag:
		_plate(d, head, -41.5, -13.0, f, 0.35, 0.95, 0.2, "accent", ch)
		_plate(d, head, -41.5, -13.0, f, -0.95, 0.25, 0.3, "hull2", ch)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var sh := [_sec(-40.0, 0.6, 9.0, 1.5, 8.6 * side), _sec(-37.5, 1.6, 12.0, 1.5, 9.0 * side),
			_sec(-15.0, 1.6, 12.0, 1.5, 9.0 * side), _sec(-13.0, 0.6, 9.0, 1.5, 8.6 * side)]
		_loft(d, sh, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "collide": false})
		_plate(d, sh, -36.5, -16.0, f, -0.8, 0.8, 0.14, "hull2", 0.3)
		_plate(d, sh, -37.5, -15.0, f, 0.72, 0.95, 0.16, "accent", 0.3)
		_text(d, "MCRN", hull_point(sh, -26.0, f, 0.2, 0.3, 0.1), Vector3(side, 0, 0), Vector3.UP, 2.4)
	for f in ["top", "bottom"]:
		_plate(d, head, -40.0, -14.0, f, -0.8, 0.8, 0.25, "hull2", ch)
	_plate(d, head, -21.0, -13.0, "top", -0.6, 0.6, 1.4, "hull3", ch)
	_band(d, head, -42.4, -41.8, "accent", 0.2, ch)
	# Six ship-to-ship launchers in the bow face, three strike launchers below
	for tx in [-4.4, 0.0, 4.4]:
		for ty in [4.0, -1.0]:
			_box(d, Vector3(tx, ty, -44.6), Vector3(3.0, 3.0, 0.3), "dark")
			_tube(d, Vector3(tx, ty, -45.0))
		_box(d, Vector3(tx * 0.82, -8.0, -43.55), Vector3(2.4, 2.2, 0.3), "dark")
		_tube(d, Vector3(tx * 0.82, -8.0, -44.0))
	# Antennas off the nose corners
	for mx in [-5.5, 5.5]:
		_box(d, Vector3(mx, 8.0, -45.5), Vector3(0.35, 0.35, 8.0 - absf(mx) * 0.3), "metal")
		_box(d, Vector3(mx, 8.0, -47.5), Vector3(1.8, 0.2, 0.2), "metal")
	_mast(d, hull_point(head, -38.0, "top", -0.7, ch), 4.0, 0.25)
	# Octagonal midbody: orange flank bands, dorsal hatch
	for f in ["left", "right"]:
		_plate(d, mid, -5.0, 9.0, f, -0.6, 0.6, 0.2, "hull2", 0.45)
		_plate(d, mid, -6.0, -3.0, f, -0.6, 0.6, 0.3, "accent", 0.45)
	_hatch(d, hull_point(mid, 4.0, "top", 0.0, 0.45, 0.1), Vector3.UP, 3.0, 2.4, 0.3)
	# Hub: square engineering block with the aft docking hatch
	for f in ["top", "bottom", "left", "right"]:
		_plate(d, hub, 11.5, 32.5, f, -0.7, 0.7, 0.25, "hull", 0.22)
	_band(d, hub, 33.0, 34.0, "accent", 0.2, 0.22)
	_bell(d, Vector3(0, 0, 37.0), [[0.0, 5.0], [0.8, 4.8], [1.0, 3.6]], "hull3", Basis.IDENTITY, 16)
	_ring(d, Vector3(0, 0, 37.0), [[0.9, 2.2], [1.1, 2.4]], "metal", Basis.IDENTITY, 12)
	# Nacelles on diagonal arms: boxy pods under angular armored cowls, one
	# drive and one PDC each
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var c := Vector3(sx * 15.0, sy * 15.0, 0)
			# Out on its arm, a nacelle barely touches the hub: the arm holds it.
			var nk := int(sx + 1.0) + int(sy + 1.0) / 2
			_section(d, "nac%d" % nk, "Drive Nacelle %d" % (nk + 1), "hub", 4.0)
			_in_section(d, "nac%d" % nk)
			var nac := [_sec(10.0, 9.0, 9.0, c.y, c.x), _sec(37.0, 9.0, 9.0, c.y, c.x)]
			_loft(d, [_sec(5.0, 5.0, 5.0, c.y, c.x), nac[0]], "hull", Transform3D.IDENTITY, {"chamfer": 0.2, "collide": false})
			_loft(d, nac, "hull", Transform3D.IDENTITY, {"chamfer": 0.2, "greeble": 3})
			# Cowl: a slab across the pod's outer corner, raked at the front
			var arm := Basis(Vector3.BACK, atan2(-sx, sy))
			var r := c.length() + 5.0
			var cowl := [_sec(4.0, 6.0, 1.0, r - 1.0), _sec(10.0, 11.0, 2.4, r), _sec(39.0, 11.0, 2.4, r), _sec(40.5, 8.0, 1.2, r - 0.4)]
			_loft(d, cowl, "hull2", Transform3D(arm, Vector3.ZERO), {"chamfer": 0.3, "collide": false})
			_loft(d, [_sec(10.5, 1.4, 0.4, r + 1.25), _sec(36.0, 1.4, 0.4, r + 1.25)], "accent", Transform3D(arm, Vector3.ZERO),
				{"chamfer": 0.0, "collide": false})
			_box(d, Vector3(sx * 11.0, sy * 11.0, 22.0), Vector3(3.0, 6.0, 22.0), "hull2", false, arm)
			_bell(d, c, [[36.5, 4.7], [37.6, 4.9], [38.2, 3.4]], "hull2", Basis.IDENTITY, 16)
			_ring(d, c, [[36.8, 5.9], [39.0, 5.9]], "hull2", Basis(Vector3.BACK, PI / 8.0), 8)
			_bell(d, c, [[38.2, 2.8], [40.0, 3.4], [42.3, 4.1], [44.5, 4.5]], "engine", Basis.IDENTITY, 16)
			_ring(d, c, [[41.3, 3.95], [42.1, 4.1]], "metal", Basis.IDENTITY, 16)
			_drive(d, c + Vector3(0, 0, 44.5), 4.2)
			var out := Vector3(sx, sy, 0).normalized()
			_pdc(d, out * (r + 1.4) + Vector3(0, 0, 38.0), out + Vector3(0, 0, 0.5))
			_light(d, out * (r + 1.3) + Vector3(0, 0, 20.0), "red" if sx < 0 else "green", 0.5)
			_in_section(d, "")
	# PDCs: two per flank and one dorsal
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		_pdc(d, Vector3(10.1 * side, -2.0, -31.0), Vector3(side, -0.2, 0))
		_box(d, hull_point(mid, 1.0, f, 0.3, 0.45, 0.7), Vector3(2.2, 2.2, 3.4), "hull2")
		_pdc(d, hull_point(mid, 1.0, f, 0.3, 0.45, 1.9), Vector3(side, 0.2, 0))
	_pdc(d, hull_point(head, -17.0, "top", 0.0, ch, 1.6), Vector3.UP)
	_rcs_ring(d, head, [-36.0], 0.6, ["top", "left", "right"], ch)
	_rcs_ring(d, hub, [30.0], 0.7, ["top", "bottom", "left", "right"], 0.22)
	_light(d, hull_point(head, -43.0, "top", 0.0, ch, 0.3), "white", 0.5)
	# Modules
	_module(d, "cic", "cic", "CIC", Vector3(0, 1.5, -2.0), Vector3(8.0, 8.0, 10.0), 200.0, false, 20.0)
	_module(d, "quarters", "compartment", "Barracks", Vector3(0, 1.0, -21.0), Vector3(14.0, 12.0, 9.0), 240.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 9.0), Vector3(12.0, 12.0, 8.0), 240.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 20.0), Vector3(10.0, 10.0, 8.0), 330.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0, 30.0), Vector3(18.0, 18.0, 7.0), 300.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 1.0, -37.0), Vector3(14.0, 12.0, 4.0), 110.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 33.0), Vector3(20.0, 20.0, 3.0), 110.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Array", Vector3(0, 7.5, -40.0), Vector3(10.0, 3.0, 6.0), 100.0, true, 10.0)
	_module(d, "magazine", "magazine", "Bow Launcher Magazines", Vector3(0, 1.5, -33.0), Vector3(13.0, 11.0, 12.0), 150.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Ventral Launcher Magazines", Vector3(0, -9.5, -32.0), Vector3(11.0, 4.0, 14.0), 110.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2.0, -1.0))
	_crew(d, "pilot", Vector3(1.5, 1.5, -4.5))
	_crew(d, "gunner", Vector3(-1.5, 1.5, -4.5))
	_crew(d, "engineer", Vector3(0, 1.0, 19.0))
	_crew(d, "engineer", Vector3(2.5, -2.0, 9.0))
	_crew(d, "crew", Vector3(-3.0, 1.0, -21.0))
	_crew(d, "crew", Vector3(3.0, -1.0, -28.0))
	return d
