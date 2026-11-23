class_name HudTactical
extends RefCounted
## Expanse CIC tactical HUD visuals: faction CIC panel chrome (MCRN amber-orange
## vs UNN steel-blue), integrated railgun charge arcs & telephoto zoom optics,
## prograde/retrograde relative-velocity vectors, Newtonian flip-and-burn braking
## telemetry, and incoming torpedo threat chevrons with ETA countdown ticks.

const G := 9.81
const FAR_PROJ := 60000.0

## Faction CIC accent palettes: MCRN warm amber-orange vs UNN cool steel-blue.
static func palette(pl: Ship) -> Dictionary:
	if pl != null and pl.faction == ShipDefs.FACTION_MCRN:
		return {
			"accent": Color(1.0, 0.56, 0.24),
			"border": Color(0.95, 0.52, 0.22, 0.44),
			"corner": Color(1.0, 0.64, 0.30, 0.88),
			"bg": Color(0.036, 0.025, 0.020, 0.64),
			"reticle": Color(1.0, 0.82, 0.62, 0.70),
		}
	return {
		"accent": Color(0.38, 0.76, 1.0),
		"border": Color(0.38, 0.72, 0.98, 0.44),
		"corner": Color(0.52, 0.85, 1.0, 0.88),
		"bg": Color(0.020, 0.036, 0.064, 0.64),
		"reticle": Color(0.76, 0.92, 1.0, 0.70),
	}


## Draws Expanse CIC panel background, faction-tinted border, top accent hairline
## and crisp corner ticks. Called by Hud._panel().
func draw_panel_chrome(ci: CanvasItem, r: Rect2, pl: Ship) -> void:
	var pal := palette(pl)
	ci.draw_rect(r, pal.bg)
	ci.draw_rect(r, pal.border, false, 1.0)
	# Subtle top CIC accent bar.
	ci.draw_line(r.position + Vector2(1.0, 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0), Color(pal.accent, 0.55), 1.5)
	# Crisp corner L-ticks.
	var tk := minf(7.0, minf(r.size.x, r.size.y) * 0.15)
	var col: Color = pal.corner
	var p0 := r.position
	var p1 := r.end
	var lines := PackedVector2Array([
		p0, p0 + Vector2(tk, 0), p0, p0 + Vector2(0, tk),
		Vector2(p1.x, p0.y), Vector2(p1.x - tk, p0.y), Vector2(p1.x, p0.y), Vector2(p1.x, p0.y + tk),
		Vector2(p0.x, p1.y), Vector2(p0.x + tk, p1.y), Vector2(p0.x, p1.y), Vector2(p0.x, p1.y - tk),
		p1, p1 - Vector2(tk, 0), p1, p1 - Vector2(0, tk),
	])
	ci.draw_multiline(lines, col, 1.4)


## Draws the Expanse CIC reticle, integrated railgun charge arcs, lead pip,
## prograde/retrograde vectors, flip-and-burn braking cues, and zoom optics.
func draw_crosshair(hud: Control, ci: CanvasItem, cam: Camera3D, pl: Ship) -> void:
	var battle: Node = hud.battle
	var ctl: PlayerController = battle.controller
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

	# 2. Aim reticle + integrated railgun charge arcs.
	var aim_p := ctr
	if ap != null:
		aim_p = ap
		_draw_reticle(hud, ci, aim_p, pl, rg, pal, ctl, now)

	# 3. Ship nose boresight (keel line) & turret aim circles.
	var np: Variant = hud._proj(cam, ship_pos + pl.forward() * FAR_PROJ)
	var nose_p: Variant = null
	if np != null and scr.grow(80.0).has_point(np):
		nose_p = np
		var p: Vector2 = np
		var c := Color(0.55, 1.0, 0.72, 0.88)
		ci.draw_line(p + Vector2(-11, 0), p + Vector2(-4, 0), c, 1.5)
		ci.draw_line(p + Vector2(11, 0), p + Vector2(4, 0), c, 1.5)
		ci.draw_line(p + Vector2(0, -11), p + Vector2(0, -4), c, 1.5)
		ci.draw_line(p + Vector2(0, 11), p + Vector2(0, 4), c, 1.5)
		ci.draw_circle(p, 1.6, c)
	for r in pl.railguns:
		if r.kind != "turret":
			continue
		var tp: Variant = hud._proj(cam, r.muzzle_world() + r.world_dir() * FAR_PROJ)
		if tp != null and scr.grow(40.0).has_point(tp):
			var rc := Color(0.5, 0.88, 1.0, 0.85) if r.ready_to_fire() else (Color(0.95, 0.35, 0.25, 0.65) if not r.module.functional() else Color(0.95, 0.68, 0.28, 0.72))
			ci.draw_arc(tp, 6.5, 0.0, TAU, 14, rc, 1.5)

	# 4. Railgun lead pip & aim-assist lock cue.
	if rg != null and pl.target != null and not pl.target.is_out():
		var lp := ctl.lead_point(rg)
		if lp != Vector3.INF:
			var pp: Variant = hud._proj(cam, lp)
			if pp != null and scr.grow(200.0).has_point(pp):
				var p: Vector2 = pp
				var c := Color(1.0, 0.9, 0.3)
				var snapped := rg.ready_to_fire() and aim.angle_to((lp - rg.muzzle_world()).normalized()) < (0.05 if rg.kind == "turret" else Railgun.KEEL_GIMBAL)
				var rad := 9.5 if snapped else 8.0
				var pts := PackedVector2Array([p + Vector2(0, -rad), p + Vector2(rad, 0), p + Vector2(0, rad), p + Vector2(-rad, 0)])
				if rg.ready_to_fire():
					ci.draw_colored_polygon(pts, Color(c, 0.42 if snapped else 0.28))
				pts.append(pts[0])
				ci.draw_polyline(pts, Color(1.0, 0.98, 0.65) if snapped else c, 1.8 if snapped else 1.5)
				if snapped:
					ci.draw_arc(p, 13.5, 0.0, TAU, 20, Color(0.55, 0.95, 1.0, 0.65), 1.2)
				var tp: Variant = hud._proj(cam, hud._ipos(pl.target))
				if tp != null:
					ci.draw_line(p, tp, Color(c, 0.32), 1.0)

	# 5. Prograde / retrograde velocity vectors + flip-and-burn guidance.
	var flip_info := _compute_flip_info(pl, ctl)
	_draw_velocity_vectors(hud, ci, cam, pl, ship_pos, nose_p, flip_info, pal, now)

	# 6. Compact reticle-wing CIC telemetry (G-load / railgun + closing / braking distance).
	if ap != null and scr.grow(-40.0).has_point(aim_p):
		_draw_reticle_wings(hud, ci, aim_p, pl, rg, ctl, flip_info, pal, now)


## Draws incoming torpedo threat chevrons around the crosshair ring and screen
## edge, plus urgency ETA ticks on the closest incoming torpedoes.
func draw_torpedo_threats(hud: Control, ci: CanvasItem, cam: Camera3D, pl: Ship) -> void:
	var battle: Node = hud.battle
	if battle.observer or pl == null or not pl.alive or pl.derelict:
		return
	var sz: Vector2 = hud.size
	var scr := Rect2(Vector2.ZERO, sz)
	var ctr := sz * 0.5
	var now: float = hud._now()
	var ctl: PlayerController = battle.controller
	var ring_r := 80.0 if ctl.zoom else 64.0
	var cam_inv := cam.global_transform.affine_inverse()
	var pl_pos: Vector3 = hud._ipos(pl)

	# Collect active enemy torpedoes targeting `pl` and cluster by 2D bearing.
	# Cluster item: [dir2d, min_eta, count, any_offscreen, world_sample]
	var clusters: Array = []
	var on_screen_etad := 0
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive or tp.faction_id == pl.faction_id or tp.target != pl:
			continue
		var tp_pos: Vector3 = hud._ipos(tp)
		var rel := tp_pos - pl_pos
		var d := rel.length()
		if d > 55000.0 or d < 1.0:
			continue
		var rv := tp.velocity - pl.velocity
		var closing := -rv.dot(rel / d)
		var eta := d / maxf(closing, 20.0)
		var local := cam_inv * tp_pos
		var dir2 := Vector2(local.x, -local.y)
		if dir2.length_squared() < 1e-6:
			dir2 = Vector2.UP
		else:
			dir2 = dir2.normalized()
		var sp: Variant = hud._proj(cam, tp_pos)
		var offscreen := sp == null or not scr.grow(-18.0).has_point(sp)
		# On-screen closest incoming birds get an urgency pulse ring + ETA tag.
		if not offscreen and tp.lost_lock <= 0.0:
			var p: Vector2 = sp
			var urg := clampf(1.0 - (eta - 2.0) / 14.0, 0.0, 1.0)
			if eta < 12.0:
				var pulse := 0.5 + 0.5 * sin(now * (14.0 if eta < 5.0 else 7.0))
				var rc := Color(1.0, lerpf(0.55, 0.15, urg), 0.15, 0.35 + 0.5 * pulse)
				ci.draw_arc(p, 11.0 + 3.0 * pulse, 0.0, TAU, 16, rc, 1.3)
			if on_screen_etad < 3 and eta < 18.0:
				hud._txt_sh(p + Vector2(10.0, 4.0), "%.1fs" % eta, 11, Color(1.0, 0.45, 0.25, 0.92))
				on_screen_etad += 1
		# Merge into an angular cluster (within ~11 degrees) so dense salvos stay clean.
		var merged := false
		for cl in clusters:
			if (cl[0] as Vector2).dot(dir2) > 0.98:
				cl[1] = minf(float(cl[1]), eta)
				cl[2] = int(cl[2]) + 1
				cl[3] = bool(cl[3]) or offscreen
				merged = true
				break
		if not merged:
			clusters.append([dir2, eta, 1, offscreen, tp_pos])

	if clusters.is_empty():
		return
	clusters.sort_custom(func(a, b): return a[1] < b[1])

	for i in mini(clusters.size(), 8):
		var cl: Array = clusters[i]
		var dir2: Vector2 = cl[0]
		var eta: float = cl[1]
		var cnt: int = cl[2]
		var offscreen: bool = cl[3]
		var urg := clampf(1.0 - (eta - 2.0) / 16.0, 0.0, 1.0)
		var blink := 0.65 + 0.35 * sin(now * (16.0 if eta < 5.0 else 8.0))
		var col := Color(1.0, lerpf(0.72, 0.18, urg), lerpf(0.24, 0.12, urg), (0.85 if eta < 12.0 else 0.62) * (blink if eta < 7.0 else 1.0))

		# 1. Crosshair threat-ring chevron + ETA countdown tick arc.
		var perp := Vector2(-dir2.y, dir2.x)
		var base := ctr + dir2 * ring_r
		var tip := base + dir2 * (10.5 + 3.5 * urg)
		var chev := PackedVector2Array([base - perp * 6.0, tip, base + perp * 6.0])
		ci.draw_polyline(chev, Color(0, 0, 0, col.a * 0.55), 3.6)
		ci.draw_polyline(chev, col, 2.2 if eta < 8.0 else 1.8)
		# Countdown fill arc behind chevron: fuller = closer to impact.
		var ang := atan2(dir2.y, dir2.x)
		var span := 0.18 * clampf(1.0 - eta / 35.0, 0.2, 1.0)
		ci.draw_arc(ctr, ring_r - 4.5, ang - span, ang + span, 8, Color(col, col.a * 0.8), 2.4)

		if eta < 40.0 and i < 4:
			var tag := ("x%d %.0fs" % [cnt, eta]) if (cnt > 1 and eta >= 10.0) else (("x%d %.1fs" % [cnt, eta]) if cnt > 1 else ("%.1fs" % eta))
			var lp := ctr + dir2 * (ring_r + 22.0) + Vector2(-20.0, 4.0)
			hud._txt_sh(lp, tag, 10, col)

		# 2. Screen-edge chevron for off-screen incoming salvos.
		if offscreen:
			var edge_r := minf(sz.x, sz.y) * 0.44
			var ep := ctr + Vector2(dir2.x * minf(sz.x * 0.45, edge_r * 1.45), dir2.y * minf(sz.y * 0.44, edge_r))
			ep.x = clampf(ep.x, 38.0, sz.x - 38.0)
			ep.y = clampf(ep.y, 44.0, sz.y - 44.0)
			var tri := PackedVector2Array([ep + dir2 * 11.0, ep - dir2 * 3.0 + perp * 6.5, ep - dir2 * 3.0 - perp * 6.5])
			ci.draw_colored_polygon(tri, Color(col, col.a * 0.85))
			if i < 3 and eta < 25.0:
				var etag := ("TRP x%d %.0fs" % [cnt, eta]) if cnt > 1 else ("TRP %.0fs" % eta)
				var tp_pos := ep - dir2 * 24.0 + Vector2(-24.0, 4.0)
				tp_pos.x = clampf(tp_pos.x, 20.0, sz.x - 95.0)
				tp_pos.y = clampf(tp_pos.y, 26.0, sz.y - 18.0)
				hud._txt_sh(tp_pos, etag, 10, col)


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


func _draw_reticle(hud: Control, ci: CanvasItem, p: Vector2, pl: Ship, rg: Railgun, pal: Dictionary, ctl: PlayerController, now: float) -> void:
	# Subtle dynamic reticle breathing with g-load; tightens on RMB zoom.
	var g_exp := clampf(pl.g_load / maxf(pl.def.max_g, 1.0), 0.0, 1.0) * (1.2 if ctl.zoom else 4.0)
	var r_in := (12.0 if ctl.zoom else 15.5) + g_exp
	var rc: Color = pal.reticle

	# Segmented CIC reticle ring (4 crisp arcs leaving clean cardinal sightlines).
	for k in 4:
		var a0 := k * PI * 0.5 + 0.24
		var a1 := (k + 1) * PI * 0.5 - 0.24
		ci.draw_arc(p, r_in, a0, a1, 10, Color(rc, 0.52), 1.2)
	# Crisp cardinal hairlines.
	var g0 := 5.0 if ctl.zoom else 6.5
	var g1 := r_in + (5.5 if ctl.zoom else 3.5)
	var ticks := PackedVector2Array([
		p + Vector2(-g1, 0), p + Vector2(-g0, 0),
		p + Vector2(g0, 0), p + Vector2(g1, 0),
		p + Vector2(0, -g1), p + Vector2(0, -g0),
		p + Vector2(0, g0), p + Vector2(0, g1),
	])
	ci.draw_multiline(ticks, rc, 1.3)

	# Integrated Railgun Charge Arc around reticle.
	if rg != null:
		var arc_r := r_in + 6.5
		# Dark backing track + quadrant ticks.
		ci.draw_arc(p, arc_r, 0.0, TAU, 40, Color(0.04, 0.06, 0.09, 0.55), 3.6)
		for q in 4:
			var qa := -PI * 0.5 + q * PI * 0.5
			var qd := Vector2(cos(qa), sin(qa))
			ci.draw_line(p + qd * (arc_r - 2.5), p + qd * (arc_r + 2.5), Color(pal.accent, 0.45), 1.0)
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
	var corners := PackedVector2Array([
		ctr + Vector2(-hw, -hh), ctr + Vector2(-hw + tk, -hh), ctr + Vector2(-hw, -hh), ctr + Vector2(-hw, -hh + tk),
		ctr + Vector2(hw, -hh), ctr + Vector2(hw - tk, -hh), ctr + Vector2(hw, -hh), ctr + Vector2(hw, -hh + tk),
		ctr + Vector2(-hw, hh), ctr + Vector2(-hw + tk, hh), ctr + Vector2(-hw, hh), ctr + Vector2(-hw, hh - tk),
		ctr + Vector2(hw, hh), ctr + Vector2(hw - tk, hh), ctr + Vector2(hw, hh), ctr + Vector2(hw, hh - tk),
	])
	ci.draw_multiline(corners, col, 1.4)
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
			closing = -((tgt.velocity - pl.velocity).dot(rel / dist))
		var a_brake := minf(ctl.throttle_g * G, pl.max_accel_now())
		if a_brake < 0.5:
			a_brake = pl.max_accel_now()
		if closing > 25.0 and a_brake > 0.5:
			var angle_to_retro := pl.forward().angle_to(-vrel.normalized()) if vspeed > 1.0 else PI
			var t_flip := Pilot.flip_time(pl, maxf(angle_to_retro, 0.35))
			brake_dist = closing * t_flip + (closing * closing) / (2.0 * a_brake)
			brake_time = t_flip + closing / a_brake
			flip_warn = closing > 120.0 and dist > 600.0 and brake_dist >= dist * 0.68
	return {
		"has_tgt": has_tgt,
		"vrel": vrel,
		"vspeed": vspeed,
		"dist": dist,
		"closing": closing,
		"brake_dist": brake_dist,
		"brake_time": brake_time,
		"flip_warn": flip_warn,
		"flip_active": flip_active,
	}


func _draw_velocity_vectors(hud: Control, ci: CanvasItem, cam: Camera3D, pl: Ship, ship_pos: Vector3,
		nose_p: Variant, info: Dictionary, pal: Dictionary, now: float) -> void:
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

	# Prograde marker (+vrel).
	var pro_w := ship_pos + vdir * FAR_PROJ
	var pro: Variant = hud._proj(cam, pro_w)
	if pro != null and scr.has_point(pro):
		var p: Vector2 = pro
		ci.draw_arc(p, 7.5, 0.0, TAU, 18, pro_col, 1.5)
		ci.draw_circle(p, 1.6, pro_col)
		ci.draw_line(p + Vector2(0, -7.5), p + Vector2(0, -14.0), pro_col, 1.5)
		ci.draw_line(p + Vector2(7.5, 0), p + Vector2(14.5, 0), pro_col, 1.5)
		ci.draw_line(p + Vector2(-7.5, 0), p + Vector2(-14.5, 0), pro_col, 1.5)
		var tag := "PRO %d" % int(vspeed) if info.has_tgt else "PRO %d" % int(vspeed)
		hud._txt_sh(p + Vector2(-18.0, 20.0), tag, 10, Color(pro_col, 0.85))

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
			ci.draw_polyline(PackedVector2Array([ep - perp * 5.0, ep + dir2 * 10.0, ep + perp * 5.0]), retro_col, 1.8)
			hud._txt_sh(ep - dir2 * 20.0 + Vector2(-18.0, 4.0), "RETRO", 10, retro_col)


func _draw_reticle_wings(hud: Control, ci: CanvasItem, p: Vector2, pl: Ship, rg: Railgun,
		_ctl: PlayerController, info: Dictionary, pal: Dictionary, now: float) -> void:
	var spread := 54.0 if pl.railguns.size() > 1 else 46.0
	var lx := p.x - spread
	var rx := p.x + spread
	var ty := p.y - 3.0

	# Subtle dark CIC backing pills keep reticle telemetry crisp over busy targets.
	ci.draw_rect(Rect2(lx - 66.0, ty - 11.0, 64.0, 27.0), Color(0.01, 0.02, 0.03, 0.45))

	# Left wing: G-load / Float state + railgun charge percentage.
	var g_txt := "FLOAT" if pl.g_load < 0.05 else "%.1f g" % pl.g_load
	var g_col := Color(0.55, 0.74, 0.85, 0.82) if pl.g_load < 0.05 else (Color(0.55, 0.92, 0.62, 0.92) if pl.g_load <= 5.0 else (Color(1.0, 0.78, 0.28, 0.95) if pl.g_load <= 9.0 else Color(1.0, 0.34, 0.28, 0.98)))
	hud._txt_sh(Vector2(lx - 96.0, ty), g_txt, 11, g_col, HORIZONTAL_ALIGNMENT_RIGHT, 92.0)
	if rg != null:
		var rg_txt := "RG RDY" if rg.ready_to_fire() else ("RG OUT" if not rg.module.functional() else ("RG LOCK" if rg.slew_locked() else "RG %d%%" % int(rg.charge * 100.0)))
		var rg_col := Color(0.55, 0.92, 1.0, 0.92) if rg.ready_to_fire() else (Color(0.95, 0.3, 0.25, 0.85) if not rg.module.functional() else Color(0.95, 0.78, 0.34, 0.88))
		hud._txt_sh(Vector2(lx - 96.0, ty + 13.0), rg_txt, 10, rg_col, HORIZONTAL_ALIGNMENT_RIGHT, 92.0)

	# Right wing: Closing speed + compact Flip-and-Burn braking distance / cue.
	if info.has_tgt:
		var cls: float = info.closing
		var cls_col := Color(pal.accent, 0.92)
		if info.flip_warn:
			cls_col = Color(1.0, 0.68, 0.22, 0.98)
		elif cls < -20.0:
			cls_col = Color(0.65, 0.75, 0.85, 0.82)
		var line1 := "CLS %+d m/s" % int(cls)
		var line2 := ""
		var l2_col := Color(0.76, 0.86, 0.94, 0.85)
		if cls > 25.0 and float(info.brake_dist) > 1.0:
			var bd: float = info.brake_dist
			var btxt := ("BRK %.1fkm" % (bd / 1000.0)) if bd >= 1000.0 else ("BRK %dm" % int(bd))
			if info.flip_active:
				line2 = btxt + " • FLIPPING"
				l2_col = Color(0.45, 0.95, 1.0, 0.96)
			elif info.flip_warn:
				var pulse := 0.72 + 0.28 * sin(now * 9.0)
				line2 = btxt + " • FLIP [S]"
				l2_col = Color(1.0, 0.60, 0.20, pulse)
			else:
				line2 = btxt
		elif cls < -25.0:
			line2 = "OPENING"
			l2_col = Color(0.58, 0.68, 0.78, 0.76)
		var rw := maxf(88.0, float(maxi(line1.length(), line2.length())) * 6.8 + 8.0)
		ci.draw_rect(Rect2(rx - 2.0, ty - 11.0, rw, 27.0), Color(0.01, 0.02, 0.03, 0.45))
		hud._txt_sh(Vector2(rx + 2.0, ty), line1, 11, cls_col)
		if line2 != "":
			hud._txt_sh(Vector2(rx + 2.0, ty + 13.0), line2, 10, l2_col)


static func _draw_dashed_line(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, width: float, dash: float, gap: float) -> void:
	var d := b - a
	var total := d.length()
	if total < 2.0:
		return
	var u := d / total
	var s := 0.0
	var pts := PackedVector2Array()
	while s < total:
		var e := minf(s + dash, total)
		pts.append(a + u * s)
		pts.append(a + u * e)
		s += dash + gap
	if pts.size() >= 2:
		ci.draw_multiline(pts, col, width)
