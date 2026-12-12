shader_type canvas_item;
render_mode unshaded;

uniform sampler2D outside : filter_linear, repeat_disable;
uniform sampler2D wearer : filter_linear, repeat_disable;
uniform float progress;
uniform float offset;
uniform bool matched;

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

void fragment() {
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
