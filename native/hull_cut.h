// Native C++17 hull fracture & chunk triangle slicing kernels for FleetBroadphase.
// Bit-exact OpenSimplex2S 2D match with Godot 4.7 FastNoiseLite (TYPE_SIMPLEX_SMOOTH).
// Pure CPU-only functional kernels: no scene objects, RIDs, global mutable state, or
// RenderingServer calls — 100% safe for concurrent WorkerThreadPool execution.
namespace hull_cut {

constexpr Type ARR = GDEXTENSION_VARIANT_TYPE_ARRAY;
constexpr Type U8 = GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
constexpr float FAR_VAL = -1e9f;

GDExtensionPtrBuiltInMethod resize_arr;
GDExtensionPtrBuiltInMethod resize_v3;
GDExtensionPtrBuiltInMethod resize_f32;
GDExtensionPtrBuiltInMethod resize_col;
GDExtensionPtrBuiltInMethod resize_u8;
GDExtensionInterfaceArrayOperatorIndex arr_at;
GDExtensionInterfacePackedVector3ArrayOperatorIndex write_v3;
GDExtensionInterfacePackedFloat32ArrayOperatorIndex write_f32;
GDExtensionInterfacePackedColorArrayOperatorIndex write_col;
GDExtensionInterfacePackedByteArrayOperatorIndex write_u8;

static inline bool finite3(Vec v) {
	return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}

static inline int fast_floor(float f) {
	if (!std::isfinite(f) || f < -2147483520.0f || f > 2147483520.0f) throw Invalid{};
	const int i = int(f);
	return f < float(i) ? (i - 1) : i;
}

static const float GRADIENTS_2D[256] = {
	0.130526192220052f,  0.99144486137381f,   0.38268343236509f,   0.923879532511287f,  0.608761429008721f,  0.793353340291235f,  0.793353340291235f,  0.608761429008721f,
	0.923879532511287f,  0.38268343236509f,   0.99144486137381f,   0.130526192220051f,  0.99144486137381f,  -0.130526192220051f,  0.923879532511287f, -0.38268343236509f,
	0.793353340291235f, -0.60876142900872f,   0.608761429008721f, -0.793353340291235f,  0.38268343236509f,  -0.923879532511287f,  0.130526192220052f, -0.99144486137381f,
   -0.130526192220052f, -0.99144486137381f,  -0.38268343236509f,  -0.923879532511287f, -0.608761429008721f, -0.793353340291235f, -0.793353340291235f, -0.608761429008721f,
   -0.923879532511287f, -0.38268343236509f,  -0.99144486137381f,  -0.130526192220052f, -0.99144486137381f,   0.130526192220051f, -0.923879532511287f,  0.38268343236509f,
   -0.793353340291235f,  0.608761429008721f, -0.608761429008721f,  0.793353340291235f, -0.38268343236509f,   0.923879532511287f, -0.130526192220052f,  0.99144486137381f,
	0.130526192220052f,  0.99144486137381f,   0.38268343236509f,   0.923879532511287f,  0.608761429008721f,  0.793353340291235f,  0.793353340291235f,  0.608761429008721f,
	0.923879532511287f,  0.38268343236509f,   0.99144486137381f,   0.130526192220051f,  0.99144486137381f,  -0.130526192220051f,  0.923879532511287f, -0.38268343236509f,
	0.793353340291235f, -0.60876142900872f,   0.608761429008721f, -0.793353340291235f,  0.38268343236509f,  -0.923879532511287f,  0.130526192220052f, -0.99144486137381f,
   -0.130526192220052f, -0.99144486137381f,  -0.38268343236509f,  -0.923879532511287f, -0.608761429008721f, -0.793353340291235f, -0.793353340291235f, -0.608761429008721f,
   -0.923879532511287f, -0.38268343236509f,  -0.99144486137381f,  -0.130526192220052f, -0.99144486137381f,   0.130526192220051f, -0.923879532511287f,  0.38268343236509f,
   -0.793353340291235f,  0.608761429008721f, -0.608761429008721f,  0.793353340291235f, -0.38268343236509f,   0.923879532511287f, -0.130526192220052f,  0.99144486137381f,
	0.130526192220052f,  0.99144486137381f,   0.38268343236509f,   0.923879532511287f,  0.608761429008721f,  0.793353340291235f,  0.793353340291235f,  0.608761429008721f,
	0.923879532511287f,  0.38268343236509f,   0.99144486137381f,   0.130526192220051f,  0.99144486137381f,  -0.130526192220051f,  0.923879532511287f, -0.38268343236509f,
	0.793353340291235f, -0.60876142900872f,   0.608761429008721f, -0.793353340291235f,  0.38268343236509f,  -0.923879532511287f,  0.130526192220052f, -0.99144486137381f,
   -0.130526192220052f, -0.99144486137381f,  -0.38268343236509f,  -0.923879532511287f, -0.608761429008721f, -0.793353340291235f, -0.793353340291235f, -0.608761429008721f,
   -0.923879532511287f, -0.38268343236509f,  -0.99144486137381f,  -0.130526192220052f, -0.99144486137381f,   0.130526192220051f, -0.923879532511287f,  0.38268343236509f,
   -0.793353340291235f,  0.608761429008721f, -0.608761429008721f,  0.793353340291235f, -0.38268343236509f,   0.923879532511287f, -0.130526192220052f,  0.99144486137381f,
	0.130526192220052f,  0.99144486137381f,   0.38268343236509f,   0.923879532511287f,  0.608761429008721f,  0.793353340291235f,  0.793353340291235f,  0.608761429008721f,
	0.923879532511287f,  0.38268343236509f,   0.99144486137381f,   0.130526192220051f,  0.99144486137381f,  -0.130526192220051f,  0.923879532511287f, -0.38268343236509f,
	0.793353340291235f, -0.60876142900872f,   0.608761429008721f, -0.793353340291235f,  0.38268343236509f,  -0.923879532511287f,  0.130526192220052f, -0.99144486137381f,
   -0.130526192220052f, -0.99144486137381f,  -0.38268343236509f,  -0.923879532511287f, -0.608761429008721f, -0.793353340291235f, -0.793353340291235f, -0.608761429008721f,
   -0.923879532511287f, -0.38268343236509f,  -0.99144486137381f,  -0.130526192220052f, -0.99144486137381f,   0.130526192220051f, -0.923879532511287f,  0.38268343236509f,
   -0.793353340291235f,  0.608761429008721f, -0.608761429008721f,  0.793353340291235f, -0.38268343236509f,   0.923879532511287f, -0.130526192220052f,  0.99144486137381f,
	0.130526192220052f,  0.99144486137381f,   0.38268343236509f,   0.923879532511287f,  0.608761429008721f,  0.793353340291235f,  0.793353340291235f,  0.608761429008721f,
	0.923879532511287f,  0.38268343236509f,   0.99144486137381f,   0.130526192220051f,  0.99144486137381f,  -0.130526192220051f,  0.923879532511287f, -0.38268343236509f,
	0.793353340291235f, -0.60876142900872f,   0.608761429008721f, -0.793353340291235f,  0.38268343236509f,  -0.923879532511287f,  0.130526192220052f, -0.99144486137381f,
   -0.130526192220052f, -0.99144486137381f,  -0.38268343236509f,  -0.923879532511287f, -0.608761429008721f, -0.793353340291235f, -0.793353340291235f, -0.608761429008721f,
   -0.923879532511287f, -0.38268343236509f,  -0.99144486137381f,  -0.130526192220052f, -0.99144486137381f,   0.130526192220051f, -0.923879532511287f,  0.38268343236509f,
   -0.793353340291235f,  0.608761429008721f, -0.608761429008721f,  0.793353340291235f, -0.38268343236509f,   0.923879532511287f, -0.130526192220052f,  0.99144486137381f,
	0.38268343236509f,   0.923879532511287f,  0.923879532511287f,  0.38268343236509f,   0.923879532511287f, -0.38268343236509f,   0.38268343236509f,  -0.923879532511287f,
   -0.38268343236509f,  -0.923879532511287f, -0.923879532511287f, -0.38268343236509f,  -0.923879532511287f,  0.38268343236509f,  -0.38268343236509f,   0.923879532511287f,
};

static inline float grad_coord_2d(int32_t seed, int32_t xPrimed, int32_t yPrimed, float xd, float yd) {
	uint32_t h = (uint32_t(seed) ^ uint32_t(xPrimed) ^ uint32_t(yPrimed)) * 0x27d4eb2du;
	int32_t hs = int32_t(h);
	hs ^= hs >> 15;
	hs &= 254;
	return xd * GRADIENTS_2D[hs] + yd * GRADIENTS_2D[hs | 1];
}

static inline float simplex2s_2d(int32_t seed, float x, float y) {
	constexpr uint32_t PrimeX = 501125321u;
	constexpr uint32_t PrimeY = 1136930381u;
	constexpr float SQRT3 = 1.7320508075688772935274463415059f;
	constexpr float F2 = 0.5f * (SQRT3 - 1.0f);
	constexpr float G2 = (3.0f - SQRT3) / 6.0f;

	const float s = (x + y) * F2;
	x += s;
	y += s;

	const int32_t ix = fast_floor(x);
	const int32_t iy = fast_floor(y);
	const float xi = x - float(ix);
	const float yi = y - float(iy);

	const int32_t i = int32_t(uint32_t(ix) * PrimeX);
	const int32_t j = int32_t(uint32_t(iy) * PrimeY);
	const int32_t i1 = int32_t(uint32_t(i) + PrimeX);
	const int32_t j1 = int32_t(uint32_t(j) + PrimeY);

	const float t = (xi + yi) * G2;
	const float x0 = xi - t;
	const float y0 = yi - t;

	const float a0 = (2.0f / 3.0f) - x0 * x0 - y0 * y0;
	float value = (a0 * a0) * (a0 * a0) * grad_coord_2d(seed, i, j, x0, y0);

	const float a1 = float(2.0f * (1.0f - 2.0f * G2) * (1.0f / G2 - 2.0f)) * t
		+ (float(-2.0f * (1.0f - 2.0f * G2) * (1.0f - 2.0f * G2)) + a0);
	const float x1 = x0 - (1.0f - 2.0f * G2);
	const float y1 = y0 - (1.0f - 2.0f * G2);
	value += (a1 * a1) * (a1 * a1) * grad_coord_2d(seed, i1, j1, x1, y1);

	const float xmyi = xi - yi;
	if (t > G2) {
		if (xi + xmyi > 1.0f) {
			const float x2 = x0 + (3.0f * G2 - 2.0f);
			const float y2 = y0 + (3.0f * G2 - 1.0f);
			const float a2 = (2.0f / 3.0f) - x2 * x2 - y2 * y2;
			if (a2 > 0.0f)
				value += (a2 * a2) * (a2 * a2) * grad_coord_2d(seed, int32_t(uint32_t(i) + (PrimeX << 1)), j1, x2, y2);
		} else {
			const float x2 = x0 + G2;
			const float y2 = y0 + (G2 - 1.0f);
			const float a2 = (2.0f / 3.0f) - x2 * x2 - y2 * y2;
			if (a2 > 0.0f)
				value += (a2 * a2) * (a2 * a2) * grad_coord_2d(seed, i, j1, x2, y2);
		}
		if (yi - xmyi > 1.0f) {
			const float x3 = x0 + (3.0f * G2 - 1.0f);
			const float y3 = y0 + (3.0f * G2 - 2.0f);
			const float a3 = (2.0f / 3.0f) - x3 * x3 - y3 * y3;
			if (a3 > 0.0f)
				value += (a3 * a3) * (a3 * a3) * grad_coord_2d(seed, i1, int32_t(uint32_t(j) + (PrimeY << 1)), x3, y3);
		} else {
			const float x3 = x0 + (G2 - 1.0f);
			const float y3 = y0 + G2;
			const float a3 = (2.0f / 3.0f) - x3 * x3 - y3 * y3;
			if (a3 > 0.0f)
				value += (a3 * a3) * (a3 * a3) * grad_coord_2d(seed, i1, j, x3, y3);
		}
	} else {
		if (xi + xmyi < 0.0f) {
			const float x2 = x0 + (1.0f - G2);
			const float y2 = y0 - G2;
			const float a2 = (2.0f / 3.0f) - x2 * x2 - y2 * y2;
			if (a2 > 0.0f)
				value += (a2 * a2) * (a2 * a2) * grad_coord_2d(seed, int32_t(uint32_t(i) - PrimeX), j, x2, y2);
		} else {
			const float x2 = x0 + (G2 - 1.0f);
			const float y2 = y0 + G2;
			const float a2 = (2.0f / 3.0f) - x2 * x2 - y2 * y2;
			if (a2 > 0.0f)
				value += (a2 * a2) * (a2 * a2) * grad_coord_2d(seed, i1, j, x2, y2);
		}
		if (yi < xmyi) {
			const float x2 = x0 - G2;
			const float y2 = y0 - (G2 - 1.0f);
			const float a2 = (2.0f / 3.0f) - x2 * x2 - y2 * y2;
			if (a2 > 0.0f)
				value += (a2 * a2) * (a2 * a2) * grad_coord_2d(seed, i, int32_t(uint32_t(j) - PrimeY), x2, y2);
		} else {
			const float x2 = x0 + G2;
			const float y2 = y0 + (G2 - 1.0f);
			const float a2 = (2.0f / 3.0f) - x2 * x2 - y2 * y2;
			if (a2 > 0.0f)
				value += (a2 * a2) * (a2 * a2) * grad_coord_2d(seed, i, j1, x2, y2);
		}
	}
	return value * 18.24196194486065f;
}

struct Box {
	float x0, y0, z0, x1, y1, z1;
	inline bool has_point(Vec p) const {
		return p.x >= x0 && p.x <= x1 && p.y >= y0 && p.y <= y1 && p.z >= z0 && p.z <= z1;
	}
	inline bool intersects(const Box &o) const {
		return !(x1 < o.x0 || x0 > o.x1 || y1 < o.y0 || y0 > o.y1 || z1 < o.z0 || z0 > o.z1);
	}
	inline bool encloses(const Box &o) const {
		return o.x0 >= x0 && o.x1 <= x1 && o.y0 >= y0 && o.y1 <= y1 && o.z0 >= z0 && o.z1 <= z1;
	}
};

static inline Box tri_box(Vec a, Vec b, Vec c) {
	return {
		std::min(a.x, std::min(b.x, c.x)), std::min(a.y, std::min(b.y, c.y)), std::min(a.z, std::min(b.z, c.z)),
		std::max(a.x, std::max(b.x, c.x)), std::max(a.y, std::max(b.y, c.y)), std::max(a.z, std::max(b.z, c.z)),
	};
}

static inline Vec lerp_v(Vec a, Vec b, float t) {
	return {a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t};
}

static inline fracture::Tint lerp_c(fracture::Tint a, fracture::Tint b, float t) {
	return {a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t};
}

static inline Vec norm_safe(Vec v, Vec fallback) {
	const float l2 = v.dot(v);
	if (l2 > 1e-8f) {
		const float inv = 1.0f / std::sqrt(l2);
		return {v.x * inv, v.y * inv, v.z * inv};
	}
	return fallback;
}

static inline Vec mid_n(Vec a, Vec b) {
	return norm_safe(a + b, a);
}

static inline float dist2(Vec a, Vec b) {
	const Vec d = a - b;
	return d.dot(d);
}

struct Cut {
	Vec c, n, u, v;
	Box box;
	Box pad_aabb;
	float hu, hv, d0, amp, big, f1, f2, f3;
	float slope_x, slope_y, rake_x, rake_y, pitch, t, cell;
	float hx, hy, hz;
	float tr_lim;
	int32_t seed;
	bool transverse, local_bite, hab, is_appendage, is_structure;
};

static std::vector<Cut> unpack_cuts(View<float> cf, View<int32_t> ci) {
	constexpr int F_STRIDE = 40;
	constexpr int I_STRIDE = 4;
	if (cf.n % F_STRIDE != 0 || ci.n % I_STRIDE != 0) throw Invalid{};
	const int nc = cf.n / F_STRIDE;
	if (ci.n / I_STRIDE != nc) throw Invalid{};
	for (int i = 0; i < cf.n; ++i) {
		if (!std::isfinite(cf[i])) throw Invalid{};
	}
	std::vector<Cut> cuts(nc);
	for (int k = 0; k < nc; ++k) {
		const int fo = k * F_STRIDE;
		const int io = k * I_STRIDE;
		Cut &cut = cuts[k];
		cut.c = {cf[fo + 0], cf[fo + 1], cf[fo + 2]};
		cut.n = {cf[fo + 3], cf[fo + 4], cf[fo + 5]};
		cut.u = {cf[fo + 6], cf[fo + 7], cf[fo + 8]};
		cut.v = {cf[fo + 9], cf[fo + 10], cf[fo + 11]};
		cut.box = {cf[fo + 12], cf[fo + 13], cf[fo + 14], cf[fo + 15], cf[fo + 16], cf[fo + 17]};
		cut.pad_aabb = {cf[fo + 18] - 0.18f, cf[fo + 19] - 0.18f, cf[fo + 20] - 0.18f,
			cf[fo + 21] + 0.18f, cf[fo + 22] + 0.18f, cf[fo + 23] + 0.18f};
		cut.hu = cf[fo + 24]; cut.hv = cf[fo + 25]; cut.d0 = cf[fo + 26]; cut.amp = cf[fo + 27];
		cut.big = cf[fo + 28]; cut.f1 = cf[fo + 29]; cut.f2 = cf[fo + 30]; cut.f3 = cf[fo + 31];
		cut.slope_x = cf[fo + 32]; cut.slope_y = cf[fo + 33];
		cut.rake_x = cf[fo + 34]; cut.rake_y = cf[fo + 35];
		cut.pitch = cf[fo + 36]; cut.t = cf[fo + 37]; cut.cell = cf[fo + 38];
		if (!(cut.hu > 1e-6f) || !(cut.hv > 1e-6f) || cut.amp < 0.0f || !(cut.cell > 0.0f) || cut.t < 0.0f) throw Invalid{};
		if (cut.box.x0 > cut.box.x1 || cut.box.y0 > cut.box.y1 || cut.box.z0 > cut.box.z1) throw Invalid{};
		cut.seed = ci[io + 0];
		const int32_t fl = ci[io + 1];
		cut.transverse = (fl & 1) != 0;
		cut.local_bite = (fl & 2) != 0;
		cut.hab = (fl & 4) != 0;
		cut.is_appendage = (fl & 8) != 0;
		cut.is_structure = (fl & 16) != 0;
		cut.hx = std::max(0.5f * (cf[fo + 21] - cf[fo + 18]), 0.45f) + 0.25f;
		cut.hy = std::max(0.5f * (cf[fo + 22] - cf[fo + 19]), 0.45f) + 0.25f;
		cut.hz = std::max(0.5f * (cf[fo + 23] - cf[fo + 20]), 0.45f) + 0.25f;
		cut.tr_lim = cut.c.z * cut.n.z - (cut.d0 - 0.65f * cut.amp);
	}
	return cuts;
}

static inline float eval_field_pruned(const Cut &cut, Vec p, bool smooth, float best) {
	const Vec q = p - cut.c;
	if (cut.is_structure) {
		const float dx = cut.hx - std::fabs(q.x);
		const float dy = cut.hy - std::fabs(q.y);
		const float dz = cut.hz - std::fabs(q.z);
		const float d_box = std::min(dx, std::min(dy, dz));
		if (d_box + cut.amp * 1.01f <= best) return FAR_VAL;
		const float a = q.dot(cut.u);
		const float b = q.dot(cut.v);
		const float n1 = simplex2s_2d(cut.seed, a * cut.f1, b * cut.f1);
		const float n2 = simplex2s_2d(cut.seed, a * cut.f2 + 31.7f, b * cut.f2 - 17.3f);
		float j;
		if (smooth) {
			j = 0.55f * n1 + 0.35f * (2.0f * std::fabs(n2) - 1.0f);
		} else {
			const float n3 = simplex2s_2d(cut.seed, a * cut.f3 - 57.1f, b * cut.f3 + 11.9f);
			j = 0.55f * n1 + 0.35f * (2.0f * std::fabs(n2) - 1.0f) + 0.1f * n3;
		}
		return d_box + cut.amp * j;
	}
	const float qn = q.dot(cut.n);
	if (cut.is_appendage) {
		if (!cut.pad_aabb.has_point(p)) return -cut.big;
		if (qn + cut.d0 + cut.amp * 1.01f <= best) return FAR_VAL;
	}
	const float a = q.dot(cut.u);
	const float b = q.dot(cut.v);
	if (cut.transverse) {
		const float hab_ub = (smooth && cut.hab) ? std::max(0.0f, std::min(cut.t, cut.pitch * 0.14f)) : 0.0f;
		if (qn + cut.d0 + cut.amp * 0.97f + hab_ub <= best) return FAR_VAL;
		const float n1 = simplex2s_2d(cut.seed, a * cut.f1, b * cut.f1);
		const float n2 = simplex2s_2d(cut.seed, a * cut.f2 + 31.7f, b * cut.f2 - 17.3f);
		float j;
		if (smooth) {
			j = 0.55f * n1 + 0.35f * (2.0f * std::fabs(n2) - 1.0f);
		} else {
			const float n3 = simplex2s_2d(cut.seed, a * cut.f3 - 57.1f, b * cut.f3 + 11.9f);
			j = 0.55f * n1 + 0.35f * (2.0f * std::fabs(n2) - 1.0f) + 0.1f * n3;
		}
		const float rake = cut.slope_x * a + cut.slope_y * b;
		const float bend = rake + 1.06f * j + 0.16f;
		j = 0.18f + 0.78f * bend / std::sqrt(0.51f + bend * bend);
		float s = qn + cut.d0 + cut.amp * j;
		if (smooth && cut.hab) {
			const float cap_off = std::max(0.0f, std::min(cut.t, cut.pitch * 0.14f));
			s += std::clamp(cut.pitch * 0.05f + (cut.rake_x * a + cut.rake_y * b) * 0.10f, 0.0f, cap_off);
		}
		return s;
	}
	if (cut.is_appendage) {
		const float n1 = simplex2s_2d(cut.seed, a * cut.f1, b * cut.f1);
		const float n2 = simplex2s_2d(cut.seed, a * cut.f2 + 31.7f, b * cut.f2 - 17.3f);
		float j;
		if (smooth) {
			j = 0.55f * n1 + 0.35f * (2.0f * std::fabs(n2) - 1.0f);
		} else {
			const float n3 = simplex2s_2d(cut.seed, a * cut.f3 - 57.1f, b * cut.f3 + 11.9f);
			j = 0.55f * n1 + 0.35f * (2.0f * std::fabs(n2) - 1.0f) + 0.1f * n3;
		}
		return qn + cut.d0 + cut.amp * j;
	}
	float ea = std::fabs(a) / cut.hu;
	float eb = std::fabs(b) / cut.hv;
	ea *= ea;
	eb *= eb;
	const float e0 = std::sqrt(std::sqrt(ea * ea + eb * eb));
	const float hab_off = (smooth && cut.hab && !cut.local_bite)
		? std::max(0.0f, cut.pitch * 0.20f + (cut.rake_x * a + cut.rake_y * b) * 0.5f) : 0.0f;
	const float pen_lb = (e0 > 1.065f) ? std::min((e0 - 1.065f) / 0.12f, 1.0f) * cut.big : 0.0f;
	if (qn + cut.d0 + cut.amp * 1.01f + hab_off - pen_lb <= best) return FAR_VAL;
	const float n1 = simplex2s_2d(cut.seed, a * cut.f1, b * cut.f1);
	const float n2 = simplex2s_2d(cut.seed, a * cut.f2 + 31.7f, b * cut.f2 - 17.3f);
	float j;
	if (smooth) {
		j = 0.55f * n1 + 0.35f * (2.0f * std::fabs(n2) - 1.0f);
	} else {
		const float n3 = simplex2s_2d(cut.seed, a * cut.f3 - 57.1f, b * cut.f3 + 11.9f);
		j = 0.55f * n1 + 0.35f * (2.0f * std::fabs(n2) - 1.0f) + 0.1f * n3;
	}
	float s = qn + cut.d0 + cut.amp * j + hab_off;
	if (e0 >= 1.185f) {
		s -= cut.big;
	} else if (e0 > 0.935f) {
		const float e = e0 + 0.06f * simplex2s_2d(cut.seed, a * cut.f1 * 0.8f + 101.0f, b * cut.f1 * 0.8f - 77.0f);
		if (e > 1.0f) {
			s -= std::min((e - 1.0f) / 0.12f, 1.0f) * cut.big;
		}
	}
	return s;
}

static inline float eval_field(const Cut &cut, Vec p, bool smooth) {
	return eval_field_pruned(cut, p, smooth, FAR_VAL);
}

static inline float field_in_box(const Cut &cut, Vec p, bool smooth) {
	if (cut.box.has_point(p) || (cut.transverse && (p.z - cut.c.z) * cut.n.z > 0.0f))
		return eval_field_pruned(cut, p, smooth, FAR_VAL);
	return FAR_VAL;
}

static inline float field_in_box_pruned(const Cut &cut, Vec p, bool smooth, float best) {
	if (cut.box.has_point(p) || (cut.transverse && (p.z - cut.c.z) * cut.n.z > 0.0f))
		return eval_field_pruned(cut, p, smooth, best);
	return FAR_VAL;
}

static inline int tri_classify_cut(const Cut &cut, Vec pa, Vec pb, Vec pc, const Box &tb) {
	const Vec qa = pa - cut.c, qb = pb - cut.c, qc = pc - cut.c;
	const float na = qa.dot(cut.n), nb = qb.dot(cut.n), nc = qc.dot(cut.n);
	if (cut.transverse) {
		const float s_hi = cut.d0 + cut.amp * 1.02f;
		if (na + s_hi < -0.02f && nb + s_hi < -0.02f && nc + s_hi < -0.02f) return -1;
		const float s_lo = cut.d0 - cut.amp * 0.65f;
		if (na + s_lo > 0.02f && nb + s_lo > 0.02f && nc + s_lo > 0.02f) {
			if ((na > 0.02f && nb > 0.02f && nc > 0.02f) || cut.box.encloses(tb)) return 1;
		}
		return 0;
	}
	if (!cut.box.intersects(tb)) return -1;
	if (cut.is_structure) {
		const float m_out = cut.amp * 1.08f + 0.02f;
		if ((qa.x > cut.hx + m_out && qb.x > cut.hx + m_out && qc.x > cut.hx + m_out)
				|| (qa.x < -cut.hx - m_out && qb.x < -cut.hx - m_out && qc.x < -cut.hx - m_out)
				|| (qa.y > cut.hy + m_out && qb.y > cut.hy + m_out && qc.y > cut.hy + m_out)
				|| (qa.y < -cut.hy - m_out && qb.y < -cut.hy - m_out && qc.y < -cut.hy - m_out)
				|| (qa.z > cut.hz + m_out && qb.z > cut.hz + m_out && qc.z > cut.hz + m_out)
				|| (qa.z < -cut.hz - m_out && qb.z < -cut.hz - m_out && qc.z < -cut.hz - m_out))
			return -1;
		const float in_x = cut.hx - m_out, in_y = cut.hy - m_out, in_z = cut.hz - m_out;
		if (in_x > 0.0f && in_y > 0.0f && in_z > 0.0f
				&& std::fabs(qa.x) <= in_x && std::fabs(qb.x) <= in_x && std::fabs(qc.x) <= in_x
				&& std::fabs(qa.y) <= in_y && std::fabs(qb.y) <= in_y && std::fabs(qc.y) <= in_y
				&& std::fabs(qa.z) <= in_z && std::fabs(qb.z) <= in_z && std::fabs(qc.z) <= in_z
				&& cut.box.encloses(tb))
			return 1;
		return 0;
	}
	if (cut.is_appendage) {
		if (!cut.pad_aabb.intersects(tb)) return -1;
		const float s_hi = cut.d0 + cut.amp * 1.08f;
		if (na + s_hi < -0.02f && nb + s_hi < -0.02f && nc + s_hi < -0.02f) return -1;
		const float s_lo = cut.d0 - cut.amp * 1.08f;
		if (na + s_lo > 0.02f && nb + s_lo > 0.02f && nc + s_lo > 0.02f
				&& cut.pad_aabb.encloses(tb) && cut.box.encloses(tb)) return 1;
		return 0;
	}
	const float n_hi = -(cut.d0 + cut.amp * 1.08f + 0.02f);
	if (na < n_hi && nb < n_hi && nc < n_hi) return -1;
	const float hu_out = cut.hu * 1.20f;
	const float au = qa.dot(cut.u), bu = qb.dot(cut.u), cu = qc.dot(cut.u);
	if ((au > hu_out && bu > hu_out && cu > hu_out) || (au < -hu_out && bu < -hu_out && cu < -hu_out)) return -1;
	const float hv_out = cut.hv * 1.20f;
	const float av = qa.dot(cut.v), bv = qb.dot(cut.v), cv = qc.dot(cut.v);
	if ((av > hv_out && bv > hv_out && cv > hv_out) || (av < -hv_out && bv < -hv_out && cv < -hv_out)) return -1;
	const float n_lo = -(cut.d0 - cut.amp * 1.08f - 0.02f);
	if (na > n_lo && nb > n_lo && nc > n_lo) {
		const float hu_in = cut.hu * 0.74f, hv_in = cut.hv * 0.74f;
		if (std::fabs(au) <= hu_in && std::fabs(bu) <= hu_in && std::fabs(cu) <= hu_in
				&& std::fabs(av) <= hv_in && std::fabs(bv) <= hv_in && std::fabs(cv) <= hv_in
				&& cut.box.encloses(tb)) return 1;
	}
	return 0;
}

static inline float cross_t_cuts(const std::vector<const Cut *> &cuts, Vec pi, Vec pj, float si, float sj, bool smooth) {
	if (cuts.empty() || (si > FAR_VAL * 0.5f && sj > FAR_VAL * 0.5f
			&& std::fabs(si - sj) <= 2.2f * std::sqrt(dist2(pi, pj)) + 0.25f))
		return si / (si - sj);
	float lo = 0.0f, hi = 1.0f;
	const bool i_in = si >= 0.0f;
	for (int k = 0; k < 8; ++k) {
		const float mid = (lo + hi) * 0.5f;
		const Vec pm = lerp_v(pi, pj, mid);
		float sm = FAR_VAL;
		for (const Cut *c : cuts) sm = std::max(sm, field_in_box(*c, pm, smooth));
		if ((sm >= 0.0f) == i_in) lo = mid; else hi = mid;
	}
	return (lo + hi) * 0.5f;
}

static inline float cross_t_single(const Cut &cut, Vec pi, Vec pj, float si, float sj, bool smooth, bool bias_removed) {
	if (si > FAR_VAL * 0.5f && sj > FAR_VAL * 0.5f
			&& std::fabs(si - sj) <= 2.2f * std::sqrt(dist2(pi, pj)) + 0.25f)
		return si / (si - sj);
	float lo = 0.0f, hi = 1.0f;
	const bool i_in = si >= 0.0f;
	for (int k = 0; k < 8; ++k) {
		const float mid = (lo + hi) * 0.5f;
		if ((field_in_box(cut, lerp_v(pi, pj, mid), smooth) >= 0.0f) == i_in) lo = mid; else hi = mid;
	}
	if (bias_removed) return i_in ? lo : hi;
	return (lo + hi) * 0.5f;
}

// Helpers to write native vectors directly into a GDExtension Variant Array slot.
static void set_arr_v3(void *arr_ptr, int idx, const std::vector<Vec> &src) {
	void *slot = arr_at(arr_ptr, idx);
	gd.destroy(slot);
	GDExtensionCallError ce{};
	gd.construct(V3, slot, nullptr, 0, &ce);
	if (ce.error) throw Invalid{};
	if (src.empty()) return;
	void *packed = gd.data[V3](slot);
	const int64_t sz = int64_t(src.size());
	const void *params[] = {&sz};
	int64_t status = 0;
	resize_v3(packed, params, &status, 1);
	void *dst = status ? nullptr : write_v3(packed, 0);
	if (!dst) throw Invalid{};
	std::memcpy(dst, src.data(), src.size() * sizeof(Vec));
}

static void set_arr_uv(void *arr_ptr, int idx, const std::vector<fracture::UVPair> &src) {
	void *slot = arr_at(arr_ptr, idx);
	gd.destroy(slot);
	GDExtensionCallError ce{};
	gd.construct(fracture::UV, slot, nullptr, 0, &ce);
	if (ce.error) throw Invalid{};
	if (src.empty()) return;
	void *packed = gd.data[fracture::UV](slot);
	const int64_t sz = int64_t(src.size());
	const void *params[] = {&sz};
	int64_t status = 0;
	fracture::resize_uv(packed, params, &status, 1);
	void *dst = status ? nullptr : fracture::write_uv(packed, 0);
	if (!dst) throw Invalid{};
	std::memcpy(dst, src.data(), src.size() * sizeof(fracture::UVPair));
}

static void set_arr_f32(void *arr_ptr, int idx, const std::vector<float> &src) {
	void *slot = arr_at(arr_ptr, idx);
	gd.destroy(slot);
	GDExtensionCallError ce{};
	gd.construct(F32, slot, nullptr, 0, &ce);
	if (ce.error) throw Invalid{};
	if (src.empty()) return;
	void *packed = gd.data[F32](slot);
	const int64_t sz = int64_t(src.size());
	const void *params[] = {&sz};
	int64_t status = 0;
	resize_f32(packed, params, &status, 1);
	float *dst = status ? nullptr : write_f32(packed, 0);
	if (!dst) throw Invalid{};
	std::memcpy(dst, src.data(), src.size() * sizeof(float));
}

static void set_arr_col(void *arr_ptr, int idx, const std::vector<fracture::Tint> &src) {
	void *slot = arr_at(arr_ptr, idx);
	gd.destroy(slot);
	GDExtensionCallError ce{};
	gd.construct(fracture::COLOR, slot, nullptr, 0, &ce);
	if (ce.error) throw Invalid{};
	if (src.empty()) return;
	void *packed = gd.data[fracture::COLOR](slot);
	const int64_t sz = int64_t(src.size());
	const void *params[] = {&sz};
	int64_t status = 0;
	resize_col(packed, params, &status, 1);
	void *dst = status ? nullptr : write_col(packed, 0);
	if (!dst) throw Invalid{};
	std::memcpy(dst, src.data(), src.size() * sizeof(fracture::Tint));
}

static void set_arr_i32(void *arr_ptr, int idx, const std::vector<int32_t> &src) {
	void *slot = arr_at(arr_ptr, idx);
	gd.destroy(slot);
	GDExtensionCallError ce{};
	gd.construct(I32, slot, nullptr, 0, &ce);
	if (ce.error) throw Invalid{};
	if (src.empty()) return;
	void *packed = gd.data[I32](slot);
	const int64_t sz = int64_t(src.size());
	const void *params[] = {&sz};
	int64_t status = 0;
	gd.resize(packed, params, &status, 1);
	int32_t *dst = status ? nullptr : gd.write(packed, 0);
	if (!dst) throw Invalid{};
	std::memcpy(dst, src.data(), src.size() * sizeof(int32_t));
}

static void set_arr_u8(void *arr_ptr, int idx, const std::vector<uint8_t> &src) {
	void *slot = arr_at(arr_ptr, idx);
	gd.destroy(slot);
	GDExtensionCallError ce{};
	gd.construct(U8, slot, nullptr, 0, &ce);
	if (ce.error) throw Invalid{};
	if (src.empty()) return;
	void *packed = gd.data[U8](slot);
	const int64_t sz = int64_t(src.size());
	const void *params[] = {&sz};
	int64_t status = 0;
	resize_u8(packed, params, &status, 1);
	uint8_t *dst = status ? nullptr : write_u8(packed, 0);
	if (!dst) throw Invalid{};
	std::memcpy(dst, src.data(), src.size());
}

static void *make_out_array(void *result, int64_t len, GDExtensionCallError *err) {
	gd.destroy(result);
	gd.construct(ARR, result, nullptr, 0, err);
	if (err->error) return nullptr;
	void *arr = gd.data[ARR](result);
	const void *params[] = {&len};
	int64_t status = 0;
	resize_arr(arr, params, &status, 1);
	if (status) throw Invalid{};
	return arr;
}

// =============================================================================
// 1. Stage-1 Fast Skin Cutter: replaces HullFracture._skin() `_skin_only` path
// =============================================================================
void cut_skin_fast(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto verts = a.vectors(), norms = a.vectors();
		const auto uvs = a.read<fracture::UVPair>(fracture::UV, fracture::uv_at);
		const int t0 = a.count(), t1 = a.count();
		const auto cf = a.floats();
		const auto ci = a.ints();
		const bool prov_panel = a.count() != 0;
		const float def_len = float(a.scalar());
		if (a.remaining || verts.n != norms.n || verts.n % 3 != 0 || t0 < 0 || t1 < t0 || t1 > verts.n / 3
				|| !std::isfinite(def_len) || !(def_len > 0.0f)) throw Invalid{};
		if (uvs.n != 0 && uvs.n != verts.n) throw Invalid{};
		const bool has_uv = uvs.n == verts.n && uvs.n > 0;
		for (int i = t0 * 3; i < t1 * 3; ++i) {
			if (!finite3(verts[i]) || !finite3(norms[i])) throw Invalid{};
			if (has_uv) {
				const auto uv = uvs[i];
				if (!std::isfinite(uv.u) || !std::isfinite(uv.v)) throw Invalid{};
			}
		}
		const auto cuts = unpack_cuts(cf, ci);
		const int ncuts = int(cuts.size());
		if (ncuts == 0) throw Invalid{};

		float ux0 = 1e30f, uy0 = 1e30f, uz0 = 1e30f;
		float ux1 = -1e30f, uy1 = -1e30f, uz1 = -1e30f;
		float lux0 = 1e30f, luy0 = 1e30f, luz0 = 1e30f;
		float lux1 = -1e30f, luy1 = -1e30f, luz1 = -1e30f;
		std::vector<int> tr_idx, loc_idx;
		for (int k = 0; k < ncuts; ++k) {
			const Box &cb = cuts[k].box;
			ux0 = std::min(ux0, cb.x0); ux1 = std::max(ux1, cb.x1);
			uy0 = std::min(uy0, cb.y0); uy1 = std::max(uy1, cb.y1);
			uz0 = std::min(uz0, cb.z0); uz1 = std::max(uz1, cb.z1);
			if (cuts[k].transverse) {
				tr_idx.push_back(k);
				if (cuts[k].n.z > 0.0f) uz1 = 1e30f; else uz0 = -1e30f;
			} else {
				loc_idx.push_back(k);
				lux0 = std::min(lux0, cb.x0); lux1 = std::max(lux1, cb.x1);
				luy0 = std::min(luy0, cb.y0); luy1 = std::max(luy1, cb.y1);
				luz0 = std::min(luz0, cb.z0); luz1 = std::max(luz1, cb.z1);
			}
		}
		const bool any_tr = !tr_idx.empty();
		const bool has_loc = !loc_idx.empty();
		const float p_min = std::clamp(def_len * 0.012f, 1.10f, 4.5f);
		const float p_max = std::max(4.0f, def_len * 0.025f);
		const float detail_l2_lim = std::max(64.0f, (def_len * 0.15f) * (def_len * 0.15f));

		std::vector<Vec> out_v, out_n;
		std::vector<fracture::UVPair> out_uv;
		out_v.reserve(size_t(t1 - t0) * 3);
		out_n.reserve(size_t(t1 - t0) * 3);
		if (has_uv) out_uv.reserve(size_t(t1 - t0) * 3);

		auto flush_run = [&](int r0, int r1) {
			const size_t cnt = size_t(r1 - r0) * 3;
			const size_t off = out_v.size();
			out_v.resize(off + cnt);
			out_n.resize(off + cnt);
			std::memcpy(out_v.data() + off, verts.bytes + size_t(r0) * 3 * sizeof(Vec), cnt * sizeof(Vec));
			std::memcpy(out_n.data() + off, norms.bytes + size_t(r0) * 3 * sizeof(Vec), cnt * sizeof(Vec));
			if (has_uv) {
				out_uv.resize(off + cnt);
				std::memcpy(out_uv.data() + off, uvs.bytes + size_t(r0) * 3 * sizeof(fracture::UVPair), cnt * sizeof(fracture::UVPair));
			}
		};
		auto emit_tri = [&](Vec v0, Vec v1, Vec v2, Vec n0, Vec n1, Vec n2) {
			out_v.push_back(v0); out_v.push_back(v1); out_v.push_back(v2);
			out_n.push_back(n0); out_n.push_back(n1); out_n.push_back(n2);
			if (has_uv) {
				out_uv.push_back({0.0f, 0.0f}); out_uv.push_back({0.0f, 0.0f}); out_uv.push_back({0.0f, 0.0f});
			}
		};

		struct PItem { Vec a, b, c, na, nb, nc; float sa, sb, sc; };
		std::vector<PItem> pstack;
		pstack.reserve(256);
		std::vector<const Cut *> active_cuts;
		active_cuts.reserve(ncuts);

		int run = -1;
		for (int t = t0; t < t1; ++t) {
			const Vec va = verts[t * 3], vb = verts[t * 3 + 1], vc = verts[t * 3 + 2];
			const float tz0 = std::min(va.z, std::min(vb.z, vc.z));
			const float tz1 = std::max(va.z, std::max(vb.z, vc.z));
			if (tz1 < uz0 || tz0 > uz1) { if (run < 0) run = t; continue; }
			const float tx0 = std::min(va.x, std::min(vb.x, vc.x));
			const float tx1 = std::max(va.x, std::max(vb.x, vc.x));
			const float ty0 = std::min(va.y, std::min(vb.y, vc.y));
			const float ty1 = std::max(va.y, std::max(vb.y, vc.y));
			if (!any_tr && (tx1 < ux0 || tx0 > ux1 || ty1 < uy0 || ty0 > uy1)) {
				if (run < 0) run = t;
				continue;
			}
			if (!prov_panel) {
				const float top_l2 = std::max(dist2(va, vb), std::max(dist2(vb, vc), dist2(vc, va)));
				if (top_l2 <= detail_l2_lim) {
					const Vec mid = (va + vb + vc) * (1.0f / 3.0f);
					bool kill = false;
					for (int k : tr_idx) {
						const Cut &ck = cuts[k];
						if (mid.z * ck.n.z >= ck.tr_lim) { kill = true; break; }
						if ((mid.z - ck.c.z) * ck.n.z > 0.0f || ck.box.has_point(mid)) {
							if (eval_field(ck, mid, false) >= 0.0f) { kill = true; break; }
						}
					}
					if (!kill && has_loc && mid.x >= lux0 && mid.x <= lux1 && mid.y >= luy0 && mid.y <= luy1 && mid.z >= luz0 && mid.z <= luz1) {
						for (int k : loc_idx) {
							if (cuts[k].box.has_point(mid) && eval_field(cuts[k], mid, false) >= 0.0f) { kill = true; break; }
						}
					}
					if (kill) { if (run >= 0) { flush_run(run, t); run = -1; } }
					else { if (run < 0) run = t; }
					continue;
				}
			}
			active_cuts.clear();
			bool dropped = false;
			const Box tb{tx0, ty0, tz0, tx1, ty1, tz1};
			for (int k : tr_idx) {
				const Cut &ck = cuts[k];
				const float nz_i = ck.n.z;
				const float min_zn = std::min(va.z * nz_i, std::min(vb.z * nz_i, vc.z * nz_i));
				if (min_zn >= ck.tr_lim) { dropped = true; break; }
				const float max_zn = std::max(va.z * nz_i, std::max(vb.z * nz_i, vc.z * nz_i));
				if (max_zn <= ck.c.z * nz_i && !ck.box.intersects(tb)) continue;
				const int cls = tri_classify_cut(ck, va, vb, vc, tb);
				if (cls > 0) { dropped = true; break; }
				if (cls == 0) active_cuts.push_back(&ck);
			}
			if (!dropped && has_loc && !(tx1 < lux0 || tx0 > lux1 || ty1 < luy0 || ty0 > luy1 || tz1 < luz0 || tz0 > luz1)) {
				for (int k : loc_idx) {
					const Cut &ck = cuts[k];
					if (!ck.box.intersects(tb)) continue;
					const int cls = tri_classify_cut(ck, va, vb, vc, tb);
					if (cls > 0) { dropped = true; break; }
					if (cls == 0) active_cuts.push_back(&ck);
				}
			}
			if (dropped) { if (run >= 0) { flush_run(run, t); run = -1; } continue; }
			if (active_cuts.empty()) { if (run < 0) run = t; continue; }
			if (run >= 0) { flush_run(run, t); run = -1; }

			float sa0 = FAR_VAL, sb0 = FAR_VAL, sc0 = FAR_VAL;
			float local_emax = 1e30f, local_amp = 0.35f, min_r = 1e30f;
			bool local_has_bite = false;
			for (const Cut *ck : active_cuts) {
				const float cr = std::min(ck->hu, ck->hv);
				if (ck->local_bite) {
					local_has_bite = true;
					local_emax = std::min(local_emax, std::min(ck->cell * 0.80f, cr * 0.45f));
					min_r = std::min(min_r, cr);
				} else {
					local_emax = std::min(local_emax, std::max(p_min, std::min(ck->cell * 1.35f, cr * 0.85f)));
				}
				local_amp = std::max(local_amp, ck->amp * 1.15f);
				sa0 = std::max(sa0, field_in_box(*ck, va, false));
				sb0 = std::max(sb0, field_in_box(*ck, vb, false));
				sc0 = std::max(sc0, field_in_box(*ck, vc, false));
			}
			float p_floor = (prov_panel && local_has_bite) ? 0.32f : (prov_panel ? p_min : p_min * 2.2f);
			if (local_has_bite) {
				if (ncuts >= 8) { local_emax *= 2.0f; p_floor = std::max(p_floor, std::clamp(def_len * 0.018f, 1.35f, 3.8f)); }
				else if (ncuts >= 3) { local_emax *= 1.55f; p_floor = std::max(p_floor, std::clamp(def_len * 0.013f, 0.95f, 2.6f)); }
				else if (ncuts >= 2) { local_emax *= 1.35f; p_floor = std::max(p_floor, std::clamp(def_len * 0.010f, 0.70f, 1.8f)); }
			}
			const float p_hi = std::max(p_max, p_floor);
			const float p_emax = std::clamp(local_emax, p_floor, p_hi);
			const float p_emax2 = p_emax * p_emax;
			const float ch_lim2 = (min_r * 0.55f) * (min_r * 0.55f);
			const float classify_lim2 = p_emax2 * 9.0f;

			pstack.clear();
			pstack.push_back({va, vb, vc, norms[t * 3], norms[t * 3 + 1], norms[t * 3 + 2], sa0, sb0, sc0});
			int p_splits = 0;
			auto eval_active = [&](Vec p) {
				float s = FAR_VAL;
				for (const Cut *ck : active_cuts) s = std::max(s, field_in_box(*ck, p, false));
				return s;
			};
			while (!pstack.empty()) {
				const PItem cur = pstack.back();
				pstack.pop_back();
				const float smax = std::max(cur.sa, std::max(cur.sb, cur.sc));
				const float smin = std::min(cur.sa, std::min(cur.sb, cur.sc));
				if (smin > local_amp) continue;
				const float lab = dist2(cur.a, cur.b), lbc = dist2(cur.b, cur.c), lca = dist2(cur.c, cur.a);
				const float l2 = std::max(lab, std::max(lbc, lca));
				if (l2 > classify_lim2 || smax <= FAR_VAL * 0.5f) {
					const Box sbb = tri_box(cur.a, cur.b, cur.c);
					bool any_zero = false, sub_drop = false;
					for (const Cut *ck : active_cuts) {
						const int cls = tri_classify_cut(*ck, cur.a, cur.b, cur.c, sbb);
						if (cls > 0) { sub_drop = true; break; }
						if (cls == 0) any_zero = true;
					}
					if (sub_drop) continue;
					if (!any_zero) { emit_tri(cur.a, cur.b, cur.c, cur.na, cur.nb, cur.nc); continue; }
				}
				if (l2 > p_emax2 && p_splits < 4096) {
					const float lm = std::sqrt(l2) * 1.65f + local_amp;
					bool want_split = false;
					if (local_has_bite) {
						if (smin > FAR_VAL * 0.5f) want_split = (smax > -lm && smin < lm) || (l2 >= ch_lim2 && smax > -lm * 2.0f);
						else want_split = smax <= FAR_VAL * 0.5f || smax > -lm || l2 >= ch_lim2;
					} else {
						want_split = smax <= FAR_VAL * 0.5f || (smax > -lm && smin < lm);
					}
					if (want_split) {
						++p_splits;
						if (lab >= lbc && lab >= lca) {
							const Vec m = (cur.a + cur.b) * 0.5f;
							const Vec nm = mid_n(cur.na, cur.nb);
							const float sm = eval_active(m);
							pstack.push_back({cur.a, m, cur.c, cur.na, nm, cur.nc, cur.sa, sm, cur.sc});
							pstack.push_back({m, cur.b, cur.c, nm, cur.nb, cur.nc, sm, cur.sb, cur.sc});
						} else if (lbc >= lca) {
							const Vec m = (cur.b + cur.c) * 0.5f;
							const Vec nm = mid_n(cur.nb, cur.nc);
							const float sm = eval_active(m);
							pstack.push_back({cur.a, cur.b, m, cur.na, cur.nb, nm, cur.sa, cur.sb, sm});
							pstack.push_back({cur.a, m, cur.c, cur.na, nm, cur.nc, cur.sa, sm, cur.sc});
						} else {
							const Vec m = (cur.c + cur.a) * 0.5f;
							const Vec nm = mid_n(cur.nc, cur.na);
							const float sm = eval_active(m);
							pstack.push_back({cur.a, cur.b, m, cur.na, cur.nb, nm, cur.sa, cur.sb, sm});
							pstack.push_back({m, cur.b, cur.c, nm, cur.nb, cur.nc, sm, cur.sb, cur.sc});
						}
						continue;
					}
				}
				if (smin >= 0.0f) continue;
				if (smax <= 0.0f) {
					if (local_has_bite && l2 > p_emax2 * 0.25f && p_splits < 4096) {
						const Vec cm = (cur.a + cur.b + cur.c) * (1.0f / 3.0f);
						if (eval_active(cm) >= 0.0f) {
							++p_splits;
							if (lab >= lbc && lab >= lca) {
								const Vec m = (cur.a + cur.b) * 0.5f;
								const Vec nm = mid_n(cur.na, cur.nb);
								const float sm = eval_active(m);
								pstack.push_back({cur.a, m, cur.c, cur.na, nm, cur.nc, cur.sa, sm, cur.sc});
								pstack.push_back({m, cur.b, cur.c, nm, cur.nb, cur.nc, sm, cur.sb, cur.sc});
							} else if (lbc >= lca) {
								const Vec m = (cur.b + cur.c) * 0.5f;
								const Vec nm = mid_n(cur.nb, cur.nc);
								const float sm = eval_active(m);
								pstack.push_back({cur.a, cur.b, m, cur.na, cur.nb, nm, cur.sa, cur.sb, sm});
								pstack.push_back({cur.a, m, cur.c, cur.na, nm, cur.nc, cur.sa, sm, cur.sc});
							} else {
								const Vec m = (cur.c + cur.a) * 0.5f;
								const Vec nm = mid_n(cur.nc, cur.na);
								const float sm = eval_active(m);
								pstack.push_back({cur.a, cur.b, m, cur.na, cur.nb, nm, cur.sa, cur.sb, sm});
								pstack.push_back({m, cur.b, cur.c, nm, cur.nb, cur.nc, sm, cur.sb, cur.sc});
							}
							continue;
						}
					}
					emit_tri(cur.a, cur.b, cur.c, cur.na, cur.nb, cur.nc);
					continue;
				}
				// Leaf clip (keep S < 0)
				const Vec vp[3] = {cur.a, cur.b, cur.c};
				const Vec np[3] = {cur.na, cur.nb, cur.nc};
				const float sp[3] = {cur.sa, cur.sb, cur.sc};
				Vec pp[4], pn[4];
				int np_out = 0;
				for (int i = 0; i < 3; ++i) {
					const int j = (i + 1) % 3;
					if (sp[i] < 0.0f) { pp[np_out] = vp[i]; pn[np_out] = np[i]; ++np_out; }
					if ((sp[i] < 0.0f) != (sp[j] < 0.0f)) {
						const float f = cross_t_cuts(active_cuts, vp[i], vp[j], sp[i], sp[j], false);
						pp[np_out] = lerp_v(vp[i], vp[j], f);
						pn[np_out] = mid_n(lerp_v(np[i], np[j], f), np[i]);
						++np_out;
					}
				}
				for (int k = 1; k < np_out - 1; ++k)
					emit_tri(pp[0], pp[k], pp[k + 1], pn[0], pn[k], pn[k + 1]);
			}
		}
		if (run >= 0) flush_run(run, t1);

		void *arr = make_out_array(result, 3, err);
		if (!arr) return;
		set_arr_v3(arr, 0, out_v);
		set_arr_v3(arr, 1, out_n);
		set_arr_uv(arr, 2, out_uv);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 2. Stage-2 Keep Cutter & Post-Processors: _cut_tri(), _skin_tris() & _emit()
// =============================================================================
struct SCache {
	struct Slot { Vec p; float s; uint32_t gen = 0; };
	std::vector<Slot> tbl;
	uint32_t mask = 0;
	uint32_t count = 0;
	uint32_t cur_gen = 1;
	explicit SCache(uint32_t pow2 = 8192u) : tbl(pow2), mask(pow2 - 1u) {}
	inline void reset() {
		++cur_gen;
		if (cur_gen == 0u) {
			for (Slot &sl : tbl) sl.gen = 0u;
			cur_gen = 1u;
		}
		count = 0u;
	}
	static inline uint32_t fbits(float x) {
		uint32_t b;
		std::memcpy(&b, &x, 4);
		return x == 0.0f ? 0u : b;
	}
	static inline uint32_t hash_v(Vec p) {
		uint32_t h = fbits(p.x) * 73856093u ^ fbits(p.y) * 19349663u ^ fbits(p.z) * 83492791u;
		h ^= h >> 16; h *= 0x7feb352du; h ^= h >> 15; h *= 0x846ca68bu; return h ^ (h >> 16);
	}
	void grow() {
		const uint32_t next_sz = uint32_t(tbl.size()) << 1u;
		std::vector<Slot> ntbl(next_sz);
		const uint32_t nmask = next_sz - 1u;
		for (const Slot &sl : tbl) {
			if (sl.gen != cur_gen) continue;
			uint32_t h = hash_v(sl.p) & nmask;
			while (ntbl[h].gen == cur_gen) h = (h + 1u) & nmask;
			ntbl[h] = sl;
		}
		tbl.swap(ntbl);
		mask = nmask;
	}
	template<class EvalFn>
	inline float get_or_eval(Vec p, EvalFn &&fn) {
		if ((count + 1u) * 2u > uint32_t(tbl.size()) && tbl.size() < (1u << 17)) grow();
		uint32_t h = hash_v(p) & mask;
		for (int probe = 0; probe < 24; ++probe) {
			Slot &sl = tbl[h];
			if (sl.gen != cur_gen) {
				sl.p = p; sl.s = fn(p); sl.gen = cur_gen;
				++count;
				return sl.s;
			}
			if (sl.p.x == p.x && sl.p.y == p.y && sl.p.z == p.z) return sl.s;
			h = (h + 1u) & mask;
		}
		return fn(p);
	}
};

struct VCache {
	struct Slot { Vec k, v; uint32_t gen = 0; };
	std::vector<Slot> tbl;
	uint32_t mask = 0;
	uint32_t count = 0;
	uint32_t cur_gen = 1;
	explicit VCache(uint32_t pow2 = 8192u) : tbl(pow2), mask(pow2 - 1u) {}
	inline void reset() {
		++cur_gen;
		if (cur_gen == 0u) {
			for (Slot &sl : tbl) sl.gen = 0u;
			cur_gen = 1u;
		}
		count = 0u;
	}
	void grow() {
		const uint32_t next_sz = uint32_t(tbl.size()) << 1u;
		std::vector<Slot> ntbl(next_sz);
		const uint32_t nmask = next_sz - 1u;
		for (const Slot &sl : tbl) {
			if (sl.gen != cur_gen) continue;
			uint32_t h = SCache::hash_v(sl.k) & nmask;
			while (ntbl[h].gen == cur_gen) h = (h + 1u) & nmask;
			ntbl[h] = sl;
		}
		tbl.swap(ntbl);
		mask = nmask;
	}
	template<class EvalFn>
	inline Vec get_or_eval(Vec p, EvalFn &&fn) {
		if ((count + 1u) * 2u > uint32_t(tbl.size()) && tbl.size() < (1u << 17)) grow();
		uint32_t h = SCache::hash_v(p) & mask;
		for (int probe = 0; probe < 24; ++probe) {
			Slot &sl = tbl[h];
			if (sl.gen != cur_gen) {
				sl.k = p; sl.v = fn(p); sl.gen = cur_gen;
				++count;
				return sl.v;
			}
			if (sl.k.x == p.x && sl.k.y == p.y && sl.k.z == p.z) return sl.v;
			h = (h + 1u) & mask;
		}
		return fn(p);
	}
};

static inline float clampf_hc(float v, float lo, float hi) {
	return v < lo ? lo : (v > hi ? hi : v);
}

static inline float smoothstep_hc(float e0, float e1, float x) {
	if (e1 <= e0) return x >= e1 ? 1.0f : 0.0f;
	const float t = clampf_hc((x - e0) / (e1 - e0), 0.0f, 1.0f);
	return t * t * (3.0f - 2.0f * t);
}

static inline float hash_h(int64_t i, int64_t j, int64_t k, int64_t s) {
	uint64_t x = (uint64_t(i) * 73856093ull) ^ (uint64_t(j) * 19349663ull)
		^ (uint64_t(k) * 83492791ull) ^ (uint64_t(s) * 2654435761ull);
	x = (x ^ (x >> 13)) * 1274126177ull;
	x = x ^ (x >> 16);
	return float(x & 0xFFFFFFull) / 16777216.0f;
}

static inline float hash_hp(Vec p, int32_t salt) {
	return hash_h(fast_floor(p.x * 7.0f), fast_floor(p.y * 7.0f), fast_floor(p.z * 7.0f), salt);
}

static inline float grad_3d(int32_t seed, int32_t ix, int32_t iy, int32_t iz, float dx, float dy, float dz) {
	uint32_t h = (uint32_t(seed) ^ (uint32_t(ix) * 501125321u) ^ (uint32_t(iy) * 1136930381u)
		^ (uint32_t(iz) * 1720413743u)) * 0x27d4eb2du;
	h ^= h >> 15;
	static const float G3[16][3] = {
		{1,1,0},{-1,1,0},{1,-1,0},{-1,-1,0},
		{1,0,1},{-1,0,1},{1,0,-1},{-1,0,-1},
		{0,1,1},{0,-1,1},{0,1,-1},{0,-1,-1},
		{1,1,0},{-1,1,0},{0,-1,1},{0,-1,-1},
	};
	const float *g = G3[h & 15u];
	return dx * g[0] + dy * g[1] + dz * g[2];
}

// Fast smooth 3D gradient noise in [-1, 1], deterministic and thread-safe.
static inline float noise_3d_fast(int32_t seed, float x, float y, float z) {
	const int32_t ix = fast_floor(x), iy = fast_floor(y), iz = fast_floor(z);
	const float fx = x - float(ix), fy = y - float(iy), fz = z - float(iz);
	const float ux = fx * fx * fx * (fx * (fx * 6.0f - 15.0f) + 10.0f);
	const float uy = fy * fy * fy * (fy * (fy * 6.0f - 15.0f) + 10.0f);
	const float uz = fz * fz * fz * (fz * (fz * 6.0f - 15.0f) + 10.0f);
	const float n000 = grad_3d(seed, ix,     iy,     iz,     fx,        fy,        fz);
	const float n100 = grad_3d(seed, ix + 1, iy,     iz,     fx - 1.0f, fy,        fz);
	const float n010 = grad_3d(seed, ix,     iy + 1, iz,     fx,        fy - 1.0f, fz);
	const float n110 = grad_3d(seed, ix + 1, iy + 1, iz,     fx - 1.0f, fy - 1.0f, fz);
	const float n001 = grad_3d(seed, ix,     iy,     iz + 1, fx,        fy,        fz - 1.0f);
	const float n101 = grad_3d(seed, ix + 1, iy,     iz + 1, fx - 1.0f, fy,        fz - 1.0f);
	const float n011 = grad_3d(seed, ix,     iy + 1, iz + 1, fx,        fy - 1.0f, fz - 1.0f);
	const float n111 = grad_3d(seed, ix + 1, iy + 1, iz + 1, fx - 1.0f, fy - 1.0f, fz - 1.0f);
	const float nx00 = n000 + (n100 - n000) * ux;
	const float nx10 = n010 + (n110 - n010) * ux;
	const float nx01 = n001 + (n101 - n001) * ux;
	const float nx11 = n011 + (n111 - n011) * ux;
	const float nxy0 = nx00 + (nx10 - nx00) * uy;
	const float nxy1 = nx01 + (nx11 - nx01) * uy;
	return clampf_hc((nxy0 + (nxy1 - nxy0) * uz) * 0.96f, -1.0f, 1.0f);
}

static inline Vec cross_v(Vec a, Vec b) {
	return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}

// Strict analytical lower bound on |eval_field(cut, p, false)| with zero simplex calls.
static inline float eval_field_abs_lb(const Cut &cut, Vec p) {
	if (cut.is_appendage && !cut.pad_aabb.has_point(p)) {
		return std::fabs(cut.big);
	}
	const Vec q = p - cut.c;
	const float qn = q.dot(cut.n);
	float s_lo, s_hi;
	if (cut.is_structure) {
		const float dx = cut.hx - std::fabs(q.x);
		const float dy = cut.hy - std::fabs(q.y);
		const float dz = cut.hz - std::fabs(q.z);
		const float d_box = std::min(dx, std::min(dy, dz));
		s_lo = d_box - 1.02f * cut.amp;
		s_hi = d_box + 1.02f * cut.amp;
	} else if (cut.transverse) {
		s_lo = qn + cut.d0 - 0.62f * cut.amp;
		s_hi = qn + cut.d0 + 0.98f * cut.amp;
	} else if (cut.is_appendage) {
		s_lo = qn + cut.d0 - 1.02f * cut.amp;
		s_hi = qn + cut.d0 + 1.02f * cut.amp;
	} else {
		const float a = q.dot(cut.u), b = q.dot(cut.v);
		float ea = std::fabs(a) / cut.hu, eb = std::fabs(b) / cut.hv;
		ea *= ea; eb *= eb;
		const float base_e = std::sqrt(std::sqrt(ea * ea + eb * eb));
		const float pen_lo = base_e > 1.065f ? std::min((base_e - 1.065f) / 0.12f, 1.0f) * cut.big : 0.0f;
		const float pen_hi = base_e > 0.935f ? std::min((base_e - 0.935f) / 0.12f, 1.0f) * cut.big : 0.0f;
		s_lo = qn + cut.d0 - 1.02f * cut.amp - pen_hi;
		s_hi = qn + cut.d0 + 1.02f * cut.amp - pen_lo;
	}
	return s_lo > 0.0f ? s_lo : (s_hi < 0.0f ? -s_hi : 0.0f);
}

static inline int nearest_cut_idx(const std::vector<Cut> &cuts, Vec p) {
	const int n = int(cuts.size());
	if (n <= 1) return 0;
	int best = 0;
	float nearest = 1e30f;
	// Pass 1: evaluate cuts whose bounding box contains p first to tighten `nearest`.
	for (int i = 0; i < n; ++i) {
		if (!cuts[i].box.has_point(p)) continue;
		const float d = std::fabs(eval_field(cuts[i], p, false));
		if (d < nearest || (d == nearest && i < best)) { nearest = d; best = i; }
	}
	// Pass 2: skip all remaining cuts whose guaranteed lower bound exceeds `nearest`.
	for (int i = 0; i < n; ++i) {
		if (cuts[i].box.has_point(p)) continue;
		const float lb = eval_field_abs_lb(cuts[i], p);
		if (lb > nearest + 1e-4f) continue;
		const float d = std::fabs(eval_field(cuts[i], p, false));
		if (d < nearest || (d == nearest && i < best)) { nearest = d; best = i; }
	}
	return best;
}

static inline Vec fold_point_eval(const std::vector<Cut> &cuts, float fine, Vec p, float s) {
	const Cut &cut = cuts[nearest_cut_idx(cuts, p)];
	const Vec q = p - cut.c;
	const float x = q.dot(cut.u) / cut.hu;
	const float y = q.dot(cut.v) / cut.hv;
	const Vec radial = cut.u * x + cut.v * y;
	const float fold = simplex2s_2d(cut.seed, x * 1.38f + 8.2f, y * 1.38f - 4.3f);
	const float buckle = simplex2s_2d(cut.seed, x * 3.8f, y * 3.8f);
	const float w = smoothstep_hc(-std::min(cut.t * 6.0f, fine), 0.0f, s);
	const float dent = smoothstep_hc(-std::min(cut.t * 13.0f, fine), 0.0f, s);
	if (cut.local_bite) {
		const float flare = std::max(0.15f, 0.45f + 0.55f * fold);
		const float out_pull = std::max(0.0f, 0.12f + 0.25f * buckle);
		return p + (radial * out_pull + cut.n * (0.65f * flare - 0.18f * buckle)) * (cut.t * 1.25f * w);
	}
	const Vec delta = radial * (0.29f + fold * 1.95f + buckle * 0.33f) + cut.n * (0.94f * fold - 0.55f * buckle);
	Vec moved = p + delta * (cut.t * 1.96f * w);
	moved = moved - radial * (cut.t * (1.13f + 0.83f * buckle) * dent * (1.0f - w));
	return moved;
}

static inline float heat_at(const Cut &cut, Vec p) {
	const float f = cut.f2 * 0.8f;
	const float h = clampf_hc(0.51f + 0.98f * noise_3d_fast(cut.seed, p.x * f + 7.0f, p.y * f - 3.0f, p.z * f), 0.0f, 1.0f);
	return h * h * (0.72f + 0.28f * hash_hp(p, 7));
}

static inline fracture::Tint shade_col(fracture::Tint col, float s, float ao_len) {
	if (s <= FAR_VAL * 0.5f) {
		return {col.r * 0.3f, col.g * 0.3f, col.b * 0.3f, col.a * 0.3f};
	}
	const float depth = clampf_hc(-s / clampf_hc(ao_len, 0.1f, 7.5f), 0.0f, 1.0f);
	const float f = 1.0f + (0.28f - 1.0f) * std::sqrt(depth);
	const float m = clampf_hc(1.0f + s / 1.6f, 0.0f, 1.0f) * 0.75f;
	const fracture::Tint soot{0.03f, 0.027f, 0.024f, 1.0f};
	const fracture::Tint lc = lerp_c(col, soot, m);
	return {lc.r * f, lc.g * f, lc.b * f, lc.a * f};
}

static inline Vec drawn_edge_pt(const Cut &cut, Vec p) {
	const float w = std::min(cut.cell, 3.6f);
	if (w <= 1e-5f) return p;
	const Vec q = p * (1.0f / w);
	const float bend = noise_3d_fast(cut.seed, q.x * 0.75f, q.y * 0.75f, q.z * 0.75f);
	const float kink = noise_3d_fast(cut.seed, q.x * 1.72f, q.y * 1.72f, q.z * 1.72f);
	const Vec off = cut.n * (0.19f + bend * 0.69f) + cut.u * (kink * 0.37f) + cut.v * (bend * 0.34f);
	return p + off * (w * 0.34f);
}

static inline void tri_put(std::vector<Vec> &cv, std::vector<Vec> &cn, std::vector<fracture::Tint> &cc,
		Vec a, Vec b, Vec c, Vec n, fracture::Tint ca, fracture::Tint cb, fracture::Tint cc_col) {
	const Vec area = cross_v(b - a, c - a);
	if (area.dot(area) < 1e-12f) return;
	if (area.dot(n) > 0.0f) {
		std::swap(b, c);
		std::swap(cb, cc_col);
	}
	cv.push_back(a); cv.push_back(b); cv.push_back(c);
	cn.push_back(n); cn.push_back(n); cn.push_back(n);
	cc.push_back(ca); cc.push_back(cb); cc.push_back(cc_col);
}

static inline void quad_raw(std::vector<Vec> &cv, std::vector<Vec> &cn, std::vector<fracture::Tint> &cc,
		Vec p0, Vec p1, Vec p2, Vec p3, Vec n, fracture::Tint c0, fracture::Tint c1) {
	tri_put(cv, cn, cc, p0, p1, p2, n, c0, c1, c1);
	tri_put(cv, cn, cc, p0, p2, p3, n, c0, c1, c0);
}

static inline void rim_put(std::vector<Vec> &tv, std::vector<Vec> &tn, std::vector<fracture::Tint> &tc,
		Vec a, Vec b, Vec c, Vec d, Vec normal, fracture::Tint left, fracture::Tint right,
		float start_v, float end_v) {
	const Vec cr = cross_v(d - a, c - b);
	const float cr2 = cr.dot(cr);
	if (cr2 > 1e-12f) {
		const Vec facet = cr * (1.0f / std::sqrt(cr2));
		normal = facet.dot(normal) > 0.0f ? facet : (facet * -1.0f);
	}
	left.b = start_v;
	right.b = start_v;
	const fracture::Tint l{left.r, left.g, end_v, 1.0f};
	const fracture::Tint r{right.r, right.g, end_v, 1.0f};
	tri_put(tv, tn, tc, a, b, d, normal, left, right, r);
	tri_put(tv, tn, tc, a, d, c, normal, left, r, l);
}

struct CutTrisResult {
	std::vector<Vec> kv, kn, sv;
	std::vector<fracture::Tint> kc, sc;
	std::vector<float> ks;
	std::vector<int32_t> tri_ends;
};

static inline uint32_t cache_pow2(int verts, uint32_t max_sz = 65536u) {
	uint32_t sz = 256u;
	const uint32_t want = uint32_t(verts > 0 ? verts : 0) * 2u;
	while (sz < want && sz < max_sz) sz <<= 1u;
	return sz;
}

static void cut_tris_core(View<Vec> in_v, View<Vec> in_n, View<fracture::Tint> in_c, bool has_c,
		const std::vector<Cut> &cuts, float emax, float fine_band, bool smooth, bool want_segs,
		bool fast_classify, CutTrisResult &out, SCache *ext_scache = nullptr) {
	std::vector<const Cut *> tri_cuts;
	tri_cuts.reserve(cuts.size());

	const float band = smooth ? 0.0f : fine_band;
	const float lip = smooth ? 1.25f : 1.65f;
	const float emax2 = emax * emax;
	const float emax2_4 = 4.0f * emax2;
	const float emax2_9 = 9.0f * emax2;
	const float emax2_15 = 1.5f * emax2;

	SCache local_scache(ext_scache ? 16u : cache_pow2(in_v.n));
	SCache &scache = ext_scache ? *ext_scache : local_scache;
	auto eval_s = [&](Vec p) {
		float s = FAR_VAL;
		for (const Cut *ck : tri_cuts) s = std::max(s, field_in_box_pruned(*ck, p, smooth, s));
		return s;
	};

	out.kv.reserve(size_t(in_v.n) * 2);
	out.kn.reserve(size_t(in_v.n) * 2);
	out.ks.reserve(size_t(in_v.n / 3) * 8);
	out.tri_ends.reserve(size_t(in_v.n / 3) * 2);
	if (has_c) out.kc.reserve(size_t(in_v.n) * 2);

	struct Item {
		Vec a, b, c, na, nb, nc;
		fracture::Tint ca, cb, cc;
		float sa, sb, sc;
	};
	std::vector<Item> stack;
	stack.reserve(256);
	const fracture::Tint WHITE{1.0f, 1.0f, 1.0f, 1.0f};

	const int ntri = in_v.n / 3;
	for (int t = 0; t < ntri; ++t) {
		const Vec va = in_v[t * 3], vb = in_v[t * 3 + 1], vc = in_v[t * 3 + 2];
		const Vec na0 = in_n[t * 3], nb0 = in_n[t * 3 + 1], nc0 = in_n[t * 3 + 2];
		const fracture::Tint ca0 = has_c ? in_c[t * 3] : WHITE;
		const fracture::Tint cb0 = has_c ? in_c[t * 3 + 1] : WHITE;
		const fracture::Tint cc0 = has_c ? in_c[t * 3 + 2] : WHITE;

		// Any point inside this triangle (or any child subdivision) lies in t_bb,
		// so non-transverse cuts not intersecting t_bb always return FAR_VAL.
		const Box t_bb = tri_box(va, vb, vc);
		tri_cuts.clear();
		for (const auto &ck : cuts) {
			if (ck.transverse || ck.box.intersects(t_bb)) tri_cuts.push_back(&ck);
		}
		if (tri_cuts.empty()) {
			out.kv.push_back(va); out.kv.push_back(vb); out.kv.push_back(vc);
			out.kn.push_back(na0); out.kn.push_back(nb0); out.kn.push_back(nc0);
			if (has_c) { out.kc.push_back(ca0); out.kc.push_back(cb0); out.kc.push_back(cc0); }
			out.ks.push_back(FAR_VAL); out.ks.push_back(FAR_VAL); out.ks.push_back(FAR_VAL); out.ks.push_back(0.0f);
			out.tri_ends.push_back(int32_t(out.kv.size() / 3));
			out.tri_ends.push_back(int32_t(out.sv.size() / 4));
			continue;
		}

		// Fast analytic drop before touching SCache or simplex noise.
		if (fast_classify) {
			bool drop0 = false;
			for (const Cut *ck : tri_cuts) {
				if (tri_classify_cut(*ck, va, vb, vc, t_bb) > 0) { drop0 = true; break; }
			}
			if (drop0) {
				out.tri_ends.push_back(int32_t(out.kv.size() / 3));
				out.tri_ends.push_back(int32_t(out.sv.size() / 4));
				continue;
			}
		}

		stack.clear();
		stack.push_back({
			va, vb, vc, na0, nb0, nc0, ca0, cb0, cc0,
			scache.get_or_eval(va, eval_s),
			scache.get_or_eval(vb, eval_s),
			scache.get_or_eval(vc, eval_s),
		});
		int splits = 0;
		while (!stack.empty()) {
			const Item x = stack.back();
			stack.pop_back();
			const float lab = dist2(x.a, x.b), lbc = dist2(x.b, x.c), lca = dist2(x.c, x.a);
			const float l2 = std::max(lab, std::max(lbc, lca));
			bool all_out = false;
			if (fast_classify && l2 > emax2) {
				const Box bb = tri_box(x.a, x.b, x.c);
				bool any_zero = false, drop = false;
				for (const Cut *ck : tri_cuts) {
					const int cls = tri_classify_cut(*ck, x.a, x.b, x.c, bb);
					if (cls > 0) { drop = true; break; }
					if (cls == 0) any_zero = true;
				}
				if (drop) continue;
				all_out = !any_zero;
			}
			const float sa = x.sa;
			const float sb = x.sb;
			const float sv_c = x.sc;
			if (l2 > emax2 && splits < 4096) {
				const float lm = std::sqrt(l2) * lip;
				const float smax = std::max(sa, std::max(sb, sv_c));
				const float smin = std::min(sa, std::min(sb, sv_c));
				bool split = false;
				if (all_out) {
					// Strictly outside every cut's removal surface: never crosses S == 0,
					// so only subdivide coarsely for smooth scorch/AO shading.
					const float coarse_lim2 = smooth ? emax2_9 : emax2_4;
					if (l2 > coarse_lim2 && (smax > -(lm + band) || smin <= FAR_VAL * 0.5f)) {
						const Box bb = tri_box(x.a, x.b, x.c);
						for (const Cut *ck : tri_cuts) {
							if (ck->box.intersects(bb)) { split = true; break; }
						}
					}
				} else if (smin <= FAR_VAL * 0.5f) {
					const Box bb = tri_box(x.a, x.b, x.c);
					for (const Cut *ck : tri_cuts) {
						if (ck->box.intersects(bb)) { split = true; break; }
					}
				} else {
					split = smax > -(lm + (l2 > emax2_4 ? band : 0.0f)) && smin < lm;
				}
				if (!split && !all_out && smax < 0.0f && l2 > emax2_15) {
					const Vec cm = (x.a + x.b + x.c) * (1.0f / 3.0f);
					if (scache.get_or_eval(cm, eval_s) >= 0.0f) split = true;
				}
				if (split) {
					++splits;
					if (lab >= lbc && lab >= lca) {
						const Vec m = (x.a + x.b) * 0.5f, nm = mid_n(x.na, x.nb);
						const auto cm = lerp_c(x.ca, x.cb, 0.5f);
						const float sm = scache.get_or_eval(m, eval_s);
						stack.push_back({x.a, m, x.c, x.na, nm, x.nc, x.ca, cm, x.cc, sa, sm, sv_c});
						stack.push_back({m, x.b, x.c, nm, x.nb, x.nc, cm, x.cb, x.cc, sm, sb, sv_c});
					} else if (lbc >= lca) {
						const Vec m = (x.b + x.c) * 0.5f, nm = mid_n(x.nb, x.nc);
						const auto cm = lerp_c(x.cb, x.cc, 0.5f);
						const float sm = scache.get_or_eval(m, eval_s);
						stack.push_back({x.a, x.b, m, x.na, x.nb, nm, x.ca, x.cb, cm, sa, sb, sm});
						stack.push_back({x.a, m, x.c, x.na, nm, x.nc, x.ca, cm, x.cc, sa, sm, sv_c});
					} else {
						const Vec m = (x.c + x.a) * 0.5f, nm = mid_n(x.nc, x.na);
						const auto cm = lerp_c(x.cc, x.ca, 0.5f);
						const float sm = scache.get_or_eval(m, eval_s);
						stack.push_back({x.a, x.b, m, x.na, x.nb, nm, x.ca, x.cb, cm, sa, sb, sm});
						stack.push_back({m, x.b, x.c, nm, x.nb, x.nc, cm, x.cb, x.cc, sm, sb, sv_c});
					}
					continue;
				}
			}
			if (sa >= 0.0f && sb >= 0.0f && sv_c >= 0.0f) continue;
			if (sa < 0.0f && sb < 0.0f && sv_c < 0.0f) {
				out.kv.push_back(x.a); out.kv.push_back(x.b); out.kv.push_back(x.c);
				out.kn.push_back(x.na); out.kn.push_back(x.nb); out.kn.push_back(x.nc);
				if (has_c) { out.kc.push_back(x.ca); out.kc.push_back(x.cb); out.kc.push_back(x.cc); }
				out.ks.push_back(sa); out.ks.push_back(sb); out.ks.push_back(sv_c); out.ks.push_back(0.0f);
				continue;
			}
			// Clip leaf (keep S < 0)
			const Vec vp[3] = {x.a, x.b, x.c};
			const Vec np[3] = {x.na, x.nb, x.nc};
			const fracture::Tint cp[3] = {x.ca, x.cb, x.cc};
			const float sp[3] = {sa, sb, sv_c};
			Vec pp[4], pn[4], cross[4];
			fracture::Tint pc[4];
			float ps[4];
			int np_out = 0, ncross = 0, nout = 0;
			Vec outp{0.0f, 0.0f, 0.0f};
			for (int i = 0; i < 3; ++i) {
				const int j = (i + 1) % 3;
				if (sp[i] < 0.0f) {
					pp[np_out] = vp[i]; pn[np_out] = np[i]; pc[np_out] = cp[i]; ps[np_out] = sp[i]; ++np_out;
				} else {
					outp = outp + vp[i]; ++nout;
				}
				if ((sp[i] < 0.0f) != (sp[j] < 0.0f)) {
					const float f = cross_t_cuts(tri_cuts, vp[i], vp[j], sp[i], sp[j], smooth);
					const Vec q = lerp_v(vp[i], vp[j], f);
					pp[np_out] = q;
					pn[np_out] = mid_n(lerp_v(np[i], np[j], f), np[i]);
					pc[np_out] = lerp_c(cp[i], cp[j], f);
					ps[np_out] = 0.0f;
					++np_out;
					if (ncross < 4) cross[ncross++] = q;
				}
			}
			for (int k = 1; k < np_out - 1; ++k) {
				out.kv.push_back(pp[0]); out.kv.push_back(pp[k]); out.kv.push_back(pp[k + 1]);
				out.kn.push_back(pn[0]); out.kn.push_back(pn[k]); out.kn.push_back(pn[k + 1]);
				if (has_c) { out.kc.push_back(pc[0]); out.kc.push_back(pc[k]); out.kc.push_back(pc[k + 1]); }
				out.ks.push_back(ps[0]); out.ks.push_back(ps[k]); out.ks.push_back(ps[k + 1]); out.ks.push_back(1.0f);
			}
			if (want_segs && ncross == 2 && nout > 0) {
				const Vec q0 = cross[0], q1 = cross[1];
				const Vec fn = norm_safe(x.na + x.nb + x.nc, x.na);
				Vec e = q1 - q0;
				const float el2 = e.dot(e);
				if (el2 >= 1e-10f) {
					e = e * (1.0f / std::sqrt(el2));
					Vec od = outp * (1.0f / float(nout)) - (q0 + q1) * 0.5f;
					od = od - e * od.dot(e);
					od = od - fn * od.dot(fn);
					const float odl2 = od.dot(od);
					if (odl2 >= 1e-10f) {
						od = od * (1.0f / std::sqrt(odl2));
						out.sv.push_back(q0); out.sv.push_back(q1); out.sv.push_back(fn); out.sv.push_back(od);
						if (has_c) out.sc.push_back(pc[0]);
					}
				}
			}
		}
		out.tri_ends.push_back(int32_t(out.kv.size() / 3));
		out.tri_ends.push_back(int32_t(out.sv.size() / 4));
	}
}

void cut_tris_keep(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto in_v = a.vectors(), in_n = a.vectors();
		const auto in_c = a.read<fracture::Tint>(fracture::COLOR, fracture::color_at);
		const auto cf = a.floats();
		const auto ci = a.ints();
		const float emax = float(a.scalar());
		const float fine_band = float(a.scalar());
		const bool smooth = a.count() != 0;
		const bool want_segs = a.count() != 0;
		if (a.remaining || in_v.n != in_n.n || in_v.n % 3 != 0
				|| !std::isfinite(emax) || !(emax > 0.0f) || !std::isfinite(fine_band) || fine_band < 0.0f) throw Invalid{};
		if (in_c.n != 0 && in_c.n != in_v.n) throw Invalid{};
		const bool has_c = in_c.n == in_v.n && in_c.n > 0;
		for (int i = 0; i < in_v.n; ++i) {
			if (!finite3(in_v[i]) || !finite3(in_n[i])) throw Invalid{};
			if (has_c) {
				const auto col = in_c[i];
				if (!std::isfinite(col.r) || !std::isfinite(col.g) || !std::isfinite(col.b) || !std::isfinite(col.a)) throw Invalid{};
			}
		}
		const auto cuts = unpack_cuts(cf, ci);
		if (cuts.empty()) throw Invalid{};

		CutTrisResult res;
		cut_tris_core(in_v, in_n, in_c, has_c, cuts, emax, fine_band, smooth, want_segs, true, res);

		void *arr = make_out_array(result, 7, err);
		if (!arr) return;
		set_arr_v3(arr, 0, res.kv);
		set_arr_v3(arr, 1, res.kn);
		set_arr_col(arr, 2, res.kc);
		set_arr_f32(arr, 3, res.ks);
		set_arr_v3(arr, 4, res.sv);
		set_arr_col(arr, 5, res.sc);
		set_arr_i32(arr, 6, res.tri_ends);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 2b. Full Stage-2 Skin Post-Processor: replaces HullFracture._skin_tris() loop
// =============================================================================
void cut_skin_stage2(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto in_v = a.vectors(), in_n = a.vectors();
		const auto cf = a.floats();
		const auto ci = a.ints();
		const auto pf = a.floats();
		const bool shell = a.count() != 0;
		const bool want_ribs = a.count() != 0;
		if (a.remaining || in_v.n != in_n.n || in_v.n % 3 != 0 || pf.n != 13) throw Invalid{};
		for (int i = 0; i < 13; ++i) {
			if (!std::isfinite(pf[i])) throw Invalid{};
		}
		for (int i = 0; i < in_v.n; ++i) {
			if (!finite3(in_v[i]) || !finite3(in_n[i])) throw Invalid{};
		}
		const fracture::Tint base{pf[0], pf[1], pf[2], pf[3]};
		const fracture::Tint charred{0.03f, 0.027f, 0.024f, base.a};
		const float scale = pf[4], fine = pf[5], band = pf[6], ao = pf[7];
		const float th = pf[8], scorch = pf[9], reach = pf[10], plain = pf[11], emax = pf[12];
		if (!(scale > 0.0f) || fine < 0.0f || band < 0.0f || !(ao > 0.0f) || th < 0.0f || !(scorch > 0.0f) || !(emax > 0.0f)) throw Invalid{};

		const auto cuts = unpack_cuts(cf, ci);
		if (cuts.empty()) throw Invalid{};

		CutTrisResult cr;
		const View<fracture::Tint> empty_c{};
		cut_tris_core(in_v, in_n, empty_c, false, cuts, scale, fine, false, shell, true, cr);

		std::vector<Vec> ov, on, tv, tn, seg_v;
		std::vector<fracture::Tint> ot, tc;
		std::vector<float> seg_f;
		std::vector<int32_t> seg_i;
		ov.reserve(cr.kv.size());
		on.reserve(cr.kn.size());
		ot.reserve(cr.kv.size());
		if (shell) {
			tv.reserve(cr.kv.size() / 2 + cr.sv.size() * 6);
			tn.reserve(cr.kv.size() / 2 + cr.sv.size() * 6);
			tc.reserve(cr.kv.size() / 2 + cr.sv.size() * 6);
		}

		VCache fold_cache(cache_pow2(int(cr.kv.size())));
		const int32_t seed0 = cuts[0].seed;
		const float inv_scorch = 1.0f / scorch;
		const float inv_ao = 1.0f / ao;
		const float inv_lip = th > 1e-6f ? (1.0f / (th * 4.2f)) : 0.0f;
		const float peel_min_len2 = (emax * 0.43f) * (emax * 0.43f);

		const int n_in = int(cr.tri_ends.size()) / 2;
		int k_cur = 0, s_cur = 0;
		for (int ti = 0; ti < n_in; ++ti) {
			const int k_end = cr.tri_ends[ti * 2];
			const int s_end = cr.tri_ends[ti * 2 + 1];
			for (int ki = k_cur; ki < k_end; ++ki) {
				const float s0 = cr.ks[ki * 4], s1 = cr.ks[ki * 4 + 1], s2 = cr.ks[ki * 4 + 2];
				const float smax = std::max(s0, std::max(s1, s2));
				Vec p0 = cr.kv[ki * 3], p1 = cr.kv[ki * 3 + 1], p2 = cr.kv[ki * 3 + 2];
				const Vec n0 = cr.kn[ki * 3], n1 = cr.kn[ki * 3 + 1], n2 = cr.kn[ki * 3 + 2];
				if (smax <= plain) {
					ov.push_back(p0); ov.push_back(p1); ov.push_back(p2);
					on.push_back(n0); on.push_back(n1); on.push_back(n2);
					ot.push_back(base); ot.push_back(base); ot.push_back(base);
					continue;
				}
				Vec tilt{0.0f, 0.0f, 0.0f};
				Vec crease{0.0f, 0.0f, 0.0f};
				bool has_tilt = false, has_crease = false;
				if (smax > -reach) {
					const Vec old_n = norm_safe(cross_v(p2 - p0, p1 - p0), Vec{0.0f, 0.0f, 0.0f});
					p0 = fold_cache.get_or_eval(p0, [&](Vec p) { return fold_point_eval(cuts, fine, p, s0); });
					p1 = fold_cache.get_or_eval(p1, [&](Vec p) { return fold_point_eval(cuts, fine, p, s1); });
					p2 = fold_cache.get_or_eval(p2, [&](Vec p) { return fold_point_eval(cuts, fine, p, s2); });
					const Vec bent_n = norm_safe(cross_v(p2 - p0, p1 - p0), Vec{0.0f, 0.0f, 0.0f});
					const float d = old_n.dot(bent_n);
					if (d > 0.1f) {
						tilt = (bent_n - old_n) * (0.51f + 0.39f * (1.0f - d));
						has_tilt = true;
					} else if (bent_n.dot(bent_n) > 1e-8f) {
						crease = bent_n;
						has_crease = true;
					}
				}
				const Vec pts[3] = {p0, p1, p2};
				const Vec nms[3] = {n0, n1, n2};
				const float svals[3] = {s0, s1, s2};
				Vec out_nms[3];
				for (int v = 0; v < 3; ++v) {
					const float sv = svals[v];
					const Vec p = pts[v];
					float m = 0.0f;
					if (sv > -scorch) {
						m = clampf_hc(1.0f + sv * inv_scorch, 0.0f, 1.0f);
						const float n3 = noise_3d_fast(seed0, p.x * 0.32f, p.y * 0.32f, p.z * 0.32f);
						m *= clampf_hc(0.94f + 0.51f * n3, 0.35f, 1.0f);
					}
					Vec nm = nms[v];
					if (has_crease) nm = crease;
					else if (has_tilt) nm = norm_safe(nm + tilt, nm);
					out_nms[v] = nm;
					ov.push_back(p);
					on.push_back(nm);
					ot.push_back(lerp_c(base, charred, m));
				}
				if (shell && smax > -band) {
					const Vec lin[3] = {p0 - n0 * th, p1 - n1 * th, p2 - n2 * th};
					const Vec area = cross_v(lin[1] - lin[0], lin[2] - lin[0]);
					const float al2 = area.dot(area);
					if (al2 > 1e-12f) {
						const Vec facet = area * (1.0f / std::sqrt(al2));
						static const int ORD[3] = {0, 2, 1};
						for (int oi = 0; oi < 3; ++oi) {
							const int v = ORD[oi];
							Vec ln = out_nms[v] * -1.0f;
							if (ln.dot(facet) < 0.67f) ln = facet;
							const float sv = svals[v];
							const Vec p = pts[v];
							const float lip = std::max(0.0f, 1.0f + sv * inv_lip);
							const float h = lip > 0.0f ? heat_at(cuts[nearest_cut_idx(cuts, p)], p) : 0.0f;
							const float exposed = std::max(0.0f, 1.0f + sv * inv_ao);
							tv.push_back(lin[v]);
							tn.push_back(ln);
							tc.push_back({h, lip, exposed, 0.95f});
						}
					}
				}
			}
			if (shell && s_end > s_cur) {
				for (int si_k = s_cur; si_k < s_end; ++si_k) {
					const Vec sq0 = cr.sv[si_k * 4], sq1 = cr.sv[si_k * 4 + 1];
					const Vec fn = cr.sv[si_k * 4 + 2], od = cr.sv[si_k * 4 + 3];
					const int pi = nearest_cut_idx(cuts, (sq0 + sq1) * 0.5f);
					const Cut &patch = cuts[pi];
					const Vec q0 = fold_cache.get_or_eval(sq0, [&](Vec p) { return fold_point_eval(cuts, fine, p, 0.0f); });
					const Vec q1 = fold_cache.get_or_eval(sq1, [&](Vec p) { return fold_point_eval(cuts, fine, p, 0.0f); });
					const float h0 = heat_at(patch, q0);
					const float h1 = heat_at(patch, q1);
					const fracture::Tint c0{h0, hash_hp(q0, 9), 0.0f, 1.0f};
					const fracture::Tint c1{h1, hash_hp(q1, 9), 0.0f, 1.0f};
					const Vec b0 = q0 - fn * th;
					const Vec b1 = q1 - fn * th;
					const Vec inset0 = patch.n * (th * (0.155f + c0.g * 0.36f));
					const Vec inset1 = patch.n * (th * (0.155f + c1.g * 0.36f));
					const Vec a0 = q0 - fn * (th * 0.22f) - inset0;
					const Vec a1 = q1 - fn * (th * 0.22f) - inset1;
					const Vec d0 = b0 + fn * (th * 0.18f) - inset0;
					const Vec d1 = b1 + fn * (th * 0.18f) - inset1;
					const int32_t ov_end = int32_t(ov.size());
					const int32_t tv_before = int32_t(tv.size());
					rim_put(tv, tn, tc, q0, q1, a0, a1, norm_safe(od - fn, od), c0, c1, 0.0f, 0.22f);
					rim_put(tv, tn, tc, a0, a1, d0, d1, od, c0, c1, 0.22f, 0.82f);
					rim_put(tv, tn, tc, d0, d1, b0, b1, norm_safe(od + fn, od), c0, c1, 0.82f, 1.0f);
					const int32_t tv_after = int32_t(tv.size());

					int32_t sflags = 0;
					if (want_ribs && (patch.local_bite || std::fabs(fn.dot(patch.n)) <= 0.46f)) {
						const Vec axis = std::fabs(fn.dot(patch.v)) > std::fabs(fn.dot(patch.u)) ? patch.u : patch.v;
						const float pitch = patch.cell * 0.94f;
						if (pitch > 1e-5f) {
							const float u0 = b0.dot(axis) / pitch;
							const float v0 = b1.dot(axis) / pitch;
							if (std::floor(u0) != std::floor(v0)) sflags |= 1;
						}
					}
					const Vec mid = (q0 + q1) * 0.5f;
					if (hash_hp(mid, 11) < 0.083f && dist2(q0, q1) > peel_min_len2) sflags |= 2;
					if (sflags != 0) {
						seg_v.push_back(q0); seg_v.push_back(q1); seg_v.push_back(fn); seg_v.push_back(od);
						seg_f.push_back(h0); seg_f.push_back(h1);
						seg_i.push_back(pi); seg_i.push_back(sflags);
						seg_i.push_back(ov_end); seg_i.push_back(tv_before); seg_i.push_back(tv_after);
					}
				}
			}
			k_cur = k_end;
			s_cur = s_end;
		}

		void *arr = make_out_array(result, 9, err);
		if (!arr) return;
		set_arr_v3(arr, 0, ov);
		set_arr_v3(arr, 1, on);
		set_arr_col(arr, 2, ot);
		set_arr_v3(arr, 3, tv);
		set_arr_v3(arr, 4, tn);
		set_arr_col(arr, 5, tc);
		set_arr_v3(arr, 6, seg_v);
		set_arr_f32(arr, 7, seg_f);
		set_arr_i32(arr, 8, seg_i);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 2c. Full Stage-2 Interior Emit Processor: replaces HullFracture._emit() loop
// =============================================================================
void emit_tris_stage2(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto in_v = a.vectors(), in_n = a.vectors();
		const auto in_c = a.read<fracture::Tint>(fracture::COLOR, fracture::color_at);
		const auto cf = a.floats();
		const auto ci = a.ints();
		const auto pf = a.floats();
		const int64_t flags = a.count();
		if (a.remaining || in_v.n != in_n.n || in_v.n != in_c.n || in_v.n % 3 != 0 || pf.n != 4) throw Invalid{};
		for (int i = 0; i < 4; ++i) {
			if (!std::isfinite(pf[i])) throw Invalid{};
		}
		const float emax = pf[0], fine = pf[1], ao = pf[2], edge = pf[3];
		if (!(emax > 0.0f) || fine < 0.0f || !(ao > 0.0f) || edge < 0.0f) throw Invalid{};
		for (int i = 0; i < in_v.n; ++i) {
			if (!finite3(in_v[i]) || !finite3(in_n[i])) throw Invalid{};
			const auto col = in_c[i];
			if (!std::isfinite(col.r) || !std::isfinite(col.g) || !std::isfinite(col.b) || !std::isfinite(col.a)) throw Invalid{};
		}
		const auto cuts = unpack_cuts(cf, ci);
		if (cuts.empty()) throw Invalid{};

		const bool inner = (flags & 1) != 0;
		const bool glow = (flags & 2) != 0;
		const bool panel = (flags & 4) != 0;
		const bool want_straps = (flags & 8) != 0;
		const bool want_returns = (flags & 16) != 0;

		CutTrisResult cr;
		cut_tris_core(in_v, in_n, in_c, true, cuts, emax, fine, true, edge > 0.0f, true, cr);

		std::vector<Vec> ch_v, ch_n, ins_v, ins_n, tv, tn, strap_v, frame_v;
		std::vector<fracture::Tint> ch_c, ins_c, tc;
		std::vector<float> frame_f;
		ch_v.reserve(cr.kv.size());
		ch_n.reserve(cr.kv.size());
		ch_c.reserve(cr.kv.size());
		if (inner && !glow) {
			ins_v.reserve(cr.kv.size() / 2);
			ins_n.reserve(cr.kv.size() / 2);
			ins_c.reserve(cr.kv.size() / 2);
		}

		const bool bend = panel && !cr.sv.empty();
		const int nk = int(cr.kv.size()) / 3;
		const float inner_lim = -emax * 1.5f;
		for (int ki = 0; ki < nk; ++ki) {
			Vec p[3] = {cr.kv[ki * 3], cr.kv[ki * 3 + 1], cr.kv[ki * 3 + 2]};
			Vec nm[3] = {cr.kn[ki * 3], cr.kn[ki * 3 + 1], cr.kn[ki * 3 + 2]};
			const fracture::Tint col0[3] = {cr.kc[ki * 3], cr.kc[ki * 3 + 1], cr.kc[ki * 3 + 2]};
			const float s[3] = {cr.ks[ki * 4], cr.ks[ki * 4 + 1], cr.ks[ki * 4 + 2]};
			const bool was_cut = cr.ks[ki * 4 + 3] > 0.5f;
			if (bend && was_cut) {
				for (int v = 0; v < 3; ++v) {
					if (s[v] == 0.0f) p[v] = drawn_edge_pt(cuts[nearest_cut_idx(cuts, p[v])], p[v]);
				}
				const Vec fn = norm_safe(cross_v(p[2] - p[0], p[1] - p[0]), nm[0]);
				if (want_straps && std::fabs(nm[0].z) > 0.99f && fn.dot(nm[0]) > 0.63f) {
					strap_v.push_back(p[0]); strap_v.push_back(p[1]); strap_v.push_back(p[2]); strap_v.push_back(fn);
				}
				if (fn.dot(nm[0]) > 0.12f) {
					for (int v = 0; v < 3; ++v) {
						if (s[v] == 0.0f) nm[v] = norm_safe(lerp_v(nm[v], fn, 0.58f), nm[v]);
					}
				}
			}
			for (int v = 0; v < 3; ++v) {
				fracture::Tint c = glow ? col0[v] : shade_col(col0[v], s[v], ao);
				if (panel) c.a = 0.0f;
				ch_v.push_back(p[v]); ch_n.push_back(nm[v]); ch_c.push_back(c);
			}
			if (inner && !glow && (was_cut || std::max(s[0], std::max(s[1], s[2])) > inner_lim)) {
				static const int ORD[3] = {0, 2, 1};
				for (int oi = 0; oi < 3; ++oi) {
					const int v = ORD[oi];
					const fracture::Tint dc{col0[v].r * 0.3f, col0[v].g * 0.3f, col0[v].b * 0.3f, col0[v].a * 0.3f};
					ins_v.push_back(p[v]);
					ins_n.push_back(nm[v] * -1.0f);
					ins_c.push_back(shade_col(dc, s[v], ao));
				}
			}
		}

		if (edge > 0.0f) {
			const int ns = int(cr.sv.size()) / 4;
			const float ret_lim2 = edge * edge * 7.0f;
			for (int si_k = 0; si_k < ns; ++si_k) {
				Vec q0 = cr.sv[si_k * 4], q1 = cr.sv[si_k * 4 + 1];
				const Vec fn = cr.sv[si_k * 4 + 2], od = cr.sv[si_k * 4 + 3];
				if (bend) {
					q0 = drawn_edge_pt(cuts[nearest_cut_idx(cuts, q0)], q0);
					q1 = drawn_edge_pt(cuts[nearest_cut_idx(cuts, q1)], q1);
				}
				const fracture::Tint sc0 = cr.sc[si_k];
				const fracture::Tint c85{sc0.r * 0.85f, sc0.g * 0.85f, sc0.b * 0.85f, sc0.a * 0.85f};
				const fracture::Tint col = shade_col(c85, -2.0f, ao);
				if (bend && want_returns && dist2(q0, q1) > ret_lim2) {
					const float pick = hash_hp((q0 + q1) * 0.5f, 274);
					if (pick < 0.45f) {
						frame_v.push_back(q0); frame_v.push_back(q1); frame_v.push_back(fn); frame_v.push_back(od);
						frame_f.push_back(pick);
					}
				}
				if (bend && hash_hp(q0, 273) < 0.42f) {
					const fracture::Tint heat{0.31f + 0.56f * hash_hp(q0, 197), 0.43f, 0.06f, 1.0f};
					const fracture::Tint heat_r{heat.r * 0.48f, 0.57f, 0.97f, 1.0f};
					rim_put(tv, tn, tc, q0, q1, q0 - fn * edge, q1 - fn * edge, od, heat, heat_r, 0.0f, 1.0f);
					continue;
				}
				if (glow) {
					quad_raw(ins_v, ins_n, ins_c, q0, q1, q1 - fn * edge, q0 - fn * edge, od, col, col);
				} else {
					quad_raw(ch_v, ch_n, ch_c, q0, q1, q1 - fn * edge, q0 - fn * edge, od, col, col);
				}
			}
		}

		void *arr = make_out_array(result, 12, err);
		if (!arr) return;
		set_arr_v3(arr, 0, ch_v);
		set_arr_v3(arr, 1, ch_n);
		set_arr_col(arr, 2, ch_c);
		set_arr_v3(arr, 3, ins_v);
		set_arr_v3(arr, 4, ins_n);
		set_arr_col(arr, 5, ins_c);
		set_arr_v3(arr, 6, tv);
		set_arr_v3(arr, 7, tn);
		set_arr_col(arr, 8, tc);
		set_arr_v3(arr, 9, strap_v);
		set_arr_v3(arr, 10, frame_v);
		set_arr_f32(arr, 11, frame_f);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 3. Removed Chunk Extractor: replaces HullFracture.extract_chunk_piece() loop
// =============================================================================
void extract_chunk_tris(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto verts = a.vectors(), norms = a.vectors();
		const auto cf = a.floats();
		const auto ci = a.ints();
		const bool solid_key = a.count() != 0;
		const bool clip_key = a.count() != 0;
		const float scale = float(a.scalar());
		if (a.remaining || verts.n != norms.n || verts.n % 3 != 0 || !std::isfinite(scale) || !(scale > 0.0f)) throw Invalid{};
		for (int i = 0; i < verts.n; ++i) {
			if (!finite3(verts[i]) || !finite3(norms[i])) throw Invalid{};
		}
		const auto cuts = unpack_cuts(cf, ci);
		if (cuts.empty()) throw Invalid{};
		const Cut &cut = cuts[0];
		const int n_excl = int(cuts.size()) - 1;

		auto is_excluded = [&](Vec p) {
			for (int k = 1; k <= n_excl; ++k) {
				if (field_in_box(cuts[k], p, false) >= 0.0f) return true;
			}
			return false;
		};

		const Box &reg = cut.box;
		const float emax2 = scale * scale;
		const float classify_lim2 = emax2 * 6.25f;
		const float core_amp = std::max(cut.amp * 1.15f, 0.35f);
		const float min_r = std::min(cut.hu, cut.hv);
		const float ch_lim2 = (min_r * 0.25f) * (min_r * 0.25f);

		std::vector<Vec> rv, rn, sv;
		std::vector<float> rs;
		struct RItem { Vec a, b, c, na, nb, nc; float sa, sb, sc; };
		std::vector<RItem> stack;
		stack.reserve(256);

		const int ntri = verts.n / 3;
		for (int t = 0; t < ntri; ++t) {
			const Vec va = verts[t * 3], vb = verts[t * 3 + 1], vc = verts[t * 3 + 2];
			const float tx0 = std::min(va.x, std::min(vb.x, vc.x));
			const float tx1 = std::max(va.x, std::max(vb.x, vc.x));
			if (tx1 < reg.x0 || tx0 > reg.x1) continue;
			const float ty0 = std::min(va.y, std::min(vb.y, vc.y));
			const float ty1 = std::max(va.y, std::max(vb.y, vc.y));
			if (ty1 < reg.y0 || ty0 > reg.y1) continue;
			const float tz0 = std::min(va.z, std::min(vb.z, vc.z));
			const float tz1 = std::max(va.z, std::max(vb.z, vc.z));
			if (tz1 < reg.z0 || tz0 > reg.z1) continue;

			const Vec na0 = norms[t * 3], nb0 = norms[t * 3 + 1], nc0 = norms[t * 3 + 2];
			if (!clip_key && tx0 >= reg.x0 && tx1 <= reg.x1 && ty0 >= reg.y0 && ty1 <= reg.y1 && tz0 >= reg.z0 && tz1 <= reg.z1) {
				const float tl2 = std::max(dist2(va, vb), std::max(dist2(vb, vc), dist2(vc, va)));
				if (tl2 <= emax2) {
					const Vec mid_d = (va + vb + vc) * (1.0f / 3.0f);
					const float sm_d = field_in_box(cut, mid_d, false);
					if (sm_d >= 0.0f && (n_excl == 0 || !is_excluded(mid_d))) {
						rv.push_back(va); rv.push_back(vb); rv.push_back(vc);
						rn.push_back(na0); rn.push_back(nb0); rn.push_back(nc0);
						rs.push_back(sm_d); rs.push_back(sm_d); rs.push_back(sm_d);
					}
					continue;
				}
			}
			const Box tb{tx0, ty0, tz0, tx1, ty1, tz1};
			if (tri_classify_cut(cut, va, vb, vc, tb) < 0) continue;

			stack.clear();
			stack.push_back({va, vb, vc, na0, nb0, nc0,
				field_in_box(cut, va, false), field_in_box(cut, vb, false), field_in_box(cut, vc, false)});
			int iters = 0;
			while (!stack.empty() && iters < 4096) {
				++iters;
				const RItem x = stack.back();
				stack.pop_back();
				const float lab = dist2(x.a, x.b), lbc = dist2(x.b, x.c), lca = dist2(x.c, x.a);
				const float l2 = std::max(lab, std::max(lbc, lca));
				int cls = 0;
				if (l2 > classify_lim2) {
					const Box sbb = tri_box(x.a, x.b, x.c);
					cls = tri_classify_cut(cut, x.a, x.b, x.c, sbb);
					if (cls < 0) continue;
					if (cls > 0 && cut.local_bite) {
						bool excl_hit = false;
						for (int k = 1; k <= n_excl; ++k) {
							if (cuts[k].box.intersects(sbb)) { excl_hit = true; break; }
						}
						if (!excl_hit) {
							rv.push_back(x.a); rv.push_back(x.b); rv.push_back(x.c);
							rn.push_back(x.na); rn.push_back(x.nb); rn.push_back(x.nc);
							rs.push_back(x.sa); rs.push_back(x.sb); rs.push_back(x.sc);
							continue;
						}
					}
				}
				if (l2 > emax2) {
					const float lm = std::sqrt(l2) * 1.65f;
					const float smax = std::max(x.sa, std::max(x.sb, x.sc));
					const float smin = std::min(x.sa, std::min(x.sb, x.sc));
					bool do_split = false;
					if (cut.local_bite) {
						const float lm_loc = lm + core_amp;
						if (smin > FAR_VAL * 0.5f)
							do_split = smin <= core_amp && ((smax > -lm_loc) || (l2 >= ch_lim2 && smax > -lm_loc * 2.0f));
						else if (smax <= FAR_VAL * 0.5f)
							do_split = reg.intersects(tri_box(x.a, x.b, x.c));
						else
							do_split = smax > -lm_loc || l2 >= ch_lim2;
					} else if (cls > 0) {
						do_split = l2 > emax2 * 5.76f;
					} else if (smax <= FAR_VAL * 0.5f) {
						do_split = reg.intersects(tri_box(x.a, x.b, x.c));
					} else {
						do_split = smax > -lm && smin < lm;
					}
					if (do_split) {
						if (lab >= lbc && lab >= lca) {
							const Vec m = (x.a + x.b) * 0.5f, nm = mid_n(x.na, x.nb);
							const float sm = field_in_box(cut, m, false);
							stack.push_back({x.a, m, x.c, x.na, nm, x.nc, x.sa, sm, x.sc});
							stack.push_back({m, x.b, x.c, nm, x.nb, x.nc, sm, x.sb, x.sc});
						} else if (lbc >= lca) {
							const Vec m = (x.b + x.c) * 0.5f, nm = mid_n(x.nb, x.nc);
							const float sm = field_in_box(cut, m, false);
							stack.push_back({x.a, x.b, m, x.na, x.nb, nm, x.sa, x.sb, sm});
							stack.push_back({x.a, m, x.c, x.na, nm, x.nc, x.sa, sm, x.sc});
						} else {
							const Vec m = (x.c + x.a) * 0.5f, nm = mid_n(x.nc, x.na);
							const float sm = field_in_box(cut, m, false);
							stack.push_back({x.a, x.b, m, x.na, x.nb, nm, x.sa, x.sb, sm});
							stack.push_back({m, x.b, x.c, nm, x.nb, x.nc, sm, x.sb, x.sc});
						}
						continue;
					}
				}
				if (x.sa < 0.0f && x.sb < 0.0f && x.sc < 0.0f) continue;
				if (n_excl > 0 && is_excluded((x.a + x.b + x.c) * (1.0f / 3.0f))) continue;
				if (x.sa >= 0.0f && x.sb >= 0.0f && x.sc >= 0.0f) {
					rv.push_back(x.a); rv.push_back(x.b); rv.push_back(x.c);
					rn.push_back(x.na); rn.push_back(x.nb); rn.push_back(x.nc);
					rs.push_back(x.sa); rs.push_back(x.sb); rs.push_back(x.sc);
					continue;
				}
				// Clip leaf removed (keep S >= 0, bias_removed = true)
				const Vec vp[3] = {x.a, x.b, x.c};
				const Vec np[3] = {x.na, x.nb, x.nc};
				const float sp[3] = {x.sa, x.sb, x.sc};
				Vec pp[4], pn[4], cross[4];
				float ps[4];
				int cross_idx[4];
				int np_out = 0, ncross = 0, nin = 0;
				Vec inp{0.0f, 0.0f, 0.0f};
				for (int i = 0; i < 3; ++i) {
					const int j = (i + 1) % 3;
					if (sp[i] >= 0.0f) {
						pp[np_out] = vp[i]; pn[np_out] = np[i]; ps[np_out] = sp[i]; ++np_out;
					} else {
						inp = inp + vp[i]; ++nin;
					}
					if ((sp[i] >= 0.0f) != (sp[j] >= 0.0f)) {
						const float f = cross_t_single(cut, vp[i], vp[j], sp[i], sp[j], false, true);
						const Vec q = lerp_v(vp[i], vp[j], f);
						pp[np_out] = q;
						pn[np_out] = mid_n(lerp_v(np[i], np[j], f), np[i]);
						ps[np_out] = 0.0f;
						if (ncross < 4) { cross[ncross] = q; cross_idx[ncross] = np_out; ++ncross; }
						++np_out;
					}
				}
				for (int k = 1; k < np_out - 1; ++k) {
					rv.push_back(pp[0]); rv.push_back(pp[k]); rv.push_back(pp[k + 1]);
					rn.push_back(pn[0]); rn.push_back(pn[k]); rn.push_back(pn[k + 1]);
					rs.push_back(ps[0]); rs.push_back(ps[k]); rs.push_back(ps[k + 1]);
				}
				if (solid_key && ncross == 2 && nin > 0) {
					const Vec q0 = cross[0], q1 = cross[1];
					const Vec fn = norm_safe(x.na + x.nb + x.nc, x.na);
					Vec e = q1 - q0;
					const float el2 = e.dot(e);
					if (el2 >= 1e-10f) {
						e = e * (1.0f / std::sqrt(el2));
						Vec od = inp * (1.0f / float(nin)) - (q0 + q1) * 0.5f;
						od = od - e * od.dot(e);
						od = od - fn * od.dot(fn);
						const float odl2 = od.dot(od);
						if (odl2 >= 1e-10f) {
							od = od * (1.0f / std::sqrt(odl2));
							Vec rt_mid = (q0 + q1) * 0.5f;
							const int ci0 = cross_idx[0], ci1 = cross_idx[1];
							for (int k = 1; k < np_out - 1; ++k) {
								if ((ci0 == 0 || ci0 == k || ci0 == k + 1) && (ci1 == 0 || ci1 == k || ci1 == k + 1)) {
									rt_mid = (pp[0] + pp[k] + pp[k + 1]) * (1.0f / 3.0f);
									break;
								}
							}
							sv.push_back(q0); sv.push_back(q1); sv.push_back(fn); sv.push_back(od); sv.push_back(rt_mid);
						}
					}
				}
			}
		}

		void *arr = make_out_array(result, 4, err);
		if (!arr) return;
		set_arr_v3(arr, 0, rv);
		set_arr_v3(arr, 1, rn);
		set_arr_f32(arr, 2, rs);
		set_arr_v3(arr, 3, sv);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 4. Analytic Hull Solids, AVX2 8-Wide SIMD Kernels, Full Stage-2 Section Cut,
//    Voxel Grid Classification, Stub Shading, Seam Extraction & Solidification
// =============================================================================
struct Solid {
	Box box;
	Vec r0, r1, r2, orig;
	float z0, z1, zmin, zmax, w0, w1, h0, h1, cx0, cx1, cy0, cy1, chamfer;
	bool is_round;
};

static std::vector<Solid> unpack_solids(View<float> sf, View<int32_t> si) {
	if (si.n < 0 || sf.n != si.n * 29) throw Invalid{};
	std::vector<Solid> out;
	out.reserve(size_t(si.n));
	for (int i = 0; i < si.n; ++i) {
		const int f = i * 29;
		for (int k = 0; k < 29; ++k) {
			if (!std::isfinite(sf[f + k])) throw Invalid{};
		}
		Solid s{};
		s.box = {sf[f + 0], sf[f + 1], sf[f + 2], sf[f + 3], sf[f + 4], sf[f + 5]};
		s.r0 = {sf[f + 6], sf[f + 7], sf[f + 8]};
		s.r1 = {sf[f + 9], sf[f + 10], sf[f + 11]};
		s.r2 = {sf[f + 12], sf[f + 13], sf[f + 14]};
		s.orig = {sf[f + 15], sf[f + 16], sf[f + 17]};
		s.z0 = sf[f + 18]; s.z1 = sf[f + 19];
		s.zmin = std::min(s.z0, s.z1);
		s.zmax = std::max(s.z0, s.z1);
		s.w0 = sf[f + 20]; s.w1 = sf[f + 21];
		s.h0 = sf[f + 22]; s.h1 = sf[f + 23];
		s.cx0 = sf[f + 24]; s.cx1 = sf[f + 25];
		s.cy0 = sf[f + 26]; s.cy1 = sf[f + 27];
		s.chamfer = sf[f + 28];
		s.is_round = si[i] != 0;
		out.push_back(s);
	}
	return out;
}

static inline bool inside_solids(const std::vector<Solid> &solids, Vec p, float inset, float zin = 0.0f) {
	for (const Solid &s : solids) {
		if (!s.box.has_point(p)) continue;
		const float lpx = s.r0.dot(p) + s.orig.x;
		const float lpy = s.r1.dot(p) + s.orig.y;
		const float lpz = s.r2.dot(p) + s.orig.z;
		if (lpz < s.zmin + zin || lpz > s.zmax - zin) continue;
		const float dz = s.z1 - s.z0;
		const float f = std::fabs(dz) < 1e-5f ? 0.0f : (lpz - s.z0) / dz;
		const float w = (s.w0 + (s.w1 - s.w0) * f) - inset;
		const float h = (s.h0 + (s.h1 - s.h0) * f) - inset;
		if (w <= 0.0f || h <= 0.0f) continue;
		const float dx = std::fabs(lpx - (s.cx0 + (s.cx1 - s.cx0) * f));
		const float dy = std::fabs(lpy - (s.cy0 + (s.cy1 - s.cy0) * f));
		if (s.is_round) {
			if ((dx * dx) / (w * w) + (dy * dy) / (h * h) <= 1.0f) return true;
		} else if (dx <= w && dy <= h && (s.chamfer <= 0.0f || dx + dy <= w + h - s.chamfer * std::min(w, h))) {
			return true;
		}
	}
	return false;
}

#if FLEET_HAVE_X86_AVX2
static inline bool cpu_has_avx2() {
	static const bool has = __builtin_cpu_supports("avx2");
	return has;
}

__attribute__((target("avx2")))
static inline __m256 grad_coord_2d_x8(__m256i seed, __m256i xPrimed, __m256i yPrimed, __m256 xd, __m256 yd) {
	const __m256i mult = _mm256_set1_epi32(0x27d4eb2d);
	const __m256i h = _mm256_mullo_epi32(_mm256_xor_si256(_mm256_xor_si256(seed, xPrimed), yPrimed), mult);
	const __m256i hs = _mm256_and_si256(_mm256_xor_si256(h, _mm256_srai_epi32(h, 15)), _mm256_set1_epi32(254));
	const __m256i hs1 = _mm256_or_si256(hs, _mm256_set1_epi32(1));
	const __m256 gx = _mm256_i32gather_ps(GRADIENTS_2D, hs, 4);
	const __m256 gy = _mm256_i32gather_ps(GRADIENTS_2D, hs1, 4);
	return _mm256_add_ps(_mm256_mul_ps(xd, gx), _mm256_mul_ps(yd, gy));
}

__attribute__((target("avx2")))
static inline __m256 simplex2s_2d_x8(int32_t seed_s, __m256 x, __m256 y) {
	constexpr float SQRT3 = 1.7320508075688772935274463415059f;
	constexpr float F2 = 0.5f * (SQRT3 - 1.0f);
	constexpr float G2 = (3.0f - SQRT3) / 6.0f;
	constexpr float K1 = float(2.0f * (1.0f - 2.0f * G2) * (1.0f / G2 - 2.0f));
	constexpr float K2 = float(-2.0f * (1.0f - 2.0f * G2) * (1.0f - 2.0f * G2));
	const __m256i seed = _mm256_set1_epi32(seed_s);
	const __m256i PrimeX = _mm256_set1_epi32(501125321);
	const __m256i PrimeY = _mm256_set1_epi32(1136930381);
	const __m256i PrimeX2 = _mm256_set1_epi32(int32_t(501125321u << 1));
	const __m256i PrimeY2 = _mm256_set1_epi32(int32_t(1136930381u << 1));

	const __m256 s = _mm256_mul_ps(_mm256_add_ps(x, y), _mm256_set1_ps(F2));
	x = _mm256_add_ps(x, s);
	y = _mm256_add_ps(y, s);

	const __m256 fx = _mm256_floor_ps(x);
	const __m256 fy = _mm256_floor_ps(y);
	const __m256i ix = _mm256_cvttps_epi32(fx);
	const __m256i iy = _mm256_cvttps_epi32(fy);
	const __m256 xi = _mm256_sub_ps(x, fx);
	const __m256 yi = _mm256_sub_ps(y, fy);

	const __m256i i = _mm256_mullo_epi32(ix, PrimeX);
	const __m256i j = _mm256_mullo_epi32(iy, PrimeY);
	const __m256i i1 = _mm256_add_epi32(i, PrimeX);
	const __m256i j1 = _mm256_add_epi32(j, PrimeY);

	const __m256 vG2 = _mm256_set1_ps(G2);
	const __m256 v23 = _mm256_set1_ps(2.0f / 3.0f);
	const __m256 zero = _mm256_setzero_ps();
	const __m256 one = _mm256_set1_ps(1.0f);

	const __m256 t = _mm256_mul_ps(_mm256_add_ps(xi, yi), vG2);
	const __m256 x0 = _mm256_sub_ps(xi, t);
	const __m256 y0 = _mm256_sub_ps(yi, t);

	const __m256 a0 = _mm256_sub_ps(_mm256_sub_ps(v23, _mm256_mul_ps(x0, x0)), _mm256_mul_ps(y0, y0));
	const __m256 a0_2 = _mm256_mul_ps(a0, a0);
	__m256 value = _mm256_mul_ps(_mm256_mul_ps(a0_2, a0_2), grad_coord_2d_x8(seed, i, j, x0, y0));

	const __m256 a1 = _mm256_add_ps(_mm256_mul_ps(_mm256_set1_ps(K1), t), _mm256_add_ps(_mm256_set1_ps(K2), a0));
	const __m256 c1 = _mm256_set1_ps(1.0f - 2.0f * G2);
	const __m256 x1 = _mm256_sub_ps(x0, c1);
	const __m256 y1 = _mm256_sub_ps(y0, c1);
	const __m256 a1_2 = _mm256_mul_ps(a1, a1);
	value = _mm256_add_ps(value, _mm256_mul_ps(_mm256_mul_ps(a1_2, a1_2), grad_coord_2d_x8(seed, i1, j1, x1, y1)));

	const __m256 xmyi = _mm256_sub_ps(xi, yi);
	const __m256 m_hi = _mm256_cmp_ps(t, vG2, _CMP_GT_OQ);

	// Corner 2
	const __m256 m_h2 = _mm256_cmp_ps(_mm256_add_ps(xi, xmyi), one, _CMP_GT_OQ);
	const __m256 hx2 = _mm256_blendv_ps(_mm256_add_ps(x0, vG2), _mm256_add_ps(x0, _mm256_set1_ps(3.0f * G2 - 2.0f)), m_h2);
	const __m256 hy2 = _mm256_blendv_ps(_mm256_add_ps(y0, _mm256_set1_ps(G2 - 1.0f)), _mm256_add_ps(y0, _mm256_set1_ps(3.0f * G2 - 1.0f)), m_h2);
	const __m256i hi2 = _mm256_blendv_epi8(i, _mm256_add_epi32(i, PrimeX2), _mm256_castps_si256(m_h2));
	const __m256i hj2 = j1;

	const __m256 m_l2 = _mm256_cmp_ps(_mm256_add_ps(xi, xmyi), zero, _CMP_LT_OQ);
	const __m256 lx2 = _mm256_blendv_ps(_mm256_add_ps(x0, _mm256_set1_ps(G2 - 1.0f)), _mm256_add_ps(x0, _mm256_set1_ps(1.0f - G2)), m_l2);
	const __m256 ly2 = _mm256_blendv_ps(_mm256_add_ps(y0, vG2), _mm256_sub_ps(y0, vG2), m_l2);
	const __m256i li2 = _mm256_blendv_epi8(i1, _mm256_sub_epi32(i, PrimeX), _mm256_castps_si256(m_l2));
	const __m256i lj2 = j;

	const __m256 x2 = _mm256_blendv_ps(lx2, hx2, m_hi);
	const __m256 y2 = _mm256_blendv_ps(ly2, hy2, m_hi);
	const __m256i i2 = _mm256_blendv_epi8(li2, hi2, _mm256_castps_si256(m_hi));
	const __m256i j2 = _mm256_blendv_epi8(lj2, hj2, _mm256_castps_si256(m_hi));
	const __m256 a2 = _mm256_sub_ps(_mm256_sub_ps(v23, _mm256_mul_ps(x2, x2)), _mm256_mul_ps(y2, y2));
	const __m256 a2_2 = _mm256_mul_ps(a2, a2);
	const __m256 c2 = _mm256_mul_ps(_mm256_mul_ps(a2_2, a2_2), grad_coord_2d_x8(seed, i2, j2, x2, y2));
	value = _mm256_add_ps(value, _mm256_and_ps(_mm256_cmp_ps(a2, zero, _CMP_GT_OQ), c2));

	// Corner 3
	const __m256 m_h3 = _mm256_cmp_ps(_mm256_sub_ps(yi, xmyi), one, _CMP_GT_OQ);
	const __m256 hx3 = _mm256_blendv_ps(_mm256_add_ps(x0, _mm256_set1_ps(G2 - 1.0f)), _mm256_add_ps(x0, _mm256_set1_ps(3.0f * G2 - 1.0f)), m_h3);
	const __m256 hy3 = _mm256_blendv_ps(_mm256_add_ps(y0, vG2), _mm256_add_ps(y0, _mm256_set1_ps(3.0f * G2 - 2.0f)), m_h3);
	const __m256i hi3 = i1;
	const __m256i hj3 = _mm256_blendv_epi8(j, _mm256_add_epi32(j, PrimeY2), _mm256_castps_si256(m_h3));

	const __m256 m_l3 = _mm256_cmp_ps(yi, xmyi, _CMP_LT_OQ);
	const __m256 lx3 = _mm256_blendv_ps(_mm256_add_ps(x0, vG2), _mm256_sub_ps(x0, vG2), m_l3);
	const __m256 ly3 = _mm256_blendv_ps(_mm256_add_ps(y0, _mm256_set1_ps(G2 - 1.0f)), _mm256_sub_ps(y0, _mm256_set1_ps(G2 - 1.0f)), m_l3);
	const __m256i li3 = i;
	const __m256i lj3 = _mm256_blendv_epi8(j1, _mm256_sub_epi32(j, PrimeY), _mm256_castps_si256(m_l3));

	const __m256 x3 = _mm256_blendv_ps(lx3, hx3, m_hi);
	const __m256 y3 = _mm256_blendv_ps(ly3, hy3, m_hi);
	const __m256i i3 = _mm256_blendv_epi8(li3, hi3, _mm256_castps_si256(m_hi));
	const __m256i j3 = _mm256_blendv_epi8(lj3, hj3, _mm256_castps_si256(m_hi));
	const __m256 a3 = _mm256_sub_ps(_mm256_sub_ps(v23, _mm256_mul_ps(x3, x3)), _mm256_mul_ps(y3, y3));
	const __m256 a3_2 = _mm256_mul_ps(a3, a3);
	const __m256 c3 = _mm256_mul_ps(_mm256_mul_ps(a3_2, a3_2), grad_coord_2d_x8(seed, i3, j3, x3, y3));
	value = _mm256_add_ps(value, _mm256_and_ps(_mm256_cmp_ps(a3, zero, _CMP_GT_OQ), c3));

	return _mm256_mul_ps(value, _mm256_set1_ps(18.24196194486065f));
}

__attribute__((target("avx2")))
static inline __m256 eval_field_smooth_x8(const Cut &cut, __m256 px, __m256 py, __m256 pz) {
	const __m256 qx = _mm256_sub_ps(px, _mm256_set1_ps(cut.c.x));
	const __m256 qy = _mm256_sub_ps(py, _mm256_set1_ps(cut.c.y));
	const __m256 qz = _mm256_sub_ps(pz, _mm256_set1_ps(cut.c.z));
	const __m256 a = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(qx, _mm256_set1_ps(cut.u.x)), _mm256_mul_ps(qy, _mm256_set1_ps(cut.u.y))), _mm256_mul_ps(qz, _mm256_set1_ps(cut.u.z)));
	const __m256 b = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(qx, _mm256_set1_ps(cut.v.x)), _mm256_mul_ps(qy, _mm256_set1_ps(cut.v.y))), _mm256_mul_ps(qz, _mm256_set1_ps(cut.v.z)));
	const __m256 qn = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(qx, _mm256_set1_ps(cut.n.x)), _mm256_mul_ps(qy, _mm256_set1_ps(cut.n.y))), _mm256_mul_ps(qz, _mm256_set1_ps(cut.n.z)));
	const __m256 vf1 = _mm256_set1_ps(cut.f1);
	const __m256 vf2 = _mm256_set1_ps(cut.f2);
	const __m256 n1 = simplex2s_2d_x8(cut.seed, _mm256_mul_ps(a, vf1), _mm256_mul_ps(b, vf1));
	const __m256 n2 = simplex2s_2d_x8(cut.seed, _mm256_add_ps(_mm256_mul_ps(a, vf2), _mm256_set1_ps(31.7f)), _mm256_sub_ps(_mm256_mul_ps(b, vf2), _mm256_set1_ps(17.3f)));
	const __m256 abs_mask = _mm256_castsi256_ps(_mm256_set1_epi32(0x7fffffff));
	const __m256 abs_n2 = _mm256_and_ps(n2, abs_mask);
	__m256 j = _mm256_add_ps(_mm256_mul_ps(_mm256_set1_ps(0.55f), n1),
		_mm256_mul_ps(_mm256_set1_ps(0.35f), _mm256_sub_ps(_mm256_mul_ps(_mm256_set1_ps(2.0f), abs_n2), _mm256_set1_ps(1.0f))));
	const __m256 vd0 = _mm256_set1_ps(cut.d0);
	const __m256 vamp = _mm256_set1_ps(cut.amp);
	if (cut.is_structure) {
		const __m256 dx = _mm256_sub_ps(_mm256_set1_ps(cut.hx), _mm256_and_ps(qx, abs_mask));
		const __m256 dy = _mm256_sub_ps(_mm256_set1_ps(cut.hy), _mm256_and_ps(qy, abs_mask));
		const __m256 dz = _mm256_sub_ps(_mm256_set1_ps(cut.hz), _mm256_and_ps(qz, abs_mask));
		const __m256 d_box = _mm256_min_ps(dx, _mm256_min_ps(dy, dz));
		return _mm256_add_ps(d_box, _mm256_mul_ps(vamp, j));
	}
	if (cut.transverse) {
		const __m256 rake = _mm256_add_ps(_mm256_mul_ps(_mm256_set1_ps(cut.slope_x), a), _mm256_mul_ps(_mm256_set1_ps(cut.slope_y), b));
		const __m256 bend = _mm256_add_ps(_mm256_add_ps(rake, _mm256_mul_ps(_mm256_set1_ps(1.06f), j)), _mm256_set1_ps(0.16f));
		j = _mm256_add_ps(_mm256_set1_ps(0.18f), _mm256_div_ps(_mm256_mul_ps(_mm256_set1_ps(0.78f), bend), _mm256_sqrt_ps(_mm256_add_ps(_mm256_set1_ps(0.51f), _mm256_mul_ps(bend, bend)))));
		__m256 s = _mm256_add_ps(_mm256_add_ps(qn, vd0), _mm256_mul_ps(vamp, j));
		if (cut.hab) {
			const float cap_off = std::max(0.0f, std::min(cut.t, cut.pitch * 0.14f));
			const __m256 raw = _mm256_add_ps(_mm256_set1_ps(cut.pitch * 0.05f),
				_mm256_mul_ps(_mm256_add_ps(_mm256_mul_ps(_mm256_set1_ps(cut.rake_x), a), _mm256_mul_ps(_mm256_set1_ps(cut.rake_y), b)), _mm256_set1_ps(0.10f)));
			s = _mm256_add_ps(s, _mm256_min_ps(_mm256_max_ps(raw, _mm256_setzero_ps()), _mm256_set1_ps(cap_off)));
		}
		return s;
	}
	if (cut.is_appendage) {
		const __m256 in_pad = _mm256_and_ps(
			_mm256_and_ps(_mm256_cmp_ps(px, _mm256_set1_ps(cut.pad_aabb.x0), _CMP_GE_OQ), _mm256_cmp_ps(px, _mm256_set1_ps(cut.pad_aabb.x1), _CMP_LE_OQ)),
			_mm256_and_ps(
				_mm256_and_ps(_mm256_cmp_ps(py, _mm256_set1_ps(cut.pad_aabb.y0), _CMP_GE_OQ), _mm256_cmp_ps(py, _mm256_set1_ps(cut.pad_aabb.y1), _CMP_LE_OQ)),
				_mm256_and_ps(_mm256_cmp_ps(pz, _mm256_set1_ps(cut.pad_aabb.z0), _CMP_GE_OQ), _mm256_cmp_ps(pz, _mm256_set1_ps(cut.pad_aabb.z1), _CMP_LE_OQ))));
		const __m256 sv = _mm256_add_ps(_mm256_add_ps(qn, vd0), _mm256_mul_ps(vamp, j));
		return _mm256_blendv_ps(_mm256_set1_ps(-cut.big), sv, in_pad);
	}
	__m256 ea = _mm256_div_ps(_mm256_and_ps(a, abs_mask), _mm256_set1_ps(cut.hu));
	__m256 eb = _mm256_div_ps(_mm256_and_ps(b, abs_mask), _mm256_set1_ps(cut.hv));
	ea = _mm256_mul_ps(ea, ea);
	eb = _mm256_mul_ps(eb, eb);
	const __m256 n4 = simplex2s_2d_x8(cut.seed,
		_mm256_add_ps(_mm256_mul_ps(_mm256_mul_ps(a, vf1), _mm256_set1_ps(0.8f)), _mm256_set1_ps(101.0f)),
		_mm256_sub_ps(_mm256_mul_ps(_mm256_mul_ps(b, vf1), _mm256_set1_ps(0.8f)), _mm256_set1_ps(77.0f)));
	const __m256 e = _mm256_add_ps(_mm256_sqrt_ps(_mm256_sqrt_ps(_mm256_add_ps(_mm256_mul_ps(ea, ea), _mm256_mul_ps(eb, eb)))),
		_mm256_mul_ps(_mm256_set1_ps(0.06f), n4));
	__m256 s = _mm256_add_ps(_mm256_add_ps(qn, vd0), _mm256_mul_ps(vamp, j));
	if (cut.hab && !cut.local_bite) {
		const __m256 raw = _mm256_add_ps(_mm256_set1_ps(cut.pitch * 0.20f),
			_mm256_mul_ps(_mm256_add_ps(_mm256_mul_ps(_mm256_set1_ps(cut.rake_x), a), _mm256_mul_ps(_mm256_set1_ps(cut.rake_y), b)), _mm256_set1_ps(0.5f)));
		s = _mm256_add_ps(s, _mm256_max_ps(raw, _mm256_setzero_ps()));
	}
	const __m256 m_e = _mm256_cmp_ps(e, _mm256_set1_ps(1.0f), _CMP_GT_OQ);
	const __m256 pen = _mm256_mul_ps(_mm256_min_ps(_mm256_div_ps(_mm256_sub_ps(e, _mm256_set1_ps(1.0f)), _mm256_set1_ps(0.12f)), _mm256_set1_ps(1.0f)), _mm256_set1_ps(cut.big));
	return _mm256_sub_ps(s, _mm256_and_ps(m_e, pen));
}

__attribute__((target("avx2")))
static inline __m256 eval_s_smooth_x8(const std::vector<Cut> &cuts, __m256 px, __m256 py, __m256 pz) {
	__m256 best = _mm256_set1_ps(FAR_VAL);
	const __m256 zero = _mm256_setzero_ps();
	for (const Cut &ck : cuts) {
		__m256 in_b = _mm256_and_ps(
			_mm256_and_ps(_mm256_cmp_ps(px, _mm256_set1_ps(ck.box.x0), _CMP_GE_OQ), _mm256_cmp_ps(px, _mm256_set1_ps(ck.box.x1), _CMP_LE_OQ)),
			_mm256_and_ps(
				_mm256_and_ps(_mm256_cmp_ps(py, _mm256_set1_ps(ck.box.y0), _CMP_GE_OQ), _mm256_cmp_ps(py, _mm256_set1_ps(ck.box.y1), _CMP_LE_OQ)),
				_mm256_and_ps(_mm256_cmp_ps(pz, _mm256_set1_ps(ck.box.z0), _CMP_GE_OQ), _mm256_cmp_ps(pz, _mm256_set1_ps(ck.box.z1), _CMP_LE_OQ))));
		if (ck.transverse) {
			const __m256 tr = _mm256_cmp_ps(_mm256_mul_ps(_mm256_sub_ps(pz, _mm256_set1_ps(ck.c.z)), _mm256_set1_ps(ck.n.z)), zero, _CMP_GT_OQ);
			in_b = _mm256_or_ps(in_b, tr);
		}
		if (_mm256_movemask_ps(in_b) == 0) continue;
		const __m256 sv = _mm256_blendv_ps(_mm256_set1_ps(FAR_VAL), eval_field_smooth_x8(ck, px, py, pz), in_b);
		best = _mm256_max_ps(best, sv);
	}
	return best;
}
#endif

// =============================================================================
// 4b. Full Stage-2 Section Skin Cutter: replaces _skin() + _skin_tris() pre-pass
// =============================================================================
void cut_skin_stage2_section(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto verts = a.vectors(), norms = a.vectors();
		const int t0 = a.count(), t1 = a.count();
		const auto cf = a.floats();
		const auto ci = a.ints();
		const auto sf = a.floats();
		const auto si_arr = a.ints();
		const auto pf = a.floats();
		const bool shell = a.count() != 0;
		const bool want_ribs = a.count() != 0;
		if (a.remaining || verts.n != norms.n || verts.n % 3 != 0 || pf.n != 13) throw Invalid{};
		const int ntri_total = verts.n / 3;
		if (t0 < 0 || t1 < t0 || t1 > ntri_total) throw Invalid{};
		for (int i = 0; i < 13; ++i) {
			if (!std::isfinite(pf[i])) throw Invalid{};
		}
		const fracture::Tint base{pf[0], pf[1], pf[2], pf[3]};
		const fracture::Tint charred{0.03f, 0.027f, 0.024f, base.a};
		const float scale = pf[4], fine = pf[5], band = pf[6], ao = pf[7];
		const float th = pf[8], scorch = pf[9], reach = pf[10], plain = pf[11], emax = pf[12];
		if (!(scale > 0.0f) || fine < 0.0f || band < 0.0f || !(ao > 0.0f) || th < 0.0f || !(scorch > 0.0f) || !(emax > 0.0f)) throw Invalid{};

		const auto cuts = unpack_cuts(cf, ci);
		if (cuts.empty()) throw Invalid{};
		const auto solids = unpack_solids(sf, si_arr);

		const bool transverse = cuts[0].transverse && cuts.size() == 1;
		const float direction = cuts[0].n.z;
		const float limit = cuts[0].c.z * direction - (cuts[0].d0 - 0.59f * cuts[0].amp);
		const Box &region = cuts[0].box;

		// Union AABB of all cuts for fast O(1) rejection of untouched triangles.
		Box ubox = cuts[0].box;
		for (size_t k = 1; k < cuts.size(); ++k) {
			ubox.x0 = std::min(ubox.x0, cuts[k].box.x0); ubox.x1 = std::max(ubox.x1, cuts[k].box.x1);
			ubox.y0 = std::min(ubox.y0, cuts[k].box.y0); ubox.y1 = std::max(ubox.y1, cuts[k].box.y1);
			ubox.z0 = std::min(ubox.z0, cuts[k].box.z0); ubox.z1 = std::max(ubox.z1, cuts[k].box.z1);
		}

		// Pre-filter solids to only those intersecting the cut union AABB (+1m pad).
		const Box ubox_sol{ubox.x0 - 1.0f, ubox.y0 - 1.0f, ubox.z0 - 1.0f, ubox.x1 + 1.0f, ubox.y1 + 1.0f, ubox.z1 + 1.0f};
		std::vector<Solid> active_solids;
		active_solids.reserve(solids.size());
		for (const Solid &sol : solids) {
			if (sol.box.intersects(ubox_sol)) active_solids.push_back(sol);
		}

		std::vector<Vec> ov, on, tv, tn, seg_v;
		std::vector<fracture::Tint> ot, tc;
		std::vector<float> seg_f;
		std::vector<int32_t> seg_i;
		ov.reserve(size_t(t1 - t0) * 3);
		on.reserve(size_t(t1 - t0) * 3);
		ot.reserve(size_t(t1 - t0) * 3);

		struct HalveTri { Vec a, b, c, na, nb, nc; };
		std::vector<HalveTri> todo;
		todo.reserve(256);
		const float lim2 = (emax * 8.0f) * (emax * 8.0f);
		std::vector<Vec> in_v_vec, in_n_vec;
		in_v_vec.reserve(4096);
		in_n_vec.reserve(4096);
		SCache shared_scache(cache_pow2(std::min((t1 - t0) * 3, 16384)));
		VCache fold_cache(cache_pow2(std::min((t1 - t0) * 3, 16384)));
		CutTrisResult cr;
		const int32_t seed0 = cuts[0].seed;
		const float inv_scorch = 1.0f / scorch;
		const float inv_ao = 1.0f / ao;
		const float inv_lip = th > 1e-6f ? (1.0f / (th * 4.2f)) : 0.0f;
		const float peel_min_len2 = (emax * 0.43f) * (emax * 0.43f);

		auto copy_run = [&](int r0, int r1) {
			const int nv = (r1 - r0) * 3;
			if (nv <= 0) return;
			const size_t old_sz = ov.size();
			ov.resize(old_sz + size_t(nv));
			on.resize(old_sz + size_t(nv));
			ot.resize(old_sz + size_t(nv), base);
			std::memcpy(ov.data() + old_sz, verts.bytes + size_t(r0 * 3) * sizeof(Vec), size_t(nv) * sizeof(Vec));
			std::memcpy(on.data() + old_sz, norms.bytes + size_t(r0 * 3) * sizeof(Vec), size_t(nv) * sizeof(Vec));
		};

		// Process in SKIN_BATCH (1200) internal sub-batches so full-range 0..ntri calls
		// produce bit-identical LIFO todo order while avoiding N GDExtension roundtrips.
		constexpr int SKIN_SUB_BATCH = 1200;
		for (int bt0 = t0; bt0 < t1; bt0 += SKIN_SUB_BATCH) {
			const int bt1 = std::min(bt0 + SKIN_SUB_BATCH, t1);
			todo.clear();
			int run = -1;
			for (int t = bt0; t < bt1; ++t) {
				const Vec va = verts[t * 3], vb = verts[t * 3 + 1], vc = verts[t * 3 + 2];
				if (!finite3(va) || !finite3(vb) || !finite3(vc)) throw Invalid{};
				const Box bb = tri_box(va, vb, vc);
				if (transverse && std::min(va.z * direction, std::min(vb.z * direction, vc.z * direction)) >= limit && region.encloses(bb)) {
					if (run >= 0) { copy_run(run, t); run = -1; }
					continue;
				}
				bool near = false;
				if (ubox.intersects(bb)) {
					for (const Cut &ck : cuts) {
						if (ck.box.intersects(bb)) { near = true; break; }
					}
				}
				if (!near) {
					if (run < 0) run = t;
					continue;
				}
				if (run >= 0) { copy_run(run, t); run = -1; }
				const Vec na0 = norms[t * 3], nb0 = norms[t * 3 + 1], nc0 = norms[t * 3 + 2];
				if (!finite3(na0) || !finite3(nb0) || !finite3(nc0)) throw Invalid{};
				todo.push_back({va, vb, vc, na0, nb0, nc0});
			}
			if (run >= 0) copy_run(run, bt1);

			in_v_vec.clear();
			in_n_vec.clear();
			while (!todo.empty()) {
				const HalveTri x = todo.back();
				todo.pop_back();
				const float lab = dist2(x.a, x.b), lbc = dist2(x.b, x.c), lca = dist2(x.c, x.a);
				if (std::max(lab, std::max(lbc, lca)) > lim2) {
					if (lab >= lbc && lab >= lca) {
						const Vec m = (x.a + x.b) * 0.5f, nm = mid_n(x.na, x.nb);
						todo.push_back({x.a, m, x.c, x.na, nm, x.nc});
						todo.push_back({m, x.b, x.c, nm, x.nb, x.nc});
					} else if (lbc >= lca) {
						const Vec m = (x.b + x.c) * 0.5f, nm = mid_n(x.nb, x.nc);
						todo.push_back({x.a, x.b, m, x.na, x.nb, nm});
						todo.push_back({x.a, m, x.c, x.na, nm, x.nc});
					} else {
						const Vec m = (x.c + x.a) * 0.5f, nm = mid_n(x.nc, x.na);
						todo.push_back({x.a, x.b, m, x.na, x.nb, nm});
						todo.push_back({m, x.b, x.c, nm, x.nb, x.nc});
					}
				} else {
					const Vec mid = (x.a + x.b + x.c) * (1.0f / 3.0f);
					if (inside_solids(active_solids, mid, 0.3f, 0.3f)) continue;
					in_v_vec.push_back(x.a); in_v_vec.push_back(x.b); in_v_vec.push_back(x.c);
					in_n_vec.push_back(x.na); in_n_vec.push_back(x.nb); in_n_vec.push_back(x.nc);
				}
			}

			if (in_v_vec.empty()) continue;
			shared_scache.reset();
			fold_cache.reset();
			const View<Vec> in_v{reinterpret_cast<const unsigned char *>(in_v_vec.data()), int(in_v_vec.size())};
			const View<Vec> in_n{reinterpret_cast<const unsigned char *>(in_n_vec.data()), int(in_n_vec.size())};
			cr.kv.clear(); cr.kn.clear(); cr.kc.clear(); cr.ks.clear();
			cr.sv.clear(); cr.sc.clear(); cr.tri_ends.clear();
			const View<fracture::Tint> empty_c{};
			cut_tris_core(in_v, in_n, empty_c, false, cuts, scale, fine, false, shell, true, cr, &shared_scache);

			const int n_in = int(cr.tri_ends.size()) / 2;
			int k_cur = 0, s_cur = 0;
			for (int ti = 0; ti < n_in; ++ti) {
				const int k_end = cr.tri_ends[ti * 2];
				const int s_end = cr.tri_ends[ti * 2 + 1];
				for (int ki = k_cur; ki < k_end; ++ki) {
					const float s0 = cr.ks[ki * 4], s1 = cr.ks[ki * 4 + 1], s2 = cr.ks[ki * 4 + 2];
					const float smax = std::max(s0, std::max(s1, s2));
					Vec p0 = cr.kv[ki * 3], p1 = cr.kv[ki * 3 + 1], p2 = cr.kv[ki * 3 + 2];
					const Vec n0 = cr.kn[ki * 3], n1 = cr.kn[ki * 3 + 1], n2 = cr.kn[ki * 3 + 2];
					if (smax <= plain) {
						ov.push_back(p0); ov.push_back(p1); ov.push_back(p2);
						on.push_back(n0); on.push_back(n1); on.push_back(n2);
						ot.push_back(base); ot.push_back(base); ot.push_back(base);
						continue;
					}
					Vec tilt{0.0f, 0.0f, 0.0f};
					Vec crease{0.0f, 0.0f, 0.0f};
					bool has_tilt = false, has_crease = false;
					if (smax > -reach) {
						const Vec old_n = norm_safe(cross_v(p2 - p0, p1 - p0), Vec{0.0f, 0.0f, 0.0f});
						p0 = fold_cache.get_or_eval(p0, [&](Vec p) { return fold_point_eval(cuts, fine, p, s0); });
						p1 = fold_cache.get_or_eval(p1, [&](Vec p) { return fold_point_eval(cuts, fine, p, s1); });
						p2 = fold_cache.get_or_eval(p2, [&](Vec p) { return fold_point_eval(cuts, fine, p, s2); });
						const Vec bent_n = norm_safe(cross_v(p2 - p0, p1 - p0), Vec{0.0f, 0.0f, 0.0f});
						const float d = old_n.dot(bent_n);
						if (d > 0.1f) {
							tilt = (bent_n - old_n) * (0.51f + 0.39f * (1.0f - d));
							has_tilt = true;
						} else if (bent_n.dot(bent_n) > 1e-8f) {
							crease = bent_n;
							has_crease = true;
						}
					}
					const Vec pts[3] = {p0, p1, p2};
					const Vec nms[3] = {n0, n1, n2};
					const float svals[3] = {s0, s1, s2};
					Vec out_nms[3];
					for (int v = 0; v < 3; ++v) {
						const float sv = svals[v];
						const Vec p = pts[v];
						float m = 0.0f;
						if (sv > -scorch) {
							m = clampf_hc(1.0f + sv * inv_scorch, 0.0f, 1.0f);
							const float n3 = noise_3d_fast(seed0, p.x * 0.32f, p.y * 0.32f, p.z * 0.32f);
							m *= clampf_hc(0.94f + 0.51f * n3, 0.35f, 1.0f);
						}
						Vec nm = nms[v];
						if (has_crease) nm = crease;
						else if (has_tilt) nm = norm_safe(nm + tilt, nm);
						out_nms[v] = nm;
						ov.push_back(p);
						on.push_back(nm);
						ot.push_back(lerp_c(base, charred, m));
					}
					if (shell && smax > -band) {
						const Vec lin[3] = {p0 - n0 * th, p1 - n1 * th, p2 - n2 * th};
						const Vec area = cross_v(lin[1] - lin[0], lin[2] - lin[0]);
						const float al2 = area.dot(area);
						if (al2 > 1e-12f) {
							const Vec facet = area * (1.0f / std::sqrt(al2));
							static const int ORD[3] = {0, 2, 1};
							for (int oi = 0; oi < 3; ++oi) {
								const int v = ORD[oi];
								Vec ln = out_nms[v] * -1.0f;
								if (ln.dot(facet) < 0.67f) ln = facet;
								const float sv = svals[v];
								const Vec p = pts[v];
								const float lip = std::max(0.0f, 1.0f + sv * inv_lip);
								const float h = lip > 0.0f ? heat_at(cuts[nearest_cut_idx(cuts, p)], p) : 0.0f;
								const float exposed = std::max(0.0f, 1.0f + sv * inv_ao);
								tv.push_back(lin[v]);
								tn.push_back(ln);
								tc.push_back({h, lip, exposed, 0.95f});
							}
						}
					}
				}
				if (shell && s_end > s_cur) {
					for (int si_k = s_cur; si_k < s_end; ++si_k) {
						const Vec sq0 = cr.sv[si_k * 4], sq1 = cr.sv[si_k * 4 + 1];
						const Vec fn = cr.sv[si_k * 4 + 2], od = cr.sv[si_k * 4 + 3];
						const int pi = nearest_cut_idx(cuts, (sq0 + sq1) * 0.5f);
						const Cut &patch = cuts[pi];
						const Vec q0 = fold_cache.get_or_eval(sq0, [&](Vec p) { return fold_point_eval(cuts, fine, p, 0.0f); });
						const Vec q1 = fold_cache.get_or_eval(sq1, [&](Vec p) { return fold_point_eval(cuts, fine, p, 0.0f); });
						const float h0 = heat_at(patch, q0);
						const float h1 = heat_at(patch, q1);
						const fracture::Tint c0{h0, hash_hp(q0, 9), 0.0f, 1.0f};
						const fracture::Tint c1{h1, hash_hp(q1, 9), 0.0f, 1.0f};
						const Vec b0 = q0 - fn * th;
						const Vec b1 = q1 - fn * th;
						const Vec inset0 = patch.n * (th * (0.155f + c0.g * 0.36f));
						const Vec inset1 = patch.n * (th * (0.155f + c1.g * 0.36f));
						const Vec a0 = q0 - fn * (th * 0.22f) - inset0;
						const Vec a1 = q1 - fn * (th * 0.22f) - inset1;
						const Vec d0 = b0 + fn * (th * 0.18f) - inset0;
						const Vec d1 = b1 + fn * (th * 0.18f) - inset1;
						const int32_t ov_end = int32_t(ov.size());
						const int32_t tv_before = int32_t(tv.size());
						rim_put(tv, tn, tc, q0, q1, a0, a1, norm_safe(od - fn, od), c0, c1, 0.0f, 0.22f);
						rim_put(tv, tn, tc, a0, a1, d0, d1, od, c0, c1, 0.22f, 0.82f);
						rim_put(tv, tn, tc, d0, d1, b0, b1, norm_safe(od + fn, od), c0, c1, 0.82f, 1.0f);
						const int32_t tv_after = int32_t(tv.size());

						int32_t sflags = 0;
						if (want_ribs && (patch.local_bite || std::fabs(fn.dot(patch.n)) <= 0.46f)) {
							const Vec axis = std::fabs(fn.dot(patch.v)) > std::fabs(fn.dot(patch.u)) ? patch.u : patch.v;
							const float pitch = patch.cell * 0.94f;
							if (pitch > 1e-5f) {
								const float u0 = b0.dot(axis) / pitch;
								const float v0 = b1.dot(axis) / pitch;
								if (std::floor(u0) != std::floor(v0)) sflags |= 1;
							}
						}
						const Vec mid = (q0 + q1) * 0.5f;
						if (hash_hp(mid, 11) < 0.083f && dist2(q0, q1) > peel_min_len2) sflags |= 2;
						if (sflags != 0) {
							seg_v.push_back(q0); seg_v.push_back(q1); seg_v.push_back(fn); seg_v.push_back(od);
							seg_f.push_back(h0); seg_f.push_back(h1);
							seg_i.push_back(pi); seg_i.push_back(sflags);
							seg_i.push_back(ov_end); seg_i.push_back(tv_before); seg_i.push_back(tv_after);
						}
					}
				}
				k_cur = k_end;
				s_cur = s_end;
			}
		}

		void *arr = make_out_array(result, 9, err);
		if (!arr) return;
		set_arr_v3(arr, 0, ov);
		set_arr_v3(arr, 1, on);
		set_arr_col(arr, 2, ot);
		set_arr_v3(arr, 3, tv);
		set_arr_v3(arr, 4, tn);
		set_arr_col(arr, 5, tc);
		set_arr_v3(arr, 6, seg_v);
		set_arr_f32(arr, 7, seg_f);
		set_arr_i32(arr, 8, seg_i);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 4c. Interior Voxel Grid Classifier: replaces HullFracture._classify()
// =============================================================================
struct ModBox {
	Box box;
	int32_t mod_id;
	bool is_mach;
};

#if FLEET_HAVE_X86_AVX2
__attribute__((target("avx2")))
static void eval_grid_s_avx2(const std::vector<Cut> &cuts, const std::vector<Vec> &pts, std::vector<float> &out_s) {
	const int n = int(pts.size());
	out_s.resize(size_t(n));
	int i = 0;
	alignas(32) float px_a[8], py_a[8], pz_a[8], res_a[8];
	for (; i + 8 <= n; i += 8) {
		for (int l = 0; l < 8; ++l) {
			px_a[l] = pts[i + l].x; py_a[l] = pts[i + l].y; pz_a[l] = pts[i + l].z;
		}
		const __m256 sv = eval_s_smooth_x8(cuts, _mm256_load_ps(px_a), _mm256_load_ps(py_a), _mm256_load_ps(pz_a));
		_mm256_store_ps(res_a, sv);
		for (int l = 0; l < 8; ++l) out_s[i + l] = res_a[l];
	}
	for (; i < n; ++i) {
		float s = FAR_VAL;
		for (const Cut &ck : cuts) s = std::max(s, field_in_box(ck, pts[i], true));
		out_s[i] = s;
	}
}
#endif

void classify_grid(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto cf = a.floats();
		const auto ci = a.ints();
		const auto sf = a.floats();
		const auto si_arr = a.ints();
		const auto mf = a.floats();
		const auto mi = a.ints();
		const auto gf = a.floats();
		const auto gi = a.ints();
		if (a.remaining || gf.n != 7 || gi.n != 9 || mi.n % 2 != 0 || mf.n != (mi.n / 2) * 6) throw Invalid{};
		for (int i = 0; i < 7; ++i) {
			if (!std::isfinite(gf[i])) throw Invalid{};
		}
		const auto cuts = unpack_cuts(cf, ci);
		const auto solids = unpack_solids(sf, si_arr);
		const int nmods = mi.n / 2;
		std::vector<ModBox> mods;
		mods.reserve(size_t(nmods));
		for (int m = 0; m < nmods; ++m) {
			const int f = m * 6;
			mods.push_back({{mf[f], mf[f + 1], mf[f + 2], mf[f + 3], mf[f + 4], mf[f + 5]}, mi[m * 2], mi[m * 2 + 1] != 0});
		}

		const float ax_x = gf[0], ax_y = gf[1], cs = gf[2], pz = gf[3], th = gf[4], depth = gf[5], hc = gf[6];
		const int i0 = gi[0], j0 = gi[1], k0 = gi[2];
		const int nx = gi[3], ny = gi[4], nz = gi[5];
		const int k_start = gi[6], k_end = gi[7];
		const bool local_bite = gi[8] != 0;
		if (nx <= 0 || ny <= 0 || nz <= 0 || nx > 4096 || ny > 4096 || nz > 4096
				|| k_start < 0 || k_end < k_start || k_end > nz) throw Invalid{};
		const int64_t plane_n = int64_t(nx) * int64_t(ny);
		const int64_t total_n64 = plane_n * int64_t(k_end - k_start);
		if (total_n64 <= 0 || total_n64 > 2000000) throw Invalid{};
		const int total_n = int(total_n64);

		const float hz = pz * 0.5f - 0.1f;
		const float gone_lim = cs * (local_bite ? 0.72f : 1.8f);
		const float th_lb = th * 0.35f;
		const float th_05 = th * 0.5f;
		const float th_p1 = th + 0.1f;

		std::vector<uint8_t> st(size_t(total_n), 0);
		std::vector<int32_t> md(size_t(total_n), -1);
		std::vector<float> sv(size_t(total_n), 0.0f);

		// Pass 1: filter valid interior cells via analytic solids & collect surviving points for SIMD _S().
		std::vector<Vec> active_pts;
		std::vector<int32_t> active_idx;
		active_pts.reserve(size_t(total_n) / 2 + 16);
		active_idx.reserve(size_t(total_n) / 2 + 16);

		for (int k = k_start; k < k_end; ++k) {
			const float z = (float(k0 + k) + 0.5f) * pz;
			const int k_off = (k - k_start) * ny * nx;
			for (int j = 0; j < ny; ++j) {
				const float y = ax_y + float(j0 + j) * cs;
				const int row_off = k_off + j * nx;
				for (int i = 0; i < nx; ++i) {
					const Vec p{ax_x + float(i0 + i) * cs, y, z};
					if (local_bite) {
						if (!inside_solids(solids, p, th_lb)) continue;
						int corners_in = 0;
						if (inside_solids(solids, {p.x - hc, p.y - hc, p.z}, 0.04f)) ++corners_in;
						if (inside_solids(solids, {p.x + hc, p.y - hc, p.z}, 0.04f)) ++corners_in;
						if (inside_solids(solids, {p.x - hc, p.y + hc, p.z}, 0.04f)) ++corners_in;
						if (inside_solids(solids, {p.x + hc, p.y + hc, p.z}, 0.04f)) ++corners_in;
						if (corners_in < 2) continue;
					} else {
						if (!inside_solids(solids, p, th_p1)
								|| !inside_solids(solids, {p.x - hc, p.y - hc, p.z}, th_05)
								|| !inside_solids(solids, {p.x + hc, p.y - hc, p.z}, th_05)
								|| !inside_solids(solids, {p.x - hc, p.y + hc, p.z}, th_05)
								|| !inside_solids(solids, {p.x + hc, p.y + hc, p.z}, th_05)
								|| !inside_solids(solids, {p.x, p.y, p.z - hz}, th)
								|| !inside_solids(solids, {p.x, p.y, p.z + hz}, th))
							continue;
					}
					active_pts.push_back(p);
					active_idx.push_back(row_off + i);
				}
			}
		}

		// Pass 2: evaluate smooth field _S() across all valid interior cells (AVX2 8-wide when available).
		std::vector<float> active_s;
#if FLEET_HAVE_X86_AVX2
		if (cpu_has_avx2() && active_pts.size() >= 8) {
			eval_grid_s_avx2(cuts, active_pts, active_s);
		} else
#endif
		{
			active_s.resize(active_pts.size());
			for (size_t q = 0; q < active_pts.size(); ++q) {
				float s = FAR_VAL;
				for (const Cut &ck : cuts) s = std::max(s, field_in_box(ck, active_pts[q], true));
				active_s[q] = s;
			}
		}

		int32_t any_open = 0;
		for (size_t q = 0; q < active_pts.size(); ++q) {
			const int idx = active_idx[q];
			const float s = active_s[q];
			sv[idx] = s;
			const uint8_t cell_st = s > gone_lim ? 3u : (s < -depth ? 2u : 1u); // GONE=3, SOLID=2, OPEN=1
			st[idx] = cell_st;
			if (local_bite && cell_st == 1u) any_open = 1;
			const Vec p = active_pts[q];
			for (const ModBox &mb : mods) {
				if (mb.box.has_point(p)) {
					md[idx] = mb.mod_id;
					if (mb.is_mach) break;
				}
			}
		}

		std::vector<int32_t> flags_out{any_open};
		void *arr = make_out_array(result, 4, err);
		if (!arr) return;
		set_arr_u8(arr, 0, st);
		set_arr_i32(arr, 1, md);
		set_arr_f32(arr, 2, sv);
		set_arr_i32(arr, 3, flags_out);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 4d. Batch Vertex Shading for Stubs: replaces _stubs() per-vertex _S()+_shade()
// =============================================================================
#if FLEET_HAVE_X86_AVX2
__attribute__((target("avx2")))
static void shade_verts_avx2(const std::vector<Cut> &cuts, View<Vec> verts, View<fracture::Tint> cols,
		float ao, float s_cap, fracture::Tint *dst) {
	const int n = verts.n;
	int i = 0;
	alignas(32) float px_a[8], py_a[8], pz_a[8], s_a[8];
	for (; i + 8 <= n; i += 8) {
		for (int l = 0; l < 8; ++l) {
			const Vec p = verts[i + l];
			px_a[l] = p.x; py_a[l] = p.y; pz_a[l] = p.z;
		}
		const __m256 sv = eval_s_smooth_x8(cuts, _mm256_load_ps(px_a), _mm256_load_ps(py_a), _mm256_load_ps(pz_a));
		_mm256_store_ps(s_a, sv);
		for (int l = 0; l < 8; ++l) {
			dst[i + l] = shade_col(cols[i + l], std::min(s_a[l], s_cap), ao);
		}
	}
	for (; i < n; ++i) {
		const Vec p = verts[i];
		float s = FAR_VAL;
		for (const Cut &ck : cuts) s = std::max(s, field_in_box(ck, p, true));
		dst[i] = shade_col(cols[i], std::min(s, s_cap), ao);
	}
}
#endif

void shade_verts(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(fracture::COLOR, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const auto verts = a.vectors();
		const auto cols = a.read<fracture::Tint>(fracture::COLOR, fracture::color_at);
		const auto cf = a.floats();
		const auto ci = a.ints();
		const float ao = float(a.scalar());
		const float s_cap = float(a.scalar());
		if (a.remaining || verts.n != cols.n || !std::isfinite(ao) || !(ao > 0.0f) || !std::isfinite(s_cap)) throw Invalid{};
		if (verts.n == 0) return;
		const auto cuts = unpack_cuts(cf, ci);
		if (cuts.empty()) throw Invalid{};

		void *packed = gd.data[fracture::COLOR](result);
		const int64_t sz = verts.n;
		const void *params[] = {&sz};
		int64_t status = 0;
		resize_col(packed, params, &status, 1);
		auto *dst = status ? nullptr : static_cast<fracture::Tint *>(write_col(packed, 0));
		if (!dst) throw Invalid{};

#if FLEET_HAVE_X86_AVX2
		if (cpu_has_avx2() && verts.n >= 8) {
			shade_verts_avx2(cuts, verts, cols, ao, s_cap, dst);
			return;
		}
#endif
		for (int i = 0; i < verts.n; ++i) {
			const Vec p = verts[i];
			float s = FAR_VAL;
			for (const Cut &ck : cuts) s = std::max(s, field_in_box(ck, p, true));
			dst[i] = shade_col(cols[i], std::min(s, s_cap), ao);
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 4d2. Native Whole-Piece Soot + AO Shader: replaces HullFracture._add_whole()
// =============================================================================
void shade_whole_verts(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(fracture::COLOR, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const auto verts = a.vectors();
		const auto cols = a.read<fracture::Tint>(fracture::COLOR, fracture::color_at);
		const auto sv = a.floats();
		const float ao = float(a.scalar());
		const bool has_dust = a.count() != 0;
		const auto seed_arr = a.ints();
		if (a.remaining || verts.n != cols.n || verts.n != sv.n || seed_arr.n != 1 || !std::isfinite(ao) || !(ao > 0.0f)) throw Invalid{};
		const int32_t seed0 = seed_arr[0];
		if (verts.n == 0) return;

		void *packed = gd.data[fracture::COLOR](result);
		const int64_t sz = verts.n;
		const void *params[] = {&sz};
		int64_t status = 0;
		resize_col(packed, params, &status, 1);
		auto *dst = status ? nullptr : static_cast<fracture::Tint *>(write_col(packed, 0));
		if (!dst) throw Invalid{};

		const fracture::Tint SOOT_C{0.03f, 0.027f, 0.024f, 1.0f};
		for (int i = 0; i < verts.n; ++i) {
			const float s = sv[i];
			fracture::Tint c = cols[i];
			if (has_dust && s > -4.8f) {
				const float amount = 0.71f * smoothstep_hc(-4.8f, -0.65f, s);
				const Vec p = verts[i];
				const float streak = noise_3d_fast(seed0, p.x * 0.74f, p.y * 0.74f, p.z * 0.36f);
				const float w = amount * smoothstep_hc(-0.48f, 0.56f, streak);
				c = {
					c.r + (SOOT_C.r - c.r) * w,
					c.g + (SOOT_C.g - c.g) * w,
					c.b + (SOOT_C.b - c.b) * w,
					c.a + (SOOT_C.a - c.a) * w,
				};
			}
			dst[i] = shade_col(c, s, ao);
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 4e. Native Seam Chunk Extractor: replaces HullFracture.extract_seam_chunks()
// =============================================================================
void extract_seam_tris(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto verts = a.vectors(), norms = a.vectors();
		const auto cf = a.floats();
		const auto ci = a.ints();
		const bool shell = a.count() != 0;
		const float scale = float(a.scalar());
		const int n_sec = a.count();
		const float phase = float(a.scalar());
		if (a.remaining || verts.n != norms.n || verts.n % 3 != 0 || !std::isfinite(scale) || !(scale > 0.0f)
				|| n_sec <= 0 || n_sec > 32 || !std::isfinite(phase)) throw Invalid{};
		const auto cuts = unpack_cuts(cf, ci);
		if (cuts.empty()) throw Invalid{};
		const Cut &cut = cuts[0];
		const int n_excl = int(cuts.size()) - 1;

		auto is_excluded = [&](Vec p) {
			for (int k = 1; k <= n_excl; ++k) {
				if (field_in_box(cuts[k], p, false) >= 0.0f) return true;
			}
			return false;
		};

		constexpr float TAU_F = 6.28318530717958647692f;
		const float inv_tau_nsec = float(n_sec) / TAU_F;
		auto sector_of = [&](Vec p) -> int32_t {
			const Vec q = p - cut.c;
			const float qu = q.dot(cut.u), qv = q.dot(cut.v);
			const float ang = std::atan2(qv, qu) - phase;
			const float jitter = 0.24f * simplex2s_2d(cut.seed, qu * cut.f1, qv * cut.f1);
			int s_idx = fast_floor((ang + jitter) * inv_tau_nsec) % n_sec;
			if (s_idx < 0) s_idx += n_sec;
			return int32_t(s_idx);
		};

		const Box &reg = cut.box;
		const bool transverse = cut.transverse;
		const float direction = cut.n.z;
		const float limit = cut.c.z * direction - (cut.d0 - 0.59f * cut.amp);
		const float emax2 = scale * scale;
		const float sec_lim2 = emax2 * 2.25f;
		const float classify_lim2 = emax2 * 6.25f;

		std::vector<Vec> rv, rn, sv;
		std::vector<float> rs;
		std::vector<int32_t> r_sec, s_sec;
		struct RItem { Vec a, b, c, na, nb, nc; float sa, sb, sc; };
		std::vector<RItem> stack;
		stack.reserve(256);

		const int ntri = verts.n / 3;
		for (int t = 0; t < ntri; ++t) {
			const Vec va = verts[t * 3], vb = verts[t * 3 + 1], vc = verts[t * 3 + 2];
			if (!finite3(va) || !finite3(vb) || !finite3(vc)) throw Invalid{};
			const float tx0 = std::min(va.x, std::min(vb.x, vc.x));
			const float tx1 = std::max(va.x, std::max(vb.x, vc.x));
			const float ty0 = std::min(va.y, std::min(vb.y, vc.y));
			const float ty1 = std::max(va.y, std::max(vb.y, vc.y));
			const float tz0 = std::min(va.z, std::min(vb.z, vc.z));
			const float tz1 = std::max(va.z, std::max(vb.z, vc.z));
			const bool in_reg = !(tx1 < reg.x0 || tx0 > reg.x1 || ty1 < reg.y0 || ty0 > reg.y1 || tz1 < reg.z0 || tz0 > reg.z1);
			const float tl2_tri = std::max(dist2(va, vb), std::max(dist2(vb, vc), dist2(vc, va)));
			const bool fast_rem = transverse
				&& (n_sec <= 1 || tl2_tri <= sec_lim2)
				&& std::min(va.z * direction, std::min(vb.z * direction, vc.z * direction)) >= limit
				&& tx0 >= reg.x0 && tx1 <= reg.x1 && ty0 >= reg.y0 && ty1 <= reg.y1 && tz0 >= reg.z0 && tz1 <= reg.z1;
			if (!fast_rem && !in_reg) continue;

			const Vec na0 = norms[t * 3], nb0 = norms[t * 3 + 1], nc0 = norms[t * 3 + 2];
			if (!shell && !fast_rem) {
				if (tl2_tri <= emax2) {
					const Vec mid_d = (va + vb + vc) * (1.0f / 3.0f);
					if (field_in_box(cut, mid_d, false) >= 0.0f && (n_excl == 0 || !is_excluded(mid_d))) {
						rv.push_back(va); rv.push_back(vb); rv.push_back(vc);
						rn.push_back(na0); rn.push_back(nb0); rn.push_back(nc0);
						rs.push_back(0.5f); rs.push_back(0.5f); rs.push_back(0.5f);
						r_sec.push_back(sector_of(mid_d));
					}
					continue;
				}
			}
			if (fast_rem) {
				const Vec mid_fast = (va + vb + vc) * (1.0f / 3.0f);
				if (n_excl == 0 || !is_excluded(mid_fast)) {
					rv.push_back(va); rv.push_back(vb); rv.push_back(vc);
					rn.push_back(na0); rn.push_back(nb0); rn.push_back(nc0);
					rs.push_back(field_in_box(cut, va, false));
					rs.push_back(field_in_box(cut, vb, false));
					rs.push_back(field_in_box(cut, vc, false));
					r_sec.push_back(sector_of(mid_fast));
				}
				continue;
			}

			const Box tb{tx0, ty0, tz0, tx1, ty1, tz1};
			if (tri_classify_cut(cut, va, vb, vc, tb) < 0) continue;

			stack.clear();
			stack.push_back({va, vb, vc, na0, nb0, nc0,
				field_in_box(cut, va, false), field_in_box(cut, vb, false), field_in_box(cut, vc, false)});
			int iters = 0;
			while (!stack.empty() && iters < 4096) {
				++iters;
				const RItem x = stack.back();
				stack.pop_back();
				const float lab = dist2(x.a, x.b), lbc = dist2(x.b, x.c), lca = dist2(x.c, x.a);
				const float l2 = std::max(lab, std::max(lbc, lca));
				int cls = 0;
				if (l2 > classify_lim2) {
					const Box sbb = tri_box(x.a, x.b, x.c);
					cls = tri_classify_cut(cut, x.a, x.b, x.c, sbb);
					if (cls < 0) continue;
				}
				if (l2 > emax2) {
					const float lm = std::sqrt(l2) * 1.65f;
					const float smax = std::max(x.sa, std::max(x.sb, x.sc));
					const float smin = std::min(x.sa, std::min(x.sb, x.sc));
					bool do_split = false;
					if (cls > 0) {
						do_split = (n_sec > 1) ? (l2 > sec_lim2) : (l2 > emax2 * 5.76f);
					} else if (smax <= FAR_VAL * 0.5f) {
						do_split = reg.intersects(tri_box(x.a, x.b, x.c));
					} else {
						do_split = (smax > -lm && smin < lm) || (n_sec > 1 && l2 > sec_lim2 && smax >= 0.0f);
					}
					if (do_split) {
						if (lab >= lbc && lab >= lca) {
							const Vec m = (x.a + x.b) * 0.5f, nm = mid_n(x.na, x.nb);
							const float sm = field_in_box(cut, m, false);
							stack.push_back({x.a, m, x.c, x.na, nm, x.nc, x.sa, sm, x.sc});
							stack.push_back({m, x.b, x.c, nm, x.nb, x.nc, sm, x.sb, x.sc});
						} else if (lbc >= lca) {
							const Vec m = (x.b + x.c) * 0.5f, nm = mid_n(x.nb, x.nc);
							const float sm = field_in_box(cut, m, false);
							stack.push_back({x.a, x.b, m, x.na, x.nb, nm, x.sa, x.sb, sm});
							stack.push_back({x.a, m, x.c, x.na, nm, x.nc, x.sa, sm, x.sc});
						} else {
							const Vec m = (x.c + x.a) * 0.5f, nm = mid_n(x.nc, x.na);
							const float sm = field_in_box(cut, m, false);
							stack.push_back({x.a, x.b, m, x.na, x.nb, nm, x.sa, x.sb, sm});
							stack.push_back({m, x.b, x.c, nm, x.nb, x.nc, sm, x.sb, x.sc});
						}
						continue;
					}
				}
				if (x.sa < 0.0f && x.sb < 0.0f && x.sc < 0.0f) continue;
				const Vec xmid = (x.a + x.b + x.c) * (1.0f / 3.0f);
				if (n_excl > 0 && is_excluded(xmid)) continue;
				if (x.sa >= 0.0f && x.sb >= 0.0f && x.sc >= 0.0f) {
					rv.push_back(x.a); rv.push_back(x.b); rv.push_back(x.c);
					rn.push_back(x.na); rn.push_back(x.nb); rn.push_back(x.nc);
					rs.push_back(x.sa); rs.push_back(x.sb); rs.push_back(x.sc);
					r_sec.push_back(sector_of(xmid));
					continue;
				}
				// Clip leaf removed (keep S >= 0, bias_removed = true)
				const Vec vp[3] = {x.a, x.b, x.c};
				const Vec np[3] = {x.na, x.nb, x.nc};
				const float sp[3] = {x.sa, x.sb, x.sc};
				Vec pp[4], pn[4], cross[4];
				float ps[4];
				int cross_idx[4];
				int np_out = 0, ncross = 0, nin = 0;
				Vec inp{0.0f, 0.0f, 0.0f};
				for (int i = 0; i < 3; ++i) {
					const int j = (i + 1) % 3;
					if (sp[i] >= 0.0f) {
						pp[np_out] = vp[i]; pn[np_out] = np[i]; ps[np_out] = sp[i]; ++np_out;
					} else {
						inp = inp + vp[i]; ++nin;
					}
					if ((sp[i] >= 0.0f) != (sp[j] >= 0.0f)) {
						const float f = cross_t_single(cut, vp[i], vp[j], sp[i], sp[j], false, true);
						const Vec q = lerp_v(vp[i], vp[j], f);
						pp[np_out] = q;
						pn[np_out] = mid_n(lerp_v(np[i], np[j], f), np[i]);
						ps[np_out] = 0.0f;
						if (ncross < 4) { cross[ncross] = q; cross_idx[ncross] = np_out; ++ncross; }
						++np_out;
					}
				}
				for (int k = 1; k < np_out - 1; ++k) {
					const Vec rt_mid = (pp[0] + pp[k] + pp[k + 1]) * (1.0f / 3.0f);
					rv.push_back(pp[0]); rv.push_back(pp[k]); rv.push_back(pp[k + 1]);
					rn.push_back(pn[0]); rn.push_back(pn[k]); rn.push_back(pn[k + 1]);
					rs.push_back(ps[0]); rs.push_back(ps[k]); rs.push_back(ps[k + 1]);
					r_sec.push_back(sector_of(rt_mid));
				}
				if (shell && ncross == 2 && nin > 0) {
					const Vec q0 = cross[0], q1 = cross[1];
					const Vec fn = norm_safe(x.na + x.nb + x.nc, x.na);
					Vec e = q1 - q0;
					const float el2 = e.dot(e);
					if (el2 >= 1e-10f) {
						e = e * (1.0f / std::sqrt(el2));
						Vec od = inp * (1.0f / float(nin)) - (q0 + q1) * 0.5f;
						od = od - e * od.dot(e);
						od = od - fn * od.dot(fn);
						const float odl2 = od.dot(od);
						if (odl2 >= 1e-10f) {
							od = od * (1.0f / std::sqrt(odl2));
							Vec rt_mid = (q0 + q1) * 0.5f;
							const int ci0 = cross_idx[0], ci1 = cross_idx[1];
							for (int k = 1; k < np_out - 1; ++k) {
								if ((ci0 == 0 || ci0 == k || ci0 == k + 1) && (ci1 == 0 || ci1 == k || ci1 == k + 1)) {
									rt_mid = (pp[0] + pp[k] + pp[k + 1]) * (1.0f / 3.0f);
									break;
								}
							}
							sv.push_back(q0); sv.push_back(q1); sv.push_back(fn); sv.push_back(od);
							s_sec.push_back(sector_of(rt_mid));
						}
					}
				}
			}
		}

		void *arr = make_out_array(result, 6, err);
		if (!arr) return;
		set_arr_v3(arr, 0, rv);
		set_arr_v3(arr, 1, rn);
		set_arr_f32(arr, 2, rs);
		set_arr_i32(arr, 3, r_sec);
		set_arr_v3(arr, 4, sv);
		set_arr_i32(arr, 5, s_sec);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 4f. Native Solidifier for Detached Chunk / Seam Pieces
//     Replaces inner backing, open-edge boundary hash map, and 3-layer rims.
// =============================================================================
struct QEdgeKey {
	int32_t x0, y0, z0, x1, y1, z1;
	bool operator==(const QEdgeKey &o) const {
		return x0 == o.x0 && y0 == o.y0 && z0 == o.z0 && x1 == o.x1 && y1 == o.y1 && z1 == o.z1;
	}
};

struct QEdgeHash {
	size_t operator()(const QEdgeKey &k) const {
		uint64_t h1 = uint64_t(uint32_t(k.x0)) * 73856093ull ^ uint64_t(uint32_t(k.y0)) * 19349663ull ^ uint64_t(uint32_t(k.z0)) * 83492791ull;
		uint64_t h2 = uint64_t(uint32_t(k.x1)) * 73856093ull ^ uint64_t(uint32_t(k.y1)) * 19349663ull ^ uint64_t(uint32_t(k.z1)) * 83492791ull;
		uint64_t h = h1 ^ (h2 * 0x9e3779b97f4a7c15ull + 0x9e3779b9ull + (h1 << 6) + (h1 >> 2));
		h ^= h >> 33; h *= 0xff51afd7ed558ccdull; h ^= h >> 33;
		return size_t(h);
	}
};

static inline QEdgeKey make_qedge(Vec p0, Vec p1) {
	const int32_t q0x = int32_t(std::lround(p0.x * 50.0f));
	const int32_t q0y = int32_t(std::lround(p0.y * 50.0f));
	const int32_t q0z = int32_t(std::lround(p0.z * 50.0f));
	const int32_t q1x = int32_t(std::lround(p1.x * 50.0f));
	const int32_t q1y = int32_t(std::lround(p1.y * 50.0f));
	const int32_t q1z = int32_t(std::lround(p1.z * 50.0f));
	const bool ord = q0x < q1x || (q0x == q1x && (q0y < q1y || (q0y == q1y && q0z < q1z)));
	return ord ? QEdgeKey{q0x, q0y, q0z, q1x, q1y, q1z} : QEdgeKey{q1x, q1y, q1z, q0x, q0y, q0z};
}

void solidify_piece_shell(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto sv_tri = a.vectors(), sn_tri = a.vectors();
		const auto ss_tri = a.floats();
		const auto in_segs = a.vectors(); // 4 Vecs per segment: q0, q1, fn, od
		const auto cf = a.floats();
		const auto ci = a.ints();
		const float th = float(a.scalar());
		const bool close_open = a.count() != 0;
		const bool force_all = a.count() != 0;
		const bool add_ribs = a.count() != 0;
		if (a.remaining || sv_tri.n != sn_tri.n || sv_tri.n != ss_tri.n || sv_tri.n % 3 != 0
				|| in_segs.n % 4 != 0 || !std::isfinite(th) || th < 0.0f) throw Invalid{};
		const auto cuts = unpack_cuts(cf, ci);
		if (cuts.empty()) throw Invalid{};
		const Cut &cut = cuts[0];

		const int ntri = sv_tri.n / 3;
		const int n_in_segs = in_segs.n / 4;

		std::vector<Vec> tv, tn, rib_v;
		std::vector<fracture::Tint> tc;
		tv.reserve(size_t(ntri) * 3 + size_t(n_in_segs) * 18);
		tn.reserve(tv.capacity());
		tc.reserve(tv.capacity());

		struct RimSeg { Vec q0, q1, fn, od; float rd; };
		std::vector<RimSeg> all_rims;
		all_rims.reserve(size_t(n_in_segs) + 64);

		const float inv_lip = 1.0f / std::max(th * 4.5f, 0.2f);
		if (close_open && !force_all) {
			// Flat open-addressed quantized-edge table + deferred singleton-only rim math.
			// Preserves exact undirected multiplicity, explicit-segment blocking, and source order.
			struct FlatEdgeSlot { QEdgeKey key; uint32_t ep; uint8_t cnt; };
			static thread_local std::vector<FlatEdgeSlot> ft_tab;
			static thread_local uint32_t ft_ep = 0;
			const size_t need_cap = std::max<size_t>(64, (size_t(ntri) * 3 + size_t(n_in_segs)) * 2);
			size_t cap = 64;
			while (cap < need_cap) cap <<= 1;
			if (ft_tab.size() < cap || ++ft_ep == 0) {
				ft_tab.assign(cap, FlatEdgeSlot{{0,0,0,0,0,0}, 0, 0});
				ft_ep = 1;
			}
			const size_t mask = ft_tab.size() - 1;
			const uint32_t ep = ft_ep;
			const QEdgeHash qh{};
			auto ft_slot = [&](const QEdgeKey &ek) -> FlatEdgeSlot & {
				size_t idx = qh(ek) & mask;
				for (;;) {
					FlatEdgeSlot &s = ft_tab[idx];
					if (s.ep != ep) {
						s.key = ek; s.ep = ep; s.cnt = 0;
						return s;
					}
					if (s.key == ek) return s;
					idx = (idx + 1) & mask;
				}
			};

			for (int t = 0; t < ntri; ++t) {
				const Vec p0 = sv_tri[t * 3], p1 = sv_tri[t * 3 + 1], p2 = sv_tri[t * 3 + 2];
				const Vec n0 = sn_tri[t * 3], n1 = sn_tri[t * 3 + 1], n2 = sn_tri[t * 3 + 2];
				const float s0 = ss_tri[t * 3], s1 = ss_tri[t * 3 + 1], s2 = ss_tri[t * 3 + 2];

				const Vec pts[3] = {p0, p1, p2};
				for (int ei = 0; ei < 3; ++ei) {
					FlatEdgeSlot &sl = ft_slot(make_qedge(pts[ei], pts[(ei + 1) % 3]));
					if (sl.cnt < 2) ++sl.cnt;
				}

				const Vec l0 = p0 - n0 * th, l1 = p1 - n1 * th, l2 = p2 - n2 * th;
				const Vec area = cross_v(l1 - l0, l2 - l0);
				const float al2 = area.dot(area);
				if (al2 > 1e-12f) {
					const Vec facet = area * (-1.0f / std::sqrt(al2));
					const Vec lv[3] = {l0, l1, l2};
					const Vec pv[3] = {p0, p1, p2};
					const Vec nv[3] = {n0, n1, n2};
					const float svv[3] = {s0, s1, s2};
					static const int ORD[3] = {0, 2, 1};
					for (int oi = 0; oi < 3; ++oi) {
						const int v = ORD[oi];
						Vec bn = nv[v] * -1.0f;
						if (bn.dot(facet) < 0.67f) bn = facet;
						const float lip = std::max(0.0f, 1.0f - svv[v] * inv_lip);
						const float h = lip > 0.0f ? heat_at(cut, pv[v]) : 0.0f;
						tv.push_back(lv[v]);
						tn.push_back(bn);
						tc.push_back({h, lip, 0.72f, 0.95f});
					}
				}
			}

			for (int k = 0; k < n_in_segs; ++k) {
				const Vec q0 = in_segs[k * 4], q1 = in_segs[k * 4 + 1], fn = in_segs[k * 4 + 2], od = in_segs[k * 4 + 3];
				ft_slot(make_qedge(q0, q1)).cnt = 3; // blocked by explicit rim
				all_rims.push_back({q0, q1, fn, od, 0.0f});
			}

			for (int t = 0; t < ntri; ++t) {
				const Vec p0 = sv_tri[t * 3], p1 = sv_tri[t * 3 + 1], p2 = sv_tri[t * 3 + 2];
				const Vec pts[3] = {p0, p1, p2};
				uint32_t single_m = 0;
				for (int ei = 0; ei < 3; ++ei) {
					if (ft_slot(make_qedge(pts[ei], pts[(ei + 1) % 3])).cnt == 1) single_m |= (1u << ei);
				}
				if (!single_m) continue;
				const Vec n0 = sn_tri[t * 3], n1 = sn_tri[t * 3 + 1], n2 = sn_tri[t * 3 + 2];
				const Vec fn_sum = n0 + n1 + n2;
				const float fn_l2 = fn_sum.dot(fn_sum);
				const Vec fn = fn_l2 > 1e-12f ? fn_sum * (1.0f / std::sqrt(fn_l2)) : Vec{0.0f, 0.0f, 0.0f};
				if (fn.dot(fn) <= 0.5f) continue;
				const Vec tc_mid = (p0 + p1 + p2) * (1.0f / 3.0f);
				for (int ei = 0; ei < 3; ++ei) {
					if (!(single_m & (1u << ei))) continue;
					const Vec ep0 = pts[ei], ep1 = pts[(ei + 1) % 3];
					if (dist2(ep0, ep1) <= 1e-6f) continue;
					const Vec ed = norm_safe(ep1 - ep0, Vec{1.0f, 0.0f, 0.0f});
					Vec out_e = (ep0 + ep1) * 0.5f - tc_mid;
					out_e = out_e - ed * out_e.dot(ed);
					out_e = out_e - fn * out_e.dot(fn);
					const float ol2 = out_e.dot(out_e);
					if (ol2 > 1e-6f) {
						const Vec od = out_e * (1.0f / std::sqrt(ol2));
						all_rims.push_back({ep0, ep1, fn, od, 0.0f});
					}
				}
			}
		} else {
			std::unordered_map<QEdgeKey, int32_t, QEdgeHash> edge_counts;
			std::vector<std::pair<QEdgeKey, RimSeg>> edge_list;
			std::vector<RimSeg> root_cand;
			float root_min_d = 1e30f;
			if (close_open && ntri > 0) {
				edge_counts.reserve(size_t(ntri) * 2);
				edge_list.reserve(size_t(ntri) * 2);
			}

			for (int t = 0; t < ntri; ++t) {
				const Vec p0 = sv_tri[t * 3], p1 = sv_tri[t * 3 + 1], p2 = sv_tri[t * 3 + 2];
				const Vec n0 = sn_tri[t * 3], n1 = sn_tri[t * 3 + 1], n2 = sn_tri[t * 3 + 2];
				const float s0 = ss_tri[t * 3], s1 = ss_tri[t * 3 + 1], s2 = ss_tri[t * 3 + 2];

				if (close_open) {
					const Vec fn_sum = n0 + n1 + n2;
					const float fn_l2 = fn_sum.dot(fn_sum);
					const Vec fn = fn_l2 > 1e-12f ? fn_sum * (1.0f / std::sqrt(fn_l2)) : Vec{0.0f, 0.0f, 0.0f};
					const Vec tc_mid = (p0 + p1 + p2) * (1.0f / 3.0f);
					const Vec pts[3] = {p0, p1, p2};
					for (int ei = 0; ei < 3; ++ei) {
						const Vec ep0 = pts[ei], ep1 = pts[(ei + 1) % 3];
						const QEdgeKey ek = make_qedge(ep0, ep1);
						int32_t &cnt = edge_counts[ek];
						++cnt;
						if (cnt == 1 && dist2(ep0, ep1) > 1e-6f && fn.dot(fn) > 0.5f) {
							const Vec ed = norm_safe(ep1 - ep0, Vec{1.0f, 0.0f, 0.0f});
							Vec out_e = (ep0 + ep1) * 0.5f - tc_mid;
							out_e = out_e - ed * out_e.dot(ed);
							out_e = out_e - fn * out_e.dot(fn);
							const float ol2 = out_e.dot(out_e);
							if (ol2 > 1e-6f) {
								const Vec od = out_e * (1.0f / std::sqrt(ol2));
								const float rd = force_all ? ((ep0 + ep1) * 0.5f - cut.c).dot(cut.n) : 0.0f;
								const RimSeg rs{ep0, ep1, fn, od, rd};
								edge_list.push_back({ek, rs});
								if (force_all) {
									if (rd < root_min_d) root_min_d = rd;
									root_cand.push_back(rs);
								}
							}
						}
					}
				}

				// Reversed dark hull backing offset inward by local gauge `th`.
				const Vec l0 = p0 - n0 * th, l1 = p1 - n1 * th, l2 = p2 - n2 * th;
				const Vec area = cross_v(l1 - l0, l2 - l0);
				const float al2 = area.dot(area);
				if (al2 > 1e-12f) {
					// Reversed winding (0, 2, 1) faces inward (-cross(l1-l0, l2-l0)).
					const Vec facet = area * (-1.0f / std::sqrt(al2));
					const Vec lv[3] = {l0, l1, l2};
					const Vec pv[3] = {p0, p1, p2};
					const Vec nv[3] = {n0, n1, n2};
					const float svv[3] = {s0, s1, s2};
					static const int ORD[3] = {0, 2, 1};
					for (int oi = 0; oi < 3; ++oi) {
						const int v = ORD[oi];
						Vec bn = nv[v] * -1.0f;
						if (bn.dot(facet) < 0.67f) bn = facet;
						const float lip = std::max(0.0f, 1.0f - svv[v] * inv_lip);
						const float h = lip > 0.0f ? heat_at(cut, pv[v]) : 0.0f;
						tv.push_back(lv[v]);
						tn.push_back(bn);
						tc.push_back({h, lip, 0.72f, 0.95f});
					}
				}
			}

			std::unordered_map<QEdgeKey, bool, QEdgeHash> rim_edges;
			if (close_open && n_in_segs > 0) rim_edges.reserve(size_t(n_in_segs) * 2);
			for (int k = 0; k < n_in_segs; ++k) {
				const Vec q0 = in_segs[k * 4], q1 = in_segs[k * 4 + 1], fn = in_segs[k * 4 + 2], od = in_segs[k * 4 + 3];
				if (close_open) rim_edges[make_qedge(q0, q1)] = true;
				all_rims.push_back({q0, q1, fn, od, 0.0f});
			}
			if (close_open) {
				for (const auto &kv : edge_list) {
					if (edge_counts[kv.first] == 1 && rim_edges.find(kv.first) == rim_edges.end()) {
						all_rims.push_back(kv.second);
					}
				}
			}
			if (all_rims.empty() && !root_cand.empty()) {
				const float root_tol = root_min_d + std::max(th * 2.5f, 0.35f);
				for (const RimSeg &rc : root_cand) {
					if (rc.rd <= root_tol) {
						all_rims.push_back(rc);
						if (all_rims.size() >= 16) break;
					}
				}
				if (all_rims.empty()) all_rims.push_back(root_cand[0]);
			}
		}

		const float min_rib_len2 = (th * 1.4f) * (th * 1.4f);
		for (const RimSeg &sg : all_rims) {
			const Vec q0 = sg.q0, q1 = sg.q1, fn = sg.fn, od = sg.od;
			const float h0 = heat_at(cut, q0), h1 = heat_at(cut, q1);
			const fracture::Tint c0{h0, hash_hp(q0, 9), 0.0f, 1.0f};
			const fracture::Tint c1{h1, hash_hp(q1, 9), 0.0f, 1.0f};
			const Vec b0 = q0 - fn * th, b1 = q1 - fn * th;
			const Vec inset0 = od * (-th * (0.14f + c0.g * 0.28f));
			const Vec inset1 = od * (-th * (0.14f + c1.g * 0.28f));
			const Vec a0 = q0 - fn * (th * 0.22f) + inset0;
			const Vec a1 = q1 - fn * (th * 0.22f) + inset1;
			const Vec d0 = b0 + fn * (th * 0.18f) + inset0;
			const Vec d1 = b1 + fn * (th * 0.18f) + inset1;
			rim_put(tv, tn, tc, q0, q1, a0, a1, norm_safe(od + fn, od), c0, c1, 0.0f, 0.22f);
			rim_put(tv, tn, tc, a0, a1, d0, d1, od, c0, c1, 0.22f, 0.82f);
			rim_put(tv, tn, tc, d0, d1, b0, b1, norm_safe(od - fn, od), c0, c1, 0.82f, 1.0f);
			if (add_ribs && dist2(q0, q1) > min_rib_len2 && hash_hp(q0 + q1, 41) < 0.35f) {
				rib_v.push_back(b0); rib_v.push_back(b1); rib_v.push_back(fn);
			}
		}

		void *arr = make_out_array(result, 4, err);
		if (!arr) return;
		set_arr_v3(arr, 0, tv);
		set_arr_v3(arr, 1, tn);
		set_arr_col(arr, 2, tc);
		set_arr_v3(arr, 3, rib_v);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// =============================================================================
// 4g. Split Surface Packer: returns [fbytes (U8), abytes (U8), bounds (F32[6]: lo, hi)]
//     Exact lo/hi bounds (zero hi-lo rounding drift) and zero byte-slice copies.
// =============================================================================
void pack_surface_parts(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const auto points = a.vectors(), normals = a.vectors();
		const auto colors = a.read<fracture::Tint>(fracture::COLOR, fracture::color_at);
		const auto uv = a.read<fracture::UVPair>(fracture::UV, fracture::uv_at);
		const int count = points.n;
		if (a.remaining || !count || count % 3 || normals.n != count
				|| (colors.n && colors.n != count) || (uv.n && uv.n != count)) throw Invalid{};

		const int attr_stride = (colors.n ? 4 : 0) + (uv.n ? 8 : 0);
		std::vector<uint8_t> fbytes(size_t(count) * 8u);
		std::vector<uint8_t> abytes(size_t(count) * size_t(attr_stride));
		uint8_t *attr = abytes.data();
		int32_t prev_f0 = 0, prev_f1 = 0;
		Vec lo = points[0], hi = lo;
		for (int i = 0; i < count; ++i) {
			const Vec p = points[i], normal = normals[i];
			if (!finite3(p)) throw Invalid{};
			lo = {std::min(lo.x, p.x), std::min(lo.y, p.y), std::min(lo.z, p.z)};
			hi = {std::max(hi.x, p.x), std::max(hi.y, p.y), std::max(hi.z, p.z)};
			int32_t fpair[2];
			if (i && !std::memcmp(normals.bytes + size_t(i) * sizeof(Vec), normals.bytes + size_t(i - 1) * sizeof(Vec), sizeof(Vec))) {
				fpair[0] = prev_f0;
				fpair[1] = prev_f1;
			} else {
				const Vec v = fracture::unit(normal);
				const Vec tangent{
					-normal.x * v.z - normal.y * v.y,
					normal.y * v.x - normal.z * v.z,
					normal.z * v.y + normal.x * v.x};
				fpair[0] = int32_t(fracture::oct16(normal, false));
				fpair[1] = tangent.dot(tangent) == 0.0f ? INT32_MIN : int32_t(fracture::oct16(fracture::unit(tangent), true));
				prev_f0 = fpair[0];
				prev_f1 = fpair[1];
			}
			std::memcpy(fbytes.data() + size_t(i) * 8u, fpair, 8);
			if (colors.n) {
				const fracture::Tint c = colors[i];
				attr[0] = fracture::byte(c.r);
				attr[1] = fracture::byte(c.g);
				attr[2] = fracture::byte(c.b);
				attr[3] = fracture::byte(c.a);
				attr += 4;
			}
			if (uv.n) {
				const fracture::UVPair pair = uv[i];
				if (!std::isfinite(pair.u) || !std::isfinite(pair.v)) throw Invalid{};
				std::memcpy(attr, &pair, 8);
				attr += 8;
			}
		}
		std::vector<float> bounds{lo.x, lo.y, lo.z, hi.x, hi.y, hi.z};
		void *arr = make_out_array(result, 3, err);
		if (!arr) return;
		set_arr_u8(arr, 0, fbytes);
		set_arr_u8(arr, 1, abytes);
		set_arr_f32(arr, 2, bounds);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void initialize(void *resize) {
	auto getter = load<GDExtensionInterfaceGetVariantGetInternalPtrFunc>("variant_get_ptr_internal_getter");
	auto builtin = load<GDExtensionInterfaceVariantGetPtrBuiltinMethod>("variant_get_ptr_builtin_method");
	gd.data[ARR] = getter(ARR);
	gd.data[U8] = getter(U8);
	resize_arr = builtin(ARR, resize, 848867239);
	resize_v3 = builtin(V3, resize, 848867239);
	resize_f32 = builtin(F32, resize, 848867239);
	resize_col = builtin(fracture::COLOR, resize, 848867239);
	resize_u8 = builtin(U8, resize, 848867239);
	arr_at = load<decltype(arr_at)>("array_operator_index");
	write_v3 = load<decltype(write_v3)>("packed_vector3_array_operator_index");
	write_f32 = load<decltype(write_f32)>("packed_float32_array_operator_index");
	write_col = load<decltype(write_col)>("packed_color_array_operator_index");
	write_u8 = load<decltype(write_u8)>("packed_byte_array_operator_index");
}

} // namespace hull_cut
