extends Node

## Global run state: hearts, checkpoints, respawning, and the stars found.
##
## Design rule for this project: the player can feel stakes but never lose
## progress. Running out of hearts returns the player to the last checkpoint
## with full hearts. There is no game over and no lost collectibles.

signal health_changed(current: int, maximum: int)
## Emitted only when a hit actually LANDS, unlike health_changed, which also
## fires on healing and on respawn. Carries where the blow came from, so the
## player can be knocked away from it rather than merely losing a number.
signal took_damage(from: Vector3)
signal player_died
## He is on his way back to the checkpoint, but has not moved yet.
signal respawn_started
signal player_respawned
## A level has said how many stars it holds.
signal area_started
signal star_found(id: StringName)

const MAX_HEARTS := 3
const INVULNERABLE_TIME := 1.2
## How long the way back takes. Long enough for RespawnIris to finish closing,
## so the move itself is never seen.
const RESPAWN_DELAY := 0.8

var hearts: int = MAX_HEARTS
var checkpoint: Transform3D = Transform3D.IDENTITY

## True from the last heart going until he is standing at the checkpoint.
var respawning := false

## How many stars the current area holds.
var area_total := 0

## Area name to the set of star ids found there. Nothing that happens to him
## ever removes one: respawn() does not touch this, on purpose.
var _stars: Dictionary = {}
var _area: StringName

var _invulnerable_until: float = 0.0
var _respawn_id := 0


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func is_invulnerable() -> bool:
	return respawning or _now() < _invulnerable_until


## Called by a level once it knows what it contains.
func begin_area(area: StringName, total: int) -> void:
	_area = area
	area_total = total
	if not _stars.has(area):
		_stars[area] = {}
	area_started.emit()


## Returns true the first time only.
func collect_star(id: StringName) -> bool:
	if has_star(id):
		return false
	_stars.get_or_add(_area, {})[id] = true
	star_found.emit(id)
	return true


func has_star(id: StringName) -> bool:
	return _stars.get(_area, {}).has(id)


func stars_found() -> int:
	return _stars.get(_area, {}).size()


func area_complete() -> bool:
	return area_total > 0 and stars_found() >= area_total


func set_checkpoint(xform: Transform3D) -> void:
	checkpoint = xform


## Returns true if the hit actually landed (false while invulnerable).
## `from` is where the blow came from, for knockback and screen feedback.
func take_damage(amount: int = 1, from := Vector3.INF) -> bool:
	if is_invulnerable():
		return false
	hearts = maxi(0, hearts - amount)
	_invulnerable_until = _now() + INVULNERABLE_TIME
	took_damage.emit(from)
	health_changed.emit(hearts, MAX_HEARTS)
	if hearts <= 0:
		player_died.emit()
		request_respawn()
	return true


func heal(amount: int = 1) -> void:
	hearts = mini(MAX_HEARTS, hearts + amount)
	health_changed.emit(hearts, MAX_HEARTS)


## The gentle way back: a beat to see what happened, then respawn().
## Safe to call every frame, which falling out of the world does.
func request_respawn() -> void:
	if respawning:
		return
	respawning = true
	_respawn_id += 1
	var id := _respawn_id
	respawn_started.emit()
	await get_tree().create_timer(RESPAWN_DELAY).timeout
	# Something may have respawned him outright in the meantime.
	if respawning and id == _respawn_id:
		respawn()


## Immediate. Gameplay should use request_respawn().
func respawn() -> void:
	respawning = false
	hearts = MAX_HEARTS
	_invulnerable_until = _now() + INVULNERABLE_TIME
	health_changed.emit(hearts, MAX_HEARTS)
	player_respawned.emit()
