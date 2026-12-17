class_name Railgun
extends RefCounted
## Railgun: either keel-mounted (fixed along the bow with a tiny gimbal, the
## ship must point at the target) or a heavy traversing turret.

const KEEL_GIMBAL := 0.045       # rad (~2.6°) of fine-aim for keel guns
const TURRET_ARC_COS := -0.1     # turrets cover slightly more than their hemisphere
const TURRET_TRAVERSE := 0.4     # rad/s
const COAST_G := 0.05            # drive thrust that locks a coast-only turret

var ship: Ship
var kind: String
var mount_pos: Vector3
var normal: Vector3
var module: ShipModule
var mount_section := -1
var pen: float
var dmg: float
var muzzle_speed: float
var reload: float
var max_range: float
var charge := 1.0
var aim_local := Vector3.FORWARD
var cmd_dir := Vector3.ZERO:      # desired world direction, ZERO = stow
	set(v):
		if cmd_dir != v:
			cmd_dir = v
			_rg_dirty_mask |= 8
var coast_only := false          # can't traverse under thrust (underpowered mounts)
var superweapon := false         # Laconian Magnetar Axial Magnetic Field Projector
var _rig: TurretRig
var _mount_basis := Basis.IDENTITY
var _stow := Vector3.FORWARD
var _last_posed := Vector3.ZERO
var _pose_dirty_vis := false
var _is_turret := false
var _inv_reload := 0.25
var _rg_id := -1
var _rg_dirty_mask := 0
var _rg_queued := false
var shots := 0


func setup(p_ship: Ship, d: Dictionary) -> void:
	ship = p_ship
	kind = d.kind
	_is_turret = kind == "turret"
	mount_pos = d.pos
	normal = d.normal
	module = ship.mod[d.module]
	pen = d.pen
	dmg = d.dmg
	muzzle_speed = d.muzzle
	reload = d.reload
	_inv_reload = 1.0 / maxf(reload, 1e-4)
	max_range = d.range
	superweapon = bool(d.get("superweapon", false))
	charge = randf_range(0.6, 1.0)
	if _is_turret:
		_rig = TurretRig.new("rail", ship.def.livery, mount_pos, normal, d.scale)
		coast_only = ship.def.get("turrets_coast_only", false)
		ship.add_child(_rig.yaw)
		_mount_basis = ShipBuilder.mount_basis(normal)
		aim_local = -_mount_basis.z
		_stow = aim_local


## Scene nodes of a turret mount (null for a keel gun).
func rig() -> TurretRig:
	return _rig


func operational() -> bool:
	if not (module.functional() and ship.alive and not ship.derelict and ship.has_reactor_power(mount_section)):
		return false
	if superweapon and ship.class_id == "magnetar":
		return ship.has_reactor_power(1) and ship.has_reactor_power(2)
	return true


## A coast-only turret is frozen on its bearing while the drive is lit.
func slew_locked() -> bool:
	return coast_only and ship.drive_g > COAST_G


func ready_to_fire() -> bool:
	return charge >= 1.0 and operational() and ship.weapons_station_factor() > 0.0


static func update_all(guns: Array[Railgun], dt: float, gb: Basis, inv_gb := Basis.IDENTITY, parallel := false) -> void:
	if guns.is_empty():
		return
	var sh := guns[0].ship
	if not sh.alive or sh.derelict:
		return
	var p := sh._kin_power if sh._kin_cache_tick >= 0 else sh.power()
	var gf := sh.crew_sys._gunner_factor if (p > 0.0 and sh.crew_sys != null) else (sh.weapons_station_factor() if p > 0.0 else 0.0)
	var have_inv := inv_gb != Basis.IDENTITY
	var pose_vis := sh.lod_near
	var is_pl := sh.is_player
	var dg := sh.drive_g
	var intact_bus := sh.structure != null and sh.structure.attached == sh._full_mask
	var all_keel_charged := true
	for r in guns:
		var powered := p > 0.0 and (intact_bus or sh.has_reactor_power(r.mount_section))
		if not powered:
			if r.charge > 0.0:
				r.charge = maxf(0.0, r.charge - dt * 0.5)
				all_keel_charged = false
			continue
		var charging := r.charge < 1.0
		if not r._is_turret and not charging:
			continue
		all_keel_charged = false
		var moving := r._is_turret and not (r.coast_only and dg > COAST_G) and (r.cmd_dir != Vector3.ZERO or r.aim_local != r._stow)
		if not charging and not moving:
			continue
		var eff := r.module.efficiency()
		if eff <= 0.0:
			continue
		if charging:
			if gf > 0.0:
				r.charge = minf(1.0, r.charge + dt * r._inv_reload * p * eff * (0.5 + 0.5 * gf))
				if r.charge >= Effects.RAIL_ARC_CHARGE and pose_vis:
					if parallel:
						sh._pending_rail_arcs.append(r)
					else:
						sh.battle.effects.rail_charging(r)
		if moving:
			var desired := r._stow
			if r.cmd_dir != Vector3.ZERO:
				if not have_inv:
					inv_gb = gb.transposed()
					have_inv = true
				desired = Ballistics.clamp_to_cone(inv_gb * r.cmd_dir, r.normal, TURRET_ARC_COS)
			if r.aim_local != desired:
				if r.aim_local.dot(desired) > 0.9999999:
					r.aim_local = desired
				else:
					r.aim_local = Ballistics.rotate_toward(r.aim_local, desired, TURRET_TRAVERSE * eff * dt)
				if pose_vis and (is_pl or r.aim_local == r._stow or r.aim_local.dot(r._last_posed) < 0.999975):
					if parallel:
						r._pose_dirty_vis = true
					else:
						r._last_posed = r.aim_local
						r._rig.pose(r.aim_local)
	sh._rails_idle = all_keel_charged


func commit_visuals() -> void:
	if _pose_dirty_vis and _rig != null:
		_pose_dirty_vis = false
		_last_posed = aim_local
		_rig.pose(aim_local)


func update(dt: float) -> void:
	if not operational():
		return
	if charge < 1.0:
		var p := ship.power()
		var gf := ship.weapons_station_factor() if p > 0.0 else 0.0
		if p > 0.0 and gf > 0.0:
			charge = minf(1.0, charge + dt * _inv_reload * p * module.efficiency() * (0.5 + 0.5 * gf))
			if charge >= Effects.RAIL_ARC_CHARGE:
				ship.battle.effects.rail_charging(self)
	if _is_turret and not slew_locked():
		var desired := _stow
		if cmd_dir != Vector3.ZERO:
			desired = Ballistics.clamp_to_cone(ship.global_basis.transposed() * cmd_dir, normal, TURRET_ARC_COS)
		if aim_local != desired:
			aim_local = Ballistics.rotate_toward(aim_local, desired, TURRET_TRAVERSE * module.efficiency() * dt)
			if ship.lod_near:
				_rig.pose(aim_local)


## Length of the gun's rails: the turret barrel, or the run of the keel
## behind a keel gun's muzzle.
func barrel_length() -> float:
	return _rig.barrel_length() if _rig else ship.length * 0.08


func world_dir() -> Vector3:
	return ship.sim_basis * aim_local


func muzzle_world() -> Vector3:
	if _rig:
		return ship.sim_pos + ship.sim_basis * _rig.muzzle_local(aim_local)
	return ship.sim_pos + ship.sim_basis * mount_pos


## Whether a turret can engage a target `reach` away along a unit direction
## already in ship space (callers testing many directions transform them all
## with one inverse basis): inside its arc, and its line of fire clears our
## own hull.
func turret_can_engage(local_dir: Vector3, reach := INF) -> bool:
	return local_dir.dot(normal) >= TURRET_ARC_COS and _rig.line_clear(ship, local_dir, reach)


## Whether a shot along the barrel's current line would clear our own hull
## (keel guns fire straight off the bow).
func aim_clear() -> bool:
	return _rig == null or _rig.line_clear(ship, aim_local, INF)


## Angle between where the gun (incl. gimbal) points and `dir`.
func aim_error(dir: Vector3) -> float:
	var e := world_dir().angle_to(dir)
	if kind == "keel":
		return maxf(0.0, e - KEEL_GIMBAL)
	return e


func fire(desired_dir := Vector3.ZERO, extra_sigma := 0.0) -> bool:
	if not ready_to_fire() or not aim_clear():
		return false
	if ship.battle != null and ship.battle._batch != null and ship.battle._batch.fleet_pose_valid:
		ship.battle._batch.sync_ship_pose(ship)
	var dir := world_dir()
	if desired_dir != Vector3.ZERO and aim_error(desired_dir) < 0.002:
		dir = desired_dir
	var sigma := 0.00015 * float(ship.def.tech.rail_spread) * (1.0 + (1.0 - ship.sensor_quality()) * 5.0) / maxf(ship.weapons_station_factor(), 0.3)
	sigma += (1.0 - module.efficiency()) * 0.0006 + maxf(0.0, extra_sigma)
	dir = Ballistics.perturb(dir, sigma)
	var mp := muzzle_world()
	ship.battle.projectiles.spawn_rail(mp, ship.velocity + dir * muzzle_speed, ship, pen, dmg, superweapon)
	ship.battle.effects.rail_fire(self)
	ship.battle.play_sound("railgun", mp, ship.is_player)
	if superweapon:
		ship.battle.play_sound("explosion_large", mp, ship.is_player)
	if ship.is_player:
		ship.battle.controller.add_shake(0.65 if superweapon else 0.25)
	charge = 0.0
	ship._rails_idle = false
	_rg_dirty_mask |= 2
	if _rg_id >= 0 and ship.battle != null and ship.battle._batch != null:
		ship.battle._batch.mark_rail_dirty(self)
	shots += 1
	ship.reveal()
	return true
