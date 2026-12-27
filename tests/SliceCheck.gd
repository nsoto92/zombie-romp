extends Node

## Headless end-to-end check of the vertical slice.
##	 godot --headless --path . res://tests/SliceCheck.tscn
## Exits 0 if every check passes, 1 otherwise.
##
## This runs as a real scene rather than a --script main loop, because a
## custom main loop does not get the project's autoload globals and every
## gameplay script refers to GameState.

var failures: PackedStringArray = []
## How long a bonked zombie takes to vanish: it reels first, then bursts.
## Derived from the scene rather than hardcoded. A 0.9s wait here was fine
## until hit_reaction_time was added in front of the poof, and then it was
## 0.02s short, which presents as the level mysteriously not emptying.
var _death_time := 1.2


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("	 PASS  ", label)
	else:
		failures.append(label)
		print("	 FAIL  ", label, "	 ", detail)


func _ready() -> void:
	var probe: Node = load("res://scenes/enemies/Zombie.tscn").instantiate()
	_death_time = float(probe.hit_reaction_time) \
		+ float(probe.get_node("Poof").lifetime) + 0.3
	probe.free()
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
		# In front of the MODEL, not wherever the hitbox happens to be.
		victim.global_position = player.global_position + ModelProbe.forward(player)
		await get_tree().create_timer(0.4).timeout
		var hitbox: Area3D = player.get_node("MeshRoot/AttackArea")
		var overlaps: int = hitbox.get_overlapping_bodies().size()
		_check("attack hitbox sees the zombie", overlaps > 0, "overlaps=%d" % overlaps)
		player._swing()
		await get_tree().create_timer(_death_time).timeout
		_check("bonked zombie is freed", not is_instance_valid(victim))
	else:
		_check("bonked zombie is freed", false, "victim already gone before the swing")

	# ---- one swing must defeat one zombie, not a crowd ----
	# A swing used to bonk every body inside the hitbox, so a cluster of
	# zombies all burst at once. That reads as a glitch rather than a hit,
	# and it removes any reason to position yourself.
	var zombie_scene: PackedScene = load("res://scenes/enemies/Zombie.tscn")
	var crowd: Array[CharacterBody3D] = []
	var hit_centre: Vector3 = player.get_node("MeshRoot/AttackArea").global_position
	for i in 3:
		var z: CharacterBody3D = zombie_scene.instantiate()
		level.get_node("Zombies").add_child(z)
		# Clustered tightly around the hitbox centre, all comfortably inside it.
		z.global_position = hit_centre + Vector3(0.25 * (i - 1), 0.0, 0.25 * (i - 1))
		crowd.append(z)
	await get_tree().create_timer(0.4).timeout

	var inside: int = player.get_node("MeshRoot/AttackArea").get_overlapping_bodies().size()
	_check("all three crowd zombies are inside the hitbox", inside >= 3, "inside=%d" % inside)

	player._swing()
	await get_tree().create_timer(_death_time).timeout
	var alive: int = 0
	for z in crowd:
		if is_instance_valid(z):
			alive += 1
	_check("one swing defeats exactly one of a crowd",
		alive == 2, "%d of 3 survived, expected 2" % alive)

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

	# ---- zombie respawn, for playtesting ----
	# Three zombies, each gone for good, meant restarting the game to try the
	# combat again.
	var zs: Node3D = level.get_node("Zombies")
	# The ORIGINAL set, not whatever is alive now: earlier checks in this file
	# add zombies of their own, and respawn deliberately restores the level's
	# own spawns rather than anything added since.
	var started: int = level._spawns.size()
	for z in zs.get_children():
		if z.has_method(&"bonk"):
			z.bonk()
	await get_tree().create_timer(_death_time).timeout
	_check("bonking every zombie empties the level",
		zs.get_child_count() == 0, "%d left" % zs.get_child_count())

	level.respawn_zombies()
	await get_tree().process_frame
	var back := 0
	for z in zs.get_children():
		if z.has_method(&"bonk"):
			back += 1
	_check("respawn restores the original set, all bonkable",
		back == started, "%d of %d" % [back, started])

	# Respawning mid-death is the awkward case: a bonked zombie is sitting in
	# an await waiting on its poof before freeing itself, so the respawn frees
	# it out from under a pending coroutine.
	zs.get_child(0).bonk()
	level.respawn_zombies()
	await get_tree().create_timer(1.0).timeout
	var after_death := 0
	for z in zs.get_children():
		if z.has_method(&"bonk"):
			after_death += 1
	_check("respawning while one is still dying is safe",
		after_death == started, "%d of %d" % [after_death, started])

	print("")
	if failures.is_empty():
		print("All checks passed.")
		get_tree().quit(0)
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
		get_tree().quit(1)
