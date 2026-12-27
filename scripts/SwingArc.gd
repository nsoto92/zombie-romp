class_name SwingArc
extends RefCounted

## The visible sweep of the player's swing.
##
## The hitbox is an invisible sphere, so a miss gave him nothing to learn from:
## no way to see that he was a step too far away. The arc draws the ground the
## swing really covers, at the moment it covers it.
##
## It must stay HONEST. OUTER and HALF_ANGLE are bounded by the hitbox in
## Player.tscn, and tests/EncounterCheck.tscn fails if the drawing ever promises
## reach the hitbox does not have.
##
## White on purpose. Red means this will hurt you and gold means go here, so
## neither may be spent on his own swing. See Palette.

const INNER := 0.95
const OUTER := 2.0
const HALF_ANGLE := deg_to_rad(55.0)
## Rises outward like a shallow bowl. Flat, it was edge-on to a camera sitting
## behind and only a little above him, and showed as a thin sliver.
const INNER_HEIGHT := 0.55
const OUTER_HEIGHT := 1.35
const SEGMENTS := 28

## The sweep, as fractions of the whole swing either side of contact. The
## leading edge crosses dead ahead exactly at contact.
const LEAD := 0.13
const FADE := 0.22

const _SHADER := "
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform float head = 0.0;
uniform float strength = 0.0;

void fragment() {
	float behind = head - UV.x;
	float trail = behind < 0.0 ? 0.0 : pow(clamp(1.0 - behind / 0.95, 0.0, 1.0), 1.3);
	float rim = smoothstep(0.0, 0.75, UV.y) * (1.0 - smoothstep(0.93, 1.0, UV.y));
	ALBEDO = vec3(1.0);
	ALPHA = trail * rim * strength;
}
"

var node: MeshInstance3D
var _mat: ShaderMaterial


## Where the leading edge is (0 to 1 across the arc) and how opaque the arc is,
## for a swing `progress` of the way through. Pure, so it is testable.
static func sample(progress: float, contact: float) -> Vector2:
	var head := clampf((progress - (contact - LEAD)) / (LEAD * 2.0), 0.0, 1.0)
	if progress < contact - LEAD:
		return Vector2.ZERO
	var gone := clampf((progress - (contact + LEAD)) / FADE, 0.0, 1.0)
	return Vector2(head, 1.0 - gone)


## A point on the outer edge in the character's own space, +Z forward, which is
## the way these models face. `across` runs 0 to 1.
static func edge(across: float, radius := OUTER, height := OUTER_HEIGHT) -> Vector3:
	var a := lerpf(-HALF_ANGLE, HALF_ANGLE, across)
	return Vector3(sin(a) * radius, height, cos(a) * radius)


## Add under MeshRoot, so the arc turns with the character.
func build() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in SEGMENTS + 1:
		var t := float(i) / SEGMENTS
		st.set_uv(Vector2(t, 0.0))
		st.add_vertex(edge(t, INNER, INNER_HEIGHT))
		st.set_uv(Vector2(t, 1.0))
		st.add_vertex(edge(t))

	var shader := Shader.new()
	shader.code = _SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = shader

	node = MeshInstance3D.new()
	node.name = "SwingArc"
	node.mesh = st.commit()
	node.material_override = _mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = false
	return node


func update(progress: float, contact: float) -> void:
	if node == null:
		return
	var s := sample(progress, contact)
	node.visible = s.y > 0.001
	_mat.set_shader_parameter(&"head", s.x)
	_mat.set_shader_parameter(&"strength", s.y * 0.9)
