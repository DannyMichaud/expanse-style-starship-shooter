// Object-space contact shading from the six projections of the intact mesh.
// Texture coordinates match tools/bake_hull_visibility.gd, in hull metres.
uniform sampler2D hull_visibility : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec3 hull_min;
uniform vec3 hull_span_inv;

float projected_access(int axis, vec2 plane, vec2 dx, vec2 dy, float surface, bool reverse) {
	vec2 tile = vec2(float(axis), reverse ? 1.0 : 0.0);
	vec2 inset = 1.0 / vec2(256.0, 640.0);
	vec2 scale = (1.0 - 2.0 * inset) / vec2(3.0, 2.0);
	vec2 uv = (tile + inset) / vec2(3.0, 2.0) + plane * scale;
	vec2 sample_data = textureGrad(hull_visibility, uv, dx * scale, dy * scale).rg;
	// Behind an overhang, keep a little shelter but reject any imprint
	// of its surface relief. Mipmaps can also mix foreground and floor.
	float gap = sample_data.g - (reverse ? 1.0 - surface : surface);
	float visible = mix(sample_data.r, gap > 0.0 ? 0.86 : 1.0, smoothstep(0.004, 0.024, abs(gap)));
	return mix(visible, 1.0, smoothstep(0.045, 0.19, length(abs(dx) + abs(dy))));
}

float sky_access(vec3 pos, vec3 face) {
	if (hull_span_inv.z == 0.0) {
		return 1.0;
	}
	vec3 p = (pos - hull_min) * hull_span_inv;
	// Derive the footprint before choosing a face. Taking derivatives
	// across atlas tiles selects a very coarse mip at a curved fold.
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	vec3 n = abs(face);
	float peak = max(0.001, max(n.z, max(n.x, n.y)));
	vec3 w = smoothstep(vec3(0.48 * peak), vec3(peak), n);
	// Crossfade at grazing folds. A flat hull still takes just one tap.
	float light = 0.0;
	if (w.x > 0.0) {
		light += w.x * projected_access(0, p.yz, dx.yz, dy.yz, p.x, face.x < 0.0);
	}
	if (w.y > 0.0) {
		light += w.y * projected_access(1, p.xz, dx.xz, dy.xz, p.y, face.y < 0.0);
	}
	if (w.z > 0.0) {
		light += w.z * projected_access(2, p.xy, dx.xy, dy.xy, p.z, face.z < 0.0);
	}
	return light / max(0.001, w.x + w.y + w.z);
}
