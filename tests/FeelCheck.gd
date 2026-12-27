extends Node

## Headless checks for Phase 4: combat that reads.
##	 godot --headless --path . res://tests/FeelCheck.tscn
##
## Phase 4 is done when he understands why he lost a heart EVERY time. These
## assert that the feedback exists and is wired to the right cause. They cannot
## tell you it FEELS like a hit; that needs eyes, a controller and a
## six-year-old.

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
	print("Combat readability check")

	# ---- camera shake ----
	var im := Impact.new()
	im.add(1.0)
	_check("trauma is capped at one", is_equal_approx(im.trauma, 1.0))
	im.add(0.5)
	_check("trauma cannot be pushed past one", is_equal_approx(im.trauma, 1.0))

	# Amplitude is trauma SQUARED, so a light knock is much subtler than half
	# a heavy one rather than merely half of it.
	# Sampled off phase zero: every axis is a sine, so at _time 0 they are all
	# exactly zero and any two traumas look identical.
	im._time = 0.013
	im.trauma = 1.0
	var big := im.sample().length()
	im.trauma = 0.5
	var small := im.sample().length()
	_check("a light knock is far subtler than a heavy one, not merely half",
		small < big * 0.35, "%.4f vs %.4f" % [small, big])

	# Decays to rest, and does not keep shaking forever.
	im.trauma = 1.0
	for _i in 200:
		im.update(1.0 / 60.0, null)
	_check("shake decays to rest", is_equal_approx(im.trauma, 0.0),
		"trauma %.4f" % im.trauma)

	# And the camera is actually PUT BACK, not left wherever the last frame was.
	var cam := Camera3D.new()
	add_child(cam)
	im.trauma = 1.0
	im.update(1.0 / 60.0, cam)
	var shaken: bool = cam.position.length() > 0.0001
	for _i in 200:
		im.update(1.0 / 60.0, cam)
	_check("the camera shakes and is then returned to rest",
		shaken and cam.position.length() < 0.0001
		and absf(cam.rotation.z) < 0.0001,
		"rest at %v roll %.4f" % [cam.position, cam.rotation.z])
	cam.queue_free()

	# ---- hit stop ----
	_check("time starts unscaled", is_equal_approx(Engine.time_scale, 1.0))
	Impact.hitstop(get_tree(), 0.05, 0.1)
	await get_tree().process_frame
	_check("a hit freezes the world", Engine.time_scale < 1.0,
		"time_scale %.2f" % Engine.time_scale)
	# A second hit during the freeze must not stack and strand the game slower.
	Impact.hitstop(get_tree(), 0.05, 0.1)
	await get_tree().create_timer(0.3, true, false, true).timeout
	_check("the freeze always lets go", is_equal_approx(Engine.time_scale, 1.0),
		"time_scale %.2f" % Engine.time_scale)

	# ---- the damage signal means damage ----
	var level: Node3D = load("res://scenes/levels/TestLevel.tscn").instantiate()
	add_child(level)
	await get_tree().process_frame
	await get_tree().process_frame
	var player: CharacterBody3D = level.get_node("Player")

	var hits: Array[Vector3] = []
	GameState.took_damage.connect(func(from: Vector3) -> void: hits.append(from))

	GameState._invulnerable_until = 0.0
	GameState.hearts = GameState.MAX_HEARTS
	var blow := Vector3(0, 0, -5)
	var landed: bool = GameState.take_damage(1, blow)
	_check("a hit that lands announces itself", landed and hits.size() == 1)
	_check("the announcement carries where the blow came from",
		hits.size() == 1 and hits[0].is_equal_approx(blow), str(hits))

	# Not while invulnerable, which is the whole point of i-frames.
	var blocked: bool = GameState.take_damage(1, blow)
	_check("a blocked hit announces nothing", not blocked and hits.size() == 1,
		"%d announcements" % hits.size())

	# And not on healing or respawn, which also change the hearts readout.
	GameState._invulnerable_until = 0.0
	GameState.heal(1)
	GameState.respawn()
	_check("healing and respawning are not damage", hits.size() == 1,
		"%d announcements" % hits.size())

	# ---- the player is moved by the blow ----
	GameState._invulnerable_until = 0.0
	player.global_position = Vector3(0, 0.1, 0)
	player.velocity = Vector3.ZERO
	player.impact.trauma = 0.0
	var source := Vector3(0, 0.1, -4)		 # struck from the north
	GameState.take_damage(1, source)
	var push := Vector3(player.velocity.x, 0.0, player.velocity.z)
	var want := (player.global_position - source)
	want.y = 0.0
	_check("the blow shoves him away from it, not merely off a number",
		push.length() > 1.0 and push.normalized().dot(want.normalized()) > 0.9,
		"push=%v expected toward %v" % [push, want.normalized()])
	_check("the blow lifts him, so the hit reads even while running",
		player.velocity.y > 0.0, "y velocity %.2f" % player.velocity.y)
	_check("the blow shakes the camera", player.impact.trauma > 0.5,
		"trauma %.2f" % player.impact.trauma)

	# A blow from nowhere must still move him somewhere.
	player.velocity = Vector3.ZERO
	GameState._invulnerable_until = 0.0
	GameState.take_damage(1, Vector3.INF)
	_check("a blow with no source still shoves him",
		Vector2(player.velocity.x, player.velocity.z).length() > 1.0,
		"velocity %v" % player.velocity)

	# ---- invulnerability is visible ----
	GameState._invulnerable_until = GameState._now() + 1.0
	var seen_hidden := false
	var seen_shown := false
	for _i in 40:
		player._update_blink()
		if player.mesh_root.visible: seen_shown = true
		else: seen_hidden = true
		await get_tree().process_frame
	_check("he blinks while he cannot be hurt", seen_hidden and seen_shown,
		"hidden=%s shown=%s" % [seen_hidden, seen_shown])
	GameState._invulnerable_until = 0.0
	player._update_blink()
	_check("and is left visible once he can be hurt again",
		player.mesh_root.visible)

	# ---- the screen says so too ----
	var veil: TextureRect = level.get_node("HUD/DamageVeil")
	veil._flash = 0.0
	veil._warn = false
	veil._process(0.0)
	var resting: float = veil.modulate.a
	veil._on_damage(Vector3.ZERO)
	veil._process(0.0)
	_check("the screen flashes when a heart is lost",
		veil.modulate.a > resting + 0.1, "%.2f then %.2f" % [resting, veil.modulate.a])
	for _i in 120:
		veil._process(1.0 / 60.0)
	_check("and the flash fades rather than staying up",
		veil.modulate.a < 0.02, "alpha %.2f" % veil.modulate.a)

	veil._on_health(1, GameState.MAX_HEARTS)
	var lo := 1.0
	var hi := 0.0
	for _i in 180:
		veil._process(1.0 / 60.0)
		lo = minf(lo, veil.modulate.a)
		hi = maxf(hi, veil.modulate.a)
	_check("the last heart pulses a warning", hi - lo > 0.05,
		"alpha ranged %.3f to %.3f" % [lo, hi])
	veil._on_health(3, GameState.MAX_HEARTS)

	# ---- the zombie's wind-up can be SEEN ----
	# It always had a telegraph, but only in its animation: if he was not
	# already watching that zombie, nothing told him a swing was coming.
	var z: CharacterBody3D = load("res://scenes/enemies/Zombie.tscn").instantiate()
	level.get_node("Zombies").add_child(z)
	z.global_position = Vector3(4, 0.1, 4)
	await get_tree().process_frame
	await get_tree().process_frame

	z.state = z.State.CHASE
	z._update_tell()
	var meshes: Array = z._meshes
	_check("a chasing zombie is not tinted",
		not meshes.is_empty() and meshes[0].material_overlay == null)

	z.state = z.State.WINDUP
	z._timer = z.windup_time
	z._update_tell()
	var early: float = z._flash_mat.albedo_color.a
	z._timer = z.windup_time * 0.1
	z._update_tell()
	var late: float = z._flash_mat.albedo_color.a
	_check("the tell brightens as the strike approaches, so it carries timing",
		late > early + 0.2, "%.2f then %.2f" % [early, late])
	_check("the tell is the colour that means danger everywhere else",
		Vector3(z._flash_mat.albedo_color.r - Palette.HAZARD.r,
			z._flash_mat.albedo_color.g - Palette.HAZARD.g,
			z._flash_mat.albedo_color.b - Palette.HAZARD.b).length() < 0.01,
		str(z._flash_mat.albedo_color))

	z.state = z.State.CHASE
	z._update_tell()
	_check("the tell clears once the zombie goes back to chasing",
		meshes[0].material_overlay == null)

	print("")
	if failures.is_empty():
		print("All checks passed.")
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
	get_tree().quit(0 if failures.is_empty() else 1)
