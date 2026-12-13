// Optional CPU-only packing of a Godot 4.7 single-precision ArrayMesh surface.
// No object, RID, cache or rendering server calls here. The format and byte
// counts are checked by ShipBuilder before publishing anything on the main
// thread. The extension borrows four input arrays only for this call.
namespace fracture {

constexpr Type UV = GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY;
constexpr Type COLOR = GDEXTENSION_VARIANT_TYPE_PACKED_COLOR_ARRAY;
GDExtensionInterfacePackedVector2ArrayOperatorIndexConst uv_at;
GDExtensionInterfacePackedColorArrayOperatorIndexConst color_at;
struct UVPair { float u, v; };
struct Tint { float r, g, b, a; };
static_assert(sizeof(UVPair) == 8 && sizeof(Tint) == 16);

// Godot 4.7 core/math/vector3.cpp and servers/rendering/rendering_server.cpp
// define these octahedral projections and 16-bit quantization rules.
// A generated tangent has positive handedness, encoded in the upper half
// of the second coordinate. The all-ones corner avoids the compressed flag.
uint32_t oct16(Vec v, bool tangent) {
	const float divisor = std::abs(v.x) + std::abs(v.y) + std::abs(v.z);
	if (!(divisor > 0.0f) || !std::isfinite(divisor)) throw Invalid{};
	float u = v.x / divisor, w = v.y / divisor;
	if (v.z < 0.0f) {
		const float x = u;
		u = (1.0f - std::abs(w)) * (x < 0.0f ? -1.0f : 1.0f);
		w = (1.0f - std::abs(x)) * (w < 0.0f ? -1.0f : 1.0f);
	}
	u = (u + 1.0f) * 0.5f;
	w = (w + 1.0f) * 0.5f;
	if (tangent) w = std::max(w, 1.0f / 32767.0f) * 0.5f + 0.5f;
	const uint32_t bits = uint32_t(u * 65535.0f) | (uint32_t(w * 65535.0f) << 16);
	return tangent && bits == 0xffff0000u ? 0xffffffffu : bits;
}

Vec unit(Vec v) {
	const float length = std::sqrt(v.dot(v));
	if (!(length > 0.0f) || !std::isfinite(length)) throw Invalid{};
	return {v.x / length, v.y / length, v.z / length};
}

uint8_t byte(float value) {
	if (!std::isfinite(value)) throw Invalid{};
	return uint8_t(std::clamp(value * 255.0, 0.0, 255.0));
}

void pack(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(I32, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		auto points = a.vectors(), normals = a.vectors();
		auto colors = a.read<Tint>(COLOR, color_at);
		auto uv = a.read<UVPair>(UV, uv_at);
		const int count = points.n;
		if (a.remaining || !gd.resize || !gd.write || !count || count % 3 ||
				normals.n != count || (colors.n && colors.n != count) ||
				(uv.n && uv.n != count)) throw Invalid{};

		// Six float32 bounds, then two 32-bit words per normal/tangent
		// pair and optional interleaved RGBA8 / UV32 attributes.
		const int stride = (colors.n ? 1 : 0) + (uv.n ? 2 : 0);
		const int64_t words = 6 + int64_t(count) * (2 + stride);
		if (words > INT32_MAX / 4) throw Invalid{};
		void *packed = gd.data[I32](result);
		const void *params[] = {&words};
		int64_t status = 0;
		gd.resize(packed, params, &status, 1);
		auto *buffer = status ? nullptr : gd.write(packed, 0);
		if (!buffer) throw Invalid{};
		auto *frame = buffer + 6;
		auto *attr = frame + count * 2;
		Vec lo = points[0], hi = lo;
		for (int i = 0; i < count; ++i) {
			const Vec p = points[i], normal = normals[i];
			if (!std::isfinite(p.x) || !std::isfinite(p.y) || !std::isfinite(p.z)) throw Invalid{};
			lo = {std::min(lo.x, p.x), std::min(lo.y, p.y), std::min(lo.z, p.z)};
			hi = {std::max(hi.x, p.x), std::max(hi.y, p.y), std::max(hi.z, p.z)};
			// Unindexed flat triangles usually share a normal.
			if (i && !std::memcmp(normals.bytes + i * sizeof(Vec), normals.bytes + (i-1) * sizeof(Vec), sizeof(Vec))) {
				frame[0] = frame[-2];
				frame[1] = frame[-1];
			} else {
				const Vec v = unit(normal);
				// Match the fallback tangent used for unindexed triangles
				// without authored tangents: (z,-x,y) crossed with v.
				const Vec tangent{
					-normal.x * v.z - normal.y * v.y,
					normal.y * v.x - normal.z * v.z,
					normal.z * v.y + normal.x * v.x};
				frame[0] = oct16(normal, false);
				// A bevel normal parallel to the helper axis produces a
				// zero tangent. The engine encodes it as (0, 0x8000).
				frame[1] = tangent.dot(tangent) == 0.0f ? INT32_MIN : int32_t(oct16(unit(tangent), true));
			}
			frame += 2;
			if (colors.n) {
				const Tint c = colors[i];
				const uint8_t rgba[] = {byte(c.r), byte(c.g), byte(c.b), byte(c.a)};
				std::memcpy(attr++, rgba, 4);
			}
			if (uv.n) {
				const UVPair pair = uv[i];
				if (!std::isfinite(pair.u) || !std::isfinite(pair.v)) throw Invalid{};
				std::memcpy(attr, &pair, 8);
				attr += 2;
			}
		}
		const Vec size = hi - lo;
		std::memcpy(buffer, &lo, sizeof(lo));
		std::memcpy(buffer + 3, &size, sizeof(size));
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

GDExtensionPtrBuiltInMethod resize_uv;
GDExtensionInterfacePackedVector2ArrayOperatorIndex write_uv;

// Retain the first point index as the key for each distinct position.
// Equality includes signed zero. The indices need not be consecutive.
bool equal(Vec a, Vec b) {
	return a.x == b.x && a.y == b.y && a.z == b.z;
}

uint32_t bits(float x) {
	if (!std::isfinite(x)) throw Invalid{};
	uint32_t value;
	std::memcpy(&value, &x, sizeof(value));
	return x == 0 ? 0 : value;
}

uint32_t mix(uint32_t x) {
	x ^= x >> 16;
	x *= 0x7feb352du;
	x ^= x >> 15;
	x *= 0x846ca68bu;
	return x ^ (x >> 16);
}

struct Edge { int from = -1, to = -1, opposite = -1; };

void edge_profile(void *, void *, const GDExtensionConstVariantPtr *args, int64_t n,
		void *result, GDExtensionCallError *err) {
	*err = {};
	gd.construct(UV, result, nullptr, 0, err);
	if (err->error) return;
	try {
		Arguments a{args, n};
		const auto points = a.vectors(), normals = a.vectors();
		const int hardware = a.count(), count = points.n;
		if (a.remaining || !resize_uv || !write_uv || !gd.data[UV] || hardware > 1 ||
				count % 3 || normals.n != count || count > (1 << 20)) throw Invalid{};
		if (!count) return;

		// A triangle adds at most three points and three edge slots. Bound
		// the load, including consumed edges, without per-edge allocation.
		uint32_t slots = 8;
		while (slots < uint32_t(count) * 3 / 2) slots *= 2;
		const uint32_t mask = slots - 1;
		std::vector<int> vertices(slots, -1);
		std::vector<Edge> waiting(slots);
		std::vector<uint16_t> folds(count / 3);
		auto vertex = [&](int i) {
			const Vec p = points[i];
			uint32_t h = mix(bits(p.x) * 73856093u ^ bits(p.y) * 19349663u ^ bits(p.z) * 83492791u) & mask;
			while (vertices[h] != -1 && !equal(points[vertices[h]], p)) h = (h + 1) & mask;
			if (vertices[h] == -1) vertices[h] = i;
			return vertices[h];
		};
		for (int i = 0; i < count; i += 3) {
			const Vec normal = normals[i];
			if (!equal(normal, normals[i + 1]) || !equal(normal, normals[i + 2])) continue;
			if (hardware && (points[i] - points[i + 1]).squared() < 0.01 &&
					(points[i] - points[i + 2]).squared() < 0.01) continue;
			const int v[] = {vertex(i), vertex(i + 1), vertex(i + 2)};
			for (int k = 0; k < 3; ++k) {
				const int b = v[(k + 1) % 3], c = v[(k + 2) % 3];
				// Both directions share a slot. A repeated direction overwrites
				// its predecessor, while a reversed edge consumes it even if flat.
				uint32_t h = mix(std::min(b, c) * 73856093u ^ std::max(b, c) * 19349663u) & mask;
				while (waiting[h].from != -1 &&
						!(waiting[h].from == b && waiting[h].to == c) &&
						!(waiting[h].from == c && waiting[h].to == b)) h = (h + 1) & mask;
				Edge &edge = waiting[h];
				if (edge.opposite < 0 || edge.from != c || edge.to != b) {
					edge = {b, c, i + k};
					continue;
				}
				const int j = edge.opposite;
				edge.opposite = -1;
				const double cosine = normal.dot(normals[j]);
				if (cosine < 0.986 && cosine > -0.84 && (points[j] - points[i + k]).dot(normal) < -0.0001) {
					const int slope = std::min(15, int(std::round(15.0 * std::sqrt((1.0 - cosine) / (1.0 + cosine)))));
					folds[i / 3] |= slope << (k * 4);
					folds[j / 3] |= slope << ((j % 3) * 4);
				}
			}
		}

		void *packed = gd.data[UV](result);
		const int64_t size = count;
		const void *params[] = {&size};
		int64_t status = 0;
		resize_uv(packed, params, &status, 1);
		auto *buffer = status ? nullptr : static_cast<unsigned char *>(write_uv(packed, 0));
		if (!buffer) throw Invalid{};
		std::memset(buffer, 0, count * sizeof(UVPair));
		for (int i = 0; i < count; i += 3) {
			if (!folds[i / 3]) continue;
			const Vec ab = points[i + 1] - points[i], ac = points[i + 2] - points[i];
			const Vec cross{ab.y * ac.z - ab.z * ac.y, ab.z * ac.x - ab.x * ac.z, ab.x * ac.y - ab.y * ac.x};
			// Vector3.length rounds to float32 before scalar GDScript math.
			const double area = std::sqrt(cross.dot(cross));
			const float code = float(folds[i / 3] + 2 * hardware);
			auto make_uv = [&](Vec side) {
				const double length = std::sqrt(side.dot(side));
				return UVPair{float(area / std::max(length, 0.00001)), code};
			};
			const UVPair triangle[] = {make_uv(ac - ab), make_uv(ac), make_uv(ab)};
			std::memcpy(buffer + sizeof(UVPair) * i, triangle, sizeof(triangle));
		}
	} catch (...) {
		gd.destroy(result);
		gd.nil(result);
	}
}

void initialize(void *size, void *resize) {
	auto getter = load<GDExtensionInterfaceGetVariantGetInternalPtrFunc>("variant_get_ptr_internal_getter");
	auto builtin = load<GDExtensionInterfaceVariantGetPtrBuiltinMethod>("variant_get_ptr_builtin_method");
	for (Type t : {UV, COLOR}) {
		gd.data[t] = getter(t);
		gd.size[t] = builtin(t, size, 3173160232);
	}
	resize_uv = builtin(UV, resize, 848867239);
	write_uv = load<decltype(write_uv)>("packed_vector2_array_operator_index");
	uv_at = load<decltype(uv_at)>("packed_vector2_array_operator_index_const");
	color_at = load<decltype(color_at)>("packed_color_array_operator_index_const");
}
} // namespace fracture
