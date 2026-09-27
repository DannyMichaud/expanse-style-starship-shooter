shader_type spatial;
// Railgun slug head flown on the GPU, with the instance layout of
// tracer.gdshader (origin = position at time t0, basis x = velocity,
// INSTANCE_CUSTOM.r = t0, .g = 1 while the slug lives). Drawn as a
// camera-facing teardrop, as on the show: a cyan-white core in a violet halo,
// its tail pointing back along the slug's path (shorter when seen head-on).
// Sized with camera distance so a slug stays visible at any range.
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

global uniform float battle_now;   // battle time of the rendered frame
uniform vec3 core : source_color = vec3(0.85, 1.0, 1.0);
uniform vec3 halo : source_color = vec3(0.46, 0.46, 0.77);
uniform float energy = 5.0;
uniform float min_radius = 2.5;      // m
uniform float radius_per_m = 0.002;  // of camera distance
uniform float stretch = 4.0;         // tail length in head radii, seen side-on

varying vec2 q;        // x across (-1..1), y along (1 = nose, -tail = tail end), in head radii
varying float tail;

void vertex() {
	vec3 v = MODEL_MATRIX[0].xyz;
	float sp = length(v);
	if (INSTANCE_CUSTOM.g < 0.5 || sp < 1.0) {
		VERTEX = vec3(0.0, 0.0, 1.0);   // behind the camera: clipped
	} else {
		vec3 p = MODEL_MATRIX[3].xyz + v * (battle_now - INSTANCE_CUSTOM.r);
		vec3 c = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
		float r = max(min_radius, -c.z * radius_per_m);
		vec2 d = (VIEW_MATRIX * vec4(v / sp, 0.0)).xy;
		float dl = length(d);
		d = dl > 1e-3 ? d / dl : vec2(1.0, 0.0);
		tail = 1.0 + (stretch - 1.0) * clamp(dl, 0.0, 1.0);
		// QuadMesh corners are at +-0.5: x across the path, y along it.
		q = vec2(VERTEX.x * 2.0, mix(-tail, 1.0, VERTEX.y + 0.5));
		VERTEX = c + vec3((vec2(-d.y, d.x) * q.x + d * q.y) * r, 0.0);
	}
}

void fragment() {
	// Half-width of the teardrop at this point along it: a round nose, then a
	// straight taper to the tail.
	float w = q.y >= 0.0 ? sqrt(max(0.0, 1.0 - q.y * q.y)) : 1.0 + q.y / tail;
	float f = clamp(1.0 - abs(q.x) / max(w, 1e-3), 0.0, 1.0) * clamp(w * 4.0, 0.0, 1.0);
	float head = clamp(1.0 + q.y * 1.5, 0.0, 1.0);   // the core stays near the nose
	ALBEDO = (halo * pow(f, 1.5) + core * pow(f, 4.0) * head * 2.0) * energy;
	ALPHA = 1.0;
}
