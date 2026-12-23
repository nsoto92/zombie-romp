class_name LandingShadow
extends RefCounted

## A marker on the ground directly beneath the character, so you can see where
## you are about to land.
##
## The directional light already casts a real shadow, but a slanted shadow does
## not tell you where you will come down: it lands somewhere off to the side,
## and at the top of a jump the character hides it entirely. Judging a landing
## from it is guesswork. Every 3D platformer that expects you to hit a ledge
## draws a separate marker straight below instead, and that is what this is.
##
## Projected with a Decal rather than drawn as a flat quad, so it follows
## ramps, lips and stair treads instead of clipping through them.

## Diameter on the ground, in metres, when the character is standing on it.
const BASE_SIZE := 1.1
## Above this height the marker has faded as far as it will go.
const MAX_HEIGHT := 8.0
## How far down to look for ground.
const REACH := 40.0
## Height of the projection box. Straddles the surface so it is never clipped.
const BOX_DEPTH := 2.0

var decal: Decal


## Size multiplier and opacity for a given height above the ground.
##
## It spreads with height so the marker reads AS height rather than as a dot
## that follows you around. It barely fades, though, and that is deliberate:
## a real soft shadow washes out as it rises, but this is not decoration. The
## higher the character is, the more the marker is the ONLY thing saying where
## they will come down, so the first version faded it to near nothing exactly
## when it mattered most and left a faint smudge on the step you were aiming
## for. Readability beats physical accuracy here.
static func profile(height: float, max_height := MAX_HEIGHT) -> Vector2:
	var t := clampf(height / maxf(max_height, 0.001), 0.0, 1.0)
	return Vector2(lerpf(1.0, 1.75, t), lerpf(0.85, 0.62, t))


## Builds the decal, for the caller to add under the character.
##
## Safe as a child only because the CharacterBody3D root itself never rotates:
## turning is applied to MeshRoot, not to the body. A decal under MeshRoot
## would spin on the spot every time the character turned.
func build() -> Decal:
	var grad := Gradient.new()
	# A defined disc with a soft edge, not a diffuse blob. A long gentle
	# falloff spends most of its radius nearly transparent, which is what made
	# the marker hard to pick out against the ground at all.
	grad.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	grad.colors = PackedColorArray([
		Color(0, 0, 0, 1), Color(0, 0, 0, 0.92), Color(0, 0, 0, 0)])

	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128

	decal = Decal.new()
	decal.texture_albedo = tex
	decal.modulate = Color(0, 0, 0)
	# Only the world, never the characters: a marker that painted itself onto
	# the player's own feet would read as a hole in the floor.
	decal.cull_mask = 1
	# Projects along its local -Y, so it needs headroom above the surface to
	# reach down onto it.
	decal.size = Vector3(BASE_SIZE, BOX_DEPTH, BASE_SIZE)
	return decal


## Casts down from `from` and parks the marker on whatever it finds.
## Returns the height above that ground, or -1.0 when there is nothing below.
##
## Takes the single body to ignore as a bare RID. Declaring this Array[RID]
## looked tidier and was a runtime error at every call site, because a `[rid]`
## literal is an untyped Array and GDScript will not coerce one into a typed
## array parameter.
func follow(world: World3D, from: Vector3, exclude := RID()) -> float:
	if decal == null:
		return -1.0
	# Started just above the feet: a ray beginning exactly on the floor it is
	# standing on may report no hit at all, which would blink the marker off
	# precisely when the character lands.
	var origin := from + Vector3.UP * 0.05
	var query := PhysicsRayQueryParameters3D.create(
		origin, origin + Vector3.DOWN * REACH)
	query.collision_mask = 1		  # world geometry only
	query.exclude = [exclude]
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		decal.visible = false
		return -1.0

	var height: float = from.y - float(hit.position.y)
	var shape := profile(height)
	decal.visible = true
	# The box has to STRADDLE the surface. Sitting it on top, with the ground
	# exactly on its lower face, puts the surface on the clip boundary and the
	# marker does not draw at all.
	decal.global_position = hit.position + Vector3.UP * (BOX_DEPTH * 0.25)
	decal.size = Vector3(BASE_SIZE * shape.x, BOX_DEPTH, BASE_SIZE * shape.x)
	decal.albedo_mix = shape.y
	return height
