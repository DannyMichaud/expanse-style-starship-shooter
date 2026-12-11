shader_type spatial;
// The organic hull carries bundles of longitudinal fibres under a clear
// mineral skin. Local coordinates also stay attached to torn-off pieces.
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
varying vec3 point;

void vertex() {
	point = VERTEX;
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}

void fragment() {
	vec2 flow = vec2(point.x + 0.73 * point.y, point.z + point.y * 0.31);
	float whorl = texture(grain, flow * vec2(0.008, 0.004)).r;
	vec2 s = flow * vec2(0.106, 0.009) + vec2(whorl * 0.71, 0.0);
	float fibre = texture(grain, s).r;
	float silk = texture(grain, s * 5.4).r;
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float vein = smoothstep(0.62, 0.81, fibre + 0.18 * (silk - 0.5));
	vec3 oxide = mix(vec3(0.032, 0.076, 0.095), vec3(0.088, 0.048, 0.108), whorl);
	ALBEDO = COLOR.rgb * (0.51 + 0.74 * silk + 0.68 * fibre) + oxide * (edge * edge + 0.32 * vein);
	METALLIC = 0.54;
	ROUGHNESS = 0.24 + 0.32 * fibre - 0.12 * vein;
	CLEARCOAT = 0.51;
	CLEARCOAT_ROUGHNESS = 0.27;
	EMISSION = vec3(0.015, 0.060, 0.115) * vein * (0.21 + edge);
}
