class_name FleetCommander
extends RefCounted
## Adaptive Expanse naval fleet command.
##
## Evaluates battle state with a trained pure-GDScript neural doctrine scorer
## (FleetTactics) to select and adapt across six tactical plays (Wall of Battle,
## Hammer & Anvil 3D Pincer, Standoff Skirmish/Kiting, Wolfpack Saturation Rush,
## Stealth EMCON Ambush, and Covering Withdrawal/Rescue Screen). Coordinates
## 2-ship hunter-killer wingman pairs, dynamic threat-axis PDC umbrellas,
## rescue screens for crippled/scrammed hulls, and true piecewise-analytic
## Time-on-Target + Bait-and-Hammer multi-axis torpedo salvos.

const ENGAGE_RANGE := 45000.0
const TORP_RANGE := 55000.0
const SHIPS_PER_TARGET := 6
const STANDOFF_MARGIN := 3000.0    # held beyond the enemy's gun reach
const BAIT_LEAD_TIME := 2.5        # s bait wave arrives ahead of the off-axis hammer
const JOINT_CRIT_FRAC := 0.35      # structural joint integrity below which an escort covers

## Baseline navy character. Mars fields longer-ranged guns and deeper magazines;
## the UNN brings numbers and aggressive closing mass. The neural doctrine
## evaluator builds dynamically on top of these baselines.
const DOCTRINE := {
	"MCRN": {"standoff": true, "salvo_size": 1.5, "salvo_period": 0.72},
	"UNN": {"standoff": false, "salvo_size": 1.0, "salvo_period": 1.0},
	"LACONIA": {"standoff": true, "salvo_size": 1.45, "salvo_period": 0.76},
	"JOVIAN": {"standoff": false, "salvo_size": 0.85, "salvo_period": 1.08},
	"CHORUS": {"standoff": true, "salvo_size": 1.9, "salvo_period": 0.56},
	"OUTER": {"standoff": false, "salvo_size": 1.55, "salvo_period": 0.72},
	"SOL": {"standoff": false, "salvo_size": 1.25, "salvo_period": 0.85},
}

var battle: Node
var faction: String
var faction_id: int
var phase := "approach"
var play := "phalanx"              # current neural-selected tactical play
var tactics: FleetTactics
var pdc_net: PdcNetwork
var flagship: Ship = null
var priority_target: Ship = null   # the fleet's primary focus target
var targets: Array[Ship] = []      # focus targets, primary first
var _assigned: Dictionary = {}     # own Ship -> the focus target its group engages
var _scores: Dictionary = {}       # enemy Ship -> target value as of the last replan
var _salvo_next := 0               # focus target the next salvo goes to
var axis := Vector3.FORWARD
var _cached_up := Vector3.UP
var _cached_frame := Basis.IDENTITY
var _cached_frame_inv := Basis.IDENTITY
var own_center := Vector3.ZERO
var own_velocity := Vector3.ZERO
var enemy_center := Vector3.ZERO
var enemy_velocity := Vector3.ZERO
var salvos := 0
var salvos_bait_hammer := 0
var salvos_multi_axis := 0
var _timer := 0.0
var _replan_stage := 0             # 2-tick pipelined replan: stage 0 (state/targets) -> stage 1 (orders/salvo)
var _replan_dist := 0.0
var _salvo_timer := 12.0
var _flank_timer := 0.0
var _flank_flip := 1.0
var _knife_announced := false
var _brawl_announced := false
var _priority_since := -100.0
var doctrine: Dictionary
var hold_range := 0.0              # standoff doctrine: range held from the enemy, 0 = close in

# Adaptive fleet tracking
var _own_torps_init := 0
var _enemy_torps_init := 0
var _enemy_pdc_init := 0
var _threat_axes: Dictionary = {}      # protected Ship -> smoothed world threat Vector3
var _wing_pairs: Array = []            # [[leader: Ship, wingman: Ship], ...]
var _wing_of: Dictionary = {}          # Ship -> partner Ship
var _wing_role: Dictionary = {}        # Ship -> "leader" | "wingman"
var _ambush_sprung: Dictionary = {}    # stealth Ship -> bool
var _rescue_announced: Dictionary = {} # patient Ship -> last announce key
var _pincer_announce_t := -100.0
var _play_announce_t := -100.0

# Per-replan cached snapshots (eliminates O(N^2) combat_value/pdc/rescue recomputations)
var _en_pos := PackedVector3Array()
var _en_val := PackedFloat32Array()
var _en_cond := PackedFloat32Array()
var _en_pdc := PackedInt32Array()
var _en_threat_w := PackedFloat32Array()
var _en_idx: Dictionary = {}
var _own_idx: Dictionary = {}
var _own_cond := PackedFloat32Array()
var _own_pdc := PackedInt32Array()
var _own_drive := PackedFloat32Array()
var _own_crippled := PackedByteArray()
var _own_rescue := PackedByteArray()
var _etorp_pos := PackedVector3Array()
var _etorp_vel := PackedVector3Array()
var _etorp_tgt: Array = []
var _replan_own_torps := 0
var _replan_en_torps := 0
var _replan_own_reach := 0.0
var _replan_en_reach := 0.0


func _init(p_battle: Node, p_faction: String, p_team_id := -1) -> void:
	battle = p_battle
	faction = p_faction
	faction_id = p_team_id if p_team_id >= 0 else (0 if faction == ShipDefs.FACTION_MCRN else 1)
	doctrine = DOCTRINE.get(faction, DOCTRINE["UNN"])
	tactics = FleetTactics.new(faction)
	pdc_net = PdcNetwork.new(faction, faction_id)
	play = tactics.active_play
	_salvo_timer = randf_range(8.0, 14.0)
	_timer = 0.5 * faction_id   # the two fleets replan on different ticks
	_set_axis(axis)


func _set_axis(a: Vector3) -> void:
	axis = a
	var u := Vector3.UP - axis * axis.dot(Vector3.UP)
	_cached_up = u.normalized() if u.length_squared() > 1e-4 else Vector3.BACK
	var z := -axis
	var x := _cached_up.cross(z).normalized()
	_cached_frame = Basis(x, _cached_up, z)
	_cached_frame_inv = _cached_frame.transposed()


func up() -> Vector3:
	return _cached_up


## Fleet frame: -Z toward the enemy, +Y fleet up, +X right.
func frame() -> Basis:
	return _cached_frame


func own_ships() -> Array:
	return battle.index.live[faction_id]


func enemy_ships() -> Array:
	return battle.index.seen[1 - faction_id]


func update(dt: float) -> void:
	_salvo_timer -= dt
	_flank_timer -= dt

	# Stage 1 (runs 1 tick after Stage 0): assign wingmen, orders, and ToT salvos.
	if _replan_stage == 1:
		_replan_stage = 0
		var own := own_ships()
		var enemies := enemy_ships()
		if own.is_empty() or enemies.is_empty():
			return
		# Refresh index map in case a ship died between tick T and T+1.
		var valid_cache := own.size() == _own_cond.size() and enemies.size() == _en_pos.size()
		if not valid_cache:
			_cache_and_gather_state(own, enemies, _replan_dist)
		_update_wingmen(own)
		_assign_targets(own)

		if _flank_timer <= 0.0:
			_flank_timer = randf_range(30.0, 50.0)
			_flank_flip = -_flank_flip
			if phase == "engage" and play == "pincer" and not _wing_pairs.is_empty() and battle.time - _pincer_announce_t > 55.0:
				var pair: Array = _wing_pairs[0]
				var tgt: Ship = _assigned.get(pair[0], priority_target)
				if tgt != null and not tgt.gone():
					_pincer_announce_t = battle.time
					var side_nm := "starboard-dorsal" if _flank_flip > 0.0 else "port-ventral"
					_announce("Hammer & Anvil — %s and %s reversing onto %s pincer on %s" % [
						pair[0].ship_name, pair[1].ship_name, side_nm, tgt.ship_name])

		_assign_orders(own, enemies, _replan_dist)

		if phase == "engage" and _salvo_timer <= 0.0 and not targets.is_empty():
			var cfg := tactics.config()
			var period_mult: float = float(doctrine.salvo_period) * float(cfg.salvo_period)
			_salvo_timer = randf_range(18.0, 28.0) / sqrt(float(targets.size())) * period_mult
			_plan_salvo(own, enemies, targets[_salvo_next % targets.size()])
			_salvo_next += 1
		return

	_timer -= dt
	if _timer > 0.0:
		if pdc_net.clusters.is_empty():
			var own_init := own_ships()
			if not own_init.is_empty():
				pdc_net.refresh(own_init, flagship, _own_rescue, battle.torpedoes)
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
	var dist := to_enemy.length()
	if dist > 1.0:
		_set_axis(to_enemy / dist)
	_replan_dist = dist

	# Single-pass stat cache for own ships, enemy ships, gun reach, and live enemy torpedoes.
	var state := _cache_and_gather_state(own, enemies, dist)

	# Flagship: biggest healthy hull that can still maneuver.
	var prev_flag := flagship
	var best_v := -1.0
	for i in own.size():
		var s: Ship = own[i]
		var v: float = s.length * (0.3 + _own_cond[i]) * (0.1 + _own_drive[i])
		if v > best_v:
			best_v = v
			flagship = s
	if prev_flag != null and flagship != prev_flag:
		var why := "damaged"
		if prev_flag.is_out():
			why = "lost"
		elif prev_flag.reactor_scrammed:
			why = "reactor SCRAMmed"
		elif _is_crippled(prev_flag):
			why = "crippled and falling back"
			prev_flag.set_meta("withdrawn", true)
		_announce("%s %s — %s takes command of the fleet" % [prev_flag.ship_name, why, flagship.ship_name])

	pdc_net.refresh(own, flagship, _own_rescue, battle.torpedoes)

	var new_phase := "approach" if dist > ENGAGE_RANGE else "engage"
	var entered_engage := false
	if new_phase != phase:
		phase = new_phase
		if phase == "engage":
			entered_engage = true

	# Evaluate neural fleet doctrine once entering weapons range (or if stealth
	# ambush staging applies during late approach).
	var play_changed := false
	if phase == "engage" or (state.hidden_stealth > 0 and dist < ENGAGE_RANGE * 1.25):
		play_changed = tactics.evaluate_play(state, battle.time)
		play = tactics.active_play

	if entered_engage:
		if play == "ambush" and battle.time - _play_announce_t < 15.0:
			_announce("entering weapons range — main line engaging to hold enemy attention for stealth ambush")
		else:
			_announce("entering weapons range — %s" % FleetTactics.play_announcement(play, faction, state.enemy_pdc_deg))
		_play_announce_t = battle.time
	elif play_changed and battle.time - _play_announce_t > 14.0:
		_announce(FleetTactics.play_announcement(play, faction, state.enemy_pdc_deg))
		_play_announce_t = battle.time

	_choose_targets(own, enemies)
	# Defer order assignment & salvo planning to the next physics tick (16 ms) to halve peak cmd spike.
	_replan_stage = 1


func _cache_and_gather_state(own: Array, enemies: Array, dist: float) -> Dictionary:
	var own_n_i := own.size()
	var en_n_i := enemies.size()
	_own_idx.clear()
	_own_cond.resize(own_n_i)
	_own_pdc.resize(own_n_i)
	_own_drive.resize(own_n_i)
	_own_crippled.resize(own_n_i)
	_own_rescue.resize(own_n_i)

	var own_val := 0.0
	var own_cond_sum := 0.0
	var own_pdc_sum := 0
	var own_torps := 0
	var hidden_stealth := 0
	var strike_avail := 0
	var crippled_n := 0
	var incoming_torps := 0
	var own_guns: Array = []
	var own_gun_dps := 0.0

	# efficiency() already checks functional() and returns zero only for a
	# disabled module. Reuse that result for both fleets below.
	for i in own_n_i:
		var sh: Ship = own[i]
		_own_idx[sh] = i
		var cond := sh.condition()
		var drv := sh.drive_capability()
		var w_sum := 0.0
		var has_w := sh.torpedoes_left > 0 and not sh.tubes.is_empty()
		for r in sh.railguns:
			var eff := r.module.efficiency()
			w_sum += 2.0 * eff
			if eff > 0.0:
				has_w = true
				var dps := r.dmg / r.reload
				own_guns.append([r.max_range, dps])
				own_gun_dps += dps
		var pdc_c := 0
		for p in sh.pdcs:
			var eff := p.module.efficiency()
			w_sum += 0.3 * eff
			if eff > 0.0 and p.ammo > 0:
				pdc_c += 1
				has_w = true
		w_sum += minf(float(sh.torpedoes_left), 12.0) * 0.25
		var cval := (cond * 0.5 + 0.5) * w_sum * (sh.length * 0.01 + 0.5)

		_own_cond[i] = cond
		_own_pdc[i] = pdc_c
		_own_drive[i] = drv
		var crip := cond < 0.3 or not has_w or drv < 0.15
		var resc := crip or sh.reactor_scrammed or _has_critical_joint(sh)
		_own_crippled[i] = 1 if crip else 0
		_own_rescue[i] = 1 if resc else 0
		own_val += cval
		own_cond_sum += cond
		own_pdc_sum += pdc_c
		own_torps += sh.torpedoes_left
		incoming_torps += sh.incoming
		if sh.stealth_range > 0.0 and sh.hidden and not _ambush_sprung.get(sh, false):
			hidden_stealth += 1
		if resc:
			crippled_n += 1
		elif sh.role == "strike":
			strike_avail += 1

	_en_idx.clear()
	_en_pos.resize(en_n_i)
	_en_val.resize(en_n_i)
	_en_cond.resize(en_n_i)
	_en_pdc.resize(en_n_i)
	_en_threat_w.resize(en_n_i)

	var en_val_sum := 0.0
	var en_cond_sum := 0.0
	var en_pdc_sum := 0
	var en_torps := 0
	var en_guns: Array = []
	var en_gun_dps := 0.0

	# Single fused pass over enemy ships: computes position, combat_value, PDC count, and gun_reach!
	for i in en_n_i:
		var es: Ship = enemies[i]
		_en_idx[es] = i
		var ec := es.condition()
		var w_sum := 0.0
		for r in es.railguns:
			var eff := r.module.efficiency()
			w_sum += 2.0 * eff
			if eff > 0.0:
				var dps := r.dmg / r.reload
				en_guns.append([r.max_range, dps])
				en_gun_dps += dps
		var ep := 0
		for p in es.pdcs:
			var eff := p.module.efficiency()
			w_sum += 0.3 * eff
			if eff > 0.0 and p.ammo > 0:
				ep += 1
		w_sum += minf(float(es.torpedoes_left), 12.0) * 0.25
		var ev := (ec * 0.5 + 0.5) * w_sum * (es.length * 0.01 + 0.5)

		_en_pos[i] = es.position
		_en_val[i] = ev
		_en_cond[i] = ec
		_en_pdc[i] = ep
		_en_threat_w[i] = 0.45 + ev * 0.08
		en_val_sum += ev
		en_cond_sum += ec
		en_pdc_sum += ep
		en_torps += es.torpedoes_left

	# Snapshot initial fleet magazines & enemy PDC density once on first replan.
	if _own_torps_init <= 0:
		_own_torps_init = maxi(own_torps, 1)
	if _enemy_torps_init <= 0:
		_enemy_torps_init = maxi(en_torps, 1)
	if _enemy_pdc_init <= 0:
		_enemy_pdc_init = maxi(en_pdc_sum, 1)

	# Pre-filter alive enemy torpedoes once for all threat-axis computations this replan.
	var b_torps: Array = battle.torpedoes
	var tmax := b_torps.size()
	_etorp_pos.resize(tmax)
	_etorp_vel.resize(tmax)
	_etorp_tgt.clear()
	var tn := 0
	for t in b_torps:
		var tp: Torpedo = t
		if tp.alive and tp.faction_id != faction_id:
			_etorp_pos[tn] = tp.position
			_etorp_vel[tn] = tp.velocity
			_etorp_tgt.append(tp.target)
			tn += 1
	_etorp_pos.resize(tn)
	_etorp_vel.resize(tn)

	_replan_own_torps = own_torps
	_replan_en_torps = en_torps
	_replan_own_reach = _median_gun_reach(own_guns, own_gun_dps)
	_replan_en_reach = _median_gun_reach(en_guns, en_gun_dps)

	var own_n := maxf(float(own_n_i), 1.0)
	var en_n := maxf(float(en_n_i), 1.0)
	var enemy_closing := -(enemy_velocity - own_velocity).dot(axis)
	var en_pdc_deg := clampf(1.0 - float(en_pdc_sum) / maxf(float(_enemy_pdc_init), 1.0), 0.0, 1.0)

	return {
		"is_mcrn": faction == ShipDefs.FACTION_MCRN,
		"own_value": own_val,
		"enemy_value": en_val_sum,
		"own_torps": own_torps,
		"own_torps_max": _own_torps_init,
		"enemy_torps": en_torps,
		"enemy_torps_max": _enemy_torps_init,
		"own_pdc": own_pdc_sum,
		"enemy_pdc": en_pdc_sum,
		"enemy_pdc_init": _enemy_pdc_init,
		"enemy_pdc_deg": en_pdc_deg,
		"own_cond": own_cond_sum / own_n,
		"enemy_cond": en_cond_sum / en_n,
		"dist": dist,
		"own_reach": _replan_own_reach,
		"enemy_reach": _replan_en_reach,
		"hidden_stealth": hidden_stealth,
		"strike_avail": strike_avail,
		"strike_ratio": float(strike_avail) / own_n,
		"incoming_torps": incoming_torps,
		"crippled_ratio": float(crippled_n) / own_n,
		"enemy_closing": enemy_closing,
		"time": battle.time,
	}


static func _median_gun_reach(guns: Array, total: float) -> float:
	if guns.is_empty():
		return 0.0
	var half := total * 0.5
	var acc := 0.0
	# Hundreds of entries share a handful of distinct ranges. Sort only
	# those levels instead of calling a script comparator for every pair.
	if guns.size() >= 16:
		var weights: Dictionary[float, float] = {}
		for g: Array in guns:
			var level: float = g[0]
			weights[level] = weights.get(level, 0.0) + g[1]
		var levels := weights.keys()
		levels.sort()
		for i in range(levels.size() - 1, -1, -1):
			var level: float = levels[i]
			acc += weights[level]
			# At a tie preserve the original order of floating point
			# additions, including the order of equal keys.
			if is_equal_approx(acc, half):
				break
			if acc > half:
				return level
		acc = 0.0
	guns.sort_custom(func(a, b): return a[0] > b[0])
	for g in guns:
		acc += g[1]
		if acc >= half:
			return g[0]
	return 0.0


func _centroid(ships: Array) -> Array:
	var p := Vector3.ZERO
	var v := Vector3.ZERO
	var w := 0.0
	for s in ships:
		var sh: Ship = s
		var m: float = sh.length
		p += sh.position * m
		v += sh.velocity * m
		w += m
	return [p / w, v / w]


func _choose_targets(own: Array, enemies: Array) -> void:
	_scores.clear()
	var ranked: Array = []   # [score, Ship], best first
	var best: Ship = null
	var best_score := -1.0
	var cur_score := -1.0
	for i in enemies.size():
		var s: Ship = enemies[i]
		var d := _en_pos[i].distance_to(own_center)
		var pdc_weak := 1.18 if _en_pdc[i] <= 2 and s.role == "capital" else 1.0
		var score := _en_val[i] * (1.6 - _en_cond[i]) * pdc_weak / (1.0 + d * 0.00004)
		_scores[s] = score
		ranked.append([score, s])
		if score > best_score:
			best_score = score
			best = s
		if s == priority_target:
			cur_score = score
	var lost := priority_target == null or priority_target.gone()
	var dwell_ok: bool = battle.time - _priority_since > 25.0
	if lost or (dwell_ok and best_score > cur_score * 1.35) or best_score > cur_score * 2.5:
		if best != priority_target and best != null:
			_priority_since = battle.time
			if phase == "engage":
				_announce("focus fire on %s" % best.ship_name)
		priority_target = best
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


## Maintains cohesive 2-ship hunter-killer wingman pairs for strike craft and
## roving escorts (preserving existing healthy pairs so ships don't churn).
func _update_wingmen(own: Array) -> void:
	var valid_pairs: Array = []
	var paired := {}
	for pair in _wing_pairs:
		var a: Ship = pair[0]
		var b: Ship = pair[1]
		if a == null or b == null or a.is_out() or b.is_out():
			continue
		if a == flagship or b == flagship:
			continue
		var ia: int = _own_idx.get(a, -1)
		var ib: int = _own_idx.get(b, -1)
		if ia < 0 or ib < 0 or _own_rescue[ia] != 0 or _own_rescue[ib] != 0:
			continue
		valid_pairs.append([a, b])
		paired[a] = true
		paired[b] = true

	# Pair remaining strike craft first (matching stealth status & class), then
	# roving escorts (keeping at least 1 escort un-paired for flagship screen).
	var free_strike: Array[Ship] = []
	var free_escort: Array[Ship] = []
	for i in own.size():
		var sh: Ship = own[i]
		if paired.has(sh) or sh == flagship or _own_rescue[i] != 0:
			continue
		if sh.role == "strike":
			free_strike.append(sh)
		elif sh.role == "escort":
			free_escort.append(sh)

	_pair_pool(free_strike, valid_pairs, paired)
	# Reserve the first unpaired escort for core flagship screening; pair surplus escorts.
	if free_escort.size() >= 3:
		_pair_pool(free_escort.slice(1), valid_pairs, paired)

	_wing_pairs = valid_pairs
	_wing_of.clear()
	_wing_role.clear()
	for pair in _wing_pairs:
		var l: Ship = pair[0]
		var w: Ship = pair[1]
		_wing_of[l] = w
		_wing_of[w] = l
		_wing_role[l] = "leader"
		_wing_role[w] = "wingman"


func _pair_pool(pool: Array[Ship], out_pairs: Array, paired: Dictionary) -> void:
	var used := {}
	for i in pool.size():
		var a: Ship = pool[i]
		if used.has(a):
			continue
		var best_b: Ship = null
		var best_cost := INF
		var a_stealth := a.stealth_range > 0.0
		var apos := a.position
		for j in range(i + 1, pool.size()):
			var b: Ship = pool[j]
			if used.has(b):
				continue
			var cost := apos.distance_to(b.position)
			if a_stealth != (b.stealth_range > 0.0):
				cost += 80000.0
			elif a.class_id != b.class_id:
				cost += 12000.0
			if cost < best_cost:
				best_cost = cost
				best_b = b
		if best_b != null and best_cost < 65000.0:
			# Healthier / slightly higher condition ship leads the element.
			var leader := a if a.condition() >= best_b.condition() else best_b
			var wing := best_b if leader == a else a
			out_pairs.append([leader, wing])
			used[a] = true
			used[best_b] = true
			paired[a] = true
			paired[best_b] = true


## Splits the fleet across `targets` in balanced groups while keeping 2-ship
## hunter-killer elements focused on the exact same target.
func _assign_targets(own: Array) -> void:
	var cap := ceili(own.size() / float(targets.size()))
	var count := {}
	var prev := _assigned
	_assigned = {}
	var free: Array = []

	for s in own:
		var ship: Ship = s
		if _wing_role.get(ship, "") == "wingman":
			continue   # assigned with leader below
		var t: Ship = prev.get(ship)
		if t != null and targets.has(t) and count.get(t, 0) < cap:
			_assigned[ship] = t
			count[t] = count.get(t, 0) + 1
		else:
			free.append(ship)

	for s in free:
		var ship: Ship = s
		var spos := ship.position
		var pick: Ship = null
		var pick_v := -1.0
		for t in targets:
			if count.get(t, 0) >= cap:
				continue
			var v: float = _scores.get(t, 1.0) / (1.0 + spos.distance_to(t.position) * 0.00004)
			if v > pick_v:
				pick_v = v
				pick = t
		if pick == null:
			pick = priority_target
		_assigned[ship] = pick
		count[pick] = count.get(pick, 0) + 1

	# Lock every wingman onto its leader's target for coordinated hunter-killer focus.
	for pair in _wing_pairs:
		var l: Ship = pair[0]
		var w: Ship = pair[1]
		var lt: Ship = _assigned.get(l, priority_target)
		_assigned[w] = lt


## The range beyond which half a fleet's railgun firepower (damage per
## second of its working guns) can't reach; 0 without guns.
static func gun_reach(ships: Array) -> float:
	var guns: Array = []   # [range, dmg/s]
	var total := 0.0
	for s in ships:
		for r: Railgun in s.railguns:
			if r.operational():
				var dps := r.dmg / r.reload
				guns.append([r.max_range, dps])
				total += dps
	return _median_gun_reach(guns, total)


func _torp_range() -> float:
	return TORP_RANGE * float(ShipDefs.FACTION_TECH[faction].torp_range)


func _assign_orders(own: Array, _enemies: Array, fleet_dist: float) -> void:
	var fr := _cached_frame
	var fr_inv := _cached_frame_inv
	var cfg := tactics.config()
	var knife := _replan_own_torps < 4
	var brawl := knife and _replan_en_torps < 4
	if phase == "engage":
		if brawl and not _brawl_announced:
			_brawl_announced = true
			_knife_announced = true
			_announce("both fleets out of torpedoes — closing to point-blank, PDCs on the enemy hull")
		elif knife and not _knife_announced:
			_knife_announced = true
			_announce("torpedoes expended — closing to knife-fight range")

	var eff_play := "brawl" if brawl else ("approach" if phase == "approach" else play)
	var aggro: float = 0.95 if brawl else float(cfg.aggression)

	var cap_range: float = 2800.0 if brawl else (8000.0 if knife else float(cfg.cap_range))
	var esc_range: float = 2400.0 if brawl else (5000.0 if knife else float(cfg.esc_range))
	var strike_range: float = 2000.0 if brawl else (3500.0 if knife else float(cfg.strike_range))

	hold_range = 0.0
	var enemy_reach := _replan_en_reach
	if not knife and (play == "standoff" or (doctrine.standoff and play in ["phalanx", "withdraw_screen"])):
		hold_range = clampf(enemy_reach + STANDOFF_MARGIN, cap_range, _torp_range() * 0.82)
		cap_range = hold_range
		if play == "standoff":
			strike_range = clampf(hold_range * 0.85, 11000.0, _torp_range() * 0.78)

	# 1. Refresh smooth live threat axes for capitals and ships needing rescue.
	var capitals: Array[Ship] = []
	var patients: Array[Ship] = []
	var escorts: Array[Ship] = []
	var escort_idx: PackedInt32Array = PackedInt32Array()
	for i in own.size():
		var sh: Ship = own[i]
		var resc := _own_rescue[i] != 0
		if sh.role == "capital" or sh == flagship:
			capitals.append(sh)
		if resc and sh.breach_timer < 0.0:
			patients.append(sh)
		if sh.role == "escort" and sh != flagship and not resc:
			escorts.append(sh)
			escort_idx.append(i)
	if patients.size() > 1:
		patients.sort_custom(func(a: Ship, b: Ship): return a.length > b.length)

	var protected_set := {}
	for c in capitals:
		protected_set[c] = true
	for p in patients:
		protected_set[p] = true
	for p in protected_set.keys():
		var sh: Ship = p
		var prev_ax: Vector3 = _threat_axes.get(sh, axis)
		_threat_axes[sh] = FleetTactics.compute_threat_axis_fast(
			sh, _en_pos, _en_threat_w, _etorp_pos, _etorp_vel, _etorp_tgt, axis, prev_ax)
	var flag_threat: Vector3 = _threat_axes.get(flagship, axis) if flagship != null else axis

	# 2. Assign rescue-cover escorts for any crippled, scrammed, or structurally
	#    critical ship (one healthy PDC-capable escort per patient).
	var flag_oi: int = _own_idx.get(flagship, -1) if flagship != null else -1
	var flag_rescued := flag_oi >= 0 and _own_rescue[flag_oi] != 0
	var cover_map: Dictionary = {}    # escort Ship -> patient Ship
	var cover_count: Dictionary = {}  # patient Ship -> count assigned
	for patient in patients:
		var best_esc: Ship = null
		var best_score := -1e9
		var ppos := patient.position
		for ei in escorts.size():
			var esc: Ship = escorts[ei]
			if cover_map.has(esc):
				continue
			if escorts.size() - cover_map.size() <= 1 and flagship != null and not flag_rescued and patient != flagship:
				continue
			var oi := escort_idx[ei]
			var d := esc.position.distance_to(ppos)
			var sc := float(_own_pdc[oi]) * 3.0 + _own_cond[oi] * 4.0 - d * 0.0002
			if sc > best_score:
				best_score = sc
				best_esc = esc
		if best_esc != null:
			cover_map[best_esc] = patient
			cover_count[patient] = cover_count.get(patient, 0) + 1
			var reason := "reactor SCRAM" if patient.reactor_scrammed else (
				"critical hull stress" if _has_critical_joint(patient) else "heavy damage")
			var key := "%s|%s" % [best_esc.ship_name, reason]
			if _rescue_announced.get(patient, "") != key:
				_rescue_announced[patient] = key
				_announce("%s %s — %s interposing on threat axis to screen fire and torpedoes" % [
					patient.ship_name, reason, best_esc.ship_name])

	# Determine how many non-rescue escorts stay in the overlapping PDC umbrella.
	var avail_esc := escorts.size() - cover_map.size()
	var screen_quota := avail_esc
	if phase == "engage" and not brawl:
		var share: float = float(cfg.screen_share)
		if hold_range > 0.0:
			share = maxf(share, 0.8)
		screen_quota = clampi(int(roundf(float(avail_esc) * share)), mini(1, avail_esc), avail_esc)

	# 3. Assign per-ship orders (leaders before wingmen so pairs stay locked).
	var leader_orders: Dictionary = {}     # leader Ship -> Dictionary
	var screen_slots_used: Dictionary = {} # capital Ship -> int
	var esc_screened := 0
	var esc_roving := 0
	var strike_i := 0
	var cover_slots: Dictionary = {}

	var ordered: Array[Ship] = []
	for s in own:
		if _wing_role.get(s, "") != "wingman":
			ordered.append(s)
	for s in own:
		if _wing_role.get(s, "") == "wingman":
			ordered.append(s)

	for ship in ordered:
		var oi: int = _own_idx.get(ship, -1)
		var crippled := _own_crippled[oi] != 0 if oi >= 0 else _is_crippled(ship)
		var tgt: Ship = _assigned.get(ship, priority_target)
		var o: Dictionary = {}
		var is_wingman: bool = _wing_role.get(ship, "") == "wingman"
		var partner: Ship = _wing_of.get(ship, null)

		# --- Case 1: Crippled non-flagship withdraws behind the fleet ---
		if crippled and ship != flagship:
			o = _make_order(ship, "withdraw", "withdraw", {
				"target": tgt,
				"threat_axis": _threat_axes.get(ship, flag_threat),
				"play": eff_play,
				"aggression": 0.1,
				"label": "Withdraw behind %s" % _nm(flagship),
			})
			if not ship.has_meta("withdrawn"):
				ship.set_meta("withdrawn", true)
				_announce("%s is crippled — falling back behind %s" % [ship.ship_name, _nm(flagship)])

		# --- Case 2: Rescue / Covering Screen escort ---
		elif cover_map.has(ship):
			var patient: Ship = cover_map[ship]
			var pt_ax: Vector3 = _threat_axes.get(patient, flag_threat)
			var cidx: int = cover_slots.get(patient, 0)
			cover_slots[patient] = cidx + 1
			var off := FleetTactics.rescue_cover_offset_inv(cidx, pt_ax, fr_inv)
			o = _make_order(ship, "cover", "screen", {
				"protect": patient,
				"offset": off,
				"range": 1300.0,
				"threat_axis": pt_ax,
				"target": tgt,
				"play": eff_play,
				"aggression": 0.35,
				"label": "Cover %s on threat axis" % _nm(patient),
			})

		# --- Case 3: Capitals & Flagship ---
		elif ship.role == "capital" or ship == flagship:
			var cap_ax: Vector3 = _threat_axes.get(ship, flag_threat)
			if phase == "approach":
				o = _make_order(ship, "advance", "advance", {
					"range": maxf(26000.0, hold_range),
					"speed": 480.0 if play != "wolfpack" else 650.0,
					"target": tgt,
					"threat_axis": cap_ax,
					"play": eff_play,
					"aggression": aggro,
					"label": "Advance on enemy fleet (%s)" % FleetTactics.PLAY_LABEL.get(play, play),
				})
			elif play == "standoff" or (play == "withdraw_screen" and not brawl):
				var kite_rng := cap_range if play == "standoff" else maxf(cap_range, 24000.0)
				var kite_side := (-axis + fr.x * (0.25 * _flank_flip)).normalized()
				o = _make_order(ship, "kite", "standoff", {
					"target": tgt,
					"range": kite_rng,
					"side": kite_side,
					"speed": 720.0,
					"threat_axis": cap_ax,
					"play": eff_play,
					"aggression": aggro,
					"label": "Kite %s at %s km (%s)" % [_nm(tgt), _km(kite_rng), FleetTactics.PLAY_LABEL[play]],
				})
			else:
				o = _make_order(ship, "standoff", "standoff", {
					"target": tgt,
					"range": cap_range,
					"speed": 850.0 if play == "wolfpack" else 680.0,
					"threat_axis": cap_ax,
					"play": eff_play,
					"aggression": aggro,
					"label": "Hold %s km line on %s (%s)" % [_km(cap_range), _nm(tgt), FleetTactics.PLAY_LABEL.get(play, play)],
				})

		# --- Case 4: Escorts (dynamic threat-axis PDC umbrella OR roving hunter-killer) ---
		elif ship.role == "escort":
			var should_screen: bool = (phase == "approach") or (esc_screened < screen_quota and not is_wingman)
			if should_screen:
				var prot := _pick_screen_anchor(capitals, screen_slots_used)
				var slot_i: int = screen_slots_used.get(prot, 0)
				screen_slots_used[prot] = slot_i + 1
				var prot_ax: Vector3 = _threat_axes.get(prot, flag_threat)
				var tight := play == "phalanx" or play == "withdraw_screen" or prot.incoming > 0
				var off := FleetTactics.threat_screen_offset_inv(slot_i, prot_ax, fr_inv, tight)
				o = _make_order(ship, "screen", "screen", {
					"protect": prot,
					"offset": off,
					"threat_axis": prot_ax,
					"target": tgt,
					"play": eff_play,
					"aggression": aggro,
					"label": "Threat-axis PDC screen for %s" % _nm(prot),
				})
				esc_screened += 1
			else:
				o = _build_flanker_order(ship, tgt, fr, esc_range, esc_roving, eff_play, aggro,
					is_wingman, partner, leader_orders, fleet_dist)
				esc_roving += 1

		# --- Case 5: Strike Craft (Stealth EMCON Ambush, 3D Pincers, Wolfpack Slashes) ---
		else:
			if ship.stealth_range > 0.0 and not brawl:
				o = _build_stealth_order(ship, tgt, fr, strike_range, strike_i, eff_play, aggro,
					is_wingman, partner, leader_orders, fleet_dist)
			elif phase == "approach":
				var sx := 4500.0 * (1.0 if strike_i % 2 == 0 else -1.0)
				var sy := 850.0 * (1.0 if strike_i % 3 == 0 else -1.0) * (1 + strike_i / 2)
				o = _make_order(ship, "formation", "formation", {
					"anchor": flagship,
					"offset": Vector3(sx, sy, -1500.0),
					"target": tgt,
					"threat_axis": flag_threat,
					"play": eff_play,
					"aggression": aggro,
					"label": "Hold strike wing on %s" % _nm(flagship),
				})
			else:
				o = _build_flanker_order(ship, tgt, fr, strike_range, strike_i, eff_play, aggro,
					is_wingman, partner, leader_orders, fleet_dist)
			strike_i += 1

		# Attach wingman pairing metadata cleanly on both leader & wingman.
		if partner != null and not partner.is_out() and not cover_map.has(ship) and not crippled:
			var role_str: String = _wing_role.get(ship, "leader")
			o["wingman"] = partner
			o["wing_role"] = role_str
			o["wing_offset"] = Vector3(650.0, 220.0, 350.0) if role_str == "wingman" else Vector3.ZERO
			if role_str == "leader":
				leader_orders[ship] = o

		if not o.has("target"):
			o["target"] = tgt
		if ship.ai != null:
			ship.ai.order = o
			ship.ai.commander = self
		ship.set_meta("fleet_order", o.get("label", ""))


func _pick_screen_anchor(capitals: Array[Ship], slots_used: Dictionary) -> Ship:
	if capitals.is_empty():
		return flagship
	var best: Ship = capitals[0]
	var best_score := -1e9
	for c in capitals:
		var used: int = slots_used.get(c, 0)
		var flag_bonus := 1.8 if c == flagship else 1.0
		var threat_bonus := 1.0 + minf(float(c.incoming) * 0.25, 1.5)
		var sc := (c.length * 0.01) * flag_bonus * threat_bonus / float(1 + used)
		if sc > best_score:
			best_score = sc
			best = c
	return best


func _build_flanker_order(ship: Ship, tgt: Ship, fr: Basis, base_range: float, idx: int,
		eff_play: String, aggro: float, is_wingman: bool, partner: Ship,
		leader_orders: Dictionary, _fleet_dist: float) -> Dictionary:
	var rng := maxf(base_range, ship.stealth_range * 1.15 if ship.stealth_range > 0.0 and ship.hidden else base_range)

	if is_wingman and partner != null and leader_orders.has(partner):
		var lo: Dictionary = leader_orders[partner]
		var lside: Vector3 = lo.get("side", fr.x)
		var lman: String = lo.get("maneuver", lo.get("type", "flank"))
		var wside := (lside + fr.y * 0.10 + fr.z * 0.08).normalized()
		var wrng: float = float(lo.get("range", rng)) + 450.0
		return _make_order(ship, lman, "flank", {
			"target": tgt,
			"side": wside,
			"range": wrng,
			"speed": float(lo.get("speed", 1600.0)),
			"threat_axis": _threat_axes.get(flagship, axis),
			"play": eff_play,
			"aggression": aggro,
			"emcon": lo.get("emcon", false),
			"label": "Wingman (%s) on %s" % [_nm(partner), _nm(tgt)],
		})

	var sgn := _flank_flip * (1.0 if idx % 2 == 0 else -1.0)
	var v_sgn := 1.0 if (idx % 3 == 0) else -1.0
	var maneuver := "flank"
	var side: Vector3
	var spd := 1550.0
	var lbl := ""

	match eff_play:
		"pincer":
			maneuver = "pincer"
			side = (fr.x * sgn * 0.85 + fr.y * v_sgn * 0.52 + axis * 0.28).normalized()
			spd = 1750.0
			var quad := "%s-%s" % ["starboard" if sgn > 0.0 else "port", "dorsal" if v_sgn > 0.0 else "ventral"]
			lbl = "3D Pincer (%s) on %s" % [quad, _nm(tgt)]
		"wolfpack", "brawl":
			maneuver = "slash"
			side = (fr.x * sgn * 0.72 + fr.y * v_sgn * 0.35 - axis * 0.30).normalized()
			spd = 1900.0
			lbl = "Wolfpack slashing pass on %s" % _nm(tgt)
		"standoff":
			maneuver = "kite"
			side = (fr.x * sgn * 0.65 + fr.y * v_sgn * 0.25 - axis * 0.72).normalized()
			spd = 1250.0
			lbl = "Standoff skirmish on %s (%s km)" % [_nm(tgt), _km(rng)]
		_:
			maneuver = "flank"
			side = (fr.x * sgn * 0.82 + fr.y * v_sgn * 0.35 - axis * 0.25).normalized()
			spd = 1550.0
			lbl = "Flanking run on %s (%s)" % [_nm(tgt), "starboard" if sgn > 0.0 else "port"]

	return _make_order(ship, maneuver, "standoff" if maneuver == "kite" else "flank", {
		"target": tgt,
		"side": side,
		"range": rng,
		"speed": spd,
		"threat_axis": _threat_axes.get(flagship, axis),
		"play": eff_play,
		"aggression": aggro,
		"label": lbl,
	})


func _build_stealth_order(ship: Ship, tgt: Ship, fr: Basis, strike_range: float, idx: int,
		eff_play: String, aggro: float, is_wingman: bool, partner: Ship,
		leader_orders: Dictionary, fleet_dist: float) -> Dictionary:
	if is_wingman and partner != null and leader_orders.has(partner):
		var lo: Dictionary = leader_orders[partner]
		var l_emcon: bool = lo.get("emcon", false)
		if not l_emcon and not _ambush_sprung.get(ship, false):
			_ambush_sprung[ship] = true
		var lside: Vector3 = lo.get("side", fr.x)
		var wside := (lside + fr.y * 0.10 + fr.z * 0.06).normalized()
		var wrng: float = float(lo.get("range", strike_range)) + 450.0
		return _make_order(ship, "ambush", "flank", {
			"target": tgt,
			"side": wside,
			"range": wrng,
			"speed": 900.0 if l_emcon else 1900.0,
			"emcon": l_emcon,
			"threat_axis": _threat_axes.get(flagship, axis),
			"play": eff_play,
			"aggression": 0.25 if l_emcon else 0.95,
			"label": "EMCON dark drift (wing %s)" % _nm(partner) if l_emcon else "Ambush sprint on %s" % _nm(tgt),
		})

	var sgn := _flank_flip * (1.0 if idx % 2 == 0 else -1.0)
	var v_sgn := 1.0 if (idx % 2 == 0) else -1.0
	var side := (fr.x * sgn * 0.88 + fr.y * v_sgn * 0.44 + axis * 0.18).normalized()

	var sprung: bool = _ambush_sprung.get(ship, false)
	var d_tgt := ship.position.distance_to(tgt.position) if tgt != null else fleet_dist
	var off_axis := 0.0
	if tgt != null and d_tgt > 10.0:
		off_axis = (ship.position - tgt.position).normalized().dot(-axis)

	var can_hold_emcon := ship.hidden and not sprung and eff_play != "wolfpack"
	var ready_to_spring: bool = (
		phase == "engage"
		and tgt != null
		and (
			(d_tgt < ship.stealth_range * 1.65 and off_axis < 0.65)
			or (d_tgt < 22000.0 and tgt.incoming >= 3)
			or fleet_dist < 22000.0
			or battle.time > 120.0
		)
	)
	if can_hold_emcon and ready_to_spring:
		_ambush_sprung[ship] = true
		sprung = true
		can_hold_emcon = false
		_announce("EMCON lifted — %s springing close-range ambush on %s!" % [ship.ship_name, tgt.ship_name])
		_launch_ambush_burst(ship, partner, tgt)
	elif not ship.hidden and phase == "engage":
		sprung = true

	var hold_emcon := can_hold_emcon
	var rng := maxf(ship.stealth_range * 1.18, 12500.0) if hold_emcon else minf(strike_range, 3800.0)
	var lbl := ("EMCON dark drift — ambush %s" % _nm(tgt)) if hold_emcon else ("Ambush strike on %s" % _nm(tgt))

	return _make_order(ship, "ambush", "flank", {
		"target": tgt,
		"side": side,
		"range": rng,
		"speed": 900.0 if hold_emcon else 1900.0,
		"emcon": hold_emcon,
		"threat_axis": _threat_axes.get(flagship, axis),
		"play": eff_play,
		"aggression": 0.20 if hold_emcon else 0.95,
		"label": lbl,
	})


func _launch_ambush_burst(leader: Ship, partner: Ship, tgt: Ship) -> void:
	if tgt == null or tgt.gone():
		return
	var pair: Array = [leader]
	if partner != null and not partner.is_out() and partner.stealth_range > 0.0:
		pair.append(partner)
	var total := 0
	for sh in pair:
		var s: Ship = sh
		if s.is_player and not battle.player_autopilot:
			continue
		if not s.can_launch_torpedo() or s.position.distance_to(tgt.position) > _torp_range():
			continue
		var want := mini(3, s.torpedoes_left - s.torp_queue.size())
		if want > 0:
			total += s.queue_torpedoes(tgt, want, battle.time + 0.2)
	if total > 0:
		salvos += 1


func _make_order(ship: Ship, maneuver: String, fallback_type: String, fields: Dictionary) -> Dictionary:
	var ext := ship.ai != null and (ship.ai is ShipAI or ship.ai.has_method("supports_extended_orders"))
	var o := fields
	o["type"] = maneuver if ext else fallback_type
	o["maneuver"] = maneuver
	return o


func _is_crippled(ship: Ship) -> bool:
	return ship.condition() < 0.3 or not ship.has_weapons() or ship.drive_capability() < 0.15


func _has_critical_joint(ship: Ship) -> bool:
	if ship.structure == null:
		return false
	for j in ship.structure.joints:
		if j.hp > 0.0 and j.frac() < JOINT_CRIT_FRAC:
			return true
	return false


func _needs_rescue(ship: Ship) -> bool:
	return _is_crippled(ship) or ship.reactor_scrammed or _has_critical_joint(ship)


func _km(m: float) -> String:
	var km := m * 0.001
	return "%d" % roundi(km) if km >= 10.0 or is_equal_approx(km, roundf(km)) else "%.1f" % km


func _nm(s: Ship) -> String:
	return s.ship_name if s != null else "enemy"


func _plan_salvo(own: Array, enemies: Array, tgt: Ship) -> void:
	if tgt == null or tgt.gone():
		return
	var ti: int = _en_idx.get(tgt, -1)
	var defense := float(_en_pdc[ti] if ti >= 0 else tgt.functional_pdc_count())
	var tpos := tgt.position
	var screen_r2 := 5500.0 * 5500.0
	for i in enemies.size():
		if i != ti and _en_pos[i].distance_squared_to(tpos) < screen_r2:
			defense += float(_en_pdc[i]) * 0.5
	defense += tgt.ecm_strength() * 2.5

	var cfg := tactics.config()
	var size: float = float(doctrine.salvo_size) * float(cfg.salvo_size)
	var needed := clampi(int(ceil(defense * 0.6 * size)) + 2, 3, int(18 * size))

	var primary_shooters: Array[Ship] = []
	var bonus_flankers: Array[Ship] = []
	var tr2 := _torp_range()
	tr2 *= tr2
	for s in own:
		var sh: Ship = s
		if sh.is_player and not battle.player_autopilot:
			continue
		if sh.ai != null and sh.ai.order.get("emcon", false):
			continue
		var avail := sh.torpedoes_left - sh.torp_queue.size()
		if avail <= 0 or sh.tubes.is_empty():
			continue
		if sh.position.distance_squared_to(tpos) > tr2:
			continue
		if sh.station_factor("gunner") <= 0.0:
			continue
		if _assigned.get(sh) == tgt:
			primary_shooters.append(sh)
		elif avail >= 4:
			bonus_flankers.append(sh)

	var shooters: Array[Ship] = primary_shooters.duplicate()
	if not shooters.is_empty() and not bonus_flankers.is_empty():
		var added := 0
		for bf in bonus_flankers:
			if added >= 2:
				break
			var bdir := (bf.position - tpos).normalized()
			var fresh := true
			for ps in shooters:
				if (ps.position - tpos).normalized().dot(bdir) > 0.72:
					fresh = false
					break
			if fresh:
				shooters.append(bf)
				added += 1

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

	if assigned <= 0:
		return

	var active_shooters: Array[Ship] = []
	for k in counts.keys():
		active_shooters.append(k)
	var bearings := FleetTactics.distinct_bearings(active_shooters, tgt)

	var use_bait_hammer := defense >= 6.5 and assigned >= 6 and active_shooters.size() >= 2
	if use_bait_hammer:
		_execute_bait_and_hammer(active_shooters, counts, tgt, bearings)
		return

	var flight := {}
	var max_t := 0.0
	for sh in active_shooters:
		var t := FleetTactics.estimate_torp_flight_time(sh, tgt, counts[sh])
		flight[sh] = t
		max_t = maxf(max_t, t)

	var arrival: float = battle.time + max_t + 1.2
	var total := 0
	for sh in active_shooters:
		var launch_at := maxf(battle.time + 0.05, arrival - float(flight[sh]))
		total += sh.queue_torpedoes(tgt, counts[sh], launch_at)

	if total > 0:
		salvos += 1
		var eta := int(roundf(arrival - battle.time))
		var b_word := "bird" if total == 1 else "birds"
		var s_word := "ship" if active_shooters.size() == 1 else "ships"
		if bearings >= 2:
			salvos_multi_axis += 1
			_announce("multi-axis ToT salvo: %d %s on %s across %d bearings (ETA %ds)" % [total, b_word, tgt.ship_name, bearings, eta])
		else:
			_announce("time-on-target salvo: %d %s on %s from %d %s (ETA %ds)" % [total, b_word, tgt.ship_name, active_shooters.size(), s_word, eta])


func _execute_bait_and_hammer(active_shooters: Array[Ship], counts: Dictionary, tgt: Ship, bearings: int) -> void:
	var bait_shooter: Ship = active_shooters[0]
	var best_front := -2.0
	var tpos := tgt.position
	for sh in active_shooters:
		var rel := (sh.position - tpos).normalized()
		var frontness := rel.dot(-axis)
		if frontness > best_front:
			best_front = frontness
			bait_shooter = sh

	var bait_want := mini(clampi(int(counts[bait_shooter]), 2, 3), int(counts[bait_shooter]))
	var bait_rem: int = int(counts[bait_shooter]) - bait_want

	var flight_bait := FleetTactics.estimate_torp_flight_time(bait_shooter, tgt, bait_want)
	var flight_hammer := {}
	var max_hammer := 0.0
	for sh in active_shooters:
		var hcount: int = bait_rem if sh == bait_shooter else int(counts[sh])
		if hcount <= 0:
			continue
		var ft := FleetTactics.estimate_torp_flight_time(sh, tgt, hcount)
		flight_hammer[sh] = ft
		max_hammer = maxf(max_hammer, ft)

	var hammer_arrival: float = battle.time + maxf(max_hammer, flight_bait + BAIT_LEAD_TIME) + 1.2
	var bait_arrival := hammer_arrival - BAIT_LEAD_TIME

	var bait_total := bait_shooter.queue_torpedoes(tgt, bait_want, maxf(battle.time + 0.05, bait_arrival - flight_bait))
	var hammer_total := 0
	for sh in flight_hammer.keys():
		var hcount: int = bait_rem if sh == bait_shooter else int(counts[sh])
		if hcount <= 0:
			continue
		var launch_at := maxf(battle.time + 0.05, hammer_arrival - float(flight_hammer[sh]))
		hammer_total += sh.queue_torpedoes(tgt, hcount, launch_at)

	if bait_total + hammer_total > 0:
		salvos += 1
		salvos_bait_hammer += 1
		if bearings >= 2:
			salvos_multi_axis += 1
		var eta := int(roundf(hammer_arrival - battle.time))
		_announce("bait-and-hammer ToT on %s — %d bait birds ahead of %d-bird off-axis hammer from %d ships (ETA %ds)" % [
			tgt.ship_name, bait_total, hammer_total, active_shooters.size(), eta])


func _announce(text: String) -> void:
	battle.log_event("%s fleet: %s" % [faction, text], 4, null, faction_id)
