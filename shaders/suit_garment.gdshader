shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 palette[30];
uniform vec4 cloth : source_color;
uniform vec4 trim : source_color;
uniform vec4 plate : source_color;
uniform vec4 facing : source_color;
uniform bool command;
uniform vec4 badge : source_color;
uniform float roster = 1.0;
uniform float fit = 0.0;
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
	// Sleeve ease and the angle of the overlapping plates vary with
	// the wearer. Leave the sockets and glove contact points in place.
	if (k == 0 || k == 15) {
		float size = fit*(1.0-smoothstep(0.10,0.24,-local.y));
		VERTEX.y += size*local.x*(k == 0 ? 0.07 : -0.07);
		VERTEX.z *= 1.0+size*0.035;
	}
	if (COLOR.a > 0.35) {
		// Gather cloth along the inside of a bent joint while drawing
		// the far side taut. Evaluate in rest space to keep the folded
		// fabric attached to the wearer through the full gait cycle.
		bool leg = COLOR.a > 0.45;
		float d = -local.y;
		float dist = abs(d-(leg ? 0.410 : 0.302));
		float zone = 1.0-smoothstep(0.08,0.212,dist);
		float tape = 1.0-smoothstep(0.014,0.038,abs(d-(leg ? 0.676 : 0.126)));
		vec3 radial = normalize(vec3(local.x,0.0,local.z));
		vec3 distal = palette[k+4].xyz;
		float squash = -dot(frame*radial,distal);
		float seed = roster*1.73 + float(k)*0.753;
		float wrinkle = 119.0*d + seed + 1.8*radial.x + 1.3*radial.z
			+ 1.7*sin(d*21.0+seed+2.2*radial.z);
		float bias = 67.0*d+2.5*radial.z+2.0*sin(d*24.0+radial.x*2.5+seed);
		float amplitude = zone*(0.0024+0.0028*squash)*(1.0-tape);
		float fold = sin(wrinkle)+0.69*cos(bias);
		VERTEX += radial*(amplitude*fold);
		NORMAL.y += amplitude*(119.0*cos(wrinkle)-46.0*sin(bias));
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
	vec2 surface = local.xy + vec2(0.41,-0.62)*local.z + vec2(0.13*fit,0.057*roster);
	float grain = texture(wear,surface*8.2).r - 0.5;
	float stain = texture(wear,surface*2.2).r - 0.5;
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
		ALBEDO += vec3(0.14,0.114,0.088)*stitch;
		vec3 tangent = normalize(cross(NORMAL,fibre));
		float ridge = seam(run-0.003,0.0012,px.x*0.5) * (1.0-binding) * visible;
		vec3 along = cross(tangent,NORMAL);
		NORMAL = normalize(NORMAL + 1.58*(tangent*twine.x + along*twine.y)
			+ 0.28*(tangent*ridge*sign(panel-0.051)+along*welt*sign(distance_to_tape)));
		RIM = 0.22 + 0.11*grain;
		RIM_TINT = 0.68;
		ROUGHNESS = 0.83 + 0.18*grain - 0.14*binding;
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
		bool cap = COLOR.a > 0.004 && COLOR.a < 0.015;
		float cut = cap ? 0.0 : seam(UV.y-0.74,0.009,fwidth(UV.y));
		vec3 pigment = cap ? facing.rgb : plate.rgb;
		ALBEDO = pigment*(0.99 + 0.53*grain + 0.39*stain)*(1.0-0.8*cut);
		ROUGHNESS = clamp(0.46 + 0.28*grain + 0.15*stain,0.24,0.75);
		METALLIC = 0.36;
		if (COLOR.a > 0.015) {
			// Shoulder plates carry a recessed color band and the stable
			// manifest slot. The lettering wraps onto the curved shell.
			vec2 label = vec2((0.25-UV.x)*26.0, (UV.y-0.315)*8.0);
			vec2 ext = abs(label);
			vec2 px = fwidth(label);
			float field = seam(max(ext.x*0.8,ext.y*1.55),1.0,max(px.x,px.y)*0.55);
			float signal = seam(UV.y-0.56,0.055,fwidth(UV.y)*0.55);
			float number = label.x < 0.0 ? floor(roster*0.1) : mod(roster,10.0);
			vec2 glyph = vec2((number+fract(label.x))*0.1,label.y+0.5);
			vec2 span = vec2(0.1,1.0);
			float ink = textureGrad(digits,glyph,dFdx(label)*span,dFdy(label)*span).r;
			ink *= step(ext.x,1.0)*step(ext.y,0.5);
			float chips = smoothstep(0.18,0.42,grain+stain*0.51);
			ALBEDO = mix(ALBEDO,badge.rgb*(0.68+grain),signal*(1.0-chips));
			if (UV2.x > 4.5) {
				ALBEDO = mix(ALBEDO,vec3(0.012,0.016,0.021),field*0.89);
				ALBEDO = mix(ALBEDO,vec3(0.56,0.55,0.48),ink*(1.0-0.75*chips));
				ROUGHNESS += 0.13*field;
				METALLIC *= 1.0-0.9*field;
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
