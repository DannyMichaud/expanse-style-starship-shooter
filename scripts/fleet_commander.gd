class_name FleetCommander
extends RefCounted
## Fleet-level doctrine. Picks a focus-fire target, keeps capital ships at
## standoff range behind an escort screen, sends strike craft on flanking
## runs, pulls crippled ships back and coordinates time-on-target torpedo
## salvos sized to saturate the target's point defense.

const ENGAGE_RANGE := 45000.0
const TORP_RANGE := 55000.0

var battle: Node
var faction: String
var faction_id: int
var phase := "approach"
var flagship: Ship = null
var priority_target: Ship = null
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


func _init(p_battle: Node, p_faction: String) -> void:
	battle = p_battle
	faction = p_faction
	faction_id = 0 if faction == ShipDefs.FACTION_MCRN else 1
	_salvo_timer = randf_range(8.0, 14.0)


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
		if s.faction_id != faction_id and not s.is_out():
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
	var best_v := -1.0
	for s in own:
		var v: float = s.length * (0.3 + s.structure / s.structure_max)
		if v > best_v:
			best_v = v
			flagship = s

	var new_phase := "approach" if dist > ENGAGE_RANGE else "engage"
	if new_phase != phase:
		phase = new_phase
		if phase == "engage":
			_announce("entering weapons range — escorts to screening positions, strike group begin flanking run")
	_choose_priority(enemies)
	if _flank_timer <= 0.0:
		_flank_timer = randf_range(35.0, 55.0)
		_flank_flip = -_flank_flip
	_assign_orders(own)
	if phase == "engage" and _salvo_timer <= 0.0:
		_salvo_timer = randf_range(20.0, 30.0)
		_plan_salvo(own, enemies)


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


func _choose_priority(enemies: Array) -> void:
	var best: Ship = null
	var best_score := -1.0
	var cur_score := -1.0
	for e in enemies:
		var s: Ship = e
		var d := s.position.distance_to(own_center)
		var frac := s.structure / s.structure_max
		var score := s.combat_value() * (1.6 - frac) / (1.0 + d / 25000.0)
		if s.derelict:
			score = 0.0
		if score > best_score:
			best_score = score
			best = s
		if s == priority_target:
			cur_score = score
	if priority_target == null or priority_target.is_out() or best_score > cur_score * 1.35:
		if best != priority_target and best != null:
			priority_target = best
			if phase == "engage":
				_announce("focus fire on %s" % best.ship_name)
		priority_target = best


func _torps_left(own: Array) -> int:
	var n := 0
	for s in own:
		n += s.torpedoes_left
	return n


func _assign_orders(own: Array) -> void:
	var fr := frame()
	# Once the magazines run dry the fight becomes a knife fight: close to
	# railgun ranges where hits are near-certain.
	var knife := _torps_left(own) < 4
	if knife and not _knife_announced and phase == "engage":
		_knife_announced = true
		_announce("torpedoes expended — closing to knife-fight range")
	var cap_range := 8000.0 if knife else 20000.0
	var esc_range := 5000.0 if knife else 11000.0
	var strike_range := 3500.0 if knife else 6500.0
	var escort_i := 0
	var strike_i := 0
	var screen_slots := [Vector3(-1800, 400, -2600), Vector3(1800, -400, -2600), Vector3(0, 1500, -3200), Vector3(0, -1500, -3200)]
	for s in own:
		var ship: Ship = s
		var o := {}
		var crippled: bool = ship.structure / ship.structure_max < 0.25 or not ship.has_weapons() or ship.drive_capability() < 0.15
		if crippled and ship != flagship:
			o = {"type": "withdraw", "label": "Withdraw behind the fleet"}
			if not ship.has_meta("withdrawn"):
				ship.set_meta("withdrawn", true)
				_announce("%s is crippled — falling back behind %s" % [ship.ship_name, _nm(flagship)])
		elif ship.role == "capital" or ship == flagship:
			if phase == "approach":
				o = {"type": "advance", "range": 26000.0, "speed": 450.0, "label": "Advance on the enemy fleet"}
			else:
				o = {"type": "standoff", "target": priority_target, "range": cap_range,
					"label": "Hold %d km standoff from %s" % [int(cap_range / 1000.0), _nm(priority_target)]}
		elif ship.role == "escort":
			if phase == "approach" or escort_i == 0:
				var slot: Vector3 = screen_slots[escort_i % screen_slots.size()]
				o = {"type": "screen", "protect": flagship, "offset": slot,
					"label": "Screen %s against torpedoes" % _nm(flagship)}
			else:
				var side := fr.x * (1.0 if escort_i % 2 == 0 else -1.0)
				o = {"type": "flank", "target": priority_target, "side": (side * 0.7 - axis * 0.7).normalized(), "range": esc_range,
					"label": "Engage %s at %d km" % [_nm(priority_target), int(esc_range / 1000.0)]}
			escort_i += 1
		else:
			if phase == "approach":
				var sx := 4500.0 * (1.0 if strike_i % 2 == 0 else -1.0)
				o = {"type": "formation", "anchor": flagship, "offset": Vector3(sx, 800.0 * (strike_i + 1), -1500.0),
					"label": "Hold formation on %s" % _nm(flagship)}
			else:
				var sgn := _flank_flip * (1.0 if strike_i % 2 == 0 else -1.0)
				var side := (fr.x * sgn + fr.y * 0.35 * (1.0 if strike_i % 3 == 0 else -1.0)).normalized()
				o = {"type": "flank", "target": priority_target, "side": side, "range": strike_range,
					"label": "Flanking run on %s (%s)" % [_nm(priority_target), "starboard" if sgn > 0 else "port"]}
			strike_i += 1
		if ship.ai != null:
			ship.ai.order = o
			ship.ai.commander = self
		ship.set_meta("fleet_order", o.get("label", ""))


func _nm(s: Ship) -> String:
	return s.ship_name if s != null else "enemy"


func _plan_salvo(own: Array, enemies: Array) -> void:
	var tgt := priority_target
	if tgt == null or tgt.is_out():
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
