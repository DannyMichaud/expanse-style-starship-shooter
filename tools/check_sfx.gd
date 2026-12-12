extends SceneTree
## Exercise actual mix routing even on the Dummy audio driver. A Movie
## Maker run can also capture these signals as PCM for a listening test.
var frames := 0
var mix
var failed := false
var first_channel := -1
var maximum_lift := -INF
var intake_rate := 0.0
var changing_rate := false
var slow_pulse := INF
var fast_pulse := 0.0


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


# A strong return every 20 ms turns the whole bed into a pitched buzz.
# Compare with the delayed waveform, independent of playback gain.
func _check_clatter() -> void:
	var pcm: PackedByteArray = mix.stream("pdc_loop").data
	var lag := int(mix.RATE / 50) * 4
	var power := 0.0
	var width := 0.0
	var correlation := 0.0
	var frame := 0.0
	var rumble := 0.0
	var contacts := 0.0
	for i in range(lag, pcm.size(), 4):
		var sample := pcm.decode_s16(i) + pcm.decode_s16(i + 2)
		var side := pcm.decode_s16(i) - pcm.decode_s16(i + 2)
		frame += 0.124 * (sample - frame)
		rumble += frame * frame
		contacts += (sample - frame) * (sample - frame)
		power += sample * sample
		width += side * side
		correlation += sample * (pcm.decode_s16(i - lag) + pcm.decode_s16(i - lag + 2))
	_check(power > 0.0 and absf(correlation) < 0.30 * power, "Pitched buzz in continuous clatter")
	_check(width > 0.004 * power and width < 0.20 * power, "Clatter lost the spread of the hull")
	_check(contacts > 0.5 * rumble and contacts < 1.7 * rumble, "Clatter lost contact or frame detail")


# Compare the balance of snap and low pressure during the first 90 ms.
# Different late rattles cannot rescue a family of identical attacks.
func _check_attacks(family: Array) -> void:
	var brightest := 0.0
	var darkest := INF
	var low_rate: float = mix._lp_coef(320.0)
	var high_rate: float = mix._lp_coef(1350.0)
	for kind in family:
		var stream: AudioStreamWAV = mix.stream(kind)
		var pcm := stream.data
		var stride := 4 if stream.stereo else 2
		var low := 0.0
		var high := 0.0
		var body := 0.0
		var snap := 0.0
		for i in range(0, int(0.09 * mix.RATE) * stride, stride):
			var sample := pcm.decode_s16(i)
			if stream.stereo:
				sample += pcm.decode_s16(i + 2)
			low += (sample - low) * low_rate
			high += (sample - high) * high_rate
			body += low * low
			snap += (sample - high) * (sample - high)
		var balance := snap / maxf(1.0, body)
		brightest = maxf(brightest, balance)
		darkest = minf(darkest, balance)
	_check(brightest > 3.5 * darkest, "Repeated attack spectrum for " + family[0])


# At 22.05 kHz a 920 Hz whistle has a half-cycle of 12 samples. Strong
# negative correlation at this lag marks the shared tone on the raw takes.
func _check_exhales() -> void:
	for i in mix.EXHALES.size():
		var pcm: PackedByteArray = mix.stream(mix.EXHALES[i]).data
		if i < mix.RETURNS.size():
			_check(pcm.size() == mix.RETURNS[i].data.size(), "Exhale changed the chest timing")
		var energy := 0.0
		var cross := 0.0
		for j in range(24, pcm.size(), 2):
			var sample := pcm.decode_s16(j)
			energy += sample * sample
			cross += sample * pcm.decode_s16(j - 24)
		_check(cross > -0.4 * energy, "Mask whistle dominates " + mix.EXHALES[i])


# Each beat should have two audible pressure peaks. Measure the gap
# independently of the breathing and stress automation on the player.
func _check_pulse() -> void:
	var pcm: PackedByteArray = mix.stream("heartbeat_loop").data
	var rate: int = mix.RATE
	_check(pcm.size() >= 16 * rate, "Short repeating heartbeat")
	var shortest := INF
	var longest := 0.0
	var faintest := INF
	var strongest := 0.0
	for beat in int(pcm.size() / (2.0 * rate)):
		var peaks := [0, 0]
		var times := [0, 0]
		for i in int(0.5 * rate):
			var slot := 0 if i < 0.16 * rate else 1
			var value := absi(pcm.decode_s16(2 * (beat * rate + i)))
			if value > peaks[slot]:
				peaks[slot] = value
				times[slot] = i
		var gap := float(times[1] - times[0]) / rate
		var ratio := float(peaks[1]) / maxf(1.0, peaks[0])
		faintest = minf(faintest, ratio)
		strongest = maxf(strongest, ratio)
		_check(peaks[0] > 12000 and peaks[1] > 5000, "Missing pressure peak")
		_check(gap > 0.14 and gap < 0.29, "Pulse pair out of time")
		shortest = minf(shortest, gap)
		longest = maxf(longest, gap)
	_check(longest - shortest > 0.025, "Identical separation on every heartbeat")
	_check(faintest < 0.45 and strongest > 0.50 and strongest < 0.85, "Lost variation in pulse closure")


# Find when the first half of the energy has arrived. A selector tap
# should be over before the cuff locks and the wheel reaches full load.
func _half_energy(kind: String) -> float:
	var stream: AudioStreamWAV = mix.stream(kind)
	var pcm := stream.data
	var stride := 4 if stream.stereo else 2
	var power := 0.0
	for i in range(0, pcm.size(), 2):
		var sample := pcm.decode_s16(i)
		power += sample * sample
	for i in range(0, pcm.size(), 2):
		var sample := pcm.decode_s16(i)
		power -= 2.0 * sample * sample
		if power <= 0.0:
			return i / (float(stride) * mix.RATE)
	return -1.0


# Both feet should have firm heel strikes and lighter steps where most
# of the energy arrives as the rest of the sole touches down.
func _check_steps(steps: Array) -> void:
	var earliest := INF
	var latest := 0.0
	for step in steps:
		var weight := _half_energy(step)
		_check(weight > 0.0 and weight < 0.14, "Footfall out of step " + step)
		earliest = minf(earliest, weight)
		latest = maxf(latest, weight)
	_check(earliest < 0.04 and latest > 0.065, "Missing heel or sole emphasis for " + steps[0])


# The first pressure front belongs to the source. Secondary contacts
# should widen after it, but retain a strong centre when folded to mono.
func _check_impact(kind: String, bytes: PackedByteArray) -> void:
	var centre := 0.0
	var sides := 0.0
	var front := 0
	for i in range(0, bytes.size(), 4):
		var left := bytes.decode_s16(i)
		var right := bytes.decode_s16(i + 2)
		if i < mix.RATE * 4 * 0.006:
			front = maxi(front, absi(left - right))
		centre += (left + right) * (left + right)
		sides += (left - right) * (left - right)
	_check(front == 0, "Scatter precedes impact " + kind)
	_check(sides > 0.001 * centre and sides < 0.65 * centre, "Missing width or weak mono impact " + kind)


# Compare two identical strikes. Only the bearing of the second changes.
func _check_overlap() -> void:
	var same := 0.0
	var ship := Transform3D(Basis.IDENTITY, Vector3.FORWARD * 620.0)
	for bearing in [-0.14, 0.14]:
		mix.set_observer_focus(Transform3D.IDENTITY, ship, 118.0)
		mix._play("rail_ricochet", -0.5, 1.0, mix.SPACE_BUS, -0.14, 620.0)
		var first: int = mix._rr - 1
		mix._play("rail_ricochet", -7.0, 1.0, mix.SPACE_BUS, bearing, 620.0)
		var second: int = mix._rr - 1
		_check(mix._panners[first].pan < -0.27, "Crossing strike dragged the first source")
		if bearing < 0.0:
			same = mix._pool[second].volume_db
		else:
			_check(mix._panners[second].pan > 0.27, "Nearby strikes collapsed into the centre")
			_check(mix._pool[second].volume_db > same + 1.0, "Opposite bearing lost beneath the first strike")
		mix.stop_all()
		mix.set_observer_focus()
		_check(mix._impact_direction.is_zero_approx(), "Directional masking survived observer exit")


# Force one material to recur at the same bearing and distance. The
# flexible contact should carry less treble than the stiffer one.
func _check_contact_response() -> void:
	var ship := Transform3D(Basis.IDENTITY, Vector3.FORWARD * 600.0)
	mix.set_observer_focus(Transform3D.IDENTITY, ship, 118.0)
	var heard := {}
	var repeated := false
	for i in mix.DISCHARGES.size() + 1:
		mix._play("railgun", -9.0, 1.0, mix.SPACE_BUS, 0.08, 600.0)
		var slot: int = mix._rr - 1
		var voice: AudioStreamPlayer = mix._pool[slot]
		var response := Vector2(voice.pitch_scale, mix._distance_filters[slot].cutoff_hz)
		if heard.has(voice.stream):
			var change: Vector2 = response - heard[voice.stream]
			_check(absf(change.x) > 0.06 and absf(change.y) > 1200.0 and change.x * change.y > 0.0,
				"Repeated strike lost material response")
			repeated = true
		heard[voice.stream] = response
	_check(repeated, "No repeated material in contact check")
	var state: int = mix._contact_rng.state
	mix._play("railgun", -12.0, 1.0, mix.SPACE_BUS, 0.08, 4800.0)
	_check(mix._contact_rng.state == state, "Distant hit consumed close material variation")
	mix.stop_all()
	mix.set_observer_focus()


func _check_busy_pool() -> void:
	mix.stop_all()
	mix._rr = 0
	for i in mix.POOL_SIZE:
		var player: AudioStreamPlayer = mix._pool[i]
		player.stream = mix.stream("hull_hit")
		player.bus = mix.SUIT_BUS if i == 1 else mix._channels[i]
		player.volume_db = -52.0 if i == 1 else (-31.0 if i == 2 else -5.0)
		player.play()
	_check(mix._voice(mix.SPACE_BUS, -41.0) == -1, "Distant return stole foreground voice")
	_check(mix._voice(mix.SPACE_BUS, -7.0) == 2, "Impact interrupted loud attack or suit cue")
	mix.play("mount_settle")
	_check(mix._rr == 0, "Mount release stole a voice during a busy scene")
	mix.stop_all()


# Compare the working surface with the vibration transmitted through
# the mount, after taking off the highs lost inside the cabin.
func _surface_ratio(kind: String) -> float:
	var pcm: PackedByteArray = mix.stream(kind).data
	var broad := 0.0
	var low := 0.0
	var lows := 0.0
	var clicks := 0.0
	var a: float = mix._lp_coef(1900.0)
	var b: float = mix._lp_coef(270.0)
	for i in range(0, pcm.size(), 2):
		var sample := pcm.decode_s16(i)
		broad += a * (sample - broad)
		low += b * (sample - low)
		lows += low * low
		clicks += (broad - low) * (broad - low)
	return clicks / maxf(1.0, lows)


func _check_clatter_motion() -> void:
	mix.stop_all()
	mix._clatter_rng.seed = 5260
	var state: int = mix._variation.state
	mix.set_pdc_firing(true, 0.72)
	var original: AudioStreamPlayer = mix._loops.pdc_loop
	var switches := 0
	var checked_overlap := false
	var lowest := INF
	var highest := 0.0
	for i in 120:
		mix._process(0.05)
		var active: AudioStreamPlayer = mix._loops.pdc_loop
		var next: AudioStreamPlayer = mix._clatter_next
		_check(active.playing, "Gap in a continuous burst")
		if active != original:
			switches += 1
			original = active
		lowest = minf(lowest, active.pitch_scale)
		highest = maxf(highest, active.pitch_scale)
		if next.playing and next.volume_db > -40.0:
			var expected: float = db_to_linear(mix.LOOP_DB.pdc_loop) * mix._loop_gain.pdc_loop
			var gain := Vector2(db_to_linear(active.volume_db), db_to_linear(next.volume_db)).length()
			_check(absf(gain - expected) < 0.002, "Clatter overlap changed power")
			if not checked_overlap:
				mix._notification(Node.NOTIFICATION_PAUSED)
				_check(active.stream_paused and next.stream_paused, "Clatter continued during pause")
				mix._notification(Node.NOTIFICATION_UNPAUSED)
				checked_overlap = true
	_check(checked_overlap and switches >= 5, "Repeating uninterrupted clatter loop")
	_check(highest - lowest > 0.08, "Clatter voices all at one pitch")
	_check(mix._variation.state == state, "Clatter consumed suit or impact variation")
	mix.set_pdc_firing(false)
	mix._process(0.45)
	_check(not mix._clatter_next.playing and not mix._loops.pdc_loop.playing, "Clatter survived release")
	var release: AudioStreamPlayer = mix._pool[mix._rr - 1]
	_check(release.playing and release.stream == mix.stream("mount_settle") and release.bus == mix.HULL_BUS,
			"Missing hull response after a sustained burst")
	var slot: int = mix._rr
	mix.set_pdc_firing(true, 0.5)
	mix._process(0.05)
	mix.set_pdc_firing(false)
	mix._process(0.45)
	_check(mix._rr == slot, "Brief tap produced a second impact")
	mix.stop_all()


func _check_tracking() -> void:
	var eye := Transform3D.IDENTITY
	var ship := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.FORWARD * 280.0)
	mix.set_observer_focus(eye, ship, 210.0)
	mix.set_drive(0.85, 210.0)
	mix.set_vent(0.45)
	mix._process(0.25)
	var initial: float = mix._loop_gain.vent_loop
	_check(mix._stern_pan.pan > 0.4, "Stern on right is missing from stereo field")
	_check(absf(mix._mount_pan.pan) < 0.01 and mix._loops.drive_loop.bus == mix.MOUNT_BUS,
		"Frame vibration followed the off-axis exhaust")
	_check(mix._loops.mount_loop.playing and mix._loops.mount_loop.bus == mix.MOUNT_BUS,
		"Observer lost loaded frame")
	_check(mix._loops.flow_loop.bus == mix.STERN_BUS and mix._loops.vent_loop.bus == mix.TRACK_BUS,
		"Ship loops bypassed observer perspective")
	_check(mix._loops.pdc_loop.bus == mix.MOUNT_BUS, "Clatter left behind at the camera")
	mix._process(1.4)
	_check(mix._loop_gain.vent_loop < initial * 0.5, "Leak kept its initial hiss")
	ship.basis = Basis(Vector3.UP, -PI * 0.5)
	mix.set_observer_focus(eye, ship, 210.0)
	mix._process(0.5)
	_check(mix._stern_pan.pan < -0.4, "Stern on left is missing from stereo field")
	ship.basis = Basis(Vector3.UP, PI)
	mix.set_observer_focus(eye, ship, 210.0)
	mix._process(0.5)
	var bow_cutoff: float = mix._stern_filter.cutoff_hz
	# Compare levels along the same exhaust axis. A broadside camera sees
	# a different fraction of the stern as it moves closer to the ship.
	ship.basis = Basis.IDENTITY
	mix.set_observer_focus(eye, ship, 210.0)
	mix._process(0.5)
	var near_level: float = mix._loop_gain.drive_loop
	_check(mix._stern_filter.cutoff_hz > 3.0 * bow_cutoff, "Hull did not screen the exhaust")
	mix.play("rcs_burst")
	var near_puff: float = mix._pool[mix._rr - 1].volume_db
	ship.origin.z = -6000.0
	mix.set_observer_focus(eye, ship, 210.0)
	mix._process(0.5)
	_check(mix._loop_gain.drive_loop < near_level * 0.17 and mix._track_filter.cutoff_hz < 750.0,
		"Drive did not recede with the hull")
	mix.play("rcs_burst")
	var puff: AudioStreamPlayer = mix._pool[mix._rr - 1]
	_check(puff.bus == mix.TRACK_BUS and puff.volume_db < near_puff - 15.0,
		"Thruster puff left behind at the camera")
	mix.play_at("explosion_small", Vector3.BACK * 100, Vector3.ZERO)
	mix._process(0.07)
	_check(mix._impact_duck > 0.3, "Nearby burst did not clear space in the mix")
	mix.set_observer_focus(eye, ship, 44.0)
	mix._process(0.8)
	var small: float = mix._loops.mount_loop.pitch_scale
	mix.set_observer_focus(eye, ship, 485.0)
	mix._process(0.8)
	_check(mix._loops.mount_loop.pitch_scale < 0.75 * small, "Lost the lower modes of the large frame")
	mix.stop_all()
	mix._process(0.1)
	_check(not mix._loops.mount_loop.playing, "Observer restarted the drive after silence")
	mix.set_observer_focus()
	_check(mix._loops.drive_loop.bus == mix.HULL_BUS and mix._impact_duck == 0.0,
		"Tracking survived return to pilot")
	mix.stop_all()


func _process(_dt: float) -> bool:
	if current_scene == null or current_scene.name != "Battle":
		return false
	frames += 1
	if frames == 1:
		mix = current_scene.sfx
		current_scene.set_physics_process(false)
		current_scene.set_process(false)
		if mix._pool.is_empty():
			mix._setup_buses()
		# The movie assertions sample the sound clock at specific frames.
		# Make the randomized gap and stroke durations repeatable.
		mix._variation.seed = 6271
		mix.stop_all()
		var kinds := ["frame_shock", "hull_hit", "drive_loop", "flow_loop", "pdc_loop", "joint_tear", "cabin_loop",
				"tester_clip", "hull_hit_skin", "hull_hit_brace",
				"rail_ricochet", "heartbeat_loop", "lining_loop", "mount_loop", "mount_settle", "explosion_large"]
		kinds.append_array(mix.SHORT_BREATHS)
		kinds.append_array(mix.EXHALES.slice(0, 2))
		kinds.append_array(mix.HALF_PULLS)
		kinds.append_array(mix.JACK_LONG + mix.JACK_SHORT)
		for family in mix.VARIANTS.values():
			kinds.append_array(family)
		for kind in kinds:
			var stream: AudioStreamWAV = mix.stream(kind)
			var impact: bool = kind in mix.BURSTS or kind in mix.PUNCHES or kind in mix.DISCHARGES or kind == "explosion_large"
			var stereo: bool = impact or kind == "pdc_loop"
			_check(stream.format == AudioStreamWAV.FORMAT_16_BITS and stream.stereo == stereo and stream.mix_rate == mix.RATE, "Incorrect sample format " + kind)
			var bytes := stream.data
			if impact and stream.stereo:
				_check_impact(kind, bytes)
			var peak := 0
			for i in range(0, bytes.size(), 2):
				peak = maxi(peak, absi(bytes.decode_s16(i)))
			_check(peak >= 25000 and peak < 28000, kind + " is silent or clipped")
			if kind.ends_with("_loop"):
				_check(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Missing loop " + kind)
				var stride := 4 if stereo else 2
				for c in range(0, stride, 2):
					_check(absi(bytes.decode_s16(c) - bytes.decode_s16(bytes.size() - stride + c)) < 3200, "Loop seam " + kind)
		_check_clatter()
		for family in [mix.BURSTS, mix.PUNCHES, mix.DISCHARGES]:
			_check_attacks(family)
		_check(_half_energy("railgun_c") > 1.8 * _half_energy("railgun"), "Missing slower frame response")
		_check_exhales()
		_check_pulse()
		_check_steps(mix.LEFT_STEPS)
		_check_steps(mix.RIGHT_STEPS)
		for glove in mix.GLOVES:
			var rub := _half_energy(glove)
			_check(rub > 0.05 and rub < 0.22, "Glove lost the sustained drag")
		for key in mix.KEYS:
			_check(_half_energy(key) < 0.04, "Selector lost its attack")
		for cuff in mix.CUFFS:
			var lock := _half_energy(cuff)
			_check(lock > 0.05 and lock < 0.28, "Cuff lost the tightening stroke")
		for roll in mix.ROLLS:
			_check(_half_energy(roll) > 0.31, "Roller lost the sustained contact")
			var peel := _surface_ratio(roll)
			_check(peel > 0.4 and peel < 1.0, "Missing adhesive peel or panel vibration " + roll)
		for jack in mix.JACK_LONG + mix.JACK_SHORT:
			var teeth := _surface_ratio(jack)
			_check(teeth > 1.0 and teeth < 4.0, "Missing teeth or loaded post " + jack)
		for throws: Array in [mix.JACK_LONG, mix.JACK_SHORT]:
			var earliest := INF
			var latest := 0.0
			for stroke in throws:
				var load := _half_energy(stroke)
				earliest = minf(earliest, load)
				latest = maxf(latest, load)
			_check(latest - earliest > 0.04, "Repeated ratchet take-up " + throws[0])
		for draw in mix.PULLS:
			var travel := _half_energy(draw)
			_check(travel > 0.20 and travel < 0.31, "Tester ratchet lost its shorter travel")
			_check(_surface_ratio(draw) > 2.5, "Tester lost the steel clicks " + draw)
		for i in mix.HALF_PULLS.size():
			var quicker: String = mix.HALF_PULLS[i]
			var travel := _half_energy(quicker) / 1.55
			_check(travel > 0.11 and travel < 0.22, "Short throw lost its timing")
			_check(mix.stream(quicker).data != mix.stream(mix.PULLS[i]).data, "Short throw repeats the long rack")
		for i in mix.SHORT_BREATHS.size():
			var shorter: AudioStreamWAV = mix.stream(mix.SHORT_BREATHS[i])
			_check(shorter.get_length() > 0.85 and shorter.get_length() < 1.35, "Brief breath lost its timing")
			_check(shorter.data != mix.stream(mix.SHORT_BREATHS[i ^ 1]).data, "Identical shortened breaths")
		for take: AudioStreamWAV in mix.CONTACTS + [mix.STRAIN]:
			_check(take.format == AudioStreamWAV.FORMAT_16_BITS and not take.stereo and take.mix_rate == mix.RATE, "Incorrect contact format")
		for takes: Array in [mix.HITS, mix.JACK_LONG, mix.JACK_SHORT] + mix.VARIANTS.values():
			for i in takes.size():
				_check(mix.stream(takes[i]).data != mix.stream(takes[i-1]).data, "Identical takes for " + takes[0])
		var previous: Dictionary = {}
		var prior: Dictionary = {}
		for i in 32:
			for kind in mix.VARIANTS:
				if kind in ["rail_pen", "explosion_small", "railgun"]:
					mix._alternate(kind, [], true)
				var take: String = mix._alternate(kind)
				_check(take in mix.VARIANTS[kind] and take != previous.get(kind, ""), "Repeated take for " + kind)
				if kind in ["rail_pen", "explosion_small", "railgun"]:
					_check(take != prior.get(kind, ""), "Alternating pair of impacts for " + kind)
					prior[kind] = previous.get(kind, "")
				previous[kind] = take
		for takes: Array in [mix.INTAKES, mix.RETURNS]:
			_check(takes[0].data != takes[1].data, "Repeated identical breaths")
			for take: AudioStreamWAV in takes:
				_check(take.format == AudioStreamWAV.FORMAT_16_BITS and not take.stereo and take.mix_rate == mix.RATE, "Incorrect breath format")
				var bytes := take.data
				var peak := 0
				for i in range(0, bytes.size(), 2):
					peak = maxi(peak, absi(bytes.decode_s16(i)))
				_check(peak >= 25000 and peak < 28000, "Breath is silent or clipped")
				_check(absi(bytes.decode_s16(0)) < 8 and absi(bytes.decode_s16(bytes.size()-2)) < 8, "Breath has a hard edge")
		_check(mix.stream("boot").data != mix.stream("boot_r").data, "Repeated identical footfalls")
		_check(mix.stream("brace_ratchet").data != mix.stream("brace_ratchet_b").data, "Repeated identical strokes")
		mix.set_drive(0.83, 45.0)
		var pitch: float = mix._loop_pitch.flow_loop
		mix.set_drive(0.83, 505.0)
		_check(mix._loop_pitch.flow_loop < pitch and mix._loop_target.flow_loop > 0.0, "Missing drive scale")
		mix.set_drive(0.0)
		_check(mix._loop_target.flow_loop == 0.0, "Coolant running while coasting")
		_check(AudioServer.get_bus_send(mix._space_bus) == mix.HULL_BUS, "Exterior sound bypassed hull filter")
		_check(AudioServer.get_bus_send(AudioServer.get_bus_index(mix.FAN_BUS)) == mix.HULL_BUS, "Fan bypassed hull filter")
		_check(AudioServer.get_bus_send(AudioServer.get_bus_index(mix.TOOL_BUS)) == mix.HULL_BUS, "Work sounds bypassed hull filter")
		_check(AudioServer.get_bus_send(AudioServer.get_bus_index(mix.MOUNT_BUS)) == mix.TRACK_BUS, "Frame bypassed observer filter")
		for i in mix.SLEEVES.size():
			var shoulder := AudioServer.get_bus_index(mix.SLEEVES[i])
			_check(AudioServer.get_bus_send(shoulder) == mix.SUIT_BUS, "Sleeve bypassed helmet microphone")
			var side: float = AudioServer.get_bus_effect(shoulder, 0).pan
			_check(side < -0.2 if i == 0 else side > 0.2, "Lost left or right shoulder")
		_check(mix._reflections.tap1_delay_ms < mix._reflections.tap2_delay_ms and mix._reflections.tap2_delay_ms < 25.0
				and not mix._reflections.feedback_active, "Cabin echoes repeat the tool contact")
		_check(AudioServer.get_bus_send(mix._hull_bus) == mix.MIX_BUS, "Hull bypassed limiter")
		_check(AudioServer.get_bus_effect(mix._hull_bus, 2) is AudioEffectAmplify
				and is_zero_approx(AudioServer.get_bus_volume_db(mix._hull_bus)), "Hull fade bypasses sample interpolation")
		if mix._pool.is_empty():
			# Test perspective automation without needing a sound device.
			mix._loops["heartbeat_loop"] = AudioStreamPlayer.new()
			mix.add_child(mix._loops.heartbeat_loop)
			var box := AABB(-Vector3.ONE * 6, Vector3.ONE * 12)
			mix.set_crew_listener(true)
			mix.set_compartment(box, Vector3.ZERO, false, Vector3.RIGHT)
			mix._perspective(1.0)
			_check(mix._fan_pan.pan < -0.3, "Cooling racks should be on the left")
			var size: float = mix._room.room_size
			var wet: float = mix._room.wet
			var far_return: float = mix._reflections.tap1_level_db
			var far_ms: float = mix._reflections.tap1_delay_ms
			mix.set_compartment(box, Vector3(5, 0, 0), false, Vector3.LEFT)
			mix._perspective(0.05)
			_check(mix._fan_pan.pan < 0.0, "Fan jumped across the stereo field")
			mix._perspective(1.0)
			_check(mix._fan_pan.pan > 0.3, "Cooling racks should be on the right")
			_check(mix._room.room_size < size and mix._room.wet < wet, "Wall proximity did not shorten the return")
			_check(mix._reflections.tap1_level_db > far_return and mix._reflections.tap1_pan < -0.6,
					"Near wall did not strengthen the left reflection")
			_check(mix._reflections.tap1_delay_ms < far_ms * 0.5, "Wall reflection did not arrive earlier")
			mix.set_compartment(box, Vector3(5, 0, 0), false, Vector3.RIGHT)
			mix._perspective(1.0)
			_check(mix._reflections.tap1_pan > 0.6, "Wall did not follow camera turn")
			mix.set_compartment(box, Vector3.ZERO, true)
			mix._perspective(1.0)
			_check(mix._room.predelay_msec < 4.0, "Shaft has no close reflection")
			_check(is_zero_approx(mix._fan_pan.pan), "Shaft still has a directional fan")
			var close_cutoff: float = mix._filter.cutoff_hz
			var close_level: float = mix._suit_db
			var close_return: float = mix._reflections.tap1_level_db
			mix.set_crew_listener(true, false, 1.0, 0.0, true, 1.0, 0.0, 3.25)
			mix._perspective(1.0)
			_check(AudioServer.get_bus_volume_db(mix._suit_bus) < -7.0, "Wide cabin still sounds like a helmet closeup")
			_check(mix._reflections.dry < 0.4 and mix._reflections.tap1_level_db > close_return + 3.0,
				"Distant work still at arm's length")
			_check(close_cutoff > mix._filter.cutoff_hz * 1.8 and close_level > mix._suit_db + 9.0,
				"Missing change in bandwidth and microphone level on approach")
			mix.set_crew_listener(true, false, 0.0)
			mix._perspective(1.0)
			_check(mix._reflections.tap1_level_db < -70.0 and mix._reflections.tap2_level_db < -70.0
					and is_equal_approx(mix._reflections.dry, 1.0), "Vented compartment lost structural isolation")
			mix.set_crew_listener(true, false, 1.0, 0.0, true, 1.0, 0.0, 3.25)
			mix._perspective(1.0)
			mix.set_crew_listener(true, true, 0.0, 0.9, true, 1.0, 0.0, 3.25)
			mix._perspective(0.05)
			_check(mix._suit_db > -7.0 and mix._suit_db < -1.0, "Suit microphone did not fade in")
			mix._perspective(1.0)
			_check(is_zero_approx(AudioServer.get_bus_volume_db(mix._suit_bus)), "Lost suit microphone on release")
			_check(mix._hull_gain == 0 and mix._hull_fader.volume_db < -90.0 and mix._breathing, "Lost suit isolation")
			_check(mix._loop_target.heartbeat_loop > 0.5, "No pulse on pressure loss")
			mix.set_crew_listener(true, true, 0.0, 0.9, false)
			_check(mix._loop_target.heartbeat_loop == 0.0, "Pulse survived loss of crew member")
			_finish()
			return false
		mix.set_pdc_firing(true, 0.15)
		mix._process(1.0 / 30.0)
		var attack: float = mix._loop_gain.pdc_loop
		_check(attack > 0.0 and attack < 0.12, "Quiet loop switched on abruptly")
		mix.set_pdc_firing(false)
		mix._process(1.0 / 30.0)
		_check(mix._loop_gain.pdc_loop > 0.0 and mix._loop_gain.pdc_loop < attack, "Missing loop release")
		mix.stop_all()
		mix.set_drive(0.83)
		mix.play_at("hull_hit", Vector3.LEFT * 450, Vector3.ZERO, 30000.0, Vector3.RIGHT)
		_check(mix._pool[mix._rr - 1].stream == mix.stream(mix.HITS[0]), "Incorrect first contact")
		first_channel = AudioServer.get_bus_index(mix._pool[mix._rr - 1].bus)
		_check(AudioServer.get_bus_send(first_channel) == mix.SPACE_BUS, "Lost exterior send")
		_check(AudioServer.get_bus_effect(first_channel, 1).pan < -0.7, "Left impact routed incorrectly")
		_check(AudioServer.get_bus_effect(first_channel, 0).cutoff_hz > 9000, "Nearby impact too muffled")
	if frames == 24:
		_check(mix._loops.flow_loop.playing and mix._loops.flow_loop.bus == mix.HULL_BUS, "Missing ship-borne flow")
		mix.play_at("hull_hit", Vector3.RIGHT * 6300, Vector3.ZERO, 30000.0, Vector3.RIGHT)
		_check(mix._pool[mix._rr - 1].stream == mix.stream(mix.HITS[1]), "Repeating the first contact")
		var right := AudioServer.get_bus_index(mix._pool[mix._rr - 1].bus)
		_check(AudioServer.get_bus_effect(right, 1).pan > 0.7, "Right impact routed incorrectly")
		_check(AudioServer.get_bus_effect(right, 0).cutoff_hz < 1000, "Distant impact too bright")
		_check(AudioServer.get_bus_effect(first_channel, 1).pan < -0.7, "New hit moved an old tail")
	if frames == 33:
		mix.play_at("hull_hit", Vector3(400, 0, -2000), Vector3.ZERO, 30000.0, Vector3.RIGHT)
		_check(mix._pool[mix._rr - 1].stream == mix.stream(mix.HITS[2]), "Missing third contact")
		var middle := AudioServer.get_bus_index(mix._pool[mix._rr - 1].bus)
		var pan: float = AudioServer.get_bus_effect(middle, 1).pan
		_check(pan > 0.12 and pan < 0.16, "Off-axis impact snapped to center")
		var cutoff: float = AudioServer.get_bus_effect(middle, 0).cutoff_hz
		_check(cutoff > 3500 and cutoff < 4600, "Midrange impact missing depth")
	if frames == 48:
		mix.set_heartbeat(0.71)
		mix.set_crew_listener(true)
		_check(mix._loop_target.cabin_loop > 0.99, "Pressure and power should run the blower")
		_check(mix._loop_target.heartbeat_loop == 0.0, "Unexpected pulse in calm crew member")
		mix.play("boot")
	# A shallow breath can already be on the way out by frame 92.
	# Observe the expansion and change of flow during the actual draw.
	if frames > 48 and frames <= 92 and mix._breath.stream in mix.INTAKES:
		maximum_lift = maxf(maximum_lift, mix.chest_lift())
		var rate: float = mix._breath.pitch_scale
		if intake_rate == 0.0:
			intake_rate = rate
		elif absf(rate - intake_rate) > 0.04:
			changing_rate = true
	if frames == 53:
		mix.play("tester_clip")
		_check(mix._pool[mix._rr - 1].bus == mix.TOOL_BUS, "Tester bypassed compartment acoustics")
	if frames == 56:
		mix.play("tester_draw", 0.0, 1.48)
		var pull: AudioStreamPlayer = mix._pool[mix._rr - 1]
		_check(pull.bus == mix.TOOL_BUS, "Tool did not contact the hull")
		_check(pull.stream == mix.stream(mix.HALF_PULLS[mix._last_take.tester_draw]), "Short tester stroke played every tooth")
		var ms: float = mix._reflections.tap1_delay_ms
		mix.set_compartment(AABB(-Vector3.ONE * 6, Vector3.ONE * 12), Vector3.ZERO, false)
		_check(is_equal_approx(mix._reflections.tap1_delay_ms, ms), "Repositioned a reflection during the pull")
		_check(absf(pull.pitch_scale - 1.48) < 0.10, "Tester ignored the faster return stroke")
		var cloth := false
		for voice: AudioStreamPlayer in mix._pool:
			if voice.playing and voice.bus == mix.SLEEVES[1]:
				for fold in mix.FOLDS:
					if voice.stream == mix.stream(fold):
						cloth = true
		_check(cloth, "Missing fabric at the helmet microphone")
	if frames == 59:
		mix.play("glove_rub")
		var glove: AudioStreamPlayer = mix._pool[mix._rr - 1]
		_check(glove.bus == mix.SUIT_BUS and glove.stream == mix.stream(mix.GLOVES[mix._last_take.glove_rub]), "Lost glove contact inside suit")
	if frames == 63:
		mix.play("cuff_press")
		var buckle: AudioStreamPlayer = mix._pool[mix._rr - 1]
		_check(buckle.bus == mix.SUIT_BUS and buckle.stream == mix.stream(mix.CUFFS[mix._last_take.cuff_press]), "Cuff bypassed the suit")
	if frames == 66:
		mix.play("tester_seat")
	if frames == 68:
		_check(mix._loops.lining_loop.bus == mix.SUIT_BUS and mix._loops.lining_loop.playing, "Missing chest webbing during intake")
		_check(mix._loops.cabin_loop.bus == mix.FAN_BUS and mix._loops.cabin_loop.playing, "Missing cabin air")
		_check(mix._room.wet > 0.2, "Cabin lacks room reflections")
		_check(mix._breath.bus == mix.SUIT_BUS and mix._breath.playing and mix._breath.stream in mix.INTAKES, "Missing dry intake")
		var suit := AudioServer.get_bus_index(mix.SUIT_BUS)
		_check(AudioServer.get_bus_send(suit) == mix.MIX_BUS and mix._mask.cutoff_hz < 4400.0, "Breath lost suit acoustics")
		mix.set_vent(1.0)
		mix.play("frame_shock")
		mix.set_crew_listener(true, false, 0.18, 0.7)
	if frames == 92:
		_check(maximum_lift > 0.001, "Suit did not expand on the intake")
		_check(changing_rate, "Missing change in regulator flow")
		_check(mix._filter.cutoff_hz < 1000 and mix._hull_gain > 0.5, "Air loss should leave hull contact")
		mix.set_crew_listener(true, true, 0.0, 0.9)
		_check(mix._pulse_surge == 1.0, "Detachment missed the initial pulse rise")
	if frames > 92 and frames <= 131:
		mix.set_crew_listener(true, true, 0.0, 0.9)
		var pulse: AudioStreamPlayer = mix._loops.heartbeat_loop
		_check(pulse.playing and pulse.bus == mix.MIX_BUS, "Missing internal pulse in vacuum")
		slow_pulse = minf(slow_pulse, pulse.pitch_scale)
		fast_pulse = maxf(fast_pulse, pulse.pitch_scale)
	if frames == 121:
		_check(mix._return_take >= 0 and mix._breath.stream == mix.stream(mix.EXHALES[mix._return_take])
				and mix._breath.playing, "No exhalation in vacuum")
	if frames == 131:
		_check(mix._pulse_surge < 0.80, "Repeated listener updates kept retriggering the pulse")
		_check(fast_pulse - slow_pulse > 0.02, "Pulse stayed locked to a fixed interval")
		_check(mix.chest_lift() < 0.0, "Suit did not relax with the exhale")
		_check(mix._room.wet == 0.0 and mix._loop_target.cabin_loop == 0.0, "Cabin still audible in vacuum")
		_check(mix._hull_gain == 0 and mix._hull_fader.volume_db < -90.0 and mix._breathing, "Lost suit isolation")
		var state: int = mix._variation.state
		mix.play_at("explosion_small", Vector3.LEFT * 45, Vector3.ZERO)
		mix.play("rail_pen")
		_check(mix._space_gain == 0 and mix._variation.state == state, "Remote impacts changed the isolated suit")
		mix.set_vent(0.0)
		mix.set_drive(0.0)
		mix.set_crew_listener(false)
		_check(is_nan(mix.chest_lift()), "Inactive listener still driving the pose")
		_check(mix._loop_target.heartbeat_loop > 0.7, "Pilot pulse failed to return")
		mix.set_heartbeat(0.0)
		mix.play("joint_tear")
	if frames == 154 or frames == 168:
		mix.play("brace_ratchet")
		var takes: Array = mix.JACK_LONG if frames == 154 else mix.JACK_SHORT
		var stroke: String = takes[mix._last_take[takes[0]]]
		_check(mix._pool[mix._rr - 1].stream == mix.stream(stroke), "Incorrect ratchet stroke")
		_check(mix._pool[mix._rr - 1].bus == mix.HULL_BUS, "Ratchet bypassed compartment acoustics")
	if frames == 181:
		mix.play("seal_roller")
		_check(mix._pool[mix._rr - 1].bus == mix.HULL_BUS, "Roller bypassed compartment acoustics")
	if frames == 212:
		mix.play("slate_click")
		_check(mix._pool[mix._rr - 1].bus == mix.HULL_BUS, "Slate bypassed compartment acoustics")
	if frames == 218:
		_check(not mix._loops.lining_loop.playing, "Fabric continued after leaving the suit")
		_check(not mix._loops.flow_loop.playing, "Coolant did not run down")
		_check(not mix._breath.playing and not mix._breathing, "Breathing outlived crew view")
		_check(mix._hull_gain == 1 and is_zero_approx(mix._hull_fader.volume_db)
				and mix._space_gain == 1, "Camera return failed to restore mix")
		mix.stop_all()
		_check_tracking()
		_check_overlap()
		_check_contact_response()
		_check_clatter_motion()
		_check_busy_pool()
	if frames == 225:
		_finish()
	return false


func _finish() -> void:
	if not failed:
		print("SFX waveform and listener checks passed at frame ", frames)
	quit(1 if failed else 0)
