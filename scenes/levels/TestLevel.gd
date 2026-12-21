extends Node3D

## Throwaway proving ground for the toolchain, not a real level.
## Flat floor, a few boxes to jump on, three zombies, one checkpoint.

@export var fall_limit := -10.0

@onready var region: NavigationRegion3D = $NavigationRegion3D
@onready var player: CharacterBody3D = $Player


func _ready() -> void:
	# Bake on the main thread so the first zombie path is already valid.
	region.bake_navigation_mesh(false)


func _physics_process(_delta: float) -> void:
	if player != null and player.global_position.y < fall_limit:
		GameState.respawn()
