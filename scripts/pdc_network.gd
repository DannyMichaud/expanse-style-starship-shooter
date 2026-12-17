class_name PdcNetwork
extends RefCounted
## Local command-ship cooperative PDC network.
##
## Operational command ships (flagship and capital hulls with working CIC and
## sensors; falling back to the largest operational hull if capitals are lost)
## form local datalink clusters. Ships inside datalink range share live PDC
## fire allocation (`torp_uid -> active_mount_count`) and obey the command
## ship's VIP / cover-priority weights, enabling multi-ship salvo spreading,
## crossing-shot screening for allies, and layered outer/terminal handoff.
## Ships whose own CIC/sensors fail, or outside datalink range, degrade cleanly
## to local autonomous defense.

const RANGE_MCRN := 28000.0
const RANGE_UNN := 24000.0
const COVER_POLICIES := ["auto", "flagship", "crippled", "self"]
const POLICY_LABELS := {
	"auto": "AUTO DOCTRINE",
	"flagship": "PROTECT FLAGSHIP",
	"crippled": "COVER CRIPPLED",
	"self": "SELF PRIORITY",
}
const POLICY_SHORT := {
	"auto": "AUTO",
	"flagship": "FLAG",
	"crippled": "RESC",
	"self": "SELF",
}


class Cluster:
	var cmd_ship: Ship
	var faction: String
	var faction_id: int
	var cover_policy: String = "auto"
	var custom_vip: Ship = null
	var primary_vip: Ship = null
	var spread_penalty: float = 2.0
	var ally_pri_scale: float = 1.45
	var vip_weights: Dictionary = {}   # Ship -> float (> 1.0 means prioritized cover)
	var torp_mounts: Dictionary = {}   # int torp_uid -> int active PDC mounts
	var member_count: int = 0
	var _totals: Dictionary = {}       # shared ref to PdcNetwork.torp_totals (no RefCounted cycle!)

	func _init(p_cmd: Ship, p_faction: String, p_fid: int, p_spread: float, p_totals: Dictionary = {}) -> void:
		cmd_ship = p_cmd
		faction = p_faction
		faction_id = p_fid
		spread_penalty = p_spread
		_totals = p_totals

	func vip_weight(s: Ship) -> float:
		return float(vip_weights.get(s, 1.0))

	func claim(uid: int) -> void:
		torp_mounts[uid] = int(torp_mounts.get(uid, 0)) + 1
		_totals[uid] = int(_totals.get(uid, 0)) + 1

	func release(uid: int) -> void:
		var n := int(torp_mounts.get(uid, 0))
		if n <= 0:
			return
		if n == 1:
			torp_mounts.erase(uid)
		else:
			torp_mounts[uid] = n - 1
		var tn := int(_totals.get(uid, 0))
		if tn <= 1:
			_totals.erase(uid)
		else:
			_totals[uid] = tn - 1

	func assigned(uid: int) -> int:
		return int(torp_mounts.get(uid, 0))

	func prune_dead(live_uids: Dictionary) -> void:
		if torp_mounts.is_empty():
			return
		var dead: Array[int] = []
		for uid in torp_mounts:
			if not live_uids.has(uid):
				dead.append(int(uid))
		for uid in dead:
			var cnt := int(torp_mounts[uid])
			torp_mounts.erase(uid)
			var tn := int(_totals.get(uid, 0)) - cnt
			if tn <= 0:
				_totals.erase(uid)
			else:
				_totals[uid] = tn

	func release_all() -> void:
		if torp_mounts.is_empty():
			return
		for uid in torp_mounts:
			var cnt := int(torp_mounts[uid])
			var tn := int(_totals.get(uid, 0)) - cnt
			if tn <= 0:
				_totals.erase(uid)
			else:
				_totals[uid] = tn
		torp_mounts.clear()

	func policy_short() -> String:
		return String(POLICY_SHORT.get(cover_policy, "AUTO"))


var faction: String
var faction_id: int
var datalink_range: float
var datalink_range_sq: float
var spread_penalty: float
var clusters: Array[Cluster] = []
var torp_totals: Dictionary = {}   # int torp_uid -> int total mounts across all clusters
var _by_cmd: Dictionary = {}       # Ship -> Cluster (persistent across refreshes)
var _live_uids: Dictionary = {}    # scratch set for pruning dead torp_mounts
var _cmd_ships: Array[Ship] = []   # scratch array of command ships
var _cmd_pos := PackedVector3Array()


func _init(p_faction: String, p_team_id := -1) -> void:
	faction = p_faction
	faction_id = p_team_id if p_team_id >= 0 else (0 if faction == ShipDefs.FACTION_MCRN else 1)
	match faction:
		ShipDefs.FACTION_LACONIA:
			datalink_range = 14000.0
			spread_penalty = 2.6
		ShipDefs.FACTION_CHORUS:
			datalink_range = 12500.0
			spread_penalty = 2.4
		ShipDefs.FACTION_MCRN:
			datalink_range = RANGE_MCRN
			spread_penalty = 2.2
		ShipDefs.FACTION_JOVIAN:
			datalink_range = 8500.0
			spread_penalty = 1.85
		ShipDefs.FACTION_OUTER:
			datalink_range = 12500.0
			spread_penalty = 2.35
		ShipDefs.FACTION_SOL:
			datalink_range = 10000.0
			spread_penalty = 2.0
		_:
			datalink_range = RANGE_UNN
			spread_penalty = 1.7
	datalink_range_sq = datalink_range * datalink_range


static func can_command(s: Ship) -> bool:
	if s == null or not s.alive or s.derelict or s.reactor_scrammed:
		return false
	var rm := s._mod_reactor
	if rm == null or rm.detached or rm.offline or rm.hp <= 0.0:
		return false
	var cm := s._mod_cic
	if cm != null and cm.efficiency() <= 0.1:
		return false
	var sm := s._mod_sensors
	if sm != null and sm.efficiency() <= 0.1:
		return false
	return true


static func can_link(s: Ship) -> bool:
	if s == null or not s.alive or s.derelict or s.reactor_scrammed:
		return false
	var rm := s._mod_reactor
	if rm == null or rm.detached or rm.offline or rm.hp <= 0.0:
		return false
	var sm := s._mod_sensors
	if sm != null and sm.efficiency() <= 0.1:
		return false
	var cm := s._mod_cic
	if cm != null and cm.efficiency() <= 0.05:
		return false
	return true


## Rebuilds local command-ship clusters, datalink membership, and VIP weights.
## Preserves persistent Cluster objects per command ship so active fire claims
## and command policies carry smoothly across refreshes.
func refresh(own: Array, flagship: Ship, own_rescue: PackedByteArray, torps: Array) -> void:
	_cmd_ships.clear()
	for s in own:
		var sh: Ship = s
		if (sh.role == "capital" or sh == flagship) and can_command(sh):
			_cmd_ships.append(sh)
	if _cmd_ships.is_empty():
		# No capital/flagship CIC online: largest operational ship acts as local lead.
		var best: Ship = null
		var best_len := -1.0
		for s in own:
			var sh: Ship = s
			if can_command(sh) and sh.length > best_len:
				best_len = sh.length
				best = sh
		if best != null:
			_cmd_ships.append(best)

	# Drop clusters whose command ship is no longer able to command.
	if not _by_cmd.is_empty():
		var cmd_set: Dictionary = {}
		for cs in _cmd_ships:
			cmd_set[cs] = true
		var stale: Array[Ship] = []
		for cmd_s in _by_cmd:
			var sh: Ship = cmd_s
			if not cmd_set.has(sh):
				stale.append(sh)
		for sh in stale:
			var old_cl: Cluster = _by_cmd[sh]
			old_cl.release_all()
			_by_cmd.erase(sh)

	clusters.clear()
	var n_cmd := _cmd_ships.size()
	_cmd_pos.resize(n_cmd)
	var any_mounts := false
	for ci in n_cmd:
		var cmd_s: Ship = _cmd_ships[ci]
		_cmd_pos[ci] = cmd_s.sim_pos
		var cl: Cluster = _by_cmd.get(cmd_s, null)
		if cl == null:
			cl = Cluster.new(cmd_s, faction, faction_id, spread_penalty, torp_totals)
			_by_cmd[cmd_s] = cl
		cl.member_count = 0
		cl.vip_weights.clear()
		cl.primary_vip = null
		cl.ally_pri_scale = 1.80 if cl.cover_policy == "self" else 1.45
		if cl.custom_vip != null and (cl.custom_vip.is_out() or cl.custom_vip.faction_id != faction_id):
			cl.custom_vip = null
		if not cl.torp_mounts.is_empty():
			any_mounts = true
		clusters.append(cl)

	# Prune stale torpedo UIDs only if any cluster currently holds claims.
	if any_mounts:
		_live_uids.clear()
		for t in torps:
			var tp: Torpedo = t
			if tp.alive and tp.faction_id != faction_id:
				_live_uids[tp.uid] = true
		for cl in clusters:
			cl.prune_dead(_live_uids)

	# Assign each own ship to its nearest operational command ship within range.
	var own_n := own.size()
	var has_rescue := own_rescue.size() == own_n
	var use_native := own_n * n_cmd >= 256 and OS.get_environment("FLIP_NO_NATIVE") != "1" \
		and ClassDB.class_exists(&"FleetBroadphase") and ClassDB.class_has_method(&"FleetBroadphase", &"pdc_net_assign")
	if use_native:
		var o_pos := PackedVector3Array(); o_pos.resize(own_n)
		var o_link := PackedInt32Array(); o_link.resize(own_n)
		var own_idx_map: Dictionary = {}
		for i in own_n:
			var sh: Ship = own[i]
			o_pos[i] = sh.sim_pos
			o_link[i] = 1 if can_link(sh) else 0
			own_idx_map[sh] = i
		var c_idx := PackedInt32Array(); c_idx.resize(n_cmd)
		for ci in n_cmd:
			c_idx[ci] = int(own_idx_map.get(_cmd_ships[ci], -1))
		var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_net_assign",
			o_pos, o_link, _cmd_pos, c_idx, datalink_range_sq)
		if res is PackedInt32Array and (res as PackedInt32Array).size() == own_n:
			var picks: PackedInt32Array = res
			for i in own_n:
				var sh: Ship = own[i]
				var best_ci := picks[i]
				if best_ci < 0:
					sh.pdc_net_node = null
					continue
				var cl: Cluster = clusters[best_ci]
				sh.pdc_net_node = cl
				cl.member_count += 1
				var is_rescue := has_rescue and own_rescue[i] != 0
				var w := _compute_vip_weight(sh, cl, flagship, is_rescue)
				if w > 1.001:
					cl.vip_weights[sh] = w
		else:
			use_native = false
	if not use_native:
		for i in own_n:
			var sh: Ship = own[i]
			if n_cmd == 0 or not can_link(sh):
				sh.pdc_net_node = null
				continue
			var best_ci := -1
			var best_d2 := datalink_range_sq
			var spos := sh.sim_pos
			for ci in n_cmd:
				if _cmd_ships[ci] == sh:
					best_ci = ci
					best_d2 = 0.0
					break
				var d2 := spos.distance_squared_to(_cmd_pos[ci])
				if d2 <= best_d2:
					best_d2 = d2
					best_ci = ci
			if best_ci < 0:
				sh.pdc_net_node = null
				continue
			var cl: Cluster = clusters[best_ci]
			sh.pdc_net_node = cl
			cl.member_count += 1
			var is_rescue := has_rescue and own_rescue[i] != 0
			var w := _compute_vip_weight(sh, cl, flagship, is_rescue)
			if w > 1.001:
				cl.vip_weights[sh] = w

	# Pick primary VIP label per cluster for HUD readouts.
	for cl in clusters:
		if cl.custom_vip != null:
			cl.primary_vip = cl.custom_vip
		else:
			var best_v: Ship = null
			var best_w := 1.15
			for s in cl.vip_weights:
				var w: float = float(cl.vip_weights[s])
				if w > best_w:
					best_w = w
					best_v = s
			cl.primary_vip = best_v


func _compute_vip_weight(s: Ship, cl: Cluster, flagship: Ship, is_rescue: bool) -> float:
	var w := 1.0
	match cl.cover_policy:
		"flagship":
			if s == flagship or s == cl.cmd_ship:
				w = 1.85
			elif s.role == "capital":
				w = 1.35
			elif is_rescue:
				w = 1.15
		"crippled":
			if is_rescue:
				w = 1.85
			elif s == flagship or s == cl.cmd_ship:
				w = 1.25
		"self":
			w = 1.0
		_:   # "auto": adaptive Expanse command doctrine
			if s == flagship:
				w = 1.55
			elif s == cl.cmd_ship:
				w = 1.45
			elif s.role == "capital":
				w = 1.25
			if is_rescue:
				w = maxf(w, 1.42)
			# Salvo saturation surge: rally surrounding PDCs onto any ship under heavy fire.
			if s.incoming >= 5:
				w += minf(0.32, 0.16 + float(s.incoming - 4) * 0.03)
	if cl.custom_vip == s:
		w = maxf(w, 1.55 if cl.cover_policy == "self" else 1.95)
	return w


## Returns the cluster governing `ship` (falling back to the fleet's primary cluster).
func cluster_for(ship: Ship) -> Cluster:
	if ship != null and ship.pdc_net_node != null:
		return ship.pdc_net_node
	return clusters[0] if not clusters.is_empty() else null


## Designates `vip` as the priority cover VIP on `ship`'s local command network.
func set_custom_vip(ship: Ship, vip: Ship) -> String:
	var cl := cluster_for(ship)
	if cl == null:
		return "PDC NET OFFLINE — no command ship in datalink range"
	if vip == null or vip.is_out() or vip.faction_id != faction_id:
		return ""
	cl.custom_vip = vip
	cl.primary_vip = vip
	cl.vip_weights[vip] = maxf(cl.vip_weight(vip), 1.55 if cl.cover_policy == "self" else 1.95)
	return "PDC NET [%s]: Priority VIP -> %s" % [short_name(cl.cmd_ship), vip.ship_name]


## Cycles the cover priority policy on `ship`'s local command network (and clears
## an active custom VIP if one was set).
func cycle_cover_policy(ship: Ship, flagship: Ship) -> String:
	var cl := cluster_for(ship)
	if cl == null:
		return "PDC NET OFFLINE — no command ship in datalink range"
	if cl.custom_vip != null:
		var old_vip := cl.custom_vip.ship_name
		cl.custom_vip = null
		return "PDC NET [%s]: Cleared VIP %s (%s)" % [short_name(cl.cmd_ship), old_vip, POLICY_LABELS.get(cl.cover_policy, "AUTO")]
	var idx := COVER_POLICIES.find(cl.cover_policy)
	cl.cover_policy = COVER_POLICIES[(idx + 1) % COVER_POLICIES.size()]
	cl.ally_pri_scale = 1.80 if cl.cover_policy == "self" else 1.45
	# Recompute weights immediately for current cluster members.
	for s in cl.vip_weights.keys():
		var sh: Ship = s
		if sh.is_out():
			cl.vip_weights.erase(sh)
	if flagship != null and not flagship.is_out() and flagship.pdc_net_node == cl:
		var fw := _compute_vip_weight(flagship, cl, flagship, false)
		if fw > 1.001:
			cl.vip_weights[flagship] = fw
	if cl.cmd_ship != null and not cl.cmd_ship.is_out():
		var cw := _compute_vip_weight(cl.cmd_ship, cl, flagship, false)
		if cw > 1.001:
			cl.vip_weights[cl.cmd_ship] = cw
	return "PDC NET [%s]: Cover policy -> %s" % [short_name(cl.cmd_ship), POLICY_LABELS.get(cl.cover_policy, "AUTO")]


static func short_name(s: Ship) -> String:
	if s == null:
		return "LOCAL"
	var nm := s.ship_name
	var sp := nm.find(" ")
	if sp >= 0 and sp + 1 < nm.length():
		nm = nm.substr(sp + 1)
	return nm.substr(0, 8).to_upper()


## Target-true threat priority score (lower = more urgent, INF = ignore).
## Scores torpedoes by actual closing rate & ETA to their real target rather
## than closing rate to `shooter`, allowing screening escorts to intercept
## crossing/receding missiles bound for friendly ships and VIPs, with layered
## outer-ring / inner-terminal handoff when networked.
static func score_threat(shooter: Ship, tp: Torpedo, pos: Vector3, vel: Vector3, rel: Vector3, d: float, use_network: bool) -> float:
	if tp.target == shooter:
		var rv := tp.velocity - vel
		var closing := -rv.dot(rel) / maxf(d, 1.0)
		var tgo := d / maxf(closing, 100.0)
		# Layered umbrella: under networked defense, the targeted ship prioritizes
		# terminal leakers (< 2.5 km) while outer escorts thin the incoming wave.
		if use_network and d < 2500.0:
			tgo *= 0.85
		return tgo

	var victim: Ship = tp.target
	if victim != null and not victim.is_out() and victim.faction_id == shooter.faction_id:
		var vrel := tp.sim_pos - victim.sim_pos
		var vd2 := vrel.length_squared()
		var vd := sqrt(vd2)
		var vrv := tp.velocity - victim.velocity
		var vclosing := -vrv.dot(vrel) / maxf(vd, 1.0)
		if vclosing <= 0.0:
			# Torpedo has already missed/overshot its friendly target; only shoot if closing on us.
			var sclosing := -(tp.velocity - vel).dot(rel) / maxf(d, 1.0)
			if sclosing <= 0.0:
				return INF
			return (d / maxf(sclosing, 100.0)) * 2.2
		var tgo_v := vd / maxf(vclosing, 100.0)
		var factor := 1.8
		if shooter.ai != null and shooter.ai.order.get("protect") == victim:
			factor = 1.08
		if use_network and shooter.pdc_net_node != null:
			var cl: Cluster = shooter.pdc_net_node
			var vw := cl.vip_weight(victim)
			var net_factor := cl.ally_pri_scale / vw
			# Layered umbrella: screening ships prefer mid/outer birds (> 2.2 km from victim).
			if vd > 2200.0:
				net_factor *= 0.90
			factor = minf(factor, net_factor)
		return tgo_v * factor

	# Stray or unguided torpedo: engage only if closing on us.
	var sclosing := -(tp.velocity - vel).dot(rel) / maxf(d, 1.0)
	if sclosing <= 0.0:
		return INF
	return (d / maxf(sclosing, 100.0)) * 2.0
