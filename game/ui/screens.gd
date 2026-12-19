class_name Screens
extends RefCounted
## Builders for the menu screens. Each returns a Control; Main swaps them in and out.

const PORT_MIN := 1024


static func _frame(title_text: String, subtitle := "") -> Array:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var side := _side_shade()
	root.add_child(side)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 90
	col.offset_right = 760
	col.offset_top = 70
	col.offset_bottom = -50
	col.add_theme_constant_override("separation", 12)
	root.add_child(col)
	var t := UIKit.title(title_text, 50)
	col.add_child(t)
	if subtitle != "":
		col.add_child(UIKit.label(subtitle, 19, UIKit.PAPER_DIM))
	col.add_child(UIKit.spacer(8))
	return [root, col]


static func _side_shade() -> TextureRect:
	var gr := Gradient.new()
	gr.set_color(0, Color(0.05, 0.05, 0.07, 0.88))
	gr.set_color(1, Color(0.05, 0.05, 0.07, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = gr
	gt.fill_from = Vector2(0.25, 0)
	gt.fill_to = Vector2(0.62, 0)
	var tr := TextureRect.new()
	tr.texture = gt
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


static func _row(label_text: String, control: Control, label_w := 220) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := UIKit.label(label_text, 20, UIKit.PAPER)
	l.custom_minimum_size.x = label_w
	h.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(control)
	return h


static func option(items: Array, selected: int, cb: Callable) -> OptionButton:
	var o := OptionButton.new()
	for i in items.size():
		o.add_item(str(items[i]), i)
	o.select(clampi(selected, 0, items.size() - 1))
	o.item_selected.connect(func(i):
		Audio.ui("ui_toggle")
		cb.call(i))
	return o


static func slider(minv: float, maxv: float, step: float, value: float, cb: Callable, fmt := "%d%%", mul := 100.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.x = 220
	var l := UIKit.label(fmt % (value * mul), 18, UIKit.PAPER_DIM)
	l.custom_minimum_size.x = 64
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(v):
		l.text = fmt % (v * mul)
		cb.call(v))
	h.add_child(s)
	h.add_child(l)
	return h


static func check(text: String, on: bool, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.toggled.connect(func(v):
		Audio.ui("ui_toggle")
		cb.call(v))
	return c


static func line(text: String, placeholder: String, max_len := 64) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	e.max_length = max_len
	e.custom_minimum_size.y = 44
	return e


# ================================================================ main menu

static func main_menu(main) -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_side_shade())
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 96
	col.offset_right = 700
	col.offset_top = 0
	col.offset_bottom = 0
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 10)
	root.add_child(col)
	var logo := VBoxContainer.new()
	logo.add_theme_constant_override("separation", -26)
	var l1 := UIKit.label("CHEEKY", 104, UIKit.PAPER, UIKit.spray())
	var l2 := UIKit.label("CHASE", 104, UIKit.TANGERINE, UIKit.spray())
	for l in [l1, l2]:
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		l.add_theme_constant_override("shadow_offset_x", 5)
		l.add_theme_constant_override("shadow_offset_y", 6)
		logo.add_child(l)
	logo.rotation = deg_to_rad(-3.0)
	col.add_child(logo)
	col.add_child(UIKit.label("Five grown-ups. One old campus rec club. Zero dignity.", 21, UIKit.PAPER_DIM, UIKit.marker()))
	col.add_child(UIKit.spacer(18))
	var btns := VBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	btns.custom_minimum_size.x = 360
	btns.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var play := UIKit.accent_button("PLAY ONLINE", func(): main.show_screen("online"), UIKit.TANGERINE, 360)
	btns.add_child(play)
	btns.add_child(UIKit.accent_button("CREATE PRIVATE ROOM", func(): main.show_screen("create"), UIKit.TEAL, 360))
	btns.add_child(UIKit.button("JOIN ROOM", func(): main.show_screen("join"), 360))
	btns.add_child(UIKit.button("TRAINING", func(): main.show_screen("training"), 360))
	btns.add_child(UIKit.button("CUSTOMIZE", func(): main.show_screen("character"), 360))
	btns.add_child(UIKit.button("SETTINGS", func(): main.open_settings(), 360))
	btns.add_child(UIKit.button("HOW TO PLAY", func(): main.show_screen("howto"), 360))
	btns.add_child(UIKit.button("CREDITS", func(): main.show_screen("credits"), 360))
	if not OS.has_feature("web"):
		btns.add_child(UIKit.button("QUIT", func(): main.get_tree().quit(), 360))
	col.add_child(btns)
	for i in btns.get_child_count():
		UIKit.pop_in(btns.get_child(i), 0.04 * i)
	play.grab_focus.call_deferred()
	var ver := UIKit.label("v%s  |  Playing as %s  |  adults-only cartoon comedy" % [ProjectSettings.get_setting("application/config/version", "2.0"),
		Settings.player_name()], 15, Color(UIKit.PAPER, 0.45))
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	ver.offset_left = 96
	ver.offset_top = -40
	ver.offset_bottom = -14
	ver.offset_right = 900
	root.add_child(ver)
	return root


static func _name_row(col: VBoxContainer) -> LineEdit:
	var name_e := line(Settings.player_name(), "Your nickname", 16)
	name_e.text_changed.connect(func(t): Settings.set_value("profile", "name", t.strip_edges()))
	col.add_child(_row("Nickname", name_e, 170))
	return name_e


static func _server_row(main, col: VBoxContainer) -> LineEdit:
	var srv := line(main.online_server_url(), "wss://your-server.example/ws")
	col.add_child(_row("Server", srv, 170))
	if main.online_server_url() == "":
		col.add_child(UIKit.label("No online server is configured yet. Enter the address of a Cheeky Chase server (see HOSTING.md), or host on this PC from Create Private Room.", 15, UIKit.MUSTARD))
	return srv


# ================================================================ online / create / join / training

static func online(main) -> Control:
	var f := _frame("PLAY ONLINE", "Jump into an open public room on the server (up to 5 players). Empty seats are filled with bots by the host.")
	var col: VBoxContainer = f[1]
	_name_row(col)
	var srv := _server_row(main, col)
	col.add_child(UIKit.spacer(8))
	var go := UIKit.accent_button("FIND A MATCH", func(): main.play_online(srv.text.strip_edges()), UIKit.TANGERINE, 320)
	col.add_child(go)
	go.grab_focus.call_deferred()
	col.add_child(UIKit.label("Want to play with friends only? Use Create Private Room and send them the invite link.", 16, UIKit.PAPER_DIM))
	col.add_child(UIKit.button("BACK", func(): main.show_screen("main"), 200))
	return f[0]


static func create(main) -> Control:
	var f := _frame("CREATE PRIVATE ROOM", "You become the host. Share the invite link or 4-letter code with up to 4 friends.")
	var col: VBoxContainer = f[1]
	_name_row(col)
	var s := {"mode": "brawl", "duration": 180, "bots": 0, "difficulty": 1, "powerups": 2, "max": 5, "wild": true}
	_room_settings_ui(col, s)
	col.add_child(UIKit.spacer(4))
	var srv := _server_row(main, col)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	col.add_child(btns)
	var on := UIKit.accent_button("CREATE ON SERVER", func(): main.create_room(srv.text.strip_edges(), s), UIKit.TANGERINE, 300)
	btns.add_child(on)
	if not OS.has_feature("web"):
		var port_e := line(str(Settings.data.profile.last_port), "7350", 5)
		port_e.custom_minimum_size.x = 90
		btns.add_child(UIKit.button("HOST ON THIS PC", func(): main.host_lan(int(port_e.text), s), 260))
		btns.add_child(port_e)
		col.add_child(UIKit.label("Host on this PC: friends on your network (or through a port-forward / VPN) join with your invite link. Browsers can only join rooms on a server.", 15, UIKit.PAPER_DIM))
	on.grab_focus.call_deferred()
	col.add_child(UIKit.button("BACK", func(): main.show_screen("main"), 200))
	return f[0]


static func join(main) -> Control:
	var f := _frame("JOIN ROOM", "Paste an invite link, or type the 4-letter room code.")
	var col: VBoxContainer = f[1]
	_name_row(col)
	var invite_e := line(str(main.get_meta("pending_code", "")), "ABCD  or  https://...?room=ABCD  or  cheeky://join/...", 200)
	col.add_child(_row("Code or link", invite_e, 170))
	var srv := _server_row(main, col)
	invite_e.text_changed.connect(func(t):
		var inv := Net.parse_invite(t)
		if inv.has("url"):
			srv.text = str(inv.url))
	if main.has_meta("pending_server"):
		srv.text = str(main.get_meta("pending_server"))
	var go := UIKit.accent_button("JOIN", func():
		var inv := Net.parse_invite(invite_e.text)
		if not inv.has("code"):
			main.toast("That doesn't look like a room code or invite link.", UIKit.RED)
			return
		main.join_room(str(inv.get("url", srv.text.strip_edges())), str(inv.code)), UIKit.TANGERINE, 260)
	col.add_child(go)
	go.grab_focus.call_deferred()
	col.add_child(UIKit.button("BACK", func(): main.show_screen("main"), 200))
	return f[0]


static func training(main) -> Control:
	var f := _frame("TRAINING", "Offline match against bots - learn the poke, the dodge and the Golden Finger. Nothing goes online.")
	var col: VBoxContainer = f[1]
	var s := {"mode": "brawl", "duration": 180, "bots": 3, "difficulty": 1, "powerups": 2, "max": 5, "wild": true}
	_room_settings_ui(col, s, true)
	var go := UIKit.accent_button("START TRAINING", func(): main.start_practice(s), UIKit.TANGERINE, 300)
	col.add_child(UIKit.spacer(6))
	col.add_child(go)
	go.grab_focus.call_deferred()
	col.add_child(UIKit.button("BACK", func(): main.show_screen("main"), 200))
	return f[0]


const DURATIONS := [120, 180, 240, 300]
const POWERUP_NAMES := ["Off", "Low", "Normal", "High"]


static func _room_settings_ui(parent: VBoxContainer, s: Dictionary, training := false, on_change: Callable = Callable()) -> void:
	var changed := func():
		if on_change.is_valid():
			on_change.call()
	var modes: Array = Game.MODE_ORDER
	var mode_desc := UIKit.label(Game.MODE_DESC.get(s.mode, ""), 15, UIKit.PAPER_DIM)
	mode_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(_row("Mode", option(modes.map(func(m): return Game.MODE_NAMES[m]), maxi(0, modes.find(s.mode)), func(i):
		s.mode = modes[i]
		mode_desc.text = Game.MODE_DESC.get(s.mode, "")
		changed.call()), 170))
	parent.add_child(mode_desc)
	parent.add_child(_row("Round length", option(["2 min", "3 min", "4 min", "5 min"], maxi(0, DURATIONS.find(int(s.duration))), func(i):
		s.duration = DURATIONS[i]
		changed.call()), 170))
	var bot_min := 1 if training else 0
	var bot_items := []
	for b in range(bot_min, 5):
		bot_items.append(str(b))
	parent.add_child(_row("Bots", option(bot_items, clampi(int(s.bots) - bot_min, 0, bot_items.size() - 1), func(i):
		s.bots = i + bot_min
		changed.call()), 170))
	# difficulty sets how forgiving pokes and blocks are for everyone, and how sharp the bots play
	parent.add_child(_row("Difficulty", option(["Easy", "Medium", "Hard"], int(s.difficulty), func(i):
		s.difficulty = i
		changed.call()), 170))
	parent.add_child(_row("Power-ups", option(POWERUP_NAMES, int(s.powerups), func(i):
		s.powerups = i
		changed.call()), 170))
	# Wild Card events: big heads, moon gravity, turbo - short arena-wide surprises
	parent.add_child(_row("Wild cards", option(["Off", "On"], 1 if bool(s.get("wild", true)) else 0, func(i):
		s.wild = i == 1
		changed.call()), 170))
	if not training:
		parent.add_child(_row("Max players", option(["2", "3", "4", "5"], clampi(int(s.get("max", 5)) - 2, 0, 3), func(i):
			s.max = i + 2
			changed.call()), 170))


# ================================================================ lobby

static func lobby(main) -> Control:
	var f := _frame("LOBBY")
	var root: Control = f[0]
	var col: VBoxContainer = f[1]
	var code := str(Game.room.get("code", "----"))
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 14)
	code_row.add_child(UIKit.label("ROOM CODE", 22, UIKit.PAPER_DIM, UIKit.font("BarlowCondensed-ExtraBold")))
	code_row.add_child(UIKit.label(code, 48, UIKit.TANGERINE, UIKit.display()))
	code_row.add_child(UIKit.button("COPY CODE", func():
		DisplayServer.clipboard_set(code)
		main.toast("Room code %s copied!" % code)))
	col.add_child(code_row)
	var mode_l := UIKit.label("", 18, UIKit.PAPER_DIM)
	mode_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(mode_l)
	if Net.mode in ["lan_host", "client"]:
		var link := Net.make_invite(code)
		var inv := HBoxContainer.new()
		var link_l := UIKit.label(link, 16, UIKit.PAPER)
		link_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		link_l.clip_text = true
		inv.add_child(link_l)
		inv.add_child(UIKit.accent_button("COPY INVITE LINK", func():
			DisplayServer.clipboard_set(link)
			main.toast("Invite link copied - send it to your friends!"), UIKit.TEAL))
		col.add_child(inv)
		if Net.mode == "lan_host":
			col.add_child(UIKit.label("Hosting on this PC at %s. Friends outside your network need a port-forward of TCP %d or a VPN (see HOSTING.md)." % [Net.share_url(),
				int(Settings.data.profile.last_port)], 15, UIKit.PAPER_DIM))
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	col.add_child(list)
	var settings_box := VBoxContainer.new()
	col.add_child(settings_box)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	col.add_child(btns)
	var ready_b := UIKit.accent_button("READY", func():
		var me: Dictionary = Game.players.get(Game.my_id, {})
		Net.send({"t": "ready", "v": not bool(me.get("ready", false))}), UIKit.TEAL, 220)
	var start_b := UIKit.accent_button("START MATCH", func(): Net.send({"t": "start"}), UIKit.TANGERINE, 260)
	btns.add_child(start_b)
	btns.add_child(ready_b)
	btns.add_child(UIKit.button("LEAVE", func(): main.leave_to_menu(), 160))
	var last_settings := [""]
	var refresh := func():
		if not is_instance_valid(list):
			return
		var host := Game.is_room_host()
		var s: Dictionary = Game.room.get("settings", {})
		mode_l.text = "%s  |  %d min  |  power-ups %s  |  %s" % [Game.MODE_NAMES.get(s.get("mode", "brawl"), "?"), int(s.get("duration", 180)) / 60,
			POWERUP_NAMES[clampi(int(s.get("powerups", 2)), 0, 3)], Game.MODE_DESC.get(s.get("mode", "brawl"), "")]
		for c in list.get_children():
			c.queue_free()
		for p in Game.room.get("players", []):
			var row := PanelContainer.new()
			var me := int(p.id) == Game.my_id
			row.add_theme_stylebox_override("panel", UIKit.box(Color(UIKit.INK_2, 0.92), 10, Color(0, 0, 0, 0.5), 4, Vector4(14, 6, 16, 6)))
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 14)
			row.add_child(h)
			var cols := CharacterDB.colors_for(str(p.char), p.get("colors", {}))
			var chip := ColorRect.new()
			chip.color = cols.top
			chip.custom_minimum_size = Vector2(10, 34)
			h.add_child(chip)
			var nv := VBoxContainer.new()
			nv.add_theme_constant_override("separation", -4)
			nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nv.add_child(UIKit.label(str(p.name) + ("  (you)" if me else ""), 23, UIKit.TANGERINE if me else UIKit.PAPER, UIKit.font("Barlow-Bold")))
			var sub := CharacterDB.display_name(str(p.char)) + ("  |  BOT" if p.bot else "")
			if not p.bot and int(p.get("ping", 0)) > 0:
				sub += "  |  %d ms" % int(p.ping)
			nv.add_child(UIKit.label(sub, 15, UIKit.PAPER_DIM))
			h.add_child(nv)
			var is_host_p: bool = int(p.id) == int(Game.room.get("host_id", -1))
			var tag := "HOST" if is_host_p else ("AWAY" if p.get("away", false) else ("BOT" if p.bot else ("READY" if p.ready else "NOT READY")))
			var tc := UIKit.MUSTARD if tag in ["HOST", "AWAY"] else (UIKit.GREEN if p.ready or p.bot else UIKit.RED)
			h.add_child(UIKit.label(tag, 18, tc, UIKit.font("BarlowCondensed-ExtraBold")))
			if host and not me and not p.bot:
				var pid := int(p.id)
				h.add_child(UIKit.button("KICK", func(): Net.send({"t": "kick", "id": pid})))
			list.add_child(row)
		var n_players: int = Game.room.get("players", []).size()
		for i in range(n_players, int(s.get("max", 5))):
			list.add_child(UIKit.label("  - open seat -", 17, Color(UIKit.PAPER, 0.3)))
		# host settings (rebuilt only when they actually change, so open dropdowns are not destroyed)
		var key := JSON.stringify(s) + str(host)
		if key != last_settings[0]:
			last_settings[0] = key
			for c in settings_box.get_children():
				c.queue_free()
			if host:
				var hs: Dictionary = s.duplicate()
				settings_box.add_child(UIKit.label("ROOM SETTINGS (host)", 17, UIKit.TANGERINE, UIKit.font("BarlowCondensed-ExtraBold")))
				_room_settings_ui(settings_box, hs, false, func(): Net.send({"t": "settings", "settings": hs}))
		start_b.visible = host
		ready_b.visible = not host
		var me2: Dictionary = Game.players.get(Game.my_id, {})
		ready_b.text = "UNREADY" if me2.get("ready", false) else "READY"
	refresh.call()
	Game.room_updated.connect(refresh)
	root.tree_exiting.connect(func():
		if Game.room_updated.is_connected(refresh):
			Game.room_updated.disconnect(refresh))
	return root


# ================================================================ character

static func character(main) -> Control:
	var f := _frame("CHARACTER", "All characters are adults. Pick one and dress them up.")
	var root: Control = f[0]
	var col: VBoxContainer = f[1]
	var cur := [str(Settings.data.profile.character)]
	var name_l := UIKit.title("", 40, UIKit.TANGERINE)
	var tag_l := UIKit.label("", 18, UIKit.PAPER_DIM)
	tag_l.autowrap_mode = TextServer.AUTOWRAP_WORD
	var sel := HBoxContainer.new()
	sel.add_child(UIKit.button("<", func(): _cycle(main, cur, -1)))
	sel.add_child(name_l)
	sel.add_child(UIKit.button(">", func(): _cycle(main, cur, 1)))
	col.add_child(sel)
	col.add_child(tag_l)
	var slots_box := VBoxContainer.new()
	col.add_child(slots_box)
	var rebuild := func():
		var id: String = cur[0]
		var info: Dictionary = CharacterDB.INFO[id]
		name_l.text = "%s, %d" % [info.name.to_upper(), info.age]
		tag_l.text = info.tagline
		for c in slots_box.get_children():
			c.queue_free()
		var colors := CharacterDB.colors_for(id, Settings.character_colors(id))
		for slot in [["top", "Top"], ["trim", "Trim"], ["bottom", "Bottoms"], ["shoes", "Shoes"], ["extra", "Accent"]]:
			var grid := GridContainer.new()
			grid.columns = 12
			grid.add_theme_constant_override("h_separation", 4)
			grid.add_theme_constant_override("v_separation", 4)
			for hex in CharacterDB.SWATCHES:
				var b := Button.new()
				b.custom_minimum_size = Vector2(26, 26)
				var c := Color(hex)
				var chosen: bool = (colors[slot[0]] as Color).is_equal_approx(c)
				b.add_theme_stylebox_override("normal", UIKit.box(c, 5, UIKit.PAPER if chosen else Color(0, 0, 0, 0.5), 3 if chosen else 2, Vector4.ZERO))
				b.add_theme_stylebox_override("hover", UIKit.box(c.lightened(0.1), 5, UIKit.MUSTARD, 3, Vector4.ZERO))
				b.add_theme_stylebox_override("pressed", UIKit.box(c, 5, UIKit.MUSTARD, 3, Vector4.ZERO))
				b.pressed.connect(func():
					Audio.ui("ui_tick")
					var all: Dictionary = Settings.data.profile.colors
					var mine: Dictionary = all.get(id, {})
					mine[slot[0]] = hex
					all[id] = mine
					Settings.set_value("profile", "colors", all)
					main.preview_character(id)
					main.show_screen("character"))
				grid.add_child(b)
			slots_box.add_child(_row(slot[1], grid, 110))
		Settings.set_value("profile", "character", id)
		main.preview_character(id)
	main.set_meta("char_rebuild", rebuild)
	rebuild.call()
	var bh := HBoxContainer.new()
	bh.add_child(UIKit.button("RESET COLOURS", func():
		var all: Dictionary = Settings.data.profile.colors
		all.erase(cur[0])
		Settings.set_value("profile", "colors", all)
		main.preview_character(cur[0])
		main.show_screen("character"), 240))
	bh.add_child(UIKit.accent_button("DONE", func(): main.show_screen("main"), UIKit.TANGERINE, 180))
	col.add_child(bh)
	return root


static func _cycle(main, cur: Array, d: int) -> void:
	var i := CharacterDB.ORDER.find(cur[0])
	cur[0] = CharacterDB.ORDER[(i + d + CharacterDB.ORDER.size()) % CharacterDB.ORDER.size()]
	Settings.set_value("profile", "character", cur[0])
	main.show_screen("character")


# ================================================================ settings

static func settings(main, in_match := false) -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.04, 0.04, 0.06, 0.72 if in_match else 0.0)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	if not in_match:
		root.add_child(_side_shade())
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 90
	col.offset_right = 860
	col.offset_top = 60
	col.offset_bottom = -40
	root.add_child(col)
	col.add_child(UIKit.title("SETTINGS", 46))
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(tabs)
	var g: Dictionary = Settings.data.graphics
	var apply_g := func():
		Settings.save_settings()
		main.apply_graphics()
	# ---- graphics
	var gs := ScrollContainer.new()
	gs.name = "Graphics"
	var gv := VBoxContainer.new()
	gv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gs.add_child(gv)
	gv.add_child(_row("Quality preset", option(["Low", "Medium", "High", "Ultra"], Settings.PRESETS.find(g.preset), func(i):
		Settings.apply_preset_values(Settings.PRESETS[i])
		apply_g.call()
		main.open_settings(in_match))))
	gv.add_child(UIKit.label("GPU: %s" % RenderingServer.get_video_adapter_name(), 15, UIKit.PAPER_DIM))
	var modes := ["fullscreen", "borderless", "windowed"]
	gv.add_child(_row("Window", option(["Fullscreen", "Borderless", "Windowed"], modes.find(g.window_mode), func(i):
		g.window_mode = modes[i]
		Settings.apply_window()
		apply_g.call())))
	gv.add_child(_row("V-Sync", check("", g.vsync, func(v):
		g.vsync = v
		Settings.apply_window()
		apply_g.call())))
	var fps := [0, 60, 120, 144, 240]
	gv.add_child(_row("FPS limit", option(["Unlimited", "60", "120", "144", "240"], maxi(0, fps.find(int(g.fps_limit))), func(i):
		g.fps_limit = fps[i]
		Settings.apply_window()
		apply_g.call())))
	gv.add_child(_row("Render scale", slider(0.5, 1.0, 0.05, g.render_scale, func(v):
		g.render_scale = v
		g.preset = "custom" if false else g.preset
		apply_g.call())))
	gv.add_child(_row("Field of view", slider(60, 95, 1, g.fov, func(v):
		g.fov = v
		apply_g.call(), "%d°", 1.0)))
	gv.add_child(_row("Shadows", option(["Low", "Medium", "High", "Ultra"], int(g.shadows), func(i):
		g.shadows = i
		apply_g.call())))
	gv.add_child(_row("Anti-aliasing", option(["Off", "FXAA", "MSAA 2x", "TAA"], int(g.aa), func(i):
		g.aa = i
		apply_g.call())))
	for k in [["ssao", "Ambient occlusion (SSAO)"], ["ssil", "Indirect light (SSIL)"], ["sdfgi", "Global illumination (SDFGI)"], ["ssr", "Screen-space reflections"], ["volumetric_fog", "Volumetric fog"], ["glow", "Glow"], ["show_fps", "Show FPS counter"]]:
		var key: String = k[0]
		gv.add_child(check(k[1], g[key], func(v):
			g[key] = v
			apply_g.call()))
	gv.add_child(_row("Foliage density", slider(0.0, 1.0, 0.1, g.foliage_density, func(v):
		g.foliage_density = v
		Settings.save_settings())))
	gv.add_child(UIKit.label("Foliage density applies after restarting the game.", 14, UIKit.PAPER_DIM))
	tabs.add_child(gs)
	# ---- audio
	var av := VBoxContainer.new()
	av.name = "Audio"
	var a: Dictionary = Settings.data.audio
	for k in [["master", "Master"], ["music", "Music"], ["sfx", "Effects"], ["ambience", "Ambience"], ["voice", "Announcer"], ["ui", "Interface"]]:
		var key: String = k[0]
		av.add_child(_row(k[1], slider(0.0, 1.0, 0.05, a[key], func(v): Settings.set_value("audio", key, v))))
	tabs.add_child(av)
	# ---- controls
	var cs := ScrollContainer.new()
	cs.name = "Controls"
	var cv := VBoxContainer.new()
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cs.add_child(cv)
	var c: Dictionary = Settings.data.controls
	cv.add_child(_row("Mouse sensitivity", slider(0.05, 0.6, 0.01, c.mouse_sensitivity, func(v): Settings.set_value("controls", "mouse_sensitivity", v), "%.2f", 1.0)))
	cv.add_child(_row("Gamepad sensitivity", slider(1.0, 5.0, 0.1, c.gamepad_sensitivity, func(v): Settings.set_value("controls", "gamepad_sensitivity", v), "%.1f", 1.0)))
	cv.add_child(_row("Camera distance", slider(2.5, 7.0, 0.1, c.camera_distance, func(v): Settings.set_value("controls", "camera_distance", v), "%.1f m", 1.0)))
	cv.add_child(check("Invert Y", c.invert_y, func(v): Settings.set_value("controls", "invert_y", v)))
	cv.add_child(check("Camera shake", c.camera_shake, func(v): Settings.set_value("controls", "camera_shake", v)))
	cv.add_child(check("Camera motion sway", c.head_bob, func(v): Settings.set_value("controls", "head_bob", v)))
	cv.add_child(UIKit.spacer(6))
	cv.add_child(UIKit.label("KEY BINDINGS  (click, then press a key or mouse button)", 18, UIKit.TANGERINE, UIKit.font("BarlowCondensed-ExtraBold")))
	for action in Settings.REBINDABLE:
		var b := Button.new()
		b.text = Settings.binding_text(action)
		b.custom_minimum_size.x = 180
		var act: String = action
		b.pressed.connect(func():
			Audio.ui("ui_click")
			b.text = "press a key..."
			main.capture_binding(act, b))
		cv.add_child(_row(act.capitalize().replace("Use Item", "Use item"), b))
	cv.add_child(UIKit.button("RESET BINDINGS", func():
		Settings.reset_bindings()
		main.open_settings(in_match), 260))
	tabs.add_child(cs)
	col.add_child(UIKit.accent_button("BACK", func(): main.close_settings(), UIKit.TANGERINE, 200))
	return root


# ================================================================ how to play / credits

static func howto(main) -> Control:
	var f := _frame("HOW TO PLAY")
	var col: VBoxContainer = f[1]
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size.y = 640
	var txt := RichTextLabel.new()
	txt.bbcode_enabled = true
	txt.fit_content = true
	txt.scroll_active = false
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.add_theme_font_size_override("normal_font_size", 19)
	txt.add_theme_font_override("bold_font", UIKit.font("Barlow-Bold"))
	var k := func(a: String) -> String: return "[color=#ffb43c]%s[/color]" % Settings.binding_text(a)
	txt.text = """[b]Goal:[/b] sneak up behind the other grown-ups and give them a cartoon finger-poke on the seat of their (fully clothed) trousers. Most points when the timer runs out wins.

[b]Poke (%s)[/b] only counts from behind - from the front you get blocked. Aim roughly at someone and the poke locks on and lunges in; the [b]Difficulty[/b] setting decides how forgiving it is (Easy is very generous). [b]Fake (%s)[/b] baits dodges. [b]Dodge (%s)[/b] is a roll with a moment of invulnerability.
[b]Guard (%s):[/b] hold it to cover your behind - pokes bounce off. You shuffle slowly and it drains stamina, so you cannot hide forever.
[b]Sprint (%s)[/b] uses stamina. [b]Crouch (%s)[/b] while sprinting to [b]slide[/b]. [b]Jump (%s)[/b] onto benches, stairs and balconies. [b]1-4[/b] emotes, [b]Tab[/b] scoreboard.

[b]GOLDEN FINGER (%s):[/b] your meter (bottom of the screen) fills from pokes, dodges, blocks, combos, streaks and some snacks. At 100%% get within 4 m of anyone and press %s: a short slow-motion finisher worth [b]+15[/b] to you and [b]-10[/b] to them (never below 0).
[b]Blocking a Golden Finger:[/b] if one is coming for you, press %s when the marker hits the gold zone - one try only, and pressing too early wastes it. A block knocks the attacker flat and fills your meter.

[b]Power-ups[/b] float around the arena - walk into one, use it with %s:
Banana (speed + slippery peel trap), Fizz Energy Drink (endless stamina), Ghost Chili (longer, faster pokes), Bubble Shield (blocks pokes), Rocket Sneakers (much faster), Choco Bar (stamina, cures chill, +meter), Ice Cube (chills nearby rivals), Golden Star (+40%% meter).

[b]Wild cards[/b] (lobby option): every minute or so the whole arena gets 15 seconds of silliness - [b]Big Head Mode[/b], [b]Moon Gravity[/b] or [b]Turbo Time[/b].
Each Golden Finger you have already faced this match makes the next one [b]harder to block[/b] - the gold zone shrinks (faster on Hard).

[b]Bonuses:[/b] sneak attacks, catching sprinters, revenge and combos score extra. The last 30 seconds are [b]double points[/b]; a tie at the buzzer goes to [b]sudden death[/b].

[b]Modes[/b]
[color=#ff7a2f]Free-for-All[/color] - everyone for themselves.
[color=#ff7a2f]Golden Finger Frenzy[/color] - the meter charges much faster.
[color=#ff7a2f]Power-up Chaos[/color] - power-ups everywhere, respawning fast.
[color=#ff7a2f]Golden Sneakers[/color] - the wearer scores double; poke them to steal the sneakers.
[color=#ff7a2f]Bounty Hunt[/color] - the leader carries a bounty worth +2.""" % [k.call("poke"), k.call("feint"), k.call("dodge"), k.call("block"),
		k.call("sprint"), k.call("crouch"), k.call("jump"), k.call("ultimate"), k.call("ultimate"), k.call("block"), k.call("use_item")]
	sc.add_child(txt)
	col.add_child(sc)
	col.add_child(UIKit.button("BACK", func(): main.show_screen("main"), 200))
	return f[0]


static func credits(main) -> Control:
	var f := _frame("CREDITS")
	var col: VBoxContainer = f[1]
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 640
	var txt := RichTextLabel.new()
	txt.bbcode_enabled = true
	txt.fit_content = true
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.add_theme_font_size_override("normal_font_size", 17)
	var body := "Game design, code, level, characters and synthesized sound effects made for this project.\n\nThird-party assets, all under free licences:\n\n"
	var f2 := FileAccess.open("res://CREDITS.txt", FileAccess.READ)
	if f2:
		body += f2.get_as_text()
	txt.text = body
	sc.add_child(txt)
	col.add_child(sc)
	col.add_child(UIKit.button("BACK", func(): main.show_screen("main"), 200))
	return f[0]
