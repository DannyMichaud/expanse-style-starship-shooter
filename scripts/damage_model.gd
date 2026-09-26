class_name DamageModel
extends RefCounted
## War Thunder-style damage resolution in ship-local space: armor
## penetration with incidence angle, a penetrator path through modules and
## crew, spall cones, and blast falloff. Returns short hit-report strings.
##
## A slug that gets through the armor punches clean through the ship, as in
## The Expanse: the hole itself costs the hull little; what kills is whatever
## lies on its line (reactor, drive, magazines, crew). Warheads wreck hulls.

const HOLE_STRUCTURE := 0.2    # hull damage of a clean penetration, per unit slug damage
const PATH_DAMAGE := 1.5       # damage to modules on the slug's line, per unit slug damage

## Kinetic penetrator. `hit` comes from Ship.hit_test (local point/dir/normal).
static func kinetic(ship: Ship, hit: Dictionary, pen: float, dmg: float, spall_n: int, spall_len: float,
		spall_dmg: float, source: Ship) -> Array:
	var report: Array = []
	var sdmg := dmg * size_factor(ship, 50.0)
	var p: Vector3 = hit.point
	var dir: Vector3 = hit.dir
	var n: Vector3 = hit.normal
	var cos_i := absf(dir.dot(n))
	var eff_armor := ship.armor / maxf(cos_i, 0.25)
	if cos_i < 0.17 and pen < ship.armor * 6.0:
		ship.damage_structure(sdmg * 0.05, source)
		report.append("Ricochet")
		return report
	if pen <= eff_armor:
		ship.damage_structure(sdmg * 0.12, source)
		_surface(ship, p, maxf(2.0, ship.length * 0.02), dmg * 0.5, source, report)
		if report.is_empty():
			report.append("Non-penetration")
		return report
	var remaining := pen - eff_armor
	ship.damage_structure(sdmg * HOLE_STRUCTURE, source)
	_surface(ship, p, 1.5 + ship.length * 0.005, dmg * 0.4, source, report)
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
	items.sort_custom(func(a, b): return a[0] < b[0])
	for it in items:
		if remaining <= 0.0:
			break
		if it[1] == 0:
			var m: ShipModule = it[2]
			# A slug punches a hole: devastating to a small component, a
			# wound to a huge one.
			var hole := clampf(12.0 / m.aabb.size.length(), 0.25, 1.0)
			ship.damage_module(m, dmg * PATH_DAMAGE * hole * (1.0 + minf(it[3], 6.0) * 0.08), source, report)
			remaining -= m.density * it[3]
		else:
			ship.damage_crew(it[2], dmg * 0.6 + 45.0, source, report)
			remaining -= 5.0
	for i in spall_n:
		_spall_ray(ship, p + dir * 0.3, _cone_dir(dir, 0.5), spall_len, spall_dmg, source, report)
	if report.is_empty():
		report.append("Penetration")
	return report


## Explosion centered at a ship-local point.
static func blast(ship: Ship, local_p: Vector3, radius: float, dmg: float, source: Ship) -> Array:
	var report: Array = []
	ship.damage_structure(dmg * 0.7 * size_factor(ship, radius * 2.0), source)
	var shield := clampf(1.0 - ship.armor / 300.0, 0.4, 1.0)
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
			ship.damage_crew(c, dmg * f * f * 0.5 * shield, source, report)
	return report


## Structural damage scales down on hulls much larger than the damage zone:
## a warhead that guts a frigate only holes a battleship.
static func size_factor(ship: Ship, zone: float) -> float:
	return clampf(sqrt(zone / ship.length), 0.3, 1.0)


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
		ship.damage_crew(best_c, dmg * 1.6, source, report)
	elif best_m != null:
		ship.damage_module(best_m, dmg, source, report)


static func _cone_dir(d: Vector3, half_angle: float) -> Vector3:
	var perp := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var ang := randf() * half_angle
	return d.rotated(perp, ang).rotated(d, randf() * TAU).normalized()
