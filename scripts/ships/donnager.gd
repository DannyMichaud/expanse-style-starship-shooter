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
	_loft(d, spine, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 18})
	_in_section(d, "hub")
	_loft(d, flare, "hull", Transform3D.IDENTITY, {"chamfer": 0.2})
	_loft(d, hub, "hull2", Transform3D.IDENTITY, {"chamfer": 0.2, "greeble": 9})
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
		if f in ["top", "bottom"]:
			_spine_verges(d.parts[-1])
	_windows(d, head, -226.0, -150.0, [0.55], 1.4, ch, 1)
	_windows(d, spine, -130.0, -30.0, [0.78, 0.62], 1.4, ch, 2)
	_strip(d, hull_point(head, -236.0, "top", 0.0, ch, 0.2), hull_point(head, -232.0, "top", 0.0, ch, 0.2),
		Vector3(0, 1, -0.6), 0.5, 18.0, "window")
	_bridge_frames(d.parts[-1])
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
	_in_section(d, "spine")
	for side: float in [-1, 1]:
		_spine_gallery(d, side)
	_in_section(d, "hub")
	for i in 4:
		var b := Basis(Vector3.BACK, i * PI * 0.5)
		var deck := 2.0 if i % 2 else 0.0
		_shoulders(d, b, deck)
		_engineering(d, b, deck)
	_in_section(d, "")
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
			_pod_inspection(d.parts[-1], sx * sy, true)
			_plate(d, pod, 100.0, 214.0, fy, -0.8, 0.8, 1.0, "hull2", 0.3)
			_pod_inspection(d.parts[-1], -sx * sy, false)
			_band(d, pod, 150.0, 154.0, "stripe", 1.2, 0.3)
			var np := Vector3(sx * 56.0, sy * 56.0, 0)
			_bell(d, np, [[220, 20], [224.5, 21], [225.6, 15]], "hull2", Basis.IDENTITY, 20)
			_bell(d, np, [[226, 14], [232, 16], [240, 20], [246, 23]], "engine", Basis.IDENTITY, 20)
			_ring(d, np, [[236.5, 18.6], [238, 19.6]], "metal", Basis.IDENTITY, 20)
			_drive(d, np + Vector3(0, 0, 246), 19.0)
			_pod_cowling(d, sx, sy)
			# Swept blade fins off the pod's outer corner and flanks
			var corner := Vector3(sx * 91.0, sy * 91.0, 196.0)
			var tip := _fin(d, corner, Vector3(sx, sy, 0.7), 49.0, 26.0, 3.2, "hull2")
			_fin(d, Vector3(sx * 97.0, sy * 60.0, 200.0), Vector3(sx, 0.1 * sy, 0.6), 30.0, 20.0, 2.6, "hull2")
			_fin(d, Vector3(sx * 60.0, sy * 97.0, 200.0), Vector3(0.1 * sx, sy, 0.6), 30.0, 20.0, 2.6, "hull2")
			_light(d, tip, "red" if sx < 0 else "green", 2.0)
			_in_section(d, "")
	_stern(d)
	_neck(d)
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


## The bridge strip is pitched with the nose. Divide the light behind
## deep external mullions and a shading brow following that same pitch.
static func _bridge_frames(glass: Dictionary) -> void:
	var end: float = glass.sections[1][0]
	for y: float in [-8.9, -6.5, -4.1, -1.7, 1.7, 4.1, 6.5, 8.9]:
		_skin(glass, [_sec(-end, 0.67, 0.38, y, 0.24), _sec(end, 1.44, 0.59, y, 0.47)], "cover_hull2")
	for z: float in [-end, 0, end]:
		var reach := 1.93 if z == end else 0.94
		_skin(glass, [_sec(z - 0.31, reach, 18.9, 0, reach * 0.38),
			_sec(z + 0.31, reach, 18.9, 0, reach * 0.38)], "cover_hull3")


## The long flat deck has two staggered rows of crew spaces. Projecting
## brows shadow the glazing. The gaps between them expose the sill below.
static func _spine_verges(plate: Dictionary) -> void:
	for side: float in [-1, 1]:
		var x := side * 25.4
		_skin(plate, [_sec(-133, 5, 1.5, 38.5, x), _sec(-122, 13.8, 3.4, 40, x),
			_sec(-57, 13.8, 3.4, 40, x), _sec(-34, 10, 3.4, 40, x),
			_sec(-27, 6, 1.5, 38.5, x)], "cover_hull3")
		var split := -82.0 if side > 0 else -69.0
		for span: Vector2 in [Vector2(-121, split - 3), Vector2(split + 3, -37)]:
			var a := span.x
			var b := span.y
			var y := 43.35 if a == -121 else 42.89
			_skin(plate, [_sec(a, 8, 2.3, 41.5, x), _sec(a + 3, 10, 4.8, 42.2, x),
				_sec(b - 2, 10, 4.8, 42.2, x), _sec(b, 8, 2.3, 41.5, x)], "dark")
			_skin(plate, [_sec(a + 4, 10.2, 1.12, y - 0.34, x),
				_sec(b - 3, 10.2, 1.12, y - 0.34, x)], "windows", 0)
			_skin(plate, [_sec(a - 3, 6, 2, 41.3, x), _sec(a + 3, 13.2, 3.7, y + 2.4, x),
				_sec(b - 3, 12.9, 2.7, y + 1.89, x), _sec(b + 1, 7.8, 1.9, 41.45, x)], "hull")
			# Narrow copper conduit descending the inboard edge of the roof.
			var tip := x - side * 3.8
			_skin(plate, [_sec(a + 3, 1.7, 0.88, y + 4.22, tip),
				_sec(b - 3, 1.7, 0.88, y + 3.19, tip)], "stripe")
			for i in range(9, int(b - a) - 5, 7):
				var z := a + i
				_skin(plate, [_sec(z, 13.5, 0.72, 41.83, x), _sec(z + 0.52, 12.4, 2.87, 42.85, x),
					_sec(z + 1, 11.5, 2.92, 42.86, x)], "metal")


## A pair of open service galleries flank the armored spine. The pressure
## hull remains continuous below the suspended deck and its sloping cheeks.
static func _spine_gallery(d: Dictionary, side: float) -> void:
	var n := Vector3(side, 0, 0)
	var basis := Basis(n.cross(Vector3.BACK), n, Vector3.BACK)
	var xf := Transform3D(basis, Vector3.ZERO)
	var shell := {"collide": false, "chamfer": 0.55}
	# Two tapered armor skirts protect the recess. Leave the fore and aft
	# corners open around the small mounts.
	for edge: float in [-1.0, 1.0]:
		var z0 := -112.0 if side * edge < 0 else -132.0
		var z1 := -54.0 if side * edge > 0 else -26.0
		_loft(d, [_sec(z0, 7, 2, 40, edge * 12), _sec(z0 + 8, 18, 8, 43, edge * 15),
			_sec(-88, 20, 9, 43.5, edge * 15), _sec(z1 - 7, 15, 6, 42, edge * 14),
			_sec(z1, 7, 2, 40, edge * 10)], "hull", xf, shell)
		# Return the two gallery trunks down the slope of each cheek.
		var crest := xf * Vector3(edge * 12.3, 47.94, -88)
		_raceway(d.parts[-1], xf * Vector3(edge * 12.3, 46.98, z0 + 8), crest + Vector3.FORWARD * 0.72,
			n, 7.3, 3.05, "hull3", "metal")
		_raceway(d.parts[-1], crest + Vector3.BACK * 0.72, xf * Vector3(edge * 11.3, 44.92, z1 - 7),
			n, 6.6, 2.65, "hull2", "metal")
		_strip(d, xf * Vector3(edge * 5, 43, z0 + 8), xf * Vector3(edge * 5, 43, z1 - 7), n, 2, 1.3, "metal")
		# A copper return around the open edge of each shield.
		_loft(d, [_sec(z0 + 8, 1.8, 2, 46.5, edge * 17), _sec(-88, 2.3, 2, 47.5, edge * 17),
			_sec(z1 - 7, 1.8, 2, 44.5, edge * 16)], "stripe", xf, {"collide": false})
	_box(d, xf * Vector3(0, 41, -81), Vector3(12, 1, 102), "dark", false, basis)
	# Light comes through a row of working bays behind the access bridge.
	_strip(d, n * 41.7 + Vector3(0, 2, -118), n * 41.7 + Vector3(0, 2, -47), n, 0.5, 1.1, "windows")
	_truss(d, n * 43 + Vector3(0, -2, -118), n * 43 + Vector3(0, -2, -47), n, 7.5, 1.1, 9, Vector3.UP)
	for z: float in [-118, -87, -51]:
		_casting(d, xf * Vector3(0, 45, z), Vector3(10, 9, 5), "metal", basis)
		_casting(d, xf * Vector3(0, 50.2, z), Vector3(7, 2.1, 3), "stripe", basis)
	_loft(d, [_sec(-121, 2.5, 2.5, 48), _sec(-108, 6.5, 4, 51),
		_sec(-88, 6.5, 4, 51), _sec(-77, 5, 3, 50), _sec(-47, 3.5, 3, 50)], "hull3", xf, shell)


## Flare armor rises to meet the pod roots. The center channel retains
## the hull lettering and the diagonal cutouts leave the corners exposed.
static func _shoulders(d: Dictionary, basis: Basis, deck: float) -> void:
	var xf := Transform3D(basis, Vector3.ZERO)
	var n := basis.y
	for side: float in [-1.0, 1.0]:
		_loft(d, [_sec(-15, 8, 4, deck + 41, side * 22), _sec(4, 18, 9, deck + 48, side * 24),
			_sec(25, 20, 12, deck + 54, side * 27), _sec(61, 21, 12, deck + 62, side * 34),
			_sec(76, 18, 5, deck + 62, side * 38)], "hull2", xf, {"chamfer": 0.57, "collide": false})
		# The crest widens aft. Roll the trim onto the outside edge
		# and leave a deep reveal for the inspection walk between shoes.
		var p0 := xf * Vector3(side * 26, deck + 52.5, 4)
		var p1 := xf * Vector3(side * 30.8, deck + 60, 25)
		var p2 := xf * Vector3(side * 37.8, deck + 68, 61)
		var centre := p1.lerp(p2, 0.42) - basis.x * (side * 5.35)
		var across := basis.x * signf(-side)
		var walk := Transform3D(axes(across, (p2 - p1) * signf(-side)), centre)
		d.parts[-1].inspection_walks = [{"xf": walk, "span": 21.4, "glazed": deck > 0 and side < 0}]
		_strip(d, p0, p1, n, 1.1, 3.4, "stripe")
		_strip(d, p1, p2, n, 1.1, 3.4, "stripe")
		for shoe: Vector3 in [p0, p1, p1.lerp(p2, 0.81)]:
			_casting(d, shoe, Vector3(5.38, 2.43, 1.61), "hull3", basis)
			_skin(d.parts[-1], [_sec(-0.26, 4.97, 0.59, 1.15), _sec(0.26, 4.97, 0.59, 1.15)], "metal")
		_strip(d, xf * Vector3(side * 9, deck + 43.2, -9), xf * Vector3(side * 13.7, deck + 60, 69), n, 1.3, 1.2, "metal")
	# An interrupted armored sill closes the aft edge of the letter panel.
	_loft(d, [_sec(62, 27, 2, deck + 59), _sec(67, 37, 7, deck + 63),
		_sec(76, 40, 9, deck + 66), _sec(81, 39, 6, deck + 67)], "hull", xf, {"chamfer": 0.44, "collide": false})


## Twin manifolds, cooling banks and braced access beams in the shadowed
## channels between the drive pods. Their brackets sit on the central hub.
static func _engineering(d: Dictionary, basis: Basis, deck: float) -> void:
	var xf := Transform3D(basis, Vector3.ZERO)
	var n := basis.y
	_box(d, xf * Vector3(0, deck + 65.5, 167), Vector3(53, 2.2, 109), "dark", false, basis)
	for side: float in [-1.0, 1.0]:
		var pipe := xf * Vector3(side * 18.5, deck + 69, 0)
		_bell(d, pipe, [[88, 2.1], [97, 4.8], [184, 4.8], [213, 3.3]], "metal", basis, 10)
		for z: float in [99, 139, 180, 201]:
			_casting(d, pipe + Vector3(0, 0, z), Vector3(11.4, 12, 3.2), "hull", basis)
		# The space behind each rail remains open between its supports.
		var p := xf * Vector3(side * 24, deck + 69, 90)
		_truss(d, p, p + Vector3.BACK * 123, n, 16, 2.6, 20, basis.x)
		_strip(d, p + n * 16, p + n * 16 + Vector3.BACK * 123, n, 3, 5, "hull3")
		for z: float in [90, 149, 213]:
			_casting(d, xf * Vector3(side * 24, deck + 75, z), Vector3(7, 23, 7), "hull2", basis)
	for z: float in [132, 166, 200]:
		var foot := xf * Vector3(0, deck + 66.7, z)
		_radiator(d, foot, n, Vector3.BACK, 8, 3.4, 7, 24)
		for s: float in [-1, 1]:
			_box(d, foot + basis.x * s * 12.5 + n * 3.4, Vector3(1.8, 8, 28), "hull", false, basis)
	# Removable crossheads over the return pipes.
	for z: float in [149, 214]:
		_casting(d, xf * Vector3(0, deck + 81, z), Vector3(49, 5, 6), "hull", basis)
		_casting(d, xf * Vector3(0, deck + 84, z), Vector3(36, 1.8, 3.6), "stripe", basis)


## The nacelle plates already carry the outward pitch of the pod. Seat
## the tapered leading shield on that face and run the service walk down
## its exposed edge. The two sides have different working clearances.
static func _pod_inspection(plate: Dictionary, side: float, flank: bool) -> void:
	var points: Array[Vector3] = []
	var shield := []
	for z: float in [101, 108, 129, 139]:
		var e := hull_extent(plate.sections, z)
		var top: float = e[2] + e[1] * 0.5
		var x: float = e[3] + side * (3.94 if flank else -1.6)
		var width := 16.6 if z == 108 or z == 129 else 10.0
		var rise := 4.4 if z == 108 or z == 129 else 1.4
		shield.append(_sec(z, width, rise, top + rise * 0.5 - 0.48, x))
		points.append(plate.xf * Vector3(x, top + 3.92, z))
	_skin(plate, shield, "hull", 0.55)
	var along := points[2] - points[1]
	var walk := Transform3D(axes(plate.xf.basis.x, along), points[1].lerp(points[2], 0.51))
	plate.inspection_walks = [{"xf": walk, "span": 20.5, "glazed": flank}]
	# The recessed line alongside the shield continues up the bare
	# plate until the first aft vane attachment.
	var bed := []
	for z: float in [106, 140, 182]:
		var e := hull_extent(plate.sections, z)
		var top: float = e[2] + e[1] * 0.5
		var x: float = e[3] - side * (9.68 if flank else 13.69)
		bed.append(_sec(z, 4.8, 1.67, top + 0.52, x))
	_skin(plate, bed, "cover_hull2")
	var cuts := [107, 118, 140, 151, 169, 181] if flank else [107, 129, 140, 158, 181]
	for i in cuts.size() - 1:
		var cover := []
		var a: float = cuts[i] + 0.26
		var b: float = cuts[i + 1] - 0.26
		var rise := 1.67 if i % 3 == 1 else 0.92
		for z: float in [a, a + 0.86, b - 0.59, b]:
			var e := hull_extent(bed, z)
			var step := 0.65 if z == a or z == b else 0.0
			cover.append(_sec(z, 3.75 - step, rise - step * 0.64, e[2] + 0.66 + (rise - step * 0.64) * 0.5, e[3]))
		_skin(plate, cover, "cover_hull3" if i % 3 == 1 else "cover_hull")


## Heat shields, recessed couplings and attachment shoes at the roots
## of the aft vanes. This assembly is carried away with its own pod.
static func _pod_cowling(d: Dictionary, sx: float, sy: float) -> void:
	var n := Vector3(sx, sy, 0).normalized()
	var b := Basis(n.cross(Vector3.BACK), n, Vector3.BACK)
	_loft(d, [_sec(180, 6, 3, 126), _sec(189, 14, 10, 131), _sec(211, 19, 9, 134),
		_sec(225, 10, 4, 131)], "hull2", Transform3D(b, Vector3.ZERO), {"collide": false, "chamfer": 0.52})
	for r: Vector3 in [Vector3(sx, 0, 0), Vector3(0, sy, 0)]:
		var rb := Basis(r.cross(Vector3.BACK), r, Vector3.BACK)
		var foot := Vector3(sx * 60, sy * 60, 0) + r * 38
		_loft(d, [_sec(157, 8, 3, -4), _sec(172, 19, 9, 0), _sec(193, 22, 11, 2),
			_sec(216, 16, 10, 3), _sec(226, 11, 4, 1)], "hull", Transform3D(rb, foot), {"collide": false, "chamfer": 0.52})
		_strip(d, foot + r * 7 + Vector3(0, 0, 194), foot + r * 7 + Vector3(0, 0, 216), r, 5, 7, "stripe")
	# Raised socket on the otherwise bare bulkhead.
	var nozzle := Vector3(sx * 56, sy * 56, 0)
	_bell(d, nozzle, [[227, 25.5], [230, 25.5], [232, 22]], "hull2", Basis.IDENTITY, 16)
	for i in 8:
		var rb := Basis(Vector3.BACK, i * PI * 0.25)
		_box(d, nozzle + rb * Vector3(0, 23.4, 231.5), Vector3(6, 3.8, 4.6), "metal", false, rb)


## Split armor around the aft pressure lock, with clamps that bridge the
## central service gap and a shaded ring beneath the hatch rim.
static func _stern(d: Dictionary) -> void:
	_in_section(d, "hub")
	_bell(d, Vector3.ZERO, [[228, 30], [233, 28], [234, 23]], "hull2", Basis.IDENTITY, 16)
	_ring(d, Vector3.ZERO, [[233, 24], [237, 22], [237, 19], [234, 18]], "metal", Basis.IDENTITY, 16)
	_bell(d, Vector3.ZERO, [[233, 18.4], [234.3, 18.4]], "dark", Basis.IDENTITY, 16)
	_bell(d, Vector3.ZERO, [[234, 15.8], [235, 13.9]], "hull", Basis.IDENTITY, 8)
	_box(d, Vector3(0, 0, 235.2), Vector3(1.1, 26, 0.6), "dark")
	for i in 4:
		var b := Basis(Vector3.BACK, i * PI * 0.5)
		var mount := Transform3D(b, Vector3.ZERO)
		_loft(d, [_sec(228, 53, 33, 44), _sec(231, 48, 27, 44), _sec(233, 36, 19, 44)],
			"hull", mount, {"collide": false, "chamfer": 0.52})
		_box(d, b * Vector3(0, 46, 233.3), Vector3(34, 10, 2), "hull2", false, b)
		_box(d, b * Vector3(0, 51, 234), Vector3(28, 2, 1.6), "stripe", false, b)
		for flank: float in [-1, 1]:
			_strip(d, b * Vector3(flank * 7, 23, 235), b * Vector3(flank * 14, 43, 234), Vector3.BACK, 3.2, 4, "metal")
			_box(d, b * Vector3(flank * 7, 21, 237), Vector3(5, 7, 3), "hull3", false, b)
	_in_section(d, "")


## The smaller command head seats in four independent sloping shoes.
## The gap below each cheek exposes the triangulated support web.
static func _neck(d: Dictionary) -> void:
	_in_section(d, "spine")
	for sx: float in [-1, 1]:
		for sy: float in [-1, 1]:
			var start := Vector3(sx * 19 - 3, sy * 18, -169)
			var end := Vector3(sx * 31, sy * 27, -132)
			var n := Vector3(sx, sy, 0).normalized()
			var b := axes(n.cross(Vector3.BACK), end - start)
			_truss(d, start - n * 3, end - n * 3, n, 8, 1.6, 7, b.x)
			_loft(d, [_sec(0, 5, 3, 4), _sec(9, 8, 5, 6), _sec(34, 13, 7, 6), _sec(44, 13, 10, 2)],
				"hull", Transform3D(b, start), {"collide": false, "chamfer": 0.48})
			_strip(d, start + b * Vector3(0, 8.5, 9), start + b * Vector3(0, 9.5, 34), b.y, 0.9, 2.3, "stripe")
	_in_section(d, "")
