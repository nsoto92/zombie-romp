class_name Sfx
extends RefCounted

## The sounds of what the player does: the swing, the bonk, being hurt, and
## finding a star.
##
## Distinct shapes, so they can be told apart without looking: a breathy
## sweep, a bright hollow knock, a low falling tone, and bells for anything good. The files are generated
## by tools/make_sfx.py. Phase 6 replaces them by dropping new files in place.

const SWING := &"swing"
const BONK := &"bonk"
const HURT := &"hurt"
const STAR := &"star"
const FANFARE := &"fanfare"

const _STREAMS: Dictionary = {
	SWING: preload("res://assets/audio/swing.wav"),
	BONK: preload("res://assets/audio/bonk.wav"),
	HURT: preload("res://assets/audio/hurt.wav"),
	STAR: preload("res://assets/audio/star.wav"),
	FANFARE: preload("res://assets/audio/fanfare.wav"),
}
const _VOLUME_DB: Dictionary = {SWING: -14.0, BONK: -5.0, HURT: -6.0,
	STAR: -6.0, FANFARE: -5.0}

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
## Pass a pitch for anything musical, which must not be detuned.
func play(key: StringName, pitch := 0.0) -> void:
	var p: AudioStreamPlayer = _players.get(key)
	if p == null:
		return
	played[key] += 1
	# Headless runs have no device to play on, and a sound still going when the
	# engine quits is reported as a leak. Stopping it on the way out is a race
	# with the audio thread, so it is never started.
	if AudioServer.get_driver_name() == "Dummy":
		return
	p.pitch_scale = pitch if pitch > 0.0 else randf_range(0.93, 1.07)
	p.play()
