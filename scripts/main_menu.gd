extends Control
## Main menu: Expanse CIC Ship Selection & Briefing Terminal with a live 3D
## orbital preview above Earth, dynamic MCRN K-19 / UNN SolCom faction theming,
## vessel capability telemetry, controls reference, settings and launch.

const SUN_DIR := Vector3(0.30, 0.62, -0.82)
const CUTAWAY := preload("res://scripts/ship_cutaway.gd")

var _ship_root: Node3D
var _preview_vp: SubViewport
var _sun: DirectionalLight3D
var _cutaway := false
var _slice_job: HullFracture
var _slice_mesh: MeshInstance3D
var _suits: Array[CrewRig] = []
var _crew_clock := 0.0
var _inspect_zoom := 1.0
var _pan := Vector2.ZERO
var _inspect_button: Button
var _cam: Camera3D
var _orbit: float = 0.0
var _elevation := 0.45
var _exterior_zoom := 1.0
var _manual_orbit := false
var _inspect_hover := false
var _cam_dist: float = 100.0
var _cam_target: Vector3 = Vector3.ZERO
var _faction: String = "MCRN"
var _applied_theme_faction: String = ""
var _pal: Dictionary = {}
var _cur_def: Dictionary = {}
var _ready_done: bool = false
var _last_hud_az: int = -1
var _last_hud_el: int = -999
var _warmup: Warmup = null

var _backdrop_hud: Control
var _left_panel: PanelContainer
var _right_panel: PanelContainer
var _modal_scrim: Control
var _controls_panel: PanelContainer
var _settings_panel: PanelContainer
var _keycap_nodes: Array[Control] = []

var _eyebrow_label: Label
var _title_label: Label
var _sub_label: Label
var _blurb_label: Label
var _last_res_label: Label
var _size_label: Label
var _launch_btn: Button
var _tut_btn: Button
var _tut_title_lbl: Label
var _tut_sub_lbl: Label
var _observe_btn: Button
var _separators: Array[ColorRect] = []
var _modal_titles: Array[Label] = []

var _faction_label: Label
var _role_badge_panel: PanelContainer
var _role_badge_label: Label
var _class_title: Label
var _hulls_label: Label
var _bars_canvas: Control
var _doctrine_panel: PanelContainer
var _doctrine_label: Label
var _details: RichTextLabel

var _ship_buttons: Dictionary = {}     # id -> Button
var _ship_chevrons: Dictionary = {}    # id -> Label
var _ship_role_tags: Dictionary = {}   # id -> PanelContainer
var _ship_scroll: ScrollContainer
var _fleet_buttons: Array[Button] = []
var _enemy_buttons: Dictionary = {}    # faction -> Button
var _enemy_label: Label
var _shot_timer: float = -1.0
var _sfx: Sfx


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.hide_loading_curtain()
	_pal = CicTheme.palette_for(_faction)
	_sfx = Sfx.new()
	add_child(_sfx)
	_build_preview()
	_build_ui()
	_connect_clicks(self)
	var ids: Array = ShipDefs.all_ids()
	if not ids.has(Game.selected_class):
		Game.selected_class = String(ids[0])
	_select(Game.selected_class)
	_ready_done = true
	if Game.autotest_restart_pending:
		Game.autotest_restart_pending = false
		Game.call_deferred("start_battle")
		return
	if Net.cli_menu_shot:
		get_tree().call_deferred("change_scene_to_file", Net.MP_LOBBY_SCENE)
		return
	if Game.autotest_menu_shot:
		_shot_timer = 2.5
		if Game.autotest_shot_views.has("cutaway"):
			_toggle_cutaway()
		_controls_panel.visible = Game.autotest_shot_views.has("controls")
		_settings_panel.visible = Game.autotest_shot_views.has("settings")
		_sync_modal_scrim()
	elif not Game.autotest:
		_warmup = Warmup.new()


func _exit_tree() -> void:
	if _warmup != null:
		_warmup.cleanup()
		_warmup = null


func _toggle_cutaway() -> void:
	_cutaway = not _cutaway
	_show_ship(_cur_def)
	_backdrop_hud.queue_redraw()


func _input(ev: InputEvent) -> void:
	if not _ready_done or _modal_scrim.visible:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_C:
		_toggle_cutaway()
		get_viewport().set_input_as_handled()
		return
	if not ev is InputEventMouse:
		return
	if _cutaway:
		_inspect_hover = true
		_backdrop_hud.queue_redraw()
	if ev.position.x <= _left_panel.get_rect().end.x or ev.position.x >= _right_panel.position.x:
		return
	var m_per_px := _cam.size / size.y
	if ev is InputEventMouseMotion and ev.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if _cutaway:
			_pan += ev.relative * m_per_px
		else:
			_manual_orbit = true
			_orbit -= ev.relative.x * 0.007
			_elevation = clampf(_elevation + ev.relative.y * 0.007, -1.49, 1.49)
	elif ev is InputEventMouseButton and ev.pressed:
		if ev.button_index == MOUSE_BUTTON_LEFT and ev.double_click:
			_inspect_zoom = 1.0
			_pan = Vector2.ZERO
			_exterior_zoom = 1.0
			_manual_orbit = false
		elif ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var factor := 1.23 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.23
			if _cutaway:
				var old := _inspect_zoom
				_inspect_zoom = clampf(old * factor, 1.0, maxf(6.0, _cur_def.length / 6.0))
				_pan += (ev.position - size * 0.5) * m_per_px * (old / _inspect_zoom - 1.0)
			else:
				_exterior_zoom = clampf(_exterior_zoom * factor, 1.0, 3.5)
				_manual_orbit = true
		_backdrop_hud.queue_redraw()
	if _cutaway:
		_pan = _pan.clamp(Vector2(-0.55, -0.3) * float(_cur_def.length), Vector2(0.55, 0.3) * float(_cur_def.length))


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("pause") and (_controls_panel.visible or _settings_panel.visible):
		_close_overlays()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _warmup != null:
		if _warmup.step_menu(self, [Game.selected_class]):
			_warmup = null
	var modal_up := _modal_scrim != null and _modal_scrim.visible
	if _slice_job != null and _slice_job.run(8500):
		var mesh := ArrayMesh.new()
		var mask: int = (1 << _slice_job.result.skin.size()) - 1
		var geo := ShipBuilder.get_geometry(_cur_def)
		ShipBuilder._set_surfaces(mesh, _cur_def.livery, ShipBuilder._merged(geo.sec_surf, _cur_def.livery, mask, _slice_job.result))
		_slice_mesh.mesh = mesh
		for i in _cur_def.crew.size():
			var suit := CrewRig.new(_cur_def.crew[i].role, i, _cur_def.faction)
			_slice_mesh.add_child(suit)
			_suits.append(suit)
		_slice_job = null
		_backdrop_hud.queue_redraw()
	if _cutaway:
		_crew_clock += delta
		for i in _suits.size():
			var cd: Dictionary = _cur_def.crew[i]
			var p: Vector3 = cd.pos
			_suits[i].aboard(p, p, "station", true, 0.0, _crew_clock, delta, true)
		var width := maxf(260.0, _right_panel.position.x - _left_panel.get_rect().end.x - 40.0)
		var span := float(_cur_def.length) * 1.16 * size.y / width / _inspect_zoom
		var target := Vector3(0, _pan.y, _pan.x)
		_cam.set_orthogonal(span, 0.1, _cam_dist * 3.0)
		_cam.position = target + Vector3(1, 0.09, 0.11) * _cam_dist
		_cam.look_at(target, Vector3.UP)
	elif not modal_up:
		if not _manual_orbit:
			_orbit += delta * 0.12
			_elevation = 0.45 + sin(_orbit * 0.7) * 0.08
		if _cam:
			var dir := Vector3(sin(_orbit + 0.9) * cos(_elevation), sin(_elevation), cos(_orbit + 0.9) * cos(_elevation))
			_cam.position = _cam_target + dir * (_cam_dist / _exterior_zoom)
			_cam.look_at(_cam_target, Vector3.UP)
		if _backdrop_hud:
			var az_deg: int = int(fposmod(rad_to_deg(_orbit + 0.9), 360.0))
			var el_deg: int = roundi(rad_to_deg(_elevation))
			if az_deg != _last_hud_az or el_deg != _last_hud_el:
				_last_hud_az = az_deg
				_last_hud_el = el_deg
				_backdrop_hud.queue_redraw()
	if _shot_timer > 0.0 and _slice_job == null:
		_shot_timer -= delta
		if _shot_timer <= 0.0:
			Game.save_screenshot("menu_" + Game.selected_class)
			get_tree().quit()


# --- 3D preview ---------------------------------------------------------------

func _build_preview() -> void:
	var is_web := OS.has_feature("web")
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(svc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X if is_web else Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(vp)
	_preview_vp = vp

	# On WebGL2, bake the Earth disc once so the menu stays locked at 60 FPS;
	# on desktop the narrow FOV resolves full procedural detail in real time.
	var sky: Sky = SpaceSky.create(vp, SUN_DIR, Vector3(0.15, -1.0, 0.25), 1.12, is_web, is_web)
	sky.radiance_size = Sky.RADIANCE_SIZE_64 if is_web else Sky.RADIANCE_SIZE_128
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	SpaceSky.apply_lighting(env)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	_sun = DirectionalLight3D.new()
	var sun := _sun
	sun.light_energy = 2.65
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	vp.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -SUN_DIR.normalized(), Vector3.UP)

	# Earthshine fill from below.
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.48
	fill.light_color = Color(0.48, 0.68, 0.97)
	vp.add_child(fill)
	fill.look_at_from_position(Vector3.ZERO, Vector3(0.1, 1.0, 0.1), Vector3.FORWARD)

	_ship_root = Node3D.new()
	vp.add_child(_ship_root)
	_cam = Camera3D.new()
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_cam.fov = 38.0
	_cam.near = 0.5
	_cam.far = 20000.0
	vp.add_child(_cam)


func _show_ship(def: Dictionary) -> void:
	_suits.clear()
	for c in _ship_root.get_children():
		c.queue_free()
	var ship := Node3D.new()
	_ship_root.add_child(ship)
	var geo: Dictionary = ShipBuilder.get_geometry(def)
	var mi := MeshInstance3D.new()
	mi.mesh = geo["mesh"]
	ship.add_child(mi)
	_slice_job = null
	var env := _preview_vp.find_world_3d().environment
	env.background_mode = Environment.BG_COLOR if _cutaway else Environment.BG_SKY
	env.background_color = Color(0.012, 0.02, 0.033)
	_sun.light_energy = 0.94 if _cutaway else 2.65
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_cam_dist = maxf(float(geo.radius) * 4.6, 40.0)
	_sun.directional_shadow_max_distance = _cam_dist + float(geo.radius) * 1.3
	_cam.far = _cam_dist * 20.0
	_cam.near = 0.5
	_cam.v_offset = 0.0
	_inspect_button.text = "[C]   EXTERIOR" if _cutaway else "[C]   CUTAWAY"
	if _cutaway:
		_slice_job = CUTAWAY.new(def, geo)
		_slice_mesh = mi
		_inspect_zoom = 1.0
		_inspect_hover = false
		_pan = Vector2.ZERO
		var key := DirectionalLight3D.new()
		key.light_color = Color(0.85, 0.92, 1.0)
		key.light_energy = 1.65
		key.basis = Basis.looking_at(Vector3(-1, -0.15, 0.2), Vector3.UP)
		ship.add_child(key)
		_preview_vp.find_world_3d().environment.ssao_radius = 0.85
		return
	for p in def["pdcs"]:
		ship.add_child(TurretRig.new("pdc", String(def["faction"]), p["pos"], p["normal"], float(p["scale"])).yaw)
	for r in def["railguns"]:
		if String(r["kind"]) == "turret":
			ship.add_child(TurretRig.new("rail", String(def["faction"]), r["pos"], r["normal"], float(r["scale"])).yaw)
	# Idle drive glow at the nozzles.
	for d in def["drives"]:
		var s := Sprite3D.new()
		s.texture = ShipBuilder.glow_texture()
		s.material_override = ShipBuilder.glow_sprite_material(Color(0.50, 0.78, 1.0), 1.7)
		s.pixel_size = float(d["radius"]) * 3.6 / 128.0
		s.position = d["pos"] + Vector3.FORWARD * float(d["radius"]) * 0.32
		var light := OmniLight3D.new()
		light.position = s.position
		light.light_color = Color(0.38, 0.68, 1.0)
		light.omni_range = float(d["radius"]) * 2.4
		light.light_energy = float(d["radius"]) * float(d["radius"]) * 1.6
		ship.add_child(light)
		ship.add_child(s)
	var radius: float = float(geo["radius"])
	_cam_target = Vector3.ZERO
	_cam.v_offset = radius * 0.055
	_preview_vp.find_world_3d().environment.ssao_radius = clampf(radius * 0.048, 0.6, 6.0)


# --- UI Construction ----------------------------------------------------------

func _label(text: String, size := 14, color := Color(0.92, 0.94, 0.96)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _separator() -> ColorRect:
	var r := ColorRect.new()
	r.color = _pal["border"]
	r.custom_minimum_size = Vector2(0, 1)
	_separators.append(r)
	return r


func _attach_frame(pc: PanelContainer, draw_fn: Callable) -> void:
	pc.draw.connect(draw_fn.bind(pc))


func _build_ui() -> void:
	# Diegetic top bar, optical reticle framing & bottom-center vessel placard.
	_backdrop_hud = Control.new()
	_backdrop_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop_hud.draw.connect(_draw_backdrop_hud)
	add_child(_backdrop_hud)
	_inspect_button = Button.new()
	_inspect_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_inspect_button.offset_left = -82
	_inspect_button.offset_right = 82
	_inspect_button.offset_top = 62
	_inspect_button.offset_bottom = 94
	_inspect_button.add_theme_font_size_override("font_size", 13)
	_inspect_button.focus_mode = Control.FOCUS_NONE
	add_child(_inspect_button)
	_inspect_button.pressed.connect(_toggle_cutaway)

	# --- Left column: CIC Fleet Command Terminal ---
	_left_panel = PanelContainer.new()
	_left_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_left_panel.offset_left = 20
	_left_panel.offset_top = 50
	_left_panel.offset_bottom = -20
	_left_panel.offset_right = 20 + 432
	add_child(_left_panel)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 7)
	_left_panel.add_child(lv)

	_eyebrow_label = _label("PRE-ENGAGEMENT TERMINAL // SOL-03", 11, _pal["accent"])
	lv.add_child(_eyebrow_label)
	_title_label = _label("FLIP & BURN", 38, _pal["text"])
	lv.add_child(_title_label)
	_sub_label = _label("BATTLE ABOVE EARTH  ·  NEWTONIAN FLEET COMBAT", 12, _pal["text_dim"])
	lv.add_child(_sub_label)
	lv.add_child(_separator())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_ship_scroll = scroll
	scroll.resized.connect(_reveal_ship, CONNECT_DEFERRED)
	lv.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 5)
	scroll.add_child(list)

	var group := ButtonGroup.new()
	for fac in ShipDefs.FACTION_ORDER:
		var fpal: Dictionary = CicTheme.palette_for(fac)
		var info: Dictionary = ShipDefs.FACTION_INFO[fac]
		var fac_accent: Color = fpal["accent"]
		var count: int = 0
		for cid in ShipDefs.all_ids():
			if String(ShipDefs.get_def(cid)["faction"]) == fac:
				count += 1
		var hdr := HBoxContainer.new()
		hdr.add_theme_constant_override("separation", 6)
		var bar := ColorRect.new()
		bar.color = fac_accent
		bar.custom_minimum_size = Vector2(3, 14)
		hdr.add_child(bar)
		var head: Label = _label(String(info["name"]).to_upper(), 11, fpal["accent_hi"])
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hdr.add_child(head)
		var cnt: Label = _label("%02d" % count, 10, fpal["text_dim"])
		hdr.add_child(cnt)
		var hm := MarginContainer.new()
		hm.add_theme_constant_override("margin_top", 6)
		hm.add_theme_constant_override("margin_bottom", 2)
		hm.add_child(hdr)
		list.add_child(hm)
		for id in ShipDefs.all_ids():
			var def: Dictionary = ShipDefs.get_def(id)
			if String(def["faction"]) != fac:
				continue
			list.add_child(_ship_button(def, group, fpal))

	lv.add_child(_separator())
	_blurb_label = _label("The MCRN fleet is making a run on Earth. The UNN home fleet moves to intercept in high orbit.", 12, _pal["text_dim"])
	_blurb_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(_blurb_label)
	if not Game.last_result.is_empty():
		_last_res_label = _label("LAST AAR — %s: %s" % [Game.last_result.get("title", ""), Game.last_result.get("summary", "")], 11, _pal["accent_hi"])
		_last_res_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lv.add_child(_last_res_label)

	var opp_row := HBoxContainer.new()
	opp_row.add_theme_constant_override("separation", 4)
	_enemy_label = _label("VS", 12, _pal["text_dim"])
	_enemy_label.custom_minimum_size = Vector2(58, 0)
	opp_row.add_child(_enemy_label)
	var opp_group := ButtonGroup.new()
	var short_lbl := {"MCRN": "MCRN", "UNN": "UNN", "LACONIA": "LAC", "JOVIAN": "JOV", "CHORUS": "CHR"}
	for ef in ShipDefs.FACTION_ORDER:
		var eb := Button.new()
		eb.text = short_lbl[ef]
		eb.tooltip_text = "Fight against the " + String(ShipDefs.FACTION_INFO[ef]["name"])
		eb.toggle_mode = true
		eb.button_group = opp_group
		eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eb.custom_minimum_size = Vector2(0, 32)
		eb.add_theme_font_size_override("font_size", 11)
		var ef_id: String = ef
		eb.pressed.connect(func():
			Game.enemy_faction = ef_id
			if _ready_done:
				_sfx.play("ui_toggle")
			_refresh_matchup_blurb())
		opp_row.add_child(eb)
		_enemy_buttons[ef] = eb
	lv.add_child(opp_row)

	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 6)
	_size_label = _label("FLEETS", 12, _pal["text_dim"])
	_size_label.custom_minimum_size = Vector2(58, 0)
	size_row.add_child(_size_label)
	var size_group := ButtonGroup.new()
	for n in [1, 2, 3]:
		var sb := Button.new()
		sb.text = "%d SHIPS" % (n * 10)
		sb.toggle_mode = true
		sb.button_group = size_group
		sb.button_pressed = Game.squadrons == n
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.custom_minimum_size = Vector2(0, 36)
		sb.add_theme_font_size_override("font_size", 13)
		var sq_n: int = n
		sb.pressed.connect(func():
			Game.squadrons = sq_n
			if _ready_done:
				_sfx.play("ui_toggle")
			if _backdrop_hud:
				_backdrop_hud.queue_redraw())
		size_row.add_child(sb)
		_fleet_buttons.append(sb)
	lv.add_child(size_row)

	_launch_btn = Button.new()
	_launch_btn.text = ">  LAUNCH SORTIE"
	_launch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_launch_btn.custom_minimum_size = Vector2(0, 52)
	_launch_btn.add_theme_font_size_override("font_size", 19)
	_launch_btn.pressed.connect(func():
		_sfx.play("ui_lock")
		Game.tutorial = false
		Game.observer = false
		Game.observer_wide = false
		Game.forced_factions = []
		Game.start_battle())
	lv.add_child(_launch_btn)

	# Dedicated high-visibility Interactive CIC Tutorial entry card
	_tut_btn = Button.new()
	_tut_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tut_btn.custom_minimum_size = Vector2(0, 56)
	_tut_btn.tooltip_text = "Guided 12-lesson flight & weapons walkthrough — watch Demo AI or take control anytime with F2"
	_tut_btn.pressed.connect(func():
		_sfx.play("ui_lock")
		Game.tutorial = true
		Game.observer = false
		Game.selected_class = "corvette"
		Game.squadrons = 1
		Game.start_battle())
	var tm := MarginContainer.new()
	tm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tm.add_theme_constant_override("margin_left", 14)
	tm.add_theme_constant_override("margin_right", 12)
	tm.add_theme_constant_override("margin_top", 7)
	tm.add_theme_constant_override("margin_bottom", 6)
	tm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tut_btn.add_child(tm)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 2)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tm.add_child(tv)
	_tut_title_lbl = _label(">  INTERACTIVE CIC TUTORIAL  ·  12 LESSONS", 14, _pal["cyan"].lightened(0.18))
	_tut_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(_tut_title_lbl)
	_tut_sub_lbl = _label("Watch Demo AI fly every mechanic — or take control anytime", 11, Color(0.84, 0.92, 0.98, 0.92))
	_tut_sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(_tut_sub_lbl)
	lv.add_child(_tut_btn)

	var coal_btn := Button.new()
	coal_btn.text = "*  200-SHIP COALITION WAR  ·  OUTER vs SOL"
	coal_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coal_btn.custom_minimum_size = Vector2(0, 40)
	coal_btn.add_theme_font_size_override("font_size", 13)
	coal_btn.tooltip_text = "Launch a 200-ship mega-battle: 100 Outer Coalition (Laconia + Jovian + Chorus) vs 100 United Sol (MCRN + UNN) — pilot your selected ship!"
	coal_btn.pressed.connect(func():
		_sfx.play("ui_lock")
		Game.tutorial = false
		Game.observer = false
		Game.observer_wide = false
		Game.forced_factions = [ShipDefs.FACTION_OUTER, ShipDefs.FACTION_SOL]
		Game.squadrons = 20
		Game.start_battle())
	lv.add_child(coal_btn)

	var mp_btn := Button.new()
	mp_btn.text = ">  MULTIPLAYER  ·  75v50 FLEET & SKIRMISH"
	mp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_btn.custom_minimum_size = Vector2(0, 44)
	mp_btn.add_theme_font_size_override("font_size", 14)
	mp_btn.tooltip_text = "Host or join cross-play multiplayer (Browser + Desktop): 75v50 Squadrons & Reserves or Player-Only Point-Buy First-to-X"
	mp_btn.pressed.connect(func():
		_sfx.play("ui_lock")
		get_tree().change_scene_to_file(Net.MP_LOBBY_SCENE))
	lv.add_child(mp_btn)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	lv.add_child(row)
	_observe_btn = Button.new()
	_observe_btn.text = "OBSERVE"
	_observe_btn.tooltip_text = "Watch an all-AI battle; the camera follows the heaviest fighting"
	_observe_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_observe_btn.custom_minimum_size = Vector2(0, 38)
	_observe_btn.add_theme_font_size_override("font_size", 13)
	_observe_btn.pressed.connect(func():
		_sfx.play("ui_toggle")
		Game.tutorial = false
		Game.observer = true
		Game.observer_wide = false
		Game.forced_factions = []
		Game.start_battle())
	row.add_child(_observe_btn)
	var ctl := Button.new()
	ctl.text = "CONTROLS"
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctl.custom_minimum_size = Vector2(0, 38)
	ctl.add_theme_font_size_override("font_size", 13)
	ctl.pressed.connect(func():
		_sfx.play("ui_toggle")
		_toggle_overlay(_controls_panel))
	row.add_child(ctl)
	var st := Button.new()
	st.text = "SETTINGS"
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st.custom_minimum_size = Vector2(0, 38)
	st.add_theme_font_size_override("font_size", 13)
	st.pressed.connect(func():
		_sfx.play("ui_toggle")
		_toggle_overlay(_settings_panel))
	row.add_child(st)
	if not OS.has_feature("web"):
		var quit := Button.new()
		quit.text = "QUIT"
		quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		quit.custom_minimum_size = Vector2(0, 38)
		quit.add_theme_font_size_override("font_size", 13)
		quit.pressed.connect(func(): get_tree().quit())
		row.add_child(quit)

	_attach_frame(_left_panel, _draw_left_frame)

	# --- Right column: Tactical Vessel Dossier & Capability Telemetry ---
	_right_panel = PanelContainer.new()
	_right_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_right_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_right_panel.offset_right = -20
	_right_panel.offset_left = -20 - 444
	_right_panel.offset_top = 50
	add_child(_right_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 7)
	_right_panel.add_child(rv)

	var top_meta := HBoxContainer.new()
	top_meta.add_theme_constant_override("separation", 8)
	_faction_label = _label("", 12, _pal["accent"])
	_faction_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_meta.add_child(_faction_label)
	_role_badge_panel = PanelContainer.new()
	_role_badge_label = _label("", 11, Color.WHITE)
	_role_badge_panel.add_child(_role_badge_label)
	top_meta.add_child(_role_badge_panel)
	rv.add_child(top_meta)

	_class_title = _label("", 26, _pal["text"])
	_class_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_class_title)

	_hulls_label = _label("", 12, _pal["text_dim"])
	_hulls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_hulls_label)
	rv.add_child(_separator())

	# Segmented capability gauges (Accel, Armor, PDC, ECM)
	_bars_canvas = Control.new()
	_bars_canvas.custom_minimum_size = Vector2(0, 114)
	_bars_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars_canvas.draw.connect(_draw_capability_bars)
	rv.add_child(_bars_canvas)
	rv.add_child(_separator())

	# Tactical doctrine callout
	_doctrine_panel = PanelContainer.new()
	_doctrine_label = _label("", 13, _pal["accent_hi"])
	_doctrine_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_doctrine_panel.add_child(_doctrine_label)
	rv.add_child(_doctrine_panel)

	_details = RichTextLabel.new()
	_details.bbcode_enabled = true
	_details.fit_content = true
	_details.scroll_active = false
	_details.add_theme_font_size_override("normal_font_size", 14)
	_details.add_theme_font_size_override("bold_font_size", 14)
	rv.add_child(_details)

	_attach_frame(_right_panel, _draw_right_frame)

	# --- Modal Backdrop Scrim (prevents Vessel Dossier / Roster bleed-through) ---
	_modal_scrim = Control.new()
	_modal_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_scrim.visible = false
	_modal_scrim.draw.connect(_draw_modal_scrim)
	_modal_scrim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			_sfx.play("ui_toggle")
			_close_overlays())
	add_child(_modal_scrim)

	# --- Controls and Settings Modals ---
	var cv: VBoxContainer = _overlay("FLIGHT & FIRE CONTROL REFERENCE", "CIC KEYBOARD MATRIX")
	_controls_panel = cv.get_parent() as PanelContainer
	_attach_frame(_controls_panel, _draw_controls_frame)
	_populate_controls(cv)
	_overlay_close(cv)

	var sv: VBoxContainer = _overlay("SYSTEM CONFIGURATION", "LIVE TERMINAL PARAMS")
	_settings_panel = sv.get_parent() as PanelContainer
	_attach_frame(_settings_panel, _draw_settings_frame)
	sv.add_child(SettingsPanel.new())
	_overlay_close(sv)


func _make_keycap_control(key_text: String) -> Control:
	var font: Font = ThemeDB.fallback_font
	var fsize: int = 12
	var tw: float = font.get_string_size(key_text.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var kw: float = maxf(tw + 14.0, float(fsize) + 9.0)
	var kh: float = float(fsize) + 9.0
	var c := Control.new()
	c.custom_minimum_size = Vector2(maxf(kw, 174.0), kh + 3.0)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func():
		CicTheme.draw_keycap(c, font, Vector2(0.0, 1.0), key_text, false, _pal, fsize))
	_keycap_nodes.append(c)
	return c


func _populate_controls(cv: VBoxContainer) -> void:
	# Arrange Essentials (Flight + Weapons) on the left and Advanced + Views on the right
	# so newcomers can scan core controls immediately without orphan wraps on 1600x900.
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 28)
	cv.add_child(cols)
	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 10)
	cols.add_child(left_col)
	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 10)
	cols.add_child(right_col)

	var sections: Array = ControlsRef.SECTIONS
	for si in sections.size():
		var sec: Array = sections[si]
		var target_col: VBoxContainer = left_col if si < 2 else right_col
		var sh: Label = _label(String(sec[0]), 13, _pal["accent_hi"])
		_modal_titles.append(sh)
		target_col.add_child(sh)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 14)
		grid.add_theme_constant_override("v_separation", 7)
		target_col.add_child(grid)
		var rows: Array = sec[1]
		for r in rows:
			grid.add_child(_make_keycap_control(String(r[0])))
			var d_lbl: Label = _label(String(r[1]), 13, _pal["text"])
			d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			d_lbl.custom_minimum_size = Vector2(432, 0)
			d_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			grid.add_child(d_lbl)


func _overlay(title: String, _sub: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.visible = false
	add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	var tl: Label = _label(title, 18, _pal["accent_hi"])
	_modal_titles.append(tl)
	v.add_child(tl)
	v.add_child(_separator())
	pc.resized.connect(func():
		pc.offset_left = -pc.size.x * 0.5
		pc.offset_right = pc.size.x * 0.5
		pc.offset_top = -pc.size.y * 0.5
		pc.offset_bottom = pc.size.y * 0.5)
	return v


func _overlay_close(v: VBoxContainer) -> void:
	var close := Button.new()
	close.text = "CLOSE TERMINAL  [ESC]"
	close.custom_minimum_size = Vector2(0, 42)
	close.add_theme_font_size_override("font_size", 14)
	close.pressed.connect(func():
		_sfx.play("ui_toggle")
		_close_overlays())
	v.add_child(close)


func _close_overlays() -> void:
	_controls_panel.visible = false
	_settings_panel.visible = false
	_sync_modal_scrim()


func _sync_modal_scrim() -> void:
	var any_modal := _controls_panel.visible or _settings_panel.visible
	if _modal_scrim:
		_modal_scrim.visible = any_modal
		if any_modal:
			_modal_scrim.queue_redraw()
	if _preview_vp != null:
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED if any_modal else SubViewport.UPDATE_ALWAYS


func _toggle_overlay(panel: Control) -> void:
	var show_it: bool = not panel.visible
	_controls_panel.visible = false
	_settings_panel.visible = false
	panel.visible = show_it
	_sync_modal_scrim()


func _ship_button(def: Dictionary, group: ButtonGroup, fpal: Dictionary) -> Button:
	var fcol: Color = fpal["accent"]
	var fhi: Color = fpal["accent_hi"]
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.custom_minimum_size = Vector2(0, 58)

	var norm: StyleBoxFlat = CicTheme.make_button_style(fpal, "normal")
	norm.bg_color = Color(fpal["bg_elev"].r, fpal["bg_elev"].g, fpal["bg_elev"].b, 0.78)
	norm.border_color = Color(fcol.r, fcol.g, fcol.b, 0.36)
	norm.border_width_left = 3
	norm.set_content_margin_all(6)

	var hov: StyleBoxFlat = CicTheme.make_button_style(fpal, "hover")
	hov.border_width_left = 4
	hov.set_content_margin_all(6)

	var sel: StyleBoxFlat = CicTheme.make_button_style(fpal, "pressed")
	sel.bg_color = Color(fcol.r * 0.24, fcol.g * 0.24, fcol.b * 0.24, 0.94)
	sel.border_color = fhi
	sel.border_width_left = 5
	sel.set_content_margin_all(6)

	b.add_theme_stylebox_override("normal", norm)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", sel)
	b.add_theme_stylebox_override("hover_pressed", sel)

	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.add_theme_constant_override("margin_left", 11)
	m.add_theme_constant_override("margin_top", 5)
	m.add_theme_constant_override("margin_right", 9)
	m.add_theme_constant_override("margin_bottom", 4)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(m)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(v)

	var top_r := HBoxContainer.new()
	top_r.add_theme_constant_override("separation", 6)
	top_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top_r)

	var chev: Label = _label(">", 13, fhi)
	chev.visible = false
	chev.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_r.add_child(chev)
	_ship_chevrons[String(def["id"])] = chev

	var n_lbl: Label = _label(String(def["class_name"]).to_upper(), 14, fpal["text"])
	n_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_r.add_child(n_lbl)

	var role_pc := PanelContainer.new()
	role_pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	role_pc.add_theme_stylebox_override("panel", CicTheme.make_tag_style(fpal, fcol))
	var role_lbl: Label = _label(String(ShipDefs.ROLE_LABEL.get(def["role"], def["role"])), 10, fhi)
	role_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	role_pc.add_child(role_lbl)
	top_r.add_child(role_pc)
	_ship_role_tags[String(def["id"])] = role_pc

	var rails: int = (def["railguns"] as Array).size()
	var pdcs: int = (def["pdcs"] as Array).size()
	var torps: int = int(def["torpedoes"])
	var arm_str: String = ("%d RAIL  ·  " % rails) if rails > 0 else ""
	var stats_txt: String = "%d m  ·  %.0f g  ·  %s%d PDC  ·  %d TORP" % [int(def["length"]), float(def["max_g"]), arm_str, pdcs, torps]
	var r_lbl: Label = _label(stats_txt, 12, fpal["text_dim"])
	r_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(r_lbl)

	var ship_id: String = String(def["id"])
	b.pressed.connect(func():
		if _ready_done:
			_sfx.play("ui_toggle")
		_select(ship_id))
	_ship_buttons[ship_id] = b
	return b


func _connect_clicks(n: Node) -> void:
	for c in n.get_children():
		if c is BaseButton and not _ship_buttons.values().has(c) and not _fleet_buttons.has(c) and c != _launch_btn and c != _tut_btn and c != _observe_btn:
			(c as BaseButton).pressed.connect(func(): _sfx.play("ui_click"))
		_connect_clicks(c)


# --- Live Dynamic Faction Theming & Selection ---------------------------------

func _apply_faction_theme(faction: String) -> void:
	var norm: String = CicTheme.normalize_faction(faction)
	if norm == _applied_theme_faction:
		return
	_applied_theme_faction = norm
	_faction = norm
	_pal = CicTheme.palette_for(_faction)
	theme = CicTheme.make_ui_theme(_faction)

	var accent: Color = _pal["accent"]
	var accent_hi: Color = _pal["accent_hi"]
	var border: Color = _pal["border"]
	var text_col: Color = _pal["text"]
	var text_dim: Color = _pal["text_dim"]

	# Left & Right main CIC console panels (extra top margin for 20px CIC header strip)
	var lp_sb: StyleBoxFlat = CicTheme.make_panel_style(_pal, false, false, 16)
	lp_sb.content_margin_top = 34.0
	_left_panel.add_theme_stylebox_override("panel", lp_sb)

	var rp_sb: StyleBoxFlat = CicTheme.make_panel_style(_pal, false, false, 16)
	rp_sb.content_margin_top = 34.0
	_right_panel.add_theme_stylebox_override("panel", rp_sb)

	# Modal overlays
	var mp_sb: StyleBoxFlat = CicTheme.make_panel_style(_pal, true, true, 22)
	mp_sb.content_margin_top = 38.0
	_controls_panel.add_theme_stylebox_override("panel", mp_sb)
	_settings_panel.add_theme_stylebox_override("panel", mp_sb.duplicate() as StyleBoxFlat)

	# Hero Launch button in active faction accent
	_launch_btn.add_theme_stylebox_override("normal", CicTheme.make_accent_button_style(_pal, "normal"))
	_launch_btn.add_theme_stylebox_override("hover", CicTheme.make_accent_button_style(_pal, "hover"))
	_launch_btn.add_theme_stylebox_override("pressed", CicTheme.make_accent_button_style(_pal, "pressed"))
	_launch_btn.add_theme_color_override("font_color", Color.WHITE)
	_launch_btn.add_theme_color_override("font_hover_color", Color.WHITE)

	# Interactive CIC Tutorial banner button in distinct glacial cyan accent
	if _tut_btn != null:
		_tut_btn.add_theme_stylebox_override("normal", CicTheme.make_tutorial_button_style(_pal, "normal"))
		_tut_btn.add_theme_stylebox_override("hover", CicTheme.make_tutorial_button_style(_pal, "hover"))
		_tut_btn.add_theme_stylebox_override("pressed", CicTheme.make_tutorial_button_style(_pal, "pressed"))
		_tut_title_lbl.add_theme_color_override("font_color", (_pal["cyan"] as Color).lightened(0.20))
		_tut_sub_lbl.add_theme_color_override("font_color", Color(0.86, 0.93, 0.98, 0.92))

	# Doctrine callout box
	var doc_sb := StyleBoxFlat.new()
	doc_sb.bg_color = Color(accent.r * 0.14, accent.g * 0.14, accent.b * 0.14, 0.72)
	doc_sb.border_color = accent
	doc_sb.set_border_width_all(1)
	doc_sb.border_width_left = 3
	doc_sb.content_margin_left = 10.0
	doc_sb.content_margin_right = 10.0
	doc_sb.content_margin_top = 7.0
	doc_sb.content_margin_bottom = 7.0
	_doctrine_panel.add_theme_stylebox_override("panel", doc_sb)
	_doctrine_label.add_theme_color_override("font_color", accent_hi)

	# Dynamic typography & dividers
	_eyebrow_label.text = "TACTICAL COMMAND  ·  PRE-ENGAGEMENT"
	_eyebrow_label.add_theme_color_override("font_color", accent)
	_title_label.add_theme_color_override("font_color", text_col)
	_sub_label.add_theme_color_override("font_color", text_dim)
	_blurb_label.add_theme_color_override("font_color", text_dim)
	if _enemy_label:
		_enemy_label.add_theme_color_override("font_color", text_dim)
	_size_label.add_theme_color_override("font_color", text_dim)
	_class_title.add_theme_color_override("font_color", text_col)
	_hulls_label.add_theme_color_override("font_color", text_dim)
	_details.add_theme_color_override("default_color", text_col)
	if _last_res_label:
		_last_res_label.add_theme_color_override("font_color", accent_hi)

	for sep in _separators:
		sep.color = border
	for mt in _modal_titles:
		mt.add_theme_color_override("font_color", accent_hi)

	_inspect_button.add_theme_color_override("font_color", accent_hi)
	_inspect_button.add_theme_stylebox_override("normal", CicTheme.make_tag_style(_pal, accent))
	_left_panel.queue_redraw()
	_right_panel.queue_redraw()
	_controls_panel.queue_redraw()
	_settings_panel.queue_redraw()
	_bars_canvas.queue_redraw()
	_backdrop_hud.queue_redraw()
	if _modal_scrim:
		_modal_scrim.queue_redraw()
	for kc in _keycap_nodes:
		kc.queue_redraw()


func _reveal_ship() -> void:
	if _ship_scroll != null and _ship_buttons.has(Game.selected_class):
		_ship_scroll.ensure_control_visible(_ship_buttons[Game.selected_class])


func _select(id: String) -> void:
	_exterior_zoom = 1.0
	_manual_orbit = false
	Game.selected_class = id
	var def: Dictionary = ShipDefs.get_def(id)
	_cur_def = def
	if _ship_buttons.has(id):
		var sb: Button = _ship_buttons[id] as Button
		sb.set_pressed_no_signal(true)
		# A faction switch can change the height of the container. Wait
		# for layout and reveal only the most recent selection.
		if not get_tree().process_frame.is_connected(_reveal_ship):
			get_tree().process_frame.connect(_reveal_ship, CONNECT_ONE_SHOT)
	for cid in _ship_chevrons:
		(_ship_chevrons[cid] as Label).visible = (cid == id)

	var fac: String = String(def["faction"])
	_apply_faction_theme(fac)
	if Game.enemy_faction == "" or Game.enemy_faction == fac:
		Game.enemy_faction = Game.default_enemy_for(fac)
	if _enemy_buttons.has(Game.enemy_faction):
		(_enemy_buttons[Game.enemy_faction] as Button).set_pressed_no_signal(true)
	_refresh_matchup_blurb()

	var info: Dictionary = ShipDefs.FACTION_INFO[fac]
	var accent: Color = _pal["accent"]
	var accent_hi: Color = _pal["accent_hi"]
	var text_dim: Color = _pal["text_dim"]

	_faction_label.text = String(info["name"]).to_upper()
	_faction_label.add_theme_color_override("font_color", accent)
	var role_txt: String = String(ShipDefs.ROLE_LABEL.get(def["role"], def["role"]))
	_role_badge_label.text = role_txt
	_role_badge_label.add_theme_color_override("font_color", accent_hi)
	_role_badge_panel.add_theme_stylebox_override("panel", CicTheme.make_tag_style(_pal, accent))

	_class_title.text = String(def["class_name"]).to_upper()
	_hulls_label.text = "HULLS //  " + "  ·  ".join(PackedStringArray(def["names"]))
	_doctrine_label.text = ShipDefs.role_hint(def)
	_show_ship(def)

	var keel: int = 0
	var turret: int = 0
	for r in def["railguns"]:
		if String(r["kind"]) == "keel":
			keel += 1
		else:
			turret += 1
	var rail_txt: PackedStringArray = []
	if keel > 0:
		rail_txt.append("%d keel" % keel)
	if turret > 0:
		rail_txt.append("%d turret" % turret)
	if (def["railguns"] as Array).size() > 0:
		rail_txt.append("%d km" % roundi(float(def["railguns"][0]["range"]) / 1000.0))

	var dim_hex: String = text_dim.to_html(false)
	var hi_hex: String = accent_hi.to_html(false)
	var tech_note: String
	match _faction:
		"MCRN":
			tech_note = "K-19 Fire Control (+25% rail, +30% torp)"
		"UNN":
			tech_note = "SolCom FleetNet (heavy line armor & mass)"
		"LACONIA":
			tech_note = "Self-Healing Carbon-Silicate (+45% range, proto-link)"
		"JOVIAN":
			tech_note = "Foundry Grid (heavy slag plating, rapid coilguns)"
		"CHORUS":
			tech_note = "Aeon Swarm-Link (+55% torp reach, heavy ECM)"
		_:
			tech_note = "Fleet standard"

	var has_super := false
	for r in def["railguns"]:
		if bool(r.get("superweapon", false)):
			has_super = true
			break
	var rail_summary: String
	if has_super:
		var sup_km := roundi(float(def["railguns"][0]["range"]) / 1000.0)
		rail_summary = "MAGNETIC PROJECTOR + %d turret (%d km)" % [turret, sup_km]
	elif (def["railguns"] as Array).size() > 0:
		rail_summary = "%d (%s)" % [(def["railguns"] as Array).size(), ", ".join(rail_txt)]
	else:
		rail_summary = "None"

	var t: String = ""
	t += "%s\n\n" % String(def["description"])
	t += "[color=#%s]ORDNANCE & SPECIFICATIONS[/color]\n" % hi_hex
	t += "[table=2]"
	var rows: Array = [
		["Length", "%d m" % int(def["length"])],
		["Mass", "%s t" % _thousands(int(def.get("mass_t", 0)))],
		["Key crew", "%d stations" % (def["crew"] as Array).size()],
		["Railguns", rail_summary],
		["Torpedoes", "%d tubes  ·  %d birds" % [(def["tubes"] as Array).size(), int(def["torpedoes"])]],
		["Fleet tech", tech_note],
	]
	if float(def.get("hull_regen", 0.0)) > 0.0:
		rows.append(["Hull repair", "Carbon-Silicate Auto-Regen (%.1fx)" % float(def["hull_regen"])])
	for row in rows:
		t += "[cell][color=#%s]%s[/color]    [/cell][cell][b]%s[/b][/cell]" % [dim_hex, String(row[0]), String(row[1])]
	t += "[/table]"
	_details.text = t
	_bars_canvas.queue_redraw()
	_right_panel.queue_redraw()
	_backdrop_hud.queue_redraw()


func _refresh_matchup_blurb() -> void:
	if _blurb_label == null:
		return
	var en_fac: String = Game.enemy_faction if ShipDefs.FACTION_INFO.has(Game.enemy_faction) else Game.default_enemy_for(_faction)
	var own_name: String = String(ShipDefs.FACTION_INFO[_faction]["short"])
	var en_name: String = String(ShipDefs.FACTION_INFO[en_fac]["short"])
	var doc: String = String(ShipDefs.FACTION_INFO[_faction].get("doctrine_blurb", ""))
	_blurb_label.text = "%s vs %s — %s" % [own_name, en_name, doc]


func _thousands(n: int) -> String:
	var s: String = str(n)
	var out: String = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


# --- Custom Immediate-Mode CIC Chrome Drawing ---------------------------------

func _draw_left_frame(ov: Control) -> void:
	CicTheme.draw_cic_frame_overlay(ov, Rect2(Vector2.ZERO, ov.size), _pal,
		String(_pal["callsign"]) + " // FLEET TERMINAL", String(_pal["os_ver"]), _pal["good"])


func _draw_right_frame(ov: Control) -> void:
	var role_txt: String = String(ShipDefs.ROLE_LABEL.get(_cur_def.get("role", ""), "VESSEL")) if not _cur_def.is_empty() else "VESSEL"
	CicTheme.draw_cic_frame_overlay(ov, Rect2(Vector2.ZERO, ov.size), _pal,
		"VESSEL DOSSIER // TELEMETRY", role_txt, _pal["accent"])


func _draw_controls_frame(ov: Control) -> void:
	CicTheme.draw_cic_frame_overlay(ov, Rect2(Vector2.ZERO, ov.size), _pal,
		String(_pal["callsign"]) + " // FLIGHT & WEAPONS", "KEY MATRIX", _pal["accent_hi"])


func _draw_settings_frame(ov: Control) -> void:
	CicTheme.draw_cic_frame_overlay(ov, Rect2(Vector2.ZERO, ov.size), _pal,
		String(_pal["callsign"]) + " // SYSTEM CONFIG", "LIVE PARAMS", _pal["good"])


func _draw_modal_scrim() -> void:
	var r := Rect2(Vector2.ZERO, _modal_scrim.size)
	var scrim_col := Color(0.008, 0.015, 0.026, 0.70) if _faction == "UNN" else Color(0.015, 0.010, 0.009, 0.70)
	_modal_scrim.draw_rect(r, scrim_col)
	CicTheme.draw_scanline_grid(_modal_scrim, r, _pal, 0.055)


func _draw_capability_bars() -> void:
	if _cur_def.is_empty():
		return
	var ci: CanvasItem = _bars_canvas
	var w: float = _bars_canvas.size.x
	var font: Font = ThemeDB.fallback_font
	var accent: Color = _pal["accent"]
	var accent_hi: Color = _pal["accent_hi"]
	var text_dim: Color = _pal["text_dim"]
	var cyan: Color = _pal["cyan"]
	var bg_seg := Color(_pal["bg_deep"].r + 0.05, _pal["bg_deep"].g + 0.06, _pal["bg_deep"].b + 0.08, 0.85)

	var max_g: float = float(_cur_def.get("max_g", 8.0))
	var armor: float = float(_cur_def.get("armor", 100.0))
	var pdc_cnt: float = float((_cur_def["pdcs"] as Array).size())
	var ecm_val: float = float(_cur_def.get("ecm", 0.5))

	var metrics: Array = [
		["ACCELERATION", "%.0f G" % max_g, clampf(max_g / 12.0, 0.05, 1.0), accent_hi],
		["ARMOR PLATE", "%d MM" % int(armor), clampf(armor / 160.0, 0.05, 1.0), accent],
		["POINT DEFENSE", "%d PDC" % int(pdc_cnt), clampf(pdc_cnt / 21.0, 0.05, 1.0), cyan],
		["ECM SUITE", "%d%%" % roundi(ecm_val * 100.0), clampf(ecm_val, 0.05, 1.0), _pal["good"]],
	]

	var row_h: float = 28.0
	for i in metrics.size():
		var m: Array = metrics[i]
		var y: float = float(i) * row_h
		var lbl: String = String(m[0])
		var val: String = String(m[1])
		var frac: float = float(m[2])
		var col: Color = m[3]
		ci.draw_string(font, Vector2(0.0, y + 11.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, text_dim)
		var vw: float = font.get_string_size(val, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		ci.draw_string(font, Vector2(w - vw, y + 11.0), val, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, accent_hi)
		CicTheme.draw_segmented_bar(ci, Rect2(0.0, y + 15.0, w, 8.0), frac, 20, col, bg_seg)


## Pick only the exposed bays. A full ray through the ship would select
## equipment hidden behind the section or in the removed half.
func _draw_inspection_label(area: Rect2) -> void:
	var mouse := get_local_mouse_position()
	if not _inspect_hover or _slice_job != null or not area.has_point(mouse) or _modal_scrim.visible:
		return
	var origin := _cam.project_ray_origin(mouse)
	var dir := _cam.project_ray_normal(mouse)
	var cell := CUTAWAY.bay_width(_cur_def.length)
	var from := origin + dir * ((0.5 * cell - origin.x) / dir.x)
	var to := origin + dir * ((-2.6 * cell - origin.x) / dir.x)
	var module := {}
	for m: Dictionary in _cur_def.modules:
		if m.external:
			continue
		var box := AABB(m.center - m.size * 0.5, m.size)
		var hit: Variant = box.intersects_segment(from, to)
		if hit != null:
			module = m
			to = hit
	if module.is_empty():
		return
	var lay: Dictionary = ShipBuilder.get_geometry(_cur_def).struct
	var section: String = lay.sections[lay.module_section[module.id]].name
	var title := String(module.name).to_upper()
	if section.to_upper() == title:
		section = String(module.type).capitalize()
	var dims: Vector3 = module.size
	var subtitle := "%s    ·    %.1f × %.1f × %.1f m" % [section, dims.x, dims.y, dims.z]
	var font := ThemeDB.fallback_font
	var w := maxf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x,
		font.get_string_size(subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x) + 26.0
	var pos := mouse + Vector2(26, -96)
	if pos.x + w > area.end.x:
		pos.x = mouse.x - w - 26
	if pos.y < area.position.y:
		pos.y = mouse.y + 20
	pos.x = maxf(area.position.x, pos.x)
	var rect := Rect2(pos, Vector2(w, 50))
	var ci := _backdrop_hud
	ci.draw_line(mouse, rect.get_center(), _pal.accent_hi, 1.0, true)
	ci.draw_arc(mouse, 5, 0, TAU, 16, _pal.accent_hi, 1.5, true)
	ci.draw_rect(rect, Color(_pal.bg_deep, 0.96))
	ci.draw_rect(rect, _pal.border, false, 1.0)
	ci.draw_rect(Rect2(pos, Vector2(3, 50)), _pal.accent_hi)
	ci.draw_string(font, pos + Vector2(13, 20), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, _pal.accent_hi)
	ci.draw_string(font, pos + Vector2(13, 38), subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, _pal.text)


func _draw_backdrop_hud() -> void:
	var ci: CanvasItem = _backdrop_hud
	var sz: Vector2 = _backdrop_hud.size
	if sz.x < 100.0 or sz.y < 100.0:
		return
	var font: Font = ThemeDB.fallback_font
	var bg_deep: Color = _pal["bg_deep"]
	var accent: Color = _pal["accent"]
	var accent_hi: Color = _pal["accent_hi"]
	var border: Color = _pal["border"]
	var text_col: Color = _pal["text"]
	var text_dim: Color = _pal["text_dim"]
	var good: Color = _pal["good"]

	# 1. Top full-width diegetic CIC telemetry header bar
	var bar_h: float = 36.0
	ci.draw_rect(Rect2(0.0, 0.0, sz.x, bar_h), Color(bg_deep.r, bg_deep.g, bg_deep.b, 0.88))
	ci.draw_rect(Rect2(0.0, 0.0, 4.0, bar_h), accent)
	ci.draw_line(Vector2(0.0, bar_h), Vector2(sz.x, bar_h), Color(border.r, border.g, border.b, 0.7), 1.0)
	ci.draw_line(Vector2(0.0, bar_h - 1.0), Vector2(280.0, bar_h - 1.0), Color(accent.r, accent.g, accent.b, 0.75), 1.5)

	var base_y: float = (bar_h + font.get_ascent(12) - font.get_descent(12)) * 0.5
	var led := Vector2(18.0, bar_h * 0.5)
	ci.draw_circle(led, 5.2, Color(good.r, good.g, good.b, 0.28))
	ci.draw_circle(led, 2.6, good)

	var os_txt: String = "%s   |   %s" % [String(_pal["os_tag"]), String(_pal["os_ver"])]
	ci.draw_string(font, Vector2(30.0, base_y), os_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, accent_hi)

	var center_txt: String = "THEATRE: HIGH EARTH ORBIT  //  ALT 35,786 KM  //  SOL-03"
	var cw: float = font.get_string_size(center_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	ci.draw_string(font, Vector2((sz.x - cw) * 0.5, base_y), center_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, text_dim)

	var per_side: int = Game.squadrons * 5
	var right_txt: String = "ENGAGEMENT: %d VS %d   |   OPTICAL FEED // LIVE" % [per_side, per_side]
	var rw: float = font.get_string_size(right_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	ci.draw_string(font, Vector2(sz.x - rw - 20.0, base_y), right_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, text_col)

	# 2. Subtle center viewport optical brackets framing the 3D ship showcase
	var vx0: float = 472.0
	var vx1: float = sz.x - 484.0
	var vy0: float = 56.0
	var vy1: float = sz.y - 88.0
	if vx1 - vx0 > 240.0 and vy1 - vy0 > 180.0:
		var tick_col := Color(accent.r, accent.g, accent.b, 0.26)
		var arm: float = 16.0
		# Four restrained optical corner reticles
		ci.draw_line(Vector2(vx0, vy0 + arm), Vector2(vx0, vy0), tick_col, 1.2)
		ci.draw_line(Vector2(vx0, vy0), Vector2(vx0 + arm, vy0), tick_col, 1.2)
		ci.draw_line(Vector2(vx1 - arm, vy0), Vector2(vx1, vy0), tick_col, 1.2)
		ci.draw_line(Vector2(vx1, vy0), Vector2(vx1, vy0 + arm), tick_col, 1.2)
		ci.draw_line(Vector2(vx0, vy1 - arm), Vector2(vx0, vy1), tick_col, 1.2)
		ci.draw_line(Vector2(vx0, vy1), Vector2(vx0 + arm, vy1), tick_col, 1.2)
		ci.draw_line(Vector2(vx1 - arm, vy1), Vector2(vx1, vy1), tick_col, 1.2)
		ci.draw_line(Vector2(vx1, vy1), Vector2(vx1, vy1 - arm), tick_col, 1.2)

		# 3. Bottom-center live optical telemetry placard
		if not _cur_def.is_empty():
			var pw: float = minf(480.0, vx1 - vx0 - 20.0)
			var ph: float = 54.0
			var pr := Rect2((vx0 + vx1 - pw) * 0.5, sz.y - ph - 20.0, pw, ph)
			if _cutaway:
				_draw_inspection_label(Rect2(vx0, vy0 + 40, vx1 - vx0, vy1 - vy0 - 40))
				CicTheme.draw_cic_panel(ci, pr, _pal, "LONGITUDINAL SECTION  //  %.1f×" % _inspect_zoom, good)
				var hint := "PREPARING DECKS…" if _slice_job != null else "HOVER TO INSPECT    ·    SCROLL TO ZOOM    ·    DRAG TO PAN"
				ci.draw_string(font, pr.position + Vector2(0, 42), hint, HORIZONTAL_ALIGNMENT_CENTER, pw, 11 if pw >= 360 else 9, text_col)
				return
			CicTheme.draw_cic_panel(ci, pr, _pal, "OPTICAL FEED  //  %.1f×" % _exterior_zoom, good)
			var az_deg: int = int(fposmod(rad_to_deg(_orbit + 0.9), 360.0))
			var el_deg: int = roundi(rad_to_deg(_elevation))
			var info_line := "DRAG TO ORBIT    ·    SCROLL TO ZOOM"
			if _manual_orbit:
				info_line = "DOUBLE-CLICK TO RESET"
			if pw > 350:
				info_line += "    ·    AZM %03d°  ELV %+03d°" % [az_deg, el_deg]
			ci.draw_string(font, pr.position + Vector2(0, 42), info_line, HORIZONTAL_ALIGNMENT_CENTER, pw, 11, text_col)
