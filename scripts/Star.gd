class_name Star
extends Area3D

## The one thing worth finding. A handful per area, each somewhere he only gets
## to by wondering what is over there.
##
## Gold, because gold already means go here everywhere else. No beam like the
## checkpoint has: a star that can be seen from everywhere rewards walking, not
## looking.

signal collected

## Unique within its area, and stable: it is how a found star is remembered.
@export var id: StringName

## The kit's star is 0.36 across, made for characters half his size.
const SIZE := 2.3
## Generous. Brushing past a star must count, or a good jump feels cheated.
const REACH := 0.8
const SPIN := 1.8
const BOB := 0.12
const FLIGHT := 0.45

var taken := false
var visual := MeshInstance3D.new()

var _age := 0.0


static func create(star_id: StringName, at: Vector3) -> Star:
	var s := Star.new()
	s.id = star_id
	s.name = "Star_%s" % star_id
	s.position = at
	return s


func _ready() -> void:
	add_to_group(&"stars")
	collision_layer = 0
	collision_mask = 2
	var ball := SphereShape3D.new()
	ball.radius = REACH
	var cs := CollisionShape3D.new()
	cs.shape = ball
	add_child(cs)

	visual.mesh = Kit.mesh("star")
	visual.material_override = Palette.goal()
	visual.scale = Vector3.ONE * SIZE
	add_child(visual)
	_pose()
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	if taken:
		return
	_age += delta
	_pose()


func _pose() -> void:
	visual.rotation.y = _age * SPIN
	# Kit pieces stand on their origin; this one floats around its middle.
	visual.position.y = -0.18 * SIZE + sin(_age * 2.2) * BOB


func _on_body_entered(body: Node3D) -> void:
	if taken or not body.is_in_group(&"player"):
		return
	taken = true
	# Counted at once, before any celebration, so nothing that happens to him
	# during the animation can cost him the star.
	GameState.collect_star(id)
	collected.emit()
	add_child(_burst(90 if GameState.area_complete() else 30))
	var t := create_tween().set_parallel()
	t.tween_property(visual, ^"position:y", visual.position.y + 1.6, FLIGHT) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(visual, ^"rotation:y", visual.rotation.y + TAU * 2.0, FLIGHT)
	t.chain().tween_property(visual, ^"scale", Vector3.ONE * 0.01, 0.18)
	t.chain().tween_interval(1.2)
	t.chain().tween_callback(queue_free)


static func _burst(count: int) -> GPUParticles3D:
	var how := ParticleProcessMaterial.new()
	how.direction = Vector3.UP
	how.spread = 75.0
	how.initial_velocity_min = 2.5
	how.initial_velocity_max = 5.5
	how.gravity = Vector3(0, -7, 0)
	how.angular_velocity_min = -360.0
	how.angular_velocity_max = 360.0
	how.scale_min = 0.3
	how.scale_max = 0.7
	var p := GPUParticles3D.new()
	p.name = "Burst"
	p.process_material = how
	p.draw_pass_1 = Kit.mesh("star")
	p.material_override = Palette.goal()
	p.amount = count
	p.lifetime = 1.1
	p.one_shot = true
	p.explosiveness = 1.0
	p.emitting = true
	return p
