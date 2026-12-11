shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 palette[30];
uniform vec4 cloth : source_color;
uniform vec4 trim : source_color;
uniform vec4 plate : source_color;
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
	vec2 surface = local.xy + vec2(0.41,-0.62)*local.z;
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
		float stitch = seam(run-0.0048,0.00064,px.x)*step(0.27,fract(uv.y*173.0))*visible;
		float binding = 0.0;
		bool sleeve = COLOR.a < 0.45;
		float edge = abs(uv.y-(sleeve ? 0.126 : 0.676));
		float tape_width = sleeve ? 0.0125 : 0.007;
		binding = seam(edge,tape_width,px.y);
		stitch = mix(stitch,seam(edge-tape_width+0.003,0.00065,px.y)*visible,binding);
		ALBEDO = mix(cloth.rgb,trim.rgb,binding)*(1.0 + 0.54*grain + 0.4*stain + 0.45*twine.x);
		ALBEDO = ALBEDO*(1.0-0.58*piping*(1.0-binding)) + vec3(0.038)*stitch;
		vec3 tangent = normalize(cross(NORMAL,fibre));
		NORMAL = normalize(NORMAL + (tangent*twine.x + cross(tangent,NORMAL)*twine.y)*1.58);
		ROUGHNESS = 0.83 + 0.18*grain - 0.14*binding;
		METALLIC = 0.0;
	} else if (COLOR.a < 0.05) {
		float cut = seam(UV.y-0.74,0.009,fwidth(UV.y));
		ALBEDO = plate.rgb*(0.99 + 0.53*grain + 0.39*stain)*(1.0-0.8*cut);
		ROUGHNESS = clamp(0.46 + 0.28*grain + 0.15*stain,0.24,0.75);
		METALLIC = 0.36;
	} else if (COLOR.a < 0.15) {
		ROUGHNESS = 0.36 + grain*0.28;
		METALLIC = 0.74;
	} else {
		ROUGHNESS = 0.76 + grain*0.17;
		METALLIC = 0.0;
	}
}
