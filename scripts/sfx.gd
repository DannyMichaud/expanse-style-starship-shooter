class_name Sfx
extends Node
## Most cues are synthesized once and cached as 16-bit, 22.05 kHz
## AudioStreamWAVs. Recorded breaths have a separate dry voice so they
## remain close to the listener even when a hull is venting.
##
## One-shots use a small round-robin player pool; the PDC clatter, the torpedo
## klaxon and the drive rumble are seamless loops on dedicated players whose
## volume is faded in _process.

const RATE := 22050
const POOL_SIZE := 20
const LINING_SECONDS := 2.31
const INTAKES := [preload("res://assets/suit/intake_a.wav"), preload("res://assets/suit/intake_b.wav")]
const RETURNS := [preload("res://assets/suit/return_a.wav"), preload("res://assets/suit/return_b.wav")]
const HITS := ["hull_hit", "hull_hit_skin", "hull_hit_brace"]
const DISCHARGES := ["railgun", "railgun_b", "railgun_c", "railgun_d"]
const LAUNCHES := ["torpedo_launch", "torpedo_launch_b", "torpedo_launch_c"]
const PUNCHES := ["rail_pen", "rail_pen_skin", "rail_pen_plate", "rail_pen_seam"]
const BURSTS := ["explosion_small", "explosion_sharp", "explosion_heavy", "explosion_vent"]
# Cached PCM is peak-normalized. Restore the difference in delivered
# energy between a scrape, a light strike and a full load on the frame.
const TAKE_DB := {"railgun": -1.4, "railgun_b": -3.2, "railgun_d": -0.8,
	"rail_pen_skin": -2.7, "rail_pen_seam": -1.1, "explosion_sharp": -2.5, "explosion_vent": -1.8}
const PULLS := ["tester_draw", "tester_draw_b", "tester_draw_c"]
const LIFT_SLIDE := "tester_draw_b"
const HALF_PULLS := ["tester_short", "tester_short_b", "tester_short_c"]
const JACK_LONG := ["brace_ratchet", "jack_long_2", "jack_long_3", "jack_long_4"]
const JACK_SHORT := ["brace_ratchet_b", "jack_short_2", "jack_short_3", "jack_short_4"]
const SHORT_BREATHS := ["draw_soft", "draw_caught", "release_soft", "release_caught"]
const EXHALES := ["release_long", "release_open", "release_soft", "release_caught"]
const FOLDS := ["sleeve", "sleeve_b", "sleeve_c"]
const GLOVES := ["glove_rub", "glove_rub_b", "glove_rub_c"]
const KEYS := ["slate_click", "slate_click_b", "slate_click_c"]
const CUFFS := ["cuff_press", "cuff_press_b", "cuff_press_c"]
const ROLLS := ["seal_roller", "seal_roller_b", "seal_roller_c"]
const STOPS := ["tester_seat", "tester_seat_b", "tester_seat_c"]
const LEFT_STEPS := ["boot", "boot_b", "boot_c"]
const RIGHT_STEPS := ["boot_r", "boot_r_b", "boot_r_c"]
const VARIANTS := {"railgun": DISCHARGES, "torpedo_launch": LAUNCHES, "rail_pen": PUNCHES,
	"explosion_small": BURSTS,
	"tester_draw": PULLS, "sleeve": FOLDS, "glove_rub": GLOVES, "slate_click": KEYS, "cuff_press": CUFFS,
	"seal_roller": ROLLS, "tester_seat": STOPS, "boot": LEFT_STEPS, "boot_r": RIGHT_STEPS}
## Relative strength of the cloth heard inside the suit. The hand that
## works the jack travels considerably further than one tapping a slate.
const HANDLING := {
	"tester_clip": -6.0, "tester_draw": -5.0, "tester_seat": -12.0, "slate_click": -16.0,
	"brace_ratchet": -1.0, "seal_roller": -5.0, "cuff_press": -5.5, "glove_rub": -8.0,
	"boot": -8.0, "boot_r": -8.0,
}
const CONTACTS := [preload("res://assets/hull/plate.wav"), preload("res://assets/hull/skin.wav"),
	preload("res://assets/hull/brace.wav")]
const STRAIN := preload("res://assets/hull/strain.wav")
const MIX_BUS := &"SfxMix"
const SUIT_BUS := &"SfxSuit"
const SLEEVES := [&"SfxLeftSleeve", &"SfxRightSleeve"]
const HULL_BUS := &"SfxHull"
const TOOL_BUS := &"SfxTools"
const FAN_BUS := &"SfxFan"
const SPACE_BUS := &"SfxSpace"
const TRACK_BUS := &"SfxTrack"
const STERN_BUS := &"SfxStern"
const MOUNT_BUS := &"SfxMount"
const PEAK := 0.84  # -1.5 dBFS

## Mix level per sound (all samples are peak-normalized at synthesis).
const KIND_DB := {
	"mount_settle": -18.5,
	"tester_clip": -14.0, "tester_draw": -14.0, "tester_seat": -14.5, "sleeve": -18.0,
	"brace_ratchet": -9.0, "seal_roller": -15.0, "slate_click": -15.0, "cuff_press": -14.5,
	"glove_rub": -15.0,
	"joint_tear": -1.0, "chunk_tear": -3.5, "frame_shock": -3.5, "boot": -15.5, "boot_r": -15.5,
	"railgun": -2.0, "torpedo_launch": -5.0, "explosion_small": -11.5, "explosion_large": -5.5,
	"hull_hit": 0.0, "hit_confirm": -10.0, "ui_click": -14.0, "ui_toggle": -13.0,
	"ui_lock": -12.0, "ui_warn": -10.5, "pdc_single": -10.0,
	"rcs_burst": -22.0, "hull_groan": -9.5, "torp_ping": -12.0,
	"rail_pen": 1.0, "rail_ricochet": -2.0, "pdc_hull_hit": -10.5,
}
## Max plays per kind per second, to keep dense fights from turning to mud.
const RATE_LIMIT := {
	"mount_settle": 2,
	"joint_tear": 4, "chunk_tear": 10, "frame_shock": 3, "boot": 5, "boot_r": 5,
	"railgun": 8, "torpedo_launch": 8, "explosion_small": 5, "explosion_large": 3,
	"hull_hit": 6, "hit_confirm": 6, "ui_click": 20, "ui_toggle": 16,
	"ui_lock": 12, "ui_warn": 8, "pdc_single": 30,
	"rcs_burst": 3, "hull_groan": 2, "torp_ping": 4,
	"rail_pen": 6, "rail_ricochet": 8, "pdc_hull_hit": 16,
}
const LOOP_NAMES := ["pdc_loop", "alarm_loop", "drive_loop", "flow_loop", "mount_loop", "rcs_loop", "rail_charge_loop", "vent_loop", "heartbeat_loop", "cabin_loop", "lining_loop"]
const LOOP_DB := {
	"cabin_loop": -25.5, "lining_loop": -20.5,
	"pdc_loop": -5.4, "alarm_loop": -13.0, "drive_loop": -11.0, "flow_loop": -13.5, "mount_loop": -10.0,
	"rcs_loop": -28.5, "rail_charge_loop": -15.5, "vent_loop": -19.0, "heartbeat_loop": -9.0,
}
const LOOP_FADE := {
	"cabin_loop": 6.0, "lining_loop": 3.6,
	"pdc_loop": 14.0, "alarm_loop": 10.0, "drive_loop": 3.0, "flow_loop": 1.4, "mount_loop": 3.6,
	"rcs_loop": 8.0, "rail_charge_loop": 6.0, "vent_loop": 2.5, "heartbeat_loop": 3.5,
}

const UI_KINDS := ["ui_click", "ui_toggle", "ui_lock", "ui_warn"]
const ALL_KINDS := JACK_LONG + JACK_SHORT + SHORT_BREATHS + HALF_PULLS + PULLS + STOPS + FOLDS + GLOVES + KEYS + CUFFS + ROLLS + LEFT_STEPS + RIGHT_STEPS + [
	"lining_loop", "mount_loop", "mount_settle", "release_long", "release_open",
	"tester_clip",
	"frame_shock", "cabin_loop", "joint_tear", "chunk_tear",
	"ui_click", "ui_toggle", "ui_lock", "ui_warn",
	"pdc_single", "railgun", "torpedo_launch", "hit_confirm", "rcs_burst", "torp_ping", "pdc_hull_hit",
	"pdc_loop", "alarm_loop", "drive_loop", "flow_loop", "rcs_loop", "rail_charge_loop", "vent_loop", "heartbeat_loop",
	"explosion_small", "explosion_sharp", "explosion_heavy", "hull_groan", "rail_ricochet", "rail_pen", "hull_hit", "explosion_large",
	"hull_hit_skin", "hull_hit_brace",
	"railgun_b", "railgun_c", "railgun_d", "torpedo_launch_b", "torpedo_launch_c", "rail_pen_skin", "rail_pen_plate",
	"rail_pen_seam", "explosion_vent",
]

# Keep these generators in their original order. They consume simulation
# randomness during preloading.
const RNG_CUES := ["ui_click", "pdc_single", "pdc_hull_hit", "drive_loop", "rcs_burst", "rcs_loop",
	"hull_groan", "vent_loop", "heartbeat_loop"]
const WEB_BANK := "res://web_cache/sfx.res"
static var _streams: Dictionary = _web_streams() if OS.has_feature("web") else {}
static var _warm_idx := 0
# The sustained metal mix uses its own seed and can be baked without
# advancing simulation randomness. Keep procedural generation as a fallback.
const MECHANICAL_LOOP := "res://assets/hull/mechanical_loop.res"
static var synth_msec := 0

var _hull_bus := -1
var _space_bus := -1
var _suit_bus := -1
var _suit_db := 0.0
var _camera_span := 0.0
var _filter: AudioEffectLowPassFilter
var _hull_fader: AudioEffectAmplify
var _hull_gain := -1.0
var _space_gain := -1.0
var _cutoff := 0.0
var _inside := false
var _detached := false
var _pressure := 1.0
var _pilot_stress := 0.0
var _suit_stress := 0.0
var _pulse_shift := 0.0
var _pulse_level := 0.0
var _pulse_surge := 0.0
var _room: AudioEffectReverb
var _reflections: AudioEffectDelay
var _wall_pan := Vector2.ZERO
var _tool_tail := 0.0
var _fan_pan: AudioEffectPanner
var _track_filter: AudioEffectLowPassFilter
var _stern_pan: AudioEffectPanner
var _stern_filter: AudioEffectLowPassFilter
var _mount_pan: AudioEffectPanner
var _mount_bearing := 0.0
var _exposure := 0.0
var _hull_scale := 0.0
var _thrust := 0.0
var _tracking := false
var _stand_off := 0.0
var _range_gain := 1.0
var _stern_bearing := 0.0
var _stern_gain := 1.0
var _vent_onset := 0.0
var _clatter_offset := 0.0
var _clatter_run := 0.0
var _clatter_starts := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var _clatter_slot := 0
var _clatter_next: AudioStreamPlayer
var _clatter_rng := RandomNumberGenerator.new()
var _clatter_hold := 0.0
var _clatter_blend := 0.0
var _clatter_rate := 1.0
var _next_rate := 1.0
var _impact_load := 0.0
var _impact_direction := Vector2.ZERO
var _impact_duck := 0.0
var _fan_bearing := 0.0
var _bay := 0.4
var _room_size := 0.0
var _breath: AudioStreamPlayer
var _mask: AudioEffectLowPassFilter
var _breathing := false
var _effort := 0.0
var _wind := 0.0
var _depth := 1.0
var _take := -1
var _return_take := -1
var _draw_attack := 0.0
var _draw_end := 0.0
var _catch_at := 0.0
var _catch_db := 0.0
var _breath_rate := 1.0
var _release := 0.0
var _breath_gain := 0.0
var _last_lift := NAN
var _webbing_speed := 0.0
var _harness_load := 0.0
var _lining_offset := 0.0
var _breath_gap := 0.0
var _hold := 0.0
var _intake := true
var _pool: Array[AudioStreamPlayer] = []
var _channels: Array[StringName] = []
var _panners: Array[AudioEffectPanner] = []
var _distance_filters: Array[AudioEffectLowPassFilter] = []
var _variation := RandomNumberGenerator.new()
var _contact_rng := RandomNumberGenerator.new()
var _stiffness: Dictionary = {}
var _rr := 0
var _hit_take := 0
var _last_take: Dictionary = {}
var _prior_impact: Dictionary = {}
var _ratchet_return := false
var _recent: Dictionary = {}          # kind -> [window_start_ms, count]
var _loops: Dictionary = {}           # name -> AudioStreamPlayer
var _loop_gain: Dictionary = {}       # name -> current linear gain
var _loop_target: Dictionary = {}     # name -> target linear gain
var _loop_pitch: Dictionary = {}      # name -> pitch_scale


func _ready() -> void:
	_contact_rng.seed = 67481
	# Silent test runs and dedicated servers have no output to drain
	# pending voices on exit. Movie capture can still request a mix.
	if AudioServer.get_driver_name() == "Dummy" and Engine.get_write_movie_path().is_empty():
		set_process(false)
		return
	_ensure_ui_streams()
	_setup_buses()
	_breath = AudioStreamPlayer.new()
	_breath.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	_breath.bus = SUIT_BUS
	add_child(_breath)
	_clatter_next = AudioStreamPlayer.new()
	_clatter_next.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	_clatter_next.bus = HULL_BUS
	add_child(_clatter_next)
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(p)
		_pool.append(p)
	for n in LOOP_NAMES:
		var lp := AudioStreamPlayer.new()
		lp.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		if _streams.has(n):
			lp.stream = _streams[n]
		lp.bus = HULL_BUS
		if n == "heartbeat_loop":
			lp.bus = MIX_BUS
		elif n == "mount_loop":
			lp.bus = MOUNT_BUS
		elif n == "lining_loop":
			lp.bus = SUIT_BUS
		elif n == "cabin_loop":
			lp.bus = FAN_BUS
		lp.volume_db = -80.0
		add_child(lp)
		_loops[n] = lp
		_loop_gain[n] = 0.0
		_loop_target[n] = 0.0
		_loop_pitch[n] = 1.0


func _exit_tree() -> void:
	stop_all()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED:
		var paused := what == NOTIFICATION_PAUSED
		if _breath != null:
			_breath.stream_paused = paused
		if _clatter_next != null:
			_clatter_next.stream_paused = paused
		for p in _pool:
			p.stream_paused = paused
		for n in _loops:
			_loops[n].stream_paused = paused


func _process(dt: float) -> void:
	_tool_tail = maxf(0.0, _tool_tail - dt)
	_perspective(dt)
	_breathe(dt)
	if _tracking:
		# A near pass separates the frame vibration from the much
		# narrower source at the exhaust. Let the casing occlude the
		# high end as the camera crosses to the nose of the ship.
		var near := 1.0 - _stand_off
		_track_filter.cutoff_hz = 365.0 + 6650.0 * near * near
		_stern_filter.cutoff_hz = 165.0 + _exposure * (840.0 + 3000.0 * _thrust)
		_stern_pan.pan = move_toward(_stern_pan.pan, _stern_bearing, 3.8 * dt)
		_mount_pan.pan = move_toward(_mount_pan.pan, _mount_bearing, 3.8 * dt)
		var recovery := exp(-6.0 * dt)
		_impact_load *= recovery
		_impact_direction *= recovery
		_impact_duck = move_toward(_impact_duck, minf(_impact_load, 1.0), dt * 9.0)
		_vent_onset *= exp(-1.85 * dt)
	for n in _loops:
		var g: float = _loop_gain[n]
		var tg: float = _loop_target[n]
		# An idle loop is already stopped. The mount alone derives its
		# target from the exterior drive rather than the loop table.
		if tg == 0.0 and g == 0.0 and n != "mount_loop":
			continue
		var p: AudioStreamPlayer = _loops[n]
		if _tracking and not _inside:
			# Preserve the first hiss of a new leak, then let the quieter
			# steady flow recede under the ship's remaining machinery.
			if n == "vent_loop":
				if tg > 0.0 and g == 0.0:
					_vent_onset = 1.0
				tg *= 0.17 + 0.78 * _vent_onset
			elif n == "rcs_loop":
				tg *= 0.49
			elif n == "pdc_loop":
				tg *= 0.59 - 0.27 * _stand_off
			elif n == "drive_loop":
				tg *= (0.65 + 0.24 * _hull_scale) * (0.80 + 0.20 * _stern_gain)
			elif n == "flow_loop":
				tg *= _stern_gain * (0.32 + 0.31 * _exposure)
			elif n == "mount_loop":
				tg = _thrust * (0.57 + 0.30 * _hull_scale) * (0.71 + 0.50 * _exposure)
			tg *= _range_gain * (1.0 - 0.43 * _impact_duck)
		if n == "vent_loop" and _inside:
			tg *= sqrt(_pressure)
		if n == "pdc_loop":
			# The contact stops quickly. After a sustained load the
			# suspension relaxes through the same acoustic path.
			if tg > 0.0:
				_clatter_run += dt
			else:
				if _clatter_run >= 0.18 and g > 0.01 and p.playing:
					var strength := g * lerpf(0.58, 1.0, smoothstep(0.18, 0.88, _clatter_run))
					_play("mount_settle", linear_to_db(strength), p.pitch_scale, p.bus)
				_clatter_run = 0.0
			# Follow the relative change in level. A quiet source previously
			# reached full volume in one frame, chattering across cuts.
			var rate: float = LOOP_FADE[n] if tg > g else 21.0
			g = lerpf(g, tg, 1.0 - exp(-rate * dt))
		else:
			g = move_toward(g, tg, LOOP_FADE[n] * dt)
		_loop_gain[n] = g
		if g <= 0.001:
			if p.playing:
				if n == "pdc_loop":
					# Resume the sequence of contacts where this burst
					# ended instead of repeating the same opening group.
					_clatter_offset = fmod(p.get_playback_position(), p.stream.get_length())
					_clatter_next.stop()
				p.stop()
			continue
		if p.stream == null:
			p.stream = _ensure_stream(n)
		var target_db: float = linear_to_db(g) + float(LOOP_DB[n])
		if _inside and n == "rail_charge_loop":
			target_db -= 11.0
		var pitch: float = _loop_pitch[n]
		if _tracking and not _inside and n == "vent_loop":
			pitch *= 0.64 + 0.19 * _vent_onset + 0.23 * tg
		if n == "pdc_loop":
			if _tracking and not _inside:
				pitch *= lerpf(1.09, 0.82, _hull_scale)
			_clatter(p, target_db, pitch, dt)
			continue
		if n == "mount_loop":
			pitch = lerpf(1.28, 0.68, _hull_scale) * (0.87 + 0.17 * _thrust)
		if n == "heartbeat_loop" and _breathing:
			pitch += _pulse_cadence(dt)
			target_db += _pulse_level
		if not p.playing:
			p.volume_db = target_db
			p.pitch_scale = pitch
			p.play(_lining_offset if n == "lining_loop" else 0.0)
		elif absf(p.volume_db - target_db) > 0.15:
			p.volume_db = target_db
		if n == "flow_loop" or n == "mount_loop" or (_tracking and n == "drive_loop"):
			# Follow a throttle change smoothly. A change of hull scale
			# is a cut to another ship, so avoid a long pitch bend.
			var slew := 1.16 if n == "mount_loop" else 0.43
			if _tracking and absf(p.pitch_scale - pitch) > 0.22:
				p.pitch_scale = pitch
			elif p.pitch_scale != pitch:
				p.pitch_scale = move_toward(p.pitch_scale, pitch, slew * dt)
		elif absf(p.pitch_scale - pitch) > 0.008:
			p.pitch_scale = pitch


## Read different runs of contacts from the cached recording. Overlap only
## during the handoff, with enough separation to avoid comb filtering.
## The independent random sequence leaves suit and impact choices intact.
func _clatter(playing: AudioStreamPlayer, level_db: float, pitch: float, dt: float) -> void:
	if not playing.playing:
		_clatter_rate = _clatter_rng.randf_range(0.89, 1.10)
		_clatter_hold = _clatter_rng.randf_range(0.32, 0.79)
		playing.pitch_scale = pitch * _clatter_rate
		playing.volume_db = level_db
		_clatter_starts.fill(_clatter_offset)
		playing.play(_clatter_offset)
		return
	playing.pitch_scale = pitch * _clatter_rate
	_clatter_hold -= dt
	if _clatter_hold > 0.0:
		playing.volume_db = level_db
		return
	if not _clatter_next.playing:
		var length := playing.stream.get_length()
		var jump := length * _clatter_rng.randf_range(0.31, 0.69)
		_clatter_blend = 0.0
		_next_rate = _clatter_rng.randf_range(0.86, 1.14)
		_clatter_next.stream = playing.stream
		_clatter_next.bus = playing.bus
		_clatter_next.pitch_scale = pitch * _next_rate
		_clatter_next.volume_db = -80.0
		# Leave room for the next run without replaying a group we
		# just heard. Accept a clear stretch early so the handoffs
		# do not fall into a pattern of equally spaced starts.
		var cursor := playing.get_playback_position()
		var best := -1.0
		var start := 0.0
		for i in 4:
			var offset := fmod(jump + length * 0.19 * i, length * 0.55) + length * 0.10
			var at := fmod(cursor + offset, length)
			var gap := length
			for earlier in _clatter_starts:
				var delta := absf(earlier - at)
				gap = minf(gap, minf(delta, length - delta))
				if gap <= best:
					break
			if gap > best:
				start = at
				best = gap
				if gap >= 0.65:
					break
		_clatter_starts[_clatter_slot] = start
		_clatter_slot = (_clatter_slot + 1) % _clatter_starts.size()
		_clatter_next.play(start)
		return
	_clatter_blend = minf(1.0, _clatter_blend + dt / 0.17)
	var angle := _clatter_blend * PI * 0.5
	_clatter_next.pitch_scale = pitch * _next_rate
	_clatter_next.volume_db = level_db + linear_to_db(maxf(0.0001, sin(angle)))
	playing.volume_db = level_db + linear_to_db(maxf(0.0001, cos(angle)))
	if _clatter_blend >= 1.0:
		playing.stop()
		_loops.pdc_loop = _clatter_next
		_clatter_next = playing
		_clatter_rate = _next_rate
		_clatter_hold = _clatter_rng.randf_range(0.28, 0.82)


# --- Public API --------------------------------------------------------------

## The observer hears a cinematic exterior mix. The drive sits aft, so
## passing the stern moves the exhaust ahead of the heavier frame.
## Distance to the closest point along the keel keeps beam passes
## distinct from looking down the axis of a long ship.
func set_observer_focus(eye := Transform3D.IDENTITY, hull := Transform3D.IDENTITY, length := 0.0) -> void:
	if _loops.is_empty():
		return
	var active := length > 0.0 and not _inside
	if active != _tracking:
		_tracking = active
		_impact_load = 0.0
		_impact_direction = Vector2.ZERO
		_impact_duck = 0.0
		_vent_onset = 0.0
		for n in ["rcs_loop", "vent_loop", "rail_charge_loop"]:
			_loops[n].bus = TRACK_BUS if active else HULL_BUS
		_loops.pdc_loop.bus = MOUNT_BUS if active else HULL_BUS
		_clatter_next.bus = _loops.pdc_loop.bus
		_loops.drive_loop.bus = MOUNT_BUS if active else HULL_BUS
		_loops.flow_loop.bus = STERN_BUS if active else HULL_BUS
	if active:
		var to_hull := hull.origin - eye.origin
		var aft := hull.basis.z
		var to_drive := to_hull + aft * (0.46 * length)
		var along := clampf(-to_hull.dot(aft), -0.44 * length, 0.44 * length)
		var range_m := maxf(0.0, (to_hull + along * aft).length() - 0.10 * length)
		_hull_scale = smoothstep(log(36.0), log(760.0), log(length))
		_stand_off = range_m / (range_m + 155.0 + 1.36 * length)
		# Once the camera pulls clear of the ship, lose the local
		# machinery more quickly. Keep its one-shots at the same range.
		_range_gain = (1.0 - 0.89 * _stand_off) * (1.0 - 0.46 * smoothstep(0.48, 0.94, _stand_off))
		_mount_bearing = clampf(0.91 * eye.basis.x.dot(to_hull.normalized()), -0.48, 0.48)
		_stern_bearing = clampf(1.7 * eye.basis.x.dot(to_drive.normalized()), -0.76, 0.76)
		_exposure = smoothstep(-0.95, 0.72, -aft.dot(to_drive.normalized()))
		_stern_gain = lerpf(0.46, 1.33, _exposure)


## Play the cached rack slide through the local tool path. The stop at
## 0.477 s seats about 0.85 s into the jack's one-second opening stroke.
## Direct selection keeps the next glove, breath and ratchet unchanged.
func play_brace_lift() -> void:
	if _inside and not _detached:
		_play(LIFT_SLIDE, -18.5, 0.56, TOOL_BUS)


func play(kind: String, volume_db := 0.0, pitch := 1.0) -> void:
	var handling := _inside and not _detached and HANDLING.has(kind)
	if handling:
		# Preserve the separate acoustic paths. A fold against a shoulder
		# pad reaches the microphone directly, the tool rings in the cabin.
		var left := kind in ["brace_ratchet", "tester_seat", "boot_r"]
		_play("sleeve", volume_db + float(HANDLING[kind]) + _variation.randf_range(-2.0, 2.0),
			minf(pitch, 1.1) * _variation.randf_range(0.81, 1.18), SLEEVES[0 if left else 1])
		pitch *= _variation.randf_range(0.94, 1.05)
		volume_db += _variation.randf_range(-1.4, 1.2)
	if kind == "cuff_press" or kind == "glove_rub":
		_play(kind, volume_db, pitch, SUIT_BUS)
		return
	if handling:
		_play(kind, volume_db, pitch, TOOL_BUS)
		return
	# The remote launch bay couples through the frame. Keep the knock
	# behind the operator's much closer work, even during a salvo.
	if _inside and kind == "torpedo_launch":
		volume_db -= 13.0
	var private := kind in UI_KINDS or kind in ["hit_confirm", "frame_shock"]
	_play(kind, volume_db, pitch, MIX_BUS if private else HULL_BUS)


func play_at(kind: String, world_pos: Vector3, listener_pos: Vector3, max_dist := 30000.0, right := Vector3.ZERO, source_pitch := 1.0, volume_db := 0.0) -> void:
	# Once the cabin is silent, distant events must not advance the suit
	# variation sequence or restart halfway through a tail on a camera cut.
	if _inside and (_detached or _pressure <= 0.0):
		return
	var d := world_pos.distance_to(listener_pos)
	if d >= max_dist:
		return
	var gain := 1.0 / (1.0 + pow(d / 2000.0, 1.5))
	gain *= 1.0 - smoothstep(max_dist * 0.7, max_dist, d)
	if gain < 0.003:
		return
	var pitch := lerpf(1.0, 0.8, d / max_dist) * _variation.randf_range(0.96, 1.04)
	var bearing := listener_pos.direction_to(world_pos).dot(right)
	_play(kind, linear_to_db(gain) + volume_db, pitch * source_pitch, SPACE_BUS, bearing, d)


func set_pdc_firing(active: bool, intensity := 1.0) -> void:
	_loop_target["pdc_loop"] = clampf(intensity, 0.0, 1.5) if active else 0.0


func set_alarm(active: bool) -> void:
	_loop_target["alarm_loop"] = 1.0 if active else 0.0


func set_drive(throttle: float, hull_length := 50.0) -> void:
	var t := clampf(throttle, 0.0, 1.0)
	_thrust = t
	# Hull vibration reacts quickly to thrust. Flow in the machinery
	# builds and subsides more slowly. Larger hulls carry a lower note.
	var scale := smoothstep(35.0, 420.0, hull_length)
	_loop_target["drive_loop"] = 0.0 if t <= 0.001 else 0.25 + 0.75 * t
	_loop_pitch["drive_loop"] = 0.86 + 0.28 * t - 0.135 * scale
	_loop_target["flow_loop"] = t * (0.55 + 0.45 * t)
	_loop_pitch["flow_loop"] = 0.78 + 0.45 * t - 0.26 * scale


func set_rcs(intensity: float) -> void:
	var v := clampf(intensity, 0.0, 1.0)
	_loop_target["rcs_loop"] = 0.0 if v < 0.05 else v
	_loop_pitch["rcs_loop"] = 0.94 + 0.12 * v


func set_rail_charge(charge_frac: float, observer := false) -> void:
	if charge_frac < 0.70 or charge_frac >= 0.999:
		_loop_target["rail_charge_loop"] = 0.0
		return
	var u := clampf((charge_frac - 0.70) / 0.30, 0.0, 1.0)
	# A pilot needs a distinct charge cue. Keep only a quiet mechanical
	# rise on the exterior soundtrack when observing a succession of ships.
	_loop_target["rail_charge_loop"] = (0.18 + 0.82 * u) * (0.14 if observer else 1.0)
	_loop_pitch["rail_charge_loop"] = 0.74 + 0.24 * u if observer else 0.78 + 0.62 * u


func set_vent(intensity: float) -> void:
	var v := clampf(intensity, 0.0, 1.0)
	_loop_target["vent_loop"] = 0.0 if v < 0.01 else v


func set_heartbeat(stress_frac: float) -> void:
	_pilot_stress = stress_frac
	_pulse()


func _pulse() -> void:
	var v := clampf(_suit_stress if _inside else _pilot_stress, 0.0, 1.0)
	_loop_target["heartbeat_loop"] = 0.0 if v < 0.02 else 0.2 + 0.8 * v
	_loop_pitch["heartbeat_loop"] = 0.92 + 0.63 * v


## Follow the regulator's actual intake and release. Leave enough inertia
## for the pulse to catch up after a rapid breath or a sudden loss of air.
func _pulse_cadence(dt: float) -> float:
	# The first few beats after losing contact are prominent. As they
	# recede, let the pattern of drawing, bracing and releasing dominate.
	_pulse_surge *= exp(-0.28 * dt)
	var filling := 1.0 if not _intake else -1.0
	var movement := _webbing_speed * _depth
	var brace := _hold if not _breath.playing else 0.0
	var shift := _wind * 0.09 + 0.28 * _pulse_surge - 0.11 * brace
	shift += filling * (0.068 + 0.14 * movement) + _harness_load * 0.08
	# A lighter closure carries poorly through a loose harness. The
	# pressure of the next draw brings it forward again.
	var phase := fmod(_loops.heartbeat_loop.get_playback_position(), 1.0)
	var closure := smoothstep(0.08, 0.21, phase) * (1.0 - smoothstep(0.33, 0.45, phase))
	var contact := clampf(0.48 * _pulse_surge + 0.8 * movement + _harness_load
		+ smoothstep(0.80, 1.25, _depth) * 0.52, 0.0, 1.0)
	# Let the first few beats break through, then move back behind the
	# mask. Keep more of the pressure under sustained exertion.
	var settle := (1.0 - _pulse_surge) * (1.0 - 0.39 * _wind)
	var level := -3.1 + 3.3 * _pulse_surge - 4.1 * settle - filling * (1.2 + 3.8 * movement)
	level -= (1.0 - contact) * (1.3 + 8.1 * closure)
	shift += 0.16 * (contact - 0.48)
	_pulse_shift = lerpf(_pulse_shift, shift, 1.0 - exp(-3.7 * dt))
	_pulse_level = lerpf(_pulse_level, level, 1.0 - exp(-11.2 * dt))
	# Change the interval mostly in the quiet space after each pair.
	# This keeps the two thumps from bending in pitch during an intake.
	var gap := smoothstep(0.36, 0.54, phase) * (1.0 - smoothstep(0.88, 1.0, phase))
	return _pulse_shift * (0.45 + 1.52 * gap)


func stop_all() -> void:
	_thrust = 0.0
	_clatter_offset = 0.0
	_clatter_run = 0.0
	if _clatter_next != null:
		_clatter_next.stop()
	if _breath != null:
		_breath.stop()
	_breathing = false
	_reset_respiration()
	for p in _pool:
		p.stop()
	for n in _loops:
		_loops[n].stop()
		_loop_gain[n] = 0.0
		_loop_target[n] = 0.0


func _reset_respiration() -> void:
	_last_lift = NAN
	_webbing_speed = 0.0
	_harness_load = 0.0
	_loop_target["lining_loop"] = 0.0
	_wind = 0.0
	_pulse_shift = 0.0
	_pulse_level = 0.0
	_pulse_surge = 0.0
	_hold = 0.0
	_breath_gain = 0.0
	_breath_gap = 0.0
	_intake = true


# --- Internals ----------------------------------------------------------------

func _alternate(kind: String, choices: Array = [], distant := false) -> String:
	if choices.is_empty():
		choices = VARIANTS[kind]
	# Faint background events must not consume the foreground rotation.
	var key := kind + "_distant" if distant else kind
	var previous: int = _last_take.get(key, -1)
	var step := _variation.randi_range(1, choices.size() if previous < 0 else choices.size() - 1)
	var index := (previous + step) % choices.size()
	if kind in ["rail_pen", "explosion_small", "railgun"]:
		# With four materials we can keep two in reserve. Avoid returning
		# to the same crack every other beat during a sustained barrage.
		var prior: int = _prior_impact.get(key, -1)
		if index == prior:
			index = (index + 1) % choices.size()
			if index == previous:
				index = (index + 1) % choices.size()
		_prior_impact[key] = previous
	_last_take[key] = index
	return choices[index]


## A distant return must never cut through the attack of a nearby impact
## or steal a private suit cue. Estimate the decaying tail from the audio
## clock only when the pool is busy. Keep the usual rotation for ties.
func _voice(bus: StringName, level_db: float) -> int:
	var quietest := level_db if bus == SPACE_BUS else INF
	var slot := -1
	for i in POOL_SIZE:
		var index := (_rr + i) % POOL_SIZE
		var player := _pool[index]
		if not player.playing:
			return index
		var remote := player.bus == _channels[index]
		if not remote and bus == SPACE_BUS:
			continue
		var progress := player.get_playback_position() / player.stream.get_length()
		var remaining := player.volume_db - 42.0 * progress + (0.0 if remote else 18.0)
		if remaining < quietest:
			quietest = remaining
			slot = index
	return slot


func _play(kind: String, volume_db: float, pitch: float, bus: StringName, bearing := 0.0, distance := 0.0) -> void:
	if _pool.is_empty() or (_detached and bus == HULL_BUS):
		return
	var now := Time.get_ticks_msec()
	var r: Array = _recent.get(kind, [0, 0])
	if now - int(r[0]) >= 1000:
		r = [now, 0]
	if int(r[1]) >= int(RATE_LIMIT.get(kind, 20)):
		return
	var load := 0.0
	var pan := 0.73 * clampf(bearing, -1.0, 1.0)
	var direction := Vector2.ZERO
	if bus == SPACE_BUS and _tracking and not _inside:
		# Spread nearby sources across the tracking view, preserving the
		# centre and easing back to normal perspective in the distance.
		var width := 3.9 * (1.0 - smoothstep(1300.0, 5600.0, distance))
		pan *= (1.0 + width) / (1.0 + width * absf(bearing))
		# A recent strike masks more of a second one on the same bearing
		# than a reply across the frame. Retain only the weighted direction
		# and energy of the preceding sound, without scanning active voices.
		direction = Vector2(0.20, pan).normalized()
		var overlap := 0.86 * _impact_load + 0.52 * direction.dot(_impact_direction)
		volume_db -= 8.4 * smoothstep(1200.0, 6900.0, distance)
		var level := db_to_linear(volume_db)
		volume_db -= minf(overlap, 2.0) * (4.8 - 3.4 * level)
		load = level * level
	volume_db += float(KIND_DB.get(kind, 0.0))
	var slot := _voice(bus, volume_db)
	if slot == -1 or (kind in ["mount_settle", LIFT_SLIDE] and _pool[slot].playing):
		return
	# All takes share one rate limit, priority and spatial routing. Only
	# accepted events advance the sequence, independent of the battle RNG.
	var take := kind
	if kind == "hull_hit":
		take = HITS[_hit_take]
		_hit_take = (_hit_take + 1) % HITS.size()
	elif VARIANTS.has(kind):
		take = _alternate(kind, [], bus == SPACE_BUS and distance > 3500.0)
		if kind == "tester_draw" and pitch > 1.25:
			take = HALF_PULLS[PULLS.find(take)]
	elif kind == "brace_ratchet":
		var throws: Array = JACK_SHORT if _ratchet_return else JACK_LONG
		take = _alternate(throws[0], throws)
		# Less load on the short throw. Its teeth should remain audible
		# underneath the glove even after normalizing the cached wave.
		if _ratchet_return:
			volume_db -= 3.4
		_ratchet_return = not _ratchet_return
	var st := _ensure_stream(take)
	if st == null:
		push_warning("Sfx: unknown sound '%s'" % kind)
		return
	r[1] = int(r[1]) + 1
	_recent[kind] = r
	var p := _pool[slot]
	_rr = (slot + 1) % POOL_SIZE
	p.stop()
	p.stream = st
	if bus == SPACE_BUS:
		_impact_load += load
		_impact_direction += load * direction
		if _impact_load > 2.0:
			_impact_direction *= 2.0 / _impact_load
			_impact_load = 2.0
		# Each voice retains its own spectrum and bearing through the tail.
		# Reusing a shared panner would drag earlier impacts across the field.
		_panners[slot].pan = pan
		var bandwidth := 11000.0
		if _tracking and not _inside and distance < 3500.0 and kind in ["rail_pen", "explosion_small", "railgun"]:
			# A strike over a support rings higher than a flexible panel.
			# Vary each material separately, leaving the take order, crew
			# cues and distant events on their own random sequences.
			var previous: float = _stiffness.get(take, -1.0)
			var stiffness := _contact_rng.randf()
			if previous >= 0.0:
				stiffness = fmod(previous + 0.29 + 0.42 * stiffness, 1.0)
			_stiffness[take] = stiffness
			var near := 1.0 - smoothstep(1550.0, 3500.0, distance)
			pitch *= 1.0 + near * (stiffness - 0.5) * 0.28
			bandwidth *= lerpf(1.0, 0.23 + 0.77 * stiffness, near)
		_distance_filters[slot].cutoff_hz = 610.0 + bandwidth / (1.0 + pow(distance / 1500.0, 2.45))
		p.bus = _channels[slot]
	elif bus == HULL_BUS and _tracking and not _inside:
		# Keep a short thruster puff at the same range as its steady flow.
		p.bus = TRACK_BUS
		volume_db += linear_to_db(_range_gain)
	else:
		p.bus = bus
	p.volume_db = volume_db + float(TAKE_DB.get(take, 0.0))
	p.pitch_scale = maxf(pitch, 0.05)
	if bus == TOOL_BUS:
		_tool_tail = maxf(_tool_tail, st.get_length() / p.pitch_scale + 0.03)
	p.play()


## A listener rides with the selected crew member. Hull-borne vibration
## survives loss of air. Losing physical contact cuts it completely, while
## the suit regulator and the player's interface remain in the mix.
func set_crew_listener(active: bool, adrift := false, pressure := 1.0, effort := 0.0, breathing := true,
		power := 1.0, stress := 0.0, camera_span := 0.0) -> void:
	if _loops.is_empty():
		return
	if not active or not adrift or not breathing:
		_pulse_surge = 0.0
	elif not _detached:
		_pulse_surge = 1.0
	_inside = active
	_detached = active and adrift
	_pressure = clampf(pressure, 0.0, 1.0) if active else 1.0
	_camera_span = camera_span if active and not adrift else 0.0
	var load := clampf(maxf(effort, stress * 0.74), 0.0, 1.0)
	if active and breathing and _breathing:
		# Leaning in to take a load and letting it go both shift the webbing.
		_harness_load = maxf(_harness_load, smoothstep(0.04, 0.27, absf(load - _effort)))
	_breathing = active and breathing
	_effort = load
	# Air handling coasts down as this compartment loses pressure or power.
	var fan := clampf(power, 0.0, 1.0)
	_loop_target["cabin_loop"] = fan * sqrt(_pressure) if active and not adrift else 0.0
	_loop_pitch["cabin_loop"] = 0.72 + 0.28 * fan
	var air_loss := 0.51 * (1.0 - smoothstep(0.0, 0.84, _pressure))
	_suit_stress = clampf(maxf(stress, air_loss), 0.0, 1.0) if breathing else 0.0
	_pulse()


## Upper chest travel in metres. _intake names the NEXT stroke, so during
## the pause after drawing air the suit stays expanded. Use the sound clock
## to keep hands and harness in step with the valve even at low frame rates.
func chest_lift() -> float:
	if not _breathing or _breath == null or _breath.stream == null:
		return NAN
	var t := 1.0
	if _breath.playing:
		t = clampf(_breath.get_playback_position() / _breath.stream.get_length(), 0.0, 1.0)
	var fill := 1.0 - smoothstep(0.0, 0.93, sqrt(t)) if _intake else smoothstep(0.0, 0.94, t)
	if _intake:
		fill += _held_air() * smoothstep(0.08, 0.29, t) * (1.0 - smoothstep(0.42, 0.82, t))
	return 0.011 * _depth * fill - 0.005


## On a long, loaded exhale the suit holds some air through the middle
## of the stroke. The second puff and the motion share one sound clock.
func _held_air() -> float:
	return 0.18 * smoothstep(0.42, 0.62, _release) * (0.36 + 0.64 * _wind)


## A deep inspiration lends weight to the following release. Recover over
## several seconds, so dropping the tool doesn't instantly silence the suit.
func _breathe(dt: float) -> void:
	if not _breathing and _breath_gain == 0.0:
		return
	_breath_gain = move_toward(_breath_gain, 1.0 if _breathing else 0.0, dt * 7.0)
	if _breath_gain <= 0.0:
		_breath.stop()
		_reset_respiration()
		return
	_wind = move_toward(_wind, _effort, dt * (1.65 if _effort > _wind else 0.15))
	if not _breath.playing and _breathing:
		_breath_gap -= dt * lerpf(1.0, 3.45, _wind)
		if _breath_gap <= 0.0:
			_start_breath()
	var valve := -3.8 if not _intake else -0.5
	if _breath.playing:
		var t := _breath.get_playback_position() / _breath.stream.get_length()
		if _intake:
			# A longer release spreads the pressure out across the stroke
			# instead of repeating the same sharp puff at the valve.
			var sigh := smoothstep(0.22, 0.62, _release)
			var rise := smoothstep(0.17, 0.45, t)
			var fall := smoothstep(_release, _release + 0.38, t)
			valve += sigh * lerpf(-11.0, 4.5, rise) - 18.0 * fall - 1.7 * (1.0 - _wind)
			var held := _held_air()
			var pause := 1.0 - smoothstep(0.04, 0.198, absf(t - 0.64 * _release))
			valve += held * (6.0 * rise - 49.0 * pause)
			# A shallow draw lets the pressure bleed away more gently.
			valve -= (6.5 - 4.0 * _wind) * (1.0 - smoothstep(0.05, 0.32, t))
			_breath.pitch_scale = _breath_rate * (1.06 - 0.09 * sigh - 0.11 * fall - 0.62 * held * pause)
		else:
			# Ease into the recorded regulator onset. Sometimes a second
			# pull of air interrupts the draw, especially under load.
			var flow := smoothstep(0.12, _draw_attack, t) * (1.0 - smoothstep(_draw_end - 0.23, _draw_end, t))
			var dip := 1.0 - smoothstep(0.0, 0.128, absf(t - _catch_at))
			valve -= 17.0 * (1.0 - flow) + _catch_db * dip
			_breath.pitch_scale = _breath_rate * (0.94 + 0.10 * flow - 0.005 * _catch_db * dip)
	_breath.volume_db = linear_to_db(_breath_gain * _depth) + lerpf(-20.0, -12.0, _wind) + valve
	# The harness moves with the same chest travel as the suit mesh.
	# Don't restart the grain at the same point on every breath.
	var lift := chest_lift()
	var speed := 0.0
	if not is_nan(lift) and not is_nan(_last_lift):
		speed = smoothstep(0.001, 0.02, absf(lift - _last_lift) / maxf(0.001, dt))
	_last_lift = lift
	# Take up the slack before the yoke drags, especially on a shallow
	# breath. Soften the speed steps from the audio playback clock.
	_webbing_speed = lerpf(_webbing_speed, speed, 1.0 - exp(-11.5 * dt))
	_harness_load = move_toward(_harness_load, 0.0, 0.88 * dt)
	var tension := smoothstep(0.71, 1.17, _depth) * (0.29 + 0.18 * _wind)
	_loop_target.lining_loop = _breath_gain * (0.65 * _harness_load + _webbing_speed * tension)
	_loop_pitch.lining_loop = 0.77 + 0.31 * _webbing_speed + 0.15 * _harness_load
	_lining_offset = fposmod(_lining_offset + dt, LINING_SECONDS)


func _start_breath() -> void:
	if _intake:
		# A deeper draw can be held while taking a load. The next
		# breath after a long hold tends to be a quicker recovery.
		var recovery := _hold
		_depth = _variation.randf_range(0.68, 1.10) + _wind * 0.18 - 0.14 * recovery
		_take = _variation.randi_range(0, 1) if _take < 0 else (_take + _variation.randi_range(1, 3)) % 4
		_breath.stream = INTAKES[_take] if _take < 2 else _ensure_stream(SHORT_BREATHS[_take - 2])
		_draw_attack = _variation.randf_range(0.25, 0.53) - 0.08 * _wind
		_draw_end = maxf(_draw_attack + 0.25, _variation.randf_range(0.55, 0.86) + 0.11 * (_depth - 0.8))
		_catch_at = _variation.randf_range(0.33, _draw_end - 0.19)
		_catch_db = _variation.randf_range(6.0, 15.0) if _variation.randf() < 0.21 + 0.33 * _wind else 0.0
		_breath_gap = _variation.randf_range(0.12, 0.48)
		_hold = smoothstep(0.90, 1.18, _depth) * smoothstep(0.26, 0.47, _breath_gap)
		_breath_gap += (0.94 + 0.76 * _wind) * _hold
	else:
		_return_take = _variation.randi_range(0, 1) if _return_take < 0 else (_return_take + _variation.randi_range(1, 3)) % 4
		_breath.stream = _ensure_stream(EXHALES[_return_take])
		_release = _variation.randf_range(0.19, 0.64) + 0.17 * (_depth - 0.8)
		_breath_gap = _variation.randf_range(0.38, 1.94) * _depth * (1.0 - _hold * 0.77)
	# Set the muffling of the seal in the silent gap. A hard draw opens
	# the regulator more and lets the higher hiss through.
	var flow := clampf((_depth - 0.68) * 0.95 + _wind * 0.54, 0.0, 1.0)
	_mask.cutoff_hz = lerpf(1600.0, 4250.0, flow) if _intake else lerpf(2200.0, 3900.0, flow)
	_mask.resonance = 0.14
	var rate := lerpf(0.95, 1.12, _wind) * _variation.randf_range(0.94, 1.06)
	_breath_rate = clampf(rate / pow(_depth, 0.78), 0.83, 1.32)
	_breath.pitch_scale = _breath_rate
	_breath.play()
	_intake = not _intake


## Compartments can contain many decks. Limit the diffuse return to
## the nearer transverse wall or a single bay, with a tighter lift shaft.
func set_compartment(bounds: AABB, pos: Vector3, climbing: bool, camera_right := Vector3.ZERO) -> void:
	var edge := (pos - bounds.position).min(bounds.end - pos)
	var clearance := minf(edge.x, edge.y)
	_bay = 0.0 if climbing else smoothstep(0.55, 6.0, clearance)
	# The cooling grilles line the back of the deck (-X in ship space).
	# Air from the shaft sounds diffuse, as does a distant bank of racks.
	_fan_bearing = 0.0 if climbing else camera_right.dot(Vector3.LEFT)
	# Project the two adjoining walls onto the camera's stereo axis.
	# The closer surface supplies the first, stronger reflection. Resolve
	# equal distances consistently down the centreline of a deck.
	var delta := pos - bounds.get_center()
	var walls := Vector2(-camera_right.x if delta.x < 0.0 else camera_right.x,
		-camera_right.y if delta.y < 0.0 else camera_right.y)
	_wall_pan = walls if edge.x <= edge.y else Vector2(walls.y, walls.x)
	# Retune the round trips only between contacts. Changing delay while
	# a tool is sounding would move the read head through a live tail.
	if _reflections != null and _tool_tail <= 0.0:
		var near := 0.44 if climbing else clampf(clearance, 0.42, 2.55)
		var far := 1.05 if climbing else clampf(maxf(edge.x, edge.y), near + 0.69, 4.15)
		_reflections.tap1_delay_ms = 2000.0 * near / 343.0
		_reflections.tap2_delay_ms = 2000.0 * far / 343.0


func _perspective(dt: float) -> void:
	# In a wide shot let the room dominate. If the room vents, bring
	# the suit microphone back up even while the lens pulls out.
	var wide := smoothstep(0.96, 2.78, _camera_span)
	if _inside or _reflections.tap1_level_db > -90.0 or _reflections.dry < 1.0:
		# At arm's length the dry contact dominates. Pulling out leaves
		# proportionally more of the reflections. A vented deck carries
		# only the transmitted vibration through the hull filter.
		var air := _pressure if _inside and not _detached else 0.0
		_reflections.dry = move_toward(_reflections.dry, 1.0 - 0.69 * wide * air, 3.2 * dt)
		_reflections.tap1_pan = move_toward(_reflections.tap1_pan, 0.85 * _wall_pan.x, 3.5 * dt)
		_reflections.tap2_pan = move_toward(_reflections.tap2_pan, 0.85 * _wall_pan.y, 3.5 * dt)
		var bounce := air * lerpf(0.65, 1.12, wide)
		_reflections.tap1_level_db = linear_to_db(maxf(0.00001, bounce * lerpf(0.38, 0.16, _bay)))
		_reflections.tap2_level_db = linear_to_db(maxf(0.00001, bounce * lerpf(0.22, 0.13, _bay)))
	var pan := 0.48 * _fan_bearing * (1.0 - wide) * _pressure if _inside else 0.0
	if not is_equal_approx(_fan_pan.pan, pan):
		_fan_pan.pan = move_toward(_fan_pan.pan, pan, 2.6 * dt)
	var suit_db := (2.4 - 10.7 * wide) * _pressure if _inside and not _detached else 0.0
	if _suit_db != suit_db:
		_suit_db = move_toward(_suit_db, suit_db, 38.0 * dt)
		AudioServer.set_bus_volume_db(_suit_bus, _suit_db)
	# Slew gains and bandwidth. Cutting a playing low-frequency voice at
	# once would click, especially during decompression.
	var hull_gain := 0.0 if _detached else (0.76 if _inside else 1.0)
	var space_gain := 0.032 * _pressure if _inside else 1.0
	var cutoff := 19000.0 if not _inside else lerpf(410.0, lerpf(4090.0, 1850.0, wide), _pressure * sqrt(_pressure))
	var room_size := _bay if _inside and not _detached else 0.0
	if _hull_gain == hull_gain and _space_gain == space_gain and _cutoff == cutoff and _room_size == room_size:
		return
	_hull_gain = move_toward(_hull_gain, hull_gain, dt * 9.0)
	_space_gain = move_toward(_space_gain, space_gain, dt * 6.0)
	_cutoff = move_toward(_cutoff, cutoff, dt * 145000.0)
	_hull_fader.volume_db = linear_to_db(maxf(_hull_gain, 0.00001))
	AudioServer.set_bus_volume_db(_space_bus, linear_to_db(maxf(_space_gain, 0.00001)))
	_filter.cutoff_hz = _cutoff
	# Only pressurised spaces return sound off the bulkheads. The sealed
	# regulator, pulse and UI feed the final mix directly and stay dry.
	_room_size = move_toward(_room_size, room_size, dt * 3.2)
	_room.room_size = lerpf(0.085, 0.36, _room_size)
	_room.predelay_msec = lerpf(3.5, 16.0, _room_size)
	_room.damping = lerpf(0.78, 0.52, _room_size)
	_room.spread = lerpf(0.47, 0.93, _room_size)
	_room.wet = (0.18 + 0.11 * _room_size) * _pressure if _inside and not _detached else 0.0


static func _bus(name: StringName, send: StringName) -> int:
	var index := AudioServer.get_bus_index(name)
	if index == -1:
		# An explicit positive index also preserves Master on Web.
		index = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, name)
		AudioServer.set_bus_send(index, send)
	return index


func _setup_buses() -> void:
	var mix := _bus(MIX_BUS, &"Master")
	if AudioServer.get_bus_effect_count(mix) == 0:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.5
		limiter.release = 0.14
		AudioServer.add_bus_effect(mix, limiter)
	# Dry inside the helmet, independent of cabin pressure and reverb.
	_suit_bus = _bus(SUIT_BUS, MIX_BUS)
	if AudioServer.get_bus_effect_count(_suit_bus) == 0:
		AudioServer.add_bus_effect(_suit_bus, AudioEffectLowPassFilter.new())
	_mask = AudioServer.get_bus_effect(_suit_bus, 0)
	# Keep the shoulder that moved slightly off centre. Separate paths
	# prevent a new movement from dragging the preceding fold across.
	for i in SLEEVES.size():
		var shoulder := _bus(SLEEVES[i], SUIT_BUS)
		if AudioServer.get_bus_effect_count(shoulder) == 0:
			var pan := AudioEffectPanner.new()
			pan.pan = -0.34 if i == 0 else 0.34
			AudioServer.add_bus_effect(shoulder, pan)
	_suit_db = AudioServer.get_bus_volume_db(_suit_bus)
	_hull_bus = _bus(HULL_BUS, MIX_BUS)
	var track := _bus(TRACK_BUS, HULL_BUS)
	var stern := _bus(STERN_BUS, TRACK_BUS)
	var mount := _bus(MOUNT_BUS, TRACK_BUS)
	if AudioServer.get_bus_effect_count(track) == 0:
		AudioServer.add_bus_effect(track, AudioEffectLowPassFilter.new())
	if AudioServer.get_bus_effect_count(stern) == 0:
		AudioServer.add_bus_effect(stern, AudioEffectPanner.new())
	if AudioServer.get_bus_effect_count(stern) < 2:
		AudioServer.add_bus_effect(stern, AudioEffectLowPassFilter.new())
	if AudioServer.get_bus_effect_count(mount) == 0:
		AudioServer.add_bus_effect(mount, AudioEffectPanner.new())
	_track_filter = AudioServer.get_bus_effect(track, 0)
	_stern_pan = AudioServer.get_bus_effect(stern, 0)
	_stern_filter = AudioServer.get_bus_effect(stern, 1)
	_mount_pan = AudioServer.get_bus_effect(mount, 0)
	var fan := _bus(FAN_BUS, HULL_BUS)
	if AudioServer.get_bus_effect_count(fan) == 0:
		AudioServer.add_bus_effect(fan, AudioEffectPanner.new())
	_fan_pan = AudioServer.get_bus_effect(fan, 0)
	var tools := _bus(TOOL_BUS, HULL_BUS)
	if AudioServer.get_bus_effect_count(tools) == 0:
		# Starting paths before the camera supplies compartment geometry.
		var early := AudioEffectDelay.new()
		early.tap1_delay_ms = 5.3
		early.tap2_delay_ms = 16.4
		AudioServer.add_bus_effect(tools, early)
	_reflections = AudioServer.get_bus_effect(tools, 0)
	_space_bus = _bus(SPACE_BUS, HULL_BUS)
	if AudioServer.get_bus_effect_count(_hull_bus) == 0:
		AudioServer.add_bus_effect(_hull_bus, AudioEffectLowPassFilter.new())
	_filter = AudioServer.get_bus_effect(_hull_bus, 0)
	if AudioServer.get_bus_effect_count(_hull_bus) < 2:
		_room = AudioEffectReverb.new()
		_room.dry = 1.0
		AudioServer.add_bus_effect(_hull_bus, _room)
	else:
		_room = AudioServer.get_bus_effect(_hull_bus, 1)
	# Bus volume changes step at block boundaries. Fade the filtered
	# signal and its room return together over the next mixer block so
	# detaching from a vibrating hull doesn't leave a tick in the suit.
	if AudioServer.get_bus_effect_count(_hull_bus) < 3:
		AudioServer.add_bus_effect(_hull_bus, AudioEffectAmplify.new())
	_hull_fader = AudioServer.get_bus_effect(_hull_bus, 2)
	_channels.clear()
	_panners.clear()
	_distance_filters.clear()
	for i in POOL_SIZE:
		var channel := StringName("SfxBearing%d" % i)
		var index := _bus(channel, SPACE_BUS)
		if AudioServer.get_bus_effect_count(index) == 0:
			AudioServer.add_bus_effect(index, AudioEffectLowPassFilter.new())
			AudioServer.add_bus_effect(index, AudioEffectPanner.new())
		_channels.append(channel)
		_distance_filters.append(AudioServer.get_bus_effect(index, 0))
		_panners.append(AudioServer.get_bus_effect(index, 1))
	# A new battle can reuse the buses left by a previous overboard view.
	_perspective(1.0)


static func has_kind(kind: String) -> bool:
	return KIND_DB.has(kind) or LOOP_DB.has(kind)


# Only generated, deterministic waves belong in the Web export bank.
# The two existing recordings are already in the pack.
static func web_bank_cue(kind: String) -> bool:
	return kind != "pdc_loop" and kind != "flow_loop" and kind not in RNG_CUES


# A missing or incomplete bank falls through to the usual generator for
# each absent cue. Keep this entirely off the playback path.
static func _web_streams(path := WEB_BANK) -> Dictionary:
	var waves := {}
	if not ResourceLoader.exists(path):
		return waves
	var bank := ResourceLoader.load(path)
	if bank == null:
		return waves
	var clips: Variant = bank.get_meta(&"sounds", {})
	if clips is Dictionary:
		for kind: String in ALL_KINDS:
			if not web_bank_cue(kind):
				continue
			var clip := clips.get(kind) as AudioStreamWAV
			if clip == null or clip.format != AudioStreamWAV.FORMAT_16_BITS or clip.mix_rate != RATE:
				continue
			var stereo := kind in BURSTS or kind in PUNCHES or kind in DISCHARGES or kind == "explosion_large"
			var loop := AudioStreamWAV.LOOP_FORWARD if kind in LOOP_NAMES else AudioStreamWAV.LOOP_DISABLED
			if clip.stereo == stereo and clip.loop_mode == loop and clip.get_length() > 0.0:
				waves[kind] = clip
	return waves


static func _ensure_ui_streams() -> void:
	for k in UI_KINDS:
		if not _streams.has(k):
			_ensure_stream(k)


static func _ensure_stream(kind: String) -> AudioStreamWAV:
	if _streams.has(kind):
		return _streams[kind]
	var t0 := Time.get_ticks_usec()
	var st: AudioStreamWAV = null
	match kind:
		"lining_loop": st = _to_stream(_gen_lining(), true)
		"draw_soft", "draw_caught":
			st = _to_stream(_gen_short_breath(SHORT_BREATHS.find(kind)))
		"release_long", "release_open", "release_soft", "release_caught":
			st = _to_stream(_gen_exhale(EXHALES.find(kind)))
		"joint_tear": st = _to_stream(_gen_tear())
		"chunk_tear": st = _to_stream(_gen_chunk_tear())
		"cabin_loop": st = _to_stream(_gen_cabin(), true)
		"boot", "boot_b", "boot_c": st = _to_stream(_gen_boot(2 * LEFT_STEPS.find(kind)))
		"boot_r", "boot_r_b", "boot_r_c": st = _to_stream(_gen_boot(2 * RIGHT_STEPS.find(kind) + 1))
		"tester_clip": st = _to_stream(_gen_clip())
		"tester_seat", "tester_seat_b", "tester_seat_c": st = _to_stream(_gen_stop(STOPS.find(kind)))
		"tester_draw", "tester_draw_b", "tester_draw_c": st = _to_stream(_pull(PULLS.find(kind)))
		"tester_short", "tester_short_b", "tester_short_c": st = _to_stream(_pull(HALF_PULLS.find(kind), true))
		"sleeve", "sleeve_b", "sleeve_c": st = _to_stream(_gen_sleeve(FOLDS.find(kind)))
		"glove_rub", "glove_rub_b", "glove_rub_c": st = _to_stream(_gen_glove(GLOVES.find(kind)))
		"brace_ratchet", "jack_long_2", "jack_long_3", "jack_long_4":
			st = _to_stream(_gen_jack(false, JACK_LONG.find(kind)))
		"brace_ratchet_b", "jack_short_2", "jack_short_3", "jack_short_4":
			st = _to_stream(_gen_jack(true, JACK_SHORT.find(kind)))
		"seal_roller", "seal_roller_b", "seal_roller_c": st = _to_stream(_gen_roller(ROLLS.find(kind)))
		"slate_click", "slate_click_b", "slate_click_c": st = _to_stream(_gen_key(KEYS.find(kind)))
		"cuff_press", "cuff_press_b", "cuff_press_c": st = _to_stream(_gen_cuff(CUFFS.find(kind)))
		"frame_shock": st = _to_stream(_gen_shock())
		"pdc_single": st = _to_stream(_gen_pdc_single())
		"pdc_loop":
			if ResourceLoader.exists(MECHANICAL_LOOP):
				st = load(MECHANICAL_LOOP) as AudioStreamWAV
			if st == null:
				st = _gen_pdc_loop()
		"mount_settle": st = _to_stream(_gen_settle())
		"railgun", "railgun_b", "railgun_c", "railgun_d": st = _gen_railgun(DISCHARGES.find(kind))
		"torpedo_launch", "torpedo_launch_b", "torpedo_launch_c": st = _to_stream(_gen_torpedo(LAUNCHES.find(kind)))
		"explosion_small", "explosion_sharp", "explosion_heavy", "explosion_vent":
			var take := BURSTS.find(kind)
			st = _explosion_stream(_gen_explosion_small(take), take, false)
		"explosion_large": st = _explosion_stream(_gen_explosion_large(), 4, true)
		"hull_hit", "hull_hit_skin", "hull_hit_brace": st = _to_stream(_gen_hull_hit(HITS.find(kind)))
		"hit_confirm": st = _to_stream(_gen_hit_confirm())
		"ui_click": st = _to_stream(_gen_ui_click())
		"ui_toggle": st = _to_stream(_gen_ui_toggle())
		"ui_lock": st = _to_stream(_gen_ui_lock())
		"ui_warn": st = _to_stream(_gen_ui_warn())
		"alarm_loop": st = _to_stream(_gen_alarm(), true)
		"drive_loop": st = _to_stream(_gen_drive(), true)
		"mount_loop": st = _to_stream(_gen_mount(), true)
		"flow_loop": st = preload("res://assets/hull/flow.wav")
		"rcs_burst": st = _to_stream(_gen_rcs_burst())
		"rcs_loop": st = _to_stream(_gen_rcs_loop(), true)
		"rail_charge_loop": st = _to_stream(_gen_rail_charge_loop(), true)
		"hull_groan": st = _to_stream(_gen_hull_groan())
		"vent_loop": st = _to_stream(_gen_vent_loop(), true)
		"torp_ping": st = _to_stream(_gen_torp_ping())
		"heartbeat_loop": st = _to_stream(_gen_heartbeat_loop(), true)
		"rail_pen", "rail_pen_skin", "rail_pen_plate", "rail_pen_seam":
			var take := PUNCHES.find(kind)
			st = _impact_stream(_gen_rail_pen(take), take, true)
		"rail_ricochet": st = _to_stream(_gen_rail_ricochet())
		"pdc_hull_hit": st = _to_stream(_gen_pdc_hull_hit())
	if st != null:
		_streams[kind] = st
		synth_msec += int((Time.get_ticks_usec() - t0) / 1000)
	return st


## Synthesizes remaining SFX incrementally within `budget_usec` per call.
## Returns true once every sound in ALL_KINDS is cached.
static func warm_step(budget_usec := 4000) -> bool:
	var t0 := Time.get_ticks_usec()
	while _warm_idx < ALL_KINDS.size():
		var k: String = ALL_KINDS[_warm_idx]
		_warm_idx += 1
		if not _streams.has(k):
			_ensure_stream(k)
			if Time.get_ticks_usec() - t0 >= budget_usec:
				return _warm_idx >= ALL_KINDS.size()
	return true


static func _ensure_streams() -> void:
	for k in ALL_KINDS:
		if not _streams.has(k):
			_ensure_stream(k)
	_warm_idx = ALL_KINDS.size()


## Raw float buffers (for tests / inspection).
static func stream(kind: String) -> AudioStreamWAV:
	_ensure_streams()
	return _streams.get(kind)


static func kinds() -> Array:
	_ensure_streams()
	return _streams.keys()


static func _buf(sec: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * RATE))
	b.fill(0.0)
	return b


static func _lp_coef(fc: float) -> float:
	return 1.0 - exp(-TAU * fc / RATE)


## Normalizes, fades edges (one-shots), and packs to 16-bit PCM.
static func _to_stream(buf: PackedFloat32Array, loop := false, right := PackedFloat32Array()) -> AudioStreamWAV:
	var n := buf.size()
	var channels := [buf] if right.is_empty() else [buf, right]
	var peak := 0.0001
	for side: PackedFloat32Array in channels:
		if not loop:
			var fin := mini(22, n)          # 1 ms fade-in
			for i in fin:
				side[i] *= float(i) / fin
			var fout := mini(int(RATE * 0.01), n)  # 10 ms fade-out
			for i in fout:
				side[n - 1 - i] *= float(i) / fout
		for v in side:
			peak = maxf(peak, absf(v))
	var k := PEAK / peak
	var bytes := PackedByteArray()
	var stride := channels.size() * 2
	bytes.resize(n * stride)
	for c in channels.size():
		var samples: PackedFloat32Array = channels[c]
		for i in n:
			bytes.encode_s16(i * stride + c * 2, int(clampf(samples[i] * k, -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = channels.size() == 2
	s.data = bytes
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = n
	return s


## One-pole low-pass run twice so the filter state wraps (seamless loops).
static func _lowpass_wrap(buf: PackedFloat32Array, fc: float) -> void:
	var a := _lp_coef(fc)
	var y := 0.0
	for v in buf:
		y += a * (v - y)
	for i in buf.size():
		y += a * (buf[i] - y)
		buf[i] = y


# --- Generators ----------------------------------------------------------------

## A single PDC round: low thud, a puff of noise and a metallic tick.
## Accumulates into `buf` at `start` (wrapping if `wrap`).
static func _add_pdc_shot(buf: PackedFloat32Array, start: int, amp: float, wrap: bool) -> void:
	var n := int(0.085 * RATE)
	var size := buf.size()
	var ph := 0.0
	var nlp := 0.0
	var a_n := _lp_coef(900.0)
	for k in n:
		var t := float(k) / RATE
		var f := 60.0 + 110.0 * exp(-t * 25.0)
		ph += TAU * f / RATE
		nlp += a_n * (randf_range(-1.0, 1.0) - nlp)
		var v := sin(ph) * exp(-t * 45.0) * 0.9
		v += nlp * exp(-t * 70.0) * 1.4
		v += sin(TAU * 2400.0 * t) * exp(-t * 220.0) * 0.3 + sin(TAU * 3700.0 * t) * exp(-t * 320.0) * 0.15
		var idx := start + k
		if idx >= size:
			if not wrap:
				break
			idx -= size
		buf[idx] += v * amp


static func _gen_pdc_single() -> PackedFloat32Array:
	var b := _buf(0.1)
	_add_pdc_shot(b, 0, 1.0, false)
	return b


static func _gen_pdc_loop() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 63479
	var left := _buf(6.40)
	var right := _buf(6.40)
	var count := left.size()
	var metal := [CONTACTS[0].data, CONTACTS[1].data, CONTACTS[2].data]
	var latch := preload("res://assets/hull/ratchet_a.wav").data
	var travel := preload("res://assets/hull/roller.wav").data
	var motion := preload("res://assets/hull/flow.wav").data
	# Reserve the end of the recording for the residual frame motion.
	var finish := float(count) / RATE - 0.28
	var time := 0.009
	var material := 2
	while time < finish:
		# Some runs pick up the load at once. Others build pressure
		# over several contacts before the frame releases it.
		var force := rng.randf_range(0.70, 1.19)
		var cadence := rng.randf_range(0.032, 0.063)
		material = (material + rng.randi_range(1, 2)) % 3
		var engage := rng.randf() < 0.61
		var pitch := rng.randf_range(0.92, 1.76)
		var strokes := rng.randi_range(4, 10)
		var slip := rng.randf_range(0.019, 0.043)
		_fragment(left, travel, time, rng.randf_range(0.24, 0.61), 0.15, 0.86, 0.51 * force)
		_fragment(left, STRAIN.data, time + 0.021, rng.randf_range(0.075, 0.57), 0.22, 1.38, 0.16 * force)
		for i in strokes:
			if time >= finish:
				break
			var first := i == 0
			var last := i == strokes - 1
			var level := force * (1.02 if first else rng.randf_range(0.48, 0.94))
			if i % 3 == 2 and engage:
				level *= 0.58
			if not engage:
				level *= lerpf(0.44, 1.1, float(i) / strokes)
			var start := rng.randf_range(0.008, 0.026) if first else rng.randf_range(0.013, 0.22)
			_fragment(left, metal[material], time, start, 0.074, pitch * rng.randf_range(0.91, 1.09), level)
			if i % 4 == 2:
				_fragment(left, metal[0], time + slip * 0.32, start * 0.64, 0.061, pitch + 0.48, 0.46 * force)
			var skip := rng.randf_range(0.04, 0.26)
			if first or i % 3 == 1:
				_fragment(right, metal[1], time + slip * 0.31, skip * 0.39, 0.046, 1.73, 0.73 * level)
			if i % 2 == 0 or not engage:
				_fragment(right, latch, time + slip, skip, 0.041, 1.06, 0.85 * level)
			if last:
				_fragment(right, metal[(material + 1) % 3], time + slip + 0.014, start, 0.132, 0.76 + 0.21 * material, 0.32 * force)
			time += cadence * rng.randf_range(0.90, 1.10) * (1.08 - 0.21 * i / strokes)
		time += rng.randf_range(0.064, 0.187)
	# The mounting frame rings near 70 Hz. The stiffer plate takes
	# the edge of the contact and decays more quickly near 420 Hz.
	var low := 0.0
	var speed := 0.0
	var flex := 0.0
	var plate := 0.0
	var velocity := 0.0
	var a := 0.0
	var b := 0.0
	var impacts := left.duplicate()
	var fade := int(0.075 * RATE)
	for i in count:
		var v := impacts[i]
		low += 0.114 * (v - low)
		plate += 0.12 * velocity
		velocity += 0.12 * (v - low - plate - 0.23 * velocity)
		flex += 0.02 * speed
		speed += 0.02 * (low - flex - 0.14 * speed)
		var air := float(motion.decode_s16((i + 19345) * 2))
		if i < fade:
			var tail := motion.decode_s16((i + count + 19345) * 2)
			air = lerpf(tail, air, smoothstep(0.0, fade, i))
		var frame := v - 0.58 * low + 0.52 * flex + 0.19 * plate + air * (0.051 / 32768.0)
		var catch := right[i]
		a += 0.69 * (frame + 1.27 * catch + 0.33 * impacts[(i + count - 286) % count] - a)
		b += 0.69 * (frame + 0.80 * catch + 0.33 * impacts[(i + count - 423) % count] - b)
		left[i] = tanh(1.14 * a)
		right[i] = tanh(1.14 * b)
	return _to_stream(left, true, right)


## Release through the frame with no new attack on the surface.
static func _gen_settle() -> PackedFloat32Array:
	var b := _buf(0.58)
	_fragment(b, STRAIN.data, 0.0, 0.24, 0.58, 0.73, 0.66)
	_fragment(b, CONTACTS[2].data, 0.0, 0.095, 0.46, 0.92, 0.94)
	_fragment(b, CONTACTS[0].data, 0.062, 0.19, 0.27, 1.31, 0.52)
	var low := 0.0
	for i in b.size():
		low += 0.18 * (b[i] - low)
		b[i] = low * smoothstep(0.0, 0.025, float(i) / RATE)
	return b


## Drive a damped frame mode from the actual contact. The short path
## carries the crack, while flex in the mount lags the initial strike.
## Reduce the common boxy low mids before layering stereo reflections.
static func _frame_response(b: PackedFloat32Array, hz: float, coupling: float) -> void:
	var low := 0.0
	var mid := 0.0
	var velocity := 0.0
	var flex := 0.0
	var step := TAU * hz / RATE
	for i in mini(b.size(), int(0.74 * RATE)):
		var dry := b[i]
		low += 0.027 * (dry - low)
		mid += 0.15 * (dry - mid)
		flex += step * velocity
		velocity += step * (low - flex - 0.17 * velocity)
		var fade := 1.0 - smoothstep(0.44, 0.74, float(i) / RATE)
		b[i] = dry + (coupling * flex - 0.66 * (mid - low)) * fade


## Keep the leading edge in the centre. The loaded structure responds
## later and spreads across the hull. Each take has its own time to peak,
## material and decay, so a volley need not sound like a row of echoes.
static func _gen_railgun(take: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 10391 + 137 * take
	var size: float = [1.0, 0.82, 1.21, 0.92][take]
	var left := _buf(1.25 * size)
	var edge: float = [0.93, 0.97, 0.08, 0.35][take]
	var bite: float = [256.0, 164.0, 280.0, 114.0][take]
	var release: float = [59.0, 145.0, 31.0, 26.0][take]
	var lag: float = [0.002, 0.023, 0.037, 0.010][take]
	var weight: float = [0.94, 0.61, 1.16, 0.75][take]
	var rise: float = [325.0, 151.0, 32.0, 142.0][take]
	var decay: float = [14.5, 11.1, 5.3, 8.2][take]
	var roll: float = [0.8, 0.54, 0.92, 0.63][take]
	var mode: float = [61.0, 79.0, 37.0, 52.0][take]
	var low := 0.0
	var mid := 0.0
	var high := 0.0
	var phase := 0.0
	var frame := 0.0
	for i in left.size():
		var t := float(i) / RATE
		var age := maxf(0.0, t - lag)
		var w := rng.randf_range(-1.0, 1.0)
		low += 0.037 * (w - low)
		mid += 0.162 * (w - mid)
		high += 0.55 * (w - high)
		frame += 0.056 * (low - frame)
		phase += TAU * (mode + 16.0 * exp(-age * 44.0)) / RATE
		var movement := (1.0 - exp(-age * rise)) * exp(-age * decay)
		var modes := 0.28 * sin(phase) + 0.12 * sin(phase * 1.672)
		var snap := (w - high) * exp(-t * bite) + (high - mid) * exp(-t * release)
		var body := roll * (4.1 * frame + 1.57 * low + 0.82 * (mid - low) * exp(-age * 9.0))
		left[i] = (modes + body) * movement * weight + edge * snap
	# A tight kick, a short double crack, a slower rolling load and a
	# deep return after release. Keep even the secondary return dry.
	var drag := preload("res://assets/hull/roller.wav").data
	var teeth := preload("res://assets/hull/ratchet_a.wav").data
	match take:
		0:
			_fragment(left, CONTACTS[0].data, 0.0, 0.018, 0.054, 2.1, 0.58)
			_fragment(left, teeth, 0.008, 0.060, 0.15, 0.59, 0.82)
			_fragment(left, drag, 0.047, 0.315, 0.22, 1.32, 0.65)
			_tap(left, 0.014, 458.0, 44.0, 0.16)
		1:
			_fragment(left, CONTACTS[1].data, 0.0, 0.05, 0.062, 1.64, 0.84)
			_fragment(left, CONTACTS[0].data, 0.095, 0.019, 0.082, 1.69, 0.86)
			_fragment(left, teeth, 0.103, 0.213, 0.18, 0.42, 0.70)
			_tap(left, 0.094, 1067.0, 85.0, 0.28)
		2:
			_fragment(left, STRAIN.data, 0.0, 0.136, 0.49, 0.73, 0.43)
			_fragment(left, drag, 0.036, 0.227, 0.59, 0.66, 0.85)
		3:
			_fragment(left, CONTACTS[2].data, 0.0, 0.104, 0.22, 1.92, 0.46)
			_fragment(left, drag, 0.038, 0.32, 0.42, 0.91, 0.83)
			_fragment(left, CONTACTS[2].data, 0.148, 0.023, 0.19, 1.45, 0.33)
	_frame_response(left, [45.0, 104.0, 56.0, 38.0][take], [0.26, 0.10, 0.36, 0.34][take])
	var right := left.duplicate()
	var wash: float = [0.14, 0.11, 0.36, 0.16][take]
	var stress: float = [0.19, 0.12, 0.32, 0.23][take]
	for channel: PackedFloat32Array in [left, right]:
		var travel := rng.randf_range(0.016, 0.049) * size + lag
		var steel: PackedByteArray = CONTACTS[(take + 1) % CONTACTS.size()].data
		_fragment(channel, steel, travel, rng.randf_range(0.056, 0.176),
			0.16 * size, rng.randf_range(0.84, 1.39) / size, 0.21)
		# The housing carries a diffuse return, without a second sharp
		# attack. Leave a little movement behind the dry leading edge.
		_fragment(channel, preload("res://assets/hull/flow.wav").data, travel + 0.018,
			rng.randf_range(0.35, 5.45), 0.45 * size, rng.randf_range(1.14, 2.04), wash)
		var settle: float = [0.31, 0.52, 0.89, 0.42][take]
		_fragment(channel, STRAIN.data, travel + rng.randf_range(0.068, 0.153),
			rng.randf_range(0.14, 0.36), settle, rng.randf_range(0.55, 0.96), stress)
		# A rigid mount snaps home quickly. On the heavier frames several
		# joints take up the load in succession, with a longer last slip.
		var contacts: int = [3, 2, 6, 4][take]
		var slip := travel + lag
		for j in contacts:
			slip += rng.randf_range(0.013, 0.044) * size * (1.0 + 0.43 * j)
			var gain := (0.49 - 0.30 * j / contacts) * rng.randf_range(0.61, 1.0)
			_fragment(channel, CONTACTS[(take + j) % 3].data, slip, rng.randf_range(0.008, 0.117),
				0.042 + 0.014 * j, rng.randf_range(1.24, 2.1) / size, gain)
	return _to_stream(left, false, right)


static func _gen_torpedo(take: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 27907 - 21 * take
	var release: float = [0.047, 0.106, 0.012][take]
	var length: float = [0.52, 0.34, 0.85][take]
	var brightness: float = [0.12, 0.057, 0.08][take]
	var mass: float = [0.7, 1.1, 0.38][take]
	var delay: float = [0.0, 0.016, 0.072][take]
	var decay: float = [22.0, 13.0, 18.0][take]
	var b := _buf(1.1)
	var low := 0.0
	var mid := 0.0
	var high := 0.0
	var phase := 0.0
	var flow := 0.0
	var flutter := 0.0
	var resonance := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		low += 0.036 * (w - low)
		mid += 0.21 * (w - mid)
		high += brightness * (mid - high)
		resonance += 0.043 * (low - resonance)
		var onset := maxf(t - delay, 0.0)
		phase += TAU * (49.0 + 8.0 * take + 28.0 * exp(-onset * 24.0)) / RATE
		var thunk := (sin(phase) * 0.53 + low * 2.1) * mass * (1.0 - exp(-onset * 370.0)) * exp(-onset * decay)
		var u := maxf(t - release, 0.0) / length
		if i % 128 == 0:
			flutter = rng.randf_range(0.53, 1.31)
		flow += 0.008 * (flutter - flow)
		var gas := low * 0.52 + high * 1.34 + resonance * 1.5
		b[i] = thunk + gas * flow * (1.0 - exp(-u * 14.0)) * exp(-u * 2.98)
	# The initial latch is dry and distinct from a full-volume hit.
	# Let the pressure tail emerge from underneath it at its own pace.
	_contact(b, CONTACTS[(take + 1) % CONTACTS.size()], 0.37 if take == 1 else 0.09)
	if take == 0:
		_contact(b, preload("res://assets/hull/slate.wav"), 0.32)
	elif take == 2:
		_contact(b, preload("res://assets/hull/ratchet_b.wav"), 0.04)
	# Soften the return first. This leaves a short bright leading
	# edge even when several pressure tails overlap.
	var soft := 0.0
	for i in b.size():
		soft += 0.21 * (b[i] - soft)
		b[i] = lerpf(soft, b[i], 0.16 + 0.61 * maxf(0.0, 1.0 - float(i) / (RATE * 0.055)))
	return b


## Keep the pressure front centred and scatter the later metal contacts.
## Each side hears a different run of fasteners, followed by the heavier
## section flexing. No phase inversion or additional voices on a busy deck.
static func _impact_stream(body: PackedFloat32Array, take: int, puncture := false) -> AudioStreamWAV:
	if puncture:
		_frame_response(body, [67.0, 99.0, 48.0, 59.0][take], [0.21, 0.09, 0.39, 0.28][take])
	var right := body.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 15128 + take * 73 + int(puncture)
	var scale := float(body.size()) / (RATE * 1.45)
	var taps: int = [3, 8, 5, 2][take] if puncture else [2, 5, 2, 1, 12][take]
	var spread: float = [0.29, 0.37, 0.82, 0.54][take] if puncture else [0.57, 0.23, 0.81, 0.36, 0.42][take]
	var level: float = [0.74, 0.58, 1.04, 0.82][take] if puncture else [0.52, 0.48, 0.83, 0.55, 0.65][take]
	for side: PackedFloat32Array in [body, right]:
		var travel := rng.randf_range(0.014, 0.049) * scale
		var speed := rng.randf_range(0.47, 0.82) / sqrt(scale)
		if not puncture:
			# For a burst the brief rush of escaping gas outlasts the crack.
			# Use different stretches of recorded flow on the two sides.
			_fragment(side, preload("res://assets/hull/flow.wav").data,
				travel * 1.8, rng.randf_range(0.1, 6.0), 0.87 * scale,
				rng.randf_range(1.61, 2.32) / sqrt(scale), 0.96 * level)
		_fragment(side, CONTACTS[(take + 1) % 3].data, travel, rng.randf_range(0.003, 0.048),
			(0.24 if puncture else 0.31) * scale, speed, 0.68 * level)
		_fragment(side, STRAIN.data, rng.randf_range(0.11, 0.23) * scale,
			rng.randf_range(0.089, 0.49), 0.93 * scale, 0.66 * speed, level * 0.36)
		for j in taps:
			# Separation increases as the fragments spread. Bright small
			# strikes drop out first through the existing distance filter.
			var u := (j + rng.randf_range(0.25, 0.95)) / taps
			var at := travel + (0.032 + spread * u * u) * scale
			var hit := rng.randf_range(0.28, 0.82) * (1.0 - 0.72 * u)
			var pcm: PackedByteArray = CONTACTS[rng.randi_range(0, 2)].data
			var rate := rng.randf_range(1.1, 2.15) / sqrt(scale)
			_fragment(side, pcm, at, rng.randf_range(0.0, 0.16), 0.082 * scale, rate, hit * level)
			_tap(side, at, rng.randf_range(472.0, 1200.0) * rate, rng.randf_range(18.0, 59.0), 0.17 * hit)
	return _to_stream(body, false, right)


## Vacuum-muffled stereo expansion for space detonations. Keeps the initial
## pressure front dead-centre (first 10 ms pure mono), then lets deeply
## low-passed plasma turbulence and slowed-down rumble bloom outward cleanly
## without metallic clanks or harsh high-frequency grit.
static func _explosion_stream(body: PackedFloat32Array, take: int, large: bool) -> AudioStreamWAV:
	var n := body.size()
	var left := body.duplicate()
	var right := body.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 31847 + take * 193 + (401 if large else 0)
	var flow := preload("res://assets/hull/flow.wav").data
	var flow_samples := flow.size() >> 1
	var inv_r := 1.0 / RATE
	var dur := float(n) * inv_r
	var width_gain: float = 0.42 if large else [0.28, 0.24, 0.34, 0.38][take]
	var tail_decay: float = 0.88 if large else [3.3, 4.8, 2.5, 2.7][take]
	var lp_hi: float = 460.0 if large else [520.0, 620.0, 340.0, 540.0][take]
	var lp_lo: float = 82.0 if large else [95.0, 115.0, 74.0, 105.0][take]
	var mono_samples := int(0.010 * RATE)  # >= 6 ms pure centered front
	for c in 2:
		var side: PackedFloat32Array = left if c == 0 else right
		var f_pos := rng.randf_range(0.4, 5.8) * RATE
		var f_speed := rng.randf_range(0.36, 0.52) if large else rng.randf_range(0.42, 0.66)
		var f_lp1 := 0.0
		var f_lp2 := 0.0
		var n_lp1 := 0.0
		var n_lp2 := 0.0
		var mod_lp := 0.0
		var dc := 0.0
		var a := _lp_coef(lp_hi)
		var a_mod := _lp_coef(4.8 if large else 7.5)
		var a_dc := _lp_coef(22.0)
		var sec_at := rng.randf_range(0.18, 0.34) if large else -1.0
		var sec_at2 := rng.randf_range(0.56, 0.92) if large else -1.0
		for i in range(mono_samples, n):
			var t := float(i) * inv_r
			var u := t / dur
			if (i & 15) == 0:
				a = _lp_coef(lp_lo + (lp_hi - lp_lo) * exp(-t * (1.45 if large else 4.2)))
			var w := rng.randf_range(-1.0, 1.0)
			mod_lp += a_mod * (rng.randf_range(-1.0, 1.0) - mod_lp)
			n_lp1 += a * (w - n_lp1)
			n_lp2 += a * (n_lp1 - n_lp2)
			# Slowed-down turbine/vent recording adds organic cinematic plasma rumble.
			var fi := int(f_pos) % (flow_samples - 1)
			var fv := lerpf(flow.decode_s16(fi * 2), flow.decode_s16((fi + 1) * 2), f_pos - floorf(f_pos)) / 32768.0
			f_pos += f_speed
			f_lp1 += a * (fv - f_lp1)
			f_lp2 += a * (f_lp1 - f_lp2)
			var bloom := smoothstep(0.010, 0.085 if large else 0.050, t)
			var env := bloom * exp(-t * tail_decay) * (1.0 - smoothstep(0.75, 1.0, u))
			var swirl := 1.0 + clampf(mod_lp * 2.4, -0.38, 0.38)
			var expand := (n_lp2 * 2.5 + f_lp2 * (1.35 if large else 0.95)) * swirl * env * width_gain
			if large:
				# Deeply muffled secondary internal plasma swells on large ship breakups.
				var s1 := maxf(0.0, t - sec_at)
				var s2 := maxf(0.0, t - sec_at2)
				var e1 := (1.0 - exp(-s1 * 24.0)) * exp(-s1 * 2.3) if s1 > 0.0 else 0.0
				var e2 := (1.0 - exp(-s2 * 16.0)) * exp(-s2 * 1.7) if s2 > 0.0 else 0.0
				expand += (n_lp2 * 2.1 + f_lp2 * 0.9) * (e1 * 0.34 + e2 * 0.24)
			var v := tanh((side[i] + expand) * (1.28 if large else 1.22))
			dc += a_dc * (v - dc)
			side[i] = v - dc
	# Match the DC-blocked saturation on the mono front so there is no step at 10 ms.
	var dc0 := 0.0
	var a_dc0 := _lp_coef(22.0)
	for i in mono_samples:
		var v := tanh(left[i] * (1.28 if large else 1.22))
		dc0 += a_dc0 * (v - dc0)
		left[i] = v - dc0
		right[i] = left[i]
	return _to_stream(left, false, right)


## Muffled vacuum-space detonations in the style of The Expanse:
## organic concussive plasma bloom over a restrained sub-pressure foundation,
## with zero tinny metal clanks, kick-drum sine tones, or harsh static fizz.
static func _gen_explosion_small(take: int) -> PackedFloat32Array:
	# 0: balanced warhead bwoomf, 1: tight plasma flash-pop,
	# 2: deep heavy hull-muffled blast, 3: muffled rupture & vapor rush.
	var dur: float = [1.05, 0.72, 1.38, 1.15][take]
	var sub_hi: float = [72.0, 88.0, 56.0, 62.0][take]
	var sub_lo: float = [32.0, 40.0, 26.0, 30.0][take]
	var sub_drop: float = [22.0, 32.0, 14.0, 18.0][take]
	var sub_decay: float = [11.5, 16.0, 7.5, 9.5][take]
	var sub_gain: float = [0.22, 0.20, 0.26, 0.18][take]
	var fc_hi: float = [760.0, 1500.0, 330.0, 580.0][take]
	var fc_lo: float = [92.0, 118.0, 72.0, 112.0][take]
	var fc_drop: float = [9.5, 16.5, 6.2, 5.2][take]
	var rise: float = [210.0, 440.0, 78.0, 62.0][take]
	var fall: float = [4.0, 6.2, 2.7, 2.9][take]
	var flash_gain: float = [0.22, 0.56, 0.0, 0.08][take]
	var flash_decay: float = [58.0, 52.0, 90.0, 46.0][take]
	var rng := RandomNumberGenerator.new()
	rng.seed = 49142 + 787 * take
	var b := _buf(dur)
	var n := b.size()
	var inv_r := 1.0 / RATE
	var y1 := 0.0
	var y2 := 0.0
	var sub1 := 0.0
	var sub2 := 0.0
	var fl_hi := 0.0
	var fl_lo := 0.0
	var turb := 0.0
	var ph := 0.0
	var a := _lp_coef(fc_hi)
	var a_sub := _lp_coef(105.0 if take == 2 else 125.0)
	var a_fl_hi := _lp_coef(2500.0 if take == 1 else 1850.0)
	var a_fl_lo := _lp_coef(540.0)
	var a_turb := _lp_coef(13.0)
	var a_dc := _lp_coef(22.0)
	var dc := 0.0
	for i in n:
		var t := float(i) * inv_r
		var u := t / dur
		if (i & 15) == 0:
			a = _lp_coef(fc_lo + (fc_hi - fc_lo) * exp(-t * fc_drop))
		var w := rng.randf_range(-1.0, 1.0)
		turb += a_turb * (rng.randf_range(-1.0, 1.0) - turb)
		# 2-pole swept lowpass gives warm, full concussive body without harsh grit.
		y1 += a * (w - y1)
		y2 += a * (y1 - y2)
		# Independent deep sub-rumble noise gives organic weight instead of a pure sine kick.
		sub1 += a_sub * (w - sub1)
		sub2 += a_sub * (sub1 - sub2)
		# Band-limited warm ignition puff on the attack (never raw white noise).
		fl_hi += a_fl_hi * (w - fl_hi)
		fl_lo += a_fl_lo * (fl_hi - fl_lo)
		var f_sub := sub_lo + (sub_hi - sub_lo) * exp(-t * sub_drop)
		ph += TAU * f_sub * (1.0 + 0.18 * turb) * inv_r
		var att := 1.0 - exp(-t * rise)
		var fade := 1.0 - smoothstep(0.74, 1.0, u)
		var body_env := att * exp(-t * fall) * fade
		var punch_env := (1.0 - exp(-t * (rise * 0.85))) * exp(-t * sub_decay) * fade
		var sub_bed := sub2 * 5.2 * att * exp(-t * (fall * 0.78)) * fade
		var punch := sin(ph) * punch_env * sub_gain
		var swirl := 1.0 + clampf(turb * 2.3, -0.35, 0.35)
		var plasma := y2 * 3.1 * body_env * swirl
		var flash := (fl_hi - fl_lo) * flash_gain * (1.0 - exp(-t * 440.0)) * exp(-t * flash_decay)
		var v := tanh((sub_bed + plasma + punch + flash) * 1.18)
		dc += a_dc * (v - dc)
		b[i] = v - dc
	# Blend a touch of deeply low-passed, slowed turbine flow for real acoustic texture.
	var flow := preload("res://assets/hull/flow.wav").data
	var fl := _buf(dur)
	var f_off: float = [1.15, 4.30, 2.85, 0.65][take]
	var f_spd: float = [0.56, 0.72, 0.44, 0.64][take]
	var f_lvl: float = [0.58, 0.42, 0.78, 1.15][take]
	_fragment(fl, flow, 0.012 if take != 3 else 0.018, f_off, dur - 0.04, f_spd, f_lvl)
	var lp1 := 0.0
	var lp2 := 0.0
	var af := _lp_coef(310.0 if take != 2 else 210.0)
	for i in n:
		var t := float(i) * inv_r
		lp1 += af * (fl[i] - lp1)
		lp2 += af * (lp1 - lp2)
		b[i] += lp2 * smoothstep(0.008, 0.065, t) * exp(-t * (fall * 0.68))
	return b


## Massive vacuum-muffled capital-ship / reactor detonation. Deep sub-pressure
## drop, rolling low-passed plasma shockwave and slow dark dissipation.
static func _gen_explosion_large() -> PackedFloat32Array:
	var dur := 3.4
	var b := _buf(dur)
	var n := b.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 84219
	var inv_r := 1.0 / RATE
	var y1 := 0.0
	var y2 := 0.0
	var sub1 := 0.0
	var sub2 := 0.0
	var fl_hi := 0.0
	var fl_lo := 0.0
	var turb := 0.0
	var ph := 0.0
	var a := _lp_coef(620.0)
	var a_sub := _lp_coef(88.0)
	var a_fl_hi := _lp_coef(1650.0)
	var a_fl_lo := _lp_coef(340.0)
	var a_turb := _lp_coef(5.2)
	var a_dc := _lp_coef(18.0)
	var dc := 0.0
	for i in n:
		var t := float(i) * inv_r
		var u := t / dur
		if (i & 15) == 0:
			a = _lp_coef(66.0 + 550.0 * exp(-t * 1.65))
		var w := rng.randf_range(-1.0, 1.0)
		turb += a_turb * (rng.randf_range(-1.0, 1.0) - turb)
		y1 += a * (w - y1)
		y2 += a * (y1 - y2)
		sub1 += a_sub * (w - sub1)
		sub2 += a_sub * (sub1 - sub2)
		fl_hi += a_fl_hi * (w - fl_hi)
		fl_lo += a_fl_lo * (fl_hi - fl_lo)
		# Restrained deep sub-pressure drop (58 Hz -> 23 Hz) under organic sub-noise.
		var f_sub := 23.0 + 35.0 * exp(-t * 5.2)
		ph += TAU * f_sub * (1.0 + 0.18 * turb) * inv_r
		var fade := 1.0 - smoothstep(0.72, 1.0, u)
		var sub_env := (1.0 - exp(-t * 72.0)) * exp(-t * 2.2) * fade
		var sub_bed := sub2 * 5.4 * (1.0 - exp(-t * 50.0)) * exp(-t * 1.05) * fade
		var sub := sin(ph) * 0.34 * sub_env + sub_bed
		var wave_env := (1.0 - exp(-t * 48.0)) * exp(-t * 1.0) * fade
		var swirl := 1.0 + clampf(turb * 2.5, -0.38, 0.38)
		var wave := y2 * 2.8 * wave_env * swirl
		# Brief warm plasma ignition bloom on the leading edge (no harsh crackle).
		var flash := (fl_hi - fl_lo) * 0.28 * (1.0 - exp(-t * 280.0)) * exp(-t * 20.0)
		var v := tanh((sub + wave + flash) * 1.18)
		dc += a_dc * (v - dc)
		b[i] = v - dc
	return b


## Fold a short recording into the vibration of the frame once at warmup.
## No extra audio player, so the two layers always share the same filter.
static func _contact(b: PackedFloat32Array, source: AudioStreamWAV, gain: float) -> void:
	if source.format != AudioStreamWAV.FORMAT_16_BITS or source.stereo or source.mix_rate != RATE:
		push_error("Hull recordings require uncompressed 16-bit mono PCM at 22050 Hz")
		return
	var pcm := source.data
	for i in mini(b.size(), pcm.size() >> 1):
		b[i] += pcm.decode_s16(i * 2) * (gain / 32768.0)


## An impact excites several modes of the frame, followed by loose
## fittings settling against it. Distinct delays prevent a single bell tone.
static func _gen_hull_hit(take: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 49021 + take * 341
	var resonance: float = [1.0, 1.26, 0.78][take]
	var b := _buf(1.8)
	var low := 0.0
	var body := 0.0
	var high := 0.0
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		low += 0.034 * (w - low)
		body += 0.147 * (w - body)
		high += 0.61 * (w - high)
		phase += TAU * (43.1 + 72.0 * exp(-t * 26.0)) * resonance / RATE
		var thump := sin(phase) * 0.72 + 2.1 * low + 0.36 * (body - low)
		b[i] = thump * exp(-t * 6.6) + 0.99 * (high - body) * exp(-t * 83.0)
	# The local panel rings first. The next two frames respond later and
	# lower. Short hard ticks ride the slower secondary impacts.
	for event in 18:
		var delay := 0.001 + event * 0.0054 if event < 3 else rng.randf_range(0.016, 0.45)
		var f := 247.0 * resonance / (1.0 + 0.79 * event) if event < 3 else rng.randf_range(379.0, 2300.0)
		var level := 0.17 if event < 3 else rng.randf_range(0.026, 0.16) * exp(-delay * 6.8)
		var decay := 7.2 + 1.4 * event if event < 3 else rng.randf_range(34.0, 108.0)
		var start := roundi(RATE * delay)
		for i in int(6.5 * RATE / decay):
			var t := float(i) / RATE
			var angle := TAU * f * (t + 0.00027 * (1.0 - exp(-t * 65.0)))
			var ring := sin(angle) + 0.63 * sin(angle * 1.581) + 0.29 * sin(angle * 2.83)
			b[start+i] += level * (ring * exp(-decay*t) + rng.randf_range(-0.9,0.9) * exp(-205.0*t))
	_contact(b, CONTACTS[take], 1.65)
	return b


static func _gen_hit_confirm() -> PackedFloat32Array:
	var b := _buf(0.28)
	for i in b.size():
		var t := float(i) / RATE
		var v := sin(TAU * 1320.0 * t) * exp(-t * 28.0) * (1.0 - exp(-t * 2000.0)) * 0.5
		if t > 0.07:
			var u := t - 0.07
			v += sin(TAU * 1760.0 * u) * exp(-u * 24.0) * (1.0 - exp(-u * 2000.0)) * 0.5
		b[i] = v
	return b


static func _gen_ui_click() -> PackedFloat32Array:
	var b := _buf(0.05)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = sin(TAU * 1800.0 * t) * exp(-t * 140.0) + randf_range(-1.0, 1.0) * exp(-t * 400.0) * 0.3
	return b


## Crisp tactile holographic console chirp (mode toggles: PDC, Cruise, Jink, Subsystem).
static func _gen_ui_toggle() -> PackedFloat32Array:
	var b: PackedFloat32Array = _buf(0.075)
	var ph: float = 0.0
	for i in b.size():
		var t: float = float(i) / RATE
		var f: float = 1040.0 + 480.0 * (1.0 - exp(-t * 85.0))
		ph += TAU * f / RATE
		var att: float = 1.0 - exp(-t * 2400.0)
		var env: float = att * exp(-t * 54.0)
		var tone: float = (sin(ph) * 0.72 + sin(ph * 2.0) * 0.22) * env
		var tick: float = sin(TAU * 3100.0 * t) * exp(-t * 340.0) * 0.30
		b[i] = tone + tick
	return b


## Tight dual-pulse tactical lock confirmation tone (target acquired / railgun solution lock).
static func _gen_ui_lock() -> PackedFloat32Array:
	var b: PackedFloat32Array = _buf(0.165)
	for i in b.size():
		var t: float = float(i) / RATE
		var v: float = 0.0
		var att1: float = 1.0 - exp(-t * 2200.0)
		v += (sin(TAU * 1240.0 * t) * 0.70 + sin(TAU * 2480.0 * t) * 0.22) * att1 * exp(-t * 58.0)
		if t >= 0.055:
			var u: float = t - 0.055
			var att2: float = 1.0 - exp(-u * 2400.0)
			v += (sin(TAU * 1660.0 * u) * 0.78 + sin(TAU * 3320.0 * u) * 0.20) * att2 * exp(-u * 42.0)
		b[i] = v
	return b


## Crisp low-pitched naval caution chime (G-LOC / blocked fire / low ammo).
static func _gen_ui_warn() -> PackedFloat32Array:
	var b: PackedFloat32Array = _buf(0.24)
	var lp: float = 0.0
	var a_lp: float = _lp_coef(1800.0)
	for i in b.size():
		var t: float = float(i) / RATE
		var v: float = 0.0
		var att1: float = 1.0 - exp(-t * 900.0)
		var p1: float = (sin(TAU * 520.0 * t) * 0.68 + sin(TAU * 260.0 * t) * 0.34 + sin(TAU * 780.0 * t) * 0.16)
		v += p1 * att1 * exp(-t * 26.0)
		if t >= 0.092:
			var u: float = t - 0.092
			var att2: float = 1.0 - exp(-u * 900.0)
			var p2: float = (sin(TAU * 415.0 * u) * 0.72 + sin(TAU * 207.5 * u) * 0.36 + sin(TAU * 622.5 * u) * 0.14)
			v += p2 * att2 * exp(-u * 20.0)
		lp += a_lp * (tanh(v * 1.25) - lp)
		b[i] = lp
	return b


## Two-tone warship klaxon. Each 0.6 s tone holds an integer number of cycles
## and is enveloped to zero at its ends, so the loop is seamless.
static func _gen_alarm() -> PackedFloat32Array:
	var seg := int(0.6 * RATE)
	var b := _buf(1.2)
	var freqs := [440.0, 350.0]
	var att := int(0.015 * RATE)
	var rel := int(0.025 * RATE)
	for s in 2:
		var f: float = freqs[s]
		for k in seg:
			var t := float(k) / RATE
			var x := TAU * f * t
			var v := sin(x) + sin(2.0 * x) * 0.5 + sin(3.0 * x) * 0.33 + sin(4.0 * x) * 0.25
			v = tanh(v * 1.5)
			var env := 1.0
			if k < att:
				env = float(k) / att
			elif k > seg - rel:
				env = float(seg - k) / rel
			b[s * seg + k] = v * env
	_lowpass_wrap(b, 2500.0)
	return b


## A load-bearing frame works at a different rate to the coolant pump.
## Excite a broad structural mode with the recorded flow, then let the
## shorter movements of the fittings carry above it. Generate once at
## warm-up so a hundred hulls cost the same as a single flyby.
static func _gen_mount() -> PackedFloat32Array:
	var b := _buf(4.73)
	var overlap := int(RATE * 0.26)
	var source := preload("res://assets/hull/flow.wav").data
	var rng := RandomNumberGenerator.new()
	rng.seed = 51788
	var raw := PackedFloat32Array()
	raw.resize(b.size() + overlap)
	for i in 87:
		var at := rng.randf_range(0.0, 4.9)
		var plate: AudioStreamWAV = CONTACTS[i % CONTACTS.size()]
		_fragment(raw, plate.data, at, rng.randf_range(0.052, 0.26),
			rng.randf_range(0.066, 0.23), rng.randf_range(0.68, 1.59), rng.randf_range(0.036, 0.19))
	var mode := 0.0
	var flex := 0.0
	var low := 0.0
	var rate := TAU * 94.0 / RATE
	for i in raw.size():
		var flow := source.decode_s16(4 * i) / 32768.0
		low += 0.052 * (flow - low)
		mode += rate * flex
		flex += rate * (low + 0.27 * raw[i] - mode - 0.55 * flex)
		raw[i] = tanh(1.6 * flex + 0.46 * (flow - low) + 0.92 * raw[i])
	for i in b.size():
		b[i] = raw[i]
		if i < overlap:
			var u := float(i) / overlap
			b[i] = b[i] * sqrt(u) + raw[i + b.size()] * sqrt(1.0 - u)
	return b


## Low drive rumble: brown noise crossfaded across the loop seam plus
## sub-bass tones with whole cycles per loop.
static func _gen_drive() -> PackedFloat32Array:
	var n := int(2.0 * RATE)
	var x := int(0.25 * RATE)
	var noise := PackedFloat32Array()
	noise.resize(n + x)
	var brown := 0.0
	var y := 0.0
	var y2 := 0.0
	var a := _lp_coef(90.0)
	var bearing := 0.0
	var duct := 0.0
	var dc := 0.0
	for i in n + x:
		brown = brown * 0.99 + randf_range(-1.0, 1.0) * 0.1
		y += a * (brown - y)
		y2 += a * (y - y2)
		# Structure-borne flow, a second, broader coolant band, and
		# remove subsonic drift before normalising the loop.
		bearing += 0.093 * (brown - bearing)
		duct += 0.31 * (brown - duct)
		dc += 0.0064 * (y2 - dc)
		noise[i] = y2 - dc + (duct - bearing) * 0.82
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var v := noise[i]
		if i < x:
			var u := float(i) / x
			v = noise[i] * sqrt(u) + noise[n + i] * sqrt(1.0 - u)
		var t := float(i) / RATE
		# Steady deep fusion-drive rumble (no rhythmic wobble).
		b[i] = v * 3.4 + sin(TAU * 38.0 * t) * 0.39 + sin(TAU * 57.0 * t) * 0.15
		b[i] += sin(TAU * 114.5 * t + 0.27 * v) * 0.074 + sin(TAU * 286.0 * t) * 0.026
	return b


## Subtle hull-muffled cold-gas nitrogen RCS valve puff.
static func _gen_rcs_burst() -> PackedFloat32Array:
	var b := _buf(0.16)
	var lp1 := 0.0
	var lp2 := 0.0
	var lp_lo := 0.0
	var a_hi := _lp_coef(900.0)
	var a_lo := _lp_coef(220.0)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var w := randf_range(-1.0, 1.0)
		lp1 += a_hi * (w - lp1)
		lp2 += a_hi * (lp1 - lp2)
		lp_lo += a_lo * (w - lp_lo)
		ph += TAU * (48.0 - 16.0 * minf(t * 14.0, 1.0)) / RATE
		var thump := sin(ph) * exp(-t * 36.0) * 0.45
		var puff := (lp2 - lp_lo * 0.6) * (1.0 - exp(-t * 95.0)) * exp(-t * 19.0) * 1.3
		b[i] = thump + puff
	return b


## Seamless subtle hull-muffled cold-gas RCS thruster flow (warm, non-harsh).
static func _gen_rcs_loop() -> PackedFloat32Array:
	var n := int(1.0 * RATE)
	var x := int(0.18 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + x)
	var lp1 := 0.0
	var lp2 := 0.0
	var lp_lo := 0.0
	var a_hi := _lp_coef(920.0)
	var a_lo := _lp_coef(200.0)
	for i in n + x:
		var w := randf_range(-1.0, 1.0)
		lp1 += a_hi * (w - lp1)
		lp2 += a_hi * (lp1 - lp2)
		lp_lo += a_lo * (w - lp_lo)
		raw[i] = lp2 - lp_lo * 0.65
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var v := raw[i]
		if i < x:
			var u := float(i) / x
			v = raw[i] * sqrt(u) + raw[n + i] * sqrt(1.0 - u)
		b[i] = v * 2.0
	return b


## Seamless railgun capacitor whine (integer cycles per 1.0 s loop; pitched in _process).
static func _gen_rail_charge_loop() -> PackedFloat32Array:
	var b := _buf(1.0)
	for i in b.size():
		var t := float(i) / RATE
		var pulse := 0.88 + 0.12 * sin(TAU * 6.0 * t)
		var v := sin(TAU * 420.0 * t) * 0.55 + sin(TAU * 840.0 * t) * 0.24 + sin(TAU * 1260.0 * t) * 0.10
		v += sin(TAU * 60.0 * t) * 0.18
		b[i] = v * pulse
	_lowpass_wrap(b, 2200.0)
	return b


## Metallic bulkhead flexural groan / creak under high-g load or structural stress.
static func _gen_hull_groan() -> PackedFloat32Array:
	var b := _buf(1.35)
	var ph1 := 0.0
	var ph2 := 0.0
	var ph3 := 0.0
	var ph4 := 0.0
	var nlp := 0.0
	var a_n := _lp_coef(280.0)
	for i in b.size():
		var t := float(i) / RATE
		var u := t / 1.35
		var bend := 1.0 - 0.14 * sin(PI * u) - 0.06 * u
		var stick := 0.72 + 0.28 * sin(TAU * (7.5 + 3.0 * u) * t)
		ph1 += TAU * 82.0 * bend / RATE
		ph2 += TAU * 139.0 * bend / RATE
		ph3 += TAU * 233.0 * bend / RATE
		ph4 += TAU * 389.0 * bend / RATE
		nlp += a_n * (randf_range(-1.0, 1.0) - nlp)
		var env := sin(PI * u) * (1.0 - 0.35 * u)
		var v := (sin(ph1) * 0.48 + sin(ph2) * 0.32 + sin(ph3) * 0.18 + sin(ph4) * 0.09) * stick
		v += nlp * 0.65
		b[i] = tanh(v * 1.4) * env
	return b


## Seamless pressurized atmosphere venting through hull breaches.
static func _gen_vent_loop() -> PackedFloat32Array:
	var n := int(1.2 * RATE)
	var x := int(0.18 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + x)
	var lp_hi := 0.0
	var lp_lo := 0.0
	var a_hi := _lp_coef(3600.0)
	var a_lo := _lp_coef(850.0)
	for i in n + x:
		var w := randf_range(-1.0, 1.0)
		lp_hi += a_hi * (w - lp_hi)
		lp_lo += a_lo * (w - lp_lo)
		raw[i] = lp_hi - lp_lo
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var v := raw[i]
		if i < x:
			var u := float(i) / x
			v = raw[i] * sqrt(u) + raw[n + i] * sqrt(1.0 - u)
		# Steady pressurized air escape hiss (no cyclic flutter).
		b[i] = v * 2.2
	return b


## Subtle CIC sonar-style torpedo threat alert ping.
static func _gen_torp_ping() -> PackedFloat32Array:
	var b := _buf(0.22)
	for i in b.size():
		var t := float(i) / RATE
		var att := 1.0 - exp(-t * 1400.0)
		var v := sin(TAU * 1180.0 * t) * exp(-t * 22.0) * 0.75
		v += sin(TAU * 1770.0 * t) * exp(-t * 36.0) * 0.25
		v += sin(TAU * 2360.0 * t) * exp(-t * 65.0) * 0.12
		b[i] = v * att
	return b


## A broad first pressure wave, then a shorter, quieter closure. The
## later vibration travels through soft tissue and blends into the flow.
static func _gen_heartbeat_loop() -> PackedFloat32Array:
	var b := _buf(8.0)
	# Preserve the original noise budget so prewarming leaves seeded
	# battles unchanged. The two pressures differ in weight and decay.
	var noise := _buf(1.0)
	for i in noise.size():
		noise[i] = randf_range(-1.0, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1132
	var wave := _buf(0.18)
	for beat in 8:
		var onset := rng.randf_range(0.007, 0.052)
		var delay := rng.randf_range(0.192, 0.246)
		for second in 2:
			var at := int((beat + onset + delay * second) * RATE)
			var weight := rng.randf_range(0.24, 0.57) if second else rng.randf_range(0.68, 1.00)
			var hz := rng.randf_range(57.0, 74.0) if second else rng.randf_range(36.0, 51.0)
			var decay := rng.randf_range(22.0, 29.0) + 12.0 * second
			var phase := 0.0
			var grain := 0.0
			var low := 0.0
			var tissue := 0.0
			var cutoff := _lp_coef(122.0 + 42.0 * second)
			var start := rng.randi_range(0, int(0.87 * RATE))
			var split := rng.randf_range(0.011, 0.032)
			var pressure := rng.randf_range(0.26, 0.52)
			var attack := 108.0 if second else 51.0
			var peak := 0.001
			for i in wave.size():
				var t := float(i) / RATE
				var age := maxf(0.0, t - split)
				grain += 0.032 * (noise[start + (i >> 1)] - grain)
				tissue += 0.017 * (grain - tissue)
				phase += TAU * hz * (1.0 - 0.18 * minf(9.0 * t, 1.0) + tissue) / RATE
				var hit := (1.0 - exp(-t * attack)) * exp(-t * decay)
				var after := (1.0 - exp(-age * 115.0)) * exp(-age * 31.0)
				# Most of the pressure reaches the suit as irregular,
				# damped movement. Keep only a trace of the ringing.
				var flow := 0.50 * exp(-absf(t - 0.067) * 23.0)
				var front := 0.36 * sin(phase) + 2.17 * grain
				var back := 0.63 * pressure * sin(TAU * hz * 1.47 * age) + 1.60 * tissue
				low += cutoff * (hit * front + after * back + flow * tissue - low)
				wave[i] = low * (1.0 - smoothstep(0.093, 0.18, t))
				peak = maxf(peak, absf(wave[i]))
			# Keep the strength of each pressure independent of the noise.
			for i in wave.size():
				b[at + i] = weight * wave[i] / peak
		# A soft rush connects the two pressures and ebbs after closure.
		# Keep it below the seal and breath, with silence before the next beat.
		var rush := 0.0
		var deep := 0.0
		var first := int((beat + onset + 0.041) * RATE)
		for i in int(0.42 * RATE):
			var t := float(i) / RATE
			rush += 0.018 * (noise[i + beat * 1217] - rush)
			deep += 0.051 * (rush - deep)
			var lift := smoothstep(0.0, 0.074, t) * (1.0 - smoothstep(delay * 0.62, 0.42, t))
			b[first + i] += deep * lift * 0.35
	return b


## A heavy impact through the frame. The recording, depth and duration
## change together so consecutive contacts do not share a metallic tail.
static func _gen_rail_pen(take: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 94705 + take * 317
	var size: float = [1.0, 0.76, 1.22, 0.89][take]
	var b := _buf(1.45 * size)
	# A loaded brace moves immediately. Thin skin cracks before the frame
	# takes the load. A heavy plate bends, then yields at its supports.
	var lag: float = [0.0, 0.016, 0.043, 0.006][take]
	var bite: float = [0.21, 0.98, 0.11, 0.56][take]
	var tearing: float = [27.0, 48.0, 17.0, 12.0][take]
	var rise: float = [360.0, 195.0, 95.0, 170.0][take]
	var weight: float = [1.0, 0.61, 1.18, 0.79][take]
	var decay: float = [9.4, 7.6, 5.3, 8.5][take]
	var low := 0.0
	var high := 0.0
	var body := 0.0
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var age := maxf(0.0, t - lag)
		var w := rng.randf_range(-1.0, 1.0)
		low += (0.081 / size) * (w - low)
		high += 0.46 * (w - high)
		body += (0.028 / size) * (low - body)
		phase += TAU * (43.0 + 27.0 * exp(-age * 23.0)) / (RATE * size)
		var thump := 0.51 * sin(phase) + 0.22 * sin(phase * 1.71) + low * 1.42 + 4.3 * body
		var pressure := (1.0 - exp(-age * rise)) * exp(-age * decay)
		var rasp := (w - high) * exp(-t * 146.0) + (high - low) * exp(-t * tearing)
		b[i] = weight * thump * pressure + bite * rasp
	# Short sections of recorded friction give the sliding surfaces a
	# different sound from the next impact against a rigid support.
	var drag := preload("res://assets/hull/roller.wav").data
	var teeth := preload("res://assets/hull/ratchet_b.wav").data
	if take == 0:
		_fragment(b, CONTACTS[2].data, 0.0, 0.0, 0.23, 0.69, 1.36)
		_fragment(b, drag, 0.025, 0.38, 0.32, 1.38, 0.70)
	elif take == 1:
		_fragment(b, CONTACTS[1].data, 0.0, 0.026, 0.095, 1.27, 1.06)
		_fragment(b, teeth, 0.023, 0.08, 0.22, 0.53, 1.33)
		_tap(b, 0.016, 1894.0, 58.0, 0.18)
	elif take == 2:
		_fragment(b, CONTACTS[0].data, 0.0, 0.017, 0.11, 1.31, 0.86)
		_fragment(b, drag, 0.009, 0.32, 0.66, 0.64, 1.24)
		_fragment(b, CONTACTS[2].data, lag, 0.0, 0.48, 0.73, 1.34)
	else:
		# A seam skids open under strain before the two edges rebound.
		_fragment(b, teeth, 0.0, 0.044, 0.29, 0.39, 1.78)
		_tap(b, 0.033, 567.0, 49.0, 0.17)
		_tap(b, 0.082, 879.0, 35.0, 0.11)
		_fragment(b, STRAIN.data, 0.032, 0.128, 0.36, 1.65, 0.56)
		_fragment(b, CONTACTS[1].data, 0.092, 0.042, 0.16, 0.87, 0.79)
	return b


## A scrape skates across the surface. Successive contacts excite shorter,
## brighter vibrations, leaving a light metallic tail.
static func _gen_rail_ricochet() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 64971
	var b := _buf(0.95)
	_contact(b, CONTACTS[1], 1.12)
	for j in 17:
		var start := roundi(RATE * j * (0.004 + j * 0.00061))
		var freq := rng.randf_range(430.0, 1520.0) + j * 57.0
		var decay := rng.randf_range(11.0, 34.0) + j * 2.1
		var gain := (1.12 if j == 0 else rng.randf_range(0.21, 0.62)) * exp(-j * 0.16)
		var low := 0.0
		for i in int(RATE * 6.0 / decay):
			var t := float(i) / RATE
			var w := rng.randf_range(-1.0, 1.0)
			low += 0.24 * (w - low)
			var angle := TAU * freq * (t + 0.00031 * (1.0 - exp(-t * 236.0)))
			var scrape := (w - low) * exp(-t * 88.0)
			var ring := sin(angle) + 0.65 * sin(angle * 1.74) + 0.43 * sin(angle * 2.19)
			b[start + i] += (scrape + 0.17 * ring * exp(-t * decay)) * gain
	return b


## Muffled autocannon patter on ship armor plating (hull-conducted PDC hit).
static func _gen_pdc_hull_hit() -> PackedFloat32Array:
	var b := _buf(0.14)
	var nlp := 0.0
	var a_n := _lp_coef(700.0)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / RATE
		nlp += a_n * (randf_range(-1.0, 1.0) - nlp)
		ph += TAU * (95.0 + 80.0 * exp(-t * 45.0)) / RATE
		var v := sin(ph) * exp(-t * 36.0) * 0.85 + nlp * exp(-t * 60.0) * 1.1
		v += (sin(TAU * 680.0 * t) * 0.25 + sin(TAU * 1340.0 * t) * 0.14) * exp(-t * 65.0)
		b[i] = v
	return b

## Damped modes of a stressed frame, followed by loose fittings landing
## against the webbing. Use local noise so prewarming cannot alter battle RNG.
static func _gen_shock() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 184
	var b := _buf(1.68)
	var band := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		band += 0.094 * (noise - band)
		b[i] = sin(TAU * (46.0 * t - 1.9 * exp(-31.0 * t))) * exp(-t * 6.8)
		b[i] += band * 2.7 * exp(-t * 4.7) + noise * 0.73 * exp(-t * 44.0)
	for event in 11:
		var delay := 0.0 if event == 0 else rng.randf_range(0.025, 0.72)
		var start := int(delay * RATE)
		var level := 0.43 if event == 0 else rng.randf_range(0.13,0.51) * exp(-delay * 3.5)
		var freq := rng.randf_range(510.0,1700.0) if event else 137.0
		var decay := 3.5 if event == 0 else rng.randf_range(19.0,54.0)
		for i in mini(int(6.0 * RATE / decay), b.size() - start):
			var t := float(i) / RATE
			var angle := t * TAU * freq
			b[start+i] += level * exp(-decay*t) * (sin(angle) + 0.51 * sin(angle*1.643) + 0.19 * sin(angle*3.715))
	# Short, progressively darker returns through the suspension and shell.
	_contact(b, CONTACTS[2], 1.13)
	for bounce in [0.013, 0.037, 0.063]:
		var lag := roundi(RATE * bounce)
		var reflected := 0.0
		for i in range(lag, b.size()):
			reflected += 0.17 * (b[i-lag] - reflected)
			b[i] += reflected * 0.24
	return b


## A gloved impact excites a few short-lived modes. Thin key caps
## rebound quickly. A strike on the rubber stop dies in the housing.
static func _tap(b: PackedFloat32Array, at: float, hz: float, decay: float, gain: float) -> void:
	var first := int(at * RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = first + roundi(hz)
	var grain := 0.0
	var cutoff := _lp_coef(hz * 2.7)
	for i in mini(b.size() - first, int(6.0 * RATE / decay)):
		var t := float(i) / RATE
		var p := TAU * hz * t
		var env := exp(-decay * t)
		grain += cutoff * (rng.randf_range(-1.0, 1.0) - grain)
		var body := sin(p) + env * (0.63 * sin(1.79 * p) + 0.46 * sin(3.18 * p))
		b[first + i] += gain * env * (0.54 * body + 1.8 * grain)


## Separate the tiny spring return from the push. Keep the light,
## high end of the recorded contact only on the way down.
static func _gen_key(take: int) -> PackedFloat32Array:
	var b := _buf(0.24)
	var release: float = [0.154, 0.118, 0.186][take]
	var pcm := preload("res://assets/hull/slate.wav").data
	var low := 0.0
	for i in mini(pcm.size() >> 1, b.size()):
		var v := pcm.decode_s16(2 * i) / 32768.0
		low += 0.24 * (v - low)
		b[i] = (v - low) * (0.94 - 0.14 * take)
	# Brief flex in the slate under the pad of the finger. The spring
	# resets with less weight as the finger comes clear.
	_fragment(b, CONTACTS[1].data, 0.002, 0.016 * take, 0.086, 1.75, 0.32)
	_tap(b, 0.004, 827.0 + take * 33.0, 173.0, 0.135)
	_fragment(b, pcm, release, 0.011 * take, 0.051, 1.24, 0.52)
	return b


## Small fibres break free at irregular intervals as webbing slides
## through the cuff. Wider spacing produces the slower peel behind a roller.
static func _friction(b: PackedFloat32Array, rng: RandomNumberGenerator, start: float, duration: float,
		spacing: float, gain: float) -> void:
	var at := int(start * RATE)
	var end := int((start + duration) * RATE)
	while at < end:
		var t := (at / float(RATE) - start) / duration
		var weight := gain * rng.randf_range(0.16, 1.0) * sin(t * PI)
		var length := rng.randi_range(35, 280)
		var filter := rng.randf_range(0.18, 0.73)
		var rub := 0.0
		for i in mini(length, b.size() - at):
			rub += filter * (rng.randf_range(-1.0, 1.0) - rub)
			b[at + i] += weight * rub * (1.0 - float(i) / length)
		at += maxi(1, int(spacing * RATE * rng.randf_range(0.4, 1.6)))


## Reuse the uneven surface noise of the roller and airy sections of
## the mask recording. Remove the wheel rumble, let the weave brighten
## as the pad accelerates, and let it bunch up before it slips free.
static func _brush(b: PackedFloat32Array, rng: RandomNumberGenerator, at: float,
		duration: float, gain: float, speed: float) -> void:
	var grain := preload("res://assets/hull/roller.wav").data
	var air: PackedByteArray = INTAKES[rng.randi_range(0, 1)].data
	var offset := rng.randf_range(0.24, 0.55) * RATE
	var hiss := int(rng.randf_range(0.26, 0.79) * RATE)
	var first := int(at * RATE)
	var length := int(duration * RATE)
	var bass := 0.0
	var surface := 0.0
	var nap := 0.0
	var grip := rng.randf_range(0.26, 0.56)
	for i in mini(b.size() - first, length):
		var t := float(i) / length
		var load := smoothstep(0.0, grip, t) * (1.0 - smoothstep(grip, 1.0, t))
		var j := int(offset)
		var v := lerpf(grain.decode_s16(2 * j), grain.decode_s16(2 * j + 2), offset - j) / 32768.0
		offset += speed * (0.48 + 0.63 * load)
		bass += 0.24 * (v - bass)
		surface += (0.21 + 0.33 * load) * (v - bass - surface)
		nap += 0.58 * (air.decode_s16(2 * (hiss + i)) / 32768.0 - nap)
		b[first + i] += gain * load * (surface + (0.13 + 0.27 * load) * nap)


## A padded palm lands, slides against the weave, then lifts clear.
static func _gen_glove(take: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6173 + take
	var b := _buf(0.48)
	var drag: float = [0.228, 0.145, 0.311][take]
	_fragment(b, CONTACTS[1].data, 0.002, 0.027 * take, 0.088, 0.84, 0.14)
	_brush(b, rng, 0.006, drag, 1.3, 0.72)
	_brush(b, rng, drag * 0.49, drag * 0.54, 0.92, 1.18)
	_brush(b, rng, drag + 0.018, 0.129, 0.45, 0.53)
	_lowpass_wrap(b, 1720.0)
	return b


static func _gen_cuff(take: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4715 + take
	var b := _buf(0.4)
	var lock: float = [0.162, 0.233, 0.126][take]
	_brush(b, rng, 0.0, lock, 0.99, 1.16)
	# The sprung bail folds over the catch and rebounds against the hard stop.
	var spring := preload("res://assets/hull/ratchet_b.wav").data
	_fragment(b, spring, lock - 0.037, 0.17, 0.058, 0.68, 1.22)
	_fragment(b, preload("res://assets/hull/slate.wav").data, lock, 0.005, 0.092, 0.79, 1.40)
	_fragment(b, spring, lock + 0.032, 0.266, 0.072, 0.43, 0.77)
	_brush(b, rng, lock + 0.053, 0.102, 0.49, 0.71)
	return b


## Load the rubber wheel against the patch, roll across the adhesive,
## then ease off. Each pass meets a different part of the recorded track.
static func _gen_roller(take: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5871 + take
	var b := _buf(1.07)
	var pcm := preload("res://assets/hull/roller.wav").data
	var offset := int([0.0, 0.19, -0.135][take] * RATE)
	var rumble := 0.0
	var surface := 0.0
	var panel := 0.0
	var velocity := 0.0
	var resonance := TAU * (114.0 + 7.0 * take) / RATE
	for i in b.size():
		var t := float(i) / RATE
		var load := smoothstep(0.0, 0.22, t) * (1.0 - smoothstep(0.65, 0.95, t))
		var sample := pcm.decode_s16(2 * posmod(i + offset, pcm.size() >> 1)) / 32768.0
		rumble += 0.093 * (sample - rumble)
		surface += 0.12 * (rng.randf_range(-1.0, 1.0) - surface)
		# The patch bows under the wheel and rings through the cassette.
		panel += resonance * velocity
		velocity += resonance * (load * (rumble + 0.44 * surface) - panel - 0.24 * velocity)
		# Keep the hiss of rubber lifting off the backing distinct from
		# the much lower vibration of the panel.
		b[i] = 0.68 * velocity + load * (0.61 * rumble + 0.82 * (sample - rumble) + 0.19 * surface)
	_friction(b, rng, 0.08, 0.84, 0.004, 0.16)
	for peel in 17:
		var at := rng.randf_range(0.27, 0.9)
		_friction(b, rng, at, rng.randf_range(0.008, 0.025), 0.001, 0.26)
	_tap(b, 0.006, 128.0 + 9.0 * take, 39.0, 0.115)
	_tap(b, 0.927 + 0.012 * take, 288.0, 74.0, 0.13)
	_tap(b, 0.966 + 0.007 * take, 638.0, 121.0, 0.08)
	return b


## Join the attack of one recorded valve pass to the tail of another.
## The two passages overlap in the air noise, preserving the pitch of
## the mask and the original decay when the operator takes less air.
static func _gen_short_breath(index: int) -> PackedFloat32Array:
	var inward := index < 2
	var caught := index % 2 == 1
	var strokes := INTAKES if inward else RETURNS
	var onset: PackedByteArray = strokes[index % 2].data
	var tail: PackedByteArray = strokes[1 - index % 2].data
	var skip := int(RATE * (0.28 if caught else (0.43 if inward else 0.21)))
	var b := PackedFloat32Array()
	b.resize((tail.size() >> 1) - skip)
	var low := 0.0
	for i in b.size():
		var t := float(i) / b.size()
		var fade := smoothstep(0.26, 0.58, t)
		var sample := lerpf(onset.decode_s16(2 * i), tail.decode_s16(2 * (i + skip)), fade) / 32768.0
		var gap := smoothstep(0.01, 0.165, absf(t - 0.45))
		low += (0.22 if inward else 0.135) * (sample - low)
		b[i] = lerpf(low, sample, 0.47 if caught else 0.12) * (0.31 + 0.69 * gap if caught else 1.0)
	return b


## Both recorded returns have a strong whistle around 900 Hz. Use two
## overlapping notch filters at warmup, leaving the valve hiss and the
## lower movement of air intact. Keep the original length for chest motion.
static func _mask_notch(b: PackedFloat32Array, hz: float, width: float) -> void:
	var angle := TAU * hz / RATE
	var alpha := sin(angle) * width
	var gain := 1.0 / (1.0 + alpha)
	var pole := -2.0 * cos(angle) * gain
	var feedback := (1.0 - alpha) * gain
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in b.size():
		var x := b[i]
		var y := gain * (x + x2) + pole * (x1 - y1) - feedback * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		b[i] = y


static func _gen_exhale(take: int) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	if take < 2:
		b.resize(RETURNS[take].data.size() >> 1)
		_contact(b, RETURNS[take], 1.0)
	else:
		b = _gen_short_breath(take)
	_mask_notch(b, 854.0, 0.32)
	_mask_notch(b, 1004.0, 0.30)
	# Both releases cut from the first take have another, lower formant.
	# Leave a trace on the sigh, let the shorter puff dissolve into air.
	if take == 0 or take == 2:
		_mask_notch(b, 578.0, 0.08 if take == 0 else 0.19)
	# A long sigh opens gradually. A short release catches against the
	# mask, with less high-frequency flow after the seal closes.
	var body: float = [1.45, 0.64, 1.12, 1.39][take]
	var hiss: float = [0.74, 1.64, 1.08, 0.92][take]
	var opening: float = [0.47, 0.35, 0.43, 0.29][take]
	# The soft hiss through the seal starts before the pressure peak.
	# Use the unvoiced middle of a recorded mask draw for the turbulence.
	var seal: PackedByteArray = INTAKES[take % 2].data
	var offset: float = [0.24, 0.38, 0.48, 0.27][take]
	var speed: float = [0.73, 0.89, 0.59, 0.78][take]
	var level: float = [0.16, 0.08, 0.12, 0.06][take]
	var onset: float = [0.042, 0.11, 0.0, 0.135][take]
	_fragment(b, seal, onset, offset, 1.15, speed, level)
	# On the longer releases a thin stream of air persists after the
	# initial pressure has passed. Let that tail brighten as it escapes.
	var vent := 0.0
	var vent_gain: float = [0.18, 0.11, 0.046, 0.0][take]
	var low := 0.0
	var cutoff := _lp_coef(480.0)
	for i in b.size():
		var t := float(i) / b.size()
		var airflow := smoothstep(0.06, opening, t)
		var fall := smoothstep(opening, 0.89, t)
		low += cutoff * (b[i] - low)
		var air := hiss * (b[i] - low) * (1.0 - 0.59 * fall)
		var rise := smoothstep(onset, onset + 0.115, float(i) / RATE)
		var sample := seal.decode_s16(2 * i) / 32768.0 if 2 * i < seal.size() else 0.0
		vent += 0.29 * (sample - vent)
		var tail := smoothstep(0.27, 0.52, t) * (1.0 - smoothstep(0.56, 0.87, t))
		b[i] = (low * body + air) * (0.25 + 0.75 * airflow) * rise + (sample - vent) * vent_gain * tail
	return b


## Dry webbing inside the shoulder yoke. Narrow bands of fine weave
## pass over a coarser backing. The chest animation sets speed and load.
static func _gen_lining() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 78108
	var b := _buf(LINING_SECONDS)
	for n in 21:
		var at := n * 0.10 + rng.randf_range(0.0, 0.052)
		_brush(b, rng, at, rng.randf_range(0.125, 0.243), rng.randf_range(0.55, 1.15), rng.randf_range(0.48, 0.84))
	_lowpass_wrap(b, 1360.0)
	return b


## A quick crease as the elbow folds, followed by a slower scrape as
## the sleeve slides across the padded shoulder and loses tension.
static func _gen_sleeve(take: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6613 + 41 * take
	var b := _buf(0.63)
	var slip: float = [0.087, 0.162, 0.114][take]
	_brush(b, rng, 0.0, slip + 0.03, 0.91, 1.09)
	_brush(b, rng, slip, 0.17 + 0.062 * take, 1.13, 0.72)
	_brush(b, rng, slip + 0.19, 0.146, 0.38, 0.56)
	for crease in 4:
		_brush(b, rng, rng.randf_range(0.024, slip + 0.12), rng.randf_range(0.013, 0.041), 0.94, 1.27)
	return b


## Resample a short section of a recorded contact into a cached cue.
## A quick onset keeps the transient, then the mounting damps the return.
static func _fragment(b: PackedFloat32Array, pcm: PackedByteArray, at: float, offset: float,
		length: float, speed: float, gain: float) -> void:
	var first := int(at * RATE)
	var start := int(offset * RATE)
	var available := int(((pcm.size() >> 1) - start - 1) / speed)
	var count := mini(int(length * RATE), mini(b.size() - first, available))
	for i in count:
		var x := i * speed
		var j := 2 * (start + int(x))
		var sample := lerpf(pcm.decode_s16(j), pcm.decode_s16(j + 2), x - int(x))
		var decay := 1.0 - float(i) / count
		b[first + i] += sample * (gain / 32768.0) * minf(i * 0.044, 1.0) * decay * decay


## Through the grip the operator hears the loaded post creak under
## the teeth, then the casing settle as the handle reaches its stop.
static func _gen_jack(short_throw: bool, take: int) -> PackedFloat32Array:
	var b := _buf(0.64)
	var steel := preload("res://assets/hull/ratchet_b.wav") if short_throw else preload("res://assets/hull/ratchet_a.wav")
	var pcm := steel.data
	var stop: float = [0.395, 0.353, 0.411, 0.379][take] - (0.017 if short_throw else 0.0)
	var load: float = [1.0, 0.76, 1.16, 0.88][take] * (0.71 if short_throw else 1.0)
	# Vary where the handle takes up slack, not the time at which the
	# sailor starts pulling. Early grip bunches the first teeth together.
	if (take == 0 or take == 2) and not short_throw:
		var skew := 0.073 if take == 0 else -0.065
		for i in int(stop * RATE):
			var t := float(i) / (stop * RATE)
			var phase := t + skew * sin(PI * t)
			var at := phase * ((pcm.size() >> 1) - 2)
			var j := int(at) * 2
			var tooth := lerpf(pcm.decode_s16(j), pcm.decode_s16(j + 2), at - int(at))
			var weight := lerpf(1.0, load, smoothstep(0.1, 0.77, t))
			b[i] = tooth * (0.72 / 32768.0) * weight
	else:
		# A shallower return runs fewer teeth past the pawl. Re-space
		# individual recorded clicks without shifting the steel's pitch.
		var teeth := (4 if short_throw else 8) + take
		var offsets := [0.042, 0.067, 0.087, 0.127, 0.171, 0.198, 0.236]
		var rng := RandomNumberGenerator.new()
		rng.seed = 7624 + teeth
		for tooth in teeth:
			var distance := (tooth + 0.5) / teeth
			var progress := 0.5 - sin(asin(1.0 - 2.0 * distance) / 3.0)
			var stroke := 0.64 + 0.31 * take if short_throw else 1.08
			var at := stop * pow(progress, stroke)
			var offset: float = offsets[(tooth + take) % offsets.size()]
			var force := rng.randf_range(0.75, 1.65) * lerpf(load, 1.0, distance)
			_fragment(b, pcm, at, offset, 0.041, rng.randf_range(0.57, 1.07), force)
	# The loaded handle drags in the collar. On the return, the grip
	# absorbs the end stop before it can excite the whole post.
	var drag := preload("res://assets/hull/roller.wav").data
	var catch := 0.31 * stop if take % 2 == 0 else 0.63 * stop
	_fragment(b, drag, catch, 0.31 + 0.04 * take, 0.225, 0.69 + 0.19 * take, 0.19 * load)
	_fragment(b, STRAIN.data, 0.012, 0.053 + take * 0.065, stop, 1.19, 0.18 * load)
	_fragment(b, CONTACTS[2].data, stop - 0.024, 0.036 * take, 0.218, 1.45, 0.24 * load * load)
	var tooth_at: float = [0.171, 0.081, 0.132, 0.226][take]
	_fragment(b, pcm, stop, tooth_at, 0.072, 0.49, (0.62 if short_throw else 1.04) * load)
	if load > 0.96:
		_fragment(b, pcm, stop + 0.047, 0.17, 0.063, 0.66, 0.58)
	return b


## The pawl crosses evenly spaced teeth on the moving jaw. The clicks
## bunch together at peak speed, then settle into the end stop.
static func _pull(take: int, short_throw := false) -> PackedFloat32Array:
	var b := _buf(0.62)
	var rng := RandomNumberGenerator.new()
	rng.seed = 936 + take
	# Triggered 6% into the stroke. The rig sets playback speed for the
	# operator and the shorter second throw.
	var drag: float = [0.498, 0.477, 0.507][take]
	var air: PackedByteArray = INTAKES[take % 2].data
	var start := int(RATE * (0.26 + 0.14 * take))
	var valve := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var speed := smoothstep(0.008, 0.093, t) * (1.0 - smoothstep(0.54 * drag, drag, t))
		# The valve opens with the handle, then spits a little air across
		# the closing gasket. Keep its recorded hiss out of the housing.
		var air_sample := air.decode_s16(2 * (start + i)) / 32768.0
		valve += (0.15 + 0.34 * speed) * (air_sample - valve)
		var bleed := exp(-29.0 * absf(t - 0.91 * drag))
		b[i] = 0.32 * speed * valve + 0.36 * (air_sample - valve) * bleed
	_tap(b, 0.004, 331.0, 76.0, 0.095)
	# Short sections of individual steel clicks. Slow down only the
	# recorded tooth to bring its edge into the cabin's pass band.
	var steel := preload("res://assets/hull/ratchet_a.wav").data
	# The second pull travels 73% of the rack at 1.55x speed. Space
	# eight contacts along it and preserve the pitch of the steel.
	var teeth := 8 if short_throw else 11
	var speed_scale := 1.0 / 1.55 if short_throw else 1.0
	for tooth in teeth:
		# Inverse smoothstep gives the time at each tooth position.
		var distance := (tooth + 0.5) / teeth
		var at := drag * (0.5 - sin(asin(1.0 - 2.0 * distance) / 3.0))
		var force := rng.randf_range(0.52, 1.08) * (1.11 - 0.22 * distance)
		var offset := 0.044 + 0.0204 * ((tooth + 2 * take) % 6)
		_fragment(b, steel, at, offset, 0.026 / speed_scale, rng.randf_range(0.41, 0.60) * speed_scale, force)
		_fragment(b, STRAIN.data, at + 0.003, rng.randf_range(0.17, 0.38), 0.046, 1.51 * speed_scale, force * 0.09)
	_fragment(b, CONTACTS[0].data, drag, 0.038 * take, 0.108, 1.64, 0.25)
	_tap(b, drag + 0.018, 733.0, 115.0, 0.068)
	# Limit only the sharpest steel peaks before normalisation so a hard
	# contact doesn't bury all the quieter teeth in the hull vibration.
	for i in b.size():
		b[i] = tanh(b[i] * 2.25)
	return b


## The belt clip has a second spring contact and a short metallic rattle.
static func _gen_clip() -> PackedFloat32Array:
	var b := _buf(0.23)
	var metal := preload("res://assets/hull/ratchet_b.wav").data
	_fragment(b, metal, 0.001, 0.061, 0.084, 0.67, 1.2)
	_fragment(b, metal, 0.069, 0.173, 0.086, 0.58, 1.02)
	_fragment(b, CONTACTS[0].data, 0.074, 0.02, 0.125, 1.74, 0.28)
	return b


## The plunger returns against a much lower stop, expelling air past the gasket.
static func _gen_stop(take: int) -> PackedFloat32Array:
	var b := _buf(0.23)
	_fragment(b, CONTACTS[0].data, 0.001, 0.015 * take, 0.19, 1.54, 0.39)
	var release := 0.064 + 0.016 * take
	_fragment(b, INTAKES[take % 2].data, 0.013, 0.38 + 0.18 * take, release * 1.8, 0.79, 0.66)
	_fragment(b, preload("res://assets/hull/ratchet_b.wav").data, release, 0.174, 0.057, 0.61, 0.68)
	return b


## Heel first, then the tread rolls flat and briefly grips the floor.
## The foot settles sooner on a firm plant. A glancing step transfers
## more of the weight on the second contact and drags across the ribs.
static func _gen_boot(take: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1170 + 2357 * take
	var b := _buf(0.38)
	var roll: float = [0.074, 0.088, 0.102, 0.068, 0.081, 0.094][take]
	var heel: float = [0.81, 0.52, 0.41, 0.74, 0.64, 0.36][take]
	var brace := CONTACTS[2].data
	var tread := preload("res://assets/hull/roller.wav").data
	# Different parts of the same floor ring at different depths. The
	# vibration of the second strike runs into the tail of the first.
	var speed := rng.randf_range(0.74, 1.02)
	_fragment(b, brace, 0.0, rng.randf_range(0.022, 0.13), 0.21, speed, heel)
	_fragment(b, brace, roll, rng.randf_range(0.14, 0.28), 0.23, speed, 1.0 - heel)
	_tap(b, 0.002, rng.randf_range(134.0, 219.0), 49.0, 0.43 * heel)
	_tap(b, roll, rng.randf_range(159.0, 261.0), 62.0, 0.32 * (1.0 - heel))
	# The hard outer lugs catch in sequence, followed by a short scuff.
	_fragment(b, tread, 0.006, 0.328 + 0.031 * take, 0.081, speed, 0.36 * heel)
	_fragment(b, tread, roll - 0.022, rng.randf_range(0.30, 0.55), 0.097, 0.93, 0.42)
	_friction(b, rng, roll - 0.04, 0.084 + 0.15 * (1.0 - heel), 0.002, 0.15 * (1.0 - heel))
	if take % 3 != 1:
		var buckle := roll + rng.randf_range(0.071, 0.136)
		_fragment(b, preload("res://assets/hull/slate.wav").data, buckle, 0.018, 0.069, 0.88, 0.084)
	return b


## Strained sheet metal releases in short clusters. Each successive group
## excites a different partial of the remaining frame. A slower, deeper
## impulse follows as the last support lets go.
static func _gen_chunk_tear() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42197
	var b := _buf(0.68)
	var low := 0.0
	var mid := 0.0
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		low += 0.09 * (noise - low)
		mid += 0.58 * (noise - mid)
		var pop := exp(-t * 36.0) * sin(t * TAU * 420.0) * 0.75
		var rip := smoothstep(0.0, 0.04, t) * (1.0 - smoothstep(0.18, 0.66, t))
		phase += TAU / RATE * (340.0 + 180.0 * rip + 95.0 * low)
		b[i] = pop + (low * 1.65 + (mid - low) * 0.42 + sin(phase) * 0.065) * rip
	_contact(b, STRAIN, 0.72)
	return b


static func _gen_tear() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31991
	var b := _buf(2.1)
	var low := 0.0
	var mid := 0.0
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		low += 0.046 * (noise - low)
		mid += 0.48 * (noise - mid)
		var load := (1.0 - smoothstep(0.29, 0.56, t)) * (0.35 + 0.65 * smoothstep(0.0, 0.27, t))
		phase += TAU / RATE * (238.0 + 131.0 * load + 67.0 * low)
		b[i] = (low * 2.2 + (mid - low) * 0.26 + sin(phase) * 0.048 + sin(phase * 1.43) * 0.027) * load
		var u := t - 0.314
		if u > 0.0:
			b[i] += (low * 3.6 + 0.71 * sin(TAU * (38.0 * u - exp(-38.0 * u)))) * exp(-4.9 * u)
			b[i] += sin(TAU * 79.7 * u) * 0.29 * exp(-3.1 * u)
	for event in 32:
		var first := event % 8 == 0
		var start := int((0.104 * (event >> 3) + (0.0 if first else rng.randf_range(0.0, 0.18))) * RATE)
		var f := rng.randf_range(140.0, 280.0) if first else rng.randf_range(413.0, 2190.0)
		var decay := 8.0 if first else rng.randf_range(19.0, 88.0)
		var strength := 0.23 if first else rng.randf_range(0.06, 0.29)
		for i in int(6.0 * RATE / decay):
			var t := float(i) / RATE
			var angle := TAU * f * t
			var ring := sin(angle) + 0.61 * sin(angle * 1.54) + 0.24 * sin(angle * 3.61)
			b[start + i] += strength * (ring * exp(-decay * t) + rng.randf_range(-1.0, 1.0) * exp(-210.0 * t))
	_contact(b, STRAIN, 1.14)
	return b


## Recirculation blower. Whole cycles keep blade tones phase-continuous
## while a short equal-power overlap closes the broadband airflow loop.
static func _gen_cabin() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 62486
	var n := RATE * 3
	var overlap := int(RATE * 0.22)
	var b := PackedFloat32Array()
	b.resize(n + overlap)
	var lo := 0.0
	var hi := 0.0
	var intake := 0.0
	for i in b.size():
		var noise := rng.randf_range(-1.0, 1.0)
		lo += 0.026 * (noise - lo)
		hi += 0.31 * (noise - hi)
		intake += 0.082 * (hi - lo - intake)
		b[i] = 0.64 * intake + 0.15 * (hi - lo)
	for i in n:
		if i < overlap:
			var u := float(i) / overlap
			b[i] = b[n + i] * sqrt(1.0 - u) + b[i] * sqrt(u)
		var t := TAU * i / n
		var shaft := 144.0 * t + 0.16 * sin(t)
		b[i] += 0.043 * sin(shaft) + 0.018 * sin(shaft * 2.0) + 0.011 * sin(shaft * 7.0)
		b[i] += 0.008 * sin(710.0 * t + 0.24 * sin(t * 2.0))
	b.resize(n)
	_lowpass_wrap(b, 1320.0)
	return b
