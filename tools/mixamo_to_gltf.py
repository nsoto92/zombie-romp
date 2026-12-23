"""Merge a Mixamo rig plus its animation-only FBX files into one GLB.

Run through Blender, never bare:

    blender -b -noaudio --python tools/mixamo_to_gltf.py -- \
        --rig assets/models/player/player_rig.fbx \
        --out assets/models/player/player.glb \
        --anim idle=assets/models/player/idle.fbx \
        --anim walk=assets/models/player/walk.fbx

Why one GLB with many animations: Godot then imports a single scene whose
AnimationPlayer holds every clip, which is what an AnimationTree needs. A glb
per clip would leave the animations in separate scenes and need stitching back
together in Godot.

No bone-map retargeting is involved. Retargeting is only needed when a rig and
its animations come from DIFFERENT skeletons. A Mixamo character downloaded
with its own Mixamo animations shares one skeleton and identical bone names, so
actions transfer by direct assignment.
"""

import argparse
import os
import sys

import bpy


def log(msg):
    print("[mixamo] %s" % msg)


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--rig", required=True, help="FBX downloaded WITH skin")
    p.add_argument("--out", required=True, help="GLB to write")
    p.add_argument("--anim", action="append", default=[],
                   help="name=path.fbx, FBX downloaded WITHOUT skin. Repeatable.")
    return p.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for block in (bpy.data.actions, bpy.data.armatures, bpy.data.meshes, bpy.data.objects):
        for item in list(block):
            block.remove(item)


def import_fbx(path):
    """Import and return the objects it added."""
    if not os.path.isfile(path):
        raise SystemExit("[mixamo] missing file: %s" % path)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=path, automatic_bone_orientation=True)
    return [o for o in bpy.data.objects if o not in before]


def find_armature(objects):
    for o in objects:
        if o.type == "ARMATURE":
            return o
    raise SystemExit("[mixamo] no armature in import; was this downloaded with a skeleton?")


def normalize_scale(armature):
    """Mixamo FBX is authored in centimetres, so it arrives about 100x too big.

    Measured rather than assumed: a rig that is already in metres must not be
    shrunk. Anything over 10 units tall is centimetres by any reasonable
    reading of a humanoid character.
    """
    height = max(armature.dimensions)
    if height > 10.0:
        log("armature is %.1f units tall, treating as centimetres and scaling by 0.01" % height)
        armature.scale = (0.01, 0.01, 0.01)
        bpy.context.view_layer.objects.active = armature
        armature.select_set(True)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        armature.select_set(False)
    else:
        log("armature is %.2f units tall, leaving scale alone" % height)


def take_action(objects):
    """Pull the single action off an imported animation-only FBX."""
    for o in objects:
        if o.type == "ARMATURE" and o.animation_data and o.animation_data.action:
            return o.animation_data.action
    return None


def delete(objects):
    for o in objects:
        if o.name in bpy.data.objects:
            bpy.data.objects.remove(bpy.data.objects[o.name], do_unlink=True)


def main():
    args = parse_args()
    clear_scene()

    log("rig: %s" % args.rig)
    rig_objects = import_fbx(args.rig)
    armature = find_armature(rig_objects)
    normalize_scale(armature)

    if armature.animation_data is None:
        armature.animation_data_create()

    kept = []
    for spec in args.anim:
        if "=" not in spec:
            raise SystemExit("[mixamo] --anim wants name=path, got %r" % spec)
        name, path = spec.split("=", 1)
        name = name.strip()
        added = import_fbx(path)
        action = take_action(added)
        if action is None:
            raise SystemExit("[mixamo] no animation found in %s" % path)
        action.name = name
        # Fake users keep an action alive with nothing pointing at it, which is
        # what lets the glTF exporter emit every clip rather than only the one
        # currently assigned.
        action.use_fake_user = True
        kept.append(action)
        delete(added)
        log("clip '%s' from %s" % (name, os.path.basename(path)))

    # Purge every action that is not a clip we named.
    #
    # Deleting an imported armature does NOT remove its action datablock, and
    # the rig FBX arrives carrying its own animation too. Since
    # export_animation_mode="ACTIONS" emits every action that still has a user,
    # skipping this leaves Godot with junk clips like
    # "Armature_001|Armature|tpose" alongside the real ones, which makes
    # AnimationTree references ambiguous.
    keep_names = {a.name for a in kept}
    for action in list(bpy.data.actions):
        if action.name not in keep_names:
            log("dropping stray action '%s'" % action.name)
            action.use_fake_user = False
            bpy.data.actions.remove(action)

    if kept:
        armature.animation_data.action = kept[0]

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=args.out,
        export_format="GLB",
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_apply=True,
    )
    log("wrote %s with %d clip(s): %s" % (args.out, len(kept), ", ".join(a.name for a in kept)))


main()
