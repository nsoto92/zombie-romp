class_name Impact
extends RefCounted

## The feel of a blow landing: camera shake, and a brief freeze on impact.
##
## Phase 4 is done when he understands why he lost a heart EVERY time. Losing
## one used to change a text label from three hearts to two and nothing else:
## no shake, no flash, no push. If he was looking at his character rather than
## the corner of the screen, which he is, the only evidence was that a number
## had quietly changed.
##
## Trauma-based rather than a fixed shake. Amplitude is trauma SQUARED, so a
## small knock is a nudge and a real hit is violent, and repeated hits add up
## instead of restarting a fixed animation.

## Trauma lost per second. A hit should be felt and then be over.
const DECAY := 1.9
## Shake at full trauma, in metres and radians.
const MAX_OFFSET := Vector2(0.26, 0.19)
const MAX_ROLL := 0.055
## Frequencies chosen to be mutually irrational, so the axes never resynchronise
## into a clean circle, which reads as a wobble rather than a shake.
const FREQ := Vector3(37.0, 29.0, 23.0)

var trauma := 0.0

var _time := 0.0


## Adds trauma, 0 to 1. Never set this directly: adding is what lets a second
## hit during the first one hit harder.
func add(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


## Shake offset and roll for this frame, as (x, y, roll).
## Pure given the accumulated time, so it can be tested without a camera.
func sample() -> Vector3:
	var power := trauma * trauma
	return Vector3(
		MAX_OFFSET.x * power * sin(_time * FREQ.x),
		MAX_OFFSET.y * power * sin(_time * FREQ.y),
		MAX_ROLL * power * sin(_time * FREQ.z))


## Advances and applies the shake to a camera's LOCAL transform.
##
## Local, so it layers on top of whatever the SpringArm is doing rather than
## fighting it. The camera is returned to rest when trauma runs out, not left
## wherever the last frame put it.
func update(delta: float, cam: Camera3D) -> void:
	# Time and decay advance even with no camera. Returning early here left
	# trauma pinned at whatever it was, so the shake would be waiting at full
	# strength for whenever a camera next appeared.
	_time += delta
	trauma = maxf(0.0, trauma - DECAY * delta)
	if cam == null:
		return
	var s := sample()
	cam.position = Vector3(s.x, s.y, 0.0)
	cam.rotation.z = s.z


## A brief freeze on the frame of impact, which is what makes a hit feel like
## it connected with something solid rather than passing through it.
##
## The timer must ignore time_scale, or it would itself be slowed by the freeze
## it is timing and the game would crawl for a second and a half.
static func hitstop(tree: SceneTree, seconds := 0.07, scale := 0.04) -> void:
	if tree == null or Engine.time_scale < 1.0:
		return						# already frozen; do not stack
	Engine.time_scale = scale
	await tree.create_timer(seconds, true, false, true).timeout
	Engine.time_scale = 1.0
