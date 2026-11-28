class_name HudMp
extends RefCounted
## Multiplayer HUD overlay:
##   - Top fleet active/reserves bar (75v50 Fleet Battle) or Round/First-to-X scoreboard
##   - Live Ping/RTT indicator & [F4] Squadron Command prompt
##   - Interactive clickable [F4] Squadron Ship-Takeover Roster (claim any surviving AI ship!)
##   - Round-over banner & Tactical Map reserve spawn beacon markers

var show_squadrons: bool = false
var _hover_pos := Vector2(-9999.0, -9999.0)
var _take_btns: Array = []   # [Rect2, int ship_net_id]
var _panel_rect := Rect2()
var _close_rect := Rect2()


func set_hover_pos(p: Vector2) -> void:
	_hover_pos = p


func toggle_squadrons(hud: Hud) -> void:
	if not Net.is_multiplayer():
		return
	show_squadrons = not show_squadrons
	if show_squadrons:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif hud != null and hud.battle != null and not hud.battle.ended:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func handle_click(hud: Hud, mp: Vector2) -> bool:
	if not show_squadrons:
		return false
	if _close_rect.has_point(mp):
		toggle_squadrons(hud)
		return true
	for entry in _take_btns:
		var r: Rect2 = entry[0]
		if r.has_point(mp):
			var nid: int = int(entry[1])
			var sync: NetBattleSync = hud.battle.net_sync
			if sync != null:
				sync.handle_take_ship(Net.local_peer_id, nid)
			show_squadrons = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return true
	return _panel_rect.has_point(mp)


func draw_overlay(hud: Hud, ci: CanvasItem, pl: Ship) -> void:
	if not Net.is_multiplayer() or hud.battle == null or hud.battle.net_sync == null:
		return
	var sync: NetBattleSync = hud.battle.net_sync
	var pal: Dictionary = HudTactical.palette(pl)
	var cx: float = hud.size.x * 0.5

	# 1. Top Multiplayer Status Strip (Fleet 75v50 Reserves OR Skirmish First-to-X)
	var strip_w := 560.0
	var sr := Rect2(cx - strip_w * 0.5, 34.0, strip_w, 26.0)
	hud._occupy(sr)
	ci.draw_rect(sr, Color(pal.bg_deep, 0.86))
	ci.draw_rect(sr, Color(pal.border, 0.70), false, 1.0)

	var ping_txt := "HOST" if Net.is_server() else ("PING %d ms" % Net.ping_ms)
	var ping_col := Color(0.42, 0.94, 0.62) if (Net.is_server() or Net.ping_ms < 80) else (Color(1.0, 0.80, 0.28) if Net.ping_ms < 160 else Color(1.0, 0.34, 0.28))

	if sync.is_fleet_mode():
		var m_txt := "MCRN %d ACT · %d RES" % [sync.active_alive[0], sync.reserves_left[0]]
		var u_txt := "UNN %d ACT · %d RES" % [sync.active_alive[1], sync.reserves_left[1]]
		hud._txt_raw(Vector2(sr.position.x + 12.0, sr.position.y + 18.0), m_txt, 13, Color(1.0, 0.56, 0.32))
		hud._txt_raw(Vector2(sr.position.x + 195.0, sr.position.y + 18.0), u_txt, 13, Color(0.45, 0.80, 1.0))
		hud._txt(Vector2(sr.position.x + 372.0, sr.position.y + 18.0), "[F4] SHIPS", 12, pal.accent_hi)
		hud._txt_raw(Vector2(sr.position.x, sr.position.y + 18.0), ping_txt, 12, ping_col, HORIZONTAL_ALIGNMENT_RIGHT, strip_w - 12.0)
	else:
		var ft: int = int(Net.lobby_cfg.get("first_to", 3))
		var r_txt := "ROUND %d  ·  FIRST TO %d" % [Net.round_num, ft]
		var s_txt := "MCRN %d  —  %d UNN" % [Net.scores[0], Net.scores[1]]
		hud._txt_raw(Vector2(sr.position.x + 12.0, sr.position.y + 18.0), r_txt, 13, pal.accent_hi)
		hud._txt_raw(Vector2(sr.position.x + 215.0, sr.position.y + 18.0), s_txt, 14, Color.WHITE)
		hud._txt_raw(Vector2(sr.position.x, sr.position.y + 18.0), ping_txt, 12, ping_col, HORIZONTAL_ALIGNMENT_RIGHT, strip_w - 12.0)

	# 2. Round-Over Banner
	var rbanner := sync.round_banner_text()
	if not rbanner.is_empty():
		var bw := minf(760.0, hud.size.x - 80.0)
		var br := Rect2(cx - bw * 0.5, hud.size.y * 0.28, bw, 56.0)
		CicTheme.draw_cic_panel(ci, br, pal, "ROUND COMPLETE", pal.good)
		hud._txt_sh(Vector2(br.position.x + 12.0, br.position.y + 44.0), rbanner, 17, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, bw - 24.0)

	# 3. Interactive [F4] Squadron Ship-Takeover Roster
	_take_btns.clear()
	_panel_rect = Rect2()
	_close_rect = Rect2()
	if show_squadrons:
		_draw_squadron_roster(hud, ci, pl, pal)


func _draw_squadron_roster(hud: Hud, ci: CanvasItem, pl: Ship, pal: Dictionary) -> void:
	ci.draw_rect(Rect2(Vector2.ZERO, hud.size), Color(0.008, 0.014, 0.024, 0.65))
	var my_team: int = int(Net.local_player_info().get("team", pl.faction_id if pl != null else 0))
	var team_name := "MCRN" if my_team == 0 else "UNN"
	var w := clampf(hud.size.x - 160.0, 680.0, 920.0)
	var h := clampf(hud.size.y - 160.0, 460.0, 660.0)
	var r := Rect2((hud.size.x - w) * 0.5, (hud.size.y - h) * 0.5, w, h)
	_panel_rect = r
	hud._occupy(r)
	ci.draw_rect(r.grow(-2.0), Color(pal.bg_deep, 0.96))
	CicTheme.draw_cic_panel(ci, r, pal, "%s SQUADRON COMMAND ROSTER  ·  CLICK ANY AI SHIP TO TAKE COMMAND" % team_name, pal.cyan)

	_close_rect = Rect2(r.end.x - 110.0, r.position.y + 3.0, 84.0, 17.0)
	var chov := _close_rect.has_point(_hover_pos)
	ci.draw_rect(_close_rect, Color(pal.accent, 0.30 if chov else 0.14))
	ci.draw_rect(_close_rect, Color(pal.accent_hi, 0.85), false, 1.0)
	hud._txt(Vector2(_close_rect.position.x, _close_rect.position.y + 13.0), "[F4] CLOSE", 11, Color.WHITE if chov else pal.text, HORIZONTAL_ALIGNMENT_CENTER, _close_rect.size.x)

	# Collect surviving friendly ships sorted by squadron & net_id.
	var ships: Array[Ship] = []
	for s: Ship in hud.battle.ships:
		if s.faction_id == my_team and s.alive and not s.derelict:
			ships.append(s)
	ships.sort_custom(func(a: Ship, b: Ship):
		if a.squadron_idx != b.squadron_idx:
			return a.squadron_idx < b.squadron_idx
		return a.net_id < b.net_id)

	var x := r.position.x + 18.0
	var y := r.position.y + 44.0
	var row_h := 30.0
	var iw := w - 36.0
	var last_sq := -999
	for s in ships:
		if y + row_h > r.end.y - 16.0:
			break
		if s.squadron_idx != last_sq:
			last_sq = s.squadron_idx
			hud._txt(Vector2(x, y + 12.0), ">  %s" % (s.squadron_name if s.squadron_name != "" else "SQUADRON"), 13, pal.accent_hi)
			y += 22.0
			if y + row_h > r.end.y - 16.0:
				break
		var rr := Rect2(x, y, iw, row_h - 4.0)
		var is_mine := s.owner_peer_id == Net.local_peer_id
		ci.draw_rect(rr, Color(pal.accent, 0.16) if is_mine else Color(1.0, 1.0, 1.0, 0.035))
		ci.draw_rect(rr, Color(pal.accent_hi if is_mine else pal.border, 0.55), false, 1.0)

		hud._txt(Vector2(x + 10.0, y + 17.5), s.ship_name.to_upper(), 13, Color.WHITE if is_mine else pal.text)
		hud._txt(Vector2(x + 210.0, y + 17.5), s.def.class_name, 12, Hud.DIM)
		var hf := s.condition()
		var hcol: Color = Hud.STATE_COLORS[0] if hf > 0.6 else (Hud.STATE_COLORS[1] if hf > 0.3 else Hud.STATE_COLORS[3])
		CicTheme.draw_segmented_bar(ci, Rect2(x + 410.0, y + 8.0, 110.0, 10.0), hf, 10, hcol)
		hud._txt(Vector2(x + 528.0, y + 17.5), "%d%%" % int(round(hf * 100.0)), 12, hcol)

		var btn_r := Rect2(rr.end.x - 166.0, y + 2.0, 160.0, rr.size.y - 4.0)
		if is_mine:
			hud._txt(Vector2(btn_r.position.x, y + 17.5), "* YOUR COMMAND", 12, pal.good, HORIZONTAL_ALIGNMENT_CENTER, btn_r.size.x)
		elif s.owner_peer_id > 0:
			var pname := String(Net.players.get(s.owner_peer_id, {}).get("name", "PLAYER"))
			hud._txt(Vector2(btn_r.position.x, y + 17.5), "PILOT: %s" % pname.left(12), 12, pal.cyan, HORIZONTAL_ALIGNMENT_CENTER, btn_r.size.x)
		else:
			var hov := btn_r.has_point(_hover_pos)
			ci.draw_rect(btn_r, Color(pal.cyan, 0.38 if hov else 0.20))
			ci.draw_rect(btn_r, Color(pal.cyan.lightened(0.2) if hov else pal.cyan, 0.90), false, 1.1)
			hud._txt(Vector2(btn_r.position.x, y + 17.0), "> TAKE COMMAND", 12, Color.WHITE if hov else pal.cyan, HORIZONTAL_ALIGNMENT_CENTER, btn_r.size.x)
			_take_btns.append([btn_r, s.net_id])
		y += row_h


## Draws designated reserve spawn beacons on the Tactical Map in Fleet Battle mode.
func draw_tactical_beacons(hud: Hud, ci: CanvasItem, r: Rect2, ctr: Vector2, sc: float, inv: Basis, ctr_w: Vector3, pl_fac: int) -> void:
	if not Net.is_multiplayer() or hud.battle == null or hud.battle.net_sync == null:
		return
	var sync: NetBattleSync = hud.battle.net_sync
	if not sync.is_fleet_mode():
		return
	var inner := r.grow(-18.0)
	for fid in 2:
		if sync.reserves_left[fid] <= 0:
			continue
		var col := Hud.FRIEND if fid == pl_fac else Hud.ENEMY
		for b in MpConfig.RESERVE_BEACONS[fid]:
			var l := inv * ((b.pos as Vector3) - ctr_w)
			var p := Vector2(clampf(ctr.x + l.x * sc, inner.position.x, inner.end.x), clampf(ctr.y + l.z * sc, inner.position.y, inner.end.y))
			var pts := PackedVector2Array([p + Vector2(0, -7), p + Vector2(7, 0), p + Vector2(0, 7), p + Vector2(-7, 0), p + Vector2(0, -7)])
			ci.draw_polyline(pts, Color(col, 0.85), 1.4)
			hud._txt(Vector2(p.x + 10.0, p.y + 4.0), "%s (%d RES)" % [String(b.name), sync.reserves_left[fid]], 10, Color(col, 0.82))
