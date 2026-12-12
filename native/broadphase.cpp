// Optional single-precision Godot 4.7 broadphase. No scene objects, writes to the
// input arrays, or changes to the serial pass. See ProjectileManager._scan_range.
#include "gdextension_interface.h"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace {

using Type = GDExtensionVariantType;
constexpr Type I32 = GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY;
constexpr Type F32 = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY;
constexpr Type F64 = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY;
constexpr Type V3 = GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR3_ARRAY;

// Views are valid only for the duration of the call. Guard external arguments
// and computed subscripts so a stale ABI or malformed input returns nil.
struct Invalid {};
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
	GDExtensionInterfacePackedInt32ArrayOperatorIndex write;
	GDExtensionInterfaceVariantConstruct construct;
	GDExtensionInterfaceVariantNewNil nil;
	GDExtensionInterfaceVariantDestroy destroy;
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
	double scalar() { return *static_cast<double *>(next(GDEXTENSION_VARIANT_TYPE_FLOAT)); }
	int count() {
		int64_t n = *static_cast<int64_t *>(next(GDEXTENSION_VARIANT_TYPE_INT));
		if (n < 0 || n > INT32_MAX) throw Invalid{};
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

struct Snapshot {
	View<Vec> pos, prev;
	View<double> radius, move;
	View<Vec> ix, iy, iz, lo, hi;
	View<int> offset, count;
	View<Vec> box_lo, box_hi;

	bool intersects(int j, Vec p0, Vec p1, double step) const {
		Vec center = pos[j];
		double r = radius[j], reach = r + step + move[j];
		if ((p1 - center).squared() > reach * reach) return false;
		Vec a = p0 + (center - prev[j]), ab = p1 - a;
		double d2 = ab.squared();
		Vec closest = a;
		if (d2 >= 1e-9) closest = a + ab * std::clamp((center - a).dot(ab) / d2, 0.0, 1.0);
		if ((center - closest).squared() > r * r) return false;

		// The same union bounds test followed by the individual local boxes.
		auto local = [&](Vec v) { return Vec{ix[j].dot(v), iy[j].dot(v), iz[j].dot(v)}; };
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
enum { TORP = 1, LOST = 2, NEAR = 4, GONE = 8, TRAIL = 16, SHIFT = 5 };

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
		if (unsigned(j) >= (INT32_MAX >> SHIFT)) throw Invalid{};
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
		a.vectors(), a.vectors(), a.vectors(), a.ints(), a.ints(), a.vectors(), a.vectors()};
	Targets targets{a.vectors(), a.vectors(), a.ints(), a.ints(), radius};
	if (a.remaining || !gd.resize || !gd.write || bits > 9 || heads.n != (2 << (3 * bits))) throw Invalid{};
	auto cell = [&](float v) {
		double x = std::floor(v * inv_cell);
		if (!(x >= INT32_MIN && x <= INT32_MAX)) throw Invalid{};
		return int(x) & ((1 << bits) - 1);
	};
	for (int i = 0; i < n; ++i) {
		Vec v = vel[i], p1 = pos[i] + v * (now - start[i]), p0 = p1 - v * dt;
		int flags = targets.flags(aim[i], p0, p1), hit = -1;
		if (unsigned(team[i]) > 1) throw Invalid{};
		int enemy = 1 - team[i];
		double step = steps[i];
		if (step > grid_step) {
			auto list = alive[enemy];
			for (int k = 0; k < list.n; ++k) {
				int j = list[k];
				if (ships.intersects(j, p0, p1, step)) { hit = j; break; }
			}
		} else {
			int key = (enemy << (bits * 3)) | (cell(p1.x) << (bits * 2)) | (cell(p1.y) << bits) | cell(p1.z);
			for (int e = heads[key]; e >= 0; e = links[e]) {
				if (links[e] >= e) throw Invalid{}; // insertion always points to an older link
				int j = bodies[e];
				if (ships.intersects(j, p0, p1, step)) { hit = j; break; }
			}
		}
		if (hit >= 0) flags |= NEAR;
		if (now >= expiry[i]) flags |= GONE;
		if (trail[i] >= 0) flags |= TRAIL;
		if (flags & (TORP | LOST | NEAR | GONE | TRAIL)) out.push_back({i, flags, hit});
	}
}

void call(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	std::vector<Result> out;
	try {
		scan({args, n}, out);
	} catch (...) {
		gd.nil(result);
		return;
	}
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error || out.empty()) return;
	void *packed = gd.data[I32](result);
	int64_t count = 3 * out.size(), status = 0;
	const void *params[] = {&count};
	gd.resize(packed, params, &status, 1);
	int32_t *dest = status ? nullptr : gd.write(packed, 0);
	if (!dest) {
		gd.destroy(result);
		gd.nil(result);
		return;
	}
	for (size_t i = 0; i < out.size(); ++i) {
		dest[i] = out[i].index;
		dest[i + out.size()] = out[i].flags;
		dest[i + 2 * out.size()] = out[i].body;
	}
}

GDExtensionInterfaceGetProcAddress api;
template<class F> F load(const char *name) { return reinterpret_cast<F>(api(name)); }

#include "fracture_surface.h"

void initialize(void *library, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
	auto name = load<GDExtensionInterfaceStringNameNewWithLatin1Chars>("string_name_new_with_latin1_chars");
	void *parent, *method, *size, *resize;
	name(&gd.class_name, "FleetBroadphase", false);
	name(&parent, "RefCounted", false);
	name(&method, "scan", false);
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
	gd.write = load<decltype(gd.write)>("packed_int32_array_operator_index");
	gd.unregister = load<decltype(gd.unregister)>("classdb_unregister_extension_class");
	auto getter = load<GDExtensionInterfaceGetVariantGetInternalPtrFunc>("variant_get_ptr_internal_getter");
	auto builtin = load<GDExtensionInterfaceVariantGetPtrBuiltinMethod>("variant_get_ptr_builtin_method");
	for (Type t : {I32, F32, F64, V3, GDEXTENSION_VARIANT_TYPE_INT, GDEXTENSION_VARIANT_TYPE_FLOAT})
		gd.data[t] = getter(t);
	// Stable Godot ptrcall signature hashes from --dump-extension-api.
	for (Type t : {I32, F32, F64, V3}) gd.size[t] = builtin(t, &size, 3173160232);
	gd.resize = builtin(I32, &resize, 848867239);
	GDExtensionClassCreationInfo6 info{};
	info.is_abstract = info.is_exposed = true;
	info.free_instance_func = [](void *, void *) {};
	load<GDExtensionInterfaceClassdbRegisterExtensionClass6>("classdb_register_extension_class6")(library, &gd.class_name, &parent, &info);
	void *empty = nullptr;
	GDExtensionPropertyInfo ret{I32, &empty, &empty, 0, &empty, 0};
	GDExtensionClassMethodInfo m{};
	m.name = &method;
	m.call_func = call;
	m.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT | GDEXTENSION_METHOD_FLAG_STATIC | GDEXTENSION_METHOD_FLAG_VARARG;
	m.has_return_value = true;
	m.return_value_info = &ret;
	load<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>("classdb_register_extension_class_method")(library, &gd.class_name, &m);
	fracture::install(library, &size, m);
	for (void **s : {&parent, &method, &size, &resize}) gd.free_name(s);
}

void deinitialize(void *library, GDExtensionInitializationLevel level) {
	if (level == GDEXTENSION_INITIALIZATION_SCENE) {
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
