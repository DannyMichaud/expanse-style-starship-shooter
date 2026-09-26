class_name ProjectileManager
extends Node3D
## Data-oriented pool for PDC rounds and railgun slugs: packed arrays,
## swept-segment hit tests against ships/torpedoes, MultiMesh tracers.

const KIND_PDC := 0
const KIND_RAIL := 1
const PDC_LIFE := 5.0
const RAIL_LIFE := 8.0
const TORP_HIT_R := 5.0
const MAX_PDC_VIS := 6000
const MAX_RAIL_VIS := 256
# Broadphase for round-vs-ship tests: a uniform grid rebuilt every tick. Each
# ship is listed in every cell its hit reach (hull radius + its motion this
# tick + GRID_STEP) overlaps, so a round moving at most GRID_STEP per tick can
# only hit ships listed in the cell of its end point. Faster rounds (railgun
# slugs) test every ship.
const GRID_CELL := 1000.0
const GRID_STEP := 120.0

var battle: Node
var pos := PackedVector3Array()
var vel := PackedVector3Array()
var life := PackedFloat32Array()
var kind := PackedInt32Array()
var fac := PackedInt32Array()
var pen := PackedFloat32Array()
var dmg := PackedFloat32Array()
var src: Array = []
var aimed: Array = []
var trail := PackedInt32Array()   # Effects rail-trail id, or -1
var uid := PackedInt64Array()     # unique per round, to tell when a tracer slot changes hands

var _next_uid := 0
var _grid: Dictionary = {}        # Vector3i cell -> ship indices, ascending

var _pdc_mm: MultiMesh
var _rail_mm: MultiMesh
# uid of the round each tracer slot showed last tick (-1: never used); PDC
# slots first, then rail slots.
var _slot_uid := PackedInt64Array()
var stats := {"pdc_fired": 0, "rail_fired": 0, "rail_hits": 0, "pdc_torp_kills": 0}


func setup(p_battle: Node) -> void:
	battle = p_battle
	_pdc_mm = _make_mm(Color(1.0, 0.72, 0.35), 5.0, MAX_PDC_VIS)
	_rail_mm = _make_mm(Color(0.65, 0.85, 1.0), 12.0, MAX_RAIL_VIS)
	_slot_uid.resize(MAX_PDC_VIS + MAX_RAIL_VIS)
	_slot_uid.fill(-1)


func _make_mm(color: Color, energy: float, count: int) -> MultiMesh:
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	bm.material = ShipBuilder.additive_material(color, energy)
	var mm := ShipBuilder.pooled_multimesh(bm, count)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	add_child(mmi)
	return mm


func spawn_pdc(p: Vector3, v: Vector3, shooter: Ship, torp: Torpedo) -> void:
	_add(p, v, PDC_LIFE, KIND_PDC, shooter, PDC.PEN, PDC.DMG, torp)
	stats.pdc_fired += 1


func spawn_rail(p: Vector3, v: Vector3, shooter: Ship, p_pen: float, p_dmg: float) -> void:
	_add(p, v, RAIL_LIFE, KIND_RAIL, shooter, p_pen, p_dmg, null)
	trail[trail.size() - 1] = battle.effects.rail_trail(p)
	stats.rail_fired += 1


func _add(p: Vector3, v: Vector3, l: float, k: int, shooter: Ship, p_pen: float, p_dmg: float, torp: Torpedo) -> void:
	pos.append(p)
	vel.append(v)
	life.append(l)
	kind.append(k)
	fac.append(shooter.faction_id)
	pen.append(p_pen)
	dmg.append(p_dmg)
	src.append(shooter)
	aimed.append(torp)
	trail.append(-1)
	uid.append(_next_uid)
	_next_uid += 1


func _remove(i: int) -> void:
	var last := pos.size() - 1
	if i != last:
		pos[i] = pos[last]
		vel[i] = vel[last]
		life[i] = life[last]
		kind[i] = kind[last]
		fac[i] = fac[last]
		pen[i] = pen[last]
		dmg[i] = dmg[last]
		src[i] = src[last]
		aimed[i] = aimed[last]
		trail[i] = trail[last]
		uid[i] = uid[last]
	pos.resize(last)
	vel.resize(last)
	life.resize(last)
	kind.resize(last)
	fac.resize(last)
	pen.resize(last)
	dmg.resize(last)
	src.resize(last)
	aimed.resize(last)
	trail.resize(last)
	uid.resize(last)


func step(dt: float) -> void:
	var ships: Array = battle.ships
	_build_grid(ships)
	var every_ship := range(ships.size())
	var none: Array = []
	var i := 0
	while i < pos.size():
		var p0 := pos[i]
		var v := vel[i]
		var p1 := p0 + v * dt
		var hit := false
		var hit_point := p1
		var k := kind[i]
		var step_len := v.length() * dt
		# PDC round vs the torpedo it was aimed at (relative-motion sweep).
		if k == KIND_PDC:
			var t = aimed[i]
			if t != null and is_instance_valid(t) and t.alive:
				var tp: Torpedo = t
				var rel0 := p0 - tp.prev_position
				var rel1 := p1 - tp.position
				var reach := TORP_HIT_R + (rel1 - rel0).length()
				if rel1.length_squared() <= reach * reach and Ballistics.point_segment_distance(Vector3.ZERO, rel0, rel1) < TORP_HIT_R:
					tp.kill(false)
					stats.pdc_torp_kills += 1
					battle.on_torpedo_intercepted(tp, src[i])
					hit = true
		if not hit:
			var f := fac[i]
			var cands: Array = every_ship if step_len > GRID_STEP else _grid.get(_cell(p1), none)
			for j in cands:
				var o: Ship = ships[j]
				if o.faction_id == f or not o.alive:
					continue
				# Cheap reject before the swept test: the segment can't reach the
				# hull sphere if its end is farther than radius + step length.
				var reach: float = o.radius + step_len + (o.position - o.prev_position).length()
				if p1.distance_squared_to(o.position) > reach * reach:
					continue
				var a := p0 + (o.position - o.prev_position)
				if Ballistics.point_segment_distance(o.position, a, p1) > o.radius:
					continue
				var h := o.hit_test(p0, p1)
				if h.is_empty():
					continue
				hit = true
				var shooter: Ship = src[i] if is_instance_valid(src[i]) else null
				var wp: Vector3 = o.global_transform * h.point
				hit_point = wp
				if k == KIND_RAIL:
					stats.rail_hits += 1
					if shooter != null:
						shooter.rail_hits += 1
					var rep := o.take_kinetic(h, pen[i], dmg[i], 8, maxf(12.0, o.length * 0.15), 30.0, shooter)
					var penetrated := not rep.has("Ricochet") and not rep.has("Non-penetration")
					if o.alive and penetrated:
						battle.effects.vent(o, h.point, h.normal)
					battle.effects.impact_scar(o, h.point, h.dir, h.normal, h.box,
						clampf(o.length * 0.03, 2.0, 9.0) * (1.0 if penetrated else 0.7), 1.0 if penetrated else 0.0)
					battle.effects.explosion(wp, maxf(6.0, o.length * 0.06), Color(0.8, 0.9, 1.0), true, 0.6)
					battle.effects.debris(wp, o.velocity, 6, 0.8, o.faction)
					battle.on_kinetic_hit(o, shooter, rep, true)
				else:
					var rep := o.take_kinetic(h, pen[i], dmg[i], 1, 4.0, 6.0, shooter)
					battle.effects.spark(wp)
					battle.on_kinetic_hit(o, shooter, rep, false)
				break
		life[i] -= dt
		if trail[i] >= 0:
			battle.effects.update_rail_trail(trail[i], hit_point, hit or life[i] <= 0.0)
		if hit or life[i] <= 0.0:
			_remove(i)
			continue
		pos[i] = p1
		i += 1


static func _cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / GRID_CELL), floori(p.y / GRID_CELL), floori(p.z / GRID_CELL))


func _build_grid(ships: Array) -> void:
	_grid.clear()
	for j in ships.size():
		var o: Ship = ships[j]
		if not o.alive:
			continue
		var r: float = o.radius + (o.position - o.prev_position).length() + GRID_STEP
		var ext := Vector3(r, r, r)
		var lo := _cell(o.position - ext)
		var hi := _cell(o.position + ext)
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					var c := Vector3i(x, y, z)
					if _grid.has(c):
						_grid[c].append(j)
					else:
						_grid[c] = [j]


## Places the tracer MultiMesh instances for the rounds' current positions
## (once per physics tick, after step).
func render() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var cp := cam.global_position if cam else Vector3.ZERO
	var np := 0
	var nr := 0
	for i in pos.size():
		var p := pos[i]
		var d := p.distance_to(cp)
		var v := vel[i]
		var sp := v.length()
		if sp < 1.0:
			continue
		var dir := v / sp
		var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		var b := Basis.looking_at(dir, up)
		if kind[i] == KIND_PDC:
			if np >= MAX_PDC_VIS:
				continue
			var w := maxf(0.35, d * 0.0011)
			var l := maxf(18.0, d * 0.012)
			_place_tracer(_pdc_mm, np, np, uid[i], Transform3D(Basis(b.x * w, b.y * w, b.z * l), p - dir * l * 0.5))
			np += 1
		else:
			if nr >= MAX_RAIL_VIS:
				continue
			var w := maxf(1.2, d * 0.0018)
			var l := maxf(250.0, d * 0.05)
			_place_tracer(_rail_mm, nr, MAX_PDC_VIS + nr, uid[i], Transform3D(Basis(b.x * w, b.y * w, b.z * l), p - dir * l * 0.5))
			nr += 1
	_pdc_mm.visible_instance_count = np
	_rail_mm.visible_instance_count = nr


## Tracer slots are packed each tick, so a slot can show a different round than
## last tick (swap-removal, first use). Physics interpolation would then draw
## it partway between two unrelated rounds, so such a slot starts from its new
## transform instead.
func _place_tracer(mm: MultiMesh, slot: int, key: int, id: int, xf: Transform3D) -> void:
	mm.set_instance_transform(slot, xf)
	if _slot_uid[key] != id:
		_slot_uid[key] = id
		mm.reset_instance_physics_interpolation(slot)


func count_pdc() -> int:
	var n := 0
	for k in kind:
		if k == KIND_PDC:
			n += 1
	return n
