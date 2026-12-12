shader_type spatial;
#include "res://shaders/hull_visibility.gdshaderinc"
// Project onto each facet in metres. A shared atlas carries the seams and
// relief. Separate scales keep finish, wear and individual scratches apart.
uniform sampler2D plates : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D abrasion : filter_linear_mipmap_anisotropic, repeat_enable;
// All three scans are sampled as data. The red channel carries most of
// the exposed substrate, green the luminance of the undamaged coating.
uniform sampler2D coating : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scuff : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rolled : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 base : source_color;
uniform bool vertex_paint;
uniform bool heat_treated;
uniform bool marking;
uniform vec3 finish; // roughness, metal, tile span in metres
uniform float panel_depth = 1.0;
varying vec3 point;
varying vec3 face_normal;
varying vec3 edge_distance;
varying flat vec3 bend;

#ifdef PIERCED_HULL
// Bounded to the newest four supported holes on this particular ship.
// Centre and squared radius are both in the ship's local frame.
uniform vec4 apertures[4];
#endif

void vertex() {
	point = VERTEX;
	face_normal = NORMAL;
	// One altitude per corner and three slopes packed by ShipBuilder.
	// Other materials use this shader without the rolled armor profile.
	int packed_bend = int(UV.y + 0.5);
	bend = vec3(float(packed_bend & 15), float((packed_bend >> 4) & 15), float((packed_bend >> 8) & 15)) / 15.0;
	edge_distance = vec3(0.0);
	edge_distance[VERTEX_ID % 3] = UV.x;
	// Construct tangents for the selected projection, including its
	// handedness. Opposite walls must agree on which edge catches light.
	vec3 a = abs(NORMAL);
	bool cap = a.z > max(a.x, a.y);
	vec3 u = !cap && a.x > a.y ? vec3(0, 1, 0) : vec3(1, 0, 0);
	vec3 v = cap ? vec3(0, 1, 0) : vec3(0, 0, 1);
	TANGENT = normalize(u - NORMAL * dot(u, NORMAL));
	BINORMAL = cross(NORMAL, TANGENT) * sign(dot(cross(NORMAL, TANGENT), v));
	if (vertex_paint && !OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}

void fragment() {
#ifdef PIERCED_HULL
	for (int i = 0; i < 4; i++) {
		vec3 delta = point - apertures[i].xyz;
		if (dot(delta, delta) < apertures[i].w) {
			discard;
		}
	}
#endif
	vec3 n = abs(face_normal);
	vec2 side = n.z > max(n.x, n.y) ? point.xy : vec2(n.x > n.y ? point.y : point.x, point.z);
	vec2 uv = side / finish.z + vec2(0.37, 0.61);
	vec2 dx = dFdx(uv), dy = dFdy(uv);
	float pixel = max(length(dx), length(dy)) * 1024.0;
	// Neighbouring bays use different orientations of the stock. The
	// perimeter of each bay is already a seam. Rotate the gradients too
	// so an atlas change never produces a stripe of blurry mip levels.
	vec2 tile = floor(uv);
	float turns = mod(tile.x + tile.y * 2.0 + floor(tile.x * 0.5) + floor(tile.y * 0.5), 4.0);
	vec2 along = vec2(abs(turns - 2.0) - 1.0, 1.0 - abs(mod(turns + 1.0, 4.0) - 2.0));
	mat2 orient = mat2(along, vec2(-along.y, along.x));
	uv = orient * uv;
	dx = orient * dx;
	dy = orient * dy;
	// ShipBuilder encodes the coating independently of livery brightness.
	// The same white fleet can use a dull composite and bright rolled rails.
	bool shell = vertex_paint && !marking && panel_depth > 0.99;
	float plating = shell ? step(0.5, COLOR.a) : panel_depth;
	float stock_id = shell ? floor(8.0 * min(COLOR.a, 1.0 - COLOR.a) + 0.5) : 0.0;
	float ceramic = float(stock_id == 1.0);
	float alloy = float(stock_id == 2.0 || panel_depth < 0.05);
	float enamel = float(stock_id == 3.0 || marking);
	vec3 paint = vertex_paint ? COLOR.rgb : base.rgb;
	vec3 panel = textureGrad(plates, uv, dx, dy).rgb;
	vec2 bump = textureGrad(relief, uv, dx, dy).xy * 2.0 - 1.0;
	// Keep the lip fixed while looking into a narrow recess. Bound the
	// offset at grazing angles so the opposite wall closes off the slot.
	float close = 1.0 - smoothstep(0.36, 1.35, pixel);
	if (close > 0.0 && plating > 0.6) {
		vec2 sight = vec2(dot(VIEW, TANGENT), dot(VIEW, BINORMAL)) / max(dot(VIEW, NORMAL), 0.45);
		float valley = 1.0 - smoothstep(0.11, 0.59, panel.r);
		vec2 floor_uv = uv - (orient * sight) * (0.65 / 1024.0) * valley;
		vec3 floor_panel = textureGrad(plates, floor_uv, dx, dy).rgb;
		vec2 wall = textureGrad(relief, floor_uv, dx, dy).xy * 2.0 - 1.0;
		panel = mix(panel, floor_panel, close * valley * 0.63);
		bump = mix(bump, wall, close * valley * 0.74);
		// The single bright texel in a countersink is the fastener centre.
		// Resolve the metal head and curved shoulder in atlas coordinates.
		if (panel.b > 0.04) {
			vec2 cell = uv * 1024.0 - 0.5;
			ivec2 origin = ivec2(floor(cell));
			vec4 corners = step(vec4(0.58), vec4(
				texelFetch(plates, origin & ivec2(1023), 0).b,
				texelFetch(plates, (origin + ivec2(1, 0)) & ivec2(1023), 0).b,
				texelFetch(plates, (origin + ivec2(0, 1)) & ivec2(1023), 0).b,
				texelFetch(plates, (origin + ivec2(1, 1)) & ivec2(1023), 0).b));
			vec2 local = fract(cell) - (corners.yz + corners.ww);
			float r = length(local);
			float socket = close * dot(corners, vec4(1.0)) * (1.0 - smoothstep(0.81, 1.0, r));
			float head = 1.0 - smoothstep(0.55, 0.8, r);
			float drive = max(abs(local.y), dot(abs(local), vec2(0.866, 0.5)));
			float recess = 1.0 - smoothstep(0.12, 0.28 + pixel * 0.31, drive);
			panel = mix(panel, mix(vec3(0.075, 0.85, 0.0), vec3(0.78, 0.47, 0.74), head - recess), socket);
			bump = mix(bump, local * (1.52 * head - 0.44 - 2.1 * recess), socket);
		}
	}
	bump = transpose(orient) * bump;
	vec2 p = point.xy + point.z * vec2(0.71, -0.54);
	float dust = texture(grain, p * 0.038).r;
	float pits = texture(grain, side * 1.93 + p * 0.083).r;
	float polish = texture(grain, side * vec2(0.75, 0.094)).r;
	float marks = texture(abrasion, side * 0.27 + p * 0.056).r;
	float scoring = texture(abrasion, side.yx * vec2(-0.12, 0.78)).r;
	float scratch = max(marks, scoring * 0.7);
	// Surface-mounted hardware interrupts the seam pattern.
	panel = mix(vec3(0.91, 0.63, 0.0), panel, plating);
	bump *= plating;
	// Keep the 3D armour plates legible from a distance. Fade the very
	// narrow panel lips as their footprint drops below a pixel.
	float detail = 1.0 - smoothstep(1.2, 9.0, pixel);
	float relief_scale = 1.0 - smoothstep(4.0, 16.0, pixel);
	panel = mix(vec3(0.85, 0.6, 0.0), panel, relief_scale);
	bump *= relief_scale;
	float edge = clamp(length(bump) * 1.12, 0.0, 1.0);
	// Resolve the sloped shoulder on the lit side of a panel gap.
	// Keep the floor dark and let the lip vanish below pixel scale.
	float lip = edge * smoothstep(0.37, 0.80, panel.r) * detail;
	// Map the stock continuously in hull space. A fitted part above the
	// plating gets its own cut, as does the opposite side of the vessel.
	// Keep the coordinates independent of the mip-filtered panel values
	// so the wear stays attached as the camera pulls back.
	float depth = dot(point, face_normal);
	// The individual sheets belong to a much larger run of stock. As
	// their seams disappear, hand off to continuous variation in the
	// finish instead of leaving a checkerboard of averaged panel colors.
	float distance_fade = smoothstep(1.8, 7.0, pixel);
	panel.r = mix(panel.r, 0.85, 0.56 * distance_fade * plating);
	panel.g = mix(panel.g, 0.6, 0.35 * distance_fade * plating);
	// Larger pressure-hull plates remain readable after the individual
	// access covers disappear. Discard fine fasteners on this scale.
	float bay_weight = plating * smoothstep(12.0, 40.0, abs(depth))
		* smoothstep(0.7, 8.0, pixel) * (1.0 - smoothstep(39.0, 90.0, pixel));
	if (bay_weight > 0.0) {
		vec2 bay = side / vec2(51.0, 119.0) + depth * vec2(0.029, -0.021);
		vec3 stock = textureLod(plates, bay, log2(max(0.2 * pixel, 5.0))).rgb;
		float tone = 0.58 * (stock.r - 0.84) + 0.12 * (smoothstep(0.74, 0.96, stock.r) - 0.55);
		float refinished = smoothstep(0.18, 0.68, texture(grain, bay * vec2(0.18, 0.23)).r);
		panel.r *= 1.0 + bay_weight * tone * refinished * (OUTPUT_IS_SRGB ? 0.52 : 1.0);
		panel.g += bay_weight * 0.72 * (stock.g - 0.6);
	}
	vec2 mill = side * vec2(0.134, 0.092) + depth * vec2(0.21, -0.34);
	mill += face_normal.xy * vec2(0.41, -0.22) + face_normal.z * vec2(0.27, 0.19);
	mill += (1.0 - plating) * (vec2(0.17, 0.28) + 0.28 * mill);
	vec3 sheet = texture(coating, mill).rgb;
	// Resolve corrosion at arm's length. At fleet scale only long, uneven
	// runs of paint and residue remain visible.
	vec3 wash = texture(coating, side * vec2(0.014, 0.0068) + p * vec2(0.0014, -0.0025) + vec2(0.52, 0.11)).rgb;
	float sheen = texture(scuff, mill).r - 0.284;
	vec2 tooth = texture(rolled, mill).xy * 2.0 - 1.0;
	float chips = smoothstep(0.20, 0.52, sheet.r + 0.055 * (dust - 0.5));
	float wear = smoothstep(0.42, 0.76, pits + 0.44 * (dust - 0.5));
	// Wide rub marks and clusters of small surface defects. Keep them
	// fixed in hull space so they continue through the painted legends.
	float rub = texture(grain, side * vec2(0.073, 0.167) + p * 0.041).r;
	float rub_zone = smoothstep(0.45, 0.68, 0.48 * rub + 0.37 * dust + 0.15 * polish);
	float chipping = smoothstep(0.61, 0.81, pits + 0.19 * (polish - 0.5) + 0.18 * (rub_zone - 0.5));
	// The bevels between axial faces lose paint and polish first.
	// Vary in hull space so the highlights move only with the light.
	float shoulder = (1.0 - smoothstep(0.84, 0.997, max(n.z, max(n.x, n.y))))
		* smoothstep(0.35, 0.67, panel_depth) * (0.47 + 0.53 * wear);
	// On a convex fold, rotate the reflection toward the adjoining face.
	// Compute the slope in the plane of the triangle, keeping its direction
	// stable as the camera rolls. Fade facets smaller than a pixel.
	float roll = 0.0;
	if (any(greaterThan(bend, vec3(0.0)))) {
		vec3 du = dFdx(edge_distance);
		vec3 dv = dFdy(edge_distance);
		vec3 sx = dFdx(VERTEX);
		vec3 sy = dFdy(VERTEX);
		vec3 tx = cross(sy, NORMAL);
		vec3 ty = cross(NORMAL, sx);
		float area = dot(sx, tx);
		vec3 width = (0.035 + 0.122 * plating) * (0.42 + 0.58 * bend);
		vec3 pixel_span = abs(du) + abs(dv);
		vec3 slope = bend * (1.0 - smoothstep(vec3(0.0), width + 0.54 * pixel_span, edge_distance));
		slope *= min(vec3(1.0), width / max(pixel_span, vec3(0.00001)));
		vec3 gradient = (dot(du, slope) * tx + dot(dv, slope) * ty) * sign(area) / max(abs(area), 1e-10);
		NORMAL = normalize(NORMAL - gradient);
		roll = min(1.0, dot(slope, vec3(1.0)));
	}
	// Paint lifts first on pressed edges, with sparse chips on sheltered
	// faces. Keep dark ceramic panels from turning into shiny sheet metal.
	float flakes = chips * (0.23 + 0.77 * rub_zone) * (0.18 + 0.82 * detail);
	float scoured = chipping * (0.18 * edge + 0.28 * roll + 0.096 * shoulder) * detail;
	float bare = clamp(flakes * (0.21 + roll + edge) + (panel.b + edge * wear * 0.26
			+ scratch * (0.13 + 0.37 * rub_zone)) * detail + lip * 0.085 + shoulder * 0.034
			+ scoured + roll * (0.045 + 0.23 * rub_zone), 0.0, 1.0) * (1.0 - 0.76 * ceramic);
	vec3 steel = OUTPUT_IS_SRGB ? vec3(0.59, 0.62, 0.65) : vec3(0.30, 0.34, 0.38);
	float age = 0.52 * dust + 0.39 * polish + 0.09 * pits;
	float shelter = sky_access(point, face_normal);
	// Residue collects on the lips of deep seams. Keep the broader
	// irregular discolouration after the lip is too fine to resolve.
	float residue = smoothstep(0.48, 0.71, 0.53 * dust + 0.32 * polish + 0.15 * pits);
	float stain = smoothstep(0.52, 0.76, age + 0.16 * edge);
	stain *= 0.56 + 0.44 * residue;
	stain *= (0.24 + 0.76 * edge) * (1.0 - 0.39 * enamel);
	stain += (0.25 + 0.53 * rub_zone) * (1.0 - shelter) + 0.28 * edge * rub_zone;
	paint *= mix(vec3(1.0), vec3(0.61, 0.52, 0.46), stain * plating);
	// Temper colours on the hotter refractory nozzle liners.
	if (heat_treated) {
		float hue = sin(point.z * 2.6 + 4.1 * dust + polish);
		paint *= mix(vec3(0.68, 0.84, 1.22), vec3(1.28, 0.81, 0.54), 0.5 + 0.5 * hue);
	}
	// Move most scanned variation to gloss and slope. Separate stock lots
	// by panel, keeping the face of each sheet relatively even in sunlight.
	float patina = 1.0 - 0.13 * enamel - 0.42 * ceramic - 0.32 * alloy;
	float chalking = mix(0.63, 1.72, relief_scale) * (sheet.g - 0.244);
	chalking += clamp(1.29 * (wash.g - 0.244), -0.084, 0.085) + 0.32 * (age - 0.5);
	float value = 1.0 + patina * clamp(1.28 * chalking, -0.29, 0.24);
	value *= 1.0 + 0.14 * (rub_zone - 0.5) * patina;
	// Uneven powdering near the edges of previously refinished panels.
	value -= enamel * (0.033 + 0.09 * wear * (0.55 + edge));
	float mill_line = texture(grain, side * vec2(6.6, 0.105) + 0.29 * mill).r - 0.5;
	value += 0.21 * mill_line * alloy;
	// Thin stencil paint flakes at the edges of the joint and wears
	// through to primer around sockets. Finer chips fade with distance.
	if (marking) {
		float lost = clamp(0.23 + 0.34 * rub_zone + 0.63 * edge + 0.47 * (1.0 - panel.r)
			+ detail * (0.69 * chipping + 0.77 * scratch + flakes), 0.0, 1.0);
		vec3 primer = OUTPUT_IS_SRGB ? vec3(0.25, 0.26, 0.28) : vec3(0.051, 0.055, 0.064);
		paint = mix(paint, primer, lost);
	}
	vec3 temper = mix(vec3(1.0), vec3(0.87, 0.98, 1.11), ceramic * 0.65);
	ALBEDO = mix(paint * temper * panel.r * value, steel, bare);
	// The top coat is dielectric. Exposed substrate and nozzle metal
	// retain a narrower specular lobe. Small variations in sheet camber
	// break up long mirrors under low, grazing sunlight.
	float coated = smoothstep(0.04, 0.45, panel_depth) * (1.0 - bare) * (1.0 - alloy);
	float satin = mix(finish.x * 0.88, 0.51, enamel);
	satin = mix(satin, 0.83, ceramic);
	satin = mix(satin, 0.44 + 0.23 * mill_line, alloy);
	float rough = satin * (0.72 + panel.g * 0.40) + (0.56 * sheen + 0.23 * (0.5 - polish)) * patina;
	// Rolled panels have shallow waves between the ribs. Resolve the
	// slopes up close and broaden their reflection at grazing incidence.
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float unresolved = (1.0 - facing) * (1.0 - facing) * (1.0 - 0.67 * detail);
	ROUGHNESS = clamp(rough - 0.12 * bare + 0.12 * stain + 0.095 * (0.5 - rub_zone) + 0.039 * (1.0 - detail)
		+ 0.12 * unresolved - 0.18 * lip - 0.12 * shoulder - 0.10 * roll, 0.29 + 0.10 * coated, 0.94);
	SPECULAR = mix(0.5, 0.37 + 0.09 * enamel - 0.09 * ceramic, coated) + 0.07 * shoulder;
	METALLIC = mix(mix(finish.y * (1.0 - 0.82 * coated), 0.64, alloy), 0.83, bare);
	AO = smoothstep(0.04, 0.54, panel.r) * (1.0 - 0.27 * edge) * shelter * shelter;
	AO_LIGHT_AFFECT = 0.78;
	vec2 camber = 0.098 * vec2(panel.g - 0.6, panel.r - 0.85) + 0.064 * (vec2(polish, dust) - 0.5);
	vec2 normal = bump * (0.48 + 0.36 * detail + 0.56 * lip) + (0.71 * patina + 0.92 * bare) * tooth + camber;
	normal.x += 0.12 * alloy * mill_line;
	NORMAL_MAP = vec3(0.5 + 0.5 * normal, 1.0);
}
