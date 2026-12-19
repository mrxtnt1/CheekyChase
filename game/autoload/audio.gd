extends Node
## Audio manager: buses, sound banks with random variations, pooled 2D/3D players, music and ambience.

const A := "res://assets/audio/"

## name -> list of files (random pick). 3D sounds and 2D sounds share the bank.
var BANK := {
	"step_concrete": _seq("sfx/footsteps/step_concrete_%d.ogg", 5),
	"step_grass": _seq("sfx/footsteps/step_grass_%d.ogg", 5),
	"step_wood": _seq("sfx/footsteps/step_wood_%d.ogg", 5),
	"step_carpet": _seq("sfx/footsteps/step_carpet_%d.ogg", 5),
	"step_metal": _seq("sfx/impacts/tin_%d.ogg", 3),
	"land": _seq("sfx/impacts/soft_%d.ogg", 5),
	"land_heavy": _seq("sfx/impacts/soft_heavy_%d.ogg", 3),
	"poke_hit": ["synth/pop.wav"],
	"poke_blocked": ["synth/bonk.wav"],
	"metal_hit": _seq("sfx/impacts/metal_%d.ogg", 5),
	"metal_heavy": _seq("sfx/impacts/metal_heavy_%d.ogg", 3),
	"wood_hit": _seq("sfx/impacts/wood_%d.ogg", 3),
	"plank": _seq("sfx/impacts/plank_%d.ogg", 3),
	"light_hit": _seq("sfx/impacts/light_%d.ogg", 5),
	"cloth": _seq("sfx/foley/cloth_%d.ogg", 4, 1),
	"door_open": _seq("sfx/foley/door_open_%d.ogg", 2, 1),
	"door_close": _seq("sfx/foley/door_close_%d.ogg", 2, 1),
	"creak": ["sfx/foley/creak_1.ogg"],
	"powerup": ["sfx/pickups/powerup_1.ogg", "sfx/pickups/powerup_2.ogg"],
	"spring": ["sfx/pickups/spring.ogg"],
	"pep": ["sfx/pickups/pep.ogg"],
	"multiplier": ["sfx/pickups/multiplier.ogg"],
	"zap": ["sfx/pickups/zap.ogg"],
	"slide_whistle_up": ["synth/slide_whistle_up.wav"],
	"slide_whistle_down": ["synth/slide_whistle_down.wav"],
	"boing": ["synth/boing.wav"],
	"bonk": ["synth/bonk.wav"],
	"honk": ["synth/honk.wav", "synth/honk_low.wav"],
	"whoosh": ["synth/whoosh.wav"],
	"whoosh_big": ["synth/whoosh_big.wav"],
	"pop": ["synth/pop.wav"],
	"wah_wah": ["synth/wah_wah.wav"],
	"yoink": ["synth/yoink.wav"],
	"slide_scrape": ["synth/slide_scrape.wav"],
	"slurp": ["synth/slurp.wav"],
	"yelp": ["synth/yelp.wav"],
	"rocket": ["synth/rocket.wav"],
	"ding_1": ["synth/ding_1.wav"],
	"ding_2": ["synth/ding_2.wav"],
	"ding_3": ["synth/ding_3.wav"],
	"ui_click": ["ui/click.ogg"],
	"ui_hover": ["ui/rollover.ogg"],
	"ui_confirm": ["ui/confirm.ogg"],
	"ui_back": ["ui/back.ogg"],
	"ui_error": ["ui/error.ogg"],
	"ui_toggle": ["ui/toggle.ogg"],
	"ui_tick": ["ui/tick.ogg"],
	"ui_open": ["ui/swoosh_in.ogg"],
	"ui_close": ["ui/swoosh_out.ogg"],
	"ui_drop": ["ui/drop.ogg"],
	"vo_1": ["voice/1.ogg"], "vo_2": ["voice/2.ogg"], "vo_3": ["voice/3.ogg"], "vo_go": ["voice/go.ogg"],
	"vo_ready": ["voice/ready.ogg"], "vo_final_round": ["voice/final_round.ogg"], "vo_game_over": ["voice/game_over.ogg"],
	"vo_time_over": ["voice/time_over.ogg"], "vo_hurry_up": ["voice/hurry_up.ogg"], "vo_you_win": ["voice/you_win.ogg"],
	"vo_you_lose": ["voice/you_lose.ogg"], "vo_congratulations": ["voice/congratulations.ogg"], "vo_tie": ["voice/its_a_tie.ogg"],
	"vo_power_up": ["voice/power_up.ogg"], "vo_combo": ["voice/f_combo.ogg"], "vo_combo_breaker": ["voice/f_combo_breaker.ogg"],
	"vo_winner": ["voice/f_winner.ogg"], "vo_sudden_death": ["voice/f_sudden_death.ogg"], "vo_flawless": ["voice/f_flawless_victory.ogg"],
	"vo_prepare": ["voice/f_prepare_yourself.ogg"],
	"jingle_victory": ["jingles/victory_sax.ogg"], "jingle_lose": ["jingles/lose_sax.ogg"], "jingle_round_start": ["jingles/round_start.ogg"],
	"jingle_ready": ["jingles/lobby_ready.ogg"], "jingle_results": ["jingles/results.ogg"], "jingle_leader": ["jingles/leader.ogg"],
	"jingle_golden": ["jingles/golden_boot.ogg"],
}

const MUSIC := {
	"menu": "music/local_forecast_elevator.ogg",
	"lobby": "music/fluffing_a_duck.ogg",
	"match_a": "music/sneaky_snitch.ogg",
	"match_b": "music/monkeys_spinning_monkeys.ogg",
}

var _cache := {}
var _pool2d: Array[AudioStreamPlayer] = []
var _pool3d: Array[AudioStreamPlayer3D] = []
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_current := ""
var _amb: Array[AudioStreamPlayer] = []
var _headless := false


static func _seq(pattern: String, count: int, start := 0) -> Array:
	var r := []
	for i in range(start, start + count):
		r.append(pattern % i)
	return r


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_headless = DisplayServer.get_name() == "headless"
	_setup_buses()
	for i in 16:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool2d.append(p)
	for i in 32:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = "SFX"
		p3.unit_size = 6.0
		p3.max_distance = 60.0
		p3.attenuation_filter_cutoff_hz = 6000
		p3.attenuation_filter_db = -12
		p3.panning_strength = 0.8
		add_child(p3)
		_pool3d.append(p3)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for m in [_music_a, _music_b]:
		m.bus = "Music"
		add_child(m)
	for i in 2:
		var a := AudioStreamPlayer.new()
		a.bus = "Ambience"
		add_child(a)
		_amb.append(a)
	Settings.apply_audio()


func _setup_buses() -> void:
	for bus in ["Music", "SFX", "Ambience", "Voice", "UI"]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus)
			AudioServer.set_bus_send(idx, "Master")
	# gentle limiter on master so chaotic moments don't clip
	var master := AudioServer.get_bus_index("Master")
	if AudioServer.get_bus_effect_count(master) == 0:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		AudioServer.add_bus_effect(master, lim)
	# a little room reverb on SFX for outdoor slap-back
	var sfx := AudioServer.get_bus_index("SFX")
	if AudioServer.get_bus_effect_count(sfx) == 0:
		var rev := AudioEffectReverb.new()
		rev.room_size = 0.35
		rev.damping = 0.6
		rev.wet = 0.08
		rev.dry = 1.0
		AudioServer.add_bus_effect(sfx, rev)


func stream(path: String) -> AudioStream:
	if _cache.has(path):
		return _cache[path]
	var full := A + path
	var s: AudioStream = load(full) if ResourceLoader.exists(full) else null
	_cache[path] = s
	return s


func _pick(name: String) -> AudioStream:
	var files: Array = BANK.get(name, [])
	if files.is_empty():
		push_warning("Audio: unknown sound '%s'" % name)
		return null
	return stream(files[randi() % files.size()])


func play(name: String, volume_db := 0.0, pitch := 1.0, pitch_var := 0.06, bus := "") -> void:
	if _headless:
		return
	var s := _pick(name)
	if s == null:
		return
	var p: AudioStreamPlayer = null
	for c in _pool2d:
		if not c.playing:
			p = c
			break
	if p == null:
		p = _pool2d[randi() % _pool2d.size()]
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch * (1.0 + randf_range(-pitch_var, pitch_var))
	if bus != "":
		p.bus = bus
	elif name.begins_with("ui_"):
		p.bus = "UI"
	elif name.begins_with("vo_"):
		p.bus = "Voice"
	else:
		p.bus = "SFX"
	p.play()


func ui(name: String) -> void:
	play(name if name.begins_with("ui_") else "ui_" + name, -2.0, 1.0, 0.03, "UI")


func play_at(name: String, pos: Vector3, volume_db := 0.0, pitch := 1.0, pitch_var := 0.08, max_dist := 60.0) -> void:
	if _headless:
		return
	var s := _pick(name)
	if s == null:
		return
	var p: AudioStreamPlayer3D = null
	for c in _pool3d:
		if not c.playing:
			p = c
			break
	if p == null:
		p = _pool3d[randi() % _pool3d.size()]
	p.stream = s
	p.global_position = pos
	p.volume_db = volume_db
	p.max_distance = max_dist
	p.pitch_scale = pitch * (1.0 + randf_range(-pitch_var, pitch_var))
	p.play()


func play_music(key: String, fade := 1.5) -> void:
	if _headless or key == _music_current:
		return
	_music_current = key
	var from := _music_a if _music_a.playing else _music_b
	var to := _music_b if from == _music_a else _music_a
	if key != "" and MUSIC.has(key):
		var s := stream(MUSIC[key])
		if s is AudioStreamOggVorbis or s is AudioStreamMP3:
			s.loop = true
		to.stream = s
		to.volume_db = -40
		to.play()
		create_tween().tween_property(to, "volume_db", -6.0, fade)
	if from.playing:
		var tw := create_tween()
		tw.tween_property(from, "volume_db", -50.0, fade)
		tw.tween_callback(from.stop)


func stop_music(fade := 1.0) -> void:
	play_music("", fade)


func set_music_duck(amount_db: float) -> void:
	var idx := AudioServer.get_bus_index("Music")
	if idx >= 0:
		var base := linear_to_db(max(float(Settings.data.audio.music), 0.0001))
		AudioServer.set_bus_volume_db(idx, base + amount_db)


func play_ambience(on := true) -> void:
	if _headless:
		return
	# birds only: the old wind/traffic noise loop sounded like sea surf and was removed
	var files := ["ambience/birds_loop.wav"]
	var vols := [-14.0]
	for i in files.size():
		var a := _amb[i]
		if on:
			# looping is set in the .wav import settings (edit/loop_mode), which also works for
			# compressed (QOA) data and for the browser's sample playback
			var s := stream(files[i]) as AudioStreamWAV
			if s:
				a.stream = s
				a.volume_db = -40
				a.play()
				create_tween().tween_property(a, "volume_db", vols[i], 2.0)
		elif a.playing:
			var tw := create_tween()
			tw.tween_property(a, "volume_db", -50.0, 1.0)
			tw.tween_callback(a.stop)
