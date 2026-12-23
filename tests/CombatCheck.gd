extends Node

## Headless checks for the zombie attack cycle.
##	 godot --headless --path . res://tests/CombatCheck.tscn
##
## The thing being protected here is readability: the player must be able to
## see a hit coming and get out of it. A zombie that damages on contact passes
## no test in this file.

var failures: PackedStringArray = []
var level: Node3D
var player: CharacterBody3D
var zombie_scene: PackedScene


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("	 PASS  ", label)
	else:
		failures.append(label)
		print("	 FAIL  ", label, "	 ", detail)


func _ready() -> void:
	_run()


## Fresh zombie at a fixed spot, so no state bleeds between cases.
func _spawn(at: Vector3) -> CharacterBody3D:
	var z: CharacterBody3D = zombie_scene.instantiate()
	level.get_node("Zombies").add_child(z)
	z.global_position = at
	return z


func _reset_health() -> void:
	GameState.hearts = GameState.MAX_HEARTS
	GameState._invulnerable_until = 0.0


func _run() -> void:
	print("Combat check")

	level = load("res://scenes/levels/TestLevel.tscn").instantiate()
	add_child(level)
	await get_tree().process_frame
	await get_tree().process_frame

	player = level.get_node("Player")
	player.set_physics_process(false)	   # we place the player by hand
	zombie_scene = load("res://scenes/enemies/Zombie.tscn")

	# Clear the level's own zombies so they cannot interfere.
	for z in level.get_node("Zombies").get_children():
		z.free()
	await get_tree().process_frame

	player.global_position = Vector3(0, 0.1, 0)

	# ---- 1. a distant zombie chases ----
	_reset_health()
	var far_z := _spawn(Vector3(0, 0.1, -8))
	await get_tree().create_timer(0.3).timeout
	_check("a distant zombie is in CHASE",
		far_z.state == far_z.State.CHASE, "state=%d" % far_z.state)
	far_z.free()
	await get_tree().process_frame

	# ---- 2. contact alone must not cost a heart ----
	_reset_health()
	var near_z := _spawn(player.global_position + Vector3(0, 0, -1.0))
	await get_tree().create_timer(0.2).timeout
	_check("a zombie in reach winds up instead of hitting",
		near_z.state == near_z.State.WINDUP, "state=%d" % near_z.state)
	_check("contact alone costs no heart",
		GameState.hearts == GameState.MAX_HEARTS, "hearts=%d" % GameState.hearts)

	# ---- 3. standing in the wind-up does cost a heart ----
	await get_tree().create_timer(near_z.windup_time + near_z.strike_time + 0.2).timeout
	_check("standing through the wind-up costs a heart",
		GameState.hearts == GameState.MAX_HEARTS - 1, "hearts=%d" % GameState.hearts)
	near_z.free()
	await get_tree().process_frame

	# ---- 4. moving away during the wind-up avoids it entirely ----
	_reset_health()
	var dodge_z := _spawn(player.global_position + Vector3(0, 0, -1.0))
	await get_tree().create_timer(0.2).timeout
	_check("wind-up started before the dodge", dodge_z.state == dodge_z.State.WINDUP)
	player.global_position = Vector3(0, 0.1, 10)		# well beyond strike_reach
	await get_tree().create_timer(dodge_z.windup_time + dodge_z.strike_time + 0.3).timeout
	_check("moving out of the wind-up avoids all damage",
		GameState.hearts == GameState.MAX_HEARTS, "hearts=%d" % GameState.hearts)
	player.global_position = Vector3(0, 0.1, 0)
	dodge_z.free()
	await get_tree().process_frame

	# ---- 5. a committed zombie cannot chase or re-aim ----
	_reset_health()
	var committed := _spawn(player.global_position + Vector3(0, 0, -1.0))
	await get_tree().create_timer(0.2).timeout
	var held_at: Vector3 = committed.global_position
	player.global_position = Vector3(0, 0.1, 12)
	await get_tree().create_timer(0.3).timeout
	var moved: float = Vector2(
		committed.global_position.x - held_at.x,
		committed.global_position.z - held_at.z).length()
	_check("a committed zombie stops moving and cannot follow",
		moved < 0.05, "drifted %.3f units" % moved)

	# ---- 6. the wind-up drives the attack animation ----
	# The old assertion here watched mesh_root.scale, because the tell was a
	# placeholder capsule squash. The tell is now the attack clip itself, so
	# what matters is that the animator is asked for it while winding up.
	_check("the wind-up plays the attack animation",
		committed.animator.current == CharacterAnimator.ATTACK,
		"animator branch is '%s'" % committed.animator.current)
	_check("the attack clip is time-scaled to fit the commit cycle",
		committed.animator.tree != null and absf(float(committed.animator.tree.get(
			"parameters/%s/scale" % CharacterAnimator.ATTACK)) - 1.0) > 0.01,
		"an unscaled clip would still be winding up after the strike landed")

	# ---- 7. it recovers back to chasing ----
	# The player stays far away for this one. Moved back into range, the zombie
	# correctly reaches CHASE and then immediately begins a second wind-up, so
	# the check lands mid-cycle and reads RECOVER.
	await get_tree().create_timer(
		committed.windup_time + committed.strike_time + committed.recover_time + 0.4).timeout
	_check("the zombie returns to CHASE after recovering",
		committed.state == committed.State.CHASE, "state=%d" % committed.state)
	committed.free()
	await get_tree().process_frame

	# ---- 7b. the zombie faces the way it walks ----
	# The player had the same inverted facing and a symmetric capsule hid it on
	# both. Measured from the skeleton, so the check cannot agree with the bug.
	_reset_health()
	player.global_position = Vector3(0, 0.1, 0)
	var walker := _spawn(Vector3(0, 0.1, -9))
	await get_tree().create_timer(0.8).timeout
	var heading := Vector3(walker.velocity.x, 0.0, walker.velocity.z)
	var facing := ModelProbe.forward(walker)
	_check("the zombie is actually walking", heading.length() > 0.2,
		"velocity=%v" % heading)
	_check("the zombie faces its direction of travel",
		heading.length() > 0.2 and facing.dot(heading.normalized()) > 0.9,
		"facing=%v heading=%v dot=%.3f"
			% [facing, heading.normalized(), facing.dot(heading.normalized())])
	walker.free()
	await get_tree().process_frame

	# ---- a zombie must never freeze mid-chase ----
	# This is a regression guard with a real bug behind it. The baked navmesh
	# floats 0.5 above the floor, and the agent judges a waypoint reached by
	# 3D distance, so while path_desired_distance was also 0.5 that distance
	# could never close and a zombie would stop dead on the spot. It only
	# appeared once the floor became several pieces and paths grew
	# intermediate waypoints; on a single-box floor every path was two points
	# long and nothing ever hit it.
	#
	# Several spots, because the old bug struck at some and not others.
	_reset_health()
	player.global_position = Vector3(0, 0.1, 0)
	var frozen: PackedStringArray = []
	for spot in [Vector3(0, 0.1, -9), Vector3(0, 0.1, -7), Vector3(3, 0.1, -9),
			Vector3(-6, 0.1, 5), Vector3(8, 0.1, 3)]:
		var runner := _spawn(spot)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var from: Vector3 = runner.global_position
		for _f in 60:
			await get_tree().physics_frame
		var gained: float = Vector2(runner.global_position.x - from.x,
			runner.global_position.z - from.z).length()
		# 60 frames at speed 2.6 is about 2.6m; anything under a metre is a
		# zombie that stopped rather than one that merely turned a corner.
		if gained < 1.0:
			frozen.append("%v moved %.2fm" % [spot, gained])
		runner.free()
		await get_tree().process_frame
	_check("no zombie freezes mid-chase anywhere on the floor",
		frozen.is_empty(), ", ".join(frozen))

	# ---- 7c. a hit has to read as a hit ----
	# It used to vanish the instant it was struck: no flinch, no push, nothing
	# to tell the player their swing had connected.
	_reset_health()
	player.global_position = Vector3(0, 0.1, 0)
	var struck_z := _spawn(Vector3(0, 0.1, -2.0))
	await get_tree().create_timer(0.3).timeout
	var where: Vector3 = struck_z.global_position
	struck_z.bonk(player.global_position)
	await get_tree().physics_frame
	await get_tree().physics_frame

	_check("a struck zombie is still visible while it reels",
		struck_z.mesh_root.visible, "hidden immediately, as it used to be")
	_check("a struck zombie plays its stagger clip",
		struck_z.animator.current == CharacterAnimator.HIT,
		"animator branch is '%s'" % struck_z.animator.current)

	# Knocked away from the blow, not toward it.
	var shove := Vector3(struck_z.velocity.x, 0.0, struck_z.velocity.z)
	var away: Vector3 = where - player.global_position
	away.y = 0.0
	_check("a struck zombie is knocked away from the blow",
		shove.length() > 1.0 and shove.normalized().dot(away.normalized()) > 0.9,
		"shove=%v away=%v" % [shove, away.normalized()])
	_check("a struck zombie cannot be hit again",
		not struck_z.get_collision_layer_value(3))

	# And it does still burst, after reeling rather than instead of it.
	await get_tree().create_timer(
		struck_z.hit_reaction_time + struck_z.get_node("Poof").lifetime + 0.4).timeout
	_check("a struck zombie still bursts and is freed",
		not is_instance_valid(struck_z))

	# ---- 8. the strike must reach further than the stopping distance ----
	var probe: CharacterBody3D = zombie_scene.instantiate()
	_check("strike reaches past the stopping distance, so the tell matters",
		probe.strike_reach > probe.attack_range,
		"reach=%.2f range=%.2f" % [probe.strike_reach, probe.attack_range])
	probe.free()

	print("")
	if failures.is_empty():
		print("All checks passed.")
		get_tree().quit(0)
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
		get_tree().quit(1)
