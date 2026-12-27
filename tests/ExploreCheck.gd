extends Node

## Headless checks for Phase 5: reasons to explore.
##	 godot --headless --path . res://tests/ExploreCheck.tscn
##
## Stars that need a jump are fetched by running and jumping with real input. A
## star he can see and cannot reach is worse than no star. Whether he WANTS to
## go looking is the actual point, and only he can answer that.

var failures: PackedStringArray = []
var level: Node3D
var player: CharacterBody3D


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("	 PASS  ", label)
	else:
		failures.append(label)
		print("	 FAIL  ", label, "	 ", detail)


func _ready() -> void:
	_run()


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().physics_frame


func _load_level() -> void:
	level = load("res://scenes/levels/TestLevel.tscn").instantiate()
	add_child(level)
	await _frames(4)
	player = level.get_node("Player")
	for z in level.get_node("Zombies").get_children():
		z.free()
	for s in get_tree().get_nodes_in_group(&"spawners"):
		s.set_physics_process(false)


func _star(id: StringName) -> Star:
	return level.get_node_or_null("Star_%s" % id)


## Runs along x from `from` in the direction of `dir`, jumps on passing
## `jump_x`, and holds on until landing or falling.
func _run_and_jump(from: Vector3, dir: float, jump_x: float) -> void:
	player.velocity = Vector3.ZERO
	player.global_position = from
	player.camera_pivot.rotation.y = -dir * PI * 0.5
	await _frames(3)
	Input.action_press(&"move_forward")
	for _i in 120:
		await get_tree().physics_frame
		if (player.global_position.x - jump_x) * dir >= 0.0:
			break
	Input.action_press(&"jump")
	await _frames(6)
	for _i in 90:
		await get_tree().physics_frame
		if player.is_on_floor() or player.global_position.y < -3.0:
			break
	Input.action_release(&"jump")
	Input.action_release(&"move_forward")


func _run() -> void:
	print("Exploration check")
	await _load_level()
	var row: Control = level.get_node("HUD/StarCount")
	var total: int = level.STARS.size()

	_check("the row shows the whole goal from the start, all of it empty",
		row.total == total and row.shown == 0 and total == 5,
		"%d of %d" % [row.shown, row.total])
	_check("every star is in the level",
		get_tree().get_nodes_in_group(&"stars").size() == total)

	# ---- every star can be got ----
	# The map publishes its first paths a few frames after the bake.
	var map := level.get_world_3d().navigation_map
	for _i in 60:
		if not NavigationServer3D.map_get_path(
				map, Vector3(0, 0.5, 6), Vector3(0, 0.5, 0), true).is_empty():
			break
		await get_tree().physics_frame
	for id: StringName in [&"behind", &"meadow", &"corner"]:
		var spot: Vector3 = level.STARS[id]
		var path := NavigationServer3D.map_get_path(map, Vector3(0, 0.5, 6), spot, true)
		var gap := INF
		if not path.is_empty():
			var last := path[path.size() - 1]
			gap = Vector2(last.x - spot.x, last.z - spot.z).length()
		_check("'%s' can be walked to" % id, gap < 0.6, "stops %.2f short" % gap)

	# From the start he has to be able to see one, or he never learns to look.
	var eye := player.global_position + Vector3(0, 1.4, 0)
	for id: StringName in [&"leap", &"perch"]:
		var ray := PhysicsRayQueryParameters3D.create(eye, level.STARS[id], 1)
		_check("'%s' is in plain sight from the start" % id,
			level.get_world_3d().direct_space_state.intersect_ray(ray).is_empty())
	var hidden := PhysicsRayQueryParameters3D.create(eye, level.STARS[&"behind"], 1)
	_check("'behind' really is hidden",
		not level.get_world_3d().direct_space_state.intersect_ray(hidden).is_empty())

	# ---- the leap, by actually leaping ----
	var rings: int = player.sfx.played[Sfx.STAR]
	# Early and late. The reach used to be worked out on paper, by
	# a sum that assumed the boost lasted; in play it did not, and nobody could
	# have crossed. So this one runs and jumps.
	for jump_x: float in [-9.2, -10.6]:
		await _run_and_jump(Vector3(-3, 0.1, 0), -1.0, jump_x)
		_check("jumping at x %.1f clears the pit" % jump_x,
			player.is_on_floor() and player.global_position.x < -15.9,
			"ended at %v" % player.global_position)
	_check("the long jump over the pit collects its star",
		GameState.has_star(&"leap"), "ended at %v" % player.global_position)
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(0, 0.1, 6)
	_check("a star rings", player.sfx.played[Sfx.STAR] == rings + 1)
	await _frames(int(row.ARRIVE * 60.0) + 12)
	_check("the row ticks up", row.shown == 1, "shows %d" % row.shown)
	await _frames(120)
	_check("the star is gone from the world", _star(&"leap") == null)

	# ---- the perch, likewise ----
	await _run_and_jump(Vector3(9, 3.1, -14), 1.0, 14.5)
	_check("a hop off the terrace collects the perch star",
		GameState.has_star(&"perch"), "ended at %v" % player.global_position)

	# ---- nothing takes a star away ----
	GameState.set_checkpoint(Transform3D(Basis(), Vector3(0, 0.1, 6)))
	GameState._invulnerable_until = 0.0
	GameState.hearts = 1
	GameState.take_damage(1, Vector3.ZERO)
	await _frames(int(GameState.RESPAWN_DELAY * 60.0) + 20)
	_check("losing every heart costs no stars", GameState.stars_found() == 2
		and row.shown == 2, "%d found, %d shown" % [GameState.stars_found(), row.shown])

	# Touched on the way down still counts, however badly the jump ends.
	_check("the same star cannot be counted twice",
		not GameState.collect_star(&"leap") and GameState.stars_found() == 2)

	level.free()
	await _frames(2)
	await _load_level()
	row = level.get_node("HUD/StarCount")
	_check("coming back to the area remembers what he found",
		row.shown == 2 and _star(&"leap") == null and _star(&"behind") != null,
		"row shows %d" % row.shown)

	# ---- finishing ----
	var fanfares: int = player.sfx.played[Sfx.FANFARE]
	rings = player.sfx.played[Sfx.STAR]
	for id: StringName in [&"behind", &"meadow", &"corner"]:
		player.velocity = Vector3.ZERO
		player.global_position = level.STARS[id] - Vector3(0, 0.8, 0)
		# Faster than the row can animate, which must not lose count.
		await _frames(8)
	_check("walking into the rest finds them all", GameState.area_complete(),
		"%d of %d" % [GameState.stars_found(), total])
	_check("only the last one gets the fanfare",
		player.sfx.played[Sfx.FANFARE] == fanfares + 1
		and player.sfx.played[Sfx.STAR] == rings + 2)
	await _frames(80)
	_check("the row ends up full however fast they came", row.shown == total,
		"shows %d" % row.shown)

	print("")
	if failures.is_empty():
		print("All checks passed.")
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
	get_tree().quit(0 if failures.is_empty() else 1)
