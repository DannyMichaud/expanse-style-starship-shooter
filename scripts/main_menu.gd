extends Control
## Main menu: ship selection with a live 3D preview above Earth, class
## details, controls reference and launch.

const SKY_SHADER := preload("res://shaders/space_sky.gdshader")
const SUN_DIR := Vector3(0.6, 0.35, -0.72)

const COL_BG := Color(0.03, 0.04, 0.06, 0.82)
const COL_BORDER := Color(0.45, 0.55, 0.65, 0.35)
const COL_TEXT := Color(0.86, 0.9, 0.94)
const COL_DIM := Color(0.55, 0.6, 0.66)
const COL_ACCENT := Color(0.95, 0.72, 0.35)


var _ship_root: Node3D
var _cam: Camera3D
var _orbit := 0.0
var _cam_dist := 100.0
var _cam_target := Vector3.ZERO
var _details: RichTextLabel
var _class_title: Label
var _faction_label: Label
var _controls_panel: PanelContainer
var _settings_panel: PanelContainer
var _ship_buttons: Dictionary = {}
var _shot_timer := -1.0
var _sfx: Sfx


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	theme = _make_theme()
	_sfx = Sfx.new()
	add_child(_sfx)
	_build_preview()
	_build_ui()
	_connect_clicks(self)
	var ids := ShipDefs.all_ids()
	if not ids.has(Game.selected_class):
		Game.selected_class = ids[0]
	_select(Game.selected_class)
	if Game.autotest_restart_pending:
		Game.autotest_restart_pending = false
		Game.call_deferred("start_battle")
	if Game.autotest_menu_shot:
		_shot_timer = 2.5
		_controls_panel.visible = Game.autotest_shot_views.has("controls")
		_settings_panel.visible = Game.autotest_shot_views.has("settings")


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("pause") and (_controls_panel.visible or _settings_panel.visible):
		_controls_panel.visible = false
		_settings_panel.visible = false
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_orbit += delta * 0.12
	if _cam:
		var elev := 0.45 + sin(_orbit * 0.7) * 0.08
		var dir := Vector3(sin(_orbit + 0.9) * cos(elev), sin(elev), cos(_orbit + 0.9) * cos(elev))
		_cam.position = _cam_target + dir * _cam_dist
		_cam.look_at(_cam_target, Vector3.UP)
	if _shot_timer > 0.0:
		_shot_timer -= delta
		if _shot_timer <= 0.0:
			Game.save_screenshot("menu_" + Game.selected_class)
			get_tree().quit()


# --- 3D preview ---------------------------------------------------------------

func _build_preview() -> void:
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(svc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(vp)

	var mat := ShaderMaterial.new()
	mat.shader = SKY_SHADER
	mat.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	mat.set_shader_parameter("earth_dir", Vector3(0.15, -1.0, 0.25).normalized())
	mat.set_shader_parameter("earth_ang_radius", 1.12)
	mat.set_shader_parameter("star_intensity", 1.0)
	var sky := Sky.new()
	sky.sky_material = mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.35
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_energy = 2.2
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.shadow_enabled = true
	vp.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -SUN_DIR.normalized(), Vector3.UP)

	# Earthshine fill from below.
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.25
	fill.light_color = Color(0.45, 0.6, 0.9)
	vp.add_child(fill)
	fill.look_at_from_position(Vector3.ZERO, Vector3(0.1, 1.0, 0.1), Vector3.FORWARD)

	_ship_root = Node3D.new()
	vp.add_child(_ship_root)
	_cam = Camera3D.new()
	_cam.fov = 38.0
	_cam.near = 0.5
	_cam.far = 20000.0
	vp.add_child(_cam)


func _show_ship(def: Dictionary) -> void:
	for c in _ship_root.get_children():
		c.queue_free()
	var ship := Node3D.new()
	_ship_root.add_child(ship)
	var mi := MeshInstance3D.new()
	mi.mesh = ShipBuilder.get_geometry(def).mesh
	ship.add_child(mi)
	for p in def.pdcs:
		var nodes := ShipBuilder.build_turret("pdc", def.faction, p.pos, p.normal, p.scale)
		ship.add_child(nodes[0])
	for r in def.railguns:
		if r.kind == "turret":
			ship.add_child(ShipBuilder.build_turret("rail", def.faction, r.pos, r.normal, r.scale)[0])
	# Idle drive glow at the nozzles.
	for d in def.drives:
		var s := Sprite3D.new()
		s.texture = ShipBuilder.glow_texture()
		s.material_override = ShipBuilder.glow_sprite_material(Color(0.6, 0.75, 1.0), 1.2)
		s.pixel_size = float(d.radius) * 3.0 / 128.0
		s.position = d.pos
		ship.add_child(s)
	var geo := ShipBuilder.get_geometry(def)
	_cam_dist = maxf(geo.radius * 4.6, 40.0)
	_cam_target = Vector3.ZERO
	_cam.v_offset = geo.radius * 0.25
	_cam.far = _cam_dist * 20.0


# --- UI -----------------------------------------------------------------------

func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 15
	t.set_color("font_color", "Label", COL_TEXT)
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.08, 0.1, 0.13, 0.85)
	btn.border_color = COL_BORDER
	btn.set_border_width_all(1)
	btn.set_content_margin_all(8)
	var hov := btn.duplicate() as StyleBoxFlat
	hov.bg_color = Color(0.14, 0.17, 0.22, 0.95)
	hov.border_color = Color(0.7, 0.78, 0.86, 0.7)
	var prs := btn.duplicate() as StyleBoxFlat
	prs.bg_color = Color(0.2, 0.16, 0.08, 0.95)
	prs.border_color = COL_ACCENT
	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", hov)
	t.set_stylebox("pressed", "Button", prs)
	t.set_stylebox("hover_pressed", "Button", prs)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", COL_TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", COL_ACCENT)
	return t


func _panel_style(border := COL_BORDER) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = COL_BG
	s.border_color = border
	s.set_border_width_all(1)
	s.set_content_margin_all(18)
	return s


func _label(text: String, size := 15, color := COL_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _build_ui() -> void:
	# Left column: title, ship list, scenario, buttons.
	var left := PanelContainer.new()
	left.add_theme_stylebox_override("panel", _panel_style())
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.offset_left = 24
	left.offset_top = 24
	left.offset_bottom = -24
	left.offset_right = 24 + 400
	add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	left.add_child(lv)

	var title := _label("FLIP & BURN", 44, Color(0.96, 0.95, 0.92))
	lv.add_child(title)
	var sub := _label("Battle Above Earth — an Expanse-inspired fleet combat prototype", 13, COL_DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(sub)
	lv.add_child(_separator())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	var group := ButtonGroup.new()
	for fac in [ShipDefs.FACTION_MCRN, ShipDefs.FACTION_UNN]:
		var info: Dictionary = ShipDefs.FACTION_INFO[fac]
		var head := _label(String(info.name).to_upper(), 12, info.hud_color)
		head.add_theme_constant_override("line_spacing", 0)
		var hm := MarginContainer.new()
		hm.add_theme_constant_override("margin_top", 6)
		hm.add_child(head)
		list.add_child(hm)
		for id in ShipDefs.all_ids():
			var def := ShipDefs.get_def(id)
			if def.faction != fac:
				continue
			list.add_child(_ship_button(def, group, info.hud_color))

	lv.add_child(_separator())
	var blurb := _label("The MCRN fleet is making a run on Earth. The UNN home fleet moves to intercept in high orbit. Pick a ship and join the line.", 13, COL_DIM)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(blurb)
	if not Game.last_result.is_empty():
		var lr := _label("LAST BATTLE — %s: %s" % [Game.last_result.get("title", ""), Game.last_result.get("summary", "")], 12, COL_ACCENT)
		lr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lv.add_child(lr)

	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 6)
	var size_lbl := _label("FLEETS", 12, COL_DIM)
	size_lbl.custom_minimum_size = Vector2(52, 0)
	size_row.add_child(size_lbl)
	var size_group := ButtonGroup.new()
	for n in [1, 2, 3]:
		var sb := Button.new()
		sb.text = "%d SHIPS" % (n * 10)
		sb.toggle_mode = true
		sb.button_group = size_group
		sb.button_pressed = Game.squadrons == n
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.pressed.connect(func(): Game.squadrons = n)
		size_row.add_child(sb)
	lv.add_child(size_row)

	var launch_row := HBoxContainer.new()
	launch_row.add_theme_constant_override("separation", 8)
	lv.add_child(launch_row)
	var launch := Button.new()
	launch.text = "LAUNCH"
	launch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	launch.custom_minimum_size = Vector2(0, 52)
	launch.add_theme_font_size_override("font_size", 22)
	var ls := _panel_style(COL_ACCENT)
	ls.bg_color = Color(0.35, 0.2, 0.06, 0.9)
	ls.set_content_margin_all(8)
	launch.add_theme_stylebox_override("normal", ls)
	var lh := ls.duplicate() as StyleBoxFlat
	lh.bg_color = Color(0.5, 0.3, 0.08, 0.95)
	launch.add_theme_stylebox_override("hover", lh)
	launch.add_theme_color_override("font_color", Color(1.0, 0.9, 0.7))
	launch.pressed.connect(func():
		Game.observer = false
		Game.start_battle())
	launch_row.add_child(launch)
	var watch := Button.new()
	watch.text = "OBSERVE"
	watch.tooltip_text = "Watch an all-AI battle; the camera follows the heaviest fighting"
	watch.custom_minimum_size = Vector2(120, 52)
	watch.pressed.connect(func():
		Game.observer = true
		Game.start_battle())
	launch_row.add_child(watch)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	lv.add_child(row)
	var ctl := Button.new()
	ctl.text = "CONTROLS"
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctl.pressed.connect(func(): _toggle_overlay(_controls_panel))
	row.add_child(ctl)
	var st := Button.new()
	st.text = "SETTINGS"
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st.pressed.connect(func(): _toggle_overlay(_settings_panel))
	row.add_child(st)
	var quit := Button.new()
	quit.text = "QUIT"
	quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit.pressed.connect(func(): get_tree().quit())
	row.add_child(quit)

	# Right column: class details.
	var right := PanelContainer.new()
	right.add_theme_stylebox_override("panel", _panel_style())
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.offset_right = -24
	right.offset_left = -24 - 420
	right.offset_top = 24
	add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)
	_faction_label = _label("", 12, COL_DIM)
	rv.add_child(_faction_label)
	_class_title = _label("", 24)
	_class_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_class_title)
	rv.add_child(_separator())
	_details = RichTextLabel.new()
	_details.bbcode_enabled = true
	_details.fit_content = true
	_details.scroll_active = false
	_details.add_theme_font_size_override("normal_font_size", 14)
	_details.add_theme_font_size_override("bold_font_size", 14)
	_details.add_theme_color_override("default_color", COL_TEXT)
	rv.add_child(_details)

	# Controls and settings overlays.
	var cv := _overlay("CONTROLS")
	_controls_panel = cv.get_parent()
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 4)
	cv.add_child(grid)
	for c in ControlsRef.rows():
		grid.add_child(_label(c[0], 14, COL_ACCENT))
		grid.add_child(_label(c[1], 14))
	_overlay_close(cv)
	var sv := _overlay("SETTINGS")
	_settings_panel = sv.get_parent()
	sv.add_child(SettingsPanel.new())
	_overlay_close(sv)


## Centred modal panel with a title; returns the content box. Hidden by default.
func _overlay(title: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	var ps := _panel_style(COL_ACCENT)
	ps.bg_color = Color(0.03, 0.04, 0.06, 0.96)
	pc.add_theme_stylebox_override("panel", ps)
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.visible = false
	add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	pc.add_child(v)
	v.add_child(_label(title, 18, COL_ACCENT))
	v.add_child(_separator())
	pc.resized.connect(func():
		pc.offset_left = -pc.size.x * 0.5
		pc.offset_right = pc.size.x * 0.5
		pc.offset_top = -pc.size.y * 0.5
		pc.offset_bottom = pc.size.y * 0.5)
	return v


func _overlay_close(v: VBoxContainer) -> void:
	var close := Button.new()
	close.text = "CLOSE"
	var pc: Control = v.get_parent()
	close.pressed.connect(func(): pc.visible = false)
	v.add_child(close)


## Shows `panel` and hides the other overlay.
func _toggle_overlay(panel: Control) -> void:
	var show := not panel.visible
	_controls_panel.visible = false
	_settings_panel.visible = false
	panel.visible = show


func _separator() -> Control:
	var r := ColorRect.new()
	r.color = COL_BORDER
	r.custom_minimum_size = Vector2(0, 1)
	return r


func _ship_button(def: Dictionary, group: ButtonGroup, fcol: Color) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.custom_minimum_size = Vector2(0, 54)
	var sel := StyleBoxFlat.new()
	sel.bg_color = Color(fcol.r * 0.25, fcol.g * 0.25, fcol.b * 0.25, 0.9)
	sel.border_color = fcol
	sel.set_border_width_all(1)
	sel.border_width_left = 4
	sel.set_content_margin_all(8)
	b.add_theme_stylebox_override("pressed", sel)
	b.add_theme_stylebox_override("hover_pressed", sel)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_right", 10)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(v)
	var n := _label(String(def.class_name).to_upper(), 14)
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(n)
	var r := _label("%s  ·  %d m  ·  %.0f g" % [ShipDefs.ROLE_LABEL.get(def.role, def.role), int(def.length), def.max_g], 12, fcol)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(r)
	b.pressed.connect(_select.bind(def.id))
	_ship_buttons[def.id] = b
	return b


func _connect_clicks(n: Node) -> void:
	for c in n.get_children():
		if c is BaseButton:
			c.pressed.connect(func(): _sfx.play("ui_click"))
		_connect_clicks(c)


func _select(id: String) -> void:
	Game.selected_class = id
	var def := ShipDefs.get_def(id)
	if _ship_buttons.has(id):
		_ship_buttons[id].set_pressed_no_signal(true)
	var info: Dictionary = ShipDefs.FACTION_INFO[def.faction]
	_faction_label.text = String(info.name).to_upper()
	_faction_label.add_theme_color_override("font_color", info.hud_color)
	_class_title.text = String(def.class_name).to_upper()
	_show_ship(def)

	var keel := 0
	var turret := 0
	for r in def.railguns:
		if r.kind == "keel":
			keel += 1
		else:
			turret += 1
	var rail_txt := []
	if keel > 0:
		rail_txt.append("%d keel" % keel)
	if turret > 0:
		rail_txt.append("%d turret" % turret)
	var hc: String = (info.hud_color as Color).to_html(false)
	var t := ""
	t += "[color=#8c96a0]EXAMPLES[/color]\n%s\n\n" % ", ".join(PackedStringArray(def.names))
	t += "%s\n\n" % def.description
	t += "[color=#%s]%s[/color]\n\n" % [hc, ShipDefs.ROLE_HINT.get(def.role, "")]
	t += "[color=#8c96a0]SPECIFICATIONS[/color]\n"
	t += "[table=2]"
	for row in [
		["Length", "%d m" % int(def.length)],
		["Mass", "%s t" % _thousands(int(def.get("mass_t", 0)))],
		["Max acceleration", "%.0f g" % def.max_g],
		["Armor", "%d mm" % int(def.armor)],
		["Structure", _thousands(int(def.structure))],
		["Key crew", "%d" % def.crew.size()],
		["Railguns", "%d (%s)" % [def.railguns.size(), ", ".join(PackedStringArray(rail_txt))] if def.railguns.size() > 0 else "none"],
		["PDCs", "%d" % def.pdcs.size()],
		["ECM suite", "%d%%" % roundi(100.0 * def.get("ecm", 0.5))],
		["Torpedo tubes", "%d  ·  %d torpedoes" % [def.tubes.size(), def.torpedoes]],
	]:
		t += "[cell][color=#aab4be]%s[/color]   [/cell][cell][b]%s[/b][/cell]" % row
	t += "[/table]"
	_details.text = t


func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
