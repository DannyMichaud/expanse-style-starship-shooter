class_name ShipStructure
extends RefCounted
## A ship's structural integrity, apart from what its components still do:
## the joints holding its hull sections (ShipDefs._section) together. A slug
## through a drive wrecks the drive but leaves the hull in one piece; what
## wrenches a joint apart is a warhead going off near it, or enough rounds
## punched through it. A joint that fails tears its side of the ship away
## from the reactor's section (Ship.break_away). Bracing a damaged joint is
## slow work that never makes it whole again.

## Joint integrity per m² of contact (ShipBuilder._joint), per 100 mm of the
## class's armor: a thin pylon on a lightly built hull goes first.
const HP_PER_M2 := 0.6
const BLAST := 1.0           # warhead damage reaching a joint, per unit blast damage
const BLAST_REACH := 1.45    # the shock carries this much farther through structure than the blast
const INTERNAL_SHOCK := 0.09 # fraction of damage inside a compartment transmitted into its frames
const INTERNAL_REACH := 1.5  # limited by intervening bulkheads
const KINETIC := 0.32        # a slug punching through a joint, per unit slug damage
const KINETIC_REF := 200.0   # round damage below which the hole, and the harm, shrinks (PDC rounds)
const KINETIC_CAP := 0.22    # of a joint's integrity one round can take: no single slug cuts a ship in two
const SURFACE := 0.12        # a round stopped by the plating over one
const SURFACE_REACH := 2.0   # m around a joint that plating hits count
## Bracing a joint is far slower than patching a component back to working
## (ShipModule: ~1% of its hp per s per crew), and never makes it whole.
const REPAIR_RATE := 0.001   # of a joint's integrity braced per s, per repair crew
const REPAIR_CAP := 0.5      # bracing restores a joint to at most this much of it
## Once a joint is down to this much, the hull it would leave torn is built
## ahead of time (ShipBuilder.prefetch_fracture), so it is ready if it goes.
const PREFETCH_AT := 0.78

const CHUNK_ATTACHED := 0
const CHUNK_DETACHED := 2
const CHUNK_DISINTEGRATED := 3
const CHUNK_BOND_K := [0.22, 0.42, 0.72, 1.15]  # appendage, applique, plating, structure


class Joint:
	var index: int           # in layout.joints
	var a: int               # the two sections it holds together
	var b: int
	var region: AABB         # ship space: where the two hulls meet
	var area: float
	var max_hp: float
	var hp: float
	var structural_cap_frac := 1.0
	var eccentricity := Vector3.ZERO
	var _kt_cached := 1.0
	var last_hit_local := Vector3.ZERO
	var last_hit := -100.0
	var prefetched := false

	func _update_kt() -> void:
		var r_j := maxf(sqrt(area) * 0.5, 1.0)
		_kt_cached = 1.0 + 0.45 * (1.0 - structural_cap_frac) + 0.25 * clampf(eccentricity.length() / r_j, 0.0, 1.0)

	func frac() -> float:
		return hp / max_hp

	func repair_cap() -> float:
		return max_hp * structural_cap_frac * REPAIR_CAP

	func needs_repair() -> bool:
		return hp > 0.0 and hp < repair_cap() - 0.01

	func brace(amount: float) -> void:
		hp = minf(repair_cap(), hp + amount)


## One snapshot per internal failure. A section has one parent in the hull
## layout, so the route to it is unique. An unreachable section stays at INF.
class FailurePaths:
	var origin: Vector3
	var travel := PackedFloat64Array()
	var entry: Array[AABB] = []

	func distance_to(section: int, box: AABB) -> float:
		if is_inf(travel[section]):
			return INF
		# Bound travel by both the straight line and the gaps between
		# consecutive contact patches. Broad joints can transmit anywhere
		# along their face without forcing a detour through the centre.
		var region := entry[section]
		var gap := Vector3.ZERO.max(region.position - box.end).max(box.position - region.end)
		return maxf(Ship.aabb_distance(box, origin), travel[section] + gap.length())


var ship: Ship
var layout: Dictionary          # the class's (ShipBuilder._layout)
var joints: Array[Joint] = []   # holding attached sections together, intact or not yet torn
var attached: int               # bitmask of sections still part of the ship
var _powered_mask: int          # bitmask of attached sections connected by intact joints to core (reactor)
var _powered_dirty := true
var _failed: Array[Joint] = []  # torn since the last flush()
var chunk_state := PackedByteArray()
var chunk_wear := PackedFloat32Array()
var chunk_bond := PackedFloat32Array()
var chunk_bond_max := PackedFloat32Array()
var chunk_mask := PackedByteArray()  # 32 bytes (256 bits): 1 = intact
var chunk_ver := 0
var _detached_chunks: Array[int] = []
var _chunk_hit_dir := {}
var _lost_cuts := {}
var _lost_ver := -1
var _lost_by_sec: Array = []
var _lost_sec_bounds: Array[AABB] = []
var _lost_sec_has := PackedByteArray()
var _deck_min := PackedVector3Array()
var _deck_max := PackedVector3Array()
var _deck_centres := PackedVector3Array()
var _deck_sections := PackedInt32Array()
var _box_app_chunk := PackedInt32Array()
var _box_chunks: Array = []
var _ch_lo := PackedVector3Array()
var _ch_hi := PackedVector3Array()
var _ch_norm := PackedVector3Array()
var _ch_kind := PackedInt32Array()
var _ch_sec := PackedInt32Array()
var struct_link_hp := PackedFloat32Array()
var struct_link_max := PackedFloat32Array()
var _struct_dirty := false
var _struct_adj: Array = []   # per chunk id (for CHUNK_STRUCTURE): Array of [neighbor_cid, link_idx]


func _init(p_ship: Ship, p_layout: Dictionary) -> void:
	ship = p_ship
	layout = p_layout
	# All section lookups use the immutable tagged layout even after a separation.
	for tag in layout.tagged:
		var box: AABB = tag[0]
		_deck_min.append(box.position)
		_deck_max.append(box.end)
		_deck_centres.append(box.get_center())
		_deck_sections.append(tag[1])
	attached = (1 << layout.sections.size()) - 1
	var mass_t := float(ship.def.get("mass_t", 1500.0))
	var excess_kt := maxf(0.0, (mass_t - 2500.0) / 1000.0)
	var keel_mult := minf(2.05, 1.0 + 0.13 * pow(excess_kt, 0.42))
	for ji in layout.joints.size():
		var jd: Dictionary = layout.joints[ji]
		var j := Joint.new()
		j.index = ji
		j.a = jd.a
		j.b = jd.b
		j.region = jd.region
		j.area = jd.area
		var sec_str := float(layout.sections[jd.a].strength)
		var raw_hp: float = HP_PER_M2 * float(jd.area) * ship.armor / 100.0 * sec_str * keel_mult
		# Heavy warships have an internal longitudinal box-girder keel & armored sponson
		# mountings even across narrower collar joints (e.g. Truman missile slabs, Leonidas waist).
		var keel_floor := 0.0
		if mass_t > 12000.0:
			var sname := String(layout.sections[jd.a].name).to_lower()
			var is_sub := sname.contains("pod") or sname.contains("nacelle") \
				or sname.contains("slab") or sname.contains("sponson")
			var floor_k := 0.018 if is_sub else 0.055
			keel_floor = mass_t * floor_k * (ship.armor / 100.0)
		j.max_hp = maxf(raw_hp, keel_floor)
		j.hp = j.max_hp
		joints.append(j)
	_powered_dirty = true
	var chunks: Array = layout.get("chunks", [])
	var n_ch := chunks.size()
	_box_app_chunk = layout.get("box_appendage_chunk", PackedInt32Array())
	_box_chunks = layout.get("box_chunks", [])
	_ch_lo.resize(n_ch)
	_ch_hi.resize(n_ch)
	_ch_norm.resize(n_ch)
	_ch_kind.resize(n_ch)
	_ch_sec.resize(n_ch)
	chunk_state.resize(n_ch)
	chunk_state.fill(CHUNK_ATTACHED)
	chunk_wear.resize(n_ch)
	chunk_wear.fill(0.0)
	chunk_bond.resize(n_ch)
	chunk_bond_max.resize(n_ch)
	chunk_mask.resize(32)
	chunk_mask.fill(0)
	for ci in n_ch:
		var ch: Dictionary = chunks[ci]
		var cb: AABB = ch.aabb
		_ch_lo[ci] = cb.position
		_ch_hi[ci] = cb.end
		_ch_norm[ci] = ch.normal
		var kind: int = clampi(int(ch.kind), 0, 3)
		_ch_kind[ci] = kind
		var ch_sec_i: int = int(ch.section)
		_ch_sec[ci] = ch_sec_i
		var sec_str := float(layout.sections[ch_sec_i].strength)
		var min_bond := 140.0 if kind == 0 else (240.0 if kind == 1 else (340.0 if kind == 2 else 520.0))
		# Fastener resistance scales sub-linearly with panel area (perimeter-bound shear),
		# while thick capital armor belts and alien regenerating shells stay super resilient.
		# Internal CHUNK_STRUCTURE relies on covering plating for heavy armor protection;
		# once exposed, its structural frame scales linearly with hull class & keel reinforcement.
		var arm_f := ship.armor / 100.0
		var heavy_arm := arm_f * maxf(1.0, ship.armor / 115.0) * (2.2 if ship.hull_regen > 0.0 else 1.0)
		var bmax := 0.0
		if kind == ShipBuilder.CHUNK_STRUCTURE:
			var struct_arm := arm_f * (2.0 if ship.hull_regen > 0.0 else 1.0)
			var eff_area_s := pow(maxf(float(ch.root_area), 2.0), 0.50) * 1.9
			var keel_b := 1.40 if bool(ch.get("is_keel", false)) else 1.0
			bmax = maxf(min_bond, float(CHUNK_BOND_K[kind]) * eff_area_s * struct_arm * sec_str * keel_b * 16.0)
		else:
			var eff_area := pow(maxf(float(ch.root_area), 2.0), 0.56) * 2.1
			bmax = maxf(min_bond, float(CHUNK_BOND_K[kind]) * eff_area * heavy_arm * sec_str * 16.0)
		chunk_bond_max[ci] = bmax
		chunk_bond[ci] = bmax
		chunk_mask[ci >> 3] = chunk_mask[ci >> 3] | (1 << (ci & 7))
	# Initialize area-weighted 3D structural connectivity graph links.
	var slinks: Array = layout.get("struct_links", [])
	var nl := slinks.size()
	struct_link_hp.resize(nl)
	struct_link_max.resize(nl)
	_struct_adj.resize(n_ch)
	for ci in n_ch:
		_struct_adj[ci] = []
	var arm_f_l := ship.armor / 100.0
	var regen_l := 2.2 if ship.hull_regen > 0.0 else 1.0
	for li in nl:
		var lk: Dictionary = slinks[li]
		var lmax := maxf(260.0, HP_PER_M2 * 0.85 * float(lk.area) * arm_f_l * float(lk.strength) * keel_mult * regen_l)
		struct_link_max[li] = lmax
		struct_link_hp[li] = lmax
		var ca: int = int(lk.a)
		var cb: int = int(lk.b)
		if ca >= 0 and ca < n_ch and cb >= 0 and cb < n_ch:
			(_struct_adj[ca] as Array).append([cb, li])
			(_struct_adj[cb] as Array).append([ca, li])


func broken_up() -> bool:
	return attached != (1 << layout.sections.size()) - 1 or has_lost_chunks()


func has_chunk(ci: int) -> bool:
	return ci >= 0 and ci < chunk_state.size() and chunk_state[ci] == CHUNK_ATTACHED


func is_chunk_disintegrated(ci: int) -> bool:
	return ci >= 0 and ci < chunk_state.size() and chunk_state[ci] == CHUNK_DISINTEGRATED


func has_lost_chunks() -> bool:
	return chunk_ver > 0


func lost_chunk_frac() -> float:
	if chunk_state.is_empty():
		return 0.0
	var lost := 0
	var total := 0
	var chunks: Array = layout.chunks
	for ci in chunk_state.size():
		if has_section(int(chunks[ci].section)):
			total += 1
			if chunk_state[ci] != CHUNK_ATTACHED:
				lost += 1
	return float(lost) / float(maxi(total, 1))


func attached_lost_chunks() -> PackedInt32Array:
	var out := PackedInt32Array()
	var chunks: Array = layout.get("chunks", [])
	var c_struct: PackedInt32Array = layout.get("chunk_struct", PackedInt32Array())
	for ci in chunk_state.size():
		if chunk_state[ci] != CHUNK_ATTACHED and has_section(int(chunks[ci].section)):
			# Skip redundant exterior plating/applique cuts already completely
			# subsumed by their demolished parent CHUNK_STRUCTURE volumetric cut.
			if int(chunks[ci].kind) != ShipBuilder.CHUNK_STRUCTURE and int(chunks[ci].kind) != ShipBuilder.CHUNK_APPENDAGE:
				if ci < c_struct.size():
					var psc := c_struct[ci]
					if psc >= 0 and psc != ci and not has_chunk(psc):
						continue
			out.append(ci)
	return out



## All detached chunks across every section (used to preserve prior wounds on
## departing macro sections and prevent duplicate seam extraction).
func all_lost_chunks() -> PackedInt32Array:
	var out := PackedInt32Array()
	for ci in chunk_state.size():
		if chunk_state[ci] != CHUNK_ATTACHED:
			out.append(ci)
	return out


## Emergent 3D structural chunk-graph connectivity check (no hard-coded break seams!).
## Finds every surviving connected cluster of CHUNK_STRUCTURE blocks no longer
## connected to the reactor core via intact struct_links:
## - Whole disconnected sections fail their incident legacy joints for standard break_away().
## - Partial/mid-section (or spanning) disconnected clusters detach together as ONE
##   cohesive rigid ShipFragment carved right across the actual damaged bay!
func _evaluate_structural_graph() -> Array:
	var struct_ids: PackedInt32Array = layout.get("struct_chunks", PackedInt32Array())
	if struct_ids.size() <= 1:
		return []
	var chunks: Array = layout.chunks
	var alive_set := {}
	for scid in struct_ids:
		if has_chunk(scid) and has_section(int(chunks[scid].section)):
			alive_set[scid] = true
	if alive_set.size() <= 1:
		return []
	# Choose core root chunk: core_chunk if alive, else largest alive block in core section,
	# else largest alive block in the largest connected component.
	var root_sc: int = int(layout.get("core_chunk", -1))
	if not alive_set.has(root_sc):
		root_sc = -1
		var best_v := -1.0
		var core_sec: int = int(layout.core)
		for scid: int in alive_set:
			if int(chunks[scid].section) == core_sec:
				var v := float(chunks[scid].get("vol", 1.0))
				if v > best_v:
					best_v = v
					root_sc = scid
		if root_sc < 0:
			for scid: int in alive_set:
				var v := float(chunks[scid].get("vol", 1.0))
				if v > best_v:
					best_v = v
					root_sc = scid
	if root_sc < 0:
		return []
	# BFS over surviving structural blocks via surviving struct_links.
	var reached := {root_sc: true}
	var q: Array[int] = [root_sc]
	while not q.is_empty():
		var u: int = q.pop_front()
		if u < _struct_adj.size():
			for edge: Array in _struct_adj[u]:
				var v: int = int(edge[0])
				var li: int = int(edge[1])
				if struct_link_hp[li] > 0.0 and alive_set.has(v) and not reached.has(v):
					reached[v] = true
					q.append(v)
	if reached.size() == alive_set.size():
		return []
	# Track which sections still have at least one core-connected structural block.
	var sec_has_reached := {}
	for scid: int in reached:
		sec_has_reached[int(chunks[scid].section)] = true
	# Group all unreachable surviving structural blocks into connected components.
	var visited := {}
	var comps: Array = []
	for scid: int in alive_set:
		if reached.has(scid) or visited.has(scid):
			continue
		var comp := PackedInt32Array()
		var cq: Array[int] = [scid]
		visited[scid] = true
		while not cq.is_empty():
			var u: int = cq.pop_front()
			comp.append(u)
			if u < _struct_adj.size():
				for edge: Array in _struct_adj[u]:
					var v: int = int(edge[0])
					var li: int = int(edge[1])
					if struct_link_hp[li] > 0.0 and alive_set.has(v) and not reached.has(v) and not visited.has(v):
						visited[v] = true
						cq.append(v)
		comps.append(comp)
	var clusters: Array = []
	var struct_children: Dictionary = layout.get("struct_children", {})
	var sec_chunks_arr: Array = layout.section_chunks
	var det_set := {}
	for dci in _detached_chunks:
		det_set[dci] = true
	for comp_v in comps:
		var comp: PackedInt32Array = comp_v
		var touched_secs := {}
		var has_partial_sec := false
		for scid in comp:
			var s_i: int = int(chunks[scid].section)
			touched_secs[s_i] = true
			if sec_has_reached.has(s_i):
				has_partial_sec = true
		# If this component consists ONLY of whole non-core sections (no mid-section cut),
		# fail the legacy joints separating them so whole-section break_away() handles it cleanly.
		if not has_partial_sec and not touched_secs.has(int(layout.core)):
			for s_i: int in touched_secs:
				for j in joints:
					if j.hp > 0.0 and ((j.a == s_i and not touched_secs.has(j.b)) or (j.b == s_i and not touched_secs.has(j.a))):
						j.hp = 0.0
						ship._cmd_jnt_ver += 1
						_powered_dirty = true
						if j not in _failed:
							_failed.append(j)
			continue
		# TRUE JOINTLESS MID-SECTION / SUB-SECTION CLUSTER BREAKUP!
		var all_chunks := PackedInt32Array()
		var all_set := {}
		var sec_mask := 0
		var whole_lost_secs := 0
		var bounds := AABB()
		var first_b := true
		var mass_sum := 0.0
		var com_sum := Vector3.ZERO
		var boxes: Array[AABB] = []
		for scid in comp:
			var sch: Dictionary = chunks[scid]
			var s_i: int = int(sch.section)
			sec_mask |= (1 << s_i)
			var ab: AABB = sch.aabb
			bounds = ab if first_b else bounds.merge(ab)
			first_b = false
			boxes.append(ab)
			var m_s := float(sch.mass_t)
			mass_sum += m_s
			com_sum += (sch.center as Vector3) * m_s
			all_chunks.append(scid)
			all_set[scid] = true
			var kids: PackedInt32Array = struct_children.get(scid, PackedInt32Array())
			for kci in kids:
				if has_chunk(kci) and not all_set.has(kci):
					all_chunks.append(kci)
					all_set[kci] = true
					var km := float(chunks[kci].mass_t)
					mass_sum += km
					com_sum += (chunks[kci].center as Vector3) * km
		for s_i: int in touched_secs:
			if not sec_has_reached.has(s_i) and s_i != int(layout.core):
				whole_lost_secs |= (1 << s_i)
		# Build minimal complementary lost-chunk list for the departing cluster's HullFracture:
		# only include (1) CHUNK_STRUCTURE blocks in `touched_secs` outside `comp`, plus
		# (2) already-lost wounds inside `comp` itself (avoids 100+ redundant child cuts!).
		var comp_lost := PackedInt32Array()
		var c_struct_m: PackedInt32Array = layout.get("chunk_struct", PackedInt32Array())
		for s_i: int in touched_secs:
			for ci: int in sec_chunks_arr[s_i]:
				if all_set.has(ci):
					continue
				var ck := int(chunks[ci].kind)
				if ck == ShipBuilder.CHUNK_STRUCTURE:
					comp_lost.append(ci)
				elif not has_chunk(ci):
					# Prior wound on the departing cluster itself
					var psc := c_struct_m[ci] if ci < c_struct_m.size() else -1
					if psc >= 0 and all_set.has(psc):
						comp_lost.append(ci)
				elif ck == ShipBuilder.CHUNK_APPENDAGE:
					# Exterior appendage outside comp on a partially-split section
					comp_lost.append(ci)
		# Mark every chunk in `all_chunks` detached on the surviving ship, and sever links.
		for ci in all_chunks:
			if has_chunk(ci):
				chunk_state[ci] = CHUNK_DETACHED
				chunk_bond[ci] = 0.0
				chunk_mask[ci >> 3] = chunk_mask[ci >> 3] & ~(1 << (ci & 7))
				chunk_ver += 1
				det_set.erase(ci)
		for scid in comp:
			if scid < _struct_adj.size():
				for edge: Array in _struct_adj[scid]:
					struct_link_hp[int(edge[1])] = 0.0
		var com := com_sum / maxf(mass_sum, 1.0)
		clusters.append({
			"struct_ids": comp,
			"all_chunks": all_chunks,
			"sec_mask": sec_mask,
			"whole_lost_secs": whole_lost_secs,
			"complement_lost": comp_lost,
			"bounds": bounds,
			"com": com,
			"mass_t": maxf(mass_sum, 12.0),
			"boxes": boxes,
		})
	# Remove any chunks absorbed into cohesive clusters from individual TearChunk detonation list.
	if not clusters.is_empty() and not _detached_chunks.is_empty():
		var filtered: Array[int] = []
		for ci in _detached_chunks:
			if det_set.has(ci):
				filtered.append(ci)
		_detached_chunks = filtered
	return clusters


func lost_chunk_mass_attached() -> float:
	var m := 0.0
	var chunks: Array = layout.get("chunks", [])
	for ci in chunk_state.size():
		if chunk_state[ci] != CHUNK_ATTACHED and has_section(int(chunks[ci].section)):
			m += float(chunks[ci].mass_t)
	return m


func is_point_intact(p: Vector3) -> bool:
	var si := section_at(p)
	if not has_section(si):
		return false
	var chunks: Array = layout.get("chunks", [])
	var sec_ch: PackedInt32Array = layout.section_chunks[si]
	for ci in sec_ch:
		if chunk_state[ci] != CHUNK_ATTACHED:
			var ch: Dictionary = chunks[ci]
			if int(ch.kind) != ShipBuilder.CHUNK_APPLIQUE and (ch.aabb as AABB).has_point(p):
				return false
	return true


func _rebuild_lost_index() -> void:
	var nsec: int = layout.section_chunks.size()
	_lost_by_sec.clear()
	_lost_by_sec.resize(nsec)
	_lost_sec_bounds.resize(nsec)
	_lost_sec_has.resize(nsec)
	_lost_sec_has.fill(0)
	var chunks: Array = layout.get("chunks", [])
	for si in nsec:
		var list: Array = []
		var bb := AABB()
		var has_any := false
		for ci: int in layout.section_chunks[si]:
			if chunk_state[ci] == CHUNK_ATTACHED:
				continue
			var ch: Dictionary = chunks[ci]
			if int(ch.kind) == ShipBuilder.CHUNK_APPLIQUE:
				continue
			var cut: Dictionary
			if _lost_cuts.has(ci):
				cut = _lost_cuts[ci]
			else:
				cut = HullFracture.chunk_cut(ship.def, layout, ch, 1.0)
				_lost_cuts[ci] = cut
			var cb: AABB = cut.box
			list.append(cut)
			bb = cb if not has_any else bb.merge(cb)
			has_any = true
		_lost_by_sec[si] = list
		if has_any:
			_lost_sec_bounds[si] = bb
			_lost_sec_has[si] = 1
	_lost_ver = chunk_ver


## Tests whether local point `p` lies inside the actual fracture wound of any
## detached non-applique chunk on its section (never treating intact armor
## outside a detached chunk's cut box as an open void).
func is_point_in_lost_chunk(p: Vector3, orig_box_i := -1, _n := Vector3.ZERO) -> bool:
	if not has_lost_chunks():
		return false
	if _lost_ver != chunk_ver:
		_rebuild_lost_index()
	var si: int = int(layout.box_section[orig_box_i]) if (orig_box_i >= 0 and orig_box_i < layout.box_section.size()) else section_at(p)
	if si < 0 or si >= _lost_sec_has.size() or _lost_sec_has[si] == 0:
		return false
	if not _lost_sec_bounds[si].has_point(p):
		return false
	for cut: Dictionary in _lost_by_sec[si]:
		if (cut.box as AABB).has_point(p) and HullFracture._field_in_box(cut, p) >= -0.08:
			return true
	return false


## 0..1 exposure of a CHUNK_STRUCTURE block based on how much of its covering
## outer armor plating has been torn off (optionally directional from `from_pos`
## so stripping the flank facing an incoming torpedo immediately exposes the
## internal structure beneath it, plus lateral breach exposure from missing neighbors).
func struct_exposure(ci: int, from_pos := Vector3.INF) -> float:
	if ci < 0 or ci >= layout.chunks.size():
		return 1.0
	var ch: Dictionary = layout.chunks[ci]
	var covers: PackedInt32Array = ch.get("cover_chunks", PackedInt32Array())
	var exp_val := 0.0
	if covers.is_empty():
		exp_val = 1.0
	else:
		var tot_a := 0.0
		var alive_a := 0.0
		var dir_tot := 0.0
		var dir_alive := 0.0
		var has_from := from_pos.is_finite()
		var chunks: Array = layout.chunks
		for cci in covers:
			var cch: Dictionary = chunks[cci]
			var a := float(cch.area)
			var is_up := has_chunk(cci)
			tot_a += a
			if is_up:
				alive_a += a
			if has_from:
				var to_src := from_pos - (cch.center as Vector3)
				var facing := (cch.aabb as AABB).grow(4.0).has_point(from_pos)
				if not facing and to_src.length_squared() > 1e-4:
					facing = to_src.normalized().dot(cch.normal as Vector3) > 0.22
				if facing:
					dir_tot += a
					if is_up:
						dir_alive += a
		exp_val = clampf(1.0 - alive_a / maxf(tot_a, 1.0), 0.0, 1.0)
		if dir_tot > 0.0:
			var dir_exp := clampf(1.0 - dir_alive / dir_tot, 0.0, 1.0)
			exp_val = maxf(exp_val, dir_exp)
	if exp_val < 1.0 and ci < _struct_adj.size():
		for edge: Array in _struct_adj[ci]:
			if not has_chunk(int(edge[0])):
				exp_val = minf(1.0, exp_val + 0.50)
				break
	return exp_val


## O(1) lookup from original layout box index + local impact point & normal to chunk_id (-1 if none).
## Prefers intact exterior armor chunks; falls back to exposed CHUNK_STRUCTURE once plating is stripped!
func chunk_at(orig_box_i: int, p: Vector3, n: Vector3) -> int:
	if orig_box_i < 0 or orig_box_i >= _box_chunks.size():
		return -1
	var app_c: int = _box_app_chunk[orig_box_i]
	if app_c >= 0 and has_chunk(app_c):
		return app_c
	var cands: PackedInt32Array = _box_chunks[orig_box_i]
	if cands.is_empty():
		return -1
	var px := p.x
	var py := p.y
	var pz := p.z
	var nx := n.x
	var ny := n.y
	var nz := n.z
	var best_ci := -1
	var best_score := -1e9
	var best_struct := -1
	var best_struct_d2 := INF
	for ci in cands:
		var lo := _ch_lo[ci]
		var hi := _ch_hi[ci]
		var dx := lo.x - px if px < lo.x else (px - hi.x if px > hi.x else 0.0)
		var dy := lo.y - py if py < lo.y else (py - hi.y if py > hi.y else 0.0)
		var dz := lo.z - pz if pz < lo.z else (pz - hi.z if pz > hi.z else 0.0)
		var d2 := dx * dx + dy * dy + dz * dz
		if _ch_kind[ci] == ShipBuilder.CHUNK_STRUCTURE:
			if has_chunk(ci) and d2 < best_struct_d2 and d2 <= 9.0:
				best_struct_d2 = d2
				best_struct = ci
			continue
		if d2 > 6.25:
			continue
		var cn := _ch_norm[ci]
		var nd := nx * cn.x + ny * cn.y + nz * cn.z
		var is_up := has_chunk(ci)
		if is_up and d2 == 0.0 and nd > 0.75 and _ch_kind[ci] == ShipBuilder.CHUNK_PLATING:
			return ci
		var score := nd * 4.0
		if d2 > 0.0:
			score -= sqrt(d2) * 1.5
		if _ch_kind[ci] == ShipBuilder.CHUNK_PLATING:
			score += 0.35
		if is_up:
			score += 3.0
		if score > best_score:
			best_score = score
			best_ci = ci
	if best_ci >= 0 and has_chunk(best_ci):
		return best_ci
	if best_struct >= 0:
		return best_struct
	return best_ci


## Match ShipBuilder.nearest_section, including its overlap and tie
## rules. Travelling crew query every step, so use packed bounds and
## only measure centre distance for candidates still in contention.
func section_at(p: Vector3) -> int:
	var n := _deck_min.size()
	if n == 1:
		return _deck_sections[0]
	var best := INF
	var best_c := INF
	var section := 0
	for i in n:
		var d := p.clamp(_deck_min[i], _deck_max[i]).distance_to(p)
		if d >= best + 1e-4:
			continue
		var c := _deck_centres[i].distance_squared_to(p)
		if d < best - 1e-4 or c < best_c:
			best = d
			best_c = c
			section = _deck_sections[i]
	return section


func has_section(si: int) -> bool:
	return attached & (1 << si) != 0


## True when section `si` is attached AND has an intact structural/power-bus path
## back to the reactor section (`layout.core`). O(1) via cached bitmask.
func is_connected_to_core(si: int) -> bool:
	if si < 0 or (attached & (1 << si)) == 0:
		return false
	if _powered_dirty:
		_rebuild_powered_mask()
	return (_powered_mask & (1 << si)) != 0


func _rebuild_powered_mask() -> void:
	_powered_dirty = false
	var core: int = int(layout.core)
	if (attached & (1 << core)) == 0:
		_powered_mask = 0
		return
	var reached := 1 << core
	var stack: Array[int] = [core]
	while not stack.is_empty():
		var cur: int = stack.pop_back()
		for j in joints:
			if j.hp <= 0.0:
				continue
			var nxt := -1
			if j.a == cur:
				nxt = j.b
			elif j.b == cur:
				nxt = j.a
			if nxt >= 0 and (attached & (1 << nxt)) != 0 and (reached & (1 << nxt)) == 0:
				reached |= 1 << nxt
				stack.append(nxt)
	_powered_mask = reached


# --- Damage -------------------------------------------------------------------

## Snapshot the intact tree before applying this failure, including previous
## cuts awaiting flush(). A seam failing in this event cannot retroactively
## change its propagation according to module or joint iteration order.
func failure_paths(p: Vector3) -> FailurePaths:
	var paths := FailurePaths.new()
	paths.origin = p
	paths.travel.resize(layout.sections.size())
	paths.travel.fill(INF)
	paths.entry.resize(layout.sections.size())
	var start := section_at(p)
	if not has_section(start):
		return paths
	paths.travel[start] = 0.0
	paths.entry[start] = AABB(p, Vector3.ZERO)
	var pending: Array[int] = [start]
	while not pending.is_empty():
		var section: int = pending.pop_back()
		for j in joints:
			if j.hp <= 0.0 or (j.a != section and j.b != section):
				continue
			var other := j.b if j.a == section else j.a
			if is_inf(paths.travel[other]):
				paths.travel[other] = paths.distance_to(section, j.region)
				paths.entry[other] = j.region
				pending.append(other)
	return paths


## Distance to the contact patch, so a blast next to one end of a long
## joint still loads it. Both external and internal hits spend its real HP.
func blast(p: Vector3, radius: float, dmg: float, report: Array, internal := false,
		paths: FailurePaths = null, vaporize_r := 0.0, mag_rupture := false) -> void:
	if internal and paths == null:
		paths = failure_paths(p)
	var reach := radius * (INTERNAL_REACH if internal else BLAST_REACH)
	var armor_atten := 1.0 if internal else clampf(1.0 - ship.armor / 320.0, 0.45, 1.0)
	var ext_shock_mult := 1.0
	if not internal and dmg >= 500.0:
		var arm_r := ship.armor / 100.0
		ext_shock_mult = clampf(1.65 / (1.0 + arm_r * arm_r * (2.5 if ship.hull_regen > 0.0 else 0.72)), 0.25, 1.65)
	var shock := dmg * (INTERNAL_SHOCK if internal else BLAST * armor_atten * ext_shock_mult)
	for j in joints:
		# On the section tree the farther endpoint is entered via this joint.
		var d := maxf(paths.travel[j.a], paths.travel[j.b]) if internal else Ship.aabb_distance(j.region, p)
		if d < reach:
			damage(j, shock * (1.0 - d / reach), report, p)
	# Apply blast shock to the area-weighted 3D structural chunk connectivity links.
	# External blasts (torpedoes/warheads) shred exposed links directly so ships snap
	# cleanly anywhere armor is stripped; internal magazine/reactor blasts only sever
	# links that are already battle-exposed or heavily weakened (never snapping an
	# undamaged capital hull in half from a single fresh magazine pop).
	var slinks: Array = layout.get("struct_links", [])
	var chunks_l: Array = layout.get("chunks", [])
	var g_shear := 1.0 + maxf(0.0, ship.g_load - 3.0) * 0.09
	for li in slinks.size():
		if struct_link_hp[li] <= 0.0:
			continue
		var lk: Dictionary = slinks[li]
		var ca: int = int(lk.a)
		var cb: int = int(lk.b)
		if not has_chunk(ca) or not has_chunk(cb):
			struct_link_hp[li] = 0.0
			continue
		var sa: int = int(chunks_l[ca].section)
		var sb: int = int(chunks_l[cb].section)
		if not has_section(sa) or not has_section(sb):
			struct_link_hp[li] = 0.0
			continue
		var dl := maxf(paths.travel[sa], paths.travel[sb]) if (internal and paths != null) else Ship.aabb_distance(lk.region, p)
		if dl >= reach:
			continue
		var f_l := 1.0 - dl / reach
		var exp_l := maxf(struct_exposure(ca, Vector3.INF if internal else p), struct_exposure(cb, Vector3.INF if internal else p))
		if internal:
			if mag_rupture and exp_l < 0.35 and struct_link_hp[li] > struct_link_max[li] * 0.45:
				continue
			if not mag_rupture and exp_l < 0.35:
				continue
			struct_link_hp[li] = maxf(0.0, struct_link_hp[li] - shock * f_l * (0.25 + 0.65 * exp_l))
		else:
			var mult_l := (0.28 + 1.45 * exp_l) * g_shear
			struct_link_hp[li] = maxf(0.0, struct_link_hp[li] - shock * f_l * mult_l)
		if struct_link_hp[li] <= 0.0:
			_struct_dirty = true
			report.append("Structural failure")
	blast_chunks(p, radius, dmg, report, internal, paths, vaporize_r, mag_rupture)


## A round stopped by the plating at ship-local `p`.
func surface_hit(p: Vector3, dmg: float, report: Array) -> void:
	if joints.is_empty():
		return
	var px := p.x
	var py := p.y
	var pz := p.z
	const R2 := SURFACE_REACH * SURFACE_REACH
	for j in joints:
		var lo := j.region.position
		var hi := j.region.end
		var dx := lo.x - px if px < lo.x else (px - hi.x if px > hi.x else 0.0)
		var dy := lo.y - py if py < lo.y else (py - hi.y if py > hi.y else 0.0)
		var dz := lo.z - pz if pz < lo.z else (pz - hi.z if pz > hi.z else 0.0)
		if dx * dx + dy * dy + dz * dz < R2:
			damage(j, _holed(dmg) * SURFACE, report, p)


## A round of `dmg` punching through joint `j`.
func pierce(j: Joint, dmg: float, report: Array, p := Vector3.ZERO) -> void:
	damage(j, minf(_holed(dmg) * KINETIC, j.max_hp * KINETIC_CAP), report, p)


## Round damage as it tells on structure: a 40 mm hole hardly weakens a
## frame, a slug's tears a breach through it.
static func _holed(dmg: float) -> float:
	return dmg * minf(1.0, sqrt(dmg / KINETIC_REF))


## Joints on the line from ship-local `p` along `dir`, as DamageModel path
## items: [entry distance, 2, Joint, span inside].
func path_items(p: Vector3, dir: Vector3, items: Array) -> void:
	for j in joints:
		var iv := Ship.ray_aabb(p, dir, j.region)
		if iv.y > 0.0:
			items.append([iv.x, 2, j, iv.y - iv.x])


func damage(j: Joint, amount: float, report: Array, hit_local := Vector3.ZERO) -> void:
	if j.hp <= 0.0 or amount <= 0.0:
		return
	j.last_hit = ship.battle.time
	if hit_local != Vector3.ZERO:
		j.last_hit_local = hit_local
	j.hp = maxf(0.0, j.hp - amount * j._kt_cached)
	ship._cmd_jnt_ver += 1
	ship._dmg_dyn_dirty = true
	if not j.prefetched and j.hp < j.max_hp * PREFETCH_AT:
		j.prefetched = true
		ShipBuilder.prefetch_fracture(ship.def, _split(j))
	if j.hp <= 0.0:
		_powered_dirty = true
		_failed.append(j)
		if not is_same(report, DamageModel._EMPTY_REPORT):
			report.append("Structural failure")


func wear_chunk(ci: int, delta_mm: float) -> void:
	if not has_chunk(ci) or delta_mm <= 0.0:
		return
	chunk_wear[ci] = minf(ship.armor, chunk_wear[ci] + delta_mm)
	ship._dmg_dyn_dirty = true


## Applies structural fastener shear to chunk `ci`, queuing detachment and
## running semi-monocoque joint coupling + weakened-neighbor BFS cascade.
## Extreme overkill or `vaporize` disintegrates the chunk into molten slag.
func damage_chunk(ci: int, amount: float, report: Array, hit_dir := Vector3.ZERO,
		bypass_threshold := false, vaporize := false) -> void:
	if not has_chunk(ci) or amount <= 0.0:
		return
	if not has_section(_ch_sec[ci]):
		return
	var bmax := chunk_bond_max[ci]
	var effective := amount
	if not bypass_threshold and _ch_kind[ci] == ShipBuilder.CHUNK_PLATING and chunk_wear[ci] < ship.armor * 0.50:
		var tau := bmax * 0.14
		effective = maxf(0.0, amount - tau)
		if effective <= 0.0:
			return
	var disintegrate := vaporize
	var nb := maxf(0.0, chunk_bond[ci] - effective)
	chunk_bond[ci] = nb
	ship._dmg_dyn_dirty = true
	if nb > 0.0:
		return
	_detach_chunk_single(ci, hit_dir, report, disintegrate)
	_cascade_neighbor_chunks([ci], hit_dir, report, 2)


func _detach_chunk_single(ci: int, hit_dir: Vector3, report: Array, disintegrate := false) -> void:
	if not has_chunk(ci):
		return
	var ch: Dictionary = layout.chunks[ci]
	chunk_state[ci] = CHUNK_DISINTEGRATED if disintegrate else CHUNK_DETACHED
	chunk_bond[ci] = 0.0
	chunk_mask[ci >> 3] = chunk_mask[ci >> 3] & ~(1 << (ci & 7))
	chunk_ver += 1
	_detached_chunks.append(ci)
	if hit_dir != Vector3.ZERO:
		_chunk_hit_dir[ci] = hit_dir
	var is_struct := int(ch.kind) == ShipBuilder.CHUNK_STRUCTURE
	if disintegrate:
		report.append("Hull section vaporized")
	elif is_struct:
		report.append("Internal structure collapsed")
	elif int(ch.kind) == ShipBuilder.CHUNK_APPENDAGE:
		report.append("Hull appendage sheared")
	else:
		report.append("Hull plating torn away")
	if is_struct:
		_struct_dirty = true
		# Sever all structural links incident to this destroyed structural block.
		if ci < _struct_adj.size():
			for edge: Array in _struct_adj[ci]:
				struct_link_hp[int(edge[1])] = 0.0
		# Strip any orphaned exterior chunks riding directly on this demolished structural block.
		var kids: PackedInt32Array = layout.get("struct_children", {}).get(ci, PackedInt32Array())
		for kci in kids:
			if has_chunk(kci):
				_detach_chunk_single(kci, hit_dir, report, disintegrate)
	_apply_chunk_joint_weakening(ci, report, true)


## Semi-monocoque coupling: missing plating near a joint reduces its capacity and
## shifts its neutral axis. Shared by authoritative, remote, and late-join paths.
func _apply_chunk_joint_weakening(ci: int, report: Array, trigger_fail: bool) -> void:
	var ch: Dictionary = layout.chunks[ci]
	var jw: Dictionary = ch.joint_weights
	for ji: int in jw:
		var alpha: float = float(jw[ji])
		for j in joints:
			if j.index != ji or j.hp <= 0.0:
				continue
			j.structural_cap_frac = maxf(0.68, j.structural_cap_frac - alpha * 0.55)
			j.eccentricity -= ((ch.center as Vector3) - j.region.get_center()) * alpha
			j._update_kt()
			var cap_hp := j.max_hp * j.structural_cap_frac
			if cap_hp < j.hp:
				j.hp = maxf(0.0, cap_hp)
				ship._cmd_jnt_ver += 1
				ship._dmg_dyn_dirty = true
			if trigger_fail:
				if not j.prefetched and j.hp < j.max_hp * PREFETCH_AT:
					j.prefetched = true
					ShipBuilder.prefetch_fracture(ship.def, _split(j))
				if j.hp <= 0.0:
					_powered_dirty = true
					_failed.append(j)
					report.append("Structural failure")
	if trigger_fail and int(ch.kind) == ShipBuilder.CHUNK_PLATING:
		_check_severed_chunk_joints(int(ch.section), report)


## Fails joints incident to a non-core section whose entire structural plating
## hull has been 100% stripped/vaporized (`0/N` plating chunks surviving, N >= 6)
## and whose joints have already taken structural strain, so separated ship
## halves never float rigidly across an obliterated middle section.
func _check_severed_chunk_joints(csec: int, report: Array) -> void:
	if csec == int(layout.core):
		return
	var chunks: Array = layout.get("chunks", [])
	var sec_ch: PackedInt32Array = layout.section_chunks[csec] if csec >= 0 and csec < layout.section_chunks.size() else PackedInt32Array()
	var sec_tot_pl := 0
	var sec_alive_pl := 0
	for cid in sec_ch:
		if int(chunks[cid].kind) == ShipBuilder.CHUNK_PLATING:
			sec_tot_pl += 1
			if has_chunk(cid):
				sec_alive_pl += 1
	if sec_tot_pl < 6 or sec_alive_pl > 0:
		return
	for j in joints:
		if j.hp <= 0.0 or (j.a != csec and j.b != csec):
			continue
		j.hp = 0.0
		ship._cmd_jnt_ver += 1
		_powered_dirty = true
		if j not in _failed:
			_failed.append(j)
		report.append("Structural failure")


## Bounded BFS tear propagation: detaching a chunk transfers shear into
## adjacent already-weakened chunks so battle-scarred hulls rip open organically.
func _cascade_neighbor_chunks(seeds: Array, hit_dir: Vector3, report: Array, max_hops: int) -> void:
	var chunks: Array = layout.chunks
	var queue: Array = []
	for s in seeds:
		queue.append([int(s), 0])
	while not queue.is_empty():
		var item: Array = queue.pop_front()
		var u: int = item[0]
		var hop: int = item[1]
		if hop >= max_hops:
			continue
		var u_sec: int = int(chunks[u].section)
		var nbs: PackedInt32Array = chunks[u].neighbors
		var decay := pow(0.38, float(hop + 1))
		for v in nbs:
			if not has_chunk(v):
				continue
			var vch: Dictionary = chunks[v]
			if int(vch.kind) == ShipBuilder.CHUNK_STRUCTURE:
				continue
			if int(vch.section) != u_sec or not has_section(int(vch.section)):
				continue
			var load_v := decay * chunk_bond_max[v] * 0.72
			chunk_bond[v] = maxf(0.0, chunk_bond[v] - load_v)
			if chunk_bond[v] <= 0.0:
				_detach_chunk_single(v, hit_dir, report)
				queue.append([v, hop + 1])


## Directional warhead / internal explosion loads across nearby hull chunks.
## Chunks caught inside `vaporize_r` (or overwhelmed by raw blast energy) completely
## disintegrate into molten slag instead of separating as intact plates.
func blast_chunks(p: Vector3, radius: float, dmg: float, report: Array, internal := false,
		paths: FailurePaths = null, vaporize_r := 0.0, mag_rupture := false) -> void:
	var chunks: Array = layout.get("chunks", [])
	if chunks.is_empty() or radius <= 0.0 or dmg <= 0.0:
		return
	var reach := radius * (1.10 if mag_rupture else (0.95 if internal else 1.05))
	var eff_vap := minf(vaporize_r, radius * 0.55) if internal else vaporize_r
	var orig_sec := section_at(p)
	var mag_blown := 0
	for ci in chunks.size():
		if not has_chunk(ci):
			continue
		var ch: Dictionary = chunks[ci]
		var si: int = ch.section
		if not has_section(si):
			continue
		if internal and paths != null and paths.travel[si] >= reach:
			continue
		var d: float = paths.distance_to(si, ch.aabb) if (internal and paths != null) else Ship.aabb_distance(ch.aabb, p)
		if d >= reach:
			continue
		var falloff := 1.0 - d / reach
		var dir_out := ((ch.center as Vector3) - p)
		var out_n := dir_out.normalized() if dir_out.length_squared() > 1e-4 else (ch.normal as Vector3)
		var in_vap := eff_vap > 0.0 and d < eff_vap
		if int(ch.kind) == ShipBuilder.CHUNK_STRUCTURE:
			if internal:
				# Internal compartment blasts only collapse structural blocks that are already
				# heavily exposed by battle damage (reactor vaporization handles total annihilation).
				var exp_i := struct_exposure(ci)
				if not mag_rupture and exp_i >= 0.55:
					damage_chunk(ci, dmg * falloff * falloff * 0.25 * exp_i, report, out_n, true, false)
			else:
				# Exposed internal structure takes devastating unshielded blast energy so
				# follow-up torpedoes carve giant jagged craters right through the hull!
				var exp_e := struct_exposure(ci, p)
				var heavy_w := dmg >= 500.0
				var f_s := pow(falloff, 1.25) if heavy_w else falloff * falloff
				var exp_mult := lerpf(0.16, 2.25 if heavy_w else 1.35, exp_e)
				var load_s := dmg * f_s * exp_mult
				var overkill_s := (in_vap and exp_e >= 0.35) or (exp_e >= 0.45 and load_s >= chunk_bond_max[ci] * 0.85 and d < radius * 0.48)
				damage_chunk(ci, load_s, report, out_n, exp_e >= 0.25 or heavy_w, overkill_s)
			continue
		if in_vap:
			damage_chunk(ci, maxf(chunk_bond_max[ci] * 2.0, dmg), report, out_n, true, true)
			continue
		if internal:
			if mag_rupture and si == orig_sec and int(ch.kind) == ShipBuilder.CHUNK_PLATING and mag_blown < 6:
				# Catastrophic magazine cook-off/detonation physically blows out plating
				# panels over the magazine bay into a jagged crater with flying plates!
				var has_rider := false
				for pci in ship._pdc_chunk:
					if pci == ci:
						has_rider = true
						break
				if not has_rider:
					for rci in ship._rail_chunk:
						if rci == ci:
							has_rider = true
							break
				var load_m := maxf(dmg * falloff * 0.85, chunk_bond_max[ci] * (1.15 if (not has_rider and d < reach * 0.65) else 0.45))
				if not has_rider and load_m >= chunk_bond_max[ci]:
					mag_blown += 1
				damage_chunk(ci, load_m, report, out_n, not has_rider, false)
				continue
			# Outward internal blast tension fails plating fasteners without tearing distant appendages.
			if int(ch.kind) == ShipBuilder.CHUNK_APPENDAGE and d > radius * 0.4:
				continue
			var load_i := dmg * falloff * falloff * 1.35 * 0.30
			damage_chunk(ci, load_i, report, out_n, false, false)
		else:
			var facing := 1.0 if (ch.aabb as AABB).grow(0.35).has_point(p) else maxf(0.0, -out_n.dot(ch.normal))
			var heavy_warhead := dmg >= 500.0
			var f_e := pow(falloff, 1.35) if heavy_warhead else falloff * falloff
			var load_e := dmg * f_e * (0.35 + 0.65 * facing if heavy_warhead else 0.22 + 0.78 * facing)
			wear_chunk(ci, load_e * (0.04 if ship.hull_regen > 0.0 else (0.09 if heavy_warhead else 0.04)))
			var overkill := (load_e >= chunk_bond_max[ci] * (0.90 if heavy_warhead else 1.65)) and d < radius * (0.38 if heavy_warhead else 0.42)
			var bypass := (heavy_warhead and ship.hull_regen <= 0.0) or int(ch.kind) != ShipBuilder.CHUNK_PLATING
			damage_chunk(ci, load_e * (1.45 if heavy_warhead else 0.72), report, out_n, bypass, overkill)


## Kinetic round interaction with struck hull chunk `ci`:
## - Appendages shear under heavy slugs
## - Oblique grazing hits gouge sideways
## - Sustained PDC raking delaminates plating once wear exceeds 65%
## - Degraded plates and superweapons knock slabs loose cleanly.
func kinetic_chunk(ci: int, dmg: float, cos_i: float, report: Array, hit_dir := Vector3.ZERO,
		superweapon := false, hits := 1) -> void:
	if not has_chunk(ci) or dmg <= 0.0 or hits <= 0:
		return
	var kind: int = _ch_kind[ci]
	var w_frac := chunk_wear[ci] / maxf(ship.armor, 1.0)
	if superweapon:
		damage_chunk(ci, chunk_bond_max[ci] * 1.5, report, hit_dir, true)
		return
	if kind == ShipBuilder.CHUNK_STRUCTURE:
		var exp_k := struct_exposure(ci)
		if dmg >= KINETIC_REF * 0.65 or exp_k >= 0.35:
			var kmult := (1.35 if dmg >= KINETIC_REF else 0.75) * (0.35 + 1.15 * exp_k)
			damage_chunk(ci, _holed(dmg) * kmult * float(hits), report, hit_dir, true)
		return
	if kind == ShipBuilder.CHUNK_APPENDAGE:
		damage_chunk(ci, _holed(dmg) * 1.45 * float(hits), report, hit_dir, true)
		return
	# Sustained PDC / light fire delamination once plating is chewed > 65%.
	if dmg < KINETIC_REF * 0.65:
		if w_frac > 0.65:
			var si_c: int = _ch_sec[ci]
			if not has_section(si_c):
				return
			var over := (w_frac - 0.65) / 0.35
			var pr := ship.crew_sys.section_pressure[si_c] if ship.crew_sys != null else 0.0
			var delam := dmg * 2.8 * over * over * (1.0 + 0.8 * pr + 0.12 * ship.g_load) * float(hits)
			var nbond := maxf(0.0, chunk_bond[ci] - delam)
			chunk_bond[ci] = nbond
			ship._dmg_dyn_dirty = true
			if nbond <= 0.0:
				var norm_c := _ch_norm[ci]
				_detach_chunk_single(ci, norm_c, report, false)
				_cascade_neighbor_chunks([ci], norm_c, report, 2)
		return
	# Heavy slug grazing gouge or knockout on an already-degraded plate.
	if cos_i < 0.45:
		damage_chunk(ci, _holed(dmg) * (0.55 / maxf(cos_i, 0.25)) * float(hits), report, hit_dir, kind == ShipBuilder.CHUNK_APPLIQUE)
	elif w_frac > 0.55 or chunk_bond[ci] < chunk_bond_max[ci] * 0.35:
		damage_chunk(ci, _holed(dmg) * 0.95 * float(hits), report, hit_dir, true)


## Exit-side debris-cone blowout when a railgun slug smashes through internal modules.
func exit_blowout_chunk(ci: int, dmg: float, spent_frac: float, pressure: float, report: Array,
		hit_dir := Vector3.ZERO) -> void:
	if not has_chunk(ci) or dmg <= 0.0 or spent_frac < 0.12:
		return
	var load_exit := _holed(dmg) * (0.30 + 1.15 * clampf(spent_frac, 0.0, 1.0)) * (1.0 + 0.5 * pressure)
	damage_chunk(ci, load_exit, report, hit_dir, true)


## Collision scrape / crush shear from WreckCollisions.
func collision_chunks(local_p: Vector3, patch_r: float, shear_load: float, report: Array,
		scrape_dir := Vector3.ZERO) -> void:
	var chunks: Array = layout.get("chunks", [])
	if chunks.is_empty() or shear_load <= 0.0:
		return
	var zone := AABB(local_p, Vector3.ZERO).grow(maxf(patch_r, 1.5))
	for ci in chunks.size():
		if not has_chunk(ci):
			continue
		var ch: Dictionary = chunks[ci]
		if not has_section(int(ch.section)) or not zone.intersects(ch.aabb):
			continue
		var d := Ship.aabb_distance(ch.aabb, local_p)
		var f := clampf(1.0 - d / maxf(patch_r, 1.5), 0.15, 1.0)
		damage_chunk(ci, shear_load * f, report, scrape_dir, true)


## Tears away whatever joints failed, any emergent severed structural clusters,
## AND any standalone chunks detached since the last call.
func flush(motion := {}, flare := {}, release := {}, seam_chunks := PackedInt32Array(),
		break_seed := 0, remote_hit_dirs := {}) -> void:
	var clusters: Array = []
	if _struct_dirty and not ship.net_remote:
		_struct_dirty = false
		clusters = _evaluate_structural_graph()
	var has_joints := not _failed.is_empty()
	var has_chunks := not _detached_chunks.is_empty()
	var has_clusters := not clusters.is_empty()
	if not has_joints and not has_chunks and not has_clusters:
		return
	ship._dmg_dyn_dirty = true
	var detached_now := PackedInt32Array(_detached_chunks)
	var hit_dirs := _chunk_hit_dir.duplicate()
	for k in remote_hit_dirs:
		hit_dirs[int(k)] = remote_hit_dirs[k]
	_detached_chunks.clear()
	_chunk_hit_dir.clear()
	if has_clusters:
		ship.break_clusters(clusters, hit_dirs, break_seed)
		# Re-check whether cluster detachment triggered any whole-section joint failures
		has_joints = not _failed.is_empty()
	if not has_joints:
		if not detached_now.is_empty():
			ship.break_chunks(detached_now, hit_dirs, release, break_seed)
		return
	var torn := _failed.duplicate()
	_failed.clear()
	# Pull in weakened seam-bordering chunks on joint rupture (or apply remote seam_chunks).
	var extra_seam := PackedInt32Array()
	if not seam_chunks.is_empty():
		for ci in seam_chunks:
			if has_chunk(ci):
				chunk_state[ci] = CHUNK_DETACHED
				chunk_bond[ci] = 0.0
				chunk_mask[ci >> 3] = chunk_mask[ci >> 3] & ~(1 << (ci & 7))
				chunk_ver += 1
				_apply_chunk_joint_weakening(ci, [], false)
				extra_seam.append(ci)
	elif not ship.net_remote:
		extra_seam = _collect_seam_cascade_chunks(torn)
		if not _failed.is_empty():
			for fj in _failed:
				if fj not in torn:
					torn.append(fj)
			_failed.clear()
	for ci in detached_now:
		if ci not in extra_seam:
			extra_seam.append(ci)
	# Snapshot all chunks lost BEFORE section mask changes so departing sections
	# preserve existing wounds and seam extraction never duplicates detached chunks.
	var prior_lost := all_lost_chunks()
	var parts := _split()
	var keep := parts[0]
	var lost := attached & ~keep
	if lost == 0:
		if not extra_seam.is_empty():
			ship.break_chunks(extra_seam, hit_dirs, release, break_seed)
		return
	var groups: Array[int] = parts.slice(1)
	attached = keep
	_powered_dirty = true
	var left: Array[Joint] = []
	for j in joints:
		if has_section(j.a) and has_section(j.b):
			left.append(j)
	joints = left
	ship.break_away(groups, torn, motion, flare, release, extra_seam, break_seed, prior_lost, hit_dirs)


## Finds already-weakened hull chunks adjacent to failing joints so battle-worn
## flanks tear away extra real chunks alongside the seam band.
func _collect_seam_cascade_chunks(torn: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var jcs: Array = layout.get("joint_chunks", [])
	var affected_secs := {}
	for j: Joint in torn:
		if j.index < 0 or j.index >= jcs.size():
			continue
		var entry: Dictionary = jcs[j.index]
		for list: PackedInt32Array in [entry.a, entry.b]:
			for ci in list:
				if not has_chunk(ci):
					continue
				if chunk_bond[ci] < chunk_bond_max[ci] * 0.65:
					chunk_state[ci] = CHUNK_DETACHED
					chunk_bond[ci] = 0.0
					chunk_mask[ci >> 3] = chunk_mask[ci >> 3] & ~(1 << (ci & 7))
					chunk_ver += 1
					_apply_chunk_joint_weakening(ci, [], false)
					affected_secs[int(layout.chunks[ci].section)] = true
					out.append(ci)
	for asec: int in affected_secs:
		_check_severed_chunk_joints(asec, [])
	return out



## Reuse the section removal path on clients so the module and crew indices
## used by the next telemetry packet still match. Late joins only need the
## surviving hull. Live events include the motion of each detached piece.
func apply_remote_break(keep: int, motion: Dictionary, flare := {}, release := {},
		seam_chunks := PackedInt32Array(), break_seed := 0, hit_locals := {}, hit_dirs := {}) -> void:
	var lost := attached & ~keep
	if lost == 0 or not ship.net_remote:
		return
	# First check for pure vaporization (sections absent from both `keep` and all
	# `motion` groups) regardless of whether the reactor core survived!
	var motion_union := 0
	var m_groups: Array[int] = []
	for gm: int in motion:
		var gmask := gm & attached & ~keep
		if gmask != 0:
			m_groups.append(gmask)
			motion_union |= gmask
	var pure_vap := attached & ~(keep | motion_union)
	if keep == 0 or ((keep & (1 << int(layout.core))) == 0 and m_groups.is_empty()):
		ship.apply_remote_vaporized_mask(keep)
		return
	if pure_vap != 0:
		ship.apply_remote_vaporized_mask(attached & ~pure_vap)
		if m_groups.is_empty():
			return
		var prior_lost_v := all_lost_chunks()
		attached = keep
		_powered_dirty = true
		_failed.clear()
		var left_jv: Array[Joint] = []
		for j in joints:
			if has_section(j.a) and has_section(j.b):
				left_jv.append(j)
		joints = left_jv
		ship.break_away(m_groups, [], motion, flare, release, seam_chunks, break_seed, prior_lost_v, hit_dirs)
		return
	if (keep & (1 << int(layout.core))) == 0:
		var prior_lost_c := all_lost_chunks()
		attached = keep
		_powered_dirty = true
		_failed.clear()
		var left_jc: Array[Joint] = []
		for j in joints:
			if has_section(j.a) and has_section(j.b):
				left_jc.append(j)
		joints = left_jc
		ship.break_away(m_groups, [], motion, flare, release, seam_chunks, break_seed, prior_lost_c, hit_dirs)
		return
	for j in joints:
		var a := 1 << j.a
		var b := 1 << j.b
		if (a | b) & lost == 0:
			continue
		var separated := (keep & a != 0) != (keep & b != 0)
		for mask: int in motion:
			if (mask & a != 0) != (mask & b != 0):
				separated = true
				break
		if separated:
			j.hp = 0.0
			ship._cmd_jnt_ver += 1
			if hit_locals.has(j.index):
				j.last_hit_local = hit_locals[j.index]
			_failed.append(j)
	flush(motion, flare, release, seam_chunks, break_seed, hit_dirs)


func apply_remote_chunks(chunks_lost: PackedInt32Array, break_seed: int, release := {}, hit_dirs := {}) -> void:
	if not ship.net_remote or chunks_lost.is_empty():
		return
	var newly := PackedInt32Array()
	for ci in chunks_lost:
		if has_chunk(ci):
			chunk_state[ci] = CHUNK_DETACHED
			chunk_bond[ci] = 0.0
			chunk_mask[ci >> 3] = chunk_mask[ci >> 3] & ~(1 << (ci & 7))
			chunk_ver += 1
			_apply_chunk_joint_weakening(ci, [], false)
			newly.append(ci)
	if not newly.is_empty():
		ship.break_chunks(newly, hit_dirs, release, break_seed)


## Late-join snapshot application: strips already-missing chunks without spawning old debris.
func apply_chunk_mask_silent(mask_bytes: PackedByteArray) -> void:
	if mask_bytes.size() < 32 or chunk_state.is_empty():
		return
	var newly := PackedInt32Array()
	for ci in chunk_state.size():
		var intact := (mask_bytes[ci >> 3] & (1 << (ci & 7))) != 0
		if not intact and has_chunk(ci):
			chunk_state[ci] = CHUNK_DETACHED
			chunk_bond[ci] = 0.0
			chunk_mask[ci >> 3] = chunk_mask[ci >> 3] & ~(1 << (ci & 7))
			chunk_ver += 1
			_apply_chunk_joint_weakening(ci, [], false)
			newly.append(ci)
	if not newly.is_empty():
		ship.break_chunks(newly, {}, {}, 0, true)


## Deterministic connected-component decomposition of `mask_override` (or
## `attached` when < 0) over intact joints (excluding `cut` if given):
## [component retained on the ship, then each disconnected component].
## Retains the reactor core's component when present; otherwise retains the
## largest-volume surviving component (lowest section bit breaks ties).
func connected_components(mask_override := -1, cut: Joint = null) -> Array[int]:
	var m := attached if mask_override < 0 else mask_override
	if m == 0:
		return [0]
	var core: int = int(layout.core)
	if (m & (1 << core)) != 0:
		var keep := _reach_in(core, m, cut)
		var out: Array[int] = [keep]
		var rest := m & ~keep
		while rest != 0:
			var g := _reach_in(_lowest_bit(rest), m, cut) & rest
			out.append(g)
			rest &= ~g
		return out

	var comps: Array[int] = []
	var rem := m
	while rem != 0:
		var g := _reach_in(_lowest_bit(rem), m, cut) & rem
		comps.append(g)
		rem &= ~g
	var best_i := 0
	var best_vol := -1.0
	var vols: Array = layout.volume
	for ci in comps.size():
		var gm := comps[ci]
		var v := 0.0
		for si in vols.size():
			if (gm & (1 << si)) != 0:
				v += float(vols[si])
		if v > best_vol + 1e-4:
			best_vol = v
			best_i = ci
	var res: Array[int] = [comps[best_i]]
	for ci in comps.size():
		if ci != best_i:
			res.append(comps[ci])
	return res


## How the ship comes apart over its failed joints (and `cut`, if given):
## [sections left with the reactor's, then each piece that comes away
## together and flies off on its own] as bitmasks.
func _split(cut: Joint = null) -> Array[int]:
	return connected_components(attached, cut)


## Sections reachable from section `start` within bitmask `allowed` over intact
## joints other than `cut`.
func _reach_in(start: int, allowed: int, cut: Joint = null) -> int:
	if (allowed & (1 << start)) == 0:
		return 0
	var mask := 1 << start
	var grew := true
	while grew:
		grew = false
		for j in joints:
			if j.hp <= 0.0 or j == cut:
				continue
			var ma := 1 << j.a
			var mb := 1 << j.b
			if (allowed & ma) == 0 or (allowed & mb) == 0:
				continue
			if (mask & ma != 0) != (mask & mb != 0):
				mask |= ma | mb
				grew = true
	return mask & allowed


## Sections reachable from section `start` over intact joints other than
## `cut` (bitmask).
func _reach(start: int, cut: Joint = null) -> int:
	return _reach_in(start, attached, cut)


static func _lowest_bit(m: int) -> int:
	var i := 0
	while m & (1 << i) == 0:
		i += 1
	return i

