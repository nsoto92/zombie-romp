class_name ModelProbe
extends RefCounted

## Test-side helper for asking a model which way it actually faces.
##
## Exists because the facing bug was invisible for two phases: the placeholder
## capsule was symmetric, so nothing in the game or the tests could tell a
## character running forwards from one running backwards. The old check asserted
## the node's -Z aligned with travel, which is the inverted behaviour, so it
## agreed with the bug instead of the game.


## The model's forward in world space, derived from its skeleton.
##
## Shoulder to shoulder gives the character's right; in Godot's right-handed
## Y-up space up x right gives forward. Measured from the REST pose, because a
## playing clip moves the arms and skews the shoulder line.
static func forward(character: Node3D) -> Vector3:
	var model := character.get_node_or_null(^"MeshRoot/Model")
	if model == null:
		return Vector3.ZERO
	var sk: Skeleton3D = null
	for n in model.find_children("*", "Skeleton3D", true, false):
		sk = n
	if sk == null:
		return Vector3.ZERO

	var li := -1
	var ri := -1
	for i in range(sk.get_bone_count()):
		var bn := sk.get_bone_name(i)
		if bn.ends_with("LeftArm"):
			li = i
		elif bn.ends_with("RightArm"):
			ri = i
	if li < 0 or ri < 0:
		return Vector3.ZERO

	var right: Vector3 = sk.global_transform * sk.get_bone_global_rest(ri).origin \
		- sk.global_transform * sk.get_bone_global_rest(li).origin
	right.y = 0.0
	if right.length_squared() < 0.0001:
		return Vector3.ZERO
	return Vector3.UP.cross(right.normalized()).normalized()
