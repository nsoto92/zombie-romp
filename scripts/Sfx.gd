class_name Sfx
extends RefCounted

## The sounds of the player's own combat: the swing, the bonk, and being hurt.
##
## Three distinct shapes, so they can be told apart without looking: a breathy
## sweep, a bright hollow knock, and a low falling tone. The files are generated
## by tools/make_sfx.py. Phase 6 replaces them by dropping new files in place.

const SWING := &"swing"
const BONK := &"bonk"
const HURT := &"hurt"

const _STREAMS: Dictionary = {
	SWING: preload("res://assets/audio/swing.wav"),
	BONK: preload("res://assets/audio/bonk.wav"),
	HURT: preload("res://assets/audio/hurt.wav"),
}
const _VOLUME_DB: Dictionary = {SWING: -14.0, BONK: -5.0, HURT: -6.0}

## Read by tests: how many times each sound has been asked for.
var played: Dictionary = {}
var _players: Dictionary = {}


func build() -> Node:
	var root := Node.new()
	root.name = "Sfx"
	for key: StringName in _STREAMS:
		var p := AudioStreamPlayer.new()
		p.name = String(key).capitalize()
		p.stream = _STREAMS[key]
		p.volume_db = _VOLUME_DB[key]
		root.add_child(p)
		_players[key] = p
		played[key] = 0
	return root


## A little random pitch each time, or ten swings in a row turn into a machine.
func play(key: StringName) -> void:
	var p: AudioStreamPlayer = _players.get(key)
	if p == null:
		return
	played[key] += 1
	# Headless runs have no device to play on, and a sound still going when the
	# engine quits is reported as a leak. Stopping it on the way out is a race
	# with the audio thread, so it is never started.
	if AudioServer.get_driver_name() == "Dummy":
		return
	p.pitch_scale = randf_range(0.93, 1.07)
	p.play()
