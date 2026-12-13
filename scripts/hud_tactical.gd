class_name HudTactical
extends RefCounted
## Expanse CIC tactical HUD visuals: faction CIC panel chrome (MCRN amber-orange
## vs UNN steel-blue), integrated railgun charge arcs & telephoto zoom optics,
## prograde/retrograde relative-velocity vectors, Newtonian flip-and-burn braking
## telemetry, and incoming torpedo threat chevrons with ETA countdown ticks.

const G := 9.81
const FAR_PROJ := 60000.0
const MAX_THREAT_DIST_SQ := 55000.0 * 55000.0
const THREAT_BUCKETS := 32
const INV_BUCKET_RAD := float(THREAT_BUCKETS) / TAU

# Reusable scratch buffers (zero per-frame allocations).
var _oct_pts := PackedVector2Array()
var _sub_pts := PackedVector2Array()
var _ticks_pts := PackedVector2Array()
var _zoom_corners := PackedVector2Array()
var _chev_pts := PackedVector2Array()
var _tri_pts := PackedVector2Array()
var _pip_pts := PackedVector2Array()
var _pip_poly := PackedVector2Array()
var _retro_chev := PackedVector2Array()
var _dash_pts := PackedVector2Array()
var _b_cnt := PackedInt32Array()
var _b_eta := PackedFloat32Array()
var _b_dir := PackedVector2Array()
var _b_off := PackedByteArray()
var _b_order: Array[Vector2] = []
# A name usually spans only one or two strips. Check those instead of
# testing every candidate against 200 ship marks on every frame.
const MAP_STRIP := 28.0
var _map_rows: Array[Array] = []
var _map_bounds: Rect2
var _flip_info: Dictionary = {
	"has_tgt": false,
	"vrel": Vector3.ZERO,
	"vspeed": 0.0,
	"dist": 0.0,
	"closing": 0.0,
	"brake_dist": 0.0,
	"brake_time": 0.0,
	"flip_warn": false,
	"flip_active": false,
}


func _init() -> void:
	_oct_pts.resize(16)
	_sub_pts.resize(5)
	_ticks_pts.resize(8)
	_zoom_corners.resize(16)
	_chev_pts.resize(3)
	_tri_pts.resize(3)
	_pip_pts.resize(4)
	_pip_poly.resize(5)
	_retro_chev.resize(3)
	_b_cnt.resize(THREAT_BUCKETS)
	_b_eta.resize(THREAT_BUCKETS)
	_b_dir.resize(THREAT_BUCKETS)
	_b_off.resize(THREAT_BUCKETS)


## Faction CIC accent palettes unified via CicTheme (MCRN K-19 vs UNN SolCom).
static func palette(pl: Ship) -> Dictionary:
	return CicTheme.palette_for(pl.faction if pl != null else "MCRN")


## Draws unified Expanse CicTheme panel (45° Martian K-19 chamfers vs UNN
## double-bezel naval framing, specular wash, corner brackets, optional header).
func draw_panel_chrome(ci: CanvasItem, r: Rect2, pl: Ship, header := "", status_col := Color.TRANSPARENT) -> void:
	CicTheme.draw_cic_panel(ci, r, palette(pl), header, status_col)


## Draws the Expanse CIC reticle, integrated railgun charge arcs, lead pip,
## prograde/retrograde vectors, flip-and-burn braking cues, and zoom optics.
func draw_crosshair(hud: Control, ci: CanvasItem, cam: Camera3D, pl: Ship) -> void:
	var battle: Node = hud.battle
	var ctl: PlayerController = battle.controller
	var fa := HudDock.get_flight_assist(ctl)
	var fc := HudDock.get_fire_control(ctl)
	var fc_st := HudDock.get_fc_status(fc)
	var pal := palette(pl)
	var sz: Vector2 = hud.size
	var scr := Rect2(Vector2.ZERO, sz)
	var ctr := sz * 0.5
	var now: float = hud._now()
	var aim := -ctl.aim_basis.z
	var ap: Variant = hud._proj(cam, cam.global_position + aim * FAR_PROJ)
	var rg: Railgun = _primary_railgun(pl)
	var ship_pos: Vector3 = hud._ipos(pl)

	# 1. Telephoto zoom optics framing when holding RMB.
	if ctl.zoom:
		_draw_zoom_optics(hud, ci, ctr, sz, pal)

	# 2. Aim reticle + integrated railgun charge arcs + tactile hit-marker.
	var aim_p := ctr
	if ap != null:
		aim_p = ap
		_draw_reticle(hud, ci, aim_p, pl, rg, pal, ctl, now)
		if hud.dock != null:
			hud.dock.draw_hit_marker(ci, aim_p, now)

	# 3. Ship nose boresight (keel line) & turret aim circles.
	var np: Variant = hud._proj(cam, ship_pos + pl.forward() * FAR_PROJ)
	var nose_p: Variant = null
	if np != null and scr.grow(80.0).has_point(np):
		nose_p = np
		var p: Vector2 = np
		var c := Color(0.55, 1.0, 0.72, 0.88)
		var nt := _ticks_pts
		nt[0] = p + Vector2(-11, 0); nt[1] = p + Vector2(-4, 0)
		nt[2] = p + Vector2(11, 0); nt[3] = p + Vector2(4, 0)
		nt[4] = p + Vector2(0, -11); nt[5] = p + Vector2(0, -4)
		nt[6] = p + Vector2(0, 11); nt[7] = p + Vector2(0, 4)
		ci.draw_multiline(nt, c, 1.5)
		ci.draw_circle(p, 1.6, c)
	for r in pl.railguns:
		if r.kind != "turret":
			continue
		var tp: Variant = hud._proj(cam, r.muzzle_world() + r.world_dir() * FAR_PROJ)
		if tp != null and scr.grow(40.0).has_point(tp):
			var rc := Color(0.5, 0.88, 1.0, 0.85) if r.ready_to_fire() else (Color(0.95, 0.35, 0.25, 0.65) if not r.module.functional() else Color(0.95, 0.68, 0.28, 0.72))
			ci.draw_arc(tp, 6.5, 0.0, TAU, 14, rc, 1.5)

	# 4. Railgun lead pip, TOF, range status & aim-assist lock cue.
	var tgt := pl.target
	var rail_dist := 0.0
	var rail_in_range := true
	var rail_tof := -1.0
	var tgt_sp: Variant = null
	if tgt != null and not tgt.is_out():
		tgt_sp = hud._proj(cam, hud._ipos(tgt))
		rail_dist = pl.position.distance_to(tgt.position)
	if rg != null and tgt != null and not tgt.is_out():
		var mp := rg.muzzle_world()
		var rp := tgt.aim_point() - mp
		rail_dist = rp.length()
		rail_in_range = bool(fc_st.get("rail_in_range", rail_dist <= rg.max_range))
		var lp := ctl.lead_point(rg)
		if fc_st.has("rail_tof") and float(fc_st.get("rail_tof", -1.0)) >= 0.0:
			rail_tof = float(fc_st.get("rail_tof", -1.0))
		else:
			rail_tof = Ballistics.intercept_time(rp, tgt.velocity - pl.velocity, tgt.accel, rg.muzzle_speed)
		if lp != Vector3.INF:
			var pp: Variant = hud._proj(cam, lp)
			if pp != null and scr.grow(200.0).has_point(pp):
				var p: Vector2 = pp
				var rail_mode: int = int(fc_st.get("rail_mode", FireControl.RailMode.ASSIST))
				var c := Color(1.0, 0.9, 0.3) if rail_in_range else Color(0.94, 0.66, 0.28, 0.78)
				var snapped := false
				if rail_mode == FireControl.RailMode.MANUAL:
					snapped = false
				elif rail_mode == FireControl.RailMode.AUTO_TRACK and rg.kind == "turret":
					snapped = rail_in_range and rg.ready_to_fire()
				else:
					snapped = rail_in_range and rg.ready_to_fire() and aim.angle_to((lp - mp).normalized()) < (0.05 if rg.kind == "turret" else Railgun.KEEL_GIMBAL)
				var rad := 9.5 if snapped else 8.0
				var pts := _pip_pts
				pts[0] = Vector2(p.x, p.y - rad)
				pts[1] = Vector2(p.x + rad, p.y)
				pts[2] = Vector2(p.x, p.y + rad)
				pts[3] = Vector2(p.x - rad, p.y)
				if rg.ready_to_fire() and rail_in_range and rail_mode != FireControl.RailMode.MANUAL:
					ci.draw_colored_polygon(pts, Color(c, 0.42 if snapped else 0.28))
				var poly := _pip_poly
				poly[0] = pts[0]; poly[1] = pts[1]; poly[2] = pts[2]; poly[3] = pts[3]; poly[4] = pts[0]
				ci.draw_polyline(poly, Color(1.0, 0.98, 0.65) if snapped else c, 1.8 if snapped else 1.5)
				if snapped:
					ci.draw_arc(p, 13.5, 0.0, TAU, 20, Color(0.55, 0.95, 1.0, 0.72), 1.3)
				if tgt_sp != null:
					ci.draw_line(p, tgt_sp, Color(c, 0.34 if rail_in_range else 0.22), 1.0)
				# Minimal TOF & range tag beside lead diamond (cleanly above reticle when close).
				var tag := ""
				var tag_col := Color(0.75, 0.98, 1.0, 0.92) if snapped else Color(1.0, 0.92, 0.50, 0.90)
				var mode_sfx := " MAN" if rail_mode == FireControl.RailMode.MANUAL else (" TRK" if rail_mode == FireControl.RailMode.AUTO_TRACK else "")
				if not rail_in_range:
					tag = "OUT RNG"
					tag_col = Color(0.96, 0.68, 0.28, 0.92)
				elif rail_tof > 0.0:
					tag = "%.1fs%s" % [rail_tof, mode_sfx]
				if not tag.is_empty():
					var tw := float(tag.length()) * 7.0 + 8.0
					var near_reticle := absf(p.x - aim_p.x) < 130.0 and absf(p.y - aim_p.y) < 46.0
					var tx := (aim_p.x - tw * 0.5) if near_reticle else (p.x + rad + 6.0)
					var ty_t := (aim_p.y - 38.0) if near_reticle else (p.y + 4.0)
					if not rail_in_range:
						var tr := Rect2(tx - 4.0, ty_t - 13.0, tw + 4.0, 17.0)
						ci.draw_rect(tr, Color(0.015, 0.024, 0.038, 0.72))
						ci.draw_rect(tr, Color(tag_col, 0.55), false, 1.0)
					hud._txt_sh_raw(Vector2(tx, ty_t), tag, 11, tag_col)

	# 4a. Subtle 3D world subsystem targeting pip when zoomed (RMB) or within 18 km.
	if tgt != null and not tgt.is_out() and (ctl.zoom or rail_dist < 18000.0):
		var sub_id := HudDock.get_target_subsystem(pl)
		if sub_id != "auto":
			var swp := Vector3.INF
			if fc != null and fc.has_method(&"target_intel"):
				var intel: Variant = fc.call(&"target_intel", pl, tgt)
				if intel is Dictionary:
					var wpv: Variant = (intel as Dictionary).get("subsys_world_pos", Vector3.INF)
					if wpv is Vector3:
						swp = wpv as Vector3
			if swp == Vector3.INF and pl.sensor_quality() > 0.35:
				var smod: ShipModule = tgt.subsystem_module(sub_id)
				if smod != null:
					swp = tgt.get_global_transform_interpolated() * smod.aabb.get_center()
			if swp != Vector3.INF:
				var sp_sub: Variant = hud._proj(cam, swp)
				if sp_sub != null and scr.grow(40.0).has_point(sp_sub):
					var sp: Vector2 = sp_sub
					var pulse := 0.72 + 0.28 * sin(now * 9.0)
					var scol := Color(pal.accent_hi, 0.92 * pulse)
					var sr := 5.5 + 1.0 * pulse
					_sub_pts[0] = Vector2(sp.x, sp.y - sr)
					_sub_pts[1] = Vector2(sp.x + sr, sp.y)
					_sub_pts[2] = Vector2(sp.x, sp.y + sr)
					_sub_pts[3] = Vector2(sp.x - sr, sp.y)
					_sub_pts[4] = _sub_pts[0]
					ci.draw_polyline(_sub_pts, scol, 1.4, true)
					ci.draw_circle(sp, 1.6, scol)
					var sshort: String = str(HudDock.SUBSYS_SHORT.get(sub_id, sub_id.to_upper()))
					hud._txt_sh(Vector2(sp.x + sr + 4.0, sp.y + 3.5), sshort, 9, scol)

	# 4b. Manual PDC lead diamond (in MANUAL mode or holding Z manual strafe).
	if (pl.pdc_mode == Ship.PdcMode.MANUAL or pl.pdc_manual_override) and pl == battle.player and not battle.player_autopilot:
		var pdc_lp := ctl.pdc_lead_point()
		if pdc_lp != Vector3.INF:
			var pp: Variant = hud._proj(cam, pdc_lp)
			if pp != null and scr.grow(200.0).has_point(pp):
				var p: Vector2 = pp
				var snapped := pl.pdc_manual_snap
				var c := Color(0.32, 0.96, 1.0)
				var rad := 7.5 if snapped else 6.0
				var pts := _pip_pts
				pts[0] = Vector2(p.x, p.y - rad)
				pts[1] = Vector2(p.x + rad, p.y)
				pts[2] = Vector2(p.x, p.y + rad)
				pts[3] = Vector2(p.x - rad, p.y)
				if snapped:
					ci.draw_colored_polygon(pts, Color(c, 0.32))
				var poly := _pip_poly
				poly[0] = pts[0]; poly[1] = pts[1]; poly[2] = pts[2]; poly[3] = pts[3]; poly[4] = pts[0]
				ci.draw_polyline(poly, Color(0.75, 1.0, 1.0) if snapped else c, 1.7 if snapped else 1.3)
				if snapped:
					ci.draw_arc(p, 11.0, 0.0, TAU, 18, Color(c, 0.72), 1.2)
				var tag := "PDC TORP" if (pl.pdc_manual_torp != null and pl.pdc_manual_torp.alive) else "PDC"
				hud._txt_sh(p + Vector2(10.0, 4.0), tag, 10, c)

	# 5. Prograde / retrograde velocity vectors + flip-and-burn guidance.
	var flip_info := _compute_flip_info(pl, ctl)
	_draw_velocity_vectors(hud, ci, cam, pl, ship_pos, nose_p, aim_p, tgt_sp, flip_info, pal, now)

	# 6. High-contrast reticle wings + stacked action cues beneath reticle.
	if ap != null and scr.grow(-40.0).has_point(aim_p):
		_draw_reticle_wings(hud, ci, aim_p, pl, rg, ctl, flip_info, pal, now, rail_in_range)
		_draw_reticle_sub_pills(hud, ci, aim_p, pl, rg, ctl, fa, fc_st, flip_info, pal, rail_in_range, rail_dist)


## Draws incoming torpedo threat chevrons around the crosshair ring and screen
## edge, plus urgency ETA ticks on the closest incoming torpedoes.
func draw_torpedo_threats(hud: Control, ci: CanvasItem, cam: Camera3D, pl: Ship) -> void:
	var battle: Node = hud.battle
	if battle.observer or pl == null or not pl.alive or pl.derelict or pl.incoming <= 0:
		return
	var sz: Vector2 = hud.size
	var sx := sz.x
	var sy := sz.y
	var ctr := sz * 0.5
	var now: float = hud._now()
	var ctl: PlayerController = battle.controller
	var ring_r := 80.0 if ctl.zoom else 64.0
	var cam_inv := cam.global_transform.affine_inverse()
	var cam_pos := cam.global_position
	var cam_fwd := -cam.global_basis.z
	var pl_pos: Vector3 = hud._ipos(pl)
	var pl_vel := pl.velocity
	var pl_fac := pl.faction_id

	# O(N) angular bucketing (32 sectors = 11.25 deg each) with zero allocations.
	_b_cnt.fill(0)
	_b_off.fill(0)
	var any_threat := false
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive or tp.faction_id == pl_fac or tp.target != pl:
			continue
		var rel_raw := tp.position - pl_pos
		var d2_raw := rel_raw.length_squared()
		if d2_raw > MAX_THREAT_DIST_SQ or d2_raw < 1.0:
			continue
		var tp_pos: Vector3 = hud._ipos(tp)
		var rel := tp_pos - pl_pos
		var d2 := rel.length_squared()
		if d2 > MAX_THREAT_DIST_SQ or d2 < 1.0:
			continue
		var d := sqrt(d2)
		var rv := tp.velocity - pl_vel
		var closing := -rv.dot(rel) / d
		var eta := d / maxf(closing, 20.0)
		var local := cam_inv * tp_pos
		var dir2 := Vector2(local.x, -local.y)
		var dl2 := dir2.length_squared()
		if dl2 < 1e-6:
			dir2 = Vector2.UP
		else:
			dir2 /= sqrt(dl2)
		var offscreen := true
		if cam_fwd.dot(tp_pos - cam_pos) > 0.0:
			var p := cam.unproject_position(tp_pos)
			if p.x >= 18.0 and p.x <= sx - 18.0 and p.y >= 18.0 and p.y <= sy - 18.0:
				offscreen = false
				if tp.lost_lock <= 0.0 and eta < 7.0:
					var urg := clampf(1.0 - (eta - 1.5) / 5.5, 0.0, 1.0)
					var pulse := 0.5 + 0.5 * sin(now * 6.5)
					var rc := Color(1.0, lerpf(0.45, 0.16, urg), 0.16, 0.35 + 0.40 * pulse)
					ci.draw_arc(p, 10.5 + 2.5 * pulse, 0.0, TAU, 16, rc, 1.3)
		var bi := int(floor((atan2(dir2.y, dir2.x) + PI) * INV_BUCKET_RAD)) & (THREAT_BUCKETS - 1)
		var c_prev := _b_cnt[bi]
		if c_prev == 0:
			_b_cnt[bi] = 1
			_b_eta[bi] = eta
			_b_dir[bi] = dir2
			_b_off[bi] = 1 if offscreen else 0
			any_threat = true
		else:
			_b_cnt[bi] = c_prev + 1
			if eta < _b_eta[bi]:
				_b_eta[bi] = eta
				_b_dir[bi] = dir2
			if offscreen:
				_b_off[bi] = 1

	if not any_threat:
		return
	_b_order.clear()
	for bi in THREAT_BUCKETS:
		if _b_cnt[bi] > 0:
			_b_order.append(Vector2(_b_eta[bi], bi))
	_b_order.sort()

	var edge_r := minf(sx, sy) * 0.44
	var edge_rx := minf(sx * 0.45, edge_r * 1.45)
	var edge_ry := minf(sy * 0.44, edge_r)
	var chev := _chev_pts
	var tri := _tri_pts
	var n_show := mini(_b_order.size(), 4)
	var off_shown := 0
	var first_ring := Rect2()
	var first_edge := Rect2()
	for i in n_show:
		var bi := int(_b_order[i].y)
		var dir2 := _b_dir[bi]
		var eta := _b_eta[bi]
		var cnt := _b_cnt[bi]
		var offscreen := _b_off[bi] != 0
		var urg := clampf(1.0 - (eta - 2.0) / 14.0, 0.0, 1.0)
		var pulse := 0.76 + 0.24 * sin(now * (7.0 if eta < 6.0 else 4.0))
		var col := Color(1.0, lerpf(0.72, 0.20, urg), lerpf(0.24, 0.14, urg), (0.86 if eta < 12.0 else 0.58) * (pulse if eta < 8.0 else 1.0))

		# 1. Crosshair threat-ring chevron + subtle countdown arc.
		var perp := Vector2(-dir2.y, dir2.x)
		var base := ctr + dir2 * ring_r
		var tip := base + dir2 * (9.5 + 3.0 * urg)
		chev[0] = base - perp * 5.5
		chev[1] = tip
		chev[2] = base + perp * 5.5
		ci.draw_polyline(chev, Color(0, 0, 0, col.a * 0.50), 3.2)
		ci.draw_polyline(chev, col, 2.0 if eta < 8.0 else 1.6)
		var ang := atan2(dir2.y, dir2.x)
		var span := 0.16 * clampf(1.0 - eta / 30.0, 0.2, 1.0)
		ci.draw_arc(ctr, ring_r - 4.0, ang - span, ang + span, 8, Color(col, col.a * 0.75), 2.2)

		if eta < 18.0 and i < 2:
			var tag := ("x%d %.0fs" % [cnt, eta]) if (cnt > 1 and eta >= 10.0) else (("x%d %.1fs" % [cnt, eta]) if cnt > 1 else ("%.1fs" % eta))
			var lp := ctr + dir2 * (ring_r + 20.0) + Vector2(-18.0, 4.0)
			var ring_box: Rect2 = hud._text_rect(lp, tag, 10)
			if i == 0:
				first_ring = ring_box
			else:
				lp += countdown_offset(ring_box, first_ring, dir2)
			hud._txt_sh(lp, tag, 10, col)

		# 2. Screen-edge chevron for off-screen incoming salvos (max 3, minimal label only when imminent).
		if offscreen and off_shown < 3:
			off_shown += 1
			var ep := Vector2(
				clampf(ctr.x + dir2.x * edge_rx, 38.0, sx - 38.0),
				clampf(ctr.y + dir2.y * edge_ry, 44.0, sy - 44.0))
			tri[0] = ep + dir2 * 10.0
			tri[1] = ep - dir2 * 3.0 + perp * 6.0
			tri[2] = ep - dir2 * 3.0 - perp * 6.0
			ci.draw_colored_polygon(tri, Color(col, col.a * 0.80))
			if off_shown <= 2 and eta < 12.0:
				var etag := ("x%d %.0fs" % [cnt, eta]) if cnt > 1 else ("%.0fs" % eta)
				var ep_lbl := Vector2(
					clampf(ep.x - dir2.x * 22.0 - 16.0, 20.0, sx - 72.0),
					clampf(ep.y - dir2.y * 22.0 + 4.0, 26.0, sy - 18.0))
				var edge_box: Rect2 = hud._text_rect(ep_lbl, etag, 10)
				if off_shown == 1:
					first_edge = edge_box
				else:
					ep_lbl += countdown_offset(edge_box, first_edge, -dir2)
				hud._txt_sh(ep_lbl, etag, 10, col)


# Keep the earlier ETA anchored. Slide only the other label away from
# its arrow, outward on the ring and inward at the edge of the screen.
func countdown_offset(box: Rect2, first: Rect2, away: Vector2) -> Vector2:
	var margin := first.grow(3.0)
	if not margin.intersects(box):
		return Vector2.ZERO
	# Along the transverse axis preserve the labels' existing order.
	if absf(away.x) < absf(away.y):
		away.x = box.get_center().x - first.get_center().x
	else:
		away.y = box.get_center().y - first.get_center().y
	var dx := margin.position.x - box.end.x if away.x < 0.0 else margin.end.x - box.position.x
	var dy := margin.position.y - box.end.y if away.y < 0.0 else margin.end.y - box.position.y
	return Vector2(dx, 0) if absf(dx) < absf(dy) else Vector2(0, dy)


# --- Internals -----------------------------------------------------------------

func _primary_railgun(pl: Ship) -> Railgun:
	var best: Railgun = null
	for r in pl.railguns:
		if best == null:
			best = r
		elif r.module.functional() and not best.module.functional():
			best = r
		elif r.module.functional() == best.module.functional() and r.charge > best.charge:
			best = r
	return best


func _draw_reticle(_hud: Control, ci: CanvasItem, p: Vector2, pl: Ship, rg: Railgun, pal: Dictionary, ctl: PlayerController, now: float) -> void:
	# Subtle dynamic reticle breathing with g-load; tightens on RMB zoom.
	var g_exp := clampf(pl.g_load / maxf(pl.def.max_g, 1.0), 0.0, 1.0) * (1.2 if ctl.zoom else 4.0)
	var r_in := (12.0 if ctl.zoom else 15.5) + g_exp
	var rc: Color = pal.reticle
	var is_unn: bool = bool(pal.get("bezel_double", false))

	if is_unn:
		# UNN SolCom: precision circular glacial steel-blue double mil-ring reticle.
		var arc_col := Color(rc, 0.62)
		for k in 4:
			var a0 := k * PI * 0.5 + 0.22
			var a1 := (k + 1) * PI * 0.5 - 0.22
			ci.draw_arc(p, r_in, a0, a1, 10, arc_col, 1.3)
		# Outer fine naval bearing ring + 45° mil-ticks.
		var r_mil := r_in + 3.2
		ci.draw_arc(p, r_mil, 0.0, TAU, 36, Color(pal.accent, 0.26), 1.0)
		var d0 := (r_mil - 1.5) * 0.70710678
		var d1 := (r_mil + 2.5) * 0.70710678
		var mt := _ticks_pts
		mt[0] = Vector2(p.x - d0, p.y - d0); mt[1] = Vector2(p.x - d1, p.y - d1)
		mt[2] = Vector2(p.x + d0, p.y - d0); mt[3] = Vector2(p.x + d1, p.y - d1)
		mt[4] = Vector2(p.x - d0, p.y + d0); mt[5] = Vector2(p.x - d1, p.y + d1)
		mt[6] = Vector2(p.x + d0, p.y + d0); mt[7] = Vector2(p.x + d1, p.y + d1)
		ci.draw_multiline(mt, Color(pal.accent_hi, 0.55), 1.1)
	else:
		# MCRN K-19: angular octagonal ochre-amber segmented tactical brackets.
		var o := r_in
		var c := r_in * 0.44
		var oct := _oct_pts
		# 4 crisp chamfered 45° quadrant brackets leaving open cardinal sightlines.
		oct[0] = Vector2(p.x - o, p.y - c); oct[1] = Vector2(p.x - c, p.y - o)
		oct[2] = Vector2(p.x - c, p.y - o); oct[3] = Vector2(p.x - c * 0.45, p.y - o)
		oct[4] = Vector2(p.x + c * 0.45, p.y - o); oct[5] = Vector2(p.x + c, p.y - o)
		oct[6] = Vector2(p.x + c, p.y - o); oct[7] = Vector2(p.x + o, p.y - c)
		oct[8] = Vector2(p.x + o, p.y + c); oct[9] = Vector2(p.x + c, p.y + o)
		oct[10] = Vector2(p.x + c, p.y + o); oct[11] = Vector2(p.x + c * 0.45, p.y + o)
		oct[12] = Vector2(p.x - c * 0.45, p.y + o); oct[13] = Vector2(p.x - c, p.y + o)
		oct[14] = Vector2(p.x - c, p.y + o); oct[15] = Vector2(p.x - o, p.y + c)
		ci.draw_multiline(oct, Color(rc, 0.76), 1.5, true)

	# Crisp cardinal hairlines.
	var g0 := 4.5 if ctl.zoom else 6.0
	var g1 := r_in + (5.5 if ctl.zoom else 3.5)
	var ticks := _ticks_pts
	ticks[0] = Vector2(p.x - g1, p.y); ticks[1] = Vector2(p.x - g0, p.y)
	ticks[2] = Vector2(p.x + g0, p.y); ticks[3] = Vector2(p.x + g1, p.y)
	ticks[4] = Vector2(p.x, p.y - g1); ticks[5] = Vector2(p.x, p.y - g0)
	ticks[6] = Vector2(p.x, p.y + g0); ticks[7] = Vector2(p.x, p.y + g1)
	ci.draw_multiline(ticks, rc, 1.35)

	# Integrated Railgun Charge Arc around reticle.
	if rg != null:
		var arc_r := r_in + 6.5
		# Dark backing track + quadrant ticks.
		ci.draw_arc(p, arc_r, 0.0, TAU, 40, Color(0.04, 0.06, 0.09, 0.55), 3.6)
		var q_col := Color(pal.accent, 0.45)
		var q0 := arc_r - 2.5
		var q1 := arc_r + 2.5
		ticks[0] = Vector2(p.x, p.y - q0); ticks[1] = Vector2(p.x, p.y - q1)
		ticks[2] = Vector2(p.x + q0, p.y); ticks[3] = Vector2(p.x + q1, p.y)
		ticks[4] = Vector2(p.x, p.y + q0); ticks[5] = Vector2(p.x, p.y + q1)
		ticks[6] = Vector2(p.x - q0, p.y); ticks[7] = Vector2(p.x - q1, p.y)
		ci.draw_multiline(ticks, q_col, 1.0)
		var ch := clampf(rg.charge, 0.0, 1.0)
		var cc := Color(0.55, 0.92, 1.0, 0.95)
		if not rg.module.functional():
			cc = Color(0.9, 0.2, 0.18, 0.65)
		elif rg.slew_locked():
			cc = Color(1.0, 0.45, 0.2, 0.8)
		elif ch < 0.70:
			cc = Color(0.92, 0.62, 0.24, 0.85)
		elif ch < 1.0:
			var pulse := 0.75 + 0.25 * sin(now * 14.0)
			cc = Color(1.0, 0.86, 0.32, 0.92 * pulse)
		elif not rg.aim_clear():
			cc = Color(0.95, 0.65, 0.25, 0.7)
		if ch > 0.01:
			var pts := maxi(8, int(44.0 * ch))
			ci.draw_arc(p, arc_r, -PI * 0.5, -PI * 0.5 + TAU * ch, pts, cc, 2.6)
			if ch >= 0.70 and ch < 1.0:
				# Bright charging tip spark on the arc.
				var tip_a := -PI * 0.5 + TAU * ch
				ci.draw_circle(p + Vector2(cos(tip_a), sin(tip_a)) * arc_r, 2.3, Color(1.0, 0.96, 0.75, 0.95))

		# Multi-railgun secondary charge arcs on outer ring (Donnager / Truman / Scirocco).
		if pl.railguns.size() > 1:
			var n := pl.railguns.size()
			var out_r := arc_r + 5.5
			var seg_span := (TAU / float(n)) - 0.16
			for i in n:
				var r_i: Railgun = pl.railguns[i]
				var a0 := -PI * 0.5 + float(i) * (TAU / float(n)) + 0.08
				ci.draw_arc(p, out_r, a0, a0 + seg_span, 12, Color(0.05, 0.08, 0.12, 0.4), 1.8)
				if r_i.charge > 0.02:
					var sc := Color(0.55, 0.92, 1.0, 0.85) if r_i.ready_to_fire() else (Color(0.85, 0.2, 0.18, 0.5) if not r_i.module.functional() else Color(0.95, 0.72, 0.28, 0.75))
					ci.draw_arc(p, out_r, a0, a0 + seg_span * clampf(r_i.charge, 0.0, 1.0), 12, sc, 1.8)


func _draw_zoom_optics(hud: Control, ci: CanvasItem, ctr: Vector2, sz: Vector2, pal: Dictionary) -> void:
	var hw := minf(sz.x * 0.18, 240.0)
	var hh := minf(sz.y * 0.17, 145.0)
	var col := Color(pal.accent, 0.52)
	var dim := Color(pal.accent, 0.24)
	var tk := 22.0
	var c := _zoom_corners
	c[0] = ctr + Vector2(-hw, -hh); c[1] = ctr + Vector2(-hw + tk, -hh)
	c[2] = ctr + Vector2(-hw, -hh); c[3] = ctr + Vector2(-hw, -hh + tk)
	c[4] = ctr + Vector2(hw, -hh); c[5] = ctr + Vector2(hw - tk, -hh)
	c[6] = ctr + Vector2(hw, -hh); c[7] = ctr + Vector2(hw, -hh + tk)
	c[8] = ctr + Vector2(-hw, hh); c[9] = ctr + Vector2(-hw + tk, hh)
	c[10] = ctr + Vector2(-hw, hh); c[11] = ctr + Vector2(-hw, hh - tk)
	c[12] = ctr + Vector2(hw, hh); c[13] = ctr + Vector2(hw - tk, hh)
	c[14] = ctr + Vector2(hw, hh); c[15] = ctr + Vector2(hw, hh - tk)
	ci.draw_multiline(c, col, 1.4)
	# Subtle stadia mil-ticks left/right of optics frame.
	for sx: float in [-1.0, 1.0]:
		ci.draw_line(ctr + Vector2(sx * 44.0, 0.0), ctr + Vector2(sx * (hw - 12.0), 0.0), dim, 1.0)
		for k in [65.0, 105.0, 145.0, 185.0]:
			if k < hw - 14.0:
				ci.draw_line(ctr + Vector2(sx * k, -4.0), ctr + Vector2(sx * k, 4.0), dim, 1.0)
	hud._txt_sh(ctr + Vector2(-hw + 4.0, -hh - 6.0), "OPTIC 5.0x  GYRO STAB", 10, Color(pal.accent, 0.8))


func _compute_flip_info(pl: Ship, ctl: PlayerController) -> Dictionary:
	var tgt := pl.target
	var has_tgt := tgt != null and not tgt.is_out()
	var ref_vel := tgt.velocity if has_tgt else Vector3.ZERO
	var vrel := pl.velocity - ref_vel
	var vspeed := vrel.length()
	var dist := 0.0
	var closing := 0.0
	var brake_dist := 0.0
	var brake_time := 0.0
	var flip_warn := false
	var flip_active: bool = Input.is_action_pressed("flip_burn") and pl == pl.battle.player and not pl.battle.player_autopilot
	if has_tgt:
		var rel := tgt.position - pl.position
		dist = rel.length()
		if dist > 1.0:
			closing = -((tgt.velocity - pl.velocity).dot(rel) / dist)
		var a_brake := minf(ctl.throttle_g * G, pl.max_accel_now())
		if a_brake < 0.5:
			a_brake = pl.max_accel_now()
		if closing > 25.0 and a_brake > 0.5:
			var angle_to_retro := pl.forward().angle_to(-vrel / vspeed) if vspeed > 1.0 else PI
			var t_flip := Pilot.flip_time(pl, maxf(angle_to_retro, 0.35))
			brake_dist = closing * t_flip + (closing * closing) / (2.0 * a_brake)
			brake_time = t_flip + closing / a_brake
			flip_warn = closing > 120.0 and dist > 600.0 and brake_dist >= dist * 0.68
	_flip_info["has_tgt"] = has_tgt
	_flip_info["vrel"] = vrel
	_flip_info["vspeed"] = vspeed
	_flip_info["dist"] = dist
	_flip_info["closing"] = closing
	_flip_info["brake_dist"] = brake_dist
	_flip_info["brake_time"] = brake_time
	_flip_info["flip_warn"] = flip_warn
	_flip_info["flip_active"] = flip_active
	return _flip_info


func _draw_velocity_vectors(hud: Control, ci: CanvasItem, cam: Camera3D, _pl: Ship, ship_pos: Vector3,
		nose_p: Variant, aim_p: Vector2, tgt_sp: Variant, info: Dictionary, _pal: Dictionary, now: float) -> void:
	var vspeed: float = info.vspeed
	if vspeed < 2.0:
		return
	var vdir: Vector3 = (info.vrel as Vector3) / vspeed
	var sz: Vector2 = hud.size
	var scr := Rect2(Vector2.ZERO, sz).grow(-14.0)
	var pro_col := Color(0.66, 1.0, 0.52, 0.90)
	var retro_col := Color(0.66, 1.0, 0.52, 0.88)
	if info.flip_active:
		retro_col = Color(0.42, 0.92, 1.0, 0.96)
	elif info.flip_warn:
		var pulse := 0.7 + 0.3 * sin(now * 10.0)
		retro_col = Color(1.0, 0.68, 0.22, 0.95 * pulse)

	# Prograde marker (+vrel); dodge label away from reticle and locked TARGET header.
	var pro_w := ship_pos + vdir * FAR_PROJ
	var pro: Variant = hud._proj(cam, pro_w)
	if pro != null and scr.has_point(pro):
		var p: Vector2 = pro
		var near_ret := absf(p.x - aim_p.x) < 75.0 and absf(p.y - aim_p.y) < 55.0
		var near_tgt_hdr := false
		if tgt_sp != null:
			var tp: Vector2 = tgt_sp
			var hdr_y := minf(tp.y - 24.0, sz.y * 0.5 - 62.0) if (absf(tp.x - sz.x * 0.5) < 160.0 and absf(tp.y - sz.y * 0.5) < 90.0) else (tp.y - 24.0)
			near_tgt_hdr = absf(p.x - tp.x) < 115.0 and absf(p.y - hdr_y) < 42.0
		var p_alpha := 0.52 if (near_ret or near_tgt_hdr) else 0.90
		var pc := Color(pro_col.r, pro_col.g, pro_col.b, p_alpha)
		ci.draw_arc(p, 7.5, 0.0, TAU, 18, pc, 1.5)
		ci.draw_circle(p, 1.6, pc)
		ci.draw_line(p + Vector2(0, -7.5), p + Vector2(0, -14.0), pc, 1.5)
		ci.draw_line(p + Vector2(7.5, 0), p + Vector2(14.5, 0), pc, 1.5)
		ci.draw_line(p + Vector2(-7.5, 0), p + Vector2(-14.5, 0), pc, 1.5)
		var caption := "PRO %d" % int(vspeed)
		var text_pos := p + Vector2(-18.0, 20.0)
		if near_ret:
			# The vector can coincide with the sight. Keep the marker at
			# its measured position and park only the readout above the ring.
			text_pos = aim_p + Vector2(-30.0, -34.0)
			hud._txt_sh_raw(text_pos, caption, 11, Color(pro_col, 0.92), HORIZONTAL_ALIGNMENT_CENTER, 60.0)
		else:
			if near_tgt_hdr:
				text_pos = p + (Vector2(16.0, 4.0) if p.x >= aim_p.x else Vector2(-62.0, 4.0))
			hud._txt_sh_raw(text_pos, caption, 11, Color(pro_col, p_alpha * 0.92))

	# Retrograde marker (-vrel) — critical for Expanse flip-and-burn.
	var retro_w := ship_pos - vdir * FAR_PROJ
	var retro: Variant = hud._proj(cam, retro_w)
	if retro != null and scr.has_point(retro):
		var p: Vector2 = retro
		ci.draw_arc(p, 7.5, 0.0, TAU, 18, retro_col, 1.6)
		ci.draw_line(p + Vector2(-5.2, -5.2), p + Vector2(5.2, 5.2), retro_col, 1.5)
		ci.draw_line(p + Vector2(-5.2, 5.2), p + Vector2(5.2, -5.2), retro_col, 1.5)
		ci.draw_line(p + Vector2(0, -7.5), p + Vector2(0, -13.0), retro_col, 1.4)
		ci.draw_line(p + Vector2(7.5, 0), p + Vector2(13.0, 0), retro_col, 1.4)
		ci.draw_line(p + Vector2(-7.5, 0), p + Vector2(-13.0, 0), retro_col, 1.4)
		var rtag := "FLIP BURN" if (info.flip_warn or info.flip_active) else "RETRO"
		hud._txt_sh(p + Vector2(-22.0, 20.0), rtag, 10, retro_col)
		# Dashed nose-to-retrograde steering line during flip-and-burn cue/maneuver.
		if nose_p != null and (info.flip_active or info.flip_warn):
			_draw_dashed_line(ci, nose_p, p, Color(retro_col, 0.45), 1.2, 8.0, 6.0)
	elif info.has_tgt and (info.closing > 90.0 or info.flip_active):
		# Off-screen retrograde cue so the pilot knows which way to whip the nose.
		var local := cam.global_transform.affine_inverse() * retro_w
		var dir2 := Vector2(local.x, -local.y)
		if dir2.length_squared() > 1e-6:
			dir2 = dir2.normalized()
			var ctr := sz * 0.5
			var ep := ctr + Vector2(dir2.x * minf(sz.x * 0.41, 460.0), dir2.y * minf(sz.y * 0.39, 320.0))
			var perp := Vector2(-dir2.y, dir2.x)
			_retro_chev[0] = ep - perp * 5.0
			_retro_chev[1] = ep + dir2 * 10.0
			_retro_chev[2] = ep + perp * 5.0
			ci.draw_polyline(_retro_chev, retro_col, 1.8)
			hud._txt_sh(ep - dir2 * 20.0 + Vector2(-18.0, 4.0), "RETRO", 10, retro_col)


func _draw_reticle_wings(hud: Control, ci: CanvasItem, p: Vector2, pl: Ship, rg: Railgun,
		_ctl: PlayerController, info: Dictionary, pal: Dictionary, now: float, rail_in_range := true) -> void:
	var spread := 46.0 if pl.railguns.size() > 1 else 38.0
	var lx := p.x - spread
	var rx := p.x + spread
	var ty := p.y + 4.0
	var acc_col := Color(pal.accent, 0.72)

	# Left wing: lightweight G-load readout (only when burning) + notable railgun alerts.
	var show_g := pl.g_load >= 0.05
	var rg_txt := ""
	var rg_col := Color(0.55, 0.94, 1.0, 0.94)
	if rg != null:
		if not rg.module.functional():
			rg_txt = "RG OUT"
			rg_col = Color(0.98, 0.32, 0.26, 0.96)
		elif rg.slew_locked():
			rg_txt = "THRUST LK"
			rg_col = Color(1.0, 0.50, 0.24, 0.96)
		elif rg.charge >= 1.0 and not rg.aim_clear():
			rg_txt = "MASKED"
			rg_col = Color(1.0, 0.62, 0.26, 0.96)
		elif rg.charge >= 1.0 and info.has_tgt and not rail_in_range:
			rg_txt = "OUT RNG"
			rg_col = Color(0.96, 0.68, 0.28, 0.92)
		elif rg.charge >= 1.0:
			rg_txt = "RDY"
			rg_col = Color(0.55, 0.94, 1.0, 0.88)

	if show_g or not rg_txt.is_empty():
		var lw := 74.0
		var y_top := ty - (8.0 if (show_g and not rg_txt.is_empty()) else 4.0)
		var bar_h := 22.0 if (show_g and not rg_txt.is_empty()) else 12.0
		ci.draw_line(Vector2(lx, y_top - 4.0), Vector2(lx, y_top - 4.0 + bar_h), acc_col, 1.6)
		if show_g:
			var g_col := Color(0.55, 0.94, 0.62, 0.95) if pl.g_load <= 5.0 else (Color(1.0, 0.80, 0.30, 0.96) if pl.g_load <= 9.0 else Color(1.0, 0.34, 0.28, 0.98))
			hud._txt_sh_raw(Vector2(lx - lw - 6.0, y_top + 4.0), "%.1f g" % pl.g_load, 12, g_col, HORIZONTAL_ALIGNMENT_RIGHT, lw)
			if not rg_txt.is_empty():
				hud._txt_sh(Vector2(lx - lw - 6.0, y_top + 17.5), rg_txt, 10, rg_col, HORIZONTAL_ALIGNMENT_RIGHT, lw)
		else:
			hud._txt_sh(Vector2(lx - lw - 6.0, y_top + 6.0), rg_txt, 11, rg_col, HORIZONTAL_ALIGNMENT_RIGHT, lw)

	# Right wing: clean closing speed + FLIP [S] prompt ONLY when braking is needed or active.
	if info.has_tgt:
		var cls: float = info.closing
		var cls_col := Color(pal.accent_hi, 0.92)
		if info.flip_warn:
			cls_col = Color(1.0, 0.68, 0.22, 0.98)
		elif cls < -20.0:
			cls_col = Color(0.72, 0.82, 0.90, 0.82)
		var line1 := "%+d m/s" % int(cls)
		var line2 := ""
		var l2_col := Color(0.82, 0.90, 0.96, 0.92)
		if info.flip_active:
			line2 = "BRAKING"
			l2_col = Color(0.45, 0.96, 1.0, 0.96)
		elif info.flip_warn:
			var pulse := 0.78 + 0.22 * sin(now * 5.5)
			line2 = "FLIP [S]"
			l2_col = Color(1.0, 0.66, 0.22, pulse)
		var y_top := ty - (8.0 if line2 != "" else 4.0)
		var bar_h := 22.0 if line2 != "" else 12.0
		ci.draw_line(Vector2(rx, y_top - 4.0), Vector2(rx, y_top - 4.0 + bar_h), acc_col, 1.6)
		hud._txt_sh_raw(Vector2(rx + 7.0, y_top + (4.0 if line2 != "" else 6.0)), line1, 12, cls_col)
		if line2 != "":
			hud._txt_sh(Vector2(rx + 7.0, y_top + 17.5), line2, 10, l2_col)


## Stacked high-contrast action pills beneath reticle: Free Look, Match-V status,
## Railgun Fire-Block / Arming cue, and Manual PDC clear-arc cue.
func _draw_reticle_sub_pills(hud: Control, ci: CanvasItem, p: Vector2, pl: Ship, rg: Railgun,
		ctl: PlayerController, fa: Object, fc_st: Dictionary, info: Dictionary,
		pal: Dictionary, rail_in_range: bool, rail_dist: float) -> void:
	var battle: Node = hud.battle
	if pl != battle.player or battle.player_autopilot:
		return
	var sub_y := p.y + 38.0

	# 0. Free-Look active pill when holding C.
	if ctl.free_look:
		_draw_sub_pill(hud, ci, p.x, sub_y, "FREE LOOK · [C]", pal.accent_hi, false)
		sub_y += 23.0

	# 1. Match-Velocity Status Pill when holding S or FlightAssist match active.
	var match_st: String = str(fa.get(&"match_state")) if fa != null else "IDLE"
	var match_dv := float(fa.get(&"match_dv")) if fa != null else float(info.vspeed)
	var match_eta := float(fa.get(&"match_eta")) if fa != null else float(info.brake_time)
	if fa == null and info.flip_active:
		if match_dv < 2.0:
			match_st = "MATCHED"
		elif match_dv < 20.0:
			match_st = "RCS NULL"
		elif pl.drive_g > 0.05:
			match_st = "BRAKING"
		else:
			match_st = "FLIPPING"
	if match_st != "IDLE" and match_st != "":
		var m_txt := ""
		var m_col := Color(0.42, 0.94, 1.0, 0.98)
		match match_st:
			"FLIPPING":
				m_txt = "FLIPPING TO RETRO · %d m/s" % int(match_dv)
				m_col = Color(1.0, 0.76, 0.28, 0.98)
			"BRAKING":
				m_txt = "BRAKING %.1fs · %d m/s" % [maxf(match_eta, 0.0), int(match_dv)]
				m_col = Color(0.42, 0.95, 1.0, 0.98)
			"RCS NULL":
				m_txt = "RCS NULLING · %d m/s" % int(match_dv)
				m_col = Color(0.42, 0.92, 0.85, 0.98)
			"MATCHED":
				m_txt = "VELOCITY MATCHED"
				m_col = Color(0.38, 0.95, 0.56, 0.98)
			_:
				m_txt = match_st
		_draw_sub_pill(hud, ci, p.x, sub_y, m_txt, m_col, true)
		sub_y += 23.0

	# 2. Railgun Fire-Block / Arming Cue when player holds LMB (or FireControl armed).
	var mouse_ok := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or ctl.test_mode
	var armed := bool(fc_st.get("rail_armed", false)) or (Input.is_action_pressed("fire_railgun") and mouse_ok)
	if armed and rg != null:
		var cue_txt := ""
		var cue_col := Color(1.0, 0.82, 0.30, 0.98)
		var is_dyn := true
		if fc_st.has("rail_status"):
			var rs: String = str(fc_st.get("rail_status", ""))
			var ru := rs.to_upper()
			if ru != "READY" and ru != "LOCKED" and not ru.is_empty():
				if ru.begins_with("ARMED"):
					var deg: float = float(fc_st.get("rail_align_deg", -1.0))
					cue_txt = ("ARMED · SLEWING %.1f°" % deg) if deg > 0.05 else rs
					cue_col = Color(1.0, 0.88, 0.34, 0.98)
				elif ru.begins_with("THRUST"):
					cue_txt = "THRUST LOCK · CUT DRIVE"
					cue_col = Color(1.0, 0.42, 0.24, 0.98)
					is_dyn = false
				elif ru.begins_with("HULL") or ru.begins_with("MASKED"):
					cue_txt = "HULL MASKED"
					cue_col = Color(1.0, 0.58, 0.24, 0.98)
					is_dyn = false
				elif ru.begins_with("OUT OF"):
					var dk: float = float(fc_st.get("rail_dist_km", rail_dist * 0.001))
					var mk: float = float(fc_st.get("rail_max_km", rg.max_range * 0.001))
					cue_txt = "OUT OF RANGE (%.1f / %.0f km)" % [dk, mk]
					cue_col = Color(0.96, 0.68, 0.28, 0.98)
				elif ru.begins_with("CREW"):
					cue_txt = "WEAPONS · BRIDGE CREW DOWN"
					cue_col = Color(1.0, 0.28, 0.22, 0.98)
					is_dyn = false
				elif ru.begins_with("OFFLINE"):
					cue_txt = "RAILGUN OFFLINE"
					cue_col = Color(1.0, 0.28, 0.22, 0.98)
					is_dyn = false
				else:
					cue_txt = rs
					cue_col = Color(0.98, 0.78, 0.32, 0.96)
		else:
			if not rg.module.functional():
				cue_txt = "RAILGUN OFFLINE"
				cue_col = Color(1.0, 0.28, 0.22, 0.98)
				is_dyn = false
			elif rg.slew_locked():
				cue_txt = "THRUST LOCK · CUT DRIVE"
				cue_col = Color(1.0, 0.42, 0.24, 0.98)
				is_dyn = false
			elif rg.charge < 1.0:
				cue_txt = "CHARGING %d%%" % int(rg.charge * 100.0)
				cue_col = Color(0.98, 0.78, 0.32, 0.96)
			elif not rg.aim_clear():
				cue_txt = "HULL MASKED"
				cue_col = Color(1.0, 0.58, 0.24, 0.98)
				is_dyn = false
			elif info.has_tgt and not rail_in_range:
				cue_txt = "OUT OF RANGE (%.1f / %.0f km)" % [rail_dist * 0.001, rg.max_range * 0.001]
				cue_col = Color(0.96, 0.68, 0.28, 0.98)
			else:
				var want := ctl.aim_assist(rg)
				var err := rg.aim_error(want)
				var tol := 0.004 if rg.kind == "turret" else 0.002
				if err >= tol:
					cue_txt = "ARMED · SLEWING %.1f°" % rad_to_deg(err)
					cue_col = Color(1.0, 0.88, 0.34, 0.98)
		if not cue_txt.is_empty():
			_draw_sub_pill(hud, ci, p.x, sub_y, cue_txt, cue_col, is_dyn)
			sub_y += 23.0

	# 3. Manual PDC arc indicator pill (explicit MANUAL mode or Z-hold strafe override).
	if pl.pdc_mode == Ship.PdcMode.MANUAL or pl.pdc_manual_override:
		var n_ok := pl.functional_pdc_count()
		var tot_ammo := 0
		var mod_ok := 0
		for p_m in pl.pdcs:
			tot_ammo += p_m.ammo
			if p_m.module.functional():
				mod_ok += 1
		var col := Color(0.32, 0.96, 1.0, 0.96)
		var mtxt := ""
		if mod_ok <= 0:
			col = Color(1.0, 0.28, 0.22, 0.96)
			mtxt = "PDC · ALL MOUNTS DESTROYED"
		elif tot_ammo <= 0:
			col = Color(1.0, 0.56, 0.24, 0.96)
			mtxt = "PDC · AMMO EMPTY"
		elif pl.pdc_manual_fire and pl.pdc_manual_arcs == 0:
			col = Color(0.98, 0.56, 0.28, 0.96)
			mtxt = "PDC · 0/%d IN ARC (ROLL/TURN)" % n_ok
		elif pl.pdc_manual_override:
			col = Color(0.32, 0.96, 1.0, 0.98) if pl.pdc_manual_arcs > 0 else Color(0.98, 0.56, 0.28, 0.95)
			mtxt = "PDC STRAFE · %d/%d ARCS · FIRE" % [pl.pdc_manual_arcs, n_ok]
		else:
			col = Color(0.32, 0.96, 1.0, 0.96) if pl.pdc_manual_arcs > 0 else Color(0.98, 0.56, 0.28, 0.95)
			mtxt = "PDC MAN · %d/%d ARCS%s" % [pl.pdc_manual_arcs, n_ok, " · FIRE" if pl.pdc_manual_fire else ""]
		_draw_sub_pill(hud, ci, p.x, sub_y, mtxt, col, true)
		sub_y += 23.0

	# 4. Emergency helm-slaved weapons indicator when tactical & captain are down.
	if pl.is_helm_slaved_weapons():
		_draw_sub_pill(hud, ci, p.x, sub_y, "WEAPONS SLAVED TO HELM (TACTICAL DOWN)", Color(0.98, 0.72, 0.24, 0.95), false)


func _draw_sub_pill(hud: Control, ci: CanvasItem, cx: float, y: float, text: String, col: Color, dynamic: bool) -> void:
	var mw := maxf(104.0, float(text.length()) * 7.4 + 18.0)
	var pr := Rect2(cx - mw * 0.5, y, mw, 20.0)
	ci.draw_rect(pr, Color(0.015, 0.024, 0.038, 0.78))
	ci.draw_rect(pr, Color(col, 0.78), false, 1.1)
	if dynamic:
		hud._txt_sh_raw(Vector2(pr.position.x, y + 14.5), text, 12, col, HORIZONTAL_ALIGNMENT_CENTER, mw)
	else:
		hud._txt_sh(Vector2(pr.position.x, y + 14.5), text, 12, col, HORIZONTAL_ALIGNMENT_CENTER, mw)


func _draw_dashed_line(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, width: float, dash: float, gap: float) -> void:
	var d := b - a
	var total := d.length()
	if total < 2.0:
		return
	var u := d / total
	var s := 0.0
	_dash_pts.clear()
	while s < total:
		var e := minf(s + dash, total)
		_dash_pts.append(a + u * s)
		_dash_pts.append(a + u * e)
		s += dash + gap
	if _dash_pts.size() >= 2:
		ci.draw_multiline(_dash_pts, col, width)


func begin_map_labels(bounds: Rect2) -> void:
	_map_bounds = bounds
	while _map_rows.size() <= int(bounds.end.y / MAP_STRIP):
		_map_rows.append([])
	for row in _map_rows:
		row.clear()


func reserve_map_rect(box: Rect2) -> void:
	for i in range(int(box.position.y / MAP_STRIP), int(box.end.y / MAP_STRIP) + 1):
		_map_rows[i].append(box)


func _map_claim(box: Rect2) -> bool:
	var padded := box.grow(1.5)
	if not _map_bounds.encloses(padded):
		return false
	for i in range(int(padded.position.y / MAP_STRIP), int(padded.end.y / MAP_STRIP) + 1):
		for other: Rect2 in _map_rows[i]:
			if other.intersects(padded):
				return false
	reserve_map_rect(padded)
	return true


## Prefer a close label to either side. Only the viewed ship and its target
## may reach further into free space.
func map_label_box(p: Vector2, dims: Vector2, gap: float, priority := false) -> Rect2:
	for i in (48 if priority else 8):
		var d := gap + float(i >> 3) * 25.0
		var a := p + Vector2(d, -0.5 * dims.y)
		match i & 7:
			1: a = p + Vector2(-d - dims.x, -0.5 * dims.y)
			2: a = p + Vector2(-0.5 * dims.x, -d - dims.y)
			3: a = p + Vector2(-0.5 * dims.x, d)
			4: a = p + Vector2(d, -d - dims.y)
			5: a = p + Vector2(-d - dims.x, -d - dims.y)
			6: a = p + Vector2(d, d)
			7: a = p + Vector2(-d - dims.x, d)
		var box := Rect2(a.round(), dims)
		if _map_claim(box):
			return box
	return Rect2()


func map_leader_blocked(start: Vector2, anchor: Vector2) -> bool:
	# Ignore the ship and its own nameplate at the two endpoints.
	var span := Rect2(start, anchor - start).abs().grow(0.5)
	for i in range(int(span.position.y / MAP_STRIP), int(span.end.y / MAP_STRIP) + 1):
		for mark: Rect2 in _map_rows[i]:
			if mark.intersects(span) and not mark.has_point(start) and not mark.has_point(anchor):
				return true
	return false
