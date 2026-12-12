class_name ShipDefs
extends RefCounted
## Ship class registry and the construction helpers class definitions use:
## geometry parts, internal modules, crew stations and weapon mounts. Each
## class lives in scripts/ships/. All coordinates are ship-local meters with
## the nose toward -Z, the drive toward +Z and "up" toward +Y.

const G := 9.81

const FACTION_MCRN := "MCRN"
const FACTION_UNN := "UNN"
const FACTION_LACONIA := "LACONIA"
const FACTION_JOVIAN := "JOVIAN"
const FACTION_CHORUS := "CHORUS"
const FACTION_OUTER := "OUTER"
const FACTION_SOL := "SOL"
const FACTION_ORDER := [FACTION_MCRN, FACTION_UNN, FACTION_LACONIA, FACTION_JOVIAN, FACTION_CHORUS]

## Railgun / weapon templates. pen = penetration (mm RHA equivalent),
## dmg = base damage, muzzle = m/s, reload = seconds.
const RAIL_LIGHT := {"pen": 1600.0, "dmg": 320.0, "muzzle": 9000.0, "reload": 8.0, "range": 30000.0}
const RAIL_KEEL := {"pen": 2200.0, "dmg": 380.0, "muzzle": 9500.0, "reload": 9.0, "range": 35000.0}
const RAIL_HEAVY := {"pen": 3000.0, "dmg": 460.0, "muzzle": 10000.0, "reload": 10.0, "range": 45000.0}
## Donnager's VX-12 "Foehammer" ultra-heavy turrets: the highest-spec ship
## railguns in the system when the class was built.
const RAIL_ULTRA := {"pen": 3600.0, "dmg": 560.0, "muzzle": 11000.0, "reload": 11.0, "range": 45000.0}
const RAIL_MEDIUM := {"pen": 2600.0, "dmg": 420.0, "muzzle": 9500.0, "reload": 9.0, "range": 38000.0}
## Amun-Ra spine gun: the smallest railgun ever fitted, badly out-ranged.
const RAIL_SPINE := {"pen": 1500.0, "dmg": 300.0, "muzzle": 8000.0, "reload": 7.0, "range": 16000.0}
## Jovian industrial coilguns & siege mass-driver: brutal kinetic output & fast cycling.
const RAIL_COIL_RAPID := {"pen": 2000.0, "dmg": 360.0, "muzzle": 9200.0, "reload": 5.5, "range": 27000.0}
const RAIL_SIEGE_DRIVER := {"pen": 4500.0, "dmg": 680.0, "muzzle": 10600.0, "reload": 11.5, "range": 42000.0}
## Laconian protomolecule-era railguns & the Magnetar Axial Magnetic Field Projector.
const RAIL_LACONIAN_LIGHT := {"pen": 2800.0, "dmg": 450.0, "muzzle": 11500.0, "reload": 7.5, "range": 40000.0}
const RAIL_LACONIAN_HEAVY := {"pen": 4300.0, "dmg": 640.0, "muzzle": 12800.0, "reload": 9.0, "range": 52000.0}
const RAIL_MAGNETIC := {"pen": 9500.0, "dmg": 1950.0, "muzzle": 24000.0, "reload": 22.0, "range": 65000.0, "superweapon": true}

const FACTION_INFO := {
	"MCRN": {
		"name": "Martian Congressional Republic Navy", "short": "MCRN",
		"hud_color": Color(1.0, 0.42, 0.3),
		"doctrine_blurb": "Martian standoff precision — longer-ranged railguns, disciplined PDC nets, and bait-and-hammer ToT salvos.",
	},
	"UNN": {
		"name": "United Nations Navy", "short": "UNN",
		"hud_color": Color(0.4, 0.7, 1.0),
		"doctrine_blurb": "Solar mass & Wall of Battle — heavy dreadnought line anchors, stealth flankers, and overwhelming escort numbers.",
	},
	"LACONIA": {
		"name": "Laconian Imperial Navy", "short": "LACONIA",
		"hud_color": Color(0.62, 0.56, 1.0),
		"doctrine_blurb": "Alien-grown carbon-silicate hulls that self-heal under fire, extreme-range overmatch, and the dreaded Magnetar Magnetic Field Projector.",
	},
	"JOVIAN": {
		"name": "Jovian Free Syndicate", "short": "JOVIAN",
		"hud_color": Color(0.95, 0.78, 0.22),
		"doctrine_blurb": "Armored Hammer-Charge brawlers — twin-keel foundry hulls with thick slag-tungsten plating and rapid-cycling heavy coilguns.",
	},
	"CHORUS": {
		"name": "Aegis Chorus Directorate", "short": "CHORUS",
		"hud_color": Color(0.18, 0.90, 0.72),
		"doctrine_blurb": "High-G Swarm Saturation — ultra-agile tri-wing hulls, blinding ECM shrouds, and relentless 3D pincer torpedo storms.",
	},
	"OUTER": {
		"name": "Outer Coalition (Laconia · Jovian · Chorus)", "short": "OUTER",
		"hud_color": Color(0.56, 0.72, 1.0),
		"doctrine_blurb": "Combined Laconian dreadnoughts, Jovian armored brawlers, and Chorus swarm carriers pressing an all-out assault on Sol.",
	},
	"SOL": {
		"name": "United Sol Defense Fleet (MCRN · UNN)", "short": "SOL",
		"hud_color": Color(1.0, 0.56, 0.28),
		"doctrine_blurb": "Joint Earth-Mars emergency armada uniting Donnager and Truman dreadnoughts against the Outer Coalition.",
	},
}

const FACTION_TECH := {
	"MCRN": {"rail_range": 1.25, "torp_range": 1.3, "rail_spread": 0.6, "pdc_spread": 0.75, "pdc_hp": 1.5, "stand_in": 0.8, "repair": 1.3},
	"UNN": {"rail_range": 1.0, "torp_range": 1.0, "rail_spread": 1.0, "pdc_spread": 1.0, "pdc_hp": 1.0, "stand_in": 0.65, "repair": 1.0},
	"LACONIA": {"rail_range": 1.45, "torp_range": 1.45, "rail_spread": 0.4, "pdc_spread": 0.55, "pdc_hp": 2.0, "stand_in": 0.92, "repair": 2.2},
	"JOVIAN": {"rail_range": 1.05, "torp_range": 0.9, "rail_spread": 0.85, "pdc_spread": 0.9, "pdc_hp": 1.65, "stand_in": 0.78, "repair": 1.55},
	"CHORUS": {"rail_range": 1.15, "torp_range": 1.55, "rail_spread": 0.72, "pdc_spread": 0.65, "pdc_hp": 1.2, "stand_in": 0.82, "repair": 1.15},
	"OUTER": {"rail_range": 1.25, "torp_range": 1.35, "rail_spread": 0.65, "pdc_spread": 0.70, "pdc_hp": 1.6, "stand_in": 0.84, "repair": 1.6},
	"SOL": {"rail_range": 1.15, "torp_range": 1.15, "rail_spread": 0.80, "pdc_spread": 0.85, "pdc_hp": 1.25, "stand_in": 0.72, "repair": 1.15},
}

## Paint schemes, picked by a class's `livery` (its faction's by default).
## hull3 is the hull color lightened by `trim`, for tonal breakup at scale.
const LIVERIES := {
	"MCRN": {
		# Near-black armor with orange livery and white lettering.
		"hull": Color(0.19, 0.19, 0.2),
		"hull2": Color(0.1, 0.1, 0.105),
		"accent": Color(0.74, 0.27, 0.08),
		"stripe": Color(0.42, 0.24, 0.14),   # copper trim
		"text": Color(0.84, 0.84, 0.8),
		"trim": 0.18, "roughness": 0.75,
		"greebles": ["hull2", "hull", "metal"],
	},
	"UNN": {
		# Pale grey plating, UN-blue panels and yellow hazard banding.
		"hull": Color(0.62, 0.63, 0.65),
		"hull2": Color(0.34, 0.35, 0.37),
		"accent": Color(0.22, 0.4, 0.68),
		"stripe": Color(0.86, 0.63, 0.12),
		"text": Color(0.1, 0.14, 0.22),
		"trim": 0.14, "roughness": 0.9,
		"greebles": ["hull2", "hull3", "metal"],
	},
	"PROTOGEN": {
		# Radar-absorbent black facets with faint gunmetal seams.
		"hull": Color(0.075, 0.078, 0.086),
		"hull2": Color(0.042, 0.043, 0.048),
		"accent": Color(0.11, 0.115, 0.125),
		"stripe": Color(0.2, 0.21, 0.23),
		"text": Color(0.3, 0.31, 0.33),
		"trim": 0.05, "roughness": 0.55,
		"greebles": ["hull2", "hull", "dark"],
	},
	"LACONIA": {
		# Grown carbon-silicate: seamless lacquered blue-black hull, pale bone
		# Ex-MCRN yards: gunmetal plating, imperial-blue paint, silver lettering.
		# "alien" is the protomolecule's grown carbon-silicate (Magnetar hulls,
		# growths on the human-built classes); "glow" its cold blue light.
		"hull": Color(0.2, 0.21, 0.23),
		"hull2": Color(0.1, 0.105, 0.115),
		"accent": Color(0.27, 0.31, 0.38),
		"stripe": Color(0.13, 0.22, 0.45),
		"text": Color(0.8, 0.83, 0.88),
		"glow": Color(0.13, 0.32, 0.56),
		"alien": Color(0.06, 0.07, 0.095),
		"trim": 0.12, "roughness": 0.6,
		"greebles": ["hull2", "metal", "hull3"],
	},
	"JOVIAN": {
		# Foundry iron: worn olive slag-composite armour over dark gunmetal
		# frames, rust trim, hazard gold kept to markings.
		"hull": Color(0.3, 0.31, 0.26),
		"hull2": Color(0.13, 0.135, 0.12),
		"accent": Color(0.8, 0.58, 0.12),
		"stripe": Color(0.5, 0.22, 0.08),
		"text": Color(0.92, 0.86, 0.62),
		"glow": Color(0.6, 0.32, 0.08),
		"trim": 0.12, "roughness": 0.86,
		"greebles": ["hull2", "metal", "hull3"],
	},
	"CHORUS": {
		# Deep-teal carbon lattice, grey ceramic nose shells and collars,
		# fine jade light along its seams.
		"hull": Color(0.12, 0.2, 0.22),
		"hull2": Color(0.06, 0.1, 0.115),
		"accent": Color(0.1, 0.3, 0.28),
		"stripe": Color(0.34, 0.37, 0.36),   # ceramic (matte paint)
		"text": Color(0.75, 0.88, 0.85),
		"glow": Color(0.03, 0.22, 0.16),
		"trim": 0.14, "roughness": 0.42, "metallic": 0.35,
		"greebles": ["hull2", "hull2", "hull3"],
	},
}

const SURNAMES_MCRN := ["Okafor", "Ramirez", "Kaur", "Draper", "Sato", "Castillo", "Haas", "Mendez",
	"Volkov", "Adeyemi", "Takeda", "Ortega", "Mehta", "Kowalski", "Farouk", "Lindqvist", "Brandt",
	"Idris", "Quintero", "Novak", "Ashford", "Yilmaz", "Ferreira", "Hoang"]
const SURNAMES_UNN := ["Chen", "Nguyen", "Park", "Ito", "Ruiz", "Delacroix", "Mbeki", "Sørensen",
	"Gupta", "O'Neil", "Rossi", "Tanaka", "Kowal", "Afolabi", "Moreau", "Singh", "Harlow", "Petrov",
	"Alvarez", "Lindgren", "Kimura", "Osei", "Varga", "Whitfield"]
const SURNAMES_LACONIA := ["Duarte", "Trejo", "Tanaka", "Singh", "Cortazar", "Overstreet", "Castillo",
	"Vance", "Keller", "Reyes", "Sato", "Mendoza", "Valdez", "Liao", "Morales", "Richter", "Kovacs",
	"Diaz", "Solis", "Voss", "Arias", "Brenner", "Nolan", "Tavares"]
const SURNAMES_JOVIAN := ["Kowalski", "Bauer", "Ndiaye", "Sokolov", "Drummer", "Bianchi", "Tavares",
	"Olsen", "Gomez", "Kessler", "Zalewski", "Bastos", "Kerr", "Saito", "Makarov", "Ramos", "Dahl",
	"Haddad", "Vega", "Kuhn", "Lopes", "Nieminen", "Brito", "Chavez"]
const SURNAMES_CHORUS := ["Lin", "Amina", "Vermeer", "Soren", "Nadia", "Chandra", "Kael", "Ibarra",
	"Mori", "Zahir", "Halvorsen", "Serrano", "Eze", "Lemaire", "Kato", "Bela", "Rao", "Svensson",
	"Mirza", "Orlov", "Teng", "Nassar", "Fuchs", "Yoon"]


static func surnames_for(fac: String) -> Array:
	match fac:
		FACTION_MCRN:
			return SURNAMES_MCRN
		FACTION_UNN:
			return SURNAMES_UNN
		FACTION_LACONIA:
			return SURNAMES_LACONIA
		FACTION_JOVIAN:
			return SURNAMES_JOVIAN
		FACTION_CHORUS:
			return SURNAMES_CHORUS
		_:
			return SURNAMES_UNN

const ROLE_RANK := {"captain": "Capt.", "pilot": "Lt.", "gunner": "Lt.", "engineer": "CPO", "crew": "PO"}
const ROLE_LABEL := {"strike": "STRIKE", "escort": "ESCORT", "capital": "CAPITAL"}
## Role hints by role and main armament ("keel", "turret" or "none").
const ROLE_HINT := {
	"strike": {
		"keel": "Fast flanker — slip around the enemy line, point the ship and put a keel slug through the target.",
		"turret": "Fast flanker — slip around the enemy line and rake the target with the turret.",
		"none": "Fast flanker — slip around the enemy line and put torpedoes into the target from close in.",
	},
	"escort": {
		"keel": "Screen the flagship with PDCs, add birds to fleet salvos and snipe with the keel gun.",
		"turret": "Screen the flagship with PDCs, add birds to fleet salvos and snipe with the turret.",
		"none": "Screen the flagship with PDCs and add birds to fleet salvos.",
	},
	"capital": {
		"keel": "Anchor of the line — trade keel-gun fire at standoff range while escorts cover you.",
		"turret": "Anchor of the line — trade heavy turret fire at standoff range while escorts cover you.",
		"none": "Anchor of the line — hold the center and fill the sky with torpedoes while escorts cover you.",
	},
}
const ROLE_TITLE := {"captain": "Captain", "pilot": "Pilot", "gunner": "Tactical", "engineer": "Engineer", "crew": "Damage Ctrl"}

## Ship classes in menu order; each is built by scripts/ships/<id>.gd, a
## ShipDefs subclass whose static build() returns the class definition.
const CLASSES := [
	"corvette", "heavy_frigate", "light_cruiser", "morrigan", "scirocco", "donnager",
	"amun_ra", "munroe", "leonidas", "nathan_hale", "truman",
	"pulsar", "proteus", "magnetar",
	"anvil", "crucible", "borealis",
	"vesper", "calyx", "helios",
]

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


## How to fly a class: its own `hint`, else by role and main armament.
static func role_hint(def: Dictionary) -> String:
	if def.has("hint"):
		return def.hint
	var arm := "none"
	for r in def.railguns:
		arm = r.kind
		if arm == "keel":
			break
	return ROLE_HINT.get(def.role, {}).get(arm, "")


static func get_def(id: String) -> Dictionary:
	_ensure()
	return _defs[id]


static func _ensure() -> void:
	if not _defs.is_empty():
		return
	for id in CLASSES:
		var d: Dictionary = load("res://scripts/ships/%s.gd" % id).build()
		_defs[d.id] = d
		_order.append(d.id)


# --- Construction helpers ---------------------------------------------------

static func _new_def(id: String, cls: String, faction: String, role: String, length: float) -> Dictionary:
	return {
		"id": id, "class_name": cls, "faction": faction, "livery": faction, "tech": FACTION_TECH[faction],
		"role": role, "length": length,
		"parts": [], "modules": [], "crew": [], "railguns": [], "pdcs": [], "tubes": [],
		"drives": [], "rcs_mounts": [], "lights": [], "sections": [], "description": "", "names": [],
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
		"section": opts.get("section", d.get("cursor", "")),
	})


static func _box(d: Dictionary, center: Vector3, size: Vector3, mat: String, collide := false, basis := Basis.IDENTITY) -> void:
	_loft(d, [_sec(-size.z * 0.5, size.x, size.y), _sec(size.z * 0.5, size.x, size.y)], mat,
		Transform3D(basis, center), {"chamfer": 0.0, "collide": collide})


## A skin bonded to an existing loft, in its own coordinate frame.
## It follows that loft onto wreckage without adding another hull box.
static func _skin(part: Dictionary, sections: Array, mat: String, chamfer := 0.45) -> void:
	if not part.has("skins"):
		part["skins"] = []
	part.skins.append({"xf": part.xf, "mat": mat, "sections": sections, "round": 0, "chamfer": chamfer})


## A formed cover or retaining shoe. Keep a flat mounting face along
## local -Y, with a clipped end return and bevels on the exposed edges.
static func _casting(d: Dictionary, center: Vector3, size: Vector3, mat: String, basis := Basis.IDENTITY) -> void:
	var end := size.z * 0.5
	# On short clamps the silhouette is all in the transverse cut.
	if size.z < minf(size.x, size.y) or maxf(size.x, size.y) < 8.0:
		_loft(d, [_sec(-end, size.x, size.y), _sec(end, size.x, size.y)], mat, Transform3D(basis, center),
			{"chamfer": 0.55, "collide": false})
		return
	var cut := minf(minf(size.x, size.y) * 0.26, end * 0.44)
	var lip := minf(cut * 0.93, size.y * 0.24)
	_loft(d, [_sec(-end, size.x - 2.0 * cut, size.y - lip, -lip * 0.5),
		_sec(-end + cut, size.x, size.y), _sec(end - cut, size.x, size.y),
		_sec(end, size.x - 2.0 * cut, size.y - lip, -lip * 0.5)], mat, Transform3D(basis, center),
		{"chamfer": 0.46, "collide": false})


## A folded channel sitting directly on its parent loft. Keeping the run
## with that part binds the whole assembly to one structural section.
static func _raceway(part: Dictionary, a: Vector3, b: Vector3, normal: Vector3,
		width: float, height: float, mat: String, clips := "metal") -> void:
	var axis := (b - a).normalized()
	var across := normal.cross(axis).normalized()
	var xf := Transform3D(Basis(across, axis.cross(across), axis), a)
	if not part.has("raceways"):
		part["raceways"] = []
	part.raceways.append({"xf": xf, "w": width, "h": height, "span": a.distance_to(b), "mat": mat, "clips": clips})


## The service collar is referenced to the deck, independent of ship size.
static func _coupling(part: Dictionary, center: Vector3, normal: Vector3) -> void:
	var across := normal.cross(Vector3.BACK).normalized()
	part["coupling"] = Transform3D(Basis(across, normal, across.cross(normal)), center)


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
## Return the centre of the swept tip cap for mounting a navigation light.
static func _fin(d: Dictionary, base: Vector3, dir: Vector3, span: float, chord: float, thick: float, mat: String) -> Vector3:
	var xf := Transform3D(axes(Vector3.BACK, dir), base)
	var sweep := chord * 0.3
	_loft(d, [_sec(0.0, chord, thick), _sec(span * 0.7, chord * 0.35, thick * 0.7, 0, chord * 0.2),
		_sec(span, 0.6, thick * 0.4, 0, sweep)], mat, xf, {"chamfer": 0.0, "collide": false})
	return xf * Vector3(sweep, 0, span)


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


## Structural section: a piece of hull that can be torn away from `parent`
## once the joint between them fails. Its collide lofts make it up; parts and
## components added while it is the current section (_in_section, or a loft's
## "section" opt) belong to it, and untagged ones to the section whose hull
## they are nearest. The joint's strength comes from the contact between the
## two hulls (ShipBuilder) scaled by `strength`. A class with no sections is
## one unbreakable piece.
static func _section(d: Dictionary, id: String, name: String, parent := "", strength := 1.0) -> void:
	d.sections.append({"id": id, "name": name, "parent": parent, "strength": strength})


## Makes `id` the section what is added from here on belongs to ("" = the
## nearest), until the next call.
static func _in_section(d: Dictionary, id: String) -> void:
	d["cursor"] = id


static func _drive(d: Dictionary, pos: Vector3, radius: float) -> void:
	d.drives.append({"pos": pos, "radius": radius, "section": d.get("cursor", "")})


static func _module(d: Dictionary, id: String, type: String, name: String, center: Vector3, size: Vector3,
		hp: float, external := false, density := 25.0, explosive := false) -> void:
	d.modules.append({"id": id, "type": type, "name": name, "center": center, "size": size, "hp": hp,
		"external": external, "density": density, "explosive": explosive, "section": d.get("cursor", "")})


static func _crew(d: Dictionary, role: String, pos: Vector3) -> void:
	d.crew.append({"role": role, "pos": pos, "section": d.get("cursor", "")})


static func _pdc(d: Dictionary, pos: Vector3, normal: Vector3) -> void:
	var idx: int = d.pdcs.size()
	var id := "pdc_%d" % idx
	var s: float = clampf(d.length * 0.012, 1.2, 4.0)
	# "scale": size of the turret model built on this mount.
	d.pdcs.append({"pos": pos, "normal": normal.normalized(), "module": id, "scale": s * 1.1, "section": d.get("cursor", "")})
	_module(d, id, "pdc", "PDC %d" % (idx + 1), pos, Vector3(s, s, s) * 1.6, 40.0 * d.tech.pdc_hp, true, 15.0)


static func _railgun(d: Dictionary, kind: String, pos: Vector3, normal: Vector3, tmpl: Dictionary,
		module_center: Vector3, module_size: Vector3, hp: float) -> void:
	var idx: int = d.railguns.size()
	var id := "rail_%d" % idx
	var r := tmpl.duplicate()
	r["range"] *= d.tech.rail_range
	r["kind"] = kind
	r["pos"] = pos
	r["normal"] = normal.normalized()
	r["module"] = id
	r["section"] = d.get("cursor", "")
	r["scale"] = module_size.x / 1.1 * 0.85   # turret model size (turret mounts only)
	d.railguns.append(r)
	var nm := "Magnetic Projector" if bool(r.get("superweapon", false)) else ("Keel Railgun" if kind == "keel" else "Railgun Turret %d" % (idx + 1))
	_module(d, id, "railgun", nm, module_center, module_size, hp, true, 40.0)


static func _tube(d: Dictionary, pos: Vector3, dir := Vector3.FORWARD) -> void:
	d.tubes.append({"pos": pos, "dir": dir.normalized(), "section": d.get("cursor", "")})


static func _light(d: Dictionary, pos: Vector3, kind: String, size := 0.4) -> void:
	d.lights.append({"pos": pos, "kind": kind, "size": size, "section": d.get("cursor", "")})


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


# --- Organic hulls (smooth lofts, seams and shells) -------------------------------

## Loft sections running smoothly through `keys` (sections as _sec makes
## them), `steps` per span: Catmull-Rom on the shape, z evenly between keys.
## For hulls that read as grown rather than plated.
static func _smooth(keys: Array, steps := 4) -> Array:
	var out: Array = []
	var n := keys.size()
	for i in n - 1:
		var p0: Array = keys[maxi(i - 1, 0)]
		var p1: Array = keys[i]
		var p2: Array = keys[i + 1]
		var p3: Array = keys[mini(i + 2, n - 1)]
		for st in steps:
			var t := float(st) / float(steps)
			var sec: Array = [lerpf(p1[0], p2[0], t)]
			for f in range(1, 5):
				sec.append(_catmull(p0[f], p1[f], p2[f], p3[f], t))
			sec[1] = maxf(sec[1], 0.05)
			sec[2] = maxf(sec[2], 0.05)
			out.append(sec)
	out.append((keys[n - 1] as Array).duplicate())
	return out


static func _catmull(a: float, b: float, c: float, d: float, t: float) -> float:
	var t2 := t * t
	return 0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t2 + (3.0 * b - a - 3.0 * c + d) * t2 * t)


## The part of loft `sections` between z0 and z1, as its own sections (to
## split one smooth hull between structural sections).
static func _span(sections: Array, z0: float, z1: float) -> Array:
	var out: Array = []
	for z: float in _knots(sections, z0, z1):
		var e := hull_extent(sections, z)
		out.append(_sec(z, e[0], e[1], e[2], e[3]))
	return out


## Sleeve round loft `sections` from z0 to z1, `out` proud of its skin:
## collars, ceramic nose caps, lit rings.
static func _collar(d: Dictionary, sections: Array, z0: float, z1: float, out: float, mat: String, round := 24) -> void:
	var secs := _span(sections, z0, z1)
	for s: Array in secs:
		s[1] += out * 2.0
		s[2] += out * 2.0
	_loft(d, secs, mat, Transform3D.IDENTITY, {"round": round, "collide": false})


## Point on the surface of round loft `sections` at z, `ang` round its axis
## (0 = starboard, PI/2 = top), pushed `out` beyond it.
static func round_point(sections: Array, z: float, ang: float, out := 0.0) -> Vector3:
	var e := hull_extent(sections, z)
	return Vector3(e[3] + cos(ang) * (e[0] * 0.5 + out), e[2] + sin(ang) * (e[1] * 0.5 + out), z)


## Bead hugging round loft `sections` along `ang` from z0 to z1, `size` thick,
## tapering off at both ends; `lift` raises it off the hull (a ridge rather
## than an inlaid seam). With mat "glow" it is a lit seam.
static func _seam(d: Dictionary, sections: Array, z0: float, z1: float, ang: float, size: float, mat: String,
		lift := 0.0, steps := 14) -> void:
	var secs: Array = []
	for i in steps + 1:
		var t := float(i) / float(steps)
		var z := lerpf(z0, z1, t)
		var p := round_point(sections, z, ang, lift)
		var k := maxf(pow(sin(PI * t), 0.4), 0.12)
		secs.append(_sec(z, size * k, size * k, p.y, p.x))
	_loft(d, secs, mat, Transform3D.IDENTITY, {"round": 6, "collide": false})


## Carapace plate over round loft `sections` from z0 to z1 on the face at
## `ang` (a multiple of PI/2): `span` of the hull's breadth there, `thick`
## proud of it at the middle, thinning to its tapered ends. Overlapping
## these reads as grown armour scales.
static func _shell(d: Dictionary, sections: Array, z0: float, z1: float, ang: float, span: float, thick: float,
		mat: String, steps := 10) -> void:
	var secs: Array = []
	var vert := absf(sin(ang)) > 0.5
	for i in steps + 1:
		var t := float(i) / float(steps)
		var z := lerpf(z0, z1, t)
		var e := hull_extent(sections, z)
		var k := pow(sin(PI * clampf(t * 1.15, 0.0, 1.0)), 0.5)   # blunt trailing edge
		var p := round_point(sections, z, ang, -thick * 0.35)
		var across: float = (e[0] if vert else e[1]) * span * maxf(k, 0.2)
		var th := thick * maxf(k, 0.15) * 2.0
		secs.append(_sec(z, across if vert else th, th if vert else across, p.y, p.x))
	_loft(d, secs, mat, Transform3D.IDENTITY, {"round": 12, "collide": false})


## Blade wing grown out of round loft `body` on `side` (-1 port, 1 starboard):
## `keys` [[z, span past the hull, thickness], ...] smoothed, so its plan is
## swept by how the span grows and falls along z. `dy` drops it below the
## hull's centre line.
static func _wing(d: Dictionary, body: Array, side: float, keys: Array, mat: String, dy := 0.0, opts := {}) -> Array:
	var ks: Array = []
	for k in keys:
		ks.append(_sec(k[0], k[1], k[2]))
	var secs: Array = []
	for k: Array in _smooth(ks, 4):
		var e := hull_extent(body, k[0])
		var root: float = e[0] * 0.5 * 0.75
		var w: float = k[1] + e[0] * 0.5 * 0.25
		secs.append(_sec(k[0], w, k[2], e[2] + dy, e[3] + side * (root + w * 0.5)))
	var o := {"round": 10, "collide": false}
	o.merge(opts, true)
	_loft(d, secs, mat, Transform3D.IDENTITY, o)
	return secs


# --- Industrial detail ---------------------------------------------------------

## Hazard chevrons: `count` diagonal stripes alternating `mat` and dark
## across a `width` x `height` patch centred at `c` on a face with normal `n`,
## `along` its long side.
static func _chevrons(d: Dictionary, c: Vector3, n: Vector3, along: Vector3, width: float, height: float,
		count: int, mat := "accent") -> void:
	var a := along.normalized()
	var up := n.cross(a).normalized()
	var step := width / float(count)
	for i in count:
		var x := -width * 0.5 + (float(i) + 0.5) * step
		var p0 := c + a * (x - height * 0.35) - up * height * 0.5
		var p1 := c + a * (x + height * 0.35) + up * height * 0.5
		_strip(d, p0, p1, n, 0.12, step * 0.5, mat if i % 2 == 0 else "dark")


## Radiator: a row of `count` thin vanes standing `height` off a face at
## `base` (normal `n`), spaced `pitch` along `along`, each `length` long
## across it.
static func _radiator(d: Dictionary, base: Vector3, n: Vector3, along: Vector3, count: int, pitch: float,
		height: float, length: float, mat := "metal") -> void:
	var a := along.normalized()
	var nn := n.normalized()
	var across := a.cross(nn).normalized()   # (right-handed with a, nn)
	for i in count:
		var p := base + a * (float(i) - float(count - 1) * 0.5) * pitch + nn * height * 0.5
		_box(d, p, Vector3(maxf(0.15, pitch * 0.12), height, length), mat, false, Basis(a, nn, across))
		# Preserve each blade's authored footprint and section assignment.
		# The renderer folds the exposed edge and fits a common carrier.
		d.parts[-1]["fin_pitch"] = pitch
	_box(d, base + nn * 0.2, Vector3(pitch * float(count), 0.4, length * 0.4), "hull2", false, Basis(a, nn, across))
	d.parts[-1]["radiator"] = Vector3(pitch, height, length)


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
	_face_loft(d, sections, _knots(sections, z0, z1), face, t0, t1, thick, chamfer, false, mat,
		{"chamfer": 0.35, "collide": collide})


## Protomolecule growth spreading over one face of a plated loft: a smooth
## "alien" blister from z0 to z1 across t0..t1, swelling to `thick` and
## tapering to nothing at its ends and edges.
static func _growth(d: Dictionary, sections: Array, z0: float, z1: float, face: String, t0: float, t1: float,
		thick: float, chamfer := 0.3, steps := 10) -> void:
	var zs: Array = []
	for i in steps + 1:
		zs.append(lerpf(z0, z1, float(i) / float(steps)))
	_face_loft(d, sections, zs, face, t0, t1, thick, chamfer, true, "alien", {"round": 12, "collide": false})


## Loft hugging `face` of `sections` at each z in `zs` across t0..t1, `thick`
## proud of it; `taper` swells it from nothing at the ends.
static func _face_loft(d: Dictionary, sections: Array, zs: Array, face: String, t0: float, t1: float, thick: float,
		chamfer: float, taper: bool, mat: String, opts: Dictionary) -> void:
	var n: Vector3 = FACE_NORMALS[face]
	# Build in a frame rotated about Z so the face normal is local +Y.
	var rot := Basis(Vector3.BACK, atan2(-n.x, n.y))
	var inv := rot.inverse()
	var secs: Array = []
	for i in zs.size():
		var z: float = zs[i]
		var k := maxf(pow(sin(PI * float(i) / float(zs.size() - 1)), 0.5), 0.08) if taper else 1.0
		var th := thick * k
		var tm := (t0 + t1) * 0.5
		var a := inv * hull_point(sections, z, face, lerpf(tm, t0, k), chamfer, th * 0.5 - 0.1)
		var b := inv * hull_point(sections, z, face, lerpf(tm, t1, k), chamfer, th * 0.5 - 0.1)
		var m := (a + b) * 0.5
		secs.append(_sec(z, maxf(absf(b.x - a.x), 0.05), th, m.y, m.x))
	_loft(d, secs, mat, Transform3D(rot, Vector3.ZERO), opts)


## Lit vein meandering along `face` of a plated loft from z0 to z1 about
## t, `amp` either side, `waves` times.
static func _vein(d: Dictionary, sections: Array, z0: float, z1: float, face: String, t: float, amp: float,
		chamfer: float, size: float, waves := 2.0, phase := 0.0, steps := 16) -> void:
	var n: Vector3 = FACE_NORMALS[face]
	var prev := Vector3.ZERO
	for i in steps + 1:
		var u := float(i) / float(steps)
		var p := hull_point(sections, lerpf(z0, z1, u), face, t + amp * sin(waves * TAU * u + phase), chamfer, 0.05)
		if i > 0:
			_strip(d, prev, p, n, size * 0.5, size * (0.4 + 0.6 * sin(PI * u)), "glow")
		prev = p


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
	# The four outlets share one exhaust envelope, seated just inside the lip.
	d.rcs_mounts.append({"pos": pos + y * (0.54 * s), "dir": y})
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


## Round painted emblem (e.g. the UN seal) on a flat face with
## outward `normal`: a pale disc with a smaller accent disc inside it.
static func _seal(d: Dictionary, center: Vector3, normal: Vector3, r: float) -> void:
	var z := normal.normalized()
	var ref := Vector3.UP if absf(z.y) < 0.9 else Vector3.BACK
	var x := ref.cross(z).normalized()
	var b := Basis(x, z.cross(x), z)
	_bell(d, center, [[0.0, r], [0.25, r]], "hull3", b, 16)
	_bell(d, center, [[0.0, r * 0.72], [0.4, r * 0.72]], "accent", b, 16)


## Carbon-silicate lace armor plate on one face of a loft
## between z0 and z1, spanning t0..t1 across it: a dark raised plate tiled
## with faceted hexagonal bosses about `cell` meters in radius.
static func _lace(d: Dictionary, sections: Array, z0: float, z1: float, face: String, t0: float, t1: float,
		chamfer := 0.3, cell := 6.0) -> void:
	_plate(d, sections, z0, z1, face, t0, t1, 0.8, "hull2", chamfer)
	var n: Vector3 = FACE_NORMALS[face]
	var bs := Basis(Vector3.BACK, n.cross(Vector3.BACK).normalized(), n)
	var w := cell
	var h := cell * 0.6
	var nz := maxi(1, int((z1 - z0) / (w * 1.4)))
	for iz in nz:
		var z := z0 + (z1 - z0) * (iz + 0.5) / nz
		var a := hull_point(sections, z, face, t0, chamfer, 0.7)
		var b := hull_point(sections, z, face, t1, chamfer, 0.7)
		var nv := maxi(1, int(a.distance_to(b) / (h * 2.0)) - iz % 2)
		for iv in nv:
			var p := a.lerp(b, (iv + 0.5 + 0.5 * (iz % 2)) / (nv + iz % 2))
			_loft(d, [_sec(0.0, w * 1.8, h * 1.8), _sec(0.9, w * 1.1, h * 1.1)], "hull2", Transform3D(bs, p),
				{"chamfer": 1.0, "collide": false})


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
	"J": [3, 5, 3, 0, 3, 0, 0, 0, 0, 0, 0, 1.5],
	"F": [0, 0, 0, 5, 0, 5, 3, 5, 0, 2.5, 2, 2.5],
	"L": [0, 5, 0, 0, 0, 0, 3, 0],
	"P": [0, 0, 0, 5, 0, 5, 3, 5, 3, 5, 3, 2.5, 3, 2.5, 0, 2.5],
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
	var sw := s * 0.68
	var x := -(text.length() * 4.4 - 1.4) * s * 0.5
	var depth := maxf(0.52, height * 0.69)
	var reach := r.abs() * (absf(x) + sw) + u.abs() * (height * 0.5 + sw) + n.abs() * depth
	var area := AABB(center - reach, reach * 2.0)
	for ch in text:
		var g: Array = GLYPHS.get(ch, [])
		for i in range(0, g.size(), 4):
			# Keep authored clearance for fixtures. ShipBuilder paints these footprints.
			var p0: Vector3 = center + r * (x + g[i] * s) + u * (g[i + 1] - 2.5) * s
			var p1: Vector3 = center + r * (x + g[i + 2] * s) + u * (g[i + 3] - 2.5) * s
			var dir := (p1 - p0).normalized()
			_strip(d, p0 - dir * sw * 0.5, p1 + dir * sw * 0.5, n, 0.12, sw, mat)
			d.parts.back().stencil = area
			d.parts.back().depth = depth
		x += 4.4 * s
