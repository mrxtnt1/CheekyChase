extends Node
## Persistent user settings, input map and graphics preset application.

signal changed(section: String)

const PATH := "user://settings.cfg"
const PRESETS := ["low", "medium", "high", "ultra"]

var data := {
	"graphics": {
		"preset": "high",
		"window_mode": "fullscreen",   # fullscreen | windowed | borderless
		"vsync": true,
		"fps_limit": 0,
		"render_scale": 1.0,
		"fov": 72.0,
		"shadows": 2,        # 0 off/low .. 3 ultra
		"ssao": true,
		"ssil": false,
		"sdfgi": false,
		"ssr": false,
		"volumetric_fog": false,
		"glow": true,
		"aa": 1,             # 0 none, 1 fxaa, 2 msaa2x, 3 taa
		"foliage_density": 1.0,
		"lod_bias": 1.0,
		"show_fps": false,
	},
	"audio": {"master": 0.85, "music": 0.55, "sfx": 0.9, "ambience": 0.7, "voice": 0.9, "ui": 0.8},
	"controls": {
		"mouse_sensitivity": 0.22,
		"invert_y": false,
		"camera_distance": 4.2,
		"camera_shake": true,
		"head_bob": true,
		"toggle_sprint": false,
		"gamepad_sensitivity": 2.6,
		"bindings": {},
	},
	"profile": {
		"name": "",
		"character": "benny",
		"colors": {},       # per character id -> {top, trim, bottom, shoes, hat, hair, jacket}
		"outfits": {},      # per character id -> {hat, hair, top, jacket, bottom, shoes, acc} item indices
		"last_address": "127.0.0.1",
		"last_port": 7350,
		"server_url": "",   # custom online server (blank = the game's default server)
	},
}

## action -> [default keyboard/mouse events, default joypad events]
const DEFAULT_BINDINGS := {
	"move_forward": [["key", KEY_W], ["joy_axis", JOY_AXIS_LEFT_Y, -1.0]],
	"move_back": [["key", KEY_S], ["joy_axis", JOY_AXIS_LEFT_Y, 1.0]],
	"move_left": [["key", KEY_A], ["joy_axis", JOY_AXIS_LEFT_X, -1.0]],
	"move_right": [["key", KEY_D], ["joy_axis", JOY_AXIS_LEFT_X, 1.0]],
	"look_up": [["joy_axis", JOY_AXIS_RIGHT_Y, -1.0]],
	"look_down": [["joy_axis", JOY_AXIS_RIGHT_Y, 1.0]],
	"look_left": [["joy_axis", JOY_AXIS_RIGHT_X, -1.0]],
	"look_right": [["joy_axis", JOY_AXIS_RIGHT_X, 1.0]],
	"jump": [["key", KEY_SPACE], ["joy_button", JOY_BUTTON_A]],
	"sprint": [["key", KEY_SHIFT], ["joy_button", JOY_BUTTON_LEFT_STICK]],
	"crouch": [["key", KEY_CTRL], ["key", KEY_C], ["joy_button", JOY_BUTTON_B]],
	"dodge": [["key", KEY_Q], ["joy_button", JOY_BUTTON_X]],
	"poke": [["mouse", MOUSE_BUTTON_LEFT], ["joy_axis", JOY_AXIS_TRIGGER_RIGHT, 1.0]],
	"feint": [["mouse", MOUSE_BUTTON_RIGHT], ["joy_axis", JOY_AXIS_TRIGGER_LEFT, 1.0]],
	"block": [["key", KEY_V], ["joy_button", JOY_BUTTON_RIGHT_STICK]],
	"use_item": [["key", KEY_F], ["joy_button", JOY_BUTTON_Y]],
	"ultimate": [["key", KEY_R], ["joy_button", JOY_BUTTON_LEFT_SHOULDER]],
	"interact": [["key", KEY_E], ["joy_button", JOY_BUTTON_RIGHT_SHOULDER]],
	"emote_1": [["key", KEY_1], ["joy_button", JOY_BUTTON_DPAD_UP]],
	"emote_2": [["key", KEY_2], ["joy_button", JOY_BUTTON_DPAD_RIGHT]],
	"emote_3": [["key", KEY_3], ["joy_button", JOY_BUTTON_DPAD_DOWN]],
	"emote_4": [["key", KEY_4], ["joy_button", JOY_BUTTON_DPAD_LEFT]],
	"scoreboard": [["key", KEY_TAB], ["joy_button", JOY_BUTTON_BACK]],
	"pause": [["key", KEY_ESCAPE], ["joy_button", JOY_BUTTON_START]],
	"camera_zoom_in": [["mouse", MOUSE_BUTTON_WHEEL_UP]],
	"camera_zoom_out": [["mouse", MOUSE_BUTTON_WHEEL_DOWN]],
	"ui_fullscreen": [["key", KEY_F11]],
}

const REBINDABLE := ["move_forward", "move_back", "move_left", "move_right", "jump", "sprint", "crouch",
	"dodge", "poke", "block", "feint", "use_item", "ultimate", "interact", "emote_1", "emote_2", "emote_3", "emote_4", "scoreboard"]

var _fps_label: Label
var persist := true             # off in test runs, so they never touch the player's own settings


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	persist = not Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--autotest"))
	load_settings()
	# saves from before the v2 cast may still name a retired character
	data.profile.character = CharacterDB.resolve(str(data.profile.get("character", "")))
	_setup_input()
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web"):
		apply_window()
	call_deferred("_late_apply")


func _late_apply() -> void:
	apply_audio()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		_auto_detect_preset()
		return
	for section in data.keys():
		for key in data[section].keys():
			if cfg.has_section_key(section, key):
				var v = cfg.get_value(section, key)
				if typeof(v) == typeof(data[section][key]) or (typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(data[section][key]) in [TYPE_INT, TYPE_FLOAT]):
					data[section][key] = v


func save_settings() -> void:
	if not persist:
		return
	var cfg := ConfigFile.new()
	for section in data.keys():
		for key in data[section].keys():
			cfg.set_value(section, key, data[section][key])
	cfg.save(PATH)


func get_value(section: String, key: String, default = null):
	return data.get(section, {}).get(key, default)


func set_value(section: String, key: String, value, save := true) -> void:
	data[section][key] = value
	if save:
		save_settings()
	match section:
		"audio":
			apply_audio()
		"controls":
			if key == "bindings":
				_setup_input()
	changed.emit(section)


func _auto_detect_preset() -> void:
	var name := RenderingServer.get_video_adapter_name().to_lower()
	var preset := "high"
	if name.contains("intel") or name.contains("uhd") or name.contains("vega") or name.contains("radeon(tm) graphics"):
		preset = "low"
	elif name.contains("1050") or name.contains("1650") or name.contains("960") or name.contains("rx 5") or name.contains("1060"):
		preset = "medium"
	apply_preset_values(preset)


func apply_preset_values(preset: String) -> void:
	var g: Dictionary = data.graphics
	g.preset = preset
	match preset:
		"low":
			g.merge({"render_scale": 0.8, "shadows": 0, "ssao": false, "ssil": false, "sdfgi": false, "ssr": false, "volumetric_fog": false, "glow": false, "aa": 1, "foliage_density": 0.4, "lod_bias": 0.6}, true)
		"medium":
			# baked vertex AO covers contact shadows on medium; SSAO starts at high
			g.merge({"render_scale": 1.0, "shadows": 1, "ssao": false, "ssil": false, "sdfgi": false, "ssr": false, "volumetric_fog": false, "glow": true, "aa": 1, "foliage_density": 0.7, "lod_bias": 0.9}, true)
		"high":
			g.merge({"render_scale": 1.0, "shadows": 2, "ssao": true, "ssil": false, "sdfgi": false, "ssr": false, "volumetric_fog": false, "glow": true, "aa": 1, "foliage_density": 1.0, "lod_bias": 1.0}, true)
		"ultra":
			g.merge({"render_scale": 1.0, "shadows": 3, "ssao": true, "ssil": true, "sdfgi": true, "ssr": true, "volumetric_fog": true, "glow": true, "aa": 3, "foliage_density": 1.0, "lod_bias": 1.5}, true)


# ---------------------------------------------------------------- window / graphics

func apply_window() -> void:
	var g: Dictionary = data.graphics
	match g.window_mode:
		"fullscreen":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		"borderless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if g.vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(g.fps_limit)


## Apply graphics settings to a viewport + its WorldEnvironment/sun. Called by levels and menus.
## True when running on the Compatibility (OpenGL / WebGL 2) renderer, e.g. the browser build.
## Screen-space effects (SSAO, SSIL, SSR, SDFGI, volumetric fog) are Forward+ only.
func is_compat() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


func apply_graphics(viewport: Viewport, env: Environment = null, sun: DirectionalLight3D = null) -> void:
	var g: Dictionary = data.graphics
	var compat := is_compat()
	# Compatibility (browser) has no FSR and no FXAA: bilinear scaling, and any AA choice becomes MSAA 2x
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if g.render_scale < 0.99 and not compat else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = g.render_scale
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if g.aa == 1 and not compat else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.msaa_3d = Viewport.MSAA_2X if g.aa == 2 or (compat and g.aa > 0) else Viewport.MSAA_DISABLED
	viewport.use_taa = g.aa == 3 and not compat
	viewport.mesh_lod_threshold = 1.0 / max(0.1, float(g.lod_bias))
	var shadow_sizes := [1024, 2048, 4096, 4096]
	var s := int(g.shadows)
	RenderingServer.directional_shadow_atlas_set_size(shadow_sizes[s], true)
	var filters := [RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_HIGH]
	# Compatibility (WebGL 2): the soft PCF filter streaks large flat floors, hard shadows look clean
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD if compat else filters[s])
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD if compat else filters[s])
	viewport.positional_shadow_atlas_size = [1024, 2048, 4096, 4096][s]
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW if s < 2 else RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50, 300)
	RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_LOW, true, 0.5, 4, 50, 300)
	if sun:
		sun.shadow_enabled = true
		sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
			DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][s]
		sun.directional_shadow_max_distance = [40.0, 70.0, 100.0, 140.0][s]
		sun.light_angular_distance = 0.0 if s == 0 or compat else 0.6
		sun.directional_shadow_blend_splits = not compat
	if env:
		env.ssao_enabled = g.ssao and not compat
		env.ssil_enabled = g.ssil and not compat
		env.sdfgi_enabled = g.sdfgi and not compat
		env.ssr_enabled = g.ssr and not compat
		env.volumetric_fog_enabled = g.volumetric_fog and not compat
		env.glow_enabled = g.glow
	_update_fps_label()


func _update_fps_label() -> void:
	if not data.graphics.show_fps:
		if _fps_label:
			_fps_label.get_parent().queue_free()
			_fps_label = null
		return
	if _fps_label:
		return
	var layer := CanvasLayer.new()
	layer.layer = 100
	_fps_label = Label.new()
	_fps_label.position = Vector2(12, 8)
	_fps_label.add_theme_font_size_override("font_size", 16)
	_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps_label.add_theme_constant_override("outline_size", 4)
	layer.add_child(_fps_label)
	add_child(layer)


func _process(_dt: float) -> void:
	if _fps_label:
		_fps_label.text = "%d FPS  %.1f ms" % [Engine.get_frames_per_second(), 1000.0 / max(1, Engine.get_frames_per_second())]


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_fullscreen"):
		var g: Dictionary = data.graphics
		g.window_mode = "windowed" if g.window_mode != "windowed" else "fullscreen"
		apply_window()
		save_settings()


# ---------------------------------------------------------------- audio

func apply_audio() -> void:
	var a: Dictionary = data.audio
	for bus in ["Master", "Music", "SFX", "Ambience", "Voice", "UI"]:
		var idx := AudioServer.get_bus_index(bus)
		if idx < 0:
			continue
		var key: String = bus.to_lower()
		var v: float = clamp(float(a.get(key, 1.0)), 0.0, 1.0)
		AudioServer.set_bus_volume_db(idx, linear_to_db(max(v, 0.0001)))
		AudioServer.set_bus_mute(idx, v <= 0.001)


# ---------------------------------------------------------------- input

func _setup_input() -> void:
	var custom: Dictionary = data.controls.bindings
	if custom.has("kick"):    # pre-1.1 configs: the primary action used to be called "kick"
		if not custom.has("poke"):
			custom["poke"] = custom["kick"]
		custom.erase("kick")
	for action in DEFAULT_BINDINGS.keys():
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
		else:
			InputMap.add_action(action, 0.25)
		var defs: Array = DEFAULT_BINDINGS[action]
		for d in defs:
			if d[0] in ["key", "mouse"] and custom.has(action):
				continue
			InputMap.action_add_event(action, _make_event(d))
		if custom.has(action):
			for d in custom[action]:
				InputMap.action_add_event(action, _make_event(d))


func _make_event(d: Array) -> InputEvent:
	match d[0]:
		"key":
			var k := InputEventKey.new()
			k.physical_keycode = d[1]
			return k
		"mouse":
			var m := InputEventMouseButton.new()
			m.button_index = d[1]
			return m
		"joy_button":
			var jb := InputEventJoypadButton.new()
			jb.button_index = d[1]
			return jb
		"joy_axis":
			var ja := InputEventJoypadMotion.new()
			ja.axis = d[1]
			ja.axis_value = d[2]
			return ja
	return null


func rebind(action: String, event: InputEvent) -> void:
	var d: Array
	if event is InputEventKey:
		d = ["key", event.physical_keycode if event.physical_keycode != 0 else event.keycode]
	elif event is InputEventMouseButton:
		d = ["mouse", event.button_index]
	else:
		return
	var b: Dictionary = data.controls.bindings
	b[action] = [d]
	set_value("controls", "bindings", b)


func reset_bindings() -> void:
	set_value("controls", "bindings", {})


func binding_text(action: String) -> String:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			var code: int = e.physical_keycode if e.physical_keycode != 0 else e.keycode
			if e.physical_keycode != 0 and DisplayServer.get_name() not in ["headless", "web"]:
				code = DisplayServer.keyboard_get_keycode_from_physical(code)
			return OS.get_keycode_string(code)
		if e is InputEventMouseButton:
			match e.button_index:
				MOUSE_BUTTON_LEFT: return "LMB"
				MOUSE_BUTTON_RIGHT: return "RMB"
				MOUSE_BUTTON_MIDDLE: return "MMB"
				_: return "Mouse %d" % e.button_index
	return "-"


# ---------------------------------------------------------------- profile helpers

func player_name() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--name="):
			return a.substr(7).substr(0, 16)
	var n: String = data.profile.name
	if n.strip_edges() == "":
		var names := ["Sneaky", "Turbo", "Wobbly", "Captain", "Sir", "Big", "Lil", "Sly", "Rowdy", "Zippy"]
		var nouns := ["Pants", "Boots", "Noodle", "Dash", "Biscuit", "Goose", "Waffle", "Pickle", "Tater", "Sock"]
		n = names[randi() % names.size()] + nouns[randi() % nouns.size()]
		data.profile.name = n
		save_settings()
	return n


func character_outfit(id: String) -> Dictionary:
	var o: Dictionary = data.profile.get("outfits", {}).get(id, {})
	return o.duplicate()


func set_character_outfit(id: String, outfit: Dictionary) -> void:
	var all: Dictionary = data.profile.outfits
	all[id] = outfit.duplicate()
	save_settings()


func character_colors(id: String) -> Dictionary:
	var c: Dictionary = data.profile.colors.get(id, {})
	return c.duplicate()
