// Optional single-precision Godot 4.7 broadphase. No scene objects, writes to the
// input arrays, or changes to the serial pass. See ProjectileManager._scan_range.
#include "gdextension_interface.h"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <limits>
#include <unordered_map>
#include <vector>
#ifndef __EMSCRIPTEN__
#include <condition_variable>
#include <functional>
#include <mutex>
#include <thread>
#endif
#if defined(__x86_64__) && defined(__GNUC__) && !defined(__EMSCRIPTEN__)
#include <immintrin.h>
#define FLEET_HAVE_X86_AVX2 1
static inline int flip_simd_level() {
	static const int lvl = []() {
		__builtin_cpu_init();
		if (__builtin_cpu_supports("avx512f") && __builtin_cpu_supports("avx2")) return 2;
		if (__builtin_cpu_supports("avx2")) return 1;
		return 0;
	}();
	return lvl;
}
#else
#define FLEET_HAVE_X86_AVX2 0
static inline int flip_simd_level() { return 0; }
#endif

namespace {

using Type = GDExtensionVariantType;
constexpr Type VECTOR = GDEXTENSION_VARIANT_TYPE_VECTOR3;
constexpr Type I32 = GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY;
constexpr Type F32 = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY;
constexpr Type F64 = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY;
constexpr Type V3 = GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR3_ARRAY;
constexpr Type ARR_T = GDEXTENSION_VARIANT_TYPE_ARRAY;

// Views are valid only for the duration of the call. Guard external arguments
// and computed subscripts so a stale ABI or malformed input returns nil.
struct Invalid {};
#ifndef __EMSCRIPTEN__
struct SimWorkerPool {
	static constexpr int NT = 8;
	std::mutex mtx;
	std::condition_variable start_cv;
	std::condition_variable done_cv;
	std::thread workers[NT - 1];
	std::function<void(int)> job;
	uint64_t gen = 0;
	int done_cnt = 0;
	bool started = false;
	bool stop = false;

	void ensure_started() {
		if (started) return;
		started = true;
		stop = false;
		for (int t = 1; t < NT; ++t) {
			workers[t - 1] = std::thread([this, t]() {
				uint64_t my_gen = 0;
				for (;;) {
					std::function<void(int)> fn;
					{
						std::unique_lock<std::mutex> lk(mtx);
						start_cv.wait(lk, [&]() { return stop || gen != my_gen; });
						if (stop) return;
						my_gen = gen;
						fn = job;
					}
					fn(t);
					{
						std::lock_guard<std::mutex> lk(mtx);
						if (++done_cnt == NT - 1) done_cv.notify_one();
					}
				}
			});
		}
	}

	template<class Fn>
	void run4(Fn &&fn) {
		ensure_started();
		{
			std::lock_guard<std::mutex> lk(mtx);
			job = std::function<void(int)>(fn);
			done_cnt = 0;
			++gen;
		}
		start_cv.notify_all();
		fn(0);
		{
			std::unique_lock<std::mutex> lk(mtx);
			done_cv.wait(lk, [&]() { return done_cnt == NT - 1; });
			job = nullptr;
		}
	}

	void shutdown() {
		if (!started) return;
		{
			std::lock_guard<std::mutex> lk(mtx);
			stop = true;
		}
		start_cv.notify_all();
		for (int t = 1; t < NT; ++t) {
			if (workers[t - 1].joinable()) workers[t - 1].join();
		}
		started = false;
		stop = false;
	}
};
static SimWorkerPool g_pool;
#endif
template<class T> struct View {
	const unsigned char *bytes;
	int n;
	T operator[](int i) const {
		if (unsigned(i) >= unsigned(n)) throw Invalid{};
		T value;
		std::memcpy(&value, bytes + sizeof(T) * i, sizeof(T));
		return value;
	}
};

struct Vec {
	float x, y, z;
	Vec operator+(Vec b) const { return {x + b.x, y + b.y, z + b.z}; }
	Vec operator-(Vec b) const { return {x - b.x, y - b.y, z - b.z}; }
	Vec operator*(float s) const { return {x * s, y * s, z * s}; }
	float dot(Vec b) const { return x * b.x + y * b.y + z * b.z; }
	double squared() const { return dot(*this); }
};
static_assert(sizeof(Vec) == 12);

struct Godot {
	GDExtensionInterfaceVariantGetType type;
	GDExtensionVariantGetInternalPtrFunc data[GDEXTENSION_VARIANT_TYPE_VARIANT_MAX];
	GDExtensionPtrBuiltInMethod size[GDEXTENSION_VARIANT_TYPE_VARIANT_MAX], resize;
	GDExtensionInterfacePackedInt32ArrayOperatorIndexConst ints;
	GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst floats;
	GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst doubles;
	GDExtensionInterfacePackedVector3ArrayOperatorIndexConst vectors;
	GDExtensionInterfacePackedByteArrayOperatorIndexConst bytes;
	GDExtensionInterfacePackedInt32ArrayOperatorIndex write;
	GDExtensionInterfaceArrayOperatorIndexConst arr_const;
	GDExtensionVariantFromTypeConstructorFunc from_int;
	GDExtensionInterfaceVariantConstruct construct;
	GDExtensionInterfaceVariantNewNil nil;
	GDExtensionInterfaceVariantDestroy destroy;
	GDExtensionPtrUtilityFunction randf_fn = nullptr;
	GDExtensionInterfaceClassdbUnregisterExtensionClass unregister;
	GDExtensionPtrDestructor free_name;
	void *class_name;
} gd;

struct Arguments {
	const GDExtensionConstVariantPtr *args;
	int64_t remaining;
	void *next(Type type) {
		if (remaining-- <= 0 || gd.type(*args) != type || !gd.data[type]) throw Invalid{};
		return gd.data[type](const_cast<void *>(*args++));
	}
	Vec vector() {
		Vec v;
		std::memcpy(&v, next(VECTOR), sizeof(v));
		return v;
	}
	double scalar() { return *static_cast<double *>(next(GDEXTENSION_VARIANT_TYPE_FLOAT)); }
	int count() {
		int64_t n = *static_cast<int64_t *>(next(GDEXTENSION_VARIANT_TYPE_INT));
		if (n < 0 || n > INT32_MAX) throw Invalid{};
		return int(n);
	}
	int signed_int() {
		int64_t n = *static_cast<int64_t *>(next(GDEXTENSION_VARIANT_TYPE_INT));
		if (n < INT32_MIN || n > INT32_MAX) throw Invalid{};
		return int(n);
	}
	template<class T, class Fn> View<T> read(Type type, Fn at) {
		if (!gd.size[type] || !at) throw Invalid{};
		void *packed = next(type);
		int64_t n = 0;
		gd.size[type](packed, nullptr, &n, 0);
		if (n < 0 || n > INT32_MAX) throw Invalid{};
		const void *ptr = n ? at(packed, 0) : nullptr;
		if (n && !ptr) throw Invalid{};
		return {static_cast<const unsigned char *>(ptr), int(n)};
	}
	auto ints() { return read<int32_t>(I32, gd.ints); }
	auto floats() { return read<float>(F32, gd.floats); }
	auto doubles() { return read<double>(F64, gd.doubles); }
	auto vectors() { return read<Vec>(V3, gd.vectors); }
	auto bytes() { return read<uint8_t>(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, gd.bytes); }
};

struct Result { int index, flags, body; };

// Preserve the engine's precision boundaries: Vector3 math is float32, while
// scalar GDScript expressions (including dot/length results) use float64.
struct Slab {
	double origin, inverse;
	Slab(float o, double d) : origin(o), inverse(std::abs(d) >= 1e-9 ? 1.0 / d : 0.0) {}
	bool cut(float lo, float hi, double &near, double &far) const {
		if (inverse == 0.0) return origin >= lo && origin <= hi;
		double a = (lo - origin) * inverse, b = (hi - origin) * inverse;
		near = std::max(near, std::min(a, b));
		far = std::min(far, std::max(a, b));
		return near <= far;
	}
};

struct PoseBridge {
	Vec pos, prev_pos, bx, by, bz;
};
static bool g_pm_pose_valid = false;
static std::vector<PoseBridge> g_pm_pose;

struct FreeTear {
	Vec pos, prev;
	float rad, mv;
};
static std::vector<FreeTear> g_free_tears;
static Vec g_tear_lo{0.0f, 0.0f, 0.0f}, g_tear_hi{0.0f, 0.0f, 0.0f};

static inline bool segment_hits_free_tears(Vec p0, Vec p1, double step_len, double pad) {
	if (g_free_tears.empty()) return false;
	const float x_hi = std::max(p0.x, p1.x), x_lo = std::min(p0.x, p1.x);
	const float y_hi = std::max(p0.y, p1.y), y_lo = std::min(p0.y, p1.y);
	const float z_hi = std::max(p0.z, p1.z), z_lo = std::min(p0.z, p1.z);
	if (x_hi < g_tear_lo.x || x_lo > g_tear_hi.x ||
		y_hi < g_tear_lo.y || y_lo > g_tear_hi.y ||
		z_hi < g_tear_lo.z || z_lo > g_tear_hi.z) {
		return false;
	}
	for (const FreeTear &tc : g_free_tears) {
		const double r = double(tc.rad) + pad;
		const double reach = r + step_len + double(tc.mv);
		if ((p1 - tc.pos).squared() > reach * reach) continue;
		const Vec a = p0 + (tc.pos - tc.prev);
		const Vec ab = p1 - a;
		const double d2 = ab.squared();
		Vec closest = a;
		if (d2 >= 1e-9) {
			double t = double((tc.pos - a).dot(ab)) / d2;
			if (t < 0.0) t = 0.0;
			else if (t > 1.0) t = 1.0;
			closest = a + ab * float(t);
		}
		if ((tc.pos - closest).squared() <= r * r) return true;
	}
	return false;
}

struct Snapshot {
	View<Vec> pos, prev;
	View<double> radius, move;
	View<Vec> ix, iy, iz, lo, hi;
	View<int> offset, count;
	View<Vec> box_lo, box_hi;
	int pose_n = 0;

	bool intersects(int j, Vec p0, Vec p1, double step) const {
		if (unsigned(j) >= unsigned(radius.n)) throw Invalid{};
		Vec center, prev_p, r_ix, r_iy, r_iz;
		double mv;
		if (j < pose_n) {
			const PoseBridge &pb = g_pm_pose[j];
			center = pb.pos;
			prev_p = pb.prev_pos;
			mv = std::sqrt((center - prev_p).squared());
			r_ix = pb.bx; r_iy = pb.by; r_iz = pb.bz;
		} else {
			int k = j - pose_n;
			center = pos[k];
			prev_p = prev[k];
			mv = move[k];
			r_ix = ix[k]; r_iy = iy[k]; r_iz = iz[k];
		}
		double r = radius[j], reach = r + step + mv;
		if ((p1 - center).squared() > reach * reach) return false;
		Vec a = p0 + (center - prev_p), ab = p1 - a;
		double d2 = ab.squared();
		Vec closest = a;
		if (d2 >= 1e-9) closest = a + ab * std::clamp((center - a).dot(ab) / d2, 0.0, 1.0);
		if ((center - closest).squared() > r * r) return false;

		// The same union bounds test followed by the individual local boxes.
		auto local = [&](Vec v) { return Vec{r_ix.dot(v), r_iy.dot(v), r_iz.dot(v)}; };
		Vec origin = local(a - center), seg = local(p1 - center) - origin;
		double length2 = seg.squared();
		if (length2 < 1e-12) return false;
		double length = std::sqrt(length2), inv = 1.0 / length;
		Slab x(origin.x, seg.x * inv), y(origin.y, seg.y * inv), z(origin.z, seg.z * inv);
		auto crosses = [&](Vec bmin, Vec bmax) {
			double near = 0.0, far = length;
			return x.cut(bmin.x, bmax.x, near, far) && y.cut(bmin.y, bmax.y, near, far)
				&& z.cut(bmin.z, bmax.z, near, far);
		};
		if (!crosses(lo[j], hi[j])) return false;
		int start = offset[j], total = count[j];
		if (start < 0 || total < 0 || total > box_lo.n - start) throw Invalid{};
		for (int b = start; b < start + total; ++b)
			if (crosses(box_lo[b], box_hi[b])) return true;
		return false;
	}
};

// Keep the packed output layout in sync with ProjectileManager's F_* and TORP_SHIFT.
enum { TORP = 1, LOST = 2, NEAR = 4, GONE = 8, TRAIL = 16, SHIFT = 5, MULTI = 1 << 29, TEAR = 1 << 30 };

struct Targets {
	View<Vec> pos, prev;
	View<int> uid, idx;
	double radius;

	int flags(int id, Vec p0, Vec p1) const {
		if (id < 0) return 0;
		if (!pos.n) return LOST;
		int mask = uid.n - 1, h = id & mask;
		for (int probes = 0; uid[h] != id; ++probes) {
			if (uid[h] == -1) return LOST;
			if (probes >= mask) throw Invalid{};
			h = (h + 1) & mask;
		}
		int j = idx[h];
		if (unsigned(j) >= (1u << 24)) throw Invalid{};
		int f = (j + 1) << SHIFT;
		Vec b = p1 - pos[j], a = p0 - prev[j], ab = b - a;
		double ds = b.squared(), d2 = ab.squared(), r2 = radius * radius;
		if (ds > 2.0 * (r2 + d2)) return f;
		double reach = radius + std::sqrt(d2);
		if (ds > reach * reach) return f;
		Vec closest = a;
		if (d2 >= 1e-9) closest = a + ab * std::clamp(-a.dot(ab) / d2, 0.0, 1.0);
		return closest.squared() < r2 ? f | TORP : f;
	}
};

struct ScanGate {
	Vec p;
	float cap;
};

struct alignas(64) ScanLongBlock {
	float x[16], y[16], z[16];
	Vec lo{0.0f, 0.0f, 0.0f}, hi{0.0f, 0.0f, 0.0f};
	double r = 0.0, mv = 0.0;
	uint32_t bits = 0;
};

static inline bool finite3_scan(Vec v) {
	return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}

static inline uint32_t scan_packet_scalar(const ScanLongBlock &b, Vec q, float cap) {
	uint32_t res = 0;
	for (int i = 0; i < 16; ++i) {
		const float dx = b.x[i] - q.x;
		const float dy = b.y[i] - q.y;
		const float dz = b.z[i] - q.z;
		if ((dx * dx + dy * dy) + dz * dz <= cap) res |= (1u << i);
	}
	return res;
}

#if FLEET_HAVE_X86_AVX2
__attribute__((target("avx2")))
static uint32_t scan_packet_avx2(const ScanLongBlock &b, Vec q, float cap) {
	const __m256 qx = _mm256_set1_ps(q.x);
	const __m256 qy = _mm256_set1_ps(q.y);
	const __m256 qz = _mm256_set1_ps(q.z);
	const __m256 vc = _mm256_set1_ps(cap);
	uint32_t res = 0;
	for (int i = 0; i < 16; i += 8) {
		const __m256 dx = _mm256_sub_ps(_mm256_load_ps(b.x + i), qx);
		const __m256 dy = _mm256_sub_ps(_mm256_load_ps(b.y + i), qy);
		const __m256 dz = _mm256_sub_ps(_mm256_load_ps(b.z + i), qz);
		const __m256 ds = _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(dx, dx), _mm256_mul_ps(dy, dy)), _mm256_mul_ps(dz, dz));
		res |= uint32_t(_mm256_movemask_ps(_mm256_cmp_ps(ds, vc, _CMP_LE_OQ))) << i;
	}
	return res;
}

__attribute__((target("avx512f")))
static uint32_t scan_packet_avx512(const ScanLongBlock &b, Vec q, float cap) {
	const __m512 dx = _mm512_sub_ps(_mm512_load_ps(b.x), _mm512_set1_ps(q.x));
	const __m512 dy = _mm512_sub_ps(_mm512_load_ps(b.y), _mm512_set1_ps(q.y));
	const __m512 dz = _mm512_sub_ps(_mm512_load_ps(b.z), _mm512_set1_ps(q.z));
	const __m512 ds = _mm512_add_ps(_mm512_add_ps(_mm512_mul_ps(dx, dx), _mm512_mul_ps(dy, dy)), _mm512_mul_ps(dz, dz));
	return uint32_t(_mm512_cmp_ps_mask(ds, _mm512_set1_ps(cap), _CMP_LE_OQ));
}
#endif

struct ScanLongIndex {
	std::vector<ScanLongBlock> blocks;
	View<int> ord{};
	bool safe = false;

	void build(const Snapshot &s, View<int> list) {
		ord = list;
		blocks.clear();
		blocks.resize((list.n + 15) / 16);
		safe = true;
		for (int k = 0; k < list.n; ++k) {
			const int j = list[k];
			if (unsigned(j) >= unsigned(s.radius.n)) { safe = false; return; }
			const int l = k & 15;
			ScanLongBlock &b = blocks[k >> 4];
			Vec p;
			double mv;
			if (j < s.pose_n) {
				p = g_pm_pose[j].pos;
				mv = std::sqrt((p - g_pm_pose[j].prev_pos).squared());
			} else {
				const int off = j - s.pose_n;
				if (unsigned(off) >= unsigned(s.pos.n) || unsigned(off) >= unsigned(s.move.n)) { safe = false; return; }
				p = s.pos[off];
				mv = s.move[off];
			}
			const double r = s.radius[j];
			if (!finite3_scan(p) || !(r >= 0.0 && mv >= 0.0 && std::isfinite(r) && std::isfinite(mv))) {
				safe = false;
				return;
			}
			if (r > b.r) b.r = r;
			if (mv > b.mv) b.mv = mv;
			b.x[l] = p.x; b.y[l] = p.y; b.z[l] = p.z;
			b.bits |= (1u << l);
			if (l == 0) {
				b.lo = p; b.hi = p;
			} else {
				if (p.x < b.lo.x) b.lo.x = p.x; else if (p.x > b.hi.x) b.hi.x = p.x;
				if (p.y < b.lo.y) b.lo.y = p.y; else if (p.y > b.hi.y) b.hi.y = p.y;
				if (p.z < b.lo.z) b.lo.z = p.z; else if (p.z > b.hi.z) b.hi.z = p.z;
			}
		}
	}

	void query(const Snapshot &s, Vec p0, Vec p1, double step, int &hit, int &flags, int simd_lvl) const {
		auto test = [&](int j) -> bool {
			if (!s.intersects(j, p0, p1, step)) return false;
			if (hit < 0) { hit = j; return false; }
			flags |= MULTI;
			return true;
		};
		if (!safe || !finite3_scan(p1) || !std::isfinite(step)) {
			for (int k = 0; k < ord.n; ++k) if (test(ord[k])) return;
			return;
		}
		const size_t nb = blocks.size();
		for (size_t i = 0; i < nb; ++i) {
			const ScanLongBlock &b = blocks[i];
			const double reach = (b.r + step) + b.mv;
			const double limit = reach * reach;
			const Vec d{
				std::max(0.0f, std::max(b.lo.x - p1.x, p1.x - b.hi.x)),
				std::max(0.0f, std::max(b.lo.y - p1.y, p1.y - b.hi.y)),
				std::max(0.0f, std::max(b.lo.z - p1.z, p1.z - b.hi.z))
			};
			if (d.squared() > limit) continue;
			uint32_t bits;
			if (limit > double(std::numeric_limits<float>::max())) {
				bits = b.bits;
			} else {
				const float cap = float(limit);
#if FLEET_HAVE_X86_AVX2
				if (simd_lvl >= 2) bits = scan_packet_avx512(b, p1, cap) & b.bits;
				else if (simd_lvl == 1) bits = scan_packet_avx2(b, p1, cap) & b.bits;
				else bits = scan_packet_scalar(b, p1, cap) & b.bits;
#else
				(void)simd_lvl;
				bits = scan_packet_scalar(b, p1, cap) & b.bits;
#endif
			}
			const int base_k = int(i) << 4;
			while (bits) {
				const int lane = __builtin_ctz(bits);
				bits &= bits - 1;
				if (test(ord[base_k + lane])) return;
			}
		}
	}
};

void scan_core(double dt, double now, int n, int bits, double inv_cell, double grid_step,
		const View<Vec> &pos, const View<Vec> &vel, const View<float> &steps,
		const View<double> &start, const View<double> &expiry,
		const View<int> &team, const View<int> &aim, const View<int> &trail,
		const View<int> &heads, const View<int> &links, const View<int> &bodies,
		const View<int> alive[2], const Snapshot &ships, const Targets &targets,
		std::vector<Result> &out) {
	if (bits > 9 || heads.n != (2 << (3 * bits))) throw Invalid{};
	auto cell = [&](float v) {
		double x = std::floor(v * inv_cell);
		if (!(x >= INT32_MIN && x <= INT32_MAX)) throw Invalid{};
		return int(x) & ((1 << bits) - 1);
	};

	const int simd_lvl = flip_simd_level();
	const int body_n = ships.radius.n;
	std::vector<ScanGate> gates;
	if (body_n > 0 && ships.pose_n + ships.pos.n >= body_n && ships.pose_n + ships.move.n >= body_n) {
		gates.resize(size_t(body_n));
		const double fmax_d = double(std::numeric_limits<float>::max());
		for (int j = 0; j < body_n; ++j) {
			Vec p;
			double mv;
			if (j < ships.pose_n) {
				p = g_pm_pose[j].pos;
				mv = std::sqrt((p - g_pm_pose[j].prev_pos).squared());
			} else {
				const int off = j - ships.pose_n;
				p = ships.pos[off];
				mv = ships.move[off];
			}
			const double r = ships.radius[j];
			const double reach = (r + grid_step) + mv;
			const double cap = reach * reach;
			const bool ok = finite3_scan(p) && r >= 0.0 && mv >= 0.0 && std::isfinite(r) && std::isfinite(mv) && cap <= fmax_d;
			gates[j] = {p, ok ? float(cap) : std::numeric_limits<float>::infinity()};
		}
	}
	bool has_long = false;
	for (int i = 0; i < n; ++i) {
		if (double(steps[i]) > grid_step) { has_long = true; break; }
	}
	ScanLongIndex long_idx[2];
	if (has_long) {
		long_idx[0].build(ships, alive[0]);
		long_idx[1].build(ships, alive[1]);
	}
	const int gates_n = int(gates.size());
	const ScanGate *g_ptr = gates.empty() ? nullptr : gates.data();

	auto scan_chunk = [&](int s_i, int e_i, std::vector<Result> &dst) {
		for (int i = s_i; i < e_i; ++i) {
			Vec v = vel[i], p1 = pos[i] + v * (now - start[i]), p0 = p1 - v * dt;
			int flags = targets.flags(aim[i], p0, p1), hit = -1;
			if (unsigned(team[i]) > 1) throw Invalid{};
			int enemy = 1 - team[i];
			double step = steps[i];
			if (step > grid_step) {
				long_idx[enemy].query(ships, p0, p1, step, hit, flags, simd_lvl);
			} else {
				int key = (enemy << (bits * 3)) | (cell(p1.x) << (bits * 2)) | (cell(p1.y) << bits) | cell(p1.z);
				const bool use_gate = (g_ptr != nullptr && step >= 0.0);
				for (int e = heads[key]; e >= 0; e = links[e]) {
					if (links[e] >= e) throw Invalid{}; // insertion always points to an older link
					int j = bodies[e];
					if (use_gate && unsigned(j) < unsigned(gates_n)) {
						const ScanGate &g = g_ptr[j];
						if ((p1 - g.p).squared() > g.cap) continue;
					}
					if (ships.intersects(j, p0, p1, step)) {
						if (hit < 0) hit = j;
						else { flags |= MULTI; break; }
					}
				}
			}
			if (hit >= 0) flags |= NEAR;
			if (now >= expiry[i]) flags |= GONE;
			if (trail[i] >= 0) flags |= TRAIL;
			if (flags & (TORP | LOST | NEAR | GONE | TRAIL)) {
				if (!g_free_tears.empty() && flags != LOST && flags != GONE && segment_hits_free_tears(p0, p1, step, 0.5)) {
					flags |= TEAR;
				}
				dst.push_back({i, flags, hit});
			}
		}
	};
#ifndef __EMSCRIPTEN__
	if (n >= 4096) {
		constexpr int NT = SimWorkerPool::NT;
		std::vector<Result> buckets[NT];
		bool failed[NT] = {};
		const int chunk = (n + NT - 1) / NT;
		g_pool.run4([&](int t) {
			const int s_i = std::min(n, t * chunk);
			const int e_i = std::min(n, (t + 1) * chunk);
			try { scan_chunk(s_i, e_i, buckets[t]); }
			catch (...) { failed[t] = true; }
		});
		for (int t = 0; t < NT; ++t) if (failed[t]) throw Invalid{};
		size_t total_r = 0;
		for (int t = 0; t < NT; ++t) total_r += buckets[t].size();
		out.reserve(total_r);
		for (int t = 0; t < NT; ++t) out.insert(out.end(), buckets[t].begin(), buckets[t].end());
		return;
	}
#endif
	scan_chunk(0, n, out);
}

void scan(Arguments a, std::vector<Result> &out) {
	// Argument order is shared with _scan_native. All reads borrow packed storage.
	double dt = a.scalar(), now = a.scalar();
	int n = a.count(), bits = a.count();
	double inv_cell = a.scalar(), grid_step = a.scalar(), radius = a.scalar();
	auto pos = a.vectors(), vel = a.vectors();
	auto steps = a.floats();
	auto start = a.doubles(), expiry = a.doubles();
	auto team = a.ints(), aim = a.ints(), trail = a.ints();
	auto heads = a.ints(), links = a.ints(), bodies = a.ints();
	View<int> alive[] = {a.ints(), a.ints()};
	Snapshot ships{a.vectors(), a.vectors(), a.doubles(), a.doubles(), a.vectors(), a.vectors(),
		a.vectors(), a.vectors(), a.vectors(), a.ints(), a.ints(), a.vectors(), a.vectors(), 0};
	if (ships.pos.n < ships.radius.n && g_pm_pose_valid && int(g_pm_pose.size()) + ships.pos.n == ships.radius.n) {
		ships.pose_n = int(g_pm_pose.size());
	}
	Targets targets{a.vectors(), a.vectors(), a.ints(), a.ints(), radius};
	if (a.remaining || !gd.resize || !gd.write) throw Invalid{};
	scan_core(dt, now, n, bits, inv_cell, grid_step,
		pos, vel, steps, start, expiry, team, aim, trail,
		heads, links, bodies, alive, ships, targets, out);
}

int32_t *resize_result(void *result, int64_t count) {
	if (!gd.resize || !gd.write || count <= 0 || count > INT32_MAX / 4) throw Invalid{};
	void *packed = gd.data[I32](result);
	const void *params[] = {&count};
	int64_t status = 0;
	gd.resize(packed, params, &status, 1);
	int32_t *dest = status ? nullptr : gd.write(packed, 0);
	if (!dest) throw Invalid{};
	return dest;
}

void call(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		std::vector<Result> out;
		scan({args, n}, out);
		if (out.empty()) return;
		int32_t *dest = resize_result(result, 3 * out.size());
		for (size_t i = 0; i < out.size(); ++i) {
			dest[i] = out[i].index;
			dest[i + out.size()] = out[i].flags;
			dest[i + 2 * out.size()] = out[i].body;
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void build_grid_core(int bits, double inv, double step,
		const View<Vec> &pos, const View<double> &radius, const View<double> &move,
		const View<int> &first, const View<int> &second,
		std::vector<int32_t> &heads_out, std::vector<int32_t> &bodies_out, std::vector<int32_t> &links_out) {
	if (bits > 9) throw Invalid{};
	const int mask = (1 << bits) - 1, volume = 1 << (3 * bits);
	auto cell = [&](double v) {
		const double x = std::floor(v * inv);
		if (!(x >= INT32_MIN && x < INT32_MAX - mask)) throw Invalid{};
		return int(x);
	};
	int pose_n = 0;
	if (pos.n < radius.n && g_pm_pose_valid && int(g_pm_pose.size()) + pos.n == radius.n) {
		pose_n = int(g_pm_pose.size());
	}
	struct Range { int j, base, x, y, z, end_x, end_y, end_z; };
	static std::vector<Range> ranges;
	ranges.clear();
	ranges.reserve(size_t(first.n) + second.n);
	int64_t count = 0;
	for (int i = 0, k = 0; i < first.n || k < second.n;) {
		const bool left = k == second.n || (i < first.n && first[i] <= second[k]);
		const int j = left ? first[i++] : second[k++];
		if (unsigned(j) >= unsigned(radius.n)) throw Invalid{};
		Vec p;
		double mv;
		if (j < pose_n) {
			const PoseBridge &pb = g_pm_pose[j];
			p = pb.pos;
			mv = std::sqrt((p - pb.prev_pos).squared());
		} else {
			const int idx = j - pose_n;
			p = pos[idx];
			mv = move[idx];
		}
		const double r = radius[j] + mv + step;
		if (!(r >= 0 && inv > 0)) throw Invalid{};
		const int x = cell(p.x - r), y = cell(p.y - r), z = cell(p.z - r);
		const int hx = std::min(x + mask, cell(p.x + r));
		const int hy = std::min(y + mask, cell(p.y + r));
		const int hz = std::min(z + mask, cell(p.z + r));
		count += (hx - x + 1) * (hy - y + 1) * (hz - z + 1);
		ranges.push_back({j, left ? 0 : volume, x, y, z, hx, hy, hz});
	}
	heads_out.assign(size_t(2 * volume), -1);
	bodies_out.resize(size_t(count));
	links_out.resize(size_t(count));
	int32_t *heads = heads_out.data();
	int32_t *bodies = bodies_out.data();
	int32_t *links = links_out.data();
	int at = 0;
	for (const auto &b : ranges) {
		for (int x = b.x; x <= b.end_x; ++x) {
			const int row = b.base | ((x & mask) << (2 * bits));
			for (int y = b.y; y <= b.end_y; ++y) {
				const int column = row | ((y & mask) << bits);
				for (int z = b.z; z <= b.end_z; ++z) {
					int32_t &head = heads[column | (z & mask)];
					bodies[at] = b.j;
					links[at] = head;
					head = at++;
				}
			}
		}
	}
}

// Mirror _grid_add, merging both ascending lists so shared bodies enter
// fleet 0 then fleet 1. Produce the same head and link indices in that order.
void build_grid(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const int bits = a.count();
		const double inv = a.scalar(), step = a.scalar();
		auto pos = a.vectors();
		auto radius = a.doubles(), move = a.doubles();
		auto first = a.ints(), second = a.ints();
		if (a.remaining || bits > 9 || !gd.resize || !gd.write) throw Invalid{};
		const int volume = 1 << (3 * bits);
		static std::vector<int32_t> h_tmp, b_tmp, l_tmp;
		build_grid_core(bits, inv, step, pos, radius, move, first, second, h_tmp, b_tmp, l_tmp);
		const int64_t count = int64_t(b_tmp.size());
		int32_t *heads = resize_result(result, 2 * (volume + count));
		std::memcpy(heads, h_tmp.data(), size_t(2 * volume) * sizeof(int32_t));
		if (count > 0) {
			std::memcpy(heads + 2 * volume, b_tmp.data(), size_t(count) * sizeof(int32_t));
			std::memcpy(heads + 2 * volume + count, l_tmp.data(), size_t(count) * sizeof(int32_t));
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

// Reject distant motion pairs using the same broad bounds as ShipAI.
// The output is a stable subset of the input IDs. GDScript still evaluates
// every survivor and owns all simulation decisions. All inputs are read-only.
void filter_motions(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const auto ids = a.ints();
		const auto points = a.vectors(), speeds = a.vectors(), directions = a.vectors();
		const auto ages = a.floats();
		const Vec position = a.vector(), velocity = a.vector();
		const double min_age = a.scalar(), radius = a.scalar(), accel = a.scalar();
		if (a.remaining || points.n != speeds.n || speeds.n != directions.n || ages.n != points.n) throw Invalid{};
		std::vector<int32_t> kept;
		for (int i = 0; i < ids.n; ++i) {
			const int k = ids[i];
			if (ages[k] < min_age) continue;
			const Vec p = points[k], v = speeds[k], dv = velocity - v;
			const double speed2 = dv.squared();
			if (speed2 < 100.0) continue;
			const double t = -(position - p).dot(dv) / speed2;
			if (t < 0.08 || t > 6.0) continue;
			const Vec d = (position + velocity * float(t)) - (p + v * float(t));
			const Vec axis = directions[k];
			const double reach = radius + accel * (0.5 * t * t);
			if ((d - axis * d.dot(axis)).squared() > reach * reach) continue;
			kept.push_back(k);
		}
		if (!kept.empty()) std::copy(kept.begin(), kept.end(), resize_result(result, kept.size()));
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

GDExtensionInterfaceGetProcAddress api;
template<class F> F load(const char *name) { return reinterpret_cast<F>(api(name)); }

#include "fracture_surface.h"
#include "hull_cut.h"
#include "fleet_sim.h"

void initialize(void *library, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
	auto name = load<GDExtensionInterfaceStringNameNewWithLatin1Chars>("string_name_new_with_latin1_chars");
	void *parent, *size, *resize;
	name(&gd.class_name, "FleetBroadphase", false);
	name(&parent, "RefCounted", false);
	name(&size, "size", false);
	name(&resize, "resize", false);
	gd.free_name = load<GDExtensionInterfaceVariantGetPtrDestructor>("variant_get_ptr_destructor")(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
	gd.type = load<decltype(gd.type)>("variant_get_type");
	gd.construct = load<decltype(gd.construct)>("variant_construct");
	gd.nil = load<decltype(gd.nil)>("variant_new_nil");
	gd.destroy = load<decltype(gd.destroy)>("variant_destroy");
	gd.ints = load<decltype(gd.ints)>("packed_int32_array_operator_index_const");
	gd.floats = load<decltype(gd.floats)>("packed_float32_array_operator_index_const");
	gd.doubles = load<decltype(gd.doubles)>("packed_float64_array_operator_index_const");
	gd.vectors = load<decltype(gd.vectors)>("packed_vector3_array_operator_index_const");
	gd.bytes = load<decltype(gd.bytes)>("packed_byte_array_operator_index_const");
	gd.write = load<decltype(gd.write)>("packed_int32_array_operator_index");
	gd.arr_const = load<decltype(gd.arr_const)>("array_operator_index_const");
	gd.from_int = load<GDExtensionInterfaceGetVariantFromTypeConstructor>("get_variant_from_type_constructor")(GDEXTENSION_VARIANT_TYPE_INT);
	gd.unregister = load<decltype(gd.unregister)>("classdb_unregister_extension_class");
	auto getter = load<GDExtensionInterfaceGetVariantGetInternalPtrFunc>("variant_get_ptr_internal_getter");
	auto builtin = load<GDExtensionInterfaceVariantGetPtrBuiltinMethod>("variant_get_ptr_builtin_method");
	for (Type t : {I32, F32, F64, V3, GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY, ARR_T, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, VECTOR, GDEXTENSION_VARIANT_TYPE_INT, GDEXTENSION_VARIANT_TYPE_FLOAT})
		gd.data[t] = getter(t);
	// Stable Godot ptrcall signature hashes from --dump-extension-api.
	for (Type t : {I32, F32, F64, V3, ARR_T, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY}) gd.size[t] = builtin(t, &size, 3173160232);
	gd.resize = builtin(I32, &resize, 848867239);
	auto get_util = load<GDExtensionInterfaceVariantGetPtrUtilityFunction>("variant_get_ptr_utility_function");
	if (get_util) {
		void *rf_name = nullptr;
		name(&rf_name, "randf", false);
		gd.randf_fn = get_util(&rf_name, 2086227845);
		gd.free_name(&rf_name);
	}
	GDExtensionClassCreationInfo6 info{};
	info.is_abstract = info.is_exposed = true;
	info.free_instance_func = [](void *, void *) {};
	load<GDExtensionInterfaceClassdbRegisterExtensionClass6>("classdb_register_extension_class6")(library, &gd.class_name, &parent, &info);
	void *empty = nullptr;
	GDExtensionPropertyInfo ret{I32, &empty, &empty, 0, &empty, 0};
	auto register_method = load<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>("classdb_register_extension_class_method");
	auto bind = [&](const char *label, GDExtensionClassMethodCall callback) {
		void *method;
		name(&method, label, false);
		GDExtensionClassMethodInfo m{};
		m.name = &method;
		m.call_func = callback;
		m.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT | GDEXTENSION_METHOD_FLAG_STATIC | GDEXTENSION_METHOD_FLAG_VARARG;
		m.has_return_value = true;
		m.return_value_info = &ret;
		register_method(library, &gd.class_name, &m);
		gd.free_name(&method);
	};
	fracture::initialize(&size, &resize);
	hull_cut::initialize(&resize);
	sim::initialize(&resize);
	bind("scan", call);
	bind("build_grid", build_grid);
	bind("filter_motions", filter_motions);
	bind("pack_surface", fracture::pack);
	bind("batch_threats", sim::batch_threats);
	bind("pdc_init", sim::pdc_init);
	bind("ai_init_fleet", sim::ai_init_fleet);
	bind("ai_sync_state", sim::ai_sync_state);
	bind("ai_sync_rail_shots", sim::ai_sync_rail_shots);
	bind("proj_clear", sim::proj_clear);
	bind("proj_add_one", sim::proj_add_one);
	bind("proj_set_slots", sim::proj_set_slots);
	bind("proj_scan_begin", sim::proj_scan_begin);
	bind("proj_prepass_eval", sim::proj_prepass_eval);
	bind("proj_grid_cell", sim::proj_grid_cell);
	bind("dmg_init_ship", sim::dmg_init_ship);
	bind("dmg_sync_dyn", sim::dmg_sync_dyn);
	bind("dmg_sync_pres", sim::dmg_sync_pres);
	bind("pdc_update_ship", sim::pdc_update_ship);
	bind("pdc_sync_mounts", sim::pdc_sync_mounts);
	bind("pdc_resolve_tri", sim::pdc_resolve_tri);
	bind("crew_init", sim::crew_init);
	bind("crew_sync_ship", sim::crew_sync_ship);
	bind("crew_assign_jobs", sim::crew_assign_jobs);
	bind("pilot_sync", sim::pilot_sync);
	bind("cmd_pair_pool", sim::cmd_pair_pool);
	bind("cmd_assign_targets", sim::cmd_assign_targets);
	bind("cmd_assign_rescue", sim::cmd_assign_rescue);
	bind("pdc_net_assign", sim::pdc_net_assign);
	bind("ai_line_clear", sim::ai_line_clear);
	bind("ai_turret_cands", sim::ai_turret_cands);
	bind("ai_nearest_pos", sim::ai_nearest_pos);
	bind("ai_nearest_pos_batch", sim::ai_nearest_pos_batch);
	bind("index_stealth_detect", sim::index_stealth_detect);
	bind("index_init_fleet", sim::index_init_fleet);
	bind("index_get_i32", sim::index_get_i32);
	bind("fleet_pose_push_one", sim::fleet_pose_push_one);
	bind("lod_init", sim::lod_init);
	bind("lod_sync_ships", sim::lod_sync_ships);
	bind("lod_update_plumes", sim::lod_update_plumes);
	bind("lod_step_fleet", sim::lod_step_fleet);
	bind("lod_torp_sync", sim::lod_torp_sync);
	bind("lod_torp_step", sim::lod_torp_step);
	bind("hud_torp_markers", sim::hud_torp_markers);
	bind("cmd_rank_scores", sim::cmd_rank_scores);
	bind("hit_box_index", sim::hit_box_index);
	bind("pdc_register_class_chunks", sim::pdc_register_class_chunks);
	bind("pdc_register_class_mesh", sim::pdc_register_class_mesh);
	bind("pdc_register_class_hull_tri", sim::pdc_register_class_hull_tri);
	bind("pdc_set_ship_cls_ids", sim::pdc_set_ship_cls_ids);
	bind("pdc_register_class_solids", sim::pdc_register_class_solids);
	bind("pdc_sync_ship_surface", sim::pdc_sync_ship_surface);
	bind("pdc_sync_ship_chunks", sim::pdc_sync_ship_chunks);
	bind("pdc_sync_ship_lost_cuts", sim::pdc_sync_ship_lost_cuts);
	bind("pdc_sync_ship_mesh", sim::pdc_sync_ship_mesh);
	bind("pdc_sync_ship_ray", sim::pdc_sync_ship_ray);
	bind("pdc_sync_tears", sim::pdc_sync_tears);
	bind("batch_pdc_prepass_v2", sim::batch_pdc_prepass_v2);
	bind("kinetic_surface_query", sim::kinetic_surface_query);
	bind("kinetic_spall_one", sim::kinetic_spall_one);
	ret.type = F64;
	bind("pdc_eval_pre_entry", sim::pdc_eval_pre_entry);
	bind("pdc_eval_pre_entries_batch", sim::pdc_eval_pre_entries_batch);
	bind("pdc_eval_pre_far_spall", sim::pdc_eval_pre_far_spall);
	bind("proj_cursor_step", sim::proj_cursor_step);
	ret.type = GDEXTENSION_VARIANT_TYPE_INT;
	bind("pdc_eval_spall_only", sim::pdc_eval_spall_only);
	ret.type = fracture::UV;
	bind("edge_profile", fracture::edge_profile);
	bind("hud_get_brk", sim::hud_get_brk);
	bind("hud_get_rad", sim::hud_get_rad);
	bind("hud_get_trp", sim::hud_get_trp);
	ret.type = F32;
	bind("mlp_forward", sim::mlp_forward);
	bind("mlp_forward_batch", sim::mlp_forward_batch);
	bind("batch_kinematics", sim::batch_kinematics);
	bind("batch_evade_rail", sim::batch_evade_rail);
	bind("batch_pilot_and_evade", sim::batch_pilot_and_evade);
	bind("sweep_ship_box", sim::sweep_ship_box);
	bind("batch_pdc_step", sim::batch_pdc_step);
	bind("pdc_step_fleet", sim::pdc_step_fleet);
	bind("pdc_export_ship", sim::pdc_export_ship);
	bind("batch_step_torpedoes", sim::batch_step_torpedoes);
	bind("kinetic_ray_path", sim::kinetic_ray_path);
	bind("kinetic_ray_path_ship", sim::kinetic_ray_path_ship);
	bind("kinetic_eval_entry", sim::kinetic_eval_entry);
	bind("kinetic_far_and_spall", sim::kinetic_far_and_spall);
	bind("batch_pdc_prepass", sim::batch_pdc_prepass);
	bind("batch_wreck_contacts", sim::batch_wreck_contacts);
	bind("batch_tear_contacts", sim::batch_tear_contacts);
	bind("ai_force_ratio_batch", sim::ai_force_ratio_batch);
	bind("hud_radar_project", sim::hud_radar_project);
	bind("hud_radar_v2", sim::hud_radar_v2);
	bind("obs_rail_heat", sim::obs_rail_heat);
	bind("observer_choose_pass", sim::observer_choose_pass);
	bind("crew_pull_ship", sim::crew_pull_ship);
	bind("crew_step_fleet", sim::crew_step_fleet);
	bind("batch_railguns", sim::batch_railguns);
	bind("rail_init_fleet", sim::rail_init_fleet);
	bind("rail_step_fleet", sim::rail_step_fleet);
	bind("ai_step_tactical_batch", sim::ai_step_tactical_batch);
	bind("proj_spawn_pdc_batch", sim::proj_spawn_pdc_batch);
	bind("proj_cam_tracers", sim::proj_cam_tracers);
	bind("lod_get_buf", sim::lod_get_buf);
	bind("lod_eval_near", sim::lod_eval_near);
	bind("hud_world_markers_batch", sim::hud_world_markers_batch);
	bind("index_rebuild_and_sync_ai", sim::index_rebuild_and_sync_ai);
	bind("index_get_f32", sim::index_get_f32);
	ret.type = V3;
	bind("batch_avoidance", sim::batch_avoidance);
	bind("batch_kinematics_v2", sim::batch_kinematics_v2);
	bind("fleet_pose_one", sim::fleet_pose_one);
	bind("fleet_pose_pos_vel", sim::fleet_pose_pos_vel);
	bind("fleet_pose_batch", sim::fleet_pose_batch);
	bind("cmd_threat_axes", sim::cmd_threat_axes);
	bind("index_get_v3", sim::index_get_v3);
	ret.type = hull_cut::ARR;
	bind("cut_skin_fast", hull_cut::cut_skin_fast);
	bind("cut_tris_keep", hull_cut::cut_tris_keep);
	bind("cut_skin_stage2", hull_cut::cut_skin_stage2);
	bind("cut_skin_stage2_section", hull_cut::cut_skin_stage2_section);
	bind("emit_tris_stage2", hull_cut::emit_tris_stage2);
	bind("extract_chunk_tris", hull_cut::extract_chunk_tris);
	bind("extract_seam_tris", hull_cut::extract_seam_tris);
	bind("classify_grid", hull_cut::classify_grid);
	bind("solidify_piece_shell", hull_cut::solidify_piece_shell);
	bind("pack_surface_parts", hull_cut::pack_surface_parts);
	ret.type = fracture::COLOR;
	bind("shade_verts", hull_cut::shade_verts);
	bind("shade_whole_verts", hull_cut::shade_whole_verts);
	for (void **s : {&parent, &size, &resize}) gd.free_name(s);
}

void deinitialize(void *library, GDExtensionInitializationLevel level) {
	if (level == GDEXTENSION_INITIALIZATION_SCENE) {
#ifndef __EMSCRIPTEN__
		g_pool.shutdown();
#endif
		sim::deinitialize();
		gd.unregister(library, &gd.class_name);
		gd.free_name(&gd.class_name);
	}
}
} // namespace

extern "C" __attribute__((visibility("default"))) GDExtensionBool broadphase_init(
		GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
	api = get_proc;
	*init = {GDEXTENSION_INITIALIZATION_SCENE, library, initialize, deinitialize};
	return true;
}
