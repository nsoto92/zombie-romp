extends Node

## Reports what Godot can see of any attached controller.
##	 godot --path . res://tests/PadProbe.tscn
##
## Run this FIRST whenever a controller is plugged in. A controller can be
## powered, enumerated on USB and completely invisible to Godot: macOS only
## surfaces devices that expose a HID interface, and wired Xbox controllers
## using the proprietary XInput protocol (USB class 255 / subclass 71 /
## protocol 208) expose none. There is no native macOS driver for those.
##
## Must be run WINDOWED, not headless. Cross-check the OS view with:
##	 ioreg -rc IOHIDDevice | grep '"Product"'
## If the pad is absent there, Godot will never see it either.

var _frames := 0


func _ready() -> void:
	Input.joy_connection_changed.connect(
		func(d: int, c: bool) -> void: print("hotplug: device %d connected=%s" % [d, c]))


func _process(_delta: float) -> void:
	_frames += 1
	if _frames == 1 or _frames == 180:
		_report()
	if _frames >= 180:
		get_tree().quit(0)


func _report() -> void:
	var pads := Input.get_connected_joypads()
	print("--- frame %d ---" % _frames)
	if pads.is_empty():
		print("NO CONTROLLER VISIBLE TO GODOT")
		print("	 If one is plugged in, macOS is not exposing it as a HID device.")
		print("	 Wired third-party Xbox pads commonly do this. A genuine Xbox")
		print("	 Wireless Controller paired over Bluetooth works natively instead.")
		return
	for p in pads:
		print("device %d: %s" % [p, Input.get_joy_name(p)])
		print("	 guid		   %s" % Input.get_joy_guid(p))
		print("	 known mapping %s" % Input.is_joy_known(p))
		print("	 left  stick   %+.3f %+.3f" % [
			Input.get_joy_axis(p, JOY_AXIS_LEFT_X), Input.get_joy_axis(p, JOY_AXIS_LEFT_Y)])
		print("	 right stick   %+.3f %+.3f" % [
			Input.get_joy_axis(p, JOY_AXIS_RIGHT_X), Input.get_joy_axis(p, JOY_AXIS_RIGHT_Y)])
		print("	 triggers	   L %+.3f	R %+.3f" % [
			Input.get_joy_axis(p, JOY_AXIS_TRIGGER_LEFT),
			Input.get_joy_axis(p, JOY_AXIS_TRIGGER_RIGHT)])
		print("	 resting drift %.4f	 (nonzero at rest means the deadzone must cover it)" % Vector2(
			Input.get_joy_axis(p, JOY_AXIS_LEFT_X),
			Input.get_joy_axis(p, JOY_AXIS_LEFT_Y)).length())
