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

enum State { CHASE, WINDUP, STRIKE, RECOVER }

signal struck
signal windup_started

@export var speed := 2.6
@export var gravity := 28.0
@export var turn_speed := 8.0
@export var repath_interval := 0.25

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

@onready var agent: NavigationAgent3D = $NavigationAgent3D
@onready var mesh_root: Node3D = $MeshRoot
@onready var poof: GPUParticles3D = $Poof

## Read by tests and by the tuning overlay. Not for gameplay branching.
var state: State = State.CHASE
var animator := CharacterAnimator.new()

## glTF carries no loop flag, so Godot imports every clip as one-shot.
const _LOOPING: PackedStringArray = ["idle", "walk"]

var _player: Node3D
var _repath := 0.0
var _timer := 0.0
var _dying := false


func _ready() -> void:
	add_to_group(&"zombies")
	_player = get_tree().get_first_node_in_group(&"player")
	_setup_animation()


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
	# The attack clip is time-scaled to the whole commit cycle, so the
	# visible wind-up finishes exactly as the strike lands.
	add_child(animator.build(ap, ["idle", "walk"], stride, "attack", {},
		windup_time + strike_time + recover_time))


func _physics_process(delta: float) -> void:
	if _dying:
		return

	velocity.y -= gravity * delta

	if _player == null:
		_player = get_tree().get_first_node_in_group(&"player")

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

	_update_anim()
	move_and_slide()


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
	if _player == null:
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
		GameState.take_damage(damage)
		struck.emit()


## The attack animation IS the telegraph now.
##
## This replaces a placeholder that squashed the capsule's scale during the
## wind-up. That was only ever a stand-in for a readable pose, and the timing it
## was standing in for is preserved: the clip is time-scaled to the commit
## cycle, so the tell still completes as the strike lands.
func _update_anim() -> void:
	animator.update(Vector2(velocity.x, velocity.z).length(), is_on_floor(),
		velocity.y, state != State.CHASE)


## Called by the player's AttackArea.
func bonk() -> void:
	if _dying:
		return
	_dying = true
	velocity = Vector3.ZERO
	mesh_root.hide()
	set_collision_layer_value(3, false)
	poof.emitting = true
	await get_tree().create_timer(poof.lifetime + 0.1).timeout
	queue_free()
