class_name ProjectileManager
extends Node3D
## Data-oriented pool for PDC rounds and railgun slugs: packed arrays,
## swept-segment hit tests against ships/torpedoes, and GPU-flown MultiMesh
## tracers (shaders/tracer.gdshader): a round's tracer slot is written when it
## is fired and freed when it is removed, never per tick.
##
## A tick runs in two passes. The scan (_scan) is pure: from the tick-start
## snapshot it finds, for every round, whether it crosses the torpedo it was
## fired at and whether any enemy ship is near its path, spread over worker
## threads when there are many rounds. The serial pass then moves every round
## and resolves only the flagged ones, in the same order and with the same
## tests as a single pass would, so results don't depend on the threading.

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
const SCAN_CHUNK := 512         # rounds per scan task
# Scan flags (_scan_range): any of them puts a round in the serial pass.
const F_TORP := 1               # crosses its torpedo's path (if it's still alive)
const F_LOST := 2               # fired at a torpedo that is gone
const F_NEAR := 4               # an enemy ship is listed in its grid cell (or it skips the grid)
const F_GONE := 8               # out of life
const F_TRAIL := 16             # draws a slug line
const TORP_SHIFT := 5           # flags >> TORP_SHIFT: index of its torpedo in _torps + 1


## One scan task: rounds [start, end) and their _scan_range() results.
class Scan:
	var start := 0
	var end := 0
	var flags := PackedInt32Array()
	var pos := PackedVector3Array()
	var life := PackedFloat32Array()
	var todo := PackedInt32Array()   # flagged rounds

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
var _scans: Array[Scan] = []
var _scan_dt := 0.0
var _scan := PackedInt32Array()   # by round index, kept in step with the round arrays: _scan_range() flags
var _pos0 := PackedVector3Array()  # by round index, likewise: positions at the start of the tick
var stats := {"pdc_fired": 0, "rail_fired": 0, "rail_hits": 0, "pdc_torp_kills": 0}


func setup(p_battle: Node) -> void:
	battle = p_battle
	_tracers.resize(2)
	# PDC tracers stay near the glow threshold: a burst reads as a crisp
	# incandescent dashed stream (as on the show) and dense crossfire blooms.
	_tracers[KIND_PDC] = GpuPool.new(self, _tracer_mesh(Color(1.0, 0.78, 0.42), 1.4, 0.22, 0.00075, 11.0, 0.0045), MAX_PDC_VIS)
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
	var todo := _scan_all(dt)
	var none: Array = []
	var grid_v2 := (GRID_STEP / dt) * (GRID_STEP / dt)   # rounds faster than this skip the grid
	var inv_cell := 1.0 / GRID_CELL
	# Resolve the flagged rounds in the order a single pass over all rounds
	# would: ascending, except that a removal moves the last round into the
	# freed slot, where it comes up next. Unflagged rounds need nothing: the
	# scan already moved them and counted down their life.
	var lo := 0
	var hi := todo.size()
	while lo < hi:
		var i := todo[lo]
		var sc := _scan[i]
		var p0 := _pos0[i]
		var p1 := pos[i]
		var v := vel[i]
		var hit := false
		var hit_point := p1
		var k := kind[i]
		# PDC round vs the torpedo it was aimed at (relative-motion sweep).
		if k == KIND_PDC:
			var tu := aim[i]
			if tu >= 0:
				var ti := (sc >> TORP_SHIFT) - 1
				if ti >= 0 and _torp_live[ti] == 1:
					if sc & F_TORP:
						var tp := _torps[ti]
						_torp_live[ti] = 0
						tp.kill(false)
						stats.pdc_torp_kills += 1
						battle.on_torpedo_intercepted(tp, src[i])
						hit = true
				else:
					aim[i] = -1   # its torpedo is gone: stop checking
		if not hit and sc & F_NEAR:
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
						else:
							var hn: Vector3 = h.normal
							var hd: Vector3 = h.dir
							var wn := (o.global_basis * hn).normalized()
							var refl := (o.global_basis * hd).normalized().bounce(wn)
							battle.effects.ricochet(wp, refl, wn, o.velocity, true)
						battle.on_kinetic_hit(o, shooter, rep, true)
					else:
						var rep := o.take_kinetic(h, pen[i], dmg[i], 1, 4.0, 6.0, shooter)
						battle.effects.spark(wp)
						if rep.has("Ricochet") or rep.has("Non-penetration"):
							var hn: Vector3 = h.normal
							var hd: Vector3 = h.dir
							var wn := (o.global_basis * hn).normalized()
							var refl := (o.global_basis * hd).normalized().bounce(wn)
							battle.effects.ricochet(wp, refl, wn, o.velocity, false)
						battle.on_kinetic_hit(o, shooter, rep, false)
					break
		if trail[i] >= 0:
			battle.effects.update_rail_trail(trail[i], hit_point, hit or life[i] <= 0.0)
		if not (hit or life[i] <= 0.0):
			lo += 1
			continue
		var last := pos.size() - 1   # _remove() moves the last round into slot i
		_scan[i] = _scan[last]
		_scan.resize(last)
		_pos0[i] = _pos0[last]
		_pos0.resize(last)
		_remove(i)
		if last != i and todo[hi - 1] == last:
			hi -= 1   # the moved round is flagged too: it comes up next, in slot i
		else:
			lo += 1
	_pos0 = PackedVector3Array()


## Steps every round (position and life) with _scan_range(), on worker
## threads when there are enough rounds to be worth it. Leaves the flags in
## _scan and the tick-start positions in _pos0; returns the flagged rounds,
## ascending.
func _scan_all(dt: float) -> PackedInt32Array:
	_scan_dt = dt
	var n := pos.size()
	var tasks := maxi(1, ceili(float(n) / SCAN_CHUNK))
	while _scans.size() < tasks:
		_scans.append(Scan.new())
	for c in tasks:
		_scans[c].start = c * SCAN_CHUNK
		_scans[c].end = mini(n, (c + 1) * SCAN_CHUNK)
	if tasks == 1:
		_scan_task(0)
	else:
		var gid := WorkerThreadPool.add_group_task(_scan_task, tasks, -1, true, "PDC round scan")
		WorkerThreadPool.wait_for_group_task_completion(gid)
	var todo := PackedInt32Array()
	var p1 := PackedVector3Array()
	var l1 := PackedFloat32Array()
	_scan = PackedInt32Array()
	for c in tasks:
		var sc := _scans[c]
		_scan.append_array(sc.flags)
		p1.append_array(sc.pos)
		l1.append_array(sc.life)
		todo.append_array(sc.todo)
		sc.flags = PackedInt32Array()
		sc.pos = PackedVector3Array()
		sc.life = PackedFloat32Array()
		sc.todo = PackedInt32Array()
	_pos0 = pos
	pos = p1
	life = l1
	return todo


func _scan_task(c: int) -> void:
	_scan_range(_scans[c])


## The part of a tick that doesn't depend on other rounds, for the rounds in
## `sc`: safe off the main thread, as it only reads the rounds and the
## tick-start snapshot. Moves each round and counts down its life (into
## sc.pos / sc.life), and flags it for the serial pass (sc.flags, sc.todo) if
## it could do anything there, with (index of its torpedo in _torps + 1) <<
## TORP_SHIFT. A round whose torpedo another round kills earlier in the
## serial pass isn't flagged for it: it could no longer hit it anyway, and
## next tick it finds the torpedo gone (F_LOST).
func _scan_range(sc: Scan) -> void:
	var a := sc.start
	var m := sc.end - a
	var flags := PackedInt32Array()
	var p1s := PackedVector3Array()
	var l1s := PackedFloat32Array()
	var todo := PackedInt32Array()
	flags.resize(m)
	p1s.resize(m)
	l1s.resize(m)
	var dt := _scan_dt
	var none: Array = []
	var grid_v2 := (GRID_STEP / dt) * (GRID_STEP / dt)
	var inv_cell := 1.0 / GRID_CELL
	for k in m:
		var i := a + k
		var p0 := pos[i]
		var v := vel[i]
		var p1 := p0 + v * dt
		p1s[k] = p1
		l1s[k] = life[i] - dt
		var f := 0
		if kind[i] == KIND_PDC:
			var tu := aim[i]
			if tu >= 0:
				var ti: int = _torp_k.get(tu, -1)
				f = (ti + 1) << TORP_SHIFT
				if ti < 0:
					f |= F_LOST
				else:
					var rel0 := p0 - _torp_prev[ti]
					var rel1 := p1 - _torp_pos[ti]
					var reach := TORP_HIT_R + (rel1 - rel0).length()
					if rel1.length_squared() <= reach * reach and Ballistics.point_segment_distance(Vector3.ZERO, rel0, rel1) < TORP_HIT_R:
						f |= F_TORP
		var enemy := 1 - fac[i]
		var cands: Array = _alive_of[enemy] if v.length_squared() > grid_v2 else _grids[enemy].get(
			Vector3i(floori(p1.x * inv_cell), floori(p1.y * inv_cell), floori(p1.z * inv_cell)), none)
		if not cands.is_empty():
			f |= F_NEAR
		if l1s[k] <= 0.0:   # as stored: float32
			f |= F_GONE
		if trail[i] >= 0:
			f |= F_TRAIL
		flags[k] = f
		if f & (F_TORP | F_LOST | F_NEAR | F_GONE | F_TRAIL):
			todo.append(i)
	sc.flags = flags
	sc.pos = p1s
	sc.life = l1s
	sc.todo = todo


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
