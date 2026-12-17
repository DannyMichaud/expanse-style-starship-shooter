class_name PDC
extends RefCounted
## Point-defense cannon: automatic turret that engages incoming torpedoes by
## threat priority, and enemy ships at close range when set offensive, raking
## the weak point its ship picks on the target's hull (Ship.pdc_aim).

const ARC_COS := -0.2
const TRAVERSE := 3.2            # rad/s
const INTERVAL := 0.05           # one simulated burst packet every 50 ms
const MUZZLE := 1500.0
const RANGE_TORP := 6000.0
const RANGE_TORP_ACQ_SQ := (6000.0 * 1.3) * (6000.0 * 1.3)
const RANGE_SHIP := 3500.0
const ALIGN_COS := 0.99955       # cos(0.03 rad) — tight lock on small torpedoes
const ALIGN_COS_HULL := 0.9985   # ~3.1 deg — smooth continuous stitching across enemy hulls
const ALIGN_COS_MANUAL := 0.9925 # ~7 deg tolerance for responsive manual fire during high-G runs
const PEN := 120.0              # 40 mm tungsten AP: through escort and frigate armor
const DMG := 9.0
const SPREAD := 0.0022
const MASK_MEMORY := 0.5         # s a target found behind our own hull is passed over

var ship: Ship
var mount_idx := 0
var mount_pos: Vector3
var normal: Vector3
var module: ShipModule
var mount_section := -1
var aim_local := Vector3.FORWARD
var ammo := 3000:
	set(v):
		var was_pos := ammo > 0
		ammo = v
		if (v > 0) != was_pos and ship != null:
			ship._pdc_eff_ver += 1
var target_torp: Torpedo = null
var target_ship: Ship = null
var firing := false
var _cd := 0.0
var _retarget := 0.0
var _rig: TurretRig
var _mount_basis := Basis.IDENTITY
var _scale := 1.0
var _masked_id := 0              # instance id of the target whose line of fire our hull blocked
var _masked_until := 0.0
var _stow := Vector3.FORWARD     # rest aim (ship space)
var _parked := false             # no target, at rest: update_all only runs its timers
var _last_posed := Vector3.ZERO
var _pose_dirty_vis := false
var _flash_rng := 1
var _retarget_rng := 1
var _retarget_ship_cd := 0.0
var _tech_spread := 1.0
var _claimed_uid := -1
var _claimed_cluster: PdcNetwork.Cluster = null
var _lead_cd := 0.0
var _cached_want := Vector3.ZERO
var _cached_dist := 0.0
var _cached_in_range := false
var _cached_tgt_id := 0
var _lc_dir := Vector3.ZERO
var _lc_reach := 0.0
var _lc_mask := -1
var _lc_ok := false


func setup(p_ship: Ship, d: Dictionary) -> void:
	ship = p_ship
	mount_idx = ship.pdcs.size()
	mount_pos = d.pos
	normal = d.normal
	module = ship.mod[d.module]
	_tech_spread = float(ship.def.tech.pdc_spread)
	_flash_rng = (hash(ship.ship_name) ^ ((ship.pdcs.size() + 1) * 2654435761)) & 0x7fffffff
	_retarget_rng = (_flash_rng ^ 0x5A17B3C9) & 0x7fffffff
	_scale = d.scale
	_rig = TurretRig.new("pdc", ship.def.livery, mount_pos, normal, _scale)
	ship.add_child(_rig.yaw)
	_mount_basis = ShipBuilder.mount_basis(normal)
	aim_local = -_mount_basis.z
	_stow = aim_local
	ammo = int(3000 * clampf(ship.length / 100.0, 0.8, 2.0))
	_retarget = randf() * 0.2


## The mount goes with a section torn off its ship: it falls silent, and
## its turret node (returned) rides on with the wreckage.
func detach() -> Node3D:
	release_network_claim()
	target_torp = null
	target_ship = null
	firing = false
	return _rig.release_pose(aim_local)


func release_network_claim() -> void:
	if _claimed_uid >= 0 and _claimed_cluster != null:
		_claimed_cluster.release(_claimed_uid)
	_claimed_uid = -1
	_claimed_cluster = null


func _next_retarget() -> float:
	_retarget_rng = (_retarget_rng * 1103515245 + 12345) & 0x7fffffff
	return 0.15 + float(_retarget_rng & 1023) * (0.1 / 1023.0)


## Fast, deterministic, thread-safe Gaussian-like perturbation for PDC spread on workers.
func _perturb_local(d: Vector3, sigma: float) -> Vector3:
	if sigma <= 0.0:
		return d
	var r := _retarget_rng
	r = (r * 1103515245 + 12345) & 0x7fffffff
	var u1 := float(r & 0x7fff) * (1.0 / 32768.0)
	r = (r * 1103515245 + 12345) & 0x7fffffff
	var u2 := float(r & 0x7fff) * (1.0 / 32768.0)
	r = (r * 1103515245 + 12345) & 0x7fffffff
	var u3 := float(r & 0x7fff) * (1.0 / 32768.0)
	r = (r * 1103515245 + 12345) & 0x7fffffff
	var u4 := float(r & 0x7fff) * (1.0 / 32768.0)
	_retarget_rng = r
	# Fast 2-axis tangent perturbation (exact for small sigma ~0.002-0.01 rad, zero trig!).
	var sx := (u1 + u2 - 1.0) * 1.7320508 * sigma
	var sy := (u3 + u4 - 1.0) * 1.7320508 * sigma
	var ref := Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
	var t1 := d.cross(ref).normalized()
	var t2 := d.cross(t1)
	return (d + t1 * sx + t2 * sy).normalized()


func apply_network_claim(new_uid: int, new_cl: PdcNetwork.Cluster) -> void:
	if _claimed_uid != new_uid or _claimed_cluster != new_cl:
		if _claimed_uid >= 0 and _claimed_cluster != null:
			_claimed_cluster.release(_claimed_uid)
		_claimed_uid = new_uid
		_claimed_cluster = new_cl
		if _claimed_uid >= 0 and _claimed_cluster != null:
			_claimed_cluster.claim(_claimed_uid)


func _set_torp_target(t: Torpedo, use_net: bool, parallel := false) -> void:
	target_torp = t
	var new_uid := t.uid if (t != null and use_net and ship.pdc_net_node != null) else -1
	var new_cl: PdcNetwork.Cluster = ship.pdc_net_node if new_uid >= 0 else null
	if _claimed_uid != new_uid or _claimed_cluster != new_cl:
		if parallel:
			ship._pending_pdc_claims.append([self, new_uid, new_cl])
		else:
			apply_network_claim(new_uid, new_cl)


func commit_visuals() -> void:
	if ship.lod_near:
		if _pose_dirty_vis:
			_pose_dirty_vis = false
			_last_posed = aim_local
			_rig.pose(aim_local)
		if firing:
			_flash_rng = (_flash_rng * 1103515245 + 12345) & 0x7fffffff
			if (_flash_rng % 10) < 8:
				_flash_rng = (_flash_rng * 1103515245 + 12345) & 0x7fffffff
				var sc := 0.6 + float(_flash_rng & 1023) * (0.65 / 1023.0)
				var wp := ship.sim_pos + ship.sim_basis * (_rig.muzzle_local(aim_local) + aim_local * (_scale * 0.6))
				ship.battle.effects.pdc_flash(wp, ship.velocity, _scale * 2.5 * sc)


func set_lod_near(near: bool) -> void:
	if near:
		_last_posed = aim_local
		_rig.pose(aim_local)


## Steps a ship's mounts. A parked mount (most of them, most ticks) only
## counts down its timers, exactly as update() would, until its next target
## search. Sets `sh._pdcs_idle` when every mount is parked with zero cooldown
## so Ship can skip calling update_all entirely while no targets exist.
static func update_all(mounts: Array[PDC], dt: float, gb := Basis.IDENTITY, pos := Vector3.ZERO, have_xform := false, parallel := false) -> void:
	if mounts.is_empty():
		return
	var sh := mounts[0].ship
	var out := sh.is_out()
	var manual := sh.pdc_mode == Ship.PdcMode.MANUAL or sh.pdc_manual_override
	if manual and not out:
		sh.pdc_manual_arcs = 0
	var no_targets := not manual and sh.threats.is_empty() and (not sh.pdc_offensive or sh.close_enemies.is_empty())
	var xf := Transform3D(gb, pos) if have_xform else Transform3D(sh.sim_basis, sh.sim_pos)
	var inv := sh.sim_inv_basis
	var all_idle := not manual
	for p in mounts:
		if p._parked and not manual and not out and p.module.functional():
			var remaining := p._retarget - dt
			if remaining > 0.0 or no_targets:
				p._retarget = remaining if remaining > 0.0 else p._next_retarget()
				p._cd = maxf(p._cd - dt, 0.0)
				if p._cd > 0.0:
					all_idle = false
				continue
		if manual:
			p._update_manual(dt, xf, inv, parallel)
			p._parked = false
		else:
			p._update_gun(dt, xf, inv, parallel, out)
			p._parked = p.target_torp == null and p.target_ship == null and p.aim_local == p._stow
		if not parallel and (p._pose_dirty_vis or p.firing):
			p.commit_visuals()
		if not p._parked or p._cd > 0.0:
			all_idle = false
	sh._pdcs_idle = all_idle


## Standalone update uses the same state transition as the batched step.
func update(dt: float, xf: Transform3D, inv: Basis, parallel := false) -> void:
	if ship.pdc_mode == Ship.PdcMode.MANUAL or ship.pdc_manual_override:
		_update_manual(dt, xf, inv, parallel)
		_parked = false
	else:
		_update_gun(dt, xf, inv, parallel, ship.is_out())
		_parked = target_torp == null and target_ship == null and aim_local == _stow
	if not parallel:
		commit_visuals()


func _update_manual(dt: float, xf: Transform3D, inv: Basis, parallel := false) -> void:
	firing = false
	if _claimed_uid >= 0:
		if parallel:
			ship._pending_pdc_claims.append([self, -1, null])
		else:
			release_network_claim()
	target_torp = null
	target_ship = null
	if not module.functional() or ship.is_out() or not ship.has_reactor_power(mount_section):
		return
	var mp := xf * _rig.muzzle_local(aim_local)
	var sh_vel := ship.velocity
	var aim_torp: Torpedo = ship.pdc_manual_torp if (ship.pdc_manual_torp != null and ship.pdc_manual_torp.alive) else null
	var aim_ship: Ship = ship.pdc_manual_ship if (aim_torp == null and ship.pdc_manual_ship != null and not ship.pdc_manual_ship.is_out()) else null
	var want := Vector3.ZERO
	var dist := 3000.0
	if aim_torp != null and ship.pdc_manual_snap:
		want = Ballistics.lead_dir(mp, sh_vel, aim_torp.sim_pos, aim_torp.velocity, aim_torp.accel_vec, MUZZLE)
		dist = mp.distance_to(aim_torp.sim_pos)
	elif aim_ship != null and ship.pdc_manual_snap:
		var ap := aim_ship.aim_point_for(ship.target_subsystem, ship.sensor_quality(), ship.target_aim_local, ship.target_has_custom_aim) if (aim_ship == ship.target and ship.target_subsystem != "auto") else aim_ship.aim_point()
		want = Ballistics.lead_dir(mp, sh_vel, ap, aim_ship.velocity, aim_ship.accel, MUZZLE)
		dist = mp.distance_to(ap)
	if want == Vector3.ZERO:
		var rel := ship.pdc_manual_point - mp
		var d := rel.length()
		if d > 1.0:
			want = rel / d
			dist = d
		else:
			want = ship.pdc_manual_dir
	var want_local := inv * want
	var in_cone := want_local.dot(normal) >= ARC_COS
	var desired := Ballistics.clamp_to_cone(want_local, normal, ARC_COS)
	var eff := module.efficiency()
	if aim_local != desired:
		aim_local = Ballistics.rotate_toward(aim_local, desired, TRAVERSE * eff * dt)
		if ship.lod_near and (ship.is_player or aim_local == _stow or aim_local.dot(_last_posed) < 0.999975):
			if parallel:
				_pose_dirty_vis = true
			else:
				_last_posed = aim_local
				_rig.pose(aim_local)
	_cd -= dt
	var reach := minf(dist, RANGE_TORP)
	if in_cone and ammo > 0 and _rig.line_clear(ship, desired, reach):
		ship.pdc_manual_arcs += 1
	if not ship.pdc_manual_fire or ammo <= 0 or not in_cone:
		_cd = maxf(_cd, 0.0)
		return
	var wd := xf.basis * aim_local
	if wd.dot(want) < ALIGN_COS_MANUAL:
		_cd = maxf(_cd, 0.0)
		return
	if _cd <= 0.0 and not _rig.line_clear(ship, aim_local, reach):
		_cd = maxf(_cd, 0.0)
		return
	firing = true
	ship.reveal(Ship.REVEAL_PDC)
	if _cd <= 0.0:
		var spread := SPREAD * _tech_spread * (2.0 - eff) * (1.0 + (1.0 - ship.sensor_quality()) * 2.0)
		var projs: ProjectileManager = null if parallel else ship.battle.projectiles
		while _cd <= 0.0 and ammo > 0:
			_cd += INTERVAL
			ammo -= 1
			if parallel:
				var d := _perturb_local(wd, spread)
				ship._pending_pdc_shots.append([mp + d * 2.0, sh_vel + d * MUZZLE, aim_torp])
			else:
				var d := Ballistics.perturb(wd, spread)
				projs.spawn_pdc(mp + d * 2.0, sh_vel + d * MUZZLE, ship, aim_torp)


func _update_gun(dt: float, xf: Transform3D, inv: Basis, parallel: bool, out: bool) -> void:
	firing = false
	var eff := module.efficiency()
	if eff <= 0.0 or out or not ship.has_reactor_power(mount_section):
		if _claimed_uid >= 0:
			if parallel:
				ship._pending_pdc_claims.append([self, -1, null])
			else:
				release_network_claim()
		return
	if target_torp != null and not target_torp.alive:
		_set_torp_target(null, false, parallel)
	_retarget -= dt
	if _retarget_ship_cd > 0.0:
		_retarget_ship_cd -= dt
	if _retarget <= 0.0:
		_retarget = _next_retarget()
		_choose_target(xf, inv, parallel)
	var has_torp := target_torp != null and target_torp.alive
	var has_ship := not has_torp and target_ship != null and not target_ship.is_out()
	var mp := Vector3.ZERO
	var want := Vector3.ZERO
	var dist := 0.0
	var in_range := false
	var sh_vel := Vector3.ZERO
	_cd -= dt
	_lead_cd -= dt
	if has_torp or has_ship:
		sh_vel = ship.velocity
		var tgt_id := target_torp.uid if has_torp else (target_ship.battle_idx + 1000000)
		# Only check alignment against the previous sample when it is reusable.
		if _lead_cd <= 0.0 or tgt_id != _cached_tgt_id or (_cd <= 0.0 and _cached_in_range
				and ammo > 0 and _cached_want != Vector3.ZERO
				and (xf.basis * aim_local).dot(_cached_want) >= (ALIGN_COS_HULL if has_ship else ALIGN_COS)):
			_lead_cd = INTERVAL
			_cached_tgt_id = tgt_id
			mp = xf * _rig.muzzle_local(aim_local)
			if has_torp:
				var tpos := target_torp.sim_pos
				want = Ballistics.lead_dir(mp, sh_vel, tpos, target_torp.velocity, target_torp.accel_vec, MUZZLE)
				var d2 := mp.distance_squared_to(tpos)
				in_range = d2 < RANGE_TORP * RANGE_TORP
				if in_range:
					dist = sqrt(d2)
			else:
				var ap := ship.pdc_aim(target_ship, mount_idx, parallel)
				want = Ballistics.lead_dir(mp, sh_vel, ap, target_ship.velocity, target_ship.accel, MUZZLE)
				var d2 := mp.distance_squared_to(ap)
				in_range = d2 < RANGE_SHIP * RANGE_SHIP
				if in_range:
					dist = sqrt(d2)
			_cached_want = want
			_cached_dist = dist
			_cached_in_range = in_range
		else:
			want = _cached_want
			dist = _cached_dist
			in_range = _cached_in_range
	else:
		_cached_tgt_id = 0
	var desired := _stow
	if want != Vector3.ZERO:
		desired = Ballistics.clamp_to_cone(inv * want, normal, ARC_COS)
	if aim_local != desired:   # idle mounts rest at their stow direction
		aim_local = Ballistics.rotate_toward(aim_local, desired, TRAVERSE * eff * dt)
		if ship.lod_near and (ship.is_player or aim_local == _stow or aim_local.dot(_last_posed) < 0.999975):
			if parallel:
				_pose_dirty_vis = true
			else:
				_last_posed = aim_local
				_rig.pose(aim_local)
	if want == Vector3.ZERO or not in_range or ammo <= 0:
		_cd = maxf(_cd, 0.0)
		return
	var wd := xf.basis * aim_local
	if wd.dot(want) < (ALIGN_COS_HULL if has_ship else ALIGN_COS):
		_cd = maxf(_cd, 0.0)
		return
	if _cd <= 0.0 and not _aim_line_clear(aim_local, dist):
		# About to fire a burst, but our own hull is in the way (the lead
		# point is behind it, or we turned): hold fire, stop counting as
		# cover for this target so another mount takes it, and pick one this
		# mount can reach.
		_cd = maxf(_cd, 0.0)
		_retarget = minf(_retarget, 0.05)
		_masked_id = (target_torp if has_torp else target_ship).get_instance_id()
		_masked_until = ship.battle.time + MASK_MEMORY
		if has_torp:
			if ship.pdc_assign.has(target_torp):
				ship.pdc_assign[target_torp] = maxi(0, ship.pdc_assign[target_torp] - 1)
			if parallel:
				ship._pending_pdc_claims.append([self, -1, null])
			else:
				release_network_claim()
		return
	firing = true
	ship.reveal(Ship.REVEAL_PDC)
	if _cd <= 0.0:
		if mp == Vector3.ZERO:
			mp = xf * _rig.muzzle_local(aim_local)
		var spread := SPREAD * _tech_spread * (2.0 - eff) * (1.0 + (1.0 - ship.sensor_quality()) * 2.0)
		var projs: ProjectileManager = null if parallel else ship.battle.projectiles
		while _cd <= 0.0 and ammo > 0:
			_cd += INTERVAL
			ammo -= 1
			if parallel:
				var d := _perturb_local(wd, spread)
				ship._pending_pdc_shots.append([mp + d * 2.0, sh_vel + d * MUZZLE, target_torp])
			else:
				var d := Ballistics.perturb(wd, spread)
				projs.spawn_pdc(mp + d * 2.0, sh_vel + d * MUZZLE, ship, target_torp)


## Cached ship-local line-of-fire test for firing bursts (~1.5 deg hysteresis,
## invalidated immediately on hull breakup or reach inversion).
func _aim_line_clear(dir: Vector3, reach: float) -> bool:
	var mask := ship.structure.attached
	if mask == _lc_mask and dir.dot(_lc_dir) >= 0.99965:
		if (_lc_ok and reach <= _lc_reach) or (not _lc_ok and reach >= _lc_reach):
			return _lc_ok
	var ok := _rig.line_clear(ship, dir, reach)
	_lc_dir = dir
	_lc_reach = reach
	_lc_mask = mask
	_lc_ok = ok
	return ok


func _choose_target(xf: Transform3D, inv: Basis, parallel := false) -> void:
	var prev_ship := target_ship
	target_ship = null
	var has_threats := not ship.threats.is_empty()
	var has_close := ship.pdc_offensive and not ship.close_enemies.is_empty()
	if not has_threats and not has_close:
		_set_torp_target(null, false, parallel)
		return
	var mp := xf * mount_pos
	var skip0 := _masked_id if _masked_id != 0 and ship.battle.time < _masked_until else 0
	var skip1 := 0
	# The most urgent torpedo (discounted by the mounts already on it — across
	# the local command cluster when networked, or per-ship in Full Auto) this
	# mount can actually shoot: its line of fire toward the torpedo, and
	# toward the lead point the burst goes to, must clear our own hull. If
	# the best one's lead line is masked, the runner-up gets one chance.
	if has_threats:
		var use_net := ship._net_active_cached if parallel else ship.pdc_network_active()
		var chosen: Torpedo = null
		for attempt in 2:
			var t := _best_torp(mp, inv, skip0, skip1, use_net)
			if t == null or _lead_clear(mp, inv, t):
				chosen = t
				break
			skip1 = t.get_instance_id()
		_set_torp_target(chosen, use_net, parallel)
		if chosen != null:
			ship.pdc_assign[chosen] = ship.pdc_assign.get(chosen, 0) + 1
			return
	else:
		_set_torp_target(null, false, parallel)
	if not has_close:
		return
	# Hysteresis: if already locked on a live, unmasked close enemy inside range
	# and arc, keep raking it for ~0.55s instead of rescanning 40 close_enemies
	# with TriangleMesh raycasts 5 times per second.
	if prev_ship != null and _retarget_ship_cd > 0.0 and not prev_ship.is_out():
		if skip0 == 0 or prev_ship.get_instance_id() != skip0:
			var prel := prev_ship.sim_pos - mp
			var max_pr := RANGE_SHIP + prev_ship.radius * 0.5
			var pd2 := prel.length_squared()
			if pd2 > 1.0 and pd2 < max_pr * max_pr:
				var pld := inv * (prel / sqrt(pd2))
				if pld.dot(normal) >= ARC_COS:
					target_ship = prev_ship
					return
	_retarget_ship_cd = 0.55
	# For the player's ship in auto-offensive modes, prioritize their locked target
	# when it is in range, in arc, and unmasked (makes PDC strafing runs feel sharp).
	if ship.is_player:
		var ptgt := ship.target
		if ptgt != null and not ptgt.is_out() and ptgt.faction_id != ship.faction_id and not ptgt.hidden:
			if skip0 == 0 or ptgt.get_instance_id() != skip0:
				var trel := ptgt.sim_pos - mp
				var tmax_r := RANGE_SHIP + ptgt.radius * 0.5
				var td2 := trel.length_squared()
				if td2 > 1.0 and td2 < tmax_r * tmax_r:
					var traw := sqrt(td2)
					var tld := inv * (trel / traw)
					if tld.dot(normal) >= ARC_COS and _rig.line_clear(ship, tld, traw):
						target_ship = ptgt
						return
	# Pick the closest 2 in-arc close enemies first, then test line_clear (avoids
	# running TriangleMesh raycasts against 15+ distant ships in a dense brawl).
	var best_d := RANGE_SHIP
	var c0: Ship = null; var c0_d := RANGE_SHIP; var c0_raw := 0.0; var c0_ld := Vector3.ZERO
	var c1: Ship = null; var c1_d := RANGE_SHIP; var c1_raw := 0.0; var c1_ld := Vector3.ZERO
	for s in ship.close_enemies:
		var o: Ship = s
		# Test the shrinking bound before asking each scene object for state.
		var rel := o.sim_pos - mp
		var half_radius := o.radius * 0.5
		var max_r := c1_d + half_radius
		var d2 := rel.length_squared()
		if d2 >= max_r * max_r or o.is_out():
			continue
		if skip0 != 0 and o.get_instance_id() == skip0:
			continue
		var raw_d := sqrt(d2)
		if raw_d < 1e-4:
			continue
		var ld := inv * (rel / raw_d)
		if ld.dot(normal) < ARC_COS:
			continue
		var eff_d := raw_d - half_radius
		if eff_d < c0_d:
			c1 = c0; c1_d = c0_d; c1_raw = c0_raw; c1_ld = c0_ld
			c0 = o; c0_d = eff_d; c0_raw = raw_d; c0_ld = ld
		elif eff_d < c1_d:
			c1 = o; c1_d = eff_d; c1_raw = raw_d; c1_ld = ld
	if c0 != null and _rig.line_clear(ship, c0_ld, c0_raw):
		target_ship = c0
	elif c1 != null and _rig.line_clear(ship, c1_ld, c1_raw):
		target_ship = c1
	elif c0 != null:
		# Both closest in-arc targets were masked: fall back to scanning remaining candidates.
		for s in ship.close_enemies:
			var o: Ship = s
			if o == c0 or o == c1 or o.is_out():
				continue
			if skip0 != 0 and o.get_instance_id() == skip0:
				continue
			var rel := o.sim_pos - mp
			var max_r := best_d + o.radius * 0.5
			var d2 := rel.length_squared()
			if d2 >= max_r * max_r:
				continue
			var raw_d := sqrt(d2)
			if raw_d < 1e-4:
				continue
			var ld := inv * (rel / raw_d)
			if ld.dot(normal) >= ARC_COS and _rig.line_clear(ship, ld, raw_d):
				best_d = raw_d - o.radius * 0.5
				target_ship = o


## Best-scored live threat in range and arc with a clear line toward it,
## passing over instance ids `skip0`/`skip1`.
func _best_torp(mp: Vector3, inv: Basis, skip0: int, skip1: int, use_net: bool) -> Torpedo:
	var best: Torpedo = null
	var best_score := INF
	var assign := ship.pdc_assign
	var has_assign := not assign.is_empty()
	var penalty := ship._net_spread_penalty if use_net else 1.5
	var net_cnt: PackedInt32Array = (ship.battle.tp_net_cnt0 if ship.faction_id == 0 else ship.battle.tp_net_cnt1) if use_net else PackedInt32Array()
	var has_net_cnt := not net_cnt.is_empty()
	var self_uid := _claimed_uid if (use_net and ship.pdc_net_node != null and ship.pdc_net_node == _claimed_cluster) else -1
	for th in ship.threats:
		var base_pri: float = th[0]
		if base_pri >= best_score:
			break
		var t: Torpedo = th[1]
		if not t.alive:
			continue
		if skip0 != 0 or skip1 != 0:
			var tid := t.get_instance_id()
			if tid == skip0 or tid == skip1:
				continue
		var rel := t.sim_pos - mp
		var d2 := rel.length_squared()
		if d2 > RANGE_TORP_ACQ_SQ:
			continue
		var n := 0
		if use_net and has_net_cnt and th.size() > 2:
			var ti: int = th[2]
			if ti >= 0 and ti < net_cnt.size():
				n = net_cnt[ti]
				if t.uid == self_uid and n > 0:
					n -= 1
		elif has_assign:
			n = int(assign.get(t, 0))
		var score: float = base_pri + n * penalty
		if score >= best_score:
			continue
		var d := sqrt(d2)
		if d < 1e-4:
			continue
		var ld := inv * (rel / d)
		if ld.dot(normal) < ARC_COS:
			continue
		if _rig.line_clear(ship, ld, d):
			best_score = score
			best = t
	return best


## Whether this mount can fire on torpedo `t`'s lead point: inside its arc
## and clear of our own hull (no solution yet: nothing to mask).
func _lead_clear(mp: Vector3, inv: Basis, t: Torpedo) -> bool:
	var lead := Ballistics.lead_dir(mp, ship.velocity, t.sim_pos, t.velocity, t.accel_vec, MUZZLE)
	if lead == Vector3.ZERO:
		return true
	var ld := inv * lead
	return ld.dot(normal) >= ARC_COS and _rig.line_clear(ship, ld, mp.distance_to(t.sim_pos))
