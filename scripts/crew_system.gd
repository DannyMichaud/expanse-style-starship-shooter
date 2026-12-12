class_name CrewSystem
extends RefCounted
## Ship-level Expanse crew & life-support simulation: per-section atmosphere
## & breaches, physical deck transit affected by g-load, crash-couch bracing,
## medical triage & vac-suit patching, station synergy, and radio event feed.

const MAX_EVENTS := 24
const MAX_BREACHES_PER_SEC := 4
const REPRESS_RATE := 0.025         # atm/s when sealed with reactor power
const BASE_FLOAT_SPEED := 4.0       # m/s zero-g transit speed on small hulls
const TRIAGE_RATE := 0.22           # ~4.5 s to stabilize a bleeding crewmate
const PATCH_SUIT_RATE := 0.26       # ~3.8 s to patch a punctured vac-suit
const SEAL_BREACH_RATE := 0.10      # ~10 s to weld/seal one hull breach
const AUTO_BRACE_G := 3.2           # AI auto-braces before burning above this
const AUTO_UNBRACE_DELAY := 3.0     # s below low-g before AI lifts brace
const CREW_STEP_TICKS := 6          # 10 Hz staggered crew/station updates for AI ships (60 Hz for player)

var ship: Ship
var section_pressure := PackedFloat32Array()
var section_breaches := PackedInt32Array()
var section_seal_prog := PackedFloat32Array()
var brace_order := false

var _breach_pos: Array[Vector3] = []
var _events: Array[Dictionary] = []
var _event_cd: Dictionary = {}
var _job_kind: Dictionary = {}      # CrewMember -> String
var _job_target: Dictionary = {}    # CrewMember -> Variant
var _auto_unbrace_t := 0.0

# Staggered update & cached scalar state (refreshed on every crew/station/damage change)
var _tick_cd := 0
var _accum_dt := 0.0
var _accum_g_dt := 0.0
var _stat_accum_dt := 0.0
var _did_step := false
var _arrive_dist_val := 1.2
var _arrive_dist_sq := 1.44
var _ship_scale := 1.0
var _stand_in := 0.75
var _cmd_factor := 1.0
var _eng_factor := 0.0
var _pilot_factor := 0.0
var _gunner_factor := 0.0
var _captain_factor := 0.0
var _capable_count := 0
var _unbuckled_count := 0
var _avg_morale_val := 1.0
var _any_breach := false
var _any_low_pressure := false
var _last_cond_dmg_t := -999.0
var _last_cond_cap := -1
var _toxic_crew: CrewMember
var _max_tox := 0.0
var _peak_stress := 0.0
var _standing := false
var _seated := false             # all stations manned, no pending handoffs
var _repair_sites: Dictionary[Vector3, Vector3] = {}
var _deck_min := PackedVector3Array()
var _deck_max := PackedVector3Array()
var _deck_centres := PackedVector3Array()
var _deck_sections := PackedInt32Array()


func _init(p_ship: Ship) -> void:
	ship = p_ship
	_tick_cd = ship.battle.ships.size() % CREW_STEP_TICKS
	_arrive_dist_val = clampf(ship.length * 0.015, 1.2, 4.5)
	_arrive_dist_sq = _arrive_dist_val * _arrive_dist_val
	_ship_scale = clampf(ship.length / 75.0, 1.0, 3.5)
	_stand_in = float(ship.def.tech.stand_in)
	var lay := ship.structure.layout
	# Routes use the immutable tagged layout even after a separation.
	for tag in lay.tagged:
		var box: AABB = tag[0]
		_deck_min.append(box.position)
		_deck_max.append(box.end)
		_deck_centres.append(box.get_center())
		_deck_sections.append(tag[1])
	var n_sec: int = lay.sections.size()
	section_pressure.resize(n_sec)
	section_pressure.fill(1.0)
	section_breaches.resize(n_sec)
	section_breaches.fill(0)
	section_seal_prog.resize(n_sec)
	section_seal_prog.fill(0.0)
	_breach_pos.resize(n_sec)
	for si in n_sec:
		_breach_pos[si] = _section_center(si)
	for c in ship.crew:
		c.section_idx = ship.structure.section_at(c.pos)
		c.dest_pos = c.pos
		c.buckled = true
		c.task = "station"
		c.task_label = CrewMember.station_label_for(c.role)
	_refresh_cache()


# --- Public API ---------------------------------------------------------------

func set_brace_order(on: bool) -> void:
	if brace_order == on:
		return
	brace_order = on
	if on:
		_job_kind.clear()
		_job_target.clear()
		for c in ship.crew:
			if c.dead() or c.unconscious:
				continue
			if _is_station_crew(c) and c.buckled:
				continue
			if not c.buckled:
				# Rush to home couch or nearest compartment emergency couch.
				var d := c.pos.distance_to(c.home_pos)
				c.dest_pos = c.home_pos if d <= 8.0 else c.pos.move_toward(c.home_pos, 5.0)
				c.task = "brace"
				c.task_label = "Bracing"
			else:
				c.task = "brace"
				c.task_label = "Braced"
	else:
		for c in ship.crew:
			if c.dead():
				continue
			if c.task == "brace":
				c.task = "station"
				c.task_label = CrewMember.station_label_for(c.role if c.role != "" else c.base_role)
	_emit("brace", _speaker_for("captain"), -1, "on" if on else "off")
	_refresh_cache()


func unbuckled_count() -> int:
	return _unbuckled_count


func pinned_count() -> int:
	var n := 0
	for c in ship.crew:
		if not c.dead() and c.pinned:
			n += 1
	return n


func bleeding_count() -> int:
	var n := 0
	for c in ship.crew:
		if not c.dead() and c.bleeding > CrewMember.BLEED_THRESHOLD:
			n += 1
	return n


func suit_breach_count() -> int:
	var n := 0
	for c in ship.crew:
		if not c.dead() and c.suit_integrity < 0.99:
			n += 1
	return n


func avg_pressure() -> float:
	var sum := 0.0
	var cnt := 0
	for si in section_pressure.size():
		if ship.structure.has_section(si):
			sum += section_pressure[si]
			cnt += 1
	return sum / float(cnt) if cnt > 0 else 0.0


func max_toxicity() -> float:
	var m := 0.0
	for c in ship.crew:
		if not c.dead():
			m = maxf(m, c.toxicity)
	return m


func avg_morale() -> float:
	return _avg_morale_val


func section_name(si: int) -> String:
	var secs: Array = ship.structure.layout.sections
	if si >= 0 and si < secs.size():
		return str(secs[si].name)
	return "Hull"


## Drains queued CrewComms events.
func pop_events() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _events.is_empty():
		return out
	out.assign(_events)
	_events.clear()
	return out


## Ship-wide command synergy from a capable Captain (1.0 unmanned .. ~1.08).
func command_factor() -> float:
	return _cmd_factor


## Engineering competence factor (0.0 no capable engineers .. ~1.15).
func engineer_factor() -> float:
	return _eng_factor


## Reactor SCRAM probability when reactor reaches 0 hp (vs containment failure).
func reactor_scram_chance() -> float:
	var ef := _eng_factor
	if ef <= 0.0:
		return 0.0
	return clampf(0.62 + ef * 0.18, 0.5, 0.88)


## 0.0 = unmanned or in transit, ~0.6..1.15 = manned & scaled by skill/condition/command.
func station_factor(station: String) -> float:
	if station == "pilot":
		return _pilot_factor
	if station == "gunner":
		return _gunner_factor
	if station == "captain":
		return _captain_factor
	return _compute_station_factor(station, _cmd_factor)


func _compute_station_factor(station: String, cmd: float) -> float:
	var c: CrewMember = ship.stations.get(station)
	if c == null or not c.capable():
		return 0.0
	if c.task == "transit" and c.pos.distance_squared_to(c.dest_pos) > _arrive_dist_sq:
		return 0.0
	var qual := 1.0 if c.base_role == station else _stand_in
	var eff := c.effectiveness()
	var c_mult := cmd if station != "captain" else 1.0
	return clampf(qual * eff * c_mult, 0.2, 1.25)


func _refresh_cache(assignments_changed := true) -> void:
	if assignments_changed:
		_seated = false
	_standing = false
	var cap_cnt := 0
	var unb_cnt := 0
	var mor_sum := 0.0
	var liv_cnt := 0
	var best_eng := 0.0
	var eng_helpers := 0
	for c in ship.crew:
		if c.hp <= 0.0:
			continue
		liv_cnt += 1
		mor_sum += c.morale
		if not c.buckled:
			unb_cnt += 1
		if c.hp <= CrewMember.INCAP_HP:
			continue
		_standing = true
		if not c.unconscious:
			cap_cnt += 1
			if c.base_role == "engineer":
				var ef := c.effectiveness()
				if ef > best_eng:
					best_eng = ef
				eng_helpers += 1
	_capable_count = cap_cnt
	_unbuckled_count = unb_cnt
	_avg_morale_val = mor_sum / float(liv_cnt) if liv_cnt > 0 else 0.0
	_eng_factor = clampf(best_eng + minf(eng_helpers - 1, 2) * 0.05, 0.0, 1.2) if eng_helpers > 0 else 0.0
	_refresh_station_factors()


func _refresh_station_factors() -> void:
	var cap: CrewMember = ship.stations["captain"]
	_cmd_factor = 1.0
	_captain_factor = 0.0
	if cap != null and cap.capable():
		var qual := 1.0 if cap.base_role == "captain" else _stand_in
		var eff := cap.effectiveness()
		if cap.task != "transit":
			_cmd_factor = 1.0 + 0.07 * qual * clampf(eff, 0.4, 1.2)
		if cap.task != "transit" or cap.pos.distance_squared_to(cap.dest_pos) <= _arrive_dist_sq:
			_captain_factor = clampf(qual * eff, 0.2, 1.25)
	_pilot_factor = _compute_station_factor("pilot", _cmd_factor)
	_gunner_factor = _compute_station_factor("gunner", _cmd_factor)


# --- Damage & Breakup Hooks ---------------------------------------------------

## Returns true if the hit opened a breach in a pressurized section.
func on_penetration(local_point: Vector3, dmg: float, is_blast := false) -> bool:
	var si := ship.structure.section_at(local_point)
	if si < 0 or si >= section_pressure.size() or not ship.structure.has_section(si):
		return false
	var add_b := 0
	var drop := 0.0
	if is_blast:
		if dmg > 35.0:
			add_b = 2 if dmg > 220.0 else 1
			drop = clampf(dmg / 750.0, 0.12, 0.45)
	elif dmg < 30.0:
		# 40 mm PDC round: small leak, only breaches sometimes.
		if section_breaches[si] < 2 and randf() < 0.35:
			add_b = 1
			drop = 0.04
	else:
		# Railgun slug punches clean through the hull.
		add_b = 2 if dmg > 380.0 else 1
		drop = clampf(dmg / 900.0, 0.12, 0.35)
	if add_b <= 0:
		return false
	var prev_b := section_breaches[si]
	var prev_p := section_pressure[si]
	section_breaches[si] = mini(MAX_BREACHES_PER_SEC, prev_b + add_b)
	section_pressure[si] = maxf(0.0, prev_p - drop)
	_any_breach = true
	_any_low_pressure = true
	_breach_pos[si] = _clamp_to_hull(local_point)
	if prev_b == 0 and prev_p > 0.35:
		_emit_cd("depressurize_%d" % si, 14.0, "depressurize", _speaker_for("engineer"), si, section_name(si))
		_shake_morale(si, 0.07, 0.02)
		_refresh_cache()
	return section_breaches[si] > prev_b and section_pressure[si] >= 0.025


## Called by Ship.damage_crew when kinetic/spall/blast strikes a crew member.
func on_crew_hit(c: CrewMember, amount: float, source: Ship, report: Array, is_spall := false) -> void:
	if c.dead():
		return
	c.last_hit = ship.battle.time
	var kind := "concussion"
	var bleed := 0.0
	if is_spall or amount >= 22.0:
		if is_spall or randf() < 0.65:
			kind = "bleeding"
			bleed = clampf(amount * (0.030 if is_spall else 0.018), 0.30, 2.0)

	# Vac-suit puncture risk from shrapnel/spall or penetrating hits.
	var puncture_p := 0.55 if is_spall else (0.28 if amount > 15.0 else 0.0)
	if puncture_p > 0.0 and randf() < puncture_p:
		var was_intact := c.suit_integrity >= 0.99
		c.suit_integrity = maxf(0.15, c.suit_integrity - randf_range(0.28, 0.55))
		c.suit_patch_progress = 0.0
		if was_intact and c.hp - amount > 0.0:
			_emit_cd("suit_%s" % c.name, 10.0, "suit_breach", c, c.section_idx, c.title())

	var r := c.wound(amount, kind, bleed)
	if bleed > 0.0 and not c.dead():
		_emit_cd("bleed_%s" % c.name, 12.0, "bleeding", c, c.section_idx, c.title())
	if r == "killed":
		_clear_crew_job(c)
		report.append("%s KIA" % c.title())
		if ship.is_player or (source != null and source.is_player):
			ship._log("%s: %s (%s) killed" % [ship.ship_name, c.title(), ShipDefs.ROLE_TITLE[c.base_role]], 2)
		_shake_morale(c.section_idx, 0.16, 0.07)
	elif r == "incapacitated":
		_clear_crew_job(c)
		report.append("%s incapacitated" % c.title())
		if ship.is_player:
			ship._log("%s: %s (%s) incapacitated" % [ship.ship_name, c.title(), ShipDefs.ROLE_TITLE[c.base_role]], 2)
		_shake_morale(c.section_idx, 0.07, 0.02)
	_refresh_cache()


## Locate an actual opening, avoiding internal caps where lofts meet.
## Ordinary penetrations can vent air without opening a suit-sized gap.
func blast_opening(p: Vector3, radius: float, dmg: float, internal: bool) -> void:
	if dmg < 150.0 or radius < 0.65 or ship.net_remote or ship.crew.is_empty():
		return
	var si := ship.structure.section_at(p)
	var pressure := section_pressure[si]
	if pressure < 0.25 or not ship.structure.has_section(si):
		return
	var best := radius
	var opening := Vector3.ZERO
	var normal := Vector3.ZERO
	var box: AABB = ship.structure.layout.sec_boxes[si]
	var dirs: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]
	if not internal:
		dirs = [(p - box.get_center()).normalized()]
	for axis in dirs:
		var hit := ship.armor_hit(p + axis * (ship.radius * 2.2), p - axis * radius)
		if hit.is_empty() or ship.structure.section_at(hit.point) != si:
			continue
		var d := p.distance_to(hit.point)
		if d < best:
			best = d
			opening = hit.point
			normal = hit.normal
	if normal == Vector3.ZERO:
		return
	var aperture := minf(0.33 * (radius - best), 0.085 * sqrt(dmg))
	if aperture >= 0.55:
		_expose(si, opening, normal, aperture, pressure)


## A narrow breach only catches someone right beside it. A severed deck
## exposes a wider area, but a pressure bulkhead still blocks the flow.
func _expose(si: int, opening: Vector3, normal: Vector3, aperture: float, pressure: float) -> void:
	if pressure < 0.25:
		return
	var reach := minf(aperture * 2.4, 7.0) * sqrt(pressure)
	for c: CrewMember in ship.crew.duplicate():
		if c.buckled or c.pinned or c.dead() or ship.structure.section_at(c.pos) != si:
			continue
		var offset: Vector3 = c.pos - opening
		var depth := -offset.dot(normal)
		var lateral := offset + normal * depth
		if depth < -0.45 or depth > reach or lateral.length() > aperture + 0.4 * reach:
			continue
		# Side openings cannot pull people through the deck above or below.
		var pitch := HullFracture.deck_pitch(ship.length)
		if absf(normal.z) >= 0.5 and depth > pitch:
			continue
		if absf(normal.z) < 0.5 and floori(c.pos.z / pitch) != floori(opening.z / pitch):
			continue
		var mouth := opening + lateral.limit_length(aperture - 0.32) + normal * 0.45
		var out := (normal * 0.7 + c.pos.direction_to(mouth) * 0.3).normalized()
		var coast := ship.velocity + ship.ang_vel.cross(ship.global_basis * mouth)
		var speed := (5.0 + 3.0 * minf(aperture, 4.0)) * sqrt(pressure) * (1.0 - 0.5 * maxf(0.0, depth) / reach)
		var spin := Vector3(0.75, sin(float(c.slot + 1)), -0.61) + lateral.cross(normal).limit_length(1.0)
		var launch := {"slot": c.slot, "start": ship.global_transform * c.pos,
			"exit": ship.global_transform * mouth, "coast": coast,
			"velocity": coast + ship.global_basis * out * speed, "rotation": ship.global_basis,
			"spin": ship.ang_vel + ship.global_basis * spin}
		leave_ship(c, launch)
		if ship.net_id > 0 and ship.battle.net_sync != null:
			ship.battle.net_sync.server_on_ejection(ship, launch)
		ship._log("%s — %s swept overboard from %s" % [ship.ship_name, c.title(), section_name(si)], 3 if ship.is_player else 1)


## Remove this person from station duty, triage and collision searches.
## Their suit and medical state continue independently outside the hull.
func leave_ship(c: CrewMember, launch: Dictionary) -> void:
	_clear_crew_job(c)
	for helper in _job_target.keys():
		if _job_target[helper] is CrewMember and _job_target[helper] == c:
			_clear_crew_job(helper)
	for st in Ship.STATIONS:
		if ship.stations[st] == c:
			ship.stations[st] = null
	ship.crew.erase(c)
	c.role = ""
	c.task = "adrift"
	c.task_label = "Overboard"
	c.buckled = false
	c.in_vacuum = true
	if not launch.is_empty():
		ship.battle.effects.eject_crew(c, ship, launch)
	_refresh_cache()


## Called by Ship.break_away when sections tear off the ship. Returns crew lost per piece.
func on_break_away(piece: PackedInt32Array, group_count: int, torn: Array) -> PackedInt32Array:
	if not ship.net_remote:
		var lay := ship.structure.layout
		for j in torn:
			for si: int in [j.a, j.b]:
				if section_pressure[si] < 0.25:
					continue
				var frame := HullFracture.tear_frame(ship.def, lay, lay.joints[j.index], si)
				if frame.hab:
					_expose(si, frame.c, frame.n, minf(frame.hu, frame.hv), section_pressure[si])
	var crew_lost := PackedInt32Array()
	crew_lost.resize(group_count)
	var kept_crew: Array[CrewMember] = []
	_repair_sites.clear()
	for c in ship.crew:
		var si := ship.structure.section_at(c.pos)
		var gi := piece[si]
		if gi < 0:
			c.route_goal = Vector3.INF
			c.section_idx = si
			kept_crew.append(c)
		else:
			crew_lost[gi] += 1
			_clear_crew_job(c)
	ship.crew = kept_crew
	for st in Ship.STATIONS:
		if ship.stations[st] != null and not ship.crew.has(ship.stations[st]):
			ship.stations[st] = null
		if ship.station_pos.has(st) and piece[ship.structure.section_at(ship.station_pos[st])] >= 0:
			ship.station_pos.erase(st)
	# Relocate any surviving crew whose home/destination was on a lost section.
	var safe_pos := _section_center(ship.structure.layout.core)
	for c in ship.crew:
		if piece[ship.structure.section_at(c.home_pos)] >= 0:
			c.home_pos = safe_pos
		if piece[ship.structure.section_at(c.dest_pos)] >= 0:
			c.dest_pos = c.home_pos
			_clear_crew_job(c)
	# Torn joints vent the surviving adjacent section's bulkhead!
	for si in section_pressure.size():
		if piece[si] >= 0:
			section_pressure[si] = 0.0
			section_breaches[si] = 0
	for j in torn:
		for si in [j.a, j.b]:
			if si >= 0 and si < section_pressure.size() and ship.structure.has_section(si):
				var prev_b := section_breaches[si]
				section_breaches[si] = mini(MAX_BREACHES_PER_SEC, prev_b + 2)
				section_pressure[si] = maxf(0.0, section_pressure[si] - 0.35)
				_any_breach = true
				_any_low_pressure = true
				_breach_pos[si] = _clamp_to_hull(j.region.get_center())
				if prev_b == 0:
					_emit_cd("depressurize_%d" % si, 10.0, "depressurize", _speaker_for("engineer"), si, section_name(si))
	_shake_morale(-1, 0.14, 0.14)
	_refresh_cache()
	return crew_lost


## Blast casualties and decompression have already been resolved at the
## failure site. Do not vent sealed decks or wound their crew a second time.
func on_destroy() -> void:
	_job_kind.clear()
	_job_target.clear()
	_refresh_cache()


# --- Per-Tick Updates ---------------------------------------------------------

func update_crew(dt: float) -> void:
	advance(dt, ship.g_load, ship.is_player)


## Accumulate every thrust sample. Ship keeps the independent repair timer
## and only dispatches the station check on a physiology tick.
func advance(dt: float, g_load: float, player: bool) -> bool:
	_stat_accum_dt += dt
	_accum_dt += dt
	_accum_g_dt += g_load * dt
	if not player:
		_tick_cd -= 1
		if _tick_cd > 0:
			_did_step = false
			return false
		_tick_cd = CREW_STEP_TICKS
	var step_dt := _accum_dt
	var eff_g := _accum_g_dt / maxf(step_dt, 1e-6)
	_accum_dt = 0.0
	_accum_g_dt = 0.0
	_did_step = true

	_update_auto_brace(step_dt)
	var vacuum := 0
	if _any_breach or _any_low_pressure:
		vacuum = _update_atmosphere(step_dt)

	_peak_stress = 0.0
	_max_tox = 0.0
	_toxic_crew = null
	var morale_rec := (0.004 + (_cmd_factor - 1.0) * 0.14) * step_dt
	var juiced := ship.juice
	# Tutorial recovery may also write player health directly.
	var changed := player
	for c in ship.crew:
		if c.step_aboard(self, step_dt, eff_g, juiced, morale_rec, vacuum):
			changed = true
	ship.max_g_stress = _peak_stress
	if changed:
		# Recovering morale and fatigue affect station performance,
		# but a seated officer still has no travel or handoff to resolve.
		_refresh_cache(player)
	if _toxic_crew != null:
		_emit_cd("juice_toxic", 25.0, "juice_toxic", _toxic_crew, _toxic_crew.section_idx, "%d%%" % int(_max_tox * 100.0))
		_toxic_crew = null
	if _avg_morale_val < 0.55 and _standing:
		_emit_cd("morale_low", 30.0, "morale_low", _speaker_for("captain"), -1, "%d%%" % int(_avg_morale_val * 100.0))
	if not _standing and not ship.derelict:
		ship._put_out_of_action("crew", "%s is dead in space — no crew left standing" % ship.ship_name)
	return true


func _g_event(c: CrewMember, gev: String, eff_g: float) -> void:
	_seated = false
	match gev:
		"blackout":
			if ship.is_player or c.role == "pilot":
				ship._log("%s: %s blacked out (%.1f g)" % [ship.ship_name, c.title(), eff_g], 1)
			_emit_cd("blackout_%s" % c.name, 15.0, "blackout", c, c.section_idx, "%.1f g" % eff_g)
		"g_killed":
			_clear_crew_job(c)
			ship._log("%s: %s killed by g-force trauma" % [ship.ship_name, c.title()], 2)
			_emit("g_trauma", c, c.section_idx, "killed")
		"g_incapacitated":
			_clear_crew_job(c)
			ship._log("%s: %s suffered a g-induced stroke" % [ship.ship_name, c.title()], 2)
			_emit("g_trauma", c, c.section_idx, "stroke")
		"juice_stroke":
			_emit_cd("juice_stroke_%s" % c.name, 20.0, "juice_toxic", c, c.section_idx, "stroke")
		"impact_trauma":
			_emit_cd("impact_%s" % c.name, 10.0, "g_trauma", c, c.section_idx, "unbuckled")


func _medical_event(c: CrewMember, mev: String) -> void:
	_seated = false
	match mev:
		"hypoxia":
			_emit_cd("hypoxia_%s" % c.name, 15.0, "hypoxia", c, c.section_idx, c.title())
		"hypoxia_killed":
			_clear_crew_job(c)
			if ship.is_player:
				ship._log("%s: %s lost to hypoxia" % [ship.ship_name, c.title()], 2)
			_emit("hypoxia", c, c.section_idx, "killed")
		"bled_out":
			_clear_crew_job(c)
			if ship.is_player:
				ship._log("%s: %s bled out" % [ship.ship_name, c.title()], 2)
			_emit("bleeding", c, c.section_idx, "killed")
		"bleed_incap":
			_clear_crew_job(c)
			if ship.is_player:
				ship._log("%s: %s collapsed from blood loss" % [ship.ship_name, c.title()], 2)


func update_stations(dt: float) -> void:
	_stat_accum_dt += dt
	if not ship.is_player and not _did_step and _stat_accum_dt < 0.07:
		return
	var step_dt := _stat_accum_dt
	_stat_accum_dt = 0.0
	if _seated and dt == 0.0:
		return
	_seated = true
	var cmd := _cmd_factor
	var ad_sq := _arrive_dist_sq
	var changed := false
	var has_timers := not ship._replace_timers.is_empty()
	for st in Ship.STATIONS:
		var c: CrewMember = ship.stations[st]
		if c != null and c.capable():
			if has_timers and ship._replace_timers.has(st):
				ship._replace_timers.erase(st)
			if brace_order and c.task == "brace" and st != "pilot":
				continue
			var dp: Vector3 = ship.station_pos.get(st, c.home_pos)
			c.dest_pos = dp
			if c.pos.distance_squared_to(dp) <= ad_sq:
				if c.task != "station" or not c.buckled:
					c.task = "station"
					c.task_label = CrewMember.station_label_for(st)
					c.buckled = true
					c.pinned = false
					changed = true
			else:
				_seated = false
				if c.task != "transit" or c.buckled:
					c.task = "transit"
					c.task_label = "To %s" % CrewMember.station_label_for(st)
					c.buckled = false
					changed = true
			continue
		_seated = false
		var orig: CrewMember = null
		for m in ship.crew:
			if m.base_role == st and m.capable() and (m.role == st or not ship.stations.has(m.role)):
				orig = m
				break
		if orig != null:
			_assign_station(st, orig)
			ship._replace_timers.erase(st)
			changed = true
			continue
		if not ship._replace_timers.has(st):
			ship._replace_timers[st] = Ship.REPLACE_DELAY
			continue
		# Capable captain coordinates station handoffs faster.
		var rate := cmd * 1.2 if st != "captain" and cmd > 1.01 else 1.0
		ship._replace_timers[st] -= step_dt * rate
		if ship._replace_timers[st] <= 0.0:
			var sub := _find_substitute(st)
			if sub != null:
				_assign_station(st, sub)
				ship._log("%s: %s takes over as %s" % [ship.ship_name, sub.title(), ShipDefs.ROLE_TITLE[st]], 0)
				_emit("station_handoff", sub, sub.section_idx, st)
				ship._replace_timers.erase(st)
				changed = true
			else:
				ship._replace_timers[st] = Ship.REPLACE_DELAY
	if changed:
		_refresh_cache()


func update_repairs(dt: float) -> void:
	if dt > 0.0:
		ship._repair_timer -= dt
		if ship._repair_timer > 0.0:
			return
	var step_t := Ship.REPAIR_PERIOD
	ship._repair_timer += step_t
	var dmg_t := ship.last_damage_time
	var undamaged := dmg_t < 0.0 and not _any_breach and not _any_low_pressure
	if undamaged and _capable_count == _last_cond_cap and dmg_t == _last_cond_dmg_t and _unbuckled_count == 0 and _job_kind.is_empty():
		return
	_last_cond_dmg_t = dmg_t
	_last_cond_cap = _capable_count
	ship._update_condition()
	ship._check_out_of_action()
	if ship.derelict or brace_order:
		return
	if undamaged and _unbuckled_count == 0 and _job_kind.is_empty():
		return

	# Collect available damage-control / engineering / spare crew.
	var workers: Array[CrewMember] = []
	for c in ship.crew:
		if not c.capable():
			continue
		if _is_station_crew(c):
			continue
		workers.append(c)
	if workers.is_empty():
		return

	# Build prioritized job list: [priority, kind, target, dest_pos, label]
	var jobs: Array = []
	# 1. Bleeding crewmates (medical triage)
	for p in ship.crew:
		if not p.dead() and p.bleeding > CrewMember.BLEED_THRESHOLD:
			var pri := -3.0 if _is_station_crew(p) or p.hp < 55.0 else -1.5
			jobs.append([pri, "triage", p, p.pos, "Triage %s" % p.title()])
	# 2. Punctured vac-suits (urgent if in vacuum/leaking section)
	for p in ship.crew:
		if not p.dead() and p.suit_integrity < 0.99:
			var in_vac := p.section_idx >= 0 and p.section_idx < section_pressure.size() and section_pressure[p.section_idx] < 0.5
			var pri := -2.0 if in_vac else 1.8
			jobs.append([pri, "patch_suit", p, p.pos, "Patching %s" % p.name])
	# 3. Hull breaches (seal before minor repairs)
	for si in section_breaches.size():
		if section_breaches[si] > 0 and ship.structure.has_section(si):
			var pri := 1.6 if section_pressure[si] < 0.5 else 2.2
			jobs.append([pri, "seal", si, _breach_pos[si], "Sealing %s" % section_name(si)])
	# 4. Damaged modules
	for m in ship.modules:
		if m.hp < m.repair_limit() - 0.01:
			var pri: float = Ship.REPAIR_PRIORITY.get(m.type, 8)
			jobs.append([pri, "repair", m, _repair_site(m.aabb.get_center()), "Fixing %s" % _short_mod_name(m)])
	# 5. Weakened structural joints
	for j in ship.structure.joints:
		if j.needs_repair():
			var pri: float = Ship.BRACE_PRIORITY[0 if j.frac() < 0.25 else 1]
			jobs.append([pri, "brace_joint", j, _repair_site(j.region.get_center()), "Bracing Hull"])

	if jobs.is_empty():
		# No urgent work: return to home couch and strap in!
		var ad_sq := _arrive_dist_sq
		var changed := false
		for c in workers:
			if not _job_kind.is_empty():
				_clear_crew_job(c)
			c.dest_pos = c.home_pos
			if c.pos.distance_squared_to(c.home_pos) <= ad_sq:
				if not c.buckled or c.task != "station":
					c.buckled = true
					c.pinned = false
					c.task = "station"
					c.task_label = CrewMember.station_label_for(c.base_role)
					changed = true
			else:
				if c.buckled or c.task != "transit":
					c.buckled = false
					c.task = "transit"
					c.task_label = "To %s" % CrewMember.station_label_for(c.base_role)
					changed = true
		if changed:
			_refresh_cache()
		return

	if jobs.size() > 1:
		jobs.sort_custom(_cmp_job)
	var assigned_jobs := PackedInt32Array()
	assigned_jobs.resize(jobs.size())
	var ad_sq := _arrive_dist_sq * 1.96
	var cmd := _cmd_factor
	var tech_rep := float(ship.def.tech.repair)

	for c in workers:
		# Self-patch own punctured suit immediately if in vacuum!
		if c.suit_integrity < 0.99 and c.in_vacuum:
			c.buckled = false
			c.dest_pos = c.pos
			c.task = "patch_suit"
			c.task_label = "Patching Suit"
			if ship.g_load <= CrewMember.PIN_G:
				_do_patch_suit(c, c, step_t * 0.8)
			continue
		var best_ji := _pick_job_for(c, jobs, assigned_jobs)
		assigned_jobs[best_ji] += 1
		var jb: Array = jobs[best_ji]
		var kind: String = jb[1]
		var tgt: Variant = jb[2]
		var dpos: Vector3 = jb[3]
		var lbl: String = jb[4]
		_job_kind[c] = kind
		_job_target[c] = tgt
		c.dest_pos = dpos
		c.buckled = false
		if c.pos.distance_squared_to(dpos) > ad_sq:
			c.task = "transit"
			c.task_label = "-> " + lbl
			continue
		c.task = kind
		c.task_label = lbl
		if ship.g_load > CrewMember.PIN_G:
			continue
		match kind:
			"triage":
				_do_triage(c, tgt, step_t, cmd)
			"patch_suit":
				_do_patch_suit(c, tgt, step_t)
			"seal":
				_do_seal(c, int(tgt), step_t)
			"brace_joint":
				_do_brace_joint(c, tgt, step_t, tech_rep)
			"repair":
				_do_repair_module(c, tgt, step_t, tech_rep)
	_refresh_cache()


static func _cmp_job(a: Array, b: Array) -> bool:
	return a[0] < b[0]


static func _is_deck_task(t: String) -> bool:
	return t == "repair" or t == "brace_joint" or t == "seal" or t == "triage" or t == "patch_suit"


# --- Internal Task Execution --------------------------------------------------

func _pick_job_for(c: CrewMember, jobs: Array, counts: PackedInt32Array) -> int:
	if jobs.size() == 1:
		return 0
	var previous: String = _job_kind.get(c, "")
	var target: Variant = _job_target.get(c)
	var role := c.base_role
	var pos := c.pos
	var length := maxf(ship.length, 40.0)
	var best_i := 0
	var best_score := INF
	for i in jobs.size():
		var jb: Array = jobs[i]
		var pri: float = jb[0]
		var kind: String = jb[1]
		var score := pri + float(counts[i]) * 3.5
		# Engineers excel at reactor/drive/module repairs; corpsman/DC at triage & sealing.
		if role == "engineer":
			if kind == "repair":
				score -= 1.2
			elif kind == "triage" or kind == "patch_suit":
				score += 0.8
		elif role == "crew":
			if kind == "triage" or kind == "patch_suit" or kind == "seal":
				score -= 0.8
		# Slight preference for closer jobs (avoids ping-ponging across a 475m Donnager).
		var dpos: Vector3 = jb[3]
		score += pos.distance_to(dpos) / length * 1.4
		# Stickiness for current job so crew finish what they started.
		if previous == kind and target == jb[2]:
			score -= 1.0
		if score < best_score:
			best_score = score
			best_i = i
	return best_i


func _do_triage(helper: CrewMember, patient: CrewMember, dt: float, cmd: float) -> void:
	if patient == null or patient.dead() or patient.bleeding <= CrewMember.BLEED_THRESHOLD:
		return
	var role_bonus := 1.2 if helper.base_role == "crew" else 0.9
	patient.triage_progress += dt * TRIAGE_RATE * role_bonus * helper.effectiveness() * cmd
	if patient.triage_progress >= 1.0:
		patient.bleeding = 0.0
		patient.stabilized = true
		patient.triage_progress = 0.0
		var heal_cap := 65.0 if patient.injury_kind != "g_stroke" else 50.0
		if patient.hp < heal_cap:
			patient.hp = minf(heal_cap, patient.hp + 10.0)
		if patient.injury_kind == "bleeding":
			patient.injury_kind = ""
		_emit("triage", helper, patient.section_idx, patient.title())
		if ship.is_player:
			ship._log("%s: %s stabilized %s" % [ship.ship_name, helper.title(), patient.title()], 0)


func _do_patch_suit(helper: CrewMember, patient: CrewMember, dt: float) -> void:
	if patient == null or patient.dead() or patient.suit_integrity >= 0.99:
		return
	var agi := helper.zero_g_agility if ship.g_load < 0.5 else 1.0
	patient.suit_patch_progress += dt * PATCH_SUIT_RATE * helper.effectiveness() * agi
	if patient.suit_patch_progress >= 1.0:
		patient.suit_integrity = 1.0
		patient.suit_patch_progress = 0.0
		_emit("suit_patched", helper, patient.section_idx, patient.title())


func _do_seal(helper: CrewMember, si: int, dt: float) -> void:
	if si < 0 or si >= section_breaches.size() or section_breaches[si] <= 0:
		return
	var agi := helper.zero_g_agility if ship.g_load < 0.5 else 1.0
	var role_bonus := 1.15 if helper.base_role == "crew" else 1.0
	section_seal_prog[si] += dt * SEAL_BREACH_RATE * role_bonus * helper.effectiveness() * agi
	if section_seal_prog[si] >= 1.0:
		section_breaches[si] = maxi(0, section_breaches[si] - 1)
		section_seal_prog[si] = 0.0
		if section_breaches[si] == 0:
			_emit("breach_sealed", helper, si, section_name(si))
			if ship.is_player:
				ship._log("%s: %s hull breach sealed — repressurizing" % [ship.ship_name, section_name(si)], 0)


func _do_brace_joint(helper: CrewMember, j: ShipStructure.Joint, dt: float, tech_rep: float) -> void:
	var role_f := 1.0 if helper.base_role == "engineer" else 0.85
	var agi := helper.zero_g_agility if ship.g_load < 0.5 else 1.0
	j.brace(role_f * tech_rep * helper.effectiveness() * agi * j.max_hp * ShipStructure.REPAIR_RATE * dt)


func _do_repair_module(helper: CrewMember, m: ShipModule, dt: float, tech_rep: float) -> void:
	var role_f := (1.25 if m.type in ["reactor", "drive"] else 1.05) if helper.base_role == "engineer" else 0.72
	var agi := helper.zero_g_agility if ship.g_load < 0.5 else 1.0
	var rate := role_f * tech_rep * helper.effectiveness() * agi * (m.max_hp * 0.012 + 1.5) * m.repair_speed()
	var restored := m.repair(rate * dt)
	if m.type == "reactor" and ship.reactor_scrammed and m.functional():
		ship.reactor_scrammed = false
		ship._log("%s: reactor restarted — power restored" % ship.ship_name, 1)
		_emit("reactor_restart", helper, m_section(m), m.display_name)
	if restored and m.type in ["drive", "reactor", "railgun", "rcs", "sensors", "cic"] \
			and (ship.is_player or m.type == "drive"):
		ship._log("%s: %s back online (field repair)" % [ship.ship_name, m.display_name], 0)


# --- Movement, Atmosphere & Station Helpers -----------------------------------

## Match ShipBuilder.nearest_section, including its overlap and tie
## rules. Travelling crew query every step, so use packed bounds and
## only measure centre distance for candidates still in contention.
func _deck_section(p: Vector3) -> int:
	var best := INF
	var best_c := INF
	var section := 0
	for i in _deck_min.size():
		var d := p.clamp(_deck_min[i], _deck_max[i]).distance_to(p)
		if d >= best + 1e-4:
			continue
		var c := _deck_centres[i].distance_squared_to(p)
		if d < best - 1e-4 or c < best_c:
			best = d
			best_c = c
			section = _deck_sections[i]
	return section


## Deck changes go by the local lift shaft. To enter another section,
## route through the intervening intact joint centres in order. Rebuild
## only when assigned a different destination or after a separation.
func _route(c: CrewMember) -> void:
	c.route.clear()
	c.route_goal = c.dest_pos
	var from := _deck_section(c.pos)
	var to := _deck_section(c.dest_pos)
	var path: Array[Vector3] = []
	if from != to:
		var pending := [from]
		var back := {from: null}
		while not pending.is_empty() and not back.has(to):
			var si: int = pending.pop_front()
			for j in ship.structure.joints:
				if j.hp <= 0.0 or (j.a != si and j.b != si):
					continue
				var next := j.b if j.a == si else j.a
				if not back.has(next):
					back[next] = j
					pending.append(next)
		while back.has(to) and to != from:
			var j: ShipStructure.Joint = back[to]
			path.push_front(ship.structure.layout.joints[j.index].center)
			to = j.b if j.a == to else j.a
	path.append(c.dest_pos)
	var start := c.pos
	var pitch := HullFracture.deck_pitch(ship.length)
	for end in path:
		if absf(start.z - end.z) > pitch:
			var section := _deck_section(start.lerp(end, 0.5))
			var bounds: AABB = ship.structure.layout.sec_boxes[section]
			var shaft := Vector3.ZERO.clamp(bounds.position, bounds.end)
			# Offset nacelles have their own local shaft.
			for axis in 2:
				if not is_zero_approx(shaft[axis]):
					shaft[axis] = bounds.get_center()[axis]
			shaft.z = start.z
			c.route.append(shaft)
			shaft.z = end.z
			c.route.append(shaft)
		c.route.append(end)
		start = end


func _step_movement(c: CrewMember, dt: float, g: float) -> void:
	if c.unconscious or c.hp <= CrewMember.INCAP_HP:
		return
	var dist_sq := c.pos.distance_squared_to(c.dest_pos)
	if dist_sq <= 0.0025:
		if dist_sq > 0.0:
			c.pos = c.dest_pos
			c.section_idx = _deck_section(c.pos)
		if c.task == "brace":
			c.buckled = true
			c.pinned = false
			c.task_label = "Braced"
		elif not c.buckled and g > CrewMember.PIN_G and _is_deck_task(c.task):
			c.pinned = true
			_emit_cd("pinned_%s" % c.name, 14.0, "pinned_high_g", c, c.section_idx, c.task_label)
		return
	if g > CrewMember.PIN_G and not c.buckled:
		c.pinned = true
		if dist_sq > _arrive_dist_sq or c.task == "transit" or _is_deck_task(c.task):
			_emit_cd("pinned_%s" % c.name, 14.0, "pinned_high_g", c, c.section_idx, c.task_label)
		return
	# Transit speed: fast in float (Belters excel), slower on mag-boots under thrust.
	var base_spd := BASE_FLOAT_SPEED * _ship_scale
	var g_mult: float
	if g <= 0.35:
		g_mult = c.zero_g_agility
	elif g <= 1.2:
		var t := (g - 0.35) / 0.85
		g_mult = lerpf(c.zero_g_agility, 0.55 if c.origin != "Belter" else 0.45, t)
	else:
		g_mult = lerpf(0.50, 0.12, clampf((g - 1.2) / (CrewMember.PIN_G - 1.2), 0.0, 1.0))
	var wound_mult := 0.7 if c.hp < 70.0 else 1.0
	var spd := base_spd * g_mult * wound_mult * (1.0 - c.fatigue * 0.2)
	if c.route_goal != c.dest_pos:
		_route(c)
	var distance := spd * dt
	while not c.route.is_empty() and distance > 0.0:
		var goal := c.route[0]
		var leg := c.pos.distance_to(goal)
		c.pos = c.pos.move_toward(goal, distance)
		if leg <= distance:
			c.route.pop_front()
		distance -= leg
	c.section_idx = _deck_section(c.pos)
	if c.task == "brace" and c.pos.distance_squared_to(c.dest_pos) <= _arrive_dist_sq:
		c.buckled = true
		c.pinned = false
		c.task_label = "Braced"


## Assemble the vacuum mask while visiting each compartment. Crew sample
## the pressure in their current section before traversing the next leg.
func _update_atmosphere(dt: float) -> int:
	var vols: PackedFloat32Array = ship.structure.layout.volume
	var has_pwr := ship.power() > 0.0
	var attached := ship.structure.attached
	var vacuum := 0
	var any_b := false
	var any_low := false
	for si in section_pressure.size():
		if not (attached & (1 << si)):
			section_pressure[si] = 0.0
			section_breaches[si] = 0
			vacuum |= 1 << si
			continue
		var b := section_breaches[si]
		if b > 0:
			any_b = true
			if section_pressure[si] > 0.0:
				var vol := maxf(vols[si], 250.0)
				var vent := (0.042 * float(b)) / pow(vol / 1000.0, 0.30)
				section_pressure[si] = maxf(0.0, section_pressure[si] - vent * dt)
		elif has_pwr and section_pressure[si] < 1.0:
			section_pressure[si] = minf(1.0, section_pressure[si] + REPRESS_RATE * dt)
		if section_pressure[si] < 1.0:
			any_low = true
			if section_pressure[si] < 0.4:
				vacuum |= 1 << si
	_any_breach = any_b
	_any_low_pressure = any_low
	return vacuum if any_low else 0


func _update_auto_brace(dt: float) -> void:
	# Player manual control owns their own Brace (B) command.
	if ship.is_player and not ship.battle.player_autopilot:
		return
	if ship.ctl_burn_g > AUTO_BRACE_G and not brace_order and _unbuckled_count > 0:
		set_brace_order(true)
		_auto_unbrace_t = 0.0
	elif brace_order:
		if ship.ctl_burn_g <= 2.4 and ship.g_load <= 2.4:
			_auto_unbrace_t += dt
			if _auto_unbrace_t >= AUTO_UNBRACE_DELAY:
				set_brace_order(false)
				_auto_unbrace_t = 0.0
		else:
			_auto_unbrace_t = 0.0


func _assign_station(st: String, c: CrewMember) -> void:
	_clear_crew_job(c)
	if ship.stations.has(c.role) and ship.stations[c.role] == c and c.role != st:
		ship.stations[c.role] = null
	c.role = st
	ship.stations[st] = c
	var target_pos: Vector3 = ship.station_pos.get(st, c.home_pos)
	c.dest_pos = target_pos
	if c.pos.distance_squared_to(target_pos) <= _arrive_dist_sq:
		c.pos = target_pos
		c.section_idx = ship.structure.section_at(c.pos)
		c.buckled = true
		c.pinned = false
		c.task = "station"
		c.task_label = CrewMember.station_label_for(st)
	else:
		c.buckled = false
		c.task = "transit"
		c.task_label = "To %s" % CrewMember.station_label_for(st)


func _find_substitute(st: String) -> CrewMember:
	var best: CrewMember = null
	var best_score := -1.0
	var st_pos: Vector3 = ship.station_pos.get(st, Vector3.ZERO)
	for m in ship.crew:
		if not m.capable():
			continue
		if ship.stations.has(m.role) and ship.stations[m.role] == m:
			if Ship.STATIONS.find(m.role) <= Ship.STATIONS.find(st):
				continue
		var score := 1.0
		if m.base_role == "crew":
			score = 4.0
		elif m.base_role == "engineer":
			score = 3.0 if _count_role("engineer") > 1 else 2.0
		elif m.base_role == st:
			score = 5.0
		# Prefer skilled and closer crew slightly.
		score += (m.skill - 1.0) * 0.6 - m.pos.distance_to(st_pos) / maxf(ship.length, 40.0) * 0.4
		if score > best_score:
			best = m
			best_score = score
	return best


func _count_role(r: String) -> int:
	var n := 0
	for m in ship.crew:
		if m.base_role == r and m.capable():
			n += 1
	return n


func _is_station_crew(c: CrewMember) -> bool:
	return ship.stations.has(c.role) and ship.stations[c.role] == c


func _clear_crew_job(c: CrewMember) -> void:
	_job_kind.erase(c)
	_job_target.erase(c)
	if not c.capable():
		c.dest_pos = c.pos
		if not c.dead():
			c.task = "down"
			c.task_label = "Down"


func _arrive_dist() -> float:
	return _arrive_dist_val


func _shake_morale(local_si: int, local_hit: float, global_hit: float) -> void:
	var cap_mit := 0.65 if _cmd_factor > 1.01 else 1.0
	for c in ship.crew:
		if c.hp <= 0.0:
			continue
		var drop := local_hit if (local_si < 0 or c.section_idx == local_si) else global_hit
		c.morale = maxf(0.15, c.morale - drop * cap_mit)


func _speaker_for(preferred_role: String) -> CrewMember:
	var st_c: CrewMember = ship.stations.get(preferred_role)
	if st_c != null and st_c.capable():
		return st_c
	for c in ship.crew:
		if c.base_role == preferred_role and c.capable():
			return c
	for c in ship.crew:
		if c.capable():
			return c
	return null


func _emit(kind: String, c: CrewMember, si: int, detail: String) -> void:
	_events.append({
		"kind": kind,
		"crew": c,
		"section": si,
		"detail": detail,
		"time": ship.battle.time if ship.battle else 0.0,
	})
	if _events.size() > MAX_EVENTS:
		_events.pop_front()


func _emit_cd(key: String, cooldown: float, kind: String, c: CrewMember, si: int, detail: String) -> void:
	var now: float = ship.battle.time if ship.battle else 0.0
	if now - float(_event_cd.get(key, -1e9)) < cooldown:
		return
	_event_cd[key] = now
	_emit(kind, c, si, detail)


func _section_center(si: int) -> Vector3:
	var lay := ship.structure.layout
	var sum := Vector3.ZERO
	var v := 0.0
	for i in lay.boxes.size():
		if lay.box_section[i] == si:
			var b: AABB = lay.boxes[i]
			sum += b.get_center() * b.get_volume()
			v += b.get_volume()
	return sum / v if v > 0.0 else Vector3.ZERO


## A module or joint only moves relative to the habitable hull on separation.
## Keep this cache bounded to fixed repair sites, excluding individual hits.
func _repair_site(p: Vector3) -> Vector3:
	if not _repair_sites.has(p):
		_repair_sites[p] = _clamp_to_hull(p)
	return _repair_sites[p]


func _clamp_to_hull(p: Vector3) -> Vector3:
	if ship.hull_boxes.is_empty():
		return p
	var best_d := INF
	var best_q := p
	for b in ship.hull_boxes:
		var q := p.clamp(b.position, b.end)
		var d := q.distance_squared_to(p)
		if d == 0.0:
			return q
		if d < best_d:
			best_d = d
			best_q = q.move_toward(b.get_center(), 0.4) if d > 0.01 else q
	return best_q


func m_section(m: ShipModule) -> int:
	return int(ship.structure.layout.module_section.get(m.id, 0))


static func _short_mod_name(m: ShipModule) -> String:
	match m.type:
		"reactor":
			return "Reactor"
		"drive":
			return "Drive"
		"cic":
			return "CIC"
		"sensors":
			return "Sensors"
		"railgun":
			return "Railgun"
		"pdc":
			return m.display_name
		"rcs":
			return "RCS"
		"magazine":
			return "Magazine"
		_:
			return m.display_name
