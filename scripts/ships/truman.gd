extends ShipDefs
## UNN Truman-class dreadnought.


static func build() -> Dictionary:
	var d := _new_def("truman", "Truman-class Dreadnought", FACTION_UNN, "capital", 376.0)
	d.description = "One of the longest-serving hulls in UN history. Broad, heavily armored and armed with two Farren-pattern heavy railgun turrets."
	d.names = ["UNN Agatha King", "UNN Truman", "UNN Thomas Prince"]
	d.merge({"max_g": 5.0, "ang_accel": 0.06, "max_ang_vel": 0.13, "rcs_g": 0.15, "armor": 130.0,
		"torpedoes": 40, "mass_t": 200000.0, "ecm": 0.8})
	# Hammerhead missile nose on open trusses, a long square command tower,
	# a collar ring, the turret block and six drive pods in a hexagonal ring.
	var ch := 0.24
	var head := [_sec(-176, 34, 28), _sec(-172, 44, 36), _sec(-144, 46, 40), _sec(-139, 40, 36)]
	var tower := [_sec(-142, 48, 48), _sec(-136, 56, 56), _sec(-12, 56, 56), _sec(-7, 62, 62)]
	var collar := [_sec(-9, 70, 70), _sec(-5, 78, 78), _sec(7, 78, 78), _sec(10, 70, 70)]
	var mach := [_sec(9, 62, 62), _sec(26, 62, 62)]
	var block := [_sec(24, 80, 80), _sec(28, 88, 88), _sec(58, 88, 88), _sec(62, 82, 82)]
	var core := [_sec(56, 72, 72), _sec(158, 62, 62)]
	_section(d, "head", "Missile Head")
	_section(d, "tower", "Command Tower", "head")
	_section(d, "aft", "Engineering", "tower")
	_loft(d, head, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 20, "section": "head"})
	_loft(d, tower, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 26, "section": "tower"})
	_loft(d, collar, "hull3", Transform3D.IDENTITY, {"round": 24, "section": "tower"})
	_loft(d, mach, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4, "greeble": 25, "section": "aft"})
	d.parts[-1].expansion_joint = Transform3D(Basis.IDENTITY, Vector3.BACK * 16.7)
	_loft(d, block, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 30, "section": "aft"})
	# Two vertical companionways just aft of the painted belt, fore
	# and below the small flank mounts. Their deck runs along ship Y.
	d.parts[-1].inspection_walks = []
	for side: float in [-1, 1]:
		var n := Vector3.RIGHT * side
		var face := Basis(n.cross(Vector3.UP), n, Vector3.UP)
		var at := Transform3D(face, Vector3(44 * side, -6, 38))
		_skin(d.parts[-1], [_sec(-24, 5, 1), _sec(-19, 12, 2.2),
			_sec(18, 11, 1.6), _sec(24, 6, 1)], "cover_hull2")
		var seat: Dictionary = d.parts[-1].skins[-1]
		seat.xf = at
		d.parts[-1].inspection_walks.append({"xf": at.translated_local(Vector3.UP * 0.93), "span": 34, "glazed": false})
	_loft(d, core, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4, "section": "aft"})
	# Hammerhead: UN-blue missile block, twin dorsal launchers and the two
	# outboard missile slabs braced to the tower on lattice trusses
	for f in ["left", "right", "top", "bottom"]:
		_plate(d, head, -170.0, -146.0, f, -0.85, 0.85, 0.8, "accent", 0.3)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var launcher := [_sec(-182, 14, 10, 23, 11 * side), _sec(-160, 16, 12, 24, 11 * side), _sec(-152, 12, 8, 22, 11 * side)]
		_loft(d, launcher, "hull3", Transform3D.IDENTITY, {"chamfer": 0.3, "section": "head"})
		# The outboard slabs hang off the head on nothing but lattice.
		_section(d, "slab_" + f, ("Port" if side < 0 else "Starboard") + " Missile Slab", "head", 3.0)
		_in_section(d, "slab_" + f)
		var slab := [_sec(-176, 16, 60, 0, 50 * side), _sec(-171, 20, 70, 0, 50 * side), _sec(-150, 20, 70, 0, 50 * side),
			_sec(-145, 14, 58, 0, 50 * side)]
		_loft(d, slab, "hull", Transform3D.IDENTITY, {"chamfer": 0.35, "greeble": 8})
		d.parts[-1].inspection_walks = [{"xf": Transform3D(Basis(Vector3.LEFT, Vector3.BACK, Vector3.UP),
			Vector3(50 * side, -3, -145)), "span": 39, "glazed": false}]
		_plate(d, slab, -168.0, -152.0, f, -0.8, 0.8, 0.6, "accent", 0.35)
		# Repeat the inboard name on the exposed face of the outboard slab.
		# The lettering belongs to this cover and leaves with it.
		d.parts[-1].fleet_mark = Vector3(60.5 * side, 0, -160)
		_plate(d, slab, -172.0, -148.0, "top", -0.8, 0.8, 0.6, "hull3", 0.35)
		_hammerhead(d, side)
		for ty in [16.0, -16.0]:
			_truss(d, Vector3(40.0 * side, ty, -158.0), Vector3(27.0 * side, ty * 0.6, -128.0), Vector3(0, 1, 0), 5.0, 1.4, 6.0,
				Vector3(side, 0, 0))
			_truss(d, Vector3(40.0 * side, ty, -160.0), Vector3(22.0 * side, ty * 0.7, -160.0), Vector3(0, 0, 1), 5.0, 1.2, 6.0)
		for ty in [18.0, 6.0]:
			_box(d, Vector3(50.0 * side, ty, -176.4), Vector3(8.0, 8.0, 1.0), "dark")
			_tube(d, Vector3(50.0 * side, ty, -177.0))
		_in_section(d, "")
		for tx in [-3.0, 3.0]:
			_box(d, Vector3(11.0 * side + tx, 24.0, -182.4), Vector3(4.6, 4.6, 1.0), "dark")
			_tube(d, Vector3(11.0 * side + tx, 24.0, -183.0))
	_text(d, "UNN", hull_point(head, -158.0, "left", 0.0, 0.3, 0.9), Vector3.LEFT, Vector3.UP, 9.0)
	_text(d, "UNN", hull_point(head, -158.0, "right", 0.0, 0.3, 0.9), Vector3.RIGHT, Vector3.UP, 9.0)
	# Tower: armored decks, dorsal spine plate, docking bays, banding
	_plate(d, tower, -134.0, -52.0, "top", -0.45, 0.45, 1.4, "hull3", ch)
	_plate(d, tower, -134.0, -52.0, "bottom", -0.45, 0.45, 1.4, "hull3", ch)
	_in_section(d, "tower")
	for f in ["left", "right"]:
		# The docking sponson rolls back into the pressure hull before
		# the collar. Keep its flat centre clear for the transfer seal.
		var n: Vector3 = FACE_NORMALS[f]
		var frame := Transform3D(Basis(n.cross(Vector3.BACK), n, Vector3.BACK), Vector3.ZERO)
		_loft(d, [_sec(-132, 7, 0.95, 28), _sec(-124, 16, 2.5, 28.9),
			_sec(-108, 19, 2.5, 28.9), _sec(-101, 12, 1.1, 28)], "accent", frame,
			{"chamfer": 0.73, "collide": false})
		_coupling(d.parts[-1], frame * Vector3(0, 30.15, -115.4), n)
		# Wrap the long shoulders above and below the service deck.
		for corner in ["top_" + f, "bottom_" + f]:
			_raceway(d.parts[-1], hull_point(tower, -132, corner, 0, ch), hull_point(tower, -101, corner, 0, ch),
				FACE_NORMALS[corner], 8.7, 3.1, "hull3", "hull")
			_raceway(d.parts[-1], hull_point(tower, -91, corner, 0, ch), hull_point(tower, -54, corner, 0, ch),
				FACE_NORMALS[corner], 8.7, 2.55, "hull", "hull3")
		var face: String = "top_" + f
		var diag: Vector3 = FACE_NORMALS[face]
		var station := hull_point(tower, -30, face, 0, ch)
		d.parts[-1].inspection_walks = [{"xf": Transform3D(Basis(diag.cross(Vector3.BACK), diag, Vector3.BACK),
			station), "span": 23.4, "glazed": false}]
		_dock(d, -1.0 if f == "left" else 1.0)
	_tower(d)
	_in_section(d, "")
	for z in [-100.0, -52.0]:
		_band(d, tower, z, z + 3.0, "stripe", 0.9, ch)
		_band(d, tower, z + 3.0, z + 8.0, "hull2", 0.7, ch)
	_ring(d, Vector3.ZERO, [[-2.0, 39.4], [1.0, 39.4]], "stripe", Basis.IDENTITY, 24)
	_windows(d, tower, -130.0, -60.0, [0.75, -0.75], 1.4, ch, 1)
	_windows(d, block, 30.0, 56.0, [0.4], 1.4, 0.3, 2)
	_mast(d, hull_point(tower, -60.0, "top", 0.7, ch), 14.0, 0.6)
	_dish(d, hull_point(tower, -80.0, "top", -0.7, ch), Vector3(-0.3, 1, -0.2), 5.0)
	_band(d, block, 30.0, 33.0, "stripe", 1.0, 0.3)
	# Drive cluster: six pods in a hexagonal ring, one drive each
	for k in 6:
		var a := PI * 0.5 + k * PI / 3.0
		var rb := Basis(Vector3.BACK, a - PI * 0.5)   # local +Y points radially out
		_section(d, "pod%d" % k, "Drive Pod %d" % (k + 1), "aft")
		_in_section(d, "pod%d" % k)
		var pod := [_sec(56, 28, 16, 36), _sec(70, 36, 36, 40), _sec(148, 38, 40, 44), _sec(154, 34, 34, 42)]
		_loft(d, pod, "hull", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.3, "greeble": 5})
		var radial := Vector3(cos(a), sin(a), 0)
		_cradle(d, rb, k)
		var np := radial * 37.0
		_bell(d, np, [[148, 15], [153, 15.5], [154.6, 12]], "hull2", Basis.IDENTITY, 18)
		_bell(d, np, [[155, 11], [162, 12.5], [172, 14], [184, 15.5], [188, 16]], "engine", Basis.IDENTITY, 20)
		_jacket(d.parts[-1], k)
		for rz in [166.0, 176.0]:
			_ring(d, np, [[rz, 14.4], [rz + 2.5, 14.9]], "metal", Basis.IDENTITY, 20)
		_drive(d, np + Vector3(0, 0, 188), 13.0)
		_in_section(d, "")
		# Petal fin between this pod and the next
		var mid := Vector3(cos(a + PI / 6.0), sin(a + PI / 6.0), 0)
		_fin(d, mid * 50.0 + Vector3(0, 0, 138), mid + Vector3(0, 0, 0.35), 18.0, 34.0, 2.4, "hull3")
	_bell(d, Vector3.ZERO, [[156, 20], [160, 18]], "hull2", Basis.IDENTITY, 6)
	_stern_well(d.parts[-1])
	_ring(d, Vector3.ZERO, [[159.8, 12.0], [160.4, 12.0]], "stripe", Basis.IDENTITY, 24)
	_rcs_ring(d, head, [-162.0], 2.6, ["top", "bottom"], 0.3)
	_rcs_ring(d, block, [44.0], 3.0, ["left", "right"], 0.3)
	_light(d, Vector3(-58.0, 0, -160.0), "red", 2.0)
	_light(d, Vector3(58.0, 0, -160.0), "green", 2.0)
	_light(d, hull_point(tower, -30.0, "top", 0.0, ch, 1.0), "white", 2.0)
	# Weapons: dorsal and ventral Farren-pattern turrets on the turret block
	_railgun(d, "turret", Vector3(0, 45.0, 42.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 49.0, 42.0), Vector3(22, 12, 36), 480.0)
	_railgun(d, "turret", Vector3(0, -45.0, 42.0), Vector3.DOWN, RAIL_HEAVY, Vector3(0, -49.0, 42.0), Vector3(22, 12, 36), 480.0)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		for z in [-120.0, -80.0, -40.0]:
			_pdc(d, hull_point(tower, z, f, 0.75 if z != -80.0 else -0.75, ch, 0.4), Vector3(side, 0.3, 0))
		_pdc(d, hull_point(block, 44.0, f, 0.5, 0.3, 0.4), Vector3(side, 0.3, 0))
	_pdc(d, hull_point(tower, -112.0, "top", 0.7, ch, 0.4), Vector3.UP)
	_pdc(d, hull_point(tower, -112.0, "bottom", -0.7, ch, 0.4), Vector3.DOWN)
	for k in [1, 2, 4, 5]:
		var a: float = PI * 0.5 + k * PI / 3.0
		var radial := Vector3(cos(a), sin(a), 0)
		_pdc(d, radial * 65.2 + Vector3(0, 0, 118), radial)
	# Stern cover: one mount at the aft end of each drive pod, canted aft so
	# it sees past the bells (the tower mounts are masked by the drive section).
	for k in 6:
		var a: float = PI * 0.5 + k * PI / 3.0
		var radial := Vector3(cos(a), sin(a), 0)
		_pdc(d, radial * 65.2 + Vector3(0, 0, 144), radial + Vector3(0, 0, 0.9))
	# Modules
	_module(d, "cic", "cic", "Combat Information Center", Vector3(0, 0, -64), Vector3(24, 18, 30), 650.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fwd Crew Decks", Vector3(0, 0, -110), Vector3(44, 30, 40), 850.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Aft Crew Decks", Vector3(0, 8, -28), Vector3(46, 30, 30), 700.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 40), Vector3(56, 40, 30), 900.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 92), Vector3(32, 30, 36), 1050.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0, 138), Vector3(44, 40, 30), 1150.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -162), Vector3(44, 36, 16), 380.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 44), Vector3(70, 44, 8), 380.0, true, 15.0)
	_module(d, "sensors", "sensors", "Primary Sensors", Vector3(0, 30, -80), Vector3(24, 6, 44), 330.0, true, 10.0)
	_module(d, "magazine", "magazine", "Fwd Torpedo Magazine", Vector3(0, -6, -150), Vector3(40, 22, 20), 650.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Flank Torpedo Magazines", Vector3(0, 6, -128), Vector3(48, 16, 14), 650.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 4, -62))
	_crew(d, "pilot", Vector3(4, 2, -72))
	_crew(d, "gunner", Vector3(-4, 2, -70))
	_crew(d, "gunner", Vector3(-6, 0, -56))
	_crew(d, "engineer", Vector3(0, 6, 92))
	_crew(d, "engineer", Vector3(10, -4, 40))
	_crew(d, "engineer", Vector3(-8, 2, 130))
	_crew(d, "crew", Vector3(0, 4, -110))
	_crew(d, "crew", Vector3(0, 10, -28))
	_crew(d, "crew", Vector3(-20, -6, 40))
	_crew(d, "crew", Vector3(10, -8, -150))
	_crew(d, "crew", Vector3(10, 2, -20))
	return d


## Fluted shoes carry both bands on the tapered shell. The short
## outboard shoes end at the joint, the others hook over the rim.
## Keep all of this metal on the same detachable pod as its bell.
static func _jacket(bell: Dictionary, pod: int) -> void:
	for i in 10:
		var angle := (float(i) + 0.25 + 0.5 * (pod % 2)) * TAU / 10.0
		var at: Transform3D = bell.xf * Transform3D(Basis(Vector3.BACK, angle), Vector3.ZERO)
		var bridged := (i + pod) % 3 != 1
		var width := 2.58 if bridged else 4.12
		var profile := [_sec(161.2, width * 0.65, 1.05, 12.38), _sec(166, width, 2.42, 13.48),
			_sec(169, width, 2.31, 13.98), _sec(178, width, 1.66, 14.92)]
		if bridged:
			profile.append(_sec(186.4, 1.62, 1.34, 15.86))
			profile.append(_sec(188.7, 2.05, 1.32, 15.94))
		else:
			profile.append(_sec(180, width * 0.76, 0.7, 15.03))
		_skin(bell, profile, "cover_hull3" if bridged else "metal", 0.48)
		bell.skins[-1].xf = at
		if not bridged:
			_skin(bell, [_sec(169.2, 2.2, 0.61, 15.2), _sec(175.8, 2.2, 0.64, 15.59)], "dark", 0.0)
			bell.skins[-1].xf = at


## Six tapered fairings leave the central access plate down in shadow.
## The inner fasteners and the outside ties sit on different levels.
static func _stern_well(hub: Dictionary) -> void:
	_skin(hub, [_sec(159.6, 23.6, 23.6), _sec(160.6, 23.6, 23.6)], "dark")
	hub.skins[-1].round = 24
	_skin(hub, [_sec(160.2, 12.1, 12.1), _sec(161.6, 11.4, 11.4)], "metal")
	hub.skins[-1].round = 12
	_skin(hub, [_sec(161.4, 10, 10), _sec(162.3, 8.85, 8.85)], "cover_hull3")
	hub.skins[-1].round = 12
	for i in 6:
		var at := Transform3D(Basis(Vector3.BACK, i * TAU / 6.0), Vector3.ZERO)
		_skin(hub, [_sec(159.4, 12, 7.8, 11.62), _sec(162.8, 10.7, 7.14, 11.43),
			_sec(164.3 if i % 2 == 0 else 165.2, 7.46, 4.5, 11.0)], "cover_hull", 0.62)
		hub.skins[-1].xf = at
		_skin(hub, [_sec(159.7, 2.5, 6.8, 12), _sec(164.6, 1.8, 7.3, 12),
			_sec(165.4, 1.5, 5.1, 11.8)], "metal", 0.42)
		hub.skins[-1].xf = at.rotated(Vector3.BACK, PI / 6.0)
		_skin(hub, [_sec(160.52, 1.48, 1.2, 6.46), _sec(162.2, 1.26, 1.0, 6.46)],
			"cover_accent" if i % 3 == 0 else "metal", 0.8)
		hub.skins[-1].xf = at


## A service lock in the tower with paired sliding shutters below the
## projecting sill and lintel. All depths are measured from the port wall.
static func _dock(d: Dictionary, side: float) -> void:
	var n := Vector3(side, 0, 0)
	var b := Basis(n.cross(Vector3.BACK), n, Vector3.BACK)
	var xf := Transform3D(b, Vector3(side * 28, 0, -34))
	_box(d, xf * Vector3(0, 0.6, 0), Vector3(23, 1.8, 40), "dark", false, b)
	d.parts[-1].shutter_frame = xf
	for s: float in [-1, 1]:
		# The dark backing stays visible through the seal and behind the runners.
		_casting(d, xf * Vector3(0, 1.7, s * 8.9), Vector3(18.8, 0.9, 16.8), "hull2", b)
		_box(d, xf * Vector3(0, 2.19, s * 1.2), Vector3(18.8, 0.63, 1.48), "metal", false, b)
		for i in 3:
			_box(d, xf * Vector3(0, 2.17, s * (4 + i * 5)), Vector3(18, 0.44, 0.31), "metal", false, b)
		_casting(d, xf * Vector3(0, 2, s * 19.5), Vector3(25, 5.5, 4.5), "hull", b)
		_casting(d, xf * Vector3(0, 5, s * 19.5), Vector3(16, 1.1, 3.5), "accent", b)
		# Stepped rail fairings and short tangential locking teeth.
		_loft(d, [_sec(-22, 2.5, 2, 1, s * 11), _sec(-17, 4, 6, 2.6, s * 11.5),
			_sec(15, 4, 6, 2.6, s * 11.5), _sec(23, 2.5, 2, 1, s * 10)],
			"hull3", xf, {"collide": false, "chamfer": 0.56})
		for z: float in [-15, -8, 8, 15]:
			_casting(d, xf * Vector3(s * 10.5, 4, z), Vector3(4.8, 4.2, 1.5), "metal", b)
		_box(d, xf * Vector3(s * 9.6, 4.3, 0), Vector3(0.6, 0.48, 12), "windows", false, b)
		_chevrons(d, xf * Vector3(s * 11.6, 5.7, 0), n, Vector3.BACK, 11, 1.6, 10, "stripe")


## A braced dorsal communications deck, with a second heat exchanger
## under the tower. Both stand clear of the ship's angled shoulders.
static func _tower(d: Dictionary) -> void:
	for sign_y: float in [-1, 1]:
		var b := Basis(Vector3.RIGHT * sign_y, Vector3.UP * sign_y, Vector3.BACK)
		var xf := Transform3D(b, Vector3.ZERO)
		_loft(d, [_sec(-132, 12, 2, 28), _sec(-120, 21, 8, 31), _sec(-97, 22, 9, 31),
			_sec(-91, 16, 4, 30)], "hull", xf, {"collide": false, "chamfer": 0.45})
		_loft(d, [_sec(-124, 8, 1, 34), _sec(-116, 13, 4, 36), _sec(-101, 13, 4, 36),
			_sec(-96, 11, 2, 35)], "accent", xf, {"collide": false, "chamfer": 0.7})
		if sign_y > 0:
			_chart_house(d.parts[-1])
		_box(d, xf * Vector3(0, 29, -72), Vector3(20, 3, 38), "dark", false, b)
		_radiator(d, xf * Vector3(0, 30, -72), b.y, Vector3.BACK, 12, 2.8, 3.5, 18)
		for side: float in [-1, 1]:
			var foot := xf * Vector3(side * 10.5, 29, -95)
			_truss(d, foot, foot + Vector3.BACK * 52, b.y, 7.5, 1.4, 8, b.x)
			_strip(d, foot + b.y * 7.5, foot + b.y * 7.5 + Vector3.BACK * 52, b.y, 2.5, 3, "hull3")
			_casting(d, xf * Vector3(side * 10.5, 32, -43), Vector3(5, 9, 5), "metal", b)
	# Alternating pressure doors and projecting service hoods on each beam.
	for side: float in [-1, 1]:
		var n := Vector3(side, 0, 0)
		var b := Basis(n.cross(Vector3.BACK), n, Vector3.BACK)
		var xf := Transform3D(b, Vector3.ZERO)
		_box(d, xf * Vector3(0, 28.5, -75), Vector3(20, 2, 37), "dark", false, b)
		d.parts[-1].service_deck = xf
		for z: float in [-82, -66]:
			_casting(d, xf * Vector3(0, 30, z), Vector3(16, 2.3, 13), "hull2", b)
			_casting(d, xf * Vector3(0, 31.1, z), Vector3(11, 0.5, 9), "dark", b)
		for s: float in [-1, 1]:
			_loft(d, [_sec(-95, 4, 2, 29, s * 8), _sec(-91, 5, 6, 31, s * 9),
				_sec(-68, 5, 7, 31, s * 9), _sec(-57, 4, 3, 29, s * 9)], "hull",
				xf, {"chamfer": 0.58, "collide": false})
		_casting(d, xf * Vector3(0, 31, -75), Vector3(22, 5, 3), "metal", b)
		_casting(d, xf * Vector3(0, 33.6, -75), Vector3(16, 1, 2), "stripe", b)
	# Segmented tension blocks bridge the tower and armored collar.
	for i in 12:
		var rb := Basis(Vector3.BACK, (i + 0.5) * TAU / 12.0)
		_loft(d, [_sec(-19, 5, 2, 28), _sec(-12, 7, 6, 32), _sec(-4, 9, 5, 39),
			_sec(7, 9, 5, 39), _sec(15, 6, 4, 30)], "hull2", Transform3D(rb, Vector3.ZERO),
			{"collide": false, "chamfer": 0.4})
		_casting(d, rb * Vector3(0, 41.2, 1.5), Vector3(6, 1.3, 7.5), "hull", rb)
		# Vented access panels tucked between the massive ring shoes.
		var shoe: Dictionary = d.parts[-1]
		var panel := Transform3D(Basis(Vector3.BACK, i * TAU / 12.0), Vector3.ZERO)
		_skin(shoe, [_sec(1.3, 8.7, 1.8, 38.68), _sec(6.8, 8.7, 1.8, 38.68),
			_sec(8, 6, 1.6, 37.4)], "dark")
		shoe.skins[-1].xf = panel
		for j in 3:
			var z := 1.84 + 1.58 * j
			_skin(shoe, [_sec(z, 7.51, 0.43, 39.52), _sec(z + 1.04, 7.51, 0.37, 40.19)], "cover_hull2")
			shoe.skins[-1].xf = panel


## A staggered communications watch above the blue dorsal cowling.
## The lower band wraps past the front and under the projecting roof.
static func _chart_house(plate: Dictionary) -> void:
	_skin(plate, [_sec(-120, 5.2, 2, 35), _sec(-115, 15, 3.1, 38),
		_sec(-103, 14.6, 3, 38), _sec(-98, 7.3, 2, 35.4)], "hull2")
	_skin(plate, [_sec(-115, 12, 2.1, 40.15), _sec(-103, 12, 2.1, 40.15)], "dark")
	_skin(plate, [_sec(-115.1, 12.21, 1.04, 40.14), _sec(-104, 12.21, 1.04, 40.14)], "windows", 0)
	_skin(plate, [_sec(-116.6, 13, 1.12, 41.4), _sec(-114, 16, 2.2, 41.91),
		_sec(-105, 15, 2.6, 42.1), _sec(-101, 10, 4, 39.4)], "cover_hull3")
	_skin(plate, [_sec(-112, 6, 1.2, 42.74), _sec(-109, 9, 3, 44),
		_sec(-105, 9, 3.2, 44.09), _sec(-103, 5, 1.4, 42.5)], "cover_hull")
	for side: float in [-1, 1]:
		var x := side * 6.3
		for z: float in [-115, -110.8, -105]:
			_skin(plate, [_sec(z, 1.27, 2.5, 40.3, x), _sec(z + 0.51, 1.27, 2.5, 40.3, x)], "metal")
		var post := -108.2 if side < 0 else -105.8
		var tip := 54.6 if side < 0 else 49.2
		_skin(plate, [_sec(post - 1, 2.1, 3.7, 43.2, x), _sec(post, 2.1, 5.8, 44.68, x),
			_sec(post + 1.8, 1.8, 4.7, 44.2, x)], "cover_accent")
		_skin(plate, [_sec(post, 0.44, tip - 46, (tip + 46) / 2, x),
			_sec(post + 0.42, 0.44, tip - 46, (tip + 46) / 2, x)], "metal")
		_skin(plate, [_sec(post - 0.24, 1.31, 0.59, tip - 1.2, x),
			_sec(post + 0.71, 1.31, 0.59, tip - 1.2, x)], "cover_hull3")


## The inspection walks alternate between the two shoulders. Flared
## shells and radial ribs follow the taper of the supporting pod.
static func _cradle(d: Dictionary, rb: Basis, pod: int) -> void:
	var xf := Transform3D(rb, Vector3.ZERO)
	var shell := {"collide": false, "chamfer": 0.45}
	# Broad shoe at the leading edge of the outboard fairing.
	_loft(d, [_sec(62, 13, 5, 47), _sec(73, 28, 8, 57),
		_sec(86, 29, 7, 60), _sec(90, 24, 3, 61)], "hull3", xf, shell)
	_casting(d, xf * Vector3(0, 63, 82), Vector3(20, 2.5, 5.5), "accent", rb)
	# Keep the center of the deck clear for the outboard mounts.
	_loft(d, [_sec(82, 14, 4, 60), _sec(97, 18, 5, 62),
		_sec(146, 19, 4, 62.6), _sec(154, 12, 4, 58)], "hull2", xf, shell)
	d.parts[-1].pod_deck = xf
	_box(d, xf * Vector3(0, 64.5, 108), Vector3(18, 1.1, 3), "stripe", false, rb)
	for side: float in [-1, 1]:
		_loft(d, [_sec(74, 7, 16, 41, side * 16), _sec(84, 10, 24, 44, side * 17),
			_sec(113, 9, 24, 45, side * 18), _sec(127, 6, 18, 46, side * 20),
			_sec(145, 7, 22, 45, side * 18)], "hull", xf, shell)
		# Two sizes of insulated line, running in the reveal under the
		# deck edge. The narrower return drops back into the hull first.
		var rail: Dictionary = d.parts[-1]
		for line in 2:
			var diameter := 3.45 if line == 0 else 1.82
			var x := side * (17.87 + line * 2.39)
			var stop := 137.0 - 24.0 * line
			var y := 58.2 - line * 1.65
			_skin(rail, [_sec(80, diameter, diameter, 51, x), _sec(87, diameter, diameter, y, x),
				_sec(stop, diameter, diameter, y + 1.7, x), _sec(stop + 6, diameter, diameter, 54, x)],
				"metal" if line == 0 else "cover_hull2", 0.59)
		for z: float in [88, 92, 111, 134]:
			var h := 58.2 + (z - 87) * 0.034
			_skin(rail, [_sec(z, 5.2, 6.81, h - 1, side * 17.87),
				_sec(z + 1.24, 5.2, 6.81, h - 1, side * 17.87)], "stripe" if z == 92 else "cover_hull3")
		var seat := xf * Vector3(12 * side, 61, 90)
		_strip(d, seat, seat + Vector3(0, 0, 53) + rb.y * 2, rb.y, 2, 6, "dark")
		_loft(d, [_sec(88, 4, 3, 61, side * 12), _sec(96, 6, 5, 64, side * 12),
			_sec(138, 6, 5, 65, side * 12), _sec(149, 5, 4, 61, side * 12)], "hull3", xf, shell)
		if side == (-1 if pod % 2 else 1):
			var walk := xf.translated_local(Vector3(side * 11.82, 67.12, 122.8))
			walk = walk.rotated_local(Vector3.RIGHT, -atan(1.0 / 42.0))
			if side < 0:
				walk = walk.rotated_local(Vector3.UP, PI)
			d.parts[-1].inspection_walks = [{"xf": walk, "span": 22.8, "glazed": false}]
		else:
			_skin(d.parts[-1], [_sec(108, 4.1, 1.8, 66.2, 12 * side), _sec(112, 4.8, 4.45, 66.62, 12 * side),
				_sec(127, 4.8, 4.56, 67.04, 12 * side), _sec(134, 3.1, 1.48, 67.26, 12 * side)], "cover_hull2")
			_skin(d.parts[-1], [_sec(114, 1.26, 0.41, 68.9, 12 * side),
				_sec(128, 1.26, 0.61, 69.28, 12 * side)], "stripe")
		for z: float in [96, 107, 137]:
			_casting(d, xf * Vector3(12 * side, 64, z), Vector3(7, 8, 2), "stripe" if z == 107 else "metal", rb)
		_strip(d, xf * Vector3(21 * side, 44, 85), xf * Vector3(22 * side, 45, 142), rb.x * side, 2, 8, "hull2")
		_strip(d, xf * Vector3(22 * side, 44, 87), xf * Vector3(23 * side, 45, 114), rb.x * side, 1.2, 4, "accent")


## Pair of fairings around the open trusses that suspend each hammerhead
## slab. Their inboard ends seat against the tower without bridging its joint.
static func _hammerhead(d: Dictionary, side: float) -> void:
	for sy: float in [-1, 1]:
		var b := Basis(Vector3.RIGHT * sy, Vector3.UP * sy, Vector3.BACK)
		var seat := sy * side
		var xf := Transform3D(b, Vector3.ZERO)
		_loft(d, [_sec(-171, 8, 3, 33, 51 * seat), _sec(-160, 14, 7, 35, 50 * seat),
			_sec(-149, 11, 8, 34, 47 * seat), _sec(-141, 9, 6, 30, 43 * seat),
			_sec(-125, 6, 3, 20, 27 * seat)], "hull", xf, {"collide": false, "chamfer": 0.54})
		_strip(d, xf * Vector3(49 * seat, 38.5, -159), xf * Vector3(47 * seat, 38, -149),
			b.y, 1.2, 7, "accent")
		_strip(d, xf * Vector3(42 * seat, 29, -141), xf * Vector3(35 * seat, 14, -143),
			Vector3.BACK, 3, 2.5, "metal")
		_box(d, Vector3(59.6 * side, 16 * sy, -161), Vector3(2.4, 11, 20), "hull2")
		_box(d, Vector3(61 * side, 16 * sy, -161), Vector3(1.8, 7, 15), "hull")
		_box(d, Vector3(62 * side, 16 * sy, -162), Vector3(0.8, 2, 11), "accent")
