class_name ObserverCamera
extends RefCounted
## Spectator "director": instead of riding one ship, the camera goes where the
## fighting is. Every ship carries a decaying activity score (PDCs firing,
## railgun shots, torpedoes inbound, fresh damage); the hottest ship becomes
## the subject and is framed against its opponent, the shot is held for a
## while before the director cuts away, and a ship being destroyed pulls the
## camera to it. The viewer can orbit (mouse), zoom (wheel), pick a ship
## (T) or hand control back to the director (Y).

const HOLD_MIN := 8.0         # s a subject is held before the director may cut away
const TAKEOVER := 1.6         # a rival must be this much hotter to take the shot
const LOSS_HOLD := 6.0        # s the camera stays on a ship that was just destroyed
const HEAT_DECAY := 5.0       # s e-folding time of the activity score
const SMOOTH := 1.5           # 1/s approach rate of framing changes
const CUT_FRAMES := 3.0       # cut instead of sweeping when the new focus is this many camera distances away
const BASE_YAW := 0.45        # rad: three-quarter view of the subject-opponent line
const BASE_PITCH := -0.22     # rad: slightly above, looking down
const DRIFT_YAW := 0.3        # rad amplitude of the slow automatic orbit
const DRIFT_RATE := 0.045     # rad/s phase rate of the automatic orbit
const IDLE_DRIFT := 8.0       # s after the viewer last moved the camera before drift resumes
const FOV := 70.0

var battle: Node
var subject: Ship = null
var manual := false           # viewer picked the subject; the director stays off until Y
var _heat: Dictionary = {}    # Ship -> activity score
var _held := 0.0              # s since the last subject change
var _loss_until := -1.0       # battle time the camera stays on a destroyed subject until
var _yaw := 0.0               # viewer orbit on top of the director's framing
var _pitch := 0.0
var _zoom := 1.0
var _idle := 1e9              # s since the viewer last moved the camera
var _drift := 0.0             # automatic orbit phase
var _focus_off := Vector3.ZERO  # smoothed look-at point relative to the subject
var _dist := 500.0            # smoothed camera distance
var _dir := Vector3.FORWARD   # smoothed subject -> opponent direction
var _snap := true             # next update jumps straight to the framing


func _init(p_battle: Node) -> void:
	battle = p_battle


## Starts over on `s` (or the director's pick) with a hard cut.
func reset(s: Ship) -> void:
	subject = s
	manual = false
	_held = 0.0
	_snap = true


func orbit(rel: Vector2) -> void:
	_yaw -= rel.x * 0.004
	_pitch = clampf(_pitch - rel.y * 0.004, -1.2, 1.2)
	_idle = 0.0


func zoom(factor: float) -> void:
	_zoom = clampf(_zoom * factor, 0.2, 12.0)


## Viewer override: next ship still in the fight, held until auto().
func next_subject() -> void:
	var live: Array = []
	for s in battle.ships:
		if not s.is_out():
			live.append(s)
	if live.is_empty():
		return
	_set_subject(live[(live.find(subject) + 1) % live.size()])
	manual = true


func auto() -> void:
	manual = false
	_held = HOLD_MIN   # free to cut to the hottest ship right away


## A ship blew up: the director cuts to it unless the viewer picked a ship.
func on_ship_lost(s: Ship) -> void:
	if s != subject and manual:
		return
	if s != subject:
		_set_subject(s)
	_loss_until = battle.time + LOSS_HOLD


func _set_subject(s: Ship) -> void:
	if s == subject or s == null:
		return
	# Sweep over from the current shot if the new one is close by, else cut.
	if subject != null and is_instance_valid(subject) and not _snap:
		var old_focus := _pos(subject) + _focus_off
		_focus_off = old_focus - _pos(s)
		if _focus_off.length() > _dist * CUT_FRAMES:
			_snap = true
	subject = s
	_held = 0.0


func _pos(s: Ship) -> Vector3:
	return s.get_global_transform_interpolated().origin


## How much is happening around `s` right now.
func _activity(s: Ship) -> float:
	var a := 2.0 * s.incoming
	for p in s.pdcs:
		if p.firing:
			a += 1.0
	for r in s.railguns:
		if r.charge < 0.25:
			a += 3.0
	var since: float = battle.time - s.last_damage_time
	if since < 3.0:
		a += 6.0 * (1.0 - since / 3.0)
	return a


func _update_director(dt: float) -> void:
	var decay := exp(-dt / HEAT_DECAY)
	var best: Ship = null
	var best_h := -1.0
	for s in battle.ships:
		if s.is_out():
			_heat.erase(s)
			continue
		var h: float = _heat.get(s, 0.0) * decay + _activity(s) * dt
		_heat[s] = h
		if h > best_h:
			best_h = h
			best = s
	_held += dt
	if subject != null and not is_instance_valid(subject):
		subject = null
	if subject == null:
		_set_subject(best)
		_snap = true
		return
	if battle.time < _loss_until:
		return
	if subject.is_out():
		manual = false
		_set_subject(best)
	elif not manual and best != subject and _held > HOLD_MIN and best_h > _heat.get(subject, 0.0) * TAKEOVER + 0.5:
		_set_subject(best)


## Who the subject is fighting: its target, else the nearest enemy.
func _opponent(s: Ship) -> Ship:
	if s.target != null and is_instance_valid(s.target) and not s.target.is_out():
		return s.target
	var best: Ship = null
	var best_d := INF
	for e in battle.ships:
		var o: Ship = e
		if o.faction_id != s.faction_id and not o.is_out():
			var d := o.position.distance_squared_to(s.position)
			if d < best_d:
				best_d = d
				best = o
	return best


## Places `cam` for this frame (called every rendered frame).
func update_camera(cam: Camera3D, dt: float) -> void:
	_update_director(dt)
	if subject == null:
		return
	var sp := _pos(subject)
	var near := subject.radius * 3.0 + 150.0
	var want_dir := -subject.global_basis.z
	var want_off := Vector3.ZERO
	var want_dist := near * 1.3
	var opp := _opponent(subject)
	if opp != null:
		var op := _pos(opp)
		var sep := sp.distance_to(op)
		if sep > 1.0:
			want_dir = (op - sp) / sep
			# Up close both ships share the frame; farther out it becomes an
			# over-the-shoulder shot with the opponent in the background.
			want_off = want_dir * minf(sep * 0.4, near * 0.6)
			want_dist = clampf(sep * 0.8, near, near * 1.3)
	want_dist *= _zoom
	var k := 1.0 if _snap or dt <= 0.0 else 1.0 - exp(-dt * SMOOTH)
	_focus_off = _focus_off.lerp(want_off, k)
	_dist = lerpf(_dist, want_dist, k)
	_dir = want_dir if _snap else _dir.slerp(want_dir, k).normalized()
	_snap = false
	_idle += dt
	if _idle > IDLE_DRIFT:
		_drift += dt * DRIFT_RATE
	# Spherical framing keeps the horizon level: heading/elevation of the
	# subject -> opponent line, turned by the orbit offsets.
	var heading := atan2(_dir.x, _dir.z) + BASE_YAW + _yaw + sin(_drift) * DRIFT_YAW
	var elev := clampf(asin(clampf(_dir.y, -1.0, 1.0)) + BASE_PITCH + _pitch, -1.3, 1.3)
	var look := Vector3(sin(heading) * cos(elev), sin(elev), cos(heading) * cos(elev))
	var focus := sp + _focus_off
	cam.fov = FOV
	cam.global_transform = Transform3D(Basis.looking_at(look, Vector3.UP), focus - look * _dist)
