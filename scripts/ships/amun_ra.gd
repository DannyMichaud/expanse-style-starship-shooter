extends ShipDefs
## Protogen Amun-Ra-class stealth frigate.


static func build() -> Dictionary:
	var d := _new_def("amun_ra", "Amun-Ra-class Stealth Frigate", FACTION_UNN, "strike", 61.5)
	d.description = "Protogen's black-ops frigate, built in secret at Luna's Bush Shipyards: a faceted, radar-absorbing hull that stays hidden until it is close or fires, an internal spine railgun and rapid-reload launchers."
	d.livery = "PROTOGEN"
	d.hint = "Stay dark: enemies beyond 10 km can't see you until you fire or take a hit. Slip in close, point the ship and put a spine-gun slug through the target."
	d.names = ["Amun-Ra", "Anubis", "Horus", "Amunet", "Apophis", "Nephthys", "Hathor", "Sobek", "Osiris"]
	d.merge({"max_g": 10.0, "ang_accel": 0.7, "max_ang_vel": 0.9, "rcs_g": 0.7, "armor": 35.0,
		"torpedoes": 12, "mass_t": 2500.0, "ecm": 1.0, "stealth_range": 10000.0})
	# One armored black crystal in three layers: a flat-topped upper hull that
	# knifes out to the prow, a knife-edged waist blade widest just aft of
	# amidships that steps in to a narrower stern, and a faceted ventral keel
	# whose blunt front is the "mouth".
	var up := [_sec(-30.75, 1.2, 0.8, 1.2), _sec(-20.0, 9.0, 4.2, 2.6), _sec(-4.0, 16.0, 5.6, 2.6),
		_sec(16.0, 17.0, 5.6, 2.6), _sec(29.0, 13.0, 4.6, 2.4)]
	var blade := [_sec(-26.0, 4.0, 1.4, -0.2), _sec(-4.0, 22.0, 2.8, -0.4), _sec(6.0, 24.2, 2.8, -0.4),
		_sec(13.0, 23.0, 2.8, -0.4), _sec(14.5, 19.0, 2.6, -0.4), _sec(29.0, 14.0, 2.0, -0.4)]
	var keel := [_sec(-26.0, 6.0, 3.0, -1.6), _sec(-22.0, 9.0, 4.6, -2.4), _sec(4.0, 17.0, 8.0, -2.6),
		_sec(26.0, 10.0, 4.4, -2.4)]
	_section(d, "dorsal", "Dorsal Hull", "blade")
	_section(d, "blade", "Waist Blade")
	_section(d, "keel", "Ventral Keel", "blade")
	_in_section(d, "dorsal")
	_loft(d, up, "hull", Transform3D.IDENTITY, {"chamfer": 0.8})
	_shoulders(d.parts[-1])
	_in_section(d, "blade")
	_loft(d, blade, "hull2", Transform3D.IDENTITY, {"chamfer": 1.0})
	_shutters(d.parts[-1])
	_in_section(d, "keel")
	_loft(d, keel, "hull", Transform3D.IDENTITY, {"chamfer": 0.85, "greeble": 3})
	_lower_shell(d.parts[-1])
	_in_section(d, "")
	# Dorsal ridge over the spine gun, gunmetal seams at two facet breaks, a
	# whip antenna
	_tier(d, up, [[-24.0, 0.6, 0.0], [-10.0, 3.2, 0.9], [14.0, 3.2, 0.9], [17.0, 1.0, 0.0]], 1.0, "hull2",
		{"chamfer": 1.0, "collide": false})
	_band(d, blade, 5.8, 6.2, "stripe", 0.06, 1.0)
	_band(d, up, -4.2, -3.8, "stripe", 0.06, 0.8)
	_box(d, Vector3(1.6, 6.6, 1.0), Vector3(0.14, 2.6, 0.14), "metal")
	# Breaching-pod slots along both flanks, under the blade
	for side in [-1.0, 1.0]:
		for i in 5:
			var z := -8.0 + i * 5.0
			var e := hull_extent(blade, z)
			var p := Vector3(side * (e[0] * 0.5 - 2.6), -2.4, z)
			_box(d, p, Vector3(2.4, 1.8, 3.6), "hull2", false, Basis(Vector3.BACK, side * 0.6))
			_box(d, p + Vector3(side * 0.6, -0.4, 0), Vector3(1.0, 1.0, 2.8), "dark", false, Basis(Vector3.BACK, side * 0.6))
	# The mouth: chin teeth vents between the two torpedo tubes
	_box(d, Vector3(0, -1.7, -26.05), Vector3(2.9, 1.6, 0.2), "dark")
	for i in 6:
		_box(d, Vector3(-1.25 + i * 0.5, -1.7, -26.2), Vector3(0.22, 1.2, 0.3), "stripe")
	for side in [-1.0, 1.0]:
		_box(d, Vector3(side * 2.0, -1.6, -26.05), Vector3(1.0, 1.0, 0.2), "dark")
		_tube(d, Vector3(side * 2.0, -1.6, -26.5))
	# Spine railgun: muzzle slot in the prow tip
	_box(d, Vector3(0, 1.2, -30.8), Vector3(0.6, 0.5, 0.3), "dark")
	_railgun(d, "keel", Vector3(0, 1.2, -31.2), Vector3.FORWARD, RAIL_SPINE, Vector3(0, 1.2, -9.0), Vector3(1.6, 1.6, 40), 120.0)
	# Hypercooled drive in a recessed stern housing
	_bell(d, Vector3(0, 0.6, 0), [[28.0, 5.0], [29.4, 4.8], [29.8, 3.4]], "hull2", Basis.IDENTITY, 12)
	_bell(d, Vector3(0, 0.6, 0), [[29.8, 2.2], [30.4, 2.7], [31.4, 3.2]], "engine", Basis.IDENTITY, 16)
	_drive(d, Vector3(0, 0.6, 31.4), 3.0)
	# PDCs: dorsal turret aft on a raised block, a ventral mount aft, and a
	# blister on each forward keel facet
	_box(d, Vector3(0, 5.6, 19.0), Vector3(4.0, 1.0, 6.0), "hull2", false)
	_pdc(d, Vector3(0, 6.2, 19.0), Vector3.UP)
	_pdc(d, hull_point(keel, 16.0, "bottom", 0.0, 0.85, 0.3), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		_pdc(d, hull_corner(keel, -10.0, side, -1.0, 0.85, 0.3), Vector3(side, -1.0, 0))
	# Modules
	_module(d, "cic", "cic", "Bridge", Vector3(0, 2.0, -14.0), Vector3(5.0, 3.0, 7.0), 140.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Deck", Vector3(0, 1.0, -2.0), Vector3(12.0, 5.0, 10.0), 170.0, false, 15.0)
	_module(d, "pods", "compartment", "Breaching Pod Bays", Vector3(0, -2.4, 3.0), Vector3(18.0, 3.0, 26.0), 150.0, false, 10.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0.5, 13.0), Vector3(10.0, 6.0, 8.0), 170.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0.5, 20.0), Vector3(6.0, 6.0, 6.0), 190.0, false, 60.0)
	_module(d, "drive", "drive", "Hypercooled Epstein Drive", Vector3(0, 0.5, 25.5), Vector3(7.0, 7.0, 6.0), 200.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.5, -23.0), Vector3(5.0, 4.0, 4.0), 80.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.5, 27.0), Vector3(14.0, 7.0, 3.0), 80.0, true, 15.0)
	_module(d, "sensors", "sensors", "Stealth Targeting Suite", Vector3(0, 3.8, -18.0), Vector3(3.0, 1.2, 8.0), 70.0, true, 10.0)
	_module(d, "magazine", "magazine", "Rapid-Reload Magazine", Vector3(0, -2.0, -18.0), Vector3(5.0, 3.0, 8.0), 110.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2.2, -12.5))
	_crew(d, "pilot", Vector3(0.8, 2.0, -15.5))
	_crew(d, "gunner", Vector3(-0.8, 2.0, -15.5))
	_crew(d, "engineer", Vector3(0, 0.5, 15.0))
	_crew(d, "crew", Vector3(-2.0, 1.0, -2.0))
	return d


## Low, folded thermal covers follow the two roof facets. The dark
## backing and angled blades show through the short open returns.
static func _shoulders(upper: Dictionary) -> void:
	for s: float in [-1, 1]:
		var z0 := 2.2 * s
		_skin(upper, [_sec(-19, 0.66, 0.64, 4.3, 2 * s), _sec(-8, 2.82, 1.32, 5.19, 3.8 * s),
			_sec(z0, 3.21, 1.71, 5.27, 4.28 * s), _sec(17, 3.8, 1.22, 5.11, 4.74 * s),
			_sec(23, 1.1, 0.77, 4.7, 4.3 * s)], "hull2", 0.82)
		_skin(upper, [_sec(-15, 0.34, 0.29, 5.13, 2.74 * s), _sec(-8, 1.44, 0.56, 5.83, 3.72 * s),
			_sec(z0, 2.75, 0.74, 6, 4.28 * s)], "hull", 0.65)
		_skin(upper, [_sec(z0 + 0.44, 2.46, 0.54, 5.98, 4.3 * s),
			_sec(z0 + 6.16, 2.33, 0.74, 5.77, 4.39 * s)], "dark")
		for i in 6:
			var z := z0 + 0.62 + 0.91 * i
			var y := 6.05 - 0.03 * i
			_skin(upper, [_sec(z, 2.24, 0.28, y, 4.29 * s),
				_sec(z + 0.64, 2.1, 0.16, y + 0.55, 4.49 * s)], "hull3")
		_skin(upper, [_sec(z0 + 6.32, 2.67, 0.8, 5.98, 4.4 * s),
			_sec(15, 2.1, 0.5, 5.87, 4.69 * s), _sec(22, 0.45, 0.45, 4.9, 4.34 * s)], "hull")
		_skin(upper, [_sec(-9, 0.54, 0.42, 3.33, 6.71 * s),
			_sec(0, 1.84, 1.13, 3.8, 7.41 * s), _sec(14, 2.33, 1.31, 3.92, 7.58 * s),
			_sec(20, 0.65, 0.84, 3.21, 7.55 * s)], "hull2", 0.93)


## The five doors on either side sit behind a continuous knife edge.
## Keep the lateral slots open below the waist. Stagger the joints in
## the return lip so the full length does not read as five loose boxes.
static func _shutters(blade: Dictionary) -> void:
	for s: float in [-1, 1]:
		_skin(blade, [_sec(-16, 0.6, 0.72, -0.52, 5 * s), _sec(-8, 2.4, 2.7, -1.16, 8.73 * s),
			_sec(6, 3.86, 3.1, -1.14, 10.68 * s), _sec(12.5, 3.9, 3.1, -1.14, 10.22 * s),
			_sec(19, 1.42, 1.12, -0.81, 8.31 * s)], "hull", 0.97)
		_skin(blade, [_sec(-10, 0.5, 0.41, -0.81, 8.21 * s),
			_sec(6, 1.48, 0.72, -1.1, 12.21 * s), _sec(13, 1.35, 0.63, -1.1, 11.57 * s),
			_sec(18, 0.44, 0.55, -0.8, 9 * s)], "stripe", 0.92)
		for i in 5:
			var z := -8.0 + i * 5
			var x: float = (hull_extent(blade.sections, z)[0] * 0.5 - 1.28) * s
			_skin(blade, [_sec(z - 1.87, 1.81, 1.32, -2.38, x - 0.55 * s),
				_sec(z + 0.83, 1.44, 1.78, -2.41, x),
				_sec(z + 2.09, 1.16, 1.47, -2.37, x)], "hull2" if i % 3 else "hull", 0.83)


## An inset maintenance hatch is the one exposed crew-scale feature on
## the belly. The paired bevels fade into the shallow taper aft.
static func _lower_shell(keel: Dictionary) -> void:
	_skin(keel, [_sec(-15, 1.34, 1.4, -4.94), _sec(-4, 6.4, 1.93, -6.18),
		_sec(5, 6.93, 2.61, -6.39), _sec(12, 2.71, 1.31, -5.48)], "hull2", 0.92)
	_skin(keel, [_sec(-4, 4.7, 1.1, -7.08), _sec(4, 4.7, 1.1, -7.08)], "hull")
	keel.escape_hatch = Transform3D(Basis(Vector3.BACK, PI), Vector3(0, -7.65, -0.82))
	for s: float in [-1, 1]:
		_skin(keel, [_sec(-7, 0.6, 0.56, -4.5, 4.8 * s), _sec(2, 1.8, 1.7, -5.5, 5.48 * s),
			_sec(11, 1.86, 1.7, -5.25, 4.4 * s), _sec(22, 0.66, 0.77, -4.5, 3 * s)], "hull", 0.94)
