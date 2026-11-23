class_name ControlsRef
extends RefCounted
## Single source for the key reference shown in the main menu and the in-game
## help overlay. Keep in sync with Game._setup_input().

const SECTIONS := [
	["FLIGHT  (Newtonian — you keep your velocity until you burn against it)", [
		["Mouse", "Aim — RCS slews the nose toward the aim point"],
		["W", "Main drive burn at the set g"],
		["S", "Flip-and-burn: kill velocity relative to target"],
		["A / D  R / F", "RCS translate left / right, up / down"],
		["Q / E", "Roll"],
		["Shift / Ctrl  (+ / -)", "Raise / lower burn g"],
		["X", "Reset burn to 0.5 g"],
		["J", "Juice — higher g tolerance, slow toxicity"],
		["B", "Brace / strap in — order crew into crash couches (pauses repairs)"],
		["C (hold)", "Free look"],
		["Mouse wheel", "Camera distance"],
	]],
	["WEAPONS", [
		["LMB", "Fire railgun — aim at the yellow lead diamond"],
		["RMB", "Zoom"],
		["Space", "Launch torpedo at target"],
		["G", "Torpedo salvo — a bird from every tube"],
		["T / Y / MMB", "Cycle target / nearest enemy / under crosshair"],
		["V", "PDC mode (Net Auto / Full Auto / Defensive / Manual)"],
		["Z / LMB", "Manual PDC fire (Z in Manual; LMB also fires in Manual)"],
		["H", "PDC network: set crosshair friendly as VIP, or cycle cover policy"],
	]],
	["INFO", [
		["Tab", "X-ray damage view"],
		["M", "Tactical map"],
		["P", "Fleet autopilot — your ship follows fleet orders"],
		["O", "Observer camera — follows the heaviest fighting (T / Y: lock on a ship / follow the action)"],
		["F1", "This help"],
		["F11", "Fullscreen"],
		["Esc", "Pause menu"],
	]],
]


## Flat [key, description] rows for simple lists.
static func rows() -> Array:
	var out: Array = []
	for sec in SECTIONS:
		out.append_array(sec[1])
	return out
