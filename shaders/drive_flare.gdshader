shader_type spatial;
// Hardware-instanced additive camera-facing glow / anamorphic flare quad
// (matches StandardMaterial3D BILLBOARD_ENABLED + billboard_keep_scale = true).
// All ship drive flares and nozzle glows sharing this material batch into 1 draw call.
render_mode blend_add, unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;

uniform sampler2D glow : source_color, filter_linear, repeat_disable;

// Linear HDR RGB tint (converted from StandardMaterial3D sRGB albedo_color).
instance uniform vec3 tint = vec3(1.0);

varying float transmission;
varying float streak;
varying float aperture;

void vertex() {
	vec2 sz = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 center = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	// A streak only forms when the lens can see into the bell. Derive
	// the aft axis before turning the quad towards the camera.
	vec3 aft = normalize((VIEW_MATRIX * MODEL_MATRIX)[2].xyz);
	float cosine = dot(aft, normalize(-center));
	streak = step(2.0 * sz.y, sz.x);
	aperture = smoothstep(0.80, 0.998, cosine);
	transmission = mix(0.74 * smoothstep(-0.05, 0.73, cosine),
		0.31 * smoothstep(0.67, 0.98, cosine), streak);
	VERTEX = center + vec3(VERTEX.x * sz.x, VERTEX.y * sz.y, 0.0);
}

void fragment() {
	vec4 g = texture(glow, UV);
	// A compact, hot aperture sits within a cooler scattering halo.
	// Preserve the liner silhouette as the camera passes behind a bell.
	vec2 p = 2.0 * UV - 1.0;
	float r2 = dot(p, p);
	float core = exp(-r2 * 104.0);
	float halo = g.a * (0.24 + 0.34 * g.a);
	vec3 bell = vec3(0.62, 0.82, 1.0) * halo + vec3(1.14, 0.97, 0.79) * core * (0.44 + 0.79 * aperture);
	// Keep the optical streak thin at the ends, with a faint blue skirt.
	float line = (0.18 * g.a + 0.82 * exp(-p.y * p.y * 32.0)) * exp(-p.x * p.x * 8.9);
	ALBEDO = tint * mix(bell, vec3(line), streak);
	ALPHA = transmission;
}
