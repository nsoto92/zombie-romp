extends Node

## Headless end-to-end check of the vertical slice.
##	 godot --headless --path . res://tests/SliceCheck.tscn
## Exits 0 if every check passes, 1 otherwise.
##
## This runs as a real scene rather than a --script main loop, because a
## custom main loop does not get the project's autoload globals and every
## gameplay script refers to GameState.

var failures: PackedStringArray = []


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("	 PASS  ", label)
	else:
		failures.append(label)
		print("	 FAIL  ", label, "	 ", detail)


func _ready() -> void:
	_run()


func _run() -> void:
	print("Vertical slice check")

	var level: Node3D = load("res://scenes/levels/TestLevel.tscn").instantiate()
	add_child(level)
	await get_tree().process_frame
	await get_tree().process_frame

	var player: CharacterBody3D = level.get_node("Player")
	var zombies: Array = level.get_node("Zombies").get_children()
	_check("level loads with a player and 3 zombies",
		player != null and zombies.size() == 3, "zombies=%d" % zombies.size())

	var region: NavigationRegion3D = level.get_node("NavigationRegion3D")
	var verts: int = region.navigation_mesh.get_vertices().size()
	_check("navigation mesh baked from colliders", verts > 0, "vertices=%d" % verts)

	# Navigation: a zombie must close distance on the player.
	var chaser: CharacterBody3D = zombies[0]
	var before: float = chaser.global_position.distance_to(player.global_position)
	await get_tree().create_timer(2.0).timeout
	var after: float = chaser.global_position.distance_to(player.global_position)
	_check("zombie paths toward the player", after < before - 0.5,
		"before=%.2f after=%.2f" % [before, after])

	# Combat: a swing removes a zombie standing in the hitbox.
	var victim: CharacterBody3D = zombies[1]
	if is_instance_valid(victim):
		victim.global_position = player.global_position + Vector3(0, 0, -1.0)
		await get_tree().create_timer(0.4).timeout
		var hitbox: Area3D = player.get_node("MeshRoot/AttackArea")
		var overlaps: int = hitbox.get_overlapping_bodies().size()
		_check("attack hitbox sees the zombie", overlaps > 0, "overlaps=%d" % overlaps)
		player._swing()
		await get_tree().create_timer(1.0).timeout
		_check("bonked zombie is freed", not is_instance_valid(victim))
	else:
		_check("bonked zombie is freed", false, "victim already gone before the swing")

	# Hearts and invulnerability window.
	GameState.hearts = GameState.MAX_HEARTS
	GameState._invulnerable_until = 0.0
	var landed: bool = GameState.take_damage(1)
	_check("damage lands and costs a heart", landed and GameState.hearts == 2,
		"hearts=%d" % GameState.hearts)
	_check("second immediate hit is blocked by i-frames", not GameState.take_damage(1))

	# Checkpoint respawn restores hearts and position, losing nothing.
	GameState.set_checkpoint(Transform3D(Basis(), Vector3(3, 1, 3)))
	player.global_position = Vector3(50, -40, 50)
	GameState.hearts = 0
	GameState.respawn()
	await get_tree().process_frame
	_check("respawn refills hearts", GameState.hearts == GameState.MAX_HEARTS,
		"hearts=%d" % GameState.hearts)
	_check("respawn returns the player to the checkpoint",
		player.global_position.distance_to(Vector3(3, 1, 3)) < 0.01,
		"pos=%v" % player.global_position)

	print("")
	if failures.is_empty():
		print("All checks passed.")
		get_tree().quit(0)
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
		get_tree().quit(1)
