class_name MpConfig
extends RefCounted
## Shared multiplayer configuration, ship point values, 75v50 squadron templates,
## and designated reserve reinforcement spawn beacons.

enum Mode { FLEET_BATTLE, PLAYER_ONLY }

const DEFAULT_PORT := 24565
const MAX_PLAYERS := 16

# Asymmetric fleet totals: UNN gets 75 ships (15 squadrons) to offset MCRN's
# technological edge vs MCRN's 50 ships (10 squadrons).
const FLEET_TOTAL_MCRN := 50
const FLEET_TOTAL_UNN := 75
const SQUADRON_SIZE := 5

# Active squadron presets: [label, mcrn_active_sq, unn_active_sq]
# Default 4v6 = 20 MCRN (+30 reserves = 50) vs 30 UNN (+45 reserves = 75).
const ACTIVE_PRESETS := [
	["SKIRMISH SCALE  (10v15 ACT · 40/60 RES)", 2, 3],
	["STANDARD FLEET  (20v30 ACT · 30/45 RES)", 4, 6],
	["FULL ARMADA  (50v75 ALL ON FIELD)", 10, 15],
]

const BUDGET_PRESETS := [150, 260, 300, 400, 500, 750]
const FIRST_TO_PRESETS := [1, 2, 3, 5, 7]

const SQUADRON_NAMES := [
	"ALPHA", "BRAVO", "CHARLIE", "DELTA", "ECHO", "FOXTROT", "GOLF", "HOTEL",
	"INDIA", "JULIET", "KILO", "LIMA", "MIKE", "NOVEMBER", "OSCAR", "PAPA",
]

## Balanced point values for Player-Only Point-Buy mode.
const SHIP_POINTS := {
	"corvette": 100,
	"amun_ra": 110,
	"anvil": 115,
	"vesper": 120,
	"heavy_frigate": 125,
	"munroe": 130,
	"morrigan": 135,
	"light_cruiser": 165,
	"calyx": 175,
	"pulsar": 190,
	"scirocco": 230,
	"crucible": 245,
	"nathan_hale": 260,
	"leonidas": 310,
	"proteus": 340,
	"helios": 360,
	"truman": 375,
	"borealis": 395,
	"donnager": 400,
	"magnetar": 650,
}

## Squadron composition templates (5 ships per squadron).
const FLEET_TEMPLATES := {
	"MCRN": [
		["donnager", "morrigan", "morrigan", "corvette", "corvette"],
		["scirocco", "morrigan", "light_cruiser", "heavy_frigate", "heavy_frigate"],
		["scirocco", "light_cruiser", "light_cruiser", "morrigan", "corvette"],
	],
	"UNN": [
		["truman", "munroe", "munroe", "munroe", "munroe"],
		["leonidas", "munroe", "munroe", "amun_ra", "amun_ra"],
		["nathan_hale", "munroe", "munroe", "munroe", "amun_ra"],
	],
	"LACONIA": [
		["magnetar", "pulsar", "pulsar", "pulsar", "pulsar"],
		["proteus", "proteus", "pulsar", "pulsar", "pulsar"],
		["proteus", "pulsar", "pulsar", "pulsar", "pulsar"],
	],
	"JOVIAN": [
		["borealis", "crucible", "crucible", "anvil", "anvil"],
		["crucible", "crucible", "anvil", "anvil", "anvil"],
	],
	"CHORUS": [
		["helios", "calyx", "calyx", "vesper", "vesper"],
		["calyx", "calyx", "vesper", "vesper", "vesper"],
	],
}

## Designated reserve reinforcement spawn beacons per team (world meters).
## Each team has 3 distinct orbital ingress beacons (Rear-Center, Port-Flank, Stbd-Flank).
const RESERVE_BEACONS := {
	0: [
		{"name": "MCRN BEACON ALPHA", "pos": Vector3(0.0, 3200.0, -70000.0)},
		{"name": "MCRN BEACON PORT", "pos": Vector3(-16000.0, 5200.0, -64000.0)},
		{"name": "MCRN BEACON STBD", "pos": Vector3(16000.0, 1200.0, -64000.0)},
	],
	1: [
		{"name": "UNN BEACON ALPHA", "pos": Vector3(0.0, 2600.0, 8000.0)},
		{"name": "UNN BEACON PORT", "pos": Vector3(-16000.0, 4600.0, 2000.0)},
		{"name": "UNN BEACON STBD", "pos": Vector3(16000.0, 600.0, 2000.0)},
	],
}


static func default_lobby_config() -> Dictionary:
	return {
		"mode": Mode.FLEET_BATTLE,
		"active_preset": 1,               # 4 MCRN vs 6 UNN active squadrons (20v30 + 30/45 reserves = 50v75)
		"mcrn_total": FLEET_TOTAL_MCRN,   # 50
		"unn_total": FLEET_TOTAL_UNN,     # 75
		"point_budget": 300,              # Player-Only per-player point budget
		"first_to": 3,                    # Player-Only First-to-X rounds
		"cross_faction": false,           # Player-Only: allow picking either faction's hulls
		"seed": 4242,
	}


static func ship_cost(class_id: String) -> int:
	return int(SHIP_POINTS.get(class_id, 150))


static func default_ship_for_team(faction_id: int, budget: int) -> String:
	var fac := "MCRN" if faction_id == 0 else "UNN"
	var best_id := "corvette" if faction_id == 0 else "amun_ra"
	var best_cost := -1
	for cid in ShipDefs.all_ids():
		var def := ShipDefs.get_def(cid)
		if String(def.faction) != fac:
			continue
		var c := ship_cost(cid)
		if c <= budget and c > best_cost:
			best_cost = c
			best_id = cid
	return best_id


static func can_pick_ship(class_id: String, faction_id: int, budget: int, cross_faction := false) -> bool:
	if not ShipDefs.all_ids().has(class_id):
		return false
	if ship_cost(class_id) > budget:
		return false
	if not cross_faction:
		var def := ShipDefs.get_def(class_id)
		var want_fac := "MCRN" if faction_id == 0 else "UNN"
		if String(def.faction) != want_fac:
			return false
	return true


static func active_squadron_counts(cfg: Dictionary) -> Vector2i:
	var idx := clampi(int(cfg.get("active_preset", 1)), 0, ACTIVE_PRESETS.size() - 1)
	var p: Array = ACTIVE_PRESETS[idx]
	return Vector2i(int(p[1]), int(p[2]))


static func squadron_label(faction_id: int, sq_idx: int) -> String:
	var fac := "MCRN" if faction_id == 0 else "UNN"
	var sname: String = SQUADRON_NAMES[sq_idx % SQUADRON_NAMES.size()]
	if sq_idx >= SQUADRON_NAMES.size():
		sname += "-%d" % (sq_idx / SQUADRON_NAMES.size() + 1)
	return "%s %s SQN" % [fac, sname]


## Deterministically builds the initial active squadron roster slots shown in the
## Fleet Battle lobby so players can claim any individual ship before launch.
static func build_fleet_roster(cfg: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var counts := active_squadron_counts(cfg)
	var slot_id := 1
	for fac_id in 2:
		var fac := "MCRN" if fac_id == 0 else "UNN"
		var n_sq: int = counts.x if fac_id == 0 else counts.y
		var templates: Array = FLEET_TEMPLATES[fac]
		var used_names: Dictionary = {}
		for sq in n_sq:
			var tmpl: Array = templates[sq % templates.size()]
			var sq_name := squadron_label(fac_id, sq)
			for si in tmpl.size():
				var cid: String = String(tmpl[si])
				var def := ShipDefs.get_def(cid)
				var cnt: int = int(used_names.get(cid, 0))
				used_names[cid] = cnt + 1
				out.append({
					"slot_id": slot_id,
					"faction_id": fac_id,
					"squadron_idx": sq,
					"squadron_name": sq_name,
					"slot_in_sq": si,
					"class_id": cid,
					"class_name": String(def.class_name),
					"role": String(def.role),
					"ship_name": ShipDefs.ship_name(def, cnt),
					"owner_peer": 0,
				})
				slot_id += 1
	return out
