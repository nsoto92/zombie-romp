extends Node3D

## Throwaway proving ground for the toolchain, not a real level.
## Flat floor, a few boxes to jump on, three zombies, one checkpoint.

@export var fall_limit := -10.0

@onready var region: NavigationRegion3D = $NavigationRegion3D
@onready var player: CharacterBody3D = $Player
@onready var zombies: Node3D = $Zombies

const ZOMBIE := preload("res://scenes/enemies/Zombie.tscn")

## Where each zombie started, captured before any of them is bonked.
var _spawns: Array[Transform3D] = []


func _ready() -> void:
	# Bake on the main thread so the first zombie path is already valid.
	region.bake_navigation_mesh(false)
	for z in zombies.get_children():
		_spawns.append((z as Node3D).transform)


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
	print("[debug] respawned %d zombies" % _spawns.size())


func _unhandled_input(event: InputEvent) -> void:
	# Debug builds only, so the shipped game cannot summon zombies with a
	# stray shoulder button.
	if OS.is_debug_build() and event.is_action_pressed(&"respawn_zombies"):
		respawn_zombies()
		get_viewport().set_input_as_handled()


func _physics_process(_delta: float) -> void:
	if player != null and player.global_position.y < fall_limit:
		GameState.respawn()
