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
const CLOSE_HOLD := 8.0       # s for each of two views inside the same engagement
const WIDE_HOLD := 3.5        # s for the intervening view of the whole formation
const TAKEOVER := 1.8         # a rival scene must be this much hotter to take the shot
const LOSS_HOLD := 6.0        # s the camera stays on a followed ship that was just destroyed
const HEAT_DECAY := 5.0       # s e-folding time of the activity score
const HEAT_PERIOD := 0.10     # s between ship activity/heat sampling passes (10 Hz)
const LOSS_HEAT := 4.0        # activity a ship lost adds to the ships around it
const SCENE_RADIUS := 10000.0 # m: active ships this close together make one scene
const SCENE_RADIUS_SQ := SCENE_RADIUS * SCENE_RADIUS
const INV_SCENE_RADIUS := 1.0 / SCENE_RADIUS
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
const FOV := 50.0             # Expanse telephoto base lens
const FOV_TIGHT := 35.0       # gentle documentary push-in on PDC walls & railgun duels
const TELE_DIST_SCALE := 1.48 # distance compensation so framing matches wide-angle scale
const LINGER_HOLD := 5.5      # s to linger on ship breakups and catastrophic kills

var battle: Node
var subject: Ship = null
var manual := false           # viewer picked the subject; the director stays off until Y
var _heat: Dictionary = {}    # Ship -> activity score
var _heat_accum := HEAT_PERIOD # forces immediate sample on first frame
var _cached_push := 0.0       # 10 Hz cached combat-intensity telephoto push target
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
# Expanse documentary telephoto feel: floating drift, combat push-in, breakup linger.
var _fov := FOV
var _tele_push := 0.0
var _float_t := 0.0
var _establishing := false
var _shot_start := 0.0
var _shot_yaw := 0.98
var _flip_bias := 0.0
var _shock := 0.0
var _jitter := RandomNumberGenerator.new()
var _attached_mask: Dictionary = {}   # Ship -> last seen ShipStructure.attached bitmask
var _linger_until := -1.0
var _linger_pos := Vector3.ZERO
var _linger_vel := Vector3.ZERO
var _linger_dist := 450.0
var _linger_subject: Ship = null
var wide_focus := Vector3.ZERO
var _wide_init := false

# Reusable scratch buffers for single-pass scene framing & spatial scene picking.
var _scene_pos := PackedVector3Array()
var _scene_w := PackedFloat32Array()


func _init(p_battle: Node) -> void:
	battle = p_battle


## Starts over on `s` (or the director's pick) with a hard cut.
func reset(s: Ship) -> void:
	subject = s
	manual = false
	_held = 0.0
	_scene_t = 0.0
	_heat_accum = HEAT_PERIOD
	_cached_push = 0.0
	_snap = true
	_fov = FOV
	_tele_push = 0.0
	_flip_bias = 0.0
	_float_t = 0.0
	_shot_start = 0.0
	_establishing = false
	_shock = 0.0
	_scene.clear()
	_heat.clear()
	_linger_until = -1.0
	_linger_subject = null
	_attached_mask.clear()


func orbit(rel: Vector2) -> void:
	_yaw -= rel.x * 0.004
	_pitch = clampf(_pitch - rel.y * 0.004, -1.2, 1.2)
	_idle = 0.0


func zoom(factor: float) -> void:
	_idle = 0.0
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
	_linger_until = -1.0
	_linger_subject = null
	manual = true


func auto() -> void:
	manual = false
	_held = HOLD_MIN   # free to cut to the hottest scene right away
	_scene_t = 0.0


## A ship blew up: the fight around it heats up (no cut: a scene elsewhere
## stays on screen). A ship lost in the current shot gets a dramatic linger.
func on_ship_lost(s: Ship) -> void:
	var sp := s.position
	for f in 2:
		for o: Ship in battle.index.live[f]:
			if o != s and o.position.distance_squared_to(sp) < SCENE_RADIUS_SQ:
				_heat[o] = _heat.get(o, 0.0) + LOSS_HEAT
	if s == subject or _scene.has(s):
		_start_linger(s, 1.0)
	if s == subject and manual:
		_loss_until = battle.time + LOSS_HOLD


func _start_linger(s: Ship, shock_amt: float) -> void:
	# Other losses in a dense formation shouldn't drag the camera away
	# from the first rupture, or away from a ship the viewer chose.
	if s != subject and (manual or _idle < IDLE_DRIFT or battle.time < _linger_until):
		return
	if s != subject:
		_snap = true
	_linger_subject = s
	_linger_pos = _pos(s)
	_linger_vel = s.velocity
	_linger_dist = clampf(s.radius * 5.2 + 240.0, 320.0, 1800.0)
	_linger_until = battle.time + LINGER_HOLD
	_shock = maxf(_shock, shock_amt)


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
	_shot_start = _float_t


func _pos(s: Ship) -> Vector3:
	return s.get_global_transform_interpolated().origin


## How much is happening around `s` right now.
func _activity(s: Ship, btime: float) -> float:
	var a := 2.0 * s.incoming
	for p in s.pdcs:
		if p.firing:
			a += 1.0
	for r in s.railguns:
		if r.charge < 0.25:
			a += 3.0
	var since := btime - s.last_damage_time
	if since < 3.0:
		a += 6.0 * (1.0 - since / 3.0)
	return a


func _update_director(dt: float) -> void:
	var btime: float = battle.time
	_heat_accum += dt
	if _heat_accum >= HEAT_PERIOD or _heat.is_empty():
		var hdt := _heat_accum
		_heat_accum = 0.0
		var decay := exp(-hdt / HEAT_DECAY)
		for s in battle.ships:
			if s.is_out():
				_heat.erase(s)
				_attached_mask.erase(s)
				continue
			var att: int = s.structure.attached
			if _attached_mask.has(s) and int(_attached_mask[s]) != att:
				# Structural breakup: boost heat and linger if it's in our current shot.
				_heat[s] = _heat.get(s, 0.0) + LOSS_HEAT * 0.85
				if s == subject or _scene.has(s):
					_start_linger(s, 0.7)
			_attached_mask[s] = att
			_heat[s] = _heat.get(s, 0.0) * decay + _activity(s, btime) * hdt
		# Update telephoto combat-intensity push at the same 10 Hz cadence.
		var pdc_wall := 0
		var torp_in := 0
		var rail_duel := 0
		if not _scene.is_empty() and not manual:
			for s in _scene:
				if not is_instance_valid(s) or s.is_out():
					continue
				torp_in += s.incoming
				for p in s.pdcs:
					if p.firing:
						pdc_wall += 1
				for r in s.railguns:
					if r.charge < 0.35:
						rail_duel += 1
				if btime - s.last_damage_time < 2.2:
					rail_duel += 1
		elif subject != null and is_instance_valid(subject) and not subject.is_out():
			torp_in = subject.incoming
			for p in subject.pdcs:
				if p.firing:
					pdc_wall += 1
			for r in subject.railguns:
				if r.charge < 0.35:
					rail_duel += 1
			if btime - subject.last_damage_time < 2.2:
				rail_duel += 1
		_cached_push = clampf(pdc_wall * 0.14 + torp_in * 0.18 + rail_duel * 0.34, 0.0, 1.0)

	_held += dt
	if subject != null and not is_instance_valid(subject):
		subject = null
	if _linger_subject != null and not is_instance_valid(_linger_subject):
		_linger_subject = null
	if manual:
		if subject != null and subject.is_out() and btime >= _loss_until:
			auto()
		else:
			return
	# Hold the shot while lingering on a dramatic breakup or detonation.
	if btime < _linger_until and subject != null:
		return
	_scene_t -= dt
	if _scene_t > 0.0 and subject != null and not subject.is_out():
		return
	_scene_t = SCENE_PERIOD
	_pick_scene()


static func _cell_of(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x * INV_SCENE_RADIUS), floori(p.y * INV_SCENE_RADIUS), floori(p.z * INV_SCENE_RADIUS))


## Heat of active ships within SCENE_RADIUS of `p`, using a prebuilt 10 km spatial hash.
func _heat_near_cells(p: Vector3, cells: Dictionary) -> float:
	var c := _cell_of(p)
	var h := 0.0
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				var bucket: Variant = cells.get(Vector3i(c.x + dx, c.y + dy, c.z + dz))
				if bucket == null:
					continue
				for s: Ship in bucket:
					if s.position.distance_squared_to(p) < SCENE_RADIUS_SQ:
						h += float(_heat[s])
	return h


## Keeps the current scene (updating who is in it) unless it has died down or
## a clearly hotter one has been going for a while elsewhere.
func _pick_scene() -> void:
	if _heat.is_empty():
		return
	# Build a 10 km spatial hash of hot ships in O(N) and track hottest ship per cell.
	var cells: Dictionary = {}      # Vector3i -> Array[Ship]
	var cell_top: Dictionary = {}   # Vector3i -> Ship
	for s in _heat:
		var hs: float = _heat[s]
		var sh: Ship = s
		var key := _cell_of(sh.position)
		if cells.has(key):
			(cells[key] as Array).append(sh)
		else:
			cells[key] = [sh]
		if hs >= 0.05:
			var prev: Variant = cell_top.get(key)
			if prev == null or hs > float(_heat[prev]):
				cell_top[key] = sh

	var best_p := Vector3.ZERO
	var best_h := -1.0
	for key in cell_top:
		var sh: Ship = cell_top[key]
		var p := sh.position
		var h := _heat_near_cells(p, cells)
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
	var cur_h := _heat_near_cells(here, cells) if here != Vector3.INF else 0.0
	var live := cur_h > SCENE_LIVE
	var far := not live or here.distance_squared_to(best_p) > SCENE_RADIUS_SQ
	if not live or (far and _held > HOLD_MIN and best_h > cur_h * TAKEOVER + 1.0):
		if far:
			_held = 0.0
		here = best_p
	_scene.clear()
	var top: Ship = null
	var top_h := -1.0
	var hc := _cell_of(here)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				var bucket: Variant = cells.get(Vector3i(hc.x + dx, hc.y + dy, hc.z + dz))
				if bucket == null:
					continue
				for sh: Ship in bucket:
					if sh.position.distance_squared_to(here) < SCENE_RADIUS_SQ:
						_scene.append(sh)
						var sh_h: float = _heat[sh]
						if top == null or sh_h > top_h:
							top = sh
							top_h = sh_h
	if top == null:
		return
	if subject == null or subject.is_out():
		_set_subject(top)
	elif not _scene.has(subject):
		# The hottest cluster can move on the very next heat sample after
		# a cut. Don't show a handful of frames of the old group.
		if _establishing or _float_t - _shot_start >= 0.5 * CLOSE_HOLD:
			_set_subject(top)
	elif not _establishing and _idle > IDLE_DRIFT and _float_t - _shot_start >= CLOSE_HOLD:
		# Leave time to read the shot before the next wide. A busy capital
		# can dominate aggregate activity for the entire encounter. Show
		# the other end of the exchange, giving fresh damage priority.
		if _sequence_time() > 1.5 * CLOSE_HOLD:
			return
		var next: Ship = null
		var best := maxf(0.5, top_h * 0.05)
		for sh: Ship in _scene:
			if sh == subject:
				continue
			var interest := _interest(sh)
			if interest > best:
				next = sh
				best = interest
		if next != null:
			_snap = true
			_set_subject(next)


func _sequence_time() -> float:
	return fmod(_float_t, 2.0 * CLOSE_HOLD + WIDE_HOLD)


func _interest(s: Ship) -> float:
	var since: float = battle.time - s.last_damage_time
	var activity := float(_heat.get(s, 0.0)) + 12.0 * clampf(1.0 - since / 2.5, 0.0, 1.0)
	if s == subject:
		return activity * 0.42
	return activity * (1.35 if s.class_id != subject.class_id else 1.0)


## Heat-weighted center of the scene's ships still in the fight (INF if none).
func _scene_center() -> Vector3:
	var c := Vector3.ZERO
	var w := 0.0
	for s in _scene:
		if not is_instance_valid(s) or s.is_out():
			continue
		var h: float = float(_heat.get(s, 0.0)) + 0.01
		c += _pos(s) * h
		w += h
	return c / w if w > 0.0 else Vector3.INF


## Who the subject is fighting: its target, else the nearest enemy.
func _opponent(s: Ship) -> Ship:
	if s.target != null and is_instance_valid(s.target) and not s.target.is_out():
		return s.target
	var best: Ship = null
	var best_d := INF
	var sp := s.position
	for e in battle.index.live[1 - s.faction_id]:
		var o: Ship = e
		var d := o.position.distance_squared_to(sp)
		if d < best_d:
			best_d = d
			best = o
	return best


## Pick a shoulder once per cut. A raking sun reveals the relief between
## plates, and an oblique view keeps the length of the hull readable.
func _choose_yaw(aim: Vector3) -> float:
	var heading := atan2(aim.x, aim.z)
	var elev := clampf(asin(clampf(aim.y, -1.0, 1.0)) + BASE_PITCH, -1.3, 1.3)
	var sun: Vector3 = battle.SUN_DIR.normalized()
	var axis := subject.get_global_transform_interpolated().basis.z
	var best := -INF
	var angle := 0.98
	for yaw: float in [0.98, -0.98, 1.96, -1.96]:
		var h := heading + yaw + sin(_drift) * DRIFT_YAW
		var view := Vector3(sin(h) * cos(elev), sin(elev), cos(h) * cos(elev))
		var end_on := absf(view.dot(axis))
		var score := -absf(view.dot(sun) + 0.45) - 1.6 * end_on * end_on
		if score > best:
			best = score
			angle = yaw
	return angle


## Solve each frustum plane for the camera distance. Include the depth
## of every corner: a bow swinging toward the lens grows in perspective.
static func fit_distance(box: AABB, to_eye: Transform3D, fov_y: float, aspect: float) -> float:
	var inv_height := 1.0 / (0.88 * tan(deg_to_rad(fov_y * 0.5)))
	var inv_width := inv_height / aspect
	var required := 0.0
	for i in 8:
		var p := to_eye * box.get_endpoint(i)
		required = maxf(required, p.z + maxf(absf(p.x) * inv_width, absf(p.y) * inv_height))
	return required


## Places `cam` for this frame (called every rendered frame).
func update_camera(cam: Camera3D, dt: float) -> void:
	if Game.observer_wide:
		_update_wide_camera(cam, dt)
		return
	_update_director(dt)
	if subject == null:
		return
	var lingering: bool = float(battle.time) < _linger_until and _idle > 1.5
	if not lingering and _linger_until >= 0.0 and battle.time >= _linger_until:
		# The old subject can now be kilometres from the breakup.
		if _linger_subject != subject and _idle > IDLE_DRIFT and not manual:
			_snap = true
			_shot_start = _float_t
		_linger_until = -1.0
		_linger_subject = null

	# On a fleet-scale engagement a heat-weighted centre can lie several
	# kilometres from every hull in the shot. Use the chosen ship as the
	# foreground subject, with short establishing cuts for bearings.
	# Keep manual follow and the dedicated wide camera independent.
	var wide := not manual and not lingering and _idle > IDLE_DRIFT and _sequence_time() >= 2.0 * CLOSE_HOLD
	if wide != _establishing:
		_establishing = wide
		_snap = true
		if not wide and not lingering and not manual and _idle > IDLE_DRIFT:
			# Cut directly from the wide to an active survivor, avoiding
			# a momentary return to the previous subject before switching.
			var hot := -1.0
			var busiest: Ship = null
			for s: Ship in _scene:
				if not is_instance_valid(s) or s.is_out():
					continue
				var interest := _interest(s)
				if interest > hot:
					hot = interest
					busiest = s
			_set_subject(busiest)
			_shot_start = _float_t

	var sp := _pos(subject)
	var near := subject.radius * 3.0 + 150.0
	var want_dir := -subject.global_basis.z
	var want_off := Vector3.ZERO
	var want_dist := near * 1.3
	var base_yaw := BASE_YAW
	var opp := _opponent(subject)

	# Detect high-rate flip-and-burn passes for dramatic three-quarter framing.
	var flipping := subject.alive and not subject.derelict and (
		subject.ang_vel.length_squared() > 0.0625 or
		(subject.g_load > 4.0 and subject.velocity.length_squared() > 6400.0 and subject.forward().dot(subject.velocity.normalized()) < 0.25))
	_flip_bias = lerpf(_flip_bias, 1.0 if flipping else 0.0, minf(1.0, dt * 1.4)) if dt > 0.0 else 0.0

	if lingering:
		if _linger_subject != null and is_instance_valid(_linger_subject) and _linger_subject.alive:
			_linger_pos = _pos(_linger_subject)
			_linger_vel = _linger_subject.velocity
		else:
			_linger_pos += _linger_vel * dt
		want_off = _linger_pos - sp
		want_dist = _linger_dist
		if opp != null:
			var sep_v := _pos(opp) - _linger_pos
			if sep_v.length_squared() > 1.0:
				want_dir = sep_v.normalized()
		base_yaw = 0.65
	else:
		# Single-pass scene center, side vectors, and spread (avoids calling _pos twice per ship).
		var w := 0.0
		var c_sum := Vector3.ZERO
		var side0 := Vector3.ZERO
		var side1 := Vector3.ZERO
		var sw0 := 0.0
		var sw1 := 0.0
		var cnt := 0
		if wide and not _scene.is_empty():
			if _scene_pos.size() < _scene.size():
				_scene_pos.resize(_scene.size())
				_scene_w.resize(_scene.size())
			for s in _scene:
				if not is_instance_valid(s) or s.is_out():
					continue
				var sh: Ship = s
				var h: float = float(_heat.get(sh, 0.0)) + 0.01
				var p := _pos(sh)
				_scene_pos[cnt] = p
				_scene_w[cnt] = h
				cnt += 1
				c_sum += p * h
				w += h
				if sh.faction_id == 0:
					side0 += p * h
					sw0 += h
				else:
					side1 += p * h
					sw1 += h
		if w > 0.0:
			var c := c_sum / w
			var spread := 0.0
			for i in cnt:
				spread += _scene_pos[i].distance_squared_to(c) * _scene_w[i]
			if sw0 > 0.0 and sw1 > 0.0:
				var line := (side1 / sw1 - side0 / sw0) if subject.faction_id == 0 else (side0 / sw0 - side1 / sw1)
				if line.length_squared() > 1.0:
					want_dir = line.normalized()
			elif opp != null:
				want_dir = (_pos(opp) - sp).normalized()
			want_off = c - sp
			want_dist = clampf(sqrt(spread / maxf(w, 1e-3)) * 2.6 + near, maxf(near, SCENE_MIN_DIST), SCENE_MAX_DIST)
			base_yaw = SCENE_YAW
		elif not manual:
			# Frame relative to real hull size, even for a small escort.
			# The optical push tightens the shot when combat picks up.
			var extent := maxf(subject.length, 1.8 * subject.radius)
			want_dist = extent * 1.09
			if opp != null:
				var aim := sp.direction_to(_pos(opp))
				if aim != Vector3.ZERO:
					want_dir = aim
					want_off = aim * (0.11 * extent)
			if _snap and _idle > IDLE_DRIFT:
				_shot_yaw = _choose_yaw(want_dir)
			base_yaw = _shot_yaw
		elif opp != null:
			var op := _pos(opp)
			var sep := sp.distance_to(op)
			if sep > 1.0:
				want_dir = (op - sp) / sep
				# Up close both ships share the frame; farther out it becomes an
				# over-the-shoulder shot with the opponent in the background.
				want_off = want_dir * minf(sep * 0.4, near * 0.6)
				want_dist = clampf(sep * 0.8, near, near * 1.3)
		if _flip_bias > 0.02:
			want_dist *= lerpf(1.0, 0.82, _flip_bias)
			base_yaw = lerpf(base_yaw, signf(base_yaw) * 0.85, _flip_bias * 0.45)

	want_dist *= TELE_DIST_SCALE * _zoom
	var k := 1.0 if _snap or dt <= 0.0 else 1.0 - exp(-dt * (SMOOTH * (0.85 if lingering else 1.0)))
	_focus_off = _focus_off.lerp(want_off, k)
	_dist = lerpf(_dist, want_dist, k)
	# Either end of the line makes the same side-on shot: take the nearer.
	if base_yaw == SCENE_YAW and not _snap and want_dir.dot(_dir) < 0.0:
		want_dir = -want_dir
	_dir = want_dir if _snap else _dir.slerp(want_dir, k).normalized()

	var push_target := _cached_push
	if lingering:
		push_target = maxf(push_target, 0.72)
	elif _flip_bias > 0.2:
		push_target = maxf(push_target, 0.35 * _flip_bias)
	_tele_push = push_target if _snap or dt <= 0.0 else lerpf(_tele_push, push_target, minf(1.0, dt * 1.1))
	var fov_want := lerpf(FOV, FOV_TIGHT, _tele_push)
	_fov = fov_want if _snap or dt <= 0.0 else lerpf(_fov, fov_want, minf(1.0, dt * 1.6))
	_snap = false

	_idle += dt
	if _idle > IDLE_DRIFT:
		_drift += dt * DRIFT_RATE
	_float_t += dt

	# Subtle Expanse documentary long-lens floating micro-drift.
	var float_amp := clampf(_idle * 0.5, 0.0, 1.0)
	var micro_yaw := (sin(_float_t * 0.41) * 0.009 + sin(_float_t * 0.93 + 1.4) * 0.004) * float_amp
	var micro_pitch := (sin(_float_t * 0.33 + 0.8) * 0.007 + sin(_float_t * 0.79 + 2.6) * 0.003) * float_amp
	var micro_roll := (sin(_float_t * 0.27 + 2.1) * 0.015 + sin(_float_t * 0.61) * 0.005) * float_amp
	if _shock > 0.0:
		micro_yaw += _jitter.randf_range(-0.004, 0.004) * _shock
		micro_pitch += _jitter.randf_range(-0.004, 0.004) * _shock
		_shock = maxf(0.0, _shock - dt * 2.0)

	# Spherical framing keeps the horizon mostly level with organic micro-drift.
	var heading := atan2(_dir.x, _dir.z) + base_yaw + _yaw + sin(_drift) * DRIFT_YAW + micro_yaw
	var elev := clampf(asin(clampf(_dir.y, -1.0, 1.0)) + BASE_PITCH + _pitch + micro_pitch, -1.3, 1.3)
	var cos_e := cos(elev)
	var look := Vector3(sin(heading) * cos_e, sin(elev), cos(heading) * cos_e)
	var focus := sp + _focus_off
	cam.fov = _fov
	var cam_b := (Basis.looking_at(look, Vector3.UP) * Basis(Vector3.FORWARD, micro_roll)).orthonormalized()
	if not manual and not wide and not lingering:
		var size := cam.get_viewport().get_visible_rect().size
		var xf := subject.get_global_transform_interpolated()
		var to_eye := Transform3D(cam_b.transposed() * xf.basis, cam_b.transposed() * -_focus_off)
		var safe := fit_distance(subject.hull_mesh.mesh.get_aabb(), to_eye, _fov, size.aspect())
		# Ease back in via _dist's usual smoothing. Keep the viewer's
		# deliberate close zoom available even with auto follow enabled.
		_dist = maxf(_dist, safe * minf(_zoom, 1.0))
	cam.global_transform = Transform3D(cam_b, focus - look * _dist)


## Panoramic fleet-scale camera framing both opposing fleets and the killzone between them.
func _update_wide_camera(cam: Camera3D, dt: float) -> void:
	var c0 := Vector3.ZERO
	var c1 := Vector3.ZERO
	var n0 := 0
	var n1 := 0
	for s: Ship in battle.ships:
		if not is_instance_valid(s) or s.is_out():
			continue
		var p := _pos(s)
		if s.faction_id == 0:
			c0 += p
			n0 += 1
		else:
			c1 += p
			n1 += 1
	if n0 == 0 and n1 == 0:
		return
	if n0 > 0:
		c0 /= float(n0)
	else:
		c0 = c1 / float(n1)
	if n1 > 0:
		c1 /= float(n1)
	else:
		c1 = c0
	var r0_sq := 0.0
	var r1_sq := 0.0
	for s: Ship in battle.ships:
		if not is_instance_valid(s) or s.is_out():
			continue
		var p := _pos(s)
		if s.faction_id == 0:
			r0_sq += p.distance_squared_to(c0)
		else:
			r1_sq += p.distance_squared_to(c1)
	var r0 := sqrt(r0_sq / maxf(float(n0), 1.0))
	var r1 := sqrt(r1_sq / maxf(float(n1), 1.0))
	var focus_want := (c0 + c1) * 0.5
	var diff := c1 - c0
	var sep := diff.length()
	var axis := diff / sep if sep > 10.0 else Vector3.FORWARD
	var yaw_side := 1.18
	var span := sep * sin(yaw_side) + (r0 + r1) * 1.15
	var dist_want := clampf(span * 0.62, 6500.0, 34000.0)
	if not _wide_init or dt <= 0.0:
		wide_focus = focus_want
		_dist = dist_want
		_dir = axis
		_wide_init = true
	else:
		var k := 1.0 - exp(-dt * 1.1)
		wide_focus = wide_focus.lerp(focus_want, k)
		_dist = lerpf(_dist, dist_want, k)
		if axis.dot(_dir) < 0.0:
			axis = -axis
		_dir = _dir.slerp(axis, k).normalized()
	_float_t += dt
	var sweep := sin(_float_t * 0.055) * 0.20
	var heading := atan2(_dir.x, _dir.z) + yaw_side + sweep
	var elev := clampf(asin(clampf(_dir.y, -1.0, 1.0)) - 0.24 + sin(_float_t * 0.04) * 0.03, -0.8, 0.8)
	var cos_e := cos(elev)
	var look := Vector3(sin(heading) * cos_e, sin(elev), cos(heading) * cos_e)
	cam.fov = 50.0
	var cam_b := Basis.looking_at(look, Vector3.UP).orthonormalized()
	cam.global_transform = Transform3D(cam_b, wide_focus - look * _dist)
