shader_type spatial;
// Project onto each facet in metres. A shared atlas carries the seams and
// relief. Separate scales keep finish, wear and individual scratches apart.
uniform sampler2D plates : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D abrasion : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 base : source_color;
uniform bool vertex_paint;
uniform bool heat_treated;
uniform vec3 finish; // roughness, metal, tile span in metres
uniform float panel_depth = 1.0;
varying vec3 point;
varying vec3 face_normal;

void vertex() {
	point = VERTEX;
	face_normal = NORMAL;
	// Construct tangents for the selected projection, including its
	// handedness. Opposite walls must agree on which edge catches light.
	vec3 a = abs(NORMAL);
	bool cap = a.z > max(a.x, a.y);
	vec3 u = !cap && a.x > a.y ? vec3(0, 1, 0) : vec3(1, 0, 0);
	vec3 v = cap ? vec3(0, 1, 0) : vec3(0, 0, 1);
	TANGENT = normalize(u - NORMAL * dot(u, NORMAL));
	BINORMAL = cross(NORMAL, TANGENT) * sign(dot(cross(NORMAL, TANGENT), v));
	if (vertex_paint && !OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}

void fragment() {
	vec3 n = abs(face_normal);
	vec2 side = n.z > max(n.x, n.y) ? point.xy : vec2(n.x > n.y ? point.y : point.x, point.z);
	vec2 uv = side / finish.z + vec2(0.37, 0.61);
	vec3 paint = vertex_paint ? COLOR.rgb : base.rgb;
	vec3 panel = texture(plates, uv).rgb;
	vec2 bump = texture(relief, uv).xy * 2.0 - 1.0;
	vec2 p = point.xy + point.z * vec2(0.71, -0.54);
	float dust = texture(grain, p * 0.038).r;
	float pits = texture(grain, side * 1.93 + p * 0.083).r;
	float polish = texture(grain, side * vec2(0.75, 0.094)).r;
	float marks = texture(abrasion, side * 0.27 + p * 0.056).r;
	float scoring = texture(abrasion, side.yx * vec2(-0.12, 0.78)).r;
	float scratch = max(marks, scoring * 0.7);
	panel = mix(vec3(0.91, 0.63, 0.0), panel, panel_depth);
	bump *= panel_depth;
	float edge = clamp(length(bump) * 1.37, 0.0, 1.0);
	float chips = smoothstep(0.59, 0.79, pits + 0.53 * (dust - 0.5));
	float bare = clamp(panel.b + edge * chips * 0.48 + scratch * 0.41, 0.0, 1.0);
	vec3 steel = OUTPUT_IS_SRGB ? vec3(0.62, 0.65, 0.67) : vec3(0.34, 0.38, 0.41);
	float age = clamp(0.42 * dust + 0.31 * polish + 0.27 * pits, 0.0, 1.0);
	vec3 primer = vec3(0.11, 0.074, 0.049);
	float stain = smoothstep(0.58, 0.94, age + 0.17 * edge);
	paint = mix(paint, primer, stain * panel_depth * 0.42);
	// Temper colours on the hotter refractory nozzle liners.
	if (heat_treated) {
		float hue = sin(point.z * 2.6 + 4.1 * dust + polish);
		paint *= mix(vec3(0.68, 0.84, 1.22), vec3(1.28, 0.81, 0.54), 0.5 + 0.5 * hue);
	}
	ALBEDO = mix(paint * panel.r, steel, bare) * (0.45 + age * 0.94);
	ROUGHNESS = clamp(finish.x * (0.53 + panel.g * 0.65) + 0.29 * (0.5 - polish) - 0.21 * bare + 0.12 * stain, 0.22, 0.95);
	METALLIC = mix(finish.y, 0.86, bare);
	AO = smoothstep(0.04, 0.54, panel.r) * (1.0 - 0.13 * edge);
	AO_LIGHT_AFFECT = 0.6;
	// Fine rolled-metal waviness breaks up mirror-flat highlights.
	vec2 tooth = vec2(polish, pits) - 0.5;
	NORMAL_MAP = vec3(0.5 + 0.5 * bump + tooth * 0.043, 1.0);
	NORMAL_MAP_DEPTH = 0.82;
}
