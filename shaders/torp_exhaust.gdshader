shader_type spatial;
// A burning torpedo's exhaust seen from afar: a golden streak trailing the
// nozzle along the node's +Z, white-hot at the nozzle and fading out behind.
// Drawn on a unit QuadMesh as a ribbon turned to face the camera about the
// flight axis, and sized with camera distance (like the tracers) so a
// torpedo keeps reading as a missile with a tail at any range. It fades in
// past `fade_near`, where the 3D plume on the torpedo takes over.
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

uniform vec3 hot : source_color = vec3(1.0, 0.95, 0.8);
uniform vec3 cool : source_color = vec3(1.0, 0.5, 0.12);
uniform float energy = 3.0;
uniform float min_length = 16.0;     // m
uniform float length_per_m = 0.13;   // of camera distance
uniform float min_width = 1.6;       // m, half-width at the nozzle
uniform float width_per_m = 0.004;
uniform float fade_near = 120.0;     // m: nothing this close, full strength by 4x this

varying float along;   // 0 at the nozzle, 1 at the tail
varying float across;  // -1..1
varying float fade;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 back = normalize(MODEL_MATRIX[2].xyz);
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	float d = length(origin - cam);
	float l = max(min_length, d * length_per_m);
	float w = max(min_width, d * width_per_m);
	vec3 side = cross(back, origin - cam);
	float sl = length(side);
	side = sl > 1e-4 ? side / sl : vec3(1.0, 0.0, 0.0);
	// QuadMesh corners at +-0.5: y runs along the streak, x across it.
	along = 0.5 - VERTEX.y;
	across = VERTEX.x * 2.0;
	fade = smoothstep(fade_near, fade_near * 4.0, d);
	vec3 world = origin + back * (along * l) + side * (across * w * (1.0 - 0.6 * along));
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
}

void fragment() {
	float core = 1.0 - abs(across);
	float tail = pow(1.0 - along, 1.8);
	vec3 col = mix(cool, hot, pow(1.0 - along, 3.0) * core);
	ALBEDO = col * energy * tail * core * core * fade;
	ALPHA = 1.0;
}
