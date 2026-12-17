class_name DamageModel
extends RefCounted
## War Thunder-style damage resolution in ship-local space: armor
## penetration with incidence angle, a penetrator path through modules and
## crew, spall cones, and blast falloff. Returns short hit-report strings.
##
## Ships have no hull hit points: damage lands on components and crew, and
## on the joints holding the hull's sections together (ShipStructure). A slug
## can be stopped on entry, by shielding or by the far wall after damaging
## components along its path. A blast wrenches nearby joints hardest.

const PATH_DAMAGE := 1.5       # damage to modules on the slug's line, per unit slug damage
const CREW_STOP := 5.0         # penetration a crew member's body soaks up
# What a gunner raking a hull goes for (weak_point / rake_points): unprotected
# systems, crew compartments to vent, living crew, and exposed weapons.
const AIM_VALUE := {"magazine": 2.4, "railgun": 1.9, "drive": 1.6, "cic": 1.7, "pdc": 1.5, "reactor": 1.1, "sensors": 1.35, "rcs": 1.05}
const AIM_CREW := 0.6
const AIM_CREW_RAKE := 1.55
const AIM_VENT_SECTION := 1.40

static var _native_ray_checked := false
static var _native_ray_ok := false
static var _spall_dirs_buf := PackedVector3Array()
static var _spall1_buf := PackedVector3Array([Vector3.ZERO])


static func _has_native_ray() -> bool:
	if not _native_ray_checked or (not _native_ray_ok and ClassDB.class_exists(&"FleetBroadphase")):
		_native_ray_checked = true
		_native_ray_ok = OS.get_environment("FLIP_NO_NATIVE") != "1" \
			and ClassDB.class_has_method(&"FleetBroadphase", &"kinetic_ray_path")
	return _native_ray_ok


static func _sync_ray_cache(ship: Ship) -> void:
	var att: int = ship.structure.attached
	var mods := ship.modules
	var nm := mods.size()
	if ship._mod_lo.size() != nm:
		ship._mod_lo.resize(nm)
		ship._mod_hi.resize(nm)
		ship._mod_skip.resize(nm)
		for i in nm:
			var b: AABB = mods[i].aabb
			ship._mod_lo[i] = b.position
			ship._mod_hi[i] = b.end
		ship._jnt_ver = -1
	var ray_key: int = att ^ (ship._mod_detach_ver << 16)
	if ship._jnt_ver != ray_key:
		ship._jnt_ver = ray_key
		for i in nm:
			ship._mod_skip[i] = 1 if mods[i].detached else 0
		var jnts := ship.structure.joints
		var nj := jnts.size()
		ship._jnt_lo.resize(nj)
		ship._jnt_hi.resize(nj)
		for i in nj:
			var jr: AABB = jnts[i].region
			ship._jnt_lo[i] = jr.position
			ship._jnt_hi[i] = jr.end
	var crew := ship.crew
	var nc := crew.size()
	var cs := ship.crew_sys
	if ship._crew_pos_buf.size() != nc or cs == null or ship._crew_ray_ver != cs._crew_ver:
		if ship._crew_pos_buf.size() != nc:
			ship._crew_pos_buf.resize(nc)
			ship._crew_dead_buf.resize(nc)
		for i in nc:
			var c := crew[i]
			ship._crew_pos_buf[i] = c.pos
			ship._crew_dead_buf[i] = 1 if c.hp <= 0.0 else 0
		if cs != null:
			ship._crew_ray_ver = cs._crew_ver

static var _EMPTY_SPALL := PackedVector3Array()


## Fast nearest internal module/joint/crew intersection distance along `(origin, dir)`
## (returns INF if none). Uses C++ kinetic_ray_path when available to avoid allocating
## and sorting GDScript path arrays on every open-breach projectile sweep.
static func first_path_dist(ship: Ship, origin: Vector3, dir: Vector3) -> float:
	if _has_native_ray():
		var batch: FleetBatch = ship.battle._batch if ship.battle != null else null
		var res: Variant
		if batch != null and batch._has_kinetic_ray_ship and batch.ensure_ship_ray(ship):
			res = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_ray_path_ship",
				ship.battle_idx, origin, dir, ship.crew_radius, origin, _EMPTY_SPALL, 0.0)
		else:
			_sync_ray_cache(ship)
			res = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_ray_path",
				origin, dir, ship._mod_lo, ship._mod_hi, ship._mod_skip,
				ship._crew_pos_buf, ship._crew_dead_buf, ship.crew_radius,
				ship._jnt_lo, ship._jnt_hi, origin, _EMPTY_SPALL, 0.0)
		if res is PackedFloat32Array:
			var arr: PackedFloat32Array = res
			if arr.size() >= 6 and int(arr[0]) > 0:
				return arr[2]
			if arr.size() >= 2:
				return INF
	var items := _path_items(ship, origin, dir)
	return float(items[0][0]) if not items.is_empty() else INF


static var _EMPTY_REPORT: Array = []


## Kinetic penetrator. `hit` comes from Ship.hit_test (local point/dir/normal).
static func kinetic(ship: Ship, hit: Dictionary, pen: float, dmg: float, spall_n: int, spall_len: float,
		spall_dmg: float, source: Ship, need_report := true, hits := 1) -> Array:
	var report: Array = [] if need_report else _EMPTY_REPORT
	if not need_report and not _EMPTY_REPORT.is_empty():
		_EMPTY_REPORT.clear()
	var p: Vector3 = hit.point
	var dir: Vector3 = hit.dir
	var n: Vector3 = hit.normal
	var cos_i := absf(dir.dot(n))
	var face_n: Vector3 = hit.get("face_normal", n)
	var open_breach: bool = hit.get("open_breach", false)
	var surf_r_bounce := maxf(2.0, ship.length * 0.02)
	var surf_r_pen := 1.5 + ship.length * 0.005
	var surf_r_max := maxf(surf_r_bounce, surf_r_pen)
	var ci := -1
	var nat_surf_ok := false
	var nat_surf := PackedInt32Array()
	var batch: FleetBatch = ship.battle._batch if ship.battle != null else null
	if not open_breach and batch != null and batch._has_kinetic_surf and batch.ensure_ship_surface(ship):
		var orig_bi := ship._box_orig_i[hit.box_i] if (hit.box_i >= 0 and hit.box_i < ship._box_orig_i.size()) else -1
		var qres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_surface_query",
			ship.battle_idx, orig_bi, ship.structure.chunk_mask, p, face_n, surf_r_max)
		if qres is PackedInt32Array and (qres as PackedInt32Array).size() >= 1:
			nat_surf = qres
			ci = nat_surf[0]
			nat_surf_ok = true
	if not open_breach and not nat_surf_ok:
		ci = ship.chunk_at_hit(hit.box_i, p, face_n)
	# Every hit chips the plating it strikes, so a hull raked long enough on
	# one side lets everything through there.
	var plate: float = 0.0 if open_breach else ship.plate_and_wear_chunk(hit.box_i, face_n, ci, p, dmg * float(hits))
	hit.penetrated = false
	hit.bounced = false
	hit.through = false
	hit.leak = false
	hit.exit_leak = false
	var eff_armor := 0.0 if open_breach else plate / maxf(cos_i, 0.25)
	if not open_breach and cos_i < 0.17 and pen < plate * 6.0:
		hit.bounced = true
		if need_report:
			report.append("Ricochet")
		return report
	if not open_breach and pen <= eff_armor:
		if nat_surf_ok:
			if nat_surf.size() > 1:
				_surface_candidates(ship, nat_surf, p, surf_r_bounce, dmg * 0.5 * float(hits), source, report)
		else:
			_surface(ship, p, surf_r_bounce, dmg * 0.5 * float(hits), source, report)
		if dmg >= 25.0:
			for _hi in hits:
				ship.structure.surface_hit(p, dmg, report)
		ship.structure.kinetic_chunk(ci, dmg, cos_i, report, dir, dmg >= 1400.0, hits)
		hit.bounced = true
		if need_report:
			report.append("Non-penetration")
		return report
	hit.penetrated = true
	if not open_breach:
		ship.structure.kinetic_chunk(ci, dmg, cos_i, report, dir, dmg >= 1400.0, hits)
	var remaining := pen - eff_armor
	var entered_rem := remaining
	if not open_breach and ship.crew_sys != null:
		for _hi in hits:
			if ship.crew_sys.on_penetration(p, dmg):
				hit.leak = true
	if nat_surf_ok:
		if nat_surf.size() > 1:
			_surface_candidates(ship, nat_surf, p, surf_r_pen, dmg * 0.4 * float(hits), source, report)
	else:
		_surface(ship, p, surf_r_pen, dmg * 0.4 * float(hits), source, report)
	var trace_origin: Vector3 = hit.get("entry_origin", p) if open_breach else p
	var used_native := false
	var native_out := PackedFloat32Array()
	var native_mcnt := 0
	if _has_native_ray():
		_spall_dirs_buf.resize(spall_n)
		for si in spall_n:
			_spall_dirs_buf[si] = _cone_dir(dir, 0.5)
		var res: Variant
		if batch != null and batch._has_kinetic_ray_ship and batch.ensure_ship_ray(ship):
			res = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_ray_path_ship",
				ship.battle_idx, trace_origin, dir, ship.crew_radius, p + dir * 0.3, _spall_dirs_buf, spall_len)
		else:
			_sync_ray_cache(ship)
			res = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_ray_path",
				trace_origin, dir, ship._mod_lo, ship._mod_hi, ship._mod_skip,
				ship._crew_pos_buf, ship._crew_dead_buf, ship.crew_radius,
				ship._jnt_lo, ship._jnt_hi, p + dir * 0.3, _spall_dirs_buf, spall_len)
		if res is PackedFloat32Array and (res as PackedFloat32Array).size() >= 2:
			native_out = res
			native_mcnt = int(native_out[0])
			used_native = true
	if used_native:
		var mods := ship.modules
		var crew := ship.crew
		var jnts := ship.structure.joints
		var off := 2
		for _pi in native_mcnt:
			if remaining <= 0.0:
				break
			var t_ent := native_out[off]
			var typ := int(native_out[off + 1])
			var idx := int(native_out[off + 2])
			var span := native_out[off + 3]
			off += 4
			if typ == 0:
				var m: ShipModule = mods[idx]
				if remaining < m.shielding:
					remaining = 0.0
					ship.damage_module(m, dmg * float(hits) * ShipModule.SHIELDED_DAMAGE, source, report)
					break
				remaining -= m.shielding
				var hole := clampf(12.0 / m.aabb.size.length(), 0.25, 1.0)
				ship.damage_module(m, dmg * float(hits) * PATH_DAMAGE * hole * (1.0 + minf(span, 6.0) * 0.08), source, report)
				remaining -= _pass_cost(m, span)
			elif typ == 2:
				if idx < jnts.size():
					for _hi in hits:
						ship.structure.pierce(jnts[idx], dmg, report, trace_origin + dir * t_ent)
			else:
				if idx < crew.size():
					for _hi in hits:
						ship.damage_crew(crew[idx], dmg * 0.6 + 45.0, source, report)
					remaining -= CREW_STOP
	else:
		for it in _path_items(ship, trace_origin, dir):
			if remaining <= 0.0:
				break
			if it[1] == 0:
				var m: ShipModule = it[2]
				if remaining < m.shielding:
					remaining = 0.0
					ship.damage_module(m, dmg * float(hits) * ShipModule.SHIELDED_DAMAGE, source, report)
					break
				remaining -= m.shielding
				# A slug punches a hole: devastating to a small component, a
				# wound to a huge one.
				var hole := clampf(12.0 / m.aabb.size.length(), 0.25, 1.0)
				ship.damage_module(m, dmg * float(hits) * PATH_DAMAGE * hole * (1.0 + minf(it[3], 6.0) * 0.08), source, report)
				remaining -= _pass_cost(m, it[3])
			elif it[1] == 2:
				# Hull structure: the round tears through it on its way.
				for _hi in hits:
					ship.structure.pierce(it[2], dmg, report, trace_origin + dir * float(it[0]))
			else:
				for _hi in hits:
					ship.damage_crew(it[2], dmg * 0.6 + 45.0, source, report)
				remaining -= CREW_STOP
	# Trace back from outside so overlapping decks and their end caps
	# cannot be mistaken for the outer wall on the far side.
	if remaining > 0.0:
		var far_side := ship.armor_hit(trace_origin + dir * (ship.radius * 2.2), trace_origin + dir * 0.01, true)
		if not far_side.is_empty():
			var far_orig := ship._box_orig_i[far_side.box_i] if (far_side.box_i >= 0 and far_side.box_i < ship._box_orig_i.size()) else -1
			var far_ci := -1
			if batch != null and batch._has_kinetic_surf and batch.ensure_ship_surface(ship):
				var fq: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_surface_query",
					ship.battle_idx, far_orig, ship.structure.chunk_mask, far_side.point, far_side.normal, 0.0)
				if fq is PackedInt32Array and (fq as PackedInt32Array).size() >= 1:
					far_ci = fq[0]
				else:
					far_ci = ship.chunk_at_hit(far_side.box_i, far_side.point, far_side.normal)
			else:
				far_ci = ship.chunk_at_hit(far_side.box_i, far_side.point, far_side.normal)
			var far_open := ship.structure.is_point_in_lost_chunk(far_side.point, far_orig, far_side.normal)
			var incidence := maxf(0.25, absf(dir.dot(far_side.normal)))
			var far_plate: float = 0.0
			var far_sec := -1
			if not far_open:
				far_plate = ship.plate_and_wear_chunk(far_side.box_i, far_side.normal, far_ci, far_side.point, dmg * float(hits) * remaining / pen)
				var spent_frac := clampf((entered_rem - remaining) / maxf(pen, 1.0), 0.0, 1.0)
				far_sec = ship.structure.section_at(far_side.point)
				var far_pr := ship.crew_sys.section_pressure[far_sec] if ship.crew_sys != null else 0.0
				for _hi in hits:
					ship.structure.exit_blowout_chunk(far_ci, dmg, spent_frac, far_pr, report, dir)
			hit.through = far_open or remaining * incidence > far_plate
			if hit.through:
				hit.exit_point = far_side.point
				hit.exit_normal = far_side.normal
				if far_open:
					hit.exit_leak = false
				elif ship.structure.section_at(p) == far_sec:
					hit.exit_leak = hit.leak
				elif ship.crew_sys != null:
					hit.exit_leak = ship.crew_sys.on_penetration(far_side.point, dmg)
	if used_native:
		var sp_off := 2 + native_mcnt * 4
		var mods := ship.modules
		var crew := ship.crew
		for si in spall_n:
			var stype := int(native_out[sp_off])
			var sidx := int(native_out[sp_off + 1])
			sp_off += 2
			if stype == 1 and sidx >= 0 and sidx < crew.size():
				var cm: CrewMember = crew[sidx]
				if not cm.dead():
					ship.damage_crew(cm, spall_dmg * 1.6, source, report, true)
			elif stype == 0 and sidx >= 0 and sidx < mods.size():
				ship.damage_module(mods[sidx], spall_dmg, source, report)
	else:
		for i in spall_n:
			_spall_ray(ship, p + dir * 0.3, _cone_dir(dir, 0.5), spall_len, spall_dmg, source, report)
	if need_report and report.is_empty():
		report.append("Penetration")
	return report


static func _cmp_path(a: Array, b: Array) -> bool:
	return a[0] < b[0]


## Modules, living crew and structural joints on the line from local point
## `p` along `dir`, nearest first: [entry distance, 0 = module / 1 = crew /
## 2 = joint, it, span inside].
static func _path_items(ship: Ship, p: Vector3, dir: Vector3) -> Array:
	var items: Array = []
	var has_x := absf(dir.x) >= 1e-9
	var has_y := absf(dir.y) >= 1e-9
	var has_z := absf(dir.z) >= 1e-9
	var inv_x := (1.0 / dir.x) if has_x else 0.0
	var inv_y := (1.0 / dir.y) if has_y else 0.0
	var inv_z := (1.0 / dir.z) if has_z else 0.0
	var ox := p.x
	var oy := p.y
	var oz := p.z
	for m in ship.modules:
		if m.detached:
			continue
		var lo := m.aabb.position
		var hi := m.aabb.end
		var tmin := 0.0
		var tmax := INF
		if not has_x:
			if ox < lo.x or ox > hi.x: continue
		else:
			var t1 := (lo.x - ox) * inv_x
			var t2 := (hi.x - ox) * inv_x
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > tmin: tmin = t1
			if t2 < tmax: tmax = t2
			if tmin > tmax: continue
		if not has_y:
			if oy < lo.y or oy > hi.y: continue
		else:
			var t1 := (lo.y - oy) * inv_y
			var t2 := (hi.y - oy) * inv_y
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > tmin: tmin = t1
			if t2 < tmax: tmax = t2
			if tmin > tmax: continue
		if not has_z:
			if oz < lo.z or oz > hi.z: continue
		else:
			var t1 := (lo.z - oz) * inv_z
			var t2 := (hi.z - oz) * inv_z
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > tmin: tmin = t1
			if t2 < tmax: tmax = t2
			if tmin > tmax: continue
		if tmax > 0.0:
			items.append([tmin, 0, m, tmax - tmin])
	var cr := ship.crew_radius
	var cr2 := cr * cr
	for c in ship.crew:
		if c.hp <= 0.0:
			continue
		var oc := p - c.pos
		var b := oc.dot(dir)
		var disc := b * b - (oc.length_squared() - cr2)
		if disc >= 0.0:
			var sq := sqrt(disc)
			var t := -b - sq
			if t < 0.0:
				t = -b + sq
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
		if m.detached:
			continue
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


# One table per shared class layout, built at spawn and read-only thereafter.
# Store no ship, crew, component, damage state or scores. Nonstandard layouts
# and moving points use the same live geometry queries as before.
class _RakeGeometry:
	var layout: Dictionary
	var boxes: Array[AABB]
	var bounds: AABB
	var sections := {}  # fixed local point -> section
	var faces := {}     # local origin -> local point -> surface intersection


static var _rake_geometry := {}


static func prepare_rake_geometry(ship: Ship, directions: Array[Vector3]) -> void:
	var st := ship.structure
	var geo: _RakeGeometry = _rake_geometry.get(ship.class_id)
	if geo != null and is_same(geo.layout, st.layout):
		return
	# Bound startup work and storage even for custom definitions.
	var sec_boxes: Array[AABB] = st.layout.sec_boxes
	if _rake_geometry.size() >= 32 or directions.size() > 6 or ship.hull_boxes.size() > 256:
		return
	if ship.modules.size() + ship.crew.size() + sec_boxes.size() > 96:
		return
	geo = _RakeGeometry.new()
	geo.layout = st.layout
	geo.boxes = ship.hull_boxes.duplicate()
	geo.bounds = ship.hull_bounds
	for m in ship.modules:
		if AIM_VALUE.has(m.type):
			var pos := m.aabb.get_center()
			geo.sections[pos] = st.section_at(pos)
	for c in ship.crew:
		geo.sections[c.pos] = st.section_at(c.pos)
	var points := geo.sections.keys()
	for box in sec_boxes:
		points.append(box.get_center())
	for axis in directions:
		var origin := axis * (ship.radius * 2.0 + 50.0)
		var hits := {}
		for point: Vector3 in points:
			hits[point] = _surface_entry(ship, origin, point)
		geo.faces[origin] = hits
	_rake_geometry[ship.class_id] = geo


static func _section(st: ShipStructure, geo: _RakeGeometry, pos: Vector3) -> int:
	if geo != null and geo.sections.has(pos):
		return geo.sections[pos]
	return st.section_at(pos) if st != null else -1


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
	var geo: _RakeGeometry = _rake_geometry.get(ship.class_id)
	if geo != null and (st == null or not is_same(geo.layout, st.layout)):
		geo = null
	var face := {}
	# A split keeps the section layout but changes the box order and bounds.
	if geo != null and hb == geo.bounds and ship.hull_boxes == geo.boxes:
		face = geo.faces.get(from, {})

	# 1. Unprotected / external and lightly-shielded functional systems.
	for m in ship.modules:
		if m.detached:
			continue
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
		var si := _section(st, geo, ctr)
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
		var si := _section(st, geo, cm.pos)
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
		var r := _reach(ship, from, cd[1], cd[3], pen, face.get(cd[1]))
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
			var si := _section(st, geo, ctr)
			scored.append([1.0, ctr, span, null, si])
			if scored.size() >= max_points:
				break
		if scored.is_empty():
			return [[Vector3.ZERO, Vector3.ZERO, null, -1]]

	# Greedy spatially-diverse selection so multiple mounts fan out across every section.
	var picked: Array = []
	# Once a point is near a previous pick it stays near. Each pass
	# needs to compare only against the newest pick.
	var nearby := PackedByteArray()
	nearby.resize(scored.size())
	var last_pick := Vector3.ZERO
	var used_sec := {}
	var min_sep := maxf(ship.length * 0.14, 8.0)
	var min_sep_sq := min_sep * min_sep
	var want_n := mini(max_points, scored.size())
	var taken := PackedByteArray()
	taken.resize(scored.size())
	for k in want_n:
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
			if k > 0:
				if nearby[i] == 0 and p.distance_squared_to(last_pick) < min_sep_sq:
					nearby[i] = 1
				if nearby[i] != 0:
					s *= 0.42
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
		last_pick = ctr
		picked.append([pa, pb, win[3], sec_i])
	return picked


# Geometric part only. Preserve box order and the exact entry point.
static func _surface_entry(ship: Ship, from: Vector3, to: Vector3) -> Array:
	var rel := to - from
	var r2 := rel.length_squared()
	if r2 < 1e-6:
		return []
	var dir := rel / sqrt(r2)
	var has_x := absf(dir.x) >= 1e-9
	var has_y := absf(dir.y) >= 1e-9
	var has_z := absf(dir.z) >= 1e-9
	var inv_x := (1.0 / dir.x) if has_x else 0.0
	var inv_y := (1.0 / dir.y) if has_y else 0.0
	var inv_z := (1.0 / dir.z) if has_z else 0.0
	var ox := from.x
	var oy := from.y
	var oz := from.z
	# Union bounds quick test.
	var hb_lo := ship.hull_bounds.position
	var hb_hi := ship.hull_bounds.end
	var umin := 0.0
	var umax := INF
	if not has_x:
		if ox < hb_lo.x or ox > hb_hi.x: return []
	else:
		var t1 := (hb_lo.x - ox) * inv_x; var t2 := (hb_hi.x - ox) * inv_x
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return []
	if not has_y:
		if oy < hb_lo.y or oy > hb_hi.y: return []
	else:
		var t1 := (hb_lo.y - oy) * inv_y; var t2 := (hb_hi.y - oy) * inv_y
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return []
	if not has_z:
		if oz < hb_lo.z or oz > hb_hi.z: return []
	else:
		var t1 := (hb_lo.z - oz) * inv_z; var t2 := (hb_hi.z - oz) * inv_z
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return []
	var entry := INF
	var box_i := -1
	var hboxes := ship.hull_boxes
	for i in hboxes.size():
		var b := hboxes[i]
		var lo := b.position
		var hi := b.end
		var bt0 := 0.0
		var bt1 := entry
		if not has_x:
			if ox < lo.x or ox > hi.x: continue
		else:
			var t1 := (lo.x - ox) * inv_x; var t2 := (hi.x - ox) * inv_x
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		if not has_y:
			if oy < lo.y or oy > hi.y: continue
		else:
			var t1 := (lo.y - oy) * inv_y; var t2 := (hi.y - oy) * inv_y
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		if not has_z:
			if oz < lo.z or oz > hi.z: continue
		else:
			var t1 := (lo.z - oz) * inv_z; var t2 := (hi.z - oz) * inv_z
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		entry = bt0
		box_i = i
	if box_i < 0:
		return []
	var p := from + dir * entry
	var normal := Ballistics.aabb_normal(p, hboxes[box_i])
	return [box_i, dir, p, normal]


## 0 if rounds of `pen` from `from` can't get through to `target` at local
## point `to`, else 0.4..1 with how much penetration they arrive with.
static func _reach(ship: Ship, from: Vector3, to: Vector3, target: Variant, pen: float, cached: Variant = null) -> float:
	var hit: Array = cached if cached != null else _surface_entry(ship, from, to)
	if hit.is_empty():
		return 1.0
	var box_i: int = hit[0]
	var dir: Vector3 = hit[1]
	var p: Vector3 = hit[2]
	var normal: Vector3 = hit[3]
	var plate := ship.plate(box_i, normal, p)
	var cos_i := absf(dir.dot(normal))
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
	var has_x := absf(dir.x) >= 1e-9
	var has_y := absf(dir.y) >= 1e-9
	var has_z := absf(dir.z) >= 1e-9
	var inv_x := (1.0 / dir.x) if has_x else 0.0
	var inv_y := (1.0 / dir.y) if has_y else 0.0
	var inv_z := (1.0 / dir.z) if has_z else 0.0
	var px := p.x
	var py := p.y
	var pz := p.z
	for m in ship.modules:
		if m == target or m.detached:
			continue
		var lo := m.aabb.position
		var hi := m.aabb.end
		var mt0 := 0.0
		var mt1 := INF
		if not has_x:
			if px < lo.x or px > hi.x: continue
		else:
			var t1 := (lo.x - px) * inv_x; var t2 := (hi.x - px) * inv_x
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > mt0: mt0 = t1
			if t2 < mt1: mt1 = t2
			if mt0 > mt1: continue
		if not has_y:
			if py < lo.y or py > hi.y: continue
		else:
			var t1 := (lo.y - py) * inv_y; var t2 := (hi.y - py) * inv_y
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > mt0: mt0 = t1
			if t2 < mt1: mt1 = t2
			if mt0 > mt1: continue
		if not has_z:
			if pz < lo.z or pz > hi.z: continue
		else:
			var t1 := (lo.z - pz) * inv_z; var t2 := (hi.z - pz) * inv_z
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > mt0: mt0 = t1
			if t2 < mt1: mt1 = t2
			if mt0 > mt1: continue
		if mt1 > 0.0 and mt0 < t_to:
			remaining -= _pass_cost(m, mt1 - mt0)
			if remaining <= 0.0:
				return 0.0
	var cr := ship.crew_radius
	var cr2 := cr * cr
	for c in ship.crew:
		if c != target and c.hp > 0.0:
			var oc := p - c.pos
			var b := oc.dot(dir)
			var disc := b * b - (oc.length_squared() - cr2)
			if disc >= 0.0:
				var sq := sqrt(disc)
				var t := -b - sq
				if t < 0.0:
					t = -b + sq
				if t >= 0.0 and t < t_to:
					remaining -= CREW_STOP
					if remaining <= 0.0:
						return 0.0
	return 0.4 + 0.6 * minf(remaining / pen, 1.0)


## A failure originates inside the pressure hull. The compartment's size
## sets the reach, and a partly spent magazine releases less energy. Keep
## the load at ignition, since it has already left the inventory.
static func internal_blast(ship: Ship, failed: ShipModule, load_fraction: float, source: Ship) -> float:
	if failed.detached:
		return 0.0
	var scale := sqrt(clampf(load_fraction, 0.0, 1.0))
	var radius := failed.aabb.size.length() * 1.15 * scale
	var vaporize_r := radius * 2.1 if failed.type == "reactor" else (radius * 0.48 if (failed.type == "magazine" and load_fraction >= 0.5) else 0.0)
	blast(ship, failed.aabb.get_center(), radius, failed.max_hp * 5.0 * scale, source, true, vaporize_r, failed.type == "magazine")
	return radius


## Explosion centered at a ship-local point. The outer armor only shields
## components from blasts originating outside the ship.
static func blast(ship: Ship, local_p: Vector3, radius: float, dmg: float, source: Ship,
		internal := false, vaporize_r := 0.0, mag_rupture := false) -> Array:
	var report: Array = []
	var paths := ship.structure.failure_paths(local_p) if internal else null
	var heavy_ext := (not internal) and dmg >= 400.0
	var eff_armor := ship.armor
	if not internal and not ship.hull_boxes.is_empty():
		var wear_r := radius * 0.90
		var best_d := INF
		for bi in ship.hull_boxes.size():
			var b: AABB = ship.hull_boxes[bi]
			var db := Ship.aabb_distance(b, local_p)
			if db >= wear_r:
				continue
			var closest := local_p.clamp(b.position, b.end)
			var delta := local_p - closest
			if delta.length_squared() < 1e-6:
				delta = local_p - b.get_center()
			var fn := Vector3.UP
			var ad := delta.abs()
			if ad.x >= ad.y and ad.x >= ad.z:
				fn = Vector3(signf(delta.x) if ad.x > 1e-6 else 1.0, 0.0, 0.0)
			elif ad.y >= ad.z:
				fn = Vector3(0.0, signf(delta.y) if ad.y > 1e-6 else 1.0, 0.0)
			else:
				fn = Vector3(0.0, 0.0, signf(delta.z) if ad.z > 1e-6 else 1.0)
			if db < best_d:
				best_d = db
				eff_armor = ship.plate(bi, fn, closest)
			if heavy_ext:
				var fb := 1.0 - db / wear_r
				ship.wear_armor(bi, fn, dmg * fb * fb * 0.65, closest)
				# Direct warhead blast ablation scales inversely with heavy capital/alien armor.
				var face_i := ship._plate_index(bi, fn)
				if face_i >= 0 and face_i < ship.armor_wear.size():
					var max_strip := ship.armor * (0.20 if ship.hull_regen > 0.0 else 0.55)
					var ablate := clampf((dmg / (26.0 + ship.armor * 0.34)) * fb * fb, 0.0, max_strip)
					ship.armor_wear[face_i] = minf(ship.armor, ship.armor_wear[face_i] + ablate)
	# Light escorts barely resist a fusion warhead; heavy battleship belts and
	# alien carbon-silicate dreadnoughts absorb far more external overpressure.
	var shield := 1.0
	if not internal:
		if heavy_ext:
			var arm_ratio := eff_armor / 120.0
			shield = clampf(1.0 / (1.0 + arm_ratio * arm_ratio * (1.85 if ship.hull_regen > 0.0 else 0.95)), 0.14, 0.96)
		else:
			shield = clampf(1.0 - eff_armor / 300.0, 0.4, 1.0)
	if ship.crew_sys != null:
		ship.crew_sys.blast_opening(local_p, radius, dmg * shield, internal)
		ship.crew_sys.on_penetration(local_p, dmg * shield, true)
	for m in ship.modules:
		if m.detached:
			continue
		var d := paths.distance_to(ship.structure.layout.module_section[m.id], m.aabb) \
			if internal else Ship.aabb_distance(m.aabb, local_p)
		if d < radius:
			var f := 1.0 - d / radius
			var f_att := pow(f, 1.35) if heavy_ext else f * f
			ship.damage_module(m, dmg * f_att * (1.0 if m.external else shield), source, report)
	for c in ship.crew:
		if c.dead():
			continue
		var distance := paths.distance_to(ship.structure.section_at(c.pos), AABB(c.pos, Vector3.ZERO)) \
			if internal else c.pos.distance_to(local_p)
		var d := maxf(0.0, distance - ship.crew_radius)
		if d < radius:
			var f := 1.0 - d / radius
			var f_att := pow(f, 1.35) if heavy_ext else f * f
			ship.damage_crew(c, dmg * f_att * 0.5 * shield, source, report, true)
	ship.structure.blast(local_p, radius, dmg, report, internal, paths, vaporize_r, mag_rupture)
	return report


static func _surface_candidates(ship: Ship, qres: PackedInt32Array, p: Vector3, r: float, dmg: float, source: Ship, report: Array) -> void:
	if not ship._has_ext_bounds or not ship._ext_bounds.grow(r).has_point(p):
		return
	var r2 := r * r
	var px := p.x
	var py := p.y
	var pz := p.z
	var exts := ship.external_modules
	var ne := exts.size()
	for k in range(1, qres.size()):
		var ei := qres[k]
		if ei < 0 or ei >= ne:
			continue
		var m := exts[ei]
		if m.detached:
			continue
		var lo := m.aabb.position
		var hi := m.aabb.end
		var dx := lo.x - px if px < lo.x else (px - hi.x if px > hi.x else 0.0)
		var dy := lo.y - py if py < lo.y else (py - hi.y if py > hi.y else 0.0)
		var dz := lo.z - pz if pz < lo.z else (pz - hi.z if pz > hi.z else 0.0)
		if dx * dx + dy * dy + dz * dz <= r2:
			ship.damage_module(m, dmg, source, report)


static func _surface(ship: Ship, p: Vector3, r: float, dmg: float, source: Ship, report: Array) -> void:
	if not ship._has_ext_bounds or not ship._ext_bounds.grow(r).has_point(p):
		return
	var r2 := r * r
	var px := p.x
	var py := p.y
	var pz := p.z
	for m in ship.external_modules:
		if m.detached:
			continue
		var lo := m.aabb.position
		var hi := m.aabb.end
		var dx := lo.x - px if px < lo.x else (px - hi.x if px > hi.x else 0.0)
		var dy := lo.y - py if py < lo.y else (py - hi.y if py > hi.y else 0.0)
		var dz := lo.z - pz if pz < lo.z else (pz - hi.z if pz > hi.z else 0.0)
		if dx * dx + dy * dy + dz * dz <= r2:
			ship.damage_module(m, dmg, source, report)


static func _spall_ray(ship: Ship, o: Vector3, d: Vector3, length: float, dmg: float, source: Ship, report: Array) -> void:
	var best_t := length
	var best_m: ShipModule = null
	var best_c: CrewMember = null
	var has_x := absf(d.x) >= 1e-9
	var has_y := absf(d.y) >= 1e-9
	var has_z := absf(d.z) >= 1e-9
	var inv_x := (1.0 / d.x) if has_x else 0.0
	var inv_y := (1.0 / d.y) if has_y else 0.0
	var inv_z := (1.0 / d.z) if has_z else 0.0
	var ox := o.x
	var oy := o.y
	var oz := o.z
	for m in ship.modules:
		if m.detached:
			continue
		var lo := m.aabb.position
		var hi := m.aabb.end
		var tmin := 0.0
		var tmax := best_t
		if not has_x:
			if ox < lo.x or ox > hi.x: continue
		else:
			var t1 := (lo.x - ox) * inv_x
			var t2 := (hi.x - ox) * inv_x
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > tmin: tmin = t1
			if t2 < tmax: tmax = t2
			if tmin > tmax: continue
		if not has_y:
			if oy < lo.y or oy > hi.y: continue
		else:
			var t1 := (lo.y - oy) * inv_y
			var t2 := (hi.y - oy) * inv_y
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > tmin: tmin = t1
			if t2 < tmax: tmax = t2
			if tmin > tmax: continue
		if not has_z:
			if oz < lo.z or oz > hi.z: continue
		else:
			var t1 := (lo.z - oz) * inv_z
			var t2 := (hi.z - oz) * inv_z
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > tmin: tmin = t1
			if t2 < tmax: tmax = t2
			if tmin > tmax: continue
		if tmax > 0.0 and tmin < best_t:
			best_t = tmin
			best_m = m
			best_c = null
	var cr := ship.crew_radius * 0.8
	var cr2 := cr * cr
	for c in ship.crew:
		if c.hp <= 0.0:
			continue
		var oc := o - c.pos
		var b := oc.dot(d)
		var disc := b * b - (oc.length_squared() - cr2)
		if disc >= 0.0:
			var sq := sqrt(disc)
			var t := -b - sq
			if t < 0.0:
				t = -b + sq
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
