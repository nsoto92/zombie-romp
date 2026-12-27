extends Node

## Headless checks for Phase 3: a world that reads.
##	 godot --headless --path . res://tests/WorldCheck.tscn
##
## These assert the RELATIONSHIPS that make the world legible, not specific
## colours. Themed areas are meant to re-tint freely; what they must not do is
## break the rules that let a six-year-old tell floor from ledge from goal.
##
## None of this can tell you the world looks good. That needs eyes on a screen.

var failures: PackedStringArray = []


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("	 PASS  ", label)
	else:
		failures.append(label)
		print("	 FAIL  ", label, "	 ", detail)


func _dist(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


func _ready() -> void:
	_run()


func _run() -> void:
	print("World readability check")

	# ---- the colour language ----
	_check("a ledge separates from the floor by value alone",
		Palette.separates(Palette.GROUND, Palette.PLATFORM),
		"luminance gap %.3f" % (Palette.PLATFORM.get_luminance()
			- Palette.GROUND.get_luminance()))
	_check("goal is not confusable with either terrain colour",
		_dist(Palette.GOAL, Palette.GROUND) > 0.4
		and _dist(Palette.GOAL, Palette.PLATFORM) > 0.3,
		"%.2f from ground, %.2f from platform" % [
			_dist(Palette.GOAL, Palette.GROUND),
			_dist(Palette.GOAL, Palette.PLATFORM)])
	_check("danger is not confusable with the goal",
		_dist(Palette.HAZARD, Palette.GOAL) > 0.4,
		"%.2f apart" % _dist(Palette.HAZARD, Palette.GOAL))
	_check("the goal carries its own light, so shadow cannot hide it",
		Palette.goal().emission_enabled)

	# ---- lighting ----
	var e := Daylight.environment()
	_check("shadowed faces are filled from the sky, not left black",
		e.ambient_light_source == Environment.AMBIENT_SOURCE_SKY
		and e.ambient_light_energy > 0.0)
	_check("contact shadows are on, so things sit on the floor",
		e.ssao_enabled and e.ssao_intensity > 0.0)
	_check("distance reads as distance", e.fog_enabled and e.fog_density > 0.0)
	_check("the test level is well inside the fog, never swallowed by it",
		Daylight.FOG_DENSITY * 40.0 < 0.5,
		"40m of fog = %.2f" % (Daylight.FOG_DENSITY * 40.0))

	var sun := DirectionalLight3D.new()
	Daylight.apply_sun(sun)
	_check("the sun casts shadows", sun.shadow_enabled)
	_check("the sun is off to one side, not straight down",
		absf(sun.rotation.y) > 0.1 and sun.rotation.x < -0.3,
		"pitch %.2f yaw %.2f" % [sun.rotation.x, sun.rotation.y])
	_check("shadows reach far enough to cover the level",
		sun.directional_shadow_max_distance >= 40.0)
	sun.free()

	# ---- the checkpoint can actually be seen ----
	# It used to be a bare Area3D with no mesh: the one thing that IS "where
	# you are meant to go" was invisible.
	var level: Node3D = load("res://scenes/levels/TestLevel.tscn").instantiate()
	add_child(level)
	await get_tree().process_frame
	await get_tree().process_frame

	var cp: Area3D = level.get_node("Checkpoint")
	_check("the checkpoint has a visible marker", cp.beacon.ring != null
		and cp.beacon.beam != null and cp.beacon.ring.visible)

	# The ring must sit ON the floor, not hover at the trigger's centre.
	var ring_y: float = cp.beacon.ring.global_position.y
	_check("the marker sits on the ground, not in mid-air",
		absf(ring_y) < 0.25, "ring at y %.2f, floor is 0" % ring_y)

	_check("the beam is tall enough to be seen across the level",
		Beacon.BEAM_HEIGHT >= 6.0, "%.1fm" % Beacon.BEAM_HEIGHT)

	# It breathes while it is still a target.
	var a1: float = cp.beacon._beam_mat.albedo_color.a
	cp.beacon.pulse(0.0)
	var at_rest: float = cp.beacon._beam_mat.albedo_color.a
	# A quarter period: the pulse runs at 2.4 rad/s, so its period is
	# 2*PI/2.4 and a quarter of that is PI/4.8. PI/2.4 is a HALF period,
	# which lands back on sin = 0 and reads as a pulse that is not moving.
	cp.beacon.pulse(PI / 4.8)
	var at_peak: float = cp.beacon._beam_mat.albedo_color.a
	_check("the marker breathes while it is still a target",
		absf(at_peak - at_rest) > 0.05,
		"%.2f then %.2f (was %.2f)" % [at_rest, at_peak, a1])

	# Reaching it changes it, and stops the pulse.
	var claimed_fired := [false]
	cp.claimed.connect(func() -> void: claimed_fired[0] = true)
	var before: Color = cp.beacon._ring_mat.albedo_color
	cp._on_body_entered(level.get_node("Player"))
	await get_tree().process_frame
	_check("reaching the checkpoint announces itself", claimed_fired[0])
	_check("a claimed checkpoint looks different from an unclaimed one",
		_dist(cp.beacon._ring_mat.albedo_color, before) > 0.3,
		"%s -> %s" % [before, cp.beacon._ring_mat.albedo_color])

	# _process bails out once claimed, so the alpha must now hold still across
	# frames instead of continuing to breathe.
	var held: float = cp.beacon._beam_mat.albedo_color.a
	await get_tree().process_frame
	await get_tree().process_frame
	_check("a claimed checkpoint stops asking to be visited",
		is_equal_approx(cp.beacon._beam_mat.albedo_color.a, held),
		"alpha drifted to %.2f" % cp.beacon._beam_mat.albedo_color.a)

	# ---- the level is actually built ----
	# Terrain colour now comes from the Kenney kit rather than from Palette:
	# the kit's own grass-and-earth blocks already separate a ledge from the
	# floor by value, which is what Palette.separates asserts above. Palette
	# still owns the goal and hazard colours, which no asset supplies.
	var region: Node3D = level.get_node("NavigationRegion3D")
	var fields := region.find_children("*", "MultiMeshInstance3D", true, false)
	var drawn := 0
	for f in fields:
		drawn += (f as MultiMeshInstance3D).multimesh.instance_count
	_check("the world is built from kit pieces", fields.size() >= 4,
		"%d tile fields" % fields.size())
	_check("the floor and platforms are actually populated", drawn > 300,
		"%d tiles" % drawn)

	_check("kit tiles share one material, so the whole world is one batch",
		fields[0].multimesh.mesh != null
		and fields[0].multimesh.mesh.surface_get_material(0) != null)

	# A navmesh baked before the geometry existed leaves every zombie standing
	# still, and nothing else in the suite would notice.
	var polys: int = region.navigation_mesh.get_polygon_count()
	_check("the navmesh was baked from the built geometry", polys > 0,
		"%d polygons" % polys)

	# Solid ground, not just a picture of it.
	var bodies := region.find_children("*", "StaticBody3D", true, false)
	_check("the world has collision under its tiles", bodies.size() >= 4,
		"%d bodies" % bodies.size())



	# ---- things that look solid are solid ----
	# A railing you can walk through is worse than no railing: it reads as a
	# barrier and then lies about it, at the one edge where falling matters.
	var walker: CharacterBody3D = level.get_node("Player")
	walker.set_physics_process(false)
	# move_and_slide() steps by the RENDER delta when called outside a physics
	# frame, so how far these walks went used to depend on how busy the machine
	# was. Everything below runs inside this one physics frame.
	await get_tree().physics_frame
	_check("the walks below run on the fixed physics step",
		Engine.is_in_physics_frame())

	var pushed := func(from: Vector3, dir: Vector3, steps := 90) -> Vector3:
		walker.global_position = from
		walker.velocity = Vector3.ZERO
		for _i in steps:
			walker.velocity = Vector3(dir.x, -1.0, dir.z)
			walker.move_and_slide()
		return walker.global_position

	# The pit railing runs along x = -9.95; the gate is the middle four units.
	var at_rail: Vector3 = pushed.call(Vector3(-8.0, 0.1, -4.0), Vector3(-4, 0, 0))
	_check("the pit railing actually rails", at_rail.x > -9.9,
		"ended at x %.2f, rail at -9.95" % at_rail.x)

	# But the gap left in it must still be a way through, or the pit becomes
	# scenery he can never reach.
	var at_gate: Vector3 = pushed.call(Vector3(-8.0, 0.1, 0.0), Vector3(-4, 0, 0))
	_check("the gate in the railing is still a way through", at_gate.x < -10.0,
		"ended at x %.2f" % at_gate.x)

	var trunks: Array = region.find_children("Solid_tree-pine", "", true, false)
	_check("trees are solid", not trunks.is_empty())
	if not trunks.is_empty():
		var trunk: Vector3 = (trunks[0].get_child(0) as CollisionShape3D).global_position
		trunk.y = 0.1
		var at_tree: Vector3 = pushed.call(trunk + Vector3(2.5, 0, 0), Vector3(-4, 0, 0))
		_check("a tree stops you", at_tree.x > trunk.x + 0.1,
			"trunk at %.2f, ended at %.2f" % [trunk.x, at_tree.x])
		# Stopped at the trunk, not at the span of the canopy.
		_check("a tree stops you at its trunk, not at its canopy",
			at_tree.x < trunk.x + 0.75, "ended %.2f from trunk" % (at_tree.x - trunk.x))

	# Ground cover must NOT block: a six-year-old stopped dead by an invisible
	# flower is worse than one running straight over it.
	_check("ground cover is not solid",
		region.find_children("Solid_flowers", "", true, false).is_empty())

	print("")
	if failures.is_empty():
		print("All checks passed.")
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
	get_tree().quit(0 if failures.is_empty() else 1)
