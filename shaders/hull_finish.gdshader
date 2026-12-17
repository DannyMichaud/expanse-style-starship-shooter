shader_type spatial;
#include "res://shaders/hull_visibility.gdshaderinc"
#include "res://shaders/hull_dents.gdshaderinc"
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
varying vec3 corner_weight;
varying flat vec3 bend;

#ifdef PIERCED_HULL
// Bounded to the newest four supported holes on this particular ship.
// Centre and squared radius are both in the ship's local frame.
uniform vec4 apertures[4];
#endif

#ifdef SHEARING_SKIN
#include "res://shaders/shearing_skin.gdshaderinc"
#endif

void vertex() {
	point = VERTEX;
	face_normal = NORMAL;
	apply_hull_dents_vertex(VERTEX);
	// One altitude per corner and three slopes packed by ShipBuilder.
	// Other materials use this shader without the rolled armor profile.
	int packed_bend = panel_depth > 0.99 && UV.y > 0.0 ? int(UV.y + 0.5) : 0;
	if (panel_depth < 0.05 && UV.y > 1.5) {
		packed_bend = int(UV.y + 0.5) - 2;
	}
	bend = vec3(float(packed_bend & 15), float((packed_bend >> 4) & 15), float((packed_bend >> 8) & 15)) / 15.0;
	corner_weight = vec3(0.0);
	corner_weight[VERTEX_ID % 3] = 1.0;
	edge_distance = corner_weight * UV.x;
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
#ifdef SHEARING_SKIN
	seam_point = point;
	seam_bits = shear_vertex(VERTEX, VERTEX_ID);
#endif
}

// A carbon-ceramic facing is retained by a shallow lip around its bed.
// Positions are in the local frame stamped on the four triangles of a
// single tile. Filter the gasket and anchor seats down to subpixel size.
void ceramic_facing(vec2 stamp, float footprint, float dust, float polish,
		inout vec3 panel, inout vec2 bump, inout float handling) {
	float lot = floor(stamp.x / 8.0 + 0.5);
	vec2 p = stamp - vec2(lot * 8.0, -8.0);
	float age = fract(lot * 0.618 + 0.24);
	float width = max(0.008, footprint);
	vec2 q = abs(p);
	vec2 dist = vec2(1.98 - q.x, (3.30 - q.x - q.y) * 0.707107);
	float d = min(dist.x, dist.y);
	vec2 edge_dir = sign(p) * (dist.x < dist.y ? vec2(1.0, 0.0) : vec2(0.707107));
	float bevel = (1.0 - smoothstep(0.0, 0.092 + width, d)) * min(1.0, 0.14 / width);
	float joint = (1.0 - smoothstep(0.008, 0.044 + width, abs(d - 0.17))) * min(1.0, 0.082 / width);
	// Replacement faces come in two or three smaller segments. One
	// side of the joint can be newer than the rest of the module.
	float split = mod(lot, 4.0);
	float offset = 0.55 * (fract(lot * 0.413) * 2.0 - 1.0);
	float along = split < 2.0 ? p.y - offset : q.y - 1.29;
	float seam = (1.0 - smoothstep(0.006, 0.037 + width, abs(along))) * min(1.0, 0.066 / width);
	seam *= step(0.5, split) * smoothstep(0.10, 0.18, d);
	vec2 seat = q - vec2(1.44, 0.92);
	float r = length(seat);
	float anchor = (1.0 - smoothstep(0.036, 0.092 + width, r)) * min(1.0, 0.12 / width);
	float head = (1.0 - smoothstep(0.017, 0.052 + width, r)) * min(1.0, 0.054 / width);
	float replaced = smoothstep(-width, width, along) * step(0.5, split);
	// A different batch of facing on the outer leaves. Narrow straps
	// at the splices have a punched through-slot for removal.
	float strap = step(2.5, split) * (1.0 - smoothstep(0.06, 0.12 + width, abs(along)))
		* smoothstep(0.28, 0.56, d) * min(1.0, 0.21 / width);
	float slot = (1.0 - smoothstep(0.02, 0.048 + width, length(vec2(max(q.x - 0.16, 0.0), along))))
		* min(1.0, 0.072 / width);
	float surface = 0.32 + 0.42 * age + 0.23 * (dust - 0.5);
	surface = mix(surface, 0.24 + 0.47 * (1.0 - age), replaced * 0.81);
	surface = mix(surface, 0.34 + 0.27 * polish, strap);
	float groove = joint * (0.28 + 0.16 * age) + (1.0 - strap) * seam * 0.52;
	panel.r = surface * (1.0 - groove) * (1.0 - 0.69 * anchor) * (1.0 - 0.86 * slot * strap);
	panel.g = 0.4 + 0.34 * age + 0.1 * replaced - 0.08 * strap;
	panel.b = 0.10 * bevel * polish + 0.46 * head + 0.17 * strap;
	handling += 0.5 * (anchor + seam + joint) + 0.18 * bevel;
	bump = edge_dir * (0.54 * bevel - 0.24 * joint * sign(d - 0.17));
	bump.y -= 0.22 * seam * sign(along) * (split < 2.0 ? 1.0 : sign(p.y));
	bump += seat * (4.0 * head - 2.3 * anchor);
}


void fragment() {
#ifdef SHEARING_SKIN
	float hot_lip = shear_lip();
#endif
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
	// The frame rails and molded ceramic bosses share one stock code.
	// Recover the true width of long, narrow faces from the three
	// corner altitudes. This remains stable as a girder turns end-on.
	float brace = 0.0;
	float flange = 0.0;
	float sheet_face = 1.0 - ceramic;
	if ((ceramic + fitting) > 0.0 && any(greaterThan(bend, vec3(0.0)))) {
		vec3 height = abs(edge_distance) / max(abs(corner_weight), vec3(0.00001));
		float width = min(height.x, min(height.y, height.z));
		float run = max(height.x, max(height.y, height.z));
		// Long sheet runs have a seam network behind the smaller tiles.
		sheet_face = smoothstep(6.5, 10.0, run) * smoothstep(2.5, 5.0, width);
		// A rolled channel has two square folds. Across both triangles
		// measure distance to the long fold, ignoring the diagonal.
		vec3 square = step(vec3(0.92), bend);
		// The smaller engine supports are made from the same profile.
		float channel = mix(1.0, 0.24, fitting);
		vec3 edge_mask = square * step(height, vec3(2.0 * channel));
		brace = step(1.5, dot(square, vec3(1.0))) * smoothstep(6.0, 8.6, run / channel)
			* (1.0 - smoothstep(1.35, 1.95, width / channel));
		float across = dot(edge_mask, edge_distance) / max(dot(edge_mask, height), 0.00001);
		float resolved = smoothstep(1.2, 5.0, width * 1024.0 / (finish.z * max(pixel, 0.001)));
		flange = brace * mix(0.34, smoothstep(0.45, 0.79, abs(2.0 * across - 1.0)), resolved);
	}
	// A straight run of plate is interrupted by the rolled return,
	// end casting or pressed cover at its boundary. Keep these tests in
	// hull space so a change of view cannot move or rotate the seams.
	float curved = step(0.00003, length(fwidth(face_normal)));
	float axial = smoothstep(0.81, 0.988, max(n.x, n.y));
	float sheet_stock = plating * sheet_face * (1.0 - curved) * (1.0 - fitting);
	float fairing = float(!vertex_paint && finish.z < 5.0);
	plating = sheet_stock * (0.42 + 0.58 * axial) * (1.0 - 0.36 * alloy)
		* (1.0 - 0.17 * enamel) * (1.0 - 0.81 * fairing);
	ceramic *= 1.0 - brace;
	float molded = ceramic * (1.0 - sheet_face);
	alloy = max(alloy, brace);
	vec3 paint = vertex_paint ? COLOR.rgb : base.rgb;
	// Keep pale coatings below the shoulder of the camera response.
	// Recover a linear luminance estimate on the compatibility renderer.
	vec3 pigment = OUTPUT_IS_SRGB ? paint*paint : paint;
	float pale = smoothstep(0.095, 0.42, dot(pigment, vec3(0.26, 0.67, 0.07)));
	// Pale naval lacquer shows the joints between sheets very clearly.
	// Keep lettering and bare machinery independent of this finish.
	float lacquer = marking ? 0.0 : pale * (1.0 - alloy) * (1.0 - enamel) * (1.0 - ceramic);
	// Safety orange uses a high-build matte binder. Reserve the strong
	// mirror return for exposed metal and the polished lip of a joint.
	float safety = enamel * smoothstep(0.15, 0.45, pigment.r - max(pigment.g, pigment.b));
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
	// On smooth shells the dominant normal changes within a single
	// surface. Carry the wear continuously around the curve.
	vec2 rolled_uv = point.xz + vec2(0.74, -0.53) * point.y;
	stock_uv = mix(stock_uv, rolled_uv, curved);
	// Paint lots vary on a much broader scale than tool marks.
	// A longer, skewed sample avoids a regular grid on the larger hulls.
	float dust = texture(grain, mat2(vec2(0.013,0.006),vec2(-0.006,0.013))*stock_uv).r;
	dust = mix(dust, 0.5, lacquer * 0.63);
	// Along a straight rail, parallel projections repeat the same row
	// of the mill texture every few metres. Skew the wear directions
	// independently, leaving the armor seams and labels registered.
	float pits = texture(grain, mat2(vec2(3.53,1.51),vec2(-1.51,3.53))*stock_uv).r;
	float polish = texture(grain, mat2(vec2(0.62,-0.19),vec2(0.085,0.278))*stock_uv).r;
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
	// Outside the main spine, the coarse sheet pattern follows the
	// plating. A raised cover interrupts both layers of seams.
	float outrigger = smoothstep(7.5, 17.0, length(point.xy));
	float broad = max(outrigger, smoothstep(9.0, 29.0, abs(depth)));
	float outer_skin = sheet_stock * broad * (1.0 - fairing);
	float bay_weight = outer_skin * (0.31 + 0.69 * axial) * (1.0 - 0.15 * ceramic)
		* (1.0 - 0.63 * alloy) * (1.0 - 0.52 * enamel)
		* (1.0 - smoothstep(54.0, 138.0, pixel));
	if (UV.y < -4.0 && ceramic > 0.0) {
		ceramic_facing(UV, pixel * finish.z / 1024.0, dust, polish, panel, bump, handling);
	}
	float bay_gloss = 0.0;
	vec2 bay_slope = vec2(0.0);
	if (bay_weight > 0.0) {
		vec2 span = vec2(54.0, 83.0);
		vec2 bay = side / span + (depth < 0.0 ? vec2(0.26, 0.57) : vec2(0.74, 0.11));
		// The deck and sides have different starting stations.
		// Continue the side seams through any painted legends.
		bay += step(n.x, n.y) * vec2(0.41, 0.32);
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
		float tone = (stock.b - 0.752) * (1.19 + 0.38 * dust + 0.89 * lacquer) - 0.25 * step_off;
		panel.r *= 1.0 + bay_weight * max(tone, -0.94) * (OUTPUT_IS_SRGB ? 0.55 : 1.0);
		handling += 0.76 * length(bay_slope);
	}
	// The housings come from a finer stock than the armor sheets.
	// Keep the coordinates independent of mip-filtered plate values.
	vec2 mill = mat2(vec2(0.183,0.034),vec2(-0.031,0.168))*stock_uv;
	mill += (1.0 - plating) * (vec2(0.36, 0.28) + 0.42 * mill);
	vec3 sheet = texture(coating, mill).rgb;
	// Sample a second, rotated run of stock in metre coordinates.
	// Where it crosses a flaw in the first, the primer shows through.
	vec2 overprint = mat2(vec2(0.065,0.038),vec2(-0.038,0.065)) * stock_uv;
	vec3 wash = texture(coating, overprint + vec2(0.52, 0.11)).rgb;
	float sheen = texture(scuff, mill).r - 0.284;
	vec2 tooth = (texture(rolled, mill).xy - 0.5) * vec2(2.0, -2.0);
	// The scanned sheet carries two long scores. Interrupt them on
	// cast returns and rough ceramic where the mill grain is absent.
	float cast_surface = max(molded, curved);
	float rolled_weight = 1.0 - 0.83 * cast_surface;
	float chips = smoothstep(0.231, 0.45, sheet.r + 0.43 * (wash.r - 0.16) + 0.08 * (dust - 0.5));
	chips *= rolled_weight;
	float wear = smoothstep(0.42, 0.76, pits + 0.44 * (dust - 0.5));
	// Wide rub marks and clusters of small surface defects. Keep them
	// fixed in hull space so they continue through the painted legends.
	float rub = texture(grain, mat2(vec2(0.148,-0.091),vec2(0.091,0.148))*stock_uv).r;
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
		vec3 width = (0.035 + 0.122 * plating + 0.052 * brace + 0.091 * molded) * min(1.0, finish.z / 16.0) * (0.42 + 0.58 * bend);
		vec3 pixel_span = abs(du) + abs(dv);
		vec3 slope = bend * (1.0 - smoothstep(vec3(0.0), width + 0.54 * pixel_span, edge_distance));
		slope *= min(vec3(1.0), width / max(pixel_span, vec3(0.00001)));
		// Handling around the returns of a removable cover extends
		// several centimetres past the polished part of the fold.
		vec3 reach = bend * (1.0 - smoothstep(vec3(0.0), vec3(0.145 + 0.27 * molded), edge_distance));
		handling += (1.0 - plating) * detail * max(reach.x, max(reach.y, reach.z));
		vec3 gradient = (dot(du, slope) * tx + dot(dv, slope) * ty) * sign(area) / max(abs(area), 1e-10);
		NORMAL = normalize(NORMAL - gradient);
		roll = min(1.0, dot(slope, vec3(1.0)));
	}
	// Paint lifts first on pressed edges, with sparse chips on sheltered
	// faces. Keep dark ceramic panels from turning into shiny sheet metal.
	// Break up a continuous bright outline into short spans where the
	// exposed ridge has actually been rubbed through.
	float rubbed = smoothstep(0.37, 0.66, 0.63 * rub + 0.25 * dust + 0.12 * polish);
	float contact = clamp(handling + 1.7 * roll + edge * 0.24, 0.0, 1.0) * (0.11 + 0.89 * rubbed);
	float flakes = chips * (0.036 + 0.58 * contact + 0.33 * rub_zone) * (0.1 + 0.9 * detail);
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
			+ scratch * (0.045 + 0.44 * rub_zone + 0.38 * contact)) * detail + lip * 0.023
			+ 0.38 * scoured * scoured + roll * (0.37 * rub_zone), 0.0, 1.0) * (1.0 - 0.76 * ceramic);
	vec3 steel = OUTPUT_IS_SRGB ? vec3(0.59, 0.62, 0.65) : vec3(0.30, 0.34, 0.38);
	// Use the color difference in the coating scan to find the patches
	// where the top coat has thinned, independently of overall brightness.
	float rubbed_paint = smoothstep(0.028, 0.088, sheet.r - sheet.b + 0.14 + 0.09 * (rub - 0.5)) * rolled_weight;
	float age = 0.52 * dust + 0.39 * polish + 0.09 * pits;
	float exposure = smoothstep(0.32, 0.72, 0.42 * dust + 0.43 * rub + 0.15 * polish);
	float shelter = sky_access(point, face_normal);
	// Older, matte sheets carry a cooler grey primer. Weathering is
	// heaviest under projecting ledges and along the forward overlap.
	// The same maintenance interval spans neighbouring sheets.
	// Keep their paint close in value even when their gloss differs.
	float weathered = clamp(outer_skin * (0.52 + 0.09 * dust) - 0.79 * bay_gloss, 0.0, 1.0);
	// Reserve clean, bright paint for exposed crowns. The shadow of
	// an overlap traps residue even under direct frontal lighting.
	float trapped = 1.0 - smoothstep(0.40, 1.0, shelter);
	paint *= mix(vec3(1.0), vec3(0.34, 0.41, 0.52), weathered * (0.86 + 0.12 * dust));
	// Residue collects on the lips of deep seams. Keep the broader
	// irregular discolouration after the lip is too fine to resolve.
	float residue = smoothstep(0.33, 0.71, 0.38 * dust + 0.36 * polish + 0.26 * pits);
	float stain = 0.074 * smoothstep(0.51, 0.74, age);
	stain += (0.19 - 0.13 * enamel) * rubbed_paint * exposure * relief_scale;
	stain += (0.52 + 0.47 * rub_zone) * trapped;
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
	float patina = 1.0 - 0.49 * enamel - 0.28 * ceramic - 0.18 * alloy;
	// Scattered deposits build up at the lee edge of a joint. Avoid
	// stretching noise into parallel stripes across an entire return.
	float trace = texture(grain, stock_uv * vec2(0.59, 0.34)).r;
	float deposit = smoothstep(0.42, 0.69, 0.68 * trace + 0.32 * dust)
		* (0.049 + 0.57 * contact + 0.11 * weathered);
	float binder = mix(0.20, 0.68, relief_scale) * (sheet.g - 0.244) * rolled_weight;
	binder += clamp(0.48 * (wash.g - 0.244), -0.047, 0.043) + 0.09 * (age - 0.5);
	float value = 1.0 + patina * clamp(1.8 * binder - deposit, -0.53, 0.28);
	// Pressure cycling polishes exposed lips. The sheltered recess
	// beneath a molded return retains more of its original dark binder.
	float oxide = smoothstep(0.19, 0.31, wash.g + 0.22 * (dust - 0.5));
	value *= 1.0 + molded * (0.31 * (oxide - 0.5) - 0.07 * shoulder + 0.58 * roll);
	// Adjacent lots of safety enamel differ in age and pigment. Keep
	// the worn binder warmer and darker than its freshly abraded coat.
	float binder_age = smoothstep(0.39, 0.8, panel.g + 0.24 * (oxide - 0.5));
	value *= 1.0 - (0.14 * binder_age + 0.08 * exposure + 0.04) * (1.0 - enamel) * (1.0 - alloy);
	// A formed edge carries less of the colored top coat. Keep its
	// dark ground visible where a frontal reflection would flatten it.
	value *= 1.0 - (0.12 + safety * 0.21) * shoulder * (1.0 - alloy);
	paint *= mix(vec3(1.0), vec3(0.84, 0.58, 0.46), safety * binder_age);
	value *= 1.0 - safety * (0.049 + 0.22 * exposure + 0.16 * rubbed_paint);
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
	float brightness = marking ? 0.72 : 0.71 - 0.39 * pale - 0.19 * enamel;
	// The ceramic is a matte facing bonded to the darker pressure shell.
	// The underside and rolled edges of each cap expose the backing.
	brightness *= 1.0 - ceramic * (0.25 + 0.08 * shoulder + 0.44 * (0.5 - dust));
	// A fresh sheet keeps a tighter, less oxidized binder. The sheen
	// remains visible even once the individual tool marks disappear.
	brightness *= 1.0 + 0.39 * bay_gloss - 0.115 * weathered;
	// A clean replacement retains a warmer, glossier binder. Older
	// stock cools towards the primer, especially at the lap.
	float renew = smoothstep(-0.12, 0.34, bay_gloss);
	temper *= mix(vec3(1.0), mix(vec3(0.62, 0.72, 0.83), vec3(1.13, 1.06, 0.98), renew), lacquer);
	brightness *= 1.0 - lacquer * (0.09 + 0.21 * contact + 0.21 * (1.0 - shelter));
	temper *= (OUTPUT_IS_SRGB ? sqrt(brightness) : brightness)
		* mix(vec3(1.0), vec3(1.0, 0.93, 0.83), residue * patina);
	// Desaturate the faded binder first, then scrub down to exposed
	// primer. Strong safety pigments show this most on small craft.
	float bleach = (0.025 + 0.24 * worn + 0.21 * contact) * (0.42 + 0.58 * relief_scale);
	bleach += safety * (0.041 + 0.071 * exposure + 0.045 * rubbed_paint);
	paint = mix(paint, vec3(dot(paint, vec3(0.26, 0.67, 0.07))), bleach * patina);
	paint *= 0.94 - 0.39 * (1.0 - shelter) - 0.13 * contact;
	// Leave heat tint on the refractory liner. Machined steel has
	// lighter, cooler polished faces and dark oxide in the tool marks.
	float polish_line = clamp(0.39 + 0.57*(polish-0.5) + 0.21*mill_line + 0.43*roll, 0.0, 1.0);
	float raw = heat_treated ? 0.0 : max(fitting, brace);
	vec3 surface = paint * temper * panel.r * value;
	vec3 machined = steel * vec3(0.85, 0.95, 1.04) * (0.19 + 0.79 * polish_line);
	machined *= 1.0 - (0.56 + 0.14 * fitting) * brace + (1.02 + 0.35 * fitting) * flange;
	surface = mix(surface, machined * (1.0 - 0.81 * stain), raw);
	ALBEDO = mix(surface, steel, bare);
	// The coating scatters light in a broad lobe. Keep a separate
	// smoother response for exposed alloy and freshly replaced pieces.
	float coated = smoothstep(0.04, 0.45, panel_depth) * (1.0 - bare) * (1.0 - alloy);
	float satin = mix(0.22 + finish.x * 0.52, 0.50 + 0.129 * safety, enamel);
	satin = mix(satin, 0.81, ceramic);
	satin -= lacquer * (0.040 + 0.11 * renew);
	satin = mix(satin, 0.46 - 0.20 * polish_line + (0.38 - 0.23 * fitting) * brace - 0.22 * flange, alloy);
	float rough = 0.13 * deposit + satin * (0.50 + panel.g * 0.80)
		+ (0.94 * sheen + 0.17 * (0.5 - polish)) * patina;
	rough -= bay_gloss * (0.64 - 0.27 * ceramic);
	rough += 0.13 * (exposure - 0.5) * coated;
	rough += detail * (0.14 * mill_line - 0.23 * scratch);
	// Rolled panels have shallow waves between the ribs. Resolve the
	// slopes up close and broaden their reflection at grazing incidence.
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float unresolved = (1.0 - facing) * (1.0 - facing) * (1.0 - 0.67 * detail);
	ROUGHNESS = clamp(rough - 0.12 * bare + 0.12 * stain + 0.095 * (0.5 - rub_zone) + 0.039 * (1.0 - detail)
		+ 0.12 * unresolved - 0.18 * lip - 0.08 * shoulder - 0.085 * roll, 0.235 + (0.17 + 0.11 * safety) * coated + 0.053 * unresolved, 0.92);
	SPECULAR = mix(0.5, 0.29 + 0.033 * enamel - 0.098 * safety - 0.106 * ceramic, coated) + 0.06 * shoulder;
	METALLIC = mix(mix(finish.y * (1.0 - 0.82 * coated), 0.68 + raw * 0.24 - (0.14 - 0.1 * fitting) * brace, alloy), 0.90, bare);
	AO = smoothstep(0.04, 0.54, panel.r) * (1.0 - 0.27 * edge) * shelter * mix(0.18, 1.0, shelter);
	AO_LIGHT_AFFECT = 0.9;
	// Fresh naval paint retains a second, tighter reflection above the
	// pigmented coat. Exposed stock and grit interrupt that reflection.
	// Coarse camera footprints integrate the glints into a wider band.
	float seal = clamp((0.68 * lacquer + 0.92 * enamel + 0.27 * coated) *
		(1.0 - stain) * (1.0 - bare) * (1.0 - 0.74 * worn) * shelter, 0.0, 1.0);
	CLEARCOAT = seal * (0.23 - 0.175 * weathered);
	CLEARCOAT_ROUGHNESS = clamp(0.55 + 0.18 * (1.0 - detail) + 0.16 * exposure
		- 0.17 * bay_gloss + 0.26 * sheen, 0.46, 0.86);
	vec2 camber = 0.144 * vec2(panel.g - 0.6, panel.r - 0.85)
		+ (0.048 + 0.018*alloy) * (vec2(polish, dust) - 0.5);
	vec2 normal = bump * (0.54 + 0.48 * detail + 0.56 * lip) + (0.71 * patina + 0.92 * bare) * tooth * rolled_weight + camber;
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
	// Fractured partitions and thrust decks carry a zero-alpha stock tag.
	// Work in metres on the original hull so the pressed returns, gaskets
	// and anchor recesses remain fixed when either half rolls away.
	if (vertex_paint && panel_depth > 0.10 && panel_depth < 0.14 && COLOR.a < 0.002) {
		vec2 grid = side / vec2(1.31, 0.78);
		grid.x += 0.5 * mod(floor(grid.y), 2.0);
		vec2 field = fract(grid) - 0.5;
		vec2 rim = (0.5 - abs(field)) * vec2(1.31, 0.78);
		float d = min(rim.x, rim.y);
		float aa = max(0.001, pixel * (6.0 / 1024.0));
		float resolve = 1.0 - smoothstep(0.038, 0.23, aa);
		float joint = (1.0 - smoothstep(0.003, 0.016 + aa, d)) * min(1.0, 0.029 / aa);
		float flange_edge = (1.0 - smoothstep(0.001, 0.012 + aa, abs(d - 0.046))) * min(1.0, 0.026 / aa);
		float bolt = length(rim - vec2(0.083, 0.078));
		float seat = (1.0 - smoothstep(0.012, 0.038 + aa, bolt)) * min(1.0, 0.052 / aa);
		float recess = (1.0 - smoothstep(0.08, 0.14 + aa, d)) * resolve;
		vec2 axis = rim.x < rim.y ? vec2(sign(field.x), 0.0) : vec2(0.0, sign(field.y));
		normal += axis * (0.39 * joint - 0.32 * flange_edge * sign(d - 0.046));
		float soot = smoothstep(0.28, 0.72, dust + 0.53 * mill_line);
		float socket = (1.0 - 0.88 * seat) * (1.0 - 0.77 * joint);
		ALBEDO *= mix(vec3(1.06, 1.12, 1.16), vec3(0.41, 0.37, 0.35), soot)
			* (1.0 - 0.34 * recess + 0.44 * flange_edge) * socket;
		AO *= socket * (1.0 - 0.41 * recess);
		METALLIC = 0.32 + 0.34 * flange_edge;
		ROUGHNESS = clamp(ROUGHNESS + 0.14 * soot - 0.23 * flange_edge, 0.35, 0.91);
	}
	apply_hull_dents_fragment(point, normalize(face_normal), mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX),
			dust, polish, OUTPUT_IS_SRGB, NORMAL, TANGENT, BINORMAL,
			ALBEDO, ROUGHNESS, METALLIC, SPECULAR, AO, CLEARCOAT, EMISSION);
	NORMAL_MAP = vec3(0.5 + 0.5 * normal, 1.0);
#ifdef SHEARING_SKIN
	ALBEDO *= 1.0 - 0.89 * hot_lip;
	EMISSION += vec3(0.49, 0.05, 0.006) * hot_lip * hot_lip * hot_lip;
#endif
}
