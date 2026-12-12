shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;

// The first two columns carry world velocity and ejection velocity relative
// to the source. Only the latter stretches the wisp along the lens plane.
global uniform float battle_now;
uniform sampler2D vapor : filter_linear_mipmap, repeat_enable;
varying vec4 plume;
varying float density;
varying vec3 jet_axis;
varying vec4 packet;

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
		float base_width = scale*(0.13 + 1.39*sqrt(age));
		float taper = mix(mix(0.24,1.0,1.0-stretch),1.0,smoothstep(0.0,extent,reach-back));
		float width = base_width*mix(taper,1.0,f);
		vec3 offset = mix(-back,extent,f) * axis + (along*VERTEX.x + side*VERTEX.y)*width;
		VERTEX = p + offset;
		// Encapsulate this packet in an ellipsoid swept down the jet.
		// The projection card only sets the conservative screen bounds.
		float radius = max(0.0001,base_width*0.48);
		jet_axis = axis;
		// Keep newly released packets dense at the breach while the
		// rear of the volume still overlaps its release point.
		vec3 center = p + 0.23*(extent-back)*axis;
		packet = vec4(center/radius, radius/max(0.0001,0.5*(extent+back)));
		plume = vec4(age,INSTANCE_CUSTOM.a,stretch,smoothstep(0.17,1.4,-p.z/scale));
		density = INSTANCE_CUSTOM.b * (1.0 + 0.6*(1.0-smoothstep(0.0,0.31,age)));
	}
}

void fragment() {
	// Map the ray to the packet's unit sphere. Its closest approach
	// gives the optical depth and the point at which to sample the mist.
	vec3 axial = jet_axis*(packet.w-1.0);
	vec3 center = packet.xyz + axial*dot(jet_axis,packet.xyz);
	vec3 ray = VIEW + axial*dot(jet_axis,VIEW);
	float path = inversesqrt(max(0.0001,dot(ray,ray)));
	ray *= path;
	vec3 q = ray*dot(ray,center)-center;
	float volume = max(0.0,1.0-dot(q,q));
	vec2 card = UV*2.0-1.0;
	float fade = 1.0-smoothstep(0.38,1.0,dot(card,card));
	// Keep the turbulence anchored in space as the camera moves around it.
	vec3 flow = mat3(INV_VIEW_MATRIX)*q;
	vec2 uv = flow.xy*vec2(0.19,0.23) + vec2(0.08,-0.17)*flow.z + vec2(plume.y-plume.x*0.18,plume.y);
	vec2 shear = vec2(flow.z-flow.x,flow.y+flow.x)*0.49;
	// Stretch the small folds along the stream and break them up
	// as the jet expands. Keep the narrow core denser than the wake.
	float along = dot(q, jet_axis);
	vec3 rim = q - jet_axis * along;
	float core = exp(-9.0 * dot(rim, rim)) * (1.0 - smoothstep(0.02, 0.36, plume.x));
	vec3 swirls = mat3(INV_VIEW_MATRIX) * rim;
	vec2 strands = swirls.xy + swirls.z * vec2(0.53, -0.84);
	float trails = texture(vapor, uv * 0.33 + strands * 0.87 + vec2(plume.y, along * 0.11)).r;
	float folds = texture(vapor,uv).r + texture(vapor,uv+shear).r*0.33 + 0.13 * trails;
	float wisp = smoothstep(0.58,0.95,folds);
	ALBEDO = mix(vec3(0.69,0.87,1.0),vec3(0.48,0.67,0.91),plume.x)*(0.54 + 0.45*wisp);
	float fine = smoothstep(0.31, 0.67, trails);
	ALPHA = density * (1.0 - plume.x) * fade * volume * volume * plume.w
		* (0.035 + 0.33 * wisp + 0.21 * core * fine);
	ALPHA *= min(path,1.42)*(0.45+0.55*plume.z)*(1.0-smoothstep(0.12,0.97,plume.x));
}
