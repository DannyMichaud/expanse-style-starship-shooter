// Each moving piece can have several exposed faces. A surface can also
// hold unrelated sections. Match triangles to faces before clipping.
#ifndef HAS_BATTLE_NOW
global uniform float battle_now;
#endif
uniform sampler2D seam_profiles : filter_linear, repeat_disable;
uniform int seam_count;
uniform vec4 seam_frames[48]; // centre/depth, u/band, v/start, normal/rate
uniform vec2 face_vertices[12];
uniform vec2 section_vertices;
uniform int cover_bits;
varying vec3 seam_point;
varying flat int seam_bits;

float shear_progress(int index) {
	return clamp((battle_now - seam_frames[index + 2].w) * seam_frames[index + 3].w, 0.0, 1.0);
}

int shear_vertex(inout vec3 vertex, int id) {
	vec3 original_position = vertex;
	bool common_range = float(id) >= section_vertices.x && float(id) < section_vertices.y;
	int bits = 0;
	if (cover_bits != 0) {
		if (!common_range) {
			vertex = vec3(0.0);
			return bits;
		}
		bits = cover_bits;
		for (int i = 0; i < seam_count; i++) {
			if ((cover_bits & (1 << i)) != 0) {
				int index = 4 * i;
				vec4 center = seam_frames[index];
				vec3 n = seam_frames[index + 3].xyz;
				float inward = clamp(1.0 + dot(original_position - center.xyz, n) / center.w, 0.0, 1.0);
				float buckle = smoothstep(0.01, 0.77, shear_progress(index)) * inward * inward;
				vertex -= n * (center.w * 0.22 * buckle);
			}
		}
	} else if (common_range) {
		bits = (1 << seam_count) - 1;
	} else {
		for (int i = 0; i < seam_count; i++) {
			if (float(id) >= face_vertices[i].x && float(id) < face_vertices[i].y) {
				bits |= 1 << i;
			}
		}
	}
	return bits;
}

// Reveal the curled edges just underneath the receding lip. Measuring
// from the same joint frame works on both axial breaks and side mounts.
float shear_lip() {
	bool hidden = false;
	float lip = 0.0;
	for (int i = 0; i < seam_count; i++) {
		if ((seam_bits & (1 << i)) == 0) {
			continue;
		}
		int index = i * 4;
		vec4 center = seam_frames[index];
		vec4 u = seam_frames[index + 1];
		vec4 v = seam_frames[index + 2];
		vec3 q = seam_point - center.xyz;
		vec2 uv = vec2(dot(q, u.xyz), dot(q, v.xyz));
		float z = -dot(q, seam_frames[index + 3].xyz);
		float near_edge = -0.26 * center.w;
		if (max(abs(uv.x), abs(uv.y)) > 1.0 || z < near_edge) {
			continue;
		}
		vec2 st = uv * 0.5 + 0.5;
		// Keep bilinear taps inside the row of this face's depth map.
		float pad = 0.5 / float(textureSize(seam_profiles, 0).x);
		st.y = (float(i) + clamp(st.y, pad, 1.0 - pad)) / float(seam_count);
		vec2 profile = textureLod(seam_profiles, st, 0.0).rg;
		float reach = profile.x + u.w;
		if (z >= reach) {
			continue;
		}
		float age = shear_progress(index);
		float front = smoothstep(0.0, profile.y, age);
		float gap = z - mix(near_edge, reach, front);
		// Where cuts overlap, the first to arrive opens the skin.
		if (gap <= 0.0 || front >= 1.0) {
			hidden = false;
			break;
		}
		if (cover_bits == 0) {
			hidden = hidden || gap > (0.69 * center.w + 0.26 * u.w) * smoothstep(0.01, 0.61, front);
		} else {
			hidden = true;
			float heat = (1.0 - smoothstep(0.0, 0.14 * center.w, gap)) * smoothstep(0.0, 0.16, age);
			lip = max(lip, heat * (1.0 - age));
		}
	}
	if ((cover_bits != 0) != hidden) {
		discard;
	}
	return lip;
}
