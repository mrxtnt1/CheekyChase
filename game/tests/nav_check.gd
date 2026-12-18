extends Node
## Navigation connectivity check for the arena: every spawn, pickup and key area must be reachable
## from the plaza fountain over the baked navmesh (stairs, doors, gates included).
## godot --headless --path game res://tests/nav_check.tscn

const POINTS := {
	"cafeteria": Vector3(-20.0, 0, -22.6), "lobby": Vector3(0.0, 0, -21.0), "rec_room": Vector3(15.0, 0, -22.4),
	"storage": Vector3(31.0, 0, -21.2), "lounge": Vector3(-4.5, 3.6, -24.2), "balcony_w": Vector3(-24.0, 3.6, -16.6),
	"balcony_e": Vector3(24.0, 3.6, -16.6), "court": Vector3(-18.0, 0, 15.0), "pitch": Vector3(18.0, 0, 15.0),
	"south_walk": Vector3(0.0, 0, 26.0), "deck": Vector3(-27.4, 0.2, -1.3), "amphi": Vector3(31.4, 1.26, -1.0),
	"kiosk": Vector3(-31.0, 0, 3.5), "amphi_stair_low": Vector3(28.6, 0.2, -6.6), "amphi_stair_mid": Vector3(29.7, 0.63, -6.6),
	"amphi_stair_top": Vector3(31.0, 1.2, -6.6), "amphi_t0": Vector3(28.7, 0.42, -1.0), "amphi_t1": Vector3(30.0, 0.84, -1.0),
}


func _ready() -> void:
	await get_tree().process_frame
	var level := Level.new()
	get_tree().root.add_child(level)
	level.build(true)
	await level.built
	var map := level.nav_region.get_navigation_map()
	for i in 4:
		await get_tree().physics_frame
	NavigationServer3D.map_force_update(map)
	var origin := NavigationServer3D.map_get_closest_point(map, Vector3(4.0, 0, -2.5))
	var fails := 0
	var checked := 0
	var targets := POINTS.duplicate()
	for i in level.spawn_points.size():
		targets["spawn_%d" % i] = level.spawn_points[i].origin
	for i in level.pickup_spots.size():
		targets["pickup_%d" % i] = level.pickup_spots[i]
	for key in targets.keys():
		var p: Vector3 = targets[key]
		var snap := NavigationServer3D.map_get_closest_point(map, p)
		var path := NavigationServer3D.map_get_path(map, origin, snap, true)
		checked += 1
		var ok := path.size() > 0 and path[path.size() - 1].distance_to(snap) < 0.6 and snap.distance_to(p) < 1.6
		var length := 0.0
		for j in range(1, path.size()):
			length += path[j].distance_to(path[j - 1])
		if not ok:
			fails += 1
			print("NAV FAIL ", key, " target=", p, " snapped=", snap, " path_end=", path[path.size() - 1] if path.size() > 0 else Vector3.INF)
		else:
			print("nav ok   ", key, "  len=%.1f" % length)
	print("NAV_CHECK ", "PASS" if fails == 0 else "FAIL", " (%d/%d reachable)" % [checked - fails, checked])
	get_tree().quit()
