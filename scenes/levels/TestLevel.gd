extends Node3D

## The proving ground, now built from the Kenney Platformer Kit rather than
## grey boxes.
##
## The geometry is GENERATED rather than authored in the .tscn. The floor alone
## is 1600 tiles, which cannot be hand-written, and hand-edited scene files have
## already cost this project a level-sized checkpoint volume and a staircase
## nobody could reach. In code it can be read, reasoned about and tested.
##
## The layout keeps the two affordances the movement tests depend on, and makes
## both of them mean something:
##
##	 - A staircase of 1.0 rises. Zombies CANNOT follow up it, because the
##	   navmesh agent only climbs 0.5.
##	 - A ramp of 0.5 rises, which zombies CAN follow. Choosing which way to run
##	   is therefore a real decision.
##	 - A pit in the floor, 6 units across, that needs the long jump. Previously
##	   the gap pads sat on solid ground, so missing the long jump cost nothing
##	   and the move had no purpose.

@export var fall_limit := -10.0

## Half-width of the floor, in blocks.
const HALF := 20
## The pit that needs a long jump, as grid bounds [x0, x1) x [z0, z1).
const PIT := Rect2i(-16, -6, 6, 12)
## Staircase: 1.0 rises, too tall for a zombie to follow.
const STAIR_X := Vector2i(9, 15)
## Ramp: 0.5 rises, which a zombie can climb.
const RAMP_X := Vector2i(-10, -4)
## How wide a tree stops you. The canopy is nearly a metre across; the trunk
## is the part that should block.
const TRUNK := 0.34
## Half-width of the gap left in the pit railing, marking where to jump.
const GATE := 2.0
## The raised terrace both routes lead to.
const TERRACE_TOP := 3.0
## A block floating off the end of the terrace: [x0, x1) x [z0, z1). An easy
## hop out to it, and falling short only means walking back round.
const PERCH := Rect2i(17, -15, 2, 2)
const PERCH_TOP := 3.5

## What there is to find. Each one answers a different "what's over there?".
## The first two are in plain sight from the start, to teach what a star is and
## that it can be worth jumping for. The other three have to be looked for.
const STARS: Dictionary = {
	# Hangs over the pit: only the long jump the pit exists to ask for gets it.
	&"leap": Vector3(-13.0, 1.7, 0.0),
	&"perch": Vector3(18.0, PERCH_TOP + 0.9, -14.0),
	# The strip of ground hidden behind the terrace wall.
	&"behind": Vector3(3.0, 0.9, -19.0),
	# Past the zombies in the meadow.
	&"meadow": Vector3(18.0, 0.9, 18.0),
	# The far corner, where there is nothing else at all.
	&"corner": Vector3(-18.0, 0.9, 17.0),
}
## No tree this close to a star, or it could be walled in by dressing.
const STAR_ROOM := 2.2

@onready var region: NavigationRegion3D = $NavigationRegion3D
@onready var player: CharacterBody3D = $Player
@onready var zombies: Node3D = $Zombies
## Seeded once, so the level is identical every run and a screenshot of it
## means something.
var _rng := RandomNumberGenerator.new()

@onready var sun: DirectionalLight3D = $DirectionalLight3D
@onready var world_env: WorldEnvironment = $WorldEnvironment

const ZOMBIE := preload("res://scenes/enemies/Zombie.tscn")

## Where each zombie started, captured before any of them is bonked.
var _spawns: Array[Transform3D] = []


func _ready() -> void:
	# Shared lighting, applied in code so every level gets the same readable
	# world without each one carrying its own copy of the settings.
	_rng.seed = 20261223
	world_env.environment = Daylight.environment()
	Daylight.apply_sun(sun)

	_build_world()
	_place_stars()

	# Bake on the main thread so the first zombie path is already valid.
	# Must come AFTER the geometry exists, or the navmesh is baked from an
	# empty region and every zombie stands still.
	region.bake_navigation_mesh(false)
	for z in zombies.get_children():
		_spawns.append((z as Node3D).transform)


## Stars he already has are not put back. Coming back to an area should show
## him what is left.
func _place_stars() -> void:
	GameState.begin_area(&"test_level", STARS.size())
	for id: StringName in STARS:
		if not GameState.has_star(id):
			add_child(Star.create(id, STARS[id]))


func _near_star(at: Vector3) -> bool:
	for spot: Vector3 in STARS.values():
		if Vector2(at.x - spot.x, at.z - spot.z).length() < STAR_ROOM:
			return true
	return false


## Collision for a rectangle of floor or platform, as one box rather than one
## body per tile. The tiles are only ever a picture; this is what you stand on.
func _slab(size: Vector3, centre: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	sb.add_child(cs)
	sb.position = centre
	return sb


## Tile placements covering [x0, x1) x [z0, z1) with their tops at `top`.
## Kit blocks sit on their own origin, so a 1.0 block wants its origin a full
## block below the surface you want to stand on.
##
## `spin` turns each tile by a random quarter turn. Every grass block carries
## the same modelled tufts, and at 1:1 across a whole floor they line up into a
## regular pattern that reads as a rash rather than as ground. Quarter turns
## keep a square tile on its grid while breaking that up.
func _rect(x0: int, x1: int, z0: int, z1: int, top: float,
		height := Kit.BLOCK, skip := Rect2i(), step := 1,
		spin := false) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var half := step * 0.5
	for x in range(x0, x1, step):
		for z in range(z0, z1, step):
			if skip.has_area() and skip.has_point(Vector2i(x, z)):
				continue
			var basis := Kit.tile_basis(_rng.randi_range(0, 3) if spin else 0)
			out.append(Transform3D(basis,
				Vector3(x + half, top - height, z + half)))
	return out


## A raised area: its top surface, a skirt down to the ground so it does not
## read as a slab hovering over a void, and one collision box for the whole
## thing.
##
## The skirt is the PERIMETER only. Filling the interior too would quadruple
## the tiles to draw columns nobody can ever see inside a solid platform.
func _platform(world: Node3D, x0: int, x1: int, z0: int, z1: int,
		top: float, step := 2) -> void:
	var faces: Array[Transform3D] = _rect(x0, x1, z0, z1, top,
		Kit.BLOCK, Rect2i(), step, true)
	var level := top - Kit.BLOCK
	while level > 0.001:
		for x in range(x0, x1, step):
			for z in range(z0, z1, step):
				if x == x0 or x + step >= x1 or z == z0 or z + step >= z1:
					faces.append(Transform3D(Kit.tile_basis(), Vector3(
						x + step * 0.5, level - Kit.BLOCK, z + step * 0.5)))
		level -= Kit.BLOCK
	world.add_child(Kit.tiles("block-grass-large", faces))
	world.add_child(_slab(Vector3(float(x1 - x0), top, float(z1 - z0)),
		Vector3((x0 + x1) * 0.5, top * 0.5, (z0 + z1) * 0.5)))


func _build_world() -> void:
	var world := Node3D.new()
	world.name = "World"
	region.add_child(world)

	# ---- floor, with the pit cut out of it ----
	# 2x2 tiles rather than 1x1: a quarter of the instances, and far less of
	# the repeating tuft pattern.
	world.add_child(Kit.tiles("block-grass-large",
		_rect(-HALF, HALF, -HALF, HALF, 0.0, Kit.BLOCK, PIT, 2, true)))

	# Four slabs around the pit rather than one under everything, or the pit
	# would be a picture of a hole with solid ground across it.
	var span := float(HALF * 2)
	world.add_child(_slab(Vector3(span, 1, float(PIT.position.y + HALF)),
		Vector3(0, -0.5, (-HALF + PIT.position.y) * 0.5)))
	world.add_child(_slab(Vector3(span, 1, float(HALF - PIT.end.y)),
		Vector3(0, -0.5, (PIT.end.y + HALF) * 0.5)))
	world.add_child(_slab(
		Vector3(float(PIT.position.x + HALF), 1, float(PIT.size.y)),
		Vector3((-HALF + PIT.position.x) * 0.5, -0.5,
			PIT.position.y + PIT.size.y * 0.5)))
	world.add_child(_slab(Vector3(float(HALF - PIT.end.x), 1, float(PIT.size.y)),
		Vector3((PIT.end.x + HALF) * 0.5, -0.5,
			PIT.position.y + PIT.size.y * 0.5)))

	# ---- staircase: 1.0 rises, player only ----
	for i in 3:
		_platform(world, STAIR_X.x, STAIR_X.y, -5 - i * 6, 1 - i * 6,
			float(i + 1))

	# ---- ramp: 0.5 rises, which a zombie can follow ----
	var ramp: Array[Transform3D] = []
	# Runs z -6 down to -12, arriving at 3.0 exactly where the terrace begins.
	# Starting it at -11 buried the whole ramp inside the terrace footprint.
	for i in 6:
		var top := (i + 1) * 0.5
		var z := -7 - i
		ramp.append_array(_rect(RAMP_X.x, RAMP_X.y, z, z + 1, top, 0.5))
		world.add_child(_slab(
			Vector3(float(RAMP_X.y - RAMP_X.x), top, 1.0),
			Vector3((RAMP_X.x + RAMP_X.y) * 0.5, top * 0.5, z + 0.5)))
	world.add_child(Kit.tiles("block-grass-low", ramp))

	# ---- the terrace both routes arrive at ----
	_platform(world, RAMP_X.x, STAIR_X.y, -18, -12, TERRACE_TOP)

	# ---- the perch, off the end of the terrace ----
	world.add_child(Kit.tiles("block-grass-large", _rect(PERCH.position.x,
		PERCH.end.x, PERCH.position.y, PERCH.end.y, PERCH_TOP, Kit.BLOCK,
		Rect2i(), 2)))
	world.add_child(_slab(Vector3(PERCH.size.x, Kit.BLOCK, PERCH.size.y),
		Vector3(PERCH.position.x + PERCH.size.x * 0.5, PERCH_TOP - Kit.BLOCK * 0.5,
			PERCH.position.y + PERCH.size.y * 0.5)))

	_decorate(world)


## Dressing.
##
## Anything that LOOKS solid is solid. A railing you can walk through is worse
## than no railing: it reads as a barrier and then lies, and the one place that
## matters is the edge of the pit. Ground cover stays walk-through, because a
## six-year-old stopped dead by an invisible flower is worse than one running
## over it.
func _decorate(world: Node3D) -> void:
	# A fence along the pit edge. Red and gold are spoken for, so the warning
	# here is a physical barrier you can see, not a colour.
	# Turned per INSTANCE. Rotating the MultiMeshInstance3D instead spins every
	# instance about the world origin and flings the whole rail across the map.
	var along := Basis().rotated(Vector3.UP, PI * 0.5)
	# The two long edges are also the take-off and the landing, so they are
	# railed except for a gate in the middle. Fencing them end to end would be
	# telling him not to make the only jump the pit exists to ask for.
	var rail: Array[Transform3D] = []
	for z in range(PIT.position.y, PIT.end.y):
		if absf(z + 0.5) < GATE:
			continue
		rail.append(Transform3D(along, Vector3(PIT.end.x + 0.05, 0.0, z + 0.5)))
		rail.append(Transform3D(along,
			Vector3(PIT.position.x - 0.05, 0.0, z + 0.5)))
	# And across the two ends, so the pit is ringed rather than striped.
	for x in range(PIT.position.x, PIT.end.x):
		rail.append(Transform3D(Basis(), Vector3(x + 0.5, 0.0, PIT.position.y - 0.05)))
		rail.append(Transform3D(Basis(), Vector3(x + 0.5, 0.0, PIT.end.y + 0.05)))
	world.add_child(Kit.tiles("fence-straight", rail))
	# Solid, so the railing actually rails. It is only 0.4 high, so he can
	# still hop it deliberately; what he cannot do is wander through it.
	world.add_child(Kit.solid_field("fence-straight", rail))

	var trees: Array[Transform3D] = []
	var flowers: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261223			 # fixed, so the level is the same every run
	for i in 90:
		var x := rng.randf_range(-HALF + 1, HALF - 1)
		var z := rng.randf_range(-HALF + 1, HALF - 1)
		# Keep the dressing out of the places you actually play.
		if absf(x) < 8.0 and absf(z) < 9.0:
			continue
		if x > STAIR_X.x - 2 and x < STAIR_X.y + 1 and z < 2 and z > -18:
			continue
		if x > RAMP_X.x - 2 and x < STAIR_X.y and z < -10:
			continue
		if x > PIT.position.x - 2 and x < PIT.end.x + 2:
			continue
		var at := Transform3D(Basis(), Vector3(x, 0.0, z))
		at = at.rotated_local(Vector3.UP, rng.randf_range(0.0, TAU))
		if i % 3 == 0:
			if not _near_star(at.origin):
				trees.append(at)
		else:
			flowers.append(at)
	world.add_child(Kit.tiles("tree-pine", trees))
	# Stopped at the trunk, not at the full span of the canopy: being blocked
	# by a branch half a metre over your head is maddening.
	world.add_child(Kit.solid_field("tree-pine", trees,
		Vector3(TRUNK, 2.0, TRUNK)))
	world.add_child(Kit.tiles("flowers", flowers))


## Clears whatever zombies remain and puts the original set back.
##
## Playtesting needs this: three zombies, each defeated permanently, meant
## restarting the game to try the combat again. Nothing about the level or the
## player is touched, so hearts and checkpoint are left alone.
func respawn_zombies() -> void:
	for z in zombies.get_children():
		zombies.remove_child(z)
		z.queue_free()
	for spawn in _spawns:
		var z: Node3D = ZOMBIE.instantiate()
		zombies.add_child(z)
		z.transform = spawn
	for s in get_tree().get_nodes_in_group(&"spawners"):
		(s as ZombieSpawner).reset()
	print("[debug] respawned %d zombies and reset the spawners" % _spawns.size())


func _unhandled_input(event: InputEvent) -> void:
	# Debug builds only, so the shipped game cannot summon zombies with a
	# stray shoulder button.
	if OS.is_debug_build() and event.is_action_pressed(&"respawn_zombies"):
		respawn_zombies()
		get_viewport().set_input_as_handled()


func _physics_process(_delta: float) -> void:
	if player != null and player.global_position.y < fall_limit:
		GameState.request_respawn()
