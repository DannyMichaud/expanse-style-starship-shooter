class_name ObserverCamera
extends RefCounted
## Spectator "director": instead of riding one ship, the camera frames where
## the fighting is. Every ship carries a decaying activity score (PDCs firing,
## railgun shots, torpedoes inbound, fresh damage, ships lost nearby). Hot
## ships close together make a scene. Alternate closer views with a shot
## looking down the formation, keeping the current ship in the foreground.
## The camera rides the subject (whose status the HUD shows) so it
## keeps up with ships moving at km/s. The viewer can orbit (mouse), zoom
## (wheel), follow one ship (T) or hand control back to the director (Y).

const HOLD_MIN := 20.0        # s a scene is held before the director may move on
const CLOSE_HOLD := 8.0       # s for each of two views inside the same engagement
const WIDE_HOLD := 3.5        # s for a view along the formation
const FORMATION_FOV := 17.0   # compress the range between foreground and escort
const OPENING_FOV := 16.0
const OPENING_DISTANCE := 3.16
const COMPANION_WEIGHT := 1.4
const SECOND_COMPANION := 0.35
const NO_VIEW := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
const TAKEOVER := 1.8         # a rival scene must be this much hotter to take the shot
const LOSS_HOLD := 6.0        # s the camera stays on a followed ship that was just destroyed
const HEAT_DECAY := 5.0       # s e-folding time of the activity score
const HEAT_PERIOD := 0.10     # s between ship activity/heat sampling passes (10 Hz)
const LOSS_HEAT := 4.0        # activity a ship lost adds to the ships around it
const SCENE_RADIUS := 10000.0 # m: active ships this close together make one scene
const SCENE_RADIUS_SQ := SCENE_RADIUS * SCENE_RADIUS
const INV_SCENE_RADIUS := 1.0 / SCENE_RADIUS
const SCENE_PERIOD := 1.0     # s between scene re-evaluations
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
var _heat: Dictionary = {}             # optional test/external override (empty in normal play)
var _heat_arr := PackedFloat32Array() # battle_idx -> activity score
var _heat_live := PackedByteArray()   # battle_idx -> 1 if active in heat table
var _heat_has_any := false
var _heat_accum := HEAT_PERIOD # forces immediate sample on first frame
var _obs_rh_checked := false
var _obs_rh_ok := false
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
var _pass_axis := Vector3.FORWARD
var _pass_slide := Vector3.ZERO
var _pass_reverse := false
var _opening := false
var _view_yaw := BASE_YAW
var _view_pitch := BASE_PITCH
var _flip_bias := 0.0
var _shock := 0.0
var _shock_age := 0.0
var _att_arr := PackedInt32Array()      # battle_idx -> last seen ShipStructure.attached bitmask
var _att_init := PackedByteArray()      # battle_idx -> 1 if _att_arr initialized
var _linger_until := -1.0
var _linger_pos := Vector3.ZERO
var _linger_vel := Vector3.ZERO
var _linger_dist := 450.0
var _linger_subject: Ship = null
var wide_focus := Vector3.ZERO
var _wide_init := false

# A fixed lens and heading for one tracking pass. The escort can move
# independently through the frame after the camera has picked its line.
var _formation_basis := Basis.IDENTITY
var _formation_side := 1.0
var _formation_aspect := 0.0


func _init(p_battle: Node) -> void:
	battle = p_battle


## The ship currently framed by the camera: `_linger_subject` during a breakup
## linger, otherwise `subject`. Used for LOD, view-focus, and fracture priority.
func active_subject() -> Ship:
	if _linger_subject != null and is_instance_valid(_linger_subject) \
			and float(battle.time) < _linger_until and _idle > 1.5:
		return _linger_subject
	return subject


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
	_pass_slide = Vector3.ZERO
	_pass_reverse = false
	_opening = false
	_establishing = false
	_shock = 0.0
	_scene.clear()
	_heat.clear()
	_heat_arr.resize(0)
	_heat_live.resize(0)
	_heat_has_any = false
	_linger_until = -1.0
	_linger_subject = null
	_att_arr.resize(0)
	_att_init.resize(0)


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
	var sp := s.sim_pos
	for f in 2:
		for o: Ship in battle.index.live[f]:
			if o != s and o.sim_pos.distance_squared_to(sp) < SCENE_RADIUS_SQ:
				var bi := o.battle_idx
				if bi >= 0 and bi < _heat_arr.size():
					_heat_arr[bi] += LOSS_HEAT
					_heat_live[bi] = 1
					_heat_has_any = true
	if s == subject or _scene.has(s):
		_start_linger(s, 1.0)
	if s == subject and manual:
		_loss_until = battle.time + LOSS_HOLD


func _start_linger(s: Ship, shock_amt: float) -> void:
	# Other losses in a dense formation shouldn't drag the camera away
	# from the first rupture, or away from a ship the viewer chose.
	if s != subject and (manual or _idle < IDLE_DRIFT or battle.time < _linger_until):
		return
	if s != subject or (_linger_subject != null and _linger_subject != s):
		_snap = true
	_linger_subject = s
	_linger_pos = _pos(s)
	_linger_vel = s.velocity
	# Leave room for separating pieces without losing small escorts
	# inside a fixed, capital-sized margin.
	_linger_dist = maxf(s.length, 1.8 * s.radius) * lerpf(1.18, 1.71, shock_amt) + 8.0
	_linger_until = battle.time + LINGER_HOLD
	_shock = maxf(_shock, shock_amt)
	_shock_age = 0.0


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
	s.sync_node_pose()
	return s.prev_position.lerp(s.sim_pos, Engine.get_physics_interpolation_fraction())


## How much is happening around `s` right now.
func _activity(s: Ship, btime: float) -> float:
	var a := 2.0 * s.incoming
	if s.lod_near:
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
	var bships: Array = battle.ships
	var sn := bships.size()
	var heat_p := 0.25 if sn >= 600 else HEAT_PERIOD
	_heat_accum += dt
	if _heat_accum >= heat_p or not _heat_has_any:
		var hdt := _heat_accum
		_heat_accum = 0.0
		var decay := exp(-hdt / HEAT_DECAY)
		if _heat_arr.size() != sn:
			_heat_arr.resize(sn); _heat_arr.fill(0.0)
			_heat_live.resize(sn); _heat_live.fill(0)
			_att_arr.resize(sn); _att_arr.fill(0)
			_att_init.resize(sn); _att_init.fill(0)
		var r_heat := PackedFloat32Array()
		var use_nat_rh := false
		if sn >= 200 and battle._batch != null and battle._batch.rail_fleet_ready and OS.get_environment("FLIP_NO_NATIVE") != "1":
			if not _obs_rh_checked:
				_obs_rh_checked = true
				_obs_rh_ok = ClassDB.class_has_method(&"FleetBroadphase", &"obs_rail_heat")
			if _obs_rh_ok:
				var rh_v: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"obs_rail_heat", sn)
				if rh_v is PackedFloat32Array and (rh_v as PackedFloat32Array).size() == sn:
					r_heat = rh_v
					use_nat_rh = true
		var any_live := false
		for i in sn:
			var s: Ship = bships[i]
			if not s.alive or s.derelict:
				if _heat_live[i] != 0:
					_heat_live[i] = 0
					_heat_arr[i] = 0.0
					_att_init[i] = 0
				continue
			any_live = true
			var att: int = s.structure.attached
			var h_cur := _heat_arr[i]
			if _att_init[i] != 0 and _att_arr[i] != att:
				# Structural breakup: boost heat and linger if it's in our current shot.
				h_cur += LOSS_HEAT * 0.85
				if s == subject or _scene.has(s):
					_start_linger(s, 0.7)
			_att_arr[i] = att
			_att_init[i] = 1
			var a := 2.0 * float(s.incoming)
			if s.lod_near:
				for p in s.pdcs:
					if p.firing:
						a += 1.0
			if use_nat_rh:
				a += r_heat[i]
			else:
				for r in s.railguns:
					if r.charge < 0.25:
						a += 3.0
			var since := btime - s.last_damage_time
			if since < 3.0:
				a += 6.0 * (1.0 - since / 3.0)
			_heat_arr[i] = h_cur * decay + a * hdt
			_heat_live[i] = 1
		_heat_has_any = any_live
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
					if s.sim_pos.distance_squared_to(p) < SCENE_RADIUS_SQ:
						h += _heat_arr[s.battle_idx]
	return h


## Keeps the current scene (updating who is in it) unless it has died down or
## a clearly hotter one has been going for a while elsewhere.
func _pick_scene() -> void:
	if not _heat.is_empty():
		var bsn := (battle.ships as Array).size()
		if _heat_arr.size() < bsn:
			_heat_arr.resize(bsn); _heat_live.resize(bsn)
		for k in _heat:
			var sh_k: Ship = k
			if sh_k != null and sh_k.battle_idx >= 0 and sh_k.battle_idx < bsn:
				_heat_arr[sh_k.battle_idx] = float(_heat[k])
				_heat_live[sh_k.battle_idx] = 1
				_heat_has_any = true
	if not _heat_has_any:
		return
	# Build a 10 km spatial hash of hot ships in O(N), accumulating total heat
	# per cell so neighbor-heat evaluation is O(cells) instead of O(cells * N).
	var cells: Dictionary = {}      # Vector3i -> Array[Ship]
	var cell_heat: Dictionary = {}  # Vector3i -> float
	var cell_top: Dictionary = {}   # Vector3i -> Ship
	var bships: Array = battle.ships
	var sn := mini(bships.size(), _heat_live.size())
	for i in sn:
		if _heat_live[i] == 0:
			continue
		var hs := _heat_arr[i]
		var sh: Ship = bships[i]
		var key := _cell_of(sh.sim_pos)
		if cells.has(key):
			(cells[key] as Array).append(sh)
			cell_heat[key] = float(cell_heat[key]) + hs
		else:
			cells[key] = [sh]
			cell_heat[key] = hs
		if hs >= 0.05:
			var prev: Variant = cell_top.get(key)
			if prev == null or hs > _heat_arr[(prev as Ship).battle_idx]:
				cell_top[key] = sh

	var best_p := Vector3.ZERO
	var best_h := -1.0
	for key in cell_top:
		var ck: Vector3i = key
		var h := 0.0
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var ch: Variant = cell_heat.get(Vector3i(ck.x + dx, ck.y + dy, ck.z + dz))
					if ch != null:
						h += float(ch)
		if h > best_h:
			best_h = h
			best_p = (cell_top[key] as Ship).sim_pos
	if best_h < 0.0:
		# Nothing going on anywhere: stay put, or start on the biggest ship.
		if subject == null or subject.is_out():
			var big: Ship = null
			for i in sn:
				if _heat_live[i] != 0:
					var s: Ship = bships[i]
					if big == null or s.length > big.length:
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
					if sh.sim_pos.distance_squared_to(here) < SCENE_RADIUS_SQ:
						_scene.append(sh)
						var sh_h := _heat_arr[sh.battle_idx]
						if top == null or sh_h > top_h:
							top = sh
							top_h = sh_h
	if top == null:
		return
	if subject == null or subject.is_out():
		_set_subject(top)
	elif _establishing:
		return  # The tracked ship may move into the adjacent cell mid-shot.
	elif not _scene.has(subject):
		# The hottest cluster can move on the very next heat sample after
		# a cut. Don't show a handful of frames of the old group.
		if _float_t - _shot_start >= 0.5 * CLOSE_HOLD:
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
	var bi := s.battle_idx
	var h_val := _heat_arr[bi] if (bi >= 0 and bi < _heat_arr.size() and _heat_live[bi] != 0) else 0.0
	var activity := h_val + 12.0 * clampf(1.0 - since / 2.5, 0.0, 1.0)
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
		var bi := (s as Ship).battle_idx
		var h := (_heat_arr[bi] if (bi >= 0 and bi < _heat_arr.size() and _heat_live[bi] != 0) else 0.0) + 0.01
		c += _pos(s) * h
		w += h
	return c / w if w > 0.0 else Vector3.INF


## Who the subject is fighting: its target, else the nearest enemy.
func _opponent(s: Ship) -> Ship:
	if s.target != null and is_instance_valid(s.target) and not s.target.is_out():
		return s.target
	var best: Ship = null
	var best_d := INF
	var sp := s.sim_pos
	for e in battle.index.live[1 - s.faction_id]:
		var o: Ship = e
		var d := o.sim_pos.distance_squared_to(sp)
		if d < best_d:
			best_d = d
			best = o
	return best


## Estimate how much of the broad plating faces both the lens and the
## sun. A bright rim on an otherwise dark plan view scores poorly even
## when the overall angle to the sun would suggest a good shot.
static func plating_light(hull: Basis, eye: Vector3, sun: Vector3) -> float:
	var v := hull.transposed() * eye
	var l := hull.transposed() * sun
	return maxf(v.x * l.x, 0.0) + maxf(v.y * l.y, 0.0) + 0.24 * maxf(v.z * l.z, 0.0)


## A separate, smaller silhouette in the open part of the frame gives
## a tracking shot scale. Predict its position partway into the take.
## The prediction only selects a shoulder at a cut. The actual escort
## is free to overtake, drop behind or leave the frame.
static func companion_score(view: Basis, distance: float, tangent: Vector2,
		centers: PackedVector3Array, spans: PackedVector3Array, travel: PackedVector3Array) -> float:
	var best := 0.0
	var next := 0.0
	var to_eye := view.transposed()
	for i in centers.size():
		var p := to_eye * centers[i]
		p.z -= distance
		if -p.z < distance * 1.08:
			continue
		var reach := -p.z * tangent
		if absf(p.x) > reach.x * 1.2 or absf(p.y) > reach.y * 1.2:
			continue
		var span := to_eye * spans[i]
		var width := Vector2(absf(span.x), absf(span.y)) / reach
		var size := smoothstep(0.039, 0.111, width.length())
		if size <= 0.0:
			continue
		# Sample the same hull on either side of the midpoint. Reject
		# glancing appearances and hulls hidden behind the main subject.
		var step := to_eye * travel[i]
		var score := 0.0
		for time in range(-1, 2):
			var at := p + step * time
			if -at.z < distance:
				continue
			var uv := Vector2(absf(at.x), absf(at.y)) / (-at.z * tangent)
			var edge := uv + width * 0.45
			if maxf(edge.x, edge.y) > 0.97:
				continue
			var margin := maxf((uv.y - 0.50) * 4.6, (uv.x - 0.68) * 6.9)
			score += clampf(margin, 0.0, 1.0) * size / 3.0
		next = maxf(next, minf(best, score))
		best = maxf(best, score)
	return best + next * SECOND_COMPANION


## Choose a straight tracking pass at the cut. Prefer an oblique view
## across the plating to a plan view of two symmetric banks of pods.
## In the opening shot reserve headroom for the distant formation.
func _choose_pass(aim: Vector3, extent: float, aspect: float) -> void:
	_opening = _float_t < CLOSE_HOLD and battle.ships.size() > 2
	_pass_reverse = _sequence_time() >= CLOSE_HOLD
	var heading := atan2(aim.x, aim.z)
	var sun: Vector3 = battle.SUN_DIR.normalized()
	var hull := subject.get_global_transform_interpolated().basis
	# A short lead avoids setting up broadside just as a ship rolls away.
	var spin := subject.ang_vel.length()
	if spin > 0.001:
		hull = Basis(subject.ang_vel / spin, minf(0.37, 1.7 * spin)) * hull
	var centers := PackedVector3Array()
	var spans := PackedVector3Array()
	var travel := PackedVector3Array()
	var distance := extent * (1.24 if _pass_reverse else 1.42)
	var tangent := Vector2(aspect, 1.0) * tan(deg_to_rad(23.5 if _pass_reverse else 17.5))
	# A longer opening lens keeps a distant formation readable behind
	# the capital ship. Use that lens for scouting the shot as well.
	if _opening:
		distance = extent * OPENING_DISTANCE
		tangent = Vector2(aspect, 1.0) * tan(deg_to_rad(OPENING_FOV * 0.5))
	var lead := CLOSE_HOLD * 0.435
	var sp := _pos(subject)
	var subj_vel := subject.velocity
	for escort: Ship in battle.ships:
		if escort == subject or not is_instance_valid(escort) or escort.is_out():
			continue
		var limit := escort.length * 54.0
		var approx := escort.sim_pos - sp + (escort.velocity - subj_vel) * lead
		var lim_pad := limit + 500.0
		if approx.length_squared() > lim_pad * lim_pad:
			continue
		var delta := _pos(escort) - sp + (escort.velocity - subj_vel) * lead
		# Skip hulls too far away to resolve even broadside.
		if delta.length_squared() > limit * limit:
			continue
		centers.append(delta)
		travel.append((escort.velocity - subj_vel) * 1.9)
		spans.append(escort.sim_basis.z * escort.length)
	var best := -INF
	var elevations := [-0.52, -0.29, -0.12, 0.16, 0.35] if _pass_reverse else [-0.68, -0.58, -0.48, -0.41]
	if _opening:
		elevations = [-0.47, -0.37, -0.34, -0.315, -0.30]
	var angles := 96 if _opening else 48
	var used_nat_pass := false
	if OS.get_environment("FLIP_NO_NATIVE") != "1" and ClassDB.class_exists(&"FleetBroadphase") \
			and ClassDB.class_has_method(&"FleetBroadphase", &"observer_choose_pass"):
		var elev_pk := PackedFloat32Array(elevations)
		var res_p: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"observer_choose_pass",
			hull.x, hull.y, hull.z, aim, sun, heading, distance, tangent.x, tangent.y,
			elev_pk, angles, 1 if _opening else 0, 1 if _pass_reverse else 0,
			centers, spans, travel)
		if res_p is PackedFloat32Array and (res_p as PackedFloat32Array).size() == 3:
			var r3: PackedFloat32Array = res_p
			_pass_axis = Vector3(r3[0], r3[1], r3[2])
			used_nat_pass = true
	if not used_nat_pass:
		for i in angles:
			var h := heading + TAU * (i + 0.5) / angles
			for elev: float in elevations:
				var view := Vector3(sin(h) * cos(elev), sin(elev), cos(h) * cos(elev))
				var local := hull.transposed() * view
				var score := -absf(view.dot(sun) + 0.33)
				# Leave room for rotation over the take. A ship seen tail-on
				# obscures its own plating for much of the following pass.
				score -= 2.1 * absf(absf(local.z) - (0.35 if _pass_reverse else 0.32))
				if not _opening:
					score -= 1.2 * maxf(0.0, absf(local.y) - 0.62)
				score -= 0.79 * absf(absf(local.y) - 0.37)
				score -= 0.28 * absf(view.dot(aim))
				score += (0.92 if _opening else 1.62) * plating_light(hull, -view, sun)
				score -= 1.3 * maxf(0.34 + view.dot(sun), 0.0)
				# Skip projecting every escort when even two ideal silhouettes
				# cannot make up for poor light or an end-on angle.
				if score + COMPANION_WEIGHT * (1.0 + SECOND_COMPANION) <= best:
					continue
				score += COMPANION_WEIGHT * companion_score(Basis.looking_at(view, Vector3.UP),
						distance, tangent, centers, spans, travel)
				if score > best:
					best = score
					_pass_axis = view
	# Cancel the accumulated automatic orbit at the cut. Otherwise the
	# selected angle can be up to 17 degrees away from the rendered one.
	_pass_axis = _pass_axis.rotated(Vector3.UP, -sin(_drift + lead * DRIFT_RATE) * DRIFT_YAW)
	# Move parallel to the projected long axis. The camera translates
	# through the midpoint instead of pivoting with every target change.
	var track := hull.z.slide(_pass_axis).normalized()
	_pass_slide = track * (0.57 if _pass_reverse else -0.38)
	if _opening:
		# Truck against the pass while descending. A small change of
		# elevation makes a large difference through the longer lens.
		_pass_slide = track * 0.24 + Vector3.UP.slide(_pass_axis).normalized() * 0.084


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


## Solve the two sight lines at the middle of the pass. The foreground
## ship has a known position in camera space. Intersect the second ray
## with a sphere around it whose radius is the actual ship separation.
## Use the far root so that the escort always appears behind the subject.
static func formation_basis(delta: Vector3, near_eye: Vector3, far_ray: Vector3) -> Basis:
	var along := near_eye.dot(far_ray)
	var d2 := delta.length_squared() - (near_eye - far_ray * along).length_squared()
	if d2 <= 0.0:
		return NO_VIEW
	var far_eye := far_ray * (along + sqrt(d2))
	if far_eye.z >= near_eye.z or absf(delta.y) > 0.96 * delta.length():
		return NO_VIEW
	var line := (far_eye - near_eye).normalized()
	return Basis.looking_at(delta.normalized(), Vector3.UP) * Basis.looking_at(line, Vector3.UP).transposed()


## Pick once per cut. Favour ships with visible length, good separation
## and a low enough relative speed to stay in shot for several seconds.
func _choose_formation(sp: Vector3, depth: float, tangent: Vector2) -> void:
	var best := -INF
	var sun: Vector3 = battle.SUN_DIR.normalized()
	var hull := subject.get_global_transform_interpolated().basis
	var axis := hull.z
	_formation_side = 1.0
	# If there is no suitable second ship, hold a broadside above Earth.
	var sideways := Vector3.UP.cross(axis)
	if sideways.length_squared() < 0.001:
		sideways = Vector3.RIGHT
	if sideways.dot(sun) > 0.0:
		sideways = -sideways
	_formation_basis = Basis.looking_at(sideways.normalized() + Vector3.DOWN * 0.52, Vector3.UP)
	for escort: Ship in _scene:
		if escort == subject or not is_instance_valid(escort) or escort.is_out():
			continue
		var travel := (escort.velocity - subject.velocity) * (WIDE_HOLD * 0.5)
		var delta := _pos(escort) - sp + travel
		var gap := delta.length()
		if gap < depth * tangent.x or travel.length() > (depth + gap) * tangent.y * 0.65:
			continue
		for side: float in [-1.0, 1.0]:
			var foreground := Vector3(side * 0.39 * tangent.x, -0.16 * tangent.y, -1.0) * depth
			var ray := Vector3(-side * 0.36 * tangent.x, 0.18 * tangent.y, -1.0).normalized()
			var basis := formation_basis(delta, foreground, ray)
			if basis == NO_VIEW:
				continue
			var seen := basis * ray
			var distance := -(foreground + basis.transposed() * delta).z
			var length_on_screen := escort.length * seen.cross(escort.sim_basis.z).length() / (2.0 * tangent.x * distance)
			var light := absf((-basis.z).dot(sun) + 0.42)
			var end_on := (basis * foreground.normalized()).dot(axis)
			var score := minf(length_on_screen, 0.24) * 7.0 - 0.8 * end_on * end_on - 0.36 * light
			score += 1.15 * plating_light(hull, basis.z, sun)
			score -= 0.62 * absf(basis.z.y - 0.58) + 0.64 * pow(hull.y.dot(basis.z), 4.0)
			if score > best:
				best = score
				_formation_basis = basis
				_formation_side = side


func _track_formation(cam: Camera3D, sp: Vector3) -> void:
	var aspect := cam.get_viewport().get_visible_rect().size.aspect()
	var tangent := Vector2(aspect, 1.0) * tan(deg_to_rad(FORMATION_FOV * 0.5))
	var breadth := maxf(subject.length, 1.8 * subject.radius)
	var depth := breadth / (0.74 * minf(tangent.x, 1.65 * tangent.y))
	if _snap or not is_equal_approx(aspect, _formation_aspect):
		_choose_formation(sp, depth, tangent)
		_formation_aspect = aspect
		_snap = false
	# Truck past the foreground ship. The more distant hull slides at
	# a different rate because the motion is a translation, not a pan.
	var phase := (_sequence_time() - 2.0 * CLOSE_HOLD) / WIDE_HOLD - 0.5
	var x := _formation_side * (0.39 - phase * 0.22)
	_focus_off = _formation_basis * Vector3(-x * tangent.x, 0.16 * tangent.y, 0.0) * depth
	_dir = -_formation_basis.z
	_dist = depth * _zoom
	_fov = FORMATION_FOV
	cam.fov = _fov
	cam.global_transform = Transform3D(_formation_basis, sp + _focus_off - _dir * _dist)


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
	if wide:
		_track_formation(cam, sp)
		_float_t += dt
		_idle += dt
		return
	var near := subject.radius * 3.0 + 150.0
	var want_dir := -subject.sim_basis.z
	var want_off := Vector3.ZERO
	var want_dist := near * 1.3
	var base_yaw := BASE_YAW
	var base_pitch := BASE_PITCH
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
		# Ride the failing ship itself. Smoothing a world-space offset
		# from a different, accelerating ship leaves the wreck behind.
		sp = _linger_pos
		want_dist = _linger_dist
		if not _snap:
			# Stay on the same shoulder through the break. Reacquiring
			# an opponent here can reverse the view on the impact frame.
			want_dir = _dir
			base_yaw = _view_yaw
			base_pitch = _view_pitch
		elif is_instance_valid(_linger_subject):
			# On a cut to another ship choose a lighted three-quarter
			# angle once, then let the hull rotate through the frame.
			var axis := -_linger_subject.get_global_transform_interpolated().basis.z
			var backlight: Vector3 = -battle.SUN_DIR.normalized()
			var side := backlight.slide(axis)
			if side.length_squared() < 0.001:
				side = _linger_subject.global_basis.x
			side = side.normalized().rotated(axis, 0.67)
			want_dir = (side + axis * (0.45 if axis.dot(backlight) > 0.0 else -0.45)).normalized()
			base_yaw = 0.0
			base_pitch = 0.0
	else:
		if not manual:
			# Frame relative to real hull size, even for a small escort.
			# The optical push tightens the shot when combat picks up.
			var extent := maxf(subject.length, 1.8 * subject.radius)
			if opp != null:
				var aim := sp.direction_to(_pos(opp))
				if aim != Vector3.ZERO:
					want_dir = aim
					want_off = aim * (0.065 * extent)
			if _snap and _idle > IDLE_DRIFT:
				_choose_pass(want_dir, extent, cam.get_viewport().get_visible_rect().size.aspect())
			var phase := clampf((_float_t - _shot_start) / CLOSE_HOLD, 0.0, 1.0) - 0.5
			var sight := _pass_axis + phase * _pass_slide
			want_dir = sight.normalized()
			want_dist = extent * (0.68 if _pass_reverse else 0.86) * sight.length()
			if _opening:
				want_dist = extent * OPENING_DISTANCE / TELE_DIST_SCALE
				var frame := Basis.looking_at(want_dir, Vector3.UP)
				want_off = extent * (frame.y * 0.124 + frame.x * phase * 0.25)
			base_yaw = 0.0
			base_pitch = 0.0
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
	_dir = want_dir if _snap else _dir.slerp(want_dir, k).normalized()
	_view_yaw = base_yaw if _snap else lerp_angle(_view_yaw, base_yaw, k)
	_view_pitch = lerpf(_view_pitch, base_pitch, k)

	var push_target := _cached_push
	if lingering:
		push_target = maxf(push_target, 0.72)
	elif _flip_bias > 0.2:
		push_target = maxf(push_target, 0.35 * _flip_bias)
	_tele_push = push_target if _snap or dt <= 0.0 else lerpf(_tele_push, push_target, minf(1.0, dt * 1.1))
	var fov_want := lerpf(FOV, FOV_TIGHT, _tele_push)
	if _opening and not manual and not lingering:
		fov_want = OPENING_FOV
	elif _pass_reverse and not manual and not lingering:
		fov_want += 12.0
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
		# A damped displacement settles along the same path at any FPS.
		var recoil := _shock * exp(-7.0 * _shock_age)
		micro_yaw += sin(32.0 * _shock_age) * 0.005 * recoil
		micro_pitch += sin(26.0 * _shock_age) * 0.008 * recoil
		_shock_age += dt
		if _shock_age > 0.9:
			_shock = 0.0

	# Spherical framing keeps the horizon mostly level with organic micro-drift.
	var heading := atan2(_dir.x, _dir.z) + _view_yaw + _yaw + sin(_drift) * DRIFT_YAW + micro_yaw
	var elev := clampf(asin(clampf(_dir.y, -1.0, 1.0)) + _view_pitch + _pitch + micro_pitch, -1.3, 1.3)
	var cos_e := cos(elev)
	var look := Vector3(sin(heading) * cos_e, sin(elev), cos(heading) * cos_e)
	var focus := sp + _focus_off
	cam.fov = _fov
	var cam_b := (Basis.looking_at(look, Vector3.UP) * Basis(Vector3.FORWARD, micro_roll)).orthonormalized()
	if not manual and not lingering:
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
