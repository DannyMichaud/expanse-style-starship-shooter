class_name ObserverCamera
extends RefCounted
## Spectator "director": instead of riding one ship, the camera frames where
## the fighting is. Every ship carries a decaying activity score (PDCs firing,
## railgun shots, torpedoes inbound, fresh damage, ships lost nearby). Hot
## ships close together make a scene; the hottest scene is framed whole,
## side-on to the line between the two sides in it, and held for a good while
## before the director moves on to a clearly bigger fight. The camera rides
## the scene's hottest ship (the subject, whose status the HUD shows) so it
## keeps up with ships moving at km/s. The viewer can orbit (mouse), zoom
## (wheel), follow one ship (T) or hand control back to the director (Y).

const HOLD_MIN := 20.0        # s a scene is held before the director may move on
const TAKEOVER := 1.8         # a rival scene must be this much hotter to take the shot
const LOSS_HOLD := 6.0        # s the camera stays on a followed ship that was just destroyed
const HEAT_DECAY := 5.0       # s e-folding time of the activity score
const LOSS_HEAT := 4.0        # activity a ship lost adds to the ships around it
const SCENE_RADIUS := 10000.0 # m: active ships this close together make one scene
const SCENE_PERIOD := 1.0     # s between scene re-evaluations
const SCENE_MAX_DIST := 22000.0  # m: farthest the camera pulls back to fit a scene
const SCENE_YAW := 1.1        # rad: near side-on to the line between the sides
const SCENE_MIN_DIST := 2000.0  # m: a scene is always a wide shot
const SCENE_LIVE := 0.5       # scene heat below which it has died down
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
var _held := 0.0              # s since the director last moved to a new scene
var _scene: Array = []        # ships in the current scene
var _scene_t := 0.0           # s until the scene is re-evaluated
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
	_scene_t = 0.0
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
	_held = HOLD_MIN   # free to cut to the hottest scene right away
	_scene_t = 0.0


## A ship blew up: the fight around it heats up (no cut: a scene elsewhere
## stays on screen). A followed ship is held on for a moment.
func on_ship_lost(s: Ship) -> void:
	for o in battle.ships:
		if o != s and not o.is_out() and o.position.distance_squared_to(s.position) < SCENE_RADIUS * SCENE_RADIUS:
			_heat[o] = _heat.get(o, 0.0) + LOSS_HEAT
	if s == subject and manual:
		_loss_until = battle.time + LOSS_HOLD


## Follows `s`: sweeps over from the current shot if the new one is close
## by, else cuts.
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
	for s in battle.ships:
		if s.is_out():
			_heat.erase(s)
			continue
		_heat[s] = _heat.get(s, 0.0) * decay + _activity(s) * dt
	_held += dt
	if subject != null and not is_instance_valid(subject):
		subject = null
	if manual:
		if subject != null and subject.is_out() and battle.time >= _loss_until:
			auto()
		else:
			return
	_scene_t -= dt
	if _scene_t > 0.0 and subject != null and not subject.is_out():
		return
	_scene_t = SCENE_PERIOD
	_pick_scene()


## Heat of the active ships within SCENE_RADIUS of `p`.
func _heat_near(p: Vector3) -> float:
	var h := 0.0
	for s in _heat:
		if (s as Ship).position.distance_squared_to(p) < SCENE_RADIUS * SCENE_RADIUS:
			h += _heat[s]
	return h


## Keeps the current scene (updating who is in it) unless it has died down or
## a clearly hotter one has been going for a while elsewhere.
func _pick_scene() -> void:
	if _heat.is_empty():
		return
	var best_p := Vector3.ZERO
	var best_h := -1.0
	for s in _heat:
		if _heat[s] < 0.05:
			continue
		var p: Vector3 = (s as Ship).position
		var h := _heat_near(p)
		if h > best_h:
			best_h = h
			best_p = p
	if best_h < 0.0:
		# Nothing going on anywhere: stay put, or start on the biggest ship.
		if subject == null or subject.is_out():
			var big: Ship = null
			for s in _heat:
				if big == null or (s as Ship).length > big.length:
					big = s
			_set_subject(big)
			_scene = [big]
			_snap = true
		return
	# The current scene lives on while its ships are fighting, whoever of
	# them the camera rode.
	var here := _scene_center()
	var cur_h := _heat_near(here) if here != Vector3.INF else 0.0
	var live := cur_h > SCENE_LIVE
	var far := not live or here.distance_to(best_p) > SCENE_RADIUS
	if not live or far and _held > HOLD_MIN and best_h > cur_h * TAKEOVER + 1.0:
		if far:
			_held = 0.0
		here = best_p
	_scene.clear()
	var top: Ship = null
	for s in _heat:
		if (s as Ship).position.distance_squared_to(here) < SCENE_RADIUS * SCENE_RADIUS:
			_scene.append(s)
			if top == null or _heat[s] > _heat[top]:
				top = s
	if top == null:
		return
	# Ride the hottest ship, but don't hop between ships of similar heat.
	if subject == null or subject.is_out() or not _scene.has(subject) or _heat[top] > _heat.get(subject, 0.0) * 2.0:
		_set_subject(top)


## Heat-weighted center of the scene's ships still in the fight (INF if none).
func _scene_center() -> Vector3:
	var c := Vector3.ZERO
	var w := 0.0
	for s in _scene:
		if not is_instance_valid(s) or s.is_out():
			continue
		var h: float = _heat.get(s, 0.0) + 0.01
		c += _pos(s) * h
		w += h
	return c / w if w > 0.0 else Vector3.INF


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
	var base_yaw := BASE_YAW
	var opp := _opponent(subject)
	var c := _scene_center() if not manual else Vector3.INF
	if c != Vector3.INF:
		# The whole scene in frame, side-on to the line between the sides.
		var sides := [Vector3.ZERO, Vector3.ZERO]
		var sw := [0.0, 0.0]
		var spread := 0.0
		var w := 0.0
		for s in _scene:
			if not is_instance_valid(s) or s.is_out():
				continue
			var h: float = _heat.get(s, 0.0) + 0.01
			var p := _pos(s)
			sides[s.faction_id] += p * h
			sw[s.faction_id] += h
			spread += p.distance_squared_to(c) * h
			w += h
		if sw[0] > 0.0 and sw[1] > 0.0:
			var line: Vector3 = sides[1 - subject.faction_id] / sw[1 - subject.faction_id] - sides[subject.faction_id] / sw[subject.faction_id]
			if line.length() > 1.0:
				want_dir = line.normalized()
		elif opp != null:
			want_dir = (_pos(opp) - sp).normalized()
		want_off = c - sp
		want_dist = clampf(sqrt(spread / maxf(w, 1e-3)) * 2.6 + near, maxf(near, SCENE_MIN_DIST), SCENE_MAX_DIST)
		base_yaw = SCENE_YAW
	elif opp != null:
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
	# Either end of the line makes the same side-on shot: take the nearer.
	if base_yaw == SCENE_YAW and not _snap and want_dir.dot(_dir) < 0.0:
		want_dir = -want_dir
	_dir = want_dir if _snap else _dir.slerp(want_dir, k).normalized()
	_snap = false
	_idle += dt
	if _idle > IDLE_DRIFT:
		_drift += dt * DRIFT_RATE
	# Spherical framing keeps the horizon level: heading/elevation of the
	# subject -> opponent line, turned by the orbit offsets.
	var heading := atan2(_dir.x, _dir.z) + base_yaw + _yaw + sin(_drift) * DRIFT_YAW
	var elev := clampf(asin(clampf(_dir.y, -1.0, 1.0)) + BASE_PITCH + _pitch, -1.3, 1.3)
	var look := Vector3(sin(heading) * cos(elev), sin(elev), cos(heading) * cos(elev))
	var focus := sp + _focus_off
	cam.fov = FOV
	cam.global_transform = Transform3D(Basis.looking_at(look, Vector3.UP), focus - look * _dist)
