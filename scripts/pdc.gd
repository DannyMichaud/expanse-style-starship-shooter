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
const RANGE_SHIP := 3500.0
const PEN := 120.0              # 40 mm tungsten AP: through escort and frigate armor
const DMG := 9.0
const SPREAD := 0.0022
const MASK_MEMORY := 0.5         # s a target found behind our own hull is passed over

var ship: Ship
var mount_pos: Vector3
var normal: Vector3
var module: ShipModule
var aim_local := Vector3.FORWARD
var ammo := 3000
var target_torp: Torpedo = null
var target_ship: Ship = null
var firing := false
var _cd := 0.0
var _retarget := 0.0
var _rig: TurretRig
var _mount_basis := Basis.IDENTITY
var _flash: Sprite3D
var _flash_on := false
var _masked_id := 0              # instance id of the target whose line of fire our hull blocked
var _masked_until := 0.0
var _stow := Vector3.FORWARD     # rest aim (ship space)
var _parked := false             # no target, at rest, flash dark: update_all only runs its timers

static var _flash_mat: Material


func setup(p_ship: Ship, d: Dictionary) -> void:
	ship = p_ship
	mount_pos = d.pos
	normal = d.normal
	module = ship.mod[d.module]
	var scale: float = d.scale
	_rig = TurretRig.new("pdc", ship.def.livery, mount_pos, normal, scale)
	ship.add_child(_rig.yaw)
	_mount_basis = ShipBuilder.mount_basis(normal)
	aim_local = -_mount_basis.z
	_stow = aim_local
	ammo = int(3000 * clampf(ship.length / 100.0, 0.8, 2.0))
	_retarget = randf() * 0.2
	if _flash_mat == null:
		_flash_mat = ShipBuilder.glow_sprite_material(Color(1.0, 0.75, 0.4), 2.0)
	_flash = Sprite3D.new()
	_flash.texture = ShipBuilder.glow_texture()
	_flash.material_override = _flash_mat
	_flash.pixel_size = scale * 2.5 / 128.0
	_flash.position = _rig.muzzle + Vector3(0, 0, -scale * 0.6)
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.visible = false
	_rig.pitch.add_child(_flash)


## The mount goes with a section torn off its ship: it falls silent, and
## its turret node (returned) rides on with the wreckage.
func detach() -> Node3D:
	firing = false
	_flash.visible = false
	_flash_on = false
	return _rig.yaw


## Steps a ship's mounts. A parked mount (most of them, most ticks) only
## counts down its timers, exactly as update() would, until its next target
## search.
static func update_all(mounts: Array[PDC], dt: float) -> void:
	if mounts.is_empty():
		return
	var sh := mounts[0].ship
	var out := sh.is_out()
	var xf := Transform3D.IDENTITY
	var inv := Basis.IDENTITY
	var have_xf := false
	for p in mounts:
		if p._parked and not out and p.module.functional():
			var r := p._retarget - dt
			if r > 0.0:
				p._retarget = r
				p._cd = maxf(p._cd - dt, 0.0)
				continue
		if not have_xf:   # the ship doesn't move while its guns update
			xf = sh.global_transform
			inv = xf.basis.inverse()
			have_xf = true
		p.update(dt, xf, inv)


## `xf` is the ship's global transform and `inv` its basis' inverse.
func update(dt: float, xf: Transform3D, inv: Basis) -> void:
	_update_gun(dt, xf, inv)
	# Flickering muzzle flash while the mount is firing (the node is only
	# touched when that changes: most mounts sit idle most ticks).
	var show := firing and randf() < 0.8
	if show != _flash_on:
		_flash_on = show
		_flash.visible = show
	if show:
		_flash.scale = Vector3.ONE * randf_range(0.6, 1.25)
	_parked = target_torp == null and target_ship == null and aim_local == _stow and not _flash_on


func _update_gun(dt: float, xf: Transform3D, inv: Basis) -> void:
	firing = false
	if not module.functional() or ship.is_out():
		return
	_retarget -= dt
	if _retarget <= 0.0:
		_retarget = 0.15 + randf() * 0.1
		_choose_target(xf, inv)
	var has_torp := target_torp != null and target_torp.alive
	var has_ship := not has_torp and target_ship != null and not target_ship.is_out()
	var mp := _rig.muzzle_world() if has_torp or has_ship else Vector3.ZERO
	var want := Vector3.ZERO
	var dist := 0.0
	var in_range := false
	if has_torp:
		want = Ballistics.lead_dir(mp, ship.velocity, target_torp.position, target_torp.velocity, target_torp.accel_vec, MUZZLE)
		dist = mp.distance_to(target_torp.position)
		in_range = dist < RANGE_TORP
	elif has_ship:
		var ap := ship.pdc_aim(target_ship)
		want = Ballistics.lead_dir(mp, ship.velocity, ap, target_ship.velocity, target_ship.accel, MUZZLE)
		dist = mp.distance_to(ap)
		in_range = dist < RANGE_SHIP
	var desired := -_mount_basis.z
	if want != Vector3.ZERO:
		desired = Ballistics.clamp_to_cone(inv * want, normal, ARC_COS)
	if aim_local != desired:   # idle mounts rest at their stow direction
		aim_local = Ballistics.rotate_toward(aim_local, desired, TRAVERSE * module.efficiency() * dt)
		_rig.pose(aim_local)
	_cd -= dt
	if want == Vector3.ZERO or not in_range or ammo <= 0:
		_cd = maxf(_cd, 0.0)
		return
	var wd := xf.basis * aim_local
	if wd.angle_to(want) > 0.03:
		_cd = maxf(_cd, 0.0)
		return
	if _cd <= 0.0 and not _rig.line_clear(ship, aim_local, dist):
		# About to fire a burst, but our own hull is in the way (the lead
		# point is behind it, or we turned): hold fire, stop counting as
		# cover for this target so another mount takes it, and pick one this
		# mount can reach.
		_cd = maxf(_cd, 0.0)
		_retarget = minf(_retarget, 0.05)
		_masked_id = (target_torp if has_torp else target_ship).get_instance_id()
		_masked_until = ship.battle.time + MASK_MEMORY
		if has_torp and ship.pdc_assign.has(target_torp):
			ship.pdc_assign[target_torp] = maxi(0, ship.pdc_assign[target_torp] - 1)
		return
	firing = true
	ship.reveal(Ship.REVEAL_PDC)
	var spread := SPREAD * float(ship.def.tech.pdc_spread) * (2.0 - module.efficiency()) * (1.0 + (1.0 - ship.sensor_quality()) * 2.0)
	while _cd <= 0.0 and ammo > 0:
		_cd += INTERVAL
		ammo -= 1
		var d := Ballistics.perturb(wd, spread)
		ship.battle.projectiles.spawn_pdc(mp + d * 2.0, ship.velocity + d * MUZZLE, ship, target_torp)


func _choose_target(xf: Transform3D, inv: Basis) -> void:
	target_torp = null
	target_ship = null
	var mp := xf * mount_pos
	var skip: Array[int] = []
	if ship.battle.time < _masked_until:
		skip.append(_masked_id)
	# The most urgent torpedo (discounted by the mounts already on it) this
	# mount can actually shoot: its line of fire toward the torpedo, and
	# toward the lead point the burst goes to, must clear our own hull. If
	# the best one's lead line is masked, the runner-up gets one chance.
	for attempt in 2:
		var t := _best_torp(mp, inv, skip)
		if t == null or _lead_clear(mp, inv, t):
			target_torp = t
			break
		skip.append(t.get_instance_id())
	if target_torp != null:
		ship.pdc_assign[target_torp] = ship.pdc_assign.get(target_torp, 0) + 1
		return
	if not ship.pdc_offensive:
		return
	var best_d := RANGE_SHIP
	for s in ship.close_enemies:
		var o: Ship = s
		if o.is_out() or (not skip.is_empty() and skip.has(o.get_instance_id())):
			continue
		var rel := o.position - mp
		var d := rel.length() - o.radius * 0.5
		if d < best_d:
			var ld := inv * rel.normalized()
			if ld.dot(normal) >= ARC_COS and _rig.line_clear(ship, ld, rel.length()):
				best_d = d
				target_ship = o


## Best-scored live threat in range and arc with a clear line toward it,
## passing over the instance ids in `skip`.
func _best_torp(mp: Vector3, inv: Basis, skip: Array[int]) -> Torpedo:
	var best: Torpedo = null
	var best_score := INF
	for th in ship.threats:
		var t: Torpedo = th[1]
		if not t.alive or (not skip.is_empty() and skip.has(t.get_instance_id())):
			continue
		var rel := t.position - mp
		if rel.length() > RANGE_TORP * 1.3:
			continue
		var ld := inv * rel.normalized()
		if ld.dot(normal) < ARC_COS:
			continue
		var n: int = ship.pdc_assign.get(t, 0)
		var score: float = th[0] + n * 1.5
		if score < best_score and _rig.line_clear(ship, ld, rel.length()):
			best_score = score
			best = t
	return best


## Whether this mount can fire on torpedo `t`'s lead point: inside its arc
## and clear of our own hull (no solution yet: nothing to mask).
func _lead_clear(mp: Vector3, inv: Basis, t: Torpedo) -> bool:
	var lead := Ballistics.lead_dir(mp, ship.velocity, t.position, t.velocity, t.accel_vec, MUZZLE)
	if lead == Vector3.ZERO:
		return true
	var ld := inv * lead
	return ld.dot(normal) >= ARC_COS and _rig.line_clear(ship, ld, mp.distance_to(t.position))
