shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Endpoints use deck coordinates. The third component is clearance
// above the grating, so the sole can roll through heel strike and toe-off.
uniform vec3 left_heel;
uniform vec3 left_toe;
uniform vec3 right_heel;
uniform vec3 right_toe;
varying vec2 floor_point;

void vertex() {
	floor_point = VERTEX.xz;
}

float footprint(vec3 heel, vec3 toe) {
	vec2 axis = toe.xy - heel.xy;
	float span = max(length(axis), 0.001);
	axis /= span;
	vec2 offset = floor_point - heel.xy;
	float along = dot(offset,axis);
	float across = abs(dot(offset,vec2(-axis.y,axis.x)));
	float phase = clamp(along/span,0.0,1.0);
	float gap = max(0.0,mix(heel.z,toe.z,phase));
	float end = max(-along,along-span);
	float width = mix(0.079,0.093,phase);
	float distance_to_sole = length(max(vec2(across-width+0.028,end+0.028),vec2(0.0))) - 0.028;
	float core = 1.0-smoothstep(-0.019,0.062+gap*0.87,distance_to_sole);
	float penumbra = 1.0-smoothstep(-0.047,0.218+gap*1.3,distance_to_sole);
	return 0.69*core*exp(-gap*48.0) + 0.37*penumbra*exp(-gap*12.0);
}

void fragment() {
	float left = footprint(left_heel,left_toe);
	float right = footprint(right_heel,right_toe);
	ALBEDO = vec3(0.001,0.002,0.004);
	ALPHA = min(0.87,1.0-(1.0-left)*(1.0-right));
}
