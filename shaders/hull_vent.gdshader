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
		// Free expansion in vacuum. Width grows with distance from
		// the breach, even for packets released at different speeds.
		float extent = scale*0.89 + reach*mix(0.115,0.18,INSTANCE_CUSTOM.a);
		float back = min(reach, extent);
		float f = VERTEX.x + 0.5;
		float base_width = scale*0.32 + reach*mix(0.24,0.37,INSTANCE_CUSTOM.a);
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
		float travel = reach / max(scale, 0.0001);
		density = INSTANCE_CUSTOM.b * 1.62 / (1.0 + travel * (0.73 + 0.25*travel));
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
	// Stretch the ice along the flow at the throat. As the packet
	// expands the filaments separate into soft clumps. Weight each
	// slice by its projected area so a grazing view cannot stretch
	// individual clumps into flat streaks.
	float along = dot(q, jet_axis);
	vec3 rim = q - jet_axis * along;
	float squeeze = mix(0.53, 1.04, smoothstep(0.0, 0.14, plume.x));
	mat3 to_world = mat3(INV_VIEW_MATRIX);
	// Gas expands unevenly at a torn lip. Carry a coherent ripple
	// through each packet, opening up into thinner filaments downstream.
	vec3 flow = to_world * (rim + jet_axis * (along * squeeze));
	vec2 eddy = flow.xy*0.29 + flow.z * vec2(0.17, -0.19) + plume.y;
	float swirl = texture(vapor,eddy).r - 0.5;
	flow += swirl * vec3(-0.41,0.32,0.18);
	// q lies in a plane normal to ray. Apply the inverse transpose
	// of the above stretch to that normal.
	vec3 face = ray + jet_axis * (dot(ray,jet_axis) * (1.0/squeeze - 1.0));
	vec3 area = abs(to_world * normalize(face));
	vec2 seed = vec2(plume.y, plume.y * 2.37);
	float xy = texture(vapor, flow.xy * 0.26 + seed).r;
	float yz = texture(vapor, flow.yz * 0.31 + seed.yx).r;
	float zx = texture(vapor, flow.zx * 0.28 + seed).r;
	float ice = dot(area, vec3(yz, zx, xy)) / max(0.01, area.x + area.y + area.z);
	// In the first few centimetres adjacent jets overlap and the spray
	// is nearly continuous. Resolve the clumps as they separate.
	float detail = smoothstep(0.015, 0.12, plume.x);
	float folds = mix(0.31, smoothstep(0.41, 0.74, ice + swirl * 0.24), 0.42 + 0.58*detail);
	float core = exp(-12.0 * dot(rim,rim)) * (1.0 - smoothstep(0.0,0.24,plume.x));
	ALBEDO = mix(vec3(0.72,0.88,1.0),vec3(0.54,0.72,0.89),plume.x);
	EMISSION = ALBEDO * vec3(0.043,0.065,0.10);
	float column = density * fade * volume * volume * plume.w * smoothstep(0.0, 0.021, plume.x)
		* (0.014 + 0.32 * folds + 0.088 * core) * (0.39 + ice * 1.11);
	column *= min(path,1.6)*(0.57+0.43*plume.z)*(1.0-smoothstep(0.03,0.68,plume.x));
	ALPHA = 1.0 - exp(-column);
}

// Forward scattering brightens the backlit ice. In the ship's shadow
// only the dim sky, bounce light and nearby flashes illuminate it.
void light() {
	float angle = dot(LIGHT, VIEW);
	float phase = inversesqrt(max(0.25, 1.16 + 0.8*angle));
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (0.036 + 0.025*phase*phase*phase);
}
