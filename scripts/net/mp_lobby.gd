extends Control
## Expanse CIC Multiplayer Command Lobby.
## Supports hosting locally or joining via IP:Port, switching between:
##   1. Fleet Battle (75v50 UNN vs MCRN with Squadrons, AI handoff & Reserves)
##   2. Player-Only Skirmish (Evenly divided teams, Point-Buy ships, First-to-X)

var _pal: Dictionary = {}
var _sfx: Sfx
var _bg_ctrl: Control

# Connection bar controls
var _name_edit: LineEdit
var _port_edit: LineEdit
var _ip_edit: LineEdit
var _relay_edit: LineEdit
var _host_btn: Button
var _join_btn: Button
var _disc_btn: Button
var _copy_btn: Button
var _status_lbl: Label

# Mode & config controls
var _cfg_panel: PanelContainer
var _mode_fleet_btn: Button
var _mode_skirm_btn: Button
var _fleet_cfg_row: HBoxContainer
var _skirm_cfg_row: HBoxContainer
var _preset_btns: Array[Button] = []
var _budget_btns: Array[Button] = []
var _first_to_btns: Array[Button] = []
var _balance_btn: Button

# Roster containers
var _fleet_view: HBoxContainer
var _mcrn_sq_list: VBoxContainer
var _unn_sq_list: VBoxContainer
var _skirm_view: VBoxContainer
var _skirm_mcrn_list: VBoxContainer
var _skirm_unn_list: VBoxContainer
var _ship_buy_grid: GridContainer
var _budget_hdr: Label

# Bottom bar: players / chat / launch
var _chat_log: RichTextLabel
var _chat_edit: LineEdit
var _ready_btn: Button
var _launch_btn: Button
var _shot_timer: float = -1.0


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_pal = CicTheme.palette_for("MCRN")
	theme = CicTheme.make_ui_theme("MCRN")
	_sfx = Sfx.new()
	add_child(_sfx)
	_build_ui()
	Net.lobby_updated.connect(_refresh_ui)
	Net.connection_changed.connect(_on_conn_changed)
	Net.chat_received.connect(_on_chat_received)
	for entry in Net.chat_history:
		_on_chat_received(String(entry.get("sender", "")), int(entry.get("fac", -1)), String(entry.get("text", "")))
	if Net.cli_menu_shot:
		if not Net.is_multiplayer():
			Net.host_server(Net.host_port, "Cmdr. Holden", false)
		_shot_timer = 1.0
	_refresh_ui()


func _process(dt: float) -> void:
	if _shot_timer > 0.0:
		_shot_timer -= dt
		if _shot_timer <= 0.0:
			var tag := "mp_lobby_skirmish" if int(Net.lobby_cfg.get("mode", 0)) == MpConfig.Mode.PLAYER_ONLY else "mp_lobby_fleet"
			Game.save_screenshot(tag)
			Net.disconnect_net()
			get_tree().quit()


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("pause"):
		_go_back()
		get_viewport().set_input_as_handled()


func _lbl(text: String, fsize := 13, col: Color = Color(0.92, 0.94, 0.96)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fsize)
	l.add_theme_color_override("font_color", col)
	return l


func _btn(text: String, fsize := 13, min_h := 36.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, min_h)
	b.add_theme_font_size_override("font_size", fsize)
	return b


func _build_ui() -> void:
	_bg_ctrl = Control.new()
	_bg_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_ctrl.draw.connect(func():
		var r := Rect2(Vector2.ZERO, _bg_ctrl.size)
		_bg_ctrl.draw_rect(r, Color(0.012, 0.016, 0.024, 1.0))
		CicTheme.draw_scanline_grid(_bg_ctrl, r, _pal, 0.05))
	add_child(_bg_ctrl)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	# --- Header & Connection Panel ---
	var is_web := OS.has_feature("web")
	var top_pc := PanelContainer.new()
	var top_sb := CicTheme.make_panel_style(_pal, true, true, 14)
	top_sb.content_margin_top = 30.0
	top_pc.add_theme_stylebox_override("panel", top_sb)
	top_pc.draw.connect(func():
		CicTheme.draw_cic_frame_overlay(top_pc, Rect2(Vector2.ZERO, top_pc.size), _pal,
			"FLEETNET // MULTIPLAYER COMMAND LOBBY",
			"BROWSER + DESKTOP CROSS-PLAY" if is_web else "UDP + WEBSOCKET CROSS-PLAY",
			_pal["cyan"]))
	root.add_child(top_pc)

	var top_v := VBoxContainer.new()
	top_v.add_theme_constant_override("separation", 8)
	top_pc.add_child(top_v)

	var conn_row := HBoxContainer.new()
	conn_row.add_theme_constant_override("separation", 10)
	top_v.add_child(conn_row)

	var back_btn := _btn("< BACK", 13, 38.0)
	back_btn.custom_minimum_size = Vector2(92, 38)
	back_btn.pressed.connect(_go_back)
	conn_row.add_child(back_btn)

	conn_row.add_child(_lbl("CALLSIGN", 12, _pal["text_dim"]))
	_name_edit = LineEdit.new()
	_name_edit.text = Net.local_name
	_name_edit.custom_minimum_size = Vector2(138, 36)
	_name_edit.add_theme_font_size_override("font_size", 14)
	conn_row.add_child(_name_edit)

	if not is_web:
		conn_row.add_child(_lbl("PORT", 12, _pal["text_dim"]))
		_port_edit = LineEdit.new()
		_port_edit.text = str(Net.host_port)
		_port_edit.custom_minimum_size = Vector2(74, 36)
		_port_edit.add_theme_font_size_override("font_size", 14)
		conn_row.add_child(_port_edit)

	_host_btn = _btn("> HOST ROOM" if is_web else "> HOST SERVER", 14, 38.0)
	_host_btn.custom_minimum_size = Vector2(148, 38)
	_host_btn.add_theme_stylebox_override("normal", CicTheme.make_accent_button_style(_pal, "normal"))
	_host_btn.add_theme_stylebox_override("hover", CicTheme.make_accent_button_style(_pal, "hover"))
	_host_btn.add_theme_stylebox_override("pressed", CicTheme.make_accent_button_style(_pal, "pressed"))
	_host_btn.pressed.connect(_on_host_pressed)
	conn_row.add_child(_host_btn)

	conn_row.add_child(_lbl("ROOM / URL" if is_web else "JOIN", 12, _pal["text_dim"]))
	_ip_edit = LineEdit.new()
	_ip_edit.text = "" if is_web else Net.host_address
	_ip_edit.placeholder_text = "Room code or ws(s)://..." if is_web else "IP:Port, ws://..., or code"
	_ip_edit.custom_minimum_size = Vector2(210 if is_web else 178, 36)
	_ip_edit.add_theme_font_size_override("font_size", 14)
	_ip_edit.text_submitted.connect(func(_t: String) -> void: _on_join_pressed())
	conn_row.add_child(_ip_edit)

	_join_btn = _btn("> JOIN", 14, 38.0)
	_join_btn.custom_minimum_size = Vector2(104, 38)
	_join_btn.add_theme_stylebox_override("normal", CicTheme.make_tutorial_button_style(_pal, "normal"))
	_join_btn.add_theme_stylebox_override("hover", CicTheme.make_tutorial_button_style(_pal, "hover"))
	_join_btn.add_theme_stylebox_override("pressed", CicTheme.make_tutorial_button_style(_pal, "pressed"))
	_join_btn.pressed.connect(_on_join_pressed)
	conn_row.add_child(_join_btn)

	_disc_btn = _btn("DISCONNECT", 12, 38.0)
	_disc_btn.custom_minimum_size = Vector2(108, 38)
	_disc_btn.pressed.connect(func():
		_sfx.play("ui_toggle")
		Net.disconnect_net()
		_refresh_ui())
	conn_row.add_child(_disc_btn)

	_copy_btn = _btn("COPY INVITE", 12, 38.0)
	_copy_btn.custom_minimum_size = Vector2(118, 38)
	_copy_btn.visible = false
	_copy_btn.pressed.connect(_on_copy_invite)
	conn_row.add_child(_copy_btn)

	var relay_row := HBoxContainer.new()
	relay_row.add_theme_constant_override("separation", 10)
	top_v.add_child(relay_row)

	relay_row.add_child(_lbl("RELAY" if is_web else "RELAY (OPTIONAL)", 11, _pal["text_dim"]))
	_relay_edit = LineEdit.new()
	_relay_edit.text = Net.default_relay_url()
	_relay_edit.placeholder_text = "ws://127.0.0.1:24682 or wss://your-host/relay"
	_relay_edit.custom_minimum_size = Vector2(320, 30)
	_relay_edit.add_theme_font_size_override("font_size", 12)
	relay_row.add_child(_relay_edit)

	_status_lbl = _lbl(
		"OFFLINE — Host a relay room or join a room code / ws(s):// server" if is_web else "OFFLINE — Host UDP+WS server or join IP:Port / ws:// / room code",
		13, _pal["accent_hi"])
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	relay_row.add_child(_status_lbl)

	# --- Match Configuration Panel ---
	_cfg_panel = PanelContainer.new()
	var cfg_sb := CicTheme.make_panel_style(_pal, false, false, 12)
	_cfg_panel.add_theme_stylebox_override("panel", cfg_sb)
	root.add_child(_cfg_panel)

	var cfg_v := VBoxContainer.new()
	cfg_v.add_theme_constant_override("separation", 8)
	_cfg_panel.add_child(cfg_v)

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	cfg_v.add_child(mode_row)
	mode_row.add_child(_lbl("GAME MODE", 13, _pal["text_dim"]))
	var mg := ButtonGroup.new()
	_mode_fleet_btn = _btn("FLEET BATTLE  ·  75v50 UNN vs MCRN (SQUADRONS & RESERVES)", 14, 38.0)
	_mode_fleet_btn.toggle_mode = true
	_mode_fleet_btn.button_group = mg
	_mode_fleet_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_fleet_btn.pressed.connect(func(): Net.set_lobby_config({"mode": MpConfig.Mode.FLEET_BATTLE}))
	mode_row.add_child(_mode_fleet_btn)

	_mode_skirm_btn = _btn("PLAYER-ONLY SKIRMISH  ·  POINT-BUY & FIRST-TO-X ROUNDS", 14, 38.0)
	_mode_skirm_btn.toggle_mode = true
	_mode_skirm_btn.button_group = mg
	_mode_skirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_skirm_btn.pressed.connect(func(): Net.set_lobby_config({"mode": MpConfig.Mode.PLAYER_ONLY}))
	mode_row.add_child(_mode_skirm_btn)

	# Fleet Battle config row
	_fleet_cfg_row = HBoxContainer.new()
	_fleet_cfg_row.add_theme_constant_override("separation", 8)
	cfg_v.add_child(_fleet_cfg_row)
	_fleet_cfg_row.add_child(_lbl("ACTIVE FIELD CAP (50 MCRN vs 75 UNN TOTAL)", 12, _pal["text_dim"]))
	var pg := ButtonGroup.new()
	for i in MpConfig.ACTIVE_PRESETS.size():
		var p: Array = MpConfig.ACTIVE_PRESETS[i]
		var pb := _btn(String(p[0]), 12, 34.0)
		pb.toggle_mode = true
		pb.button_group = pg
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		pb.pressed.connect(func(): Net.set_lobby_config({"active_preset": idx}))
		_fleet_cfg_row.add_child(pb)
		_preset_btns.append(pb)

	# Player-Only config row
	_skirm_cfg_row = HBoxContainer.new()
	_skirm_cfg_row.add_theme_constant_override("separation", 8)
	cfg_v.add_child(_skirm_cfg_row)
	_skirm_cfg_row.add_child(_lbl("POINT BUDGET", 12, _pal["text_dim"]))
	var bg := ButtonGroup.new()
	for bval in MpConfig.BUDGET_PRESETS:
		var bb := _btn("%d PTS" % int(bval), 12, 34.0)
		bb.toggle_mode = true
		bb.button_group = bg
		bb.custom_minimum_size = Vector2(78, 34)
		var bv: int = int(bval)
		bb.pressed.connect(func(): Net.set_lobby_config({"point_budget": bv}))
		_skirm_cfg_row.add_child(bb)
		_budget_btns.append(bb)

	_skirm_cfg_row.add_child(_lbl("   FIRST TO", 12, _pal["text_dim"]))
	var fg := ButtonGroup.new()
	for fval in MpConfig.FIRST_TO_PRESETS:
		var fb := _btn("%d" % int(fval), 13, 34.0)
		fb.toggle_mode = true
		fb.button_group = fg
		fb.custom_minimum_size = Vector2(46, 34)
		var fv: int = int(fval)
		fb.pressed.connect(func(): Net.set_lobby_config({"first_to": fv}))
		_skirm_cfg_row.add_child(fb)
		_first_to_btns.append(fb)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skirm_cfg_row.add_child(spacer)

	_balance_btn = _btn("AUTO-BALANCE TEAMS", 12, 34.0)
	_balance_btn.custom_minimum_size = Vector2(180, 34)
	_balance_btn.pressed.connect(func(): Net.request_balance_teams())
	_skirm_cfg_row.add_child(_balance_btn)

	# --- Center Arena Roster (Swaps between Fleet Squadrons and Skirmish Point-Buy) ---
	var center := PanelContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_theme_stylebox_override("panel", CicTheme.make_panel_style(_pal, false, false, 14))
	root.add_child(center)

	# 1. Fleet Battle 75v50 Squadron Picker
	_fleet_view = HBoxContainer.new()
	_fleet_view.add_theme_constant_override("separation", 18)
	center.add_child(_fleet_view)
	_mcrn_sq_list = _make_team_column(_fleet_view, "MCRN FLEET  ·  50 SHIPS TOTAL (10 SQUADRONS)", CicTheme.palette_for("MCRN"), 0)
	_unn_sq_list = _make_team_column(_fleet_view, "UNN HOME FLEET  ·  75 SHIPS TOTAL (15 SQUADRONS)", CicTheme.palette_for("UNN"), 1)

	# 2. Player-Only Point-Buy & Team Split View
	_skirm_view = VBoxContainer.new()
	_skirm_view.add_theme_constant_override("separation", 12)
	_skirm_view.visible = false
	center.add_child(_skirm_view)

	var teams_row := HBoxContainer.new()
	teams_row.add_theme_constant_override("separation", 18)
	teams_row.custom_minimum_size = Vector2(0, 180)
	_skirm_view.add_child(teams_row)
	_skirm_mcrn_list = _make_team_column(teams_row, "MCRN TEAM (PLAYERS ONLY)", CicTheme.palette_for("MCRN"), 0)
	_skirm_unn_list = _make_team_column(teams_row, "UNN TEAM (PLAYERS ONLY)", CicTheme.palette_for("UNN"), 1)

	_budget_hdr = _lbl("SHIP POINT-BUY REQUISITION  (BUDGET: 300 PTS)", 14, _pal["accent_hi"])
	_skirm_view.add_child(_budget_hdr)

	var buy_scroll := ScrollContainer.new()
	buy_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_skirm_view.add_child(buy_scroll)
	_ship_buy_grid = GridContainer.new()
	_ship_buy_grid.columns = 3
	_ship_buy_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ship_buy_grid.add_theme_constant_override("h_separation", 10)
	_ship_buy_grid.add_theme_constant_override("v_separation", 8)
	buy_scroll.add_child(_ship_buy_grid)

	# --- Bottom Bar: Comms Chat + Ready / Launch ---
	var bot_row := HBoxContainer.new()
	bot_row.add_theme_constant_override("separation", 14)
	bot_row.custom_minimum_size = Vector2(0, 126)
	root.add_child(bot_row)

	var chat_pc := PanelContainer.new()
	chat_pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_pc.add_theme_stylebox_override("panel", CicTheme.make_panel_style(_pal, true, false, 10))
	bot_row.add_child(chat_pc)
	var chat_v := VBoxContainer.new()
	chat_v.add_theme_constant_override("separation", 6)
	chat_pc.add_child(chat_v)
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = true
	_chat_log.scroll_following = true
	_chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_log.add_theme_font_size_override("normal_font_size", 13)
	chat_v.add_child(_chat_log)
	var chat_in := HBoxContainer.new()
	chat_in.add_theme_constant_override("separation", 6)
	chat_v.add_child(chat_in)
	_chat_edit = LineEdit.new()
	_chat_edit.placeholder_text = "Transmit fleet comms..."
	_chat_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_edit.custom_minimum_size = Vector2(0, 32)
	_chat_edit.text_submitted.connect(_on_chat_submit)
	chat_in.add_child(_chat_edit)
	var send_b := _btn("SEND", 12, 32.0)
	send_b.custom_minimum_size = Vector2(76, 32)
	send_b.pressed.connect(func(): _on_chat_submit(_chat_edit.text))
	chat_in.add_child(send_b)

	var act_v := VBoxContainer.new()
	act_v.add_theme_constant_override("separation", 8)
	act_v.custom_minimum_size = Vector2(310, 0)
	bot_row.add_child(act_v)

	_ready_btn = _btn("[ ]  MARK READY", 15, 48.0)
	_ready_btn.toggle_mode = true
	_ready_btn.add_theme_stylebox_override("normal", CicTheme.make_tutorial_button_style(_pal, "normal"))
	_ready_btn.add_theme_stylebox_override("hover", CicTheme.make_tutorial_button_style(_pal, "hover"))
	_ready_btn.add_theme_stylebox_override("pressed", CicTheme.make_tutorial_button_style(_pal, "pressed"))
	_ready_btn.pressed.connect(func():
		_sfx.play("ui_toggle")
		Net.request_set_ready(_ready_btn.button_pressed))
	act_v.add_child(_ready_btn)

	_launch_btn = _btn(">  LAUNCH MULTIPLAYER MATCH", 17, 64.0)
	_launch_btn.add_theme_stylebox_override("normal", CicTheme.make_accent_button_style(_pal, "normal"))
	_launch_btn.add_theme_stylebox_override("hover", CicTheme.make_accent_button_style(_pal, "hover"))
	_launch_btn.add_theme_stylebox_override("pressed", CicTheme.make_accent_button_style(_pal, "pressed"))
	_launch_btn.add_theme_color_override("font_color", Color.WHITE)
	_launch_btn.pressed.connect(func():
		_sfx.play("ui_lock")
		Net.start_multiplayer_match())
	act_v.add_child(_launch_btn)


func _make_team_column(parent: Control, title: String, fpal: Dictionary, team_id: int) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	parent.add_child(col)

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	col.add_child(hdr_row)
	var bar := ColorRect.new()
	bar.color = fpal["accent"]
	bar.custom_minimum_size = Vector2(4, 22)
	hdr_row.add_child(bar)
	var hl := _lbl(title, 14, fpal["accent_hi"])
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_row.add_child(hl)
	var join_team := _btn("JOIN %s" % ("MCRN" if team_id == 0 else "UNN"), 12, 30.0)
	join_team.custom_minimum_size = Vector2(96, 30)
	var tid := team_id
	join_team.pressed.connect(func():
		_sfx.play("ui_toggle")
		Net.request_set_team(tid))
	hdr_row.add_child(join_team)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 5)
	scroll.add_child(list)
	return list


# --- Actions & Live UI Refresh -----------------------------------------------

func _local_lan_ip() -> String:
	if OS.has_feature("web"):
		return ""
	for addr in IP.get_local_addresses():
		var s := String(addr)
		if s.contains(".") and not s.begins_with("127.") and not s.begins_with("169.254."):
			return s
	return "127.0.0.1"


func _parse_port(txt: String) -> int:
	var clean := txt.strip_edges()
	if not clean.is_valid_int():
		return MpConfig.DEFAULT_PORT
	return clampi(int(clean), 1024, 65535)


func _save_relay_pref(rurl: String) -> void:
	if rurl != Settings.relay_url:
		Settings.relay_url = rurl
		Settings.save()


func _invite_text() -> String:
	if Net.relay_join_url != "":
		if OS.has_feature("web"):
			var page_url := str(JavaScriptBridge.eval("window.top ? (window.top.location.origin + window.top.location.pathname) : (window.location.origin + window.location.pathname)", true)).strip_edges()
			if page_url != "" and page_url != "null" and not page_url.begins_with("file:"):
				return "%s?connect=%s" % [page_url, Net.relay_join_url.uri_encode()]
		return Net.relay_join_url
	if not OS.has_feature("web"):
		return "%s:%d" % [_local_lan_ip(), Net.host_port]
	return ""


func _on_copy_invite() -> void:
	var txt := _invite_text()
	if txt == "":
		return
	DisplayServer.clipboard_set(txt)
	_sfx.play("ui_toggle")
	_copy_btn.text = "COPIED!"
	get_tree().create_timer(1.6).timeout.connect(func():
		if is_instance_valid(_copy_btn):
			_copy_btn.text = "COPY INVITE")


func _on_host_pressed() -> void:
	_sfx.play("ui_lock")
	var port := _parse_port(_port_edit.text) if _port_edit != null else MpConfig.DEFAULT_PORT
	if _port_edit != null:
		_port_edit.text = str(port)
	var rurl := _relay_edit.text.strip_edges().trim_suffix("/") if _relay_edit != null else ""
	if rurl != "":
		_save_relay_pref(rurl)
	var err := Net.host_server(port, _name_edit.text, false, rurl)
	if err != OK:
		_status_lbl.text = "ERROR hosting (%s)" % error_string(err)
	elif OS.has_feature("web"):
		Net._append_chat_server("SYSTEM", -1, "Opening relay room at %s..." % rurl)
	else:
		var lan_ip := _local_lan_ip()
		Net._append_chat_server("SYSTEM", -1, "Hosting UDP :%d (Desktop) + WS :%d (Browser: ws://%s:%d)" % [port, Net.ws_port, lan_ip, Net.ws_port])
	_refresh_ui()


func _on_join_pressed() -> void:
	_sfx.play("ui_lock")
	var port := _parse_port(_port_edit.text) if _port_edit != null else (MpConfig.DEFAULT_PORT + 1)
	var raw := _ip_edit.text.strip_edges()
	var rurl := _relay_edit.text.strip_edges().trim_suffix("/") if _relay_edit != null else ""
	if rurl != "":
		_save_relay_pref(rurl)
	if raw.is_empty():
		if OS.has_feature("web"):
			_status_lbl.text = "Enter a room code or ws(s):// server URL"
			return
		raw = "127.0.0.1"
		_ip_edit.text = raw
	var is_url := raw.begins_with("ws://") or raw.begins_with("wss://")
	if not is_url and raw.contains(":"):
		var parts := raw.split(":")
		raw = parts[0].strip_edges()
		if raw.is_empty():
			raw = "127.0.0.1"
		port = _parse_port(parts[1])
		if _port_edit != null:
			_port_edit.text = str(port)
	var err := Net.join_server(raw, port, _name_edit.text, rurl)
	if err != OK:
		_status_lbl.text = "ERROR connecting (%s)" % error_string(err)
	_refresh_ui()


func _on_conn_changed(_conn: bool, reason: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = reason
	_refresh_ui()


func _on_chat_submit(txt: String) -> void:
	if txt.strip_edges().is_empty():
		return
	Net.send_chat(txt)
	_chat_edit.text = ""


func _on_chat_received(sender: String, fac: int, text: String) -> void:
	var col := "#88d8ff" if fac == 1 else ("#ff9452" if fac == 0 else "#a8c0d4")
	var safe_sender := sender.replace("[", "[lb]")
	var safe_text := text.replace("[", "[lb]")
	_chat_log.append_text("[color=%s][b]%s:[/b][/color] %s\n" % [col, safe_sender, safe_text])


func _go_back() -> void:
	Net.disconnect_net()
	Game.return_to_menu()


func _refresh_ui() -> void:
	var online := Net.is_multiplayer()
	var is_host := Net.is_server()
	_host_btn.disabled = online
	_join_btn.disabled = online
	_disc_btn.disabled = not online
	_name_edit.editable = not online
	_ip_edit.editable = not online
	if _port_edit != null:
		_port_edit.editable = not online
	if _relay_edit != null:
		_relay_edit.editable = not online
	if _copy_btn != null:
		_copy_btn.visible = is_host and _invite_text() != ""

	if Net.is_server():
		_status_lbl.text = "HOSTING %s  ·  %d PLAYER(S)" % [Net.transport_summary(), Net.players.size()]
	elif Net.is_client():
		var dest := Net.host_address if (Net.host_address.begins_with("ws://") or Net.host_address.begins_with("wss://")) else ("%s:%d" % [Net.host_address, Net.host_port])
		_status_lbl.text = "CONNECTED (%s)  ·  PING %d ms" % [dest, Net.ping_ms]

	var cfg: Dictionary = Net.lobby_cfg
	var is_fleet: bool = int(cfg.get("mode", MpConfig.Mode.FLEET_BATTLE)) == MpConfig.Mode.FLEET_BATTLE
	_mode_fleet_btn.set_pressed_no_signal(is_fleet)
	_mode_skirm_btn.set_pressed_no_signal(not is_fleet)
	_mode_fleet_btn.disabled = not is_host
	_mode_skirm_btn.disabled = not is_host
	_fleet_cfg_row.visible = is_fleet
	_skirm_cfg_row.visible = not is_fleet
	_fleet_view.visible = is_fleet
	_skirm_view.visible = not is_fleet

	var ap_idx: int = int(cfg.get("active_preset", 1))
	for i in _preset_btns.size():
		_preset_btns[i].set_pressed_no_signal(i == ap_idx)
		_preset_btns[i].disabled = not is_host

	var budget: int = int(cfg.get("point_budget", 300))
	for i in _budget_btns.size():
		_budget_btns[i].set_pressed_no_signal(int(MpConfig.BUDGET_PRESETS[i]) == budget)
		_budget_btns[i].disabled = not is_host

	var ft: int = int(cfg.get("first_to", 3))
	for i in _first_to_btns.size():
		_first_to_btns[i].set_pressed_no_signal(int(MpConfig.FIRST_TO_PRESETS[i]) == ft)
		_first_to_btns[i].disabled = not is_host
	_balance_btn.disabled = not is_host

	var me: Dictionary = Net.local_player_info()
	_ready_btn.visible = Net.is_client()
	if not me.is_empty():
		var rdy := bool(me.get("ready", false))
		_ready_btn.set_pressed_no_signal(rdy)
		_ready_btn.text = "[OK]  READY (CLICK TO CANCEL)" if rdy else "[ ]  MARK READY"
	_launch_btn.visible = is_host or not online
	_launch_btn.disabled = not is_host

	if is_fleet:
		_rebuild_fleet_squadrons()
	else:
		_rebuild_skirmish_roster(budget)


func _clear_children(c: Node) -> void:
	for ch in c.get_children():
		ch.queue_free()


func _rebuild_fleet_squadrons() -> void:
	_clear_children(_mcrn_sq_list)
	_clear_children(_unn_sq_list)
	var by_fac_sq: Array = [{}, {}]
	for sl in Net.squadron_slots:
		var f: int = int(sl.faction_id)
		var sq: int = int(sl.squadron_idx)
		if not (by_fac_sq[f] as Dictionary).has(sq):
			(by_fac_sq[f] as Dictionary)[sq] = []
		((by_fac_sq[f] as Dictionary)[sq] as Array).append(sl)

	var counts := MpConfig.active_squadron_counts(Net.lobby_cfg)
	var res_m: int = maxi(0, MpConfig.FLEET_TOTAL_MCRN - counts.x * 5)
	var res_u: int = maxi(0, MpConfig.FLEET_TOTAL_UNN - counts.y * 5)

	for fid in 2:
		var target_list: VBoxContainer = _mcrn_sq_list if fid == 0 else _unn_sq_list
		var fpal: Dictionary = CicTheme.palette_for("MCRN" if fid == 0 else "UNN")
		var sq_map: Dictionary = by_fac_sq[fid]
		var sq_keys := sq_map.keys()
		sq_keys.sort()
		for sq in sq_keys:
			var arr: Array = sq_map[sq]
			if arr.is_empty():
				continue
			var sq_hdr := _lbl(">  %s  (%d SHIPS)" % [String(arr[0].squadron_name), arr.size()], 12, fpal["accent_hi"])
			target_list.add_child(sq_hdr)
			for sl in arr:
				var sid: int = int(sl.slot_id)
				var owner: int = int(sl.owner_peer)
				var is_mine := owner == Net.local_peer_id and Net.is_multiplayer()
				var owner_tag := "AI CONTROLLED"
				if is_mine:
					owner_tag = "* YOUR COMMAND"
				elif owner > 0:
					owner_tag = "PILOT: %s" % String(Net.players.get(owner, {}).get("name", "Peer %d" % owner))
				var b := _btn("%s  (%s)   —   %s" % [String(sl.ship_name).to_upper(), String(sl.class_name), owner_tag], 12, 34.0)
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				b.disabled = (not Net.is_multiplayer()) or (owner > 0 and not is_mine)
				if is_mine:
					b.add_theme_stylebox_override("normal", CicTheme.make_accent_button_style(fpal, "normal"))
				var claim_id := sid
				b.pressed.connect(func():
					_sfx.play("ui_lock")
					Net.request_claim_slot(claim_id))
				target_list.add_child(b)
		var res_cnt := res_m if fid == 0 else res_u
		if res_cnt > 0:
			var rlbl := _lbl("   + %d RESERVE SHIPS (%d REINFORCEMENT SQUADRONS AT ORBITAL BEACONS)" % [res_cnt, res_cnt / 5], 12, fpal["cyan"])
			target_list.add_child(rlbl)


func _rebuild_skirmish_roster(budget: int) -> void:
	_clear_children(_skirm_mcrn_list)
	_clear_children(_skirm_unn_list)
	_clear_children(_ship_buy_grid)

	var me: Dictionary = Net.local_player_info()
	var my_team: int = int(me.get("team", 0))
	var my_ship: String = String(me.get("ship_class", "corvette"))
	var my_cost: int = MpConfig.ship_cost(my_ship)
	_budget_hdr.text = "SHIP POINT-BUY REQUISITION  ·  YOUR LOADOUT: %s (%d / %d PTS)" % [
		my_ship.to_upper(), my_cost, budget
	]

	for pid in Net.players:
		var p: Dictionary = Net.players[pid]
		if bool(p.get("dedicated", false)):
			continue
		var fid: int = int(p.get("team", 0))
		var tlist: VBoxContainer = _skirm_mcrn_list if fid == 0 else _skirm_unn_list
		var cid: String = String(p.get("ship_class", "corvette"))
		var cost := MpConfig.ship_cost(cid)
		var rdy_str := "[READY]" if bool(p.get("ready", false)) else "[WAIT]"
		var ping_str := ("%dms" % int(p.get("ping_ms", 0))) if pid != 1 else "HOST"
		var row_lbl := _lbl("%s  %s  ·  %s (%d pts)  ·  %s" % [
			rdy_str, String(p.get("name", "Pilot")), cid.to_upper(), cost, ping_str
		], 13, Color(0.55, 0.96, 0.65) if bool(p.get("ready", false)) else _pal["text"])
		tlist.add_child(row_lbl)

	var cross: bool = bool(Net.lobby_cfg.get("cross_faction", false))
	for cid in ShipDefs.all_ids():
		var def := ShipDefs.get_def(cid)
		var cost := MpConfig.ship_cost(cid)
		var allowed := MpConfig.can_pick_ship(cid, my_team, budget, cross)
		var fpal := CicTheme.palette_for(String(def.faction))
		var b := _btn("%s\n%d PTS  ·  %.0fg  ·  %d RAIL  ·  %d PDC" % [
			String(def.class_name).to_upper(), cost, float(def.max_g), (def.railguns as Array).size(), (def.pdcs as Array).size()
		], 13, 62.0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = (not Net.is_multiplayer()) or not allowed
		if cid == my_ship and Net.is_multiplayer():
			b.add_theme_stylebox_override("normal", CicTheme.make_accent_button_style(fpal, "normal"))
		var pick_id: String = String(cid)
		b.pressed.connect(func():
			_sfx.play("ui_lock")
			Net.request_pick_ship(pick_id))
		_ship_buy_grid.add_child(b)
