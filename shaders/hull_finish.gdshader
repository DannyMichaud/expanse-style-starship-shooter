shader_type spatial;
#include "res://shaders/hull_visibility.gdshaderinc"
// Project onto each facet in metres. A shared atlas carries the seams and
// relief. Separate scales keep finish, wear and individual scratches apart.
uniform sampler2D plates : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D strakes : filter_linear_mipmap_anisotropic, repeat_enable;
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
	int packed_bend = panel_depth > 0.99 ? int(UV.y + 0.5) : 0;
	if (panel_depth < 0.05 && UV.y > 1.5) {
		packed_bend = int(UV.y + 0.5) - 2;
	}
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
	float fitting = float(panel_depth < 0.05);
	float alloy = max(float(stock_id == 2.0), fitting);
	float enamel = float(stock_id == 3.0 || marking);
	vec3 paint = vertex_paint ? COLOR.rgb : base.rgb;
	// Keep pale coatings below the shoulder of the camera response.
	// Recover a linear luminance estimate on the compatibility renderer.
	vec3 pigment = OUTPUT_IS_SRGB ? paint*paint : paint;
	float pale = smoothstep(0.095, 0.42, dot(pigment, vec3(0.26, 0.67, 0.07)));
	vec4 atlas = textureGrad(plates, uv, dx, dy);
	vec3 panel = atlas.rgb;
	// The generated relief stores forward differences. Its downwards
	// image axis runs opposite the positive second tangent of the hull.
	// Center the slopes on the lip rather than the preceding texel.
	vec2 relief_uv = uv - vec2(0.5 / 1024.0);
	vec2 bump = (textureGrad(relief, relief_uv, dx, dy).xy - 0.5) * vec2(2.0, -2.0);
	// Keep the lip fixed while looking into a narrow recess. Bound the
	// offset at grazing angles so the opposite wall closes off the slot.
	float close = 1.0 - smoothstep(0.36, 1.35, pixel);
	if (close > 0.0 && plating > 0.6) {
		vec2 sight = vec2(dot(VIEW, TANGENT), dot(VIEW, BINORMAL)) / max(dot(VIEW, NORMAL), 0.45);
		float valley = 1.0 - smoothstep(0.11, 0.59, panel.r);
		vec2 offset = (orient * sight) * (1.06 / 1024.0) * valley;
		vec2 floor_uv = uv - offset;
		vec3 floor_panel = textureGrad(plates, floor_uv, dx, dy).rgb;
		vec2 wall = (textureGrad(relief, relief_uv - offset, dx, dy).xy - 0.5) * vec2(2.0, -2.0);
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
	// Offset each projection with the omitted axis. A fixed diagonal
	// projection stretches to long streaks on hulls with near-parallel
	// facets. Using the surface normal for the offset warps curved pipes.
	float depth = n.z > max(n.x, n.y) ? point.z : (n.x > n.y ? point.x : point.y);
	vec2 stock_uv = side + depth * vec2(0.24, -0.19);
	// Paint lots vary on a much broader scale than tool marks.
	// A longer, skewed sample avoids a regular grid on the larger hulls.
	float dust = texture(grain, mat2(vec2(0.013,0.006),vec2(-0.006,0.013))*stock_uv).r;
	float pits = texture(grain, stock_uv * 3.84).r;
	float polish = texture(grain, stock_uv * vec2(0.65, 0.29)).r;
	float marks = texture(abrasion, stock_uv * 0.29).r;
	float scoring = texture(abrasion, stock_uv.yx * vec2(-0.19, 0.25)).r;
	float scratch = max(marks, scoring * 0.76);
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
	// Recently refinished sheets have less build-up at the perimeter.
	float handling = atlas.a * plating * relief_scale * (0.54 + 0.45 * smoothstep(0.38, 0.74, panel.g));
	// The individual sheets belong to a much larger run of stock. As
	// their seams disappear, hand off to continuous variation in the
	// finish instead of leaving a checkerboard of averaged panel colors.
	float distance_fade = smoothstep(1.8, 7.0, pixel);
	panel.r = mix(panel.r, 0.85, 0.56 * distance_fade * plating);
	panel.g = mix(panel.g, 0.6, 0.35 * distance_fade * plating);
	// Register the outer armor to the ship axes, including across the
	// stenciled legends. Keep this layer stationary as fine seams fade.
	// The broad returns on capital ships wrap the plating stock over
	// their edges. Leave machined fittings and small craft alone.
	// Use the radius from the spine, not the visibility map's bounds.
	// A section keeps its plating after it loses that map on separation.
	float outrigger = smoothstep(7.5, 17.0, length(point.xy));
	float return_stock = float(shell) * (1.0 - alloy) * outrigger;
	float bay_weight = max(plating, 0.52 * return_stock) * max(outrigger, smoothstep(9.0, 29.0, abs(depth)))
		* (1.0 - smoothstep(68.0, 164.0, pixel));
	float bay_gloss = 0.0;
	vec2 bay_slope = vec2(0.0);
	if (bay_weight > 0.0) {
		vec2 span = vec2(62.0, 88.0);
		vec2 bay = side / span + (depth < 0.0 ? vec2(0.26, 0.57) : vec2(0.74, 0.11));
		// Stagger the next roll of sheet stock along the ship.
		// A fixed offset at each longitudinal seam breaks repeated
		// highlights on parallel decks and mirrored drive pods.
		float strip = floor(bay.x);
		bay.y += fract(strip * (0.61803 + 0.0613 * strip));
		mat2 to_bay = transpose(orient) * finish.z;
		vec4 stock = textureGrad(strakes, bay, (to_bay * dx) / span, (to_bay * dy) / span);
		bay_gloss = bay_weight * (stock.a - 0.47);
		bay_slope = bay_weight * (stock.rg * 2.0 - 1.0);
		// Let the coarse seams replace the fine ones as soon as the
		// latter start to alias, especially on newly installed sheets.
		float united = bay_weight * mix(0.41, 0.83, stock.a) * mix(0.25, 1.0, smoothstep(1.0, 5.0, pixel));
		panel.r = mix(panel.r, 0.85, united);
		bump *= 1.0 - united;
		// Hold a fine line below the rolled edge of each overlap.
		float step_off = 1.0 - smoothstep(0.2, 0.61, stock.b);
		float tone = (stock.b - 0.752) * (1.53 + 0.55 * dust) - 0.24 * step_off;
		panel.r *= 1.0 + bay_weight * max(tone, -0.94) * (OUTPUT_IS_SRGB ? 0.55 : 1.0);
		handling += 0.76 * length(bay_slope);
	}
	// The housings come from a finer stock than the armor sheets.
	// Keep the coordinates independent of mip-filtered plate values.
	vec2 mill = stock_uv * vec2(0.186, 0.171);
	mill += (1.0 - plating) * (vec2(0.36, 0.28) + 0.42 * mill);
	vec3 sheet = texture(coating, mill).rgb;
	// Sample a second, rotated run of stock in metre coordinates.
	// Where it crosses a flaw in the first, the primer shows through.
	vec2 overprint = mat2(vec2(0.065,0.038),vec2(-0.038,0.065)) * stock_uv;
	vec3 wash = texture(coating, overprint + vec2(0.52, 0.11)).rgb;
	float sheen = texture(scuff, mill).r - 0.284;
	vec2 tooth = (texture(rolled, mill).xy - 0.5) * vec2(2.0, -2.0);
	float chips = smoothstep(0.231, 0.45, sheet.r + 0.43 * (wash.r - 0.16) + 0.08 * (dust - 0.5));
	float wear = smoothstep(0.42, 0.76, pits + 0.44 * (dust - 0.5));
	// Wide rub marks and clusters of small surface defects. Keep them
	// fixed in hull space so they continue through the painted legends.
	float rub = texture(grain, stock_uv * 0.174).r;
	float rub_zone = smoothstep(0.48, 0.72, 0.58 * rub + 0.28 * dust + 0.14 * polish);
	float chipping = smoothstep(0.63, 0.81, pits + 0.27 * (polish - 0.5) + 0.17 * (rub_zone - 0.5));
	// The bevels between axial faces lose paint and polish first.
	// Vary in hull space so the highlights move only with the light.
	float shoulder = (1.0 - smoothstep(0.84, 0.997, max(n.z, max(n.x, n.y))))
		* smoothstep(0.35, 0.67, panel_depth) * (0.49 + 0.51 * rub);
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
		vec3 width = (0.035 + 0.122 * plating) * min(1.0, finish.z / 16.0) * (0.42 + 0.58 * bend);
		vec3 pixel_span = abs(du) + abs(dv);
		vec3 slope = bend * (1.0 - smoothstep(vec3(0.0), width + 0.54 * pixel_span, edge_distance));
		slope *= min(vec3(1.0), width / max(pixel_span, vec3(0.00001)));
		// Handling around the returns of a removable cover extends
		// several centimetres past the polished part of the fold.
		vec3 reach = bend * (1.0 - smoothstep(vec3(0.0), vec3(0.145), edge_distance));
		handling += (1.0 - plating) * detail * max(reach.x, max(reach.y, reach.z));
		vec3 gradient = (dot(du, slope) * tx + dot(dv, slope) * ty) * sign(area) / max(abs(area), 1e-10);
		NORMAL = normalize(NORMAL - gradient);
		roll = min(1.0, dot(slope, vec3(1.0)));
	}
	// Paint lifts first on pressed edges, with sparse chips on sheltered
	// faces. Keep dark ceramic panels from turning into shiny sheet metal.
	float contact = clamp(handling + 2.4 * roll + edge * 0.24, 0.0, 1.0);
	float flakes = chips * (0.075 + 0.51 * contact + 0.41 * rub_zone) * (0.1 + 0.9 * detail);
	// Most flaking reveals the dark adhesion layer. Only deeper strikes
	// and polished folds catch the sun as exposed metal.
	float scoured = chipping * contact * (0.43 + 0.57 * rub_zone) * detail;
	// Worn edges expose undercoat in linked patches as well as at
	// individual pits. Sample in metres to keep the wear in place.
	float worn = smoothstep(0.62, 0.735, 0.37 * polish + 0.26 * rub + 0.37 * pits);
	scoured = max(scoured, worn * (0.14 + 0.86 * contact) * relief_scale);
	vec3 primer = OUTPUT_IS_SRGB ? vec3(0.15, 0.155, 0.17) : vec3(0.020, 0.021, 0.024);
	paint = mix(paint, primer, max(scoured, flakes));
	float bare = clamp(flakes * (0.06 + 0.65 * contact) + (panel.b + edge * wear * 0.073
			+ scratch * (0.10 + 0.44 * rub_zone + 0.28 * contact)) * detail + lip * 0.023
			+ 0.29 * scoured * scoured + roll * (0.012 + 0.33 * rub_zone), 0.0, 1.0) * (1.0 - 0.76 * ceramic);
	vec3 steel = OUTPUT_IS_SRGB ? vec3(0.59, 0.62, 0.65) : vec3(0.30, 0.34, 0.38);
	float age = 0.52 * dust + 0.39 * polish + 0.09 * pits;
	float shelter = sky_access(point, face_normal);
	// Older, matte sheets carry a cooler grey primer. Weathering is
	// heaviest under projecting ledges and along the forward overlap.
	float weathered = clamp(0.51 * bay_weight - 1.25 * bay_gloss, 0.0, 1.0);
	paint *= mix(vec3(1.0), vec3(0.34, 0.41, 0.52), weathered * (0.79 + 0.26 * dust));
	// Residue collects on the lips of deep seams. Keep the broader
	// irregular discolouration after the lip is too fine to resolve.
	float residue = smoothstep(0.33, 0.71, 0.38 * dust + 0.36 * polish + 0.26 * pits);
	float stain = 0.11 * smoothstep(0.51, 0.74, age);
	stain += (0.42 + 0.53 * rub_zone) * (1.0 - shelter);
	stain += (0.21 + 0.79 * residue) * contact * (1.0 - 0.68 * rub_zone);
	stain = clamp(stain, 0.0, 1.0);
	paint *= mix(vec3(1.0), vec3(0.36, 0.32, 0.30), stain);
	// Temper colours on the hotter refractory nozzle liners.
	if (heat_treated) {
		float hue = sin(point.z * 2.6 + 4.1 * dust + polish);
		paint *= mix(vec3(0.68, 0.84, 1.22), vec3(1.28, 0.81, 0.54), 0.5 + 0.5 * hue);
	}
	// Move most scanned variation to gloss and slope. Separate stock lots
	// by panel, keeping the face of each sheet relatively even in sunlight.
	float patina = 1.0 - 0.10 * enamel - 0.28 * ceramic - 0.18 * alloy;
	// Scattered deposits build up at the lee edge of a joint. Avoid
	// stretching noise into parallel stripes across an entire return.
	float trace = texture(grain, stock_uv * vec2(0.59, 0.34)).r;
	float deposit = smoothstep(0.43, 0.71, 0.68 * trace + 0.32 * dust)
		* (0.036 + 0.53 * contact + 0.09 * weathered);
	float binder = mix(0.20, 0.68, relief_scale) * (sheet.g - 0.244);
	binder += clamp(0.48 * (wash.g - 0.244), -0.047, 0.043) + 0.09 * (age - 0.5);
	float value = 1.0 + patina * clamp(1.52 * binder - deposit, -0.50, 0.24);
	// Uneven powdering near the edges of previously refinished panels.
	value -= enamel * (0.026 + 0.16 * wear * contact);
	// Resolve the fine sprayed texture in gloss and slope. Directional
	// tool marks instead of spray on machined hardware.
	float mill_line = texture(grain, stock_uv * mix(vec2(8.6), vec2(5.9, 0.42), alloy)).r - 0.5;
	value += 0.12 * mill_line * alloy;
	value += (1.0 - alloy) * mill_line * (0.08 + 0.22 * contact) * detail;
	// Thin stencil paint flakes at the edges of the joint and wears
	// through to primer around sockets. Finer chips fade with distance.
	if (marking) {
		float lost = clamp(0.23 + 0.34 * rub_zone + 0.63 * edge + 0.47 * (1.0 - panel.r)
			+ detail * (0.69 * chipping + 0.77 * scratch + flakes), 0.0, 1.0);
		paint = mix(paint, primer, lost);
	}
	vec3 temper = mix(vec3(1.0), vec3(0.87, 0.98, 1.11), ceramic * 0.65);
	float brightness = marking ? 0.72 : 0.85 - 0.40 * pale - 0.28 * enamel;
	// A fresh sheet keeps a tighter, less oxidized binder. The sheen
	// remains visible even once the individual tool marks disappear.
	brightness *= 1.0 + 0.37 * bay_gloss - 0.085 * weathered;
	temper *= (OUTPUT_IS_SRGB ? sqrt(brightness) : brightness)
		* mix(vec3(1.0), vec3(1.0, 0.93, 0.83), residue * patina);
	// Desaturate the faded binder first, then scrub down to exposed
	// primer. Strong safety pigments show this most on small craft.
	float bleach = (0.025 + 0.24 * worn + 0.21 * contact) * (0.42 + 0.58 * relief_scale);
	paint = mix(paint, vec3(dot(paint, vec3(0.26, 0.67, 0.07))), bleach * patina);
	paint *= 0.94 - 0.39 * (1.0 - shelter) - 0.13 * contact;
	// Leave heat tint on the refractory liner. Machined steel has
	// lighter, cooler polished faces and dark oxide in the tool marks.
	float polish_line = clamp(0.39 + 0.57*(polish-0.5) + 0.21*mill_line + 0.43*roll, 0.0, 1.0);
	float raw = heat_treated ? 0.0 : fitting;
	vec3 surface = paint * temper * panel.r * value;
	surface = mix(surface,steel*vec3(0.86,0.95,1.04)*(0.29+0.62*polish_line)*(1.0-0.71*stain),raw);
	ALBEDO = mix(surface, steel, bare);
	// The coating scatters light in a broad lobe. Keep a separate
	// smoother response for exposed alloy and freshly replaced pieces.
	float coated = smoothstep(0.04, 0.45, panel_depth) * (1.0 - bare) * (1.0 - alloy);
	float satin = mix(0.22 + finish.x * 0.42, 0.48, enamel);
	satin = mix(satin, 0.73, ceramic);
	satin = mix(satin, 0.48 - 0.17 * polish_line, alloy);
	float rough = 0.13 * deposit + satin * (0.50 + panel.g * 0.80)
		+ (0.94 * sheen + 0.17 * (0.5 - polish)) * patina;
	rough -= bay_gloss * (0.53 - 0.22 * ceramic);
	rough += detail * (0.14 * mill_line - 0.23 * scratch);
	// Rolled panels have shallow waves between the ribs. Resolve the
	// slopes up close and broaden their reflection at grazing incidence.
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float unresolved = (1.0 - facing) * (1.0 - facing) * (1.0 - 0.67 * detail);
	ROUGHNESS = clamp(rough - 0.12 * bare + 0.12 * stain + 0.095 * (0.5 - rub_zone) + 0.039 * (1.0 - detail)
		+ 0.12 * unresolved - 0.18 * lip - 0.08 * shoulder - 0.085 * roll, 0.255 + 0.14 * coated + 0.053 * unresolved, 0.92);
	SPECULAR = mix(0.5, 0.355 + 0.042 * enamel - 0.085 * ceramic, coated) + 0.07 * shoulder;
	METALLIC = mix(mix(finish.y * (1.0 - 0.82 * coated), 0.72 + raw * 0.17, alloy), 0.90, bare);
	AO = smoothstep(0.04, 0.54, panel.r) * (1.0 - 0.27 * edge) * shelter * mix(0.36, 1.0, shelter);
	AO_LIGHT_AFFECT = 0.78;
	vec2 camber = 0.144 * vec2(panel.g - 0.6, panel.r - 0.85)
		+ (0.048 + 0.018*alloy) * (vec2(polish, dust) - 0.5);
	vec2 normal = bump * (0.54 + 0.48 * detail + 0.56 * lip) + (0.71 * patina + 0.92 * bare) * tooth + camber;
	normal += 1.12 * bay_slope;
	normal.x += 0.072 * alloy * mill_line;
	normal += vec2(mill_line, pits - 0.5) * detail * (1.0 - alloy) * (0.045 + 0.16 * scoured);
	// The real hexagonal fittings have a recessed drive and a polished
	// rim. Round over the edge and let the socket close up at distance.
	if (panel_depth < 0.05 && UV.y < 1.5 && UV.x < -0.5) {
		vec2 local = UV + vec2(2.0, 0.0);
		float radius = length(local);
		float rim = smoothstep(0.81, 0.96, radius);
		float seat = smoothstep(0.52, 0.89, radius);
		ALBEDO *= vec3(0.26, 0.23, 0.21) * (0.37 + 0.91 * seat + wear + 1.8 * rim);
		ROUGHNESS = 0.53 - 0.2 * rim + 0.16 * (pits - 0.5);
		AO *= 0.25 + 0.75 * seat;
		normal += local * (0.62 * rim - 0.48 * (1.0 - seat)) * detail;
	} else if (panel_depth < 0.05 && UV.y < 1.5 && UV.x > 0.5) {
		vec2 local = UV - vec2(2.0, 0.0);
		float radius = length(local);
		float drive = max(abs(local.y), dot(abs(local), vec2(0.866, 0.5)));
		float aa = clamp(0.14 * pixel, 0.045, 0.33);
		float well = 1.0 - smoothstep(0.34 - aa, 0.34 + aa, drive);
		float rim = smoothstep(0.62 - aa, 0.91 + aa, radius);
		ALBEDO *= mix(vec3(0.42 + 0.63 * rim + 0.46 * wear), vec3(0.042), well);
		ROUGHNESS = 0.42 + 0.19 * well - 0.13 * rim + 0.11 * (pits - 0.5);
		AO *= 1.0 - well * 0.84;
		normal += local * (0.65 * rim - 6.0 * well * (1.0 - well)) * detail;
	}
	NORMAL_MAP = vec3(0.5 + 0.5 * normal, 1.0);
}
