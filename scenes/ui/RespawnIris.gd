extends ColorRect

## A soft circle that closes over the world and opens again at the checkpoint.
##
## Losing the last heart used to teleport him within the same frame: the zombie
## that hit him, and the place he was standing, simply ceased to exist. The iris
## gives him the moment to see what happened, and says "somewhere else now"
## rather than "you lost". No words and no red, because nothing bad has happened.

const NIGHT := Color(0.07, 0.09, 0.17)
## Time to see the blow land before anything starts to close.
const HOLD := 0.2
const CLOSE := 0.5
const OPEN := 0.55

const _SHADER := "
shader_type canvas_item;
uniform float radius = 1.0;
uniform float aspect = 1.777;
void fragment() {
	vec2 p = (UV - vec2(0.5)) * vec2(aspect, 1.0);
	float corner = length(vec2(aspect, 1.0) * 0.5);
	float edge = radius * (corner + 0.06);
	COLOR.a = radius <= 0.0 ? 1.0 : smoothstep(edge - 0.06, edge, length(p));
}
"

## 1 fully open, 0 fully closed.
var openness := 1.0
var _tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = NIGHT
	var shader := Shader.new()
	shader.code = _SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	material = mat
	GameState.respawn_started.connect(_close)
	GameState.player_respawned.connect(_open)
	_apply(1.0)


func _close() -> void:
	_restart()
	_tween.tween_interval(HOLD)
	_tween.tween_method(_apply, openness, 0.0, CLOSE).set_trans(Tween.TRANS_SINE)


func _open() -> void:
	_restart()
	_tween.tween_method(_apply, openness, 1.0, OPEN).set_trans(Tween.TRANS_SINE)


func _restart() -> void:
	if _tween != null:
		_tween.kill()
	_tween = create_tween()


func _apply(value: float) -> void:
	openness = value
	visible = value < 0.999
	var mat: ShaderMaterial = material
	mat.set_shader_parameter(&"radius", value)
	mat.set_shader_parameter(&"aspect", size.x / maxf(size.y, 1.0))
