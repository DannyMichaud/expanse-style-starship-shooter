class_name HybridMultiplayerPeer
extends MultiplayerPeerExtension
## Unified cross-platform MultiplayerPeer (Desktop ENet UDP + Direct WebSocket +
## Stateless Binary WebSocket Relay) for Godot SceneMultiplayer.
##
## Modes:
##   SERVER       - On Desktop: simultaneously serves ENet UDP, Direct WebSocket
##                  (port + 1), and optional outbound WebSocket Relay (/host).
##                  On Web: hosts via outbound WebSocket Relay (/host).
##   WS_CLIENT    - Direct WebSocket client (ws:// / wss://) with large buffers
##                  and unreliable backpressure shedding (no TCP bufferbloat).
##   RELAY_CLIENT - Connects to a Relay room (ws(s)://.../join/<CODE>), receives
##                  its host-assigned peer ID in a 4-byte handshake, and streams
##                  raw SceneMultiplayer packets thereafter.

signal relay_ready(room_code: String, join_url: String)
signal relay_failed(reason: String)

enum Mode { NONE, SERVER, WS_CLIENT, RELAY_CLIENT }

const RELAY_HOST_READY := 1
const RELAY_GUEST_JOIN := 2
const RELAY_GUEST_LEFT := 3
const RELAY_DATA := 4
const RELAY_JOIN_OK := 5
const RELAY_KICK := 6

const WS_BUFFER_BYTES := 512 * 1024
const WS_MAX_PACKETS := 4096
const MAX_PACKET_SIZE := 1 << 20
## Drop unreliable snapshots/inputs/PDC batches when a WebSocket peer's outbound
## TCP queue exceeds this threshold, preventing head-of-line bufferbloat while
## keeping all reliable RPCs (lobby, combat events, spawns, hits) 100% lossless.
const UNRELIABLE_BACKPRESSURE_BYTES := 48 * 1024

var mode: int = Mode.NONE
var udp_port: int = 0
var ws_port: int = 0
var relay_base: String = ""
var relay_code: String = ""
var relay_join_url: String = ""
var dropped_unreliable: int = 0

var _unique_id: int = 0
var _status: MultiplayerPeer.ConnectionStatus = MultiplayerPeer.CONNECTION_DISCONNECTED
var _target_peer: int = 0
var _transfer_channel: int = 0
var _transfer_mode: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _refuse_new: bool = false

# Active sub-transports (depending on mode).
var _enet: ENetMultiplayerPeer = null
var _ws_mp: WebSocketMultiplayerPeer = null
var _relay_ws: WebSocketPeer = null
var _relay_host_ready: bool = false
var _relay_guest_joined: bool = false
var _relay_got_uid: bool = false
var _relay_announced_fail: bool = false

# Server peer registry: peer_id -> {"kind": "enet"|"ws"|"relay", "raw_id": int}
var _peers: Dictionary = {}
var _relay_gid_to_pid: Dictionary = {}
var _next_relay_pid: int = 100001
var _max_clients: int = 16

# Inbound packet queue: each entry is [peer_id: int, channel: int, mode: int, data: PackedByteArray]
var _inbox: Array = []
var _inbox_head: int = 0


# --- Construction / Setup ----------------------------------------------------

func create_server(p_udp_port: int, p_ws_port: int, max_clients: int = 16, p_relay_url: String = "") -> Error:
	_close()
	mode = Mode.SERVER
	_unique_id = 1
	_max_clients = maxi(1, max_clients)
	udp_port = 0
	ws_port = 0
	relay_base = ""
	relay_code = ""
	relay_join_url = ""

	var is_web := OS.has_feature("web")
	var any_bound := false

	if not is_web and p_udp_port > 0:
		var ep := ENetMultiplayerPeer.new()
		var err := ep.create_server(p_udp_port, _max_clients)
		if err != OK:
			return err
		ep.peer_connected.connect(_on_enet_peer_connected)
		ep.peer_disconnected.connect(_on_enet_peer_disconnected)
		_enet = ep
		udp_port = p_udp_port
		any_bound = true

	if not is_web and p_ws_port > 0:
		var wp := WebSocketMultiplayerPeer.new()
		wp.inbound_buffer_size = WS_BUFFER_BYTES
		wp.outbound_buffer_size = WS_BUFFER_BYTES
		wp.max_queued_packets = WS_MAX_PACKETS
		var werr := wp.create_server(p_ws_port)
		if werr == OK:
			wp.peer_connected.connect(_on_ws_peer_connected)
			wp.peer_disconnected.connect(_on_ws_peer_disconnected)
			_ws_mp = wp
			ws_port = p_ws_port
			any_bound = true
		else:
			push_warning("[net] Direct WebSocket listener failed on :%d (%s); continuing without direct WS" % [p_ws_port, error_string(werr)])

	var clean_relay := p_relay_url.strip_edges().trim_suffix("/")
	if clean_relay != "":
		var rerr := _open_relay_host(clean_relay)
		if rerr != OK:
			if not any_bound:
				_close()
				return rerr
			push_warning("[net] Relay connect failed (%s); continuing on local listeners" % error_string(rerr))
		else:
			any_bound = true

	if not any_bound:
		_close()
		return ERR_CANT_CREATE

	_status = MultiplayerPeer.CONNECTION_CONNECTED
	return OK


func create_ws_client(url: String) -> Error:
	_close()
	mode = Mode.WS_CLIENT
	var wp := WebSocketMultiplayerPeer.new()
	wp.inbound_buffer_size = WS_BUFFER_BYTES
	wp.outbound_buffer_size = WS_BUFFER_BYTES
	wp.max_queued_packets = WS_MAX_PACKETS
	var err := wp.create_client(url)
	if err != OK:
		mode = Mode.NONE
		return err
	wp.peer_connected.connect(_on_ws_client_peer_connected)
	wp.peer_disconnected.connect(_on_ws_client_peer_disconnected)
	_ws_mp = wp
	_unique_id = wp.get_unique_id()
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	return OK


func _on_ws_client_peer_connected(id: int) -> void:
	if _ws_mp != null:
		_unique_id = _ws_mp.get_unique_id()
	_status = MultiplayerPeer.CONNECTION_CONNECTED
	peer_connected.emit(id)


func _on_ws_client_peer_disconnected(id: int) -> void:
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	peer_disconnected.emit(id)


func create_relay_client(join_url: String) -> Error:
	_close()
	mode = Mode.RELAY_CLIENT
	relay_join_url = join_url.strip_edges()
	var ws := WebSocketPeer.new()
	ws.inbound_buffer_size = WS_BUFFER_BYTES
	ws.outbound_buffer_size = WS_BUFFER_BYTES
	ws.max_queued_packets = WS_MAX_PACKETS
	var err := ws.connect_to_url(relay_join_url)
	if err != OK:
		mode = Mode.NONE
		return err
	_relay_ws = ws
	_unique_id = 0
	_relay_guest_joined = false
	_relay_got_uid = false
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	return OK


func _open_relay_host(base_url: String) -> Error:
	relay_base = base_url
	var ws := WebSocketPeer.new()
	ws.inbound_buffer_size = WS_BUFFER_BYTES
	ws.outbound_buffer_size = WS_BUFFER_BYTES
	ws.max_queued_packets = WS_MAX_PACKETS
	var err := ws.connect_to_url(base_url + "/host")
	if err != OK:
		return err
	_relay_ws = ws
	_relay_host_ready = false
	_relay_announced_fail = false
	return OK


# --- Inspection Helpers ------------------------------------------------------

func is_peer_connected(peer_id: int) -> bool:
	if mode == Mode.SERVER:
		if not _peers.has(peer_id):
			return false
		var info: Dictionary = _peers[peer_id]
		match String(info.kind):
			"enet":
				if _enet == null:
					return false
				var pp := _enet.get_peer(int(info.raw_id))
				return pp != null and pp.is_active() and pp.get_state() == ENetPacketPeer.STATE_CONNECTED
			"ws":
				if _ws_mp == null:
					return false
				var wp := _ws_mp.get_peer(int(info.raw_id))
				return wp != null and wp.get_ready_state() == WebSocketPeer.STATE_OPEN
			"relay":
				return _relay_ws != null and _relay_ws.get_ready_state() == WebSocketPeer.STATE_OPEN
		return false
	return _status == MultiplayerPeer.CONNECTION_CONNECTED and peer_id == 1


func transport_summary() -> String:
	match mode:
		Mode.SERVER:
			var parts: Array[String] = []
			if udp_port > 0:
				parts.append("UDP :%d" % udp_port)
			if ws_port > 0:
				parts.append("WS :%d" % ws_port)
			if relay_code != "":
				parts.append("ROOM %s" % relay_code)
			elif _relay_ws != null:
				parts.append("RELAY CONNECTING")
			return " · ".join(parts) if not parts.is_empty() else "HOST"
		Mode.WS_CLIENT:
			return "WS DIRECT"
		Mode.RELAY_CLIENT:
			return "RELAY"
		_:
			return "OFFLINE"


# --- Sub-transport Signal Handlers (Server) ----------------------------------

func _on_enet_peer_connected(id: int) -> void:
	if _refuse_new or _peers.size() >= _max_clients or _peers.has(id):
		if _enet != null:
			_enet.disconnect_peer(id, true)
		return
	var pp := _enet.get_peer(id)
	if pp != null:
		pp.set_timeout(16, 4000, 8000)
	_peers[id] = {"kind": "enet", "raw_id": id}
	peer_connected.emit(id)


func _purge_inbox_peer(pid: int) -> void:
	if _inbox_head >= _inbox.size():
		return
	var kept: Array = []
	for i in range(_inbox_head, _inbox.size()):
		if int(_inbox[i][0]) != pid:
			kept.append(_inbox[i])
	_inbox = kept
	_inbox_head = 0


func _on_enet_peer_disconnected(id: int) -> void:
	if _peers.has(id) and String(_peers[id].kind) == "enet":
		_peers.erase(id)
		_purge_inbox_peer(id)
		peer_disconnected.emit(id)


func _on_ws_peer_connected(id: int) -> void:
	if _refuse_new or _peers.size() >= _max_clients or _peers.has(id):
		if _ws_mp != null:
			_ws_mp.disconnect_peer(id, true)
		return
	_peers[id] = {"kind": "ws", "raw_id": id}
	peer_connected.emit(id)


func _on_ws_peer_disconnected(id: int) -> void:
	if _peers.has(id) and String(_peers[id].kind) == "ws":
		_peers.erase(id)
		_purge_inbox_peer(id)
		peer_disconnected.emit(id)


# --- MultiplayerPeerExtension Overrides --------------------------------------

func _get_available_packet_count() -> int:
	return _inbox.size() - _inbox_head


func _get_max_packet_size() -> int:
	return MAX_PACKET_SIZE


func _get_packet_script() -> PackedByteArray:
	if _inbox_head >= _inbox.size():
		return PackedByteArray()
	var pkt: PackedByteArray = _inbox[_inbox_head][3]
	_inbox_head += 1
	if _inbox_head >= _inbox.size():
		_inbox.clear()
		_inbox_head = 0
	elif _inbox_head >= 64:
		_inbox = _inbox.slice(_inbox_head)
		_inbox_head = 0
	return pkt


func _get_packet_peer() -> int:
	if _inbox_head >= _inbox.size():
		return 0
	return int(_inbox[_inbox_head][0])


func _get_packet_channel() -> int:
	if _inbox_head >= _inbox.size():
		return 0
	return int(_inbox[_inbox_head][1])


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	if _inbox_head >= _inbox.size():
		return MultiplayerPeer.TRANSFER_MODE_RELIABLE
	return int(_inbox[_inbox_head][2]) as MultiplayerPeer.TransferMode


func _set_transfer_channel(channel: int) -> void:
	_transfer_channel = channel


func _get_transfer_channel() -> int:
	return _transfer_channel


func _set_transfer_mode(p_mode: MultiplayerPeer.TransferMode) -> void:
	_transfer_mode = p_mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _transfer_mode


func _set_target_peer(p_peer: int) -> void:
	_target_peer = p_peer


func _is_server() -> bool:
	return mode == Mode.SERVER


func _get_unique_id() -> int:
	return _unique_id


func _set_refuse_new_connections(enable: bool) -> void:
	_refuse_new = enable
	if _enet != null:
		_enet.refuse_new_connections = enable
	if _ws_mp != null:
		_ws_mp.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return _refuse_new


func _is_server_relay_supported() -> bool:
	return false


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _disconnect_peer(p_peer: int, p_force: bool) -> void:
	if mode != Mode.SERVER or not _peers.has(p_peer):
		return
	var info: Dictionary = _peers[p_peer]
	var raw_id: int = int(info.raw_id)
	match String(info.kind):
		"enet":
			if _enet != null:
				_enet.disconnect_peer(raw_id, p_force)
		"ws":
			if _ws_mp != null:
				_ws_mp.disconnect_peer(raw_id, p_force)
		"relay":
			if _relay_ws != null and _relay_ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
				_relay_ws.put_packet(_u32_frame(RELAY_KICK, raw_id))
			_relay_gid_to_pid.erase(raw_id)
			_peers.erase(p_peer)
			peer_disconnected.emit(p_peer)


func _close() -> void:
	if _enet != null:
		_enet.close()
		_enet = null
	if _ws_mp != null:
		_ws_mp.close()
		_ws_mp = null
	if _relay_ws != null:
		_relay_ws.close()
		_relay_ws = null
	_peers.clear()
	_relay_gid_to_pid.clear()
	_inbox.clear()
	_inbox_head = 0
	_relay_host_ready = false
	_relay_guest_joined = false
	_relay_got_uid = false
	relay_code = ""
	relay_join_url = ""
	udp_port = 0
	ws_port = 0
	mode = Mode.NONE
	_unique_id = 0
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED


# --- Packet Sending (with WebSocket Unreliable Backpressure Shedding) --------

func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED

	if mode == Mode.WS_CLIENT:
		if _ws_mp == null:
			return ERR_UNCONFIGURED
		if _transfer_mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE:
			var wp := _ws_mp.get_peer(1)
			if wp != null and wp.get_current_outbound_buffered_amount() > UNRELIABLE_BACKPRESSURE_BYTES:
				dropped_unreliable += 1
				return OK
		_ws_mp.set_target_peer(1)
		_ws_mp.transfer_mode = _transfer_mode
		_ws_mp.transfer_channel = _transfer_channel
		return _ws_mp.put_packet(buffer)

	if mode == Mode.RELAY_CLIENT:
		if _relay_ws == null or _relay_ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return ERR_UNCONFIGURED
		if _transfer_mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE:
			if _relay_ws.get_current_outbound_buffered_amount() > UNRELIABLE_BACKPRESSURE_BYTES:
				dropped_unreliable += 1
				return OK
		return _relay_ws.put_packet(buffer)

	if mode == Mode.SERVER:
		if _target_peer > 0:
			return _send_to_peer_server(_target_peer, buffer)
		var exclude := -_target_peer if _target_peer < 0 else 0
		for pid in _peers.keys():
			if int(pid) == exclude:
				continue
			_send_to_peer_server(int(pid), buffer)
		return OK

	return ERR_UNCONFIGURED


func _send_to_peer_server(pid: int, buffer: PackedByteArray) -> Error:
	if not _peers.has(pid):
		return ERR_DOES_NOT_EXIST
	var info: Dictionary = _peers[pid]
	var raw_id: int = int(info.raw_id)
	var is_unrel := _transfer_mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE
	match String(info.kind):
		"enet":
			if _enet == null:
				return ERR_UNCONFIGURED
			_enet.set_target_peer(raw_id)
			_enet.transfer_mode = _transfer_mode
			_enet.transfer_channel = _transfer_channel
			return _enet.put_packet(buffer)
		"ws":
			if _ws_mp == null:
				return ERR_UNCONFIGURED
			var wp := _ws_mp.get_peer(raw_id)
			if wp == null or wp.get_ready_state() != WebSocketPeer.STATE_OPEN:
				return ERR_CONNECTION_ERROR
			if is_unrel and wp.get_current_outbound_buffered_amount() > UNRELIABLE_BACKPRESSURE_BYTES:
				dropped_unreliable += 1
				return OK
			_ws_mp.set_target_peer(raw_id)
			_ws_mp.transfer_mode = _transfer_mode
			_ws_mp.transfer_channel = _transfer_channel
			return _ws_mp.put_packet(buffer)
		"relay":
			if _relay_ws == null or _relay_ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
				return ERR_CONNECTION_ERROR
			if is_unrel and _relay_ws.get_current_outbound_buffered_amount() > UNRELIABLE_BACKPRESSURE_BYTES:
				dropped_unreliable += 1
				return OK
			return _relay_ws.put_packet(_u32_frame(RELAY_DATA, raw_id, buffer))
	return ERR_DOES_NOT_EXIST


# --- Polling -----------------------------------------------------------------

func _poll() -> void:
	match mode:
		Mode.SERVER:
			_poll_server()
		Mode.WS_CLIENT:
			_poll_ws_client()
		Mode.RELAY_CLIENT:
			_poll_relay_client()


func _poll_server() -> void:
	if _enet != null:
		_enet.poll()
		while _enet.get_available_packet_count() > 0:
			var from_id := _enet.get_packet_peer()
			var ch := _enet.get_packet_channel()
			var pm := _enet.get_packet_mode()
			var pkt := _enet.get_packet()
			if _peers.has(from_id):
				_inbox.append([from_id, ch, pm, pkt])

	if _ws_mp != null:
		_ws_mp.poll()
		while _ws_mp.get_available_packet_count() > 0:
			var from_id := _ws_mp.get_packet_peer()
			var ch := _ws_mp.get_packet_channel()
			var pm := _ws_mp.get_packet_mode()
			var pkt := _ws_mp.get_packet()
			if _peers.has(from_id):
				_inbox.append([from_id, ch, pm, pkt])

	if _relay_ws != null:
		_relay_ws.poll()
		var st := _relay_ws.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN:
			while _relay_ws.get_available_packet_count() > 0:
				_handle_relay_host_frame(_relay_ws.get_packet())
		elif st == WebSocketPeer.STATE_CLOSED:
			# Disconnect all relay guests cleanly.
			for gid in _relay_gid_to_pid.keys():
				var pid: int = int(_relay_gid_to_pid[gid])
				_peers.erase(pid)
				peer_disconnected.emit(pid)
			_relay_gid_to_pid.clear()
			var was_ready := _relay_host_ready
			_relay_host_ready = false
			relay_code = ""
			relay_join_url = ""
			_relay_ws = null
			if not _relay_announced_fail:
				_relay_announced_fail = true
				relay_failed.emit("Relay disconnected" if was_ready else "Could not reach relay server")
			# If relay was the ONLY listener (e.g. Web host), mark server disconnected.
			if _enet == null and _ws_mp == null:
				_status = MultiplayerPeer.CONNECTION_DISCONNECTED


func _handle_relay_host_frame(frame: PackedByteArray) -> void:
	if frame.is_empty():
		return
	var op := frame[0]
	match op:
		RELAY_HOST_READY:
			relay_code = frame.slice(1).get_string_from_utf8().strip_edges()
			relay_join_url = "%s/join/%s" % [relay_base, relay_code]
			_relay_host_ready = true
			relay_ready.emit(relay_code, relay_join_url)
		RELAY_GUEST_JOIN:
			if frame.size() < 5:
				return
			var gid := _read_u32be(frame, 1)
			if _refuse_new or _peers.size() >= _max_clients:
				_relay_ws.put_packet(_u32_frame(RELAY_KICK, gid))
				return
			while _peers.has(_next_relay_pid) or _next_relay_pid <= 1:
				_next_relay_pid += 1
			var pid := _next_relay_pid
			_next_relay_pid += 1
			_relay_gid_to_pid[gid] = pid
			_peers[pid] = {"kind": "relay", "raw_id": gid}
			# First packet sent to relay guest is always its 4-byte assigned peer ID.
			var uid_pkt := PackedByteArray()
			uid_pkt.resize(4)
			uid_pkt[0] = (pid >> 24) & 0xFF
			uid_pkt[1] = (pid >> 16) & 0xFF
			uid_pkt[2] = (pid >> 8) & 0xFF
			uid_pkt[3] = pid & 0xFF
			_relay_ws.put_packet(_u32_frame(RELAY_DATA, gid, uid_pkt))
			peer_connected.emit(pid)
		RELAY_GUEST_LEFT:
			if frame.size() < 5:
				return
			var gid := _read_u32be(frame, 1)
			if _relay_gid_to_pid.has(gid):
				var pid: int = int(_relay_gid_to_pid[gid])
				_relay_gid_to_pid.erase(gid)
				_peers.erase(pid)
				_purge_inbox_peer(pid)
				peer_disconnected.emit(pid)
		RELAY_DATA:
			if frame.size() <= 5:
				return
			var gid := _read_u32be(frame, 1)
			if _relay_gid_to_pid.has(gid):
				var pid: int = int(_relay_gid_to_pid[gid])
				_inbox.append([pid, 0, MultiplayerPeer.TRANSFER_MODE_RELIABLE, frame.slice(5)])


func _poll_ws_client() -> void:
	if _ws_mp == null:
		return
	_ws_mp.poll()
	var cs := _ws_mp.get_connection_status()
	if cs == MultiplayerPeer.CONNECTION_DISCONNECTED and _status != MultiplayerPeer.CONNECTION_DISCONNECTED:
		_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	while _ws_mp.get_available_packet_count() > 0:
		var from_id := _ws_mp.get_packet_peer()
		var ch := _ws_mp.get_packet_channel()
		var pm := _ws_mp.get_packet_mode()
		var pkt := _ws_mp.get_packet()
		_inbox.append([from_id, ch, pm, pkt])


func _poll_relay_client() -> void:
	if _relay_ws == null:
		return
	_relay_ws.poll()
	var st := _relay_ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		while _relay_ws.get_available_packet_count() > 0:
			var pkt := _relay_ws.get_packet()
			if not _relay_guest_joined:
				if pkt.size() >= 1 and pkt[0] == RELAY_JOIN_OK:
					_relay_guest_joined = true
				continue
			if not _relay_got_uid:
				if pkt.size() == 4:
					_unique_id = _read_u32be(pkt, 0)
					_relay_got_uid = true
					_status = MultiplayerPeer.CONNECTION_CONNECTED
					peer_connected.emit(1)
				continue
			if not pkt.is_empty():
				_inbox.append([1, 0, MultiplayerPeer.TRANSFER_MODE_RELIABLE, pkt])
	elif st == WebSocketPeer.STATE_CLOSED:
		var was_conn := _status == MultiplayerPeer.CONNECTION_CONNECTED
		_status = MultiplayerPeer.CONNECTION_DISCONNECTED
		_relay_ws = null
		if was_conn:
			peer_disconnected.emit(1)


# --- Binary Framing Helpers --------------------------------------------------

static func _u32_frame(op: int, id: int, extra: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(5)
	out[0] = op
	out[1] = (id >> 24) & 0xFF
	out[2] = (id >> 16) & 0xFF
	out[3] = (id >> 8) & 0xFF
	out[4] = id & 0xFF
	if not extra.is_empty():
		out.append_array(extra)
	return out


static func _read_u32be(buf: PackedByteArray, off: int) -> int:
	return (int(buf[off]) << 24) | (int(buf[off + 1]) << 16) | (int(buf[off + 2]) << 8) | int(buf[off + 3])
