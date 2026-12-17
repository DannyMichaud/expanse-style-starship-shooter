extends SceneTree
## Measure edge spread in an isolated viewport with the battle compositor.
## Run with Forward+, --fixed-fps 60 and --audio-driver Dummy.

var vp: SubViewport
var subject: MeshInstance3D
var cam: Camera3D
var frame := 0
var widths := {}


func _initialize() -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus" or RenderingServer.get_rendering_device() == null:
		push_error("The lens regression needs a Forward+ display")
		quit(1)
		return
	vp = SubViewport.new()
	vp.size = Vector2i(640, 360)
	vp.world_3d = World3D.new()
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	vp.world_3d.environment = env
	var lens := preload("res://scripts/orbital_lens.gd").new(Vector3(1.0, 0.0, 0.15))
	var optics := Compositor.new()
	optics.compositor_effects = [lens]
	cam = Camera3D.new()
	cam.compositor = optics
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 3.6
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	vp.add_child(cam)
	subject = MeshInstance3D.new()
	var marker := QuadMesh.new()
	marker.size = Vector2(3.0, 1.0)
	subject.mesh = marker
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Keep both sides of the test edge on the same moving surface.
	# The shutter rejects a stationary background beyond a silhouette.
	var stripe := Image.create(300, 100, false, Image.FORMAT_RGB8)
	stripe.fill(Color.BLACK)
	stripe.fill_rect(Rect2i(100, 0, 100, 100), Color.WHITE)
	paint.albedo_texture = ImageTexture.create_from_image(stripe)
	paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	subject.material_override = paint
	subject.position = Vector3(-0.35, 0.0, -3)
	subject.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	vp.add_child(subject)
	var hud := ColorRect.new()
	hud.size = Vector2(16, 16)
	vp.add_child(hud)


func _sample(phase: String) -> bool:
	var img := vp.get_texture().get_image()
	var mid := img.get_height() >> 1
	var peak := img.get_pixel(img.get_width() >> 1, mid).r
	var spread := 0
	for x in img.get_width():
		var light := img.get_pixel(x, mid).r
		if light > 0.12 * peak and light < 0.88 * peak:
			spread += 1
	print(phase, " edge pixels ", spread, " peak ", peak)
	widths[phase] = spread
	return peak > 0.76 and img.get_pixel(7, 7).r > 0.99 and img.get_pixel(0, mid).r < 0.01


# The same unlit material on both sides of a 2 cm step isolates
# contact shading from sun, environment and albedo differences.
func _step_fixture() -> void:
	vp.size = Vector2i(640, 360)
	cam.position.x = 0.0
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = rad_to_deg(2.0 * atan(1.8 / 3.0))
	subject.position.x = 0.0
	var lip := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.4, 0.6)
	lip.mesh = quad
	var paint := subject.material_override.duplicate() as StandardMaterial3D
	paint.albedo_texture = null
	lip.material_override = paint
	lip.position = Vector3(0.0, 0.0, -2.98)
	vp.add_child(lip)


func _process(_dt: float) -> bool:
	frame += 1
	var ok := true
	match frame:
		8:
			ok = _sample("still")
			subject.position.x = 0.0
		9:
			ok = _sample("moving") and widths.moving >= widths.still + 2
		11:
			ok = _sample("settled") and widths.settled == widths.still
			cam.position.x = 500
			subject.position.x = 500.35
		12:
			ok = _sample("cut") and widths.cut <= widths.still + 1
			vp.size = Vector2i(537, 295)
			subject.position.x = 500
		17:
			ok = _sample("resized") and widths.resized <= widths.still + 2
			_step_fixture()
		23:
			var img := vp.get_texture().get_image()
			var contact := img.get_pixel(299,180).r
			var open := img.get_pixel(282,180).r
			var raised := img.get_pixel(330,180).r
			# Compare equal distances from the two edges. Cavity shading
			# should be symmetric, but only the left side is out of the sun.
			var shaded := img.get_pixel(296,180).r
			var lit := img.get_pixel(343,180).r
			print("Step contact ",contact," open ",open," raised ",raised," shaded ",shaded," lit ",lit)
			ok = open - contact > 0.04 and absf(raised - open) < 0.03 and lit - shaded > 0.04
			# Reproduce a below-black channel beside a faint blue return
			# on a torn edge. It must not amplify the blue into a flare.
			var test := ShaderMaterial.new()
			test.shader = Shader.new()
			test.shader.code = """
				shader_type spatial;
				render_mode unshaded;
				void fragment() { ALBEDO = vec3(0.0, -0.01, 0.01); }
			"""
			subject.material_override = test
		28:
			var edge := vp.get_texture().get_image().get_pixel(240, 180)
			print("Dim edge ", edge)
			ok = edge.b > 0.08 and edge.b < 0.45 and edge.g < 0.02
			if ok:
				print("Shutter, stationary edges, cut, HUD, resize, contact and dim edges passed.")
				quit()
	if not ok:
		push_error("Lens regression at frame %s" % frame)
		quit(1)
	return false
