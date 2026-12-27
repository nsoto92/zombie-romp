class_name CharacterAnimator
extends RefCounted

## Drives an AnimationTree from movement state, with the legs running at the
## speed the character is actually travelling.
##
## The tree is built in CODE, not authored in the .tscn. A hand-written
## AnimationNodeBlendTree is a large block of opaque sub-resources and node
## wiring that cannot be reviewed or tested; built here it is ordinary logic
## with ordinary coverage.
##
## Ground locomotion is a BlendSpace1D whose points sit at each clip's OWN
## natural ground speed, taken from the .stride.json the converter measures
## while stripping root motion. Driving that blend with real speed in m/s means
## the feet match the ground by construction: at walk's 1.30 m/s the walk clip
## plays at 1.0, at run's 4.62 m/s the run clip plays at 1.0, and in between the
## two are crossfaded rather than one being stretched.
##
## This is why a single clip plus a playback multiplier was rejected. The walk
## band runs from 0.15 to 0.75 of max_speed, which is 1.05 to 5.25 m/s against a
## clip authored at 1.30, so the top of the band would need 4x playback and the
## feet would skate badly.

const GROUND := "ground"
const AIR := "air"
const ATTACK := "attack"
const HIT := "hit"

var tree: AnimationTree
## Which branch was last requested. Read by tests and the tuning overlay.
var current := GROUND
var _has_attack := false
var _has_air := false
var _attack_scale := 1.0
var _has_hit := false
var _hit_scale := 1.0

## Playback rate of the locomotion clips. Leave at 1.0 for anything whose clips
## cover its real speed; raise it for a character that moves much faster than
## its fastest clip was authored for, whose feet would otherwise skate.
## Set before build().
var ground_rate := 1.0

## stride maps clip name to the natural ground speed the clip was authored at.
## Clips absent from it, or standing still, sit at 0.
static func read_stride(path: String) -> Dictionary:
	var out: Dictionary = {}
	if not FileAccess.file_exists(path):
		return out
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return out
	for clip: String in (parsed as Dictionary):
		var entry: Variant = (parsed as Dictionary)[clip]
		if typeof(entry) == TYPE_DICTIONARY and entry.has("speed_mps"):
			out[clip] = float(entry["speed_mps"])
	return out


## Looping clips must be marked before they are referenced, since glTF carries
## no loop flag and Godot imports everything as one-shot.
static func apply_loops(anim_player: AnimationPlayer, looping: PackedStringArray) -> void:
	for clip in looping:
		if anim_player.has_animation(clip):
			anim_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR


func _anim(clip: String) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip
	return node


## ground_clips are ordered slowest to fastest; stride gives each its position
## on the speed axis.
## attack_seconds, when above zero, time-scales the attack clip to fit exactly
## that long. The zombie's clip runs 2.67s against a 1.55s commit cycle, so
## unscaled it would still be winding up when the strike already landed, which
## breaks the one thing the telegraph exists to do.
func build(anim_player: AnimationPlayer, ground_clips: PackedStringArray,
		stride: Dictionary, attack_clip: String, air_clips: Dictionary,
		attack_seconds := 0.0, hit_clip := "",
		hit_seconds := 0.0) -> AnimationTree:
	var blend := AnimationNodeBlendSpace1D.new()
	blend.min_space = 0.0
	var top := 0.0
	for clip in ground_clips:
		if not anim_player.has_animation(clip):
			continue
		var at: float = float(stride.get(clip, 0.0))
		blend.add_blend_point(_anim(clip), at, -1, clip)
		top = maxf(top, at)
	blend.max_space = maxf(top, 0.001)

	var root := AnimationNodeBlendTree.new()
	if ground_rate != 1.0:
		root.add_node("ground_rate", AnimationNodeTimeScale.new())
	root.add_node(GROUND, blend)

	var inputs: PackedStringArray = [GROUND]

	_has_air = air_clips.has("up") and air_clips.has("down") \
		and anim_player.has_animation(air_clips["up"]) \
		and anim_player.has_animation(air_clips["down"])
	if _has_air:
		# Two states, so a plain 0/1 blend keeps the rise and the fall distinct
		# without another state machine.
		var air := AnimationNodeBlendSpace1D.new()
		air.min_space = 0.0
		air.max_space = 1.0
		air.add_blend_point(_anim(air_clips["up"]), 0.0, -1, &"up")
		air.add_blend_point(_anim(air_clips["down"]), 1.0, -1, &"down")
		root.add_node(AIR, air)
		inputs.append(AIR)

	_has_attack = attack_clip != "" and anim_player.has_animation(attack_clip)
	if _has_attack:
		var length := anim_player.get_animation(attack_clip).length
		if attack_seconds > 0.0 and length > 0.0:
			root.add_node("attack_clip", _anim(attack_clip))
			var scaler := AnimationNodeTimeScale.new()
			root.add_node(ATTACK, scaler)
			root.connect_node(ATTACK, 0, "attack_clip")
			_attack_scale = length / attack_seconds
		else:
			root.add_node(ATTACK, _anim(attack_clip))
		inputs.append(ATTACK)

	_has_hit = hit_clip != "" and anim_player.has_animation(hit_clip)
	if _has_hit:
		var hit_len := anim_player.get_animation(hit_clip).length
		if hit_seconds > 0.0 and hit_len > 0.0:
			root.add_node("hit_clip", _anim(hit_clip))
			var hit_scaler := AnimationNodeTimeScale.new()
			root.add_node(HIT, hit_scaler)
			root.connect_node(HIT, 0, "hit_clip")
			_hit_scale = hit_len / hit_seconds
		else:
			root.add_node(HIT, _anim(hit_clip))
		inputs.append(HIT)

	var select := AnimationNodeTransition.new()
	select.input_count = inputs.size()
	select.xfade_time = 0.12
	for i in range(inputs.size()):
		select.set_input_name(i, inputs[i])
	root.add_node("select", select)
	for i in range(inputs.size()):
		root.connect_node("select", i, inputs[i])
	if ground_rate != 1.0:
		root.disconnect_node("select", 0)
		root.connect_node("ground_rate", 0, GROUND)
		root.connect_node("select", 0, "ground_rate")
	root.connect_node("output", 0, "select")

	tree = AnimationTree.new()
	tree.tree_root = root
	tree.anim_player = anim_player.get_path()
	tree.active = true
	if ground_rate != 1.0:
		tree.set("parameters/ground_rate/scale", ground_rate)
	if _attack_scale != 1.0:
		tree.set("parameters/%s/scale" % ATTACK, _attack_scale)
	if _hit_scale != 1.0:
		tree.set("parameters/%s/scale" % HIT, _hit_scale)
	return tree


## Called every physics frame with the character's real movement.
func update(speed: float, on_floor: bool, vertical: float, attacking: bool,
		air_blend := -1.0, hit := false) -> void:
	if tree == null:
		return
	var want := GROUND
	# Being hit reads over everything, including a swing already in progress.
	# Nothing else the character is doing matters once it has been clobbered.
	if hit and _has_hit:
		want = HIT
	elif attacking and _has_attack:
		want = ATTACK
	elif not on_floor and _has_air:
		want = AIR
		# A caller that tracks how long it has been falling passes the blend
		# directly, so the rise can be held past the apex and crossfaded rather
		# than snapped. Without one, fall back to the hard flip at velocity.y 0.
		var mix: float = air_blend if air_blend >= 0.0 else (0.0 if vertical > 0.0 else 1.0)
		tree.set("parameters/%s/blend_position" % AIR, clampf(mix, 0.0, 1.0))
	if want == GROUND:
		tree.set("parameters/%s/blend_position" % GROUND, speed)
	if want != current:
		tree.set("parameters/select/transition_request", want)
		current = want


## Which clip the blend space is currently favouring. For tests and the overlay.
func ground_blend() -> float:
	if tree == null:
		return 0.0
	return float(tree.get("parameters/%s/blend_position" % GROUND))
