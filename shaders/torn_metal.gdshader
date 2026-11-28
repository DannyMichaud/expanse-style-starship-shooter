shader_type spatial;
// Torn edges of a hull that broke apart (HullFracture): raw sooty metal that
// glows white-orange where it tore at `break_time` and cools to dull red and
// then dark on the GPU. COLOR.r = how hot that bit tore, COLOR.g = soot.
render_mode cull_back;

global uniform float battle_now;
uniform float break_time = -1000.0;

varying vec3 obj_pos;

void vertex() {
	obj_pos = VERTEX;
}

void fragment() {
	float age = max(battle_now - break_time, 0.0);
	float flick = 0.85 + 0.15 * sin(obj_pos.x * 3.1 + obj_pos.y * 2.3 + obj_pos.z * 1.7 + age * 6.0);
	float heat = COLOR.r * exp(-age / 9.0) * flick;
	// The thinnest bits stay red-hot longest along the edge.
	heat = max(heat, COLOR.r * 0.35 * exp(-age / 30.0));
	ALBEDO = mix(vec3(0.3, 0.29, 0.28), vec3(0.04, 0.035, 0.03), COLOR.g);
	METALLIC = 0.75;
	ROUGHNESS = 0.5;
	vec3 hot = mix(vec3(0.85, 0.12, 0.02), vec3(1.0, 0.75, 0.42), clamp(heat * 1.4 - 0.2, 0.0, 1.0));
	EMISSION = hot * heat * heat * 7.0;
}
