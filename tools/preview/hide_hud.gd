extends SceneTree
## Cover-clip recorder entry for Flip & Burn, run by preview.sh from a scratch
## copy of the project (this folder has .gdignore, so Godot skips it here). The
## Game autoload still parses the usual autotest args and starts the battle; this
## only hides the HUD's CanvasLayer once the battle scene exists, so the clip is
## all 3D view. Settings: preview.conf.

var _hidden: Node = null


func _process(_delta: float) -> bool:
	if _hidden == null or not is_instance_valid(_hidden):
		var hud := root.find_child("Hud", true, false)
		if hud != null and hud.get_parent() is CanvasLayer:
			_hidden = hud.get_parent()
			_hidden.visible = false
	return false
