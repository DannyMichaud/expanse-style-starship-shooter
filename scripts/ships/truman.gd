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
	_loft(d, tower, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 60, "section": "tower"})
	_loft(d, collar, "hull3", Transform3D.IDENTITY, {"round": 24, "section": "tower"})
	_loft(d, mach, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4, "greeble": 60, "section": "aft"})
	_loft(d, block, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 30, "section": "aft"})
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
		_plate(d, slab, -168.0, -152.0, f, -0.8, 0.8, 0.6, "accent", 0.35)
		_plate(d, slab, -172.0, -148.0, "top", -0.8, 0.8, 0.6, "hull3", 0.35)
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
	for f in ["left", "right"]:
		_plate(d, tower, -128.0, -100.0, f, -0.4, 0.4, 0.8, "accent", ch)
		_hatch(d, hull_point(tower, -34.0, f, 0.0, ch, 0.3), FACE_NORMALS[f], 40.0, 22.0, 1.6)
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
		_loft(d, pod, "hull", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.3, "greeble": 10})
		var radial := Vector3(cos(a), sin(a), 0)
		var tang := Vector3(-sin(a), cos(a), 0)
		_strip(d, radial * 64.4 + Vector3(0, 0, 78), radial * 64.4 + Vector3(0, 0, 146), radial, 0.8, 26.0, "hull3")
		_strip(d, radial * 64.8 + Vector3(0, 0, 104), radial * 64.8 + Vector3(0, 0, 108), radial, 0.8, 30.0, "stripe")
		for sg in [-1.0, 1.0]:
			_strip(d, radial * 44 + tang * sg * 19.4 + Vector3(0, 0, 76), radial * 44 + tang * sg * 19.4 + Vector3(0, 0, 146), tang * sg,
				0.8, 30.0, "hull3")
		var np := radial * 37.0
		_bell(d, np, [[148, 15], [153, 15.5], [154.6, 12]], "hull2", Basis.IDENTITY, 18)
		_bell(d, np, [[155, 11], [162, 12.5], [172, 14], [184, 15.5], [188, 16]], "engine", Basis.IDENTITY, 20)
		for rz in [166.0, 176.0]:
			_ring(d, np, [[rz, 14.4], [rz + 2.5, 14.9]], "metal", Basis.IDENTITY, 20)
		_drive(d, np + Vector3(0, 0, 188), 13.0)
		_in_section(d, "")
		# Petal fin between this pod and the next
		var mid := Vector3(cos(a + PI / 6.0), sin(a + PI / 6.0), 0)
		_fin(d, mid * 50.0 + Vector3(0, 0, 138), mid + Vector3(0, 0, 0.35), 18.0, 34.0, 2.4, "hull3")
	_bell(d, Vector3.ZERO, [[156, 20], [160, 18]], "hull2", Basis.IDENTITY, 6)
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
