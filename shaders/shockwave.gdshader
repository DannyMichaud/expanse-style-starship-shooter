shader_type spatial;
// Expanding ejecta in vacuum. The mesh encodes the front and back of
// each particle trail in 3D. Only its width is projected toward the eye.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform vec3 color : source_color = vec3(0.54, 0.71, 1.0);
uniform vec3 core_color : source_color = vec3(0.90, 0.97, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float energy = 4.0;
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform float seed;
uniform vec3 outlet;
uniform vec3 secondary;

varying vec3 tint;
varying vec2 sample_offset;
varying vec2 across_span;
varying float thickness;

void vertex() {
	// Red and green weight each pocket toward a hull opening. Blue is
	// shared across the pocket and alpha varies per grain within it.
	float focus = COLOR.r + COLOR.g;
	float reach = length(VERTEX);
	vec3 dir = normalize(VERTEX * ((1.0 - focus) / reach)
		+ outlet * COLOR.r + secondary * COLOR.g);
	float grain = COLOR.a;
	float salt = fract(seed + COLOR.b * 5.41);
	bool dust = UV2.x > 0.01;
	// Most grains are thin, with occasional thicker, slower-cooling
	// drops. Derive stock independently of the exposure length.
	float stock = fract(salt * 8.79 + grain * 11.36);
	thickness = stock * stock * stock;
	// The plume stretches as its velocities diverge. A hot fleck leaves
	// a short exposure trail, which does not lengthen with distance.
	if (!dust) {
		float exposure = 0.009 + 0.055 * grain * grain;
		reach *= 1.0 - (1.0 - UV.y) * exposure / (progress + 0.093);
	}
	vec3 axis = mat3(MODELVIEW_MATRIX) * dir;
	vec3 p = MODELVIEW_MATRIX[3].xyz + axis * reach;
	vec3 side = cross(axis, -p);
	float taper = mix(dust ? 0.39 : 0.32 + 0.54 * thickness, 1.0, UV.y);
	float width = length(axis) * UV2.x * taper;
	if (!dust) {
		width *= (0.23 + 0.99*thickness) / (0.12 + progress);
	}
	// Conserve energy when a fine filament is narrower than a pixel.
	float pixel = max(0.0, -p.z) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float span = max(width, pixel * (0.98 + 0.27 * thickness));
	// Interpolate physical distance across the tapered trail so the
	// noise coordinates stay continuous across its shared diagonal.
	across_span = vec2(span * (2.0 * UV.x - 1.0), span);
	VERTEX = p + normalize(side + vec3(0.000001)) * across_span.x;
	float cool = min(1.0, progress * (1.0 + (dust ? 0.74 * (1.0 - grain) : 0.32 * (1.0 - stock))));
	float falloff = (1.0 - cool) * (1.0 - cool);
	vec3 vapor = mix(color,core_color,0.09 + UV2.y * 0.32);
	vec3 metal = mix(vec3(1.0,0.093,0.006),vec3(1.0,0.68,0.35),salt * (1.0 - cool));
	float warm = smoothstep(0.28,0.84,0.64*grain + 0.54*salt + 0.64*cool);
	vec3 source = mix(vapor,metal,warm * (dust ? 0.63 : 1.0));
	// The narrowest metal fragments carry their heat well past the flash.
	float power = UV2.y * energy * (0.55 + 0.71*focus) * falloff;
	if (!dust) {
		power *= 1.6 + 4.1*grain*grain;
	} else {
		power *= 0.65;
	}
	tint = source * (width/span) * power;
	sample_offset = vec2(salt, grain) * vec2(6.5, 12.7) + seed;
}

void fragment() {
	float x = across_span.x / max(0.000001, across_span.y);
	float y = UV.y;
	float across = max(0.0, 1.0 - x*x);
	float density;
	if (UV2.x > 0.01) {
		// Shear the hot vapour along its direction of travel.
		vec2 uv = vec2(x * (0.17 + y*0.092), y*0.32 - progress*0.054) + sample_offset;
		float body = texture(turbulence,uv).r;
		float filaments = texture(turbulence, uv * vec2(4.7, 2.3) + body*0.087).r;
		float plume = smoothstep(0.37,0.82,body*0.69 + filaments*0.31);
		density = across*across * (0.002 + 0.73*plume*plume)
			* smoothstep(0.0,0.47,y) * (1.0-smoothstep(0.53,1.0,y));
	} else {
		float cap = 1.0-smoothstep(0.79 - 0.13*thickness,1.0,y + 0.21*x*x);
		float fleck = mix(y, smoothstep(0.07,0.65,y), thickness);
		density = across*across*fleck*cap * (2.8 + 10.0*y*y);
	}
	ALBEDO = tint * density;
	ALPHA = 1.0;
}
