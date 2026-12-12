class_name ShipIndex
extends RefCounted
## Per-tick snapshot of the fleets for the AI's many "which ships are near /
## hostile" questions, so they don't each walk the whole ship list (quadratic
## in fleet size). Rebuilt by Battle at the start of every physics tick; ships
## move little within a tick, and callers still apply their exact tests to
## what the index returns.

const CELL := 2000.0
const INV_CELL := 1.0 / CELL
const CELL_BIAS := 524288        # supports +/- 1,000,000 km with 20 bits per axis
const HASH_SIZE := 1024          # lock-free flat spatial hash slots (power of 2)
const _EMPTY: Array = []

var live: Array = [[], []]       # per faction: ships still in the fight (not is_out)
var seen: Array = [[], []]       # per faction: its live ships the other side can see
var alive: Array = [[], []]      # per faction: ships not destroyed (derelicts included)
var live_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var seen_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var seen_vel: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var seen_rad: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var alive_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var alive_rad: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var rail_ships: Array = [[], []] # per faction: seen ships with >=1 operational railgun
var rail_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var rail_muzzle: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]

# Preserve the original order within each side of the motion snapshot.
# The AI uses the original packed buffers and only needs these indices.
var motion_dir := PackedVector3Array()
var motion_ids: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]

var max_radius := 0.0            # largest hull radius, including wrecks
var max_speed := 0.0             # fastest hull (m/s)
var _cells: Dictionary = {}      # int packed cell key -> Array of hulls in that cell (main-thread queries)
var _cell_pool: Array[Array] = []
var _cell_used := 0
# Lock-free flat Packed*Array mirror of alive ships, wreckage & cells for zero-contention parallel avoidance_push().
var _all_cnt := 0
var _avoid_rad := 0.0            # largest radius in the mirror (ships and wreckage)
var _hash_mask := HASH_SIZE - 1
var _h_key := PackedInt64Array()
var _h_head := PackedInt32Array()
var _h_next := PackedInt32Array()
var _all_pos := PackedVector3Array()
var _all_vel := PackedVector3Array()
var _all_rad := PackedFloat32Array()
var _all_id := PackedInt64Array()


func _init() -> void:
	_h_key.resize(HASH_SIZE); _h_key.fill(-1)
	_h_head.resize(HASH_SIZE); _h_head.fill(-1)


func _cell_hash(cx: int, cy: int, cz: int) -> int:
	return ((cx * 73856093) ^ (cy * 19349663) ^ (cz * 83492791)) & _hash_mask


static func cell_of(p: Vector3, size: float) -> Vector3i:
	var inv := 1.0 / size
	return Vector3i(floori(p.x * inv), floori(p.y * inv), floori(p.z * inv))


static func _cell_key(cx: int, cy: int, cz: int) -> int:
	return ((cx + CELL_BIAS) << 40) | ((cy + CELL_BIAS) << 20) | (cz + CELL_BIAS)


## `wreck`: pieces torn off ships (Effects.fragments), mirrored for
## avoidance_push() only, so the AI steers around them too.
func rebuild(ships: Array, now: float, wreck: Array[ShipFragment] = []) -> void:
	live[0].clear()
	live[1].clear()
	seen[0].clear()
	seen[1].clear()
	alive[0].clear()
	alive[1].clear()
	rail_ships[0].clear()
	rail_ships[1].clear()
	max_radius = 0.0
	var max_speed2 := 0.0
	_cells.clear()
	for i in _cell_used:
		_cell_pool[i].clear()
	_cell_used = 0
	var total_n := ships.size() + wreck.size()
	# Reserve a spare slot even if every piece lands in a distinct cell.
	# Clear both packed arrays in bulk instead of maintaining a touched list.
	if total_n * 2 > _h_key.size():
		var capacity := nearest_po2(total_n * 2)
		_h_key.resize(capacity)
		_h_head.resize(capacity)
		_hash_mask = capacity - 1
	_h_key.fill(-1)
	_h_head.fill(-1)
	if _all_pos.size() < total_n:
		_h_next.resize(total_n)
		_all_pos.resize(total_n)
		_all_vel.resize(total_n)
		_all_rad.resize(total_n)
		_all_id.resize(total_n)
	_all_cnt = 0

	for s in ships:
		var o: Ship = s
		var p := o.position
		var b := o.global_basis
		o.sim_pos = p
		o.sim_basis = b
		o.sim_inv_basis = b.transposed()
		# Wrecks stay in the collision and avoidance grids only.
		if o.alive:
			var f := o.faction_id
			alive[f].append(o)
			if not o.derelict:
				live[f].append(o)
		var radius := o.radius
		var velocity := o.velocity
		max_radius = maxf(max_radius, radius)
		max_speed2 = maxf(max_speed2, velocity.length_squared())
		_mirror(p, velocity, radius, o.get_instance_id(), o)
	max_speed = sqrt(max_speed2)
	_avoid_rad = max_radius
	for fr in wreck:
		if fr.alive and not fr.hull_boxes.is_empty():
			# A piece still overlapping the ship it tore from carries that
			# ship's id: avoidance_push() skips it for that ship alone.
			_mirror(fr.position, fr.velocity, fr.radius, fr.parent.get_instance_id() if fr.parent != null else 0)
			_avoid_rad = maxf(_avoid_rad, fr.radius)

	# Build packed alive_pos/alive_rad & live_pos so workers avoid shared Array/Object reads.
	for f in 2:
		var af: Array = alive[f]
		var an := af.size()
		var ap: PackedVector3Array = alive_pos[f]
		var ar: PackedFloat32Array = alive_rad[f]
		ap.resize(an)
		ar.resize(an)
		for i in an:
			var ao: Ship = af[i]
			ap[i] = ao.sim_pos
			ar[i] = ao.radius
		var lf: Array = live[f]
		var ln := lf.size()
		var lp: PackedVector3Array = live_pos[f]
		lp.resize(ln)
		for i in ln:
			lp[i] = (lf[i] as Ship).sim_pos

	for f in 2:
		var lf: Array = live[f]
		var sf: Array = seen[f]
		var rf: Array = rail_ships[f]
		var enemy_lp: PackedVector3Array = live_pos[1 - f]
		var sp: PackedVector3Array = seen_pos[f]
		var sv: PackedVector3Array = seen_vel[f]
		var sr: PackedFloat32Array = seen_rad[f]
		var rp: PackedVector3Array = rail_pos[f]
		var rm: PackedFloat32Array = rail_muzzle[f]
		var ln := lf.size()
		sp.resize(ln)
		sv.resize(ln)
		sr.resize(ln)
		rp.resize(ln)
		rm.resize(ln)
		var sn := 0
		var rn := 0
		for i in ln:
			var o: Ship = lf[i]
			var op := o.sim_pos
			o.hidden = o.stealth_range > 0.0 and now >= o.revealed_until and not _enemy_near_pos(op, o.stealth_range, enemy_lp)
			if not o.hidden:
				sf.append(o)
				sp[sn] = op
				sv[sn] = o.velocity
				sr[sn] = o.radius
				sn += 1
				if not o.railguns.is_empty():
					# The maximum is known at construction unless that
					# particular component has been disabled since then.
					var top := o.ai.fastest_mount if o.ai != null else null
					var mz := 0.0
					if top != null and top.module.functional():
						mz = maxf(top.muzzle_speed, 9500.0)
					else:
						for r in o.railguns:
							if r.module.functional():
								mz = maxf(mz, maxf(r.muzzle_speed, 9500.0))
					if mz > 0.0:
						rf.append(o)
						rp[rn] = op
						rm[rn] = mz
						rn += 1
		sp.resize(sn)
		sv.resize(sn)
		sr.resize(sn)
		rp.resize(rn)
		rm.resize(rn)

	# Rebuild before the parallel pass. A stand-alone index without a
	# battle still supports all ordinary spatial queries.
	var first: Ship = ships[0] if not ships.is_empty() else null
	if first != null and first.battle != null and first.battle.projectiles != null:
		_pack_motions(first.battle.projectiles)
	else:
		motion_dir.clear()


func _pack_motions(pm: ProjectileManager) -> void:
	var vel := pm.rail_vel
	var fac := pm.rail_fac
	motion_dir.resize(vel.size())
	var team_0 := motion_ids[0]
	var team_1 := motion_ids[1]
	team_0.clear()
	team_1.clear()
	for k in vel.size():
		var v := vel[k]
		motion_dir[k] = v / maxf(v.length(), 1.0)
		if fac[k] != 0:
			team_0.append(k)
		if fac[k] != 1:
			team_1.append(k)


## Whether an enemy still in the fight is within `stealth_range` of `pos`.
static func _enemy_near_pos(pos: Vector3, stealth_range: float, enemy_positions: PackedVector3Array) -> bool:
	var r2 := stealth_range * stealth_range
	for i in enemy_positions.size():
		if enemy_positions[i].distance_squared_to(pos) < r2:
			return true
	return false


## Enemies of a faction still in the fight that it can see.
func enemies_of(faction_id: int) -> Array:
	return seen[1 - faction_id]


## Whether any visible enemy still in the fight (only railgun-armed ones if
## `railgun_armed`) is within `r` of `p`.
func enemy_within(faction_id: int, p: Vector3, r: float, railgun_armed := false) -> bool:
	var r2 := r * r
	var pts: PackedVector3Array = rail_pos[1 - faction_id] if railgun_armed else seen_pos[1 - faction_id]
	for i in pts.size():
		if pts[i].distance_squared_to(p) < r2:
			return true
	return false


## Hulls (including wrecks) whose position may lie within `r` of `p` (a superset: every
## ship in a grid cell the sphere touches). Callers do the exact test.
func near(p: Vector3, r: float) -> Array:
	var lx := floori((p.x - r) * INV_CELL)
	var ly := floori((p.y - r) * INV_CELL)
	var lz := floori((p.z - r) * INV_CELL)
	var hx := floori((p.x + r) * INV_CELL)
	var hy := floori((p.y + r) * INV_CELL)
	var hz := floori((p.z + r) * INV_CELL)
	if lx == hx and ly == hy and lz == hz:
		var one: Variant = _cells.get(_cell_key(lx, ly, lz))
		return one as Array if one != null else _EMPTY
	var out: Array = []
	for x in range(lx, hx + 1):
		var kx := (x + CELL_BIAS) << 40
		for y in range(ly, hy + 1):
			var kxy := kx | ((y + CELL_BIAS) << 20)
			for z in range(lz, hz + 1):
				var list: Variant = _cells.get(kxy | (z + CELL_BIAS))
				if list != null:
					out.append_array(list as Array)
	return out


## Zero-allocation version of near(): clears `out` and appends ships in all
## cells touched by the sphere `(p, r)`. Returns true if at least one ship was found.
func query_near(p: Vector3, r: float, out: Array) -> bool:
	var lx := floori((p.x - r) * INV_CELL)
	var ly := floori((p.y - r) * INV_CELL)
	var lz := floori((p.z - r) * INV_CELL)
	var hx := floori((p.x + r) * INV_CELL)
	var hy := floori((p.y + r) * INV_CELL)
	var hz := floori((p.z + r) * INV_CELL)
	if lx == hx and ly == hy and lz == hz:
		var one: Variant = _cells.get(_cell_key(lx, ly, lz))
		if one == null:
			return false
		out.clear()
		out.append_array(one as Array)
		return true
	var found := false
	for x in range(lx, hx + 1):
		var kx := (x + CELL_BIAS) << 40
		for y in range(ly, hy + 1):
			var kxy := kx | ((y + CELL_BIAS) << 20)
			for z in range(lz, hz + 1):
				var list: Variant = _cells.get(kxy | (z + CELL_BIAS))
				if list != null:
					if not found:
						out.clear()
						found = true
					out.append_array(list as Array)
	return found


## Adds a body (ship or wreckage) to the flat hash avoidance_push() reads.
func _mirror(p: Vector3, v: Vector3, r: float, id: int, hull: Ship = null) -> void:
	var cx := floori(p.x * INV_CELL)
	var cy := floori(p.y * INV_CELL)
	var cz := floori(p.z * INV_CELL)
	var key := _cell_key(cx, cy, cz)
	var ai := _all_cnt
	_all_cnt += 1
	_all_pos[ai] = p
	_all_vel[ai] = v
	_all_rad[ai] = r
	_all_id[ai] = id
	var h := _cell_hash(cx, cy, cz)
	while _h_key[h] != -1 and _h_key[h] != key:
		h = (h + 1) & _hash_mask
	if _h_key[h] == -1:
		_h_key[h] = key
	_h_next[ai] = _h_head[h]
	_h_head[h] = ai
	# Public queries return only hulls, in insertion order. Wreckage
	# shares the same coordinate calculation and the avoidance grid.
	if hull != null:
		var bucket: Array
		if _h_next[ai] < 0:
			if _cell_used < _cell_pool.size():
				bucket = _cell_pool[_cell_used]
			else:
				bucket = []
				_cell_pool.append(bucket)
			_cell_used += 1
			_cells[key] = bucket
		else:
			bucket = _cells[key]
		bucket.append(hull)


## Zero-allocation, lock-free collision-avoidance velocity nudge for `ship` (100% Packed*Array).
func avoidance_push(ship: Ship) -> Vector3:
	var pos := ship.sim_pos
	var vel := ship.velocity
	var sr := ship.radius
	var sid := ship.get_instance_id()
	var r := sr + _avoid_rad + 450.0
	var lx := floori((pos.x - r) * INV_CELL)
	var ly := floori((pos.y - r) * INV_CELL)
	var lz := floori((pos.z - r) * INV_CELL)
	var hx := floori((pos.x + r) * INV_CELL)
	var hy := floori((pos.y + r) * INV_CELL)
	var hz := floori((pos.z + r) * INV_CELL)
	var push := Vector3.ZERO
	var h_key := _h_key
	var h_head := _h_head
	var h_next := _h_next
	var all_pos := _all_pos
	var all_vel := _all_vel
	var all_rad := _all_rad
	var all_id := _all_id
	for x in range(lx, hx + 1):
		var kx := (x + CELL_BIAS) << 40
		var hx_c := x * 73856093
		for y in range(ly, hy + 1):
			var kxy := kx | ((y + CELL_BIAS) << 20)
			var hxy := hx_c ^ (y * 19349663)
			for z in range(lz, hz + 1):
				var ckey := kxy | (z + CELL_BIAS)
				var h := (hxy ^ (z * 83492791)) & _hash_mask
				while h_key[h] != -1 and h_key[h] != ckey:
					h = (h + 1) & _hash_mask
				if h_key[h] != ckey:
					continue
				var ai := h_head[h]
				while ai >= 0:
					if all_id[ai] != sid:
						var rel := pos - all_pos[ai]
						var min_d := sr + all_rad[ai] + 420.0
						var d2 := rel.length_squared()
						if d2 < min_d * min_d and d2 > 0.01:
							var d := sqrt(d2)
							var n := rel / d
							var closing := -(vel - all_vel[ai]).dot(n)
							push += n * ((min_d - d) * 0.14 + maxf(closing, 0.0) * 1.15)
					ai = h_next[ai]
	return push
