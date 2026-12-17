class_name CrewMember
extends RefCounted
## A named crew member with Expanse physiology, crash-couch state, juice
## pharmacology, vac-suit integrity, bleeding wounds, fatigue, morale, and
## physical deck position.

const INCAP_HP := 35.0
const BLACKOUT_STRESS := 8.0
const WAKE_STRESS := 2.5
const INJURY_STRESS := 14.0

const UNBUCKLED_TOL := 1.8      # effective g-tolerance when unbuckled on deck
const PIN_G := 3.0              # above this g-load, unbuckled crew are pinned
const IMPACT_TRAUMA_G := 5.5    # above this g-load, unbuckled crew take impact trauma
const JUICE_RAMP_RATE := 0.5    # ~2.0 s to reach full bloodstream concentration
const JUICE_DECAY_RATE := 0.16  # ~6.25 s to clear after cutoff
const HYPOXIA_WARN := 0.72      # O2 fraction below which hypoxia symptoms appear
const HYPOXIA_UNCONSCIOUS := 0.25
const BLEED_THRESHOLD := 0.05

var name: String
var slot := -1                   # stable manifest index, including after a section tears away
var base_role: String
var role: String                # station currently manned ("" = none / damage control)
var pos: Vector3                # ship-local current physical position
var home_pos: Vector3           # ship-local home station / crash couch
var dest_pos: Vector3           # ship-local movement target
var route: Array[Vector3] = []
var route_goal := Vector3.INF
var hp := 100.0
var g_stress := 0.0
var unconscious := false
var toxicity := 0.0             # 0..1 cumulative juice toxicity
var g_tolerance := 4.0          # baseline buckled g-tolerance
var last_hit := -100.0

# --- Expanse physiology, traits & state
var origin := "Earther"         # "Earther", "Martian", "Belter"
var zero_g_agility := 1.0       # zero-g transit & repair speed factor
var juice_discipline := 1.0     # juice tolerance / toxicity resistance
var skill := 1.0                # 0.85..1.18 individual competence
var fatigue := 0.0              # 0..1 exhaustion from sustained high-g & juice crash
var morale := 1.0               # 0..1 combat steadiness

var buckled := true             # strapped into gimbaled crash couch
var pinned := false             # unbuckled and pinned in place by >3g thrust
var juice_level := 0.0          # 0..1 active bloodstream concentration

var bleeding := 0.0             # HP/s active bleed rate (0 = none)
var stabilized := true          # false while actively bleeding
var injury_kind := ""           # "", "concussion", "bleeding", "fracture", "hypoxia", "g_stroke"
var triage_progress := 0.0      # 0..1 medical stabilization progress

var suit_integrity := 1.0       # 0..1 combat vac-suit seal (< 0.99 = punctured)
var oxygen := 1.0               # 0..1 suit / blood oxygen reserve
var in_vacuum := false          # current compartment pressure < 0.4 atm
var suit_patch_progress := 0.0  # 0..1 suit-seal repair progress

var task := "station"           # "station", "transit", "repair", "brace_joint", "seal", "triage", "patch_suit", "brace", "kia"
var task_label := ""            # human-readable current activity
var section_idx := 0            # current structural section index


func _init(p_name: String, p_role: String, p_pos: Vector3, p_faction := "") -> void:
	name = p_name
	base_role = p_role
	role = p_role
	pos = p_pos
	home_pos = p_pos
	dest_pos = p_pos
	task = "station"
	task_label = station_label_for(p_role)
	_init_physiology(p_faction)


func _init_physiology(p_faction: String) -> void:
	var r := randf()
	var is_tech := base_role == "engineer" or base_role == "crew"
	if p_faction == ShipDefs.FACTION_MCRN:
		var belter_p := 0.12 if is_tech else 0.05
		if r < belter_p:
			origin = "Belter"
		elif r < belter_p + 0.14:
			origin = "Earther"
		else:
			origin = "Martian"
	elif p_faction == ShipDefs.FACTION_UNN:
		var belter_p := 0.22 if is_tech else 0.10
		if r < belter_p:
			origin = "Belter"
		elif r < belter_p + 0.08:
			origin = "Martian"
		else:
			origin = "Earther"
	elif p_faction == ShipDefs.FACTION_LACONIA:
		origin = "Martian" if r < 0.88 else "Earther"
	elif p_faction == ShipDefs.FACTION_JOVIAN:
		origin = "Belter" if r < 0.68 else ("Earther" if r < 0.88 else "Martian")
	elif p_faction == ShipDefs.FACTION_CHORUS:
		origin = "Belter" if r < 0.55 else ("Martian" if r < 0.88 else "Earther")
	else:
		if r < 0.45:
			origin = "Earther"
		elif r < 0.80:
			origin = "Martian"
		else:
			origin = "Belter"

	match origin:
		"Earther":
			g_tolerance = randf_range(4.3, 4.8)
			zero_g_agility = 0.95
			juice_discipline = 1.0
		"Martian":
			g_tolerance = randf_range(3.8, 4.4)
			zero_g_agility = 1.05
			juice_discipline = 1.25
		"Belter":
			g_tolerance = randf_range(2.8, 3.4)
			zero_g_agility = 1.35
			juice_discipline = 0.92

	if p_faction == ShipDefs.FACTION_CHORUS:
		# Chorus neural-vascular cocktail pushes high-G swarm survivability.
		g_tolerance += 0.65
		juice_discipline += 0.28
	elif p_faction == ShipDefs.FACTION_LACONIA:
		g_tolerance += 0.45
		juice_discipline += 0.20

	var base_skill := randf_range(0.85, 1.12)
	if p_faction == ShipDefs.FACTION_MCRN:
		base_skill += 0.04
	elif p_faction == ShipDefs.FACTION_LACONIA:
		base_skill += 0.08
	elif p_faction == ShipDefs.FACTION_CHORUS:
		base_skill += 0.05
	elif p_faction == ShipDefs.FACTION_JOVIAN:
		base_skill += 0.03
	if base_role in ["captain", "pilot", "gunner"]:
		base_skill += 0.02
	skill = clampf(base_skill, 0.85, 1.24)
	morale = randf_range(0.94, 1.0)


func origin_code() -> String:
	match origin:
		"Martian":
			return "M"
		"Belter":
			return "B"
		_:
			return "E"


static func station_label_for(r: String) -> String:
	match r:
		"captain":
			return "CIC"
		"pilot":
			return "Helm"
		"gunner":
			return "Tactical"
		"engineer":
			return "Engineering"
		_:
			return "Standby"


func waypoint() -> Vector3:
	return route[0] if not route.is_empty() and route_goal == dest_pos else dest_pos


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
		if oxygen <= HYPOXIA_UNCONSCIOUS + 0.08 and g_stress < WAKE_STRESS:
			return "HYPOXIA"
		return "BLACKOUT"
	if bleeding > BLEED_THRESHOLD and not stabilized:
		return "BLEED"
	if oxygen < HYPOXIA_WARN:
		return "HYPOXIA"
	if hp < 75.0:
		return "WOUNDED"
	if in_vacuum:
		return "SUITED"
	return "OK"


func title() -> String:
	return "%s %s" % [ShipDefs.ROLE_RANK.get(base_role, ""), name]


## Combined individual effectiveness scalar (0 when incapable, ~0.4..1.2 when active).
func effectiveness() -> float:
	if hp <= INCAP_HP or unconscious:
		return 0.0
	if hp >= 75.0 and fatigue <= 0.0 and morale >= 1.0 and not in_vacuum and oxygen >= HYPOXIA_WARN and bleeding <= BLEED_THRESHOLD:
		return skill
	var e := skill
	if hp < 75.0:
		e *= lerpf(0.72, 0.95, clampf((hp - INCAP_HP) / (75.0 - INCAP_HP), 0.0, 1.0))
	e *= (1.0 - fatigue * 0.16)
	e *= (0.84 + morale * 0.16)
	if in_vacuum:
		e *= 0.90   # -10% dexterity working in pressurized vac-suit
	if oxygen < HYPOXIA_WARN:
		e *= lerpf(0.45, 1.0, clampf((oxygen - HYPOXIA_UNCONSCIOUS) / (HYPOXIA_WARN - HYPOXIA_UNCONSCIOUS), 0.0, 1.0))
	if bleeding > BLEED_THRESHOLD:
		e *= 0.88
	return clampf(e, 0.25, 1.25)


## Returns a status-change string ("killed", "incapacitated", "wounded") or "".
func wound(amount: float, p_kind := "", bleed_rate := 0.0) -> String:
	if hp <= 0.0 or amount <= 0.0:
		return ""
	var was_capable := hp > INCAP_HP
	hp = maxf(0.0, hp - amount)
	if p_kind != "" and (injury_kind == "" or p_kind == "g_stroke" or p_kind == "bleeding" or p_kind == "fracture"):
		injury_kind = p_kind
	if bleed_rate > 0.0 and hp > 0.0:
		bleeding = minf(3.0, bleeding + bleed_rate)
		stabilized = false
		triage_progress = 0.0
	if hp <= 0.0:
		bleeding = 0.0
		stabilized = true
		buckled = false
		pinned = false
		task = "kia"
		task_label = "KIA"
		return "killed"
	if was_capable and hp <= INCAP_HP:
		return "incapacitated"
	return "wounded"


## Process this crew member in manifest order. Only changes to fitness,
## morale, capability or assignment require rebuilding the ship's crew totals.
func step_aboard(system, dt: float, g: float, juiced: bool,
		morale_rec: float, vacuum: int) -> bool:
	if hp <= 0.0:
		return false
	var prev_fatigue := fatigue
	var gev := update_g(g, juiced, dt)
	if g_stress > 0.0:
		system._peak_stress = maxf(system._peak_stress, g_stress)
	if toxicity > 0.72 and toxicity > system._max_tox:
		system._max_tox = toxicity
		system._toxic_crew = self
	if gev != "":
		system._g_event(self, gev, g)
		if hp <= 0.0:
			return true
	var changed := gev != "" or prev_fatigue != fatigue or toxicity > 0.7
	var vac := vacuum != 0 and section_idx >= 0 and section_idx < 64 and (vacuum & (1 << section_idx)) != 0
	if vac != in_vacuum or (vac and suit_integrity < 0.99) or oxygen < 1.0 or bleeding > 0.0 or injury_kind == "hypoxia":
		var mev := update_medical(dt, vac)
		changed = true
		if mev != "":
			system._medical_event(self, mev)
			if hp <= 0.0:
				return true
	if morale < 1.0:
		morale = minf(1.0, morale + morale_rec)
		changed = true
	if not buckled or pos != dest_pos or task == "brace":
		var prev_pos := pos
		system._step_movement(self, dt, g)
		if pos != prev_pos:
			system._crew_ver += 1
		if task == "brace" or task == "transit" or task == "station":
			system._seated = false
			changed = true
	return changed


## g-load and juice pharmacology update. Returns an event string or "".
func update_g(g: float, juiced: bool, dt: float) -> String:
	if hp <= 0.0:
		return ""
	# Fast-path steady buckled crew under tolerance with no juice/stress/toxicity.
	if buckled and not juiced and juice_level <= 0.0 and toxicity <= 0.0 and g_stress <= 0.0 and not unconscious:
		pinned = false
		var base_tol := maxf(1.5, g_tolerance - fatigue * 0.6)
		if g <= base_tol:
			if g < 1.5 and fatigue > 0.0:
				fatigue = maxf(0.0, fatigue - dt * 0.006)
			return ""
	# Crash couch auto-injector delivers juice only while strapped in.
	var prev_juice := juice_level
	if juiced and buckled:
		juice_level = minf(1.0, juice_level + JUICE_RAMP_RATE * dt)
		var dose := 0.0009 + maxf(0.0, g - 2.0) * 0.00055
		toxicity = minf(1.0, toxicity + dt * dose / juice_discipline)
	else:
		juice_level = maxf(0.0, juice_level - JUICE_DECAY_RATE * dt)
		if prev_juice > 0.35 and juice_level < prev_juice:
			# Post-juice crash builds fatigue.
			fatigue = minf(1.0, fatigue + dt * 0.012)
		toxicity = maxf(0.0, toxicity - dt * 0.0045)

	var tol: float
	if buckled:
		pinned = false
		var j_bonus := (6.0 * (1.0 + (juice_discipline - 1.0) * 0.4) - toxicity * 3.2) * juice_level
		tol = maxf(1.5, g_tolerance + j_bonus - fatigue * 0.6)
	else:
		pinned = g > PIN_G
		tol = maxf(0.9, UNBUCKLED_TOL + (g_tolerance - 4.0) * 0.25 - fatigue * 0.3)

	var ev := ""
	if g > tol:
		var rate := 1.15 if not buckled else (0.45 if juice_level > 0.5 else 0.6)
		g_stress += (g - tol) * dt * rate
		fatigue = minf(1.0, fatigue + (g - tol) * dt * (0.014 if not buckled else 0.007))
	else:
		g_stress = maxf(0.0, g_stress - dt * (0.9 + (tol - g) * 0.15))
		if g < 1.5 and juice_level < 0.2:
			fatigue = maxf(0.0, fatigue - dt * 0.006)

	# Unbuckled crew slammed into bulkheads under >5.5g burn.
	if not buckled and g > IMPACT_TRAUMA_G:
		var impact_dmg := (g - IMPACT_TRAUMA_G) * dt * 8.5
		var bleed := 0.30 if g > 7.5 and bleeding < 0.3 else 0.0
		var ir := wound(impact_dmg, "fracture", bleed)
		if ir == "killed" or ir == "incapacitated":
			ev = "g_" + ir
		elif ev == "":
			ev = "impact_trauma"

	if not unconscious and g_stress > BLACKOUT_STRESS:
		unconscious = true
		if ev == "":
			ev = "blackout"
	elif unconscious and g_stress < WAKE_STRESS and hp > INCAP_HP and oxygen > HYPOXIA_UNCONSCIOUS + 0.12:
		unconscious = false
		if ev == "":
			ev = "wake"

	if g_stress > INJURY_STRESS:
		var r := wound((g_stress - INJURY_STRESS) * dt * 6.0, "g_stroke", 0.25 if bleeding < 0.25 else 0.0)
		if r == "killed" or r == "incapacitated":
			ev = "g_" + r

	# Prolonged / redlined juice toxicity erodes health and risks vascular stroke.
	if toxicity > 0.70:
		if hp > 55.0:
			hp = maxf(55.0, hp - dt * 0.25)
		if toxicity > 0.85 and g > 3.5:
			var stroke_p := ((toxicity - 0.85) / 0.15) * 0.05 * dt
			if randf() < stroke_p:
				var sr := wound(28.0, "g_stroke", 0.35)
				if sr == "killed" or sr == "incapacitated":
					ev = "g_" + sr
				else:
					ev = "juice_stroke"
	return ev


## Vac-suit hypoxia and bleeding progression. Returns an event string or "".
func update_medical(dt: float, in_vac: bool) -> String:
	if hp <= 0.0:
		return ""
	in_vacuum = in_vac
	if not in_vac and oxygen >= 1.0 and bleeding <= 0.0 and injury_kind != "hypoxia":
		return ""
	var ev := ""
	if in_vacuum and suit_integrity < 0.99:
		var leak := (0.014 + (1.0 - suit_integrity) * 0.042) * dt
		var was_ok := oxygen >= HYPOXIA_WARN
		oxygen = maxf(0.0, oxygen - leak)
		if was_ok and oxygen < HYPOXIA_WARN:
			ev = "hypoxia"
		if oxygen <= HYPOXIA_UNCONSCIOUS:
			if not unconscious:
				unconscious = true
				ev = "hypoxia"
			if injury_kind == "":
				injury_kind = "hypoxia"
			var hr := wound(dt * 3.2, "hypoxia", 0.0)
			if hr == "killed":
				return "hypoxia_killed"
	else:
		oxygen = minf(1.0, oxygen + dt * (0.12 if not in_vacuum else 0.045))
		if injury_kind == "hypoxia" and oxygen > 0.85:
			injury_kind = ""

	if bleeding > 0.0:
		stabilized = false
		var br := wound(bleeding * dt, "bleeding", 0.0)
		if bleeding < 0.22:
			bleeding = maxf(0.0, bleeding - dt * 0.006)
			if bleeding <= 0.0:
				stabilized = true
		if br == "killed":
			return "bled_out"
		if br == "incapacitated" and ev == "":
			ev = "bleed_incap"
	return ev
