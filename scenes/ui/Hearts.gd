extends Label

## Placeholder hearts readout. Swap the text for sprites once the CC0 art
## pack lands; the GameState signal contract does not change.


func _ready() -> void:
	GameState.health_changed.connect(_render)
	_render(GameState.hearts, GameState.MAX_HEARTS)


func _render(current: int, maximum: int) -> void:
	text = "♥ ".repeat(current) + "♡ ".repeat(maxi(0, maximum - current))
