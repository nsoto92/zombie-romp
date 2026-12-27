extends CharacterBody3D

## Third-person character controller, tuned to be forgiving.
##
## The forgiveness knobs (coyote time, jump buffer, air control, a faster
## fall than rise) exist because the player is six years old. They are
## deliberately generous. Retune them with a thumbstick in hand, never with
## a keyboard - a keyboard cannot produce partial stick deflection, so
## acceleration and run thresholds cannot be judged from it.
##
## EVERY NUMBER BELOW IS AN UNTESTED GUESS until it has been checked against
## a real controller. Use the tuning overlay (F3, or Back on a gamepad) to
## watch what the stick actually sends while adjusting them.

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

## Seconds of hang before the fall pose starts, then how long it takes to
## blend fully into it. Flipping at velocity.y 0 snaps to the fall pose
## exactly at the apex, which reads as giving up mid-jump rather than
## cresting. Both are in seconds, so they can be dialled against what the
## jump actually looks like.
@export var fall_anim_delay := 0.12
@export var fall_anim_blend := 0.18
@export var coyote_time := 0.15
@export var jump_buffer := 0.18

@export_group("Long jump")
## Jumping while already running gives a longer, flatter arc. No extra button:
## a six-year-old will discover this by running and jumping, which is exactly
## the habit worth rewarding.
@export var long_jump_enabled := true
## Fraction of max_speed that counts as "running".
@export var long_jump_speed_fraction := 0.75
@export var long_jump_boost := 1.6
## Multiplier on jump height, below 1 so the arc flattens instead of climbing.
@export var long_jump_height := 0.85

@export_group("Camera")
@export var camera_speed := 2.5
@export var pitch_min := -0.55
@export var pitch_max := 0.50

@export_group("Camera recenter")
## Manual camera control is harder for a young player than movement is, so one
## button swings the view back behind the character.
##
## This replaced an automatic assist that followed the direction of travel.
## That could not work: movement is camera-relative, so rotating the camera
## toward the travel heading rotates the heading too, and the camera chases it
## forever. Holding a strafe spun the view at about 144 degrees per second
## without ever converging. Only a fixed target is safe here.
@export var camera_recenter_speed := 7.0
## Radians from the target at which recentering snaps shut and stops.
@export var camera_recenter_epsilon := 0.02

@export_group("Combat")
## Also the length of the swing, which is time-scaled to fit it exactly.
## The clip runs 1.33s, so this is about 2x compression. Raised from the
## original 0.4, where the same clip would have been crushed to 3.3x and
## read as a twitch rather than a swing.
##
## This is the knob to turn if the swing looks too fast or too sluggish:
## the animation follows it automatically, no re-export needed.
@export var attack_cooldown := 0.65

## How far into the swing the hit lands, as a fraction of it.
##
## It used to land on the button press, at frame 0, so the zombie burst
## before the arm had begun to move and nothing connected the two. The hit
## now waits for the arm to come through.
@export_range(0.0, 1.0) var attack_contact := 0.45

@export_group("Getting hit")
## Shoved away from whatever hit him. He should not merely lose a number; the
## blow should move him, so the cause is obvious and spatial.
@export var damage_knockback := 6.5
@export var damage_lift := 3.2
## Camera trauma, 0 to 1. Taking a hit is the most violent thing in the game.
@export var damage_trauma := 0.8
## Trauma from landing a hit, which should feel good but not alarming.
@export var swing_trauma := 0.22
## Blinks this many times a second while invulnerable, so the window when he
## cannot be hurt is visible rather than merely true.
@export var blink_rate := 9.0

@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var mesh_root: Node3D = $MeshRoot
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var attack_area: Area3D = $MeshRoot/AttackArea

var input := PlayerInput.new(-1)

## Read by the tuning overlay and the tests. Not for gameplay logic.
var did_long_jump := false
var camera_recentering := false
var anim_state: CharacterAnim.State = CharacterAnim.State.IDLE
## 0 while rising or held at the crest, 1 once fully falling. Read by the
## overlay and the tests.
var fall_blend := 0.0
var _falling_for := 0.0
var animator := CharacterAnimator.new()
var landing := LandingShadow.new()
var impact := Impact.new()
var arc := SwingArc.new()
var sfx := Sfx.new()

## Metres between the character's feet and the ground below, -1.0 over a drop
## with no floor in range. Public so the overlay can show it.
var height_above_ground := 0.0

## glTF carries no loop flag, so Godot imports every clip as one-shot and these
## have to be marked by hand or the character freezes at the end of a step.
const _LOOPING: PackedStringArray = ["idle", "walk", "run", "fall"]

var _coyote := 0.0
var _buffer := 0.0
var _cooldown_timer := 0.0
var _swing_pending := false
var _whoosh_pending := false
## In the air on a long jump, whose speed is above max_speed.
var _leaping := false
var _recenter_target := 0.0


func _ready() -> void:
	add_to_group(&"player")
	GameState.set_checkpoint(global_transform)
	GameState.took_damage.connect(_on_took_damage)
	GameState.player_respawned.connect(_on_respawned)
	GameState.star_found.connect(_on_star_found)
	_setup_animation()
	add_child(landing.build())
	mesh_root.add_child(arc.build())
	add_child(sfx.build())


func _physics_process(delta: float) -> void:
	if GameState.respawning:
		input.release()
	else:
		input.poll()
	_update_camera(delta)
	_update_timers(delta)
	_update_attack(delta)
	_update_movement(delta)
	move_and_slide()
	_update_anim_state()
	impact.update(delta, camera)
	_update_blink()
	# After the move, so the marker is never a frame behind the character.
	height_above_ground = landing.follow(
		get_world_3d(), global_position, get_rid())


func planar_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## Resolved after move_and_slide(), so is_on_floor() reflects this frame.
## Builds the animation graph from the imported model. Silent if the model is
## absent so the scene still runs with no art, which is what the headless
## movement tests rely on.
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
		"res://assets/models/player/player.stride.json")
	# The attack clip is time-scaled to the cooldown so a swing always reads as
	# a whole swing. Left unscaled it ran its full length against a window that
	# only held the state for 0.22s, so the animation cut back to running partway
	# the wind-up and the hit was never visible. The zombie looked right only
	# because its clip was scaled this way from the start.
	add_child(animator.build(ap, ["idle", "walk", "run"], stride, "attack",
		{"up": "jump", "down": "fall"}, attack_cooldown))


func _update_anim_state() -> void:
	# Delta is taken from the engine rather than passed in, so the headless
	# tests can call this with no arguments exactly as the game does.
	var delta := get_physics_process_delta_time()
	if is_on_floor() or velocity.y > 0.0:
		_falling_for = 0.0
	else:
		_falling_for += delta
	fall_blend = clampf(
		(_falling_for - fall_anim_delay) / maxf(fall_anim_blend, 0.001), 0.0, 1.0)
	anim_state = CharacterAnim.select(
		planar_speed() / maxf(max_speed, 0.001),
		is_on_floor(),
		velocity.y,
		_cooldown_timer > 0.0,
		_falling_for <= fall_anim_delay)
	# Real metres per second, which is what the blend space is calibrated in.
	animator.update(planar_speed(), is_on_floor(), velocity.y,
		anim_state == CharacterAnim.State.ATTACK, fall_blend)




func _update_camera(delta: float) -> void:
	# Manual control always wins and cancels any recenter in progress.
	if input.camera.length() > 0.01:
		camera_recentering = false
		camera_pivot.rotate_y(-input.camera.x * camera_speed * delta)
		spring_arm.rotation.x = clampf(
			spring_arm.rotation.x - input.camera.y * camera_speed * delta,
			pitch_min, pitch_max)
		return

	if input.recenter_just_pressed:
		_begin_recenter()

	if camera_recentering:
		_advance_recenter(delta)


## Captures a FIXED target yaw: where the camera must end up to sit behind the
## character as it faces right now.
##
## The target is captured once, on the button press, and never recomputed.
## Re-reading it each frame would reintroduce the feedback loop that made the
## old automatic assist spin forever, because the character's facing follows a
## travel direction that is itself camera-relative.
##
## Both yaws map the same way: at yaw t the camera sits at (sin t, 0, cos t)
## from the pivot, and the model's forward is (sin t, 0, cos t). Both measured,
## not assumed. Behind the character is therefore facing + PI.
##
## These used to be set equal, which looked right only because the facing was
## itself inverted by half a turn. The two errors cancelled, so the camera
## landed correctly while the character ran backwards. Fixing either alone
## breaks the other.
func _begin_recenter() -> void:
	camera_recentering = true
	_recenter_target = mesh_root.rotation.y + PI


func _advance_recenter(delta: float) -> void:
	camera_pivot.rotation.y = lerp_angle(
		camera_pivot.rotation.y, _recenter_target, camera_recenter_speed * delta)
	if absf(angle_difference(camera_pivot.rotation.y, _recenter_target)) < camera_recenter_epsilon:
		camera_pivot.rotation.y = _recenter_target
		camera_recentering = false


func _update_timers(delta: float) -> void:
	if is_on_floor():
		_leaping = false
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
		_swing_pending = true
		_whoosh_pending = true

	var progress := 1.0 - _cooldown_timer / maxf(attack_cooldown, 0.001)
	arc.update(progress, attack_contact)
	# With the arm, not with the button: the sound and the arc start together.
	if _whoosh_pending and progress >= attack_contact - SwingArc.LEAD:
		_whoosh_pending = false
		sfx.play(Sfx.SWING)

	# Fire once the swing has travelled far enough to look like contact.
	if _swing_pending and _cooldown_timer <= attack_cooldown * (1.0 - attack_contact):
		_swing_pending = false
		_swing()


## Shoved away from the blow, shaken, and the world frozen for a moment.
##
## Three channels at once on purpose. Any one of them can be missed: the shake
## if he is mid-jump, the veil if he blinks, the knockback if he was already
## moving. Together they are unmissable, which is the whole requirement.
func _on_took_damage(from: Vector3) -> void:
	impact.add(damage_trauma)
	sfx.play(Sfx.HURT)

	var away := global_position - from
	away.y = 0.0
	if not from.is_finite() or away.length_squared() < 0.0001:
		# Struck from exactly underfoot, or by something with no position:
		# shove him backwards rather than nowhere.
		away = -Vector3(sin(mesh_root.rotation.y), 0.0, cos(mesh_root.rotation.y))
	away = away.normalized()
	_leaping = false
	velocity = Vector3(away.x * damage_knockback, damage_lift,
		away.z * damage_knockback)

	Impact.hitstop(get_tree())


## Each star rings a step higher than the last, so the row filling up can be
## heard as well as seen. The last one gets the fanfare instead.
func _on_star_found(_id: StringName) -> void:
	if GameState.area_complete():
		sfx.play(Sfx.FANFARE, 1.0)
	else:
		sfx.play(Sfx.STAR, pow(2.0, (GameState.stars_found() - 1) * 2.0 / 12.0))


## Blinks while invulnerable, then makes sure he is left visible. Tying this to
## is_invulnerable() rather than to a timer of its own means it can never
## disagree with whether he can actually be hurt.
func _update_blink() -> void:
	# Not on the way back to a checkpoint: that is a moment to see him clearly.
	if GameState.is_invulnerable() and not GameState.respawning:
		var phase := Time.get_ticks_msec() / 1000.0 * blink_rate
		mesh_root.visible = fmod(phase, 1.0) < 0.5
	elif not mesh_root.visible:
		mesh_root.visible = true


## Bonks the single nearest target inside the hitbox.
##
## Reads whatever is ALREADY inside the area. Toggling Area3D.monitoring on at
## the moment of the swing would miss bodies standing in it, because overlaps
## only refresh on the next physics frame.
##
## One swing defeats one zombie, deliberately. Hitting everything in the area
## meant a cluster all burst at once, which reads as a glitch rather than a
## hit and removes any reason to position yourself. Distance is measured from
## the hitbox centre rather than the player, so the zombie most squarely in
## front is the one that gets hit.
func _swing() -> void:
	var target: Node3D = null
	var closest := INF
	var centre := attack_area.global_position
	for body in attack_area.get_overlapping_bodies():
		if not body.has_method(&"bonk"):
			continue
		var d: float = centre.distance_squared_to(body.global_position)
		if d < closest:
			closest = d
			target = body
	if target != null:
		# Pass the hitbox centre so the zombie reels away from the blow.
		target.bonk(centre)
		impact.add(swing_trauma)
		sfx.play(Sfx.BONK)
		Impact.hitstop(get_tree(), 0.05, 0.08)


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
	# Without this, holding the stick forward through a long jump asked for only
	# max_speed, and air control dutifully braked the boost away: it covered 4.5m
	# of a 6m pit, however well he timed it.
	if _leaping:
		wish *= long_jump_boost
	var accel := acceleration if is_on_floor() else air_acceleration
	var planar := Vector3(velocity.x, 0.0, velocity.z)

	if wish.length_squared() > 0.001:
		planar = planar.move_toward(wish, accel * delta)
		# These Mixamo models face +Z, measured from the skeleton (shoulder to
		# shoulder gives right, up x right gives forward). Aligning a +Z forward
		# with d is atan2(d.x, d.z). The negated form ran the character backwards,
		# which a symmetric capsule hid completely.
		var target_yaw := atan2(direction.x, direction.z)
		mesh_root.rotation.y = lerp_angle(mesh_root.rotation.y, target_yaw, turn_speed * delta)
	elif is_on_floor():
		planar = planar.move_toward(Vector3.ZERO, friction * delta)

	velocity.x = planar.x
	velocity.z = planar.z

	_try_jump()

	var g := gravity_rise if velocity.y > 0.0 else gravity_fall
	velocity.y -= g * delta


func _try_jump() -> void:
	if _buffer > 0.0 and _coyote > 0.0:
		var running := planar_speed() >= max_speed * long_jump_speed_fraction
		did_long_jump = long_jump_enabled and running
		_leaping = did_long_jump
		if did_long_jump:
			velocity.y = jump_velocity * long_jump_height
			velocity.x *= long_jump_boost
			velocity.z *= long_jump_boost
		else:
			velocity.y = jump_velocity
		_buffer = 0.0
		_coyote = 0.0
	elif velocity.y > 0.0 and not input.jump_held:
		# Releasing the button early shortens the hop.
		velocity.y *= jump_cut


func _on_respawned() -> void:
	velocity = Vector3.ZERO
	did_long_jump = false
	_leaping = false
	camera_recentering = false
	_buffer = 0.0
	_cooldown_timer = 0.0
	_swing_pending = false
	_whoosh_pending = false
	impact.trauma = 0.0
	global_transform = GameState.checkpoint
