shader_type sky;
// Space backdrop (see space_sky.gdshaderinc). Reuse the baked Earth disc
// until the view resolves finer detail than the bake.

#include "res://shaders/space_sky.gdshaderinc"

uniform sampler2D earth_map : filter_linear, repeat_disable;
uniform bool earth_baked = false;
uniform bool earth_force_baked = false;
uniform float earth_map_size = 1.0;

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col;
	float pixel = max(length(dFdx(d)), length(dFdy(d)));
	if (earth_hit(d)) {
		// Cross the bake resolution gradually. An abrupt switch leaves
		// a visible ring of softened cloud detail during a zoom.
		float blend = earth_baked ? (earth_force_baked ? 1.0 :
				smoothstep(0.61, 0.92, pixel / earth_map_texel(earth_map_size))) : 0.0;
		col = vec3(0.0);
		if (blend < 1.0) {
			col = earth_color(d);
		}
		if (blend > 0.0) {
			vec3 baked = rgbm_decode(textureLod(earth_map, earth_map_uv(d), 0.0));
			col = mix(col, baked, blend);
		}
	} else if (AT_CUBEMAP_PASS) {
		// The direct light already represents the solar disc. The wide
		// photographic glow and the bright point stars belong to the
		// visible sky only, especially when filtering for rough metals.
		col = vec3(0.0);
	} else {
		col = space_color(d, pixel);
	}
	COLOR = limb_halo(col, d);
	if (AT_CUBEMAP_PASS) {
		// Recover the bright side of the disc for indirect illumination.
		COLOR *= 3.12;
	}
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// The RGBM bake stores linear radiance in either backend. Only the
	// compatibility sky expects the display transfer function here.
	COLOR = mix(1.055 * pow(max(COLOR, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055,
			COLOR * 12.92, lessThan(COLOR, vec3(0.0031308)));
	#endif
}
