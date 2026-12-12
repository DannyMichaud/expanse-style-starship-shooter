shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 palette[30];
uniform vec4 cloth : source_color;
uniform vec4 trim : source_color;
uniform vec4 plate : source_color;
uniform vec4 facing : source_color;
uniform vec2 shoulder_cut;
uniform bool command;
uniform vec4 badge : source_color;
uniform float roster = 1.0;
uniform float fit = 0.0;
uniform float service = 0.5;
uniform sampler2D digits : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D twill : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear : filter_linear_mipmap, repeat_enable;
varying vec3 local;
varying vec3 fibre;

void vertex() {
	int k = int(UV2.x + 0.5)*3;
	vec4 x = palette[k];
	vec4 y = palette[k+1];
	vec4 z = palette[k+2];
	mat3 frame = mat3(x.xyz,y.xyz,z.xyz);
	vec3 offset = vec3(x.w,y.w,z.w);
	local = VERTEX;
	// Sleeve ease and the cut of the shoulder covering vary with
	// the wearer. Leave the sockets and glove contact points in place.
	if (k == 0 || k == 15) {
		float size = fit*(1.0-smoothstep(0.10,0.24,-local.y));
		VERTEX.y += size*local.x*(k == 0 ? 0.07 : -0.07);
		VERTEX.z *= 1.0+size*0.061;
		if (COLOR.a > 0.015 && COLOR.a < 0.05) {
			// Take the collar and waist lines from the current shoulder
			// and hip joints. The suit may be upside down on the couch.
			vec3 left = vec3(palette[0].w,palette[1].w,palette[2].w);
			vec3 right = vec3(palette[15].w,palette[16].w,palette[17].w);
			vec3 hips = vec3(palette[6].w,palette[7].w,palette[8].w)
				+ vec3(palette[21].w,palette[22].w,palette[23].w);
			vec3 across = right-left;
			across *= inversesqrt(max(1e-9,dot(across,across)));
			vec3 ahead = cross(across,left+right-hips);
			ahead *= inversesqrt(max(1e-9,dot(ahead,ahead)));
			vec3 up = cross(ahead,across);
			mat3 collar = transpose(frame)*mat3(across,up,ahead);
			float raise = 1.0-smoothstep(-0.12,0.98,dot(y.xyz,up));
			// The inboard seam follows the collar. The outer badge and
			// hem follow the arm. Preserve loft between the two frames.
			float outboard = local.x*(k == 0 ? -1.0 : 1.0);
			float inner = 1.0-smoothstep(-0.035,0.079,outboard);
			float tether = 0.46*inner*(1.0-smoothstep(0.31,0.81,UV.y));
			float radius = length(VERTEX);
			VERTEX = normalize(mix(VERTEX,collar*VERTEX,tether))*radius;
			NORMAL = mix(NORMAL,collar*NORMAL,tether);
			float skirt = smoothstep(0.36,0.68,UV.y)*(1.0-smoothstep(0.84,1.0,UV.y));
			float wave = UV.y*22.0 + 4.6*sin(TAU*UV.x) + fit;
			float front = abs(sin(TAU*UV.x));
			float draw = skirt*raise*front*(0.6+0.4*sin(TAU*UV.x));
			float drop = smoothstep(0.34,0.80,UV.y);
			// Compress the crown where the harness passes underneath.
			// The outer hem hangs over the deltoid until a reach pulls
			// the slack back up. Leave the badge mount on the arm.
			float crown = (1.0-smoothstep(0.22,0.49,UV.y))*inner;
			float sag = (1.0-raise)*drop*(1.0-smoothstep(0.040,0.085,outboard));
			VERTEX.y -= 0.012*crown+0.011*front*sag;
			VERTEX.x += (k == 0 ? 0.018 : -0.018)*crown;
			VERTEX.z *= 1.0+0.083*skirt*front;
			// Bias folds radiate from the front armhole under load.
			float crease = wave+2.8*shoulder_cut.x+1.7*raise;
			float pinch = front*skirt*(0.23+0.77*raise);
			VERTEX.z += 0.0056*pinch*cos(crease);
			NORMAL.y -= 0.47*pinch*sin(crease)*NORMAL.z;
			float tension = skirt*front*(0.68+0.32*fit);
			VERTEX.y -= drop*shoulder_cut.x*(0.25+0.75*front);
			VERTEX.z *= 1.0-0.042*drop+shoulder_cut.x*3.2*skirt;
			VERTEX.z += tension*0.0036*sin(wave);
			NORMAL.y += 0.29*tension*cos(wave)*NORMAL.z;
			VERTEX.y += 0.017*draw;
			VERTEX.z += 0.0046*draw*sin(wave);
			NORMAL.y += 0.30*draw*cos(wave)*NORMAL.z;
		}
	}
	if (COLOR.a > 0.35) {
		// Gather cloth along the inside of a bent joint while drawing
		// the far side taut. Evaluate in rest space to keep the folded
		// fabric attached to the wearer through the full gait cycle.
		bool leg = COLOR.a > 0.45;
		float d = -local.y;
		float dist = abs(d-(leg ? 0.410 : 0.302));
		float zone = 1.0-smoothstep(0.08,0.212,dist);
		// Allow different amounts of ease over the biceps and thigh.
		// Fade out before the wrist, shoulder and boot seals.
		float ease = smoothstep(0.05,0.19,d)*(1.0-smoothstep(0.20,0.36,d));
		VERTEX.xz *= 1.0+0.082*fit*ease;
		float tape = 1.0-smoothstep(0.014,0.038,abs(d-(leg ? 0.676 : 0.126)));
		vec3 radial = normalize(vec3(local.x,0.0,local.z));
		vec3 distal = palette[k+4].xyz;
		float squash = -dot(frame*radial,distal);
		float seed = roster*1.73 + float(k)*0.753;
		float wrinkle = 119.0*d + seed + 1.8*radial.x + 1.3*radial.z
			+ 1.7*sin(d*21.0+seed+2.2*radial.z);
		float bias = 67.0*d+2.5*radial.z+2.0*sin(d*24.0+radial.x*2.5+seed);
		float amplitude = zone*(0.0024+0.0028*squash)*(1.0-tape);
		float rate = 119.0;
		if (!leg) {
			// The reinforced outside resists compression. Across the
			// crook, folds turn into the wrist seam and die out at
			// different points instead of running around the whole arm.
			float outer = radial.x*(k == 0 ? -1.0 : 1.0);
			float pad = smoothstep(0.51,0.86,outer)*(1.0-smoothstep(0.051,0.092,dist));
			float skew = 22.0*radial.z-12.0*outer;
			wrinkle += (d-0.302)*(skew-61.0*dist);
			rate += skew-122.0*dist;
			bias += 2.7*outer*radial.z+0.58*seed;
			amplitude *= (1.0-0.87*pad)*(0.75+0.25*sin(bias));
		}
		float fold = sin(wrinkle)+0.69*cos(bias);
		VERTEX += radial*(amplitude*fold);
		NORMAL.y += amplitude*(rate*cos(wrinkle)-46.0*sin(bias));
		if (!leg) {
			// The band restricts the sleeve on a reach. Folds form on
			// both sides of the tape and flatten out over the biceps.
			float pleat = 123.0*(d-0.126)+0.53*radial.z+0.38*radial.x;
			float gather = (1.0-tape)*smoothstep(0.037,0.079,d)
				*(1.0-smoothstep(0.154,0.227,d))*(0.71+0.29*squash);
			VERTEX += radial*gather*(0.0031+0.0041*cos(pleat));
			NORMAL.y -= gather*0.50*sin(pleat);
			// The bias panel pulls taut across the outside of a bent
			// arm. The inside shortens, pushing cloth behind the cuff.
			float slack = smoothstep(0.128,0.182,d)*(1.0-smoothstep(0.195,0.232,d));
			float bend = 1.0-clamp(dot(frame[1],distal),0.0,1.0);
			float mass = slack*(0.56+0.44*squash)*(0.5+0.5*bend);
			VERTEX += radial*mass*(0.0085+0.0047*sin(bias));
			NORMAL.y += 0.28*mass*cos(bias);
		}
	}
	vec3 p = frame*VERTEX + offset;
	if (UV2.y > 0.0) {
		// Resolve both ends about the actual pivot. Keep part of the
		// cross-section volume when the elbow or knee bends sharply.
		vec3 lower = VERTEX + vec3(0.0,COLOR.a > 0.45 ? 0.410 : 0.302,0.0);
		x = palette[k+3];
		y = palette[k+4];
		z = palette[k+5];
		mat3 next = mat3(x.xyz,y.xyz,z.xyz);
		p = mix(p,next*lower + vec3(x.w,y.w,z.w),UV2.y);
		frame = mat3(mix(frame[0],x.xyz,UV2.y),mix(frame[1],y.xyz,UV2.y),mix(frame[2],z.xyz,UV2.y));
		vec3 span = frame*vec3(VERTEX.x,0.0,VERTEX.z);
		p += span * (length(VERTEX.xz)/max(0.01,length(span))-1.0)*0.68;
	}
	VERTEX = p;
	NORMAL = normalize(frame*NORMAL);
	fibre = mat3(MODELVIEW_MATRIX)*frame[1];
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = pow(COLOR.rgb,vec3(2.2));
	}
}

float seam(float p,float w,float pixel) {
	return 1.0 - smoothstep(w,w + max(pixel,0.0001),abs(p));
}

void fragment() {
	// Offset each sleeve in the wear map. Scuffs stay on the actual
	// fibres as the arm bends and the camera changes sides.
	vec2 surface = local.xy + vec2(0.41,-0.62)*local.z;
	if (COLOR.a>0.35) {
		// Follow the tube to avoid streaks over a bent arm.
		surface = vec2(UV.x*0.5,UV.y);
	}
	surface += vec2(0.13*fit,0.057*roster+0.19*UV2.x);
	float grain = texture(wear,surface*8.2).r - 0.5;
	float stain = texture(wear,surface*2.2).r - 0.5;
	float rub = smoothstep(0.032,0.35,grain + 0.62*stain);
	float soil = smoothstep(0.01,0.26,-stain-0.41*grain);
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.57;
	METALLIC = 0.12;
	if (COLOR.a > 0.35) {
		vec2 uv = vec2(UV.x*0.55,UV.y);
		vec2 px = fwidth(uv);
		float visible = 1.0-smoothstep(0.001,0.006,max(px.x,px.y));
		vec2 twine = texture(twill,uv*2.4).rg-0.5;
		// Two turned seams with paired periodically interrupted stitches.
		float panel = abs(fract(UV.x*2.0 + 0.041*sin(UV.y*11.0))-0.5)*0.275;
		float run = abs(panel-0.051);
		float piping = seam(run,0.0035,px.x);
		float course = cos(uv.y*TAU*173.0)*(1.0-smoothstep(0.0011,0.003,px.y));
		float stitch = seam(run-0.0048,0.00064,px.x*0.5)*(0.56+0.44*course)*visible;
		float binding = 0.0;
		bool sleeve = COLOR.a < 0.45;
		float distance_to_tape = uv.y-(sleeve ? 0.126 : 0.676);
		float edge = abs(distance_to_tape);
		float tape_width = sleeve ? 0.0105 : 0.007;
		binding = seam(edge,tape_width,px.y);
		float strand = cos(uv.x*TAU*171.0)*(1.0-smoothstep(0.0011,0.003,px.x));
		float welt = seam(edge-tape_width,0.0012,px.y*0.5) * visible;
		stitch = mix(stitch,seam(edge-tape_width+0.003,0.00065,px.y*0.5)*(0.56+0.44*strand)*visible,binding);
		vec3 web = mix(trim.rgb,badge.rgb,sleeve ? 0.94 : 0.14);
		if (sleeve && command) {
			float second = seam(distance_to_tape-0.022,0.0038,px.y);
			binding = max(binding,second);
			web = badge.rgb;
		}
		ALBEDO = mix(cloth.rgb,web*0.72,binding)*(1.0 + 0.54*grain + 0.4*stain + 0.45*twine.x);
		ALBEDO *= (1.0-0.58*piping*(1.0-binding)) * (1.0-0.61*welt);
		if (sleeve) {
			// The rim of the shoulder pad and the upper cuff both
			// exclude the broad bounce from the compartment floor.
			float cap = 0.081+0.014*sin(TAU*UV.x)+shoulder_cut.x;
			float shadow = 1.0-smoothstep(cap-0.028,cap+0.025,uv.y);
			float cuff = 1.0-smoothstep(0.023,0.052,abs(uv.y-0.229));
			ALBEDO *= (1.0-0.58*shadow)*(1.0-0.40*cuff);
		}
		ALBEDO += vec3(0.14,0.114,0.088)*stitch;
		// Bias-cut reinforcement over the outside of each elbow and
		// knee. Two rows of thread hold the raised patch down. The outer
		// seam fades where the suit rubs on rails and hatch coamings.
		float side = UV2.x > 4.5 ? 1.0 : -1.0;
		float outside = abs(fract(UV.x+(side>0.0 ? 0.5 : 0.0))-0.5)*0.55;
		float bend = uv.y-(sleeve ? 0.302 : 0.410);
		float patch_edge = length(max(vec2(outside-0.049,abs(bend)-0.053),vec2(0.0)))-0.027;
		float footprint = max(px.x,px.y);
		float patch = 1.0-smoothstep(-0.001,0.001+footprint,patch_edge);
		float hem = seam(patch_edge+0.006,0.0008,0.45*footprint)*visible;
		float scuff = (0.24+0.76*service)*rub;
		vec3 pad = mix(cloth.rgb,plate.rgb,0.45)*(0.89+0.71*grain+0.47*twine.y);
		pad += vec3(0.028,0.023,0.019)*scuff;
		ALBEDO = mix(ALBEDO,pad,patch);
		ALBEDO *= 1.0-0.64*seam(patch_edge,0.002,0.45*footprint);
		ALBEDO += vec3(0.145,0.118,0.077)*hem*(0.64+0.36*course);
		ALBEDO *= 1.0-0.33*soil*service;
		ALBEDO += vec3(0.012,0.010,0.009)*scuff*(1.0+0.54*piping);
		vec3 tangent = normalize(cross(NORMAL,fibre));
		float ridge = seam(run-0.003,0.0012,px.x*0.5) * (1.0-binding) * visible;
		vec3 along = cross(tangent,NORMAL);
		NORMAL = normalize(NORMAL + 1.58*(tangent*twine.x + along*twine.y)
			+ 0.28*(tangent*ridge*sign(panel-0.051)+along*welt*sign(distance_to_tape)));
		RIM = 0.22 + 0.11*grain;
		RIM_TINT = 0.68;
		ROUGHNESS = 0.83 + 0.18*grain - 0.14*binding - 0.13*patch*scuff;
		METALLIC = 0.0;
	} else if (COLOR.a > 0.25) {
		// The outer welt recesses between two layers of rubber. Polished
		// tread faces pick up dust along the footprint.
		float worn = smoothstep(0.113,0.122,-local.y);
		float recess = seam(local.y+0.081,0.0015,fwidth(local.y)*0.48);
		float course = (local.z+abs(local.x)*0.22)*128.0;
		float grip = cos(course*TAU)*(1.0-smoothstep(0.18,0.58,fwidth(course)));
		ALBEDO *= (1.0-0.71*recess)*(1.0+0.36*grain);
		ALBEDO += vec3(0.048,0.043,0.037) * worn * (0.66+stain+0.18*grip);
		ROUGHNESS = 0.77-0.21*worn+grain*0.19;
		METALLIC = 0.0;
	} else if (COLOR.a < 0.05) {
		ALBEDO = plate.rgb*(0.99 + 0.53*grain + 0.39*stain);
		ROUGHNESS = clamp(0.46 + 0.28*grain + 0.15*stain,0.24,0.75);
		METALLIC = 0.36;
		if (COLOR.a > 0.015) {
			// The abrasion panel turns under the shoulder pad. Its diagonal
			// top seam and double-stitched hem follow the cut of the yoke.
			vec2 fabric = vec2(UV.x*0.64,UV.y*0.20);
			vec2 yarn = texture(twill,fabric*2.7).rg-0.5;
			float side = UV2.x > 4.5 ? 1.0 : -1.0;
			float crown = UV.y - 0.395 + 0.068*side*cos(TAU*UV.x) + 0.033*sin(2.0*TAU*UV.x);
			crown -= shoulder_cut.y*(0.38+0.62*abs(cos(TAU*UV.x)));
			float panel = 1.0-smoothstep(-0.014,0.014,crown);
			float join = min(abs(crown),abs(UV.y-0.766));
			float pixel = fwidth(UV.y);
			// A pair of darts rounds the cap against the collar. Roll
			// the bias tape under the rim where it meets the sleeve.
			float dart = abs(abs(local.z)+side*local.x*0.26+0.29*local.y-0.047);
			float edge_px = fwidth(dart);
			float edge = seam(dart,0.0021,0.6*edge_px)*panel;
			float hem = seam(dart-0.0037,0.00063,0.5*edge_px)*panel
				*(1.0-smoothstep(0.0011,0.003,edge_px));
			float piping = seam(join,0.009,pixel*0.43);
			float thread = seam(join-0.022,0.003,pixel*0.37)
				* (1.0-smoothstep(0.007,0.024,pixel));
			float stitch = cos(TAU*203.0*fabric.x)*(1.0-smoothstep(0.001,0.003,fwidth(fabric.x)));
			// The outside panel is stitched through its padding. The
			// fabric gathers in short runs along the turned lower seam.
			float pucker = cos(97.0*UV.x+0.65*sin(247.0*UV.x)+fit);
			float gather = (1.0-smoothstep(0.0,0.11,join))
				* (1.0-smoothstep(0.003,0.012,fwidth(fabric.x)));
			ALBEDO = mix(mix(cloth.rgb,plate.rgb,0.47),facing.rgb,panel)
				* (1.0 + 0.65*grain + 0.39*stain + 0.81*yarn.x);
			ALBEDO *= 1.0-0.22*gather*(1.0+0.78*pucker);
			ALBEDO *= (1.0-0.66*piping)*(1.0-0.47*edge)*(1.0-0.59*smoothstep(0.77,0.84,UV.y));
			ALBEDO += vec3(0.116,0.102,0.083)*max(thread,hem)*(0.63+0.37*stitch);
			vec3 along = cross(NORMAL,fibre);
			along *= inversesqrt(max(dot(along,along),1e-9));
			NORMAL = normalize(NORMAL + along*(1.36*yarn.x+0.23*pucker*gather) +
				cross(along,NORMAL)*(1.36*yarn.y+0.29*piping*sign(crown)));
			ROUGHNESS = 0.78 + 0.19*grain - 0.12*panel;
			SPECULAR = 0.23+0.11*panel;
			METALLIC = 0.0;
			vec2 label = vec2((0.25-UV.x)*24.0, (UV.y-0.546)*7.1);
			vec2 ext = abs(label);
			vec2 px = fwidth(label);
			float field = seam(max(ext.x*0.8,ext.y*1.55),1.0,max(px.x,px.y)*0.55);
			float signal = seam(UV.y-0.686,0.030,pixel*0.55)
				* (1.0-smoothstep(0.093,0.105,abs(UV.x-0.25)));
			float number = label.x < 0.0 ? floor(roster*0.1) : mod(roster,10.0);
			vec2 glyph = vec2((number+fract(label.x))*0.1,label.y+0.5);
			vec2 span = vec2(0.1,1.0);
			float ink = textureGrad(digits,glyph,dFdx(label)*span,dFdy(label)*span).r;
			ink *= step(ext.x,1.0)*step(ext.y,0.5);
			float chips = smoothstep(0.17,0.41,grain+stain*0.51+0.075*service);
			float fray = smoothstep(0.0,0.02,0.04-join)*rub;
			ALBEDO *= 1.0-0.53*soil*service;
			ALBEDO += vec3(0.054,0.044,0.033)*service*fray;
			ALBEDO = mix(ALBEDO,badge.rgb*(0.68+grain),signal*(1.0-chips));
			if (UV2.x > 4.5) {
				ALBEDO = mix(ALBEDO,vec3(0.012,0.016,0.021),field*0.89);
				ALBEDO = mix(ALBEDO,vec3(0.56,0.55,0.48),ink*(1.0-0.75*chips));
				ROUGHNESS += 0.13*field;
			}
		} else {
			// Worn paint on the lip of each hard guard. Short scratches
			// follow the direction of travel.
			float bevel = smoothstep(0.16,0.42,abs(UV.y-0.51));
			float worn = bevel*mix(0.21,0.83,service)*rub;
			float drag = texture(wear,vec2(surface.x*39.0,surface.y*2.7)).r;
			float scratch = smoothstep(0.65,0.84,drag)*rub*service;
			ALBEDO *= 1.0-0.8*seam(UV.y-0.74,0.009,fwidth(UV.y));
			ALBEDO = mix(ALBEDO,vec3(0.22,0.225,0.216),min(0.92,worn+scratch));
			ROUGHNESS -= 0.15*worn;
			METALLIC += 0.38*worn;
			if (abs(UV2.x-1.0)<0.5 || abs(UV2.x-6.0)<0.5) {
				// Raised perimeter around the forearm guard, inset
				// fasteners, and the short painted registration mark.
				float width = max(fwidth(local.x),fwidth(local.y));
				vec2 at = vec2(local.x,local.y+0.124);
				float border = length(max(abs(at)-vec2(0.031,0.042),vec2(0.0)))-0.017;
				float rim = seam(border,0.0014,width*0.62);
				float rivet = length(abs(at)-vec2(0.034,0.047));
				float stud = seam(rivet,0.0037,width*0.6);
				float mark = seam(at.y+0.029,0.0033,width*0.5)*seam(at.x,0.021,width*0.5);
				float face = smoothstep(0.05,0.074,local.z);
				ALBEDO *= 1.0-face*(0.63*rim+0.85*stud);
				ALBEDO += face*vec3(0.29)*seam(rivet,0.0021,width*0.49);
				ALBEDO = mix(ALBEDO,badge.rgb*0.66,face*mark*(1.0-soil*service));
			}
		}
	} else if (COLOR.a < 0.15) {
		ROUGHNESS = 0.36 + grain*0.28;
		METALLIC = 0.74;
	} else {
		ROUGHNESS = 0.76 + grain*0.17;
		METALLIC = 0.0;
	}
}
