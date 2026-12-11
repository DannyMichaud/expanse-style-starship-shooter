class_name Sfx
extends Node
## Procedural combat audio. Every sound is synthesized once into an
## AudioStreamWAV (16-bit, 22.05 kHz) and cached statically, so entering a
## battle a second time costs nothing. The palette aims for how The Expanse
## sounds from inside a hull: deep, mechanical, muffled.
##
## One-shots use a small round-robin player pool; the PDC buzz, the torpedo
## klaxon and the drive rumble are seamless loops on dedicated players whose
## volume is faded in _process.

const RATE := 22050
const POOL_SIZE := 20
const FAR_BUS := "SfxFar"
const FAR_DIST := 6000.0
const PEAK := 0.84  # -1.5 dBFS

## Mix level per sound (all samples are peak-normalized at synthesis).
const KIND_DB := {
	"railgun": -2.0, "torpedo_launch": -5.0, "explosion_small": -6.0, "explosion_large": -1.0,
	"hull_hit": 0.0, "hit_confirm": -10.0, "ui_click": -14.0, "ui_toggle": -13.0,
	"ui_lock": -12.0, "ui_warn": -10.5, "pdc_single": -10.0,
	"rcs_burst": -22.0, "hull_groan": -9.5, "torp_ping": -12.0,
	"rail_pen": 1.0, "rail_ricochet": -2.0, "pdc_hull_hit": -10.5,
}
## Max plays per kind per second, to keep dense fights from turning to mud.
const RATE_LIMIT := {
	"railgun": 8, "torpedo_launch": 8, "explosion_small": 12, "explosion_large": 4,
	"hull_hit": 6, "hit_confirm": 6, "ui_click": 20, "ui_toggle": 16,
	"ui_lock": 12, "ui_warn": 8, "pdc_single": 30,
	"rcs_burst": 3, "hull_groan": 2, "torp_ping": 4,
	"rail_pen": 6, "rail_ricochet": 8, "pdc_hull_hit": 16,
}
const LOOP_NAMES := ["pdc_loop", "alarm_loop", "drive_loop", "rcs_loop", "rail_charge_loop", "vent_loop", "heartbeat_loop"]
const LOOP_DB := {
	"pdc_loop": -7.0, "alarm_loop": -13.0, "drive_loop": -9.5,
	"rcs_loop": -28.5, "rail_charge_loop": -15.5, "vent_loop": -19.0, "heartbeat_loop": -9.0,
}
const LOOP_FADE := {
	"pdc_loop": 25.0, "alarm_loop": 10.0, "drive_loop": 3.0,
	"rcs_loop": 8.0, "rail_charge_loop": 6.0, "vent_loop": 2.5, "heartbeat_loop": 3.5,
}

const UI_KINDS := ["ui_click", "ui_toggle", "ui_lock", "ui_warn"]
const ALL_KINDS := [
	"ui_click", "ui_toggle", "ui_lock", "ui_warn",
	"pdc_single", "railgun", "torpedo_launch", "hit_confirm", "rcs_burst", "torp_ping", "pdc_hull_hit",
	"pdc_loop", "alarm_loop", "drive_loop", "rcs_loop", "rail_charge_loop", "vent_loop", "heartbeat_loop",
	"explosion_small", "hull_groan", "rail_ricochet", "rail_pen", "hull_hit", "explosion_large",
]

static var _streams: Dictionary = {}
static var _warm_idx := 0
static var synth_msec := 0

var _pool: Array[AudioStreamPlayer] = []
var _rr := 0
var _recent: Dictionary = {}          # kind -> [window_start_ms, count]
var _loops: Dictionary = {}           # name -> AudioStreamPlayer
var _loop_gain: Dictionary = {}       # name -> current linear gain
var _loop_target: Dictionary = {}     # name -> target linear gain
var _loop_pitch: Dictionary = {}      # name -> pitch_scale


func _ready() -> void:
	# Silent test runs and dedicated servers have no output to drain
	# pending voices on exit. Movie capture can still request a mix.
	if AudioServer.get_driver_name() == "Dummy" and Engine.get_write_movie_path().is_empty():
		set_process(false)
		return
	_ensure_ui_streams()
	_ensure_far_bus()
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
		lp.volume_db = -80.0
		add_child(lp)
		_loops[n] = lp
		_loop_gain[n] = 0.0
		_loop_target[n] = 0.0
		_loop_pitch[n] = 1.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED:
		var paused := what == NOTIFICATION_PAUSED
		for p in _pool:
			p.stream_paused = paused
		for n in _loops:
			_loops[n].stream_paused = paused


func _process(dt: float) -> void:
	for n in _loops:
		var p: AudioStreamPlayer = _loops[n]
		var g: float = _loop_gain[n]
		var tg: float = _loop_target[n]
		g = move_toward(g, tg, LOOP_FADE[n] * dt)
		_loop_gain[n] = g
		if g <= 0.001:
			if p.playing:
				p.stop()
			continue
		if p.stream == null:
			p.stream = _ensure_stream(n)
		var target_db: float = linear_to_db(g) + float(LOOP_DB[n])
		if not p.playing:
			p.volume_db = target_db
			p.pitch_scale = float(_loop_pitch[n])
			p.play()
		elif absf(p.volume_db - target_db) > 0.15:
			p.volume_db = target_db
		var pitch: float = _loop_pitch[n]
		if absf(p.pitch_scale - pitch) > 0.008:
			p.pitch_scale = pitch


# --- Public API --------------------------------------------------------------

func play(kind: String, volume_db := 0.0, pitch := 1.0) -> void:
	_play(kind, volume_db, pitch, &"Master")


func play_at(kind: String, world_pos: Vector3, listener_pos: Vector3, max_dist := 30000.0) -> void:
	var d := world_pos.distance_to(listener_pos)
	if d >= max_dist:
		return
	var gain := 1.0 / (1.0 + pow(d / 2000.0, 1.5))
	gain *= 1.0 - smoothstep(max_dist * 0.7, max_dist, d)
	if gain < 0.003:
		return
	var pitch := lerpf(1.0, 0.8, d / max_dist) * randf_range(0.96, 1.04)
	_play(kind, linear_to_db(gain), pitch, StringName(FAR_BUS) if d > FAR_DIST else &"Master")


func set_pdc_firing(active: bool, intensity := 1.0) -> void:
	_loop_target["pdc_loop"] = clampf(intensity, 0.0, 1.5) if active else 0.0


func set_alarm(active: bool) -> void:
	_loop_target["alarm_loop"] = 1.0 if active else 0.0


func set_drive(throttle: float) -> void:
	var t := clampf(throttle, 0.0, 1.0)
	_loop_target["drive_loop"] = 0.0 if t <= 0.001 else 0.25 + 0.75 * t
	_loop_pitch["drive_loop"] = 0.8 + 0.45 * t


func set_rcs(intensity: float) -> void:
	var v := clampf(intensity, 0.0, 1.0)
	_loop_target["rcs_loop"] = 0.0 if v < 0.05 else v
	_loop_pitch["rcs_loop"] = 0.94 + 0.12 * v


func set_rail_charge(charge_frac: float) -> void:
	if charge_frac < 0.70 or charge_frac >= 0.999:
		_loop_target["rail_charge_loop"] = 0.0
		return
	var u := clampf((charge_frac - 0.70) / 0.30, 0.0, 1.0)
	_loop_target["rail_charge_loop"] = 0.18 + 0.82 * u
	_loop_pitch["rail_charge_loop"] = 0.78 + 0.62 * u


func set_vent(intensity: float) -> void:
	var v := clampf(intensity, 0.0, 1.0)
	_loop_target["vent_loop"] = 0.0 if v < 0.01 else v


func set_heartbeat(stress_frac: float) -> void:
	var v := clampf(stress_frac, 0.0, 1.0)
	_loop_target["heartbeat_loop"] = 0.0 if v < 0.02 else 0.2 + 0.8 * v
	_loop_pitch["heartbeat_loop"] = 0.92 + 0.63 * v


func stop_all() -> void:
	for p in _pool:
		p.stop()
	for n in _loops:
		_loops[n].stop()
		_loop_gain[n] = 0.0
		_loop_target[n] = 0.0


# --- Internals ----------------------------------------------------------------

func _play(kind: String, volume_db: float, pitch: float, bus: StringName) -> void:
	if _pool.is_empty():
		return
	var st: AudioStreamWAV = _streams.get(kind)
	if st == null:
		st = _ensure_stream(kind)
	if st == null:
		push_warning("Sfx: unknown sound '%s'" % kind)
		return
	var now := Time.get_ticks_msec()
	var r: Array = _recent.get(kind, [0, 0])
	if now - int(r[0]) >= 1000:
		r = [now, 0]
	if int(r[1]) >= int(RATE_LIMIT.get(kind, 20)):
		return
	r[1] = int(r[1]) + 1
	_recent[kind] = r
	# Prefer an idle voice; otherwise steal the oldest (round-robin order).
	var p: AudioStreamPlayer = null
	for i in POOL_SIZE:
		var c := _pool[(_rr + i) % POOL_SIZE]
		if not c.playing:
			p = c
			_rr = (_rr + i + 1) % POOL_SIZE
			break
	if p == null:
		p = _pool[_rr]
		_rr = (_rr + 1) % POOL_SIZE
	p.stop()
	p.stream = st
	p.bus = bus
	p.volume_db = volume_db + float(KIND_DB.get(kind, 0.0))
	p.pitch_scale = maxf(pitch, 0.05)
	p.play()


static func _ensure_far_bus() -> void:
	if AudioServer.get_bus_index(FAR_BUS) != -1:
		return
	# Pass explicit positive index: Godot's Web Sample audio driver has a bug in
	# GodotAudio.Bus.addAt(-1) that splices the new bus before Master and breaks routing.
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, FAR_BUS)
	AudioServer.set_bus_send(idx, &"Master")
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = 900.0
	AudioServer.add_bus_effect(idx, lp)


static func has_kind(kind: String) -> bool:
	return KIND_DB.has(kind) or LOOP_DB.has(kind)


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
		"pdc_single": st = _to_stream(_gen_pdc_single())
		"pdc_loop": st = _to_stream(_gen_pdc_loop(), true)
		"railgun": st = _to_stream(_gen_railgun())
		"torpedo_launch": st = _to_stream(_gen_torpedo())
		"explosion_small": st = _to_stream(_gen_explosion_small())
		"explosion_large": st = _to_stream(_gen_explosion_large())
		"hull_hit": st = _to_stream(_gen_hull_hit())
		"hit_confirm": st = _to_stream(_gen_hit_confirm())
		"ui_click": st = _to_stream(_gen_ui_click())
		"ui_toggle": st = _to_stream(_gen_ui_toggle())
		"ui_lock": st = _to_stream(_gen_ui_lock())
		"ui_warn": st = _to_stream(_gen_ui_warn())
		"alarm_loop": st = _to_stream(_gen_alarm(), true)
		"drive_loop": st = _to_stream(_gen_drive(), true)
		"rcs_burst": st = _to_stream(_gen_rcs_burst())
		"rcs_loop": st = _to_stream(_gen_rcs_loop(), true)
		"rail_charge_loop": st = _to_stream(_gen_rail_charge_loop(), true)
		"hull_groan": st = _to_stream(_gen_hull_groan())
		"vent_loop": st = _to_stream(_gen_vent_loop(), true)
		"torp_ping": st = _to_stream(_gen_torp_ping())
		"heartbeat_loop": st = _to_stream(_gen_heartbeat_loop(), true)
		"rail_pen": st = _to_stream(_gen_rail_pen())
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
static func _to_stream(buf: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var n := buf.size()
	var peak := 0.0001
	for v in buf:
		peak = maxf(peak, absf(v))
	var k := PEAK / peak
	if not loop:
		var fin := mini(22, n)          # 1 ms fade-in
		for i in fin:
			buf[i] *= float(i) / fin
		var fout := mini(int(RATE * 0.01), n)  # 10 ms fade-out
		for i in fout:
			buf[n - 1 - i] *= float(i) / fout
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(buf[i] * k, -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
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


static func _gen_pdc_loop() -> PackedFloat32Array:
	# 50 rounds per second; tails wrap around so the loop is seamless.
	var b := _buf(1.0)
	var step := RATE / 50
	for s in 50:
		_add_pdc_shot(b, s * step + randi_range(-12, 12) + 12, randf_range(0.8, 1.0), true)
	# Mechanical hum of the feed (50 whole cycles per loop).
	for i in b.size():
		b[i] += sin(TAU * 50.0 * i / RATE) * 0.08
	_lowpass_wrap(b, 3200.0)
	return b


static func _gen_railgun() -> PackedFloat32Array:
	var b := _buf(1.15)
	var nlp := 0.0
	var blp := 0.0
	var a_hp := _lp_coef(1500.0)
	var a_b := _lp_coef(400.0)
	var ph_c := 0.0
	var ph_t := 0.0
	var ph_w := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var w := randf_range(-1.0, 1.0)
		nlp += a_hp * (w - nlp)
		blp += a_b * (w - blp)
		var v := 0.0
		# Crack: high-passed noise + falling chirp.
		if t < 0.08:
			v += (w - nlp) * exp(-t * 90.0)
			ph_c += TAU * (150.0 + 3500.0 * exp(-t * 60.0)) / RATE
			v += sin(ph_c) * exp(-t * 50.0) * 0.6
		# Thump through the hull.
		ph_t += TAU * (45.0 + 60.0 * exp(-t * 18.0)) / RATE
		v += sin(ph_t) * (1.0 - exp(-t * 400.0)) * exp(-t * 5.0) * 0.9
		v += blp * exp(-t * 9.0) * 1.2
		# Capacitor recharge whine.
		if t > 0.12:
			var u := minf((t - 0.12) / 0.95, 1.0)
			var fw := 700.0 + 2200.0 * pow(u, 0.7)
			ph_w += TAU * fw / RATE
			var env := pow(sin(PI * u), 2.0) * 0.1
			v += (sin(ph_w) + sin(ph_w * 2.0) * 0.25) * env
		b[i] = v
	return b


static func _gen_torpedo() -> PackedFloat32Array:
	var b := _buf(1.1)
	var nlp := 0.0
	var hlp := 0.0
	var hs := 0.0
	var a_n := _lp_coef(300.0)
	var a_h := _lp_coef(1200.0)
	var a_s := _lp_coef(5000.0)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var w := randf_range(-1.0, 1.0)
		nlp += a_n * (w - nlp)
		hlp += a_h * (w - hlp)
		hs += a_s * ((w - hlp) - hs)
		ph += TAU * (55.0 + 25.0 * exp(-t * 10.0)) / RATE
		var v := sin(ph) * exp(-t * 14.0)
		v += nlp * exp(-t * 25.0) * 2.0
		v += sin(TAU * 420.0 * t) * exp(-t * 18.0) * 0.25 + sin(TAU * 1130.0 * t) * exp(-t * 30.0) * 0.12
		# Pneumatic hiss.
		var hiss_env := 0.0
		if t > 0.03:
			hiss_env = minf((t - 0.03) / 0.05, 1.0) * exp(-maxf(t - 0.08, 0.0) * 3.5)
		v += hs * hiss_env * 0.9
		b[i] = v
	return b


static func _gen_explosion_small() -> PackedFloat32Array:
	var b := _buf(1.3)
	var y := 0.0
	var y2 := 0.0
	var ph := 0.0
	var a := _lp_coef(2000.0)
	var inv_r := 1.0 / RATE
	for i in b.size():
		var t := float(i) * inv_r
		if (i & 15) == 0:
			a = _lp_coef(200.0 + 1800.0 * exp(-t * 6.0))
		y += a * (randf_range(-1.0, 1.0) - y)
		y2 += a * (y - y2)
		ph += TAU * (38.0 + 30.0 * exp(-t * 8.0)) * inv_r
		var env := (1.0 - exp(-t * 300.0)) * exp(-t * 3.2)
		b[i] = y2 * env * 2.5 + sin(ph) * exp(-t * 4.0) * 0.7
	return b


static func _gen_explosion_large() -> PackedFloat32Array:
	var b := _buf(3.6)
	var brown := 0.0
	var y := 0.0
	var y2 := 0.0
	var ph := 0.0
	var a := _lp_coef(1020.0)
	var inv_r := 1.0 / RATE
	for i in b.size():
		var t := float(i) * inv_r
		var w := randf_range(-1.0, 1.0)
		# Early crackle.
		if t < 2.5 and randf() < 0.02 * exp(-t * 2.0):
			w += randf_range(-6.0, 6.0)
		brown = brown * 0.985 + w * 0.15
		if (i & 15) == 0:
			a = _lp_coef(120.0 + 900.0 * exp(-t * 2.0))
		y += a * (brown - y)
		y2 += a * (y - y2)
		ph += TAU * (28.0 + 25.0 * exp(-t * 3.0)) * inv_r
		var env := (1.0 - exp(-t * 70.0)) * exp(-t * 1.1)
		b[i] = y2 * env * 2.0 + sin(ph) * (1.0 - exp(-t * 60.0)) * exp(-t * 1.5) * 0.8
	return b


static func _gen_hull_hit() -> PackedFloat32Array:
	var b := _buf(1.8)
	var nlp := 0.0
	var hlp := 0.0
	var a_n := _lp_coef(250.0)
	var a_h := _lp_coef(2000.0)
	var ph := 0.0
	var inv_r := 1.0 / RATE
	const W0 := TAU * 173.0
	const W1 := TAU * 412.0
	const W2 := TAU * 797.0
	const W3 := TAU * 1231.0
	const W4 := TAU * 1789.0
	for i in b.size():
		var t := float(i) * inv_r
		var w := randf_range(-1.0, 1.0)
		nlp += a_n * (w - nlp)
		hlp += a_h * (w - hlp)
		ph += TAU * (48.0 + 40.0 * exp(-t * 20.0)) * inv_r
		var v := sin(ph) * exp(-t * 5.5) * 0.9
		v += nlp * exp(-t * 9.0) * 2.2
		v += (w - hlp) * exp(-t * 120.0) * 0.5
		v += sin(W0 * t) * exp(-t * 3.5) * 0.30
		v += sin(W1 * t) * exp(-t * 5.0) * 0.22
		v += sin(W2 * t) * exp(-t * 7.0) * 0.16
		v += sin(W3 * t) * exp(-t * 9.0) * 0.10
		v += sin(W4 * t) * exp(-t * 12.0) * 0.07
		b[i] = v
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
	for i in n + x:
		brown = brown * 0.99 + randf_range(-1.0, 1.0) * 0.1
		y += a * (brown - y)
		y2 += a * (y - y2)
		noise[i] = y2
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var v := noise[i]
		if i < x:
			var u := float(i) / x
			v = noise[i] * sqrt(u) + noise[n + i] * sqrt(1.0 - u)
		var t := float(i) / RATE
		# Steady deep fusion-drive rumble (no rhythmic wobble).
		b[i] = v * 6.0 + sin(TAU * 38.0 * t) * 0.28 + sin(TAU * 57.0 * t) * 0.10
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


## Seamless muffled dual-thump heartbeat under severe high-g pilot stress.
static func _gen_heartbeat_loop() -> PackedFloat32Array:
	var b := _buf(1.0)
	var ph1 := 0.0
	var ph2 := 0.0
	var y := 0.0
	var a_n := _lp_coef(140.0)
	for i in b.size():
		var t := float(i) / RATE
		var v := 0.0
		if t >= 0.04 and t < 0.24:
			var u := t - 0.04
			ph1 += TAU * (52.0 - 20.0 * minf(u * 8.0, 1.0)) / RATE
			v += sin(ph1) * (1.0 - exp(-u * 120.0)) * exp(-u * 22.0) * 1.0
		if t >= 0.26 and t < 0.48:
			var u2 := t - 0.26
			ph2 += TAU * (62.0 - 24.0 * minf(u2 * 8.0, 1.0)) / RATE
			v += sin(ph2) * (1.0 - exp(-u2 * 130.0)) * exp(-u2 * 26.0) * 0.72
		y += a_n * (randf_range(-1.0, 1.0) - y)
		var rush := exp(-absf(t - 0.18) * 12.0) * 0.25
		b[i] = v + y * rush
	_lowpass_wrap(b, 220.0)
	return b


## Visceral penetrating railgun slug impact: hull punch, metallic shred & spall.
static func _gen_rail_pen() -> PackedFloat32Array:
	var b := _buf(1.45)
	var nlp := 0.0
	var hlp := 0.0
	var a_n := _lp_coef(320.0)
	var a_h := _lp_coef(1800.0)
	var ph := 0.0
	var inv_r := 1.0 / RATE
	const W0 := TAU * 148.0
	const W1 := TAU * 368.0
	const W2 := TAU * 742.0
	const W3 := TAU * 1390.0
	for i in b.size():
		var t := float(i) * inv_r
		var w := randf_range(-1.0, 1.0)
		nlp += a_n * (w - nlp)
		hlp += a_h * (w - hlp)
		ph += TAU * (34.0 + 48.0 * exp(-t * 16.0)) * inv_r
		var v := sin(ph) * (1.0 - exp(-t * 450.0)) * exp(-t * 4.5) * 1.15
		v += nlp * exp(-t * 8.5) * 2.4
		v += (w - hlp) * exp(-t * 55.0) * 0.85
		v += sin(W0 * t) * exp(-t * 3.2) * 0.26
		v += sin(W1 * t) * exp(-t * 4.8) * 0.20
		v += sin(W2 * t) * exp(-t * 7.5) * 0.14
		v += sin(W3 * t) * exp(-t * 11.0) * 0.09
		b[i] = tanh(v * 1.15)
	return b


## Armor non-penetration / ricochet: sharp metallic clang + glancing slug zing.
static func _gen_rail_ricochet() -> PackedFloat32Array:
	var b := _buf(0.95)
	var ph_z := 0.0
	var nlp := 0.0
	var a_n := _lp_coef(900.0)
	var inv_r := 1.0 / RATE
	const W0 := TAU * 468.0
	const W1 := TAU * 912.0
	const W2 := TAU * 1485.0
	const W3 := TAU * 2310.0
	for i in b.size():
		var t := float(i) * inv_r
		var w := randf_range(-1.0, 1.0)
		nlp += a_n * (w - nlp)
		var v := (w - nlp) * exp(-t * 110.0) * 0.75
		v += sin(W0 * t) * exp(-t * 5.5) * 0.34
		v += sin(W1 * t) * exp(-t * 6.8) * 0.26
		v += sin(W2 * t) * exp(-t * 8.5) * 0.18
		v += sin(W3 * t) * exp(-t * 11.5) * 0.11
		# Deflection zing sweeping downward.
		ph_z += TAU * (900.0 + 2100.0 * exp(-t * 5.2)) * inv_r
		v += sin(ph_z) * (1.0 - exp(-t * 180.0)) * exp(-t * 6.5) * 0.38
		b[i] = v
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
