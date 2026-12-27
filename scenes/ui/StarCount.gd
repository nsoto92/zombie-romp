extends Control

## The goal of the area, drawn as one star per thing to find.
##
## Outlines waiting to be filled need no reading and no arithmetic: he can see
## how many he has, how many are left, and that there IS an end. A number would
## ask a six-year-old to subtract.

const RADIUS := 19.0
const GAP := 50.0
## Outer to inner point ratio. Fatter than a true pentagram, to match the kit.
const WAIST := 0.52
const EDGE := Color(0.10, 0.12, 0.22, 0.9)
const EMPTY := Color(1, 1, 1, 0.22)
const POP_TIME := 0.5
## The star in the world finishes its spin before this one fills, so the two
## read as the same star arriving.
const ARRIVE := Star.FLIGHT

## How many are drawn as filled. Lags the real count by the flight.
var shown := 0
var total := 0

var _pops: PackedFloat32Array = []
var _tween: Tween


static func outline(centre: Vector2, radius: float) -> PackedVector2Array:
	var out: PackedVector2Array = []
	for i in 10:
		var r := radius if i % 2 == 0 else radius * WAIST
		out.append(centre + Vector2.UP.rotated(i * TAU / 10.0) * r)
	return out


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameState.area_started.connect(_sync)
	GameState.star_found.connect(_on_found)
	_sync()


func _sync() -> void:
	if _tween != null:
		_tween.kill()
	total = GameState.area_total
	shown = GameState.stars_found()
	_pops.resize(total)
	_pops.fill(0.0)
	queue_redraw()


func _on_found(_id: StringName) -> void:
	# One tween at a time, always finishing at the true count, so finding two
	# in quick succession cannot leave the row one behind.
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_interval(ARRIVE)
	for i in range(shown, GameState.stars_found()):
		_tween.tween_callback(_fill.bind(i))
		_tween.tween_interval(0.12)
	if GameState.area_complete():
		_tween.tween_interval(POP_TIME)
		for i in total:
			_tween.tween_callback(_pop.bind(i))
			_tween.tween_interval(0.09)


func _fill(i: int) -> void:
	shown = i + 1
	_pop(i)


func _pop(i: int) -> void:
	if i < _pops.size():
		_pops[i] = 1.0
		queue_redraw()


func _process(delta: float) -> void:
	for i in _pops.size():
		if _pops[i] > 0.0:
			_pops[i] = maxf(0.0, _pops[i] - delta / POP_TIME)
			queue_redraw()


func _draw() -> void:
	# Right-aligned from the corner this control is anchored to.
	for i in total:
		var at := Vector2(-(total - i - 0.5) * GAP, RADIUS + 14.0)
		var r := RADIUS * (1.0 + 0.7 * sin(_pops[i] * PI) * _pops[i])
		var pts := outline(at, r)
		draw_colored_polygon(pts, Palette.GOAL if i < shown else EMPTY)
		pts.append(pts[0])
		draw_polyline(pts, EDGE, 3.0, true)
