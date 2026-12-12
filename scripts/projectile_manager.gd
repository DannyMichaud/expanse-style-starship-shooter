class_name ProjectileManager
extends Node3D
## Data-oriented pool for PDC rounds and railgun slugs: packed arrays,
## swept-segment hit tests against ships/torpedoes, and GPU-flown MultiMesh
## tracers (shaders/tracer.gdshader): a round's tracer slot is written when it
## is fired and freed when it is removed, never per tick.
##
## A tick runs in two passes. The scan (_scan_all) is pure: from the tick-start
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
const TORP_HIT_R2 := TORP_HIT_R * TORP_HIT_R
const MAX_PDC_VIS := 24000
const MAX_RAIL_VIS := 1024
# Broadphase for round-vs-ship tests: a uniform grid per fleet rebuilt every
# tick. Each ship is listed in every cell its hit reach (hull radius + its
# motion this tick + GRID_STEP) overlaps, so a round moving at most GRID_STEP
# per tick can only hit enemy ships listed in the cell of its end point.
# Longer sweeps sample overlapping cells along the segment.
const GRID_CELL := 360.0
const INV_CELL := 1.0 / GRID_CELL
# Wrap each axis separately for a direct array lookup with no capacity
# limit on occupied cells. Distant cells share a list and are rejected
# by the ordinary squared-distance test.
const GRID_BITS := 5
const GRID_MASK := (1 << GRID_BITS) - 1
const GRID_VOLUME := 1 << (3 * GRID_BITS)
const GRID_STEP := 75.0          # covers all PDC rounds up to 4500 m/s
const TORP_HASH_SIZE := 1024     # lock-free flat torpedo uid -> index hash (power of 2)
const SCAN_CHUNK := 512          # minimum rounds per scan task
const MAX_SCAN_TASKS := 28
const SCAN_WORKERS := 7          # let a worker take multiple chunks in dense battles
# Scan flags (_scan_range): any of them puts a round in the serial pass.
const F_TORP := 1                # crosses its torpedo's path (if it's still alive)
const F_LOST := 2                # fired at a torpedo that is gone
const F_NEAR := 4                # the segment intersects a candidate hull box
const F_GONE := 8                # out of life
const F_TRAIL := 16              # draws a slug line
const TORP_SHIFT := 5            # flags >> TORP_SHIFT: index of its torpedo in _torps + 1
const RAIL_SLUG_T := 0.01          # slug mass (t): the momentum it hands wreckage it hits
const PDC_ROUND_T := 0.0002


## One scan task: rounds [start, end) and their _scan_range() results.
## Zero-copy design: pos/vel/t0/expire are immutable after spawn, so workers
## only emit the tiny subset (~1-2%) of flagged rounds into todo/todo_flags/todo_ship!
class Scan:
	var start := 0
	var end := 0
	var todo := PackedInt32Array()       # flagged round indices, ascending
	var todo_flags := PackedInt32Array() # parallel scan flags for todo
	var todo_ship := PackedInt32Array()  # parallel hit ship index (or -1)

var battle: Node
var pos := PackedVector3Array()    # immutable launch origin (p(t) = pos + vel * (t - t0))
var vel := PackedVector3Array()
var v_step := PackedFloat32Array() # precomputed vel.length() * dt (zero sqrt in scan loop!)
var t0 := PackedFloat64Array()     # launch battle time (exact 64-bit)
var expire := PackedFloat64Array() # expiration battle time (t0 + lifetime)
var kind := PackedInt32Array()
var fac := PackedInt32Array()
var pen := PackedFloat32Array()
var dmg := PackedFloat32Array()
var src: Array = []
var aim := PackedInt32Array()      # uid of the torpedo a PDC round was fired at, or -1
var trail := PackedInt32Array()    # Effects rail-trail id, or -1
var slot := PackedInt32Array()     # tracer instance in its kind's pool, or -1 (pool full)

# Per-tick snapshot for step(): 100% flat Packed*Arrays so worker threads suffer
# ZERO Dictionary/Array/RefCounted atomic contention across CPU cores.
var _grid_head := PackedInt32Array()
var _grid_ship := PackedInt32Array()
var _grid_next := PackedInt32Array()
var _grid_count := 0
var _alive0 := PackedInt32Array()          # bodies fleet 1 rounds can hit (fleet 0 ships + wreckage), ascending
var _alive1 := PackedInt32Array()          # bodies fleet 0 rounds can hit (fleet 1 ships + wreckage), ascending
# Bodies rounds can hit: battle.ships, then the pieces torn off ships
# (Effects.fragments). The _ship_* arrays below are indexed the same way.
var _bodies: Array = []
var _n_ships := 0
var _ship_box_end := 0                     # _box_min/_box_max: ships' boxes end here, wreckage's follow
var _cached_frag_ver := -1                 # Effects.fragments_ver the wreckage boxes were copied at
var _hit_wp := Vector3.ZERO                # world impact point of the last _hit_body() hit
var _ship_pos := PackedVector3Array()      # by body index
var _ship_prev := PackedVector3Array()
var _ship_rad := PackedFloat64Array()
var _ship_move := PackedFloat64Array()     # distance moved this tick
var _ship_ix := PackedVector3Array()       # rows of sim_inv_basis (x, y, z)
var _ship_iy := PackedVector3Array()
var _ship_iz := PackedVector3Array()
var _ship_bmin := PackedVector3Array()     # hull_bounds.position
var _ship_bmax := PackedVector3Array()     # hull_bounds.end
var _ship_box_off := PackedInt32Array()    # start index in _box_min/_box_max
var _ship_box_cnt := PackedInt32Array()    # number of hull boxes
var _box_min := PackedVector3Array()
var _box_max := PackedVector3Array()
var _cached_box_ver := PackedInt32Array()    # skips copying static hull boxes unless a ship broke up
var _torps: Array[Torpedo] = []            # alive at the start of the step
var _th_uid := PackedInt32Array()          # lock-free torpedo uid hash table
var _th_idx := PackedInt32Array()
var _th_used := PackedInt32Array()
var _torp_pos := PackedVector3Array()
var _torp_prev := PackedVector3Array()
var _torp_live := PackedByteArray()        # cleared when a round kills it this step
var _tracers: Array[GpuPool] = []          # indexed by kind
var _scans: Array[Scan] = []
var _native_scan := false
var _native_grid := false
var _scan_dt := 0.0
var _scan_now := 0.0
var _last_dt := 1.0 / 60.0
var _todo_buf := PackedInt32Array()
var _todo_flags_buf := PackedInt32Array()
var _todo_ship_buf := PackedInt32Array()
var _cam_pos := Vector3.ZERO
var _have_cam := false
# Tiny lock-free snapshot of active railgun slugs for parallel ShipAI reactive evasion.
var rail_pos := PackedVector3Array()
var rail_vel := PackedVector3Array()
var rail_fac := PackedInt32Array()
var rail_age := PackedFloat32Array()
var rail_uid := PackedInt32Array()
var stats := {"pdc_fired": 0, "rail_fired": 0, "rail_hits": 0, "pdc_torp_kills": 0, "wreck_hits": 0}


func setup(p_battle: Node) -> void:
	battle = p_battle
	_native_scan = _load_native_scan()
	_native_grid = _native_scan and ClassDB.class_has_method(&"FleetBroadphase", &"build_grid")
	_grid_head.resize(GRID_VOLUME * 2)
	_grid_head.fill(-1)
	_th_uid.resize(TORP_HASH_SIZE); _th_uid.fill(-1)
	_th_idx.resize(TORP_HASH_SIZE); _th_idx.fill(-1)
	_tracers.resize(2)
	var large_battle := Net.is_multiplayer() or Game.squadrons > 3
	var pdc_vis := MAX_PDC_VIS if large_battle else 4096
	var rail_vis := MAX_RAIL_VIS if large_battle else 256
	# PDC tracers stay near the glow threshold: a burst reads as a crisp
	# incandescent dashed stream (as on the show) and dense crossfire blooms.
	_tracers[KIND_PDC] = GpuPool.new(self, _tracer_mesh(Color(1.0, 0.78, 0.42), 1.4, 0.22, 0.00075, 11.0, 0.0045), pdc_vis)
	# Slugs: a cyan-white teardrop in a violet halo; Effects draws the line
	# from the muzzle.
	var slug_mat := ShaderMaterial.new()
	slug_mat.shader = preload("res://shaders/rail_slug.gdshader")
	var slug_mesh := QuadMesh.new()
	slug_mesh.size = Vector2.ONE
	slug_mesh.material = slug_mat
	_tracers[KIND_RAIL] = GpuPool.new(self, slug_mesh, rail_vis)


## A single camera-facing streak per live slot, including the end-on glow.
static func _tracer_mesh(color: Color, energy: float, min_w: float, w_per_m: float, min_l: float, l_per_m: float) -> Mesh:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/tracer.gdshader")
	material.set_shader_parameter(&"color", Color(color.r * energy, color.g * energy, color.b * energy, 1.0))
	material.set_shader_parameter(&"min_width", min_w)
	material.set_shader_parameter(&"width_per_m", w_per_m)
	material.set_shader_parameter(&"min_length", min_l)
	material.set_shader_parameter(&"length_per_m", l_per_m)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = material
	return quad


func spawn_pdc(p: Vector3, v: Vector3, shooter: Ship, torp: Torpedo) -> void:
	_add(p, v, PDC_LIFE, KIND_PDC, shooter, PDC.PEN, PDC.DMG, torp)
	stats.pdc_fired += 1
	if battle != null and battle.net_sync != null and Net.is_server():
		battle.net_sync.server_record_pdc_visual(p, v, shooter.velocity)


func spawn_rail(p: Vector3, v: Vector3, shooter: Ship, p_pen: float, p_dmg: float, superweapon := false) -> void:
	_add(p, v, RAIL_LIFE, KIND_RAIL, shooter, p_pen, p_dmg, null)
	var tid: int = battle.effects.rail_trail(p, superweapon)
	trail[trail.size() - 1] = tid
	rail_pos.append(p)
	rail_vel.append(v)
	rail_fac.append(shooter.faction_id)
	rail_age.append(0.0)
	rail_uid.append(tid)
	stats.rail_fired += 1
	if battle != null and battle.net_sync != null and Net.is_server():
		battle.net_sync.server_on_rail_fired(shooter, 0, p, v)


## Client-side visual-only GPU tracer (zero collision or damage simulation).
func spawn_visual_only(p: Vector3, v: Vector3, shooter_vel: Vector3, k: int, life: float) -> void:
	var t_launch: float = battle.time
	pos.append(p)
	vel.append(v)
	v_step.append(0.0)
	t0.append(t_launch)
	expire.append(t_launch + life)
	kind.append(k)
	fac.append(0)
	pen.append(0.0)
	dmg.append(0.0)
	src.append(null)
	aim.append(-1)
	trail.append(-1)
	slot.append(_tracers[k].open(Transform3D(Basis(v, v - shooter_vel, Vector3.ZERO), p), Color(t_launch, 1.0, 0.0, 0.0)))


## Client-side tracer lifetime expiry without running any hit detection.
func step_visual_only() -> void:
	var n := pos.size()
	if n == 0:
		return
	var now: float = battle.time
	var alive_n := n
	var i := 0
	while i < alive_n:
		if now >= expire[i]:
			alive_n -= 1
			_swap_slot(i, alive_n)
		else:
			i += 1
	if alive_n != n:
		_shrink_all(alive_n)


## Clears all active rounds and releases all GPU tracer slots (round resets).
func clear_all() -> void:
	var n := pos.size()
	for i in n:
		if slot[i] >= 0:
			_tracers[kind[i]].close(slot[i])
	_shrink_all(0)
	rail_pos.resize(0); rail_vel.resize(0); rail_fac.resize(0); rail_age.resize(0); rail_uid.resize(0)


func _add(p: Vector3, v: Vector3, l: float, k: int, shooter: Ship, p_pen: float, p_dmg: float, torp: Torpedo) -> void:
	var t_launch: float = battle.time - _last_dt
	pos.append(p)
	vel.append(v)
	v_step.append(v.length() * _last_dt)
	t0.append(t_launch)
	expire.append(t_launch + l)
	kind.append(k)
	fac.append(shooter.faction_id)
	pen.append(p_pen)
	dmg.append(p_dmg)
	src.append(shooter)
	aim.append(torp.uid if torp != null else -1)
	trail.append(-1)
	# Tracer launch data: position `p` at time t_launch, velocity, velocity relative to
	# the shooter. It is stepped once this same tick, so its clock starts a tick back.
	slot.append(_tracers[k].open(Transform3D(Basis(v, v - shooter.velocity, Vector3.ZERO), p), Color(t_launch, 1.0, 0.0, 0.0)))


func _swap_slot(i: int, last: int) -> void:
	if slot[i] >= 0:
		_tracers[kind[i]].close(slot[i])
	if i != last:
		pos[i] = pos[last]
		vel[i] = vel[last]
		v_step[i] = v_step[last]
		t0[i] = t0[last]
		expire[i] = expire[last]
		kind[i] = kind[last]
		fac[i] = fac[last]
		pen[i] = pen[last]
		dmg[i] = dmg[last]
		src[i] = src[last]
		aim[i] = aim[last]
		trail[i] = trail[last]
		slot[i] = slot[last]


func _shrink_all(new_n: int) -> void:
	pos.resize(new_n)
	vel.resize(new_n)
	v_step.resize(new_n)
	t0.resize(new_n)
	expire.resize(new_n)
	kind.resize(new_n)
	fac.resize(new_n)
	pen.resize(new_n)
	dmg.resize(new_n)
	src.resize(new_n)
	aim.resize(new_n)
	trail.resize(new_n)
	slot.resize(new_n)


func step(dt: float) -> void:
	_last_dt = dt
	var n := pos.size()
	if n == 0:
		if not rail_pos.is_empty():
			rail_pos.resize(0); rail_vel.resize(0); rail_fac.resize(0); rail_age.resize(0); rail_uid.resize(0)
		return
	var now: float = battle.time
	var cam: Camera3D = battle.camera
	_have_cam = cam != null
	if _have_cam:
		_cam_pos = cam.global_position
	var t_pm := Prof.begin()
	_snapshot(battle.ships, battle.effects.fragments, battle.effects.fragments_ver)
	_snapshot_torps()
	t_pm = Prof.end(&"pm.snap", t_pm)
	_scan_all(dt, now, n)
	t_pm = Prof.end(&"pm.scan", t_pm)
	var todo := _todo_buf
	var todo_flags := _todo_flags_buf
	var todo_ship := _todo_ship_buf
	var grid_v2 := (GRID_STEP / dt) * (GRID_STEP / dt)   # rounds faster than this skip the grid
	# Resolve only the flagged rounds in ascending order (swapping removed slots
	# with `last`; if `last` is also flagged it is guaranteed to be todo[hi - 1]).
	var lo := 0
	var hi := todo.size()
	var alive_n := n
	rail_pos.resize(0)
	rail_vel.resize(0)
	rail_fac.resize(0)
	rail_age.resize(0)
	rail_uid.resize(0)
	while lo < hi:
		var i := todo[lo]
		var sc := todo_flags[lo]
		var v := vel[i]
		var age := now - t0[i]
		var p1 := pos[i] + v * age
		var p0 := p1 - v * dt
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
			var hj := todo_ship[lo]
			if hj >= 0 and _hit_body(hj, i, k, p0, p1):
				hit = true
				hit_point = _hit_wp
			else:
				# The worker tests boxes. A miss on a chamfer can still
				# reach the next hull along the segment.
				var enemy := 1 - fac[i]
				var step_len := v.length() * dt
				var use_all := v.length_squared() > grid_v2
				if use_all:
					var al := _alive0 if enemy == 0 else _alive1
					for ai_k in al.size():
						var j := al[ai_k]
						var sp := _ship_pos[j]
						var rad := _ship_rad[j]
						var reach := rad + step_len + _ship_move[j]
						if p1.distance_squared_to(sp) > reach * reach:
							continue
						var a := p0 + (sp - _ship_prev[j])
						if Ballistics.point_segment_distance(sp, a, p1) > rad:
							continue
						if j == hj or not _hit_body(j, i, k, p0, p1):
							continue
						hit = true
						hit_point = _hit_wp
						break
				else:
					var cx := floori(p1.x * INV_CELL)
					var cy := floori(p1.y * INV_CELL)
					var cz := floori(p1.z * INV_CELL)
					var cell := enemy * GRID_VOLUME | ((cx & GRID_MASK) << (2 * GRID_BITS)) | ((cy & GRID_MASK) << GRID_BITS) | (cz & GRID_MASK)
					var e := _grid_head[cell]
					while e >= 0:
						var j := _grid_ship[e]
						e = _grid_next[e]
						var sp := _ship_pos[j]
						var rad := _ship_rad[j]
						var reach := rad + step_len + _ship_move[j]
						if p1.distance_squared_to(sp) > reach * reach:
							continue
						var a := p0 + (sp - _ship_prev[j])
						if Ballistics.point_segment_distance(sp, a, p1) > rad:
							continue
						if j == hj or not _hit_body(j, i, k, p0, p1):
							continue
						hit = true
						hit_point = _hit_wp
						break
		var expired := (sc & F_GONE) != 0
		if trail[i] >= 0:
			battle.effects.update_rail_trail(trail[i], hit_point, hit or expired)
			if not hit and not expired:
				rail_pos.append(p1)
				rail_vel.append(v)
				rail_fac.append(fac[i])
				rail_age.append(age)
				rail_uid.append(trail[i])
		if not (hit or expired):
			lo += 1
			continue
		var last := alive_n - 1
		_swap_slot(i, last)
		alive_n = last
		if last != i and todo[hi - 1] == last:
			todo_flags[lo] = todo_flags[hi - 1]
			todo_ship[lo] = todo_ship[hi - 1]
			hi -= 1   # the moved round is flagged too: it comes up next, in slot i
		else:
			lo += 1
	if alive_n != n:
		_shrink_all(alive_n)
	Prof.end(&"pm.serial", t_pm)


## Sweeps round i (p0 -> p1) against body j, a ship or a piece of wreckage; on
## a hit resolves it and leaves the impact point in _hit_wp.
func _hit_body(j: int, i: int, k: int, p0: Vector3, p1: Vector3) -> bool:
	if j < _n_ships:
		var o: Ship = _bodies[j]
		var h := o.hit_test(p0, p1)
		if h.is_empty():
			return false
		if o.alive:
			_hit_wp = _resolve_ship_hit(i, k, o, h)
		else:
			_hit_wp = o.sim_pos + o.sim_basis * (h.point as Vector3)
			stats.wreck_hits += 1
			o.take_kinetic(h, pen[i], dmg[i], 0, 0, 0, null)
			battle.effects.spark(_hit_wp)
			if k == KIND_RAIL:
				battle.effects.rail_hit(o, h, h.penetrated)
		return true
	var fr: ShipFragment = _bodies[j]
	if not fr.alive:
		return false
	var hf := fr.hit_test(p0, p1)
	if hf.is_empty():
		return false
	_hit_wp = _resolve_fragment_hit(i, k, fr, hf)
	return true


## A round strikes wreckage: sparks (a slug blows debris off it) and the
## piece takes the round's momentum.
func _resolve_fragment_hit(i: int, k: int, fr: ShipFragment, h: Dictionary) -> Vector3:
	var wp: Vector3 = fr.position + fr.basis * (h.point as Vector3)
	stats.wreck_hits += 1
	fr.impulse((vel[i] - fr.velocity) * (RAIL_SLUG_T if k == KIND_RAIL else PDC_ROUND_T), wp)
	battle.effects.spark(wp)
	if k == KIND_RAIL:
		battle.effects.debris(wp, fr.velocity, 6, 0.8, fr.livery)
	return wp


func _resolve_ship_hit(i: int, k: int, o: Ship, h: Dictionary) -> Vector3:
	var shooter: Ship = src[i] if is_instance_valid(src[i]) else null
	var sb := o.sim_basis
	var wp: Vector3 = o.sim_pos + sb * (h.point as Vector3)
	if k == KIND_RAIL:
		stats.rail_hits += 1
		if shooter != null:
			shooter.rail_hits += 1
		var rep := o.take_kinetic(h, pen[i], dmg[i], 8, maxf(12.0, o.length * 0.15), 30.0, shooter)
		var penetrated: bool = h.penetrated
		battle.effects.rail_hit(o, h, penetrated)
		if penetrated:
			battle.effects.debris(wp, o.velocity, 6, 0.8, o.def.livery)
		else:
			var wn := sb * (h.normal as Vector3)
			var refl := (sb * (h.dir as Vector3)).bounce(wn)
			battle.effects.ricochet(wp, refl, wn, o.velocity, true)
		battle.on_kinetic_hit(o, shooter, rep, true, h)
	else:
		var rep := o.take_kinetic(h, pen[i], dmg[i], 1, 4.0, 6.0, shooter)
		battle.effects.spark(wp)
		if _have_cam and wp.distance_squared_to(_cam_pos) < 2500.0 * 2500.0:
			battle.effects.small_impact(o, h)
		if (not _have_cam or wp.distance_squared_to(_cam_pos) <= 64000000.0) and (rep.has("Ricochet") or rep.has("Non-penetration")):
			var wn := sb * (h.normal as Vector3)
			var refl := (sb * (h.dir as Vector3)).bounce(wn)
			battle.effects.ricochet(wp, refl, wn, o.velocity, false)
		if o.is_player:
			battle.on_kinetic_hit(o, shooter, rep, false, h)
	return wp


# Optional local build (tools/build_broadphase.sh). No extension class reference
# at parse time, so a stock editor or unaccelerated export runs the same script.
func _load_native_scan() -> bool:
	if OS.get_environment("FLIP_NO_NATIVE") == "1":
		return false
	if OS.has_feature("web"):
		# A static WebAssembly build can register the same class at startup.
		return ClassDB.class_exists(&"FleetBroadphase") and ClassDB.class_has_method(&"FleetBroadphase", &"scan")
	if not OS.has_feature("linux"):
		return false
	if not OS.has_feature("x86_64") or not OS.has_feature("single"):
		return false
	var base := "res://.godot" if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	var path := base.path_join("broadphase/scan.gdextension")
	if ClassDB.class_exists(&"FleetBroadphase"):
		return ClassDB.class_has_method(&"FleetBroadphase", &"scan")
	if not GDExtensionManager.is_extension_loaded(path):
		if not FileAccess.file_exists(path) or not FileAccess.file_exists(base.path_join("broadphase/scan.so")):
			return false
		if GDExtensionManager.load_extension(path) != GDExtensionManager.LOAD_STATUS_OK:
			return false
	return ClassDB.class_exists(&"FleetBroadphase") and ClassDB.class_has_method(&"FleetBroadphase", &"scan")


func _scan_native(dt: float, now: float, n: int) -> bool:
	var result: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"scan",
		dt, now, n, GRID_BITS, INV_CELL, GRID_STEP, TORP_HIT_R,
		pos, vel, v_step, t0, expire, fac, aim, trail,
		_grid_head, _grid_next, _grid_ship, _alive0, _alive1,
		_ship_pos, _ship_prev, _ship_rad, _ship_move, _ship_ix, _ship_iy, _ship_iz,
		_ship_bmin, _ship_bmax, _ship_box_off, _ship_box_cnt, _box_min, _box_max,
		_torp_pos, _torp_prev, _th_uid, _th_idx)
	if not result is PackedInt32Array or result.size() % 3 != 0:
		_native_scan = false
		return false
	var packed: PackedInt32Array = result
	# The native result stores three parallel columns in one packed array.
	@warning_ignore("integer_division")
	var count := packed.size() / 3
	_todo_buf = packed.slice(0, count)
	_todo_flags_buf = packed.slice(count, count * 2)
	_todo_ship_buf = packed.slice(count * 2)
	return true


## The optional native and threaded GDScript paths scan the same immutable
## data. Only flagged entries are passed to the serial step, in index order.
func _scan_all(dt: float, now: float, n: int) -> void:
	_scan_dt = dt
	_scan_now = now
	if _native_scan and _scan_native(dt, now, n):
		return
	var chunk := maxi(1, n) if OS.has_feature("web") else maxi(SCAN_CHUNK, ceili(float(n) / float(MAX_SCAN_TASKS)))
	var tasks := maxi(1, ceili(float(n) / float(chunk)))
	while _scans.size() < tasks:
		_scans.append(Scan.new())
	for c in tasks:
		_scans[c].start = c * chunk
		_scans[c].end = mini(n, (c + 1) * chunk)
	if tasks == 1:
		_scan_task(0)
	else:
		var gid := WorkerThreadPool.add_group_task(_scan_task, tasks, mini(tasks, SCAN_WORKERS), true, "PDC round scan")
		WorkerThreadPool.wait_for_group_task_completion(gid)
	# The previous result may share worker zero's arrays. Clearing it now
	# would erase the new prefix. Extend the prefix in scan order instead.
	var todo := _scans[0].todo
	var tflags := _scans[0].todo_flags
	var tship := _scans[0].todo_ship
	for c in range(1, tasks):
		var sc := _scans[c]
		if not sc.todo.is_empty():
			todo.append_array(sc.todo)
			tflags.append_array(sc.todo_flags)
			tship.append_array(sc.todo_ship)
	_todo_buf = todo
	_todo_flags_buf = tflags
	_todo_ship_buf = tship


func _scan_task(c: int) -> void:
	_scan_range(_scans[c])


## Read only the packed snapshot. Append flagged results to the worker's own arrays.
func _scan_range(sc: Scan) -> void:
	var todo := sc.todo
	var tflags := sc.todo_flags
	var tship := sc.todo_ship
	todo.resize(0)
	tflags.resize(0)
	tship.resize(0)
	var dt := _scan_dt
	var now := _scan_now
	var heads := _grid_head
	var links := _grid_next
	var bodies := _grid_ship
	var s_pos := _ship_pos
	var s_prev := _ship_prev
	var s_rad := _ship_rad
	var s_move := _ship_move
	var s_ix := _ship_ix
	var s_iy := _ship_iy
	var s_iz := _ship_iz
	var s_bmin := _ship_bmin
	var s_bmax := _ship_bmax
	var s_boff := _ship_box_off
	var s_bcnt := _ship_box_cnt
	var b_min := _box_min
	var b_max := _box_max
	var p_orig := pos
	var p_vel := vel
	var p_vstep := v_step
	var p_t0 := t0
	var p_exp := expire
	var p_fac := fac
	var p_aim := aim
	var p_trail := trail
	var t_pos := _torp_pos
	var t_prev := _torp_prev
	var th_uid := _th_uid
	var th_mask := th_uid.size() - 1
	var th_idx := _th_idx
	var has_torps := not t_pos.is_empty()
	# Most slots have no target and finish the step in an empty cell.
	# Keep per-slot temporaries for the occupied paths. Grid coordinates
	# still use scalar multiplication and floor, including below zero.
	for i in range(sc.start, sc.end):
		var p1 := p_orig[i] + p_vel[i] * (now - p_t0[i])
		var hit_j := -1
		var f := 0
		if p_aim[i] >= 0:
			var tu := p_aim[i]
			var ti := -1
			if has_torps:
				var th := tu & th_mask
				while th_uid[th] != -1:
					if th_uid[th] == tu:
						ti = th_idx[th]
						break
					th = (th + 1) & th_mask
			f = (ti + 1) << TORP_SHIFT
			if ti < 0:
				f |= F_LOST
			else:
				var rel1 := p1 - t_pos[ti]
				var rel0 := (p1 - p_vel[i] * dt) - t_prev[ti]
				var drel := rel1 - rel0
				var d1_2 := rel1.length_squared()
				var drel2 := drel.length_squared()
				if d1_2 <= 2.0 * (TORP_HIT_R2 + drel2):
					var reach := TORP_HIT_R + sqrt(drel2)
					if d1_2 <= reach * reach:
						var d_sq: float
						if drel2 < 1e-9:
							d_sq = rel0.length_squared()
						else:
							var t_p := clampf(-rel0.dot(drel) / drel2, 0.0, 1.0)
							d_sq = (rel0 + drel * t_p).length_squared()
						if d_sq < TORP_HIT_R2:
							f |= F_TORP
		if p_vstep[i] > GRID_STEP:
			hit_j = _long_sweep(1 - p_fac[i], p1 - p_vel[i] * dt, p1, p_vstep[i])
			if hit_j >= 0:
				f |= F_NEAR
		else:
			var e := heads[(1 - p_fac[i]) * GRID_VOLUME
				| ((floori(p1.x * INV_CELL) & GRID_MASK) << (2 * GRID_BITS))
				| ((floori(p1.y * INV_CELL) & GRID_MASK) << GRID_BITS)
				| (floori(p1.z * INV_CELL) & GRID_MASK)]
			if e >= 0:
				var step_len := p_vstep[i]
				while e >= 0:
					var j := bodies[e]
					e = links[e]
					var sp := s_pos[j]
					var rad := s_rad[j]
					var reach := rad + step_len + s_move[j]
					if p1.distance_squared_to(sp) > reach * reach:
						continue
					var pa := (p1 - p_vel[i] * dt) + (sp - s_prev[j])
					var ab := p1 - pa
					var abl2 := ab.length_squared()
					var ps_d2: float
					if abl2 < 1e-9:
						ps_d2 = sp.distance_squared_to(pa)
					else:
						var tt := clampf((sp - pa).dot(ab) / abl2, 0.0, 1.0)
						ps_d2 = sp.distance_squared_to(pa + ab * tt)
					if ps_d2 > rad * rad:
						continue
					if _local_boxes_hit(pa - sp, p1 - sp, s_ix[j], s_iy[j], s_iz[j], s_bmin[j], s_bmax[j], s_boff[j], s_bcnt[j], b_min, b_max):
						f |= F_NEAR
						hit_j = j
						break
		if now >= p_exp[i]:
			f |= F_GONE
		if p_trail[i] >= 0:
			f |= F_TRAIL
		if f & (F_TORP | F_LOST | F_NEAR | F_GONE | F_TRAIL):
			todo.append(i)
			tflags.append(f)
			tship.append(hit_j)
	sc.todo = todo
	sc.todo_flags = tflags
	sc.todo_ship = tship


## Only the infrequent long sweeps need more than one cell. Each probe
## covers a piece shorter than two grid margins. Any point of contact
## is within one margin of a probe, plus the body's own tick movement.
## Preserve the ascending body order of the exhaustive scan, even when
## two bodies lie in different cells or a cell wraps onto another.
func _long_sweep(enemy: int, p0: Vector3, p1: Vector3, step_len: float) -> int:
	var probes := maxi(1, ceili(p0.distance_to(p1) / (GRID_STEP * 1.8)))
	var last := -1
	var best := -1
	for sample in probes:
		var p := p0.lerp(p1, (sample + 0.5) / probes)
		var cell := enemy * GRID_VOLUME | ((floori(p.x * INV_CELL) & GRID_MASK) << (2 * GRID_BITS)) \
				| ((floori(p.y * INV_CELL) & GRID_MASK) << GRID_BITS) | (floori(p.z * INV_CELL) & GRID_MASK)
		if cell == last:
			continue
		last = cell
		var e := _grid_head[cell]
		while e >= 0:
			var j := _grid_ship[e]
			e = _grid_next[e]
			if best >= 0 and j >= best:
				continue
			var sp := _ship_pos[j]
			var rad := _ship_rad[j]
			var reach := rad + step_len + _ship_move[j]
			if p1.distance_squared_to(sp) > reach * reach:
				continue
			var pa := p0 + (sp - _ship_prev[j])
			var ab := p1 - pa
			var d2 := ab.length_squared()
			var u := clampf((sp - pa).dot(ab) / d2, 0.0, 1.0) if d2 >= 1e-9 else 0.0
			if sp.distance_squared_to(pa + ab * u) > rad * rad:
				continue
			if _local_boxes_hit(pa - sp, p1 - sp, _ship_ix[j], _ship_iy[j], _ship_iz[j],
					_ship_bmin[j], _ship_bmax[j], _ship_box_off[j], _ship_box_cnt[j], _box_min, _box_max):
				best = j
	return best


## Lock-free local-space slab test against ship hull_bounds + flattened hull_boxes
## (precomputes 1/dir once for all boxes and inlines slab math with zero inner calls).
static func _local_boxes_hit(da: Vector3, db: Vector3, ix: Vector3, iy: Vector3, iz: Vector3,
		bmin: Vector3, bmax: Vector3, boff: int, bcnt: int, boxes_min: PackedVector3Array, boxes_max: PackedVector3Array) -> bool:
	var la := Vector3(ix.dot(da), iy.dot(da), iz.dot(da))
	var lb := Vector3(ix.dot(db), iy.dot(db), iz.dot(db))
	var seg := lb - la
	var seg_len2 := seg.length_squared()
	if seg_len2 < 1e-12:
		return false
	var seg_len := sqrt(seg_len2)
	var inv_len := 1.0 / seg_len
	var dx := seg.x * inv_len
	var dy := seg.y * inv_len
	var dz := seg.z * inv_len
	var has_x := absf(dx) >= 1e-9
	var has_y := absf(dy) >= 1e-9
	var has_z := absf(dz) >= 1e-9
	var inv_x := (1.0 / dx) if has_x else 0.0
	var inv_y := (1.0 / dy) if has_y else 0.0
	var inv_z := (1.0 / dz) if has_z else 0.0
	var ox := la.x
	var oy := la.y
	var oz := la.z
	# Union bounds slab reject.
	var tmin := 0.0
	var tmax := seg_len
	if not has_x:
		if ox < bmin.x or ox > bmax.x:
			return false
	else:
		var t1 := (bmin.x - ox) * inv_x
		var t2 := (bmax.x - ox) * inv_x
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	if not has_y:
		if oy < bmin.y or oy > bmax.y:
			return false
	else:
		var t1 := (bmin.y - oy) * inv_y
		var t2 := (bmax.y - oy) * inv_y
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	if not has_z:
		if oz < bmin.z or oz > bmax.z:
			return false
	else:
		var t1 := (bmin.z - oz) * inv_z
		var t2 := (bmax.z - oz) * inv_z
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	var end_b := boff + bcnt
	for bi in range(boff, end_b):
		var lo := boxes_min[bi]
		var hi := boxes_max[bi]
		var bt0 := 0.0
		var bt1 := seg_len
		if not has_x:
			if ox < lo.x or ox > hi.x:
				continue
		else:
			var t1 := (lo.x - ox) * inv_x
			var t2 := (hi.x - ox) * inv_x
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1:
				continue
		if not has_y:
			if oy < lo.y or oy > hi.y:
				continue
		else:
			var t1 := (lo.y - oy) * inv_y
			var t2 := (hi.y - oy) * inv_y
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1:
				continue
		if not has_z:
			if oz < lo.z or oz > hi.z:
				continue
		else:
			var t1 := (lo.z - oz) * inv_z
			var t2 := (hi.z - oz) * inv_z
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1:
				continue
		return true
	return false


## Takes the per-tick lock-free Packed*Array snapshot of ships and torpedoes.
func _snapshot(ships: Array, frags: Array[ShipFragment], frags_ver: int) -> void:
	var n := ships.size()
	var nb := n + frags.size()
	_n_ships = n
	_bodies.clear()
	_bodies.append_array(ships)
	_bodies.append_array(frags)
	if _ship_pos.size() != nb:
		_ship_pos.resize(nb)
		_ship_prev.resize(nb)
		_ship_rad.resize(nb)
		_ship_move.resize(nb)
		_ship_ix.resize(nb)
		_ship_iy.resize(nb)
		_ship_iz.resize(nb)
		_ship_bmin.resize(nb)
		_ship_bmax.resize(nb)
		_ship_box_off.resize(nb)
		_ship_box_cnt.resize(nb)
	_alive0.resize(0)
	_alive1.resize(0)
	if not _native_grid:
		_grid_head.fill(-1)
	_grid_count = 0
	var boxes_dirty := _cached_box_ver.size() != n
	if not boxes_dirty:
		for j in n:
			if (ships[j] as Ship)._boxes_ver != _cached_box_ver[j]:
				boxes_dirty = true
				break
	if boxes_dirty:
		_cached_box_ver.resize(n)
		var box_cnt := 0
		if _box_min.size() < n * 10:
			_box_min.resize(n * 10)
			_box_max.resize(n * 10)
		for j in n:
			var o: Ship = ships[j]
			_cached_box_ver[j] = o._boxes_ver
			_put_boxes(j, box_cnt, o.hull_boxes, o.hull_bounds)
			box_cnt += o.hull_boxes.size()
		_ship_box_end = box_cnt
	# Wreckage boxes after the ships' (fixed per piece: recopied when the set changes).
	if boxes_dirty or frags_ver != _cached_frag_ver:
		_cached_frag_ver = frags_ver
		var fbox := _ship_box_end
		for q in frags.size():
			var fr := frags[q]
			_put_boxes(n + q, fbox, fr.hull_boxes, fr.hull_bounds)
			fbox += fr.hull_boxes.size()
	if not _native_grid and _grid_ship.size() < nb * 16:
		_grid_ship.resize(nb * 16)
		_grid_next.resize(nb * 16)
	for j in n:
		var o: Ship = ships[j]
		var r := _put_body(j, o.sim_pos, o.prev_position, o.radius, o.sim_basis)
		if not o.alive or o.faction_id == 0:
			_alive0.append(j)
			if not _native_grid:
				_grid_add(0, j, o.sim_pos, r)
		if not o.alive or o.faction_id == 1:
			_alive1.append(j)
			if not _native_grid:
				_grid_add(1, j, o.sim_pos, r)
	# Wreckage stops either fleet's rounds.
	for q in frags.size():
		var fr := frags[q]
		if not fr.alive or fr.hull_boxes.is_empty():
			continue
		var j := n + q
		var r := _put_body(j, fr.position, fr.prev_position, fr.radius, fr.basis)
		_alive0.append(j)
		_alive1.append(j)
		if not _native_grid:
			_grid_add(0, j, fr.position, r)
			_grid_add(1, j, fr.position, r)
	if _native_grid and not _build_native_grid():
		# Retry this read-only snapshot once with the portable builder.
		_native_grid = false
		_snapshot(ships, frags, frags_ver)


# Native result concatenates the two fleets' heads, occupied body slots and
# their next links. Only the active prefix of each list is used by the scan.
func _build_native_grid() -> bool:
	var result: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"build_grid",
		GRID_BITS, INV_CELL, GRID_STEP, _ship_pos, _ship_rad, _ship_move, _alive0, _alive1)
	if not result is PackedInt32Array:
		return false
	var packed: PackedInt32Array = result
	var length := packed.size() - 2 * GRID_VOLUME
	if length < 0 or length % 2 != 0:
		return false
	_grid_count = length >> 1
	_grid_head = packed.slice(0, 2 * GRID_VOLUME)
	_grid_ship = packed.slice(2 * GRID_VOLUME, 2 * GRID_VOLUME + _grid_count)
	_grid_next = packed.slice(2 * GRID_VOLUME + _grid_count)
	return true


## Copies body j's hit boxes into _box_min/_box_max from `off`.
func _put_boxes(j: int, off: int, boxes: Array[AABB], bounds: AABB) -> void:
	_ship_bmin[j] = bounds.position
	_ship_bmax[j] = bounds.end
	_ship_box_off[j] = off
	_ship_box_cnt[j] = boxes.size()
	if off + boxes.size() > _box_min.size():
		var nsz := (off + boxes.size()) * 2
		_box_min.resize(nsz)
		_box_max.resize(nsz)
	for bi in boxes.size():
		var b: AABB = boxes[bi]
		_box_min[off + bi] = b.position
		_box_max[off + bi] = b.end


## Snapshots body j's motion this tick; returns the radius its grid cells
## must cover.
func _put_body(j: int, p: Vector3, pv: Vector3, radius: float, b: Basis) -> float:
	var move := (p - pv).length()
	_ship_pos[j] = p
	_ship_prev[j] = pv
	_ship_rad[j] = radius
	_ship_move[j] = move
	# Rows of the inverse basis (= columns of b) so row.dot(v) == b.inverse() * v.
	_ship_ix[j] = b.x
	_ship_iy[j] = b.y
	_ship_iz[j] = b.z
	return radius + move + GRID_STEP


## Lists body j in every cell of fleet f's grid within r of p.
func _grid_add(f: int, j: int, p: Vector3, r: float) -> void:
	var count := _grid_count
	var lx := floori((p.x - r) * INV_CELL)
	var ly := floori((p.y - r) * INV_CELL)
	var lz := floori((p.z - r) * INV_CELL)
	# A very large displacement only needs one visit to each wrapped cell.
	var hx := mini(lx + GRID_MASK, floori((p.x + r) * INV_CELL))
	var hy := mini(ly + GRID_MASK, floori((p.y + r) * INV_CELL))
	var hz := mini(lz + GRID_MASK, floori((p.z + r) * INV_CELL))
	var need := (hx - lx + 1) * (hy - ly + 1) * (hz - lz + 1)
	if count + need > _grid_ship.size():
		var capacity := (count + need) * 2
		_grid_ship.resize(capacity)
		_grid_next.resize(capacity)
	var base := f * GRID_VOLUME
	for x in range(lx, hx + 1):
		var row := base | ((x & GRID_MASK) << (2 * GRID_BITS))
		for y in range(ly, hy + 1):
			var column := row | ((y & GRID_MASK) << GRID_BITS)
			for z in range(lz, hz + 1):
				var cell := column | (z & GRID_MASK)
				_grid_ship[count] = j
				_grid_next[count] = _grid_head[cell]
				_grid_head[cell] = count
				count += 1
	_grid_count = count


func _snapshot_torps() -> void:
	_torps.clear()
	for slot in _th_used:
		_th_uid[slot] = -1
		_th_idx[slot] = -1
	_th_used.resize(0)
	var b_torps: Array = battle.torpedoes
	var tn_max := b_torps.size()
	# Every failed lookup needs an empty slot to terminate. Keep occupancy
	# at or below half even when a large fleet launches at the same time.
	if tn_max * 2 > _th_uid.size():
		var capacity := nearest_po2(tn_max * 2)
		_th_uid.resize(capacity)
		_th_uid.fill(-1)
		_th_idx.resize(capacity)
	var th_mask := _th_uid.size() - 1
	_torp_pos.resize(tn_max)
	_torp_prev.resize(tn_max)
	_torp_live.resize(tn_max)
	var tn := 0
	for t in b_torps:
		var tp: Torpedo = t
		if tp.alive:
			var tu := tp.uid
			var th := tu & th_mask
			while _th_uid[th] != -1:
				th = (th + 1) & th_mask
			_th_uid[th] = tu
			_th_idx[th] = tn
			_th_used.append(th)
			_torps.append(tp)
			_torp_pos[tn] = tp.sim_pos
			_torp_prev[tn] = tp.prev_position
			_torp_live[tn] = 1
			tn += 1
	_torp_pos.resize(tn)
	_torp_prev.resize(tn)
	_torp_live.resize(tn)


func count_pdc() -> int:
	var n := 0
	for k in kind:
		if k == KIND_PDC:
			n += 1
	return n
