shader_type spatial;
// MultiMesh-batched Epstein drive nozzle glow billboards (RenderLod).
// Instance layout:
//   MODEL_MATRIX[3].xyz = interpolated world nozzle position
//   MODEL_MATRIX[0].x   = quad diameter in meters
//   INSTANCE_CUSTOM.rgb = linear HDR RGB glow tint
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

uniform sampler2D glow : source_color, filter_linear, repeat_disable;

varying vec3 tint;

void vertex() {
	float sz = MODEL_MATRIX[0].x;
	if (sz <= 0.0) {
		VERTEX = vec3(0.0, 0.0, 1.0);
		tint = vec3(0.0);
	} else {
		vec3 center = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
		VERTEX = center + vec3(VERTEX.x * sz, VERTEX.y * sz, 0.0);
		tint = INSTANCE_CUSTOM.rgb;
	}
}

void fragment() {
	vec4 g = texture(glow, UV);
	ALBEDO = tint * g.rgb;
	ALPHA = g.a;
}
