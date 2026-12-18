class_name NetBattleSync
extends Node
## Authoritative Server-Client Battle Synchronizer.
##
## Server (Net.Role.SERVER):
##   - Spawns Fleet Battle (75v50 UNN/MCRN squadrons + reserves + spawn beacons)
##     or Player-Only Skirmish (point-buy ships, evenly split, First-to-X rounds).
##   - Drives all remote human ships via ServerPlayerPilot while unclaimed ships
##     run ShipAI; supports mid-battle AI ship takeover & clean disconnect handoff.
##   - Broadcasts compact binary world snapshots (20 Hz), per-client detailed ship
##     & target telemetry (20 Hz), visual PDC tracer batches (20 Hz), and reliable
##     combat events (spawns, rail fire, hits, explosions, breakoffs, rounds).
##
## Client (Net.Role.CLIENT):
##   - Pure visual + HUD front-end: runs zero physics/AI/ballistics/hit-tests.
##   - Samples local controls and sends compact binary InputFrames (30 Hz) plus
##     reliable discrete actions.
##   - Smoothly interpolates ships & torpedoes from a jitter-adaptive snapshot
##     interpolation buffer (cubic Hermite position + quaternion slerp).

const SNAP_INTERVAL := 0.04       # 25 Hz world snapshot broadcast (snappier + smoother)
const INPUT_INTERVAL := 1.0 / 30.0 # 30 Hz client input upload
const MAX_SNAP_BUF := 32
const MAX_PDC_BATCH := 96
const SHIPS_PER_CHUNK := 24       # 24 * 46 + header <= 1130 bytes (< 1392 UDP MTU!)
const TORPS_PER_CHUNK := 36       # 36 * 31 + header <= 1140 bytes (< 1392 UDP MTU!)
const PDC_PER_CHUNK := 32         # 32 * 36 + 2 = 1154 bytes (< 1392 UDP MTU!)
const TORP_RETIRE_GRACE := 0.16   # prevents torpedo flicker when 1 UDP chunk drops
const ROUND_OVER_WAIT := 5.5

var battle: Node
var active_cap: Array[int] = [0, 0]
var reserves_left: Array[int] = [0, 0]
var active_alive: Array[int] = [0, 0]
var _next_net_id: int = 1
var _next_sq_idx: Array[int] = [0, 0]
var _next_beacon_idx: Array[int] = [0, 0]
var _used_names: Array = [{}, {}]

var _ships_by_id: Dictionary = {}         # net_id (int) -> Ship
var _torps_by_uid: Dictionary = {}        # uid (int) -> Torpedo (client visual lookup)
var pilots: Dictionary = {}               # peer_id (int) -> ServerPlayerPilot (server only)
var peer_ships: Dictionary = {}           # peer_id (int) -> Ship (server only)

# Server broadcast timers & pending visual PDC burst queue.
var _snap_accum: float = 0.0
var _snap_seq: int = 0
var _reserve_timer: float = 0.0
var _pdc_batch: Array = []                # [pos: Vector3, vel: Vector3, svel: Vector3]
var _round_over_timer: float = -1.0
var _round_winner: int = -1

# Client state: continuous PLL clock, snapshot interpolation buffer & fluidity telemetry.
var _sync_epoch: int = 0                  # monotonic battle/round generation (rejects stale UDP packets!)
var _snap_buf: Array[Dictionary] = []
var _pending_snaps: Dictionary = {}       # seq (int) -> partial chunk reassembly dict
var _last_ship_states: Dictionary = {}    # net_id -> latest ship state array (dead-reckoned fallback)
var _last_ship_t: Dictionary = {}         # net_id -> server timestamp of latest state
var _last_torp_states: Dictionary = {}    # uid -> latest torp state array
var _torp_last_seen: Dictionary = {}      # uid -> render_time last present in snapshot
var _torp_retired_uids: Dictionary = {}   # uid -> true (tracks accidental flicker respawns)
var _render_time: float = 0.0
var _prev_render_time: float = -1.0
var _clock_offset: float = 0.0            # PLL estimate of (server_time - local_monotonic_sec)
var _has_clock: bool = false
var _jitter_est: float = 0.010
var _interp_delay: float = 0.075
var _input_accum: float = 0.0
var _input_seq: int = 0
var _ack_input_seq: int = 0
var _local_ship_net_id: int = 0
var _snaps_received: int = 0
var _partial_snaps_committed: int = 0
var _stale_epoch_dropped: int = 0
var _details_received: int = 0
var _events_received: int = 0
var _pdc_batches_received: int = 0
var _last_server_time: float = 0.0
var _max_pos_jump: float = 0.0
var _client_ready_sent: bool = false
var _round_banner: String = ""
var _round_banner_until: float = -1.0
var _server_match_state: String = "IDLE"
var _server_match_dv: float = 0.0
var _server_match_eta: float = 0.0

# Fluidity telemetry (per-tick motion smoothness, clock continuity, frame pacing, torpedo flickers).
var _fl_prev_p: Dictionary = {}           # net_id -> p[k-1]
var _fl_prev_dp: Dictionary = {}          # net_id -> (p[k-1] - p[k-2])
var _fl_pl_jerks: PackedFloat32Array = PackedFloat32Array()
var _fl_all_jerks: PackedFloat32Array = PackedFloat32Array()
var _fl_rt_steps: PackedFloat32Array = PackedFloat32Array()
var _fl_frame_ms: PackedFloat32Array = PackedFloat32Array()
var _fl_clock_freezes: int = 0
var _fl_clock_snaps: int = 0
var _fl_torp_flickers: int = 0
var _fl_extrap_ticks: int = 0
var _fl_total_ticks: int = 0

# Automated multiplayer verification timers & scripted input overrides.
var _mp_test_elapsed: float = 0.0
var _mp_takeover_done: bool = false
var _mp_disc_done: bool = false
var _mp_kill_wave_done: bool = false
var _mp_kill_peer_done: bool = false
var _mp_forced_round: int = 0
var _mp_hud_shot_stage: int = 0
var _mp_test_fire_rail: bool = false
var _mp_test_flip: bool = false
var _mp_test_actions_stage: int = 0
var _mp_adv_done: bool = false
var _mp_log_accum: float = 0.0
var _mp_log_rows: Array[Dictionary] = []


func _process(dt: float) -> void:
	if Net.is_client() and Net.cli_test_seconds > 0.0 and _has_clock and _mp_test_elapsed > 1.0:
		if _fl_frame_ms.size() < 12000:
			_fl_frame_ms.append(dt * 1000.0)


func setup(p_battle: Node) -> void:
	battle = p_battle
	Net.active_sync = self
	if Net.is_client():
		# Request full current roster from server once Battle scene is ready.
		call_deferred("_send_client_ready")


func _exit_tree() -> void:
	if Net.active_sync == self:
		Net.active_sync = null


func _send_client_ready() -> void:
	if Net.is_client() and not _client_ready_sent:
		_client_ready_sent = true
		Net.send_client_ready_for_battle()


func get_ship_by_net_id(nid: int) -> Ship:
	return _ships_by_id.get(nid) as Ship


func is_fleet_mode() -> bool:
	return int(Net.lobby_cfg.get("mode", MpConfig.Mode.FLEET_BATTLE)) == MpConfig.Mode.FLEET_BATTLE


func round_banner_text() -> String:
	if _round_banner != "" and battle != null and battle.time < _round_banner_until:
		return _round_banner
	return ""


# --- Server: Authoritative Fleet Spawning & Reserves -------------------------

func server_spawn_fleets() -> void:
	_sync_epoch = (_sync_epoch + 1) & 0xFFFF
	if _sync_epoch == 0:
		_sync_epoch = 1
	_ships_by_id.clear()
	pilots.clear()
	peer_ships.clear()
	_next_net_id = 1
	_used_names = [{}, {}]
	_round_over_timer = -1.0
	_round_winner = -1
	var cfg: Dictionary = Net.lobby_cfg
	var s_val: int = int(cfg.get("seed", 4242)) + Net.round_num * 97
	seed(s_val)

	if is_fleet_mode():
		_spawn_fleet_battle(cfg)
	else:
		_spawn_player_only_skirmish(cfg)
	_recount_active()


func _spawn_fleet_battle(cfg: Dictionary) -> void:
	var counts := MpConfig.active_squadron_counts(cfg)
	active_cap = [counts.x * MpConfig.SQUADRON_SIZE, counts.y * MpConfig.SQUADRON_SIZE]
	var tot_m: int = maxi(active_cap[0], int(cfg.get("mcrn_total", MpConfig.FLEET_TOTAL_MCRN)))
	var tot_u: int = maxi(active_cap[1], int(cfg.get("unn_total", MpConfig.FLEET_TOTAL_UNN)))
	reserves_left = [tot_m - active_cap[0], tot_u - active_cap[1]]
	_next_sq_idx = [counts.x, counts.y]
	_next_beacon_idx = [0, 0]

	var slots: Array[Dictionary] = Net.squadron_slots
	if slots.is_empty():
		slots = MpConfig.build_fleet_roster(cfg)
		Net.squadron_slots = slots

	for sl in slots:
		var fid: int = int(sl.faction_id)
		var sq_idx: int = int(sl.squadron_idx)
		var si: int = int(sl.slot_in_sq)
		var cid: String = String(sl.class_id)
		var sname: String = String(sl.ship_name)
		var owner: int = int(sl.owner_peer)
		# Verify owner is still connected.
		if owner != 0 and not Net.players.has(owner):
			owner = 0
		var origin: Vector3 = battle.MARS_START if fid == 0 else Vector3.ZERO
		var facing: Vector3 = Vector3.BACK if fid == 0 else Vector3.FORWARD
		var fb := Basis.looking_at(facing, Vector3.UP)
		var vel: Vector3 = facing * (650.0 if fid == 0 else 150.0)
		var sq_off: Vector3 = battle.squadron_offset(sq_idx)
		var slot_arr: Array = battle.MCRN_SLOTS if fid == 0 else battle.UNN_SLOTS
		var off: Vector3 = sq_off + (slot_arr[si % slot_arr.size()] as Vector3)
		var spawn_pos := origin + fb * Vector3(off.x, off.y, -off.z)
		var s := _create_server_ship(cid, sname, fid, sq_idx, String(sl.squadron_name), owner, spawn_pos, fb, vel)
		_used_names[fid][cid] = int(_used_names[fid].get(cid, 0)) + 1
		if owner > 0:
			_bind_owner_server(owner, s)

	# Ensure every connected human player has a ship on their team if they didn't claim one.
	for pid in Net.players:
		var p: Dictionary = Net.players[pid]
		if bool(p.get("dedicated", false)) or peer_ships.has(pid):
			continue
		var want_team: int = int(p.get("team", 0))
		for s in battle.ships:
			if s.faction_id == want_team and s.owner_peer_id == 0 and not s.is_out():
				_bind_owner_server(pid, s)
				break

	battle.log_event("FLEET BATTLE: MCRN %d active (+%d reserves) vs UNN %d active (+%d reserves) — F4 to command any AI ship!" % [
		active_cap[0], reserves_left[0], active_cap[1], reserves_left[1]
	], 4, null)


func _spawn_player_only_skirmish(cfg: Dictionary) -> void:
	active_cap = [0, 0]
	reserves_left = [0, 0]
	var team_peers: Array = [[], []]
	for pid in Net.players:
		var p: Dictionary = Net.players[pid]
		if bool(p.get("dedicated", false)):
			continue
		var t: int = clampi(int(p.get("team", 0)), 0, 1)
		team_peers[t].append(pid)
	team_peers[0].sort()
	team_peers[1].sort()

	var budget: int = int(cfg.get("point_budget", 300))
	var cross: bool = bool(cfg.get("cross_faction", false))
	for fid in 2:
		var origin: Vector3 = Vector3(0.0, 2200.0, -14000.0) if fid == 0 else Vector3(0.0, 2200.0, 14000.0)
		var facing: Vector3 = Vector3.BACK if fid == 0 else Vector3.FORWARD
		var fb := Basis.looking_at(facing, Vector3.UP)
		var vel: Vector3 = facing * 340.0
		var list: Array = team_peers[fid]
		for i in list.size():
			var pid: int = int(list[i])
			var pinfo: Dictionary = Net.players[pid]
			var cid: String = String(pinfo.get("ship_class", ""))
			if not MpConfig.can_pick_ship(cid, fid, budget, cross):
				cid = MpConfig.default_ship_for_team(fid, budget)
			var def := ShipDefs.get_def(cid)
			var k: int = int(_used_names[fid].get(cid, 0))
			_used_names[fid][cid] = k + 1
			var sname := "%s [%s]" % [ShipDefs.ship_name(def, k), String(pinfo.get("name", "Pilot"))]
			var spread_x := (float(i) - float(list.size() - 1) * 0.5) * 1400.0
			var spread_y := (220.0 if (i % 2 == 0) else -220.0)
			var spawn_pos := origin + fb * Vector3(spread_x, spread_y, 0.0)
			var s := _create_server_ship(cid, sname, fid, 0, "MCRN STRIKE" if fid == 0 else "UNN STRIKE", pid, spawn_pos, fb, vel)
			_bind_owner_server(pid, s)
			active_cap[fid] += 1

	var ft: int = int(cfg.get("first_to", 3))
	battle.log_event("PLAYER SKIRMISH — ROUND %d (First to %d) · SCORE MCRN %d — %d UNN" % [
		Net.round_num, ft, Net.scores[0], Net.scores[1]
	], 4, null)


func _create_server_ship(cid: String, sname: String, fid: int, sq_idx: int, sq_name: String,
		owner_peer: int, spawn_pos: Vector3, fb: Basis, vel: Vector3) -> Ship:
	var def := ShipDefs.get_def(cid)
	ShipBuilder.triangle_mesh(def)
	var s := Ship.new()
	s.setup(def, sname, battle)
	# Allow cross-faction ship hulls to fight for their player's assigned team cleanly.
	s.faction_id = fid
	s.faction = "MCRN" if fid == 0 else "UNN"
	s.net_id = _next_net_id
	_next_net_id += 1
	s.squadron_idx = sq_idx
	s.squadron_name = sq_name
	s.owner_peer_id = owner_peer
	battle.add_child(s)
	s.position = spawn_pos
	s.prev_position = spawn_pos
	s.global_basis = fb
	s.velocity = vel
	s.ctl_face = -fb.z
	s.sim_pos = spawn_pos
	s.sim_basis = fb
	s.sim_inv_basis = fb.transposed()
	s.reset_physics_interpolation()
	s.battle_idx = battle.ships.size()
	s.ai = ShipAI.new(s)
	s.ai.commander = battle.commanders[fid]
	battle.ships.append(s)
	_ships_by_id[s.net_id] = s
	return s


func _bind_owner_server(peer_id: int, s: Ship) -> void:
	if battle._batch != null:
		battle._batch.sync_pdc_ownership(s, true)
	s.owner_peer_id = peer_id
	s.juice = true
	peer_ships[peer_id] = s
	if peer_id == 1 and not Net.is_dedicated_server():
		if battle.player != null and battle.player != s:
			battle.player.is_player = false
		s.is_player = true
		battle.player = s
		_local_ship_net_id = s.net_id
		if battle.controller != null:
			battle.controller.ship = s
			battle.controller.aim_basis = s.sim_basis
			battle.controller.throttle_g = minf(3.0, float(s.def.max_g))
			battle.controller.flight_assist.reset()
			battle.controller.fire_control.reset()
	else:
		s.is_player = false
		var pilot: ServerPlayerPilot = pilots.get(peer_id)
		if pilot == null:
			pilot = ServerPlayerPilot.new()
			pilot.peer_id = peer_id
			pilots[peer_id] = pilot
		pilot.bind_ship(s)


func _ship_spawn_dict(s: Ship) -> Dictionary:
	# A client creates its own Ship before applying the server roster.
	# Its random name order and traits can differ even with the same
	# fleet seed. Send them once per spawn, keyed by permanent slot
	# so a late join can restore a roster with gaps.
	var identities := {}
	for c: CrewMember in s.crew:
		identities[c.slot] = [c.name, c.origin, Vector4(c.g_tolerance, c.zero_g_agility, c.juice_discipline, c.skill)]
	return {
		"net_id": s.net_id,
		"class_id": s.class_id,
		"ship_name": s.ship_name,
		"faction_id": s.faction_id,
		"sq_idx": s.squadron_idx,
		"sq_name": s.squadron_name,
		"owner_peer": s.owner_peer_id,
		"pos": s.position,
		"vel": s.velocity,
		"rot": s.global_basis.get_rotation_quaternion(),
		"alive": s.alive,
		"attached": s.structure.attached,
		"chunks": s.structure.chunk_mask,
		"manifest": _manifest(s),
		"identities": identities,
		"derelict": s.derelict,
	}


func on_client_battle_ready(peer_id: int) -> void:
	if not Net.is_server():
		return
	var roster: Array = []
	for s in battle.ships:
		roster.append(_ship_spawn_dict(s))
	var my_ship: Ship = peer_ships.get(peer_id)
	var data := {
		"epoch": _sync_epoch,
		"battle_time": battle.time,
		"ships": roster,
		"your_ship_id": my_ship.net_id if my_ship != null else 0,
		"reserves": reserves_left.duplicate(),
		"active_cap": active_cap.duplicate(),
		"round_num": Net.round_num,
		"scores": Net.scores.duplicate(),
		"first_to": int(Net.lobby_cfg.get("first_to", 3)),
		"mode": int(Net.lobby_cfg.get("mode", MpConfig.Mode.FLEET_BATTLE)),
	}
	Net.broadcast_battle_event("full_roster", data, peer_id)


func on_peer_late_join(peer_id: int) -> void:
	if not Net.is_server():
		return
	# If Fleet mode, auto-assign an available AI ship on their team!
	if is_fleet_mode() and Net.players.has(peer_id):
		var team: int = int(Net.players[peer_id].get("team", 0))
		for s in battle.ships:
			if s.faction_id == team and s.owner_peer_id == 0 and not s.is_out():
				_bind_owner_server(peer_id, s)
				Net.broadcast_battle_event("ownership", {"net_id": s.net_id, "owner_peer": peer_id, "old_owner": 0})
				break


func on_peer_disconnected(peer_id: int) -> void:
	if not Net.is_server():
		return
	var s: Ship = peer_ships.get(peer_id)
	peer_ships.erase(peer_id)
	pilots.erase(peer_id)
	if s != null and is_instance_valid(s):
		s.owner_peer_id = 0
		s.is_player = false
		s.pdc_manual_fire = false
		s.pdc_manual_override = false
		if battle._batch != null:
			battle._batch.sync_pdc_ownership(s, false)
		Net.broadcast_battle_event("ownership", {"net_id": s.net_id, "owner_peer": 0, "old_owner": peer_id})
		battle.log_event("%s returned to AI command (pilot disconnected)" % s.ship_name, 4, s)


## Server-authoritative mid-battle ship takeover (player clicks an AI ship in F4 Roster).
func handle_take_ship(peer_id: int, target_net_id: int) -> void:
	if not Net.is_server():
		Net.send_action_to_server("take_ship", target_net_id)
		return
	if not is_fleet_mode():
		return
	var target: Ship = _ships_by_id.get(target_net_id)
	if target == null or target.is_out() or target.owner_peer_id != 0:
		return
	var pinfo: Dictionary = Net.players.get(peer_id, {})
	if pinfo.is_empty():
		return
	var team: int = int(pinfo.get("team", 0))
	if target.faction_id != team:
		return
	var old_ship: Ship = peer_ships.get(peer_id)
	if old_ship != null and is_instance_valid(old_ship) and old_ship != target:
		old_ship.owner_peer_id = 0
		old_ship.is_player = false
		old_ship.pdc_manual_fire = false
		old_ship.pdc_manual_override = false
		if battle._batch != null:
			battle._batch.sync_pdc_ownership(old_ship, false)
		Net.broadcast_battle_event("ownership", {"net_id": old_ship.net_id, "owner_peer": 0, "old_owner": peer_id})
	_bind_owner_server(peer_id, target)
	Net.broadcast_battle_event("ownership", {"net_id": target.net_id, "owner_peer": peer_id, "old_owner": 0})
	var pname: String = String(pinfo.get("name", "Pilot-%d" % peer_id))
	battle.log_event("%s assumed command of %s (%s)" % [pname, target.ship_name, target.squadron_name], 4, target)


# --- Server Per-Tick Simulation Hooks ----------------------------------------

func server_pre_ai_step(dt: float) -> void:
	# Drive every remote human player's ship on the server before ShipAI runs.
	for pid in pilots:
		var p: ServerPlayerPilot = pilots[pid]
		p.step(dt, battle)


func is_ship_human_controlled(s: Ship) -> bool:
	if s.owner_peer_id == 0:
		return false
	if s.owner_peer_id == 1:
		return not battle.player_autopilot
	var p: ServerPlayerPilot = pilots.get(s.owner_peer_id)
	return p != null and not p.autopilot


func server_post_tick(dt: float) -> void:
	_recount_active()
	if is_fleet_mode():
		_reserve_timer -= dt
		if _reserve_timer <= 0.0:
			_reserve_timer = 1.5
			_check_reserve_waves()

	_check_mp_victory(dt)

	_snap_accum += dt
	if _snap_accum >= SNAP_INTERVAL:
		_snap_accum -= SNAP_INTERVAL
		_snap_seq += 1
		_broadcast_snapshot()
		_send_all_peer_details()
		_flush_pdc_batch()

	_step_mp_test_harness(dt)


func _recount_active() -> void:
	var a0 := 0
	var a1 := 0
	for s in battle.ships:
		if not s.is_out() and s.has_weapons():
			if s.faction_id == 0:
				a0 += 1
			else:
				a1 += 1
	active_alive = [a0, a1]


func _check_reserve_waves() -> void:
	if battle.ended:
		return
	for fid in 2:
		if reserves_left[fid] <= 0:
			continue
		var deficit: int = active_cap[fid] - active_alive[fid]
		if deficit < MpConfig.SQUADRON_SIZE and active_alive[fid] > 0:
			continue
		var n_spawn := mini(MpConfig.SQUADRON_SIZE, reserves_left[fid])
		reserves_left[fid] -= n_spawn
		var beacons: Array = MpConfig.RESERVE_BEACONS[fid]
		var bi: int = _next_beacon_idx[fid] % beacons.size()
		_next_beacon_idx[fid] += 1
		var beacon: Dictionary = beacons[bi]
		var bpos: Vector3 = beacon.pos
		var fac := "MCRN" if fid == 0 else "UNN"
		var sq_idx: int = _next_sq_idx[fid]
		_next_sq_idx[fid] += 1
		var sq_name := MpConfig.squadron_label(fid, sq_idx)
		var templates: Array = MpConfig.FLEET_TEMPLATES[fac]
		var tmpl: Array = templates[sq_idx % templates.size()]
		var enemy_ctr: Vector3 = battle.commanders[1 - fid].own_center
		var to_enemy := enemy_ctr - bpos
		var facing := to_enemy.normalized() if to_enemy.length_squared() > 100.0 else (Vector3.BACK if fid == 0 else Vector3.FORWARD)
		var fb := Basis.looking_at(facing, Vector3.UP)
		var vel := facing * (600.0 if fid == 0 else 280.0)
		var slot_arr: Array = battle.MCRN_SLOTS if fid == 0 else battle.UNN_SLOTS
		var spawned_dicts: Array = []
		for si in n_spawn:
			var cid: String = String(tmpl[si % tmpl.size()])
			var def := ShipDefs.get_def(cid)
			var cnt: int = int(_used_names[fid].get(cid, 0))
			_used_names[fid][cid] = cnt + 1
			var sname := ShipDefs.ship_name(def, cnt)
			var off: Vector3 = slot_arr[si % slot_arr.size()]
			var sp := bpos + fb * Vector3(off.x, off.y, -off.z)
			var s := _create_server_ship(cid, sname, fid, sq_idx, sq_name, 0, sp, fb, vel)
			spawned_dicts.append(_ship_spawn_dict(s))
		Net.broadcast_battle_event("reserve_wave", {
			"faction_id": fid,
			"sq_name": sq_name,
			"beacon_name": String(beacon.name),
			"reserves": reserves_left.duplicate(),
			"ships": spawned_dicts,
		})
		battle.log_event("REINFORCEMENTS: %s (%d ships) arriving at %s (%d reserves left)" % [
			sq_name, n_spawn, String(beacon.name), reserves_left[fid]
		], 4, null, fid)


func _check_mp_victory(dt: float) -> void:
	if _round_over_timer > 0.0:
		_round_over_timer -= dt
		if _round_over_timer <= 0.0:
			_start_next_round_server()
		return
	if battle.ended:
		return

	var out0 := active_alive[0] == 0 and (not is_fleet_mode() or reserves_left[0] == 0)
	var out1 := active_alive[1] == 0 and (not is_fleet_mode() or reserves_left[1] == 0)
	if not out0 and not out1:
		return

	var win_f := -1
	if not out0 and out1:
		win_f = 0
	elif out0 and not out1:
		win_f = 1

	if is_fleet_mode():
		battle.ended = true
		battle.end_time = battle.time
		battle.winner = win_f
		Net.match_phase = Net.MatchPhase.MATCH_OVER
		var fname: String = ["MCRN", "UNN"][win_f] if win_f >= 0 else "MUTUAL DESTRUCTION"
		var summary := "%s destroyed the enemy fleet (including all reserves) in %s!" % [fname, battle._fmt_time(battle.time)]
		Net.broadcast_battle_event("match_end", {"winner": win_f, "title": "%s VICTORY" % fname if win_f >= 0 else fname, "summary": summary, "scores": Net.scores})
		if not Net.is_dedicated_server():
			_show_end_local(win_f, "%s VICTORY" % fname if win_f >= 0 else fname, summary)
		return

	# Player-Only Skirmish: First-to-X rounds!
	var ft: int = int(Net.lobby_cfg.get("first_to", 3))
	if win_f >= 0:
		Net.scores[win_f] += 1
	_round_winner = win_f
	var rname: String = ["MCRN", "UNN"][win_f] if win_f >= 0 else "DRAW"
	if win_f >= 0 and Net.scores[win_f] >= ft:
		battle.ended = true
		battle.end_time = battle.time
		battle.winner = win_f
		Net.match_phase = Net.MatchPhase.MATCH_OVER
		var title := "%s WINS THE MATCH (%d — %d)" % [rname, Net.scores[0], Net.scores[1]]
		var summary := "%s reached %d round wins! Final score: MCRN %d — %d UNN." % [rname, ft, Net.scores[0], Net.scores[1]]
		Net.broadcast_battle_event("match_end", {"winner": win_f, "title": title, "summary": summary, "scores": Net.scores})
		if not Net.is_dedicated_server():
			_show_end_local(win_f, title, summary)
	else:
		Net.match_phase = Net.MatchPhase.ROUND_OVER
		var rwait: float = Net.cli_round_wait
		_round_over_timer = rwait
		var banner := "ROUND %d: %s WINS!  ·  SCORE MCRN %d — %d UNN  (First to %d)" % [
			Net.round_num, rname, Net.scores[0], Net.scores[1], ft
		]
		_round_banner = banner
		_round_banner_until = battle.time + rwait
		Net.broadcast_battle_event("round_over", {
			"round_num": Net.round_num,
			"winner": win_f,
			"scores": Net.scores.duplicate(),
			"first_to": ft,
			"banner": banner,
			"next_in": rwait,
		})
		battle.log_event(banner, 4, null, win_f)


func _start_next_round_server() -> void:
	Net.round_num += 1
	Net.match_phase = Net.MatchPhase.IN_BATTLE
	_round_over_timer = -1.0
	_round_banner = ""
	# Clean all active ships, torpedoes, and projectiles before spawning next round.
	_clear_arena_entities()
	battle.time = 0.0
	battle.fragment_time = 0.0
	battle.ended = false
	battle.winner = -1
	battle.commanders.clear()
	battle.commanders.append(FleetCommander.new(battle, "MCRN"))
	battle.commanders.append(FleetCommander.new(battle, "UNN"))
	server_spawn_fleets()
	# Notify all connected clients of clean round reset & new full roster.
	for pid in Net.players:
		if pid == 1 or bool(Net.players[pid].get("dedicated", false)):
			continue
		Net.broadcast_battle_event("round_reset", {"round_num": Net.round_num, "scores": Net.scores.duplicate()}, pid)
		on_client_battle_ready(pid)


func _clear_arena_entities() -> void:
	battle.player = null
	battle._audio_ship = null
	battle._ship_breach_until.clear()
	battle._ship_breach_count.clear()
	if battle.controller != null:
		battle.controller.ship = null
		battle.controller.spectate = null
		battle.controller._last_vs = null
	battle.director = ObserverCamera.new(battle)
	battle.index = ShipIndex.new()
	_last_ship_states.clear()
	_last_ship_t.clear()
	_last_torp_states.clear()
	_torp_last_seen.clear()
	_torp_retired_uids.clear()
	_fl_prev_p.clear()
	_fl_prev_dp.clear()
	_prev_render_time = -1.0
	for s in battle.ships:
		if is_instance_valid(s):
			s.queue_free()
	battle.ships.clear()
	_ships_by_id.clear()
	for t in battle.torpedoes:
		if is_instance_valid(t):
			t.queue_free()
	battle.torpedoes.clear()
	for dt_node in battle._dead_torp_nodes:
		if dt_node != null and is_instance_valid(dt_node):
			dt_node.queue_free()
	battle._dead_torp_nodes.clear()
	battle._dead_torp_times.clear()
	battle._dead_torp_head = 0
	_torps_by_uid.clear()
	if battle.projectiles != null:
		battle.projectiles.clear_all()
	if battle.effects != null:
		battle.effects.clear_all()


# --- Server Event Forwarding (called by Battle / Railgun / PDC) --------------

func server_record_pdc_visual(p: Vector3, v: Vector3, svel: Vector3) -> void:
	if not Net.is_server():
		return
	if _pdc_batch.size() < MAX_PDC_BATCH:
		_pdc_batch.append([p, v, svel])


func server_on_rail_fired(shooter: Ship, rg_idx: int, muzzle_p: Vector3, v: Vector3) -> void:
	if not Net.is_server() or shooter == null:
		return
	Net.broadcast_battle_event("rail_fire", {
		"sid": shooter.net_id,
		"ri": rg_idx,
		"p": muzzle_p,
		"v": v,
		"sv": shooter.velocity,
	})


func server_on_kinetic_hit(target: Ship, shooter: Ship, report: Array, is_rail: bool, hit: Dictionary) -> void:
	if not Net.is_server() or target == null:
		return
	var bounced := report.has("Ricochet") or report.has("Non-penetration")
	var rep_str: String = battle._rep(report)
	if is_rail or target.owner_peer_id > 1 or (shooter != null and shooter.owner_peer_id > 1):
		var event := {
			"tid": target.net_id,
			"sid": shooter.net_id if shooter != null else 0,
			"rail": is_rail,
			"bounced": bounced,
			"rep": rep_str,
			"p": target.global_transform * hit.point,
			"n": target.global_basis * hit.normal,
			"local_p": hit.point, "local_n": hit.normal, "dir": hit.dir,
			"through": hit.through, "leak": hit.leak,
		}
		if hit.through:
			event.exit_point = hit.exit_point
			event.exit_normal = hit.exit_normal
			event.exit_leak = hit.exit_leak
		Net.broadcast_battle_event("kinetic_hit", event)


func server_on_torpedo_hit(t: Torpedo, target: Ship, report: Array, local_point: Vector3) -> void:
	if not Net.is_server() or target == null:
		return
	Net.broadcast_battle_event("torp_hit", {
		"tid": target.net_id,
		"sid": t.shooter.net_id if (t != null and t.shooter != null and is_instance_valid(t.shooter)) else 0,
		"uid": t.uid if t != null else 0,
		"p": target.global_transform * local_point, "local_p": local_point, "vel": target.velocity,
		"rep": battle._rep(report),
	})


## Station changes and deck transit can put a person on a different side
## of a tear than their original couch. Replicate the actual survivors.
static func _manifest(s: Ship) -> Dictionary:
	var roster := {}
	for c in s.crew:
		roster[c.slot] = c.pos
	return roster


static func _sync_manifest(s: Ship, roster: Dictionary) -> void:
	for c: CrewMember in s.crew.duplicate():
		if roster.has(c.slot):
			c.pos = roster[c.slot]
			c.section_idx = s.structure.section_at(c.pos)
		else:
			s.crew_sys.leave_ship(c, {})


func server_on_ejection(s: Ship, launch: Dictionary) -> void:
	Net.broadcast_battle_event("crew_overboard", {"nid": s.net_id, "launch": launch})


func server_on_frag_impulse(fr: ShipFragment) -> void:
	if not Net.is_server() or fr == null or fr.net_key.x <= 0:
		return
	Net.broadcast_battle_event("frag_impulse", {
		"key": fr.net_key, "pose": fr.global_transform,
		"vel": fr.velocity, "ang_vel": fr.ang_vel, "at": battle.fragment_time,
	})


func server_on_chunk_break(s: Ship, chunks_lost: PackedInt32Array, break_seed: int, hit_dirs := {}) -> void:
	if not Net.is_server() or s == null or chunks_lost.is_empty():
		return
	var event := {
		"nid": s.net_id, "chunks": chunks_lost, "seed": break_seed,
		"manifest": _manifest(s),
		"release": {"at": battle.fragment_time, "pose": s.global_transform, "vel": s.velocity, "ang_vel": s.ang_vel},
	}
	if not hit_dirs.is_empty():
		event["hit_dirs"] = hit_dirs
	Net.broadcast_battle_event("chunk_break", event)


func server_on_breakup(s: Ship, motion: Dictionary, flare := {},
		seam_chunks := PackedInt32Array(), break_seed := 0, hit_locals := {}, hit_dirs := {}) -> void:
	var event := {"nid": s.net_id, "attached": s.structure.attached,
		"motion": motion, "manifest": _manifest(s),
		"seed": break_seed,
		"release": {"at": battle.fragment_time, "pose": s.global_transform, "vel": s.velocity, "ang_vel": s.ang_vel}}
	if not seam_chunks.is_empty():
		event["seam_chunks"] = seam_chunks
	if not hit_locals.is_empty():
		event["hit_locals"] = hit_locals
	if not hit_dirs.is_empty():
		event["hit_dirs"] = hit_dirs
	# Live events only. A roster snapshot intentionally skips old debris.
	if not flare.is_empty():
		event.flare = flare
	Net.broadcast_battle_event("breakup", event)


func server_on_ship_destroyed(s: Ship, source: Ship, kind: String, origin: Vector3, reach: float) -> void:
	if not Net.is_server() or s == null:
		return
	# This reliable event precedes any separation caused by the blast.
	# Target telemetry stops when a ship dies, so include its final damage.
	var modules := PackedFloat32Array()
	var joints := PackedFloat32Array()
	for m in s.modules:
		modules.append(m.hp)
	for j in s.structure.joints:
		joints.append(j.hp)
	Net.broadcast_battle_event("ship_destroyed", {
		"reach": reach, "modules": modules, "joints": joints,
		"nid": s.net_id,
		"sid": source.net_id if (source != null and is_instance_valid(source)) else 0,
		"kind": kind,
		"p": s.global_transform * origin,
		"local_p": origin,
	})


func server_on_log(text: String, severity: int, ship: Ship, fac: int) -> void:
	if not Net.is_server():
		return
	Net.broadcast_battle_event("log", {
		"t": text,
		"sev": severity,
		"nid": ship.net_id if ship != null else 0,
		"fac": fac,
	})


# --- Server Binary Snapshot Packing ------------------------------------------

func _broadcast_snapshot() -> void:
	var ships: Array = battle.ships
	var live_torps: Array[Torpedo] = []
	for t in battle.torpedoes:
		if t.alive:
			live_torps.append(t)

	# Partition into MTU-safe chunks (< 1250 bytes each) so even 75v50 (125 ships)
	# never fragments over UDP or triggers ENet MTU warnings!
	var ship_chunks := maxi(1, ceili(float(ships.size()) / float(SHIPS_PER_CHUNK)))
	var torp_chunks := ceili(float(live_torps.size()) / float(TORPS_PER_CHUNK)) if live_torps.size() > 0 else 0
	var total_chunks := ship_chunks + torp_chunks

	for ci in ship_chunks:
		var s_beg := ci * SHIPS_PER_CHUNK
		var s_end := mini(ships.size(), s_beg + SHIPS_PER_CHUNK)
		var buf := _begin_snap_chunk(ci, total_chunks)
		buf.put_u16(s_end - s_beg)
		for i in range(s_beg, s_end):
			var s: Ship = ships[i]
			buf.put_u16(s.net_id)
			var fl := 0
			if s.alive: fl |= 1
			if s.derelict: fl |= 2
			if s.hidden: fl |= 4
			if s.juice: fl |= 8
			if s.reactor_scrammed: fl |= 16
			if s.pdc_manual_fire: fl |= 32
			if s.visible: fl |= 64
			fl |= (s.pdc_mode & 3) << 8
			buf.put_u16(fl)
			buf.put_32(s.owner_peer_id)
			var p := s.position
			var v := s.velocity
			var q := s.global_basis.get_rotation_quaternion().normalized()
			buf.put_float(p.x); buf.put_float(p.y); buf.put_float(p.z)
			buf.put_float(v.x); buf.put_float(v.y); buf.put_float(v.z)
			buf.put_16(clampi(roundi(q.x * 32767.0), -32767, 32767))
			buf.put_16(clampi(roundi(q.y * 32767.0), -32767, 32767))
			buf.put_16(clampi(roundi(q.z * 32767.0), -32767, 32767))
			buf.put_16(clampi(roundi(q.w * 32767.0), -32767, 32767))
			buf.put_u8(clampi(roundi(s.g_load * 10.0), 0, 255))
			buf.put_u8(clampi(roundi(s.drive_g * 10.0), 0, 255))
			buf.put_u8(clampi(roundi(s.condition() * 255.0), 0, 255))
			buf.put_u16(s.target.net_id if (s.target != null and is_instance_valid(s.target)) else 0)
			buf.put_u8(mini(s.kills, 255))
			buf.put_u8(mini(s.torpedoes_left, 255))
		buf.put_u16(0) # no torps in ship chunks
		Net.broadcast_world_snapshot(buf.data_array)

	for ti in torp_chunks:
		var t_beg := ti * TORPS_PER_CHUNK
		var t_end := mini(live_torps.size(), t_beg + TORPS_PER_CHUNK)
		var buf := _begin_snap_chunk(ship_chunks + ti, total_chunks)
		buf.put_u16(0) # no ships in torp chunks
		buf.put_u16(t_end - t_beg)
		for i in range(t_beg, t_end):
			var t: Torpedo = live_torps[i]
			buf.put_u32(t.uid)
			var tf := (t.faction_id & 1)
			if t.lost_lock > 0.0: tf |= 2
			if t.age > Torpedo.IGNITION and t.fuel > 0.0: tf |= 4
			buf.put_u8(tf)
			buf.put_u16(t.target.net_id if (t.target != null and is_instance_valid(t.target)) else 0)
			var tp := t.position
			var tv := t.velocity
			buf.put_float(tp.x); buf.put_float(tp.y); buf.put_float(tp.z)
			buf.put_float(tv.x); buf.put_float(tv.y); buf.put_float(tv.z)
		Net.broadcast_world_snapshot(buf.data_array)


func _begin_snap_chunk(chunk_idx: int, total_chunks: int) -> StreamPeerBuffer:
	var buf := StreamPeerBuffer.new()
	buf.put_u16(_sync_epoch)
	buf.put_float(battle.time)
	buf.put_u32(_snap_seq)
	buf.put_u16(active_alive[0])
	buf.put_u16(reserves_left[0])
	buf.put_u16(active_alive[1])
	buf.put_u16(reserves_left[1])
	buf.put_u8(Net.round_num)
	buf.put_u8(Net.scores[0])
	buf.put_u8(Net.scores[1])
	buf.put_u8(chunk_idx)
	buf.put_u8(total_chunks)
	return buf


const CREW_TASKS := ["station", "transit", "repair", "brace_joint", "seal", "triage", "patch_suit", "brace", "kia", "down"]


func _send_all_peer_details() -> void:
	for pid in Net.players:
		if pid == 1 or bool(Net.players[pid].get("dedicated", false)):
			continue
		var s: Ship = peer_ships.get(pid)
		var pilot: ServerPlayerPilot = pilots.get(pid)
		var buf := StreamPeerBuffer.new()
		buf.put_u16(_sync_epoch)
		buf.put_u32(pilot.last_input_seq if pilot != null else 0)
		buf.put_u16(s.net_id if (s != null and is_instance_valid(s)) else 0)
		if s == null or not is_instance_valid(s):
			Net.send_peer_detail(pid, buf.data_array)
			continue
		# Flight assist + own weapons + modules + crew + pressure
		var m_code := 0
		if pilot != null:
			match pilot.match_state:
				"FLIPPING": m_code = 1
				"BRAKING": m_code = 2
				"RCS NULL": m_code = 3
				"MATCHED": m_code = 4
		buf.put_u8(m_code)
		buf.put_float(pilot.match_dv if pilot != null else 0.0)
		buf.put_float(pilot.match_eta if pilot != null else 0.0)
		var brace_on := s.crew_sys.brace_order if s.crew_sys != null else false
		buf.put_u8((1 if brace_on else 0) | (2 if s.pdc_manual_snap else 0))
		buf.put_u8(mini(s.incoming, 255))
		buf.put_u8(mini(s.pdc_manual_arcs, 255))
		# Railguns charge
		buf.put_u8(s.railguns.size())
		for rg in s.railguns:
			buf.put_u8(clampi(roundi(rg.charge * 255.0), 0, 255))
		# Torpedo tube cooldowns
		buf.put_u8(s.tube_cd.size())
		for cd in s.tube_cd:
			buf.put_u8(clampi(roundi(cd * 40.0), 0, 255))
		# Modules HP fraction
		buf.put_u8(s.modules.size())
		for m in s.modules:
			buf.put_u8(clampi(roundi(m.frac() * 255.0), 0, 255))
		# Crew telemetry
		buf.put_u8(s.crew.size())
		for c in s.crew:
			buf.put_u8(clampi(roundi(c.hp), 0, 100))
			buf.put_u8(clampi(roundi(c.g_stress * 20.0), 0, 255))
			buf.put_u8(clampi(roundi(c.toxicity * 255.0), 0, 255))
			buf.put_u8(clampi(roundi(c.oxygen * 255.0), 0, 255))
			var cfl := 0
			if c.buckled: cfl |= 1
			if c.pinned: cfl |= 2
			if c.unconscious: cfl |= 4
			if c.in_vacuum: cfl |= 8
			if c.bleeding > 0.05: cfl |= 16
			if c.suit_integrity < 0.99: cfl |= 32
			buf.put_u8(cfl)
		# Section pressures & breaches
		var sp := s.crew_sys.section_pressure if s.crew_sys != null else PackedFloat32Array()
		var sb := s.crew_sys.section_breaches if s.crew_sys != null else PackedInt32Array()
		buf.put_u8(sp.size())
		for si in sp.size():
			buf.put_u8(clampi(roundi(sp[si] * 255.0), 0, 255))
			buf.put_u8(mini(sb[si] if si < sb.size() else 0, 255))
		# Locked target module HPs (for Target Intel schematic!)
		var tgt := s.target
		if tgt != null and is_instance_valid(tgt) and tgt.alive:
			buf.put_u16(tgt.net_id)
			buf.put_u8(tgt.modules.size())
			for tm in tgt.modules:
				buf.put_u8(clampi(roundi(tm.frac() * 255.0), 0, 255))
		else:
			buf.put_u16(0)
			buf.put_u8(0)
		# Append the local crew's ship-space pose to the existing packet.
		# Only the local ship needs per-frame crew animation data.
		buf.put_u8(s.crew.size())
		for c in s.crew:
			buf.put_u8(c.slot)
			buf.put_u8(maxi(0, CREW_TASKS.find(c.task)))
			for v: Vector3 in [c.pos, c.waypoint()]:
				buf.put_16(clampi(roundi(v.x * 64.0), -32768, 32767))
				buf.put_16(clampi(roundi(v.y * 64.0), -32768, 32767))
				buf.put_16(clampi(roundi(v.z * 64.0), -32768, 32767))
		Net.send_peer_detail(pid, buf.data_array)


func _flush_pdc_batch() -> void:
	if _pdc_batch.is_empty():
		return
	var total := _pdc_batch.size()
	var idx := 0
	while idx < total:
		var end := mini(total, idx + PDC_PER_CHUNK)
		var buf := StreamPeerBuffer.new()
		buf.put_u16(end - idx)
		for i in range(idx, end):
			var item: Array = _pdc_batch[i]
			var p: Vector3 = item[0]
			var v: Vector3 = item[1]
			var sv: Vector3 = item[2]
			buf.put_float(p.x); buf.put_float(p.y); buf.put_float(p.z)
			buf.put_float(v.x); buf.put_float(v.y); buf.put_float(v.z)
			buf.put_float(sv.x); buf.put_float(sv.y); buf.put_float(sv.z)
		Net.broadcast_pdc_batch(buf.data_array)
		idx = end
	_pdc_batch.clear()


# --- Server: Receiving Client Inputs & Actions -------------------------------

func on_client_input(peer_id: int, pkt: PackedByteArray) -> void:
	if not Net.is_server() or pkt.size() < 26:
		return
	var pilot: ServerPlayerPilot = pilots.get(peer_id)
	if pilot == null:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = pkt
	var ep: int = buf.get_u16()
	if ep != _sync_epoch:
		_stale_epoch_dropped += 1
		return
	var seq: int = buf.get_u32()
	var qx: float = float(buf.get_16()) / 32767.0
	var qy: float = float(buf.get_16()) / 32767.0
	var qz: float = float(buf.get_16()) / 32767.0
	var qw: float = float(buf.get_16()) / 32767.0
	var req_g: float = float(buf.get_u8()) * 0.1
	var flags: int = buf.get_u16()
	var sx: float = float(buf.get_8()) / 127.0
	var sy: float = float(buf.get_8()) / 127.0
	var roll_i: float = float(buf.get_8()) / 127.0
	var rm: int = buf.get_u8()
	var sm: int = buf.get_u8()
	var tgt_id: int = buf.get_u16()
	var sub_idx: int = buf.get_u8()
	var has_custom: bool = buf.get_u8() != 0
	var cloc := Vector3.ZERO
	if has_custom and buf.get_available_bytes() >= 12:
		cloc = Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	pilot.apply_input_frame(seq, Quaternion(qx, qy, qz, qw), req_g, flags, Vector2(sx, sy), roll_i,
		rm, sm, tgt_id, sub_idx, has_custom, cloc, battle, self)


func on_client_action(peer_id: int, action_name: String, arg: Variant) -> void:
	if not Net.is_server():
		return
	if action_name == "take_ship":
		handle_take_ship(peer_id, int(arg))
		return
	var pilot: ServerPlayerPilot = pilots.get(peer_id)
	if pilot != null:
		pilot.handle_action(action_name, arg, battle, self)


# --- Client: Thin Front-End Input Upload & Snapshot Interpolation ------------

func client_step(dt: float) -> void:
	# 1. Sample local player inputs & upload to server at 30 Hz.
	_input_accum += dt
	if _input_accum >= INPUT_INTERVAL:
		_input_accum -= INPUT_INTERVAL
		_send_client_input_frame()

	# 2. Advance continuous PLL render clock and interpolate ships & torpedoes.
	if _has_clock:
		var est_srv := float(Time.get_ticks_usec()) * 1e-6 + _clock_offset
		var target_rt := maxf(0.0, est_srv - _interp_delay)
		var drift := target_rt - _render_time
		if absf(drift) > 0.55:
			_render_time = target_rt
			_fl_clock_snaps += 1
		else:
			# Bounded gentle clock rate slew (+/-5% max) -> ZERO 20Hz sawtooth pulsation!
			var rate := clampf(1.0 + drift * 1.6, 0.95, 1.05)
			_render_time += dt * rate
		if _prev_render_time >= 0.0 and Net.cli_test_seconds > 0.0 and _mp_test_elapsed > 1.0:
			var drt := _render_time - _prev_render_time
			if drt <= 0.0:
				_fl_clock_freezes += 1
			if _fl_rt_steps.size() < 8000:
				_fl_rt_steps.append(drt)
		_prev_render_time = _render_time
		battle.time = _render_time
		battle.fragment_time = _render_time
		_apply_interpolated_world(dt)

	# 3. Step visual-only GPU tracers, effects, and audio.
	if battle.projectiles != null:
		battle.projectiles.step_visual_only()
	if battle.effects != null:
		for f in battle.effects.fragments:
			f.step(dt)
		battle.effects.step(dt)
	battle._update_audio(dt)

	# 4. Sync local HUD FlightAssist / FireControl display helpers with server telemetry.
	var pl: Ship = battle.player
	if pl != null and battle.controller != null:
		battle.controller.flight_assist.match_state = _server_match_state
		battle.controller.flight_assist.match_dv = _server_match_dv
		battle.controller.flight_assist.match_eta = _server_match_eta
		# Keep FireControl HUD telemetry dictionary refreshed (no local firing!).
		battle.controller.fire_control.update(dt, battle.controller, pl, battle, false)

	_step_mp_test_harness(dt)


func _send_client_input_frame() -> void:
	var ctl: PlayerController = battle.controller
	var pl: Ship = battle.player
	if ctl == null or _sync_epoch == 0:
		return
	_input_seq += 1
	var buf := StreamPeerBuffer.new()
	buf.put_u16(_sync_epoch)
	buf.put_u32(_input_seq)
	var q := ctl.aim_basis.get_rotation_quaternion().normalized()
	buf.put_16(clampi(roundi(q.x * 32767.0), -32767, 32767))
	buf.put_16(clampi(roundi(q.y * 32767.0), -32767, 32767))
	buf.put_16(clampi(roundi(q.z * 32767.0), -32767, 32767))
	buf.put_16(clampi(roundi(q.w * 32767.0), -32767, 32767))
	buf.put_u8(clampi(roundi(ctl.throttle_g * 10.0), 5, 255))

	var mouse_ok := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or ctl.test_mode
	var fa := ctl.flight_assist
	var fc := ctl.fire_control
	var flags := 0
	if Input.is_action_pressed("thrust"): flags |= 1
	if Input.is_action_pressed("flip_burn") or _mp_test_flip: flags |= 2
	if ctl.free_look: flags |= 4
	if fa.cruise_burn: flags |= 8
	if fa.evasive_jink: flags |= 16
	if (mouse_ok and Input.is_action_pressed("fire_railgun")) or _mp_test_fire_rail: flags |= 32
	if Input.is_action_pressed("fire_pdc"): flags |= 64
	if ctl.zoom: flags |= 128
	if battle.player_autopilot: flags |= 256
	buf.put_u16(flags)

	var sx := Input.get_action_strength("strafe_right") - Input.get_action_strength("strafe_left")
	var sy := Input.get_action_strength("strafe_up") - Input.get_action_strength("strafe_down")
	var rl := Input.get_action_strength("roll_right") - Input.get_action_strength("roll_left")
	buf.put_8(clampi(roundi(sx * 127.0), -127, 127))
	buf.put_8(clampi(roundi(sy * 127.0), -127, 127))
	buf.put_8(clampi(roundi(rl * 127.0), -127, 127))
	buf.put_u8(fc.rail_mode)
	buf.put_u8(fc.salvo_mode)
	var tgt_id := pl.target.net_id if (pl != null and pl.target != null and is_instance_valid(pl.target)) else 0
	buf.put_u16(tgt_id)
	var sub_idx := FireControl.SUBSYSTEMS.find(pl.target_subsystem) if pl != null else 0
	buf.put_u8(maxi(0, sub_idx))
	var has_cust := pl != null and pl.target_has_custom_aim and pl.target_subsystem == "custom"
	buf.put_u8(1 if has_cust else 0)
	if has_cust:
		buf.put_float(pl.target_aim_local.x)
		buf.put_float(pl.target_aim_local.y)
		buf.put_float(pl.target_aim_local.z)
	Net.send_input_to_server(buf.data_array)


func on_world_snapshot(pkt: PackedByteArray) -> void:
	if not Net.is_client() or pkt.size() < 25:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = pkt
	var ep: int = buf.get_u16()
	if _sync_epoch == 0 or ep != _sync_epoch:
		_stale_epoch_dropped += 1
		return
	var s_time: float = buf.get_float()
	var seq: int = buf.get_u32()
	active_alive[0] = buf.get_u16()
	reserves_left[0] = buf.get_u16()
	active_alive[1] = buf.get_u16()
	reserves_left[1] = buf.get_u16()
	Net.round_num = buf.get_u8()
	Net.scores[0] = buf.get_u8()
	Net.scores[1] = buf.get_u8()
	var chunk_idx: int = buf.get_u8()
	var total_chunks: int = maxi(1, buf.get_u8())

	var entry: Dictionary
	if total_chunks == 1:
		entry = {"t": s_time, "seq": seq, "ships": {}, "torps": {}, "got": {}, "total": 1}
	else:
		if not _pending_snaps.has(seq):
			_pending_snaps[seq] = {"t": s_time, "seq": seq, "ships": {}, "torps": {}, "got": {}, "total": total_chunks}
		entry = _pending_snaps[seq]
	if entry.got.has(chunk_idx):
		return
	entry.got[chunk_idx] = true

	var n_ships := buf.get_u16()
	var ship_states: Dictionary = entry.ships
	for _i in n_ships:
		if buf.get_available_bytes() < 46:
			break
		var nid := buf.get_u16()
		var fl := buf.get_u16()
		var owner := buf.get_32()
		var p := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		var v := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		var q := Quaternion(
			float(buf.get_16()) / 32767.0,
			float(buf.get_16()) / 32767.0,
			float(buf.get_16()) / 32767.0,
			float(buf.get_16()) / 32767.0
		).normalized()
		var gl := float(buf.get_u8()) * 0.1
		var dg := float(buf.get_u8()) * 0.1
		var cond := float(buf.get_u8()) / 255.0
		var tgt_id := buf.get_u16()
		var kills := buf.get_u8()
		var torps := buf.get_u8()
		var st := [fl, owner, p, v, q, gl, dg, cond, tgt_id, kills, torps]
		ship_states[nid] = st
		_last_ship_states[nid] = st
		_last_ship_t[nid] = s_time

	var n_torps := buf.get_u16() if buf.get_available_bytes() >= 2 else 0
	var torp_states: Dictionary = entry.torps
	for _i in n_torps:
		if buf.get_available_bytes() < 31:
			break
		var uid := buf.get_u32()
		var tf := buf.get_u8()
		var tgt_id := buf.get_u16()
		var tp := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		var tv := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		var ts := [tf, tgt_id, tp, tv]
		torp_states[uid] = ts
		_last_torp_states[uid] = ts

	if total_chunks > 1:
		# Loss-resilient partial flush: commit arrived chunks ONLY (no fake/stale positions!);
		# _apply_interpolated_world brackets each ship independently across its real snapshots
		# in _snap_buf, so a dropped chunk causes ZERO rubber-banding!
		var older_seqs: Array = []
		for k in _pending_snaps:
			if int(k) + 2 <= seq:
				older_seqs.append(int(k))
		older_seqs.sort()
		for ok in older_seqs:
			var pentry: Dictionary = _pending_snaps[ok]
			_pending_snaps.erase(ok)
			if not pentry.ships.is_empty() or not pentry.torps.is_empty():
				_partial_snaps_committed += 1
				_commit_assembled_snapshot(float(pentry.t), int(pentry.seq), pentry.ships, pentry.torps)

	if entry.got.size() < total_chunks:
		return
	if total_chunks > 1:
		_pending_snaps.erase(seq)
	_commit_assembled_snapshot(s_time, seq, ship_states, torp_states)


func _commit_assembled_snapshot(s_time: float, seq: int, ship_states: Dictionary, torp_states: Dictionary) -> void:
	# Continuous PLL server-clock offset + pure one-way jitter estimator (unaffected by packet loss!).
	var now_s := float(Time.get_ticks_usec()) * 1e-6
	var sample_off := s_time - now_s
	_snaps_received += 1
	if not _has_clock or s_time < _last_server_time - 2.0 or absf(sample_off - _clock_offset) > 1.2:
		_has_clock = true
		_clock_offset = sample_off
		_last_server_time = s_time
		_jitter_est = 0.010
		_interp_delay = clampf(SNAP_INTERVAL * 1.6 + _jitter_est * 2.5, 0.068, 0.28)
		_render_time = maxf(0.0, s_time - _interp_delay)
		_prev_render_time = -1.0
		_snap_buf.clear()
	else:
		var err := sample_off - _clock_offset
		# Track minimum-delay envelope gently -> rock-steady clock under +/-50ms jitter!
		var alpha_clk := 0.10 if err > 0.0 else 0.025
		_clock_offset += err * alpha_clk
		var jit := absf(err)
		_jitter_est = lerpf(_jitter_est, jit, 0.10 if jit > _jitter_est else 0.04)
		var want_delay := clampf(SNAP_INTERVAL * 1.6 + _jitter_est * 2.6, 0.068, 0.28)
		_interp_delay = lerpf(_interp_delay, want_delay, 0.08)
		if s_time > _last_server_time:
			_last_server_time = s_time

	# Keep _snap_buf ordered by server time (handles UDP out-of-order arrivals under jitter).
	var snap := {"t": s_time, "seq": seq, "ships": ship_states, "torps": torp_states}
	if _snap_buf.is_empty() or float(_snap_buf[_snap_buf.size() - 1].t) <= s_time:
		_snap_buf.append(snap)
	else:
		var ins := _snap_buf.size() - 1
		while ins > 0 and float(_snap_buf[ins - 1].t) > s_time:
			ins -= 1
		_snap_buf.insert(ins, snap)
	if _snap_buf.size() > MAX_SNAP_BUF:
		_snap_buf.pop_front()


func _apply_interpolated_world(dt: float) -> void:
	var n_buf := _snap_buf.size()
	if n_buf == 0:
		return
	var base_i0 := 0
	var base_i1 := n_buf - 1
	var extrap_base := 0.0
	if n_buf >= 2:
		if _render_time <= float(_snap_buf[0].t):
			base_i0 = 0
			base_i1 = 0
		elif _render_time >= float(_snap_buf[n_buf - 1].t):
			base_i0 = n_buf - 1
			base_i1 = n_buf - 1
			extrap_base = clampf(_render_time - float(_snap_buf[n_buf - 1].t), 0.0, 0.25)
		else:
			for i in range(n_buf - 1):
				if float(_snap_buf[i].t) <= _render_time and _render_time <= float(_snap_buf[i + 1].t):
					base_i0 = i
					base_i1 = i + 1
					break

	var local_pl: Ship = battle.player
	var track_fl := Net.cli_test_seconds > 0.0 and _mp_test_elapsed > 1.5
	if track_fl:
		_fl_total_ticks += 1
		if extrap_base > 0.0:
			_fl_extrap_ticks += 1

	# Per-ship exact snapshot bracketing: if a partial chunk dropped ship nid at base_i0 or
	# base_i1, cleanly scan outward to its real neighboring snapshots -> ZERO rubber-banding!
	for nid in _ships_by_id:
		var s: Ship = _ships_by_id[nid]
		if s == null or not is_instance_valid(s):
			continue
		var i0 := base_i0
		while i0 >= 0 and not (_snap_buf[i0].ships as Dictionary).has(nid):
			i0 -= 1
		var i1 := base_i1
		while i1 < n_buf and not (_snap_buf[i1].ships as Dictionary).has(nid):
			i1 += 1
		if i0 < 0 and i1 >= n_buf:
			continue
		var sn0: Dictionary
		var sn1: Dictionary
		if i0 < 0:
			sn0 = _snap_buf[i1]
			sn1 = sn0
		elif i1 >= n_buf:
			sn0 = _snap_buf[i0]
			sn1 = sn0
		else:
			sn0 = _snap_buf[i0]
			sn1 = _snap_buf[i1]

		var t0: float = float(sn0.t)
		var t1: float = float(sn1.t)
		var d1: Array = (sn1.ships as Dictionary)[nid]
		var fl: int = int(d1[0])
		s.alive = (fl & 1) != 0
		s.derelict = (fl & 2) != 0
		s.hidden = (fl & 4) != 0
		s.juice = (fl & 8) != 0
		s.reactor_scrammed = (fl & 16) != 0
		s.pdc_manual_fire = (fl & 32) != 0
		s.visible = (fl & 64) != 0 and (not s.hidden or (local_pl != null and s.faction_id == local_pl.faction_id))
		s.pdc_mode = (fl >> 8) & 3
		s.owner_peer_id = int(d1[1])
		s.g_load = float(d1[5])
		s.drive_g = float(d1[6])
		s._condition = float(d1[7])
		var tgt_id: int = int(d1[8])
		if s != local_pl:
			s.target = _ships_by_id.get(tgt_id) as Ship if tgt_id > 0 else null
		s.kills = int(d1[9])
		s.torpedoes_left = int(d1[10])

		var p1: Vector3 = d1[2]
		var v1: Vector3 = d1[3]
		var q1: Quaternion = d1[4]
		var interp_p: Vector3
		var interp_v: Vector3
		var interp_q: Quaternion
		var est_ang_vel := Vector3.ZERO
		var est_accel := (-Basis(q1).z) * (s.drive_g * 9.81)
		if sn0 != sn1 and t1 > t0 + 0.0001:
			var d0: Array = (sn0.ships as Dictionary)[nid]
			var p0: Vector3 = d0[2]
			var v0: Vector3 = d0[3]
			var q0: Quaternion = d0[4]
			var span_s := t1 - t0
			var t := clampf((_render_time - t0) / span_s, 0.0, 1.0)
			var t2 := t * t
			var t3 := t2 * t
			interp_p = (2.0 * t3 - 3.0 * t2 + 1.0) * p0 + (t3 - 2.0 * t2 + t) * (v0 * span_s) + (-2.0 * t3 + 3.0 * t2) * p1 + (t3 - t2) * (v1 * span_s)
			interp_v = v0.lerp(v1, t)
			interp_q = q0.slerp(q1, t)
			var dq := q1 * q0.inverse()
			if dq.w < 0.0:
				dq = -dq
			var sin_half := sqrt(maxf(0.0, 1.0 - dq.w * dq.w))
			if sin_half > 1e-4:
				var ang := 2.0 * atan2(sin_half, dq.w)
				est_ang_vel = Vector3(dq.x, dq.y, dq.z) * (ang / (sin_half * span_s))
			est_accel = (v1 - v0) / span_s
		else:
			var ship_extrap := clampf(_render_time - t1, 0.0, 0.25)
			interp_p = p1 + v1 * ship_extrap
			interp_v = v1
			interp_q = q1

		var prev_p := s.position
		var prev_w := s.ang_vel
		var jump := prev_p.distance_to(interp_p)
		if _snaps_received > 3 and jump < 8000.0:
			_max_pos_jump = maxf(_max_pos_jump, jump)
		s.prev_position = prev_p
		s.position = interp_p
		s.sim_pos = interp_p
		s.velocity = interp_v
		var b := Basis(interp_q).orthonormalized()
		s.global_basis = b
		s.sim_basis = b
		s.sim_inv_basis = b.transposed()
		s.accel = s.accel.lerp(est_accel, minf(1.0, dt * 10.0))
		s.ang_vel = s.ang_vel.lerp(est_ang_vel, minf(1.0, dt * 10.0))
		if dt > 0.001:
			s._ang_accel_local = b.transposed() * ((s.ang_vel - prev_w) / dt)
		s._throttle_vis = lerpf(s._throttle_vis, clampf(s.drive_g / maxf(float(s.def.max_g), 1.0), 0.0, 1.0), minf(1.0, dt * 8.0))
		s._update_visuals(dt)

		# Record per-tick Newtonian smoothness (second-difference jerk minus expected a*dt^2).
		if track_fl and s.alive:
			if _fl_prev_p.has(nid):
				var dp: Vector3 = interp_p - (_fl_prev_p[nid] as Vector3)
				if _fl_prev_dp.has(nid):
					var ddp: Vector3 = dp - (_fl_prev_dp[nid] as Vector3)
					var jerk := (ddp - est_accel * (dt * dt)).length()
					if s == local_pl and _fl_pl_jerks.size() < 8000:
						_fl_pl_jerks.append(jerk)
					elif _fl_all_jerks.size() < 24000:
						_fl_all_jerks.append(jerk)
				_fl_prev_dp[nid] = dp
			_fl_prev_p[nid] = interp_p

	# Interpolate active torpedoes with Cubic Hermite + 160ms grace window (zero flicker!).
	var s0: Dictionary = _snap_buf[base_i0]
	var s1: Dictionary = _snap_buf[base_i1]
	var span_s := maxf(float(s1.t) - float(s0.t), 0.001)
	var alpha := clampf((_render_time - float(s0.t)) / span_s, 0.0, 1.0) if s0 != s1 else 1.0
	var extrap := extrap_base
	var torps0: Dictionary = s0.torps
	var torps1: Dictionary = s1.torps
	for uid in torps1:
		var td1: Array = torps1[uid]
		var tp: Torpedo = _torps_by_uid.get(uid)
		var tf: int = int(td1[0])
		var tgt_id: int = int(td1[1])
		var p1: Vector3 = td1[2]
		var v1: Vector3 = td1[3]
		var ip := p1 + v1 * extrap
		var iv := v1
		if torps0.has(uid) and s0 != s1:
			var td0: Array = torps0[uid]
			var tp0: Vector3 = td0[2]
			var tv0: Vector3 = td0[3]
			var t := alpha
			var t2 := t * t
			var t3 := t2 * t
			ip = (2.0 * t3 - 3.0 * t2 + 1.0) * tp0 + (t3 - 2.0 * t2 + t) * (tv0 * span_s) + (-2.0 * t3 + 3.0 * t2) * p1 + (t3 - t2) * (v1 * span_s)
			iv = tv0.lerp(v1, t)
		if tp == null or not is_instance_valid(tp):
			if _torp_retired_uids.has(uid):
				_fl_torp_flickers += 1
				_torp_retired_uids.erase(uid)
			tp = _spawn_client_torpedo(uid, tf & 1, ip, iv)
		_torp_last_seen[uid] = _render_time
		tp.alive = true
		tp.lost_lock = 1.0 if (tf & 2) != 0 else 0.0
		tp.target = _ships_by_id.get(tgt_id) as Ship if tgt_id > 0 else null
		tp.prev_position = tp.position
		tp.position = ip
		tp.sim_pos = ip
		tp.velocity = iv
		if iv.length_squared() > 1.0:
			var ldir := iv.normalized()
			var up := Vector3.UP if absf(ldir.y) < 0.95 else Vector3.RIGHT
			var nb := Basis.looking_at(ldir, up)
			tp.sim_basis = nb
			tp.global_basis = nb
		tp.burning = (tf & 4) != 0
		if tp._plume != null:
			tp._plume.visible = tp.burning

	# Coast torpedoes briefly during grace window if a torpedo chunk was dropped, then retire cleanly.
	var remove_uids: Array = []
	for uid in _torps_by_uid:
		if not torps1.has(uid):
			var last_t: float = float(_torp_last_seen.get(uid, -999.0))
			if _render_time - last_t > TORP_RETIRE_GRACE:
				remove_uids.append(uid)
			else:
				var coast_tp: Torpedo = _torps_by_uid[uid]
				if coast_tp != null and is_instance_valid(coast_tp):
					coast_tp.prev_position = coast_tp.position
					coast_tp.position += coast_tp.velocity * dt
					coast_tp.sim_pos = coast_tp.position
	for uid in remove_uids:
		var old_tp: Torpedo = _torps_by_uid[uid]
		_torps_by_uid.erase(uid)
		_torp_last_seen.erase(uid)
		_torp_retired_uids[uid] = true
		if old_tp != null and is_instance_valid(old_tp):
			old_tp.alive = false
			battle.torpedoes.erase(old_tp)
			old_tp.queue_free()


func _spawn_client_torpedo(uid: int, fac: int, pos: Vector3, vel: Vector3) -> Torpedo:
	var tp := Torpedo.new()
	battle.add_child(tp)
	tp.setup_visual_remote(battle, uid, fac, pos, vel)
	tp.reset_physics_interpolation()
	_torps_by_uid[uid] = tp
	battle.torpedoes.append(tp)
	return tp


func on_peer_detail(pkt: PackedByteArray) -> void:
	if not Net.is_client() or pkt.size() < 8:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = pkt
	var ep: int = buf.get_u16()
	if _sync_epoch == 0 or ep != _sync_epoch:
		_stale_epoch_dropped += 1
		return
	_ack_input_seq = buf.get_u32()
	var my_nid := buf.get_u16()
	_details_received += 1
	if my_nid == 0:
		return
	var s: Ship = _ships_by_id.get(my_nid)
	if s == null or not is_instance_valid(s):
		return
	if battle.player != s:
		_bind_client_local_ship(s)
	var m_code := buf.get_u8()
	_server_match_state = ["IDLE", "FLIPPING", "BRAKING", "RCS NULL", "MATCHED"][clampi(m_code, 0, 4)]
	_server_match_dv = buf.get_float()
	_server_match_eta = buf.get_float()
	var bfl := buf.get_u8()
	if s.crew_sys != null:
		s.crew_sys.brace_order = (bfl & 1) != 0
	s.pdc_manual_snap = (bfl & 2) != 0
	s.incoming = buf.get_u8()
	s.pdc_manual_arcs = buf.get_u8()

	var n_rg := buf.get_u8()
	for i in n_rg:
		var ch := float(buf.get_u8()) / 255.0
		if i < s.railguns.size():
			s.railguns[i].charge = ch
	var n_tb := buf.get_u8()
	for i in n_tb:
		var cd := float(buf.get_u8()) / 40.0
		if i < s.tube_cd.size():
			s.tube_cd[i] = cd
	var n_mod := buf.get_u8()
	for i in n_mod:
		var fr := float(buf.get_u8()) / 255.0
		if i < s.modules.size():
			s.modules[i].hp = fr * s.modules[i].max_hp
	var n_cr := buf.get_u8()
	var worst_g := 0.0
	var crew_match := n_cr == s.crew.size()
	for i in n_cr:
		var hp := float(buf.get_u8())
		var gs := float(buf.get_u8()) / 20.0
		var tx := float(buf.get_u8()) / 255.0
		var ox := float(buf.get_u8()) / 255.0
		var cfl := buf.get_u8()
		if crew_match and i < s.crew.size():
			var c := s.crew[i]
			c.hp = hp
			c.g_stress = gs
			c.toxicity = tx
			c.oxygen = ox
			c.buckled = (cfl & 1) != 0
			c.pinned = (cfl & 2) != 0
			c.unconscious = (cfl & 4) != 0
			c.in_vacuum = (cfl & 8) != 0
			c.bleeding = 0.2 if (cfl & 16) != 0 else 0.0
			c.suit_integrity = 0.5 if (cfl & 32) != 0 else 1.0
			if hp > 0.0:
				worst_g = maxf(worst_g, gs)
	if crew_match:
		s.max_g_stress = worst_g
	if s.crew_sys != null:
		s.crew_sys._refresh_cache()
	var n_sec := buf.get_u8()
	for i in n_sec:
		var pr := float(buf.get_u8()) / 255.0
		var br := buf.get_u8()
		if s.crew_sys != null and i < s.crew_sys.section_pressure.size():
			s.crew_sys.section_pressure[i] = pr
			if i < s.crew_sys.section_breaches.size():
				s.crew_sys.section_breaches[i] = br
	if buf.get_available_bytes() >= 3:
		var tgt_id := buf.get_u16()
		var n_tmod := buf.get_u8()
		var tgt: Ship = _ships_by_id.get(tgt_id) if tgt_id > 0 else null
		for i in n_tmod:
			var tfr := float(buf.get_u8()) / 255.0
			if tgt != null and i < tgt.modules.size():
				tgt.modules[i].hp = tfr * tgt.modules[i].max_hp
	if buf.get_available_bytes() > 0:
		var count := buf.get_u8()
		if buf.get_available_bytes() < count * 14 or count != s.crew.size():
			return
		for c in s.crew:
			if buf.get_u8() != c.slot:
				return
			c.task = CREW_TASKS[mini(buf.get_u8(), CREW_TASKS.size() - 1)]
			c.task_label = CrewMember.station_label_for(c.role) if c.task == "station" else c.task.capitalize()
			c.pos = Vector3(buf.get_16() / 64.0, buf.get_16() / 64.0, buf.get_16() / 64.0)
			c.dest_pos = Vector3(buf.get_16() / 64.0, buf.get_16() / 64.0, buf.get_16() / 64.0)
			c.section_idx = s.structure.section_at(c.pos)


func on_pdc_batch(pkt: PackedByteArray) -> void:
	if not Net.is_client() or battle.projectiles == null or pkt.size() < 2:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = pkt
	var cnt := buf.get_u16()
	_pdc_batches_received += 1
	for _i in cnt:
		if buf.get_available_bytes() < 36:
			break
		var p := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		var v := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		var sv := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		battle.projectiles.spawn_visual_only(p, v, sv, ProjectileManager.KIND_PDC, 1.4)


func on_battle_event(ev_type: String, data: Dictionary) -> void:
	if not Net.is_client():
		return
	_events_received += 1
	match ev_type:
		"full_roster":
			_clear_arena_entities()
			_snap_buf.clear()
			_pending_snaps.clear()
			_has_clock = false
			_sync_epoch = int(data.get("epoch", _sync_epoch + 1))
			battle.time = float(data.get("battle_time", 0.0))
			var res: Array = data.get("reserves", [0, 0])
			reserves_left = [int(res[0]), int(res[1])]
			var ac: Array = data.get("active_cap", [0, 0])
			active_cap = [int(ac[0]), int(ac[1])]
			Net.round_num = int(data.get("round_num", 1))
			var sc: Array = data.get("scores", [0, 0])
			Net.scores = [int(sc[0]), int(sc[1])]
			for sd in data.get("ships", []):
				_spawn_client_ship(sd)
			var yid: int = int(data.get("your_ship_id", 0))
			if yid > 0 and _ships_by_id.has(yid):
				_bind_client_local_ship(_ships_by_id[yid])
			else:
				battle.observer = true
		"reserve_wave":
			var res: Array = data.get("reserves", reserves_left)
			reserves_left = [int(res[0]), int(res[1])]
			for sd in data.get("ships", []):
				_spawn_client_ship(sd)
			if battle.hud != null:
				battle.hud.flash("REINFORCEMENTS: %s arrived at %s!" % [String(data.get("sq_name", "")), String(data.get("beacon_name", ""))])
		"ownership":
			var nid: int = int(data.get("net_id", 0))
			var new_own: int = int(data.get("owner_peer", 0))
			var s: Ship = _ships_by_id.get(nid)
			if s != null and is_instance_valid(s):
				s.owner_peer_id = new_own
				s.is_player = (new_own == Net.local_peer_id)
				if new_own == Net.local_peer_id:
					_bind_client_local_ship(s)
					if battle.hud != null:
						battle.hud.flash("IN COMMAND: %s (%s)" % [s.ship_name, s.squadron_name])
		"rail_fire":
			var p: Vector3 = data.get("p", Vector3.ZERO)
			var v: Vector3 = data.get("v", Vector3.FORWARD * 9000.0)
			var sv: Vector3 = data.get("sv", Vector3.ZERO)
			var sid: int = int(data.get("sid", 0))
			if battle.projectiles != null:
				battle.projectiles.spawn_visual_only(p, v, sv, ProjectileManager.KIND_RAIL, 2.5)
			if battle.effects != null:
				var tid: int = battle.effects.rail_trail(p)
				battle.effects.update_rail_trail(tid, p + v * 0.25, true)
			var shooter: Ship = _ships_by_id.get(sid)
			if shooter != null and battle.player == shooter and battle.controller != null:
				battle.controller.add_recoil(v.normalized(), 1.0)
				battle.play_sound("railgun", p, true)
			else:
				battle.play_sound("railgun", p, false)
		"kinetic_hit":
			var tid: int = int(data.get("tid", 0))
			var sid: int = int(data.get("sid", 0))
			var is_rail: bool = bool(data.get("rail", false))
			var bounced: bool = bool(data.get("bounced", false))
			var rep: String = String(data.get("rep", ""))
			var hp: Vector3 = data.get("p", Vector3.ZERO)
			var hn: Vector3 = data.get("n", Vector3.UP)
			var tgt: Ship = _ships_by_id.get(tid)
			var src: Ship = _ships_by_id.get(sid)
			if battle.effects != null:
				if tgt != null and tgt.alive and data.has("local_p"):
					var contact := {"point": data.local_p, "normal": data.local_n, "dir": data.dir,
						"through": data.has("exit_point"), "leak": data.leak, "box": AABB(), "penetrated": not bounced}
					if contact.through:
						contact.exit_point = data.exit_point
						contact.exit_normal = data.exit_normal
						contact.exit_leak = data.exit_leak
					if data.leak and tgt.crew_sys != null:
						tgt.crew_sys._breach_pos[tgt.structure.section_at(data.local_p)] = data.local_p
					if is_rail:
						battle.effects.rail_hit(tgt, contact, not bounced)
					else:
						battle.effects.small_impact(tgt, contact)
				if bounced:
					battle.effects.ricochet(hp, hn, hn, tgt.velocity if tgt != null else Vector3.ZERO, is_rail)
				else:
					battle.effects.spark(hp)
			if src != null and src == battle.player and is_rail and battle.hud != null:
				battle.hud.hit_report("HIT %s: %s" % [tgt.ship_name if tgt else "?", rep], Color(0.75, 0.8, 0.85) if bounced else Color(1.0, 0.85, 0.4))
				battle.sfx.play("hit_confirm", -4.5 if bounced else 0.5, 0.72 if bounced else 1.08)
			if tgt != null and tgt == battle.player and battle.hud != null:
				var push := (tgt.position - src.position).normalized() if src != null else -tgt.forward()
				if is_rail:
					battle.controller.add_impact_jolt(push, 0.34 if bounced else 0.85)
					battle.hud.damage_flash(0.20 if bounced else 0.52, push)
					battle.sfx.play("rail_ricochet" if bounced else "rail_pen")
					battle.hud.hit_report("RAILGUN HIT FROM %s: %s" % [src.ship_name if src else "?", rep], Color(1.0, 0.35, 0.3))
				else:
					battle.controller.add_impact_jolt(push, 0.05)
					battle.hud.damage_flash(0.03, push)
		"torp_hit":
			var tid: int = int(data.get("tid", 0))
			var sid: int = int(data.get("sid", 0))
			var tuid: int = int(data.get("uid", 0))
			var hp: Vector3 = data.get("p", Vector3.ZERO)
			var rep: String = String(data.get("rep", ""))
			if tuid > 0 and _torps_by_uid.has(tuid):
				var hit_tp: Torpedo = _torps_by_uid[tuid]
				_torps_by_uid.erase(tuid)
				_torp_last_seen.erase(tuid)
				if hit_tp != null and is_instance_valid(hit_tp):
					hit_tp.alive = false
					battle.torpedoes.erase(hit_tp)
					hit_tp.queue_free()
			var tgt: Ship = _ships_by_id.get(tid)
			var src: Ship = _ships_by_id.get(sid)
			if battle.effects != null:
				battle.effects.warhead(hp, data.get("vel", Vector3.ZERO))
				if tgt != null and data.has("local_p"):
					var scar_sz := clampf(maxf(Torpedo.BLAST_R * 0.78, tgt.length * 0.15), 12.0, 48.0)
					battle.effects.blast_scars(tgt, data.local_p, scar_sz, 1.0)
			battle.play_sound("hull_hit", hp, tgt == battle.player)
			if src != null and src == battle.player and battle.hud != null:
				battle.hud.hit_report("TORPEDO HIT %s: %s" % [tgt.ship_name if tgt else "?", rep], Color(1.0, 0.85, 0.4))
			if tgt != null and tgt == battle.player and battle.hud != null:
				battle.controller.add_impact_jolt((tgt.position - hp).normalized(), 1.35)
				battle.hud.damage_flash(0.95, (tgt.position - hp).normalized())
				battle.hud.hit_report("TORPEDO IMPACT: %s" % rep, Color(1.0, 0.35, 0.3))
		"crew_overboard":
			var s: Ship = _ships_by_id.get(data.nid)
			if s != null:
				for c in s.crew:
					if c.slot == data.launch.slot:
						s.crew_sys.leave_ship(c, data.launch)
						break
		"chunk_break":
			var s: Ship = _ships_by_id.get(data.nid)
			if s != null:
				if data.has("manifest"):
					_sync_manifest(s, data.manifest)
				s.structure.apply_remote_chunks(data.get("chunks", PackedInt32Array()),
					int(data.get("seed", 0)), data.get("release", {}), data.get("hit_dirs", {}))
		"breakup":
			var s: Ship = _ships_by_id.get(data.nid)
			if s != null:
				if data.has("manifest"):
					_sync_manifest(s, data.manifest)
				s.structure.apply_remote_break(data.attached, data.motion,
					data.get("flare", {}), data.get("release", {}),
					data.get("seam_chunks", PackedInt32Array()), int(data.get("seed", 0)),
					data.get("hit_locals", {}), data.get("hit_dirs", {}))
		"frag_impulse":
			var key: Vector3i = data.get("key", Vector3i.ZERO)
			if key.x > 0 and battle.effects != null:
				for fr: ShipFragment in battle.effects.fragments:
					if fr != null and is_instance_valid(fr) and fr.net_key == key:
						fr.sync_impulse(data.pose, data.vel, data.ang_vel, float(data.at), battle.time)
						break
		"ship_destroyed":
			var nid: int = int(data.get("nid", 0))
			var kind: String = String(data.get("kind", "hull"))
			var s: Ship = _ships_by_id.get(nid)
			if s != null and is_instance_valid(s):
				s.alive = false
				s.derelict = true
				if data.has("modules") and data.modules.size() == s.modules.size():
					for i in s.modules.size():
						s.modules[i].hp = data.modules[i]
				if data.has("joints") and data.joints.size() == s.structure.joints.size():
					for i in s.structure.joints.size():
						s.structure.joints[i].hp = data.joints[i]
				s.power_down_wreck()
				if battle.effects != null:
					battle.effects.ship_loss(s, kind, data.get("local_p", Vector3.ZERO), data.get("reach", 0.0))
				if s == battle.player and battle.hud != null:
					var hint := "YOUR SHIP WAS DESTROYED — PRESS F4 TO COMMAND ANOTHER AI SHIP!" if is_fleet_mode() else "YOUR SHIP HAS BEEN DESTROYED"
					battle.hud.player_down(hint)
		"log":
			if battle.hud != null:
				var nid: int = int(data.get("nid", 0))
				var s: Ship = _ships_by_id.get(nid) if nid > 0 else null
				battle.hud.add_log(String(data.get("t", "")), int(data.get("sev", 0)), int(data.get("fac", -1)), s != null and s == battle.player)
		"round_over":
			Net.match_phase = Net.MatchPhase.ROUND_OVER
			var sc: Array = data.get("scores", Net.scores)
			Net.scores = [int(sc[0]), int(sc[1])]
			_round_banner = String(data.get("banner", "ROUND OVER"))
			_round_banner_until = battle.time + float(data.get("next_in", ROUND_OVER_WAIT))
			if battle.hud != null:
				battle.hud.flash(_round_banner)
		"round_reset":
			Net.round_num = int(data.get("round_num", Net.round_num + 1))
			var sc: Array = data.get("scores", Net.scores)
			Net.scores = [int(sc[0]), int(sc[1])]
			Net.match_phase = Net.MatchPhase.IN_BATTLE
			_round_banner = ""
			_clear_arena_entities()
			_snap_buf.clear()
			_pending_snaps.clear()
			_has_clock = false
		"match_end":
			Net.match_phase = Net.MatchPhase.MATCH_OVER
			battle.ended = true
			battle.end_time = battle.time
			var wf: int = int(data.get("winner", -1))
			battle.winner = wf
			var sc: Array = data.get("scores", Net.scores)
			Net.scores = [int(sc[0]), int(sc[1])]
			_show_end_local(wf, String(data.get("title", "MATCH OVER")), String(data.get("summary", "")))


func _spawn_client_ship(sd: Dictionary) -> Ship:
	var nid: int = int(sd.net_id)
	if _ships_by_id.has(nid):
		return _ships_by_id[nid] as Ship
	var cid: String = String(sd.class_id)
	var def := ShipDefs.get_def(cid)
	var s := Ship.new()
	s.setup(def, String(sd.ship_name), battle)
	s.faction_id = int(sd.faction_id)
	s.faction = "MCRN" if s.faction_id == 0 else "UNN"
	s.net_id = nid
	s.net_remote = true
	s.squadron_idx = int(sd.get("sq_idx", 0))
	s.squadron_name = String(sd.get("sq_name", ""))
	s.owner_peer_id = int(sd.get("owner_peer", 0))
	s.is_player = (s.owner_peer_id == Net.local_peer_id)
	s.alive = bool(sd.get("alive", true))
	s.derelict = bool(sd.get("derelict", false))
	battle.add_child(s)
	s.position = sd.pos
	s.prev_position = sd.pos
	s.sim_pos = sd.pos
	s.velocity = sd.vel
	var b := Basis(sd.rot as Quaternion).orthonormalized()
	s.global_basis = b
	s.sim_basis = b
	s.sim_inv_basis = b.transposed()
	s.reset_physics_interpolation()
	s.battle_idx = battle.ships.size()
	battle.ships.append(s)
	_ships_by_id[nid] = s
	if sd.has("manifest"):
		_sync_manifest(s, sd.manifest)
	if sd.has("identities"):
		for c: CrewMember in s.crew:
			if not sd.identities.has(c.slot):
				continue
			var profile: Array = sd.identities[c.slot]
			c.name = profile[0]
			c.origin = profile[1]
			var traits: Vector4 = profile[2]
			c.g_tolerance = traits.x
			c.zero_g_agility = traits.y
			c.juice_discipline = traits.z
			c.skill = traits.w
		s.crew_sys._refresh_cache()
	s.structure.apply_remote_break(sd.get("attached", s.structure.attached), {})
	if sd.has("chunks"):
		s.structure.apply_chunk_mask_silent(sd.chunks)
	if not s.alive:
		s.power_down_wreck()
	return s


func _bind_client_local_ship(s: Ship) -> void:
	if battle.player != null and is_instance_valid(battle.player) and battle.player != s:
		battle.player.is_player = false
	battle.player = s
	battle.observer = false
	s.is_player = true
	_local_ship_net_id = s.net_id
	if battle.controller != null:
		battle.controller.ship = s
		battle.controller.aim_basis = s.global_basis
		battle.controller.throttle_g = minf(3.0, float(s.def.max_g))
		battle.controller.flight_assist.reset()
		battle.controller.fire_control.reset()
	if battle.hud != null:
		battle.hud._down_text = ""
		if not battle.hud.mp_hud.show_squadrons and not battle.ended and DisplayServer.get_name() != "headless":
			battle.capture_flight_input()


func _show_end_local(win_f: int, title: String, summary: String) -> void:
	if battle.hud != null:
		battle.hud.show_end(title, summary)


# --- Automated Multi-Client Verification Harness -----------------------------

func _step_mp_test_harness(dt: float) -> void:
	if Net.is_client() and Net.cli_hud_shot_at > 0.0 and battle.time >= Net.cli_hud_shot_at:
		if _mp_hud_shot_stage == 0:
			_mp_hud_shot_stage = 1
			Game.save_screenshot("mp_battle_hud")
			if battle.hud != null and battle.hud.mp_hud != null:
				battle.hud.mp_hud.show_squadrons = true
		elif _mp_hud_shot_stage == 1 and battle.time >= Net.cli_hud_shot_at + 0.35:
			_mp_hud_shot_stage = 2
			Game.save_screenshot("mp_battle_f4_roster")
			Net.disconnect_net()
			battle.finish_test()
			return
	if Net.cli_test_seconds <= 0.0:
		return
	_mp_test_elapsed += dt
	# Server test hooks for verifying reserve waves & First-to-X round progression.
	if Net.is_server():
		if not _mp_kill_wave_done and Net.cli_test_kill_wave > 0.0 and battle.time >= Net.cli_test_kill_wave and is_fleet_mode():
			_mp_kill_wave_done = true
			var killed := 0
			for s in battle.ships:
				if s.faction_id == 1 and s.owner_peer_id == 0 and not s.is_out():
					s.destroy("Test squadron depletion", null)
					killed += 1
					if killed >= MpConfig.SQUADRON_SIZE:
						break
			print("[mp-test] server depleted %d UNN AI ships at t=%.1f to trigger reserve squadron wave" % [killed, battle.time])
		if not _mp_kill_peer_done and Net.cli_kill_peer_at > 0.0 and battle.time >= Net.cli_kill_peer_at:
			_mp_kill_peer_done = true
			for pid in peer_ships:
				if pid != 1:
					var ps: Ship = peer_ships[pid]
					if ps != null and is_instance_valid(ps) and not ps.is_out():
						print("[mp-test] server destroying peer %d ship %s at t=%.1f" % [pid, ps.ship_name, battle.time])
						ps.destroy("Test peer ship destruction", null)
						break
		if not Net._return_lobby_done and Net.cli_return_lobby_at > 0.0 and battle.time >= Net.cli_return_lobby_at:
			Net._return_lobby_done = true
			print("[mp-test] server returning all players to lobby at t=%.1f for Match #2!" % battle.time)
			Net.return_all_to_lobby()
			return
		if Net.cli_test_force_round > 0.0 and not is_fleet_mode() and not battle.ended and _round_over_timer <= 0.0:
			if _mp_forced_round < Net.round_num and battle.time >= Net.cli_test_force_round:
				_mp_forced_round = Net.round_num
				for s in battle.ships:
					if s.faction_id == 1 and not s.is_out():
						s.destroy("Test round elimination", null)
				print("[mp-test] server eliminated UNN in round %d at t=%.1f" % [Net.round_num, battle.time])
	# Client automated scripted inputs: exercises EVERY real player control path!
	_mp_test_fire_rail = false
	_mp_test_flip = false
	if Net.is_client() and battle.player != null and battle.controller != null:
		battle.controller.test_mode = true
		var pl: Ship = battle.player
		if pl.alive:
			var tgt := _nearest_enemy_for(pl)
			if tgt != null:
				pl.target = tgt
				var dir := (tgt.position - pl.position).normalized()
				var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
				battle.controller.aim_basis = Basis.looking_at(dir, up)
			battle.controller.throttle_g = minf(6.0, float(pl.def.max_g))
			battle.controller.flight_assist.cruise_burn = (_mp_test_elapsed > 1.0 and _mp_test_elapsed < 4.5)
			battle.controller.flight_assist.evasive_jink = (_mp_test_elapsed > 2.5 and _mp_test_elapsed < 4.0)
			_mp_test_flip = (_mp_test_elapsed > 4.5 and _mp_test_elapsed < 6.0)
			_mp_test_fire_rail = (_mp_test_elapsed > 2.0 and _mp_test_elapsed < 9.0)
			# Exercise discrete reliable actions over the wire!
			if _mp_test_actions_stage == 0 and _mp_test_elapsed >= 2.2:
				_mp_test_actions_stage = 1
				Net.send_action_to_server("launch_torpedo")
				Net.send_action_to_server("brace_crew")
			elif _mp_test_actions_stage == 1 and _mp_test_elapsed >= 3.6:
				_mp_test_actions_stage = 2
				Net.send_action_to_server("pdc_mode")
				Net.send_action_to_server("juice")
			elif _mp_test_actions_stage == 2 and _mp_test_elapsed >= 5.0:
				_mp_test_actions_stage = 3
				Net.send_action_to_server("torpedo_salvo")
			# Adversarial security/robustness probes (malformed input + illegal ship takeovers!)
			if Net.cli_test_adversarial and not _mp_adv_done and _mp_test_elapsed >= 4.0:
				_mp_adv_done = true
				# 1. Truncated / garbage binary input packet (must be ignored safely!)
				Net.send_input_to_server(PackedByteArray([1, 2, 3, 4]))
				# 2. Invalid net_id takeover (must be rejected!)
				handle_take_ship(Net.local_peer_id, 99999)
				# 3. Enemy ship takeover attempt (must be rejected!)
				if tgt != null:
					handle_take_ship(Net.local_peer_id, tgt.net_id)
				# 4. Another human player's ship takeover attempt (must be rejected!)
				for s in battle.ships:
					if s != pl and s.faction_id == pl.faction_id and s.owner_peer_id > 0:
						handle_take_ship(Net.local_peer_id, s.net_id)
						break
		if not _mp_takeover_done and Net.cli_takeover_at > 0.0 and _mp_test_elapsed >= Net.cli_takeover_at:
			_mp_takeover_done = true
			for s in battle.ships:
				if s != pl and s.faction_id == pl.faction_id and s.owner_peer_id == 0 and not s.is_out():
					print("[mp-test] client '%s' requesting mid-battle takeover of %s (net_id=%d)" % [Net.local_name, s.ship_name, s.net_id])
					handle_take_ship(Net.local_peer_id, s.net_id)
					break
		if not _mp_disc_done and Net.cli_disconnect_at > 0.0 and _mp_test_elapsed >= Net.cli_disconnect_at:
			_mp_disc_done = true
			print("[mp-test] client '%s' simulating disconnect at t=%.1f" % [Net.local_name, _mp_test_elapsed])
			_write_mp_log("disconnect_test_done")
			Net.disconnect_net()
			battle.finish_test()
			return

	_mp_log_accum += dt
	if _mp_log_accum >= 1.0:
		_mp_log_accum -= 1.0
		_record_sync_sample()

	if _mp_test_elapsed >= Net.cli_test_seconds:
		_record_sync_sample()
		_write_mp_log("finished")
		Net.disconnect_net()
		battle.finish_test()


func _nearest_enemy_for(pl: Ship) -> Ship:
	var best: Ship = null
	var best_d2 := INF
	for s in battle.ships:
		if s.faction_id != pl.faction_id and s.alive and not s.derelict and not s.hidden:
			var d2 := pl.position.distance_squared_to(s.position)
			if d2 < best_d2:
				best_d2 = d2
				best = s
	return best


func _record_sync_sample() -> void:
	var ships_snap: Dictionary = {}
	for s in battle.ships:
		var rshots := 0
		for rg in s.railguns:
			rshots += rg.shots
		ships_snap[str(s.net_id)] = {
			"name": s.ship_name,
			"fac": s.faction_id,
			"own": s.owner_peer_id,
			"alive": s.alive,
		"attached": s.structure.attached,
			"p": [snappedf(s.position.x, 0.1), snappedf(s.position.y, 0.1), snappedf(s.position.z, 0.1)],
			"v": [snappedf(s.velocity.x, 0.1), snappedf(s.velocity.y, 0.1), snappedf(s.velocity.z, 0.1)],
			"cond": snappedf(s.condition(), 0.01),
			"torps": s.torpedoes_left,
			"juice": s.juice,
			"pdc_mode": s.pdc_mode,
			"brace": s.crew_sys.brace_order if s.crew_sys != null else false,
			"rail_shots": rshots,
		}
	var pl: Ship = battle.player
	_mp_log_rows.append({
		"wall_s": snappedf(_mp_test_elapsed, 0.01),
		"battle_t": snappedf(battle.time, 0.01),
		"epoch": _sync_epoch,
		"role": "SERVER" if Net.is_server() else "CLIENT",
		"name": Net.local_name,
		"peer_id": Net.local_peer_id,
		"ping_ms": Net.ping_ms,
		"interp_delay": snappedf(_interp_delay, 0.001),
		"snaps_rx": _snaps_received,
		"partial_snaps": _partial_snaps_committed,
		"stale_dropped": _stale_epoch_dropped,
		"details_rx": _details_received,
		"events_rx": _events_received,
		"pdc_batches_rx": _pdc_batches_received,
		"ack_seq": _ack_input_seq,
		"max_jump": snappedf(_max_pos_jump, 0.1),
		"local_ship_id": _local_ship_net_id,
		"local_alive": pl.alive if (pl != null and is_instance_valid(pl)) else false,
		"match_state": _server_match_state,
		"active_alive": active_alive.duplicate(),
		"reserves": reserves_left.duplicate(),
		"round": Net.round_num,
		"scores": Net.scores.duplicate(),
		"phase": Net.match_phase,
		"n_ships": battle.ships.size(),
		"n_torps": battle.torpedoes.size(),
		"torps_launched": battle.stats.get("torps_launched", [0, 0]).duplicate(),
		"ships": ships_snap,
	})


func _write_mp_log(reason: String) -> void:
	var summary := "[mp-verify] %s (%s peer=%d) reason=%s t=%.1f snaps=%d details=%d events=%d pdc_batches=%d ping=%dms interp=%.0fms ships=%d active=%s res=%s round=%d scores=%s my_ship=%d" % [
		Net.local_name, "SERVER" if Net.is_server() else "CLIENT", Net.local_peer_id, reason,
		battle.time, _snaps_received, _details_received, _events_received, _pdc_batches_received,
		Net.ping_ms, _interp_delay * 1000.0, battle.ships.size(), str(active_alive), str(reserves_left),
		Net.round_num, str(Net.scores), _local_ship_net_id
	]
	print(summary)
	if Net.cli_log_path != "":
		var f := FileAccess.open(Net.cli_log_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({
				"summary": summary,
				"fluidity": _build_fluidity_report(),
				"samples": _mp_log_rows,
			}))
			f.close()


func _pct(arr: PackedFloat32Array, q: float) -> float:
	if arr.is_empty():
		return 0.0
	var s := arr.duplicate()
	s.sort()
	return s[clampi(int(float(s.size() - 1) * q), 0, s.size() - 1)]


func _build_fluidity_report() -> Dictionary:
	var rt_min := 0.0
	var rt_max := 0.0
	var rt_std := 0.0
	if not _fl_rt_steps.is_empty():
		rt_min = _fl_rt_steps[0]
		rt_max = _fl_rt_steps[0]
		var mean := 0.0
		for v in _fl_rt_steps:
			mean += v
			if v < rt_min: rt_min = v
			if v > rt_max: rt_max = v
		mean /= float(_fl_rt_steps.size())
		var var_sum := 0.0
		for v in _fl_rt_steps:
			var d := v - mean
			var_sum += d * d
		rt_std = sqrt(var_sum / float(_fl_rt_steps.size()))
	var avg_fms := 0.0
	var under_167 := 0
	for fm in _fl_frame_ms:
		avg_fms += fm
		if fm <= 16.9:
			under_167 += 1
	if not _fl_frame_ms.is_empty():
		avg_fms /= float(_fl_frame_ms.size())
	return {
		"pl_jerk_med_m": snappedf(_pct(_fl_pl_jerks, 0.50), 0.001),
		"pl_jerk_p95_m": snappedf(_pct(_fl_pl_jerks, 0.95), 0.001),
		"pl_jerk_p99_m": snappedf(_pct(_fl_pl_jerks, 0.99), 0.001),
		"pl_jerk_max_m": snappedf(_pct(_fl_pl_jerks, 1.00), 0.001),
		"all_jerk_med_m": snappedf(_pct(_fl_all_jerks, 0.50), 0.001),
		"all_jerk_p95_m": snappedf(_pct(_fl_all_jerks, 0.95), 0.001),
		"all_jerk_p99_m": snappedf(_pct(_fl_all_jerks, 0.99), 0.001),
		"rt_min_ms": snappedf(rt_min * 1000.0, 0.01),
		"rt_max_ms": snappedf(rt_max * 1000.0, 0.01),
		"rt_std_ms": snappedf(rt_std * 1000.0, 0.01),
		"clock_freezes": _fl_clock_freezes,
		"clock_snaps": _fl_clock_snaps,
		"torp_flickers": _fl_torp_flickers,
		"extrap_pct": snappedf(100.0 * float(_fl_extrap_ticks) / maxf(1.0, float(_fl_total_ticks)), 0.1),
		"frame_avg_ms": snappedf(avg_fms, 0.05),
		"frame_p95_ms": snappedf(_pct(_fl_frame_ms, 0.95), 0.05),
		"frame_p99_ms": snappedf(_pct(_fl_frame_ms, 0.99), 0.05),
		"frame_pct_60fps": snappedf(100.0 * float(under_167) / maxf(1.0, float(_fl_frame_ms.size())), 0.1),
		"n_frames": _fl_frame_ms.size(),
	}
