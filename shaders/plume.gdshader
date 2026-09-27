shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// Epstein drive plume. Mesh is a unit-height cone along local Y
// (y = +0.5 at the nozzle, -0.5 at the tail after the ship's rotation).
uniform float intensity = 1.0;
uniform vec3 core_color : source_color = vec3(0.85, 0.92, 1.0);
uniform vec3 edge_color : source_color = vec3(0.35, 0.45, 1.0);
// Colour the plume cools to toward its tail, blended in by tail_mix (0 = off).
uniform vec3 tail_color : source_color = vec3(0.35, 0.45, 1.0);
uniform float tail_mix = 0.0;

varying float along;

void vertex() {
	along = 0.5 - VERTEX.y; // 0 at nozzle, 1 at tail
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float core = pow(facing, 2.5);
	float fade = pow(1.0 - clamp(along, 0.0, 1.0), 1.6);
	vec3 col = mix(edge_color, core_color, core) * (0.6 + 2.4 * core);
	col = mix(col, tail_color * (0.6 + 1.4 * core), clamp(along * tail_mix, 0.0, 1.0));
	ALBEDO = col * fade * intensity * 1.6;
	ALPHA = 1.0;
}
