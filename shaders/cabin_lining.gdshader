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
uniform float pressure = 1.0;
uniform vec2 deck_origin = vec2(0.0);
uniform vec3 sled = vec3(0.0);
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
		vec2 bay = vec2(p.x/9.6,p.y/2.64);
		float hatch = abs(fract(bay.x-0.33333+0.5)-0.5)*9.6;
		float aisle = abs(fract(bay.y+0.5)-0.5)*2.64;
		float across = min(hatch,abs(fract(bay.x+0.5)-0.5)*9.6);
		float path = 1.0 - smoothstep(0.13,0.68,min(aisle,across)+grit*0.12);
		vec3 lengthwise = texture(coating,p*vec2(0.44,2.47)).rgb;
		vec3 transverse = texture(coating,p.yx*vec2(0.44,2.47)).rgb;
		vec3 rub = mix(lengthwise,transverse,smoothstep(-0.14,0.14,aisle-across));
		float worn = path*smoothstep(0.19,0.34,rub.g+0.027*grit);
		float scuffed = smoothstep(0.176,0.324,scan.r+0.035*grit);
		float lip = smoothstep(-0.041,0.002,part.y);
		shade = mix(0.19,1.0,lip);
		height = 0.00022*grit;
		if (id < 0.15) {
			metal = id < 0.05 ? 0.43 : 0.8;
			rough = 0.52 - 0.19*worn + 0.12*grit;
			paint = mix(paint,steel*age, (0.06 + 0.38*worn)*scuffed);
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
			float polish = worn*(0.43 + 0.81*scuffed);
			paint = mix(paint*1.23,mat,0.019+0.28*polish+0.089*relief);
			paint *= clamp(0.87+0.27*grit+0.11*path,0.59,1.24);
			height += relief*(0.0018-0.0008*worn);
			metal = 0.04;
			rough = 0.65 + 0.13*grit - 0.22*polish;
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
		AO_LIGHT_AFFECT = 0.64;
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
			vec3 ray = transpose(mat3(MODEL_MATRIX))*mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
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
