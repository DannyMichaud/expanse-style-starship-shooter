shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Part coordinates anchor the finish to the moving bay. On the rolled
// pressure skin UV measures length along and distance back from the tear.
uniform sampler2D coating : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
// The decks and the torn wall share the steel finish. Only the deck
// material supplies the moving origin and the crash couch footprint.
uniform bool walkway = false;
uniform bool plant = false;
uniform bool bridge = false;
uniform float pressure = 1.0;
uniform vec2 deck_origin = vec2(0.0);
uniform vec3 sled = vec3(0.0);
uniform vec2 kit;
uniform vec4 fleet : source_color;
varying vec3 part;
varying vec3 facet;

void vertex() {
	part = VERTEX;
	facet = NORMAL;
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = pow(COLOR.rgb, vec3(2.2));
	}
}

float line(float d, float width) {
	float pixel = max(fwidth(d) * 0.61, 0.00001);
	return (1.0 - smoothstep(max(0.0, width - pixel), width + pixel, abs(d))) * min(1.0,width / pixel);
}

// Split stencil on the two halves of a pressure-door mat. Keep the
// numerals in deck coordinates so a camera rebase cannot rename a door.
float hatch_id(vec2 p, bool first) {
	vec2 zero = abs(p+vec2(0.169,0.0))-vec2(0.047,0.116);
	float d = abs(length(max(zero,vec2(0.0)))-0.052);
	d = max(d,0.043-abs(p.y));
	vec2 q = p-vec2(0.169,0.0);
	if (first) {
		d = min(d,max(abs(q.x),abs(q.y)-0.153));
		d = min(d,max(abs(q.y+0.161+q.x*0.6),abs(q.x+0.042)-0.042));
	} else {
		d = min(d,max(abs(abs(q.y)-0.168),abs(q.x)-0.095));
		d = min(d,max(abs(q.y),abs(q.x)-0.095));
		d = min(d,max(abs(abs(q.y)-0.084)-0.072,abs(q.x+sign(q.y)*0.095)));
	}
	return line(max(0.0,d),0.031);
}

void fragment() {
	vec3 n = abs(facet);
	vec2 p = n.z > 0.53 ? part.xy : vec2(n.x > n.y ? part.y : part.x, part.z);
	if (walkway) {
		p = part.xz + deck_origin;
	}
	vec3 scan = texture(coating,p*1.33).rgb;
	float grainy = texture(grain,p*2.17).r;
	float scuff = texture(grain,p.yx*vec2(5.61,0.94)).r;
	float age = clamp(1.0 + 2.1 * (scan.g - 0.244), 0.36, 1.49);
	float grit = clamp((scuff - 0.51)*2.5 + (grainy-0.51)*1.75, -1.0, 1.0);
	float id = COLOR.a;
	vec3 steel = OUTPUT_IS_SRGB ? vec3(0.69,0.67,0.62) : vec3(0.43,0.409,0.354);
	vec3 paint = COLOR.rgb * age;
	float rough = 0.65 + grit * 0.16;
	float metal = 0.28;
	float shade = 1.0;
	float height = grit * 0.00026;
	float specular = 0.5;
	if (walkway) {
		// Footfalls polish the routes between hatches and stations. The
		// scuffs follow the traffic, even when the room changes origin.
		// The source roughness plate has a mean of 0.284. Centre it
		// before combining the two scales to preserve the dark strokes.
		grit = clamp((scuff-0.284)*4.6 + (grainy-0.284)*4.3,-1.0,1.0);
		vec2 sheet = p/vec2(1.6,1.32);
		vec2 joint = (0.5-abs(fract(sheet+0.5)-0.5))*vec2(1.6,1.32);
		float seam = min(joint.x,joint.y);
		vec2 phase = fract(floor(sheet+0.5) * mat2(vec2(0.194,0.375),vec2(0.507,0.293)));
		// Neighbouring cassettes have different replacement dates.
		// Anchor each colour to the sheet, not its current array slot.
		paint *= 0.75+0.35*phase.x+0.16*phase.y;
		vec2 bay = vec2(p.x/9.6,p.y/2.64);
		float hatch = abs(fract(bay.x-0.33333+0.5)-0.5)*9.6;
		float aisle = abs(fract(bay.y+0.5)-0.5)*2.64;
		float across = min(hatch,abs(fract(bay.x+0.5)-0.5)*9.6);
		float path = 1.0 - smoothstep(0.12,0.86,min(aisle,across)+grit*0.14);
		// Cross two passes of abrasion at a shallow angle. Warp the
		// long scratches around foot pivots rather than along UV seams.
		vec2 warp = 0.028*sin(p.yx*7.2+p*3.9) + 0.013*sin(p*12.7-p.yx*9.0);
		vec2 skew = mat2(vec2(0.951,-0.309),vec2(0.309,0.951))*(p+warp);
		vec3 lengthwise = texture(coating,skew*vec2(0.81,3.32)).rgb;
		vec3 transverse = texture(coating,skew.yx*vec2(0.65,2.97)).rgb;
		vec3 rub = mix(lengthwise,transverse,smoothstep(-0.14,0.14,aisle-across));
		float drag = smoothstep(0.17,0.263,rub.r+0.022*grit);
		float dust = texture(grain,skew*0.83+0.17).r;
		float patches = smoothstep(0.226,0.389,dust+0.034*grit);
		float worn = path*clamp(0.09+0.67*patches+0.61*drag,0.0,1.0);
		float scuffed = smoothstep(0.164,0.293,scan.r+0.035*grit);
		float lip = smoothstep(-0.041,0.002,part.y);
		shade = mix(0.19,1.0,lip)*(0.55+0.45*smoothstep(0.009,0.071,seam));
		height = 0.00022*grit;
		if (id > 0.115 && id < 0.15) {
			// The two steel lips share a row of keyholes at 100 mm pitch.
			// Let the slot flare out for the sled pins, smoothing across
			// a pixel at low angles. Keep each lip bright over the seam.
			float pin = abs(fract(p.x*10.0)-0.5)*0.10;
			float rail = abs(fract((p.y-0.003)/2.64)-0.5)*2.64 - 0.62;
			float clearance = line(length(vec2(pin,rail)),0.022);
			float margin = line(abs(rail)-0.013,0.003);
			paint = mix(steel*age*(0.63+0.28*margin+0.14*grit),vec3(0.011),clearance);
			height -= 0.0016*clearance;
			shade = mix(0.18,1.0,lip);
			rough = 0.38+grit*0.17+clearance*0.33;
			metal = 0.77-0.63*clearance;
		} else if (id < 0.15) {
			float rim = 1.0-smoothstep(0.014,0.031,seam);
			float nick = smoothstep(0.238,0.31,scan.r+0.065*grit+rim*0.084);
			metal = id < 0.05 ? 0.43 : 0.8;
			rough = 0.53-0.15*worn+0.13*grit-0.19*nick;
			paint *= 0.63+0.33*patches+0.14*grit;
			paint = mix(paint,steel*age,0.53*nick+0.25*worn*scuffed);
			height -= 0.00041*nick;
			// Flush corner fasteners. Keep the worn slot aligned with its
			// own plate and fade its relief before reaching pixel size.
			vec2 bolt = joint-vec2(0.057,0.073);
			float radius = length(bolt);
			float socket = line(radius,0.022);
			float head = line(radius,0.015);
			float groove = head*line(bolt.x+(phase.x-0.42)*bolt.y,0.002);
			height += 0.0015*(head-socket)-0.0007*groove;
			paint = mix(paint,steel*age*0.58,head)*(1.0-0.79*(socket-head)-0.68*groove);
		} else if (id < 0.25) {
			metal = 0.0;
			rough = 0.82;
		} else if (id < 0.35) {
			EMISSION = mix(vec3(1.0,0.065,0.012),COLOR.rgb,smoothstep(0.03,0.54,pressure)) * (OUTPUT_IS_SRGB ? 2.5 : 7.8);
		} else if (id < 0.55) {
			// Staggered short ridges pressed into the mat. Fade to the
			// average at low angles before the pitch becomes sub-pixel.
			vec2 pitch = p*vec2(24.0,38.0);
			float px = max(fwidth(pitch.x),fwidth(pitch.y));
			float side = mod(floor(pitch.y),2.0);
			vec2 q = fract(pitch+vec2(0.5*side,0.0))-0.5;
			q.y += (side-0.5)*0.94*q.x;
			float d = length(vec2(max(abs(q.x)-(plant ? 0.184 : 0.065),0.0)*1.6,q.y));
			float rib = 1.0 - smoothstep(0.097,0.24,d);
			float relief = mix(rib,plant ? 0.19 : 0.10,smoothstep(0.18,0.76,px));
			vec3 mat = plant ? vec3(0.16,0.137,0.104) : vec3(0.091,0.144,0.169);
			float polish = worn*(0.63 + 0.36*scuffed);
			float transfer = smoothstep(0.271,0.379,dust+grit*0.016)*drag;
			paint = mix(paint*1.23,mat,0.019+0.32*polish+0.093*relief);
			paint *= clamp(0.80+0.28*grit+0.26*path,0.46,1.35);
			paint += vec3(0.072,0.061,0.044)*transfer*(0.31+path);
			// Replacement mats come in shorter runs than the steel skins.
			// A single strip often survives either side of a worn panel.
			vec2 pad = floor(sheet+0.5);
			float slot = mod(pad.x,6.0);
			bool wide = (slot==2.0 || slot==5.0) && mod(pad.y-slot,2.0)==0.0;
			float lane = wide ? step(pad.x,sheet.x) : floor((sheet.x-pad.x)*3.272+0.5);
			float lot = fract(dot(pad,vec2(0.373,0.746))+0.419*lane);
			paint *= mix(vec3(0.73,0.79,0.88),vec3(1.13,1.09,0.94),lot);
			height += relief*(0.0018-0.0008*worn);
			metal = 0.04;
			rough = 0.68 + 0.13*grit - 0.35*polish;
			// The route ends in two broad arrows at the pressure door.
			// Ink breaks up on polished ridges and at cassette joints.
			float dash = line(joint.y-0.35,0.259);
			float stripe = line(hatch-0.586,0.031)+line(hatch-0.647,0.008);
			float arrow = line(abs(aisle-0.817-0.64*hatch)-0.102,0.043);
			arrow *= (1.0-smoothstep(0.374,0.393,hatch))*step(1.3,-part.z);
			float guide = clamp(max(arrow,stripe*dash),0.0,1.0);
			float bare = smoothstep(0.138,0.273,rub.r+0.116*grit+0.072*relief);
			vec3 ink = plant ? vec3(0.49,0.219,0.058) : vec3(0.081,0.319,0.392);
			ink = mix(ink,vec3(0.56,0.52,0.42),arrow);
			paint = mix(paint,ink*age,guide*(0.062+0.502*(1.0-bare))*(0.84-0.28*polish));
			// Aisle number faces the approach to its pressure door.
			// Outside the doorway only the orange/blue route carries on.
			float dry = clamp(0.93-0.54*bare-0.31*polish-0.16*relief,0.13,0.91);
			// Lay replacement runners in short lengths between the equipment
			// aisle and the end racks. Bleached shoulders survive beside the
			// worn centre. Keep them fixed as the displayed deck rebases.
			float end_bay = abs(fract(bay.x+0.5)-0.5)*9.6;
			float apron = smoothstep(2.61,3.86,end_bay);
			float edge = 1.0-smoothstep(0.48,0.53,aisle);
			float service = apron*edge*(0.33+0.31*lot+0.16*grit);
			vec3 runner = mix(vec3(0.112,0.156,0.176),fleet.rgb,0.15);
			paint = mix(paint,runner*age,service*(1.0-0.52*polish));
			float border = line(aisle-0.51,0.023) + line(aisle-0.454,0.006);
			paint = mix(paint,vec3(0.48,0.43,0.31),border*apron*dry);
			// Paired scuffs left by the small wheels of a load trolley.
			// Trace a shallow turn through the cross aisle. The polished
			// bands break up at plate edges and where the wheels skid.
			float lane_y = (fract(bay.y+0.5)-0.5)*2.64;
			float track = abs(lane_y - 0.19*sin(p.x*0.84+p.y*0.17) - 0.038*warp.x) - 0.288;
			float drag_mark = line(track,0.048) * (0.32+0.58*drag);
			drag_mark *= smoothstep(0.15,0.46,phase.y+0.15*patches);
			paint *= 1.0 - 0.59*drag_mark;
			rough = max(0.22, rough - 0.17*drag_mark);
			if (slot == 2.0 && mod(pad.y,4.0)==0.0) {
				vec2 at = (sheet-pad)*vec2(1.6,1.32);
				float id_mark = hatch_id(at,(mod(floor(p.x/9.6),2.0)>0.5)!=bridge);
				paint = mix(paint,vec3(0.49,0.47,0.41)*age,dry*id_mark);
			}
			// Broken corners bound two pallet footprints on the
			// cross-aisle. The high-friction inserts wear independently.
			if ((slot == 1.0 || slot == 5.0) && mod(pad.y,2.0)==0.0) {
				vec2 corner = joint-vec2(0.194,0.226);
				float mark = line(min(corner.x,corner.y),0.026);
				mark *= 1.0-smoothstep(0.141,0.155,max(corner.x,corner.y));
				vec3 enamel = slot == 1.0 ? ink : vec3(0.37,0.375,0.347);
				paint = mix(paint,enamel*age,mark*dry);
			}
		} else {
			float stripe = step(0.5,fract((UV.x+UV.y*0.05)*11.0));
			paint = id < 0.7 ? paint*(0.09+0.91*stripe) : (plant ? vec3(0.46,0.21,0.05) : vec3(0.08,0.34,0.48));
			paint = mix(paint,steel*0.58,scuffed*0.54);
		}
		// Contact beneath the sled's gasket follows the seat as it moves.
		vec2 delta = abs(part.xz-sled.xy)-vec2(0.92,0.383);
		float gap = length(max(delta,vec2(0.0))) + min(max(delta.x,delta.y),0.0)-0.09;
		shade *= 1.0 - sled.z*(0.72*(1.0-smoothstep(-0.025,0.106,gap)) + 0.26*(1.0-smoothstep(-0.1,0.48,gap)));
		// A narrow footprint under each rack and a broader penumbra
		// beyond its lower lip. The hatch is set back from this line.
		float toe = part.z + mix(3.03,2.867,smoothstep(0.48,0.81,hatch));
		float shelter = 0.23 + 0.36*smoothstep(-0.02,0.13,toe) + 0.41*smoothstep(0.0,0.92,toe);
		shade *= shelter;
		if (plant) {
			vec2 foot = abs(part.xz-kit)-vec2(0.536,0.221);
			float r = length(max(foot,vec2(0.0)));
			shade *= 0.14+0.53*smoothstep(0.0,0.094,r)+0.33*smoothstep(0.02,0.38,r);
		}
		// Occlude the feet and the space between the service uprights,
		// then the two pallets on the rails beyond.
		if (abs(part.x) > 5.1) {
			vec2 base = abs(vec2(abs(part.x)-6.4,part.z+1.317))-vec2(0.366,0.739);
			float dist = length(max(base,vec2(0.0)));
			vec2 cart = abs(vec2(abs(part.x)-6.4,part.z-0.169))-vec2(0.366,part.x > 0.0 ? 0.573 : 0.686);
			dist = min(dist,length(max(cart,vec2(0.0))));
			shade *= 0.1+0.54*smoothstep(0.0,0.135,dist)+0.36*smoothstep(0.02,0.69,dist);
		}
		if (abs(part.x) > 8.8) {
			vec2 offset = abs(vec2(abs(part.x)-9.668,part.z+1.317))-vec2(0.308,0.674);
			shade *= 0.11+0.89*smoothstep(0.0,0.29,length(max(offset,vec2(0.0))));
		}
		AO_LIGHT_AFFECT = 0.64;
		// Reflect the overhead rows in the more polished deck plates.
		// The farther rows broaden into the existing sky reflection.
		vec3 ray = transpose(mat3(MODEL_MATRIX))*mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
		if (facet.y > 0.94 && ray.y > 0.16) {
			vec2 cover = part.xz + ray.xz*(2.734/ray.y);
			vec2 tile = mod(cover+vec2(0.8,1.32),vec2(1.6,2.64))-vec2(0.8,1.32);
			vec2 lip = max(abs(tile)-vec2(0.54,0.043),vec2(0.0));
			float blur = 0.15+rough*rough*1.81+0.11*abs(grit);
			float light = exp(-dot(lip,lip)/(blur*blur));
			float falloff = smoothstep(-2.65,-1.12,cover.y)*(1.0-smoothstep(5.28,6.3,cover.y));
			float shine = (0.025+0.26*metal+0.033*worn)/(0.42+blur);
			vec3 lamp = mix(vec3(1.0,0.078,0.021),vec3(0.43,0.72,1.0),smoothstep(0.03,0.54,pressure));
			EMISSION += lamp*light*shine*shade*falloff*smoothstep(0.16,0.49,ray.y)*(OUTPUT_IS_SRGB ? 0.36 : 1.0);
		}
		if (part.z < -0.48 && facet.y > 0.0) {
			// The two amber fixtures are recessed behind the kick plate.
			// Use the distance to the finite luminous strips, not an
			// infinitely long stripe. The shelf screens their near edge.
			float x = abs(fract((p.x-1.6)/9.6+0.5)-0.5)*9.6;
			vec2 lamp = vec2(max(0.0,abs(x-0.306)-0.199),part.z+3.01);
			float r2 = dot(lamp,lamp);
			float spread = smoothstep(0.07,0.34,lamp.y)*(1.0-smoothstep(1.25,2.42,lamp.y));
			float pool = 0.42*spread/(0.105+r2);
			vec2 sill = vec2(abs(hatch-0.755),max(0.0,abs(fract(p.y/1.32+0.5)-0.5)*1.32-0.16));
			float guide = (1.0-smoothstep(-1.15,-0.86,part.z))/(1.0+dot(sill,sill)*56.0);
			// A reflected highlight stretches away from each tube, moving
			// with the lens. Worn ridges break it up across the rubber.
			vec2 hit = part.xz + ray.xz * (0.29/max(0.01,ray.y));
			float sx = abs(fract((hit.x-1.6)/9.6+0.5)-0.5)*9.6;
			vec2 off = vec2(max(0.0,abs(sx-0.306)-0.199),hit.y+3.01);
			float gloss = 0.11*spread*max(0.0,1.0-rough)/(1.0+dot(off,off)*8.0);
			vec3 tint = mix(vec3(1.0,0.038,0.009),vec3(1.0,0.34,0.061),smoothstep(0.03,0.54,pressure));
			vec3 bounce = paint*(pool*3.2+guide*1.47) + vec3(gloss);
			EMISSION += tint*bounce*shade*facet.y*(OUTPUT_IS_SRGB ? 0.44 : 1.0);
		}
	} else if (id < 0.28) {
		metal = id > 0.05 && id < 0.15 ? 0.77 : 0.18;
		rough -= metal*0.25;
	} else if (id < 0.40) {
		// Springback pulls narrow splits out of the torn edge. The
		// original witness stripe and fasteners survive near the jamb.
		float u = UV.x;
		float v = UV.y;
		float fold = 0.5 + 0.5 * sin(61.0*u + 0.51*sin(u*167.0) + 6.1*v);
		float reach = 0.027 + 0.086*fold + 0.035*grit;
		float wear = 1.0 - smoothstep(0.0, 0.028, v-reach*0.33);
		float chips = smoothstep(0.26,0.56,scan.r) * (1.0 - smoothstep(0.0,0.20,v));
		float peeled = clamp(wear*0.92 + chips*0.84,0.0,1.0);
		float turn = fract(u*6.7 + sin(u*21.0)*0.15 + v*0.93 + grit*0.012)-0.5;
		float crack = line(turn,0.007 + 0.014*wear) * (1.0 - smoothstep(reach,reach+0.034,v));
		vec2 border = abs(part.xy) - vec2(1.027,1.287);
		float d = max(border.x, border.y);
		float s = border.x > border.y ? part.y : part.x;
		float stripe = line(d + 0.019,0.005) + line(d + 0.034,0.0015);
		float fastener = length(vec2(d-0.032,fract(s*6.25)*0.16-0.08));
		float rivet = line(fastener,0.008);
		float joint = line(d-0.064,0.003) + line(fastener-0.009,0.0014);
		paint = mix(paint, vec3(0.44,0.25,0.071), min(1.0,stripe)*(0.48 + 0.28*grit));
		paint = mix(paint,steel * age,max(peeled,0.77*rivet));
		shade = (1.0 - 0.88*crack)*(1.0 - 0.81*min(joint,1.0));
		metal = 0.27 + 0.54*max(rivet,peeled);
		rough -= 0.21*peeled;
		height += 0.0017*fold*(1.0-smoothstep(0.0,0.16,v));
		height += 0.00052*peeled - 0.00097*crack - 0.00061*joint + 0.0011*rivet;
	} else if (id < 0.51) {
		metal = 0.86;
		rough = 0.39 + 0.19*grit;
		height *= 2.3;
	} else if (id < 0.70) {
		// Crushed spacer web between two much denser facings.
		float ribs = id > 0.6 ? line(fract(p.x*59.0 + p.y*14.0 + grit*0.09)-0.5,0.067) : 0.0;
		paint = mix(paint,steel*0.37,ribs);
		shade = 0.34+0.41*ribs;
		specular = 0.18;
		height += ribs*0.0015;
		rough = 0.79;
	} else {
		float wrinkle = sin(dot(part,vec3(117.0,98.0,-141.0)));
		float foil = sin(dot(part,vec3(173.0,128.0,89.0)) + 1.35*wrinkle + grit*2.31);
		paint *= vec3(0.61,0.50,0.39) + 0.08*foil;
		shade = 0.67 + 0.16*wrinkle;
		height += foil*0.00024 + grit*0.00022;
		rough = 0.69 + 0.18*grit;
		metal = 0.62;
		specular = 0.26;
	}
	// Surface-gradient bump mapping keeps the grain in the same units
	// through the two bends, the sheared thickness and the return lip.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 a = cross(dy,NORMAL);
	vec3 b = cross(NORMAL,dx);
	float det = dot(dx,a);
	vec3 slope = (dFdx(height)*a + dFdy(height)*b) * sign(det)/max(abs(det),1e-9);
	NORMAL = normalize(NORMAL - slope * min(1.0,0.61/max(0.0001,length(slope))));
	ALBEDO = paint*shade;
	SPECULAR = specular;
	ROUGHNESS = clamp(rough,0.29,0.91);
	METALLIC = metal;
	AO = shade;
}
