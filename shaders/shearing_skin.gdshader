shader_type spatial;
#include "res://shaders/shearing_skin.gdshaderinc"
// Small fittings and unlit surfaces. The main panels and composite
// shells use the same clipping with their own finish shaders.
uniform vec4 base : source_color = vec4(0.1, 0.1, 0.1, 1.0);
uniform vec2 finish;
uniform bool nav_light;

void vertex() {
	if (nav_light && !OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
	seam_point = VERTEX;
	seam_bits = shear_vertex(VERTEX, VERTEX_ID);
}

void fragment() {
	float lip = shear_lip();
	ALBEDO = nav_light ? vec3(0.0) : base.rgb * (1.0 - 0.82 * lip);
	EMISSION = nav_light ? base.rgb * clamp(COLOR.rgb, vec3(0.0), vec3(1.0)) : vec3(0.0);
	METALLIC = finish.x;
	ROUGHNESS = finish.y;
}
