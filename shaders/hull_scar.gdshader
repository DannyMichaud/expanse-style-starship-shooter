shader_type spatial;
// Pooled local dents and perforations. Lift the ragged metal lip, then let
// residual heat die out while oxide, chipped paint and the breach persist.
render_mode blend_mix, depth_draw_never, cull_back;

global uniform float battle_now;
varying vec4 custom;

float fissure(vec2 p, float seed) {
	float a = atan(p.y, p.x);
	return length(p) * (1.0 + 0.13 * sin(a * 5.0 + seed) + 0.09 * sin(a * 9.0 - seed)
		+ 0.07 * cos(a * 17.0 + seed) + 0.045 * sin(a * 31.0 + seed));
}

void vertex() {
	custom = INSTANCE_CUSTOM;
	float r = fissure(UV * 2.0 - 1.0, custom.y * 61.0);
	float lip = (r - 0.34 * custom.z) * 6.5;
	VERTEX.z += 0.054 * exp(-lip * lip) * custom.z;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float seed = custom.y * 61.0;
	float r = fissure(p, seed);
	float bore = 0.32 * custom.z;
	float hole = custom.z > 0.0 ? 1.0 - smoothstep(bore * 0.82, bore, r) : 0.0;
	float spall = sin(dot(p, vec2(72.0, 55.0)) + seed) * cos(dot(p, vec2(51.0, -82.0)));
	float rim_d = (r - bore - 0.055) / 0.095;
	float rim = exp(-rim_d * rim_d) * (0.7 + 0.3 * spall);
	float scorch = (1.0 - smoothstep(0.36, 0.99, r)) * (1.0 - smoothstep(0.72, 1.0, length(p)));
	ALBEDO = mix(vec3(0.009, 0.007, 0.006), vec3(0.38, 0.30, 0.23), rim) * (1.0 - hole);
	ROUGHNESS = 0.95 - rim * 0.64;
	METALLIC = rim;
	ALPHA = clamp(scorch * 0.94 + hole, 0.0, 1.0);
	float heat = clamp(1.0 - (battle_now - custom.x) / max(custom.w, 0.001), 0.0, 1.0);
	vec3 hot = mix(vec3(1.0, 0.055, 0.004), vec3(1.0, 0.72, 0.37), heat * heat * heat);
	EMISSION = hot * rim * heat * heat * (0.45 + 5.0 * custom.z);
}
