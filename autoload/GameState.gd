extends Node

## Global run state: hearts, checkpoints and respawning.
##
## Design rule for this project: the player can feel stakes but never lose
## progress. Running out of hearts returns the player to the last checkpoint
## with full hearts. There is no game over and no lost collectibles.

signal health_changed(current: int, maximum: int)
signal player_died
signal player_respawned

const MAX_HEARTS := 3
const INVULNERABLE_TIME := 1.2

var hearts: int = MAX_HEARTS
var checkpoint: Transform3D = Transform3D.IDENTITY

var _invulnerable_until: float = 0.0


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func is_invulnerable() -> bool:
	return _now() < _invulnerable_until


func set_checkpoint(xform: Transform3D) -> void:
	checkpoint = xform


## Returns true if the hit actually landed (false while invulnerable).
func take_damage(amount: int = 1) -> bool:
	if is_invulnerable():
		return false
	hearts = maxi(0, hearts - amount)
	_invulnerable_until = _now() + INVULNERABLE_TIME
	health_changed.emit(hearts, MAX_HEARTS)
	if hearts <= 0:
		player_died.emit()
	return true


func heal(amount: int = 1) -> void:
	hearts = mini(MAX_HEARTS, hearts + amount)
	health_changed.emit(hearts, MAX_HEARTS)


func respawn() -> void:
	hearts = MAX_HEARTS
	_invulnerable_until = _now() + INVULNERABLE_TIME
	health_changed.emit(hearts, MAX_HEARTS)
	player_respawned.emit()
