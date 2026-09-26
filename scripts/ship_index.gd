class_name ShipIndex
extends RefCounted
## Per-tick snapshot of the fleets for the AI's many "which ships are near /
## hostile" questions, so they don't each walk the whole ship list (quadratic
## in fleet size). Rebuilt by Battle at the start of every physics tick; ships
## move little within a tick, and callers still apply their exact tests to
## what the index returns.

const CELL := 2000.0

var live: Array = [[], []]      # per faction: ships still in the fight (not is_out)
var alive: Array = [[], []]     # per faction: ships not destroyed (derelicts included)
var max_radius := 0.0           # largest hull radius among alive ships
var max_speed := 0.0            # fastest alive ship (m/s)
var _cells: Dictionary = {}     # Vector3i -> Array of alive ships whose position is in that cell


static func cell_of(p: Vector3, size: float) -> Vector3i:
	return Vector3i(floori(p.x / size), floori(p.y / size), floori(p.z / size))


func rebuild(ships: Array) -> void:
	live = [[], []]
	alive = [[], []]
	max_radius = 0.0
	max_speed = 0.0
	_cells.clear()
	for s in ships:
		var o: Ship = s
		if not o.alive:
			continue
		alive[o.faction_id].append(o)
		if not o.is_out():
			live[o.faction_id].append(o)
		max_radius = maxf(max_radius, o.radius)
		max_speed = maxf(max_speed, o.velocity.length())
		var c := cell_of(o.position, CELL)
		if _cells.has(c):
			_cells[c].append(o)
		else:
			_cells[c] = [o]


func enemies_of(faction_id: int) -> Array:
	return live[1 - faction_id]


## Whether any enemy still in the fight (only railgun-armed ones if
## `railgun_armed`) is within `r` of `p`.
func enemy_within(faction_id: int, p: Vector3, r: float, railgun_armed := false) -> bool:
	var r2 := r * r
	for o: Ship in live[1 - faction_id]:
		if o.position.distance_squared_to(p) < r2 and not (railgun_armed and o.railguns.is_empty()):
			return true
	return false


## Alive ships whose position may lie within `r` of `p` (a superset: every
## ship in a grid cell the sphere touches). Callers do the exact test.
func near(p: Vector3, r: float) -> Array:
	var ext := Vector3(r, r, r)
	var lo := cell_of(p - ext, CELL)
	var hi := cell_of(p + ext, CELL)
	if lo == hi:
		return _cells.get(lo, [])
	var out: Array = []
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var list: Array = _cells.get(Vector3i(x, y, z), [])
				if not list.is_empty():
					out.append_array(list)
	return out
