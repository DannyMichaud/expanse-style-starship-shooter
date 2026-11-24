extends ShipDefs
## Laconian Imperial Navy Pulsar-class destroyer — fast alien-grown organic spear-blade.


static func build() -> Dictionary:
	var d := _new_def("pulsar", "Pulsar-class Destroyer", FACTION_LACONIA, "escort", 145.0)
	d.description = "Protomolecule-grown Laconian fast destroyer. Sleek carbon-silicate blade hull that actively regenerates armor and structural damage, armed with twin hypervelocity keel railguns and precision PDCs."
	d.names = ["LIN Gathering Storm", "LIN Silent Needle", "LIN Pale Lance", "LIN Ghost Spire", "LIN Iron Verdict", "LIN Cold Star"]
	d.merge({"max_g": 11.0, "ang_accel": 0.48, "max_ang_vel": 0.65, "rcs_g": 0.65, "armor": 72.0,
		"torpedoes": 16, "mass_t": 14500.0, "ecm": 0.85, "hull_regen": 1.0})
	# Tapered organic spear-blade with arched vertebral spine and swept lateral rib-wings.
	var prow := [
		_sec(-72.0, 2.2, 2.8, 0.0), _sec(-58.0, 9.0, 10.5, 0.4), _sec(-34.0, 16.5, 16.0, 0.8), _sec(-12.0, 20.0, 18.0, 0.5),
	]
	var core := [
		_sec(-14.0, 20.0, 18.0, 0.5), _sec(14.0, 23.0, 21.0, 0.0), _sec(44.0, 18.0, 17.0, -0.4), _sec(64.0, 12.0, 12.0, -0.2),
	]
	_section(d, "prow", "Fore Carapace")
	_section(d, "core", "Vertebral Core", "prow", 1.8)
	_in_section(d, "prow")
	_loft(d, prow, "hull", Transform3D.IDENTITY, {"round": 12, "greeble": 10})
	_in_section(d, "core")
	_loft(d, core, "hull", Transform3D.IDENTITY, {"round": 12, "greeble": 14})
	_in_section(d, "")
	# Bioluminescent cobalt-violet spine veins & dark indigo vertebral ribs
	for z in [-48.0, -32.0, -16.0, 2.0, 20.0, 38.0]:
		var secs := prow if z < -13.0 else core
		var e := hull_extent(secs, z)
		_ring(d, Vector3(0, e[2], 0), [[z - 1.2, e[0] * 0.52], [z + 1.2, e[0] * 0.54]], "hull2", Basis.IDENTITY, 12)
		_ring(d, Vector3(0, e[2], 0), [[z - 0.35, e[0] * 0.55], [z + 0.35, e[0] * 0.55]], "accent", Basis.IDENTITY, 12)
	# Swept organic dorsal/ventral keel arches & broad lateral blade-ribs
	_fin(d, Vector3(0, 8.5, -18.0), Vector3(0, 1.0, 0.45), 14.0, 52.0, 2.2, "hull2")
	_fin(d, Vector3(0, -8.0, -14.0), Vector3(0, -1.0, 0.45), 12.0, 44.0, 2.0, "hull2")
	for side in [-1.0, 1.0]:
		_fin(d, Vector3(side * 9.5, 0.0, -4.0), Vector3(side * 1.0, 0.15, 0.55), 24.0, 48.0, 2.4, "hull")
		_fin(d, Vector3(side * 10.5, 0.0, 4.0), Vector3(side * 1.0, -0.18, 0.65), 18.0, 30.0, 1.4, "accent")
		_light(d, Vector3(side * 30.0, 2.5, 18.0), "red" if side < 0 else "green", 0.9)
	# Sleek twin aft drive bells
	for side in [-1.0, 1.0]:
		var dp := Vector3(side * 6.5, 0.0, 0.0)
		_bell(d, dp, [[60.0, 5.2], [65.0, 4.8], [72.0, 6.2]], "engine", Basis.IDENTITY, 18)
		_ring(d, dp, [[68.0, 5.7], [69.0, 5.9]], "accent", Basis.IDENTITY, 18)
		_drive(d, dp + Vector3(0, 0, 72.0), 5.2)
	# Twin hypervelocity keel railguns flanking the spear nose
	for side in [-1.0, 1.0]:
		_bell(d, Vector3(side * 3.8, -1.5, -62.0), [[-12.0, 0.9], [0.0, 1.2]], "metal", Basis.IDENTITY, 10)
		_railgun(d, "keel", Vector3(side * 3.8, -1.5, -74.0), Vector3.FORWARD, RAIL_LACONIAN_LIGHT,
			Vector3(side * 3.8, -1.8, -42.0), Vector3(3.0, 3.0, 36.0), 260.0)
	# 4 forward launch tubes tucked into the glowing collar
	for side in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_box(d, Vector3(side * 7.5, sy * 4.5, -24.0), Vector3(2.4, 2.4, 1.0), "dark")
			_tube(d, Vector3(side * 7.5, sy * 4.5, -25.0))
	# 8 precision PDCs for 360-degree coverage
	_pdc_ring(d, prow, -34.0, ["top", "bottom", "left", "right"])
	_pdc_ring(d, core, 26.0, ["top", "bottom", "left", "right"])
	_light(d, Vector3(0, 12.0, 42.0), "white", 0.9)
	# Internal modules & crew
	_module(d, "cic", "cic", "Imperial CIC", Vector3(0, 1.0, -28.0), Vector3(9.0, 8.0, 14.0), 260.0, false, 25.0)
	_module(d, "quarters", "compartment", "Crew Gallery", Vector3(0, 0.0, -6.0), Vector3(12.0, 10.0, 18.0), 300.0, false, 15.0)
	_module(d, "reactor", "reactor", "Protomolecule Core", Vector3(0, 0.0, 22.0), Vector3(11.0, 11.0, 16.0), 380.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0.0, 50.0), Vector3(14.0, 10.0, 16.0), 420.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0.0, -56.0), Vector3(8.0, 8.0, 8.0), 150.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0.0, 58.0), Vector3(14.0, 14.0, 8.0), 150.0, true, 15.0)
	_module(d, "sensors", "sensors", "Neural Sensor Array", Vector3(0, 6.0, -48.0), Vector3(6.0, 5.0, 14.0), 160.0, true, 10.0)
	_module(d, "magazine", "magazine", "Torpedo Bay", Vector3(0, 0.0, -18.0), Vector3(12.0, 8.0, 12.0), 240.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2.0, -26.0))
	_crew(d, "pilot", Vector3(2.0, 1.0, -30.0))
	_crew(d, "gunner", Vector3(-2.0, 1.0, -28.0))
	_crew(d, "engineer", Vector3(0, 1.5, 22.0))
	_crew(d, "engineer", Vector3(2.5, -1.0, 44.0))
	_crew(d, "crew", Vector3(-2.0, 0.0, -6.0))
	_crew(d, "crew", Vector3(2.0, 0.0, 6.0))
	return d
