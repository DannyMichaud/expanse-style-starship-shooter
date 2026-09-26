class_name PDC
extends RefCounted
## Point-defense cannon: automatic turret that engages incoming torpedoes by
## threat priority, and enemy ships at close range when set offensive.

const ARC_COS := -0.2
const TRAVERSE := 3.2            # rad/s
const INTERVAL := 0.05           # one simulated burst packet every 50 ms
const MUZZLE := 1500.0
const RANGE_TORP := 6000.0
const RANGE_SHIP := 3500.0
const PEN := 65.0
const DMG := 9.0
const SPREAD := 0.0022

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

static var _flash_mat: Material


func setup(p_ship: Ship, d: Dictionary) -> void:
	ship = p_ship
	mount_pos = d.pos
	normal = d.normal
	module = ship.mod[d.module]
	var scale: float = d.scale
	_rig = TurretRig.new("pdc", ship.faction, mount_pos, normal, scale)
	ship.add_child(_rig.yaw)
	_mount_basis = ShipBuilder.mount_basis(normal)
	aim_local = -_mount_basis.z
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


func update(dt: float) -> void:
	_update_gun(dt)
	# Flickering muzzle flash while the mount is firing (the node is only
	# touched when that changes: most mounts sit idle most ticks).
	var show := firing and randf() < 0.8
	if show != _flash_on:
		_flash_on = show
		_flash.visible = show
	if show:
		_flash.scale = Vector3.ONE * randf_range(0.6, 1.25)


func _update_gun(dt: float) -> void:
	firing = false
	if not module.functional() or ship.is_out():
		return
	_retarget -= dt
	if _retarget <= 0.0:
		_retarget = 0.15 + randf() * 0.1
		_choose_target()
	var has_torp := target_torp != null and target_torp.alive
	var has_ship := not has_torp and target_ship != null and not target_ship.is_out()
	var mp := _rig.muzzle_world() if has_torp or has_ship else Vector3.ZERO
	var want := Vector3.ZERO
	var in_range := false
	if has_torp:
		want = Ballistics.lead_dir(mp, ship.velocity, target_torp.position, target_torp.velocity, target_torp.accel_vec, MUZZLE)
		in_range = mp.distance_to(target_torp.position) < RANGE_TORP
	elif has_ship:
		want = Ballistics.lead_dir(mp, ship.velocity, target_ship.position, target_ship.velocity, target_ship.accel, MUZZLE)
		in_range = mp.distance_to(target_ship.position) < RANGE_SHIP
	var desired := -_mount_basis.z
	if want != Vector3.ZERO:
		desired = Ballistics.clamp_to_cone(ship.global_basis.inverse() * want, normal, ARC_COS)
	if aim_local != desired:   # idle mounts rest at their stow direction
		aim_local = Ballistics.rotate_toward(aim_local, desired, TRAVERSE * module.efficiency() * dt)
		_rig.pose(aim_local)
	_cd -= dt
	if want == Vector3.ZERO or not in_range or ammo <= 0:
		_cd = maxf(_cd, 0.0)
		return
	var wd := ship.global_basis * aim_local
	if wd.angle_to(want) > 0.03:
		_cd = maxf(_cd, 0.0)
		return
	firing = true
	var spread := SPREAD * (2.0 - module.efficiency()) * (1.0 + (1.0 - ship.sensor_quality()) * 2.0)
	while _cd <= 0.0 and ammo > 0:
		_cd += INTERVAL
		ammo -= 1
		var d := Ballistics.perturb(wd, spread)
		ship.battle.projectiles.spawn_pdc(mp + d * 2.0, ship.velocity + d * MUZZLE, ship, target_torp)


func _choose_target() -> void:
	target_torp = null
	target_ship = null
	var best_score := INF
	var mp := ship.global_transform * mount_pos
	var inv := ship.global_basis.inverse()
	for th in ship.threats:
		var t: Torpedo = th[1]
		if not t.alive:
			continue
		var rel := t.position - mp
		if rel.length() > RANGE_TORP * 1.3:
			continue
		if (inv * rel.normalized()).dot(normal) < ARC_COS:
			continue
		var n: int = ship.pdc_assign.get(t, 0)
		var score: float = th[0] + n * 1.5
		if score < best_score:
			best_score = score
			target_torp = t
	if target_torp != null:
		ship.pdc_assign[target_torp] = ship.pdc_assign.get(target_torp, 0) + 1
		return
	if not ship.pdc_offensive:
		return
	var best_d := RANGE_SHIP
	for s in ship.close_enemies:
		var o: Ship = s
		if o.is_out():
			continue
		var rel := o.position - mp
		var d := rel.length() - o.radius * 0.5
		if d < best_d and (inv * rel.normalized()).dot(normal) >= ARC_COS:
			best_d = d
			target_ship = o
