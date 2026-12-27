class_name ZombieSpawner
extends Node3D

## Populates an area with zombies when the player comes near it.
##
## Finite on purpose. An area he has cleared stays cleared, so bonking the last
## one means something; an endless spawner would teach him that fighting is
## pointless.
##
## Nothing hurts him without warning, and that includes arriving. Zombies never
## appear within `clear_radius` of him, and they climb out of the ground in full
## view before they can do anything at all.

signal spawned(zombie: Node3D)
## Everything this spawner had to give has been bonked.
signal cleared

## Taken in order and repeated, so a mix is guaranteed rather than left to luck.
@export var kinds: Array[PackedScene] = []
@export var total := 3
## How many may be up at once. This, not `total`, is the difficulty knob.
@export var max_alive := 2
@export var interval := 2.5
@export var wake_radius := 9.0
## Player and spawner must be on roughly the same level, so running past the
## foot of a terrace does not empty the spawner on top of it.
@export var wake_height := 1.5
@export var spread := 3.0
@export var clear_radius := 3.5
## Fixed, so the same area plays the same way every time.
@export var placement_seed := 7

const _TRIES := 8
## How far the navmesh may pull a candidate before it counts as blocked.
const _SNAP := 0.4
const _ELBOW_ROOM := 1.2

var awake := false
var spent := 0

var _wait := 0.0
var _done := false
var _player: Node3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(&"spawners")
	_rng.seed = placement_seed


func alive() -> int:
	return get_child_count()


## Back to untouched. Used by the debug respawn.
func reset() -> void:
	for z in get_children():
		remove_child(z)
		z.queue_free()
	awake = false
	spent = 0
	_wait = 0.0
	_done = false
	_rng.seed = placement_seed


func _physics_process(delta: float) -> void:
	if _done or kinds.is_empty() or GameState.respawning:
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group(&"player")
		if _player == null:
			return
	if not awake:
		awake = _in_range()
		return

	if spent >= total:
		if alive() == 0:
			_done = true
			cleared.emit()
		return

	_wait -= delta
	if _wait > 0.0 or alive() >= max_alive:
		return
	var at := _find_spot()
	if at.is_finite():
		_spawn(at)
		_wait = interval


func _in_range() -> bool:
	var gap := _player.global_position - global_position
	return absf(gap.y) <= wake_height and Vector2(gap.x, gap.z).length() <= wake_radius


## Open, reachable ground near here, or INF if this frame offered none. Trying
## again next frame is better than forcing a zombie into a tree or his lap.
func _find_spot() -> Vector3:
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return Vector3.INF
	for _i in _TRIES:
		var angle := _rng.randf_range(0.0, TAU)
		var out := sqrt(_rng.randf()) * spread
		var want := global_position + Vector3(cos(angle) * out, 0.0, sin(angle) * out)
		var on_nav := NavigationServer3D.map_get_closest_point(map, want)
		if _planar(on_nav, want) > _SNAP:
			continue
		if _planar(on_nav, _player.global_position) < clear_radius:
			continue
		var crowded := false
		for z: Node3D in get_children():
			if _planar(on_nav, z.global_position) < _ELBOW_ROOM:
				crowded = true
		if crowded:
			continue
		# The baked navmesh floats above the floor, so ask the floor itself.
		var query := PhysicsRayQueryParameters3D.create(
			on_nav + Vector3.UP * 0.5, on_nav + Vector3.DOWN * 2.0, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or absf(hit.position.y - global_position.y) > 1.0:
			continue
		return hit.position
	return Vector3.INF


func _spawn(at: Vector3) -> void:
	var z: Node3D = kinds[spent % kinds.size()].instantiate()
	spent += 1
	add_child(z)
	z.global_position = at
	z.emerge()
	spawned.emit(z)


static func _planar(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
