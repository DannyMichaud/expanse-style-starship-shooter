class_name HudDock
extends RefCounted
## Bottom-Center Expanse CIC Command & Weapons Dock + Tactile Reticle Hit-Marker.
## Renders three scannable zones (Drive & Maneuver, Weapons Readiness, Crew & Systems)
## exclusively for the active player ship (hidden in observer/spectate and overlays),
## with zero per-frame allocations and null-safe FlightAssist / FireControl bindings.

const G := 9.81
const TORP_RELOAD_S := 2.5

const HM_NONE := 0
const HM_BOUNCE := 1
const HM_HIT := 2
const HM_PEN := 3
const HM_KILL := 4

const COL_SAFE := Color(0.32, 0.88, 0.48)
const COL_JUICE := Color(0.32, 0.88, 0.92)
const COL_WARN := Color(0.98, 0.74, 0.24)
const COL_DANGER := Color(0.98, 0.28, 0.22)
const COL_CYAN := Color(0.38, 0.92, 1.0)
const COL_MUTED := Color(0.56, 0.64, 0.72)
const COL_PILL_BG := Color(0.06, 0.09, 0.13, 0.78)
const COL_PILL_BORDER := Color(0.42, 0.56, 0.72, 0.36)

const SUBSYS_SHORT := {
	"auto": "AUTO",
	"reactor": "REAC",
	"drive": "DRV",
	"weapons": "WPN",
	"cic": "CIC",
	"bow": "BOW",
	"midship": "MID",
	"aft": "AFT",
	"joints": "JNT",
	"custom": "PIN",
}

# Preallocated hit-marker geometry buffers (zero per-frame allocations).
var _hm_time := -100.0
var _hm_kind := HM_NONE
var _hm_pts := PackedVector2Array()
var _hm_sh := PackedVector2Array()
var _hm_tick := PackedVector2Array()

# Preallocated dock caret / divider scratch buffers.
var _caret := PackedVector2Array()
var _divs := PackedVector2Array()
# Interactive hitboxes populated during draw_dock (clickable when cursor is visible).
var _hit_rects: Array = []          # [Rect2, String action_id]
var _throttle_rect := Rect2()
var _dock_rect_cached := Rect2()
var _hover_pos := Vector2(-9999.0, -9999.0)


func _init() -> void:
	_hm_pts.resize(8)
	_hm_sh.resize(8)
	_hm_tick.resize(8)
	_caret.resize(3)
	_divs.resize(4)


# --- Null-safe Cross-Branch Telemetry Helpers ---------------------------------

static func get_flight_assist(ctl: PlayerController) -> Object:
	if ctl == null:
		return null
	var fa: Variant = ctl.get(&"flight_assist")
	return fa as Object if fa is Object else null


static func get_fire_control(ctl: PlayerController) -> Object:
	if ctl == null:
		return null
	var fc: Variant = ctl.get(&"fire_control")
	return fc as Object if fc is Object else null


static func get_fc_status(fc: Object) -> Dictionary:
	if fc == null:
		return {}
	var st: Variant = fc.get(&"status")
	return st as Dictionary if st is Dictionary else {}


static func get_target_subsystem(pl: Ship) -> String:
	if pl == null:
		return "auto"
	var sub: Variant = pl.get(&"target_subsystem")
	if sub is String and not (sub as String).is_empty():
		return sub as String
	return "auto"


static func safe_dry_g(pl: Ship) -> float:
	if pl == null:
		return 4.5
	var max_g: float = maxf(float(pl.def.max_g), 1.0)
	var min_tol := 4.5
	var found := false
	for c in pl.crew:
		if c.hp > CrewMember.INCAP_HP and not c.unconscious:
			if not found or c.g_tolerance < min_tol:
				min_tol = c.g_tolerance
				found = true
	return clampf(min_tol + 0.5, 2.5, minf(max_g, 5.5))


static func safe_g_ceiling(pl: Ship, fa: Object) -> float:
	if pl == null:
		return 4.5
	if fa != null and fa.has_method(&"safe_g_limit"):
		var v: Variant = fa.call(&"safe_g_limit", pl)
		if v is float or v is int:
			return float(v)
	var max_g: float = maxf(float(pl.def.max_g), 1.0)
	if pl.juice:
		return minf(max_g, 8.5)
	return safe_dry_g(pl)


static func primary_railgun(pl: Ship) -> Railgun:
	var best: Railgun = null
	for r in pl.railguns:
		if best == null:
			best = r
		elif r.module.functional() and not best.module.functional():
			best = r
		elif r.module.functional() == best.module.functional() and r.charge > best.charge:
			best = r
	return best


# --- Tactile Reticle Hit-Marker -----------------------------------------------

func trigger_hit_marker(now: float, kind: int) -> void:
	if kind <= HM_NONE:
		return
	var active_dur := _hm_duration(_hm_kind)
	if now - _hm_time < active_dur * 0.65 and kind < _hm_kind:
		return
	_hm_time = now
	_hm_kind = kind


func register_hit_marker_name(now: float, kind_name: String) -> void:
	match kind_name:
		"kill":
			trigger_hit_marker(now, HM_KILL)
		"pen", "module", "crit", "subsystem":
			trigger_hit_marker(now, HM_PEN)
		"bounce", "ricochet":
			trigger_hit_marker(now, HM_BOUNCE)
		_:
			trigger_hit_marker(now, HM_HIT)


static func _hm_duration(kind: int) -> float:
	match kind:
		HM_KILL:
			return 0.62
		HM_PEN:
			return 0.44
		_:
			return 0.34


func draw_hit_marker(ci: CanvasItem, center: Vector2, now: float) -> void:
	if _hm_kind == HM_NONE:
		return
	var age := now - _hm_time
	var dur := _hm_duration(_hm_kind)
	if age < 0.0 or age >= dur:
		_hm_kind = HM_NONE
		return
	var t := age / dur
	var ease_out := 1.0 - (1.0 - t) * (1.0 - t)
	var alpha := clampf(1.0 - maxf(0.0, (t - 0.22) / 0.78), 0.0, 1.0)

	var inner := 6.0 + ease_out * (8.5 if _hm_kind == HM_KILL else (6.5 if _hm_kind == HM_PEN else 5.0))
	var arm := 7.0 + (5.5 if _hm_kind == HM_KILL else (3.5 if _hm_kind == HM_PEN else 2.0)) * (1.0 - 0.3 * t)
	var outer := inner + arm

	var col: Color
	var width := 2.0
	match _hm_kind:
		HM_BOUNCE:
			col = Color(0.84, 0.90, 0.96, alpha * 0.82)
			width = 1.6
		HM_HIT:
			col = Color(1.0, 0.88, 0.46, alpha * 0.95)
			width = 2.1
		HM_PEN:
			col = Color(0.32, 0.96, 1.0, alpha)
			width = 2.4
		_:  # HM_KILL
			var pulse := 0.5 + 0.5 * sin(age * 28.0)
			col = Color(1.0, 0.24, 0.18).lerp(Color(1.0, 0.86, 0.32), 0.35 + 0.45 * pulse)
			col.a = alpha
			width = 2.8

	var cx := center.x
	var cy := center.y
	var d_in := inner * 0.70710678
	var d_out := outer * 0.70710678

	_hm_pts[0] = Vector2(cx - d_in, cy - d_in); _hm_pts[1] = Vector2(cx - d_out, cy - d_out)
	_hm_pts[2] = Vector2(cx + d_in, cy - d_in); _hm_pts[3] = Vector2(cx + d_out, cy - d_out)
	_hm_pts[4] = Vector2(cx - d_in, cy + d_in); _hm_pts[5] = Vector2(cx - d_out, cy + d_out)
	_hm_pts[6] = Vector2(cx + d_in, cy + d_in); _hm_pts[7] = Vector2(cx + d_out, cy + d_out)

	for i in 8:
		_hm_sh[i] = _hm_pts[i] + Vector2(1.0, 1.0)
	ci.draw_multiline(_hm_sh, Color(0.0, 0.0, 0.0, alpha * 0.72), width + 1.6)
	ci.draw_multiline(_hm_pts, col, width)

	if _hm_kind == HM_PEN:
		# Subtle inner cyan accent diamond ticks for subsystem/module penetration.
		var r_acc := inner + 1.5
		ci.draw_arc(center, r_acc, 0.0, TAU, 20, Color(0.45, 0.98, 1.0, alpha * 0.48), 1.2)
	elif _hm_kind == HM_KILL:
		# Expanding crimson-gold kill confirmation ring + outer double-ticks.
		var r_ring := 9.0 + ease_out * 22.0
		ci.draw_arc(center, r_ring, 0.0, TAU, 28, Color(1.0, 0.86, 0.34, alpha * 0.75), 1.8)
		var o2 := (outer + 3.5) * 0.70710678
		var o3 := (outer + 7.0) * 0.70710678
		_hm_tick[0] = Vector2(cx - o2, cy - o2); _hm_tick[1] = Vector2(cx - o3, cy - o3)
		_hm_tick[2] = Vector2(cx + o2, cy - o2); _hm_tick[3] = Vector2(cx + o3, cy - o3)
		_hm_tick[4] = Vector2(cx - o2, cy + o2); _hm_tick[5] = Vector2(cx - o3, cy + o3)
		_hm_tick[6] = Vector2(cx + o2, cy + o2); _hm_tick[7] = Vector2(cx + o3, cy + o3)
		ci.draw_multiline(_hm_tick, Color(1.0, 0.88, 0.36, alpha * 0.9), 2.0)


# --- Bottom-Center CIC Command & Weapons Dock ---------------------------------

func should_draw(hud: Hud, pl: Ship) -> bool:
	var battle: Node = hud.battle
	if battle == null or battle.observer or pl == null:
		return false
	if pl != battle.player or not pl.alive or pl.derelict:
		return false
	if hud.show_tactical or hud.show_xray or hud.show_help:
		return false
	return true


func dock_rect(hud: Hud) -> Rect2:
	var sx: float = hud.size.x
	var sy: float = hud.size.y
	var left_edge := 350.0   # 10 px clear of compact Ship Panel (x: 16..340)
	var crew_w := minf(344.0, maxf(304.0, sx * 0.215))
	var right_edge := sx - 16.0 - crew_w - 10.0   # 10 px clear of Crew Panel
	var avail := maxf(520.0, right_edge - left_edge)
	var w := clampf(avail, 560.0, 820.0)
	var h := 112.0
	var x := clampf((sx - w) * 0.5, left_edge, maxf(left_edge, right_edge - w))
	return Rect2(x, sy - 16.0 - h, w, h)


func set_hover_pos(p: Vector2) -> void:
	_hover_pos = p


func handle_click(hud: Hud, mp: Vector2) -> bool:
	if hud == null or hud.battle == null or hud.battle.player == null:
		return false
	if not should_draw(hud, hud.battle.player):
		return false
	if not _dock_rect_cached.has_point(mp):
		return false
	# Direct click on G-Throttle gauge sets exact burn G cleanly!
	if _throttle_rect.has_point(mp):
		var pl: Ship = hud.battle.player
		var ctl: PlayerController = hud.battle.controller
		if pl != null and ctl != null:
			var frac := clampf((mp.x - _throttle_rect.position.x) / maxf(_throttle_rect.size.x, 1.0), 0.0, 1.0)
			ctl.throttle_g = snappedf(clampf(frac * float(pl.def.max_g), 0.5, float(pl.def.max_g)), 0.5)
			if hud.battle.sfx != null:
				hud.battle.sfx.play("ui_click", -3.0, 1.0)
			return true
	for entry in _hit_rects:
		var er: Rect2 = entry[0]
		if er.has_point(mp):
			var act: String = entry[1]
			if act == "cycle_preset":
				var fa := get_flight_assist(hud.battle.controller)
				var cur_p := int(fa.get(&"active_preset")) if fa != null else 0
				var next_p := (cur_p % 4) + 1
				act = "throttle_preset_%d" % next_p
			_dispatch_action(act)
			return true
	return true   # absorb stray click inside dock


func _dispatch_action(action: String) -> void:
	if action.is_empty() or not InputMap.has_action(action):
		return
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	var ev_up := InputEventAction.new()
	ev_up.action = action
	ev_up.pressed = false
	Input.parse_input_event(ev_up)


func _reg_hit(r: Rect2, action: String) -> void:
	if not action.is_empty():
		_hit_rects.append([r, action])


func _is_hovered(r: Rect2) -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and r.has_point(_hover_pos)


func draw_dock(hud: Hud, ci: CanvasItem, pl: Ship) -> void:
	_hit_rects.clear()
	_throttle_rect = Rect2()
	if not should_draw(hud, pl):
		_dock_rect_cached = Rect2()
		return
	var r := dock_rect(hud)
	_dock_rect_cached = r
	hud._panel(r)

	var ctl: PlayerController = hud.battle.controller
	var fa := get_flight_assist(ctl)
	var fc := get_fire_control(ctl)
	var fc_st := get_fc_status(fc)
	var pal: Dictionary = HudTactical.palette(pl)
	var compact := r.size.x < 710.0
	var now: float = hud._now()

	# Proportional 3-zone split: Drive (34%) | Weapons (38%) | Crew & Systems (28%)
	var pad := 10.0 if compact else 12.0
	var inner_x := r.position.x + pad
	var inner_w := r.size.x - pad * 2.0
	var w_drive := floorf(inner_w * 0.34)
	var w_wpn := floorf(inner_w * 0.38)
	var w_sys := inner_w - w_drive - w_wpn

	var x_drive := inner_x
	var x_wpn := x_drive + w_drive + 8.0
	var x_sys := x_drive + w_drive + w_wpn + 8.0

	# Crisp vertical section dividers.
	var div_y0 := r.position.y + 10.0
	var div_y1 := r.end.y - 10.0
	_divs[0] = Vector2(x_drive + w_drive + 3.0, div_y0)
	_divs[1] = Vector2(x_drive + w_drive + 3.0, div_y1)
	_divs[2] = Vector2(x_drive + w_drive + w_wpn + 3.0, div_y0)
	_divs[3] = Vector2(x_drive + w_drive + w_wpn + 3.0, div_y1)
	ci.draw_multiline(_divs, Color(pal.border, 0.58), 1.2)

	_draw_drive_zone(hud, ci, Rect2(x_drive, r.position.y + 8.0, w_drive - 5.0, r.size.y - 16.0), pl, ctl, fa, pal, compact, now)
	_draw_weapons_zone(hud, ci, Rect2(x_wpn, r.position.y + 8.0, w_wpn - 12.0, r.size.y - 16.0), pl, ctl, fc, fc_st, pal, compact, now)
	_draw_systems_zone(hud, ci, Rect2(x_sys, r.position.y + 8.0, w_sys - 8.0, r.size.y - 16.0), pl, ctl, pal, compact)


func _draw_drive_zone(hud: Hud, ci: CanvasItem, zr: Rect2, pl: Ship, ctl: PlayerController,
		fa: Object, pal: Dictionary, compact: bool, now: float) -> void:
	var x := zr.position.x
	var y := zr.position.y
	var w := zr.size.x
	var max_g: float = maxf(float(pl.def.max_g), 1.0)
	var set_g: float = clampf(ctl.throttle_g, 0.0, max_g)
	var act_g: float = clampf(pl.g_load, 0.0, max_g)
	var dry_g := safe_dry_g(pl)
	if fa != null and fa.has_method(&"dry_safe_g_limit"):
		var dv: Variant = fa.call(&"dry_safe_g_limit", pl)
		if dv is float or dv is int:
			dry_g = clampf(float(dv), 1.0, max_g)
	var juice_g := minf(max_g, maxf(dry_g + 0.5, 8.5))
	if fa != null and fa.has_method(&"juice_safe_g_limit"):
		var jv: Variant = fa.call(&"juice_safe_g_limit", pl)
		if jv is float or jv is int:
			juice_g = clampf(float(jv), dry_g, max_g)
	var safe_lim := safe_g_ceiling(pl, fa)

	var tier_lbl := "COMBAT"
	if fa != null and fa.has_method(&"throttle_tier"):
		var tv: Variant = fa.call(&"throttle_tier", set_g, pl)
		if tv is String and not (tv as String).is_empty():
			tier_lbl = tv as String
	else:
		if set_g <= 1.25:
			tier_lbl = "CRUISE"
		elif set_g <= dry_g + 0.1:
			tier_lbl = "COMBAT"
		elif set_g <= juice_g + 0.1:
			tier_lbl = "HIGH-G"
		else:
			tier_lbl = "OVERDRV" if compact else "OVERDRIVE"

	var tier_col := COL_SAFE
	if set_g > juice_g + 0.05:
		tier_col = COL_DANGER
	elif set_g > safe_lim + 0.05:
		tier_col = COL_WARN
	elif set_g > dry_g + 0.05:
		tier_col = COL_JUICE

	var cruise_on := bool(fa.get(&"cruise_burn")) if fa != null else false
	var jink_on := bool(fa.get(&"evasive_jink")) if fa != null else false

	# Row 1: Header + active mode chip(s) + clean G telemetry.
	hud._txt(Vector2(x, y + 12.5), "THRUST", 11, Hud.DIM)
	var hx := x + 48.0
	hud._txt(Vector2(hx, y + 12.5), tier_lbl, 11, tier_col)
	if cruise_on or jink_on:
		var mode_tag := "CRUISE·JINK" if (cruise_on and jink_on) else ("CRUISE" if cruise_on else "JINK")
		var mcol := COL_CYAN if cruise_on else COL_JUICE
		hud._txt(Vector2(hx + hud._str_width(tier_lbl, 11) + 6.0, y + 12.5), mode_tag, 10, mcol)
	var g_readout := "%.1fg / %.1fg" % [act_g, set_g] if act_g > 0.05 else "SET %.1fg" % set_g
	var act_col := COL_DANGER if act_g > juice_g else (COL_WARN if act_g > safe_lim else (COL_SAFE if act_g > 0.05 else Hud.TEXT))
	hud._txt_raw(Vector2(x, y + 12.5), g_readout, 11, act_col, HORIZONTAL_ALIGNMENT_RIGHT, w)

	# Row 2: Visual Segmented G-Throttle Gauge (Safe Green / Juice Cyan-Amber / G-LOC Red).
	var gy := y + 21.0
	var gh := 18.0
	var gr := Rect2(x, gy, w, gh)
	_throttle_rect = gr
	ci.draw_rect(gr, Color(0.03, 0.05, 0.08, 0.94))

	var f_dry := clampf(dry_g / max_g, 0.05, 1.0)
	var f_jce := clampf(juice_g / max_g, f_dry, 1.0)
	var w_safe := w * f_dry
	var w_jce := w * (f_jce - f_dry)
	var w_dng := maxf(0.0, w - w_safe - w_jce)

	var jce_band_col := COL_JUICE if pl.juice else COL_WARN
	ci.draw_rect(Rect2(x, gy, w_safe, gh), Color(COL_SAFE, 0.22))
	if w_jce > 0.5:
		ci.draw_rect(Rect2(x + w_safe, gy, w_jce, gh), Color(jce_band_col, 0.24))
	if w_dng > 0.5:
		ci.draw_rect(Rect2(x + w_safe + w_jce, gy, w_dng, gh), Color(COL_DANGER, 0.28))

	# Actual G live fill segmented across the three bands.
	var act_w := w * clampf(act_g / max_g, 0.0, 1.0)
	if act_w > 0.5:
		var a1 := minf(act_w, w_safe)
		if a1 > 0.0:
			ci.draw_rect(Rect2(x, gy + 2.0, a1, gh - 4.0), Color(COL_SAFE, 0.90))
		var a2 := clampf(act_w - w_safe, 0.0, w_jce)
		if a2 > 0.0:
			ci.draw_rect(Rect2(x + w_safe, gy + 2.0, a2, gh - 4.0), Color(jce_band_col, 0.92))
		var a3 := maxf(0.0, act_w - w_safe - w_jce)
		if a3 > 0.0:
			var pulse := 0.84 + 0.16 * sin(now * 6.0)
			ci.draw_rect(Rect2(x + w_safe + w_jce, gy + 2.0, a3, gh - 4.0), Color(COL_DANGER, 0.96 * pulse))

	# Band separator ticks + outer hairline border.
	if w_safe > 2.0 and w_safe < w - 2.0:
		ci.draw_line(Vector2(x + w_safe, gy), Vector2(x + w_safe, gy + gh), Color(COL_SAFE, 0.80), 1.4)
	if f_jce < 0.99 and w_safe + w_jce < w - 2.0:
		ci.draw_line(Vector2(x + w_safe + w_jce, gy), Vector2(x + w_safe + w_jce, gy + gh), Color(COL_DANGER, 0.85), 1.4)
	ci.draw_rect(gr, Color(pal.accent_hi if _is_hovered(gr) else pal.border, 0.85 if _is_hovered(gr) else 0.65), false, 1.2)

	# ACTUAL g crisp vertical needle.
	if act_w > 1.0:
		var ax := x + act_w
		ci.draw_line(Vector2(ax, gy - 1.0), Vector2(ax, gy + gh + 1.0), Color(1.0, 1.0, 1.0, 0.95), 1.8)

	# SET g bright caret marker on top edge of gauge.
	var sx_pos := x + w * clampf(set_g / max_g, 0.0, 1.0)
	_caret[0] = Vector2(sx_pos, gy + 4.0)
	_caret[1] = Vector2(sx_pos - 4.5, gy - 3.5)
	_caret[2] = Vector2(sx_pos + 4.5, gy - 3.5)
	ci.draw_colored_polygon(_caret, Color(1.0, 0.95, 0.72, 0.98))
	ci.draw_line(Vector2(sx_pos, gy + 1.0), Vector2(sx_pos, gy + gh - 1.0), Color(1.0, 0.96, 0.76, 0.88), 1.6)

	# Crisp band labels beneath gauge (SAFE / JUICE / G-LOC).
	var sy_lbl := gy + gh + 12.0
	var show_gloc := w_dng >= 26.0
	var gloc_left := x + w - 38.0
	var safe_right := x + 4.0
	if w_safe >= 36.0:
		var sx_lbl := maxf(x + 4.0, x + w_safe * 0.5 - 14.0)
		if not show_gloc or sx_lbl + 30.0 < gloc_left:
			hud._txt(Vector2(sx_lbl, sy_lbl), "SAFE", 10, Color(COL_SAFE, 0.85))
			safe_right = sx_lbl + 30.0
	if w_jce >= 36.0:
		var jlbl := "JUICE" if pl.juice else "HIGH"
		var jw := 34.0 if pl.juice else 28.0
		var jx_lbl := clampf(x + w_safe + w_jce * 0.5 - jw * 0.5, safe_right + 4.0, (gloc_left - jw - 4.0) if show_gloc else (x + w - jw))
		if jx_lbl >= safe_right + 3.0 and (not show_gloc or jx_lbl + jw <= gloc_left - 3.0):
			hud._txt(Vector2(jx_lbl, sy_lbl), jlbl, 10, Color(jce_band_col, 0.85))
	if show_gloc:
		hud._txt(Vector2(x, sy_lbl), "G-LOC", 10, Color(COL_DANGER, 0.88), HORIZONTAL_ALIGNMENT_RIGHT, w)

	# Row 3: Three clear, full-word core maneuver pills: [W] BURN | [S] BRAKE | [1-4] G-LIMIT
	var ph := 32.0
	var py := zr.end.y - ph
	var gap := 5.0
	var match_st: String = str(fa.get(&"match_state")) if fa != null else "IDLE"
	if fa == null and Input.is_action_pressed("flip_burn") and not hud.battle.player_autopilot:
		var ref_v := pl.target.velocity if (pl.target != null and not pl.target.is_out()) else Vector3.ZERO
		var dv := (pl.velocity - ref_v).length()
		if dv < 2.0:
			match_st = "MATCHED"
		elif pl.drive_g > 0.05:
			match_st = "BRAKING"
		else:
			match_st = "FLIPPING"
	var active_preset := int(fa.get(&"active_preset")) if fa != null else 0
	var burning := Input.is_action_pressed("thrust") or pl.drive_g > 0.05 or cruise_on

	var m_lbl := "BRAKE"
	var m_active := match_st != "IDLE" and match_st != ""
	var m_col := COL_CYAN
	if match_st == "FLIPPING":
		m_lbl = "FLIPPING"
		m_col = COL_WARN
	elif match_st == "BRAKING":
		m_lbl = "BRAKING"
		m_col = COL_CYAN
	elif match_st == "RCS NULL":
		m_lbl = "NULLING"
		m_col = COL_JUICE
	elif match_st == "MATCHED":
		m_lbl = "MATCHED"
		m_col = COL_SAFE

	var tier_pill := "G-LIMIT" if (active_preset < 1 or active_preset > 4) else ("G%d · %.0fg" % [active_preset, set_g] if is_equal_approx(set_g, roundf(set_g)) else "G%d · %.1fg" % [active_preset, set_g])
	var p_w := (w - gap * 2.0) / 3.0
	var r0 := Rect2(x, py, p_w, ph)
	var r1 := Rect2(x + p_w + gap, py, p_w, ph)
	# The hold keys are useful in flight. With the pointer released, use
	# the same space for controls that can be toggled with one click.
	if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		_reg_hit(r0, "cruise_burn")
		_reg_hit(r1, "evasive_jink")
		_draw_sys_pill(hud, ci, r0, "5", "CRUISE", cruise_on, COL_CYAN, _is_hovered(r0))
		_draw_sys_pill(hud, ci, r1, "N", "JINK", jink_on, COL_JUICE, _is_hovered(r1))
	else:
		_draw_sys_pill(hud, ci, r0, "W", "CRUISE" if cruise_on else "BURN", burning and not m_active, COL_CYAN if cruise_on else pal.accent)
		_draw_sys_pill(hud, ci, r1, "S", m_lbl, m_active, m_col)
	var r2 := Rect2(x + (p_w + gap) * 2.0, py, w - (p_w + gap) * 2.0, ph)
	_reg_hit(r2, "cycle_preset")
	_draw_sys_pill(hud, ci, r2, "1-4", tier_pill, active_preset >= 1 and active_preset <= 4, tier_col, _is_hovered(r2))


func _draw_weapons_zone(hud: Hud, ci: CanvasItem, zr: Rect2, pl: Ship, ctl: PlayerController,
		_fc: Object, fc_st: Dictionary, pal: Dictionary, compact: bool, now: float) -> void:
	var x := zr.position.x
	var y := zr.position.y
	var w := zr.size.x

	# --- Row 1: [LMB] Railgun charge bar + clear state badge (show [L] for pointer input or a mode change) ---
	var rg := primary_railgun(pl)
	var row1_y := y + 2.0
	var row_h := 25.0
	var key_w := 44.0
	_draw_keycap(hud, ci, Rect2(x, row1_y, key_w, row_h), "LMB", Input.is_action_pressed("fire_railgun"), pal.accent)
	var rm_short: String = str(fc_st.get("rail_mode_short", "AST"))
	var rm_id: int = int(fc_st.get("rail_mode", FireControl.RailMode.ASSIST))
	var bar_x := x + key_w + 6.0
	if rm_id != FireControl.RailMode.ASSIST or Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		var rm_w := 46.0 if compact else 52.0
		var rm_col := COL_CYAN if rm_id == FireControl.RailMode.MANUAL else COL_JUICE
		var rm_r := Rect2(x + key_w + 4.0, row1_y, rm_w, row_h)
		_reg_hit(rm_r, "rail_mode")
		var rm_hov := _is_hovered(rm_r)
		ci.draw_rect(rm_r, Color(rm_col, 0.34 if rm_hov else 0.22))
		ci.draw_rect(rm_r, Color(rm_col.lightened(0.2) if rm_hov else rm_col, 0.90), false, 1.1)
		hud._txt(Vector2(rm_r.position.x + 2.0, row1_y + 17.0), "L %s" % rm_short, 10, Color.WHITE if rm_hov else rm_col.lightened(0.18), HORIZONTAL_ALIGNMENT_CENTER, rm_w - 4.0)
		bar_x = rm_r.end.x + 6.0

	var badge_w := 74.0 if compact else 86.0
	var bar_w := maxf(40.0, w - (bar_x - x) - badge_w - 6.0)

	var rg_badge := "NO RAIL"
	var rg_col := COL_MUTED
	var rg_charge := 0.0
	if rg != null:
		rg_charge = clampf(rg.charge, 0.0, 1.0)
		var state_raw := _resolve_rail_state(pl, ctl, rg, fc_st)
		rg_badge = state_raw[0]
		rg_col = state_raw[1]

	# Multi-railgun segmented military bar(s) via CicTheme.draw_segmented_bar.
	var n_rg := pl.railguns.size()
	var bar_bg := Color(0.05, 0.07, 0.10, 0.90)
	if n_rg <= 1:
		var br := Rect2(bar_x, row1_y + 5.0, bar_w, 15.0)
		CicTheme.draw_segmented_bar(ci, br, rg_charge if rg != null else 0.0, 10, rg_col, bar_bg)
		ci.draw_rect(br, Color(rg_col, 0.50), false, 1.0)
	else:
		var seg_gap := 4.0
		var seg_w := (bar_w - seg_gap * float(n_rg - 1)) / float(n_rg)
		for i in n_rg:
			var r_i: Railgun = pl.railguns[i]
			var br := Rect2(bar_x + float(i) * (seg_w + seg_gap), row1_y + 5.0, seg_w, 15.0)
			var sc := COL_CYAN if r_i.ready_to_fire() else (COL_DANGER if not r_i.module.functional() else COL_WARN)
			CicTheme.draw_segmented_bar(ci, br, clampf(r_i.charge, 0.0, 1.0), 5, sc, bar_bg)
			ci.draw_rect(br, Color(sc, 0.50), false, 1.0)

	var badge_r := Rect2(x + w - badge_w, row1_y, badge_w, row_h)
	var badge_alpha := 0.22
	if rg_badge == "LOCKED":
		badge_alpha = 0.28 + 0.10 * sin(now * 6.0)
	ci.draw_rect(badge_r, Color(rg_col, badge_alpha))
	ci.draw_rect(badge_r, Color(rg_col, 0.85), false, 1.1)
	hud._txt(Vector2(badge_r.position.x + 2.0, row1_y + 17.0), hud._fit(rg_badge, badge_w - 4.0, 11), 11, rg_col.lightened(0.15), HORIZONTAL_ALIGNMENT_CENTER, badge_w - 4.0)

	# --- Row 2: [SPC] Torpedo tubes + ammo count + [G] Salvo pill ---
	var row2_y := y + 33.0
	var spc_w := 44.0
	var torp_ok := pl.can_launch_torpedo()
	var torp_col := COL_CYAN if (torp_ok and pl.target != null and not pl.target.is_out()) else (COL_WARN if torp_ok else COL_MUTED)
	var spc_r := Rect2(x, row2_y, spc_w, row_h)
	_reg_hit(spc_r, "launch_torpedo")
	_draw_keycap(hud, ci, spc_r, "SPC", _is_hovered(spc_r), torp_col)

	var salvo_n := maxi(pl.tubes.size(), 2)
	if fc_st.has("salvo_size"):
		salvo_n = int(fc_st.get("salvo_size", salvo_n))
	var salvo_lbl := "x%d" % salvo_n
	if fc_st.has("salvo_label"):
		var sl: String = str(fc_st.get("salvo_label", ""))
		if not sl.is_empty():
			salvo_lbl = sl
	var ammo_txt := "%d/%d" % [pl.torpedoes_left, pl.torpedoes_max]
	var salvo_txt := ("K SALVO %s" % salvo_lbl) if not compact else ("K %s" % salvo_lbl)
	var salvo_w := 82.0 if not compact else 50.0
	var ammo_w := 44.0 if not compact else 38.0
	var pips_x := x + spc_w + 6.0
	var pips_w := maxf(36.0, w - spc_w - salvo_w - ammo_w - 20.0)

	var n_tubes := pl.tubes.size()
	var torp_st: String = str(fc_st.get("torp_status", ""))
	if n_tubes > 0:
		if not torp_ok:
			var bad_lbl := torp_st if (torp_st == "MAG OUT" or torp_st == "CREW DOWN" or torp_st == "EMPTY" or torp_st == "NO TUBES") else ("EMPTY" if pl.torpedoes_left <= 0 else "OFFLINE")
			var bad_col := COL_DANGER if bad_lbl != "EMPTY" else COL_WARN
			var br := Rect2(pips_x, row2_y + 4.0, pips_w, 17.0)
			ci.draw_rect(br, Color(bad_col, 0.16))
			ci.draw_rect(br, Color(bad_col, 0.62), false, 1.0)
			hud._txt(Vector2(br.position.x + 2.0, row2_y + 16.5), hud._fit(bad_lbl, pips_w - 4.0, 10), 10, bad_col.lightened(0.12), HORIZONTAL_ALIGNMENT_CENTER, pips_w - 4.0)
		else:
			var fc_prog: Variant = fc_st.get("tube_progress")
			var use_fc_prog := fc_prog is PackedFloat32Array and (fc_prog as PackedFloat32Array).size() == n_tubes
			var pgap := 4.0
			var pip_w := minf(26.0, (pips_w - pgap * float(n_tubes - 1)) / float(n_tubes))
			var pip_h := 17.0
			var pip_y := row2_y + 4.0
			for ti in n_tubes:
				var frac: float
				if use_fc_prog:
					frac = clampf((fc_prog as PackedFloat32Array)[ti], 0.0, 1.0)
				else:
					var cd: float = pl.tube_cd[ti] if ti < pl.tube_cd.size() else 0.0
					frac = clampf(1.0 - cd / TORP_RELOAD_S, 0.0, 1.0)
				var pr := Rect2(pips_x + float(ti) * (pip_w + pgap), pip_y, pip_w, pip_h)
				ci.draw_rect(pr, Color(0.05, 0.08, 0.12, 0.92))
				if frac >= 0.995:
					ci.draw_rect(Rect2(pr.position.x + 1.5, pr.position.y + 1.5, pr.size.x - 3.0, pr.size.y - 3.0), COL_CYAN)
					ci.draw_rect(pr, Color(0.75, 0.98, 1.0, 0.95), false, 1.2)
				else:
					var fill_h := (pr.size.y - 3.0) * frac
					ci.draw_rect(Rect2(pr.position.x + 1.5, pr.end.y - 1.5 - fill_h, pr.size.x - 3.0, fill_h), COL_WARN)
					ci.draw_rect(pr, Color(COL_WARN, 0.72), false, 1.0)
	else:
		hud._txt(Vector2(pips_x, row2_y + 16.5), "NO TUBES", 11, COL_MUTED)

	# Ammo count + clickable salvo badge.
	var ammo_x := x + w - salvo_w - ammo_w - 8.0
	var ammo_col := COL_DANGER if pl.torpedoes_left == 0 else (COL_WARN if pl.torpedoes_left <= maxi(2, pl.torpedoes_max / 4) else Hud.TEXT)
	hud._txt_raw(Vector2(ammo_x, row2_y + 17.0), ammo_txt, 12, ammo_col, HORIZONTAL_ALIGNMENT_RIGHT, ammo_w)
	var sr := Rect2(x + w - salvo_w, row2_y, salvo_w, row_h)
	_reg_hit(sr, "torpedo_salvo_size")
	var sr_hov := _is_hovered(sr)
	ci.draw_rect(sr, Color(COL_CYAN, 0.30 if sr_hov else (0.16 if torp_ok else 0.06)))
	ci.draw_rect(sr, Color(COL_CYAN, 0.90 if sr_hov else (0.58 if torp_ok else 0.25)), false, 1.1)
	hud._txt(Vector2(sr.position.x, row2_y + 17.0), salvo_txt, 10, Color.WHITE if sr_hov else (COL_CYAN if torp_ok else COL_MUTED), HORIZONTAL_ALIGNMENT_CENTER, salvo_w)

	# --- Row 3: [V] PDC Mode pill (clean single pill unless strafing / manual / custom VIP) ---
	var row3_h := 32.0
	var row3_y := zr.end.y - row3_h
	var pdc_ok := pl.functional_pdc_count()
	var pdc_tot := pl.pdcs.size()
	var pdc_lbl := ""
	var pdc_col := Hud.TEXT
	var vip_lbl := ""
	var vip_active := false

	match pl.pdc_mode:
		Ship.PdcMode.NET_AUTO:
			if pl.pdc_net_node != null:
				var cl: PdcNetwork.Cluster = pl.pdc_net_node
				pdc_lbl = "PDC: NET  %d/%d" % [pdc_ok, pdc_tot]
				pdc_col = Color(0.42, 0.96, 0.78)
				if cl.custom_vip != null:
					vip_lbl = "VIP:" + PdcNetwork.short_name(cl.custom_vip).left(5)
					vip_active = true
				elif cl.cover_policy != "auto":
					vip_lbl = cl.policy_short()
					vip_active = true
			else:
				pdc_lbl = "PDC: AUTO  %d/%d" % [pdc_ok, pdc_tot]
				pdc_col = Color(0.76, 0.88, 1.0)
		Ship.PdcMode.FULL_AUTO:
			pdc_lbl = "PDC: FREE FIRE  %d/%d" % [pdc_ok, pdc_tot]
			pdc_col = Color(0.76, 0.88, 1.0)
		Ship.PdcMode.DEFENSIVE:
			pdc_lbl = "PDC: DEFENSE  %d/%d" % [pdc_ok, pdc_tot]
			pdc_col = Color(0.50, 0.84, 1.0)
		Ship.PdcMode.MANUAL:
			pdc_lbl = "PDC: MANUAL  %d/%d" % [pl.pdc_manual_arcs, pdc_ok]
			pdc_col = COL_CYAN
			vip_lbl = "FIRING" if pl.pdc_manual_fire else "HOLD Z"
			vip_active = pl.pdc_manual_fire

	var strafing := pl.pdc_manual_override
	var can_select_vip := pl.pdc_mode == Ship.PdcMode.NET_AUTO and pl.pdc_net_node != null
	var show_sub := strafing or vip_active or pl.pdc_mode == Ship.PdcMode.MANUAL or (can_select_vip and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	if can_select_vip and vip_lbl.is_empty():
		vip_lbl = "AUTO"
	if show_sub:
		var vip_w := floorf(w * 0.36)
		var pdc_w := w - vip_w - 5.0
		var r_pdc := Rect2(x, row3_y, pdc_w, row3_h)
		_reg_hit(r_pdc, "pdc_mode")
		_draw_pill(hud, ci, r_pdc, "V", pdc_lbl, true, pdc_col, compact, _is_hovered(r_pdc))
		var h_key := "Z" if (pl.pdc_mode == Ship.PdcMode.MANUAL or strafing) else "H"
		var h_txt := "STRAFE %d/%d" % [pl.pdc_manual_arcs, pdc_ok] if strafing else vip_lbl
		var h_col := COL_CYAN if (strafing or pl.pdc_mode == Ship.PdcMode.MANUAL) else COL_WARN
		var r_vip := Rect2(x + pdc_w + 5.0, row3_y, vip_w, row3_h)
		if can_select_vip and not strafing:
			_reg_hit(r_vip, "pdc_vip")
		_draw_pill(hud, ci, r_vip, h_key, h_txt, strafing or vip_active, h_col, compact, _is_hovered(r_vip))
	else:
		var r_pdc := Rect2(x, row3_y, w, row3_h)
		_reg_hit(r_pdc, "pdc_mode")
		_draw_pill(hud, ci, r_pdc, "V", pdc_lbl, true, pdc_col, compact, _is_hovered(r_pdc))


func _draw_systems_zone(hud: Hud, ci: CanvasItem, zr: Rect2, pl: Ship, _ctl: PlayerController,
		pal: Dictionary, _compact: bool) -> void:
	var x := zr.position.x
	var y := zr.position.y
	var w := zr.size.x

	# Header: SYSTEMS + only surface deck/brace state when noteworthy.
	hud._txt(Vector2(x, y + 12.5), "SYSTEMS", 11, Hud.DIM)
	var brace_on := pl.crew_sys.brace_order if pl.crew_sys != null else bool(pl.get_meta("brace_order", false))
	var unbuckled := 0
	for c in pl.crew:
		if c.hp > 0.0 and not c.buckled:
			unbuckled += 1
	if unbuckled > 0:
		hud._txt_raw(Vector2(x, y + 12.5), "%d ON DECK" % unbuckled, 10, COL_DANGER if pl.g_load >= 3.0 else COL_WARN, HORIZONTAL_ALIGNMENT_RIGHT, w)
	elif brace_on:
		hud._txt(Vector2(x, y + 12.5), "BRACED", 10, COL_WARN, HORIZONTAL_ALIGNMENT_RIGHT, w)

	# Clean 2x3 grid of 6 full-word core switches:
	# Row 1: [J] JUICE | [B] BRACE | [P] AUTO
	# Row 2: [M] MAP   | [TAB] X-RAY | [F1] KEYS
	var gap := 5.0
	var ph := 34.0
	var pw3 := (w - gap * 2.0) / 3.0
	var r1_y := y + 21.0
	var pointer := Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
	var pw := (w - gap * 3.0) * 0.25 if pointer else pw3
	var r_j := Rect2(x, r1_y, pw, ph)
	var r_b := Rect2(x + pw + gap, r1_y, pw, ph)
	var r_p := Rect2(x + w - pw, r1_y, pw, ph)
	if pointer:
		var r_u := Rect2(x + (pw + gap) * 2.0, r1_y, pw, ph)
		var sub := get_target_subsystem(pl)
		_reg_hit(r_u, "cycle_subsystem")
		_draw_sys_pill(hud, ci, r_u, "U", str(SUBSYS_SHORT.get(sub, "AUTO")), sub != "auto", pal.accent, _is_hovered(r_u))
	_reg_hit(r_j, "juice")
	_reg_hit(r_b, "brace_crew")
	_reg_hit(r_p, "fleet_autopilot")
	_draw_sys_pill(hud, ci, r_j, "J", "JUICE", pl.juice, COL_JUICE, _is_hovered(r_j))
	_draw_sys_pill(hud, ci, r_b, "B", "BRACE", brace_on, COL_WARN, _is_hovered(r_b))
	_draw_sys_pill(hud, ci, r_p, "P", "AUTO", hud.battle.player_autopilot, COL_CYAN, _is_hovered(r_p))

	var r2_y := zr.end.y - ph
	var r_m := Rect2(x, r2_y, pw3, ph)
	var r_t := Rect2(x + pw3 + gap, r2_y, pw3, ph)
	var r_h := Rect2(x + (pw3 + gap) * 2.0, r2_y, w - (pw3 + gap) * 2.0, ph)
	_reg_hit(r_m, "tactical")
	_reg_hit(r_t, "toggle_xray")
	_reg_hit(r_h, "help")
	_draw_sys_pill(hud, ci, r_m, "M", "MAP", hud.show_tactical, COL_CYAN, _is_hovered(r_m))
	_draw_sys_pill(hud, ci, r_t, "TAB", "X-RAY", hud.show_xray, COL_CYAN, _is_hovered(r_t))
	_draw_sys_pill(hud, ci, r_h, "F1", "KEYS", hud.show_help, pal.accent, _is_hovered(r_h))


# --- Railgun State Resolution (FireControl-aware with Standalone Fallback) ----

func _resolve_rail_state(pl: Ship, ctl: PlayerController, rg: Railgun, fc_st: Dictionary) -> Array:
	if fc_st.has("rail_status"):
		var raw: String = str(fc_st.get("rail_status", "READY"))
		var u := raw.to_upper()
		if u.begins_with("LOCKED"):
			return ["LOCKED", Color(0.55, 1.0, 0.92)]
		if u.begins_with("READY"):
			return ["READY", COL_CYAN]
		if u.begins_with("ARMED"):
			return ["ARMED", Color(1.0, 0.88, 0.34)]
		if u.begins_with("THRUST"):
			return ["THRUST LK", Color(1.0, 0.42, 0.22)]
		if u.begins_with("HULL") or u.begins_with("MASKED"):
			return ["MASKED", Color(1.0, 0.56, 0.22)]
		if u.begins_with("OUT OF") or u.begins_with("OUT RNG"):
			return ["OUT RNG", COL_WARN]
		if u.begins_with("CREW"):
			return ["CREW OUT", COL_DANGER]
		if u.begins_with("OFFLINE"):
			return ["OFFLINE", COL_DANGER]
		if u.begins_with("CHARGING"):
			return [u.replace("CHARGING", "CHRG"), COL_WARN]
		return [raw, COL_WARN]

	# Standalone computation (matches FireControl semantics cleanly).
	if not rg.module.functional():
		return ["OFFLINE", COL_DANGER]
	if rg.slew_locked():
		return ["THRUST LK", Color(1.0, 0.42, 0.22)]
	if rg.charge < 1.0:
		return ["CHRG %d%%" % int(rg.charge * 100.0), COL_WARN]
	if not rg.aim_clear():
		return ["MASKED", Color(1.0, 0.56, 0.22)]
	var tgt := pl.target
	if tgt != null and not tgt.is_out():
		var dist := pl.position.distance_to(tgt.position)
		if dist > rg.max_range:
			return ["OUT RNG", COL_WARN]
		var lp := ctl.lead_point(rg)
		if lp != Vector3.INF:
			var aim := -ctl.aim_basis.z
			var snap_lim := 0.05 if rg.kind == "turret" else Railgun.KEEL_GIMBAL
			if aim.angle_to((lp - rg.muzzle_world()).normalized()) < snap_lim:
				return ["LOCKED", Color(0.55, 1.0, 0.92)]
	if Input.is_action_pressed("fire_railgun"):
		return ["ARMED", Color(1.0, 0.88, 0.34)]
	return ["READY", COL_CYAN]


# --- Physical CIC Keycap & Switch Primitives (CicTheme-aligned) ---------------

func _draw_keycap(hud: Hud, ci: CanvasItem, r: Rect2, key: String, active: bool, col: Color) -> void:
	ci.draw_rect(Rect2(r.position.x, r.position.y + 1.5, r.size.x, r.size.y), Color(0.0, 0.0, 0.0, 0.58))
	ci.draw_rect(r, Color(col, 0.34) if active else COL_PILL_BG)
	ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0),
		Color(col.lightened(0.28), 0.72) if active else Color(COL_PILL_BORDER, 0.48), 1.2)
	ci.draw_rect(r, Color(col, 0.94) if active else COL_PILL_BORDER, false, 1.2 if active else 1.0)
	hud._txt(Vector2(r.position.x, r.position.y + r.size.y * 0.5 + 4.5), key, 11, Color.WHITE if active else Hud.TEXT, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


func _draw_pill(hud: Hud, ci: CanvasItem, r: Rect2, key: String, label: String, active: bool, col: Color, compact: bool, hovered := false) -> void:
	var lit := active or hovered
	ci.draw_rect(Rect2(r.position.x, r.position.y + 1.4, r.size.x, r.size.y), Color(0.0, 0.0, 0.0, 0.52))
	ci.draw_rect(r, Color(col, 0.36 if hovered else 0.26) if lit else COL_PILL_BG)
	ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0),
		Color(col.lightened(0.25), 0.72) if lit else Color(COL_PILL_BORDER, 0.35), 1.2)
	ci.draw_rect(r, Color(col.lightened(0.2) if hovered else col, 0.92) if lit else COL_PILL_BORDER, false, 1.2 if lit else 1.0)
	# Crisp left mini-keycap + clear label
	var kw := clampf(float(key.length()) * 7.5 + 12.0, 22.0, 32.0)
	var kr := Rect2(r.position.x + 4.0, r.position.y + 5.0, kw, r.size.y - 10.0)
	ci.draw_rect(kr, Color(col, 0.30 if lit else 0.14))
	ci.draw_rect(kr, Color(col, 0.85 if lit else 0.45), false, 1.0)
	hud._txt(Vector2(kr.position.x, kr.position.y + kr.size.y * 0.5 + 4.0), key, 11, Color.WHITE if lit else Color(0.96, 0.82, 0.48, 0.92), HORIZONTAL_ALIGNMENT_CENTER, kw)
	var lx := kr.end.x + 4.0
	var lw := maxf(10.0, r.end.x - lx - 4.0)
	var fs := 10 if compact else 11
	var tc := Color.WHITE if hovered else (col.lightened(0.22) if active else Hud.TEXT)
	hud._txt(Vector2(lx, r.position.y + r.size.y * 0.5 + 4.5), hud._fit(label, lw, fs), fs, tc, HORIZONTAL_ALIGNMENT_CENTER, lw)


func _draw_sys_pill(hud: Hud, ci: CanvasItem, r: Rect2, key: String, label: String, active: bool, col: Color, hovered := false) -> void:
	var lit := active or hovered
	ci.draw_rect(Rect2(r.position.x, r.position.y + 1.5, r.size.x, r.size.y), Color(0.0, 0.0, 0.0, 0.54))
	ci.draw_rect(r, Color(col, 0.38 if hovered else 0.28) if lit else COL_PILL_BG)
	ci.draw_rect(r, Color(col.lightened(0.2) if hovered else col, 0.94) if lit else COL_PILL_BORDER, false, 1.2 if lit else 1.0)
	if active:
		ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.5), Vector2(r.end.x - 1.0, r.position.y + 1.5), col.lightened(0.28), 2.4)
	else:
		ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0), Color(COL_PILL_BORDER, 0.35), 1.0)
	# The fourth pointer control shares the same row at smaller widths.
	var label_size := 12 if hud._str_width(label, 12) <= r.size.x - 4.0 else 11
	hud._txt(Vector2(r.position.x + 1.0, r.position.y + 14.0), key, 13, Color.WHITE if lit else Color(0.98, 0.82, 0.48, 0.92), HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 2.0)
	hud._txt(Vector2(r.position.x + 1.0, r.end.y - 4.0), hud._fit(label, r.size.x - 4.0, label_size), label_size, Color(1.0, 1.0, 1.0, 0.98) if lit else Color(0.81, 0.87, 0.93, 0.95), HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 2.0)
