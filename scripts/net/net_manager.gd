extends Node
## Authoritative Multiplayer Network Manager (autoload "Net").
##
## Owns HybridMultiplayerPeer / ENetMultiplayerPeer connection lifecycle (UDP +
## Direct WebSocket + WebSocket Relay cross-play), lobby state, player roster,
## squadron/ship slot claims, point-buy validation, ping/RTT tracking, optional
## latency/jitter/packet-loss simulation for local testing, and the permanent
## RPC bus to the active Battle's NetBattleSync (zero scene-transition RPC races).

signal lobby_updated
signal connection_changed(connected: bool, reason: String)
signal chat_received(sender: String, faction_id: int, text: String)
signal match_starting
signal returned_to_lobby
signal relay_ready(room_code: String, join_url: String)

enum Role { OFFLINE, SERVER, CLIENT }
enum MatchPhase { LOBBY, IN_BATTLE, ROUND_OVER, MATCH_OVER }

const MP_LOBBY_SCENE := "res://scenes/mp_lobby.tscn"
const DEFAULT_RELAY_PORT := 24682

var role: int = Role.OFFLINE
var match_phase: int = MatchPhase.LOBBY
var local_peer_id: int = 1
var local_name: String = "Commander"
var host_address: String = "127.0.0.1"
var host_port: int = MpConfig.DEFAULT_PORT
var ws_port: int = MpConfig.DEFAULT_PORT + 1
var relay_url: String = ""
var relay_code: String = ""
var relay_join_url: String = ""
var _ws_port_explicit: bool = false

# Authoritative lobby & match state (synced to all clients).
var lobby_cfg: Dictionary = {}
var players: Dictionary = {}              # peer_id (int) -> Dictionary
var squadron_slots: Array[Dictionary] = []
var chat_history: Array[Dictionary] = []
var round_num: int = 1
var scores: Array[int] = [0, 0]
var ping_ms: int = 0

# Active battle synchronizer (set by Battle when in multiplayer).
var active_sync: Node = null

# Simulated network conditions (for thorough localhost testing with delayed clients).
var sim_delay_ms: float = 0.0
var sim_jitter_ms: float = 0.0
var sim_loss: float = 0.0
var _sim_rng := RandomNumberGenerator.new()
var _delayed_pkts: Array = []   # [deliver_usec: int, callable: Callable]

# CLI / automated multiplayer harness options.
var cli_server := false
var cli_connect := ""
var cli_auto_ready := false
var cli_auto_start := 0         # server starts battle once >= this many players are ready (or connected)
var cli_team := -1              # -1 auto, 0 MCRN, 1 UNN
var cli_ship := ""              # preferred class_id
var cli_test_seconds := 0.0
var cli_log_path := ""
var cli_menu_shot := false
var cli_takeover_at := -1.0     # test hook: trigger mid-battle AI ship takeover at this battle time
var cli_disconnect_at := -1.0   # test hook: disconnect client at this battle time
var cli_test_kill_wave := -1.0  # test hook (server): destroy 5 UNN AI ships at t to verify reserve spawn
var cli_test_force_round := -1.0 # test hook (server): destroy UNN ships at t each round to verify First-to-X
var cli_round_wait := 5.5       # seconds between rounds (overridable for fast automated tests)
var cli_hud_shot_at := -1.0     # capture live MP battle HUD + F4 squadron roster screenshot at battle time t
var cli_host_play := false      # host as listen-server player (peer 1 flies a ship!) instead of dedicated
var cli_late_join_delay := 0.0  # client waits N seconds before connecting (tests live mid-battle late join)
var cli_test_adversarial := false # client sends malformed inputs & illegal takeovers to verify server rejects them
var cli_kill_peer_at := -1.0    # server destroys a connected client's ship at t to test death->F4 takeover recovery
var cli_return_lobby_at := -1.0 # server returns all players to lobby at t (tests full Match1->Lobby->Match2 cycle)
var cli_slot_race := 0          # client tries to claim this exact lobby slot_id on join (tests contention race)
var _return_lobby_done := false

var _ping_timer: float = 0.0
var _peer_ping_sent: Dictionary = {}      # seq -> ticks_msec
var _ping_seq: int = 0
var _auto_start_cd: float = -1.0
var _connect_elapsed: float = 0.0
const CONNECT_TIMEOUT_SEC := 7.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	lobby_cfg = MpConfig.default_lobby_config()
	squadron_slots = MpConfig.build_fleet_roster(lobby_cfg)
	_sim_rng.seed = 0x51A7C0DE
	_parse_net_args()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	if cli_server:
		call_deferred("_boot_cli_server")
	elif cli_connect != "":
		call_deferred("_boot_cli_client")


func _exit_tree() -> void:
	disconnect_net()


func _effective_net_args() -> PackedStringArray:
	var args := OS.get_cmdline_user_args()
	if not OS.has_feature("web"):
		return args
	var raw := str(JavaScriptBridge.eval("JSON.stringify(Array.from(new URLSearchParams(window.location.search).entries()))", true))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Array:
		return args
	for pair: Variant in parsed:
		if not pair is Array or pair.size() < 2:
			continue
		var k := str(pair[0]).strip_edges().replace("_", "-")
		var v := str(pair[1]).strip_edges()
		if k in ["connect", "server"] and v != "":
			args.append("--connect=" + v)
		elif k == "relay" and v != "":
			args.append("--relay=" + v)
		elif k == "name" and v != "":
			args.append("--name=" + v)
		elif k == "host" and (v == "" or v == "1" or v == "true"):
			args.append("--server")
			args.append("--mp-host-play")
	return args


func default_relay_url() -> String:
	if relay_url != "":
		return relay_url
	if Settings.relay_url != "":
		return Settings.relay_url
	if OS.has_feature("web"):
		var host := str(JavaScriptBridge.eval("window.location.hostname || ''", true)).strip_edges()
		var proto := str(JavaScriptBridge.eval("window.location.protocol || ''", true)).strip_edges()
		if host == "127.0.0.1" or host == "localhost" or host == "":
			return "ws://127.0.0.1:%d" % DEFAULT_RELAY_PORT
		return "%s://%s/relay" % ["wss" if proto == "https:" else "ws", host]
	return ""


func _parse_net_args() -> void:
	for a in _effective_net_args():
		if a == "--server":
			cli_server = true
		elif a.begins_with("--port="):
			host_port = int(a.substr(7))
			if not _ws_port_explicit:
				ws_port = host_port + 1
		elif a.begins_with("--ws-port="):
			ws_port = int(a.substr(10))
			_ws_port_explicit = true
		elif a.begins_with("--relay="):
			relay_url = a.substr(8).strip_edges().trim_suffix("/")
		elif a.begins_with("--connect="):
			cli_connect = a.substr(10)
		elif a.begins_with("--name="):
			local_name = a.substr(7)
		elif a.begins_with("--mp-mode="):
			var m := a.substr(10).to_lower()
			lobby_cfg["mode"] = MpConfig.Mode.PLAYER_ONLY if (m == "skirmish" or m == "player_only" or m == "players") else MpConfig.Mode.FLEET_BATTLE
		elif a.begins_with("--active-preset="):
			lobby_cfg["active_preset"] = clampi(int(a.substr(16)), 0, MpConfig.ACTIVE_PRESETS.size() - 1)
		elif a.begins_with("--first-to="):
			lobby_cfg["first_to"] = clampi(int(a.substr(11)), 1, 15)
		elif a.begins_with("--budget="):
			lobby_cfg["budget"] = maxi(100, int(a.substr(9)))
			lobby_cfg["point_budget"] = lobby_cfg["budget"]
		elif a.begins_with("--net-delay-ms="):
			sim_delay_ms = maxf(0.0, float(a.substr(15)))
		elif a.begins_with("--net-jitter-ms="):
			sim_jitter_ms = maxf(0.0, float(a.substr(16)))
		elif a.begins_with("--net-loss="):
			sim_loss = clampf(float(a.substr(11)), 0.0, 0.5)
		elif a == "--mp-auto-ready":
			cli_auto_ready = true
		elif a.begins_with("--mp-auto-start="):
			cli_auto_start = maxi(1, int(a.substr(16)))
		elif a.begins_with("--mp-team="):
			var ts := a.substr(10).to_upper()
			cli_team = 0 if ts == "MCRN" else (1 if ts == "UNN" else -1)
		elif a.begins_with("--mp-ship="):
			cli_ship = a.substr(10)
		elif a.begins_with("--mp-test-seconds="):
			cli_test_seconds = float(a.substr(18))
		elif a.begins_with("--mp-log="):
			cli_log_path = a.substr(9)
		elif a == "--mp-lobby-shot":
			cli_menu_shot = true
		elif a.begins_with("--mp-takeover-at="):
			cli_takeover_at = float(a.substr(17))
		elif a.begins_with("--mp-disconnect-at="):
			cli_disconnect_at = float(a.substr(19))
		elif a.begins_with("--mp-test-kill-wave="):
			cli_test_kill_wave = float(a.substr(20))
		elif a.begins_with("--mp-test-force-round="):
			cli_test_force_round = float(a.substr(22))
		elif a.begins_with("--mp-round-wait="):
			cli_round_wait = maxf(0.5, float(a.substr(16)))
		elif a.begins_with("--mp-hud-shot="):
			cli_hud_shot_at = float(a.substr(14))
		elif a == "--mp-host-play":
			cli_host_play = true
		elif a.begins_with("--mp-late-join-delay="):
			cli_late_join_delay = maxf(0.0, float(a.substr(21)))
		elif a == "--mp-test-adversarial":
			cli_test_adversarial = true
		elif a.begins_with("--mp-kill-peer-at="):
			cli_kill_peer_at = float(a.substr(18))
		elif a.begins_with("--mp-return-lobby-at="):
			cli_return_lobby_at = float(a.substr(21))
		elif a.begins_with("--mp-slot-race="):
			cli_slot_race = int(a.substr(15))
	squadron_slots = MpConfig.build_fleet_roster(lobby_cfg)


func _boot_cli_server() -> void:
	var rurl := relay_url if relay_url != "" else (default_relay_url() if OS.has_feature("web") else "")
	var err := host_server(host_port, local_name, not cli_host_play, rurl)
	if err != OK:
		printerr("[net] failed to start dedicated server on port %d: %s" % [host_port, error_string(err)])
		if not OS.has_feature("web"):
			get_tree().quit(1)
		return
	if OS.has_feature("web"):
		get_tree().change_scene_to_file(MP_LOBBY_SCENE)
	print("[net] %s server listening (%s, mode=%s, first_to=%d, budget=%d)" % [
		"listen" if cli_host_play else "dedicated",
		transport_summary(),
		"PLAYER_ONLY" if int(lobby_cfg.mode) == MpConfig.Mode.PLAYER_ONLY else "FLEET_75v50",
		int(lobby_cfg.first_to),
		int(lobby_cfg.point_budget),
	])
	if cli_auto_start > 0:
		print("[net] waiting for %d player(s) to auto-start match..." % cli_auto_start)


func _boot_cli_client() -> void:
	if cli_late_join_delay > 0.0:
		var delay := cli_late_join_delay
		cli_late_join_delay = 0.0
		get_tree().create_timer(delay).timeout.connect(_boot_cli_client)
		return
	var target := cli_connect.strip_edges()
	var port := host_port
	var is_url := target.begins_with("ws://") or target.begins_with("wss://")
	if not is_url and target.contains(":"):
		var parts := target.split(":")
		target = parts[0]
		port = int(parts[1])
	get_tree().change_scene_to_file(MP_LOBBY_SCENE)
	var err := join_server(target, port, local_name)
	if err != OK:
		printerr("[net] failed to connect to %s: %s" % [target, error_string(err)])
		if not OS.has_feature("web"):
			get_tree().quit(1)
		return
	print("[net] client '%s' connecting to %s (sim delay=%.0fms jitter=%.0fms loss=%.1f%%)" % [
		local_name, target, sim_delay_ms, sim_jitter_ms, sim_loss * 100.0
	])


func is_multiplayer() -> bool:
	return role != Role.OFFLINE


func is_server() -> bool:
	return role == Role.SERVER


func is_client() -> bool:
	return role == Role.CLIENT


func is_dedicated_server() -> bool:
	return role == Role.SERVER and not cli_host_play and (cli_server or DisplayServer.get_name() == "headless")


func local_player_info() -> Dictionary:
	return players.get(local_peer_id, {})


func _process(dt: float) -> void:
	if not _delayed_pkts.is_empty():
		var now_u := Time.get_ticks_usec()
		var kept: Array = []
		for item in _delayed_pkts:
			if now_u >= int(item[0]):
				(item[1] as Callable).call()
			else:
				kept.append(item)
		_delayed_pkts = kept

	if role == Role.CLIENT and multiplayer.has_multiplayer_peer():
		var cstat := multiplayer.multiplayer_peer.get_connection_status()
		if cstat == MultiplayerPeer.CONNECTION_CONNECTING:
			_connect_elapsed += dt
			if _connect_elapsed >= CONNECT_TIMEOUT_SEC:
				_connect_elapsed = 0.0
				_on_connection_failed()
				return
		elif cstat == MultiplayerPeer.CONNECTION_CONNECTED:
			_connect_elapsed = 0.0
			_ping_timer -= dt
			if _ping_timer <= 0.0:
				_ping_timer = 1.0
				_ping_seq += 1
				_peer_ping_sent[_ping_seq] = Time.get_ticks_msec()
				if _peer_ping_sent.size() > 32:
					_peer_ping_sent.clear()
				var pseq := _ping_seq
				send_with_sim(func():
					if role == Role.CLIENT and multiplayer.has_multiplayer_peer():
						_rpc_ping.rpc_id(1, pseq), false)

	if role == Role.SERVER and match_phase == MatchPhase.LOBBY and cli_auto_start > 0:
		var human_n := _human_player_count()
		var ready_n := _ready_human_count()
		if human_n >= cli_auto_start and ready_n >= cli_auto_start:
			if _auto_start_cd < 0.0:
				_auto_start_cd = 0.6
			else:
				_auto_start_cd -= dt
				if _auto_start_cd <= 0.0:
					_auto_start_cd = -1.0
					start_multiplayer_match()
		else:
			_auto_start_cd = -1.0


func _human_player_count() -> int:
	var n := 0
	for pid in players:
		if bool(players[pid].get("dedicated", false)):
			continue
		n += 1
	return n


func _ready_human_count() -> int:
	var n := 0
	for pid in players:
		if bool(players[pid].get("dedicated", false)):
			continue
		if bool(players[pid].get("ready", false)):
			n += 1
	return n


## Schedules a callable with optional simulated network delay/jitter/loss.
func send_with_sim(cb: Callable, allow_loss := true) -> void:
	if sim_delay_ms <= 0.0 and sim_jitter_ms <= 0.0 and (not allow_loss or sim_loss <= 0.0):
		cb.call()
		return
	if allow_loss and sim_loss > 0.0 and _sim_rng.randf() < sim_loss:
		return
	var jitter := _sim_rng.randf_range(-sim_jitter_ms, sim_jitter_ms) if sim_jitter_ms > 0.0 else 0.0
	var delay_ms := maxf(0.0, sim_delay_ms + jitter)
	if delay_ms <= 0.5:
		cb.call()
		return
	_delayed_pkts.append([Time.get_ticks_usec() + int(delay_ms * 1000.0), cb])


# --- Connection Lifecycle -----------------------------------------------------

func transport_summary() -> String:
	if not multiplayer.has_multiplayer_peer():
		return "OFFLINE"
	var mp := multiplayer.multiplayer_peer
	if mp is HybridMultiplayerPeer:
		return (mp as HybridMultiplayerPeer).transport_summary()
	if mp is ENetMultiplayerPeer:
		return "UDP :%d" % host_port
	return "ONLINE"


func host_server(port: int = MpConfig.DEFAULT_PORT, callsign := "Commander", dedicated := false, p_relay_url := "") -> Error:
	disconnect_net()
	host_port = port
	var bind_ws_port := ws_port if _ws_port_explicit else (port + 1)
	ws_port = bind_ws_port
	local_name = callsign.strip_edges() if not callsign.strip_edges().is_empty() else "Host"
	var use_relay := p_relay_url.strip_edges().trim_suffix("/")
	if OS.has_feature("web") and use_relay.is_empty():
		use_relay = default_relay_url()
	if use_relay != "":
		relay_url = use_relay
	var peer := HybridMultiplayerPeer.new()
	var err := peer.create_server(0 if OS.has_feature("web") else port, 0 if OS.has_feature("web") else bind_ws_port, MpConfig.MAX_PLAYERS, use_relay)
	if err != OK:
		return err
	peer.relay_ready.connect(_on_relay_ready)
	peer.relay_failed.connect(_on_relay_failed)
	multiplayer.multiplayer_peer = peer
	var sm := multiplayer as SceneMultiplayer
	if sm != null:
		sm.server_relay = false
	role = Role.SERVER
	local_peer_id = 1
	match_phase = MatchPhase.LOBBY
	round_num = 1
	scores = [0, 0]
	players.clear()
	chat_history.clear()
	squadron_slots = MpConfig.build_fleet_roster(lobby_cfg)
	if not dedicated:
		_register_player_server(1, local_name, false)
	lobby_updated.emit()
	connection_changed.emit(true, "Hosting (%s)" % peer.transport_summary())
	return OK


func _on_relay_ready(code: String, join_url: String) -> void:
	relay_code = code
	relay_join_url = join_url
	print("[net] relay room ready: %s (%s)" % [code, join_url])
	_append_chat_server("SYSTEM", -1, "Relay room %s ready — friends join code %s or %s" % [code, code, join_url])
	relay_ready.emit(code, join_url)
	connection_changed.emit(true, "Hosting (%s)" % transport_summary())
	lobby_updated.emit()


func _on_relay_failed(reason: String) -> void:
	relay_code = ""
	relay_join_url = ""
	printerr("[net] relay error: %s" % reason)
	if OS.has_feature("web"):
		disconnect_net()
		connection_changed.emit(false, "Relay failed: %s" % reason)
	else:
		_append_chat_server("SYSTEM", -1, "Relay unavailable (%s) — direct UDP/WS listeners still active" % reason)
		lobby_updated.emit()


static func _is_bare_room_code(s: String) -> bool:
	var t := s.strip_edges()
	if t.length() < 4 or t.length() > 10:
		return false
	for i in t.length():
		var c := t.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
		if not ok:
			return false
	return true


func join_server(target: String, port: int = MpConfig.DEFAULT_PORT, callsign := "Pilot", p_relay_url := "") -> Error:
	disconnect_net()
	var clean := target.strip_edges()
	if clean.is_empty():
		clean = "127.0.0.1"
	local_name = callsign.strip_edges() if not callsign.strip_edges().is_empty() else "Pilot"
	if p_relay_url.strip_edges() != "":
		relay_url = p_relay_url.strip_edges().trim_suffix("/")

	# Resolve bare 6-char room code against relay URL (both Web & Desktop).
	if _is_bare_room_code(clean) and (OS.has_feature("web") or relay_url != "" or Settings.relay_url != ""):
		var base := relay_url if relay_url != "" else default_relay_url()
		if base != "":
			clean = "%s/join/%s" % [base.trim_suffix("/"), clean.to_upper()]

	var is_ws := clean.begins_with("ws://") or clean.begins_with("wss://")
	if not is_ws and OS.has_feature("web"):
		# Browser cannot use ENet UDP — promote bare host[:port] to ws:// or wss://.
		var proto := "wss://" if str(JavaScriptBridge.eval("window.location.protocol || ''", true)) == "https:" and not clean.begins_with("127.0.0.1") and not clean.begins_with("localhost") else "ws://"
		if clean.contains(":"):
			clean = proto + clean
		else:
			clean = "%s%s:%d" % [proto, clean, port]
		is_ws = true

	var peer: MultiplayerPeer
	var err: Error = OK
	if is_ws:
		host_address = clean
		host_port = port
		var hp := HybridMultiplayerPeer.new()
		if clean.contains("/join/"):
			err = hp.create_relay_client(clean)
		else:
			err = hp.create_ws_client(clean)
		peer = hp
	else:
		host_address = clean
		host_port = port
		var ep := ENetMultiplayerPeer.new()
		err = ep.create_client(host_address, port)
		if err == OK:
			var srv_pp := ep.get_peer(1)
			if srv_pp != null:
				srv_pp.set_timeout(16, 4000, 8000)
		peer = ep

	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	role = Role.CLIENT
	match_phase = MatchPhase.LOBBY
	_connect_elapsed = 0.0
	players.clear()
	chat_history.clear()
	connection_changed.emit(false, "Connecting to %s..." % (host_address if is_ws else ("%s:%d" % [host_address, port])))
	return OK


func disconnect_net() -> void:
	_delayed_pkts.clear()
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	role = Role.OFFLINE
	match_phase = MatchPhase.LOBBY
	local_peer_id = 1
	relay_code = ""
	relay_join_url = ""
	players.clear()
	active_sync = null
	ping_ms = 0
	round_num = 1
	scores = [0, 0]
	connection_changed.emit(false, "Offline")


func _on_peer_connected(id: int) -> void:
	if role != Role.SERVER:
		return
	print("[net] peer %d connected" % id)
	var ep := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if ep != null:
		var pp := ep.get_peer(id)
		if pp != null:
			pp.set_timeout(16, 4000, 8000)
	# Player will send _rpc_hello with their callsign; register a placeholder immediately.
	if not players.has(id):
		_register_player_server(id, "Pilot-%d" % id, false)
		_broadcast_lobby()


func _on_peer_disconnected(id: int) -> void:
	if role != Role.SERVER:
		return
	print("[net] peer %d disconnected" % id)
	var pname: String = String(players.get(id, {}).get("name", "Pilot-%d" % id))
	# Release any claimed lobby squadron slot.
	for sl in squadron_slots:
		if int(sl.owner_peer) == id:
			sl.owner_peer = 0
	players.erase(id)
	if active_sync != null and active_sync.has_method(&"on_peer_disconnected"):
		active_sync.call(&"on_peer_disconnected", id)
	_append_chat_server("SYSTEM", -1, "%s disconnected — ship handed to AI" % pname)
	_broadcast_lobby()


func _on_connected_to_server() -> void:
	local_peer_id = multiplayer.get_unique_id()
	_connect_elapsed = 0.0
	var ep := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if ep != null:
		var pp := ep.get_peer(1)
		if pp != null:
			pp.set_timeout(16, 4000, 8000)
	print("[net] connected to server as peer %d" % local_peer_id)
	var dest := host_address if (host_address.begins_with("ws://") or host_address.begins_with("wss://")) else ("%s:%d" % [host_address, host_port])
	connection_changed.emit(true, "Connected to %s" % dest)
	_rpc_hello.rpc_id(1, local_name, cli_team, cli_ship, cli_auto_ready)
	if cli_slot_race > 0:
		request_claim_slot(cli_slot_race)


func _on_connection_failed() -> void:
	var dest := host_address if (host_address.begins_with("ws://") or host_address.begins_with("wss://")) else ("%s:%d" % [host_address, host_port])
	print("[net] connection failed to %s" % dest)
	disconnect_net()
	connection_changed.emit(false, "Connection failed")
	if cli_test_seconds > 0.0:
		if cli_log_path != "":
			var f := FileAccess.open(cli_log_path, FileAccess.WRITE)
			if f != null:
				f.store_string(JSON.stringify({"event": "connection_failed", "name": local_name}))
				f.close()
		get_tree().quit(0)


func _on_server_disconnected() -> void:
	print("[net] server disconnected")
	var was_in_battle := match_phase != MatchPhase.LOBBY
	if cli_test_seconds > 0.0 and active_sync != null and active_sync.has_method(&"_write_mp_log"):
		active_sync.call(&"_write_mp_log", "server_disconnected")
	disconnect_net()
	connection_changed.emit(false, "Disconnected from server")
	if cli_test_seconds > 0.0:
		get_tree().quit(0)
		return
	if was_in_battle:
		Game.return_to_menu()


# --- Server Lobby Logic -------------------------------------------------------

func _pick_balanced_team() -> int:
	var c0 := 0
	var c1 := 0
	for pid in players:
		if bool(players[pid].get("dedicated", false)):
			continue
		if int(players[pid].team) == 0:
			c0 += 1
		else:
			c1 += 1
	return 0 if c0 <= c1 else 1


func _register_player_server(peer_id: int, callsign: String, dedicated: bool) -> void:
	var team := _pick_balanced_team()
	var budget: int = int(lobby_cfg.get("point_budget", 300))
	var default_cls := MpConfig.default_ship_for_team(team, budget)
	var slot_id := 0
	if int(lobby_cfg.mode) == MpConfig.Mode.FLEET_BATTLE and not dedicated:
		slot_id = _claim_first_open_slot_server(peer_id, team)
	players[peer_id] = {
		"peer_id": peer_id,
		"name": callsign,
		"team": team,
		"ready": peer_id == 1,
		"slot_id": slot_id,
		"ship_class": default_cls,
		"ping_ms": 0,
		"dedicated": dedicated,
	}


func _claim_first_open_slot_server(peer_id: int, team: int, preferred_class := "") -> int:
	if preferred_class != "":
		for sl in squadron_slots:
			if int(sl.faction_id) == team and int(sl.owner_peer) == 0 and String(sl.class_id) == preferred_class:
				sl.owner_peer = peer_id
				return int(sl.slot_id)
	for sl in squadron_slots:
		if int(sl.faction_id) == team and int(sl.owner_peer) == 0:
			sl.owner_peer = peer_id
			return int(sl.slot_id)
	return 0


func _release_player_slot_server(peer_id: int) -> void:
	for sl in squadron_slots:
		if int(sl.owner_peer) == peer_id:
			sl.owner_peer = 0
	if players.has(peer_id):
		players[peer_id].slot_id = 0


func _is_peer_sendable(pid: int) -> bool:
	if role != Role.SERVER or pid <= 1 or not players.has(pid):
		return false
	if not multiplayer.has_multiplayer_peer():
		return false
	var mp := multiplayer.multiplayer_peer
	if mp is HybridMultiplayerPeer:
		return (mp as HybridMultiplayerPeer).is_peer_connected(pid)
	var ep := mp as ENetMultiplayerPeer
	if ep != null:
		var pp := ep.get_peer(pid)
		return pp != null and pp.is_active() and pp.get_state() == ENetPacketPeer.STATE_CONNECTED
	return mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _broadcast_lobby() -> void:
	if role != Role.SERVER:
		return
	var payload := {
		"cfg": lobby_cfg,
		"players": players,
		"slots": squadron_slots,
		"phase": match_phase,
		"round": round_num,
		"scores": scores,
	}
	lobby_updated.emit()
	for pid in players:
		if _is_peer_sendable(pid):
			_rpc_lobby_state.rpc_id(pid, payload)


func _append_chat_server(sender: String, fac: int, text: String) -> void:
	var entry := {"sender": sender, "fac": fac, "text": text}
	chat_history.append(entry)
	if chat_history.size() > 40:
		chat_history.pop_front()
	chat_received.emit(sender, fac, text)
	if role == Role.SERVER:
		for pid in players:
			if _is_peer_sendable(pid):
				_rpc_chat_broadcast.rpc_id(pid, sender, fac, text)


# --- Public Client/Host Lobby Actions ----------------------------------------

func set_lobby_config(patch: Dictionary) -> void:
	if role != Role.SERVER or match_phase != MatchPhase.LOBBY:
		return
	var old_mode: int = int(lobby_cfg.mode)
	var old_preset: int = int(lobby_cfg.active_preset)
	for k in patch:
		lobby_cfg[k] = patch[k]
	var need_rebuild: bool = (int(lobby_cfg.mode) != old_mode) or (int(lobby_cfg.active_preset) != old_preset)
	if need_rebuild:
		squadron_slots = MpConfig.build_fleet_roster(lobby_cfg)
		for pid in players:
			var p: Dictionary = players[pid]
			if bool(p.get("dedicated", false)):
				continue
			if int(lobby_cfg.mode) == MpConfig.Mode.FLEET_BATTLE:
				p.slot_id = _claim_first_open_slot_server(pid, int(p.team))
			else:
				p.slot_id = 0
	# Ensure every player's Player-Only ship pick fits inside the current point budget.
	var budget: int = int(lobby_cfg.get("point_budget", 300))
	var cross: bool = bool(lobby_cfg.get("cross_faction", false))
	for pid in players:
		var p: Dictionary = players[pid]
		if not MpConfig.can_pick_ship(String(p.ship_class), int(p.team), budget, cross):
			p.ship_class = MpConfig.default_ship_for_team(int(p.team), budget)
	_broadcast_lobby()


func request_set_team(team: int) -> void:
	if role == Role.SERVER:
		_apply_set_team(1, team)
	elif role == Role.CLIENT:
		_rpc_req_set_team.rpc_id(1, team)


func request_claim_slot(slot_id: int) -> void:
	if role == Role.SERVER:
		_apply_claim_slot(1, slot_id)
	elif role == Role.CLIENT:
		_rpc_req_claim_slot.rpc_id(1, slot_id)


func request_pick_ship(class_id: String) -> void:
	if role == Role.SERVER:
		_apply_pick_ship(1, class_id)
	elif role == Role.CLIENT:
		_rpc_req_pick_ship.rpc_id(1, class_id)


func request_set_ready(ready: bool) -> void:
	if role == Role.SERVER:
		_apply_set_ready(1, ready)
	elif role == Role.CLIENT:
		_rpc_req_set_ready.rpc_id(1, ready)


func request_balance_teams() -> void:
	if role != Role.SERVER or match_phase != MatchPhase.LOBBY:
		return
	var pids: Array = []
	for pid in players:
		if not bool(players[pid].get("dedicated", false)):
			pids.append(pid)
	pids.sort()
	var budget: int = int(lobby_cfg.get("point_budget", 300))
	for i in pids.size():
		var pid: int = int(pids[i])
		var team := i % 2
		_release_player_slot_server(pid)
		players[pid].team = team
		if int(lobby_cfg.mode) == MpConfig.Mode.FLEET_BATTLE:
			players[pid].slot_id = _claim_first_open_slot_server(pid, team)
		else:
			players[pid].ship_class = MpConfig.default_ship_for_team(team, budget)
	_append_chat_server("SYSTEM", -1, "Teams evenly balanced across MCRN & UNN")
	_broadcast_lobby()


func send_chat(text: String) -> void:
	var clean := text.strip_edges().left(140)
	if clean.is_empty():
		return
	if role == Role.SERVER:
		var p: Dictionary = players.get(1, {})
		_append_chat_server(local_name, int(p.get("team", -1)), clean)
	elif role == Role.CLIENT:
		_rpc_req_chat.rpc_id(1, clean)


func start_multiplayer_match() -> void:
	if role != Role.SERVER:
		return
	if int(lobby_cfg.mode) == MpConfig.Mode.PLAYER_ONLY:
		# Auto-balance if one team is empty and >= 2 players are connected.
		var c0 := 0
		var c1 := 0
		for pid in players:
			if bool(players[pid].get("dedicated", false)):
				continue
			if int(players[pid].team) == 0:
				c0 += 1
			else:
				c1 += 1
		if (c0 == 0 or c1 == 0) and (c0 + c1) >= 2:
			request_balance_teams()
	match_phase = MatchPhase.IN_BATTLE
	round_num = 1
	scores = [0, 0]
	_broadcast_lobby()
	for pid in players:
		if _is_peer_sendable(pid):
			_rpc_enter_battle.rpc_id(pid, lobby_cfg, players, squadron_slots, round_num, scores)
	_enter_battle_local()


func return_all_to_lobby() -> void:
	if role != Role.SERVER:
		return
	match_phase = MatchPhase.LOBBY
	round_num = 1
	scores = [0, 0]
	squadron_slots = MpConfig.build_fleet_roster(lobby_cfg)
	for pid in players:
		var p: Dictionary = players[pid]
		p.ready = (pid == 1)
		if int(lobby_cfg.mode) == MpConfig.Mode.FLEET_BATTLE and not bool(p.get("dedicated", false)):
			p.slot_id = _claim_first_open_slot_server(pid, int(p.team))
	_broadcast_lobby()
	for pid in players:
		if _is_peer_sendable(pid):
			_rpc_return_lobby.rpc_id(pid)
	_return_lobby_local()


func _enter_battle_local() -> void:
	match_phase = MatchPhase.IN_BATTLE
	Game.tutorial = false
	Game.observer = is_dedicated_server()
	Game.brawl = false
	match_starting.emit()
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file(Game.BATTLE_SCENE)


func _return_lobby_local() -> void:
	match_phase = MatchPhase.LOBBY
	active_sync = null
	get_tree().paused = false
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	returned_to_lobby.emit()
	get_tree().change_scene_to_file(MP_LOBBY_SCENE)


# --- Server Lobby Handlers ----------------------------------------------------

func _apply_set_team(peer_id: int, team: int) -> void:
	if not players.has(peer_id) or match_phase != MatchPhase.LOBBY:
		return
	team = clampi(team, 0, 1)
	var p: Dictionary = players[peer_id]
	if int(p.team) == team:
		return
	_release_player_slot_server(peer_id)
	p.team = team
	var budget: int = int(lobby_cfg.get("point_budget", 300))
	if int(lobby_cfg.mode) == MpConfig.Mode.FLEET_BATTLE:
		p.slot_id = _claim_first_open_slot_server(peer_id, team)
	else:
		var cross: bool = bool(lobby_cfg.get("cross_faction", false))
		if not MpConfig.can_pick_ship(String(p.ship_class), team, budget, cross):
			p.ship_class = MpConfig.default_ship_for_team(team, budget)
	_broadcast_lobby()


func _apply_claim_slot(peer_id: int, slot_id: int) -> void:
	if not players.has(peer_id) or match_phase != MatchPhase.LOBBY:
		return
	if int(lobby_cfg.mode) != MpConfig.Mode.FLEET_BATTLE:
		return
	var target_sl: Dictionary = {}
	for sl in squadron_slots:
		if int(sl.slot_id) == slot_id:
			target_sl = sl
			break
	if target_sl.is_empty():
		return
	if int(target_sl.owner_peer) != 0 and int(target_sl.owner_peer) != peer_id:
		return   # already claimed by another player
	_release_player_slot_server(peer_id)
	target_sl.owner_peer = peer_id
	players[peer_id].slot_id = slot_id
	players[peer_id].team = int(target_sl.faction_id)
	players[peer_id].ship_class = String(target_sl.class_id)
	_broadcast_lobby()


func _apply_pick_ship(peer_id: int, class_id: String) -> void:
	if not players.has(peer_id) or match_phase != MatchPhase.LOBBY:
		return
	var p: Dictionary = players[peer_id]
	var budget: int = int(lobby_cfg.get("point_budget", 300))
	var cross: bool = bool(lobby_cfg.get("cross_faction", false))
	if not MpConfig.can_pick_ship(class_id, int(p.team), budget, cross):
		var cost := MpConfig.ship_cost(class_id)
		var msg := "Rejected %s (%d pts > %d pt budget or wrong faction)" % [class_id, cost, budget]
		if peer_id == 1:
			chat_received.emit("SYSTEM", -1, msg)
		elif _is_peer_sendable(peer_id):
			_rpc_chat_broadcast.rpc_id(peer_id, "SYSTEM", -1, msg)
		return
	p.ship_class = class_id
	_broadcast_lobby()


func _apply_set_ready(peer_id: int, ready: bool) -> void:
	if not players.has(peer_id) or match_phase != MatchPhase.LOBBY:
		return
	players[peer_id].ready = ready
	_broadcast_lobby()


# --- Lobby & Ping RPCs --------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(callsign: String, want_team: int, want_ship: String, auto_ready: bool) -> void:
	if role != Role.SERVER:
		return
	var pid := multiplayer.get_remote_sender_id()
	var clean := callsign.strip_edges().left(24)
	if clean.is_empty():
		clean = "Pilot-%d" % pid
	if not players.has(pid):
		_register_player_server(pid, clean, false)
	else:
		players[pid].name = clean
	if want_team == 0 or want_team == 1:
		_apply_set_team(pid, want_team)
	if want_ship != "":
		if int(lobby_cfg.mode) == MpConfig.Mode.PLAYER_ONLY:
			_apply_pick_ship(pid, want_ship)
		else:
			_release_player_slot_server(pid)
			players[pid].slot_id = _claim_first_open_slot_server(pid, int(players[pid].team), want_ship)
	if auto_ready:
		players[pid].ready = true
	_append_chat_server("SYSTEM", -1, "%s joined the CIC lobby" % clean)
	_broadcast_lobby()
	# Late-join mid-battle support: drop player directly into live battle as spectator/takeover!
	if match_phase != MatchPhase.LOBBY and _is_peer_sendable(pid):
		_rpc_enter_battle.rpc_id(pid, lobby_cfg, players, squadron_slots, round_num, scores)
		if active_sync != null and active_sync.has_method(&"on_peer_late_join"):
			active_sync.call(&"on_peer_late_join", pid)


@rpc("authority", "call_remote", "reliable")
func _rpc_lobby_state(payload: Dictionary) -> void:
	if role != Role.CLIENT:
		return
	lobby_cfg = payload.get("cfg", lobby_cfg)
	players = payload.get("players", players)
	var raw_slots: Array = payload.get("slots", [])
	squadron_slots.clear()
	for s in raw_slots:
		squadron_slots.append(s)
	match_phase = int(payload.get("phase", MatchPhase.LOBBY))
	round_num = int(payload.get("round", 1))
	var sc: Array = payload.get("scores", [0, 0])
	if sc.size() >= 2:
		scores = [int(sc[0]), int(sc[1])]
	lobby_updated.emit()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_set_team(team: int) -> void:
	if role == Role.SERVER:
		_apply_set_team(multiplayer.get_remote_sender_id(), team)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_claim_slot(slot_id: int) -> void:
	if role == Role.SERVER:
		_apply_claim_slot(multiplayer.get_remote_sender_id(), slot_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_pick_ship(class_id: String) -> void:
	if role == Role.SERVER:
		_apply_pick_ship(multiplayer.get_remote_sender_id(), class_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_set_ready(ready: bool) -> void:
	if role == Role.SERVER:
		_apply_set_ready(multiplayer.get_remote_sender_id(), ready)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_chat(text: String) -> void:
	if role != Role.SERVER:
		return
	var pid := multiplayer.get_remote_sender_id()
	var p: Dictionary = players.get(pid, {})
	var clean := text.strip_edges().left(140)
	if not clean.is_empty():
		_append_chat_server(String(p.get("name", "Pilot-%d" % pid)), int(p.get("team", -1)), clean)


@rpc("authority", "call_remote", "reliable")
func _rpc_chat_broadcast(sender: String, fac: int, text: String) -> void:
	chat_history.append({"sender": sender, "fac": fac, "text": text})
	if chat_history.size() > 40:
		chat_history.pop_front()
	chat_received.emit(sender, fac, text)


@rpc("authority", "call_remote", "reliable")
func _rpc_enter_battle(cfg: Dictionary, p_players: Dictionary, p_slots: Array, r_num: int, p_scores: Array) -> void:
	if role != Role.CLIENT:
		return
	lobby_cfg = cfg
	players = p_players
	squadron_slots.clear()
	for s in p_slots:
		squadron_slots.append(s)
	round_num = r_num
	scores = [int(p_scores[0]), int(p_scores[1])]
	_enter_battle_local()


@rpc("authority", "call_remote", "reliable")
func _rpc_return_lobby() -> void:
	if role == Role.CLIENT:
		_return_lobby_local()
		if cli_auto_ready:
			request_set_ready(true)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_ping(seq: int) -> void:
	if role != Role.SERVER:
		return
	var pid := multiplayer.get_remote_sender_id()
	send_with_sim(func():
		if _is_peer_sendable(pid):
			_rpc_pong.rpc_id(pid, seq), false)


@rpc("authority", "call_remote", "unreliable")
func _rpc_pong(seq: int) -> void:
	if role != Role.CLIENT:
		return
	send_with_sim(func():
		if role != Role.CLIENT:
			return
		if _peer_ping_sent.has(seq):
			var sent_ms: int = int(_peer_ping_sent[seq])
			_peer_ping_sent.erase(seq)
			ping_ms = maxi(0, Time.get_ticks_msec() - sent_ms)
			if multiplayer.has_multiplayer_peer():
				_rpc_report_ping.rpc_id(1, ping_ms), false)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_report_ping(ms: int) -> void:
	if role != Role.SERVER:
		return
	var pid := multiplayer.get_remote_sender_id()
	if players.has(pid):
		players[pid].ping_ms = clampi(ms, 0, 9999)


# --- Battle RPC Relay Bus (Permanent Autoload Path -> NetBattleSync) ----------

func send_input_to_server(pkt: PackedByteArray) -> void:
	if role != Role.CLIENT:
		return
	send_with_sim(func():
		if role == Role.CLIENT and multiplayer.has_multiplayer_peer():
			_rpc_client_input.rpc_id(1, pkt), true)


func send_action_to_server(action_name: String, arg: Variant = null) -> void:
	if role != Role.CLIENT:
		return
	send_with_sim(func():
		if role == Role.CLIENT and multiplayer.has_multiplayer_peer():
			_rpc_client_action.rpc_id(1, action_name, arg), false)


func send_client_ready_for_battle() -> void:
	if role != Role.CLIENT:
		return
	_rpc_client_battle_ready.rpc_id(1)


func broadcast_world_snapshot(pkt: PackedByteArray) -> void:
	if role != Role.SERVER:
		return
	for pid in players:
		if not _is_peer_sendable(pid) or bool(players[pid].get("dedicated", false)):
			continue
		var target_pid: int = pid
		send_with_sim(func():
			if _is_peer_sendable(target_pid):
				_rpc_world_snapshot.rpc_id(target_pid, pkt), true)


func send_peer_detail(peer_id: int, pkt: PackedByteArray) -> void:
	if not _is_peer_sendable(peer_id):
		return
	send_with_sim(func():
		if _is_peer_sendable(peer_id):
			_rpc_peer_detail.rpc_id(peer_id, pkt), true)


func broadcast_pdc_batch(pkt: PackedByteArray) -> void:
	if role != Role.SERVER:
		return
	for pid in players:
		if not _is_peer_sendable(pid) or bool(players[pid].get("dedicated", false)):
			continue
		var target_pid: int = pid
		send_with_sim(func():
			if _is_peer_sendable(target_pid):
				_rpc_pdc_batch.rpc_id(target_pid, pkt), true)


func broadcast_battle_event(ev_type: String, data: Dictionary, only_peer := 0) -> void:
	if role != Role.SERVER:
		return
	if only_peer > 1:
		send_with_sim(func():
			if _is_peer_sendable(only_peer):
				_rpc_battle_event.rpc_id(only_peer, ev_type, data), false)
		return
	for pid in players:
		if not _is_peer_sendable(pid) or bool(players[pid].get("dedicated", false)):
			continue
		var target_pid: int = pid
		send_with_sim(func():
			if _is_peer_sendable(target_pid):
				_rpc_battle_event.rpc_id(target_pid, ev_type, data), false)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_client_input(pkt: PackedByteArray) -> void:
	if role == Role.SERVER and active_sync != null:
		active_sync.on_client_input(multiplayer.get_remote_sender_id(), pkt)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_action(action_name: String, arg: Variant) -> void:
	if role == Role.SERVER and active_sync != null:
		active_sync.on_client_action(multiplayer.get_remote_sender_id(), action_name, arg)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_battle_ready() -> void:
	if role == Role.SERVER and active_sync != null:
		active_sync.on_client_battle_ready(multiplayer.get_remote_sender_id())


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_world_snapshot(pkt: PackedByteArray) -> void:
	if role != Role.CLIENT:
		return
	send_with_sim(func():
		if role == Role.CLIENT and active_sync != null:
			active_sync.on_world_snapshot(pkt), true)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_peer_detail(pkt: PackedByteArray) -> void:
	if role != Role.CLIENT:
		return
	send_with_sim(func():
		if role == Role.CLIENT and active_sync != null:
			active_sync.on_peer_detail(pkt), true)


@rpc("authority", "call_remote", "unreliable")
func _rpc_pdc_batch(pkt: PackedByteArray) -> void:
	if role != Role.CLIENT:
		return
	send_with_sim(func():
		if role == Role.CLIENT and active_sync != null:
			active_sync.on_pdc_batch(pkt), true)


@rpc("authority", "call_remote", "reliable")
func _rpc_battle_event(ev_type: String, data: Dictionary) -> void:
	if role != Role.CLIENT:
		return
	# Reliable events experience latency & jitter (never dropped), preserving FIFO order via fixed delay.
	if sim_delay_ms <= 0.0:
		if active_sync != null:
			active_sync.on_battle_event(ev_type, data)
		return
	_delayed_pkts.append([Time.get_ticks_usec() + int(sim_delay_ms * 1000.0), func():
		if role == Role.CLIENT and active_sync != null:
			active_sync.on_battle_event(ev_type, data)])
