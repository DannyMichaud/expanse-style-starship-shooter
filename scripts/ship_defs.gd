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
		# Near-black armor with orange livery and white lettering.
		"hull": Color(0.19, 0.19, 0.2),
		"hull2": Color(0.1, 0.1, 0.105),
		"accent": Color(0.74, 0.27, 0.08),
		"stripe": Color(0.42, 0.24, 0.14),   # copper trim
		"text": Color(0.84, 0.84, 0.8),
		"greebles": ["hull2", "hull", "metal"],
	},
	"UNN": {
		"name": "United Nations Navy",
		"short": "UNN",
		"hud_color": Color(0.4, 0.7, 1.0),
		# Pale grey plating, UN-blue panels and yellow hazard banding.
		"hull": Color(0.62, 0.63, 0.65),
		"hull2": Color(0.34, 0.35, 0.37),
		"accent": Color(0.22, 0.4, 0.68),
		"stripe": Color(0.86, 0.63, 0.12),
		"text": Color(0.1, 0.14, 0.22),
		"greebles": ["hull2", "hull3", "metal"],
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


## Name for the `k`-th ship of a class in a fleet; once the class's names run
## out they repeat with a roman-numeral suffix.
static func ship_name(def: Dictionary, k: int) -> String:
	var names: Array = def.names
	var gen := k / names.size()
	var base: String = names[k % names.size()]
	return base if gen == 0 else "%s %s" % [base, ["II", "III", "IV", "V", "VI", "VII", "VIII"][mini(gen - 1, 6)]]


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
		"hollow": opts.get("hollow", false), "open": opts.get("open", false),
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


## Open, double-sided round band (nozzle reinforcing rings, collars).
static func _ring(d: Dictionary, center: Vector3, rings: Array, mat: String, basis := Basis.IDENTITY, sides := 16) -> void:
	var secs: Array = []
	for r in rings:
		secs.append(_sec(r[0], r[1] * 2.0, r[1] * 2.0))
	_loft(d, secs, mat, Transform3D(basis, center), {"round": sides, "collide": false, "hollow": true, "open": true})


## Swept blade fin rooted at `base`, reaching `span` meters along `dir`: `chord`
## long at the root (in the plane of `dir` and the ship axis), tapering to a point.
static func _fin(d: Dictionary, base: Vector3, dir: Vector3, span: float, chord: float, thick: float, mat: String) -> void:
	var fb := axes(Vector3.BACK, dir)
	_loft(d, [_sec(0.0, chord, thick), _sec(span * 0.7, chord * 0.35, thick * 0.7, 0, chord * 0.2),
		_sec(span, 0.6, thick * 0.4, 0, chord * 0.3)], mat, Transform3D(fb, base), {"chamfer": 0.0, "collide": false})


## Paint band hugging a hull loft between z0 and z1.
static func _band(d: Dictionary, sections: Array, z0: float, z1: float, mat: String, inflate := 0.25, chamfer := 0.3) -> void:
	var a := hull_extent(sections, z0)
	var b := hull_extent(sections, z1)
	_loft(d, [_sec(z0, a[0] + inflate, a[1] + inflate, a[2], a[3]), _sec(z1, b[0] + inflate, b[1] + inflate, b[2], b[3])],
		mat, Transform3D.IDENTITY, {"chamfer": chamfer, "collide": false})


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
	var s: float = clampf(d.length * 0.012, 1.2, 4.0)
	# "scale": size of the turret model built on this mount.
	d.pdcs.append({"pos": pos, "normal": normal.normalized(), "module": id, "scale": s * 1.1})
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
	r["scale"] = module_size.x / 1.1 * 0.85   # turret model size (turret mounts only)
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

const FACE_NORMALS := {
	"top": Vector3.UP, "bottom": Vector3.DOWN, "left": Vector3.LEFT, "right": Vector3.RIGHT,
	# Chamfer facets of an octagonal loft (45 degrees: equal chamfer legs).
	"top_left": Vector3(-0.70710678, 0.70710678, 0), "top_right": Vector3(0.70710678, 0.70710678, 0),
	"bottom_left": Vector3(-0.70710678, -0.70710678, 0), "bottom_right": Vector3(0.70710678, -0.70710678, 0),
}


## Point on the flat part of a chamfered loft face at z. t runs -1..1 across the
## flat span (x for top/bottom, y for left/right; for a chamfer facet from its
## top/bottom edge to its side edge); `out` pushes along the face normal.
static func hull_point(sections: Array, z: float, face: String, t := 0.0, chamfer := 0.3, out := 0.0) -> Vector3:
	var e := hull_extent(sections, z)
	var w: float = e[0] * 0.5
	var h: float = e[1] * 0.5
	var c: float = chamfer * minf(w, h)
	var n: Vector3 = FACE_NORMALS[face]
	match face:
		"top":
			return Vector3(e[3] + t * (w - c), e[2] + h + out, z)
		"bottom":
			return Vector3(e[3] + t * (w - c), e[2] - h - out, z)
		"left":
			return Vector3(e[3] - w - out, e[2] + t * (h - c), z)
		"right":
			return Vector3(e[3] + w + out, e[2] + t * (h - c), z)
	var sx := signf(n.x)
	var sy := signf(n.y)
	var a := Vector3(e[3] + sx * (w - c), e[2] + sy * h, z)
	var b := Vector3(e[3] + sx * w, e[2] + sy * (h - c), z)
	return (a + b) * 0.5 + (b - a) * 0.5 * t + n * out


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


## Raised plate hugging one face (or chamfer facet) of a loft between z0 and
## z1, spanning t0..t1 across the face. Used for armor, deck plating and paint.
static func _plate(d: Dictionary, sections: Array, z0: float, z1: float, face: String, t0: float, t1: float,
		thick: float, mat: String, chamfer := 0.3, collide := false) -> void:
	var n: Vector3 = FACE_NORMALS[face]
	# Build in a frame rotated about Z so the face normal is local +Y.
	var rot := Basis(Vector3.BACK, atan2(-n.x, n.y))
	var inv := rot.inverse()
	var secs: Array = []
	for z in _knots(sections, z0, z1):
		var a := inv * hull_point(sections, z, face, t0, chamfer, thick * 0.5 - 0.1)
		var b := inv * hull_point(sections, z, face, t1, chamfer, thick * 0.5 - 0.1)
		var m := (a + b) * 0.5
		secs.append(_sec(z, absf(b.x - a.x), thick, m.y, m.x))
	_loft(d, secs, mat, Transform3D(rot, Vector3.ZERO), {"chamfer": 0.35, "collide": collide})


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


## Stroke glyphs on a 3x5 grid, as flat [x0, y0, x1, y1, ...] segment lists.
const GLYPHS := {
	"A": [0, 0, 0, 5, 0, 5, 3, 5, 3, 5, 3, 0, 0, 2.5, 3, 2.5],
	"C": [3, 5, 0, 5, 0, 5, 0, 0, 0, 0, 3, 0],
	"D": [0, 0, 0, 5, 0, 5, 2, 5, 2, 5, 3, 4, 3, 4, 3, 1, 3, 1, 2, 0, 2, 0, 0, 0],
	"E": [3, 5, 0, 5, 0, 5, 0, 0, 0, 0, 3, 0, 0, 2.5, 2, 2.5],
	"G": [3, 5, 0, 5, 0, 5, 0, 0, 0, 0, 3, 0, 3, 0, 3, 2.5, 3, 2.5, 1.5, 2.5],
	"H": [0, 0, 0, 5, 3, 0, 3, 5, 0, 2.5, 3, 2.5],
	"I": [1.5, 0, 1.5, 5],
	"K": [0, 0, 0, 5, 0, 2, 3, 5, 1, 3, 3, 0],
	"M": [0, 0, 0, 5, 0, 5, 1.5, 2.5, 1.5, 2.5, 3, 5, 3, 5, 3, 0],
	"N": [0, 0, 0, 5, 0, 5, 3, 0, 3, 0, 3, 5],
	"O": [0, 0, 0, 5, 0, 5, 3, 5, 3, 5, 3, 0, 3, 0, 0, 0],
	"R": [0, 0, 0, 5, 0, 5, 3, 5, 3, 5, 3, 2.5, 3, 2.5, 0, 2.5, 1, 2.5, 3, 0],
	"S": [3, 5, 0, 5, 0, 5, 0, 2.5, 0, 2.5, 3, 2.5, 3, 2.5, 3, 0, 3, 0, 0, 0],
	"T": [0, 5, 3, 5, 1.5, 5, 1.5, 0],
	"U": [0, 5, 0, 0, 0, 0, 3, 0, 3, 0, 3, 5],
	"V": [0, 5, 1.5, 0, 1.5, 0, 3, 5],
	"Y": [0, 5, 1.5, 2.5, 3, 5, 1.5, 2.5, 1.5, 2.5, 1.5, 0],
	"0": [0, 0, 0, 5, 0, 5, 3, 5, 3, 5, 3, 0, 3, 0, 0, 0],
	"1": [1.5, 0, 1.5, 5, 1.5, 5, 0.5, 4],
	"2": [0, 5, 3, 5, 3, 5, 3, 2.5, 3, 2.5, 0, 2.5, 0, 2.5, 0, 0, 0, 0, 3, 0],
	"3": [0, 5, 3, 5, 3, 5, 3, 0, 3, 0, 0, 0, 0.8, 2.5, 3, 2.5],
	"4": [0, 5, 0, 2.5, 0, 2.5, 3, 2.5, 3, 5, 3, 0],
	"5": [3, 5, 0, 5, 0, 5, 0, 2.5, 0, 2.5, 3, 2.5, 3, 2.5, 3, 0, 3, 0, 0, 0],
	"6": [3, 5, 0, 5, 0, 5, 0, 0, 0, 0, 3, 0, 3, 0, 3, 2.5, 3, 2.5, 0, 2.5],
	"7": [0, 5, 3, 5, 3, 5, 3, 0],
	"8": [0, 0, 0, 5, 0, 5, 3, 5, 3, 5, 3, 0, 3, 0, 0, 0, 0, 2.5, 3, 2.5],
	"9": [3, 2.5, 0, 2.5, 0, 2.5, 0, 5, 0, 5, 3, 5, 3, 5, 3, 0, 3, 0, 0, 0],
}


## Painted hull lettering centered at `center` on a face with outward `normal`;
## glyphs stand upright along `up`. Unknown characters render as spaces.
static func _text(d: Dictionary, text: String, center: Vector3, normal: Vector3, up: Vector3, height: float,
		mat := "text") -> void:
	var n := normal.normalized()
	var u := (up - n * up.dot(n)).normalized()
	var r := u.cross(n)
	var s := height / 5.0
	var sw := s * 0.8
	var x := -(text.length() * 4.4 - 1.4) * s * 0.5
	for ch in text:
		var g: Array = GLYPHS.get(ch, [])
		for i in range(0, g.size(), 4):
			# Stand off enough to clear plating on gently flaring hulls.
			var p0: Vector3 = center + r * (x + g[i] * s) + u * (g[i + 1] - 2.5) * s + n * 0.1
			var p1: Vector3 = center + r * (x + g[i + 2] * s) + u * (g[i + 3] - 2.5) * s + n * 0.1
			var dir := (p1 - p0).normalized()
			_strip(d, p0 - dir * sw * 0.5, p1 + dir * sw * 0.5, n, 0.12, sw, mat)
		x += 4.4 * s


# --- MCRN Corvette-class light frigate (Tachi / Rocinante) -----------------

static func _corvette() -> Dictionary:
	var d := _new_def("corvette", "Corvette-class Light Frigate", FACTION_MCRN, "strike", 46.0)
	d.description = "Fast-attack light frigate with a keel-mounted railgun and PDC outriggers. Brutally agile — the same class as the Tachi, later known as the Rocinante."
	d.names = ["MCRN Tachi", "MCRN Hecate", "MCRN Serrano", "MCRN Kestrel", "MCRN Sabre", "MCRN Raptor"]
	d.merge({"max_g": 12.0, "ang_accel": 0.9, "max_ang_vel": 1.1, "rcs_g": 0.8, "armor": 32.0,
		"structure": 900.0, "torpedoes": 12, "mass_t": 1500.0, "ecm": 0.8})
	# Octagonal hull in four stepped sections: a faceted prow, the armored
	# shoulders carrying the PDC outriggers, a machinery waist and the boxy
	# engineering skirt over a squat drive bell.
	var ch := 0.58
	var fwd := [
		_sec(-22.0, 4.8, 4.0, -0.3), _sec(-19.6, 8.6, 7.4, -0.1), _sec(-14.0, 11.2, 9.9), _sec(-8.0, 11.8, 10.6),
	]
	var sh := [_sec(-8.4, 11.8, 10.6), _sec(-7.2, 12.0, 11.6), _sec(2.6, 12.0, 11.6), _sec(3.6, 11.0, 10.6)]
	var waist := [_sec(3.4, 10.4, 10.0), _sec(12.2, 10.4, 10.0)]
	var skirt := [_sec(11.9, 11.0, 10.6), _sec(12.8, 12.6, 12.2), _sec(19.4, 12.6, 12.2), _sec(20.6, 10.4, 10.0)]
	_loft(d, fwd, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 10})
	_loft(d, sh, "hull", Transform3D.IDENTITY, {"chamfer": ch})
	_loft(d, waist, "hull2", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 34})
	_loft(d, skirt, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 8})
	var diag := ["top_left", "top_right", "bottom_left", "bottom_right"]
	# Prow: black decks framed by orange on the outer facets and nose rim
	_band(d, fwd, -22.0, -21.2, "accent", 0.12, ch)
	for f in diag:
		_plate(d, fwd, -21.2, -8.6, f, -0.1, 0.94, 0.16, "accent", ch)
		_plate(d, fwd, -20.6, -8.6, f, -0.94, -0.12, 0.16, "hull2", ch)
		_plate(d, fwd, -15.5, -12.5, f, 0.1, 0.8, 0.24, "hull2", ch)
	for f in ["top", "bottom", "left", "right"]:
		_plate(d, fwd, -20.5, -8.8, f, -0.8, 0.8, 0.2, "hull2", ch)
	for f in ["left", "right"]:
		_plate(d, fwd, -20.8, -8.6, f, -0.28, 0.28, 0.28, "accent", ch)
	for f in ["top", "bottom"]:
		_plate(d, fwd, -18.0, -12.8, f, -0.5, 0.5, 0.3, "hull3", ch)
	_hatch(d, hull_point(fwd, -10.6, "top", 0.0, ch, 0.2), Vector3.UP, 2.4, 2.2, 0.3)
	_tier(d, fwd, [[-20.4, 1.8, 0.2], [-19.4, 2.6, 0.7], [-15.4, 2.8, 0.7], [-14.6, 2.0, 0.2]], 1.0, "hull3",
		{"collide": false, "chamfer": 0.3})
	_box(d, Vector3(0, -0.3, -22.1), Vector3(2.2, 1.4, 0.4), "dark")
	# Sensor masts off the nose and a dorsal cable run back to the shoulders
	_plate(d, fwd, -21.0, -8.8, "top_left", -0.55, -0.25, 0.6, "hull2", ch)
	_box(d, Vector3(-1.6, 1.2, -22.4), Vector3(0.8, 0.8, 1.4), "hull2")
	_box(d, Vector3(-1.6, 1.2, -25.4), Vector3(0.26, 0.26, 5.0), "metal")
	_box(d, Vector3(-1.6, 1.2, -26.6), Vector3(1.2, 0.14, 0.14), "metal")
	_box(d, Vector3(1.6, 1.1, -22.3), Vector3(0.7, 0.7, 1.2), "hull2")
	_box(d, Vector3(1.6, 1.1, -24.2), Vector3(0.22, 0.22, 3.4), "metal")
	# Shoulders: grey chevron glacis, black deck with MCRN lettering, orange
	# armor pads on the flanks carrying the PDC outriggers
	for f in diag:
		_plate(d, sh, -6.6, 2.4, f, -0.92, 0.92, 0.18, "hull2", ch)
		_plate(d, sh, -6.6, -4.2, f, -0.92, 0.92, 0.26, "hull3", ch)
	for f in ["top", "bottom"]:
		_plate(d, sh, -6.5, 2.3, f, -0.9, 0.9, 0.18, "hull2", ch)
	_plate(d, sh, -7.6, -6.6, "top", -0.9, 0.9, 0.3, "hull3", ch)
	var letters := "MCRN"
	for i in letters.length():
		_text(d, letters[i], hull_point(sh, -4.6 + i * 1.9, "top", 0.0, ch, 0.08), Vector3.UP, Vector3.FORWARD, 1.35)
	for side in [-1.0, 1.0]:
		_text(d, "158", hull_point(sh, -2.0, "top", 0.72 * side, ch, 0.08), Vector3.UP, Vector3(side, 0, 0), 0.7)
		var pad := [_sec(-7.6, 0.6, 5.6, 0, 5.9 * side), _sec(-6.4, 1.6, 7.6, 0, 6.3 * side),
			_sec(1.8, 1.6, 7.6, 0, 6.3 * side), _sec(3.0, 0.6, 5.6, 0, 5.9 * side)]
		_loft(d, pad, "accent", Transform3D.IDENTITY, {"chamfer": 0.3, "collide": false})
		var f := "left" if side < 0 else "right"
		_plate(d, pad, -5.0, 0.4, f, -0.75, 0.75, 0.12, "hull2", 0.3)
		_text(d, "NAVY", hull_point(pad, -0.5, f, 0.0, 0.3, 0.06), Vector3(side, 0, 0), Vector3.UP, 0.8)
	# Waist: machinery bay with orange side panels and the lower airlock
	for f in ["left", "right"]:
		_plate(d, waist, 4.2, 11.4, f, -0.8, 0.8, 0.2, "accent", ch)
		_plate(d, waist, 6.0, 9.0, f, -0.5, 0.5, 0.3, "hull2", ch)
	_plate(d, waist, 3.8, 6.6, "top", -0.4, 0.4, 0.2, "accent", ch)
	_plate(d, waist, 7.0, 11.8, "top", -0.7, 0.7, 0.4, "hull3", ch)
	_hatch(d, hull_point(waist, 7.5, "bottom", 0.0, ch, 0.12), Vector3.DOWN, 2.6, 2.2, 0.3)
	for f in diag:
		_plate(d, waist, 4.0, 11.6, f, -0.3, 0.3, 0.7, "metal", ch)
		var tp := hull_point(waist, 7.4, f, 0.75, ch, 0.9)
		_bell(d, tp, [[-3.2, 0.5], [-2.9, 0.62], [2.9, 0.62], [3.2, 0.5]], "accent", Basis.IDENTITY, 10)
	# Engineering skirt: black block with an orange spine stripe
	for f in ["top", "bottom", "left", "right"]:
		_plate(d, skirt, 13.4, 18.8, f, -0.85, 0.85, 0.16, "hull2", ch)
		_plate(d, skirt, 12.9, 19.3, f, -0.3, 0.3, 0.24, "accent", ch)
	_band(d, skirt, 12.8, 13.3, "hull3", 0.14, ch)
	_band(d, skirt, 18.9, 19.4, "hull3", 0.14, ch)
	# Drive: banded Epstein bell hung from the skirt on struts
	_bell(d, Vector3.ZERO, [[20.2, 4.4], [20.7, 3.4]], "hull2", Basis.IDENTITY, 16)
	_bell(d, Vector3.ZERO, [[20.8, 2.7], [21.4, 3.0], [22.2, 3.5], [23.2, 4.2], [24.3, 4.8]], "engine", Basis.IDENTITY, 24)
	for rz in [[21.6, 3.12], [22.6, 3.8], [23.6, 4.45]]:
		_ring(d, Vector3.ZERO, [[rz[0] - 0.22, rz[1] + 0.06], [rz[0] + 0.22, rz[1] + 0.14]], "metal", Basis.IDENTITY, 24)
	_ring(d, Vector3.ZERO, [[24.1, 4.78], [24.4, 4.92]], "metal", Basis.IDENTITY, 24)
	for rr in [0.9, 1.6, 2.3]:
		_ring(d, Vector3.ZERO, [[20.86, rr], [20.9, rr + 0.3]], "metal", Basis.IDENTITY, 20)
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		var dir := Vector3(cos(a), sin(a), 0)
		_strip(d, dir * 4.8 + Vector3(0, 0, 20.4), dir * 3.4 + Vector3(0, 0, 22.4), dir, 0.3, 0.35, "metal")
	d.drives.append({"pos": Vector3(0, 0, 24.3), "radius": 4.0})
	# Keel railgun: runs the length of the keel and fires from under the nose
	_bell(d, Vector3(0, -1.3, -22.0), [[-0.9, 0.55], [0.4, 0.62]], "metal", Basis.IDENTITY, 10)
	_railgun(d, "keel", Vector3(0, -1.3, -23.0), Vector3.FORWARD, RAIL_LIGHT, Vector3(0, -2.4, -9.5), Vector3(1.8, 1.8, 26), 140.0)
	# PDCs: nose pair, shoulder outriggers, dorsal and ventral waist mounts
	for side in [-1.0, 1.0]:
		_box(d, Vector3(5.6 * side, 0.3, -16.0), Vector3(1.0, 1.4, 1.6), "hull2")
		_pdc(d, Vector3(6.3 * side, 0.3, -16.0), Vector3(side, 0.25, 0))
		_box(d, Vector3(7.8 * side, 0.0, -3.0), Vector3(2.2, 1.2, 1.8), "hull2", true)
		_box(d, Vector3(7.3 * side, 0.0, -3.0), Vector3(1.0, 2.6, 1.0), "hull3")
		_pdc(d, Vector3(9.2 * side, 0.0, -3.0), Vector3(side, 0, 0))
		_light(d, Vector3(8.0 * side, 0.9, -2.0), "red" if side < 0 else "green", 0.3)
	for sy in [1.0, -1.0]:
		_box(d, Vector3(0, 5.1 * sy, 8.5), Vector3(1.4, 1.6, 1.6), "hull2")
		_pdc(d, Vector3(0, 6.0 * sy, 8.5), Vector3(0, sy, 0))
	# Torpedo tubes in the shoulder glacis
	for side in [-1.0, 1.0]:
		_box(d, Vector3(3.3 * side, 3.9, -7.7), Vector3(1.3, 1.3, 0.6), "dark")
		_tube(d, Vector3(3.3 * side, 3.9, -8.2))
	# Control thrusters, lights
	_rcs_ring(d, fwd, [-19.5], 0.35, ["top", "bottom", "left", "right"], ch)
	_rcs_ring(d, skirt, [14.2], 0.45, ["top", "bottom", "left", "right"], ch)
	_light(d, hull_point(skirt, 18.0, "top", 0.0, ch, 0.3), "white", 0.3)
	# Modules
	_module(d, "cic", "cic", "Ops Deck", Vector3(0, 1.0, -14.0), Vector3(4.0, 4.0, 7.0), 120.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Deck", Vector3(0, -0.8, -2.5), Vector3(6.0, 5.4, 7.0), 150.0, false, 15.0)
	_module(d, "shop", "compartment", "Machine Shop", Vector3(0, -0.5, 5.4), Vector3(5.6, 6.0, 4.6), 150.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0.2, 9.8), Vector3(5.0, 5.2, 4.4), 160.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, 0, 16.6), Vector3(5.4, 6.0, 5.0), 180.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -19.5), Vector3(4.0, 4.0, 3.0), 70.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 14.2), Vector3(8.0, 10.0, 2.5), 70.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Mast", Vector3(-1.8, 1.6, -21.0), Vector3(1.8, 1.8, 9.0), 60.0, true, 10.0)
	_module(d, "magazine", "magazine", "Torpedo Magazine", Vector3(0, 3.0, -5.5), Vector3(5.0, 2.6, 6.0), 100.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 1.4, -12.5))
	_crew(d, "pilot", Vector3(0.8, 1.2, -15.8))
	_crew(d, "gunner", Vector3(-0.8, 1.2, -14.2))
	_crew(d, "engineer", Vector3(0.8, 0.5, 8.0))
	_crew(d, "crew", Vector3(-1.0, -1.0, 4.6))
	return d


# --- MCRN Morrigan-class patrol destroyer -----------------------------------

static func _morrigan() -> Dictionary:
	var d := _new_def("morrigan", "Morrigan-class Patrol Destroyer", FACTION_MCRN, "escort", 120.0)
	d.description = "Mass-produced Martian patrol destroyer: part torpedo boat, part frigate. Keel railgun, heavy torpedo sponsons and a dense PDC screen."
	d.names = ["MCRN Hyperion", "MCRN Xuesen", "MCRN Kittur", "MCRN Scipio Africanus", "MCRN Barkeith", "MCRN Leonidas"]
	d.merge({"max_g": 8.0, "ang_accel": 0.3, "max_ang_vel": 0.5, "rcs_g": 0.4, "armor": 55.0,
		"structure": 2800.0, "torpedoes": 20, "mass_t": 22000.0, "ecm": 0.7})
	# Long flat-sided hull with a raked chisel bow (the deck leads, the keel
	# trails), a raised aft superstructure and a drum-shrouded drive.
	var ch := 0.2
	var fwd := [_sec(-60, 18, 2, 9), _sec(-52.5, 22, 24, -2), _sec(-8, 24, 24, -2)]
	var aft := [_sec(-10, 24, 24, -2), _sec(48, 24, 26, -1), _sec(51, 20, 22, -1)]
	_loft(d, fwd, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 24})
	_loft(d, aft, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 30})
	var deck := _tier(d, aft, [[-12, 14, 0.5], [-2, 20, 8.0], [40, 20, 8.0], [48, 16, 5.0]], 1.0, "hull2", {"greeble": 10, "chamfer": 0.25})
	var bridge := _tier(d, deck, [[0, 8, 0.5], [4, 12, 2.4], [16, 12, 2.4], [20, 8, 0.5]], 1.0, "hull3", {"collide": false, "chamfer": 0.3})
	_strip(d, hull_point(bridge, 1.0, "top", 0.0, 0.3, 0.05), hull_point(bridge, 3.6, "top", 0.0, 0.3, 0.05),
		Vector3(0, 1, -0.6), 0.15, 7.0, "window")
	# Livery: orange bow and flank panels, grey chisel face, black lower belt
	_plate(d, fwd, -60.0, -52.6, "bottom", -0.85, 0.85, 0.3, "hull3", ch)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		# Orange bow flanks broken by a grey band, black keel belt; orange
		# panel blocks aft (Scipio Africanus livery)
		_plate(d, fwd, -52.4, -16.0, f, -0.12, 0.92, 0.3, "accent", ch)
		_plate(d, fwd, -16.0, -12.0, f, -0.92, 0.92, 0.3, "hull3", ch)
		_plate(d, fwd, -50.0, -18.0, f, -0.3, -0.18, 0.3, "hull3", ch)
		_plate(d, fwd, -46.0, -30.0, f, -0.9, -0.42, 0.34, "hull2", ch)
		_plate(d, fwd, -52.0, -16.0, "bottom_" + f, -0.9, 0.9, 0.3, "accent", ch)
		_plate(d, aft, -6.0, -3.0, f, -0.9, 0.9, 0.3, "accent", ch)
		_plate(d, aft, 30.0, 46.0, f, 0.45, 0.9, 0.3, "accent", ch)
		_plate(d, aft, 6.0, 30.0, f, 0.2, 0.8, 0.4, "hull2", ch)
		_plate(d, aft, 8.0, 28.0, f, -0.6, -0.1, 0.3, "accent", ch)
		_plate(d, deck, 4.0, 14.0, f, -0.4, 0.4, 0.3, "accent", 0.25)
		_plate(d, deck, 16.0, 38.0, f, -0.8, 0.6, 0.3, "hull3", 0.25)
		_text(d, "MCRN", hull_point(fwd, -30.0, f, 0.55, ch, 0.2), Vector3(side, 0, 0), Vector3.UP, 3.0)
		_text(d, "512", hull_point(aft, 38.0, f, 0.67, ch, 0.2), Vector3(side, 0, 0), Vector3.UP, 2.4)
		_text(d, "512", hull_point(fwd, -26.0, f, -0.62, ch, 0.2), Vector3(side, 0, 0), Vector3.UP, 2.0)
		_windows(d, fwd, -50.0, -12.0, [0.1], 0.5, ch, 1)
		# Torpedo sponsons along the lower flanks
		var sp := [_sec(-35, 3, 5, -9, 12.4 * side), _sec(-32, 5, 8, -9, 13.2 * side), _sec(18, 5, 8, -9, 13.2 * side),
			_sec(22, 3, 5, -9, 12.4 * side)]
		_loft(d, sp, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 6})
		_plate(d, sp, -30.0, 16.0, f, -0.7, 0.7, 0.15, "hull3", 0.3)
		for ty in [-7.4, -10.6]:
			_box(d, Vector3(13.2 * side, ty, -32.2), Vector3(2.6, 2.2, 0.4), "dark")
			_tube(d, Vector3(13.2 * side, ty, -32.8))
	_plate(d, fwd, -58.0, -12.0, "top", -0.9, 0.9, 0.3, "hull3", ch)
	_plate(d, fwd, -50.0, -12.0, "bottom", -0.9, 0.9, 0.3, "hull2", ch)
	_band(d, aft, 46.0, 48.0, "accent", 0.3, ch)
	_mast(d, hull_point(bridge, 12.0, "top", 0.0, 0.3), 5.0, 0.22)
	_dish(d, hull_point(deck, 30.0, "top", 0.5, 0.25), Vector3(0, 1, 0.3), 1.8)
	# Drive: armored drum shroud over the bell
	_bell(d, Vector3(0, -1, 0), [[49.0, 10.4], [51.0, 11.0], [58.0, 11.0], [59.5, 10.2]], "hull2", Basis.IDENTITY, 20)
	_ring(d, Vector3(0, -1, 0), [[52.5, 11.1], [54.0, 11.1]], "accent", Basis.IDENTITY, 20)
	_bell(d, Vector3(0, -1, 0), [[56.0, 5.5], [58.0, 6.5], [61.0, 8.0], [63.0, 8.6]], "engine", Basis.IDENTITY, 20)
	d.drives.append({"pos": Vector3(0, -1, 63.0), "radius": 7.5})
	# Keel railgun: barrel runs the keel and projects from the foot of the bow
	_box(d, Vector3(0, -11.0, -62.0), Vector3(1.2, 1.2, 22.0), "metal")
	_box(d, Vector3(0, -11.0, -72.6), Vector3(1.8, 1.8, 1.2), "metal")
	_box(d, Vector3(0, -11.0, -53.0), Vector3(3.2, 3.2, 3.0), "hull2")
	_railgun(d, "keel", Vector3(0, -11.0, -73.5), Vector3.FORWARD, RAIL_KEEL, Vector3(0, -10.0, -6.0), Vector3(3.4, 3.4, 96), 260.0)
	_rcs_ring(d, fwd, [-46.0], 0.9, ["top", "left", "right"], ch)
	_rcs_ring(d, aft, [44.0], 1.0, ["top", "bottom", "left", "right"], ch)
	_light(d, Vector3(-12.6, 4.0, 40.0), "red", 0.8)
	_light(d, Vector3(12.6, 4.0, 40.0), "green", 0.8)
	_light(d, hull_point(bridge, 18.0, "top", 0.0, 0.3, 0.4), "white", 0.8)
	# PDCs: dorsal turret, ventral mount and flank pairs fore and aft
	_pdc(d, hull_point(deck, 26.0, "top", 0.0, 0.25, 0.4), Vector3.UP)
	_pdc(d, hull_point(aft, 20.0, "bottom", 0.0, ch, 0.4), Vector3.DOWN)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		_pdc(d, hull_point(fwd, -40.0, f, 0.7, ch, 0.4), Vector3(side, 0.35, 0))
		_pdc(d, hull_point(aft, 34.0, f, -0.1, ch, 0.4), Vector3(side, -0.2, 0))
	_module(d, "cic", "cic", "CIC", Vector3(0, 4.0, -30.0), Vector3(6.0, 6.0, 10.0), 250.0, false, 20.0)
	_module(d, "quarters", "compartment", "Crew Quarters", Vector3(0, 2.0, -12.0), Vector3(12.0, 14.0, 14.0), 300.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, -3.0, 8.0), Vector3(12.0, 10.0, 12.0), 300.0, false, 20.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 24.0), Vector3(8.0, 9.0, 9.0), 430.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drive", Vector3(0, -1.0, 42.0), Vector3(10.0, 10.0, 12.0), 360.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -46.0), Vector3(8.0, 10.0, 6.0), 130.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 44.0), Vector3(16.0, 18.0, 4.0), 130.0, true, 15.0)
	_module(d, "sensors", "sensors", "Sensor Array", Vector3(0, 19.0, 12.0), Vector3(8.0, 3.0, 16.0), 120.0, true, 10.0)
	_module(d, "magazine", "magazine", "Port Torpedo Magazine", Vector3(-11.5, -8.0, -6.0), Vector3(4.0, 7.0, 36.0), 180.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Stbd Torpedo Magazine", Vector3(11.5, -8.0, -6.0), Vector3(4.0, 7.0, 36.0), 180.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 4.5, -28.0))
	_crew(d, "pilot", Vector3(1.2, 4.0, -33.0))
	_crew(d, "gunner", Vector3(-1.2, 4.0, -33.0))
	_crew(d, "engineer", Vector3(0, 1.0, 20.0))
	_crew(d, "engineer", Vector3(2.0, -2.0, 10.0))
	_crew(d, "crew", Vector3(-2.0, 3.0, -12.0))
	_crew(d, "crew", Vector3(2.0, -3.0, 4.0))
	_crew(d, "crew", Vector3(0, 12.0, 12.0))
	return d


# --- MCRN Donnager-class battleship ----------------------------------------

static func _donnager() -> Dictionary:
	var d := _new_def("donnager", "Donnager-class Battleship", FACTION_MCRN, "capital", 475.0)
	d.description = "Flagship of the Martian Navy. Nearly half a kilometer of armor, twin heavy railgun turrets, a vast torpedo magazine and a PDC screen that makes her close to untouchable."
	d.names = ["MCRN Donnager", "MCRN Tharsis", "MCRN Olympus"]
	d.merge({"max_g": 5.0, "ang_accel": 0.05, "max_ang_vel": 0.12, "rcs_g": 0.15, "armor": 140.0,
		"structure": 14000.0, "torpedoes": 48, "mass_t": 250000.0, "ecm": 0.7})
	# A tower laid on its side: the command head at the bow, a long square
	# spine carrying the turrets, a flared midbody and four drive pods set on
	# the diagonals around the engineering hub.
	var ch := 0.14
	var head := [_sec(-237, 30, 30, 2, -6), _sec(-233, 36, 38, 2, -6), _sec(-204, 36, 38, 2, -6),
		_sec(-200, 32, 34, 1, -6), _sec(-146, 34, 38, 0, -5), _sec(-138, 42, 44, 0, -3)]
	var annex := [_sec(-198, 2, 18, 8, 15), _sec(-190, 24, 28, 6, 15), _sec(-146, 24, 30, 4, 14), _sec(-139, 26, 34, 2, 12)]
	var spine := [_sec(-142, 70, 66), _sec(-135, 80, 76), _sec(-24, 80, 76), _sec(-16, 86, 82)]
	var flare := [_sec(-18, 86, 82), _sec(82, 128, 124)]
	var hub := [_sec(80, 128, 124), _sec(224, 132, 128), _sec(230, 118, 114)]
	_loft(d, head, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 40})
	_loft(d, annex, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 16})
	_loft(d, spine, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 90})
	_loft(d, flare, "hull", Transform3D.IDENTITY, {"chamfer": 0.2})
	_loft(d, hub, "hull2", Transform3D.IDENTITY, {"chamfer": 0.2, "greeble": 40})
	var diag := ["top_left", "top_right", "bottom_left", "bottom_right"]
	# Head: copper-edged crown, bridge glazing, six bow tubes
	_band(d, head, -206.0, -201.0, "stripe", 0.8, ch)
	_band(d, head, -144.0, -140.0, "stripe", 0.8, ch)
	for f in diag:
		_plate(d, head, -232.0, -148.0, f, -1.0, 1.0, 0.8, "stripe", ch)
		_plate(d, spine, -134.0, -26.0, f, -0.5, 0.5, 1.0, "stripe", ch)
	for f in ["top", "bottom", "left", "right"]:
		_plate(d, head, -198.0, -150.0, f, -0.85, 0.85, 1.0, "hull2", ch)
		_plate(d, annex, -186.0, -150.0, f, -0.8, 0.8, 0.8, "hull3", ch)
		_plate(d, spine, -128.0, -32.0, f, -0.9, 0.9, 1.2, "hull2", ch)
	_windows(d, head, -226.0, -150.0, [0.55], 1.4, ch, 1)
	_windows(d, spine, -130.0, -30.0, [0.78, 0.62], 1.4, ch, 2)
	_strip(d, hull_point(head, -236.0, "top", 0.0, ch, 0.2), hull_point(head, -232.0, "top", 0.0, ch, 0.2),
		Vector3(0, 1, -0.6), 0.5, 18.0, "window")
	for tx in [-14.0, -6.0, 2.0]:
		for ty in [-2.0, 7.0]:
			_box(d, Vector3(tx, ty, -237.4), Vector3(6.0, 6.0, 1.0), "dark")
			_tube(d, Vector3(tx, ty, -238.0))
	for mx in [-14.0, -4.0, 6.0]:
		_mast(d, hull_point(head, -226.0 + mx * 0.3, "top", mx / 12.0, ch), 12.0 + absf(mx), 0.5)
	# Spine: turret plinths top and bottom, lit gallery windows, copper trim
	_box(d, Vector3(0, 39.0, -92.0), Vector3(22.0, 3.0, 64.0), "hull2", true)
	_box(d, Vector3(0, -39.0, -66.0), Vector3(22.0, 3.0, 64.0), "hull2", true)
	for z in [-120.0, -80.0, -40.0]:
		_band(d, spine, z, z + 3.0, "hull3", 1.4, ch)
	# Flared midbody: MCRN lettering, diagonal buttress cylinders out to the pods
	var letters := "MCRN"
	for f in ["top", "left", "right"]:
		var n: Vector3 = FACE_NORMALS[f]
		var slope := (n + Vector3(0, 0, -0.22)).normalized()
		for i in letters.length():
			var z := 4.0 + i * 16.0
			_text(d, letters[i], hull_point(flare, z, f, 0.0, 0.2, 0.2), slope, Vector3.FORWARD, 12.0)
	for f in ["top", "bottom", "left", "right"]:
		for t in [-0.72, 0.72]:
			_plate(d, flare, -14.0, 78.0, f, t - 0.1, t + 0.1, 3.0, "hull2", 0.2)
		_plate(d, flare, 64.0, 78.0, f, -0.5, 0.5, 2.0, "hull2", 0.2)
	for f in diag:
		var n: Vector3 = FACE_NORMALS[f]
		var p0 := hull_point(flare, -12.0, f, 0.0, 0.2, 4.0)
		var p1 := Vector3(n.x, n.y, 0).normalized() * 70.0 + Vector3(0, 0, 86.0)
		_bell(d, p0, [[0.0, 7.0], [p0.distance_to(p1), 7.0]], "hull2", axes(Vector3.UP, p1 - p0), 12)
	# Drive pods on the diagonals, each with a main drive and corner fins
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var pod := [_sec(74, 20, 20, sy * 48, sx * 48), _sec(92, 54, 54, sy * 55, sx * 55), _sec(140, 62, 62, sy * 60, sx * 60),
				_sec(222, 70, 70, sy * 66, sx * 66), _sec(229, 62, 62, sy * 63, sx * 63)]
			_loft(d, pod, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 18})
			var fx := "left" if sx < 0 else "right"
			var fy := "bottom" if sy < 0 else "top"
			var fc := ("bottom_" if sy < 0 else "top_") + ("left" if sx < 0 else "right")
			_plate(d, pod, 96.0, 218.0, fc, -1.0, 1.0, 1.2, "stripe", 0.3)
			_plate(d, pod, 100.0, 214.0, fx, -0.8, 0.8, 1.0, "hull2", 0.3)
			_plate(d, pod, 100.0, 214.0, fy, -0.8, 0.8, 1.0, "hull2", 0.3)
			_band(d, pod, 150.0, 154.0, "stripe", 1.2, 0.3)
			var np := Vector3(sx * 56.0, sy * 56.0, 0)
			_bell(d, np, [[220, 20], [224.5, 21], [225.6, 15]], "hull2", Basis.IDENTITY, 20)
			_bell(d, np, [[226, 14], [232, 16], [240, 20], [246, 23]], "engine", Basis.IDENTITY, 20)
			_ring(d, np, [[236.5, 18.6], [238, 19.6]], "metal", Basis.IDENTITY, 20)
			d.drives.append({"pos": np + Vector3(0, 0, 246), "radius": 19.0})
			# Swept blade fins off the pod's outer corner and flanks
			var corner := Vector3(sx * 99.0, sy * 99.0, 196.0)
			_fin(d, corner, Vector3(sx, sy, 0.7), 40.0, 26.0, 3.2, "hull2")
			_fin(d, Vector3(sx * 101.0, sy * 60.0, 200.0), Vector3(sx, 0.1 * sy, 0.6), 26.0, 20.0, 2.6, "hull2")
			_fin(d, Vector3(sx * 60.0, sy * 101.0, 200.0), Vector3(0.1 * sx, sy, 0.6), 26.0, 20.0, 2.6, "hull2")
			_light(d, corner + Vector3(sx, sy, 0.7).normalized() * 40.0, "red" if sx < 0 else "green", 2.0)
	_bell(d, Vector3.ZERO, [[226, 26], [232, 28], [234, 22]], "hull2", Basis.IDENTITY, 20)
	for rr in [10.0, 18.0]:
		_ring(d, Vector3.ZERO, [[234.0, rr], [235.0, rr]], "metal", Basis.IDENTITY, 20)
	_rcs_ring(d, head, [-222.0], 3.0, ["top", "bottom", "left", "right"], ch)
	_rcs_ring(d, hub, [110.0], 3.5, ["top", "bottom", "left", "right"], 0.2)
	_light(d, hull_point(head, -214.0, "top", 0.0, ch, 1.0), "white", 2.5)
	# Weapons: dorsal and ventral heavy turrets on the spine
	_railgun(d, "turret", Vector3(0, 41.0, -96.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 45.0, -96.0), Vector3(24, 12, 40), 500.0)
	_railgun(d, "turret", Vector3(0, -41.0, -70.0), Vector3.DOWN, RAIL_HEAVY, Vector3(0, -45.0, -70.0), Vector3(24, 12, 40), 500.0)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		# Starboard, the annex covers the head's flank: that mount sits on the annex.
		_pdc(d, hull_point(annex if side > 0 else head, -172.0, f, 0.3, ch, 0.4), Vector3(side, 0.3, 0))
		_pdc(d, hull_point(spine, -124.0, f, 0.5, ch, 0.4), Vector3(side, 0.3, 0))
		_pdc(d, hull_point(spine, -44.0, f, -0.5, ch, 0.4), Vector3(side, -0.3, 0))
		_tube(d, Vector3(20.0 * side, -30.0, -138.0))
		_box(d, Vector3(20.0 * side, -30.0, -136.0), Vector3(6.0, 6.0, 1.0), "dark")
	_pdc(d, hull_point(spine, -30.0, "top", 0.0, ch, 0.4), Vector3.UP)
	_pdc(d, hull_point(spine, -30.0, "bottom", 0.0, ch, 0.4), Vector3.DOWN)
	for f in diag:
		_pdc(d, hull_point(flare, 40.0, f, 0.0, 0.2, 0.4), FACE_NORMALS[f])
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var fc := ("bottom_" if sy < 0 else "top_") + ("left" if sx < 0 else "right")
			_pdc(d, Vector3(sx * 60.0, sy * 60.0, 170.0) + FACE_NORMALS[fc] * 44.0, FACE_NORMALS[fc])
	# Modules
	_module(d, "cic", "cic", "Combat Information Center", Vector3(0, 0, -60), Vector3(24, 18, 30), 700.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fwd Crew Decks", Vector3(0, 16, -110), Vector3(44, 30, 44), 900.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Aft Crew Decks", Vector3(0, 24, 30), Vector3(44, 30, 50), 900.0, false, 15.0)
	_module(d, "hangar", "compartment", "Hangar Bay", Vector3(0, -18, 30), Vector3(50, 36, 60), 1200.0, false, 5.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 110), Vector3(50, 50, 30), 900.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 160), Vector3(40, 40, 40), 1100.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0, 206), Vector3(48, 48, 30), 1200.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(-6, 0, -220), Vector3(36, 36, 20), 400.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 220), Vector3(60, 84, 12), 400.0, true, 15.0)
	_module(d, "sensors", "sensors", "Primary Sensors", Vector3(-6, 24, -222), Vector3(30, 10, 24), 350.0, true, 10.0)
	_module(d, "magazine", "magazine", "Fwd Torpedo Magazine", Vector3(-4, 0, -180), Vector3(28, 22, 50), 700.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Aft Torpedo Magazine", Vector3(0, -26, -120), Vector3(46, 18, 30), 700.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 6, -58))
	_crew(d, "pilot", Vector3(4, 4, -66))
	_crew(d, "gunner", Vector3(-4, 4, -64))
	_crew(d, "gunner", Vector3(-6, 2, -52))
	_crew(d, "engineer", Vector3(0, 10, 150))
	_crew(d, "engineer", Vector3(8, -6, 110))
	_crew(d, "engineer", Vector3(-8, 4, 190))
	_crew(d, "crew", Vector3(0, 16, -110))
	_crew(d, "crew", Vector3(10, 24, 30))
	_crew(d, "crew", Vector3(-10, -18, 30))
	_crew(d, "crew", Vector3(-4, -6, -180))
	_crew(d, "crew", Vector3(6, 20, -10))
	return d


# --- UNN Munroe-class light destroyer ----------------------------------------

static func _munroe() -> Dictionary:
	var d := _new_def("munroe", "Munroe-class Light Destroyer", FACTION_UNN, "escort", 200.0)
	d.description = "Workhorse of the UN Navy. Six torpedo tubes for full-arc coverage and a single keel-mounted railgun in the forward arc."
	d.names = ["UNN Arboghast", "UNN Nathan Hale", "UNN Seung Un", "UNN Ravi", "UNN Tempest", "UNN Magellan",
		"UNN Bolivar", "UNN Kenyatta", "UNN Mandela", "UNN Dauntless", "UNN Ashanti", "UNN Okonkwo"]
	d.merge({"max_g": 8.0, "ang_accel": 0.28, "max_ang_vel": 0.45, "rcs_g": 0.4, "armor": 55.0,
		"structure": 3000.0, "torpedoes": 24, "mass_t": 26000.0, "ecm": 0.75})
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
	_loft(d, prow, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 20})
	_loft(d, blade, "hull3", Transform3D.IDENTITY, {"chamfer": 0.3})
	_loft(d, body, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 50})
	_loft(d, chin, "hull2", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 8})
	_loft(d, aft, "hull2", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 20})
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
		var pod := [_sec(-10, 5, 9, -4, 17.5 * side), _sec(-6, 7, 12, -4, 18.5 * side), _sec(44, 7, 12, -4, 18.5 * side),
			_sec(50, 5, 8, -4, 17.5 * side)]
		_loft(d, pod, "hull2", Transform3D.IDENTITY, {"greeble": 8})
		_plate(d, pod, -4.0, 42.0, f, 0.35, 0.75, 0.25, "accent", 0.22)
		for y in [-0.5, -3.5, -6.5]:
			_box(d, Vector3(18.5 * side, y, -6.4), Vector3(2.6, 2.0, 0.4), "dark")
			_tube(d, Vector3(18.5 * side, y, -7.0))
		_light(d, Vector3(22.4 * side, -4.0, 46.0), "red" if side < 0 else "green", 0.8)
	_rcs_ring(d, prow, [-56.0], 1.0, ["top", "left", "right"], ch)
	_rcs_ring(d, aft, [72.0], 1.2, ["top", "bottom", "left", "right"], ch)
	_bell(d, Vector3.ZERO, [[92, 12], [95, 12.5], [95.8, 9.0]], "hull3", Basis.IDENTITY, 18)
	_bell(d, Vector3.ZERO, [[96, 8], [100, 8.8], [104, 10.2], [108, 11.2]], "engine", Basis.IDENTITY, 20)
	_ring(d, Vector3.ZERO, [[102.0, 9.7], [103.2, 10.1]], "metal", Basis.IDENTITY, 20)
	d.drives.append({"pos": Vector3(0, 0, 108.0), "radius": 9.5})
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


# --- UNN Truman-class dreadnought --------------------------------------------

static func _truman() -> Dictionary:
	var d := _new_def("truman", "Truman-class Dreadnought", FACTION_UNN, "capital", 376.0)
	d.description = "One of the longest-serving hulls in UN history. Broad, heavily armored and armed with two Farren-pattern heavy railgun turrets."
	d.names = ["UNN Agatha King", "UNN Truman", "UNN Thomas Prince"]
	d.merge({"max_g": 5.0, "ang_accel": 0.06, "max_ang_vel": 0.13, "rcs_g": 0.15, "armor": 130.0,
		"structure": 17000.0, "torpedoes": 40, "mass_t": 200000.0, "ecm": 0.8})
	# Hammerhead missile nose on open trusses, a long square command tower,
	# a collar ring, the turret block and six drive pods in a hexagonal ring.
	var ch := 0.24
	var head := [_sec(-176, 34, 28), _sec(-172, 44, 36), _sec(-144, 46, 40), _sec(-139, 40, 36)]
	var tower := [_sec(-142, 48, 48), _sec(-136, 56, 56), _sec(-12, 56, 56), _sec(-7, 62, 62)]
	var collar := [_sec(-9, 70, 70), _sec(-5, 78, 78), _sec(7, 78, 78), _sec(10, 70, 70)]
	var mach := [_sec(9, 62, 62), _sec(26, 62, 62)]
	var block := [_sec(24, 80, 80), _sec(28, 88, 88), _sec(58, 88, 88), _sec(62, 82, 82)]
	var core := [_sec(56, 72, 72), _sec(158, 62, 62)]
	_loft(d, head, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 20})
	_loft(d, tower, "hull", Transform3D.IDENTITY, {"chamfer": ch, "greeble": 60})
	_loft(d, collar, "hull3", Transform3D.IDENTITY, {"round": 24})
	_loft(d, mach, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4, "greeble": 60})
	_loft(d, block, "hull", Transform3D.IDENTITY, {"chamfer": 0.3, "greeble": 30})
	_loft(d, core, "hull2", Transform3D.IDENTITY, {"chamfer": 0.4})
	# Hammerhead: UN-blue missile block, twin dorsal launchers and the two
	# outboard missile slabs braced to the tower on lattice trusses
	for f in ["left", "right", "top", "bottom"]:
		_plate(d, head, -170.0, -146.0, f, -0.85, 0.85, 0.8, "accent", 0.3)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		var launcher := [_sec(-182, 14, 10, 23, 11 * side), _sec(-160, 16, 12, 24, 11 * side), _sec(-152, 12, 8, 22, 11 * side)]
		_loft(d, launcher, "hull3", Transform3D.IDENTITY, {"chamfer": 0.3})
		var slab := [_sec(-176, 16, 60, 0, 50 * side), _sec(-171, 20, 70, 0, 50 * side), _sec(-150, 20, 70, 0, 50 * side),
			_sec(-145, 14, 58, 0, 50 * side)]
		_loft(d, slab, "hull", Transform3D.IDENTITY, {"chamfer": 0.35, "greeble": 8})
		_plate(d, slab, -168.0, -152.0, f, -0.8, 0.8, 0.6, "accent", 0.35)
		_plate(d, slab, -172.0, -148.0, "top", -0.8, 0.8, 0.6, "hull3", 0.35)
		for ty in [16.0, -16.0]:
			_truss(d, Vector3(40.0 * side, ty, -158.0), Vector3(27.0 * side, ty * 0.6, -128.0), Vector3(0, 1, 0), 5.0, 1.4, 6.0,
				Vector3(side, 0, 0))
			_truss(d, Vector3(40.0 * side, ty, -160.0), Vector3(22.0 * side, ty * 0.7, -160.0), Vector3(0, 0, 1), 5.0, 1.2, 6.0)
		for ty in [18.0, 6.0]:
			_box(d, Vector3(50.0 * side, ty, -176.4), Vector3(8.0, 8.0, 1.0), "dark")
			_tube(d, Vector3(50.0 * side, ty, -177.0))
		for tx in [-3.0, 3.0]:
			_box(d, Vector3(11.0 * side + tx, 24.0, -182.4), Vector3(4.6, 4.6, 1.0), "dark")
			_tube(d, Vector3(11.0 * side + tx, 24.0, -183.0))
	_text(d, "UNN", hull_point(head, -158.0, "left", 0.0, 0.3, 0.9), Vector3.LEFT, Vector3.UP, 9.0)
	_text(d, "UNN", hull_point(head, -158.0, "right", 0.0, 0.3, 0.9), Vector3.RIGHT, Vector3.UP, 9.0)
	# Tower: armored decks, dorsal spine plate, docking bays, banding
	_plate(d, tower, -134.0, -52.0, "top", -0.45, 0.45, 1.4, "hull3", ch)
	_plate(d, tower, -134.0, -52.0, "bottom", -0.45, 0.45, 1.4, "hull3", ch)
	for f in ["left", "right"]:
		_plate(d, tower, -128.0, -100.0, f, -0.4, 0.4, 0.8, "accent", ch)
		_hatch(d, hull_point(tower, -34.0, f, 0.0, ch, 0.3), FACE_NORMALS[f], 40.0, 22.0, 1.6)
	for z in [-100.0, -52.0]:
		_band(d, tower, z, z + 3.0, "stripe", 0.9, ch)
		_band(d, tower, z + 3.0, z + 8.0, "hull2", 0.7, ch)
	_ring(d, Vector3.ZERO, [[-2.0, 39.4], [1.0, 39.4]], "stripe", Basis.IDENTITY, 24)
	_windows(d, tower, -130.0, -60.0, [0.75, -0.75], 1.4, ch, 1)
	_windows(d, block, 30.0, 56.0, [0.4], 1.4, 0.3, 2)
	_mast(d, hull_point(tower, -60.0, "top", 0.7, ch), 14.0, 0.6)
	_dish(d, hull_point(tower, -80.0, "top", -0.7, ch), Vector3(-0.3, 1, -0.2), 5.0)
	_band(d, block, 30.0, 33.0, "stripe", 1.0, 0.3)
	# Drive cluster: six pods in a hexagonal ring, one drive each
	for k in 6:
		var a := PI * 0.5 + k * PI / 3.0
		var rb := Basis(Vector3.BACK, a - PI * 0.5)   # local +Y points radially out
		var pod := [_sec(56, 28, 16, 36), _sec(70, 36, 36, 40), _sec(148, 38, 40, 44), _sec(154, 34, 34, 42)]
		_loft(d, pod, "hull", Transform3D(rb, Vector3.ZERO), {"chamfer": 0.3, "greeble": 10})
		var radial := Vector3(cos(a), sin(a), 0)
		var tang := Vector3(-sin(a), cos(a), 0)
		_strip(d, radial * 64.4 + Vector3(0, 0, 78), radial * 64.4 + Vector3(0, 0, 146), radial, 0.8, 26.0, "hull3")
		_strip(d, radial * 64.8 + Vector3(0, 0, 104), radial * 64.8 + Vector3(0, 0, 108), radial, 0.8, 30.0, "stripe")
		for sg in [-1.0, 1.0]:
			_strip(d, radial * 44 + tang * sg * 19.4 + Vector3(0, 0, 76), radial * 44 + tang * sg * 19.4 + Vector3(0, 0, 146), tang * sg,
				0.8, 30.0, "hull3")
		var np := radial * 37.0
		_bell(d, np, [[148, 15], [153, 15.5], [154.6, 12]], "hull2", Basis.IDENTITY, 18)
		_bell(d, np, [[155, 11], [162, 12.5], [172, 14], [184, 15.5], [188, 16]], "engine", Basis.IDENTITY, 20)
		for rz in [166.0, 176.0]:
			_ring(d, np, [[rz, 14.4], [rz + 2.5, 14.9]], "metal", Basis.IDENTITY, 20)
		d.drives.append({"pos": np + Vector3(0, 0, 188), "radius": 13.0})
		# Petal fin between this pod and the next
		var mid := Vector3(cos(a + PI / 6.0), sin(a + PI / 6.0), 0)
		_fin(d, mid * 50.0 + Vector3(0, 0, 138), mid + Vector3(0, 0, 0.35), 18.0, 34.0, 2.4, "hull3")
	_bell(d, Vector3.ZERO, [[156, 20], [160, 18]], "hull2", Basis.IDENTITY, 6)
	_ring(d, Vector3.ZERO, [[159.8, 12.0], [160.4, 12.0]], "stripe", Basis.IDENTITY, 24)
	_rcs_ring(d, head, [-162.0], 2.6, ["top", "bottom"], 0.3)
	_rcs_ring(d, block, [44.0], 3.0, ["left", "right"], 0.3)
	_light(d, Vector3(-58.0, 0, -160.0), "red", 2.0)
	_light(d, Vector3(58.0, 0, -160.0), "green", 2.0)
	_light(d, hull_point(tower, -30.0, "top", 0.0, ch, 1.0), "white", 2.0)
	# Weapons: dorsal and ventral Farren-pattern turrets on the turret block
	_railgun(d, "turret", Vector3(0, 45.0, 42.0), Vector3.UP, RAIL_HEAVY, Vector3(0, 49.0, 42.0), Vector3(22, 12, 36), 480.0)
	_railgun(d, "turret", Vector3(0, -45.0, 42.0), Vector3.DOWN, RAIL_HEAVY, Vector3(0, -49.0, 42.0), Vector3(22, 12, 36), 480.0)
	for side in [-1.0, 1.0]:
		var f := "left" if side < 0 else "right"
		for z in [-120.0, -80.0, -40.0]:
			_pdc(d, hull_point(tower, z, f, 0.75 if z != -80.0 else -0.75, ch, 0.4), Vector3(side, 0.3, 0))
		_pdc(d, hull_point(block, 44.0, f, 0.5, 0.3, 0.4), Vector3(side, 0.3, 0))
	_pdc(d, hull_point(tower, -112.0, "top", 0.7, ch, 0.4), Vector3.UP)
	_pdc(d, hull_point(tower, -112.0, "bottom", -0.7, ch, 0.4), Vector3.DOWN)
	for k in [1, 2, 4, 5]:
		var a: float = PI * 0.5 + k * PI / 3.0
		var radial := Vector3(cos(a), sin(a), 0)
		_pdc(d, radial * 65.2 + Vector3(0, 0, 118), radial)
	# Modules
	_module(d, "cic", "cic", "Combat Information Center", Vector3(0, 0, -64), Vector3(24, 18, 30), 650.0, false, 25.0)
	_module(d, "quarters", "compartment", "Fwd Crew Decks", Vector3(0, 0, -110), Vector3(44, 30, 40), 850.0, false, 15.0)
	_module(d, "quarters2", "compartment", "Aft Crew Decks", Vector3(0, 8, -28), Vector3(46, 30, 30), 700.0, false, 15.0)
	_module(d, "engineering", "compartment", "Engineering", Vector3(0, 0, 40), Vector3(56, 40, 30), 900.0, false, 25.0)
	_module(d, "reactor", "reactor", "Fusion Reactor", Vector3(0, 0, 92), Vector3(32, 30, 36), 1050.0, false, 60.0)
	_module(d, "drive", "drive", "Epstein Drives", Vector3(0, 0, 138), Vector3(44, 40, 30), 1150.0, false, 60.0)
	_module(d, "rcs_fore", "rcs", "Fwd Thrusters", Vector3(0, 0, -162), Vector3(44, 36, 16), 380.0, true, 15.0)
	_module(d, "rcs_aft", "rcs", "Aft Thrusters", Vector3(0, 0, 44), Vector3(70, 44, 8), 380.0, true, 15.0)
	_module(d, "sensors", "sensors", "Primary Sensors", Vector3(0, 30, -80), Vector3(24, 6, 44), 330.0, true, 10.0)
	_module(d, "magazine", "magazine", "Fwd Torpedo Magazine", Vector3(0, -6, -150), Vector3(40, 22, 20), 650.0, false, 30.0, true)
	_module(d, "magazine2", "magazine", "Flank Torpedo Magazines", Vector3(0, 6, -128), Vector3(48, 16, 14), 650.0, false, 30.0, true)
	_crew(d, "captain", Vector3(0, 4, -62))
	_crew(d, "pilot", Vector3(4, 2, -72))
	_crew(d, "gunner", Vector3(-4, 2, -70))
	_crew(d, "gunner", Vector3(-6, 0, -56))
	_crew(d, "engineer", Vector3(0, 6, 92))
	_crew(d, "engineer", Vector3(10, -4, 40))
	_crew(d, "engineer", Vector3(-8, 2, 130))
	_crew(d, "crew", Vector3(0, 4, -110))
	_crew(d, "crew", Vector3(0, 10, -28))
	_crew(d, "crew", Vector3(-20, -6, 40))
	_crew(d, "crew", Vector3(10, -8, -150))
	_crew(d, "crew", Vector3(10, 2, -20))
	return d
