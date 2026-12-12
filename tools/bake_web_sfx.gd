## Run after import and before the Web export. The generated bank is disposable.
## godot --headless -s tools/bake_web_sfx.gd
## Add -- --check to verify the existing bank without writing it.
extends SceneTree


func _initialize() -> void:
	call_deferred(&"_run")


func _save_bank() -> Error:
	var clips := {}
	for kind: String in Sfx.ALL_KINDS:
		if Sfx.web_bank_cue(kind):
			clips[kind] = Sfx._streams[kind]
	var err := DirAccess.make_dir_recursive_absolute(Sfx.WEB_BANK.get_base_dir())
	if err != OK:
		return err
	var bank := Resource.new()
	bank.set_meta(&"sounds", clips)
	return ResourceSaver.save(bank, Sfx.WEB_BANK, ResourceSaver.FLAG_COMPRESS)


func _same(a: AudioStreamWAV, b: AudioStreamWAV) -> bool:
	return a != null and b != null and a.data == b.data and a.format == b.format \
		and a.mix_rate == b.mix_rate and a.stereo == b.stereo and a.loop_mode == b.loop_mode \
		and a.loop_begin == b.loop_begin and a.loop_end == b.loop_end


# Exercise both the seeded, synchronous battle path and the ordinary
# menu path that loads UI cues first and warms in short intervals.
func _warm(menu: bool) -> void:
	Sfx._warm_idx = 0
	if menu:
		Sfx._ensure_ui_streams()
		while not Sfx.warm_step():
			pass
	else:
		Sfx._ensure_streams()


func _compare(test_seed: int, save: bool, menu: bool) -> bool:
	# Take the missing-bank fallback as our procedural reference.
	Sfx._streams = Sfx._web_streams("res://web_cache/missing-sfx.res")
	if not Sfx._streams.is_empty():
		printerr("Expected no clips without a bank.")
		return false
	seed(test_seed)
	var start := Time.get_ticks_usec()
	_warm(menu)
	var cold := Time.get_ticks_usec() - start
	var original := Sfx._streams
	var expected := randi()
	if save:
		var err := _save_bank()
		if err != OK:
			printerr("Cannot save ", Sfx.WEB_BANK, " (", error_string(err), ")")
			return false
	seed(test_seed)
	start = Time.get_ticks_usec()
	Sfx._streams = Sfx._web_streams()
	var loaded := Time.get_ticks_usec() - start
	var baked := Sfx._streams.size()
	var pcm := 0
	for kind: String in Sfx.ALL_KINDS:
		if Sfx._streams.has(kind) != Sfx.web_bank_cue(kind):
			printerr("Missing or unexpected Web cue ", kind)
			return false
		if Sfx._streams.has(kind):
			pcm += Sfx._streams[kind].data.size()
	start = Time.get_ticks_usec()
	_warm(menu)
	var remaining := Time.get_ticks_usec() - start
	if randi() != expected:
		printerr("Web audio moved the simulation random sequence for seed ", test_seed)
		return false
	for kind: String in Sfx.ALL_KINDS:
		if not _same(original[kind], Sfx._streams[kind]):
			printerr("Web audio differs for ", kind, " with seed ", test_seed)
			return false
	print("PASS seed %d, %d baked, %d identical, RNG %d, %d PCM bytes" % [
		test_seed, baked, original.size(), expected, pcm])
	print("Cold %.1f ms, load %.1f ms, remaining %.1f ms" % [
		cold / 1000.0, loaded / 1000.0, remaining / 1000.0])
	return true


func _run() -> void:
	var save := not OS.get_cmdline_user_args().has("--check")
	if not _compare(3, save, false) or not _compare(7613, false, true):
		quit(1)
		return
	var file := FileAccess.open(Sfx.WEB_BANK, FileAccess.READ)
	print(Sfx.WEB_BANK, " ", file.get_length(), " bytes")
	quit(0)
