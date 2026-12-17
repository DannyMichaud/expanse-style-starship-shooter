// High-throughput native simulation kernels for Flip & Burn (Linux GDExtension + Web WASM).
// Pure math on borrowed Godot Packed*Arrays: no scene objects, RIDs, or rendering calls.
// Included inside anonymous namespace of native/broadphase.cpp.
namespace sim {

GDExtensionPtrBuiltInMethod resize_f32;
GDExtensionPtrBuiltInMethod resize_f64;
GDExtensionPtrBuiltInMethod resize_v3;
GDExtensionInterfacePackedFloat32ArrayOperatorIndex write_f32;
GDExtensionInterfacePackedFloat64ArrayOperatorIndex write_f64;
GDExtensionInterfacePackedVector3ArrayOperatorIndex write_v3;

static float *alloc_f32(void *result, int64_t count) {
	if (!resize_f32 || !write_f32 || count <= 0 || count > INT32_MAX / 4) throw Invalid{};
	void *packed = gd.data[F32](result);
	const void *params[] = {&count};
	int64_t status = 0;
	resize_f32(packed, params, &status, 1);
	float *dest = status ? nullptr : write_f32(packed, 0);
	if (!dest) throw Invalid{};
	return dest;
}

static double *alloc_f64(void *result, int64_t count) {
	if (!resize_f64 || !write_f64 || count <= 0 || count > INT32_MAX / 8) throw Invalid{};
	void *packed = gd.data[F64](result);
	const void *params[] = {&count};
	int64_t status = 0;
	resize_f64(packed, params, &status, 1);
	double *dest = status ? nullptr : write_f64(packed, 0);
	if (!dest) throw Invalid{};
	return dest;
}

static unsigned char *alloc_v3_bytes(void *result, int64_t count) {
	if (!resize_v3 || !write_v3 || count <= 0 || count > INT32_MAX / 12) throw Invalid{};
	void *packed = gd.data[V3](result);
	const void *params[] = {&count};
	int64_t status = 0;
	resize_v3(packed, params, &status, 1);
	void *ptr = status ? nullptr : write_v3(packed, 0);
	if (!ptr) throw Invalid{};
	return static_cast<unsigned char *>(ptr);
}

static inline void store_v3(unsigned char *base, int64_t idx, const Vec &v) {
	std::memcpy(base + idx * 12, &v, sizeof(Vec));
}

// ---------------------------------------------------------------------------
// Ordered 16-row SoA sphere screen with runtime AVX-512F / AVX2 / scalar dispatch.
// Preserves ascending ordinal order and exact IEEE-754 left-associated float32 d^2.
// ---------------------------------------------------------------------------
struct alignas(64) ScreenBlock16 {
	float x[16], y[16], z[16];
	uint32_t valid_mask = 0;
};

static inline uint32_t screen16_mask_le_scalar(const ScreenBlock16 &b, Vec q, float cap) {
	uint32_t m = 0;
	for (int i = 0; i < 16; ++i) {
		const float dx = b.x[i] - q.x;
		const float dy = b.y[i] - q.y;
		const float dz = b.z[i] - q.z;
		if ((dx * dx + dy * dy) + dz * dz <= cap) m |= (1u << i);
	}
	return m & b.valid_mask;
}

#if FLEET_HAVE_X86_AVX2
__attribute__((target("avx2")))
static uint32_t screen16_mask_le_avx2(const ScreenBlock16 &b, Vec q, float cap) {
	const __m256 qx = _mm256_set1_ps(q.x);
	const __m256 qy = _mm256_set1_ps(q.y);
	const __m256 qz = _mm256_set1_ps(q.z);
	const __m256 vc = _mm256_set1_ps(cap);
	uint32_t m = 0;
	for (int i = 0; i < 16; i += 8) {
		const __m256 dx = _mm256_sub_ps(_mm256_load_ps(b.x + i), qx);
		const __m256 dy = _mm256_sub_ps(_mm256_load_ps(b.y + i), qy);
		const __m256 dz = _mm256_sub_ps(_mm256_load_ps(b.z + i), qz);
		const __m256 ds = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(dx, dx), _mm256_mul_ps(dy, dy)), _mm256_mul_ps(dz, dz));
		m |= uint32_t(_mm256_movemask_ps(_mm256_cmp_ps(ds, vc, _CMP_LE_OQ))) << i;
	}
	return m & b.valid_mask;
}

__attribute__((target("avx512f")))
static uint32_t screen16_mask_le_avx512(const ScreenBlock16 &b, Vec q, float cap) {
	const __m512 dx = _mm512_sub_ps(_mm512_load_ps(b.x), _mm512_set1_ps(q.x));
	const __m512 dy = _mm512_sub_ps(_mm512_load_ps(b.y), _mm512_set1_ps(q.y));
	const __m512 dz = _mm512_sub_ps(_mm512_load_ps(b.z), _mm512_set1_ps(q.z));
	const __m512 ds = _mm512_add_ps(_mm512_add_ps(_mm512_mul_ps(dx, dx), _mm512_mul_ps(dy, dy)), _mm512_mul_ps(dz, dz));
	return uint32_t(_mm512_cmp_ps_mask(ds, _mm512_set1_ps(cap), _CMP_LE_OQ)) & b.valid_mask;
}
#endif

static inline uint32_t screen16_mask_le(const ScreenBlock16 &b, Vec q, float cap, int simd_lvl) {
#if FLEET_HAVE_X86_AVX2
	if (simd_lvl >= 2) return screen16_mask_le_avx512(b, q, cap);
	if (simd_lvl == 1) return screen16_mask_le_avx2(b, q, cap);
#else
	(void)simd_lvl;
#endif
	return screen16_mask_le_scalar(b, q, cap);
}

template<class GetPos>
static inline bool build_screen16(std::vector<ScreenBlock16> &blocks, int n, GetPos get_pos) {
	const int nb = (n + 15) >> 4;
	blocks.resize(size_t(nb));
	bool all_finite = true;
	for (int b = 0; b < nb; ++b) {
		ScreenBlock16 &blk = blocks[b];
		const int base = b << 4;
		const int cnt = std::min(16, n - base);
		blk.valid_mask = (cnt == 16) ? 0xFFFFu : ((1u << cnt) - 1u);
		for (int l = 0; l < cnt; ++l) {
			const Vec p = get_pos(base + l);
			blk.x[l] = p.x; blk.y[l] = p.y; blk.z[l] = p.z;
			if (!(std::isfinite(p.x) && std::isfinite(p.y) && std::isfinite(p.z))) all_finite = false;
		}
		for (int l = cnt; l < 16; ++l) {
			blk.x[l] = 0.0f; blk.y[l] = 0.0f; blk.z[l] = 0.0f;
		}
	}
	return all_finite;
}

// ---------------------------------------------------------------------------
// Seat 3 verified SIMD helpers (runtime AVX-512F / AVX2 / scalar dispatch).
// Preserves exact IEEE-754 float32/float64 operation order & tie-breaking.
// ---------------------------------------------------------------------------
static inline Vec vnorm(Vec a);

struct PilotRailPacket {
	std::vector<float> x, y, z, vx, vy, vz, dx, dy, dz, age;
	std::vector<int32_t> id;
	void pack(const View<Vec> &rpos, const View<Vec> &rvel, const View<Vec> &rdir,
			const View<int> &rfac, const View<float> &rage, int my_fac) {
		x.clear(); y.clear(); z.clear();
		vx.clear(); vy.clear(); vz.clear();
		dx.clear(); dy.clear(); dz.clear();
		age.clear(); id.clear();
		const int R = rpos.n;
		for (int k = 0; k < R; ++k) {
			if (rfac[k] == my_fac) continue;
			const Vec p = rpos[k], v = rvel[k];
			const Vec d = (k < rdir.n) ? rdir[k] : vnorm(v);
			x.push_back(p.x); y.push_back(p.y); z.push_back(p.z);
			vx.push_back(v.x); vy.push_back(v.y); vz.push_back(v.z);
			dx.push_back(d.x); dy.push_back(d.y); dz.push_back(d.z);
			age.push_back(rage[k]);
			id.push_back(k);
		}
	}
};

#if FLEET_HAVE_X86_AVX2
__attribute__((target("avx2")))
static void pilot_rail_filter_avx2(const PilotRailPacket &pkt, Vec pos, Vec vel,
		double react_t, double bound, double max_a_avail, std::vector<int32_t> &out) {
	out.clear();
	const int n = int(pkt.id.size());
	const __m128 px = _mm_set1_ps(pos.x), py = _mm_set1_ps(pos.y), pz = _mm_set1_ps(pos.z);
	const __m128 pvx = _mm_set1_ps(vel.x), pvy = _mm_set1_ps(vel.y), pvz = _mm_set1_ps(vel.z);
	const __m256d v_react = _mm256_set1_pd(react_t);
	const __m256d v_100 = _mm256_set1_pd(100.0);
	const __m256d v_1 = _mm256_set1_pd(1.0);
	const __m256d v_008 = _mm256_set1_pd(0.08);
	const __m256d v_6 = _mm256_set1_pd(6.0);
	const __m256d v_bound = _mm256_set1_pd(bound);
	const __m256d v_ha = _mm256_set1_pd(max_a_avail * 0.5);
	const __m256d v_neg0 = _mm256_set1_pd(-0.0);
	int j = 0;
	for (; j + 4 <= n; j += 4) {
		const __m128 rx = _mm_loadu_ps(pkt.x.data() + j), ry = _mm_loadu_ps(pkt.y.data() + j), rz = _mm_loadu_ps(pkt.z.data() + j);
		const __m128 rvx = _mm_loadu_ps(pkt.vx.data() + j), rvy = _mm_loadu_ps(pkt.vy.data() + j), rvz = _mm_loadu_ps(pkt.vz.data() + j);
		const __m128 u = _mm_sub_ps(pvx, rvx), v = _mm_sub_ps(pvy, rvy), w = _mm_sub_ps(pvz, rvz);
		const __m256d spd = _mm256_cvtps_pd(_mm_add_ps(_mm_add_ps(_mm_mul_ps(u, u), _mm_mul_ps(v, v)), _mm_mul_ps(w, w)));
		const __m128 d0x = _mm_sub_ps(px, rx), d0y = _mm_sub_ps(py, ry), d0z = _mm_sub_ps(pz, rz);
		const __m256d dot0 = _mm256_cvtps_pd(_mm_add_ps(_mm_add_ps(_mm_mul_ps(d0x, u), _mm_mul_ps(d0y, v)), _mm_mul_ps(d0z, w)));
		const __m256d m_spd = _mm256_cmp_pd(spd, v_100, _CMP_GE_OQ);
		const __m256d denom = _mm256_blendv_pd(v_1, spd, m_spd);
		const __m256d t = _mm256_div_pd(_mm256_xor_pd(dot0, v_neg0), denom);
		const __m256d age_d = _mm256_cvtps_pd(_mm_loadu_ps(pkt.age.data() + j));
		__m256d valid = _mm256_and_pd(_mm256_cmp_pd(age_d, v_react, _CMP_GE_OQ), m_spd);
		valid = _mm256_and_pd(valid, _mm256_cmp_pd(t, v_008, _CMP_GE_OQ));
		valid = _mm256_and_pd(valid, _mm256_cmp_pd(t, v_6, _CMP_LE_OQ));
		if (_mm256_movemask_pd(valid) == 0) continue;
		const __m128 tf = _mm256_cvtpd_ps(_mm256_and_pd(t, valid));
		__m128 mx = _mm_sub_ps(_mm_add_ps(px, _mm_mul_ps(pvx, tf)), _mm_add_ps(rx, _mm_mul_ps(rvx, tf)));
		__m128 my = _mm_sub_ps(_mm_add_ps(py, _mm_mul_ps(pvy, tf)), _mm_add_ps(ry, _mm_mul_ps(rvy, tf)));
		__m128 mz = _mm_sub_ps(_mm_add_ps(pz, _mm_mul_ps(pvz, tf)), _mm_add_ps(rz, _mm_mul_ps(rvz, tf)));
		const __m128 ddx = _mm_loadu_ps(pkt.dx.data() + j), ddy = _mm_loadu_ps(pkt.dy.data() + j), ddz = _mm_loadu_ps(pkt.dz.data() + j);
		const __m128 mdot = _mm_add_ps(_mm_add_ps(_mm_mul_ps(mx, ddx), _mm_mul_ps(my, ddy)), _mm_mul_ps(mz, ddz));
		mx = _mm_sub_ps(mx, _mm_mul_ps(ddx, mdot));
		my = _mm_sub_ps(my, _mm_mul_ps(ddy, mdot));
		mz = _mm_sub_ps(mz, _mm_mul_ps(ddz, mdot));
		const __m256d perp2 = _mm256_cvtps_pd(_mm_add_ps(_mm_add_ps(_mm_mul_ps(mx, mx), _mm_mul_ps(my, my)), _mm_mul_ps(mz, mz)));
		const __m256d reach = _mm256_add_pd(v_bound, _mm256_mul_pd(v_ha, _mm256_mul_pd(t, t)));
		const __m256d ok = _mm256_and_pd(valid, _mm256_cmp_pd(perp2, _mm256_mul_pd(reach, reach), _CMP_LE_OQ));
		uint32_t m = uint32_t(_mm256_movemask_pd(ok));
		while (m) {
			const int lane = __builtin_ctz(m);
			m &= m - 1;
			out.push_back(j + lane);
		}
	}
	for (; j < n; ++j) out.push_back(j);
}

__attribute__((target("avx512f")))
static void pilot_rail_filter_avx512(const PilotRailPacket &pkt, Vec pos, Vec vel,
		double react_t, double bound, double max_a_avail, std::vector<int32_t> &out) {
	out.clear();
	const int n = int(pkt.id.size());
	const __m256 px = _mm256_set1_ps(pos.x), py = _mm256_set1_ps(pos.y), pz = _mm256_set1_ps(pos.z);
	const __m256 pvx = _mm256_set1_ps(vel.x), pvy = _mm256_set1_ps(vel.y), pvz = _mm256_set1_ps(vel.z);
	const __m512d v_react = _mm512_set1_pd(react_t);
	const __m512d v_100 = _mm512_set1_pd(100.0);
	const __m512d v_1 = _mm512_set1_pd(1.0);
	const __m512d v_008 = _mm512_set1_pd(0.08);
	const __m512d v_6 = _mm512_set1_pd(6.0);
	const __m512d v_bound = _mm512_set1_pd(bound);
	const __m512d v_ha = _mm512_set1_pd(max_a_avail * 0.5);
	const __m512d v_zero = _mm512_setzero_pd();
	int j = 0;
	for (; j + 8 <= n; j += 8) {
		const __m256 rx = _mm256_loadu_ps(pkt.x.data() + j), ry = _mm256_loadu_ps(pkt.y.data() + j), rz = _mm256_loadu_ps(pkt.z.data() + j);
		const __m256 rvx = _mm256_loadu_ps(pkt.vx.data() + j), rvy = _mm256_loadu_ps(pkt.vy.data() + j), rvz = _mm256_loadu_ps(pkt.vz.data() + j);
		const __m256 u = _mm256_sub_ps(pvx, rvx), v = _mm256_sub_ps(pvy, rvy), w = _mm256_sub_ps(pvz, rvz);
		const __m512d spd = _mm512_cvtps_pd(_mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(u, u), _mm256_mul_ps(v, v)), _mm256_mul_ps(w, w)));
		const __m256 d0x = _mm256_sub_ps(px, rx), d0y = _mm256_sub_ps(py, ry), d0z = _mm256_sub_ps(pz, rz);
		const __m512d dot0 = _mm512_cvtps_pd(_mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(d0x, u), _mm256_mul_ps(d0y, v)), _mm256_mul_ps(d0z, w)));
		const __mmask8 m_spd = _mm512_cmp_pd_mask(spd, v_100, _CMP_GE_OQ);
		const __m512d denom = _mm512_mask_mov_pd(v_1, m_spd, spd);
		const __m512d t = _mm512_div_pd(_mm512_sub_pd(v_zero, dot0), denom);
		const __m512d age_d = _mm512_cvtps_pd(_mm256_loadu_ps(pkt.age.data() + j));
		__mmask8 valid = _mm512_cmp_pd_mask(age_d, v_react, _CMP_GE_OQ) & m_spd
			& _mm512_cmp_pd_mask(t, v_008, _CMP_GE_OQ) & _mm512_cmp_pd_mask(t, v_6, _CMP_LE_OQ);
		if (!valid) continue;
		const __m256 tf = _mm512_cvtpd_ps(_mm512_maskz_mov_pd(valid, t));
		__m256 mx = _mm256_sub_ps(_mm256_add_ps(px, _mm256_mul_ps(pvx, tf)), _mm256_add_ps(rx, _mm256_mul_ps(rvx, tf)));
		__m256 my = _mm256_sub_ps(_mm256_add_ps(py, _mm256_mul_ps(pvy, tf)), _mm256_add_ps(ry, _mm256_mul_ps(rvy, tf)));
		__m256 mz = _mm256_sub_ps(_mm256_add_ps(pz, _mm256_mul_ps(pvz, tf)), _mm256_add_ps(rz, _mm256_mul_ps(rvz, tf)));
		const __m256 ddx = _mm256_loadu_ps(pkt.dx.data() + j), ddy = _mm256_loadu_ps(pkt.dy.data() + j), ddz = _mm256_loadu_ps(pkt.dz.data() + j);
		const __m256 mdot = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(mx, ddx), _mm256_mul_ps(my, ddy)), _mm256_mul_ps(mz, ddz));
		mx = _mm256_sub_ps(mx, _mm256_mul_ps(ddx, mdot));
		my = _mm256_sub_ps(my, _mm256_mul_ps(ddy, mdot));
		mz = _mm256_sub_ps(mz, _mm256_mul_ps(ddz, mdot));
		const __m512d perp2 = _mm512_cvtps_pd(_mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(mx, mx), _mm256_mul_ps(my, my)), _mm256_mul_ps(mz, mz)));
		const __m512d reach = _mm512_add_pd(v_bound, _mm512_mul_pd(v_ha, _mm512_mul_pd(t, t)));
		uint32_t m = uint32_t(valid & _mm512_cmp_pd_mask(perp2, _mm512_mul_pd(reach, reach), _CMP_LE_OQ));
		while (m) {
			const int lane = __builtin_ctz(m);
			m &= m - 1;
			out.push_back(j + lane);
		}
	}
	for (; j < n; ++j) out.push_back(j);
}

__attribute__((target("avx2")))
static void cmd_assign_targets_avx2(const View<Vec> &free_pos, const float *tx, const float *ty, const float *tz,
		double *score, int32_t *cnt, int len, int cap, int32_t *out) {
	const int F = free_pos.n;
	const __m256d v_neg1 = _mm256_set1_pd(-1.0);
	const __m256d v_zero = _mm256_setzero_pd();
	const __m256d v_1 = _mm256_set1_pd(1.0);
	const __m256d v_k = _mm256_set1_pd(0.00004);
	const __m256d v_seq = _mm256_set_pd(3.0, 2.0, 1.0, 0.0);
	for (int fi = 0; fi < F; ++fi) {
		const Vec sp = free_pos[fi];
		const __m128 sx = _mm_set1_ps(sp.x), sy = _mm_set1_ps(sp.y), sz = _mm_set1_ps(sp.z);
		__m256d best = v_neg1, bidx = v_neg1;
		for (int j = 0; j < len; j += 4) {
			const __m128 dx = _mm_sub_ps(_mm_load_ps(tx + j), sx);
			const __m128 dy = _mm_sub_ps(_mm_load_ps(ty + j), sy);
			const __m128 dz = _mm_sub_ps(_mm_load_ps(tz + j), sz);
			const __m128 dist = _mm_sqrt_ps(_mm_add_ps(_mm_add_ps(_mm_mul_ps(dx, dx), _mm_mul_ps(dy, dy)), _mm_mul_ps(dz, dz)));
			const __m256d s = _mm256_load_pd(score + j);
			const __m256d val = _mm256_div_pd(s, _mm256_add_pd(v_1, _mm256_mul_pd(_mm256_cvtps_pd(dist), v_k)));
			const __m256d acc = _mm256_and_pd(_mm256_cmp_pd(s, v_zero, _CMP_GE_OQ), _mm256_cmp_pd(val, best, _CMP_GT_OQ));
			best = _mm256_blendv_pd(best, val, acc);
			bidx = _mm256_blendv_pd(bidx, _mm256_add_pd(v_seq, _mm256_set1_pd(double(j))), acc);
		}
		alignas(32) double bv[4], bi[4];
		_mm256_store_pd(bv, best);
		_mm256_store_pd(bi, bidx);
		int pick = -1;
		double pv = -1.0;
		for (int k = 0; k < 4; ++k) {
			const int idx = int(bi[k]);
			if (bv[k] > pv || (bv[k] == pv && idx >= 0 && (pick < 0 || idx < pick))) {
				pv = bv[k];
				pick = idx;
			}
		}
		out[fi] = pick;
		if (pick >= 0 && ++cnt[pick] >= cap) score[pick] = -1.0;
	}
}

__attribute__((target("avx512f")))
static void cmd_assign_targets_avx512(const View<Vec> &free_pos, const float *tx, const float *ty, const float *tz,
		double *score, int32_t *cnt, int len, int cap, int32_t *out) {
	const int F = free_pos.n;
	const __m512d v_neg1 = _mm512_set1_pd(-1.0);
	const __m512d v_zero = _mm512_setzero_pd();
	const __m512d v_1 = _mm512_set1_pd(1.0);
	const __m512d v_k = _mm512_set1_pd(0.00004);
	const __m512d v_seq = _mm512_set_pd(7.0, 6.0, 5.0, 4.0, 3.0, 2.0, 1.0, 0.0);
	for (int fi = 0; fi < F; ++fi) {
		const Vec sp = free_pos[fi];
		const __m256 sx = _mm256_set1_ps(sp.x), sy = _mm256_set1_ps(sp.y), sz = _mm256_set1_ps(sp.z);
		__m512d best = v_neg1, bidx = v_neg1;
		for (int j = 0; j < len; j += 8) {
			const __m256 dx = _mm256_sub_ps(_mm256_load_ps(tx + j), sx);
			const __m256 dy = _mm256_sub_ps(_mm256_load_ps(ty + j), sy);
			const __m256 dz = _mm256_sub_ps(_mm256_load_ps(tz + j), sz);
			const __m256 dist = _mm256_sqrt_ps(_mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(dx, dx), _mm256_mul_ps(dy, dy)), _mm256_mul_ps(dz, dz)));
			const __m512d s = _mm512_load_pd(score + j);
			const __m512d val = _mm512_div_pd(s, _mm512_add_pd(v_1, _mm512_mul_pd(_mm512_cvtps_pd(dist), v_k)));
			const __mmask8 acc = _mm512_cmp_pd_mask(s, v_zero, _CMP_GE_OQ) & _mm512_cmp_pd_mask(val, best, _CMP_GT_OQ);
			best = _mm512_mask_mov_pd(best, acc, val);
			bidx = _mm512_mask_mov_pd(bidx, acc, _mm512_add_pd(v_seq, _mm512_set1_pd(double(j))));
		}
		alignas(64) double bv[8], bi[8];
		_mm512_store_pd(bv, best);
		_mm512_store_pd(bi, bidx);
		int pick = -1;
		double pv = -1.0;
		for (int k = 0; k < 8; ++k) {
			const int idx = int(bi[k]);
			if (bv[k] > pv || (bv[k] == pv && idx >= 0 && (pick < 0 || idx < pick))) {
				pv = bv[k];
				pick = idx;
			}
		}
		out[fi] = pick;
		if (pick >= 0 && ++cnt[pick] >= cap) score[pick] = -1.0;
	}
}

__attribute__((target("avx2")))
static void cmd_threat_axes_enemy_avx2(Vec *acc4, const Vec *pp4, const View<Vec> &en_pos, const View<float> &en_w) {
	__m128 vx = _mm_set_ps(acc4[3].x, acc4[2].x, acc4[1].x, acc4[0].x);
	__m128 vy = _mm_set_ps(acc4[3].y, acc4[2].y, acc4[1].y, acc4[0].y);
	__m128 vz = _mm_set_ps(acc4[3].z, acc4[2].z, acc4[1].z, acc4[0].z);
	const __m128 px = _mm_set_ps(pp4[3].x, pp4[2].x, pp4[1].x, pp4[0].x);
	const __m128 py = _mm_set_ps(pp4[3].y, pp4[2].y, pp4[1].y, pp4[0].y);
	const __m128 pz = _mm_set_ps(pp4[3].z, pp4[2].z, pp4[1].z, pp4[0].z);
	const __m128 v_100 = _mm_set1_ps(100.0f);
	const __m128 v_1f = _mm_set1_ps(1.0f);
	const __m256d v_1d = _mm256_set1_pd(1.0);
	const __m256d v_k = _mm256_set1_pd(0.0000625);
	const int E = en_pos.n;
	for (int ei = 0; ei < E; ++ei) {
		const Vec ep = en_pos[ei];
		const __m128 rx = _mm_sub_ps(_mm_set1_ps(ep.x), px);
		const __m128 ry = _mm_sub_ps(_mm_set1_ps(ep.y), py);
		const __m128 rz = _mm_sub_ps(_mm_set1_ps(ep.z), pz);
		const __m128 d2 = _mm_add_ps(_mm_add_ps(_mm_mul_ps(rx, rx), _mm_mul_ps(ry, ry)), _mm_mul_ps(rz, rz));
		const __m128 valid = _mm_cmpge_ps(d2, v_100);
		if (_mm_movemask_ps(valid) == 0) continue;
		const __m256d root = _mm256_sqrt_pd(_mm256_cvtps_pd(_mm_blendv_ps(v_1f, d2, valid)));
		const __m128 df = _mm256_cvtpd_ps(root);
		const __m128 w = _mm256_cvtpd_ps(_mm256_div_pd(_mm256_set1_pd(double(en_w[ei])), _mm256_add_pd(v_1d, _mm256_mul_pd(root, v_k))));
		vx = _mm_blendv_ps(vx, _mm_add_ps(vx, _mm_mul_ps(_mm_div_ps(rx, df), w)), valid);
		vy = _mm_blendv_ps(vy, _mm_add_ps(vy, _mm_mul_ps(_mm_div_ps(ry, df), w)), valid);
		vz = _mm_blendv_ps(vz, _mm_add_ps(vz, _mm_mul_ps(_mm_div_ps(rz, df), w)), valid);
	}
	alignas(16) float ox[4], oy[4], oz[4];
	_mm_store_ps(ox, vx); _mm_store_ps(oy, vy); _mm_store_ps(oz, vz);
	for (int j = 0; j < 4; ++j) acc4[j] = {ox[j], oy[j], oz[j]};
}

__attribute__((target("avx512f")))
static void cmd_threat_axes_enemy_avx512(Vec *acc8, const Vec *pp8, const View<Vec> &en_pos, const View<float> &en_w) {
	__m256 vx = _mm256_set_ps(acc8[7].x, acc8[6].x, acc8[5].x, acc8[4].x, acc8[3].x, acc8[2].x, acc8[1].x, acc8[0].x);
	__m256 vy = _mm256_set_ps(acc8[7].y, acc8[6].y, acc8[5].y, acc8[4].y, acc8[3].y, acc8[2].y, acc8[1].y, acc8[0].y);
	__m256 vz = _mm256_set_ps(acc8[7].z, acc8[6].z, acc8[5].z, acc8[4].z, acc8[3].z, acc8[2].z, acc8[1].z, acc8[0].z);
	const __m256 px = _mm256_set_ps(pp8[7].x, pp8[6].x, pp8[5].x, pp8[4].x, pp8[3].x, pp8[2].x, pp8[1].x, pp8[0].x);
	const __m256 py = _mm256_set_ps(pp8[7].y, pp8[6].y, pp8[5].y, pp8[4].y, pp8[3].y, pp8[2].y, pp8[1].y, pp8[0].y);
	const __m256 pz = _mm256_set_ps(pp8[7].z, pp8[6].z, pp8[5].z, pp8[4].z, pp8[3].z, pp8[2].z, pp8[1].z, pp8[0].z);
	const __m256 v_100 = _mm256_set1_ps(100.0f);
	const __m256 v_1f = _mm256_set1_ps(1.0f);
	const __m512d v_1d = _mm512_set1_pd(1.0);
	const __m512d v_k = _mm512_set1_pd(0.0000625);
	const int E = en_pos.n;
	for (int ei = 0; ei < E; ++ei) {
		const Vec ep = en_pos[ei];
		const __m256 rx = _mm256_sub_ps(_mm256_set1_ps(ep.x), px);
		const __m256 ry = _mm256_sub_ps(_mm256_set1_ps(ep.y), py);
		const __m256 rz = _mm256_sub_ps(_mm256_set1_ps(ep.z), pz);
		const __m256 d2 = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(rx, rx), _mm256_mul_ps(ry, ry)), _mm256_mul_ps(rz, rz));
		const __m256 valid = _mm256_cmp_ps(d2, v_100, _CMP_GE_OQ);
		if (_mm256_movemask_ps(valid) == 0) continue;
		const __m512d root = _mm512_sqrt_pd(_mm512_cvtps_pd(_mm256_blendv_ps(v_1f, d2, valid)));
		const __m256 df = _mm512_cvtpd_ps(root);
		const __m256 w = _mm512_cvtpd_ps(_mm512_div_pd(_mm512_set1_pd(double(en_w[ei])), _mm512_add_pd(v_1d, _mm512_mul_pd(root, v_k))));
		vx = _mm256_blendv_ps(vx, _mm256_add_ps(vx, _mm256_mul_ps(_mm256_div_ps(rx, df), w)), valid);
		vy = _mm256_blendv_ps(vy, _mm256_add_ps(vy, _mm256_mul_ps(_mm256_div_ps(ry, df), w)), valid);
		vz = _mm256_blendv_ps(vz, _mm256_add_ps(vz, _mm256_mul_ps(_mm256_div_ps(rz, df), w)), valid);
	}
	alignas(32) float ox[8], oy[8], oz[8];
	_mm256_store_ps(ox, vx); _mm256_store_ps(oy, vy); _mm256_store_ps(oz, vz);
	for (int j = 0; j < 8; ++j) acc8[j] = {ox[j], oy[j], oz[j]};
}

__attribute__((target("avx2")))
static int nearest_screen16_avx2(const std::vector<ScreenBlock16> &blks, Vec pos) {
	const __m256 px = _mm256_set1_ps(pos.x), py = _mm256_set1_ps(pos.y), pz = _mm256_set1_ps(pos.z);
	const __m256 v_inf = _mm256_set1_ps(std::numeric_limits<float>::infinity());
	__m256 best_d = v_inf;
	__m256i best_i = _mm256_set1_epi32(-1);
	const __m256i lane_seq = _mm256_setr_epi32(0, 1, 2, 3, 4, 5, 6, 7);
	const size_t nb = blks.size();
	for (size_t bi = 0; bi < nb; ++bi) {
		const ScreenBlock16 &b = blks[bi];
		const int base = int(bi) << 4;
		for (int sub = 0; sub < 16; sub += 8) {
			const uint32_t vm = (b.valid_mask >> sub) & 0xFFu;
			if (!vm) break;
			const __m256 dx = _mm256_sub_ps(px, _mm256_load_ps(b.x + sub));
			const __m256 dy = _mm256_sub_ps(py, _mm256_load_ps(b.y + sub));
			const __m256 dz = _mm256_sub_ps(pz, _mm256_load_ps(b.z + sub));
			__m256 d2 = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(dx, dx), _mm256_mul_ps(dy, dy)), _mm256_mul_ps(dz, dz));
			if (vm != 0xFFu) {
				alignas(32) float dv[8];
				_mm256_store_ps(dv, d2);
				for (int l = 0; l < 8; ++l) if (!(vm & (1u << l))) dv[l] = std::numeric_limits<float>::infinity();
				d2 = _mm256_load_ps(dv);
			}
			const __m256 cmp = _mm256_cmp_ps(d2, best_d, _CMP_LT_OQ);
			best_d = _mm256_blendv_ps(best_d, d2, cmp);
			const __m256i cur_i = _mm256_add_epi32(lane_seq, _mm256_set1_epi32(base + sub));
			best_i = _mm256_blendv_epi8(best_i, cur_i, _mm256_castps_si256(cmp));
		}
	}
	alignas(32) float bd[8];
	alignas(32) int32_t bi_arr[8];
	_mm256_store_ps(bd, best_d);
	_mm256_store_si256(reinterpret_cast<__m256i *>(bi_arr), best_i);
	int out_i = -1;
	double out_d = std::numeric_limits<double>::infinity();
	for (int l = 0; l < 8; ++l) {
		if (bi_arr[l] < 0) continue;
		const double dd = double(bd[l]);
		if (dd < out_d || (dd == out_d && bi_arr[l] < out_i)) {
			out_d = dd;
			out_i = bi_arr[l];
		}
	}
	return out_i;
}

__attribute__((target("avx512f")))
static int nearest_screen16_avx512(const std::vector<ScreenBlock16> &blks, Vec pos) {
	const __m512 px = _mm512_set1_ps(pos.x), py = _mm512_set1_ps(pos.y), pz = _mm512_set1_ps(pos.z);
	__m512 best_d = _mm512_set1_ps(std::numeric_limits<float>::infinity());
	__m512i best_i = _mm512_set1_epi32(-1);
	const __m512i lane_seq = _mm512_setr_epi32(0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15);
	const size_t nb = blks.size();
	for (size_t bi = 0; bi < nb; ++bi) {
		const ScreenBlock16 &b = blks[bi];
		const __m512 dx = _mm512_sub_ps(px, _mm512_load_ps(b.x));
		const __m512 dy = _mm512_sub_ps(py, _mm512_load_ps(b.y));
		const __m512 dz = _mm512_sub_ps(pz, _mm512_load_ps(b.z));
		const __m512 d2 = _mm512_add_ps(_mm512_add_ps(_mm512_mul_ps(dx, dx), _mm512_mul_ps(dy, dy)), _mm512_mul_ps(dz, dz));
		const __mmask16 m = _mm512_mask_cmp_ps_mask(__mmask16(b.valid_mask), d2, best_d, _CMP_LT_OQ);
		if (m) {
			best_d = _mm512_mask_mov_ps(best_d, m, d2);
			best_i = _mm512_mask_mov_epi32(best_i, m, _mm512_add_epi32(lane_seq, _mm512_set1_epi32(int(bi) << 4)));
		}
	}
	alignas(64) float bd[16];
	alignas(64) int32_t bi_arr[16];
	_mm512_store_ps(bd, best_d);
	_mm512_store_si512(bi_arr, best_i);
	int out_i = -1;
	double out_d = std::numeric_limits<double>::infinity();
	for (int l = 0; l < 16; ++l) {
		if (bi_arr[l] < 0) continue;
		const double dd = double(bd[l]);
		if (dd < out_d || (dd == out_d && bi_arr[l] < out_i)) {
			out_d = dd;
			out_i = bi_arr[l];
		}
	}
	return out_i;
}

__attribute__((target("avx2")))
static void force_ratio_screen16_avx2(const std::vector<ScreenBlock16> &fblks, const std::vector<ScreenBlock16> &eblks,
		Vec p, float r2, float near_r2, int &lf, int &le, bool &enear) {
	const __m256 px = _mm256_set1_ps(p.x), py = _mm256_set1_ps(p.y), pz = _mm256_set1_ps(p.z);
	const __m256 vr2 = _mm256_set1_ps(r2), vnr2 = _mm256_set1_ps(near_r2);
	int cf = 0, ce = 0;
	uint32_t near_m = 0;
	for (const ScreenBlock16 &b : fblks) {
		for (int sub = 0; sub < 16; sub += 8) {
			const uint32_t vm = (b.valid_mask >> sub) & 0xFFu;
			if (!vm) break;
			const __m256 dx = _mm256_sub_ps(_mm256_load_ps(b.x + sub), px);
			const __m256 dy = _mm256_sub_ps(_mm256_load_ps(b.y + sub), py);
			const __m256 dz = _mm256_sub_ps(_mm256_load_ps(b.z + sub), pz);
			const __m256 d2 = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(dx, dx), _mm256_mul_ps(dy, dy)), _mm256_mul_ps(dz, dz));
			cf += __builtin_popcount(uint32_t(_mm256_movemask_ps(_mm256_cmp_ps(d2, vr2, _CMP_LT_OQ))) & vm);
		}
	}
	for (const ScreenBlock16 &b : eblks) {
		for (int sub = 0; sub < 16; sub += 8) {
			const uint32_t vm = (b.valid_mask >> sub) & 0xFFu;
			if (!vm) break;
			const __m256 dx = _mm256_sub_ps(_mm256_load_ps(b.x + sub), px);
			const __m256 dy = _mm256_sub_ps(_mm256_load_ps(b.y + sub), py);
			const __m256 dz = _mm256_sub_ps(_mm256_load_ps(b.z + sub), pz);
			const __m256 d2 = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(dx, dx), _mm256_mul_ps(dy, dy)), _mm256_mul_ps(dz, dz));
			ce += __builtin_popcount(uint32_t(_mm256_movemask_ps(_mm256_cmp_ps(d2, vr2, _CMP_LT_OQ))) & vm);
			near_m |= uint32_t(_mm256_movemask_ps(_mm256_cmp_ps(d2, vnr2, _CMP_LT_OQ))) & vm;
		}
	}
	lf = cf; le = ce; enear = (near_m != 0);
}

__attribute__((target("avx512f")))
static void force_ratio_screen16_avx512(const std::vector<ScreenBlock16> &fblks, const std::vector<ScreenBlock16> &eblks,
		Vec p, float r2, float near_r2, int &lf, int &le, bool &enear) {
	const __m512 px = _mm512_set1_ps(p.x), py = _mm512_set1_ps(p.y), pz = _mm512_set1_ps(p.z);
	const __m512 vr2 = _mm512_set1_ps(r2), vnr2 = _mm512_set1_ps(near_r2);
	int cf = 0, ce = 0;
	uint32_t near_m = 0;
	for (const ScreenBlock16 &b : fblks) {
		const __m512 dx = _mm512_sub_ps(_mm512_load_ps(b.x), px);
		const __m512 dy = _mm512_sub_ps(_mm512_load_ps(b.y), py);
		const __m512 dz = _mm512_sub_ps(_mm512_load_ps(b.z), pz);
		const __m512 d2 = _mm512_add_ps(_mm512_add_ps(_mm512_mul_ps(dx, dx), _mm512_mul_ps(dy, dy)), _mm512_mul_ps(dz, dz));
		cf += __builtin_popcount(uint32_t(_mm512_mask_cmp_ps_mask(__mmask16(b.valid_mask), d2, vr2, _CMP_LT_OQ)));
	}
	for (const ScreenBlock16 &b : eblks) {
		const __m512 dx = _mm512_sub_ps(_mm512_load_ps(b.x), px);
		const __m512 dy = _mm512_sub_ps(_mm512_load_ps(b.y), py);
		const __m512 dz = _mm512_sub_ps(_mm512_load_ps(b.z), pz);
		const __m512 d2 = _mm512_add_ps(_mm512_add_ps(_mm512_mul_ps(dx, dx), _mm512_mul_ps(dy, dy)), _mm512_mul_ps(dz, dz));
		const __mmask16 vm = __mmask16(b.valid_mask);
		ce += __builtin_popcount(uint32_t(_mm512_mask_cmp_ps_mask(vm, d2, vr2, _CMP_LT_OQ)));
		near_m |= uint32_t(_mm512_mask_cmp_ps_mask(vm, d2, vnr2, _CMP_LT_OQ));
	}
	lf = cf; le = ce; enear = (near_m != 0);
}
#endif

static inline Vec vcross(Vec a, Vec b) {
	return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}

static inline double vlen(Vec a) {
	return std::sqrt(a.squared());
}

static inline Vec vnorm(Vec a) {
	double l2 = a.squared();
	if (l2 <= 0.0) return {0.0f, 0.0f, 0.0f};
	float inv = float(1.0 / std::sqrt(l2));
	return {a.x * inv, a.y * inv, a.z * inv};
}

static inline Vec vlimit(Vec a, double max_len) {
	double l2 = a.squared();
	if (l2 > max_len * max_len && l2 > 0.0) {
		float s = float(max_len / std::sqrt(l2));
		return {a.x * s, a.y * s, a.z * s};
	}
	return a;
}

// Basis stored by columns bx, by, bz (matching Godot Basis).
struct Mat3 {
	Vec x, y, z;
	// M * v = x * v.x + y * v.y + z * v.z
	Vec mul(Vec v) const {
		return {
			x.x * v.x + y.x * v.y + z.x * v.z,
			x.y * v.x + y.y * v.y + z.y * v.z,
			x.z * v.x + y.z * v.y + z.z * v.z
		};
	}
	// M^T * v = (x.dot(v), y.dot(v), z.dot(v))
	Vec mul_t(Vec v) const {
		return {x.dot(v), y.dot(v), z.dot(v)};
	}
	Mat3 mul_mat(const Mat3 &b) const {
		return {mul(b.x), mul(b.y), mul(b.z)};
	}
	Mat3 orthonormalized() const {
		Vec nx = vnorm(x);
		Vec ny = y - nx * nx.dot(y);
		ny = vnorm(ny);
		Vec nz = z - nx * nx.dot(z) - ny * ny.dot(z);
		nz = vnorm(nz);
		return {nx, ny, nz};
	}
};

static inline Mat3 basis_axis_angle(Vec axis, double angle) {
	// Rodrigues formula matching Godot Basis(axis, angle)
	double c = std::cos(angle);
	double s = std::sin(angle);
	double t = 1.0 - c;
	double ax = axis.x, ay = axis.y, az = axis.z;
	// Columns of rotation matrix R:
	Vec cx{float(t * ax * ax + c),      float(t * ax * ay + s * az), float(t * ax * az - s * ay)};
	Vec cy{float(t * ax * ay - s * az), float(t * ay * ay + c),      float(t * ay * az + s * ax)};
	Vec cz{float(t * ax * az + s * ay), float(t * ay * az - s * ax), float(t * az * az + c)};
	return {cx, cy, cz};
}

static inline double signed_angle_to(Vec from, Vec to, Vec axis) {
	Vec cr = vcross(from, to);
	double ang = std::atan2(vlen(cr), double(from.dot(to)));
	return cr.dot(axis) < 0.0f ? -ang : ang;
}

static inline Vec clamp_to_cone(Vec v, Vec axis, double cos_limit) {
	double c = v.dot(axis);
	if (c >= cos_limit) return v;
	Vec perp = v - axis * float(c);
	if (perp.squared() < 1e-8) {
		Vec ref = std::abs(axis.y) < 0.9f ? Vec{0.0f, 1.0f, 0.0f} : Vec{1.0f, 0.0f, 0.0f};
		perp = vcross(axis, ref);
	}
	double sin_lim = std::sqrt(std::max(0.0, 1.0 - cos_limit * cos_limit));
	return vnorm(vnorm(perp) * float(sin_lim) + axis * float(cos_limit));
}

static inline Vec rotate_toward(Vec v, Vec target, double max_angle) {
	double dot_vt = std::clamp(double(v.dot(target)), -1.0, 1.0);
	Vec cr = vcross(v, target);
	double ang = std::atan2(vlen(cr), dot_vt);
	if (ang <= max_angle || ang < 1e-6) return target;
	double weight = max_angle / ang;
	double sin_a = std::sin(ang);
	if (sin_a < 1e-6) return target;
	double w0 = std::sin((1.0 - weight) * ang) / sin_a;
	double w1 = std::sin(weight * ang) / sin_a;
	return vnorm(v * float(w0) + target * float(w1));
}

static inline Vec lead_dir(Vec shooter_pos, Vec shooter_vel, Vec target_pos, Vec target_vel, Vec target_acc, double speed) {
	Vec rp = target_pos - shooter_pos;
	Vec rv = target_vel - shooter_vel;
	double a = rv.squared() - speed * speed;
	double b = 2.0 * double(rp.dot(rv));
	double c = rp.squared();
	double t = -1.0;
	if (std::abs(a) < 1e-6) {
		if (std::abs(b) > 1e-6) t = -c / b;
	} else {
		double disc = b * b - 4.0 * a * c;
		if (disc < 0.0) return {0.0f, 0.0f, 0.0f};
		double sq = std::sqrt(disc);
		double t1 = (-b - sq) / (2.0 * a);
		double t2 = (-b + sq) / (2.0 * a);
		t = (t1 > 0.0 && t2 > 0.0) ? std::min(t1, t2) : std::max(t1, t2);
	}
	if (t <= 0.0) return {0.0f, 0.0f, 0.0f};
	if (target_acc.x != 0.0f || target_acc.y != 0.0f || target_acc.z != 0.0f) {
		for (int i = 0; i < 3; ++i) {
			Vec aim = rp + rv * float(t) + target_acc * float(0.5 * t * t);
			t = vlen(aim) / speed;
		}
		if (!std::isfinite(t)) return {0.0f, 0.0f, 0.0f};
		Vec aim = rp + rv * float(t) + target_acc * float(0.5 * t * t);
		if (!std::isfinite(aim.x) || !std::isfinite(aim.y) || !std::isfinite(aim.z))
			return {0.0f, 0.0f, 0.0f};
		return vnorm(aim);
	}
	return vnorm(rp + rv * float(t));
}

static inline bool slab_aabb(Vec o, Vec dir, double seg_r, Vec lo, Vec hi, float pad) {
	bool has_x = std::abs(dir.x) >= 1e-9f;
	bool has_y = std::abs(dir.y) >= 1e-9f;
	bool has_z = std::abs(dir.z) >= 1e-9f;
	double t0 = 0.0, t1 = seg_r;
	if (!has_x) {
		if (o.x < lo.x - pad || o.x > hi.x + pad) return false;
	} else {
		double inv = 1.0 / double(dir.x);
		double a = (double(lo.x - pad) - double(o.x)) * inv;
		double b = (double(hi.x + pad) - double(o.x)) * inv;
		if (a > b) std::swap(a, b);
		if (a > t0) t0 = a;
		if (b < t1) t1 = b;
		if (t0 > t1) return false;
	}
	if (!has_y) {
		if (o.y < lo.y - pad || o.y > hi.y + pad) return false;
	} else {
		double inv = 1.0 / double(dir.y);
		double a = (double(lo.y - pad) - double(o.y)) * inv;
		double b = (double(hi.y + pad) - double(o.y)) * inv;
		if (a > b) std::swap(a, b);
		if (a > t0) t0 = a;
		if (b < t1) t1 = b;
		if (t0 > t1) return false;
	}
	if (!has_z) {
		if (o.z < lo.z - pad || o.z > hi.z + pad) return false;
	} else {
		double inv = 1.0 / double(dir.z);
		double a = (double(lo.z - pad) - double(o.z)) * inv;
		double b = (double(hi.z + pad) - double(o.z)) * inv;
		if (a > b) std::swap(a, b);
		if (a > t0) t0 = a;
		if (b < t1) t1 = b;
		if (t0 > t1) return false;
	}
	return true;
}

// Returns true if ray definitely misses drawn_aabb or all padded hull_boxes (guaranteed clear).
// Returns false if ray intersects a hull box (caller must test TriangleMesh).
static inline bool boxes_definitely_clear(Vec from, Vec dir, double reach, double radius,
		Vec dlo, Vec dhi, const View<Vec> &box_lo, const View<Vec> &box_hi, int off, int cnt) {
	double seg_r = std::min(reach, radius * 2.0);
	if (!slab_aabb(from, dir, seg_r, dlo, dhi, 0.0f)) return true;
	for (int b = off; b < off + cnt; ++b) {
		if (slab_aabb(from, dir, seg_r, box_lo[b], box_hi[b], 1.2f)) return false;
	}
	return true;
}

// ---------------------------------------------------------------------------
// 1. mlp_forward(inp, dims, acts, weights, biases) -> PackedFloat32Array
// ---------------------------------------------------------------------------
void mlp_forward(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto inp = a.floats();
		auto dims = a.ints();
		auto acts = a.ints();
		auto w = a.floats();
		auto b = a.floats();
		if (a.remaining || dims.n < 2 || acts.n != dims.n - 1) throw Invalid{};
		int n_layers = dims.n - 1;
		int max_dim = inp.n;
		for (int l = 0; l < dims.n; ++l) {
			if (dims[l] <= 0 || dims[l] > 256) throw Invalid{};
			if (dims[l] > max_dim) max_dim = dims[l];
		}
		if (inp.n < dims[0]) throw Invalid{};
		float buf0[256], buf1[256];
		for (int i = 0; i < dims[0]; ++i) buf0[i] = inp[i];
		float *src = buf0, *dst = buf1;
		int w_off = 0, b_off = 0;
		for (int l = 0; l < n_layers; ++l) {
			int in_n = dims[l], out_n = dims[l + 1], act = acts[l];
			if (w_off + in_n * out_n > w.n || b_off + out_n > b.n) throw Invalid{};
			for (int o = 0; o < out_n; ++o) {
				double acc = b[b_off + o];
				int row = w_off + o * in_n;
				for (int i = 0; i < in_n; ++i) acc += double(w[row + i]) * double(src[i]);
				if (!std::isfinite(acc)) acc = 0.0;
				if (act == 1) { // TANH
					acc = std::clamp(acc, -20.0, 20.0);
					dst[o] = float(std::tanh(acc));
				} else if (act == 2) { // RELU
					dst[o] = acc > 0.0 ? float(acc) : 0.0f;
				} else if (act == 3) { // SIGMOID
					acc = std::clamp(acc, -20.0, 20.0);
					dst[o] = float(1.0 / (1.0 + std::exp(-acc)));
				} else {
					dst[o] = float(acc);
				}
			}
			w_off += in_n * out_n;
			b_off += out_n;
			std::swap(src, dst);
		}
		int out_n = dims[n_layers];
		float *out = alloc_f32(result, out_n);
		std::memcpy(out, src, sizeof(float) * out_n);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

#if FLEET_HAVE_X86_AVX2
__attribute__((target("avx512f,avx2")))
static void mlp_layer_avx512(const float *src, float *dst, const float *w, const float *b,
		int in_n, int out_n, int act, int batch_n, int k0) {
	for (int o = 0; o < out_n; ++o) {
		__m512d acc = _mm512_set1_pd(double(b[o]));
		const float *wrow = w + o * in_n;
		for (int i = 0; i < in_n; ++i) {
			__m512d wv = _mm512_set1_pd(double(wrow[i]));
			alignas(64) double sv[8];
			for (int lane = 0; lane < 8; ++lane) sv[lane] = double(src[(k0 + lane) * in_n + i]);
			__m512d svec = _mm512_load_pd(sv);
			acc = _mm512_add_pd(acc, _mm512_mul_pd(wv, svec));
		}
		alignas(64) double av[8];
		_mm512_store_pd(av, acc);
		for (int lane = 0; lane < 8; ++lane) {
			double v = av[lane];
			if (!std::isfinite(v)) v = 0.0;
			float fv;
			if (act == 1) {
				v = std::clamp(v, -20.0, 20.0);
				fv = float(std::tanh(v));
			} else if (act == 2) {
				fv = v > 0.0 ? float(v) : 0.0f;
			} else if (act == 3) {
				v = std::clamp(v, -20.0, 20.0);
				fv = float(1.0 / (1.0 + std::exp(-v)));
			} else {
				fv = float(v);
			}
			dst[(k0 + lane) * out_n + o] = fv;
		}
	}
	(void)batch_n;
}

__attribute__((target("avx2")))
static void mlp_layer_avx2(const float *src, float *dst, const float *w, const float *b,
		int in_n, int out_n, int act, int batch_n, int k0) {
	for (int o = 0; o < out_n; ++o) {
		__m256d acc = _mm256_set1_pd(double(b[o]));
		const float *wrow = w + o * in_n;
		for (int i = 0; i < in_n; ++i) {
			__m256d wv = _mm256_set1_pd(double(wrow[i]));
			alignas(32) double sv[4];
			for (int lane = 0; lane < 4; ++lane) sv[lane] = double(src[(k0 + lane) * in_n + i]);
			__m256d svec = _mm256_load_pd(sv);
			acc = _mm256_add_pd(acc, _mm256_mul_pd(wv, svec));
		}
		alignas(32) double av[4];
		_mm256_store_pd(av, acc);
		for (int lane = 0; lane < 4; ++lane) {
			double v = av[lane];
			if (!std::isfinite(v)) v = 0.0;
			float fv;
			if (act == 1) {
				v = std::clamp(v, -20.0, 20.0);
				fv = float(std::tanh(v));
			} else if (act == 2) {
				fv = v > 0.0 ? float(v) : 0.0f;
			} else if (act == 3) {
				v = std::clamp(v, -20.0, 20.0);
				fv = float(1.0 / (1.0 + std::exp(-v)));
			} else {
				fv = float(v);
			}
			dst[(k0 + lane) * out_n + o] = fv;
		}
	}
	(void)batch_n;
}
#endif

// Batched cross-ship AVX-512 / AVX2 / scalar MLP forward pass (bit-identical double accumulation).
// mlp_forward_batch(inputs_flat, dims, acts, weights, biases) -> PackedFloat32Array (N * out_dim)
void mlp_forward_batch(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto inp = a.floats();
		auto dims = a.ints();
		auto acts = a.ints();
		auto w = a.floats();
		auto b = a.floats();
		if (a.remaining || dims.n < 2 || acts.n != dims.n - 1) throw Invalid{};
		const int n_layers = dims.n - 1;
		int max_dim = 0;
		for (int l = 0; l < dims.n; ++l) {
			if (dims[l] <= 0 || dims[l] > 256) throw Invalid{};
			if (dims[l] > max_dim) max_dim = dims[l];
		}
		const int in0 = dims[0];
		if (inp.n == 0) return;
		if ((inp.n % in0) != 0) throw Invalid{};
		const int batch_n = inp.n / in0;
		int w_tot = 0, b_tot = 0;
		for (int l = 0; l < n_layers; ++l) {
			w_tot += dims[l] * dims[l + 1];
			b_tot += dims[l + 1];
		}
		if (w_tot > w.n || b_tot > b.n) throw Invalid{};

		static thread_local std::vector<float> tbuf0, tbuf1, tw_buf, tb_buf;
		const size_t need = size_t(batch_n) * size_t(max_dim);
		if (tbuf0.size() < need) { tbuf0.resize(need); tbuf1.resize(need); }
		if (int(tw_buf.size()) < w_tot) tw_buf.resize(size_t(w_tot));
		if (int(tb_buf.size()) < b_tot) tb_buf.resize(size_t(b_tot));
		std::memcpy(tbuf0.data(), inp.bytes, size_t(inp.n) * sizeof(float));
		std::memcpy(tw_buf.data(), w.bytes, size_t(w_tot) * sizeof(float));
		std::memcpy(tb_buf.data(), b.bytes, size_t(b_tot) * sizeof(float));
		float *src = tbuf0.data(), *dst = tbuf1.data();
#if FLEET_HAVE_X86_AVX2
		const int simd = flip_simd_level();
#endif
		int w_off = 0, b_off = 0;
		for (int l = 0; l < n_layers; ++l) {
			const int in_n = dims[l], out_n = dims[l + 1], act = acts[l];
			const float *wl = tw_buf.data() + w_off;
			const float *bl = tb_buf.data() + b_off;
			int k = 0;
#if FLEET_HAVE_X86_AVX2
			if (simd >= 2) {
				for (; k + 8 <= batch_n; k += 8) {
					mlp_layer_avx512(src, dst, wl, bl, in_n, out_n, act, batch_n, k);
				}
			}
			if (simd >= 1) {
				for (; k + 4 <= batch_n; k += 4) {
					mlp_layer_avx2(src, dst, wl, bl, in_n, out_n, act, batch_n, k);
				}
			}
#endif
			for (; k < batch_n; ++k) {
				const float *sk = src + k * in_n;
				float *dk = dst + k * out_n;
				for (int o = 0; o < out_n; ++o) {
					double acc = double(bl[o]);
					const float *wrow = wl + o * in_n;
					for (int i = 0; i < in_n; ++i) acc += double(wrow[i]) * double(sk[i]);
					if (!std::isfinite(acc)) acc = 0.0;
					if (act == 1) {
						acc = std::clamp(acc, -20.0, 20.0);
						dk[o] = float(std::tanh(acc));
					} else if (act == 2) {
						dk[o] = acc > 0.0 ? float(acc) : 0.0f;
					} else if (act == 3) {
						acc = std::clamp(acc, -20.0, 20.0);
						dk[o] = float(1.0 / (1.0 + std::exp(-acc)));
					} else {
						dk[o] = float(acc);
					}
				}
			}
			w_off += in_n * out_n;
			b_off += out_n;
			std::swap(src, dst);
		}
		const int out_n = dims[n_layers];
		float *out = alloc_f32(result, int64_t(batch_n) * int64_t(out_n));
		std::memcpy(out, src, size_t(batch_n) * size_t(out_n) * sizeof(float));
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Persistent per-ship flight control cache shared across batch_pilot_and_evade -> batch_kinematics.
struct ShipCtlState {
	Vec face{0, 0, -1}, up{0, 1, 0}, rcs{0, 0, 0};
	float burn_g = 0.0f;
	float ctl_dt = 0.0f;
	uint32_t ctl_gen = 0;
	bool steer = false;
	bool valid = false;
};

static std::vector<ShipCtlState> g_ship_ctl;
struct PilotCache {
	Vec mpos{0, 0, 0}, mvel{0, 0, 0}, gface{0, 0, 0}, wup{0, 1, 0}, jloc{0, 0, 0};
	int fac = 0, flags = 0;
	float sp[18] = {};
	float avoid_timer = 0.0f;
	uint32_t dirty_gen = 0;
	bool valid = false;
};
static std::vector<PilotCache> g_pilot_cache;
static std::vector<Vec> g_pilot_avoid;
static uint32_t g_pilot_sync_gen = 0;
static uint32_t g_av_hash_tick = 0;
static int g_av_hash_m = -1;
static int g_av_hash_pose_n = -1;
static int g_av_hash_mask = 0;
static std::vector<int64_t> g_av_h_key;
static std::vector<int32_t> g_av_h_head;
static std::vector<int32_t> g_av_h_next;

// Persistent per-ship kinematics pose table written by batch_kinematics_v2
// and read zero-copy by batch_pilot_and_evade, pdc_step_fleet, and batch_wreck_contacts.
struct FleetPose {
	Vec pos{0, 0, 0}, prev_pos{0, 0, 0}, vel{0, 0, 0}, acc{0, 0, 0};
	Vec bx{1, 0, 0}, by{0, 1, 0}, bz{0, 0, 1};
	Vec prev_bx{1, 0, 0}, prev_by{0, 1, 0}, prev_bz{0, 0, 1};
	Vec aim{0, 0, 0};
	Vec ang{0, 0, 0}, pf{0, 0, 0}, aal{0, 0, 0};
	Vec last_ff{0, 0, 0};
	float g_load = 0.0f, drive_g = 0.0f, thr_vis = 0.0f;
	uint32_t last_ctl_gen = 0;
	int32_t ortho = 0;
};

static std::vector<FleetPose> g_fleet_pose;
static bool g_fleet_pose_valid = false;

// ---------------------------------------------------------------------------
// 2. batch_kinematics(...) -> PackedFloat32Array (31 floats per ship)
// ---------------------------------------------------------------------------
void batch_kinematics(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const double dt = a.scalar();
		auto pos = a.vectors(), bx = a.vectors(), by = a.vectors(), bz = a.vectors();
		auto vel = a.vectors(), ang_vel = a.vectors(), prev_face = a.vectors();
		auto ctl_face = a.vectors(), ctl_up = a.vectors(), ctl_rcs = a.vectors();
		auto flags = a.ints();
		auto sc = a.floats(); // 8 per ship: ctl_burn_g, alpha, max_ang_vel, amax, rcs_eff_accel, max_accel, throttle_vis, has_rcs_power
		const int N = pos.n;
		if (a.remaining || bx.n != N || by.n != N || bz.n != N || vel.n != N || ang_vel.n != N ||
				prev_face.n != N || ctl_face.n != N || ctl_up.n != N || ctl_rcs.n != N ||
				flags.n != N || sc.n != N * 8) throw Invalid{};
		if (N == 0) return;
		constexpr int STRIDE = 31;
		float *out = alloc_f32(result, int64_t(N) * STRIDE);
		constexpr double G = 9.81;
		constexpr double PI = 3.14159265358979323846;
		for (int i = 0; i < N; ++i) {
			Vec p = pos[i];
			Mat3 gb{bx[i], by[i], bz[i]};
			Vec v = vel[i];
			Vec w = ang_vel[i];
			Vec pf = prev_face[i];
			Vec last_ff{0.0f, 0.0f, 0.0f};
			uint32_t last_ctl_gen = 0u;
			Vec acc{0.0f, 0.0f, 0.0f};
			Vec aal{0.0f, 0.0f, 0.0f};
			int fl = flags[i];
			bool alive = (fl & 1) != 0;
			bool derelict = (fl & 2) != 0;
			bool steer = (fl & 4) != 0;
			bool use_cached_ctl = (fl & 8) != 0 && i < int(g_ship_ctl.size()) && g_ship_ctl[i].valid;
			int ortho = (fl >> 4) & 15;
			double g_load = 0.0, drive_g = 0.0;
			double thr_vis = sc[i * 8 + 6];
			if (!alive) {
				p = p + v * float(dt);
				double w_sq = w.squared();
				if (w_sq > 1e-10) {
					double w_len = std::sqrt(w_sq);
					gb = basis_axis_angle(w * float(1.0 / w_len), w_len * dt).mul_mat(gb);
				}
			} else {
				double ctl_burn_g = derelict ? 0.0 : (use_cached_ctl ? double(g_ship_ctl[i].burn_g) : double(sc[i * 8 + 0]));
				double alpha = derelict ? 0.0 : double(sc[i * 8 + 1]);
				double max_w = double(sc[i * 8 + 2]);
				double amax = double(sc[i * 8 + 3]);
				double rcs_a = double(sc[i * 8 + 4]);
				double max_acc = double(sc[i * 8 + 5]);
				bool has_rcs = sc[i * 8 + 7] > 0.5f;
				Vec rcs_cmd = derelict ? Vec{0.0f, 0.0f, 0.0f} : (use_cached_ctl ? g_ship_ctl[i].rcs : ctl_rcs[i]);
				if (use_cached_ctl) steer = g_ship_ctl[i].steer;
				if (derelict) steer = false;

				Vec desired_w = w;
				if (steer && alpha > 0.0) {
					desired_w = {0.0f, 0.0f, 0.0f};
					Vec fwd{-gb.z.x, -gb.z.y, -gb.z.z};
					Vec cf = use_cached_ctl ? g_ship_ctl[i].face : ctl_face[i];
					double cf_sq = cf.squared();
					Vec tgt = std::abs(cf_sq - 1.0) < 1e-4 ? cf :
							(cf_sq > 1e-12 ? cf * float(1.0 / std::sqrt(cf_sq)) : Vec{0.0f, 0.0f, -1.0f});
					Vec axis = vcross(fwd, tgt);
					double s = vlen(axis);
					double c = fwd.dot(tgt);
					Vec err_v{0.0f, 0.0f, 0.0f};
					if (s < 1e-6) {
						if (c < 0.0) err_v = gb.y * float(PI);
					} else {
						err_v = axis * float(std::atan2(s, c) / s);
					}
					Vec cu = use_cached_ctl ? g_ship_ctl[i].up : ctl_up[i];
					Vec up_des = cu - tgt * cu.dot(tgt);
					double up_sq = up_des.squared();
					if (up_sq > 1e-6) {
						double roll = signed_angle_to(gb.y, up_des * float(1.0 / std::sqrt(up_sq)), fwd);
						err_v = err_v + fwd * float(roll * (s < 0.5 ? 1.0 : 0.3));
					}
					double e_sq = err_v.squared();
					if (e_sq > 1e-10) {
						double e = std::sqrt(e_sq);
						double spd = std::min(max_w, std::min(std::sqrt(2.0 * alpha * e * 0.85), e * 5.0));
						desired_w = err_v * float(spd / e);
					}
					if (use_cached_ctl) {
						const auto &ctl = g_ship_ctl[i];
						if (ctl.ctl_gen != last_ctl_gen) {
							last_ctl_gen = ctl.ctl_gen;
							const double ff_dt = (ctl.ctl_dt > 1e-4f) ? std::max(double(ctl.ctl_dt), dt) : dt;
							if ((pf.x != 0.0f || pf.y != 0.0f || pf.z != 0.0f) && ff_dt > 0.0) {
								Vec ff = vcross(pf, tgt) * float(1.0 / ff_dt);
								last_ff = (ff.squared() < max_w * max_w) ? ff : Vec{0.0f, 0.0f, 0.0f};
							} else {
								last_ff = {0.0f, 0.0f, 0.0f};
							}
							pf = tgt;
						}
						desired_w = desired_w + last_ff;
					} else {
						if ((pf.x != 0.0f || pf.y != 0.0f || pf.z != 0.0f) && dt > 0.0) {
							Vec ff = vcross(pf, tgt) * float(1.0 / dt);
							if (ff.squared() < max_w * max_w) desired_w = desired_w + ff;
						}
						pf = tgt;
						last_ff = {0.0f, 0.0f, 0.0f};
					}
				} else {
					pf = {0.0f, 0.0f, 0.0f};
					last_ff = {0.0f, 0.0f, 0.0f};
				}
				Vec dw = desired_w - w;
				double max_dw = alpha * dt;
				double dw_sq = dw.squared();
				if (dw_sq > max_dw * max_dw) dw = dw * float(max_dw / std::sqrt(dw_sq));
				w = w + dw;
				if (dw_sq > 1e-14) {
					aal = gb.mul_t(dw * float(1.0 / std::max(dt, 1e-4)));
				}
				double w_sq = w.squared();
				if (w_sq > 1e-12) {
					double w_len = std::sqrt(w_sq);
					gb = basis_axis_angle(w * float(1.0 / w_len), w_len * dt).mul_mat(gb);
					ortho = (ortho + 1) & 15;
					if (ortho == 0) gb = gb.orthonormalized();
				}

				double burn = 0.0;
				if (ctl_burn_g > 0.0 && amax > 0.0) {
					burn = std::min(ctl_burn_g * G, amax);
					if (burn > 0.0) acc = Vec{-gb.z.x, -gb.z.y, -gb.z.z} * float(burn);
				}
				if ((rcs_cmd.x != 0.0f || rcs_cmd.y != 0.0f || rcs_cmd.z != 0.0f) && has_rcs) {
					acc = acc + gb.mul(vlimit(rcs_cmd, 1.0)) * float(rcs_a);
				}
				v = v + acc * float(dt);
				p = p + v * float(dt);
				g_load = (acc.x != 0.0f || acc.y != 0.0f || acc.z != 0.0f) ? (vlen(acc) / G) : 0.0;
				drive_g = burn / G;
				double target_thr = burn / std::max(max_acc, 0.01);
				if (std::abs(target_thr - thr_vis) < 0.001) {
					thr_vis = target_thr;
				} else {
					double f = std::min(1.0, dt * 6.0);
					thr_vis = thr_vis + (target_thr - thr_vis) * f;
				}
			}
			float *o = out + i * STRIDE;
			o[0] = p.x; o[1] = p.y; o[2] = p.z;
			o[3] = gb.x.x; o[4] = gb.x.y; o[5] = gb.x.z;
			o[6] = gb.y.x; o[7] = gb.y.y; o[8] = gb.y.z;
			o[9] = gb.z.x; o[10] = gb.z.y; o[11] = gb.z.z;
			o[12] = v.x; o[13] = v.y; o[14] = v.z;
			o[15] = w.x; o[16] = w.y; o[17] = w.z;
			o[18] = pf.x; o[19] = pf.y; o[20] = pf.z;
			o[21] = aal.x; o[22] = aal.y; o[23] = aal.z;
			o[24] = acc.x; o[25] = acc.y; o[26] = acc.z;
			o[27] = float(g_load);
			o[28] = float(drive_g);
			o[29] = float(thr_vis);
			o[30] = float(ortho);
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 3. batch_avoidance(all_pos, all_vel, all_rad, all_id, avoid_rad,
//                    q_pos, q_vel, q_rad, q_id) -> PackedVector3Array
// ---------------------------------------------------------------------------
void batch_avoidance(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(V3, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto all_pos = a.vectors(), all_vel = a.vectors();
		auto all_rad = a.floats();
		auto all_id = a.ints();
		const double avoid_rad = a.scalar();
		auto q_pos = a.vectors(), q_vel = a.vectors();
		auto q_rad = a.floats();
		auto q_id = a.ints();
		const int Q = q_id.n;
		const bool stride_mode = (q_pos.n == 0) && (Q == 3) && (q_rad.n == 1) && (q_id[0] == -999999) && g_fleet_pose_valid;
		const bool q_from_pose = (q_pos.n == 0) && g_fleet_pose_valid;
		const int M = all_rad.n;
		const int pose_n = (all_pos.n < M && g_fleet_pose_valid && int(g_fleet_pose.size()) + all_pos.n == M) ? int(g_fleet_pose.size()) : 0;
		if (a.remaining || (!stride_mode && ((!q_from_pose && (q_pos.n != Q || q_vel.n != Q)) || q_rad.n != Q)) ||
				(pose_n == 0 && (all_pos.n != M || all_vel.n != M)) ||
				(pose_n > 0 && all_vel.n != all_pos.n) || all_id.n != M) throw Invalid{};
		if (Q == 0 || M == 0) return;

		constexpr double INV_CELL = 1.0 / 2000.0;
		constexpr int64_t BIAS = 524288;
		const bool need_rebuild = !stride_mode || g_av_h_key.empty() || g_av_hash_m != M ||
			g_av_hash_pose_n != pose_n || ((g_av_hash_tick % 3u) == 0u);
		if (stride_mode) g_av_hash_tick++;
		if (need_rebuild) {
			int cap = 1024;
			while (cap < M * 2) cap <<= 1;
			g_av_hash_mask = cap - 1;
			g_av_hash_m = M;
			g_av_hash_pose_n = pose_n;
			g_av_h_key.assign(cap, -1);
			g_av_h_head.assign(cap, -1);
			g_av_h_next.assign(M, -1);
			for (int i = 0; i < M; ++i) {
				Vec p = (i < pose_n) ? g_fleet_pose[i].pos : all_pos[i - pose_n];
				int cx = int(std::floor(p.x * INV_CELL));
				int cy = int(std::floor(p.y * INV_CELL));
				int cz = int(std::floor(p.z * INV_CELL));
				int64_t key = ((int64_t(cx) + BIAS) << 40) | ((int64_t(cy) + BIAS) << 20) | (int64_t(cz) + BIAS);
				int h = int(((uint32_t(cx) * 73856093u) ^ (uint32_t(cy) * 19349663u) ^ (uint32_t(cz) * 83492791u)) & uint32_t(g_av_hash_mask));
				while (g_av_h_key[h] != -1 && g_av_h_key[h] != key) h = (h + 1) & g_av_hash_mask;
				if (g_av_h_key[h] == -1) g_av_h_key[h] = key;
				g_av_h_next[i] = g_av_h_head[h];
				g_av_h_head[h] = i;
			}
		}
		const int mask = g_av_hash_mask;
		const auto &h_key = g_av_h_key;
		const auto &h_head = g_av_h_head;
		const auto &h_next = g_av_h_next;

		auto query_push = [&](int sid, const Vec &pos, const Vec &vel, double sr) -> Vec {
			double r = sr + avoid_rad + 450.0;
			int lx = int(std::floor((pos.x - r) * INV_CELL));
			int ly = int(std::floor((pos.y - r) * INV_CELL));
			int lz = int(std::floor((pos.z - r) * INV_CELL));
			int hx = int(std::floor((pos.x + r) * INV_CELL));
			int hy = int(std::floor((pos.y + r) * INV_CELL));
			int hz = int(std::floor((pos.z + r) * INV_CELL));
			Vec push{0.0f, 0.0f, 0.0f};
			for (int x = lx; x <= hx; ++x) {
				int64_t kx = (int64_t(x) + BIAS) << 40;
				uint32_t hx_c = uint32_t(x) * 73856093u;
				for (int y = ly; y <= hy; ++y) {
					int64_t kxy = kx | ((int64_t(y) + BIAS) << 20);
					uint32_t hxy = hx_c ^ (uint32_t(y) * 19349663u);
					for (int z = lz; z <= hz; ++z) {
						int64_t ckey = kxy | (int64_t(z) + BIAS);
						int h = int((hxy ^ (uint32_t(z) * 83492791u)) & uint32_t(mask));
						while (h_key[h] != -1 && h_key[h] != ckey) h = (h + 1) & mask;
						if (h_key[h] != ckey) continue;
						for (int ai = h_head[h]; ai >= 0; ai = h_next[ai]) {
							if (all_id[ai] != sid) {
								const Vec ap = (ai < pose_n) ? g_fleet_pose[ai].pos : all_pos[ai - pose_n];
								const Vec av = (ai < pose_n) ? g_fleet_pose[ai].vel : all_vel[ai - pose_n];
								Vec rel = pos - ap;
								double min_d = sr + double(all_rad[ai]) + 420.0;
								double d2 = rel.squared();
								if (d2 < min_d * min_d && d2 > 0.01) {
									double d = std::sqrt(d2);
									Vec nrm = rel * float(1.0 / d);
									double closing = -double((vel - av).dot(nrm));
									double mag = (min_d - d) * 0.14 + std::max(closing, 0.0) * 1.15;
									push = push + nrm * float(mag);
								}
							}
						}
					}
				}
			}
			return push;
		};

		if (stride_mode) {
			const int parity = q_id[1];
			const int stride = std::max(1, q_id[2]);
			const float step_dt = q_rad[0];
			const int S = std::min(pose_n, int(g_pilot_cache.size()));
			if (int(g_pilot_avoid.size()) < S) g_pilot_avoid.resize(S, Vec{0, 0, 0});
			const int b_start = (parity >= 0) ? parity : 0;
			const int b_step = (parity >= 0) ? stride : 1;
			for (int bidx = b_start; bidx < S; bidx += b_step) {
				auto &pc = g_pilot_cache[bidx];
				if (!pc.valid) continue;
				pc.avoid_timer -= step_dt;
				if (pc.avoid_timer <= 0.0f || g_pilot_avoid[bidx].squared() > 0.0f) {
					pc.avoid_timer = 0.20f;
					g_pilot_avoid[bidx] = query_push(bidx + 1, g_fleet_pose[bidx].pos, g_fleet_pose[bidx].vel, double(pc.sp[16]));
				}
			}
			return;
		}

		unsigned char *out = alloc_v3_bytes(result, Q);
		for (int qi = 0; qi < Q; ++qi) {
			int sid = q_id[qi];
			Vec pos, vel;
			if (q_from_pose) {
				const int bidx = sid - 1;
				if (unsigned(bidx) >= g_fleet_pose.size()) throw Invalid{};
				pos = g_fleet_pose[bidx].pos;
				vel = g_fleet_pose[bidx].vel;
			} else {
				pos = q_pos[qi];
				vel = q_vel[qi];
			}
			Vec push = query_push(sid, pos, vel, double(q_rad[qi]));
			store_v3(out, qi, push);
			if (sid > 0) {
				int bidx = sid - 1;
				if (bidx >= int(g_pilot_avoid.size())) g_pilot_avoid.resize(bidx + 64, Vec{0, 0, 0});
				g_pilot_avoid[bidx] = push;
			}
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 4. batch_evade_rail(...) -> PackedFloat32Array (9 floats per evading ship)
// ---------------------------------------------------------------------------
void batch_evade_rail(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto rpos = a.vectors(), rvel = a.vectors(), rdir = a.vectors();
		auto rfac = a.ints(), ruid = a.ints();
		auto rage = a.floats();
		auto spos = a.vectors(), svel = a.vectors();
		auto sbx = a.vectors(), sby = a.vectors(), sbz = a.vectors();
		auto sa_plan = a.vectors();
		auto sfac = a.ints(), sidx = a.ints();
		auto sp = a.floats(); // 8 per ship: react_t, half_beam, radius, surge_g, amax, rcs_accel, urgent_torp, unused
		const int R = rpos.n, S = spos.n;
		if (a.remaining || rvel.n != R || rdir.n > R || rfac.n != R || ruid.n != R || rage.n != R ||
				svel.n != S || sbx.n != S || sby.n != S || sbz.n != S || sa_plan.n != S ||
				sfac.n != S || sidx.n != S || sp.n != S * 8) throw Invalid{};
		if (R == 0 || S == 0) return;

		constexpr double G = 9.81;
		std::vector<float> emitted;
		for (int si = 0; si < S; ++si) {
			const int fac = sfac[si];
			const int bidx = sidx[si];
			const Vec pos = spos[si], vel = svel[si];
			const Mat3 basis{sbx[si], sby[si], sbz[si]};
			const Vec fwd{-basis.z.x, -basis.z.y, -basis.z.z};
			const Vec a_plan = sa_plan[si];
			const double react_t = sp[si * 8 + 0];
			const double half_beam = sp[si * 8 + 1];
			const double radius = sp[si * 8 + 2];
			const double surge_g = sp[si * 8 + 3];
			const double amax = sp[si * 8 + 4];
			const double rcs_a = sp[si * 8 + 5];
			const bool urgent_torp = sp[si * 8 + 6] > 0.5f;
			const double bound = std::max(half_beam, radius) * 1.35 + 63.0;
			const double max_a_avail = std::min(surge_g * G, amax) + rcs_a;

			int cand_idx[4];
			double cand_tca[4], cand_pr[4];
			Vec cand_rv[4];
			int n_cand = 0;
			bool plan_hit = false;
			double worst_tca = 6.5;
			Vec worst_esc{0.0f, 0.0f, 0.0f};
			Vec worst_rv_dir{0.0f, 0.0f, -1.0f};

			for (int k = 0; k < R; ++k) {
				if (rfac[k] == fac || rage[k] < react_t) continue;
				Vec rp = rpos[k], rv = rvel[k];
				Vec d0 = pos - rp, dv = vel - rv;
				double dv2 = dv.squared();
				if (dv2 < 100.0) continue;
				double tca = -double(d0.dot(dv)) / dv2;
				if (tca < 0.08 || tca > 6.0) continue;
				Vec rv_dir = (k < rdir.n) ? rdir[k] : vnorm(rv);
				double half_t2 = 0.5 * tca * tca;
				Vec base_miss = (pos + vel * float(tca)) - (rp + rv * float(tca));
				Vec base_perp = base_miss - rv_dir * base_miss.dot(rv_dir);
				double d2 = base_perp.squared();
				double reach = bound + max_a_avail * half_t2;
				if (d2 > reach * reach) continue;
				double fd = fwd.dot(rv_dir);
				double sin_a = std::sqrt(std::max(0.0, 1.0 - fd * fd));
				double proj_r = (half_beam + (radius - half_beam) * sin_a) * 1.35 + 32.0;
				double max_reach = proj_r + max_a_avail * half_t2 + 30.0;
				if (d2 > max_reach * max_reach) continue;

				Vec p_miss = base_miss + a_plan * float(half_t2);
				Vec p_perp = p_miss - rv_dir * p_miss.dot(rv_dir);
				double p_perp2 = p_perp.squared();
				if (p_perp2 < proj_r * proj_r) {
					plan_hit = true;
					if (tca < worst_tca) {
						worst_tca = tca;
						worst_rv_dir = rv_dir;
						if (p_perp2 > 9.0) {
							worst_esc = p_perp * float(1.0 / std::sqrt(p_perp2));
						} else {
							Vec ref = std::abs(rv_dir.dot(basis.y)) < 0.85f ? basis.y : basis.x;
							Vec side = vnorm(vcross(rv_dir, ref));
							float flip = ((ruid[k] ^ bidx) & 1) == 0 ? 1.0f : -1.0f;
							worst_esc = side * flip;
						}
					}
				}
				if (n_cand < 4) {
					cand_idx[n_cand] = k;
					cand_tca[n_cand] = tca;
					cand_pr[n_cand] = proj_r;
					cand_rv[n_cand] = rv_dir;
					++n_cand;
				}
			}
			if (!plan_hit) continue;

			double best_g = 0.0, best_min_ratio = -1.0;
			Vec best_rcs_dir = worst_esc;
			const double cands_g[4] = {0.0, surge_g, surge_g * 0.45, surge_g * 0.75};
			for (int ci = 0; ci < 4; ++ci) {
				double cand_g = cands_g[ci];
				Vec a_main = fwd * float(std::min(cand_g * G, amax));
				double min_ratio = 1e30;
				Vec tight_esc = worst_esc;
				for (int j = 0; j < n_cand; ++j) {
					int sk = cand_idx[j];
					double stca = cand_tca[j];
					double spr = cand_pr[j];
					Vec srv = cand_rv[j];
					double ht2 = 0.5 * stca * stca;
					Vec miss = (pos + vel * float(stca) + a_main * float(ht2)) - (rpos[sk] + rvel[sk] * float(stca));
					Vec perp = miss - srv * miss.dot(srv);
					double plen = vlen(perp);
					double ratio = (plen + rcs_a * ht2) / spr;
					if (ratio < min_ratio) {
						min_ratio = ratio;
						if (plen > 3.0) {
							tight_esc = perp * float(1.0 / plen);
						} else {
							Vec ref = std::abs(srv.dot(basis.y)) < 0.85f ? basis.y : basis.x;
							Vec side = vnorm(vcross(srv, ref));
							float flip = ((ruid[sk] ^ bidx) & 1) == 0 ? 1.0f : -1.0f;
							tight_esc = side * flip;
						}
					}
				}
				if (min_ratio > best_min_ratio) {
					best_min_ratio = min_ratio;
					best_g = cand_g;
					best_rcs_dir = tight_esc;
				}
			}
			Vec rcs_local = vnorm(basis.mul_t(best_rcs_dir));
			float steer_flag = 0.0f;
			Vec face = fwd;
			if (best_min_ratio < 1.15) {
				if (!urgent_torp && amax > 10.0 && worst_tca > 0.45) {
					Vec fwd_perp = fwd - worst_rv_dir * fwd.dot(worst_rv_dir);
					Vec esc = best_rcs_dir;
					if (fwd_perp.squared() > 0.01 && fwd_perp.dot(esc) < 0.0f && best_min_ratio < 0.55) {
						esc = vnorm(fwd_perp);
					}
					face = vnorm(fwd * 0.25f + esc * 0.97f);
					steer_flag = 1.0f;
				}
			} else if (best_g > 0.5 && !urgent_torp) {
				face = fwd;
				steer_flag = 1.0f;
			}
			emitted.push_back(float(si));
			emitted.push_back(float(best_g));
			emitted.push_back(rcs_local.x);
			emitted.push_back(rcs_local.y);
			emitted.push_back(rcs_local.z);
			emitted.push_back(steer_flag);
			emitted.push_back(face.x);
			emitted.push_back(face.y);
			emitted.push_back(face.z);
		}
		if (!emitted.empty()) {
			float *out = alloc_f32(result, int64_t(emitted.size()));
			std::memcpy(out, emitted.data(), sizeof(float) * emitted.size());
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 5. batch_threats(...) -> PackedInt32Array
// Per queried ship: [incoming, n_threats, (ti, pri_scaled)*n_threats, n_close, (ei)*n_close]
// where pri_scaled = int32(min(pri, 200000.0) * 10000.0).
// ---------------------------------------------------------------------------
void batch_threats(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto q_sidx = a.ints(), q_fac = a.ints(), q_prot = a.ints(), q_flags = a.ints();
		auto q_ally = a.floats(), q_reach = a.floats();
		auto sh_pos = a.vectors(), sh_vel = a.vectors();
		auto sh_fac = a.ints(), sh_out = a.ints();
		auto sh_vip = a.floats();
		auto tp_pos = a.vectors(), tp_vel = a.vectors();
		auto tp_fac = a.ints(), tp_tgt = a.ints();
		auto s0_pos = a.vectors(), s0_vel = a.vectors();
		auto s0_rad = a.floats();
		auto s1_pos = a.vectors(), s1_vel = a.vectors();
		auto s1_rad = a.floats();
		const double max_rad = a.scalar(), max_spd = a.scalar(), threat_period = a.scalar();
		const int Q = q_sidx.n, S = sh_pos.n, T = tp_pos.n;
		if (a.remaining || q_fac.n != Q || q_prot.n != Q || q_flags.n != Q || q_ally.n != Q || q_reach.n != Q ||
				sh_vel.n != S || sh_fac.n != S || sh_out.n != S || sh_vip.n != S ||
				tp_vel.n != T || tp_fac.n != T || tp_tgt.n != T ||
				s0_vel.n != s0_pos.n || s0_rad.n != s0_pos.n ||
				s1_vel.n != s1_pos.n || s1_rad.n != s1_pos.n) throw Invalid{};
		if (Q == 0) return;

		std::vector<int32_t> out;
		out.reserve(size_t(Q) * 16);
		struct Th { float pri; int32_t ti; };
		std::vector<Th> ths;
		std::vector<int32_t> closes;
		for (int qi = 0; qi < Q; ++qi) {
			const int self_bi = q_sidx[qi];
			if (unsigned(self_bi) >= unsigned(S)) throw Invalid{};
			const int fid = q_fac[qi];
			const int prot_bi = q_prot[qi];
			const int fl = q_flags[qi];
			const bool use_net = (fl & 1) != 0;
			const bool pdc_off = (fl & 2) != 0;
			const double ally_scale = q_ally[qi];
			const double reach = q_reach[qi];
			const Vec pos = sh_pos[self_bi], vel = sh_vel[self_bi];
			int incoming = 0;
			ths.clear();
			for (int ti = 0; ti < T; ++ti) {
				if (tp_fac[ti] == fid) continue;
				Vec tpos = tp_pos[ti];
				Vec rel = tpos - pos;
				double d2 = rel.squared();
				int tgt_i = tp_tgt[ti];
				bool aimed = (tgt_i == self_bi && self_bi >= 0);
				if (d2 > 64000000.0) {
					if (aimed && d2 < 3600000000.0) ++incoming;
					continue;
				}
				double d = std::sqrt(d2);
				if (aimed) ++incoming;
				Vec tvel = tp_vel[ti];
				double pri = 1e30;
				if (aimed) {
					double closing = -double((tvel - vel).dot(rel)) / std::max(d, 1.0);
					pri = d / std::max(closing, 100.0);
					if (use_net && d < 2500.0) pri *= 0.85;
				} else if (tgt_i >= 0 && tgt_i < S && sh_out[tgt_i] == 0 && sh_fac[tgt_i] == fid) {
					Vec vrel = tpos - sh_pos[tgt_i];
					double vd = vlen(vrel);
					double vclosing = -double((tvel - sh_vel[tgt_i]).dot(vrel)) / std::max(vd, 1.0);
					if (vclosing <= 0.0) {
						double sclosing = -double((tvel - vel).dot(rel)) / std::max(d, 1.0);
						if (sclosing > 0.0) pri = (d / std::max(sclosing, 100.0)) * 2.2;
					} else {
						double tgo_v = vd / std::max(vclosing, 100.0);
						double factor = (tgt_i == prot_bi) ? 1.08 : 1.8;
						if (use_net) {
							double net_factor = ally_scale / double(sh_vip[tgt_i]);
							if (vd > 2200.0) net_factor *= 0.90;
							factor = std::min(factor, net_factor);
						}
						pri = tgo_v * factor;
					}
				} else {
					double sclosing = -double((tvel - vel).dot(rel)) / std::max(d, 1.0);
					if (sclosing > 0.0) pri = (d / std::max(sclosing, 100.0)) * 2.0;
				}
				if (pri < 1e29) ths.push_back({float(pri), ti});
			}
			if (ths.size() > 1) {
				std::stable_sort(ths.begin(), ths.end(), [](const Th &x, const Th &y) { return x.pri < y.pri; });
			}
			closes.clear();
			if (pdc_off) {
				const auto &epos = (fid == 0) ? s1_pos : s0_pos;
				const auto &evel = (fid == 0) ? s1_vel : s0_vel;
				const auto &erad = (fid == 0) ? s1_rad : s0_rad;
				double broad_r = reach + max_rad * 0.5 + (max_spd + vlen(vel)) * threat_period * 1.2 + 250.0;
				double broad_r2 = broad_r * broad_r;
				for (int ei = 0; ei < epos.n; ++ei) {
					double d2 = (epos[ei] - pos).squared();
					if (d2 >= broad_r2) continue;
					double base_r = reach + double(erad[ei]) * 0.5;
					Vec dv = evel[ei] - vel;
					double r_hi = base_r + (std::abs(dv.x) + std::abs(dv.y) + std::abs(dv.z)) * threat_period;
					if (d2 >= r_hi * r_hi) continue;
					double r = base_r + vlen(dv) * threat_period;
					if (d2 < r * r) closes.push_back(ei);
				}
			}
			out.push_back(incoming);
			out.push_back(int32_t(ths.size()));
			for (const auto &th : ths) {
				out.push_back(th.ti);
				double clamped = std::clamp(double(th.pri), 0.0, 200000.0);
				out.push_back(int32_t(clamped * 10000.0 + 0.5));
			}
			out.push_back(int32_t(closes.size()));
			for (int32_t ei : closes) out.push_back(ei);
		}
		if (!out.empty()) {
			int32_t *dest = resize_result(result, int64_t(out.size()));
			std::memcpy(dest, out.data(), sizeof(int32_t) * out.size());
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 6. batch_pdc_step(...) -> PackedFloat32Array
// Accelerates ALL active auto PDC mounts' lead/rotate/box-clear/fire in 1 call!
// Per-mount output (14 floats):
//   [0..2] aim_local, [3..5] cached_want, [6] cd, [7] lead_cd, [8] cached_dist,
//   [9] out_flags (bit0=in_range, bit1=firing, bit2=masked_not_used, bit3=need_tri_check,
//                  bit4=lc_updated_clear, bit5=pose_dirty, bit6=fired_any, bit7=cached_tgt_changed),
//   [10] ammo_after, [11] rng_after (as float-exact int bits via u32? No, pack rng/shots in tail!)
// Wait: float32 loses precision for 31-bit LCG rng! Pack LCG as lo16 + hi15 in 2 floats -> exact!
//   [11] rng_lo16, [12] rng_hi15, [13] mp_computed_flag (unused, kept for 14-stride)
// Followed by header [shot_count] and per shot (7 floats): [mount_i, px, py, pz, vx, vy, vz]
// ---------------------------------------------------------------------------
void batch_pdc_step(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const double dt = a.scalar();
		// Per-ship arrays (S)
		auto sh_pos = a.vectors(), sh_vel = a.vectors();
		auto sh_bx = a.vectors(), sh_by = a.vectors(), sh_bz = a.vectors();
		auto sh_dlo = a.vectors(), sh_dhi = a.vectors();
		auto sh_boff = a.ints(), sh_bcnt = a.ints();
		auto sh_rad = a.floats(), sh_sq = a.floats();
		auto box_lo = a.vectors(), box_hi = a.vectors();
		// Per-mount arrays (M)
		auto m_ship = a.ints();
		auto m_norm = a.vectors(), m_stow = a.vectors(), m_piv = a.vectors();
		auto m_aim = a.vectors(), m_cwant = a.vectors(), m_lcdir = a.vectors();
		auto m_tpos = a.vectors(), m_tvel = a.vectors(), m_tacc = a.vectors();
		auto m_last_posed = a.vectors();
		auto m_flags = a.ints();  // bit0=has_torp, bit1=has_ship, bit2=cached_in_range, bit3=lc_ok, bit4=lc_mask_ok, bit5=lod_near
		auto m_ints = a.ints();   // 4 per mount: ammo, cached_tgt_id, cur_tgt_id, retarget_rng
		auto m_flts = a.floats(); // 7 per mount: barrel, eff, cd, lead_cd, cached_dist, tech_spread, lc_reach

		const int S = sh_pos.n, M = m_ship.n;
		if (a.remaining || sh_vel.n != S || sh_bx.n != S || sh_by.n != S || sh_bz.n != S ||
				sh_dlo.n != S || sh_dhi.n != S || sh_boff.n != S || sh_bcnt.n != S ||
				sh_rad.n != S || sh_sq.n != S || box_lo.n != box_hi.n ||
				m_norm.n != M || m_stow.n != M || m_piv.n != M || m_aim.n != M ||
				m_cwant.n != M || m_lcdir.n != M || m_tpos.n != M || m_tvel.n != M ||
				m_tacc.n != M || m_last_posed.n != M || m_flags.n != M ||
				m_ints.n != M * 4 || m_flts.n != M * 7) throw Invalid{};
		if (M == 0) return;

		constexpr double ARC_COS = -0.2;
		constexpr double TRAVERSE = 3.2;
		constexpr double INTERVAL = 0.05;
		constexpr double MUZZLE = 1500.0;
		constexpr double RANGE_TORP_SQ = 6000.0 * 6000.0;
		constexpr double RANGE_SHIP_SQ = 3500.0 * 3500.0;
		constexpr double ALIGN_TORP = 0.99955;
		constexpr double ALIGN_HULL = 0.9985;
		constexpr double SPREAD = 0.0022;

		constexpr int MSTRIDE = 14;
		std::vector<float> mout(size_t(M) * MSTRIDE);
		std::vector<float> shots;
		shots.reserve(size_t(M));

		for (int i = 0; i < M; ++i) {
			const int si = m_ship[i];
			if (unsigned(si) >= unsigned(S)) throw Invalid{};
			const int fl = m_flags[i];
			const bool has_torp = (fl & 1) != 0;
			const bool has_ship = (fl & 2) != 0;
			bool in_range = (fl & 4) != 0;
			bool lc_ok = (fl & 8) != 0;
			const bool lc_mask_ok = (fl & 16) != 0;
			const bool lod_near = (fl & 32) != 0;

			int ammo = m_ints[i * 4 + 0];
			int cached_tid = m_ints[i * 4 + 1];
			int cur_tid = m_ints[i * 4 + 2];
			int32_t rng = m_ints[i * 4 + 3];

			const double barrel = m_flts[i * 7 + 0];
			const double eff = m_flts[i * 7 + 1];
			double cd = double(m_flts[i * 7 + 2]) - dt;
			double lead_cd = double(m_flts[i * 7 + 3]) - dt;
			double dist = m_flts[i * 7 + 4];
			const double tech_spread = m_flts[i * 7 + 5];
			const double lc_reach = m_flts[i * 7 + 6];

			const Vec spos = sh_pos[si], svel = sh_vel[si];
			const Mat3 gb{sh_bx[si], sh_by[si], sh_bz[si]};
			Vec aim = m_aim[i];
			const Vec normal = m_norm[i];
			const Vec stow = m_stow[i];
			const Vec piv = m_piv[i];
			Vec want = m_cwant[i];
			Vec mp{0.0f, 0.0f, 0.0f};
			bool have_mp = false;
			const double align_cos = has_ship ? ALIGN_HULL : ALIGN_TORP;

			if (has_torp || has_ship) {
				bool need_lead = (lead_cd <= 0.0) || (cur_tid != cached_tid) ||
					(cd <= 0.0 && in_range && ammo > 0 && (want.x != 0.0f || want.y != 0.0f || want.z != 0.0f) &&
					 double(gb.mul(aim).dot(want)) >= align_cos);
				if (need_lead) {
					lead_cd = INTERVAL;
					cached_tid = cur_tid;
					mp = spos + gb.mul(piv + aim * float(barrel));
					have_mp = true;
					Vec tpos = m_tpos[i];
					want = lead_dir(mp, svel, tpos, m_tvel[i], m_tacc[i], MUZZLE);
					double d2 = (tpos - mp).squared();
					in_range = d2 < (has_torp ? RANGE_TORP_SQ : RANGE_SHIP_SQ);
					dist = in_range ? std::sqrt(d2) : 0.0;
				}
			} else {
				want = {0.0f, 0.0f, 0.0f};
				in_range = false;
				dist = 0.0;
				cached_tid = 0;
			}

			Vec desired = stow;
			bool has_want = (want.x != 0.0f || want.y != 0.0f || want.z != 0.0f);
			if (has_want) desired = clamp_to_cone(gb.mul_t(want), normal, ARC_COS);

			int out_fl = in_range ? 1 : 0;
			if (aim.x != desired.x || aim.y != desired.y || aim.z != desired.z) {
				aim = rotate_toward(aim, desired, TRAVERSE * eff * dt);
				if (lod_near && ((aim.x == stow.x && aim.y == stow.y && aim.z == stow.z) ||
						double(aim.dot(m_last_posed[i])) < 0.999975)) {
					out_fl |= 32; // pose_dirty
				}
			}

			if (!has_want || !in_range || ammo <= 0) {
				if (cd < 0.0) cd = 0.0;
			} else {
				Vec wd = gb.mul(aim);
				if (double(wd.dot(want)) < align_cos) {
					if (cd < 0.0) cd = 0.0;
				} else {
					bool line_ok = true;
					bool need_tri = false;
					if (cd <= 0.0) {
						if (lc_mask_ok && double(aim.dot(m_lcdir[i])) >= 0.99965 &&
								((lc_ok && dist <= lc_reach) || (!lc_ok && dist >= lc_reach))) {
							line_ok = lc_ok;
						} else {
							Vec mloc = piv + aim * float(barrel);
							if (boxes_definitely_clear(mloc, aim, dist, sh_rad[si],
									sh_dlo[si], sh_dhi[si], box_lo, box_hi, sh_boff[si], sh_bcnt[si])) {
								line_ok = true;
								out_fl |= 16; // lc_updated_clear
							} else {
								line_ok = false;
								need_tri = true;
							}
						}
					}
					if (need_tri) {
						out_fl |= 8; // need_tri_check (GDScript resolves hull_tri & fires or masks)
					} else if (!line_ok) {
						if (cd < 0.0) cd = 0.0;
						out_fl |= 4; // masked (cached blocked)
					} else {
						out_fl |= 2;
						if (cd <= 0.0) {
							if (!have_mp) mp = spos + gb.mul(piv + aim * float(barrel));
							double spread = SPREAD * tech_spread * (2.0 - eff) * (1.0 + (1.0 - double(sh_sq[si])) * 2.0);
							Vec ref = std::abs(wd.y) < 0.9f ? Vec{0.0f, 1.0f, 0.0f} : Vec{1.0f, 0.0f, 0.0f};
							Vec t1 = vnorm(vcross(wd, ref));
							Vec t2 = vcross(wd, t1);
							while (cd <= 0.0 && ammo > 0) {
								cd += INTERVAL;
								--ammo;
								Vec d = wd;
								if (spread > 0.0) {
									rng = (int32_t)((uint32_t(rng) * 1103515245u + 12345u) & 0x7fffffffu);
									double u1 = double(rng & 0x7fff) * (1.0 / 32768.0);
									rng = (int32_t)((uint32_t(rng) * 1103515245u + 12345u) & 0x7fffffffu);
									double u2 = double(rng & 0x7fff) * (1.0 / 32768.0);
									rng = (int32_t)((uint32_t(rng) * 1103515245u + 12345u) & 0x7fffffffu);
									double u3 = double(rng & 0x7fff) * (1.0 / 32768.0);
									rng = (int32_t)((uint32_t(rng) * 1103515245u + 12345u) & 0x7fffffffu);
									double u4 = double(rng & 0x7fff) * (1.0 / 32768.0);
									double sx = (u1 + u2 - 1.0) * 1.7320508 * spread;
									double sy = (u3 + u4 - 1.0) * 1.7320508 * spread;
									d = vnorm(wd + t1 * float(sx) + t2 * float(sy));
								}
								Vec sp = mp + d * 2.0f;
								Vec sv = svel + d * float(MUZZLE);
								shots.push_back(float(i));
								shots.push_back(sp.x); shots.push_back(sp.y); shots.push_back(sp.z);
								shots.push_back(sv.x); shots.push_back(sv.y); shots.push_back(sv.z);
								out_fl |= 64;
							}
						}
					}
				}
			}

			float *o = mout.data() + i * MSTRIDE;
			o[0] = aim.x; o[1] = aim.y; o[2] = aim.z;
			o[3] = want.x; o[4] = want.y; o[5] = want.z;
			o[6] = float(cd);
			o[7] = float(lead_cd);
			o[8] = float(dist);
			o[9] = float(out_fl);
			o[10] = float(ammo);
			o[11] = float(rng & 0xffff);
			o[12] = float((rng >> 16) & 0x7fff);
			o[13] = float(cached_tid);
		}

		int64_t total = int64_t(mout.size()) + 1 + int64_t(shots.size());
		float *dest = alloc_f32(result, total);
		std::memcpy(dest, mout.data(), sizeof(float) * mout.size());
		dest[mout.size()] = float(shots.size() / 7);
		if (!shots.empty()) {
			std::memcpy(dest + mout.size() + 1, shots.data(), sizeof(float) * shots.size());
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 7. Persistent C++ PdcFleet: holds static & dynamic PDC mount state in C++
//    across ticks so GDScript only passes ~200 ships + ~200 torps and receives
//    sparse shots / near-poses / claims / threats (~0.15ms for 1,800 mounts!).
// ---------------------------------------------------------------------------
struct PdcThreat {
	float pri;
	int32_t ti;
	int32_t uid;
	int32_t assign;
};

struct ClassChunkTable {
	std::vector<int32_t> box_app_chunk;
	std::vector<int32_t> box_off;
	std::vector<int32_t> box_cnt;
	std::vector<int32_t> box_cands;
	std::vector<Vec> ch_lo;
	std::vector<Vec> ch_hi;
	std::vector<Vec> ch_norm;
	std::vector<int32_t> ch_kind;
	bool valid = false;
};

static std::vector<ClassChunkTable> g_cls_chunks;

struct MeshTri {
	Vec v0, v1, v2, e1, e2, n;
	Vec lo, hi, ctr;
};
struct MeshBvhNode {
	Vec lo, hi;
	int32_t left = -1;
	int32_t start = 0;
	int32_t count = 0;
};
struct ClassMeshBvh {
	bool valid = false;
	std::vector<MeshTri> tris;
	std::vector<MeshBvhNode> nodes;
};
static std::vector<ClassMeshBvh> g_cls_meshes;
static std::vector<ClassMeshBvh> g_cls_hull_tris;
static inline int bvh_intersect_segment(const ClassMeshBvh &m, Vec la, Vec lb, Vec &out_p, Vec &out_n);

struct HullSolid {
	int32_t sec = 0;
	Vec lo{0,0,0}, hi{0,0,0};
	Vec ibx{1,0,0}, iby{0,1,0}, ibz{0,0,1}, io{0,0,0};
	float z0 = 0, z1 = 0, w0 = 0, w1 = 0, h0 = 0, h1 = 0;
	float ox0 = 0, ox1 = 0, oy0 = 0, oy1 = 0, chm = 0;
	int32_t rnd = 0;
};
struct ClassSolids {
	bool valid = false;
	std::vector<Vec> sec_lo, sec_hi;
	std::vector<uint8_t> sec_has;
	std::vector<HullSolid> solids;
};
static std::vector<ClassSolids> g_cls_solids;

struct PrePathHit { double t; int32_t type; int32_t idx; float span; };
struct PreCand {
	int32_t status = 0; // 0=miss, -1=fallback, 1=hit
	int32_t ship_idx = -1;
	uint8_t detail_done = 0;
	Vec p{0,0,0}, lb{0,0,0}, dir{0,0,0}, face_n{0,0,0};
	int32_t box_i = -1, orig_bi = -1, ci = -1, face = -1, entry_sec = -1;
	int32_t has_far = 0;
	Vec far_p{0,0,0}, far_n{0,0,0};
	int32_t far_box_i = -1, far_orig_bi = -1, far_ci = -1, far_face = -1, far_sec = -1;
	std::vector<int32_t> exts;
	std::vector<PrePathHit> phits;
};
static std::vector<PreCand> g_pre_cands;

struct PdcShipState {
	int32_t m_off = 0, m_cnt = 0;
	int32_t attached_mask = 0;
	int32_t full_mask = 0;
	float rad = 10.0f;
	Vec dlo{0, 0, 0}, dhi{0, 0, 0};
	Vec hlo{0, 0, 0}, hhi{0, 0, 0}; // hull_bounds
	Vec aim_offset{0, 0, 0};
	Vec pos{0, 0, 0}, vel{0, 0, 0}, acc{0, 0, 0};
	Mat3 basis{{1,0,0}, {0,1,0}, {0,0,1}};
	std::vector<Vec> box_lo, box_hi;
	std::vector<int32_t> box_orig_i;
	std::vector<float> wear_per_dmg;
	std::vector<Vec> deck_min, deck_max, deck_ctr;
	std::vector<int32_t> deck_sec;
	std::vector<uint8_t> chunk_mask;
	bool lost_cuts_synced = false;
	bool has_lost_cuts = false;
	std::vector<int32_t> box_section;
	std::vector<Vec> lost_sec_lo, lost_sec_hi;
	std::vector<uint8_t> lost_sec_has;
	std::vector<int32_t> lost_sec_off, lost_sec_cnt;
	std::vector<hull_cut::Cut> lost_cuts;
	float ship_armor = 0.0f;
	double ship_armor_d = 0.0;
	float ship_length = 40.0f;
	float crew_radius = 1.0f;
	int32_t surf_cls_id = -1;
	bool use_custom_bvh = false;
	ClassMeshBvh custom_bvh;
	bool has_ext_bounds = false;
	Vec ext_blo{0, 0, 0}, ext_bhi{0, 0, 0};
	std::vector<Vec> ext_lo, ext_hi;
	bool ray_ready = false;
	std::vector<Vec> ray_mod_lo, ray_mod_hi;
	std::vector<int32_t> ray_mod_skip;
	std::vector<Vec> ray_jnt_lo, ray_jnt_hi;
	std::vector<Vec> ray_crew_pos;
	std::vector<int32_t> ray_crew_dead;
	std::vector<PdcThreat> threats;
	std::vector<int32_t> close_enemies; // battle_idx of seen close enemies
	int32_t incoming = 0;
	float threat_timer = 0.0f;
	bool pdc_idle = false;
};

struct PdcMountState {
	int32_t ship_idx = 0;
	int32_t mount_idx = 0;
	Vec mount_pos{0, 0, 0}, normal{0, 1, 0}, stow{0, 0, -1}, pivot{0, 0, 0};
	float barrel = 1.6f, tech_spread = 1.0f, eff = 1.0f;
	bool detached = false;
	Vec aim_local{0, 0, -1}, last_posed{0, 0, -1};
	Vec cached_want{0, 0, 0};
	float cd = 0.0f, lead_cd = 0.0f, retarget = 0.0f, retarget_ship_cd = 0.0f;
	float cached_dist = 0.0f;
	bool cached_in_range = false;
	int32_t ammo = 3000;
	int32_t retarget_rng = 1;
	int32_t target_torp_uid = -1;
	int32_t target_ship_idx = -1;
	int32_t cached_tgt_id = 0;
	int32_t claimed_uid = -1;
	int32_t masked_id = 0; // torp uid (>0) or -(ship_idx+1) (<0)
	double masked_until = 0.0;
	Vec lc_dir{0, 0, 0};
	float lc_reach = 0.0f;
	int32_t lc_mask = -1;
	bool lc_ok = false;
	bool parked = true;
	bool firing = false;
};

static std::vector<PdcShipState> g_pdc_ships;
static std::vector<PdcMountState> g_pdc_mounts;

// Syncs dirty AI ships into persistent g_pilot_cache[bidx] so batch_pilot_and_evade
// can run 60 Hz Pilot + Avoidance + Railgun Evasion across all 400 ships with sparse I/O.
void pilot_sync(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int total_ships = a.count();
		auto sidx = a.ints(), sfac = a.ints(), sflags = a.ints();
		auto mpos = a.vectors(), mvel = a.vectors(), gface = a.vectors(), wup = a.vectors(), jloc = a.vectors();
		auto sp = a.floats();
		const int D = sidx.n;
		if (a.remaining || total_ships < 0 || sfac.n != D || sflags.n != D ||
				mpos.n != D || mvel.n != D || gface.n != D || wup.n != D || jloc.n != D || sp.n != D * 18)
			throw Invalid{};
		if (int(g_pilot_cache.size()) < total_ships) g_pilot_cache.resize(total_ships);
		if (int(g_pilot_avoid.size()) < total_ships) g_pilot_avoid.resize(total_ships, Vec{0, 0, 0});
		g_pilot_sync_gen++;
		const float *sp_p = sp.bytes ? reinterpret_cast<const float *>(sp.bytes) : nullptr;
		for (int i = 0; i < D; ++i) {
			const int bidx = sidx[i];
			if (unsigned(bidx) >= unsigned(total_ships)) throw Invalid{};
			auto &pc = g_pilot_cache[bidx];
			if (!pc.valid) pc.avoid_timer = float(bidx % 12) * (0.20f / 12.0f);
			pc.mpos = mpos[i];
			pc.mvel = mvel[i];
			pc.gface = gface[i];
			pc.wup = wup[i];
			pc.jloc = jloc[i];
			pc.fac = sfac[i];
			pc.flags = sflags[i];
			pc.dirty_gen = g_pilot_sync_gen;
			if (sp_p) std::memcpy(pc.sp, sp_p + i * 18, 18 * sizeof(float));
			pc.valid = true;
		}
		int32_t *out = resize_result(result, 1);
		out[0] = D;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 8. batch_pilot_and_evade(...) -> PackedFloat32Array
// Runs Pilot (drift_to / slash_to / gun_mode / fly_to) + coast cutoff +
// neural jink/pulse modulation + multi-slug railgun evasion for all AI ships
// in ONE C++ call, caching ctl_* in g_ship_ctl[bidx] for batch_kinematics!
// Returns sparse [idx, burn_g, steer, face(3), up(3), rcs(3)] ONLY for ships
// with bit7 (want_readback: lod_near / is_player / multiplayer server).
// ---------------------------------------------------------------------------
void batch_pilot_and_evade(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int total_ships = a.count();
		auto rpos = a.vectors(), rvel = a.vectors(), rdir = a.vectors();
		auto rfac = a.ints(), ruid = a.ints();
		auto rage = a.floats();
		auto spos = a.vectors(), svel = a.vectors();
		auto sbx = a.vectors(), sby = a.vectors(), sbz = a.vectors();
		auto mpos = a.vectors(), mvel = a.vectors(), gface = a.vectors();
		auto wup = a.vectors(), avoid = a.vectors(), jloc = a.vectors();
		auto sfac = a.ints(), sidx = a.ints(), sflags = a.ints();
		auto sp = a.floats(); // 18 floats per ship
		const int R = rpos.n;
		if (a.remaining || total_ships < 0 || rvel.n != R || rdir.n > R || rfac.n != R ||
				ruid.n != R || rage.n != R) throw Invalid{};
		const bool use_pose = (spos.n == 0) && g_fleet_pose_valid && int(g_fleet_pose.size()) == total_ships;
		const bool use_cache = use_pose && (mpos.n == 0) && (sp.n == 1) && int(g_pilot_cache.size()) >= total_ships;
		const bool cache_stride = use_cache && (sidx.n == 2) && (sflags.n == 0);
		const int cs_par = cache_stride ? sidx[0] : -1;
		const int cs_step = cache_stride ? std::max(1, sidx[1]) : 1;
		const float cache_dt = use_cache ? sp[0] : 0.0f;
		const int S = cache_stride ? ((cs_par >= 0) ? ((total_ships - 1 - cs_par >= 0) ? (total_ships - 1 - cs_par) / cs_step + 1 : 0) : total_ships) : (use_pose ? sidx.n : spos.n);
		if ((!use_pose && (svel.n != S || sbx.n != S || sby.n != S || sbz.n != S)) ||
				(!cache_stride && (sidx.n != S || sflags.n != S)) ||
				(!use_cache && (mpos.n != S || mvel.n != S || gface.n != S || wup.n != S || avoid.n != S || jloc.n != S ||
					sfac.n != S || sp.n != S * 18))) throw Invalid{};

		if (int(g_ship_ctl.size()) < total_ships) g_ship_ctl.resize(total_ships);
		if (!use_cache || S == 0) {
			for (int i = 0; i < total_ships; ++i) g_ship_ctl[i].valid = false;
		}
		if (S == 0) return;

		constexpr double G = 9.81;
		constexpr double INV_G = 1.0 / G;

		auto burn_toward = [](const Mat3 &basis, Vec fwd, Vec dv, double amax, double rcs_a,
				Vec face_in, Vec want_up, Vec &ctl_up, Vec &ctl_face, bool &ctl_steer,
				double &ctl_burn_g, Vec &ctl_rcs) {
			ctl_up = (want_up.squared() > 1e-4) ? want_up : basis.y;
			double thr = rcs_a * 2.5;
			double dvl2 = dv.squared();
			if (amax > 0.1 && dvl2 > thr * thr) {
				double dvl = std::sqrt(dvl2);
				Vec dir = dv * float(1.0 / dvl);
				double align = fwd.dot(dir);
				ctl_steer = true;
				ctl_face = dir;
				if (align > 0.985) ctl_burn_g = std::min(amax, dvl * 1.2) * INV_G;
				else if (align > 0.93) ctl_burn_g = std::min(amax, dvl * 1.2) * (0.3 * INV_G);
				else ctl_burn_g = 0.0;
				Vec perp = dv - fwd * dv.dot(fwd);
				ctl_rcs = vlimit(basis.mul_t(perp * float(1.0 / rcs_a)), 1.0);
			} else {
				ctl_burn_g = 0.0;
				ctl_rcs = vlimit(basis.mul_t(dv * float(1.0 / (rcs_a * 0.6))), 1.0);
				ctl_steer = true;
				bool has_f = (face_in.x != 0.0f || face_in.y != 0.0f || face_in.z != 0.0f);
				ctl_face = has_f ? face_in : fwd;
			}
		};

		static std::vector<float> emitted;
		emitted.clear();
#if FLEET_HAVE_X86_AVX2
		const int simd_lvl = flip_simd_level();
		static thread_local std::vector<int32_t> rail_surv;
#endif
		static thread_local PilotRailPacket rail_pkt[2];
		const bool use_rail_pkt = (R >= 8);
		if (use_rail_pkt) {
			rail_pkt[0].pack(rpos, rvel, rdir, rfac, rage, 0);
			rail_pkt[1].pack(rpos, rvel, rdir, rfac, rage, 1);
		}

		for (int si = 0; si < S; ++si) {
			const int bidx = cache_stride ? ((cs_par >= 0) ? (cs_par + si * cs_step) : si) : sidx[si];
			if (unsigned(bidx) >= unsigned(total_ships)) throw Invalid{};
			if (use_cache && !g_pilot_cache[bidx].valid) continue;
			const int in_fl = cache_stride ? 0 : sflags[si];
			const bool cs_rb = cache_stride && ((g_pilot_cache[bidx].flags & 128) != 0);
			const int fl = use_cache ? ((g_pilot_cache[bidx].flags & 127) | ((cache_stride ? (cs_rb ? 128 : 0) : (in_fl & 128)))) : in_fl;
			const bool emcon = (fl & 1) != 0;
			const bool move_slash = (fl & 2) != 0;
			const bool coast_block = (fl & 4) != 0;
			const bool urgent_torp = (fl & 8) != 0;
			const bool juice = (fl & 16) != 0;
			const bool has_shooter = (fl & 32) != 0;
			const bool gun_mode_ok = (fl & 64) != 0; // true if gun_face != 0
			const bool want_readback = (fl & 128) != 0;

			const Vec pos = use_pose ? g_fleet_pose[bidx].pos : spos[si];
			const Vec vel = use_pose ? g_fleet_pose[bidx].vel : svel[si];
			const Mat3 basis = use_pose
				? Mat3{g_fleet_pose[bidx].bx, g_fleet_pose[bidx].by, g_fleet_pose[bidx].bz}
				: Mat3{sbx[si], sby[si], sbz[si]};
			const Vec fwd{-basis.z.x, -basis.z.y, -basis.z.z};
			if (use_cache && (cache_stride ? (g_pilot_cache[bidx].dirty_gen != g_pilot_sync_gen) : ((in_fl & 256) != 0))) {
				g_pilot_cache[bidx].mpos = g_pilot_cache[bidx].mpos + g_pilot_cache[bidx].mvel * cache_dt;
			}
			const Vec tpos = use_cache ? g_pilot_cache[bidx].mpos : mpos[si];
			const Vec tvel = use_cache ? g_pilot_cache[bidx].mvel : mvel[si];
			const Vec gun_face = use_cache ? g_pilot_cache[bidx].gface : gface[si];
			const Vec want_up = use_cache ? g_pilot_cache[bidx].wup : wup[si];
			const Vec av = use_cache ? (bidx < int(g_pilot_avoid.size()) ? g_pilot_avoid[bidx] : Vec{0, 0, 0}) : avoid[si];

			const float *p = use_cache ? g_pilot_cache[bidx].sp : (sp.bytes ? reinterpret_cast<const float *>(sp.bytes) + si * 18 : nullptr);
			const double amax = p[0];
			const double stealth_amax = p[1];
			const double flip_t = p[2];
			const double rcs_a = std::max(double(p[3]), 0.01);
			const double move_spd = p[4];
			const double move_urg = p[5];
			const double fire_commit = p[6];
			const double jink_amp = p[7];
			const double size_scale = p[8];
			const double ship_len = p[9];
			const double shooter_dist = p[10];
			const double rail_phase = p[11];
			const double def_max_g = p[12];
			const double g_limit = p[13];
			const double react_t = p[14];
			const double half_beam = p[15];
			const double radius = p[16];
			const int incoming = cache_stride ? (bidx < int(g_pdc_ships.size()) ? g_pdc_ships[bidx].incoming : 0) : (use_cache ? (in_fl >> 9) : int(p[17]));

			Vec ctl_up = basis.y, ctl_face = fwd, ctl_rcs{0, 0, 0};
			bool ctl_steer = true;
			double ctl_burn_g = 0.0;

			// 1. Flight execution (exact mirror of Pilot.*_cached)
			if (emcon) {
				Vec r = tpos - pos;
				double d = vlen(r);
				Vec dir = r * float(1.0 / std::max(d, 1.0));
				Vec vrel = vel - tvel;
				double closing = vrel.dot(dir);
				double want_spd = std::clamp(d * 0.04, 180.0, move_spd);
				Vec dv = dir * float(want_spd) - vrel + av;
				ctl_up = (want_up.squared() > 1e-4) ? want_up : basis.y;
				double dvl_thr = std::max(220.0, rcs_a * 20.0);
				double dvl2 = dv.squared();
				bool need_drive = (closing < 120.0) || (dvl2 > dvl_thr * dvl_thr);
				if (need_drive && stealth_amax > 0.1 && dvl2 > 1e-8) {
					double dvl = std::sqrt(dvl2);
					Vec burn_dir = dv * float(1.0 / dvl);
					double align = fwd.dot(burn_dir);
					ctl_steer = true;
					ctl_face = burn_dir;
					if (align > 0.98) ctl_burn_g = std::min(stealth_amax, dvl * 0.6) * INV_G;
					else if (align > 0.92) ctl_burn_g = std::min(stealth_amax, dvl * 0.6) * (0.25 * INV_G);
					else ctl_burn_g = 0.0;
					Vec perp = dv - fwd * dv.dot(fwd);
					ctl_rcs = vlimit(basis.mul_t(perp * float(1.0 / rcs_a)), 0.6);
				} else {
					ctl_burn_g = 0.0;
					ctl_rcs = vlimit(basis.mul_t(dv * float(1.0 / (rcs_a * 1.4))), 0.55);
					ctl_steer = true;
					ctl_face = gun_mode_ok ? gun_face : dir;
				}
			} else if (move_slash) {
				Vec r_pass = tpos - pos;
				double d_pass = vlen(r_pass);
				Vec vrel = vel - tvel;
				Vec v_des = r_pass * float(move_spd / std::max(d_pass, 1.0));
				Vec dv = v_des - vrel + av;
				double coast_thr = move_spd * 0.45;
				if (gun_mode_ok && double(fwd.dot(gun_face)) > 0.91308894 && dv.squared() < coast_thr * coast_thr) {
					burn_toward(basis, fwd, vlimit(dv, rcs_a * 2.2), 0.0, rcs_a, gun_face, want_up,
						ctl_up, ctl_face, ctl_steer, ctl_burn_g, ctl_rcs);
					ctl_face = gun_face;
					ctl_steer = true;
				} else {
					burn_toward(basis, fwd, dv, amax, rcs_a, gun_face, want_up,
						ctl_up, ctl_face, ctl_steer, ctl_burn_g, ctl_rcs);
				}
			} else {
				double aim_cone = 0.65 + (1.05 - 0.65) * fire_commit;
				double urg_thr = 0.85 + (0.96 - 0.85) * fire_commit;
				bool gun_mode = false;
				if (gun_mode_ok) {
					if (move_urg < urg_thr) {
						gun_mode = true;
					} else {
						double ang = std::atan2(vlen(vcross(fwd, gun_face)), double(fwd.dot(gun_face)));
						gun_mode = ang < aim_cone;
					}
				}
				if (gun_mode) {
					Vec r = tpos - pos;
					double rl = vlen(r);
					Vec v_des = (rl > 1e-4) ? r * float(std::min(move_spd, rl * 0.025) / rl) : Vec{0, 0, 0};
					Vec dv = (v_des - (vel - tvel)) + av;
					burn_toward(basis, fwd, vlimit(dv, rcs_a * 2.0), 0.0, rcs_a, gun_face, want_up,
						ctl_up, ctl_face, ctl_steer, ctl_burn_g, ctl_rcs);
					ctl_face = gun_face;
					ctl_steer = true;
				} else {
					// fly_to_cached with arrive_r = 360.0
					constexpr double ARRIVE_R = 360.0;
					Vec r = tpos - pos;
					double d = vlen(r);
					Vec vrel = vel - tvel;
					double speed = vlen(vrel);
					double stop_d = std::max(d - ARRIVE_R, 0.0) - speed * flip_t * 0.55;
					double want = (amax > 0.1 && stop_d > 0.0) ? std::min(move_spd, std::sqrt(2.0 * amax * 0.62 * stop_d)) : 0.0;
					Vec v_des = (d > ARRIVE_R * 0.5) ? r * float(want / std::max(d, 1.0)) : Vec{0, 0, 0};
					Vec dv = v_des - vrel + av;
					burn_toward(basis, fwd, dv, amax, rcs_a, gun_face, want_up,
						ctl_up, ctl_face, ctl_steer, ctl_burn_g, ctl_rcs);
				}
			}

			// 2. Coast-only turrets
			if (coast_block) ctl_burn_g = 0.0;

			// 3. Neural phase-locked 3D evasive jinking & Epstein burn modulation
			if (!emcon && ((has_shooter && shooter_dist <= 52000.0) || incoming > 0)) {
				double amp = jink_amp * size_scale;
				if (gun_mode_ok && double(fwd.dot(gun_face)) > 0.9982005) amp *= 0.35;
				if (amp >= 0.05) {
					Vec jink = (use_cache ? g_pilot_cache[bidx].jloc : jloc[si]) * float(amp);
					if (ship_len < 220.0 && has_shooter && shooter_dist < 46000.0) {
						jink.z = float(std::sin(rail_phase * 1.618) * 0.42 * amp);
					}
					ctl_rcs = vlimit(ctl_rcs + jink, 1.0);
					if (ctl_burn_g > 0.35 && ship_len < 220.0 && has_shooter && shooter_dist < 46000.0) {
						double pulse = 1.0 + 0.42 * std::cos(rail_phase) * amp;
						ctl_burn_g = std::clamp(ctl_burn_g * pulse, 0.0, def_max_g);
					}
				} else if (has_shooter && shooter_dist <= 48000.0 && ctl_burn_g > 0.6) {
					double cap_pulse = 1.0 + 0.35 * std::sin(rail_phase * 1.37);
					ctl_burn_g = std::clamp(ctl_burn_g * cap_pulse, 0.0, def_max_g);
				}
			}

			// 4. Reactive incoming-railgun evasion (in-place without leaving C++!)
			if (!emcon && R > 0) {
				const int fac = use_cache ? g_pilot_cache[bidx].fac : sfac[si];
				const double surge_g = std::min(def_max_g, std::max(g_limit, juice ? 7.0 : 3.2));
				const double bound = std::max(half_beam, radius) * 1.35 + 63.0;
				const double max_a_avail = std::min(surge_g * G, amax) + rcs_a;
				Vec a_plan = fwd * float(std::min(ctl_burn_g * G, amax));
				if (ctl_rcs.x != 0.0f || ctl_rcs.y != 0.0f || ctl_rcs.z != 0.0f) {
					a_plan = a_plan + basis.mul(vlimit(ctl_rcs, 1.0)) * float(rcs_a);
				}
				int cand_idx[4];
				double cand_tca[4], cand_pr[4];
				Vec cand_rv[4];
				int n_cand = 0;
				bool plan_hit = false;
				double worst_tca = 6.5;
				Vec worst_esc{0, 0, 0}, worst_rv_dir{0, 0, -1};
				auto eval_rail_cand = [&](int k, Vec rv_dir) {
					if (rfac[k] == fac || double(rage[k]) < react_t) return;
					Vec rp = rpos[k], rv = rvel[k];
					Vec d0 = pos - rp, dv = vel - rv;
					double dv2 = dv.squared();
					if (dv2 < 100.0) return;
					double tca = -double(d0.dot(dv)) / dv2;
					if (tca < 0.08 || tca > 6.0) return;
					double ht2 = 0.5 * tca * tca;
					Vec base_miss = (pos + vel * float(tca)) - (rp + rv * float(tca));
					Vec base_perp = base_miss - rv_dir * base_miss.dot(rv_dir);
					double d2 = base_perp.squared();
					double reach = bound + max_a_avail * ht2;
					if (d2 > reach * reach) return;
					double fd = fwd.dot(rv_dir);
					double sin_a = std::sqrt(std::max(0.0, 1.0 - fd * fd));
					double proj_r = (half_beam + (radius - half_beam) * sin_a) * 1.35 + 32.0;
					double max_reach = proj_r + max_a_avail * ht2 + 30.0;
					if (d2 > max_reach * max_reach) return;
					Vec p_miss = base_miss + a_plan * float(ht2);
					Vec p_perp = p_miss - rv_dir * p_miss.dot(rv_dir);
					double p_perp2 = p_perp.squared();
					if (p_perp2 < proj_r * proj_r) {
						plan_hit = true;
						if (tca < worst_tca) {
							worst_tca = tca;
							worst_rv_dir = rv_dir;
							if (p_perp2 > 9.0) worst_esc = p_perp * float(1.0 / std::sqrt(p_perp2));
							else {
								Vec ref = std::abs(rv_dir.dot(basis.y)) < 0.85f ? basis.y : basis.x;
								Vec side = vnorm(vcross(rv_dir, ref));
								worst_esc = side * (((ruid[k] ^ bidx) & 1) == 0 ? 1.0f : -1.0f);
							}
						}
					}
					if (n_cand < 4) {
						cand_idx[n_cand] = k; cand_tca[n_cand] = tca; cand_pr[n_cand] = proj_r; cand_rv[n_cand] = rv_dir;
						++n_cand;
					}
				};
				if (use_rail_pkt && (fac == 0 || fac == 1)) {
					const PilotRailPacket &pkt = rail_pkt[fac];
#if FLEET_HAVE_X86_AVX2
					if (simd_lvl >= 2 && int(pkt.id.size()) >= 8) {
						pilot_rail_filter_avx512(pkt, pos, vel, react_t, bound, max_a_avail, rail_surv);
						for (int idx : rail_surv) {
							eval_rail_cand(pkt.id[idx], Vec{pkt.dx[idx], pkt.dy[idx], pkt.dz[idx]});
						}
					} else if (simd_lvl == 1 && int(pkt.id.size()) >= 4) {
						pilot_rail_filter_avx2(pkt, pos, vel, react_t, bound, max_a_avail, rail_surv);
						for (int idx : rail_surv) {
							eval_rail_cand(pkt.id[idx], Vec{pkt.dx[idx], pkt.dy[idx], pkt.dz[idx]});
						}
					} else
#endif
					{
						const int np = int(pkt.id.size());
						for (int idx = 0; idx < np; ++idx) {
							eval_rail_cand(pkt.id[idx], Vec{pkt.dx[idx], pkt.dy[idx], pkt.dz[idx]});
						}
					}
				} else {
					for (int k = 0; k < R; ++k) {
						if (rfac[k] == fac || double(rage[k]) < react_t) continue;
						eval_rail_cand(k, (k < rdir.n) ? rdir[k] : vnorm(rvel[k]));
					}
				}
				if (plan_hit) {
					double best_g = 0.0, best_min_ratio = -1.0;
					Vec best_rcs_dir = worst_esc;
					const double cands_g[4] = {0.0, surge_g, surge_g * 0.45, surge_g * 0.75};
					for (int ci = 0; ci < 4; ++ci) {
						double cg = cands_g[ci];
						Vec a_main = fwd * float(std::min(cg * G, amax));
						double min_ratio = 1e30;
						Vec tight_esc = worst_esc;
						for (int j = 0; j < n_cand; ++j) {
							int sk = cand_idx[j];
							double stca = cand_tca[j], spr = cand_pr[j];
							Vec srv = cand_rv[j];
							double ht2 = 0.5 * stca * stca;
							Vec miss = (pos + vel * float(stca) + a_main * float(ht2)) - (rpos[sk] + rvel[sk] * float(stca));
							Vec perp = miss - srv * miss.dot(srv);
							double plen = vlen(perp);
							double ratio = (plen + rcs_a * ht2) / spr;
							if (ratio < min_ratio) {
								min_ratio = ratio;
								if (plen > 3.0) tight_esc = perp * float(1.0 / plen);
								else {
									Vec ref = std::abs(srv.dot(basis.y)) < 0.85f ? basis.y : basis.x;
									Vec side = vnorm(vcross(srv, ref));
									tight_esc = side * (((ruid[sk] ^ bidx) & 1) == 0 ? 1.0f : -1.0f);
								}
							}
						}
						if (min_ratio > best_min_ratio) {
							best_min_ratio = min_ratio; best_g = cg; best_rcs_dir = tight_esc;
						}
					}
					ctl_burn_g = best_g;
					ctl_rcs = vnorm(basis.mul_t(best_rcs_dir));
					if (best_min_ratio < 1.15) {
						if (!urgent_torp && amax > 10.0 && worst_tca > 0.45) {
							Vec fwd_perp = fwd - worst_rv_dir * fwd.dot(worst_rv_dir);
							Vec esc = best_rcs_dir;
							if (fwd_perp.squared() > 0.01 && fwd_perp.dot(esc) < 0.0f && best_min_ratio < 0.55) {
								esc = vnorm(fwd_perp);
							}
							ctl_face = vnorm(fwd * 0.25f + esc * 0.97f);
							ctl_steer = true;
						}
					} else if (best_g > 0.5 && !urgent_torp) {
						ctl_face = fwd;
						ctl_steer = true;
					}
				}
			}

			auto &cs = g_ship_ctl[bidx];
			cs.face = ctl_face;
			cs.up = ctl_up;
			cs.rcs = ctl_rcs;
			cs.burn_g = float(ctl_burn_g);
			cs.ctl_dt = cache_dt;
			cs.ctl_gen++;
			cs.steer = ctl_steer;
			cs.valid = true;

			if (want_readback) {
				emitted.push_back(float(cache_stride ? bidx : si));
				emitted.push_back(float(ctl_burn_g));
				emitted.push_back(ctl_steer ? 1.0f : 0.0f);
				emitted.push_back(ctl_face.x); emitted.push_back(ctl_face.y); emitted.push_back(ctl_face.z);
				emitted.push_back(ctl_up.x); emitted.push_back(ctl_up.y); emitted.push_back(ctl_up.z);
				emitted.push_back(ctl_rcs.x); emitted.push_back(ctl_rcs.y); emitted.push_back(ctl_rcs.z);
			}
		}

		if (!emitted.empty()) {
			float *dest = alloc_f32(result, int64_t(emitted.size()));
			std::memcpy(dest, emitted.data(), sizeof(float) * emitted.size());
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

static inline bool pdc_ship_boxes_clear(const PdcShipState &sh, Vec from, Vec dir, double reach, float pad) {
	double seg_r = std::min(reach, double(sh.rad) * 2.0);
	if (!slab_aabb(from, dir, seg_r, sh.dlo, sh.dhi, 0.0f)) return true;
	const size_t nb = sh.box_lo.size();
	for (size_t b = 0; b < nb; ++b) {
		if (slab_aabb(from, dir, seg_r, sh.box_lo[b], sh.box_hi[b], pad)) return false;
	}
	return true;
}

static inline float pdc_next_retarget(PdcMountState &m) {
	m.retarget_rng = (int32_t)((uint32_t(m.retarget_rng) * 1103515245u + 12345u) & 0x7fffffffu);
	return 0.15f + float(m.retarget_rng & 1023) * (0.1f / 1023.0f);
}

void pdc_init(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto sh_rad = a.floats();
		auto sh_dlo = a.vectors(), sh_dhi = a.vectors();
		auto sh_att = a.ints(), sh_boff = a.ints(), sh_bcnt = a.ints();
		auto box_lo = a.vectors(), box_hi = a.vectors();
		auto m_ship = a.ints(), m_midx = a.ints();
		auto m_pos = a.vectors(), m_norm = a.vectors(), m_stow = a.vectors(), m_piv = a.vectors();
		auto m_flts = a.floats(); // 4 per mount: barrel, tech_spread, retarget, eff
		auto m_ints = a.ints();   // 2 per mount: ammo, retarget_rng
		const int S = sh_rad.n, M = m_ship.n;
		if (a.remaining || sh_dlo.n != S || sh_dhi.n != S || sh_att.n != S ||
				sh_boff.n != S || sh_bcnt.n != S || box_lo.n != box_hi.n ||
				m_midx.n != M || m_pos.n != M || m_norm.n != M || m_stow.n != M ||
				m_piv.n != M || m_flts.n != M * 4 || m_ints.n != M * 2) throw Invalid{};

		g_pilot_cache.clear();
		g_pilot_avoid.clear();
		g_ship_ctl.clear();
		g_av_h_key.clear();
		g_av_h_head.clear();
		g_av_h_next.clear();
		g_av_hash_m = -1;
		g_av_hash_pose_n = -1;
		g_av_hash_tick = 0;
		g_fleet_pose_valid = false;
		g_pm_pose_valid = false;
		g_cls_chunks.clear();
		g_cls_meshes.clear();
		g_cls_hull_tris.clear();
		g_cls_solids.clear();
		g_pre_cands.clear();
		g_pdc_ships.clear();
		g_pdc_ships.resize(S);
		for (int i = 0; i < S; ++i) {
			auto &sh = g_pdc_ships[i];
			sh.threat_timer = float((i * 7) % 16) * (0.25f / 16.0f);
			sh.rad = sh_rad[i];
			sh.dlo = sh_dlo[i];
			sh.dhi = sh_dhi[i];
			sh.attached_mask = sh_att[i];
			sh.full_mask = -1;
			int off = sh_boff[i], cnt = sh_bcnt[i];
			if (off < 0 || cnt < 0 || int64_t(off) + int64_t(cnt) > int64_t(box_lo.n)) throw Invalid{};
			sh.box_lo.resize(cnt);
			sh.box_hi.resize(cnt);
			for (int b = 0; b < cnt; ++b) {
				sh.box_lo[b] = box_lo[off + b];
				sh.box_hi[b] = box_hi[off + b];
			}
			sh.m_off = 0;
			sh.m_cnt = 0;
		}
		g_pdc_mounts.clear();
		g_pdc_mounts.resize(M);
		for (int i = 0; i < M; ++i) {
			int si = m_ship[i];
			if (unsigned(si) >= unsigned(S)) throw Invalid{};
			auto &sh = g_pdc_ships[si];
			if (sh.m_cnt == 0) sh.m_off = i;
			sh.m_cnt++;
			auto &m = g_pdc_mounts[i];
			m.ship_idx = si;
			m.mount_idx = m_midx[i];
			m.mount_pos = m_pos[i];
			m.normal = m_norm[i];
			m.stow = m_stow[i];
			m.aim_local = m.stow;
			m.last_posed = m.stow;
			m.pivot = m_piv[i];
			m.barrel = m_flts[i * 4 + 0];
			m.tech_spread = m_flts[i * 4 + 1];
			m.retarget = m_flts[i * 4 + 2];
			m.eff = m_flts[i * 4 + 3];
			m.ammo = m_ints[i * 2 + 0];
			m.retarget_rng = m_ints[i * 2 + 1];
			m.parked = true;
		}
		int32_t *dest = resize_result(result, 1);
		dest[0] = M;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_update_ship(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		int si = a.count();
		int attached = a.count();
		double rad = a.scalar();
		Vec dlo = a.vector(), dhi = a.vector();
		auto blo = a.vectors(), bhi = a.vectors();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size() || blo.n != bhi.n) throw Invalid{};
		auto &sh = g_pdc_ships[si];
		if (sh.attached_mask != attached) {
			sh.use_custom_bvh = false;
			sh.custom_bvh.valid = false;
		}
		sh.attached_mask = attached;
		sh.rad = float(rad);
		sh.dlo = dlo;
		sh.dhi = dhi;
		sh.box_lo.resize(blo.n);
		sh.box_hi.resize(bhi.n);
		for (int b = 0; b < blo.n; ++b) {
			sh.box_lo[b] = blo[b];
			sh.box_hi[b] = bhi[b];
		}
		sh.pdc_idle = false;
		int32_t *dest = resize_result(result, 1);
		dest[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_sync_mounts(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto mids = a.ints();
		auto effs = a.floats();
		auto ammos = a.ints();
		if (a.remaining || effs.n != mids.n || ammos.n != mids.n) throw Invalid{};
		for (int k = 0; k < mids.n; ++k) {
			int mi = mids[k];
			if (unsigned(mi) >= g_pdc_mounts.size()) continue;
			auto &m = g_pdc_mounts[mi];
			float e = effs[k];
			if (e < 0.0f) {
				m.detached = true;
				m.eff = 0.0f;
				m.firing = false;
				m.target_torp_uid = -1;
				m.target_ship_idx = -1;
				m.claimed_uid = -1;
			} else {
				m.eff = e;
			}
			if (ammos[k] >= 0) m.ammo = ammos[k];
		}
		int32_t *dest = resize_result(result, 1);
		dest[0] = mids.n;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_resolve_tri(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto mids = a.ints(), ok_flags = a.ints();
		double now = a.scalar();
		if (a.remaining || ok_flags.n != mids.n) throw Invalid{};
		for (int k = 0; k < mids.n; ++k) {
			int mi = mids[k];
			if (unsigned(mi) >= g_pdc_mounts.size()) continue;
			auto &m = g_pdc_mounts[mi];
			const auto &sh = g_pdc_ships[m.ship_idx];
			bool ok = ok_flags[k] != 0;
			m.lc_dir = m.aim_local;
			m.lc_reach = m.cached_dist;
			m.lc_mask = sh.attached_mask;
			m.lc_ok = ok;
			if (!ok) {
				if (m.cd < 0.0f) m.cd = 0.0f;
				if (m.retarget > 0.05f) m.retarget = 0.05f;
				m.masked_id = (m.target_torp_uid >= 0) ? m.target_torp_uid :
					((m.target_ship_idx >= 0) ? -(m.target_ship_idx + 1) : 0);
				m.masked_until = now + 0.5;
				m.firing = false;
				if (m.target_torp_uid >= 0) m.claimed_uid = -1;
			} else {
				m.firing = true;
			}
		}
		int32_t *dest = resize_result(result, 1);
		dest[0] = mids.n;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_step_fleet(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const double dt = a.scalar(), now = a.scalar();
		auto sh_pos = a.vectors(), sh_vel = a.vectors(), sh_acc = a.vectors(), sh_aim = a.vectors();
		auto sh_bx = a.vectors(), sh_by = a.vectors(), sh_bz = a.vectors();
		auto sh_fac = a.ints(), sh_prot = a.ints(), sh_flags = a.ints();
		auto sh_sc = a.floats(); // 5 per ship: sq, ally_scale, spread_pen, vip, hull_rad
		auto tp_pos = a.vectors(), tp_vel = a.vectors(), tp_acc = a.vectors();
		auto tp_fac = a.ints(), tp_tgt = a.ints(), tp_uid = a.ints();
		auto tp_nc0 = a.ints(), tp_nc1 = a.ints();
		auto s0_pos = a.vectors(), s0_vel = a.vectors();
		auto s0_rad = a.floats();
		auto s0_bidx = a.ints();
		auto s1_pos = a.vectors(), s1_vel = a.vectors();
		auto s1_rad = a.floats();
		auto s1_bidx = a.ints();
		const double max_rad = a.scalar(), max_spd = a.scalar(), threat_period = a.scalar();
		const int parity = (a.remaining > 0) ? a.signed_int() : -1;
		const int stride = (a.remaining > 0) ? a.count() : (parity >= 0 ? 2 : 1);
		if (stride < 1 || stride > 16 || parity < -1 || parity >= stride) throw Invalid{};

		const int S = sh_pos.n, T = tp_pos.n;
		const bool use_pose = (sh_bx.n == 0) && g_fleet_pose_valid && int(g_fleet_pose.size()) == S;
		if (a.remaining || size_t(S) != g_pdc_ships.size() ||
				sh_vel.n != S ||
				(!use_pose && (sh_acc.n != S || sh_aim.n != S || sh_bx.n != S || sh_by.n != S || sh_bz.n != S)) ||
				sh_fac.n != S || sh_prot.n != S || sh_flags.n != S || int64_t(sh_sc.n) != int64_t(S) * 5 ||
				tp_vel.n != T || tp_acc.n != T || tp_fac.n != T || tp_tgt.n != T ||
				tp_uid.n != T || tp_nc0.n != T || tp_nc1.n != T ||
				s0_vel.n != s0_pos.n || s0_rad.n != s0_pos.n || s0_bidx.n != s0_pos.n ||
				s1_vel.n != s1_pos.n || s1_rad.n != s1_pos.n || s1_bidx.n != s1_pos.n) throw Invalid{};

		// Build fast open-addressing hash map: tp_uid -> ti (0..T-1)
		int64_t hcap64 = 64;
		while (hcap64 < int64_t(T) * 2) hcap64 <<= 1;
		if (hcap64 > (1LL << 26)) throw Invalid{};
		const int hcap = int(hcap64);
		int hmask = hcap - 1;
		static std::vector<int32_t> tp_hkey, tp_hval;
		tp_hkey.assign(hcap, -1);
		tp_hval.assign(hcap, -1);
		for (int ti = 0; ti < T; ++ti) {
			int32_t uid = tp_uid[ti];
			int h = (uid * 2654435761u) & hmask;
			while (tp_hkey[h] != -1) h = (h + 1) & hmask;
			tp_hkey[h] = uid;
			tp_hval[h] = ti;
		}
		auto find_torp = [&](int32_t uid) -> int {
			if (uid < 0 || T == 0) return -1;
			int h = (uid * 2654435761u) & hmask;
			while (tp_hkey[h] != -1) {
				if (tp_hkey[h] == uid) return tp_hval[h];
				h = (h + 1) & hmask;
			}
			return -1;
		};

		// Mutable local copy of network torpedo claim counts so mounts in same tick spread cleanly
		static std::vector<int32_t> nc0, nc1;
		nc0.resize(T); nc1.resize(T);
		for (int ti = 0; ti < T; ++ti) { nc0[ti] = tp_nc0[ti]; nc1[ti] = tp_nc1[ti]; }

		static std::vector<float> out_threats, out_shots, out_poses, out_tri, out_claims, out_rev, out_empty;
		out_threats.clear(); out_shots.clear(); out_poses.clear();
		out_tri.clear(); out_claims.clear(); out_rev.clear(); out_empty.clear();

		constexpr double ARC_COS = -0.2;
		constexpr double TRAVERSE = 3.2;
		constexpr double INTERVAL = 0.05;
		constexpr double MUZZLE = 1500.0;
		constexpr double RANGE_TORP_SQ = 6000.0 * 6000.0;
		constexpr double RANGE_TORP_ACQ_SQ = (6000.0 * 1.3) * (6000.0 * 1.3);
		constexpr double RANGE_SHIP = 3500.0;
		constexpr double RANGE_SHIP_SQ = 3500.0 * 3500.0;
		constexpr double ALIGN_TORP = 0.99955;
		constexpr double ALIGN_HULL = 0.9985;
		constexpr double SPREAD = 0.0022;

		int32_t n_threat_ships = 0;
		const int simd_lvl = flip_simd_level();
		static thread_local std::vector<ScreenBlock16> pdc_s0_blk, pdc_s1_blk;
		const bool pdc_s0_ok = (s0_pos.n >= 32) && build_screen16(pdc_s0_blk, s0_pos.n, [&](int idx) { return s0_pos[idx]; });
		const bool pdc_s1_ok = (s1_pos.n >= 32) && build_screen16(pdc_s1_blk, s1_pos.n, [&](int idx) { return s1_pos[idx]; });

		const int si_start = (parity >= 0) ? parity : 0;
		const int si_step = (parity >= 0) ? stride : 1;
		for (int si = si_start; si < S; si += si_step) {
			const int sfl = sh_flags[si];
			if ((sfl & 1) == 0) continue; // not alive
			auto &sh = g_pdc_ships[si];
			const bool is_out = (sfl & 2) != 0;
			const bool pdc_off = (sfl & 4) != 0;
			const bool use_net = (sfl & 8) != 0;
			const bool lod_near = (sfl & 16) != 0;
			const bool skip_pdc = (sfl & 64) != 0;
			bool need_th = (sfl & 128) != 0;
			if ((sfl & 1024) != 0) {
				sh.threat_timer -= float(dt);
				if (sh.threat_timer <= 0.0f) {
					sh.threat_timer += float(threat_period);
					need_th = true;
				}
			}

			const int fid = sh_fac[si];
			const Vec spos = use_pose ? g_fleet_pose[si].pos : sh_pos[si];
			const Vec svel = use_pose ? g_fleet_pose[si].vel : sh_vel[si];
			const Mat3 gb = use_pose
				? Mat3{g_fleet_pose[si].bx, g_fleet_pose[si].by, g_fleet_pose[si].bz}
				: Mat3{sh_bx[si], sh_by[si], sh_bz[si]};
			const double sq = sh_sc[si * 5 + 0];
			const double ally_scale = sh_sc[si * 5 + 1];
			const double spread_pen = sh_sc[si * 5 + 2];

			// --- Phase A: Threat & close-enemy scan (when timer fired) ---
			if (need_th) {
				++n_threat_ships;
				sh.threats.clear();
				sh.close_enemies.clear();
				int incoming = 0;
				const int prot_bi = sh_prot[si];
				for (int ti = 0; ti < T; ++ti) {
					if (tp_fac[ti] == fid) continue;
					Vec tpos = tp_pos[ti];
					Vec rel = tpos - spos;
					double d2 = rel.squared();
					int tgt_i = tp_tgt[ti];
					bool aimed = (tgt_i == si);
					if (d2 > 64000000.0) {
						if (aimed && d2 < 3600000000.0) ++incoming;
						continue;
					}
					double d = std::sqrt(d2);
					if (aimed) ++incoming;
					Vec tvel = tp_vel[ti];
					double pri = 1e30;
					if (aimed) {
						double closing = -double((tvel - svel).dot(rel)) / std::max(d, 1.0);
						pri = d / std::max(closing, 100.0);
						if (use_net && d < 2500.0) pri *= 0.85;
					} else if (tgt_i >= 0 && tgt_i < S && (sh_flags[tgt_i] & 2) == 0 && sh_fac[tgt_i] == fid) {
						const Vec vpos = use_pose ? g_fleet_pose[tgt_i].pos : sh_pos[tgt_i];
						const Vec vvel = use_pose ? g_fleet_pose[tgt_i].vel : sh_vel[tgt_i];
						Vec vrel = tpos - vpos;
						double vd = vlen(vrel);
						double vclosing = -double((tvel - vvel).dot(vrel)) / std::max(vd, 1.0);
						if (vclosing <= 0.0) {
							double sclosing = -double((tvel - svel).dot(rel)) / std::max(d, 1.0);
							if (sclosing > 0.0) pri = (d / std::max(sclosing, 100.0)) * 2.2;
						} else {
							double tgo_v = vd / std::max(vclosing, 100.0);
							double factor = (tgt_i == prot_bi) ? 1.08 : 1.8;
							if (use_net) {
								double net_factor = ally_scale / double(sh_sc[tgt_i * 5 + 3]);
								if (vd > 2200.0) net_factor *= 0.90;
								factor = std::min(factor, net_factor);
							}
							pri = tgo_v * factor;
						}
					} else {
						double sclosing = -double((tvel - svel).dot(rel)) / std::max(d, 1.0);
						if (sclosing > 0.0) pri = (d / std::max(sclosing, 100.0)) * 2.0;
					}
					if (pri < 1e29) sh.threats.push_back({float(pri), ti, tp_uid[ti], 0});
				}
				if (sh.threats.size() > 1) {
					std::stable_sort(sh.threats.begin(), sh.threats.end(),
						[](const PdcThreat &x, const PdcThreat &y) { return x.pri < y.pri; });
				}
				sh.incoming = incoming;

				static std::vector<int32_t> close_seen_idx;
				close_seen_idx.clear();
				if (pdc_off && sh.m_cnt > 0) {
					const auto &epos = (fid == 0) ? s1_pos : s0_pos;
					const auto &evel = (fid == 0) ? s1_vel : s0_vel;
					const auto &erad = (fid == 0) ? s1_rad : s0_rad;
					const auto &ebid = (fid == 0) ? s1_bidx : s0_bidx;
					double reach = RANGE_SHIP + double(sh_sc[si * 5 + 4]) + 50.0;
					double broad_r = reach + max_rad * 0.5 + (max_spd + vlen(svel)) * threat_period * 1.2 + 250.0;
					double broad_r2 = broad_r * broad_r;
					const auto &eblk = (fid == 0) ? pdc_s1_blk : pdc_s0_blk;
					const bool eblk_ok = (fid == 0) ? pdc_s1_ok : pdc_s0_ok;
					auto test_enemy = [&](int ei) {
						double d2 = (epos[ei] - spos).squared();
						if (d2 >= broad_r2) return;
						double base_r = reach + double(erad[ei]) * 0.5;
						Vec dv = evel[ei] - svel;
						double r_hi = base_r + (std::abs(dv.x) + std::abs(dv.y) + std::abs(dv.z)) * threat_period;
						if (d2 >= r_hi * r_hi) return;
						double r = base_r + vlen(dv) * threat_period;
						if (d2 < r * r) {
							close_seen_idx.push_back(ei);
							sh.close_enemies.push_back(ebid[ei]);
						}
					};
					bool use_simd_pdc = eblk_ok && std::isfinite(spos.x) && std::isfinite(spos.y) && std::isfinite(spos.z)
						&& std::isfinite(broad_r2) && broad_r2 <= double(std::numeric_limits<float>::max());
					if (use_simd_pdc) {
						const float cap_f = float(broad_r2);
						uint32_t m0 = screen16_mask_le(eblk[0], spos, cap_f, simd_lvl);
						if (__builtin_popcount(m0) < 8) {
							while (m0) {
								const int lane = __builtin_ctz(m0);
								m0 &= m0 - 1;
								test_enemy(lane);
							}
							const size_t nblk = eblk.size();
							for (size_t bi = 1; bi < nblk; ++bi) {
								uint32_t m = screen16_mask_le(eblk[bi], spos, cap_f, simd_lvl);
								const int base = int(bi) << 4;
								while (m) {
									const int lane = __builtin_ctz(m);
									m &= m - 1;
									test_enemy(base + lane);
								}
							}
						} else {
							for (int ei = 0; ei < epos.n; ++ei) test_enemy(ei);
						}
					} else {
						for (int ei = 0; ei < epos.n; ++ei) test_enemy(ei);
					}
				}
				out_threats.push_back(float(si));
				out_threats.push_back(float(incoming));
				out_threats.push_back(float(sh.threats.size()));
				for (const auto &th : sh.threats) {
					out_threats.push_back(float(th.ti));
					out_threats.push_back(th.pri);
				}
				out_threats.push_back(float(close_seen_idx.size()));
				for (int32_t ei : close_seen_idx) out_threats.push_back(float(ei));
			} else if (!sh.threats.empty()) {
				// Refresh cached threat indices `ti` from uids in O(nt)
				size_t w = 0;
				for (size_t k = 0; k < sh.threats.size(); ++k) {
					int ti = find_torp(sh.threats[k].uid);
					if (ti >= 0) {
						sh.threats[w] = sh.threats[k];
						sh.threats[w].ti = ti;
						++w;
					}
				}
				sh.threats.resize(w);
			}

			// --- Phase B: PDC mount stepping ---
			if (skip_pdc || sh.m_cnt == 0) continue;
			const bool has_threats = !sh.threats.empty();
			const bool has_close = pdc_off && !sh.close_enemies.empty();
			const bool no_targets = !has_threats && !has_close;
			if (sh.pdc_idle && no_targets) continue;

			bool all_idle = true;
			bool ship_revealed = false;
			auto &net_cnt = (fid == 0) ? nc0 : nc1;

			for (int mi = sh.m_off; mi < sh.m_off + sh.m_cnt; ++mi) {
				auto &m = g_pdc_mounts[mi];
				if (m.detached) continue;

				if (m.parked && !is_out && m.eff > 0.0f) {
					float rem = m.retarget - float(dt);
					if (rem > 0.0f || no_targets) {
						m.retarget = (rem > 0.0f) ? rem : pdc_next_retarget(m);
						m.cd = std::max(m.cd - float(dt), 0.0f);
						if (m.cd > 0.0f) all_idle = false;
						continue;
					}
				}

				bool was_firing = m.firing;
				m.firing = false;
				if (m.eff <= 0.0f || is_out) {
					if (m.claimed_uid >= 0) {
						int cti = find_torp(m.claimed_uid);
						if (cti >= 0 && net_cnt[cti] > 0) --net_cnt[cti];
						m.claimed_uid = -1;
						out_claims.push_back(float(mi));
						out_claims.push_back(-1.0f);
					}
					m.parked = (m.target_torp_uid < 0 && m.target_ship_idx < 0 &&
						m.aim_local.x == m.stow.x && m.aim_local.y == m.stow.y && m.aim_local.z == m.stow.z);
					if (!m.parked || m.cd > 0.0f) all_idle = false;
					if (lod_near && was_firing) {
						out_poses.push_back(float(mi));
						out_poses.push_back(m.aim_local.x); out_poses.push_back(m.aim_local.y); out_poses.push_back(m.aim_local.z);
						out_poses.push_back(0.0f); out_poses.push_back(float(m.ammo));
					}
					continue;
				}

				int tti = find_torp(m.target_torp_uid);
				if (m.target_torp_uid >= 0 && tti < 0) {
					m.target_torp_uid = -1;
					if (m.claimed_uid >= 0) {
						m.claimed_uid = -1;
						out_claims.push_back(float(mi));
						out_claims.push_back(-1.0f);
					}
				}
				m.retarget -= float(dt);
				if (m.retarget_ship_cd > 0.0f) m.retarget_ship_cd -= float(dt);

				// --- Retarget (_choose_target) ---
				if (m.retarget <= 0.0f) {
					m.retarget = pdc_next_retarget(m);
					int prev_ship = m.target_ship_idx;
					m.target_ship_idx = -1;
					if (no_targets) {
						if (m.target_torp_uid >= 0 || m.claimed_uid >= 0) {
							if (m.claimed_uid >= 0) {
								int cti = find_torp(m.claimed_uid);
								if (cti >= 0 && net_cnt[cti] > 0) --net_cnt[cti];
								m.claimed_uid = -1;
								out_claims.push_back(float(mi));
								out_claims.push_back(-1.0f);
							}
							m.target_torp_uid = -1;
							tti = -1;
						}
					} else {
						Vec mp_mount = spos + gb.mul(m.mount_pos);
						int32_t skip0 = (m.masked_id != 0 && now < m.masked_until) ? m.masked_id : 0;
						int32_t skip1 = 0;
						int chosen_ti = -1;
						int chosen_th_idx = -1;
						if (has_threats) {
							double pen = use_net ? spread_pen : 1.5;
							for (int att = 0; att < 2; ++att) {
								double best_sc = 1e30;
								int b_ti = -1, b_thi = -1;
								for (size_t k = 0; k < sh.threats.size(); ++k) {
									const auto &th = sh.threats[k];
									if (double(th.pri) >= best_sc) break;
									if (skip0 != 0 && th.uid == skip0) continue;
									if (skip1 != 0 && th.uid == skip1) continue;
									int ti = th.ti;
									Vec rel = tp_pos[ti] - mp_mount;
									double d2 = rel.squared();
									if (d2 > RANGE_TORP_ACQ_SQ || d2 < 1e-8) continue;
									int nc = use_net ? net_cnt[ti] : th.assign;
									if (use_net && th.uid == m.claimed_uid && nc > 0) --nc;
									double sc = double(th.pri) + double(nc) * pen;
									if (sc >= best_sc) continue;
									double d = std::sqrt(d2);
									Vec ld = gb.mul_t(rel * float(1.0 / d));
									if (double(ld.dot(m.normal)) < ARC_COS) continue;
									if (pdc_ship_boxes_clear(sh, m.pivot + ld * m.barrel, ld, d, 0.0f)) {
										best_sc = sc;
										b_ti = ti;
										b_thi = int(k);
									}
								}
								if (b_ti < 0) { chosen_ti = -1; break; }
								Vec lead = lead_dir(mp_mount, svel, tp_pos[b_ti], tp_vel[b_ti], tp_acc[b_ti], MUZZLE);
								bool lead_ok = true;
								if (lead.x != 0.0f || lead.y != 0.0f || lead.z != 0.0f) {
									Vec lld = gb.mul_t(lead);
									double d = vlen(tp_pos[b_ti] - mp_mount);
									lead_ok = (double(lld.dot(m.normal)) >= ARC_COS) &&
										pdc_ship_boxes_clear(sh, m.pivot + lld * m.barrel, lld, d, 0.0f);
								}
								if (lead_ok) { chosen_ti = b_ti; chosen_th_idx = b_thi; break; }
								skip1 = tp_uid[b_ti];
							}
						}
						int32_t new_uid = (chosen_ti >= 0) ? tp_uid[chosen_ti] : -1;
						int32_t new_claim = (new_uid >= 0 && use_net) ? new_uid : -1;
						m.target_torp_uid = new_uid;
						tti = chosen_ti;
						if (new_claim != m.claimed_uid) {
							if (m.claimed_uid >= 0) {
								int old_ti = find_torp(m.claimed_uid);
								if (old_ti >= 0 && net_cnt[old_ti] > 0) --net_cnt[old_ti];
							}
							m.claimed_uid = new_claim;
							if (new_claim >= 0 && chosen_ti >= 0) ++net_cnt[chosen_ti];
							out_claims.push_back(float(mi));
							out_claims.push_back(float(new_claim));
						}
						if (chosen_ti >= 0) {
							if (chosen_th_idx >= 0) sh.threats[chosen_th_idx].assign++;
						} else if (has_close) {
							// Hysteresis on previous close enemy ship
							bool kept = false;
							if (prev_ship >= 0 && prev_ship < S && m.retarget_ship_cd > 0.0f &&
									(sh_flags[prev_ship] & 2) == 0 && (skip0 == 0 || skip0 != -(prev_ship + 1))) {
								Vec prel = (use_pose ? g_fleet_pose[prev_ship].pos : sh_pos[prev_ship]) - mp_mount;
								double max_pr = RANGE_SHIP + double(sh_sc[prev_ship * 5 + 4]) * 0.5;
								double pd2 = prel.squared();
								if (pd2 > 1.0 && pd2 < max_pr * max_pr) {
									Vec pld = gb.mul_t(prel * float(1.0 / std::sqrt(pd2)));
									if (double(pld.dot(m.normal)) >= ARC_COS) {
										m.target_ship_idx = prev_ship;
										kept = true;
									}
								}
							}
							if (!kept) {
								m.retarget_ship_cd = 0.55f;
								double best_d = RANGE_SHIP;
								int best_si = -1;
								for (int32_t osi : sh.close_enemies) {
									if (unsigned(osi) >= unsigned(S) || (sh_flags[osi] & 2) != 0) continue;
									if (skip0 != 0 && skip0 == -(osi + 1)) continue;
									Vec rel = (use_pose ? g_fleet_pose[osi].pos : sh_pos[osi]) - mp_mount;
									double hr = double(sh_sc[osi * 5 + 4]) * 0.5;
									double max_r = best_d + hr;
									double d2 = rel.squared();
									if (d2 >= max_r * max_r || d2 < 1e-8) continue;
									double raw_d = std::sqrt(d2);
									Vec ld = gb.mul_t(rel * float(1.0 / raw_d));
									if (double(ld.dot(m.normal)) < ARC_COS) continue;
									if (pdc_ship_boxes_clear(sh, m.pivot + ld * m.barrel, ld, raw_d, 0.0f)) {
										best_d = raw_d - hr;
										best_si = osi;
									}
								}
								m.target_ship_idx = best_si;
							}
						}
					}
				}

				// --- Lead, Traverse, Line-of-fire, Fire ---
				const bool has_torp = (tti >= 0);
				const bool has_ship = (!has_torp && m.target_ship_idx >= 0 && m.target_ship_idx < S && (sh_flags[m.target_ship_idx] & 2) == 0);
				double cd = double(m.cd) - dt;
				double lead_cd = double(m.lead_cd) - dt;
				Vec want = m.cached_want;
				bool in_range = m.cached_in_range;
				double dist = m.cached_dist;
				Vec mp{0, 0, 0};
				bool have_mp = false;
				const double align_cos = has_ship ? ALIGN_HULL : ALIGN_TORP;

				if (has_torp || has_ship) {
					int cur_tid = has_torp ? tp_uid[tti] : (m.target_ship_idx + 1000000);
					bool need_lead = (lead_cd <= 0.0) || (cur_tid != m.cached_tgt_id) ||
						(cd <= 0.0 && in_range && m.ammo > 0 &&
						 (want.x != 0.0f || want.y != 0.0f || want.z != 0.0f) &&
						 double(gb.mul(m.aim_local).dot(want)) >= align_cos);
					if (need_lead) {
						lead_cd = INTERVAL;
						m.cached_tgt_id = cur_tid;
						mp = spos + gb.mul(m.pivot + m.aim_local * m.barrel);
						have_mp = true;
						Vec tpos, tvel, tacc;
						if (has_torp) {
							tpos = tp_pos[tti]; tvel = tp_vel[tti]; tacc = tp_acc[tti];
						} else {
							int tsi = m.target_ship_idx;
							// Smooth hull-raking sweep along target ship's axis
							double sweep = std::sin(now * 2.4 + double(m.mount_idx) * 1.7) * double(sh_sc[tsi * 5 + 4]) * 0.35;
							const Vec t_aim = use_pose ? g_fleet_pose[tsi].aim : sh_aim[tsi];
							const Vec t_bz = use_pose ? g_fleet_pose[tsi].bz : sh_bz[tsi];
							tpos = t_aim + t_bz * float(sweep);
							tvel = use_pose ? g_fleet_pose[tsi].vel : sh_vel[tsi];
							tacc = use_pose ? g_fleet_pose[tsi].acc : sh_acc[tsi];
						}
						want = lead_dir(mp, svel, tpos, tvel, tacc, MUZZLE);
						double d2 = (tpos - mp).squared();
						in_range = d2 < (has_torp ? RANGE_TORP_SQ : RANGE_SHIP_SQ);
						dist = in_range ? std::sqrt(d2) : 0.0;
						m.cached_want = want;
						m.cached_in_range = in_range;
						m.cached_dist = float(dist);
					}
				} else {
					want = {0, 0, 0};
					in_range = false;
					dist = 0.0;
					m.cached_tgt_id = 0;
					m.cached_want = want;
					m.cached_in_range = false;
					m.cached_dist = 0.0f;
				}

				Vec desired = m.stow;
				bool has_want = (want.x != 0.0f || want.y != 0.0f || want.z != 0.0f);
				if (has_want) desired = clamp_to_cone(gb.mul_t(want), m.normal, ARC_COS);

				bool pose_dirty = false;
				if (m.aim_local.x != desired.x || m.aim_local.y != desired.y || m.aim_local.z != desired.z) {
					m.aim_local = rotate_toward(m.aim_local, desired, TRAVERSE * double(m.eff) * dt);
					if (lod_near && ((m.aim_local.x == m.stow.x && m.aim_local.y == m.stow.y && m.aim_local.z == m.stow.z) ||
							double(m.aim_local.dot(m.last_posed)) < 0.999975)) {
						pose_dirty = true;
						m.last_posed = m.aim_local;
					}
				}

				bool need_tri = false;
				if (!has_want || !in_range || m.ammo <= 0) {
					if (cd < 0.0) cd = 0.0;
				} else {
					Vec wd = gb.mul(m.aim_local);
					if (double(wd.dot(want)) < align_cos) {
						if (cd < 0.0) cd = 0.0;
					} else {
						bool line_ok = true;
						if (cd <= 0.0) {
							const double lc_dot_lim = ((sfl & 512) != 0) ? 0.996 : 0.99965;
							if (m.lc_mask == sh.attached_mask && double(m.aim_local.dot(m.lc_dir)) >= lc_dot_lim &&
									((m.lc_ok && dist <= double(m.lc_reach)) || (!m.lc_ok && dist >= double(m.lc_reach)))) {
								line_ok = m.lc_ok;
							} else {
								Vec mloc = m.pivot + m.aim_local * m.barrel;
								if (pdc_ship_boxes_clear(sh, mloc, m.aim_local, dist, 1.2f)) {
									line_ok = true;
									m.lc_dir = m.aim_local;
									m.lc_reach = float(dist);
									m.lc_mask = sh.attached_mask;
									m.lc_ok = true;
								} else if ((sfl & 512) != 0) {
									// In 500v500 super-fleets (non-MP, non-autotest), trust OBB hull occlusion
									// camera-independently across all AI ships for deterministic parity.
									line_ok = false;
									m.lc_dir = m.aim_local;
									m.lc_reach = float(dist);
									m.lc_mask = sh.attached_mask;
									m.lc_ok = false;
								} else {
									const ClassMeshBvh *tri_bvh = nullptr;
									if (sh.attached_mask == sh.full_mask) {
										if (sh.surf_cls_id >= 0 && size_t(sh.surf_cls_id) < g_cls_hull_tris.size() && g_cls_hull_tris[sh.surf_cls_id].valid) {
											tri_bvh = &g_cls_hull_tris[sh.surf_cls_id];
										}
									} else if (sh.use_custom_bvh && sh.custom_bvh.valid) {
										tri_bvh = &sh.custom_bvh;
									}
									if (tri_bvh != nullptr) {
										const float seg_r = std::min(float(dist), sh.rad * 2.0f);
										Vec thp{0, 0, 0}, thn{0, 0, 0};
										const int brc = bvh_intersect_segment(*tri_bvh, mloc, mloc + m.aim_local * seg_r, thp, thn);
										if (brc >= 0) {
											line_ok = (brc == 0);
											m.lc_dir = m.aim_local;
											m.lc_reach = float(dist);
											m.lc_mask = sh.attached_mask;
											m.lc_ok = line_ok;
											need_tri = false;
										} else {
											line_ok = false;
											need_tri = true;
										}
									} else {
										line_ok = false;
										need_tri = true;
									}
								}
							}
						}
						if (need_tri) {
							out_tri.push_back(float(mi));
							out_tri.push_back(m.aim_local.x); out_tri.push_back(m.aim_local.y); out_tri.push_back(m.aim_local.z);
							out_tri.push_back(float(dist));
							out_tri.push_back(float(tti));
						} else if (!line_ok) {
							if (cd < 0.0) cd = 0.0;
							if (m.retarget > 0.05f) m.retarget = 0.05f;
							m.masked_id = has_torp ? tp_uid[tti] : -(m.target_ship_idx + 1);
							m.masked_until = now + 0.5;
							if (has_torp && m.claimed_uid >= 0) {
								if (net_cnt[tti] > 0) --net_cnt[tti];
								m.claimed_uid = -1;
								out_claims.push_back(float(mi));
								out_claims.push_back(-1.0f);
							}
						} else {
							m.firing = true;
							ship_revealed = true;
							if (cd <= 0.0) {
								if (!have_mp) mp = spos + gb.mul(m.pivot + m.aim_local * m.barrel);
								double spread = SPREAD * double(m.tech_spread) * (2.0 - double(m.eff)) * (1.0 + (1.0 - sq) * 2.0);
								Vec ref = std::abs(wd.y) < 0.9f ? Vec{0.0f, 1.0f, 0.0f} : Vec{1.0f, 0.0f, 0.0f};
								Vec t1 = vnorm(vcross(wd, ref));
								Vec t2 = vcross(wd, t1);
								const int target_mult = ((sfl & 512) != 0) ? (has_ship ? 4 : 1) : ((((sfl & 256) != 0) && has_ship) ? 2 : 1);
								int prev_ammo = m.ammo;
								while (cd <= 0.0 && m.ammo > 0) {
									int burst_mult = std::min(target_mult, m.ammo);
									cd += INTERVAL * double(burst_mult);
									m.ammo -= burst_mult;
									Vec d = wd;
									if (spread > 0.0) {
										int32_t r = m.retarget_rng;
										r = (int32_t)((uint32_t(r) * 1103515245u + 12345u) & 0x7fffffffu);
										double u1 = double(r & 0x7fff) * (1.0 / 32768.0);
										r = (int32_t)((uint32_t(r) * 1103515245u + 12345u) & 0x7fffffffu);
										double u2 = double(r & 0x7fff) * (1.0 / 32768.0);
										r = (int32_t)((uint32_t(r) * 1103515245u + 12345u) & 0x7fffffffu);
										double u3 = double(r & 0x7fff) * (1.0 / 32768.0);
										r = (int32_t)((uint32_t(r) * 1103515245u + 12345u) & 0x7fffffffu);
										double u4 = double(r & 0x7fff) * (1.0 / 32768.0);
										m.retarget_rng = r;
										double sx = (u1 + u2 - 1.0) * 1.7320508 * spread;
										double sy = (u3 + u4 - 1.0) * 1.7320508 * spread;
										d = vnorm(wd + t1 * float(sx) + t2 * float(sy));
									}
									Vec sp = mp + d * 2.0f;
									Vec sv = svel + d * float(MUZZLE);
									out_shots.push_back(float(si));
									out_shots.push_back(float(has_torp ? (tti + ((burst_mult - 1) << 16)) : (burst_mult > 1 ? -burst_mult : -1)));
									out_shots.push_back(sp.x); out_shots.push_back(sp.y); out_shots.push_back(sp.z);
									out_shots.push_back(sv.x); out_shots.push_back(sv.y); out_shots.push_back(sv.z);
								}
								if (prev_ammo > 0 && m.ammo == 0) out_empty.push_back(float(mi));
							}
						}
					}
				}

				m.cd = float(cd);
				m.lead_cd = float(lead_cd);
				m.parked = (!has_torp && !has_ship &&
					m.aim_local.x == m.stow.x && m.aim_local.y == m.stow.y && m.aim_local.z == m.stow.z);
				if (!m.parked || m.cd > 0.0f) all_idle = false;
				if (lod_near && (pose_dirty || m.firing || was_firing)) {
					out_poses.push_back(float(mi));
					out_poses.push_back(m.aim_local.x); out_poses.push_back(m.aim_local.y); out_poses.push_back(m.aim_local.z);
					out_poses.push_back(m.firing ? 1.0f : 0.0f);
					out_poses.push_back(float(m.ammo));
				}
			}
			sh.pdc_idle = all_idle;
			if (ship_revealed) out_rev.push_back(float(si));
		}

		// Pack all 7 sparse sections into 1 flat PackedFloat32Array!
		// Header (7 floats): [n_threat_ships, out_threats.size(), shots_cnt, poses_cnt, tri_cnt, claims_cnt, rev_cnt, empty_cnt] -> 8 floats!
		int64_t total = 8 + int64_t(out_threats.size()) + int64_t(out_shots.size()) +
			int64_t(out_poses.size()) + int64_t(out_tri.size()) + int64_t(out_claims.size()) +
			int64_t(out_rev.size()) + int64_t(out_empty.size());
		float *dest = alloc_f32(result, total);
		dest[0] = float(n_threat_ships);
		dest[1] = float(out_threats.size());
		dest[2] = float(out_shots.size() / 8);
		dest[3] = float(out_poses.size() / 6);
		dest[4] = float(out_tri.size() / 6);
		dest[5] = float(out_claims.size() / 2);
		dest[6] = float(out_rev.size());
		dest[7] = float(out_empty.size());
		float *p = dest + 8;
		auto append = [&](const std::vector<float> &v) {
			if (!v.empty()) {
				std::memcpy(p, v.data(), sizeof(float) * v.size());
				p += v.size();
			}
		};
		append(out_threats);
		append(out_shots);
		append(out_poses);
		append(out_tri);
		append(out_claims);
		append(out_rev);
		append(out_empty);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 9. sweep_ship_box(ship_idx, la, lb) -> PackedFloat32Array [box_i, best_t]
// Fast C++ replacement for Ballistics._sweep_boxes's GDScript loop (up to 223
// boxes on Magnetar) using g_pdc_ships[ship_idx].box_lo/hi!
// ---------------------------------------------------------------------------
void sweep_ship_box(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		int si = a.count();
		Vec la = a.vector(), lb = a.vector();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		Vec seg = lb - la;
		double seg_len2 = seg.squared();
		if (seg_len2 < 1e-12) return;
		double seg_len = std::sqrt(seg_len2);
		double inv_len = 1.0 / seg_len;
		Vec dir = seg * float(inv_len);
		bool has_x = std::abs(dir.x) >= 1e-9f;
		bool has_y = std::abs(dir.y) >= 1e-9f;
		bool has_z = std::abs(dir.z) >= 1e-9f;
		double inv_x = has_x ? (1.0 / double(dir.x)) : 0.0;
		double inv_y = has_y ? (1.0 / double(dir.y)) : 0.0;
		double inv_z = has_z ? (1.0 / double(dir.z)) : 0.0;
		double ox = la.x, oy = la.y, oz = la.z;
		double best_t = 1e30;
		int best_i = -1;
		const size_t nb = sh.box_lo.size();
		for (size_t i = 0; i < nb; ++i) {
			Vec lo = sh.box_lo[i], hi = sh.box_hi[i];
			double bt0 = 0.0, bt1 = std::min(seg_len, best_t);
			if (!has_x) { if (ox < lo.x || ox > hi.x) continue; }
			else {
				double t1 = (lo.x - ox) * inv_x, t2 = (hi.x - ox) * inv_x;
				if (t1 > t2) std::swap(t1, t2);
				if (t1 > bt0) bt0 = t1;
				if (t2 < bt1) bt1 = t2;
				if (bt0 > bt1) continue;
			}
			if (!has_y) { if (oy < lo.y || oy > hi.y) continue; }
			else {
				double t1 = (lo.y - oy) * inv_y, t2 = (hi.y - oy) * inv_y;
				if (t1 > t2) std::swap(t1, t2);
				if (t1 > bt0) bt0 = t1;
				if (t2 < bt1) bt1 = t2;
				if (bt0 > bt1) continue;
			}
			if (!has_z) { if (oz < lo.z || oz > hi.z) continue; }
			else {
				double t1 = (lo.z - oz) * inv_z, t2 = (hi.z - oz) * inv_z;
				if (t1 > t2) std::swap(t1, t2);
				if (t1 > bt0) bt0 = t1;
				if (t2 < bt1) bt1 = t2;
				if (bt0 > bt1) continue;
			}
			best_t = bt0;
			best_i = int(i);
		}
		float *dest = alloc_f32(result, 2);
		dest[0] = float(best_i);
		dest[1] = float(best_t);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 10. batch_step_torpedoes: C++17 batch ZEM proportional navigation guidance,
//     deterministic SplitMix64 ECM & jink rolls (zero GDScript fallback inside 16 km!),
//     kinematics integration, and ship+wreck broadphase hit filter.
//     Returns 16 floats/torp: p1(3), v(3), acc(3), jink(3), fuel, jink_t, lost_lock, flags.
//     flags: bit0=FALLBACK(reacquire), bit1=MAY_HIT_SHIP, bit2=ECM_SPOOFED,
//            bit3=JINK_UPDATED, bit4=MAY_HIT_WRECK.
// ---------------------------------------------------------------------------
static inline uint64_t sm64_next(uint64_t &s) {
	s += 0x9E3779B97F4A7C15ULL;
	uint64_t z = s;
	z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
	z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
	return z ^ (z >> 31);
}
static inline double sm64_unit(uint64_t &s) {
	return double(sm64_next(s) >> 11) * (1.0 / 9007199254740992.0);
}

void batch_step_torpedoes(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto t_pos = a.vectors(), t_vel = a.vectors(), t_jink = a.vectors();
		auto t_sc = a.floats(); // [age, fuel, lost_lock, jink_t] * nt
		auto t_int = a.ints();  // [fac, tgt_idx] * nt
		auto sh_pos = a.vectors(), sh_prev = a.vectors(), sh_vel = a.vectors(), sh_acc = a.vectors(), sh_aim = a.vectors();
		auto sh_sc = a.floats(); // [radius, ecm_strength] * ns
		auto sh_fl = a.ints();   // bit0=alive, bit1=hidden, bit2=(fac==1)
		double dt = a.scalar();
		double max_speed = a.scalar();
		int rng_seed_i = a.count();
		auto fr_pos = a.vectors();
		auto fr_rad = a.floats();
		Vec tb_lo = a.vector();
		Vec tb_hi = a.vector();
		int has_tears = a.count();
		if (a.remaining) throw Invalid{};
		const int nt = t_pos.n;
		const bool use_pose = (sh_pos.n == 0) && g_fleet_pose_valid && int(g_fleet_pose.size()) == sh_fl.n;
		const int ns = use_pose ? sh_fl.n : sh_pos.n;
		const int nf = fr_pos.n;
		if (nt <= 0 || t_vel.n != nt || t_jink.n != nt || t_sc.n != nt * 4 || t_int.n != nt * 2) throw Invalid{};
		if ((!use_pose && (sh_prev.n != ns || sh_vel.n != ns || sh_acc.n != ns || sh_aim.n != ns)) || sh_sc.n != ns * 2 || sh_fl.n != ns) throw Invalid{};
		if (fr_rad.n != nf) throw Invalid{};

		constexpr double ACCEL = 40.0 * 9.81;
		constexpr double ACCEL_SQ = ACCEL * ACCEL;
		constexpr double IGNITION = 0.8;
		constexpr double ARM = 2.5;
		constexpr double PROX = 14.0;
		constexpr double MAX_CLOSING = 4500.0;
		constexpr double JINK_RANGE = 9000.0;
		constexpr double JINK_FRAC = 0.35;
		constexpr double ECM_RANGE_SQ = 16000.0 * 16000.0;
		constexpr double BURN_THROUGH_SQ = 1500.0 * 1500.0;
		constexpr double ECM_BREAK_RATE = 0.06;
		constexpr double STEALTH_SEEK_SQ = 5000.0 * 5000.0;
		constexpr double TAU = 6.28318530717958647692;

		float *out = alloc_f32(result, int64_t(nt) * 16);
		const double ship_step = max_speed * dt;
		const float dt_f = float(dt);
		const uint64_t base_seed = uint64_t(uint32_t(rng_seed_i)) * 0xD1B54A32D192ED03ULL + 0xA0761D6478BD642FULL;
		const int simd_lvl = flip_simd_level();
		static thread_local std::vector<ScreenBlock16> torp_sh_blk;
		double torp_max_srad = 0.0;
		bool torp_srad_ok = true;
		for (int s = 0; s < ns; ++s) {
			const double sr = double(sh_sc[s * 2 + 0]);
			if (!(sr >= 0.0 && std::isfinite(sr))) { torp_srad_ok = false; break; }
			if (sr > torp_max_srad) torp_max_srad = sr;
		}
		const bool torp_blk_ok = torp_srad_ok && ns >= 16 && build_screen16(torp_sh_blk, ns, [&](int s) {
			return use_pose ? g_fleet_pose[s].pos : sh_pos[s];
		});

		for (int i = 0; i < nt; ++i) {
			float *o = out + i * 16;
			const Vec p0 = t_pos[i];
			Vec v = t_vel[i];
			Vec jink = t_jink[i];
			const double age = double(t_sc[i * 4 + 0]) + dt;
			double fuel = double(t_sc[i * 4 + 1]);
			double lost_lock = double(t_sc[i * 4 + 2]);
			double jink_t = double(t_sc[i * 4 + 3]);
			const int fac = t_int[i * 2 + 0];
			const int tgt = t_int[i * 2 + 1];

			int flags = 0;
			Vec acc{0.0f, 0.0f, 0.0f};
			uint64_t rng = base_seed ^ (uint64_t(i + 1) * 0x9E3779B97F4A7C15ULL);

			if (age > IGNITION && fuel > 0.0) {
				if (tgt < 0 || tgt >= ns) {
					flags |= 1; // fallback: needs _reacquire()
				} else if (lost_lock > 0.0) {
					lost_lock -= dt;
				} else {
					const Vec tp = use_pose ? g_fleet_pose[tgt].pos : sh_pos[tgt];
					const double d2_t = (tp - p0).squared();
					const int tfl = sh_fl[tgt];
					const bool hidden = (tfl & 2) != 0;
					bool locked = !(hidden && d2_t > STEALTH_SEEK_SQ);
					if (locked && d2_t < ECM_RANGE_SQ && d2_t > BURN_THROUGH_SQ) {
						const double ecm_s = double(sh_sc[tgt * 2 + 1]);
						const double r_ecm = sm64_unit(rng);
						if (r_ecm < ecm_s * ECM_BREAK_RATE * dt) {
							lost_lock = 1.5 + 2.0 * sm64_unit(rng);
							flags |= 4; // ECM_SPOOFED
							locked = false;
						}
					}
					if (locked) {
						const Vec r = (use_pose ? g_fleet_pose[tgt].aim : sh_aim[tgt]) - p0;
						const double rd2 = r.squared();
						if (rd2 >= 1.0) {
							const double d = std::sqrt(rd2);
							const Vec los = r * float(1.0 / d);
							const Vec vr = (use_pose ? g_fleet_pose[tgt].vel : sh_vel[tgt]) - v;
							const double closing = -double(vr.dot(los));
							double tgo = (-closing + std::sqrt(std::max(closing * closing + 2.0 * ACCEL * d, 0.0))) / ACCEL;
							if (tgo < 0.05) tgo = 0.05;
							const float tgo_f = float(tgo);
							const Vec tacc = use_pose ? g_fleet_pose[tgt].acc : sh_acc[tgt];
							const Vec zem = r + vr * tgo_f + tacc * float(0.5 * tgo * tgo);
							const Vec a_cmd = zem * float(3.0 / (tgo * tgo));
							const Vec lat = a_cmd - los * a_cmd.dot(los);
							const double lat2 = lat.squared();
							if (lat2 >= ACCEL_SQ) {
								acc = lat * float(ACCEL / std::sqrt(lat2));
							} else {
								const double fwd = (closing > MAX_CLOSING) ? 0.0 : std::sqrt(ACCEL_SQ - lat2);
								acc = lat + los * float(fwd);
								if (d < JINK_RANGE && d > 600.0) {
									jink_t -= dt;
									if (jink_t <= 0.0) {
										jink_t = 0.2 + 0.25 * sm64_unit(rng);
										Vec ref = (std::abs(los.y) < 0.9f) ? Vec{0.0f, 1.0f, 0.0f} : Vec{1.0f, 0.0f, 0.0f};
										Vec perp = vnorm(vcross(los, ref));
										double ang = sm64_unit(rng) * TAU;
										float ca = float(std::cos(ang)), sa = float(std::sin(ang));
										Vec kxp = vcross(los, perp);
										Vec rot_p = perp * ca + kxp * sa + los * (los.dot(perp) * (1.0f - ca));
										jink = rot_p * float(ACCEL * JINK_FRAC);
										flags |= 8; // JINK_UPDATED
									}
									acc = vlimit(acc + jink, ACCEL * 1.1);
								}
							}
						}
						fuel -= dt;
					}
				}
			}

			if ((flags & 1) != 0) {
				o[15] = float(flags);
				continue;
			}

			v = v + acc * dt_f;
			const Vec p1 = p0 + v * dt_f;

			if (age > ARM) {
				const double v_len = vlen(v);
				const double seg_len = vlen(p1 - p0);
				const double base_pad = PROX + seg_len + ship_step + (v_len + max_speed) * 0.02;
				auto test_torp_ship = [&](int s) -> bool {
					const int sfl = sh_fl[s];
					const bool s_alive = (sfl & 1) != 0;
					const int s_fac = (sfl >> 2) & 1;
					if (s_alive && s_fac == fac) return false;
					const double srad = double(sh_sc[s * 2 + 0]);
					const double broad = srad + base_pad;
					const Vec sp_s = use_pose ? g_fleet_pose[s].pos : sh_pos[s];
					if ((sp_s - p1).squared() > broad * broad) return false;
					const Vec pp_s = use_pose ? g_fleet_pose[s].prev_pos : sh_prev[s];
					const Vec sv_s = use_pose ? g_fleet_pose[s].vel : sh_vel[s];
					const double reach = srad + PROX + vlen(v - sv_s) * 0.02 + 2.0;
					const Vec a = p0 + (sp_s - pp_s);
					const Vec ab = p1 - a;
					const double d2 = ab.squared();
					Vec closest = a;
					if (d2 >= 1e-9) {
						double ts = double((sp_s - a).dot(ab)) / d2;
						if (ts < 0.0) ts = 0.0;
						else if (ts > 1.0) ts = 1.0;
						closest = a + ab * float(ts);
					}
					if ((sp_s - closest).squared() <= reach * reach) {
						flags |= 2; // MAY_HIT_SHIP
						return true;
					}
					return false;
				};
				const double max_broad = torp_max_srad + base_pad;
				const double max_cap = max_broad * max_broad;
				if (torp_blk_ok && std::isfinite(p1.x) && std::isfinite(p1.y) && std::isfinite(p1.z)
						&& std::isfinite(max_cap) && max_cap <= double(std::numeric_limits<float>::max())) {
					const float cap_f = float(max_cap);
					const size_t nblk = torp_sh_blk.size();
					bool hit_sh = false;
					for (size_t bi = 0; bi < nblk && !hit_sh; ++bi) {
						uint32_t m = screen16_mask_le(torp_sh_blk[bi], p1, cap_f, simd_lvl);
						const int base = int(bi) << 4;
						while (m) {
							const int lane = __builtin_ctz(m);
							m &= m - 1;
							if (test_torp_ship(base + lane)) { hit_sh = true; break; }
						}
					}
				} else {
					for (int s = 0; s < ns; ++s) {
						if (test_torp_ship(s)) break;
					}
				}
				if (nf > 0) {
					const double w_pad = seg_len + 12.0;
					for (int f = 0; f < nf; ++f) {
						const double wr = double(fr_rad[f]) + w_pad;
						if ((fr_pos[f] - p1).squared() <= wr * wr) {
							flags |= 16; // MAY_HIT_WRECK
							break;
						}
					}
				}
				if ((flags & 16) == 0 && has_tears > 0) {
					if (has_tears >= 2) {
						if (segment_hits_free_tears(p0, p1, seg_len, 1.0)) {
							flags |= 16;
						}
					} else {
						const float x_hi = std::max(p0.x, p1.x), x_lo = std::min(p0.x, p1.x);
						const float y_hi = std::max(p0.y, p1.y), y_lo = std::min(p0.y, p1.y);
						const float z_hi = std::max(p0.z, p1.z), z_lo = std::min(p0.z, p1.z);
						if (x_hi >= tb_lo.x && x_lo <= tb_hi.x &&
							y_hi >= tb_lo.y && y_lo <= tb_hi.y &&
							z_hi >= tb_lo.z && z_lo <= tb_hi.z) {
							flags |= 16;
						}
					}
				}
			}

			o[0] = p1.x;   o[1] = p1.y;   o[2] = p1.z;
			o[3] = v.x;    o[4] = v.y;    o[5] = v.z;
			o[6] = acc.x;  o[7] = acc.y;  o[8] = acc.z;
			o[9] = jink.x; o[10] = jink.y; o[11] = jink.z;
			o[12] = float(fuel);
			o[13] = float(jink_t);
			o[14] = float(lost_lock);
			o[15] = float(flags);
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 11. kinetic_ray_path: C++17 ray-vs-modules/crew/joints + spall rays in one call.
//     Exact parity with DamageModel._path_items() + DamageModel._spall_ray().
// ---------------------------------------------------------------------------
template<class ModLo, class ModHi, class ModSkip, class CrewPos, class CrewDead, class JntLo, class JntHi, class SpDirs>
static void run_kinetic_ray_path(void *result, Vec orig, Vec dir,
		const ModLo &mod_lo, const ModHi &mod_hi, const ModSkip &mod_skip, int nm,
		const CrewPos &crew_pos, const CrewDead &crew_dead, int nc, double crew_rad,
		const JntLo &jnt_lo, const JntHi &jnt_hi, int nj,
		Vec sp_orig, const SpDirs &sp_dirs, int ns, double sp_len) {
	struct PathHit { double t; int type; int idx; float span; };
	static thread_local std::vector<PathHit> hits;
	hits.clear();

	const Slab sx(orig.x, double(dir.x));
	const Slab sy(orig.y, double(dir.y));
	const Slab sz(orig.z, double(dir.z));

	for (int i = 0; i < nm; ++i) {
		if (mod_skip[i]) continue;
		const Vec lo = mod_lo[i], hi = mod_hi[i];
		double tmin = 0.0, tmax = 1e30;
		if (!sx.cut(lo.x, hi.x, tmin, tmax)) continue;
		if (!sy.cut(lo.y, hi.y, tmin, tmax)) continue;
		if (!sz.cut(lo.z, hi.z, tmin, tmax)) continue;
		if (tmax > 0.0) {
			hits.push_back({tmin, 0, i, float(tmax - tmin)});
		}
	}

	const double cr2 = crew_rad * crew_rad;
	for (int i = 0; i < nc; ++i) {
		if (crew_dead[i]) continue;
		const Vec oc = orig - crew_pos[i];
		const double b = double(oc.dot(dir));
		const double disc = b * b - (double(oc.squared()) - cr2);
		if (disc >= 0.0) {
			const double sq = std::sqrt(disc);
			double t = -b - sq;
			if (t < 0.0) t = -b + sq;
			if (t >= 0.0) {
				hits.push_back({t, 1, i, 0.0f});
			}
		}
	}

	for (int i = 0; i < nj; ++i) {
		const Vec lo = jnt_lo[i], hi = jnt_hi[i];
		double tmin = 0.0, tmax = 1e30;
		if (!sx.cut(lo.x, hi.x, tmin, tmax)) continue;
		if (!sy.cut(lo.y, hi.y, tmin, tmax)) continue;
		if (!sz.cut(lo.z, hi.z, tmin, tmax)) continue;
		if (tmax > 0.0) {
			hits.push_back({tmin, 2, i, float(tmax - tmin)});
		}
	}

	if (hits.size() > 1) {
		std::stable_sort(hits.begin(), hits.end(), [](const PathHit &x, const PathHit &y) {
			return x.t < y.t;
		});
	}

	const int mcnt = int(hits.size());
	float *out = alloc_f32(result, int64_t(2 + mcnt * 4 + ns * 2));
	out[0] = float(mcnt);
	out[1] = float(ns);
	float *po = out + 2;
	for (int i = 0; i < mcnt; ++i) {
		po[0] = float(hits[i].t);
		po[1] = float(hits[i].type);
		po[2] = float(hits[i].idx);
		po[3] = hits[i].span;
		po += 4;
	}

	const double scr2 = (crew_rad * 0.8) * (crew_rad * 0.8);
	for (int s = 0; s < ns; ++s) {
		const Vec sd = sp_dirs[s];
		const Slab ssx(sp_orig.x, double(sd.x));
		const Slab ssy(sp_orig.y, double(sd.y));
		const Slab ssz(sp_orig.z, double(sd.z));
		double best_t = sp_len;
		int best_type = -1;
		int best_idx = -1;
		for (int i = 0; i < nm; ++i) {
			if (mod_skip[i]) continue;
			const Vec lo = mod_lo[i], hi = mod_hi[i];
			double tmin = 0.0, tmax = best_t;
			if (!ssx.cut(lo.x, hi.x, tmin, tmax)) continue;
			if (!ssy.cut(lo.y, hi.y, tmin, tmax)) continue;
			if (!ssz.cut(lo.z, hi.z, tmin, tmax)) continue;
			if (tmax > 0.0 && tmin < best_t) {
				best_t = tmin;
				best_type = 0;
				best_idx = i;
			}
		}
		for (int i = 0; i < nc; ++i) {
			if (crew_dead[i]) continue;
			const Vec oc = sp_orig - crew_pos[i];
			const double b = double(oc.dot(sd));
			const double disc = b * b - (double(oc.squared()) - scr2);
			if (disc >= 0.0) {
				const double sq = std::sqrt(disc);
				double t = -b - sq;
				if (t < 0.0) t = -b + sq;
				if (t >= 0.0 && t < best_t) {
					best_t = t;
					best_type = 1;
					best_idx = i;
				}
			}
		}
		po[0] = float(best_type);
		po[1] = float(best_idx);
		po += 2;
	}
}

void kinetic_ray_path(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		Vec orig = a.vector();
		Vec dir = a.vector();
		auto mod_lo = a.vectors();
		auto mod_hi = a.vectors();
		auto mod_skip = a.ints();
		auto crew_pos = a.vectors();
		auto crew_dead = a.ints();
		double crew_rad = a.scalar();
		auto jnt_lo = a.vectors();
		auto jnt_hi = a.vectors();
		Vec sp_orig = a.vector();
		auto sp_dirs = a.vectors();
		double sp_len = a.scalar();
		if (a.remaining) throw Invalid{};

		const int nm = mod_lo.n;
		const int nc = crew_pos.n;
		const int nj = jnt_lo.n;
		const int ns = sp_dirs.n;
		if (mod_hi.n != nm || mod_skip.n != nm || crew_dead.n != nc || jnt_hi.n != nj) throw Invalid{};

		run_kinetic_ray_path(result, orig, dir,
			mod_lo, mod_hi, mod_skip, nm,
			crew_pos, crew_dead, nc, crew_rad,
			jnt_lo, jnt_hi, nj,
			sp_orig, sp_dirs, ns, sp_len);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_sync_ship_ray(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		const int sync_flags = a.count(); // bit 0: mods+jnts, bit 1: crew
		auto mod_lo = a.vectors(), mod_hi = a.vectors();
		auto mod_skip = a.ints();
		auto jnt_lo = a.vectors(), jnt_hi = a.vectors();
		auto crew_pos = a.vectors();
		auto crew_dead = a.ints();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		auto &sh = g_pdc_ships[si];
		if ((sync_flags & 1) != 0) {
			if (mod_hi.n != mod_lo.n || mod_skip.n != mod_lo.n || jnt_hi.n != jnt_lo.n) throw Invalid{};
			sh.ray_mod_lo.resize(mod_lo.n);
			sh.ray_mod_hi.resize(mod_hi.n);
			sh.ray_mod_skip.resize(mod_skip.n);
			for (int i = 0; i < mod_lo.n; ++i) {
				sh.ray_mod_lo[i] = mod_lo[i];
				sh.ray_mod_hi[i] = mod_hi[i];
				sh.ray_mod_skip[i] = mod_skip[i];
			}
			sh.ray_jnt_lo.resize(jnt_lo.n);
			sh.ray_jnt_hi.resize(jnt_hi.n);
			for (int i = 0; i < jnt_lo.n; ++i) {
				sh.ray_jnt_lo[i] = jnt_lo[i];
				sh.ray_jnt_hi[i] = jnt_hi[i];
			}
		}
		if ((sync_flags & 2) != 0) {
			if (crew_dead.n != crew_pos.n) throw Invalid{};
			sh.ray_crew_pos.resize(crew_pos.n);
			sh.ray_crew_dead.resize(crew_dead.n);
			for (int i = 0; i < crew_pos.n; ++i) {
				sh.ray_crew_pos[i] = crew_pos[i];
				sh.ray_crew_dead[i] = crew_dead[i];
			}
		}
		sh.ray_ready = true;
		int32_t *out = resize_result(result, 1);
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void kinetic_ray_path_ship(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		Vec orig = a.vector();
		Vec dir = a.vector();
		double crew_rad = a.scalar();
		Vec sp_orig = a.vector();
		auto sp_dirs = a.vectors();
		double sp_len = a.scalar();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		if (!sh.ray_ready) throw Invalid{};
		run_kinetic_ray_path(result, orig, dir,
			sh.ray_mod_lo, sh.ray_mod_hi, sh.ray_mod_skip, int(sh.ray_mod_lo.size()),
			sh.ray_crew_pos, sh.ray_crew_dead, int(sh.ray_crew_pos.size()), crew_rad,
			sh.ray_jnt_lo, sh.ray_jnt_hi, int(sh.ray_jnt_lo.size()),
			sp_orig, sp_dirs, sp_dirs.n, sp_len);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 12. batch_wreck_contacts: C++17 exact 15-axis OBB-vs-OBB SAT for Ship-vs-Fragment
//     and Fragment-vs-Fragment collisions, reusing persistent g_pdc_ships boxes!
//     Returns 10 floats/event: [kind, idx_a, idx_b, nx, ny, nz, px, py, pz, depth]
//       kind 0 = Ship(a) vs Frag(b) contact
//       kind 1 = Ship(a) == parent separated from Frag(b) -> clear fr.parent
//       kind 2 = Frag(a) vs Frag(b) contact
//       kind 3 = Sibling Frags(a,b) separated -> clear sibling_ignore
// ---------------------------------------------------------------------------
struct SatHit { Vec n; Vec p; float depth; bool hit; };

template<class GetLo, class GetHi>
static inline SatHit obb_boxes_contact(
		const Vec &a_pos, const Vec &a_bx, const Vec &a_by, const Vec &a_bz,
		const Vec &a_bmin, const Vec &a_bmax,
		GetLo a_lo, GetHi a_hi, int a_cnt,
		const Vec &b_pos, const Vec &b_bx, const Vec &b_by, const Vec &b_bz,
		const View<Vec> &b_lo, const View<Vec> &b_hi, int b_off, int b_cnt) {
	auto to_a = [&](const Vec &w) -> Vec {
		return Vec{w.dot(a_bx), w.dot(a_by), w.dot(a_bz)};
	};
	const Vec u0 = to_a(b_bx);
	const Vec u1 = to_a(b_by);
	const Vec u2 = to_a(b_bz);
	const Vec fo = to_a(b_pos - a_pos);

	Vec axes[15];
	int n_axes = 0;
	axes[n_axes++] = {1.0f, 0.0f, 0.0f};
	axes[n_axes++] = {0.0f, 1.0f, 0.0f};
	axes[n_axes++] = {0.0f, 0.0f, 1.0f};
	axes[n_axes++] = u0;
	axes[n_axes++] = u1;
	axes[n_axes++] = u2;
	const Vec e_arr[3] = {{1,0,0}, {0,1,0}, {0,0,1}};
	const Vec u_arr[3] = {u0, u1, u2};
	for (int i = 0; i < 3; ++i) {
		for (int k = 0; k < 3; ++k) {
			Vec cr = vcross(e_arr[i], u_arr[k]);
			float l2 = cr.squared();
			if (l2 > 1e-8f) {
				const float len = std::sqrt(l2);
				axes[n_axes++] = {cr.x / len, cr.y / len, cr.z / len};
			}
		}
	}

	float ax_u0[15], ax_u1[15], ax_u2[15];
	for (int ax = 0; ax < n_axes; ++ax) {
		const Vec &l = axes[ax];
		ax_u0[ax] = std::abs(l.dot(u0));
		ax_u1[ax] = std::abs(l.dot(u1));
		ax_u2[ax] = std::abs(l.dot(u2));
	}

	float best_depth = 0.0f;
	Vec best_n{0.0f, 0.0f, 0.0f};
	Vec best_fc{0.0f, 0.0f, 0.0f};
	Vec best_fe{0.0f, 0.0f, 0.0f};

	for (int bi = 0; bi < b_cnt; ++bi) {
		const Vec blo = b_lo[b_off + bi], bhi = b_hi[b_off + bi];
		const Vec bc_local = (blo + bhi) * 0.5f;
		const Vec fe = (bhi - blo) * 0.5f;
		const Vec fc = fo + u0 * bc_local.x + u1 * bc_local.y + u2 * bc_local.z;
		const float reach = std::sqrt(fe.squared());
		if (fc.x < a_bmin.x - reach || fc.x > a_bmax.x + reach ||
			fc.y < a_bmin.y - reach || fc.y > a_bmax.y + reach ||
			fc.z < a_bmin.z - reach || fc.z > a_bmax.z + reach) {
			continue;
		}
		for (int ai = 0; ai < a_cnt; ++ai) {
			const Vec alo = a_lo(ai), ahi = a_hi(ai);
			if (fc.x < alo.x - reach || fc.x > ahi.x + reach ||
				fc.y < alo.y - reach || fc.y > ahi.y + reach ||
				fc.z < alo.z - reach || fc.z > ahi.z + reach) {
				continue;
			}
			const Vec ac = (alo + ahi) * 0.5f;
			const Vec ae = (ahi - alo) * 0.5f;
			const Vec d = fc - ac;
			float min_ov = 1e30f;
			Vec min_l{0.0f, 0.0f, 0.0f};
			bool separated = false;
			for (int ax = 0; ax < n_axes; ++ax) {
				const Vec &l = axes[ax];
				const float ra = ae.x * std::abs(l.x) + ae.y * std::abs(l.y) + ae.z * std::abs(l.z);
				const float rb = fe.x * ax_u0[ax] + fe.y * ax_u1[ax] + fe.z * ax_u2[ax];
				const float dist = d.dot(l);
				const float ov = ra + rb - std::abs(dist);
				if (ov <= best_depth) { separated = true; break; }
				if (ov < min_ov) {
					min_ov = ov;
					min_l = (dist >= 0.0f) ? l : Vec{-l.x, -l.y, -l.z};
				}
			}
			if (!separated && min_ov > best_depth) {
				best_depth = min_ov;
				best_n = min_l;
				best_fc = fc;
				best_fe = fe;
			}
		}
	}
	if (best_depth <= 0.0f) return {{0,0,0}, {0,0,0}, 0.0f, false};
	Vec p = best_fc;
	auto sgnf = [](float x) -> float { return x > 0.0f ? 1.0f : (x < 0.0f ? -1.0f : 0.0f); };
	p = p - u0 * (best_fe.x * sgnf(u0.dot(best_n)));
	p = p - u1 * (best_fe.y * sgnf(u1.dot(best_n)));
	p = p - u2 * (best_fe.z * sgnf(u2.dot(best_n)));
	p = p + best_n * (best_depth * 0.5f);
	return {best_n, p, best_depth, true};
}

void batch_wreck_contacts(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto sh_pos = a.vectors();
		auto sh_bx = a.vectors(), sh_by = a.vectors(), sh_bz = a.vectors();
		auto sh_rad = a.floats();
		auto sh_bmin = a.vectors(), sh_bmax = a.vectors();
		auto fr_pos = a.vectors();
		auto fr_bx = a.vectors(), fr_by = a.vectors(), fr_bz = a.vectors();
		auto fr_rad = a.floats();
		auto fr_bmin = a.vectors(), fr_bmax = a.vectors();
		auto fr_boff = a.ints(), fr_bcnt = a.ints();
		auto fr_box_lo = a.vectors(), fr_box_hi = a.vectors();
		auto fr_parent = a.ints();   // ship index of fr.parent or -1
		auto fr_origin = a.ints();   // compact sibling group id (0 = none)
		if (a.remaining) throw Invalid{};

		const int ns = sh_rad.n;
		const int nf = fr_pos.n;
		const bool use_pose = (sh_bx.n == 0) && g_fleet_pose_valid && int(g_fleet_pose.size()) == ns;
		if (int(g_pdc_ships.size()) != ns) throw Invalid{};
		if ((!use_pose && (sh_pos.n != ns || sh_bx.n != ns || sh_by.n != ns || sh_bz.n != ns)) ||
			sh_bmin.n != ns || sh_bmax.n != ns) throw Invalid{};
		if (fr_bx.n != nf || fr_by.n != nf || fr_bz.n != nf || fr_rad.n != nf ||
			fr_bmin.n != nf || fr_bmax.n != nf || fr_boff.n != nf || fr_bcnt.n != nf ||
			fr_parent.n != nf || fr_origin.n != nf) throw Invalid{};

		struct WEvent { int kind, ia, ib; Vec n, p; float depth; };
		struct WreckShipSphere { float x, y, z, r; };
		static thread_local std::vector<WEvent> evs;
		static thread_local std::vector<WreckShipSphere> ws;
		evs.clear();
		ws.resize(ns);
		for (int si = 0; si < ns; ++si) {
			const int sbc = int(g_pdc_ships[si].box_lo.size());
			const Vec sp_i = use_pose ? g_fleet_pose[si].pos : sh_pos[si];
			ws[si] = {sp_i.x, sp_i.y, sp_i.z, sbc > 0 ? sh_rad[si] : -1.0f};
		}
		const WreckShipSphere *wsp = ws.data();
		const int simd_lvl = flip_simd_level();
		static thread_local std::vector<ScreenBlock16> wrk_sh_blk;
		float wrk_max_sr = 0.0f;
		bool wrk_rad_ok = true;
		for (int si = 0; si < ns; ++si) {
			const float sr = wsp[si].r;
			if (sr >= 0.0f) {
				if (!std::isfinite(sr)) { wrk_rad_ok = false; break; }
				if (sr > wrk_max_sr) wrk_max_sr = sr;
			}
		}
		const bool wrk_blk_ok = wrk_rad_ok && ns >= 16 && build_screen16(wrk_sh_blk, ns, [&](int si) {
			return Vec{wsp[si].x, wsp[si].y, wsp[si].z};
		});

		// 1. Ship vs Fragment
		for (int fi = 0; fi < nf; ++fi) {
			if (fr_bcnt[fi] <= 0) continue;
			const Vec fp = fr_pos[fi];
			const float fr = fr_rad[fi];
			const int par = fr_parent[fi];
			auto test_wreck_ship = [&](int si) {
				const float sr = wsp[si].r;
				if (sr < 0.0f) return;
				const float dx = wsp[si].x - fp.x;
				const float dy = wsp[si].y - fp.y;
				const float dz = wsp[si].z - fp.z;
				const float reach = sr + fr;
				if (dx * dx + dy * dy + dz * dz > reach * reach) {
					if (si == par) {
						evs.push_back({1, si, fi, {0,0,0}, {0,0,0}, 0.0f});
					}
					return;
				}
				const auto &psh = g_pdc_ships[si];
				const int sbc = int(psh.box_lo.size());
				const Vec sp_i{wsp[si].x, wsp[si].y, wsp[si].z};
				const SatHit h = obb_boxes_contact(
					sp_i,
					use_pose ? g_fleet_pose[si].bx : sh_bx[si],
					use_pose ? g_fleet_pose[si].by : sh_by[si],
					use_pose ? g_fleet_pose[si].bz : sh_bz[si],
					sh_bmin[si], sh_bmax[si],
					[&](int k) { return psh.box_lo[k]; }, [&](int k) { return psh.box_hi[k]; }, sbc,
					fp, fr_bx[fi], fr_by[fi], fr_bz[fi],
					fr_box_lo, fr_box_hi, fr_boff[fi], fr_bcnt[fi]);
				if (si == par) {
					if (!h.hit) {
						evs.push_back({1, si, fi, {0,0,0}, {0,0,0}, 0.0f});
					}
				} else if (h.hit) {
					evs.push_back({0, si, fi, h.n, h.p, h.depth});
				}
			};
			const float max_reach = wrk_max_sr + fr;
			const float max_cap = max_reach * max_reach;
			if (wrk_blk_ok && std::isfinite(fp.x) && std::isfinite(fp.y) && std::isfinite(fp.z)
					&& std::isfinite(fr) && fr >= 0.0f && std::isfinite(max_cap)) {
				const size_t nblk = wrk_sh_blk.size();
				const int par_blk = (par >= 0 && par < ns) ? (par >> 4) : -1;
				const uint32_t par_bit = (par >= 0 && par < ns) ? (1u << (par & 15)) : 0u;
				for (size_t bi = 0; bi < nblk; ++bi) {
					uint32_t m = screen16_mask_le(wrk_sh_blk[bi], fp, max_cap, simd_lvl);
					if (int(bi) == par_blk) m |= par_bit;
					const int base = int(bi) << 4;
					while (m) {
						const int lane = __builtin_ctz(m);
						m &= m - 1;
						test_wreck_ship(base + lane);
					}
				}
			} else {
				for (int si = 0; si < ns; ++si) test_wreck_ship(si);
			}
		}

		// 2. Fragment vs Fragment
		for (int i = 0; i < nf; ++i) {
			if (fr_bcnt[i] <= 0) continue;
			const Vec pi = fr_pos[i];
			const float ri = fr_rad[i];
			const int oi = fr_origin[i];
			const int aoff = fr_boff[i], acnt = fr_bcnt[i];
			for (int j = i + 1; j < nf; ++j) {
				if (fr_bcnt[j] <= 0) continue;
				const float reach = ri + fr_rad[j];
				const bool sib = (oi > 0 && oi == fr_origin[j]);
				if ((pi - fr_pos[j]).squared() > reach * reach) {
					if (sib) {
						evs.push_back({3, i, j, {0,0,0}, {0,0,0}, 0.0f});
					}
					continue;
				}
				const SatHit h = obb_boxes_contact(
					pi, fr_bx[i], fr_by[i], fr_bz[i],
					fr_bmin[i], fr_bmax[i],
					[&](int k) { return fr_box_lo[aoff + k]; }, [&](int k) { return fr_box_hi[aoff + k]; }, acnt,
					fr_pos[j], fr_bx[j], fr_by[j], fr_bz[j],
					fr_box_lo, fr_box_hi, fr_boff[j], fr_bcnt[j]);
				if (sib) {
					if (!h.hit) {
						evs.push_back({3, i, j, {0,0,0}, {0,0,0}, 0.0f});
					}
				} else if (h.hit) {
					evs.push_back({2, i, j, h.n, h.p, h.depth});
				}
			}
		}

		const int ne = int(evs.size());
		if (ne == 0) return;
		float *out = alloc_f32(result, int64_t(ne) * 10);
		for (int k = 0; k < ne; ++k) {
			float *o = out + k * 10;
			const WEvent &e = evs[k];
			o[0] = float(e.kind);
			o[1] = float(e.ia);
			o[2] = float(e.ib);
			o[3] = e.n.x; o[4] = e.n.y; o[5] = e.n.z;
			o[6] = e.p.x; o[7] = e.p.y; o[8] = e.p.z;
			o[9] = e.depth;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 13. batch_kinematics_v2(...) -> PackedVector3Array (10 Vec3 per ship)
//     Same exact math as batch_kinematics, but returns Vector3-packed results
//     (zero per-float Vector3 construction in GDScript!) AND updates persistent
//     g_fleet_pose[i] (pos, vel, acc, bx, by, bz, aim) for zero-copy reuse by
//     batch_pilot_and_evade, pdc_step_fleet, and batch_wreck_contacts.
//     Layout per ship (10 Vec3):
//       0: np, 1: bx, 2: by, 3: bz, 4: vel, 5: ang_vel, 6: prev_face,
//       7: ang_accel_local, 8: acc, 9: Vec(g_load, drive_g, thr_vis)
// ---------------------------------------------------------------------------
void batch_kinematics_v2(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(V3, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const double dt = a.scalar();
		auto pos = a.vectors(), bx = a.vectors(), by = a.vectors(), bz = a.vectors();
		auto vel = a.vectors(), ang_vel = a.vectors(), prev_face = a.vectors();
		auto ctl_face = a.vectors(), ctl_up = a.vectors(), ctl_rcs = a.vectors();
		auto aim_off = a.vectors();
		auto flags = a.ints();
		auto sc = a.floats(); // 8 per ship
		const bool has_unpack = (a.remaining > 0);
		View<int32_t> unpack_ids{nullptr, 0};
		if (has_unpack) unpack_ids = a.ints();
		const int N = flags.n;
		const bool use_pose_in = (pos.n == 0) && g_fleet_pose_valid && int(g_fleet_pose.size()) == N;
		if (a.remaining || (!use_pose_in && (pos.n != N || bx.n != N || by.n != N || bz.n != N ||
				vel.n != N || ang_vel.n != N || prev_face.n != N)) ||
				ctl_face.n != N || ctl_up.n != N || ctl_rcs.n != N ||
				aim_off.n != N || int64_t(sc.n) != int64_t(N) * 8) throw Invalid{};
		if (N == 0) { g_fleet_pose_valid = false; g_pm_pose_valid = false; return; }
		if (int(g_fleet_pose.size()) != N) {
			g_fleet_pose.assign(N, FleetPose{});
		}
		if (int(g_pm_pose.size()) != N) {
			g_pm_pose.resize(N);
		}
		constexpr int STRIDE = 10;
		const bool sparse_out = has_unpack && unpack_ids.n > 0;
		unsigned char *out = alloc_v3_bytes(result, int64_t(sparse_out ? unpack_ids.n : N) * STRIDE);
		constexpr double G = 9.81;
		constexpr double PI = 3.14159265358979323846;
		for (int i = 0; i < N; ++i) {
			const FleetPose &prev_fp = g_fleet_pose[i];
			Vec p = use_pose_in ? prev_fp.pos : pos[i];
			const Vec prev_p = p;
			Mat3 gb = use_pose_in ? Mat3{prev_fp.bx, prev_fp.by, prev_fp.bz} : Mat3{bx[i], by[i], bz[i]};
			const Vec pbx = gb.x, pby = gb.y, pbz = gb.z;
			Vec v = use_pose_in ? prev_fp.vel : vel[i];
			Vec w = use_pose_in ? prev_fp.ang : ang_vel[i];
			Vec pf = use_pose_in ? prev_fp.pf : prev_face[i];
			Vec last_ff = use_pose_in ? prev_fp.last_ff : Vec{0.0f, 0.0f, 0.0f};
			uint32_t last_ctl_gen = use_pose_in ? prev_fp.last_ctl_gen : 0u;
			Vec acc{0.0f, 0.0f, 0.0f};
			Vec aal{0.0f, 0.0f, 0.0f};
			int fl = flags[i];
			bool alive = (fl & 1) != 0;
			bool derelict = (fl & 2) != 0;
			bool steer = (fl & 4) != 0;
			bool use_cached_ctl = (fl & 8) != 0 && i < int(g_ship_ctl.size()) && g_ship_ctl[i].valid;
			int ortho = g_fleet_pose[i].ortho;
			if ((fl & 16) != 0) ortho = (fl >> 5) & 15; // explicit resync
			double g_load = 0.0, drive_g = 0.0;
			double thr_vis = use_pose_in ? double(prev_fp.thr_vis) : double(sc[i * 8 + 6]);
			if (!alive) {
				p = p + v * float(dt);
				double w_sq = w.squared();
				if (w_sq > 1e-10) {
					double w_len = std::sqrt(w_sq);
					gb = basis_axis_angle(w * float(1.0 / w_len), w_len * dt).mul_mat(gb);
				}
			} else {
				double ctl_burn_g = derelict ? 0.0 : (use_cached_ctl ? double(g_ship_ctl[i].burn_g) : double(sc[i * 8 + 0]));
				double alpha = derelict ? 0.0 : double(sc[i * 8 + 1]);
				double max_w = double(sc[i * 8 + 2]);
				double amax = double(sc[i * 8 + 3]);
				double rcs_a = double(sc[i * 8 + 4]);
				double max_acc = double(sc[i * 8 + 5]);
				bool has_rcs = sc[i * 8 + 7] > 0.5f;
				Vec rcs_cmd = derelict ? Vec{0.0f, 0.0f, 0.0f} : (use_cached_ctl ? g_ship_ctl[i].rcs : ctl_rcs[i]);
				if (use_cached_ctl) steer = g_ship_ctl[i].steer;
				if (derelict) steer = false;

				Vec desired_w = w;
				if (steer && alpha > 0.0) {
					desired_w = {0.0f, 0.0f, 0.0f};
					Vec fwd{-gb.z.x, -gb.z.y, -gb.z.z};
					Vec cf = use_cached_ctl ? g_ship_ctl[i].face : ctl_face[i];
					double cf_sq = cf.squared();
					Vec tgt = std::abs(cf_sq - 1.0) < 1e-4 ? cf :
							(cf_sq > 1e-12 ? cf * float(1.0 / std::sqrt(cf_sq)) : Vec{0.0f, 0.0f, -1.0f});
					Vec axis = vcross(fwd, tgt);
					double s = vlen(axis);
					double c = fwd.dot(tgt);
					Vec err_v{0.0f, 0.0f, 0.0f};
					if (s < 1e-6) {
						if (c < 0.0) err_v = gb.y * float(PI);
					} else {
						err_v = axis * float(std::atan2(s, c) / s);
					}
					Vec cu = use_cached_ctl ? g_ship_ctl[i].up : ctl_up[i];
					Vec up_des = cu - tgt * cu.dot(tgt);
					double up_sq = up_des.squared();
					if (up_sq > 1e-6) {
						double roll = signed_angle_to(gb.y, up_des * float(1.0 / std::sqrt(up_sq)), fwd);
						err_v = err_v + fwd * float(roll * (s < 0.5 ? 1.0 : 0.3));
					}
					double e_sq = err_v.squared();
					if (e_sq > 1e-10) {
						double e = std::sqrt(e_sq);
						double spd = std::min(max_w, std::min(std::sqrt(2.0 * alpha * e * 0.85), e * 5.0));
						desired_w = err_v * float(spd / e);
					}
					if (use_cached_ctl) {
						const auto &ctl = g_ship_ctl[i];
						if (ctl.ctl_gen != last_ctl_gen) {
							last_ctl_gen = ctl.ctl_gen;
							const double ff_dt = (ctl.ctl_dt > 1e-4f) ? std::max(double(ctl.ctl_dt), dt) : dt;
							if ((pf.x != 0.0f || pf.y != 0.0f || pf.z != 0.0f) && ff_dt > 0.0) {
								Vec ff = vcross(pf, tgt) * float(1.0 / ff_dt);
								last_ff = (ff.squared() < max_w * max_w) ? ff : Vec{0.0f, 0.0f, 0.0f};
							} else {
								last_ff = {0.0f, 0.0f, 0.0f};
							}
							pf = tgt;
						}
						desired_w = desired_w + last_ff;
					} else {
						if ((pf.x != 0.0f || pf.y != 0.0f || pf.z != 0.0f) && dt > 0.0) {
							Vec ff = vcross(pf, tgt) * float(1.0 / dt);
							if (ff.squared() < max_w * max_w) desired_w = desired_w + ff;
						}
						pf = tgt;
						last_ff = {0.0f, 0.0f, 0.0f};
					}
				} else {
					pf = {0.0f, 0.0f, 0.0f};
					last_ff = {0.0f, 0.0f, 0.0f};
				}
				Vec dw = desired_w - w;
				double max_dw = alpha * dt;
				double dw_sq = dw.squared();
				if (dw_sq > max_dw * max_dw) dw = dw * float(max_dw / std::sqrt(dw_sq));
				w = w + dw;
				if (dw_sq > 1e-14) {
					aal = gb.mul_t(dw * float(1.0 / std::max(dt, 1e-4)));
				}
				double w_sq = w.squared();
				if (w_sq > 1e-12) {
					double w_len = std::sqrt(w_sq);
					gb = basis_axis_angle(w * float(1.0 / w_len), w_len * dt).mul_mat(gb);
					ortho = (ortho + 1) & 15;
					if (ortho == 0) gb = gb.orthonormalized();
				}

				double burn = 0.0;
				if (ctl_burn_g > 0.0 && amax > 0.0) {
					burn = std::min(ctl_burn_g * G, amax);
					if (burn > 0.0) acc = Vec{-gb.z.x, -gb.z.y, -gb.z.z} * float(burn);
				}
				if ((rcs_cmd.x != 0.0f || rcs_cmd.y != 0.0f || rcs_cmd.z != 0.0f) && has_rcs) {
					acc = acc + gb.mul(vlimit(rcs_cmd, 1.0)) * float(rcs_a);
				}
				v = v + acc * float(dt);
				p = p + v * float(dt);
				g_load = (acc.x != 0.0f || acc.y != 0.0f || acc.z != 0.0f) ? (vlen(acc) / G) : 0.0;
				drive_g = burn / G;
				double target_thr = burn / std::max(max_acc, 0.01);
				if (std::abs(target_thr - thr_vis) < 0.001) {
					thr_vis = target_thr;
				} else {
					double f = std::min(1.0, dt * 6.0);
					thr_vis = thr_vis + (target_thr - thr_vis) * f;
				}
			}
			FleetPose &fp = g_fleet_pose[i];
			fp.pos = p; fp.prev_pos = prev_p; fp.vel = v; fp.acc = acc;
			fp.prev_bx = pbx; fp.prev_by = pby; fp.prev_bz = pbz;
			fp.bx = gb.x; fp.by = gb.y; fp.bz = gb.z;
			fp.aim = p + gb.mul(aim_off[i]);
			fp.ang = w; fp.pf = pf; fp.aal = aal;
			fp.last_ff = last_ff; fp.last_ctl_gen = last_ctl_gen;
			fp.g_load = float(g_load); fp.drive_g = float(drive_g); fp.thr_vis = float(thr_vis);
			fp.ortho = ortho;
			g_pm_pose[i] = {p, prev_p, gb.x, gb.y, gb.z};

			if (!sparse_out) {
				const int64_t o = int64_t(i) * STRIDE;
				store_v3(out, o + 0, p);
				store_v3(out, o + 1, gb.x); store_v3(out, o + 2, gb.y); store_v3(out, o + 3, gb.z);
				store_v3(out, o + 4, v); store_v3(out, o + 5, w); store_v3(out, o + 6, pf);
				store_v3(out, o + 7, aal); store_v3(out, o + 8, acc);
				store_v3(out, o + 9, Vec{float(g_load), float(drive_g), float(thr_vis)});
			}
		}
		if (sparse_out) {
			for (int k = 0; k < unpack_ids.n; ++k) {
				const int si = unpack_ids[k];
				if (unsigned(si) >= unsigned(N)) throw Invalid{};
				const FleetPose &fp = g_fleet_pose[si];
				const int64_t o = int64_t(k) * STRIDE;
				store_v3(out, o + 0, fp.pos);
				store_v3(out, o + 1, fp.bx); store_v3(out, o + 2, fp.by); store_v3(out, o + 3, fp.bz);
				store_v3(out, o + 4, fp.vel); store_v3(out, o + 5, fp.ang); store_v3(out, o + 6, fp.prev_pos);
				store_v3(out, o + 7, fp.aal); store_v3(out, o + 8, fp.acc);
				store_v3(out, o + 9, Vec{fp.g_load, fp.drive_g, fp.thr_vis});
			}
		}
		g_fleet_pose_valid = true;
		g_pm_pose_valid = true;
	} catch (...) {
		g_fleet_pose_valid = false;
		g_pm_pose_valid = false;
		gd.destroy(result);
		gd.nil(result);
	}
}

void fleet_pose_one(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(V3, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		if (a.remaining || !g_fleet_pose_valid || unsigned(si) >= g_fleet_pose.size()) throw Invalid{};
		const FleetPose &fp = g_fleet_pose[si];
		unsigned char *out = alloc_v3_bytes(result, 13);
		store_v3(out, 0, fp.pos); store_v3(out, 1, fp.bx); store_v3(out, 2, fp.by); store_v3(out, 3, fp.bz);
		store_v3(out, 4, fp.vel); store_v3(out, 5, fp.ang); store_v3(out, 6, fp.prev_pos); store_v3(out, 7, fp.acc);
		store_v3(out, 8, Vec{fp.g_load, fp.drive_g, fp.thr_vis});
		store_v3(out, 9, fp.aal);
		store_v3(out, 10, fp.prev_bx); store_v3(out, 11, fp.prev_by); store_v3(out, 12, fp.prev_bz);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Authoritative single-ship pose update (collision/breakup/destroy without rewinding fleet).
void fleet_pose_push_one(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		const Vec p = a.vector(), prev_p = a.vector(), v = a.vector();
		const Vec bx = a.vector(), by = a.vector(), bz = a.vector();
		const Vec ang = a.vector(), pf = a.vector(), aim_off = a.vector();
		if (a.remaining) throw Invalid{};
		int32_t *out = resize_result(result, 1);
		if (!g_fleet_pose_valid || unsigned(si) >= g_fleet_pose.size()) {
			out[0] = 0;
			return;
		}
		FleetPose &fp = g_fleet_pose[si];
		Mat3 gb{bx, by, bz};
		fp.pos = p;
		fp.prev_pos = prev_p;
		fp.vel = v;
		fp.prev_bx = bx; fp.prev_by = by; fp.prev_bz = bz;
		fp.bx = bx; fp.by = by; fp.bz = bz;
		fp.aim = p + gb.mul(aim_off);
		fp.ang = ang;
		fp.pf = pf;
		if (g_pm_pose_valid && unsigned(si) < g_pm_pose.size()) {
			g_pm_pose[si] = {p, prev_p, bx, by, bz};
		}
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Fast batch pull of exact [pos, bx, by, bz, vel, ang] (6 Vec3/ship) for a subset of ship indices.
void fleet_pose_batch(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(V3, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto ids = a.ints();
		if (a.remaining || !g_fleet_pose_valid) throw Invalid{};
		const int K = ids.n;
		if (K <= 0) return;
		const int N = int(g_fleet_pose.size());
		unsigned char *out = alloc_v3_bytes(result, int64_t(K) * 6);
		for (int k = 0; k < K; ++k) {
			const int si = ids[k];
			if (unsigned(si) >= unsigned(N)) throw Invalid{};
			const FleetPose &fp = g_fleet_pose[si];
			const int64_t o = int64_t(k) * 6;
			store_v3(out, o + 0, fp.pos);
			store_v3(out, o + 1, fp.bx);
			store_v3(out, o + 2, fp.by);
			store_v3(out, o + 3, fp.bz);
			store_v3(out, o + 4, fp.vel);
			store_v3(out, o + 5, fp.ang);
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Fast contiguous pull of all ships' authoritative [pos_0..N-1, vel_0..N-1].
void fleet_pose_pos_vel(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(V3, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		if (a.remaining || !g_fleet_pose_valid || g_fleet_pose.empty()) return;
		const int N = int(g_fleet_pose.size());
		unsigned char *out = alloc_v3_bytes(result, int64_t(N) * 2);
		for (int i = 0; i < N; ++i) {
			store_v3(out, i, g_fleet_pose[i].pos);
			store_v3(out, int64_t(N) + i, g_fleet_pose[i].vel);
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Export native mount state for a ship on multiplayer ownership handoff (4 floats/mount: ammo, cd, aim.xyz -> 5 floats).
void pdc_export_ship(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		if (sh.m_cnt <= 0) return;
		float *out = alloc_f32(result, int64_t(sh.m_cnt) * 5);
		for (int k = 0; k < sh.m_cnt; ++k) {
			const auto &m = g_pdc_mounts[sh.m_off + k];
			float *o = out + k * 5;
			o[0] = float(m.ammo);
			o[1] = m.cd;
			o[2] = m.aim_local.x;
			o[3] = m.aim_local.y;
			o[4] = m.aim_local.z;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 14. Persistent C++17 Crew Physiology (crew_init, crew_sync_ship,
//     crew_pull_ship, crew_step_fleet) — exact mirror of CrewMember.update_g +
//     CrewSystem._refresh_cache for seated, pressurized AI ships.
//     Speculative dry-run: ANY event (blackout, stroke, tox > 0.70, morale < 0.55,
//     unbuckled, vacuum, bleed, hypoxia, incap) leaves C++ untouched and sets
//     event_flag=1 so GDScript runs exact step_body_serial with zero RNG drift!
// ---------------------------------------------------------------------------
struct CrewSlot {
	float hp = 100.0f, fatigue = 0.0f, g_stress = 0.0f;
	float juice_level = 0.0f, toxicity = 0.0f, morale = 1.0f;
	float g_tol = 4.0f, j_disc = 1.0f, skill = 1.0f;
	int32_t flags = 0; // bit0=buckled, bit1=unconscious, bit2=bad_med_or_move
	                   // bit4=is_eng, bit5=cap_station, bit6=pilot_station, bit7=gunner_station
	                   // bit8=cap_base_match, bit9=pilot_base_match, bit10=gunner_base_match
};

struct CrewShip {
	int32_t off = 0, cnt = 0;
	float stand_in = 0.72f;
	bool dirty_out = false;
	bool id_cert_valid = false;
	double id_min_tol = 0.0;
	float id_out[10] = {};
};

static std::vector<CrewShip> g_crew_ships;
static std::vector<CrewSlot> g_crew_slots;

void crew_init(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto sh_off = a.ints(), sh_cnt = a.ints();
		auto sh_stand = a.floats();
		auto c_flts = a.floats(); // 9 per crew: hp, fat, gs, jl, tox, mor, gtol, jdisc, skill
		auto c_flags = a.ints();
		const int S = sh_off.n;
		const int C = c_flags.n;
		if (a.remaining || sh_cnt.n != S || sh_stand.n != S || c_flts.n != C * 9) throw Invalid{};
		g_crew_ships.resize(S);
		for (int i = 0; i < S; ++i) {
			if (sh_off[i] < 0 || sh_cnt[i] < 0 || sh_off[i] + sh_cnt[i] > C) throw Invalid{};
			g_crew_ships[i] = {sh_off[i], sh_cnt[i], sh_stand[i], false, false, 0.0, {}};
		}
		g_crew_slots.resize(C);
		for (int i = 0; i < C; ++i) {
			const int o = i * 9;
			g_crew_slots[i] = {
				c_flts[o], c_flts[o + 1], c_flts[o + 2],
				c_flts[o + 3], c_flts[o + 4], c_flts[o + 5],
				c_flts[o + 6], c_flts[o + 7], c_flts[o + 8],
				c_flags[i]
			};
		}
		int32_t *out = resize_result(result, 1);
		out[0] = C;
	} catch (...) {
		g_crew_ships.clear();
		g_crew_slots.clear();
		gd.destroy(result);
		gd.nil(result);
	}
}

void crew_sync_ship(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		auto c_flts = a.floats(); // 9 per crew
		auto c_flags = a.ints();
		if (a.remaining || unsigned(si) >= g_crew_ships.size()) throw Invalid{};
		auto &sh = g_crew_ships[si];
		const int C = c_flags.n;
		if (C != sh.cnt || c_flts.n != C * 9) throw Invalid{};
		for (int i = 0; i < C; ++i) {
			const int o = i * 9;
			g_crew_slots[sh.off + i] = {
				c_flts[o], c_flts[o + 1], c_flts[o + 2],
				c_flts[o + 3], c_flts[o + 4], c_flts[o + 5],
				c_flts[o + 6], c_flts[o + 7], c_flts[o + 8],
				c_flags[i]
			};
		}
		sh.dirty_out = false;
		sh.id_cert_valid = false;
		int32_t *out = resize_result(result, 1);
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void crew_pull_ship(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		if (a.remaining || unsigned(si) >= g_crew_ships.size()) throw Invalid{};
		auto &sh = g_crew_ships[si];
		if (!sh.dirty_out || sh.cnt <= 0) return;
		float *out = alloc_f32(result, int64_t(sh.cnt) * 6);
		for (int i = 0; i < sh.cnt; ++i) {
			const auto &c = g_crew_slots[sh.off + i];
			float *o = out + i * 6;
			o[0] = c.hp; o[1] = c.fatigue; o[2] = c.g_stress;
			o[3] = c.juice_level; o[4] = c.toxicity; o[5] = c.morale;
		}
		sh.dirty_out = false;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void crew_step_fleet(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto sh_idxs = a.ints();
		auto step_dts = a.floats();
		auto eff_gs = a.floats();
		auto juiced_fl = a.ints();
		auto morale_recs = a.floats();
		const int K = sh_idxs.n;
		if (a.remaining || step_dts.n != K || eff_gs.n != K || juiced_fl.n != K || morale_recs.n != K) throw Invalid{};
		if (K == 0) return;

		constexpr int STRIDE = 10;
		float *out = alloc_f32(result, int64_t(K) * STRIDE);
		CrewSlot tmp[256];

		auto eff_fn = [](const CrewSlot &c) -> double {
			if (c.hp <= 35.0f || (c.flags & 2) != 0) return 0.0;
			if (c.hp >= 75.0f && c.fatigue <= 0.0f && c.morale >= 1.0f) return double(c.skill);
			double e = double(c.skill);
			if (c.hp < 75.0f) {
				double u = std::clamp((double(c.hp) - 35.0) / 40.0, 0.0, 1.0);
				e *= 0.72 + (0.95 - 0.72) * u;
			}
			e *= (1.0 - double(c.fatigue) * 0.16);
			e *= (0.84 + double(c.morale) * 0.16);
			return std::clamp(e, 0.25, 1.25);
		};

		for (int k = 0; k < K; ++k) {
			float *o = out + k * STRIDE;
			const int si = sh_idxs[k];
			if (unsigned(si) >= g_crew_ships.size()) { o[0] = 1.0f; continue; }
			auto &sh = g_crew_ships[si];
			const int cnt = sh.cnt;
			if (cnt <= 0 || cnt > 256) { o[0] = 1.0f; continue; }
			const double dt = double(step_dts[k]);
			const double g = double(eff_gs[k]);
			const bool juiced = juiced_fl[k] != 0;
			const double mrec = double(morale_recs[k]);

			if (sh.id_cert_valid && !juiced && g >= 0.0 && g <= sh.id_min_tol) {
				std::memcpy(o, sh.id_out, sizeof(sh.id_out));
				sh.dirty_out = true;
				continue;
			}

			bool fallback = false;
			bool any_changed = false;
			bool all_id_qual = true;
			double min_id_tol = std::numeric_limits<double>::infinity();
			double peak_stress = 0.0;
			double max_tox = 0.0;
			double mor_sum = 0.0;
			int liv_cnt = 0;
			int cap_cnt = 0;
			double best_eng = 0.0;
			int eng_helpers = 0;
			double cap_eff = 0.0, cap_qual = 1.0; bool has_cap = false;
			double pil_eff = 0.0, pil_qual = 1.0; bool has_pil = false;
			double gun_eff = 0.0, gun_qual = 1.0; bool has_gun = false;

			for (int i = 0; i < cnt; ++i) {
				CrewSlot c = g_crew_slots[sh.off + i];
				if (c.hp <= 0.0f) {
					tmp[i] = c;
					continue;
				}
				// Must be buckled, conscious, no medical/vacuum/movement active
				// (incapacitated conscious crew with hp <= 35 follow identical update_g math and eff_fn already zeroes them).
				if ((c.flags & 1) == 0 || (c.flags & 2) != 0 || (c.flags & 4) != 0) {
					fallback = true;
					break;
				}
				const float prev_fat = c.fatigue;
				// Exact mirror of CrewMember.update_g() for buckled conscious crew
				if (!juiced && c.juice_level <= 0.0f && c.toxicity <= 0.0f && c.g_stress <= 0.0f) {
					double base_tol = std::max(1.5, double(c.g_tol) - double(c.fatigue) * 0.6);
					if (g <= base_tol) {
						if (g < 1.5 && c.fatigue > 0.0f) {
							c.fatigue = float(std::max(0.0, double(c.fatigue) - dt * 0.006));
						}
					} else {
						// Enter full path below
						goto full_g;
					}
				} else {
				full_g:
					double prev_juice = double(c.juice_level);
					if (juiced) {
						c.juice_level = float(std::min(1.0, prev_juice + 0.5 * dt));
						double dose = 0.0009 + std::max(0.0, g - 2.0) * 0.00055;
						c.toxicity = float(std::min(1.0, double(c.toxicity) + dt * dose / double(c.j_disc)));
					} else {
						c.juice_level = float(std::max(0.0, prev_juice - 0.16 * dt));
						if (prev_juice > 0.35 && double(c.juice_level) < prev_juice) {
							c.fatigue = float(std::min(1.0, double(c.fatigue) + dt * 0.012));
						}
						c.toxicity = float(std::max(0.0, double(c.toxicity) - dt * 0.0045));
					}
					double j_bonus = (6.0 * (1.0 + (double(c.j_disc) - 1.0) * 0.4) - double(c.toxicity) * 3.2) * double(c.juice_level);
					double tol = std::max(1.5, double(c.g_tol) + j_bonus - double(c.fatigue) * 0.6);
					if (g > tol) {
						double rate = (c.juice_level > 0.5f) ? 0.45 : 0.6;
						c.g_stress = float(double(c.g_stress) + (g - tol) * dt * rate);
						c.fatigue = float(std::min(1.0, double(c.fatigue) + (g - tol) * dt * 0.007));
					} else {
						c.g_stress = float(std::max(0.0, double(c.g_stress) - dt * (0.9 + (tol - g) * 0.15)));
						if (g < 1.5 && c.juice_level < 0.2f) {
							c.fatigue = float(std::max(0.0, double(c.fatigue) - dt * 0.006));
						}
					}
					if (c.g_stress > 8.0f || c.toxicity > 0.70f) {
						fallback = true;
						break;
					}
				}
				if (c.g_stress > 0.0f && double(c.g_stress) > peak_stress) peak_stress = double(c.g_stress);
				if (double(c.toxicity) > max_tox) max_tox = double(c.toxicity);
				if (c.fatigue != prev_fat) any_changed = true;
				if (c.morale < 1.0f) {
					c.morale = float(std::min(1.0, double(c.morale) + mrec));
					any_changed = true;
				}
				if (all_id_qual) {
					if (c.fatigue == 0.0f && c.g_stress == 0.0f && c.toxicity == 0.0f && c.juice_level == 0.0f && c.morale == 1.0f) {
						const double bt = std::max(1.5, double(c.g_tol));
						if (bt < min_id_tol) min_id_tol = bt;
					} else {
						all_id_qual = false;
					}
				}
				tmp[i] = c;
				++liv_cnt;
				mor_sum += double(c.morale);
				if (c.hp > 35.0f) {
					++cap_cnt;
					const int fl = c.flags;
					if ((fl & (16 | 32 | 64 | 128)) != 0) {
						double ef = eff_fn(c);
						if (fl & 16) {
							if (ef > best_eng) best_eng = ef;
							++eng_helpers;
						}
						if (fl & 32) { has_cap = true; cap_eff = ef; cap_qual = (fl & 256) ? 1.0 : double(sh.stand_in); }
						if (fl & 64) { has_pil = true; pil_eff = ef; pil_qual = (fl & 512) ? 1.0 : double(sh.stand_in); }
						if (fl & 128) { has_gun = true; gun_eff = ef; gun_qual = (fl & 1024) ? 1.0 : double(sh.stand_in); }
					}
				}
			}

			const double avg_mor = (liv_cnt > 0) ? (mor_sum / double(liv_cnt)) : 0.0;
			if (fallback || liv_cnt == 0 || cap_cnt == 0 || avg_mor < 0.55) {
				sh.id_cert_valid = false;
				o[0] = 1.0f;
				continue;
			}
			// Commit updated crew state
			for (int i = 0; i < cnt; ++i) g_crew_slots[sh.off + i] = tmp[i];
			sh.dirty_out = true;

			double eng_f = (eng_helpers > 0) ? std::clamp(best_eng + std::min(eng_helpers - 1, 2) * 0.05, 0.0, 1.2) : 0.0;
			double cmd_f = 1.0, cap_f = 0.0;
			if (has_cap) {
				cmd_f = 1.0 + 0.07 * cap_qual * std::clamp(cap_eff, 0.4, 1.2);
				cap_f = std::clamp(cap_qual * cap_eff, 0.2, 1.25);
			}
			double pil_f = has_pil ? std::clamp(pil_qual * pil_eff * cmd_f, 0.2, 1.25) : 0.0;
			double gun_f = has_gun ? std::clamp(gun_qual * gun_eff * cmd_f, 0.2, 1.25) : 0.0;

			o[0] = 0.0f;
			o[1] = float(peak_stress);
			o[2] = float(max_tox);
			o[3] = float(avg_mor);
			o[4] = float(eng_f);
			o[5] = float(cmd_f);
			o[6] = float(cap_f);
			o[7] = float(pil_f);
			o[8] = float(gun_f);
			o[9] = any_changed ? 1.0f : 0.0f;
			if (!any_changed && all_id_qual && std::isfinite(min_id_tol)) {
				sh.id_cert_valid = true;
				sh.id_min_tol = min_id_tol;
				std::memcpy(sh.id_out, o, sizeof(sh.id_out));
			} else {
				sh.id_cert_valid = false;
			}
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// Persistent C++17 Railgun Fleet (zero per-tick GDScript mount packing!)
// ---------------------------------------------------------------------------
struct RailMountState {
	int32_t ship_idx = 0;
	uint8_t flags = 0; // 1=is_turret, 2=coast_only
	float inv_reload = 0.25f;
	float charge = 1.0f;
	float eff = 1.0f;
	Vec normal{0, 1, 0};
	Vec stow{0, 0, -1};
	Vec aim{0, 0, -1};
	Vec last_posed{0, 0, -1};
	Vec cmd_dir{0, 0, 0};
	bool has_cmd = false;
	bool powered_sec = true;
};

static std::vector<RailMountState> g_rail_mounts;
static std::vector<int32_t> g_rail_par_lists[3];
static bool g_rail_par_valid = false;

void rail_init_fleet(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto m_ship = a.ints(), m_flags = a.ints();
		auto m_inv_rel = a.floats();
		auto m_norm = a.vectors(), m_stow = a.vectors();
		auto m_chg = a.floats();
		const int M = m_ship.n;
		if (a.remaining || m_flags.n != M || m_inv_rel.n != M || m_norm.n != M || m_stow.n != M || m_chg.n != M) throw Invalid{};
		g_rail_mounts.assign(M, RailMountState{});
		g_rail_par_valid = false;
		for (int i = 0; i < 3; ++i) g_rail_par_lists[i].clear();
		for (int i = 0; i < M; ++i) {
			auto &rm = g_rail_mounts[i];
			rm.ship_idx = m_ship[i];
			rm.flags = uint8_t(m_flags[i] & 0xFF);
			rm.inv_reload = m_inv_rel[i];
			rm.charge = m_chg[i];
			rm.eff = 1.0f;
			rm.normal = m_norm[i];
			rm.stow = m_stow[i];
			rm.aim = m_stow[i];
			rm.last_posed = m_stow[i];
			rm.cmd_dir = {0, 0, 0};
			rm.has_cmd = false;
			rm.powered_sec = true;
		}
		int32_t *out = resize_result(result, 1);
		out[0] = M;
	} catch (...) {
		g_rail_mounts.clear();
		g_rail_par_valid = false;
		for (int i = 0; i < 3; ++i) g_rail_par_lists[i].clear();
		gd.destroy(result);
		gd.nil(result);
	}
}

void rail_step_fleet(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const double dt = a.scalar();
		const int parity = a.signed_int();
		const int stride = std::max(1, a.count());
		auto sh_flags = a.ints(); // bit 0=alive&!derelict, 1=lod_near, 2=is_player
		auto sh_pwr = a.floats(), sh_gf = a.floats();
		auto d_ids = a.ints();
		auto d_chg = a.floats(), d_eff = a.floats();
		auto d_cmd = a.vectors();
		auto d_fl = a.ints(); // bit 0=powered_sec, 1=set_charge, 2=set_eff, 3=set_cmd
		if (a.remaining || !g_fleet_pose_valid) throw Invalid{};
		const int S = sh_flags.n;
		const int D = d_ids.n;
		if (sh_pwr.n != S || sh_gf.n != S || d_chg.n != D || d_eff.n != D || d_cmd.n != D || d_fl.n != D)
			throw Invalid{};
		const int M = int(g_rail_mounts.size());
		for (int k = 0; k < D; ++k) {
			const int mi = d_ids[k];
			if (unsigned(mi) >= unsigned(M)) continue;
			auto &rm = g_rail_mounts[mi];
			const int dfl = d_fl[k];
			rm.powered_sec = (dfl & 1) != 0;
			if (dfl & 2) rm.charge = d_chg[k];
			if (dfl & 4) rm.eff = d_eff[k];
			if (dfl & 8) {
				rm.cmd_dir = d_cmd[k];
				rm.has_cmd = (rm.cmd_dir.x != 0.0f || rm.cmd_dir.y != 0.0f || rm.cmd_dir.z != 0.0f);
			}
		}
		static std::vector<float> out_buf;
		out_buf.clear();
		constexpr double TURRET_ARC_COS = -0.1;
		constexpr double TURRET_TRAVERSE = 0.4;
		constexpr double RAIL_ARC_CHARGE = 0.80;
		constexpr double COAST_G = 0.05;
		const int pose_n = int(g_fleet_pose.size());
		const bool use_par3 = (stride == 3 && parity >= 0 && parity < 3);
		if (use_par3 && !g_rail_par_valid) {
			for (int p = 0; p < 3; ++p) g_rail_par_lists[p].clear();
			for (int mi = 0; mi < M; ++mi) {
				const int si = g_rail_mounts[mi].ship_idx;
				if (si >= 0) g_rail_par_lists[si % 3].push_back(mi);
			}
			g_rail_par_valid = true;
		}
		const int iter_n = use_par3 ? int(g_rail_par_lists[parity].size()) : M;
		const int32_t *par_ptr = use_par3 ? g_rail_par_lists[parity].data() : nullptr;
		for (int idx = 0; idx < iter_n; ++idx) {
			const int mi = use_par3 ? par_ptr[idx] : idx;
			auto &rm = g_rail_mounts[mi];
			const int si = rm.ship_idx;
			if (si < 0 || si >= S || si >= pose_n) continue;
			if (!use_par3 && parity >= 0 && (si % stride) != parity) continue;
			const int sfl = sh_flags[si];
			if ((sfl & 1) == 0) continue;
			const bool pose_vis = (sfl & 2) != 0;
			const bool is_pl = (sfl & 4) != 0;
			const double p = double(sh_pwr[si]);
			const bool powered = p > 0.0 && rm.powered_sec;
			const bool is_turret = (rm.flags & 1) != 0;
			const bool coast_only = (rm.flags & 2) != 0;
			double charge = double(rm.charge);
			const double old_charge = charge;
			Vec aim = rm.aim;
			int ofl = 0;
			if (!powered) {
				if (charge > 0.0) {
					charge = std::max(0.0, charge - dt * 0.5);
					rm.charge = float(charge);
					if (pose_vis || is_pl || charge <= 0.0) ofl |= 16;
				}
			} else {
				const bool charging = charge < 1.0;
				const auto &fp = g_fleet_pose[si];
				const bool slew_locked = coast_only && double(fp.drive_g) > COAST_G;
				const bool moving = is_turret && !slew_locked &&
					(rm.has_cmd || aim.x != rm.stow.x || aim.y != rm.stow.y || aim.z != rm.stow.z);
				if (charging || moving) {
					const double eff = double(rm.eff);
					if (eff > 0.0) {
						if (charging) {
							const double gf = double(sh_gf[si]);
							if (gf > 0.0) {
								charge = std::min(1.0, charge + dt * double(rm.inv_reload) * p * eff * (0.5 + 0.5 * gf));
								rm.charge = float(charge);
								if (charge >= RAIL_ARC_CHARGE && pose_vis) ofl |= 4;
								if (charge >= 1.0 || pose_vis || is_pl || (old_charge < 0.25 && charge >= 0.25)) ofl |= 16;
							}
						}
						if (moving) {
							Vec desired = rm.stow;
							if (rm.has_cmd) {
								const Vec ldir{fp.bx.dot(rm.cmd_dir), fp.by.dot(rm.cmd_dir), fp.bz.dot(rm.cmd_dir)};
								desired = clamp_to_cone(ldir, rm.normal, TURRET_ARC_COS);
							}
							if (aim.x != desired.x || aim.y != desired.y || aim.z != desired.z) {
								if (double(aim.dot(desired)) > 0.9999999) {
									aim = desired;
								} else {
									aim = rotate_toward(aim, desired, TURRET_TRAVERSE * eff * dt);
								}
								rm.aim = aim;
								ofl |= 1;
								const bool at_stow = (aim.x == rm.stow.x && aim.y == rm.stow.y && aim.z == rm.stow.z);
								if (pose_vis && (is_pl || at_stow || double(aim.dot(rm.last_posed)) < 0.999975)) {
									rm.last_posed = aim;
									ofl |= 2;
								}
							}
						}
					}
				}
			}
			if (ofl != 0) {
				out_buf.push_back(float(mi));
				out_buf.push_back(rm.charge);
				out_buf.push_back(aim.x);
				out_buf.push_back(aim.y);
				out_buf.push_back(aim.z);
				out_buf.push_back(float(ofl));
			}
		}
		if (!out_buf.empty()) {
			float *out = alloc_f32(result, int64_t(out_buf.size()));
			std::memcpy(out, out_buf.data(), out_buf.size() * sizeof(float));
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Batch-steps railgun charging & turret slew across all active railguns in 1 native call,
// reading ship bases directly from g_fleet_pose (exact 1:1 parity with Railgun.update_all).
// Inputs: dt, r_sidx, r_flags, r_sc(5/gun: charge, inv_reload, p, gf, eff),
//         r_aim, r_cmd, r_norm, r_stow, r_lpos.
// Output: PackedFloat32Array (5 floats/gun: new_charge, aim_x, aim_y, aim_z, out_flags).
void batch_railguns(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const double dt = a.scalar();
		auto r_sidx = a.ints();
		auto r_flags = a.ints();
		auto r_sc = a.floats();
		auto r_aim = a.vectors();
		auto r_cmd = a.vectors();
		auto r_norm = a.vectors();
		auto r_stow = a.vectors();
		auto r_lpos = a.vectors();
		if (a.remaining) throw Invalid{};
		const int ng = r_sidx.n;
		if (ng <= 0) return;
		if (r_flags.n != ng || r_sc.n != ng * 5 || r_aim.n != ng || r_cmd.n != ng ||
				r_norm.n != ng || r_stow.n != ng || r_lpos.n != ng || !g_fleet_pose_valid)
			throw Invalid{};
		float *out = alloc_f32(result, int64_t(ng) * 5);
		constexpr double TURRET_ARC_COS = -0.1;
		constexpr double TURRET_TRAVERSE = 0.4;
		constexpr double RAIL_ARC_CHARGE = 0.80;
		const int pose_n = int(g_fleet_pose.size());
		for (int i = 0; i < ng; ++i) {
			const int fl = r_flags[i];
			const bool powered = (fl & 1) != 0;
			const bool is_turret = (fl & 2) != 0;
			const bool slew_locked = (fl & 4) != 0;
			const bool has_cmd = (fl & 8) != 0;
			const bool pose_vis = (fl & 16) != 0;
			const bool is_pl = (fl & 32) != 0;
			const int so = i * 5;
			double charge = double(r_sc[so]);
			Vec aim = r_aim[i];
			int ofl = 0;
			if (!powered) {
				if (charge > 0.0) {
					charge = std::max(0.0, charge - dt * 0.5);
					ofl |= 8; // not idle
				}
			} else {
				const bool charging = charge < 1.0;
				const Vec stow = r_stow[i];
				const bool moving = is_turret && !slew_locked &&
					(has_cmd || aim.x != stow.x || aim.y != stow.y || aim.z != stow.z);
				if (charging || moving) {
					if (charging || is_turret) ofl |= 8;
					const double eff = double(r_sc[so + 4]);
					if (eff > 0.0) {
						if (charging) {
							const double gf = double(r_sc[so + 3]);
							if (gf > 0.0) {
								charge = std::min(1.0, charge + dt * double(r_sc[so + 1]) * double(r_sc[so + 2]) * eff * (0.5 + 0.5 * gf));
								if (charge >= RAIL_ARC_CHARGE && pose_vis) ofl |= 4; // emit_arc
							}
						}
						if (moving) {
							Vec desired = stow;
							if (has_cmd) {
								const int si = r_sidx[i];
								if (si < 0 || si >= pose_n) throw Invalid{};
								const auto &fp = g_fleet_pose[si];
								const Vec cmd = r_cmd[i];
								// inv_gb * cmd = (bx.dot(cmd), by.dot(cmd), bz.dot(cmd))
								const Vec ldir{fp.bx.dot(cmd), fp.by.dot(cmd), fp.bz.dot(cmd)};
								desired = clamp_to_cone(ldir, r_norm[i], TURRET_ARC_COS);
							}
							if (aim.x != desired.x || aim.y != desired.y || aim.z != desired.z) {
								if (double(aim.dot(desired)) > 0.9999999) {
									aim = desired;
								} else {
									aim = rotate_toward(aim, desired, TURRET_TRAVERSE * eff * dt);
								}
								ofl |= 1; // aim_changed
								const bool at_stow = (aim.x == stow.x && aim.y == stow.y && aim.z == stow.z);
								if (pose_vis && (is_pl || at_stow || double(aim.dot(r_lpos[i])) < 0.999975)) {
									ofl |= 2; // pose_dirty
								}
							}
						}
					}
				} else if (is_turret) {
					// Powered turrets never go idle: subsequent cmd_dir updates must traverse immediately.
					ofl |= 8;
				}
			}
			float *o = out + i * 5;
			o[0] = float(charge);
			o[1] = aim.x;
			o[2] = aim.y;
			o[3] = aim.z;
			o[4] = float(ofl);
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 16. Exact O(N^2) FleetCommander / PdcNetwork / ShipAI native kernels:
//     Eliminate every GDScript O(N^2) loop with 1:1 full-fleet math (no caps
//     or stride approximations).
// ---------------------------------------------------------------------------

// Exact greedy wingman pairing: returns flat [a0, b0, a1, b1, ...].
// Matches Godot single-precision Vector3::distance_to promoted to GDScript float64.
void cmd_pair_pool(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto pos = a.vectors();
		auto cls = a.ints();
		auto stealth = a.ints();
		const int N = pos.n;
		if (a.remaining || cls.n != N || stealth.n != N) throw Invalid{};
		if (N < 2) return;
		std::vector<uint8_t> used(N, 0);
		std::vector<int32_t> pairs;
		pairs.reserve(N);
		for (int i = 0; i < N; ++i) {
			if (used[i]) continue;
			const Vec ap = pos[i];
			const int ac = cls[i], ast = stealth[i];
			int best_j = -1;
			double best_cost = std::numeric_limits<double>::infinity();
			for (int j = i + 1; j < N; ++j) {
				if (used[j]) continue;
				const Vec bp = pos[j];
				const float dx = bp.x - ap.x, dy = bp.y - ap.y, dz = bp.z - ap.z;
				double cost = double(std::sqrt(dx * dx + dy * dy + dz * dz));
				if (ast != stealth[j]) cost += 80000.0;
				else if (ac != cls[j]) cost += 12000.0;
				if (cost < best_cost) {
					best_cost = cost;
					best_j = j;
				}
			}
			if (best_j >= 0 && best_cost < 65000.0) {
				used[i] = 1;
				used[best_j] = 1;
				pairs.push_back(i);
				pairs.push_back(best_j);
			}
		}
		if (!pairs.empty()) {
			int32_t *out = resize_result(result, int64_t(pairs.size()));
			std::memcpy(out, pairs.data(), pairs.size() * sizeof(int32_t));
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact greedy target assignment over all free ships x all targets.
// Uses float32 Vector3::distance_to and float64 target scores for 1:1 GDScript parity.
void cmd_assign_targets(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto free_pos = a.vectors();
		auto tgt_pos = a.vectors();
		auto tgt_sc = a.doubles();
		auto tgt_cnt_in = a.ints();
		const int cap = a.count();
		const int F = free_pos.n, T = tgt_pos.n;
		if (a.remaining || tgt_sc.n != T || tgt_cnt_in.n != T) throw Invalid{};
		if (F == 0) return;
		std::vector<int32_t> cnt(T);
		for (int t = 0; t < T; ++t) cnt[t] = tgt_cnt_in[t];
		int32_t *out = resize_result(result, F);
		bool simd_ok = (T >= 8 && F >= 4 && flip_simd_level() >= 1);
		if (simd_ok) {
			for (int t = 0; t < T; ++t) {
				if (!std::isfinite(tgt_sc[t]) || tgt_sc[t] < 0.0) { simd_ok = false; break; }
			}
		}
#if FLEET_HAVE_X86_AVX2
		if (simd_ok) {
			const int simd_lvl = flip_simd_level();
			const int H = (simd_lvl >= 2) ? 8 : 4;
			const int len = ((T + H - 1) / H) * H;
			alignas(64) std::vector<float> tx(size_t(len) + 16, 0.0f), ty(size_t(len) + 16, 0.0f), tz(size_t(len) + 16, 0.0f);
			alignas(64) std::vector<double> sc(size_t(len) + 8, -1.0);
			auto align_ptr_f = [](float *p) -> float * {
				uintptr_t a = (reinterpret_cast<uintptr_t>(p) + 63u) & ~uintptr_t(63u);
				return reinterpret_cast<float *>(a);
			};
			auto align_ptr_d = [](double *p) -> double * {
				uintptr_t a = (reinterpret_cast<uintptr_t>(p) + 63u) & ~uintptr_t(63u);
				return reinterpret_cast<double *>(a);
			};
			float *ptx = align_ptr_f(tx.data()), *pty = align_ptr_f(ty.data()), *ptz = align_ptr_f(tz.data());
			double *psc = align_ptr_d(sc.data());
			for (int t = 0; t < T; ++t) {
				const Vec tp = tgt_pos[t];
				ptx[t] = tp.x; pty[t] = tp.y; ptz[t] = tp.z;
				psc[t] = (cnt[t] < cap) ? tgt_sc[t] : -1.0;
			}
			for (int t = T; t < len; ++t) { ptx[t] = 0.0f; pty[t] = 0.0f; ptz[t] = 0.0f; psc[t] = -1.0; }
			if (simd_lvl >= 2) cmd_assign_targets_avx512(free_pos, ptx, pty, ptz, psc, cnt.data(), len, cap, out);
			else cmd_assign_targets_avx2(free_pos, ptx, pty, ptz, psc, cnt.data(), len, cap, out);
			return;
		}
#endif
		for (int fi = 0; fi < F; ++fi) {
			const Vec sp = free_pos[fi];
			int pick = -1;
			double pick_v = -1.0;
			for (int ti = 0; ti < T; ++ti) {
				if (cnt[ti] >= cap) continue;
				const Vec tp = tgt_pos[ti];
				const float dx = tp.x - sp.x, dy = tp.y - sp.y, dz = tp.z - sp.z;
				const double dist = double(std::sqrt(dx * dx + dy * dy + dz * dz));
				const double v = tgt_sc[ti] / (1.0 + dist * 0.00004);
				if (v > pick_v) {
					pick_v = v;
					pick = ti;
				}
			}
			out[fi] = pick;
			if (pick >= 0) ++cnt[pick];
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact rescue-escort assignment over all patients x all escorts.
// Uses float32 Vector3::distance_to and float64 base scores for 1:1 GDScript parity.
void cmd_assign_rescue(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto pat_pos = a.vectors();
		auto pat_is_flag = a.ints();
		auto esc_pos = a.vectors();
		auto esc_base = a.doubles();
		const int reserve_flag = a.count();
		const int P = pat_pos.n, E = esc_pos.n;
		if (a.remaining || pat_is_flag.n != P || esc_base.n != E) throw Invalid{};
		if (P == 0) return;
		std::vector<uint8_t> used(E, 0);
		int used_cnt = 0;
		int32_t *out = resize_result(result, P);
		for (int pi = 0; pi < P; ++pi) {
			const Vec pp = pat_pos[pi];
			const bool is_flag = pat_is_flag[pi] != 0;
			int best_e = -1;
			double best_sc = -1e9;
			for (int ei = 0; ei < E; ++ei) {
				if (used[ei]) continue;
				if ((E - used_cnt) <= 1 && reserve_flag != 0 && !is_flag) continue;
				const Vec ep = esc_pos[ei];
				const float dx = pp.x - ep.x, dy = pp.y - ep.y, dz = pp.z - ep.z;
				const double d = double(std::sqrt(dx * dx + dy * dy + dz * dz));
				const double sc = esc_base[ei] - d * 0.0002;
				if (sc > best_sc) {
					best_sc = sc;
					best_e = ei;
				}
			}
			out[pi] = best_e;
			if (best_e >= 0) {
				used[best_e] = 1;
				++used_cnt;
			}
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact nearest command-ship assignment for PdcNetwork.refresh().
void pdc_net_assign(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto own_pos = a.vectors();
		auto own_link = a.ints();
		auto cmd_pos = a.vectors();
		auto cmd_own_idx = a.ints();
		const double range_sq = a.scalar();
		const int N = own_pos.n, C = cmd_pos.n;
		if (a.remaining || own_link.n != N || cmd_own_idx.n != C) throw Invalid{};
		if (N == 0) return;
		int32_t *out = resize_result(result, N);
		for (int i = 0; i < N; ++i) {
			if (C == 0 || own_link[i] == 0) {
				out[i] = -1;
				continue;
			}
			const Vec sp = own_pos[i];
			int best_ci = -1;
			double best_d2 = range_sq;
			for (int ci = 0; ci < C; ++ci) {
				if (cmd_own_idx[ci] == i) {
					best_ci = ci;
					best_d2 = 0.0;
					break;
				}
				const Vec cp = cmd_pos[ci];
				const float dx = cp.x - sp.x, dy = cp.y - sp.y, dz = cp.z - sp.z;
				const double d2 = double(dx * dx + dy * dy + dz * dz);
				if (d2 <= best_d2) {
					best_d2 = d2;
					best_ci = ci;
				}
			}
			out[i] = best_ci;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact batch threat-axis computation matching FleetTactics.compute_threat_axis_fast
// (float32 Vector3 arithmetic order & normalization).
void cmd_threat_axes(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(V3, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto prot_pos = a.vectors(), prot_vel = a.vectors(), prot_prev = a.vectors();
		auto prot_bidx = a.ints();
		auto en_pos = a.vectors();
		auto en_w = a.floats();
		auto tp_pos = a.vectors(), tp_vel = a.vectors();
		auto tp_tgt = a.ints();
		const Vec fallback = a.vector();
		const int P = prot_pos.n, E = en_pos.n, T = tp_pos.n;
		if (a.remaining || prot_vel.n != P || prot_prev.n != P || prot_bidx.n != P ||
				en_w.n != E || tp_vel.n != T || tp_tgt.n != T) throw Invalid{};
		if (P == 0) return;
		auto norm32 = [](Vec v) -> Vec {
			const float l2 = v.x * v.x + v.y * v.y + v.z * v.z;
			if (l2 == 0.0f) return {0.0f, 0.0f, 0.0f};
			const float l = std::sqrt(l2);
			return {v.x / l, v.y / l, v.z / l};
		};
		const Vec fb_n = norm32(fallback);
		unsigned char *out = alloc_v3_bytes(result, P);
		auto seed_torps = [&](int pi) -> Vec {
			const Vec pp = prot_pos[pi], pv = prot_vel[pi];
			const int pb = prot_bidx[pi];
			Vec vec{0.0f, 0.0f, 0.0f};
			for (int ti = 0; ti < T; ++ti) {
				const Vec rel = tp_pos[ti] - pp;
				const float d2f = rel.x * rel.x + rel.y * rel.y + rel.z * rel.z;
				const double d2 = double(d2f);
				if (d2 < 100.0 || d2 > 1296000000.0) continue;
				const bool aimed = (pb >= 0 && tp_tgt[ti] == pb);
				if (!aimed && d2 > 324000000.0) continue;
				const double d = std::sqrt(d2);
				const float df = float(d);
				const Vec dir{rel.x / df, rel.y / df, rel.z / df};
				const Vec dv = tp_vel[ti] - pv;
				const double closing = -double(dv.x * dir.x + dv.y * dir.y + dv.z * dir.z);
				if (!aimed && closing < 50.0) continue;
				const double eta = d / std::max(closing, 350.0);
				const float w = float((aimed ? 5.0 : 1.8) / std::max(eta, 2.5));
				vec.x += dir.x * w; vec.y += dir.y * w; vec.z += dir.z * w;
			}
			return vec;
		};
		auto finish_axis = [&](int pi, Vec vec) {
			const Vec prev_ax = prot_prev[pi];
			const float v2 = vec.x * vec.x + vec.y * vec.y + vec.z * vec.z;
			const Vec desired = (double(v2) > 1e-6) ? norm32(vec) : fb_n;
			Vec res = desired;
			const float prev_l2 = prev_ax.x * prev_ax.x + prev_ax.y * prev_ax.y + prev_ax.z * prev_ax.z;
			if (double(prev_l2) > 0.5) {
				const Vec bl{
					prev_ax.x + (desired.x - prev_ax.x) * 0.45f,
					prev_ax.y + (desired.y - prev_ax.y) * 0.45f,
					prev_ax.z + (desired.z - prev_ax.z) * 0.45f
				};
				const float bl2 = bl.x * bl.x + bl.y * bl.y + bl.z * bl.z;
				if (double(bl2) > 1e-6) res = norm32(bl);
			}
			store_v3(out, pi, res);
		};
		int pi = 0;
#if FLEET_HAVE_X86_AVX2
		const int simd_lvl = flip_simd_level();
		if (simd_lvl >= 2 && E > 0) {
			for (; pi + 8 <= P; pi += 8) {
				Vec acc8[8], pp8[8];
				for (int j = 0; j < 8; ++j) { acc8[j] = seed_torps(pi + j); pp8[j] = prot_pos[pi + j]; }
				cmd_threat_axes_enemy_avx512(acc8, pp8, en_pos, en_w);
				for (int j = 0; j < 8; ++j) finish_axis(pi + j, acc8[j]);
			}
		} else if (simd_lvl == 1 && E > 0) {
			for (; pi + 4 <= P; pi += 4) {
				Vec acc4[4], pp4[4];
				for (int j = 0; j < 4; ++j) { acc4[j] = seed_torps(pi + j); pp4[j] = prot_pos[pi + j]; }
				cmd_threat_axes_enemy_avx2(acc4, pp4, en_pos, en_w);
				for (int j = 0; j < 4; ++j) finish_axis(pi + j, acc4[j]);
			}
		}
#endif
		for (; pi < P; ++pi) {
			const Vec pp = prot_pos[pi];
			Vec vec = seed_torps(pi);
			for (int ei = 0; ei < E; ++ei) {
				const Vec rel = en_pos[ei] - pp;
				const float d2f = rel.x * rel.x + rel.y * rel.y + rel.z * rel.z;
				const double d2 = double(d2f);
				if (d2 < 100.0) continue;
				const double d = std::sqrt(d2);
				const float df = float(d);
				const float w = float(double(en_w[ei]) / (1.0 + d * 0.0000625));
				vec.x += (rel.x / df) * w;
				vec.y += (rel.y / df) * w;
				vec.z += (rel.z / df) * w;
			}
			finish_axis(pi, vec);
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact friendly-fire segment check over all friendly ships in C++17.
void ai_line_clear(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const Vec from = a.vector(), to = a.vector(), self_p = a.vector();
		const double max_rad = a.scalar();
		auto apos = a.vectors();
		auto arad = a.floats();
		const int N = apos.n;
		if (a.remaining || arad.n != N) throw Invalid{};
		int32_t *out = resize_result(result, 1);
		const Vec ab = to - from;
		const double l2 = double(ab.x * ab.x + ab.y * ab.y + ab.z * ab.z);
		if (l2 < 1e-6) { out[0] = 1; return; }
		const double inv_l2 = 1.0 / l2;
		const float pad = float(max_rad * 1.25);
		const float lo_x = std::min(from.x, to.x) - pad, hi_x = std::max(from.x, to.x) + pad;
		const float lo_y = std::min(from.y, to.y) - pad, hi_y = std::max(from.y, to.y) + pad;
		const float lo_z = std::min(from.z, to.z) - pad, hi_z = std::max(from.z, to.z) + pad;
		for (int i = 0; i < N; ++i) {
			const Vec op = apos[i];
			if (op.x < lo_x || op.x > hi_x || op.y < lo_y || op.y > hi_y || op.z < lo_z || op.z > hi_z) continue;
			if (op.x == self_p.x && op.y == self_p.y && op.z == self_p.z) continue;
			const Vec ap = op - from;
			const double u = std::clamp(double(ap.x * ab.x + ap.y * ab.y + ap.z * ab.z) * inv_l2, 0.0, 1.0);
			const float uf = float(u);
			const Vec diff{ap.x - ab.x * uf, ap.y - ab.y * uf, ap.z - ab.z * uf};
			const double cr = double(arad[i]) * 1.2;
			if (double(diff.x * diff.x + diff.y * diff.y + diff.z * diff.z) < cr * cr) {
				out[0] = 0;
				return;
			}
		}
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact full-fleet turret target candidate prefilter (returns indices sorted by ascending
// float32 distance_squared_to; uses conservative -1e-4 arc margin so GDScript verifies exact boundary).
void ai_turret_cands(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const Vec pos = a.vector(), mp = a.vector();
		const Vec ix = a.vector(), iy = a.vector(), iz = a.vector(); // columns of ship.sim_inv_basis
		const Vec rnorm = a.vector();
		const double min_cos = a.scalar(), max_range = a.scalar();
		auto epos = a.vectors();
		if (a.remaining) throw Invalid{};
		const double max_d2 = max_range * max_range;
		const double safe_cos = min_cos - 1e-4;
		static thread_local std::vector<uint64_t> keys;
		keys.clear();
		const int E = epos.n;
		for (int i = 0; i < E; ++i) {
			const Vec op = epos[i];
			const float dx = pos.x - op.x, dy = pos.y - op.y, dz = pos.z - op.z;
			const float d2f = dx * dx + dy * dy + dz * dz;
			const double d2 = double(d2f);
			if (d2 >= max_d2) continue;
			const Vec rel = op - mp;
			const double rd2 = double(rel.x * rel.x + rel.y * rel.y + rel.z * rel.z);
			if (rd2 <= 1.0) continue;
			const float rd = float(std::sqrt(rd2));
			const Vec rdir{rel.x / rd, rel.y / rd, rel.z / rd};
			const Vec ldir{
				ix.x * rdir.x + iy.x * rdir.y + iz.x * rdir.z,
				ix.y * rdir.x + iy.y * rdir.y + iz.y * rdir.z,
				ix.z * rdir.x + iy.z * rdir.y + iz.z * rdir.z
			};
			if (double(ldir.x * rnorm.x + ldir.y * rnorm.y + ldir.z * rnorm.z) >= safe_cos) {
				uint32_t d2_bits = 0;
				std::memcpy(&d2_bits, &d2f, sizeof(uint32_t));
				keys.push_back((uint64_t(d2_bits) << 32) | uint32_t(i));
			}
		}
		if (keys.empty()) return;
		std::sort(keys.begin(), keys.end());
		int32_t *out = resize_result(result, int64_t(keys.size()));
		for (size_t k = 0; k < keys.size(); ++k) out[k] = int32_t(keys[k] & 0xFFFFFFFFu);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact nearest position index (thread-safe, float32 distance_squared_to parity).
void ai_nearest_pos(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const Vec pos = a.vector();
		auto pts = a.vectors();
		if (a.remaining) throw Invalid{};
		int32_t *out = resize_result(result, 1);
		const int N = pts.n;
		int best_i = -1;
		double best_d2 = std::numeric_limits<double>::infinity();
		for (int i = 0; i < N; ++i) {
			const Vec p = pts[i];
			const float dx = pos.x - p.x, dy = pos.y - p.y, dz = pos.z - p.z;
			const double d2 = double(dx * dx + dy * dy + dz * dz);
			if (d2 < best_d2) {
				best_d2 = d2;
				best_i = i;
			}
		}
		out[0] = best_i;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Batched nearest-shooter lookup on main thread before AI workers (zero ClassDB lock contention).
void ai_nearest_pos_batch(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto q_bidx = a.ints();
		auto pts0 = a.vectors(), pts1 = a.vectors();
		auto q_efac = a.ints();
		const int Q = q_bidx.n;
		if (a.remaining || q_efac.n != Q || !g_fleet_pose_valid) throw Invalid{};
		if (Q == 0) return;
		int32_t *out = resize_result(result, Q);
#if FLEET_HAVE_X86_AVX2
		const int simd_lvl = flip_simd_level();
		static thread_local std::vector<ScreenBlock16> near_blk0, near_blk1;
		const bool b0_ok = (simd_lvl >= 1 && pts0.n >= 16 && Q >= 4) && build_screen16(near_blk0, pts0.n, [&](int i) { return pts0[i]; });
		const bool b1_ok = (simd_lvl >= 1 && pts1.n >= 16 && Q >= 4) && build_screen16(near_blk1, pts1.n, [&](int i) { return pts1[i]; });
#endif
		for (int qi = 0; qi < Q; ++qi) {
			const int bi = q_bidx[qi];
			if (unsigned(bi) >= g_fleet_pose.size()) { out[qi] = -1; continue; }
			const Vec pos = g_fleet_pose[bi].pos;
			const int ef = q_efac[qi];
#if FLEET_HAVE_X86_AVX2
			const bool use_b = (ef == 0) ? b0_ok : b1_ok;
			if (use_b && std::isfinite(pos.x) && std::isfinite(pos.y) && std::isfinite(pos.z)) {
				const auto &blks = (ef == 0) ? near_blk0 : near_blk1;
				out[qi] = (simd_lvl >= 2) ? nearest_screen16_avx512(blks, pos) : nearest_screen16_avx2(blks, pos);
				continue;
			}
#endif
			const auto &pts = (ef == 0) ? pts0 : pts1;
			const int N = pts.n;
			int best_i = -1;
			double best_d2 = std::numeric_limits<double>::infinity();
			for (int i = 0; i < N; ++i) {
				const Vec p = pts[i];
				const float dx = pos.x - p.x, dy = pos.y - p.y, dz = pos.z - p.z;
				const double d2 = double(dx * dx + dy * dy + dz * dz);
				if (d2 < best_d2) { best_d2 = d2; best_i = i; }
			}
			out[qi] = best_i;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact full-fleet stealth detection for ShipIndex.rebuild() (1 if any enemy within range[i], else 0).
void index_stealth_detect(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto pos = a.vectors();
		auto ranges = a.floats();
		auto epos = a.vectors();
		const int N = pos.n, E = epos.n;
		if (a.remaining || ranges.n != N) throw Invalid{};
		if (N == 0) return;
		int32_t *out = resize_result(result, N);
		const int simd_lvl = flip_simd_level();
		static thread_local std::vector<ScreenBlock16> stl_blk;
		const bool stl_ok = (E >= 16 && N >= 4) && build_screen16(stl_blk, E, [&](int j) { return epos[j]; });
		for (int i = 0; i < N; ++i) {
			const double r = double(ranges[i]);
			if (r <= 0.0) { out[i] = 1; continue; }
			const double r2 = r * r;
			const Vec sp = pos[i];
			int32_t seen = 0;
			if (stl_ok && std::isfinite(sp.x) && std::isfinite(sp.y) && std::isfinite(sp.z)
					&& std::isfinite(r2) && r2 <= double(std::numeric_limits<float>::max())) {
				const float cap_f = float(r2);
				const size_t nblk = stl_blk.size();
				for (size_t bi = 0; bi < nblk && !seen; ++bi) {
					uint32_t m = screen16_mask_le(stl_blk[bi], sp, cap_f, simd_lvl);
					const int base = int(bi) << 4;
					while (m) {
						const int lane = __builtin_ctz(m);
						m &= m - 1;
						const Vec ep = epos[base + lane];
						const float dx = sp.x - ep.x, dy = sp.y - ep.y, dz = sp.z - ep.z;
						if (double(dx * dx + dy * dy + dz * dz) < r2) {
							seen = 1;
							break;
						}
					}
				}
			} else {
				for (int j = 0; j < E; ++j) {
					const Vec ep = epos[j];
					const float dx = sp.x - ep.x, dy = sp.y - ep.y, dz = sp.z - ep.z;
					if (double(dx * dx + dy * dy + dz * dz) < r2) {
						seen = 1;
						break;
					}
				}
			}
			out[i] = seen;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// ---------------------------------------------------------------------------
// 17. Unified C++17 RenderLod + Per-Class Distant Hull MultiMesh + Pooled Drive
//     MultiMesh Buffer Builder (reads directly from g_fleet_pose, 0 GDScript loop).
// ---------------------------------------------------------------------------
struct LodShip {
	int32_t cls = 0;
	int32_t p_off = 0, p_cnt = 0;
	float rad = 10.0f, len = 40.0f, pseed = 0.0f, dmg = 0.0f;
	Vec tint{1.0f, 1.0f, 1.0f};
	uint8_t flags = 0; // 1=alive, 2=visible, 4=flare, 8=can_mm
	bool in_mm = false;
	bool is_far = false;
};

struct LodPlume {
	float r = 1.0f;
	Vec dp{0, 0, 0};
};

static std::vector<LodShip> g_lod_ships;
static std::vector<LodPlume> g_lod_plumes;
static int g_lod_num_classes = 0;
static std::vector<std::vector<float>> g_lod_hull_bufs;
static std::vector<float> g_lod_ph_buf;
static std::vector<float> g_lod_pl_buf;
static std::vector<float> g_lod_fl_buf;

struct Quat4 { float x, y, z, w; };

static inline Quat4 mat3_to_quat(const Mat3 &m) {
	const float m00 = m.x.x, m01 = m.y.x, m02 = m.z.x;
	const float m10 = m.x.y, m11 = m.y.y, m12 = m.z.y;
	const float m20 = m.x.z, m21 = m.y.z, m22 = m.z.z;
	const float tr = m00 + m11 + m22;
	Quat4 q;
	if (tr > 0.0f) {
		const float s = std::sqrt(tr + 1.0f) * 2.0f;
		const float inv = 1.0f / s;
		q.w = 0.25f * s;
		q.x = (m21 - m12) * inv;
		q.y = (m02 - m20) * inv;
		q.z = (m10 - m01) * inv;
	} else if (m00 > m11 && m00 > m22) {
		const float s = std::sqrt(1.0f + m00 - m11 - m22) * 2.0f;
		const float inv = 1.0f / s;
		q.w = (m21 - m12) * inv;
		q.x = 0.25f * s;
		q.y = (m01 + m10) * inv;
		q.z = (m02 + m20) * inv;
	} else if (m11 > m22) {
		const float s = std::sqrt(1.0f + m11 - m00 - m22) * 2.0f;
		const float inv = 1.0f / s;
		q.w = (m02 - m20) * inv;
		q.x = (m01 + m10) * inv;
		q.y = 0.25f * s;
		q.z = (m12 + m21) * inv;
	} else {
		const float s = std::sqrt(1.0f + m22 - m00 - m11) * 2.0f;
		const float inv = 1.0f / s;
		q.w = (m10 - m01) * inv;
		q.x = (m02 + m20) * inv;
		q.y = (m12 + m21) * inv;
		q.z = 0.25f * s;
	}
	const float l2 = q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w;
	if (l2 > 1e-12f) {
		const float il = 1.0f / std::sqrt(l2);
		q.x *= il; q.y *= il; q.z *= il; q.w *= il;
	}
	return q;
}

static inline Mat3 quat_to_mat3(const Quat4 &q) {
	const float xx = q.x * q.x, yy = q.y * q.y, zz = q.z * q.z;
	const float xy = q.x * q.y, xz = q.x * q.z, yz = q.y * q.z;
	const float wx = q.w * q.x, wy = q.w * q.y, wz = q.w * q.z;
	return {
		{1.0f - 2.0f * (yy + zz), 2.0f * (xy + wz), 2.0f * (xz - wy)},
		{2.0f * (xy - wz), 1.0f - 2.0f * (xx + zz), 2.0f * (yz + wx)},
		{2.0f * (xz + wy), 2.0f * (yz - wx), 1.0f - 2.0f * (xx + yy)}
	};
}

static inline Mat3 mat3_slerp(const Mat3 &a, const Mat3 &b, float t) {
	if (t <= 0.0001f) return a;
	if (t >= 0.9999f) return b;
	if (a.x.x == b.x.x && a.x.y == b.x.y && a.x.z == b.x.z &&
			a.y.x == b.y.x && a.y.y == b.y.y && a.y.z == b.y.z &&
			a.z.x == b.z.x && a.z.y == b.z.y && a.z.z == b.z.z) {
		return b;
	}
	Quat4 qa = mat3_to_quat(a), qb = mat3_to_quat(b);
	float dot = qa.x * qb.x + qa.y * qb.y + qa.z * qb.z + qa.w * qb.w;
	if (dot < 0.0f) {
		dot = -dot;
		qb.x = -qb.x; qb.y = -qb.y; qb.z = -qb.z; qb.w = -qb.w;
	}
	float s0, s1;
	if (dot > 0.9995f) {
		s0 = 1.0f - t;
		s1 = t;
	} else {
		const float th = std::acos(std::clamp(dot, -1.0f, 1.0f));
		const float inv_s = 1.0f / std::sin(th);
		s0 = std::sin((1.0f - t) * th) * inv_s;
		s1 = std::sin(t * th) * inv_s;
	}
	Quat4 qr{
		qa.x * s0 + qb.x * s1,
		qa.y * s0 + qb.y * s1,
		qa.z * s0 + qb.z * s1,
		qa.w * s0 + qb.w * s1
	};
	const float l2 = qr.x * qr.x + qr.y * qr.y + qr.z * qr.z + qr.w * qr.w;
	if (l2 > 1e-12f) {
		const float il = 1.0f / std::sqrt(l2);
		qr.x *= il; qr.y *= il; qr.z *= il; qr.w *= il;
	}
	return quat_to_mat3(qr);
}

static inline float srgb_to_lin(float c) {
	return c <= 0.04045f ? (c / 12.92f) : std::pow((c + 0.055f) / 1.055f, 2.4f);
}

static inline void push_mm12(std::vector<float> &buf, const Vec &bx, const Vec &by, const Vec &bz, const Vec &o) {
	const size_t k = buf.size();
	buf.resize(k + 12);
	float *p = buf.data() + k;
	p[0] = bx.x; p[1] = by.x; p[2] = bz.x; p[3] = o.x;
	p[4] = bx.y; p[5] = by.y; p[6] = bz.y; p[7] = o.y;
	p[8] = bx.z; p[9] = by.z; p[10] = bz.z; p[11] = o.z;
}

static inline void push_mm16(std::vector<float> &buf, const Vec &bx, const Vec &by, const Vec &bz, const Vec &o,
		float c0, float c1, float c2, float c3) {
	const size_t k = buf.size();
	buf.resize(k + 16);
	float *p = buf.data() + k;
	p[0] = bx.x; p[1] = by.x; p[2] = bz.x; p[3] = o.x;
	p[4] = bx.y; p[5] = by.y; p[6] = bz.y; p[7] = o.y;
	p[8] = bx.z; p[9] = by.z; p[10] = bz.z; p[11] = o.z;
	p[12] = c0;  p[13] = c1;  p[14] = c2;  p[15] = c3;
}

void lod_init(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto sh_cls = a.ints();
		auto sh_rad = a.floats(), sh_len = a.floats(), sh_pseed = a.floats();
		auto sh_tint = a.vectors();
		auto sh_flags = a.ints();
		auto p_ship = a.ints();
		auto p_r = a.floats();
		auto p_dp = a.vectors();
		const int num_cls = a.count();
		const int S = sh_cls.n, P = p_ship.n;
		if (a.remaining || sh_rad.n != S || sh_len.n != S || sh_pseed.n != S ||
				sh_tint.n != S || sh_flags.n != S || p_r.n != P || p_dp.n != P ||
				num_cls < 0 || num_cls > 256) throw Invalid{};
		g_lod_num_classes = num_cls;
		g_lod_hull_bufs.assign(num_cls, {});
		g_lod_ships.assign(S, LodShip{});
		for (int i = 0; i < S; ++i) {
			if (sh_cls[i] < 0 || sh_cls[i] >= num_cls) throw Invalid{};
			auto &s = g_lod_ships[i];
			s.cls = sh_cls[i];
			s.rad = sh_rad[i];
			s.len = sh_len[i];
			s.pseed = sh_pseed[i];
			s.tint = sh_tint[i];
			s.flags = uint8_t(sh_flags[i] & 0xFF);
			s.in_mm = false;
			s.is_far = false;
		}
		g_lod_plumes.resize(P);
		for (int i = 0; i < P; ++i) {
			const int si = p_ship[i];
			if (unsigned(si) >= unsigned(S)) throw Invalid{};
			auto &s = g_lod_ships[si];
			if (s.p_cnt == 0) s.p_off = i;
			s.p_cnt++;
			g_lod_plumes[i] = {p_r[i], p_dp[i]};
		}
		int32_t *out = resize_result(result, 1);
		out[0] = S;
	} catch (...) {
		g_lod_ships.clear();
		g_lod_plumes.clear();
		g_lod_hull_bufs.clear();
		g_lod_num_classes = 0;
		gd.destroy(result);
		gd.nil(result);
	}
}

void lod_update_plumes(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		auto p_r = a.floats();
		auto p_dp = a.vectors();
		const int P = p_r.n;
		if (a.remaining || p_dp.n != P) throw Invalid{};
		int32_t *out = resize_result(result, 1);
		if (unsigned(si) >= g_lod_ships.size()) { out[0] = 0; return; }
		auto &st = g_lod_ships[si];
		const int lim = std::min(P, int(g_lod_plumes.size()) - st.p_off);
		const int n_write = std::max(0, std::min(lim, st.p_cnt));
		for (int k = 0; k < n_write; ++k) {
			g_lod_plumes[st.p_off + k] = {p_r[k], p_dp[k]};
		}
		st.p_cnt = n_write;
		out[0] = n_write;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void lod_sync_ships(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto ids = a.ints(), flags = a.ints();
		auto dmgs = a.floats();
		const int K = ids.n;
		if (a.remaining || flags.n != K || dmgs.n != K) throw Invalid{};
		const int S = int(g_lod_ships.size());
		for (int k = 0; k < K; ++k) {
			const int si = ids[k];
			if (unsigned(si) >= unsigned(S)) continue;
			g_lod_ships[si].flags = uint8_t(flags[k] & 0xFF);
			g_lod_ships[si].dmg = dmgs[k];
		}
		int32_t *out = resize_result(result, 1);
		out[0] = K;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void lod_step_fleet(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const Vec cam_pos = a.vector(), cam_fwd = a.vector();
		const double cos_cone = a.scalar();
		const float frac = float(a.scalar());
		const double zoom_scale = a.scalar();
		const double plume_lod_r = a.scalar();
		const double hull_mm_r = a.scalar();
		const int hero_idx = a.signed_int();
		const int allow_mm = a.count();
		if (a.remaining) throw Invalid{};
		const int S = int(g_lod_ships.size());
		if (S == 0 || !g_fleet_pose_valid || int(g_fleet_pose.size()) != S) throw Invalid{};

		const int C = g_lod_num_classes;
		for (int c = 0; c < C; ++c) g_lod_hull_bufs[c].clear();
		g_lod_ph_buf.clear();
		g_lod_pl_buf.clear();
		g_lod_fl_buf.clear();

		static std::vector<int32_t> out_near, out_vis, out_toggle;
		out_near.clear();
		out_vis.clear();
		out_toggle.clear();

		const double pl_r2 = plume_lod_r * plume_lod_r;
		const bool mega_lod = S >= 600;
		for (int si = 0; si < S; ++si) {
			auto &st = g_lod_ships[si];
			const FleetPose &fp = g_fleet_pose[si];
			const bool alive = (st.flags & 1) != 0;
			const bool shown = (st.flags & 2) != 0;
			const bool show_flare = (st.flags & 4) != 0;
			const bool can_mm = allow_mm != 0 && (st.flags & 8) != 0 && (si != hero_idx);
			const bool can_far_mm = allow_mm != 0 && (st.flags & 16) != 0 && (si != hero_idx);
			const bool can_wreck_mm = allow_mm != 0 && mega_lod && (st.flags & 32) != 0 && (si != hero_idx);

			const Vec ip{
				fp.prev_pos.x + (fp.pos.x - fp.prev_pos.x) * frac,
				fp.prev_pos.y + (fp.pos.y - fp.prev_pos.y) * frac,
				fp.prev_pos.z + (fp.pos.z - fp.prev_pos.z) * frac
			};
			const Vec rel = ip - cam_pos;
			const double d2 = rel.squared();
			const double rad = double(st.rad);
			const double near_cam_r = rad * 2.5;
			bool in_cone = true;
			double dist = 0.0;
			if (d2 > near_cam_r * near_cam_r) {
				dist = std::sqrt(d2);
				if (double(rel.dot(cam_fwd)) < dist * cos_cone - rad * 2.2) {
					in_cone = false;
				}
			}

			// Hysteretic per-ship MultiMesh hull threshold: capitals keep animated turrets out to ~15-22*len.
			// Intact-silhouette damaged ships (can_far_mm) swap to the 1-draw-call MultiMesh beyond
			// sub-pixel hole distance, and distant broken wrecks (>16 km / 45*len) in 1000v1000 swap
			// to MultiMesh so late-battle Node3D counts stay bounded regardless of camera direction.
			const double len_mult = mega_lod ? 15.0 : 22.0;
			const double base_mm_r = std::max(hull_mm_r, double(st.len) * len_mult) * zoom_scale;
			const double mm_lim = base_mm_r * (st.in_mm ? 0.94 : 1.06);
			const double far_mm_base = mega_lod
				? std::max(base_mm_r * 1.25, 4500.0 * zoom_scale)
				: std::max(base_mm_r * 1.65, 5500.0 * zoom_scale);
			const double far_mm_lim = far_mm_base * (st.in_mm ? 0.94 : 1.06);
			const double wreck_mm_base = std::max(double(st.len) * 45.0, 16000.0) * zoom_scale;
			const double wreck_mm_lim = wreck_mm_base * (st.in_mm ? 0.94 : 1.06);
			const bool offscreen_far = allow_mm != 0 && !in_cone && d2 > 9000000.0 && (si != hero_idx);
			const bool want_mm = (can_mm && d2 > mm_lim * mm_lim)
				|| (can_far_mm && d2 > far_mm_lim * far_mm_lim)
				|| (can_wreck_mm && d2 > wreck_mm_lim * wreck_mm_lim)
				|| offscreen_far;
			if (want_mm != st.in_mm) {
				st.in_mm = want_mm;
				out_toggle.push_back(want_mm ? si : -(si + 1));
			}

			const bool need_ib = shown && in_cone && (want_mm || (alive && fp.thr_vis > 0.01f && st.p_cnt > 0));
			Mat3 ib{fp.bx, fp.by, fp.bz};
			if (need_ib) {
				const Mat3 prev_b{fp.prev_bx, fp.prev_by, fp.prev_bz};
				ib = mat3_slerp(prev_b, ib, frac);
			}

			if (shown && in_cone) {
				if (d2 <= 400000000.0 || si == hero_idx) {
					out_vis.push_back(si);
				}
				if (want_mm) {
					push_mm12(g_lod_hull_bufs[st.cls], ib.x, ib.y, ib.z, ip);
				}
				if (alive && fp.thr_vis > 0.01f && st.p_cnt > 0) {
					const float t = fp.thr_vis;
					const float dmg = st.dmg;
					const float flare_t = std::clamp((t - 0.16f) / 0.84f, 0.0f, 1.0f);
					const float glow_alpha = std::clamp(0.45f + t * 0.85f, 0.0f, 1.0f);
					const float fe = show_flare ? std::pow(flare_t, 1.15f) * (1.24f - dmg * 0.65f) : 0.0f;
					const float intensity = std::clamp(0.32f + t * 0.68f, 0.0f, 1.05f);
					const float gr = st.tint.x * glow_alpha;
					const float gg = st.tint.y * glow_alpha;
					const float gb_c = st.tint.z * glow_alpha;
					const float fr = show_flare ? srgb_to_lin(0.36f * fe) : 0.0f;
					const float fg = show_flare ? srgb_to_lin(0.70f * fe) : 0.0f;
					const float fb_c = show_flare ? srgb_to_lin(1.0f * fe) : 0.0f;
					const bool low_det = d2 > pl_r2;
					auto &pbuf = low_det ? g_lod_pl_buf : g_lod_ph_buf;
					for (int pk = 0; pk < st.p_cnt; ++pk) {
						const auto &pl = g_lod_plumes[st.p_off + pk];
						const float r = pl.r;
						const Vec dp = pl.dp;
						const float plen = r * (7.0f + 26.0f * t);
						const float bseed = st.pseed + dp.x * 0.091f + dp.y * 0.137f;
						const Vec lo{dp.x, dp.y, dp.z + plen * 0.5f};
						const Vec po = ip + ib.mul(lo);
						push_mm16(pbuf, ib.x * r, ib.z * (-plen), ib.y * r, po, intensity, t, dmg, bseed);
						const Vec go = ip + ib.mul(dp);
						const float g_sz = r * 2.6f;
						push_mm16(g_lod_fl_buf, ib.x * g_sz, ib.y * g_sz, ib.z, go, gr, gg, gb_c, bseed);
						if (show_flare) {
							const float fsx = r * (5.0f + 9.0f * flare_t);
							const float fsy = r * (0.09f + 0.085f * flare_t);
							push_mm16(g_lod_fl_buf, ib.x * fsx, ib.y * fsy, ib.z, go, fr, fg, fb_c, 0.0f);
						}
					}
				}
			}

			if (!want_mm && (shown || si == hero_idx)) {
				out_near.push_back(si);
			}
		}

		const int n_near = int(out_near.size());
		const int n_vis = int(out_vis.size());
		const int n_tog = int(out_toggle.size());
		const int total_i32 = 7 + C + n_near + n_vis + n_tog;
		int32_t *out = resize_result(result, total_i32);
		out[0] = n_near;
		out[1] = n_vis;
		out[2] = n_tog;
		out[3] = int(g_lod_ph_buf.size() / 16);
		out[4] = int(g_lod_pl_buf.size() / 16);
		out[5] = int(g_lod_fl_buf.size() / 16);
		out[6] = C;
		for (int c = 0; c < C; ++c) out[7 + c] = int(g_lod_hull_bufs[c].size() / 12);
		int off = 7 + C;
		if (n_near > 0) { std::memcpy(out + off, out_near.data(), size_t(n_near) * 4); off += n_near; }
		if (n_vis > 0) { std::memcpy(out + off, out_vis.data(), size_t(n_vis) * 4); off += n_vis; }
		if (n_tog > 0) { std::memcpy(out + off, out_toggle.data(), size_t(n_tog) * 4); }
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void lod_get_buf(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int kind = a.signed_int();
		const int cap = a.count();
		if (a.remaining || cap <= 0) throw Invalid{};
		const std::vector<float> *src = nullptr;
		int stride = 12;
		if (kind == -1) { src = &g_lod_ph_buf; stride = 16; }
		else if (kind == -2) { src = &g_lod_pl_buf; stride = 16; }
		else if (kind == -3) { src = &g_lod_fl_buf; stride = 16; }
		else if (kind >= 0 && kind < g_lod_num_classes) { src = &g_lod_hull_bufs[kind]; stride = 12; }
		else throw Invalid{};
		const int64_t total_f = int64_t(cap) * stride;
		float *out = alloc_f32(result, total_f);
		const size_t copy_f = std::min(src->size(), size_t(total_f));
		if (copy_f > 0) std::memcpy(out, src->data(), copy_f * sizeof(float));
		if (copy_f < size_t(total_f)) std::memset(out + copy_f, 0, (size_t(total_f) - copy_f) * sizeof(float));
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Batch local numerical balance within r2 for ShipAI._eval_tactical_net
// (replaces 2,000-ship GDScript loops inside WorkerThreadPool per stepping ship).
void ai_force_ratio_batch(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto bidxs = a.ints();
		auto facs = a.ints();
		auto live0 = a.vectors(), live1 = a.vectors();
		auto seen0 = a.vectors(), seen1 = a.vectors();
		const float r2 = float(a.scalar());
		const float near_r2 = float(a.scalar());
		if (a.remaining || bidxs.n != facs.n || !g_fleet_pose_valid) throw Invalid{};
		const int cnt = bidxs.n;
		const int pn = int(g_fleet_pose.size());
		if (cnt == 0) return;
		float *out = alloc_f32(result, int64_t(cnt) * 2);
#if FLEET_HAVE_X86_AVX2
		const int simd_lvl = flip_simd_level();
		static thread_local std::vector<ScreenBlock16> fr_l0, fr_l1, fr_s0, fr_s1;
		const bool fr_ok = (simd_lvl >= 1 && cnt >= 4 && std::isfinite(r2) && std::isfinite(near_r2))
			&& build_screen16(fr_l0, live0.n, [&](int k) { return live0[k]; })
			&& build_screen16(fr_l1, live1.n, [&](int k) { return live1[k]; })
			&& build_screen16(fr_s0, seen0.n, [&](int k) { return seen0[k]; })
			&& build_screen16(fr_s1, seen1.n, [&](int k) { return seen1[k]; });
#endif
		for (int i = 0; i < cnt; ++i) {
			const int bi = bidxs[i];
			const int f = facs[i];
			if (bi < 0 || bi >= pn || (f != 0 && f != 1)) {
				out[i * 2] = 0.0f;
				out[i * 2 + 1] = 0.0f;
				continue;
			}
			const Vec p = g_fleet_pose[bi].pos;
			int lf = 0, le = 0;
			bool enear = false;
#if FLEET_HAVE_X86_AVX2
			if (fr_ok && std::isfinite(p.x) && std::isfinite(p.y) && std::isfinite(p.z)) {
				const auto &fb = (f == 0) ? fr_l0 : fr_l1;
				const auto &eb = (f == 0) ? fr_s1 : fr_s0;
				if (simd_lvl >= 2) force_ratio_screen16_avx512(fb, eb, p, r2, near_r2, lf, le, enear);
				else force_ratio_screen16_avx2(fb, eb, p, r2, near_r2, lf, le, enear);
			} else
#endif
			{
				const auto &fp = (f == 0) ? live0 : live1;
				const auto &ep = (f == 0) ? seen1 : seen0;
				for (int k = 0; k < fp.n; ++k) {
					if ((fp[k] - p).squared() < r2) ++lf;
				}
				for (int k = 0; k < ep.n; ++k) {
					const float d2 = (ep[k] - p).squared();
					if (d2 < r2) ++le;
					if (d2 < near_r2) enear = true;
				}
			}
			const float tot = float(lf + le);
			out[i * 2] = (tot > 0.0f) ? (float(lf - le) / tot) : 0.0f;
			out[i * 2 + 1] = enear ? 1.0f : 0.0f;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Fast radar projection directly from g_fleet_pose (eliminates 2,000-ship GDScript dot-product loop).
void hud_radar_project(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const Vec vs_pos = a.vector(), bx = a.vector(), by = a.vector(), bz = a.vector();
		const float ctr_x = float(a.scalar()), ctr_y = float(a.scalar());
		const float sc = float(a.scalar()), R = float(a.scalar());
		const int fleet_scope = a.count(), pl_idx = a.signed_int(), pl_fac = a.signed_int();
		const int game_obs = a.count(), tgt_idx = a.signed_int();
		const float density = float(a.scalar());
		auto sh_flags = a.ints();
		auto sh_len = a.floats();
		if (a.remaining || !g_fleet_pose_valid) throw Invalid{};
		const int ns = sh_flags.n;
		if (int(g_fleet_pose.size()) != ns || sh_len.n != ns) throw Invalid{};
		const float r_sq = R * R;
		const float sz_scale = 1.0f - 0.55f * density;
		static thread_local std::vector<float> buf;
		buf.clear();
		buf.resize(4, 0.0f); // header: beyond, has_tgt, tgt_x, tgt_y
		int beyond = 0;
		for (int i = 0; i < ns; ++i) {
			if (i == pl_idx) continue;
			const int fl = sh_flags[i];
			if ((fl & 1) == 0) continue; // not alive
			const int fac = (fl & 8) ? 1 : 0;
			if ((fl & 2) != 0 && fac != pl_fac && !game_obs) continue; // hidden
			const Vec rel = g_fleet_pose[i].pos - vs_pos;
			float px = bx.dot(rel) * sc;
			float pz = bz.dot(rel) * sc;
			const float p2 = px * px + pz * pz;
			const bool derel = (fl & 4) != 0;
			if (p2 > r_sq) {
				if (fleet_scope) {
					const float inv_l = 1.0f / std::sqrt(p2);
					const float ux = px * inv_l, uz = pz * inv_l;
					const float rx = ctr_x + ux * R, ry = ctr_y + uz * R;
					buf.push_back(float(derel ? 2 : fac));
					buf.push_back(rx - ux * 3.0f);
					buf.push_back(ry - uz * 3.0f);
					buf.push_back(rx + ux * 2.0f);
					buf.push_back(ry + uz * 2.0f);
					buf.push_back(0.0f);
					if (i == tgt_idx) { buf[1] = 1.0f; buf[2] = rx; buf[3] = ry; }
					++beyond;
					continue;
				}
				const float k = R / std::sqrt(p2);
				px *= k;
				pz *= k;
			}
			float h = std::clamp(-by.dot(rel) * sc, -30.0f, 30.0f);
			if (fleet_scope && px * px + (pz + h) * (pz + h) > r_sq) {
				const float lim = std::sqrt(std::max(0.0f, r_sq - px * px));
				h = std::clamp(pz + h, -lim, lim) - pz;
			}
			const float bx_p = ctr_x + px, by_p = ctr_y + pz;
			const float ty_p = by_p + h;
			const float sz = (2.5f + std::clamp(sh_len[i] / 120.0f, 0.0f, 3.0f)) * sz_scale;
			buf.push_back(float(3 + (derel ? 2 : fac)));
			buf.push_back(bx_p);
			buf.push_back(by_p);
			buf.push_back(bx_p);
			buf.push_back(ty_p);
			buf.push_back(sz);
			if (i == tgt_idx) { buf[1] = 1.0f; buf[2] = bx_p; buf[3] = ty_p; }
		}
		buf[0] = float(beyond);
		float *out = alloc_f32(result, int64_t(buf.size()));
		std::memcpy(out, buf.data(), buf.size() * sizeof(float));
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Batch OBB-vs-OBB contact detection for free-tumbling TearChunks vs Ships & ShipFragments.
// Reuses g_fleet_pose + g_pdc_ships box storage and obb_boxes_contact (100% physics parity).
void batch_tear_contacts(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto sh_rad = a.floats();
		auto sh_bmin = a.vectors(), sh_bmax = a.vectors();
		auto fr_pos = a.vectors();
		auto fr_bx = a.vectors(), fr_by = a.vectors(), fr_bz = a.vectors();
		auto fr_rad = a.floats();
		auto fr_bmin = a.vectors(), fr_bmax = a.vectors();
		auto fr_boff = a.ints(), fr_bcnt = a.ints();
		auto fr_box_lo = a.vectors(), fr_box_hi = a.vectors();
		auto tc_pos = a.vectors();
		auto tc_bx = a.vectors(), tc_by = a.vectors(), tc_bz = a.vectors();
		auto tc_lcen = a.vectors(), tc_hext = a.vectors();
		auto tc_rad = a.floats();
		auto tc_ps_a = a.ints(), tc_ps_b = a.ints();
		auto tc_pf_a = a.ints(), tc_pf_b = a.ints();
		if (a.remaining || !g_fleet_pose_valid) throw Invalid{};

		const int ns = sh_rad.n;
		const int nf = fr_pos.n;
		const int nt = tc_pos.n;
		if (int(g_fleet_pose.size()) != ns || int(g_pdc_ships.size()) != ns ||
			sh_bmin.n != ns || sh_bmax.n != ns) throw Invalid{};
		if (fr_bx.n != nf || fr_by.n != nf || fr_bz.n != nf || fr_rad.n != nf ||
			fr_bmin.n != nf || fr_bmax.n != nf || fr_boff.n != nf || fr_bcnt.n != nf) throw Invalid{};
		if (tc_bx.n != nt || tc_by.n != nt || tc_bz.n != nt || tc_lcen.n != nt ||
			tc_hext.n != nt || tc_rad.n != nt || tc_ps_a.n != nt || tc_ps_b.n != nt ||
			tc_pf_a.n != nt || tc_pf_b.n != nt) throw Invalid{};

		struct TEvent { int kind, ia, ib; Vec n, p; float depth; };
		struct TearShipSphere { float x, y, z, r; };
		static thread_local std::vector<TEvent> evs;
		static thread_local std::vector<TearShipSphere> ws;
		evs.clear();
		ws.resize(ns);
		for (int si = 0; si < ns; ++si) {
			const int sbc = int(g_pdc_ships[si].box_lo.size());
			const Vec sp_i = g_fleet_pose[si].pos;
			ws[si] = {sp_i.x, sp_i.y, sp_i.z, sbc > 0 ? sh_rad[si] : -1.0f};
		}
		const TearShipSphere *wsp = ws.data();

		for (int ti = 0; ti < nt; ++ti) {
			const Vec tp = tc_pos[ti];
			const float tr = tc_rad[ti];
			const Vec blo[1] = {tc_lcen[ti] - tc_hext[ti]};
			const Vec bhi[1] = {tc_lcen[ti] + tc_hext[ti]};
			const View<Vec> vlo{reinterpret_cast<const uint8_t *>(blo), 1};
			const View<Vec> vhi{reinterpret_cast<const uint8_t *>(bhi), 1};
			const int psa = tc_ps_a[ti], psb = tc_ps_b[ti];
			const int pfa = tc_pf_a[ti], pfb = tc_pf_b[ti];

			// 1. TearChunk vs Ships
			for (int si = 0; si < ns; ++si) {
				const float sr = wsp[si].r;
				if (sr < 0.0f) continue;
				const float dx = wsp[si].x - tp.x;
				const float dy = wsp[si].y - tp.y;
				const float dz = wsp[si].z - tp.z;
				const float reach = sr + tr;
				if (dx * dx + dy * dy + dz * dz > reach * reach) {
					if (si == psa) evs.push_back({1, ti, si, {0,0,0}, {0,0,0}, 0.0f});
					if (si == psb) evs.push_back({2, ti, si, {0,0,0}, {0,0,0}, 0.0f});
					continue;
				}
				const auto &psh = g_pdc_ships[si];
				const int sbc = int(psh.box_lo.size());
				const Vec sp_i{wsp[si].x, wsp[si].y, wsp[si].z};
				const SatHit h = obb_boxes_contact(
					sp_i, g_fleet_pose[si].bx, g_fleet_pose[si].by, g_fleet_pose[si].bz,
					sh_bmin[si], sh_bmax[si],
					[&](int k) { return psh.box_lo[k]; }, [&](int k) { return psh.box_hi[k]; }, sbc,
					tp, tc_bx[ti], tc_by[ti], tc_bz[ti], vlo, vhi, 0, 1);
				if (si == psa || si == psb) {
					if (!h.hit) {
						if (si == psa) evs.push_back({1, ti, si, {0,0,0}, {0,0,0}, 0.0f});
						if (si == psb) evs.push_back({2, ti, si, {0,0,0}, {0,0,0}, 0.0f});
					}
				} else if (h.hit) {
					evs.push_back({0, ti, si, h.n, h.p, h.depth});
				}
			}

			// 2. TearChunk vs ShipFragments
			for (int fi = 0; fi < nf; ++fi) {
				if (fr_bcnt[fi] <= 0) continue;
				const float reach = fr_rad[fi] + tr;
				const Vec fp = fr_pos[fi];
				if ((fp - tp).squared() > reach * reach) {
					if (fi == pfa) evs.push_back({4, ti, fi, {0,0,0}, {0,0,0}, 0.0f});
					if (fi == pfb) evs.push_back({5, ti, fi, {0,0,0}, {0,0,0}, 0.0f});
					continue;
				}
				const int foff = fr_boff[fi], fcnt = fr_bcnt[fi];
				const SatHit h = obb_boxes_contact(
					fp, fr_bx[fi], fr_by[fi], fr_bz[fi],
					fr_bmin[fi], fr_bmax[fi],
					[&](int k) { return fr_box_lo[foff + k]; }, [&](int k) { return fr_box_hi[foff + k]; }, fcnt,
					tp, tc_bx[ti], tc_by[ti], tc_bz[ti], vlo, vhi, 0, 1);
				if (fi == pfa || fi == pfb) {
					if (!h.hit) {
						if (fi == pfa) evs.push_back({4, ti, fi, {0,0,0}, {0,0,0}, 0.0f});
						if (fi == pfb) evs.push_back({5, ti, fi, {0,0,0}, {0,0,0}, 0.0f});
					}
				} else if (h.hit) {
					evs.push_back({3, ti, fi, h.n, h.p, h.depth});
				}
			}
		}

		const int ne = int(evs.size());
		if (ne == 0) return;
		float *out = alloc_f32(result, int64_t(ne) * 10);
		for (int k = 0; k < ne; ++k) {
			float *o = out + k * 10;
			const TEvent &e = evs[k];
			o[0] = float(e.kind);
			o[1] = float(e.ia);
			o[2] = float(e.ib);
			o[3] = e.n.x; o[4] = e.n.y; o[5] = e.n.z;
			o[6] = e.p.x; o[7] = e.p.y; o[8] = e.p.z;
			o[9] = e.depth;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Fast descending index sort for FleetCommander._choose_targets (replaces
// O(N log N) GDScript lambda sort_custom on 1,000+ enemy ships).
void cmd_rank_scores(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto scores = a.doubles();
		if (a.remaining) throw Invalid{};
		const int cnt = scores.n;
		if (cnt == 0) return;
		int32_t *out = resize_result(result, cnt);
		for (int i = 0; i < cnt; ++i) out[i] = i;
		std::stable_sort(out, out + cnt, [&](int32_t i, int32_t j) {
			return scores[i] > scores[j];
		});
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

static inline int find_hit_box_index(const PdcShipState &sh, Vec p, Vec la, Vec lb) {
	const int nb = int(sh.box_lo.size());
	int best_i = -1;
	for (int i = 0; i < nb; ++i) {
		const Vec lo = sh.box_lo[i], hi = sh.box_hi[i];
		if (p.x >= lo.x - 0.001 && p.x <= hi.x + 0.001 &&
			p.y >= lo.y - 0.001 && p.y <= hi.y + 0.001 &&
			p.z >= lo.z - 0.001 && p.z <= hi.z + 0.001) {
			return i;
		}
	}
	if (nb > 8) {
		Vec seg = lb - la;
		double seg_len2 = seg.squared();
		if (seg_len2 >= 1e-12) {
			double seg_len = std::sqrt(seg_len2);
			double inv_len = 1.0 / seg_len;
			Vec dir = seg * float(inv_len);
			bool has_x = std::abs(dir.x) >= 1e-9f;
			bool has_y = std::abs(dir.y) >= 1e-9f;
			bool has_z = std::abs(dir.z) >= 1e-9f;
			double inv_x = has_x ? (1.0 / double(dir.x)) : 0.0;
			double inv_y = has_y ? (1.0 / double(dir.y)) : 0.0;
			double inv_z = has_z ? (1.0 / double(dir.z)) : 0.0;
			double ox = la.x, oy = la.y, oz = la.z;
			double best_t = 1e30;
			for (int i = 0; i < nb; ++i) {
				Vec lo = sh.box_lo[i], hi = sh.box_hi[i];
				double bt0 = 0.0, bt1 = std::min(seg_len, best_t);
				if (!has_x) { if (ox < lo.x || ox > hi.x) continue; }
				else {
					double t1 = (lo.x - ox) * inv_x, t2 = (hi.x - ox) * inv_x;
					if (t1 > t2) std::swap(t1, t2);
					if (t1 > bt0) bt0 = t1;
					if (t2 < bt1) bt1 = t2;
					if (bt0 > bt1) continue;
				}
				if (!has_y) { if (oy < lo.y || oy > hi.y) continue; }
				else {
					double t1 = (lo.y - oy) * inv_y, t2 = (hi.y - oy) * inv_y;
					if (t1 > t2) std::swap(t1, t2);
					if (t1 > bt0) bt0 = t1;
					if (t2 < bt1) bt1 = t2;
					if (bt0 > bt1) continue;
				}
				if (!has_z) { if (oz < lo.z || oz > hi.z) continue; }
				else {
					double t1 = (lo.z - oz) * inv_z, t2 = (hi.z - oz) * inv_z;
					if (t1 > t2) std::swap(t1, t2);
					if (t1 > bt0) bt0 = t1;
					if (t2 < bt1) bt1 = t2;
					if (bt0 > bt1) continue;
				}
				best_t = bt0;
				best_i = int(i);
			}
		}
	}
	if (best_i < 0) {
		float best_d2 = 1e30f;
		for (int i = 0; i < nb; ++i) {
			const Vec lo = sh.box_lo[i], hi = sh.box_hi[i];
			const float dx = p.x < lo.x ? lo.x - p.x : (p.x > hi.x ? p.x - hi.x : 0.0f);
			const float dy = p.y < lo.y ? lo.y - p.y : (p.y > hi.y ? p.y - hi.y : 0.0f);
			const float dz = p.z < lo.z ? lo.z - p.z : (p.z > hi.z ? p.z - hi.z : 0.0f);
			const float d2 = dx * dx + dy * dy + dz * dz;
			if (d2 < best_d2) { best_d2 = d2; best_i = i; }
		}
	}
	return best_i;
}

static inline int plate_index_cpp(int box_i, Vec n) {
	const float ax = std::abs(n.x), ay = std::abs(n.y), az = std::abs(n.z);
	const int axis = (ax < ay) ? ((ay < az) ? 2 : 1) : ((ax < az) ? 2 : 0);
	const float comp = (axis == 0) ? n.x : ((axis == 1) ? n.y : n.z);
	return box_i * 6 + axis + (comp < 0.0f ? 3 : 0);
}

static void build_class_mesh_bvh(ClassMeshBvh &m, const View<Vec> &faces) {
	m.tris.clear();
	m.nodes.clear();
	const int nt = faces.n / 3;
	m.tris.reserve(nt);
	for (int i = 0; i < nt; ++i) {
		const Vec v0 = faces[i * 3 + 0];
		const Vec v1 = faces[i * 3 + 1];
		const Vec v2 = faces[i * 3 + 2];
		const Vec e1 = v1 - v0;
		const Vec e2 = v2 - v0;
		// Godot Plane(v0, v1, v2).normal = (v0 - v2).cross(v0 - v1).normalized() (float32 division!)
		const Vec cr = vcross(v0 - v2, v0 - v1);
		const float cr2 = cr.x * cr.x + cr.y * cr.y + cr.z * cr.z;
		if (cr2 < 1e-12f) continue;
		const float crl = std::sqrt(cr2);
		const Vec n{cr.x / crl, cr.y / crl, cr.z / crl};
		const Vec lo{std::min(v0.x, std::min(v1.x, v2.x)),
		             std::min(v0.y, std::min(v1.y, v2.y)),
		             std::min(v0.z, std::min(v1.z, v2.z))};
		const Vec hi{std::max(v0.x, std::max(v1.x, v2.x)),
		             std::max(v0.y, std::max(v1.y, v2.y)),
		             std::max(v0.z, std::max(v1.z, v2.z))};
		const Vec ctr{(v0.x + v1.x + v2.x) * (1.0f / 3.0f),
		              (v0.y + v1.y + v2.y) * (1.0f / 3.0f),
		              (v0.z + v1.z + v2.z) * (1.0f / 3.0f)};
		m.tris.push_back({v0, v1, v2, e1, e2, n, lo, hi, ctr});
	}
	if (m.tris.empty()) { m.valid = false; return; }
	m.nodes.reserve(m.tris.size() * 2);
	struct Frame { int ni, start, count; };
	std::vector<Frame> st;
	m.nodes.push_back({});
	st.push_back({0, 0, int(m.tris.size())});
	while (!st.empty()) {
		const Frame fr = st.back();
		st.pop_back();
		Vec lo{1e30f, 1e30f, 1e30f}, hi{-1e30f, -1e30f, -1e30f};
		Vec clo{1e30f, 1e30f, 1e30f}, chi{-1e30f, -1e30f, -1e30f};
		for (int i = fr.start; i < fr.start + fr.count; ++i) {
			const MeshTri &t = m.tris[i];
			lo.x = std::min(lo.x, t.lo.x); lo.y = std::min(lo.y, t.lo.y); lo.z = std::min(lo.z, t.lo.z);
			hi.x = std::max(hi.x, t.hi.x); hi.y = std::max(hi.y, t.hi.y); hi.z = std::max(hi.z, t.hi.z);
			clo.x = std::min(clo.x, t.ctr.x); clo.y = std::min(clo.y, t.ctr.y); clo.z = std::min(clo.z, t.ctr.z);
			chi.x = std::max(chi.x, t.ctr.x); chi.y = std::max(chi.y, t.ctr.y); chi.z = std::max(chi.z, t.ctr.z);
		}
		m.nodes[fr.ni].lo = lo;
		m.nodes[fr.ni].hi = hi;
		if (fr.count <= 8) {
			m.nodes[fr.ni].left = -1;
			m.nodes[fr.ni].start = fr.start;
			m.nodes[fr.ni].count = fr.count;
			continue;
		}
		const float ex = chi.x - clo.x, ey = chi.y - clo.y, ez = chi.z - clo.z;
		const int axis = (ex >= ey && ex >= ez) ? 0 : (ey >= ez ? 1 : 2);
		const int half = fr.count / 2;
		const int mid = fr.start + half;
		std::nth_element(m.tris.begin() + fr.start, m.tris.begin() + mid, m.tris.begin() + fr.start + fr.count,
			[axis](const MeshTri &a, const MeshTri &b) {
				return (axis == 0 ? a.ctr.x : (axis == 1 ? a.ctr.y : a.ctr.z)) <
				       (axis == 0 ? b.ctr.x : (axis == 1 ? b.ctr.y : b.ctr.z));
			});
		const int left_idx = int(m.nodes.size());
		m.nodes[fr.ni].left = left_idx;
		m.nodes[fr.ni].start = 0;
		m.nodes[fr.ni].count = 0;
		m.nodes.push_back({});
		m.nodes.push_back({});
		st.push_back({left_idx + 1, mid, fr.count - half});
		st.push_back({left_idx, fr.start, half});
	}
	m.valid = true;
}

// Exact parity with Godot TriangleMesh::intersect_segment + safe edge/endpoint/tie fallback.
// Returns: 1 = clean hit, 0 = clean miss, -1 = boundary/edge/tie -> defer to Godot armor_mesh.
static inline int bvh_intersect_segment(const ClassMeshBvh &m, Vec la, Vec lb, Vec &out_p, Vec &out_n) {
	if (!m.valid || m.nodes.empty()) return -1;
	const Vec seg = lb - la;
	const bool hx = std::abs(seg.x) >= 1e-12f;
	const bool hy = std::abs(seg.y) >= 1e-12f;
	const bool hz = std::abs(seg.z) >= 1e-12f;
	const double ix = hx ? (1.0 / double(seg.x)) : 0.0;
	const double iy = hy ? (1.0 / double(seg.y)) : 0.0;
	const double iz = hz ? (1.0 / double(seg.z)) : 0.0;
	const double ox = la.x, oy = la.y, oz = la.z;
	float best_t = 1.001f;
	float best_d2 = 1e30f;
	float min_unc_d2 = 1e30f;
	bool best_unc = false;
	Vec best_p{0, 0, 0};
	int best_tri = -1;
	auto hit_box = [&](Vec lo, Vec hi) -> bool {
		double t0 = -1e-3, t1 = std::min(1.0 + 1e-3, double(best_t) + 1e-3);
		if (!hx) { if (ox < double(lo.x) - 1e-3 || ox > double(hi.x) + 1e-3) return false; }
		else {
			double a = (double(lo.x) - 1e-3 - ox) * ix, b = (double(hi.x) + 1e-3 - ox) * ix;
			if (a > b) std::swap(a, b);
			t0 = std::max(t0, a); t1 = std::min(t1, b);
			if (t0 > t1) return false;
		}
		if (!hy) { if (oy < double(lo.y) - 1e-3 || oy > double(hi.y) + 1e-3) return false; }
		else {
			double a = (double(lo.y) - 1e-3 - oy) * iy, b = (double(hi.y) + 1e-3 - oy) * iy;
			if (a > b) std::swap(a, b);
			t0 = std::max(t0, a); t1 = std::min(t1, b);
			if (t0 > t1) return false;
		}
		if (!hz) { if (oz < double(lo.z) - 1e-3 || oz > double(hi.z) + 1e-3) return false; }
		else {
			double a = (double(lo.z) - 1e-3 - oz) * iz, b = (double(hi.z) + 1e-3 - oz) * iz;
			if (a > b) std::swap(a, b);
			t0 = std::max(t0, a); t1 = std::min(t1, b);
			if (t0 > t1) return false;
		}
		return true;
	};
	int stack[64];
	int sp = 0;
	if (hit_box(m.nodes[0].lo, m.nodes[0].hi)) stack[sp++] = 0;
	while (sp > 0) {
		const MeshBvhNode &nd = m.nodes[stack[--sp]];
		if (nd.left < 0) {
			const int end = nd.start + nd.count;
			for (int i = nd.start; i < end; ++i) {
				const MeshTri &tr = m.tris[i];
				// Exact float32 parity with Godot Geometry3D::segment_intersects_triangle + TriangleMesh::intersect_segment
				const Vec h = vcross(seg, tr.e2);
				const float a = tr.e1.dot(h);
				if (std::abs(a) < 1e-5f) continue;
				const float f = 1.0f / a;
				const Vec s = la - tr.v0;
				const float u = f * s.dot(h);
				if (u < -2e-4f || u > 1.0f + 2e-4f) continue;
				const Vec q = vcross(s, tr.e1);
				const float v = f * seg.dot(q);
				if (v < -2e-4f || u + v > 1.0f + 2e-4f) continue;
				const float t = f * tr.e2.dot(q);
				if (t < -2e-4f || t > 1.0f + 2e-4f) continue;
				const bool near_edge = (u < 2e-4f || v < 2e-4f || u + v > 1.0f - 2e-4f);
				const bool near_end = (t <= 2e-4f || t >= 1.0f - 2e-4f);
				if (u >= 0.0f && u <= 1.0f && v >= 0.0f && u + v <= 1.0f && t > 1e-5f && t <= 1.0f) {
					const Vec res = la + seg * t;
					const Vec dr = res - la;
					const float d2 = dr.x * dr.x + dr.y * dr.y + dr.z * dr.z;
					if (best_tri >= 0 && std::abs(d2 - best_d2) < 1e-3f) {
						best_unc = true;
					}
					if (d2 < best_d2) {
						if (best_tri >= 0 && best_d2 - d2 < 1e-3f) {
							best_unc = true;
						} else {
							best_unc = near_edge || near_end || (std::abs(a) < 5e-5f);
						}
						best_d2 = d2;
						best_t = t;
						best_p = res;
						best_tri = i;
					}
				} else {
					const float ct = std::clamp(t, 0.0f, 1.0f);
					const Vec res = la + seg * ct;
					const Vec dr = res - la;
					const float d2 = dr.x * dr.x + dr.y * dr.y + dr.z * dr.z;
					if (d2 < min_unc_d2) min_unc_d2 = d2;
				}
			}
		} else {
			const int l = nd.left, r = nd.left + 1;
			if (sp < 62) {
				if (hit_box(m.nodes[r].lo, m.nodes[r].hi)) stack[sp++] = r;
				if (hit_box(m.nodes[l].lo, m.nodes[l].hi)) stack[sp++] = l;
			}
		}
	}
	if (best_tri < 0) return (min_unc_d2 < 1e29f) ? -1 : 0;
	if (best_unc || min_unc_d2 <= best_d2 + 1e-3f) return -1;
	out_p = best_p;
	out_n = m.tris[best_tri].n;
	if (out_n.dot(seg) > 0.0f) {
		out_n = Vec{-out_n.x, -out_n.y, -out_n.z};
	}
	return 1;
}

static inline int section_at_cpp(const PdcShipState &sh, Vec p) {
	const int n = int(sh.deck_min.size());
	if (n == 0) return 0;
	if (n == 1) return sh.deck_sec[0];
	double best = 1e300;
	double best_c = 1e300;
	int section = 0;
	for (int i = 0; i < n; ++i) {
		const Vec lo = sh.deck_min[i], hi = sh.deck_max[i];
		const float cx = p.x < lo.x ? lo.x : (p.x > hi.x ? hi.x : p.x);
		const float cy = p.y < lo.y ? lo.y : (p.y > hi.y ? hi.y : p.y);
		const float cz = p.z < lo.z ? lo.z : (p.z > hi.z ? hi.z : p.z);
		const float dx = cx - p.x, dy = cy - p.y, dz = cz - p.z;
		const double d = double(std::sqrt(dx * dx + dy * dy + dz * dz));
		if (d >= best + 1e-4) continue;
		const Vec ctr = sh.deck_ctr[i];
		const float dcx = ctr.x - p.x, dcy = ctr.y - p.y, dcz = ctr.z - p.z;
		const double c = double(dcx * dcx + dcy * dcy + dcz * dcz);
		if (d < best - 1e-4 || c < best_c) {
			best = d;
			best_c = c;
			section = sh.deck_sec[i];
		}
	}
	return section;
}

static inline int query_chunk_cpp(const PdcShipState &sh, int orig_box_i, const View<uint8_t> &mask, Vec p, Vec fn) {
	auto has_chunk = [&](int ci) -> bool {
		if (ci < 0) return false;
		int byte_i = ci >> 3;
		if (byte_i >= mask.n) return false;
		return (mask[byte_i] & uint8_t(1u << (ci & 7))) != 0;
	};
	if (orig_box_i < 0 || sh.surf_cls_id < 0 || size_t(sh.surf_cls_id) >= g_cls_chunks.size()) return -1;
	const auto &ct = g_cls_chunks[sh.surf_cls_id];
	if (!ct.valid || size_t(orig_box_i) >= ct.box_app_chunk.size()) return -1;
	const int app_c = ct.box_app_chunk[orig_box_i];
	if (app_c >= 0 && has_chunk(app_c)) return app_c;
	const int off = ct.box_off[orig_box_i];
	const int cnt = ct.box_cnt[orig_box_i];
	const double px = p.x, py = p.y, pz = p.z;
	const double nx = fn.x, ny = fn.y, nz = fn.z;
	int best_ci = -1;
	double best_score = -1e9;
	int best_struct = -1;
	double best_struct_d2 = 1e300;
	const int n_ch = int(ct.ch_lo.size());
	for (int k = 0; k < cnt; ++k) {
		const int ci = ct.box_cands[off + k];
		if (unsigned(ci) >= unsigned(n_ch)) continue;
		const Vec lo = ct.ch_lo[ci], hi = ct.ch_hi[ci];
		const double dx = px < lo.x ? double(lo.x) - px : (px > hi.x ? px - double(hi.x) : 0.0);
		const double dy = py < lo.y ? double(lo.y) - py : (py > hi.y ? py - double(hi.y) : 0.0);
		const double dz = pz < lo.z ? double(lo.z) - pz : (pz > hi.z ? pz - double(hi.z) : 0.0);
		const double d2 = dx * dx + dy * dy + dz * dz;
		const int kind = ct.ch_kind[ci];
		if (kind == 3) { // CHUNK_STRUCTURE
			if (has_chunk(ci) && d2 < best_struct_d2 && d2 <= 9.0) {
				best_struct_d2 = d2;
				best_struct = ci;
			}
			continue;
		}
		if (d2 > 6.25) continue;
		const Vec cn = ct.ch_norm[ci];
		const double nd = nx * double(cn.x) + ny * double(cn.y) + nz * double(cn.z);
		const bool is_up = has_chunk(ci);
		if (is_up && d2 == 0.0 && nd > 0.75 && kind == 2) { // CHUNK_PLATING
			return ci;
		}
		double score = nd * 4.0;
		if (d2 > 0.0) score -= std::sqrt(d2) * 1.5;
		if (kind == 2) score += 0.35;
		if (is_up) score += 3.0;
		if (score > best_score) {
			best_score = score;
			best_ci = ci;
		}
	}
	if (best_ci >= 0 && has_chunk(best_ci)) return best_ci;
	if (best_struct >= 0) return best_struct;
	return best_ci;
}

// Fast exact armor-box index lookup reusing g_pdc_ships[si].box_lo/box_hi
// (matches Ship.armor_hit: 1mm containment -> segment sweep -> nearest box).
void hit_box_index(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		const Vec p = a.vector(), la = a.vector(), lb = a.vector();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		int32_t *out = resize_result(result, 1);
		out[0] = find_hit_box_index(sh, p, la, lb);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_register_class_chunks(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int cls_id = a.count();
		auto box_app = a.ints();
		auto box_off = a.ints();
		auto box_cnt = a.ints();
		auto box_cands = a.ints();
		auto ch_lo = a.vectors();
		auto ch_hi = a.vectors();
		auto ch_norm = a.vectors();
		auto ch_kind = a.ints();
		if (a.remaining || cls_id > 4096 || box_off.n != box_app.n || box_cnt.n != box_app.n ||
				ch_hi.n != ch_lo.n || ch_norm.n != ch_lo.n || ch_kind.n != ch_lo.n) throw Invalid{};
		for (int bi = 0; bi < box_off.n; ++bi) {
			if (box_off[bi] < 0 || box_cnt[bi] < 0 || int64_t(box_off[bi]) + int64_t(box_cnt[bi]) > int64_t(box_cands.n)) {
				throw Invalid{};
			}
		}
		if (int(g_cls_chunks.size()) <= cls_id) g_cls_chunks.resize(size_t(cls_id + 1));
		auto &ct = g_cls_chunks[cls_id];
		ct.box_app_chunk.assign(box_app.n, -1);
		ct.box_off.assign(box_off.n, 0);
		ct.box_cnt.assign(box_cnt.n, 0);
		for (int i = 0; i < box_app.n; ++i) {
			ct.box_app_chunk[i] = box_app[i];
			ct.box_off[i] = box_off[i];
			ct.box_cnt[i] = box_cnt[i];
		}
		ct.box_cands.resize(box_cands.n);
		for (int i = 0; i < box_cands.n; ++i) ct.box_cands[i] = box_cands[i];
		ct.ch_lo.resize(ch_lo.n);
		ct.ch_hi.resize(ch_hi.n);
		ct.ch_norm.resize(ch_norm.n);
		ct.ch_kind.resize(ch_kind.n);
		for (int i = 0; i < ch_lo.n; ++i) {
			ct.ch_lo[i] = ch_lo[i];
			ct.ch_hi[i] = ch_hi[i];
			ct.ch_norm[i] = ch_norm[i];
			ct.ch_kind[i] = ch_kind[i];
		}
		ct.valid = true;
		int32_t *out = resize_result(result, 1);
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_sync_ship_surface(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		const int cls_id = a.signed_int();
		auto ext_lo = a.vectors();
		auto ext_hi = a.vectors();
		const Vec blo = a.vector(), bhi = a.vector();
		const int has_ext = a.count();
		auto box_orig = a.ints();
		auto wpd = a.floats();
		auto d_min = a.vectors();
		auto d_max = a.vectors();
		auto d_ctr = a.vectors();
		auto d_sec = a.ints();
		const double sh_armor = a.scalar();
		const double sh_len = a.scalar();
		const double sh_crad = a.scalar();
		const Vec hlo = a.vector(), hhi = a.vector();
		auto cmask = a.bytes();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size() || ext_hi.n != ext_lo.n ||
				d_max.n != d_min.n || d_ctr.n != d_min.n || d_sec.n != d_min.n) throw Invalid{};
		auto &sh = g_pdc_ships[si];
		sh.surf_cls_id = cls_id;
		sh.has_ext_bounds = has_ext != 0 && ext_lo.n > 0;
		sh.ext_blo = blo;
		sh.ext_bhi = bhi;
		sh.hlo = hlo;
		sh.hhi = hhi;
		sh.ext_lo.resize(ext_lo.n);
		sh.ext_hi.resize(ext_hi.n);
		for (int i = 0; i < ext_lo.n; ++i) {
			sh.ext_lo[i] = ext_lo[i];
			sh.ext_hi[i] = ext_hi[i];
		}
		sh.box_orig_i.resize(box_orig.n);
		for (int i = 0; i < box_orig.n; ++i) sh.box_orig_i[i] = box_orig[i];
		sh.wear_per_dmg.resize(wpd.n);
		for (int i = 0; i < wpd.n; ++i) sh.wear_per_dmg[i] = wpd[i];
		sh.deck_min.resize(d_min.n);
		sh.deck_max.resize(d_min.n);
		sh.deck_ctr.resize(d_min.n);
		sh.deck_sec.resize(d_min.n);
		for (int i = 0; i < d_min.n; ++i) {
			sh.deck_min[i] = d_min[i];
			sh.deck_max[i] = d_max[i];
			sh.deck_ctr[i] = d_ctr[i];
			sh.deck_sec[i] = d_sec[i];
		}
		sh.ship_armor = float(sh_armor);
		sh.ship_armor_d = sh_armor;
		sh.ship_length = float(sh_len);
		sh.crew_radius = float(sh_crad);
		sh.chunk_mask.resize(cmask.n);
		for (int i = 0; i < cmask.n; ++i) sh.chunk_mask[i] = cmask[i];
		sh.lost_cuts_synced = false;
		int32_t *out = resize_result(result, 1);
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_register_class_mesh(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int cls_id = a.count();
		auto faces = a.vectors();
		if (a.remaining || cls_id > 4096 || (faces.n % 3) != 0) throw Invalid{};
		if (int(g_cls_meshes.size()) <= cls_id) g_cls_meshes.resize(size_t(cls_id + 1));
		build_class_mesh_bvh(g_cls_meshes[cls_id], faces);
		int32_t *out = resize_result(result, 1);
		out[0] = g_cls_meshes[cls_id].valid ? 1 : 0;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_register_class_hull_tri(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int cls_id = a.count();
		auto faces = a.vectors();
		if (a.remaining || cls_id > 4096 || (faces.n % 3) != 0) throw Invalid{};
		if (int(g_cls_hull_tris.size()) <= cls_id) g_cls_hull_tris.resize(size_t(cls_id + 1));
		build_class_mesh_bvh(g_cls_hull_tris[cls_id], faces);
		int32_t *out = resize_result(result, 1);
		out[0] = g_cls_hull_tris[cls_id].valid ? 1 : 0;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_set_ship_cls_ids(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto cls_ids = a.ints();
		auto full_masks = a.ints();
		if (a.remaining || size_t(cls_ids.n) != g_pdc_ships.size() || full_masks.n != cls_ids.n) throw Invalid{};
		for (int i = 0; i < cls_ids.n; ++i) {
			g_pdc_ships[i].surf_cls_id = cls_ids[i];
			g_pdc_ships[i].full_mask = full_masks[i];
		}
		int32_t *out = resize_result(result, 1);
		out[0] = cls_ids.n;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_sync_ship_lost_cuts(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		auto box_sec = a.ints();
		auto sec_lo = a.vectors(), sec_hi = a.vectors();
		auto sec_has = a.ints(), sec_off = a.ints(), sec_cnt = a.ints();
		auto cut_f = a.floats();
		auto cut_i = a.ints();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		auto &sh = g_pdc_ships[si];
		if (cut_f.n == 0) {
			sh.has_lost_cuts = false;
			sh.lost_cuts_synced = true;
			sh.lost_cuts.clear();
			int32_t *out = resize_result(result, 1);
			out[0] = 0;
			return;
		}
		const int nsec = sec_lo.n;
		if (sec_hi.n != nsec || sec_has.n != nsec || sec_off.n != nsec || sec_cnt.n != nsec) throw Invalid{};
		auto cuts = hull_cut::unpack_cuts(cut_f, cut_i);
		const int nc = int(cuts.size());
		for (int s = 0; s < nsec; ++s) {
			if (sec_off[s] < 0 || sec_cnt[s] < 0 || sec_off[s] + sec_cnt[s] > nc) throw Invalid{};
		}
		sh.box_section.resize(box_sec.n);
		for (int i = 0; i < box_sec.n; ++i) sh.box_section[i] = box_sec[i];
		sh.lost_sec_lo.resize(nsec);
		sh.lost_sec_hi.resize(nsec);
		sh.lost_sec_has.resize(nsec);
		sh.lost_sec_off.resize(nsec);
		sh.lost_sec_cnt.resize(nsec);
		for (int s = 0; s < nsec; ++s) {
			sh.lost_sec_lo[s] = sec_lo[s];
			sh.lost_sec_hi[s] = sec_hi[s];
			sh.lost_sec_has[s] = sec_has[s] != 0 ? 1 : 0;
			sh.lost_sec_off[s] = sec_off[s];
			sh.lost_sec_cnt[s] = sec_cnt[s];
		}
		sh.lost_cuts = std::move(cuts);
		sh.has_lost_cuts = true;
		sh.lost_cuts_synced = true;
		int32_t *out = resize_result(result, 1);
		out[0] = nc;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

static inline bool is_point_in_lost_chunk_cpp(const PdcShipState &sh, Vec p, int orig_bi) {
	if (!sh.has_lost_cuts) return false;
	const int si = (orig_bi >= 0 && size_t(orig_bi) < sh.box_section.size())
		? sh.box_section[orig_bi] : section_at_cpp(sh, p);
	if (si < 0 || size_t(si) >= sh.lost_sec_has.size() || !sh.lost_sec_has[si]) return false;
	const Vec slo = sh.lost_sec_lo[si], shi = sh.lost_sec_hi[si];
	// Exact Godot AABB::has_point half-open bounds [lo, hi)
	if (p.x < slo.x || p.x >= shi.x || p.y < slo.y || p.y >= shi.y || p.z < slo.z || p.z >= shi.z) return false;
	const int off = sh.lost_sec_off[si], cnt = sh.lost_sec_cnt[si];
	for (int k = 0; k < cnt; ++k) {
		const auto &cut = sh.lost_cuts[off + k];
		if (p.x >= cut.box.x0 && p.x < cut.box.x1 &&
			p.y >= cut.box.y0 && p.y < cut.box.y1 &&
			p.z >= cut.box.z0 && p.z < cut.box.z1) {
			if (hull_cut::eval_field_pruned(cut, p, false, -1e8f) >= -0.08f) return true;
		}
	}
	return false;
}

void pdc_sync_ship_chunks(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		auto cmask = a.bytes();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		auto &sh = g_pdc_ships[si];
		sh.chunk_mask.resize(cmask.n);
		for (int i = 0; i < cmask.n; ++i) sh.chunk_mask[i] = cmask[i];
		sh.lost_cuts_synced = false;
		int32_t *out = resize_result(result, 1);
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void pdc_register_class_solids(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int cls_id = a.count();
		auto sec_lo = a.vectors();
		auto sec_hi = a.vectors();
		auto sec_has = a.ints();
		auto sol_sec = a.ints();
		auto sol_lo = a.vectors();
		auto sol_hi = a.vectors();
		auto inv_bx = a.vectors();
		auto inv_by = a.vectors();
		auto inv_bz = a.vectors();
		auto inv_o = a.vectors();
		auto params = a.floats();
		const int ns = sec_lo.n;
		const int k = sol_sec.n;
		if (a.remaining || cls_id > 4096 || sec_hi.n != ns || sec_has.n != ns ||
				sol_lo.n != k || sol_hi.n != k || inv_bx.n != k || inv_by.n != k ||
				inv_bz.n != k || inv_o.n != k || params.n != k * 12) throw Invalid{};
		if (int(g_cls_solids.size()) <= cls_id) g_cls_solids.resize(size_t(cls_id + 1));
		auto &cs = g_cls_solids[cls_id];
		cs.sec_lo.resize(ns); cs.sec_hi.resize(ns); cs.sec_has.resize(ns);
		for (int i = 0; i < ns; ++i) {
			cs.sec_lo[i] = sec_lo[i];
			cs.sec_hi[i] = sec_hi[i];
			cs.sec_has[i] = sec_has[i] != 0 ? 1 : 0;
		}
		cs.solids.resize(k);
		for (int i = 0; i < k; ++i) {
			auto &s = cs.solids[i];
			s.sec = sol_sec[i];
			s.lo = sol_lo[i]; s.hi = sol_hi[i];
			s.ibx = inv_bx[i]; s.iby = inv_by[i]; s.ibz = inv_bz[i]; s.io = inv_o[i];
			const int o = i * 12;
			s.z0 = params[o + 0]; s.z1 = params[o + 1];
			s.w0 = params[o + 2]; s.w1 = params[o + 3];
			s.h0 = params[o + 4]; s.h1 = params[o + 5];
			s.ox0 = params[o + 6]; s.ox1 = params[o + 7];
			s.oy0 = params[o + 8]; s.oy1 = params[o + 9];
			s.rnd = int32_t(params[o + 10]);
			s.chm = params[o + 11];
		}
		cs.valid = true;
		int32_t *out = resize_result(result, 1);
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

static inline bool point_inside_hull_cpp(const ClassSolids &cs, int32_t attached_mask, Vec p, float inset) {
	if (!cs.valid) return true;
	const int ns = int(cs.sec_has.size());
	const int ks = int(cs.solids.size());
	for (int i = 0; i < ks; ++i) {
		const HullSolid &s = cs.solids[i];
		const int si = s.sec;
		if (unsigned(si) >= unsigned(ns) || !cs.sec_has[si] || (attached_mask & (1 << si)) == 0) continue;
		const Vec slo = cs.sec_lo[si], shi = cs.sec_hi[si];
		if (p.x < slo.x - 0.002f || p.x > shi.x + 0.002f ||
			p.y < slo.y - 0.002f || p.y > shi.y + 0.002f ||
			p.z < slo.z - 0.002f || p.z > shi.z + 0.002f) continue;
		if (p.x < s.lo.x - 0.002f || p.x > s.hi.x + 0.002f ||
			p.y < s.lo.y - 0.002f || p.y > s.hi.y + 0.002f ||
			p.z < s.lo.z - 0.002f || p.z > s.hi.z + 0.002f) continue;
		// Godot Transform3D * p = basis.x * p.x + basis.y * p.y + basis.z * p.z + origin
		const Vec lp{
			s.ibx.x * p.x + s.iby.x * p.y + s.ibz.x * p.z + s.io.x,
			s.ibx.y * p.x + s.iby.y * p.y + s.ibz.y * p.z + s.io.y,
			s.ibx.z * p.x + s.iby.z * p.y + s.ibz.z * p.z + s.io.z
		};
		const double zmin = std::min(double(s.z0), double(s.z1));
		const double zmax = std::max(double(s.z0), double(s.z1));
		if (double(lp.z) < zmin + double(inset) || double(lp.z) > zmax - double(inset)) continue;
		const double dz = double(s.z1) - double(s.z0);
		const double f = (std::abs(dz) < 1e-5) ? 0.0 : (double(lp.z) - double(s.z0)) / dz;
		const double w = (std::max(double(s.w0), 0.02) + (std::max(double(s.w1), 0.02) - std::max(double(s.w0), 0.02)) * f) * 0.5 - double(inset);
		const double h = (std::max(double(s.h0), 0.02) + (std::max(double(s.h1), 0.02) - std::max(double(s.h0), 0.02)) * f) * 0.5 - double(inset);
		if (w <= 0.0 || h <= 0.0) continue;
		const double dx = std::abs(double(lp.x) - (double(s.ox0) + (double(s.ox1) - double(s.ox0)) * f));
		const double dy = std::abs(double(lp.y) - (double(s.oy0) + (double(s.oy1) - double(s.oy0)) * f));
		if (s.rnd > 0) {
			if ((dx * dx) / (w * w) + (dy * dy) / (h * h) <= 1.0) return true;
		} else if (dx <= w && dy <= h && (s.chm <= 0.0f || dx + dy <= w + h - double(s.chm) * std::min(w, h))) {
			return true;
		}
	}
	return false;
}

void pdc_sync_ship_mesh(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		auto faces = a.vectors();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size() || (faces.n % 3) != 0) throw Invalid{};
		auto &sh = g_pdc_ships[si];
		if (faces.n == 0) {
			sh.use_custom_bvh = false;
			sh.custom_bvh.valid = false;
			sh.custom_bvh.tris.clear();
			sh.custom_bvh.nodes.clear();
		} else {
			build_class_mesh_bvh(sh.custom_bvh, faces);
			sh.use_custom_bvh = sh.custom_bvh.valid;
		}
		int32_t *out = resize_result(result, 1);
		out[0] = 1;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Combined exact ShipStructure.chunk_at + DamageModel._surface external-module AABB query.
// Returns PackedInt32Array: [chunk_i, ext_hit_0, ext_hit_1, ...].
void kinetic_surface_query(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		const int orig_box_i = a.signed_int();
		auto mask = a.bytes();
		const Vec p = a.vector(), fn = a.vector();
		const double surf_r = a.scalar();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		auto has_chunk = [&](int ci) -> bool {
			if (ci < 0) return false;
			int byte_i = ci >> 3;
			if (byte_i >= mask.n) return false;
			return (mask[byte_i] & uint8_t(1u << (ci & 7))) != 0;
		};
		int res_ci = -1;
		if (orig_box_i >= 0 && sh.surf_cls_id >= 0 && size_t(sh.surf_cls_id) < g_cls_chunks.size()) {
			const auto &ct = g_cls_chunks[sh.surf_cls_id];
			if (ct.valid && size_t(orig_box_i) < ct.box_app_chunk.size()) {
				const int app_c = ct.box_app_chunk[orig_box_i];
				if (app_c >= 0 && has_chunk(app_c)) {
					res_ci = app_c;
				} else {
					const int off = ct.box_off[orig_box_i];
					const int cnt = ct.box_cnt[orig_box_i];
					const double px = p.x, py = p.y, pz = p.z;
					const double nx = fn.x, ny = fn.y, nz = fn.z;
					int best_ci = -1;
					double best_score = -1e9;
					int best_struct = -1;
					double best_struct_d2 = 1e300;
					bool early = false;
					const int n_ch = int(ct.ch_lo.size());
					for (int k = 0; k < cnt; ++k) {
						const int ci = ct.box_cands[off + k];
						if (unsigned(ci) >= unsigned(n_ch)) continue;
						const Vec lo = ct.ch_lo[ci], hi = ct.ch_hi[ci];
						const double dx = px < lo.x ? double(lo.x) - px : (px > hi.x ? px - double(hi.x) : 0.0);
						const double dy = py < lo.y ? double(lo.y) - py : (py > hi.y ? py - double(hi.y) : 0.0);
						const double dz = pz < lo.z ? double(lo.z) - pz : (pz > hi.z ? pz - double(hi.z) : 0.0);
						const double d2 = dx * dx + dy * dy + dz * dz;
						const int kind = ct.ch_kind[ci];
						if (kind == 3) { // CHUNK_STRUCTURE
							if (has_chunk(ci) && d2 < best_struct_d2 && d2 <= 9.0) {
								best_struct_d2 = d2;
								best_struct = ci;
							}
							continue;
						}
						if (d2 > 6.25) continue;
						const Vec cn = ct.ch_norm[ci];
						const double nd = nx * double(cn.x) + ny * double(cn.y) + nz * double(cn.z);
						const bool is_up = has_chunk(ci);
						if (is_up && d2 == 0.0 && nd > 0.75 && kind == 2) { // CHUNK_PLATING
							res_ci = ci;
							early = true;
							break;
						}
						double score = nd * 4.0;
						if (d2 > 0.0) score -= std::sqrt(d2) * 1.5;
						if (kind == 2) score += 0.35;
						if (is_up) score += 3.0;
						if (score > best_score) {
							best_score = score;
							best_ci = ci;
						}
					}
					if (!early) {
						if (best_ci >= 0 && has_chunk(best_ci)) res_ci = best_ci;
						else if (best_struct >= 0) res_ci = best_struct;
						else res_ci = best_ci;
					}
				}
			}
		}
		int32_t hit_buf[64];
		int n_ext_hits = 0;
		std::vector<int32_t> extra_hits;
		if (surf_r > 0.0 && sh.has_ext_bounds) {
			const double px = p.x, py = p.y, pz = p.z;
			const double r2 = surf_r * surf_r;
			const int ne = int(sh.ext_lo.size());
			for (int ei = 0; ei < ne; ++ei) {
				const Vec lo = sh.ext_lo[ei], hi = sh.ext_hi[ei];
				const double dx = px < lo.x ? double(lo.x) - px : (px > hi.x ? px - double(hi.x) : 0.0);
				const double dy = py < lo.y ? double(lo.y) - py : (py > hi.y ? py - double(hi.y) : 0.0);
				const double dz = pz < lo.z ? double(lo.z) - pz : (pz > hi.z ? pz - double(hi.z) : 0.0);
				if (dx * dx + dy * dy + dz * dz <= r2) {
					if (n_ext_hits < 64) hit_buf[n_ext_hits++] = ei;
					else extra_hits.push_back(ei);
				}
			}
		}
		const int total_out = 1 + n_ext_hits + int(extra_hits.size());
		int32_t *out = resize_result(result, total_out);
		out[0] = res_ci;
		for (int i = 0; i < n_ext_hits; ++i) out[1 + i] = hit_buf[i];
		for (size_t i = 0; i < extra_hits.size(); ++i) out[1 + n_ext_hits + i] = extra_hits[i];
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Fused C++17 entry evaluator for exterior kinetic hits:
// hit_box_index + kinetic_surface_query + plate_and_wear_chunk + ricochet/pen
// + section_at + path ray (modules/crew/joints) in ONE call (read-only on wear!).
// Returns PackedFloat32Array:
//   [0..11]: status(0=ric,1=nonpen,2=pen), box_i, orig_bi, ci, face, new_w, new_cw,
//            eff_armor, entry_sec, need_kchunk, n_ext, n_path
//   [12 .. 12+n_ext-1]: ext module indices
//   [12+n_ext .. ]: n_path * 4 floats (t, type, idx, span)
void kinetic_eval_entry(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		const Vec p = a.vector(), la = a.vector(), lb = a.vector(), dir = a.vector(), face_n = a.vector();
		auto mask = a.bytes();
		auto armor_wear = a.floats();
		auto chunk_wear = a.floats();
		const double pen = a.scalar(), dmg = a.scalar(), surf_r_max = a.scalar(), crew_rad = a.scalar();
		const int hits_cnt = a.count();
		const int do_ray = a.count();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		const int box_i = find_hit_box_index(sh, p, la, lb);
		if (box_i < 0 || size_t(box_i) >= sh.box_orig_i.size() || size_t(box_i) >= sh.wear_per_dmg.size()) throw Invalid{};
		const int orig_bi = sh.box_orig_i[box_i];
		const int ci = query_chunk_cpp(sh, orig_bi, mask, p, face_n);
		auto has_chunk = [&](int c) -> bool {
			if (c < 0) return false;
			int byte_i = c >> 3;
			if (byte_i >= mask.n) return false;
			return (mask[byte_i] & uint8_t(1u << (c & 7))) != 0;
		};
		const int face = plate_index_cpp(box_i, face_n);
		if (unsigned(face) >= unsigned(armor_wear.n)) throw Invalid{};
		const double arm = double(sh.ship_armor);
		const double cur_w = double(armor_wear[face]);
		const double base_pl = std::max(0.0, arm - cur_w);
		double plate = base_pl;
		const bool ci_up = (ci >= 0 && ci < chunk_wear.n && has_chunk(ci));
		if (ci_up) {
			plate = std::min(base_pl, std::max(0.0, arm - double(chunk_wear[ci])));
		}
		const double delta = dmg * double(hits_cnt) * double(sh.wear_per_dmg[box_i]);
		const double new_w = std::min(arm, cur_w + delta);
		const double new_cw = ci_up ? std::min(arm, double(chunk_wear[ci]) + delta * 1.4) : -1.0;
		const double cos_i = std::abs(double(dir.dot(face_n)));
		const double eff_armor = plate / std::max(cos_i, 0.25);

		int status = 2;
		if (cos_i < 0.17 && pen < plate * 6.0) status = 0;
		else if (pen <= eff_armor) status = 1;

		int need_kchunk = 0;
		if (status >= 1 && ci_up) {
			int kind = 2;
			if (sh.surf_cls_id >= 0 && size_t(sh.surf_cls_id) < g_cls_chunks.size()) {
				const auto &ct = g_cls_chunks[sh.surf_cls_id];
				if (size_t(ci) < ct.ch_kind.size()) kind = ct.ch_kind[ci];
			}
			if (kind != 2 || dmg >= 130.0 || (new_cw / std::max(arm, 1.0)) > 0.65) {
				need_kchunk = 1;
			}
		}

		int32_t ext_buf[64];
		int n_ext = 0;
		std::vector<int32_t> ext_extra;
		if (status >= 1 && surf_r_max > 0.0 && sh.has_ext_bounds) {
			const double px = p.x, py = p.y, pz = p.z;
			const double r2 = surf_r_max * surf_r_max;
			const int ne = int(sh.ext_lo.size());
			for (int ei = 0; ei < ne; ++ei) {
				const Vec lo = sh.ext_lo[ei], hi = sh.ext_hi[ei];
				const double dx = px < lo.x ? double(lo.x) - px : (px > hi.x ? px - double(hi.x) : 0.0);
				const double dy = py < lo.y ? double(lo.y) - py : (py > hi.y ? py - double(hi.y) : 0.0);
				const double dz = pz < lo.z ? double(lo.z) - pz : (pz > hi.z ? pz - double(hi.z) : 0.0);
				if (dx * dx + dy * dy + dz * dz <= r2) {
					if (n_ext < 64) ext_buf[n_ext++] = ei;
					else ext_extra.push_back(ei);
				}
			}
		}
		const int total_ext = n_ext + int(ext_extra.size());

		struct PathHit { double t; int type; int idx; float span; };
		static thread_local std::vector<PathHit> phits;
		phits.clear();
		int entry_sec = -1;
		if (status == 2) {
			entry_sec = section_at_cpp(sh, p);
		}
		if (((status == 2 && do_ray != 0) || do_ray >= 2) && sh.ray_ready) {
			const Slab sx(p.x, double(dir.x));
			const Slab sy(p.y, double(dir.y));
			const Slab sz(p.z, double(dir.z));
			const int nm = int(sh.ray_mod_lo.size());
			for (int i = 0; i < nm; ++i) {
				if (sh.ray_mod_skip[i]) continue;
				const Vec lo = sh.ray_mod_lo[i], hi = sh.ray_mod_hi[i];
				double tmin = 0.0, tmax = 1e30;
				if (!sx.cut(lo.x, hi.x, tmin, tmax)) continue;
				if (!sy.cut(lo.y, hi.y, tmin, tmax)) continue;
				if (!sz.cut(lo.z, hi.z, tmin, tmax)) continue;
				if (tmax > 0.0) phits.push_back({tmin, 0, i, float(tmax - tmin)});
			}
			const double cr2 = crew_rad * crew_rad;
			const int nc = int(sh.ray_crew_pos.size());
			for (int i = 0; i < nc; ++i) {
				if (sh.ray_crew_dead[i]) continue;
				const Vec oc = p - sh.ray_crew_pos[i];
				const double b = double(oc.dot(dir));
				const double disc = b * b - (double(oc.squared()) - cr2);
				if (disc >= 0.0) {
					const double sq = std::sqrt(disc);
					double t = -b - sq;
					if (t < 0.0) t = -b + sq;
					if (t >= 0.0) phits.push_back({t, 1, i, 0.0f});
				}
			}
			const int nj = int(sh.ray_jnt_lo.size());
			for (int i = 0; i < nj; ++i) {
				const Vec lo = sh.ray_jnt_lo[i], hi = sh.ray_jnt_hi[i];
				double tmin = 0.0, tmax = 1e30;
				if (!sx.cut(lo.x, hi.x, tmin, tmax)) continue;
				if (!sy.cut(lo.y, hi.y, tmin, tmax)) continue;
				if (!sz.cut(lo.z, hi.z, tmin, tmax)) continue;
				if (tmax > 0.0) phits.push_back({tmin, 2, i, float(tmax - tmin)});
			}
			if (phits.size() > 1) {
				std::stable_sort(phits.begin(), phits.end(), [](const PathHit &x, const PathHit &y) {
					return x.t < y.t;
				});
			}
		}

		const int n_path = int(phits.size());
		float *out = alloc_f32(result, int64_t(12 + total_ext + n_path * 4));
		out[0] = float(status);
		out[1] = float(box_i);
		out[2] = float(orig_bi);
		out[3] = float(ci);
		out[4] = float(face);
		out[5] = float(new_w);
		out[6] = float(new_cw);
		out[7] = float(eff_armor);
		out[8] = float(entry_sec);
		out[9] = float(need_kchunk);
		out[10] = float(total_ext);
		out[11] = float(n_path);
		float *po = out + 12;
		for (int i = 0; i < n_ext; ++i) *po++ = float(ext_buf[i]);
		for (size_t i = 0; i < ext_extra.size(); ++i) *po++ = float(ext_extra[i]);
		for (int i = 0; i < n_path; ++i) {
			po[0] = float(phits[i].t);
			po[1] = float(phits[i].type);
			po[2] = float(phits[i].idx);
			po[3] = phits[i].span;
			po += 4;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Fused C++17 far-wall exit check + spall rays in ONE call (read-only on wear!).
// Returns PackedFloat32Array:
//   [0..7]: far_box_i, far_orig_bi, far_ci, far_face, far_plate, far_new_w, far_new_cw, far_sec
//   [8 .. 8 + ns*2 - 1]: (best_type, best_idx) per spall ray
void kinetic_far_and_spall(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		const int has_far = a.count();
		const Vec far_p = a.vector(), far_la = a.vector(), far_lb = a.vector(), far_n = a.vector();
		auto mask = a.bytes();
		auto armor_wear = a.floats();
		auto chunk_wear = a.floats();
		const double dmg_far = a.scalar();
		const Vec sp_orig = a.vector();
		auto sp_dirs = a.vectors();
		const double sp_len = a.scalar(), crew_rad = a.scalar();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		int f_box = -1, f_orig = -1, f_ci = -1, f_face = -1, f_sec = -1;
		double f_plate = 0.0, f_nw = -1.0, f_ncw = -1.0;
		if (has_far != 0) {
			f_box = find_hit_box_index(sh, far_p, far_la, far_lb);
			if (f_box >= 0 && size_t(f_box) < sh.box_orig_i.size() && size_t(f_box) < sh.wear_per_dmg.size()) {
				f_orig = sh.box_orig_i[f_box];
				f_ci = query_chunk_cpp(sh, f_orig, mask, far_p, far_n);
				auto has_chunk = [&](int c) -> bool {
					if (c < 0) return false;
					int byte_i = c >> 3;
					if (byte_i >= mask.n) return false;
					return (mask[byte_i] & uint8_t(1u << (c & 7))) != 0;
				};
				f_face = plate_index_cpp(f_box, far_n);
				if (unsigned(f_face) < unsigned(armor_wear.n)) {
					const double arm = double(sh.ship_armor);
					const double cur_w = double(armor_wear[f_face]);
					const double base_pl = std::max(0.0, arm - cur_w);
					f_plate = base_pl;
					const bool ci_up = (f_ci >= 0 && f_ci < chunk_wear.n && has_chunk(f_ci));
					if (ci_up) f_plate = std::min(base_pl, std::max(0.0, arm - double(chunk_wear[f_ci])));
					const double delta = dmg_far * double(sh.wear_per_dmg[f_box]);
					f_nw = std::min(arm, cur_w + delta);
					f_ncw = ci_up ? std::min(arm, double(chunk_wear[f_ci]) + delta * 1.4) : -1.0;
				}
				f_sec = section_at_cpp(sh, far_p);
			}
		}
		const int ns = sp_dirs.n;
		float *out = alloc_f32(result, int64_t(8 + ns * 2));
		out[0] = float(f_box);
		out[1] = float(f_orig);
		out[2] = float(f_ci);
		out[3] = float(f_face);
		out[4] = float(f_plate);
		out[5] = float(f_nw);
		out[6] = float(f_ncw);
		out[7] = float(f_sec);
		float *po = out + 8;
		const double scr2 = (crew_rad * 0.8) * (crew_rad * 0.8);
		const int nm = sh.ray_ready ? int(sh.ray_mod_lo.size()) : 0;
		const int nc = sh.ray_ready ? int(sh.ray_crew_pos.size()) : 0;
		for (int s = 0; s < ns; ++s) {
			const Vec sd = sp_dirs[s];
			const Slab ssx(sp_orig.x, double(sd.x));
			const Slab ssy(sp_orig.y, double(sd.y));
			const Slab ssz(sp_orig.z, double(sd.z));
			double best_t = sp_len;
			int best_type = -1, best_idx = -1;
			for (int i = 0; i < nm; ++i) {
				if (sh.ray_mod_skip[i]) continue;
				const Vec lo = sh.ray_mod_lo[i], hi = sh.ray_mod_hi[i];
				double tmin = 0.0, tmax = best_t;
				if (!ssx.cut(lo.x, hi.x, tmin, tmax)) continue;
				if (!ssy.cut(lo.y, hi.y, tmin, tmax)) continue;
				if (!ssz.cut(lo.z, hi.z, tmin, tmax)) continue;
				if (tmax > 0.0 && tmin < best_t) {
					best_t = tmin;
					best_type = 0;
					best_idx = i;
				}
			}
			for (int i = 0; i < nc; ++i) {
				if (sh.ray_crew_dead[i]) continue;
				const Vec oc = sp_orig - sh.ray_crew_pos[i];
				const double b = double(oc.dot(sd));
				const double disc = b * b - (double(oc.squared()) - scr2);
				if (disc >= 0.0) {
					const double sq = std::sqrt(disc);
					double t = -b - sq;
					if (t < 0.0) t = -b + sq;
					if (t >= 0.0 && t < best_t) {
						best_t = t;
						best_type = 1;
						best_idx = i;
					}
				}
			}
			po[0] = float(best_type);
			po[1] = float(best_idx);
			po += 2;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void kinetic_spall_one(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int si = a.count();
		const Vec sp_orig = a.vector(), sd = a.vector();
		const double sp_len = a.scalar(), crew_rad = a.scalar();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		double best_t = sp_len;
		int best_type = -1, best_idx = -1;
		if (sh.ray_ready) {
			const Slab ssx(sp_orig.x, double(sd.x));
			const Slab ssy(sp_orig.y, double(sd.y));
			const Slab ssz(sp_orig.z, double(sd.z));
			const int nm = int(sh.ray_mod_lo.size());
			for (int i = 0; i < nm; ++i) {
				if (sh.ray_mod_skip[i]) continue;
				const Vec lo = sh.ray_mod_lo[i], hi = sh.ray_mod_hi[i];
				double tmin = 0.0, tmax = best_t;
				if (!ssx.cut(lo.x, hi.x, tmin, tmax)) continue;
				if (!ssy.cut(lo.y, hi.y, tmin, tmax)) continue;
				if (!ssz.cut(lo.z, hi.z, tmin, tmax)) continue;
				if (tmax > 0.0 && tmin < best_t) {
					best_t = tmin; best_type = 0; best_idx = i;
				}
			}
			const double scr2 = (crew_rad * 0.8) * (crew_rad * 0.8);
			const int nc = int(sh.ray_crew_pos.size());
			for (int i = 0; i < nc; ++i) {
				if (sh.ray_crew_dead[i]) continue;
				const Vec oc = sp_orig - sh.ray_crew_pos[i];
				const double b = double(oc.dot(sd));
				const double disc = b * b - (double(oc.squared()) - scr2);
				if (disc >= 0.0) {
					const double sq = std::sqrt(disc);
					double t = -b - sq;
					if (t < 0.0) t = -b + sq;
					if (t >= 0.0 && t < best_t) {
						best_t = t; best_type = 1; best_idx = i;
					}
				}
			}
		}
		int32_t *out = resize_result(result, 2);
		out[0] = best_type;
		out[1] = best_idx;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Deferred interior path + spall proximity + reverse far-wall BVH detail.
// Invoked lazily only when entry classification proves penetration (status==2)
// or by legacy v1 callers, eliminating interior work on intact armor bounces.
static inline void ensure_pre_cand_detail(PreCand &co) {
	if (co.detail_done) return;
	co.detail_done = 1;
	const int si = co.ship_idx;
	if (unsigned(si) >= g_pdc_ships.size()) return;
	const auto &sh = g_pdc_ships[si];
	const int cm_n = int(g_cls_meshes.size());
	const ClassMeshBvh *mesh_ptr = sh.use_custom_bvh
		? &sh.custom_bvh
		: ((sh.surf_cls_id >= 0 && sh.surf_cls_id < cm_n) ? &g_cls_meshes[sh.surf_cls_id] : nullptr);
	if (mesh_ptr == nullptr || !mesh_ptr->valid || !sh.ray_ready) {
		co.has_far |= 4;
		return;
	}
	const auto &mesh = *mesh_ptr;
	const Vec p = co.p;
	const Vec dir = co.dir;
	View<uint8_t> mask_v{sh.chunk_mask.empty() ? nullptr : sh.chunk_mask.data(), int(sh.chunk_mask.size())};
	co.phits.clear();
	co.has_far = 0;

	const Slab sx(p.x, double(dir.x));
	const Slab sy(p.y, double(dir.y));
	const Slab sz(p.z, double(dir.z));
	const Vec sp_o = p + dir * 0.3f;
	const double sp_ox = sp_o.x, sp_oy = sp_o.y, sp_oz = sp_o.z;
	constexpr double SP_MOD_R2 = 4.05 * 4.05;
	const double sp_cr_r = 4.05 + double(sh.crew_radius) * 0.8;
	const double sp_cr_r2 = sp_cr_r * sp_cr_r;
	bool near_spall = false;
	const int nm = int(sh.ray_mod_lo.size());
	for (int i = 0; i < nm; ++i) {
		if (sh.ray_mod_skip[i]) continue;
		const Vec lo = sh.ray_mod_lo[i], hi = sh.ray_mod_hi[i];
		if (!near_spall) {
			const double dxs = sp_ox < lo.x ? double(lo.x) - sp_ox : (sp_ox > hi.x ? sp_ox - double(hi.x) : 0.0);
			const double dys = sp_oy < lo.y ? double(lo.y) - sp_oy : (sp_oy > hi.y ? sp_oy - double(hi.y) : 0.0);
			const double dzs = sp_oz < lo.z ? double(lo.z) - sp_oz : (sp_oz > hi.z ? sp_oz - double(hi.z) : 0.0);
			if (dxs * dxs + dys * dys + dzs * dzs <= SP_MOD_R2) near_spall = true;
		}
		double tmin = 0.0, tmax = 1e30;
		if (!sx.cut(lo.x, hi.x, tmin, tmax)) continue;
		if (!sy.cut(lo.y, hi.y, tmin, tmax)) continue;
		if (!sz.cut(lo.z, hi.z, tmin, tmax)) continue;
		if (tmax > 0.0) co.phits.push_back({tmin, 0, i, float(tmax - tmin)});
	}
	const double cr2 = double(sh.crew_radius) * double(sh.crew_radius);
	const int nc_cr = int(sh.ray_crew_pos.size());
	for (int i = 0; i < nc_cr; ++i) {
		if (sh.ray_crew_dead[i]) continue;
		if (!near_spall) {
			const Vec dsc = sp_o - sh.ray_crew_pos[i];
			if (double(dsc.squared()) <= sp_cr_r2) near_spall = true;
		}
		const Vec oc = p - sh.ray_crew_pos[i];
		const double b = double(oc.dot(dir));
		const double disc = b * b - (double(oc.squared()) - cr2);
		if (disc >= 0.0) {
			const double sq = std::sqrt(disc);
			double t = -b - sq;
			if (t < 0.0) t = -b + sq;
			if (t >= 0.0) co.phits.push_back({t, 1, i, 0.0f});
		}
	}
	const int nj = int(sh.ray_jnt_lo.size());
	for (int i = 0; i < nj; ++i) {
		const Vec lo = sh.ray_jnt_lo[i], hi = sh.ray_jnt_hi[i];
		double tmin = 0.0, tmax = 1e30;
		if (!sx.cut(lo.x, hi.x, tmin, tmax)) continue;
		if (!sy.cut(lo.y, hi.y, tmin, tmax)) continue;
		if (!sz.cut(lo.z, hi.z, tmin, tmax)) continue;
		if (tmax > 0.0) co.phits.push_back({tmin, 2, i, float(tmax - tmin)});
	}
	if (co.phits.size() > 1) {
		std::stable_sort(co.phits.begin(), co.phits.end(), [](const PrePathHit &x, const PrePathHit &y) {
			return x.t < y.t;
		});
	}
	const Vec far_la = p + dir * (sh.rad * 2.2f);
	const Vec far_lb = p + dir * 0.01f;
	Vec fp{0,0,0}, fcn{0,0,0};
	const int far_rc = bvh_intersect_segment(mesh, far_la, far_lb, fp, fcn);
	if (far_rc < 0) {
		co.has_far |= 4;
	} else if (far_rc > 0) {
		const Vec fn = (fcn.dot(dir) < 0.0f) ? Vec{-fcn.x, -fcn.y, -fcn.z} : fcn;
		const int fbox = find_hit_box_index(sh, fp, far_la, far_lb);
		if (fbox >= 0 && size_t(fbox) < sh.box_orig_i.size()) {
			co.has_far = 1;
			co.far_p = fp;
			co.far_n = fn;
			co.far_box_i = fbox;
			co.far_orig_bi = sh.box_orig_i[fbox];
			co.far_ci = query_chunk_cpp(sh, co.far_orig_bi, mask_v, fp, fn);
			co.far_face = plate_index_cpp(fbox, fn);
			co.far_sec = section_at_cpp(sh, fp);
		}
	}
	if (near_spall) co.has_far |= 2;
}

// Shared multi-threaded C++17 prepass core populating persistent g_pre_cands.
static int eval_pdc_prepass_core(Arguments &a, bool compute_detail) {
	const double dt = a.scalar(), now = a.scalar();
	auto c_round = a.ints(), c_ship = a.ints(), c_flags = a.ints();
	auto p_pos = a.vectors(), p_vel = a.vectors();
	auto p_t0 = a.doubles();
	const int nc = c_round.n;
	if (a.remaining || c_ship.n != nc || c_flags.n != nc ||
			!g_fleet_pose_valid || p_vel.n != p_pos.n || p_t0.n != p_pos.n) throw Invalid{};
	if (nc == 0) return 0;

	if (int(g_pre_cands.size()) < nc) g_pre_cands.resize(nc);
	const int pose_n = int(g_fleet_pose.size());
	const int sh_n = int(g_pdc_ships.size());
	const int cm_n = int(g_cls_meshes.size());
	const int cs_n = int(g_cls_solids.size());

	auto eval_range = [&](int s_i, int e_i) {
		for (int k = s_i; k < e_i; ++k) {
			auto &co = g_pre_cands[k];
			co.status = 0;
			co.ship_idx = -1;
			co.detail_done = 0;
			co.has_far = 0;
			co.exts.clear();
			co.phits.clear();
			const int ri = c_round[k];
			const int si = c_ship[k];
			const int fl = c_flags[k];
			if (unsigned(ri) >= unsigned(p_pos.n) || unsigned(si) >= unsigned(pose_n) || unsigned(si) >= unsigned(sh_n)) {
				co.status = -1;
				continue;
			}
			const auto &sh = g_pdc_ships[si];
			const ClassMeshBvh *mesh_ptr = sh.use_custom_bvh
				? &sh.custom_bvh
				: ((sh.surf_cls_id >= 0 && sh.surf_cls_id < cm_n) ? &g_cls_meshes[sh.surf_cls_id] : nullptr);
			if (mesh_ptr == nullptr || !mesh_ptr->valid || !sh.ray_ready) {
				co.status = -1;
				continue;
			}
			const auto &mesh = *mesh_ptr;
			const auto &pose = g_fleet_pose[si];
			const Vec v = p_vel[ri];
			const Vec p1 = p_pos[ri] + v * float(now - p_t0[ri]);
			const Vec p0 = p1 - v * float(dt);
			const Vec da = p0 - pose.prev_pos;
			const Vec db = p1 - pose.pos;
			const Vec la{pose.bx.dot(da), pose.by.dot(da), pose.bz.dot(da)};
			const Vec lb{pose.bx.dot(db), pose.by.dot(db), pose.bz.dot(db)};
			const Vec seg = lb - la;
			const float seg_len = std::sqrt(seg.x * seg.x + seg.y * seg.y + seg.z * seg.z);
			if (seg_len < 1e-6f) { co.status = 0; continue; }
			const bool has_lost = (fl & 1) != 0;
			if (has_lost &&
				la.x >= sh.hlo.x - 0.05f && la.x <= sh.hhi.x + 0.05f &&
				la.y >= sh.hlo.y - 0.05f && la.y <= sh.hhi.y + 0.05f &&
				la.z >= sh.hlo.z - 0.05f && la.z <= sh.hhi.z + 0.05f) {
				// Tight per-box + exact ClassSolids check: reject empty corners of hull_bounds without fallback!
				bool near_box = false;
				const size_t nb = sh.box_lo.size();
				for (size_t bi = 0; bi < nb; ++bi) {
					const Vec blo = sh.box_lo[bi], bhi = sh.box_hi[bi];
					if (la.x >= blo.x - 0.025f && la.x <= bhi.x + 0.025f &&
						la.y >= blo.y - 0.025f && la.y <= bhi.y + 0.025f &&
						la.z >= blo.z - 0.025f && la.z <= bhi.z + 0.025f) {
						near_box = true;
						break;
					}
				}
				if (near_box) {
					const bool maybe_in = (sh.surf_cls_id < 0 || sh.surf_cls_id >= cs_n || !g_cls_solids[sh.surf_cls_id].valid)
						? true
						: point_inside_hull_cpp(g_cls_solids[sh.surf_cls_id], sh.attached_mask, la, -0.02f);
					if (maybe_in) {
						co.status = -1;
						continue;
					}
				}
			}
			Vec p{0,0,0}, face_n{0,0,0};
			const int bvh_rc = bvh_intersect_segment(mesh, la, lb, p, face_n);
			if (bvh_rc <= 0) {
				co.status = bvh_rc;
				continue;
			}
			const int box_i = find_hit_box_index(sh, p, la, lb);
			if (box_i < 0 || size_t(box_i) >= sh.box_orig_i.size()) {
				co.status = -1;
				continue;
			}
			const Vec dir{seg.x / seg_len, seg.y / seg_len, seg.z / seg_len};
			const int orig_bi = sh.box_orig_i[box_i];
			View<uint8_t> mask_v{sh.chunk_mask.empty() ? nullptr : sh.chunk_mask.data(), int(sh.chunk_mask.size())};
			const int ci = query_chunk_cpp(sh, orig_bi, mask_v, p, face_n);
			const int face = plate_index_cpp(box_i, face_n);
			const int entry_sec = section_at_cpp(sh, p);

			co.status = 1;
			co.ship_idx = si;
			co.p = p; co.lb = lb; co.dir = dir; co.face_n = face_n;
			co.box_i = box_i; co.orig_bi = orig_bi; co.ci = ci; co.face = face; co.entry_sec = entry_sec;

			const double surf_r_max = std::max(std::max(2.0, double(sh.ship_length) * 0.02), 1.5 + double(sh.ship_length) * 0.005);
			if (sh.has_ext_bounds) {
				const double px = p.x, py = p.y, pz = p.z;
				const double r2 = surf_r_max * surf_r_max;
				const int ne = int(sh.ext_lo.size());
				for (int ei = 0; ei < ne; ++ei) {
					const Vec lo = sh.ext_lo[ei], hi = sh.ext_hi[ei];
					const double dx = px < lo.x ? double(lo.x) - px : (px > hi.x ? px - double(hi.x) : 0.0);
					const double dy = py < lo.y ? double(lo.y) - py : (py > hi.y ? py - double(hi.y) : 0.0);
					const double dz = pz < lo.z ? double(lo.z) - pz : (pz > hi.z ? pz - double(hi.z) : 0.0);
					if (dx * dx + dy * dy + dz * dz <= r2) co.exts.push_back(ei);
				}
			}
			if (compute_detail) {
				ensure_pre_cand_detail(co);
			}
		}
	};

#ifndef __EMSCRIPTEN__
	if (nc >= 48) {
		const int chunk = (nc + SimWorkerPool::NT - 1) / SimWorkerPool::NT;
		g_pool.run4([&](int t) {
			const int s_i = std::min(nc, t * chunk);
			const int e_i = std::min(nc, (t + 1) * chunk);
			if (s_i < e_i) eval_range(s_i, e_i);
		});
	} else
#endif
	{
		eval_range(0, nc);
	}
	return nc;
}

void batch_pdc_prepass(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int nc = eval_pdc_prepass_core(a, true);
		if (nc == 0) return;

		int64_t total_f = nc;
		for (int k = 0; k < nc; ++k) {
			if (g_pre_cands[k].status == 1 && (g_pre_cands[k].has_far & 4) == 0) {
				total_f += 28 + int64_t(g_pre_cands[k].exts.size()) + int64_t(g_pre_cands[k].phits.size()) * 4;
			}
		}
		float *out = alloc_f32(result, total_f);
		int64_t cur = nc;
		for (int k = 0; k < nc; ++k) {
			const auto &co = g_pre_cands[k];
			if (co.status <= 0 || (co.has_far & 4) != 0) {
				out[k] = float((co.has_far & 4) != 0 ? -1 : co.status);
				continue;
			}
			out[k] = float(cur);
			float *po = out + cur;
			po[0] = co.p.x; po[1] = co.p.y; po[2] = co.p.z;
			po[3] = co.dir.x; po[4] = co.dir.y; po[5] = co.dir.z;
			po[6] = co.face_n.x; po[7] = co.face_n.y; po[8] = co.face_n.z;
			po[9] = float(co.box_i); po[10] = float(co.orig_bi); po[11] = float(co.ci);
			po[12] = float(co.face); po[13] = float(co.entry_sec);
			po[14] = float(co.has_far);
			po[15] = co.far_p.x; po[16] = co.far_p.y; po[17] = co.far_p.z;
			po[18] = co.far_n.x; po[19] = co.far_n.y; po[20] = co.far_n.z;
			po[21] = float(co.far_box_i); po[22] = float(co.far_orig_bi); po[23] = float(co.far_ci);
			po[24] = float(co.far_face); po[25] = float(co.far_sec);
			const int ne = int(co.exts.size());
			const int np = int(co.phits.size());
			po[26] = float(ne);
			po[27] = float(np);
			float *px = po + 28;
			for (int i = 0; i < ne; ++i) *px++ = float(co.exts[i]);
			for (int i = 0; i < np; ++i) {
				px[0] = float(co.phits[i].t);
				px[1] = float(co.phits[i].type);
				px[2] = float(co.phits[i].idx);
				px[3] = co.phits[i].span;
				px += 4;
			}
			cur += 28 + ne + np * 4;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void batch_pdc_prepass_v2(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int nc = eval_pdc_prepass_core(a, false);
		if (nc == 0) return;
		int32_t *out = resize_result(result, nc);
		for (int k = 0; k < nc; ++k) out[k] = g_pre_cands[k].status;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact float64 double-precision entry evaluation on resident g_pre_cands[pc_i].
// Zero float32 narrowing; exact float32 storage boundary matching GDScript PackedFloat32Array.
void pdc_eval_pre_entry(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F64, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int pc_i = a.count();
		const int si = a.count();
		auto armor_wear = a.floats();
		auto chunk_wear = a.floats();
		const double p_pen = a.scalar(), p_dmg = a.scalar();
		const int open_breach = a.count();
		if (a.remaining || unsigned(pc_i) >= g_pre_cands.size() || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		auto &co = g_pre_cands[pc_i];
		const auto &sh = g_pdc_ships[si];
		if (co.status != 1 || co.ship_idx != si || co.box_i < 0 || size_t(co.box_i) >= sh.wear_per_dmg.size()) throw Invalid{};

		const double cos_i_d = std::abs(double(co.dir.dot(co.face_n)));
		int status = 2;
		double eff_armor = 0.0;
		double new_w_d = -1.0;
		double max_w_cand = 0.0;
		int ci_up = 0;
		double cw_now_d = -1.0;
		int need_kchunk = 0;

		if (open_breach == 0) {
			if (unsigned(co.face) >= unsigned(armor_wear.n)) throw Invalid{};
			const double arm = sh.ship_armor_d;
			const double cur_w = double(armor_wear[co.face]);
			const double base_pl = std::max(0.0, arm - cur_w);
			if (co.ci >= 0 && co.ci < chunk_wear.n) {
				const int byte_i = co.ci >> 3;
				if (unsigned(byte_i) < sh.chunk_mask.size() && (sh.chunk_mask[byte_i] & uint8_t(1u << (co.ci & 7))) != 0) {
					ci_up = 1;
				}
			}
			const double pl = ci_up ? std::min(base_pl, std::max(0.0, arm - double(chunk_wear[co.ci]))) : base_pl;
			eff_armor = pl / std::max(cos_i_d, 0.25);
			if (cos_i_d < 0.17 && p_pen < pl * 6.0) status = 0;
			else if (p_pen <= eff_armor) status = 1;
			else status = 2;
			const double delta_w = p_dmg * double(sh.wear_per_dmg[co.box_i]);
			new_w_d = std::min(arm, cur_w + delta_w);
			max_w_cand = new_w_d;
			if (ci_up) {
				const float cw_f = float(std::min(arm, double(chunk_wear[co.ci]) + delta_w * 1.4));
				cw_now_d = double(cw_f);
				if (cw_now_d > max_w_cand) max_w_cand = cw_now_d;
				if (status >= 1 && sh.surf_cls_id >= 0 && size_t(sh.surf_cls_id) < g_cls_chunks.size()) {
					const auto &ct = g_cls_chunks[sh.surf_cls_id];
					const int ck = (unsigned(co.ci) < ct.ch_kind.size()) ? ct.ch_kind[co.ci] : 2;
					if (ck != 2 || p_dmg >= 130.0 || (cw_now_d / std::max(arm, 1.0)) > 0.65) {
						need_kchunk = 1;
					}
				}
			}
		}

		// Filter external modules against exact r2b (bounce) or r2p (penetration)
		int32_t hit_exts[64];
		int n_hext = 0;
		if (open_breach == 0 && status >= 1 && !co.exts.empty()) {
			const double sr = (status == 1) ? std::max(2.0, double(sh.ship_length) * 0.02) : (1.5 + double(sh.ship_length) * 0.005);
			const double r2 = sr * sr;
			const double px = co.p.x, py = co.p.y, pz = co.p.z;
			const int ne = int(co.exts.size());
			const int ext_sz = int(sh.ext_lo.size());
			for (int k = 0; k < ne && n_hext < 64; ++k) {
				const int ei = co.exts[k];
				if (unsigned(ei) >= unsigned(ext_sz)) continue;
				const Vec lo = sh.ext_lo[ei], hi = sh.ext_hi[ei];
				const double dx = px < lo.x ? double(lo.x) - px : (px > hi.x ? px - double(hi.x) : 0.0);
				const double dy = py < lo.y ? double(lo.y) - py : (py > hi.y ? py - double(hi.y) : 0.0);
				const double dz = pz < lo.z ? double(lo.z) - pz : (pz > hi.z ? pz - double(hi.z) : 0.0);
				if (dx * dx + dy * dy + dz * dz <= r2) hit_exts[n_hext++] = ei;
			}
		}

		if (status == 2) ensure_pre_cand_detail(co);
		const int np = (status == 2) ? int(co.phits.size()) : 0;
		const int64_t total_d = 25 + int64_t(n_hext) + int64_t(np) * 4;
		double *out = alloc_f64(result, total_d);
		out[0] = double(status);
		out[1] = double(co.face);
		out[2] = new_w_d;
		out[3] = double(ci_up ? co.ci : -1);
		out[4] = cw_now_d;
		out[5] = max_w_cand;
		out[6] = double(need_kchunk);
		out[7] = eff_armor;
		out[8] = cos_i_d;
		out[9] = double(co.entry_sec);
		out[10] = double(co.has_far);
		out[11] = double(co.box_i);
		out[12] = double(co.orig_bi);
		out[13] = double(co.ci);
		out[14] = double(co.p.x); out[15] = double(co.p.y); out[16] = double(co.p.z);
		out[17] = double(co.dir.x); out[18] = double(co.dir.y); out[19] = double(co.dir.z);
		out[20] = double(co.face_n.x); out[21] = double(co.face_n.y); out[22] = double(co.face_n.z);
		out[23] = double(n_hext);
		out[24] = double(np);
		double *px = out + 25;
		for (int i = 0; i < n_hext; ++i) *px++ = double(hit_exts[i]);
		for (int i = 0; i < np; ++i) {
			px[0] = double(float(co.phits[i].t));
			px[1] = double(co.phits[i].type);
			px[2] = double(co.phits[i].idx);
			px[3] = double(co.phits[i].span);
			px += 4;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Batched exact float64 entry evaluation (+ inline far-wall constants) for all
// status==1 prepass candidates in one FFI call. Preserves bit-exact sequential
// wear accumulation across multiple clean bounces on the same ship while
// deferring any subsequent hit after a penetration, kinetic_chunk, ext-hit, or
// lost-chunk ship so GDScript state changes remain 100% authoritative.
void pdc_eval_pre_entries_batch(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F64, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto pc_indices = a.ints();
		auto hit_u = a.ints();
		auto hit_pen = a.floats();
		auto hit_dmg = a.floats();

		const int nh = pc_indices.n;
		if (hit_u.n != nh || hit_pen.n != nh || hit_dmg.n != nh) throw Invalid{};

		static thread_local std::vector<const float *> aw_ptrs, cw_ptrs;
		static thread_local std::vector<int32_t> aw_offs, aw_lens, cw_offs, cw_lens;
		aw_ptrs.clear(); cw_ptrs.clear();
		aw_offs.clear(); aw_lens.clear(); cw_offs.clear(); cw_lens.clear();

		int nu = 0;
		int aw_tot = 0, cw_tot = 0;
		View<int32_t> sh_flags{nullptr, 0};
		if (n == 7) {
			sh_flags = a.ints();
			void *aw_arr = a.next(ARR_T);
			void *cw_arr = a.next(ARR_T);
			if (a.remaining || !gd.size[ARR_T] || !gd.arr_const || !gd.size[F32] || !gd.floats) throw Invalid{};
			int64_t an = 0, cn = 0;
			gd.size[ARR_T](aw_arr, nullptr, &an, 0);
			gd.size[ARR_T](cw_arr, nullptr, &cn, 0);
			nu = sh_flags.n;
			if (an != nu || cn != nu) throw Invalid{};
			if (nh == 0) return;
			aw_ptrs.resize(size_t(nu)); cw_ptrs.resize(size_t(nu));
			aw_offs.resize(size_t(nu)); aw_lens.resize(size_t(nu));
			cw_offs.resize(size_t(nu)); cw_lens.resize(size_t(nu));
			for (int u = 0; u < nu; ++u) {
				GDExtensionConstVariantPtr av = gd.arr_const(aw_arr, u);
				GDExtensionConstVariantPtr cv = gd.arr_const(cw_arr, u);
				if (!av || !cv || gd.type(av) != F32 || gd.type(cv) != F32) throw Invalid{};
				void *ap = gd.data[F32](const_cast<void *>(av));
				void *cp = gd.data[F32](const_cast<void *>(cv));
				int64_t al = 0, cl = 0;
				gd.size[F32](ap, nullptr, &al, 0);
				gd.size[F32](cp, nullptr, &cl, 0);
				if (al < 0 || al > INT32_MAX || cl < 0 || cl > INT32_MAX) throw Invalid{};
				const float *afp = al ? gd.floats(ap, 0) : nullptr;
				const float *cfp = cl ? gd.floats(cp, 0) : nullptr;
				if ((al && !afp) || (cl && !cfp)) throw Invalid{};
				aw_ptrs[u] = afp; aw_offs[u] = aw_tot; aw_lens[u] = int(al);
				cw_ptrs[u] = cfp; cw_offs[u] = cw_tot; cw_lens[u] = int(cl);
				aw_tot += int(al);
				cw_tot += int(cl);
			}
		} else {
			auto sh_aw_off = a.ints(), sh_aw_len = a.ints();
			auto sh_cw_off = a.ints(), sh_cw_len = a.ints();
			sh_flags = a.ints();
			auto flat_aw = a.floats(), flat_cw = a.floats();
			if (a.remaining) throw Invalid{};
			nu = sh_aw_off.n;
			if (sh_aw_len.n != nu || sh_cw_off.n != nu || sh_cw_len.n != nu || sh_flags.n != nu) throw Invalid{};
			if (nh == 0) return;
			aw_tot = flat_aw.n;
			cw_tot = flat_cw.n;
			const float *faw_base = flat_aw.n ? reinterpret_cast<const float *>(flat_aw.bytes) : nullptr;
			const float *fcw_base = flat_cw.n ? reinterpret_cast<const float *>(flat_cw.bytes) : nullptr;
			aw_ptrs.resize(size_t(nu)); cw_ptrs.resize(size_t(nu));
			aw_offs.resize(size_t(nu)); aw_lens.resize(size_t(nu));
			cw_offs.resize(size_t(nu)); cw_lens.resize(size_t(nu));
			for (int u = 0; u < nu; ++u) {
				const int ao = sh_aw_off[u], al = sh_aw_len[u];
				const int co_ = sh_cw_off[u], cl = sh_cw_len[u];
				if (ao < 0 || al < 0 || ao + al > flat_aw.n || co_ < 0 || cl < 0 || co_ + cl > flat_cw.n) throw Invalid{};
				aw_ptrs[u] = al ? (faw_base + ao) : nullptr;
				cw_ptrs[u] = cl ? (fcw_base + co_) : nullptr;
				aw_offs[u] = ao; aw_lens[u] = al;
				cw_offs[u] = co_; cw_lens[u] = cl;
			}
		}

		static thread_local std::vector<float> work_aw, work_cw;
		static thread_local std::vector<uint32_t> work_aw_ep, work_cw_ep;
		static thread_local std::vector<uint32_t> dirty_aw_ep, dirty_cw_ep;
		static thread_local uint32_t wear_ep = 0;
		static thread_local std::vector<uint8_t> sh_dirty;
		static thread_local std::vector<uint8_t> hit_lost;
		static thread_local std::vector<int32_t> u_hit_cnt;
		static thread_local std::vector<int32_t> detail_pcs;
		static thread_local std::vector<double> rec_buf;
		if (++wear_ep == 0) {
			work_aw_ep.assign(work_aw_ep.size(), 0);
			work_cw_ep.assign(work_cw_ep.size(), 0);
			dirty_aw_ep.assign(dirty_aw_ep.size(), 0);
			dirty_cw_ep.assign(dirty_cw_ep.size(), 0);
			wear_ep = 1;
		}
		if (int(work_aw.size()) < aw_tot) {
			work_aw.resize(size_t(aw_tot));
			work_aw_ep.resize(size_t(aw_tot), 0);
			dirty_aw_ep.resize(size_t(aw_tot), 0);
		}
		if (int(work_cw.size()) < cw_tot) {
			work_cw.resize(size_t(cw_tot));
			work_cw_ep.resize(size_t(cw_tot), 0);
			dirty_cw_ep.resize(size_t(cw_tot), 0);
		}
		sh_dirty.assign(size_t(nu), 0);
		u_hit_cnt.assign(size_t(nu), 0);
		hit_lost.assign(size_t(nh), 0);
		for (int u = 0; u < nu; ++u) {
			if ((sh_flags[u] & 4) != 0) sh_dirty[u] = 1; // F_TORP on this ship: defer to per-hit
		}
		for (int k = 0; k < nh; ++k) {
			const int u = hit_u[k];
			if (unsigned(u) < unsigned(nu)) ++u_hit_cnt[u];
		}

		// Pass 0: pre-compute interior ray paths & far-wall BVH on worker threads for
		// candidates that will penetrate or enter through an open breach (disjoint pc_i),
		// caching exact lost-chunk evaluation so Simplex noise is never evaluated twice.
		detail_pcs.clear();
		for (int k = 0; k < nh; ++k) {
			const int pc_i = pc_indices[k];
			const int u = hit_u[k];
			if (unsigned(u) >= unsigned(nu) || sh_dirty[u]) continue;
			if (unsigned(pc_i) >= g_pre_cands.size()) continue;
			const auto &co = g_pre_cands[pc_i];
			if (co.status != 1 || unsigned(co.ship_idx) >= g_pdc_ships.size()) continue;
			const auto &sh = g_pdc_ships[co.ship_idx];
			if (co.box_i < 0 || size_t(co.box_i) >= sh.wear_per_dmg.size()) continue;
			const int aw_len = aw_lens[u];
			const int cw_len = cw_lens[u];
			if (co.face < 0 || co.face >= aw_len) continue;
			const bool has_lost = (sh_flags[u] & 1) != 0;
			if (has_lost && sh.lost_cuts_synced) {
				if (is_point_in_lost_chunk_cpp(sh, co.p, co.orig_bi)) {
					hit_lost[k] = 2;
					if (!co.detail_done) detail_pcs.push_back(pc_i);
					continue;
				}
				hit_lost[k] = 1;
			}
			if (co.detail_done) continue;
			const double arm = sh.ship_armor_d;
			const double cur_w = double(aw_ptrs[u][co.face]);
			double pl = std::max(0.0, arm - cur_w);
			if (co.ci >= 0 && co.ci < cw_len) {
				const int byte_i = co.ci >> 3;
				if (unsigned(byte_i) < sh.chunk_mask.size() && (sh.chunk_mask[byte_i] & uint8_t(1u << (co.ci & 7))) != 0) {
					pl = std::min(pl, std::max(0.0, arm - double(cw_ptrs[u][co.ci])));
				}
			}
			// Exact single-hit check; for multi-hit bursts on the same ship, bound prior wear by (cnt - 1).
			const double prior_hits = double(std::max(0, u_hit_cnt[u] - 1));
			const double cos_i_d = std::abs(double(co.dir.dot(co.face_n)));
			const double eff_lb = std::max(0.0, pl - double(hit_dmg[k]) * double(sh.wear_per_dmg[co.box_i]) * 1.4 * prior_hits) / std::max(cos_i_d, 0.25);
			if (double(hit_pen[k]) > eff_lb && !(cos_i_d < 0.17 && double(hit_pen[k]) < pl * 6.0)) {
				detail_pcs.push_back(pc_i);
			}
		}
#ifndef __EMSCRIPTEN__
		const int ndet = int(detail_pcs.size());
		if (ndet >= 32) {
			const int32_t *det_ptr = detail_pcs.data();
			const int chunk = (ndet + SimWorkerPool::NT - 1) / SimWorkerPool::NT;
			g_pool.run4([&, det_ptr](int t) {
				const int s_i = std::min(ndet, t * chunk);
				const int e_i = std::min(ndet, (t + 1) * chunk);
				for (int j = s_i; j < e_i; ++j) {
					ensure_pre_cand_detail(g_pre_cands[det_ptr[j]]);
				}
			});
		}
#endif

		rec_buf.clear();
		rec_buf.resize(size_t(nh), -1.0);
		const int cm_n = int(g_cls_meshes.size());

		int32_t hit_exts[64];
		for (int k = 0; k < nh; ++k) {
			const int pc_i = pc_indices[k];
			const int u = hit_u[k];
			if (unsigned(u) >= unsigned(nu) || sh_dirty[u]) continue;
			if (unsigned(pc_i) >= g_pre_cands.size()) continue;
			auto &co = g_pre_cands[pc_i];
			const int si = co.ship_idx;
			if (co.status != 1 || unsigned(si) >= g_pdc_ships.size()) continue;
			const auto &sh = g_pdc_ships[si];
			if (co.box_i < 0 || size_t(co.box_i) >= sh.wear_per_dmg.size()) continue;

			const int aw_off = aw_offs[u], aw_len = aw_lens[u];
			const int cw_off = cw_offs[u], cw_len = cw_lens[u];
			if (co.face < 0 || co.face >= aw_len) continue;

			const bool has_lost = (sh_flags[u] & 1) != 0;
			if (has_lost) {
				if (!sh.lost_cuts_synced) {
					sh_dirty[u] = 1;
					continue;
				}
				const bool in_lost = (hit_lost[k] != 0) ? (hit_lost[k] == 2) : is_point_in_lost_chunk_cpp(sh, co.p, co.orig_bi);
				if (in_lost) {
					ensure_pre_cand_detail(co);
					if ((co.has_far & 4) != 0) {
						sh_dirty[u] = 1;
						continue;
					}
					const float dx_r = co.lb.x - co.p.x, dy_r = co.lb.y - co.p.y, dz_r = co.lb.z - co.p.z;
					const float rem_len = std::max(0.0f, std::sqrt(dx_r * dx_r + dy_r * dy_r + dz_r * dz_r));
					const int np_o = int(co.phits.size());
					if (np_o > 0 && float(co.phits[0].t) <= rem_len) {
						// Open-breach interior hit: zero entry wear mutation, exact path + far wall.
						const Vec new_p = co.p + co.dir * float(co.phits[0].t);
						const int new_sec = section_at_cpp(sh, new_p);
						const bool pack_far = ((co.has_far & 1) != 0) && ((co.has_far & 4) == 0)
							&& co.far_box_i >= 0 && size_t(co.far_box_i) < sh.wear_per_dmg.size();
						const bool far_open_c = pack_far && has_lost && sh.lost_cuts_synced
							&& is_point_in_lost_chunk_cpp(sh, co.far_p, co.far_orig_bi);
						if ((co.has_far & 4) != 0) {
							sh_dirty[u] = 1;
						} else if ((co.has_far & 1) != 0 && !far_open_c) {
							if (co.far_face >= 0 && co.far_face < aw_len) dirty_aw_ep[aw_off + co.far_face] = wear_ep;
							if (co.far_ci >= 0 && co.far_ci < cw_len) dirty_cw_ep[cw_off + co.far_ci] = wear_ep;
						}
						const double arm_o = sh.ship_armor_d;
						const double cos_i_o = std::abs(double(co.dir.dot(co.face_n)));
						const size_t base = rec_buf.size();
						rec_buf[k] = double(base);
						rec_buf.resize(base + 25 + size_t(np_o) * 4 + (pack_far ? 14 : 0));
						double *out = rec_buf.data() + base;
						out[0] = 2.0; // status = 2 (penetrated via open breach)
						out[1] = double(co.face);
						out[2] = 0.0;
						out[3] = -1.0;
						out[4] = -1.0;
						out[5] = 0.0;
						out[6] = 0.0; // need_kchunk = 0
						out[7] = 0.0; // eff_armor = 0
						out[8] = cos_i_o;
						out[9] = double(new_sec);
						out[10] = double(co.has_far | (pack_far ? 8 : 0) | 16 | (far_open_c ? 32 : 0)); // bit 16=open_breach, 32=far_open
						out[11] = double(co.box_i);
						out[12] = double(co.orig_bi);
						out[13] = double(co.ci);
						out[14] = double(co.p.x); out[15] = double(co.p.y); out[16] = double(co.p.z);
						out[17] = double(co.dir.x); out[18] = double(co.dir.y); out[19] = double(co.dir.z);
						out[20] = double(co.face_n.x); out[21] = double(co.face_n.y); out[22] = double(co.face_n.z);
						out[23] = 0.0; // n_hext = 0 (open_breach calls DamageModel._surface)
						out[24] = double(np_o);
						double *px = out + 25;
						for (int i = 0; i < np_o; ++i) {
							px[0] = double(float(co.phits[i].t));
							px[1] = double(co.phits[i].type);
							px[2] = double(co.phits[i].idx);
							px[3] = double(co.phits[i].span);
							px += 4;
						}
						if (pack_far) {
							int f_ci_up = 0;
							if (co.far_ci >= 0 && co.far_ci < cw_len) {
								const int byte_i = co.far_ci >> 3;
								if (unsigned(byte_i) < sh.chunk_mask.size() && (sh.chunk_mask[byte_i] & uint8_t(1u << (co.far_ci & 7))) != 0) {
									f_ci_up = 1;
								}
							}
							px[0] = double(co.far_face);
							px[1] = double(f_ci_up ? co.far_ci : -1);
							px[2] = double(co.far_ci);
							px[3] = double(co.far_sec);
							px[4] = double(co.far_orig_bi);
							px[5] = std::max(0.25, std::abs(double(co.dir.dot(co.far_n))));
							px[6] = double(sh.wear_per_dmg[co.far_box_i]);
							px[7] = arm_o;
							px[8] = double(co.far_p.x); px[9] = double(co.far_p.y); px[10] = double(co.far_p.z);
							px[11] = double(co.far_n.x); px[12] = double(co.far_n.y); px[13] = double(co.far_n.z);
						}
						continue;
					} else {
						if (rem_len > 0.02f) {
							const ClassMeshBvh *mesh_ptr = sh.use_custom_bvh
								? &sh.custom_bvh
								: ((sh.surf_cls_id >= 0 && sh.surf_cls_id < cm_n) ? &g_cls_meshes[sh.surf_cls_id] : nullptr);
							if (mesh_ptr == nullptr || !mesh_ptr->valid) {
								sh_dirty[u] = 1;
								continue;
							}
							Vec rhp{0, 0, 0}, rhn{0, 0, 0};
							const int rrc = bvh_intersect_segment(*mesh_ptr, co.lb, co.p + co.dir * 0.01f, rhp, rhn);
							if (rrc != 0) {
								// Hit opposite wall or uncertain boundary: defer to _hit_body!
								sh_dirty[u] = 1;
								continue;
							}
						}
						// Clean pass-through miss through open hole (zero wear change, zero FFI).
						rec_buf[k] = -2.0;
						continue;
					}
				}
			}

			const double p_pen = double(hit_pen[k]);
			const double p_dmg = double(hit_dmg[k]);
			const double cos_i_d = std::abs(double(co.dir.dot(co.face_n)));
			const double arm = sh.ship_armor_d;
			const int aw_idx = aw_off + co.face;
			// Exact per-face / per-chunk collision check against any earlier far-wall wear on ship u.
			if (dirty_aw_ep[aw_idx] == wear_ep || (co.ci >= 0 && co.ci < cw_len && dirty_cw_ep[cw_off + co.ci] == wear_ep)) {
				sh_dirty[u] = 1;
				continue;
			}
			const double cur_w = double((work_aw_ep[aw_idx] == wear_ep) ? work_aw[aw_idx] : aw_ptrs[u][co.face]);
			const double base_pl = std::max(0.0, arm - cur_w);
			int ci_up = 0;
			int cw_idx = -1;
			double cur_cw = 0.0;
			if (co.ci >= 0 && co.ci < cw_len) {
				const int byte_i = co.ci >> 3;
				if (unsigned(byte_i) < sh.chunk_mask.size() && (sh.chunk_mask[byte_i] & uint8_t(1u << (co.ci & 7))) != 0) {
					ci_up = 1;
					cw_idx = cw_off + co.ci;
					cur_cw = double((work_cw_ep[cw_idx] == wear_ep) ? work_cw[cw_idx] : cw_ptrs[u][co.ci]);
				}
			}
			const double pl = ci_up ? std::min(base_pl, std::max(0.0, arm - cur_cw)) : base_pl;
			const double eff_armor = pl / std::max(cos_i_d, 0.25);
			int status = 2;
			if (cos_i_d < 0.17 && p_pen < pl * 6.0) status = 0;
			else if (p_pen <= eff_armor) status = 1;
			const double delta_w = p_dmg * double(sh.wear_per_dmg[co.box_i]);
			const double new_w_d = std::min(arm, cur_w + delta_w);
			double max_w_cand = new_w_d;
			double cw_now_d = -1.0;
			int need_kchunk = 0;
			if (ci_up) {
				const float cw_f = float(std::min(arm, cur_cw + delta_w * 1.4));
				cw_now_d = double(cw_f);
				if (cw_now_d > max_w_cand) max_w_cand = cw_now_d;
				if (status >= 1 && sh.surf_cls_id >= 0 && size_t(sh.surf_cls_id) < g_cls_chunks.size()) {
					const auto &ct = g_cls_chunks[sh.surf_cls_id];
					const int ck = (unsigned(co.ci) < ct.ch_kind.size()) ? ct.ch_kind[co.ci] : 2;
					if (ck != 2 || p_dmg >= 130.0 || (cw_now_d / std::max(arm, 1.0)) > 0.65) {
						need_kchunk = 1;
					}
				}
			}

			int n_hext = 0;
			if (status >= 1 && !co.exts.empty()) {
				const double sr = (status == 1) ? std::max(2.0, double(sh.ship_length) * 0.02) : (1.5 + double(sh.ship_length) * 0.005);
				const double r2 = sr * sr;
				const double px = co.p.x, py = co.p.y, pz = co.p.z;
				const int ne = int(co.exts.size());
				const int ext_sz = int(sh.ext_lo.size());
				for (int j = 0; j < ne && n_hext < 64; ++j) {
					const int ei = co.exts[j];
					if (unsigned(ei) >= unsigned(ext_sz)) continue;
					const Vec lo = sh.ext_lo[ei], hi = sh.ext_hi[ei];
					const double dx = px < lo.x ? double(lo.x) - px : (px > hi.x ? px - double(hi.x) : 0.0);
					const double dy = py < lo.y ? double(lo.y) - py : (py > hi.y ? py - double(hi.y) : 0.0);
					const double dz = pz < lo.z ? double(lo.z) - pz : (pz > hi.z ? pz - double(hi.z) : 0.0);
					if (dx * dx + dy * dy + dz * dz <= r2) hit_exts[n_hext++] = ei;
				}
			}

			// Commit exact float32-rounded wear to epoch-stamped scratch for subsequent clean hits on ship u.
			work_aw[aw_idx] = float(new_w_d);
			work_aw_ep[aw_idx] = wear_ep;
			if (ci_up) {
				work_cw[cw_idx] = float(cw_now_d);
				work_cw_ep[cw_idx] = wear_ep;
			}
			if (status == 2) ensure_pre_cand_detail(co);
			const int np = (status == 2) ? int(co.phits.size()) : 0;
			const bool pack_far = (status == 2) && ((co.has_far & 1) != 0) && ((co.has_far & 4) == 0)
				&& co.far_box_i >= 0 && size_t(co.far_box_i) < sh.wear_per_dmg.size();
			const bool far_open_c = pack_far && has_lost && sh.lost_cuts_synced
				&& is_point_in_lost_chunk_cpp(sh, co.far_p, co.far_orig_bi);
			// Track exact per-face / per-chunk far-wall wear collisions so multi-hit bursts on
			// the entry face keep batching while any subsequent hit touching the far face falls back.
			// Note: bit 4 (uncertain far intersection) can be set WITHOUT bit 1; always defer ship u then.
			if (status == 2) {
				if ((co.has_far & 4) != 0) {
					sh_dirty[u] = 1;
				} else if ((co.has_far & 1) != 0) {
					if (!pack_far) {
						sh_dirty[u] = 1;
					} else if (!far_open_c) {
						if (co.far_face >= 0 && co.far_face < aw_len) dirty_aw_ep[aw_off + co.far_face] = wear_ep;
						if (co.far_ci >= 0 && co.far_ci < cw_len) dirty_cw_ep[cw_off + co.far_ci] = wear_ep;
					}
				}
			}
			const size_t base = rec_buf.size();
			rec_buf[k] = double(base);
			rec_buf.resize(base + 25 + size_t(n_hext) + size_t(np) * 4 + (pack_far ? 14 : 0));
			double *out = rec_buf.data() + base;
			out[0] = double(status);
			out[1] = double(co.face);
			out[2] = new_w_d;
			out[3] = double(ci_up ? co.ci : -1);
			out[4] = cw_now_d;
			out[5] = max_w_cand;
			out[6] = double(need_kchunk);
			out[7] = eff_armor;
			out[8] = cos_i_d;
			out[9] = double(co.entry_sec);
			out[10] = double(co.has_far | (pack_far ? 8 : 0) | (far_open_c ? 32 : 0));
			out[11] = double(co.box_i);
			out[12] = double(co.orig_bi);
			out[13] = double(co.ci);
			out[14] = double(co.p.x); out[15] = double(co.p.y); out[16] = double(co.p.z);
			out[17] = double(co.dir.x); out[18] = double(co.dir.y); out[19] = double(co.dir.z);
			out[20] = double(co.face_n.x); out[21] = double(co.face_n.y); out[22] = double(co.face_n.z);
			out[23] = double(n_hext);
			out[24] = double(np);
			double *px = out + 25;
			for (int i = 0; i < n_hext; ++i) *px++ = double(hit_exts[i]);
			for (int i = 0; i < np; ++i) {
				px[0] = double(float(co.phits[i].t));
				px[1] = double(co.phits[i].type);
				px[2] = double(co.phits[i].idx);
				px[3] = double(co.phits[i].span);
				px += 4;
			}
			if (pack_far) {
				int f_ci_up = 0;
				if (co.far_ci >= 0 && co.far_ci < cw_len) {
					const int byte_i = co.far_ci >> 3;
					if (unsigned(byte_i) < sh.chunk_mask.size() && (sh.chunk_mask[byte_i] & uint8_t(1u << (co.far_ci & 7))) != 0) {
						f_ci_up = 1;
					}
				}
				px[0] = double(co.far_face);
				px[1] = double(f_ci_up ? co.far_ci : -1);
				px[2] = double(co.far_ci);
				px[3] = double(co.far_sec);
				px[4] = double(co.far_orig_bi);
				px[5] = std::max(0.25, std::abs(double(co.dir.dot(co.far_n))));
				px[6] = double(sh.wear_per_dmg[co.far_box_i]);
				px[7] = arm;
				px[8] = double(co.far_p.x); px[9] = double(co.far_p.y); px[10] = double(co.far_p.z);
				px[11] = double(co.far_n.x); px[12] = double(co.far_n.y); px[13] = double(co.far_n.z);
			}
		}

		double *dst = alloc_f64(result, int64_t(rec_buf.size()));
		std::memcpy(dst, rec_buf.data(), rec_buf.size() * sizeof(double));
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Combined exact double-precision far-wall commit + spall raycast on resident g_pre_cands[pc_i].
void pdc_eval_pre_far_spall(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F64, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int pc_i = a.count();
		const int si = a.count();
		auto armor_wear = a.floats();
		auto chunk_wear = a.floats();
		const double remaining = a.scalar(), entered_rem = a.scalar();
		const double p_pen = a.scalar(), p_dmg = a.scalar();
		const int do_far = a.count();
		const int far_open = a.count();
		const int do_spall = a.count();
		const Vec sp_orig = a.vector(), sd = a.vector();
		if (a.remaining || unsigned(pc_i) >= g_pre_cands.size() || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		auto &co = g_pre_cands[pc_i];
		const auto &sh = g_pdc_ships[si];
		if (co.status != 1 || co.ship_idx != si) throw Invalid{};
		if (do_far != 0) ensure_pre_cand_detail(co);

		int through = 0;
		double fnw_d = -1.0, fcw_d = -1.0, fmax_w = 0.0, spent_frac = 0.0;
		int f_ci_up = 0;
		if (do_far != 0 && (co.has_far & 1) != 0 && co.far_box_i >= 0 && size_t(co.far_box_i) < sh.wear_per_dmg.size()) {
			const double incidence = std::max(0.25, std::abs(double(co.dir.dot(co.far_n))));
			double far_plate = 0.0;
			if (far_open == 0) {
				const double arm = sh.ship_armor_d;
				const double f_cur_w = (co.far_face >= 0 && co.far_face < armor_wear.n) ? double(armor_wear[co.far_face]) : 0.0;
				const double f_base = std::max(0.0, arm - f_cur_w);
				if (co.far_ci >= 0 && co.far_ci < chunk_wear.n) {
					const int byte_i = co.far_ci >> 3;
					if (unsigned(byte_i) < sh.chunk_mask.size() && (sh.chunk_mask[byte_i] & uint8_t(1u << (co.far_ci & 7))) != 0) {
						f_ci_up = 1;
					}
				}
				far_plate = f_ci_up ? std::min(f_base, std::max(0.0, arm - double(chunk_wear[co.far_ci]))) : f_base;
				const double f_delta = (p_dmg * remaining / p_pen) * double(sh.wear_per_dmg[co.far_box_i]);
				if (co.far_face >= 0) {
					fnw_d = std::min(arm, f_cur_w + f_delta);
					fmax_w = fnw_d;
				}
				if (f_ci_up) {
					const float fcw_f = float(std::min(arm, double(chunk_wear[co.far_ci]) + f_delta * 1.4));
					fcw_d = double(fcw_f);
					if (fcw_d > fmax_w) fmax_w = fcw_d;
				}
				spent_frac = std::clamp((entered_rem - remaining) / std::max(p_pen, 1.0), 0.0, 1.0);
			}
			through = (far_open != 0 || remaining * incidence > far_plate) ? 1 : 0;
		}

		int best_type = -1, best_idx = -1;
		if (do_spall != 0 && sh.ray_ready) {
			const Slab ssx(sp_orig.x, double(sd.x));
			const Slab ssy(sp_orig.y, double(sd.y));
			const Slab ssz(sp_orig.z, double(sd.z));
			double best_t = 4.0;
			const int nm = int(sh.ray_mod_lo.size());
			for (int i = 0; i < nm; ++i) {
				if (sh.ray_mod_skip[i]) continue;
				const Vec lo = sh.ray_mod_lo[i], hi = sh.ray_mod_hi[i];
				double tmin = 0.0, tmax = best_t;
				if (!ssx.cut(lo.x, hi.x, tmin, tmax)) continue;
				if (!ssy.cut(lo.y, hi.y, tmin, tmax)) continue;
				if (!ssz.cut(lo.z, hi.z, tmin, tmax)) continue;
				if (tmax > 0.0 && tmin < best_t) { best_t = tmin; best_type = 0; best_idx = i; }
			}
			const double scr2 = (double(sh.crew_radius) * 0.8) * (double(sh.crew_radius) * 0.8);
			const int nc = int(sh.ray_crew_pos.size());
			for (int i = 0; i < nc; ++i) {
				if (sh.ray_crew_dead[i]) continue;
				const Vec oc = sp_orig - sh.ray_crew_pos[i];
				const double b = double(oc.dot(sd));
				const double disc = b * b - (double(oc.squared()) - scr2);
				if (disc >= 0.0) {
					const double sq = std::sqrt(disc);
					double t = -b - sq;
					if (t < 0.0) t = -b + sq;
					if (t >= 0.0 && t < best_t) { best_t = t; best_type = 1; best_idx = i; }
				}
			}
		}

		double *out = alloc_f64(result, 18);
		out[0] = double(through);
		out[1] = double(co.far_face);
		out[2] = fnw_d;
		out[3] = double(f_ci_up ? co.far_ci : -1);
		out[4] = fcw_d;
		out[5] = fmax_w;
		out[6] = spent_frac;
		out[7] = double(co.far_sec);
		out[8] = double(co.far_ci);
		out[9] = double(co.far_p.x); out[10] = double(co.far_p.y); out[11] = double(co.far_p.z);
		out[12] = double(co.far_n.x); out[13] = double(co.far_n.y); out[14] = double(co.far_n.z);
		out[15] = double(best_type);
		out[16] = double(best_idx);
		out[17] = double(co.far_orig_bi);
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Zero-allocation 4 m spall-ray trace against resident g_pdc_ships[si] modules & crew.
// Returns packed int64: -1 on miss, else (best_type << 32) | uint32(best_idx).
void pdc_eval_spall_only(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	try {
		Arguments a{args, n};
		const int si = a.count();
		const Vec sp_orig = a.vector(), sd = a.vector();
		if (a.remaining || unsigned(si) >= g_pdc_ships.size()) throw Invalid{};
		const auto &sh = g_pdc_ships[si];
		int best_type = -1, best_idx = -1;
		if (sh.ray_ready) {
			const Slab ssx(sp_orig.x, double(sd.x));
			const Slab ssy(sp_orig.y, double(sd.y));
			const Slab ssz(sp_orig.z, double(sd.z));
			double best_t = 4.0;
			const int nm = int(sh.ray_mod_lo.size());
			for (int i = 0; i < nm; ++i) {
				if (sh.ray_mod_skip[i]) continue;
				const Vec lo = sh.ray_mod_lo[i], hi = sh.ray_mod_hi[i];
				double tmin = 0.0, tmax = best_t;
				if (!ssx.cut(lo.x, hi.x, tmin, tmax)) continue;
				if (!ssy.cut(lo.y, hi.y, tmin, tmax)) continue;
				if (!ssz.cut(lo.z, hi.z, tmin, tmax)) continue;
				if (tmax > 0.0 && tmin < best_t) { best_t = tmin; best_type = 0; best_idx = i; }
			}
			const double scr2 = (double(sh.crew_radius) * 0.8) * (double(sh.crew_radius) * 0.8);
			const int nc = int(sh.ray_crew_pos.size());
			for (int i = 0; i < nc; ++i) {
				if (sh.ray_crew_dead[i]) continue;
				const Vec oc = sp_orig - sh.ray_crew_pos[i];
				const double b = double(oc.dot(sd));
				const double disc = b * b - (double(oc.squared()) - scr2);
				if (disc >= 0.0) {
					const double sq = std::sqrt(disc);
					double t = -b - sq;
					if (t < 0.0) t = -b + sq;
					if (t >= 0.0 && t < best_t) { best_t = t; best_type = 1; best_idx = i; }
				}
			}
		}
		int64_t packed = (best_type < 0) ? int64_t(-1) : ((int64_t(best_type) << 32) | int64_t(uint32_t(best_idx)));
		gd.from_int(result, &packed);
	} catch (...) {
		gd.nil(result);
	}
}

void pdc_sync_tears(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto tc_pos = a.vectors();
		auto tc_prev = a.vectors();
		auto tc_rad = a.floats();
		if (a.remaining || tc_prev.n != tc_pos.n || tc_rad.n != tc_pos.n) throw Invalid{};
		const int nt = tc_pos.n;
		g_free_tears.resize(nt);
		if (nt > 0) {
			float lx = 1e30f, ly = 1e30f, lz = 1e30f;
			float hx = -1e30f, hy = -1e30f, hz = -1e30f;
			for (int i = 0; i < nt; ++i) {
				const Vec p = tc_pos[i];
				const Vec pp = tc_prev[i];
				const float r = tc_rad[i];
				const float mv = float(std::sqrt((p - pp).squared()));
				g_free_tears[i] = {p, pp, r, mv};
				const float pad = r + mv + 3.0f;
				lx = std::min(lx, std::min(p.x - pad, pp.x - r - 3.0f));
				ly = std::min(ly, std::min(p.y - pad, pp.y - r - 3.0f));
				lz = std::min(lz, std::min(p.z - pad, pp.z - r - 3.0f));
				hx = std::max(hx, std::max(p.x + pad, pp.x + r + 3.0f));
				hy = std::max(hy, std::max(p.y + pad, pp.y + r + 3.0f));
				hz = std::max(hz, std::max(p.z + pad, pp.z + r + 3.0f));
			}
			g_tear_lo = {lx, ly, lz};
			g_tear_hi = {hx, hy, hz};
		} else {
			g_tear_lo = {0.0f, 0.0f, 0.0f};
			g_tear_hi = {0.0f, 0.0f, 0.0f};
		}
		int32_t *out = resize_result(result, 1);
		out[0] = nt;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Exact C++17 mirror of ObserverCamera._choose_pass angle/elevation scoring loop.
// Eliminates 11 ms GDScript companion_score spikes on subject cuts in 1,000v1,000.
void observer_choose_pass(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(F32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const Vec hbx = a.vector(), hby = a.vector(), hbz = a.vector();
		const Vec aim = a.vector(), sun = a.vector();
		const double heading = a.scalar(), distance = a.scalar();
		const double tan_x = a.scalar(), tan_y = a.scalar();
		auto elevs = a.floats();
		const int angles = a.count();
		const bool opening = a.count() != 0;
		const bool pass_rev = a.count() != 0;
		auto centers = a.vectors(), spans = a.vectors(), travel = a.vectors();
		if (a.remaining || spans.n != centers.n || travel.n != centers.n || angles <= 0 || elevs.n <= 0) throw Invalid{};

		const double PI2 = 6.28318530717958647692;
		const float l_x = hbx.dot(sun), l_y = hby.dot(sun), l_z = hbz.dot(sun);
		const int nc = centers.n;
		const float dist_f = float(distance);
		const float min_z = dist_f * 1.08f;
		const float tx_f = float(tan_x), ty_f = float(tan_y);
		const float CW = 1.4f, SCW = 0.35f;

		auto sstep = [](float e0, float e1, float x) -> float {
			const float t = std::clamp((x - e0) / (e1 - e0), 0.0f, 1.0f);
			return t * t * (3.0f - 2.0f * t);
		};

		float best = -1e30f;
		Vec best_axis{0.0f, 0.0f, -1.0f};
		for (int i = 0; i < angles; ++i) {
			const double h = heading + PI2 * (double(i) + 0.5) / double(angles);
			const float sh = float(std::sin(h)), ch = float(std::cos(h));
			for (int ei = 0; ei < elevs.n; ++ei) {
				const float elev = elevs[ei];
				const float ce = std::cos(elev), se = std::sin(elev);
				const Vec view{sh * ce, se, ch * ce};
				const Vec local{hbx.dot(view), hby.dot(view), hbz.dot(view)};
				const float vsun = view.dot(sun);
				float score = -std::abs(vsun + 0.33f);
				score -= 2.1f * std::abs(std::abs(local.z) - (pass_rev ? 0.35f : 0.32f));
				if (!opening) score -= 1.2f * std::max(0.0f, std::abs(local.y) - 0.62f);
				score -= 0.79f * std::abs(std::abs(local.y) - 0.37f);
				score -= 0.28f * std::abs(view.dot(aim));
				const float pl = std::max(-local.x * l_x, 0.0f) + std::max(-local.y * l_y, 0.0f) + 0.24f * std::max(-local.z * l_z, 0.0f);
				score += (opening ? 0.92f : 1.62f) * pl;
				score -= 1.3f * std::max(0.34f + vsun, 0.0f);
				if (score + CW * (1.0f + SCW) <= best) continue;

				// Basis.looking_at(view, Vector3.UP) transposed
				const Vec bz{-view.x, -view.y, -view.z};
				Vec bx{-view.z, 0.0f, view.x}; // UP.cross(bz)
				const float bxl = std::sqrt(bx.x * bx.x + bx.z * bx.z);
				if (bxl > 1e-6f) { bx.x /= bxl; bx.z /= bxl; } else { bx = {1.0f, 0.0f, 0.0f}; }
				const Vec by = vcross(bz, bx);

				float cbest = 0.0f, cnext = 0.0f;
				for (int k = 0; k < nc; ++k) {
					const Vec ck = centers[k];
					const float pz = bz.dot(ck) - dist_f;
					const float npz = -pz;
					if (npz < min_z) continue;
					const float px = bx.dot(ck), py = by.dot(ck);
					const float rx = npz * tx_f, ry = npz * ty_f;
					if (std::abs(px) > rx * 1.2f || std::abs(py) > ry * 1.2f) continue;
					const Vec sk = spans[k];
					const float wx = std::abs(bx.dot(sk)) / rx;
					const float wy = std::abs(by.dot(sk)) / ry;
					const float sz = sstep(0.039f, 0.111f, std::sqrt(wx * wx + wy * wy));
					if (sz <= 0.0f) continue;
					const Vec tk = travel[k];
					const float sx = bx.dot(tk), sy = by.dot(tk), sz_t = bz.dot(tk);
					float csc = 0.0f;
					for (int tm = -1; tm <= 1; ++tm) {
						const float az = pz + sz_t * float(tm);
						const float naz = -az;
						if (naz < dist_f) continue;
						const float ux = std::abs(px + sx * float(tm)) / (naz * tx_f);
						const float uy = std::abs(py + sy * float(tm)) / (naz * ty_f);
						if (std::max(ux + wx * 0.45f, uy + wy * 0.45f) > 0.97f) continue;
						const float margin = std::max((uy - 0.50f) * 4.6f, (ux - 0.68f) * 6.9f);
						csc += std::clamp(margin, 0.0f, 1.0f) * sz / 3.0f;
					}
					cnext = std::max(cnext, std::min(cbest, csc));
					cbest = std::max(cbest, csc);
				}
				score += CW * (cbest + cnext * SCW);
				if (score > best) {
					best = score;
					best_axis = view;
				}
			}
		}
		float *out = alloc_f32(result, 3);
		out[0] = best_axis.x; out[1] = best_axis.y; out[2] = best_axis.z;
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void initialize(void *resize) {
	auto builtin = load<GDExtensionInterfaceVariantGetPtrBuiltinMethod>("variant_get_ptr_builtin_method");
	resize_f32 = builtin(F32, resize, 848867239);
	resize_f64 = builtin(F64, resize, 848867239);
	resize_v3 = builtin(V3, resize, 848867239);
	write_f32 = load<decltype(write_f32)>("packed_float32_array_operator_index");
	write_f64 = load<decltype(write_f64)>("packed_float64_array_operator_index");
	write_v3 = load<decltype(write_v3)>("packed_vector3_array_operator_index");
}

void deinitialize() {
	g_cls_chunks.clear();
	g_cls_meshes.clear();
	g_cls_hull_tris.clear();
	g_cls_solids.clear();
	g_pre_cands.clear();
	g_pdc_ships.clear();
	g_pdc_mounts.clear();
	g_rail_mounts.clear();
	g_rail_par_valid = false;
	for (int i = 0; i < 3; ++i) g_rail_par_lists[i].clear();
	g_av_h_key.clear();
	g_av_h_head.clear();
	g_av_h_next.clear();
	g_av_hash_m = -1;
	g_av_hash_pose_n = -1;
	g_av_hash_tick = 0;
	g_ship_ctl.clear();
	g_fleet_pose.clear();
	g_fleet_pose_valid = false;
	g_pm_pose.clear();
	g_pm_pose_valid = false;
	g_free_tears.clear();
	g_tear_lo = {0.0f, 0.0f, 0.0f};
	g_tear_hi = {0.0f, 0.0f, 0.0f};
	g_crew_ships.clear();
	g_crew_slots.clear();
	g_pilot_cache.clear();
	g_pilot_avoid.clear();
	g_lod_ships.clear();
	g_lod_plumes.clear();
	g_lod_hull_bufs.clear();
	g_lod_ph_buf.clear();
	g_lod_pl_buf.clear();
	g_lod_fl_buf.clear();
	g_lod_num_classes = 0;
}

} // namespace sim
