extends ShipDefs
## MCRN Donnager-class battleship.


static func build() -> Dictionary:
	var d := _new_def("donnager", "Donnager-class Battleship", FACTION_MCRN, "capital", 475.0)
	d.description = "Flagship of the Martian Navy. Nearly half a kilometer of armor, twin Foehammer ultra-heavy railgun turrets, a vast torpedo magazine and a PDC screen that makes her close to untouchable."
	d.names = ["MCRN Donnager", "MCRN Tharsis", "MCRN Olympus"]
	d.merge({"max_g": 5.0, "ang_accel": 0.05, "max_ang_vel": 0.12, "rcs_g": 0.15, "armor": 140.0,
		"torpedoes": 48, "mass_t": 250000.0, "ecm": 0.7})
	# A tower laid on its side: the command head at the bow, a long square
	# spine carrying the turrets, a flared midbody and four drive pods set on
	# the diagonals around the engineering hub.
	var ch := 0.14
	var head := [_sec(-237, 30, 30, 2, -6), _sec(-233, 36, 38, 2, -6), _sec(-204, 36, 38, 2, -6),
		_sec(-200, 32, 34, 1, -6), _sec(-146, 34, 38, 0, -5), _sec(-138, 42, 44, 0, -3)]
	var annex := [_sec(-198, 2, 18, 8, 15), _sec(-190, 24, 28, 6, 15), _sec(-146, 24, 30, 4, 14), _sec(-139, 26, 34, 2, 12)]
	var spine := [_sec(-142, 70, 66), _sec(-135, 80, 76), _sec(-24, 80, 76), _sec(-16, 86, 82)]
	var flare := [_sec(-18, 86, 82), _sec(82, 128, 124)]
	var hub := [_sec(80, 128, 124), _sec(224, 132, 128), _sec(230, 118, 114)]
	_section(d, "head", "Command Head")
	_section(d, "spine", "Spine", "head")
	_section(d, "hub", "Engineering Hub", "spine")
	_in_section(d, "head")
	_loft(d, head, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 40})
	_loft(d, annex, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 16})
	_in_section(d, "spine")
	_loft(d, spine, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 90})
	_in_section(d, "hub")
	_loft(d, flare, "hull", Transform3D.IDENTITY, {"chamfer": 0.2})
	_loft(d, hub, "hull2", Transform3D.IDENTITY, {"chamfer": 0.2, "greeble": 40})
	_in_section(d, "")
	var diag := ["top_left", "top_right", "bottom_left", "bottom_right"]
	# Head: copper-edged crown, bridge glazing, six bow tubes
	_band(d, head, -206.0, -201.0, "stripe", 0.8, ch)
	_band(d, head, -144.0, -140.0, "stripe", 0.8, ch)
	for f in diag:
		_plate(d, head, -232.0, -148.0, f, -1.0, 1.0, 0.8, "stripe", ch)
		_plate(d, spine, -134.0, -26.0, f, -0.5, 0.5, 1.0, "stripe", ch)
	for f in ["top", "bottom", "left", "right"]:
		_plate(d, head, -198.0, -150.0, f, -0.85, 0.85, 1.0, "hull2", ch)
		_plate(d, annex, -186.0, -150.0, f, -0.8, 0.8, 0.8, "hull3", ch)
		_plate(d, spine, -128.0, -32.0, f, -0.9, 0.9, 1.2, "hull2", ch)
	_windows(d, head, -226.0, -150.0, [0.55], 1.4, ch, 1)
	_windows(d, spine, -130.0, -30.0, [0.78, 0.62], 1.4, ch, 2)
	_strip(d, hull_point(head, -236.0, "top", 0.0, ch, 0.2), hull_point(head, -232.0, "top", 0.0, ch, 0.2),
		Vector3(0, 1, -0.6), 0.5, 18.0, "window")
	for tx in [-14.0, -6.0, 2.0]:
		for ty in [-2.0, 7.0]:
			_box(d, Vector3(tx, ty, -237.4), Vector3(6.0, 6.0, 1.0), "dark")
			_tube(d, Vector3(tx, ty, -238.0))
	for mx in [-14.0, -4.0, 6.0]:
		_mast(d, hull_point(head, -226.0 + mx * 0.3, "top", mx / 12.0, ch), 12.0 + absf(mx), 0.5)
	# Spine: turret plinths top and bottom, lit gallery windows, copper trim
	_box(d, Vector3(0, 39.0, -92.0), Vector3(22.0, 3.0, 64.0), "hull2", true)
	_box(d, Vector3(0, -39.0, -66.0), Vector3(22.0, 3.0, 64.0), "hull2", true)
	for z in [-120.0, -80.0, -40.0]:
		_band(d, spine, z, z + 3.0, "hull3", 1.4, ch)
	# Flared midbody: MCRN lettering, diagonal buttress cylinders out to the pods
	var letters := "MCRN"
	for f in ["top", "left", "right"]:
		var n: Vector3 = FACE_NORMALS[f]
		var slope := (n + Vector3(0, 0, -0.22)).normalized()
		for i in letters.length():
			var z := 4.0 + i * 16.0
			_text(d, letters[i], hull_point(flare, z, f, 0.0, 0.2, 0.2), slope, Vector3.FORWARD, 12.0)
	for f in ["top", "bottom", "left", "right"]:
		for t in [-0.72, 0.72]:
			_plate(d, flare, -14.0, 78.0, f, t - 0.1, t + 0.1, 3.0, "hull2", 0.2)
		_plate(d, flare, 64.0, 78.0, f, -0.5, 0.5, 2.0, "hull2", 0.2)
	for f in diag:
		var n: Vector3 = FACE_NORMALS[f]
		var p0 := hull_point(flare, -12.0, f, 0.0, 0.2, 4.0)
		var p1 := Vector3(n.x, n.y, 0).normalized() * 70.0 + Vector3(0, 0, 86.0)
		_bell(d, p0, [[0.0, 7.0], [p0.distance_to(p1), 7.0]], "hull2", axes(Vector3.UP, p1 - p0), 12)
	# Drive pods on the diagonals, each with a main drive and corner fins
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			# Each pod is built deep into the hub: hard to tear away.
			var pk := "pod%d" % (int(sx + 1.0) + int(sy + 1.0) / 2)
			_section(d, pk, "Drive Pod %d" % (int(sx + 1.0) + int(sy + 1.0) / 2 + 1), "hub")
			_in_section(d, pk)
			var pod := [_sec(74, 20, 20, sy * 48, sx * 48), _sec(92, 54, 54, sy * 55, sx * 55), _sec(140, 62, 62, sy * 60, sx * 60),
				_sec(222, 70, 70, sy * 66, sx * 66), _sec(229, 62, 62, sy * 63, sx * 63)]
			_loft(d, pod, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 18})
			var fx := "left" if sx < 0 else "right"
			var fy := "bottom" if sy < 0 else "top"
			var fc := ("bottom_" if sy < 0 else "top_") + ("left" if sx < 0 else "right")
			_plate(d, pod, 96.0, 218.0, fc, -1.0, 1.0, 1.2, "stripe", 0.3)
			_plate(d, pod, 100.0, 214.0, fx, -0.8, 0.8, 1.0, "hull2", 0.3)
			_plate(d, pod, 100.0, 214.0, fy, -0.8, 0.8, 1.0, "hull2", 0.3)
			_band(d, pod, 150.0, 154.0, "stripe", 1.2, 0.3)
			var np := Vector3(sx * 56.0, sy * 56.0, 0)
			_bell(d, np, [[220, 20], [224.5, 21], [225.6, 15]], "hull2", Basis.IDENTITY, 20)
			_bell(d, np, [[226, 14], [232, 16], [240, 20], [246, 23]], "engine", Basis.IDENTITY, 20)
			_ring(d, np, [[236.5, 18.6], [238, 19.6]], "metal", Basis.IDENTITY, 20)
			_drive(d, np + Vector3(0, 0, 246), 19.0)
			# Swept blade fins off the pod's outer corner and flanks
			var corner := Vector3(sx * 99.0, sy * 99.0, 196.0)
			_fin(d, corner, Vector3(sx, sy, 0.7), 40.0, 26.0, 3.2, "hull2")
			_fin(d, Vector3(sx * 101.0, sy * 60.0, 200.0), Vector3(sx, 0.1 * sy, 0.6), 26.0, 20.0, 2.6, "hull2")
			_fin(d, Vector3(sx * 60.0, sy * 101.0, 200.0), Vector3(0.1 * sx, sy, 0.6), 26.0, 20.0, 2.6, "hull2")
			_light(d, corner + Vector3(sx, sy, 0.7).normalized() * 40.0, "red" if sx < 0 else "green", 2.0)
			_in_section(d, "")
	_bell(d, Vector3.ZERO, [[226, 26], [232, 28], [234, 22]], "hull2", Basis.IDENTITY, 20)
	for rr in [10.0, 18.0]:
		_ring(d, Vector3.ZERO, [[234.0, rr], [235.0, rr]], "metal", Basis.IDENTITY, 20)
	_rcs_ring(d, head, [-222.0], 3.0, ["top", "bottom", "left", "right"], ch)
	_rcs_ring(d, hub, [110.0], 3.5, ["top", "bottom", "left", "right"], 0.2)
	_light(d, hull_point(head, -214.0, "top", 0.0, ch, 1.0), "white", 2.5)
	# Weapons: dorsal and ventral Foehammer turrets on the spine
	_railgun(d, "turret", Vector3(0, 41.0, -96.0), Vector3.UP, RAIL_ULTRA, Vector3(0, 45.0, -96.0), Vector3(24, 12, 40), 500.0)
	_railgun(d, "turret", Vector3(0, -41.0, -70.0), Vector3.DOWN, RAIL_ULTRA, Vector3(0, -45.0, -70.0), Vector3(24, 12, 40), 500.0)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		# Starboard, the annex covers the head's flank: that mount sits on the annex.
		_pdc(d, hull_point(annex if side > 0 else head, -172.0, f, 0.3, ch, 0.4), Vector3(side, 0.3, 0))
		_pdc(d, hull_point(spine, -124.0, f, 0.5, ch, 0.4), Vector3(side, 0.3, 0))
		_pdc(d, hull_point(spine, -44.0, f, -0.5, ch, 0.4), Vector3(side, -0.3, 0))
		_tube(d, Vector3(20.0 * side, -30.0, -138.0))
		_box(d, Vector3(20.0 * side, -30.0, -136.0), Vector3(6.0, 6.0, 1.0), "dark")
	_pdc(d, hull_point(spine, -30.0, "top", 0.0, ch, 0.4), Vector3.UP)
	_pdc(d, hull_point(spine, -30.0, "bottom", 0.0, ch, 0.4), Vector3.DOWN)
	for f in diag:
		_pdc(d, hull_point(flare, 40.0, f, 0.0, 0.2, 0.4), FACE_NORMALS[f])
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var fc := ("bottom_" if sy < 0 else "top_") + ("left" if sx < 0 else "right")
			_pdc(d, Vector3(sx * 60.0, sy * 60.0, 170.0) + FACE_NORMALS[fc] * 44.0, FACE_NORMALS[fc])
			# Aft nacelle mounts on each pod's outer rear corner cover the stern.
			_pdc(d, Vector3(sx * 92.0, sy * 92.0, 229.5), Vector3(sx * 0.45, sy * 0.45, 1.0))
	# Modules
	_module(d, "cic", "cic", "Combat Information Center", Vector3(0, 0, -60), Vector3(24, 18, 30), 700.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fwd Crew Decks", Vector3(0, 16, -110), Vector3(44, 30, 44), 900.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Aft Crew Decks", Vector3(0, 24, 30), Vector3(44, 30, 50), 900.0, false, 15.0)
	_module(d, "hangar", "compartment", "Hangar Bay", Vector3(0, -18, 30), Vector3(50, 36, 60), 1200.0, false, 5.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 110), Vector3(50, 50, 30), 900.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 160), Vector3(40, 40, 40), 1100.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0, 206), Vector3(48, 48, 30), 1200.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(-6, 0, -220), Vector3(36, 36, 20), 400.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 220), Vector3(60, 84, 12), 400.0, true, 15.0)
	_module(d, "sensors", "sensors", "Primary Sensors", Vector3(-6, 24, -222), Vector3(30, 10, 24), 350.0, true, 10.0)
	_module(d, "magazine", "magazine", "Fwd Torpedo Magazine", Vector3(-4, 0, -180), Vector3(28, 22, 50), 700.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Aft Torpedo Magazine", Vector3(0, -26, -120), Vector3(46, 18, 30), 700.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 6, -58))
	_crew(d, "pilot", Vector3(4, 4, -66))
	_crew(d, "gunner", Vector3(-4, 4, -64))
	_crew(d, "gunner", Vector3(-6, 2, -52))
	_crew(d, "engineer", Vector3(0, 10, 150))
	_crew(d, "engineer", Vector3(8, -6, 110))
	_crew(d, "engineer", Vector3(-8, 4, 190))
	_crew(d, "crew", Vector3(0, 16, -110))
	_crew(d, "crew", Vector3(10, 24, 30))
	_crew(d, "crew", Vector3(-10, -18, 30))
	_crew(d, "crew", Vector3(-4, -6, -180))
	_crew(d, "crew", Vector3(6, 20, -10))
	return d
