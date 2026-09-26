class_name CrewMember
extends RefCounted
## A named crew member at a station. Can be wounded, knocked unconscious by
## sustained high g, or killed.

const INCAP_HP := 35.0
const BLACKOUT_STRESS := 8.0
const WAKE_STRESS := 2.5
const INJURY_STRESS := 14.0

var name: String
var base_role: String
var role: String        # station currently manned ("" = none / helping)
var pos: Vector3        # ship-local
var home_pos: Vector3
var hp := 100.0
var g_stress := 0.0
var unconscious := false
var toxicity := 0.0
var g_tolerance := 4.0
var last_hit := -100.0


func _init(p_name: String, p_role: String, p_pos: Vector3) -> void:
	name = p_name
	base_role = p_role
	role = p_role
	pos = p_pos
	home_pos = p_pos
	g_tolerance = randf_range(3.6, 4.4)


func dead() -> bool:
	return hp <= 0.0


func capable() -> bool:
	return hp > INCAP_HP and not unconscious


func status_text() -> String:
	if hp <= 0.0:
		return "KIA"
	if hp <= INCAP_HP:
		return "CRITICAL"
	if unconscious:
		return "BLACKOUT"
	if hp < 75.0:
		return "WOUNDED"
	return "OK"


func title() -> String:
	return "%s %s" % [ShipDefs.ROLE_RANK.get(base_role, ""), name]


## Returns a status-change string or "".
func wound(amount: float) -> String:
	if hp <= 0.0 or amount <= 0.0:
		return ""
	var was_capable := hp > INCAP_HP
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		return "killed"
	if was_capable and hp <= INCAP_HP:
		return "incapacitated"
	return "wounded"


## g-load effects. Returns an event string or "".
func update_g(g: float, juiced: bool, dt: float) -> String:
	if hp <= 0.0:
		return ""
	# Juice raises tolerance, but prolonged use builds toxicity that erodes it.
	var tol := g_tolerance + ((6.0 - toxicity * 3.0) if juiced else 0.0)
	var ev := ""
	if g > tol:
		g_stress += (g - tol) * dt * (0.45 if juiced else 0.6)
	else:
		g_stress = maxf(0.0, g_stress - dt * (0.9 + (tol - g) * 0.15))
	if not unconscious and g_stress > BLACKOUT_STRESS:
		unconscious = true
		ev = "blackout"
	elif unconscious and g_stress < WAKE_STRESS and hp > INCAP_HP:
		unconscious = false
		ev = "wake"
	if g_stress > INJURY_STRESS:
		var r := wound((g_stress - INJURY_STRESS) * dt * 6.0)
		if r == "killed" or r == "incapacitated":
			ev = "g_" + r
	if juiced:
		toxicity = minf(1.0, toxicity + dt * 0.0015)
		# Long-term juice use hurts, but is not by itself lethal.
		if toxicity > 0.7 and hp > 55.0:
			hp -= dt * 0.25
	else:
		toxicity = maxf(0.0, toxicity - dt * 0.004)
	return ev
