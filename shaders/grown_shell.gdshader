shader_type spatial;
// Longitudinal fibre bundles beneath translucent mineral growth rings.
// Use hull-space coordinates so the pattern stays on detached sections.
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 point;
varying float enamel;

void vertex() {
	point = VERTEX;
	// Only the Magnetar's lighter outer scales use the nacre finish.
	enamel = smoothstep(0.082, 0.112, COLOR.r);
}

void fragment() {
	vec2 flow = vec2(point.x + 0.73 * point.y, point.z + point.y * 0.31);
	float whorl = texture(grain, flow * vec2(0.0048, 0.003)).r;
	float knot = texture(grain, vec2(point.y - point.x * 0.35, point.z) * vec2(0.012, 0.006)).r;
	vec2 s = flow * vec2(0.069, 0.009) + vec2(whorl * 0.81 + knot * 0.36, whorl * 0.19);
	float fibre = texture(grain, s).r;
	float silk = texture(grain, s * 3.6).r;
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float vein = smoothstep(0.62, 0.79, fibre + 0.21 * (silk - 0.5));
	// Rings of deposited nacre curve around each node. Filter tight
	// striations at fleet distances to keep moving silhouettes stable.
	float phase = 53.0 * whorl + knot * 7.0 + point.z * 0.14;
	float visible = 1.0 - smoothstep(0.43, 2.6, fwidth(phase));
	float terrace = sin(phase) * visible;
	float shelf = smoothstep(0.48, 0.9, terrace);
	float relief = fibre * 0.084 + knot * 0.27 + sin(phase) * 0.019;
	// Surface gradient bump mapping works on all the rotated shell
	// lofts, which have no UV tangents. Fade on edge-on slivers.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 a = cross(dy, NORMAL);
	vec3 b = cross(NORMAL, dx);
	float det = dot(dx, a);
	vec3 grad = (a * dFdx(relief) + b * dFdy(relief)) * sign(det) / max(abs(det), 0.0001);
	NORMAL = normalize(NORMAL - grad * (1.0 - edge * edge) * visible);
	vec3 pearl = mix(vec3(0.006, 0.009, 0.016), vec3(0.084, 0.111, 0.137), enamel);
	vec3 oxide = mix(vec3(0.016, 0.066, 0.091), vec3(0.084, 0.053, 0.086), whorl);
	vec3 mineral = pearl * (0.31 + 0.39 * silk + 0.84 * fibre + 0.22 * shelf + 0.17 * knot);
	mineral += oxide * (edge * edge + 0.27 * vein);
	ALBEDO = OUTPUT_IS_SRGB ? pow(mineral,vec3(1.0/2.2)) : mineral;
	METALLIC = 0.63;
	ROUGHNESS = 0.24 + 0.24 * fibre + 0.14 * knot - 0.067 * vein - 0.038 * shelf;
	CLEARCOAT = 0.42;
	CLEARCOAT_ROUGHNESS = 0.23;
	EMISSION = vec3(0.014, 0.068, 0.126) * vein * (0.17 + edge);
}
