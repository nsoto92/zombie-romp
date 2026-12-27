extends TextureRect

## A red surge around the edges of the screen when a heart is lost, and a slow
## pulse there while the last one is at stake.
##
## The hearts readout sits in a corner he is not looking at: he is looking at
## his character. Something full-screen is the only feedback that cannot be
## missed wherever his eyes are.
##
## A VIGNETTE rather than a flat wash, though. A flat red wash over the whole
## screen was certainly unmissable, and it also hid the zombie that had just
## hit him, at exactly the moment he most needs to see where it is. Edges carry
## the alarm; the middle stays clear.

## How hard the surge hits, and how long it takes to fade.
@export var flash_alpha := 0.85
@export var fade_time := 0.55
## The steady pulse once only one heart is left, so danger is ambient rather
## than only announced at the moment of a hit.
@export var warn_alpha := 0.3
@export var warn_period := 1.4

var _flash := 0.0
var _warn := false
var _age := 0.0


## Transparent in the middle, solid at the corners.
static func vignette() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 0.78, 1.0])
	grad.colors = PackedColorArray([
		Color(0.80, 0.05, 0.06, 0.0),
		Color(0.80, 0.05, 0.06, 0.0),
		Color(0.78, 0.04, 0.05, 0.55),
		Color(0.72, 0.02, 0.03, 1.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 256
	tex.height = 256
	return tex


func _ready() -> void:
	# Must never eat a button press meant for the game.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	texture = vignette()
	modulate.a = 0.0
	GameState.took_damage.connect(_on_damage)
	GameState.health_changed.connect(_on_health)
	GameState.player_respawned.connect(func() -> void: _flash = 0.0)
	_on_health(GameState.hearts, GameState.MAX_HEARTS)


func _on_damage(_from: Vector3) -> void:
	_flash = 1.0


func _on_health(current: int, _maximum: int) -> void:
	_warn = current == 1


func _process(delta: float) -> void:
	_age += delta
	_flash = maxf(0.0, _flash - delta / maxf(fade_time, 0.001))
	var a := flash_alpha * _flash
	if _warn:
		# Pulse UNDER the flash rather than instead of it, so a hit that takes
		# him to his last heart still reads as a hit.
		a = maxf(a, warn_alpha * (0.5 + 0.5 * sin(_age * TAU / maxf(warn_period, 0.1))))
	modulate.a = a
