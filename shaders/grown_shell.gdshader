shader_type spatial;
// Carbon-silicate, sampled in untransformed metres. A fracture keeps the
// same grain and flow direction as the attached hull from which it came.
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 point;
varying float enamel;

void vertex() {
	point = VERTEX;
	// The lighter material marks the exposed faces of the scales.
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
	float fibre = texture(grain, crossflow * vec2(0.042, 0.0063) + warp).r;
	float silk = texture(grain, flow * vec2(0.146, 0.024) - warp * 1.7).r;

	// Thin layers accumulate at the edge of the growth bands. Filter
	// their colour and slope together as the ship recedes from the lens.
	float phase = 19.0 * whorl + 8.0 * knot + point.z * 0.098 + point.x * 0.047;
	float visible = 1.0 - smoothstep(0.46, 2.3, fwidth(phase));
	float terrace = sin(phase) * visible;
	float shelf = smoothstep(0.42, 0.98, terrace);
	float thread = sin(phase * 3.6 + fibre * 2.1) * (1.0 - smoothstep(0.16, 0.65, fwidth(phase)));
	float vein = smoothstep(0.64, 0.84, fibre + 0.29 * (silk - 0.5));
	float relief = fibre * 0.076 + knot * 0.28 + silk * 0.02 + sin(phase) * 0.034;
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

	// Dark roots and pale plates share translucent mineral deposits.
	// Let colour bleed across the join wherever the vein field is strong.
	float deposit = smoothstep(0.31, 0.77, 0.57 * bed + whorl * 0.43 + fibre * 0.27 - 0.13);
	float shell = mix(enamel * 0.87, deposit, 0.39) + 0.07 * vein;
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
