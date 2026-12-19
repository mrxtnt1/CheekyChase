class_name UltCinematic
extends Node3D
## Presentation of a server-confirmed Golden Finger finisher, run on every client from the server's
## start time: golden aura on the attacker's hand, slowed poke, then at the impact moment either the
## hit (flash + shockwave + score pop-ups) or, if the victim blocked it in time, the block (the finger
## bounces off and the attacker is shoved away). The impact waits for the server's ruling.
## Only the two involved players get the cinematic camera and letterbox; everyone else keeps
## full control and just sees the in-world effects.
## Two scenes, picked by the server (msg.scene) so everyone sees the same one, both with the contact
## exactly at `impact`. Clothed cartoon slapstick: every jab lands on the seat of the pants.
##   0 "LICK & STICK": the attacker gives the finger a long, gross lick (close-up), then the jab.
##   1 "FINGER GUN":   both hands clasped finger-gun style, a sneaky crouch, a lunge, and the victim
##                     rockets into the air spinning and yelping.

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
var scene := 0
var _slurped := false
var _spat := 0
var _trail_t := 0.0
var _yelped := false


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
	scene = int(msg.get("scene", 0))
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
	_title(a, "LICK & STICK" if scene == 0 else "FINGER GUN", Color(1.0, 0.95, 0.8), 1.4, -0.32, 0.55)
	Vfx.shockwave(arena, a.global_position + Vector3.UP * 0.05, GOLD, 2.5, 0.4)


func _process(dt: float) -> void:
	if _finished:
		return
	if not is_instance_valid(a) or not is_instance_valid(v):
		_finish()
		return
	var ut := Net.server_time() - start
	var tip := _tip()
	_scene_beats(ut, dt)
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
		var yaw := vyaw + PI * 0.5 + ut * 0.25
		var pitch := -0.16 - 0.1 * zoom_out
		if scene == 0:
			# close-up on the attacker's face for the lick, from the front-side, then back to the wide shot
			var close := smoothstep(0.3, 0.6, ut) * (1.0 - smoothstep(impact - 0.5, impact - 0.25, ut))
			var face := a.visual.bone_global_position("Head") + Vector3.UP * 0.05
			mid = mid.lerp(face, close)
			dist = lerpf(dist, 1.6, close)
			fov = lerpf(fov, 46.0, close)
			yaw = lerp_angle(yaw, vyaw + PI * 0.62, close)   # 3/4 front from the side: the victim stands in front
			pitch = lerpf(pitch, -0.05, close)
		elif _impacted and outcome == "hit":
			# follow the rocketing victim up, looking up at them
			var up := smoothstep(impact, impact + 0.4, ut)
			mid = mid.lerp(v.global_position + Vector3.UP * 0.9, up)
			dist += 1.4 * up
			pitch = lerpf(pitch, 0.18, up * (1.0 - zoom_out * 0.6))
		arena.camera_rig.cine_set(mid, yaw, pitch, dist, fov)
	if ut >= dur + 0.15:
		_finish()


## Where the golden glow sits: the licked middle finger (scene 0) or between the clasped hands (scene 1).
func _tip() -> Vector3:
	if scene == 1:
		return (a.visual.bone_global_position("index_03_l") + a.visual.bone_global_position("index_03_r")) * 0.5
	return a.visual.bone_global_position("middle_03_r") if Net.server_time() - start < impact - 0.35 else a.visual.fingertip()


## Scene-specific sounds and effects (run on every client).
func _scene_beats(ut: float, dt: float) -> void:
	if scene == 0:
		if not _slurped and ut >= 0.55:
			_slurped = true
			Audio.play_at("slurp", a.visual.bone_global_position("Head"), 1.0, 1.0, 0.05)
			a.visual.set_expression("lick", true, 0.95)
		# a couple of glistening drips flicked off the finger after each lick
		if _spat < 2 and ut >= [0.92, 1.2][_spat]:
			Vfx.spit(arena, _tip())
			_spat += 1
	elif _impacted and outcome == "hit":
		if not _yelped:
			_yelped = true
			Audio.play_at("rocket", v.global_position + Vector3.UP, 0.0)
			Audio.play_at("yelp", v.global_position + Vector3.UP * 1.5, 1.0, 1.0, 0.1)
		# tumbling three full turns in the air (ends facing the same way), with a smoky trail
		var k := clampf((ut - impact) / 1.3, 0.0, 1.0)
		v.cine_spin = TAU * 3.0 * (1.0 - pow(1.0 - k, 2.0))
		if k < 1.0:
			_trail_t -= dt
			if _trail_t <= 0.0:
				_trail_t = 0.05
				Vfx.rocket_trail(arena, v.visual.rear_zone_center())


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
func _title(p: Player, text: String, color: Color, hold: float, offset := 0.0, size := 1.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = load("res://assets/fonts/Bungee-Regular.ttf")
	l.font_size = int(96 * size)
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
	if is_instance_valid(v):
		v.cine_spin = 0.0
	if _involved and is_instance_valid(arena):
		arena.camera_rig.cine_end()
		if arena.hud:
			arena.hud.cinematic(false, false)
	queue_free()
