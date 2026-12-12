extends ShipDefs
## Laconian Imperial Navy Pulsar-class destroyer: an MCRN frigate design built
## half again as large in the Laconian yards, then seeded with protomolecule
## growths: a grown sheath round its twin keel guns, blisters fused over the
## drive housing and blue veins creeping through the plating.


static func build() -> Dictionary:
	var d := _new_def("pulsar", "Pulsar-class Destroyer", FACTION_LACONIA, "escort", 145.0)
	d.description = "Laconian fast destroyer on an enlarged MCRN frigate frame. Protomolecule growths through its plating knit armor and structure back together under fire; twin hypervelocity keel railguns sleeved in grown coils and precision PDCs."
	d.names = ["LIN Gathering Storm", "LIN Silent Needle", "LIN Pale Lance", "LIN Ghost Spire", "LIN Iron Verdict", "LIN Cold Star"]
	d.merge({"max_g": 11.0, "ang_accel": 0.48, "max_ang_vel": 0.65, "rcs_g": 0.65, "armor": 72.0,
		"torpedoes": 16, "mass_t": 14500.0, "ecm": 0.85, "hull_regen": 1.0})
	# MCRN "house" hull: ridged roof out along a blade prow, octagonal drive
	# housing aft.
	var ch := 0.15
	var hc := 0.4
	var body := [_sec(-76, 9, 8, -1.5), _sec(-63, 18, 15, -1.0), _sec(-40, 24, 21, -0.5), _sec(22, 24, 21, -0.5)]
	var roof := [_sec(-74, 7, 4, 0.5), _sec(-40, 24, 13, 9.5), _sec(22, 24, 13, 9.5)]
	var hous := [_sec(20, 24, 26, 1.5), _sec(33, 34, 34, 1.5), _sec(56, 34, 34, 1.5), _sec(60, 30, 30, 1.5)]
	_section(d, "prow", "Fore Hull")
	_section(d, "core", "Drive Housing", "prow", 1.8)
	_loft(d, body, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 24, "section": "prow"})
	_loft(d, roof, "hull", Transform3D.IDENTITY, {"chamfer": 1.0, "section": "prow"})
	_loft(d, hous, "hull", Transform3D.IDENTITY, {"chamfer": hc, "greeble": 20, "section": "core"})

	_in_section(d, "prow")
	for side: float in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var fu := "top_" + f
		var fl := "bottom_" + f
		# Livery: imperial blue on the roof edges and keel chamfers.
		_plate(d, roof, -70.0, -42.0, fu, -0.75, 0.75, 0.4, "hull3", 1.0)
		_plate(d, roof, -73.0, 20.0, fu, 0.8, 0.98, 0.45, "stripe", 1.0)
		_plate(d, body, -74.0, 20.0, fl, -0.9, 0.9, 0.4, "hull2", ch)
		_plate(d, body, -36.0, 18.0, f, -0.8, 0.45, 0.35, "hull2", ch)
		_plate(d, body, -62.0, -40.0, f, -0.7, 0.7, 0.4, "hull3", ch)
		_windows(d, body, -60.0, 16.0, [0.62], 0.5, ch, int(side + 2.0))
		_text(d, "LIN", hull_point(body, -30.0, f, -0.1, ch, 0.4), Vector3(side, 0, 0), Vector3.UP, 3.2)
		_text(d, "17", hull_point(body, 6.0, f, -0.35, ch, 0.4), Vector3(side, 0, 0), Vector3.UP, 2.6)
		# Launcher boxes on the upper flanks.
		var bx := [_sec(-34, 6, 7, 10.5, 13.2 * side), _sec(-10, 6, 7, 10.5, 13.2 * side)]
		_loft(d, bx, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4})
		_plate(d, bx, -33.0, -11.0, "top", -0.9, 0.9, 0.3, "hull3", 0.4)
		for ty: float in [9.0, 12.0]:
			_box(d, Vector3(13.2 * side, ty, -34.2), Vector3(3.6, 2.4, 0.5), "dark")
			_tube(d, Vector3(13.2 * side, ty, -35.0))
		# Protomolecule veins working forward through the plating.
		_vein(d, body, -58.0, 18.0, f, -0.2, 0.25, ch, 0.35, 2.5, side)
		_vein(d, roof, -40.0, 18.0, fu, 0.2, 0.3, 1.0, 0.3, 1.5, side * 2.0)
		_light(d, Vector3(17.6 * side, 1.0, 50.0), "red" if side < 0 else "green", 0.8)
	# Twin keel railguns in a grown sheath under the chin: the growth swallows
	# the old MCRN gun fairing and wraps each barrel in lit coils.
	var sheath := _smooth([_sec(-80, 3.0, 2.4, -4.2), _sec(-74, 13.0, 5.0, -4.4), _sec(-50, 15.0, 6.6, -4.6),
		_sec(-30, 11.0, 5.0, -4.2), _sec(-18, 2.0, 1.5, -3.6)], 4)
	_loft(d, sheath, "alien", Transform3D.IDENTITY, {"round": 18, "collide": false})
	for sx: float in [-1.0, 1.0]:
		var bp := Vector3(sx * 3.6, -3.0, 0.0)
		_bell(d, bp, [[-84.0, 0.7], [-74.0, 0.9]], "metal", Basis.IDENTITY, 10)
		for z: float in [-82.0, -79.0]:
			_ring(d, bp, [[z, 1.05], [z + 1.0, 1.05]], "glow", Basis.IDENTITY, 10)
		_railgun(d, "keel", Vector3(sx * 3.6, -3.0, -84.0), Vector3.FORWARD, RAIL_LACONIAN_LIGHT,
			Vector3(sx * 3.6, -3.0, -50.0), Vector3(3.0, 3.0, 44.0), 210.0)
	_vein(d, body, -72.0, -20.0, "bottom", 0.0, 0.3, ch, 0.4, 1.0)
	_band(d, body, -76.0, -75.0, "stripe", 0.3, ch)
	_hatch(d, hull_point(body, 0.0, "bottom", 0.0, ch, 0.1), Vector3.DOWN, 5.0, 3.6, 0.4)
	# Top-centre launcher hump, doors in its front face.
	var hump := [_sec(-6, 9, 6, 18.5), _sec(14, 9, 6, 18.5)]
	_loft(d, hump, "hull2", Transform3D.IDENTITY, {"chamfer": 0.35})
	_plate(d, hump, -5.0, 13.0, "top", -0.8, 0.8, 0.3, "hull3", 0.35)
	for tx: float in [-2.2, 2.2]:
		_box(d, Vector3(tx, 18.5, -6.2), Vector3(2.8, 3.0, 0.5), "dark")
		_tube(d, Vector3(tx, 18.5, -7.0))
	_box(d, Vector3(0, 13.0, -48.0), Vector3(2.0, 2.4, 2.4), "hull2")
	_pdc(d, Vector3(0, 14.4, -48.0), Vector3.UP)
	_box(d, Vector3(0, -10.4, -12.0), Vector3(2.0, 2.4, 2.4), "hull2")
	_pdc(d, Vector3(0, -11.8, -12.0), Vector3.DOWN)

	_in_section(d, "core")
	_band(d, hous, 30.0, 31.5, "stripe", 0.4, hc)
	_band(d, hous, 56.0, 57.5, "hull3", 0.4, hc)
	for side: float in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		_plate(d, hous, 34.0, 55.0, "top_" + f, -0.9, 0.9, 0.4, "hull2", hc)
		_plate(d, hous, 34.0, 55.0, f, -0.8, 0.8, 0.4, "hull3", hc)
		# Growths fused over the housing's joints and flanks.
		_growth(d, hous, 24.0, 52.0, f, -0.6, 0.3, 2.0, hc)
		_growth(d, hous, 30.0, 58.0, "bottom_" + f, -0.8, 0.6, 1.6, hc)
		_vein(d, hous, 26.0, 56.0, "top_" + f, 0.0, 0.5, hc, 0.4, 1.2, side)
		var fl := "bottom_" + f
		var n: Vector3 = FACE_NORMALS[fl]
		var p := hull_point(hous, 48.0, fl, 0.0, hc, 0.0)
		_box(d, p + n * 1.0, Vector3(2.4, 2.0, 3.0), "hull2", false, Basis(Vector3.BACK, atan2(-n.x, n.y)))
		_pdc(d, p + n * 2.2, n)
	_growth(d, hous, 22.0, 46.0, "top", -0.5, 0.5, 2.4, hc)
	_pdc(d, hull_point(hous, 50.0, "top", 0.0, hc, 0.4), Vector3.UP)
	_mast(d, hull_point(hous, 38.0, "top", 0.4, hc), 6.0, 0.3)
	_rcs_ring(d, body, [-60.0], 0.9, ["left", "right", "bottom"], ch)
	_rcs_ring(d, hous, [44.0], 1.1, ["top", "bottom", "left", "right"], hc)
	_light(d, Vector3(0, 19.0, 52.0), "white", 0.8)
	# One big drive filling the housing's aft face.
	_bell(d, Vector3(0, 1.5, 0), [[57.0, 14.6], [59.5, 15.0], [61.0, 11.8]], "hull2", Basis.IDENTITY, 18)
	_bell(d, Vector3(0, 1.5, 0), [[60.0, 9.2], [63.0, 10.6], [67.0, 12.2], [71.0, 13.2]], "engine", Basis.IDENTITY, 22)
	_ring(d, Vector3(0, 1.5, 0), [[64.0, 11.2], [65.0, 11.6]], "metal", Basis.IDENTITY, 22)
	_drive(d, Vector3(0, 1.5, 71.0), 11.5)
	_in_section(d, "")

	_module(d, "cic", "cic", "Imperial CIC", Vector3(0, 2.0, -36.0), Vector3(9.0, 7.0, 14.0), 260.0, false, 25.0)
	_module(d, "quarters", "compartment", "Crew Deck", Vector3(0, -1.0, -12.0), Vector3(14.0, 10.0, 18.0), 300.0, false, 15.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 1.5, 28.0), Vector3(12.0, 12.0, 14.0), 380.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 1.5, 47.0), Vector3(16.0, 16.0, 14.0), 420.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -60.0), Vector3(10.0, 8.0, 8.0), 150.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 1.5, 44.0), Vector3(28.0, 28.0, 6.0), 150.0, true, 15.0)
	_module(d, "sensors", "sensors", "Prow Sensors", Vector3(0, 0.0, -70.0), Vector3(6.0, 5.0, 8.0), 160.0, true, 10.0)
	_module(d, "magazine", "magazine", "Torpedo Bay", Vector3(0, 6.0, -20.0), Vector3(16.0, 8.0, 16.0), 240.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2.5, -34.0))
	_crew(d, "pilot", Vector3(2.0, 2.0, -39.0))
	_crew(d, "gunner", Vector3(-2.0, 2.0, -38.0))
	_crew(d, "engineer", Vector3(0, 1.5, 26.0))
	_crew(d, "engineer", Vector3(2.5, -1.0, 44.0))
	_crew(d, "crew", Vector3(-2.0, -1.0, -12.0))
	_crew(d, "crew", Vector3(2.0, -1.0, -6.0))
	_cheeks(d, body, roof)
	return d


## Keep the window band and lettering visible above the swept lower
## fairings. Stop at the joint so the rails depart with the prow.
static func _cheeks(d: Dictionary, body: Array, roof: Array) -> void:
	_in_section(d, "prow")
	for side: float in [-1.0, 1.0]:
		var face := "left" if side < 0.0 else "right"
		var out := Vector3.RIGHT * side
		var rail := [
			_sec(-56, 1.3, 1.2, -5.9, 9.0 * side),
			_sec(-39, 3.1, 3.6, -7.7, 12.1 * side),
			_sec(-25, 4.5, 5.2, -8.0, 13.15 * side),
			_sec(-3, 4.5, 5.2, -8.0, 13.15 * side),
			_sec(13, 3.0, 3.6, -8.1, 12.45 * side),
			_sec(21, 1.8, 1.4, -7.7, 11.85 * side)]
		_loft(d, rail, "hull3", Transform3D.IDENTITY, {"chamfer": 0.42, "collide": false})
		_plate(d, rail, -43.0, 11.0, "bottom_" + face, -0.75, 0.65, 0.16, "stripe", 0.42)
		_plate(d, rail, -35.0, -24.5, face, -0.86, 0.86, 0.24, "hull2", 0.42)
		_plate(d, rail, -4.0, 15.0, face, -0.82, 0.84, 0.24, "hull2", 0.42)
		var inset := Vector3(15.47 * side, -8.0, -14.2)
		_box(d, inset, Vector3(0.25, 2.8, 19.4), "dark")
		_radiator(d, inset, out, Vector3.BACK, 14, 1.19, 0.76, 2.45)
		for y: float in [-1.56, 1.56]:
			_box(d, inset + Vector3(0.24 * side, y, 0), Vector3(0.98, 0.34, 20.4), "metal")
		# Long shell folds bridge the change in section at the shoulders.
		_growth(d, body, -56.0, -32.0, face, 0.08, 0.5, 1.18, 0.15)
		_growth(d, roof, -13.0, 21.8, "top_" + face, -0.62, 0.03, 1.95, 1.0)
		_vein(d, roof, -32.0, 20.0, "top_" + face, -0.57, 0.12, 1.0, 0.2, 0.8, side)
		_loft(d, [_sec(-10.1, 4.3, 5.6, 10.5, 13.2 * side), _sec(-4.0, 2.65, 3.65, 9.3, 12.9 * side),
				_sec(12.0, 2.65, 3.65, 9.3, 12.9 * side), _sec(19.0, 1.6, 1.8, 8.6, 11.7 * side)],
				"hull3", Transform3D.IDENTITY, {"chamfer": 0.5, "collide": false})
		_box(d, Vector3(14.25 * side, 9.3, 4), Vector3(0.25, 2.8, 16.6), "dark")
		_radiator(d, Vector3(14.31 * side, 9.3, 4), out, Vector3.BACK, 13, 1.08, 0.96, 2.5)
	_in_section(d, "")
