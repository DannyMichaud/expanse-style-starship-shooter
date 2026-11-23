shader_type spatial;
// Hardware-instanced additive camera-facing glow / anamorphic flare quad
// (matches StandardMaterial3D BILLBOARD_ENABLED + billboard_keep_scale = true).
// All ship drive flares and nozzle glows sharing this material batch into 1 draw call.
render_mode blend_add, unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;

uniform sampler2D glow : source_color, filter_linear, repeat_disable;

// Linear HDR RGB tint (converted from StandardMaterial3D sRGB albedo_color).
instance uniform vec3 tint = vec3(1.0);

void vertex() {
	vec2 sz = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 center = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	VERTEX = center + vec3(VERTEX.x * sz.x, VERTEX.y * sz.y, 0.0);
}

void fragment() {
	vec4 g = texture(glow, UV);
	ALBEDO = tint * g.rgb;
	ALPHA = g.a;
}
