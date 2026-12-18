class_name Hud
extends Control
## Immediate-mode combat HUD: target brackets, lead pip, velocity markers,
## torpedo warnings, ship/crew/module status, x-ray schematic, radar,
## tactical map and event log. The pause / settings / end menus are HudMenus.

const FRIEND := Color(0.45, 1.0, 0.6)
const ENEMY := Color(1.0, 0.36, 0.26)
const NEUTRAL := Color(0.6, 0.6, 0.6)
const TEXT := Color(0.85, 0.92, 1.0)
const DIM := Color(0.55, 0.62, 0.7)
const PANEL_BG := Color(0.02, 0.04, 0.07, 0.62)
const PANEL_BORDER := Color(0.4, 0.6, 0.8, 0.35)
const STATUS_HZ := 12.0
const STATE_COLORS := [Color(0.35, 0.85, 0.45), Color(0.95, 0.85, 0.3), Color(1.0, 0.5, 0.2), Color(0.9, 0.15, 0.12)]
const MAX_WORLD_LABELS := 12
const MAX_WORLD_LABEL_TRIES := 20
const MAX_TACTICAL_LABELS := 32

var battle: Node
var font: Font
var show_xray := false
var show_help := false
var show_tactical := false
var show_weapon_config := false
var _log: Array = []       # [original text, color, time, shaped lines]
var _hits: Array = []      # [original text, color, time, shaped lines]
var _last_fleet_log_t := -100.0
var _last_blackout_t := -100.0
var _blackout_count := 0
var _blackout_row: Array = []
var _blackout_ship := 0
var _flash_text := ""
var _flash_time := -100.0
const INTRO_HOLD := 6.0
const INTRO_FADE := 1.5
var _down_text := ""
var _down_at := -INF   # battle time the player's ship went down
var _fit_cache: Dictionary = {}      # int((width << 6) | fsize) -> Dictionary[text, fitted]
var _fit_cache_count := 0
var _tl_cur: Dictionary = {}         # active generation: int(fsize) -> Dictionary[text, TextLine]
var _tl_prev: Dictionary = {}        # previous generation (promoted on hit; never evicts hot labels)
var _tl_cur_count := 0
const TL_GEN_MAX := 512
var _fac_colors: Array[Color] = []
var _km1_w_13 := 0.0
var _km2_w_13 := 0.0
var _km1_w_15 := 0.0
var _km2_w_15 := 0.0
var _derelict_w_13 := 0.0
var _derelict_w_15 := 0.0
# The HUD draws in three layers, bottom to top: this node (world markers,
# every frame), _status (ship, crew and target panels, redrawn at STATUS_HZ:
# their contents change far slower than the frame rate) and _overlay (radar,
# text and full-screen overlays, every frame). Every draw call goes through
# _ci, the layer being drawn.
var _ci: CanvasItem = self
var _ci_rid: RID
var _status: Control
var _overlay: Control
var _status_due := 0.0
var _last_status_ship: Ship = null
var _last_status_target: Ship = null
# Screen areas (panels, text) each layer covered when it last drew; the
# world-marker labels avoid them.
var _occupied: Dictionary = {}   # CanvasItem -> Array[Rect2]
var menus: HudMenus
var _crew_ui: HudCrew
var tactical: HudTactical
var dock: HudDock
var mp_hud: HudMp
var _cur_ship: Ship = null
var _last_player_kills := 0
var _last_player_ship: Ship = null
var _vignette: ColorRect
var _g_amount := 0.0
var _damage_flash := 0.0
var _hit_dir := Vector2.ZERO

# Cached top-bar text so it only reformats & shapes at ~1 Hz.
var _top_line := ""
var _top_line_w := 0.0
var _top_tl: TextLine = null
var _top_sec := -1
var _top_ship: Ship = null
var _top_phase := ""
var _top_ord := ""
var _top_manual := false
var _top_obs := false

# Reusable scratch buffers for world markers, torpedoes, radar, and tactical map.
var _vis_ipos := PackedVector3Array()
var _vis_screen := PackedVector2Array()
var _vis_order: Array[Vector2] = []
var _vis_support: Array[Vector2] = []
var _label_rects: Array[Rect2] = []
var _brk_0 := PackedVector2Array()
var _brk_1 := PackedVector2Array()
var _brk_n := PackedVector2Array()
var _brk_t := PackedVector2Array()
var _trp_0 := PackedVector2Array()
var _trp_1 := PackedVector2Array()
var _trp_2 := PackedVector2Array()
var _trp_3 := PackedVector2Array()
var _rad_lines_0 := PackedVector2Array()
var _rad_lines_1 := PackedVector2Array()
var _rad_lines_n := PackedVector2Array()
var _rad_dots_0s := PackedVector2Array()
var _rad_dots_0l := PackedVector2Array()
var _rad_dots_1s := PackedVector2Array()
var _rad_dots_1l := PackedVector2Array()
var _rad_dots_ns := PackedVector2Array()
var _rad_dots_nl := PackedVector2Array()
var _rad_sh_flags := PackedInt32Array()
var _rad_sh_len := PackedFloat32Array()
var _rad_native_checked := false
var _rad_native_ok := false
var _rad_v2_ok := false
var _rad_trp_e := PackedVector2Array()
var _rad_trp_f := PackedVector2Array()
var _rad_self_tri := PackedVector2Array()
var _rad_subject: Ship
var _rad_sample_at := 0.0
var _rad_range_km := 60
var _rad_contacts := 0
var _tac_t0: Array[Ship] = []
var _tac_t1: Array[Ship] = []
var _tac_t2: Array[Ship] = []
var _tac_t3: Array[Ship] = []
var _tac_ships: Array[Ship] = []
var _tac_point := PackedVector2Array()
var _tac_color := PackedColorArray()
var _tac_cmd := PackedVector2Array()
var _tac_vip := PackedVector2Array()
var _tac_tri := PackedVector2Array()
var _tac_vel_0 := PackedVector2Array()
var _tac_vel_1 := PackedVector2Array()
var _tac_vel_n := PackedVector2Array()
var _tac_net_lines := PackedVector2Array()
var _edge_tri := PackedVector2Array()


func setup(p_battle: Node) -> void:
	battle = p_battle
	font = ThemeDB.fallback_font
	var f0: String = battle.team_factions[0] if battle != null and battle.team_factions.size() >= 2 else "MCRN"
	var f1: String = battle.team_factions[1] if battle != null and battle.team_factions.size() >= 2 else "UNN"
	_fac_colors = [ShipDefs.FACTION_INFO.get(f0, ShipDefs.FACTION_INFO["MCRN"]).hud_color,
		ShipDefs.FACTION_INFO.get(f1, ShipDefs.FACTION_INFO["UNN"]).hud_color]
	_km1_w_13 = font.get_string_size("  9.9 km", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	_km2_w_13 = font.get_string_size("  99.9 km", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	_km1_w_15 = font.get_string_size("  9.9 km", HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	_km2_w_15 = font.get_string_size("  99.9 km", HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	_derelict_w_13 = font.get_string_size("  [DERELICT]", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	_derelict_w_15 = font.get_string_size("  [DERELICT]", HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	_brk_t.resize(16)
	_rad_self_tri.resize(3)
	_tac_tri.resize(3)
	_edge_tri.resize(3)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_vignette = ColorRect.new()
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/vignette.gdshader")
	_vignette.material = sm
	# Tunnel vision darkens the world view; the HUD itself stays legible on top.
	# Hidden by default so observer mode never pays for a full-screen backbuffer copy.
	_vignette.show_behind_parent = true
	_vignette.visible = false
	add_child(_vignette)
	_occupied[self] = [] as Array[Rect2]
	_status = _add_layer(_draw_status, &"frame.hud.status")
	_overlay = _add_layer(_draw_overlay, &"frame.hud.overlay")
	tactical = HudTactical.new()
	dock = HudDock.new()
	mp_hud = HudMp.new()
	menus = HudMenus.new()
	add_child(menus)
	menus.setup(self)
	_crew_ui = HudCrew.new()


func _exit_tree() -> void:
	_tl_cur.clear()
	_tl_prev.clear()
	_tl_cur_count = 0
	_fit_cache.clear()
	_fit_cache_count = 0
	_log.clear()
	_blackout_row = []
	_hits.clear()
	_top_tl = null


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


# --- Public API -----------------------------------------------------------------

func add_log(text: String, severity: int, fac: int, is_player_ship: bool) -> void:
	var now := _now()
	var pf: int = battle.player.faction_id if battle != null and battle.player != null else 0
	var active_player: bool = battle != null and battle.player != null and not bool(battle.observer)
	var blackout := active_player and is_player_ship and severity < 4 and text.contains("blacked out")
	if active_player:
		# Keep the HUD feed high-signal: filter enemy fleet chatter, minor AI-ship telemetry,
		# and duplicate system lines already spoken over crew radio.
		if severity == 4:
			if fac >= 0 and fac != pf:
				return
			var important_fleet := fac < 0 or text.begins_with("Battle") or text.begins_with("REINFORCEMENTS") or text.begins_with("FLEET BATTLE") or text.begins_with("PLAYER SKIRMISH")
			if not important_fleet and now - _last_fleet_log_t < 10.0:
				return
			if not important_fleet:
				_last_fleet_log_t = now
		elif not is_player_ship and severity < 3:
			if not text.contains("breaks apart"):
				return
		elif is_player_ship:
			if severity == 0 and (text.contains("takes over as") or text.contains("stabilized ") or text.contains("hull breach sealed")):
				return
			if blackout:
				# Move the earlier blackout report to the end, preserving
				# any unrelated alerts between these two events.
				var ship_id: int = battle.player.get_instance_id()
				var prior := _log.find(_blackout_row) if ship_id == _blackout_ship and now - _last_blackout_t < 3.5 else -1
				if prior >= 0:
					_log.remove_at(prior)
					_blackout_count += 1
					text = "%s: %d crew blacked out under high-G" % [battle.player.ship_name, _blackout_count]
					severity = 1
				else:
					_blackout_count = 1
				_blackout_ship = ship_id
				_last_blackout_t = now
	var c := TEXT
	if severity == 4:
		c = _fac_colors[fac] if fac >= 0 else Color(0.8, 0.9, 1.0)
	elif severity == 5:
		c = Color(0.72, 1.0, 0.82)   # crew radio callout aboard your ship
	elif is_player_ship:
		c = [Color(0.7, 0.9, 1.0), Color(1.0, 0.85, 0.4), Color(1.0, 0.45, 0.35), Color(1.0, 0.25, 0.2)][clampi(severity, 0, 3)]
	elif fac >= 0 and battle.player == null:
		c = _fac_colors[fac].lerp(TEXT, 0.35)
	elif fac >= 0:
		c = FRIEND.lerp(TEXT, 0.4) if fac == pf else ENEMY.lerp(TEXT, 0.3)
		if severity == 3:
			c = c.lightened(0.2)
	# Defer TextLine shaping until a log row is actually visible (<= 4 rows in _draw_log),
	# eliminating multi-millisecond synchronous text-shaping spikes during physics ticks.
	_log.append([text, c, now, null])
	if blackout:
		_blackout_row = _log.back()
	if _log.size() > 40:
		_log.pop_front()


func _ensure_log_lines(e: Array) -> Array[TextLine]:
	if e[3] != null:
		return e[3]
	var lines: Array[TextLine] = []
	if font != null:
		for part in _wrap_report(e[0]):
			var line := TextLine.new()
			line.add_string(part, font, 14)
			lines.append(line)
	e[3] = lines
	return lines


func hit_report(text: String, color: Color) -> void:
	if Game.observer_wide:
		return
	var now := _now()
	var tl: TextLine = null
	var w := float(text.length() * 8)
	if font != null and not text.is_empty():
		tl = TextLine.new()
		tl.add_string(text, font, 13)
		w = tl.get_line_width()
	_hits.append([text, color, now, w, tl])
	if _hits.size() > 2:
		_hits.pop_front()
	if dock != null and (text.begins_with("HIT ") or text.begins_with("TORPEDO HIT ")):
		var kind := HudDock.HM_HIT
		if text.contains("Ricochet") or text.contains("Non-penetration"):
			kind = HudDock.HM_BOUNCE
		elif text.contains("destroyed") or text.contains("KIA") or text.contains("incapacitated") or text.contains("damaged"):
			kind = HudDock.HM_PEN
		dock.trigger_hit_marker(now, kind)


func register_hit_marker(kind: String) -> void:
	if dock != null:
		dock.register_hit_marker_name(_now(), kind)


func flash(text: String) -> void:
	_flash_text = text
	_flash_time = _now()


func player_down(text: String) -> void:
	_down_text = text
	_down_at = battle.time


func show_end(title: String, summary: String) -> void:
	menus.show_end(title, summary)


# --- Input ----------------------------------------------------------------------

func _input(ev: InputEvent) -> void:
	if battle == null or get_tree().paused:
		return
	if ev is InputEventMouseMotion:
		var mp: Vector2 = (ev as InputEventMouseMotion).position
		if mp_hud != null:
			mp_hud.set_hover_pos(mp)
		if dock != null:
			dock.set_hover_pos(mp)
		return
	if ev is InputEventMouseButton:
		var mb: InputEventMouseButton = ev
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			if mp_hud != null and mp_hud.handle_click(self, mb.position):
				get_viewport().set_input_as_handled()
				return
			if dock != null and dock.handle_click(self, mb.position):
				get_viewport().set_input_as_handled()


func toggle_weapon_config(open_val: Variant = null) -> void:
	var next := (not show_weapon_config) if open_val == null else bool(open_val)
	if next == show_weapon_config:
		return
	show_weapon_config = next
	if show_weapon_config:
		show_help = false
		show_tactical = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif battle != null and not get_tree().paused and not battle.ended:
		battle.capture_flight_input()
	if battle != null and battle.sfx != null:
		battle.sfx.play("ui_toggle", -3.0, 1.06 if show_weapon_config else 0.92)


func _unhandled_input(ev: InputEvent) -> void:
	var modal_up := menus != null and menus.is_any_open()
	if ev.is_action_pressed("help"):
		if menus != null and menus.end_panel.visible:
			return
		show_help = not show_help
		if show_help:
			show_weapon_config = false
		if show_help and menus != null and menus.pause_panel.visible:
			menus.pause_panel.visible = false
	elif modal_up:
		return
	elif InputMap.has_action("weapon_config") and ev.is_action_pressed("weapon_config"):
		if battle != null and not battle.observer and battle.player != null and not battle.player.is_out():
			toggle_weapon_config()
			get_viewport().set_input_as_handled()
	elif ev.is_action_pressed("toggle_xray"):
		show_xray = not show_xray
	elif ev.is_action_pressed("tactical"):
		show_tactical = not show_tactical
		if show_tactical:
			show_weapon_config = false
	elif ev.is_action_pressed("mp_squadrons") and mp_hud != null and Net.is_multiplayer():
		mp_hud.toggle_squadrons(self)
		get_viewport().set_input_as_handled()


func damage_flash(amount: float, world_push_dir := Vector3.ZERO) -> void:
	_damage_flash = minf(1.0, _damage_flash + amount)
	if world_push_dir.length_squared() > 1e-6 and battle != null and battle.camera != null:
		var cam: Camera3D = battle.camera
		var local: Vector3 = cam.global_basis.inverse() * (-world_push_dir)
		var d2 := Vector2(local.x, -local.y)
		if d2.length_squared() > 1e-6:
			_hit_dir = d2.normalized()
	elif _damage_flash <= amount + 0.01:
		_hit_dir = Vector2.ZERO


var _overlay_due := 0.0


func _process(dt: float) -> void:
	if battle == null:
		return
	queue_redraw()
	var bsn: int = battle.ships.size()
	var vs: Ship = battle.controller.view_ship()
	var current_target: Ship = vs.target if vs != null else null
	if current_target != null and not current_target.alive:
		current_target = null
	if vs != _last_status_ship or current_target != _last_status_target:
		_last_status_ship = vs
		_last_status_target = current_target
		_status_due = 0.0
		_overlay_due = 0.0
	if bsn >= 600 and not show_tactical and not show_xray and not show_help:
		_overlay_due -= dt
		if _overlay_due <= 0.0:
			_overlay_due = 0.08 if bsn >= 1200 else 0.05 # 12.5-20 Hz radar/overlay refresh in super-fleets (0-frame on subject cuts)
			_overlay.queue_redraw()
	else:
		_overlay.queue_redraw()
	_status_due -= dt
	if _status_due <= 0.0:
		var hz := 5.0 if bsn >= 250 else STATUS_HZ
		_status_due = 1.0 / hz
		_status.queue_redraw()
	if battle.player == null or battle.observer:
		if _vignette.visible:
			_vignette.visible = false
		return
	# Grey-out tunnel vision tracks the pilot's g-stress (what "you" feel).
	var pl: Ship = battle.player
	if pl != _last_player_ship:
		_last_player_ship = pl
		_last_player_kills = pl.kills
	elif pl.kills > _last_player_kills:
		_last_player_kills = pl.kills
		if dock != null:
			dock.trigger_hit_marker(_now(), HudDock.HM_KILL)
	var target_g := 0.0
	if pl.alive and not pl.derelict and not battle.player_autopilot:
		var c: CrewMember = pl.stations.get("pilot")
		var stress := 0.0
		if c != null and not c.dead():
			stress = c.g_stress
			if c.unconscious:
				stress = CrewMember.BLACKOUT_STRESS * 1.2
		target_g = clampf((stress - 2.0) / (CrewMember.BLACKOUT_STRESS - 2.0), 0.0, 1.0)
	_g_amount = lerpf(_g_amount, target_g, minf(1.0, dt * 4.0))
	_damage_flash = maxf(0.0, _damage_flash - dt * 1.5)
	if _damage_flash <= 0.01:
		_hit_dir = Vector2.ZERO
	var vis := _g_amount > 0.01 or _damage_flash > 0.01
	_vignette.visible = vis
	if vis:
		var sm: ShaderMaterial = _vignette.material
		sm.set_shader_parameter("g_amount", _g_amount)
		sm.set_shader_parameter("damage", _damage_flash)
		sm.set_shader_parameter("hit_dir", _hit_dir)


# --- Drawing ----------------------------------------------------------------------

func _get_tl(text: String, fsize: int) -> TextLine:
	var sub: Variant = _tl_cur.get(fsize)
	if sub != null:
		var hit: Variant = (sub as Dictionary).get(text)
		if hit != null:
			return hit
	var psub: Variant = _tl_prev.get(fsize)
	if psub != null:
		var phit: Variant = (psub as Dictionary).get(text)
		if phit != null:
			if sub == null:
				sub = {}
				_tl_cur[fsize] = sub
			(sub as Dictionary)[text] = phit
			_tl_cur_count += 1
			return phit
	if _tl_cur_count >= TL_GEN_MAX:
		_tl_prev = _tl_cur
		_tl_cur = {}
		_tl_cur_count = 0
		sub = {}
		_tl_cur[fsize] = sub
	elif sub == null:
		sub = {}
		_tl_cur[fsize] = sub
	var tl := TextLine.new()
	tl.add_string(text, font, fsize)
	(sub as Dictionary)[text] = tl
	_tl_cur_count += 1
	return tl


## Uncached draw for fast-changing numeric telemetry so it never churns _tl_cur.
func _txt_raw(pos: Vector2, text: String, size := 14, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	if not text.is_empty():
		_ci.draw_string(font, pos, text, align, width, size, color)


func _txt_sh_raw(pos: Vector2, text: String, size := 14, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	if not text.is_empty():
		_ci.draw_string(font, Vector2(pos.x + 1.0, pos.y + 1.0), text, align, width, size, Color(0, 0, 0, color.a * 0.8))
		_ci.draw_string(font, pos, text, align, width, size, color)


func _txt(pos: Vector2, text: String, size := 14, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	if text.is_empty():
		return
	var tl := _get_tl(text, size)
	var tw := tl.get_line_width()
	if width > 0.0 and tw > width:
		_ci.draw_string(font, pos, text, align, width, size, color)
		return
	var x := pos.x
	if align == HORIZONTAL_ALIGNMENT_CENTER and width > 0.0:
		x += (width - tw) * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT and width > 0.0:
		x += width - tw
	tl.draw(_ci_rid, Vector2(x, pos.y - tl.get_line_ascent()), color)


## Text with a drop shadow, for lines drawn straight over the 3D view.
func _txt_sh(pos: Vector2, text: String, size := 14, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	if text.is_empty():
		return
	var tl := _get_tl(text, size)
	var tw := tl.get_line_width()
	if width > 0.0 and tw > width:
		_ci.draw_string(font, Vector2(pos.x + 1.0, pos.y + 1.0), text, align, width, size, Color(0, 0, 0, color.a * 0.8))
		_ci.draw_string(font, pos, text, align, width, size, color)
		return
	var x := pos.x
	if align == HORIZONTAL_ALIGNMENT_CENTER and width > 0.0:
		x += (width - tw) * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT and width > 0.0:
		x += width - tw
	var y := pos.y - tl.get_line_ascent()
	tl.draw(_ci_rid, Vector2(x + 1.0, y + 1.0), Color(0, 0, 0, color.a * 0.8))
	tl.draw(_ci_rid, Vector2(x, y), color)


## Cached string pixel width per font size (reuses shaped TextLine cache).
func _str_width(text: String, fsize: int) -> float:
	if text.is_empty():
		return 0.0
	return _get_tl(text, fsize).get_line_width()


## Screen rect covered by `text` drawn with its baseline at `pos`.
func _text_rect(pos: Vector2, text: String, fsize: int) -> Rect2:
	var w := _str_width(text, fsize)
	return Rect2(pos.x, pos.y - fsize, w, fsize + 3)


## Endpoint of segment a→b cut off where it leaves `rect` (a must be inside).
func _clip_end(a: Vector2, b: Vector2, rect: Rect2) -> Vector2:
	var d := b - a
	var t := 1.0
	if d.x > 0.0:
		t = minf(t, (rect.end.x - a.x) / d.x)
	elif d.x < 0.0:
		t = minf(t, (rect.position.x - a.x) / d.x)
	if d.y > 0.0:
		t = minf(t, (rect.end.y - a.y) / d.y)
	elif d.y < 0.0:
		t = minf(t, (rect.position.y - a.y) / d.y)
	return a + d * maxf(t, 0.0)


## Label declutter: reserves `r` if it overlaps nothing already placed.
func _claim_rect(placed: Array[Rect2], r: Rect2) -> bool:
	for o in placed:
		if o.intersects(r):
			return false
	placed.append(r)
	return true


## Truncates `text` with an ellipsis so it fits in `width` pixels.
func _fit(text: String, width: float, fsize: int) -> String:
	# Fast-path: short strings trivially fit without cache lookup or font query.
	if float(text.length()) * (float(fsize) * 0.90) <= width:
		return text
	var bk := (int(width) << 6) | (fsize & 63)
	var sub: Variant = _fit_cache.get(bk)
	if sub != null:
		var hit: Variant = (sub as Dictionary).get(text)
		if hit != null:
			return hit
	else:
		sub = {}
		_fit_cache[bk] = sub
	if _fit_cache_count >= 1500:
		_fit_cache.clear()
		_fit_cache_count = 0
		sub = {}
		_fit_cache[bk] = sub
	var out := text
	if _str_width(text, fsize) > width:
		# Binary search longest prefix + ellipsis that fits.
		var lo := 1
		var hi := text.length() - 1
		var best := 1
		while lo <= hi:
			var mid := (lo + hi) >> 1
			if font.get_string_size(text.left(mid) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= width:
				best = mid
				lo = mid + 1
			else:
				hi = mid - 1
		out = text.left(best).strip_edges() + "…"
	(sub as Dictionary)[text] = out
	_fit_cache_count += 1
	return out


## Blends a color toward white for a moment after a hit at time `hit`.
func _hit_flash(col: Color, hit: float) -> Color:
	var since: float = battle.time - hit
	if since >= 2.5:
		return col
	return col.lerp(Color.WHITE, (1.0 - since * 0.4) * (0.5 + 0.5 * sin(since * 18.0)))


func _occupy(r: Rect2) -> void:
	(_occupied[_ci] as Array[Rect2]).append(r)


func _panel(r: Rect2, header := "", status_col := Color.TRANSPARENT) -> void:
	_occupy(r)
	if tactical != null:
		tactical.draw_panel_chrome(_ci, r, _cur_ship, header, status_col)
	else:
		_ci.draw_rect(r, PANEL_BG)
		_ci.draw_rect(r, PANEL_BORDER, false, 1.0)


func _bar(r: Rect2, frac: float, color: Color) -> void:
	_ci.draw_rect(r, Color(0.1, 0.12, 0.15, 0.8))
	_ci.draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(frac, 0.0, 1.0), r.size.y)), color)


func _add_layer(painter: Callable, section: StringName) -> Control:
	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_occupied[layer] = [] as Array[Rect2]
	layer.draw.connect(_paint.bind(layer, painter, section))
	add_child(layer)
	return layer


func _draw() -> void:
	_paint(self, _draw_world, &"frame.hud.world")


## Draws one layer with `painter`. While spectating or observing, every
## readout follows the ship the camera is on.
func _paint(layer: CanvasItem, painter: Callable, section: StringName) -> void:
	(_occupied[layer] as Array[Rect2]).clear()
	if battle == null or battle.camera == null:
		return
	var pl: Ship = battle.controller.view_ship()
	if pl == null:
		return
	var pt := Prof.begin()
	_cur_ship = pl
	_ci = layer
	_ci_rid = layer.get_canvas_item()
	painter.call(pl)
	_ci = self
	_ci_rid = get_canvas_item()
	Prof.end(section, pt)


func _draw_world(pl: Ship) -> void:
	if Game.observer_wide:
		return
	var cam: Camera3D = battle.camera
	_draw_markers(cam, pl)
	_draw_torpedoes(cam, pl)
	if tactical != null:
		tactical.draw_torpedo_threats(self, _ci, cam, pl)
	if not battle.observer and pl == battle.player and pl.alive and not pl.derelict:
		if tactical != null:
			tactical.draw_crosshair(self, _ci, cam, pl)
		else:
			_draw_crosshair(cam, pl)
		if not battle.player_autopilot:
			_draw_order_marker(cam, pl)


func _draw_status(pl: Ship) -> void:
	if Game.observer_wide:
		return
	_draw_ship_panel(pl)
	_draw_crew_panel(pl)
	_draw_target_panel(pl)


func _draw_overlay(pl: Ship) -> void:
	if Game.observer_wide:
		_draw_radar(pl)
		_draw_top(pl)
		return
	_draw_radar(pl)
	_draw_target_motion(pl)
	_draw_log()
	_draw_top(pl)
	_draw_hits()
	if dock != null:
		dock.draw_dock(self, _ci, pl)
	if show_xray:
		_draw_xray(pl)
	if show_tactical:
		_draw_tactical(pl)
	if show_help:
		_draw_help()
	if battle.tutorial != null:
		battle.tutorial.draw_hud(self, _ci, pl)
	if mp_hud != null and Net.is_multiplayer():
		mp_hud.draw_overlay(self, _ci, pl)


## Marker color for a ship of faction `fac` as seen from `pl`: friend/enemy
## aboard a ship, the fleets' own colors when observing.
func _side_color(fac: int, pl: Ship) -> Color:
	if battle.observer:
		return _fac_colors[fac]
	return FRIEND if fac == pl.faction_id else ENEMY


## Render-interpolated position (matches what's on screen between physics ticks).
func _ipos(n: Node3D) -> Vector3:
	if n is Ship:
		var sh := n as Ship
		if sh._lod_mm_active or sh._proc_interp_hold or sh._xf_stale:
			return sh.get_interpolated_pose().origin
		return sh.prev_position.lerp(sh.sim_pos, Engine.get_physics_interpolation_fraction())
	if n is Torpedo:
		var tp := n as Torpedo
		return tp.prev_position.lerp(tp.sim_pos, Engine.get_physics_interpolation_fraction())
	return n.get_global_transform_interpolated().origin


func _proj(cam: Camera3D, p: Vector3) -> Variant:
	if cam.is_position_behind(p):
		return null
	return cam.unproject_position(p)


## An enemy stealth ship the player's side can't see (the observer sees all).
func _concealed(sh: Ship, pl: Ship) -> bool:
	return sh.hidden and sh.faction_id != pl.faction_id and not Game.observer


var _wm_nat_checked := false
var _wm_nat_ok := false
var _trp_nat_checked := false
var _trp_nat_ok := false

func _draw_markers(cam: Camera3D, pl: Ship) -> void:
	var tgt := pl.target
	var ships: Array = battle.ships
	var n_ships := ships.size()
	var cp := cam.global_position
	var cfwd := -cam.global_basis.z
	var sx := size.x
	var sy := size.y
	var is_obs: bool = battle.observer
	var pl_fac := pl.faction_id
	var game_obs := Game.observer
	var split := not is_obs and n_ships > MAX_WORLD_LABEL_TRIES
	var super_cull := n_ships >= 600
	var use_vis_list := super_cull and RenderLod._vis_battle_id == battle.get_instance_id()
	var vis_arr: PackedInt32Array = RenderLod.visible_ships
	if not _wm_nat_checked:
		_wm_nat_checked = true
		_wm_nat_ok = OS.get_environment("FLIP_NO_NATIVE") != "1" \
			and ClassDB.class_exists(&"FleetBroadphase") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"hud_world_markers_batch") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"hud_get_brk")
	if _wm_nat_ok and n_ships >= 120 and RenderLod._lod_inited_bid == battle.get_instance_id() \
			and battle._batch != null and battle._batch.fleet_pose_valid:
		var show_net_tags := not is_obs and pl.pdc_mode == Ship.PdcMode.NET_AUTO and pl.pdc_net_node != null
		var net_cmd_ship: Ship = pl.pdc_net_node.cmd_ship if show_net_tags else null
		var net_vip_ship: Ship = pl.pdc_net_node.primary_vip if show_net_tags else null
		var mode_fl := (1 if is_obs else 0) | (2 if game_obs else 0) | (4 if split else 0) | (8 if use_vis_list else 0)
		var pl_i: int = pl.battle_idx if pl != null else -1
		var tgt_i: int = tgt.battle_idx if tgt != null else -1
		var cmd_i: int = net_cmd_ship.battle_idx if net_cmd_ship != null else -1
		var vip_i: int = net_vip_ship.battle_idx if net_vip_ship != null else -1
		var wres_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"hud_world_markers_batch",
			vis_arr, cp, cam.global_basis.x, cam.global_basis.y, cfwd, sx, sy, cam.fov,
			Engine.get_physics_interpolation_fraction(), pl_i, tgt_i, pl_fac, mode_fl,
			MAX_WORLD_LABEL_TRIES, cmd_i, vip_i)
		if wres_v is PackedFloat32Array and (wres_v as PackedFloat32Array).size() >= 8:
			var wres: PackedFloat32Array = wres_v
			var n_cands := int(wres[0])
			var n_b0 := int(wres[1])
			var n_b1 := int(wres[2])
			var n_bn := int(wres[3])
			if int(wres[4]) != 0 and tgt != null:
				_edge_arrow(cam, Vector3(wres[5], wres[6], wres[7]),
					NEUTRAL if tgt.derelict else (_fac_colors[tgt.faction_id] if is_obs else (FRIEND if tgt.faction_id == pl_fac else ENEMY)))
			if n_cands == 0 and n_b0 == 0 and n_b1 == 0 and n_bn == 0:
				return
			var col0 := _fac_colors[0] if is_obs else (FRIEND if pl_fac == 0 else ENEMY)
			var col1 := _fac_colors[1] if is_obs else (FRIEND if pl_fac == 1 else ENEMY)
			var density := clampf((n_ships - 30.0) / 90.0, 0.0, 1.0)
			if n_cands > 0:
				var px_per_m := sy * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
				var from := _ipos(pl)
				var half_scr := size * 0.5
				_label_rects.clear()
				var rows := 0
				for j in range(_log.size() - 1, maxi(-1, _log.size() - 5), -1):
					if _now() - float(_log[j][2]) > 9.0:
						break
					rows += maxi(1, _ensure_log_lines(_log[j]).size())
				if rows > 0:
					_label_rects.append(Rect2(10, _log_top() - 16, REPORT_WIDTH + 12, rows * 19 + 2))
				var sight := Rect2(half_scr - Vector2(170.0, 64.0), Vector2(340.0, 232.0))
				var ship_rect := Rect2()
				if not is_obs:
					_label_rects.append(sight)
					if cfwd.dot(from - cp) > 0.0:
						var center := cam.unproject_position(from)
						var extent := clampf(pl.radius * px_per_m / maxf(from.distance_to(cp), 0.01), 40.0, sy * 0.18)
						ship_rect = Rect2(center, Vector2.ZERO).grow(extent)
						_label_rects.append(ship_rect)
				for rects: Array[Rect2] in _occupied.values():
					_label_rects.append_array(rects)
				var labels_drawn := 0
				var labels_tried := 0
				var pl_rg: Railgun = HudDock.primary_railgun(pl) if not pl.railguns.is_empty() else null
				var wp := 8
				for _ci_k in n_cands:
					var idx := int(wres[wp])
					var px := wres[wp + 1]
					var py := wres[wp + 2]
					var r := wres[wp + 3]
					var ip := Vector3(wres[wp + 4], wres[wp + 5], wres[wp + 6])
					var is_t := wres[wp + 7] > 0.5
					wp += 8
					var sh: Ship = ships[idx]
					var c := r * 0.4
					var x0 := px - r
					var x1 := px + r
					var y0 := py - r
					var y1 := py + r
					if is_t:
						var col_t := NEUTRAL if sh.derelict else (col0 if sh.faction_id == 0 else col1)
						var b := _brk_t
						b[0] = Vector2(x0, y0); b[1] = Vector2(x0 + c, y0)
						b[2] = Vector2(x0, y0); b[3] = Vector2(x0, y0 + c)
						b[4] = Vector2(x1, y0); b[5] = Vector2(x1 - c, y0)
						b[6] = Vector2(x1, y0); b[7] = Vector2(x1, y0 + c)
						b[8] = Vector2(x0, y1); b[9] = Vector2(x0 + c, y1)
						b[10] = Vector2(x0, y1); b[11] = Vector2(x0, y1 - c)
						b[12] = Vector2(x1, y1); b[13] = Vector2(x1 - c, y1)
						b[14] = Vector2(x1, y1); b[15] = Vector2(x1, y1 - c)
						_ci.draw_multiline(b, col_t, 2.0)
						var cond_f := sh.condition()
						var bar_w := maxf(r * 2.0, 52.0)
						var bar_x := clampf(px - bar_w * 0.5, 6.0, sx - bar_w - 6.0)
						var bar_y := minf(y1 + 4.0, sy - 22.0)
						var bar_col: Color = STATE_COLORS[0] if cond_f > 0.6 else (STATE_COLORS[1] if cond_f > 0.3 else STATE_COLORS[3])
						_ci.draw_rect(Rect2(bar_x - 1.0, bar_y - 1.0, bar_w + 2.0, 6.0), Color(0.01, 0.02, 0.03, 0.72))
						_bar(Rect2(bar_x, bar_y, bar_w, 4.0), cond_f, bar_col)
					if show_net_tags and sh.faction_id == pl_fac and not sh.derelict and (sh == net_cmd_ship or sh == net_vip_ship):
						var is_cmd := sh == net_cmd_ship
						var is_vip := sh == net_vip_ship
						var ntag := "CMD·VIP" if (is_cmd and is_vip) else ("CMD" if is_cmd else "VIP")
						var ncol := Color(0.98, 0.84, 0.32, 0.95) if is_vip else Color(0.38, 0.96, 0.84, 0.95)
						var ntw := 48.0 if (is_cmd and is_vip) else 30.0
						var nr := Rect2(clampf(px - ntw * 0.5, 4.0, sx - ntw - 4.0), maxf(y0 - 17.0, 4.0), ntw, 13.0)
						_ci.draw_rect(nr, Color(0.015, 0.028, 0.042, 0.72))
						_ci.draw_rect(nr, Color(ncol, 0.75), false, 1.0)
						_txt(Vector2(nr.position.x, nr.position.y + 10.5), ntag, 9, ncol, HORIZONTAL_ALIGNMENT_CENTER, ntw)
					if not is_t and (labels_drawn >= MAX_WORLD_LABELS or labels_tried >= MAX_WORLD_LABEL_TRIES):
						continue
					labels_tried += 1
					var dist_m := from.distance_to(ip)
					var dist_km := dist_m * 0.001
					var fs := 15 if is_t else 13
					var name_tl := _get_tl(sh.ship_name, fs)
					var name_w := name_tl.get_line_width()
					var lw := name_w
					if is_t:
						lw += _km2_w_15 if dist_km >= 10.0 else _km1_w_15
						if sh.derelict:
							lw += _derelict_w_15
					else:
						lw += _km2_w_13 if dist_km >= 10.0 else _km1_w_13
						if sh.derelict:
							lw += _derelict_w_13
					var extra_w := 52.0 if is_t and not sh.derelict else 0.0
					var lx := clampf(px - r, 6.0, sx - lw - extra_w - 6.0)
					var ly_bot := minf(py + r + (22.0 if is_t else 15.0), sy - 6.0)
					var lr := Rect2(lx, ly_bot - fs, lw + extra_w, fs + 3)
					if is_t and not is_obs and sight.intersects(lr):
						ly_bot = sight.position.y - 9.0 if py <= half_scr.y + 48.0 else sight.end.y + fs + 4.0
						lr.position.y = ly_bot - fs
					if is_t and ship_rect.intersects(lr):
						var on_right := ship_rect.end.x + 8.0
						var on_left := ship_rect.position.x - lr.size.x - 8.0
						lx = on_right if (px > half_scr.x or on_left < 6.0) and on_right + lr.size.x <= sx - 6.0 else on_left
						lr.position.x = clampf(lx, 6.0, sx - lr.size.x - 6.0)
						lx = lr.position.x
					if not _claim_rect(_label_rects, lr):
						if not split or is_t or y0 < fs + 10.0:
							continue
						ly_bot = y0 - 5.0
						lr.position.y = ly_bot - fs
						if not _claim_rect(_label_rects, lr):
							continue
					labels_drawn += 1
					var col := NEUTRAL if sh.derelict else (col0 if sh.faction_id == 0 else col1)
					if not is_t and not is_obs and sh.faction_id == pl_fac:
						col = Color(col.r, col.g, col.b, 0.68)
					if split:
						_ci.draw_rect(lr.grow(1.0), Color(0.005, 0.012, 0.022, 0.66))
					var asc := name_tl.get_line_ascent()
					var sh_col := Color(0.0, 0.0, 0.0, col.a * 0.80)
					name_tl.draw(_ci_rid, Vector2(lx + 1.0, ly_bot - asc + 1.0), sh_col)
					name_tl.draw(_ci_rid, Vector2(lx, ly_bot - asc), col)
					var km_tl := _get_tl("  %.1f km" % dist_km, fs)
					var km_y := ly_bot - km_tl.get_line_ascent()
					km_tl.draw(_ci_rid, Vector2(lx + name_w + 1.0, km_y + 1.0), sh_col)
					km_tl.draw(_ci_rid, Vector2(lx + name_w, km_y), col)
					var tail_x := lx + name_w + km_tl.get_line_width()
					if sh.derelict:
						var d_tl := _get_tl("  [DERELICT]", fs)
						var dy := ly_bot - d_tl.get_line_ascent()
						d_tl.draw(_ci_rid, Vector2(tail_x + 1.0, dy + 1.0), sh_col)
						d_tl.draw(_ci_rid, Vector2(tail_x, dy), col)
						tail_x += d_tl.get_line_width()
					if is_t and not sh.derelict:
						var band := "LONG"
						var bcol := DIM
						if dist_m <= PDC.RANGE_SHIP:
							band = "PDC"
							bcol = Color(0.42, 0.96, 0.62)
						elif pl_rg != null and dist_m <= pl_rg.max_range:
							band = "RAIL"
							bcol = Color(0.45, 0.92, 1.0)
						elif dist_m <= 55000.0:
							band = "TORP"
							bcol = Color(1.0, 0.78, 0.30)
						var br_tag := Rect2(tail_x + 7.0, ly_bot - 14.0, 42.0, 17.0)
						_ci.draw_rect(br_tag, Color(0.015, 0.024, 0.038, 0.76))
						_ci.draw_rect(br_tag, Color(bcol, 0.24))
						_ci.draw_rect(br_tag, Color(bcol, 0.80), false, 1.0)
						_txt(Vector2(br_tag.position.x, ly_bot - 2.0), band, 11, bcol, HORIZONTAL_ALIGNMENT_CENTER, 42.0)
			var alpha_b := 1.0 - 0.32 * density
			if n_b0 > 0:
				var b0: PackedVector2Array = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_brk", 0)
				if not b0.is_empty():
					_ci.draw_multiline(b0, Color(col0, alpha_b), 1.2)
			if n_b1 > 0:
				var b1: PackedVector2Array = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_brk", 1)
				if not b1.is_empty():
					_ci.draw_multiline(b1, Color(col1, alpha_b), 1.2)
			if n_bn > 0:
				var bn: PackedVector2Array = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_brk", 2)
				if not bn.is_empty():
					_ci.draw_multiline(bn, Color(NEUTRAL, alpha_b), 1.2)
			return
	if _vis_ipos.size() < n_ships:
		_vis_ipos.resize(n_ships)
		_vis_screen.resize(n_ships)
	var scr_x0 := -40.0
	var scr_x1 := sx + 40.0
	var scr_y0 := -40.0
	var scr_y1 := sy + 40.0

	# Frustum-cull & project visible ships BEFORE sorting so off-screen ships pay minimal work.
	_vis_order.clear()
	_vis_support.clear()
	var iter_n := vis_arr.size() if use_vis_list else n_ships
	var saw_tgt := false
	for idx_k in iter_n + (1 if (use_vis_list and tgt != null) else 0):
		var i: int
		if idx_k < iter_n:
			i = vis_arr[idx_k] if use_vis_list else idx_k
		else:
			if saw_tgt or tgt.battle_idx < 0 or tgt.battle_idx >= n_ships:
				break
			i = tgt.battle_idx
		var sh: Ship = ships[i]
		if sh == pl or not sh.alive:
			continue
		if sh.hidden and sh.faction_id != pl_fac and not game_obs:
			continue
		var is_t := sh == tgt
		if is_t:
			saw_tgt = true
		if super_cull and not use_vis_list and not is_t and not sh._lod_in_view:
			continue
		if not is_t and cfwd.dot(sh.sim_pos - cp) < -sh.radius - 150.0:
			continue
		var ip := _ipos(sh)
		if cfwd.dot(ip - cp) <= 0.0:
			if is_t:
				_edge_arrow(cam, ip, NEUTRAL if sh.derelict else (_fac_colors[sh.faction_id] if is_obs else (FRIEND if sh.faction_id == pl_fac else ENEMY)))
			continue
		var p := cam.unproject_position(ip)
		if p.x < scr_x0 or p.x > scr_x1 or p.y < scr_y0 or p.y > scr_y1:
			if is_t:
				_edge_arrow(cam, ip, NEUTRAL if sh.derelict else (_fac_colors[sh.faction_id] if is_obs else (FRIEND if sh.faction_id == pl_fac else ENEMY)))
			continue
		_vis_ipos[i] = ip
		_vis_screen[i] = p
		var order := Vector2(-1.0 if is_t else ip.distance_squared_to(cp), i)
		if split and not is_t and (sh.faction_id == pl_fac or sh.derelict):
			_vis_support.append(order)
		else:
			_vis_order.append(order)
	var visible_count := _vis_order.size() + _vis_support.size()
	if visible_count == 0:
		return
	_vis_order.sort()
	_vis_support.sort()

	var px_per_m := sy * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var from := _ipos(pl)
	var half_scr := size * 0.5
	_label_rects.clear()
	# The overlay draws after the world. Reserve space for incoming
	# reports even on the first frame of a new alert.
	var rows := 0
	for j in range(_log.size() - 1, maxi(-1, _log.size() - 5), -1):
		if _now() - float(_log[j][2]) > 9.0:
			break
		rows += maxi(1, _ensure_log_lines(_log[j]).size())
	if rows > 0:
		_label_rects.append(Rect2(10, _log_top() - 16, REPORT_WIDTH + 12, rows * 19 + 2))
	# Leave the sight, flight data and stacked action prompts readable.
	var sight := Rect2(half_scr - Vector2(170.0, 64.0), Vector2(340.0, 232.0))
	var ship_rect := Rect2()
	if not is_obs:
		_label_rects.append(sight)
		if cfwd.dot(from - cp) > 0.0:
			var center := cam.unproject_position(from)
			var extent := clampf(pl.radius * px_per_m / maxf(from.distance_to(cp), 0.01), 40.0, sy * 0.18)
			ship_rect = Rect2(center, Vector2.ZERO).grow(extent)
			_label_rects.append(ship_rect)
	for rects: Array[Rect2] in _occupied.values():
		_label_rects.append_array(rects)

	_brk_0.clear()
	_brk_1.clear()
	_brk_n.clear()
	var col0 := _fac_colors[0] if is_obs else (FRIEND if pl_fac == 0 else ENEMY)
	var col1 := _fac_colors[1] if is_obs else (FRIEND if pl_fac == 1 else ENEMY)
	var density := clampf((n_ships - 30.0) / 90.0, 0.0, 1.0)
	var labels_drawn := 0
	var labels_tried := 0
	var show_net_tags := not is_obs and pl.pdc_mode == Ship.PdcMode.NET_AUTO and pl.pdc_net_node != null
	var net_cmd_ship: Ship = pl.pdc_net_node.cmd_ship if show_net_tags else null
	var net_vip_ship: Ship = pl.pdc_net_node.primary_vip if show_net_tags else null
	var pl_rg: Railgun = HudDock.primary_railgun(pl) if not pl.railguns.is_empty() else null

	# Alternate the nearest contacts from each fleet. Keep the tracked
	# ship first and use every remaining slot when one list runs out.
	var primary := 0
	var support := 0
	for i in visible_count:
		var idx: int
		if primary < _vis_order.size() and (primary <= support or support == _vis_support.size()):
			idx = int(_vis_order[primary].y)
			primary += 1
		else:
			idx = int(_vis_support[support].y)
			support += 1
		var sh: Ship = ships[idx]
		var ip := _vis_ipos[idx]
		var p := _vis_screen[idx]
		var is_t := sh == tgt
		var dist_cam := sqrt(maxf(ip.distance_squared_to(cp), 1e-6))
		var r := maxf(sh.radius * 0.8 * px_per_m / dist_cam, 10.0 if is_t else 10.0 - 3.0 * density)
		var c := r * 0.4
		var px := p.x
		var py := p.y
		var x0 := px - r
		var x1 := px + r
		var y0 := py - r
		var y1 := py + r

		if is_t:
			var col := NEUTRAL if sh.derelict else (col0 if sh.faction_id == 0 else col1)
			var b := _brk_t
			b[0] = Vector2(x0, y0); b[1] = Vector2(x0 + c, y0)
			b[2] = Vector2(x0, y0); b[3] = Vector2(x0, y0 + c)
			b[4] = Vector2(x1, y0); b[5] = Vector2(x1 - c, y0)
			b[6] = Vector2(x1, y0); b[7] = Vector2(x1, y0 + c)
			b[8] = Vector2(x0, y1); b[9] = Vector2(x0 + c, y1)
			b[10] = Vector2(x0, y1); b[11] = Vector2(x0, y1 - c)
			b[12] = Vector2(x1, y1); b[13] = Vector2(x1 - c, y1)
			b[14] = Vector2(x1, y1); b[15] = Vector2(x1, y1 - c)
			_ci.draw_multiline(b, col, 2.0)
			# Compact condition bar right under the locked target bracket.
			var cond_f := sh.condition()
			var bar_w := maxf(r * 2.0, 52.0)
			var bar_x := clampf(px - bar_w * 0.5, 6.0, sx - bar_w - 6.0)
			var bar_y := minf(y1 + 4.0, sy - 22.0)
			var bar_col: Color = STATE_COLORS[0] if cond_f > 0.6 else (STATE_COLORS[1] if cond_f > 0.3 else STATE_COLORS[3])
			_ci.draw_rect(Rect2(bar_x - 1.0, bar_y - 1.0, bar_w + 2.0, 6.0), Color(0.01, 0.02, 0.03, 0.72))
			_bar(Rect2(bar_x, bar_y, bar_w, 4.0), cond_f, bar_col)
		else:
			var buf := _brk_n if sh.derelict else (_brk_0 if sh.faction_id == 0 else _brk_1)
			buf.append(Vector2(x0, y0)); buf.append(Vector2(x0 + c, y0))
			buf.append(Vector2(x0, y0)); buf.append(Vector2(x0, y0 + c))
			buf.append(Vector2(x1, y0)); buf.append(Vector2(x1 - c, y0))
			buf.append(Vector2(x1, y0)); buf.append(Vector2(x1, y0 + c))
			buf.append(Vector2(x0, y1)); buf.append(Vector2(x0 + c, y1))
			buf.append(Vector2(x0, y1)); buf.append(Vector2(x0, y1 - c))
			buf.append(Vector2(x1, y1)); buf.append(Vector2(x1 - c, y1))
			buf.append(Vector2(x1, y1)); buf.append(Vector2(x1, y1 - c))

		# Subtle CMD / VIP badge on friendly local command ship & active PDC network VIP.
		if show_net_tags and sh.faction_id == pl_fac and not sh.derelict and (sh == net_cmd_ship or sh == net_vip_ship):
			var is_cmd := sh == net_cmd_ship
			var is_vip := sh == net_vip_ship
			var ntag := "CMD·VIP" if (is_cmd and is_vip) else ("CMD" if is_cmd else "VIP")
			var ncol := Color(0.98, 0.84, 0.32, 0.95) if is_vip else Color(0.38, 0.96, 0.84, 0.95)
			var ntw := 48.0 if (is_cmd and is_vip) else 30.0
			var nr := Rect2(clampf(px - ntw * 0.5, 4.0, sx - ntw - 4.0), maxf(y0 - 17.0, 4.0), ntw, 13.0)
			_ci.draw_rect(nr, Color(0.015, 0.028, 0.042, 0.72))
			_ci.draw_rect(nr, Color(ncol, 0.75), false, 1.0)
			_txt(Vector2(nr.position.x, nr.position.y + 10.5), ntag, 9, ncol, HORIZONTAL_ALIGNMENT_CENTER, ntw)

		# Cap text declutter to nearest/prioritized ships so crowded 50v50 clusters stay fast & clean.
		if not is_t and (labels_drawn >= MAX_WORLD_LABELS or labels_tried >= MAX_WORLD_LABEL_TRIES):
			continue
		labels_tried += 1
		var dist_m := from.distance_to(ip)
		var dist_km := dist_m * 0.001
		var fs := 15 if is_t else 13
		var name_tl := _get_tl(sh.ship_name, fs)
		var name_w := name_tl.get_line_width()
		var lw := name_w
		if is_t:
			lw += _km2_w_15 if dist_km >= 10.0 else _km1_w_15
			if sh.derelict:
				lw += _derelict_w_15
		else:
			lw += _km2_w_13 if dist_km >= 10.0 else _km1_w_13
			if sh.derelict:
				lw += _derelict_w_13
		var extra_w := 52.0 if is_t and not sh.derelict else 0.0
		var lx := clampf(px - r, 6.0, sx - lw - extra_w - 6.0)
		var ly_bot := minf(py + r + (22.0 if is_t else 15.0), sy - 6.0)
		var lr := Rect2(lx, ly_bot - fs, lw + extra_w, fs + 3)
		if is_t and not is_obs and sight.intersects(lr):
			ly_bot = sight.position.y - 9.0 if py <= half_scr.y + 48.0 else sight.end.y + fs + 4.0
			lr.position.y = ly_bot - fs
		if is_t and ship_rect.intersects(lr):
			# Keep the tracked name on the same side as its bracket if possible.
			var on_right := ship_rect.end.x + 8.0
			var on_left := ship_rect.position.x - lr.size.x - 8.0
			lx = on_right if (px > half_scr.x or on_left < 6.0) and on_right + lr.size.x <= sx - 6.0 else on_left
			lr.position.x = clampf(lx, 6.0, sx - lr.size.x - 6.0)
			lx = lr.position.x
		if not _claim_rect(_label_rects, lr):
			# Try above the brackets before dropping an identified contact.
			if not split or is_t or y0 < fs + 10.0:
				continue
			ly_bot = y0 - 5.0
			lr.position.y = ly_bot - fs
			if not _claim_rect(_label_rects, lr):
				continue
		labels_drawn += 1
		var col := NEUTRAL if sh.derelict else (col0 if sh.faction_id == 0 else col1)
		if not is_t and not is_obs and sh.faction_id == pl_fac:
			col = Color(col.r, col.g, col.b, 0.68)
		if split:
			# Keep the text legible against a sunlit hull or a crossing trail.
			_ci.draw_rect(lr.grow(1.0), Color(0.005, 0.012, 0.022, 0.66))
		var asc := name_tl.get_line_ascent()
		var sh_col := Color(0.0, 0.0, 0.0, col.a * 0.80)
		name_tl.draw(_ci_rid, Vector2(lx + 1.0, ly_bot - asc + 1.0), sh_col)
		name_tl.draw(_ci_rid, Vector2(lx, ly_bot - asc), col)
		var km_tl := _get_tl("  %.1f km" % dist_km, fs)
		var km_y := ly_bot - km_tl.get_line_ascent()
		km_tl.draw(_ci_rid, Vector2(lx + name_w + 1.0, km_y + 1.0), sh_col)
		km_tl.draw(_ci_rid, Vector2(lx + name_w, km_y), col)
		var tail_x := lx + name_w + km_tl.get_line_width()
		if sh.derelict:
			var d_tl := _get_tl("  [DERELICT]", fs)
			var dy := ly_bot - d_tl.get_line_ascent()
			d_tl.draw(_ci_rid, Vector2(tail_x + 1.0, dy + 1.0), sh_col)
			d_tl.draw(_ci_rid, Vector2(tail_x, dy), col)
			tail_x += d_tl.get_line_width()
		if is_t and not sh.derelict:
			var band := "LONG"
			var bcol := DIM
			if dist_m <= PDC.RANGE_SHIP:
				band = "PDC"
				bcol = Color(0.42, 0.96, 0.62)
			elif pl_rg != null and dist_m <= pl_rg.max_range:
				band = "RAIL"
				bcol = Color(0.45, 0.92, 1.0)
			elif dist_m <= 55000.0:
				band = "TORP"
				bcol = Color(1.0, 0.78, 0.30)
			var br_tag := Rect2(tail_x + 7.0, ly_bot - 14.0, 42.0, 17.0)
			_ci.draw_rect(br_tag, Color(0.015, 0.024, 0.038, 0.76))
			_ci.draw_rect(br_tag, Color(bcol, 0.24))
			_ci.draw_rect(br_tag, Color(bcol, 0.80), false, 1.0)
			_txt(Vector2(br_tag.position.x, ly_bot - 2.0), band, 11, bcol, HORIZONTAL_ALIGNMENT_CENTER, 42.0)

	if not _brk_0.is_empty():
		_ci.draw_multiline(_brk_0, Color(col0, 1.0 - 0.32 * density), 1.2)
	if not _brk_1.is_empty():
		_ci.draw_multiline(_brk_1, Color(col1, 1.0 - 0.32 * density), 1.2)
	if not _brk_n.is_empty():
		_ci.draw_multiline(_brk_n, Color(NEUTRAL, 1.0 - 0.32 * density), 1.2)


func _edge_arrow(cam: Camera3D, world: Vector3, col: Color) -> void:
	var local := cam.global_transform.affine_inverse() * world
	var dir := Vector2(local.x, -local.y).normalized()
	var ctr := size * 0.5
	var p := ctr + dir * (minf(size.x, size.y) * 0.42)
	var perp := Vector2(-dir.y, dir.x)
	_edge_tri[0] = p + dir * 14.0
	_edge_tri[1] = p + perp * 8.0
	_edge_tri[2] = p - perp * 8.0
	_ci.draw_colored_polygon(_edge_tri, col)


func _draw_torpedoes(cam: Camera3D, pl: Ship) -> void:
	var torps: Array = battle.torpedoes
	var tn := torps.size()
	if tn == 0:
		return
	var cp := cam.global_position
	var cfwd := -cam.global_basis.z
	var frac := Engine.get_physics_interpolation_fraction()
	if battle.observer:
		if not _trp_nat_checked:
			_trp_nat_checked = true
			_trp_nat_ok = OS.get_environment("FLIP_NO_NATIVE") != "1" \
				and ClassDB.class_exists(&"FleetBroadphase") \
				and ClassDB.class_has_method(&"FleetBroadphase", &"hud_torp_markers") \
				and ClassDB.class_has_method(&"FleetBroadphase", &"hud_get_trp")
		if _trp_nat_ok and RenderLod._lod_has_torp_nat \
				and RenderLod._last_battle_id == battle.get_instance_id() \
				and RenderLod._lod_last_torp_pf == Engine.get_physics_frames() \
				and RenderLod._lod_torp_synced_n == tn:
			var cnts_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"hud_torp_markers",
				cp, cam.global_basis.x, cam.global_basis.y, cfwd, size.x, size.y, cam.fov, frac)
			if cnts_v is PackedInt32Array and (cnts_v as PackedInt32Array).size() == 4:
				var cnts: PackedInt32Array = cnts_v
				if cnts[0] > 0:
					_ci.draw_multiline(ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_trp", 0), Color(_fac_colors[0], 0.9), 1.5)
				if cnts[1] > 0:
					_ci.draw_multiline(ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_trp", 1), Color(_fac_colors[0], 0.5), 1.5)
				if cnts[2] > 0:
					_ci.draw_multiline(ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_trp", 2), Color(_fac_colors[1], 0.9), 1.5)
				if cnts[3] > 0:
					_ci.draw_multiline(ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_trp", 3), Color(_fac_colors[1], 0.5), 1.5)
				return
		var sx := size.x + 12.0
		var sy := size.y + 12.0
		_trp_0.clear()
		_trp_1.clear()
		_trp_2.clear()
		_trp_3.clear()
		for t in torps:
			var tp: Torpedo = t
			if not tp.alive or cfwd.dot(tp.sim_pos - cp) <= 0.0:
				continue
			var ip := tp.prev_position.lerp(tp.sim_pos, frac)
			if cfwd.dot(ip - cp) <= 0.0:
				continue
			var p := cam.unproject_position(ip)
			if p.x < -12.0 or p.x > sx or p.y < -12.0 or p.y > sy:
				continue
			var buf := (_trp_1 if tp.lost_lock > 0.0 else _trp_0) if tp.faction_id == 0 else (_trp_3 if tp.lost_lock > 0.0 else _trp_2)
			var top := Vector2(p.x, p.y - 4.0)
			var right := Vector2(p.x + 4.0, p.y)
			var bot := Vector2(p.x, p.y + 4.0)
			var left := Vector2(p.x - 4.0, p.y)
			buf.append(top); buf.append(right)
			buf.append(right); buf.append(bot)
			buf.append(bot); buf.append(left)
			buf.append(left); buf.append(top)
		if not _trp_0.is_empty():
			_ci.draw_multiline(_trp_0, Color(_fac_colors[0], 0.9), 1.5)
		if not _trp_1.is_empty():
			_ci.draw_multiline(_trp_1, Color(_fac_colors[0], 0.5), 1.5)
		if not _trp_2.is_empty():
			_ci.draw_multiline(_trp_2, Color(_fac_colors[1], 0.9), 1.5)
		if not _trp_3.is_empty():
			_ci.draw_multiline(_trp_3, Color(_fac_colors[1], 0.5), 1.5)
	else:
		var sx := size.x + 12.0
		var sy := size.y + 12.0
		_trp_0.clear()
		_trp_1.clear()
		_trp_2.clear()
		var pl_fac := pl.faction_id
		for t in torps:
			var tp: Torpedo = t
			if not tp.alive or cfwd.dot(tp.sim_pos - cp) <= 0.0:
				continue
			var ip := tp.prev_position.lerp(tp.sim_pos, frac)
			if cfwd.dot(ip - cp) <= 0.0:
				continue
			var p := cam.unproject_position(ip)
			if p.x < -12.0 or p.x > sx or p.y < -12.0 or p.y > sy:
				continue
			if tp.faction_id != pl_fac:
				var at_me := tp.target == pl
				var s := 7.0 if at_me else 5.0
				var buf := _trp_2 if tp.lost_lock > 0.0 else (_trp_0 if at_me else _trp_1)
				var top := Vector2(p.x, p.y - s)
				var right := Vector2(p.x + s, p.y)
				var bot := Vector2(p.x, p.y + s)
				var left := Vector2(p.x - s, p.y)
				buf.append(top); buf.append(right)
				buf.append(right); buf.append(bot)
				buf.append(bot); buf.append(left)
				buf.append(left); buf.append(top)
			else:
				_ci.draw_circle(p, 2.5, Color(0.4, 0.85, 1.0, 0.9))
		if not _trp_0.is_empty():
			_ci.draw_multiline(_trp_0, Color(1.0, 0.2, 0.15), 1.5)
		if not _trp_1.is_empty():
			_ci.draw_multiline(_trp_1, Color(1.0, 0.55, 0.3, 0.8), 1.5)
		if not _trp_2.is_empty():
			_ci.draw_multiline(_trp_2, Color(0.7, 0.7, 0.7, 0.6), 1.5)


func _draw_crosshair(cam: Camera3D, pl: Ship) -> void:
	var ctl: PlayerController = battle.controller
	var far := 60000.0
	var aim := -ctl.aim_basis.z
	var ap: Variant = _proj(cam, cam.global_position + aim * far)
	var rg: Railgun = pl.railguns[0] if not pl.railguns.is_empty() else null
	if ap != null:
		var p: Vector2 = ap
		_ci.draw_arc(p, 16, 0, TAU, 32, Color(1, 1, 1, 0.55), 1.2)
		if rg != null:
			var ch := rg.charge
			var cc := Color(0.5, 0.85, 1.0) if ch >= 1.0 else Color(0.9, 0.7, 0.3)
			_ci.draw_arc(p, 21, -PI * 0.5, -PI * 0.5 + TAU * ch, 40, cc, 2.5)
	# Nose (where a keel railgun points)
	var np: Variant = _proj(cam, _ipos(pl) + pl.forward() * far)
	if np != null:
		var p: Vector2 = np
		var c := Color(0.6, 1.0, 0.7, 0.9)
		_ci.draw_line(p + Vector2(-10, 0), p + Vector2(-4, 0), c, 1.5)
		_ci.draw_line(p + Vector2(10, 0), p + Vector2(4, 0), c, 1.5)
		_ci.draw_line(p + Vector2(0, -10), p + Vector2(0, -4), c, 1.5)
		_ci.draw_line(p + Vector2(0, 10), p + Vector2(0, 4), c, 1.5)
		_ci.draw_circle(p, 1.5, c)
	# Turret barrels
	for r in pl.railguns:
		if r.kind != "turret":
			continue
		var tp: Variant = _proj(cam, r.muzzle_world() + r.world_dir() * far)
		if tp != null:
			_ci.draw_arc(tp, 6, 0, TAU, 12, Color(0.5, 0.85, 1.0, 0.8) if r.ready_to_fire() else Color(0.9, 0.6, 0.3, 0.7), 1.5)
	# Lead pip
	if rg != null and pl.target != null and not pl.target.is_out():
		var lp := ctl.lead_point(rg)
		if lp != Vector3.INF:
			var pp: Variant = _proj(cam, lp)
			if pp != null and Rect2(Vector2.ZERO, size).grow(200).has_point(pp):
				var p: Vector2 = pp
				var c := Color(1.0, 0.9, 0.3)
				var pts := PackedVector2Array([p + Vector2(0, -8), p + Vector2(8, 0), p + Vector2(0, 8), p + Vector2(-8, 0)])
				if rg.ready_to_fire():
					_ci.draw_colored_polygon(pts, Color(c, 0.35))
				pts.append(pts[0])
				_ci.draw_polyline(pts, c, 1.5)
				var tp: Variant = _proj(cam, pl.target.global_position)
				if tp != null:
					_ci.draw_line(p, tp, Color(c, 0.3), 1.0)
	# Velocity markers relative to target (or absolute)
	var ref := pl.target.velocity if pl.target != null and not pl.target.is_out() else Vector3.ZERO
	var vrel := pl.velocity - ref
	if vrel.length() > 1.0:
		var pro: Variant = _proj(cam, _ipos(pl) + vrel.normalized() * far)
		if pro != null:
			var p: Vector2 = pro
			var c := Color(0.75, 1.0, 0.4, 0.85)
			_ci.draw_arc(p, 7, 0, TAU, 16, c, 1.5)
			_ci.draw_line(p + Vector2(0, -7), p + Vector2(0, -13), c, 1.5)
			_ci.draw_line(p + Vector2(7, 0), p + Vector2(13, 0), c, 1.5)
			_ci.draw_line(p + Vector2(-7, 0), p + Vector2(-13, 0), c, 1.5)
		var retro: Variant = _proj(cam, _ipos(pl) - vrel.normalized() * far)
		if retro != null:
			var p: Vector2 = retro
			var c := Color(0.75, 1.0, 0.4, 0.85)
			_ci.draw_arc(p, 7, 0, TAU, 16, c, 1.5)
			_ci.draw_line(p + Vector2(-5, -5), p + Vector2(5, 5), c, 1.5)
			_ci.draw_line(p + Vector2(-5, 5), p + Vector2(5, -5), c, 1.5)


## Where the fleet commander wants the player's ship to be.
func _draw_order_marker(cam: Camera3D, pl: Ship) -> void:
	if pl.ai == null or pl.ai.commander == null:
		return
	var g: Dictionary = pl.ai._movement_goal()
	var gp: Vector3 = g.pos
	var d := gp.distance_to(pl.position)
	if d < 800.0:
		return
	var c := Color(0.55, 0.85, 1.0, 0.58)
	var sp: Variant = _proj(cam, gp)
	if sp == null or not Rect2(Vector2.ZERO, size).has_point(sp):
		_edge_arrow(cam, gp, Color(c, 0.42))
		return
	var p: Vector2 = sp
	var ctr := size * 0.5
	var in_ret_zone := absf(p.x - ctr.x) < 165.0 and absf(p.y - ctr.y) < 68.0
	var dc := Color(c.r, c.g, c.b, 0.38 if in_ret_zone else c.a)
	_ci.draw_polyline(PackedVector2Array([p + Vector2(0, -7), p + Vector2(7, 0), p + Vector2(0, 7), p + Vector2(-7, 0), p + Vector2(0, -7)]), dc, 1.1)
	_ci.draw_circle(p, 1.8, dc)
	if not in_ret_zone and d > 3500.0:
		_txt_sh_raw(p + Vector2(10, 4), "ORDER %.1f km" % (d / 1000.0), 10, Color(c, 0.72))


func _draw_sys_stat(x: float, y: float, label: String, v: float, column_width := 0.0) -> void:
	var vc := clampf(v, 0.0, 1.0)
	var c: Color = STATE_COLORS[0] if vc > 0.85 else (STATE_COLORS[1] if vc > 0.6 else (STATE_COLORS[2] if vc > 0.0 else STATE_COLORS[3]))
	if column_width > 0.0:
		_txt(Vector2(x, y), label, 12, TEXT, HORIZONTAL_ALIGNMENT_CENTER, column_width)
		_txt(Vector2(x, y + 15), "%d%%" % int(round(vc * 100.0)), 14, c, HORIZONTAL_ALIGNMENT_CENTER, column_width)
	else:
		_txt(Vector2(x, y), "%s %d%%" % [label, int(round(vc * 100.0))], 12, c)


func _draw_ship_panel(pl: Ship) -> void:
	# Active player flight: show sleek, non-redundant Ship & Hull card matched to the center dock height.
	# Stays steady when opening X-Ray / Map / Help overlays; observer / spectate / derelict shows full telemetry.
	var player_hud: bool = not bool(battle.observer) and pl == battle.player and pl.alive and not pl.derelict
	if player_hud:
		var ph := 112.0
		var pw := 324.0
		var r := Rect2(16.0, size.y - 16.0 - ph, pw, ph)
		_panel(r)
		var x := r.position.x + 12.0
		var iw := pw - 24.0
		var y := r.position.y + 22.0
		var fc: Color = _fac_colors[pl.faction_id]
		_txt(Vector2(x, y), _fit(pl.ship_name.to_upper(), 184.0, 17), 17, fc)
		var has_ref := pl.target != null and not pl.target.is_out()
		var vrel := (pl.velocity - pl.target.velocity).length() if has_ref else pl.velocity.length()
		_txt_raw(Vector2(x, y), "%s %d m/s" % ["REL" if has_ref else "SPD", int(vrel)], 13, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, iw)
		_txt(Vector2(x, y + 16.0), _fit(pl.def.class_name, iw, 12), 12, DIM)
		y += 34.0
		var step_x := iw / 5.0
		_draw_sys_stat(x, y, "DRV", pl.module_eff("drive") * pl.thrust_left if pl.mod.drive.functional() else 0.0, step_x)
		_draw_sys_stat(x + step_x, y, "PWR", pl.power(), step_x)
		_draw_sys_stat(x + step_x * 2.0, y, "RCS", (pl.module_eff("rcs_fore") + pl.module_eff("rcs_aft")) * 0.5, step_x)
		_draw_sys_stat(x + step_x * 3.0, y, "SNS", pl.module_eff("sensors"), step_x)
		_draw_sys_stat(x + step_x * 4.0, y, "ECM", pl.ecm_strength() / maxf(float(pl.def.get("ecm", 0.5)), 0.01), step_x)
		y += 37.0
		var hf := pl.condition()
		var hcol: Color = STATE_COLORS[0] if hf > 0.6 else (STATE_COLORS[1] if hf > 0.3 else STATE_COLORS[3])
		_txt(Vector2(x, y), "HULL", 12, DIM)
		CicTheme.draw_segmented_bar(_ci, Rect2(x + 42.0, y - 9.0, iw - 82.0, 10.0), hf, 14, hcol)
		_txt_raw(Vector2(x, y), "%d%%" % int(round(hf * 100.0)), 12, hcol, HORIZONTAL_ALIGNMENT_RIGHT, iw)
		return
	var ctl: PlayerController = battle.controller
	var extra_rg := maxi(0, pl.railguns.size() - 1) * 19.0
	var ph := 256.0 + extra_rg
	var r := Rect2(16, size.y - 16.0 - ph, 340, ph)
	_panel(r)
	var x := r.position.x + 13
	var y := r.position.y + 24
	var fc: Color = _fac_colors[pl.faction_id]
	_txt(Vector2(x, y), pl.ship_name.to_upper(), 19, fc)
	_txt(Vector2(x, y + 18), pl.def.class_name, 13, DIM)
	y += 44
	var has_ref := pl.target != null and not pl.target.is_out()
	var vrel := (pl.velocity - pl.target.velocity).length() if has_ref else pl.velocity.length()
	_txt_raw(Vector2(x, y), "VEL %s  %d m/s" % ["REL TGT" if has_ref else "ABS", int(vrel)], 15)
	y += 22
	var gc := Color(0.5, 0.9, 0.5)
	if pl.g_load > 5.0:
		gc = Color(1.0, 0.8, 0.3)
	if pl.g_load > 9.0:
		gc = Color(1.0, 0.35, 0.3)
	_txt(Vector2(x, y), "ACCEL %.1f g" % pl.g_load, 15, gc)
	CicTheme.draw_segmented_bar(_ci, Rect2(x + 114, y - 11, 100, 10), pl.g_load / maxf(pl.def.max_g, 0.1), 10, gc)
	if pl == battle.player:
		_txt(Vector2(x + 222, y), "SET %.1f g" % ctl.throttle_g, 15, TEXT)
	y += 22
	_txt(Vector2(x, y), "JUICE %s" % ("ON" if pl.juice else "OFF"), 14, Color(0.5, 1.0, 0.8) if pl.juice else DIM)
	var pdc_txt := "PDC FULL AUTO"
	var pdc_col := TEXT
	match pl.pdc_mode:
		Ship.PdcMode.NET_AUTO:
			if pl.pdc_net_node != null:
				var cl: PdcNetwork.Cluster = pl.pdc_net_node
				var tag := "VIP" if cl.custom_vip != null else (cl.policy_short() if cl.cover_policy != "auto" else "")
				pdc_txt = "PDC NET [%s]%s" % [PdcNetwork.short_name(cl.cmd_ship), ("·" + tag) if tag != "" else ""]
				pdc_col = Color(0.45, 0.95, 0.78)
			else:
				pdc_txt = "PDC NET [LOCAL]"
				pdc_col = Color(0.95, 0.78, 0.35)
		Ship.PdcMode.FULL_AUTO:
			pdc_txt = "PDC FULL AUTO"
			pdc_col = TEXT
		Ship.PdcMode.DEFENSIVE:
			pdc_txt = "PDC DEF%s" % (" [NET]" if pl.pdc_net_node != null else "")
			pdc_col = Color(0.55, 0.85, 1.0)
		Ship.PdcMode.MANUAL:
			pdc_txt = "PDC MANUAL"
			pdc_col = Color(0.35, 0.95, 1.0)
	_txt(Vector2(x + 88, y), _fit(pdc_txt, 174.0, 14), 14, pdc_col)
	if pl == battle.player and battle.player_autopilot:
		_txt(Vector2(x + 266, y), "AUTO", 14, Color(0.4, 0.9, 1.0))
	y += 24
	_draw_sys_stat(x, y, "DRV", pl.module_eff("drive") * pl.thrust_left if pl.mod.drive.functional() else 0.0)
	_draw_sys_stat(x + 64.0, y, "PWR", pl.power())
	_draw_sys_stat(x + 128.0, y, "RCS", (pl.module_eff("rcs_fore") + pl.module_eff("rcs_aft")) * 0.5)
	_draw_sys_stat(x + 192.0, y, "SNS", pl.module_eff("sensors"))
	_draw_sys_stat(x + 256.0, y, "ECM", pl.ecm_strength() / maxf(float(pl.def.get("ecm", 0.5)), 0.01))
	y += 24
	for ri in pl.railguns.size():
		var rg: Railgun = pl.railguns[ri]
		var lab := "RAIL" if rg.kind == "keel" else "TUR%d" % (ri + 1)
		var rdy := rg.ready_to_fire()
		var func_ok := rg.module.functional()
		var st := ("READY" if rg.aim_clear() else "MASKED") if rdy else ("OFFLINE" if not func_ok else "CHARGING")
		if rg.slew_locked() and func_ok:
			st = "THRUST LOCK"
		var c := Color(0.5, 0.85, 1.0) if rdy else (STATE_COLORS[3] if not func_ok else Color(0.9, 0.7, 0.3))
		_txt(Vector2(x, y), lab, 14, c)
		CicTheme.draw_segmented_bar(_ci, Rect2(x + 52, y - 10, 120, 10), rg.charge, 10, c)
		_txt(Vector2(x + 182, y), st, 14, c)
		y += 19
	var pdc_ok := pl.functional_pdc_count()
	var ammo := 0
	for p in pl.pdcs:
		ammo += p.ammo
	_txt(Vector2(x, y), "TORPEDOES %d/%d   PDCs %d/%d (%d rds)" % [pl.torpedoes_left, pl.torpedoes_max, pdc_ok, pl.pdcs.size(), ammo], 14, TEXT)
	y += 22
	_txt(Vector2(x, y), "COND", 14, TEXT)
	var hf := pl.condition()
	CicTheme.draw_segmented_bar(_ci, Rect2(x + 52, y - 10, 260, 11), hf, 16, STATE_COLORS[0] if hf > 0.6 else (STATE_COLORS[1] if hf > 0.3 else STATE_COLORS[3]))


func _draw_crew_panel(pl: Ship) -> void:
	_crew_ui.draw_crew_panel(self, pl)


func _target_rect() -> Rect2:
	return Rect2(size.x - 340, 268, 324, 182)


# The range and closing speed change with every frame. Draw them with
# the sight, leaving the more expensive schematic at the status rate.
func _draw_target_motion(pl: Ship) -> void:
	var t := pl.target
	if t == null or t != _last_status_target or not t.alive:
		return
	var r := _target_rect()
	var x := r.position.x + 13.0
	var iw := r.size.x - 26.0
	var rel := t.position - pl.position
	var d := rel.length()
	var closing := -((t.velocity - pl.velocity).dot(rel) / d) if d > 1.0 else 0.0
	var cls_col := Color(1.0, 0.72, 0.30) if closing > 150.0 else (Color(0.65, 0.85, 1.0) if closing >= -20.0 else DIM)
	_txt_raw(Vector2(x, r.position.y + 21.0), "%.1f km" % (d * 0.001), 15, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, iw)
	_txt_raw(Vector2(x, r.position.y + 38.0), "CLS %+d m/s" % int(closing), 13, cls_col, HORIZONTAL_ALIGNMENT_RIGHT, iw)


func _draw_target_panel(pl: Ship) -> void:
	var t := pl.target
	if t == null or not t.alive:
		return
	var r := _target_rect()
	_panel(r)
	var col := _side_color(t.faction_id, pl)
	var x := r.position.x + 13.0
	var iw := r.size.x - 26.0
	_txt(Vector2(x, r.position.y + 21.0), _fit(t.ship_name.to_upper(), 218.0, 17), 17, col)
	var model: String = t.def.class_name
	if _str_width(model, 13) > 178.0:
		model = model.replace("-class ", " ")
	_txt(Vector2(x, r.position.y + 38.0), _fit(model, 178.0, 13), 13, DIM)

	# Condition Bar (segmented military bar).
	var hf := t.condition()
	CicTheme.draw_segmented_bar(_ci, Rect2(x, r.position.y + 45.0, iw, 7.0), hf, 16, STATE_COLORS[0] if hf > 0.6 else (STATE_COLORS[1] if hf > 0.3 else STATE_COLORS[3]))

	# Compact Combat Intel Row: Active Weapons (RG / PDC) + Targeted Subsystem.
	var rg_ok := 0
	var rg_tot := t.railguns.size()
	for rg in t.railguns:
		if rg.module.functional():
			rg_ok += 1
	var pdc_ok := t.functional_pdc_count()
	var pdc_tot := t.pdcs.size()
	var wpn_txt := ("RG %d/%d · PDC %d/%d" % [rg_ok, rg_tot, pdc_ok, pdc_tot]) if rg_tot > 0 else ("PDC %d/%d · TRP %d" % [pdc_ok, pdc_tot, t.torpedoes_left])
	var wpn_col := TEXT if (rg_ok > 0 or pdc_ok > 0) else STATE_COLORS[3]
	_txt_raw(Vector2(x, r.position.y + 66.0), wpn_txt, 12, wpn_col)

	var sub_txt := "AIM: AUTO"
	var sub_col := DIM
	var target_mod: ShipModule = null
	var target_local := Vector3.INF
	var fc := HudDock.get_fire_control(battle.controller)
	var used_fc := false
	if fc != null and fc.has_method(&"target_intel"):
		var intel: Variant = fc.call(&"target_intel", pl, t)
		if intel is Dictionary:
			var idict: Dictionary = intel
			var sn: String = str(idict.get("subsys_name", "AUTO"))
			var sf: float = float(idict.get("subsys_hp_frac", -1.0))
			var smv: Variant = idict.get("subsys_module", null)
			if smv is ShipModule:
				target_mod = smv as ShipModule
			var slv: Variant = idict.get("subsys_local_pos", Vector3.INF)
			if slv is Vector3:
				target_local = slv as Vector3
			if sn.to_upper() != "AUTO" and not sn.is_empty():
				sub_txt = ("AIM: %s %d%%" % [sn.to_upper(), int(round(sf * 100.0))]) if sf >= 0.0 else ("AIM: %s" % sn.to_upper())
				sub_col = Color(1.0, 0.78, 0.32) if sf > 0.35 else (STATE_COLORS[3] if sf >= 0.0 else Color(0.55, 0.90, 1.0))
				used_fc = true
	var sub := HudDock.get_target_subsystem(pl)
	if sub != "auto" and target_mod == null and target_local == Vector3.INF:
		target_mod = t.subsystem_module(sub)
		if target_mod == null:
			target_local = t.area_aim_local(sub, pl.target_aim_local, pl.target_has_custom_aim)
		if target_mod == null and target_local == Vector3.INF:
			target_mod = _best_subsys_module(t, sub)
	if not used_fc and sub != "auto":
		if target_mod != null:
			var mf := clampf(target_mod.frac(), 0.0, 1.0)
			sub_txt = "AIM: %s %d%%" % [sub.to_upper(), int(round(mf * 100.0))]
			sub_col = STATE_COLORS[0] if mf > 0.65 else (STATE_COLORS[1] if mf > 0.3 else STATE_COLORS[3])
		elif target_local != Vector3.INF:
			var lbl := pl.target_aim_label if (sub == "custom" and not pl.target_aim_label.is_empty()) else sub.to_upper()
			sub_txt = "AIM: %s" % lbl
			sub_col = Color(0.55, 0.90, 1.0)
		else:
			sub_txt = "AIM: %s OUT" % sub.to_upper()
			sub_col = STATE_COLORS[3]
	_txt_raw(Vector2(x, r.position.y + 66.0), sub_txt, 12, sub_col, HORIZONTAL_ALIGNMENT_RIGHT, iw)

	# Sensor-derived damage schematic with pulsing highlight on targeted subsystem or hull area.
	_schematic(t, Rect2(x, r.position.y + 74.0, iw, 98.0), "side", pl.sensor_quality() > 0.5, target_mod, target_local)


func _best_subsys_module(t: Ship, sub: String) -> ShipModule:
	var best: ShipModule = null
	for m in t.modules:
		var matches := false
		match sub:
			"reactor":
				matches = m.type == "reactor"
			"drive":
				matches = m.type == "drive"
			"weapons":
				matches = m.type == "railgun" or m.type == "pdc" or m.type == "magazine"
			"cic":
				matches = m.type == "cic" or m.type == "sensors"
		if not matches:
			continue
		if best == null or (m.functional() and not best.functional()) or (m.functional() == best.functional() and m.hp > best.hp):
			best = m
	return best


func _schematic(s: Ship, r: Rect2, view: String, detail := true, highlight_mod: ShipModule = null, highlight_local := Vector3.INF) -> void:
	var L := s.length * 1.15
	var is_side := view == "side"
	var hmax := 1.0
	var hull_boxes := s.hull_boxes
	if is_side:
		for b in hull_boxes:
			hmax = maxf(hmax, maxf(absf(b.position.y), absf(b.end.y)))
	else:
		for b in hull_boxes:
			hmax = maxf(hmax, maxf(absf(b.position.x), absf(b.end.x)))
	var sc := minf(r.size.x / L, r.size.y / (hmax * 2.3))
	var cx := r.position.x + r.size.x * 0.5
	var cy := r.position.y + r.size.y * 0.5
	var btime: float = battle.time
	var now_t := _now()
	var pal: Dictionary = HudTactical.palette(_cur_ship)
	for b in hull_boxes:
		var bp := b.position
		var be := b.end
		var ax0 := cx + bp.z * sc
		var ay0 := cy - (bp.y if is_side else bp.x) * sc
		var ax1 := cx + be.z * sc
		var ay1 := cy - (be.y if is_side else be.x) * sc
		var rr := Rect2(minf(ax0, ax1), minf(ay0, ay1), absf(ax1 - ax0), absf(ay1 - ay0))
		_ci.draw_rect(rr, Color(0.5, 0.65, 0.8, 0.12))
		_ci.draw_rect(rr, Color(0.5, 0.65, 0.8, 0.35), false, 1.0)
	if not detail:
		return
	# Missing hull chunks (exposed armor cavities).
	if s.structure != null and s.structure.has_lost_chunks():
		var chunks: Array = s.structure.layout.get("chunks", [])
		for ci_idx in s.structure.chunk_state.size():
			if s.structure.chunk_state[ci_idx] == ShipStructure.CHUNK_ATTACHED:
				continue
			var ch: Dictionary = chunks[ci_idx]
			if not s.structure.has_section(int(ch.section)):
				continue
			var cb: AABB = ch.aabb
			var ax0 := cx + cb.position.z * sc
			var ay0 := cy - (cb.position.y if is_side else cb.position.x) * sc
			var ax1 := cx + cb.end.z * sc
			var ay1 := cy - (cb.end.y if is_side else cb.end.x) * sc
			var cr := Rect2(minf(ax0, ax1), minf(ay0, ay1), maxf(2.5, absf(ax1 - ax0)), maxf(2.5, absf(ay1 - ay0)))
			_ci.draw_rect(cr, Color(0.95, 0.35, 0.22, 0.24))
			_ci.draw_rect(cr, Color(0.98, 0.45, 0.25, 0.78), false, 1.1)
	for m in s.modules:
		if m.detached:
			continue
		var mp := m.aabb.position
		var me := m.aabb.end
		var ax0 := cx + mp.z * sc
		var ay0 := cy - (mp.y if is_side else mp.x) * sc
		var ax1 := cx + me.z * sc
		var ay1 := cy - (me.y if is_side else me.x) * sc
		var rr := Rect2(minf(ax0, ax1), minf(ay0, ay1), maxf(2.0, absf(ax1 - ax0)), maxf(2.0, absf(ay1 - ay0)))
		var col: Color = STATE_COLORS[m.state()]
		_ci.draw_rect(rr, Color(col, 0.45))
		_ci.draw_rect(rr, Color(col, 0.9), false, 1.0)
		if m == highlight_mod:
			var hpulse := 0.65 + 0.35 * sin(now_t * 8.0)
			var hcol := Color(pal.accent_hi, 0.95 * hpulse)
			var hr := rr.grow(3.0)
			_ci.draw_rect(hr, Color(hcol.r, hcol.g, hcol.b, 0.18 * hpulse))
			_ci.draw_rect(hr, hcol, false, 1.6)
		var since := btime - m.last_hit
		if since < 2.5:
			var pulse := (1.0 - since * 0.4) * (0.6 + 0.4 * sin(since * 18.0))
			_ci.draw_rect(rr.grow(2.0), Color(1, 1, 1, pulse), false, 2.0)
	# Weakened structural joints: where the hull is coming apart.
	for j in s.structure.joints:
		if j.hp >= j.max_hp:
			continue
		var jp := j.region.position
		var je := j.region.end
		var ax0 := cx + jp.z * sc
		var ay0 := cy - (jp.y if is_side else jp.x) * sc
		var ax1 := cx + je.z * sc
		var ay1 := cy - (je.y if is_side else je.x) * sc
		var rr := Rect2(minf(ax0, ax1), minf(ay0, ay1), absf(ax1 - ax0), absf(ay1 - ay0))
		var fr := j.frac()
		var col: Color = STATE_COLORS[0 if fr > 0.75 else (1 if fr > 0.35 else 2)]
		_ci.draw_rect(rr, Color(col, 0.85), false, 1.5)
		var jsince := btime - j.last_hit
		if jsince < 2.5:
			_ci.draw_rect(rr.grow(2.0), Color(1, 1, 1, 1.0 - jsince * 0.4), false, 1.5)
	for c in s.crew:
		var cp := c.pos
		var p := Vector2(cx + cp.z * sc, cy - (cp.y if is_side else cp.x) * sc)
		var col := Color(0.9, 0.95, 1.0)
		if c.hp <= 0.0:
			col = Color(0.9, 0.1, 0.1)
		elif not c.capable():
			col = Color(1.0, 0.55, 0.2)
		_ci.draw_circle(p, 2.5, col)
		var csince := btime - c.last_hit
		if csince < 2.5:
			_ci.draw_arc(p, 5.0, 0, TAU, 10, Color(1, 1, 1, 1.0 - csince * 0.4), 1.5)
	if highlight_local != Vector3.INF and highlight_mod == null:
		var hp := Vector2(cx + highlight_local.z * sc, cy - (highlight_local.y if is_side else highlight_local.x) * sc)
		var hpulse := 0.65 + 0.35 * sin(now_t * 8.5)
		var hcol := Color(pal.cyan, 0.96 * hpulse)
		var hr := 7.0 + 1.5 * hpulse
		_ci.draw_arc(hp, hr, 0.0, TAU, 18, hcol, 1.6)
		_ci.draw_line(hp + Vector2(-hr - 3.0, 0.0), hp + Vector2(-3.0, 0.0), hcol, 1.3)
		_ci.draw_line(hp + Vector2(3.0, 0.0), hp + Vector2(hr + 3.0, 0.0), hcol, 1.3)
		_ci.draw_line(hp + Vector2(0.0, -hr - 3.0), hp + Vector2(0.0, -3.0), hcol, 1.3)
		_ci.draw_line(hp + Vector2(0.0, 3.0), hp + Vector2(0.0, hr + 3.0), hcol, 1.3)


func _draw_xray(pl: Ship) -> void:
	_crew_ui.draw_xray(self, pl)


## Use true distance for the scale decision so rolling the ship cannot
## change zoom. Sample at 2 Hz and require a majority even to hold a zoom.
func _update_radar_range(pl: Ship) -> void:
	var now: float = battle.time
	if _rad_subject == pl and now < _rad_sample_at:
		return
	if _rad_subject != pl:
		_rad_subject = pl
		_rad_range_km = 60
	_rad_sample_at = now + 0.5
	_rad_contacts = 0
	var near12 := 0
	var near24 := 0
	var near36 := 0
	var origin := pl.sim_pos
	for s in battle.ships:
		var sh: Ship = s
		if sh == pl or not sh.alive or _concealed(sh, pl):
			continue
		_rad_contacts += 1
		var d2 := origin.distance_squared_to(sh.sim_pos)
		if d2 <= 36000.0 * 36000.0:
			near36 += 1
			if d2 <= 24000.0 * 24000.0:
				near24 += 1
				if d2 <= 12000.0 * 12000.0:
					near12 += 1

	_rad_range_km = _fleet_radar_scale(_rad_range_km, _rad_contacts, near12, near24, near36)


static func _fleet_radar_scale(current: int, contacts: int, near12: int, near24: int, near36: int) -> int:
	# Enter at 65%, leave below 53%. Use separate fleet-size thresholds too.
	var enter := contacts * 0.65
	var hold := contacts * 0.53
	if contacts < (60 if current == 60 else 50):
		return 60
	elif near12 >= (hold if current == 12 else enter):
		return 12
	elif near24 >= (hold if current <= 24 else enter):
		return 24
	elif near36 >= (hold if current <= 36 else enter):
		return 36
	else:
		return 60


func _draw_radar(pl: Ship) -> void:
	_update_radar_range(pl)
	var R := 105.0
	var r_sq := R * R
	var ctr := Vector2(size.x - 130.0, 135.0)
	var pal: Dictionary = HudTactical.palette(pl)
	var is_unn: bool = bool(pal.get("bezel_double", false))
	var acc: Color = pal.accent
	var bd: Color = pal.border
	_occupy(Rect2(ctr.x - R, ctr.y - R, R * 2.0, R * 2.0 + 22.0))   # with its caption
	_ci.draw_circle(ctr, R, Color(pal.bg, 0.72))
	_ci.draw_arc(ctr, R, 0, TAU, 48, Color(acc, 0.65), 1.4)
	if is_unn:
		# UNN SolCom: double bezel and thirds of the displayed range.
		_ci.draw_arc(ctr, R - 4.0, 0, TAU, 48, Color(bd, 0.42), 1.0)
		_ci.draw_arc(ctr, R * 0.66, 0, TAU, 48, Color(bd, 0.24), 1.0)
		_ci.draw_arc(ctr, R * 0.33, 0, TAU, 36, Color(bd, 0.24), 1.0)
	else:
		# MCRN K-19: cardinal notches and a half-range ring.
		_ci.draw_arc(ctr, R * 0.5, 0, TAU, 48, Color(bd, 0.32), 1.0)
		for k in 4:
			var a := float(k) * PI * 0.5
			var u := Vector2(cos(a), sin(a))
			_ci.draw_line(ctr + u * (R - 7.0), ctr + u * (R + 2.0), Color(pal.corner, 0.85), 1.8)
	_ci.draw_line(Vector2(ctr.x - R + 5.0, ctr.y), Vector2(ctr.x + R - 5.0, ctr.y), Color(bd, 0.22))
	_ci.draw_line(Vector2(ctr.x, ctr.y - R + 5.0), Vector2(ctr.x, ctr.y + R - 5.0), Color(bd, 0.22))
	var rng := _rad_range_km * 1000.0
	var fleet_scope := _rad_range_km < 60 or _rad_contacts >= 60
	var beyond := 0
	var rng_sq := rng * rng
	var sc := R / rng
	var rlbl := Rect2(ctr.x - R, ctr.y + R + 4.0, 96.0, 18.0)
	_ci.draw_rect(rlbl, Color(pal.bg_deep, 0.84))
	_ci.draw_rect(rlbl, Color(bd, 0.60), false, 1.0)
	_txt_sh(Vector2(ctr.x - R + 6.0, ctr.y + R + 17.0), "RADAR %d km" % _rad_range_km, 12, pal.text)

	var vs_pos := pl.sim_pos
	var b := pl.sim_basis
	var bx := b.x
	var by := b.y
	var bz := b.z
	var is_obs: bool = battle.observer
	var pl_fac := pl.faction_id
	var game_obs := Game.observer
	var tgt := pl.target
	var col0 := _fac_colors[0] if is_obs else (FRIEND if pl_fac == 0 else ENEMY)
	var col1 := _fac_colors[1] if is_obs else (FRIEND if pl_fac == 1 else ENEMY)

	_rad_lines_0.clear()
	_rad_lines_1.clear()
	_rad_lines_n.clear()
	_rad_dots_0s.clear()
	_rad_dots_0l.clear()
	_rad_dots_1s.clear()
	_rad_dots_1l.clear()
	_rad_dots_ns.clear()
	_rad_dots_nl.clear()
	# Smaller marks keep neighboring ships distinct at fleet scale.
	var density := clampf((_rad_contacts + 1.0 - 30.0) / 90.0, 0.0, 1.0)
	var target_marker := Vector2.INF
	var bships: Array = battle.ships
	var bsn := bships.size()
	var used_nat_rad := false
	if bsn >= 200 and battle._batch != null and battle._batch.fleet_pose_valid and OS.get_environment("FLIP_NO_NATIVE") != "1":
		if not _rad_native_checked:
			_rad_native_checked = true
			_rad_native_ok = ClassDB.class_has_method(&"FleetBroadphase", &"hud_radar_project")
			_rad_v2_ok = ClassDB.class_has_method(&"FleetBroadphase", &"hud_radar_v2") and ClassDB.class_has_method(&"FleetBroadphase", &"hud_get_rad")
		if _rad_v2_ok and RenderLod._lod_inited_bid == battle.get_instance_id():
			var res_v2: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"hud_radar_v2",
				vs_pos, bx, by, bz, ctr.x, ctr.y, sc, R, 1 if fleet_scope else 0,
				pl.battle_idx, pl_fac, 1 if game_obs else 0,
				tgt.battle_idx if (tgt != null and tgt.battle_idx >= 0) else -1,
				density)
			if res_v2 is PackedFloat32Array and (res_v2 as PackedFloat32Array).size() == 13:
				used_nat_rad = true
				var rv2: PackedFloat32Array = res_v2
				beyond = int(rv2[0])
				if rv2[1] > 0.5:
					target_marker = Vector2(rv2[2], rv2[3])
				if rv2[4] > 0.5: _rad_lines_0 = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 0)
				if rv2[5] > 0.5: _rad_lines_1 = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 1)
				if rv2[6] > 0.5: _rad_lines_n = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 2)
				if rv2[7] > 0.5: _rad_dots_0s = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 3)
				if rv2[8] > 0.5: _rad_dots_0l = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 4)
				if rv2[9] > 0.5: _rad_dots_1s = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 5)
				if rv2[10] > 0.5: _rad_dots_1l = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 6)
				if rv2[11] > 0.5: _rad_dots_ns = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 7)
				if rv2[12] > 0.5: _rad_dots_nl = ClassDB.class_call_static(&"FleetBroadphase", &"hud_get_rad", 8)
		if not used_nat_rad and _rad_native_ok:
			if _rad_sh_flags.size() != bsn:
				_rad_sh_flags.resize(bsn)
				_rad_sh_len.resize(bsn)
				for si in bsn:
					_rad_sh_len[si] = (bships[si] as Ship).length
			for si in bsn:
				var sh: Ship = bships[si]
				var fl := (1 if sh.alive else 0) | (2 if sh.hidden else 0) | (4 if sh.derelict else 0) | (8 if sh.faction_id == 1 else 0)
				_rad_sh_flags[si] = fl
			var res_r: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"hud_radar_project",
				vs_pos, bx, by, bz, ctr.x, ctr.y, sc, R, 1 if fleet_scope else 0,
				pl.battle_idx, pl_fac, 1 if game_obs else 0,
				tgt.battle_idx if (tgt != null and tgt.battle_idx >= 0) else -1,
				density, _rad_sh_flags, _rad_sh_len)
			if res_r is PackedFloat32Array and (res_r as PackedFloat32Array).size() >= 4:
				used_nat_rad = true
				var arr: PackedFloat32Array = res_r
				beyond = int(arr[0])
				if arr[1] > 0.5:
					target_marker = Vector2(arr[2], arr[3])
				var nb := (arr.size() - 4) / 6
				for k in nb:
					var o := 4 + k * 6
					var kd := int(arr[o])
					var p0 := Vector2(arr[o + 1], arr[o + 2])
					var p1 := Vector2(arr[o + 3], arr[o + 4])
					if kd == 0:
						_rad_lines_0.append(p0); _rad_lines_0.append(p1)
					elif kd == 1:
						_rad_lines_1.append(p0); _rad_lines_1.append(p1)
					elif kd == 2:
						_rad_lines_n.append(p0); _rad_lines_n.append(p1)
					else:
						var sz := arr[o + 5]
						var d0 := Vector2(p1.x - sz, p1.y)
						var d1 := Vector2(p1.x + sz, p1.y)
						var is_lg := sz > 1.75
						if kd == 3:
							_rad_lines_0.append(p0); _rad_lines_0.append(p1)
							if is_lg: _rad_dots_0l.append(d0); _rad_dots_0l.append(d1)
							else: _rad_dots_0s.append(d0); _rad_dots_0s.append(d1)
						elif kd == 4:
							_rad_lines_1.append(p0); _rad_lines_1.append(p1)
							if is_lg: _rad_dots_1l.append(d0); _rad_dots_1l.append(d1)
							else: _rad_dots_1s.append(d0); _rad_dots_1s.append(d1)
						else:
							_rad_lines_n.append(p0); _rad_lines_n.append(p1)
							if is_lg: _rad_dots_nl.append(d0); _rad_dots_nl.append(d1)
							else: _rad_dots_ns.append(d0); _rad_dots_ns.append(d1)
	if not used_nat_rad:
		for s in bships:
			var sh: Ship = s
			if not sh.alive:
				continue
			if sh.hidden and sh.faction_id != pl_fac and not game_obs:
				continue
			if sh == pl:
				continue
			var rel := sh.sim_pos - vs_pos
			var px := bx.dot(rel) * sc
			var pz := bz.dot(rel) * sc
			var p2 := px * px + pz * pz
			var col := NEUTRAL if sh.derelict else (col0 if sh.faction_id == 0 else col1)
			if p2 > r_sq:
				if fleet_scope:
					# Bearing only. An altitude stem here would suggest a false position.
					var u := Vector2(px, pz) / sqrt(p2)
					var rim := ctr + u * R
					var r0 := rim - u * 3.0
					var r1 := rim + u * 2.0
					if sh.derelict:
						_rad_lines_n.append(r0); _rad_lines_n.append(r1)
					elif sh.faction_id == 0:
						_rad_lines_0.append(r0); _rad_lines_0.append(r1)
					else:
						_rad_lines_1.append(r0); _rad_lines_1.append(r1)
					if sh == tgt:
						target_marker = rim
					beyond += 1
					continue
				var k := R / sqrt(p2)
				px *= k
				pz *= k
			var h := clampf(-by.dot(rel) * sc, -30.0, 30.0)
			if fleet_scope and px * px + (pz + h) * (pz + h) > r_sq:
				var limit := sqrt(maxf(0.0, r_sq - px * px))
				h = clampf(pz + h, -limit, limit) - pz
			var base_p := Vector2(ctr.x + px, ctr.y + pz)
			var top_p := Vector2(base_p.x, base_p.y + h)
			if sh.derelict:
				_rad_lines_n.append(base_p); _rad_lines_n.append(top_p)
			elif sh.faction_id == 0:
				_rad_lines_0.append(base_p); _rad_lines_0.append(top_p)
			else:
				_rad_lines_1.append(base_p); _rad_lines_1.append(top_p)
			var sz := (2.5 + clampf(sh.length / 120.0, 0.0, 3.0)) * (1.0 - 0.55 * density)
			_ci.draw_rect(Rect2(top_p.x - sz, top_p.y - sz, sz * 2.0, sz * 2.0), col)
			if sh == tgt:
				target_marker = top_p

	if not _rad_lines_0.is_empty():
		_ci.draw_multiline(_rad_lines_0, Color(col0, 0.5 - 0.34 * density), 1.0)
	if not _rad_lines_1.is_empty():
		_ci.draw_multiline(_rad_lines_1, Color(col1, 0.5 - 0.34 * density), 1.0)
	if not _rad_lines_n.is_empty():
		_ci.draw_multiline(_rad_lines_n, Color(NEUTRAL, 0.5 - 0.34 * density), 1.0)
	if used_nat_rad:
		var w_s := 2.8 * (1.0 - 0.55 * density) * 2.0
		var w_l := 4.4 * (1.0 - 0.55 * density) * 2.0
		if not _rad_dots_0s.is_empty(): _ci.draw_multiline(_rad_dots_0s, col0, w_s)
		if not _rad_dots_0l.is_empty(): _ci.draw_multiline(_rad_dots_0l, col0, w_l)
		if not _rad_dots_1s.is_empty(): _ci.draw_multiline(_rad_dots_1s, col1, w_s)
		if not _rad_dots_1l.is_empty(): _ci.draw_multiline(_rad_dots_1l, col1, w_l)
		if not _rad_dots_ns.is_empty(): _ci.draw_multiline(_rad_dots_ns, NEUTRAL, w_s)
		if not _rad_dots_nl.is_empty(): _ci.draw_multiline(_rad_dots_nl, NEUTRAL, w_l)

	if beyond > 0:
		var key := Rect2(rlbl.end.x + 4.0, rlbl.position.y, 110.0, rlbl.size.y)
		_ci.draw_rect(key, Color(pal.bg_deep, 0.84))
		_ci.draw_rect(key, Color(bd, 0.60), false, 1.0)
		_txt_sh(key.position + Vector2(0.0, 13.0), "RIM: %d SHIPS" % beyond, 11, pal.text, HORIZONTAL_ALIGNMENT_CENTER, key.size.x)

	# Preserve the full 60 km torpedo horizon. Clip distant blips to
	# the bezel without a jump when they cross into the linear region.
	var half_mark := 1.3 - 0.45 * density
	_rad_trp_e.clear()
	_rad_trp_f.clear()
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive:
			continue
		var rel := tp.sim_pos - vs_pos
		var lx := bx.dot(rel)
		var lz := bz.dot(rel)
		var d2 := lx * lx + lz * lz
		if d2 > 60000.0 * 60000.0:
			continue
		var scale_px := R / sqrt(d2) if d2 > rng_sq else sc
		var tx := ctr.x + lx * scale_px
		var ty := ctr.y + lz * scale_px
		if tp.faction_id != pl_fac:
			_rad_trp_e.append(Vector2(tx - half_mark, ty))
			_rad_trp_e.append(Vector2(tx + half_mark, ty))
		else:
			_rad_trp_f.append(Vector2(tx - half_mark, ty))
			_rad_trp_f.append(Vector2(tx + half_mark, ty))
	if not _rad_trp_e.is_empty():
		_ci.draw_multiline(_rad_trp_e, Color(1.0, 0.4, 0.3), 2.0 * half_mark)
	if not _rad_trp_f.is_empty():
		_ci.draw_multiline(_rad_trp_f, Color(0.4, 0.8, 1.0), 2.0 * half_mark)

	# Always paint the focus ring and own-ship marker over the fleet.
	if target_marker != Vector2.INF:
		_ci.draw_arc(target_marker, 8.0, 0, TAU, 20, Color.BLACK, 3.0)
		_ci.draw_arc(target_marker, 8.0, 0, TAU, 20, Color.WHITE, 1.4)
	_rad_self_tri[0] = Vector2(ctr.x, ctr.y - 6.0)
	_rad_self_tri[1] = Vector2(ctr.x + 4.0, ctr.y + 4.0)
	_rad_self_tri[2] = Vector2(ctr.x - 4.0, ctr.y + 4.0)
	_ci.draw_circle(ctr, 6.0, Color(0.01, 0.02, 0.04, 0.85))
	_ci.draw_colored_polygon(_rad_self_tri, Color.WHITE)


## Leave room on each side for the two rosters even in a 4:3 window.
## The scale is always uniform. Very small canvases can use inline orders.
static func _map_frame(canvas: Vector2) -> Rect2:
	var side := minf(canvas.x * 0.55, canvas.y * 0.8)
	return Rect2((canvas - Vector2.ONE * side) * 0.5, Vector2.ONE * side)


static func _map_roster_width(frame: Rect2) -> float:
	return minf(432.0, floorf(frame.position.x) - 36.0)


func _draw_tactical(pl: Ship) -> void:
	var pal: Dictionary = HudTactical.palette(pl)
	# Full-screen dark backdrop scrim prevents underlying HUD panels/log from bleeding through.
	_ci.draw_rect(Rect2(Vector2.ZERO, size), Color(0.008, 0.014, 0.024, 0.68))
	var r := _map_frame(size)
	var sz := r.size.x
	_occupy(r)
	var fc: FleetCommander = battle.commanders[pl.faction_id]
	var fr := fc.frame()
	var inv := fr.inverse()
	var ctr_w := (fc.own_center + fc.enemy_center) * 0.5
	# Fit the fighting ships; derelicts drifting off are pinned to the edge.
	var ext := 8000.0
	var pl_fac := pl.faction_id
	var allied := 0
	var game_obs := Game.observer
	_tac_t0.clear()
	_tac_t1.clear()
	_tac_t2.clear()
	_tac_t3.clear()
	for s in battle.ships:
		var sh: Ship = s
		if not sh.alive or _concealed(sh, pl):
			continue
		if sh.faction_id == pl_fac:
			allied += 1
		if not sh.is_out() or sh == pl:
			var l: Vector3 = inv * (sh.sim_pos - ctr_w)
			ext = maxf(ext, maxf(absf(l.x), absf(l.z)) * 1.15)
		# O(N) priority bucketing: viewed ship/target, capitals, escorts, out/derelict (no sort/closures).
		if sh == pl:
			_tac_t0.push_front(sh)
		elif sh == pl.target:
			_tac_t0.append(sh)
		elif sh.is_out():
			_tac_t3.append(sh)
		elif sh.role == "capital":
			_tac_t1.append(sh)
		else:
			_tac_t2.append(sh)

	_tac_ships.clear()
	_tac_ships.append_array(_tac_t0)
	_tac_ships.append_array(_tac_t1)
	_tac_ships.append_array(_tac_t2)
	_tac_ships.append_array(_tac_t3)
	var count := _tac_ships.size()
	if _tac_point.size() < count:
		_tac_point.resize(count)
		_tac_color.resize(count)
	var crowd := clampf((count - 36.0) / 110.0, 0.0, 1.0)
	var sc := sz * 0.5 / ext
	var ctr := r.get_center()
	var grid_km := 1.0
	for gk in [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0]:
		grid_km = gk
		if ext * 2.0 / (gk * 1000.0) <= 12.0:
			break
	# Deep 0.96 glass fill + unified CicTheme chamfered/double-bezel frame + scanline grid.
	_ci.draw_rect(r.grow(-2.0), Color(pal.bg_deep, 0.96))
	CicTheme.draw_cic_panel(_ci, r, pal, "", pal.cyan)
	_txt(r.position + Vector2(26, 16), "TACTICAL // %s FLEET FRAME · GRID %d KM" % [pl.faction, int(grid_km)], 15, pal.accent_hi)
	# Exclude the 22 px header and the datalink legend at every scale.
	var plot := r.grow_individual(-5.0, -25.0, -5.0, -23.0)
	CicTheme.draw_scanline_grid(_ci, plot, pal, 0.035)
	_txt(r.position + Vector2(14, 16), "[M] CLOSE", 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 52.0)
	# A smaller logical canvas can still show orders beside the contacts.
	var roster_w := _map_roster_width(r)
	var inline_orders := roster_w < 320.0
	var g := grid_km * 1000.0 * sc
	var kmax := int(sz * 0.5 / g)
	var k := -kmax
	while k <= kmax:
		var gx := ctr.x + k * g
		var gy := ctr.y + k * g
		if gx > plot.position.x and gx < plot.end.x:
			_ci.draw_line(Vector2(gx, plot.position.y), Vector2(gx, plot.end.y), Color(1, 1, 1, 0.055))
		if gy > plot.position.y and gy < plot.end.y:
			_ci.draw_line(Vector2(plot.position.x, gy), Vector2(plot.end.x, gy), Color(1, 1, 1, 0.055))
		k += 1

	tactical.begin_map_labels(plot)
	_tac_cmd.clear()
	_tac_vip.clear()
	_tac_vel_0.clear()
	_tac_vel_1.clear()
	_tac_vel_n.clear()
	var inner := plot.grow(-18.0)
	var is_obs: bool = battle.observer
	var col0 := _fac_colors[0] if is_obs else (FRIEND if pl_fac == 0 else ENEMY)
	var col1 := _fac_colors[1] if is_obs else (FRIEND if pl_fac == 1 else ENEMY)
	var own_vel := fc.own_velocity
	var labels_placed := 0

	# PDC Network Overlay: subtle dashed cyan datalink lines + CMD / VIP rings.
	_tac_net_lines.clear()
	var n_net_fcs := 2 if is_obs else 1
	for nci in n_net_fcs:
		var nfc: FleetCommander = battle.commanders[nci] if is_obs else fc
		if nfc == null or nfc.pdc_net == null:
			continue
		for cl: PdcNetwork.Cluster in nfc.pdc_net.clusters:
			var cmd_s := cl.cmd_ship
			if cmd_s == null or not cmd_s.alive or _concealed(cmd_s, pl):
				continue
			var cl_l := inv * (cmd_s.sim_pos - ctr_w)
			var cmd_p := Vector2(clampf(ctr.x + cl_l.x * sc, inner.position.x, inner.end.x), clampf(ctr.y + cl_l.z * sc, inner.position.y, inner.end.y))
			var cmd_r := (10.5 + clampf(cmd_s.length / 80.0, 0.0, 4.0)) * (1.0 - 0.18 * crowd)
			for s in battle.ships:
				var sh: Ship = s
				if sh == cmd_s or not sh.alive or sh.pdc_net_node != cl:
					continue
				if sh.hidden and sh.faction_id != pl_fac and not game_obs:
					continue
				var ml := inv * (sh.sim_pos - ctr_w)
				var mp := Vector2(clampf(ctr.x + ml.x * sc, inner.position.x, inner.end.x), clampf(ctr.y + ml.z * sc, inner.position.y, inner.end.y))
				# Start outside the command ring. At fleet scale dozens of
				# overlapping ends otherwise hide the command triangle.
				if cmd_p.distance_squared_to(mp) > (cmd_r + 10.0) * (cmd_r + 10.0):
					_append_dashed(_tac_net_lines, cmd_p.move_toward(mp, cmd_r + 3.0), mp.move_toward(cmd_p, 5.0), 6.0, 5.0)
			# Small CMD ring + tag.
			_ci.draw_arc(cmd_p, cmd_r, 0.0, TAU, 20, Color(0.34, 0.94, 1.0, 0.85), 1.3)
			_tac_cmd.append(cmd_p)
			tactical.reserve_map_rect(Rect2(cmd_p, Vector2.ZERO).grow(cmd_r + 1.0))
			# Small VIP ring + tag.
			var vip_s := cl.primary_vip
			if vip_s != null and vip_s.alive and not _concealed(vip_s, pl):
				var vl := inv * (vip_s.sim_pos - ctr_w)
				var vp := Vector2(clampf(ctr.x + vl.x * sc, inner.position.x, inner.end.x), clampf(ctr.y + vl.z * sc, inner.position.y, inner.end.y))
				var vr := (13.0 + clampf(vip_s.length / 80.0, 0.0, 4.0)) * (1.0 - 0.18 * crowd)
				_ci.draw_arc(vp, vr, 0.0, TAU, 24, Color(1.0, 0.84, 0.30, 0.88), 1.3)
				if vip_s != cmd_s:
					_tac_vip.append(vp)
				tactical.reserve_map_rect(Rect2(vp, Vector2.ZERO).grow(vr + 1.0))
	if not _tac_net_lines.is_empty():
		_ci.draw_multiline(_tac_net_lines, Color(0.32, 0.90, 1.0, 0.34 - 0.21 * crowd), 1.1)
	if mp_hud != null and Net.is_multiplayer():
		mp_hud.draw_tactical_beacons(self, _ci, plot, ctr, sc, inv, ctr_w, pl_fac)
		# The network HUD draws these fixed captions outside the name placer.
		var sync: NetBattleSync = battle.net_sync
		if sync != null and sync.is_fleet_mode():
			for fid in 2:
				if sync.reserves_left[fid] <= 0:
					continue
				for beacon in MpConfig.RESERVE_BEACONS[fid]:
					var local := inv * ((beacon.pos as Vector3) - ctr_w)
					var bp := (ctr + Vector2(local.x, local.z) * sc).clamp(inner.position, inner.end)
					tactical.reserve_map_rect(Rect2(bp.x - 9.0, bp.y - 9.0, 172.0, 18.0))
	_txt(Vector2(r.position.x + 14.0, r.end.y - 8.0), "--- PDC DATALINK   (o) CMD   (o) VIP", 14, pal.cyan)

	# Lay down every track before drawing ship symbols or text.
	for i in count:
		var sh := _tac_ships[i]
		var l := inv * (sh.sim_pos - ctr_w)
		var p := Vector2(ctr.x + l.x * sc, ctr.y + l.z * sc)
		var col := NEUTRAL if sh.derelict else (col0 if sh.faction_id == 0 else col1)
		var pinned := not inner.has_point(p)
		if pinned:
			p = Vector2(clampf(p.x, inner.position.x, inner.end.x), clampf(p.y, inner.position.y, inner.end.y))
			col = Color(col, 0.6)
		else:
			var v := inv * (sh.velocity - own_vel)
			var vend := _clip_end(p, Vector2(p.x + v.x * sc * 20.0, p.y + v.z * sc * 20.0), plot)
			if sh.derelict:
				_tac_vel_n.append(p); _tac_vel_n.append(vend)
			elif sh.faction_id == 0:
				_tac_vel_0.append(p); _tac_vel_0.append(vend)
			else:
				_tac_vel_1.append(p); _tac_vel_1.append(vend)
		_tac_point[i] = p
		_tac_color[i] = col
	var track_alpha := 0.46 - 0.28 * crowd
	if not _tac_vel_0.is_empty():
		_ci.draw_multiline(_tac_vel_0, Color(col0, track_alpha), 1.0)
	if not _tac_vel_1.is_empty():
		_ci.draw_multiline(_tac_vel_1, Color(col1, track_alpha), 1.0)
	if not _tac_vel_n.is_empty():
		_ci.draw_multiline(_tac_vel_n, Color(NEUTRAL, track_alpha), 1.0)

	_rad_trp_e.clear()
	_rad_trp_f.clear()
	var rx0 := plot.position.x + 2.0
	var ry0 := plot.position.y + 2.0
	var rx1 := plot.end.x - 2.0
	var ry1 := plot.end.y - 2.0
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if tp.alive:
			var l := inv * (tp.position - ctr_w)
			var tx := ctr.x + l.x * sc
			var ty := ctr.y + l.z * sc
			if tx >= rx0 and tx <= rx1 and ty >= ry0 and ty <= ry1:
				if tp.faction_id != pl_fac:
					_rad_trp_e.append(Vector2(tx - 1.5, ty))
					_rad_trp_e.append(Vector2(tx + 1.5, ty))
				else:
					_rad_trp_f.append(Vector2(tx - 1.5, ty))
					_rad_trp_f.append(Vector2(tx + 1.5, ty))
	if not _rad_trp_e.is_empty():
		_ci.draw_multiline(_rad_trp_e, Color(1.0, 0.4, 0.3), 3.0)
	if not _rad_trp_f.is_empty():
		_ci.draw_multiline(_rad_trp_f, Color(0.4, 0.8, 1.0), 3.0)

	# Paint the viewed ship and focus last, with all triangles protected
	# from nameplates even if the labels hit the display limit.
	for i in range(count - 1, -1, -1):
		var sh := _tac_ships[i]
		var p := _tac_point[i]
		var col := _tac_color[i]
		var fw := inv * sh.forward()
		var fd := Vector2(fw.x, fw.z).normalized()
		var pp := Vector2(-fd.y, fd.x)
		var s2 := (5.0 + clampf(sh.length / 80.0, 0.0, 5.0)) * (1.0 - 0.22 * crowd)
		tactical.reserve_map_rect(Rect2(p, Vector2.ZERO).grow(s2 * 1.4))
		_tac_tri[0] = p + fd * (s2 * 1.4)
		_tac_tri[1] = p + pp * (s2 * 0.7) - fd * s2
		_tac_tri[2] = p - pp * (s2 * 0.7) - fd * s2
		_ci.draw_colored_polygon(_tac_tri, col)

	# Give the viewpoint, target and command roles first choice of space.
	for i in _tac_t0.size():
		if _draw_map_ship_name(i, pl, true, inline_orders):
			labels_placed += 1
	for p in _tac_cmd:
		_draw_map_label(p, "CMD", "", Color(0.38, 0.96, 1.0), false, true)
	for p in _tac_vip:
		_draw_map_label(p, "VIP", "", Color(1.0, 0.86, 0.34), false, true)
	for i in range(_tac_t0.size(), count):
		if labels_placed >= MAX_TACTICAL_LABELS:
			break
		if _draw_map_ship_name(i, pl, false, inline_orders):
			labels_placed += 1
	if not inline_orders:
		_draw_map_roster(r, roster_w, pal, pl, true, allied)
		_draw_map_roster(r, roster_w, pal, pl, false, count - allied)


func _map_identity(sh: Ship, pl: Ship) -> String:
	if sh == pl.target:
		return "TARGET · " + sh.ship_name
	if sh == battle.player:
		return "YOU · " + sh.ship_name
	return "VIEW · " + sh.ship_name if sh == pl else sh.ship_name


# Reuse the filtered, priority-ordered plot list. No second sort or per-ship
# text shaping beyond the ten displayed rows on each side.
func _draw_map_roster(frame: Rect2, w: float, pal: Dictionary, pl: Ship, own: bool, total: int) -> void:
	var rows := mini(mini(10, total), floori((frame.size.y - 34.0) / 68.0))
	if rows <= 0:
		return
	var x := frame.position.x - w - 14.0 if own else frame.end.x + 14.0
	var panel := Rect2(x, frame.position.y, w, 34.0 + rows * 68.0)
	_occupy(panel)
	_ci.draw_rect(panel.grow(-2.0), Color(pal.bg_deep, 0.96))
	CicTheme.draw_cic_panel(_ci, panel, pal, "", pal.cyan)
	var title := "FLEET ORDERS" if own else "CONTACTS"
	var tally := str(total) if rows == total else "%d OF %d" % [rows, total]
	_txt(panel.position + Vector2(26, 16), title, 15, pal.accent_hi)
	_txt(panel.position + Vector2(0, 16), tally, 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, w - 30.0)
	var row := 0
	var iw := w - 32.0
	for i in _tac_ships.size():
		var sh := _tac_ships[i]
		if (sh.faction_id == pl.faction_id) != own:
			continue
		var pos := panel.position + Vector2(16, 27 + row * 68)
		var col := Color(_tac_color[i], 1.0)
		if i < _tac_t0.size():
			_ci.draw_rect(Rect2(pos - Vector2(9, 0), Vector2(w - 18, 66)), Color(col, 0.09))
			_ci.draw_rect(Rect2(pos - Vector2(9, 0), Vector2(3, 66)), col)
		elif row > 0:
			_ci.draw_line(pos, pos + Vector2(iw, 0), pal.border)
		var label_w := iw - 85.0 if sh != pl else iw
		_txt(pos + Vector2(0, 21), _fit(_map_identity(sh, pl), label_w, 18), 18, col.lightened(0.18))
		if sh != pl:
			var km := sh.position.distance_to(pl.position) * 0.001
			var distance := "%.1f km" % km if km < 10.0 else "%.0f km" % km
			_txt(pos + Vector2(0, 21), distance, 15, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, iw)
		var detail: String = sh.get_meta("fleet_order", "") if own and not sh.is_out() else ""
		if detail.is_empty():
			detail = "DERELICT" if sh.derelict else sh.def.class_name
		var line := _fit(detail, iw, 16)
		if line != detail:
			var cut := line.rfind(" ")
			if cut > 0:
				line = detail.left(cut)
				_txt(pos + Vector2(0, 60), _fit(detail.substr(cut + 1), iw, 16), 16, TEXT)
		_txt(pos + Vector2(0, 42), line, 16, TEXT)
		row += 1
		if row == rows:
			break


func _draw_map_ship_name(i: int, pl: Ship, priority: bool, inline_orders: bool) -> bool:
	var sh := _tac_ships[i]
	var lbl := _map_identity(sh, pl)
	if sh.is_out():
		lbl += "  [OUT]" if sh == pl else "  %.0f km [OUT]" % (sh.position.distance_to(pl.position) * 0.001)
	var ord: String = sh.get_meta("fleet_order", "") if inline_orders and sh.faction_id == pl.faction_id and not sh.is_out() else ""
	return _draw_map_label(_tac_point[i], lbl, ord, _tac_color[i], priority)


func _draw_map_label(p: Vector2, label: String, order: String, col: Color, priority: bool, tag := false) -> bool:
	var fs := 14 if tag else (18 if priority else 17)
	var w := _str_width(label, fs)
	if order != "":
		w = maxf(w, _str_width(order, 14))
	var dims := Vector2(ceilf(w) + 8.0, fs + (24.0 if order != "" else 6.0))
	var box := tactical.map_label_box(p, dims, 21.0 if tag else 16.0, priority)
	if box.size.x == 0.0 and order != "":
		# Keep the identity if the longer order line cannot fit in formation.
		order = ""
		dims = Vector2(ceilf(_str_width(label, fs)) + 8.0, fs + 6.0)
		box = tactical.map_label_box(p, dims, 16.0, priority)
	if box.size.x == 0.0:
		return false
	# A short stem identifies the contact even for diagonal labels.
	if not tag:
		var anchor := p.clamp(box.position, box.end)
		var lead := p.move_toward(anchor, 8.0 if priority else 7.0)
		if not tactical.map_leader_blocked(p, anchor):
			_ci.draw_line(lead, anchor, Color(col, 0.82 if priority else 0.60), 1.0)
	_ci.draw_rect(box, Color(0.012, 0.021, 0.033, 0.96))
	var at := box.position + Vector2(4.0, fs + 1.0)
	_txt(at, label, fs, col.lightened(0.20))
	if order != "":
		_txt(at + Vector2(0.0, 18.0), order, 14, Color(col, 0.85))
	return true


# Fixed in logical canvas units so cached lines stay valid on resize.
const REPORT_WIDTH := 560.0

func _wrap_report(text: String) -> PackedStringArray:
	var first := _fit(text, REPORT_WIDTH, 14)
	if first == text:
		return PackedStringArray([text])
	# Prefer the last whole word. Fall back to a hard break for long callsigns.
	var cut := first.length() - 1
	if text[cut] != " ":
		var space := first.rfind(" ")
		if space > 0:
			cut = space
	var rest := text.substr(cut).strip_edges()
	var last := _fit(rest, REPORT_WIDTH, 14)
	if last != rest and rest[last.length() - 1] != " ":
		var space := last.rfind(" ")
		if space > 0:
			last = last.left(space) + "…"
	return PackedStringArray([text.left(cut), last])


func _log_top() -> float:
	if battle != null and battle.tutorial != null:
		return 92.0 if battle.tutorial.card_collapsed else 344.0
	return 56.0


func _draw_log() -> void:
	if Game.observer_wide:
		return
	var now := _now()
	var y := _log_top()
	var max_y := size.y - 170.0
	var shown := 0
	for i in range(_log.size() - 1, -1, -1):
		var e: Array = _log[i]
		var age: float = now - e[2]
		if age > 9.0 or shown >= 4 or y > max_y:
			break
		var a := clampf(1.0 - (age - 6.5) * 0.4, 0.0, 1.0)
		var c: Color = e[1]
		var lines := _ensure_log_lines(e)
		if lines.is_empty():
			_txt_sh(Vector2(16.0, y), e[0], 14, Color(c, a))
			y += 19.0
		for tl in lines:
			if y > max_y:
				return
			_ci.draw_rect(Rect2(11, y - 15.0, tl.get_line_width() + 10.0, 19.0), Color(0.01, 0.018, 0.025, a * 0.72))
			var ty := y - tl.get_line_ascent()
			tl.draw(_ci_rid, Vector2(17.0, ty + 1.0), Color(0, 0, 0, a * 0.8))
			tl.draw(_ci_rid, Vector2(16.0, ty), Color(c, a))
			y += 19.0
		shown += 1


func _draw_top(pl: Ship) -> void:
	var fc: FleetCommander = battle.commanders[pl.faction_id]
	var ord: String = pl.get_meta("fleet_order", "")
	var cx := size.x * 0.5
	var sec := int(battle.time)
	var is_obs: bool = battle.observer
	var is_man: bool = battle.director.manual
	if sec != _top_sec or pl != _top_ship or fc.phase != _top_phase or ord != _top_ord or is_obs != _top_obs or is_man != _top_manual:
		_top_sec = sec
		_top_ship = pl
		_top_phase = fc.phase
		_top_ord = ord
		_top_obs = is_obs
		_top_manual = is_man
		var phase := "CLOSING" if fc.phase == "approach" else "ENGAGED"
		var line := "%s  •  T+%s" % [phase, battle._fmt_time(battle.time)]
		if Game.observer_wide:
			var n_m := 0
			var n_u := 0
			for s: Ship in battle.ships:
				if is_instance_valid(s) and not s.is_out():
					if s.faction_id == 0:
						n_m += 1
					else:
						n_u += 1
			line = "WIDE FLEET VIEW  •  %s %d vs %s %d  •  %s" % [battle.team_factions[0], n_m, battle.team_factions[1], n_u, line]
		elif is_obs:
			line = "OBSERVER — %s %s  •  %s" % ["LOCKED ON" if is_man else "FOLLOWING", pl.ship_name, line]
		elif pl != battle.player:
			line = "SPECTATING %s  •  %s" % [pl.ship_name, line]
		if ord != "" and not Game.observer_wide:
			line += "  •  FLEET ORDER: " + ord
		_top_line = line
		_top_tl = TextLine.new()
		_top_tl.add_string(line, font, 15)
		_top_line_w = _top_tl.get_line_width()
	# Dark backing strip keeps the line readable against the bright limb of Earth.
	var strip := Rect2(cx - _top_line_w * 0.5 - 14.0, 5.0, _top_line_w + 28.0, 27.0)
	_occupy(strip)
	_ci.draw_rect(strip, Color(0, 0, 0, 0.50))
	if _top_tl != null and _top_line_w <= 840.0:
		_top_tl.draw(_ci_rid, Vector2(cx - _top_line_w * 0.5, 24.0 - _top_tl.get_line_ascent()), TEXT)
	else:
		_txt(Vector2(cx - 420.0, 24.0), _top_line, 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER, 840.0)
	if Game.observer_wide:
		return
	var now := _now()
	var pulse := 0.82 + 0.18 * sin(now * 5.0)
	var alert_y := 64.0 if Net.is_multiplayer() else 36.0
	var has_alert := false

	# Unified, calm priority alert bar (at most ONE crisp alert below top strip; no strobing stacks).
	var pc: CrewMember = pl.stations.get("pilot")
	var helm_down := pl.alive and not pl.derelict and (pc == null or not pc.capable())
	var tmin := pl.min_impact_eta() if (pl.alive and pl.incoming > 0) else INF
	var torp_alert := pl.alive and pl.incoming > 0 and tmin < 30.0
	var gloc_alert := pl.alive and pl.max_g_stress > 5.0
	# Detect live incoming enemy railgun slugs or near-discharge capacitor spikes aimed at player.
	var rail_eta := INF
	var rail_spike := false
	if pl == battle.player and pl.alive and not pl.derelict and battle.projectiles != null:
		var ppos := pl.position
		var pvel := pl.velocity
		var rpos: PackedVector3Array = battle.projectiles.rail_pos
		var rvel: PackedVector3Array = battle.projectiles.rail_vel
		var rfac: PackedInt32Array = battle.projectiles.rail_fac
		var pfac := pl.faction_id
		var warn_r2 := pow(maxf(pl.radius * 3.0, 75.0), 2.0)
		for ri in rpos.size():
			if rfac[ri] == pfac:
				continue
			var rp := ppos - rpos[ri]
			var rv := rvel[ri] - pvel
			var rv2 := rv.length_squared()
			if rv2 < 1e4:
				continue
			var t_cpa := rp.dot(rv) / rv2
			if t_cpa > 0.04 and t_cpa < 3.5 and t_cpa < rail_eta:
				if (rp - rv * t_cpa).length_squared() <= warn_r2:
					rail_eta = t_cpa
		if rail_eta == INF:
			for e in battle.ships:
				var es: Ship = e
				if es.faction_id == pfac or es.gone() or es.railguns.is_empty():
					continue
				if es.target != pl:
					continue
				var d2 := es.sim_pos.distance_squared_to(ppos)
				for rg in es.railguns:
					if rg.operational() and rg.charge >= 0.82 and d2 <= rg.max_range * rg.max_range:
						var to_pl := (ppos - es.sim_pos).normalized()
						if rg.world_dir().dot(to_pl) > 0.985:
							rail_spike = true
							break
				if rail_spike:
					break

	var alert_txt := ""
	var alert_col := Color(1.0, 0.35, 0.24)
	var alert_dyn := false
	if helm_down:
		var why := "PILOT UNCONSCIOUS" if pc != null and pc.unconscious else "HELM UNMANNED"
		alert_txt = "%s — NO MAIN DRIVE" % why
		alert_col = Color(1.0, 0.32, 0.24)
	elif rail_eta < INF:
		alert_txt = "RAILGUN INCOMING  ·  IMPACT %.1fs — EVADE [A/D/R/F · N]" % rail_eta
		alert_col = Color(1.0, 0.30, 0.20)
		alert_dyn = true
	elif torp_alert and tmin <= 10.0:
		alert_txt = "INCOMING TORPEDOES: %d  ·  IMPACT %.1fs" % [pl.incoming, tmin]
		if gloc_alert:
			alert_txt += "  |  G-LOC RISK"
		alert_col = Color(1.0, 0.28, 0.22)
		alert_dyn = true
	elif rail_spike:
		alert_txt = "RAILGUN CAPACITOR SPIKE — JINK [A/D/R/F or N]"
		alert_col = Color(1.0, 0.68, 0.22)
		alert_dyn = true
	elif torp_alert:
		alert_txt = "INCOMING TORPEDOES: %d  ·  IMPACT %.1fs" % [pl.incoming, tmin]
		if gloc_alert:
			alert_txt += "  |  G-LOC RISK"
		alert_col = Color(1.0, 0.68, 0.24)
		alert_dyn = true
	elif gloc_alert:
		alert_txt = "HIGH G-STRESS — EASE THRUST" + ("" if pl.juice else " OR JUICE [J]")
		alert_col = Color(0.98, 0.42, 0.84)

	if not alert_txt.is_empty():
		has_alert = true
		var aw := minf(float(alert_txt.length()) * 9.0 + 36.0, 620.0)
		var ar := Rect2(cx - aw * 0.5, alert_y, aw, 24.0)
		_ci.draw_rect(ar, Color(0.02, 0.025, 0.035, 0.84))
		_ci.draw_rect(ar, Color(alert_col, 0.16 * pulse))
		_ci.draw_rect(Rect2(ar.position.x, ar.position.y, 3.0, ar.size.y), Color(alert_col, 0.95))
		_ci.draw_rect(Rect2(ar.end.x - 3.0, ar.position.y, 3.0, ar.size.y), Color(alert_col, 0.95))
		_ci.draw_rect(ar, Color(alert_col, 0.72 * pulse), false, 1.0)
		if alert_dyn:
			_txt_sh_raw(Vector2(cx - 300.0, alert_y + 17.0), alert_txt, 14, Color(1.0, 0.95, 0.92), HORIZONTAL_ALIGNMENT_CENTER, 600.0)
		else:
			_txt_sh(Vector2(cx - 300.0, alert_y + 17.0), alert_txt, 14, Color(1.0, 0.95, 0.92), HORIZONTAL_ALIGNMENT_CENTER, 600.0)
		_occupy(ar)

	# Action confirmation toast: brief, crisp, positioned right above the bottom dock (never clashes with top alerts).
	if now - _flash_time < 1.65:
		var fa := clampf((1.65 - (now - _flash_time)) * 2.2, 0.0, 1.0)
		var fw := minf(_str_width(_flash_text, 14) + 28.0, 560.0)
		var fy := (dock.dock_rect(self).position.y - 32.0) if (dock != null and dock.should_draw(self, pl)) else (size.y - 62.0)
		var fr := Rect2(cx - fw * 0.5, fy, fw, 24.0)
		_ci.draw_rect(fr, Color(0.015, 0.024, 0.038, 0.78 * fa))
		_ci.draw_rect(fr, Color(0.45, 0.88, 1.0, 0.55 * fa), false, 1.0)
		_txt_sh(Vector2(cx - 275.0, fy + 16.5), _fit(_flash_text, 540.0, 14), 14, Color(0.80, 0.96, 1.0, fa), HORIZONTAL_ALIGNMENT_CENTER, 550.0)

	if _down_text != "" and not menus.end_panel.visible:
		_draw_ship_loss(cx)
	elif _intro_visible():
		_draw_intro()
	if OS.has_feature("web") and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().paused and not battle.ended and not Game.autotest and not show_help and not show_tactical and not show_weapon_config and (menus == null or not menus.is_any_open()) and not (battle.tutorial != null and battle.tutorial.demo_ai_active):
		var ctxt := "CLICK VIEWPORT TO CAPTURE MOUSE ORBIT  •  ESC: PAUSE" if is_obs else "CLICK VIEWPORT TO CAPTURE MOUSE AIM  •  ESC: RELEASE / PAUSE"
		var cw := minf(_str_width(ctxt, 14) + 28.0, 640.0)
		var cy := (alert_y + 30.0) if has_alert else alert_y
		var cr := Rect2(cx - cw * 0.5, cy, cw, 24.0)
		_ci.draw_rect(cr, Color(0.015, 0.032, 0.052, 0.84))
		_ci.draw_rect(cr, Color(0.35, 0.85, 1.0, 0.72), false, 1.0)
		_txt_sh(Vector2(cx - 320.0, cy + 17.0), ctxt, 14, Color(0.75, 0.95, 1.0), HORIZONTAL_ALIGNMENT_CENTER, 640.0)
		_occupy(cr)
	if is_obs and not Game.autotest:
		var back := "   •   O: back to your ship" if battle.player != null else ""
		_txt_sh(Vector2(cx - 450.0, size.y - 12.0), "Mouse: orbit   •   Wheel: zoom   •   T: lock on next ship   •   Y: follow the action" + back + "   •   M: tactical map", 13, DIM, HORIZONTAL_ALIGNMENT_CENTER, 900.0)
	elif _down_text.is_empty() and battle.time < 14.0 and not Game.autotest and (dock == null or not dock.should_draw(self, pl)):
		_txt_sh(Vector2(cx - 340.0, size.y - 30.0), "F1: controls   •   6/7/8: weapon   •   F3: weapon config   •   Alt: cursor   •   LMB: fire   •   Space/G: torpedo", 13, Color(DIM, clampf(14.0 - battle.time, 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 680.0)


## Once the player loses a ship, the opening orders are obsolete, even
## if they take over another ship before the card would have faded out.
func _intro_visible() -> bool:
	if battle.time >= INTRO_HOLD + INTRO_FADE or _down_at >= 0.0 or battle.ended or menus.end_panel.visible:
		return false
	var pl: Ship = battle.player
	return pl == null or (pl.alive and not pl.derelict)


func _loss_hint() -> String:
	if battle.observer:
		return ""  # The observer footer already explains its own controls.
	if battle.player != null and battle.player.alive:
		return "O: observer camera   •   Esc: menu"
	return "T: cycle camera between surviving ships   •   Esc: menu"


func _draw_ship_loss(cx: float) -> void:
	var a := clampf(1.0 - (battle.time - _down_at - 6.0) * 0.5, 0.0, 1.0)
	var y := size.y * 0.3
	if a > 0.0:
		# Leave the longer multiplayer takeover prompt intact.
		var fs := 30
		while fs > 16 and _str_width(_down_text, fs) > 800.0:
			fs -= 1
		var width := _str_width(_down_text, fs) + 32.0
		var banner := Rect2(cx - width * 0.5, y - 33.0, width, 46.0)
		_occupy(banner)
		_ci.draw_rect(banner, Color(0.045, 0.012, 0.015, 0.82 * a))
		_txt_sh(Vector2(cx - 400.0, y), _down_text, fs, Color(1.0, 0.42, 0.35, a), HORIZONTAL_ALIGNMENT_CENTER, 800.0)
	var hint := _loss_hint()
	if hint.is_empty():
		return
	var resting_y := size.y - 24.0
	if dock != null and dock.should_draw(self, battle.player):
		resting_y = dock.dock_rect(self).position.y - 46.0
	var hint_y := lerpf(resting_y, y + 36.0, a)
	var hw := _str_width(hint, 15) + 24.0
	var strip := Rect2(cx - hw * 0.5, hint_y - 18.0, hw, 25.0)
	_occupy(strip)
	_ci.draw_rect(strip, Color(0.015, 0.024, 0.038, 0.82))
	_txt_sh(Vector2(cx - 400.0, hint_y), hint, 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER, 800.0)


## Opening title card: who you are, what the fleet expects of you.
func _draw_intro() -> void:
	var t: float = battle.time
	var a := clampf(minf(t / 0.6, (INTRO_HOLD + INTRO_FADE - t) / INTRO_FADE), 0.0, 1.0)
	var pl: Ship = battle.player
	var cx := size.x * 0.5
	var y := size.y * 0.2
	var card := Rect2(cx - 380, y - 44, 760, 132)
	_occupy(card.grow(3.0))
	_ci.draw_rect(card, Color(0, 0, 0, 0.74 * a))
	_txt(Vector2(cx - 380, y), "BATTLE ABOVE EARTH", 30, Color(TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, 760)
	if pl == null:
		var n: int = battle.ships.size() / 2
		_txt(Vector2(cx - 380, y + 28), "%s fleet (%d ships) vs %s fleet (%d ships)" % [battle.team_factions[0], n, battle.team_factions[1], n], 16, Color(TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, 760)
		_txt(Vector2(cx - 380, y + 52), "The camera follows the heaviest fighting.", 13, Color(DIM, a), HORIZONTAL_ALIGNMENT_CENTER, 760)
		return
	var fcol: Color = _fac_colors[pl.faction_id]
	_txt(Vector2(cx - 380, y + 28), "You command the %s  —  %s" % [pl.ship_name, pl.def.class_name], 16, Color(fcol, a), HORIZONTAL_ALIGNMENT_CENTER, 760)
	_txt(Vector2(cx - 380, y + 52), ShipDefs.role_hint(pl.def), 13, Color(DIM, a), HORIZONTAL_ALIGNMENT_CENTER, 760)
	_txt(Vector2(cx - 380, y + 76), "F1 controls   •   P fleet autopilot   •   M tactical map", 13, Color(DIM, a * 0.8), HORIZONTAL_ALIGNMENT_CENTER, 760)


func _draw_hits() -> void:
	if show_tactical or _hits.is_empty():
		return
	if Game.observer_wide:
		return
	var now := _now()
	var y := size.y * 0.5 + 88.0
	if show_xray:
		var n := 0
		for h in _hits:
			if now - h[2] <= 3.2:
				n += 1
		y = size.y - 392.0 - n * 17.0
	var cx := size.x * 0.5
	for h in _hits:
		var age: float = now - h[2]
		if age > 3.2:
			continue
		var c: Color = h[1]
		var a := clampf((3.2 - age) * 1.4, 0.0, 1.0)
		var hw := minf(float(h[3]), 720.0)
		var tl: TextLine = h[4]
		if tl != null and float(h[3]) <= 720.0:
			var hy := y - tl.get_line_ascent()
			tl.draw(_ci_rid, Vector2(cx - hw * 0.5 + 1.0, hy + 1.0), Color(0.0, 0.0, 0.0, a * 0.85))
			tl.draw(_ci_rid, Vector2(cx - hw * 0.5, hy), Color(c, a))
		else:
			_txt_sh(Vector2(cx - 360.0, y), h[0], 13, Color(c, a), HORIZONTAL_ALIGNMENT_CENTER, 720.0)
		_occupy(Rect2(cx - hw * 0.5, y - 13.0, hw, 16.0))
		y += 17.0


func _append_dashed(buf: PackedVector2Array, a: Vector2, b: Vector2, dash: float, gap: float) -> void:
	var d := b - a
	var total := d.length()
	if total < 2.0:
		return
	var u := d / total
	var s := 0.0
	while s < total:
		var e := minf(s + dash, total)
		buf.append(a + u * s)
		buf.append(a + u * e)
		s += dash + gap


func _draw_help() -> void:
	var pal: Dictionary = HudTactical.palette(_cur_ship)
	_ci.draw_rect(Rect2(Vector2.ZERO, size), Color(0.008, 0.014, 0.024, 0.72))
	var two_col := size.x >= 1120.0
	var w := clampf(size.x - 64.0, 960.0, 1360.0) if two_col else clampf(size.x - 40.0, 720.0, 880.0)
	var row_h := 29.0
	var sec_h := 28.0
	var sec_gap := 14.0
	var sections: Array = ControlsRef.SECTIONS
	var h: float
	if two_col:
		var left_h := 0.0
		var right_h := 0.0
		for si in sections.size():
			var sh := sec_h + float(sections[si][1].size()) * row_h
			if si < 2:
				if si > 0:
					left_h += sec_gap
				left_h += sh
			else:
				if si > 2:
					right_h += sec_gap
				right_h += sh
		h = 54.0 + maxf(left_h, right_h) + 38.0
	else:
		var tot_h := 0.0
		for si in sections.size():
			if si > 0:
				tot_h += sec_gap
			tot_h += sec_h + float(sections[si][1].size()) * row_h
		h = 54.0 + tot_h + 38.0
	var r := Rect2((size.x - w) * 0.5, (size.y - h) * 0.5, w, h)
	_occupy(r)
	_ci.draw_rect(r.grow(-2.0), Color(pal.bg_deep, 0.96))
	CicTheme.draw_cic_panel(_ci, r, pal, "CIC FLIGHT & FIRE-CONTROL REFERENCE", pal.accent_hi)
	CicTheme.draw_scanline_grid(_ci, Rect2(r.position.x + 2.0, r.position.y + 23.0, r.size.x - 4.0, r.size.y - 25.0), pal, 0.035)
	_txt(Vector2(r.position.x + 20.0, r.position.y + 15.5), str(pal.os_tag) + "   [F1 CLOSE]", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, w - 60.0)

	var pad_x := 22.0
	var col_gap := 30.0
	var col_w := ((w - pad_x * 2.0 - col_gap) * 0.5) if two_col else (w - pad_x * 2.0)
	var key_w := 178.0
	var desc_w := col_w - key_w - 10.0

	var left_y := r.position.y + 48.0
	var right_y := r.position.y + 48.0
	if two_col:
		var mid_x := r.position.x + pad_x + col_w + col_gap * 0.5
		_ci.draw_line(Vector2(mid_x, r.position.y + 38.0), Vector2(mid_x, r.end.y - 42.0), Color(pal.border, 0.45), 1.0)

	for si in sections.size():
		var sec: Array = sections[si]
		var on_right := two_col and si >= 2
		var cx := (r.position.x + pad_x + col_w + col_gap) if on_right else (r.position.x + pad_x)
		var cy := right_y if on_right else left_y
		if (two_col and (si == 1 or si == 3)) or (not two_col and si > 0):
			cy += sec_gap
		_txt(Vector2(cx, cy), _fit(String(sec[0]), col_w, 13), 13, pal.accent_hi if not on_right else pal.cyan)
		_ci.draw_line(Vector2(cx, cy + 5.0), Vector2(cx + col_w, cy + 5.0), Color(pal.border, 0.52), 1.0)
		cy += sec_h
		for row in sec[1]:
			var kstr: String = String(row[0])
			var dstr: String = String(row[1])
			CicTheme.draw_keycap(_ci, font, Vector2(cx, cy - 16.0), kstr, false, pal, 11)
			_txt(Vector2(cx + key_w, cy), _fit(dstr, desc_w, 14), 14, pal.text)
			cy += row_h
		if on_right:
			right_y = cy
		else:
			left_y = cy

	# Bottom footer bar with tutorial & close cues
	var fy := r.end.y - 34.0
	_ci.draw_line(Vector2(r.position.x + pad_x, fy), Vector2(r.end.x - pad_x, fy), Color(pal.border, 0.50), 1.0)
	var foot_l := "TIP: Press [F4] anytime in Fleet Battle to take command of any surviving friendly AI ship!" if Net.is_multiplayer() else "TIP: Open [ESC] Pause Menu anytime to launch the 12-Lesson Interactive CIC Tutorial!"
	_txt(Vector2(r.position.x + pad_x, fy + 21.0), foot_l, 13, pal.cyan)
	_txt(Vector2(r.position.x + pad_x, fy + 21.0), "[F1] or [ESC] CLOSE", 13, pal.accent_hi, HORIZONTAL_ALIGNMENT_RIGHT, w - pad_x * 2.0)
