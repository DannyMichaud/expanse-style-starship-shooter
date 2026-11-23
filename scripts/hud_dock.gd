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
	var left_edge := 366.0   # 10 px clear of Ship Panel (x: 16..356)
	var crew_w := minf(348.0, maxf(300.0, sx * 0.23))
	var right_edge := sx - 16.0 - crew_w - 10.0   # 10 px clear of Crew Panel
	var avail := maxf(460.0, right_edge - left_edge)
	var w := clampf(avail, 480.0, 740.0)
	var h := 84.0
	var x := clampf((sx - w) * 0.5, left_edge, maxf(left_edge, right_edge - w))
	return Rect2(x, sy - 16.0 - h, w, h)


func draw_dock(hud: Hud, ci: CanvasItem, pl: Ship) -> void:
	if not should_draw(hud, pl):
		return
	var r := dock_rect(hud)
	hud._panel(r)

	var ctl: PlayerController = hud.battle.controller
	var fa := get_flight_assist(ctl)
	var fc := get_fire_control(ctl)
	var fc_st := get_fc_status(fc)
	var pal: Dictionary = HudTactical.palette(pl)
	var compact := r.size.x < 640.0
	var now: float = hud._now()

	# Proportional 3-zone split: Drive (34%) | Weapons (38%) | Crew & Systems (28%)
	var pad := 9.0 if compact else 11.0
	var inner_x := r.position.x + pad
	var inner_w := r.size.x - pad * 2.0
	var w_drive := floorf(inner_w * 0.34)
	var w_wpn := floorf(inner_w * 0.38)
	var w_sys := inner_w - w_drive - w_wpn

	var x_drive := inner_x
	var x_wpn := x_drive + w_drive + 6.0
	var x_sys := x_drive + w_drive + w_wpn + 6.0

	# Crisp vertical section dividers.
	var div_y0 := r.position.y + 8.0
	var div_y1 := r.end.y - 8.0
	_divs[0] = Vector2(x_drive + w_drive + 2.0, div_y0)
	_divs[1] = Vector2(x_drive + w_drive + 2.0, div_y1)
	_divs[2] = Vector2(x_drive + w_drive + w_wpn + 2.0, div_y0)
	_divs[3] = Vector2(x_drive + w_drive + w_wpn + 2.0, div_y1)
	ci.draw_multiline(_divs, Color(pal.border, 0.55), 1.0)

	_draw_drive_zone(hud, ci, Rect2(x_drive, r.position.y + 6.0, w_drive - 4.0, r.size.y - 12.0), pl, ctl, fa, pal, compact, now)
	_draw_weapons_zone(hud, ci, Rect2(x_wpn, r.position.y + 6.0, w_wpn - 10.0, r.size.y - 12.0), pl, ctl, fc, fc_st, pal, compact, now)
	_draw_systems_zone(hud, ci, Rect2(x_sys, r.position.y + 6.0, w_sys - 6.0, r.size.y - 12.0), pl, ctl, pal, compact)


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

	# Row 1: Header + SET / ACTUAL g telemetry.
	hud._txt(Vector2(x, y + 11.0), "DRIVE", 10, Hud.DIM)
	hud._txt(Vector2(x + 38.0, y + 11.0), tier_lbl, 10, tier_col)
	var g_readout := "SET %.1fg · ACT %.1fg" % [set_g, act_g] if not compact else "%.1f/%.1fg" % [act_g, set_g]
	var act_col := COL_DANGER if act_g > juice_g else (COL_WARN if act_g > safe_lim else (COL_SAFE if act_g > 0.05 else Hud.TEXT))
	hud._txt_raw(Vector2(x, y + 11.0), g_readout, 10, act_col, HORIZONTAL_ALIGNMENT_RIGHT, w)

	# Row 2: Visual Segmented G-Throttle Gauge (Safe Green / Juice Cyan-Amber / G-LOC Red).
	var gy := y + 20.0
	var gh := 14.0
	var gr := Rect2(x, gy, w, gh)
	ci.draw_rect(gr, Color(0.03, 0.05, 0.08, 0.92))

	var f_dry := clampf(dry_g / max_g, 0.05, 1.0)
	var f_jce := clampf(juice_g / max_g, f_dry, 1.0)
	var w_safe := w * f_dry
	var w_jce := w * (f_jce - f_dry)
	var w_dng := maxf(0.0, w - w_safe - w_jce)

	var jce_band_col := COL_JUICE if pl.juice else COL_WARN
	ci.draw_rect(Rect2(x, gy, w_safe, gh), Color(COL_SAFE, 0.20))
	if w_jce > 0.5:
		ci.draw_rect(Rect2(x + w_safe, gy, w_jce, gh), Color(jce_band_col, 0.22))
	if w_dng > 0.5:
		ci.draw_rect(Rect2(x + w_safe + w_jce, gy, w_dng, gh), Color(COL_DANGER, 0.26))

	# Actual G live fill segmented across the three bands.
	var act_w := w * clampf(act_g / max_g, 0.0, 1.0)
	if act_w > 0.5:
		var a1 := minf(act_w, w_safe)
		if a1 > 0.0:
			ci.draw_rect(Rect2(x, gy + 2.0, a1, gh - 4.0), Color(COL_SAFE, 0.88))
		var a2 := clampf(act_w - w_safe, 0.0, w_jce)
		if a2 > 0.0:
			ci.draw_rect(Rect2(x + w_safe, gy + 2.0, a2, gh - 4.0), Color(jce_band_col, 0.90))
		var a3 := maxf(0.0, act_w - w_safe - w_jce)
		if a3 > 0.0:
			var pulse := 0.78 + 0.22 * sin(now * 14.0)
			ci.draw_rect(Rect2(x + w_safe + w_jce, gy + 2.0, a3, gh - 4.0), Color(COL_DANGER, 0.95 * pulse))

	# Band separator ticks + outer hairline border.
	if w_safe > 2.0 and w_safe < w - 2.0:
		ci.draw_line(Vector2(x + w_safe, gy), Vector2(x + w_safe, gy + gh), Color(COL_SAFE, 0.75), 1.2)
	if f_jce < 0.99 and w_safe + w_jce < w - 2.0:
		ci.draw_line(Vector2(x + w_safe + w_jce, gy), Vector2(x + w_safe + w_jce, gy + gh), Color(COL_DANGER, 0.80), 1.2)
	ci.draw_rect(gr, Color(pal.border, 0.60), false, 1.0)

	# ACTUAL g crisp vertical needle.
	if act_w > 1.0:
		var ax := x + act_w
		ci.draw_line(Vector2(ax, gy - 1.0), Vector2(ax, gy + gh + 1.0), Color(1.0, 1.0, 1.0, 0.92), 1.5)

	# SET g bright caret marker on top edge of gauge.
	var sx_pos := x + w * clampf(set_g / max_g, 0.0, 1.0)
	_caret[0] = Vector2(sx_pos, gy + 3.0)
	_caret[1] = Vector2(sx_pos - 4.0, gy - 3.5)
	_caret[2] = Vector2(sx_pos + 4.0, gy - 3.5)
	ci.draw_colored_polygon(_caret, Color(1.0, 0.95, 0.72, 0.96))
	ci.draw_line(Vector2(sx_pos, gy + 1.0), Vector2(sx_pos, gy + gh - 1.0), Color(1.0, 0.96, 0.76, 0.85), 1.4)

	# Micro band labels beneath gauge (0g / SAFE / JUICE / G-LOC), zero overlap at 1280p & low-G ships.
	var sy_lbl := gy + gh + 10.5
	var show_gloc := w_dng >= 18.0
	var gloc_left := x + w - 30.0
	hud._txt(Vector2(x, sy_lbl), "0g", 8, Color(Hud.DIM, 0.74))
	var safe_right := x + 15.0
	if w_safe >= 44.0:
		var sx_lbl := maxf(x + 17.0, x + w_safe * 0.5 - 11.0)
		if not show_gloc or sx_lbl + 24.0 < gloc_left:
			hud._txt(Vector2(sx_lbl, sy_lbl), "SAFE", 8, Color(COL_SAFE, 0.82))
			safe_right = sx_lbl + 24.0
	if w_jce >= 34.0:
		var jlbl := "JUICE" if pl.juice else "HIGH"
		var jw := 28.0 if pl.juice else 24.0
		var jx_lbl := clampf(x + w_safe + w_jce * 0.5 - jw * 0.5, safe_right + 4.0, (gloc_left - jw - 4.0) if show_gloc else (x + w - jw))
		if jx_lbl >= safe_right + 3.0 and (not show_gloc or jx_lbl + jw <= gloc_left - 3.0):
			hud._txt(Vector2(jx_lbl, sy_lbl), jlbl, 8, Color(jce_band_col, 0.82))
	if show_gloc:
		hud._txt(Vector2(x, sy_lbl), "G-LOC", 8, Color(COL_DANGER, 0.84), HORIZONTAL_ALIGNMENT_RIGHT, w)

	# Row 3: Compact Maneuver Keybind Pills: [W] BURN | [S] MATCH | [1-4] G | [~] CRS | [N] JINK
	var py := zr.end.y - 18.0
	var ph := 17.0
	var gap := 3.0
	var cruise_on := bool(fa.get(&"cruise_burn")) if fa != null else false
	var jink_on := bool(fa.get(&"evasive_jink")) if fa != null else false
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

	var m_lbl := "MATCH"
	var m_active := match_st != "IDLE" and match_st != ""
	var m_col := COL_CYAN
	if match_st == "FLIPPING":
		m_lbl = "FLIP"
		m_col = COL_WARN
	elif match_st == "BRAKING":
		m_lbl = "BRK" if compact else "BRAKE"
		m_col = COL_CYAN
	elif match_st == "RCS NULL":
		m_lbl = "NULL"
		m_col = COL_JUICE
	elif match_st == "MATCHED":
		m_lbl = "MATCH"
		m_col = COL_SAFE

	var tier_pill := "G%d" % active_preset if (active_preset >= 1 and active_preset <= 4) else "G"
	var p_w := (w - gap * 4.0)
	var pw0 := floorf(p_w * 0.20)
	var pw1 := floorf(p_w * 0.23)
	var pw2 := floorf(p_w * 0.16)
	var pw3 := floorf(p_w * 0.22)
	var pw4 := p_w - pw0 - pw1 - pw2 - pw3

	var px := x
	_draw_pill(hud, ci, Rect2(px, py, pw0, ph), "W", "BRN" if compact else "BURN", burning and not m_active, pal.accent, compact)
	px += pw0 + gap
	_draw_pill(hud, ci, Rect2(px, py, pw1, ph), "S", m_lbl, m_active, m_col, compact)
	px += pw1 + gap
	_draw_pill(hud, ci, Rect2(px, py, pw2, ph), "1-4", "" if compact else tier_pill, active_preset >= 1 and active_preset <= 4, tier_col, compact)
	px += pw2 + gap
	_draw_pill(hud, ci, Rect2(px, py, pw3, ph), "`", "CRS" if compact else "CRUISE", cruise_on, COL_CYAN, compact)
	px += pw3 + gap
	_draw_pill(hud, ci, Rect2(px, py, pw4, ph), "N", "JNK" if compact else "JINK", jink_on, COL_JUICE, compact)


func _draw_weapons_zone(hud: Hud, ci: CanvasItem, zr: Rect2, pl: Ship, ctl: PlayerController,
		_fc: Object, fc_st: Dictionary, pal: Dictionary, compact: bool, now: float) -> void:
	var x := zr.position.x
	var y := zr.position.y
	var w := zr.size.x

	# --- Row 1: [LMB] Railgun(s) charge bar + [L] aim mode + clear state badge ---
	var rg := primary_railgun(pl)
	var row1_y := y + 2.0
	var key_w := 32.0
	_draw_keycap(hud, ci, Rect2(x, row1_y, key_w, 16.0), "LMB", Input.is_action_pressed("fire_railgun"), pal.accent)
	var rm_short: String = str(fc_st.get("rail_mode_short", "AST"))
	var rm_id: int = int(fc_st.get("rail_mode", FireControl.RailMode.ASSIST))
	var rm_w := 36.0 if compact else 42.0
	var rm_col := COL_CYAN if rm_id == FireControl.RailMode.MANUAL else (COL_JUICE if rm_id == FireControl.RailMode.AUTO_TRACK else Hud.DIM)
	var rm_r := Rect2(x + key_w + 3.0, row1_y, rm_w, 16.0)
	ci.draw_rect(rm_r, Color(rm_col, 0.24 if rm_id != FireControl.RailMode.ASSIST else 0.10))
	ci.draw_rect(rm_r, Color(rm_col, 0.80 if rm_id != FireControl.RailMode.ASSIST else 0.35), false, 1.0)
	hud._txt(Vector2(rm_r.position.x + 1.0, row1_y + 12.0), "L %s" % rm_short, 9, rm_col.lightened(0.15) if rm_id != FireControl.RailMode.ASSIST else Hud.TEXT, HORIZONTAL_ALIGNMENT_CENTER, rm_w - 2.0)

	var badge_w := 64.0 if compact else 78.0
	var bar_x := rm_r.end.x + 4.0
	var bar_w := maxf(32.0, w - (bar_x - x) - badge_w - 4.0)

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
	var bar_bg := Color(0.05, 0.07, 0.10, 0.88)
	if n_rg <= 1:
		var br := Rect2(bar_x, row1_y + 3.0, bar_w, 10.0)
		CicTheme.draw_segmented_bar(ci, br, rg_charge if rg != null else 0.0, 10, rg_col, bar_bg)
		ci.draw_rect(br, Color(rg_col, 0.45), false, 1.0)
	else:
		var seg_gap := 4.0
		var seg_w := (bar_w - seg_gap * float(n_rg - 1)) / float(n_rg)
		for i in n_rg:
			var r_i: Railgun = pl.railguns[i]
			var br := Rect2(bar_x + float(i) * (seg_w + seg_gap), row1_y + 3.0, seg_w, 10.0)
			var sc := COL_CYAN if r_i.ready_to_fire() else (COL_DANGER if not r_i.module.functional() else COL_WARN)
			CicTheme.draw_segmented_bar(ci, br, clampf(r_i.charge, 0.0, 1.0), 5, sc, bar_bg)
			ci.draw_rect(br, Color(sc, 0.45), false, 1.0)

	var badge_r := Rect2(x + w - badge_w, row1_y, badge_w, 16.0)
	var badge_alpha := 0.24
	if rg_badge == "LOCKED":
		badge_alpha = 0.30 + 0.12 * sin(now * 10.0)
	ci.draw_rect(badge_r, Color(rg_col, badge_alpha))
	ci.draw_rect(badge_r, Color(rg_col, 0.85), false, 1.0)
	hud._txt(Vector2(badge_r.position.x + 2.0, row1_y + 12.0), hud._fit(rg_badge, badge_w - 4.0, 9), 9, rg_col.lightened(0.12), HORIZONTAL_ALIGNMENT_CENTER, badge_w - 4.0)

	# --- Row 2: [SPC]/[G] Torpedoes: visual tube pips + ammo count + salvo size ---
	var row2_y := y + 26.0
	var spc_w := 44.0 if compact else 50.0
	var torp_ok := pl.can_launch_torpedo()
	var torp_col := COL_CYAN if (torp_ok and pl.target != null and not pl.target.is_out()) else (COL_WARN if torp_ok else COL_MUTED)
	_draw_keycap(hud, ci, Rect2(x, row2_y, spc_w, 16.0), "SPC/G", false, torp_col)

	var salvo_n := maxi(pl.tubes.size(), 2)
	if fc_st.has("salvo_size"):
		salvo_n = int(fc_st.get("salvo_size", salvo_n))
	var salvo_lbl := "x%d" % salvo_n
	if fc_st.has("salvo_label"):
		var sl: String = str(fc_st.get("salvo_label", ""))
		if not sl.is_empty():
			salvo_lbl = sl
	var ammo_txt := "%d/%d" % [pl.torpedoes_left, pl.torpedoes_max]
	var salvo_txt := ("%s[K]" % salvo_lbl) if not compact else salvo_lbl
	var salvo_w := 38.0 if not compact else 24.0
	var ammo_w := 42.0 if not compact else 36.0
	var pips_x := x + spc_w + 5.0
	var pips_w := maxf(36.0, w - spc_w - salvo_w - ammo_w - 14.0)

	var n_tubes := pl.tubes.size()
	if n_tubes > 0:
		var fc_prog: Variant = fc_st.get("tube_progress")
		var use_fc_prog := fc_prog is PackedFloat32Array and (fc_prog as PackedFloat32Array).size() == n_tubes
		var pgap := 3.0
		var pip_w := minf(22.0, (pips_w - pgap * float(n_tubes - 1)) / float(n_tubes))
		var pip_h := 12.0
		var pip_y := row2_y + 2.0
		for ti in n_tubes:
			var frac: float
			if use_fc_prog:
				frac = clampf((fc_prog as PackedFloat32Array)[ti], 0.0, 1.0)
			else:
				var cd: float = pl.tube_cd[ti] if ti < pl.tube_cd.size() else 0.0
				frac = clampf(1.0 - cd / TORP_RELOAD_S, 0.0, 1.0)
			var pr := Rect2(pips_x + float(ti) * (pip_w + pgap), pip_y, pip_w, pip_h)
			ci.draw_rect(pr, Color(0.05, 0.08, 0.12, 0.90))
			if not torp_ok or pl.torpedoes_left <= 0:
				ci.draw_rect(pr, Color(COL_MUTED, 0.35), false, 1.0)
			elif frac >= 0.995:
				ci.draw_rect(Rect2(pr.position.x + 1.0, pr.position.y + 1.0, pr.size.x - 2.0, pr.size.y - 2.0), COL_CYAN)
				ci.draw_rect(pr, Color(0.75, 0.98, 1.0, 0.9), false, 1.0)
			else:
				var fill_h := (pr.size.y - 2.0) * frac
				ci.draw_rect(Rect2(pr.position.x + 1.0, pr.end.y - 1.0 - fill_h, pr.size.x - 2.0, fill_h), COL_WARN)
				ci.draw_rect(pr, Color(COL_WARN, 0.65), false, 1.0)
	else:
		hud._txt(Vector2(pips_x, row2_y + 12.0), "NO TUBES", 9, COL_MUTED)

	# Ammo count + salvo badge.
	var ammo_x := x + w - salvo_w - ammo_w - 4.0
	var ammo_col := COL_DANGER if pl.torpedoes_left == 0 else (COL_WARN if pl.torpedoes_left <= maxi(2, pl.torpedoes_max / 4) else Hud.TEXT)
	hud._txt_raw(Vector2(ammo_x, row2_y + 12.0), ammo_txt, 10, ammo_col, HORIZONTAL_ALIGNMENT_RIGHT, ammo_w)
	var sr := Rect2(x + w - salvo_w, row2_y, salvo_w, 16.0)
	ci.draw_rect(sr, Color(COL_CYAN, 0.16 if torp_ok else 0.06))
	ci.draw_rect(sr, Color(COL_CYAN, 0.55 if torp_ok else 0.25), false, 1.0)
	hud._txt(Vector2(sr.position.x, row2_y + 12.0), salvo_txt, 9, COL_CYAN if torp_ok else COL_MUTED, HORIZONTAL_ALIGNMENT_CENTER, salvo_w)

	# --- Row 3: [V] PDC Mode badge + [H] VIP/Policy tag ---
	var row3_y := zr.end.y - 18.0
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
				pdc_lbl = "NET [%s]" % PdcNetwork.short_name(cl.cmd_ship)
				pdc_col = Color(0.42, 0.96, 0.78)
				if cl.custom_vip != null:
					vip_lbl = "VIP:" + PdcNetwork.short_name(cl.custom_vip).left(5)
					vip_active = true
				else:
					vip_lbl = cl.policy_short()
					vip_active = cl.cover_policy != "auto"
			else:
				pdc_lbl = "NET [LOCAL]"
				pdc_col = COL_WARN
				vip_lbl = "NO LINK"
		Ship.PdcMode.FULL_AUTO:
			pdc_lbl = "AUTO %d/%d" % [pdc_ok, pdc_tot]
			pdc_col = Color(0.76, 0.88, 1.0)
			vip_lbl = "FREE FIRE"
		Ship.PdcMode.DEFENSIVE:
			pdc_lbl = "DEF %d/%d" % [pdc_ok, pdc_tot]
			pdc_col = Color(0.50, 0.84, 1.0)
			vip_lbl = "ANTI-TRP"
		Ship.PdcMode.MANUAL:
			pdc_lbl = "MAN %d/%d%s" % [pl.pdc_manual_arcs, pdc_ok, " FIRE" if pl.pdc_manual_fire else ""]
			pdc_col = COL_CYAN
			vip_lbl = "[Z] PDC"
			vip_active = pl.pdc_manual_fire

	var vip_w := floorf(w * 0.36)
	var pdc_w := w - vip_w - 4.0
	_draw_pill(hud, ci, Rect2(x, row3_y, pdc_w, 17.0), "V", pdc_lbl, true, pdc_col, compact)
	var h_key := "Z" if pl.pdc_mode == Ship.PdcMode.MANUAL else "H"
	var h_txt := "FIRE" if (pl.pdc_mode == Ship.PdcMode.MANUAL and pl.pdc_manual_fire) else ("PDC ONLY" if pl.pdc_mode == Ship.PdcMode.MANUAL else vip_lbl)
	_draw_pill(hud, ci, Rect2(x + pdc_w + 4.0, row3_y, vip_w, 17.0), h_key, h_txt, vip_active, COL_WARN if vip_active else COL_MUTED, compact)


func _draw_systems_zone(hud: Hud, ci: CanvasItem, zr: Rect2, pl: Ship, _ctl: PlayerController,
		pal: Dictionary, compact: bool) -> void:
	var x := zr.position.x
	var y := zr.position.y
	var w := zr.size.x

	# Mini header: CIC SYSTEMS + quick brace/deck cue.
	hud._txt(Vector2(x, y + 11.0), "CIC", 10, Hud.DIM)
	var brace_on := pl.crew_sys.brace_order if pl.crew_sys != null else bool(pl.get_meta("brace_order", false))
	var unbuckled := 0
	for c in pl.crew:
		if c.hp > 0.0 and not c.buckled:
			unbuckled += 1
	if unbuckled > 0:
		hud._txt_raw(Vector2(x, y + 11.0), "%d ON DECK" % unbuckled, 9, COL_DANGER if pl.g_load >= 3.0 else COL_WARN, HORIZONTAL_ALIGNMENT_RIGHT, w)
	elif brace_on:
		hud._txt(Vector2(x, y + 11.0), "BRACED", 9, COL_WARN, HORIZONTAL_ALIGNMENT_RIGHT, w)
	else:
		hud._txt(Vector2(x, y + 11.0), "STRAPPED", 9, Color(COL_SAFE, 0.80), HORIZONTAL_ALIGNMENT_RIGHT, w)

	# Row 1 (4 pills): [J] JUICE | [B] BRACE | [U] SUBSYS | [P] AUTO
	var gap := 3.0
	var r1_y := y + 19.0
	var ph := 22.0
	var pw4 := (w - gap * 3.0) * 0.25
	var subsys := get_target_subsystem(pl)
	var sub_short: String = str(SUBSYS_SHORT.get(subsys, "AUTO"))
	var sub_active := subsys != "auto"

	_draw_sys_pill(hud, ci, Rect2(x, r1_y, pw4, ph), "J", "JCE" if compact else "JUICE", pl.juice, COL_JUICE)
	_draw_sys_pill(hud, ci, Rect2(x + (pw4 + gap), r1_y, pw4, ph), "B", "BRC" if compact else "BRACE", brace_on, COL_WARN)
	_draw_sys_pill(hud, ci, Rect2(x + (pw4 + gap) * 2.0, r1_y, pw4, ph), "U", sub_short, sub_active, pal.accent)
	_draw_sys_pill(hud, ci, Rect2(x + (pw4 + gap) * 3.0, r1_y, pw4, ph), "P", "AUTO", hud.battle.player_autopilot, COL_CYAN)

	# Row 2 (3 pills): [M] MAP | [TAB] X-RAY | [F1] HELP
	var r2_y := zr.end.y - ph
	var pw3 := (w - gap * 2.0) / 3.0
	_draw_sys_pill(hud, ci, Rect2(x, r2_y, pw3, ph), "M", "MAP", hud.show_tactical, COL_CYAN)
	_draw_sys_pill(hud, ci, Rect2(x + pw3 + gap, r2_y, pw3, ph), "TAB", "X-RAY", hud.show_xray, COL_CYAN)
	_draw_sys_pill(hud, ci, Rect2(x + (pw3 + gap) * 2.0, r2_y, pw3, ph), "F1", "HELP", hud.show_help, pal.accent)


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
	ci.draw_rect(Rect2(r.position.x, r.position.y + 1.5, r.size.x, r.size.y), Color(0.0, 0.0, 0.0, 0.55))
	ci.draw_rect(r, Color(col, 0.30) if active else COL_PILL_BG)
	ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0),
		Color(col.lightened(0.25), 0.65) if active else Color(COL_PILL_BORDER, 0.45), 1.0)
	ci.draw_rect(r, Color(col, 0.90) if active else COL_PILL_BORDER, false, 1.1 if active else 1.0)
	hud._txt(Vector2(r.position.x, r.position.y + r.size.y - 4.0), key, 9, Color.WHITE if active else Hud.TEXT, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


func _draw_pill(hud: Hud, ci: CanvasItem, r: Rect2, key: String, label: String, active: bool, col: Color, compact: bool) -> void:
	ci.draw_rect(Rect2(r.position.x, r.position.y + 1.2, r.size.x, r.size.y), Color(0.0, 0.0, 0.0, 0.48))
	ci.draw_rect(r, Color(col, 0.26) if active else COL_PILL_BG)
	ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0),
		Color(col.lightened(0.22), 0.62) if active else Color(COL_PILL_BORDER, 0.32), 1.0)
	ci.draw_rect(r, Color(col, 0.88) if active else COL_PILL_BORDER, false, 1.0)
	var text := key if label.is_empty() else ("%s %s" % [key, label])
	var fs := 8 if compact else 9
	var tc := col.lightened(0.22) if active else COL_MUTED
	hud._txt(Vector2(r.position.x + 2.0, r.position.y + r.size.y - 4.0), hud._fit(text, r.size.x - 4.0, fs), fs, tc, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 4.0)


func _draw_sys_pill(hud: Hud, ci: CanvasItem, r: Rect2, key: String, label: String, active: bool, col: Color) -> void:
	ci.draw_rect(Rect2(r.position.x, r.position.y + 1.4, r.size.x, r.size.y), Color(0.0, 0.0, 0.0, 0.50))
	ci.draw_rect(r, Color(col, 0.28) if active else COL_PILL_BG)
	ci.draw_rect(r, Color(col, 0.90) if active else COL_PILL_BORDER, false, 1.1 if active else 1.0)
	if active:
		ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0), col.lightened(0.25), 1.8)
	else:
		ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0), Color(COL_PILL_BORDER, 0.30), 1.0)
	hud._txt(Vector2(r.position.x + 1.0, r.position.y + 9.5), key, 8, Color.WHITE if active else Color(0.95, 0.78, 0.44, 0.85), HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 2.0)
	hud._txt(Vector2(r.position.x + 1.0, r.end.y - 3.0), hud._fit(label, r.size.x - 2.0, 8), 8, Color(1.0, 1.0, 1.0, 0.98) if active else COL_MUTED, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 2.0)
