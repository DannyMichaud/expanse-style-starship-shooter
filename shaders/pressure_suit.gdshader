shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D twill : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D textile : filter_linear_mipmap, repeat_enable;
uniform sampler2D tapes : filter_linear_mipmap, repeat_disable;
varying vec3 finish;
varying vec3 local_pos;
varying vec3 extent;

// Dimensions of the fabric insignia and its three bars in CrewRig.
// These parts share the hardware batch and the upper-arm transform.
bool sleeve_patch(vec3 half_size) {
	return all(lessThan(abs(half_size-vec3(0.009,0.044,0.051)),vec3(0.0004)));
}

bool sleeve_bar(vec3 half_size) {
	return abs(half_size.x-0.003)<0.0004 && abs(half_size.y-0.005)<0.0004
		&& half_size.z>0.019 && half_size.z<0.035;
}

void vertex() {
	float exponent = INSTANCE_CUSTOM.x;
	vec3 p = VERTEX;
	vec3 a = max(abs(p), vec3(0.00001));
	VERTEX = sign(p) * pow(a, vec3(exponent));
	NORMAL = normalize(sign(p) * pow(a, vec3(2.0 - exponent)));
	local_pos = VERTEX;
	extent = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	if (sleeve_patch(extent)) {
		VERTEX.z *= 1.0-0.19*smoothstep(0.06,1.0,-VERTEX.y);
		VERTEX.x *= 1.0-0.55*VERTEX.z*VERTEX.z;
		NORMAL.z += 1.1*NORMAL.x*VERTEX.x*VERTEX.z;
		NORMAL = normalize(NORMAL);
	} else if (sleeve_bar(extent)) {
		float corner = sqrt(0.016+VERTEX.z*VERTEX.z);
		VERTEX.y = 0.81*VERTEX.y + (0.33-corner)*0.24*extent.z/extent.y;
		VERTEX.x *= 1.0-0.54*VERTEX.z*VERTEX.z;
		NORMAL.z += 0.30*NORMAL.y*VERTEX.z*extent.z/(corner*extent.y);
		NORMAL = normalize(NORMAL);
	}
	// Give the shell a waist. The loose cloth gathers diagonally between
	// the belt and the ribs, but stays under tension at the harness.
	if (COLOR.a > 0.43 && COLOR.a < 0.49 && extent.x > 0.15) {
		float y = VERTEX.y;
		float fullness = (1.0-y*y)*(0.32+0.68*smoothstep(0.10,0.8,abs(VERTEX.x)));
		float fold = y*14.0+3.8*VERTEX.x+2.1*VERTEX.z+1.1*sin(6.1*y+2.0*VERTEX.x);
		float tuck = 1.8*fold - VERTEX.z*3.0;
		VERTEX.xz *= 1.0+fullness*(0.042*sin(fold)+0.016*sin(tuck));
		VERTEX.x *= 1.0-(extent.x>0.20 ? 0.16 : 0.08)*smoothstep(0.10,1.0,-y);
		NORMAL.y -= fullness*(0.34*cos(fold)+0.14*cos(tuck));
		NORMAL = normalize(NORMAL);
	}
	if (COLOR.a > 0.20 && COLOR.a < 0.33 && extent.x > 0.179 && extent.y < 0.155) {
		// Keep the control mount flat while curving the shell under the arms.
		float wrap = max(0.0,abs(VERTEX.x)-0.45);
		VERTEX.z -= 0.90*wrap*wrap;
		NORMAL.x += NORMAL.z*1.8*sign(VERTEX.x)*wrap;
		NORMAL = normalize(NORMAL);
		VERTEX.x *= 1.0-0.14*smoothstep(0.30,1.0,-VERTEX.y);
	}
	// The three neck seals sit inside a circular locking ring. A
	// superellipse in XZ would push their corners through the catches.
	if (min(extent.x,extent.z)>0.14 && max(extent.x,extent.z)<0.162 && extent.y<0.056) {
		float r = max(0.00001,length(p.xz));
		VERTEX.xz = 0.948*p.xz*pow(r,exponent-1.0);
		NORMAL.xz = p.xz*pow(r,1.0-exponent);
		NORMAL = normalize(NORMAL);
	}
	if (COLOR.a > 0.81 && COLOR.a < 0.93 && extent.y > 0.06) {
		// Pull the flat web tight at the buckle. The upper return rolls
		// over the shoulder, the front run bows over the chest plate.
		float x = VERTEX.x;
		float y = VERTEX.y;
		float fullness = 1.0-y*y;
		bool top = extent.z > 0.020;
		bool front = extent.z < 0.012;
		float pad = top ? 0.26 : (front ? 0.41 : 0.72);
		float bow = top ? 0.012 : (front ? 0.0025 : 0.0048);
		float lift = top ? 0.003 : (front ? 0.0011 : 0.001);
		float bend = (bow + 0.0011*sin(7.0*y + 1.1*x))*fullness;
		VERTEX.z = pad*VERTEX.z + (bend-lift*x*x)/extent.z;
		VERTEX.x *= 1.0-0.06*y*y;
		// Fold an extra course back through the keeper on the chest.
		if (front) {
			float keeper = 1.0-smoothstep(0.066,0.13,abs(y-0.42));
			VERTEX.z += keeper*0.36;
			VERTEX.x *= 1.0+0.065*keeper;
		}
		NORMAL.z /= pad;
		NORMAL.xy += NORMAL.z*vec2(2.0*lift*x,1.3*bow*y)/extent.z;
		NORMAL = normalize(NORMAL);
	}
	// Limb links run from proximal (-Y) to distal (+Y). Taper the
	// pressure garment toward the wrist or ankle and bunch the sleeve.
	if (COLOR.a > 0.52 && COLOR.a < 0.61) {
		float y = VERTEX.y;
		float fold = 19.0 * y + 3.7 * VERTEX.x + 4.7 * VERTEX.z + 2.9 * sin(y * 3.7 + VERTEX.x * 3.0);
		float gathered = COLOR.a > 0.57 ? smoothstep(0.06, 0.23, abs(y + 0.15)) : 1.0;
		float scale = 1.01 - 0.104 * y + gathered * (0.056 * sin(fold) + 0.027 * sin(2.2 * fold));
		VERTEX.xz *= scale;
		NORMAL.y += 0.072 - gathered * (0.31 * cos(fold) + 0.12 * cos(2.2 * fold));
		NORMAL = normalize(NORMAL);
	}
	finish = INSTANCE_CUSTOM.yzw;
}

float groove(float x, float width, float pixel) {
	return 1.0 - smoothstep(width, width + pixel, abs(x));
}

void fragment() {
	vec3 p = local_pos;
	vec3 d = fwidth(p);
	float pixel = max(0.001, max(d.x, max(d.y, d.z)));
	float weight = 1.0 - smoothstep(0.05, 0.22, pixel);
	vec2 uv = p.xy + p.z * vec2(0.62, -0.36);
	float grit = texture(textile, uv * 1.33).r - 0.5;
	float stain = texture(textile, uv * 0.27).r - 0.5;
	ALBEDO = COLOR.rgb;
	bool sleeve = COLOR.a > 0.57 && COLOR.a < 0.61;
	if (sleeve) {
		float edge = abs(p.y + 0.15);
		float stripe = 1.0 - smoothstep(0.078, 0.08 + d.y, edge);
		float stitched = groove(edge - 0.065, 0.004, d.y) * weight;
		ALBEDO = mix(ALBEDO, finish * (1.0 - 0.46 * stitched), stripe);
	}
	ROUGHNESS = sleeve ? 0.79 : finish.x;
	METALLIC = finish.y;
	EMISSION = sleeve ? vec3(0.0) : COLOR.rgb * finish.z;
	if (OUTPUT_IS_SRGB) {
		ALBEDO = pow(ALBEDO, vec3(1.0 / 2.2));
		EMISSION = pow(EMISSION, vec3(1.0 / 2.2));
	}
	if (sleeve_patch(extent) || sleeve_bar(extent)) {
		vec2 badge = p.zy*extent.zy;
		float px = max(0.0001,length(fwidth(badge)));
		vec2 yarn = texture(twill,badge*4.8).rg-0.5;
		float thread = cos((badge.x+0.37*badge.y)*TAU/0.0026)
			* (1.0-smoothstep(0.0006,0.0017,px));
		ALBEDO *= 0.85+1.28*yarn.x+0.23*thread+0.42*grit+0.36*stain;
		if (sleeve_patch(extent)) {
			float border = length(max(abs(badge)-vec2(0.035,0.028),vec2(0.0)))-0.009;
			float seam = groove(border,0.001,px*0.41);
			ALBEDO += vec3(0.079,0.073,0.064)*seam*min(1.0,0.0026/px)*(0.75+0.25*thread);
		}
		METALLIC = 0.0;
		ROUGHNESS = 0.83+0.11*grit;
	} else if (!sleeve && finish.x < 0.2) {
		// The visor reflects the deck radiance indoors and Earth outside.
		float rim = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 3.0);
		CLEARCOAT = 0.87;
		CLEARCOAT_ROUGHNESS = 0.08;
		ALBEDO *= 0.52 + 0.38 * stain;
		ROUGHNESS = clamp(finish.x + 0.13 * grit + 0.07 * stain, 0.055, 0.26);
		EMISSION += vec3(0.023, 0.095, 0.18) * rim;
	} else if (COLOR.a < 0.2) {
		float row = round((COLOR.a - 0.025) / 0.035);
		vec2 word = vec2(p.x, -p.y) * 0.5 + 0.5;
		float ink = texture(tapes, vec2(word.x, (word.y + row) * 0.125)).r;
		float border = groove(max(abs(p.x), abs(p.y)) - 0.92, 0.012, pixel);
		ALBEDO = mix(ALBEDO, vec3(0.69, 0.71, 0.68), max(ink, border * 0.29)) * (0.85 + grit * 0.42);
	} else if (COLOR.a < 0.38) {
		vec2 q = abs(p.xy);
		float edge = max(q.x, q.y);
		float seam = groove(edge - 0.76, 0.014, pixel);
		float lip = groove(edge - 0.81, 0.012, pixel);
		float stud = groove(length(q - vec2(0.59)), 0.027, pixel);
		if (extent.x > 0.16 && extent.y > 0.22) {
			// Recess the two halves of the life support pack at the gasket.
			float side = smoothstep(0.76,0.96,max(q.x,q.y));
			seam = mix(seam,groove(p.z-0.22,0.052,pixel),side);
			lip = mix(lip,groove(abs(p.z-0.22)-0.11,0.022,pixel),side);
			ALBEDO *= 1.0-0.48*side*smoothstep(0.12,0.41,p.z);
		}
		float worn = smoothstep(0.18, 0.46, grit + 0.4 * stain) * smoothstep(0.76, 0.98, edge);
		ALBEDO *= (0.88 + 0.35 * grit + 0.25 * stain) * (1.0 - weight * (seam * 0.74 - lip * 0.53));
		ALBEDO = mix(ALBEDO, vec3(0.26), (stud + worn * 0.52) * weight);
		METALLIC = 0.27 + 0.51 * (stud + worn) * weight;
		ROUGHNESS = 0.49 + 0.32 * grit + 0.17 * stain + weight * (0.23 * seam - 0.15 * lip);
	} else if (COLOR.a > 0.81 && COLOR.a < 0.93 && extent.y > 0.06) {
		// Load-rated webbing. Use physical dimensions so the edge seams
		// run at the same pitch on the braces and the shorter returns.
		vec2 at = p.xy * extent.xy;
		vec2 px = fwidth(at);
		float margin = extent.x-abs(at.x);
		float binding = 1.0 - smoothstep(0.002,0.004+px.x,margin);
		float groove_end = abs(margin-0.0045);
		float seam = groove(groove_end,0.00076,px.x*0.5) * min(1.0,0.0016/max(px.x,0.00001));
		float dashed = cos(at.y * TAU / 0.0054) * (1.0-smoothstep(0.001,0.003,px.y));
		float warp = cos(at.x * TAU / 0.0032) * (1.0-smoothstep(0.0006,0.0017,px.x));
		vec2 yarn = texture(twill,at*2.8).rg - 0.5;
		float weft = 0.75 + 0.64*grit + 0.46*stain + 0.11*warp + 0.84*yarn.x;
		// Repeated travel through the keeper polishes the raised warp
		// and leaves a faint, uneven band of darker fibres at the ends.
		float contact = smoothstep(0.49,0.94,abs(p.y));
		float polish = smoothstep(0.13,0.42,0.67*grit+stain+0.17*contact);
		weft *= 1.0-0.26*contact;
		float fray = smoothstep(0.05,0.37,grit+0.74*stain)*binding;
		// Dark selvedges and a box-X reinforcement where the tails
		// double back on the load-bearing side of the buckle.
		vec2 box = vec2(abs(at.x),abs(at.y+extent.y-0.055));
		float diagonal = groove(box.x-box.y*0.68,0.00065,px.x*0.6);
		float join = groove(box.y-0.021,0.0007,px.y*0.6);
		float tack = max(join,diagonal)*step(box.y,0.022)*step(box.x,extent.x-0.004);
		if (extent.z > 0.012) {
			tack = 0.0;
		}
		tack *= 1.0-smoothstep(0.0012,0.003,max(px.x,px.y));
		float loop = extent.z < 0.012 ? groove(p.y-0.42,0.077,d.y*0.5) : 0.0;
		float tuck = groove(abs(p.y-0.42)-0.053,0.006,d.y*0.5)*loop;
		float tape = groove(at.x,0.0032,px.x*0.5)*(1.0-loop);
		vec3 fabric = mix(ALBEDO,vec3(0.035,0.038,0.042),max(binding,loop)*0.95);
		// The lower restraint is doubled with dark backing tape. Expose
		// the centre warp of the coloured web between the turned edges.
		if (extent.z > 0.012 && extent.z < 0.020) {
			float inset = smoothstep(0.004,0.008+px.x,margin);
			fabric = mix(vec3(0.021,0.023,0.027),fabric,inset*0.68);
		}
		fabric = mix(fabric,vec3(0.30,0.225,0.159),0.43*polish+0.21*fray);
		ALBEDO = fabric*weft*(0.68+0.16*tape)*(1.0-0.42*seam);
		ALBEDO += vec3(0.24,0.18,0.13)*(max(seam,tack)*(1.0-loop)+tuck)*(0.74+0.26*dashed);
		vec3 tangent = dFdx(VERTEX)*dFdy(at.y)-dFdy(VERTEX)*dFdx(at.y);
		tangent *= inversesqrt(max(1e-20,dot(tangent,tangent)));
		NORMAL = normalize(NORMAL + tangent*(1.32*yarn.x+0.17*warp) + cross(NORMAL,tangent)*yarn.y);
		ROUGHNESS = 0.83 + 0.13*grit + 0.09*binding - 0.19*polish;
		SPECULAR = 0.23;
		RIM = 0.17;
		RIM_TINT = 0.84;
		METALLIC = 0.0;
	} else if (COLOR.a < 0.63 || (COLOR.a > 0.81 && COLOR.a < 0.93)) {
		float seam = groove(abs(p.x) - 0.65, 0.016, pixel);
		float thread = sin(43.0 * p.y) * 0.5 + 0.5;
		vec2 twine = texture(twill, (p.xy + p.z * vec2(-0.42,0.31)) * vec2(0.47,0.77)).rg - 0.5;
		float cloth = dot(twine, vec2(2.8, 1.3));
		vec3 across = normalize(cross(NORMAL, abs(NORMAL.y) < 0.96 ? vec3(0,1,0) : vec3(0,0,1)));
		NORMAL = normalize(NORMAL + (across * twine.x + cross(across,NORMAL) * twine.y) * 1.42);
		float fold = cos(19.0 * p.y + 3.7 * p.x + 4.7 * p.z + 2.9 * sin(p.y * 3.7 + p.x * 3.0));
		ALBEDO *= 0.91 + weight * seam * (thread * 1.8 - 0.55) + 0.47 * grit + 0.24 * stain
			+ 0.3 * cloth * (1.0 - smoothstep(0.008, 0.038, pixel));
		if (COLOR.a > 0.52 && COLOR.a < 0.61) {
			ALBEDO *= 0.92 + 0.24 * fold;
		} else if (extent.x > 0.15) {
			float gather = sin(p.y*14.0+3.8*p.x+2.1*p.z+1.1*sin(6.1*p.y+2.0*p.x));
			float junction = abs(p.z+0.18*p.y+0.08*gather)-0.42;
			float binding = groove(junction,0.047,pixel);
			float stitch = groove(abs(junction)-0.028,0.006,pixel*0.5);
			ALBEDO *= 0.90+0.18*gather-weight*0.45*binding;
			ALBEDO += vec3(0.075,0.070,0.062)*stitch*weight*(0.68+0.32*thread);
		}
		ROUGHNESS = 0.79 + grit * 0.21;
		METALLIC = 0.0;
	} else if (COLOR.a > 0.98 && finish.z > 0.0 && extent.x < 0.009) {
		// The work light is edge-sealed. Recess three short diffusers
		// under a clear cover, divided by the unlit aluminium ribs.
		vec2 q = p.zy;
		vec2 width = fwidth(q);
		float opening = groove(q.x,0.70,width.x*0.5) * groove(q.y,0.65,width.y*0.5);
		float rib = groove(abs(q.y)-0.219,0.045,width.y*0.5);
		float lens = opening * (1.0 - 0.97*min(1.0,0.12/max(0.001,width.y))*rib);
		float roll = groove(max(abs(q.x)-0.80,abs(q.y)-0.74),0.025,pixel);
		ALBEDO = mix(vec3(0.014)+roll*0.035, COLOR.rgb*0.37,lens);
		EMISSION *= lens*0.68;
		ROUGHNESS = 0.29;
		METALLIC = 0.52*(1.0-lens);
	} else if (COLOR.a > 0.90 && COLOR.a < 0.97) {
		// Backlit crash-couch panel, on the pilot-facing side of the bar.
		vec2 q = vec2(-p.x * 2.71, p.y);
		float rings = groove(length(q) - 0.67, 0.014, pixel) + groove(length(q) - 0.37, 0.01, pixel);
		float ticks = groove(min(abs(q.x), abs(q.y)), 0.007, pixel) * step(length(q), 0.84);
		float line = groove(fract(q.y * 4.5) - 0.5, 0.055, pixel);
		float data = line * step(1.12, abs(q.x)) * step(abs(q.x), 2.23 + 0.2 * sin(floor(q.y * 4.5)));
		ALBEDO = vec3(0.014, 0.025, 0.037);
		EMISSION *= 0.09 + weight * (rings + ticks + 0.64 * data);
	} else if (COLOR.a < 0.81) {
		float rib = cos(p.y * 29.0) * weight;
		ALBEDO *= 1.0 + rib * 0.32 + 0.17 * grit;
		ROUGHNESS = 0.68 - rib * 0.12;
		METALLIC = 0.0;
	}
}
