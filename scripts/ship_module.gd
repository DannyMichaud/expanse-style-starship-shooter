class_name ShipModule
extends RefCounted
## An internal or external ship component with its own hit points.

const REPAIR_CAP := 0.4  # destroyed modules can be field-repaired up to this fraction
const RESTORE_FRAC := 0.15  # a destroyed module stays offline until repaired this far

var id: String
var type: String
var display_name: String
var aabb: AABB
var max_hp: float
var hp: float
var external: bool
var density: float
var explosive: bool
var destroyed_once := false
var offline := false  # destroyed and not yet restored by repair crews
var last_hit := -100.0


func _init(d: Dictionary) -> void:
	id = d.id
	type = d.type
	display_name = d.name
	aabb = AABB(d.center - d.size * 0.5, d.size)
	max_hp = d.hp
	hp = max_hp
	external = d.external
	density = d.density
	explosive = d.explosive


func frac() -> float:
	return hp / max_hp


func functional() -> bool:
	return hp > 0.0 and not offline


## Output fraction: damaged modules still work, but worse.
func efficiency() -> float:
	if not functional():
		return 0.0
	return 0.35 + 0.65 * frac()


func state() -> int:
	# 0 ok, 1 damaged, 2 heavily damaged, 3 destroyed
	if not functional():
		return 3
	var f := frac()
	if f > 0.75:
		return 0
	if f > 0.35:
		return 1
	return 2


## Returns true if this call destroyed the module.
func take_damage(amount: float) -> bool:
	if amount <= 0.0:
		return false
	if offline:
		# Already out of action: damage just sets the repair back.
		hp = maxf(0.0, hp - amount)
		return false
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		destroyed_once = true
		offline = true
		return true
	return false


## Adds repair progress. Returns true if this brought the module back online.
func repair(amount: float) -> bool:
	hp = minf(repair_limit(), hp + amount)
	if offline and hp >= max_hp * RESTORE_FRAC:
		offline = false
		return true
	return false


func repair_limit() -> float:
	if type == "magazine":
		return max_hp if not destroyed_once else 0.0
	return max_hp if not destroyed_once else max_hp * REPAIR_CAP
