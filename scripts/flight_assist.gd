class_name FlightAssist
extends RefCounted
## Player Newtonian flight-assist controller & live flight telemetry.
## Provides instant G-burn presets, smooth hold-to-ramp throttle, latched cruise
## burn, enhanced flip-and-match-velocity with live ETA/state, deterministic RCS
## evasive jink weave, and crew-aware G-safety limits for the CIC HUD.

const G := 9.81
const INV_G := 1.0 / G

const MIN_THROTTLE_G := 0.5
const PRESET_1_G := 1.0
const PRESET_2_G := 3.0
const DRY_SAFE_CAP_G := 5.5
const JUICE_SAFE_CAP_G := 8.5

const RAMP_DELAY := 0.22         # s before held Shift/Ctrl transitions from tap to smooth ramp
const RAMP_RATE := 6.0           # g/s smooth hold-to-ramp rate
const WHEEL_RAMP_LOCK := 0.45    # s to suppress Shift auto-ramp while using Shift+Wheel
const FREE_LOOK_RETURN_TIME := 0.18  # s smooth slerp back to locked heading on C release
const MATCH_CHIME_CD := 0.6      # s minimum interval between velocity-matched lock chimes

const MATCH_DONE_DV := 2.0       # m/s: velocity matched
const MATCH_DONE_EXIT_DV := 3.2  # m/s: hysteresis before leaving MATCHED state
const MATCH_RCS_ENTER_DV := 20.0 # m/s: drop main drive and finish with fine RCS nulling
const MATCH_RCS_EXIT_DV := 26.0  # m/s: hysteresis before re-engaging main drive flip

# --- Live public state (read directly by HUD / PlayerController) ---
var cruise_burn: bool = false
var evasive_jink: bool = false
var match_state: String = "IDLE"   # "IDLE", "FLIPPING", "BRAKING", "RCS NULL", "MATCHED"
var match_dv: float = 0.0
var match_eta: float = 0.0
var match_target_name: String = ""
var active_preset: int = 2         # 1..4 or 0 (custom)
var throttle_ramp_dir: int = 0     # -1, 0, +1
var jink_vec: Vector2 = Vector2.ZERO
var free_look_returning: bool = false

# --- Internal ramp, match-chime & free-look state ---
var _ramp_dir: int = 0
var _ramp_hold_t: float = 0.0
var _wheel_throttle_lock: float = 0.0
var _match_in_rcs: bool = false
var _match_in_done: bool = false
var _prev_match_state: String = "IDLE"
var _last_match_chime_t: float = -10.0
var _free_look_return_t: float = 0.0
var _free_look_has_target: bool = false
var _free_look_to_basis: Basis = Basis.IDENTITY

# Preallocated telemetry dictionary (updated in-place; zero per-frame allocations).
var _telemetry: Dictionary = {
	"throttle_g": 3.0,
	"actual_g": 0.0,
	"max_g": 10.0,
	"safe_g": 4.0,
	"dry_safe_g": 4.0,
	"juice_safe_g": 8.5,
	"g_risk": 0,
	"set_g_risk": 0,
	"throttle_tier": "COMBAT",
	"active_preset": 2,
	"throttle_ramp_dir": 0,
	"burning": false,
	"cruise_burn": false,
	"evasive_jink": false,
	"jink_vec": Vector2.ZERO,
	"match_state": "IDLE",
	"match_dv": 0.0,
	"match_eta": 0.0,
	"match_target": "",
	"unbuckled_warn": false,
	"free_look": false,
	"free_look_returning": false,
}


func reset() -> void:
	cruise_burn = false
	evasive_jink = false
	match_state = "IDLE"
	match_dv = 0.0
	match_eta = 0.0
	match_target_name = ""
	active_preset = 2
	throttle_ramp_dir = 0
	jink_vec = Vector2.ZERO
	free_look_returning = false
	_ramp_dir = 0
	_ramp_hold_t = 0.0
	_wheel_throttle_lock = 0.0
	_match_in_rcs = false
	_match_in_done = false
	_prev_match_state = "IDLE"
	_last_match_chime_t = -10.0
	_free_look_return_t = 0.0
	_free_look_has_target = false
	_free_look_to_basis = Basis.IDENTITY


# --- Input handling ----------------------------------------------------------

## Handles discrete flight-assist inputs (G presets, tap throttle nudges, cruise
## burn toggle, RCS evasive jink toggle, all-stop cut). Returns true if consumed.
func handle_input(ev: InputEvent, ctl: PlayerController, ship: Ship, hud: Hud) -> bool:
	if ship == null or ship.is_out():
		return false
	var max_g: float = _ship_max_g(ship)

	# Shift + Mouse Wheel: fine ±0.5 g throttle adjust (consumes event before camera zoom).
	if _is_shift_held(ev):
		if _ev_pressed(ev, &"cam_in"):
			var next_g: float = minf(max_g, floorf(ctl.throttle_g * 2.0 + 0.001) * 0.5 + 0.5)
			ctl.throttle_g = clampf(next_g, MIN_THROTTLE_G, max_g)
			_wheel_throttle_lock = WHEEL_RAMP_LOCK
			_ramp_hold_t = 0.0
			_sync_active_preset(ctl.throttle_g, ship)
			_sfx(ctl, "ui_click", 1.08)
			return true
		if _ev_pressed(ev, &"cam_out"):
			var next_g: float = maxf(MIN_THROTTLE_G, ceilf(ctl.throttle_g * 2.0 - 0.001) * 0.5 - 0.5)
			ctl.throttle_g = clampf(next_g, MIN_THROTTLE_G, max_g)
			_wheel_throttle_lock = WHEEL_RAMP_LOCK
			_ramp_hold_t = 0.0
			_sync_active_preset(ctl.throttle_g, ship)
			_sfx(ctl, "ui_click", 0.92)
			return true

	if _ev_pressed(ev, &"throttle_preset_1"):
		var g: float = minf(max_g, PRESET_1_G)
		ctl.throttle_g = g
		active_preset = 1
		_sfx(ctl, "ui_toggle", 0.92)
		_flash(hud, "Throttle [1] CRUISE — %.1f g" % g)
		return true

	if _ev_pressed(ev, &"throttle_preset_2"):
		var g: float = minf(max_g, PRESET_2_G)
		ctl.throttle_g = g
		active_preset = 2
		_sfx(ctl, "ui_toggle", 1.0)
		_flash(hud, "Throttle [2] COMBAT — %.1f g" % g)
		return true

	if _ev_pressed(ev, &"throttle_preset_3"):
		var g: float = _preset_3_g(ship)
		ctl.throttle_g = g
		active_preset = 3
		_sfx(ctl, "ui_toggle", 1.08)
		var mode_tag: String = "JUICE" if ship.juice else "DRY"
		_flash(hud, "Throttle [3] SAFE MAX — %.1f g (%s)" % [g, mode_tag])
		return true

	if _ev_pressed(ev, &"throttle_preset_4"):
		ctl.throttle_g = max_g
		active_preset = 4
		var risky: bool = max_g > safe_g_limit(ship) + 0.5
		_sfx(ctl, "ui_warn" if risky else "ui_toggle", 1.0 if risky else 1.16)
		var risk_tag: String = " · G-LOC RISK" if risky else ""
		_flash(hud, "Throttle [4] FULL BURN — %.1f g%s" % [max_g, risk_tag])
		return true

	if _ev_pressed(ev, &"throttle_up"):
		var next_g: float = minf(max_g, floorf(ctl.throttle_g * 2.0 + 0.001) * 0.5 + 0.5)
		ctl.throttle_g = clampf(next_g, MIN_THROTTLE_G, max_g)
		_ramp_dir = 1
		_ramp_hold_t = 0.0
		_sync_active_preset(ctl.throttle_g, ship)
		return true

	if _ev_pressed(ev, &"throttle_down"):
		var next_g: float = maxf(MIN_THROTTLE_G, ceilf(ctl.throttle_g * 2.0 - 0.001) * 0.5 - 0.5)
		ctl.throttle_g = clampf(next_g, MIN_THROTTLE_G, max_g)
		_ramp_dir = -1
		_ramp_hold_t = 0.0
		_sync_active_preset(ctl.throttle_g, ship)
		return true

	if _ev_pressed(ev, &"cruise_burn"):
		cruise_burn = not cruise_burn
		_sfx(ctl, "ui_toggle", 1.06 if cruise_burn else 0.90)
		if cruise_burn:
			_flash(hud, "Cruise Burn: ENGAGED (%.1f g) — W / S / X to cancel" % ctl.throttle_g)
		else:
			_flash(hud, "Cruise Burn: OFF")
		return true

	if _ev_pressed(ev, &"evasive_jink"):
		evasive_jink = not evasive_jink
		_sfx(ctl, "ui_toggle", 1.12 if evasive_jink else 0.90)
		if evasive_jink:
			_flash(hud, "RCS Evasive Jink: ON — lateral railgun weave")
		else:
			_flash(hud, "RCS Evasive Jink: OFF")
		return true

	if _ev_pressed(ev, &"cut_throttle"):
		var was_active: bool = cruise_burn or evasive_jink
		cruise_burn = false
		evasive_jink = false
		var g: float = minf(max_g, PRESET_1_G)
		ctl.throttle_g = g
		active_preset = 1
		_ramp_dir = 0
		_ramp_hold_t = 0.0
		_sfx(ctl, "ui_toggle", 0.85)
		if was_active:
			_flash(hud, "ALL STOP — Cruise/Jink cut · Throttle %.1f g" % g)
		else:
			_flash(hud, "Throttle cut — %.1f g" % g)
		return true

	# Manual W or S cleanly disengages latched Cruise Burn without interrupting thrust.
	if cruise_burn and (_ev_pressed(ev, &"thrust") or _ev_pressed(ev, &"flip_burn")):
		cruise_burn = false
		if _ev_pressed(ev, &"thrust"):
			_sfx(ctl, "ui_toggle", 0.90)
			_flash(hud, "Cruise Burn: OFF — manual thrust")
		return false

	return false


# --- Per-tick flight control -------------------------------------------------

## Applies manual steering, throttle ramp, cruise burn, flip-and-match velocity,
## and RCS evasive jink to `ship` each physics tick.
func apply(dt: float, ctl: PlayerController, ship: Ship) -> void:
	if ship == null or ship.is_out():
		reset()
		return
	if ctl.battle != null and ctl.battle.player_autopilot:
		cruise_burn = false
		evasive_jink = false
		match_state = "IDLE"
		match_dv = 0.0
		match_eta = 0.0
		match_target_name = ""
		throttle_ramp_dir = 0
		jink_vec = Vector2.ZERO
		free_look_returning = false
		_match_in_rcs = false
		_match_in_done = false
		_prev_match_state = "IDLE"
		return

	var max_g: float = _ship_max_g(ship)
	_update_throttle_ramp(dt, ctl, ship, max_g)

	# Default nose orientation follows mouse-aim (or locked attitude in free-look / smooth return).
	if ctl.free_look:
		free_look_returning = false
		_free_look_has_target = false
	var aim: Vector3 = -ctl.aim_basis.z
	if ctl.free_look or free_look_returning:
		ship.ctl_face = ctl._locked_face
		ship.ctl_up = ctl._locked_up
	else:
		ship.ctl_face = aim
		ship.ctl_up = ctl.aim_basis.y
	ship.ctl_steer = true

	var flip_held: bool = _action_pressed(&"flip_burn")
	if flip_held:
		cruise_burn = false
		jink_vec = Vector2.ZERO
		_apply_flip_match(ctl, ship)
	else:
		match_state = "IDLE"
		match_dv = 0.0
		match_eta = 0.0
		match_target_name = ""
		_match_in_rcs = false
		_match_in_done = false
		_prev_match_state = "IDLE"
		var thrust_held: bool = _action_pressed(&"thrust")
		ship.ctl_burn_g = ctl.throttle_g if (thrust_held or cruise_burn) else 0.0
		_apply_rcs(ship)

	_sync_active_preset(ctl.throttle_g, ship)


## Starts a smooth ~0.18s camera slerp back to the ship's locked heading when C is released.
func begin_free_look_return(ctl: PlayerController = null) -> void:
	free_look_returning = true
	_free_look_return_t = 0.0
	if ctl != null:
		_free_look_to_basis = _safe_looking_at(ctl._locked_face, ctl._locked_up, ctl.aim_basis)
		_free_look_has_target = true
	else:
		_free_look_has_target = false


## Cancels an active free-look return (e.g. if C is pressed again mid-glide).
func cancel_free_look_return() -> void:
	free_look_returning = false
	_free_look_return_t = 0.0
	_free_look_has_target = false


## Advances the smooth free-look return slerp on `ctl.aim_basis`. Call from
## PlayerController.update_camera(dt) or control(dt). Returns true while returning.
func step_free_look_return(dt: float, ctl: PlayerController) -> bool:
	if not free_look_returning or ctl == null:
		return false
	if ctl.free_look:
		cancel_free_look_return()
		return false
	if not _free_look_has_target:
		_free_look_to_basis = _safe_looking_at(ctl._locked_face, ctl._locked_up, ctl.aim_basis)
		_free_look_has_target = true
	var step_dt: float = maxf(dt, 0.0)
	_free_look_return_t += step_dt
	var k: float = minf(1.0, 1.0 - exp(-22.0 * step_dt)) if step_dt > 0.0 else 0.0
	if k > 0.0:
		ctl.aim_basis = ctl.aim_basis.slerp(_free_look_to_basis, k).orthonormalized()
	var fwd_dot: float = (-ctl.aim_basis.z).dot(-_free_look_to_basis.z)
	var up_dot: float = ctl.aim_basis.y.dot(_free_look_to_basis.y)
	if _free_look_return_t >= FREE_LOOK_RETURN_TIME or (fwd_dot > 0.99995 and up_dot > 0.99995):
		ctl.aim_basis = _free_look_to_basis
		free_look_returning = false
		_free_look_has_target = false
		return false
	return true


func _update_throttle_ramp(dt: float, ctl: PlayerController, ship: Ship, max_g: float) -> void:
	if _wheel_throttle_lock > 0.0:
		_wheel_throttle_lock = maxf(0.0, _wheel_throttle_lock - dt)
	var up: bool = _action_pressed(&"throttle_up")
	var down: bool = _action_pressed(&"throttle_down")
	var dir: int = (1 if up else 0) - (1 if down else 0)
	if dir != 0 and _wheel_throttle_lock <= 0.0:
		if dir != _ramp_dir:
			_ramp_dir = dir
			_ramp_hold_t = 0.0
		_ramp_hold_t += dt
		if _ramp_hold_t >= RAMP_DELAY:
			ctl.throttle_g = clampf(ctl.throttle_g + float(dir) * RAMP_RATE * dt, MIN_THROTTLE_G, max_g)
			throttle_ramp_dir = dir
		else:
			throttle_ramp_dir = 0
	else:
		_ramp_dir = 0
		_ramp_hold_t = 0.0
		throttle_ramp_dir = 0
		ctl.throttle_g = clampf(ctl.throttle_g, MIN_THROTTLE_G, max_g)
	_sync_active_preset(ctl.throttle_g, ship)


func _apply_flip_match(ctl: PlayerController, ship: Ship) -> void:
	var ref_vel: Vector3 = Vector3.ZERO
	var tgt: Ship = ship.target
	if tgt != null and not tgt.is_out():
		ref_vel = tgt.velocity
		match_target_name = tgt.ship_name
	else:
		match_target_name = ""

	var dv: Vector3 = ref_vel - ship.velocity
	var dv_mag: float = dv.length()
	match_dv = dv_mag

	var basis: Basis = ship.global_basis
	var fwd: Vector3 = -basis.z
	var amax: float = minf(ctl.throttle_g * G, ship.max_accel_now())
	var rcs_a: float = maxf(ship.rcs_accel * _rcs_efficiency(ship), 0.01)

	# 1. Velocity matched (< 2 m/s, hysteresis exit > 3.2 m/s): hold relative zero, nose free to aim.
	if dv_mag < MATCH_DONE_DV or (_match_in_done and dv_mag < MATCH_DONE_EXIT_DV):
		_match_in_rcs = true
		_match_in_done = true
		match_state = "MATCHED"
		match_eta = 0.0
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.transposed() * (dv / maxf(rcs_a * 0.5, 0.05))).limit_length(0.5)
		if _prev_match_state != "MATCHED":
			var now_t: float = ship.time() if ship.battle != null else 0.0
			if now_t - _last_match_chime_t >= MATCH_CHIME_CD:
				_last_match_chime_t = now_t
				_sfx(ctl, "ui_lock", 1.05)
		_prev_match_state = "MATCHED"
		return
	_match_in_done = false

	# Hysteresis for RCS-only fine nulling vs full main-drive flip-and-burn.
	if amax <= 0.1 or dv_mag < MATCH_RCS_ENTER_DV:
		_match_in_rcs = true
	elif dv_mag > MATCH_RCS_EXIT_DV:
		_match_in_rcs = false

	# 2. Fine RCS nulling (< 20 m/s, or drive offline): zero velocity without flipping nose off target.
	if _match_in_rcs:
		match_state = "RCS NULL"
		match_eta = dv_mag / maxf(rcs_a, 0.1)
		ship.ctl_burn_g = 0.0
		ship.ctl_rcs = (basis.transposed() * (dv / maxf(rcs_a * 0.5, 0.05))).limit_length(1.0)
		_prev_match_state = match_state
		return

	# 3. Main-drive Flip & Burn: point drive tail against relative velocity, then burn cleanly.
	var dir: Vector3 = dv / dv_mag
	var align: float = clampf(fwd.dot(dir), -1.0, 1.0)
	var angle: float = acos(align)
	ship.ctl_steer = true
	ship.ctl_face = dir
	ship.ctl_up = ctl.aim_basis.y

	# Trim lateral drift with RCS while flipping and braking.
	var perp: Vector3 = dv - fwd * dv.dot(fwd)
	ship.ctl_rcs = (basis.transposed() * (perp / maxf(rcs_a, 0.05))).limit_length(1.0)

	if align > 0.985:
		var burn_a: float = minf(amax, dv_mag * 1.6)
		ship.ctl_burn_g = burn_a * INV_G
		match_state = "BRAKING"
		match_eta = dv_mag / maxf(amax, 0.1)
	elif align > 0.93:
		var burn_a: float = minf(amax, dv_mag * 1.2) * 0.35
		ship.ctl_burn_g = burn_a * INV_G
		match_state = "BRAKING"
		match_eta = Pilot.flip_time(ship, angle) * 0.5 + dv_mag / maxf(amax, 0.1)
	else:
		ship.ctl_burn_g = 0.0
		match_state = "FLIPPING"
		match_eta = Pilot.flip_time(ship, angle) + dv_mag / maxf(amax, 0.1)
	_prev_match_state = match_state


func _apply_rcs(ship: Ship) -> void:
	var manual_x: float = _action_strength(&"strafe_right") - _action_strength(&"strafe_left")
	var manual_y: float = _action_strength(&"strafe_up") - _action_strength(&"strafe_down")
	if not evasive_jink:
		jink_vec = Vector2.ZERO
		ship.ctl_rcs = Vector3(manual_x, manual_y, 0.0).limit_length(1.0)
		return

	# Deterministic multi-frequency lateral RCS weave (disrupts railgun lead prediction
	# while keeping the ship's nose free to track and fire).
	var t: float = ship.time() if ship.battle != null else 0.0
	var phase: float = float(hash(ship.ship_name) & 255) * 0.02454369
	var raw_x: float = sin(t * 1.45 + phase) * 0.72 + cos(t * 2.63 + phase * 1.7) * 0.38
	var raw_y: float = cos(t * 1.13 + phase * 0.8) * 0.72 + sin(t * 2.19 + phase * 2.3) * 0.38
	var jv: Vector2 = Vector2(raw_x, raw_y).limit_length(1.0)
	jink_vec = jv

	# Manual strafe input takes smooth priority per axis so player corrections feel natural.
	var rx: float = clampf(manual_x + jv.x * (1.0 - minf(1.0, absf(manual_x))), -1.0, 1.0)
	var ry: float = clampf(manual_y + jv.y * (1.0 - minf(1.0, absf(manual_y))), -1.0, 1.0)
	ship.ctl_rcs = Vector3(rx, ry, 0.0).limit_length(1.0)


# --- G-Safety & Telemetry API ------------------------------------------------

## Highest G the ship's buckled station crew can sustain WITHOUT juice (dry safe band).
func dry_safe_g_limit(ship: Ship) -> float:
	if ship == null:
		return 4.0
	var max_g: float = _ship_max_g(ship)
	var min_tol: float = INF
	var found: bool = false
	for st_name in Ship.STATIONS:
		var c: CrewMember = ship.stations.get(st_name)
		if c != null and c.capable():
			var tol: float = maxf(1.5, c.g_tolerance - c.fatigue * 0.6)
			if tol < min_tol:
				min_tol = tol
			found = true
	if not found:
		for c in ship.crew:
			if c.capable():
				var tol: float = maxf(1.5, c.g_tolerance - c.fatigue * 0.6)
				if tol < min_tol:
					min_tol = tol
				found = true
	if not found:
		min_tol = 4.0
	return clampf(min_tol, MIN_THROTTLE_G, minf(max_g, DRY_SAFE_CAP_G))


## Highest G the ship's buckled station crew can comfortably sustain ON juice.
func juice_safe_g_limit(ship: Ship) -> float:
	if ship == null:
		return JUICE_SAFE_CAP_G
	var max_g: float = _ship_max_g(ship)
	var min_tol: float = INF
	var found: bool = false
	for st_name in Ship.STATIONS:
		var c: CrewMember = ship.stations.get(st_name)
		if c != null and c.capable():
			var j_bonus: float = maxf(0.0, 6.0 * (1.0 + (c.juice_discipline - 1.0) * 0.4) - c.toxicity * 3.2)
			var tol: float = maxf(1.5, c.g_tolerance + j_bonus - c.fatigue * 0.6 - 0.4)
			if tol < min_tol:
				min_tol = tol
			found = true
	if not found:
		for c in ship.crew:
			if c.capable():
				var j_bonus: float = maxf(0.0, 6.0 * (1.0 + (c.juice_discipline - 1.0) * 0.4) - c.toxicity * 3.2)
				var tol: float = maxf(1.5, c.g_tolerance + j_bonus - c.fatigue * 0.6 - 0.4)
				if tol < min_tol:
					min_tol = tol
				found = true
	if not found:
		min_tol = JUICE_SAFE_CAP_G
	return clampf(min_tol, dry_safe_g_limit(ship), minf(max_g, JUICE_SAFE_CAP_G))


## Current crew-aware sustainable G ceiling given `ship.juice` and `ship.def.max_g`.
func safe_g_limit(ship: Ship) -> float:
	if ship == null:
		return 4.0
	return juice_safe_g_limit(ship) if ship.juice else dry_safe_g_limit(ship)


## Risk level for HUD G-gauge coloring: 0 = safe, 1 = caution, 2 = blackout imminent.
## Pass `g_val >= 0.0` to evaluate a specific G setpoint; default evaluates live ship G & crew stress.
func g_risk_level(ship: Ship, g_val: float = -1.0) -> int:
	if ship == null:
		return 0
	var eval_live: bool = g_val < 0.0
	var g: float = ship.g_load if eval_live else g_val
	var safe_now: float = safe_g_limit(ship)
	var juice_cap: float = juice_safe_g_limit(ship)

	if eval_live:
		var pilot: CrewMember = ship.stations.get("pilot")
		if pilot != null and not pilot.dead():
			if pilot.unconscious or pilot.g_stress >= 5.2:
				return 2
		if ship.max_g_stress >= 5.8:
			return 2

	if g > juice_cap + 0.5 or g > safe_now + 2.0:
		return 2

	if eval_live and ship.max_g_stress >= 2.0:
		return 1
	if g > safe_now + 0.15:
		return 1
	if ship.crew_sys != null and ship.crew_sys.unbuckled_count() > 0 and g > CrewMember.PIN_G + 0.05:
		return 1
	return 0


## Human-readable throttle tier for HUD badges: "CRUISE", "COMBAT", "HIGH-G", "OVERDRIVE".
func throttle_tier(g: float, ship: Ship) -> String:
	if g <= 1.5:
		return "CRUISE"
	var max_g: float = _ship_max_g(ship)
	if g <= 3.25 and g < max_g - 0.05:
		return "COMBAT"
	var safe_now: float = safe_g_limit(ship)
	if g > safe_now + 0.25:
		return "OVERDRIVE"
	return "HIGH-G"


## Zero-allocation live telemetry snapshot for HUD dock & reticle wings.
func get_telemetry(ctl: PlayerController, ship: Ship) -> Dictionary:
	var t: Dictionary = _telemetry
	if ship == null:
		t["throttle_g"] = ctl.throttle_g if ctl != null else 3.0
		t["actual_g"] = 0.0
		t["max_g"] = 10.0
		t["safe_g"] = 4.0
		t["dry_safe_g"] = 4.0
		t["juice_safe_g"] = JUICE_SAFE_CAP_G
		t["g_risk"] = 0
		t["set_g_risk"] = 0
		t["throttle_tier"] = "COMBAT"
		t["active_preset"] = active_preset
		t["throttle_ramp_dir"] = throttle_ramp_dir
		t["burning"] = false
		t["cruise_burn"] = cruise_burn
		t["evasive_jink"] = evasive_jink
		t["jink_vec"] = jink_vec
		t["match_state"] = match_state
		t["match_dv"] = match_dv
		t["match_eta"] = match_eta
		t["match_target"] = match_target_name
		t["unbuckled_warn"] = false
		t["free_look"] = ctl.free_look if ctl != null else false
		t["free_look_returning"] = free_look_returning
		return t

	var set_g: float = ctl.throttle_g if ctl != null else 3.0
	var dry_g: float = dry_safe_g_limit(ship)
	var juice_g: float = juice_safe_g_limit(ship)
	var safe_g: float = juice_g if ship.juice else dry_g
	t["throttle_g"] = set_g
	t["actual_g"] = ship.g_load
	t["max_g"] = _ship_max_g(ship)
	t["safe_g"] = safe_g
	t["dry_safe_g"] = dry_g
	t["juice_safe_g"] = juice_g
	t["g_risk"] = g_risk_level(ship)
	t["set_g_risk"] = g_risk_level(ship, set_g)
	t["throttle_tier"] = throttle_tier(set_g, ship)
	t["active_preset"] = active_preset
	t["throttle_ramp_dir"] = throttle_ramp_dir
	t["burning"] = ship.ctl_burn_g > 0.01
	t["cruise_burn"] = cruise_burn
	t["evasive_jink"] = evasive_jink
	t["jink_vec"] = jink_vec
	t["match_state"] = match_state
	t["match_dv"] = match_dv
	t["match_eta"] = match_eta
	t["match_target"] = match_target_name
	t["unbuckled_warn"] = ship.crew_sys != null and ship.crew_sys.unbuckled_count() > 0 and set_g > CrewMember.PIN_G + 0.05
	t["free_look"] = ctl.free_look if ctl != null else false
	t["free_look_returning"] = free_look_returning
	return t


# --- Helpers -----------------------------------------------------------------

func _preset_3_g(ship: Ship) -> float:
	var max_g: float = _ship_max_g(ship)
	var lim: float = safe_g_limit(ship)
	var snapped: float = floorf(lim * 2.0 + 0.001) * 0.5
	return clampf(snapped, MIN_THROTTLE_G, max_g)


func _preset_g(preset: int, ship: Ship) -> float:
	var max_g: float = _ship_max_g(ship)
	match preset:
		1:
			return minf(max_g, PRESET_1_G)
		2:
			return minf(max_g, PRESET_2_G)
		3:
			return _preset_3_g(ship)
		4:
			return max_g
		_:
			return -1.0


func _sync_active_preset(g: float, ship: Ship) -> void:
	if active_preset >= 1 and active_preset <= 4:
		if absf(g - _preset_g(active_preset, ship)) < 0.06:
			return
	for p in range(1, 5):
		if absf(g - _preset_g(p, ship)) < 0.06:
			active_preset = p
			return
	active_preset = 0


static func _ship_max_g(ship: Ship) -> float:
	if ship == null:
		return 10.0
	return maxf(MIN_THROTTLE_G, float(ship.def.get("max_g", 10.0)))


static func _rcs_efficiency(ship: Ship) -> float:
	var rf: float = ship._mod_rcs_fore.efficiency() if ship._mod_rcs_fore != null else 1.0
	var ra: float = ship._mod_rcs_aft.efficiency() if ship._mod_rcs_aft != null else 1.0
	return (rf + ra) * 0.5


static func _flash(hud: Hud, msg: String) -> void:
	if hud != null:
		hud.flash(msg)


static func _sfx(ctl: PlayerController, kind: String, pitch: float = 1.0) -> void:
	if ctl == null or ctl.battle == null:
		return
	var sfx: Variant = ctl.battle.get("sfx")
	if sfx == null or not (sfx is Sfx):
		return
	var pick: String = kind if Sfx._streams.has(kind) else "ui_click"
	(sfx as Sfx).play(pick, 0.0, pitch)


static func _ev_pressed(ev: InputEvent, action: StringName) -> bool:
	return InputMap.has_action(action) and ev.is_action_pressed(action)


static func _is_shift_held(ev: InputEvent) -> bool:
	if Input.is_key_pressed(KEY_SHIFT):
		return true
	if ev is InputEventWithModifiers:
		return (ev as InputEventWithModifiers).shift_pressed
	return false


static func _safe_looking_at(face: Vector3, up: Vector3, fallback: Basis) -> Basis:
	if face.length_squared() < 1e-6:
		return fallback
	var f: Vector3 = face.normalized()
	var u: Vector3 = up.normalized() if up.length_squared() > 1e-6 else Vector3.UP
	if absf(f.dot(u)) > 0.995:
		u = Vector3.RIGHT if absf(f.x) < 0.9 else Vector3.UP
	return Basis.looking_at(f, u).orthonormalized()


static func _action_pressed(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)


static func _action_strength(action: StringName) -> float:
	return Input.get_action_strength(action) if InputMap.has_action(action) else 0.0
