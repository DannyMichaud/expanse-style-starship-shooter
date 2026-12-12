extends ShipDefs
## MCRN Scirocco-class assault cruiser.


static func build() -> Dictionary:
	var d := _new_def("scirocco", "Scirocco-class Assault Cruiser", FACTION_MCRN, "escort", 200.0)
	d.description = "Martian high-speed troop carrier and mainstay cruiser: ten missile launchers, a dorsal light railgun turret and a dozen PDCs around a boxy armored hull, pushed by four Epstein drives."
	d.names = ["MCRN Scirocco", "MCRN Hammurabi", "MCRN Valkyrie", "MCRN Xuesen", "MCRN Aryabhata", "MCRN Atacama"]
	d.merge({"max_g": 7.0, "ang_accel": 0.18, "max_ang_vel": 0.32, "rcs_g": 0.3, "armor": 75.0,
		"torpedoes": 30, "mass_t": 60000.0, "ecm": 0.8})
	# Boxy troop-carrier hull: a raised dorsal spine running out to a chisel
	# prow, the chamfered main body over a ventral dropship bay, a wider aft
	# shoulder block and four drive pods set in a diamond.
	var ch := 0.35
	var body := [_sec(-88, 52, 28), _sec(-83, 62, 36), _sec(16, 62, 36)]
	var spine := [_sec(-100, 12, 4, 17), _sec(-92, 22, 15, 20.5), _sec(-85, 28, 24, 23), _sec(56, 32, 26, 22)]
	var bay := [_sec(-52, 16, 10, -21), _sec(-48, 22, 15, -24), _sec(14, 22, 15, -24)]
	var sh := [_sec(12, 58, 44, -3), _sec(18, 68, 56, -3), _sec(48, 68, 56, -3), _sec(56, 60, 48, -2)]
	var shc := 0.5
	_section(d, "fore", "Main Body")
	_section(d, "aft", "Shoulder Block", "fore")
	_loft(d, body, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 30, "section": "fore"})
	_chines(d.parts[-1])
	_loft(d, spine, "hull", Transform3D.IDENTITY, {"chamfer": 0.6, "greeble": 14, "section": "fore"})
	_upper_decks(d.parts[-1])
	_loft(d, bay, "hull2", Transform3D.IDENTITY, {"chamfer": 0.5, "section": "fore"})
	# A narrow ramp joins the keel to the forward end of the hangar.
	_skin(d.parts[-1], [_sec(-61, 8, 3, -17.5), _sec(-48, 16, 11, -22), _sec(-39, 15, 5, -30),
		_sec(-35, 10, 3, -30)], "hull3", 0.69)
	_loft(d, sh, "hull", Transform3D.IDENTITY, {"chamfer": shc, "greeble": 24, "section": "aft"})
	_shoulder_folds(d.parts[-1])
	# Livery: orange rails along the flank creases and the prow, grey spine deck
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var fu := "top_" + f
		var fl := "bottom_" + f
		_plate(d, body, -82.0, 14.0, f, -0.3, -0.14, 0.3, "accent", ch)
		_plate(d, body, -82.0, 14.0, fl, -0.95, -0.7, 0.3, "accent", ch)
		_plate(d, body, -82.0, -48.0, fu, -0.9, 0.9, 0.3, "hull2", ch)
		_plate(d, spine, -99.0, 54.0, fu, -0.95, -0.55, 0.3, "accent", 0.6)
		_plate(d, spine, -84.0, 54.0, f, -0.9, 0.9, 0.3, "hull2", 0.6)
		var wall := Vector3(side, 0, -2.0 / 141.0).normalized()
		_coupling(d.parts[-1], hull_point(spine, -61, f, 0.0, 0.6, 0.2), wall)
		# Independent service runs rise from the roots of the upper spine.
		var n: Vector3 = FACE_NORMALS[fu]
		_raceway(d.parts[-1], hull_point(spine, -83, fu, 0.27, 0.6), hull_point(spine, -28, fu, 0.27, 0.6),
			n, 6.8, 2.45, "hull2", "metal")
		_raceway(d.parts[-1], hull_point(spine, -26, fu, 0.27, 0.6), hull_point(spine, 9, fu, 0.27, 0.6),
			n, 6.8, 2.85, "hull3", "accent")
		_plate(d, sh, 19.0, 47.0, f, -0.85, 0.85, 0.4, "hull2", shc)
		_plate(d, sh, 19.0, 47.0, fl, -0.9, -0.6, 0.4, "accent", shc)
		_text(d, "SCIROCCO", hull_point(body, -60.0, fu, 0.0, ch, 0.25), FACE_NORMALS[fu], Vector3.UP, 3.6)
		_text(d, "32", hull_point(spine, -76.0, f, 0.2, 0.6, 0.3), Vector3(side, 0, 0), Vector3.UP, 4.0)
		_text(d, "32", hull_point(sh, 40.0, f, 0.4, shc, 0.4), Vector3(side, 0, 0), Vector3.UP, 5.0)
		_pod_gallery(d, side)
		# Crew-deck ports on the upper flank
		for i in 4:
			var wz := -30.0 + i * 10.0
			_plate(d, body, wz, wz + 3.0, fu, 0.2, 0.55, 0.35, "dark", ch)
			d.parts[-1]["port"] = hull_point(body, wz + 1.5, fu, 0.375, ch, 0.25)
	_plate(d, spine, -84.0, 54.0, "top", -0.7, 0.7, 0.3, "hull3", 0.6)
	_plate(d, spine, -99.0, -86.0, "top", -0.9, 0.9, 0.3, "hull3", 0.6)
	_band(d, body, -83.0, -81.0, "accent", 0.5, ch)
	_band(d, sh, 18.0, 20.0, "accent", 0.6, shc)
	var letters := "MCRN"
	for i in letters.length():
		_text(d, letters[i], hull_point(spine, -44.0 + i * 8.0, "top", 0.0, 0.6, 0.35), Vector3.UP, Vector3.FORWARD, 6.0)
	# Bow: six small launchers in a recessed slot under the prow, sensor masts
	_box(d, Vector3(0, 7.0, -88.2), Vector3(34.0, 5.0, 0.6), "dark")
	for i in 6:
		var tx := -12.5 + i * 5.0
		_box(d, Vector3(tx, 7.0, -88.6), Vector3(3.6, 3.6, 0.4), "hull2")
		_tube(d, Vector3(tx, 7.0, -89.2))
	_box(d, Vector3(-18.0, -9.0, -94.0), Vector3(0.5, 0.5, 12.0), "metal")
	_box(d, Vector3(-18.0, -9.0, -96.0), Vector3(3.0, 0.3, 0.3), "metal")
	_mast(d, hull_point(spine, 40.0, "top", 0.4, 0.6), 8.0, 0.35)
	# Shoulder missile pods on the flank decks ahead of the shoulder block
	for side in [-1.0, 1.0]:
		var pod := [_sec(0, 8, 8, 20, 26 * side), _sec(2, 11, 11, 20, 26 * side), _sec(14, 11, 11, 20, 26 * side)]
		_loft(d, pod, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4})
		for tx in [-2.6, 2.6]:
			var tp := Vector3(26.0 * side + tx, 20.0, -0.3)
			_bell(d, tp, [[0.0, 2.0], [0.4, 2.0]], "dark", Basis.IDENTITY, 8)
			_tube(d, tp + Vector3(0, 0, -0.8))
	# Ventral dropship bay: three Chariot dropships in lit cradles
	for i in 3:
		var dz := -24.0 + i * 12.5
		for side in [-1.0, 1.0]:
			_box(d, Vector3(11.1 * side, -25.0, dz), Vector3(0.6, 10.0, 10.5), "dark")
			_box(d, Vector3(11.3 * side, -20.6, dz), Vector3(0.4, 0.5, 9.5), "window")
		var ds := [_sec(dz - 6.0, 3.0, 1.6, -32.6), _sec(dz - 3.5, 7.0, 3.2, -33.2), _sec(dz + 4.5, 8.0, 3.6, -33.2),
			_sec(dz + 5.2, 6.0, 2.6, -33.0)]
		_loft(d, ds, "hull3", Transform3D.IDENTITY, {"chamfer": 0.45, "collide": false})
		_box(d, Vector3(0, -34.2, dz + 1.0), Vector3(8.4, 0.3, 1.2), "accent")
	_plate(d, bay, -46.0, 12.0, "bottom", -0.8, 0.8, 0.3, "hull2", 0.5)
	_plate(d, bay, -47.0, -34.0, "left", -0.9, 0.9, 0.3, "hull3", 0.5)
	_plate(d, bay, -47.0, -34.0, "right", -0.9, 0.9, 0.3, "hull3", 0.5)
	# Drive cluster: four pods in a diamond around a hub, each with a big bell
	var hub_c := Vector3(0, 4.0, 0)
	_loft(d, [_sec(54, 22, 22, 4), _sec(90, 22, 22, 4)], "hull2", Transform3D.IDENTITY, {"chamfer": 0.4, "section": "aft"})
	_ring(d, hub_c, [[90.2, 5.0], [90.4, 5.4]], "accent", Basis.IDENTITY, 12)
	for i in 3:
		var a0 := PI * 0.5 + i * TAU / 3.0
		var a1 := a0 + TAU / 3.0
		_strip(d, hub_c + Vector3(cos(a0) * 3.6, sin(a0) * 3.6, 90.3), hub_c + Vector3(cos(a1) * 3.6, sin(a1) * 3.6, 90.3),
			Vector3.BACK, 0.2, 0.5, "accent")
	var pod_off := [Vector3(0, 20.5, 0), Vector3(0, -20.5, 0), Vector3(-21.0, 0, 0), Vector3(21.0, 0, 0)]
	for pi in pod_off.size():
		var c: Vector3 = hub_c + pod_off[pi]
		_section(d, "pod%d" % pi, "Drive Pod %d" % (pi + 1), "aft")
		_in_section(d, "pod%d" % pi)
		var pod := [_sec(56, 16, 16, c.y, c.x), _sec(60, 20, 20, c.y, c.x), _sec(90, 20, 20, c.y, c.x), _sec(93, 18, 18, c.y, c.x)]
		_loft(d, pod, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 6})
		_band(d, pod, 74.0, 76.0, "accent", 0.4, 0.3)
		_bell(d, c, [[92.5, 8.4], [94.0, 8.6], [94.8, 6.0]], "hull2", Basis.IDENTITY, 16)
		_bell(d, c, [[94.0, 4.6], [96.0, 5.4], [98.0, 6.4], [100.0, 7.2]], "engine", Basis.IDENTITY, 18)
		_ring(d, c, [[97.0, 6.0], [97.8, 6.3]], "metal", Basis.IDENTITY, 18)
		_drive(d, c + Vector3(0, 0, 100.0), 6.5)
		_in_section(d, "")
	# Rail turret on a sponson off the shoulder's dorsal-starboard corner
	var rn := Vector3(0.7071, 0.7071, 0)
	var rp := hull_corner(sh, 34.0, 1.0, 1.0, shc, 0.0)
	_box(d, rp + rn * 2.0, Vector3(10.0, 9.0, 18.0), "hull2", true, Basis(Vector3.BACK, -PI * 0.25))
	_railgun(d, "turret", rp + rn * 6.5, rn, RAIL_LIGHT, rp + rn * 3.5, Vector3(10, 6, 18), 320.0)
	_rcs_ring(d, body, [-76.0], 1.4, ["left", "right", "bottom"], ch)
	_rcs_ring(d, sh, [40.0], 1.6, ["left", "right", "bottom"], shc)
	_light(d, Vector3(-34.4, 0, 30.0), "red", 1.0)
	_light(d, Vector3(34.4, 0, 30.0), "green", 1.0)
	_light(d, hull_point(spine, 50.0, "top", 0.0, 0.6, 0.6), "white", 1.0)
	# PDCs: bow chamfer pairs, fore and aft ventral mounts, one behind each
	# shoulder and one on the outer face of every drive pod
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		_pdc(d, hull_point(body, -78.0, "top_" + f, 0.2, ch, 0.4), FACE_NORMALS["top_" + f])
		_pdc(d, hull_point(body, -70.0, "bottom_" + f, 0.0, ch, 0.4), FACE_NORMALS["bottom_" + f])
		_pdc(d, Vector3(32.4 * side, 4.0, 52.0), Vector3(side * 0.89, 0, 0.45))
	_pdc(d, hull_point(body, -72.0, "bottom", 0.0, ch, 0.4), Vector3.DOWN)
	_pdc(d, hull_point(sh, 40.0, "bottom", 0.0, shc, 0.4), Vector3.DOWN)
	_pdc(d, hub_c + Vector3(0, 30.9, 80.0), Vector3.UP)
	_pdc(d, hub_c + Vector3(0, -30.9, 80.0), Vector3.DOWN)
	_pdc(d, hub_c + Vector3(-31.4, 0, 80.0), Vector3.LEFT)
	_pdc(d, hub_c + Vector3(31.4, 0, 80.0), Vector3.RIGHT)
	# Modules
	_module(d, "cic", "cic", "CIC", Vector3(0, 22.0, -62.0), Vector3(10.0, 8.0, 14.0), 340.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Decks", Vector3(0, 6.0, -44.0), Vector3(40.0, 16.0, 30.0), 420.0, false, 15.0)
	_module(d, "barracks", "compartment", "Marine Barracks", Vector3(0, 0, -10.0), Vector3(44.0, 20.0, 30.0), 420.0, false, 15.0)
	_module(d, "hangar", "compartment", "Dropship Bay", Vector3(0, -24.0, -18.0), Vector3(18.0, 12.0, 60.0), 360.0, false, 5.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 26.0), Vector3(40.0, 26.0, 14.0), 420.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 2.0, 42.0), Vector3(16.0, 16.0, 12.0), 580.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 4.0, 74.0), Vector3(40.0, 40.0, 30.0), 520.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -78.0), Vector3(40.0, 20.0, 6.0), 170.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, -3.0, 40.0), Vector3(60.0, 50.0, 4.0), 170.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Array", Vector3(0, 30.0, -82.0), Vector3(12.0, 6.0, 10.0), 160.0, true, 10.0)
	_module(d, "magazine", "magazine", "Bow Missile Magazine", Vector3(0, 6.0, -74.0), Vector3(32.0, 8.0, 14.0), 240.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Shoulder Missile Magazine", Vector3(0, 14.0, 10.0), Vector3(50.0, 8.0, 10.0), 240.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 22.0, -60.0))
	_crew(d, "pilot", Vector3(2.0, 21.0, -66.0))
	_crew(d, "gunner", Vector3(-2.0, 21.0, -66.0))
	_crew(d, "engineer", Vector3(0, 2.0, 42.0))
	_crew(d, "engineer", Vector3(6.0, -2.0, 26.0))
	_crew(d, "engineer", Vector3(-4.0, 4.0, 72.0))
	_crew(d, "crew", Vector3(-8.0, 4.0, -44.0))
	_crew(d, "crew", Vector3(8.0, 2.0, -12.0))
	_crew(d, "crew", Vector3(0, -24.0, -20.0))
	_crew(d, "crew", Vector3(-20.0, 8.0, 30.0))
	return d


## The underbody flares in two stages. The forward chine wraps round
## the shoulder while the deeper return disappears into the hangar sill.
static func _chines(body: Dictionary) -> void:
	for s: float in [-1, 1]:
		_skin(body, [_sec(-80, 3, 2, -14, s * 26), _sec(-74, 5, 6, -13.8, s * 27.5),
			_sec(-59, 8, 9, -15.5, s * 29.3), _sec(-44, 10, 10, -16.4, s * 29.5),
			_sec(-32, 9, 7, -16.4, s * 27.5), _sec(-26, 6, 2, -16, s * 24)], "hull2", 0.71)
		_skin(body, [_sec(-64, 1, 0.8, -14.2, s * 31.4), _sec(-58, 1.6, 2.4, -15, s * 33),
			_sec(-46, 1.6, 2.4, -16, s * 34.1), _sec(-37, 1, 1.3, -16, s * 32.3)], "accent")
		_skin(body, [_sec(-39, 6, 3, -17, s * 24), _sec(-27, 12, 8, -19, s * 24),
			_sec(-5, 10, 9, -20.5, s * 19), _sec(10, 6, 4, -18, s * 14)], "hull3", 0.66)


## An offset relay spine rises above the bridge, separated from the
## paired aft load arches by the painted, open section of the upper deck.
static func _upper_decks(spine: Dictionary) -> void:
	_skin(spine, [_sec(-91, 6, 3, 28), _sec(-80, 12, 6, 34), _sec(-65, 15, 9, 36),
		_sec(-58, 14, 8, 36), _sec(-51, 10, 3, 34.5)], "hull2", 0.67)
	_skin(spine, [_sec(-79, 3.4, 1.3, 36.6, -1.4), _sec(-67, 6.6, 4, 39.6, -1.7),
		_sec(-59, 5, 4, 40.2, -1.7), _sec(-55, 3, 2, 38.1, -1.7)], "hull3")
	for s: float in [-1, 1]:
		_skin(spine, [_sec(-82, 2, 1, 34.8, 4.4 * s), _sec(-69, 2.8, 2.3, 38.4, 6.6 * s),
			_sec(-60, 2.8, 2.1, 38.6, 6.6 * s), _sec(-55, 2, 1, 36.6, 5.5 * s)], "metal", 0.72)
		# The sloped buttresses carry the tall spine down to the crew
		# deck. Leave a visible channel between them for the service run.
		_skin(spine, [_sec(-52, 1.8, 1.8, 18.4, 14.6 * s), _sec(-41, 9, 6.7, 20.8, 17.8 * s),
			_sec(-33, 8.5, 7.1, 21.2, 17.4 * s), _sec(-18, 4, 4.4, 19.4, 16.8 * s),
			_sec(-15, 1.9, 2.4, 18.8, 15 * s)], "hull2", 0.67)
		_skin(spine, [_sec(-41, 0.8, 1.1, 20.9, 22.2 * s), _sec(-33, 1.1, 1.9, 21.35, 21.6 * s),
			_sec(-19, 0.67, 0.92, 19.58, 18.9 * s)], "metal", 0.64)
		_skin(spine, [_sec(-9, 4, 3, 33, 8 * s), _sec(3, 7, 5, 35.5, 8.2 * s),
			_sec(16, 7, 5, 39.5, 7.4 * s), _sec(25, 6, 6, 40, 6.5 * s),
			_sec(34, 5, 6, 35, 8 * s), _sec(45, 4, 2, 33, 9 * s)], "hull3", 0.71)
		_skin(spine, [_sec(8, 3.4, 2.7, 34, 7 * s), _sec(16, 5.6, 8, 36, 7.3 * s),
			_sec(23, 5.3, 8.3, 36.7, 7.5 * s), _sec(28, 3, 3, 34.8, 7.6 * s)], "hull2")
		_skin(spine, [_sec(15, 3, 1.6, 41.4, 7.5 * s), _sec(21, 4, 1.9, 42.3, 6.8 * s),
			_sec(28, 2, 1.4, 40.6, 7 * s)], "accent", 0.63)


## Three independent two-place berths. The weather doors slide under the
## upper sill, exposing the inner pressure collars at different stations.
static func _pod_gallery(d: Dictionary, s: float) -> void:
	const Y := 2.925
	var n := Vector3(s, 0, 0)
	var frame := axes(Vector3.UP, n)
	_loft(d, [_sec(-45, 0.9, 5, Y, 31 * s), _sec(-42, 1.5, 10, Y, 31 * s),
		_sec(10, 1.5, 10, Y, 31 * s), _sec(13, 0.9, 6, Y, 31 * s)], "dark",
		Transform3D.IDENTITY, {"collide": false, "section": "fore"})
	var bed: Dictionary = d.parts[-1]
	# Lead in from the bow with staggered armor and a narrow cover
	# over the service line that passes beneath the rack.
	_skin(bed, [_sec(-73, 0.83, 1.86, 1, s * 31), _sec(-67, 2.64, 5.16, 1.36, s * 31.82),
		_sec(-52, 3.62, 5.37, 1.2, s * 32.27), _sec(-45, 2.12, 4.3, 0.88, s * 32.14)], "hull", 0.68)
	_raceway(bed, Vector3(33.06 * s, 1.59, -68), Vector3(33.88 * s, 1.35, -48), n, 1.8, 0.61, "hull2")
	# Deep upper lintel and a thinner, continuous lower track. Roll
	# both into the cheek of the hull at the forward end.
	_skin(bed, [_sec(-62, 1, 1, 6, s * 31), _sec(-48, 4.1, 3.2, 6.6, s * 32.4),
		_sec(-40, 5.2, 3, 7.4, s * 33.1), _sec(7, 4.5, 2.6, 7.3, s * 32.9),
		_sec(14, 2.2, 2, 6.7, s * 31.6)], "hull2", 0.67)
	_skin(bed, [_sec(-54, 0.8, 1.2, -1, s * 31.2), _sec(-42, 4.3, 1.9, -1.6, s * 32.9),
		_sec(8, 4.1, 2, -1.5, s * 32.8), _sec(14, 2.1, 1, -0.9, s * 32)], "hull3")
	_raceway(bed, Vector3(s * 34.94, -1.54, -41), Vector3(s * 34.8, -1.48, 8), n, 1.1, 0.47, "metal", "hull2")
	for k in 4:
		var z := -43.6 + k * 18.4
		_skin(bed, [_sec(z - 1.4, 1, 7.8, Y, s * 32), _sec(z - 0.55, 4.5, 11, Y, s * 33),
			_sec(z + 0.55, 4.5, 11, Y, s * 33), _sec(z + 1.4, 1, 7.8, Y, s * 32)], "hull2", 0.71)
		_skin(bed, [_sec(z - 0.34, 0.54, 5, Y, s * 35.17),
			_sec(z + 0.34, 0.54, 5, Y, s * 35.17)], "metal")
	for i in 6:
		var z := -39.0 + i * 9.2
		var p := Vector3(31 * s, Y, z)
		if i == 2 or i == (3 if s < 0 else 5):
			if i != 2:
				# One shutter is half stowed beneath the projecting lintel.
				_skin(bed, [_sec(z - 3.91, 1.2, 1.8, 5.51, s * 33.48), _sec(z - 3.14, 1.78, 3.1, 5.36, s * 33.93),
					_sec(z + 3.15, 1.78, 3.1, 5.36, s * 33.93), _sec(z + 3.91, 1.2, 1.8, 5.51, s * 33.48)], "hull3", 0.65)
				_skin(bed, [_sec(z - 3.09, 0.38, 0.41, 4.4, s * 34.7),
					_sec(z + 3.09, 0.38, 0.41, 4.4, s * 34.7)], "accent")
			_ring(d, p, [[0.67, 3.34], [1.86, 3.25], [2.08, 2.93], [2.02, 2.52], [0.66, 2.14]], "metal", frame, 12)
			# A recessed disc and paired catches sit behind the rolled rim.
			var collar: Dictionary = d.parts[-1]
			_skin(collar, [_sec(0.69, 3.66, 3.66), _sec(1.02, 3.28, 3.28)], "hull2", 0.63)
			for edge: float in [-1, 1]:
				_skin(collar, [_sec(1.44, 1.5, 1.25, edge * 3), _sec(2.38, 0.94, 0.83, edge * 2.92)], "accent")
		else:
			_loft(d, [_sec(z - 4, 1.3, 5.3, Y, s * 32.4), _sec(z - 3.1, 2.52, 7.25, Y, s * 32.85),
				_sec(z + 3.15, 2.52, 7.25, Y, s * 32.85), _sec(z + 4, 1.6, 6.4, Y, s * 32.5)],
				"hull" if i < 2 else "hull3", Transform3D.IDENTITY, {"collide": false, "section": "fore", "chamfer": 0.74})
			var latch := z + (-1.6 if i % 2 else 1.6)
			_skin(d.parts[-1], [_sec(latch - 0.93, 0.32, 1.2, Y - 1.47, s * 34.1),
				_sec(latch + 0.93, 0.32, 1.2, Y - 1.47, s * 34.1)], "dark")
			_skin(d.parts[-1], [_sec(latch - 0.52, 0.32, 0.36, Y - 1.47, s * 34.29),
				_sec(latch + 0.52, 0.32, 0.36, Y - 1.47, s * 34.29)], "metal")


## Wrapped skirt under the numbered panel, with a row of angled ribs
## tying the outer ledge to the bulkhead beneath it.
static func _shoulder_folds(shoulder: Dictionary) -> void:
	for s: float in [-1, 1]:
		_skin(shoulder, [_sec(15, 1.3, 3.2, -13.7, s * 31.04), _sec(22, 6.71, 9.2, -15.38, s * 34.18),
			_sec(26, 6.23, 8.41, -15.24, s * 34.7), _sec(29, 2.24, 4.58, -14.64, s * 33.9)], "hull2", 0.73)
		_skin(shoulder, [_sec(25, 1.71, 1.8, -14.15, s * 34.53), _sec(29, 2.84, 3.08, -14.37, s * 34.93),
			_sec(43, 2.71, 5.27, -14.49, s * 34.61), _sec(49, 1.4, 3.11, -13.3, s * 33.54)], "dark")
		_skin(shoulder, [_sec(21, 2.2, 2.1, -11.66, s * 36.31), _sec(29, 3.28, 3.46, -11.26, s * 36.54),
			_sec(45, 3.15, 3.61, -10.53, s * 36.87), _sec(52.5, 3.32, 2.1, -10.1, s * 31.96)], "hull")
		for i in 6:
			var z := 28.35 + i * 3.02
			_skin(shoulder, [_sec(z, 0.94, 4.22, -14.16, s * 35.61),
				_sec(z + 1.03, 1.25, 3.84, -13.4, s * 36.45)], "hull3")
		_skin(shoulder, [_sec(24, 1.36, 3.23, -17.3, s * 35.9), _sec(31, 3.56, 4.31, -17.08, s * 35.04),
			_sec(44, 4.38, 4.84, -17.31, s * 34.4), _sec(51.9, 1.91, 2.74, -14.91, s * 31.41)], "hull2")
