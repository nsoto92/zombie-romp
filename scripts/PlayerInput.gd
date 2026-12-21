class_name PlayerInput
extends RefCounted

## All input for ONE player, read through a single object.
##
## Why this exists: nothing in Player.gd should touch the Input singleton
## directly. Each player owns a PlayerInput bound to a device, so adding
## local co-op later means instancing a second one with a real device id
## from Input.get_connected_joypads() - not rewriting the controller.
##
## device = -1 means "keyboard plus any gamepad", the single-player default.

const DEADZONE := 0.2

var device: int = -1

var move: Vector2 = Vector2.ZERO
var camera: Vector2 = Vector2.ZERO
var jump_just_pressed: bool = false
var jump_held: bool = false
var attack_just_pressed: bool = false

var _jump_prev: bool = false
var _attack_prev: bool = false


func _init(p_device: int = -1) -> void:
	device = p_device


## Call once per physics frame before reading any field.
func poll() -> void:
	if device < 0:
		move = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back", DEADZONE)
		camera = Input.get_vector(&"camera_left", &"camera_right", &"camera_up", &"camera_down", DEADZONE)
		_update_buttons(Input.is_action_pressed(&"jump"), Input.is_action_pressed(&"attack"))
	else:
		move = _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
		camera = _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
		_update_buttons(
			Input.is_joy_button_pressed(device, JOY_BUTTON_A),
			Input.is_joy_button_pressed(device, JOY_BUTTON_X))


func _stick(ax: JoyAxis, ay: JoyAxis) -> Vector2:
	var v := Vector2(Input.get_joy_axis(device, ax), Input.get_joy_axis(device, ay))
	return Vector2.ZERO if v.length() < DEADZONE else v


func _update_buttons(jump: bool, attack: bool) -> void:
	jump_just_pressed = jump and not _jump_prev
	jump_held = jump
	attack_just_pressed = attack and not _attack_prev
	_jump_prev = jump
	_attack_prev = attack
