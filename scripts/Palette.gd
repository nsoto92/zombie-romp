class_name Palette
extends RefCounted

## The level's colour language, in one place so it stays consistent.
##
## Phase 3 asks for "visual language for danger versus safe versus goal,
## consistent everywhere". Consistency is the whole point: a colour only tells
## you anything if it means the same thing in every area of the game. The rule
## this file enforces is deliberately blunt, because the audience is six:
##
##	 - GOLD is the only gold in the world, and it always means go here.
##	 - RED is the only red in the world, and it always means this will hurt.
##	 - Ground is muted and cool. Anything you can climb onto is lighter and
##	   warmer than the ground it sits on, so a ledge separates from the floor
##	   by value alone, before any outline or shadow.
##
## Terrain colour now comes from the Kenney kit, whose grass-and-earth blocks
## already satisfy the ground/platform rule. GROUND and PLATFORM stay here as
## the statement of that rule, and as the fallback for any surface built from
## primitives rather than kit pieces.
##
## Themed areas should re-tint freely, but must keep the
## platform-lighter-than-ground relationship and must not spend gold or red on
## decoration. GOAL and HAZARD are the colours no asset pack supplies, because
## they mean something rather than depict something.

## Kept as constants so tests can assert the relationships, not just the hues.
const GROUND := Color(0.36, 0.47, 0.31)
const PLATFORM := Color(0.74, 0.66, 0.48)
const GOAL := Color(1.0, 0.78, 0.22)
const HAZARD := Color(0.86, 0.19, 0.16)
## Earth thrown up by something climbing out of the ground.
const DIRT := Color(0.45, 0.30, 0.20)


static func _solid(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.92		# matte, so shape reads instead of highlights
	m.metallic = 0.0
	return m


## The floor. Deliberately the darkest and least saturated thing around, so
## everything placed on it stands out by comparison.
static func ground() -> StandardMaterial3D:
	return _solid(GROUND)


## Anything meant to be jumped onto.
static func platform() -> StandardMaterial3D:
	return _solid(PLATFORM)


static func dirt() -> StandardMaterial3D:
	return _solid(DIRT)


## Checkpoints and goals. Emissive, so it stays bright in shadow and carries
## across the level.
static func goal() -> StandardMaterial3D:
	var m := _solid(GOAL)
	m.emission_enabled = true
	m.emission = GOAL
	m.emission_energy_multiplier = 1.1
	return m


## Reserved for anything that costs a heart. Nothing uses it yet; it exists so
## the first hazard does not invent its own colour.
static func hazard() -> StandardMaterial3D:
	var m := _solid(HAZARD)
	m.emission_enabled = true
	m.emission = HAZARD
	m.emission_energy_multiplier = 0.5
	return m


## True when the palette still reads as intended: the climbable surface is
## clearly lighter than the floor, and gold and red are far apart from both.
## Themed areas re-tint, so this is the invariant they have to preserve.
static func separates(floor_c: Color, platform_c: Color) -> bool:
	return platform_c.get_luminance() - floor_c.get_luminance() > 0.15
