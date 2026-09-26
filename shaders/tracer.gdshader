shader_type spatial;
// Projectile tracer streak flown on the GPU. Each MultiMesh instance holds a
// round's launch data: origin = position at time t0, basis x = velocity,
// INSTANCE_CUSTOM.r = t0 and .g = 1 while the round lives (0 = free slot).
// Rounds fly straight, so the CPU writes an instance only when a round is
// fired or removed; the streak is stretched and thickened with camera
// distance so it stays visible at any range.
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

uniform vec4 color : source_color = vec4(1.0);
uniform float now = 0.0;          // battle time of the rendered frame
uniform float min_width = 0.35;
uniform float width_per_m = 0.0011;
uniform float min_length = 18.0;
uniform float length_per_m = 0.012;

void vertex() {
	vec3 v = MODEL_MATRIX[0].xyz;
	float sp = length(v);
	if (INSTANCE_CUSTOM.g < 0.5 || sp < 1.0) {
		VERTEX = vec3(0.0, 0.0, 1.0);   // behind the camera: clipped
	} else {
		vec3 p = MODEL_MATRIX[3].xyz + v * (now - INSTANCE_CUSTOM.r);
		vec3 cam = INV_VIEW_MATRIX[3].xyz;
		float d = length(p - cam);
		float w = max(min_width, d * width_per_m);
		float l = max(min_length, d * length_per_m);
		vec3 dir = v / sp;
		vec3 up = abs(dir.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 x = normalize(cross(up, dir));
		vec3 y = cross(dir, x);
		vec3 world = p - dir * (l * 0.5) + x * (VERTEX.x * w) + y * (VERTEX.y * w) + dir * (VERTEX.z * l);
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	}
}

void fragment() {
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
