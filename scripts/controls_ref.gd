class_name ControlsRef
extends RefCounted
## Single source for the key reference shown in the main menu and the in-game
## help overlay. Keep in sync with Game._setup_input().

const SECTIONS := [
	["FLIGHT  (Newtonian — velocity persists until you burn against it)", [
		["Mouse", "Aim — RCS slews the nose toward your cursor"],
		["W", "Main drive burn at set G"],
		["S (hold)", "Flip-and-burn: match velocity relative to target"],
		["1 / 2 / 3 / 4", "G-presets: 1g Cruise / 3g Combat / Safe Max / Full Burn"],
		["`  or  5", "Toggle Cruise Burn (hands-free continuous thrust)"],
		["Shift / Ctrl (+ / -)", "Tap or hold to smoothly raise / lower burn G"],
		["X", "Cut Cruise & Jink, reset burn to safe cruise"],
		["N", "Toggle RCS Evasive Jink (disrupts enemy railgun lead)"],
		["A/D  R/F  Q/E", "RCS translate left/right, up/down & roll"],
		["J / B", "Toggle Juice (high-G drugs) / Brace crew in couches"],
		["C (hold) / Wheel", "Free look / camera zoom distance"],
	]],
	["WEAPONS & TARGETING", [
		["LMB (hold)", "Arm & fire railgun (also fires PDCs in Manual mode)"],
		["L", "Railgun aim mode (Assist / Auto-Track / Manual free-aim)"],
		["RMB (hold)", "5x gyro-stabilized telephoto optic zoom"],
		["Space / G / K", "Launch torpedo / salvo (auto-locks under crosshair) / salvo size"],
		["T / Y / MMB", "Cycle / nearest / lock ship (MMB again: pin hull spot)"],
		["I / Backspace", "Lock highest-threat enemy"],
		["U", "Target area (Reactor/Drive/Wpns/CIC/Bow/Mid/Aft/Joints)"],
		["V / Z (hold)", "Cycle PDC mode (Net / Auto / Def / Manual) / Manual PDC strafe (any mode)"],
		["H", "PDC Net: set crosshair ally as VIP, or cycle cover policy"],
	]],
	["CIC & OVERLAYS", [
		["Tab / M", "Internal X-Ray view / Tactical fleet map"],
		["P / O", "Fleet autopilot / Observer camera (T lock, Y follow action)"],
		["F6", "Live crew camera (arrows select crew, wheel zooms)"],
		["F4", "Multiplayer: Squadron Command Roster (take any AI ship)"],
		["F1 / F11 / Esc", "This help / Fullscreen / Pause menu"],
	]],
]


## Flat [key, description] rows for simple lists.
static func rows() -> Array:
	var out: Array = []
	for sec in SECTIONS:
		out.append_array(sec[1])
	return out
