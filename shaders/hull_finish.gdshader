shader_type spatial;
// Project along the ship's decks. Flat facets (including diagonal armor)
// keep sharp seams without needing authored UVs, even after a hull split.
uniform sampler2D plates : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec4 base : source_color;
uniform bool vertex_paint;
uniform vec3 finish; // roughness, metal, tile span in metres

varying vec3 local_pos;
varying vec3 local_normal;
uniform float panel_depth = 1.0;

void vertex() {
	local_pos = VERTEX / finish.z;
	local_normal = NORMAL;
	vec3 axis = abs(NORMAL.z) > 0.8 ? vec3(0, 1, 0) : vec3(0, 0, 1);
	TANGENT = normalize(cross(axis, NORMAL));
	BINORMAL = cross(NORMAL, TANGENT);
	UV2 = (VERTEX.xy + VERTEX.z * vec2(0.71, -0.54)) / finish.z;
	if (vertex_paint && !OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}

void fragment() {
	// Choose a projection per fragment on curved bells. Interpolating
	// dot(position, tangent) from the vertices collapses cylindrical UVs.
	vec3 n = normalize(local_normal);
	vec2 side = abs(n.z) > 0.8 ? local_pos.xy : vec2(abs(n.x) > abs(n.y) ? local_pos.y : local_pos.x, local_pos.z);
	vec2 uv = side + vec2(0.37, 0.61);
	vec3 paint = vertex_paint ? COLOR.rgb : base.rgb;
	vec3 panel = texture(plates, uv).rgb;
	vec2 bump = texture(relief, uv).xy * 2.0 - 1.0;
	float dirt = texture(grain, UV2 * 0.64).r;
	float scuff = texture(grain, uv * vec2(5.0, 1.4) + UV2 * 0.17).r;
	panel = mix(vec3(0.9, 0.63, 0.0), panel, panel_depth);
	bump *= panel_depth;
	float edges = clamp(length(bump), 0.0, 1.0);
	float chip = edges * smoothstep(0.41, 0.83, scuff + 0.21 * (dirt - 0.5));
	float bare = clamp(panel.b + chip * 0.74, 0.0, 1.0);
	float dust = clamp(0.35 + 0.8 * dirt + 0.48 * scuff, 0.38, 1.45);
	vec3 steel = OUTPUT_IS_SRGB ? vec3(0.62, 0.65, 0.67) : vec3(0.34, 0.38, 0.41);
	ALBEDO = mix(paint * panel.r, steel, bare) * dust;
	ROUGHNESS = clamp(finish.x * (0.41 + panel.g * 0.7) + 0.18 * (0.5 - scuff) - 0.19 * bare, 0.26, 0.96);
	METALLIC = mix(finish.y, 0.84, bare);
	AO = smoothstep(0.04, 0.55, panel.r);
	AO_LIGHT_AFFECT = 0.5;
	NORMAL_MAP = vec3(0.5 + bump * 0.5, 1.0);
	NORMAL_MAP_DEPTH = 0.84;
}
