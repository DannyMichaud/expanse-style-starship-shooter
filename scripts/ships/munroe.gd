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
	_loft(d, blade, "hull3", Transform3D.IDENTITY, {"chamfer": 0.3, "section": "bow"})
	_loft(d, body, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 50, "section": "body"})
	_loft(d, chin, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 8, "section": "bow"})
	_loft(d, aft, "hull2", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 20, "section": "aft"})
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
