shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never;

// Live empty cabin, seen through the last bay of plating. The surrounding
// world comes into view first beyond the stiffeners, then inside the seam.
uniform sampler2D bay : source_color, filter_linear, repeat_disable;
uniform vec3 observer;
uniform vec3 mouth;
uniform mat3 rim;
uniform float age;
varying vec3 ray;

void vertex() {
	// The battle camera shares this world but must never see the panel.
	if (distance(CAMERA_POSITION_WORLD,observer) > 0.25) {
		VERTEX = vec3(0.0);
	}
	ray = (MODELVIEW_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	vec3 normal = rim[2];
	float scale = dot(mouth,normal) / min(-0.01,dot(ray,normal));
	vec3 p = scale * ray - mouth;
	vec2 local = abs(vec2(dot(p,rim[0]),dot(p,rim[1])));
	float border = max(local.x/1.25,local.y/1.42);
	float panel = 1.0-smoothstep(0.97,1.029,border);
	float overlap = 1.0-smoothstep(0.0,0.093,age);
	float lining = 1.0-smoothstep(0.084,0.225,age);
	ALBEDO = texture(bay,UV).rgb;
	ALPHA = mix(overlap,lining,panel);
}
