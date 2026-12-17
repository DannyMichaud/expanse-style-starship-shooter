shader_type spatial;
#ifdef SHEARING_SKIN
#include "res://shaders/shearing_skin.gdshaderinc"
#endif
// The glazing remains part of its hull section. These shallow bays give
// the strips a view-dependent interior without spawning lights per pane.
varying vec3 along;
varying vec3 up;
varying float flank;
varying float deck;

void vertex() {
#ifdef SHEARING_SKIN
	seam_point = VERTEX;
	seam_bits = shear_vertex(VERTEX, VERTEX_ID);
#endif
	along = abs(NORMAL.z) > abs(NORMAL.x) ? MODELVIEW_MATRIX[0].xyz : MODELVIEW_MATRIX[2].xyz;
	up = MODELVIEW_MATRIX[1].xyz;
	flank = step(-0.5, UV.y);
	deck = floor(UV.y * 0.5) - 256.0 + 13.0 * sign(NORMAL.x);
	UV.y = mod(UV.y, 2.0);
}

float panel(vec2 p, vec2 radius, vec2 pixel) {
	vec2 edge = 1.0 - smoothstep(radius - pixel, radius + pixel, abs(p));
	return edge.x * edge.y;
}

void fragment() {
#ifdef SHEARING_SKIN
	shear_lip();
#endif
	vec2 run = vec2(UV.x / 1.8, UV.y - 0.5);
	vec2 pixel = max(vec2(0.001), 0.64 * fwidth(run));
	// A long window viewed from far away can be less than a pixel
	// high and still span many resolved frames horizontally.
	float distant = smoothstep(0.13, 0.68, max(pixel.x, pixel.y));
	float bay = floor(run.x);
	float plan = fract(bay * 0.1071 + deck * 0.37);
	float variation = fract((plan + 2.73) * (plan + 17.31));
	vec2 pane = vec2(fract(run.x) - 0.5, run.y);
	float gasket = panel(pane, vec2(0.347,0.443), pixel);
	float opening = panel(pane, vec2(0.294,0.355), pixel);
	float bevel = max(0.0, panel(pane, vec2(0.321,0.405), pixel) - opening);
	// The opaque frame occludes the recessed sill before it covers the
	// farther wall. Slanted strips use projected axes for the view ray.
	vec2 ray = vec2(dot(VIEW, along),dot(VIEW, up)) / max(dot(VIEW, NORMAL),0.19);
	vec2 reveal = pane - ray * vec2(0.066,0.108);
	vec2 room = pane - ray * vec2(0.39,0.68);
	float aperture = opening * panel(reveal, vec2(0.283,0.347), pixel);
	float warm = step(0.51, fract(floor(bay * 0.3333) * 0.573 + deck * 0.274));
	vec3 lamp = mix(vec3(0.53,0.81,1.0), vec3(1.0,0.73,0.42), warm);
	float power = 0.035 + 0.965 * smoothstep(0.22,0.39,variation);
	float strip = panel(room - vec2(0.0,0.231 + 0.12 * plan), vec2(0.41,0.028), pixel);
	float frame = panel(vec2(fract(room.x * 1.45 + variation) - 0.5,room.y), vec2(0.035,1.2),pixel);
	float shelf = smoothstep(-0.25,-0.205,room.y);
	vec2 console = room + vec2(0.32 - 0.56 * variation, 0.087 + plan * 0.145);
	float monitor = panel(console, vec2(0.12,0.087), pixel) * step(0.33,plan);
	float display = panel(console, vec2(0.11,0.072), pixel) * (0.64 + 0.24 * cos(console.y * 147.0));
	float bins = panel(vec2(fract(room.x * 2.6 + plan) - 0.5, room.y), vec2(0.44,0.128), pixel);
	float divider = panel(reveal - ray * vec2(0.16,0.28) - vec2(0.86 * variation - 0.43,0.0),vec2(0.032,0.75),pixel);
	vec3 wall = lamp * (0.085 + 0.24 * shelf + 2.9 * strip + 0.14 * bins) * (1.0 - 0.79 * frame);
	wall = mix(wall,display * vec3(0.16,0.64,1.09),monitor);
	wall *= 1.0 - divider * 0.79;
	float through = smoothstep(0.13,0.83,dot(VIEW, NORMAL));
	vec3 light = aperture * wall * power * 2.1 + 0.019 * opening * lamp;
	float mask = 1.0 - smoothstep(0.18 - pixel.x, 0.38 + pixel.x, abs(pane.x));
	vec3 cabin = lamp * power * mask * 0.86;
	vec3 mean = mix(cabin, vec3(0.203,0.194,0.188), smoothstep(0.28,0.69,pixel.x));
	EMISSION = flank * mix(light, mean * through, distant);
	vec3 trim = vec3(0.031,0.044,0.055) * (0.86 + 0.19 * variation);
	vec3 finish = mix(trim,vec3(0.009,0.015,0.021),gasket) + vec3(0.19,0.204,0.217) * bevel;
	ALBEDO = mix(trim,finish,flank * (1.0 - distant));
	ROUGHNESS = mix(0.54,0.155,opening * flank * (1.0 - distant));
	METALLIC = 0.47;
}
