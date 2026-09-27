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
# Broadphase for round-vs-ship tests: a uniform grid per fleet rebuilt every
# tick. Each ship is listed in every cell its hit reach (hull radius + its
# motion this tick + GRID_STEP) overlaps, so a round moving at most GRID_STEP
# per tick can only hit enemy ships listed in the cell of its end point.
# Faster rounds (railgun slugs) test every enemy ship.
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
var aim := PackedInt32Array()     # uid of the torpedo a PDC round was fired at, or -1
var trail := PackedInt32Array()   # Effects rail-trail id, or -1
var slot := PackedInt32Array()    # tracer instance in its kind's pool, or -1 (pool full)

# Per-tick snapshot for step(): ships and torpedoes don't move while rounds are
# stepped, and reading packed arrays is far cheaper than node properties.
var _grids: Array[Dictionary] = [{}, {}]   # per fleet: Vector3i cell -> its alive ships' indices, ascending
var _alive_of: Array = [[], []]            # per fleet: its alive ships' indices, ascending
var _ship_pos := PackedVector3Array()      # by index in battle.ships
var _ship_prev := PackedVector3Array()
var _ship_rad := PackedFloat64Array()
var _ship_move := PackedFloat64Array()     # distance moved this tick
var _torps: Array[Torpedo] = []            # alive at the start of the step
var _torp_k: Dictionary = {}               # torpedo uid -> index in _torps
var _torp_pos := PackedVector3Array()
var _torp_prev := PackedVector3Array()
var _torp_live := PackedByteArray()        # cleared when a round kills it this step
var _tracers: Array[GpuPool] = []   # indexed by kind
var stats := {"pdc_fired": 0, "rail_fired": 0, "rail_hits": 0, "pdc_torp_kills": 0}


func setup(p_battle: Node) -> void:
	battle = p_battle
	_tracers.resize(2)
	# PDC tracers stay near the glow threshold: a burst reads as a dashed line
	# (as on the show) and only dense crossfire blooms.
	_tracers[KIND_PDC] = GpuPool.new(self, _tracer_mesh(Color(1.0, 0.78, 0.45), 1.2, 0.25, 0.0009, 12.0, 0.005), MAX_PDC_VIS)
	# Slugs: a cyan-white teardrop in a violet halo; Effects draws the line
	# from the muzzle.
	var slug_mat := ShaderMaterial.new()
	slug_mat.shader = preload("res://shaders/rail_slug.gdshader")
	var slug_mesh := QuadMesh.new()
	slug_mesh.size = Vector2.ONE
	slug_mesh.material = slug_mat
	_tracers[KIND_RAIL] = GpuPool.new(self, slug_mesh, MAX_RAIL_VIS)


## Unit box drawn as a tracer streak by shaders/tracer.gdshader.
static func _tracer_mesh(color: Color, energy: float, min_w: float, w_per_m: float, min_l: float, l_per_m: float) -> Mesh:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/tracer.gdshader")
	material.set_shader_parameter(&"color", Color(color.r * energy, color.g * energy, color.b * energy, 1.0))
	material.set_shader_parameter(&"min_width", min_w)
	material.set_shader_parameter(&"width_per_m", w_per_m)
	material.set_shader_parameter(&"min_length", min_l)
	material.set_shader_parameter(&"length_per_m", l_per_m)
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	bm.material = material
	return bm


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
	aim.append(torp.uid if torp != null else -1)
	trail.append(-1)
	# Tracer launch data: position `p` at time t0, velocity, velocity relative to
	# the shooter. It is stepped once this same tick, so its clock starts a tick back.
	var t0: float = battle.time - get_physics_process_delta_time()
	slot.append(_tracers[k].open(Transform3D(Basis(v, v - shooter.velocity, Vector3.ZERO), p), Color(t0, 1.0, 0.0, 0.0)))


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
		aim[i] = aim[last]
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
	aim.resize(last)
	trail.resize(last)
	slot.resize(last)


func step(dt: float) -> void:
	var ships: Array = battle.ships
	_snapshot(ships)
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
			var tu := aim[i]
			if tu >= 0:
				var ti: int = _torp_k.get(tu, -1)
				if ti >= 0 and _torp_live[ti] == 1:
					var rel0 := p0 - _torp_prev[ti]
					var rel1 := p1 - _torp_pos[ti]
					var reach := TORP_HIT_R + (rel1 - rel0).length()
					if rel1.length_squared() <= reach * reach and Ballistics.point_segment_distance(Vector3.ZERO, rel0, rel1) < TORP_HIT_R:
						var tp := _torps[ti]
						_torp_live[ti] = 0
						tp.kill(false)
						stats.pdc_torp_kills += 1
						battle.on_torpedo_intercepted(tp, src[i])
						hit = true
				else:
					aim[i] = -1   # its torpedo is gone: stop checking
		if not hit:
			var enemy := 1 - fac[i]
			var cands: Array = _alive_of[enemy] if v.length_squared() > grid_v2 else _grids[enemy].get(
				Vector3i(floori(p1.x * inv_cell), floori(p1.y * inv_cell), floori(p1.z * inv_cell)), none)
			if not cands.is_empty():
				var step_len := v.length() * dt
				for j: int in cands:
					var sp := _ship_pos[j]
					var rad := _ship_rad[j]
					# Cheap reject before the swept test: the segment can't reach the
					# hull sphere if its end is farther than radius + step length.
					var reach := rad + step_len + _ship_move[j]
					if p1.distance_squared_to(sp) > reach * reach:
						continue
					var a := p0 + (sp - _ship_prev[j])
					if Ballistics.point_segment_distance(sp, a, p1) > rad:
						continue
					var o: Ship = ships[j]
					if not o.alive:   # destroyed earlier in this step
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
						battle.effects.rail_hit(o, h, penetrated)
						if penetrated:
							battle.effects.debris(wp, o.velocity, 6, 0.8, o.def.livery)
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


## Takes the per-tick snapshot of ships (per-fleet grids) and torpedoes.
func _snapshot(ships: Array) -> void:
	var n := ships.size()
	_ship_pos.resize(n)
	_ship_prev.resize(n)
	_ship_rad.resize(n)
	_ship_move.resize(n)
	_alive_of = [[], []]
	for g in _grids:
		g.clear()
	for j in n:
		var o: Ship = ships[j]
		if not o.alive:
			continue
		var p := o.position
		var pv := o.prev_position
		var move := (p - pv).length()
		_ship_pos[j] = p
		_ship_prev[j] = pv
		_ship_rad[j] = o.radius
		_ship_move[j] = move
		_alive_of[o.faction_id].append(j)
		var grid: Dictionary = _grids[o.faction_id]
		var r: float = o.radius + move + GRID_STEP
		var ext := Vector3(r, r, r)
		var lo := _cell(p - ext)
		var hi := _cell(p + ext)
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					var c := Vector3i(x, y, z)
					if grid.has(c):
						grid[c].append(j)
					else:
						grid[c] = [j]
	_torps.clear()
	_torp_k.clear()
	_torp_pos.clear()
	_torp_prev.clear()
	_torp_live.clear()
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if tp.alive:
			_torp_k[tp.uid] = _torps.size()
			_torps.append(tp)
			_torp_pos.append(tp.position)
			_torp_prev.append(tp.prev_position)
			_torp_live.append(1)


func count_pdc() -> int:
	var n := 0
	for k in kind:
		if k == KIND_PDC:
			n += 1
	return n
