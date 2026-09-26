class_name Hud
extends Control
## Immediate-mode combat HUD: target brackets, lead pip, velocity markers,
## torpedo warnings, ship/crew/module status, x-ray schematic, radar,
## tactical map, event log, and the pause / end-of-battle menus.

const FRIEND := Color(0.45, 1.0, 0.6)
const ENEMY := Color(1.0, 0.36, 0.26)
const NEUTRAL := Color(0.6, 0.6, 0.6)
const TEXT := Color(0.85, 0.92, 1.0)
const DIM := Color(0.55, 0.62, 0.7)
const PANEL_BG := Color(0.02, 0.04, 0.07, 0.62)
const PANEL_BORDER := Color(0.4, 0.6, 0.8, 0.35)
const STATE_COLORS := [Color(0.35, 0.85, 0.45), Color(0.95, 0.85, 0.3), Color(1.0, 0.5, 0.2), Color(0.9, 0.15, 0.12)]

var battle: Node
var font: Font
var show_xray := false
var show_help := false
var show_tactical := false
var _log: Array = []       # [text, color, time]
var _hits: Array = []      # [text, color, time]
var _flash_text := ""
var _flash_time := -100.0
var _down_text := ""
var _fit_cache: Dictionary = {}
# Panel rects drawn last frame; world-marker labels avoid them.
var _frame_panels: Array[Rect2] = []
var _prev_panels: Array[Rect2] = []
var _pause_panel: PanelContainer
var _settings_panel: PanelContainer
var _end_panel: PanelContainer
var _end_title: Label
var _end_summary: Label
var _vignette: ColorRect
var _g_amount := 0.0
var _damage_flash := 0.0


func setup(p_battle: Node) -> void:
	battle = p_battle
	font = ThemeDB.fallback_font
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
	_vignette.show_behind_parent = true
	add_child(_vignette)
	_build_pause_panel()
	_build_settings_panel()
	_build_end_panel()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


# --- Public API -----------------------------------------------------------------

func add_log(text: String, severity: int, fac: int, is_player_ship: bool) -> void:
	var c := TEXT
	var pf: int = battle.player.faction_id if battle.player else 0
	if severity == 4:
		c = ShipDefs.FACTION_INFO[["MCRN", "UNN"][fac]].hud_color if fac >= 0 else Color(0.8, 0.9, 1.0)
	elif severity == 5:
		c = Color(0.72, 1.0, 0.82)   # crew radio callout aboard your ship
	elif is_player_ship:
		c = [Color(0.7, 0.9, 1.0), Color(1.0, 0.85, 0.4), Color(1.0, 0.45, 0.35), Color(1.0, 0.25, 0.2)][clampi(severity, 0, 3)]
	elif fac >= 0:
		c = FRIEND.lerp(TEXT, 0.4) if fac == pf else ENEMY.lerp(TEXT, 0.3)
		if severity == 3:
			c = c.lightened(0.2)
	_log.append([text, c, _now()])
	if _log.size() > 40:
		_log.pop_front()


func hit_report(text: String, color: Color) -> void:
	_hits.append([text, color, _now()])
	if _hits.size() > 4:
		_hits.pop_front()


func flash(text: String) -> void:
	_flash_text = text
	_flash_time = _now()


func player_down(text: String) -> void:
	_down_text = text


func show_end(title: String, summary: String) -> void:
	_end_title.text = title
	_end_summary.text = summary
	_end_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# --- Menus ------------------------------------------------------------------------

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
	_pause_panel = p[0]
	_button(p[1], "Resume", _resume)
	_button(p[1], "Controls (F1)", func(): show_help = not show_help)
	_button(p[1], "Settings", func():
		_pause_panel.visible = false
		_settings_panel.visible = true)
	_button(p[1], "Return to Menu", func(): Game.return_to_menu())
	_button(p[1], "Quit to Desktop", func(): get_tree().quit())


func _build_settings_panel() -> void:
	var p := _make_panel("SETTINGS")
	_settings_panel = p[0]
	p[1].add_child(SettingsPanel.new())
	_button(p[1], "Back", _close_settings)


func _close_settings() -> void:
	_settings_panel.visible = false
	_pause_panel.visible = get_tree().paused


func _build_end_panel() -> void:
	var p := _make_panel("")
	_end_panel = p[0]
	_end_title = p[2]
	_end_title.add_theme_font_size_override("font_size", 44)
	_end_summary = Label.new()
	_end_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_summary.custom_minimum_size = Vector2(560, 0)
	_end_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p[1].add_child(_end_summary)
	_button(p[1], "Return to Menu", func(): Game.return_to_menu())
	_button(p[1], "Keep Watching", func():
		_end_panel.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)


func _resume() -> void:
	get_tree().paused = false
	_pause_panel.visible = false
	_settings_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("pause"):
		if _end_panel.visible:
			pass   # the end panel is already a menu; don't stack the pause menu on it
		elif _settings_panel.visible:
			_close_settings()
		elif get_tree().paused:
			_resume()
		else:
			get_tree().paused = true
			_pause_panel.visible = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()
	elif ev.is_action_pressed("help"):
		show_help = not show_help
	elif ev.is_action_pressed("toggle_xray"):
		show_xray = not show_xray
	elif ev.is_action_pressed("tactical"):
		show_tactical = not show_tactical


func damage_flash(amount: float) -> void:
	_damage_flash = minf(1.0, _damage_flash + amount)


func _process(dt: float) -> void:
	queue_redraw()
	if battle == null or battle.player == null:
		return
	# Grey-out tunnel vision tracks the pilot's g-stress (what "you" feel).
	var pl: Ship = battle.player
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
	var sm: ShaderMaterial = _vignette.material
	sm.set_shader_parameter("g_amount", _g_amount)
	sm.set_shader_parameter("damage", _damage_flash)
	_vignette.visible = _g_amount > 0.01 or _damage_flash > 0.01


# --- Drawing ----------------------------------------------------------------------

func _txt(pos: Vector2, text: String, size := 14, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(font, pos, text, align, width, size, color)


## Screen rect covered by `text` drawn with its baseline at `pos`.
func _text_rect(pos: Vector2, text: String, fsize: int) -> Rect2:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	return Rect2(pos - Vector2(0, fsize), Vector2(w, fsize + 3))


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
	var key := "%s|%d|%d" % [text, int(width), fsize]
	if _fit_cache.has(key):
		return _fit_cache[key]
	var out := text
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > width:
		var n := text.length()
		while n > 1 and font.get_string_size(text.left(n) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > width:
			n -= 1
		out = text.left(n).strip_edges() + "…"
	_fit_cache[key] = out
	return out


## Blends a color toward white for a moment after a hit at time `hit`.
func _hit_flash(col: Color, hit: float) -> Color:
	var since: float = battle.time - hit
	if since >= 2.5:
		return col
	return col.lerp(Color.WHITE, (1.0 - since / 2.5) * (0.5 + 0.5 * sin(since * 18.0)))


func _panel(r: Rect2) -> void:
	_frame_panels.append(r)
	draw_rect(r, PANEL_BG)
	draw_rect(r, PANEL_BORDER, false, 1.0)


func _bar(r: Rect2, frac: float, color: Color) -> void:
	draw_rect(r, Color(0.1, 0.12, 0.15, 0.8))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(frac, 0.0, 1.0), r.size.y)), color)


func _draw() -> void:
	if battle == null or battle.camera == null:
		return
	var cam: Camera3D = battle.camera
	_prev_panels = _frame_panels
	_frame_panels = []
	# While spectating, every readout follows the ship the camera is on.
	var pl: Ship = battle.player
	if not pl.alive or pl.derelict:
		pl = battle.controller.view_ship()
	_draw_markers(cam, pl)
	_draw_torpedoes(cam, pl)
	if pl.alive and not pl.derelict:
		_draw_crosshair(cam, pl)
		if not battle.player_autopilot:
			_draw_order_marker(cam, pl)
	_draw_ship_panel(pl)
	_draw_crew_panel(pl)
	_draw_target_panel(pl)
	_draw_radar(pl)
	_draw_log()
	_draw_top(pl)
	_draw_hits()
	if show_xray:
		_draw_xray(pl)
	if show_tactical:
		_draw_tactical(pl)
	if show_help:
		_draw_help()


## Render-interpolated position (matches what's on screen between physics ticks).
func _ipos(n: Node3D) -> Vector3:
	return n.get_global_transform_interpolated().origin


func _proj(cam: Camera3D, p: Vector3) -> Variant:
	if cam.is_position_behind(p):
		return null
	return cam.unproject_position(p)


func _px_radius(cam: Camera3D, p: Vector3, r: float) -> float:
	var d := cam.global_position.distance_to(p)
	return r / maxf(d * tan(deg_to_rad(cam.fov) * 0.5), 0.001) * size.y * 0.5


func _draw_markers(cam: Camera3D, pl: Ship) -> void:
	var tgt := pl.target
	var order: Array = battle.ships.duplicate()
	var cp := cam.global_position
	order.sort_custom(func(a, b):
		if a == tgt:
			return true
		if b == tgt:
			return false
		return a.global_position.distance_to(cp) < b.global_position.distance_to(cp))
	var label_rects: Array[Rect2] = _prev_panels.duplicate()
	for s in order:
		var sh: Ship = s
		if sh == pl and pl.alive:
			continue
		if not sh.alive:
			continue
		var col := FRIEND if sh.faction_id == pl.faction_id else ENEMY
		if sh.derelict:
			col = NEUTRAL
		var sp: Variant = _proj(cam, _ipos(sh))
		var is_t := sh == tgt
		if sp == null:
			if is_t:
				_edge_arrow(cam, _ipos(sh), col)
			continue
		var p: Vector2 = sp
		if not Rect2(Vector2.ZERO, size).grow(40).has_point(p):
			if is_t:
				_edge_arrow(cam, _ipos(sh), col)
			continue
		var r := maxf(_px_radius(cam, _ipos(sh), sh.radius * 0.8), 10.0)
		var c := r * 0.4
		var w := 2.0 if is_t else 1.2
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var corner := p + Vector2(sx * r, sy * r)
				draw_line(corner, corner - Vector2(sx * c, 0), col, w)
				draw_line(corner, corner - Vector2(0, sy * c), col, w)
		var d := _ipos(pl).distance_to(_ipos(sh))
		var label := "%s  %.1f km" % [sh.ship_name, d / 1000.0]
		if sh.derelict:
			label += "  [DERELICT]"
		var fs := 15 if is_t else 13
		var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		# Keep labels on screen when the ship sits near an edge.
		var lx := clampf(p.x - r, 6.0, size.x - maxf(lw, 170.0) - 6.0)
		var ly_top := maxf(p.y - r - 8.0, 20.0)
		var ly_bot := minf(p.y + r + 15.0, size.y - 6.0)
		var lr := _text_rect(Vector2(lx, ly_bot), label, fs)
		if is_t:
			lr = lr.merge(Rect2(Vector2(lx, ly_top - 12.0), Vector2(170, 16)))
		if not _claim_rect(label_rects, lr):
			continue
		_txt(Vector2(lx, ly_bot), label, fs, col)
		if is_t:
			var rv := sh.velocity - pl.velocity
			var closing := -rv.dot((sh.position - pl.position).normalized())
			_txt(Vector2(lx, ly_top), "TARGET  closing %+d m/s" % int(closing), 13, col)


func _edge_arrow(cam: Camera3D, world: Vector3, col: Color) -> void:
	var local := cam.global_transform.affine_inverse() * world
	var dir := Vector2(local.x, -local.y).normalized()
	var ctr := size * 0.5
	var p := ctr + dir * (minf(size.x, size.y) * 0.42)
	var perp := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([p + dir * 14.0, p + perp * 8.0, p - perp * 8.0]), col)


func _draw_torpedoes(cam: Camera3D, pl: Ship) -> void:
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive:
			continue
		var sp: Variant = _proj(cam, _ipos(tp))
		if sp == null:
			continue
		var p: Vector2 = sp
		if tp.faction_id != pl.faction_id:
			var at_me := tp.target == pl
			var c := Color(1.0, 0.2, 0.15) if at_me else Color(1.0, 0.55, 0.3, 0.8)
			if tp.lost_lock > 0.0:
				c = Color(0.7, 0.7, 0.7, 0.6)   # seeker jammed: coasting
			var s := 7.0 if at_me else 5.0
			draw_polyline(PackedVector2Array([p + Vector2(0, -s), p + Vector2(s, 0), p + Vector2(0, s), p + Vector2(-s, 0), p + Vector2(0, -s)]), c, 1.5)
		else:
			draw_circle(p, 2.5, Color(0.4, 0.85, 1.0, 0.9))


func _draw_crosshair(cam: Camera3D, pl: Ship) -> void:
	var ctl: PlayerController = battle.controller
	var far := 60000.0
	var aim := -ctl.aim_basis.z
	var ap: Variant = _proj(cam, cam.global_position + aim * far)
	var rg: Railgun = pl.railguns[0] if not pl.railguns.is_empty() else null
	if ap != null:
		var p: Vector2 = ap
		draw_arc(p, 16, 0, TAU, 32, Color(1, 1, 1, 0.55), 1.2)
		if rg != null:
			var ch := rg.charge
			var cc := Color(0.5, 0.85, 1.0) if ch >= 1.0 else Color(0.9, 0.7, 0.3)
			draw_arc(p, 21, -PI * 0.5, -PI * 0.5 + TAU * ch, 40, cc, 2.5)
	# Nose (where a keel railgun points)
	var np: Variant = _proj(cam, _ipos(pl) + pl.forward() * far)
	if np != null:
		var p: Vector2 = np
		var c := Color(0.6, 1.0, 0.7, 0.9)
		draw_line(p + Vector2(-10, 0), p + Vector2(-4, 0), c, 1.5)
		draw_line(p + Vector2(10, 0), p + Vector2(4, 0), c, 1.5)
		draw_line(p + Vector2(0, -10), p + Vector2(0, -4), c, 1.5)
		draw_line(p + Vector2(0, 10), p + Vector2(0, 4), c, 1.5)
		draw_circle(p, 1.5, c)
	# Turret barrels
	for r in pl.railguns:
		if r.kind != "turret":
			continue
		var tp: Variant = _proj(cam, r.muzzle_world() + r.world_dir() * far)
		if tp != null:
			draw_arc(tp, 6, 0, TAU, 12, Color(0.5, 0.85, 1.0, 0.8) if r.ready_to_fire() else Color(0.9, 0.6, 0.3, 0.7), 1.5)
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
					draw_colored_polygon(pts, Color(c, 0.35))
				pts.append(pts[0])
				draw_polyline(pts, c, 1.5)
				var tp: Variant = _proj(cam, pl.target.global_position)
				if tp != null:
					draw_line(p, tp, Color(c, 0.3), 1.0)
	# Velocity markers relative to target (or absolute)
	var ref := pl.target.velocity if pl.target != null and not pl.target.is_out() else Vector3.ZERO
	var vrel := pl.velocity - ref
	if vrel.length() > 1.0:
		var pro: Variant = _proj(cam, _ipos(pl) + vrel.normalized() * far)
		if pro != null:
			var p: Vector2 = pro
			var c := Color(0.75, 1.0, 0.4, 0.85)
			draw_arc(p, 7, 0, TAU, 16, c, 1.5)
			draw_line(p + Vector2(0, -7), p + Vector2(0, -13), c, 1.5)
			draw_line(p + Vector2(7, 0), p + Vector2(13, 0), c, 1.5)
			draw_line(p + Vector2(-7, 0), p + Vector2(-13, 0), c, 1.5)
		var retro: Variant = _proj(cam, _ipos(pl) - vrel.normalized() * far)
		if retro != null:
			var p: Vector2 = retro
			var c := Color(0.75, 1.0, 0.4, 0.85)
			draw_arc(p, 7, 0, TAU, 16, c, 1.5)
			draw_line(p + Vector2(-5, -5), p + Vector2(5, 5), c, 1.5)
			draw_line(p + Vector2(-5, 5), p + Vector2(5, -5), c, 1.5)


## Where the fleet commander wants the player's ship to be.
func _draw_order_marker(cam: Camera3D, pl: Ship) -> void:
	if pl.ai == null or pl.ai.commander == null:
		return
	var g: Dictionary = pl.ai._movement_goal()
	var gp: Vector3 = g.pos
	var d := gp.distance_to(pl.position)
	if d < 800.0:
		return
	var c := Color(0.55, 0.85, 1.0, 0.75)
	var sp: Variant = _proj(cam, gp)
	if sp == null or not Rect2(Vector2.ZERO, size).has_point(sp):
		_edge_arrow(cam, gp, Color(c, 0.5))
		return
	var p: Vector2 = sp
	draw_polyline(PackedVector2Array([p + Vector2(0, -9), p + Vector2(9, 0), p + Vector2(0, 9), p + Vector2(-9, 0), p + Vector2(0, -9)]), c, 1.2)
	draw_circle(p, 2.0, c)
	_txt(p + Vector2(12, 4), "FLEET POSITION %.1f km" % (d / 1000.0), 11, c)


func _draw_ship_panel(pl: Ship) -> void:
	var ctl: PlayerController = battle.controller
	var r := Rect2(16, size.y - 250, 340, 234)
	_panel(r)
	var x := r.position.x + 12
	var y := r.position.y + 22
	var fc: Color = ShipDefs.FACTION_INFO[pl.faction].hud_color
	_txt(Vector2(x, y), pl.ship_name.to_upper(), 17, fc)
	_txt(Vector2(x, y + 16), pl.def.class_name, 12, DIM)
	y += 40
	var ref := pl.target.velocity if pl.target != null and not pl.target.is_out() else Vector3.ZERO
	var vrel := (pl.velocity - ref).length()
	_txt(Vector2(x, y), "VEL %s  %d m/s" % ["REL TGT" if ref != Vector3.ZERO else "ABS", int(vrel)], 14)
	y += 20
	var gc := Color(0.5, 0.9, 0.5)
	if pl.g_load > 5.0:
		gc = Color(1.0, 0.8, 0.3)
	if pl.g_load > 9.0:
		gc = Color(1.0, 0.35, 0.3)
	_txt(Vector2(x, y), "ACCEL %.1f g" % pl.g_load, 14, gc)
	_bar(Rect2(x + 110, y - 10, 100, 8), pl.g_load / pl.def.max_g, gc)
	_txt(Vector2(x + 220, y), "SET %.1f g" % ctl.throttle_g, 14, TEXT)
	y += 20
	_txt(Vector2(x, y), "JUICE %s" % ("ON" if pl.juice else "OFF"), 14, Color(0.5, 1.0, 0.8) if pl.juice else DIM)
	_txt(Vector2(x + 110, y), "PDC %s" % ("OFFENSIVE" if pl.pdc_offensive else "DEFENSIVE"), 14, TEXT)
	if battle.player_autopilot:
		_txt(Vector2(x + 250, y), "AUTO", 14, Color(0.4, 0.9, 1.0))
	y += 22
	var sys := [["DRV", pl.module_eff("drive") if pl.mod.drive.functional() else 0.0], ["PWR", pl.power()],
		["RCS", (pl.module_eff("rcs_fore") + pl.module_eff("rcs_aft")) * 0.5], ["SNS", pl.module_eff("sensors")],
		["ECM", pl.ecm_strength() / maxf(float(pl.def.get("ecm", 0.5)), 0.01)]]
	for i in sys.size():
		var v: float = sys[i][1]
		var c := STATE_COLORS[0] if v > 0.85 else (STATE_COLORS[1] if v > 0.6 else (STATE_COLORS[2] if v > 0.0 else STATE_COLORS[3]))
		_txt(Vector2(x + i * 64, y), "%s %d%%" % [sys[i][0], int(v * 100)], 12, c)
	y += 22
	for rg in pl.railguns:
		var lab := "RAIL" if rg.kind == "keel" else "TUR%d" % (pl.railguns.find(rg) + 1)
		var st := "READY" if rg.ready_to_fire() else ("OFFLINE" if not rg.module.functional() else "CHARGING")
		var c := Color(0.5, 0.85, 1.0) if rg.ready_to_fire() else (STATE_COLORS[3] if not rg.module.functional() else Color(0.9, 0.7, 0.3))
		_txt(Vector2(x, y), lab, 13, c)
		_bar(Rect2(x + 50, y - 9, 120, 8), rg.charge, c)
		_txt(Vector2(x + 180, y), st, 13, c)
		y += 17
	var pdc_ok := pl.functional_pdc_count()
	var ammo := 0
	for p in pl.pdcs:
		ammo += p.ammo
	_txt(Vector2(x, y), "TORPEDOES %d/%d   PDCs %d/%d  (%d rds)" % [pl.torpedoes_left, pl.torpedoes_max, pdc_ok, pl.pdcs.size(), ammo], 13, TEXT)
	y += 20
	_txt(Vector2(x, y), "HULL", 13, TEXT)
	var hf := pl.structure / pl.structure_max
	_bar(Rect2(x + 50, y - 9, 260, 9), hf, STATE_COLORS[0] if hf > 0.6 else (STATE_COLORS[1] if hf > 0.3 else STATE_COLORS[3]))


func _draw_crew_panel(pl: Ship) -> void:
	var n := pl.crew.size()
	var row := 19.0 if n <= 8 else 16.0
	var shown_mods: Array[ShipModule] = []
	var pdc_ok := 0
	var pdc_n := 0
	for m in pl.modules:
		if m.type == "pdc":
			pdc_n += 1
			if m.functional():
				pdc_ok += 1
		else:
			shown_mods.append(m)
	var mod_rows := int(ceil((shown_mods.size() + 1) / 2.0))
	var h := 38.0 + n * row + 30.0 + mod_rows * 14.0 + 10.0
	var r := Rect2(size.x - 316, size.y - 16 - h, 300, h)
	_panel(r)
	var x := r.position.x + 10
	var y := r.position.y + 20
	_txt(Vector2(x, y), "CREW", 14, DIM)
	y += 18
	for c in pl.crew:
		var st := c.status_text()
		var col := STATE_COLORS[0]
		match st:
			"WOUNDED":
				col = STATE_COLORS[1]
			"BLACKOUT":
				col = Color(0.6, 0.6, 1.0)
			"CRITICAL":
				col = STATE_COLORS[2]
			"KIA":
				col = STATE_COLORS[3]
		var role_s: String = ShipDefs.ROLE_TITLE[c.base_role]
		if c.role != c.base_role and Ship.STATIONS.has(c.role):
			role_s = "→ " + ShipDefs.ROLE_TITLE[c.role]
		_txt(Vector2(x, y), c.title(), 13, _hit_flash(col, c.last_hit))
		_txt(Vector2(x + 128, y), role_s, 12, DIM)
		_txt(Vector2(x + 200, y), st, 11, col, HORIZONTAL_ALIGNMENT_RIGHT, 80)
		if not c.dead():
			_bar(Rect2(x, y + 3, 280, 2), c.g_stress / CrewMember.BLACKOUT_STRESS, Color(0.6, 0.6, 1.0, 0.8))
		y += row
	y += 8
	_txt(Vector2(x, y), "MODULES", 14, DIM)
	y += 6
	var col_w := 140.0
	var i := 0
	for m in shown_mods:
		_txt(Vector2(x + (i % 2) * col_w, y + 14 + (i / 2) * 14), _fit(m.display_name, col_w - 6.0, 11), 11, _hit_flash(STATE_COLORS[m.state()], m.last_hit))
		i += 1
	var pf := float(pdc_ok) / maxf(pdc_n, 1)
	var pc := STATE_COLORS[0] if pf > 0.99 else (STATE_COLORS[1] if pf > 0.6 else (STATE_COLORS[2] if pf > 0.0 else STATE_COLORS[3]))
	_txt(Vector2(x + (i % 2) * col_w, y + 14 + (i / 2) * 14), "PDC mounts %d/%d" % [pdc_ok, pdc_n], 11, pc)


func _draw_target_panel(pl: Ship) -> void:
	var t := pl.target
	if t == null or not t.alive:
		return
	var r := Rect2(size.x - 316, 270, 300, 160)
	_panel(r)
	var col := FRIEND if t.faction_id == pl.faction_id else ENEMY
	_txt(r.position + Vector2(10, 20), t.ship_name.to_upper(), 15, col)
	_txt(r.position + Vector2(10, 36), t.def.class_name, 11, DIM)
	var d := pl.position.distance_to(t.position)
	_txt(r.position + Vector2(190, 20), "%.1f km" % (d / 1000.0), 14, TEXT)
	var hf := t.structure / t.structure_max
	_bar(Rect2(r.position + Vector2(10, 44), Vector2(280, 6)), hf, STATE_COLORS[0] if hf > 0.6 else (STATE_COLORS[1] if hf > 0.3 else STATE_COLORS[3]))
	# Sensor-derived damage schematic (better sensors resolve more detail).
	_schematic(t, Rect2(r.position + Vector2(10, 56), Vector2(280, 96)), "side", pl.sensor_quality() > 0.5)


func _schematic(s: Ship, r: Rect2, view: String, detail := true) -> void:
	var L := s.length * 1.15
	var zmin := -s.length * 0.55
	var ax := 1 if view == "side" else 0   # vertical axis in the drawing: y (side) or x (top)
	var hmax := 1.0
	for b in s.hull_boxes:
		hmax = maxf(hmax, maxf(absf(b.position[ax]), absf(b.end[ax])))
	var sc := minf(r.size.x / L, r.size.y / (hmax * 2.3))
	var ctr := r.position + Vector2(r.size.x * 0.5, r.size.y * 0.5)
	var f := func(v: Vector3) -> Vector2:
		return ctr + Vector2(v.z * sc, -v[ax] * sc)
	for b in s.hull_boxes:
		var a: Vector2 = f.call(b.position)
		var c: Vector2 = f.call(b.end)
		var rr := Rect2(Vector2(minf(a.x, c.x), minf(a.y, c.y)), (c - a).abs())
		draw_rect(rr, Color(0.5, 0.65, 0.8, 0.12))
		draw_rect(rr, Color(0.5, 0.65, 0.8, 0.35), false, 1.0)
	if not detail:
		return
	for m in s.modules:
		var a: Vector2 = f.call(m.aabb.position)
		var c: Vector2 = f.call(m.aabb.end)
		var rr := Rect2(Vector2(minf(a.x, c.x), minf(a.y, c.y)), (c - a).abs())
		rr = rr.grow_individual(0, 0, maxf(0.0, 2.0 - rr.size.x), maxf(0.0, 2.0 - rr.size.y))
		var col: Color = STATE_COLORS[m.state()]
		draw_rect(rr, Color(col, 0.45))
		draw_rect(rr, Color(col, 0.9), false, 1.0)
		var since: float = battle.time - m.last_hit
		if since < 2.5:
			var pulse := (1.0 - since / 2.5) * (0.6 + 0.4 * sin(since * 18.0))
			draw_rect(rr.grow(2.0), Color(1, 1, 1, pulse), false, 2.0)
	for c in s.crew:
		var p: Vector2 = f.call(c.pos)
		var col := Color(0.9, 0.95, 1.0)
		if c.dead():
			col = Color(0.9, 0.1, 0.1)
		elif not c.capable():
			col = Color(1.0, 0.55, 0.2)
		draw_circle(p, 2.5, col)
		if battle.time - c.last_hit < 2.5:
			draw_arc(p, 5.0, 0, TAU, 12, Color(1, 1, 1, 1.0 - (battle.time - c.last_hit) / 2.5), 1.5)


func _draw_xray(pl: Ship) -> void:
	var w := minf(760.0, size.x - 700.0)
	var r := Rect2((size.x - w) * 0.5, size.y - 380, w, 250)
	_panel(r)
	_txt(r.position + Vector2(12, 20), "X-RAY — %s   (Tab to close)" % pl.ship_name.to_upper(), 14, DIM)
	_schematic(pl, Rect2(r.position + Vector2(12, 28), Vector2(w - 24, 105)), "side")
	_schematic(pl, Rect2(r.position + Vector2(12, 136), Vector2(w - 24, 105)), "top")


func _draw_radar(pl: Ship) -> void:
	var R := 105.0
	var ctr := Vector2(size.x - 130, 135)
	_frame_panels.append(Rect2(ctr - Vector2(R, R), Vector2(R, R) * 2.0))
	draw_circle(ctr, R, PANEL_BG)
	draw_arc(ctr, R, 0, TAU, 48, PANEL_BORDER, 1.0)
	draw_arc(ctr, R * 0.5, 0, TAU, 48, Color(PANEL_BORDER, 0.2), 1.0)
	draw_line(ctr - Vector2(R, 0), ctr + Vector2(R, 0), Color(PANEL_BORDER, 0.2))
	draw_line(ctr - Vector2(0, R), ctr + Vector2(0, R), Color(PANEL_BORDER, 0.2))
	var rng := 60000.0
	_txt(ctr + Vector2(-R, R + 16), "RADAR %d km" % int(rng / 1000), 11, DIM)
	var vs: Ship = battle.controller.view_ship()
	var inv := vs.global_basis.inverse()
	for s in battle.ships:
		var sh: Ship = s
		if not sh.alive:
			continue
		var l := inv * (sh.position - vs.position)
		var p := Vector2(l.x, l.z) / rng * R
		if p.length() > R:
			p = p.normalized() * R
		var col := FRIEND if sh.faction_id == pl.faction_id else ENEMY
		if sh.derelict:
			col = NEUTRAL
		var h := clampf(-l.y / rng * R, -30, 30)
		draw_line(ctr + p, ctr + p + Vector2(0, h), Color(col, 0.5), 1.0)
		var sz := 2.5 + clampf(sh.length / 120.0, 0.0, 3.0)
		if sh == vs:
			draw_colored_polygon(PackedVector2Array([ctr + Vector2(0, -6), ctr + Vector2(4, 4), ctr + Vector2(-4, 4)]), Color.WHITE)
		else:
			draw_rect(Rect2(ctr + p + Vector2(-sz, -sz) + Vector2(0, h), Vector2(sz, sz) * 2), col)
			if sh == pl.target:
				draw_arc(ctr + p + Vector2(0, h), sz + 4, 0, TAU, 12, col, 1.0)
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive:
			continue
		var l := inv * (tp.position - vs.position)
		var p := Vector2(l.x, l.z) / rng * R
		if p.length() <= R:
			draw_circle(ctr + p, 1.3, Color(1, 0.4, 0.3) if tp.faction_id != pl.faction_id else Color(0.4, 0.8, 1.0))


func _draw_tactical(pl: Ship) -> void:
	var sz := minf(size.x, size.y) * 0.8
	var r := Rect2((size.x - sz) * 0.5, (size.y - sz) * 0.5, sz, sz)
	_frame_panels.append(r)
	draw_rect(r, Color(PANEL_BG, 0.97))
	draw_rect(r, PANEL_BORDER, false, 1.0)
	var fc: FleetCommander = battle.commanders[pl.faction_id]
	var fr := fc.frame()
	var inv := fr.inverse()
	var ctr_w := (fc.own_center + fc.enemy_center) * 0.5
	# Fit the fighting ships; derelicts drifting off are pinned to the edge.
	var ext := 8000.0
	for s in battle.ships:
		if not s.is_out() or s == pl:
			var l: Vector3 = inv * (s.position - ctr_w)
			ext = maxf(ext, maxf(absf(l.x), absf(l.z)) * 1.15)
	var sc := sz * 0.5 / ext
	var ctr := r.get_center()
	var grid_km := 1.0
	for gk in [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0]:
		grid_km = gk
		if ext * 2.0 / (gk * 1000.0) <= 12.0:
			break
	_txt(r.position + Vector2(14, 22), "TACTICAL — %s fleet frame, grid %d km   (M to close)" % [pl.faction, int(grid_km)], 14, DIM)
	var g := grid_km * 1000.0 * sc
	var k := -int(sz * 0.5 / g)
	while k <= int(sz * 0.5 / g):
		draw_line(Vector2(ctr.x + k * g, r.position.y), Vector2(ctr.x + k * g, r.end.y), Color(1, 1, 1, 0.05))
		draw_line(Vector2(r.position.x, ctr.y + k * g), Vector2(r.end.x, ctr.y + k * g), Color(1, 1, 1, 0.05))
		k += 1
	var placed: Array[Rect2] = []
	var inner := r.grow(-14.0)
	# The viewed ship, then capitals, then escorts get first pick of label space.
	var order: Array = battle.ships.filter(func(x): return x.alive)
	var rank := func(x: Ship) -> int: return 0 if x == pl else (3 if x.is_out() else (1 if x.role == "capital" else 2))
	order.sort_custom(func(a, b): return rank.call(a) < rank.call(b))
	for s in order:
		var sh: Ship = s
		var l := inv * (sh.position - ctr_w)
		var p := ctr + Vector2(l.x, l.z) * sc
		var col := FRIEND if sh.faction_id == pl.faction_id else ENEMY
		if sh.derelict:
			col = NEUTRAL
		var pinned := not inner.has_point(p)
		if pinned:
			p = Vector2(clampf(p.x, inner.position.x, inner.end.x), clampf(p.y, inner.position.y, inner.end.y))
			col = Color(col, 0.6)
		else:
			var v := inv * (sh.velocity - fc.own_velocity)
			draw_line(p, _clip_end(p, p + Vector2(v.x, v.z) * sc * 20.0, r), Color(col, 0.5), 1.0)
		var fw := inv * sh.forward()
		var fd := Vector2(fw.x, fw.z).normalized()
		var pp := Vector2(-fd.y, fd.x)
		var s2 := 5.0 + clampf(sh.length / 80.0, 0.0, 5.0)
		draw_colored_polygon(PackedVector2Array([p + fd * s2 * 1.4, p + pp * s2 * 0.7 - fd * s2, p - pp * s2 * 0.7 - fd * s2]), col)
		var lbl := sh.ship_name + (" (YOU)" if sh == battle.player else "")
		if sh.is_out():
			lbl += "  %.0f km [OUT]" % (sh.position.distance_to(pl.position) / 1000.0)
		var ord: String = sh.get_meta("fleet_order", "") if sh.faction_id == pl.faction_id and not sh.is_out() else ""
		var bw := _text_rect(Vector2.ZERO, lbl, 12).size.x
		if ord != "":
			bw = maxf(bw, _text_rect(Vector2.ZERO, ord, 10).size.x)
		for off in [Vector2(9, -4), Vector2(9, 14), Vector2(-9, -4), Vector2(-9, 14), Vector2(9, 34), Vector2(9, -24), Vector2(-9, 34), Vector2(-9, -24)]:
			var right: bool = off.x > 0.0
			var at := p + Vector2(off.x if right else off.x - bw, off.y)
			var box := Rect2(at - Vector2(0, 12), Vector2(bw, 16 + (13.0 if ord != "" else 0.0)))
			if _claim_rect(placed, box):
				_txt(at, lbl, 12, col)
				if ord != "":
					_txt(at + Vector2(0, 13), ord, 10, Color(col, 0.7))
				break
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if tp.alive:
			var l := inv * (tp.position - ctr_w)
			var tpp := ctr + Vector2(l.x, l.z) * sc
			if r.has_point(tpp):
				draw_circle(tpp, 1.5, Color(1, 0.4, 0.3) if tp.faction_id != pl.faction_id else Color(0.4, 0.8, 1.0))


func _draw_log() -> void:
	var now := _now()
	var y := 300.0
	var shown := 0
	for i in range(_log.size() - 1, -1, -1):
		var e: Array = _log[i]
		var age: float = now - e[2]
		if age > 16.0 or shown >= 9:
			break
		var a := clampf(1.0 - (age - 12.0) / 4.0, 0.0, 1.0)
		var c: Color = e[1]
		_txt(Vector2(17, y + 1), e[0], 13, Color(0, 0, 0, a * 0.8))
		_txt(Vector2(16, y), e[0], 13, Color(c, a))
		_frame_panels.append(_text_rect(Vector2(16, y), e[0], 13))
		y += 17
		shown += 1


func _draw_top(pl: Ship) -> void:
	var fc: FleetCommander = battle.commanders[pl.faction_id]
	var ord: String = pl.get_meta("fleet_order", "")
	var cx := size.x * 0.5
	var phase := "CLOSING" if fc.phase == "approach" else "ENGAGED"
	var line := "%s  •  T+%s" % [phase, battle._fmt_time(battle.time)]
	if pl != battle.player:
		line = "SPECTATING %s  •  %s" % [pl.ship_name, line]
	if ord != "":
		line += "  •  FLEET ORDER: " + ord
	# Dark backing strip keeps the line readable against the bright limb of Earth.
	var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	draw_rect(Rect2(cx - w * 0.5 - 12, 5, w + 24, 24), Color(0, 0, 0, 0.45))
	_txt(Vector2(cx - 400, 22), line, 14, TEXT, HORIZONTAL_ALIGNMENT_CENTER, 800)
	var now := _now()
	if now - _flash_time < 2.5:
		_txt(Vector2(cx - 300, 70), _flash_text, 16, Color(0.6, 0.9, 1.0, clampf(2.5 - (now - _flash_time), 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 600)
	var blink := int(now * 3.0) % 2 == 0
	if pl.alive and pl.incoming > 0:
		var tmin := pl.min_impact_eta()
		var s := "TORPEDOES INBOUND: %d" % pl.incoming
		if tmin < INF:
			s += "   IMPACT %.1fs" % tmin
		_txt(Vector2(cx - 300, 48), s, 18, Color(1.0, 0.25, 0.2) if blink or tmin > 10.0 else Color(1.0, 0.6, 0.3), HORIZONTAL_ALIGNMENT_CENTER, 600)
	var max_stress := 0.0
	for c in pl.crew:
		if not c.dead():
			max_stress = maxf(max_stress, c.g_stress)
	if pl.alive and max_stress > 4.0 and blink:
		_txt(Vector2(cx - 300, size.y * 0.5 + 90), "G-LOC WARNING — REDUCE THRUST" + ("" if pl.juice else " OR ENABLE JUICE (J)"), 18, Color(1.0, 0.4, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 600)
	var pc: CrewMember = pl.stations.get("pilot")
	if pl.alive and not pl.derelict and (pc == null or not pc.capable()):
		var why := "PILOT UNCONSCIOUS" if pc != null and pc.unconscious else "HELM UNMANNED"
		_txt(Vector2(cx - 400, size.y * 0.5 - 70), why + " — NO MAIN DRIVE, RCS ON COMPUTER", 22, Color(1.0, 0.5, 0.4, 0.9 if blink else 0.6), HORIZONTAL_ALIGNMENT_CENTER, 800)
	if _down_text != "" and not _end_panel.visible:
		_txt(Vector2(cx - 400, size.y * 0.3), _down_text, 30, Color(1.0, 0.35, 0.3), HORIZONTAL_ALIGNMENT_CENTER, 800)
		_txt(Vector2(cx - 400, size.y * 0.3 + 30), "T: cycle camera between surviving ships   •   Esc: menu", 15, DIM, HORIZONTAL_ALIGNMENT_CENTER, 800)
	_draw_intro()
	if battle.time < 14.0 and not Game.autotest:
		_txt(Vector2(cx - 300, size.y - 30), "F1: controls   •   Mouse: aim   •   W: burn   •   LMB: railgun   •   Space: torpedo   •   P: fleet autopilot", 13, Color(DIM, clampf(14.0 - battle.time, 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 600)


## Opening title card: who you are, what the fleet expects of you.
func _draw_intro() -> void:
	const HOLD := 6.0
	const FADE := 1.5
	var t: float = battle.time
	if t > HOLD + FADE:
		return
	var a := clampf(minf(t / 0.6, (HOLD + FADE - t) / FADE), 0.0, 1.0)
	var pl: Ship = battle.player
	var cx := size.x * 0.5
	var y := size.y * 0.2
	var fcol: Color = ShipDefs.FACTION_INFO[pl.faction].hud_color
	draw_rect(Rect2(cx - 380, y - 44, 760, 132), Color(0, 0, 0, 0.5 * a))
	_txt(Vector2(cx - 380, y), "BATTLE ABOVE EARTH", 30, Color(TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, 760)
	_txt(Vector2(cx - 380, y + 28), "You command the %s  —  %s" % [pl.ship_name, pl.def.class_name], 16, Color(fcol, a), HORIZONTAL_ALIGNMENT_CENTER, 760)
	_txt(Vector2(cx - 380, y + 52), ShipDefs.ROLE_HINT.get(pl.role, ""), 13, Color(DIM, a), HORIZONTAL_ALIGNMENT_CENTER, 760)
	_txt(Vector2(cx - 380, y + 76), "F1 controls   •   P fleet autopilot   •   M tactical map", 13, Color(DIM, a * 0.8), HORIZONTAL_ALIGNMENT_CENTER, 760)


func _draw_hits() -> void:
	if show_tactical:
		return
	var now := _now()
	var y := size.y * 0.5 + 56
	if show_xray:
		var n := 0
		for h in _hits:
			if now - h[2] <= 5.0:
				n += 1
		y = size.y - 392 - n * 18
	for h in _hits:
		var age: float = now - h[2]
		if age > 5.0:
			continue
		var c: Color = h[1]
		_txt(Vector2(size.x * 0.5 - 400, y), h[0], 14, Color(c, clampf(5.0 - age, 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 800)
		var hr := _text_rect(Vector2.ZERO, h[0], 14)
		_frame_panels.append(Rect2(Vector2(size.x * 0.5 - minf(hr.size.x, 800.0) * 0.5, y - 14), Vector2(minf(hr.size.x, 800.0), 17)))
		y += 18


func _draw_help() -> void:
	var key_w := 170.0
	var w := 680.0
	var n := 0
	for sec in ControlsRef.SECTIONS:
		n += 1 + sec[1].size()
	var h := n * 19.0 + 34.0
	var r := Rect2((size.x - w) * 0.5, (size.y - h) * 0.5, w, h)
	_frame_panels.append(r)
	draw_rect(r, Color(0.02, 0.04, 0.08, 0.97))
	draw_rect(r, PANEL_BORDER, false, 1.0)
	var y := r.position.y + 26
	for sec in ControlsRef.SECTIONS:
		_txt(Vector2(r.position.x + 20, y), sec[0], 14, Color(0.5, 0.8, 1.0))
		y += 19
		for row in sec[1]:
			_txt(Vector2(r.position.x + 32, y), row[0], 14, Color(0.95, 0.75, 0.4))
			_txt(Vector2(r.position.x + 32 + key_w, y), row[1], 14, TEXT)
			y += 19
