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
const _EMPTY: Array = []

var live: Array = [[], []]       # per faction: ships still in the fight (not is_out)
var seen: Array = [[], []]       # per faction: its live ships the other side can see
var alive: Array = [[], []]      # per faction: ships not destroyed (derelicts included)
var live_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var seen_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var rail_ships: Array = [[], []] # per faction: seen ships with >=1 operational railgun
var rail_pos: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var rail_muzzle: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]

var max_radius := 0.0            # largest hull radius among alive ships
var max_speed := 0.0             # fastest alive ship (m/s)
var _cells: Dictionary = {}      # int packed cell key -> Array of alive ships in that cell
var _cell_pool: Array[Array] = []
var _cell_used := 0


static func cell_of(p: Vector3, size: float) -> Vector3i:
	var inv := 1.0 / size
	return Vector3i(floori(p.x * inv), floori(p.y * inv), floori(p.z * inv))


static func _cell_key(cx: int, cy: int, cz: int) -> int:
	return ((cx + CELL_BIAS) << 40) | ((cy + CELL_BIAS) << 20) | (cz + CELL_BIAS)


func rebuild(ships: Array, now: float) -> void:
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

	for s in ships:
		var o: Ship = s
		if not o.alive:
			continue
		var f := o.faction_id
		alive[f].append(o)
		if not o.derelict:
			live[f].append(o)
		if o.radius > max_radius:
			max_radius = o.radius
		var v2 := o.velocity.length_squared()
		if v2 > max_speed2:
			max_speed2 = v2
		var p := o.position
		var key := _cell_key(floori(p.x * INV_CELL), floori(p.y * INV_CELL), floori(p.z * INV_CELL))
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
	max_speed = sqrt(max_speed2)

	# Build packed live positions first so stealth visibility checks avoid Ship property reads.
	for f in 2:
		var lf: Array = live[f]
		var ln := lf.size()
		var lp: PackedVector3Array = live_pos[f]
		lp.resize(ln)
		for i in ln:
			lp[i] = (lf[i] as Ship).position

	for f in 2:
		var lf: Array = live[f]
		var sf: Array = seen[f]
		var rf: Array = rail_ships[f]
		var enemy_lp: PackedVector3Array = live_pos[1 - f]
		var sp: PackedVector3Array = seen_pos[f]
		var rp: PackedVector3Array = rail_pos[f]
		var rm: PackedFloat32Array = rail_muzzle[f]
		var ln := lf.size()
		sp.resize(ln)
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


## Alive ships whose position may lie within `r` of `p` (a superset: every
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


## Zero-allocation collision-avoidance velocity nudge for `ship`.
func avoidance_push(ship: Ship) -> Vector3:
	var pos := ship.position
	var vel := ship.velocity
	var sr := ship.radius
	var r := sr + max_radius + 450.0
	var lx := floori((pos.x - r) * INV_CELL)
	var ly := floori((pos.y - r) * INV_CELL)
	var lz := floori((pos.z - r) * INV_CELL)
	var hx := floori((pos.x + r) * INV_CELL)
	var hy := floori((pos.y + r) * INV_CELL)
	var hz := floori((pos.z + r) * INV_CELL)
	var push := Vector3.ZERO
	if lx == hx and ly == hy and lz == hz:
		var one: Variant = _cells.get(_cell_key(lx, ly, lz))
		if one != null:
			for s in (one as Array):
				var o: Ship = s
				if o == ship:
					continue
				var rel := pos - o.position
				var min_d := sr + o.radius + 420.0
				var d2 := rel.length_squared()
				if d2 < min_d * min_d and d2 > 0.01:
					var d := sqrt(d2)
					var n := rel / d
					var closing := -(vel - o.velocity).dot(n)
					push += n * ((min_d - d) * 0.14 + maxf(closing, 0.0) * 1.15)
		return push
	for x in range(lx, hx + 1):
		var kx := (x + CELL_BIAS) << 40
		for y in range(ly, hy + 1):
			var kxy := kx | ((y + CELL_BIAS) << 20)
			for z in range(lz, hz + 1):
				var list: Variant = _cells.get(kxy | (z + CELL_BIAS))
				if list == null:
					continue
				for s in (list as Array):
					var o: Ship = s
					if o == ship:
						continue
					var rel := pos - o.position
					var min_d := sr + o.radius + 420.0
					var d2 := rel.length_squared()
					if d2 < min_d * min_d and d2 > 0.01:
						var d := sqrt(d2)
						var n := rel / d
						var closing := -(vel - o.velocity).dot(n)
						push += n * ((min_d - d) * 0.14 + maxf(closing, 0.0) * 1.15)
	return push
