extends Node
# Drives the real game shell through loader, opening screen and menu with synthetic input, checks
# that each step does what it should, and saves a picture of each.
#   godot --path game --resolution 1280x720 res://tests/ui_shots.tscn -- <out_dir> [WxH] [quick]

var out := ""
var main: Node
var fails := 0


func _ready() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	Settings.persist = false
	for a in OS.get_cmdline_user_args():
		var wh := a.split("x")
		if wh.size() == 2 and wh[0].is_valid_int() and wh[1].is_valid_int():
			# the player's own window mode has already been applied: force the size under test
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			await get_tree().process_frame
			DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
			DisplayServer.window_set_position(Vector2i.ZERO)
	main = load("res://scenes/boot.tscn").instantiate()
	add_child.call_deferred(main)
	await get_tree().create_timer(0.35).timeout
	var tries := 0
	while main.stage == null or main.stage.progress < 0.2 and tries < 200:
		tries += 1
		await get_tree().process_frame
	await _shot("1_loader")
	while main.current_screen != "title":
		await get_tree().process_frame
		if main.stage.figures[-1].pose == "benny_hop" and not FileAccess.file_exists(out + "/2_poke.png"):
			await _wait(0.1)
			await _shot("2_poke")
	await _wait(1.0)
	await _shot("3_opening")
	print("window %s, layout %s" % [DisplayServer.window_get_size(), main.stage.size])
	_check("opening shown", main.current_screen == "title" and main.screen_root == null)
	_key(KEY_SPACE)
	await _wait(0.45)
	await _shot("4_set_off")
	_check("one key does not skip the menu", main.current_screen in ["title", "main"])
	await _wait(1.6)
	_check("menu after any key", main.current_screen == "main" and main.stage.menu_t == 1.0)
	_check("first item has focus", _focus() == "Play online")
	await _shot("5_menu_online")
	if "quick" in OS.get_cmdline_user_args():
		_done()
		return
	for i in 5:
		_key(KEY_DOWN)
		await _wait(0.45)
		await _shot("6_menu_%d" % (i + 1))
	_check("down reaches the last item", _focus() == "How to play")
	_key(KEY_DOWN)
	await _wait(0.4)
	_check("down goes to the floor row", _focus() == "Settings")
	await _shot("7_menu_settings_focus")
	_key(KEY_DOWN)
	await _wait(0.3)
	_check("wraps to the top", _focus() == "Play online")
	_check("3D is off behind the menu", get_viewport().disable_3d)
	# mouse: hover, then click
	var b: Button = main.stage._buttons[3]
	var at := b.get_global_transform_with_canvas() * (b.size * Vector2(0.3, 0.5))
	_mouse(at, false)
	await _wait(0.4)
	_check("hover moves the finger", _focus() == "Training")
	_mouse(at, true)
	await _wait(0.16)
	await _shot("8_press")
	await _wait(0.8)
	_check("click opens Training", main.current_screen == "training" and not main.stage.visible)
	_check("3D is back on", not get_viewport().disable_3d)
	await _shot("9_training")
	for n in ["online", "create", "join", "character", "howto", "credits"]:
		main.show_screen(n)
		await _wait(0.5)
		await _shot("sub_" + n)
	main.show_screen("main")
	await _wait(0.5)
	main.open_settings()
	await _wait(0.4)
	await _shot("sub_settings")
	main.close_settings()
	await _wait(0.4)
	await _shot("back_in_menu")
	_check("back in the menu", main.screen_root.visible and main.stage.visible)
	_done()


func _done() -> void:
	print("UI_TEST %s (%d failed)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(fails)


func _check(what: String, ok: bool) -> void:
	print("  [%s] %s" % ["PASS" if ok else "FAIL", what])
	fails += 0 if ok else 1


func _focus() -> String:
	var f := get_viewport().gui_get_focus_owner()
	return (f as Button).text if f is Button else ""


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)


func _mouse(p: Vector2, click: bool) -> void:
	var win := get_viewport().get_screen_transform() * p
	var m := InputEventMouseMotion.new()
	m.position = win
	m.global_position = win
	Input.parse_input_event(m)
	if click:
		for down in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.position = win
			e.global_position = win
			e.pressed = down
			Input.parse_input_event(e)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [out, name], 0.9)
