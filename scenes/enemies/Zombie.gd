extends CharacterBody3D

## Chases the player, then telegraphs a strike before it lands.
##
## The wind-up is the point. The original behaviour damaged the player on
## contact with no warning, which failed the readability rule outright: he lost
## a heart with no idea why. Now the zombie stops, visibly coils, and only then
## strikes.
##
## Once it commits to a wind-up it stops moving and cannot re-aim, so backing
## away ALWAYS works. That is deliberate, not an oversight. A six-year-old needs
## the escape to be reliable, not skilful.
##
## There is no death animation or gore: the zombie bursts into particles.

enum State { CHASE, WINDUP, STRIKE, RECOVER, EMERGE }

signal struck
signal windup_started

@export var speed := 2.6
@export var gravity := 28.0
@export var turn_speed := 8.0
@export var repath_interval := 0.25

@export_group("Variant")
## How one kind is told from another at a glance, together with its size.
## Never red or gold: see Palette.
@export var skin_tint := Color.WHITE
## 0 keeps the model's own colours, 1 replaces them with the tint.
@export_range(0.0, 1.0) var tint_strength := 0.0
## Leg speed while moving. See CharacterAnimator.ground_rate.
@export var leg_rate := 1.0

@export_group("Arriving")
## Time spent climbing out of the ground, harmless, when a spawner makes one.
@export var emerge_time := 1.1
@export var emerge_depth := 1.7
## Stands still this long after the player respawns, so coming back is calm.
@export var calm_time := 1.5

@export_group("Attack")
## Distance at which the zombie stops chasing and begins its wind-up.
@export var attack_range := 1.7
## Seconds of visible tell before the strike lands. Generous on purpose.
@export var windup_time := 0.6
@export var strike_time := 0.15
@export var recover_time := 0.8
## How far the strike reaches. Deliberately longer than attack_range, so
## standing still during the wind-up gets you hit and moving away is what
## saves you. If these were equal, ignoring the tell would cost nothing.
@export var strike_reach := 2.1
@export var damage := 1

@export_group("Hit reaction")
## How long the zombie visibly reels before bursting. The whole point is that a
## hit reads AS a hit: it used to vanish the instant it was struck, with no
## flinch and no push, so there was nothing to tell the player their swing had
## connected. Kept short, because the burst is the reward.
@export var hit_reaction_time := 0.28
## Shoved away from whatever hit it, then dragged back to a stop.
@export var knockback_speed := 7.0
@export var knockback_lift := 2.5
@export var knockback_drag := 14.0
## A brief white wash over the model. Asset independent, so it survives any
## future change of character.
@export var flash_time := 0.12
## How strongly the wind-up tell glows at the moment of the strike.
@export var tell_strength := 0.55

@onready var agent: NavigationAgent3D = $NavigationAgent3D
@onready var mesh_root: Node3D = $MeshRoot
@onready var poof: GPUParticles3D = $Poof
@onready var dirt: GPUParticles3D = $Dirt

var _hit_timer := 0.0
var _meshes: Array[MeshInstance3D] = []
var _flash_mat: StandardMaterial3D

## Read by tests and by the tuning overlay. Not for gameplay branching.
var state: State = State.CHASE
var animator := CharacterAnimator.new()

## glTF carries no loop flag, so Godot imports every clip as one-shot.
const _LOOPING: PackedStringArray = ["idle", "walk"]
const _SKIN := preload("res://scripts/zombie_skin.gdshader")

var _player: Node3D
var _repath := 0.0
var _timer := 0.0
var _dying := false
var _calm := 0.0
## Where it goes back to when the player respawns. INF until it has settled.
var _home := Vector3.INF


func _ready() -> void:
	add_to_group(&"zombies")
	_player = get_tree().get_first_node_in_group(&"player")
	_setup_animation()
	dirt.material_override = Palette.dirt()
	dirt.process_material = _dirt_motion()
	GameState.player_respawned.connect(_go_home)


## Clods thrown up in a ring around the feet. Built here rather than embedded in
## the scene, where it makes every headless import report a leaked shader.
static func _dirt_motion() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	m.emission_ring_axis = Vector3.UP
	m.emission_ring_height = 0.05
	m.emission_ring_radius = 0.5
	m.emission_ring_inner_radius = 0.2
	m.direction = Vector3.UP
	m.spread = 35.0
	m.initial_velocity_min = 1.5
	m.initial_velocity_max = 3.0
	m.gravity = Vector3(0, -9, 0)
	m.scale_min = 0.6
	m.scale_max = 1.3
	return m


## Climb out of the ground here. Called by a spawner after placing it.
func emerge() -> void:
	state = State.EMERGE
	_timer = emerge_time
	mesh_root.position.y = -emerge_depth
	dirt.emitting = true
	if _player != null:
		var to := _player.global_position - global_position
		mesh_root.rotation.y = atan2(to.x, to.z)


## Back to where it started, so the checkpoint is never camped by whatever
## chased him there. Happens behind the closed iris, so it is not seen.
func _go_home() -> void:
	if _dying or not _home.is_finite():
		return
	state = State.CHASE
	mesh_root.position.y = 0.0
	dirt.emitting = false
	velocity = Vector3.ZERO
	global_position = _home
	_calm = calm_time
	_repath = 0.0


## Silent when the model is absent, so the scene still runs with no art.
func _setup_animation() -> void:
	var model := get_node_or_null(^"MeshRoot/Model")
	if model == null:
		return
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var ap: AnimationPlayer = players[0]
	CharacterAnimator.apply_loops(ap, _LOOPING)
	var stride := CharacterAnimator.read_stride(
		"res://assets/models/zombie/zombie.stride.json")
	animator.ground_rate = leg_rate
	# The attack clip is time-scaled to the whole commit cycle, so the
	# visible wind-up finishes exactly as the strike lands.
	add_child(animator.build(ap, ["idle", "walk"], stride, "attack", {},
		windup_time + strike_time + recover_time, "stagger", hit_reaction_time))

	for m in model.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(m)
		_tint(m)
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD


## Dresses the model in the shared zombie skin.
##
## The imported materials arrive fully METALLIC with no metallic map, and metal
## has no colour of its own, so every zombie rendered as a black silhouette.
## The shader also hides the gore painted into the texture; see it for why.
func _tint(m: MeshInstance3D) -> void:
	for i in m.mesh.get_surface_count():
		var source := m.get_active_material(i) as BaseMaterial3D
		if source == null:
			continue
		var mat := ShaderMaterial.new()
		mat.shader = _SKIN
		mat.set_shader_parameter(&"albedo_tex", source.albedo_texture)
		mat.set_shader_parameter(&"normal_tex", source.normal_texture)
		mat.set_shader_parameter(&"tint", skin_tint)
		mat.set_shader_parameter(&"tint_strength", tint_strength)
		m.set_surface_override_material(i, mat)


func _physics_process(delta: float) -> void:
	if not _home.is_finite():
		_home = global_position
	if _dying:
		# Still simulated while reeling, so the knockback actually carries it and
		# the stagger clip gets driven. Returning early here is what made a hit
		# look like a disappearance.
		velocity.y -= gravity * delta
		velocity.x = move_toward(velocity.x, 0.0, knockback_drag * delta)
		velocity.z = move_toward(velocity.z, 0.0, knockback_drag * delta)
		_hit_timer = maxf(0.0, _hit_timer - delta)
		_wash(Color.WHITE,
			clampf(_hit_timer - (hit_reaction_time - flash_time), 0.0, flash_time)
			/ maxf(flash_time, 0.001))
		_update_anim()
		move_and_slide()
		return

	velocity.y -= gravity * delta

	if _player == null:
		_player = get_tree().get_first_node_in_group(&"player")

	_update_tell()

	match state:
		State.CHASE:
			_chase(delta)
		State.WINDUP:
			_hold()
			_timer -= delta
			if _timer <= 0.0:
				_enter_strike()
		State.STRIKE:
			_hold()
			_timer -= delta
			if _timer <= 0.0:
				state = State.RECOVER
				_timer = recover_time
		State.RECOVER:
			_hold()
			_timer -= delta
			if _timer <= 0.0:
				state = State.CHASE
		State.EMERGE:
			_hold()
			_timer -= delta
			var left := clampf(_timer / maxf(emerge_time, 0.001), 0.0, 1.0)
			mesh_root.position.y = -emerge_depth * left * left
			if _timer <= 0.0:
				dirt.emitting = false
				state = State.CHASE

	_update_anim()
	move_and_slide()


## The wind-up, made visible.
##
## The state machine has always had a telegraph, but it lived entirely in the
## animation: if he was not already watching that particular zombie he had no
## way of knowing one was about to swing. The wash brightens as the strike
## approaches, so the tell carries its own TIMING rather than just announcing
## itself, and it is hazard red because that is the one colour in this game
## that means you are about to be hurt.
func _update_tell() -> void:
	if _dying:
		return
	match state:
		State.WINDUP:
			var charged: float = 1.0 - clampf(_timer / maxf(windup_time, 0.001),
				0.0, 1.0)
			_wash(Palette.HAZARD, lerpf(0.10, tell_strength, charged))
		State.STRIKE:
			_wash(Palette.HAZARD, tell_strength)
		_:
			_wash(Palette.HAZARD, 0.0)


func planar_distance_to_player() -> float:
	if _player == null:
		return INF
	var a := global_position
	var b := _player.global_position
	a.y = 0.0
	b.y = 0.0
	return a.distance_to(b)


func _hold() -> void:
	velocity.x = 0.0
	velocity.z = 0.0


func _chase(delta: float) -> void:
	_calm = maxf(0.0, _calm - delta)
	# Also leaves him be once he is down: piling on a beaten six-year-old is mean.
	if _player == null or _calm > 0.0 or GameState.respawning:
		_hold()
		return

	if planar_distance_to_player() <= attack_range:
		state = State.WINDUP
		_timer = windup_time
		_hold()
		windup_started.emit()
		return

	_repath -= delta
	if _repath <= 0.0:
		_repath = repath_interval
		agent.target_position = _player.global_position

	if agent.is_navigation_finished():
		_hold()
		return

	# NOTE: the agent's path_desired_distance MUST stay above the height the
	# baked navmesh floats above the floor, which is 0.5 here. The agent decides
	# a waypoint is reached by 3D distance, so with both at 0.5 that distance
	# can never close and it sits on the spot forever. On the old single-box
	# floor the path was two points long and the final one used
	# target_desired_distance, so nothing ever hit it; the moment the floor
	# became several pieces and paths grew intermediate waypoints, zombies
	# began freezing mid-chase.
	var next := agent.get_next_path_position()
	var dir := next - global_position
	dir.y = 0.0
	if dir.length_squared() <= 0.001:
		_hold()
		return

	dir = dir.normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
		# These Mixamo models face +Z, measured from the skeleton rather than
		# assumed, so aligning that forward with d is atan2(d.x, d.z).
	mesh_root.rotation.y = lerp_angle(
		mesh_root.rotation.y, atan2(dir.x, dir.z), turn_speed * delta)


func _enter_strike() -> void:
	state = State.STRIKE
	_timer = strike_time
	if planar_distance_to_player() <= strike_reach:
		GameState.take_damage(damage, global_position)
		struck.emit()


## The attack animation IS the telegraph now.
##
## This replaces a placeholder that squashed the capsule's scale during the
## wind-up. That was only ever a stand-in for a readable pose, and the timing it
## was standing in for is preserved: the clip is time-scaled to the commit
## cycle, so the tell still completes as the strike lands.
func _update_anim() -> void:
	animator.update(Vector2(velocity.x, velocity.z).length(), is_on_floor(),
		velocity.y, state in [State.WINDUP, State.STRIKE, State.RECOVER],
		-1.0, _dying)


## A coloured wash over every mesh of the model, 0 to 1. Uses material_overlay
## so the model's own materials are untouched and nothing needs unwinding.
func _wash(tint: Color, amount: float) -> void:
	if _meshes.is_empty():
		return
	if amount <= 0.001:
		for m in _meshes:
			m.material_overlay = null
		return
	_flash_mat.albedo_color = Color(tint.r, tint.g, tint.b, amount)
	for m in _meshes:
		m.material_overlay = _flash_mat


## Called by the player's AttackArea. `from` is where the blow came from, used
## to decide which way to send it; omitted, it reels away from the player.
func bonk(from := Vector3.INF) -> void:
	if _dying:
		return
	_dying = true
	_hit_timer = hit_reaction_time
	mesh_root.position.y = 0.0
	dirt.emitting = false
	# Out of the enemy layer at once, so a reeling zombie can be neither hit
	# again nor land the strike it was winding up.
	set_collision_layer_value(3, false)

	var source := from
	if not source.is_finite():
		source = _player.global_position if _player != null else global_position
	var away := global_position - source
	away.y = 0.0
	if away.length_squared() < 0.0001:
		away = global_basis.z		   # struck dead centre, shove it along its facing
	away = away.normalized()
	velocity = Vector3(away.x * knockback_speed, knockback_lift,
		away.z * knockback_speed)

	await get_tree().create_timer(hit_reaction_time).timeout
	if not is_instance_valid(self):
		return
	_wash(Color.WHITE, 0.0)
	mesh_root.hide()
	poof.emitting = true
	await get_tree().create_timer(poof.lifetime + 0.1).timeout
	if is_instance_valid(self):
		queue_free()
