shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Part coordinates anchor the finish to the moving bay. On the rolled
// pressure skin UV measures length along and distance back from the tear.
uniform sampler2D coating : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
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
	if (id < 0.28) {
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
