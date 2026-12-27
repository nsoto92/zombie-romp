extends Node

## Headless checks for encounters: the swing, zombie variety, spawners and the
## way back to a checkpoint.
##	 godot --headless --path . res://tests/EncounterCheck.tscn
##
## The swing is driven through real input actions and measured against the way
## the MODEL faces. The hitbox spent four phases behind the player because the
## older check placed its victim to suit the hitbox, and so agreed with the bug.

const ZOMBIE := preload("res://scenes/enemies/Zombie.tscn")
const RUNNER := preload("res://scenes/enemies/Runner.tscn")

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


func _press(action: StringName, frames := 3) -> void:
	Input.action_press(action)
	await _frames(frames)
	Input.action_release(action)


func _spawn(scene: PackedScene, at: Vector3) -> CharacterBody3D:
	var z: CharacterBody3D = scene.instantiate()
	level.get_node("Zombies").add_child(z)
	z.global_position = at
	return z


func _heal() -> void:
	GameState.hearts = GameState.MAX_HEARTS
	GameState._invulnerable_until = 0.0


func _run() -> void:
	print("Encounter check")
	level = load("res://scenes/levels/TestLevel.tscn").instantiate()
	add_child(level)
	await _frames(3)
	player = level.get_node("Player")
	for z in level.get_node("Zombies").get_children():
		z.free()

	await _check_swing()
	await _check_runner()
	await _check_spawner()
	await _check_respawn()

	print("")
	if failures.is_empty():
		print("All checks passed.")
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
	get_tree().quit(0 if failures.is_empty() else 1)


func _check_swing() -> void:
	# Several headings, so a hitbox that is right only at rest is caught.
	for move: StringName in [&"move_forward", &"move_back", &"move_left"]:
		player.global_position = Vector3(0, 0.1, 0)
		await _press(move, 20)
		await _frames(15)
		var facing := ModelProbe.forward(player)
		for ahead: bool in [true, false]:
			var z := _spawn(ZOMBIE,
				player.global_position + facing * (1.5 if ahead else -1.5))
			z.set_physics_process(false)
			await _frames(3)
			await _press(&"attack")
			await _frames(int(player.attack_cooldown * 60.0) + 4)
			var hit: bool = not is_instance_valid(z) or z._dying
			_check("%s: a zombie %s is %s" % [move,
				"in front" if ahead else "behind", "hit" if ahead else "not hit"],
				hit == ahead, "hit=%s" % hit)
			if is_instance_valid(z):
				z.free()

	# The arc is a promise about reach, so the hitbox has to keep it.
	var shape: SphereShape3D = player.get_node(
		"MeshRoot/AttackArea/CollisionShape3D").shape
	var centre: Vector3 = player.attack_area.position
	var worst := 0.0
	for i in 21:
		var p := SwingArc.edge(i / 20.0)
		worst = maxf(worst, Vector2(p.x - centre.x, p.z - centre.z).length())
	var probe: CharacterBody3D = RUNNER.instantiate()
	var body: float = probe.get_node("CollisionShape3D").shape.radius
	probe.free()
	_check("the arc never shows reach the hitbox lacks",
		worst <= shape.radius + body, "%.2f vs %.2f" % [worst, shape.radius + body])

	_check("the arc crosses dead ahead exactly at contact",
		is_equal_approx(SwingArc.sample(0.45, 0.45).x, 0.5))
	var seen := false
	var whooshes: int = player.sfx.played[Sfx.SWING]
	var bonks: int = player.sfx.played[Sfx.BONK]
	Input.action_press(&"attack")
	for _i in int(player.attack_cooldown * 60.0) + 6:
		await get_tree().physics_frame
		seen = seen or player.arc.node.visible
	Input.action_release(&"attack")
	_check("a swing is drawn, then cleared away",
		seen and not player.arc.node.visible, "seen=%s" % seen)
	_check("a miss sounds like a swing and not like a hit",
		player.sfx.played[Sfx.SWING] == whooshes + 1
		and player.sfx.played[Sfx.BONK] == bonks)

	var target := _spawn(ZOMBIE,
		player.global_position + ModelProbe.forward(player) * 1.3)
	target.set_physics_process(false)
	await _frames(3)
	await _press(&"attack", 40)
	_check("a hit adds the bonk", player.sfx.played[Sfx.BONK] == bonks + 1)
	if is_instance_valid(target):
		target.free()

	_heal()
	var ouches: int = player.sfx.played[Sfx.HURT]
	GameState.take_damage(1, Vector3(0, 0, -5))
	_check("losing a heart has its own sound",
		player.sfx.played[Sfx.HURT] == ouches + 1)
	await _frames(30)


func _check_runner() -> void:
	var r: CharacterBody3D = RUNNER.instantiate()
	var w: CharacterBody3D = ZOMBIE.instantiate()
	_check("the runner is clearly faster than a walker", r.speed > w.speed * 1.4)
	_check("but he can always outrun it", r.speed < player.max_speed * 0.75,
		"%.1f vs %.1f" % [r.speed, player.max_speed])
	_check("the runner gives just as long a warning", r.windup_time >= w.windup_time)
	_check("and ignoring the warning still costs him", r.strike_reach > r.attack_range)
	_check("the runner is smaller, so it reads apart by outline",
		r.get_node("MeshRoot/Model").scale.y < w.get_node("MeshRoot/Model").scale.y * 0.85)
	r.free()
	w.free()

	_heal()
	player.global_position = Vector3(0, 0.1, 0)
	var walker := _spawn(ZOMBIE, Vector3(-3, 0.1, -9))
	var runner := _spawn(RUNNER, Vector3(3, 0.1, -9))
	await _frames(3)
	var from_w := walker.global_position
	var from_r := runner.global_position
	await _frames(60)
	var gone_w := walker.global_position.distance_to(from_w)
	var gone_r := runner.global_position.distance_to(from_r)
	_check("in the level, the runner really covers more ground",
		gone_r > gone_w * 1.4 and gone_w > 1.0, "%.2fm vs %.2fm" % [gone_r, gone_w])
	_check("its legs are sped up to match", is_equal_approx(float(
		runner.animator.tree.get("parameters/ground_rate/scale")), runner.leg_rate))
	for z: CharacterBody3D in [walker, runner]:
		var plain := true
		for m: MeshInstance3D in z._meshes:
			for i in m.mesh.get_surface_count():
				var mat := m.get_active_material(i) as ShaderMaterial
				if mat == null or mat.shader != z._SKIN \
						or mat.get_shader_parameter(&"albedo_tex") == null:
					plain = false
		_check("%s wears the readable, gore-free skin on every part" % z.name, plain)
	_check("tinting one kind leaves the other alone",
		runner._meshes[0].get_active_material(0) != walker._meshes[0].get_active_material(0))
	walker.free()
	runner.free()


func _check_spawner() -> void:
	var s: ZombieSpawner = level.get_node("MeadowSpawner")
	await _frames(30)
	_check("a spawner sleeps while he is far away", not s.awake and s.alive() == 0)
	_check("running past below a terrace does not wake it",
		not level.get_node("TerraceSpawner").awake)

	_heal()
	s.interval = 0.2
	# Standing right on it: the case where it could appear in his lap.
	player.global_position = s.global_position + Vector3.UP * 0.1
	var gaps: Array[float] = []
	var kinds: Dictionary = {}
	var states: Array[bool] = []
	s.spawned.connect(func(z: Node3D) -> void:
		var d := z.global_position - player.global_position
		gaps.append(Vector2(d.x, d.z).length())
		kinds[z.scene_file_path] = true
		states.append(z.state == z.State.EMERGE and z.mesh_root.position.y < -1.0))
	# An empty box when passed by value: lambdas capture ints by copy.
	var finished: Array[bool] = []
	s.cleared.connect(func() -> void: finished.append(true))
	s.clear_radius = 2.0	 # spread is 3.0, so a legal ring still exists

	await _frames(20)
	_check("he wakes it by coming near", s.awake and s.alive() >= 1,
		"awake=%s alive=%d" % [s.awake, s.alive()])
	var first: CharacterBody3D = s.get_child(0)
	var put := first.global_position
	_check("a zombie arrives by climbing out, doing nothing else",
		first.state == first.State.EMERGE)
	await _frames(20)
	_check("and stays put and harmless while it climbs",
		first.global_position.distance_to(put) < 0.3
		and GameState.hearts == GameState.MAX_HEARTS,
		"moved %.2f" % first.global_position.distance_to(put))
	await _frames(int(first.emerge_time * 60.0))
	_check("then it stands on the ground and joins in",
		first.state != first.State.EMERGE
		and is_zero_approx(first.mesh_root.position.y)
		and not first.dirt.emitting)

	var most := 0
	for _i in 900:
		most = maxi(most, s.alive())
		_heal()
		for z in s.get_children():
			if not z._dying and z.state != z.State.EMERGE:
				z.bonk()
		if not finished.is_empty():
			break
		await get_tree().physics_frame
	_check("never more at once than its limit", most <= s.max_alive, "%d" % most)
	_check("it gives exactly what it promised, then stays cleared",
		gaps.size() == s.total and finished.size() == 1,
		"%d spawned, cleared %d" % [gaps.size(), finished.size()])
	_check("no zombie ever arrives on top of him",
		not gaps.is_empty() and gaps.min() >= s.clear_radius, str(gaps))
	_check("every arrival starts underground", not states.has(false))
	_check("one spawner mixes the kinds", kinds.size() == 2, str(kinds.keys()))

	s.reset()
	_check("the debug respawn can start it over", not s.awake and s.spent == 0)
	player.global_position = Vector3(0, 0.1, 0)
	await _frames(2)

	var t: ZombieSpawner = level.get_node("TerraceSpawner")
	t.clear_radius = 1.0
	player.global_position = t.global_position + Vector3(4, 0.1, 0)
	await _frames(20)
	_check("the terrace spawner places its zombies on the terrace",
		t.alive() > 0 and absf(t.get_child(0).global_position.y - 3.0) < 0.3,
		"alive=%d" % t.alive())
	t.reset()


func _check_respawn() -> void:
	var iris: ColorRect = level.get_node("HUD/RespawnIris")
	_check("the iris is out of the way during play", not iris.visible)

	var spot := Vector3(0, 0.1, 6)
	player.global_position = Vector3(0, 0.1, -4)
	GameState.set_checkpoint(Transform3D(Basis(), spot))
	var z := _spawn(ZOMBIE, Vector3(6, 0.1, -4))
	await _frames(2)
	var home := z.global_position
	await _frames(40)

	_heal()
	GameState.hearts = 1
	GameState.take_damage(1, player.global_position + Vector3(1, 0, 0))
	await _frames(1)
	_check("losing the last heart does not teleport him on the spot",
		GameState.respawning and player.global_position.distance_to(spot) > 5.0)
	_check("nothing can hurt him on the way back",
		not GameState.take_damage(1, Vector3.ZERO))

	Input.action_press(&"move_left")
	Input.action_press(&"attack")
	var darkest := 1.0
	var at_move := 1.0
	for _i in 120:
		await get_tree().physics_frame
		darkest = minf(darkest, iris.openness)
		if not GameState.respawning:
			at_move = darkest
			break
	_check("the iris is fully closed before he is moved",
		is_zero_approx(at_move), "openness %.2f" % at_move)
	_check("he is back at the checkpoint with every heart",
		player.global_position.distance_to(spot) < 0.5
		and GameState.hearts == GameState.MAX_HEARTS,
		"at %v hearts %d" % [player.global_position, GameState.hearts])
	_check("zombies go back where they came from",
		z.global_position.distance_to(home) < 0.3,
		"%v vs %v" % [z.global_position, home])
	await _frames(2)
	_check("a button held through it does not fire", player._cooldown_timer <= 0.0)
	Input.action_release(&"move_left")
	Input.action_release(&"attack")
	await _frames(45)
	_check("and the world opens up again", not iris.visible,
		"openness %.2f" % iris.openness)

	# Falling asks every frame until he is moved. One fall is one respawn.
	var count: Array[int] = [0]
	GameState.player_respawned.connect(func() -> void: count[0] += 1)
	player.global_position = Vector3(-13, -12, 0)
	await _frames(int(GameState.RESPAWN_DELAY * 60.0) + 20)
	_check("falling in the pit brings him back exactly once",
		count[0] == 1 and player.global_position.distance_to(spot) < 0.5,
		"%d respawns, at %v" % [count[0], player.global_position])
	z.free()
