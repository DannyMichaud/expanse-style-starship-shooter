shader_type canvas_item;
render_mode unshaded;

uniform sampler2D outside : filter_linear, repeat_disable;
uniform sampler2D wearer : filter_linear, repeat_disable;
uniform float progress;
uniform float offset;
uniform bool matched;
uniform bool panel;
uniform vec3 eye;
uniform vec3 right;
uniform vec3 up;
uniform vec3 front;

float hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031,0.1030,0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y)*v.z);
}

float noise2d(vec2 p) {
	vec2 f = fract(p);
	vec2 c = floor(p);
	f = f*f*(3.0-2.0*f);
	return mix(mix(hash(c),hash(c+vec2(1,0)),f.x),
	           mix(hash(c+vec2(0,1)),hash(c+vec2(1)),f.x),f.y);
}

vec3 handoff(vec2 uv, vec3 cabin, vec3 space) {
	vec3 ray = front + (2.0*uv.x-1.0)*right + (1.0-2.0*uv.y)*up;
	vec2 hit = eye.xy - ray.xy * (eye.z / min(-0.035,ray.z));
	vec2 jamb = abs(hit) / vec2(1.105,1.385);
	float frame = max(jamb.x,jamb.y);
	// The channel, vent and wearer cross the plane at different
	// depths. The latter two remain visible through the near lip.
	float metal = 1.0 - smoothstep(0.94,1.16,frame);
	// Pressure spills along the two opened corners in the seam.
	// Taper it across the diagonally sheared webs. The torn mesh
	// supplies the fine edge on both sides of the transition.
	vec2 gap = abs(hit) - vec2(0.84,1.095);
	float shear = max(hit.y - hit.x - 1.48, hit.x - hit.y - 1.42);
	float inside = 1.0 - smoothstep(-0.16,0.095,max(max(gap.x,gap.y),0.707*shear));
	float exposure = 1.0 - smoothstep(0.09,0.87,progress);
	float opening = 1.0 - smoothstep(0.21,0.86,progress);
	float suit = texture(wearer,uv).a;
	float rider = 1.0 - smoothstep(0.11,0.83,progress);
	// A wide lens already sees beyond the finite panel on the
	// first exterior frame. Ease its margins into the wreck as the
	// camera clears the jamb, retaining the full cabin at time zero.
	float border = 1.0 - smoothstep(0.0,0.18 + 0.16*smoothstep(0.31,0.43,length(up)),progress);
	float pressure = mix(exposure,opening,inside)*mix(metal,1.0,border);
	return mix(space,cabin,mix(pressure,rider,suit));
}

void fragment() {
	if (panel) {
		COLOR = vec4(handoff(UV,texture(TEXTURE,UV).rgb,texture(outside,UV).rgb),1.0);
	} else {
		// The plume passes over the lens in soft, stretching folds.
		vec2 p = (UV - 0.5) * vec2(TEXTURE_PIXEL_SIZE.y / TEXTURE_PIXEL_SIZE.x, 1.0);
		float t = progress - 0.5;
		vec2 q = p / (1.0 + 0.92*t) - vec2(1.28*offset,-0.32)*t;
		q = q*vec2(1.72,4.3) + vec2(5.4,6.1);
		float cloud = 0.51 * noise2d(q) + 0.29 * noise2d(2.34*q + t)
		            + 0.14 * noise2d(5.71*q) + 0.06 * noise2d(12.11*q);
		float edge = clamp((cloud-0.5)*0.52 + p.y*0.14 - p.x*offset*0.4,-0.22,0.22);
		float depth = t + (matched ? edge : 0.33*edge);
		float fog = 1.0 - smoothstep(matched ? 0.0 : 0.072,matched ? 0.26 : 0.405,abs(depth));
		vec3 scatter = mix(vec3(0.10,0.13,0.18), vec3(0.66,0.74,0.82), cloud);
		scatter += vec3(0.17,0.028,-0.062) * smoothstep(0.0,0.65,p.x-p.y) * (1.0-progress);
		vec3 a = texture(TEXTURE,UV).rgb;
		vec3 b = texture(outside,UV).rgb;
		vec3 scene = depth < 0.0 ? a : b;
		// Both rigs are in register. Cross the lighting only on the wearer,
		// with a thinner layer of suspended frost passing in front.
		float suit = matched ? texture(wearer,UV).a : 0.0;
		vec3 body = mix(a,b,smoothstep(0.12,0.86,progress));
		COLOR = vec4(mix(mix(scene,scatter,fog),mix(body,scatter,fog*0.23),suit),1.0);
	}
}
