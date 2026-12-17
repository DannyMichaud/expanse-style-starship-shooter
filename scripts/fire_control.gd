class_name FireControl
extends RefCounted
## Weapons fire-control, trigger queueing, subsystem priority targeting,
## torpedo salvo telemetry, and smart targeting helpers for the player ship.
##
## All hot-path state lives in preallocated dictionaries/packed arrays so
## `update()` performs zero per-frame heap allocations.

enum RailMode { ASSIST, AUTO_TRACK, MANUAL }
const RAIL_MODE_LABELS: PackedStringArray = ["ASSIST", "AUTO-TRACK", "MANUAL"]
const RAIL_MODE_SHORT: PackedStringArray = ["AST", "TRK", "MAN"]

enum PrimaryWeapon { RAIL, TORP, PDC }
const PRIMARY_WEAPON_LABELS: PackedStringArray = ["RAILGUN", "TORPEDO", "PDC MANUAL"]
const PRIMARY_WEAPON_SHORT: PackedStringArray = ["RAIL", "TORP", "PDC"]

const SUBSYSTEMS: PackedStringArray = ["auto", "reactor", "drive", "weapons", "cic", "bow", "midship", "aft", "joints"]
const SUBSYSTEM_LABELS: Dictionary = {
	"auto": "AUTO",
	"reactor": "REACTOR",
	"drive": "DRIVE",
	"weapons": "WEAPONS",
	"cic": "CIC",
	"bow": "BOW",
	"midship": "MIDSHIP",
	"aft": "AFT",
	"joints": "JOINTS",
	"custom": "PINNED",
}
const SUBSYSTEM_HINTS: Dictionary = {
	"auto": "center mass / weak points",
	"reactor": "power & containment",
	"drive": "main propulsion",
	"weapons": "railguns, magazines & PDCs",
	"cic": "command & sensors",
	"bow": "forward prow & keel",
	"midship": "central hull section",
	"aft": "rear engineering block",
	"joints": "weakest structural seam",
	"custom": "pinned 3D hull point",
}

const SALVO_PRESETS: PackedInt32Array = [2, 4, 0]   # 0 = MAX (all tubes, min 2)
const SALVO_LABELS: PackedStringArray = ["2", "4", "MAX"]
const TORP_MAX_RANGE := 55000.0
const TORP_TUBE_RELOAD := 2.5
const TRIGGER_BUFFER_SEC := 0.18
const RAIL_TOL_TURRET := 0.004
const RAIL_TOL_KEEL := 0.002
const RAIL_SNAP_TURRET := 0.05
const SENSOR_SUBSYS_MIN := 0.35
const RAD_TO_DEG := 57.29577951308232

var rail_mode: int = RailMode.ASSIST
var primary_weapon: int = PrimaryWeapon.RAIL
var torp_lmb_salvo: bool = false
var _auto_weapon_inited: bool = false
var salvo_mode: int = 2   # default to MAX tubes
var rail_armed: bool = false
var _trigger_buffer: float = 0.0
var _was_locked: bool = false
var _last_lock_sfx_t: float = -10.0
var _last_warn_sfx_t: float = -10.0
var _cached_charge_pct: int = -1
var _cached_charge_str: String = "CHARGING 0%"
var _tube_progress: PackedFloat32Array = PackedFloat32Array()

## Preallocated live fire-control telemetry (mutated in-place every physics tick).
var status: Dictionary = {}

## Preallocated locked-target combat intel (mutated in-place by target_intel()).
var intel: Dictionary = {}

## Reusable scratch tables for threat-lock scoring (only touched on keypress).
var _threat_torps: Dictionary = {}
var _threat_eta: Dictionary = {}


func _init() -> void:
	status = {
		# Active LMB weapon selection
		"primary_weapon": PrimaryWeapon.RAIL,
		"primary_weapon_label": "RAILGUN",
		"primary_weapon_short": "RAIL",
		"torp_lmb_salvo": false,
		# Railguns
		"rail_mode": RailMode.ASSIST,
		"rail_mode_label": "ASSIST",
		"rail_mode_short": "AST",
		"rail_status": "OFFLINE",
		"rail_block_reason": "",
		"rail_blocked": false,
		"rail_armed": false,
		"rail_ready": 0,
		"rail_ok": 0,
		"rail_total": 0,
		"rail_charge": 0.0,
		"rail_snapped": false,
		"rail_aligned": false,
		"rail_clear": true,
		"rail_slew_locked": false,
		"rail_in_range": true,
		"rail_tof": -1.0,
		"rail_align_deg": 0.0,
		"rail_dist_km": 0.0,
		"rail_max_km": 0.0,
		"rail_primary": null,
		"rail_lead_point": Vector3.INF,
		# Torpedoes
		"torp_left": 0,
		"torp_max": 0,
		"tubes_ready": 0,
		"tubes_total": 0,
		"tube_progress": _tube_progress,
		"torp_queued": 0,
		"torp_eta": -1.0,
		"torp_in_range": false,
		"salvo_size": 2,
		"salvo_label": "MAX",
		"torp_status": "OFFLINE",
		# PDCs
		"pdc_mode": Ship.PdcMode.NET_AUTO,
		"pdc_mode_label": "NET AUTO",
		"pdc_ok": 0,
		"pdc_total": 0,
		"pdc_ammo": 0,
		"pdc_manual_arcs": 0,
		"pdc_manual_fire": false,
		"pdc_manual_override": false,
		"pdc_manual_snap": false,
		"pdc_net_linked": false,
		"pdc_net_cmd": "",
		"pdc_net_policy": "",
		# Subsystem priority
		"subsys_id": "auto",
		"subsys_label": "AUTO",
		"subsys_active": false,
		"sensors_degraded": false,
		"helm_slaved": false,
		# Target summary
		"has_target": false,
		"target_dist_km": 0.0,
		"target_closing": 0.0,
	}
	intel = {
		"has_target": false,
		"dist_km": 0.0,
		"closing": 0.0,
		"rail_ok": 0,
		"rail_total": 0,
		"pdc_ok": 0,
		"pdc_total": 0,
		"torp_left": 0,
		"rail_in_range": false,
		"torp_eta": -1.0,
		"subsys_id": "auto",
		"subsys_name": "AUTO",
		"subsys_hp_frac": -1.0,
		"subsys_active": false,
		"subsys_world_pos": Vector3.INF,
		"subsys_local_pos": Vector3.INF,
		"subsys_module": null,
		"sensors_degraded": false,
	}


func reset() -> void:
	rail_mode = RailMode.ASSIST
	primary_weapon = PrimaryWeapon.RAIL
	torp_lmb_salvo = false
	_auto_weapon_inited = false
	salvo_mode = 2
	rail_armed = false
	_trigger_buffer = 0.0
	_was_locked = false
	_last_lock_sfx_t = -10.0
	_last_warn_sfx_t = -10.0
	_cached_charge_pct = -1
	_cached_charge_str = "CHARGING 0%"
	_tube_progress.clear()
	_reset_status()
	_reset_intel()


# --- Input -------------------------------------------------------------------

func handle_input(ev: InputEvent, ctl: PlayerController, ship: Ship, battle: Node) -> bool:
	if battle == null:
		return false
	var hud: Hud = battle.hud as Hud
	if InputMap.has_action("fire_railgun") and ev.is_action_pressed("fire_railgun"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or (ctl != null and ctl.test_mode):
			if primary_weapon == PrimaryWeapon.TORP and ship != null and not ship.is_out():
				_ensure_torpedo_target(ctl, ship, battle, hud)
				if Net.is_client():
					if not _torpedo_ready(ship, hud):
						_play_ui_sfx(ship, "ui_warn", false, -2.0)
					else:
						var act := "torpedo_salvo" if torp_lmb_salvo else "launch_torpedo"
						if battle.sfx != null:
							battle.sfx.play("ui_lock", -2.5, 0.94 if torp_lmb_salvo else 1.08)
						var tid := ship.target.net_id if (ship.target != null and is_instance_valid(ship.target)) else 0
						Net.send_action_to_server(act, tid)
				elif torp_lmb_salvo:
					launch_salvo(ship, hud)
				else:
					launch_single(ship, hud)
				return true
			if primary_weapon == PrimaryWeapon.PDC:
				return false
			_trigger_buffer = TRIGGER_BUFFER_SEC
			var manual_pdc_active: bool = ship != null and (ship.pdc_mode == Ship.PdcMode.MANUAL or ship.pdc_manual_override) and ship.pdc_manual_arcs > 0
			if not manual_pdc_active and bool(status["rail_blocked"]) and str(status["rail_status"]) != "ARMED · SLEWING":
				var now_t: float = float(battle.time)
				if now_t - _last_warn_sfx_t >= 0.45:
					_last_warn_sfx_t = now_t
					_play_ui_sfx(ship, "ui_warn", false, -3.0)
		return false
	if ship == null:
		return false
	if InputMap.has_action("cycle_target") and ev.is_action_pressed("cycle_target"):
		cycle_target(ctl, ship, battle, hud)
		return true
	if ship.is_out():
		return false
	if InputMap.has_action("select_weapon_rail") and ev.is_action_pressed("select_weapon_rail"):
		set_primary_weapon(PrimaryWeapon.RAIL, ship, hud)
		return true
	if InputMap.has_action("select_weapon_torp") and ev.is_action_pressed("select_weapon_torp"):
		set_primary_weapon(PrimaryWeapon.TORP, ship, hud)
		return true
	if InputMap.has_action("select_weapon_pdc") and ev.is_action_pressed("select_weapon_pdc"):
		set_primary_weapon(PrimaryWeapon.PDC, ship, hud)
		return true
	if InputMap.has_action("rail_mode") and ev.is_action_pressed("rail_mode"):
		cycle_rail_mode(ship, hud)
		return true
	if InputMap.has_action("cycle_subsystem") and ev.is_action_pressed("cycle_subsystem"):
		cycle_subsystem(ship, hud)
		return true
	if InputMap.has_action("torpedo_salvo_size") and ev.is_action_pressed("torpedo_salvo_size"):
		cycle_salvo_size(ship, hud)
		return true
	if InputMap.has_action("launch_torpedo") and ev.is_action_pressed("launch_torpedo"):
		_ensure_torpedo_target(ctl, ship, battle, hud)
		if Net.is_client():
			if not _torpedo_ready(ship, hud):
				_play_ui_sfx(ship, "ui_warn", false, -2.0)
			else:
				if battle.sfx != null:
					battle.sfx.play("ui_lock", -3.0, 1.08)
				var tid := ship.target.net_id if (ship.target != null and is_instance_valid(ship.target)) else 0
				Net.send_action_to_server("launch_torpedo", tid)
		else:
			launch_single(ship, hud)
		return true
	if InputMap.has_action("torpedo_salvo") and ev.is_action_pressed("torpedo_salvo"):
		_ensure_torpedo_target(ctl, ship, battle, hud)
		if Net.is_client():
			if not _torpedo_ready(ship, hud):
				_play_ui_sfx(ship, "ui_warn", false, -2.0)
			else:
				if battle.sfx != null:
					battle.sfx.play("ui_lock", -2.0, 0.94)
				var tid := ship.target.net_id if (ship.target != null and is_instance_valid(ship.target)) else 0
				Net.send_action_to_server("torpedo_salvo", tid)
		else:
			launch_salvo(ship, hud)
		return true
	if InputMap.has_action("threat_target") and ev.is_action_pressed("threat_target"):
		lock_highest_threat(ship, battle, hud)
		return true
	if InputMap.has_action("nearest_target") and ev.is_action_pressed("nearest_target"):
		lock_nearest(ship, battle, hud)
		return true
	if InputMap.has_action("aim_target") and ev.is_action_pressed("aim_target"):
		lock_under_crosshair(ctl, ship, battle, hud)
		return true
	return false


# --- Per-Tick Update ---------------------------------------------------------

func update(dt: float, ctl: PlayerController, ship: Ship, battle: Node, mouse_ok: bool) -> void:
	if _trigger_buffer > 0.0:
		_trigger_buffer = maxf(0.0, _trigger_buffer - dt)
	if ship == null or ship.is_out():
		rail_armed = false
		_trigger_buffer = 0.0
		_reset_status()
		_reset_intel()
		return

	if not _auto_weapon_inited:
		_auto_weapon_inited = true
		if ship.railguns.is_empty():
			primary_weapon = PrimaryWeapon.TORP if not ship.tubes.is_empty() else PrimaryWeapon.PDC

	var tgt: Ship = ship.target
	var has_tgt: bool = tgt != null and not tgt.is_out()
	var sq: float = ship.sensor_quality()
	var degraded: bool = sq <= SENSOR_SUBSYS_MIN
	var sub_id: String = ship.target_subsystem
	var is_optical_area: bool = sub_id == "bow" or sub_id == "midship" or sub_id == "aft" or sub_id == "custom"
	var sub_mod: ShipModule = tgt.subsystem_module(sub_id) if (has_tgt and sub_id != "auto" and not is_optical_area and sub_id != "joints" and not degraded) else null
	var aim_pt: Vector3 = Vector3.ZERO
	var tgt_dist: float = 0.0
	var closing: float = 0.0
	if has_tgt:
		aim_pt = target_aim_point(ship, tgt)
		var rel: Vector3 = tgt.sim_pos - ship.sim_pos
		tgt_dist = rel.length()
		if tgt_dist > 1.0:
			closing = -((tgt.velocity - ship.velocity).dot(rel) / tgt_dist)

	var autopilot: bool = battle != null and bool(battle.player_autopilot)
	var firing_held: bool = not autopilot and mouse_ok and primary_weapon == PrimaryWeapon.RAIL and InputMap.has_action("fire_railgun") and Input.is_action_pressed("fire_railgun")
	rail_armed = firing_held or (not autopilot and mouse_ok and primary_weapon == PrimaryWeapon.RAIL and _trigger_buffer > 0.0)

	# 1. Railgun fire control, trigger queueing, and primary status selection.
	var aim_dir: Vector3 = _player_aim_dir(ctl, ship)
	var rg_total: int = ship.railguns.size()
	var rg_ok: int = 0
	var rg_ready: int = 0
	var primary: Railgun = null
	var primary_rank: int = -1
	var primary_err: float = INF
	var primary_want: Vector3 = aim_dir
	var primary_snapped: bool = false
	var primary_clear: bool = true
	var primary_slew_locked: bool = false
	var primary_lead_pt: Vector3 = Vector3.INF
	var primary_tof: float = -1.0
	var primary_dist: float = tgt_dist
	var fired_any: bool = false

	for i in rg_total:
		var r: Railgun = ship.railguns[i]
		var is_op: bool = r.operational()
		var is_rdy: bool = r.ready_to_fire()
		var is_locked: bool = r.slew_locked()
		var is_clear: bool = r.aim_clear()
		if is_op:
			rg_ok += 1
		if is_rdy:
			rg_ready += 1

		var mp: Vector3 = r.muzzle_world()
		var base_aim: Vector3 = aim_dir
		var want: Vector3 = base_aim
		var snapped: bool = false
		var r_tof: float = -1.0
		var r_lead_pt: Vector3 = Vector3.INF
		var r_dist: float = tgt_dist
		if has_tgt:
			var rp: Vector3 = aim_pt - mp
			r_dist = rp.length()
			var rv: Vector3 = tgt.velocity - ship.velocity
			var tt: float = Ballistics.intercept_time(rp, rv, tgt.accel, r.muzzle_speed)
			if tt >= 0.0:
				r_tof = tt
				var off: Vector3 = Ballistics.aim_offset(rp, rv, tgt.accel, tt)
				r_lead_pt = mp + off
				var off_len2: float = off.length_squared()
				if off_len2 > 1e-8:
					var ldir: Vector3 = off / sqrt(off_len2)
					if rail_mode == RailMode.AUTO_TRACK:
						if r.kind == "turret":
							want = ldir
							snapped = true
						elif base_aim.angle_to(ldir) < RAIL_SNAP_TURRET:
							want = ldir
							snapped = true
					elif rail_mode == RailMode.ASSIST:
						if base_aim.angle_to(ldir) < RAIL_SNAP_TURRET:
							want = ldir
							snapped = true
					# RailMode.MANUAL: zero snap assist — guns aim strictly along crosshair!

		if not autopilot:
			r.cmd_dir = want
		var err: float = r.aim_error(want)
		var tol: float = RAIL_TOL_TURRET if r.kind == "turret" else RAIL_TOL_KEEL
		if rail_armed and is_rdy and is_clear and err < tol:
			if r.fire(want):
				fired_any = true
				is_rdy = false
				rg_ready = maxi(0, rg_ready - 1)

		# Primary gun ranking: ready+clear+unlocked > ready+clear > ready > operational > offline.
		var rank: int = 0
		if is_rdy and is_clear and not is_locked:
			rank = 4
		elif is_rdy and is_clear:
			rank = 3
		elif is_rdy:
			rank = 2
		elif is_op:
			rank = 1
		var better: bool = false
		if primary == null or rank > primary_rank:
			better = true
		elif rank == primary_rank:
			if rank >= 2:
				better = err < primary_err
			else:
				better = r.charge > primary.charge
		if better:
			primary = r
			primary_rank = rank
			primary_err = err
			primary_want = want
			primary_snapped = snapped
			primary_clear = is_clear
			primary_slew_locked = is_locked
			primary_lead_pt = r_lead_pt
			primary_tof = r_tof
			primary_dist = r_dist

	if fired_any:
		_trigger_buffer = 0.0

	var rail_status_str: String = "OFFLINE"
	var rail_block_str: String = ""
	var rail_blocked: bool = false
	var rail_charge: float = 0.0
	var rail_aligned: bool = false
	var rail_in_range: bool = false
	var rail_align_deg: float = 0.0
	var rail_dist_km: float = primary_dist * 0.001 if has_tgt else 0.0
	var rail_max_km: float = 0.0

	if primary != null:
		rail_charge = clampf(primary.charge, 0.0, 1.0)
		rail_max_km = primary.max_range * 0.001
		rail_in_range = (not has_tgt) or (primary_dist <= primary.max_range)
		var ptol: float = RAIL_TOL_TURRET if primary.kind == "turret" else RAIL_TOL_KEEL
		rail_aligned = primary_err < ptol
		rail_align_deg = primary_err * RAD_TO_DEG
		var gunner_ok: bool = ship.weapons_station_factor() > 0.0
		if not primary.operational():
			rail_status_str = "OFFLINE"
			rail_block_str = "OFFLINE"
			rail_blocked = true
		elif not gunner_ok:
			rail_status_str = "CREW DOWN"
			rail_block_str = "CREW DOWN"
			rail_blocked = true
		elif primary_slew_locked and (not rail_aligned or primary.charge >= 1.0):
			rail_status_str = "THRUST LOCK"
			rail_block_str = "THRUST LOCK"
			rail_blocked = true
		elif primary.charge < 1.0:
			var pct: int = clampi(int(rail_charge * 100.0), 0, 99)
			if pct != _cached_charge_pct:
				_cached_charge_pct = pct
				_cached_charge_str = "CHARGING %d%%" % pct
			rail_status_str = _cached_charge_str
			rail_block_str = _cached_charge_str
			rail_blocked = true
		elif not primary_clear:
			rail_status_str = "HULL MASKED"
			rail_block_str = "HULL MASKED"
			rail_blocked = true
		elif has_tgt and not rail_in_range:
			rail_status_str = "OUT OF RANGE"
			rail_block_str = "OUT OF RANGE"
			rail_blocked = false
		elif rail_armed and not rail_aligned:
			rail_status_str = "ARMED · SLEWING"
			rail_block_str = "ARMED · SLEWING"
			rail_blocked = true
		elif primary_snapped and rail_aligned:
			rail_status_str = "LOCKED"
		else:
			rail_status_str = "READY"
	else:
		rail_block_str = "OFFLINE"
		rail_blocked = true

	var now_locked: bool = rail_status_str == "LOCKED"
	if now_locked and not _was_locked and not autopilot and battle != null:
		var now_t: float = float(battle.time)
		if now_t - _last_lock_sfx_t >= 1.2:
			_last_lock_sfx_t = now_t
			_play_ui_sfx(ship, "ui_lock", false, -4.0)
	_was_locked = now_locked

	# 2. Manual PDC aiming/firing: active in MANUAL mode, when PDC is selected
	#    as the active LMB weapon, or when holding Z (fire_pdc) in ANY PDC mode.
	if not autopilot:
		var fire_pdc_held: bool = InputMap.has_action("fire_pdc") and Input.is_action_pressed("fire_pdc")
		var lmb_pdc_mode: bool = primary_weapon == PrimaryWeapon.PDC
		var lmb_pdc_held: bool = lmb_pdc_mode and mouse_ok and InputMap.has_action("fire_railgun") and Input.is_action_pressed("fire_railgun")
		ship.pdc_manual_override = (fire_pdc_held or lmb_pdc_held) and ship.pdc_mode != Ship.PdcMode.MANUAL
		if not Net.is_client():
			if ship.pdc_mode == Ship.PdcMode.MANUAL or ship.pdc_manual_override or lmb_pdc_mode:
				update_manual_pdc(ctl, ship, battle, mouse_ok)
			else:
				ship.pdc_manual_fire = false
				ship.pdc_manual_snap = false
				ship.pdc_manual_torp = null
				ship.pdc_manual_ship = null
				ship.pdc_manual_arcs = 0
	else:
		ship.pdc_manual_override = false
		if not Net.is_client():
			ship.pdc_manual_fire = false

	# 3. Torpedo fire-control & tube telemetry.
	var tubes_total: int = ship.tubes.size()
	if _tube_progress.size() != tubes_total:
		_tube_progress.resize(tubes_total)
	var tubes_ready: int = 0
	var inv_reload: float = 1.0 / TORP_TUBE_RELOAD
	for ti in tubes_total:
		var cd: float = ship.tube_cd[ti]
		if cd <= 0.0:
			tubes_ready += 1
			_tube_progress[ti] = 1.0
		else:
			_tube_progress[ti] = clampf(1.0 - cd * inv_reload, 0.0, 0.999)

	var cur_salvo: int = resolved_salvo_size(ship)
	var torp_eta: float = estimate_torpedo_eta(tgt_dist, closing) if has_tgt else -1.0
	var torp_in_range: bool = has_tgt and tgt_dist < TORP_MAX_RANGE
	var torp_status_str: String = "READY"
	if tubes_total <= 0:
		torp_status_str = "NO TUBES"
	elif ship.power() <= 0.0:
		torp_status_str = "NO POWER"
	elif ship.weapons_station_factor() <= 0.0:
		torp_status_str = "CREW DOWN"
	elif not _has_functional_magazine(ship):
		torp_status_str = "MAG OUT"
	elif ship.torpedoes_left <= 0:
		torp_status_str = "EMPTY"
	elif not has_tgt:
		torp_status_str = "NO TARGET"
	elif tubes_ready <= 0:
		torp_status_str = "RELOADING"
	else:
		torp_status_str = "READY"

	# 4. PDC readiness & network telemetry.
	var pdc_total: int = ship.pdcs.size()
	var pdc_ok: int = 0
	var pdc_ammo: int = 0
	for pi in pdc_total:
		var p: PDC = ship.pdcs[pi]
		pdc_ammo += p.ammo
		if p.module.functional() and p.ammo > 0 and ship.has_reactor_power(p.mount_section):
			pdc_ok += 1
	var net_cl: PdcNetwork.Cluster = ship.pdc_net_node
	var net_linked: bool = net_cl != null
	var net_cmd: String = ""
	var net_pol: String = ""
	if net_linked:
		net_cmd = PdcNetwork.short_name(net_cl.cmd_ship)
		if net_cl.custom_vip != null:
			net_pol = "VIP"
		elif net_cl.cover_policy != "auto":
			net_pol = net_cl.policy_short()

	# 5. Write preallocated status dictionary in-place.
	status["primary_weapon"] = primary_weapon
	status["primary_weapon_label"] = PRIMARY_WEAPON_LABELS[primary_weapon]
	status["primary_weapon_short"] = PRIMARY_WEAPON_SHORT[primary_weapon]
	status["torp_lmb_salvo"] = torp_lmb_salvo
	status["rail_mode"] = rail_mode
	status["rail_mode_label"] = RAIL_MODE_LABELS[rail_mode]
	status["rail_mode_short"] = RAIL_MODE_SHORT[rail_mode]
	status["rail_status"] = rail_status_str
	status["rail_block_reason"] = rail_block_str
	status["rail_blocked"] = rail_blocked
	status["rail_armed"] = rail_armed
	status["rail_ready"] = rg_ready
	status["rail_ok"] = rg_ok
	status["rail_total"] = rg_total
	status["rail_charge"] = rail_charge
	status["rail_snapped"] = primary_snapped
	status["rail_aligned"] = rail_aligned
	status["rail_clear"] = primary_clear
	status["rail_slew_locked"] = primary_slew_locked
	status["rail_in_range"] = rail_in_range
	status["rail_tof"] = primary_tof
	status["rail_align_deg"] = rail_align_deg
	status["rail_dist_km"] = rail_dist_km
	status["rail_max_km"] = rail_max_km
	status["rail_primary"] = primary
	status["rail_lead_point"] = primary_lead_pt

	status["torp_left"] = ship.torpedoes_left
	status["torp_max"] = ship.torpedoes_max
	status["tubes_ready"] = tubes_ready
	status["tubes_total"] = tubes_total
	status["tube_progress"] = _tube_progress
	status["torp_queued"] = ship.torp_queue.size()
	status["torp_eta"] = torp_eta
	status["torp_in_range"] = torp_in_range
	status["salvo_size"] = cur_salvo
	status["salvo_label"] = SALVO_LABELS[salvo_mode]
	status["torp_status"] = torp_status_str

	status["pdc_mode"] = ship.pdc_mode
	status["pdc_mode_label"] = Ship.PDC_MODE_LABEL[clampi(ship.pdc_mode, 0, Ship.PDC_MODE_LABEL.size() - 1)]
	status["pdc_ok"] = pdc_ok
	status["pdc_total"] = pdc_total
	status["pdc_ammo"] = pdc_ammo
	status["pdc_manual_arcs"] = ship.pdc_manual_arcs
	status["pdc_manual_fire"] = ship.pdc_manual_fire
	status["pdc_manual_override"] = ship.pdc_manual_override
	status["pdc_manual_snap"] = ship.pdc_manual_snap
	status["pdc_net_linked"] = net_linked
	status["pdc_net_cmd"] = net_cmd
	status["pdc_net_policy"] = net_pol

	status["subsys_id"] = sub_id
	status["subsys_label"] = ship.target_aim_label if (sub_id == "custom" and not ship.target_aim_label.is_empty()) else SUBSYSTEM_LABELS.get(sub_id, "AUTO")
	status["subsys_active"] = sub_id != "auto" and ((is_optical_area and sq > 0.05) or (not degraded and (sub_mod != null or sub_id == "joints")))
	status["sensors_degraded"] = degraded
	status["helm_slaved"] = ship.is_helm_slaved_weapons()

	status["has_target"] = has_tgt
	status["target_dist_km"] = tgt_dist * 0.001
	status["target_closing"] = closing

	# 6. Refresh target_intel in-place for HUD Target Panel (reuse already-found sub_mod).
	target_intel(ship, tgt)


# --- Railgun & Manual PDC Aim Helpers ----------------------------------------

## World-space aim point on `tgt` honoring `ship.target_subsystem` & pinned areas.
static func target_aim_point(ship: Ship, tgt: Ship) -> Vector3:
	if tgt == null:
		return Vector3.ZERO
	if ship == null or ship.target_subsystem == "auto":
		return tgt.aim_point()
	return tgt.aim_point_for(ship.target_subsystem, ship.sensor_quality(), ship.target_aim_local, ship.target_has_custom_aim)


## Aim direction for a railgun: honors RailMode (MANUAL = strict crosshair,
## AUTO_TRACK = turrets track target lead continuously, ASSIST = snap cone).
func aim_assist(r: Railgun, ctl: PlayerController, ship: Ship) -> Vector3:
	var aim: Vector3 = _player_aim_dir(ctl, ship)
	if rail_mode == RailMode.MANUAL:
		return aim
	var t: Ship = ship.target
	if t == null or t.is_out():
		return aim
	var ap: Vector3 = target_aim_point(ship, t)
	var lead: Vector3 = Ballistics.lead_dir(r.muzzle_world(), ship.velocity, ap, t.velocity, t.accel, r.muzzle_speed)
	if lead == Vector3.ZERO:
		return aim
	if rail_mode == RailMode.AUTO_TRACK and r.kind == "turret":
		return lead
	if aim.angle_to(lead) < RAIL_SNAP_TURRET:
		return lead
	return aim


## World-space railgun lead pip position (honoring selected subsystem).
func lead_point(r: Railgun, ship: Ship) -> Vector3:
	if r == null or ship == null:
		return Vector3.INF
	var t: Ship = ship.target
	if t == null or t.is_out():
		return Vector3.INF
	var mp: Vector3 = r.muzzle_world()
	var rp: Vector3 = target_aim_point(ship, t) - mp
	var rv: Vector3 = t.velocity - ship.velocity
	var tt: float = Ballistics.intercept_time(rp, rv, t.accel, r.muzzle_speed)
	if tt < 0.0:
		return Vector3.INF
	return mp + Ballistics.aim_offset(rp, rv, t.accel, tt)


func update_manual_pdc(ctl: PlayerController, ship: Ship, battle: Node, mouse_ok: bool) -> void:
	var aim: Vector3 = _player_aim_dir(ctl, ship)
	var cam_p: Vector3 = ctl.camera.global_position if (ctl != null and ctl.camera != null) else ship.position
	ship.pdc_manual_dir = aim
	ship.pdc_manual_torp = null
	ship.pdc_manual_ship = null
	ship.pdc_manual_snap = false
	ship.pdc_manual_point = cam_p + aim * 3000.0
	var fid: int = ship.faction_id
	var spos: Vector3 = ship.position
	var svel: Vector3 = ship.velocity
	# 1. Enemy torpedoes near crosshair or PDC lead pip.
	var best_t: Torpedo = null
	var best_ang: float = 0.14
	var best_lead: Vector3 = Vector3.ZERO
	var max_r2: float = (PDC.RANGE_TORP * 1.15) * (PDC.RANGE_TORP * 1.15)
	if battle != null:
		for t in battle.torpedoes:
			var tp: Torpedo = t
			if not tp.alive or tp.faction_id == fid:
				continue
			var rel_s: Vector3 = tp.position - spos
			if rel_s.length_squared() > max_r2:
				continue
			var lead: Vector3 = Ballistics.lead_dir(spos, svel, tp.position, tp.velocity, tp.accel_vec, PDC.MUZZLE)
			var rel_c: Vector3 = tp.position - cam_p
			var a_pos: float = aim.angle_to(rel_c.normalized()) if rel_c.length_squared() > 1.0 else PI
			var a_lead: float = aim.angle_to(lead) if lead != Vector3.ZERO else PI
			var ang: float = minf(a_pos, a_lead)
			if ang < best_ang:
				best_ang = ang
				best_t = tp
				best_lead = lead
	if best_t != null:
		ship.pdc_manual_torp = best_t
		if best_lead != Vector3.ZERO:
			var a_l: float = aim.angle_to(best_lead)
			ship.pdc_manual_snap = a_l < 0.06
			var rp: Vector3 = best_t.position - spos
			var rv: Vector3 = best_t.velocity - svel
			var tt: float = Ballistics.intercept_time(rp, rv, best_t.accel_vec, PDC.MUZZLE)
			if tt >= 0.0 and ship.pdc_manual_snap:
				ship.pdc_manual_point = spos + Ballistics.aim_offset(rp, rv, best_t.accel_vec, tt)
	else:
		# 2. Enemy ship under crosshair (locked target first, then any close hostile).
		#    Snap if crosshair is close to EITHER the PDC lead pip OR the ship's hull
		#    center from the chase camera (fixes close-range 3rd-person parallax misses).
		var ship_max_r2: float = (PDC.RANGE_SHIP * 1.35) * (PDC.RANGE_SHIP * 1.35)
		var cand: Ship = null
		var cand_ap: Vector3 = Vector3.ZERO
		var tgt: Ship = ship.target
		if tgt != null and not tgt.is_out() and tgt.faction_id != fid and not tgt.hidden:
			var ap: Vector3 = target_aim_point(ship, tgt)
			var d2: float = spos.distance_squared_to(ap)
			if d2 < ship_max_r2:
				var lead: Vector3 = Ballistics.lead_dir(spos, svel, ap, tgt.velocity, tgt.accel, PDC.MUZZLE)
				var rel_c: Vector3 = ap - cam_p
				var a_hull: float = aim.angle_to(rel_c.normalized()) if rel_c.length_squared() > 1.0 else PI
				var a_lead: float = aim.angle_to(lead) if lead != Vector3.ZERO else PI
				if a_lead < 0.11 or a_hull < 0.09:
					cand = tgt
					cand_ap = ap
				elif a_hull < 0.35:
					# Converge free-fire rays at the locked target's range plane.
					ship.pdc_manual_point = cam_p + aim * clampf(sqrt(d2), 200.0, 4000.0)
		if cand == null and battle != null:
			var best_ship_ang: float = 0.11
			for s in battle.ships:
				var e: Ship = s
				if e == ship or e.faction_id == fid or e.gone():
					continue
				var ap: Vector3 = e.aim_point()
				if spos.distance_squared_to(ap) >= ship_max_r2:
					continue
				var lead: Vector3 = Ballistics.lead_dir(spos, svel, ap, e.velocity, e.accel, PDC.MUZZLE)
				var rel_c: Vector3 = ap - cam_p
				var a_hull: float = aim.angle_to(rel_c.normalized()) if rel_c.length_squared() > 1.0 else PI
				var a_lead: float = aim.angle_to(lead) if lead != Vector3.ZERO else PI
				var ang: float = minf(a_lead, a_hull)
				if ang < best_ship_ang:
					best_ship_ang = ang
					cand = e
					cand_ap = ap
		if cand != null:
			ship.pdc_manual_ship = cand
			ship.pdc_manual_snap = true
			var rp: Vector3 = cand_ap - spos
			var rv: Vector3 = cand.velocity - svel
			var tt: float = Ballistics.intercept_time(rp, rv, cand.accel, PDC.MUZZLE)
			if tt >= 0.0:
				ship.pdc_manual_point = spos + Ballistics.aim_offset(rp, rv, cand.accel, tt)
			else:
				ship.pdc_manual_point = cand_ap
	var fire_pdc: bool = InputMap.has_action("fire_pdc") and Input.is_action_pressed("fire_pdc")
	var fire_rail: bool = InputMap.has_action("fire_railgun") and Input.is_action_pressed("fire_railgun")
	# Keyboard Z fires PDCs regardless of mouse pointer-lock state (critical on Web);
	# LMB fires PDCs when in explicit MANUAL mode OR when PDC is selected as active LMB weapon.
	ship.pdc_manual_fire = fire_pdc or (fire_rail and mouse_ok and (ship.pdc_mode == Ship.PdcMode.MANUAL or primary_weapon == PrimaryWeapon.PDC))


func pdc_lead_point(ship: Ship) -> Vector3:
	if ship == null or ship.is_out():
		return Vector3.INF
	var spos: Vector3 = ship.sim_pos
	var svel: Vector3 = ship.velocity
	var tp: Torpedo = ship.pdc_manual_torp
	if tp != null and tp.alive:
		var rp: Vector3 = tp.position - spos
		var rv: Vector3 = tp.velocity - svel
		var tt: float = Ballistics.intercept_time(rp, rv, tp.accel_vec, PDC.MUZZLE)
		if tt >= 0.0:
			return spos + Ballistics.aim_offset(rp, rv, tp.accel_vec, tt)
	var tgt: Ship = ship.pdc_manual_ship if (ship.pdc_manual_ship != null and not ship.pdc_manual_ship.is_out()) else ship.target
	if tgt != null and not tgt.is_out() and spos.distance_squared_to(tgt.sim_pos) < (PDC.RANGE_SHIP * 1.35) * (PDC.RANGE_SHIP * 1.35):
		var ap: Vector3 = target_aim_point(ship, tgt) if tgt == ship.target else tgt.aim_point()
		var rp: Vector3 = ap - spos
		var rv: Vector3 = tgt.velocity - svel
		var tt: float = Ballistics.intercept_time(rp, rv, tgt.accel, PDC.MUZZLE)
		if tt >= 0.0:
			return spos + Ballistics.aim_offset(rp, rv, tgt.accel, tt)
	return Vector3.INF


# --- Railgun Aim Mode & Area / Subsystem Priority Targeting ------------------

func set_primary_weapon(weapon: int, ship: Ship, hud: Hud) -> int:
	var w := clampi(weapon, 0, PRIMARY_WEAPON_LABELS.size() - 1)
	if ship != null:
		if w == PrimaryWeapon.RAIL and ship.railguns.is_empty():
			if hud != null:
				hud.flash("No railguns fitted on %s" % ship.ship_name)
			_play_ui_sfx(ship, "ui_warn", false, -3.0)
			return primary_weapon
		if w == PrimaryWeapon.TORP and ship.tubes.is_empty():
			if hud != null:
				hud.flash("No torpedo tubes fitted on %s" % ship.ship_name)
			_play_ui_sfx(ship, "ui_warn", false, -3.0)
			return primary_weapon
		if w == PrimaryWeapon.PDC and ship.pdcs.is_empty():
			if hud != null:
				hud.flash("No PDC mounts fitted on %s" % ship.ship_name)
			_play_ui_sfx(ship, "ui_warn", false, -3.0)
			return primary_weapon
	primary_weapon = w
	status["primary_weapon"] = primary_weapon
	status["primary_weapon_label"] = PRIMARY_WEAPON_LABELS[primary_weapon]
	status["primary_weapon_short"] = PRIMARY_WEAPON_SHORT[primary_weapon]
	if hud != null:
		match primary_weapon:
			PrimaryWeapon.RAIL:
				hud.flash("Active LMB Weapon: RAILGUN (%s)" % RAIL_MODE_LABELS[rail_mode])
			PrimaryWeapon.TORP:
				hud.flash("Active LMB Weapon: TORPEDO (%s)" % ("SALVO " + SALVO_LABELS[salvo_mode] if torp_lmb_salvo else "SINGLE"))
			PrimaryWeapon.PDC:
				hud.flash("Active LMB Weapon: PDC MANUAL (hold LMB to fire; auto-defense preserved when released)")
	_play_ui_sfx(ship, "ui_toggle", true)
	return primary_weapon


func set_rail_mode(mode: int, ship: Ship, hud: Hud) -> int:
	rail_mode = clampi(mode, 0, RAIL_MODE_LABELS.size() - 1)
	status["rail_mode"] = rail_mode
	status["rail_mode_label"] = RAIL_MODE_LABELS[rail_mode]
	status["rail_mode_short"] = RAIL_MODE_SHORT[rail_mode]
	if hud != null:
		match rail_mode:
			RailMode.ASSIST:
				hud.flash("Railguns: ASSIST — crosshair aim with lead-pip snap")
			RailMode.AUTO_TRACK:
				hud.flash("Railguns: AUTO-TRACK — turrets continuously track target area")
			RailMode.MANUAL:
				hud.flash("Railguns: MANUAL — zero aim-assist, fires strictly at crosshair")
	_play_ui_sfx(ship, "ui_toggle", true)
	return rail_mode


func cycle_rail_mode(ship: Ship, hud: Hud) -> int:
	return set_rail_mode((rail_mode + 1) % RAIL_MODE_LABELS.size(), ship, hud)


func set_subsystem(next_id: String, ship: Ship, hud: Hud) -> String:
	if ship == null or ship.is_out():
		return "auto"
	if not (next_id in SUBSYSTEMS):
		next_id = "auto"
	ship.target_has_custom_aim = false
	ship.target_aim_label = ""
	ship.target_subsystem = next_id
	status["subsys_id"] = next_id
	status["subsys_label"] = SUBSYSTEM_LABELS.get(next_id, "AUTO")
	if hud != null:
		var label: String = SUBSYSTEM_LABELS.get(next_id, "AUTO")
		var hint: String = SUBSYSTEM_HINTS.get(next_id, "")
		var is_opt: bool = next_id == "bow" or next_id == "midship" or next_id == "aft"
		var deg: String = " [SENSORS DEGRADED]" if (next_id != "auto" and not is_opt and ship.sensor_quality() <= SENSOR_SUBSYS_MIN) else ""
		hud.flash("Target area: %s (%s)%s" % [label, hint, deg])
	_play_ui_sfx(ship, "ui_toggle", true)
	return next_id


func cycle_subsystem(ship: Ship, hud: Hud) -> String:
	if ship == null or ship.is_out():
		return "auto"
	var cur_idx: int = SUBSYSTEMS.find(ship.target_subsystem)
	var next_idx: int = 0 if cur_idx < 0 else (cur_idx + 1) % SUBSYSTEMS.size()
	return set_subsystem(SUBSYSTEMS[next_idx], ship, hud)


## Pins autotargeting to the exact 3D hull point under the player's crosshair on `tgt`.
func pin_hull_area(ctl: PlayerController, ship: Ship, tgt: Ship, hud: Hud) -> bool:
	if ship == null or tgt == null or tgt.is_out() or tgt.hull_boxes.is_empty():
		return false
	var aim: Vector3 = -ctl.aim_basis.z if ctl != null else ship.forward()
	var cam_p: Vector3 = ctl.camera.global_position if (ctl != null and ctl.camera != null) else ship.sim_pos
	var inv: Transform3D = Transform3D(tgt.sim_basis, tgt.sim_pos).affine_inverse()
	var la: Vector3 = inv * cam_p
	var ld: Vector3 = (inv.basis * aim).normalized()
	var best_t: float = INF
	var hit_local: Vector3 = Vector3.INF
	for b in tgt.hull_boxes:
		var r: Vector2 = Ship.ray_aabb(la, ld, b)
		if r.x >= 0.0 and r.x < best_t:
			best_t = r.x
			hit_local = la + ld * r.x
	if hit_local == Vector3.INF:
		# Grazing shot at long range: project closest point on ray onto hull surface.
		var to_c: Vector3 = tgt.hull_bounds.get_center() - la
		var proj_t: float = maxf(0.0, to_c.dot(ld))
		var near_pt: Vector3 = la + ld * proj_t
		var surf: Array = tgt.surface_point(near_pt)
		hit_local = surf[0]
	# Name the pinned spot by nearest module if close, else hull zone (BOW/MID/AFT + side).
	var label: String = ""
	var best_md2: float = 16.0 * 16.0
	for m in tgt.modules:
		var md2: float = hit_local.distance_squared_to(m.aabb.get_center())
		if md2 < best_md2:
			best_md2 = md2
			label = m.display_name.to_upper()
	if label.is_empty():
		var bz: float = tgt.hull_bounds.size.z
		var z_norm: float = (hit_local.z - tgt.hull_bounds.get_center().z) / maxf(bz * 0.5, 1.0)
		var fore_aft: String = "BOW" if z_norm < -0.3 else ("AFT" if z_norm > 0.3 else "MID")
		var side: String = ""
		if absf(hit_local.x) > tgt.hull_bounds.size.x * 0.22:
			side = " STBD" if hit_local.x > 0.0 else " PORT"
		elif absf(hit_local.y) > tgt.hull_bounds.size.y * 0.22:
			side = " DORSAL" if hit_local.y > 0.0 else " VENTRAL"
		label = fore_aft + side
	if label.length() > 12:
		label = label.left(12).strip_edges()
	ship.target_subsystem = "custom"
	ship.target_aim_local = hit_local
	ship.target_has_custom_aim = true
	ship.target_aim_label = label
	_play_ui_sfx(ship, "ui_lock", true)
	if hud != null:
		hud.flash("AIM PINNED: %s on %s (U to clear/cycle)" % [label, tgt.ship_name])
	return true


# --- Torpedo Fire-Control & Salvo Helpers ------------------------------------

func resolved_salvo_size(ship: Ship) -> int:
	if ship == null:
		return 2
	var preset: int = SALVO_PRESETS[clampi(salvo_mode, 0, SALVO_PRESETS.size() - 1)]
	if preset <= 0:
		return maxi(ship.tubes.size(), 2)
	return preset


func set_salvo_mode(mode: int, ship: Ship, hud: Hud) -> int:
	salvo_mode = clampi(mode, 0, SALVO_PRESETS.size() - 1)
	var count: int = resolved_salvo_size(ship)
	status["salvo_size"] = count
	status["salvo_label"] = SALVO_LABELS[salvo_mode]
	if hud != null:
		hud.flash("Torpedo salvo size: %s (%d birds)" % [SALVO_LABELS[salvo_mode], count])
	_play_ui_sfx(ship, "ui_toggle", true)
	return count


func cycle_salvo_size(ship: Ship, hud: Hud) -> int:
	return set_salvo_mode((salvo_mode + 1) % SALVO_PRESETS.size(), ship, hud)


func launch_single(ship: Ship, hud: Hud) -> bool:
	if not _torpedo_ready(ship, hud):
		_play_ui_sfx(ship, "ui_warn", false, -2.0)
		return false
	if not _auto_weapon_inited:
		_auto_weapon_inited = true
		if ship.railguns.is_empty():
			primary_weapon = PrimaryWeapon.TORP if not ship.tubes.is_empty() else PrimaryWeapon.PDC

	var tgt: Ship = ship.target
	if ship.launch_torpedo(tgt):
		if hud != null:
			var eta: float = _torpedo_eta_for(ship, tgt)
			hud.flash("Torpedo away — %d left (ETA %.0fs)" % [ship.torpedoes_left, eta])
		return true
	if hud != null:
		var min_cd: float = _min_tube_cd(ship)
		hud.flash("Torpedo tubes reloading (%.1fs)" % min_cd)
	_play_ui_sfx(ship, "ui_warn", false, -3.0)
	return false


func launch_salvo(ship: Ship, hud: Hud) -> int:
	if not _torpedo_ready(ship, hud):
		_play_ui_sfx(ship, "ui_warn", false, -2.0)
		return 0
	if not ship.torp_queue.is_empty():
		if hud != null:
			hud.flash("Salvo already ripple-firing (%d queued)" % ship.torp_queue.size())
		_play_ui_sfx(ship, "ui_warn", false, -3.0)
		return 0
	var count: int = resolved_salvo_size(ship)
	var btime: float = ship.battle.time if ship.battle != null else 0.0
	var n: int = ship.queue_torpedoes(ship.target, count, btime)
	if n > 0 and hud != null:
		var eta: float = _torpedo_eta_for(ship, ship.target)
		hud.flash("Salvo: %d birds on %s (ETA %.0fs) — %d left" % [n, ship.target.ship_name, eta, ship.torpedoes_left - n])
	return n


static func estimate_torpedo_eta(dist: float, closing: float) -> float:
	if dist <= 1.0:
		return 0.0
	var d_rem: float = maxf(0.0, dist - closing * Torpedo.IGNITION)
	if d_rem <= 1.0:
		return Torpedo.IGNITION
	var a: float = Torpedo.ACCEL * 0.85   # accounts for lateral ZEM & terminal jink
	var v0: float = closing
	if v0 >= Torpedo.MAX_CLOSING:
		return Torpedo.IGNITION + d_rem / maxf(v0, 100.0)
	var t_cap: float = (Torpedo.MAX_CLOSING - v0) / a
	var d_cap: float = v0 * t_cap + 0.5 * a * t_cap * t_cap
	if d_cap >= d_rem:
		var disc: float = maxf(v0 * v0 + 2.0 * a * d_rem, 0.0)
		return Torpedo.IGNITION + (-v0 + sqrt(disc)) / a
	return Torpedo.IGNITION + t_cap + (d_rem - d_cap) / Torpedo.MAX_CLOSING


# --- Smart Targeting Helpers -------------------------------------------------

## Locks the highest-threat enemy warship: prioritizes ships with live
## torpedoes homing on the player, then enemies actively targeting the player,
## weighted by proximity and combat power.
func lock_highest_threat(ship: Ship, battle: Node, hud: Hud) -> Ship:
	if ship == null or ship.is_out() or battle == null:
		return null
	_threat_torps.clear()
	_threat_eta.clear()
	var fid: int = ship.faction_id
	var spos: Vector3 = ship.position
	var svel: Vector3 = ship.velocity
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive or tp.faction_id == fid or tp.target != ship:
			continue
		var src: Ship = tp.shooter
		if src == null or not is_instance_valid(src) or src.gone():
			continue
		_threat_torps[src] = int(_threat_torps.get(src, 0)) + 1
		var rel: Vector3 = tp.position - spos
		var d: float = rel.length()
		var cls: float = -((tp.velocity - svel).dot(rel) / maxf(d, 1.0))
		var eta: float = d / maxf(cls, 50.0)
		var prev_eta: float = float(_threat_eta.get(src, INF))
		if eta < prev_eta:
			_threat_eta[src] = eta

	var best: Ship = null
	var best_score: float = -1.0
	var best_torps: int = 0
	var best_dist: float = 0.0
	for s in battle.ships:
		var e: Ship = s
		if e.faction_id == fid or e.gone():
			continue
		var d: float = spos.distance_to(e.position)
		var d_km: float = d * 0.001
		var prox: float = 1.0 / (d_km + 2.0)
		var cv: float = maxf(e.combat_value(), 0.2)
		var score: float = prox * (12.0 + cv * 3.5)
		var nt: int = int(_threat_torps.get(e, 0))
		if nt > 0:
			var min_eta: float = float(_threat_eta.get(e, 30.0))
			score += 60.0 + float(nt) * 14.0 + 180.0 / (min_eta + 3.0)
		if e.target == ship:
			score += 22.0 * (1.0 + prox * 2.0)
		var rel_e: Vector3 = e.position - spos
		if d > 1.0:
			var cls: float = -((e.velocity - svel).dot(rel_e) / d)
			if cls > 50.0:
				score += clampf(cls / 400.0, 0.0, 3.0) * 4.0
		if score > best_score:
			best_score = score
			best = e
			best_torps = nt
			best_dist = d
	if best == null:
		if hud != null:
			hud.flash("No hostile contacts")
		return null
	_clear_custom_pin(ship)
	ship.target = best
	_play_ui_sfx(ship, "ui_lock", true)
	if hud != null:
		var reason: String = " · %d TORP%s INBOUND" % [best_torps, "S" if best_torps > 1 else ""] if best_torps > 0 else (" · ENGAGING US" if best.target == ship else "")
		hud.flash("THREAT LOCK: %s (%.1f km%s)" % [best.ship_name, best_dist * 0.001, reason])
	return best


## Locks the enemy ship nearest the player's crosshair (tight 10° cone first,
## graceful 24° fallback cone if none directly under reticle).
func lock_under_crosshair(ctl: PlayerController, ship: Ship, battle: Node, hud: Hud) -> Ship:
	if ship == null or ship.is_out() or battle == null:
		return null
	var aim: Vector3 = -ctl.aim_basis.z if ctl != null else ship.forward()
	var cam_p: Vector3 = ctl.camera.global_position if (ctl != null and ctl.camera != null) else ship.position
	var fid: int = ship.faction_id
	var best_tight: Ship = null
	var best_tight_a: float = 0.18
	var best_wide: Ship = null
	var best_wide_a: float = 0.42
	for s in battle.ships:
		var e: Ship = s
		if e == ship or e.faction_id == fid or e.gone():
			continue
		var rel: Vector3 = e.position - cam_p
		if rel.length_squared() < 1.0:
			continue
		var a: float = aim.angle_to(rel.normalized())
		if a < best_tight_a:
			best_tight_a = a
			best_tight = e
		if a < best_wide_a:
			best_wide_a = a
			best_wide = e
	var chosen: Ship = best_tight if best_tight != null else best_wide
	if chosen != null:
		if chosen == ship.target and best_tight == chosen:
			pin_hull_area(ctl, ship, chosen, hud)
			return chosen
		_clear_custom_pin(ship)
		ship.target = chosen
		_play_ui_sfx(ship, "ui_lock", true)
		if hud != null:
			var d_km: float = ship.position.distance_to(chosen.position) * 0.001
			hud.flash("Locked: %s (%.1f km) — MMB again to pin hull spot" % [chosen.ship_name, d_km])
		return chosen
	if hud != null:
		hud.flash("No hostile near crosshair")
	return null


func lock_nearest(ship: Ship, battle: Node, hud: Hud) -> Ship:
	if ship == null or ship.is_out() or battle == null:
		return null
	var fid: int = ship.faction_id
	var spos: Vector3 = ship.position
	var best: Ship = null
	var best_d2: float = INF
	for s in battle.ships:
		var e: Ship = s
		if e.faction_id == fid or e.gone():
			continue
		var d2: float = spos.distance_squared_to(e.position)
		if d2 < best_d2:
			best_d2 = d2
			best = e
	if best == null:
		if hud != null:
			hud.flash("No hostile contacts")
		return null
	_clear_custom_pin(ship)
	ship.target = best
	_play_ui_sfx(ship, "ui_lock", true)
	if hud != null:
		hud.flash("Nearest target: %s (%.1f km)" % [best.ship_name, sqrt(best_d2) * 0.001])
	return best


func cycle_target(ctl: PlayerController, ship: Ship, battle: Node, hud: Hud) -> void:
	if ship == null or battle == null:
		return
	if not ship.alive:
		if ctl == null:
			return
		var alive_ships: Array[Ship] = []
		for s in battle.ships:
			var sh: Ship = s
			if sh.alive:
				alive_ships.append(sh)
		if not alive_ships.is_empty():
			var idx: int = alive_ships.find(ctl.spectate)
			ctl.spectate = alive_ships[(idx + 1) % alive_ships.size()]
		return
	var es: Array[Ship] = []
	var fid: int = ship.faction_id
	for s in battle.ships:
		var e: Ship = s
		if e.faction_id != fid and not e.gone():
			es.append(e)
	if es.is_empty():
		if hud != null:
			hud.flash("No hostile contacts")
		return
	var spos: Vector3 = ship.position
	es.sort_custom(func(a: Ship, b: Ship) -> bool: return a.position.distance_squared_to(spos) < b.position.distance_squared_to(spos))
	var i: int = es.find(ship.target)
	var next_t: Ship = es[(i + 1) % es.size()]
	_clear_custom_pin(ship)
	ship.target = next_t
	_play_ui_sfx(ship, "ui_lock", true)
	if hud != null:
		hud.flash("Target: %s (%.1f km)" % [next_t.ship_name, spos.distance_to(next_t.sim_pos) * 0.001])


## Returns combat intel on `tgt` for the HUD Target Panel (mutates and returns
## the preallocated `intel` dictionary for zero per-frame allocations).
func target_intel(ship: Ship, tgt: Ship) -> Dictionary:
	if ship == null or tgt == null or tgt.is_out():
		_reset_intel()
		return intel
	var rel: Vector3 = tgt.sim_pos - ship.sim_pos
	var dist: float = rel.length()
	var closing: float = -((tgt.velocity - ship.velocity).dot(rel) / dist) if dist > 1.0 else 0.0
	var rail_total: int = tgt.railguns.size()
	var rail_ok: int = 0
	for i in rail_total:
		if tgt.railguns[i].module.functional():
			rail_ok += 1
	var pdc_total: int = tgt.pdcs.size()
	var pdc_ok: int = tgt.functional_pdc_count()

	var max_rg_range: float = 0.0
	for i in ship.railguns.size():
		var r: Railgun = ship.railguns[i]
		if r.operational():
			max_rg_range = maxf(max_rg_range, r.max_range)
	if max_rg_range <= 0.0 and not ship.railguns.is_empty():
		max_rg_range = ship.railguns[0].max_range

	var sub_id: String = ship.target_subsystem
	var sub_name: String = ship.target_aim_label if (sub_id == "custom" and not ship.target_aim_label.is_empty()) else SUBSYSTEM_LABELS.get(sub_id, "AUTO")
	var degraded: bool = ship.sensor_quality() <= SENSOR_SUBSYS_MIN
	var is_opt: bool = sub_id == "bow" or sub_id == "midship" or sub_id == "aft" or sub_id == "custom"
	var sub_hp: float = -1.0
	var sub_active: bool = false
	var sub_mod: ShipModule = null
	var sub_local: Vector3 = Vector3.INF
	var sub_world: Vector3 = Vector3.INF
	if sub_id != "auto":
		if is_opt or sub_id == "joints":
			var lp: Vector3 = tgt.area_aim_local(sub_id, ship.target_aim_local, ship.target_has_custom_aim)
			if lp != Vector3.INF and ((is_opt and ship.sensor_quality() > 0.05) or (not degraded)):
				sub_active = true
				sub_local = lp
				sub_world = tgt.sim_pos + tgt.sim_basis * lp
				if sub_id == "joints" and tgt.structure != null:
					var min_jf: float = INF
					for j in tgt.structure.joints:
						if not j.broken and j.frac() < min_jf:
							min_jf = j.frac()
					if min_jf < INF:
						sub_hp = min_jf
		else:
			var sm: ShipModule = tgt.subsystem_module(sub_id)
			if sm != null:
				sub_hp = sm.frac()
				if not degraded:
					sub_active = true
					sub_mod = sm
					sub_local = sm.aabb.get_center()
					sub_world = tgt.sim_pos + tgt.sim_basis * sub_local
			elif _target_has_category(tgt, sub_id):
				sub_hp = 0.0

	intel["has_target"] = true
	intel["dist_km"] = dist * 0.001
	intel["closing"] = closing
	intel["rail_ok"] = rail_ok
	intel["rail_total"] = rail_total
	intel["pdc_ok"] = pdc_ok
	intel["pdc_total"] = pdc_total
	intel["torp_left"] = tgt.torpedoes_left
	intel["rail_in_range"] = max_rg_range > 0.0 and dist <= max_rg_range
	intel["torp_eta"] = estimate_torpedo_eta(dist, closing)
	intel["subsys_id"] = sub_id
	intel["subsys_name"] = sub_name
	intel["subsys_hp_frac"] = sub_hp
	intel["subsys_active"] = sub_active
	intel["subsys_world_pos"] = sub_world
	intel["subsys_local_pos"] = sub_local
	intel["subsys_module"] = sub_mod
	intel["sensors_degraded"] = degraded
	return intel


func _clear_custom_pin(ship: Ship) -> void:
	if ship == null:
		return
	ship.target_has_custom_aim = false
	ship.target_aim_label = ""
	if ship.target_subsystem == "custom":
		ship.target_subsystem = "auto"


# --- Internals ---------------------------------------------------------------

func _player_aim_dir(ctl: PlayerController, ship: Ship) -> Vector3:
	if ctl == null:
		return ship.forward()
	if ctl.free_look:
		return ctl._locked_face
	return -ctl.aim_basis.z


## If no live enemy is locked, auto-locks a hostile near the player's crosshair
## so pressing Space/G while pointing straight at an enemy launches immediately.
func _ensure_torpedo_target(ctl: PlayerController, ship: Ship, battle: Node, _hud: Hud) -> void:
	if ship == null or ship.is_out() or battle == null:
		return
	if ship.target != null and not ship.target.is_out() and ship.target.faction_id != ship.faction_id:
		return
	var aim: Vector3 = -ctl.aim_basis.z if ctl != null else ship.forward()
	var cam_p: Vector3 = ctl.camera.global_position if (ctl != null and ctl.camera != null) else ship.sim_pos
	var fid: int = ship.faction_id
	var best: Ship = null
	var best_a: float = 0.42   # ~24 deg forgiving auto-lock cone
	for s in battle.ships:
		var e: Ship = s
		if e == ship or e.faction_id == fid or e.gone():
			continue
		var rel: Vector3 = e.sim_pos - cam_p
		if rel.length_squared() < 1.0:
			continue
		var a: float = aim.angle_to(rel.normalized())
		if a < best_a:
			best_a = a
			best = e
	if best != null:
		_clear_custom_pin(ship)
		ship.target = best


func _torpedo_ready(ship: Ship, hud: Hud) -> bool:
	if ship == null or ship.is_out():
		return false
	if ship.target == null or ship.target.is_out():
		if hud != null:
			hud.flash("No target locked — aim at an enemy or press T / Y / MMB")
		return false
	if not ship.can_launch_torpedo():
		if hud != null:
			var reason: String = ship.torpedo_block_reason()
			hud.flash(reason if not reason.is_empty() else "Torpedoes unavailable")
		return false
	return true


func _play_ui_sfx(ship: Ship, kind: String, fallback_click: bool = false, db_off: float = 0.0) -> void:
	if ship == null or ship.battle == null:
		return
	var sfx: Sfx = ship.battle.sfx as Sfx
	if sfx == null:
		return
	if Sfx.has_kind(kind):
		sfx.play(kind, db_off)
	elif fallback_click and Sfx.has_kind("ui_click"):
		sfx.play("ui_click", db_off)


func _torpedo_eta_for(ship: Ship, tgt: Ship) -> float:
	if ship == null or tgt == null:
		return 0.0
	var rel: Vector3 = tgt.sim_pos - ship.sim_pos
	var d: float = rel.length()
	var closing: float = -((tgt.velocity - ship.velocity).dot(rel) / d) if d > 1.0 else 0.0
	return estimate_torpedo_eta(d, closing)


func _min_tube_cd(ship: Ship) -> float:
	var best: float = TORP_TUBE_RELOAD
	for i in ship.tube_cd.size():
		best = minf(best, ship.tube_cd[i])
	return maxf(best, 0.0)


func _has_functional_magazine(ship: Ship) -> bool:
	for i in ship.magazines.size():
		var m: ShipModule = ship.magazines[i]
		if m.functional() and ship.has_reactor_power(int(ship.structure.layout.module_section.get(m.id, -1))):
			return true
	return false


func _target_has_category(tgt: Ship, sub_id: String) -> bool:
	for i in tgt.modules.size():
		var t: String = tgt.modules[i].type
		if sub_id == "reactor" and t == "reactor":
			return true
		if sub_id == "drive" and t == "drive":
			return true
		if sub_id == "weapons" and (t == "railgun" or t == "pdc" or t == "magazine"):
			return true
		if sub_id == "cic" and (t == "cic" or t == "sensors"):
			return true
	return false


func _reset_status() -> void:
	status["rail_status"] = "OFFLINE"
	status["rail_block_reason"] = ""
	status["rail_blocked"] = false
	status["rail_armed"] = false
	status["rail_ready"] = 0
	status["rail_ok"] = 0
	status["rail_total"] = 0
	status["rail_charge"] = 0.0
	status["rail_snapped"] = false
	status["rail_aligned"] = false
	status["rail_clear"] = true
	status["rail_slew_locked"] = false
	status["rail_in_range"] = false
	status["rail_tof"] = -1.0
	status["rail_align_deg"] = 0.0
	status["rail_dist_km"] = 0.0
	status["rail_max_km"] = 0.0
	status["rail_primary"] = null
	status["rail_lead_point"] = Vector3.INF
	status["torp_left"] = 0
	status["torp_max"] = 0
	status["tubes_ready"] = 0
	status["tubes_total"] = 0
	_tube_progress.clear()
	status["tube_progress"] = _tube_progress
	status["torp_queued"] = 0
	status["torp_eta"] = -1.0
	status["torp_in_range"] = false
	status["salvo_size"] = 2
	status["salvo_label"] = SALVO_LABELS[salvo_mode]
	status["torp_status"] = "OFFLINE"
	status["pdc_mode"] = Ship.PdcMode.NET_AUTO
	status["pdc_mode_label"] = "NET AUTO"
	status["pdc_ok"] = 0
	status["pdc_total"] = 0
	status["pdc_ammo"] = 0
	status["pdc_manual_arcs"] = 0
	status["pdc_manual_fire"] = false
	status["pdc_manual_override"] = false
	status["pdc_manual_snap"] = false
	status["pdc_net_linked"] = false
	status["pdc_net_cmd"] = ""
	status["pdc_net_policy"] = ""
	status["subsys_id"] = "auto"
	status["subsys_label"] = "AUTO"
	status["subsys_active"] = false
	status["sensors_degraded"] = false
	status["helm_slaved"] = false
	status["has_target"] = false
	status["target_dist_km"] = 0.0
	status["target_closing"] = 0.0


func _reset_intel() -> void:
	intel["has_target"] = false
	intel["dist_km"] = 0.0
	intel["closing"] = 0.0
	intel["rail_ok"] = 0
	intel["rail_total"] = 0
	intel["pdc_ok"] = 0
	intel["pdc_total"] = 0
	intel["torp_left"] = 0
	intel["rail_in_range"] = false
	intel["torp_eta"] = -1.0
	intel["subsys_id"] = "auto"
	intel["subsys_name"] = "AUTO"
	intel["subsys_hp_frac"] = -1.0
	intel["subsys_active"] = false
	intel["subsys_world_pos"] = Vector3.INF
	intel["subsys_module"] = null
	intel["sensors_degraded"] = false
