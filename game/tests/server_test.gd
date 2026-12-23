extends SceneTree
## Headless unit tests for the authoritative RoomServer. Drives the server exactly like real
## clients (hello / create / join / state / tag / ult / use messages) and checks the outcome.
## Run: godot --headless --path . -s res://tests/server_test.gd

const A := 101    # attacker connection
const V := 202    # victim connection
const C := 303    # third player connection

var _sent: Array = []
var _fails := 0
var _count := 0


func _initialize() -> void:
	print("== poke validation")
	var F_POKE := RoomServer.F_POKE
	# victim at origin facing -Z (yaw 0): its seat is on the +Z side
	_poke_case("rear poke at standoff scores", Vector3(0, 0, 0.64), 0.0, F_POKE, null, 7, "ok", true)
	_poke_case("poke from the front is blocked", Vector3(0, 0, -0.64), PI, F_POKE, null, 7, "front", false)
	_poke_case("poke from the side is blocked", Vector3(0.64, 0, 0), PI / 2.0, F_POKE, null, 7, "front", false)
	_poke_case("attacker behind but facing away is blocked", Vector3(0, 0, 0.64), PI, F_POKE, null, 7, "front", false)
	_poke_case("poke without the poke animation flag ignored", Vector3(0, 0, 0.64), 0.0, 0, null, 7, "not_poking", false)
	_poke_case("poke from 2.5 m ignored", Vector3(0, 0, 2.5), 0.0, F_POKE, null, 7, "too_far", false)
	_poke_case("forged fingertip from 1.3 m is corrected and misses (hard)", Vector3(0, 0, 1.3), 0.0, F_POKE,
		Vector3(0, 0.81, 0.22), 7, "no_contact", false, 2)
	print("== poke difficulty")
	# attacker slightly in front of side-on (victim facing . victim->attacker = 0.15): generous on easy only
	var side := Vector3(sqrt(1.0 - 0.15 * 0.15), 0, -0.15)
	var side_pos := side * 0.64
	var side_yaw := atan2(side.x, side.z)
	_poke_case("easy: a poke from just past side-on counts", side_pos, side_yaw, F_POKE, null, 7, "ok", true, 0)
	_poke_case("hard: the same poke is blocked", side_pos, side_yaw, F_POKE, null, 7, "front", false, 2)
	_poke_case("easy: poke from 1.4 m still in reach", Vector3(0, 0, 1.4), 0.0, F_POKE, null, 7, "ok", true, 0)
	_poke_case("hard: poke from 1.4 m out of reach", Vector3(0, 0, 1.4), 0.0, F_POKE, null, 7, "too_far", false, 2)
	_bot_tuning_case()
	_dup_case()
	_broadcast_case()
	_shield_case()
	print("== guard")
	_guard_case()
	_guard_too_long_case()
	print("== golden finger")
	_ult_table()
	_ult_case_full()
	_ult_block_in_window()
	_ult_block_too_early()
	_ult_no_answer()
	_ult_block_wrong_sender()
	_ult_not_ready()
	_ult_self()
	_ult_range()
	_ult_dup_and_simultaneous()
	_ult_window_table()
	_ult_escalation_and_scenes()
	print("== rooms")
	_names_case()
	_reconnect_case()
	_ice_case()
	_double_time_and_sudden_death()
	print("== swelling and revenge")
	_swell_cases()
	print("== wild cards")
	_wild_case()
	print("SERVER_TEST %s (%d/%d passed)" % ["PASS" if _fails == 0 else "FAIL", _count - _fails, _count])
	quit(0 if _fails == 0 else 1)


# ---------------------------------------------------------------- helpers

func _server() -> RoomServer:
	_sent.clear()
	var s := RoomServer.new()
	s.dedicated = true
	s.send_fn = func(pid: int, msg: Dictionary, _rel: bool) -> void: _sent.append([pid, msg])
	return s


func _hello(s: RoomServer, pid: int, name: String, token := "") -> void:
	s.handle(pid, {"t": "hello", "ver": RoomServer.PROTOCOL, "name": name, "token": token})


func _id(s: RoomServer, pid: int) -> int:
	return int(s.peers[pid].id)


func _room(s: RoomServer):
	return s.rooms.values()[0]


## Two (or three) players in a playing room (difficulty 0 easy, 1 medium, 2 hard); returns the server.
func _match(att_pos: Vector3, att_yaw: float, aflags: int, third := false, difficulty := 1) -> RoomServer:
	var s := _server()
	_hello(s, A, "Attacker", "tokA_123456")
	_hello(s, V, "Victim", "tokV_123456")
	s.handle(A, {"t": "create", "settings": {"bots": 0, "mode": "brawl", "powerups": 0, "difficulty": difficulty}})
	var code: String = s.rooms.keys()[0]
	s.handle(V, {"t": "join", "code": code})
	if third:
		_hello(s, C, "Third", "tokC_123456")
		s.handle(C, {"t": "join", "code": code})
	var room = _room(s)
	room.phase = "playing"
	room.phase_end = s.now() + 120.0
	# stream a few state packets so the server has lag-compensation history and the poke flag
	for i in 3:
		_state(s, V, Vector3.ZERO, 0.0, 0)
		_state(s, A, att_pos, att_yaw, aflags)
		if third:
			_state(s, C, Vector3(5, 0, 5), 0.0, 0)
	return s


func _state(s: RoomServer, pid: int, pos: Vector3, yaw: float, flags: int) -> void:
	s.handle(pid, {"t": "state", "id": _id(s, pid), "p": pos, "y": yaw, "v": Vector3.ZERO, "f": flags})


func _tip_for(pos: Vector3, yaw: float) -> Vector3:
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	return pos + fwd * RoomServer.POKE_TIP_FWD + Vector3.UP * RoomServer.POKE_TIP_UP


func _tag(s: RoomServer, pos: Vector3, yaw: float, tip, act: int, from := A, to := V) -> void:
	var t: Vector3 = _tip_for(pos, yaw) if tip == null else tip
	s.handle(from, {"t": "tag", "a": _id(s, from), "v": _id(s, to), "vt": s.now(), "ap": pos, "tip": t, "act": act})


func _ult(s: RoomServer, act: int, from := A, to := V) -> void:
	s.handle(from, {"t": "ult", "a": _id(s, from), "v": _id(s, to), "vt": s.now(), "act": act})


## Victim answers the pending Golden Finger: press time (server clock), or -1 for "no block".
func _ult_answer(s: RoomServer, pt: float, from := V, victim := V) -> void:
	s.handle(from, {"t": "ult_block", "v": _id(s, victim), "pt": pt})


## Pretend the pending Golden Finger started `ago` seconds earlier (moves its impact into reach).
func _ult_age(s: RoomServer, ago: float) -> void:
	for u in _room(s).ults:
		u.start = float(u.start) - ago


func _p(s: RoomServer, pid: int) -> Dictionary:
	return _room(s).players[_id(s, pid)]


func _report(name: String, ok: bool, info := "") -> void:
	_count += 1
	if not ok:
		_fails += 1
	print("  [%s] %s   (%s)" % ["PASS" if ok else "FAIL", name, info])


func _sent_of(kind: String) -> Array:
	return _sent.filter(func(e): return e[1].get("t", "") == kind)


# ---------------------------------------------------------------- poke cases

func _poke_case(name: String, pos: Vector3, yaw: float, aflags: int, tip, act: int, expect_stat: String, expect_score: bool,
		difficulty := 1) -> void:
	var s := _match(pos, yaw, aflags, false, difficulty)
	_tag(s, pos, yaw, tip, act)
	var scored: bool = int(_p(s, A).score) > 0
	var ok: bool = scored == expect_score and int(s.tag_stats.get(expect_stat, 0)) == 1
	_report(name, ok, "score=%d stats=%s" % [int(_p(s, A).score), JSON.stringify(s.tag_stats)])


func _dup_case() -> void:
	var pos := Vector3(0, 0, 0.64)
	var s := _match(pos, 0.0, RoomServer.F_POKE)
	_tag(s, pos, 0.0, null, 42)
	_p(s, V).invuln_until = 0.0     # even with the victim vulnerable again...
	_p(s, V).stun_until = 0.0
	_p(s, A).cooldown_until = 0.0
	_tag(s, pos, 0.0, null, 42)             # ...re-sending the same action must not score twice
	_report("one poke action scores at most once", int(_p(s, A).tags) == 1 and int(s.tag_stats.dup_act) == 1,
		"tags=%d" % int(_p(s, A).tags))


func _broadcast_case() -> void:
	var pos := Vector3(0, 0, 0.64)
	var s := _match(pos, 0.0, RoomServer.F_POKE)
	_sent.clear()
	_tag(s, pos, 0.0, null, 1)
	var got := {}
	for e in _sent_of("tagged"):
		got[e[0]] = e[1]
	var ok := got.has(A) and got.has(V) and int(got[V].v) == _id(s, V) and int(got[V].pts) >= 1
	_report("tag result broadcast to every client in the room", ok, "recipients=%s" % [got.keys()])


func _bot_tuning_case() -> void:
	# an easy room is easy for people, not for bots: bots always use the hard poke rules
	var easy_h: Dictionary = RoomServer.poke_tuning(0, false)
	var easy_b: Dictionary = RoomServer.poke_tuning(0, true)
	var hard: Dictionary = RoomServer.poke_tuning(2, false)
	var easier_than_before: bool = float(hard.hand) > 0.0 and float(hard.dist) > 1.15
	_report("bots use the hard poke rules in every room; even hard is more forgiving than before",
		easy_b == hard and float(easy_h.dist) > float(hard.dist) and easier_than_before, "")


## Victim covering up (guard flag in its state stream) when a valid rear poke arrives.
func _guard_case() -> void:
	var pos := Vector3(0, 0, 0.64)
	var s := _match(pos, 0.0, RoomServer.F_POKE)
	_p(s, V).history.clear()       # (test packets share one timestamp: keep only the guarding one)
	_state(s, V, Vector3.ZERO, 0.0, RoomServer.F_GUARD)
	_sent.clear()
	_tag(s, pos, 0.0, null, 3)
	var ok: bool = int(_p(s, A).score) == 0 and int(s.tag_stats.guarded) == 1 and float(_p(s, V).meter) > 0.0 \
		and int(_p(s, V).blocks) == 1 and _sent_of("guarded").size() == 2 and float(_p(s, A).stun_until) > s.now()
	_report("guard blocks a valid rear poke (attacker stunned, victim gains meter)", ok,
		"score=%d stats=%s meter=%.0f" % [int(_p(s, A).score), JSON.stringify(s.tag_stats), float(_p(s, V).meter)])


func _guard_too_long_case() -> void:
	var pos := Vector3(0, 0, 0.64)
	var s := _match(pos, 0.0, RoomServer.F_POKE)
	_state(s, V, Vector3.ZERO, 0.0, RoomServer.F_GUARD)
	_p(s, V).guard_since = s.now() - RoomServer.GUARD_MAX_SERVER - 1.0    # held far longer than allowed
	_p(s, V).history.clear()
	_state(s, V, Vector3.ZERO, 0.0, RoomServer.F_GUARD)
	_tag(s, pos, 0.0, null, 3)
	_report("a guard held past the limit is ignored (no endless guarding)", int(_p(s, A).score) > 0 and int(s.tag_stats.guarded) == 0,
		"score=%d stats=%s" % [int(_p(s, A).score), JSON.stringify(s.tag_stats)])


func _shield_case() -> void:
	var pos := Vector3(0, 0, 0.64)
	var s := _match(pos, 0.0, RoomServer.F_POKE)
	_p(s, V).item = "shield"
	s.handle(V, {"t": "use", "a": _id(s, V)})
	_tag(s, pos, 0.0, null, 3)
	_report("shield blocks a valid rear poke", int(_p(s, A).score) == 0 and int(s.tag_stats.shielded) == 1,
		"score=%d shielded=%d" % [int(_p(s, A).score), int(s.tag_stats.shielded)])


# ---------------------------------------------------------------- golden finger

func _ult_table() -> void:
	# +15 to the attacker, -10 to the victim, never below 0
	var expect := {0: 0, 4: 0, 10: 0, 11: 1, 35: 25, 100: 90}
	for before in [0, 4, 10, 11, 35, 100]:
		var r := RoomServer.ult_transaction(75, before)
		var ok: bool = r[0] == 90 and r[1] == expect[before] and r[1] >= 0 and r[2] == before - expect[before]
		_report("ult scoring: attacker 75, opponent %d -> attacker %d, opponent %d" % [before, r[0], r[1]], ok, "lost=%d" % r[2])


## A Golden Finger at 75 vs 35: nothing moves until the impact, then 90 vs 25.
func _ult_hit_setup() -> RoomServer:
	var s := _match(Vector3(0, 0, 2.0), 0.0, 0)
	_p(s, A).score = 75
	_p(s, V).score = 35
	_p(s, A).meter = 100.0
	return s


func _ult_case_full() -> void:
	var s := _ult_hit_setup()
	_sent.clear()
	_ult(s, 1)
	var evs := _sent_of("ult")
	var held: bool = int(_p(s, A).score) == 75 and int(_p(s, V).score) == 35 and float(_p(s, A).meter) == 0.0 and evs.size() == 2 \
		and float(evs[0][1].get("window", 0.0)) > 0.0 and int(evs[0][1].get("gain", 0)) == 15
	_report("ult activation: meter spent, synced to both clients, points wait for the impact", held,
		"a=%d v=%d meter=%.0f events=%d" % [int(_p(s, A).score), int(_p(s, V).score), float(_p(s, A).meter), evs.size()])
	# the victim's client reports "no block" once the window has passed -> the hit lands
	_ult_age(s, RoomServer.ULT_IMPACT + 0.05)
	_sent.clear()
	_ult_answer(s, -1.0)
	var hits := _sent_of("ult_hit")
	var ok: bool = int(_p(s, A).score) == 90 and int(_p(s, V).score) == 25 and hits.size() == 2 and int(hits[0][1].loss) == 10 \
		and _room(s).ults.is_empty() and int(_p(s, A).ults) == 1
	_report("ult hit at the impact: 75 vs 35 -> 90 vs 25 (+15 / -10)", ok,
		"a=%d v=%d hits=%d" % [int(_p(s, A).score), int(_p(s, V).score), hits.size()])


func _ult_block_in_window() -> void:
	var s := _ult_hit_setup()
	_ult(s, 1)
	var w: float = RoomServer.ult_block_window(1)
	# the victim pressed Block a little inside the window, just before the impact
	_ult_age(s, RoomServer.ULT_IMPACT - w * 0.5)
	_sent.clear()
	_ult_answer(s, s.now())
	var t := s.now()
	var ok: bool = int(_p(s, A).score) == 75 and int(_p(s, V).score) == 35 and _sent_of("ult_blocked").size() == 2 \
		and float(_p(s, A).stun_until) > t + 1.0 and float(_p(s, V).meter) >= RoomServer.ULT_GAIN.ult_block - 0.01 \
		and float(_p(s, V).ult_until) < t + 1.0 and int(s.ult_stats.blocked) == 1 and _room(s).ults.is_empty()
	_report("ult blocked inside the window: no points move, attacker knocked down, victim gains meter", ok,
		"a=%d v=%d stats=%s" % [int(_p(s, A).score), int(_p(s, V).score), JSON.stringify(s.ult_stats)])
	# nothing lands later either
	_ult_age(s, 5.0)
	s.tick(0.016)
	_report("a blocked ult never scores afterwards", int(_p(s, A).score) == 75 and int(_p(s, V).score) == 35, "")


## The block window shrinks with every Golden Finger already faced, faster on harder rooms, down to a floor.
func _ult_window_table() -> void:
	var ok := true
	var info := ""
	for d in 3:
		ok = ok and is_equal_approx(RoomServer.ult_block_window(d, 0), RoomServer.ULT_BLOCK_WINDOW[d])
		for f in range(1, 12):
			var w := RoomServer.ult_block_window(d, f)
			var prev := RoomServer.ult_block_window(d, f - 1)
			ok = ok and (w < prev or is_equal_approx(w, RoomServer.ULT_BLOCK_FLOOR[d])) and w >= RoomServer.ULT_BLOCK_FLOOR[d] - 1e-6
			if d > 0:
				ok = ok and w < RoomServer.ult_block_window(d - 1, f)
		info += "d%d: %.3f %.3f %.3f ... %.3f  " % [d, RoomServer.ult_block_window(d, 0), RoomServer.ult_block_window(d, 1),
			RoomServer.ult_block_window(d, 2), RoomServer.ult_block_window(d, 20)]
	_report("ult block window shrinks per Golden Finger faced, faster on harder difficulty, never below the floor", ok, info)


## Successive Golden Fingers on the same victim: each announces a smaller window and how many were
## faced before; the scene is 0 or 1 with the matching duration, and both scenes come up.
func _ult_escalation_and_scenes() -> void:
	var s := _ult_hit_setup()
	var windows := []
	var scenes := {}
	var ok := true
	for i in 12:
		_p(s, A).meter = 100.0
		for k in ["ult_until", "stun_until", "cooldown_until", "invuln_until"]:
			_p(s, A)[k] = 0.0
			_p(s, V)[k] = 0.0
		_sent.clear()
		_ult(s, 100 + i)
		var evs := _sent_of("ult")
		if evs.is_empty():
			ok = false
			break
		var m: Dictionary = evs[0][1]
		var sc := int(m.get("scene", -1))
		scenes[sc] = true
		ok = ok and int(m.get("faced", -1)) == i and sc >= 0 and sc < RoomServer.ULT_SCENES \
			and is_equal_approx(float(m.dur), RoomServer.ULT_SCENE_DURATION[sc]) \
			and is_equal_approx(float(m.window), RoomServer.ult_block_window(1, i))
		windows.append(snappedf(float(m.window), 0.001))
		_ult_age(s, RoomServer.ULT_IMPACT + 0.05)
		_ult_answer(s, -1.0)
	ok = ok and windows.size() == 12 and windows[1] < windows[0] and windows[2] < windows[1] and scenes.size() == 2
	_report("each Golden Finger faced shrinks the next block window; scene 0/1 picked at random with its duration", ok,
		"windows=%s scenes=%s" % [str(windows), str(scenes.keys())])
	# a new match resets the count
	_report("faced count is stored on the victim (zeroed when a match starts)", int(_p(s, V).ult_faced) == 12, "faced=%d" % int(_p(s, V).ult_faced))


## Wild Card events: start on schedule, end after their duration, respect the lobby switch, never run
## into the final double-points stretch, and turbo raises the anti-cheat speed limit to match.
func _wild_case() -> void:
	var s := _match(Vector3(0, 0, 2.0), 0.0, 0)
	var r = _room(s)
	# the helper skips the real match start; run it so the first event gets scheduled
	r.match_start = s.now()
	s._begin_play(r)
	r.phase_end = s.now() + 120.0
	var ok_sched: bool = r.wild_next > s.now() + RoomServer.WILD_FIRST[0] - 1.0 and r.wild_next < s.now() + RoomServer.WILD_FIRST[1] + 1.0
	r.wild_next = s.now() - 0.1
	_sent.clear()
	s.tick(0.016)
	var evs := _sent_of("wild")
	var started: bool = evs.size() == 2 and str(evs[0][1].kind) in RoomServer.WILD_KINDS and r.wild_kind == str(evs[0][1].kind) \
		and absf(float(evs[0][1].until) - (s.now() + RoomServer.WILD_DURATION)) < 0.1
	var kind: String = r.wild_kind
	var base := s._speed_limit(_p(s, A), s.now())
	r.wild_kind = "turbo"
	var turbo_ok := s._speed_limit(_p(s, A), s.now(), r) > base * 1.3
	r.wild_kind = kind
	r.wild_until = s.now() - 0.1
	_sent.clear()
	s.tick(0.016)
	var ended: bool = r.wild_kind == "" and _sent_of("wild").size() == 2 and str(_sent_of("wild")[0][1].kind) == "" \
		and r.wild_next >= s.now() + RoomServer.WILD_GAP[0] - 0.1
	# the next one is a different kind
	r.wild_next = s.now() - 0.1
	s.tick(0.016)
	var differs: bool = r.wild_kind != "" and r.wild_kind != kind
	_report("wild card: scheduled, starts with a synced end time, ends, next one differs, turbo lifts the speed limit",
		ok_sched and started and ended and differs and turbo_ok, "sched=%s started=%s ended=%s differs=%s turbo=%s first=%s second=%s" % [ok_sched, started, ended, differs, turbo_ok, kind, r.wild_kind])
	# switched off in the lobby -> nothing happens
	var s2 := _match(Vector3(0, 0, 2.0), 0.0, 0)
	var r2 = _room(s2)
	r2.settings.wild = false
	r2.wild_next = s2.now() - 0.1
	_sent.clear()
	s2.tick(0.016)
	var off_ok: bool = r2.wild_kind == "" and _sent_of("wild").is_empty()
	# too close to the end (it would overlap double points) -> no more events this match
	var s3 := _match(Vector3(0, 0, 2.0), 0.0, 0)
	var r3 = _room(s3)
	r3.phase_end = s3.now() + RoomServer.DOUBLE_TIME_LAST + RoomServer.WILD_DURATION - 1.0
	r3.wild_next = s3.now() - 0.1
	_sent.clear()
	s3.tick(0.016)
	var late_ok: bool = r3.wild_kind == "" and _sent_of("wild").is_empty() and r3.wild_next == 0.0
	_report("wild card: off in the lobby means none; none that would run into double points", off_ok and late_ok,
		"off=%s late=%s" % [off_ok, late_ok])


func _ult_block_too_early() -> void:
	var s := _ult_hit_setup()
	_ult(s, 1)
	var w: float = RoomServer.ult_block_window(1)
	# pressed well before the window opened: the one try is used up
	_ult_age(s, RoomServer.ULT_IMPACT - w - 0.3)
	_ult_answer(s, s.now())
	var not_yet: bool = int(_p(s, A).score) == 75 and int(s.ult_stats.block_miss) == 1
	# a second press inside the window is ignored
	_ult_age(s, 0.3 + w * 0.5)
	_ult_answer(s, s.now())
	_ult_age(s, w)
	s.tick(0.016)
	var ok: bool = not_yet and int(s.ult_stats.blocked) == 0 and int(_p(s, A).score) == 90 and int(_p(s, V).score) == 25
	_report("ult block pressed too early fails (one try only) and the hit lands at the impact", ok,
		"a=%d v=%d stats=%s" % [int(_p(s, A).score), int(_p(s, V).score), JSON.stringify(s.ult_stats)])


func _ult_no_answer() -> void:
	var s := _ult_hit_setup()
	_ult(s, 1)
	_ult_age(s, RoomServer.ULT_IMPACT + 0.1)
	s.tick(0.016)
	var waiting: bool = int(_p(s, A).score) == 75
	_ult_age(s, RoomServer.ULT_RESOLVE_GRACE)
	s.tick(0.016)
	_report("victim's client silent: the hit still lands shortly after the impact", waiting and int(_p(s, A).score) == 90,
		"a=%d" % int(_p(s, A).score))


func _ult_block_wrong_sender() -> void:
	var s := _ult_hit_setup()
	_ult(s, 1)
	_ult_age(s, RoomServer.ULT_IMPACT - 0.1)
	_ult_answer(s, s.now(), A, V)        # the attacker cannot "block" on the victim's behalf
	_report("only the victim's own client can block", int(s.ult_stats.blocked) == 0 and not _room(s).ults.is_empty(), "")


func _ult_not_ready() -> void:
	var s := _match(Vector3(0, 0, 2.0), 0.0, 0)
	_p(s, A).meter = 99.0
	_ult(s, 1)
	_report("ult refused below 100% meter", int(_p(s, A).score) == 0 and int(s.ult_stats.not_ready) == 1, "")


func _ult_self() -> void:
	var s := _match(Vector3(0, 0, 2.0), 0.0, 0)
	_p(s, A).meter = 100.0
	_ult(s, 1, A, A)
	_report("ult cannot target yourself", int(_p(s, A).score) == 0 and int(s.ult_stats.self) == 1 and float(_p(s, A).meter) == 100.0, "")


func _ult_range() -> void:
	var s := _match(Vector3(0, 0, 9.0), 0.0, 0)
	_p(s, A).meter = 100.0
	_ult(s, 1)
	_report("ult refused out of range (9 m)", int(_p(s, A).score) == 0 and int(s.ult_stats.too_far) == 1, "")


func _ult_dup_and_simultaneous() -> void:
	var s := _match(Vector3(0, 0, 2.0), 0.0, 0, true)
	_state(s, C, Vector3(0, 0, -2.0), PI, 0)
	_p(s, V).score = 100
	_p(s, A).meter = 100.0
	_p(s, C).meter = 100.0
	_ult(s, 5)               # A finishes V
	_ult(s, 5)               # duplicate of the same activation
	_ult(s, 9, C, V)         # C tries to finish V at the same time
	_ult_age(s, RoomServer.ULT_IMPACT + RoomServer.ULT_RESOLVE_GRACE + 0.01)
	s.tick(0.016)
	var ok: bool = int(_p(s, V).score) == 90 and int(_p(s, A).score) == 15 and int(_p(s, C).score) == 0 \
		and float(_p(s, C).meter) == 100.0 and int(s.ult_stats.dup_act) == 1 and int(s.ult_stats.busy) == 1
	_report("duplicate activation and a second simultaneous finisher on the same target are refused", ok,
		"v=%d a=%d c=%d stats=%s" % [int(_p(s, V).score), int(_p(s, A).score), int(_p(s, C).score), JSON.stringify(s.ult_stats)])
	# while the cinematic runs, pokes involving either player are refused
	_state(s, A, Vector3(0, 0, 0.64), 0.0, RoomServer.F_POKE)
	_p(s, V).invuln_until = 0.0
	_p(s, V).stun_until = 0.0
	_p(s, A).cooldown_until = 0.0
	_tag(s, Vector3(0, 0, 0.64), 0.0, null, 77)
	_report("no pokes on a player locked in a finisher", int(s.tag_stats.in_ult) == 1, "")


# ---------------------------------------------------------------- rooms

func _names_case() -> void:
	var s := _server()
	_hello(s, A, "BigTater")
	_hello(s, V, "BigTater")
	_hello(s, C, "bigtater")
	s.handle(A, {"t": "create", "settings": {"bots": 2}})
	var code: String = s.rooms.keys()[0]
	s.handle(V, {"t": "join", "code": code})
	s.handle(C, {"t": "join", "code": code})
	var names := {}
	var ids := {}
	for p in _room(s).players.values():
		names[str(p.name).to_lower()] = true
		ids[p.id] = true
	var ok := names.size() == 5 and ids.size() == 5 and names.has("bigtater") and names.has("bigtater 2") and names.has("bigtater 3")
	_report("duplicate display names become unique (BigTater, BigTater 2, BigTater 3), ids unique", ok, "names=%s" % [names.keys()])


func _reconnect_case() -> void:
	var s := _match(Vector3(0, 0, 0.64), 0.0, RoomServer.F_POKE)
	var vid := _id(s, V)
	_p(s, V).score = 7
	s.peer_disconnected(V)
	var away: bool = _room(s).players[vid].away
	var new_pid := 909
	s.peer_connected(new_pid)
	_sent.clear()
	_hello(s, new_pid, "Victim", "tokV_123456")
	var p: Dictionary = _room(s).players[vid]
	var resumed := _sent.filter(func(e): return e[0] == new_pid and e[1].get("t", "") == "welcome" and e[1].get("resumed", false))
	var ok: bool = away and not p.away and p.pid == new_pid and int(p.score) == 7 and resumed.size() == 1 \
		and _sent.filter(func(e): return e[0] == new_pid and e[1].get("t", "") == "match_start").size() == 1
	_report("disconnect keeps the slot; same token reconnects to the same player with its score", ok,
		"away=%s pid=%d score=%d" % [away, int(p.pid), int(p.score)])
	# slot expires after the grace period
	s.peer_disconnected(new_pid)
	_room(s).players[vid].away_t = s.now() - RoomServer.RECONNECT_GRACE - 1.0
	s.tick(0.016)
	_report("away slot is released after the grace period", s.rooms.is_empty() or not _room(s).players.has(vid), "")


func _ice_case() -> void:
	var s := _match(Vector3(0, 0, 3.0), 0.0, 0, true)
	_p(s, C).pos = Vector3(40, 0, 40)      # far away (set directly: a 40 m state jump is refused by the speed check)
	_p(s, A).item = "ice"
	s.handle(A, {"t": "use", "a": _id(s, A)})
	var t := s.now()
	var ok: bool = float(_p(s, V).power.get("slowed", 0.0)) > t and float(_p(s, C).power.get("slowed", 0.0)) == 0.0 \
		and float(_p(s, A).power.get("slowed", 0.0)) == 0.0
	_report("ice cube slows nearby opponents only", ok, "")


func _double_time_and_sudden_death() -> void:
	var s := _match(Vector3(0, 0, 0.64), 0.0, RoomServer.F_POKE)
	var room = _room(s)
	room.phase_end = s.now() + 10.0
	s.tick(0.016)
	_tag(s, Vector3(0, 0, 0.64), 0.0, null, 1)
	_report("final 30 s: pokes score double", room.double_time and int(_p(s, A).score) == 2, "score=%d" % int(_p(s, A).score))
	# tie at the buzzer -> overtime; next score ends it
	_p(s, V).score = int(_p(s, A).score)
	room.phase_end = s.now() - 0.01
	s.tick(0.016)
	var ot: bool = room.overtime and room.phase == "playing"
	_p(s, V).invuln_until = 0.0
	_p(s, V).stun_until = 0.0
	_p(s, A).cooldown_until = 0.0
	_state(s, A, Vector3(0, 0, 0.64), 0.0, RoomServer.F_POKE)
	_tag(s, Vector3(0, 0, 0.64), 0.0, null, 2)
	_report("tie at the buzzer -> sudden death, next poke wins", ot and room.phase == "results", "phase=%s" % room.phase)


## Lands (or, with `block`, lets the victim block) one Golden Finger from `from` on `to`.
func _land_ult(s: RoomServer, act: int, from: int, to: int, block := false) -> void:
	for pid in [from, to]:
		var p := _p(s, pid)
		p.ult_until = 0.0
		p.stun_until = 0.0
		p.invuln_until = 0.0
	_p(s, from).meter = 100.0
	var pos: Dictionary = {A: Vector3(0, 0, 1.0), V: Vector3.ZERO, C: Vector3(0, 0, -1.0)}
	for pid in [from, to]:
		_p(s, pid).pos = pos[pid]
		_p(s, pid).history = []
		_state(s, pid, pos[pid], 0.0, 0)
	_ult(s, act, from, to)
	if block:
		_ult_age(s, RoomServer.ULT_IMPACT - 0.03)
		_ult_answer(s, s.now(), to, to)
	else:
		_ult_age(s, RoomServer.ULT_IMPACT + 0.05)
		_ult_answer(s, -1.0, to, to)


func _swell_cases() -> void:
	var s := _match(Vector3(0, 0, 1.0), 0.0, 0, true)
	var a := _id(s, A)
	var c := _id(s, C)
	_land_ult(s, 1, A, V, true)
	_report("swell: a blocked Golden Finger does not swell anything", _p(s, V).swell.is_empty(), str(_p(s, V).swell))
	_land_ult(s, 2, A, V)
	_land_ult(s, 3, A, V)
	_land_ult(s, 1, C, V)
	var ev := _sent_of("swell")
	_report("swell: grows one size per hit, remembers who did it, told to everyone",
		_p(s, V).swell == [a, a, c] and ev.size() == 9 and ev[-1][1].by == [a, a, c], "swell=%s sent=%d" % [_p(s, V).swell, ev.size()])
	_land_ult(s, 4, A, V)
	_land_ult(s, 2, C, V)
	_report("swell: stops at the maximum, the newest culprit counts",
		_p(s, V).swell == [a, c, a, c] and RoomServer.SWELL_MAX == 4, str(_p(s, V).swell))
	# time and poking somebody else do nothing; a poke on a culprit takes one size off
	var room = _room(s)
	for i in 50:
		s.tick(0.1)
	_report("swell: does not go down by itself", _p(s, V).swell.size() == 4, str(_p(s, V).swell))
	s._score_tag(room, _p(s, A), _p(s, C), Vector3.FORWARD, s.now())
	var untouched: bool = _p(s, V).swell.size() == 4
	s._score_tag(room, _p(s, V), _p(s, A), Vector3.FORWARD, s.now())
	_report("swell: a revenge poke takes off one size, from that culprit only",
		untouched and _p(s, V).swell == [a, c, c], str(_p(s, V).swell))
	_land_ult(s, 1, V, C)
	_report("swell: a revenge Golden Finger takes off all of theirs and swells them",
		_p(s, V).swell == [a] and _p(s, C).swell == [_id(s, V)], "v=%s c=%s" % [_p(s, V).swell, _p(s, C).swell])
	var info: Dictionary = s.room_info(room)
	var synced := false
	for p in info.players:
		if p.id == _id(s, V):
			synced = p.swell == [a]
	_report("swell: part of the room state, so late joiners and reconnecting players see it", synced)
	s.handle(A, {"t": "leave"})
	_report("swell: goes away when the culprit leaves (no revenge possible)", _p(s, V).swell.is_empty(), str(_p(s, V).swell))
	s._start_match(room)
	_report("swell: a new match starts at normal size", _p(s, C).swell.is_empty() and _p(s, V).swell.is_empty())
