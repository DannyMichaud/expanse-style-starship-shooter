extends ShipDefs
## UNN Munroe-class light destroyer.


static func build() -> Dictionary:
	var d := _new_def("munroe", "Munroe-class Light Destroyer", FACTION_UNN, "escort", 200.0)
	d.description = "Workhorse of the UN Navy. Six torpedo tubes for full-arc coverage and a single keel-mounted railgun in the forward arc."
	d.names = ["UNN Arboghast", "UNN Seung Un", "UNN Ravi", "UNN Tempest", "UNN Magellan",
		"UNN Bolivar", "UNN Kenyatta", "UNN Mandela", "UNN Dauntless", "UNN Ashanti", "UNN Okonkwo"]
	d.merge({"max_g": 8.0, "ang_accel": 0.28, "max_ang_vel": 0.45, "rcs_g": 0.4, "armor": 55.0,
		"torpedoes": 24, "mass_t": 26000.0, "ecm": 0.75})
	# Slender hull: a blade prow whose deck runs out to a point, stepped in
	# plan, over a chin block carrying the keel gun; torpedo sponsons
	# amidships and a flared engine block aft.
	var ch := 0.3
	var prow := [
		_sec(-79, 10, 12, 4), _sec(-76, 13, 16, 3.5), _sec(-66, 13, 18, 3), _sec(-64, 19, 22, 3), _sec(-52, 19, 24, 3),
		_sec(-50, 24, 28, 2.5), _sec(-40, 24, 30, 2), _sec(-38, 28, 32, 2), _sec(-28, 28, 32, 2),
	]
	var blade := [_sec(-100, 0.8, 0.6, 17.1), _sec(-78, 2.4, 7.4, 13.9), _sec(-40, 2.4, 2.6, 17.6)]
	var body := [_sec(-30, 28, 30, 2), _sec(-26, 32, 34, 1), _sec(58, 32, 34, 1), _sec(62, 28, 30, 0)]
	var chin := [_sec(-80, 10, 8, -8), _sec(-76, 14, 12, -9), _sec(-40, 18, 14, -10), _sec(-33, 18, 14, -10)]
	var aft := [_sec(60, 28, 28), _sec(82, 28, 28), _sec(88, 36, 36), _sec(96, 34, 34)]
	_section(d, "bow", "Prow")
	_section(d, "body", "Main Body", "bow")
	_section(d, "aft", "Engine Block", "body")
	_loft(d, prow, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 20, "section": "bow"})
	_visor(d.parts[-1])
	_loft(d, blade, "hull3", Transform3D.IDENTITY, {"chamfer": 0.3, "section": "bow"})
	_loft(d, body, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 50, "section": "body"})
	_belly(d.parts[-1])
	_thermal_deck(d.parts[-1])
	_loft(d, chin, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 8, "section": "bow"})
	_loft(d, aft, "hull2", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 20, "section": "aft"})
	_stern_braces(d.parts[-1])
	# Livery: blue armor on the prow flanks, yellow bands between hull sections
	for f in ["left", "right"]:
		_plate(d, prow, -76.0, -40.0, f, -0.6, 0.8, 0.4, "accent", ch)
		_plate(d, body, -22.0, 54.0, f, 0.3, 0.9, 0.4, "hull3", ch)
		_plate(d, aft, 64.0, 80.0, f, -0.8, 0.8, 0.3, "accent", ch)
	for f in ["top", "bottom"]:
		_plate(d, body, -22.0, 54.0, f, -0.6, 0.6, 0.4, "hull3", ch)
	for z in [-34.0, 20.0, 58.0]:
		_band(d, body if z < 58.0 else aft, z, z + 2.0, "stripe", 0.7, ch)
	_band(d, aft, 84.0, 86.0, "stripe", 0.7, ch)
	for z in [-12.0, 4.0, 36.0]:
		_band(d, body, z, z + 1.2, "hull2", 0.5, ch)
	_text(d, "UNN", hull_point(body, 30.0, "left", 0.6, ch, 0.4), Vector3.LEFT, Vector3.UP, 5.0)
	_text(d, "UNN", hull_point(body, 30.0, "right", 0.6, ch, 0.4), Vector3.RIGHT, Vector3.UP, 5.0)
	_windows(d, prow, -70.0, -30.0, [0.5], 0.6, ch, 1)
	_windows(d, body, -24.0, 54.0, [0.55], 0.6, ch, 2)
	_strip(d, Vector3(0, 7.4, -79.3), Vector3(0, 2.0, -79.3), Vector3(0, 0, -1), 0.2, 7.0, "window")
	# Sensor masts off the stepped nose; dorsal fin aft
	for mx in [-4.0, -1.8, 1.8, 4.0]:
		_box(d, Vector3(mx, 4.0 + absf(mx), -86.0 + absf(mx)), Vector3(0.4, 0.4, 14.0 - absf(mx) * 2.0), "metal")
		_box(d, Vector3(mx, 4.0 + absf(mx), -84.0 + absf(mx)), Vector3(1.6, 0.25, 0.25), "metal")
	_loft(d, [_sec(64, 1.4, 12, 20), _sec(90, 1.4, 12, 20), _sec(96, 1.0, 4, 16)], "hull3", Transform3D.IDENTITY, {"chamfer": 0.0})
	# Torpedo sponsons, three tubes each
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		_section(d, "spon_" + f, ("Port" if side < 0 else "Starboard") + " Torpedo Sponson", "body")
		_in_section(d, "spon_" + f)
		var pod := [_sec(-10, 5, 9, -4, 17.5 * side), _sec(-6, 7, 12, -4, 18.5 * side), _sec(44, 7, 12, -4, 18.5 * side),
			_sec(50, 5, 8, -4, 17.5 * side)]
		_loft(d, pod, "hull2", Transform3D.IDENTITY, {"greeble": 8})
		_side_casings(d.parts[-1], side)
		_plate(d, pod, -4.0, 42.0, f, 0.35, 0.75, 0.25, "accent", 0.22)
		for y in [-0.5, -3.5, -6.5]:
			_box(d, Vector3(18.5 * side, y, -6.4), Vector3(2.6, 2.0, 0.4), "dark")
			_tube(d, Vector3(18.5 * side, y, -7.0))
		_light(d, Vector3(22.4 * side, -4.0, 46.0), "red" if side < 0 else "green", 0.8)
		_in_section(d, "")
	_rcs_ring(d, prow, [-56.0], 1.0, ["top", "left", "right"], ch)
	_rcs_ring(d, aft, [72.0], 1.2, ["top", "bottom", "left", "right"], ch)
	_bell(d, Vector3.ZERO, [[92, 12], [95, 12.5], [95.8, 9.0]], "hull3", Basis.IDENTITY, 18)
	_bell(d, Vector3.ZERO, [[96, 8], [100, 8.8], [104, 10.2], [108, 11.2]], "engine", Basis.IDENTITY, 20)
	_ring(d, Vector3.ZERO, [[102.0, 9.7], [103.2, 10.1]], "metal", Basis.IDENTITY, 20)
	_drive(d, Vector3(0, 0, 108.0), 9.5)
	# Keel railgun: barrel projects well ahead of the chin block
	_box(d, Vector3(0, -9.0, -89.0), Vector3(1.8, 1.8, 20.0), "metal")
	_box(d, Vector3(0, -9.0, -81.5), Vector3(3.4, 3.4, 3.0), "hull2")
	_railgun(d, "keel", Vector3(0, -9.0, -99.5), Vector3.FORWARD, RAIL_KEEL, Vector3(0, -9.0, -30.0), Vector3(3.4, 3.4, 100), 280.0)
	_light(d, hull_point(body, 40.0, "top", 0.0, ch, 0.6), "white", 0.8)
	# PDCs on short outrigger arms fore and aft, plus dorsal and ventral mounts
	for side in [-1.0, 1.0]:
		for z in [-20.0, 74.0]:
			var sec: Array = body if z < 60.0 else aft
			var p := hull_point(sec, z, "left" if side < 0 else "right", 0.3, ch, 0.0)
			_box(d, p + Vector3(side * 1.6, 0, 0), Vector3(3.2, 1.4, 2.0), "hull2", true)
			_pdc(d, p + Vector3(side * 3.4, 0, 0), Vector3(side, 0.3, 0))
	_pdc(d, hull_point(body, 12.0, "top", 0.0, ch, 0.4), Vector3.UP)
	_pdc(d, hull_point(body, 40.0, "bottom", 0.0, ch, 0.4), Vector3.DOWN)
	_module(d, "cic", "cic", "CIC", Vector3(0, 5.0, -52.0), Vector3(8.0, 8.0, 12.0), 260.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Quarters", Vector3(0, 2.0, -14.0), Vector3(20.0, 14.0, 18.0), 320.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 18.0), Vector3(18.0, 14.0, 14.0), 320.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 44.0), Vector3(10.0, 10.0, 10.0), 440.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0, 76.0), Vector3(12.0, 12.0, 12.0), 380.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 6.0, -64.0), Vector3(12.0, 8.0, 6.0), 130.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 72.0), Vector3(24.0, 16.0, 4.0), 130.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Array", Vector3(0, 7.0, -84.0), Vector3(10.0, 6.0, 12.0), 120.0, true, 10.0)
	_module(d, "magazine", "magazine", "Port Torpedo Magazine", Vector3(-18.5, -4.0, 18.0), Vector3(6.0, 8.0, 44.0), 180.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Magazine", Vector3(18.5, -4.0, 18.0), Vector3(6.0, 8.0, 44.0), 180.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 5.5, -50.0))
	_crew(d, "pilot", Vector3(1.5, 5.0, -56.0))
	_crew(d, "gunner", Vector3(-1.5, 5.0, -56.0))
	_crew(d, "engineer", Vector3(0, 1.0, 36.0))
	_crew(d, "engineer", Vector3(3.0, -2.0, 18.0))
	_crew(d, "crew", Vector3(-4.0, 1.0, -14.0))
	_crew(d, "crew", Vector3(4.0, 1.0, -12.0))
	_crew(d, "crew", Vector3(0, -3.0, 8.0))
	return d


## The visor fits under the blade. Break the continuous light into a
## central bridge and narrower side panes, with a lip to shade each row.
static func _visor(prow: Dictionary) -> void:
	_skin(prow, [_sec(-81.8, 8.3, 1.1, 7.84), _sec(-79, 11, 2.2, 8.22),
		_sec(-73, 11, 2, 9.04)], "hull3")
	_skin(prow, [_sec(-80.3, 8.1, 1.4, 4.66), _sec(-78, 10, 2, 4.58)], "hull2")
	for x: float in [-2.86, -1.19, 1.19, 2.86]:
		_skin(prow, [_sec(-79.81, 0.28, 5.64, 4.71, x), _sec(-78, 0.47, 5.71, 4.71, x)], "hull2", 0)
	for side: float in [-1, 1]:
		_skin(prow, [_sec(-75, 2.2, 1.8, 10.3, 3 * side), _sec(-65, 4, 3.5, 12, 4.4 * side),
			_sec(-49, 4.6, 3.7, 15.6, 6 * side), _sec(-38, 3.5, 2.8, 17, 7.7 * side)], "hull")
		_skin(prow, [_sec(-68, 1.1, 1.1, 13, 4 * side),
			_sec(-44, 1.75, 1.1, 17.48, 6.66 * side)], "metal")
		_skin(prow, [_sec(-78, 2.4, 3.4, -3.2, 5 * side), _sec(-64, 4.2, 6.4, -4, 7 * side),
			_sec(-54, 3.8, 6, -4.8, 7.8 * side),
			_sec(-48, 5.1, 7.7, -5, 12 * side), _sec(-36, 4.8, 8, -6, 14 * side),
			_sec(-29, 4, 5, -5, 12.8 * side)], "hull2")
		_raceway(prow, Vector3(14.5 * side, -5, -48), Vector3(16.28 * side, -6, -36),
			Vector3.RIGHT * side, 3.2, 1.26, "hull", "stripe")


## A personnel lock set into the forward belly. Offset the service
## trench to leave access to the ventral mount and its support plates.
static func _belly(body: Dictionary) -> void:
	_skin(body, [_sec(-29, 11, 3, -14), _sec(-22, 21, 6, -16.2),
		_sec(-5, 19, 8, -17), _sec(6, 11, 4, -16, 2)], "hull2", 0.61)
	_skin(body, [_sec(-23, 6, 2, -18.7, 2), _sec(-18, 10, 4, -19.6, 2),
		_sec(-5, 10, 4, -19.6, 2)], "hull3")
	_coupling(body, Vector3(2, -21.57, -12), Vector3.DOWN)
	body.inspection_walks = [{"xf": Transform3D(Basis(Vector3.BACK, PI), Vector3(-4, -16.48, 16)),
		"span": 31, "glazed": false}]
	_skin(body, [_sec(-2, 3, 3, -16, 7), _sec(12, 8, 9, -17.4, 6),
		_sec(28, 8, 8, -17.5, 6), _sec(50, 3, 4, -15.7, 7)], "hull")
	_skin(body, [_sec(7, 4, 2, -20, 6), _sec(14, 6, 3, -21, 6),
		_sec(27, 6, 3, -20.6, 6), _sec(35, 3, 2, -19, 6)], "accent")
	for i in 6:
		var z := 13.2 + 2.12 * i
		_skin(body, [_sec(z, 4, 0.82, -22, 6), _sec(z + 1.4, 4, 0.88, -23.64, 6)], "hull3")
	for s: float in [-1, 1]:
		var x := 11.7 * s
		_skin(body, [_sec(-24, 3, 4, -14, x), _sec(-6, 5, 5, -16, x),
			_sec(14, 4, 3.7, -15, x), _sec(35, 4, 5.1, -15.4, x),
			_sec(55, 2, 3, -14.5, x)], "hull2")
		_raceway(body, Vector3(x, -18.44, -6), Vector3(x, -16.71, 14),
			Vector3.DOWN, 3.3, 1.21, "hull3", "metal")


## A raised dorsal trunk leads aft from the prow to a pair of staggered
## heat exchangers. The outer lip projects over the supply pipes. Keep
## the center clear around the navigation light and dorsal mount.
static func _thermal_deck(body: Dictionary) -> void:
	for s: float in [-1, 1]:
		var x := 9.2 * s
		var start := 15.0 + 7 * s
		_skin(body, [_sec(-28, 5, 2, 17, x), _sec(-21, 7, 6, 19, x),
			_sec(-9, 6, 5, 19, x), _sec(8, 4.4, 3.4, 18, x)], "hull")
		_skin(body, [_sec(start - 5, 4, 3, 17, x), _sec(start + 4, 10, 8, 18, x),
			_sec(46, 11, 9, 18, x), _sec(60, 6, 4, 16, x)], "hull2", 0.65)
		_skin(body, [_sec(start + 6, 6, 2, 21.5, x), _sec(47, 6.6, 2, 22, x)], "dark")
		var line := x + 3.74 * s
		_skin(body, [_sec(start, 2.3, 4, 19, line), _sec(start + 9, 3.5, 9, 21, line),
			_sec(44, 3.5, 10, 21, line), _sec(53, 3, 5, 19, line)], "hull3")
		var count := 8 if s > 0 else 13
		for i in count:
			var z := 45.0 - i * 2.44
			_skin(body, [_sec(z - 1.5, 5.77, 1.18, 21.9, x - s),
				_sec(z, 6.2, 1.14, 24.6, x - s)], "metal", 0.27)
		_raceway(body, Vector3(line, 25.44, start + 9), Vector3(line, 25.94, 44),
			Vector3.UP, 2.08, 0.9, "accent")
	_skin(body, [_sec(-28, 7, 2, 17), _sec(-22, 11, 6, 20),
		_sec(-5, 11, 6, 20), _sec(4, 5, 3, 18)], "accent")
	_skin(body, [_sec(-20, 6, 1.7, 23), _sec(-10, 6, 1.7, 23)], "hull")
	body.escape_hatch = Transform3D(Basis.IDENTITY, Vector3(0, 23.88, -15))


## The outboard runners support two overlapping shields with a clear
## service slot between them. Each assembly belongs to the breakaway
## sponson. Its aft end stops short of the navigation lamp.
static func _side_casings(pod: Dictionary, s: float) -> void:
	var x := 23.0 * s
	var seam := 13.0 + 6 * s
	_skin(pod, [_sec(-8, 2, 6, -4, 19 * s), _sec(-3, 6, 11, -5, 21 * s),
		_sec(38, 6, 12, -5, 21 * s), _sec(43, 3, 8, -4, 20 * s)], "dark")
	_skin(pod, [_sec(-7, 2, 4, -4, 20 * s), _sec(1, 6, 11.7, -4.2, x),
		_sec(seam, 6.4, 10, -4, x), _sec(seam + 3, 4, 6, -6, x)], "hull3", 0.56)
	_skin(pod, [_sec(-3, 1.4, 5, -4, x + s), _sec(2, 2, 6, -4, x + 3 * s),
		_sec(seam, 2, 5, -4, x + 3 * s)], "accent")
	_skin(pod, [_sec(seam + 7, 3.1, 6, -6, x), _sec(seam + 9, 5, 13, -5, x),
		_sec(33, 6.67, 14, -5.7, x), _sec(42, 3.5, 6, -6, 21 * s)], "hull")
	_skin(pod, [_sec(seam + 10, 2.5, 9, -5, x + 2 * s),
		_sec(33, 2.5, 10, -6, x + 3 * s)], "hull2")
	for y: float in [-6.3, -3.86, -1.42]:
		_skin(pod, [_sec(seam - 1, 1.23, 1.23, y, x + 1.5 * s),
			_sec(seam + 10, 1.23, 1.23, y, x + 1.5 * s)], "metal")
	_skin(pod, [_sec(1, 3, 3, -9, 19 * s), _sec(15, 6, 6, -12, 20 * s),
		_sec(33, 7, 6, -12, 20 * s), _sec(46, 4, 3, -8, 18 * s)], "hull2")
	_raceway(pod, Vector3(20 * s, -14.97, 15), Vector3(20 * s, -14.97, 33),
		Vector3.DOWN, 3.7, 1.21, "hull3", "stripe")
	for z: float in [3, 31]:
		_skin(pod, [_sec(z, 7, 1.7, 1.71, 20 * s), _sec(z + 1.8, 7, 1.7, 1.71, 20 * s)], "metal")


## Paired braces leave a gap to either side of the stern fin. All
## returns end on the drive block, ahead of the nozzle.
static func _stern_braces(aft: Dictionary) -> void:
	for s: float in [-1, 1]:
		_skin(aft, [_sec(63, 4.6, 4.4, 12, 9 * s), _sec(76, 7, 7, 13, 9 * s),
			_sec(87, 6, 6, 17, 7 * s), _sec(95, 3.4, 4, 16, 6 * s)], "hull")
		_skin(aft, [_sec(74, 3, 3, 15.6, 9 * s), _sec(84, 3, 4, 20, 2 * s),
			_sec(88, 3, 5, 21, 1.67 * s)], "metal")
	_skin(aft, [_sec(78, 1.3, 3, 24), _sec(83, 4, 5, 24),
		_sec(91, 2.5, 3, 24), _sec(95, 1.5, 2, 18)], "accent")
