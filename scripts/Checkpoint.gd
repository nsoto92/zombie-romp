extends Area3D

## Walking through this records a respawn point. Checkpoints are the whole
## reason there is no game over: losing all hearts returns the player here
## with hearts refilled and nothing else lost.
##
## It used to have no mesh at all, so the one thing in the level that IS
## "where you are meant to go" could not be seen. The Beacon is the fix.

signal claimed

var beacon := Beacon.new()

var _claimed := false
var _age := 0.0


func _ready() -> void:
	body_entered.connect(_on_body_entered)

	# The trigger volume is centred on its box, so this node's origin sits half
	# a box above the floor and the ring would hover. Taken from the shape
	# rather than hardcoded, so resizing the volume cannot strand the marker.
	var drop := 0.0
	var cs: CollisionShape3D = get_node_or_null(^"CollisionShape3D")
	if cs != null and cs.shape is BoxShape3D:
		drop = (cs.shape as BoxShape3D).size.y * 0.5
	var visual := beacon.build()
	visual.position.y = -drop
	add_child(visual)


func _process(delta: float) -> void:
	if _claimed:
		return
	_age += delta
	beacon.pulse(_age)


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group(&"player"):
		return
	GameState.set_checkpoint(body.global_transform)
	if not _claimed:
		_claimed = true
		beacon.set_claimed(true)
		claimed.emit()
