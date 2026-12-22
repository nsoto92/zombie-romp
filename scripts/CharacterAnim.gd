class_name CharacterAnim
extends RefCounted

## Chooses which animation a character should be playing, from movement state
## alone.
##
## This is deliberately a pure static function with no node, scene or engine
## dependencies, so it can be tested directly and so the rule lives in ONE
## place. When real clips arrive, an AnimationTree state machine is driven from
## the State returned here; the selection logic does not change.
##
## No AnimationTree exists yet on purpose. An AnimationTree configured against
## clips that do not exist is dead weight that errors at load, so the state
## contract is defined first and the tree is built when a rig lands.

enum State {
	IDLE,
	WALK,
	RUN,
	JUMP,
	FALL,
	ATTACK,
}

## Fractions of max_speed. Below WALK the character is standing; above RUN it
## is at full tilt. These are the same thresholds the long jump uses for
## "running", so the visuals and the mechanic agree.
const WALK_FRACTION := 0.15
const RUN_FRACTION := 0.75


## speed_fraction is planar speed divided by max_speed.
## vertical is velocity.y, used only to tell a rise from a fall.
static func select(
		speed_fraction: float,
		on_floor: bool,
		vertical: float,
		attacking: bool) -> State:
	# Attack reads over everything else: when he swings, he must see a swing.
	if attacking:
		return State.ATTACK
	if not on_floor:
		return State.JUMP if vertical > 0.0 else State.FALL
	if speed_fraction >= RUN_FRACTION:
		return State.RUN
	if speed_fraction >= WALK_FRACTION:
		return State.WALK
	return State.IDLE


static func state_name(s: State) -> String:
	match s:
		State.IDLE: return "idle"
		State.WALK: return "walk"
		State.RUN: return "run"
		State.JUMP: return "jump"
		State.FALL: return "fall"
		State.ATTACK: return "attack"
	return "unknown"
