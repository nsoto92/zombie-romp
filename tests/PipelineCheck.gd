extends Node
## Verifies the Mixamo asset pipeline landed a usable scene in Godot.
##
## Not part of the normal suites: it needs Blender and a generated fixture,
## so it is driven by tools/check_pipeline.sh rather than run on its own.

const GLB := "res://assets/models/_pipecheck/test.glb"
const WANT := ["idle", "walk"]

var failures: PackedStringArray = []


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("	 PASS  ", label)
	else:
		failures.append(label)
		print("	 FAIL  ", label, "	 ", detail)


func _ready() -> void:
	print("Asset pipeline check")
	var res := load(GLB)
	_check("converted glb loads in Godot", res != null, GLB)
	if res == null:
		get_tree().quit(1)
		return

	var root: Node = res.instantiate()
	add_child(root)

	var ap: AnimationPlayer = null
	var sk: Skeleton3D = null
	var mesh: MeshInstance3D = null
	for n in root.find_children("*", "", true):
		if n is AnimationPlayer:
			ap = n
		elif n is Skeleton3D:
			sk = n
		elif n is MeshInstance3D:
			mesh = n

	_check("scene has an AnimationPlayer", ap != null)
	_check("scene has a Skeleton3D", sk != null)
	_check("skeleton has bones", sk != null and sk.get_bone_count() > 0,
		"bones=%d" % (sk.get_bone_count() if sk else -1))
	_check("skin survived the conversion", mesh != null)

	if ap != null:
		var got := ap.get_animation_list()
		# Exact match matters. Stray actions from the FBX imports used to leak
		# through as clips like "Armature_001|Armature|tpose", which would make
		# AnimationTree references ambiguous.
		var got_sorted: Array = Array(got)
		got_sorted.sort()
		_check("exactly the named clips are present, with no strays",
			got_sorted == WANT, "got %s want %s" % [str(got_sorted), str(WANT)])
		for clip in WANT:
			_check("clip '%s' has a non-zero length" % clip,
				ap.has_animation(clip) and ap.get_animation(clip).length > 0.0)

	root.queue_free()
	print("")
	if failures.is_empty():
		print("All checks passed.")
		get_tree().quit(0)
	else:
		print("%d failed: %s" % [failures.size(), ", ".join(failures)])
		get_tree().quit(1)
