class_name ControlsRef
extends RefCounted
## Single source for the key reference shown in the main menu and the in-game
## help overlay. Keep in sync with Game._setup_input().

const SECTIONS := [
	["ESSENTIAL FLIGHT  (Newtonian — flip to brake)", [
		["Mouse", "Aim — RCS slews the nose toward your cursor"],
		["W", "Main drive burn at your set G-limit"],
		["S (hold)", "Flip-and-burn: match velocity with target"],
		["1–4  /  Shift·Ctrl", "G-limit presets (1g / 3g / Safe / Max) or adjust"],
		["A/D  R/F  Q/E", "RCS strafe left/right, up/down & roll"],
		["J  /  B", "Toggle Juice (high-G drugs) / Brace crew in couches"],
	]],
	["ESSENTIAL WEAPONS & TARGETING", [
		["LMB (hold)", "Fire active weapon (default Railgun; 6/7/8 switches)"],
		["6 / 7 / 8", "Select active LMB weapon (Railgun / Torpedo / Manual PDC)"],
		["F3  /  Alt (hold)", "Open Weapons Config drawer / free cursor for dock clicks"],
		["RMB (hold)", "5x gyro-stabilized zoom optics"],
		["Space  /  G", "Fire single torpedo / launch selected salvo"],
		["T  /  Y  /  MMB", "Cycle target / nearest enemy / lock under crosshair"],
		["V", "PDC mode (Net / Free Fire / Defense / Manual)"],
	]],
	["ADVANCED FLIGHT & FIRE CONTROL", [
		["` or 5  /  X", "Toggle hands-free Cruise Burn / cut burn to safe"],
		["N", "Toggle RCS Evasive Jink (disrupts enemy railgun lead)"],
		["L  /  U", "Railgun aim mode (Assist / Track / Manual) / target area"],
		["K  /  Z (hold)", "Cycle torpedo salvo size / manual PDC strafe"],
		["H  /  I", "PDC Net VIP or policy / lock highest-threat enemy"],
		["C (hold)  /  Wheel", "Free look / camera zoom distance"],
	]],
	["VIEWS & MENUS", [
		["Tab  /  M", "Internal X-Ray schematic / Tactical fleet map"],
		["P  /  O", "Fleet autopilot / Observer camera (T lock, Y action)"],
		["F6", "Live crew camera (arrows select crew, wheel zooms)"],
		["F4", "Multiplayer: Squadron Command Roster"],
		["F1  /  F11  /  Esc", "Controls reference / Fullscreen / Pause menu"],
	]],
]


## Flat [key, description] rows for simple lists.
static func rows() -> Array:
	var out: Array = []
	for sec in SECTIONS:
		out.append_array(sec[1])
	return out
