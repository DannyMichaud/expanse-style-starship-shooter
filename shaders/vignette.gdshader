shader_type canvas_item;

// g-LOC tunnel vision (grey-out narrowing to black) plus a red hit flash.
uniform float g_amount : hint_range(0.0, 1.0) = 0.0;
uniform float damage : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = UV - 0.5;
	uv.x *= 1.6;
	float r = length(uv);
	float inner = mix(0.95, 0.02, g_amount);
	float outer = inner + mix(0.5, 0.25, g_amount);
	float tunnel = smoothstep(inner, outer, r) * min(1.0, g_amount * 2.5);
	float grey = g_amount * 0.35;
	float a = clamp(tunnel + grey * (1.0 - tunnel) + g_amount * g_amount * 0.6, 0.0, 1.0);
	vec3 col = vec3(0.0);
	float d = damage * smoothstep(0.45, 1.15, r) * 0.5;
	col = mix(col, vec3(0.6, 0.02, 0.0), d / max(a + d, 0.001));
	COLOR = vec4(col, clamp(a + d, 0.0, 1.0));
}
