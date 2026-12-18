class_name UIKit
extends RefCounted
## Shared look of the interface: palette, fonts, theme and small widget helpers.
## Style: worn schoolyard "sticker" UI - charcoal panels, chunky bottom edges, warm paper white,
## tangerine accents, spray-paint display font used sparingly.

const INK := Color("1d1e23")
const INK_2 := Color("353841")
const PAPER := Color("f3ede2")
const PAPER_DIM := Color("bdb6aa")
const TANGERINE := Color("ff7a2f")
const TEAL := Color("2ec4b6")
const PINK := Color("ff4f8b")
const MUSTARD := Color("ffc93c")
const RED := Color("ef4444")
const GREEN := Color("6bd968")

static var _fonts := {}


static func font(name: String) -> Font:
	if not _fonts.has(name):
		var f: FontFile = load("res://assets/fonts/%s.ttf" % name)
		_fonts[name] = f
	return _fonts[name]


static func display() -> Font:
	return font("Bungee-Regular")


static func spray() -> Font:
	return font("RubikSprayPaint-Regular")


static func marker() -> Font:
	return font("PermanentMarker-Regular")


static func box(bg: Color, radius := 10, border := Color.TRANSPARENT, bottom := 0, pad := Vector4(18, 12, 18, 12)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.border_width_bottom = bottom
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	s.anti_aliasing = true
	return s


static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = font("Barlow-SemiBold")
	t.default_font_size = 20
	# Labels
	t.set_color("font_color", "Label", PAPER)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.35))
	t.set_constant("shadow_offset_y", "Label", 2)
	# Buttons
	var bf := font("BarlowCondensed-ExtraBold")
	t.set_font("font", "Button", bf)
	t.set_font_size("font_size", "Button", 26)
	t.set_stylebox("normal", "Button", box(INK_2, 8, Color(0, 0, 0, 0.55), 5, Vector4(22, 8, 22, 10)))
	t.set_stylebox("hover", "Button", box(TANGERINE, 8, TANGERINE.darkened(0.45), 5, Vector4(22, 8, 22, 10)))
	t.set_stylebox("pressed", "Button", box(TANGERINE.darkened(0.15), 8, TANGERINE.darkened(0.45), 2, Vector4(22, 11, 22, 7)))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 8, MUSTARD, 0))
	var foc := t.get_stylebox("focus", "Button") as StyleBoxFlat
	foc.set_border_width_all(3)
	foc.border_color = MUSTARD
	t.set_stylebox("disabled", "Button", box(Color(0.2, 0.2, 0.22, 0.7), 8, Color(0, 0, 0, 0.3), 5, Vector4(22, 8, 22, 10)))
	t.set_color("font_color", "Button", PAPER)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_focus_color", "Button", PAPER)
	t.set_color("font_disabled_color", "Button", Color(0.55, 0.55, 0.55))
	t.set_color("font_hover_pressed_color", "Button", INK)
	# Panels
	t.set_stylebox("panel", "PanelContainer", box(Color(INK, 0.9), 14, Color(0, 0, 0, 0.6), 6, Vector4(26, 22, 26, 22)))
	t.set_stylebox("panel", "Panel", box(Color(INK, 0.9), 14))
	# LineEdit
	var le := box(Color(0.1, 0.1, 0.12, 0.95), 6, Color(0, 0, 0, 0.6), 3, Vector4(14, 8, 14, 8))
	t.set_stylebox("normal", "LineEdit", le)
	var lef := le.duplicate() as StyleBoxFlat
	lef.border_color = TANGERINE
	lef.set_border_width_all(2)
	t.set_stylebox("focus", "LineEdit", lef)
	t.set_color("font_color", "LineEdit", PAPER)
	t.set_color("caret_color", "LineEdit", TANGERINE)
	t.set_color("selection_color", "LineEdit", Color(TANGERINE, 0.4))
	t.set_color("font_placeholder_color", "LineEdit", Color(PAPER, 0.35))
	t.set_font_size("font_size", "LineEdit", 22)
	# Sliders
	var track := box(Color(0.08, 0.08, 0.1), 4, Color.TRANSPARENT, 0, Vector4(0, 4, 0, 4))
	t.set_stylebox("slider", "HSlider", track)
	var fill := box(TANGERINE, 4, Color.TRANSPARENT, 0, Vector4(0, 4, 0, 4))
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _circle_tex(22, PAPER))
	t.set_icon("grabber_highlight", "HSlider", _circle_tex(24, MUSTARD))
	# CheckButton / CheckBox
	t.set_icon("checked", "CheckBox", _check_tex(true))
	t.set_icon("unchecked", "CheckBox", _check_tex(false))
	t.set_font("font", "CheckBox", font("Barlow-SemiBold"))
	t.set_stylebox("normal", "CheckBox", box(Color.TRANSPARENT, 0, Color.TRANSPARENT, 0, Vector4(4, 4, 4, 4)))
	t.set_stylebox("hover", "CheckBox", box(Color(1, 1, 1, 0.06), 6, Color.TRANSPARENT, 0, Vector4(4, 4, 4, 4)))
	t.set_stylebox("pressed", "CheckBox", box(Color.TRANSPARENT, 0, Color.TRANSPARENT, 0, Vector4(4, 4, 4, 4)))
	t.set_stylebox("hover_pressed", "CheckBox", box(Color(1, 1, 1, 0.06), 6, Color.TRANSPARENT, 0, Vector4(4, 4, 4, 4)))
	t.set_stylebox("focus", "CheckBox", foc)
	t.set_color("font_color", "CheckBox", PAPER)
	t.set_color("font_hover_color", "CheckBox", PAPER)
	t.set_color("font_pressed_color", "CheckBox", PAPER)
	t.set_color("font_hover_pressed_color", "CheckBox", PAPER)
	# OptionButton + popup
	for k in ["normal", "hover", "pressed", "focus", "disabled"]:
		t.set_stylebox(k, "OptionButton", t.get_stylebox(k, "Button"))
	t.set_font("font", "OptionButton", font("Barlow-Bold"))
	t.set_font_size("font_size", "OptionButton", 20)
	t.set_color("font_color", "OptionButton", PAPER)
	t.set_color("font_hover_color", "OptionButton", INK)
	t.set_color("font_pressed_color", "OptionButton", INK)
	t.set_stylebox("panel", "PopupMenu", box(INK, 8, Color(0, 0, 0, 0.6), 4, Vector4(6, 6, 6, 6)))
	t.set_stylebox("hover", "PopupMenu", box(TANGERINE, 4))
	t.set_color("font_color", "PopupMenu", PAPER)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_font("font", "PopupMenu", font("Barlow-SemiBold"))
	t.set_font_size("font_size", "PopupMenu", 19)
	# Tabs
	t.set_stylebox("tab_selected", "TabContainer", box(TANGERINE, 6, Color.TRANSPARENT, 0, Vector4(18, 6, 18, 6)))
	t.set_stylebox("tab_unselected", "TabContainer", box(INK_2, 6, Color.TRANSPARENT, 0, Vector4(18, 6, 18, 6)))
	t.set_stylebox("tab_hovered", "TabContainer", box(INK_2.lightened(0.15), 6, Color.TRANSPARENT, 0, Vector4(18, 6, 18, 6)))
	t.set_stylebox("panel", "TabContainer", box(Color(INK, 0.0), 0, Color.TRANSPARENT, 0, Vector4(4, 14, 4, 4)))
	t.set_color("font_selected_color", "TabContainer", INK)
	t.set_color("font_unselected_color", "TabContainer", PAPER_DIM)
	t.set_color("font_hovered_color", "TabContainer", PAPER)
	t.set_font("font", "TabContainer", font("BarlowCondensed-ExtraBold"))
	t.set_font_size("font_size", "TabContainer", 22)
	# Scrollbars
	t.set_stylebox("scroll", "VScrollBar", box(Color(0, 0, 0, 0.25), 4, Color.TRANSPARENT, 0, Vector4(4, 0, 4, 0)))
	t.set_stylebox("grabber", "VScrollBar", box(Color(PAPER, 0.35), 4))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(TANGERINE, 4))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(TANGERINE, 4))
	# Progress bars
	t.set_stylebox("background", "ProgressBar", box(Color(0, 0, 0, 0.5), 6, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	t.set_stylebox("fill", "ProgressBar", box(TEAL, 6, Color.TRANSPARENT, 0, Vector4(0, 0, 0, 0)))
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)
	# Tooltips
	t.set_stylebox("panel", "TooltipPanel", box(INK, 6, Color(0, 0, 0, 0.5), 3, Vector4(10, 6, 10, 6)))
	t.set_color("font_color", "TooltipLabel", PAPER)
	return t


static func _circle_tex(size: int, c: Color) -> Texture2D:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r := size / 2.0
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - d, 0.0, 1.0)
			var col := c if d < r - 3.0 else c.darkened(0.45)
			img.set_pixel(x, y, Color(col, a))
	return ImageTexture.create_from_image(img)


static func _check_tex(on: bool) -> Texture2D:
	var s := 26
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var edge := x < 2 or y < 2 or x > s - 3 or y > s - 3
			var c := Color(0, 0, 0, 0)
			if edge:
				c = PAPER_DIM
			elif on and x > 5 and y > 5 and x < s - 6 and y < s - 6:
				c = TANGERINE
			else:
				c = Color(0.08, 0.08, 0.1, 0.9)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


## Label helper
static func label(text: String, size := 20, color := PAPER, f: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if f:
		l.add_theme_font_override("font", f)
	l.horizontal_alignment = align
	return l


static func title(text: String, size := 54, color := PAPER) -> Label:
	var l := label(text, size, color, display())
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("shadow_offset_x", 3)
	l.add_theme_constant_override("shadow_offset_y", 4)
	return l


static func button(text: String, cb: Callable, min_w := 0) -> Button:
	var b := Button.new()
	b.text = text
	if min_w > 0:
		b.custom_minimum_size.x = min_w
	b.pressed.connect(func():
		Audio.ui("ui_click")
		cb.call())
	b.mouse_entered.connect(func():
		if not b.disabled:
			Audio.ui("ui_hover"))
	b.focus_entered.connect(func(): Audio.ui("ui_hover"))
	b.pivot_offset = Vector2(0, 0)
	return b


static func accent_button(text: String, cb: Callable, color := TANGERINE, min_w := 0) -> Button:
	var b := button(text, cb, min_w)
	b.add_theme_stylebox_override("normal", box(color, 8, color.darkened(0.45), 5, Vector4(26, 8, 26, 10)))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.15), 8, color.darkened(0.45), 5, Vector4(26, 8, 26, 10)))
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_focus_color", INK)
	return b


static func panel() -> PanelContainer:
	return PanelContainer.new()


static func spacer(h := 10, w := 0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	return c


static func pop_in(c: Control, delay := 0.0) -> void:
	c.modulate.a = 0.0
	var tw := c.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(c, "modulate:a", 1.0, 0.22)
