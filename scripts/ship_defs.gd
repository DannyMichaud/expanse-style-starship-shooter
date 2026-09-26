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
		"hull": Color(0.27, 0.27, 0.285),
		"hull2": Color(0.18, 0.18, 0.19),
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
const ROLE_LABEL := {"strike": "STRIKE", "escort": "ESCORT", "capital": "CAPITAL"}
const ROLE_HINT := {
	"strike": "Fast flanker — slip around the enemy line, point the ship and put a keel slug through the target.",
	"escort": "Screen the flagship with PDCs, add birds to fleet salvos and snipe with the keel gun.",
	"capital": "Anchor of the line — trade heavy turret fire at standoff range while escorts cover you.",
}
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
		"hollow": opts.get("hollow", false),
	})


static func _box(d: Dictionary, center: Vector3, size: Vector3, mat: String, collide := false, basis := Basis.IDENTITY) -> void:
	_loft(d, [_sec(-size.z * 0.5, size.x, size.y), _sec(size.z * 0.5, size.x, size.y)], mat,
		Transform3D(basis, center), {"chamfer": 0.0, "collide": collide})


## Round loft along the Z axis rotated by `basis`. rings: [[z, radius], ...]
static func _bell(d: Dictionary, center: Vector3, rings: Array, mat: String, basis := Basis.IDENTITY, sides := 16) -> void:
	var secs: Array = []
	for r in rings:
		secs.append(_sec(r[0], r[1] * 2.0, r[1] * 2.0))
	# Engine bells are open at the exit (last ring) so the nozzle reads as a nozzle.
	_loft(d, secs, mat, Transform3D(basis, center), {"round": sides, "collide": false, "hollow": mat == "engine"})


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


# --- Visual detail helpers (collide=false unless noted) -----------------------

const FACE_NORMALS := {"top": Vector3.UP, "bottom": Vector3.DOWN, "left": Vector3.LEFT, "right": Vector3.RIGHT}


## Point on the flat part of a chamfered loft face at z. t runs -1..1 across the
## flat span (x for top/bottom, y for left/right); `out` pushes along the normal.
static func hull_point(sections: Array, z: float, face: String, t := 0.0, chamfer := 0.3, out := 0.0) -> Vector3:
	var e := hull_extent(sections, z)
	var w: float = e[0] * 0.5
	var h: float = e[1] * 0.5
	var c: float = chamfer * minf(w, h)
	match face:
		"top":
			return Vector3(e[3] + t * (w - c), e[2] + h + out, z)
		"bottom":
			return Vector3(e[3] + t * (w - c), e[2] - h - out, z)
		"left":
			return Vector3(e[3] - w - out, e[2] + t * (h - c), z)
	return Vector3(e[3] + w + out, e[2] + t * (h - c), z)


## Midpoint of a chamfer facet at z (sx, sy = +-1 pick the corner).
static func hull_corner(sections: Array, z: float, sx: float, sy: float, chamfer := 0.3, out := 0.0) -> Vector3:
	var e := hull_extent(sections, z)
	var w: float = e[0] * 0.5
	var h: float = e[1] * 0.5
	var c: float = chamfer * minf(w, h)
	return Vector3(e[3] + sx * (w - c * 0.5 + out * 0.7071), e[2] + sy * (h - c * 0.5 + out * 0.7071), z)


## Section z-values of a loft strictly inside (z0, z1), bracketed by z0 and z1.
static func _knots(sections: Array, z0: float, z1: float) -> Array:
	var zs: Array = [z0]
	for s in sections:
		if s[0] > z0 + 0.01 and s[0] < z1 - 0.01:
			zs.append(s[0])
	zs.append(z1)
	return zs


## Thin box spanning p0 -> p1: `thick` along `normal`, `width` across.
static func _strip(d: Dictionary, p0: Vector3, p1: Vector3, normal: Vector3, thick: float, width: float, mat: String) -> void:
	var z := (p1 - p0).normalized()
	var x := (normal - z * normal.dot(z)).normalized()
	_box(d, (p0 + p1) * 0.5, Vector3(thick, width, p0.distance_to(p1)), mat, false, Basis(x, z.cross(x), z))


## Raised plate hugging one face of a loft between z0 and z1, spanning t0..t1
## across the face. Used for armor belts, deck plating and paint stripes.
static func _plate(d: Dictionary, sections: Array, z0: float, z1: float, face: String, t0: float, t1: float,
		thick: float, mat: String, chamfer := 0.3, collide := false) -> void:
	var secs: Array = []
	var n: Vector3 = FACE_NORMALS[face]
	for z in _knots(sections, z0, z1):
		var a := hull_point(sections, z, face, t0, chamfer, thick * 0.5 - 0.1)
		var b := hull_point(sections, z, face, t1, chamfer, thick * 0.5 - 0.1)
		var m := (a + b) * 0.5
		var span := a.distance_to(b)
		if absf(n.y) > 0.5:
			secs.append(_sec(z, span, thick, m.y, m.x))
		else:
			secs.append(_sec(z, thick, span, m.y, m.x))
	_loft(d, secs, mat, Transform3D.IDENTITY, {"chamfer": 0.35, "collide": collide})


## Superstructure deck rising from the top (dir=1) or bottom (dir=-1) of a loft.
## profile: [[z, width, rise], ...]. Returns its sections so tiers can stack.
static func _tier(d: Dictionary, sections: Array, profile: Array, dir: float, mat: String, opts := {}) -> Array:
	var secs: Array = []
	for p in profile:
		var e := hull_extent(sections, p[0])
		var base: float = e[2] + dir * e[1] * 0.5
		var sink: float = e[1] * 0.08 + 0.2
		var rise: float = p[2]
		secs.append(_sec(p[0], p[1], rise + sink, base + dir * (rise - sink) * 0.5, e[3]))
	_loft(d, secs, mat, Transform3D.IDENTITY, opts)
	return secs


## Fairing that fills from a loft's top/bottom out to a fixed y level (keel guns).
static func _fairing(d: Dictionary, sections: Array, z0: float, z1: float, width: float, y_level: float, mat: String) -> void:
	var secs: Array = []
	for z in _knots(sections, z0, z1):
		var e := hull_extent(sections, z)
		var dir := signf(y_level - e[2])
		var base: float = e[2] + dir * e[1] * 0.35
		secs.append(_sec(z, minf(width, e[0] * 0.8), absf(y_level - base), (y_level + base) * 0.5, e[3]))
	_loft(d, secs, mat, Transform3D.IDENTITY, {"chamfer": 0.35, "collide": false})


## Rows of lit windows along both flanks of a loft. rows: t values across the
## side face. Windows run in deck-like groups broken by bulkheads; the window
## material dashes each run into individual panes.
static func _windows(d: Dictionary, sections: Array, z0: float, z1: float, rows: Array, height := 0.8,
		chamfer := 0.3, salt := 0) -> void:
	var rng := RandomNumberGenerator.new()
	for ri in rows.size():
		for face in ["left", "right"]:
			rng.seed = hash(d.id) + salt * 101 + ri * 7
			var z := z0 + height * rng.randf_range(0.0, 4.0)
			while z < z1 - height:
				var run := minf(z1 - z, height * rng.randf_range(5.0, 24.0))
				var ks := _knots(sections, z, z + run)
				for k in ks.size() - 1:
					_strip(d, hull_point(sections, ks[k], face, rows[ri], chamfer), hull_point(sections, ks[k + 1], face, rows[ri], chamfer),
						FACE_NORMALS[face], maxf(0.12, height * 0.2), height, "windows")
				z += run + height * rng.randf_range(2.0, 9.0)


## Open lattice girder from p0 to p1: two rails `gap` apart along `side`, with
## zig-zag bracing every `pitch` meters. Exposed structure for UN hulls.
static func _truss(d: Dictionary, p0: Vector3, p1: Vector3, side: Vector3, gap: float, s: float, pitch: float,
		normal := Vector3.UP) -> void:
	var off := side.normalized() * gap
	_strip(d, p0, p1, normal, s, s, "hull2")
	_strip(d, p0 + off, p1 + off, normal, s, s, "hull2")
	var n := maxi(1, int(p0.distance_to(p1) / pitch))
	for i in n:
		var a := p0.lerp(p1, float(i) / n)
		var b := p0.lerp(p1, float(i + 1) / n)
		if i % 2 == 0:
			_strip(d, a, b + off, normal, s * 0.6, s * 0.6, "hull2")
		else:
			_strip(d, a + off, b, normal, s * 0.6, s * 0.6, "hull2")


## RCS thruster cluster: four small dark nozzle blocks on a base, facing `normal`.
static func _rcs(d: Dictionary, pos: Vector3, normal: Vector3, s: float) -> void:
	var y := normal.normalized()
	var ref := Vector3.BACK if absf(y.z) < 0.9 else Vector3.UP
	var z := (ref - y * ref.dot(y)).normalized()
	var b := Basis(y.cross(z), y, z)
	_box(d, pos, Vector3(1.7 * s, 0.6 * s, 1.7 * s), "hull2", false, b)
	for i in 4:
		var o := Vector3((float(i % 2) - 0.5) * 0.85 * s, 0.45 * s, (float(i / 2) - 0.5) * 0.85 * s)
		_box(d, pos + b * o, Vector3(0.5 * s, 0.4 * s, 0.5 * s), "dark", false, b)


## RCS clusters on the four faces of a loft at each z.
static func _rcs_ring(d: Dictionary, sections: Array, zs: Array, s: float, faces := ["top", "bottom", "left", "right"],
		chamfer := 0.3) -> void:
	for z in zs:
		for f in faces:
			_rcs(d, hull_point(sections, z, f, 0.0, chamfer), FACE_NORMALS[f], s)


## Antenna mast with a cross-yard, rising `height` along +Y (negative = down).
static func _mast(d: Dictionary, base: Vector3, height: float, s: float) -> void:
	var dir := signf(height)
	var hh := absf(height)
	_box(d, base + Vector3(0, dir * hh * 0.5, 0), Vector3(s, hh, s), "metal")
	_box(d, base + Vector3(0, dir * hh * 0.78, 0), Vector3(s * 7.0, s * 0.7, s * 0.7), "metal")
	_box(d, base + Vector3(0, dir * hh * 0.55, 0), Vector3(s * 0.7, s * 0.7, s * 4.0), "metal")


## Sensor dish facing `normal`.
static func _dish(d: Dictionary, pos: Vector3, normal: Vector3, r: float) -> void:
	var z := normal.normalized()
	var ref := Vector3.UP if absf(z.y) < 0.9 else Vector3.BACK
	var x := ref.cross(z).normalized()
	_bell(d, pos, [[0.0, r * 0.12], [r * 0.3, r * 0.14], [r * 0.4, r * 0.7], [r * 0.5, r]], "hull3", Basis(x, z.cross(x), z), 10)


## Hatch / door: a framed dark recess on a flank face (visual only).
static func _hatch(d: Dictionary, center: Vector3, normal: Vector3, w: float, h: float, frame := 0.6) -> void:
	var n := normal.normalized()
	var p0 := center + Vector3(0, 0, -w * 0.5)
	var p1 := center + Vector3(0, 0, w * 0.5)
	_strip(d, p0, p1, n, frame * 0.8, h + frame * 2.0, "hull3")
	_strip(d, p0 + Vector3(0, 0, frame) + n * frame * 0.3, p1 - Vector3(0, 0, frame) + n * frame * 0.3, n, frame * 0.4, h, "dark")


# --- MCRN Corvette-class light frigate (Tachi / Rocinante) -----------------

static func _corvette() -> Dictionary:
	var d := _new_def("corvette", "Corvette-class Light Frigate", FACTION_MCRN, "strike", 46.0)
	d.description = "Fast-attack light frigate with a keel-mounted railgun. Tall, narrow and brutally agile — the same class as the Tachi, later known as the Rocinante."
	d.names = ["MCRN Tachi", "MCRN Hecate", "MCRN Serrano"]
	d.merge({"max_g": 12.0, "ang_accel": 0.9, "max_ang_vel": 1.1, "rcs_g": 0.8, "armor": 32.0,
		"structure": 900.0, "torpedoes": 12, "mass_t": 1500.0, "ecm": 0.8})
	# Tall, narrow blade: pointed prow, slight waist amidships, deep stern.
	var hull := [
		_sec(-23, 0.6, 1.8, -1.2), _sec(-20, 2.8, 6.0, -0.4), _sec(-15, 4.6, 10.0, 0.4), _sec(-9, 5.6, 12.2, 0.6),
		_sec(-3, 5.4, 12.2, 0.6), _sec(3, 5.8, 12.8, 0.4), _sec(9, 6.6, 13.6, 0.4), _sec(16, 7.0, 12.8, 0.0),
		_sec(20, 6.0, 10.0, 0.0),
	]
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.38, "greeble": 30})
	# Dorsal ridge and the ops-deck hump on the top of the prow
	_loft(d, [_sec(-12, 1.6, 1.2, 6.2), _sec(-4, 2.4, 1.8, 7.2), _sec(14, 2.6, 1.8, 7.0), _sec(17, 1.6, 1.0, 6.4)], "hull2")
	_loft(d, [_sec(-20, 1.0, 0.4, 2.4), _sec(-17, 2.4, 1.4, 4.2), _sec(-12, 3.0, 1.6, 6.0), _sec(-6, 2.2, 1.0, 6.6)], "hull2",
		Transform3D.IDENTITY, {"chamfer": 0.35, "collide": false})
	_strip(d, Vector3(0, 4.95, -17.0), Vector3(0, 6.35, -13.2), Vector3(0, 1, -0.37), 0.14, 1.5, "window")
	# Armor plating: flank belts with a stepped aft course, bow chine plates
	for f in ["left", "right"]:
		_plate(d, hull, -13.0, 7.5, f, -0.62, 0.42, 0.28, "hull2", 0.38)
		_plate(d, hull, 9.5, 19.0, f, -0.75, 0.75, 0.3, "hull3", 0.38)
		_plate(d, hull, -21.0, -14.0, f, -0.2, 0.55, 0.22, "hull3", 0.38)
		_plate(d, hull, -9.5, -8.0, f, 0.46, 0.95, 0.24, "accent", 0.38)
	_band(d, hull, -9.5, -8.0, "accent")
	_band(d, hull, 12.0, 13.2, "accent")
	_windows(d, hull, -8.0, 7.0, [0.66], 0.32, 0.38)
	# Ventral keel fairing carrying the spinal railgun
	_fairing(d, hull, -19.5, 15.0, 1.6, -6.6, "hull2")
	# Aft swept wings (the Rocinante's "legs") and dorsal stabilizers
	for side in [-1.0, 1.0]:
		var b := axes(Vector3(0, 0, 1), Vector3(0.8 * side, -0.6, 0))
		_loft(d, [_sec(0, 12.0, 1.4), _sec(6.0, 7.5, 1.0, 0, 2.6), _sec(10.5, 3.8, 0.6, 0, 5.4)], "hull2",
			Transform3D(b, Vector3(2.7 * side, -4.2, 11.5)), {"chamfer": 0.3})
		var tip: Vector3 = Vector3(2.7 * side, -4.2, 11.5) + b * Vector3(5.4, 0, 10.5)
		_light(d, tip + Vector3(0.3 * side, 0, 0), "red" if side < 0 else "green", 0.35)
		var bt := axes(Vector3(0, 0, 1), Vector3(0.5 * side, 0.87, 0))
		_loft(d, [_sec(0, 8.0, 1.0), _sec(6.5, 3.0, 0.6, 0, 3.4)], "hull2", Transform3D(bt, Vector3(2.2 * side, 5.0, 13.2)),
			{"chamfer": 0.3})
	# Drive: collar and a big Epstein bell
	_bell(d, Vector3.ZERO, [[18.5, 3.4], [20.5, 3.5], [21.0, 3.1]], "hull2", Basis.IDENTITY, 16)
	_bell(d, Vector3.ZERO, [[20.5, 2.8], [22.0, 3.0], [24.0, 3.6], [25.8, 4.4], [27.0, 5.0]], "engine", Basis.IDENTITY, 20)
	d.drives.append({"pos": Vector3(0, 0, 27.0), "radius": 3.8})
	# Keel railgun
	_box(d, Vector3(0, -7.2, -1.5), Vector3(1.7, 1.7, 36.0), "metal", true)
	for z in [-14.0, -6.0, 2.0, 10.0]:
		_box(d, Vector3(0, -7.2, z), Vector3(2.1, 2.1, 1.0), "hull2")
	_bell(d, Vector3(0, -7.2, -19.5), [[-1.5, 1.1], [1.0, 1.1]], "metal", Basis.IDENTITY, 10)
	_railgun(d, "keel", Vector3(0, -7.2, -21.0), Vector3.FORWARD, RAIL_LIGHT, Vector3(0, -7.2, -1.5), Vector3(1.8, 1.8, 36), 140.0)
	# RCS, sensors, lights
	_rcs_ring(d, hull, [-17.5], 0.45, ["top", "left", "right"], 0.38)
	_rcs_ring(d, hull, [17.5], 0.5, ["left", "right", "bottom"], 0.38)
	_mast(d, Vector3(0, 7.8, 11.0), 2.2, 0.12)
	_dish(d, Vector3(0, 7.7, 5.0), Vector3(0, 1, 0.3), 0.9)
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
		"structure": 2800.0, "torpedoes": 20, "mass_t": 22000.0, "ecm": 0.7})
	# Sleek wedge prow into a tall midbody; torpedo sponsons along the flanks.
	var hull := [
		_sec(-60, 1.4, 3.0, -1.5), _sec(-52, 6.0, 11.0, -0.5), _sec(-40, 10.5, 18.0, 0.5), _sec(-26, 13.0, 22.0, 1.0),
		_sec(-8, 14.0, 24.5, 1.0), _sec(10, 15.0, 26.0, 1.0), _sec(32, 16.0, 24.0, 0.0), _sec(48, 14.0, 18.0, 0.0),
		_sec(54, 10.0, 12.0, 0.0),
	]
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": 0.36, "greeble": 70})
	for f in ["left", "right"]:
		_plate(d, hull, -50.0, -34.0, f, -0.3, 0.6, 0.35, "hull3", 0.36)
		_plate(d, hull, -30.0, 30.0, f, -0.62, 0.3, 0.4, "hull2", 0.36)
		_plate(d, hull, 36.0, 52.0, f, -0.8, 0.8, 0.45, "hull3", 0.36)
	for f in ["top", "bottom"]:
		_plate(d, hull, -46.0, -20.0, f, -0.9, 0.9, 0.35, "hull2", 0.36)
	_band(d, hull, -33.0, -30.0, "accent")
	_band(d, hull, 24.0, 27.0, "accent")
	_windows(d, hull, -34.0, 30.0, [0.62], 0.42, 0.36)
	for side in [-1.0, 1.0]:
		var sp := [_sec(-24.5, 4.5, 6.0, -2.0, 9.5 * side), _sec(-18, 5.5, 8.0, -2.0, 10.0 * side),
			_sec(22, 6.0, 9.0, -2.0, 10.5 * side), _sec(28, 4.0, 6.0, -2.0, 9.5 * side)]
		_loft(d, sp, "hull2", Transform3D.IDENTITY, {"greeble": 10})
		_plate(d, sp, -12.0, -9.5, "left" if side < 0 else "right", -1.0, 1.0, 0.2, "accent", 0.22)
		for y in [-0.5, -3.5]:
			_box(d, Vector3(10.0 * side, y, -24.6), Vector3(2.0, 1.8, 0.3), "dark")
		# Swept aft fins: lower "legs" and upper stabilizers
		var b := axes(Vector3(0, 0, 1), Vector3(0.55 * side, -0.83, 0))
		_loft(d, [_sec(0, 18.0, 1.8), _sec(9.0, 10.0, 1.2, 0, 4.0), _sec(14.0, 5.0, 0.8, 0, 7.5)], "hull2",
			Transform3D(b, Vector3(4.5 * side, -9.0, 39.0)))
		var bt := axes(Vector3(0, 0, 1), Vector3(0.6 * side, 0.8, 0))
		_loft(d, [_sec(0, 11.0, 1.2), _sec(7.0, 4.0, 0.8, 0, 4.0)], "hull2", Transform3D(bt, Vector3(4.5 * side, 9.0, 42.0)),
			{"collide": false})
	# Dorsal superstructure: two stepped decks with the bridge forward
	var deck := _tier(d, hull, [[-24, 6.0, 1.0], [-14, 9.0, 3.5], [-8, 9.0, 3.5], [10, 9.5, 3.5], [22, 9.5, 3.5], [30, 6.0, 1.0]], 1.0, "hull2", {"greeble": 12})
	var bridge := _tier(d, deck, [[-12, 5.0, 0.6], [-8, 7.0, 2.2], [0, 7.0, 2.2], [5, 5.0, 0.6]], 1.0, "hull3", {"collide": false})
	_strip(d, hull_point(bridge, -11.4, "top", 0.0, 0.22, 0.05), hull_point(bridge, -8.6, "top", 0.0, 0.22, 0.05),
		Vector3(0, 1, -0.5), 0.15, 4.2, "window")
	_windows(d, deck, -12.0, 20.0, [0.1], 0.45, 0.22, 3)
	_mast(d, hull_point(bridge, -3.0, "top"), 4.0, 0.2)
	_dish(d, hull_point(deck, 16.0, "top"), Vector3(0, 1, 0.4), 1.6)
	# Ventral keel fairing and spinal railgun
	_fairing(d, hull, -56.0, 42.0, 3.0, -13.0, "hull2")
	_bell(d, Vector3.ZERO, [[52.0, 6.4], [55.0, 6.6], [56.0, 6.0]], "hull2", Basis.IDENTITY, 18)
	_bell(d, Vector3.ZERO, [[55.0, 5.4], [57.0, 5.8], [60.0, 7.0], [63.0, 8.4], [65.0, 9.2]], "engine", Basis.IDENTITY, 20)
	d.drives.append({"pos": Vector3(0, 0, 65.0), "radius": 7.5})
	_box(d, Vector3(0, -13.8, -6.0), Vector3(3.2, 3.2, 100.0), "metal", true)
	for z in [-44.0, -28.0, -12.0, 4.0, 20.0, 36.0]:
		_box(d, Vector3(0, -13.8, z), Vector3(4.0, 4.0, 1.6), "hull2")
	_rcs_ring(d, hull, [-47.0], 1.0, ["top", "bottom", "left", "right"], 0.36)
	_rcs_ring(d, hull, [46.0], 1.1, ["top", "left", "right"], 0.36)
	_railgun(d, "keel", Vector3(0, -13.8, -57.0), Vector3.FORWARD, RAIL_KEEL, Vector3(0, -13.8, -6.0), Vector3(3.4, 3.4, 100), 260.0)
	_light(d, Vector3(-8.4, 1, 40), "red", 0.8)
	_light(d, Vector3(8.4, 1, 40), "green", 0.8)
	_light(d, hull_point(bridge, 2.0, "top", 0.0, 0.22, 0.4), "white", 0.8)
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
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 24.0), Vector3(8.0, 9.0, 9.0), 430.0, false, 60.0)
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
		"structure": 14000.0, "torpedoes": 48, "mass_t": 250000.0, "ecm": 0.7})
	# Long angular prow flowing into a taller armored citadel amidships.
	var hull := [
		_sec(-237, 6, 12, -7), _sec(-215, 28, 50, -4), _sec(-190, 38, 70, -6), _sec(-150, 50, 80, -6),
		_sec(-110, 60, 98, 0), _sec(-40, 66, 108, 2), _sec(60, 70, 114, 4), _sec(150, 72, 114, 4),
		_sec(196, 66, 96, 0), _sec(226, 54, 74, 0),
	]
	var ch := 0.34
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 200})
	# Dorsal citadel and bridge tower; ventral chin and keel superstructure
	var citadel := _tier(d, hull, [[-80, 28, 1], [-64, 44, 18], [-40, 46, 20], [60, 50, 22], [150, 52, 22],
		[178, 40, 10], [192, 28, 1]], 1.0, "hull2", {"greeble": 50})
	var tower := _tier(d, citadel, [[-46, 16, 1], [-36, 26, 10], [30, 28, 10], [46, 18, 2]], 1.0, "hull", {"greeble": 12})
	var chin := _tier(d, hull, [[-186, 16, 1], [-170, 36, 8], [-128, 40, 8], [-114, 24, 1]], -1.0, "hull2", {"greeble": 10})
	var keel := _tier(d, hull, [[-70, 14, 1], [-52, 26, 12], [150, 30, 14], [182, 24, 8], [196, 14, 1]], -1.0, "hull2",
		{"greeble": 40})
	# Armor: flank belt, forward torpedo shoulders, prow deck plating, plate courses
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		_plate(d, hull, -100.0, 188.0, f, -0.3, 0.3, 6.0, "hull2", ch, true)
		_plate(d, hull, -212.0, -120.0, f, 0.18, 0.62, 1.4, "hull3", ch)
		_plate(d, hull, -226.0, -196.0, f, -0.12, 0.12, 1.0, "accent", ch)
		var sh := [_sec(-151, 13, 46, 0, 30.5 * side), _sec(-124, 13, 48, 0, 33.5 * side), _sec(-98, 8, 34, 0, 33.0 * side)]
		_loft(d, sh, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 8})
		for y in [-18.0, 0.0, 18.0]:
			_box(d, Vector3(33.0 * side, y, -151.4), Vector3(6.0, 6.0, 0.8), "dark")
		_box(d, Vector3(21.0 * side, 29.0, -164.0), Vector3(6.0, 6.0, 12.0), "hull2")
		_box(d, Vector3(21.0 * side, 29.0, -170.2), Vector3(4.4, 4.4, 0.6), "dark")
		# Hangar doors below the belt, with guide lights
		var dp := hull_point(hull, 40.0, f, -0.62, ch, 0.2)
		_hatch(d, dp, Vector3(side, 0, 0), 46.0, 18.0, 1.4)
		for dz in [-24.0, 24.0]:
			_light(d, dp + Vector3(side * 1.4, 10.5, dz), "white", 1.4)
		# Aft fins
		var b := axes(Vector3(0, 0, 1), Vector3(side, -0.35, 0))
		_loft(d, [_sec(0, 70.0, 6.0), _sec(28.0, 36.0, 3.0, 0, 16.0)], "hull2", Transform3D(b, Vector3(34.0 * side, -20.0, 180.0)))
		_light(d, Vector3(60.0 * side, -30.0, 190.0), "red" if side < 0 else "green", 2.5)
	for f in ["top", "bottom"]:
		_plate(d, hull, -222.0, -118.0, f, -0.85, 0.85, 1.6, "hull2", ch)
	for z in [-200.0, -170.0, -100.0, 0.0, 100.0, 200.0]:
		_band(d, hull, z, z + 6.0, "hull3", 1.0)
	_band(d, hull, -130.0, -118.0, "accent", 1.6)
	_band(d, citadel, 60.0, 72.0, "accent", 1.2)
	_band(d, hull, 60.0, 72.0, "accent", 1.6)
	_band(d, hull, 176.0, 184.0, "accent", 1.6)
	# Lit decks
	_windows(d, hull, -212.0, -160.0, [0.76], 1.0, ch, 1)
	_windows(d, hull, -96.0, 186.0, [0.5, 0.74], 1.0, ch, 2)
	_windows(d, citadel, -52.0, 170.0, [0.15], 1.0, 0.22, 3)
	_windows(d, tower, -30.0, 40.0, [0.3], 1.0, 0.22, 4)
	# Bridge glazing on the tower front
	_strip(d, hull_point(tower, -43.0, "top", 0.0, 0.22, 0.1), hull_point(tower, -36.0, "top", 0.0, 0.22, 0.1),
		Vector3(0, 1, -0.9), 0.4, 16.0, "window")
	# Sensors and antennas
	_mast(d, hull_point(tower, 22.0, "top"), 18.0, 0.8)
	_mast(d, hull_point(tower, 8.0, "top", 0.6), 10.0, 0.6)
	_dish(d, hull_point(citadel, 120.0, "top", -0.5), Vector3(0, 1, 0.5), 7.0)
	_dish(d, hull_point(citadel, 100.0, "top", 0.5), Vector3(0.3, 1, -0.3), 5.0)
	_dish(d, hull_point(keel, 120.0, "bottom"), Vector3(0, -1, 0.3), 6.0)
	_rcs_ring(d, hull, [-205.0], 3.0, ["top", "bottom", "left", "right"], ch)
	_rcs_ring(d, hull, [205.0], 3.5, ["top", "bottom", "left", "right"], ch)
	# Drives: one main bell and four auxiliaries
	_bell(d, Vector3.ZERO, [[220, 30], [228, 31], [230, 27]], "hull2", Basis.IDENTITY, 24)
	_bell(d, Vector3.ZERO, [[226, 21], [236, 23], [248, 28], [258, 33], [266, 37]], "engine", Basis.IDENTITY, 24)
	d.drives.append({"pos": Vector3(0, 0, 266), "radius": 30.0})
	for p in [Vector3(26, 28, 0), Vector3(-26, 28, 0), Vector3(26, -28, 0), Vector3(-26, -28, 0)]:
		_bell(d, Vector3(p.x, p.y, 0), [[218, 7], [226, 7.5], [227, 6]], "hull2", Basis.IDENTITY, 12)
		_bell(d, Vector3(p.x, p.y, 0), [[222, 5], [232, 6], [244, 10]], "engine", Basis.IDENTITY, 12)
		d.drives.append({"pos": Vector3(p.x, p.y, 244), "radius": 8.0})
	_light(d, hull_point(tower, 30.0, "top", 0.0, 0.22, 1.0), "white", 2.5)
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
	_pdc(d, hull_point(citadel, -60.0, "top", 0.0, 0.22, 0.3), Vector3.UP)
	_pdc(d, hull_point(citadel, 110.0, "top", 0.0, 0.22, 0.3), Vector3.UP)
	_pdc(d, hull_point(keel, 20.0, "bottom", 0.0, 0.22, 0.3), Vector3.DOWN)
	_pdc(d, hull_point(keel, 140.0, "bottom", 0.0, 0.22, 0.3), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		_pdc(d, hull_corner(hull, -190.0, side, 1.0, ch, 0.3), Vector3(0.5 * side, 0.7, -0.4))
	_pdc(d, hull_point(hull, -150.0, "top", 0.0, ch, 1.9), Vector3.UP)
	_pdc(d, hull_point(chin, -150.0, "bottom", 0.0, 0.22, 0.3), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		for y in [-18.0, 0.0, 18.0]:
			_tube(d, Vector3(33.0 * side, y, -152.0))
		_tube(d, Vector3(21.0 * side, 29.0, -171.0))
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
		"structure": 3000.0, "torpedoes": 24, "mass_t": 26000.0, "ecm": 0.75})
	# Broad, blocky hull with a squared armored nose and exposed framing.
	var hull := [
		_sec(-70, 10.0, 4.0, -0.5), _sec(-62, 22.0, 9.0, 0.0), _sec(-40, 28.0, 13.0, 0.0), _sec(-20, 30.0, 14.0, 0.5),
		_sec(15, 32.0, 16.0, 0.5), _sec(50, 28.0, 16.0, 0.0), _sec(62, 20.0, 12.0, 0.0),
	]
	var ch := 0.3
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 70})
	# Armored nose cap and deck plating
	for f in ["top", "bottom"]:
		_plate(d, hull, -68.0, -44.0, f, -0.95, 0.95, 0.6, "hull3", ch)
		_plate(d, hull, -38.0, 44.0, f, -0.95, -0.55, 0.4, "hull2", ch)
		_plate(d, hull, -38.0, 44.0, f, 0.55, 0.95, 0.4, "hull2", ch)
	for f in ["left", "right"]:
		_plate(d, hull, -66.0, -44.0, f, -0.9, 0.9, 0.5, "hull3", ch)
		_plate(d, hull, -60.0, -46.0, f, -0.25, 0.1, 0.55, "accent", ch)
	# External frame ribs
	for z in [-36.0, -24.0, -12.0, 0.0, 12.0, 24.0, 36.0, 48.0]:
		_band(d, hull, z, z + 1.4, "hull2", 0.7)
	_band(d, hull, -30.0, -26.0, "accent", 0.9)
	_band(d, hull, 40.0, 43.0, "accent", 0.9)
	_windows(d, hull, -42.0, 44.0, [0.55], 0.5, ch)
	# Dorsal command deck
	var deck := _tier(d, hull, [[-16, 8.0, 0.5], [-8, 12.0, 3.5], [22, 12.0, 3.5], [28, 8.0, 1.0]], 1.0, "hull2", {"greeble": 8})
	_strip(d, hull_point(deck, -12.0, "top", 0.0, 0.22, 0.05), hull_point(deck, -9.5, "top", 0.0, 0.22, 0.05),
		Vector3(0, 1, -0.4), 0.15, 5.0, "window")
	_windows(d, deck, -6.0, 20.0, [0.1], 0.45, 0.22, 2)
	_mast(d, hull_point(deck, 20.0, "top"), 5.0, 0.22)
	_dish(d, hull_point(deck, 2.0, "top", 0.6), Vector3(0.2, 1, -0.3), 1.6)
	# Exposed girders along the dorsal shoulders
	for side in [-1.0, 1.0]:
		_truss(d, hull_point(hull, -40.0, "top", 0.72 * side, ch, 0.5), hull_point(hull, 46.0, "top", 0.72 * side, ch, 0.5),
			Vector3.UP, 1.8, 0.55, 5.0, Vector3(side, 0, 0))
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var pod := [_sec(-35.5, 6.0, 8.0, -2.0, 18.5 * side), _sec(-30, 7.5, 9.0, -2.0, 19.0 * side),
			_sec(26, 8.0, 9.0, -2.0, 19.0 * side), _sec(34, 5.0, 6.0, -2.0, 18.0 * side)]
		_loft(d, pod, "hull2", Transform3D.IDENTITY, {"greeble": 10})
		_plate(d, pod, -29.0, 25.0, f, 0.35, 0.75, 0.25, "accent", 0.22)
		_plate(d, pod, -29.0, 25.0, "top", -0.8, 0.8, 0.3, "hull3", 0.22)
		for y in [0.5, -2.0, -4.5]:
			_box(d, Vector3(18.5 * side, y, -35.6), Vector3(2.4, 1.8, 0.3), "dark")
		# Pod pylons
		for z in [-20.0, 0.0, 20.0]:
			_box(d, Vector3(16.5 * side, -6.8, z), Vector3(3.0, 1.2, 2.0), "metal")
		_light(d, Vector3(23.0 * side, -2.0, 30.0), "red" if side < 0 else "green", 0.8)
		# Dorsal radiator fins
		var b := axes(Vector3(0, 0, 1), Vector3(0, 1, 0))
		_loft(d, [_sec(0, 14.0, 1.2), _sec(6.0, 8.0, 0.8, 0, 4.0)], "hull2", Transform3D(b, Vector3(12.0 * side, 7.0, 44.0)))
	_rcs_ring(d, hull, [-58.0], 1.1, ["top", "bottom", "left", "right"], ch)
	_rcs_ring(d, hull, [56.0], 1.2, ["top", "bottom", "left", "right"], ch)
	_bell(d, Vector3.ZERO, [[59.0, 8.2], [62.5, 8.4], [63.5, 7.5]], "hull2", Basis.IDENTITY, 18)
	_bell(d, Vector3.ZERO, [[61.0, 7.0], [65.0, 7.5], [69.0, 9.5], [73.0, 11.5]], "engine", Basis.IDENTITY, 20)
	d.drives.append({"pos": Vector3(0, 0, 73.0), "radius": 9.5})
	_box(d, Vector3(0, -9.0, -12.0), Vector3(3.2, 3.2, 108.0), "metal", true)
	_fairing(d, hull, -64.0, 42.0, 6.0, -7.6, "hull2")
	_railgun(d, "keel", Vector3(0, -9.0, -67.0), Vector3.FORWARD, RAIL_KEEL, Vector3(0, -9.0, -12.0), Vector3(3.4, 3.4, 108), 280.0)
	_light(d, hull_point(deck, 12.0, "top", 0.0, 0.22, 0.4), "white", 0.8)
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
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 30.0), Vector3(10.0, 9.0, 10.0), 440.0, false, 60.0)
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
		"structure": 17000.0, "torpedoes": 40, "mass_t": 200000.0, "ecm": 0.8})
	# Broad armored forward block, a narrower waist with outboard magazine pods
	# on exposed pylons, and a stepped command tower amidships.
	var hull := [
		_sec(-188, 30, 8, -1), _sec(-176, 66, 22, 0), _sec(-150, 84, 34, 0), _sec(-70, 86, 38, 0),
		_sec(-44, 74, 36, 0), _sec(100, 76, 42, 3), _sec(160, 66, 42, 3), _sec(178, 50, 34, 0),
	]
	var ch := 0.3
	_loft(d, hull, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 190})
	var base := _tier(d, hull, [[4, 30, 1], [16, 44, 8], [110, 46, 8], [124, 34, 1]], 1.0, "hull2", {"greeble": 20})
	var tower := _tier(d, base, [[20, 20, 1], [30, 28, 11], [92, 30, 11], [104, 22, 2]], 1.0, "hull", {"greeble": 16})
	var bridge := _tier(d, tower, [[28, 16, 1], [34, 22, 5], [52, 22, 5], [58, 16, 1]], 1.0, "hull3", {"collide": false})
	var ventral := _tier(d, hull, [[-70, 30, 1], [-54, 40, 12], [150, 46, 12], [168, 36, 2]], -1.0, "hull2", {"greeble": 30})
	# Forward armor glacis, flank stripes, ribbing
	for f in ["top", "bottom"]:
		_plate(d, hull, -176.0, -74.0, f, -0.92, 0.92, 1.6, "hull3", ch)
		_plate(d, hull, -160.0, -152.0, f, -0.92, 0.92, 2.0, "accent", ch)
	for f in ["left", "right"]:
		_plate(d, hull, -172.0, -76.0, f, -0.85, 0.85, 1.2, "hull3", ch)
		_plate(d, hull, -40.0, 150.0, f, 0.12, 0.26, 0.6, "accent", ch)
	for z in [-30.0, -10.0, 10.0, 30.0, 50.0, 70.0, 90.0, 110.0, 130.0, 150.0]:
		_band(d, hull, z, z + 3.0, "hull2", 1.4)
	_band(d, hull, -84.0, -76.0, "accent", 3.4)
	_band(d, hull, 58.0, 64.0, "accent", 1.6)
	_windows(d, hull, -168.0, -80.0, [0.35, 0.62], 1.0, ch, 1)
	_windows(d, hull, -40.0, 160.0, [0.5, 0.72], 1.0, ch, 2)
	_windows(d, base, 20.0, 108.0, [0.0], 1.0, 0.22, 3)
	_windows(d, tower, 32.0, 92.0, [-0.4, 0.1, 0.55], 1.0, 0.22, 4)
	_strip(d, hull_point(bridge, 30.6, "top", 0.0, 0.22, 0.1), hull_point(bridge, 33.4, "top", 0.0, 0.22, 0.1),
		Vector3(0, 1, -0.8), 0.3, 13.0, "window")
	_mast(d, hull_point(tower, 80.0, "top"), 14.0, 0.6)
	_mast(d, hull_point(bridge, 44.0, "top"), 8.0, 0.4)
	_dish(d, hull_point(tower, 66.0, "top", 0.6), Vector3(0.3, 1, -0.2), 4.0)
	_dish(d, hull_point(ventral, 100.0, "bottom", 0.5), Vector3(0, -1, 0.3), 5.0)
	# Exposed dorsal girders
	for side in [-1.0, 1.0]:
		_truss(d, hull_point(hull, -40.0, "top", 0.8 * side, ch, 0.8), hull_point(hull, 160.0, "top", 0.8 * side, ch, 0.8),
			Vector3.UP, 4.0, 1.2, 12.0, Vector3(side, 0, 0))
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var pod := [_sec(-54, 10, 14, 0, 44.0 * side), _sec(-40, 14, 16, 0, 47.0 * side), _sec(130, 16, 18, 1, 49.0 * side),
			_sec(150, 10, 12, 1, 46.0 * side)]
		_loft(d, pod, "hull2", Transform3D.IDENTITY, {"greeble": 20})
		_plate(d, pod, -36.0, 126.0, f, 0.3, 0.7, 0.6, "accent", 0.22)
		_plate(d, pod, -36.0, 126.0, "top", -0.8, 0.8, 0.8, "hull3", 0.22)
		for z in [-30.0, 10.0, 50.0, 90.0, 120.0]:
			_box(d, Vector3(40.0 * side, 0.0, z), Vector3(8.0, 5.0, 6.0), "hull2")
		_box(d, Vector3(46.0 * side, 0.0, -54.4), Vector3(3.4, 3.4, 0.6), "dark")
		_light(d, hull_point(pod, 140.0, f, 0.0, 0.22, 0.4), "red" if side < 0 else "green", 2.0)
		# Radiator fins and aft drive nacelles
		var b := axes(Vector3(0, 0, 1), Vector3(0, 1, 0))
		_loft(d, [_sec(0, 50.0, 3.0), _sec(20.0, 26.0, 2.0, 0, 14.0)], "hull2", Transform3D(b, Vector3(30.0 * side, 22.0, 140.0)))
		_loft(d, [_sec(150, 10, 12, 0, 28.0 * side), _sec(158, 14, 16, 0, 31.0 * side), _sec(172, 14, 16, 0, 32.0 * side)],
			"hull2", Transform3D.IDENTITY, {"collide": false})
	_rcs_ring(d, hull, [-170.0], 3.0, ["top", "bottom", "left", "right"], ch)
	_rcs_ring(d, hull, [168.0], 3.2, ["top", "bottom", "left", "right"], ch)
	_light(d, hull_point(tower, 70.0, "top", 0.0, 0.22, 1.0), "white", 2.0)
	_bell(d, Vector3.ZERO, [[172, 21], [180, 22], [181, 19]], "hull2", Basis.IDENTITY, 24)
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
	var zs := [-140.0, -40.0, 60.0, 100.0, 140.0]
	for i in zs.size():
		_pdc_ring(d, hull, zs[i], ["left", "right"], 8.0 if i % 2 == 0 else -8.0)
	_pdc(d, Vector3(0, 19, -30), Vector3.UP)
	_pdc(d, hull_point(tower, 70.0, "top", 0.0, 0.22, 0.3), Vector3.UP)
	_pdc(d, hull_point(ventral, 30.0, "bottom", 0.0, 0.22, 0.3), Vector3.DOWN)
	_pdc(d, hull_point(ventral, 150.0, "bottom", 0.0, 0.22, 0.3), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		for y in [-8.0, 0.0, 8.0]:
			_tube(d, Vector3(40.0 * side, y, -120.0))
		_tube(d, Vector3(46.0 * side, 0.0, -55.0))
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
