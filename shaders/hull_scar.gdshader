shader_type spatial;
// Scorch mark / breach hole on a hull plate. One quad per scar via MultiMesh:
// INSTANCE_CUSTOM.x = battle time created, .y = random seed,
// .z = hole fraction (0 = scorch only, 1 = punched-through breach),
// .w = cool duration in seconds (cools on GPU at display rate, 0 CPU updates).
render_mode blend_mix, depth_draw_never, cull_back, specular_disabled;

global uniform float battle_now;

varying vec4 custom;

void vertex() {
	custom = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float ang = atan(p.y, p.x);
	float seed = custom.y * 61.0;
	// Ragged outline: sum of a few angular harmonics.
	float wob = 0.12 * sin(ang * 3.0 + seed) + 0.08 * sin(ang * 7.0 + seed * 1.7) + 0.05 * sin(ang * 13.0 + seed * 2.3);
	float r = length(p) / (0.85 + wob);
	if (r > 1.0) {
		discard;
	}
	float hole_r = 0.3 * custom.z;
	float hole = 1.0 - smoothstep(hole_r * 0.8, hole_r, r);
	float scorch = 1.0 - smoothstep(0.55, 1.0, r);
	vec3 soot = mix(vec3(0.02, 0.018, 0.016), vec3(0.09, 0.08, 0.07), smoothstep(0.3, 1.0, r));
	ALBEDO = mix(soot, vec3(0.0), hole);
	ROUGHNESS = 0.95;
	ALPHA = clamp(scorch * 0.95 + hole, 0.0, 1.0);
	// Fresh breaches glow at the torn rim and cool through orange to dark on GPU.
	float heat = clamp(1.0 - (battle_now - custom.x) / max(custom.w, 0.001), 0.0, 1.0);
	float rd = (r - hole_r - 0.08) / 0.18;   // not pow(): NaN for a negative base
	float rim = exp(-rd * rd) * (0.35 + 0.65 * custom.z);
	vec3 hot = mix(vec3(1.0, 0.25, 0.05), vec3(1.0, 0.75, 0.4), heat);
	EMISSION = hot * rim * heat * heat * 6.0;
}
