// Per-instance 3D hull blast denting, crumpled buckling, charred scorching and
// cooling molten fissures. Uses instance uniforms so fleet materials stay shared
// and surface_override_material stays untouched.
#define HAS_BATTLE_NOW
global uniform float battle_now;

// Up to 6 distinct blast crater zones per hull (nearby hits merge and deepen).
// dent_p*: xyz = ship-local crater center, w = radius in metres (0 = inactive).
// dent_d*: xyz = inward_dir * physical_depth_m, w = battle_time of latest strike.
instance uniform vec4 dent_p0 = vec4(0.0);
instance uniform vec4 dent_d0 = vec4(0.0);
instance uniform vec4 dent_p1 = vec4(0.0);
instance uniform vec4 dent_d1 = vec4(0.0);
instance uniform vec4 dent_p2 = vec4(0.0);
instance uniform vec4 dent_d2 = vec4(0.0);
instance uniform vec4 dent_p3 = vec4(0.0);
instance uniform vec4 dent_d3 = vec4(0.0);
instance uniform vec4 dent_p4 = vec4(0.0);
instance uniform vec4 dent_d4 = vec4(0.0);
instance uniform vec4 dent_p5 = vec4(0.0);
instance uniform vec4 dent_d5 = vec4(0.0);

vec3 _dent_disp_one(vec3 v, vec4 dp, vec4 dd) {
	if (dp.w <= 0.0) {
		return vec3(0.0);
	}
	vec3 q = v - dp.xyz;
	float r = dp.w;
	float d2 = dot(q, q);
	float lim = r * 1.15;
	if (d2 >= lim * lim) {
		return vec3(0.0);
	}
	float u = sqrt(d2) / r;
	// Position-only organic crumple so shared corners displace identically (watertight).
	float cr = 0.84 + 0.16 * sin(q.x * 1.37 + q.y * 1.91 + q.z * 1.13)
		* cos(q.y * 1.63 - q.z * 1.49 + q.x * 0.71);
	float ub = clamp(u / 0.86, 0.0, 1.0);
	float bowl = pow(1.0 - ub * ub, 1.75) * cr;
	float rx = (u - 0.90) / 0.13;
	float rim = exp(-rx * rx) * 0.18 * cr;
	// Cap geometric displacement cleanly so outer armor caves in without punching through deep framing.
	float len_d = length(dd.xyz);
	vec3 capped = len_d > 3.2 ? dd.xyz * (3.2 / len_d) : dd.xyz;
	return capped * (bowl - rim);
}

void apply_hull_dents_vertex(inout vec3 vertex) {
	if (dent_p0.w <= 0.0) {
		return;
	}
	vec3 orig = vertex;
	vec3 disp = _dent_disp_one(orig, dent_p0, dent_d0);
	if (dent_p1.w > 0.0) disp += _dent_disp_one(orig, dent_p1, dent_d1);
	if (dent_p2.w > 0.0) disp += _dent_disp_one(orig, dent_p2, dent_d2);
	if (dent_p3.w > 0.0) disp += _dent_disp_one(orig, dent_p3, dent_d3);
	if (dent_p4.w > 0.0) disp += _dent_disp_one(orig, dent_p4, dent_d4);
	if (dent_p5.w > 0.0) disp += _dent_disp_one(orig, dent_p5, dent_d5);
	vertex += disp;
}

void _dent_frag_one(vec4 dp, vec4 dd, vec3 pos, vec3 face_n, mat3 mv_rot,
		float noise_a, float noise_b,
		inout vec3 n_offset, inout float soot_acc, inout float strip_acc,
		inout float ridge_acc, inout float cav_acc, inout float glow_acc,
		inout float peak_heat) {
	if (dp.w <= 0.0) {
		return;
	}
	float r = dp.w;
	vec3 delta = pos - dp.xyz;
	float lim = r * 1.90;
	if (dot(delta, delta) >= lim * lim) {
		return;
	}
	float depth = length(dd.xyz);
	if (depth <= 0.001) {
		return;
	}
	vec3 in_dir = dd.xyz / depth;
	// Keep dents on the struck face & adjacent wrapped corners, not the opposite hull side.
	float face_align = dot(-face_n, in_dir);
	float side_mask = smoothstep(-0.22, 0.28, face_align);
	float axial = dot(delta, in_dir);
	float depth_mask = 1.0 - smoothstep(r * 0.48, r * 1.05, abs(axial));
	float mask = side_mask * depth_mask;
	if (mask <= 0.001) {
		return;
	}
	vec3 tang = delta - face_n * dot(delta, face_n);
	float r_raw = length(tang);
	vec3 rad_dir = r_raw > 1e-4 ? (tang / r_raw) : normalize(cross(face_n, abs(face_n.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 up_ref = abs(in_dir.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 tx = normalize(cross(up_ref, in_dir));
	vec3 ty = cross(in_dir, tx);
	float ang = atan(dot(delta, ty), dot(delta, tx) + 1e-5);
	float seed = fract(dot(dp.xyz, vec3(0.173, 0.291, 0.417))) * 6.2831853;
	float lobe = 0.13 * sin(3.0 * ang + seed) + 0.08 * cos(5.0 * ang - seed * 1.3)
		+ 0.05 * sin(8.0 * ang + seed * 0.7);
	float u = (r_raw / r) / max(0.55, 1.0 + lobe + 0.18 * (noise_a - 0.5));
	float strength = clamp(depth / max(r * 0.13, 0.25), 0.95, 2.5);

	// 1. Deep concave crater bowl + raised buckled rim + crumpled radial creases.
	float ub = clamp(u / 0.88, 0.0, 1.0);
	float bowl_depth = pow(max(0.0, 1.0 - ub * ub), 1.45);
	float bowl_slope = 3.1 * ub * pow(max(0.0, 1.0 - ub * ub), 0.45) * (1.0 - smoothstep(0.84, 0.92, u));
	float lx = (u - 0.90) / 0.13;
	float lip_slope = -0.78 * lx * exp(-lx * lx);
	float crease_env = (1.0 - smoothstep(0.06, 1.08, u)) * smoothstep(0.03, 0.16, u);
	float radial_folds = sin(7.0 * ang + seed * 2.1 + 2.6 * noise_a) * 0.60
		+ cos(13.0 * ang - seed * 1.1 + 1.8 * noise_b) * 0.36;
	float ring_wave = sin(u * 19.0 + 3.4 * noise_a) * 0.28 * (1.0 - smoothstep(0.20, 0.98, u));
	vec3 circ_dir = normalize(cross(face_n, rad_dir) + vec3(1e-5));
	vec3 rad_vs = normalize(mv_rot * rad_dir);
	vec3 circ_vs = normalize(mv_rot * circ_dir);
	float rad_s = (bowl_slope * 1.45 + lip_slope + ring_wave) * strength * mask;
	float circ_s = (radial_folds * 0.54 * crease_env) * strength * mask;
	n_offset += (-rad_vs * rad_s - circ_vs * circ_s);

	// 2. Deep cavity ambient occlusion inside the caved-in pocket.
	cav_acc = max(cav_acc, bowl_depth * mask * min(strength, 1.75));

	// 3. Broad streaky carbon-black blast scorch halo + stripped warped steel on crumpled ridges.
	float rays = 0.5 + 0.5 * sin(9.0 * ang + seed * 1.7 + 3.4 * noise_b) * cos(5.0 * ang - seed);
	float rays2 = 0.5 + 0.5 * sin(15.0 * ang - seed * 0.9 + 2.2 * noise_a);
	float soot_u = u - (0.34 * rays + 0.14 * rays2) * smoothstep(0.40, 1.65, u) - 0.20 * (noise_a - 0.5);
	float soot = (1.0 - smoothstep(0.32, 1.75, soot_u)) * mask;
	soot_acc = max(soot_acc, soot);

	float stripped = (1.0 - smoothstep(0.25, 0.88, u + 0.20 * (noise_b - 0.5))) * mask;
	strip_acc = max(strip_acc, stripped);
	float rim_glint = exp(-pow((u - 0.88) / 0.11, 2.0)) * (0.45 + 0.55 * noise_b) * mask;
	ridge_acc = max(ridge_acc, max(smoothstep(0.10, 0.72, abs(radial_folds)) * stripped, rim_glint * 0.72));

	// 4. Compact incandescent molten core & thin glowing stress-crack veins (never flood the whole dent).
	float age = max(0.0, battle_now - dd.w);
	float heat = clamp(1.0 - age / 15.0, 0.0, 1.0);
	if (heat > 0.002 && u < 0.95) {
		float crack_a = abs(sin(5.0 * ang + seed + 2.8 * noise_a));
		float crack_b = abs(cos(3.0 * ang - seed * 1.1 + 2.2 * noise_b));
		float crack_line = (1.0 - smoothstep(0.0, 0.048, min(crack_a, crack_b)))
			* (1.0 - smoothstep(0.18, 0.82, u)) * smoothstep(0.32, 0.78, noise_b);
		float hot_core = pow(bowl_depth, 3.2) * smoothstep(0.28, 0.76, noise_a * 0.6 + noise_b * 0.4);
		float hot_mask = (hot_core * 0.75 + crack_line * 1.15) * mask;
		glow_acc += hot_mask * heat * heat * (0.95 + 0.45 * min(strength, 1.8));
		peak_heat = max(peak_heat, heat);
	}
}

void apply_hull_dents_fragment(vec3 pos, vec3 face_n, mat3 mv_rot,
		float noise_a, float noise_b, bool is_srgb,
		inout vec3 normal_vs, inout vec3 tangent_vs, inout vec3 binormal_vs,
		inout vec3 albedo, inout float roughness, inout float metallic,
		inout float specular, inout float ao, inout float clearcoat,
		inout vec3 emission) {
	if (dent_p0.w <= 0.0) {
		return;
	}
	vec3 n_offset = vec3(0.0);
	float soot = 0.0;
	float stripped = 0.0;
	float ridge = 0.0;
	float cav = 0.0;
	float glow = 0.0;
	float peak_heat = 0.0;
	_dent_frag_one(dent_p0, dent_d0, pos, face_n, mv_rot, noise_a, noise_b, n_offset, soot, stripped, ridge, cav, glow, peak_heat);
	if (dent_p1.w > 0.0) _dent_frag_one(dent_p1, dent_d1, pos, face_n, mv_rot, noise_a, noise_b, n_offset, soot, stripped, ridge, cav, glow, peak_heat);
	if (dent_p2.w > 0.0) _dent_frag_one(dent_p2, dent_d2, pos, face_n, mv_rot, noise_a, noise_b, n_offset, soot, stripped, ridge, cav, glow, peak_heat);
	if (dent_p3.w > 0.0) _dent_frag_one(dent_p3, dent_d3, pos, face_n, mv_rot, noise_a, noise_b, n_offset, soot, stripped, ridge, cav, glow, peak_heat);
	if (dent_p4.w > 0.0) _dent_frag_one(dent_p4, dent_d4, pos, face_n, mv_rot, noise_a, noise_b, n_offset, soot, stripped, ridge, cav, glow, peak_heat);
	if (dent_p5.w > 0.0) _dent_frag_one(dent_p5, dent_d5, pos, face_n, mv_rot, noise_a, noise_b, n_offset, soot, stripped, ridge, cav, glow, peak_heat);

	if (soot <= 0.001 && cav <= 0.001 && dot(n_offset, n_offset) <= 1e-6) {
		return;
	}
	normal_vs = normalize(normal_vs + n_offset);
	// Keep tangent basis orthonormal to the buckled normal so NORMAL_MAP stays clean.
	tangent_vs = normalize(tangent_vs - normal_vs * dot(tangent_vs, normal_vs));
	binormal_vs = normalize(cross(normal_vs, tangent_vs));

	vec3 char_col = is_srgb ? vec3(0.055, 0.052, 0.058) : vec3(0.0045, 0.0042, 0.0048);
	vec3 warped_steel = is_srgb ? vec3(0.32, 0.34, 0.37) : vec3(0.085, 0.095, 0.11);
	albedo = mix(albedo, char_col, clamp(soot * 0.94, 0.0, 0.95));
	albedo = mix(albedo, warped_steel * (0.55 + 0.95 * ridge), clamp(stripped * (0.24 + 0.62 * ridge), 0.0, 0.85));
	roughness = mix(roughness, 0.95, clamp(soot * 0.90, 0.0, 0.92));
	roughness = mix(roughness, 0.36 + 0.18 * (1.0 - ridge), clamp(stripped * ridge * 0.82, 0.0, 0.82));
	metallic = mix(metallic, 0.06, clamp(soot * 0.82, 0.0, 0.82));
	metallic = mix(metallic, 0.86, clamp(stripped * (0.32 + 0.58 * ridge), 0.0, 0.88));
	specular = mix(specular, 0.08, clamp(soot * 0.82, 0.0, 0.82));
	specular = mix(specular, 0.62, clamp(stripped * ridge * 0.78, 0.0, 0.78));
	clearcoat *= 1.0 - clamp(soot * 1.2, 0.0, 1.0);
	ao *= 1.0 - clamp(cav * 0.86, 0.0, 0.90);
	if (glow > 0.001) {
		vec3 hot_col = mix(vec3(0.95, 0.05, 0.003), vec3(1.0, 0.34, 0.04), clamp(peak_heat * peak_heat * glow * 0.65, 0.0, 1.0));
		emission += hot_col * min(glow, 1.8);
	}
}
