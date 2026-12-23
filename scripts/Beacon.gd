class_name Beacon
extends RefCounted

## The visible part of a checkpoint.
##
## The checkpoint used to be a bare Area3D with no mesh at all: the one thing
## in the level that IS "where you are meant to go" was invisible, which is
## exactly the gap Phase 3 is meant to close. A ring marks the spot on the
## ground and a tall beam carries it across the level, so it can be seen from
## anywhere and aimed at.

const BEAM_HEIGHT := 9.0
## Gold while it is still something to go to, calm green once it is yours.
const WAITING := Palette.GOAL
const CLAIMED := Color(0.35, 0.85, 0.42)

var ring: MeshInstance3D
var beam: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _beam_mat: StandardMaterial3D


static func _glow(c: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	# Additive glow reads as light, and light does not cast shadows.
	m.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Faded out along its height. A cylinder at constant alpha ends in a hard
	# rectangular edge and reads as a grey slab of geometry rather than light.
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	grad.colors = PackedColorArray([
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 1.0)])
	var ramp := GradientTexture2D.new()
	ramp.gradient = grad
	ramp.fill = GradientTexture2D.FILL_LINEAR
	ramp.fill_from = Vector2(0.0, 0.0)   # v runs top to bottom on a cylinder
	ramp.fill_to = Vector2(0.0, 1.0)
	ramp.width = 8
	ramp.height = 64
	m.albedo_texture = ramp
	return m


func build() -> Node3D:
	var root := Node3D.new()
	root.name = "Beacon"

	var torus := TorusMesh.new()
	torus.inner_radius = 1.1
	torus.outer_radius = 1.45
	ring = MeshInstance3D.new()
	ring.mesh = torus
	ring.position = Vector3(0, 0.06, 0)
	_ring_mat = Palette.goal()
	ring.material_override = _ring_mat
	root.add_child(ring)

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.30
	cyl.bottom_radius = 0.62
	cyl.height = BEAM_HEIGHT
	beam = MeshInstance3D.new()
	beam.mesh = cyl
	beam.position = Vector3(0, BEAM_HEIGHT * 0.5, 0)
	_beam_mat = _glow(WAITING, 0.55)
	beam.material_override = _beam_mat
	# The beam must never darken the level or block its own ring.
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	return root


## Gentle breathing while it is still a target, so the eye is drawn to it.
## Stops once claimed: a thing that keeps flashing after you have taken it
## reads as something you still have to do.
func pulse(seconds: float) -> void:
	if _beam_mat == null:
		return
	var t := 0.55 + 0.18 * sin(seconds * 2.4)
	_beam_mat.albedo_color.a = t


func set_claimed(claimed: bool) -> void:
	if _ring_mat == null or _beam_mat == null:
		return
	var c := CLAIMED if claimed else WAITING
	_ring_mat.albedo_color = c
	_ring_mat.emission = c
	_beam_mat.albedo_color = Color(c.r, c.g, c.b, 0.3 if claimed else 0.55)
