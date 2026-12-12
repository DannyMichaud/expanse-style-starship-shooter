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
	_crown(d.parts[-1])
	_loft(d, chin, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 4})
	_keel_saddles(d.parts[-1])
	_loft(d, mid, "hull", Transform3D.IDENTITY, {"chamfer": 0.45, "greeble": 12, "section": "mid"})
	_neck(d.parts[-1])
	_loft(d, hub, "hull2", Transform3D.IDENTITY, {"chamfer": 0.22, "greeble": 12, "section": "hub"})
	_coupling(d.parts[-1], Vector3(-10.2, 1.3, 18.1), Vector3.LEFT)
	_in_section(d, "")
	var diag := ["top_left", "top_right", "bottom_left", "bottom_right"]
	# Head: shoulder plates on the flanks, orange-edged crown, launcher face
	for f in diag:
		_plate(d, head, -41.5, -13.0, f, 0.35, 0.95, 0.2, "accent", ch)
		_plate(d, head, -41.5, -13.0, f, -0.95, 0.25, 0.3, "hull2", ch)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		# An asymmetric cheek rises toward the aft shoulder. The leading
		# bevel seats in the prow and the aft edge returns to the neck.
		var sh := [_sec(-40.5, 1.3, 5.6, 0.9, 8.22 * side), _sec(-37, 2.1, 10, 1.1, 8.74 * side),
			_sec(-31, 2.4, 11.1, 1.4, 8.85 * side), _sec(-20, 2.75, 12, 2, 8.92 * side),
			_sec(-15.0, 1.8, 8.9, 2.7, 8.8 * side), _sec(-12.4, 1, 4.2, 3.1, 8.26 * side)]
		_loft(d, sh, "hull", Transform3D.IDENTITY, {"chamfer": 0.55, "collide": false})
		_plate(d, sh, -36.5, -16.0, f, -0.8, 0.8, 0.14, "hull2", 0.55)
		_plate(d, sh, -37.5, -15.0, f, 0.72, 0.95, 0.16, "accent", 0.55)
		_text(d, "MCRN", hull_point(sh, -26.0, f, 0.2, 0.55, 0.1), Vector3(side, 0, 0), Vector3.UP, 2.4)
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
			# Wrap a pair of swept cheeks down the sides of the cowl,
			# leaving the central warning stripe and beacons exposed.
			var cowl := [_sec(4, 4, 1.4, r - 2.3), _sec(10, 9.5, 3.8, r - 0.7),
				_sec(24, 11, 4.4, r - 1), _sec(34, 9, 3.6, r - 0.6), _sec(39, 7, 2.6, r - 0.1),
				_sec(40.5, 4.8, 1.4, r - 0.6)]
			_loft(d, cowl, "hull2", Transform3D(arm, Vector3.ZERO), {"chamfer": 0.68, "collide": false})
			for edge: float in [-1, 1]:
				_skin(d.parts[-1], [_sec(8, 2.3, 1.8, r - 2.6, edge * 2.6), _sec(15, 4.3, 5.8, r - 1.9, edge * 4.6),
					_sec(27, 4.7, 6.4, r - 0.7, edge * 4.5), _sec(32, 3.8, 5.3, r - 0.2, edge * 4),
					_sec(37, 2.2, 3, r - 1.3, edge * 3.5)], "hull", 0.76)
				# A return strip and two short ties follow each changing slope.
				_skin(d.parts[-1], [_sec(13, 0.72, 0.44, r + 0.4, edge * 4.2),
					_sec(15, 1.1, 0.48, r + 1, edge * 4.6), _sec(27, 1.2, 0.62, r + 2.5, edge * 4.5),
					_sec(32, 1, 0.5, r + 2.42, edge * 4), _sec(35, 0.55, 0.5, r + 0.92, edge * 3.65)], "dark")
				for z: float in [17.5, 26]:
					var y := r + 1 + (z - 15) * 0.125
					_skin(d.parts[-1], [_sec(z - 0.6, 2.8, 1.17, y - 0.12, edge * 4.45),
						_sec(z + 0.6, 2.8, 1.17, y + 0.03, edge * 4.45)], "metal", 0.7)
				_skin(d.parts[-1], [_sec(15, 0.44, 0.82, r - 1.9, edge * 6.67),
					_sec(23, 0.56, 1.62, r - 1.1, edge * 6.84),
					_sec(27, 0.44, 0.83, r - 0.7, edge * 6.84)], "hull3", 0.72)
			_loft(d, [_sec(10.5, 1.4, 0.4, r + 1.25), _sec(36.0, 1.4, 0.4, r + 1.25)], "accent", Transform3D(arm, Vector3.ZERO),
				{"chamfer": 0.0, "collide": false})
			# The diagonal strut widens into a shoe where it meets the pod.
			_loft(d, [_sec(9, 1.8, 5.8, 15.4), _sec(14, 4.8, 8.8, 15.2),
				_sec(27, 4.3, 8.8, 15.4), _sec(33, 2.7, 6.8, 15.7)], "hull2",
				Transform3D(arm, Vector3.ZERO), {"chamfer": 0.58, "collide": false})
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


## A high spine on staggered supports sits over the foredeck. Keep the
## forward end low to clear the mast and the centre line beacon.
static func _crown(head: Dictionary) -> void:
	_skin(head, [_sec(-39, 1.4, 1.24, 9), _sec(-35, 6.5, 2.4, 10),
		_sec(-24, 6, 2.67, 10), _sec(-21, 4, 1.7, 9.35)], "hull2", 0.62)
	_raceway(head, Vector3(0, 11.19, -35.5), Vector3(0, 11.27, -24.4), Vector3.UP, 2.68, 0.76, "hull3")
	for s: float in [-1, 1]:
		var offset := 1.6 if s < 0 else 0.0
		_skin(head, [_sec(-37 + offset, 2, 1.56, 8.78, s * 5.36), _sec(-31 + offset, 4.25, 4.52, 9.94, s * 5.85),
			_sec(-28.8 + offset, 4.86, 5.2, 10.3, s * 6.01), _sec(-26 + offset, 3.4, 2, 9.11, s * 6.3)], "hull3", 0.69)
		_skin(head, [_sec(-22, 3.84, 3.95, 9.9, s * 6.4), _sec(-18, 6.27, 5.71, 9.62, s * 6.52),
			_sec(-15, 6.14, 4.25, 9.39, s * 6.42), _sec(-10, 2.91, 2.61, 7.3, s * 5.46)], "hull", 0.72)
		_skin(head, [_sec(-34 + offset, 1.45, 1.1, 10.9, s * 5.84), _sec(-28 + offset, 3.86, 1.77, 12.6, s * 6.04),
			_sec(-22, 3.9, 2.25, 13.32, s * 6.39), _sec(-19, 4.1, 2.1, 13.2, s * 6.45),
			_sec(-14, 2.7, 1.55, 11.1, s * 6.65)], "hull2", 0.6)
		_skin(head, [_sec(-28 + offset, 0.52, 0.54, 12.65, s * 7.84), _sec(-22, 0.57, 0.83, 13.28, s * 8.31),
			_sec(-19, 0.58, 0.83, 13.2, s * 8.45), _sec(-16.2, 0.42, 0.4, 12, s * 8.17)], "metal")
		# The cheek rolls into the foot of the rear support.
		_skin(head, [_sec(-21, 1, 2, 5, s * 9.42), _sec(-18, 2.2, 6.26, 5, s * 9.78),
			_sec(-15.7, 2.6, 6.88, 4.74, s * 9.76), _sec(-12.54, 1.91, 4.68, 3.62, s * 8.74),
			_sec(-10.07, 0.78, 2, 2.87, s * 7.56)], "hull3", 0.64)
		_raceway(head, Vector3(10.16 * s, -1.7, -28), Vector3(9.88 * s, -0.87, -16.52),
			Vector3(s, 0, 0), 1.12, 0.57, "hull", "metal")


## Broad overlapping skirts flare out from under the chin. The raised
## strip on the rear half bridges the break between two shorter plates.
static func _keel_saddles(chin: Dictionary) -> void:
	for s: float in [-1, 1]:
		_skin(chin, [_sec(-43, 1.1, 2, -8.2, s * 5.55), _sec(-39, 3.3, 5.21, -9, s * 7.54),
			_sec(-34, 3.73, 6.2, -9.52, s * 7.71), _sec(-30.1, 2.1, 4.17, -9.7, s * 7.2)], "hull", 0.61)
		_skin(chin, [_sec(-29.5, 3.1, 5.4, -9.86, s * 7.38), _sec(-24.8, 4.16, 7.54, -10.14, s * 7.74),
			_sec(-21.4, 4.06, 6.53, -9.73, s * 7.6), _sec(-16.3, 3.11, 3.84, -7.8, s * 6.65),
			_sec(-12.9, 2.23, 1.81, -6.52, s * 5.11)], "hull3", 0.71)
		_skin(chin, [_sec(-37, 0.91, 0.81, -9.84, s * 9.04), _sec(-32, 1.23, 1.59, -10.27, s * 9.31),
			_sec(-25, 1.46, 1.73, -10.43, s * 9.9), _sec(-21.3, 1.29, 1.41, -9.91, s * 9.67),
			_sec(-17.5, 1.04, 0.65, -8.44, s * 8.26)], "hull2")
		_skin(chin, [_sec(-32, 0.32, 0.59, -10.27, s * 9.92),
			_sec(-25, 0.36, 0.81, -10.44, s * 10.55), _sec(-21.7, 0.26, 0.48, -10, s * 10.31)], "accent")


## Four separate strakes along the diagonal faces preserve the narrow
## waist and leave the flat facets available for hatches and fittings.
static func _neck(middle: Dictionary) -> void:
	for sx: float in [-1, 1]:
		for sy: float in [-1, 1]:
			var xf := Transform3D(Basis(Vector3.BACK, atan2(-sx, sy)), Vector3(0, 0.5, 0))
			_skin(middle, [_sec(-9.44, 2.5, 1.8, 7.35), _sec(-5.42, 4.87, 3.14, 8.63),
				_sec(2.4, 3.69, 1.7, 8.57), _sec(8.99, 3.14, 2.25, 8.51)], "hull2", 0.72)
			middle.skins[-1].xf = xf
			_raceway(middle, xf * Vector3(0, 10.04, -5.61), xf * Vector3(0, 9.47, 8.94),
				xf.basis.y, 2.14, 0.62, "metal", "hull")
