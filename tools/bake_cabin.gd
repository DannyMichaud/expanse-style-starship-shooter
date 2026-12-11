extends SceneTree
## Run with "godot -s tools/bake_cabin.gd" on a graphics device. The
## compact atlas captures the inside of the deck without a per-frame probe.
const SIZE := 512
const DIRS := [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
var stage: SubViewport
var camera: Camera3D
var frame := 0
var atlas := Image.create(3*SIZE, 2*SIZE, false, Image.FORMAT_RGB8)


func _initialize() -> void:
	# The crew types depend on Game and Net. Wait until the project
	# autoloads are available before resolving those scripts in -s mode.
	var deck := load("res://scripts/crew_deck.gd") as GDScript
	stage = SubViewport.new()
	stage.own_world_3d = true
	stage.size = Vector2i(SIZE, SIZE)
	stage.msaa_3d = Viewport.MSAA_4X
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	var chamber: MeshInstance3D = deck.new(Color("c45426"))
	stage.add_child(chamber)
	chamber.station(Vector3.ZERO, false, 1.0, false)
	var wall := MeshInstance3D.new()
	wall.mesh = deck.reflected_wall()
	wall.material_override = chamber.material_override
	wall.rotation.y = PI
	chamber.add_child(wall)
	camera = Camera3D.new()
	camera.set_perspective(90,0.03,30.0)
	camera.position = Vector3(0.0,0.0,-0.54)
	camera.environment = Environment.new()
	var env := camera.environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("11171c")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("93aace")
	env.ambient_light_energy = 0.23
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.35
	env.ssao_enabled = true
	stage.add_child(camera)
	for i in range(-3,4):
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(1.67 if i%2 == 0 else -1.67, i*1.64, -1.47)
		lamp.light_color = Color("b5d9fc") if i%2 else Color("fff2de")
		lamp.omni_range = 4.7
		lamp.light_energy = 8.5
		stage.add_child(lamp)


func _process(_delta: float) -> bool:
	var k := frame / 5
	if k == DIRS.size():
		var path := "res://assets/finishes/deck_radiance.jpg"
		var result := atlas.save_jpg(path, 0.95)
		print("Cabin lighting atlas saved to ", path, " ", error_string(result))
		quit(result)
		return false
	var dir: Vector3 = DIRS[k]
	camera.basis = Basis.looking_at(dir, Vector3.FORWARD if absf(dir.y) > 0.9 else Vector3.UP)
	if frame % 5 == 4:
		var img := stage.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		atlas.blit_rect(img, Rect2i(0,0,SIZE,SIZE), Vector2i(k%3,k/3)*SIZE)
	frame += 1
	return false
