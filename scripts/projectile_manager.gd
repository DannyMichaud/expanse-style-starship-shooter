class_name ProjectileManager
extends Node3D
## Data-oriented pool for PDC rounds and railgun slugs: packed arrays,
## swept-segment hit tests against ships/torpedoes, and GPU-flown MultiMesh
## tracers (shaders/tracer.gdshader): a round's tracer slot is written when it
## is fired and freed when it is removed, never per tick.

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
var slot := PackedInt32Array()    # tracer instance in its kind's pool, or -1 (pool full)

var _grid: Dictionary = {}        # Vector3i cell -> ship indices, ascending
var _tracers: Array[TracerPool] = []   # indexed by kind
var stats := {"pdc_fired": 0, "rail_fired": 0, "rail_hits": 0, "pdc_torp_kills": 0}


func setup(p_battle: Node) -> void:
	battle = p_battle
	_tracers.resize(2)
	# PDC tracers stay near the glow threshold: a burst reads as a dashed line
	# (as on the show) and only dense crossfire blooms.
	_tracers[KIND_PDC] = TracerPool.new(self, MAX_PDC_VIS, Color(1.0, 0.78, 0.45), 1.2, 0.25, 0.0009, 12.0, 0.005)
	# Slugs: a compact white-hot head; Effects draws the fading wake behind.
	_tracers[KIND_RAIL] = TracerPool.new(self, MAX_RAIL_VIS, Color(0.75, 0.88, 1.0), 6.0, 0.8, 0.0015, 40.0, 0.015)


## Tracers are drawn at the battle time of the rendered frame: physics
## interpolation shows everything else between the last two ticks.
func _process(_dt: float) -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	var now: float = battle.time - dt * (1.0 - Engine.get_physics_interpolation_fraction())
	for tp in _tracers:
		tp.material.set_shader_parameter(&"now", now)


## Fixed-capacity MultiMesh of tracers with a free list of instance slots.
class TracerPool:
	var mm: MultiMesh
	var material: ShaderMaterial
	var _free := PackedInt32Array()
	var _used := 0   # slots handed out so far (the drawn range)

	func _init(parent: Node3D, count: int, color: Color, energy: float,
			min_w: float, w_per_m: float, min_l: float, l_per_m: float) -> void:
		material = ShaderMaterial.new()
		material.shader = preload("res://shaders/tracer.gdshader")
		material.set_shader_parameter(&"color", Color(color.r * energy, color.g * energy, color.b * energy, 1.0))
		material.set_shader_parameter(&"min_width", min_w)
		material.set_shader_parameter(&"width_per_m", w_per_m)
		material.set_shader_parameter(&"min_length", min_l)
		material.set_shader_parameter(&"length_per_m", l_per_m)
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE
		bm.material = material
		mm = ShipBuilder.pooled_multimesh(bm, count, true)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
		# Instances hold launch data, not per-tick poses: nothing to interpolate.
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		parent.add_child(mmi)

	## A slot showing a round that was at `p` with velocity `v` (`rel` relative to
	## its shooter) at time `t0`, or -1.
	func open(p: Vector3, v: Vector3, rel: Vector3, t0: float) -> int:
		var s: int
		if not _free.is_empty():
			s = _free[_free.size() - 1]
			_free.resize(_free.size() - 1)
		elif _used < mm.instance_count:
			s = _used
			_used += 1
			mm.visible_instance_count = _used
		else:
			return -1
		mm.set_instance_transform(s, Transform3D(Basis(v, rel, Vector3.ZERO), p))
		mm.set_instance_custom_data(s, Color(t0, 1.0, 0.0, 0.0))
		return s

	func close(s: int) -> void:
		mm.set_instance_custom_data(s, Color(0.0, 0.0, 0.0, 0.0))
		_free.append(s)


func spawn_pdc(p: Vector3, v: Vector3, shooter: Ship, torp: Torpedo) -> void:
	_add(p, v, PDC_LIFE, KIND_PDC, shooter, PDC.PEN, PDC.DMG, torp)
	stats.pdc_fired += 1


func spawn_rail(p: Vector3, v: Vector3, shooter: Ship, p_pen: float, p_dmg: float) -> void:
	_add(p, v, RAIL_LIFE, KIND_RAIL, shooter, p_pen, p_dmg, null)
	trail[trail.size() - 1] = battle.effects.rail_trail(p, v.length())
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
	# It is stepped once this same tick, so its flight clock starts a tick back.
	slot.append(_tracers[k].open(p, v, v - shooter.velocity, battle.time - get_physics_process_delta_time()))


func _remove(i: int) -> void:
	if slot[i] >= 0:
		_tracers[kind[i]].close(slot[i])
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
		slot[i] = slot[last]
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
	slot.resize(last)


func step(dt: float) -> void:
	var ships: Array = battle.ships
	_build_grid(ships)
	var every_ship := range(ships.size())
	var none: Array = []
	var grid_v2 := (GRID_STEP / dt) * (GRID_STEP / dt)   # rounds faster than this skip the grid
	var inv_cell := 1.0 / GRID_CELL
	var i := 0
	while i < pos.size():
		var p0 := pos[i]
		var v := vel[i]
		var p1 := p0 + v * dt
		var hit := false
		var hit_point := p1
		var k := kind[i]
		# PDC round vs the torpedo it was aimed at (relative-motion sweep).
		if k == KIND_PDC:
			var t = aimed[i]
			if t != null:
				if is_instance_valid(t) and t.alive:
					var tp: Torpedo = t
					var rel0 := p0 - tp.prev_position
					var rel1 := p1 - tp.position
					var reach := TORP_HIT_R + (rel1 - rel0).length()
					if rel1.length_squared() <= reach * reach and Ballistics.point_segment_distance(Vector3.ZERO, rel0, rel1) < TORP_HIT_R:
						tp.kill(false)
						stats.pdc_torp_kills += 1
						battle.on_torpedo_intercepted(tp, src[i])
						hit = true
				else:
					aimed[i] = null   # its torpedo is gone: stop checking
		if not hit:
			var f := fac[i]
			var fast := v.length_squared() > grid_v2
			var cands: Array = every_ship if fast else _grid.get(
				Vector3i(floori(p1.x * inv_cell), floori(p1.y * inv_cell), floori(p1.z * inv_cell)), none)
			for j in cands:
				var o: Ship = ships[j]
				if o.faction_id == f or not o.alive:
					continue
				# Cheap reject before the swept test: the segment can't reach the
				# hull sphere if its end is farther than radius + step length.
				var reach: float = o.radius + v.length() * dt + (o.position - o.prev_position).length()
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


## Grid cell of `p` (must match the inline key in step()).
static func _cell(p: Vector3) -> Vector3i:
	var inv_cell := 1.0 / GRID_CELL
	return Vector3i(floori(p.x * inv_cell), floori(p.y * inv_cell), floori(p.z * inv_cell))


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


func count_pdc() -> int:
	var n := 0
	for k in kind:
		if k == KIND_PDC:
			n += 1
	return n
