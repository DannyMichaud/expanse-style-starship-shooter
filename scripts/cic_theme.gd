class_name CicTheme
extends RefCounted
## Unified Expanse CIC visual theme & immediate-mode drawing toolkit.
## Supports live faction switching between MCRN K-19 Tactical OS (burnt
## amber-orange, ochre-gold, angular 10px chamfers, obsidian-charcoal glass)
## and UNN SolCom Fleet OS (aerospace steel-blue, glacial cyan, sleek 4px
## double-bezel naval framing, deep naval slate glass).

static var _palettes: Dictionary = {}
static var _themes: Dictionary = {}

# Reusable scratch buffers for zero-allocation immediate-mode CanvasItem drawing.
static var _poly8 := PackedVector2Array()
static var _poly9 := PackedVector2Array()
static var _brackets := PackedVector2Array()
static var _clip_a := PackedVector2Array()
static var _clip_b := PackedVector2Array()
static var _sp3 := PackedVector2Array()
static var _sp4 := PackedVector2Array()
static var _sp5 := PackedVector2Array()
static var _sp6 := PackedVector2Array()


# --- Palettes ----------------------------------------------------------------

static func normalize_faction(faction: String) -> String:
	var u := faction.to_upper()
	if u in ["MCRN", "UNN", "LACONIA", "JOVIAN", "CHORUS"]:
		return u
	return "MCRN"


static func faction_of_class(class_id: String) -> String:
	var ids: Array = ShipDefs.all_ids()
	if ids.has(class_id):
		var def: Dictionary = ShipDefs.get_def(class_id)
		return normalize_faction(String(def.get("faction", "MCRN")))
	return "MCRN"


static func palette_for(faction: String) -> Dictionary:
	var key: String = normalize_faction(faction)
	if _palettes.has(key):
		return _palettes[key] as Dictionary
	var pal: Dictionary
	if key == "UNN":
		pal = {
			"faction": "UNN",
			"os_tag": "UNN // SOLCOM OS",
			"callsign": "UNN-SOLCOM",
			"os_ver": "SOLCOM 8.4 // FLEETNET",
			"bg": Color(0.022, 0.038, 0.064, 0.84),
			"bg_deep": Color(0.012, 0.022, 0.040, 0.94),
			"bg_elev": Color(0.048, 0.078, 0.122, 0.88),
			"accent": Color(0.302, 0.651, 1.0, 1.0),       # #4da6ff aerospace steel-blue
			"accent_hi": Color(0.478, 0.843, 1.0, 1.0),    # #7ad7ff glacial cyan
			"secondary": Color(0.92, 0.73, 0.24, 1.0),     # naval gold insignia trim
			"border": Color(0.34, 0.66, 0.96, 0.36),
			"corner": Color(0.48, 0.84, 1.0, 0.92),
			"text": Color(0.90, 0.95, 1.0, 1.0),
			"text_dim": Color(0.54, 0.66, 0.79, 1.0),
			"good": Color(0.34, 0.92, 0.64, 1.0),
			"warn": Color(1.0, 0.78, 0.24, 1.0),
			"danger": Color(1.0, 0.28, 0.24, 1.0),
			"cyan": Color(0.48, 0.88, 1.0, 1.0),
			"reticle": Color(0.55, 0.90, 1.0, 0.95),
			"chamfer": 4.0,
			"bezel_double": true,
		}
	elif key == "LACONIA":
		pal = {
			"faction": "LACONIA",
			"os_tag": "LACONIA // IMPERIAL CORE OS",
			"callsign": "LACONIA-IMPERIAL",
			"os_ver": "MAGNETAR 1.0 // PROTO-LINK",
			"bg": Color(0.028, 0.024, 0.056, 0.86),
			"bg_deep": Color(0.015, 0.012, 0.036, 0.95),
			"bg_elev": Color(0.062, 0.054, 0.118, 0.88),
			"accent": Color(0.54, 0.46, 1.0, 1.0),         # iridescent cobalt-violet
			"accent_hi": Color(0.76, 0.72, 1.0, 1.0),      # pearl-lavender highlight
			"secondary": Color(0.32, 0.78, 1.0, 1.0),      # protomolecule blue seam
			"border": Color(0.56, 0.50, 1.0, 0.38),
			"corner": Color(0.70, 0.64, 1.0, 0.94),
			"text": Color(0.93, 0.94, 0.99, 1.0),
			"text_dim": Color(0.60, 0.60, 0.76, 1.0),
			"good": Color(0.36, 0.92, 0.80, 1.0),
			"warn": Color(1.0, 0.78, 0.32, 1.0),
			"danger": Color(1.0, 0.30, 0.42, 1.0),
			"cyan": Color(0.44, 0.82, 1.0, 1.0),
			"reticle": Color(0.66, 0.62, 1.0, 0.96),
			"chamfer": 8.0,
			"bezel_double": true,
		}
	elif key == "JOVIAN":
		pal = {
			"faction": "JOVIAN",
			"os_tag": "JOVIAN // FOUNDRY GRID OS",
			"callsign": "JFS-FOUNDRY",
			"os_ver": "GAN-OS 4.2 // MASS-NET",
			"bg": Color(0.036, 0.038, 0.024, 0.86),
			"bg_deep": Color(0.020, 0.022, 0.014, 0.95),
			"bg_elev": Color(0.072, 0.074, 0.044, 0.88),
			"accent": Color(0.94, 0.74, 0.18, 1.0),        # industrial hazard gold
			"accent_hi": Color(1.0, 0.88, 0.44, 1.0),      # forged brass highlight
			"secondary": Color(0.78, 0.38, 0.14, 1.0),     # foundry rust-orange
			"border": Color(0.92, 0.72, 0.18, 0.36),
			"corner": Color(1.0, 0.82, 0.26, 0.94),
			"text": Color(0.95, 0.94, 0.86, 1.0),
			"text_dim": Color(0.64, 0.63, 0.50, 1.0),
			"good": Color(0.46, 0.92, 0.44, 1.0),
			"warn": Color(1.0, 0.68, 0.18, 1.0),
			"danger": Color(1.0, 0.26, 0.18, 1.0),
			"cyan": Color(0.56, 0.88, 0.66, 1.0),
			"reticle": Color(1.0, 0.82, 0.28, 0.95),
			"chamfer": 6.0,
			"bezel_double": false,
		}
	elif key == "CHORUS":
		pal = {
			"faction": "CHORUS",
			"os_tag": "CHORUS // AEON SWARM-LINK",
			"callsign": "CHORUS-AEON",
			"os_ver": "AEON 9.1 // VECTOR-MESH",
			"bg": Color(0.016, 0.042, 0.044, 0.85),
			"bg_deep": Color(0.008, 0.024, 0.026, 0.95),
			"bg_elev": Color(0.036, 0.088, 0.086, 0.88),
			"accent": Color(0.14, 0.86, 0.68, 1.0),        # luminous jade-emerald
			"accent_hi": Color(0.48, 0.98, 0.84, 1.0),     # phosphor mint-cyan
			"secondary": Color(0.88, 0.94, 0.90, 1.0),     # ceramic ivory trim
			"border": Color(0.16, 0.86, 0.68, 0.36),
			"corner": Color(0.36, 0.96, 0.80, 0.94),
			"text": Color(0.89, 0.97, 0.95, 1.0),
			"text_dim": Color(0.48, 0.68, 0.64, 1.0),
			"good": Color(0.28, 0.96, 0.64, 1.0),
			"warn": Color(1.0, 0.82, 0.28, 1.0),
			"danger": Color(1.0, 0.30, 0.30, 1.0),
			"cyan": Color(0.32, 0.95, 0.86, 1.0),
			"reticle": Color(0.34, 0.96, 0.78, 0.96),
			"chamfer": 12.0,
			"bezel_double": false,
		}
	else:
		pal = {
			"faction": "MCRN",
			"os_tag": "MCRN // K-19 TAC-OS",
			"callsign": "MCRN-CIC",
			"os_ver": "K-19.4 // BANISHER",
			"bg": Color(0.034, 0.026, 0.024, 0.84),
			"bg_deep": Color(0.018, 0.014, 0.013, 0.95),
			"bg_elev": Color(0.082, 0.058, 0.048, 0.88),
			"accent": Color(1.0, 0.420, 0.169, 1.0),       # #ff6b2b burnt amber-orange
			"accent_hi": Color(1.0, 0.722, 0.302, 1.0),    # #ffb84d ochre-gold telemetry
			"secondary": Color(0.86, 0.50, 0.22, 1.0),     # Martian copper trim
			"border": Color(1.0, 0.46, 0.22, 0.34),
			"corner": Color(1.0, 0.56, 0.24, 0.94),
			"text": Color(0.95, 0.91, 0.87, 1.0),
			"text_dim": Color(0.64, 0.56, 0.50, 1.0),
			"good": Color(0.38, 0.90, 0.54, 1.0),
			"warn": Color(1.0, 0.76, 0.22, 1.0),
			"danger": Color(1.0, 0.24, 0.19, 1.0),
			"cyan": Color(0.42, 0.86, 0.96, 1.0),
			"reticle": Color(1.0, 0.76, 0.30, 0.95),
			"chamfer": 10.0,
			"bezel_double": false,
		}
	_palettes[key] = pal
	return pal


# --- StyleBox & Godot UI Theme Builders --------------------------------------

static func _apply_chamfer(sb: StyleBoxFlat, pal: Dictionary, scale := 1.0) -> void:
	var ch: int = maxi(1, roundi(float(pal["chamfer"]) * scale))
	sb.corner_detail = 1
	if bool(pal.get("bezel_double", false)):
		sb.corner_radius_top_left = ch
		sb.corner_radius_top_right = ch
		sb.corner_radius_bottom_right = ch
		sb.corner_radius_bottom_left = ch
	else:
		var minor: int = maxi(1, roundi(float(ch) * 0.3))
		sb.corner_radius_top_left = ch
		sb.corner_radius_bottom_right = ch
		sb.corner_radius_top_right = minor
		sb.corner_radius_bottom_left = minor


static func make_panel_style(pal: Dictionary, elevated := false, accent_border := false, pad := 16) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var bg: Color = pal["bg_deep"] if elevated else pal["bg"]
	var accent: Color = pal["accent"]
	var border: Color = pal["border"]
	sb.bg_color = bg
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.72) if accent_border else border
	sb.set_border_width_all(1)
	if bool(pal.get("bezel_double", false)):
		sb.border_width_top = 2
	else:
		sb.border_width_left = 2 if accent_border else 1
		sb.border_width_top = 2 if accent_border else 1
	_apply_chamfer(sb, pal, 1.0)
	sb.set_content_margin_all(pad)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.48)
	sb.shadow_size = 10 if elevated else 6
	sb.shadow_offset = Vector2(0.0, 3.0)
	return sb


static func make_button_style(pal: Dictionary, state: String = "normal") -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var bg_elev: Color = pal["bg_elev"]
	var bg_deep: Color = pal["bg_deep"]
	var accent: Color = pal["accent"]
	var accent_hi: Color = pal["accent_hi"]
	var border: Color = pal["border"]
	_apply_chamfer(sb, pal, 0.6)
	sb.set_content_margin_all(9)
	sb.content_margin_left = 13.0
	sb.content_margin_right = 13.0
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	match state:
		"hover":
			sb.bg_color = bg_elev.lerp(accent, 0.20)
			sb.bg_color.a = 0.94
			sb.border_color = Color(accent.r, accent.g, accent.b, 0.88)
			sb.border_width_left = 4
			sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.22)
			sb.shadow_size = 6
		"pressed":
			sb.bg_color = bg_deep.lerp(accent, 0.30)
			sb.bg_color.a = 0.96
			sb.border_color = accent_hi
			sb.border_width_left = 4
			sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.28)
			sb.shadow_size = 5
		"disabled":
			sb.bg_color = Color(bg_deep.r, bg_deep.g, bg_deep.b, 0.55)
			sb.border_color = Color(border.r, border.g, border.b, 0.18)
			sb.border_width_left = 2
		"focus":
			sb.bg_color = Color(accent.r, accent.g, accent.b, 0.08)
			sb.border_color = Color(accent_hi.r, accent_hi.g, accent_hi.b, 0.82)
			sb.set_border_width_all(1)
			sb.border_width_left = 3
		_:
			sb.bg_color = bg_elev
			sb.border_color = Color(border.r, border.g, border.b, 0.55)
	return sb


static func make_accent_button_style(pal: Dictionary, state: String = "normal") -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var bg_deep: Color = pal["bg_deep"]
	var accent: Color = pal["accent"]
	var accent_hi: Color = pal["accent_hi"]
	_apply_chamfer(sb, pal, 0.75)
	sb.set_content_margin_all(10)
	sb.set_border_width_all(1)
	sb.border_width_left = 4
	match state:
		"hover":
			sb.bg_color = bg_deep.lerp(accent, 0.52)
			sb.bg_color.a = 0.98
			sb.border_color = accent_hi
			sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.36)
			sb.shadow_size = 10
		"pressed":
			sb.bg_color = bg_deep.lerp(accent, 0.65)
			sb.bg_color.a = 1.0
			sb.border_color = Color.WHITE
			sb.shadow_color = Color(accent_hi.r, accent_hi.g, accent_hi.b, 0.42)
			sb.shadow_size = 8
		_:
			sb.bg_color = bg_deep.lerp(accent, 0.34)
			sb.bg_color.a = 0.95
			sb.border_color = accent
			sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.22)
			sb.shadow_size = 7
	return sb


static func make_tutorial_button_style(pal: Dictionary, state: String = "normal") -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var bg_deep: Color = pal["bg_deep"]
	var cyan: Color = pal["cyan"]
	var hi: Color = cyan.lightened(0.25)
	_apply_chamfer(sb, pal, 0.70)
	sb.set_content_margin_all(9)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.set_border_width_all(1)
	sb.border_width_left = 4
	match state:
		"hover":
			sb.bg_color = bg_deep.lerp(cyan, 0.34)
			sb.bg_color.a = 0.98
			sb.border_color = hi
			sb.shadow_color = Color(cyan.r, cyan.g, cyan.b, 0.32)
			sb.shadow_size = 9
		"pressed":
			sb.bg_color = bg_deep.lerp(cyan, 0.46)
			sb.bg_color.a = 1.0
			sb.border_color = Color.WHITE
			sb.shadow_color = Color(hi.r, hi.g, hi.b, 0.38)
			sb.shadow_size = 7
		_:
			sb.bg_color = bg_deep.lerp(cyan, 0.18)
			sb.bg_color.a = 0.94
			sb.border_color = Color(cyan.r, cyan.g, cyan.b, 0.85)
			sb.shadow_color = Color(cyan.r, cyan.g, cyan.b, 0.18)
			sb.shadow_size = 6
	return sb


static func make_tag_style(pal: Dictionary, tint: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(tint.r * 0.22, tint.g * 0.22, tint.b * 0.22, 0.85)
	sb.border_color = Color(tint.r, tint.g, tint.b, 0.68)
	sb.set_border_width_all(1)
	sb.corner_detail = 1
	var ch: int = 2 if bool(pal.get("bezel_double", false)) else 4
	sb.corner_radius_top_left = ch
	sb.corner_radius_bottom_right = ch
	sb.content_margin_left = 6.0
	sb.content_margin_right = 6.0
	sb.content_margin_top = 1.0
	sb.content_margin_bottom = 1.0
	return sb


static func make_ui_theme(faction: String) -> Theme:
	var key: String = normalize_faction(faction)
	if _themes.has(key):
		return _themes[key] as Theme
	var pal: Dictionary = palette_for(key)
	var accent: Color = pal["accent"]
	var accent_hi: Color = pal["accent_hi"]
	var border: Color = pal["border"]
	var bg_deep: Color = pal["bg_deep"]
	var text_col: Color = pal["text"]
	var text_dim: Color = pal["text_dim"]

	var t := Theme.new()
	t.default_font_size = 15

	# PanelContainer
	t.set_stylebox("panel", "PanelContainer", make_panel_style(pal, false, false, 16))

	# Label & RichTextLabel
	t.set_color("font_color", "Label", text_col)
	t.set_color("default_color", "RichTextLabel", text_col)
	t.set_color("font_selected_color", "RichTextLabel", Color.WHITE)
	t.set_color("selection_color", "RichTextLabel", Color(accent.r, accent.g, accent.b, 0.35))

	# Button
	var b_norm: StyleBoxFlat = make_button_style(pal, "normal")
	var b_hov: StyleBoxFlat = make_button_style(pal, "hover")
	var b_prs: StyleBoxFlat = make_button_style(pal, "pressed")
	var b_dis: StyleBoxFlat = make_button_style(pal, "disabled")
	var b_foc: StyleBoxFlat = make_button_style(pal, "focus")
	for cls in ["Button", "CheckButton", "OptionButton"]:
		t.set_stylebox("normal", cls, b_norm)
		t.set_stylebox("hover", cls, b_hov)
		t.set_stylebox("pressed", cls, b_prs)
		t.set_stylebox("hover_pressed", cls, b_prs)
		t.set_stylebox("disabled", cls, b_dis)
		t.set_stylebox("focus", cls, b_foc)
		t.set_color("font_color", cls, text_col)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, accent_hi)
		t.set_color("font_hover_pressed_color", cls, accent_hi)
		t.set_color("font_disabled_color", cls, Color(text_dim.r, text_dim.g, text_dim.b, 0.55))
		t.set_color("font_focus_color", cls, Color.WHITE)

	# PopupMenu (for OptionButton dropdowns)
	var pop_panel: StyleBoxFlat = make_panel_style(pal, true, true, 6)
	var pop_hov := StyleBoxFlat.new()
	pop_hov.bg_color = Color(accent.r, accent.g, accent.b, 0.25)
	pop_hov.border_color = accent
	pop_hov.border_width_left = 3
	pop_hov.set_content_margin_all(5)
	t.set_stylebox("panel", "PopupMenu", pop_panel)
	t.set_stylebox("hover", "PopupMenu", pop_hov)
	t.set_color("font_color", "PopupMenu", text_col)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)

	# HSlider
	var sl_track := StyleBoxFlat.new()
	sl_track.bg_color = bg_deep
	sl_track.border_color = Color(border.r, border.g, border.b, 0.6)
	sl_track.set_border_width_all(1)
	sl_track.content_margin_top = 4.0
	sl_track.content_margin_bottom = 4.0
	var sl_fill := StyleBoxFlat.new()
	sl_fill.bg_color = Color(accent.r, accent.g, accent.b, 0.82)
	sl_fill.content_margin_top = 4.0
	sl_fill.content_margin_bottom = 4.0
	var sl_fill_hi := StyleBoxFlat.new()
	sl_fill_hi.bg_color = accent_hi
	sl_fill_hi.content_margin_top = 4.0
	sl_fill_hi.content_margin_bottom = 4.0
	t.set_stylebox("slider", "HSlider", sl_track)
	t.set_stylebox("grabber_area", "HSlider", sl_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", sl_fill_hi)

	# Sleek slim scrollbars
	var sc_bg := StyleBoxFlat.new()
	sc_bg.bg_color = Color(bg_deep.r, bg_deep.g, bg_deep.b, 0.55)
	sc_bg.content_margin_left = 3.0
	sc_bg.content_margin_right = 3.0
	var sc_grab := StyleBoxFlat.new()
	sc_grab.bg_color = Color(accent.r, accent.g, accent.b, 0.42)
	sc_grab.corner_detail = 1
	sc_grab.set_corner_radius_all(1)
	var sc_grab_hi := StyleBoxFlat.new()
	sc_grab_hi.bg_color = Color(accent_hi.r, accent_hi.g, accent_hi.b, 0.80)
	sc_grab_hi.corner_detail = 1
	sc_grab_hi.set_corner_radius_all(1)
	for sb_cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sb_cls, sc_bg)
		t.set_stylebox("grabber", sb_cls, sc_grab)
		t.set_stylebox("grabber_highlight", sb_cls, sc_grab_hi)
		t.set_stylebox("grabber_pressed", sb_cls, sc_grab_hi)

	_themes[key] = t
	return t


# --- Immediate-Mode CanvasItem Drawing Helpers -------------------------------

static func _fill_chamfer_poly(r: Rect2, ch_maj: float, ch_min: float) -> void:
	if _poly8.size() != 8:
		_poly8.resize(8)
	if _poly9.size() != 9:
		_poly9.resize(9)
	var x0: float = r.position.x
	var y0: float = r.position.y
	var x1: float = r.end.x
	var y1: float = r.end.y
	_poly8[0] = Vector2(x0 + ch_maj, y0)
	_poly8[1] = Vector2(x1 - ch_min, y0)
	_poly8[2] = Vector2(x1, y0 + ch_min)
	_poly8[3] = Vector2(x1, y1 - ch_maj)
	_poly8[4] = Vector2(x1 - ch_maj, y1)
	_poly8[5] = Vector2(x0 + ch_min, y1)
	_poly8[6] = Vector2(x0, y1 - ch_min)
	_poly8[7] = Vector2(x0, y0 + ch_maj)
	for i in 8:
		_poly9[i] = _poly8[i]
	_poly9[8] = _poly8[0]


static func _draw_corner_brackets(ci: CanvasItem, r: Rect2, ch_maj: float, ch_min: float, col: Color, arm: float, w := 1.6) -> void:
	var x0: float = r.position.x
	var y0: float = r.position.y
	var x1: float = r.end.x
	var y1: float = r.end.y
	var segs: int = 24
	if _brackets.size() != segs:
		_brackets.resize(segs)
	# Top-left chamfered bracket (3 segments: vertical -> chamfer -> horizontal)
	_brackets[0] = Vector2(x0, y0 + ch_maj + arm)
	_brackets[1] = Vector2(x0, y0 + ch_maj)
	_brackets[2] = Vector2(x0, y0 + ch_maj)
	_brackets[3] = Vector2(x0 + ch_maj, y0)
	_brackets[4] = Vector2(x0 + ch_maj, y0)
	_brackets[5] = Vector2(x0 + ch_maj + arm, y0)
	# Top-right bracket
	_brackets[6] = Vector2(x1 - ch_min - arm, y0)
	_brackets[7] = Vector2(x1 - ch_min, y0)
	_brackets[8] = Vector2(x1 - ch_min, y0)
	_brackets[9] = Vector2(x1, y0 + ch_min)
	_brackets[10] = Vector2(x1, y0 + ch_min)
	_brackets[11] = Vector2(x1, y0 + ch_min + arm)
	# Bottom-right chamfered bracket
	_brackets[12] = Vector2(x1, y1 - ch_maj - arm)
	_brackets[13] = Vector2(x1, y1 - ch_maj)
	_brackets[14] = Vector2(x1, y1 - ch_maj)
	_brackets[15] = Vector2(x1 - ch_maj, y1)
	_brackets[16] = Vector2(x1 - ch_maj, y1)
	_brackets[17] = Vector2(x1 - ch_maj - arm, y1)
	# Bottom-left bracket
	_brackets[18] = Vector2(x0 + ch_min + arm, y1)
	_brackets[19] = Vector2(x0 + ch_min, y1)
	_brackets[20] = Vector2(x0 + ch_min, y1)
	_brackets[21] = Vector2(x0, y1 - ch_min)
	_brackets[22] = Vector2(x0, y1 - ch_min)
	_brackets[23] = Vector2(x0, y1 - ch_min - arm)
	ci.draw_multiline(_brackets, col, w, true)


## Chamfered/cut-corner glass CIC panel with subtle top hairline, optional micro
## header strip + status LED dot + crisp tactical corner brackets.
static func draw_cic_panel(ci: CanvasItem, r: Rect2, pal: Dictionary, header := "", status_col := Color.TRANSPARENT) -> void:
	if r.size.x < 4.0 or r.size.y < 4.0:
		return
	var is_unn: bool = bool(pal.get("bezel_double", false))
	var max_ch: float = minf(r.size.x, r.size.y) * 0.25
	var ch_maj: float = clampf(float(pal.get("chamfer", 8.0)), 0.0, max_ch)
	var ch_min: float = ch_maj if is_unn else clampf(ch_maj * 0.32, 0.0, max_ch)

	var bg: Color = pal["bg"]
	var accent: Color = pal["accent"]
	var accent_hi: Color = pal["accent_hi"]
	var border: Color = pal["border"]
	var corner: Color = pal["corner"]

	_fill_chamfer_poly(r, ch_maj, ch_min)
	ci.draw_colored_polygon(_poly8, bg)

	# Subtle top specular accent wash inside panel
	var top_bar := Rect2(r.position.x + ch_maj, r.position.y + 1.0, maxf(0.0, r.size.x - ch_maj - ch_min), 2.0)
	if top_bar.size.x > 2.0:
		ci.draw_rect(top_bar, Color(accent.r, accent.g, accent.b, 0.26))

	# Optional micro header strip + status LED
	if header != "" or status_col.a > 0.01:
		var hh: float = minf(22.0, r.size.y * 0.45)
		var hx0: float = r.position.x + 2.0
		var hx1: float = r.end.x - 2.0
		var hy: float = r.position.y + hh
		ci.draw_rect(Rect2(r.position.x + ch_maj * 0.6, r.position.y + 1.0, maxf(0.0, r.size.x - ch_maj * 0.6 - ch_min * 0.6), hh - 1.0),
			Color(accent.r, accent.g, accent.b, 0.11))
		ci.draw_line(Vector2(hx0, hy), Vector2(hx1, hy), Color(border.r, border.g, border.b, 0.62), 1.0)
		var tx: float = r.position.x + maxf(ch_maj + 4.0, 9.0)
		if status_col.a > 0.01:
			var led_pos := Vector2(tx + 3.0, r.position.y + hh * 0.5 + 0.5)
			ci.draw_circle(led_pos, 4.8, Color(status_col.r, status_col.g, status_col.b, 0.28))
			ci.draw_circle(led_pos, 2.5, status_col)
			tx += 12.0
		if header != "":
			var font: Font = ThemeDB.fallback_font
			var fsize: int = 11
			var base_y: float = r.position.y + (hh + font.get_ascent(fsize) - font.get_descent(fsize)) * 0.5
			ci.draw_string(font, Vector2(tx, base_y), header.to_upper(), HORIZONTAL_ALIGNMENT_LEFT,
				maxf(0.0, r.end.x - tx - 24.0), fsize, accent_hi)
		# Micro telemetry hash ticks at right of header
		var rx: float = r.end.x - maxf(ch_min + 5.0, 9.0)
		for k in 3:
			var bx: float = rx - float(k) * 4.0
			if bx > tx + 24.0:
				ci.draw_line(Vector2(bx, r.position.y + 5.5), Vector2(bx - 1.5, r.position.y + hh - 4.5),
					Color(accent.r, accent.g, accent.b, 0.45 - float(k) * 0.11), 1.2)

	# Perimeter hairline
	ci.draw_polyline(_poly9, border, 1.0, true)

	# UNN double-bezel subtle inner hairline
	if is_unn and r.size.x > 24.0 and r.size.y > 24.0:
		var inner: Rect2 = r.grow(-3.0)
		var ich: float = maxf(1.0, ch_maj - 1.5)
		_fill_chamfer_poly(inner, ich, ich)
		ci.draw_polyline(_poly9, Color(border.r, border.g, border.b, 0.22), 1.0, true)

	# Crisp tactical corner brackets
	var arm: float = clampf(minf(r.size.x, r.size.y) * 0.16, 6.0, 14.0)
	_draw_corner_brackets(ci, r, ch_maj, ch_min, corner, arm, 1.6)


## Draws tactical corner brackets, double-bezel hairline, and optional header
## chrome ON TOP of an existing Godot PanelContainer (non-destructive overlay).
static func draw_cic_frame_overlay(ci: CanvasItem, r: Rect2, pal: Dictionary, header_left := "", header_right := "", status_col := Color.TRANSPARENT) -> void:
	if r.size.x < 12.0 or r.size.y < 12.0:
		return
	var is_unn: bool = bool(pal.get("bezel_double", false))
	var max_ch: float = minf(r.size.x, r.size.y) * 0.18
	var ch_maj: float = clampf(float(pal.get("chamfer", 8.0)), 0.0, max_ch)
	var ch_min: float = ch_maj if is_unn else clampf(ch_maj * 0.3, 0.0, max_ch)
	var accent: Color = pal["accent"]
	var accent_hi: Color = pal["accent_hi"]
	var border: Color = pal["border"]
	var corner: Color = pal["corner"]
	var text_dim: Color = pal["text_dim"]

	# Top subtle accent hairline bar
	ci.draw_line(Vector2(r.position.x + ch_maj + 2.0, r.position.y + 1.5),
		Vector2(r.end.x - ch_min - 2.0, r.position.y + 1.5),
		Color(accent.r, accent.g, accent.b, 0.36), 1.2)

	# Optional top micro-telemetry strip
	if header_left != "" or header_right != "":
		var font: Font = ThemeDB.fallback_font
		var fsize: int = 11
		var hh: float = 23.0
		ci.draw_rect(Rect2(r.position.x + ch_maj * 0.65, r.position.y + 1.0,
			maxf(0.0, r.size.x - ch_maj * 0.65 - ch_min * 0.65), hh - 1.0),
			Color(accent.r, accent.g, accent.b, 0.10))
		ci.draw_line(Vector2(r.position.x + 2.0, r.position.y + hh),
			Vector2(r.end.x - 2.0, r.position.y + hh),
			Color(border.r, border.g, border.b, 0.55), 1.0)
		var base_y: float = r.position.y + (hh + font.get_ascent(fsize) - font.get_descent(fsize)) * 0.5
		var tx: float = r.position.x + maxf(ch_maj + 6.0, 12.0)
		if status_col.a > 0.01:
			var lp := Vector2(tx + 3.0, r.position.y + hh * 0.5)
			ci.draw_circle(lp, 4.8, Color(status_col.r, status_col.g, status_col.b, 0.28))
			ci.draw_circle(lp, 2.5, status_col)
			tx += 12.0
		if header_left != "":
			ci.draw_string(font, Vector2(tx, base_y), header_left.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, accent_hi)
		if header_right != "":
			var rw: float = font.get_string_size(header_right.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
			ci.draw_string(font, Vector2(r.end.x - maxf(ch_min + 8.0, 12.0) - rw, base_y),
				header_right.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, text_dim)

	if is_unn and r.size.x > 30.0 and r.size.y > 30.0:
		var inner: Rect2 = r.grow(-4.0)
		var ich: float = maxf(1.0, ch_maj - 1.5)
		_fill_chamfer_poly(inner, ich, ich)
		ci.draw_polyline(_poly9, Color(border.r, border.g, border.b, 0.24), 1.0, true)

	var arm: float = clampf(minf(r.size.x, r.size.y) * 0.08, 9.0, 18.0)
	_draw_corner_brackets(ci, r, ch_maj, ch_min, corner, arm, 2.0)


## Crisp illuminated physical CIC keycap badge ([W], [V], [1-4]), returns rendered width.
static func draw_keycap(ci: CanvasItem, font: Font, pos: Vector2, key_text: String, active: bool, pal: Dictionary, fsize := 11) -> float:
	var label: String = key_text.to_upper()
	var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var h: float = float(fsize) + 9.0
	var w: float = maxf(tw + 14.0, h + 4.0)
	var r := Rect2(pos, Vector2(w, h))

	var accent: Color = pal["accent"]
	var accent_hi: Color = pal["accent_hi"]
	var bg_deep: Color = pal["bg_deep"]
	var border: Color = pal["border"]
	var text_col: Color = pal["text"]

	# Recessed physical switch base shadow
	ci.draw_rect(Rect2(pos.x, pos.y + 1.5, w, h), Color(0.0, 0.0, 0.0, 0.55))

	if active:
		var fill := Color(accent.r, accent.g, accent.b, 0.30)
		ci.draw_rect(r, fill)
		ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0),
			Color(accent_hi.r, accent_hi.g, accent_hi.b, 0.55), 1.0)
		ci.draw_rect(r, accent_hi, false, 1.2)
	else:
		ci.draw_rect(r, Color(bg_deep.r + 0.025, bg_deep.g + 0.028, bg_deep.b + 0.032, 0.92))
		ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0),
			Color(border.r, border.g, border.b, 0.32), 1.0)
		ci.draw_rect(r, Color(border.r, border.g, border.b, 0.72), false, 1.0)

	var tx: float = pos.x + (w - tw) * 0.5
	var ty: float = pos.y + (h + font.get_ascent(fsize) - font.get_descent(fsize)) * 0.5
	ci.draw_string(font, Vector2(tx, ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize,
		Color.WHITE if active else text_col)
	return w


## Diagonal Expanse military caution stripe trim for G-LOC & incoming torpedo alerts.
static func draw_hazard_banner(ci: CanvasItem, r: Rect2, col: Color, phase := 0.0) -> void:
	if r.size.x < 4.0 or r.size.y < 3.0:
		return
	var x0: float = r.position.x
	var y0: float = r.position.y
	var x1: float = r.end.x
	var y1: float = r.end.y
	var h: float = r.size.y

	# Darkened hazard backing
	ci.draw_rect(r, Color(col.r * 0.16, col.g * 0.16, col.b * 0.16, col.a * 0.78))

	# Clipped 45-degree diagonal caution stripes
	var period: float = maxf(14.0, h * 1.45)
	var stripe_w: float = period * 0.44
	var shift: float = fposmod(phase * period, period)
	var stripe_col := Color(col.r, col.g, col.b, col.a * 0.34)

	var sx: float = x0 - period + shift
	while sx < x1 + h:
		_draw_clipped_diag_stripe(ci, sx, sx + stripe_w, x0, x1, y0, y1, stripe_col)
		sx += period

	# Crisp military top/bottom border rails and solid end caps
	ci.draw_line(Vector2(x0, y0), Vector2(x1, y0), col, 1.5)
	ci.draw_line(Vector2(x0, y1), Vector2(x1, y1), col, 1.5)
	ci.draw_rect(Rect2(x0, y0, 3.0, h), col)
	ci.draw_rect(Rect2(x1 - 3.0, y0, 3.0, h), col)


static func _ensure_clip_scratch() -> void:
	if _clip_a.size() != 8:
		_clip_a.resize(8)
		_clip_b.resize(8)
		_sp3.resize(3)
		_sp4.resize(4)
		_sp5.resize(5)
		_sp6.resize(6)


static func _clip_poly_x(src: PackedVector2Array, src_n: int, dst: PackedVector2Array, bound: float, keep_greater: bool) -> int:
	if src_n <= 0:
		return 0
	var out_n: int = 0
	var prev: Vector2 = src[src_n - 1]
	var prev_in: bool = (prev.x >= bound) if keep_greater else (prev.x <= bound)
	for i in src_n:
		var cur: Vector2 = src[i]
		var cur_in: bool = (cur.x >= bound) if keep_greater else (cur.x <= bound)
		if cur_in != prev_in:
			var dx: float = cur.x - prev.x
			var t: float = (bound - prev.x) / dx if absf(dx) > 0.0001 else 0.0
			if out_n < 8:
				dst[out_n] = Vector2(bound, lerpf(prev.y, cur.y, t))
				out_n += 1
		if cur_in and out_n < 8:
			dst[out_n] = cur
			out_n += 1
		prev = cur
		prev_in = cur_in
	return out_n


static func _draw_clipped_diag_stripe(ci: CanvasItem, top_a: float, top_b: float, x_min: float, x_max: float, y_top: float, y_bot: float, col: Color) -> void:
	var h: float = y_bot - y_top
	var bot_a: float = top_a - h
	var bot_b: float = top_b - h
	if top_b <= x_min or bot_a >= x_max:
		return
	_ensure_clip_scratch()
	_clip_a[0] = Vector2(top_a, y_top)
	_clip_a[1] = Vector2(top_b, y_top)
	_clip_a[2] = Vector2(bot_b, y_bot)
	_clip_a[3] = Vector2(bot_a, y_bot)
	var n1: int = _clip_poly_x(_clip_a, 4, _clip_b, x_min, true)
	if n1 < 3:
		return
	var n2: int = _clip_poly_x(_clip_b, n1, _clip_a, x_max, false)
	if n2 < 3 or n2 > 6:
		return
	# Deduplicate near-coincident clipped vertices and skip degenerate slivers (< 0.5 px^2).
	var dedup_n: int = 0
	for i in n2:
		var p: Vector2 = _clip_a[i]
		if dedup_n == 0 or p.distance_squared_to(_clip_b[dedup_n - 1]) > 0.04:
			_clip_b[dedup_n] = p
			dedup_n += 1
	if dedup_n >= 2 and _clip_b[dedup_n - 1].distance_squared_to(_clip_b[0]) <= 0.04:
		dedup_n -= 1
	if dedup_n < 3 or dedup_n > 6:
		return
	var area2: float = 0.0
	for i in dedup_n:
		var a: Vector2 = _clip_b[i]
		var b: Vector2 = _clip_b[(i + 1) % dedup_n]
		area2 += a.x * b.y - b.x * a.y
	if absf(area2) < 1.0:
		return
	var poly: PackedVector2Array = _sp3 if dedup_n == 3 else (_sp4 if dedup_n == 4 else (_sp5 if dedup_n == 5 else _sp6))
	for i in dedup_n:
		poly[i] = _clip_b[i]
	ci.draw_colored_polygon(poly, col)


## Sleek military segmented bar with subtle top LED specular edge.
static func draw_segmented_bar(ci: CanvasItem, r: Rect2, frac: float, segs: int, col: Color, bg_col := Color(0.08, 0.11, 0.15, 0.7)) -> void:
	if r.size.x < 2.0 or r.size.y < 2.0:
		return
	var count: int = maxi(segs, 1)
	var clamped: float = clampf(frac, 0.0, 1.0)
	var gap: float = 2.0 if r.size.x / float(count) >= 6.0 else 1.0
	var sw: float = (r.size.x - gap * float(count - 1)) / float(count)
	if sw < 1.5:
		ci.draw_rect(r, bg_col)
		if clamped > 0.001:
			ci.draw_rect(Rect2(r.position, Vector2(r.size.x * clamped, r.size.y)), col)
		return
	var lit_f: float = clamped * float(count)
	var spec := Color(minf(col.r + 0.28, 1.0), minf(col.g + 0.28, 1.0), minf(col.b + 0.28, 1.0), col.a * 0.75)
	var empty_edge := Color(bg_col.r + 0.08, bg_col.g + 0.10, bg_col.b + 0.12, bg_col.a * 0.55)
	for i in count:
		var sx: float = r.position.x + float(i) * (sw + gap)
		var cell := Rect2(sx, r.position.y, sw, r.size.y)
		var fill: float = clampf(lit_f - float(i), 0.0, 1.0)
		if fill >= 0.99:
			ci.draw_rect(cell, col)
			if r.size.y >= 4.0:
				ci.draw_rect(Rect2(sx, r.position.y, sw, 1.5), spec)
		elif fill > 0.02:
			ci.draw_rect(cell, bg_col)
			var pw: float = maxf(1.5, sw * fill)
			ci.draw_rect(Rect2(sx, r.position.y, pw, r.size.y), col)
			if r.size.y >= 4.0:
				ci.draw_rect(Rect2(sx, r.position.y, pw, 1.5), spec)
		else:
			ci.draw_rect(cell, bg_col)
			if r.size.y >= 4.0:
				ci.draw_rect(Rect2(sx, r.position.y, sw, 1.0), empty_edge)


## Subtle optical telemetry tick grid for CIC viewports and modal backdrops.
static func draw_scanline_grid(ci: CanvasItem, r: Rect2, pal: Dictionary, alpha := 0.045) -> void:
	var accent: Color = pal["accent"]
	var col := Color(accent.r, accent.g, accent.b, alpha)
	var step: float = 48.0
	var x: float = r.position.x + step
	while x < r.end.x:
		ci.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), col, 1.0)
		x += step
	var y: float = r.position.y + step
	while y < r.end.y:
		ci.draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), col, 1.0)
		y += step
