extends Node
## Client-side session state mirrored from the server: room, players, phase, scores, events.
## Players are addressed by their stable room player id (my_id for this client); the transport
## peer id (Net.local_pid) only decides which bodies this machine simulates.

signal room_updated
signal match_started(msg: Dictionary)
signal phase_changed(phase: String)
signal results(msg: Dictionary)
signal event(msg: Dictionary)          # gameplay events (tagged, picked, ...)
signal error(text: String)
signal left_room(reason: String)
signal connection_state(state: String) # "ok" | "reconnecting" | "lost"

const MODE_NAMES := {"brawl": "Free-for-All", "golden": "Golden Sneakers", "bounty": "Bounty Hunt",
	"finger": "Golden Finger Frenzy", "chaos": "Power-up Chaos"}
const MODE_DESC := {
	"brawl": "Everyone for themselves. Sneak up behind people and poke them in the seat of the pants. Most points wins.",
	"golden": "Wear the Golden Sneakers: your pokes score double and you earn a point every 6s. Poke the wearer to steal them!",
	"bounty": "The leader carries a bounty worth +2. Knock the champ off the top!",
	"finger": "The Golden Finger meter charges 2.5x faster. Expect a lot of cinematic finishers.",
	"chaos": "Power-ups everywhere, respawning fast. Pure mayhem.",
}
const MODE_ORDER := ["brawl", "finger", "chaos", "golden", "bounty"]

var room := {}
var phase := "none"
var players := {}          # id -> info dict (from room)
var match_info := {}
var last_results := {}
var golden_holder := -1
var bounty_leader := -1
var in_session := false
var my_id := -1
var double_time := false
var overtime := false
var conn_state := "ok"


func _ready() -> void:
	Net.message.connect(_on_message)
	Net.disconnected.connect(_on_disconnected)
	Net.reconnecting.connect(func(_a, _m):
		conn_state = "reconnecting"
		connection_state.emit(conn_state))


func local_id() -> int:
	return my_id


func is_room_host() -> bool:
	return room.get("host", -1) == Net.local_pid


func profile() -> Dictionary:
	var ch: String = Settings.data.profile.character
	return {"name": Settings.player_name(), "char": ch,
		"colors": CharacterDB.colors_to_net(CharacterDB.colors_for(ch, Settings.character_colors(ch))),
		"outfit": Settings.character_outfit(ch)}


func player(id: int) -> Dictionary:
	return players.get(id, {})


func player_name(id: int) -> String:
	return str(players.get(id, {}).get("name", "???"))


func _on_message(msg: Dictionary) -> void:
	match msg.t:
		"welcome":
			in_session = true
			if msg.has("you"):
				my_id = int(msg.you)
			if conn_state != "ok":
				conn_state = "ok"
				connection_state.emit(conn_state)
		"you":
			my_id = int(msg.id)
		"reconnected":
			conn_state = "ok"
			connection_state.emit(conn_state)
		"room":
			room = msg
			players.clear()
			for p in msg.players:
				players[int(p.id)] = p
			golden_holder = int(msg.get("golden", -1))
			bounty_leader = int(msg.get("bounty", -1))
			var ph: String = msg.phase
			if ph != phase:
				phase = ph
				phase_changed.emit(phase)
			room_updated.emit()
		"error":
			error.emit(str(msg.msg))
		"kicked":
			Net.stop()
			reset()
			left_room.emit("The host removed you from the room.")
		"match_start":
			match_info = msg
			phase = str(msg.get("phase", "countdown"))
			double_time = bool(msg.get("double_time", false))
			overtime = bool(msg.get("overtime", false))
			if not msg.get("resume", false):
				golden_holder = -1
				bounty_leader = -1
			match_started.emit(msg)
			phase_changed.emit(phase)
		"phase":
			phase = msg.phase
			match_info["end"] = msg.get("end", match_info.get("end", 0.0))
			phase_changed.emit(phase)
		"results":
			last_results = msg
			phase = "results"
			double_time = false
			overtime = false
			phase_changed.emit(phase)
			results.emit(msg)
		"host":
			room["host"] = int(msg.pid)
			room["host_id"] = int(msg.get("id", -1))
			room_updated.emit()
			event.emit(msg)
		"left":
			players.erase(int(msg.id))
			room_updated.emit()
			event.emit(msg)
		"away", "back":
			if players.has(int(msg.id)):
				players[int(msg.id)]["away"] = msg.t == "away"
			room_updated.emit()
			event.emit(msg)
		"golden":
			golden_holder = int(msg.holder)
			event.emit(msg)
		"bounty":
			bounty_leader = int(msg.leader)
			event.emit(msg)
		"double_time":
			double_time = true
			event.emit(msg)
		"overtime":
			overtime = true
			match_info["end"] = msg.end
			event.emit(msg)
		"snap":
			for id in msg.ps:
				var d: Array = msg.ps[id]
				var pid := int(id)
				if players.has(pid) and d.size() > 7:
					players[pid]["meter"] = int(d[7])
			event.emit(msg)
		"ult":
			# the Golden Finger spends the meter now; its points arrive with "ult_hit" at the impact
			if players.has(int(msg.a)):
				players[int(msg.a)]["meter"] = 0
			event.emit(msg)
		"tagged", "ult_hit":
			var a := int(msg.a)
			if players.has(a):
				players[a]["score"] = msg.score
				players[a]["tags"] = int(players[a].get("tags", 0)) + 1
			var v := int(msg.v)
			if players.has(v):
				players[v]["score"] = msg.vscore
				players[v]["tagged"] = int(players[v].get("tagged", 0)) + 1
			event.emit(msg)
		"swell":
			if players.has(int(msg.id)):
				players[int(msg.id)]["swell"] = msg.by
			event.emit(msg)
		"golden_point":
			if players.has(int(msg.id)):
				players[int(msg.id)]["score"] = msg.score
			event.emit(msg)
		_:
			event.emit(msg)


func _on_disconnected(reason: String) -> void:
	reset()
	conn_state = "lost"
	connection_state.emit(conn_state)
	left_room.emit(reason)


func reset() -> void:
	room = {}
	players.clear()
	phase = "none"
	match_info = {}
	in_session = false
	my_id = -1
	double_time = false
	overtime = false


func leave() -> void:
	Net.cancel_reconnect()
	if Net.is_active():
		Net.send({"t": "leave"})
	Net.stop()
	reset()
	conn_state = "ok"
	left_room.emit("")


func time_left() -> float:
	if phase == "countdown":
		return float(match_info.get("start", 0.0)) - Net.server_time()
	if phase == "playing":
		return float(match_info.get("end", 0.0)) - Net.server_time()
	return 0.0


func sorted_players() -> Array:
	var arr := players.values()
	arr.sort_custom(func(a, b): return int(a.score) > int(b.score) or (int(a.score) == int(b.score) and int(a.get("tags", 0)) > int(b.get("tags", 0))))
	return arr


## Who caused this player's swelling (one entry per size), oldest first.
func swell_by(id: int) -> Array:
	return players.get(id, {}).get("swell", [])


func my_meter() -> int:
	return int(players.get(my_id, {}).get("meter", 0))
