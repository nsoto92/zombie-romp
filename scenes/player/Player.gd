extends CharacterBody3D

## Third-person character controller, tuned to be forgiving.
##
## The forgiveness knobs (coyote time, jump buffer, air control, a faster
## fall than rise) exist because the player is six years old. They are
## deliberately generous. Retune them with a thumbstick in hand, never with
## a keyboard - a keyboard cannot produce partial stick deflection, so
## acceleration and run thresholds cannot be judged from it.

@export_group("Movement")
@export var max_speed := 7.0
@export var acceleration := 45.0
@export var friction := 55.0
@export var air_acceleration := 22.0
@export var turn_speed := 12.0

@export_group("Jump")
@export var jump_velocity := 9.0
@export var gravity_rise := 22.0
@export var gravity_fall := 32.0
@export var jump_cut := 0.45
@export var coyote_time := 0.15
@export var jump_buffer := 0.18

@export_group("Camera")
@export var camera_speed := 2.5
@export var pitch_min := -0.55
@export var pitch_max := 0.50

@export_group("Combat")
@export var attack_cooldown := 0.4

@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var mesh_root: Node3D = $MeshRoot
@onready var attack_area: Area3D = $MeshRoot/AttackArea

var input := PlayerInput.new(-1)

var _coyote := 0.0
var _buffer := 0.0
var _cooldown_timer := 0.0


func _ready() -> void:
	add_to_group(&"player")
	GameState.set_checkpoint(global_transform)
	GameState.player_died.connect(_on_died)
	GameState.player_respawned.connect(_on_respawned)


func _physics_process(delta: float) -> void:
	input.poll()
	_update_camera(delta)
	_update_timers(delta)
	_update_attack(delta)
	_update_movement(delta)
	move_and_slide()


func _update_camera(delta: float) -> void:
	camera_pivot.rotate_y(-input.camera.x * camera_speed * delta)
	spring_arm.rotation.x = clampf(
		spring_arm.rotation.x - input.camera.y * camera_speed * delta,
		pitch_min, pitch_max)


func _update_timers(delta: float) -> void:
	if is_on_floor():
		_coyote = coyote_time
	else:
		_coyote = maxf(0.0, _coyote - delta)

	if input.jump_just_pressed:
		_buffer = jump_buffer
	else:
		_buffer = maxf(0.0, _buffer - delta)


func _update_attack(delta: float) -> void:
	_cooldown_timer = maxf(0.0, _cooldown_timer - delta)
	if input.attack_just_pressed and _cooldown_timer <= 0.0:
		_cooldown_timer = attack_cooldown
		_swing()


## Sweep whatever is already inside the hitbox. Toggling Area3D.monitoring on
## at the moment of the swing would miss bodies that are standing in it,
## because overlaps are only refreshed on the next physics frame.
func _swing() -> void:
	for body in attack_area.get_overlapping_bodies():
		if body.has_method(&"bonk"):
			body.bonk()


func _update_movement(delta: float) -> void:
	# Movement is relative to where the camera is looking, not where the
	# character is facing. This is what makes a twin-stick 3D game readable.
	var basis_yaw := camera_pivot.global_basis
	var forward := -basis_yaw.z
	var right := basis_yaw.x
	forward.y = 0.0
	right.y = 0.0
	var direction := (right * input.move.x + forward * input.move.y * -1.0)
	if direction.length_squared() > 0.001:
		direction = direction.normalized()

	var wish := direction * max_speed * minf(input.move.length(), 1.0)
	var accel := acceleration if is_on_floor() else air_acceleration
	var planar := Vector3(velocity.x, 0.0, velocity.z)

	if wish.length_squared() > 0.001:
		planar = planar.move_toward(wish, accel * delta)
		var target_yaw := atan2(direction.x, direction.z)
		mesh_root.rotation.y = lerp_angle(mesh_root.rotation.y, target_yaw, turn_speed * delta)
	elif is_on_floor():
		planar = planar.move_toward(Vector3.ZERO, friction * delta)

	velocity.x = planar.x
	velocity.z = planar.z

	if _buffer > 0.0 and _coyote > 0.0:
		velocity.y = jump_velocity
		_buffer = 0.0
		_coyote = 0.0
	elif velocity.y > 0.0 and not input.jump_held:
		# Releasing the button early shortens the hop.
		velocity.y *= jump_cut

	var g := gravity_rise if velocity.y > 0.0 else gravity_fall
	velocity.y -= g * delta


func _on_died() -> void:
	GameState.respawn()


func _on_respawned() -> void:
	velocity = Vector3.ZERO
	global_transform = GameState.checkpoint
