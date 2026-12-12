extends ShipDefs
## Jovian Free Syndicate Borealis-class Siege Monitor — colossal triple-keel armored dreadnought.


static func build() -> Dictionary:
	var d := _new_def("borealis", "Borealis-class Siege Monitor", FACTION_JOVIAN, "capital", 430.0)
	d.description = "Converted orbital ore-foundry dreadnought armored in 175 mm of slag-tungsten composite. Its trident bow conceals an immense spinal siege mass-driver backed by three heavy turrets and massive broadside armor."
	d.names = ["JFS Borealis", "JFS Titan Foundry", "JFS Ganymede Iron"]
	d.merge({"max_g": 4.4, "ang_accel": 0.048, "max_ang_vel": 0.11, "rcs_g": 0.16, "armor": 175.0,
		"torpedoes": 40, "mass_t": 310000.0, "ecm": 0.65})
	# Heavy central siege spine + twin massive armored flank sponsons forming a brutal trident!
	var spine := [
		_sec(-210.0, 44.0, 48.0), _sec(-185.0, 62.0, 64.0), _sec(40.0, 72.0, 74.0),
		_sec(165.0, 86.0, 84.0), _sec(200.0, 76.0, 74.0),
	]
	_section(d, "spine", "Siege Spine Citadel")
	_section(d, "port_sponson", "Port Bastion Hull", "spine", 2.8)
	_section(d, "stbd_sponson", "Starboard Bastion Hull", "spine", 2.8)
	_section(d, "stern", "Foundry Drive Block", "spine", 2.6)
	_in_section(d, "spine")
	_loft(d, spine.slice(0, 4), "hull", Transform3D.IDENTITY, {"chamfer": 0.14, "greeble": 62})
	_keel_works(d.parts[-1])
	# Armour: overlapping belts down the flanks, deck and belly slabs.
	for f in ["left", "right"]:
		_plate(d, spine, -180.0, -100.0, f, -0.75, 0.75, 2.4, "hull3", 0.14)
		_plate(d, spine, -95.0, 10.0, f, -0.8, 0.6, 2.0, "hull2", 0.14)
		_plate(d, spine, 15.0, 120.0, f, -0.75, 0.75, 2.4, "hull3", 0.14)
		_windows(d, spine, -170.0, 150.0, [0.5, 0.2, -0.2], 1.2, 0.14, 3 if f == "left" else 4)
	_plate(d, spine, -190.0, -110.0, "top", -0.75, 0.75, 1.6, "hull2", 0.14)
	_plate(d, spine, -100.0, 30.0, "top", -0.55, 0.55, 1.4, "hull3", 0.14)
	_plate(d, spine, -150.0, 60.0, "bottom", -0.7, 0.7, 1.6, "hull2", 0.14)
	for z: float in [-140.0, 40.0]:
		_band(d, spine, z, z + 2.0, "accent", 1.2, 0.14)
	_band(d, spine, -60.0, -54.0, "stripe", 1.2, 0.14)
	for sx: float in [-1.0, 1.0]:
		var f := "left" if sx < 0 else "right"
		_text(d, "JFS", hull_point(spine, -150.0, f, 0.35, 0.14, 2.6), Vector3(sx, 0, 0), Vector3.UP, 9.0)
		_text(d, "BOREALIS", hull_point(spine, 60.0, f, 0.55, 0.14, 2.6), Vector3(sx, 0, 0), Vector3.UP, 6.0)
	# Command tower amidships, radiators aft.
	var tw := _tier(d, spine, [[-110.0, 20.0, 1.0], [-104.0, 30.0, 12.0], [-80.0, 32.0, 13.0], [-74.0, 22.0, 2.0]], 1.0, "hull",
		{"chamfer": 0.25})
	_tier(d, tw, [[-106.0, 18.0, 0.5], [-102.0, 22.0, 6.0], [-90.0, 22.0, 6.0], [-86.0, 16.0, 0.5]], 1.0, "hull2", {"chamfer": 0.3})
	_strip(d, Vector3(-11.0, 47.5, -104.3), Vector3(11.0, 47.5, -104.3), Vector3(0, 0.3, -1), 0.4, 1.6, "window")
	for sx: float in [-1.0, 1.0]:
		_radiator(d, hull_point(spine, 135.0, "top", sx * 0.5, 0.14, 0.0), Vector3.UP, Vector3.BACK, 12, 4.0, 9.0, 16.0)
	# Siege-driver muzzle: a heavy collar block with stacked coil rings.
	_bell(d, Vector3(0, 0, -214.0), [[-12.0, 8.5], [14.0, 10.5]], "metal", Basis.IDENTITY, 12)
	for k in 4:
		_ring(d, Vector3(0, 0, -220.0), [[-8.0 + k * 5.0, 11.2], [-6.0 + k * 5.0, 11.2]], "hull2", Basis.IDENTITY, 12)
	_chevrons(d, Vector3(0, -17.0, -210.2), Vector3.FORWARD, Vector3.RIGHT, 30.0, 4.0, 9)
	# Twin colossal flanking bastion hulls
	for side: float in [-1.0, 1.0]:
		_in_section(d, "port_sponson" if side < 0 else "stbd_sponson")
		var sp := [
			_sec(-175.0, 26.0, 44.0, 0.0, side * 66.0),
			_sec(-150.0, 38.0, 62.0, 0.0, side * 68.0),
			_sec(120.0, 42.0, 66.0, 0.0, side * 70.0),
			_sec(150.0, 32.0, 52.0, 0.0, side * 66.0),
		]
		_loft(d, sp, "hull2", Transform3D.IDENTITY, {"chamfer": 0.16, "greeble": 36})
		_bastion_foot(d.parts[-1], side)
		var outer := "left" if side < 0 else "right"
		# Stepped bow ram and layered bastion armour.
		var ram := [_sec(-182.0, 20.0, 34.0, 0.0, side * 66.0), _sec(-178.0, 32.0, 54.0, 0.0, side * 67.0),
			_sec(-160.0, 40.4, 64.4, 0.0, side * 68.0), _sec(-150.0, 40.4, 64.4, 0.0, side * 68.0)]
		_loft(d, ram, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "collide": true})
		_chevrons(d, Vector3(side * 66.0, -13.0, -182.15), Vector3.FORWARD, Vector3.RIGHT, 18.0, 3.6, 7)
		_plate(d, sp, -140.0, -40.0, outer, -0.8, 0.8, 2.2, "hull", 0.16)
		_loading_bay(d.parts[-1])
		_plate(d, sp, -35.0, 60.0, outer, -0.75, 0.55, 2.0, "hull3", 0.16)
		var belt: Dictionary = d.parts[-1]
		_skin(belt, [_sec(-32, 6, 3, 89, -side * 22), _sec(-19, 12, 7, 91, -side * 23),
			_sec(14, 12, 7, 91, -side * 23), _sec(25, 6, 4, 90, -side * 22)], "hull")
		belt.inspection_walks = [{"xf": belt.xf.translated_local(Vector3(-side * 23, 94.5, -2)),
			"span": 32, "glazed": false}]
		_plate(d, sp, 65.0, 130.0, outer, -0.8, 0.8, 2.2, "hull", 0.16)
		_plate(d, sp, -140.0, 100.0, "top", -0.6, 0.6, 1.4, "hull", 0.16)
		_foundry(d.parts[-1], side)
		_band(d, sp, -120.0, -117.0, "stripe", 1.0, 0.16)
		_band(d, sp, 135.0, 137.0, "accent", 1.0, 0.16)
		_windows(d, sp, -130.0, 120.0, [0.45, 0.1, -0.3], 1.1, 0.16, 5 + int(side))
		_text(d, "21" if side < 0 else "12", hull_point(sp, 95.0, outer, 0.3, 0.16, 2.4), Vector3(side, 0, 0), Vector3.UP, 10.0)
		for tz: float in [-110.0, -10.0, 90.0]:
			_truss(d, Vector3(side * 34.0, 14.0, tz), Vector3(side * 52.0, 14.0, tz), Vector3(0, 0, 1), 10.0, 2.0, 8.0)
			_truss(d, Vector3(side * 34.0, -14.0, tz), Vector3(side * 52.0, -14.0, tz), Vector3(0, 0, 1), 10.0, 2.0, 8.0)
		# Forward torpedo batteries in each bastion bow
		for ty: float in [-14.0, 0.0, 14.0]:
			_box(d, Vector3(side * 66.0, ty, -178.2), Vector3(6.0, 6.0, 1.0), "dark")
			_tube(d, Vector3(side * 66.0, ty, -179.0))
		# Sponson drive bell
		var sdp := Vector3(side * 68.0, 0.0, 0.0)
		_bell(d, sdp, [[148.0, 15.0], [160.0, 18.0], [174.0, 21.0]], "engine", Basis.IDENTITY, 18)
		_drive(d, sdp + Vector3(0, 0, 174.0), 18.0)
		_light(d, Vector3(side * 90.0, 24.0, -150.0), "red" if side < 0 else "green", 2.4)
	# Main stern 4-bell foundry drive bank
	_in_section(d, "stern")
	_loft(d, spine.slice(3), "hull", Transform3D.IDENTITY, {"chamfer": 0.14, "greeble": 8})
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var dp := Vector3(sx * 24.0, sy * 24.0, 0.0)
			_bell(d, dp, [[196.0, 14.0], [208.0, 17.0], [220.0, 20.0]], "engine", Basis.IDENTITY, 18)
			_bell(d, dp, [[192.0, 15.0], [197.0, 16.0], [198.0, 13.5]], "hull2", Basis.IDENTITY, 18)
			_ring(d, dp, [[210.0, 17.8], [211.5, 18.1]], "metal", Basis.IDENTITY, 18)
			_drive(d, dp + Vector3(0, 0, 220.0), 17.5)
	_in_section(d, "")
	# Weapons: 1 colossal Spinal Siege Mass-Driver + 3 heavy turrets!
	_railgun(d, "keel", Vector3(0.0, 0.0, -228.0), Vector3.FORWARD, RAIL_SIEGE_DRIVER,
		Vector3(0.0, 0.0, -135.0), Vector3(20.0, 20.0, 140.0), 720.0)
	_railgun(d, "turret", Vector3(0, 39.0, -65.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 43.0, -65.0), Vector3(22, 12, 36), 520.0)
	_railgun(d, "turret", Vector3(0, 41.0, 55.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 45.0, 55.0), Vector3(22, 12, 36), 520.0)
	_railgun(d, "turret", Vector3(0, -39.0, 0.0), Vector3.DOWN, RAIL_HEAVY, Vector3(0, -43.0, 0.0), Vector3(22, 12, 36), 520.0)
	# 18 rugged PDCs
	for side: float in [-1.0, 1.0]:
		for z: float in [-140.0, -55.0, 30.0, 110.0]:
			_pdc(d, Vector3(side * 91.0, 16.0, z), Vector3(side, 0.3, 0.0))
			_pdc(d, Vector3(side * 91.0, -16.0, z), Vector3(side, -0.3, 0.0))
	_pdc(d, Vector3(0, 39.0, -145.0), Vector3.UP)
	_pdc(d, Vector3(0, -39.0, -145.0), Vector3.DOWN)
	_light(d, Vector3(0, 44.0, 150.0), "white", 2.4)
	# Modules & crew
	_module(d, "cic", "cic", "Foundry Command Citadel", Vector3(0, 8.0, -30.0), Vector3(28, 22, 34), 860.0, false, 30.0)
	_module(d, "quarters", "compartment", "Port Bastion Decks", Vector3(-68.0, 0.0, -30.0), Vector3(28, 36, 70), 950.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Stbd Bastion Decks", Vector3(68.0, 0.0, -30.0), Vector3(28, 36, 70), 950.0, false, 15.0)
	_module(d, "engineering", "compartment", "Smelter Core", Vector3(0, 0.0, 80.0), Vector3(48, 48, 44), 1050.0, false, 25.0)
	_module(d, "reactor", "reactor", "Industrial He-3 Core", Vector3(0, 0.0, 140.0), Vector3(44, 44, 42), 1350.0, false, 65.0)
	_module(d, "drive", "drive", "Foundry Drive Bank", Vector3(0, 0.0, 185.0), Vector3(56, 56, 32), 1300.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Bow Thrusters", Vector3(0, 0.0, -185.0), Vector3(44, 44, 20), 450.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Stern Thrusters", Vector3(0, 0.0, 195.0), Vector3(72, 72, 18), 450.0, true, 15.0)
	_module(d, "sensors", "sensors", "Siege Targeting Mast", Vector3(0, 36.0, -160.0), Vector3(24, 10, 26), 360.0, true, 10.0)
	_module(d, "magazine", "magazine", "Port Torpedo Silo", Vector3(-68.0, 0.0, -125.0), Vector3(24, 30, 48), 760.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Silo", Vector3(68.0, 0.0, -125.0), Vector3(24, 30, 48), 760.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 10.0, -28.0))
	_crew(d, "pilot", Vector3(5.0, 8.0, -36.0))
	_crew(d, "gunner", Vector3(-5.0, 8.0, -34.0))
	_crew(d, "gunner", Vector3(-8.0, 4.0, -22.0))
	_crew(d, "engineer", Vector3(0, 10.0, 138.0))
	_crew(d, "engineer", Vector3(10.0, -8.0, 80.0))
	_crew(d, "engineer", Vector3(-10.0, 6.0, 175.0))
	_crew(d, "crew", Vector3(-68.0, 4.0, -30.0))
	_crew(d, "crew", Vector3(68.0, -4.0, -30.0))
	_crew(d, "crew", Vector3(0, -10.0, 20.0))
	_crew(d, "crew", Vector3(-68.0, -6.0, -120.0))
	_crew(d, "crew", Vector3(68.0, 6.0, -120.0))
	return d


## Both leaves carry a crew door within the cargo opening. The heavy
## outboard runners project beyond the seal with a ramp at either end.
static func _loading_bay(plate: Dictionary) -> void:
	plate.shutter_frame = plate.xf.translated_local(Vector3(0, 90.3, -91))
	_skin(plate, [_sec(-110, 22, 3.4, 90.68), _sec(-72, 22, 3.4, 90.68)], "dark")
	for signum: float in [-1, 1]:
		var x := signum * 11.8
		_skin(plate, [_sec(-125, 3.2, 2, 89.4, x), _sec(-107, 6.4, 10, 94, x),
			_sec(-76, 6.4, 10, 94, x), _sec(-64, 4.5, 2, 90.3, x)], "hull2")
		_raceway(plate, plate.xf * Vector3(x, 99, -107), plate.xf * Vector3(x, 99, -76),
			plate.xf.basis.y, 3.4, 1.27, "hull3", "accent")
		var z := -91 + signum * 19.2
		_skin(plate, [_sec(z - 1.9, 33, 7.5, 93.4), _sec(z + 1.9, 33, 7.5, 93.4)], "hull3")
		_skin(plate, [_sec(z - 1.1, 21, 1.4, 97.5), _sec(z + 1.1, 21, 1.4, 97.5)], "accent")


## The ore-handling bridges stayed on the two outer hulls after conversion.
## Leave daylight through the girders above the hatch covers. Each hoist is
## parked at a different point on its rails and leaves with its own hull.
static func _foundry(plate: Dictionary, side: float) -> void:
	var x := 69.0 * side
	var hoist := -71.0 if side > 0 else -28.0
	_skin(plate, [_sec(-137, 21, 1.6, 32, x), _sec(-123, 32, 4.3, 32.8, x),
		_sec(34, 33, 4.8, 33.8, x), _sec(47, 29, 2, 33, x)], "dark")
	for hatch: Vector2 in [Vector2(-117, -75), Vector2(-72, -46), Vector2(-43, 11), Vector2(14, 34)]:
		var a := hatch.x
		var b := hatch.y
		_skin(plate, [_sec(a, 17, 2, 35.4, x), _sec(a + 3, 21, 4.5, 36.7, x),
			_sec(b - 2, 21, 4.5, 36.7, x), _sec(b, 18, 2, 35.4, x)], "hull")
		_skin(plate, [_sec(a + 2, 0.64, 1, 38.64, x), _sec(b - 2, 0.64, 1, 38.64, x)], "metal")
	for edge: float in [-1, 1]:
		var track := x + edge * 13.77
		_skin(plate, [_sec(-142, 6, 3, 31, track), _sec(-126, 8, 9, 35, track),
			_sec(-111, 7, 8, 35, track), _sec(33, 6, 6.5, 35, track),
			_sec(58, 9, 8, 36, track)], "hull3")
		_skin(plate, [_sec(-131, 4, 2, 35, track), _sec(-115, 5, 4, 46, track),
			_sec(35, 5, 4, 46, track), _sec(49, 4, 3, 36, track)], "cover_hull2")
		_skin(plate, [_sec(-115, 2.56, 0.94, 48.24, track),
			_sec(35, 2.56, 0.94, 48.24, track)], "metal")
		var lip := track + edge * 2.52
		_skin(plate, [_sec(-115, 0.7, 0.47, 45, lip), _sec(35, 0.7, 0.47, 45, lip)], "metal")
		for i in 15:
			var z := -115.0 + i * 10
			var offset := -3.8 if i % 2 == 0 else 3.8
			_skin(plate, [_sec(z, 1.64, 1.65, 41.82 + offset, track),
				_sec(z + 10, 1.64, 1.65, 41.82 - offset, track)], "metal", 0)
			if i % 2 == 1:
				_skin(plate, [_sec(z - 0.42, 1.12, 4, 45.85, lip),
					_sec(z + 0.42, 1.12, 4, 45.85, lip)], "cover_hull")
		# End stops and the carriage shoes pinch the running surface.
		for z: float in [-115, 35, hoist - 6, hoist + 6]:
			_skin(plate, [_sec(z - 2, 6.7, 5.8, 47.5, track),
				_sec(z + 2, 6.7, 5.8, 47.5, track)], "stripe")
		_skin(plate, [_sec(hoist - 9, 4.3, 3, 49, track), _sec(hoist - 4, 7, 7, 50, track),
			_sec(hoist + 8, 5.4, 6.1, 49, track)], "hull3")
	_skin(plate, [_sec(hoist - 5, 30, 4.4, 50.2, x), _sec(hoist + 5, 30, 4.4, 50.2, x)], "hull2")
	_skin(plate, [_sec(hoist - 4, 14, 9, 52, x), _sec(hoist - 1, 17, 11, 52, x),
		_sec(hoist + 7, 15, 11, 52, x), _sec(hoist + 10, 11, 6, 50, x)], "accent")
	# Outboard glazed cab with a projecting sunshade.
	var cab := x + 11 * side
	_skin(plate, [_sec(hoist - 4, 7, 4, 54.4, cab), _sec(hoist + 5, 7, 4, 54.4, cab)], "dark")
	for i in 4:
		var z := hoist - 3.79 + 1.57 * i
		_skin(plate, [_sec(z, 0.38, 0.79, 54.93, cab + side * 3.41),
			_sec(z + 1.16, 0.38, 0.79, 54.93, cab + side * 3.41)], "window", 0)
	_skin(plate, [_sec(hoist - 5, 8.4, 1.4, 56.61, cab),
		_sec(hoist + 5, 8.4, 2.2, 56.87, cab)], "cover_hull3")
	_foundry_tanks(plate, x)


## A matched pair of jacketed pressure vessels under the rear manifold.
## Their ends taper into smaller service lines inside the common saddle.
static func _foundry_tanks(plate: Dictionary, x: float) -> void:
	_skin(plate, [_sec(42, 28, 6, 34, x), _sec(61, 38, 10, 36, x),
		_sec(108, 36, 9, 36, x), _sec(128, 23, 4, 32, x)], "hull2")
	for edge: float in [-1, 1]:
		var cx := x + edge * 8.39
		var end := 105.0 if edge < 0 else 96.0
		_skin(plate, [_sec(48, 6, 6, 36, cx), _sec(53, 6, 6, 44, cx),
			_sec(58, 12.8, 12.8, 44, cx), _sec(65, 14, 14, 44, cx),
			_sec(end, 14, 14, 44, cx), _sec(end + 5, 12.8, 12.8, 44, cx),
			_sec(end + 9, 5, 5, 44, cx), _sec(end + 15, 5, 5, 35, cx)], "hull3")
		plate.skins[-1].round = 14
		for z: float in [66, 69, 85, end - 3]:
			_skin(plate, [_sec(z, 15.5, 15.5, 44, cx), _sec(z + 1.7, 15.5, 15.5, 44, cx)],
				"accent" if z == 69 else "metal")
			plate.skins[-1].round = 14
		_raceway(plate, Vector3(cx, 50.94, 72), Vector3(cx, 50.94, end), Vector3.UP, 3.7, 1.51, "hull2", "stripe")
	_skin(plate, [_sec(74, 5.6, 10, 43, x), _sec(79, 5.6, 10, 43, x)], "metal")
	_skin(plate, [_sec(76, 5.6, 7, 48, x), _sec(117, 5.6, 7, 48, x),
		_sec(125, 4.7, 3, 32, x)], "hull")


## Ore-handling plant on the shaded face of each bastion. The stepped
## end castings trap the long skids. Leave the middle open on the inside
## edge, with the return pipes visible above the transfer bed.
static func _bastion_foot(foot: Dictionary, s: float) -> void:
	var x := 69.0 * s
	_skin(foot, [_sec(-147, 23, 3, -30, x), _sec(-123, 32, 5.3, -31.8, x),
		_sec(99, 34, 5.1, -33, x), _sec(129, 21, 3, -30.73, x)], "dark")
	for edge: float in [-1, 1]:
		var line := x + s * edge * 13
		_skin(foot, [_sec(-156, 6, 5, -31, line), _sec(-138, 10, 11, -34, line),
			_sec(-117, 9, 12.6, -34.8, line), _sec(-83, 8, 8.6, -33.18, line),
			_sec(58, 7, 9, -34.97, line), _sec(94, 11, 14, -35.62, line),
			_sec(131, 9, 9, -33, line), _sec(144, 5, 4, -27.9, line)], "hull", 0.63)
		_skin(foot, [_sec(-124, 4.6, 1.74, -40.67, line), _sec(-117, 6.87, 2.2, -40.84, line),
			_sec(-105, 5.23, 1.7, -39.94, line)], "stripe")
		_skin(foot, [_sec(78, 3.73, 3, -39.03, line), _sec(94, 6.1, 4.53, -42.21, line),
			_sec(112, 4.89, 2.8, -40.5, line), _sec(132, 2.92, 1.5, -36.1, line)], "hull3")
		for span: Vector2 in [Vector2(-92, -47), Vector2(-44, 9), Vector2(12, 65)]:
			_raceway(foot, Vector3(line, -37.77 - span.x * 0.014, span.x),
				Vector3(line, -37.77 - span.y * 0.014, span.y), Vector3.DOWN, 5.1, 2.35, "hull2", "metal")
	# Stagger the hatch pairs on the two sides of the ship.
	var offset := 8.4 if s > 0 else -5.2
	for k in 3:
		var z := -83.0 + k * 44.0 + offset
		_skin(foot, [_sec(z - 18, 13.9, 4.81, -34, x), _sec(z - 14, 19.5, 7.91, -35.48, x),
			_sec(z + 12, 19.5, 8.5, -35.72, x), _sec(z + 18, 16, 4.52, -34, x)], "hull2", 0.62)
		_skin(foot, [_sec(z - 11, 13.1, 2.6, -39.14, x), _sec(z + 12, 13.1, 2.6, -39.72, x)],
			"hull3" if k == 0 else "hull", 0.43)
		_skin(foot, [_sec(z - 11.5, 0.7, 0.51, -40.46, x), _sec(z + 12, 0.7, 0.51, -41.04, x)], "metal")
		for i in 4:
			var y := -40.43 - 0.15 * i
			var p := z - 10.0 + 6.1 * i
			_skin(foot, [_sec(p, 5.72, 1.18, y, x + 3.75 * s),
				_sec(p + 0.68, 5.72, 1.22, y, x + 3.75 * s)], "metal", 0.3)
		_skin(foot, [_sec(z + 10, 5.71, 2.2, -40.83, x - 3.81 * s),
			_sec(z + 11.6, 5.71, 2.2, -40.83, x - 3.81 * s)], "accent")
	for line: float in [x - 4.5, x + 4.5]:
		_skin(foot, [_sec(12, 3, 3, -32, line), _sec(32, 4.7, 4.7, -38, line),
			_sec(67, 5.4, 5.4, -38, line), _sec(84, 3.1, 3.1, -33.3, line)], "metal")
		foot.skins[-1].round = 8
	for z: float in [29, 64]:
		_skin(foot, [_sec(z - 2.25, 21.1, 8.6, -37.31, x),
			_sec(z + 2.25, 21.1, 8.6, -37.31, x)], "hull", 0.67)
	# An armoured hood over the pumps with an open bank of heat vanes.
	_skin(foot, [_sec(75, 11.2, 4.3, -34, x), _sec(86, 23.61, 12.75, -36.8, x),
		_sec(112, 23, 11, -37.71, x), _sec(127, 17.9, 5.3, -34, x)], "hull2")
	_skin(foot, [_sec(87, 17.11, 1.7, -42.71, x), _sec(109, 17.41, 1.9, -42.84, x)], "dark")
	for i in 7:
		var z := 88.1 + 2.94 * i
		_skin(foot, [_sec(z, 16, 0.92, -43, x), _sec(z + 1.74, 15.35, 1.12, -45.5, x)], "hull3", 0.66)


## Twin keels run clear of the central mount. Machinery access galleries
## at opposite ends give the scale of the projecting armor around them.
static func _keel_works(spine: Dictionary) -> void:
	spine.inspection_walks = []
	for s: float in [-1, 1]:
		_skin(spine, [_sec(-197, 8, 5, -26.68, 14 * s), _sec(-179, 14, 11, -32.01, 18.64 * s),
			_sec(-158, 16.5, 13.8, -34.3, 20.9 * s), _sec(-136, 16, 13.11, -34.37, 21.54 * s),
			_sec(-94, 13, 5.73, -34.55, 22.83 * s)], "hull2", 0.66)
		_skin(spine, [_sec(-141, 12.52, 2.74, -40.37, 21.65 * s),
			_sec(-137, 13, 2.61, -40.69, 21.77 * s)], "accent")
		_skin(spine, [_sec(-115, 8.48, 5.84, -35.47, 22.52 * s), _sec(-81, 15.76, 16.44, -37.34, 23.4 * s),
			_sec(-58, 16.3, 13.87, -38.04, 23.92 * s), _sec(-17, 10.64, 7.47, -37.51, 24.2 * s),
			_sec(32, 12.11, 8.06, -39.15, 25.5 * s), _sec(77, 15.86, 15.84, -41.26, 26.77 * s),
			_sec(113, 19.4, 16.3, -42.15, 27.95 * s), _sec(157, 13.31, 8.43, -42.34, 29 * s)], "hull", 0.61)
		_raceway(spine, Vector3(23.43 * s, -45.04, -82.71), Vector3(24.3 * s, -41, -17.34),
			Vector3.DOWN, 7.71, 2.74, "hull2", "stripe")
		_skin(spine, [_sec(47, 4.32, 2.11, -44.41, 26.26 * s), _sec(72, 8.75, 4.82, -48.24, 26.63 * s),
			_sec(108, 9.14, 4.31, -50.22, 27.91 * s), _sec(141, 5.7, 2.44, -47.3, 28.62 * s)], "hull3")
		for z: float in [73, 79, 91, 116]:
			_skin(spine, [_sec(z, 12.4, 6.68, -48.74, 27.5 * s),
				_sec(z + 2.43, 12.4, 6.68, -48.74, 27.5 * s)], "hull2", 0.72)
		var seat := Vector3(s * 9.31, -38.4, 61) if s > 0 else Vector3(s * 9.31, -35.91, -83.3)
		spine.inspection_walks.append({"xf": Transform3D(Basis(Vector3.BACK, PI), seat),
			"span": 46.4, "glazed": false})
	_skin(spine, [_sec(73, 12.32, 4.42, -39), _sec(97, 32.41, 11.54, -42.92),
		_sec(126, 32.84, 12.53, -44.59), _sec(161.7, 19.76, 5.22, -42.77)], "hull2", 0.74)
	_skin(spine, [_sec(99, 19.1, 2.83, -48.76), _sec(126, 21.8, 3.16, -50.8),
		_sec(147, 11.56, 1.96, -47.91)], "hull", 0.63)
	_coupling(spine, Vector3(0, -51.34, 116.41), Vector3.DOWN)
