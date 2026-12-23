extends Node
## Automated play test driven from the command line:
##   --autotest=practice [--mode=brawl] [--difficulty=0..2] [--shots=DIR] [--secs=N]   offline match, local player on autopilot
##       [--ultcine=0|1|-1]  keep charging the local player's Golden Finger, fire it at whoever is near and
##                           save frames through each cinematic to --shots (scene forced; -1 = random)
##       [--swell=N]  start N sizes swollen, so there is someone to take revenge on
##       [--wild=bighead|moon|turbo]  force that Wild Card event, starting 3 s into the match
##   --autotest=host --port=P                                       desktop host, waits for a client, starts match
##   --autotest=join --addr=A --port=P [--code=ABCD]                joins (WebSocket), plays on autopilot
##   --autotest=server_create --addr=ws://H:P                       creates a room on a dedicated server, prints the code
## --name=X sets the nickname (two instances share one settings file).
## Prints a machine-readable summary line "AUTOTEST RESULT ..." and quits.

var main
var role := "practice"
var shots_dir := ""
var max_secs := 75.0
var stats := {"tagged": 0, "blocked": 0, "dodged": 0, "picked": 0, "used": 0, "snaps": 0, "tripped": 0, "golden": 0, "errors": 0,
	"ult": 0, "ult_ready": 0, "ult_denied": 0, "ult_hit": 0, "ult_blocked": 0, "guarded": 0, "shielded": 0, "double_time": 0, "overtime": 0, "away": 0, "back": 0, "swell": 0}
var _code := ""
var _t := 0.0
var _shot_t := 0.0
var _shot_n := 0
var _started := false
var _done := false
var _port := 7360
var _addr := "127.0.0.1"
var _mode := "brawl"
var _difficulty := 2
var _fps_samples: Array[float] = []
var _ultcine := -2              # -2 off; otherwise the forced scene (-1 random)
var _ult_shot_times := []        # pending [server_time, label]
var _ult_try_t := 0.0
var _ult_imgs := []


func begin(m, args: Array) -> void:
	main = m
	for a in args:
		if a.begins_with("--autotest="):
			role = a.substr(11)
		elif a.begins_with("--shots="):
			shots_dir = a.substr(8)
		elif a.begins_with("--secs="):
			max_secs = float(a.substr(7))
		elif a.begins_with("--port="):
			_port = int(a.substr(7))
		elif a.begins_with("--addr="):
			_addr = a.substr(7)
		elif a.begins_with("--mode="):
			_mode = a.substr(7)
		elif a.begins_with("--difficulty="):
			_difficulty = clampi(int(a.substr(13)), 0, 2)
		elif a.begins_with("--code="):
			_code = a.substr(7)
		elif a.begins_with("--wild="):
			RoomServer.debug_wild = a.substr(7)
		elif a.begins_with("--swell="):
			RoomServer.debug_swell = int(a.substr(8))
		elif a.begins_with("--ultcine="):
			_ultcine = int(a.substr(10))
			RoomServer.debug_scene = _ultcine
	if shots_dir != "":
		DirAccess.make_dir_recursive_absolute(shots_dir)
	main.autopilot = true
	Game.event.connect(_on_event)
	Game.results.connect(_on_results)
	Game.error.connect(func(t):
		stats.errors += 1
		print("AUTOTEST error: ", t))
	Net.connection_failed.connect(func(r):
		print("AUTOTEST connection_failed: ", r)
		_finish(false))
	print("AUTOTEST begin role=%s mode=%s" % [role, _mode])
	await get_tree().create_timer(1.0).timeout
	var settings := {"mode": _mode, "duration": 60, "bots": 3, "difficulty": _difficulty, "powerups": 3}
	match role:
		"practice":
			main.start_practice(settings)
		"host":
			settings.bots = 3
			main.host_lan(_port, settings)
		"join":
			if _code == "":
				Net.join(_addr, _port, Game.profile(), {"t": "quick"})
			else:
				main.join_room(Net.normalize_url(_addr, _port), _code)
		"server_create":
			settings.bots = 3
			Net.join(_addr, _port, Game.profile(), {"t": "create", "settings": settings})


func _on_event(msg: Dictionary) -> void:
	var t: String = msg.t
	if t == "snap":
		stats.snaps += 1
		return
	if stats.has(t):
		stats[t] += 1
	if t == "ult" and _ultcine > -2 and shots_dir != "" and int(msg.a) == Game.my_id:
		var st := float(msg.start)
		var n: int = stats.ult
		for k in [0.15, 0.5, 0.75, 1.0, 1.25, 1.55, 1.8, 1.95, 2.15, 2.4, 2.7, 3.1, 3.45]:
			if k < float(msg.dur) + 0.1:
				_ult_shot_times.append([st + k, "ult%d_s%d_%.2f" % [n, int(msg.get("scene", 0)), k]])
	if t in ["tagged", "blocked", "picked", "used", "tripped", "golden", "host", "left", "ult", "ult_denied", "ult_hit", "ult_blocked", "guarded", "shielded", "double_time", "overtime", "away", "back", "swell"]:
		print("AUTOTEST event ", t, " ", JSON.stringify(_short(msg)))


func _short(msg: Dictionary) -> Dictionary:
	var d := msg.duplicate()
	for k in d.keys():
		if typeof(d[k]) == TYPE_VECTOR3:
			d[k] = "v3"
	return d


func _process(dt: float) -> void:
	if _done:
		return
	_t += dt
	if role == "server_create" and _code == "" and str(Game.room.get("code", "")) != "":
		_code = str(Game.room.code)
		print("AUTOTEST room_code %s" % _code)
	if role in ["host", "server_create"] and not _started and Game.phase == "lobby" and Game.players.size() >= 5:
		# 1 host + 1 remote client + 3 bots = a full 5-player room
		var all_ready := true
		for p in Game.players.values():
			if not p.bot and int(p.pid) != Net.local_pid and not p.ready:
				all_ready = false
		if all_ready:
			_started = true
			print("AUTOTEST host starting match with %d players" % Game.players.size())
			Net.send({"t": "start"})
	if role == "join" and Game.phase == "lobby" and Game.players.has(Game.my_id) and not Game.players[Game.my_id].ready:
		Net.send({"t": "ready", "v": true})
	if Game.phase == "playing" and _ultcine > -2:
		_drive_ult(dt)
	if Game.phase == "playing":
		_observe_sync()
		_fps_samples.append(Engine.get_frames_per_second())
		_diag_t += dt
		if _diag_t > 10.0:
			_diag_t = 0.0
			_diag()
		if shots_dir != "":
			_shot_t += dt
			if _shot_t > 6.0:
				_shot_t = 0.0
				_shot()
	if _t > max_secs + 30.0:
		print("AUTOTEST timeout")
		_finish(false)


var _diag_t := 0.0
## What this client SEES of other players (proves animation/reaction sync, not just events).
var seen := {"own_pokes": 0, "remote_pokes": 0, "remote_surprised_jumps": 0, "own_surprised_jumps": 0, "surprised_faces": 0}
var _last_anim := {}
var _last_face := {}


func _observe_sync() -> void:
	if main.match_node == null:
		return
	for p in main.match_node.get_players():
		var cur: String = p.visual.current
		var was: String = _last_anim.get(p.id, "")
		if cur != was:
			var remote: bool = p.ctrl == Player.Ctrl.REMOTE
			if cur == "poke":
				seen["remote_pokes" if remote else "own_pokes"] += 1
			elif cur == "surprised_jump":
				seen["remote_surprised_jumps" if remote else "own_surprised_jumps"] += 1
		_last_anim[p.id] = cur
		var face: bool = p.visual._face_decal != null and p.visual._face_decal.visible
		if face and not _last_face.get(p.id, false):
			seen.surprised_faces += 1
		_last_face[p.id] = face


func _diag() -> void:
	if main.match_node == null:
		return
	var parts := []
	for p in main.match_node.get_players():
		var m: String = p.brain.mode if p.brain else "-"
		parts.append("%s(%s) pos=(%.1f,%.1f,%.1f) st=%d mode=%s v=%.1f" % [p.display_name, ["L", "B", "R"][p.ctrl], p.global_position.x, p.global_position.y, p.global_position.z, p.state, m, Vector3(p.velocity.x, 0, p.velocity.z).length()])
	print("AUTOTEST diag ", " | ".join(parts))
	print("AUTOTEST perf fps=%d frame=%.1fms proc=%.1fms phys=%.1fms draws=%d prims=%dk objs=%d nodes=%d vram=%dMB" % [
		Engine.get_frames_per_second(), 1000.0 / maxf(1.0, Engine.get_frames_per_second()),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576])


## --ultcine: top up the local player's meter (on the local practice server too) and fire the Golden
## Finger at the nearest player; save the scheduled cinematic frames.
func _drive_ult(dt: float) -> void:
	var now := Net.server_time()
	var taken := false
	for e in _ult_shot_times.duplicate():
		if now >= float(e[0]) and not taken:
			# one capture per frame, kept in memory (saving PNGs mid-cinematic stalls the game)
			taken = true
			_ult_shot_times.erase(e)
			var label: String = e[1]
			_ult_imgs.append([get_viewport().get_texture().get_image(), label, now - float(e[0])])
	if _ult_shot_times.is_empty() and not _ult_imgs.is_empty():
		for im in _ult_imgs:
			im[0].save_png("%s/%s.png" % [shots_dir, im[1]])
			print("AUTOTEST ult_shot %s late=%.3f" % [im[1], im[2]])
		_ult_imgs.clear()
	_ult_try_t -= dt
	if _ult_try_t > 0.0 or not _ult_shot_times.is_empty() or main.match_node == null:
		return
	_ult_try_t = 0.5
	var lp: Player = main.match_node.local_player
	if lp == null or lp.state == Player.St.ULT or Net.server == null:
		return
	for r in Net.server.rooms.values():
		if r.players.has(Game.my_id):
			r.players[Game.my_id].meter = 100.0
	lp.meter = 100
	lp._try_ult()


func _shot() -> void:
	_shot_n += 1
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s_%02d.png" % [shots_dir, role, _shot_n])


func _on_results(msg: Dictionary) -> void:
	await get_tree().create_timer(3.5).timeout
	if shots_dir != "":
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s_results.png" % [shots_dir, role])
	var fps := 0.0
	for f in _fps_samples:
		fps += f
	fps /= maxf(1.0, _fps_samples.size())
	var st: Array = msg.standings
	var names := []
	for s in st:
		names.append("%s=%d" % [s.name, int(s.score)])
	print("AUTOTEST standings ", ", ".join(names))
	if Net.server:
		print("AUTOTEST server_tag_validation %s" % JSON.stringify(Net.server.tag_stats))
		print("AUTOTEST server_ult_validation %s" % JSON.stringify(Net.server.ult_stats))
	print("AUTOTEST bot_nav %s" % JSON.stringify(BotBrain.stats))
	print("AUTOTEST seen_on_this_client %s" % JSON.stringify(seen))
	print("AUTOTEST RESULT ok=%s role=%s stats=%s avg_fps=%.1f" % [stats.tagged > 0 and stats.snaps > 0, role, JSON.stringify(stats), fps])
	_finish(true)


func _finish(_ok: bool) -> void:
	if _done:
		return
	_done = true
	await get_tree().create_timer(0.5).timeout
	get_tree().quit()
