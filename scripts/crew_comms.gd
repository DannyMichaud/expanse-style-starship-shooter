class_name CrewComms
extends RefCounted
## Authentic Expanse bridge & engineering radio callouts driven by CrewSystem
## events and player ship state. Every line is spoken by a living, capable crew
## member at the relevant station and rate-limited so the log stays sharp.

const MIN_RADIO_GAP := 6.5    # minimum seconds between non-critical chatter
const MIN_URGENT_GAP := 3.5   # minimum seconds even between urgent crew callouts

const LINES_DEPRESSURIZE := [
	"%s losing atmosphere — bulkheads slammed, suits holding!",
	"Hull breach in %s! Pressure dropping to vacuum — check your seals!",
	"Decompression in %s! Mag-boots locked, vac-suits green.",
]
const LINES_BREACH_SEALED := [
	"%s breach patched — repressurizing deck.",
	"Bulkhead seal holding in %s, bringing atmo back up.",
	"Breach in %s plugged — atmosphere climbing.",
]
const LINES_SUIT_BREACH := [
	"Suit breach on %s — losing O2! Get a patch on them!",
	"%s's vac-suit is punctured — pressure dropping fast!",
	"Spall tore %s's suit — need a quick-patch now!",
]
const LINES_SUIT_PATCHED := [
	"Got %s's suit sealed — O2 stabilizing.",
	"Patch is holding on %s's vac-suit.",
]
const LINES_HYPOXIA := [
	"%s's O2 is redlining — hypoxia setting in!",
	"Losing %s to hypoxia — need a suit patch on deck!",
]
const LINES_PINNED_HIGH_G := [
	"Can't reach %s under this burn, Captain — drop to float!",
	"Pinned to the deck plates — ease the burn so we can move!",
	"Too many g's to work on deck — give us float, Captain!",
]
const LINES_BLEEDING := [
	"%s's hit bad — heavy bleeding, need med-gel!",
	"Spall caught %s — bleeding out, corpsman up!",
]
const LINES_TRIAGE := [
	"%s's hit bad — applying med-gel, stabilizing.",
	"Got a field dressing on %s — bleeding's stopped.",
	"Stabilizing %s with med-gel, keeping them alive.",
]
const LINES_JUICE_TOXIC := [
	"Juice toxicity climbing — pilot's greying out!",
	"Blood chemistry's redlining — cut the juice before someone strokes out!",
	"Juice overload across the couches — ease off the high-g!",
]
const LINES_BLACKOUT := [
	"%s just blacked out under the burn!",
	"Lost %s to g-LOC — cut thrust!",
]
const LINES_G_TRAUMA := [
	"%s took a hard g-load injury — unbuckled on deck!",
	"Too many g's — %s slammed the bulkhead!",
]
const LINES_STATION_HANDOFF := [
	"Taking over %s — strapped in and online.",
	"I've got %s — consoles green, back in the fight.",
]
const LINES_BRACE_ON := [
	"All hands, strap in — high-g burn!",
	"Crash couches, now! Securing for high-g!",
]
const LINES_BRACE_OFF := [
	"Zero-g clear — damage control back on deck.",
	"Brace cleared — repair teams, back to work.",
]
const LINES_MORALE_LOW := [
	"Stay on your boards! Keep those guns cycling!",
	"Ignore the hull noise — breathe and do your jobs!",
	"We're still in this fight — hold your stations!",
]
const LINES_PILOT_WAKE := [
	"I'm back — helm's mine, Captain.",
	"Back on the stick — clearing the grey-out.",
]

var _cooldowns: Dictionary = {}   # key -> last battle time
var _last_radio := -100.0
var _last_urgent := -100.0
var _prev_brace := false
var _prev_pilot_ko := false
var _init_done := false
var _poll_timer := 0.0


func step(battle: Node, dt: float) -> void:
	var pl: Ship = battle.player
	if pl == null or pl.is_out():
		return
	var cs: Variant = pl.get("crew_sys") if "crew_sys" in pl else null
	if not _init_done:
		_init_done = true
		_prev_brace = _read_brace(pl, cs)
		var pc: CrewMember = pl.stations.get("pilot")
		_prev_pilot_ko = pc != null and pc.unconscious

	# 1. Drain structured CrewSystem events immediately
	if cs != null and cs.has_method("pop_events"):
		var evs: Array = cs.call("pop_events")
		for ev in evs:
			if ev is Dictionary:
				_handle_event(battle, pl, cs, ev)

	# 2. Periodic fallback / continuous ship-state monitors (4 Hz)
	_poll_timer -= dt
	if _poll_timer > 0.0:
		return
	_poll_timer = 0.25
	_poll_state(battle, pl, cs)


func _handle_event(battle: Node, pl: Ship, cs: Variant, ev: Dictionary) -> void:
	var kind: String = str(ev.get("kind", ""))
	var c: CrewMember = ev.get("crew") if ev.get("crew") is CrewMember else null
	var si: int = int(ev.get("section", -1))
	var detail: String = str(ev.get("detail", ""))
	var sec := _sec_name(pl, cs, si)
	var cname := c.title() if c != null else "a crewman"

	match kind:
		"depressurize":
			_speak(battle, pl, "depress_%d" % si, ["engineer", "crew", "captain", "pilot"],
				_pick(LINES_DEPRESSURIZE) % sec, 24.0, true)
		"breach_sealed":
			_speak(battle, pl, "sealed_%d" % si, ["engineer", "crew", "captain"],
				_pick(LINES_BREACH_SEALED) % sec, 20.0, false)
		"suit_breach":
			_speak(battle, pl, "suit_breach", ["crew", "engineer", "captain", "gunner"],
				_pick(LINES_SUIT_BREACH) % cname, 20.0, true, c)
		"suit_patched":
			_speak(battle, pl, "suit_patched", ["crew", "engineer", "captain"],
				_pick(LINES_SUIT_PATCHED) % cname, 20.0, false, c)
		"hypoxia":
			_speak(battle, pl, "hypoxia", ["crew", "captain", "engineer"],
				_pick(LINES_HYPOXIA) % cname, 22.0, true, c)
		"pinned_high_g":
			var target_loc := detail.trim_prefix("To ") if detail.begins_with("To ") else "the work site"
			var line: String = _pick(LINES_PINNED_HIGH_G)
			if line.contains("%s"):
				line = line % target_loc
			var pref := [c.base_role, "engineer", "crew", "captain"] if c != null else ["engineer", "crew", "captain"]
			_speak(battle, pl, "pinned_high_g", pref, line, 24.0, true, null, c)
		"bleeding":
			_speak(battle, pl, "bleeding", ["crew", "engineer", "captain", "gunner"],
				_pick(LINES_BLEEDING) % cname, 22.0, true, c)
		"triage":
			_speak(battle, pl, "triage", ["crew", "engineer", "captain"],
				_pick(LINES_TRIAGE) % cname, 22.0, false, c)
		"juice_toxic":
			_speak(battle, pl, "juice_toxic", ["pilot", "engineer", "captain", "gunner"],
				_pick(LINES_JUICE_TOXIC), 30.0, true)
		"blackout":
			_speak(battle, pl, "blackout", ["captain", "gunner", "engineer", "pilot"],
				_pick(LINES_BLACKOUT) % cname, 20.0, true, c)
		"g_trauma":
			_speak(battle, pl, "g_trauma", ["captain", "engineer", "crew", "gunner"],
				_pick(LINES_G_TRAUMA) % cname, 22.0, true, c)
		"station_handoff":
			var st_title: String = str(ShipDefs.ROLE_TITLE.get(detail, detail if detail != "" else "the station"))
			_speak(battle, pl, "handoff", [c.role if c != null else "captain", "captain"],
				_pick(LINES_STATION_HANDOFF) % st_title, 16.0, false, null, c)
		"brace":
			var on := detail == "on"
			_prev_brace = on
			_speak(battle, pl, "brace_cmd", ["captain", "pilot", "gunner"],
				_pick(LINES_BRACE_ON if on else LINES_BRACE_OFF), 8.0, false)
		"morale_low":
			_speak(battle, pl, "morale_low", ["captain", "gunner", "pilot"],
				_pick(LINES_MORALE_LOW), 38.0, false)


func _poll_state(battle: Node, pl: Ship, cs: Variant) -> void:
	# Standalone brace toggle detection (when CrewSystem is not attached)
	var brace_now := _read_brace(pl, cs)
	if brace_now != _prev_brace:
		_prev_brace = brace_now
		if cs == null:
			_speak(battle, pl, "brace_cmd", ["captain", "pilot", "gunner"],
				_pick(LINES_BRACE_ON if brace_now else LINES_BRACE_OFF), 3.0, true)

	# Pilot recovery from g-LOC blackout
	var pc: CrewMember = pl.stations.get("pilot")
	var ko_now := pc != null and not pc.dead() and pc.unconscious
	if _prev_pilot_ko and not ko_now and pc != null and pc.capable():
		_speak(battle, pl, "pilot_wake", ["pilot"], _pick(LINES_PILOT_WAKE), 12.0, false, null, pc)
	_prev_pilot_ko = ko_now

	# High juice toxicity fallback monitor
	var max_tox := 0.0
	for c in pl.crew:
		if not c.dead():
			max_tox = maxf(max_tox, c.toxicity)
	if max_tox >= 0.72:
		_speak(battle, pl, "juice_toxic", ["pilot", "engineer", "captain"], _pick(LINES_JUICE_TOXIC), 28.0, false)


func _speak(battle: Node, pl: Ship, key: String, preferred: Array, text: String, cooldown: float,
		urgent: bool, exclude: CrewMember = null, prefer_member: CrewMember = null) -> void:
	var t: float = battle.time
	if t - float(_cooldowns.get(key, -1e9)) < cooldown:
		return
	# A routine exchange must not suppress a one-shot emergency.
	if urgent:
		if t - _last_urgent < MIN_URGENT_GAP:
			return
	elif t - _last_radio < MIN_RADIO_GAP:
		return
	var speaker := _pick_speaker(pl, preferred, exclude, prefer_member)
	if speaker == null:
		return
	_cooldowns[key] = t
	_last_radio = t
	if urgent:
		_last_urgent = t
	battle.log_event("%s: \"%s\"" % [speaker.title(), text], 5, null, pl.faction_id)


static func _pick_speaker(pl: Ship, preferred: Array, exclude: CrewMember, prefer_member: CrewMember) -> CrewMember:
	if prefer_member != null and prefer_member != exclude and prefer_member.capable():
		return prefer_member
	for st in preferred:
		if pl.stations.has(st):
			var c: CrewMember = pl.stations[st]
			if c != null and c != exclude and c.capable():
				return c
		for c in pl.crew:
			if c != exclude and c.capable() and (c.role == st or c.base_role == st):
				return c
	# Final fallback: any living, capable crew member aboard
	for c in pl.crew:
		if c != exclude and c.capable():
			return c
	return null


static func _read_brace(pl: Ship, cs: Variant) -> bool:
	if cs != null and "brace_order" in cs:
		return bool(cs.get("brace_order"))
	return bool(pl.get_meta("brace_order", false))


static func _sec_name(pl: Ship, cs: Variant, si: int) -> String:
	if si < 0:
		return "Hull"
	if cs != null and cs.has_method("section_name"):
		return str(cs.call("section_name", si))
	if pl.structure != null and si < pl.structure.layout.sections.size():
		return str(pl.structure.layout.sections[si].name)
	return "Hull"


static func _pick(lines: Array) -> String:
	return str(lines[randi() % lines.size()])
