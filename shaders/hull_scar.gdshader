shader_type spatial;
// A single pooled disc per hit. UV is the undeformed radial coordinate,
// with +X pointing downrange. The custom data rides along on detached hulls.
render_mode blend_mix, depth_draw_never, cull_back;
global uniform float battle_now;
uniform sampler2D damage_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D hull_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying vec4 custom;
varying float diameter;

void vertex() {
	custom = INSTANCE_CUSTOM;
	diameter = length(MODEL_MATRIX[2].xyz);
	float seed = custom.y * 61.0;
	float size = abs(custom.z);
	float r = length(UV);
	float a = atan(UV.y, UV.x + 0.00001);
	float shear = 0.17 * sin(a * 5.0 + seed) + 0.096 * sin(a * 9.0 - seed) + 0.075 * cos(a * 3.0 + seed);
	float fold = 0.5 + 0.5 * sin(7.0 * a + 1.9 * sin(a * 3.0) + seed);
	float wall = smoothstep(0.19, 0.344, r) * (1.0 - smoothstep(0.344, 0.56, r));
	float exit_scale = custom.z < 0.0 ? 1.0 : 0.58;
	// Compress the bore and lip of glancing hits without shrinking the soot.
	float relief = 1.0 - smoothstep(0.39, 0.83, r);
	VERTEX.xy *= 1.0 + relief * (mix(0.42, 1.0 + shear, size) - 1.0);
	VERTEX.z += wall * size * exit_scale * (0.024 + 0.101 * fold) * (1.0 + 0.22 * cos(a));
}

void fragment() {
	vec2 p = UV;
	float r = length(p);
	float a = atan(p.y, p.x + 0.00001);
	float seed = custom.y * 61.0;
	float size = abs(custom.z);
	float pixel = max(fwidth(r), 0.0001);
	float detail = 1.0 - smoothstep(0.016, 0.10, pixel);
	float grain = 3.1 * (texture(damage_noise, p * 2.7 + seed).r - 0.5);
	grain += 1.6 * (texture(damage_noise, p * 6.4 - seed).r - 0.5);
	grain = clamp(grain, -1.0, 1.0);
	float ripple = sin(31.0 * a + seed + 1.2 * sin(23.0 * a));
	float edge = r - 0.012 * detail * (grain + ripple);
	float hole = (1.0 - smoothstep(0.225, 0.261 + pixel, edge)) * smoothstep(0.0, 0.36, size);
	// Follow individual splits from the folded rim out into the paint.
	float turn = 7.0 * a + seed + 1.9 * sin(3.0 * a) + 0.18 * grain;
	float split = fract(turn / 6.283185 + 0.75) - 0.5;
	float fork = abs(split - 0.64 * max(0.0, edge - 0.44));
	float seam = min(abs(split), fork + 0.007);
	float jag = 0.09 * sin(3.0 * a + seed) + 0.09 * grain;
	float reach = 1.0 - smoothstep(0.49 + jag, 0.72 + jag, r);
	float crack = (1.0 - smoothstep(0.004, 0.025 + pixel, seam)) * reach * size * detail;
	float root = 1.0 - smoothstep(0.0, 0.14, abs(edge - 0.343));
	float chip = smoothstep(0.48, 0.88, grain + ripple * 0.18) * reach * detail;
	float metal = clamp((root + chip * 0.67) * (1.0 - crack), 0.0, 1.0);
	float soot = 1.0 - smoothstep(0.43, 0.89 + 0.06 * sin(a * 11.0 + seed) + 0.04 * grain, r);
	float fraction = clamp((battle_now - custom.x) / max(custom.w, 0.001), 0.0, 1.0);
	float heat = max(0.0, 1.0 - fraction * (1.34 + 0.26 * grain + 0.22 * cos(turn)));
	float glow = root * root * (0.12 + 0.88 * smoothstep(-0.49, 0.64, grain + 0.56 * sin(turn)));
	vec3 steel = mix(vec3(0.21, 0.117, 0.062), vec3(0.34, 0.36, 0.39), smoothstep(0.12, 0.81, fraction));
	// Clip the mark where its supporting opaque plate ends. Account for
	// both the raised lip and the longer sight line at grazing angles.
	float depth = texture(hull_depth, SCREEN_UV).r;
	float ndc = mix(CLIP_SPACE_FAR, 1.0, depth);
	vec4 support = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, ndc, 1.0);
	float gap = VERTEX.z - support.z / max(support.w, 0.0000001);
	float plane = max(0.06, abs(dot(VIEW, NORMAL)));
	float limit = max(0.04, diameter * (0.057 + 0.14 * root));
	float backed = 1.0 - smoothstep(limit, limit * 1.4, gap * plane);
	vec3 normal = cross(dFdx(VERTEX), dFdy(VERTEX));
	float sign_z = dot(normal, NORMAL) < 0.0 ? -1.0 : 1.0;
	NORMAL = normalize(NORMAL * 0.000001 + normal * sign_z);
	ALBEDO = mix(vec3(0.012, 0.009, 0.008), steel, metal) * (1.0 - hole) * (1.0 - crack);
	ROUGHNESS = 0.93 - 0.62 * metal;
	METALLIC = metal;
	ALPHA = backed * clamp(soot * 0.9 + hole + crack + chip, 0.0, 1.0);
	vec3 hot = mix(vec3(1.0, 0.045, 0.003), vec3(1.0, 0.58, 0.19), pow(heat, 5.0));
	EMISSION = hot * (glow + 0.24 * crack) * heat * heat * (0.24 + 3.5 * size) * (1.0 - hole);
}
