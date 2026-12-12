shader_type spatial;
// Exposed plates. R stores initial heat, G stores carbon deposits and
// B runs from the outer skin through the core to the backing sheet.
render_mode cull_back;

global uniform float battle_now;
uniform float break_time = -1000.0;
varying vec3 obj_pos;

void vertex() {
	obj_pos = VERTEX;
}

void fragment() {
	float age = max(battle_now - break_time, 0.0);
	float depth = COLOR.b;
	float grit = sin(dot(obj_pos,vec3(3.3, 2.3, 4.1))) * sin(dot(obj_pos,vec3(1.1, 2.7, -1.8)));
	float blur = min(fwidth(depth) * 0.65, 0.48);
	float core = smoothstep(0.18 - blur, 0.26 + blur, depth) * (1.0 - smoothstep(0.73 - blur, 0.83 + blur, depth));
	// Long folds cool together. Stable object-space variation keeps each
	// hot spot on its own piece as the separated sections rotate.
	float fold = sin(dot(obj_pos, vec3(0.141, -0.115, 0.096)) + 0.82 * sin(obj_pos.z * 0.23));
	float seam = sin(dot(obj_pos, vec3(-0.093, 0.172, 0.129)));
	float mass = smoothstep(-0.65, 0.87, 0.55 * fold + 0.45 * seam + 0.16 * grit);
	float soot = clamp(0.14 + 0.57 * COLOR.g + 0.39 * core + grit * 0.11 + (1.0 - mass) * 0.17, 0.0, 1.0);
	vec3 steel = mix(vec3(0.39, 0.36, 0.31), vec3(0.13, 0.151, 0.19), depth);
	ALBEDO = mix(steel, vec3(0.022, 0.017, 0.014), soot);
	METALLIC = 0.88 - 0.64 * soot;
	ROUGHNESS = 0.31 + 0.52 * soot;
	// The outer skin flashes, then the backing holds a deeper red.
	float initial = COLOR.r * (0.9 + 0.23 * mass + 0.11 * grit);
	float retained = mass * mass;
	float sheet = exp(-age / (0.45 + 5.4 * retained));
	float backing = exp(-age / (2.1 + 13.0 * retained + depth * 3.1));
	float heat = initial * (0.76 * sheet + (0.23 + 0.12 * depth) * backing);
	heat *= 1.0 - core * 0.61;
	vec3 hot = mix(vec3(0.93, 0.043, 0.004), vec3(1.0, 0.42, 0.075), smoothstep(0.18, 0.68, heat));
	hot = mix(hot, vec3(1.0, 0.86, 0.54), smoothstep(0.69, 1.07, heat));
	EMISSION = hot * heat * heat * 9.0;
}
