shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D coating : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scuff : filter_linear_mipmap, repeat_enable;
uniform vec4 trim : source_color = vec4(0.87, 0.32, 0.12, 1.0);
uniform float pressure = 1.0;
uniform vec4 attitude = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 motion = vec4(0.0);
uniform vec2 reserves = vec2(1.0);
// Deck-local position and presence of the active seat.
uniform vec3 sled = vec3(0.0);
uniform vec2 bay_seed = vec2(0.0);
uniform bool cabin = false;
uniform bool bridge = false;
uniform bool plant = false;
uniform float aisle = 0.0;
uniform float deck_row = 0.0;
uniform float detail_scale = 1.0;
uniform vec4 shell_frame = vec4(0.0);
uniform vec4 enamel : source_color;
uniform vec4 helmet_stripe : source_color;
uniform vec4 flash_filter : source_color;
uniform bool reading = false;
uniform mat4 helmet_to_tester;
uniform vec3 roller = vec3(0.0);
uniform vec2 bonded_to = vec2(0.21);
uniform float cuff_travel = -1.0;
// World deck Z and remaining travel through a retractable fixture socket.
uniform vec2 fixture_socket = vec2(0.0);
uniform vec2 socket_size = vec2(0.0);
uniform float socket_depth = 0.0;
varying float inside_socket;
varying vec3 part;
varying vec3 face;
#include "res://shaders/helmet_interior.gdshaderinc"

void vertex() {
	part = VERTEX;
	inside_socket = -1.0;
	if (fixture_socket.y > 0.0) {
		// Preserve the rigid tool shape at the lip of the well. Interpolate
		// signed height so triangles crossing the sill are cut at the deck.
		vec3 down = transpose(mat3(MODEL_MATRIX))*vec3(0.0,0.0,1.0);
		float height = fixture_socket.x-MODEL_MATRIX[3].z-dot(VERTEX,down);
		VERTEX += down*fixture_socket.y;
		inside_socket = fixture_socket.y-height;
	}
	face = NORMAL;
	// The sleeve wrap is concertina-folded inside the rigid wrist seal.
	// Feed the cloth toward the elbow, keeping the wrist end anchored.
	if (cuff_travel >= 0.0 && cuff_travel < 1.0) {
		float rise = smoothstep(0.0,0.22,cuff_travel);
		float radius = mix(0.73,1.0,rise);
		VERTEX.xz *= radius;
		VERTEX.y = mix(-0.084 + VERTEX.y*0.06,VERTEX.y,cuff_travel);
		// The buckle rises out of the recess as the web is let out.
		if (COLOR.a < 0.153 || COLOR.a > 0.19) {
			VERTEX.z -= (1.0-rise)*0.052;
		}
	}
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = pow(COLOR.rgb, vec3(2.2));
	}
}

float line(float d, float width) {
	return 1.0 - smoothstep(width, width + max(0.0001, fwidth(d)), abs(d));
}

vec3 instrument(vec2 uv, float id) {
	vec2 q = uv * vec2(1.6, 1.0);
	vec2 dial = q - vec2(0.54, 0.51);
	float r = length(dial);
	float reticle = line(r - 0.3, 0.004) + line(r - 0.22, 0.001) + line(r - 0.19, 0.001);
	reticle += line(min(abs(dial.x), abs(dial.y)), 0.001) * step(r, 0.36);
	float arc = atan(dial.y, dial.x);
	reticle += step(0.54, cos(arc * 40.0)) * line(r - 0.27, 0.016);
	float scan = step(0.1, cos(3.0 * arc + id + TIME * 0.45)) * line(r - 0.24, 0.01);
	float grid = line(fract(q.x * 12.0) - 0.5, 0.004) + line(fract(q.y * 12.0) - 0.5, 0.004);
	float row = floor(q.y * 16.0);
	float length_bar = 1.21 + 0.25 * sin(row * 82.0 + id + TIME * 0.18);
	float bars = step(0.99, q.x) * step(q.x, length_bar) * line(fract(q.y * 16.0) - 0.5, 0.13);
	if (cabin) {
		// Differentiate before wrapping, so one row doesn't bleed
		// across the channel boundary into the next one.
		float pixel = max(0.001,0.48*fwidth(q.y*16.0));
		float band = abs(fract(q.y * 16.0) - 0.5);
		bars = step(0.99,q.x)*step(q.x,length_bar)*step(0.12,q.y)*step(q.y,0.88);
		bars *= 1.0-smoothstep(0.13-pixel,0.13+pixel,band);
	}
	float rule = line(abs(q.y - 0.5) - 0.427, 0.005);
	vec3 blue = vec3(0.21, 0.69, 1.0);
	vec3 amber = vec3(1.0, 0.38, 0.048);
	return blue * (0.042 + grid * 0.055 + reticle + bars * 0.9) + amber * (rule + scan * 1.9);
}

// The engineering rack repeats the local compartment pressure. Both
// the needle and the segmented bar read the same input as the HUD.
vec3 pressure_gauge(vec2 uv) {
	vec2 p = vec2(uv.x * 2.2, uv.y) - vec2(0.58, 0.56);
	float air = clamp(pressure, 0.0, 1.0);
	float r = length(p);
	float a = atan(p.x, -p.y);
	float arc = step(abs(a), 2.18);
	float ticks = step(0.48, cos(a * 14.4)) * line(r - 0.342, 0.044);
	float ring = arc * (ticks + line(r - 0.406, 0.01));
	float needle = line(a - mix(-2.18, 2.18, air), 0.045) * step(r, 0.29) + step(r, 0.058);
	float bar = step(0.525, p.x) * step(p.x, 1.425);
	float cells = (1.0 - smoothstep(0.24, 0.40, abs(fract((p.x - 0.525) / 0.09) - 0.5))) * line(p.y, 0.128);
	float scale = line(abs(p.y) - 0.225, 0.012);
	vec3 lamp = mix(vec3(1.0, 0.16, 0.04), vec3(0.17, 0.87, 0.68), smoothstep(0.36, 0.65, air));
	return vec3(0.28, 0.66, 0.89) * (0.034 + ring + bar * scale)
		+ lamp * (needle + cells * bar * (0.11 + step(p.x, 0.525 + air * 0.9)));
}

// Filter marks using the unwrapped coordinate. Differentiating the
// wrapped grid itself leaves bright broken lines whenever it rolls.
float ruling(float phase, float width) {
	float pixel = max(0.0001, fwidth(phase));
	float half_line = max(width, 0.41 * pixel);
	float d = abs(fract(phase + 0.5) - 0.5);
	float ink = 1.0 - smoothstep(half_line - 0.5*pixel, half_line + 0.5*pixel, d);
	return mix(ink, 2.0 * width, smoothstep(0.23,0.73,pixel));
}

// Signed velocity in metres per second. The sign gets its own cell.
float velocity_digits(vec2 p, float velocity) {
	const int SEGMENTS[10] = {63,6,91,79,102,109,125,7,127,111};
	float pixel = max(0.001, length(fwidth(p)) * 0.4);
	float value = min(99999.0, floor(abs(velocity) + 0.5));
	float place = floor(p.x);
	float divisor = round(pow(10.0, clamp(4.0 - place, 0.0, 4.0)));
	int code = SEGMENTS[int(mod(floor(value / divisor), 10.0))];
	if (place < 0.0) {
		code = velocity < 0.0 && value > 0.0 ? 64 : 0;
	}
	vec2 q = vec2(fract(p.x)-0.5, p.y);
	float y = clamp(round(q.y / 0.56), -1.0, 1.0);
	int h = y == 0.0 ? 64 : (y < 0.0 ? 1 : 8);
	int v = q.y < 0.0 ? (q.x < 0.0 ? 32 : 2) : (q.x < 0.0 ? 16 : 4);
	float hor = max(abs(q.y - 0.56*y), abs(q.x)-0.22);
	float vert = max(abs(abs(q.x)-0.29), abs(abs(q.y)-0.28)-0.21);
	float d = min((code & h) != 0 ? hor : 1.0, (code & v) != 0 ? vert : 1.0);
	float lit = 1.0 - smoothstep(0.076-pixel,0.076+pixel,d);
	return lit * step(-1.0,place) * step(place,4.0) * (1.0 - smoothstep(0.32,0.7,pixel));
}

// Local horizon inside a fixed bank scale. The amber triangle follows
// orbital up until its projection disappears at either pole.
vec3 horizon(vec2 uv) {
	vec2 q = (uv - 0.5) * vec2(1.67, -1.0);
	vec2 up = attitude.xy / max(0.0001, length(attitude.xy));
	float altitude = dot(q, up) - asin(clamp(attitude.z, -1.0, 1.0)) * 0.57;
	float across = abs(dot(q, vec2(up.y, -up.x)));
	float radius = length(q);
	float card = 1.0 - smoothstep(0.379, 0.385, radius);
	vec3 field = mix(vec3(0.103, 0.040, 0.019), vec3(0.009, 0.076, 0.161), step(0.0, altitude));
	field *= 1.24 - 0.49 * smoothstep(0.0, 0.45, abs(altitude)) - radius * 0.59;
	field = mix(vec3(0.005,0.024,0.043),field,card);
	float angle = atan(q.x,q.y) / TAU;
	float bank = ruling(angle*36.0,0.036)*line(radius-0.401,0.009);
	bank += ruling(angle*12.0,0.019)*line(radius-0.413,0.019);
	bank *= step(0.0,q.y);
	float ticks = ruling(altitude * 10.0, 0.016) * (1.0 - step(0.17, across));
	ticks += ruling(altitude * 20.0, 0.018) * (1.0 - step(0.073, across));
	float marker = line(q.y, 0.007) * step(0.06, abs(q.x)) * (1.0 - step(0.26, abs(q.x)));
	marker += line(length(q) - 0.025, 0.005);
	float pointer = dot(q,up)-0.35;
	marker += step(0.0,pointer)*step(pointer,0.042)*step(across,0.68*pointer)*smoothstep(0.01,0.12,length(attitude.xy));
	// Six 2g intervals at right, fixed ten-degree pitch scale at left.
	float h = q.y + 0.3;
	float scale = ruling(h * 10.0,0.019)*line(abs(q.x)-0.583,0.033);
	scale += 0.46*ruling(h * 50.0,0.047)*line(abs(q.x)-0.60,0.012);
	scale *= step(abs(q.y),0.307);
	float load = line(q.x-0.65,0.019)*step(abs(q.y),0.3)*step(h,0.6*clamp(attitude.w/12.0,0.0,1.0));
	float pitch = asin(clamp(attitude.z,-1.0,1.0))*0.57;
	marker += line(q.y-clamp(pitch,-0.3,0.3),0.006)*line(q.x+0.621,0.04);
	float marks = (line(altitude,0.003)+ticks)*card + 0.71*(line(radius-0.382,0.002)+bank+scale);
	return field + vec3(0.53,0.83,1.0)*marks + vec3(1.5,0.53,0.093)*(marker+load);
}

// The three signed velocity components share a scale. The bottom pair
// of strips shows angular speed and acceleration regardless of speed.
vec3 motion_bars(vec2 uv) {
	vec2 q = (uv - 0.5) * vec2(1.67, 1.0);
	float grid = ruling(q.x*12.0,0.012) + ruling(q.y*8.0 - 0.5,0.012);
	vec3 bars = motion.xyz / max(150.0, length(motion.xyz));
	float axis = q.x + 0.19;
	float tracks = 0.0;
	float signal = 0.0;
	for (int i = 0; i < 3; i++) {
		float y = q.y + 0.293 - float(i) * 0.163;
		float value = 0.49 * bars[i];
		tracks += line(y, 0.049) * (1.0 - step(0.51, abs(axis)));
		signal += line(y, 0.03) * step(min(0.0,value),axis) * step(axis,max(0.0,value));
		signal += line(y, 0.054) * line(axis - value, 0.007);
	}
	float row = clamp(floor((q.y + 0.3745) / 0.163), 0.0, 2.0);
	float digit = velocity_digits(vec2(q.x - 0.431,q.y + 0.293 - row*0.163) / 0.057, motion[int(row)]);
	float turn = line(q.y - 0.218, 0.017) * step(q.x, -0.62 + 1.24 * clamp(motion.w, 0.0, 1.0));
	float thrust = line(q.y - 0.302, 0.017) * step(q.x, -0.62 + 1.24 * clamp(attitude.w / 12.0, 0.0, 1.0));
	float ruler = step(abs(axis),0.51) * line(q.y-0.125,0.019) * ruling(axis*20.0,0.056);
	ruler += line(axis,0.002)*line(q.y+0.137,0.242);
	float divisions = 1.0 - 0.58*ruling((q.x+0.62)*25.0,0.034);
	float strip = line(abs(q.y-0.26)-0.042,0.017)*step(abs(q.x),0.62);
	return vec3(0.19,0.68,1.0) * (0.024 + 0.054 * grid + 0.084 * tracks + signal + 0.38*ruler + 0.16*strip*divisions)
		+ vec3(0.68,0.91,1.0) * digit
		+ vec3(1.0,0.41,0.07) * (turn + thrust) * step(-0.62, q.x)*divisions;
}

// The upper bar is oxygen, the lower bar is suit integrity. Their
// segmentation stays legible in a portrait even with a shallow focus.
vec3 suit_display(vec2 uv) {
	vec2 q = uv * vec2(1.76, 1.0);
	float y = q.y < 0.5 ? 0.3 : 0.7;
	float level = q.y < 0.5 ? reserves.x : reserves.y;
	float x = q.x - 0.48;
	float tick = floor(x * 10.0);
	float mask = step(0.0, tick) * step(tick, 11.0) * (1.0 - smoothstep(0.09, 0.13, abs(q.y-y)));
	float bar = mask * (1.0 - smoothstep(0.31, 0.46, abs(fract(x * 10.0) - 0.5)));
	float r = length(q - vec2(0.25,y));
	float ring = line(r - 0.124, 0.014) + 0.5 * line(r - 0.06, 0.016);
	vec3 ink = q.y < 0.5 ? vec3(0.23, 0.67, 0.88) : vec3(0.28, 0.79, 0.57);
	if (level < 0.35) {
		ink = vec3(1.0, 0.18, 0.035);
	}
	return ink * (0.026 + ring + bar * (0.09 + step(tick + 0.5, level * 12.0)));
}

// A visor and its shell have no dominant plane. Blend the three projections
// across the dome so rub marks stay continuous as it curves into the sides.
vec4 shell_sample(vec2 coords) {
	vec2 uv = mat2(shell_frame.xy, vec2(-shell_frame.y, shell_frame.x)) * coords + shell_frame.zw;
	return vec4(texture(coating, uv).rgb, texture(scuff, uv).r);
}

// Every second equipment bank runs on the dimmer circuit. Match
// the work spots in crew_deck, including across changes of origin.
float bench_level() {
	return 1.0 - 0.5 * mod(floor((part.x + aisle + 2.4) / 9.6),2.0);
}

void fragment() {
	if (inside_socket > 0.0) {
		discard;
	}
	vec3 n = abs(face);
	vec2 uv = (n.z > max(n.x,n.y) ? part.xy : vec2(n.y > n.x ? part.x : part.y, part.z)) * detail_scale;
	bool helmet = dot(shell_frame.xy, shell_frame.xy) > 0.5;
	vec4 surface;
	if (helmet) {
		vec3 w = n * n;
		w *= w;
		w /= max(w.x + w.y + w.z, 0.001);
		vec3 p = part * (0.72 * detail_scale);
		surface = shell_sample(p.yz) * w.x + shell_sample(p.zx + 0.37) * w.y
		        + shell_sample(p.xy + 0.69) * w.z;
	} else if (cabin) {
		// Cross the grain with a second, coarser pass. No two adjacent
		// cabinets get the same scratches or the same patches of oil.
		uv += bay_seed;
		// Only front and top projections carry the aisle coordinate.
		if (n.z > max(n.x,n.y) || n.y > n.x) {
			uv.x += aisle;
		}
		if (n.y > 0.75 && part.y < 0.005) {
			uv.y += deck_row;
		}
		vec2 wide = mat2(vec2(0.21, -0.13), vec2(0.13, 0.21)) * uv + 0.047 * part.zy;
		surface = vec4(texture(coating, uv * 0.79).rgb, texture(scuff, uv * 0.79).r);
		surface += (vec4(texture(coating, wide).rgb, texture(scuff, wide).r)
			- vec4(0.161, 0.244, 0.30, 0.284)) * 0.78;
	} else {
		surface = vec4(texture(coating, uv * 0.72).rgb, texture(scuff, uv * 0.72).r);
	}
	vec3 grain = surface.rgb;
	float smudge = surface.a - 0.284;
	vec2 q = abs(UV - 0.5);
	float border = max(q.x, q.y);
	float edge = smoothstep(0.44, 0.5, border);
	float wear = smoothstep(0.23, 0.5, grain.r + 0.08 * edge);
	float id = COLOR.a;
	ALBEDO = (id > 0.85 ? trim.rgb : COLOR.rgb) * clamp(1.0 + 4.4 * (grain.g - 0.244), 0.46, 1.65);
	ROUGHNESS = clamp(0.41 + 1.44 * smudge, 0.2, 0.74);
	METALLIC = 0.27;
	if (id > 0.93) {
		ALBEDO = vec3(0.009, 0.015, 0.022);
		EMISSION = suit_display(UV) * step(0.99, face.z);
		ROUGHNESS = 0.16;
	} else if (id < 0.05 || id > 0.85) {
		if (cabin) {
			// The second coolant loop uses blue enamel. Select the finish
			// with the same fixed aisle index as its service lights.
			if (plant && id > 0.006 && id < 0.02 && bench_level() < 1.0) {
				ALBEDO *= OUTPUT_IS_SRGB ? vec3(0.61,0.8,0.94) : vec3(0.34,0.61,0.84);
			}
			// Convert the distance to a UV edge to metres. This keeps the
			// exposed primer narrow on large doors and off the lettering.
			vec3 dx = dFdx(part);
			vec3 dy = dFdy(part);
			vec2 du = dFdx(UV);
			vec2 dv = dFdy(UV);
			vec2 span = length(cross(dx, dy)) / max(vec2(1e-9),
				vec2(length(dx * dv.x - dy * du.x), length(dx * dv.y - dy * du.y)));
			vec2 gap = (0.5 - q) * span;
			// Quads around a hatch span the rim to the window. Their
			// radial joins lie in one continuous sheet of metal.
			float lip = 1.0 - smoothstep(0.001, 0.013, id > 0.02 && id < 0.05 ? gap.y : min(gap.x, gap.y));
			lip *= smoothstep(0.009, 0.024, min(span.x, span.y));
			float chips = smoothstep(0.208, 0.304, grain.r + 0.071 * lip);
			wear = max(wear, chips * (0.13 + 0.87 * lip));
			ROUGHNESS = mix(ROUGHNESS, 0.26, wear);
		} else if (helmet) {
			if (id > 0.018) {
				vec3 pigment = id > 0.031 ? helmet_stripe.rgb : enamel.rgb;
				ALBEDO = pigment * clamp(1.0 + 4.4 * (grain.g - 0.244), 0.46, 1.65);
			}
			// Exposed crown and brow take the knocks. Polished undercoat
			// through chips reflects a narrower highlight than enamel.
			float exposed = smoothstep(0.065, 0.14, part.y) + 0.5 * edge;
			wear = smoothstep(0.225, 0.51, grain.r + 0.072 * exposed);
			// Shelter the recessed area below the raised crown rails.
			float channel = abs(abs(part.x) - 0.029);
			float recess = (1.0 - smoothstep(0.001, 0.011, channel)) * smoothstep(0.09,0.12,part.y);
			ALBEDO *= 1.0 - 0.59 * recess;
			ROUGHNESS = mix(clamp(0.47 + 1.35 * smudge, 0.32, 0.66), 0.255, wear);
		}
		ALBEDO = mix(ALBEDO, vec3(0.29), wear * 0.68);
		METALLIC += wear * 0.48;
	} else if (id < 0.15) {
		METALLIC = 0.83;
		ROUGHNESS *= 0.74;
	} else if (id < 0.25) {
		METALLIC = 0.0;
		ROUGHNESS += 0.21;
		if (roller.y > 0.0 && face.y > 0.99 && abs(part.y) < 0.0002) {
			// The leak shows through the translucent scrim until the resin
			// spreads. Each pass has a 98 mm footprint, with 16 mm overlap.
			vec2 p = part.xz;
			vec2 span = p.y + vec2(0.041,-0.041);
			vec2 laid = smoothstep(bonded_to-0.004,bonded_to+0.005,vec2(p.x));
			laid *= 1.0-smoothstep(vec2(0.044),vec2(0.050),abs(span));
			float pressed = max(laid.x,laid.y)*(1.0-smoothstep(0.191,0.201,p.x));
			float waviness = sin(p.x*59.0)+0.38*sin(p.x*181.0)+0.17*sin(p.x*438.0);
			float gap = abs(p.y+0.007*waviness+0.013*smudge);
			float tear = (1.0-smoothstep(0.001,0.004,gap))*(1.0-smoothstep(0.092,0.132,abs(p.x-0.049)));
			float f = p.x*187.0+3.3*sin(34.0*p.y)+2.03*waviness+4.7*smudge;
			float ruck = sin(f)*cos(p.x*48.0+p.y*71.0)*(1.0-smoothstep(1.1,2.8,fwidth(f)));
			float rough = 1.0-pressed;
			float selvage = line(abs(p.y)-0.081,0.002);
			float weave = cos(785.0*(p.x+p.y))*cos(785.0*(p.x-p.y));
			weave *= 1.0-smoothstep(0.001,0.003,length(fwidth(p)));
			vec3 resin = mix(vec3(0.35,0.31,0.23),vec3(0.116,0.142,0.137),pressed);
			ALBEDO = resin*(0.95+0.91*smudge+0.095*weave+0.12*ruck*rough);
			ALBEDO *= 1.0-0.32*(1.0-smoothstep(0.003,0.027,gap))*rough;
			ALBEDO *= 1.0-tear*(0.79-0.64*pressed);
			ALBEDO = mix(ALBEDO,vec3(0.43,0.145,0.035),selvage*0.84);
			// Printed registration corners mark the ends of the pressure run.
			vec2 corner = abs(p-vec2(0.0465,0.0))-vec2(0.15,0.073);
			float marks = line(min(abs(corner.x),abs(corner.y)),0.0013);
			marks *= 1.0-smoothstep(0.009,0.013,max(abs(corner.x),abs(corner.y)));
			ALBEDO *= 1.0-0.84*marks;
			// Darken the contact line, including the roller's brief lift.
			float clearance = max(0.0,roller.y-0.031);
			vec2 pad = vec2(p.x-roller.x,max(0.0,abs(p.y-roller.z)-0.046));
			float shadow = 1.0-smoothstep(0.001,0.037+clearance,length(pad));
			ALBEDO *= 1.0-0.72*shadow/(1.0+clearance*110.0);
			ROUGHNESS = 0.37+0.35*rough+0.4*smudge;
			vec3 ripple = vec3(0.135*ruck,0.0,0.05*waviness)*rough;
			NORMAL = normalize(NORMAL+mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*ripple);
		} else if (id < 0.188) {
			// The bias-cut sleeve wrap has stitched edges and a lap joint.
			float stitch = line(abs(part.y)-0.053,0.0008);
			float web = UV.x*112.0;
			float filaments = cos(web*TAU)*(1.0-smoothstep(0.22,0.52,fwidth(web)));
			ALBEDO *= 0.94+0.08*filaments-stitch*(0.54+0.32*filaments);
			ROUGHNESS = 0.73 + 0.17*smudge;
		} else if (id > 0.218) {
			// Sewn borders on the calf webbing. Resolve individual
			// stitches only when their pitch spans at least two pixels.
			float course = UV.y * 66.0;
			float resolved = 1.0 - smoothstep(0.22, 0.5, fwidth(course));
			float seam = line(abs(UV.x - 0.35) - 0.043, 0.0013);
			float stitch = 0.65 + 0.35 * resolved * cos(course * TAU);
			ALBEDO *= 0.42 + 0.12 * resolved * sin(course * TAU);
			ALBEDO += vec3(0.16, 0.14, 0.10) * seam * stitch;
			SPECULAR = 0.26;
			ROUGHNESS = clamp(0.82 + smudge, 0.65, 0.94);
		}
	} else if (cabin && id > 0.32 && id < 0.35) {
		// Etched legends share power with the monitor under the cover.
		EMISSION = COLOR.rgb * bench_level() * 0.61;
		ALBEDO = vec3(0.007,0.013,0.021);
		ROUGHNESS = 0.29;
	} else if (id < 0.35) {
		vec3 lamp = mix(vec3(1.0, 0.065, 0.012), COLOR.rgb, smoothstep(0.03, 0.54, pressure));
		if (cabin && part.y > 2.4 && part.y < 2.69 && part.z < -1.42) {
			lamp *= bench_level();
			if (plant && part.z < -2.9) {
				lamp *= mix(vec3(1.0),vec3(1.0,0.72,0.43),smoothstep(0.03,0.54,pressure));
			}
		}
		EMISSION = lamp * (OUTPUT_IS_SRGB ? 2.5 : 7.8);
	} else if (id < 0.45 && socket_size.x > 0.0) {
		// The shared deck cassette stays intact below the movable sill.
		// Project the inside walls into the throat so the far edge,
		// guides and spring seats recede as the viewer comes overhead.
		vec3 ray = transpose(mat3(MODEL_MATRIX)) * mat3(INV_VIEW_MATRIX) * -VIEW;
		vec2 gap = socket_size-sign(ray.xz)*part.xz;
		vec2 reach = gap/max(abs(ray.xz),vec2(0.0001));
		float travel = min(reach.x,reach.y);
		float depth = max(0.0,-ray.y*travel);
		vec2 hit = part.xz+travel*ray.xz;
		float along = reach.x<reach.y ? hit.y : hit.x;
		float light = exp2(-depth*13.0);
		float guide = line(depth-0.021,0.003)+0.61*line(depth-0.078,0.005);
		float rib = abs(fract(along*6.25)-0.5);
		float stanchion = line(rib-0.095,0.022)*smoothstep(0.028,0.037,depth);
		float base = (0.053+0.19*guide+0.10*stanchion)*light;
		// The lift bed follows the tool out of the well. Leave a
		// narrow gap at the guides as the locking plate takes its seat.
		float bed = clamp(socket_depth,0.003,0.29);
		vec2 under = part.xz+ray.xz*bed/max(0.01,-ray.y);
		vec2 margin = socket_size-abs(under);
		float inset = min(margin.x,margin.y);
		float flange = line(inset-0.032,0.005)+0.5*line(inset-0.052,0.003);
		float lower = (0.060+0.099*flange)*exp2(-bed*12.0);
		base = mix(base,lower,smoothstep(0.003,0.022,inset));
		ALBEDO = vec3(0.58,0.72,0.85)*(0.003+base)*(0.77+0.5*wear);
		ROUGHNESS = 0.86;
		METALLIC = 0.11;
		SPECULAR = 0.16*light;
	} else if (id < 0.45) {
		// Keep the waveform phase continuous across the entire display,
		// including when a six-bay run is rebased under the camera.
		float channel = cabin ? floor((part.x + aisle)/1.6 + 0.5) : floor(part.x * 1.7);
		vec3 screen = id > 0.429 ? motion_bars(UV) : (id > 0.41 ? horizon(UV) : instrument(UV, channel));
		if (cabin && part.z < -2.0) {
			if (id < 0.385) {
				screen = pressure_gauge(UV);
			}
			// Only the front glass carries pixels, including the two
			// tilted screens. The sides of the bezels stay dark.
			screen *= step(0.96, face.z);
		}
		EMISSION = screen * (1.0 - smoothstep(0.45, 0.48, border));
		ROUGHNESS = 0.19;
		if (cabin && bridge && part.z < -2.0) {
			// The anti-reflective cover keeps the top row of numbers
			// readable when the crew passes under the ceiling panels.
			// A grazing reflection catches the raised seal. Filter the
			// fine row structure as soon as the monitor recedes.
			float rows = UV.y * 149.0;
			float film = 1.0 + 0.092*cos(rows*TAU)*(1.0-smoothstep(0.29,0.52,fwidth(rows)));
			float rim = smoothstep(0.41,0.497,border);
			float graze = pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),2.0);
			EMISSION *= bench_level()*film*(1.0-0.35*rim-0.30*graze);
			EMISSION += vec3(0.016,0.065,0.104)*graze*(0.8+rim);
			SPECULAR = 0.24;
			METALLIC = 0.02;
			ROUGHNESS = clamp(0.22+0.53*smudge+0.11*rim,0.16,0.39);
		}
	} else if (id < 0.55 && !cabin) {
		vec2 cell = fract(uv * vec2(26.0, 46.0)) - 0.5;
		float tread = line(length(cell * vec2(0.82, 1.6)) - 0.27, 0.053);
		ALBEDO *= 0.69 + 0.74 * tread;
		ROUGHNESS += 0.16 - tread * 0.26;
	} else if (id < 0.55) {
		// Filter the tread using the unwrapped pitch. Glancing views
		// converge to its mean coverage instead of producing moiré.
		vec2 pitch = uv * vec2(26.0, 46.0);
		float footprint = length(fwidth(pitch));
		vec2 cell = fract(pitch) - 0.5;
		float crest = abs(length(cell * vec2(0.82, 1.6)) - 0.27);
		float aa = max(0.001, 0.45 * footprint);
		float tread = 1.0 - smoothstep(0.053 - aa, 0.053 + aa, crest);
		tread = mix(tread, 0.14, smoothstep(0.12, 0.5, footprint));
		float polish = smoothstep(0.14, 0.24, grain.r);
		ALBEDO *= 0.74 + 0.74 * tread + 0.38 * polish;
		ROUGHNESS += 0.16 - tread * 0.26 - 0.13 * polish;
	} else if (id < 0.65) {
		ALBEDO *= 0.08 + 0.92 * step(0.49, fract((uv.x + uv.y) * 7.5));
	} else if (id < 0.75) {
		METALLIC = 0.48;
		ROUGHNESS = clamp(0.072 + 0.41 * smudge, 0.047, 0.22);
		CLEARCOAT = 1.0;
		CLEARCOAT_ROUGHNESS = 0.044;
		float fresnel = pow(1.0 - max(0.0, dot(NORMAL, VIEW)), 3.0);
		EMISSION = fresnel * vec3(0.032, 0.095, 0.15);
		if (id > 0.715) {
			// The face shield has a clear hard coat outside a tinted
			// laminate. The compressed edge catches more oblique light.
			float bevel = smoothstep(0.456, 0.498, border);
			// Refract through the shell to an anti-fog insert 12 mm behind
			// the outer shield. The visor narrows from 164 mm to 86 mm at
			// the temples. Only the gasket behind the glass moves in UV.
			vec3 inward = transpose(mat3(MODEL_MATRIX))*mat3(INV_VIEW_MATRIX)
				* refract(-VIEW,NORMAL,0.67);
			vec3 across = normalize(vec3(face.z,0.0,-face.x));
			vec2 shift = vec2(dot(across,inward),dot(cross(face,across),inward))
				* (0.012/max(0.62,-dot(face,inward)));
			float height = mix(0.164,0.086,pow(abs(sin((UV.x-0.5)*2.694)),3.6));
			vec2 inset = abs(UV - 0.5 + shift/vec2(0.461,height));
			vec2 corner = max(vec2(0.0),inset - vec2(0.369,0.283));
			float gasket = length(corner*vec2(2.65,1.0));
			float seat = smoothstep(0.094,0.161,gasket);
			float lip = line(gasket-0.128,0.0018)*(1.0-smoothstep(0.01,0.04,fwidth(gasket)));
			vec3 filter_color = flash_filter.rgb;
			float laminate = 1.0-smoothstep(0.36,0.94,UV.y);
			ALBEDO = filter_color * (0.125 + 0.13*laminate + 0.86*fresnel) * (1.0-0.73*seat);
			EMISSION = filter_color * (0.04*laminate + 1.27*fresnel + 0.13*lip);
			ROUGHNESS = clamp(0.062 + 0.11 * smudge + 0.07 * bevel, 0.045, 0.17);
			METALLIC = 0.28;
			SPECULAR = 0.74;
			EMISSION += filter_color * 1.7 * bevel * (0.19 + fresnel);
			// Residue is carried to the edge of the shield when wiped.
			// A narrow untinted strip and a second bond line follow the
			// curved joint in face-shield coordinates.
			float seal = max(q.x, q.y - 0.012);
			float dirt = smoothstep(0.33,0.485,seal) * smoothstep(-0.014,0.095,smudge);
			float bond = line(seal-0.457,0.0024);
			float rim = line(seal-0.47,0.0032);
			float abrasion = smoothstep(0.23,0.48,grain.r) * (0.18 + smoothstep(0.27,0.47,seal));
			float incidence = 1.0-clamp(dot(NORMAL,VIEW),0.0,1.0);
			float tint = smoothstep(0.08,0.65,incidence);
			ALBEDO += vec3(0.12,0.10,0.073) * (abrasion + 0.12*dirt);
			ALBEDO += vec3(0.15,0.19,0.20) * (0.39*bond + 0.83*rim);
			ROUGHNESS += 0.20*dirt + 0.34*abrasion + 0.11*bond;
			EMISSION += mix(filter_color, filter_color.gbr, tint*0.26)
				* (0.21 + 0.56*tint) * tint * (1.0 - 0.57*seat);
			// The ray resumes its original direction in the air gap after
			// crossing the two parallel surfaces of the polycarbonate.
			vec3 path = transpose(mat3(MODEL_MATRIX)) * mat3(INV_VIEW_MATRIX) * -VIEW;
			vec3 entry = part + inward * (0.006/max(0.62,-dot(face,inward)));
			float transmit = (1.0-seat)*(1.0-fresnel);
			// A low-reflection coating covers the optical centre. It
			// falls away towards the seal and at grazing incidence, so
			// the rim still picks up a moving reflection of the cabin.
			float visor_coating = transmit*(1.0-tint)*(1.0-smoothstep(0.22,0.45,seal));
			CLEARCOAT = (1.0 - 0.78*transmit)*(1.0-0.52*visor_coating);
			SPECULAR *= (1.0 - 0.53*transmit)*(1.0-0.54*visor_coating);
			METALLIC *= 1.0-0.72*visor_coating;
			ROUGHNESS += 0.031*visor_coating;
			ALBEDO *= 1.0 - 0.52*transmit;
			if (transmit > 0.01 && length(VERTEX) < 3.2) {
				float fade = 1.0 - smoothstep(2.58,3.2,length(VERTEX));
				EMISSION += helmet_wearer(entry*1000.0,normalize(path),shell_frame)
					* transmit * fade * (vec3(0.87) + filter_color);
			}
			if (reading) {
				// The operator's side of the gauge faces -Z in the tester
				// frame. Reflect its active area in the curved laminate.
				vec3 ray = transpose(mat3(MODEL_MATRIX)) * mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
				vec3 ro = (helmet_to_tester * vec4(part, 1.0)).xyz;
				vec3 rd = mat3(helmet_to_tester) * ray;
				float travel = (-0.0525 - ro.z) / max(rd.z, 0.001);
				vec2 hit = ro.xy + rd.xy * travel + vec2(0.012, 0.0);
				// Flip both axes for the back face of repair_kit.gd. Blend
				// to the average glow when the dial falls below a few pixels.
				vec2 screen = hit / vec2(-0.123, -0.077) + 0.5;
				float detail = 1.0 - smoothstep(0.10, 0.36, length(fwidth(screen)));
				vec2 edge_dist = abs(screen - 0.5);
				float aperture = 1.0 - smoothstep(0.402, 0.49, max(edge_dist.x, edge_dist.y));
				float facing = smoothstep(0.03, 0.16, rd.z) * step(0.0, travel);
				vec3 light = mix(vec3(0.057, 0.092, 0.121), instrument(screen, -1.0), detail);
				float bezel = 1.0 - smoothstep(0.49, 0.58, max(edge_dist.x, edge_dist.y));
				light = aperture * (light + vec3(0.014, 0.073, 0.087)) + 0.054 * (bezel - aperture);
				EMISSION += facing * light * (0.15 + 0.32 * fresnel);
			}
		}
	} else {
		float slot = smoothstep(0.2, 0.45, abs(fract(uv.y * 56.0) - 0.5));
		ALBEDO *= 0.038 + slot;
		ROUGHNESS -= 0.18 * slot;
	}
	// The station inserts change with the compartment. Match their
	// polish to the traffic on the surrounding fixed deck cassettes.
	if (cabin && face.y > 0.9 && part.y >= 0.0 && part.y < 0.005) {
		vec2 foot = part.xz + vec2(aisle,deck_row);
		float shift = 0.067*sin(foot.y*17.0) + smudge;
		float path = abs(fract(foot.x/9.6+0.5)-0.5)*9.6;
		float traffic = 1.0-smoothstep(0.15,0.7,path+shift);
		float rub = smoothstep(0.16,0.26,grain.r+0.24*smudge);
		float wear_strip = traffic * rub;
		if (id > 0.45 && id < 0.55) {
			ALBEDO += (plant ? vec3(0.076,0.057,0.039) : vec3(0.038,0.054,0.068))*wear_strip;
			ROUGHNESS = clamp(0.66 + smudge - wear_strip*0.31,0.3,0.84);
		} else if (id < 0.05 || (id > 0.55 && id < 0.65)) {
			ALBEDO *= clamp(0.58 + 2.6*smudge + 0.27*wear_strip,0.40,1.1);
			ALBEDO = mix(ALBEDO,vec3(0.37,0.35,0.33),smoothstep(0.26,0.41,grain.r)*0.56);
			ROUGHNESS = clamp(0.53 - wear_strip*0.17 + smudge,0.25,0.69);
		}
	}
	// Diffuse spill from the fixed strips in crew_deck._bay. The work
	// lamps face down over the racks. The amber pair at the foot of
	// each instrument bay faces the deck. Both turn red on air loss.
	if (cabin && part.z < -1.9 && part.z > -4.27 && (id < 0.25 || id > 0.45)) {
		float bay = floor(part.x / 1.6 + 0.5);
		float slot = mod(bay, 6.0);
		float x = part.x - 1.6 * bay;
		// The extrusion around each cassette shelters the backing plate.
		// Blend this broad ambient loss into the dynamic lamp shadows.
		// Slot three is set back 630 mm. The unlock handles and
		// straps project into the light well in front of the cupboard.
		float depth = part.z + (slot == 3.0 ? 0.63 : 0.0);
		float back = 1.0 - smoothstep(-3.23, -2.89, depth);
		float shelter = smoothstep(0.38, 0.65, abs(x));
		float foot = 1.0 - smoothstep(-3.03, -2.39, depth);
		float recess = (1.0 - back * (0.48 + 0.37 * shelter))
			* (1.0 - foot * (1.0 - smoothstep(0.05,0.31,part.y)) * 0.79);
		// The frame cuts skylight from the backs of the shelves. Allow
		// for the actual depth of the console and the stepped equipment.
		float behind = 1.0-smoothstep(-3.12,-2.84,depth);
		float jamb = smoothstep(0.49,0.67,abs(x));
		recess *= 1.0-0.39*behind*jamb;
		if (bridge && (slot == 0.0 || slot == 1.0 || slot == 5.0)) {
			float ledge = 1.0-smoothstep(0.0,0.33,abs(part.y-0.84));
			recess *= 1.0-0.66*behind*ledge;
		} else if (plant && slot == 1.0) {
			// Contact beneath the pump flange and the inspection plug.
			float radius = length(vec2(x,part.y-1.43));
			float band = 1.0-smoothstep(0.361,0.494,radius);
			float cap = 1.0-smoothstep(0.11,0.171,radius);
			recess *= 1.0-0.76*band*(1.0-smoothstep(-2.983,-2.943,part.z));
			recess *= 1.0-0.61*cap*(1.0-smoothstep(-2.832,-2.80,part.z));
		} else if (plant && slot == 0.0) {
			// Broad vessel shadow on the plenum, narrow contact at the
			// two retaining bands and the little raised rating plate.
			vec2 v = vec2(x+0.164,part.y-1.434);
			float body = length(vec2(v.x,max(0.0,abs(v.y)-0.505)));
			recess *= 1.0 - 0.68*behind*(1.0-smoothstep(0.22,0.363,body));
			float straps = 1.0-smoothstep(0.024,0.055,abs(abs(v.y)-0.323));
			float sign_edge = length(max(abs(v)-vec2(0.152,0.089),vec2(0.0)));
			float plate = 1.0-smoothstep(0.003,0.048,sign_edge);
			float outer = smoothstep(0.236,0.244,length(vec2(v.x,part.z+2.998)));
			recess *= 1.0 - 0.74*max(plate,straps)*(1.0-outer)*(1.0-smoothstep(0.219,0.26,body));
		}
		AO = recess;
		AO_LIGHT_AFFECT = 0.87;
		ALBEDO *= mix(0.49,1.0,recess);
		float reserve = smoothstep(0.03, 0.54, pressure);
		vec3 red = vec3(1.0, 0.065, 0.012);
		vec3 spill = vec3(0.0);
		if (slot == 3.0) {
			vec3 offset = vec3(max(abs(x) - 0.42, 0.0), part.y - 2.39, part.z + 3.122);
			float wash = (0.77 + max(face.y,0.0))/(1.0+dot(offset,offset)*3.1);
			spill += mix(red, vec3(0.51,0.77,1.0), reserve)*wash;
		} else if (slot != 2.0) {
			float reach = slot == 0.0 ? 0.385 : (slot == 4.0 ? 0.32 : 0.515);
			float gap = max(abs(x + (slot == 0.0 ? 0.104 : 0.0)) - reach, 0.0);
			if (slot == 5.0) {
				gap = max(abs(abs(x) - 0.306) - 0.199, 0.0);
			}
			vec3 offset = vec3(gap, part.y - 2.51, part.z + 3.01);
			float falloff = 1.0 / (1.0 + dot(offset, offset) * 11.0);
			float wash = (0.44 + 2.35*face.y)*falloff*(1.0-smoothstep(0.0,0.25,gap));
			vec3 strip = plant ? vec3(1.0,0.78,0.54) : vec3(0.47,0.77,1.0);
			spill += mix(red,strip,reserve)*max(0.0,wash)*bench_level();
		}
		if (slot == 1.0) {
			vec3 offset = vec3(max(abs(abs(x) - 0.306) - 0.199, 0.0), part.y - 0.29, part.z + 3.01);
			float wash = (0.35 + 0.64 * abs(face.y)) / (1.0 + dot(offset, offset) * 8.0);
			spill += mix(red, vec3(1.0, 0.36, 0.085), reserve) * wash * (1.0 - smoothstep(0.0, 0.28, offset.x));
		}
		// The bridge screens also illuminate the inclined keypad and
		// switch rims below them. Keep underlying chassis surfaces dark.
		if (bridge && (slot == 0.0 || slot == 1.0 || slot == 5.0)) {
			float apron = smoothstep(0.83,0.95,part.y)*(1.0-smoothstep(1.27,1.55,part.y));
			float incident = max(0.0,face.y-0.24*face.z);
			spill += vec3(0.13,0.57,1.0)*incident*apron*0.63*bench_level();
		}
		EMISSION += ALBEDO * spill * recess * (1.0 - smoothstep(-2.6, -1.9, part.z)) * (OUTPUT_IS_SRGB ? 0.45 : 1.0);
	}
	// Short contact shadow at the gasket, broad shelter under the
	// carriage. Both follow the seated crew member when the bay moves.
	if (sled.z > 0.5 && abs(part.y) < 0.009 && face.y > 0.0) {
		vec2 delta = abs(part.xz - sled.xy) - vec2(0.92, 0.383);
		float gap = length(max(delta, vec2(0.0))) + min(max(delta.x, delta.y), 0.0) - 0.09;
		float contact = 1.0 - smoothstep(-0.025, 0.106, gap);
		float shade = 1.0 - smoothstep(-0.10, 0.48, gap);
		AO = (1.0 - 0.82 * contact) * (1.0 - 0.43 * shade);
		AO_LIGHT_AFFECT = 0.93;
	}
}
