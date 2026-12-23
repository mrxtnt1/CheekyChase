class_name HUD
extends CanvasLayer
## In-match interface: timer + mode, live leaderboard, stamina, Golden Finger meter, held item with
## icon, active power-ups with durations, connection indicator, event feed, popups, banners,
## countdown, cinematic letterbox, full scoreboard (Tab), pause menu and results with MVP awards.
## Players are identified by their unique room id (Game.my_id), never by display name.

signal request_settings
signal request_leave
signal request_lobby

const GOLD := Color(1.0, 0.78, 0.18)

var match_node: Match
var _root: Control
var _timer_lbl: Label
var _mode_lbl: Label
var _wild_kind := ""                 # Wild Card event shown under the timer ("" = none)
var _wild_until := 0.0
var _tag_lbl: Label
var _timer_box: PanelContainer
var _scores_box: VBoxContainer
var _stamina: ProgressBar
var _stamina_fill: StyleBoxFlat
var _meter: ProgressBar
var _meter_fill: StyleBoxFlat
var _meter_lbl: Label
var _item_panel: PanelContainer
var _item_icon: TextureRect
var _item_name: Label
var _item_desc: Label
var _item_key: Label
var _powers_box: VBoxContainer
var _feed: VBoxContainer
var _popup: Label
var _count: Label
var _banner: VBoxContainer
var _banner_title: Label
var _banner_sub: Label
var _board: PanelContainer
var _board_rows: VBoxContainer
var _pause: Control
var _results: Control
var _hint: Label
var _conn: Label
var _letter_top: ColorRect
var _letter_bot: ColorRect
var _vignette: TextureRect
var _last_count := -1
var _hurry_said := false
var _settings_open := false
var _swell_lbl: Label
var _ult_was_ready := false
# Golden Finger block timing bar (shown to the victim during the finisher)
const QTE_W := 560.0
var _qte: Control
var _qte_title: Label
var _qte_sub: Label
var _qte_zone: ColorRect
var _qte_marker: ColorRect
var _qte_on := false
var _qte_pressed := ""              # "" | "ok" | "early"
var _qte_start := 0.0               # server time the finisher started
var _qte_from := 0.0                # cinematic time at the bar's left edge
var _qte_to := 0.0                  # cinematic time at the bar's right edge


func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_cinematic()
	_build_qte()
	_build_top()
	_build_bottom()
	_build_feed()
	_build_center()
	_build_board()
	_build_pause()
	Game.room_updated.connect(refresh_scores)
	Game.results.connect(_show_results)
	Game.phase_changed.connect(_on_phase)
	Game.connection_state.connect(func(_s): _update_conn())
	refresh_scores()


func is_blocking() -> bool:
	return _pause.visible or _settings_open or (_results and _results.visible)


func set_settings_open(v: bool) -> void:
	_settings_open = v
	if not v and _pause.visible:
		_pause.get_child(0).get_child(0).get_child(1).grab_focus()


func _my_id() -> int:
	if match_node and match_node.local_player:
		return match_node.local_player.id
	return Game.my_id


func _panel_box(alpha := 0.82) -> StyleBoxFlat:
	return UIKit.box(Color(UIKit.INK, alpha), 12, Color(0, 0, 0, 0.5), 4, Vector4(16, 8, 18, 8))


# ================================================================ build

func _build_cinematic() -> void:
	_vignette = TextureRect.new()
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var gr := Gradient.new()
	gr.set_color(0, Color(1.0, 0.75, 0.2, 0.0))
	gr.add_point(0.55, Color(1.0, 0.7, 0.15, 0.0))
	gr.set_color(gr.get_point_count() - 1, Color(0.9, 0.55, 0.05, 0.55))
	gt.gradient = gr
	gt.width = 256
	gt.height = 256
	_vignette.texture = gt
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.modulate.a = 0.0
	_root.add_child(_vignette)
	_letter_top = ColorRect.new()
	_letter_top.color = Color(0.02, 0.02, 0.03)
	_letter_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_letter_top.offset_bottom = 0
	_letter_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_letter_top)
	_letter_bot = ColorRect.new()
	_letter_bot.color = Color(0.02, 0.02, 0.03)
	_letter_bot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_letter_bot.offset_top = 0
	_letter_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_letter_bot)


## Block timing bar: a marker slides toward the impact; pressing Block while it is inside the gold
## zone blocks the Golden Finger. One press only.
func _build_qte() -> void:
	_qte = Control.new()
	_qte.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_qte.offset_left = -QTE_W / 2.0
	_qte.offset_right = QTE_W / 2.0
	_qte.offset_top = -270
	_qte.offset_bottom = -120
	_qte.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_qte.visible = false
	_root.add_child(_qte)
	_qte_title = UIKit.label("", 44, GOLD, UIKit.display(), HORIZONTAL_ALIGNMENT_CENTER)
	_qte_title.position = Vector2(0, 0)
	_qte_title.size = Vector2(QTE_W, 56)
	_qte_title.add_theme_constant_override("outline_size", 14)
	_qte_title.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04))
	_qte.add_child(_qte_title)
	_qte_sub = UIKit.label("", 19, UIKit.PAPER, UIKit.font("Barlow-Bold"), HORIZONTAL_ALIGNMENT_CENTER)
	_qte_sub.position = Vector2(0, 54)
	_qte_sub.size = Vector2(QTE_W, 28)
	_qte_sub.add_theme_constant_override("outline_size", 6)
	_qte_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_qte.add_child(_qte_sub)
	var track := ColorRect.new()
	track.color = Color(0.05, 0.05, 0.07, 0.85)
	track.position = Vector2(0, 96)
	track.size = Vector2(QTE_W, 26)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_qte.add_child(track)
	_qte_zone = ColorRect.new()
	_qte_zone.color = Color(1.0, 0.78, 0.18, 0.9)
	_qte_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(_qte_zone)
	_qte_marker = ColorRect.new()
	_qte_marker.color = UIKit.PAPER
	_qte_marker.size = Vector2(8, 42)
	_qte_marker.position = Vector2(0, 88)
	_qte_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_qte.add_child(_qte_marker)


## The local player is the victim of a Golden Finger: show the block timing bar.
## faced: how many Golden Fingers this player had already faced this match (the zone shrinks each time).
func ult_qte_begin(start: float, impact: float, window: float, faced := 0) -> void:
	_qte_on = true
	_qte_pressed = ""
	_qte_start = start
	_qte_from = 0.3
	_qte_to = impact + 0.2
	var span := _qte_to - _qte_from
	var z0 := (impact - window - _qte_from) / span * QTE_W
	var z1 := (impact + RoomServer.ULT_BLOCK_LATE - _qte_from) / span * QTE_W
	_qte_zone.position = Vector2(z0, 0)
	_qte_zone.size = Vector2(z1 - z0, 26)
	_qte_title.text = "BLOCK IT!" if faced == 0 else "BLOCK IT! (GOLDEN FINGER #%d)" % (faced + 1)
	_qte_title.add_theme_color_override("font_color", GOLD)
	_qte_sub.text = "Press [%s] when the marker is in the gold zone - one try only!" % Settings.binding_text("block")
	if faced > 0:
		_qte_sub.text += "  The zone gets smaller every time!"
	_qte_marker.color = UIKit.PAPER
	_qte.modulate.a = 1.0
	_qte.visible = true


func ult_qte_pressed(in_window: bool) -> void:
	if not _qte_on or _qte_pressed != "":
		return
	_qte_pressed = "ok" if in_window else "early"
	_qte_title.text = "BLOCKING..." if in_window else "TOO EARLY!"
	_qte_title.add_theme_color_override("font_color", UIKit.GREEN if in_window else UIKit.RED)
	_qte_marker.color = UIKit.GREEN if in_window else UIKit.RED


## The server ruled on the Golden Finger the local player was the victim of.
func ult_qte_end(outcome: String) -> void:
	if not _qte_on:
		return
	_qte_on = false
	if outcome == "blocked":
		_qte_title.text = "BLOCKED!"
		_qte_title.add_theme_color_override("font_color", UIKit.GREEN)
	elif outcome == "hit" and _qte_pressed != "early":
		_qte_title.text = "TOO LATE!"
		_qte_title.add_theme_color_override("font_color", UIKit.RED)
	_qte_sub.text = ""
	var tw := _qte.create_tween()
	tw.tween_interval(0.0 if outcome == "cancel" else 0.7)
	tw.tween_property(_qte, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func(): _qte.visible = false)


func _update_qte() -> void:
	if not _qte_on or _qte_pressed != "":
		return
	var ut := Net.server_time() - _qte_start
	var k := clampf((ut - _qte_from) / (_qte_to - _qte_from), 0.0, 1.0)
	_qte_marker.position.x = k * QTE_W - _qte_marker.size.x * 0.5


func _build_top() -> void:
	_timer_box = PanelContainer.new()
	_timer_box.add_theme_stylebox_override("panel", UIKit.box(Color(UIKit.INK, 0.82), 12, Color(0, 0, 0, 0.5), 4, Vector4(26, 4, 26, 6)))
	_timer_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_timer_box.position.y = 18
	_timer_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -6)
	_timer_box.add_child(v)
	_timer_lbl = UIKit.label("3:00", 46, UIKit.PAPER, UIKit.display(), HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_timer_lbl)
	_mode_lbl = UIKit.label("POKE PARTY", 17, UIKit.TANGERINE, UIKit.font("BarlowCondensed-ExtraBold"), HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_mode_lbl)
	_tag_lbl = UIKit.label("", 16, UIKit.PAPER, UIKit.font("BarlowCondensed-ExtraBold"), HORIZONTAL_ALIGNMENT_CENTER)
	_tag_lbl.visible = false
	v.add_child(_tag_lbl)
	_root.add_child(_timer_box)
	_timer_box.resized.connect(func(): _timer_box.position.x = (_root.size.x - _timer_box.size.x) / 2.0)
	_scores_box = VBoxContainer.new()
	_scores_box.add_theme_constant_override("separation", 4)
	_scores_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_scores_box.offset_left = -310
	_scores_box.offset_right = -22
	_scores_box.offset_top = 22
	_root.add_child(_scores_box)
	_conn = UIKit.label("", 15, UIKit.PAPER_DIM, UIKit.font("BarlowCondensed-ExtraBold"))
	_conn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_conn.offset_left = 24
	_conn.offset_top = -36
	_conn.offset_bottom = -12
	_conn.offset_right = 420
	_conn.add_theme_constant_override("outline_size", 5)
	_conn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_root.add_child(_conn)


func _build_bottom() -> void:
	var holder := VBoxContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	holder.offset_left = -190
	holder.offset_right = 190
	holder.offset_top = -132
	holder.offset_bottom = -40
	holder.add_theme_constant_override("separation", 3)
	_root.add_child(holder)
	_meter_lbl = UIKit.label("GOLDEN FINGER 0%", 15, GOLD, UIKit.font("BarlowCondensed-ExtraBold"), HORIZONTAL_ALIGNMENT_CENTER)
	_meter_lbl.add_theme_constant_override("outline_size", 5)
	_meter_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	holder.add_child(_meter_lbl)
	_meter = ProgressBar.new()
	_meter.show_percentage = false
	_meter.custom_minimum_size = Vector2(380, 16)
	_meter.max_value = 100
	_meter_fill = UIKit.box(GOLD, 7, Color.TRANSPARENT, 0, Vector4.ZERO)
	_meter.add_theme_stylebox_override("fill", _meter_fill)
	_meter.add_theme_stylebox_override("background", UIKit.box(Color(0.1, 0.08, 0.04, 0.75), 7, Color(GOLD, 0.6), 0, Vector4.ZERO))
	holder.add_child(_meter)
	holder.add_child(UIKit.spacer(4))
	var cap := UIKit.label("STAMINA", 14, UIKit.PAPER_DIM, UIKit.font("BarlowCondensed-ExtraBold"), HORIZONTAL_ALIGNMENT_CENTER)
	holder.add_child(cap)
	_stamina = ProgressBar.new()
	_stamina.show_percentage = false
	_stamina.custom_minimum_size = Vector2(380, 12)
	_stamina.max_value = 100
	_stamina_fill = UIKit.box(UIKit.TEAL, 6, Color.TRANSPARENT, 0, Vector4.ZERO)
	_stamina.add_theme_stylebox_override("fill", _stamina_fill)
	holder.add_child(_stamina)
	_swell_lbl = UIKit.label("", 22, Color(1.0, 0.62, 0.42), UIKit.font("BarlowCondensed-ExtraBold"), HORIZONTAL_ALIGNMENT_CENTER)
	_swell_lbl.add_theme_constant_override("outline_size", 7)
	_swell_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	_swell_lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_swell_lbl.offset_left = -480
	_swell_lbl.offset_right = 480
	_swell_lbl.offset_top = -168
	_swell_lbl.offset_bottom = -138
	_root.add_child(_swell_lbl)
	_hint = UIKit.label("", 15, Color(UIKit.PAPER, 0.6), null, HORIZONTAL_ALIGNMENT_CENTER)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_top = -30
	_hint.offset_bottom = -8
	_hint.offset_left = -520
	_hint.offset_right = 520
	_root.add_child(_hint)
	# item slot with the item's rendered icon
	_item_panel = PanelContainer.new()
	_item_panel.add_theme_stylebox_override("panel", _panel_box())
	_item_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_item_panel.offset_left = -340
	_item_panel.offset_top = -112
	_item_panel.offset_right = -24
	_item_panel.offset_bottom = -28
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	_item_panel.add_child(h)
	var slot := PanelContainer.new()
	slot.add_theme_stylebox_override("panel", UIKit.box(Color(1, 1, 1, 0.08), 12, Color(1, 1, 1, 0.15), 0, Vector4(4, 4, 4, 4)))
	h.add_child(slot)
	_item_icon = TextureRect.new()
	_item_icon.custom_minimum_size = Vector2(64, 64)
	_item_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_item_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	slot.add_child(_item_icon)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", -2)
	iv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(iv)
	_item_name = UIKit.label("No item", 22, UIKit.PAPER, UIKit.font("BarlowCondensed-ExtraBold"))
	iv.add_child(_item_name)
	_item_desc = UIKit.label("", 15, UIKit.PAPER_DIM)
	_item_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(_item_desc)
	_item_key = UIKit.label("", 15, UIKit.TANGERINE, UIKit.font("BarlowCondensed-ExtraBold"))
	iv.add_child(_item_key)
	_root.add_child(_item_panel)
	_powers_box = VBoxContainer.new()
	_powers_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_powers_box.offset_left = -340
	_powers_box.offset_right = -24
	_powers_box.offset_top = -250
	_powers_box.offset_bottom = -120
	_powers_box.alignment = BoxContainer.ALIGNMENT_END
	_powers_box.add_theme_constant_override("separation", 4)
	_root.add_child(_powers_box)


func _build_feed() -> void:
	_feed = VBoxContainer.new()
	_feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_feed.offset_left = 24
	_feed.offset_top = 24
	_feed.offset_right = 560
	_feed.add_theme_constant_override("separation", 4)
	_root.add_child(_feed)


func _build_center() -> void:
	_popup = UIKit.label("", 40, UIKit.MUSTARD, UIKit.display(), HORIZONTAL_ALIGNMENT_CENTER)
	# spans the screen width with margins and wraps, so long mode descriptions fit small windows
	_popup.anchor_left = 0.06
	_popup.anchor_right = 0.94
	_popup.anchor_top = 0.5
	_popup.anchor_bottom = 0.5
	_popup.offset_left = 0
	_popup.offset_right = 0
	_popup.offset_top = -250
	_popup.offset_bottom = -150
	_popup.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_popup.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_popup.add_theme_constant_override("outline_size", 12)
	_popup.add_theme_color_override("font_outline_color", Color(0.08, 0.08, 0.1, 0.9))
	_popup.modulate.a = 0
	_root.add_child(_popup)
	_count = UIKit.label("", 150, UIKit.PAPER, UIKit.display(), HORIZONTAL_ALIGNMENT_CENTER)
	_count.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_count.offset_left = -400
	_count.offset_right = 400
	_count.offset_top = -120
	_count.offset_bottom = 80
	_count.add_theme_constant_override("outline_size", 24)
	_count.add_theme_color_override("font_outline_color", Color(0.08, 0.08, 0.1))
	_count.pivot_offset = Vector2(400, 100)
	_root.add_child(_count)
	_banner = VBoxContainer.new()
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -600
	_banner.offset_right = 600
	_banner.offset_top = 130
	_banner.offset_bottom = 250
	_banner.add_theme_constant_override("separation", -8)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.pivot_offset = Vector2(600, 50)
	_banner.modulate.a = 0.0
	_banner_title = UIKit.label("", 62, GOLD, UIKit.display(), HORIZONTAL_ALIGNMENT_CENTER)
	_banner_title.add_theme_constant_override("outline_size", 18)
	_banner_title.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04))
	_banner.add_child(_banner_title)
	_banner_sub = UIKit.label("", 22, UIKit.PAPER, UIKit.font("Barlow-Bold"), HORIZONTAL_ALIGNMENT_CENTER)
	_banner_sub.add_theme_constant_override("outline_size", 8)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_banner.add_child(_banner_sub)
	_root.add_child(_banner)


func _build_board() -> void:
	_board = PanelContainer.new()
	_board.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_board.offset_left = -440
	_board.offset_right = 440
	_board.offset_top = -240
	_board.offset_bottom = 240
	_board.visible = false
	var v := VBoxContainer.new()
	_board.add_child(v)
	v.add_child(UIKit.title("SCOREBOARD", 34))
	v.add_child(_board_row(["", "PLAYER", "SCORE", "TAGS", "POKED", "GOLDEN", "PING"], UIKit.PAPER_DIM, 16))
	_board_rows = VBoxContainer.new()
	v.add_child(_board_rows)
	_root.add_child(_board)


func _board_row(cols: Array, color: Color, size := 21) -> HBoxContainer:
	var h := HBoxContainer.new()
	var widths := [36, 300, 90, 80, 90, 90, 80]
	for i in cols.size():
		var l := UIKit.label(str(cols[i]), size, color, UIKit.font("BarlowCondensed-ExtraBold") if i > 1 else UIKit.font("Barlow-Bold"))
		l.custom_minimum_size.x = widths[i]
		l.clip_text = i == 1
		if i > 1:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(l)
	return h


func _build_pause() -> void:
	_pause = ColorRect.new()
	(_pause as ColorRect).color = Color(0.05, 0.05, 0.07, 0.6)
	_pause.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.visible = false
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(center)
	var p := PanelContainer.new()
	center.add_child(p)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 380
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	v.add_child(UIKit.title("PAUSED", 40))
	v.add_child(UIKit.button("RESUME", _resume))
	v.add_child(UIKit.button("SETTINGS", func(): request_settings.emit()))
	v.add_child(UIKit.button("LEAVE MATCH", func(): request_leave.emit()))
	if Game.room.has("code") and Net.mode != "offline":
		v.add_child(UIKit.label("Room code: %s" % str(Game.room.code), 18, UIKit.MUSTARD, UIKit.font("BarlowCondensed-ExtraBold")))
	v.add_child(UIKit.label("The match keeps running while paused.", 15, UIKit.PAPER_DIM))
	_root.add_child(_pause)


# ================================================================ runtime

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("pause"):
		if _settings_open:
			return
		if _results and _results.visible:
			return
		if _pause.visible:
			_resume()
		else:
			_pause.visible = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			Audio.ui("ui_open")
			_pause.get_child(0).get_child(0).get_child(0).get_child(1).grab_focus()
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not is_blocking() and Game.phase in ["playing", "countdown"]:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


func _resume() -> void:
	_pause.visible = false
	Audio.ui("ui_close")
	if Game.phase in ["playing", "countdown"]:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(_dt: float) -> void:
	var tl := Game.time_left()
	if Game.phase == "countdown":
		var n := int(ceil(tl - 1.0))
		if n != _last_count and tl > 0.0:
			_last_count = n
			if n >= 1 and n <= 3:
				_show_count(str(n), UIKit.PAPER)
				Audio.play("vo_%d" % n, -2.0)
				Audio.play("ui_tick", -4.0)
			elif n == 0:
				_show_count("GO!", UIKit.TANGERINE)
				Audio.play("vo_go", -2.0)
				Audio.play("jingle_round_start", -6.0)
		_timer_lbl.text = _fmt(float(Game.match_info.get("duration", 180)))
	elif Game.phase == "playing":
		_timer_lbl.text = _fmt(tl) if not Game.overtime else "+" + _fmt(maxf(0.0, tl))
		var hurry := tl < 30.0 and not Game.overtime
		_timer_lbl.add_theme_color_override("font_color", UIKit.RED if (hurry and fmod(tl, 1.0) > 0.5) or Game.overtime else UIKit.PAPER)
		if hurry and not _hurry_said:
			_hurry_said = true
			Audio.play("vo_hurry_up", -2.0)
	_tag_lbl.visible = Game.double_time or Game.overtime or (_wild_kind != "" and Game.phase == "playing")
	if Game.overtime:
		_tag_lbl.text = "SUDDEN DEATH"
		_tag_lbl.add_theme_color_override("font_color", UIKit.RED)
	elif Game.double_time:
		_tag_lbl.text = "DOUBLE POINTS"
		_tag_lbl.add_theme_color_override("font_color", Color(1.0, 0.5, 0.8))
	elif _wild_kind != "":
		var left := maxf(0.0, _wild_until - Net.server_time())
		_tag_lbl.text = "%s  %ds" % [{"bighead": "BIG HEADS", "moon": "MOON GRAVITY", "turbo": "TURBO"}.get(_wild_kind, "WILD CARD"), int(ceil(left))]
		_tag_lbl.add_theme_color_override("font_color", Color(0.45, 0.85, 1.0))
	var lp := match_node.local_player if match_node else null
	if lp:
		_stamina.value = lp.stamina
		var col := UIKit.RED if lp.exhausted else (UIKit.GREEN if lp.has_power("drink") else (Color(0.6, 0.85, 1.0) if lp.has_power("slowed") else UIKit.TEAL))
		_stamina_fill.bg_color = col
		_update_meter(lp)
		_update_item(lp)
		_update_powers(lp)
		_update_swell(lp)
		_hint.text = _hint_text(lp)
	_board.visible = Input.is_action_pressed("scoreboard") and not is_blocking()
	if _board.visible:
		_fill_board()
	_update_qte()
	_update_conn()


## "Behind swollen 2 of 4. Get revenge on Boris or Bea to shrink it."
func _update_swell(lp: Player) -> void:
	var by := Game.swell_by(lp.id)
	_swell_lbl.visible = not by.is_empty() and not _qte.visible and Game.phase == "playing"
	if not _swell_lbl.visible:
		return
	var names := []
	for id in by:
		var n := Game.player_name(int(id))
		if not n in names:
			names.append(n)
	var who: String = names[0] if names.size() == 1 else ", ".join(names.slice(0, -1)) + " or " + names[-1]
	_swell_lbl.text = "Behind swollen %d of %d. Poke %s to shrink it." % [by.size(), RoomServer.SWELL_MAX, who]


func _update_meter(lp: Player) -> void:
	var m := clampi(lp.meter, 0, 100)
	_meter.value = lerpf(_meter.value, m, 0.25)
	var ready := m >= 100
	if ready:
		var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 130.0)
		_meter_fill.bg_color = GOLD.lerp(Color(1, 1, 0.8), k * 0.6)
		_meter_lbl.text = "GOLDEN FINGER READY!  [%s]" % Settings.binding_text("ultimate")
		_meter_lbl.add_theme_color_override("font_color", GOLD.lerp(Color.WHITE, k * 0.5))
	else:
		_meter_fill.bg_color = GOLD.darkened(0.15)
		_meter_lbl.text = "GOLDEN FINGER %d%%" % m
		_meter_lbl.add_theme_color_override("font_color", GOLD)
	if ready and not _ult_was_ready:
		ult_ready()
	_ult_was_ready = ready


func _update_conn() -> void:
	if _conn == null:
		return
	if Game.conn_state == "reconnecting":
		_conn.text = "RECONNECTING..."
		_conn.add_theme_color_override("font_color", UIKit.MUSTARD)
		return
	if Net.mode == "offline":
		_conn.text = "OFFLINE PRACTICE"
		_conn.add_theme_color_override("font_color", UIKit.PAPER_DIM)
		return
	if Net.mode in ["host", "dedicated"]:
		_conn.text = "HOSTING  |  room %s" % str(Game.room.get("code", ""))
		_conn.add_theme_color_override("font_color", UIKit.GREEN)
		return
	var ms := int(Net.rtt * 1000.0)
	_conn.text = "PING %d ms  |  room %s" % [ms, str(Game.room.get("code", ""))]
	_conn.add_theme_color_override("font_color", UIKit.GREEN if ms < 90 else (UIKit.MUSTARD if ms < 180 else UIKit.RED))


func _hint_text(lp: Player) -> String:
	if Game.phase != "playing":
		return ""
	if lp.state == Player.St.RAGDOLL:
		return "Ouch... getting up"
	if lp.state == Player.St.ULT:
		return ""
	if lp.exhausted:
		return "Out of breath! Stamina recovers faster standing still"
	if lp.state == Player.St.GUARD:
		return "Guarding your behind! Release %s to run" % Settings.binding_text("block")
	return "%s poke from behind  |  %s guard  |  %s fake  |  %s dodge  |  %s slide  |  %s sprint  |  %s item  |  %s Golden Finger" % [
		Settings.binding_text("poke"), Settings.binding_text("block"), Settings.binding_text("feint"), Settings.binding_text("dodge"),
		Settings.binding_text("crouch"), Settings.binding_text("sprint"), Settings.binding_text("use_item"), Settings.binding_text("ultimate")]


func _fmt(t: float) -> String:
	t = maxf(0.0, t)
	return "%d:%02d" % [int(t) / 60, int(t) % 60]


func _show_count(txt: String, col: Color) -> void:
	_count.text = txt
	_count.add_theme_color_override("font_color", col)
	_count.scale = Vector2(1.6, 1.6)
	_count.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_property(_count, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.5)
	tw.tween_property(_count, "modulate:a", 0.0, 0.2)


func _update_item(lp: Player) -> void:
	if lp.item == "" or not Match.ITEM_INFO.has(lp.item):
		_item_icon.texture = null
		_item_name.text = "No item"
		_item_desc.text = "Grab a floating power-up"
		_item_key.text = ""
		_item_panel.modulate.a = 0.55
	else:
		var info: Dictionary = Match.ITEM_INFO[lp.item]
		if _item_icon.get_meta("kind", "") != lp.item:
			_item_icon.set_meta("kind", lp.item)
			_item_icon.texture = PickupVisual.icon(lp.item)
			_item_icon.pivot_offset = Vector2(32, 32)
			_item_icon.scale = Vector2(0.4, 0.4)
			_item_icon.create_tween().tween_property(_item_icon, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_item_name.text = str(info.name).to_upper()
		_item_name.add_theme_color_override("font_color", info.color.lightened(0.2))
		_item_desc.text = info.desc
		_item_key.text = "[%s] use" % Settings.binding_text("use_item")
		_item_panel.modulate.a = 1.0
	if lp.item == "":
		_item_icon.set_meta("kind", "")


func _update_powers(lp: Player) -> void:
	var t := Net.server_time()
	var active := []
	for k in lp.powers:
		if lp.powers[k] > t and (Match.ITEM_INFO.has(k) or k == "slowed"):
			active.append(k)
	while _powers_box.get_child_count() > active.size():
		var c := _powers_box.get_child(_powers_box.get_child_count() - 1)
		_powers_box.remove_child(c)
		c.queue_free()
	while _powers_box.get_child_count() < active.size():
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		var ic := TextureRect.new()
		ic.custom_minimum_size = Vector2(30, 30)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		h.add_child(ic)
		var l := UIKit.label("", 17, UIKit.PAPER, UIKit.font("BarlowCondensed-ExtraBold"))
		l.custom_minimum_size.x = 150
		l.add_theme_constant_override("outline_size", 5)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		h.add_child(l)
		var pb := ProgressBar.new()
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(110, 10)
		pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(pb)
		_powers_box.add_child(h)
	for i in active.size():
		var k: String = active[i]
		var h: HBoxContainer = _powers_box.get_child(i)
		var info: Dictionary = Match.ITEM_INFO.get(k, {"name": "Chilled!", "color": Color(0.6, 0.88, 1.0)})
		var ic: TextureRect = h.get_child(0)
		if ic.get_meta("kind", "") != k:
			ic.set_meta("kind", k)
			ic.texture = PickupVisual.icon("ice" if k == "slowed" else k)
		(h.get_child(1) as Label).text = ("CHILLED (SLOW)" if k == "slowed" else str(info.name).to_upper()) + "  %ds" % ceili(lp.powers[k] - t)
		var pb: ProgressBar = h.get_child(2)
		pb.max_value = RoomServer.ICE_SLOW if k == "slowed" else RoomServer.ITEM_DURATION.get(k, 10.0)
		pb.value = lp.powers[k] - t
		pb.add_theme_stylebox_override("fill", UIKit.box(info.color, 5, Color.TRANSPARENT, 0, Vector4.ZERO))


func refresh_scores() -> void:
	if _scores_box == null:
		return
	for c in _scores_box.get_children():
		c.queue_free()
	var rank := 0
	var mine := _my_id()
	for p in Game.sorted_players():
		rank += 1
		var me := int(p.id) == mine
		var row := PanelContainer.new()
		var bg := Color(UIKit.TANGERINE, 0.9) if me else Color(UIKit.INK, 0.78)
		row.add_theme_stylebox_override("panel", UIKit.box(bg, 8, Color(0, 0, 0, 0.4), 3, Vector4(10, 3, 12, 4)))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		row.add_child(h)
		var chip := ColorRect.new()
		var cols := CharacterDB.colors_for(str(p.char), p.get("colors", {}))
		chip.color = cols.get("top", Color.WHITE)
		chip.custom_minimum_size = Vector2(8, 22)
		h.add_child(chip)
		var fc := UIKit.INK if me else UIKit.PAPER
		var nm := str(p.name)
		if int(p.id) == Game.golden_holder:
			nm += "  (GOLD)"
		if int(p.id) == Game.bounty_leader:
			nm += "  (BOUNTY)"
		var l := UIKit.label("%d. %s" % [rank, nm], 19, fc, UIKit.font("Barlow-Bold"))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		h.add_child(l)
		if p.get("away", false):
			h.add_child(UIKit.label("AWAY", 14, UIKit.MUSTARD, UIKit.font("BarlowCondensed-ExtraBold")))
		elif int(p.get("meter", 0)) >= 100:
			h.add_child(UIKit.label("GF!", 15, GOLD if not me else UIKit.INK, UIKit.font("BarlowCondensed-ExtraBold")))
		h.add_child(UIKit.label(str(p.score), 22, fc, UIKit.display()))
		_scores_box.add_child(row)
		if p.get("away", false):
			row.modulate.a = 0.5


func _fill_board() -> void:
	for c in _board_rows.get_children():
		c.queue_free()
	var rank := 0
	var mine := _my_id()
	for p in Game.sorted_players():
		rank += 1
		var ping := "BOT" if p.bot else ("AWAY" if p.get("away", false) else "%d" % int(p.get("ping", 0)))
		if int(p.id) == mine and Net.mode == "client":
			ping = "%d" % int(Net.rtt * 1000.0)
		elif not p.bot and Net.mode in ["host", "offline"] and int(p.pid) == Net.local_pid:
			ping = "HOST"
		var col := UIKit.TANGERINE if int(p.id) == mine else UIKit.PAPER
		_board_rows.add_child(_board_row([str(rank), str(p.name), str(p.score), str(p.get("tags", 0)), str(p.get("tagged", 0)),
			"%d%%" % int(p.get("meter", 0)), ping], col))


func feed(text: String) -> void:
	var l := UIKit.label(text, 18, UIKit.PAPER, UIKit.font("Barlow-Bold"))
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_feed.add_child(l)
	while _feed.get_child_count() > 6:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	var tw := l.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


func popup(text: String, color := UIKit.MUSTARD, hold := 1.0) -> void:
	_popup.text = text
	_popup.add_theme_color_override("font_color", color)
	_popup.add_theme_font_size_override("font_size", 40 if text.length() <= 34 else 28)
	_popup.pivot_offset = Vector2(_popup.size.x * 0.5, _popup.size.y)
	_popup.modulate.a = 1.0
	_popup.scale = Vector2(0.6, 0.6)
	var tw := _popup.create_tween()
	tw.tween_property(_popup, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(hold)
	tw.tween_property(_popup, "modulate:a", 0.0, 0.3)


## Large announcement under the timer (double points, sudden death, Golden Finger ready).
func banner(title: String, sub: String, color: Color, hold := 2.2) -> void:
	_banner_title.text = title
	_banner_title.add_theme_color_override("font_color", color)
	_banner_sub.text = sub
	_banner.modulate.a = 1.0
	_banner.scale = Vector2(1.5, 1.5)
	var tw := _banner.create_tween()
	tw.tween_property(_banner, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(hold)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.4)


func ult_ready() -> void:
	if _ult_was_ready:
		return
	_ult_was_ready = true
	banner("GOLDEN FINGER READY!", "Get close to anyone and press [%s]" % Settings.binding_text("ultimate"), GOLD, 1.8)
	Audio.play("ult_ready" if Audio.BANK.has("ult_ready") else "jingle_golden", -2.0)


## Letterbox + golden vignette while the local player is part of a Golden Finger finisher.
func cinematic(on: bool, attacker: bool) -> void:
	var bar := 90.0 if on else 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_letter_top, "offset_bottom", bar, 0.35).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(_letter_bot, "offset_top", -bar, 0.35).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(_vignette, "modulate:a", 1.0 if on else 0.0, 0.35)
	for c in [_scores_box, _item_panel, _powers_box, _feed, _timer_box, _hint, _swell_lbl, _meter.get_parent()]:
		tw.tween_property(c, "modulate:a", 0.0 if on else 1.0, 0.25)
	if on:
		banner("GOLDEN FINGER!", "You unleashed it!" if attacker else "Uh oh... block it!", GOLD, 1.4)
	elif _qte_on:
		ult_qte_end("cancel")


## Wild Card event started or ended ("" = ended): shown under the timer with a countdown.
func wild(kind: String, until: float) -> void:
	_wild_kind = kind
	_wild_until = until


func on_match_start(msg: Dictionary) -> void:
	_wild_kind = ""
	_mode_lbl.text = Game.MODE_NAMES.get(str(msg.mode), "POKE PARTY").to_upper()
	_hurry_said = false
	_last_count = -1
	_ult_was_ready = false
	if _results:
		_results.queue_free()
		_results = null
	refresh_scores()
	if Game.phase == "countdown":
		popup(Game.MODE_DESC.get(str(msg.mode), ""), UIKit.PAPER, 2.6)


func _on_phase(phase: String) -> void:
	if phase == "playing":
		refresh_scores()


# ================================================================ results

func _show_results(msg: Dictionary) -> void:
	_pause.visible = false
	cinematic(false, false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var st: Array = msg.get("standings", [])
	var mine := _my_id()
	var won := st.size() > 0 and int(st[0].id) == mine
	Audio.play("vo_time_over", -2.0)
	await get_tree().create_timer(1.6).timeout
	if not is_inside_tree():
		return
	if st.size() > 1 and int(st[0].score) == int(st[1].score):
		Audio.play("vo_tie", -2.0)
	else:
		Audio.play("vo_you_win" if won else "vo_you_lose", -2.0)
	Audio.play("jingle_victory" if won else "jingle_results", -4.0)
	_results = Control.new()
	_results.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_results)
	var shade := ColorRect.new()
	shade.color = Color(0.04, 0.04, 0.06, 0.0)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_results.add_child(shade)
	var gr := Gradient.new()
	gr.set_color(0, Color(0.04, 0.04, 0.06, 0.0))
	gr.set_color(1, Color(0.04, 0.04, 0.06, 0.85))
	var gt := GradientTexture2D.new()
	gt.gradient = gr
	gt.fill_from = Vector2(0.3, 0)
	gt.fill_to = Vector2(0.75, 0)
	var shade_tex := TextureRect.new()
	shade_tex.texture = gt
	shade_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade_tex.stretch_mode = TextureRect.STRETCH_SCALE
	shade_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_results.add_child(shade_tex)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	col.offset_left = -740
	col.offset_right = -70
	col.offset_top = 70
	col.offset_bottom = -50
	col.add_theme_constant_override("separation", 9)
	_results.add_child(col)
	var winner_name := str(st[0].name) if st.size() > 0 else "?"
	var head := UIKit.title("VICTORY!" if won else ("%s WINS!" % winner_name.to_upper()), 58, UIKit.MUSTARD if won else UIKit.PAPER)
	head.add_theme_font_override("font", UIKit.spray())
	col.add_child(head)
	var reason := str(msg.get("reason", "time"))
	var sub := "Final standings"
	if reason == "not_enough_players":
		sub = "Not enough players - match ended early."
	elif reason == "sudden_death":
		sub = "Decided in sudden death!"
	col.add_child(UIKit.label(sub, 20, UIKit.PAPER_DIM))
	col.add_child(UIKit.spacer(4))
	var medals := [UIKit.MUSTARD, Color("c7d0d8"), Color("d08a4e")]
	for i in st.size():
		var s: Dictionary = st[i]
		var row := PanelContainer.new()
		var me := int(s.id) == mine
		row.add_theme_stylebox_override("panel", UIKit.box(Color(UIKit.TANGERINE, 0.92) if me else Color(UIKit.INK, 0.86), 10, Color(0, 0, 0, 0.5), 4, Vector4(16, 7, 18, 7)))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		row.add_child(h)
		var fc := UIKit.INK if me else UIKit.PAPER
		var rank := UIKit.label(str(i + 1), 34, medals[i] if i < 3 and not me else fc, UIKit.display())
		rank.custom_minimum_size.x = 44
		h.add_child(rank)
		var nv := VBoxContainer.new()
		nv.add_theme_constant_override("separation", -4)
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nv.add_child(UIKit.label(str(s.name), 24, fc, UIKit.font("Barlow-Bold")))
		var stats := "%d tags  |  poked %d  |  best combo %d  |  Golden Fingers %d  |  dodges %d  |  blocks %d" % [int(s.tags),
			int(s.tagged), int(s.best_combo), int(s.get("ults", 0)), int(s.get("dodges", 0)), int(s.get("blocks", 0))]
		nv.add_child(UIKit.label(stats, 15, Color(fc, 0.75)))
		h.add_child(nv)
		h.add_child(UIKit.label(str(s.score), 38, fc, UIKit.display()))
		col.add_child(row)
		UIKit.pop_in(row, 0.15 * i)
	col.add_child(UIKit.spacer(10))
	for line in _awards(st):
		col.add_child(UIKit.label(line, 18, UIKit.PAPER, UIKit.font("Barlow-Bold")))
	col.add_child(UIKit.spacer(6))
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	col.add_child(btns)
	if Game.is_room_host():
		var b := UIKit.accent_button("BACK TO LOBBY", func(): request_lobby.emit())
		btns.add_child(b)
		b.grab_focus.call_deferred()
	else:
		btns.add_child(UIKit.label("Waiting for the host...", 18, UIKit.PAPER_DIM))
	btns.add_child(UIKit.button("LEAVE", func(): request_leave.emit()))
	var tw := shade.create_tween()
	tw.tween_property(shade, "color:a", 0.25, 0.5)


## MVP and fun awards from the server's final stats.
func _awards(st: Array) -> Array:
	if st.is_empty():
		return []
	var lines := []
	lines.append("MVP: %s  (%d pts)" % [st[0].name, int(st[0].score)])
	var cats := [["tagged", "Jumpiest Pants"], ["best_combo", "Combo King"], ["ults", "Golden Finger Master"], ["dodges", "Untouchable"],
		["items", "Snack Addict"]]
	for c in cats:
		var best: Dictionary = st[0]
		for s in st:
			if int(s.get(c[0], 0)) > int(best.get(c[0], 0)):
				best = s
		var v := int(best.get(c[0], 0))
		if v >= (2 if c[0] == "best_combo" else 1):
			lines.append("%s: %s  (%d)" % [c[1], best.name, v])
	return lines
