extends ShipDefs
## Aegis Chorus Directorate Calyx-class ECM & Missile Frigate — tri-petal radial bloom.


static func build() -> Dictionary:
	var d := _new_def("calyx", "Calyx-class ECM Missile Frigate", FACTION_CHORUS, "escort", 155.0)
	d.description = "Tri-petal Chorus saturation frigate wrapped in three swept sensor-jammer booms. Carries sixty long-range torpedoes across six radial tubes and blankets friendly squadrons in heavy ECM."
	d.names = ["ACD Calyx", "ACD Lotus", "ACD Halo", "ACD Prism", "ACD Echo", "ACD Chime"]
	d.merge({"max_g": 9.0, "ang_accel": 0.40, "max_ang_vel": 0.55, "rcs_g": 0.55, "armor": 52.0,
		"torpedoes": 60, "mass_t": 14000.0, "ecm": 0.90})
	# Slender central spire + 3 huge swept radial petal nacelles (120 deg apart)
	var spire := [
		_sec(-75.0, 4.0, 4.0), _sec(-52.0, 13.0, 13.0), _sec(-10.0, 18.0, 18.0),
		_sec(38.0, 20.0, 20.0), _sec(64.0, 15.0, 15.0),
	]
	_section(d, "spire", "Central Spire")
	_in_section(d, "spire")
	_loft(d, spire, "hull", Transform3D.IDENTITY, {"round": 18, "greeble": 14})
	var core: Dictionary = d.parts[-1]
	core.inspection_walks = []
	_coupling(core, Vector3(0, -9.95, 1), Vector3.DOWN)
	_collar(d, spire, -75.0, -56.0, 0.2, "stripe", 18)
	_collar(d, spire, -57.0, -56.0, 0.32, "glow", 18)
	for z: float in [-18.0, 32.0]:
		_collar(d, spire, z, z + 4.0, 0.35, "hull2", 18)
		_collar(d, spire, z + 1.6, z + 2.4, 0.5, "glow", 18)
	_shell(d, spire, -50.0, -20.0, PI * 0.5, 0.5, 0.8, "hull3")
	_shell(d, spire, -12.0, 30.0, -PI * 0.5, 0.5, 0.8, "hull3")
	# 3 radial swept petal pods (each is its own breakable structural section!)
	for k in 3:
		var a := PI * 0.5 + k * TAU / 3.0
		var rad := Vector3(cos(a), sin(a), 0.0)
		var rb := Basis(Vector3.BACK, a - PI * 0.5)
		var sid := "petal%d" % k
		_section(d, sid, "Missile Petal %d" % (k + 1), "spire", 1.8)
		_in_section(d, sid)
		var petal := [
			_sec(-62.0, 4.0, 4.0, 22.0), _sec(-42.0, 12.0, 10.0, 26.0),
			_sec(18.0, 15.0, 12.0, 28.0), _sec(46.0, 10.0, 9.0, 24.0),
		]
		_loft(d, petal, "hull2", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.28, "greeble": 10})
		_petal_armor(d.parts[-1], k)
		_spire_socket(core, rb, k)
		_yoke(d, rb)
		# Lit spine along the petal's outer face.
		var g0 := rad * 31.1 + Vector3(0, 0, -40.0)
		var g1 := rad * 34.1 + Vector3(0, 0, 18.0)
		var g2 := rad * 28.6 + Vector3(0, 0, 45.0)
		_strip(d, g0, g1, rad, 0.2, 0.6, "glow")
		_strip(d, g1, g2, rad, 0.2, 0.6, "glow")
		var tip := _fin(d, rad * 32.0 + Vector3(0, 0, -24.0), rad + Vector3(0, 0, -0.35), 16.0, 26.0, 1.4, "accent")
		_aerial(d.parts[-1])
		# 2 forward launch tubes per petal (6 total!)
		for off_r: float in [23.0, 29.0]:
			var tp: Vector3 = rad * float(off_r) + Vector3(0, 0, -45.0)
			_box(d, tp, Vector3(2.8, 2.8, 1.0), "dark")
			_tube(d, tp + Vector3(0, 0, -1.0))
		# 3 radial PDCs per petal + stern cover
		_pdc(d, rad * 34.0 + Vector3(0, 0, -16.0), rad + Vector3(0, 0, -0.2))
		_pdc(d, rad * 34.0 + Vector3(0, 0, 22.0), rad + Vector3(0, 0, 0.25))
		_pdc(d, rad * 24.0 + Vector3(0, 0, 46.0), rad + Vector3(0, 0, 0.8))
		_light(d, tip, "green" if k == 0 else ("red" if k == 1 else "white"), 0.9)
		# Outboard drive thruster on each petal
		var dp := rad * 22.0
		_bell(d, dp, [[44.0, 4.2], [50.0, 5.2], [56.0, 6.0]], "engine", Basis.IDENTITY, 16)
		_cuff(d.parts[-1], 43.1, 5.04, 7.8, 8)
		_ring(d, dp, [[51.0, 5.4], [51.8, 5.6]], "glow", Basis.IDENTITY, 16)
		_drive(d, dp + Vector3(0, 0, 56.0), 5.0)
	_in_section(d, "spire")
	# Main central drive bell + 1 dorsal nose PDC + keel sniper gun
	_bell(d, Vector3.ZERO, [[62.0, 6.8], [69.0, 8.0], [76.0, 9.2]], "engine", Basis.IDENTITY, 20)
	_cuff(d.parts[-1], 60.3, 7.92, 9.7, 12)
	_ring(d, Vector3.ZERO, [[70.4, 8.4], [71.0, 8.5]], "glow", Basis.IDENTITY, 20)
	_drive(d, Vector3(0, 0, 76.0), 7.8)
	_pdc(d, Vector3(0, 9.5, -40.0), Vector3.UP)
	_railgun(d, "keel", Vector3(0, -2.0, -76.0), Vector3.FORWARD, RAIL_KEEL,
		Vector3(0, -2.5, -42.0), Vector3(3.6, 3.6, 40.0), 220.0)
	# Modules & crew
	_module(d, "cic", "cic", "Swarm-Link CIC", Vector3(0, 1.0, -28.0), Vector3(9.0, 9.0, 14.0), 230.0, false, 25.0)
	_module(d, "quarters", "compartment", "Crew Spire", Vector3(0, 0.0, -4.0), Vector3(11.0, 11.0, 18.0), 270.0, false, 15.0)
	_module(d, "reactor", "reactor", "Fusion Core", Vector3(0, 0.0, 26.0), Vector3(11.0, 11.0, 16.0), 340.0, false, 60.0)
	_module(d, "drive", "drive", "Tri-Petal Drives", Vector3(0, 0.0, 52.0), Vector3(15.0, 15.0, 16.0), 360.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -58.0), Vector3(9.0, 9.0, 8.0), 140.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 58.0), Vector3(15.0, 15.0, 8.0), 140.0, true, 15.0)
	_module(d, "sensors", "sensors", "Tri-Boom ECM Suite", Vector3(0, 6.0, -50.0), Vector3(10.0, 8.0, 16.0), 180.0, true, 10.0)
	_module(d, "magazine", "magazine", "Radial Torpedo Drum", Vector3(0, 0.0, -14.0), Vector3(14.0, 14.0, 16.0), 250.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2.0, -26.0))
	_crew(d, "pilot", Vector3(2.0, 1.0, -30.0))
	_crew(d, "gunner", Vector3(-2.0, 1.0, -28.0))
	_crew(d, "engineer", Vector3(0, 1.5, 26.0))
	_crew(d, "engineer", Vector3(2.5, -1.5, 48.0))
	_crew(d, "crew", Vector3(-2.0, 0.0, -4.0))
	_crew(d, "crew", Vector3(2.0, 0.0, 6.0))
	return d


## The receiver stays on the spire after release. A short shoe rises
## from the pressure shell and bears on a cold metal separation plate.
static func _spire_socket(core: Dictionary, rb: Basis, k: int) -> void:
	var first: int = core.get("skins", []).size()
	_skin(core, [_sec(-29, 3.2, 2, 8.1), _sec(-18, 8.8, 4.7, 9.16),
		_sec(6, 10.1, 5.1, 9.26), _sec(17, 7.3, 4.7, 9.46), _sec(24, 4.3, 1.7, 9.71)], "hull2", 0.63)
	_skin(core, [_sec(-20, 6, 1.8, 10.78), _sec(-16, 7.3, 1.73, 11.39),
		_sec(13, 6.55, 1.85, 11.35), _sec(17, 4, 1.37, 11.06)], "metal")
	# Flared cowls roll off the ceramic nose into the collar at the
	# root. A narrow opening separates the two halves of each cowl.
	for s: float in [-1, 1]:
		_skin(core, [_sec(-69, 1.1, 0.7, 3.08, 0.88 * s), _sec(-57.4, 2.65, 1.74, 5.43, 1.91 * s),
			_sec(-53, 2.84, 1.8, 5.92, 2.06 * s), _sec(-47.5, 2.14, 1.53, 6.4, 2.54 * s)], "hull3", 0.72)
		_skin(core, [_sec(-50, 1.94, 1.22, 6.53, 2.34 * s), _sec(-42, 4.1, 3.1, 6.78, 3.4 * s),
			_sec(-31, 4.51, 4.28, 7.82, 3.6 * s), _sec(-23, 3.87, 3.19, 8.1, 3.76 * s),
			_sec(-18.4, 1.88, 1.73, 7.63, 3.24 * s)], "hull", 0.81)
		_skin(core, [_sec(-43, 0.57, 0.43, 8.07, 3.33 * s), _sec(-31, 1.15, 0.82, 9.94, 3.64 * s),
			_sec(-24, 0.98, 0.73, 9.73, 3.79 * s)], "metal", 0.76)
	_skin(core, [_sec(20, 5.2, 2.4, 9.55), _sec(29, 9.51, 5.61, 10.24),
		_sec(31, 9.48, 5.42, 10.26), _sec(34, 6.74, 1.63, 9.95)], "hull3", 0.67)
	_skin(core, [_sec(35.2, 7.24, 1.64, 9.7), _sec(39, 9.64, 5.54, 10.31),
		_sec(49, 8.42, 4.42, 9.31), _sec(60, 4.68, 1.8, 7.85)], "hull", 0.72)
	_skin(core, [_sec(38.6, 6.1, 1.23, 12.54), _sec(47, 5.81, 1.28, 11.33),
		_sec(52, 4.7, 1.18, 10.39)], "dark")
	for i in 6:
		var z := 39.2 + 1.73 * i
		var h := 12.74 - 0.24 * i
		_skin(core, [_sec(z, 5.3, 0.46, h), _sec(z + 0.82, 5.12, 0.55, h + 0.78)], "metal")
	for j in range(first, core.skins.size()):
		core.skins[j].xf = Transform3D(rb, Vector3.ZERO)

	# Recess the luminous longitudinal strip in a casing between the
	# arms. Its wiring belongs to the spire, never the free petal.
	var mid := rb * Basis(Vector3.BACK, PI / 3)
	first = core.skins.size()
	for bounds: Vector4 in [Vector4(-52, -20, 6.5, 8.42), Vector4(-12, 30, 8.88, 9.84), Vector4(37, 55, 9.98, 8.37)]:
		if bounds.x == -12:
			if k != 1:
				# A recessed inspection deck in each upper valley. The
				# keel valley is occupied by the transfer collar instead.
				var deck := Transform3D(mid * Basis(Vector3.RIGHT, -0.021), mid * Vector3(0, 9.15, 6.2))
				core.inspection_walks.append({"xf": deck, "span": 31.0 if k == 0 else 34.0, "glazed": k == 0})
			continue
		_skin(core, [_sec(bounds.x, 1.42, 0.69, bounds.z), _sec(bounds.x + 3, 2.35, 1.14, bounds.z + 0.22),
			_sec(bounds.y - 3, 2.22, 1.3, bounds.w), _sec(bounds.y, 1.1, 0.62, bounds.w)], "hull2")
		_skin(core, [_sec(bounds.x + 3, 0.34, 0.25, bounds.z + 0.79),
			_sec(bounds.y - 3, 0.28, 0.29, bounds.w + 0.66)], "glow")
	for j in range(first, core.skins.size()):
		core.skins[j].xf = Transform3D(mid, Vector3.ZERO)


## Two unequal arms sweep out from the saddle. The opening between
## them follows the web of the old triangular fin. The shoes on the
## inboard ends leave a complete mating surface on the torn-off section.
static func _yoke(d: Dictionary, rb: Basis) -> void:
	var frame := Transform3D(rb * axes(Vector3.BACK, Vector3.UP), Vector3.ZERO)
	_loft(d, [_sec(12, 12.4, 5.64, 0, -12), _sec(13.67, 11.15, 5.18, 0, -11.4),
		_sec(20.2, 7.62, 3.61, 0, -2.37), _sec(23.3, 8.51, 5.83, 0, -0.29)], "hull",
		frame, {"chamfer": 0.56, "collide": false})
	var arm: Dictionary = d.parts[-1]
	_skin(arm, [_sec(11.99, 29.72, 6.47, 0, -2.09), _sec(12.78, 29.63, 7.22, 0, -2.09),
		_sec(13.98, 26.91, 5.73, 0, -1.34)], "hull2", 0.57)
	_skin(arm, [_sec(13, 6.22, 2.18, 0, 2.53), _sec(18.3, 3.14, 1.67, 0, 3.94),
		_sec(21.71, 2.36, 1.47, 0, 6.41)], "metal")
	_skin(arm, [_sec(20.21, 11.45, 3.31, 0, 3.71), _sec(21.72, 22.11, 6.97, 0, 3.98),
		_sec(23.66, 28.56, 9.55, 0, 3.45)], "hull3", 0.64)
	_loft(d, [_sec(12, 9.61, 4.57, 0, 10.11), _sec(14.1, 7.76, 4.86, 0, 10.87),
		_sec(19.2, 5.18, 3.12, 0, 9.64), _sec(22.5, 6.91, 4.21, 0, 8.13)], "hull2",
		frame, {"chamfer": 0.58, "collide": false})
	for s: float in [-1, 1]:
		_skin(arm, [_sec(13, 3.74, 0.96, 2.39 * s, -11.8), _sec(15.1, 2.71, 1.16, 2.44 * s, -9.4),
			_sec(19.98, 2.42, 0.86, 1.79 * s, -2.94), _sec(21.64, 3.28, 0.97, 2.19 * s, -0.66)], "stripe")
		_skin(d.parts[-1], [_sec(13.12, 2.28, 0.83, 2.32 * s, 11.56),
			_sec(19.54, 1.22, 0.86, 1.52 * s, 10.41), _sec(21.12, 1.96, 0.87, 1.77 * s, 9.1)], "metal")


## Stagger the ceramic leading edges and fold a second skin back over
## each sensor bay. The dark mid-deck is continuous behind the ribs.
static func _petal_armor(petal: Dictionary, index: int) -> void:
	var b: Basis = petal.xf.basis
	_skin(petal, [_sec(-61.5, 3.65, 1.55, 23.57), _sec(-54, 6.97, 3.42, 26.58),
		_sec(-43, 8.81, 2.76, 30.24), _sec(-36, 6.4, 2.26, 31.19)], "hull3", 0.66)
	_skin(petal, [_sec(-56, 1.46, 0.64, 27.5), _sec(-46, 2.14, 1.17, 30.83),
		_sec(-40, 1.58, 0.76, 32.14)], "stripe", 0.67)
	_skin(petal, [_sec(-47, 4.12, 1.7, 21.27), _sec(-34, 9.75, 3.87, 20.79),
		_sec(-24, 9.98, 4.5, 20.9), _sec(-9, 4.1, 1.8, 21.66)], "hull", 0.74)
	_skin(petal, [_sec(15.8, 8.25, 2.33, 22.1), _sec(25, 11.26, 4.82, 21.49),
		_sec(32, 10.48, 5.78, 20.18), _sec(41.7, 9.73, 5.61, 19.81),
		_sec(47.34, 7.63, 3.15, 19.1)], "hull", 0.72)
	for s: float in [-1, 1]:
		_skin(petal, [_sec(-59, 1.26, 3.56, 22.72, s * 2.51), _sec(-50, 3.42, 7.37, 24.64, s * 4.17),
			_sec(-43.7, 3.78, 8.61, 25.2, s * 5.97), _sec(-39.6, 3.17, 7.23, 25.68, s * 6.16),
			_sec(-33, 1.36, 3.17, 26.3, s * 6.51)], "hull", 0.67)
		_skin(petal, [_sec(-56, 0.72, 1.5, 22.91, s * 3.93), _sec(-50, 0.87, 3, 23.91, s * 5.76),
			_sec(-43.85, 1.1, 3.54, 24.61, s * 7.65), _sec(-41.74, 0.68, 3.1, 25.01, s * 7.65)], "hull3")
		# A fluted inspection tray runs under the overhanging shoulder.
		_skin(petal, [_sec(-33, 1.84, 2.92, 26.16, s * 6.29), _sec(-28, 2.19, 6.1, 26.8, s * 6.7),
			_sec(14, 2.34, 6.27, 27.72, s * 7.59), _sec(22, 1.42, 2.78, 26.95, s * 7.06)], "dark")
		_skin(petal, [_sec(-40.4, 1.54, 1.4, 27.37, s * 6.95), _sec(-27, 4.4, 3.87, 30.1, s * 6.99),
			_sec(-13, 4.6, 4.91, 30.74, s * 7.23), _sec(1, 3.44, 3.2, 30.76, s * 7.67),
			_sec(12, 3.78, 3.8, 31.33, s * 7.83), _sec(31.77, 1.65, 1.67, 29.56, s * 6.49)], "hull", 0.66)
		_skin(petal, [_sec(-24.3, 0.68, 0.57, 30.21, s * 9.1), _sec(-13, 0.74, 1.17, 30.8, s * 9.48),
			_sec(0.1, 0.61, 0.64, 30.79, s * 9.35)], "accent", 0.62)
		_skin(petal, [_sec(-37, 1.51, 1.84, 24.17, s * 6.62), _sec(-30, 4.22, 3.67, 23.63, s * 7.32),
			_sec(-20, 4.33, 4.48, 22.9, s * 7.51), _sec(-3, 3.54, 3.77, 23.61, s * 7.8),
			_sec(13.31, 2.52, 2.12, 24.84, s * 7.88)], "hull3", 0.67)
		_raceway(petal, b * Vector3(s * 7.86, 26.8, -28), b * Vector3(s * 8.36, 27.29, -6.5),
			b.x * s, 1.45, 0.81, "metal", "hull3")
		for z: float in [-30.6, -5.32, 14.26]:
			var y := 27.2 + z * 0.026
			var x := 8.87 + z * 0.021
			_skin(petal, [_sec(z - 1.2, 1.1, 6.48, y, s * (x - 0.78)), _sec(z - 0.46, 2.2, 8.34, y, s * x),
				_sec(z + 0.5, 2.25, 8.21, y, s * x), _sec(z + 1.1, 1, 6.79, y, s * (x - 0.56))], "hull2", 0.64)
			_skin(petal, [_sec(z - 0.39, 0.42, 2.14, y + 0.37, s * (x + 1.11)),
				_sec(z + 0.39, 0.42, 2.14, y + 0.37, s * (x + 1.11))], "metal")
		# Slim external handrails are interrupted at the transverse
		# strongbacks, with both ends turned down into the channel.
		for pair: Vector2 in [Vector2(-25, -6.25), Vector2(-4.46, 12.9)]:
			var start := pair.x
			var end := pair.y
			_skin(petal, [_sec(start, 0.42, 0.38, 30.41, s * 9.12), _sec(start + 0.9, 0.21, 0.22, 29.4, s * 10.16),
				_sec(end - 0.9, 0.21, 0.22, 29.4, s * 10.16), _sec(end, 0.42, 0.37, 30.67, s * 9.17)], "metal")
			for post in 4:
				var pz := lerpf(start, end, (post + 0.5) * 0.25)
				_skin(petal, [_sec(pz, 1.53, 0.35, 29.47, s * 9.48),
					_sec(pz + 0.17, 1.53, 0.35, 29.47, s * 9.48)], "metal", 0.0)
		# A different number of grating panels on the three decks.
		var count := 5 + index
		for i in count:
			var z := -1.61 + i * 13.55 / count
			_skin(petal, [_sec(z, 0.55, 4.23, 27.48, s * 8.42), _sec(z + 1.24, 0.76, 4.21, 27.65, s * 9.17),
				_sec(z + 1.47, 0.61, 4.14, 27.67, s * 9.1)], "hull3", 0.6)
		_skin(petal, [_sec(14.97, 2.19, 5, 26.3, s * 7.83), _sec(20, 4.37, 8.46, 26.32, s * 7.23),
			_sec(28, 4.7, 10.52, 25.59, s * 6.85), _sec(37, 4.3, 8.52, 24.33, s * 5.91),
			_sec(46, 2.75, 4.2, 22.83, s * 4.63)], "hull", 0.72)
		_raceway(petal, b * Vector3(9.37 * s, 26.94, 20.3), b * Vector3(7.99 * s, 25.12, 37.25),
			b.x * s, 2.4, 0.86, "hull2", "metal")
		_skin(petal, [_sec(23.19, 2.6, 1.58, 32.62, s * 3.5), _sec(29, 4.59, 2.44, 31.99, s * 3.69),
			_sec(37.43, 4.61, 3.25, 30.54, s * 3.89), _sec(43.35, 3.08, 1.66, 29.27, s * 3.41)], "hull3", 0.7)
		_skin(petal, [_sec(25.1, 1.3, 1.7, 31.69, s * 3.71), _sec(29.12, 1.67, 2.09, 33.39, s * 4.36),
			_sec(40.02, 1.54, 2.1, 30.71, s * 4.11), _sec(43, 0.85, 0.91, 29.31, s * 3.93)], "hull2")
	# The personnel lock bears on the aft saddle. Keep a level pad
	# for the circular hatch inset into the sloping skin.
	var side := 1.0 if index == 1 else -1.0
	_skin(petal, [_sec(22, 1, 3.31, 24.4, side * 8.89), _sec(25, 2.44, 6.82, 24.3, side * 9.26),
		_sec(36.8, 3.47, 6.35, 24.3, side * 8.74), _sec(40.73, 1.61, 3.17, 23.7, side * 6.6)], "hull2")
	if index == 0:
		_coupling(petal, b * Vector3(side * 10.55, 24.3, 30.78), b.x * side)
	else:
		_raceway(petal, b * Vector3(side * 10.49, 24.3, 25.14), b * Vector3(side * 10.49, 24.3, 36.52),
			b.x * side, 4.68, 0.83, "hull3", "metal")
		for i in index + 1:
			var pz := 26.37 + 2.18 * i
			_skin(petal, [_sec(pz, 0.39, 0.45, 22.57, side * 10.8),
				_sec(pz + 1.18, 0.39, 0.45, 22.57, side * 10.8)], "glow")


## The aerial runs out to the original beacon. Layer two overlapping
## composite panels over the membrane and cast a rib along its leading edge.
static func _aerial(fin: Dictionary) -> void:
	_skin(fin, [_sec(-1.6, 19.8, 5.32, 0, -1), _sec(0.4, 19, 5.8, 0, -0.94),
		_sec(4.4, 12.36, 3.5, 0, 0.34), _sec(6.2, 9.8, 1.75, 0, 1.71)], "hull", 0.67)
	_skin(fin, [_sec(0.2, 5.61, 3.8, 0, -9.2), _sec(6.1, 3.52, 2.63, 0, -3.04),
		_sec(12.2, 1.98, 1.7, 0, 3.23), _sec(15.84, 0.85, 0.81, 0, 7.42)], "hull3", 0.71)
	_skin(fin, [_sec(2.12, 4.1, 2.4, 0, 8.9), _sec(8.2, 3.78, 1.94, 0, 8.26),
		_sec(14.1, 1.37, 0.92, 0, 8.09)], "hull2")
	_skin(fin, [_sec(6.42, 7.39, 1.65, 0, 2.93), _sec(11.24, 3.89, 1.34, 0, 5.04),
		_sec(13.54, 1.51, 1.01, 0, 6.43)], "hull", 0.54)
	_skin(fin, [_sec(0.36, 2.48, 4.7, 0, -6.26), _sec(3.21, 1.67, 4.1, 0, -3.62),
		_sec(6.24, 0.98, 2.52, 0, -0.97)], "metal", 0.67)


## A split jacket extends over the base of each bell, ending before the
## jade rim. Projecting lugs and recessed petals share a common pitch.
static func _cuff(bell: Dictionary, z: float, radius: float, span: float, n: int) -> void:
	for i in n:
		var width := radius * 5.88 / n
		var high := i % 3 == 0
		var frame: Transform3D = bell.xf * Transform3D(Basis(Vector3.BACK, (i + 0.5) * TAU / n), Vector3.ZERO)
		_skin(bell, [_sec(z, width, 1.04, radius - 0.44), _sec(z + 0.29 * span, width * 1.22, 2.51, radius),
			_sec(z + span * 0.73, width, 2.72 if high else 1.84, radius + 0.31),
			_sec(z + span, width * 0.73, 1.27, radius + 0.51)], "hull3" if high else "hull2", 0.67)
		bell.skins[-1].xf = frame
		if high:
			_skin(bell, [_sec(z + 0.34 * span, width * 0.58, 0.57, radius + 1.16),
				_sec(z + 0.72 * span, width * 0.52, 0.87, radius + 1.69),
				_sec(z + 0.93 * span, width * 0.52, 0.59, radius + 1.25)], "metal")
			bell.skins[-1].xf = frame
