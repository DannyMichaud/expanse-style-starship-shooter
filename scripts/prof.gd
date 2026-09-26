class_name Prof
extends RefCounted
## Opt-in CPU section timing (the autotest harness turns it on and prints a
## breakdown every report). A section accumulates its total time, call count
## and longest single call; chain sections with
##   var t := Prof.begin() ... t = Prof.end(&"a", t) ... t = Prof.end(&"b", t)
## With profiling off each call is a single static flag check.

static var enabled := false
static var _acc: Dictionary = {}   # StringName -> [total_us, max_us, calls]


static func begin() -> int:
	return Time.get_ticks_usec() if enabled else 0


## Adds the time since `t0` to `section` and returns now (the next section's start).
static func end(section: StringName, t0: int) -> int:
	if not enabled:
		return 0
	var now := Time.get_ticks_usec()
	add(section, now - t0)
	return now


## Records one call of `section` that took `d` microseconds.
static func add(section: StringName, d: int) -> void:
	var a: Array = _acc.get(section, [])
	if a.is_empty():
		a = [0, 0, 0]
		_acc[section] = a
	a[0] += d
	if d > a[1]:
		a[1] = d
	a[2] += 1


## The sections accumulated since the last take(), cleared.
static func take() -> Dictionary:
	var r := _acc
	_acc = {}
	return r
