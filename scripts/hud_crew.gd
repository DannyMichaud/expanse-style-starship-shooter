class_name HudCrew
extends RefCounted
## Realistic Expanse Crew & Life-Support HUD panel + Living X-Ray Internal
## Schematic. Safely guards optional CrewMember / CrewSystem properties so it
## runs cleanly both standalone and alongside CrewSystem.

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


# --- Safe optional property accessors -----------------------------------------

static func _get_crew_sys(pl: Ship) -> Variant:
	if pl != null and "crew_sys" in pl:
		return pl.get("crew_sys")
	return null


static func _c_prop(c: CrewMember, prop: StringName, fallback: Variant) -> Variant:
	if c != null and prop in c:
		var v: Variant = c.get(prop)
		if v != null:
			return v
	return fallback


static func _c_origin_code(c: CrewMember, pl: Ship) -> String:
	if c.has_method("origin_code"):
		return str(c.call("origin_code"))
	var orig: String = str(_c_prop(c, &"origin", ""))
	if orig != "":
		return orig.left(1).to_upper()
	return "M" if pl.faction == ShipDefs.FACTION_MCRN else "E"


static func _c_buckled(c: CrewMember) -> bool:
	return bool(_c_prop(c, &"buckled", true))


static func _c_pinned(c: CrewMember) -> bool:
	return bool(_c_prop(c, &"pinned", false))


static func _c_bleeding(c: CrewMember) -> float:
	return float(_c_prop(c, &"bleeding", 0.0))


static func _c_suit(c: CrewMember) -> float:
	return float(_c_prop(c, &"suit_integrity", 1.0))


static func _c_oxygen(c: CrewMember) -> float:
	return float(_c_prop(c, &"oxygen", 1.0))


static func _c_in_vacuum(c: CrewMember, pl: Ship, cs: Variant) -> bool:
	if "in_vacuum" in c:
		return bool(c.get("in_vacuum"))
	if cs != null and "section_pressure" in cs:
		var sp: PackedFloat32Array = cs.get("section_pressure")
		var si := pl.structure.section_at(c.pos)
		if si >= 0 and si < sp.size():
			return sp[si] < 0.35
	return false


static func _c_task(c: CrewMember) -> String:
	return str(_c_prop(c, &"task", "station"))


static func _c_task_label(c: CrewMember) -> String:
	return str(_c_prop(c, &"task_label", ""))


static func _c_dest_pos(c: CrewMember) -> Vector3:
	return Vector3(_c_prop(c, &"dest_pos", c.pos))


static func _is_braced(pl: Ship, cs: Variant) -> bool:
	if cs != null and "brace_order" in cs:
		return bool(cs.get("brace_order"))
	return bool(pl.get_meta("brace_order", false))


static func _short_section_name(raw: String) -> String:
	var u := raw.to_upper().strip_edges()
	if u.begins_with("ENGINEERING"):
		return "ENG"
	if u.begins_with("COMMAND"):
		return "CMD"
	if u.begins_with("MISSILE"):
		return "BOW"
	if u.begins_with("DRIVE POD"):
		return u.replace("DRIVE ", "")
	if u.length() > 7:
		return u.left(7).strip_edges()
	return u if u != "" else "HULL"


static func _section_name(pl: Ship, cs: Variant, si: int) -> String:
	if cs != null and cs.has_method("section_name"):
		return str(cs.call("section_name", si))
	if pl.structure != null and si >= 0 and si < pl.structure.layout.sections.size():
		return str(pl.structure.layout.sections[si].name)
	return "Hull"


# --- Crew & Life-Support HUD Panel --------------------------------------------

func draw_crew_panel(hud: Hud, pl: Ship) -> void:
	var ci: CanvasItem = hud._ci
	var cs: Variant = _get_crew_sys(pl)
	var now: float = hud._now()
	var pulse := 0.5 + 0.5 * sin(now * 6.0)
	var fast_pulse := 0.5 + 0.5 * sin(now * 11.0)

	# Gather crew & life-support aggregates
	var n := pl.crew.size()
	var cap_n := 0
	var alive_n := 0
	var unbuckled_n := 0
	var pinned_n := 0
	var bleeding_n := 0
	var suit_breach_n := 0
	var max_tox := 0.0
	for c in pl.crew:
		if not c.dead():
			alive_n += 1
			if c.capable():
				cap_n += 1
			if not _c_buckled(c):
				unbuckled_n += 1
			if _c_pinned(c):
				pinned_n += 1
			if _c_bleeding(c) > 0.05:
				bleeding_n += 1
			if _c_suit(c) < 0.99 or _c_oxygen(c) < 0.75:
				suit_breach_n += 1
			max_tox = maxf(max_tox, c.toxicity)
	if cs != null and cs.has_method("unbuckled_count"):
		unbuckled_n = int(cs.call("unbuckled_count"))
	if cs != null and cs.has_method("pinned_count"):
		pinned_n = int(cs.call("pinned_count"))
	if cs != null and cs.has_method("bleeding_count"):
		bleeding_n = int(cs.call("bleeding_count"))
	if cs != null and cs.has_method("suit_breach_count"):
		suit_breach_n = int(cs.call("suit_breach_count"))
	var brace_on := _is_braced(pl, cs)

	# Atmosphere summary across attached structural sections
	var avg_p := 1.0
	var worst_p := 1.0
	var worst_si := -1
	var total_breaches := 0
	if cs != null and "section_pressure" in cs:
		var sp: PackedFloat32Array = cs.get("section_pressure")
		var sb: PackedInt32Array = cs.get("section_breaches") if "section_breaches" in cs else PackedInt32Array()
		var p_sum := 0.0
		var p_cnt := 0
		for si in sp.size():
			if pl.structure != null and not pl.structure.has_section(si):
				continue
			var pr := sp[si]
			var br := sb[si] if si < sb.size() else 0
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
		atmo_text = "ATMO %d%%" % int(round(avg_p * 100.0))
		atmo_col = COL_WARN

	# Tactical warning banner (highest-priority active crew hazard)
	var warn_text := ""
	var warn_col := COL_WARN
	if pl.alive and not pl.derelict:
		if pinned_n > 0:
			warn_text = "! %d PINNED AT %.1fg — CUT THRUST OR BRACE [B]" % [pinned_n, pl.g_load]
			warn_col = COL_BLEED.lerp(COL_WARN, 0.3 * fast_pulse)
		elif unbuckled_n > 0 and (pl.g_load >= 1.8 or (pl.incoming > 0 and not brace_on)):
			warn_text = "! UNBUCKLED CREW (%d) — CUT THRUST OR BRACE [B]" % unbuckled_n
			warn_col = COL_BLEED if pl.g_load >= 3.0 else COL_WARN
		elif max_tox >= 0.65:
			warn_text = "! JUICE TOXICITY %d%% — STROKE RISK — CUT [J]" % int(round(max_tox * 100.0))
			warn_col = COL_TOXIC
		elif suit_breach_n > 0:
			warn_text = "! SUIT BREACH (%d) — O2 LOSS / HYPOXIA" % suit_breach_n
			warn_col = COL_HYPOXIA.lerp(COL_BLEED, 0.45 * fast_pulse)
		elif bleeding_n > 0:
			warn_text = "! %d CREW BLEEDING — TRIAGE IN PROGRESS" % bleeding_n
			warn_col = COL_BLEED

	# Collect modules for bottom footer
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

	# Dynamic geometry: guaranteed never to overlap Target panel (y=430) or Radar (y=262)
	var panel_w := minf(348.0, maxf(300.0, hud.size.x * 0.23))
	var has_target := pl.target != null and pl.target.alive
	var top_limit := 442.0 if has_target else 274.0
	var max_h := maxf(230.0, hud.size.y - 16.0 - top_limit)

	var header_h := 42.0
	var banner_h := 22.0 if warn_text != "" else 0.0
	var row_h := 24.0 if n <= 6 else (21.5 if n <= 9 else 20.0)
	var mod_row_h := 13.5
	var mod_hdr_h := 22.0
	var pad_bot := 8.0
	var h := header_h + banner_h + n * row_h + mod_hdr_h + mod_rows * mod_row_h + pad_bot
	if h > max_h and n > 0:
		var excess := h - max_h
		var avail_crew := maxf(15.0 * n, n * row_h - excess)
		row_h = avail_crew / float(n)
		h = header_h + banner_h + n * row_h + mod_hdr_h + mod_rows * mod_row_h + pad_bot
		if h > max_h and mod_rows > 0:
			mod_row_h = maxf(11.0, mod_row_h - (h - max_h) / float(mod_rows))
			h = header_h + banner_h + n * row_h + mod_hdr_h + mod_rows * mod_row_h + pad_bot

	var r := Rect2(hud.size.x - 16.0 - panel_w, hud.size.y - 16.0 - h, panel_w, h)
	hud._panel(r)
	_draw_corner_ticks(ci, r, Color(0.45, 0.72, 0.95, 0.65))

	var x := r.position.x + 10.0
	var iw := panel_w - 20.0
	var y := r.position.y + 17.0

	# --- Header Row 1: CREW standing + Atmosphere summary pill ---
	var crew_col := COL_OK if cap_n == n else (COL_WARN if cap_n > n / 2 else COL_BLEED)
	hud._txt(Vector2(x, y), "CREW", 13, Hud.DIM)
	hud._txt(Vector2(x + 44.0, y), "%d/%d" % [cap_n, n], 13, crew_col)
	if alive_n > cap_n:
		hud._txt(Vector2(x + 76.0, y), "(%d down)" % (alive_n - cap_n), 10, COL_WARN)

	var atmo_w := minf(iw * 0.56, hud.font.get_string_size(atmo_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 12.0)
	var atmo_rect := Rect2(x + iw - atmo_w, y - 12.0, atmo_w, 15.0)
	ci.draw_rect(atmo_rect, Color(atmo_col, 0.22 if atmo_alert else 0.12))
	ci.draw_rect(atmo_rect, Color(atmo_col, 0.75 if atmo_alert else 0.4), false, 1.0)
	hud._txt(Vector2(atmo_rect.position.x + 4.0, y - 1.0), hud._fit(atmo_text, atmo_w - 8.0, 11), 11, atmo_col, HORIZONTAL_ALIGNMENT_CENTER, atmo_w - 8.0)

	# --- Header Row 2: BRACE [B] pill + Unbuckled count + Toxicity ---
	y += 18.0
	var brace_txt := "BRACE [B] ON" if brace_on else "[B] BRACE"
	var brace_w := 86.0 if brace_on else 70.0
	var brace_rect := Rect2(x, y - 12.0, brace_w, 15.0)
	if brace_on:
		ci.draw_rect(brace_rect, Color(COL_BRACE, 0.88))
		hud._txt(Vector2(brace_rect.position.x, y - 1.0), brace_txt, 10, Color(0.05, 0.06, 0.08), HORIZONTAL_ALIGNMENT_CENTER, brace_w)
	else:
		ci.draw_rect(brace_rect, Color(0.18, 0.24, 0.30, 0.45))
		ci.draw_rect(brace_rect, Color(0.45, 0.62, 0.78, 0.35), false, 1.0)
		hud._txt(Vector2(brace_rect.position.x, y - 1.0), brace_txt, 10, Hud.DIM, HORIZONTAL_ALIGNMENT_CENTER, brace_w)

	var deck_x := x + brace_w + 8.0
	if unbuckled_n > 0:
		var ucol := COL_BLEED if pl.g_load >= 3.0 else COL_WARN
		hud._txt(Vector2(deck_x, y - 1.0), "%d ON DECK" % unbuckled_n, 10, ucol)
	else:
		hud._txt(Vector2(deck_x, y - 1.0), "ALL STRAPPED", 10, Color(COL_OK, 0.78))

	var tox_pct := int(round(max_tox * 100.0))
	var tox_col := COL_TOXIC if max_tox >= 0.65 else (COL_WARN if max_tox >= 0.35 else Hud.DIM)
	hud._txt(Vector2(x + iw - 74.0, y - 1.0), "TOX %d%%" % tox_pct, 10, tox_col, HORIZONTAL_ALIGNMENT_RIGHT, 74.0)

	y += 6.0
	ci.draw_line(Vector2(x, y), Vector2(x + iw, y), Color(Hud.PANEL_BORDER, 0.5), 1.0)

	# --- Optional Tactical Warning Banner ---
	if warn_text != "":
		y += 3.0
		var br := Rect2(x, y, iw, 17.0)
		ci.draw_rect(br, Color(warn_col, 0.16 + 0.12 * fast_pulse))
		ci.draw_rect(br, Color(warn_col, 0.85), false, 1.0)
		hud._txt(Vector2(x + 4.0, y + 12.0), hud._fit(warn_text, iw - 8.0, 10), 10, warn_col.lightened(0.15), HORIZONTAL_ALIGNMENT_CENTER, iw - 8.0)
		y += 19.0

	# --- Crew Roster Rows ---
	var col_orig_w := 16.0
	var col_stat_w := 56.0
	var col_icon_w := 28.0
	var col_name_w := clampf(iw * 0.32, 92.0, 108.0)
	var col_task_w := iw - col_orig_w - col_name_w - col_icon_w - col_stat_w - 8.0

	var x_orig := x
	var x_name := x_orig + col_orig_w + 3.0
	var x_task := x_name + col_name_w + 2.0
	var x_icon := x_task + col_task_w + 2.0
	var x_stat := x + iw - col_stat_w

	var name_fs := 12 if row_h >= 19.5 else 11
	var task_fs := 11 if row_h >= 19.5 else 10
	var compact := row_h < 18.0

	y += 2.0
	for idx in n:
		var c: CrewMember = pl.crew[idx]
		var st := _crew_status_badge(c, pl, cs)
		var scol := _status_color(st)
		var buckled := _c_buckled(c)
		var pinned := _c_pinned(c)
		var bleed := _c_bleeding(c)
		var suit := _c_suit(c)
		var oxy := _c_oxygen(c)
		var in_vac := _c_in_vacuum(c, pl, cs)

		var row_rect := Rect2(x - 2.0, y, iw + 4.0, row_h - 1.0)
		if c.dead():
			ci.draw_rect(row_rect, Color(0.28, 0.05, 0.05, 0.22))
		elif bleed > 0.05:
			ci.draw_rect(row_rect, Color(COL_BLEED, 0.08 + 0.08 * pulse))
		elif oxy < 0.7 or suit < 0.99:
			ci.draw_rect(row_rect, Color(COL_HYPOXIA, 0.08 + 0.07 * pulse))
		elif not buckled and (pinned or pl.g_load >= 2.2):
			ci.draw_rect(row_rect, Color(COL_WARN, 0.10 + 0.07 * fast_pulse))
		elif idx % 2 == 1:
			ci.draw_rect(row_rect, Color(1.0, 1.0, 1.0, 0.025))

		var ty := y + (11.5 if compact else 12.5)

		# 1. Origin badge (E / M / B)
		var oc := _c_origin_code(c, pl)
		var ocol: Color = ORIGIN_COLORS.get(oc, Hud.DIM)
		if c.dead():
			ocol = Color(ocol, 0.35)
		var ob := Rect2(x_orig, ty - 10.0, 13.0, 12.0)
		ci.draw_rect(ob, Color(ocol, 0.18))
		ci.draw_rect(ob, Color(ocol, 0.72), false, 1.0)
		hud._txt(Vector2(x_orig, ty - 1.0), oc, 9, ocol, HORIZONTAL_ALIGNMENT_CENTER, 13.0)

		# 2. Rank & Surname
		var name_col := Hud.TEXT if st == "OK" or st == "SUITED" else scol
		if c.dead():
			name_col = Color(0.58, 0.32, 0.32)
		hud._txt(Vector2(x_name, ty), hud._fit(c.title(), col_name_w - 2.0, name_fs), name_fs, hud._hit_flash(name_col, c.last_hit))

		# 3. Current station OR active task
		var task_str := _format_task(c, pl)
		var task_col := _task_color(c, pl)
		hud._txt(Vector2(x_task, ty), hud._fit(task_str, col_task_w - 2.0, task_fs), task_fs, task_col)

		# 4. Couch & Suit mini-indicators
		if not c.dead():
			_draw_couch_icon(ci, Vector2(x_icon + 5.0, ty - 4.0), buckled, pinned, brace_on, pl.g_load, fast_pulse)
			_draw_suit_icon(ci, Vector2(x_icon + 19.0, ty - 4.0), suit, oxy, in_vac, fast_pulse)

		# 5. Status badge
		var sb_rect := Rect2(x_stat, ty - 10.0, col_stat_w, 12.0)
		ci.draw_rect(sb_rect, Color(scol, 0.18 if st != "OK" else 0.08))
		if st != "OK":
			ci.draw_rect(sb_rect, Color(scol, 0.55), false, 1.0)
		hud._txt(Vector2(x_stat, ty - 1.0), st, 9, scol, HORIZONTAL_ALIGNMENT_CENTER, col_stat_w)

		# 6. Micro-bars (HP | G-Stress | Juice Toxicity or O2)
		if not c.dead():
			var by := y + row_h - 3.5
			var bh := 2.5 if row_h >= 20.0 else 2.0
			var bx := x_name
			var bw := iw - (x_name - x)
			var gap := 3.0
			var w_hp := bw * 0.36
			var w_g := bw * 0.32
			var w_tx := bw - w_hp - w_g - gap * 2.0

			var hp_f := clampf(c.hp / 100.0, 0.0, 1.0)
			var hp_c := COL_OK if hp_f > 0.72 else (COL_WARN if hp_f > 0.35 else COL_CRIT)
			if bleed > 0.05:
				hp_c = hp_c.lerp(COL_BLEED, 0.45 + 0.45 * pulse)
			hud._bar(Rect2(bx, by, w_hp, bh), hp_f, hp_c)

			var g_f := clampf(c.g_stress / CrewMember.BLACKOUT_STRESS, 0.0, 1.0)
			var g_c := COL_BLACKOUT.lerp(COL_TOXIC, clampf((g_f - 0.5) * 2.0, 0.0, 1.0))
			hud._bar(Rect2(bx + w_hp + gap, by, w_g, bh), g_f, g_c)

			var third_x := bx + w_hp + w_g + gap * 2.0
			if oxy < 0.94 or suit < 0.99:
				var o2_c := COL_HYPOXIA if oxy > 0.45 else COL_BLEED.lerp(COL_HYPOXIA, 0.4 * fast_pulse)
				hud._bar(Rect2(third_x, by, w_tx, bh), oxy, o2_c)
			else:
				var tx_c := Color(0.32, 0.92, 0.68).lerp(COL_TOXIC, clampf(c.toxicity * 1.35, 0.0, 1.0))
				hud._bar(Rect2(third_x, by, w_tx, bh), c.toxicity, tx_c)

		y += row_h

	# --- Modules Footer ---
	y += 4.0
	ci.draw_line(Vector2(x, y), Vector2(x + iw, y), Color(Hud.PANEL_BORDER, 0.45), 1.0)
	y += 14.0
	hud._txt(Vector2(x, y), "MODULES", 12, Hud.DIM)
	hud._txt(Vector2(x + iw - 120.0, y), "HP · G-STR · TOX/O2", 9, Color(Hud.DIM, 0.7), HORIZONTAL_ALIGNMENT_RIGHT, 120.0)
	y += 4.0
	var col_w := iw * 0.5
	var mi := 0
	for m in shown_mods:
		var mx := x + (mi % 2) * col_w
		var my := y + 12.0 + (mi / 2) * mod_row_h
		hud._txt(Vector2(mx, my), hud._fit(m.display_name, col_w - 6.0, 11), 11, hud._hit_flash(Hud.STATE_COLORS[m.state()], m.last_hit))
		mi += 1
	var pf := float(pdc_ok) / maxf(pdc_n, 1)
	var pc: Color = Hud.STATE_COLORS[0] if pf > 0.99 else (Hud.STATE_COLORS[1] if pf > 0.6 else (Hud.STATE_COLORS[2] if pf > 0.0 else Hud.STATE_COLORS[3]))
	hud._txt(Vector2(x + (mi % 2) * col_w, y + 12.0 + (mi / 2) * mod_row_h), "PDC mounts %d/%d" % [pdc_ok, pdc_n], 11, pc)


static func _crew_status_badge(c: CrewMember, pl: Ship, cs: Variant) -> String:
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
	if _c_oxygen(c) < 0.70:
		return "HYPOXIA"
	if _c_bleeding(c) > 0.05:
		return "BLEED"
	if _c_in_vacuum(c, pl, cs):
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


static func _format_task(c: CrewMember, _pl: Ship) -> String:
	if c.dead():
		return "—"
	if c.unconscious:
		return "Unconscious"
	var task := _c_task(c)
	var lbl := _c_task_label(c)
	if task != "" and task != "station":
		if lbl != "":
			if lbl.begins_with("To "):
				return "→ " + lbl.substr(3)
			if lbl.begins_with("→"):
				return lbl
			return "→ " + lbl
		match task:
			"transit":
				return "In Transit"
			"repair":
				return "→ Repairing"
			"brace_joint":
				return "→ Bracing Hull"
			"seal":
				return "→ Sealing Hull"
			"triage":
				return "→ Triage"
			"patch_suit":
				return "→ Suit Patch"
			"brace":
				return "→ Crash Couch"
	if c.role != c.base_role and Ship.STATIONS.has(c.role):
		return "→ " + str(STATION_SHORT.get(c.role, ShipDefs.ROLE_TITLE.get(c.role, c.role)))
	return str(STATION_SHORT.get(c.base_role, ShipDefs.ROLE_TITLE.get(c.base_role, c.base_role)))


static func _task_color(c: CrewMember, _pl: Ship) -> Color:
	if c.dead():
		return Color(Hud.DIM, 0.4)
	if c.unconscious:
		return Color(COL_BLACKOUT, 0.85)
	if _c_pinned(c):
		return COL_BLEED
	var task := _c_task(c)
	match task:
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


static func _draw_couch_icon(ci: CanvasItem, ctr: Vector2, buckled: bool, pinned: bool, brace_on: bool, g_load: float, pulse: float) -> void:
	if buckled:
		var col := COL_BRACE if brace_on else Color(COL_OK, 0.72)
		# Mini crash-couch harness bracket
		ci.draw_rect(Rect2(ctr - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), Color(col, 0.22))
		ci.draw_rect(Rect2(ctr - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), col, false, 1.0)
		ci.draw_line(ctr + Vector2(-2.0, -1.5), ctr + Vector2(2.0, 1.5), col, 1.1)
		ci.draw_line(ctr + Vector2(2.0, -1.5), ctr + Vector2(-2.0, 1.5), col, 1.1)
	else:
		var col := COL_BLEED if (pinned or g_load >= 3.0) else COL_WARN
		col = col.lerp(Color.WHITE, 0.35 * pulse) if (pinned or g_load >= 2.0) else col
		# Unbuckled diamond (floating/mag-booting on deck)
		var pts := PackedVector2Array([
			ctr + Vector2(0, -4.0), ctr + Vector2(4.0, 0),
			ctr + Vector2(0, 4.0), ctr + Vector2(-4.0, 0), ctr + Vector2(0, -4.0),
		])
		ci.draw_polyline(pts, col, 1.3)


static func _draw_suit_icon(ci: CanvasItem, ctr: Vector2, suit: float, oxy: float, in_vac: bool, pulse: float) -> void:
	if suit < 0.99 or oxy < 0.80:
		var col := COL_BLEED.lerp(COL_HYPOXIA, 0.45 * pulse)
		ci.draw_arc(ctr, 3.8, 0, TAU, 12, col, 1.4)
		ci.draw_line(ctr + Vector2(-3.2, -3.2), ctr + Vector2(3.2, 3.2), COL_BLEED, 1.4)
	elif in_vac:
		ci.draw_circle(ctr, 3.5, Color(COL_SUIT, 0.28))
		ci.draw_arc(ctr, 3.5, 0, TAU, 12, COL_SUIT, 1.2)
	else:
		ci.draw_arc(ctr, 3.0, 0, TAU, 10, Color(Hud.DIM, 0.35), 1.0)


static func _draw_corner_ticks(ci: CanvasItem, r: Rect2, col: Color) -> void:
	var s := 7.0
	ci.draw_line(r.position, r.position + Vector2(s, 0), col, 1.5)
	ci.draw_line(r.position, r.position + Vector2(0, s), col, 1.5)
	var br := r.end
	ci.draw_line(br, br - Vector2(s, 0), col, 1.5)
	ci.draw_line(br, br - Vector2(0, s), col, 1.5)


# --- Living X-Ray Internal Schematic ------------------------------------------

func draw_xray(hud: Hud, pl: Ship) -> void:
	var ci: CanvasItem = hud._ci
	var w := minf(760.0, maxf(460.0, hud.size.x - 736.0))
	var h := 272.0
	var r := Rect2((hud.size.x - w) * 0.5, hud.size.y - 384.0, w, h)
	hud._panel(r)
	_draw_corner_ticks(ci, r, Color(0.45, 0.78, 1.0, 0.7))

	var x := r.position.x + 12.0
	var y := r.position.y + 18.0
	hud._txt(Vector2(x, y), "X-RAY — %s  [Tab]" % pl.ship_name.to_upper(), 13, Hud.TEXT)

	# Compact tactical legend on top-right of X-Ray header
	var lx := r.end.x - 314.0
	ci.draw_circle(Vector2(lx, y - 4.0), 3.0, COL_OK)
	hud._txt(Vector2(lx + 6.0, y), "BUCKLED", 10, Hud.DIM)
	ci.draw_arc(Vector2(lx + 64.0, y - 4.0), 4.5, 0, TAU, 12, COL_WARN, 1.2)
	hud._txt(Vector2(lx + 72.0, y), "ON DECK", 10, Hud.DIM)
	ci.draw_line(Vector2(lx + 126.0, y - 4.0), Vector2(lx + 140.0, y - 4.0), COL_TRANSIT, 1.4)
	hud._txt(Vector2(lx + 144.0, y), "TRANSIT", 10, Hud.DIM)
	var vr := Rect2(lx + 196.0, y - 9.0, 12.0, 9.0)
	ci.draw_rect(vr, Color(COL_BLEED, 0.25))
	ci.draw_line(vr.position, vr.end, Color(COL_SUIT, 0.8), 1.0)
	hud._txt(Vector2(lx + 212.0, y), "VAC / BREACH", 10, Hud.DIM)

	var view_h := (h - 38.0) * 0.5
	var side_r := Rect2(r.position.x + 12.0, r.position.y + 26.0, w - 24.0, view_h)
	var top_r := Rect2(r.position.x + 12.0, r.position.y + 30.0 + view_h, w - 24.0, view_h)
	ci.draw_line(Vector2(r.position.x + 12.0, top_r.position.y - 2.0), Vector2(r.end.x - 12.0, top_r.position.y - 2.0), Color(Hud.PANEL_BORDER, 0.35), 1.0)
	_draw_xray_view(hud, pl, side_r, "side", true)
	_draw_xray_view(hud, pl, top_r, "top", false)


func _draw_xray_view(hud: Hud, s: Ship, r: Rect2, view: String, show_sec_labels: bool) -> void:
	var ci: CanvasItem = hud._ci
	var cs: Variant = _get_crew_sys(s)
	var now: float = hud._now()
	var pulse := 0.5 + 0.5 * sin(now * 6.5)

	hud._txt(r.position + Vector2(2.0, 11.0), "SIDE" if view == "side" else "TOP", 10, Color(Hud.DIM, 0.7))

	var L := s.length * 1.15
	var ax := 1 if view == "side" else 0
	var hmax := 1.0
	for b in s.hull_boxes:
		hmax = maxf(hmax, maxf(absf(b.position[ax]), absf(b.end[ax])))
	var sc := minf(r.size.x / L, r.size.y / (hmax * 2.35))
	var ctr := r.position + Vector2(r.size.x * 0.5, r.size.y * 0.52)
	var f := func(v: Vector3) -> Vector2:
		return ctr + Vector2(v.z * sc, -v[ax] * sc)

	var sp: PackedFloat32Array = cs.get("section_pressure") if (cs != null and "section_pressure" in cs) else PackedFloat32Array()
	var sb: PackedInt32Array = cs.get("section_breaches") if (cs != null and "section_breaches" in cs) else PackedInt32Array()

	# 1. Hull boxes shaded by per-section atmospheric pressure
	var sec_rects: Dictionary = {}   # si -> merged Rect2
	for bi in s.hull_boxes.size():
		var b: AABB = s.hull_boxes[bi]
		var a: Vector2 = f.call(b.position)
		var c: Vector2 = f.call(b.end)
		var rr := Rect2(Vector2(minf(a.x, c.x), minf(a.y, c.y)), (c - a).abs())
		var si: int = s._box_sec[bi] if bi < s._box_sec.size() else 0
		sec_rects[si] = rr if not sec_rects.has(si) else sec_rects[si].merge(rr)

		var pr := sp[si] if si >= 0 and si < sp.size() else 1.0
		var br := sb[si] if si >= 0 and si < sb.size() else 0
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

	# 2. Internal modules
	for m in s.modules:
		var a: Vector2 = f.call(m.aabb.position)
		var c: Vector2 = f.call(m.aabb.end)
		var rr := Rect2(Vector2(minf(a.x, c.x), minf(a.y, c.y)), (c - a).abs())
		rr = rr.grow_individual(0, 0, maxf(0.0, 2.0 - rr.size.x), maxf(0.0, 2.0 - rr.size.y))
		var col: Color = Hud.STATE_COLORS[m.state()]
		ci.draw_rect(rr, Color(col, 0.40))
		ci.draw_rect(rr, Color(col, 0.88), false, 1.0)
		var since: float = hud.battle.time - m.last_hit
		if since < 2.5:
			var hpulse := (1.0 - since / 2.5) * (0.6 + 0.4 * sin(since * 18.0))
			ci.draw_rect(rr.grow(2.0), Color(1, 1, 1, hpulse), false, 2.0)

	# 3. Weakened structural joints
	for j in s.structure.joints:
		if j.hp >= j.max_hp:
			continue
		var a: Vector2 = f.call(j.region.position)
		var c: Vector2 = f.call(j.region.end)
		var rr := Rect2(Vector2(minf(a.x, c.x), minf(a.y, c.y)), (c - a).abs())
		var fr := j.frac()
		var col: Color = Hud.STATE_COLORS[0 if fr > 0.75 else (1 if fr > 0.35 else 2)]
		ci.draw_rect(rr, Color(col, 0.85), false, 1.5)
		if hud.battle.time - j.last_hit < 2.5:
			ci.draw_rect(rr.grow(2.0), Color(1, 1, 1, 1.0 - (hud.battle.time - j.last_hit) / 2.5), false, 1.5)

	# 4. Section atmospheric labels (on SIDE view, only for breached/depressurized sections)
	var placed: Array[Rect2] = []
	if show_sec_labels:
		for si in sec_rects:
			var srect: Rect2 = sec_rects[si]
			var pr := sp[si] if si >= 0 and si < sp.size() else 1.0
			var br := sb[si] if si >= 0 and si < sb.size() else 0
			if pr >= 0.98 and br == 0:
				continue
			var sn := _short_section_name(_section_name(s, cs, si))
			var txt := "%s VAC" % sn if pr < 0.08 else ("%s %d%%" % [sn, int(round(pr * 100.0))])
			var lcol := COL_BLEED if br > 0 else (COL_SUIT if pr < 0.15 else COL_WARN)
			var tw := hud.font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			var lp := Vector2(clampf(srect.get_center().x - tw * 0.5, r.position.x + 28.0, r.end.x - tw - 4.0), maxf(r.position.y + 11.0, srect.position.y - 3.0))
			var lr := Rect2(lp - Vector2(2, 9), Vector2(tw + 4, 11))
			if hud._claim_rect(placed, lr):
				ci.draw_rect(lr, Color(0.02, 0.04, 0.07, 0.82))
				hud._txt(lp, txt, 9, lcol)

	# 5. Live crew transit vectors, status pulses, and decluttered role/task labels
	for c in s.crew:
		var p: Vector2 = f.call(c.pos)
		var dp: Vector2 = f.call(_c_dest_pos(c))
		var st := _crew_status_badge(c, s, cs)
		var col := _status_color(st)
		var buckled := _c_buckled(c)
		var pinned := _c_pinned(c)
		var bleed := _c_bleeding(c)
		var oxy := _c_oxygen(c)
		var suit := _c_suit(c)

		# Dotted movement vector from pos -> dest_pos
		if not c.dead() and p.distance_to(dp) > 3.5:
			var vcol := _task_color(c, s)
			_draw_dotted_vector(ci, p, dp, Color(vcol, 0.85), now)
			ci.draw_arc(dp, 3.0, 0, TAU, 10, Color(vcol, 0.75), 1.0)

		# Bleeding red pulse
		if not c.dead() and bleed > 0.05:
			var br := 5.5 + 3.5 * pulse
			ci.draw_arc(p, br, 0, TAU, 16, Color(COL_BLEED, 0.85 - 0.35 * pulse), 1.6)

		# Hypoxia / suit-breach cyan pulse
		if not c.dead() and (oxy < 0.75 or suit < 0.99):
			var hr := 6.0 + 3.0 * (1.0 - pulse)
			ci.draw_arc(p, hr, 0, TAU, 16, Color(COL_HYPOXIA, 0.85), 1.5)

		# Unbuckled ring indicator
		if not c.dead() and not buckled:
			var ucol := COL_BLEED if (pinned or s.g_load >= 3.0) else COL_WARN
			ci.draw_arc(p, 5.5, 0, TAU, 14, Color(ucol, 0.88), 1.3)

		# Crew marker
		if c.dead():
			ci.draw_line(p + Vector2(-3, -3), p + Vector2(3, 3), COL_KIA, 1.6)
			ci.draw_line(p + Vector2(3, -3), p + Vector2(-3, 3), COL_KIA, 1.6)
		else:
			ci.draw_circle(p, 3.2, col)
			ci.draw_arc(p, 3.2, 0, TAU, 12, Color(0.02, 0.04, 0.07, 0.9), 0.9)

		if hud.battle.time - c.last_hit < 2.5:
			ci.draw_arc(p, 6.5, 0, TAU, 12, Color(1, 1, 1, 1.0 - (hud.battle.time - c.last_hit) / 2.5), 1.5)

		# Tiny role / active-task label (prioritized on SIDE view; distressed/moving on both)
		var task := _c_task(c)
		var show_lbl := show_sec_labels or (not c.dead() and (task != "station" or st in ["BLEED", "HYPOXIA", "BLACKOUT", "CRIT"]))
		if show_lbl:
			var tag: String = ROLE_TAG.get(c.base_role, "CRW")
			var ltxt := tag
			var lcol := Color(Hud.TEXT, 0.72)
			if c.dead():
				ltxt = "%s KIA" % tag
				lcol = Color(COL_KIA, 0.8)
			elif st in ["BLEED", "HYPOXIA", "BLACKOUT", "CRIT"]:
				ltxt = "%s %s" % [tag, st]
				lcol = col
			elif task != "" and task != "station":
				ltxt = "%s %s" % [tag, _format_task(c, s)]
				lcol = _task_color(c, s)
			elif c.role != c.base_role and Ship.STATIONS.has(c.role):
				ltxt = "%s→%s" % [tag, ROLE_TAG.get(c.role, c.role.to_upper())]
				lcol = COL_TRANSIT
			ltxt = hud._fit(ltxt, 92.0, 9)
			var tw := hud.font.get_string_size(ltxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			for off in [Vector2(7, -5), Vector2(7, 10), Vector2(-tw - 7, -5), Vector2(-tw - 7, 10), Vector2(-tw * 0.5, -9), Vector2(-tw * 0.5, 14)]:
				var lp: Vector2 = p + off
				if lp.x < r.position.x + 2.0 or lp.x + tw > r.end.x - 2.0 or lp.y < r.position.y + 10.0 or lp.y > r.end.y - 2.0:
					continue
				var lr := Rect2(lp - Vector2(1, 8), Vector2(tw + 2, 10))
				if hud._claim_rect(placed, lr):
					ci.draw_rect(lr, Color(0.02, 0.04, 0.07, 0.65))
					hud._txt(lp, ltxt, 9, lcol)
					break


## Diagonal vacuum hatching clipped cleanly to `rect`.
static func _draw_hatch(ci: CanvasItem, rect: Rect2, col: Color, step: float) -> void:
	if rect.size.x < 3.0 or rect.size.y < 3.0:
		return
	var w := rect.size.x
	var h := rect.size.y
	var d := step * 0.5
	while d < w + h:
		var x0 := rect.position.x + maxf(0.0, d - h)
		var y0 := rect.position.y + minf(h, d)
		var x1 := rect.position.x + minf(w, d)
		var y1 := rect.position.y + maxf(0.0, d - w)
		ci.draw_line(Vector2(x0, y0), Vector2(x1, y1), col, 1.0)
		d += step


## Animated dotted movement vector from `a` to `b`.
static func _draw_dotted_vector(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, now: float) -> void:
	var seg := b - a
	var dist := seg.length()
	if dist < 2.0:
		return
	var dir := seg / dist
	var dash := 3.5
	var period := 7.0
	var offset := fmod(now * 18.0, period)
	var t := offset
	while t < dist:
		var t1 := minf(t + dash, dist)
		ci.draw_line(a + dir * t, a + dir * t1, col, 1.3)
		t += period
