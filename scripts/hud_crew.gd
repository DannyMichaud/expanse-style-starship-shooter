class_name HudCrew
extends RefCounted
## Realistic Expanse Crew & Life-Support HUD panel + Living X-Ray Internal
## Schematic. Direct typed CrewMember / CrewSystem access with zero reflection
## or per-redraw closure allocations.

const COL_OK := Color(0.35, 0.88, 0.50)
const COL_SUIT := Color(0.38, 0.86, 1.0)
const COL_WARN := Color(0.98, 0.80, 0.25)
const COL_BLEED := Color(1.0, 0.28, 0.24)
const COL_CRIT := Color(1.0, 0.45, 0.16)
const COL_KIA := Color(0.82, 0.16, 0.16)
const COL_BLACKOUT := Color(0.66, 0.58, 1.0)
const COL_HYPOXIA := Color(0.26, 0.90, 1.0)
const COL_TOXIC := Color(0.90, 0.36, 0.96)
const COL_BRACE := Color(1.0, 0.74, 0.24)
const COL_TRANSIT := Color(0.55, 0.85, 1.0)
const COL_TRIAGE := Color(0.45, 0.96, 0.72)

const ORIGIN_COLORS := {
	"E": Color(0.38, 0.70, 1.0),
	"M": Color(1.0, 0.46, 0.28),
	"B": Color(0.96, 0.78, 0.26),
}

const STATION_SHORT := {
	"captain": "Command",
	"pilot": "Helm",
	"gunner": "Tactical",
	"engineer": "Eng",
	"crew": "Dmg Ctrl",
}

const ROLE_TAG := {
	"captain": "CAPT",
	"pilot": "HELM",
	"gunner": "TAC",
	"engineer": "ENG",
	"crew": "DC",
}

# Reusable scratch buffers & small caches.
var _cached_ship: Ship = null
var _title_cache: Dictionary = {}       # CrewMember -> String
var _short_sec_cache: Dictionary = {}   # raw section name -> short name
var _shown_mods: Array[ShipModule] = []
var _unbuckled_pts := PackedVector2Array()
var _corner_pts := PackedVector2Array()
var _hatch_pts := PackedVector2Array()
var _dot_pts := PackedVector2Array()
var _sec_rects: Dictionary = {}
var _xray_placed: Array[Rect2] = []


func _init() -> void:
	_unbuckled_pts.resize(5)
	_corner_pts.resize(8)


func _short_section_name(raw: String) -> String:
	var cached: Variant = _short_sec_cache.get(raw)
	if cached != null:
		return cached
	var u := raw.to_upper().strip_edges()
	var out: String
	if u.begins_with("ENGINEERING"):
		out = "ENG"
	elif u.begins_with("COMMAND"):
		out = "CMD"
	elif u.begins_with("MISSILE"):
		out = "BOW"
	elif u.begins_with("DRIVE POD"):
		out = u.replace("DRIVE ", "")
	elif u.length() > 7:
		out = u.left(7).strip_edges()
	else:
		out = u if u != "" else "HULL"
	if _short_sec_cache.size() < 128:
		_short_sec_cache[raw] = out
	return out


static func _section_name(pl: Ship, cs: CrewSystem, si: int) -> String:
	if cs != null:
		return cs.section_name(si)
	if pl.structure != null and si >= 0 and si < pl.structure.layout.sections.size():
		return str(pl.structure.layout.sections[si].name)
	return "Hull"


func _crew_title(c: CrewMember) -> String:
	var cached: Variant = _title_cache.get(c)
	if cached != null:
		return cached
	var t := c.title()
	_title_cache[c] = t
	return t


# --- Crew & Life-Support HUD Panel --------------------------------------------

func draw_crew_panel(hud: Hud, pl: Ship) -> void:
	if pl != _cached_ship:
		_cached_ship = pl
		_title_cache.clear()
	var ci: CanvasItem = hud._ci
	var cs: CrewSystem = pl.crew_sys
	var now: float = hud._now()
	var pulse := 0.5 + 0.5 * sin(now * 4.0)
	var fast_pulse := 0.5 + 0.5 * sin(now * 6.5)
	var g_load := pl.g_load

	# Single-pass gather of crew & life-support aggregates.
	var crew := pl.crew
	var n := crew.size()
	var cap_n := 0
	var alive_n := 0
	var unbuckled_n := 0
	var pinned_n := 0
	var bleeding_n := 0
	var suit_breach_n := 0
	var max_tox := 0.0
	for c in crew:
		if c.hp > 0.0:
			alive_n += 1
			if c.hp > CrewMember.INCAP_HP and not c.unconscious:
				cap_n += 1
			if not c.buckled:
				unbuckled_n += 1
			if c.pinned:
				pinned_n += 1
			if c.bleeding > CrewMember.BLEED_THRESHOLD:
				bleeding_n += 1
			if c.suit_integrity < 0.99:
				suit_breach_n += 1
			if c.toxicity > max_tox:
				max_tox = c.toxicity
	var brace_on := cs.brace_order if cs != null else bool(pl.get_meta("brace_order", false))

	# Atmosphere summary across attached structural sections.
	var avg_p := 1.0
	var worst_p := 1.0
	var worst_si := -1
	var total_breaches := 0
	if cs != null:
		var sp := cs.section_pressure
		var sb := cs.section_breaches
		var p_sum := 0.0
		var p_cnt := 0
		var st := pl.structure
		var sb_n := sb.size()
		for si in sp.size():
			if st != null and not st.has_section(si):
				continue
			var pr := sp[si]
			var br := sb[si] if si < sb_n else 0
			p_sum += pr
			p_cnt += 1
			total_breaches += br
			if br > 0 or pr < worst_p:
				if worst_si < 0 or pr < worst_p or (br > 0 and worst_p >= 0.95):
					worst_p = pr
					worst_si = si
		if p_cnt > 0:
			avg_p = p_sum / float(p_cnt)

	var atmo_text := "ATMO %d%%" % int(round(avg_p * 100.0))
	var atmo_col := COL_OK
	var atmo_alert := false
	if total_breaches > 0 and worst_si >= 0:
		var sn := _short_section_name(_section_name(pl, cs, worst_si))
		atmo_text = "BREACH: %s %s" % [sn, "VAC" if worst_p < 0.08 else "%d%%" % int(round(worst_p * 100.0))]
		atmo_col = COL_BLEED.lerp(COL_WARN, 0.35 * pulse)
		atmo_alert = true
	elif worst_p < 0.12 and worst_si >= 0:
		var sn := _short_section_name(_section_name(pl, cs, worst_si))
		atmo_text = "%s VAC" % sn
		atmo_col = COL_SUIT
		atmo_alert = true
	elif avg_p < 0.92:
		atmo_col = COL_WARN

	# Tactical warning banner (only for genuine active crew hazards, calm pulse).
	var warn_text := ""
	var warn_col := COL_WARN
	if pl.alive and not pl.derelict:
		if pinned_n > 0:
			warn_text = "%d PINNED AT %.1fg — EASE THRUST OR BRACE [B]" % [pinned_n, g_load]
			warn_col = COL_BLEED.lerp(COL_WARN, 0.25 * fast_pulse)
		elif unbuckled_n > 0 and g_load >= 2.8:
			warn_text = "%d ON DECK UNDER BURN — BRACE [B]" % unbuckled_n
			warn_col = COL_BLEED if g_load >= 4.0 else COL_WARN
		elif max_tox >= 0.70:
			warn_text = "JUICE TOXICITY %d%% — CUT JUICE [J]" % int(round(max_tox * 100.0))
			warn_col = COL_TOXIC
		elif suit_breach_n > 0:
			warn_text = "SUIT BREACH (%d) — O2 LOSS" % suit_breach_n
			warn_col = COL_HYPOXIA.lerp(COL_BLEED, 0.35 * fast_pulse)
		elif bleeding_n > 0:
			warn_text = "%d CREW BLEEDING — TRIAGE ACTIVE" % bleeding_n
			warn_col = COL_BLEED

	# Exception-based modules footer: only surface damaged/offline modules so issues pop immediately.
	_shown_mods.clear()
	var pdc_ok := 0
	var pdc_n := 0
	for m in pl.modules:
		if m.type == "pdc":
			pdc_n += 1
			if m.functional():
				pdc_ok += 1
		elif m.state() > 0:
			_shown_mods.append(m)
	var pdc_damaged := pdc_n > 0 and pdc_ok < pdc_n
	var total_dmg_items := _shown_mods.size() + (1 if pdc_damaged else 0)
	var shown_cap := mini(_shown_mods.size(), 6)
	var mod_rows := int(ceil((shown_cap + (1 if pdc_damaged else 0)) / 2.0)) if total_dmg_items > 0 else 0

	# Dynamic geometry: guaranteed never to overlap Target panel (y=450) or Radar (y=262).
	var panel_w := minf(344.0, maxf(304.0, hud.size.x * 0.215))
	var has_target := pl.target != null and pl.target.alive
	var top_limit := 460.0 if has_target else 274.0
	var max_h := maxf(180.0, hud.size.y - 16.0 - top_limit)

	var header_h := 30.0
	var banner_h := 23.0 if warn_text != "" else 0.0
	var row_h := 23.0 if n <= 6 else (20.0 if n <= 9 else 18.0)
	var mod_row_h := 15.5
	var mod_hdr_h := 22.0
	var pad_bot := 9.0
	var h := header_h + banner_h + n * row_h + mod_hdr_h + mod_rows * mod_row_h + pad_bot
	if h > max_h and n > 0:
		var excess := h - max_h
		var avail_crew := maxf(15.0 * n, n * row_h - excess)
		row_h = avail_crew / float(n)
		h = header_h + banner_h + n * row_h + mod_hdr_h + mod_rows * mod_row_h + pad_bot
		if h > max_h and mod_rows > 0:
			mod_row_h = maxf(12.0, mod_row_h - (h - max_h) / float(mod_rows))
			h = header_h + banner_h + n * row_h + mod_hdr_h + mod_rows * mod_row_h + pad_bot

	var pal: Dictionary = HudTactical.palette(pl)
	var r := Rect2(hud.size.x - 16.0 - panel_w, hud.size.y - 16.0 - h, panel_w, h)
	hud._panel(r)

	var x := r.position.x + 12.0
	var iw := panel_w - 24.0
	var y := r.position.y + 19.0

	# --- Single Clean Header Row: CREW count + relevant alert chips (ATMO / TOX) ---
	var crew_col := COL_OK if cap_n == n else (COL_WARN if cap_n > n / 2 else COL_BLEED)
	hud._txt(Vector2(x, y), "CREW", 13, Hud.DIM)
	hud._txt(Vector2(x + 44.0, y), "%d/%d" % [cap_n, n], 13, crew_col)
	var tag_x := x + 78.0
	if alive_n > cap_n:
		hud._txt(Vector2(tag_x, y), "%d down" % (alive_n - cap_n), 11, COL_WARN)
		tag_x += 48.0
	elif unbuckled_n > 0:
		var ucol := COL_BLEED if g_load >= 3.0 else COL_WARN
		hud._txt(Vector2(tag_x, y), "%d deck" % unbuckled_n, 11, ucol)
		tag_x += 48.0

	var right_x := x + iw
	if atmo_alert or avg_p < 0.96:
		var atmo_w := minf(iw * 0.46, hud._str_width(atmo_text, 11) + 12.0)
		var atmo_rect := Rect2(right_x - atmo_w, y - 13.0, atmo_w, 17.0)
		ci.draw_rect(atmo_rect, Color(atmo_col, 0.22 if atmo_alert else 0.12))
		ci.draw_rect(atmo_rect, Color(atmo_col, 0.78 if atmo_alert else 0.45), false, 1.0)
		hud._txt(Vector2(atmo_rect.position.x + 3.0, y - 0.5), hud._fit(atmo_text, atmo_w - 6.0, 11), 11, atmo_col, HORIZONTAL_ALIGNMENT_CENTER, atmo_w - 6.0)
		right_x -= atmo_w + 6.0
	else:
		hud._txt(Vector2(right_x - 66.0, y - 0.5), atmo_text, 11, Color(Hud.DIM, 0.88), HORIZONTAL_ALIGNMENT_RIGHT, 66.0)
		right_x -= 72.0

	if max_tox >= 0.15:
		var tox_pct := int(round(max_tox * 100.0))
		var tox_col := COL_TOXIC if max_tox >= 0.65 else (COL_WARN if max_tox >= 0.35 else Hud.DIM)
		hud._txt(Vector2(right_x - 54.0, y - 0.5), "TOX %d%%" % tox_pct, 10, tox_col, HORIZONTAL_ALIGNMENT_RIGHT, 54.0)

	y += 7.0
	ci.draw_line(Vector2(x, y), Vector2(x + iw, y), Color(pal.border, 0.55), 1.0)

	# --- Optional Tactical Warning Banner ---
	if warn_text != "":
		y += 3.0
		var br := Rect2(x, y, iw, 18.0)
		ci.draw_rect(br, Color(warn_col, 0.14 + 0.08 * fast_pulse))
		ci.draw_rect(br, Color(warn_col, 0.78), false, 1.0)
		hud._txt(Vector2(x + 4.0, y + 13.0), hud._fit(warn_text, iw - 8.0, 10), 10, warn_col.lightened(0.15), HORIZONTAL_ALIGNMENT_CENTER, iw - 8.0)
		y += 20.0

	# --- Crew Roster Rows (calm when healthy; icons & stress bars light up on exception) ---
	var col_orig_w := 5.0
	var col_stat_w := 56.0
	var col_icon_w := 24.0
	var col_name_w := clampf(iw * 0.36, 98.0, 116.0)
	var col_task_w := iw - col_orig_w - col_name_w - col_icon_w - col_stat_w - 8.0

	var x_orig := x
	var x_name := x_orig + col_orig_w + 4.0
	var x_task := x_name + col_name_w + 2.0
	var x_icon := x_task + col_task_w + 2.0
	var x_stat := x + iw - col_stat_w

	var name_fs := 13 if row_h >= 19.5 else 12
	var task_fs := 12 if row_h >= 19.5 else 11
	var ty_off := 11.5 if row_h < 19.5 else 13.5
	var bh := 2.5
	var bx := x_name
	var bw := iw - (x_name - x)
	var gap := 3.0
	var inv_blackout := 1.0 / CrewMember.BLACKOUT_STRESS

	y += 2.0
	for idx in n:
		var c: CrewMember = crew[idx]
		var dead := c.hp <= 0.0
		var st := _crew_status_badge(c)
		var scol := _status_color(st)
		var buckled := c.buckled
		var pinned := c.pinned
		var bleed := c.bleeding
		var suit := c.suit_integrity
		var oxy := c.oxygen
		var in_vac := c.in_vacuum

		var row_rect := Rect2(x - 2.0, y, iw + 4.0, row_h - 1.0)
		if dead:
			ci.draw_rect(row_rect, Color(0.28, 0.05, 0.05, 0.22))
		elif bleed > 0.05:
			ci.draw_rect(row_rect, Color(COL_BLEED, 0.08 + 0.06 * pulse))
		elif oxy < 0.7 or suit < 0.99:
			ci.draw_rect(row_rect, Color(COL_HYPOXIA, 0.08 + 0.06 * pulse))
		elif not buckled and (pinned or g_load >= 2.5):
			ci.draw_rect(row_rect, Color(COL_WARN, 0.09 + 0.05 * fast_pulse))
		elif idx % 2 == 1:
			ci.draw_rect(row_rect, Color(1.0, 1.0, 1.0, 0.02))

		var ty := y + ty_off

		# 1. Subtle 3px origin accent tick (E / M / B) instead of a noisy mini-box
		var oc := c.origin_code()
		var ocol: Color = ORIGIN_COLORS.get(oc, Hud.DIM)
		if dead:
			ocol = Color(ocol, 0.30)
		ci.draw_rect(Rect2(x_orig, y + 3.0, 3.0, row_h - 6.0), Color(ocol, 0.72))

		# 2. Rank & Surname
		var name_col := Hud.TEXT if st == "OK" or st == "SUITED" else scol
		if dead:
			name_col = Color(0.58, 0.32, 0.32)
		hud._txt(Vector2(x_name, ty), hud._fit(_crew_title(c), col_name_w - 2.0, name_fs), name_fs, hud._hit_flash(name_col, c.last_hit))

		# 3. Current station OR active task
		var task_str := _format_task(c)
		var task_col := _task_color(c)
		hud._txt(Vector2(x_task, ty), hud._fit(task_str, col_task_w - 2.0, task_fs), task_fs, task_col)

		# 4. Exception-only Couch & Suit warning icons (stay hidden when buckled in normal atmo)
		if not dead:
			if not buckled:
				_draw_couch_icon(ci, Vector2(x_icon + 5.0, ty - 4.0), false, pinned, brace_on, g_load, fast_pulse)
			if suit < 0.99 or oxy < 0.80 or in_vac:
				_draw_suit_icon(ci, Vector2(x_icon + 18.0, ty - 4.0), suit, oxy, in_vac, fast_pulse)

		# 5. Status badge: calm subtle dot/text when OK; highlighted pill only for active conditions
		if st == "OK":
			ci.draw_circle(Vector2(x_stat + 14.0, ty - 4.0), 2.5, Color(COL_OK, 0.72))
			hud._txt(Vector2(x_stat + 22.0, ty - 0.5), "OK", 11, Color(COL_OK, 0.88))
		else:
			var sb_rect := Rect2(x_stat, ty - 11.0, col_stat_w, 13.0)
			ci.draw_rect(sb_rect, Color(scol, 0.18))
			ci.draw_rect(sb_rect, Color(scol, 0.58), false, 1.0)
			hud._txt(Vector2(x_stat, ty - 1.0), st, 11, scol, HORIZONTAL_ALIGNMENT_CENTER, col_stat_w)

		# 6. Clean progress bar(s): show HP only when injured OR when secondary stress/O2/tox is active
		if not dead:
			var hp_f := clampf(c.hp * 0.01, 0.0, 1.0)
			var g_f := clampf(c.g_stress * inv_blackout, 0.0, 1.0)
			var show_o2 := oxy < 0.94 or suit < 0.99
			var show_tox := not show_o2 and c.toxicity > 0.22
			var show_g := g_f > 0.16
			var show_hp := hp_f < 0.99 or bleed > 0.05 or show_g or show_o2 or show_tox
			if show_hp:
				var by := y + row_h - 3.5
				var hp_c := COL_OK if hp_f > 0.72 else (COL_WARN if hp_f > 0.35 else COL_CRIT)
				if bleed > 0.05:
					hp_c = hp_c.lerp(COL_BLEED, 0.45 + 0.35 * pulse)
				if not show_g and not show_o2 and not show_tox:
					hud._bar(Rect2(bx, by, bw, bh), hp_f, hp_c)
				else:
					var w_hp := bw * 0.44
					var w_sec := bw - w_hp - gap
					hud._bar(Rect2(bx, by, w_hp, bh), hp_f, hp_c)
					if show_o2:
						var o2_c := COL_HYPOXIA if oxy > 0.45 else COL_BLEED.lerp(COL_HYPOXIA, 0.4 * fast_pulse)
						hud._bar(Rect2(bx + w_hp + gap, by, w_sec, bh), oxy, o2_c)
					elif show_g:
						var g_c := COL_BLACKOUT.lerp(COL_TOXIC, clampf((g_f - 0.5) * 2.0, 0.0, 1.0))
						hud._bar(Rect2(bx + w_hp + gap, by, w_sec, bh), g_f, g_c)
					else:
						var tx_c := Color(0.32, 0.92, 0.68).lerp(COL_TOXIC, clampf(c.toxicity * 1.35, 0.0, 1.0))
						hud._bar(Rect2(bx + w_hp + gap, by, w_sec, bh), c.toxicity, tx_c)

		y += row_h

	# --- Exception-Based Modules Footer ---
	y += 4.0
	ci.draw_line(Vector2(x, y), Vector2(x + iw, y), Color(pal.border, 0.50), 1.0)
	y += 14.0
	if total_dmg_items == 0:
		hud._txt(Vector2(x, y), "SYSTEMS OPERATIONAL", 11, Color(COL_OK, 0.75))
		hud._txt(Vector2(x, y), "[TAB] X-RAY", 11, Color(Hud.DIM, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, iw)
	else:
		var hidden := _shown_mods.size() - shown_cap
		var heading := "DAMAGED MODULES" if hidden == 0 else "DAMAGED MODULES · +%d" % hidden
		hud._txt(Vector2(x, y), heading, 11, COL_WARN)
		hud._txt(Vector2(x, y), "[TAB] X-RAY", 11, Color(Hud.DIM, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, iw)
		y += 3.0
		var col_w := iw * 0.5
		var mi := 0
		for i in shown_cap:
			var m: ShipModule = _shown_mods[i]
			var mx := x + (mi & 1) * col_w
			var my := y + 13.0 + (mi >> 1) * mod_row_h
			hud._txt(Vector2(mx, my), hud._fit(m.display_name, col_w - 6.0, 11), 11, hud._hit_flash(Hud.STATE_COLORS[m.state()], m.last_hit))
			mi += 1
		if pdc_damaged:
			var pf := float(pdc_ok) / maxf(pdc_n, 1)
			var pc: Color = Hud.STATE_COLORS[1] if pf > 0.6 else (Hud.STATE_COLORS[2] if pf > 0.0 else Hud.STATE_COLORS[3])
			hud._txt(Vector2(x + (mi & 1) * col_w, y + 13.0 + (mi >> 1) * mod_row_h), "PDC mounts %d/%d" % [pdc_ok, pdc_n], 11, pc)


static func _crew_status_badge(c: CrewMember) -> String:
	var raw := c.status_text()
	match raw:
		"KIA":
			return "KIA"
		"CRITICAL":
			return "CRIT"
		"BLACKOUT":
			return "BLACKOUT"
		"HYPOXIA":
			return "HYPOXIA"
		"BLEED":
			return "BLEED"
		"WOUNDED":
			return "WOUND"
		"SUITED":
			return "SUITED"
	if c.oxygen < 0.70:
		return "HYPOXIA"
	if c.bleeding > 0.05:
		return "BLEED"
	if c.in_vacuum:
		return "SUITED"
	return "OK"


static func _status_color(st: String) -> Color:
	match st:
		"KIA":
			return COL_KIA
		"CRIT":
			return COL_CRIT
		"BLACKOUT":
			return COL_BLACKOUT
		"HYPOXIA":
			return COL_HYPOXIA
		"BLEED":
			return COL_BLEED
		"WOUND":
			return COL_WARN
		"SUITED":
			return COL_SUIT
	return COL_OK


static func _format_task(c: CrewMember) -> String:
	if c.hp <= 0.0:
		return "—"
	if c.unconscious:
		return "Unconscious"
	var task := c.task
	if task != "" and task != "station":
		var lbl := c.task_label
		if lbl != "":
			if lbl.begins_with("To "):
				return "-> " + lbl.substr(3)
			if lbl.begins_with("->"):
				return lbl
			return "-> " + lbl
		match task:
			"transit":
				return "In Transit"
			"repair":
				return "-> Repairing"
			"brace_joint":
				return "-> Bracing Hull"
			"seal":
				return "-> Sealing Hull"
			"triage":
				return "-> Triage"
			"patch_suit":
				return "-> Suit Patch"
			"brace":
				return "-> Crash Couch"
	if c.role != c.base_role and Ship.STATIONS.has(c.role):
		return "-> " + str(STATION_SHORT.get(c.role, ShipDefs.ROLE_TITLE.get(c.role, c.role)))
	return str(STATION_SHORT.get(c.base_role, ShipDefs.ROLE_TITLE.get(c.base_role, c.base_role)))


static func _task_color(c: CrewMember) -> Color:
	if c.hp <= 0.0:
		return Color(Hud.DIM, 0.4)
	if c.unconscious:
		return Color(COL_BLACKOUT, 0.85)
	if c.pinned:
		return COL_BLEED
	match c.task:
		"triage", "patch_suit":
			return COL_TRIAGE
		"seal":
			return COL_SUIT
		"repair", "brace_joint":
			return COL_WARN
		"transit":
			return COL_TRANSIT
		"brace":
			return COL_BRACE
	if c.role != c.base_role and Ship.STATIONS.has(c.role):
		return COL_TRANSIT
	return Hud.DIM


func _draw_couch_icon(ci: CanvasItem, ctr: Vector2, buckled: bool, pinned: bool, brace_on: bool, g_load: float, pulse: float) -> void:
	if buckled:
		var col := COL_BRACE if brace_on else Color(COL_OK, 0.72)
		var r := Rect2(ctr.x - 3.5, ctr.y - 3.5, 7.0, 7.0)
		ci.draw_rect(r, Color(col, 0.22))
		ci.draw_rect(r, col, false, 1.0)
		ci.draw_line(Vector2(ctr.x - 2.0, ctr.y - 1.5), Vector2(ctr.x + 2.0, ctr.y + 1.5), col, 1.1)
		ci.draw_line(Vector2(ctr.x + 2.0, ctr.y - 1.5), Vector2(ctr.x - 2.0, ctr.y + 1.5), col, 1.1)
	else:
		var col := COL_BLEED if (pinned or g_load >= 3.0) else COL_WARN
		if pinned or g_load >= 2.0:
			col = col.lerp(Color.WHITE, 0.35 * pulse)
		var pts := _unbuckled_pts
		pts[0] = Vector2(ctr.x, ctr.y - 4.0)
		pts[1] = Vector2(ctr.x + 4.0, ctr.y)
		pts[2] = Vector2(ctr.x, ctr.y + 4.0)
		pts[3] = Vector2(ctr.x - 4.0, ctr.y)
		pts[4] = pts[0]
		ci.draw_polyline(pts, col, 1.3)


static func _draw_suit_icon(ci: CanvasItem, ctr: Vector2, suit: float, oxy: float, in_vac: bool, pulse: float) -> void:
	if suit < 0.99 or oxy < 0.80:
		var col := COL_BLEED.lerp(COL_HYPOXIA, 0.45 * pulse)
		ci.draw_arc(ctr, 3.8, 0, TAU, 10, col, 1.4)
		ci.draw_line(Vector2(ctr.x - 3.2, ctr.y - 3.2), Vector2(ctr.x + 3.2, ctr.y + 3.2), COL_BLEED, 1.4)
	elif in_vac:
		ci.draw_circle(ctr, 3.5, Color(COL_SUIT, 0.28))
		ci.draw_arc(ctr, 3.5, 0, TAU, 10, COL_SUIT, 1.2)
	else:
		ci.draw_arc(ctr, 3.0, 0, TAU, 8, Color(Hud.DIM, 0.35), 1.0)


func _draw_corner_ticks(ci: CanvasItem, r: Rect2, col: Color) -> void:
	var s := 7.0
	var p := r.position
	var br := r.end
	var c := _corner_pts
	c[0] = p; c[1] = Vector2(p.x + s, p.y)
	c[2] = p; c[3] = Vector2(p.x, p.y + s)
	c[4] = br; c[5] = Vector2(br.x - s, br.y)
	c[6] = br; c[7] = Vector2(br.x, br.y - s)
	ci.draw_multiline(c, col, 1.5)


# --- Living X-Ray Internal Schematic ------------------------------------------

func draw_xray(hud: Hud, pl: Ship) -> void:
	var ci: CanvasItem = hud._ci
	var pal: Dictionary = HudTactical.palette(pl)
	# Leave the pilot's sight and both side panels visible.
	var w := minf(940.0, maxf(640.0, hud.size.x - 752.0))
	var h := 320.0
	var r := Rect2((hud.size.x - w) * 0.5, hud.size.y - 400.0, w, h)
	hud._panel(r, "", pal.cyan)
	CicTheme.draw_scanline_grid(ci, Rect2(r.position.x + 2.0, r.position.y + 20.0, r.size.x - 4.0, r.size.y - 22.0), pal, 0.03)

	var y := r.position.y + 15.0
	var lx := r.end.x - 432.0
	var title := "X-RAY  //  %s  [TAB]" % pl.ship_name.to_upper()
	hud._txt(Vector2(r.position.x + 26.0, y), hud._fit(title, w - 480.0, 13), 13, pal.accent_hi)
	ci.draw_circle(Vector2(lx, y - 4.5), 3.8, COL_OK)
	hud._txt(Vector2(lx + 9.0, y), "BUCKLED", 13, Hud.TEXT)
	ci.draw_arc(Vector2(lx + 94.0, y - 4.5), 4.5, 0, TAU, 14, COL_WARN, 1.6)
	hud._txt(Vector2(lx + 104.0, y), "ON DECK", 13, Hud.TEXT)
	ci.draw_line(Vector2(lx + 184.0, y - 4.5), Vector2(lx + 200.0, y - 4.5), COL_TRANSIT, 2.0)
	hud._txt(Vector2(lx + 206.0, y), "TRANSIT", 13, Hud.TEXT)
	var vr := Rect2(lx + 286.0, y - 10.0, 13.0, 10.0)
	ci.draw_rect(vr, Color(COL_BLEED, 0.45))
	ci.draw_line(vr.position, vr.end, COL_SUIT, 1.4)
	hud._txt(Vector2(lx + 306.0, y), "VAC / BREACH", 13, Hud.TEXT)

	var view_h := (h - 34.0) * 0.5
	var side_r := Rect2(r.position.x + 12.0, r.position.y + 24.0, w - 24.0, view_h)
	var top_r := Rect2(r.position.x + 12.0, r.position.y + 28.0 + view_h, w - 24.0, view_h)
	ci.draw_line(Vector2(r.position.x + 12.0, top_r.position.y - 2.0), Vector2(r.end.x - 12.0, top_r.position.y - 2.0), Color(pal.border, 0.50), 1.0)
	_draw_xray_view(hud, pl, side_r, true, true)
	_draw_xray_view(hud, pl, top_r, false, false)


func _draw_xray_view(hud: Hud, s: Ship, r: Rect2, is_side: bool, show_sec_labels: bool) -> void:
	var ci: CanvasItem = hud._ci
	var cs: CrewSystem = s.crew_sys
	var now: float = hud._now()
	var btime: float = hud.battle.time
	var pulse := 0.5 + 0.5 * sin(now * 6.5)

	hud._txt(r.position + Vector2(2.0, 14.0), "SIDE" if is_side else "TOP", 13, Hud.TEXT)

	var L := s.length * 1.15
	var hmax := 1.0
	var hull_boxes := s.hull_boxes
	if is_side:
		for b in hull_boxes:
			hmax = maxf(hmax, maxf(absf(b.position.y), absf(b.end.y)))
	else:
		for b in hull_boxes:
			hmax = maxf(hmax, maxf(absf(b.position.x), absf(b.end.x)))
	var sc := minf(r.size.x / L, r.size.y / (hmax * 2.35))
	var cx := r.position.x + r.size.x * 0.5
	var cy := r.position.y + r.size.y * 0.52

	var sp := cs.section_pressure if cs != null else PackedFloat32Array()
	var sb := cs.section_breaches if cs != null else PackedInt32Array()
	var sp_n := sp.size()
	var sb_n := sb.size()
	var box_sec := s._box_sec
	var box_sec_n := box_sec.size()

	# 1. Hull boxes shaded by per-section atmospheric pressure.
	var pitch := HullFracture.deck_pitch(s.length)
	_sec_rects.clear()
	for bi in hull_boxes.size():
		var b: AABB = hull_boxes[bi]
		var bp := b.position
		var be := b.end
		var ax0 := cx + bp.z * sc
		var ay0 := cy - (bp.y if is_side else bp.x) * sc
		var ax1 := cx + be.z * sc
		var ay1 := cy - (be.y if is_side else be.x) * sc
		var rr := Rect2(minf(ax0, ax1), minf(ay0, ay1), absf(ax1 - ax0), absf(ay1 - ay0))
		var si: int = box_sec[bi] if bi < box_sec_n else 0
		if show_sec_labels:
			if _sec_rects.has(si):
				_sec_rects[si] = (_sec_rects[si] as Rect2).merge(rr)
			else:
				_sec_rects[si] = rr

		var pr := sp[si] if si >= 0 and si < sp_n else 1.0
		var br := sb[si] if si >= 0 and si < sb_n else 0
		if pr < 0.98 or br > 0:
			var loss := 1.0 - clampf(pr, 0.0, 1.0)
			var fill_col := Color(0.95, 0.22, 0.20, 0.14 + 0.16 * loss + (0.08 * pulse if br > 0 else 0.0)) if br > 0 else Color(0.22, 0.58, 0.88, 0.12 + 0.18 * loss)
			var edge_col := Color(COL_BLEED, 0.72 + 0.22 * pulse) if br > 0 else Color(COL_SUIT, 0.55 + 0.25 * loss)
			ci.draw_rect(rr, fill_col)
			_draw_hatch(ci, rr, Color(edge_col, 0.28 + 0.20 * loss), 7.0)
			ci.draw_rect(rr, edge_col, false, 1.2)
		else:
			ci.draw_rect(rr, Color(0.48, 0.66, 0.84, 0.11))
			ci.draw_rect(rr, Color(0.50, 0.68, 0.85, 0.36), false, 1.0)

		if pitch * sc >= 6.0:
			for deck in range(ceili(bp.z / pitch), ceili(be.z / pitch)):
				var x := cx + deck * pitch * sc
				ci.draw_line(Vector2(x, ay0), Vector2(x, ay1), Color(0.6, 0.8, 1.0, 0.22))

	# 1b. Torn-off hull chunks (unpatchable open cavities).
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
			var cr := Rect2(minf(ax0, ax1), minf(ay0, ay1), maxf(3.0, absf(ax1 - ax0)), maxf(3.0, absf(ay1 - ay0)))
			var open_col := Color(0.96, 0.24, 0.18, 0.26) if bool(ch.hab) else Color(0.85, 0.52, 0.20, 0.20)
			ci.draw_rect(cr, open_col)
			_draw_hatch(ci, cr, Color(open_col.r, open_col.g, open_col.b, 0.55), 5.0)
			ci.draw_rect(cr, Color(open_col.r, open_col.g, open_col.b, 0.85), false, 1.2)

	# 2. Internal modules.
	for m in s.modules:
		if m.detached:
			continue
		var mp := m.aabb.position
		var me := m.aabb.end
		var ax0 := cx + mp.z * sc
		var ay0 := cy - (mp.y if is_side else mp.x) * sc
		var ax1 := cx + me.z * sc
		var ay1 := cy - (me.y if is_side else me.x) * sc
		var rw := maxf(2.0, absf(ax1 - ax0))
		var rh := maxf(2.0, absf(ay1 - ay0))
		var rr := Rect2(minf(ax0, ax1), minf(ay0, ay1), rw, rh)
		var col: Color = Hud.STATE_COLORS[m.state()]
		ci.draw_rect(rr, Color(col, 0.40))
		ci.draw_rect(rr, Color(col, 0.88), false, 1.0)
		var since := btime - m.last_hit
		if since < 2.5:
			var hpulse := (1.0 - since * 0.4) * (0.6 + 0.4 * sin(since * 18.0))
			ci.draw_rect(rr.grow(2.0), Color(1, 1, 1, hpulse), false, 2.0)

	# 3. Weakened structural joints.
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
		var col: Color = Hud.STATE_COLORS[0 if fr > 0.75 else (1 if fr > 0.35 else 2)]
		ci.draw_rect(rr, Color(col, 0.85), false, 1.5)
		var jsince := btime - j.last_hit
		if jsince < 2.5:
			ci.draw_rect(rr.grow(2.0), Color(1, 1, 1, 1.0 - jsince * 0.4), false, 1.5)

	# Mark the same breach the damage control team is heading toward.
	for si in sb_n:
		if sb[si] <= 0 or not s.structure.has_section(si):
			continue
		var leak := cs._breach_pos[si]
		var point := Vector2(cx + leak.z * sc, cy - (leak.y if is_side else leak.x) * sc)
		ci.draw_circle(point, 3.0, COL_BLEED)
		ci.draw_arc(point, 5.0 + 2.0 * pulse, 0, TAU, 16, Color(COL_BLEED, 1.0 - 0.5 * pulse), 1.5)

	# 4. Section atmospheric labels (on SIDE view, only for breached/depressurized sections).
	_xray_placed.clear()
	_xray_placed.append(Rect2(r.position, Vector2(42.0, 18.0)))
	# Reserve all markers first, including seats drawn later in the loop.
	for c in s.crew:
		var cp := c.pos
		var mark := Vector2(cx + cp.z * sc, cy - (cp.y if is_side else cp.x) * sc)
		_xray_placed.append(Rect2(mark, Vector2.ZERO).grow(5.5))
	if show_sec_labels:
		for si in _sec_rects:
			var srect: Rect2 = _sec_rects[si]
			var pr := sp[si] if si >= 0 and si < sp_n else 1.0
			var br := sb[si] if si >= 0 and si < sb_n else 0
			if pr >= 0.98 and br == 0:
				continue
			var sn := _short_section_name(_section_name(s, cs, si))
			var txt := "%s VAC" % sn if pr < 0.08 else ("%s %d%%" % [sn, int(round(pr * 100.0))])
			var lcol := COL_BLEED if br > 0 else (COL_SUIT if pr < 0.15 else COL_WARN)
			var tw := hud._str_width(txt, 12)
			var lp := Vector2(clampf(srect.get_center().x - tw * 0.5, r.position.x + 44.0, r.end.x - tw - 4.0), maxf(r.position.y + 14.0, srect.position.y - 4.0))
			var lr := Rect2(lp.x - 3.0, lp.y - 12.0, tw + 6.0, 16.0)
			if hud._claim_rect(_xray_placed, lr):
				ci.draw_rect(lr, Color(0.02, 0.04, 0.07, 0.82))
				hud._txt(lp, txt, 12, lcol)

	# 5. Live crew transit vectors, status pulses, and decluttered role/task labels.
	for c in s.crew:
		var cp := c.pos
		var p := Vector2(cx + cp.z * sc, cy - (cp.y if is_side else cp.x) * sc)
		var cdp := c.dest_pos
		var dp := Vector2(cx + cdp.z * sc, cy - (cdp.y if is_side else cdp.x) * sc)
		var dead := c.hp <= 0.0
		var st := _crew_status_badge(c)
		var col := _status_color(st)

		# Dotted movement vector from pos -> dest_pos
		if not dead and p.distance_squared_to(dp) > 12.25:
			var vcol := _task_color(c)
			_draw_dotted_vector(ci, p, dp, Color(vcol, 0.85), now)
			ci.draw_arc(dp, 3.0, 0, TAU, 10, Color(vcol, 0.75), 1.0)

		# Bleeding red pulse
		if not dead and c.bleeding > 0.05:
			var br := 5.5 + 3.5 * pulse
			ci.draw_arc(p, br, 0, TAU, 14, Color(COL_BLEED, 0.85 - 0.35 * pulse), 1.6)

		# Hypoxia / suit-breach cyan pulse
		if not dead and (c.oxygen < 0.75 or c.suit_integrity < 0.99):
			var hr := 6.0 + 3.0 * (1.0 - pulse)
			ci.draw_arc(p, hr, 0, TAU, 14, Color(COL_HYPOXIA, 0.85), 1.5)

		# Unbuckled ring indicator
		if not dead and not c.buckled:
			var ucol := COL_BLEED if (c.pinned or s.g_load >= 3.0) else COL_WARN
			ci.draw_arc(p, 5.5, 0, TAU, 12, Color(ucol, 0.88), 1.3)

		# Crew marker
		if dead:
			ci.draw_line(Vector2(p.x - 3.0, p.y - 3.0), Vector2(p.x + 3.0, p.y + 3.0), COL_KIA, 1.6)
			ci.draw_line(Vector2(p.x + 3.0, p.y - 3.0), Vector2(p.x - 3.0, p.y + 3.0), COL_KIA, 1.6)
		else:
			ci.draw_circle(p, 3.2, col)
			ci.draw_arc(p, 3.2, 0, TAU, 10, Color(0.02, 0.04, 0.07, 0.9), 0.9)

		var csince := btime - c.last_hit
		if csince < 2.5:
			ci.draw_arc(p, 6.5, 0, TAU, 10, Color(1, 1, 1, 1.0 - csince * 0.4), 1.5)

		# Role and task labels (prioritized on SIDE view; distressed/moving on both)
		var task := c.task
		var urgent := st == "BLEED" or st == "HYPOXIA" or st == "BLACKOUT" or st == "CRIT"
		if show_sec_labels or (not dead and (task != "station" or urgent)):
			var tag: String = ROLE_TAG.get(c.base_role, "CRW")
			var ltxt := tag
			var lcol := Hud.TEXT
			if dead:
				ltxt = "%s KIA" % tag
				lcol = Color(COL_KIA, 0.8)
			elif urgent:
				ltxt = "%s %s" % [tag, st]
				lcol = col
			elif task != "" and task != "station":
				ltxt = "%s %s" % [tag, _format_task(c)]
				lcol = _task_color(c)
			elif c.role != c.base_role and Ship.STATIONS.has(c.role):
				ltxt = "%s>%s" % [tag, ROLE_TAG.get(c.role, c.role.to_upper())]
				lcol = COL_TRANSIT
			_draw_xray_callout(hud, ci, r, p, ltxt, lcol)


# Prefer a nearby label, then move out a row when seats overlap in projection.
const CALLOUT_OFFSETS := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 1),
	Vector2i(1, -1), Vector2i(-1, -1), Vector2i(1, 1), Vector2i(-1, 1),
	Vector2i(0, -2), Vector2i(0, 2), Vector2i(1, -2), Vector2i(-1, -2),
	Vector2i(1, 2), Vector2i(-1, 2)
]


func _draw_xray_callout(hud: Hud, ci: CanvasItem, bounds: Rect2, p: Vector2, text: String, col: Color) -> void:
	var tag := hud._fit(text, 136.0, 13)
	var width := hud._str_width(tag, 13) + 10.0
	for offset: Vector2i in CALLOUT_OFFSETS:
		var center := p + Vector2(offset.x * (width * 0.5 + 10.0), offset.y * 22.0)
		var box := Rect2(center.x - width * 0.5, center.y - 9.0, width, 18.0)
		if not bounds.encloses(box) or not hud._claim_rect(_xray_placed, box.grow(1.5)):
			continue
		var edge := p.clamp(box.position, box.end)
		ci.draw_line(p + p.direction_to(edge) * 4.0, edge, Color(col, 0.76), 1.3)
		ci.draw_rect(box, Color(0.012, 0.025, 0.045, 0.94))
		hud._txt(box.position + Vector2(5.0, 14.0), tag, 13, col)
		return


## Diagonal vacuum hatching clipped cleanly to `rect` (single batched draw_multiline).
func _draw_hatch(ci: CanvasItem, rect: Rect2, col: Color, step: float) -> void:
	var w := rect.size.x
	var h := rect.size.y
	if w < 3.0 or h < 3.0:
		return
	var rx := rect.position.x
	var ry := rect.position.y
	var d := step * 0.5
	var lim := w + h
	_hatch_pts.clear()
	while d < lim:
		_hatch_pts.append(Vector2(rx + maxf(0.0, d - h), ry + minf(h, d)))
		_hatch_pts.append(Vector2(rx + minf(w, d), ry + maxf(0.0, d - w)))
		d += step
	if _hatch_pts.size() >= 2:
		ci.draw_multiline(_hatch_pts, col, 1.0)


## Animated dotted movement vector from `a` to `b` (single batched draw_multiline).
func _draw_dotted_vector(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, now: float) -> void:
	var seg := b - a
	var dist := seg.length()
	if dist < 2.0:
		return
	var dir := seg / dist
	var dash := 3.5
	var period := 7.0
	var t := fmod(now * 18.0, period)
	_dot_pts.clear()
	while t < dist:
		var t1 := minf(t + dash, dist)
		_dot_pts.append(a + dir * t)
		_dot_pts.append(a + dir * t1)
		t += period
	if _dot_pts.size() >= 2:
		ci.draw_multiline(_dot_pts, col, 1.3)
