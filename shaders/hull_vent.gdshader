shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;

// The first two columns carry world velocity and ejection velocity relative
// to the source. Only the latter stretches the wisp along the lens plane.
global uniform float battle_now;
uniform sampler2D vapor : filter_linear_mipmap, repeat_enable;
varying vec4 plume;
varying float density;

void vertex() {
	float time = battle_now - INSTANCE_CUSTOM.r;
	float life = INSTANCE_CUSTOM.g;
	if (time < 0.0 || time >= life) {
		VERTEX = vec3(0.0, 0.0, 1.0);
	} else {
		vec3 point = MODEL_MATRIX[3].xyz + MODEL_MATRIX[0].xyz * time;
		vec3 p = (VIEW_MATRIX * vec4(point,1.0)).xyz;
		vec3 jet = (VIEW_MATRIX * vec4(MODEL_MATRIX[1].xyz,0.0)).xyz;
		float scale = length(MODEL_MATRIX[2].xyz);
		float age = time/life;
		vec3 axis = normalize(jet);
		vec3 eye = normalize(-p);
		vec3 side = cross(eye, axis);
		float stretch = length(side);
		side = normalize(side + vec3(0.00001));
		vec3 along = cross(side, eye);
		// Sweep the card along the actual jet in depth. Near the breach,
		// taper its tail to the release point so a flat near edge cannot
		// slice through the hot rim at an oblique viewing angle.
		float reach = length(jet)*time;
		float extent = scale*(0.74 + 1.22*age);
		float back = min(reach, extent);
		float f = VERTEX.x + 0.5;
		float width = scale*(0.17 + 1.51*sqrt(age));
		float taper = mix(mix(0.24,1.0,1.0-stretch),1.0,smoothstep(0.0,extent,reach-back));
		width *= mix(taper,1.0,f);
		vec3 offset = mix(-back,extent,f) * axis + (along*VERTEX.x + side*VERTEX.y)*width;
		VERTEX = p + offset;
		plume = vec4(age,INSTANCE_CUSTOM.a,stretch,smoothstep(0.17,1.4,-p.z/scale));
		density = INSTANCE_CUSTOM.b * (1.0 + 0.6*(1.0-smoothstep(0.0,0.31,age)));
	}
}

void fragment() {
	vec2 q = UV*2.0-1.0;
	float envelope = max(0.0,1.0-dot(q,q));
	vec2 uv = q*vec2(0.19,0.29) + vec2(plume.y-plume.x*0.18,plume.y);
	float folds = texture(vapor,uv).r + texture(vapor,uv*2.91).r*0.36;
	float wisp = smoothstep(0.46,0.95,folds);
	ALBEDO = mix(vec3(0.69,0.87,1.0),vec3(0.48,0.67,0.91),plume.x)*(0.54 + 0.45*wisp);
	ALPHA = density * 0.62 * (1.0-plume.x) * envelope*envelope*(0.14 + wisp*0.47)*plume.w*(0.53 + 0.47*plume.z);
	ALPHA *= 1.0 - smoothstep(0.12, 0.97, plume.x);
}
