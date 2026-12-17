shader_type spatial;
// Opaque torn edges use A=1, R=heat, G=carbon, B=depth into the plate.
// The lining uses A=0.95, R=heat, G=proximity to cut, B=exposure.
// On exposed fittings A selects the profile and RGB carry UV and alloy.
render_mode cull_back;

#ifdef SHEARING_SKIN
#include "res://shaders/shearing_skin.gdshaderinc"
#else
global uniform float battle_now;
#endif
uniform float break_time = -1000.0;
varying vec3 obj_pos;

void vertex() {
	obj_pos = VERTEX;
#ifdef SHEARING_SKIN
	seam_point = VERTEX;
	seam_bits = shear_vertex(VERTEX, VERTEX_ID);
#endif
}

// Include the pixel footprint in the width and area of a fine mark.
float band(float distance_to_edge, float half_width, float pixel) {
	float aa = max(0.0001, pixel * 0.62);
	return (1.0 - smoothstep(max(0.0, half_width - aa), half_width + aa, abs(distance_to_edge)))
		* min(1.0, half_width / aa);
}

// Sample all four corners of one lattice plane together. The pattern
// lives in the original hull frame, including on the moving half.
vec4 corners(float cell) {
	vec4 h = fract((cell + vec4(0.0, 1.0, 37.0, 38.0)) * 0.1031);
	h *= h + 33.33;
	return fract(h * (h + h));
}

// Return the value and its analytic gradient. Differencing the projected
// height at grazing angles made the inner lining shimmer as the ship rolled.
vec4 deposit(vec3 p) {
	float cell = dot(floor(p), vec3(1.0, 37.0, 113.0));
	vec3 f = fract(p);
	vec3 w = f * f * (3.0 - 2.0 * f);
	vec4 near_face = corners(cell);
	vec4 far_face = corners(cell + 113.0);
	vec4 face = mix(near_face, far_face, w.z);
	vec2 row = mix(face.xy, face.zw, w.y);
	vec4 dz = far_face - near_face;
	vec2 z = mix(dz.xy, dz.zw, w.y);
	vec2 dy = face.zw - face.xy;
	vec3 gradient = vec3(row.y - row.x, mix(dy.x, dy.y, w.x), mix(z.x, z.y, w.x));
	return vec4(mix(row.x, row.y, w.x) - 0.5, gradient * 6.0 * f * (1.0 - f));
}

void fragment() {
#ifdef SHEARING_SKIN
	shear_lip();
#endif
	float age = max(battle_now - break_time, 0.0);
	// MSAA can shade a narrow edge at a pixel centre outside its
	// triangle. Bound the extrapolated coordinates before cooling.
	vec4 profile = clamp(COLOR, vec4(0.0), vec4(1.0));
	float depth = profile.b;
	// Oxidised patches stay on the torn metal as it tumbles. Filter
	// the fine striations separately from the larger burn pattern.
	float pixel = length(fwidth(obj_pos));
	float grain = 1.0 - smoothstep(0.036, 0.24, pixel);
	vec3 drift = vec3(mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * obj_pos.xy, obj_pos.z);
	float plume = deposit(drift * vec3(0.20, 0.20, 0.11)).x;
	float resolved = 1.0 - smoothstep(0.24, 1.27, pixel);
	vec4 pits = deposit(obj_pos * 1.33 + plume);
	float grit = 2.4 * pits.x * resolved;
	vec4 blisters = deposit(obj_pos * 5.8 + grit * 0.27);
	float flakes = blisters.x * grain;
	float scale = smoothstep(0.06, 0.36, flakes + grit * 0.11);
	vec3 slope = 0.14 * pits.yzw * resolved + 0.082 * blisters.yzw * grain;
	slope = mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * slope);
	NORMAL = normalize(NORMAL - (slope - NORMAL * dot(NORMAL, slope)));
	// The opaque tear mesh carries lathe coordinates on intact hardware.
	// Turn and profile station are independent of ship attitude and size.
	if (COLOR.a < 0.93) {
		float u = profile.r;
		float t = profile.g;
		float alloy = profile.b;
		float du = fwidth(u);
		float dt = fwidth(t);
		// Streaks along the pressure shell outlast the flash. Damaged
		// enamel blisters at the boundary of the carbon deposit.
		float streak = deposit(drift * vec3(2.75, 2.75, 0.19) + 0.14 * grit).x;
		streak *= 1.0 - smoothstep(0.13, 0.78, pixel);
		float burn = plume + 0.14 * grit + 0.41 * streak + 0.38 * flakes;
		float scorch = smoothstep(-0.04, 0.43, burn);
		float patina = clamp(0.42 + 0.34 * grit + 0.54 * flakes, 0.0, 1.0);
		vec3 metal = mix(vec3(0.16, 0.19, 0.22), vec3(0.54, 0.55, 0.57), patina);
		vec3 paint = mix(vec3(0.076, 0.137, 0.18), vec3(0.37, 0.35, 0.29), smoothstep(0.21, 0.62, alloy));
		vec3 accent = alloy < 0.51 ? vec3(0.75, 0.26, 0.04) : vec3(0.77, 0.57, 0.20);
		vec3 finish;
		float contact;
		float polished;
		if (COLOR.a < 0.26) {
			// Dished head. Rolled welds, meridional seams and a shadow
			// under the takeoff fixed to the boss on the axis.
			float weld = band(t - 0.228, 0.011, dt);
			float seam = band(abs(fract(8.0 * u + 0.5) - 0.5), 0.014, du * 8.0);
			float ring = band(t - 0.102, 0.041, dt);
			float gasket = band(t - 0.856, 0.029, dt);
			float run = abs(fract(u + 0.42) - 0.5);
			float shade = (1.0 - smoothstep(0.0, 0.065 + 0.09 * t, run)) * step(0.38, alloy);
			float pick = step(0.67, alloy);
			// Protect the smaller head with a folded insulating wrap.
			float wrap = step(0.78, alloy) * smoothstep(0.06, 0.35, t);
			float crumple = 0.43 * grit + 0.42 * flakes;
			finish = mix(paint, metal, 0.14 + pick * 0.44);
			finish = mix(finish, vec3(0.62, 0.34, 0.094) * (0.83 + crumple), wrap);
			finish = mix(finish, accent, ring * (0.89 - 0.48 * patina));
			finish = mix(finish, metal, weld);
			contact = (1.0 - 0.79 * smoothstep(0.68, 0.96, t)) * (1.0 - 0.64 * shade);
			contact *= (0.66 + 0.34 * smoothstep(0.0, 0.10, t)) * (1.0 - 0.81 * gasket);
			contact *= 1.0 - 0.52 * seam * (1.0 - ring);
			polished = 0.22 + 0.41 * pick + 0.31 * weld;
		} else if (COLOR.a < 0.53) {
			// Clad barrel, a pair of retaining bands, witness marks,
			// raised saddle and inset fasteners on the front hoop.
			float panel = abs(fract(u * 12.0 + 0.5) - 0.5);
			float seam = band(panel, 0.021, du * 12.0);
			float stripe = max(band(t - 0.595, 0.058, dt), band(t - 0.489, 0.012, dt));
			float strap = max(band(t - 0.86, 0.091, dt), band(t - 0.17, 0.044, dt));
			float line = max(band(t - 0.737, 0.017, dt), band(t - 0.95, 0.012, dt));
			float stud = length(vec2(panel, (t - 0.86) * 3.0));
			float hole = band(stud, 0.096, 12.0 * du + dt);
			finish = mix(paint * 0.86, accent, stripe * (0.95 - 0.44 * patina));
			finish = mix(finish, metal, strap);
			polished = 0.23 + 0.55 * strap;
			contact = (0.054 + 0.94 * smoothstep(0.0, 0.74, t)) * (1.0 - 0.63 * seam);
			contact *= (1.0 - 0.93 * hole) * (1.0 - 0.83 * line);
			contact *= 0.41 + 0.59 * smoothstep(0.0, 0.14, abs(fract(u * 2.0 + 0.5) - 0.5));
		} else if (COLOR.a < 0.73) {
			// Brass or stainless split coupling over a dark gasket.
			float fastener = abs(fract(8.0 * u + 0.5) - 0.5);
			float seat = band(t - 0.53, 0.027, dt);
			float lock = band(fastener, 0.12, 8.0 * du) * band(t - 0.71, 0.14, dt);
			finish = mix(metal * 0.86, vec3(0.59, 0.31, 0.103), step(0.52, alloy));
			finish = mix(finish, vec3(0.036, 0.032, 0.026), max(seat, lock * 0.81));
			contact = 0.29 + 0.71 * band(t - 0.51, 0.37, dt);
			polished = 0.74;
		} else if (COLOR.a < 0.79) {
			// The lining has ripped free. A pressed backing sheet
			// shows its contact rails and the fasteners torn from them.
			float edge = min(u, 1.0 - u);
			float rail = band(edge - 0.104, 0.061, du);
			float lip = band(edge - 0.042, 0.016, du);
			float run = 4.0 * t + 0.31 * alloy;
			float hole = band(length(vec2(edge - 0.106, (fract(run) - 0.5) * 0.24)), 0.028, dt + du);
			float seam = band(fract(3.0 * t) - 0.5, 0.025, dt * 3.0);
			float foil = smoothstep(0.26, 0.59, 0.53 * alloy + grit * 0.32 + flakes);
			finish = mix(vec3(0.043, 0.051, 0.055), vec3(0.17, 0.13, 0.087), foil);
			finish = mix(finish, metal, 0.34 * rail + 0.37 * lip);
			contact = (0.41 + 0.55 * t) * (1.0 - hole * 0.97) * (1.0 - seam * 0.61);
			polished = 0.28 + 0.26 * foil + 0.28 * rail;
		} else if (COLOR.a < 0.86) {
			// Pressed cover, recessed grip and a row of louvres. Wide
			// border occlusion survives after individual slots disappear.
			vec2 margin = abs(vec2(u, t) - 0.5);
			float edge = max(margin.x, margin.y);
			float pad = max(abs(u - 0.58) * 1.05, abs(t - 0.50) * 0.92);
			float slot = band(abs(fract(9.0 * t) - 0.5), 0.21, dt * 9.0);
			float screw = band(length(margin - 0.389), 0.033, du + dt);
			float lip = band(edge - 0.445, 0.013, max(du, dt));
			float cover = band(pad, 0.26, max(du, dt));
			float cavity = band(u - 0.18, 0.059, du) * band(t - 0.5, 0.21, dt);
			finish = mix(vec3(0.083, 0.104, 0.119), vec3(0.26, 0.26, 0.23), alloy);
			finish = mix(finish, metal, max(lip, screw));
			finish = mix(finish, accent, band(t - 0.86, 0.037, dt) * band(u - 0.33, 0.21, du));
			contact = (1.0 - smoothstep(0.38, 0.51, edge) * 0.95) * (1.0 - 0.88 * cavity);
			contact *= 1.0 - cover * (0.33 + 0.60 * slot * step(0.39, alloy));
			polished = 0.18 + 0.63 * max(lip, screw);
		} else {
			// Torn line beyond the elbow. The last section of sheath has
			// drawn back from the crimped mouth, uncovering bare tube.
			float peel = smoothstep(0.55, 0.72, t + 0.24 * grit + 0.21 * flakes);
			float mark = max(band(t - 0.26, 0.054, dt), band(t - 0.36, 0.015, dt));
			vec3 tube = mix(vec3(0.10, 0.14, 0.17), vec3(0.42, 0.15, 0.045), step(0.72, alloy));
			finish = mix(mix(tube, accent, 0.65 * mark), metal, peel);
			polished = 0.44 + 0.42 * peel;
			contact = 0.39 + 0.61 * smoothstep(0.0, 0.23, t);
			scorch = max(scorch, smoothstep(0.75, 1.0, t) * 0.79);
		}
		float chips = smoothstep(0.21, 0.39, abs(flakes)) * (1.0 - scorch);
		finish = mix(finish, metal, chips) * (0.74 + 0.38 * patina - 0.28 * scale);
		finish *= mix(vec3(1.0), vec3(0.81, 0.62, 0.47), smoothstep(-0.24, 0.09, burn));
		finish = mix(finish, vec3(0.009, 0.008, 0.007), 0.94 * scorch);
		polished = mix(polished, 0.82, chips) * (1.0 - 0.84 * scorch);
		ALBEDO = finish * contact;
		ROUGHNESS = clamp(0.62 - 0.47 * polished + 0.18 * patina + 0.21 * scorch, 0.24, 0.95);
		METALLIC = polished * 0.96;
		SPECULAR = 0.54 * contact;
		AO = contact;
	} else {
		float blur = min(fwidth(depth) * 0.65, 0.48);
		float core = smoothstep(0.18 - blur, 0.26 + blur, depth) * (1.0 - smoothstep(0.73 - blur, 0.83 + blur, depth));
		// Small, elongated chips in the laminate. Keep them fixed to
		// the metal while the section tumbles and filter them at range.
		float close = 1.0 - smoothstep(0.012, 0.085, pixel);
		float chip = deposit(obj_pos * vec3(26.0, 26.0, 13.0) + 0.31 * grit).x * close;
		// Most metal shears cold. Concentrate heat at a few pinched
		// folds, interrupting even those with patches of oxide.
		float stress = profile.r + 0.38 * plume + 0.24 * grit;
		float split = smoothstep(-0.29, 0.40, grit + 0.69 * plume - 0.52 * scale);
		float mass = smoothstep(0.45, 1.03, stress) * (0.56 + 0.44 * split);
		float soot = clamp(0.11 + 0.52 * profile.g + 0.46 * core + grit * 0.19
			+ (1.0 - mass) * 0.21 + scale * 0.23, 0.0, 1.0);
		vec3 steel = mix(vec3(0.29, 0.28, 0.26), vec3(0.086, 0.103, 0.14), depth);
		ALBEDO = mix(steel, vec3(0.008, 0.007, 0.006), soot);
		METALLIC = 0.88 - 0.64 * soot;
		ROUGHNESS = 0.31 + 0.52 * soot;
		// The outer skin flashes, then the backing holds a deeper red.
		float initial = mass * (0.53 + 0.49 * profile.r - 0.28 * scale);
		// Break up the hot skin with char, oxide and cooler chips.
		float oxide = smoothstep(0.06, 0.57, -0.43 * grit + 0.88 * flakes + 0.38 * profile.g + 0.98 * chip);
		float retained = mass * mass * (1.0 - 0.61 * oxide);
		initial *= 1.0 - oxide * 0.78;
		AO = 1.0 - core * (0.43 + 0.28 * profile.g);
		ALBEDO *= AO * (1.0 - oxide * 0.65);
		SPECULAR = (0.49 - 0.29 * soot) * AO;
		float sheet = exp(-age / (0.31 + 2.85 * retained));
		float backing = exp(-age / (0.84 + 6.7 * retained + depth * 1.5));
		float heat = initial * (0.76 * sheet + (0.23 + 0.12 * depth) * backing);
		// Filter the two hot skins down to an area-weighted mean.
		float unresolved = smoothstep(0.23, 0.94, pixel);
		// Average the radiance of the hot skins at distance. Averaging
		// temperature first loses most of the light from the narrow lip.
		heat *= mix(1.0 - core * 0.77, 0.73, unresolved);
		if (COLOR.a < 0.97) {
			// The lining recedes from the opening into shadow. Adjacent
			// to a hot fold, a short temper stain stays as the glow fades.
			float lip = profile.g;
			float stain = smoothstep(0.12, 0.89, lip + plume + 0.17 * grit + 0.51 * chip);
			// The blanket wrinkles against its retaining strips. At a
			// tear, broken insulation shows the foil backing in patches.
			float wrap = obj_pos.z * 1.21 + 0.045 * grit + 0.041 * flakes;
			float gap = abs(fract(wrap) - 0.5);
			float seam = band(gap, 0.015, fwidth(wrap)) * grain;
			float tape = band(gap, 0.066, fwidth(wrap)) * grain;
			float bare = smoothstep(0.28, 0.55, 0.73 * flakes + 0.26 * grit + chip) * lip;
			vec3 insulation = vec3(0.027, 0.026, 0.025) * max(0.16, 1.0 + 0.47 * grit + 0.86 * flakes + 1.23 * chip);
			vec3 burnt = mix(vec3(0.007, 0.009, 0.012), vec3(0.054, 0.023, 0.011), mass);
			AO = 0.18 + 0.82 * depth;
			vec3 lining = mix(insulation, burnt * (1.0 + 1.3 * chip), stain);
			float foil = max(bare, tape * 0.41 * (1.0 - stain));
			ALBEDO = mix(lining, vec3(0.15, 0.125, 0.091), foil) * AO * (1.0 - seam * 0.8);
			METALLIC = mix(0.59 - 0.37 * stain, 0.84, foil);
			ROUGHNESS = mix(0.62 + 0.19 * stain + 0.12 * scale, 0.47, foil);
			SPECULAR = AO * (0.34 - 0.19 * stain);
			heat = initial * sheet * lip * lip * (0.15 + 0.46 * pow(lip, 7.0));
		}
		vec3 hot = mix(vec3(0.93, 0.043, 0.004), vec3(1.0, 0.30, 0.049), smoothstep(0.18, 0.68, heat));
		hot = mix(hot, vec3(1.0, 0.86, 0.54), smoothstep(0.78, 1.12, heat));
		EMISSION = hot * heat * heat * 9.0;
	}
}
