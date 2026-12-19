class_name UltCinematic
extends Node3D
## Presentation of a server-confirmed Golden Finger finisher, run on every client from the server's
## start time: golden aura on the attacker's hand, slowed poke, then at the impact moment either the
## hit (flash + shockwave + score pop-ups) or, if the victim blocked it in time, the block (the finger
## bounces off and the attacker is shoved away). The impact waits for the server's ruling.
## Only the two involved players get the cinematic camera and letterbox; everyone else keeps
## full control and just sees the in-world effects.

const GOLD := Color(1.0, 0.8, 0.2)

var arena: Match
var a: Player
var v: Player
var start := 0.0
var dur := 3.0
var impact := 1.9
var vyaw := 0.0
var gain := 15
var loss := 0
var outcome := ""                # "" until the server rules: "hit" | "blocked" | "cancel"
var _outcome_t := 0.0
var _impacted := false
var _aura_t := 0.0
var _light: OmniLight3D
var _involved := false
var _finished := false


func setup(m: Match, attacker: Player, victim: Player, msg: Dictionary) -> void:
	arena = m
	a = attacker
	v = victim
	start = float(msg.start)
	dur = float(msg.dur)
	impact = float(msg.impact)
	vyaw = float(msg.yaw)
	gain = int(msg.get("gain", 15))
	loss = int(msg.get("loss", 0))
	name = "UltCinematic"


## The server ruled: hit (with the final points), blocked or cancelled.
func resolve(result: String, msg: Dictionary) -> void:
	if outcome != "":
		return
	outcome = result
	_outcome_t = Net.server_time() - start
	if result == "hit":
		gain = int(msg.get("gain", gain))
		loss = int(msg.get("loss", loss))


func _ready() -> void:
	_light = OmniLight3D.new()
	_light.light_color = GOLD
	_light.light_energy = 0.0
	_light.omni_range = 4.0
	_light.shadow_enabled = false
	add_child(_light)
	_involved = arena.local_player != null and (arena.local_player == a or arena.local_player == v)
	if _involved:
		arena.camera_rig.cine_begin()
		if arena.hud:
			arena.hud.cinematic(true, arena.local_player == a)
	Audio.play_at("ult_start" if Audio.BANK.has("ult_start") else "jingle_golden", a.global_position + Vector3.UP, 0.0)
	_title(a, "GOLDEN FINGER!", GOLD, 1.6)
	Vfx.shockwave(arena, a.global_position + Vector3.UP * 0.05, GOLD, 2.5, 0.4)


func _process(dt: float) -> void:
	if _finished:
		return
	if not is_instance_valid(a) or not is_instance_valid(v):
		_finish()
		return
	var ut := Net.server_time() - start
	var tip := a.visual.fingertip()
	_light.global_position = tip
	if ut > 0.25 and (ut < impact or outcome == ""):
		_aura_t -= dt
		if _aura_t <= 0.0:
			_aura_t = 0.045
			Vfx.sparkle(arena, tip, GOLD)
		_light.light_energy = lerpf(_light.light_energy, 3.0, minf(1.0, dt * 4.0))
	elif _impacted:
		_light.light_energy = move_toward(_light.light_energy, 0.0, dt * 5.0)
	if not _impacted and ut >= impact and outcome != "":
		_impacted = true
		if outcome == "hit":
			_do_impact()
		elif outcome == "blocked":
			_do_block()
	# blocked or cancelled: wrap up early; no ruling at all (lost connection): give up after a while
	if (outcome == "blocked" and ut >= maxf(impact, _outcome_t) + 0.9) or outcome == "cancel" \
			or (outcome == "" and ut > impact + 1.5):
		_finish()
		return
	if _involved:
		var mid := (a.global_position + v.global_position) * 0.5 + Vector3.UP * 1.1
		if _impacted:
			mid = mid.lerp(v.global_position + Vector3.UP * 1.3, clampf((ut - impact) / 0.5, 0.0, 1.0))
		var zoom_in := smoothstep(impact - 0.7, impact, ut)
		var zoom_out := smoothstep(impact + 0.1, dur, ut)
		var dist := 3.7 - 1.0 * zoom_in + 1.3 * zoom_out
		var fov := 58.0 - 8.0 * zoom_in + 12.0 * zoom_out
		arena.camera_rig.cine_set(mid, vyaw + PI * 0.5 + ut * 0.25, -0.16 - 0.1 * zoom_out, dist, fov)
	if ut >= dur + 0.15:
		_finish()


func _do_impact() -> void:
	var seat := v.visual.rear_zone_center()
	Vfx.golden_impact(arena, seat)
	Vfx.shockwave(arena, v.global_position + Vector3.UP * 0.05, GOLD, 5.5, 0.6)
	Audio.play_at("poke_hit", seat, 2.0, 0.8)
	Audio.play_at("ult_impact" if Audio.BANK.has("ult_impact") else "whoosh_big", seat, 0.0)
	Audio.play_at("slide_whistle_up", v.global_position + Vector3.UP * 1.5, 0.0)
	v.visual.set_expression("surprised", true, 2.4)
	arena._exclaim(v)
	_title(a, "+%d" % gain, GOLD, 1.4, 0.3)
	_title(v, "-%d" % loss if loss > 0 else "-0", Color(1.0, 0.4, 0.35), 1.4, 0.3)
	var lp := arena.local_player
	if lp:
		if _involved:
			arena.camera_rig.add_trauma(0.75)
		else:
			var d := lp.global_position.distance_to(seat)
			if d < 14.0:
				arena.camera_rig.add_trauma(0.3 * (1.0 - d / 14.0))
	if arena.hud:
		arena.hud.refresh_scores()
		if lp == a:
			arena.hud.popup("+%d  GOLDEN FINGER!" % gain, GOLD, 1.6)
		elif lp == v:
			arena.hud.popup("-%d  GOLDEN FINGERED by %s!" % [loss, a.display_name], Color(1, 0.45, 0.4), 1.6)


func _do_block() -> void:
	var seat := v.visual.rear_zone_center()
	Vfx.impact(arena, seat, Color(1.0, 0.6, 0.2))
	Vfx.shockwave(arena, v.global_position + Vector3.UP * 0.05, Color(1.0, 0.6, 0.2), 3.5, 0.4)
	Audio.play_at("bonk", seat, 0.0, 0.9)
	Audio.play_at("boing", seat, -2.0)
	Audio.play_at("wah_wah", a.global_position + Vector3.UP, -4.0)
	_title(v, "BLOCKED!", Color(1.0, 0.65, 0.25), 1.2)
	a.visual.set_expression("surprised", true, 1.6)
	if _involved:
		arena.camera_rig.add_trauma(0.5)
	if arena.hud:
		var lp := arena.local_player
		if lp == v:
			arena.hud.popup("GOLDEN FINGER BLOCKED!", Color(1.0, 0.75, 0.3), 1.6)
		elif lp == a:
			arena.hud.popup("BLOCKED! %s shoved your Golden Finger away!" % v.display_name, Color(1, 0.45, 0.4), 1.6)


## Floating 3D text over a character (visible to every client).
func _title(p: Player, text: String, color: Color, hold: float, offset := 0.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = load("res://assets/fonts/Bungee-Regular.ttf")
	l.font_size = 96
	l.pixel_size = 0.0035
	l.outline_size = 24
	l.modulate = color
	l.outline_modulate = Color(0.12, 0.07, 0.02)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = false
	l.position = Vector3(0, 2.55 + offset, 0)
	l.scale = Vector3.ONE * 0.2
	p.add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector3.ONE * 1.15, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector3.ONE, 0.08)
	tw.tween_interval(hold)
	tw.parallel().tween_property(l, "position:y", l.position.y + 0.5, hold)
	tw.tween_property(l, "modulate:a", 0.0, 0.3)
	tw.tween_callback(l.queue_free)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _involved and is_instance_valid(arena):
		arena.camera_rig.cine_end()
		if arena.hud:
			arena.hud.cinematic(false, false)
	queue_free()
