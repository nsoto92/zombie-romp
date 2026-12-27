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

## Radial deadzone. A var rather than a const so it can be tuned at runtime
## against a real stick; 0.2 is a guess until measured on hardware.
var deadzone: float = 0.2

var device: int = -1

var move: Vector2 = Vector2.ZERO
var camera: Vector2 = Vector2.ZERO
var jump_just_pressed: bool = false
var jump_held: bool = false
var attack_just_pressed: bool = false
var recenter_just_pressed: bool = false

var _jump_prev: bool = false
var _attack_prev: bool = false
var _recenter_prev: bool = false


func _init(p_device: int = -1) -> void:
	device = p_device


## Call once per physics frame before reading any field.
func poll() -> void:
	if device < 0:
		move = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back", deadzone)
		camera = Input.get_vector(&"camera_left", &"camera_right", &"camera_up", &"camera_down", deadzone)
		_update_buttons(
			Input.is_action_pressed(&"jump"),
			Input.is_action_pressed(&"attack"),
			Input.is_action_pressed(&"camera_recenter"))
	else:
		move = _apply_deadzone(raw_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y))
		camera = _apply_deadzone(raw_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y))
		_update_buttons(
			Input.is_joy_button_pressed(device, JOY_BUTTON_A),
			Input.is_joy_button_pressed(device, JOY_BUTTON_X),
			Input.is_joy_button_pressed(device, JOY_BUTTON_LEFT_SHOULDER))


## Hands off the controls, for when the game has taken over for a moment.
## Buttons are left marked as held, so one still down when control comes back
## does not fire an action he pressed before it was taken.
func release() -> void:
	move = Vector2.ZERO
	camera = Vector2.ZERO
	_update_buttons(false, false, false)
	_jump_prev = true
	_attack_prev = true
	_recenter_prev = true


## Stick position with NO deadzone applied, straight from the driver.
## This is what the tuning overlay reports: it is the only way to see real
## resting drift, axis mapping and whether the full analog range arrives.
func raw_stick(ax: JoyAxis, ay: JoyAxis) -> Vector2:
	var dev := device
	if dev < 0:
		var pads := Input.get_connected_joypads()
		if pads.is_empty():
			return Vector2.ZERO
		dev = pads[0]
	return Vector2(Input.get_joy_axis(dev, ax), Input.get_joy_axis(dev, ay))


func _apply_deadzone(v: Vector2) -> Vector2:
	return Vector2.ZERO if v.length() < deadzone else v


## Human-readable description of what is driving this player, for the overlay.
func device_name() -> String:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return "keyboard (no gamepad connected)"
	var dev := device if device >= 0 else pads[0]
	return "%s (device %d)" % [Input.get_joy_name(dev), dev]


func has_gamepad() -> bool:
	return not Input.get_connected_joypads().is_empty()


func _update_buttons(jump: bool, attack: bool, recenter: bool) -> void:
	jump_just_pressed = jump and not _jump_prev
	jump_held = jump
	attack_just_pressed = attack and not _attack_prev
	recenter_just_pressed = recenter and not _recenter_prev
	_jump_prev = jump
	_attack_prev = attack
	_recenter_prev = recenter
