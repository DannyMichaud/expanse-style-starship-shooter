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
const HASH_MASK := HASH_SIZE - 1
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

var max_radius := 0.0            # largest hull radius, including wrecks
var max_speed := 0.0             # fastest hull (m/s)
var _cells: Dictionary = {}      # int packed cell key -> Array of hulls in that cell (main-thread queries)
var _cell_pool: Array[Array] = []
var _cell_used := 0
# Lock-free flat Packed*Array mirror of alive ships, wreckage & cells for zero-contention parallel avoidance_push().
var _all_cnt := 0
var _avoid_rad := 0.0            # largest radius in the mirror (ships and wreckage)
var _h_key := PackedInt64Array()
var _h_head := PackedInt32Array()
var _h_used := PackedInt32Array()
var _h_idx := PackedInt32Array()
var _h_next := PackedInt32Array()
var _all_pos := PackedVector3Array()
var _all_vel := PackedVector3Array()
var _all_rad := PackedFloat32Array()
var _all_id := PackedInt64Array()


func _init() -> void:
	_h_key.resize(HASH_SIZE); _h_key.fill(-1)
	_h_head.resize(HASH_SIZE); _h_head.fill(-1)


static func _cell_hash(cx: int, cy: int, cz: int) -> int:
	return ((cx * 73856093) ^ (cy * 19349663) ^ (cz * 83492791)) & HASH_MASK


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
	for slot in _h_used:
		_h_key[slot] = -1
		_h_head[slot] = -1
	_h_used.resize(0)
	_h_idx.resize(0)
	_h_next.resize(0)
	var total_n := ships.size() + wreck.size()
	if _all_pos.size() < total_n:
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
		if o.radius > max_radius:
			max_radius = o.radius
		var v2 := o.velocity.length_squared()
		if v2 > max_speed2:
			max_speed2 = v2
		var cx := floori(p.x * INV_CELL)
		var cy := floori(p.y * INV_CELL)
		var cz := floori(p.z * INV_CELL)
		var key := _cell_key(cx, cy, cz)
		var list: Variant = _cells.get(key)
		if list != null:
			(list as Array).append(o)
		else:
			var bucket: Array
			if _cell_used < _cell_pool.size():
				bucket = _cell_pool[_cell_used]
			else:
				bucket = []
				_cell_pool.append(bucket)
			_cell_used += 1
			bucket.append(o)
			_cells[key] = bucket
		_mirror(p, o.velocity, o.radius, o.get_instance_id())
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
			var op := live_pos[f][i]
			o.hidden = o.stealth_range > 0.0 and now >= o.revealed_until and not _enemy_near_pos(op, o.stealth_range, enemy_lp)
			if not o.hidden:
				sf.append(o)
				sp[sn] = op
				sv[sn] = o.velocity
				sr[sn] = o.radius
				sn += 1
				if not o.railguns.is_empty():
					var has_op := false
					var mz := 9500.0
					for r in o.railguns:
						if r.operational():
							has_op = true
							if r.muzzle_speed > mz:
								mz = r.muzzle_speed
					if has_op:
						rf.append(o)
						rp[rn] = op
						rm[rn] = mz
						rn += 1
		sp.resize(sn)
		sv.resize(sn)
		sr.resize(sn)
		rp.resize(rn)
		rm.resize(rn)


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
func _mirror(p: Vector3, v: Vector3, r: float, id: int) -> void:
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
		h = (h + 1) & HASH_MASK
	if _h_key[h] == -1:
		_h_key[h] = key
		_h_used.append(h)
	var ei := _h_idx.size()
	_h_idx.append(ai)
	_h_next.append(_h_head[h])
	_h_head[h] = ei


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
	var h_idx := _h_idx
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
				var h := (hxy ^ (z * 83492791)) & HASH_MASK
				while h_key[h] != -1 and h_key[h] != ckey:
					h = (h + 1) & HASH_MASK
				if h_key[h] != ckey:
					continue
				var e := h_head[h]
				while e >= 0:
					var ai := h_idx[e]
					if all_id[ai] != sid:
						var rel := pos - all_pos[ai]
						var min_d := sr + all_rad[ai] + 420.0
						var d2 := rel.length_squared()
						if d2 < min_d * min_d and d2 > 0.01:
							var d := sqrt(d2)
							var n := rel / d
							var closing := -(vel - all_vel[ai]).dot(n)
							push += n * ((min_d - d) * 0.14 + maxf(closing, 0.0) * 1.15)
					e = h_next[e]
	return push
