class_name Kit
extends RefCounted

## Loading and placing pieces from the Kenney Platformer Kit (CC0).
##
## The kit ships GLB, which Godot imports natively, so there is no Blender step
## here at all: nothing like the Mixamo pipeline is needed. Each piece is a
## single surface sharing one 512x512 palette texture, so the whole kit is one
## material and batches well.
##
## SCALE. A kit block is 1.00 unit tall and sits on its own origin, and the
## pieces are 1.08 wide on a 1.0 grid: they overlap slightly on purpose, which
## is what hides the seams between them. Place on whole units and let them
## overlap.
##
## The kit is drawn for Kenney's own characters, which are about 0.91 tall, so
## our 1.6m player is nearly twice the height theirs is. Kept at 1:1 anyway: a
## 1.0 block is a comfortable single step against our 1.84m jump apex and two
## blocks is a long jump, which is good platforming. Scaling the kit up to
## match their proportions would make every single jump marginal.
##
## The GLBs reference Textures/colormap.png as an EXTERNAL file rather than
## embedding it, so that file has to stay beside them.

const PATH := "res://assets/models/kit/%s.glb"
## Blocks sit on a 1.0 grid even though they are 1.08 across.
const GRID := 1.0
## Height of one full block, the unit the whole kit is designed around.
const BLOCK := 1.0

## Horizontal overscale applied to every tile.
##
## Blocks are 1.082 across on a 1.0 grid, so neighbours overlap by only 0.041 a
## side. The chamfer along a block's top edge is DEEPER than that, so the
## bevels never close: every join keeps a groove, and wherever four blocks meet
## at a corner there is a V-shaped notch with the dirt texture visible through
## it. Across a whole floor that reads as holes at regular intervals.
##
## Widening each tile buries its chamfer in its neighbour. Measured rather than
## guessed: at 1.04 the corner notch is still clearly there, at 1.08 it is
## gone. Applied in X and Z ONLY, never Y, so surface heights stay exactly
## where the collision boxes say they are.
const SNUG := 1.08


## The basis for a floor or platform tile.
static func tile_basis(quarter_turns := 0) -> Basis:
	return Basis().rotated(Vector3.UP, quarter_turns * PI * 0.5) \
		.scaled(Vector3(SNUG, 1.0, SNUG))

enum Body {
	NONE,	  ## decoration: flowers, signs, anything you walk through
	BOX,	  ## cubes and slabs, by far the most common
	CONVEX,	  ## slopes and ramps, where the real silhouette matters
}

static var _meshes: Dictionary = {}


## The Mesh out of a kit piece, cached. Loading the scene and instancing it for
## every tile would be wasteful; the mesh itself is all that is needed.
static func mesh(piece: String) -> Mesh:
	if _meshes.has(piece):
		return _meshes[piece]
	var path := PATH % piece
	if not ResourceLoader.exists(path):
		push_warning("Kit: no such piece '%s'" % piece)
		return null
	var scene: Node3D = load(path).instantiate()
	var found: Mesh = null
	for m in scene.find_children("*", "MeshInstance3D", true, false):
		found = (m as MeshInstance3D).mesh
		break
	scene.free()
	_meshes[piece] = found
	return found


## A field of one repeated piece as a single draw call.
##
## A 40x40 floor is 1600 tiles; as individual nodes that is 1600 draw calls and
## 1600 nodes to process. As a MultiMesh it is one of each.
static func tiles(piece: String, placements: Array[Transform3D]) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh(piece)
	mm.instance_count = placements.size()
	for i in placements.size():
		mm.set_instance_transform(i, placements[i])
	var node := MultiMeshInstance3D.new()
	node.name = "Tiles_%s" % piece
	node.multimesh = mm
	return node


## One piece, with collision chosen to suit its shape.
##
## Boxes rather than trimesh for anything cube-ish: a concave collider on a
## stack of blocks catches the player on interior seams that are not visible,
## and costs more to test against.
static func solid(piece: String, body := Body.BOX) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = piece
	var m := mesh(piece)
	if m == null:
		return sb

	var mi := MeshInstance3D.new()
	mi.mesh = m
	sb.add_child(mi)

	var shape: Shape3D = null
	match body:
		Body.BOX:
			var box := BoxShape3D.new()
			box.size = m.get_aabb().size
			shape = box
		Body.CONVEX:
			shape = m.create_convex_shape(true, true)
		Body.NONE:
			return sb

	var cs := CollisionShape3D.new()
	cs.shape = shape
	# The mesh sits on its origin; a box shape is measured from its centre.
	cs.position = m.get_aabb().position + m.get_aabb().size * 0.5
	sb.add_child(cs)
	return sb


## Collision for a field of tiles: ONE body carrying one shape per placement.
##
## Paired with tiles() for anything that looks solid. A railing you can walk
## straight through is worse than no railing, because it reads as a barrier and
## then lies about it. One body rather than one per piece keeps the node count
## down; shapes built from the same placements as the meshes means the two
## cannot drift apart.
##
## `shape_size` overrides the mesh bounds, for pieces whose silhouette is not
## what should block you: a tree should stop you at its trunk, not at the full
## width of its canopy.
static func solid_field(piece: String, placements: Array[Transform3D],
		shape_size := Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Solid_%s" % piece
	body.collision_layer = 1
	body.collision_mask = 0
	var m := mesh(piece)
	if m == null:
		return body

	var bounds := m.get_aabb()
	var size := shape_size if shape_size != Vector3.ZERO else bounds.size
	var box := BoxShape3D.new()
	box.size = size
	# Sits on its own origin like every kit piece, so the box centre is half a
	# height up, not at the feet.
	var lift := Vector3(0.0, size.y * 0.5, 0.0)

	for at in placements:
		var cs := CollisionShape3D.new()
		cs.shape = box
		# Orthonormalised: a scaled collision shape is a Godot warning and a
		# source of subtle physics error, and tiles carry the SNUG overscale.
		var basis := at.basis.orthonormalized()
		cs.transform = Transform3D(basis, at.origin + lift)
		body.add_child(cs)
	return body


## Decoration with no collision at all.
static func prop(piece: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = piece
	mi.mesh = mesh(piece)
	return mi
