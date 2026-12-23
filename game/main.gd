extends Node
## Application shell: loads the arena once (it doubles as the animated menu backdrop), routes
## between menu screens, lobby and matches, and runs the dedicated (browser-reachable) server mode.

var MENU_SHOTS: Array = ["menu"]

var level: Level
var ui_layer: CanvasLayer
var screen_root: Control
var current_screen := ""
var match_node: Match
var hud: HUD
var menu_cam: Camera3D
var preview: CharacterVisual
var _preview_pos := Vector3.ZERO
var _preview_yaw := 0.0
var _shot_i := 0
var _shot_t := 0.0
var _shot_from: Transform3D
var _fade: ColorRect
var stage: TitleStage            # loader, opening screen and main menu
var _stage_idle := 0.0
var _toast: Label
var _settings_layer: CanvasLayer
var _capture_action := ""
var _capture_button: Button
var _practice_autostart := false
var _pending_screen_after_match := "lobby"
var autopilot := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--server" in args or OS.has_feature("dedicated_server") or DisplayServer.get_name() == "headless" and "--server" in OS.get_cmdline_args():
		_run_server(args)
		return
	get_tree().root.theme = UIKit.build_theme()
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	_build_loading()
	Game.room_updated.connect(_on_room_updated)
	Game.match_started.connect(_on_match_started)
	Game.phase_changed.connect(_on_phase_changed)
	Game.left_room.connect(_on_left_room)
	Game.error.connect(func(t): toast(t, UIKit.RED))
	Net.connection_failed.connect(func(r):
		toast(r, UIKit.RED)
		if match_node == null:
			show_screen("main"))
	Audio.play_music("menu")
	await get_tree().process_frame
	await get_tree().process_frame
	stage.set_progress(0.05)
	await get_tree().process_frame
	level = Level.new()
	level.name = "Level"
	add_child(level)
	level.build(true)
	stage.set_progress(0.12)
	await level.built
	stage.set_progress(0.15)
	Audio.play_ambience(true)
	menu_cam = Camera3D.new()
	menu_cam.far = 500
	menu_cam.fov = 62
	add_child(menu_cam)
	menu_cam.global_transform = level.camera_shots.get("menu", Transform3D())
	_shot_from = menu_cam.global_transform
	menu_cam.make_current()
	_setup_preview()
	apply_graphics()
	MENU_SHOTS = ["menu"] + level.camera_shots.keys().filter(func(k): return k != "menu")
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		await WarmUp.run([level, preview], func(p): stage.set_progress(0.15 + 0.77 * p))
		await WarmUp.effects(menu_cam, func(p): stage.set_progress(0.92 + 0.08 * p))
	await stage.finish_loading()
	stage.start_pressed.connect(func(): show_screen("main"))
	# the opening screen, unless the player (or a test) is already on the way to somewhere
	var direct := Net.web_query().has("room") or Array(args).any(func(a): return a.begins_with("--autotest") or a.begins_with("--join="))
	if direct:
		stage.to_menu(true)
		show_screen("main")
	else:
		show_screen("title")
	# browser invite link: https://host/?room=ABCD (optionally &server=wss://...)
	var q := Net.web_query()
	if q.has("room"):
		set_meta("pending_code", str(q.room).to_upper())
		if q.has("server"):
			set_meta("pending_server", str(q.server))
		show_screen("join")
	for a in args:
		if a.begins_with("--autotest"):
			var t: Node = load("res://tests/autoplay.gd").new()
			t.name = "AutoTest"
			add_child(t)
			t.call("begin", self, args)
		elif a.begins_with("--join="):
			var inv := Net.parse_invite(a.substr(7))
			if inv.has("code"):
				join_room(str(inv.get("url", online_server_url())), str(inv.code))


# ================================================================ dedicated server

func _run_server(args: Array) -> void:
	var port := Net.DEFAULT_PORT
	var tls_key := OS.get_environment("CHEEKY_TLS_KEY")
	var tls_cert := OS.get_environment("CHEEKY_TLS_CERT")
	for a in args:
		if a.begins_with("--port="):
			port = int(a.substr(7))
		elif a.begins_with("--tls-key="):
			tls_key = a.substr(10)
		elif a.begins_with("--tls-cert="):
			tls_cert = a.substr(11)
	var env_port := OS.get_environment("CHEEKY_PORT")
	if env_port != "":
		port = int(env_port)
	var err := Net.start_dedicated(port, tls_key, tls_cert)
	if err != "":
		printerr("[server] ", err)
		get_tree().quit(1)
		return
	var how := "wss (TLS)" if tls_key != "" else "plain ws - put a TLS reverse proxy in front for https pages"
	print("[server] Cheeky Chase dedicated server: WebSocket on TCP %d, %s, protocol %d" % [port, how, RoomServer.PROTOCOL])
	var t := Timer.new()
	t.wait_time = 30.0
	t.autostart = true
	t.timeout.connect(func():
		var s: RoomServer = Net.server
		if s:
			print("[server] rooms=%d peers=%d" % [s.rooms.size(), s.peers.size()]))
	add_child(t)


# ================================================================ loading / backdrop

func _build_loading() -> void:
	stage = TitleStage.new()
	ui_layer.add_child(stage)
	stage.set_progress(0.0)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	var fl := CanvasLayer.new()
	fl.layer = 4
	add_child(fl)
	fl.add_child(_fade)
	_toast = UIKit.label("", 22, UIKit.PAPER, UIKit.font("Barlow-Bold"), HORIZONTAL_ALIGNMENT_CENTER)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.offset_left = -600
	_toast.offset_right = 600
	_toast.offset_top = -140
	_toast.offset_bottom = -100
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_toast.modulate.a = 0
	var tl2 := CanvasLayer.new()
	tl2.layer = 50
	add_child(tl2)
	tl2.add_child(_toast)


func _setup_preview() -> void:
	var t: Transform3D = level.camera_shots.get("menu", Transform3D())
	var fwd := -t.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var right := t.basis.x
	right.y = 0
	right = right.normalized()
	var p := t.origin + fwd * 4.2 + right * 1.3
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p - Vector3.UP * 10.0, 1)
	var hit := get_viewport().get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		p = hit.position
	_preview_pos = p
	var to_cam := t.origin - p
	_preview_yaw = atan2(-to_cam.x, -to_cam.z) + 0.35
	preview_character(str(Settings.data.profile.character))


func preview_character(id: String) -> void:
	if preview:
		preview.queue_free()
	preview = CharacterVisual.new()
	add_child(preview)
	preview.build(id, CharacterDB.colors_for(id, Settings.character_colors(id)), false)
	preview.global_position = _preview_pos
	preview.rotation.y = _preview_yaw
	preview.play(["idle", "fold_arms", "idle_talk"][randi() % 3], 0.0)
	preview.visible = match_node == null


func _process(dt: float) -> void:
	# the opening and the main menu cover the arena completely: stop drawing it behind them
	_stage_idle = _stage_idle + dt if stage and stage.visible and current_screen in ["title", "main"] and match_node == null else 0.0
	get_viewport().disable_3d = _stage_idle > 1.5
	if menu_cam == null or match_node != null:
		return
	if current_screen == "character":
		var fwd := Vector3(-sin(_preview_yaw), 0, -cos(_preview_yaw))
		var right := fwd.cross(Vector3.UP)
		var cam_pos := _preview_pos + fwd * 2.9 + Vector3.UP * 1.35 + right * 0.9
		var tgt := Transform3D(Basis(), cam_pos).looking_at(_preview_pos + Vector3.UP * 0.95 + right * 0.9, Vector3.UP)
		menu_cam.global_transform = menu_cam.global_transform.interpolate_with(tgt, 1.0 - exp(-dt * 4.0))
		preview.rotation.y += dt * 0.35
		return
	_shot_t += dt
	var shot_len := 11.0
	var name: String = MENU_SHOTS[_shot_i % MENU_SHOTS.size()] if current_screen != "main" else "menu"
	if current_screen == "main":
		name = MENU_SHOTS[_shot_i % MENU_SHOTS.size()] if _shot_i > 0 else "menu"
	var base: Transform3D = level.camera_shots.get(name, _shot_from)
	# slow dolly + drift
	var k := _shot_t / shot_len
	var drift := base.basis.x * (k - 0.5) * 1.6 + (-base.basis.z) * k * 1.2
	menu_cam.global_transform = Transform3D(base.basis.rotated(Vector3.UP, (k - 0.5) * 0.06), base.origin + drift)
	if _shot_t > shot_len - 0.6 and _fade.color.a == 0.0:
		create_tween().tween_property(_fade, "color:a", 1.0, 0.6)
	if _shot_t >= shot_len:
		_shot_t = 0.0
		_shot_i += 1
		create_tween().tween_property(_fade, "color:a", 0.0, 0.8)
	if preview:
		preview.visible = name == "menu"


# ================================================================ screens

func show_screen(name: String) -> void:
	if screen_root:
		screen_root.queue_free()
		screen_root = null
	var prev := current_screen
	current_screen = name
	stage.visible = name in ["title", "main"]
	if stage.visible:
		ui_layer.move_child(stage, 0)
	if name == "":
		return
	match name:
		"title": stage.open()
		"main":
			stage.to_menu(prev != "title")
			screen_root = stage.build_menu(self)
		"online": screen_root = Screens.online(self)
		"create": screen_root = Screens.create(self)
		"join": screen_root = Screens.join(self)
		"training": screen_root = Screens.training(self)
		"lobby": screen_root = Screens.lobby(self)
		"character": screen_root = Screens.character(self)
		"howto": screen_root = Screens.howto(self)
		"credits": screen_root = Screens.credits(self)
	if screen_root:
		ui_layer.add_child(screen_root)
		if prev != name:
			UIKit.pop_in(screen_root)
			Audio.ui("ui_open")
	if name in ["main", "online", "create", "join", "training", "character", "howto", "credits"] and prev in ["lobby", ""] or name == "lobby" and prev != "lobby":
		Audio.play_music("lobby" if name == "lobby" else "menu")
	if name == "main" and prev != "main":
		_shot_i = 0
		_shot_t = 0.0
		_fade.color.a = 0.0


func toast(text: String, color := UIKit.PAPER) -> void:
	if _toast == null:
		print("[toast] ", text)
		return
	_toast.text = text
	_toast.add_theme_color_override("font_color", color)
	_toast.modulate.a = 1.0
	var tw := _toast.create_tween()
	tw.tween_interval(3.2)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.5)
	if color == UIKit.RED:
		Audio.ui("ui_error")


func open_settings(in_match := false) -> void:
	if _settings_layer:
		_settings_layer.queue_free()
	_settings_layer = CanvasLayer.new()
	_settings_layer.layer = 20
	add_child(_settings_layer)
	_settings_layer.add_child(Screens.settings(self, match_node != null))
	if screen_root:
		screen_root.visible = false
	stage.visible = false
	if hud:
		hud.set_settings_open(true)


func close_settings() -> void:
	if _settings_layer:
		_settings_layer.queue_free()
		_settings_layer = null
	Audio.ui("ui_close")
	if screen_root:
		screen_root.visible = true
	stage.visible = match_node == null and current_screen in ["title", "main"]
	if hud:
		hud.set_settings_open(false)


func apply_graphics() -> void:
	if level:
		Settings.apply_graphics(get_viewport(), level.world_env.environment, level.sun)
	Settings.changed.emit("graphics")


func capture_binding(action: String, b: Button) -> void:
	_capture_action = action
	_capture_button = b


func _input(e: InputEvent) -> void:
	if _capture_action == "":
		return
	if (e is InputEventKey and e.pressed and not e.echo) or (e is InputEventMouseButton and e.pressed):
		if e is InputEventKey and e.keycode == KEY_ESCAPE:
			_capture_button.text = Settings.binding_text(_capture_action)
		else:
			Settings.rebind(_capture_action, e)
			_capture_button.text = Settings.binding_text(_capture_action)
			Audio.ui("ui_confirm")
		_capture_action = ""
		get_viewport().set_input_as_handled()


# ================================================================ session actions

func start_practice(settings: Dictionary) -> void:
	var s := settings.duplicate()
	s.bots = maxi(1, int(s.bots))
	_practice_autostart = true
	Net.host_offline(Game.profile(), s)


func host_lan(port: int, settings: Dictionary) -> void:
	if port < 1024 or port > 65535:
		toast("Pick a port between 1024 and 65535.", UIKit.RED)
		return
	Settings.set_value("profile", "last_port", port)
	var err := Net.host_lan(port, Game.profile(), settings)
	if err != "":
		toast(err, UIKit.RED)


func online_server_url() -> String:
	var s := str(Settings.data.profile.get("server_url", "")).strip_edges()
	return s if s != "" else Net.default_server_url()


func _connect(url: String, action: Dictionary) -> void:
	if url.strip_edges() == "":
		toast("No server address. Enter one, or host on this PC.", UIKit.RED)
		return
	var full := Net.normalize_url(url)
	# blank means the game's own server, so going back to that forgets a custom one
	Settings.set_value("profile", "server_url", "" if url == Net.default_server_url() else url)
	var err := Net.connect_url(full, Game.profile(), action)
	if err != "":
		toast(err, UIKit.RED)
		return
	toast("Connecting to %s" % full)


func play_online(url: String) -> void:
	_connect(url, {"t": "quick"})


func create_room(url: String, settings: Dictionary) -> void:
	_connect(url, {"t": "create", "settings": settings})


func join_room(url: String, code: String) -> void:
	if code.length() != 4:
		toast("Room codes have 4 letters.", UIKit.RED)
		return
	_connect(url, {"t": "join", "code": code.to_upper()})


func leave_to_menu() -> void:
	Game.leave()


# ================================================================ session events

func _on_room_updated() -> void:
	if match_node != null:
		return
	if Game.phase == "lobby" or Game.phase == "results":
		if _practice_autostart and Net.mode == "offline":
			_practice_autostart = false
			Net.send({"t": "start"})
			return
		if current_screen != "lobby":
			show_screen("lobby")


func _on_match_started(_msg: Dictionary) -> void:
	if match_node != null:
		return
	show_screen("")
	if preview:
		preview.visible = false
	_fade.color.a = 0.0
	match_node = Match.new()
	match_node.setup(level)
	add_child(match_node)
	hud = HUD.new()
	hud.match_node = match_node
	match_node.hud = hud
	add_child(hud)
	hud.request_settings.connect(func(): open_settings(true))
	hud.request_leave.connect(leave_to_menu)
	hud.request_lobby.connect(func(): Net.send({"t": "to_lobby"}))
	match_node._on_match_start(Game.match_info)
	hud.on_match_start(Game.match_info)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Audio.play_music(["match_a", "match_b"][randi() % 2])
	if autopilot and match_node.local_player:
		var lp := match_node.local_player
		lp.brain = BotBrain.new(lp, 2)
		lp.add_child(lp.brain)


func _on_phase_changed(phase: String) -> void:
	if phase == "lobby" and match_node != null:
		_end_match()
		show_screen("lobby")


func _end_match() -> void:
	if match_node:
		match_node.queue_free()
		match_node = null
	if hud:
		hud.queue_free()
		hud = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if menu_cam:
		menu_cam.make_current()
	if preview:
		preview.visible = true


func _on_left_room(reason: String) -> void:
	_end_match()
	_practice_autostart = false
	show_screen("main")
	if reason != "":
		toast(reason, UIKit.RED)
