class_name ShipModule
extends RefCounted
## An internal or external ship component with its own hit points. Ships have
## no hull pool: they fight on as long as their components and crew do.
##
## Damage control can bring a destroyed component back, but only partly, and
## some far more readily than others: RCS quads and PDCs are swapped or
## patched in minutes, a holed reactor or drive is nursed back to a fraction of
## its output, spent magazines are gone. Every further loss halves what repair
## can recover, and a component shot to pieces well past destruction (overkill)
## is wrecked beyond repair.

const RESTORE_FRAC := 0.15  # a destroyed module stays offline until repaired this far
const WRECK_OVERKILL := 1.0  # damage past zero, in max hp, that wrecks a module for good
## type -> mm-equivalent of shielding inside the hull around the component
## (reactor containment and radiation shielding, armored magazines, the
## armored core around the CIC): a round with less penetration left when it
## gets there only scars it. Railgun slugs go straight through.
const SHIELDING := {"reactor": 150.0, "magazine": 60.0, "cic": 40.0}
const SHIELDED_DAMAGE := 0.15  # fraction of a stopped round's damage that still lands
## type -> [repair speed, fraction of max hp repair can restore after a loss]
const REPAIR := {
	"reactor": [0.6, 0.5], "drive": [0.6, 0.5], "rcs": [1.5, 0.8], "cic": [0.8, 0.6],
	"sensors": [1.0, 0.6], "railgun": [0.5, 0.4], "pdc": [1.4, 0.7], "magazine": [0.8, 0.0],
	"compartment": [1.0, 1.0],
}

var id: String
var type: String
var display_name: String
var aabb: AABB
var max_hp: float
var hp: float
var external: bool
var density: float
var shielding: float
var explosive: bool
var losses := 0          # times destroyed
var overkill := 0.0      # damage taken past zero hp since the last loss
var wrecked := false     # beyond repair
var offline := false     # destroyed and not yet restored by repair crews
var detached := false    # on a section torn away from the ship: gone for good
var last_hit := -100.0
var _hole_factor := 1.0
var _is_wpn := false
var _rep_pri := -1.0
var _rep_dest := Vector3.INF
var _rep_lbl := ""
var _rep_geo_ver := -1


func _init(d: Dictionary) -> void:
	id = d.id
	type = d.type
	display_name = d.name
	aabb = AABB(d.center - d.size * 0.5, d.size)
	_hole_factor = clampf(12.0 / maxf(aabb.size.length(), 1e-4), 0.25, 1.0)
	_is_wpn = (type == "pdc" or type == "railgun")
	max_hp = d.hp
	hp = max_hp
	external = d.external
	density = d.density
	shielding = SHIELDING.get(type, 0.0)
	explosive = d.explosive


func frac() -> float:
	return hp / max_hp


func functional() -> bool:
	return hp > 0.0 and not offline and not detached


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
		# Already out of action: damage sets the repair back, and enough of it
		# leaves nothing to repair.
		overkill += maxf(0.0, amount - hp)
		hp = maxf(0.0, hp - amount)
		wrecked = wrecked or overkill >= max_hp * WRECK_OVERKILL
		return false
	overkill = maxf(0.0, amount - hp)
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		losses += 1
		offline = true
		wrecked = overkill >= max_hp * WRECK_OVERKILL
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
	if wrecked or detached:
		return 0.0
	if losses == 0:
		return max_hp
	return max_hp * float(REPAIR.get(type, REPAIR.compartment)[1]) / float(1 << (losses - 1))


## Relative speed of field repairs on this kind of component.
func repair_speed() -> float:
	return float(REPAIR.get(type, REPAIR.compartment)[0])


## Working, or repair crews can bring it back online.
func recoverable() -> bool:
	return functional() or repair_limit() >= max_hp * RESTORE_FRAC
