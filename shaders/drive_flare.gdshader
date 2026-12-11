shader_type spatial;
// Hardware-instanced additive camera-facing glow / anamorphic flare quad
// (matches StandardMaterial3D BILLBOARD_ENABLED + billboard_keep_scale = true).
// All ship drive flares and nozzle glows sharing this material batch into 1 draw call.
render_mode blend_add, unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;

uniform sampler2D glow : source_color, filter_linear, repeat_disable;

// Linear HDR RGB tint (converted from StandardMaterial3D sRGB albedo_color).
instance uniform vec3 tint = vec3(1.0);

varying float transmission;

void vertex() {
	vec2 sz = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 center = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	// A streak only forms when the lens can see into the bell. Derive
	// the aft axis before turning the quad towards the camera.
	vec3 aft = normalize((VIEW_MATRIX * MODEL_MATRIX)[2].xyz);
	float cosine = dot(aft, normalize(-center));
	transmission = sz.x > 2.0 * sz.y ? 0.47 * smoothstep(0.64, 0.98, cosine) : 0.76 * smoothstep(-0.05, 0.73, cosine);
	VERTEX = center + vec3(VERTEX.x * sz.x, VERTEX.y * sz.y, 0.0);
}

void fragment() {
	vec4 g = texture(glow, UV);
	ALBEDO = tint * g.rgb;
	ALPHA = g.a * (0.32 + 0.68 * g.a) * transmission;
}
