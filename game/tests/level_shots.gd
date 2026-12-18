extends Node
# Renders QC screenshots of the level from the authored camera markers, optionally under a given
# graphics preset, and measures the steady frame time per camera.
# godot --path game --resolution 1600x900 res://tests/level_shots.tscn -- <out_dir> [preset=low|medium|high|ultra] [perf] [shot names...]

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else "C:/Users/ASUS/CheekyChase/_work/previews/level"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var only: Array = []
	var preset := ""
	var perf := false
	for a in args.slice(1):
		if a.begins_with("preset="):
			preset = a.trim_prefix("preset=")
		elif a == "perf":
			perf = true
		else:
			only.append(a)
	if preset != "":
		Settings.apply_preset_values(preset)
	if perf:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	await get_tree().process_frame
	var level := Level.new()
	get_tree().root.add_child(level)
	var t0 := Time.get_ticks_msec()
	level.build(false)
	await level.built
	print("level built in ", Time.get_ticks_msec() - t0, " ms; spawns=", level.spawn_points.size(), " pickups=", level.pickup_spots.size(),
		" doors=", level.doors.size(), " lights=", level.interior_lights.size(), " props=", level.props.size(), " cams=", level.camera_shots.keys())
	print("unknown materials: ", ArenaMaterials.unknown.keys())
	print("renderer=", RenderingServer.get_current_rendering_method(), " preset=", Settings.get_value("graphics", "preset", "?"),
		" gpu=", RenderingServer.get_video_adapter_name())
	var cam := Camera3D.new()
	cam.fov = 70
	cam.far = 600
	get_tree().root.add_child(cam)
	cam.make_current()
	for f in 30:
		await get_tree().process_frame
	var worst := 0.0
	for name in level.camera_shots.keys():
		if only.size() > 0 and not (name in only):
			continue
		cam.global_transform = level.camera_shots[name]
		for f in 12:
			await get_tree().process_frame
		var suffix := ("_" + preset) if preset != "" else ""
		var img := get_tree().root.get_texture().get_image()
		img.save_png("%s/%s%s.png" % [out_dir, name, suffix])
		if perf:
			# steady-state: skip shader warm-up, then average 120 frames
			for f in 30:
				await get_tree().process_frame
			var s := Time.get_ticks_usec()
			for f in 120:
				await get_tree().process_frame
			var ms := (Time.get_ticks_usec() - s) / 120.0 / 1000.0
			worst = maxf(worst, ms)
			print("perf %-9s %.2f ms  (%.0f fps)" % [name, ms, 1000.0 / ms])
		else:
			print("shot ", name)
	if perf:
		print("PERF worst %.2f ms (%.0f fps)" % [worst, 1000.0 / worst])
	get_tree().quit()
