// Only the close rig uses this insert. Distances are in millimetres in
// helmet space. The corneas move independently of the knitted skull cap.
uniform vec4 eyes = vec4(0.0); // gaze XY, lid closure, facial tension

// Calibrated together in PressureHelmet.WEARER.
uniform vec4 mask_fit = vec4(0.0,1.0,0.0,0.0);
uniform vec4 facial_bones = vec4(32.0,8.0,12.0,6.0);
uniform vec4 lid_shape = vec4(15.0,3.5,4.5,0.08);
uniform vec4 complexion = vec4(0.4,0.5,0.3,0.5);
uniform vec4 orbit_shape = vec4(14.8,3.65,2.8,0.135);
uniform vec4 features; // brow asymmetry, brow ridge, flushing, freckling
uniform vec4 head_fit; // width, cheek height, cup height, strap bias
uniform sampler2D skin_noise : filter_linear_mipmap, repeat_enable;

float mound(vec2 p, float x, float y, float w, float h) {
	vec2 d = (p - vec2(x,y)) / vec2(w,h);
	return exp2(-dot(d,d));
}

// Positive outside. A continuous relief from temple to temple keeps
// profile, nose, cheeks and brow on one surface behind the face shield.
vec3 head_coordinates(vec3 p) {
	vec2 u = vec2(abs(p.x),p.y);
	float orbit = mound(u,facial_bones.x,1.0,19.0,14.0);
	// The globe pushes the lids forward at the centre of the socket.
	float globe = mound(u,facial_bones.x,0.0,11.0,7.0);
	float brow = mound(u,26.0,lid_shape.x+0.08*u.x+0.034*p.x*features.x-2.1*eyes.w,24.0,7.0);
	float cheek = mound(u,40.0,-19.0+head_fit.y+1.8*eyes.w,22.0,12.5);
	float chin = mound(u,0.0,-76.0,25.0,17.0);
	// Give the ridge a slight individual lean under the nose cup.
	float nasal_lean = 0.055*(p.y-9.0)*(2.0*shell_frame.w-1.0);
	float nasal_bridge = mound(p.xy,nasal_lean,-11.0,facial_bones.y,26.0);
	// The rigid deflector forms a single surface over both nostrils.
	float tip = mound(u,0.0,-28.0,13.0,9.0);
	float cup = mound(u,0.0,-58.0+head_fit.z,39.0+0.66*head_fit.x,34.0);
	float cheekbone = smoothstep(24.0,64.0,u.x);
	float jaw = smoothstep(29.0,87.0,-u.y);
	float z = p.z - (7.6+2.1*features.y)*brow + facial_bones.z*orbit - 6.0*globe
		- facial_bones.w*cheek - 13.0*nasal_bridge
		- 10.0*tip - 32.0*cup - 12.0*chin;
	return vec3(p.x/(75.0+head_fit.x-11.0*jaw), (p.y-5.0)/130.0,
		(z-12.0)/(91.0+7.0*cheekbone));
}

float profile_distance(vec3 p) {
	return (length(head_coordinates(p))-1.0)*79.0;
}

// Breathing cup in millimetres. The silicone bead presses a shadow into
// the cheek. The diaphragm and microphone have separate recessed seats.
vec3 respirator(vec2 p, float edge, float wear, vec3 light, vec3 dir) {
	vec2 q = vec2(abs(p.x),p.y);
	float seal = exp2(-abs(edge+2.2)*0.81);
	float skirt = smoothstep(-9.0,-6.0,edge);
	float rib = exp2(-abs(edge+7.3));
	vec3 rubber = vec3(0.042,0.055,0.064)*(0.66+0.78*wear);
	vec3 cup = mix(vec3(0.049,0.063,0.081),rubber,skirt);
	cup *= 0.81 + 0.34*smoothstep(7.0,17.0,-edge) - 0.44*exp2(-abs(edge+5.2));
	float flank = 2.0*smoothstep(-9.0,9.0,p.x)-1.0;
	float bead = clamp(0.8+0.22*dir.x-0.23*flank+0.36*(wear-0.5),0.45,1.3);
	cup += vec3(0.065,0.077,0.087)*(1.4*seal+rib)*bead;
	// The rubber rolls into a recessed seat immediately below the
	// bead. Graduated compression follows the two strap lengths.
	cup *= 1.0-0.48*exp2(-1.27*abs(edge+3.7+0.22*head_fit.w*flank));
	// A pair of shallow gussets flexes between the nose bridge and
	// the valve seats. Keep the centre of the hard faceplate rigid.
	float hinge = q.x-17.0+0.26*(q.y+25.0);
	float flex = smoothstep(13.0,22.0,-q.y)*(1.0-smoothstep(29.0,40.0,-q.y));
	cup *= 1.0-flex*(0.54*exp2(-abs(hinge))-0.33*exp2(-abs(hinge-1.7)));

	// Diaphragm plate in front of the mouth. The vents run vertically
	// on the narrow flight mask and horizontally on the workshop mask.
	bool flight = mask_fit.x < 0.5;
	vec2 faceplate = vec2(p.x,p.y+46.0-3.5*mask_fit.z);
	vec2 half_size = flight ? vec2(8.0,5.0) : vec2(9.0,8.0);
	half_size.x += 4.0*mask_fit.w;
	float casing = length(max(abs(faceplate)-half_size,vec2(0.0)))-5.0;
	casing = mix(casing,length(faceplate)-12.5,mask_fit.z);
	float slots = flight ? p.x : p.y;
	float louvre = smoothstep(0.13,0.36,abs(fract(slots*0.24)-0.5));
	// The diaphragm cover has a solid central rib. A narrow metal
	// band retains the circular inlet on the pressure mask.
	float band = exp2(-1.52*abs(casing+2.3));
	louvre *= smoothstep(0.61,1.35,abs(flight ? faceplate.y : faceplate.x));
	vec3 panel = vec3(0.12,0.14,0.15)*(0.86+0.37*wear);
	panel *= 1.0-(1.0-smoothstep(-4.1,-2.3,casing))*(0.29+0.69*louvre);
	panel += vec3(0.30,0.33,0.35)*band*mask_fit.z;
	panel *= 0.83+0.26*smoothstep(-5.0,8.0,faceplate.y);
	cup *= 1.0-0.67*exp2(-abs(casing-1.0));
	cup = mix(cup,panel,1.0-smoothstep(-0.8,0.4,casing));
	cup += vec3(0.13)*exp2(-abs(casing+1.4)*1.64);

	// A clipped valve cap on one cheek and a smaller communication
	// pickup on the other. The cap rim rolls towards the lamp.
	float valve = step(0.0,p.x*mask_fit.y);
	vec2 port = vec2((q.x-30.5)*1.20,p.y+50.0-6.0*valve-(q.x-30.5)*0.22);
	// The pickup lead curves down to the voice unit under the chin.
	float wire = p.x*mask_fit.y+30.0-0.019*(p.y+49.0)*(p.y+49.0);
	cup *= 1.0-0.74*exp2(-abs(wire)*0.71)*smoothstep(49.0,52.0,-p.y);
	float radius = mix(6.9,11.7+1.1*mask_fit.w-2.3*mask_fit.z,valve);
	float r = length(port);
	float lip = r-radius;
	vec2 tilt = port/max(0.01,r);
	float gleam = clamp(0.5+0.5*dot(tilt,vec2(-sign(p.x),0.72)-dir.xy),0.0,1.0);
	float inner = exp2(-abs(lip+4.1)*1.36);
	vec3 disk = rubber*(0.44+0.82*inner);
	disk += vec3(0.24,0.26,0.28)*(0.36+gleam)*exp2(-abs(lip+1.9));
	float inset = valve*(1.0-smoothstep(-5.0,-4.1,lip));
	disk *= 1.0-0.67*inset;
	// Quarter-turn keyway and locking tab on the larger valve.
	float groove = 1.0-smoothstep(0.32,0.97,abs(port.x+0.35*port.y));
	disk += vec3(0.18,0.19,0.20)*(1.0-smoothstep(2.2,3.3,r))*(1.0-groove*inset);
	disk += vec3(0.37,0.26,0.13)*valve*mound(port,0.0,radius-2.2,2.4,1.1);
	cup *= 1.0-0.69*exp2(-abs(lip-0.4)*0.6);
	cup = mix(cup,disk,1.0-smoothstep(-0.6,0.54,lip));
	float under_chin = smoothstep(-71.0,-31.0,p.y);
	return cup*(light+vec3(0.039,0.046,0.051))*(0.53+0.47*under_chin)
		+ vec3(0.013,0.017,0.021)*seal;
}

vec3 helmet_wearer(vec3 start, vec3 dir, vec4 fit) {
	float pixel = clamp(0.53*length(fwidth(start)),0.22,5.0);
	float detail = 1.0-smoothstep(0.6,2.7,pixel);
	// The liner gives a little as the wearer braces into it. Apply the
	// same offset to the near focus point as to the view ray.
	float braced = max(0.0,eyes.w);
	float alert = max(0.0,-eyes.w);
	float head_y = 3.0+4.0*fit.x-1.64*braced+0.89*alert;
	start.y -= head_y;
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
	vec3 centre = vec3(side*facial_bones.x+0.41*head_fit.w,(0.38*fit.y+0.19*head_fit.w)*side,0.0);
	vec2 eye = u - vec2(abs(centre.x),centre.y);
	eye.y -= lid_shape.w*eye.x;
	// The operator can carry the gauge at the hip. Converge only as
	// the screen comes forward, allowing small glances while reading.
	vec2 aim = eyes.xy + vec2(-0.28*side,0.06);
	float study = 0.0;
	if (reading) {
		vec3 panel = transpose(mat3(helmet_to_tester))
			* (vec3(-0.012,0.0,-0.0525)-helmet_to_tester[3].xyz);
		study = smoothstep(0.17,0.32,panel.z);
		vec3 target = (panel*1000.0 - vec3(0.0,head_y,0.0))*scale;
		vec3 focus = normalize(target-centre-vec3(0.0,0.0,80.0));
		aim = mix(aim,clamp(12.0*focus.xy,vec2(-4.6,-5.4),vec2(4.6,3.0))+0.14*eyes.xy,study);
	}
	// The upper lid tracks a downward glance and meets the rising lower
	// lid on blink. The two corners stay anchored to the skull.
	float width = orbit_shape.x+0.29*side*fit.x;
	float span = max(0.0, 1.0-eye.x*eye.x/(width*width));
	span = mix(span,sqrt(span),0.40+0.11*features.y);
	float gaze = clamp(aim.y,-5.6,1.8);
	// The cheek rises in a squint. A sideways glance opens the
	// leading eye a little more than the trailing one.
	float turn = clamp(side*aim.x*0.31,-1.0,1.0);
	float effort = max(0.68*study,0.48*smoothstep(0.21,2.6,-gaze)+0.52*braced);
	float squint = clamp(0.09+0.55*effort+0.23*abs(turn)+0.14*features.y+0.23*braced-0.3*alert,0.0,1.0);
	// The outer canthus sits a little higher than the tear duct. The
	// low point of the lower lid is temporal to the pupil, the high
	// point of the upper lid nasal. Raise the cheek during closure.
	float shut = clamp(eyes.z+0.10*side*features.x*eyes.z*(1.0-eyes.z),0.0,1.0);
	float lower = (-orbit_shape.y-0.083*eye.x+0.27*gaze+1.28*shut+1.52*squint)*span;
	// Hooding of the upper lid is asymmetric. Keep the centre of the
	// pupil clear, letting the fold rest on the outer part of the iris.
	float hooding = (0.52+0.43*complexion.w)*smoothstep(-8.0,9.0,eye.x);
	float upper = lid_shape.z-0.093*eye.x+0.59*gaze+0.30*side*fit.x+0.42*turn-0.85*squint-hooding;
	upper += 0.95*alert-0.26*braced+0.29*side*features.x;
	float lid = mix(upper*span,lower,shut);
	// The crease on the nasal side tucks into the bridge. Let it
	// relax as the eye closes instead of flattening the whole lid.
	float canthus = mound(eye,-11.0,0.0,4.2,5.0);
	lid -= 0.70*canthus*span*(1.0-eyes.z);
	// The medial corner dips into a small tear duct, while the
	// outer corner is supported by the orbital rim.
	eye.y += 0.91*mound(eye,2.4-width,0.0,2.4,4.6);
	float upper_d = eye.y-lid;
	float lower_d = lower-eye.y;
	float age = complexion.w;
	float arch = 1.51*side*features.x+1.52*turn+0.67*gaze-1.26*shut;
	// Frontalis lifts the outer brow after a glance. During a pull
	// the inner brow drops and draws towards the bridge instead.
	arch += (3.4+1.41*side*features.x)*alert-0.77*braced;
	float brow = lid_shape.x + orbit_shape.w*eye.x - (0.005+0.006*fit.z)*eye.x*eye.x
		+ arch*mound(eye,4.0,14.0,14.0,11.0)
		- (1.43*effort+0.51*squint+2.1*braced)*mound(eye,-13.0,12.0,14.0,11.0)
		- (2.1+1.4*fit.z)*smoothstep(10.0,21.0,eye.x);

	// Break up highlights and pigmentation in skin space. Keeping the noise
	// fixed to the head avoids crawling patterns when the visor rotates.
	vec2 st = p.xy + fit.zw*80.0;
	float grain = textureLod(skin_noise,st*0.019,log2(5.6*pixel)).r;
	float mottling = textureLod(skin_noise,st*0.0054,log2(2.76*pixel)).r;
	float pore = textureLod(skin_noise,st*0.095,log2(23.0*pixel)).r;
	float cheek = mound(u,38.0,-16.0+head_fit.y+2.4*squint,21.0,9.0);
	// Small sun spots concentrate over the bridge and upper cheeks.
	// Use a separate cell lattice so pigment does not follow specular pores.
	vec2 spot_uv = st*0.30;
	vec3 seed = fract(floor(spot_uv.xyx)*vec3(0.1263,0.1493,0.1371));
	seed += dot(seed,seed.yzx+25.38);
	vec3 id = fract((seed.xxy+seed.yzz)*seed.zyx);
	vec2 spot = fract(spot_uv)-0.20-0.60*id.xy;
	float freckle = (1.0-smoothstep(0.035,0.34,length(spot)))*smoothstep(0.61,0.95,id.z)*detail;
	float exposure = cheek + 0.77*mound(u,4.0,-6.0,17.0,9.0);
	float socket = mound(eye,0.0,2.0,21.0,10.0);
	vec3 skin = mix(vec3(0.61,0.345,0.242),vec3(0.151,0.049,0.025),complexion.x);
	skin.g += 0.031*(complexion.y-0.5);
	skin *= 0.77+0.21*grain+0.26*mottling+0.25*(pore-0.5);
	float flushed = (0.32+0.44*features.z+0.71*mottling+0.39*braced)*exposure;
	skin *= 1.0-vec3(0.027,0.23,0.22)*flushed;
	skin *= 1.0-vec3(0.34,0.43,0.39)*exposure*freckle*(0.19+features.w);
	// The brow ridge and cheek are warmer at the edges where the light
	// transmits through skin. Cool the thin tissue over the eye socket.
	float ridge = mound(eye,2.5,10.0,14.0,5.6);
	skin *= 1.0 + vec3(0.18,0.10,0.059)*ridge - vec3(0.09,0.04,0.012)*socket;
	// Short reddish crescents at the inner corner, with a soft shadow
	// under the medial brow. This depth cue survives the tinted glass.
	skin *= 1.0-vec3(0.18,0.43,0.38)*canthus;
	skin *= 1.0-0.28*mound(eye,-13.0,8.0,8.0,6.0);
	skin *= 1.0-vec3(0.45,0.57,0.52)*socket;
	// Lower orbital crease curving into the tear trough, with a narrow
	// return of light from the raised fold on its cheek side.
	float bag = eye.y+9.4+1.76*age-1.53*squint-0.024*(eye.x-2.0)*(eye.x-2.0)+0.83*(grain-0.5);
	float trough = mound(eye,-3.0,-8.0,13.0,5.8);
	skin *= 1.0-vec3(0.20,0.32,0.23)*trough
		- age*trough*(0.54*exp2(-abs(bag))-0.31*exp2(-abs(bag+1.9)));
	float fold = upper_d-orbit_shape.z-0.08*eye.x-1.1*age+0.21*gaze-2.9*shut;
	fold += 0.39*(grain-0.5)+1.41*(1.0-span);
	float lid_shadow = 0.60*exp2(-abs(fold)*1.5)+0.98*exp2(-abs(upper_d-0.20))
		+ 0.47*exp2(-abs(lower_d-0.8))-0.31*exp2(-abs(lower_d-2.0));
	// Both shadows overlap at full closure.
	skin *= 1.0-min(0.94,sqrt(span)*lid_shadow);
	// The lashes lean out from their roots along the upper margin.
	// Let the outer lashes cast a thicker, irregular shadow on the lid.
	float flare = smoothstep(-10.0,12.0,eye.x);
	float lash_u = eye.x-(0.21+flare)*upper_d;
	float tuft = smoothstep(-0.7,0.8,sin(4.1*lash_u+2.0*grain)+0.42*sin(7.1*lash_u));
	float lashes = exp2(-abs(upper_d-0.42)/(0.52+flare*tuft));
	skin *= 1.0-0.77*lashes*smoothstep(-11.0,-1.0,eye.x)*(1.0-smoothstep(width-3.0,width+2.0,eye.x));
	skin *= 1.0-vec3(0.11,0.29,0.21)*span*exp2(-abs(lower_d-0.90)*0.90);
	// Brows taper towards the temple. The hairs fan up from the inner
	// corner and lie progressively flatter along the outer arch.
	float sweep = smoothstep(-19.0,20.0,eye.x);
	float brow_x = eye.x+1.8*braced*(1.0-sweep);
	float strand = brow_x - (0.32+2.45*sweep)*(eye.y-brow) + 1.64*grain;
	float hair = textureLod(scuff,vec2(strand*0.0041,eye.y*0.00043)+fit.zw,max(0.4,log2(2.6*pixel))).r;
	float fibre = fract(0.1031*floor(2.33*strand));
	fibre = fract(fibre*(33.33+fibre)*(3.81+fibre));
	float thickness = lid_shape.y*(1.14-0.57*sweep)*(1.0+0.42*(mottling-0.5)+0.083*side*features.x);
	float brows = mound(vec2(brow_x,eye.y-brow),-1.0,0.0,19.0,thickness);
	fibre = mix(0.5,fibre,detail);
	float density = smoothstep(0.13,0.67,brows*(0.09+hair+0.39*grain+0.21*pore+0.23*fibre));
	density *= smoothstep(-20.0,-13.0,brow_x+3.7*(hair-0.5));
	skin *= 1.0-(0.95-0.26*age*(1.0-fibre))*density;
	// Shallow expression lines above the brow and at the outer canthus.
	float crease = u.y-26.0+1.18*sin(0.17*p.x+fit.y)+0.31*sin(0.63*p.x)+1.8*grain-1.7*alert;
	float outer = eye.x-width;
	float temple = exp2(-abs(eye.y-0.24*outer+grain))+exp2(-abs(eye.y+0.39*outer+grain-0.5));
	temple += 0.61*exp2(-abs(eye.y+2.5+0.82*outer+grain));
	float frown = abs(u.x-5.0-0.20*(u.y-12.0)+0.94*braced);
	skin *= 1.0 - (age+0.54*alert)*(0.46*exp2(-abs(crease))+0.29*exp2(-abs(crease-4.3)))*mound(u,14.0,26.0,21.0,5.0)
		- (0.53*age+0.27*squint)*temple*mound(eye,20.0,0.0,6.5,5.8)
		- (0.34*age+0.28*effort+0.24*braced)*exp2(-frown)*mound(u,6.0,14.0,6.0,8.0);
	// The microphone and breath deflector sit against the bridge of
	// the nose. A double bead closes the silicone skirt at the cheeks.
	// Fit the skirt to the bridge and leave clearance below the eyes.
	vec2 cup = vec2(p.x*(1.0-0.017*head_fit.x),p.y-head_fit.z-head_fit.w*p.x*0.032);
	float edge = cup.y + 9.0 + 0.5*facial_bones.z - 4.0*mask_fit.z + 2.5*mask_fit.w
		+ (15.0+2.0*fit.x-head_fit.y)*smoothstep(3.0,20.0+facial_bones.y,abs(cup.x))
		- 17.0*smoothstep(41.0+fit.y*2.8,68.0,abs(cup.x))
		- (1.6*braced+0.61*shut)*smoothstep(12.0,36.0,u.x);
	float mask = 1.0-smoothstep(-0.8,0.8,edge);
	skin *= 0.28+0.72*smoothstep(-1.0,5.2,edge);
	skin *= 1.0-vec3(0.04,0.17,0.11)*exp2(-abs(edge-3.2)*0.72)*cheek;
	// A strip under the brow and cool bounce off the gauge housing.
	// The inner edge of each eyelid turns in towards the eyeball.
	float roll = span*(exp2(-abs(upper_d-0.9))-0.76*exp2(-abs(lower_d-1.3)));
	roll += 0.76*span*(exp2(-abs(fold-0.9))-exp2(-abs(fold+1.1)));
	roll += 0.67*trough*(exp2(-abs(bag+0.9))-exp2(-abs(bag-1.2)));
	n = normalize(n - vec3(0.0,0.51*roll,0.0));
	vec3 key = normalize(vec3(-0.84,0.60,0.56));
	float diffuse = max(0.0,0.22+0.78*dot(n,key));
	// A low strip behind the brow falls across the raised cheek,
	// leaving the deep-set side of the bridge in softer shadow.
	float shade = mound(eye,-5.0,brow-6.5,20.0,5.8);
	float nose_shadow = smoothstep(0.0,5.0,p.x)*mound(u,14.0,-4.5,11.8,16.0);
	diffuse *= (1.0-0.59*shade)*(1.0-0.83*nose_shadow);
	vec3 light = vec3(0.34,0.334,0.31)*diffuse + vec3(0.022,0.019,0.018)
		+ vec3(0.036,0.066,0.098)*max(0.0,dot(n,vec3(0.83,-0.46,0.32)));
	// Shelter under the visor rim and the hood at the temples. The
	// lower edge of that shadow curves up towards the nose bridge.
	float shelter = smoothstep(11.0,35.0,u.y+0.005*u.x*u.x);
	light *= 1.0-0.46*shelter;
	light += vec3(0.056,0.034,0.023)*cheek*max(0.0,n.z);
	// The rim of the nasal bridge intercepts the upper strip lamp.
	// The lower lids receive a little of its return from the cheeks.
	float return_light = max(0.0,0.63-0.37*n.y)*mound(eye,3.0,-3.1,17.0,9.0);
	light += vec3(0.037,0.022,0.017)*return_light;
	// Warm light scatters across the far cheek and the nasal ridge.
	float scatter = 0.041*max(0.0,0.57+0.43*n.y)*(1.0-diffuse);
	light += vec3(1.0,0.46,0.27)*scatter;
	light += vec3(0.009,0.022,0.026)*study*max(0.0,0.52-0.48*n.y);
	vec3 color = skin*light;
	float shine = pow(max(0.0,dot(reflect(-key,n),-dir)),19.0);
	color += vec3(0.029,0.026,0.024)*shine*(0.14+1.48*pore)*(1.0-density)*(1.0+0.58*braced);
	// A soft secondary highlight breaks at the nose, cheek and lid.
	float sheen = max(0.0,dot(n,normalize(vec3(-0.33,0.84,0.61)-dir)));
	color += vec3(0.008,0.008,0.010)*pow(sheen,29.0)*(0.57+pore)*(1.0-density);
	if (mask>0.0) {
		color = mix(color,respirator(cup,edge,grain,light,dir),mask);
	}
	// The liner wraps around the temples with a rolled fabric edge.
	float hood = u.x+0.15*max(0.0,u.y-4.0)+0.24*max(0.0,-u.y-12.0)-59.0-1.9*fit.x-head_fit.x;
	float forehead = u.y-40.0+0.0025*u.x*u.x+2.6*fit.z+0.9*sin(p.x*0.09+fit.y);
	float corner = max(0.0,17.0-abs(hood-forehead));
	hood = max(hood,forehead)+corner*corner/68.0+0.83*(grain-0.5);
	float binding = exp2(-0.52*abs(hood-2.4));
	float stitch = cos(2.1*(u.x-u.y)+1.74*grain)*(1.0-smoothstep(0.47,1.17,pixel));
	vec3 liner = vec3(0.008,0.011,0.014)*(0.49+grain+binding*(1.21+0.39*stitch));
	color *= 1.0-0.69*smoothstep(-9.0,0.0,hood);
	color = mix(color,liner,smoothstep(-1.8,0.2,hood));
	float opening = -max(upper_d,lower_d);
	if (span > 0.0 && opening > -0.85) {
		// Locate the globe below the centre of the lid, independently
		// of the local skin slope. Intersect it through the open lids.
		vec3 q = head_coordinates(centre);
		float rz = 91.0+7.0*smoothstep(24.0,64.0,abs(centre.x));
		centre.z = rz*(sqrt(max(0.0,1.0-dot(q.xy,q.xy)))-q.z)-12.0;
		vec3 v = normalize(ray);
		vec3 delta = p-centre;
		vec3 nearest = delta-v*dot(delta,v);
		vec3 globe = nearest-v*sqrt(max(0.0,144.0-dot(nearest,nearest)));
		vec3 axis = vec3(aim,sqrt(max(0.01,144.0-dot(aim,aim))))/12.0;
		vec3 iris = globe-12.0*axis;
		float d = length(iris);
		float radial = textureLod(scuff,0.042*iris.xy/max(1.0,d)+fit.zw,max(0.45,log2(3.2*pixel))).r;
		vec3 pigment = mix(vec3(0.091,0.037,0.014),vec3(0.075,0.144,0.149),complexion.z);
		// Warm flecks around the pupil give way to a dark limbal ring.
		pigment += vec3(0.070,0.034,0.012)*(1.0-smoothstep(3.1,4.6,d));
		float pupil = 2.84+0.54*fit.z-0.49*study+0.21*alert+0.11*braced;
		pigment *= (0.10+2.51*radial)*smoothstep(pupil-0.36,pupil+0.47,d)*(1.0-smoothstep(4.2,5.81,d));
		// The thin, pink conjunctiva thickens over the inner corner.
		// Reduce the white near both corners as it turns into the lid.
		float duct = smoothstep(width-7.4,width-2.7,-eye.x);
		vec3 white = mix(vec3(0.233,0.202,0.19),vec3(0.275,0.082,0.061),duct);
		white *= smoothstep(0.0,0.78,span)*(0.88+0.23*grain);
		vec3 cornea = mix(pigment,white,smoothstep(5.61,6.82,d));
		cornea *= (0.016+0.173*smoothstep(0.0,4.9,-upper_d))
			*(0.68+0.36*dot(normalize(globe),key))*(1.0-0.32*nose_shadow);
		cornea *= 0.5+0.5*smoothstep(-0.4,2.2,-lower_d);
		// A steeper corneal cap reflects the overhead strip. Its
		// reflection slides over the iris as the eye or camera turns.
		vec3 cap = normalize(globe-4.3*axis);
		vec3 lamp = normalize(vec3(-0.62,0.48,1.0));
		vec3 reflection = reflect(v,cap);
		// Integrate the submillimetre reflection over the footprint of
		// the camera pixel so it does not flash on and off as eyes turn.
		vec3 strip = (reflection-lamp)*vec3(4.5,10.0,7.0);
		vec3 blur = 1.0+pixel*pixel*vec3(0.36,1.39,0.64);
		float glint = exp2(-dot(strip,strip/blur))*inversesqrt(blur.x*blur.y);
		float bounce = max(0.0,dot(cap,normalize(vec3(0.21,-0.76,0.61)-v)));
		// The upper lid can occlude the lamp even when the viewer sees
		// the iris. Only the exposed tear film catches a bright glint.
		float exposed = smoothstep(0.28,2.9,-upper_d)*(1.0-0.65*nose_shadow);
		cornea += vec3(0.149,0.164,0.188)*glint*exposed
			+ vec3(0.016,0.035,0.043)*pow(bounce,95.0)*(0.06+study);
		cornea += vec3(0.023,0.025,0.026)*mound(vec2(eye.x,lower_d),-3.0,-0.26,7.4,0.36);
		cornea += vec3(0.048,0.033,0.024)*mound(vec2(eye.x,lower_d),2.5-width,-1.0,1.3,0.6);
		float edge_softness = 0.29+0.47*pixel;
		color = mix(color,cornea,smoothstep(-edge_softness,edge_softness,opening)*(1.0-shut*shut));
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
