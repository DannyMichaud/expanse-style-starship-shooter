shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform,
	ambient_light_disabled, specular_disabled;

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
		float extent = scale*(0.65 + 1.2*age);
		float back = min(reach, extent);
		float f = VERTEX.x + 0.5;
		float base_width = scale*(0.17 + 1.26*sqrt(age) + 0.23*age);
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
		// The column thins rapidly as the packet expands past the throat.
		density = INSTANCE_CUSTOM.b * 1.32 / (1.0 + 5.6*age);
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
	// Undo the ellipsoid's axial compression, leaving the turbulence
	// roughly twice as long as wide. Use two oblique slices anchored in
	// world space because one can be edge-on to the camera.
	float along = dot(q, jet_axis);
	vec3 rim = q - jet_axis * along;
	vec3 flow = mat3(INV_VIEW_MATRIX) * (rim + jet_axis * (along * 0.48 / packet.w));
	vec2 seed = vec2(plume.y, plume.y * 2.37);
	vec2 uv = flow.xy + flow.z * vec2(-0.51, 0.81);
	vec2 across = flow.yz + flow.x * vec2(0.57, 0.87);
	float curl = texture(vapor, uv * 0.14 + seed).r - 0.5;
	float eddy = texture(vapor, across * 0.25 + seed + vec2(curl, -curl)*0.047).r - 0.5;
	float ice = texture(vapor, (uv - 0.65 * across) * 0.71 + seed + 0.05 * eddy).r;
	float folds = smoothstep(-0.24, 0.29, curl + eddy + 0.61 * (ice - 0.5));
	float core = exp(-6.0 * dot(rim,rim)) * (1.0 - smoothstep(0.0,0.24,plume.x));
	ALBEDO = mix(vec3(0.72,0.88,1.0),vec3(0.54,0.72,0.89),plume.x);
	EMISSION = ALBEDO * vec3(0.043,0.065,0.10);
	float column = density * fade * volume * volume * plume.w
		* (0.065 + 0.35 * folds + 0.18 * core) * (0.69 + ice * 0.61);
	column *= min(path,1.6)*(0.57+0.43*plume.z)*(1.0-smoothstep(0.07,1.0,plume.x));
	ALPHA = 1.0 - exp(-column);
}

// Forward scattering brightens the backlit ice. In the ship's shadow
// only the dim sky, bounce light and nearby flashes illuminate it.
void light() {
	float angle = dot(LIGHT, VIEW);
	float phase = inversesqrt(max(0.25, 1.16 + 0.8*angle));
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (0.036 + 0.025*phase*phase*phase);
}
