shader_type spatial;
// Carbon-silicate, sampled in untransformed metres. A fracture keeps the
// same grain and flow direction as the attached hull from which it came.
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 point;
varying float enamel;

void vertex() {
	point = VERTEX;
	// The Magnetar's enamel and its raised lips share the same batch
	// as the bare carbon-silicate used on smaller ships.
	enamel = smoothstep(0.082, 0.112, COLOR.r);
}

void fragment() {
	// Two independent projections bend the grain around the hull without
	// a mirror plane on the keel. Use slower colour changes than the relief.
	vec2 flow = vec2(point.x + 0.71 * point.y, point.z + point.y * 0.31);
	vec2 crossflow = vec2(point.y - 0.53 * point.x, point.z - point.x * 0.27);
	float bed = texture(grain, flow * 0.00127).r;
	float whorl = texture(grain, flow * vec2(0.0044, 0.003) + bed * 0.17).r;
	float knot = texture(grain, crossflow * vec2(0.008, 0.0045)).r;
	vec2 warp = vec2(whorl * 0.24 + knot * 0.18, bed * 0.24);
	// Keep the grain of the armoured plates taut along the growth axis.
	// Warp it with the broad field only, avoiding stone-like whorls.
	vec2 striation = vec2((bed - 0.5) * 0.14 + point.z * 0.0014, bed * 0.09);
	float fibre = texture(grain, mix(crossflow * vec2(0.042, 0.0063) + warp,
		crossflow * vec2(0.157, 0.014) + striation, enamel)).r;
	float silk = texture(grain, mix(flow * vec2(0.146, 0.024) - warp * 1.7,
		flow * vec2(0.41, 0.092) - striation * 1.7, enamel)).r;

	// Thin layers accumulate at the edge of the growth bands. Filter
	// their colour and slope together as the ship recedes from the lens.
	float phase = 19.0 * whorl + 8.0 * knot + point.z * 0.098 + point.x * 0.047;
	float visible = 1.0 - smoothstep(0.46, 2.3, fwidth(phase));
	float terrace = sin(phase) * visible;
	float shelf = smoothstep(0.42, 0.98, terrace);
	float thread = sin(phase * 3.6 + fibre * 2.1) * (1.0 - smoothstep(0.16, 0.65, fwidth(phase)));
	float vein = smoothstep(0.64, 0.84, fibre + 0.29 * (silk - 0.5));
	float relief = fibre * 0.067 + knot * 0.15 + silk * 0.019 + sin(phase) * 0.016;
	relief = mix(relief, fibre * 0.069 + knot * 0.090 + silk * 0.021, enamel);
	// Surface gradients give the rotated lofts a physical bump scale
	// without UV tangents. Fade the relief at grazing angles.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 a = cross(dy, NORMAL);
	vec3 b = cross(NORMAL, dx);
	float det = dot(dx, a);
	vec3 grad = (a * dFdx(relief) + b * dFdy(relief)) * sign(det) / max(abs(det), 0.0001);
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	NORMAL = normalize(NORMAL - grad * (1.0 - edge * edge) * visible);

	// The mature shell is a laminate with a thin transparent polish.
	// Its blue shift is strongest at glancing angles. Keep the glint
	// reflective so that a plate in shadow cannot glow like a seam.
	if (enamel > 0.5) {
		// The cover flag distinguishes the thin, recessed ligaments from
		// the thick enamel. It survives section splitting in vertex alpha.
		float root = 1.0 - COLOR.a;
		float streak = 0.45 * fibre + 0.36 * silk + 0.19 * knot;
		float trace = smoothstep(0.52, 0.74, silk) * smoothstep(0.48, 0.69, fibre);
		vec3 carbon = mix(vec3(0.004, 0.008, 0.018), vec3(0.047, 0.067, 0.087), streak);
		carbon += vec3(0.012, 0.026, 0.034) * trace;
		carbon += vec3(0.009, 0.035, 0.046) * edge * edge;
		carbon *= 1.0 - root * 0.72;
		ALBEDO = OUTPUT_IS_SRGB ? pow(carbon, vec3(1.0 / 2.2)) : carbon;
		METALLIC = 0.49;
		ROUGHNESS = 0.28 + 0.20 * streak + 0.05 * silk - 0.085 * trace + 0.19 * root;
		CLEARCOAT = 0.19;
		CLEARCOAT_ROUGHNESS = 0.37;
		EMISSION = vec3(0.0);
	} else {
		// Bare carbon-silicate carries translucent mineral deposits.
		float deposit = smoothstep(0.31, 0.77, 0.57 * bed + whorl * 0.43 + fibre * 0.27 - 0.13);
		float shell = deposit * 0.39 + 0.07 * vein;
		float warmth = smoothstep(0.22, 0.78, bed + 0.38 * (knot - 0.5));
		vec3 pearl = mix(vec3(0.071, 0.119, 0.159), vec3(0.172, 0.157, 0.148), warmth);
		vec3 body = mix(vec3(0.007, 0.013, 0.024), pearl, shell * shell);
		vec3 glint = mix(vec3(0.019, 0.071, 0.082), vec3(0.08, 0.049, 0.069), whorl);
		vec3 mineral = body * (0.40 + 0.38 * silk + 0.69 * fibre + 0.12 * shelf + 0.18 * knot + 0.074 * thread);
		mineral += glint * (edge * edge + 0.31 * vein);
		ALBEDO = OUTPUT_IS_SRGB ? pow(mineral, vec3(1.0 / 2.2)) : mineral;
		METALLIC = 0.48 - 0.16 * shell;
		ROUGHNESS = 0.33 + 0.19 * fibre + 0.12 * knot - 0.073 * vein - 0.062 * shelf + 0.034 * thread;
		CLEARCOAT = 0.31;
		CLEARCOAT_ROUGHNESS = 0.32;
		EMISSION = vec3(0.007, 0.043, 0.075) * vein * (0.22 + edge);
	}
	// A long grazing path through the fibrous skin spreads the reflection
	// over more than one ridge. Retain a thin wet edge on the crests.
	float grazing = smoothstep(0.24, 0.84, edge);
	ROUGHNESS = min(1.0, ROUGHNESS + 0.096 * grazing);
	CLEARCOAT_ROUGHNESS += 0.18 * grazing;
	CLEARCOAT *= 1.0 - 0.42 * grazing;
}
