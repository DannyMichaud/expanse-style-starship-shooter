shader_type sky;
// The 3x2 atlas is rendered from a closed flight deck at a crew member's
// eye level. Godot filters these radiances into the suit's reflection mips.
uniform sampler2D room : source_color, repeat_disable, filter_linear;

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 a = abs(d);
	vec2 uv;
	vec2 tile;
	if (a.x >= max(a.y,a.z)) {
		tile = d.x > 0.0 ? vec2(0.0) : vec2(1.0,0.0);
		uv = vec2(sign(d.x) * d.z, -d.y) / a.x;
	} else if (a.y > a.z) {
		tile = d.y > 0.0 ? vec2(2.0,0.0) : vec2(0.0,1.0);
		uv = vec2(-sign(d.y) * d.x, d.z) / a.y;
	} else {
		tile = d.z > 0.0 ? vec2(1.0) : vec2(2.0,1.0);
		uv = vec2(-sign(d.z) * d.x, -d.y) / a.z;
	}
	vec2 at = tile + clamp(uv * 0.5 + 0.5, 0.001, 0.999);
	vec3 rgb = textureLod(room, at / vec2(3.0,2.0), 0.0).rgb;
	// Let the lamp covers rise above the exposure of the paint.
	float lamp = smoothstep(0.58, 0.94, dot(rgb, vec3(0.24,0.61,0.15)));
	COLOR = rgb * (0.57 + 4.9 * lamp);
}
