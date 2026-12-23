"""Build a rigged, animated FBX set that stands in for a Mixamo download."""
import bpy, sys, os, math

out_dir = sys.argv[sys.argv.index("--") + 1]

bpy.ops.wm.read_factory_settings(use_empty=True)

# Armature: two bones, roughly humanoid proportions in metres.
arm_data = bpy.data.armatures.new("Skeleton")
arm = bpy.data.objects.new("Armature", arm_data)
bpy.context.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
hips = arm_data.edit_bones.new("mixamorig:Hips")
hips.head = (0, 0, 0.9)
hips.tail = (0, 0, 1.3)
spine = arm_data.edit_bones.new("mixamorig:Spine")
spine.head = (0, 0, 1.3)
spine.tail = (0, 0, 1.7)
spine.parent = hips
bpy.ops.object.mode_set(mode="OBJECT")

# Mesh skinned to it.
bpy.ops.mesh.primitive_cube_add(size=0.8, location=(0, 0, 1.3))
body = bpy.context.active_object
body.name = "Body"
body.select_set(True)
arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
body.select_set(False)
arm.select_set(False)

def make_action(name, amount, travel=0.0, rise=0.0):
    """travel moves the root bone horizontally; rise moves it up.

    Both are needed by the pipeline check: stripping must remove travel and
    must NOT remove rise, and a fixture with neither cannot tell the two apart.
    """
    arm.animation_data_create()
    action = bpy.data.actions.new(name)
    arm.animation_data.action = action
    # Clear the pose first. Without this the FBX export bakes whatever offset
    # the previous clip left behind, so a clip declared travel-free is not.
    for pb in arm.pose.bones:
        pb.location = (0.0, 0.0, 0.0)
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0.0, 0.0, 0.0)
    pb = arm.pose.bones["mixamorig:Spine"]
    for frame, rot in ((1, 0.0), (15, amount), (30, 0.0)):
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (rot, 0, 0)
        pb.keyframe_insert("rotation_euler", frame=frame)
    if travel or rise:
        root = arm.pose.bones["mixamorig:Hips"]
        for frame, factor in ((1, 0.0), (30, 1.0)):
            # This bone points along +Z, so Blender puts its local Y along the
            # bone: local Y is up, local X and Z are horizontal.
            root.location = (travel * factor, rise * factor, 0.0)
            root.keyframe_insert("location", frame=frame)
    return action

bpy.context.view_layer.objects.active = arm

# Rig file: mesh + armature, mimicking a "with skin" download.
make_action("tpose", 0.0)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.fbx(filepath=os.path.join(out_dir, "rig.fbx"),
                         use_selection=True, add_leaf_bones=False, bake_anim=True)

# Animation-only files, mimicking "without skin" downloads.
# clipA travels sideways and rises; clipB only rotates. The check asserts the
# travel is gone from clipA while its rise survives.
for clip, amount, travel, rise in (
        ("clipA", math.radians(35), 1.2, 0.4),
        ("clipB", math.radians(-25), 0.0, 0.0)):
    make_action(clip, amount, travel, rise)
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.fbx(filepath=os.path.join(out_dir, "%s.fbx" % clip),
                             use_selection=True, add_leaf_bones=False, bake_anim=True)

print("FIXTURE_OK", out_dir)
