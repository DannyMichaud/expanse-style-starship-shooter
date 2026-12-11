shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;

// The particle's local Y axis carries its actual velocity direction.
// Project it into the lens plane so the stream foreshortens end-on.
uniform sampler2D vapor : filter_linear_mipmap, repeat_enable;
varying vec4 plume;

void vertex() {
	vec3 p = MODELVIEW_MATRIX[3].xyz;
	vec3 y = MODELVIEW_MATRIX[1].xyz;
	float scale = max(length(y),0.0001);
	vec3 velocity = y/scale;
	vec2 axis = velocity.xy - p.xy * velocity.z / min(-0.01,p.z);
	float stretch = min(1.0,length(axis));
	axis = normalize(axis + vec2(0.00001));
	float age = clamp(1.0-COLOR.a/0.62,0.0,1.0);
	float spread = 0.22 + sqrt(age)*1.04;
	vec2 radii = scale*vec2(spread + (1.35 + 2.65*age)*stretch,spread);
	VERTEX = p + vec3(mat2(axis,vec2(-axis.y,axis.x)) * (VERTEX.xy*radii),0.0);
	plume = vec4(age,fract(scale*0.717),stretch,smoothstep(0.17,1.4,-p.z/scale));
}

void fragment() {
	vec2 q = UV*2.0-1.0;
	float envelope = max(0.0,1.0-dot(q,q));
	vec2 uv = q*vec2(0.19,0.29) + vec2(plume.y-plume.x*0.18,plume.y);
	float folds = texture(vapor,uv).r + texture(vapor,uv*2.91).r*0.36;
	float wisp = smoothstep(0.46,0.95,folds);
	ALBEDO = COLOR.rgb*(0.54 + 0.45*wisp);
	ALPHA = COLOR.a*envelope*envelope*(0.14 + wisp*0.47)*plume.w*(0.53 + 0.47*plume.z);
	// Coarse drops thin out as they separate from the pressurized core.
	ALPHA *= 1.0 - smoothstep(0.12, 0.97, plume.x);
}
