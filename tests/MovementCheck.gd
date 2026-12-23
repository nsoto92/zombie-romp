extends Node

## Headless checks for Phase 1 movement mechanics.
##	 godot --headless --path . res://tests/MovementCheck.tscn
##
## These drive Player methods directly with physics processing disabled, so
## the engine's own _physics_process cannot poll input and overwrite state
## mid-assertion. That makes the checks deterministic.
##
## IMPORTANT: these verify mechanics, not feel. Feel needs a thumbstick and a
## six-year-old. Passing here does not mean a value is well tuned.

var failures: PackedStringArray = []


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("	 PASS  ", label)
	else:
		failures.append(label)
		print("	 FAIL  ", label, "	 ", detail)


## Height of the solid surface under a point, or -100.0 where there is none.
## Measured rather than read off a node, so it tests the world as built.
func _surface(p: Node3D, x: float, z: float) -> float:
	var from := Vector3(x, 50.0, z)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 120.0)
	q.collision_mask = 1
	q.exclude = [p.get_rid()]
	var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
	return -100.0 if hit.is_empty() else float(hit.position.y)


func _ready() -> void:
	_run()


func _run() -> void:
	print("Movement mechanics check")

	var level: Node3D = load("res://scenes/levels/TestLevel.tscn").instantiate()
	add_child(level)
	await get_tree().process_frame
	await get_tree().process_frame

	var p: CharacterBody3D = level.get_node("Player")
	p.set_physics_process(false)

	# ---- long jump gating ----
	_reset_jump(p, Vector3.ZERO)
	p._try_jump()
	_check("standing jump is a normal jump",
		not p.did_long_jump and is_equal_approx(p.velocity.y, p.jump_velocity),
		"long=%s vy=%.2f" % [p.did_long_jump, p.velocity.y])

	_reset_jump(p, Vector3(p.max_speed * 0.5, 0, 0))
	p._try_jump()
	_check("jogging below the threshold does not long jump",
		not p.did_long_jump, "long=%s" % p.did_long_jump)

	_reset_jump(p, Vector3(p.max_speed, 0, 0))
	p._try_jump()
	var boosted: float = p.max_speed * p.long_jump_boost
	_check("running jump becomes a long jump",
		p.did_long_jump
			and is_equal_approx(p.velocity.y, p.jump_velocity * p.long_jump_height)
			and is_equal_approx(p.velocity.x, boosted),
		"long=%s vy=%.2f vx=%.2f (want %.2f)" % [p.did_long_jump, p.velocity.y, p.velocity.x, boosted])

	# ---- the long jump must actually gain reach, not just change the arc ----
	var normal_reach := _reach(p, 1.0, 1.0)
	var long_reach := _reach(p, p.long_jump_height, p.long_jump_boost)
	_check("long jump travels meaningfully further than a running jump",
		long_reach > normal_reach * 1.15,
		"normal=%.2f long=%.2f (%+.0f%%)" % [normal_reach, long_reach, (long_reach / normal_reach - 1.0) * 100.0])

	# ---- the test level's gap requires the technique ----
	var gap := 6.0
	_check("gap pad spacing needs a long jump to clear",
		normal_reach < gap and long_reach > gap,
		"gap=%.1f normal=%.2f long=%.2f" % [gap, normal_reach, long_reach])

	# ---- facing ----
	# The model's forward is DERIVED from its skeleton, not assumed from the
	# node's -Z. The previous version of this check asserted the node's -Z
	# aligned with travel, which is the inverted behaviour, so it passed while
	# the character visibly ran backwards. A symmetric capsule hid it, and the
	# test agreed with the bug rather than with the game.
	p.velocity = Vector3.ZERO
	p.input.move = Vector2(0, -1)			# stick pushed "up" = forward
	p.mesh_root.rotation.y = 0.0
	for i in 60:
		p._update_movement(1.0 / 60.0)
	var model_fwd := ModelProbe.forward(p)
	var travel: Vector3 = Vector3(p.velocity.x, 0, p.velocity.z).normalized()
	_check("the model's own forward points along travel",
		travel.length() > 0.1 and model_fwd.dot(travel) > 0.95,
		"model_fwd=%v travel=%v dot=%.3f" % [model_fwd, travel, model_fwd.dot(travel)])

	# And the node convention must agree with the skeleton, so code elsewhere
	# can keep using basis.z without re-deriving it.
	_check("the model faces the node's +Z, not its -Z",
		model_fwd.dot(p.mesh_root.global_basis.z.normalized()) > 0.95,
		"skeleton=%v node_+z=%v" % [model_fwd, p.mesh_root.global_basis.z.normalized()])

	# ---- REGRESSION: the camera must never move on its own ----
	# An earlier automatic assist followed the travel heading. Because movement
	# is camera-relative that fed back on itself and spun the view forever:
	# holding a strafe rotated it about 144 deg/s and never converged. Any
	# movement input with no camera input must leave the yaw untouched.
	for case in [
		{"name": "forward", "mv": Vector2(0, -1)},
		{"name": "strafe", "mv": Vector2(1, 0)},
		{"name": "diagonal", "mv": Vector2(1, -1).normalized()},
	]:
		p.velocity = Vector3.ZERO
		p.camera_pivot.rotation.y = 0.0
		p.mesh_root.rotation.y = 0.0
		p.input.move = case["mv"]
		p.input.camera = Vector2.ZERO
		p.input.recenter_just_pressed = false
		for i in 180:
			p._update_movement(1.0 / 60.0)
			p._update_camera(1.0 / 60.0)
		var drift: float = absf(rad_to_deg(p.camera_pivot.rotation.y))
		_check("camera stays put while moving (%s), no camera input" % case["name"],
			drift < 0.01, "drifted %.1f deg over 3s" % drift)

	# ---- camera recenter ----
	p.input.move = Vector2.ZERO
	p.velocity = Vector3.ZERO
	p.mesh_root.rotation.y = 0.0
	p.camera_pivot.rotation.y = 0.0		# half a turn from the facing+PI target
	p.input.camera = Vector2.ZERO
	p.input.recenter_just_pressed = true
	p._update_camera(1.0 / 60.0)
	p.input.recenter_just_pressed = false
	_check("recenter starts on the button press", p.camera_recentering)
	for i in 180:
		p._update_camera(1.0 / 60.0)
	var off: float = absf(angle_difference(
		p.camera_pivot.rotation.y, p._recenter_target))
	_check("recenter reaches its target and stops",
		off < 0.001 and not p.camera_recentering,
		"off=%.4f rad still_running=%s" % [off, p.camera_recentering])

	# The real requirement, which converging on a target does not establish.
	# Camera and facing yaws map identically, so behind is facing + PI; setting
	# them equal puts the camera in front. That stayed hidden while the facing
	# was itself half a turn out, because the two errors cancelled.
	var cam: Camera3D = p.get_node(^"CameraPivot/SpringArm3D/Camera3D")
	var to_cam: Vector3 = cam.global_position - p.global_position
	to_cam.y = 0.0
	_check("recenter leaves the camera behind the character",
		to_cam.length() > 0.1 and to_cam.normalized().dot(ModelProbe.forward(p)) < -0.9,
		"dot=%.3f" % to_cam.normalized().dot(ModelProbe.forward(p)))

	# The target is captured once on the press. While strafing the character
	# keeps turning, so a target re-read each frame would never be reached.
	p.velocity = Vector3.ZERO
	p.mesh_root.rotation.y = 0.0
	p.camera_pivot.rotation.y = PI
	p.input.move = Vector2(1, 0)
	p.input.recenter_just_pressed = true
	p._update_camera(1.0 / 60.0)
	p.input.recenter_just_pressed = false
	for i in 240:
		p._update_movement(1.0 / 60.0)
		p._update_camera(1.0 / 60.0)
	_check("recenter terminates even while steering", not p.camera_recentering)

	# Manual camera input cancels a recenter in progress.
	p.input.move = Vector2.ZERO
	p.camera_pivot.rotation.y = PI
	p.input.recenter_just_pressed = true
	p._update_camera(1.0 / 60.0)
	p.input.recenter_just_pressed = false
	p.input.camera = Vector2(1, 0)
	p._update_camera(1.0 / 60.0)
	_check("manual camera input cancels a recenter", not p.camera_recentering)

	# ---- animation state selection ----
	# Pure function, so these are exhaustive rather than sampled.
	var S := CharacterAnim.State
	var cases: Array = [
		{"n": "standing still is idle", "f": 0.0, "fl": true, "v": 0.0, "a": false, "want": S.IDLE},
		{"n": "a nudge of stick is walk", "f": 0.3, "fl": true, "v": 0.0, "a": false, "want": S.WALK},
		{"n": "full stick is run", "f": 1.0, "fl": true, "v": 0.0, "a": false, "want": S.RUN},
		{"n": "rising off the floor is jump", "f": 0.5, "fl": false, "v": 4.0, "a": false, "want": S.JUMP},
		{"n": "falling is fall, not jump", "f": 0.5, "fl": false, "v": -4.0, "a": false, "want": S.FALL},
		{"n": "attack reads over running", "f": 1.0, "fl": true, "v": 0.0, "a": true, "want": S.ATTACK},
		{"n": "attack reads over falling too", "f": 0.0, "fl": false, "v": -9.0, "a": true, "want": S.ATTACK},
	]
	for c in cases:
		var got: int = CharacterAnim.select(c["f"], c["fl"], c["v"], c["a"])
		_check(c["n"], got == c["want"],
			"got %s want %s" % [CharacterAnim.state_name(got), CharacterAnim.state_name(c["want"])])

	# The run threshold must agree with the long jump's idea of "running",
	# or he will see a run animation on a jump that does not go long, or
	# the reverse.
	_check("run animation threshold matches the long jump threshold",
		is_equal_approx(CharacterAnim.RUN_FRACTION, p.long_jump_speed_fraction),
		"anim %.2f vs jump %.2f" % [CharacterAnim.RUN_FRACTION, p.long_jump_speed_fraction])

	# And it must be live on the real node, not just the pure function.
	p.set_physics_process(true)
	p.input.move = Vector2.ZERO
	p.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("player reports an animation state while running normally",
		p.anim_state == S.IDLE or p.anim_state == S.FALL,
		"state=%s" % CharacterAnim.state_name(p.anim_state))
	p.set_physics_process(false)

	# ---- the fall pose must not snap in at the apex ----
	# Flipping on velocity.y crossing zero put the fall clip on exactly at the
	# peak, which reads as giving up mid-jump instead of cresting.
	p.global_position = Vector3(0, 8, 0)	  # well clear of any floor
	p.velocity = Vector3(0, -0.01, 0)		  # a hair past the crest
	p.move_and_slide()						  # refresh is_on_floor()
	p._falling_for = 0.0
	p._update_anim_state()
	_check("airborne for this check", not p.is_on_floor())
	_check("the fall pose does not engage at the apex",
		p.anim_state == CharacterAnim.State.JUMP and p.fall_blend < 0.001,
		"state=%s blend=%.3f" % [CharacterAnim.state_name(p.anim_state), p.fall_blend])

	var step := p.get_physics_process_delta_time()
	# Still holding the rise just before the delay elapses.
	while p._falling_for < p.fall_anim_delay - step:
		p.velocity.y = -1.0
		p._update_anim_state()
	_check("the rise pose is held through the whole delay",
		p.anim_state == CharacterAnim.State.JUMP and p.fall_blend < 0.001,
		"after %.3fs state=%s blend=%.3f"
			% [p._falling_for, CharacterAnim.state_name(p.anim_state), p.fall_blend])

	# And it does commit to the fall once delay plus blend have passed.
	while p._falling_for < p.fall_anim_delay + p.fall_anim_blend + step:
		p.velocity.y = -1.0
		p._update_anim_state()
	_check("the fall pose fully engages after delay plus blend",
		p.anim_state == CharacterAnim.State.FALL and p.fall_blend > 0.999,
		"after %.3fs state=%s blend=%.3f"
			% [p._falling_for, CharacterAnim.state_name(p.anim_state), p.fall_blend])

	# Landing resets it, or the next jump would start already falling.
	p.velocity.y = 5.0
	p._update_anim_state()
	_check("rising again clears the fall blend",
		p.fall_blend < 0.001 and p.anim_state == CharacterAnim.State.JUMP,
		"blend=%.3f" % p.fall_blend)

	# ---- animation wiring ----
	# The art is real now, so these assert the graph actually got built rather
	# than that the scene merely loads.
	_check("player built an animation tree", p.animator.tree != null)
	var stride := CharacterAnimator.read_stride(
		"res://assets/models/player/player.stride.json")
	_check("stride data was measured for walk and run",
		stride.has("walk") and stride.has("run")
			and float(stride["walk"]) > 0.5 and float(stride["run"]) > float(stride["walk"]),
		"stride=%s" % str(stride))

	# A blend space calibrated in metres per second is the whole reason the feet
	# match the ground. If its top point were not the run clip's own speed, the
	# clip would be stretched instead of blended and the legs would skate.
	var bt: AnimationNodeBlendTree = p.animator.tree.tree_root
	var ground: AnimationNodeBlendSpace1D = bt.get_node(CharacterAnimator.GROUND)
	_check("ground blend space is calibrated to the run clip's own speed",
		absf(ground.max_space - float(stride["run"])) < 0.01,
		"max_space=%.2f run=%.2f" % [ground.max_space, float(stride["run"])])
	_check("ground blend space has a point per locomotion clip",
		ground.get_blend_point_count() == 3,
		"points=%d" % ground.get_blend_point_count())

	# glTF has no loop flag, so without this the character freezes mid-step.
	var model := p.get_node_or_null(^"MeshRoot/Model")
	var aps := model.find_children("*", "AnimationPlayer", true, false) if model else []
	_check("the model carries an AnimationPlayer", not aps.is_empty())
	if not aps.is_empty():
		var ap: AnimationPlayer = aps[0]
		var looped := true
		for clip in ["idle", "walk", "run"]:
			if not ap.has_animation(clip) or \
					ap.get_animation(clip).loop_mode == Animation.LOOP_NONE:
				looped = false
		_check("idle, walk and run are marked looping", looped)
		_check("one-shot clips are left unlooped",
			ap.has_animation("attack")
				and ap.get_animation("attack").loop_mode == Animation.LOOP_NONE)

		# A swing has to read as a whole swing. The clip runs 1.07s while the
		# state only lasted 0.22s, so it cut back to running partway through the
		# wind-up and the hit was never visible.
		var want_scale: float = ap.get_animation("attack").length / p.attack_cooldown
		var got_scale := float(p.animator.tree.get(
			"parameters/%s/scale" % CharacterAnimator.ATTACK))
		_check("the attack clip is time-scaled to the cooldown",
			absf(got_scale - want_scale) < 0.01,
			"scale=%.3f want=%.3f" % [got_scale, want_scale])

		p.velocity = Vector3.ZERO
		p.input.move = Vector2.ZERO
		p.input.attack_just_pressed = true
		p._update_attack(1.0 / 60.0)
		p.input.attack_just_pressed = false
		var frames := int(p.attack_cooldown * 60.0) - 2
		var held := 0
		for i in frames:
			p._update_timers(1.0 / 60.0)
			p._update_anim_state()
			if p.anim_state == CharacterAnim.State.ATTACK:
				held += 1
		_check("the attack pose holds for the whole cooldown",
			held >= frames,
			"held %d of %d frames" % [held, frames])

		# The hit must land as the arm comes through, not on the button press.
		# Firing at frame 0 burst the zombie before the swing had begun, so
		# nothing connected the blow to the animation.
		p._cooldown_timer = 0.0
		p._swing_pending = false
		p.input.attack_just_pressed = true
		p._update_attack(1.0 / 60.0)
		p.input.attack_just_pressed = false
		_check("the press arms the swing without resolving it", p._swing_pending)
		var ticks := 1
		while p._swing_pending and ticks < 240:
			p._update_attack(1.0 / 60.0)
			ticks += 1
		var landed: float = float(ticks) / 60.0
		var want_at: float = p.attack_cooldown * p.attack_contact
		_check("the hit lands partway into the swing, not on the press",
			absf(landed - want_at) < 0.05,
			"landed at %.3fs, wanted %.3fs" % [landed, want_at])

	# ---- the built world, measured by raycast ----
	# Asserted against the surface the player actually stands on rather than
	# against named nodes. The geometry is generated now, so node names are an
	# implementation detail; the height of the ground is not.
	#
	# A platform needing more than this fraction of a full jump is not
	# forgiving enough for a six-year-old, who will not hit the apex or the
	# edge cleanly. One tread once sat at 136% of apex: not hard, impossible.
	const REACH_BUDGET := 0.7
	var apex: float = (p.jump_velocity * p.jump_velocity) / (2.0 * p.gravity_rise)

	# Staircase: three 1.0 rises up the east side.
	var stair_x := 12.0
	var stair_tops: Array[float] = []
	for z in [3.0, -2.0, -8.0, -14.0]:
		stair_tops.append(_surface(p, stair_x, z))
	_check("the ground is where the floor is drawn",
		absf(stair_tops[0]) < 0.01, "floor at %.2f" % stair_tops[0])
	for i in 3:
		var rise: float = stair_tops[i + 1] - stair_tops[i]
		_check("stair tread %d is reachable in one jump" % (i + 1),
			rise > 0.0 and rise <= apex * REACH_BUDGET,
			"rise %.2f vs apex %.2f (%.0f%%, budget %.0f%%)" % [
				rise, apex, rise / apex * 100.0, REACH_BUDGET * 100.0])

	# Treads must meet: a hole is a precision jump, an overlap is an overhang
	# that blocks jumping up. Sampled either side of each boundary.
	for seam_z in [-5.0, -11.0]:
		var near: float = _surface(p, stair_x, seam_z + 0.4)
		var far: float = _surface(p, stair_x, seam_z - 0.4)
		_check("the treads meet cleanly at z=%.0f" % seam_z,
			absf(far - near - 1.0) < 0.01 and near > -50.0 and far > -50.0,
			"%.2f then %.2f" % [near, far])

	# The ramp rises in halves, which is exactly what a zombie can climb, so it
	# can follow you up. The staircase cannot be followed. That contrast is the
	# point of having both.
	var climb: float = level.region.navigation_mesh.agent_max_climb
	var ramp_a: float = _surface(p, -7.0, -6.5)
	var ramp_b: float = _surface(p, -7.0, -7.5)
	_check("the ramp rises in steps a zombie can follow",
		ramp_b - ramp_a > 0.0 and ramp_b - ramp_a <= climb + 0.001,
		"rise %.2f vs agent climb %.2f" % [ramp_b - ramp_a, climb])
	_check("the staircase rises in steps a zombie cannot follow",
		stair_tops[1] - stair_tops[0] > climb,
		"rise %.2f vs agent climb %.2f" % [stair_tops[1] - stair_tops[0], climb])

	# The pit has to actually be a hole. It used to be two pads sitting on
	# solid ground, so missing the long jump cost nothing and the move had no
	# reason to exist.
	var in_pit: float = _surface(p, -13.0, 0.0)
	_check("the pit is open to the bottom", in_pit < -50.0,
		"found ground at %.2f" % in_pit)
	var take_off: float = _surface(p, -9.5, 0.0)
	var landing: float = _surface(p, -16.5, 0.0)
	_check("both sides of the pit are solid floor",
		absf(take_off) < 0.01 and absf(landing) < 0.01,
		"%.2f and %.2f" % [take_off, landing])
	_check("the pit is the width the long jump was tuned for",
		is_equal_approx(float(level.PIT.size.x), 6.0),
		"%d units" % level.PIT.size.x)


	# ---- tuning overlay ----
	# _report() only runs while the overlay is visible, so nothing else in this
	# suite touches it. A stale property reference here used to survive every
	# check and only blow up on an F3 press in a real session.
	var overlay: CanvasLayer = level.get_node_or_null("TuningHUD")
	_check("tuning overlay is present in the test level", overlay != null)
	if overlay != null:
		var report: String = overlay._report()
		_check("overlay report builds without touching removed properties",
			report.contains("cam recenter") and report.contains("speed") and report.contains("INPUT"),
			"report=%s" % report.substr(0, 80))

	# ---- the marker that shows where you will land ----
	# The directional shadow lands off to the side and the character covers it
	# at the top of a jump, so it cannot be used to judge a landing.
	var shape_low := LandingShadow.profile(0.0)
	var shape_high := LandingShadow.profile(LandingShadow.MAX_HEIGHT)
	_check("the marker spreads with height", shape_high.x > shape_low.x,
		"%.2f vs %.2f" % [shape_high.x, shape_low.x])
	_check("the marker fades with height", shape_high.y < shape_low.y,
		"%.2f vs %.2f" % [shape_high.y, shape_low.y])
	_check("the marker never fades out entirely", shape_high.y > 0.15,
		"opacity %.2f at full height" % shape_high.y)

	# follow() is driven directly, because this suite turns _physics_process off
	# for determinism and so the marker would otherwise never update. Reading
	# p.height_above_ground here instead returns a stale value from the one frame
	# that ran before it was disabled, which looks like a wrong measurement
	# rather than a test that measured nothing.

	# Standing on the floor.
	var standing: float = p.landing.follow(
		p.get_world_3d(), Vector3(0, 0.0, 0), p.get_rid())
	_check("the marker is visible while standing", p.landing.decal.visible)
	_check("standing reads as no height", absf(standing) < 0.2, "%.2fm" % standing)

	# Held above a staircase tread: it has to find the TREAD, not the floor
	# 0.9m below it, or it would promise a landing that is not there.
	var over_step: float = p.landing.follow(
		p.get_world_3d(), Vector3(12, 5.0, -2), p.get_rid())
	_check("the marker finds the step below, not the distant floor",
		absf(over_step - 4.0) < 0.3,
		"%.2fm above the tread, expected about 4.0" % over_step)
	# The real invariant is that the projection box STRADDLES the surface.
	# Asserting a fixed offset instead just re-encodes whatever the offset
	# happened to be, and a box resting its lower face exactly on the ground
	# is the bug that stopped the marker drawing at all.
	var step_top := 1.0
	var box_lo: float = (p.landing.decal.global_position.y
		- p.landing.decal.size.y * 0.5)
	var box_hi: float = (p.landing.decal.global_position.y
		+ p.landing.decal.size.y * 0.5)
	_check("the marker's box straddles the step it is drawn on",
		box_lo < step_top - 0.1 and box_hi > step_top + 0.1,
		"box spans %.2f to %.2f, step top is %.2f" % [box_lo, box_hi, step_top])

	# Out over the long-jump gap there is still floor underneath, but off the
	# edge of the world there is nothing, and the marker has to admit that.
	var over_void: float = p.landing.follow(
		p.get_world_3d(), Vector3(0, 2.0, 400), p.get_rid())
	_check("the marker hides where there is no ground at all",
		over_void < 0.0 and not p.landing.decal.visible, "%.2fm" % over_void)

	# It must not paint itself onto the characters.
	_check("the marker only projects onto the world",
		p.landing.decal.cull_mask == 1, "mask %d" % p.landing.decal.cull_mask)

	print("")
	if failures.is_empty():
		print("All checks passed.")
		get_tree().quit(0)
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
		get_tree().quit(1)


func _reset_jump(p: CharacterBody3D, planar: Vector3) -> void:
	p.velocity = planar
	p.did_long_jump = false
	p._buffer = p.jump_buffer
	p._coyote = p.coyote_time


## Analytic horizontal reach for a jump leaving the ground at full speed.
func _reach(p: CharacterBody3D, height_mult: float, boost: float) -> float:
	var vy: float = p.jump_velocity * height_mult
	var rise: float = vy / p.gravity_rise
	var apex: float = (vy * vy) / (2.0 * p.gravity_rise)
	var fall: float = sqrt(2.0 * apex / p.gravity_fall)
	return p.max_speed * boost * (rise + fall)
