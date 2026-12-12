// Object-space contact shading from the six projections of the intact mesh.
// Texture coordinates match tools/bake_hull_visibility.gd, in hull metres.
uniform sampler2D hull_visibility : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec3 hull_min;
uniform vec3 hull_span_inv;

float sky_access(vec3 pos, vec3 face) {
	if (hull_span_inv.z == 0.0) {
		return 1.0;
	}
	vec3 p = (pos - hull_min) * hull_span_inv;
	vec3 n = abs(face);
	int axis = n.z > max(n.x,n.y) ? 2 : (n.x > n.y ? 0 : 1);
	vec2 plane = axis == 0 ? p.yz : (axis == 1 ? p.xz : p.xy);
	vec2 tile = vec2(float(axis), face[axis] < 0.0 ? 1.0 : 0.0);
	vec2 uv = (tile + mix(vec2(1.0/256.0, 1.0/640.0), vec2(255.0/256.0, 639.0/640.0), plane)) / vec2(3,2);
	vec2 sample_data = texture(hull_visibility, uv).rg;
	float surface = face[axis] < 0.0 ? 1.0 - p[axis] : p[axis];
	// Behind an overhang, keep a little shelter but reject any imprint
	// of its surface relief. Mipmaps can also mix foreground and floor.
	float gap = sample_data.g - surface;
	float visible = mix(sample_data.r, gap > 0.0 ? 0.86 : 1.0, smoothstep(0.004, 0.024, abs(gap)));
	return mix(visible, 1.0, smoothstep(0.045, 0.19, length(fwidth(plane))));
}
