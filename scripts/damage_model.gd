class_name DamageModel
extends RefCounted
## War Thunder-style damage resolution in ship-local space: armor
## penetration with incidence angle, a penetrator path through modules and
## crew, spall cones, and blast falloff. Returns short hit-report strings.
##
## Ships have no hull hit points: damage lands on components and crew, and
## on the joints holding the hull's sections together (ShipStructure). A slug
## that gets through the armor punches clean through the ship, as in The
## Expanse, and what counts is whatever lies on its line (reactor, drive,
## magazines, crew, joints); a warhead wrecks everything around where it goes
## off, and wrenches nearby joints hardest of all.

const PATH_DAMAGE := 1.5       # damage to modules on the slug's line, per unit slug damage
const CREW_STOP := 5.0         # penetration a crew member's body soaks up
# What a gunner raking a hull goes for (weak_point): the magazine to set it
# off, then what keeps the ship fighting and moving, then its crew.
const AIM_VALUE := {"magazine": 3.0, "railgun": 2.0, "drive": 1.5, "cic": 1.5, "pdc": 1.2, "reactor": 1.0, "sensors": 0.8, "rcs": 0.5}
const AIM_CREW := 0.6

## Kinetic penetrator. `hit` comes from Ship.hit_test (local point/dir/normal).
static func kinetic(ship: Ship, hit: Dictionary, pen: float, dmg: float, spall_n: int, spall_len: float,
		spall_dmg: float, source: Ship) -> Array:
	var report: Array = []
	var p: Vector3 = hit.point
	var dir: Vector3 = hit.dir
	var n: Vector3 = hit.normal
	var cos_i := absf(dir.dot(n))
	# Every hit chips the plating it strikes, so a hull raked long enough on
	# one side lets everything through there.
	var plate: float = ship.plate(hit.box_i)
	ship.wear_armor(hit.box_i, dmg)
	var eff_armor := plate / maxf(cos_i, 0.25)
	if cos_i < 0.17 and pen < plate * 6.0:
		report.append("Ricochet")
		return report
	if pen <= eff_armor:
		_surface(ship, p, maxf(2.0, ship.length * 0.02), dmg * 0.5, source, report)
		ship.structure.surface_hit(p, dmg, report)
		if report.is_empty():
			report.append("Non-penetration")
		return report
	var remaining := pen - eff_armor
	if ship.crew_sys != null:
		ship.crew_sys.on_penetration(p, dmg, false)
	_surface(ship, p, 1.5 + ship.length * 0.005, dmg * 0.4, source, report)
	for it in _path_items(ship, p, dir):
		if remaining <= 0.0:
			break
		if it[1] == 0:
			var m: ShipModule = it[2]
			if remaining < m.shielding:
				ship.damage_module(m, dmg * ShipModule.SHIELDED_DAMAGE, source, report)
				break
			remaining -= m.shielding
			# A slug punches a hole: devastating to a small component, a
			# wound to a huge one.
			var hole := clampf(12.0 / m.aabb.size.length(), 0.25, 1.0)
			ship.damage_module(m, dmg * PATH_DAMAGE * hole * (1.0 + minf(it[3], 6.0) * 0.08), source, report)
			remaining -= _pass_cost(m, it[3])
		elif it[1] == 2:
			# Hull structure: the round tears through it on its way.
			ship.structure.pierce(it[2], dmg, report)
		else:
			ship.damage_crew(it[2], dmg * 0.6 + 45.0, source, report)
			remaining -= CREW_STOP
	for i in spall_n:
		_spall_ray(ship, p + dir * 0.3, _cone_dir(dir, 0.5), spall_len, spall_dmg, source, report)
	if report.is_empty():
		report.append("Penetration")
	return report


## Modules, living crew and structural joints on the line from local point
## `p` along `dir`, nearest first: [entry distance, 0 = module / 1 = crew /
## 2 = joint, it, span inside].
static func _path_items(ship: Ship, p: Vector3, dir: Vector3) -> Array:
	var items: Array = []
	for m in ship.modules:
		var iv := Ship.ray_aabb(p, dir, m.aabb)
		if iv.y > 0.0:
			items.append([iv.x, 0, m, iv.y - iv.x])
	for c in ship.crew:
		if c.dead():
			continue
		var t := Ship.ray_sphere(p, dir, c.pos, ship.crew_radius)
		if t >= 0.0:
			items.append([t, 1, c, 0.0])
	ship.structure.path_items(p, dir, items)
	items.sort_custom(func(a, b): return a[0] < b[0])
	return items


## Penetration a slug spends passing through `span` m of module `m` (past its
## shielding). Shot-up compartments stop less: sustained fire works its way in.
static func _pass_cost(m: ShipModule, span: float) -> float:
	return m.shielding + m.density * span * (0.25 + 0.75 * m.frac())


## Where on `ship` (local) rounds of `pen` fired from local point `from` do
## the most harm: the most valuable component or crew member they can still
## reach through the plating (as worn) and whatever lies in front of it,
## preferring ones already damaged but still working. Wrecked components are
## passed over, so a gunner walks fire across the hull as it comes apart.
## Returns [local point, the ShipModule or CrewMember there, or null].
static func weak_point(ship: Ship, from: Vector3, pen: float) -> Array:
	var cands: Array = []   # [value, point, what]
	for m in ship.modules:
		var v: float = AIM_VALUE.get(m.type, 0.0)
		if m.type == "magazine" and ship.torpedoes_left <= 0:
			v = AIM_VALUE.rcs
		if v <= 0.0:
			continue
		if m.functional():
			v *= 1.5 - m.frac()
		elif m.recoverable():
			v *= 0.3   # keep it down: wrecked, it can't be repaired
		else:
			continue
		cands.append([v, m.aabb.get_center(), m])
	for g in ship.pdcs:
		if g.ammo <= 0:   # a dry mount is worth little
			for cd in cands:
				if cd[2] == g.module:
					cd[0] *= 0.3
	for cm in ship.crew:
		if cm.capable():
			cands.append([AIM_CREW, cm.pos, cm])
	cands.sort_custom(func(a, b): return a[0] > b[0])
	# Reaching one scores at least 0.4 of its value: stop once none left can beat that.
	var best: Array = [Vector3.ZERO, null]
	var best_score := 0.0
	for cd in cands:
		if cd[0] <= best_score:
			break
		var s: float = cd[0] * _reach(ship, from, cd[1], cd[2], pen)
		if s > best_score:
			best_score = s
			best = [cd[1], cd[2]]
	return best


## 0 if rounds of `pen` from `from` can't get through to `target` at local
## point `to`, else 0.4..1 with how much penetration they arrive with.
static func _reach(ship: Ship, from: Vector3, to: Vector3, target: Variant, pen: float) -> float:
	var dir := (to - from).normalized()
	var entry := INF
	var box_i := -1
	for i in ship.hull_boxes.size():
		var r := Ship.ray_aabb(from, dir, ship.hull_boxes[i])
		if r.x >= 0.0 and r.x < entry:
			entry = r.x
			box_i = i
	if box_i < 0:
		return 1.0
	var p := from + dir * entry
	var plate: float = ship.plate(box_i)
	var cos_i := absf(dir.dot(Ship._aabb_normal(p, ship.hull_boxes[box_i])))
	if cos_i < 0.17 and pen < plate * 6.0:
		return 0.0
	var remaining := pen - plate / maxf(cos_i, 0.25)
	if remaining <= 0.0:
		return 0.0
	# What stands in front of it, in any order: a round is spent once the
	# total runs out, wherever along the line that happens (as in kinetic()).
	var t_to: float
	if target is ShipModule:
		t_to = Ship.ray_aabb(p, dir, target.aabb).x
		remaining -= target.shielding
	else:
		t_to = Ship.ray_sphere(p, dir, target.pos, ship.crew_radius)
	for m in ship.modules:
		if m == target:
			continue
		var iv := Ship.ray_aabb(p, dir, m.aabb)
		if iv.y > 0.0 and iv.x < t_to:
			remaining -= _pass_cost(m, iv.y - iv.x)
	for c in ship.crew:
		if c != target and not c.dead():
			var t := Ship.ray_sphere(p, dir, c.pos, ship.crew_radius)
			if t >= 0.0 and t < t_to:
				remaining -= CREW_STOP
	return 0.0 if remaining <= 0.0 else 0.4 + 0.6 * minf(remaining / pen, 1.0)


## Explosion centered at a ship-local point.
static func blast(ship: Ship, local_p: Vector3, radius: float, dmg: float, source: Ship) -> Array:
	var report: Array = []
	var shield := clampf(1.0 - ship.armor / 300.0, 0.4, 1.0)
	if ship.crew_sys != null:
		ship.crew_sys.on_penetration(local_p, dmg * shield, true)
	for m in ship.modules:
		var d := Ship.aabb_distance(m.aabb, local_p)
		if d < radius:
			var f := 1.0 - d / radius
			ship.damage_module(m, dmg * f * f * (1.0 if m.external else shield), source, report)
	for c in ship.crew:
		if c.dead():
			continue
		var d := maxf(0.0, c.pos.distance_to(local_p) - ship.crew_radius)
		if d < radius:
			var f := 1.0 - d / radius
			ship.damage_crew(c, dmg * f * f * 0.5 * shield, source, report, true)
	ship.structure.blast(local_p, radius, dmg, report)
	return report


static func _surface(ship: Ship, p: Vector3, r: float, dmg: float, source: Ship, report: Array) -> void:
	for m in ship.modules:
		if m.external and Ship.aabb_distance(m.aabb, p) <= r:
			ship.damage_module(m, dmg, source, report)


static func _spall_ray(ship: Ship, o: Vector3, d: Vector3, length: float, dmg: float, source: Ship, report: Array) -> void:
	var best_t := length
	var best_m: ShipModule = null
	var best_c: CrewMember = null
	for m in ship.modules:
		var iv := Ship.ray_aabb(o, d, m.aabb)
		if iv.y > 0.0 and iv.x < best_t:
			best_t = iv.x
			best_m = m
			best_c = null
	for c in ship.crew:
		if c.dead():
			continue
		var t := Ship.ray_sphere(o, d, c.pos, ship.crew_radius * 0.8)
		if t >= 0.0 and t < best_t:
			best_t = t
			best_c = c
			best_m = null
	if best_c != null:
		ship.damage_crew(best_c, dmg * 1.6, source, report, true)
	elif best_m != null:
		ship.damage_module(best_m, dmg, source, report)


static func _cone_dir(d: Vector3, half_angle: float) -> Vector3:
	var perp := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var ang := randf() * half_angle
	return d.rotated(perp, ang).rotated(d, randf() * TAU).normalized()
