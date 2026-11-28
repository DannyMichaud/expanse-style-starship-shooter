shader_type sky;
// Space backdrop (see space_sky.gdshaderinc). The Earth's disc costs dozens of
// noise octaves per pixel, so once SpaceSky has baked it into earth_map it is
// sampled instead, unless the view is zoomed in past the map's resolution.

#include "res://shaders/space_sky.gdshaderinc"

uniform sampler2D earth_map : filter_linear, repeat_disable;
uniform bool earth_baked = false;
uniform bool earth_force_baked = false;
uniform float earth_map_size = 1.0;

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col;
	if (earth_hit(d)) {
		float pixel = max(length(dFdx(d)), length(dFdy(d)));
		if (earth_baked && (earth_force_baked || pixel > earth_map_texel(earth_map_size) * 0.75)) {
			col = rgbm_decode(textureLod(earth_map, earth_map_uv(d), 0.0));
		} else {
			col = earth_color(d);
		}
	} else {
		col = space_color(d);
	}
	COLOR = limb_halo(col, d);
}
