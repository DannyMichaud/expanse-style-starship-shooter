shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Each rigid part shares a unit sphere. Exponents below one give the
// chest plate, visor surround and boots a rounded rectangular profile.
varying vec3 finish;
void vertex() {
	float exponent = INSTANCE_CUSTOM.x;
	vec3 p = VERTEX;
	vec3 a = max(abs(p), vec3(0.00001));
	VERTEX = sign(p) * pow(a, vec3(exponent));
	NORMAL = normalize(sign(p) * pow(a, vec3(2.0 - exponent)));
	finish = INSTANCE_CUSTOM.yzw;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = finish.x;
	METALLIC = finish.y;
	EMISSION = COLOR.rgb * finish.z;
	if (finish.x < 0.2) {
		vec3 reflection = reflect(-VIEW, NORMAL);
		float rim = pow(1.0 - max(0.0, dot(VIEW, NORMAL)), 3.0);
		float strip = smoothstep(0.955, 1.0, dot(reflection, normalize(vec3(0.44, 0.62, 0.65))));
		EMISSION += vec3(0.22, 0.58, 0.85) * (rim * 0.24 + strip * 0.65);
	}
}
