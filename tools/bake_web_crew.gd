extends SceneTree
## Run before the web export with godot --headless -s tools/bake_web_crew.gd.
## Bake only shared meshes. Materials and joints still belong to each wearer.

func _initialize() -> void:
	call_deferred(&"_run")


func _save(path: String, resource: Resource) -> bool:
	var err := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		printerr("Could not bake ", path, " (", error_string(err), ")")
		return false
	print("Baked ", path, " (", FileAccess.open(path, FileAccess.READ).get_length(), " bytes)")
	return true


func _run() -> void:
	quit(0 if _bake() else 1)


func _bake() -> bool:
	var deck := load("res://scripts/crew_deck.gd")
	var rig := load("res://scripts/crew_rig.gd")
	var err := DirAccess.make_dir_recursive_absolute(deck.WEB_DECK.get_base_dir())
	if err != OK:
		printerr("Could not create crew cache (", error_string(err), ")")
		return false
	var chamber: MeshInstance3D = deck.new(Color.WHITE)
	var bays := Resource.new()
	bays.set_meta(&"room", deck._room)
	bays.set_meta(&"plating", deck._plating)
	bays.set_meta(&"glazing", deck._glazing)
	bays.set_meta(&"life_support", deck._life_support)
	bays.set_meta(&"shaft", deck._shaft)
	bays.set_meta(&"stand", deck._stand)
	bays.set_meta(&"stores", deck._stores)
	bays.set_meta(&"bridge_stores", deck._bridge_stores)
	chamber.free()
	var plant := Resource.new()
	plant.set_meta(&"engineering", deck._plant())
	plant.set_meta(&"stores", deck._plant_stores)
	for role in rig.STRIPE:
		var wearer: MultiMeshInstance3D = rig.new(role, 0, "MCRN")
		wearer.set_closeup(true)
		wearer.free()
	var suits := Resource.new()
	suits.set_meta(&"pattern", rig.Garment._pattern)
	suits.set_meta(&"palms", rig.Glove._palms)
	suits.set_meta(&"panels", rig.SuitPanel._kits)
	suits.set_meta(&"helmets", rig.Helmet._models)
	return _save(deck.WEB_DECK, bays) and _save(deck.WEB_BRIDGE, deck._ops()) \
			and _save(deck.WEB_PLANT, plant) and _save(rig.WEB_SUITS, suits)
