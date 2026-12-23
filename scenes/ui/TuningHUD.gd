extends CanvasLayer

## Developer overlay for tuning movement against a real controller.
## Toggle with F3, or Back/Select on a gamepad. Hidden by default.
##
## This exists because movement values cannot be judged from a keyboard.
## A keyboard sends only 0 or 1, so acceleration curves, run thresholds and
## deadzones are unmeasurable from it. The readout below reports what the
## stick is ACTUALLY sending - resting drift, axis mapping, whether the full
## analog range arrives - so tuning is driven by data instead of guesswork.
##
## Release builds never show this: _ready() frees it outside a debug build.

@onready var label: Label = $Panel/Label

var _player: CharacterBody3D


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return
	visible = false
	_player = get_tree().get_first_node_in_group(&"player")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_debug"):
		visible = not visible
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not visible:
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group(&"player")
		if _player == null:
			label.text = "no player in scene"
			return
	label.text = _report()


func _report() -> String:
	var inp: PlayerInput = _player.input
	var raw_l := inp.raw_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
	var raw_r := inp.raw_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
	var speed: float = _player.planar_speed()
	var max_speed: float = _player.max_speed

	var lines: PackedStringArray = []
	lines.append("INPUT	 %s" % inp.device_name())
	if not inp.has_gamepad():
		lines.append("		 NO STICK: movement values cannot be judged here")
	lines.append("deadzone		%.2f" % inp.deadzone)
	lines.append("")
	lines.append("left	raw		%+.3f %+.3f	  len %.3f" % [raw_l.x, raw_l.y, raw_l.length()])
	lines.append("left	used	%+.3f %+.3f	  len %.3f" % [inp.move.x, inp.move.y, inp.move.length()])
	lines.append("right raw		%+.3f %+.3f	  len %.3f" % [raw_r.x, raw_r.y, raw_r.length()])
	lines.append("right used	%+.3f %+.3f" % [inp.camera.x, inp.camera.y])
	lines.append("")
	lines.append("speed			%.2f / %.2f	 (%d%%)" % [speed, max_speed, roundi(speed / max_speed * 100.0)])
	lines.append("vertical		%+.2f" % _player.velocity.y)
	lines.append("on floor		%s" % ("yes" if _player.is_on_floor() else "no"))
	lines.append("long jump		%s	(needs %d%% speed)" % [
		"YES" if _player.did_long_jump else "no",
		roundi(_player.long_jump_speed_fraction * 100.0)])
	lines.append("cam recenter  %s" % ("RUNNING" if _player.camera_recentering else "idle"))
	lines.append("cam yaw       %+.1f deg" % rad_to_deg(_player.camera_pivot.rotation.y))
	lines.append("anim          %s" % CharacterAnim.state_name(_player.anim_state))
	lines.append("fall blend    %.2f  (delay %.2fs, blend %.2fs, falling %.2fs)" % [_player.fall_blend, _player.fall_anim_delay, _player.fall_anim_blend, _player._falling_for])
	lines.append("")
	lines.append("hearts		%d / %d" % [GameState.hearts, GameState.MAX_HEARTS])
	lines.append("fps			%d" % Engine.get_frames_per_second())
	return "\n".join(lines)
