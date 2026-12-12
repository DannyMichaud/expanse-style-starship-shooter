shader_type spatial;
// Opaque torn edges use A=1, R=heat, G=carbon, B=depth into the plate.
// On exposed fittings A selects the profile and RGB carry UV and alloy.
render_mode cull_back;

global uniform float battle_now;
uniform float break_time = -1000.0;
varying vec3 obj_pos;

void vertex() {
	obj_pos = VERTEX;
}

// Include the pixel footprint in the width and area of a fine mark.
float band(float distance_to_edge, float half_width, float pixel) {
	float aa = max(0.0001, pixel * 0.62);
	return (1.0 - smoothstep(max(0.0, half_width - aa), half_width + aa, abs(distance_to_edge)))
		* min(1.0, half_width / aa);
}

void fragment() {
	float age = max(battle_now - break_time, 0.0);
	float depth = COLOR.b;
	// Oxidised patches stay on the torn metal as it tumbles. Filter
	// the fine striations separately from the larger burn pattern.
	float pixel = length(fwidth(obj_pos));
	float grain = 1.0 - smoothstep(0.035, 0.19, pixel);
	float grit = sin(dot(obj_pos, vec3(3.3, 2.3, 4.1))) * sin(dot(obj_pos, vec3(1.1, 2.7, -1.8)));
	grit *= 1.0 - smoothstep(0.25, 0.92, pixel);
	float split = sin(dot(obj_pos, vec3(14.7, -21.9, 19.8)) + 3.0 * grit);
	float scale = smoothstep(0.57, 0.93, split) * grain;
	// The opaque tear mesh carries lathe coordinates on intact hardware.
	// Turn and profile station are independent of ship attitude and size.
	if (COLOR.a < 0.9) {
		float u = COLOR.r;
		float t = COLOR.g;
		float alloy = COLOR.b;
		float du = fwidth(u);
		float dt = fwidth(t);
		// Fire leaves full-length streaks where it has run up a seam.
		float spray = sin(dot(obj_pos, vec3(-0.91, 1.68, 0.37)) + 0.53 * grit);
		spray += 0.53 * sin(dot(obj_pos, vec3(5.7, -3.8, 9.7)) + 1.07 * grit) * grain;
		float scorch = smoothstep(-0.16, 0.84, 0.55 * spray + 0.67 * sin(u * 12.5664 + alloy * 8.0)
			+ 0.31 * grit + 0.16 * split * grain);
		float patina = clamp(0.34 + 0.26 * grit + 0.16 * split * grain, 0.0, 1.0);
		vec3 metal = mix(vec3(0.26, 0.31, 0.35), vec3(0.61, 0.62, 0.62), patina);
		vec3 paint = mix(vec3(0.079, 0.143, 0.21), vec3(0.48, 0.46, 0.39), smoothstep(0.21, 0.62, alloy));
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
			float crumple = 0.49 * grit + 0.21 * split * grain;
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
			contact = (0.22 + 0.78 * smoothstep(0.0, 0.53, t)) * (1.0 - 0.48 * seam);
			contact *= (1.0 - 0.93 * hole) * (1.0 - 0.83 * line);
		} else if (COLOR.a < 0.73) {
			// Brass or stainless split coupling over a dark gasket.
			float fastener = abs(fract(8.0 * u + 0.5) - 0.5);
			float seat = band(t - 0.53, 0.027, dt);
			float lock = band(fastener, 0.12, 8.0 * du) * band(t - 0.71, 0.14, dt);
			finish = mix(metal * 0.86, vec3(0.59, 0.31, 0.103), step(0.52, alloy));
			finish = mix(finish, vec3(0.036, 0.032, 0.026), max(seat, lock * 0.81));
			contact = 0.29 + 0.71 * band(t - 0.51, 0.37, dt);
			polished = 0.74;
		} else {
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
		}
		finish *= 0.81 + 0.25 * patina - 0.21 * scale;
		finish = mix(finish, vec3(0.021, 0.017, 0.014), 0.72 * scorch);
		polished *= 1.0 - 0.72 * scorch;
		ALBEDO = finish * contact;
		ROUGHNESS = clamp(0.78 - 0.49 * polished + 0.23 * patina, 0.25, 0.95);
		METALLIC = polished * 0.96;
		SPECULAR = 0.54 * contact;
		AO = contact;
	} else {
		float blur = min(fwidth(depth) * 0.65, 0.48);
		float core = smoothstep(0.18 - blur, 0.26 + blur, depth) * (1.0 - smoothstep(0.73 - blur, 0.83 + blur, depth));
		// Long folds cool together. Stable object-space variation keeps each
		// hot spot on its own piece as the separated sections rotate.
		float fold = sin(dot(obj_pos, vec3(0.141, -0.115, 0.096)) + 0.82 * sin(obj_pos.z * 0.23));
		float seam = sin(dot(obj_pos, vec3(-0.093, 0.172, 0.129)));
		float mass = smoothstep(-0.65, 0.87, 0.55 * fold + 0.45 * seam + 0.16 * grit);
		float soot = clamp(0.11 + 0.52 * COLOR.g + 0.46 * core + grit * 0.19
			+ (1.0 - mass) * 0.21 + scale * 0.23, 0.0, 1.0);
		vec3 steel = mix(vec3(0.39, 0.36, 0.31), vec3(0.13, 0.151, 0.19), depth);
		ALBEDO = mix(steel, vec3(0.022, 0.017, 0.014), soot);
		METALLIC = 0.88 - 0.64 * soot;
		ROUGHNESS = 0.31 + 0.52 * soot;
		// The outer skin flashes, then the backing holds a deeper red.
		float initial = COLOR.r * (0.93 + 0.23 * mass + 0.18 * grit - 0.23 * scale);
		float retained = mass * mass;
		// A line of scale on the thin face sheet breaks up the hot lip.
		float oxide = smoothstep(0.31, 0.83, 0.78 * grit + 0.24 * split * grain);
		initial *= 1.0 - oxide * 0.68;
		ALBEDO *= (1.0 - core * 0.46) * (1.0 - oxide * 0.72);
		AO = 1.0 - 0.52 * core;
		float sheet = exp(-age / (0.57 + 6.2 * retained));
		float backing = exp(-age / (2.1 + 13.0 * retained + depth * 3.1));
		float heat = initial * (0.76 * sheet + (0.23 + 0.12 * depth) * backing);
		// Preserve the combined radiance of both bright face sheets when
		// the entire sandwich projects to a single pixel.
		float unresolved = smoothstep(0.23, 0.94, pixel);
		heat *= 1.0 - core * mix(0.71, 0.31, unresolved);
		heat *= 1.0 + 0.17 * unresolved;
		vec3 hot = mix(vec3(0.93, 0.043, 0.004), vec3(1.0, 0.30, 0.049), smoothstep(0.18, 0.68, heat));
		hot = mix(hot, vec3(1.0, 0.86, 0.54), smoothstep(0.78, 1.12, heat));
		EMISSION = hot * heat * heat * 9.0;
	}
}
