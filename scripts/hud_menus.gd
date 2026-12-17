class_name HudMenus
extends Control
## In-battle Expanse CIC menus layered over the HUD: pause, settings and
## mission report (end of battle). Dynamically themes to the player's ship
## faction (MCRN K-19 Tactical OS vs UNN SolCom Fleet OS) and owns Esc handling.

var hud: Hud
var pause_panel: PanelContainer
var settings_panel: PanelContainer
var end_panel: PanelContainer

var _faction: String = "MCRN"
var _pal: Dictionary = {}

var _dim: ColorRect
var _pause_title: Label
var _pause_sub: Label
var _pause_resume_btn: Button
var _pause_tut_btn: Button
var _pause_tut_restart_btn: Button

var _settings_title: Label

var _end_kicker: Label
var _end_title: Label
var _end_summary: Label
var _end_primary_btn: Button
var _end_is_defeat: bool = false
var _end_hazard: Control

var _separators: Array[ColorRect] = []


func setup(p_hud: Hud) -> void:
	hud = p_hud
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_faction = _resolve_faction()
	_pal = CicTheme.palette_for(_faction)
	theme = CicTheme.make_ui_theme(_faction)

	_dim = ColorRect.new()
	_dim.color = Color(0.015, 0.014, 0.016, 0.64)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.visible = false
	_dim.draw.connect(func():
		CicTheme.draw_scanline_grid(_dim, Rect2(Vector2.ZERO, _dim.size), _pal, 0.045))
	add_child(_dim)

	_build_pause_panel()
	_build_settings_panel()
	_build_end_panel()
	_apply_faction_theme(_faction)


func _resolve_faction() -> String:
	if hud != null and hud.battle != null:
		var pl: Variant = hud.battle.get("player")
		if pl != null and is_instance_valid(pl):
			var def: Dictionary = pl.def
			if def.has("faction"):
				return CicTheme.normalize_faction(String(def["faction"]))
	return CicTheme.faction_of_class(Game.selected_class)


func _player_callsign_line() -> String:
	if hud != null and hud.battle != null:
		var pl: Variant = hud.battle.get("player")
		if pl != null and is_instance_valid(pl):
			var cls: String = String(pl.def.get("class_name", "")).to_upper()
			return "%s  ·  %s" % [String(pl.ship_name).to_upper(), cls]
	return "OBSERVER LINK  ·  HIGH EARTH ORBIT"


func _process(_dt: float) -> void:
	var menu_up: bool = pause_panel.visible or settings_panel.visible or end_panel.visible
	if get_tree().paused and not menu_up and not hud.show_help:
		_sync_faction()
		pause_panel.visible = true
		menu_up = true
	if menu_up:
		_sync_faction()
	_dim.visible = menu_up


func _sync_faction() -> void:
	var cur: String = _resolve_faction()
	if cur != _faction:
		_apply_faction_theme(cur)
	if _pause_sub != null:
		_pause_sub.text = _player_callsign_line()
	_sync_tutorial_buttons()


func _sync_tutorial_buttons() -> void:
	if _pause_tut_btn == null:
		return
	if Net.is_multiplayer():
		_pause_tut_btn.text = ">  SQUADRON COMMAND ROSTER  [F4]"
		_pause_tut_btn.visible = hud != null and hud.battle != null and hud.battle.net_sync != null and hud.battle.net_sync.is_fleet_mode()
		if _pause_tut_restart_btn != null:
			_pause_tut_restart_btn.text = "<  RETURN ALL TO MP LOBBY"
			_pause_tut_restart_btn.visible = Net.is_server()
		return
	var tut: TutorialDirector = hud.battle.tutorial if (hud != null and hud.battle != null) else null
	_pause_tut_btn.visible = true
	if tut != null:
		_pause_tut_btn.text = ">  TAKE MANUAL CONTROL  [F2]" if tut.demo_ai_active else ">  RESUME DEMO AI  [F2]"
		if _pause_tut_restart_btn != null:
			_pause_tut_restart_btn.text = "RESTART TUTORIAL (CH. 1)"
			_pause_tut_restart_btn.visible = true
	else:
		_pause_tut_btn.text = ">  INTERACTIVE CIC TUTORIAL"
		if _pause_tut_restart_btn != null:
			_pause_tut_restart_btn.visible = false


func show_end(title: String, summary: String) -> void:
	_sync_faction()
	var upper: String = title.to_upper()
	_end_title.text = upper
	_end_summary.text = summary
	_end_is_defeat = upper.contains("DEFEAT") or upper.contains("LOST") or upper.contains("DESTROYED")
	var title_col: Color = _pal["accent_hi"]
	if upper.contains("VICTORY") or upper.contains("WON"):
		title_col = _pal["good"]
	elif _end_is_defeat:
		title_col = _pal["danger"]
	_end_title.add_theme_color_override("font_color", title_col)
	if _end_hazard != null:
		_end_hazard.visible = _end_is_defeat
		_end_hazard.queue_redraw()
	end_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _apply_faction_theme(faction: String) -> void:
	_faction = CicTheme.normalize_faction(faction)
	_pal = CicTheme.palette_for(_faction)
	theme = CicTheme.make_ui_theme(_faction)

	var accent_hi: Color = _pal["accent_hi"]
	var border: Color = _pal["border"]
	var text_col: Color = _pal["text"]
	var text_dim: Color = _pal["text_dim"]
	var callsign: String = String(_pal["callsign"])

	_dim.color = Color(0.010, 0.018, 0.032, 0.66) if _faction == "UNN" else Color(0.020, 0.014, 0.012, 0.66)
	_dim.queue_redraw()

	var modal_sb: StyleBoxFlat = CicTheme.make_panel_style(_pal, true, true, 24)
	modal_sb.content_margin_top = 40.0
	pause_panel.add_theme_stylebox_override("panel", modal_sb)
	settings_panel.add_theme_stylebox_override("panel", modal_sb.duplicate() as StyleBoxFlat)
	end_panel.add_theme_stylebox_override("panel", modal_sb.duplicate() as StyleBoxFlat)

	_pause_title.text = ("%s // TAC-MENU (LIVE)" if Net.is_multiplayer() else "%s // PAUSED") % callsign
	_pause_title.add_theme_color_override("font_color", text_col)
	_pause_sub.text = _player_callsign_line()
	_pause_sub.add_theme_color_override("font_color", accent_hi)

	_settings_title.text = "%s // SYSTEM CONFIG" % callsign
	_settings_title.add_theme_color_override("font_color", accent_hi)

	_end_kicker.text = "%s // MISSION REPORT" % callsign
	_end_kicker.add_theme_color_override("font_color", accent_hi)
	_end_summary.add_theme_color_override("font_color", text_col)

	for primary_btn in [_pause_resume_btn, _end_primary_btn]:
		primary_btn.add_theme_stylebox_override("normal", CicTheme.make_accent_button_style(_pal, "normal"))
		primary_btn.add_theme_stylebox_override("hover", CicTheme.make_accent_button_style(_pal, "hover"))
		primary_btn.add_theme_stylebox_override("pressed", CicTheme.make_accent_button_style(_pal, "pressed"))
		primary_btn.add_theme_color_override("font_color", Color.WHITE)
		primary_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	if _pause_tut_btn != null:
		_pause_tut_btn.add_theme_stylebox_override("normal", CicTheme.make_tutorial_button_style(_pal, "normal"))
		_pause_tut_btn.add_theme_stylebox_override("hover", CicTheme.make_tutorial_button_style(_pal, "hover"))
		_pause_tut_btn.add_theme_stylebox_override("pressed", CicTheme.make_tutorial_button_style(_pal, "pressed"))
		_pause_tut_btn.add_theme_color_override("font_color", Color.WHITE)
		_pause_tut_btn.add_theme_color_override("font_hover_color", Color.WHITE)

	for sep in _separators:
		sep.color = border

	pause_panel.queue_redraw()
	settings_panel.queue_redraw()
	end_panel.queue_redraw()
	if _end_hazard:
		_end_hazard.queue_redraw()
	# Keep dim text muted cleanly.
	var _unused_dim: Color = text_dim


func _separator() -> ColorRect:
	var r := ColorRect.new()
	r.color = _pal["border"]
	r.custom_minimum_size = Vector2(0, 1)
	_separators.append(r)
	return r


func _attach_frame(pc: PanelContainer, draw_fn: Callable) -> void:
	pc.draw.connect(draw_fn.bind(pc))


func _make_panel(title: String, min_w := 340.0) -> Array:
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	pc.custom_minimum_size = Vector2(min_w, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	pc.add_child(vb)
	var l := Label.new()
	l.text = title
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 26)
	vb.add_child(l)
	pc.resized.connect(func():
		pc.offset_left = -pc.size.x * 0.5
		pc.offset_right = pc.size.x * 0.5
		pc.offset_top = -pc.size.y * 0.5
		pc.offset_bottom = pc.size.y * 0.5)
	add_child(pc)
	pc.visible = false
	return [pc, vb, l]


func _button(vb: VBoxContainer, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(368, 48)
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(cb)
	vb.add_child(b)
	return b


func _build_pause_panel() -> void:
	var p: Array = _make_panel("PAUSED", 424.0)
	pause_panel = p[0] as PanelContainer
	var vb: VBoxContainer = p[1] as VBoxContainer
	_pause_title = p[2] as Label

	_pause_sub = Label.new()
	_pause_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_sub.add_theme_font_size_override("font_size", 13)
	vb.add_child(_pause_sub)
	vb.add_child(_separator())

	_pause_resume_btn = _button(vb, ">  RESUME ENGAGEMENT", _resume)
	_pause_tut_btn = _button(vb, ">  INTERACTIVE CIC TUTORIAL", _on_pause_tutorial)
	_pause_tut_restart_btn = _button(vb, "RESTART TUTORIAL (CH. 1)", func():
		if Net.is_multiplayer() and Net.is_server():
			Net.return_all_to_lobby()
			return
		var tut: TutorialDirector = hud.battle.tutorial if (hud != null and hud.battle != null) else null
		if tut != null:
			tut.restart_tutorial()
		_resume())
	_pause_tut_restart_btn.visible = false
	# The help overlay is HUD drawing, beneath these panels: swap the menu out
	# while it's up; _process brings the menu back when help closes.
	_button(vb, "CONTROLS REFERENCE  [F1]", func():
		pause_panel.visible = false
		hud.show_help = true)
	_button(vb, "SYSTEM SETTINGS", func():
		pause_panel.visible = false
		settings_panel.visible = true)
	_button(vb, "RETURN TO FLEET TERMINAL", func():
		if Net.is_multiplayer():
			Net.disconnect_net()
		Game.return_to_menu())
	if not OS.has_feature("web"):
		_button(vb, "QUIT TO DESKTOP", func(): get_tree().quit())
	_sync_tutorial_buttons()

	_attach_frame(pause_panel, func(ov: Control):
		CicTheme.draw_cic_frame_overlay(ov, Rect2(Vector2.ZERO, ov.size), _pal,
			String(_pal["os_tag"]), "TAC-HOLD", _pal["warn"]))


func _on_pause_tutorial() -> void:
	if Net.is_multiplayer():
		_resume()
		if hud != null and hud.mp_hud != null:
			hud.mp_hud.toggle_squadrons(hud)
		return
	var tut: TutorialDirector = hud.battle.tutorial if (hud != null and hud.battle != null) else null
	if tut != null:
		get_tree().paused = false
		pause_panel.visible = false
		settings_panel.visible = false
		tut.toggle_demo_ai()
		return
	Game.tutorial = true
	Game.observer = false
	Game.selected_class = "corvette"
	Game.squadrons = 1
	Game.start_battle()


func _build_settings_panel() -> void:
	var p: Array = _make_panel("SETTINGS", 440.0)
	settings_panel = p[0] as PanelContainer
	var vb: VBoxContainer = p[1] as VBoxContainer
	_settings_title = p[2] as Label
	vb.add_child(_separator())
	vb.add_child(SettingsPanel.new())
	vb.add_child(_separator())
	_button(vb, "<  BACK TO PAUSE MENU", _close_settings)

	_attach_frame(settings_panel, func(ov: Control):
		CicTheme.draw_cic_frame_overlay(ov, Rect2(Vector2.ZERO, ov.size), _pal,
			String(_pal["os_tag"]), "LIVE PARAMS", _pal["good"]))


func is_any_open() -> bool:
	return (pause_panel != null and pause_panel.visible) \
		or (settings_panel != null and settings_panel.visible) \
		or (end_panel != null and end_panel.visible)


func _close_settings() -> void:
	settings_panel.visible = false
	pause_panel.visible = get_tree().paused or Net.is_multiplayer()


func _build_end_panel() -> void:
	var p: Array = _make_panel("", 600.0)
	end_panel = p[0] as PanelContainer
	var vb: VBoxContainer = p[1] as VBoxContainer
	_end_title = p[2] as Label
	_end_title.add_theme_font_size_override("font_size", 40)

	_end_kicker = Label.new()
	_end_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_kicker.add_theme_font_size_override("font_size", 12)
	vb.add_child(_end_kicker)
	vb.move_child(_end_kicker, 0)

	_end_hazard = Control.new()
	_end_hazard.custom_minimum_size = Vector2(0, 10)
	_end_hazard.visible = false
	_end_hazard.draw.connect(func():
		CicTheme.draw_hazard_banner(_end_hazard, Rect2(Vector2.ZERO, _end_hazard.size), _pal["danger"], 0.0))
	vb.add_child(_end_hazard)

	vb.add_child(_separator())

	_end_summary = Label.new()
	_end_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_summary.custom_minimum_size = Vector2(540, 0)
	_end_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_summary.add_theme_font_size_override("font_size", 15)
	vb.add_child(_end_summary)
	vb.add_child(_separator())

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(btn_row)

	_end_primary_btn = Button.new()
	_end_primary_btn.text = ">  RETURN TO LOBBY" if (Net.is_multiplayer() and Net.is_server()) else ">  RETURN TO TERMINAL"
	_end_primary_btn.custom_minimum_size = Vector2(240, 44)
	_end_primary_btn.add_theme_font_size_override("font_size", 14)
	_end_primary_btn.pressed.connect(func():
		if Net.is_multiplayer():
			if Net.is_server():
				Net.return_all_to_lobby()
				return
			Net.disconnect_net()
		Game.return_to_menu())
	btn_row.add_child(_end_primary_btn)

	var keep := Button.new()
	keep.text = "KEEP WATCHING"
	keep.custom_minimum_size = Vector2(200, 44)
	keep.add_theme_font_size_override("font_size", 14)
	keep.pressed.connect(func():
		end_panel.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)
	btn_row.add_child(keep)

	_attach_frame(end_panel, func(ov: Control):
		var led: Color = _pal["danger"] if _end_is_defeat else _pal["good"]
		CicTheme.draw_cic_frame_overlay(ov, Rect2(Vector2.ZERO, ov.size), _pal,
			String(_pal["callsign"]) + " // MISSION REPORT", "AAR TELEMETRY", led))


func _resume() -> void:
	get_tree().paused = false
	pause_panel.visible = false
	settings_panel.visible = false
	var tut: TutorialDirector = hud.battle.tutorial if (hud != null and hud.battle != null) else null
	if tut != null and tut.demo_ai_active:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(ev: InputEvent) -> void:
	if not ev.is_action_pressed("pause"):
		return
	if end_panel.visible:
		pass   # the end panel is already a menu; don't stack the pause menu on it
	elif settings_panel.visible:
		_close_settings()
	elif pause_panel.visible:
		_resume()
	elif hud.show_help:
		hud.show_help = false
		if get_tree().paused:
			pause_panel.visible = true
	elif get_tree().paused:
		_resume()
	elif hud.mp_hud != null and hud.mp_hud.show_squadrons:
		hud.mp_hud.toggle_squadrons(hud)
	elif hud.show_tactical:
		hud.show_tactical = false
	elif hud.show_weapon_config:
		hud.toggle_weapon_config(false)
	else:
		_sync_faction()
		if not Net.is_multiplayer():
			get_tree().paused = true
		pause_panel.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_viewport().set_input_as_handled()
