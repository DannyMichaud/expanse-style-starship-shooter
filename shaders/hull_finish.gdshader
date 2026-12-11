shader_type spatial;
// Project onto each facet in metres. A shared atlas carries the seams and
// relief. Separate scales keep finish, wear and individual scratches apart.
uniform sampler2D plates : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D abrasion : filter_linear_mipmap_anisotropic, repeat_enable;
// All three scans are sampled as data. The red channel carries most of
// the exposed substrate, green the luminance of the undamaged coating.
uniform sampler2D coating : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scuff : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rolled : filter_linear_mipmap_anisotropic, repeat_enable;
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
	// A separate fitting interrupts the underlying armour seams. Store
	// that flag in vertex alpha to avoid adding a draw call per hull.
	float plating = panel_depth * (vertex_paint ? COLOR.a : 1.0);
	panel = mix(vec3(0.91, 0.63, 0.0), panel, plating);
	bump *= plating;
	// Keep the 3D armour plates legible from a distance. Fade the very
	// narrow panel lips as their footprint drops below a pixel.
	float pixel = max(length(dFdx(uv)), length(dFdy(uv))) * 1024.0;
	float detail = 1.0 - smoothstep(1.2, 9.0, pixel);
	float relief_scale = 1.0 - smoothstep(4.0, 16.0, pixel);
	panel = mix(vec3(0.85, 0.6, 0.0), panel, relief_scale);
	bump *= relief_scale;
	float edge = clamp(length(bump) * 1.12, 0.0, 1.0);
	vec2 mill = side * vec2(0.134, 0.092) + vec2(0.27, 0.64);
	mill += (1.0 - plating) * (vec2(0.17, 0.28) + 0.28 * mill);
	vec3 sheet = texture(coating, mill).rgb;
	// Resolve corrosion at arm's length. At fleet scale only long, uneven
	// runs of paint and residue remain visible.
	vec3 wash = texture(coating, side * vec2(0.014, 0.0068) + vec2(0.52, 0.11)).rgb;
	float sheen = texture(scuff, mill).r - 0.284;
	vec2 tooth = texture(rolled, mill).xy * 2.0 - 1.0;
	float chips = smoothstep(0.20, 0.52, sheet.r + 0.055 * (dust - 0.5));
	float wear = smoothstep(0.61, 0.86, pits + 0.44 * (dust - 0.5));
	float bare = clamp(chips * (0.28 + 0.48 * detail) + (panel.b + edge * wear * 0.19 + scratch * 0.34) * detail, 0.0, 1.0);
	vec3 steel = OUTPUT_IS_SRGB ? vec3(0.59, 0.62, 0.65) : vec3(0.30, 0.34, 0.38);
	float age = 0.52 * dust + 0.39 * polish + 0.09 * pits;
	float stain = smoothstep(0.56, 0.84, age + 0.19 * edge);
	paint *= mix(vec3(1.0), vec3(0.75, 0.62, 0.51), stain * panel_depth);
	// Temper colours on the hotter refractory nozzle liners.
	if (heat_treated) {
		float hue = sin(point.z * 2.6 + 4.1 * dust + polish);
		paint *= mix(vec3(0.68, 0.84, 1.22), vec3(1.28, 0.81, 0.54), 0.5 + 0.5 * hue);
	}
	float value = 1.0 + mix(1.1, 3.6, relief_scale) * (sheet.g - 0.244);
	value += clamp(3.1 * (wash.g - 0.244), -0.19, 0.22) + 0.55 * (age - 0.5);
	value = clamp(value, 0.43, 1.6);
	// Stencil paint still wears through to darker primer.
	float chalk = smoothstep(0.38, 0.68, min(paint.r, min(paint.g, paint.b)));
	paint *= 1.0 - chalk * 0.5 * smoothstep(0.56, 0.74, pits + 0.18 * (polish - 0.5));
	ALBEDO = mix(paint * panel.r * value, steel, bare);
	ROUGHNESS = clamp(finish.x * (0.44 + panel.g * 0.54) + 0.96 * sheen + 0.18 * (0.5 - polish) - 0.16 * bare + 0.12 * stain, 0.22, 0.92);
	METALLIC = mix(finish.y, 0.83, bare);
	AO = smoothstep(0.04, 0.54, panel.r) * (1.0 - 0.27 * edge);
	AO_LIGHT_AFFECT = 0.78;
	vec2 normal = bump * (0.48 + 0.36 * detail) + 1.45 * tooth + 0.075 * (vec2(polish, pits) - 0.5);
	NORMAL_MAP = vec3(0.5 + 0.5 * normal, 1.0);
}
