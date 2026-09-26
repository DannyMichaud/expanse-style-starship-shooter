class_name FleetCommander
extends RefCounted
## Fleet-level doctrine. Picks focus-fire targets (one for a small fleet,
## one per task group of about SHIPS_PER_TARGET ships for a big one), keeps
## capital ships at standoff range behind an escort screen, sends strike craft
## on flanking runs, pulls crippled ships back and coordinates time-on-target
## torpedo salvos sized to saturate each target's point defense.

const ENGAGE_RANGE := 45000.0
const TORP_RANGE := 55000.0
const SHIPS_PER_TARGET := 6

var battle: Node
var faction: String
var faction_id: int
var phase := "approach"
var flagship: Ship = null
var priority_target: Ship = null   # the fleet's primary focus target
var targets: Array[Ship] = []      # focus targets, primary first
var _assigned: Dictionary = {}     # own Ship -> the focus target its group engages
var _scores: Dictionary = {}       # enemy Ship -> target value as of the last replan
var _salvo_next := 0               # focus target the next salvo goes to
var axis := Vector3.FORWARD
var own_center := Vector3.ZERO
var own_velocity := Vector3.ZERO
var enemy_center := Vector3.ZERO
var enemy_velocity := Vector3.ZERO
var salvos := 0
var _timer := 0.0
var _salvo_timer := 12.0
var _flank_timer := 0.0
var _flank_flip := 1.0
var _knife_announced := false
var _brawl_announced := false
var _priority_since := -100.0


func _init(p_battle: Node, p_faction: String) -> void:
	battle = p_battle
	faction = p_faction
	faction_id = 0 if faction == ShipDefs.FACTION_MCRN else 1
	_salvo_timer = randf_range(8.0, 14.0)
	_timer = 0.5 * faction_id   # the two fleets replan on different ticks


func up() -> Vector3:
	var u := Vector3.UP - axis * axis.dot(Vector3.UP)
	return u.normalized() if u.length_squared() > 1e-4 else Vector3.BACK


## Fleet frame: -Z toward the enemy, +Y fleet up, +X right.
func frame() -> Basis:
	var u := up()
	var z := -axis
	var x := u.cross(z).normalized()
	return Basis(x, u, z)


func own_ships() -> Array:
	var out: Array = []
	for s in battle.ships:
		if s.faction_id == faction_id and not s.is_out():
			out.append(s)
	return out


func enemy_ships() -> Array:
	var out: Array = []
	for s in battle.ships:
		if s.faction_id != faction_id and not s.gone():
			out.append(s)
	return out


func update(dt: float) -> void:
	_timer -= dt
	_salvo_timer -= dt
	_flank_timer -= dt
	if _timer > 0.0:
		return
	_timer = 1.0
	var own := own_ships()
	var enemies := enemy_ships()
	if own.is_empty() or enemies.is_empty():
		return
	var oc := _centroid(own)
	var ec := _centroid(enemies)
	own_center = oc[0]
	own_velocity = oc[1]
	enemy_center = ec[0]
	enemy_velocity = ec[1]
	var to_enemy := enemy_center - own_center
	if to_enemy.length() > 1.0:
		axis = to_enemy.normalized()
	var dist := to_enemy.length()

	# Flagship: the biggest healthy hull.
	var prev_flag := flagship
	var best_v := -1.0
	for s in own:
		var v: float = s.length * (0.3 + s.structure / s.structure_max)
		if v > best_v:
			best_v = v
			flagship = s
	if prev_flag != null and flagship != prev_flag:
		var why := "damaged"
		if prev_flag.is_out():
			why = "lost"
		elif _is_crippled(prev_flag):
			why = "crippled and falling back"
			prev_flag.set_meta("withdrawn", true)   # already announced here
		_announce("%s %s — %s takes command of the fleet" % [prev_flag.ship_name, why, flagship.ship_name])

	var new_phase := "approach" if dist > ENGAGE_RANGE else "engage"
	if new_phase != phase:
		phase = new_phase
		if phase == "engage":
			_announce("entering weapons range — escorts to screening positions, strike group begin flanking run")
	_choose_targets(own, enemies)
	_assign_targets(own)
	if _flank_timer <= 0.0:
		_flank_timer = randf_range(35.0, 55.0)
		_flank_flip = -_flank_flip
	_assign_orders(own, enemies)
	if phase == "engage" and _salvo_timer <= 0.0:
		# Task groups take turns; more groups fire more often in all.
		_salvo_timer = randf_range(20.0, 30.0) / sqrt(float(targets.size()))
		_plan_salvo(own, enemies, targets[_salvo_next % targets.size()])
		_salvo_next += 1


func _centroid(ships: Array) -> Array:
	var p := Vector3.ZERO
	var v := Vector3.ZERO
	var w := 0.0
	for s in ships:
		var m: float = s.length
		p += s.position * m
		v += s.velocity * m
		w += m
	return [p / w, v / w]


func _choose_targets(own: Array, enemies: Array) -> void:
	_scores.clear()
	var ranked: Array = []   # [score, Ship], best first
	var best: Ship = null
	var best_score := -1.0
	var cur_score := -1.0
	for e in enemies:
		var s: Ship = e
		var d := s.position.distance_to(own_center)
		var frac := s.structure / s.structure_max
		var score := s.combat_value() * (1.6 - frac) / (1.0 + d / 25000.0)
		_scores[s] = score
		ranked.append([score, s])
		if score > best_score:
			best_score = score
			best = s
		if s == priority_target:
			cur_score = score
	# Hold a focus target for a while so the fleet doesn't dither between two
	# similar targets; switch early only when it is gone or clearly worse.
	var lost := priority_target == null or priority_target.gone()
	var dwell_ok: bool = battle.time - _priority_since > 25.0
	if lost or (dwell_ok and best_score > cur_score * 1.35) or best_score > cur_score * 2.5:
		if best != priority_target and best != null:
			_priority_since = battle.time
			if phase == "engage":
				_announce("focus fire on %s" % best.ship_name)
		priority_target = best
	# Big fleets split their fire: one more focus target per task group. Groups
	# keep a target while it stays among the best candidates.
	var k := clampi(ceili(own.size() / float(SHIPS_PER_TARGET)), 1, enemies.size())
	ranked.sort_custom(func(x, y): return x[0] > y[0])
	var contenders := {}
	for i in mini(ranked.size(), 2 * k):
		contenders[ranked[i][1]] = true
	var keep: Array[Ship] = [priority_target]
	for t in targets:
		if keep.size() < k and t != priority_target and contenders.has(t):
			keep.append(t)
	for r in ranked:
		if keep.size() < k and not keep.has(r[1]):
			keep.append(r[1])
	targets = keep


## Splits the fleet across `targets` in groups of equal size. A ship stays
## with its group while there is room; the rest join the group whose target
## is worth most to them (value, discounted by their own distance to it).
func _assign_targets(own: Array) -> void:
	var cap := ceili(own.size() / float(targets.size()))
	var count := {}
	var prev := _assigned
	_assigned = {}
	var free: Array = []
	for s in own:
		var t: Ship = prev.get(s)
		if t != null and targets.has(t) and count.get(t, 0) < cap:
			_assigned[s] = t
			count[t] = count.get(t, 0) + 1
		else:
			free.append(s)
	for s in free:
		var ship: Ship = s
		var pick: Ship = null
		var pick_v := -1.0
		for t in targets:
			if count.get(t, 0) >= cap:
				continue
			var v: float = _scores[t] / (1.0 + ship.position.distance_to(t.position) / 25000.0)
			if v > pick_v:
				pick_v = v
				pick = t
		_assigned[ship] = pick
		count[pick] = count.get(pick, 0) + 1


func _torps_left(own: Array) -> int:
	var n := 0
	for s in own:
		n += s.torpedoes_left
	return n


func _assign_orders(own: Array, enemies: Array) -> void:
	var fr := frame()
	# Once the magazines run dry the fight becomes a knife fight: close to
	# railgun ranges where hits are near-certain. When the enemy is dry too
	# there are no torpedoes left to fear, so close inside PDC range and let
	# the point-defense guns rake the enemy hull as well.
	var knife := _torps_left(own) < 4
	var brawl := knife and _torps_left(enemies) < 4
	if phase == "engage":
		if brawl and not _brawl_announced:
			_brawl_announced = true
			_knife_announced = true
			_announce("both fleets out of torpedoes — closing to point-blank, PDCs on the enemy hull")
		elif knife and not _knife_announced:
			_knife_announced = true
			_announce("torpedoes expended — closing to knife-fight range")
	var cap_range := 2800.0 if brawl else (8000.0 if knife else 20000.0)
	var esc_range := 2500.0 if brawl else (5000.0 if knife else 11000.0)
	var strike_range := 2000.0 if brawl else (3500.0 if knife else 6500.0)
	var escort_i := 0
	var strike_i := 0
	var screen_slots := [Vector3(-1800, 400, -2600), Vector3(1800, -400, -2600), Vector3(0, 1500, -3200), Vector3(0, -1500, -3200)]
	for s in own:
		var ship: Ship = s
		var tgt: Ship = _assigned.get(ship, priority_target)
		var o := {}
		if _is_crippled(ship) and ship != flagship:
			o = {"type": "withdraw", "label": "Withdraw behind the fleet"}
			if not ship.has_meta("withdrawn"):
				ship.set_meta("withdrawn", true)
				_announce("%s is crippled — falling back behind %s" % [ship.ship_name, _nm(flagship)])
		elif ship.role == "capital" or ship == flagship:
			if phase == "approach":
				o = {"type": "advance", "range": 26000.0, "speed": 450.0, "label": "Advance on the enemy fleet"}
			else:
				o = {"type": "standoff", "target": tgt, "range": cap_range,
					"label": "Hold %s km standoff from %s" % [_km(cap_range), _nm(tgt)]}
		elif ship.role == "escort":
			if phase == "approach" or escort_i == 0:
				# Big fleets stack further rings of the screen outward.
				var ring := escort_i / screen_slots.size()
				var slot: Vector3 = screen_slots[escort_i % screen_slots.size()] * (1.0 + 0.8 * ring)
				o = {"type": "screen", "protect": flagship, "offset": slot,
					"label": "Screen %s against torpedoes" % _nm(flagship)}
			else:
				var side := fr.x * (1.0 if escort_i % 2 == 0 else -1.0)
				# Escorts past the first four (big fleets) spread above and below.
				var lift := fr.y * 0.45 * float([0, 1, -1][(escort_i / screen_slots.size()) % 3])
				o = {"type": "flank", "target": tgt, "side": (side * 0.7 + lift - axis * 0.7).normalized(), "range": esc_range,
					"label": "Engage %s at %s km" % [_nm(tgt), _km(esc_range)]}
			escort_i += 1
		else:
			if phase == "approach":
				var sx := 4500.0 * (1.0 if strike_i % 2 == 0 else -1.0)
				o = {"type": "formation", "anchor": flagship, "offset": Vector3(sx, 800.0 * (strike_i + 1), -1500.0),
					"label": "Hold formation on %s" % _nm(flagship)}
			else:
				var sgn := _flank_flip * (1.0 if strike_i % 2 == 0 else -1.0)
				var side := (fr.x * sgn + fr.y * 0.35 * (1.0 if strike_i % 3 == 0 else -1.0)).normalized()
				# Stealth ships keep just outside the range enemies can see them at.
				var rng := maxf(strike_range, ship.stealth_range * 1.15)
				o = {"type": "flank", "target": tgt, "side": side, "range": rng,
					"label": "Flanking run on %s (%s)" % [_nm(tgt), "starboard" if sgn > 0 else "port"]}
			strike_i += 1
		# Ships whose order is about movement (screen, formation, withdraw)
		# still fire on their group's target.
		if not o.has("target"):
			o["target"] = tgt
		if ship.ai != null:
			ship.ai.order = o
			ship.ai.commander = self
		ship.set_meta("fleet_order", o.get("label", ""))


## Too damaged to fight: pulls back behind the flagship.
func _is_crippled(ship: Ship) -> bool:
	return ship.structure / ship.structure_max < 0.25 or not ship.has_weapons() or ship.drive_capability() < 0.15


## Range in km for order labels: whole numbers, one decimal below 10 km.
func _km(m: float) -> String:
	var km := m / 1000.0
	return "%d" % roundi(km) if km >= 10.0 or is_equal_approx(km, roundf(km)) else "%.1f" % km


func _nm(s: Ship) -> String:
	return s.ship_name if s != null else "enemy"


## A time-on-target salvo on `tgt` from the task group assigned to it.
func _plan_salvo(own: Array, enemies: Array, tgt: Ship) -> void:
	if tgt == null or tgt.gone():
		return
	var defense := float(tgt.functional_pdc_count())
	for e in enemies:
		if e != tgt and e.position.distance_to(tgt.position) < 5000.0:
			defense += e.functional_pdc_count() * 0.5
	var needed := clampi(int(ceil(defense * 0.6)) + 2, 3, 16)
	var shooters: Array = []
	for s in own:
		var sh: Ship = s
		if sh.is_player and not battle.player_autopilot:
			continue
		if _assigned.get(sh) != tgt:
			continue
		if sh.torpedoes_left - sh.torp_queue.size() <= 0 or sh.tubes.is_empty():
			continue
		if sh.position.distance_to(tgt.position) > TORP_RANGE:
			continue
		if sh.station_factor("gunner") <= 0.0:
			continue
		shooters.append(sh)
	if shooters.is_empty():
		return
	var counts := {}
	var assigned := 0
	var progress := true
	while assigned < needed and progress:
		progress = false
		for sh in shooters:
			if assigned >= needed:
				break
			var c: int = counts.get(sh, 0)
			if c < sh.torpedoes_left - sh.torp_queue.size() and c < sh.tubes.size() * 2:
				counts[sh] = c + 1
				assigned += 1
				progress = true
	var flight := {}
	var max_t := 0.0
	for sh in counts.keys():
		var d: float = sh.position.distance_to(tgt.position)
		var t := sqrt(2.0 * d / Torpedo.ACCEL) + Torpedo.IGNITION
		flight[sh] = t
		max_t = maxf(max_t, t)
	var arrival: float = battle.time + max_t + 1.5
	var total := 0
	for sh in counts.keys():
		total += sh.queue_torpedoes(tgt, counts[sh], arrival - flight[sh])
	if total > 0:
		salvos += 1
		_announce("time-on-target torpedo salvo: %d birds on %s from %d ships" % [total, tgt.ship_name, counts.size()])


func _announce(text: String) -> void:
	battle.log_event("%s fleet: %s" % [faction, text], 4, null, faction_id)
