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
# What a gunner raking a hull goes for (weak_point / rake_points): unprotected
# systems, crew compartments to vent, living crew, and exposed weapons.
const AIM_VALUE := {"magazine": 2.4, "railgun": 1.9, "drive": 1.6, "cic": 1.7, "pdc": 1.5, "reactor": 1.1, "sensors": 1.35, "rcs": 1.05}
const AIM_CREW := 0.6
const AIM_CREW_RAKE := 1.55
const AIM_VENT_SECTION := 1.40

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


static func _cmp_path(a: Array, b: Array) -> bool:
	return a[0] < b[0]


## Modules, living crew and structural joints on the line from local point
## `p` along `dir`, nearest first: [entry distance, 0 = module / 1 = crew /
## 2 = joint, it, span inside].
static func _path_items(ship: Ship, p: Vector3, dir: Vector3) -> Array:
	var items: Array = []
	for m in ship.modules:
		var iv := Ship.ray_aabb(p, dir, m.aabb)
		if iv.y > 0.0:
			items.append([iv.x, 0, m, iv.y - iv.x])
	var cr := ship.crew_radius
	for c in ship.crew:
		if c.dead():
			continue
		var t := Ship.ray_sphere(p, dir, c.pos, cr)
		if t >= 0.0:
			items.append([t, 1, c, 0.0])
	ship.structure.path_items(p, dir, items)
	if items.size() > 1:
		items.sort_custom(_cmp_path)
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


## Builds up to `max_points` spatially distributed PDC hull-raking strokes
## `[point_a: Vector3, point_b: Vector3, what: Variant, section_i: int]` in
## `ship`-local space from firing point `from`.
##
## Models Expanse close-range PDC shredding (like the Rocinante vs the Amun-Ra):
## spreads mounts across the entire hull to vent still-pressurized compartments,
## shred living crew, and strip unprotected/external systems instead of piling
## every turret onto a single point.
static func rake_points(ship: Ship, from: Vector3, pen: float, max_points := 8) -> Array:
	var cands: Array = []   # [base_val, center, half_span_vec, what, section_i]
	var cs: CrewSystem = ship.crew_sys
	var st: ShipStructure = ship.structure
	var has_cs := cs != null and st != null
	var hb := ship.hull_bounds

	# 1. Unprotected / external and lightly-shielded functional systems.
	for m in ship.modules:
		var v: float = AIM_VALUE.get(m.type, 0.0)
		if m.type == "magazine" and ship.torpedoes_left <= 0:
			v = AIM_VALUE.rcs
		if v <= 0.0:
			continue
		if m.functional():
			v *= 1.45 - 0.55 * m.frac()
		elif m.recoverable():
			v *= 0.25
		else:
			continue
		# Strongly prefer unprotected / external systems that 40mm PDCs chew apart.
		if m.external:
			v *= 1.35
		elif m.shielding <= 25.0:
			v *= 1.25
		var ctr := m.aabb.get_center()
		var si := st.section_at(ctr) if st != null else -1
		var span_z := clampf(m.aabb.size.z * 0.45 + 3.0, 2.5, 11.0)
		var span_y := clampf(m.aabb.size.y * 0.30, 0.5, 3.5)
		cands.append([v, ctr, Vector3(0.0, span_y, span_z), m, si])
	for g in ship.pdcs:
		if g.ammo <= 0:
			for cd in cands:
				if cd[3] == g.module:
					cd[0] *= 0.25

	# 2. Living crew (high priority — raking crew stations & decks kills the ship).
	var sec_crew := {}   # section_i -> living crew count
	for cm in ship.crew:
		if cm.dead():
			continue
		var si := st.section_at(cm.pos) if st != null else -1
		if si >= 0:
			sec_crew[si] = int(sec_crew.get(si, 0)) + 1
		if not cm.capable():
			continue
		var cv := AIM_CREW_RAKE
		if has_cs and si >= 0 and si < cs.section_pressure.size() and cs.section_pressure[si] > 0.35:
			cv += 0.35
		if not cm.buckled:
			cv += 0.25
		cands.append([cv, cm.pos, Vector3(0.0, 1.5, 4.5), cm, si])

	# 3. Still-pressurized structural sections (swiss-cheese & vent the whole hull!).
	if has_cs:
		var lay := st.layout
		var sec_boxes: Array[AABB] = lay["sec_boxes"]
		var sec_has: PackedByteArray = lay["sec_has"]
		var n_sec := mini(lay.sections.size(), cs.section_pressure.size())
		for si in n_sec:
			if not st.has_section(si) or sec_has[si] == 0:
				continue
			var pres: float = cs.section_pressure[si]
			var br: int = cs.section_breaches[si] if si < cs.section_breaches.size() else 0
			if pres <= 0.30 or br >= 2:
				continue
			var sec_box: AABB = sec_boxes[si]
			var sv := AIM_VENT_SECTION * pres + (0.45 if int(sec_crew.get(si, 0)) > 0 else 0.0)
			if br == 0:
				sv *= 1.18   # untouched pressurized section: punch the first holes here!
			var s_ctr := sec_box.get_center()
			var span_z := clampf(sec_box.size.z * 0.42, 4.0, 16.0)
			var span_y := clampf(sec_box.size.y * 0.25, 0.8, 4.0)
			cands.append([sv, s_ctr, Vector3(0.0, span_y, span_z), null, si])

	# Score by actual penetration / surface reach from `from`.
	var scored: Array = []   # [score, center, span_vec, what, section_i]
	for cd in cands:
		var r := _reach(ship, from, cd[1], cd[3], pen)
		if r > 0.0:
			scored.append([float(cd[0]) * r, cd[1], cd[2], cd[3], int(cd[4])])

	# Fallback when thick untouched armor blocks everything: rake facing hull boxes to wear plating.
	if scored.is_empty():
		var boxes := ship.hull_boxes
		var stride := maxi(1, boxes.size() / maxi(max_points, 1))
		for bi in range(0, boxes.size(), stride):
			var b: AABB = boxes[bi]
			var ctr := b.get_center()
			var span := Vector3(0.0, clampf(b.size.y * 0.25, 0.5, 4.0), clampf(b.size.z * 0.40, 3.0, 14.0))
			var si := st.section_at(ctr) if st != null else -1
			scored.append([1.0, ctr, span, null, si])
			if scored.size() >= max_points:
				break
		if scored.is_empty():
			return [[Vector3.ZERO, Vector3.ZERO, null, -1]]

	# Greedy spatially-diverse selection so multiple mounts fan out across every section.
	var picked: Array = []
	var picked_pts: Array[Vector3] = []
	var used_sec := {}
	var min_sep := maxf(ship.length * 0.14, 8.0)
	var min_sep_sq := min_sep * min_sep
	var want_n := mini(max_points, scored.size())
	var taken := PackedByteArray()
	taken.resize(scored.size())
	for _k in want_n:
		var best_i := -1
		var best_s := -1.0
		for i in scored.size():
			if taken[i] != 0:
				continue
			var sc: Array = scored[i]
			var s: float = float(sc[0])
			var sec_i: int = int(sc[4])
			if sec_i >= 0 and used_sec.has(sec_i):
				s *= 0.52 / float(int(used_sec[sec_i]) + 1)
			var p: Vector3 = sc[1]
			for prev_p in picked_pts:
				if p.distance_squared_to(prev_p) < min_sep_sq:
					s *= 0.42
					break
			if s > best_s:
				best_s = s
				best_i = i
		if best_i < 0:
			break
		taken[best_i] = 1
		var win: Array = scored[best_i]
		var ctr: Vector3 = win[1]
		var span: Vector3 = win[2]
		var pa := (ctr - span).clamp(hb.position, hb.end)
		var pb := (ctr + span).clamp(hb.position, hb.end)
		var sec_i: int = int(win[4])
		if sec_i >= 0:
			used_sec[sec_i] = int(used_sec.get(sec_i, 0)) + 1
		picked_pts.append(ctr)
		picked.append([pa, pb, win[3], sec_i])
	return picked


## 0 if rounds of `pen` from `from` can't get through to `target` at local
## point `to`, else 0.4..1 with how much penetration they arrive with.
static func _reach(ship: Ship, from: Vector3, to: Vector3, target: Variant, pen: float) -> float:
	var rel := to - from
	if rel.length_squared() < 1e-6:
		return 1.0
	var dir := rel.normalized()
	if Ship.ray_aabb(from, dir, ship.hull_bounds).x < 0.0:
		return 1.0
	var entry := INF
	var box_i := -1
	var hboxes := ship.hull_boxes
	for i in hboxes.size():
		var r := Ship.ray_aabb(from, dir, hboxes[i])
		if r.x >= 0.0 and r.x < entry:
			entry = r.x
			box_i = i
	if box_i < 0:
		return 1.0
	var p := from + dir * entry
	var plate: float = ship.plate(box_i)
	var cos_i := absf(dir.dot(Ship._aabb_normal(p, hboxes[box_i])))
	if cos_i < 0.17 and pen < plate * 6.0:
		return 0.0
	var remaining := pen - plate / maxf(cos_i, 0.25)
	if remaining <= 0.0:
		# External modules (PDC mounts, sensors, drive bells, turrets) still take
		# surface damage from non-penetrating hits on the facing side of the hull.
		if target is ShipModule and (target as ShipModule).external:
			var dist_surf := Ship.aabb_distance((target as ShipModule).aabb, p)
			if dist_surf <= maxf(6.0, ship.length * 0.06):
				return 0.55
		return 0.0
	if target == null:
		return 0.4 + 0.6 * minf(remaining / pen, 1.0)
	# What stands in front of it, in any order: a round is spent once the
	# total runs out, wherever along the line that happens (as in kinetic()).
	var t_to: float
	if target is ShipModule:
		t_to = Ship.ray_aabb(p, dir, target.aabb).x
		remaining -= target.shielding
		if remaining <= 0.0:
			return 0.0
	else:
		t_to = Ship.ray_sphere(p, dir, target.pos, ship.crew_radius)
	if t_to <= 0.0:
		return 0.4 + 0.6 * minf(remaining / pen, 1.0)
	for m in ship.modules:
		if m == target:
			continue
		var iv := Ship.ray_aabb(p, dir, m.aabb)
		if iv.y > 0.0 and iv.x < t_to:
			remaining -= _pass_cost(m, iv.y - iv.x)
			if remaining <= 0.0:
				return 0.0
	var cr := ship.crew_radius
	for c in ship.crew:
		if c != target and not c.dead():
			var t := Ship.ray_sphere(p, dir, c.pos, cr)
			if t >= 0.0 and t < t_to:
				remaining -= CREW_STOP
				if remaining <= 0.0:
					return 0.0
	return 0.4 + 0.6 * minf(remaining / pen, 1.0)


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
	for m in ship.external_modules:
		if Ship.aabb_distance(m.aabb, p) <= r:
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
