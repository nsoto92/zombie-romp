extends CharacterBody3D

## Chases the player along the baked navigation mesh and poofs when bonked.
##
## There is no zombie death animation or gore on purpose: the enemy bursts
## into particles and is gone. Readable for a six-year-old, and cheap.

@export var speed := 2.6
@export var gravity := 28.0
@export var turn_speed := 8.0
@export var contact_damage := 1
@export var repath_interval := 0.25

@onready var agent: NavigationAgent3D = $NavigationAgent3D
@onready var mesh_root: Node3D = $MeshRoot
@onready var hurt_area: Area3D = $HurtArea
@onready var poof: GPUParticles3D = $Poof

var _player: Node3D
var _repath := 0.0
var _dying := false


func _ready() -> void:
	add_to_group(&"zombies")
	hurt_area.body_entered.connect(_on_touched_player)
	_player = get_tree().get_first_node_in_group(&"player")


func _physics_process(delta: float) -> void:
	if _dying:
		return

	velocity.y -= gravity * delta

	if _player == null:
		_player = get_tree().get_first_node_in_group(&"player")

	if _player != null:
		_repath -= delta
		if _repath <= 0.0:
			_repath = repath_interval
			agent.target_position = _player.global_position

		if not agent.is_navigation_finished():
			var next := agent.get_next_path_position()
			var dir := (next - global_position)
			dir.y = 0.0
			if dir.length_squared() > 0.001:
				dir = dir.normalized()
				velocity.x = dir.x * speed
				velocity.z = dir.z * speed
				var target_yaw := atan2(dir.x, dir.z)
				mesh_root.rotation.y = lerp_angle(mesh_root.rotation.y, target_yaw, turn_speed * delta)
		else:
			velocity.x = 0.0
			velocity.z = 0.0

	move_and_slide()


func _on_touched_player(body: Node3D) -> void:
	if _dying or not body.is_in_group(&"player"):
		return
	GameState.take_damage(contact_damage)


## Called by the player's AttackArea.
func bonk() -> void:
	if _dying:
		return
	_dying = true
	velocity = Vector3.ZERO
	mesh_root.hide()
	hurt_area.monitoring = false
	set_collision_layer_value(3, false)
	poof.emitting = true
	await get_tree().create_timer(poof.lifetime + 0.1).timeout
	queue_free()
