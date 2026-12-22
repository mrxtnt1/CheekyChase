class_name TitleStage
extends Control
## The front of the game: loader, opening screen and main menu on one painted sports-hall stage.
## The golden finger does the work in all three: it is the progress bar, it sets off the poke line,
## and it is the menu cursor. The loader uses the same picture as the web page's own loader
## (web/shell.html), so a browser player never sees the hand-over.

signal start_pressed
signal selected(index: int)

const COURT := Color("2a63b8")
const KEY := Color("f0692a")
const LINE := Color("f7f4ec")
const INK := Color("17203a")

## The poke line, left to right; each pokes the next, and Benny is on the phone.
const LINE_UP := ["jojo", "gwen", "rico", "dana", "lou", "benny"]
const SEAT_H := 0.86            # height of the seat of the pants, metres
const SEAT_X := 0.30            # how far it sits behind a character's feet, metres
const TIPS := ["Pokes only count from behind.", "Hold V to guard your behind.", "A well-timed V blocks a Golden Finger.",
	"Dodge-rolls make you briefly untouchable.", "Right-click fakes a poke. Nervous players will dodge it.", "The last 30 seconds score double."]

## screen, label, photo, who gets poked, their pose, what it does
const ITEMS := [
	["online", "Play online", "rico", "rico_run", "Jump into an open room with up to four other players."],
	["create", "Create private room", "benny", "benny_phone", "Get a code and a link to send to your friends."],
	["join", "Join room", "jojo", "jojo_jog", "Got a link or a four-letter code? Use it here."],
	["training", "Training", "dana", "dana_flex", "Practise on bots. Nobody else will see."],
	["character", "Customize", "lou", "lou_arms", "Pick your character and change their clothes."],
	["howto", "How to play", "gwen", "gwen_talk", "The controls, the scoring and the Golden Finger."],
]
const PHOTO := {"online": "photo_online", "create": "photo_create", "join": "photo_join", "training": "photo_training",
	"character": "photo_customize", "howto": "photo_howto"}


class Figure:
	var id := ""
	var pose := ""
	var x := 0.0                # metres from Benny's spot
	var dx := 0.0               # slide, in screen widths
	var up := 0.0               # metres off the ground


var mode := "loading"
var progress := 0.0
var menu_t := 0.0               # 0 = opening layout, 1 = menu layout
var arm := Vector2(-900, 0)     # fingertip, pixels
var arm_h := 100.0
var figures: Array[Figure] = []
var victim := Figure.new()
var photo_mix := 1.0
var reduced_motion := false

var _shown := 0.0
var _tip := ""
var _sel := -1
var _photo_a: Texture2D
var _photo_b: Texture2D
var _tex := {}
var _court: Font
var _note: Font
var _busy := false
var _arm_tw: Tween
var _menu_tw: Tween
var _buttons: Array[Button] = []
var _small: Array[Button] = []
var _menu: Control
var _about: Label


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_court = UIKit.font("BarlowCondensed-Black")
	_note = UIKit.font("Barlow-SemiBold")
	_tip = TIPS[randi() % TIPS.size()]
	for i in LINE_UP.size():
		var f := Figure.new()
		f.id = LINE_UP[i]
		f.pose = f.id + ("_phone" if f.id == "benny" else "_poke")
		f.x = 0.0 if f.id == "benny" else -0.68 - 0.6 * (LINE_UP.size() - 2 - i)
		f.dx = 0.0 if f.id == "benny" else -1.3
		figures.append(f)
	victim.pose = ITEMS[0][3]
	if OS.has_feature("web"):
		reduced_motion = bool(JavaScriptBridge.eval("matchMedia('(prefers-reduced-motion: reduce)').matches", true))


func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	if mode == "loading":
		_shown = lerpf(_shown, progress, 1.0 - exp(-dt * 10.0))
		if not _busy:
			arm = Vector2(_seat().x * (0.12 + 0.84 * _shown), _seat().y)
	queue_redraw()


func _input(e: InputEvent) -> void:
	if mode != "opening" or not is_visible_in_tree():
		return
	var hit: bool = e is InputEventKey and e.pressed and not e.echo or e is InputEventMouseButton and e.pressed \
		or e is InputEventJoypadButton and e.pressed or e is InputEventScreenTouch and e.pressed
	if hit:
		get_viewport().set_input_as_handled()
		_set_off()


# ================================================================ layout

func _narrow() -> bool:
	return size.x < size.y * 0.8


## Pixels per metre of the opening picture, and where Benny stands (same numbers as web/shell.html).
func _m() -> float:
	return minf(size.y * 0.275, size.x * (0.34 if size.x <= size.y else 0.19))


func _ground() -> float:
	return size.y * lerpf(0.78, 0.84, menu_t)


func _benny() -> float:
	return size.x * 0.68 if size.x <= size.y else size.x * 0.5 + 1.62 * _m()


func _seat() -> Vector2:
	return Vector2(_benny() - SEAT_X * _m(), size.y * 0.78 - SEAT_H * _m())


## Menu design unit: 1 at 1920 x 1080.
func _u() -> float:
	return size.x / 1000.0 if _narrow() else minf(size.y / 1080.0, size.x / 1350.0)


func _circle() -> Array:       # [centre, radius] of the photo in the menu
	var u := _u()
	var ground := size.y * 0.84
	if _narrow():
		# whatever height the list leaves free
		var free := ground - _item_pos(ITEMS.size() - 1).y - 80.0 * u
		var rn := clampf(free / 1.96, 150.0 * u, 420.0 * u)
		return [Vector2(size.x * 0.56, ground - rn * 0.96), rn]
	# whatever width the list leaves free, running a little off the right edge if it is tight
	var left := 930.0 * u
	var r := clampf((size.x + 90.0 * u - left) * 0.5, 250.0 * u, 432.0 * u)
	return [Vector2(maxf(size.x * 0.738, left + r), ground - r * 0.96), r]


func _item_pos(i: int) -> Vector2:     # left end, middle of the row
	var u := _u()
	if _narrow():
		return Vector2(165.0 * u, (400.0 + 108.0 * i) * u)
	var top := 262.0 * u
	var step := minf(98.0 * u, (size.y * 0.84 - top - 20.0 * u) / ITEMS.size())
	return Vector2(330.0 * u, top + step * (i + 0.5))


# ================================================================ drawing

func _draw() -> void:
	var m := _m()
	var g := _ground()
	draw_rect(Rect2(Vector2.ZERO, size), COURT)
	# the centre circle becomes the frame of the menu photo
	var c := _circle()
	var centre := Vector2(_benny(), g).lerp(c[0], menu_t)
	var radius := lerpf(1.775 * m, c[1], menu_t)
	if menu_t > 0.0:
		_disc(centre, radius, _photo_a, menu_t)
		if photo_mix < 1.0:
			_disc(centre, radius, _photo_b, menu_t * (1.0 - photo_mix))
	draw_arc(centre, radius, 0, TAU, 128, Color(LINE, lerpf(0.28, 1.0, menu_t)), lerpf(0.05 * m, 12.0 * _u(), menu_t), true)
	_draw_title()
	var t := 0.05 * m
	draw_rect(Rect2(0, g, size.x, size.y - g), KEY)
	draw_rect(Rect2(0, g, size.x, t), LINE)
	if menu_t < 1.0:
		for f in figures:
			if mode != "loading" or f.id == "benny":
				_figure(f, Vector2(_benny() + f.x * m + f.dx * size.x, g + 0.02 * m), m)
	if menu_t > 0.0:
		var vm := _u() * 125.0 + float(c[1]) * 0.433
		_figure(victim, Vector2((c[0] as Vector2).x - float(c[1]) * 0.80 + (1.0 - menu_t + victim.dx) * size.x, g + 0.02 * vm), vm)
	_draw_arm()
	if menu_t < 0.5:
		_draw_note(1.0 - menu_t * 2.0)


func _disc(centre: Vector2, r: float, tex: Texture2D, alpha: float) -> void:
	if tex == null or alpha <= 0.0:
		return
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in 96:
		var d := Vector2.from_angle(TAU * i / 96.0)
		pts.append(centre + d * r)
		uvs.append(Vector2(0.5, 0.5) + d * 0.5)
	draw_colored_polygon(pts, Color(1, 1, 1, alpha), uvs, tex)


func _figure(f: Figure, foot: Vector2, m: float) -> void:
	var a: Array = UIArt.CUTOUTS[f.pose]
	var k := m / UIArt.PX_PER_M
	draw_texture_rect(_art(f.pose), Rect2(foot - Vector2(a[2], a[3]) * k - Vector2(0, f.up * m), Vector2(a[0], a[1]) * k), false)


func _draw_arm() -> void:
	var k := arm_h / float(UIArt.HAND.size.y)
	var at: Vector2 = arm - UIArt.HAND.tip * k
	if arm.x < -4.0:
		return
	if at.x > 0.0:
		draw_texture_rect(_art("sleeve"), Rect2(-2, at.y, at.x + 3.0, arm_h), false)
	draw_texture_rect(_art("hand"), Rect2(at, UIArt.HAND.size * k), false)


func _art(name: String) -> Texture2D:
	if not _tex.has(name):
		_tex[name] = UIArt.tex(name)
	return _tex[name]


## "Cheeky" stands still, with one e knocked up; "Chase" leans further with every letter.
func _draw_title() -> void:
	var stacked := size.x <= size.y
	var big := minf(size.x * 0.33, size.y * 0.22) if stacked else minf(size.x * 0.178, size.y * 0.36)
	var u := _u()
	var small := (150.0 if _narrow() else 134.0) * u
	var px := maxi(8, roundi(small if menu_t >= 1.0 else big))
	var w := [_word_width("Cheeky", px), _word_width("Chase", px)]
	var one_line: float = w[0] + w[1] + 0.2 * px
	for k in 2:
		var a := Vector2.ZERO          # opening: left end of the word's baseline
		if stacked:
			a = Vector2((size.x - w[k]) * 0.5, size.y * 0.09 + (0.83 + 0.86 * k) * big)
		else:
			a = Vector2((size.x - one_line) * 0.5 + (0.0 if k == 0 else w[0] + 0.2 * px), size.y * 0.19 + 0.4 * big)
		var s := lerpf(1.0, small / px, menu_t)
		var b := Vector2((70.0 if _narrow() else 96.0) * u + (0.0 if k == 0 else (w[0] + 0.2 * px) * small / px), (240.0 if _narrow() else 186.0) * u)
		_word(["Cheeky", "Chase"][k], a.lerp(b, menu_t), px, s)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _word_width(word: String, px: int) -> float:
	var w := 0.0
	for ch in word:
		w += _court.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x - 0.012 * px
	return w


func _word(word: String, at: Vector2, px: int, s: float) -> void:
	var x := 0.0
	for i in word.length():
		var w := _court.get_string_size(word[i], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var pivot := Vector2(x + w * 0.5, -0.4 * px)
		var t := Transform2D.IDENTITY
		if word == "Chase":
			t = Transform2D(Vector2(1, 0), Vector2(-tan(deg_to_rad(3.0 * (i + 1))), 1), Vector2.ZERO)
		elif i == 3:
			t = Transform2D(deg_to_rad(-6.0), Vector2(0, -0.055 * px))
		draw_set_transform_matrix(Transform2D(0.0, Vector2(s, s), 0.0, at) * Transform2D(0.0, pivot) * t * Transform2D(0.0, -pivot))
		draw_string(_court, Vector2(x, 0), word[i], HORIZONTAL_ALIGNMENT_LEFT, -1, px, LINE)
		x += w - 0.012 * px


func _draw_note(alpha: float) -> void:
	var h := size.y
	var y := h * (0.81 if size.x <= size.y else 0.835)
	var x := size.x * 0.04
	var big := roundi(clampf(h * 0.052, 22, 64) if size.x > size.y else size.x * 0.066)
	var body := roundi(clampf(h * 0.0235, 15, 30) if size.x > size.y else size.x * 0.04)
	if mode != "loading" and size.x > size.y:
		big = roundi(clampf(h * 0.082, 30, 100))       # the only thing to do here, so it is the biggest line
	var head := "Click or press any key"
	var sub := "For adults. It's all cartoon slapstick, and everyone keeps their clothes on."
	if mode == "loading":
		head = "Opening the rec club"
		sub = _tip
		var px := roundi(h * 0.12 if size.x > size.y else size.x * 0.17)
		var pct := "%d%%" % int(_shown * 100.0 + 0.5)
		var w := _court.get_string_size(pct, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		draw_string(_court, Vector2(size.x * 0.96 - w, y + px * 0.8), pct, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(INK, alpha))
	draw_string(_court, Vector2(x, y + big * 0.9), head, HORIZONTAL_ALIGNMENT_LEFT, -1, big, Color(INK, alpha))
	draw_multiline_string(_note, Vector2(x, y + big + body * 1.5), sub, HORIZONTAL_ALIGNMENT_LEFT, size.x * (0.92 if mode == "opening" else 0.6), body, 3, Color(INK, alpha))


# ================================================================ loader -> opening

func set_progress(p: float) -> void:
	progress = maxf(progress, p)
	arm_h = 0.42 * _m()
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.cheekyProgress&&cheekyProgress(%f)" % p, true)


## The finger lands and Benny jumps. In a browser the page plays this itself, on top of the canvas.
func finish_loading() -> void:
	progress = 1.0
	var benny := figures[-1]
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.cheekyReady&&cheekyReady()", true)
		await get_tree().create_timer(0.85).timeout
		arm.x = -900.0
	else:
		await get_tree().create_timer(0.3).timeout
		_busy = true
		arm = Vector2(_seat().x * 0.96, _seat().y)
		var tw := create_tween()
		tw.tween_property(self, "arm:x", _seat().x + 0.05 * _m(), 0.09)
		await tw.finished
		Audio.play("poke_hit", -4.0)
		_hop(benny, 0.34)
		_move_arm(Vector2(-900, arm.y), 0.4)
		await get_tree().create_timer(0.62).timeout
	benny.pose = "benny_phone"


## The other five sneak in behind Benny.
func open() -> void:
	mode = "opening"
	_busy = false
	arm_h = 0.42 * _m()
	for i in figures.size() - 1:
		var f := figures[i]
		if reduced_motion:
			f.dx = 0.0
			continue
		var tw := create_tween()
		tw.tween_interval(0.07 * (figures.size() - 2 - i))
		tw.tween_property(f, "dx", 0.0, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Any key: the golden finger pokes the last in line, and the poke travels all the way to Benny.
func _set_off() -> void:
	if _busy:
		return
	_busy = true
	for f in figures:
		f.dx = 0.0
	if not reduced_motion:
		var first := figures[0]
		var seat := Vector2(_benny() + (first.x - 0.2) * _m(), _seat().y)
		arm = Vector2(-10, seat.y)
		_move_arm(seat, 0.12)
		await get_tree().create_timer(0.12).timeout
		Audio.play("poke_hit", -3.0)
		_move_arm(Vector2(-900, seat.y), 0.35)
		for i in figures.size():
			_hop(figures[i], 0.26)
			if i > 0:
				Audio.play("pop", -9.0, 0.9 + 0.09 * i, 0.0)
			await get_tree().create_timer(0.075).timeout
		Audio.play("yelp", -7.0)
		await get_tree().create_timer(0.3).timeout
		for i in figures.size():
			var tw := create_tween()
			tw.tween_property(figures[i], "dx", 1.2, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await get_tree().create_timer(0.16).timeout
	to_menu(false)
	start_pressed.emit()


func _hop(f: Figure, height: float) -> void:
	f.pose = f.id + "_hop"
	if reduced_motion:
		return
	var tw := create_tween()
	tw.tween_property(f, "up", height, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(f, "up", 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


# ================================================================ menu

func to_menu(instant: bool) -> void:
	mode = "menu"
	_busy = false
	if instant or reduced_motion:
		menu_t = 1.0
	elif menu_t < 1.0:
		var tw := create_tween()
		tw.tween_property(self, "menu_t", 1.0, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


## The menu's buttons. They are plain text: the finger shows which one has the focus.
func build_menu(main) -> Control:
	_menu = Control.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buttons.clear()
	_small.clear()
	for i in ITEMS.size():
		var b := _text_button(ITEMS[i][1], LINE, false)
		b.focus_entered.connect(_select.bind(i))
		b.pressed.connect(_press.bind(i, func(): main.show_screen(ITEMS[i][0])))
		_buttons.append(b)
	for s in [["Settings", func(): main.open_settings()], ["Credits", func(): main.show_screen("credits")], ["Quit", func(): main.get_tree().quit()]]:
		if s[0] == "Quit" and OS.has_feature("web"):
			continue
		var b := _text_button(s[0], INK, true)
		b.focus_entered.connect(_select.bind(-1))
		b.pressed.connect(func():
			Audio.ui("ui_click")
			(s[1] as Callable).call())
		_small.append(b)
	_about = UIKit.label("", 26, INK, _note)
	_about.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_menu.add_child(_about)
	_menu.resized.connect(_layout_menu)
	_menu.ready.connect(func():
		_layout_menu()
		# up and down walk the list, then the row on the floor
		for i in _buttons.size():
			_buttons[i].focus_neighbor_left = NodePath(".")
			_buttons[i].focus_neighbor_right = NodePath(".")
			_buttons[i].focus_neighbor_top = (_small[0] if i == 0 else _buttons[i - 1]).get_path()
			_buttons[i].focus_neighbor_bottom = (_small[0] if i == _buttons.size() - 1 else _buttons[i + 1]).get_path()
		for b in _small:
			b.focus_neighbor_top = _buttons[-1].get_path()
			b.focus_neighbor_bottom = _buttons[0].get_path()
		_buttons[maxi(_sel, 0)].grab_focus())
	return _menu


func _text_button(text: String, color: Color, underline: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", _court)
	for k in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, color)
	for k in ["normal", "hover", "pressed", "focus"]:
		var s := StyleBoxEmpty.new()
		if underline and k == "focus":
			var f := StyleBoxFlat.new()
			f.bg_color = Color.TRANSPARENT
			f.border_color = INK
			f.border_width_bottom = 6
			b.add_theme_stylebox_override(k, f)
		else:
			b.add_theme_stylebox_override(k, s)
	b.mouse_entered.connect(b.grab_focus)
	_menu.add_child(b)
	return b


func _layout_menu() -> void:
	if _menu == null or not is_instance_valid(_menu) or _menu.size.x < 10.0:
		return
	var u := _u()
	for i in _buttons.size():
		var b := _buttons[i]
		b.add_theme_font_size_override("font_size", roundi((88.0 if _narrow() else 74.0) * u))
		b.reset_size()
		var p := _item_pos(i)
		b.size = Vector2(b.get_minimum_size().x + 30.0 * u, 92.0 * u)
		b.position = Vector2(p.x, p.y - b.size.y * 0.5)
	var floor_y := size.y * 0.84
	var x := size.x - (70.0 if _narrow() else 96.0) * u
	var row_y := floor_y + (150.0 if _narrow() else 62.0) * u
	if _narrow():
		x = 70.0 * u
	for k in _small.size():
		var b := _small[k if _narrow() else _small.size() - 1 - k]
		b.add_theme_font_size_override("font_size", roundi((56.0 if _narrow() else 46.0) * u))
		b.reset_size()
		b.size = b.get_minimum_size()
		b.position = Vector2(x if _narrow() else x - b.size.x, row_y)
		x += (b.size.x + 60.0 * u) * (1.0 if _narrow() else -1.0)
	_about.add_theme_font_size_override("font_size", roundi((36.0 if _narrow() else 30.0) * u))
	_about.position = Vector2((70.0 if _narrow() else 96.0) * u, floor_y + (44.0 if _narrow() else 74.0) * u)
	_about.size = Vector2((size.x - 140.0 * u) if _narrow() else minf(900.0 * u, x - 130.0 * u), 0)
	if _sel >= 0:
		arm = _pointing_at(_sel)
	arm_h = 88.0 * u


func _pointing_at(i: int) -> Vector2:
	var p := _item_pos(i)
	return Vector2(p.x - 22.0 * _u(), p.y + 6.0 * _u())


func _select(i: int) -> void:
	if _busy:
		return
	var first := _sel < 0 and arm.x < 0.0
	arm_h = 88.0 * _u()
	if i < 0:
		_sel = -1
		_about.text = "Playing as %s" % Settings.player_name()
		_move_arm(Vector2(-60, arm.y), 0.15)
		return
	if i != _sel or first:
		Audio.ui("ui_hover")
	_about.text = ITEMS[i][4]
	var to := _pointing_at(i)
	if first or arm.x < 0.0:
		arm.y = to.y
	_move_arm(to, 0.12)
	var tex := _art(PHOTO[ITEMS[i][0]])
	if tex != _photo_a:
		_photo_b = _photo_a
		_photo_a = tex
		photo_mix = 0.0 if _photo_b else 1.0
	victim.id = ITEMS[i][2]
	victim.pose = ITEMS[i][3]
	victim.dx = 0.0
	if _menu_tw:
		_menu_tw.kill()
	victim.up = 0.0
	if i != _sel and not reduced_motion:
		victim.up = 0.12
		_menu_tw = create_tween().set_parallel()
		_menu_tw.tween_property(self, "photo_mix", 1.0, 0.2)
		_menu_tw.tween_property(victim, "up", 0.0, 0.16).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	else:
		photo_mix = 1.0
	_sel = i
	selected.emit(i)


## Choosing an item pokes it, and whoever stands behind it feels that.
func _press(i: int, then: Callable) -> void:
	if _busy:
		return
	_select(i)
	_busy = true
	Audio.play("poke_hit", -4.0)
	var b := _buttons[i]
	if not reduced_motion:
		var u := _u()
		var home := b.position.x
		_move_arm(_pointing_at(i) + Vector2(46.0 * u, 0), 0.07)
		var tw := create_tween()
		tw.tween_property(b, "position:x", home + 46.0 * u, 0.07)
		_hop(victim, 0.3)
		await get_tree().create_timer(0.3).timeout
	_busy = false
	if is_instance_valid(b):
		then.call()


func _move_arm(to: Vector2, secs: float) -> void:
	if _arm_tw:
		_arm_tw.kill()
	if reduced_motion:
		arm = to
		return
	_arm_tw = create_tween()
	_arm_tw.tween_property(self, "arm", to, secs).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
