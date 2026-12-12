extends SceneTree
## Rebuild after changing an exterior, on a desktop Vulkan device.
## godot -s tools/bake_hull_visibility.gd -- corvette donnager
## Omit class names to update the fleet. Nothing here runs in the game.
const FOLDER := "res://assets/visibility"
const SIZE := Vector2i(256, 640)
var rd: RenderingDevice
var shader: RID
var pipeline: RID

# Six orthographic projections. Keep the nearest face and its orientation
# together in one atomic write. A second pass integrates the horizon over
# twelve directions, in metres, so a sloping face won't shade itself.
const COMPUTE := """#version 450
layout(local_size_x = 64) in;
layout(set = 0, binding = 0, std430) readonly buffer Vertices { float coord[]; };
layout(set = 0, binding = 1, std430) buffer Depth { uint surface[]; };
layout(set = 0, binding = 2, std430) writeonly buffer Atlas { uint outdata[]; };
layout(push_constant, std430) uniform Params {
	vec4 origin;
	vec4 extent;
	uint triangles;
	int w, h, pass_id;
};

vec3 vertex(uint index) {
	uint k = 3u * index;
	return vec3(coord[k], coord[k+1], coord[k+2]) - origin.xyz;
}

vec3 project(vec3 v, int axis) {
	return axis == 0 ? v.yzx : axis == 1 ? v.xzy : v;
}

float area(vec2 a, vec2 b) { return a.x*b.y - a.y*b.x; }

int address(ivec2 p, int face) {
	return (p.y + (face/3)*h) * (3*w) + p.x + (face%3)*w;
}

void raster(uint id) {
	if (id >= triangles*6u) return;
	int face = int(id/triangles);
	uint start = (id%triangles)*3u;
	vec3 bounds = project(extent.xyz, face%3);
	vec3 a = project(vertex(start), face%3);
	vec3 b = project(vertex(start+1), face%3);
	vec3 c = project(vertex(start+2), face%3);
	vec3 n = cross(b-a, c-a);
	if (abs(n.z) < 1.e-9) return;
	n = normalize(n) * sign(n.z) * (face < 3 ? 1.0 : -1.0);
	uvec2 slope = uvec2(round((n.xy*0.5+0.5)*255.0));
	vec3 scale = vec3(w-4, h-4, 1) / bounds;
	a = a*scale + vec3(2,2,0);
	b = b*scale + vec3(2,2,0);
	c = c*scale + vec3(2,2,0);
	ivec2 lo = max(ivec2(0),ivec2(min(a.xy,min(b.xy,c.xy))));
	ivec2 hi = min(ivec2(w-1,h-1),ivec2(max(a.xy,max(b.xy,c.xy))));
	b -= a;
	c -= a;
	float det = area(b.xy,c.xy);
	if (abs(det)<1.e-6) return;
	for(int y = lo.y; y<=hi.y; y++) {
		for(int x = lo.x; x<=hi.x; x++) {
			vec2 p = vec2(x,y)+0.5 - a.xy;
			float u = area(p, c.xy)/det;
			float v = area(b.xy,p)/det;
			if(min(min(u,v), 1.0-u-v)<-1.e-5) continue;
			float d = a.z + u*b.z + v*c.z;
			if(face>=3) d = 1.0-d;
			uint depth = 1u + uint(round(65534.0*clamp(d,0.0,1.0)));
			atomicMax(surface[address(ivec2(x,y),face)],(depth<<16)|(slope.y<<8)|slope.x);
		}
	}
}

float visibility(int index) {
	uint f = surface[index];
	if (f==0u) return 1.0;
	ivec2 xy = ivec2(index%(3*w),index/(3*w));
	int face = xy.x/w + 3*(xy.y/h);
	ivec2 local = xy%ivec2(w,h);
	vec3 bounds = project(extent.xyz, face%3);
	vec3 pitch = bounds / vec3(w-4, h-4, 65534.0);
	// Tangent of the roof relative to the projection plane.
	vec2 normal = vec2(f&255u,(f>>8)&255u)/127.5 - 1.0;
	float nz = sqrt(max(0.0,1.0-dot(normal,normal)));
	vec3 n = vec3(normal,nz);
	float blocked = 0.0;
	float radius = min(min(bounds.x,bounds.y),bounds.z) * 0.24;
	for (int i=0;i<12;i++) {
		float theta = float(i)*0.523598776;
		vec2 dir = vec2(cos(theta),sin(theta));
		dir = normalize(dir / pitch.xy);
		float horizon = 0.0;
		float step_px = 1.0;
		for (int j=0;j<12;j++) {
			ivec2 delta = ivec2(round(dir*step_px));
			ivec2 p = local + delta;
			if(any(lessThan(p,ivec2(0))) || p.x>=w || p.y>=h) break;
			step_px *= 1.52;
			int other = int(surface[address(p,face)]>>16);
			if (other==0) continue;
			vec3 ray = vec3(delta,other-int(f>>16))*pitch;
			float distance_m = length(ray);
			float projection = dot(ray,n)/distance_m;
			float weight = 1.0 - smoothstep(0.06*radius,radius,distance_m);
			horizon = max(horizon,(projection - 0.018)*weight);
		}
		blocked += horizon;
	}
	return clamp(1.0-1.43*blocked/12.0,0.16,1.0);
}

// Resolve four subpixels per texel. Keep mean depth for rejecting
// projections onto hidden parts on the same sightline.
uint resolve(int id) {
	int p = 2 * (id%(3*w/2)) + 6*w*(id/(3*w/2));
	float access = 0.0;
	float z = 0.0;
	for (int y=0; y<2; y++) for (int x=0; x<2; x++) {
		int i = p + x + y*3*w;
		access += visibility(i);
		z += float(surface[i]>>16)/65535.0;
	}
	return uint(round(access*63.75)) | (uint(round(z*63.75))<<8);
}

void main() {
	uint i=gl_GlobalInvocationID.x;
	if (pass_id==0) raster(i);
	else if (i < uint(6*w*h)/8u) {
		int p = int(i)*2;
		outdata[i] = resolve(p) | (resolve(p+1)<<16);
	}
}
"""


func _initialize() -> void:
	rd = RenderingServer.create_local_rendering_device()
	if not rd:
		push_error("A local Vulkan device is required")
		quit(1)
		return
	var source := RDShaderSource.new()
	source.source_compute = COMPUTE
	var spirv := rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error(spirv.compile_error_compute)
		quit(1)
		return
	shader = rd.shader_create_from_spirv(spirv)
	pipeline = rd.compute_pipeline_create(shader)
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var defs := load("res://scripts/ship_defs.gd")
	var builder := load("res://scripts/ship_builder.gd")
	var requested := OS.get_cmdline_user_args()
	for id in defs.all_ids():
		if requested.is_empty() or requested.has(id):
			var mesh: ArrayMesh = builder.get_geometry(defs.get_def(id)).mesh
			if not _bake(mesh, id):
				push_error("Could not bake " + id)
				quit(1)
				return
	rd.free_rid(pipeline)
	rd.free_rid(shader)
	rd.free()
	quit()


func _bake(mesh: ArrayMesh, id: String) -> bool:
	var faces := mesh.get_faces().to_byte_array()
	var pixels := 6 * SIZE.x * SIZE.y
	var packed := rd.storage_buffer_create(faces.size(), faces)
	var depth := rd.storage_buffer_create(16 * pixels)
	rd.buffer_clear(depth, 0, 16 * pixels)
	var result := rd.storage_buffer_create(2 * pixels)
	var bindings: Array[RDUniform] = []
	for rid: RID in [packed, depth, result]:
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.binding = bindings.size()
		u.add_id(rid)
		bindings.append(u)
	var uniforms := rd.uniform_set_create(bindings, shader, 0)
	var box := mesh.get_aabb()
	var params := PackedVector3Array([box.position]).to_byte_array()
	params.resize(16)
	params.append_array(PackedVector3Array([box.size]).to_byte_array())
	params.resize(32)
	var tris := faces.size() / 36
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, uniforms, 0)
	for pass_id in 2:
		var constants := params.duplicate()
		constants.append_array(PackedInt32Array([tris, 2 * SIZE.x, 2 * SIZE.y, pass_id]).to_byte_array())
		rd.compute_list_set_push_constant(list, constants, constants.size())
		var count := 6 * tris if pass_id == 0 else pixels / 2
		rd.compute_list_dispatch(list, (count + 63) / 64, 1, 1)
		if pass_id == 0:
			rd.compute_list_add_barrier(list)
	rd.compute_list_end()
	rd.submit()
	rd.sync()
	var data := rd.buffer_get_data(result)
	for rid: RID in [uniforms, result, depth, packed]:
		rd.free_rid(rid)
	var image := Image.create_from_data(3 * SIZE.x, 2 * SIZE.y, false, Image.FORMAT_RG8, data)
	image.generate_mipmaps()
	var texture := PortableCompressedTexture2D.new()
	texture.set_keep_compressed_buffer(true)
	texture.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	texture.set_meta(&"triangles", tris)
	texture.set_meta(&"box", box)
	print("Baked ", id, " ", tris, " triangles, map ", hash(data))
	return ResourceSaver.save(texture, FOLDER.path_join(id + ".res")) == OK
