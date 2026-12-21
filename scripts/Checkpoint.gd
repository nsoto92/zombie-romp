extends Area3D

## Walking through this records a respawn point. Checkpoints are the whole
## reason there is no game over: losing all hearts returns the player here
## with hearts refilled and nothing else lost.


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group(&"player"):
		GameState.set_checkpoint(body.global_transform)
