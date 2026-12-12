// Only the close rig uses this insert. Distances are in millimetres in
// helmet space. The corneas move independently of the knitted skull cap.
uniform vec3 eyes = vec3(0.0); // horizontal and vertical gaze, lid closure

float mound(vec2 p, float x, float y, float w, float h) {
	vec2 d = (p - vec2(x,y)) / vec2(w,h);
	return exp2(-dot(d,d));
}

// Positive outside. A continuous relief from temple to temple keeps
// profile, nose, cheeks and brow on one surface behind the face shield.
float profile_distance(vec3 p) {
	vec2 u = vec2(abs(p.x),p.y);
	float orbit = mound(u,32.0,1.0,21.0,13.0);
	float brow = mound(u,25.0,16.0+0.10*u.x,29.0,8.0);
	float cheek = mound(u,40.0,-22.0,23.0,16.0);
	float chin = mound(u,0.0,-76.0,25.0,17.0);
	float nasal_bridge = mound(u,0.0,-11.0,8.0,29.0);
	float tip = mound(u,0.0,-28.0,10.0,9.0);
	float wing = mound(u,12.0,-31.0,6.5,5.0);
	float cup = mound(u,0.0,-58.0,39.0,34.0);
	float cheekbone = smoothstep(24.0,64.0,u.x);
	float jaw = smoothstep(29.0,87.0,-u.y);
	float z = p.z - 6.5*brow + 13.0*orbit - 6.0*cheek - 12.0*nasal_bridge
		- 10.0*tip - 4.5*wing - 32.0*cup - 12.0*chin;
	vec3 q = vec3(p.x/(75.0-11.0*jaw), (p.y-5.0)/130.0,
		(z-12.0)/(91.0+7.0*cheekbone));
	return (length(q)-1.0)*79.0;
}

vec3 helmet_wearer(vec3 start, vec3 dir, vec4 fit) {
	start.y -= 3.0+4.0*fit.x;
	vec3 scale = vec3(0.99+0.057*fit.y,0.97+0.06*fit.z,1.0);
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
	vec2 eye = u - vec2(32.0,0.0);
	eye.y -= 0.084*eye.x;
	float span = max(0.0, 1.0-eye.x*eye.x/221.0);
	float lid = mix(4.5-0.09*eye.x+0.66*fit.x,-3.1,eyes.z)*span;
	float lower = (-3.45-0.06*eye.x)*span;
	float rim = abs(eye.y-lid);
	float brow = 14.5 + 2.0*fit.x + 0.22*eye.x - 0.011*eye.x*eye.x;
	float pore = textureLod(scuff,p.xy*0.018+fit.zw,0.0).r;
	float hair = textureLod(coating,vec2(eye.x+0.66*eye.y,eye.y)*vec2(0.046,0.012),0.0).r;
	float socket = mound(u,32.0,1.0,19.0,11.0);
	float fold = exp2(-abs(eye.y-lid-3.5)*1.4)*smoothstep(0.0,0.45,span);
	float brows = mound(vec2(eye.x,eye.y-brow),-2.0,0.0,18.0,3.6);
	vec3 skin = mix(vec3(0.51,0.261,0.149),vec3(0.166,0.060,0.033),fit.w);
	skin *= 0.85 + 0.37*pore;
	skin *= 1.0 - 0.59*socket - 0.40*fold;
	float bag = eye.y+9.0-0.023*(eye.x-2.0)*(eye.x-2.0);
	skin *= 1.0 - vec3(0.16,0.29,0.28)*exp2(-abs(bag)*0.5)*span;
	skin *= 1.0 - vec3(0.12,0.32,0.33)*mound(u,34.0,-8.0,15.0,4.0);
	skin *= 1.0 - 0.88*smoothstep(0.08,0.54,brows*(0.49+hair));
	// Shallow expression lines above the brow and at the outer canthus.
	float crease = eye.y - 27.5 + 1.12*sin(0.25*u.x+fit.y);
	float temple = exp2(-abs(eye.y-0.24*(eye.x-14.0)))+exp2(-abs(eye.y+0.39*(eye.x-14.0)));
	skin *= 1.0 - 0.19*exp2(-abs(crease))*mound(u,14.0,28.0,17.0,4.0)
		- 0.28*temple*mound(eye,20.0,0.0,5.5,4.8);
	skin *= 1.0 - 0.89*span*exp2(-rim*0.69);
	// The microphone and breath deflector sit against the bridge of
	// the nose. A double bead closes the silicone skirt at the cheeks.
	float edge = u.y + 13.0 + 17.0*smoothstep(3.0,28.0,u.x)
		- 17.0*smoothstep(41.0,68.0,u.x);
	float mask = 1.0-smoothstep(-0.8,0.8,edge);
	float bead = exp2(-abs(edge+2.7)) + 0.6*exp2(-abs(edge+7.0));
	float ribs = smoothstep(0.13,0.37,abs(fract(u.y/5.3)-0.5))
		* smoothstep(34.0,41.0,-u.y)*(1.0-smoothstep(13.0,16.0,u.x));
	skin *= smoothstep(-1.0,4.5,edge);
	skin = mix(skin,vec3(0.043,0.058,0.064)*(0.77+2.3*bead-0.64*ribs),mask);
	// A strip under the brow and cool bounce off the gauge housing.
	vec3 key = normalize(vec3(-0.84,0.60,0.56));
	float diffuse = max(0.0,0.09+0.91*dot(n,key));
	vec3 light = vec3(0.22,0.24,0.26)*diffuse + vec3(0.017,0.015,0.014)
		+ vec3(0.036,0.066,0.098)*max(0.0,dot(n,vec3(0.83,-0.46,0.32)));
	vec3 color = skin*light;
	float shine = pow(max(0.0,dot(reflect(-key,n),-dir)),19.0);
	color += vec3(0.014,0.013,0.012)*shine*(0.55+pore+bead);
	float opening = min(lid-eye.y,eye.y-lower);
	if (span > 0.0 && opening > -0.7) {
		vec2 iris = eye-vec2(eyes.x*sign(p.x)-0.72,eyes.y+1.4);
		float d = length(iris);
		vec3 white = vec3(0.38,0.30,0.255)*smoothstep(0.0,0.66,span);
		vec3 pigment = mix(vec3(0.085,0.042,0.023),vec3(0.11,0.14,0.13),fit.z);
		pigment *= smoothstep(2.0,3.1,d)*(1.0-smoothstep(4.5,5.6,d));
		vec3 cornea = mix(pigment,white,smoothstep(5.4,6.3,d))*light;
		cornea *= 0.28+0.5*smoothstep(0.2,4.8,lid-eye.y);
		vec2 glint = iris + 2.1*dir.xy*vec2(sign(p.x),1.0);
		cornea += vec3(0.26,0.28,0.31)*mound(glint,-sign(p.x)*2.1,1.1,0.89,0.64);
		color = mix(color,cornea,smoothstep(-0.65,0.67,opening)*(1.0-eyes.z));
	}
	return 1.82 * color * (1.0-smoothstep(0.5,5.0,dist))
		* smoothstep(38.0,79.0,p.z) * smoothstep(-83.0,-22.0,p.y)
		* (1.0-smoothstep(20.0,53.0,p.y));
}
