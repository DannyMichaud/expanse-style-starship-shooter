class_name ShipStructure
extends RefCounted
## A ship's structural integrity, apart from what its components still do:
## the joints holding its hull sections (ShipDefs._section) together. A slug
## through a drive wrecks the drive but leaves the hull in one piece; what
## wrenches a joint apart is a warhead going off near it, or enough rounds
## punched through it. A joint that fails tears its side of the ship away
## from the reactor's section (Ship.break_away). Bracing a damaged joint is
## slow work that never makes it whole again.

## Joint integrity per m² of contact (ShipBuilder._joint), per 100 mm of the
## class's armor: a thin pylon on a lightly built hull goes first.
const HP_PER_M2 := 0.6
const BLAST := 1.0           # warhead damage reaching a joint, per unit blast damage
const BLAST_REACH := 2.0     # the shock carries this much farther through structure than the blast
const INTERNAL_SHOCK := 0.09 # fraction of damage inside a compartment transmitted into its frames
const INTERNAL_REACH := 1.5  # limited by intervening bulkheads
const KINETIC := 0.45        # a slug punching through a joint, per unit slug damage
const KINETIC_REF := 200.0   # round damage below which the hole, and the harm, shrinks (PDC rounds)
const KINETIC_CAP := 0.4     # of a joint's integrity one round can take: no single slug cuts a ship in two
const SURFACE := 0.12        # a round stopped by the plating over one
const SURFACE_REACH := 2.0   # m around a joint that plating hits count
## Bracing a joint is far slower than patching a component back to working
## (ShipModule: ~1% of its hp per s per crew), and never makes it whole.
const REPAIR_RATE := 0.001   # of a joint's integrity braced per s, per repair crew
const REPAIR_CAP := 0.5      # bracing restores a joint to at most this much of it
## Once a joint is down to this much, the hull it would leave torn is built
## ahead of time (ShipBuilder.prefetch_fracture), so it is ready if it goes.
const PREFETCH_AT := 0.6


class Joint:
	var index: int           # in layout.joints
	var a: int               # the two sections it holds together
	var b: int
	var region: AABB         # ship space: where the two hulls meet
	var area: float
	var max_hp: float
	var hp: float
	var last_hit := -100.0
	var prefetched := false

	func frac() -> float:
		return hp / max_hp

	func needs_repair() -> bool:
		return hp > 0.0 and hp < max_hp * REPAIR_CAP - 0.01

	func brace(amount: float) -> void:
		hp = minf(max_hp * REPAIR_CAP, hp + amount)


## One snapshot per internal failure. A section has one parent in the hull
## layout, so the route to it is unique. An unreachable section stays at INF.
class FailurePaths:
	var origin: Vector3
	var travel := PackedFloat64Array()
	var entry: Array[AABB] = []

	func distance_to(section: int, box: AABB) -> float:
		if is_inf(travel[section]):
			return INF
		# Bound travel by both the straight line and the gaps between
		# consecutive contact patches. Broad joints can transmit anywhere
		# along their face without forcing a detour through the centre.
		var region := entry[section]
		var gap := Vector3.ZERO.max(region.position - box.end).max(box.position - region.end)
		return maxf(Ship.aabb_distance(box, origin), travel[section] + gap.length())


var ship: Ship
var layout: Dictionary          # the class's (ShipBuilder._layout)
var joints: Array[Joint] = []   # holding attached sections together, intact or not yet torn
var attached: int               # bitmask of sections still part of the ship
var _failed: Array[Joint] = []  # torn since the last flush()
var _deck_min := PackedVector3Array()
var _deck_max := PackedVector3Array()
var _deck_centres := PackedVector3Array()
var _deck_sections := PackedInt32Array()


func _init(p_ship: Ship, p_layout: Dictionary) -> void:
	ship = p_ship
	layout = p_layout
	# All section lookups use the immutable tagged layout even after a separation.
	for tag in layout.tagged:
		var box: AABB = tag[0]
		_deck_min.append(box.position)
		_deck_max.append(box.end)
		_deck_centres.append(box.get_center())
		_deck_sections.append(tag[1])
	attached = (1 << layout.sections.size()) - 1
	for ji in layout.joints.size():
		var jd: Dictionary = layout.joints[ji]
		var j := Joint.new()
		j.index = ji
		j.a = jd.a
		j.b = jd.b
		j.region = jd.region
		j.area = jd.area
		j.max_hp = HP_PER_M2 * jd.area * ship.armor / 100.0 * float(layout.sections[jd.a].strength)
		j.hp = j.max_hp
		joints.append(j)


func broken_up() -> bool:
	return attached != (1 << layout.sections.size()) - 1


## Match ShipBuilder.nearest_section, including its overlap and tie
## rules. Travelling crew query every step, so use packed bounds and
## only measure centre distance for candidates still in contention.
func section_at(p: Vector3) -> int:
	var best := INF
	var best_c := INF
	var section := 0
	for i in _deck_min.size():
		var d := p.clamp(_deck_min[i], _deck_max[i]).distance_to(p)
		if d >= best + 1e-4:
			continue
		var c := _deck_centres[i].distance_squared_to(p)
		if d < best - 1e-4 or c < best_c:
			best = d
			best_c = c
			section = _deck_sections[i]
	return section


func has_section(si: int) -> bool:
	return attached & (1 << si) != 0


# --- Damage -------------------------------------------------------------------

## Snapshot the intact tree before applying this failure, including previous
## cuts awaiting flush(). A seam failing in this event cannot retroactively
## change its propagation according to module or joint iteration order.
func failure_paths(p: Vector3) -> FailurePaths:
	var paths := FailurePaths.new()
	paths.origin = p
	paths.travel.resize(layout.sections.size())
	paths.travel.fill(INF)
	paths.entry.resize(layout.sections.size())
	var start := section_at(p)
	if not has_section(start):
		return paths
	paths.travel[start] = 0.0
	paths.entry[start] = AABB(p, Vector3.ZERO)
	var pending: Array[int] = [start]
	while not pending.is_empty():
		var section: int = pending.pop_back()
		for j in joints:
			if j.hp <= 0.0 or (j.a != section and j.b != section):
				continue
			var other := j.b if j.a == section else j.a
			if is_inf(paths.travel[other]):
				paths.travel[other] = paths.distance_to(section, j.region)
				paths.entry[other] = j.region
				pending.append(other)
	return paths


## Distance to the contact patch, so a blast next to one end of a long
## joint still loads it. Both external and internal hits spend its real HP.
func blast(p: Vector3, radius: float, dmg: float, report: Array, internal := false,
		paths: FailurePaths = null) -> void:
	if internal and paths == null:
		paths = failure_paths(p)
	var reach := radius * (INTERNAL_REACH if internal else BLAST_REACH)
	var shock := dmg * (INTERNAL_SHOCK if internal else BLAST)
	for j in joints:
		# On the section tree the farther endpoint is entered via this joint.
		var d := maxf(paths.travel[j.a], paths.travel[j.b]) if internal else Ship.aabb_distance(j.region, p)
		if d < reach:
			damage(j, shock * (1.0 - d / reach), report)


## A round stopped by the plating at ship-local `p`.
func surface_hit(p: Vector3, dmg: float, report: Array) -> void:
	for j in joints:
		if Ship.aabb_distance(j.region, p) < SURFACE_REACH:
			damage(j, _holed(dmg) * SURFACE, report)


## A round of `dmg` punching through joint `j`.
func pierce(j: Joint, dmg: float, report: Array) -> void:
	damage(j, minf(_holed(dmg) * KINETIC, j.max_hp * KINETIC_CAP), report)


## Round damage as it tells on structure: a 40 mm hole hardly weakens a
## frame, a slug's tears a breach through it.
static func _holed(dmg: float) -> float:
	return dmg * minf(1.0, sqrt(dmg / KINETIC_REF))


## Joints on the line from ship-local `p` along `dir`, as DamageModel path
## items: [entry distance, 2, Joint, span inside].
func path_items(p: Vector3, dir: Vector3, items: Array) -> void:
	for j in joints:
		var iv := Ship.ray_aabb(p, dir, j.region)
		if iv.y > 0.0:
			items.append([iv.x, 2, j, iv.y - iv.x])


func damage(j: Joint, amount: float, report: Array) -> void:
	if j.hp <= 0.0 or amount <= 0.0:
		return
	j.last_hit = ship.battle.time
	j.hp = maxf(0.0, j.hp - amount)
	if not j.prefetched and j.hp < j.max_hp * PREFETCH_AT:
		j.prefetched = true
		ShipBuilder.prefetch_fracture(ship.def, _split(j))
	if j.hp <= 0.0:
		_failed.append(j)
		report.append("Structural failure")


## Tears away whatever the joints failed since the last call cut off from the
## reactor's section. Damage is resolved first and separation after, so a hit
## never lands on something that broke away earlier in the same hit.
func flush(motion := {}, flare := {}, release := {}) -> void:
	if _failed.is_empty():
		return
	var torn := _failed.duplicate()
	_failed.clear()
	var parts := _split()
	var keep := parts[0]
	var lost := attached & ~keep
	if lost == 0:
		return
	var groups: Array[int] = parts.slice(1)
	attached = keep
	var left: Array[Joint] = []
	for j in joints:
		if has_section(j.a) and has_section(j.b):
			left.append(j)
	joints = left
	ship.break_away(groups, torn, motion, flare, release)


## Reuse the section removal path on clients so the module and crew indices
## used by the next telemetry packet still match. Late joins only need the
## surviving hull. Live events include the motion of each detached piece.
func apply_remote_break(keep: int, motion: Dictionary, flare := {}, release := {}) -> void:
	var lost := attached & ~keep
	if lost == 0 or not ship.net_remote:
		return
	for j in joints:
		var a := 1 << j.a
		var b := 1 << j.b
		if (a | b) & lost == 0:
			continue
		var separated := (keep & a != 0) != (keep & b != 0)
		for mask: int in motion:
			if (mask & a != 0) != (mask & b != 0):
				separated = true
				break
		if separated:
			j.hp = 0.0
			_failed.append(j)
	flush(motion, flare, release)


## How the ship comes apart over its failed joints (and `cut`, if given):
## [sections left with the reactor's, then each piece that comes away
## together and flies off on its own] as bitmasks.
func _split(cut: Joint = null) -> Array[int]:
	var keep := _reach(layout.core, cut)
	var out: Array[int] = [keep]
	var rest := attached & ~keep
	while rest != 0:
		var g := _reach(_lowest_bit(rest), cut) & rest
		out.append(g)
		rest &= ~g
	return out


## Sections reachable from section `start` over intact joints other than
## `cut` (bitmask).
func _reach(start: int, cut: Joint = null) -> int:
	var mask := 1 << start
	var grew := true
	while grew:
		grew = false
		for j in joints:
			if j.hp <= 0.0 or j == cut:
				continue
			var ma := 1 << j.a
			var mb := 1 << j.b
			if (mask & ma != 0) != (mask & mb != 0):
				mask |= ma | mb
				grew = true
	return mask & attached


static func _lowest_bit(m: int) -> int:
	var i := 0
	while m & (1 << i) == 0:
		i += 1
	return i

