extends Node3D
# Pictures of the swelling: every character at every size, standing and moving.
#   godot --path game res://tests/swell_shots.tscn -- <out_dir> [character ...]

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	var ids: Array = CharacterDB.ORDER if args.size() < 2 else Array(args.slice(1))
	DirAccess.make_dir_recursive_absolute(out)
	Settings.persist = false
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	await get_tree().process_frame
	DisplayServer.window_set_size(Vector2i(1600, 900))
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.36, 0.5, 0.62)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.86, 1.0)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 40, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.4
	add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 30
	add_child(cam)
	cam.make_current()
	# sizes side by side
	for id in ids:
		await _row(cam, out + "/size_" + id, [[id, "idle", 0], [id, "idle", 1], [id, "idle", 2], [id, "idle", 3], [id, "idle", 4]])
		await _row(cam, out + "/move_" + id, [[id, "walk", 4], [id, "sprint", 4], [id, "crouch_walk", 4], [id, "poke", 4], [id, "surprised_jump", 4]])
	get_tree().quit()


func _row(cam: Camera3D, file: String, cast: Array) -> void:
	var all := []
	for i in cast.size():
		var v := CharacterVisual.new()
		add_child(v)
		v.build(cast[i][0], CharacterDB.colors_for(cast[i][0], {}), false)
		v.position.x = (i - 2) * 1.25
		v.play(cast[i][1], 0.0)
		v.swell_target = cast[i][2] / 4.0
		all.append(v)
	await get_tree().create_timer(1.0).timeout
	var sheet: Image = null
	# from behind, and from the side
	for k in 2:
		for v in all:
			v.rotation.y = [0.35, PI * 0.5][k]
		cam.look_at_from_position(Vector3(0, 1.3, 7.6), Vector3(0, 0.95, 0))
		await get_tree().create_timer(0.35).timeout
		await RenderingServer.frame_post_draw
		var im := get_viewport().get_texture().get_image()
		im.convert(Image.FORMAT_RGB8)
		if sheet == null:
			sheet = Image.create(im.get_width(), int(im.get_height() * 1.0), false, Image.FORMAT_RGB8)
		var hh := im.get_height() / 2
		sheet.blit_rect(im, Rect2i(0, hh / 2 - 10, im.get_width(), hh), Vector2i(0, k * hh))
	sheet.save_jpg(file + ".jpg", 0.9)
	for v in all:
		v.queue_free()
	await get_tree().process_frame
