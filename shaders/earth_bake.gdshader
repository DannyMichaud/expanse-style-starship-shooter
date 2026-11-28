shader_type canvas_item;
render_mode blend_disabled;
// Renders the Earth's disc into the earth_map of space_sky.gdshader, once
// (see SpaceSky). Alpha carries the RGBM scale, so blending must stay off.

#include "res://shaders/space_sky.gdshaderinc"

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	if (dot(q, q) > 1.12) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0 / 255.0);
	} else {
		COLOR = rgbm_encode(earth_color(earth_map_dir(UV)));
	}
}
