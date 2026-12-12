// Only the close rig uses this insert. Distances are in millimetres in
// helmet space. The corneas move independently of the knitted skull cap.
uniform vec3 eyes = vec3(0.0); // horizontal and vertical gaze, lid closure

// Calibrated together in PressureHelmet.WEARER.
uniform vec2 mask_fit = vec2(0.0,1.0);
uniform vec4 facial_bones = vec4(32.0,8.0,12.0,6.0);
uniform vec4 lid_shape = vec4(15.0,3.5,4.5,0.08);
uniform vec4 complexion = vec4(0.4,0.5,0.3,0.5);

float mound(vec2 p, float x, float y, float w, float h) {
	vec2 d = (p - vec2(x,y)) / vec2(w,h);
	return exp2(-dot(d,d));
}

// Positive outside. A continuous relief from temple to temple keeps
// profile, nose, cheeks and brow on one surface behind the face shield.
float profile_distance(vec3 p) {
	vec2 u = vec2(abs(p.x),p.y);
	float orbit = mound(u,facial_bones.x,1.0,19.0,14.0);
	// The globe pushes the lids forward at the centre of the socket.
	float globe = mound(u,facial_bones.x,0.0,11.0,7.0);
	float brow = mound(u,26.0,lid_shape.x+0.08*u.x,24.0,7.0);
	float cheek = mound(u,40.0,-19.0,22.0,12.5);
	float chin = mound(u,0.0,-76.0,25.0,17.0);
	float nasal_bridge = mound(u,0.0,-11.0,facial_bones.y,26.0);
	// The rigid deflector forms a single surface over both nostrils.
	float tip = mound(u,0.0,-28.0,13.0,9.0);
	float cup = mound(u,0.0,-58.0,39.0,34.0);
	float cheekbone = smoothstep(24.0,64.0,u.x);
	float jaw = smoothstep(29.0,87.0,-u.y);
	float z = p.z - 6.5*brow + facial_bones.z*orbit - 6.0*globe
		- facial_bones.w*cheek - 13.0*nasal_bridge
		- 10.0*tip - 32.0*cup - 12.0*chin;
	vec3 q = vec3(p.x/(75.0-11.0*jaw), (p.y-5.0)/130.0,
		(z-12.0)/(91.0+7.0*cheekbone));
	return (length(q)-1.0)*79.0;
}

// Breathing cup in millimetres. The silicone bead presses a shadow into
// the cheek. The diaphragm and microphone have separate recessed seats.
vec3 respirator(vec2 p, float edge, float wear, vec3 light, vec3 dir) {
	vec2 q = vec2(abs(p.x),p.y);
	float seal = exp2(-abs(edge+2.2)*0.81);
	float skirt = smoothstep(-9.0,-6.0,edge);
	float rib = exp2(-abs(edge+7.3));
	vec3 rubber = vec3(0.056,0.071,0.083)*(0.78+0.42*wear);
	vec3 cup = mix(vec3(0.063,0.078,0.096),rubber,skirt);
	cup *= 0.81 + 0.34*smoothstep(7.0,17.0,-edge) - 0.44*exp2(-abs(edge+5.2));
	cup += vec3(0.065,0.077,0.087)*(1.4*seal+rib);

	// Diaphragm plate in front of the mouth. The vents run vertically
	// on the narrow flight mask and horizontally on the workshop mask.
	bool flight = mask_fit.x < 0.5;
	vec2 faceplate = vec2(p.x,p.y+46.0);
	vec2 half_size = flight ? vec2(8.0,5.0) : vec2(9.0,8.0);
	float casing = length(max(abs(faceplate)-half_size,vec2(0.0)))-5.0;
	float slots = flight ? p.x : p.y;
	float louvre = smoothstep(0.13,0.36,abs(fract(slots*0.24)-0.5));
	vec3 panel = vec3(0.12,0.14,0.15)*(0.86+0.37*wear);
	panel *= 1.0-(1.0-smoothstep(-4.1,-2.3,casing))*(0.28+0.68*louvre);
	cup *= 1.0-0.67*exp2(-abs(casing-1.0));
	cup = mix(cup,panel,1.0-smoothstep(-0.8,0.4,casing));
	cup += vec3(0.12)*exp2(-abs(casing+1.4)*1.64);

	// A clipped valve cap on one cheek and a smaller communication
	// pickup on the other. The cap rim rolls towards the lamp.
	float valve = step(0.0,p.x*mask_fit.y);
	vec2 port = vec2((q.x-30.5)*1.20,p.y+50.0-6.0*valve-(q.x-30.5)*0.22);
	// The pickup lead curves down to the voice unit under the chin.
	float wire = p.x*mask_fit.y+30.0-0.019*(p.y+49.0)*(p.y+49.0);
	cup *= 1.0-0.74*exp2(-abs(wire)*0.71)*smoothstep(49.0,52.0,-p.y);
	float radius = mix(6.9,11.7,valve);
	float r = length(port);
	float lip = r-radius;
	vec2 tilt = port/max(0.01,r);
	float gleam = clamp(0.5+0.5*dot(tilt,vec2(-sign(p.x),0.72)-dir.xy),0.0,1.0);
	float inner = exp2(-abs(lip+4.1)*1.36);
	vec3 disk = rubber*(0.44+0.82*inner);
	disk += vec3(0.24,0.26,0.28)*(0.36+gleam)*exp2(-abs(lip+1.9));
	disk += vec3(0.17,0.175,0.16)*(1.0-smoothstep(2.2,3.3,r));
	cup *= 1.0-0.69*exp2(-abs(lip-0.4)*0.6);
	cup = mix(cup,disk,1.0-smoothstep(-0.6,0.54,lip));
	float under_chin = smoothstep(-71.0,-31.0,p.y);
	return cup*(light+vec3(0.039,0.046,0.051))*(0.53+0.47*under_chin)
		+ vec3(0.013,0.017,0.021)*seal;
}

vec3 helmet_wearer(vec3 start, vec3 dir, vec4 fit) {
	start.y -= 3.0+4.0*fit.x;
	vec3 scale = vec3(0.995+0.031*fit.y,0.97+0.06*fit.z,1.0);
	vec3 p = start*scale;
	vec3 ray = dir*scale;
	// Reject rays that miss even the widest cross section of the head.
	// The liner and the back of the hood are black outside the lamp.
	float t = max(0.0,-dot(p.xz,ray.xz)/max(0.0001,dot(ray.xz,ray.xz)));
	if (length(p.xz+t*ray.xz) > 138.0) { return vec3(0.0); }
	float dist = 0.0;
	for (int i = 0; i < 32; i++) {
		dist = profile_distance(p);
		if (dist < 0.25 || p.z < 31.0) { break; }
		p += ray*max(0.35,dist*0.73);
	}
	if (p.z < 38.0 || dist > 5.0) { return vec3(0.0); }
	vec3 e = vec3(0.68,0.0,0.0);
	vec3 n = normalize(vec3(
		profile_distance(p+e.xyz)-profile_distance(p-e.xyz),
		profile_distance(p+e.yxz)-profile_distance(p-e.yxz),
		profile_distance(p+e.zyx)-profile_distance(p-e.zyx)));
	vec2 u = vec2(abs(p.x),p.y);
	float side = sign(p.x);
	vec2 eye = u - vec2(facial_bones.x,0.38*fit.y*side);
	eye.y -= lid_shape.w*eye.x;
	// The upper lid tracks a downward glance and meets the rising lower
	// lid on blink. The two corners stay anchored to the skull.
	float span = max(0.0, 1.0-eye.x*eye.x/219.0);
	span = mix(span,sqrt(span),0.53);
	float gaze = clamp(eyes.y,-3.0,1.5);
	float lower = (-3.65-0.062*eye.x+0.24*gaze+0.84*eyes.z)*span;
	float lid = mix((lid_shape.z-0.085*eye.x+0.66*gaze+0.23*side*fit.x)*span,lower,eyes.z);
	// The crease on the nasal side tucks into the bridge. Let it
	// relax as the eye closes instead of flattening the whole lid.
	float canthus = mound(eye,-11.0,0.0,4.2,5.0);
	lid -= 0.70*canthus*span*(1.0-eyes.z);
	float upper_d = eye.y-lid;
	float lower_d = lower-eye.y;
	float age = complexion.w;
	float effort = smoothstep(0.3,2.2,-gaze);
	float brow = lid_shape.x + 0.135*eye.x - 0.010*eye.x*eye.x
		+ side*fit.x - 2.6*effort*mound(eye,-13.0,12.0,14.0,11.0);

	// Break up highlights and pigmentation in skin space. Keeping the noise
	// fixed to the head avoids crawling patterns when the visor rotates.
	vec2 st = p.xy + fit.zw*80.0;
	float grain = textureLod(scuff,st*0.0045,0.95).r;
	float mottling = textureLod(scuff,st*0.00063,1.0).r;
	vec3 cell = fract(floor(st.xyx*1.18)*vec3(0.1031,0.1030,0.0973));
	cell += dot(cell,cell.yzx+33.33);
	float pore = fract((cell.x+cell.y)*cell.z);
	float cheek = mound(u,38.0,-16.0,21.0,9.0);
	// Small sun spots concentrate over the bridge and upper cheeks.
	// Use a separate cell lattice so pigment does not follow specular pores.
	vec2 spot_uv = st*0.30;
	vec3 seed = fract(floor(spot_uv.xyx)*vec3(0.1263,0.1493,0.1371));
	seed += dot(seed,seed.yzx+25.38);
	vec3 id = fract((seed.xxy+seed.yzz)*seed.zyx);
	vec2 spot = fract(spot_uv)-0.20-0.60*id.xy;
	float freckle = (1.0-smoothstep(0.035,0.345,length(spot)))*smoothstep(0.69,0.99,id.z);
	float exposure = cheek + 0.77*mound(u,4.0,-6.0,17.0,9.0);
	float socket = mound(eye,0.0,2.0,21.0,10.0);
	vec3 skin = mix(vec3(0.61,0.345,0.242),vec3(0.151,0.049,0.025),complexion.x);
	skin.g += 0.031*(complexion.y-0.5);
	skin *= 0.79+0.24*grain+0.25*mottling+0.065*(pore-0.5);
	skin *= 1.0-vec3(0.05,0.20,0.18)*cheek;
	skin *= 1.0-vec3(0.32,0.48,0.46)*exposure*freckle*(0.38+complexion.z);
	// Short reddish crescents at the inner corner, with a soft shadow
	// under the medial brow. This depth cue survives the tinted glass.
	skin *= 1.0-vec3(0.18,0.43,0.38)*canthus;
	skin *= 1.0-0.28*mound(eye,-13.0,8.0,8.0,6.0);
	skin *= 1.0-vec3(0.45,0.57,0.52)*socket;
	// Lower orbital crease curving into the tear trough, with a narrow
	// return of light from the raised fold on its cheek side.
	float bag = eye.y+10.0-0.021*(eye.x-2.0)*(eye.x-2.0);
	float trough = mound(eye,-3.0,-8.0,13.0,5.8);
	skin *= 1.0-vec3(0.18,0.31,0.24)*trough
		- age*trough*(0.36*exp2(-abs(bag))-0.23*exp2(-abs(bag+1.9)));
	float fold = upper_d-2.8-0.11*eye.x-0.8*age;
	float lid_shadow = 0.51*exp2(-abs(fold)*1.5)+0.93*exp2(-abs(upper_d-0.20))
		+ 0.42*exp2(-abs(lower_d))-0.21*exp2(-abs(lower_d-1.6));
	// Both shadows overlap at full closure.
	skin *= 1.0-min(0.94,span*lid_shadow);
	// Brows taper towards the temple. The hairs fan up from the inner
	// corner and lie progressively flatter along the outer arch.
	float sweep = smoothstep(-19.0,20.0,eye.x);
	float strand = eye.x - (0.38+1.9*sweep)*(eye.y-brow);
	float fibre = cos(4.0*strand+3.3*grain+0.36*eye.y);
	float hair = textureLod(scuff,vec2(strand*0.002,eye.y*0.00026)+fit.zw,0.4).r;
	float thickness = lid_shape.y*(1.2-0.56*sweep);
	float brows = mound(vec2(eye.x,eye.y-brow),-1.0,0.0,19.0,thickness);
	skin *= 1.0 - 0.91*smoothstep(0.10,0.68,brows*(0.34+hair+0.30*pore+0.073*fibre));
	// Shallow expression lines above the brow and at the outer canthus.
	float crease = u.y-26.0+1.18*sin(0.17*p.x+fit.y)+0.31*sin(0.63*p.x)+1.8*grain;
	float temple = exp2(-abs(eye.y-0.24*(eye.x-14.0)))+exp2(-abs(eye.y+0.39*(eye.x-14.0)));
	float frown = abs(u.x-5.0-0.20*(u.y-12.0));
	skin *= 1.0 - age*(0.28*exp2(-abs(crease))*mound(u,14.0,26.0,21.0,5.0)
		+ 0.43*temple*mound(eye,20.0,0.0,5.5,4.8))
		- (0.24*age+0.27*effort)*exp2(-frown)*mound(u,6.0,14.0,6.0,8.0);
	// The microphone and breath deflector sit against the bridge of
	// the nose. A double bead closes the silicone skirt at the cheeks.
	float edge = u.y + 15.0 + 17.0*smoothstep(3.0,20.0+facial_bones.y,u.x)
		- 17.0*smoothstep(41.0,68.0,u.x);
	float mask = 1.0-smoothstep(-0.8,0.8,edge);
	skin *= 0.34+0.66*smoothstep(-1.0,5.2,edge);
	// A strip under the brow and cool bounce off the gauge housing.
	// The inner edge of each eyelid turns in towards the eyeball.
	float roll = span*(exp2(-abs(upper_d-0.9))-0.76*exp2(-abs(lower_d-1.3)));
	n = normalize(n - vec3(0.0,0.43*roll,0.0));
	vec3 key = normalize(vec3(-0.84,0.60,0.56));
	float diffuse = max(0.0,0.22+0.78*dot(n,key));
	vec3 light = vec3(0.26,0.27,0.28)*diffuse + vec3(0.025,0.020,0.018)
		+ vec3(0.036,0.066,0.098)*max(0.0,dot(n,vec3(0.83,-0.46,0.32)));
	// Warm light scatters across the far cheek and the nasal ridge.
	float scatter = 0.059*max(0.0,0.57+0.43*n.y)*(1.0-diffuse);
	light += vec3(1.0,0.46,0.27)*scatter;
	vec3 color = skin*light;
	float shine = pow(max(0.0,dot(reflect(-key,n),-dir)),19.0);
	color += vec3(0.021,0.020,0.019)*shine*(0.54+0.48*pore);
	if (mask>0.0) {
		color = mix(color,respirator(p.xy,edge,grain,light,dir),mask);
	}
	// The liner wraps around the temples with a rolled fabric edge.
	float hood = u.x+0.15*max(0.0,u.y-4.0)+0.24*max(0.0,-u.y-12.0)-61.0;
	color = mix(color,vec3(0.009,0.014,0.018)*(0.49+grain+exp2(-abs(hood-2.6))),smoothstep(-2.2,0.2,hood));
	float opening = -max(upper_d,lower_d);
	if (span > 0.0 && opening > -0.85) {
		vec2 view_slope = dir.xy*vec2(side,1.0);
		vec2 iris = eye-vec2(eyes.x*side-0.49,gaze+0.86)-view_slope*2.0;
		float d = length(iris);
		// The cornea has its own curvature and shading, independent of
		// the socket normal. A dark limbal ring borders the iris.
		float radial = textureLod(scuff,0.08*iris/max(1.0,d)+fit.zw,1.0).r;
		vec3 pigment = mix(vec3(0.125,0.052,0.021),vec3(0.14,0.25,0.27),complexion.z);
		pigment *= (0.55+radial)*smoothstep(2.0,3.0,d)*(1.0-smoothstep(4.5,5.7,d));
		vec3 white = vec3(0.36,0.31,0.28)*smoothstep(0.0,0.84,span);
		white = mix(white,vec3(0.25,0.097,0.075),smoothstep(10.0,13.0,-eye.x));
		vec3 cornea = mix(pigment,white,smoothstep(5.2,6.4,d));
		// Ambient occlusion along the lower waterline keeps the
		// sclera from looking flat when the eye is nearly closed.
		cornea *= (0.018+0.113*smoothstep(0.0,4.8,-upper_d))*(1.0-0.026*eye.x*side);
		cornea *= 0.5+0.5*smoothstep(-0.4,2.2,-lower_d);
		// The tear film catches the downward facing strip along the lid.
		cornea += vec3(0.042,0.044,0.049)*mound(vec2(eye.x,lower_d),-3.0,-0.34,6.0,0.46);
		vec2 glint = iris + 3.6*view_slope;
		cornea += vec3(0.27,0.30,0.33)*mound(glint,-side*2.2,1.1,1.02,0.62);
		cornea += vec3(0.014,0.023,0.030)*mound(glint,side*2.4,-1.2,1.7,0.57);
		color = mix(color,cornea,smoothstep(-0.75,0.74,opening)*(1.0-eyes.z));
	}
	// Compatibility composites emission directly in display space. Apply
	// the transfer curve before the visor tints the reflected light.
	color *= 1.82;
	if (OUTPUT_IS_SRGB) {
		color = 0.78*sqrt(max(vec3(0.0),color));
	}
	return color * (1.0-smoothstep(0.5,5.0,dist))
		* smoothstep(38.0,79.0,p.z) * smoothstep(-82.0,-46.0,p.y)
		* (1.0-smoothstep(20.0,53.0,p.y));
}
