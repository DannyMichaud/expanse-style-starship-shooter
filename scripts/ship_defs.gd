class_name ShipDefs
extends RefCounted
## Static ship class definitions: geometry parts, internal modules, crew
## stations and weapon mounts. All coordinates are ship-local meters with the
## nose toward -Z, the drive toward +Z and "up" toward +Y.

const G := 9.81

const FACTION_MCRN := "MCRN"
const FACTION_UNN := "UNN"

## Railgun / weapon templates. pen = penetration (mm RHA equivalent),
## dmg = base damage, muzzle = m/s, reload = seconds.
const RAIL_LIGHT := {"pen": 1600.0, "dmg": 320.0, "muzzle": 9000.0, "reload": 8.0, "range": 30000.0}
const RAIL_KEEL := {"pen": 2200.0, "dmg": 380.0, "muzzle": 9500.0, "reload": 9.0, "range": 35000.0}
const RAIL_HEAVY := {"pen": 3000.0, "dmg": 460.0, "muzzle": 10000.0, "reload": 10.0, "range": 45000.0}

const FACTION_INFO := {
	"MCRN": {
		"name": "Martian Congressional Republic Navy",
		"short": "MCRN",
		"hud_color": Color(1.0, 0.42, 0.3),
		"hull": Color(0.2, 0.2, 0.215),
		"hull2": Color(0.13, 0.13, 0.14),
		"accent": Color(0.5, 0.07, 0.05),
	},
	"UNN": {
		"name": "United Nations Navy",
		"short": "UNN",
		"hud_color": Color(0.4, 0.7, 1.0),
		"hull": Color(0.56, 0.58, 0.6),
		"hull2": Color(0.36, 0.38, 0.41),
		"accent": Color(0.1, 0.22, 0.48),
	},
}

const SURNAMES_MCRN := ["Okafor", "Ramirez", "Kaur", "Draper", "Sato", "Castillo", "Haas", "Mendez",
	"Volkov", "Adeyemi", "Takeda", "Ortega", "Mehta", "Kowalski", "Farouk", "Lindqvist", "Brandt",
	"Idris", "Quintero", "Novak", "Ashford", "Yilmaz", "Ferreira", "Hoang"]
const SURNAMES_UNN := ["Chen", "Nguyen", "Park", "Ito", "Ruiz", "Delacroix", "Mbeki", "Sørensen",
	"Gupta", "O'Neil", "Rossi", "Tanaka", "Kowal", "Afolabi", "Moreau", "Singh", "Harlow", "Petrov",
	"Alvarez", "Lindgren", "Kimura", "Osei", "Varga", "Whitfield"]

const ROLE_RANK := {"captain": "Capt.", "pilot": "Lt.", "gunner": "Lt.", "engineer": "CPO", "crew": "PO"}
const ROLE_TITLE := {"captain": "Captain", "pilot": "Pilot", "gunner": "Tactical", "engineer": "Engineer", "crew": "Damage Ctrl"}

static var _defs: Dictionary = {}
static var _order: Array = []


static func all_ids() -> Array:
	_ensure()
	return _order


static func get_def(id: String) -> Dictionary:
	_ensure()
	return _defs[id]


static func _ensure() -> void:
	if not _defs.is_empty():
		return
	for d in [_corvette(), _morrigan(), _donnager(), _munroe(), _truman()]:
		_defs[d.id] = d
		_order.append(d.id)


# --- Construction helpers ---------------------------------------------------

static func _new_def(id: String, cls: String, faction: String, role: String, length: float) -> Dictionary:
	return {
		"id": id, "class_name": cls, "faction": faction, "role": role, "length": length,
		"parts": [], "modules": [], "crew": [], "railguns": [], "pdcs": [], "tubes": [],
		"drives": [], "lights": [], "description": "", "names": [],
	}


## Section: [z, width, height, center_y, center_x]
static func _sec(z: float, w: float, h: float, cy := 0.0, cx := 0.0) -> Array:
	return [z, w, h, cy, cx]


static func _loft(d: Dictionary, sections: Array, mat: String, xf := Transform3D.IDENTITY, opts := {}) -> void:
	d.parts.append({
		"kind": "loft", "sections": sections, "mat": mat, "xf": xf,
		"chamfer": opts.get("chamfer", 0.22), "round": opts.get("round", 0),
		"collide": opts.get("collide", true), "greeble": opts.get("greeble", 0),
	})


static func _box(d: Dictionary, center: Vector3, size: Vector3, mat: String, collide := false, basis := Basis.IDENTITY) -> void:
	_loft(d, [_sec(-size.z * 0.5, size.x, size.y), _sec(size.z * 0.5, size.x, size.y)], mat,
		Transform3D(basis, center), {"chamfer": 0.0, "collide": collide})


## Round loft along the Z axis rotated by `basis`. rings: [[z, radius], ...]
static func _bell(d: Dictionary, center: Vector3, rings: Array, mat: String, basis := Basis.IDENTITY, sides := 16) -> void:
	var secs: Array = []
	for r in rings:
		secs.append(_sec(r[0], r[1] * 2.0, r[1] * 2.0))
	_loft(d, secs, mat, Transform3D(basis, center), {"round": sides, "collide": false})


## Paint band hugging a hull loft between z0 and z1.
static func _band(d: Dictionary, sections: Array, z0: float, z1: float, mat: String, inflate := 0.25) -> void:
	var a := hull_extent(sections, z0)
	var b := hull_extent(sections, z1)
	_loft(d, [_sec(z0, a[0] + inflate, a[1] + inflate, a[2], a[3]), _sec(z1, b[0] + inflate, b[1] + inflate, b[2], b[3])],
		mat, Transform3D.IDENTITY, {"chamfer": 0.3, "collide": false})


## Interpolated [w, h, cy, cx] of a loft at z.
static func hull_extent(sections: Array, z: float) -> Array:
	if z <= sections[0][0]:
		var s0: Array = sections[0]
		return [s0[1], s0[2], s0[3], s0[4]]
	for i in range(sections.size() - 1):
		var a: Array = sections[i]
		var b: Array = sections[i + 1]
		if z <= b[0]:
			var t: float = (z - a[0]) / max(b[0] - a[0], 0.001)
			return [lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t), lerpf(a[4], b[4], t)]
	var sl: Array = sections[sections.size() - 1]
	return [sl[1], sl[2], sl[3], sl[4]]


## Proper rotation whose local X follows `chord`, local Z follows `span`.
static func axes(chord: Vector3, span: Vector3) -> Basis:
	var z := span.normalized()
	var x := (chord - z * chord.dot(z)).normalized()
	var y := z.cross(x)
	return Basis(x, y, z)


static func _module(d: Dictionary, id: String, type: String, name: String, center: Vector3, size: Vector3,
		hp: float, external := false, density := 25.0, explosive := false) -> void:
	d.modules.append({"id": id, "type": type, "name": name, "center": center, "size": size, "hp": hp,
		"external": external, "density": density, "explosive": explosive})


static func _crew(d: Dictionary, role: String, pos: Vector3) -> void:
	d.crew.append({"role": role, "pos": pos})


static func _pdc(d: Dictionary, pos: Vector3, normal: Vector3) -> void:
	var idx: int = d.pdcs.size()
	var id := "pdc_%d" % idx
	d.pdcs.append({"pos": pos, "normal": normal.normalized(), "module": id})
	var s: float = clampf(d.length * 0.012, 1.2, 4.0)
	_module(d, id, "pdc", "PDC %d" % (idx + 1), pos, Vector3(s, s, s) * 1.6, 40.0, true, 15.0)


static func _railgun(d: Dictionary, kind: String, pos: Vector3, normal: Vector3, tmpl: Dictionary,
		module_center: Vector3, module_size: Vector3, hp: float) -> void:
	var idx: int = d.railguns.size()
	var id := "rail_%d" % idx
	var r := tmpl.duplicate()
	r["kind"] = kind
	r["pos"] = pos
	r["normal"] = normal.normalized()
	r["module"] = id
	d.railguns.append(r)
	var nm := "Keel Railgun" if kind == "keel" else "Railgun Turret %d" % (idx + 1)
	_module(d, id, "railgun", nm, module_center, module_size, hp, true, 40.0)


static func _tube(d: Dictionary, pos: Vector3, dir := Vector3.FORWARD) -> void:
	d.tubes.append({"pos": pos, "dir": dir.normalized()})


static func _light(d: Dictionary, pos: Vector3, kind: String, size := 0.4) -> void:
	d.lights.append({"pos": pos, "kind": kind, "size": size})


static func _pdc_ring(d: Dictionary, sections: Array, z: float, sides: Array, yoff := 0.0) -> void:
	var e := hull_extent(sections, z)
	for s in sides:
		match s:
			"top":
				_pdc(d, Vector3(e[3], e[2] + e[1] * 0.5 + 0.3, z), Vector3.UP)
			"bottom":
				_pdc(d, Vector3(e[3], e[2] - e[1] * 0.5 - 0.3, z), Vector3.DOWN)
			"left":
				_pdc(d, Vector3(e[3] - e[0] * 0.5 - 0.3, e[2] + yoff, z), Vector3(-1, 0.25 * signf(yoff), 0))
			"right":
				_pdc(d, Vector3(e[3] + e[0] * 0.5 + 0.3, e[2] + yoff, z), Vector3(1, 0.25 * signf(yoff), 0))


# --- MCRN Corvette-class light frigate (Tachi / Rocinante) -----------------

static func _corvette() -> Dictionary:
	var d := _new_def("corvette", "Corvette-class Light Frigate", FACTION_MCRN, "strike", 46.0)
	d.description = "Fast-attack light frigate with a keel-mounted railgun. Tall, narrow and brutally agile — the same class as the Tachi, later known as the Rocinante."
	d.names = ["MCRN Tachi", "MCRN Hecate", "MCRN Serrano"]
	d.merge({"max_g": 12.0, "ang_accel": 0.9, "max_ang_vel": 1.1, "rcs_g": 0.8, "armor": 32.0,
		"structure": 900.0, "torpedoes": 12, "mass_t": 1500.0})
	var hull := [
		_sec(-23, 0.8, 2.2, -1.0), _sec(-19, 3.2, 7.0, -0.6), _sec(-12, 5.2, 11.0, 0.0),
		_sec(-2, 6.2, 13.0, 0.4), _sec(8, 6.6, 13.6, 0.4), _sec(16, 7.0, 12.6, 0.0), _sec(20, 6.0, 10.0, 0.0),
	]
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.38, "greeble": 26})
	_loft(d, [_sec(-12, 1.6, 1.2, 6.2), _sec(-4, 2.4, 1.8, 7.2), _sec(14, 2.6, 1.8, 7.0), _sec(17, 1.6, 1.0, 6.4)], "hull2")
	_band(d, hull, -9.5, -8.0, "accent")
	_band(d, hull, 12.0, 13.2, "accent")
	# Aft swept fins (Rocinante's "wings")
	for side in [-1.0, 1.0]:
		var b := axes(Vector3(0, 0, 1), Vector3(0.88 * side, -0.47, 0))
		_loft(d, [_sec(0, 11.0, 1.3), _sec(8.5, 5.5, 0.8, 0, 3.2)], "hull2", Transform3D(b, Vector3(2.6 * side, -3.8, 12.0)),
			{"chamfer": 0.3})
		var bt := axes(Vector3(0, 0, 1), Vector3(0.55 * side, 0.83, 0))
		_loft(d, [_sec(0, 7.0, 1.0), _sec(4.5, 3.5, 0.6, 0, 2.0)], "hull2", Transform3D(bt, Vector3(2.2 * side, 5.2, 13.5)),
			{"chamfer": 0.3})
	# Drive bell
	_bell(d, Vector3(0, 0, 0), [[19.5, 2.6], [22.0, 2.8], [24.5, 3.4], [27.0, 4.2]], "engine")
	d.drives.append({"pos": Vector3(0, 0, 27.0), "radius": 3.6})
	# Keel railgun
	_box(d, Vector3(0, -7.2, -1.5), Vector3(1.7, 1.7, 36.0), "metal", true)
	_box(d, Vector3(0, -6.3, -1.5), Vector3(0.8, 0.8, 30.0), "hull2")
	_bell(d, Vector3(0, -7.2, -19.5), [[-1.5, 1.1], [1.0, 1.1]], "metal", Basis.IDENTITY, 10)
	_railgun(d, "keel", Vector3(0, -7.2, -21.0), Vector3.FORWARD, RAIL_LIGHT, Vector3(0, -7.2, -1.5), Vector3(1.8, 1.8, 36), 140.0)
	# Cockpit / windows / lights
	_box(d, Vector3(0, 3.6, -15.0), Vector3(2.2, 0.35, 3.6), "window", false, Basis(Vector3.RIGHT, -0.35))
	_light(d, Vector3(-3.7, 0.5, 15.0), "red")
	_light(d, Vector3(3.7, 0.5, 15.0), "green")
	_light(d, Vector3(0, 8.3, 8.0), "white")
	# PDCs
	_pdc(d, Vector3(0, 8.4, -3.0), Vector3.UP)
	_pdc(d, Vector3(-3.1, -2.5, -12.0), Vector3(-1, -0.3, 0))
	_pdc(d, Vector3(3.1, -2.5, -12.0), Vector3(1, -0.3, 0))
	_pdc(d, Vector3(-3.7, -3.5, 10.0), Vector3(-1, -0.2, 0))
	_pdc(d, Vector3(3.7, -3.5, 10.0), Vector3(1, -0.2, 0))
	_tube(d, Vector3(-1.9, -5.0, -15.0))
	_tube(d, Vector3(1.9, -5.0, -15.0))
	# Modules
	_module(d, "cic", "cic", "Ops Deck", Vector3(0, 2.0, -12.0), Vector3(4.0, 4.0, 7.0), 120.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Deck", Vector3(0, 1.5, -3.0), Vector3(5.4, 8.0, 7.0), 150.0, false, 15.0)
	_module(d, "shop", "compartment", "Machine Shop", Vector3(0, -1.0, 3.5), Vector3(5.6, 7.0, 5.0), 150.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0.3, 9.5), Vector3(4.6, 5.2, 5.0), 160.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0, 17.5), Vector3(5.2, 6.4, 5.0), 180.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, -0.5, -18.0), Vector3(3.2, 5.0, 3.0), 70.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 14.5), Vector3(7.0, 11.0, 2.5), 70.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Mast", Vector3(0, 7.9, -8.0), Vector3(2.2, 1.8, 4.0), 60.0, true, 10.0)
	_module(d, "magazine", "magazine", "Torpedo Magazine", Vector3(0, -4.2, -9.0), Vector3(4.2, 3.2, 8.0), 100.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2.4, -10.5))
	_crew(d, "pilot", Vector3(0.8, 2.2, -14.2))
	_crew(d, "gunner", Vector3(-0.8, 2.2, -12.8))
	_crew(d, "engineer", Vector3(0.8, 0.5, 6.0))
	_crew(d, "crew", Vector3(-1.0, -1.2, 3.5))
	return d


# --- MCRN Morrigan-class patrol destroyer -----------------------------------

static func _morrigan() -> Dictionary:
	var d := _new_def("morrigan", "Morrigan-class Patrol Destroyer", FACTION_MCRN, "escort", 120.0)
	d.description = "Mass-produced Martian patrol destroyer: part torpedo boat, part frigate. Keel railgun, heavy torpedo sponsons and a dense PDC screen."
	d.names = ["MCRN Hyperion", "MCRN Xuesen", "MCRN Kittur"]
	d.merge({"max_g": 8.0, "ang_accel": 0.3, "max_ang_vel": 0.5, "rcs_g": 0.4, "armor": 55.0,
		"structure": 2800.0, "torpedoes": 20, "mass_t": 22000.0})
	var hull := [
		_sec(-60, 1.6, 4.0, -1.0), _sec(-50, 8.0, 14.0, -0.5), _sec(-30, 13.0, 22.0, 1.0),
		_sec(0, 15.0, 26.0, 1.0), _sec(30, 16.0, 24.0, 0.0), _sec(48, 14.0, 18.0, 0.0), _sec(54, 10.0, 12.0, 0.0),
	]
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.36, "greeble": 60})
	_band(d, hull, -33.0, -30.0, "accent")
	_band(d, hull, 24.0, 27.0, "accent")
	for side in [-1.0, 1.0]:
		_loft(d, [_sec(-24, 3.0, 5.0, -2.0, 9.0 * side), _sec(-16, 5.5, 8.0, -2.0, 10.0 * side),
			_sec(22, 6.0, 9.0, -2.0, 10.5 * side), _sec(28, 4.0, 6.0, -2.0, 9.5 * side)], "hull2", Transform3D.IDENTITY,
			{"greeble": 10})
		var b := axes(Vector3(0, 0, 1), Vector3(0.3 * side, -1.0, 0))
		_loft(d, [_sec(0, 16.0, 1.6), _sec(10.0, 8.0, 1.0, 0, 5.0)], "hull2", Transform3D(b, Vector3(3.0 * side, -9.0, 38.0)))
	_loft(d, [_sec(-12, 5.0, 3.0, 13.5), _sec(-4, 7.0, 5.0, 15.0), _sec(16, 7.5, 5.0, 14.5), _sec(22, 5.0, 3.0, 13.0)], "hull2")
	_box(d, Vector3(0, 16.0, -3.0), Vector3(5.5, 0.5, 4.0), "window")
	_bell(d, Vector3.ZERO, [[53.0, 5.5], [57.0, 6.0], [61.0, 7.5], [65.0, 9.0]], "engine")
	d.drives.append({"pos": Vector3(0, 0, 65.0), "radius": 7.5})
	_box(d, Vector3(0, -13.8, -6.0), Vector3(3.2, 3.2, 100.0), "metal", true)
	_box(d, Vector3(0, -12.2, -6.0), Vector3(1.5, 1.5, 90.0), "hull2")
	_railgun(d, "keel", Vector3(0, -13.8, -57.0), Vector3.FORWARD, RAIL_KEEL, Vector3(0, -13.8, -6.0), Vector3(3.4, 3.4, 100), 260.0)
	_light(d, Vector3(-8.2, 1, 40), "red", 0.8)
	_light(d, Vector3(8.2, 1, 40), "green", 0.8)
	_light(d, Vector3(0, 17.8, 8), "white", 0.8)
	_pdc_ring(d, hull, -38.0, ["left", "right"], 4.0)
	_pdc_ring(d, hull, 32.0, ["left", "right"], -5.0)
	_pdc(d, Vector3(0, 17.6, 10.0), Vector3.UP)
	_pdc(d, Vector3(0, -16.0, 30.0), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		_tube(d, Vector3(10.0 * side, -0.5, -24.5))
		_tube(d, Vector3(10.0 * side, -3.5, -24.5))
	_module(d, "cic", "cic", "CIC", Vector3(0, 3.0, -24.0), Vector3(6.0, 6.0, 10.0), 250.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Quarters", Vector3(0, 2.0, -8.0), Vector3(10.0, 14.0, 14.0), 300.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, -3.0, 9.0), Vector3(10.0, 10.0, 12.0), 300.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 24.0), Vector3(8.0, 9.0, 9.0), 320.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0, 44.0), Vector3(9.0, 10.0, 12.0), 360.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -48.0), Vector3(6.0, 10.0, 6.0), 130.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 50.0), Vector3(14.0, 18.0, 4.0), 130.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Array", Vector3(0, 16.5, 4.0), Vector3(5.0, 3.0, 12.0), 120.0, true, 10.0)
	_module(d, "magazine", "magazine", "Port Torpedo Magazine", Vector3(-10.0, -2.0, 2.0), Vector3(4.5, 7.0, 34.0), 180.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Magazine", Vector3(10.0, -2.0, 2.0), Vector3(4.5, 7.0, 34.0), 180.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 3.5, -22.0))
	_crew(d, "pilot", Vector3(1.2, 3.0, -26.0))
	_crew(d, "gunner", Vector3(-1.2, 3.0, -26.0))
	_crew(d, "engineer", Vector3(0, 1.0, 18.0))
	_crew(d, "engineer", Vector3(2.0, -2.0, 10.0))
	_crew(d, "crew", Vector3(-2.0, 3.0, -8.0))
	_crew(d, "crew", Vector3(2.0, -3.0, 5.0))
	_crew(d, "crew", Vector3(0, 5.0, -4.0))
	return d


# --- MCRN Donnager-class battleship ----------------------------------------

static func _donnager() -> Dictionary:
	var d := _new_def("donnager", "Donnager-class Battleship", FACTION_MCRN, "capital", 475.0)
	d.description = "Flagship of the Martian Navy. Nearly half a kilometer of armor, twin heavy railgun turrets, a vast torpedo magazine and a PDC screen that makes her close to untouchable."
	d.names = ["MCRN Donnager", "MCRN Tharsis", "MCRN Olympus"]
	d.merge({"max_g": 5.0, "ang_accel": 0.05, "max_ang_vel": 0.12, "rcs_g": 0.15, "armor": 140.0,
		"structure": 14000.0, "torpedoes": 48, "mass_t": 250000.0})
	var hull := [
		_sec(-237, 8.0, 18.0, -5.0), _sec(-200, 40.0, 68.0, -2.0), _sec(-120, 60.0, 98.0, 0.0),
		_sec(0, 68.0, 112.0, 4.0), _sec(120, 72.0, 116.0, 4.0), _sec(190, 68.0, 98.0, 0.0), _sec(226, 54.0, 74.0, 0.0),
	]
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.34, "greeble": 220})
	_band(d, hull, -130.0, -118.0, "accent", 0.8)
	_band(d, hull, 60.0, 72.0, "accent", 0.8)
	_band(d, hull, 176.0, 184.0, "accent", 0.8)
	# Dorsal spine & superstructure
	_loft(d, [_sec(-170, 10, 6, 46), _sec(-140, 20, 12, 52), _sec(140, 26, 14, 64), _sec(170, 16, 8, 60)], "hull2", Transform3D.IDENTITY, {"greeble": 40})
	_loft(d, [_sec(-40, 16, 10, 70), _sec(-20, 22, 18, 74), _sec(30, 24, 18, 74), _sec(50, 16, 10, 70)], "hull2")
	_box(d, Vector3(0, 80, -12), Vector3(18, 1.2, 8), "window")
	# Ventral keel
	_loft(d, [_sec(-180, 12, 8, -40), _sec(-150, 18, 12, -52), _sec(170, 22, 12, -60), _sec(195, 14, 8, -52)], "hull2", Transform3D.IDENTITY, {"greeble": 30})
	# Flank armor belts
	for side in [-1.0, 1.0]:
		_loft(d, [_sec(-160, 4, 40, 0, 30.0 * side), _sec(-130, 8, 62, 0, 32.0 * side), _sec(150, 10, 72, 4, 37.0 * side),
			_sec(180, 6, 50, 2, 35.0 * side)], "hull2", Transform3D.IDENTITY, {"greeble": 40})
		# Aft fins
		var b := axes(Vector3(0, 0, 1), Vector3(side, -0.35, 0))
		_loft(d, [_sec(0, 70.0, 6.0), _sec(28.0, 36.0, 3.0, 0, 16.0)], "hull2", Transform3D(b, Vector3(34.0 * side, -20.0, 180.0)))
		_light(d, Vector3(60.0 * side, -30.0, 190.0), "red" if side < 0 else "green", 2.5)
	# Drives: one main bell and four auxiliaries
	_bell(d, Vector3.ZERO, [[225, 20], [236, 22], [250, 28], [266, 36]], "engine", Basis.IDENTITY, 20)
	d.drives.append({"pos": Vector3(0, 0, 266), "radius": 30.0})
	for p in [Vector3(26, 28, 0), Vector3(-26, 28, 0), Vector3(26, -28, 0), Vector3(-26, -28, 0)]:
		_bell(d, Vector3(p.x, p.y, 0), [[222, 5], [232, 6], [244, 10]], "engine", Basis.IDENTITY, 12)
		d.drives.append({"pos": Vector3(p.x, p.y, 244), "radius": 8.0})
	_light(d, Vector3(0, 88, 20), "white", 2.5)
	# Weapons
	var te := hull_extent(hull, -120.0)
	_railgun(d, "turret", Vector3(0, te[2] + te[1] * 0.5 + 1.0, -120.0), Vector3.UP, RAIL_HEAVY,
		Vector3(0, te[2] + te[1] * 0.5 + 5.0, -120.0), Vector3(14, 10, 22), 500.0)
	var be := hull_extent(hull, -90.0)
	_railgun(d, "turret", Vector3(0, -(be[1] * 0.5) + be[2] - 1.0, -90.0), Vector3.DOWN, RAIL_HEAVY,
		Vector3(0, -(be[1] * 0.5) + be[2] - 5.0, -90.0), Vector3(14, 10, 22), 500.0)
	var zs := [-180.0, -60.0, 40.0, 150.0]
	for i in zs.size():
		_pdc_ring(d, hull, zs[i], ["left", "right"], 18.0 if i % 2 == 0 else -18.0)
	_pdc(d, Vector3(0, 60, -60), Vector3.UP)
	_pdc(d, Vector3(0, 73, 110), Vector3.UP)
	_pdc(d, Vector3(0, -58, 20), Vector3.DOWN)
	_pdc(d, Vector3(0, -66, 140), Vector3.DOWN)
	_pdc(d, Vector3(-20, -30, -200), Vector3(-0.6, -0.6, -0.4))
	_pdc(d, Vector3(20, -30, -200), Vector3(0.6, -0.6, -0.4))
	_pdc(d, Vector3(-18, 34, -190), Vector3(-0.5, 0.7, -0.4))
	_pdc(d, Vector3(18, 34, -190), Vector3(0.5, 0.7, -0.4))
	_pdc(d, Vector3(0, 61, -150), Vector3.UP)
	_pdc(d, Vector3(0, -54, -150), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		for y in [-18.0, 0.0, 18.0]:
			_tube(d, Vector3(33.0 * side, y, -150.0))
		_tube(d, Vector3(22.0 * side, 30.0, -170.0))
	# Modules
	_module(d, "cic", "cic", "Combat Information Center", Vector3(0, 6, -20), Vector3(20, 16, 30), 700.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fwd Crew Decks", Vector3(0, 32, -80), Vector3(44, 30, 60), 900.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Aft Crew Decks", Vector3(0, 32, 60), Vector3(44, 30, 60), 900.0, false, 15.0)
	_module(d, "hangar", "compartment", "Hangar Bay", Vector3(0, -8, 40), Vector3(50, 40, 70), 1200.0, false, 5.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 100), Vector3(44, 50, 30), 900.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 145), Vector3(30, 32, 40), 1100.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0, 200), Vector3(42, 46, 34), 1200.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -200), Vector3(30, 50, 20), 400.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 215), Vector3(58, 84, 14), 400.0, true, 15.0)
	_module(d, "sensors", "sensors", "Primary Sensors", Vector3(0, 82, -10), Vector3(20, 8, 30), 350.0, true, 10.0)
	_module(d, "magazine", "magazine", "Fwd Torpedo Magazine", Vector3(0, -30, -140), Vector3(40, 26, 50), 700.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Aft Torpedo Magazine", Vector3(0, -36, 80), Vector3(34, 22, 40), 700.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 8, -18))
	_crew(d, "pilot", Vector3(4, 6, -28))
	_crew(d, "gunner", Vector3(-4, 6, -26))
	_crew(d, "gunner", Vector3(-6, 4, -14))
	_crew(d, "engineer", Vector3(0, 10, 130))
	_crew(d, "engineer", Vector3(8, -6, 100))
	_crew(d, "engineer", Vector3(-8, 4, 175))
	_crew(d, "crew", Vector3(0, 30, -80))
	_crew(d, "crew", Vector3(10, 30, 60))
	_crew(d, "crew", Vector3(-10, -10, 40))
	_crew(d, "crew", Vector3(0, -30, -110))
	_crew(d, "crew", Vector3(6, 20, 0))
	return d


# --- UNN Munroe-class light destroyer ----------------------------------------

static func _munroe() -> Dictionary:
	var d := _new_def("munroe", "Munroe-class Light Destroyer", FACTION_UNN, "escort", 140.0)
	d.description = "Workhorse of the UN Navy. Six torpedo tubes for full-arc coverage and a single keel-mounted railgun in the forward arc."
	d.names = ["UNN Arboghast", "UNN Nathan Hale", "UNN Seung Un", "UNN Ravi"]
	d.merge({"max_g": 8.0, "ang_accel": 0.28, "max_ang_vel": 0.45, "rcs_g": 0.4, "armor": 55.0,
		"structure": 3000.0, "torpedoes": 24, "mass_t": 26000.0})
	var hull := [
		_sec(-70, 3.0, 2.0, 0.0), _sec(-56, 20.0, 9.0, 0.0), _sec(-26, 30.0, 14.0, 0.0),
		_sec(15, 32.0, 16.0, 0.0), _sec(50, 28.0, 16.0, 0.0), _sec(62, 20.0, 12.0, 0.0),
	]
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.42, "greeble": 60})
	_band(d, hull, -30.0, -26.0, "accent", 0.3)
	_band(d, hull, 40.0, 43.0, "accent", 0.3)
	_loft(d, [_sec(-14, 8, 3, 8.0), _sec(-6, 11, 5, 9.5), _sec(22, 12, 5, 9.5), _sec(28, 8, 3, 8.5)], "hull2")
	_box(d, Vector3(0, 11.2, -8.0), Vector3(8.0, 0.5, 3.0), "window")
	for side in [-1.0, 1.0]:
		_loft(d, [_sec(-34, 3, 4, -2.0, 17.0 * side), _sec(-26, 7, 8, -2.0, 18.5 * side), _sec(26, 8, 9, -2.0, 19.0 * side),
			_sec(34, 5, 6, -2.0, 18.0 * side)], "hull2", Transform3D.IDENTITY, {"greeble": 10})
		_light(d, Vector3(23.0 * side, -2.0, 30.0), "red" if side < 0 else "green", 0.8)
		var b := axes(Vector3(0, 0, 1), Vector3(0, 1, 0))
		_loft(d, [_sec(0, 14.0, 1.2), _sec(6.0, 8.0, 0.8, 0, 4.0)], "hull2", Transform3D(b, Vector3(12.0 * side, 7.0, 44.0)))
	_bell(d, Vector3.ZERO, [[61.0, 7.0], [65.0, 7.5], [69.0, 9.5], [73.0, 11.5]], "engine")
	d.drives.append({"pos": Vector3(0, 0, 73.0), "radius": 9.5})
	_box(d, Vector3(0, -9.0, -12.0), Vector3(3.2, 3.2, 108.0), "metal", true)
	_box(d, Vector3(0, -7.6, -12.0), Vector3(6.0, 1.4, 90.0), "hull2")
	_railgun(d, "keel", Vector3(0, -9.0, -67.0), Vector3.FORWARD, RAIL_KEEL, Vector3(0, -9.0, -12.0), Vector3(3.4, 3.4, 108), 280.0)
	_light(d, Vector3(0, 12.5, 12.0), "white", 0.8)
	_pdc_ring(d, hull, -44.0, ["left", "right"], 2.0)
	_pdc_ring(d, hull, 40.0, ["left", "right"], -2.0)
	_pdc(d, Vector3(0, 12.3, 16.0), Vector3.UP)
	_pdc(d, Vector3(0, -8.3, 40.0), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		for y in [0.5, -2.0, -4.5]:
			_tube(d, Vector3(18.5 * side, y, -35.0))
	_module(d, "cic", "cic", "CIC", Vector3(0, 2.0, -20.0), Vector3(8.0, 6.0, 10.0), 260.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Quarters", Vector3(0, 1.0, -4.0), Vector3(20.0, 10.0, 16.0), 320.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 14.0), Vector3(18.0, 10.0, 12.0), 320.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 30.0), Vector3(10.0, 9.0, 10.0), 340.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0, 51.0), Vector3(12.0, 11.0, 12.0), 380.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -56.0), Vector3(12.0, 6.0, 6.0), 130.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 59.0), Vector3(22.0, 12.0, 4.0), 130.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Array", Vector3(0, 11.0, 8.0), Vector3(8.0, 3.0, 12.0), 120.0, true, 10.0)
	_module(d, "magazine", "magazine", "Port Torpedo Magazine", Vector3(-18.0, -2.0, -2.0), Vector3(6.0, 7.0, 44.0), 180.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Magazine", Vector3(18.0, -2.0, -2.0), Vector3(6.0, 7.0, 44.0), 180.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 2.5, -18.0))
	_crew(d, "pilot", Vector3(1.5, 2.0, -23.0))
	_crew(d, "gunner", Vector3(-1.5, 2.0, -23.0))
	_crew(d, "engineer", Vector3(0, 1.0, 22.0))
	_crew(d, "engineer", Vector3(3.0, -2.0, 14.0))
	_crew(d, "crew", Vector3(-4.0, 1.0, -4.0))
	_crew(d, "crew", Vector3(4.0, 1.0, -2.0))
	_crew(d, "crew", Vector3(0, -3.0, 8.0))
	return d


# --- UNN Truman-class dreadnought --------------------------------------------

static func _truman() -> Dictionary:
	var d := _new_def("truman", "Truman-class Dreadnought", FACTION_UNN, "capital", 376.0)
	d.description = "One of the longest-serving hulls in UN history. Broad, heavily armored and armed with two Farren-pattern heavy railgun turrets."
	d.names = ["UNN Agatha King", "UNN Truman", "UNN Thomas Prince"]
	d.merge({"max_g": 5.0, "ang_accel": 0.06, "max_ang_vel": 0.13, "rcs_g": 0.15, "armor": 130.0,
		"structure": 13000.0, "torpedoes": 40, "mass_t": 200000.0})
	var hull := [
		_sec(-188, 10, 6, 0), _sec(-160, 50, 22, 0), _sec(-100, 78, 34, 0), _sec(0, 86, 40, 0),
		_sec(100, 80, 44, 3), _sec(160, 66, 42, 3), _sec(178, 50, 34, 0),
	]
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.4, "greeble": 200})
	_band(d, hull, -84.0, -76.0, "accent", 0.6)
	_band(d, hull, 58.0, 64.0, "accent", 0.6)
	# Command tower
	_loft(d, [_sec(10, 20, 8, 22), _sec(24, 26, 22, 30), _sec(92, 30, 22, 30), _sec(108, 22, 8, 24)], "hull2", Transform3D.IDENTITY, {"greeble": 30})
	_box(d, Vector3(0, 38, 30), Vector3(22, 5, 1.0), "window")
	# Ventral block
	_loft(d, [_sec(-70, 30, 6, -20), _sec(-50, 40, 10, -24), _sec(120, 46, 12, -26), _sec(140, 36, 8, -22)], "hull2", Transform3D.IDENTITY, {"greeble": 30})
	for side in [-1.0, 1.0]:
		_loft(d, [_sec(-50, 8, 10, 0, 44.0 * side), _sec(-30, 14, 16, 0, 48.0 * side), _sec(130, 16, 18, 1, 49.0 * side),
			_sec(150, 10, 12, 1, 46.0 * side)], "hull2", Transform3D.IDENTITY, {"greeble": 20})
		_light(d, Vector3(58.0 * side, 0, 140), "red" if side < 0 else "green", 2.0)
		var b := axes(Vector3(0, 0, 1), Vector3(0, 1, 0))
		_loft(d, [_sec(0, 50.0, 3.0), _sec(20.0, 26.0, 2.0, 0, 14.0)], "hull2", Transform3D(b, Vector3(30.0 * side, 22.0, 140.0)))
	_light(d, Vector3(0, 42, 60), "white", 2.0)
	_bell(d, Vector3.ZERO, [[176, 16], [184, 17], [194, 22], [206, 28]], "engine", Basis.IDENTITY, 20)
	d.drives.append({"pos": Vector3(0, 0, 206), "radius": 24.0})
	for sx in [-32.0, 32.0]:
		_bell(d, Vector3(sx, 0, 0), [[170, 5], [178, 6], [188, 9]], "engine", Basis.IDENTITY, 12)
		d.drives.append({"pos": Vector3(sx, 0, 188), "radius": 7.0})
	var te := hull_extent(hull, -95.0)
	_railgun(d, "turret", Vector3(0, te[1] * 0.5 + 1.0, -95.0), Vector3.UP, RAIL_HEAVY,
		Vector3(0, te[1] * 0.5 + 5.0, -95.0), Vector3(14, 10, 22), 480.0)
	var be := hull_extent(hull, -80.0)
	_railgun(d, "turret", Vector3(0, -be[1] * 0.5 - 1.0, -80.0), Vector3.DOWN, RAIL_HEAVY,
		Vector3(0, -be[1] * 0.5 - 5.0, -80.0), Vector3(14, 10, 22), 480.0)
	var zs := [-140.0, -40.0, 60.0, 140.0]
	for i in zs.size():
		_pdc_ring(d, hull, zs[i], ["left", "right"], 8.0 if i % 2 == 0 else -8.0)
	_pdc(d, Vector3(0, 19, -30), Vector3.UP)
	_pdc(d, Vector3(0, 42, 70), Vector3.UP)
	_pdc(d, Vector3(0, -32, 30), Vector3.DOWN)
	_pdc(d, Vector3(0, -24, 150), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		for y in [-8.0, 0.0, 8.0]:
			_tube(d, Vector3(40.0 * side, y, -120.0))
		_tube(d, Vector3(49.0 * side, 0.0, -52.0))
	_module(d, "cic", "cic", "Combat Information Center", Vector3(0, 2, -10), Vector3(20, 14, 30), 650.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fwd Crew Decks", Vector3(0, 4, -60), Vector3(56, 20, 50), 850.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Command Tower", Vector3(0, 30, 60), Vector3(26, 18, 70), 700.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 70), Vector3(56, 30, 40), 900.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 2, 118), Vector3(30, 28, 36), 1050.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0, 160), Vector3(40, 34, 30), 1150.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -165), Vector3(50, 20, 20), 380.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 172), Vector3(70, 40, 10), 380.0, true, 15.0)
	_module(d, "sensors", "sensors", "Primary Sensors", Vector3(0, 40, 50), Vector3(20, 6, 40), 330.0, true, 10.0)
	_module(d, "magazine", "magazine", "Fwd Torpedo Magazine", Vector3(0, -8, -115), Vector3(60, 14, 40), 650.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Flank Torpedo Magazines", Vector3(0, -2, -40), Vector3(96, 12, 24), 650.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 4, -8))
	_crew(d, "pilot", Vector3(4, 2, -18))
	_crew(d, "gunner", Vector3(-4, 2, -16))
	_crew(d, "gunner", Vector3(-6, 0, -4))
	_crew(d, "engineer", Vector3(0, 6, 108))
	_crew(d, "engineer", Vector3(10, -4, 70))
	_crew(d, "engineer", Vector3(-8, 2, 150))
	_crew(d, "crew", Vector3(0, 4, -60))
	_crew(d, "crew", Vector3(0, 30, 60))
	_crew(d, "crew", Vector3(-20, -6, 70))
	_crew(d, "crew", Vector3(20, -8, -110))
	_crew(d, "crew", Vector3(10, 2, 20))
	return d
