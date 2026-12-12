## Rebuild with godot --headless -s tools/bake_mechanical_loop.gd
## Append -- --check to verify the samples without touching the file.
extends SceneTree


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var sound := load("res://scripts/sfx.gd")
	var target: String = sound.MECHANICAL_LOOP
	var mix: AudioStreamWAV = sound._gen_pdc_loop()
	if not OS.get_cmdline_user_args().has("--check"):
		var err := ResourceSaver.save(mix, target, ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			printerr("Could not bake ", target, " (", error_string(err), ")")
			quit(1)
			return
	var stored := ResourceLoader.load(target, "AudioStreamWAV", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
	if stored == null or stored.data != mix.data or stored.mix_rate != mix.mix_rate \
			or stored.format != mix.format or stored.stereo != mix.stereo or stored.loop_mode != mix.loop_mode \
			or stored.loop_begin != mix.loop_begin or stored.loop_end != mix.loop_end:
		printerr("Rebuild ", target, " to match the current mix.")
		quit(1)
		return
	print("PASS ", stored.data.size(), " bytes of identical PCM and matching playback settings")
	quit(0)
