class_name HudMenus
extends Control
## In-battle menus layered over the HUD: pause, settings and end of battle.
## Owns Esc handling while a battle is running.

var hud: Hud
var pause_panel: PanelContainer
var settings_panel: PanelContainer
var end_panel: PanelContainer
var _end_title: Label
var _end_summary: Label
var _dim: ColorRect   # darkens the battle view behind an open menu


func setup(p_hud: Hud) -> void:
	hud = p_hud
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.45)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.visible = false
	add_child(_dim)
	_build_pause_panel()
	_build_settings_panel()
	_build_end_panel()


func _process(_dt: float) -> void:
	var menu_up := pause_panel.visible or settings_panel.visible or end_panel.visible
	if get_tree().paused and not menu_up and not hud.show_help:
		pause_panel.visible = true
		menu_up = true
	_dim.visible = menu_up


func show_end(title: String, summary: String) -> void:
	_end_title.text = title
	_end_summary.text = summary
	end_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _make_panel(title: String) -> Array:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.04, 0.08, 0.9)
	sb.border_color = Color(0.4, 0.6, 0.9, 0.6)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(24)
	pc.add_theme_stylebox_override("panel", sb)
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	pc.add_child(vb)
	var l := Label.new()
	l.text = title
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 30)
	vb.add_child(l)
	add_child(pc)
	pc.visible = false
	return [pc, vb, l]


func _button(vb: VBoxContainer, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(280, 40)
	b.pressed.connect(cb)
	vb.add_child(b)


func _build_pause_panel() -> void:
	var p := _make_panel("PAUSED")
	pause_panel = p[0]
	_button(p[1], "Resume", _resume)
	# The help overlay is HUD drawing, beneath these panels: swap the menu out
	# while it's up; _process brings the menu back when help closes.
	_button(p[1], "Controls (F1)", func():
		pause_panel.visible = false
		hud.show_help = true)
	_button(p[1], "Settings", func():
		pause_panel.visible = false
		settings_panel.visible = true)
	_button(p[1], "Return to Menu", func(): Game.return_to_menu())
	_button(p[1], "Quit to Desktop", func(): get_tree().quit())


func _build_settings_panel() -> void:
	var p := _make_panel("SETTINGS")
	settings_panel = p[0]
	p[1].add_child(SettingsPanel.new())
	_button(p[1], "Back", _close_settings)


func _close_settings() -> void:
	settings_panel.visible = false
	pause_panel.visible = get_tree().paused


func _build_end_panel() -> void:
	var p := _make_panel("")
	end_panel = p[0]
	_end_title = p[2]
	_end_title.add_theme_font_size_override("font_size", 44)
	_end_summary = Label.new()
	_end_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_summary.custom_minimum_size = Vector2(560, 0)
	_end_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p[1].add_child(_end_summary)
	_button(p[1], "Return to Menu", func(): Game.return_to_menu())
	_button(p[1], "Keep Watching", func():
		end_panel.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)


func _resume() -> void:
	get_tree().paused = false
	pause_panel.visible = false
	settings_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(ev: InputEvent) -> void:
	if not ev.is_action_pressed("pause"):
		return
	if end_panel.visible:
		pass   # the end panel is already a menu; don't stack the pause menu on it
	elif get_tree().paused and hud.show_help:
		hud.show_help = false   # back to the pause menu
	elif settings_panel.visible:
		_close_settings()
	elif get_tree().paused:
		_resume()
	else:
		get_tree().paused = true
		pause_panel.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_viewport().set_input_as_handled()
