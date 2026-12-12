shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

// Local origin of the MultiMesh is the vent. Each instance transform
// holds its upstream starting position in that frame.
uniform float travel;
uniform float density;
uniform float aperture;
uniform vec3 mouth;
uniform float clearance = -1.0;
uniform float speed = 0.0;
varying vec4 spray;
varying float shade;

float hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031,0.1030,0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y)*v.z);
}

float noise2d(vec2 p) {
	vec2 f = fract(p);
	vec2 c = floor(p);
	f = f*f*(3.0-2.0*f);
	return mix(mix(hash(c),hash(c+vec2(1,0)),f.x),
	           mix(hash(c+vec2(0,1)),hash(c+vec2(1)),f.x),f.y);
}

void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	vec3 origin = (VIEW_MATRIX * vec4(mouth,1.0)).xyz;
	float t = fract(seed.x + travel*(1.18 + 1.28*seed.y));
	vec3 source = MODELVIEW_MATRIX[3].xyz;
	vec3 axis_z = MODELVIEW_MATRIX[2].xyz;
	vec3 delta = origin - source;
	vec3 target = origin - aperture*(delta - axis_z*dot(axis_z,delta)) + axis_z*0.65;
	vec3 dir = normalize(target - source);
	float u = t * (0.24 + 0.76*t);
	vec3 p = mix(source,target,u);
	// A finite spray in vacuum. No recirculation or noise forces once
	// a flake leaves the lip. Frost and bits of ice outlive the vapour.
	float elapsed = clearance + 0.18 - 0.47*seed.x;
	float gain = 1.0;
	float expansion = 1.0;
	float blur = 0.0;
	if (clearance >= 0.0) {
		vec3 radial = -(delta-axis_z*dot(axis_z,delta));
		vec3 lateral = radial*(0.44 + 0.88*seed.z);
		float velocity = speed*(0.67 + 0.86*seed.y);
		p = origin + 0.23*radial + (lateral + velocity*axis_z)*elapsed;
		vec3 drift = lateral + (velocity-speed)*axis_z;
		blur = min(0.019, 0.005*length(drift));
		dir = normalize(drift);
		t = max(0.0, elapsed);
		gain = smoothstep(0.0,0.075,elapsed);
		if (seed.w > 0.5) {
			gain *= 1.0-smoothstep(0.8+0.58*seed.z,2.0,elapsed);
			expansion = 1.34;
		} else {
			gain *= (1.0-smoothstep(0.22,0.97,elapsed))/(1.0 + 9.4*t);
			expansion = 0.54 + t*1.41;
		}
	}
	vec2 projected = dir.xy - p.xy * dir.z / min(-0.025,p.z);
	float stretch = min(1.0,length(projected));
	vec2 axis = normalize(projected + vec2(0.0001));
	float size = mix(mix(0.17,0.45,seed.z), mix(0.0012,0.005,seed.z),seed.w);
	size *= expansion;
	vec2 radius = vec2(size*(1.0+stretch*(1.15+seed.w*7.0)),size);
	if (clearance >= 0.0 && seed.w > 0.5) {
		radius.x = size + blur*stretch;
	}
	VERTEX = p + vec3(mat2(axis,vec2(-axis.y,axis.x))*(VERTEX.xy*radius),0.0);
	spray = vec4(seed.y,t,seed.z,seed.w);
	shade = density * smoothstep(0.0,0.14,t) * (1.0-smoothstep(0.77,1.0,t)) * smoothstep(0.2,0.57,-p.z);
	if (clearance >= 0.0) {
		shade = gain*smoothstep(0.33,0.91,-p.z);
		// Empty or spent puffs can cover most of the camera at handoff.
		if (shade < 0.001) {
			VERTEX = vec3(0.0,0.0,-1.0);
		}
	}
}

void fragment() {
	vec2 uv = UV*2.0-1.0;
	float mask = max(0.0,1.0-dot(uv,uv));
	float alpha;
	if (spray.w > 0.5) {
		alpha = sqrt(mask)*0.91;
		float light = 0.69+1.8*spray.z;
		if (clearance >= 0.0) {
			float flash = max(0.0,sin(spray.x*52.0 + spray.y*(8.0+16.0*spray.z)));
			light = 0.21 + spray.x*0.75 + 3.8*pow(flash,10.0);
		}
		ALBEDO = vec3(0.84,0.92,1.0)*light;
	} else {
		vec2 q = uv*vec2(1.65,2.83) + vec2(spray.x*44.0 - spray.y*2.0,spray.z*28.0);
		float f = noise2d(q)*0.53 + noise2d(q*2.18)*0.3 + noise2d(q*5.8)*0.17;
		alpha = mask*mask*smoothstep(0.22,0.84,f)*0.32;
		ALBEDO = mix(vec3(0.28,0.42,0.56),vec3(0.81,0.9,0.99),f);
	}
	ALPHA = min(1.0,alpha*shade);
}
