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
import json
import os
import sys

import bpy
import mathutils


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


def report_scale(armature):
    """Log the scale situation without touching it.

    An earlier version guessed from armature.dimensions and would have shrunk
    anything over 10 units. That reads the WRONG number: Blender's FBX importer
    puts the centimetre correction on the armature object scale (0.01), so
    dimensions already reports metres while the underlying curve data is still
    in centimetres. The heuristic therefore never fired on real Mixamo input
    and would only ever have misfired.

    Leaving it alone is correct. glTF export writes the object scale as a node
    transform and Godot honours it, so the character arrives at the right size.
    Applying the scale here would instead desynchronise the action's location
    curves, which stay in the old units.
    """
    log("armature object scale %s, world size %s"
        % (tuple(round(v, 4) for v in armature.scale),
           tuple(round(v, 3) for v in armature.dimensions)))


def fcurves_of(obj, action):
    """Every fcurve of an action, across Blender API generations.

    Blender 4.4 moved fcurves out of Action and into
    action.layers[].strips[].channelbag(slot). Touching action.fcurves on 5.x
    raises AttributeError, so anything reaching into curve data has to go
    through here.
    """
    if hasattr(action, "fcurves"):
        return list(action.fcurves)
    out = []
    slot = getattr(obj.animation_data, "action_slot", None)
    for layer in action.layers:
        for strip in layer.strips:
            cb = strip.channelbag(slot) if slot is not None else None
            if cb is not None:
                out.extend(cb.fcurves)
    return out


def root_bone_name(armature):
    """The bone with no parent, which is the one carrying any root motion."""
    for bone in armature.data.bones:
        if bone.parent is None:
            return bone.name
    return None


def horizontal_axes(armature, root):
    """Which local axes of the root bone move the character horizontally.

    Measured by perturbation rather than reasoned from conventions. Bone
    location curves live in bone-local space, which lines up with no world axis
    and differs per rig; two earlier attempts, one by hard-coded index and one
    from the bone rest matrix, both got it backwards. Nudging each axis and
    watching where the bone actually lands in the world cannot be wrong in the
    same way, because it measures the thing that matters.

    Returns the axes whose motion is mostly horizontal, which are the ones
    carrying travel. The remaining axis is the character's rise and must
    survive, or a jump animation stops leaving the ground.
    """
    # Detach the action first. With one assigned, the depsgraph re-evaluates
    # pose.bones[root].location straight back to its keyframed value on every
    # view_layer.update(), so each nudge below measures exactly zero and the
    # function reports that nothing is horizontal. That failed silently: the
    # clip converted fine and simply kept all of its root motion.
    anim = armature.animation_data
    restore_action = anim.action if anim else None
    if anim:
        anim.action = None

    pb = armature.pose.bones[root]
    saved = pb.location.copy()
    pb.location = (0.0, 0.0, 0.0)
    bpy.context.view_layer.update()
    origin = (armature.matrix_world @ pb.head).copy()

    out = []
    for axis in range(3):
        pb.location = (0.0, 0.0, 0.0)
        pb.location[axis] = 1.0
        bpy.context.view_layer.update()
        delta = (armature.matrix_world @ pb.head) - origin
        if delta.xy.length > abs(delta.z):      # Blender is Z-up
            out.append(axis)

    pb.location = saved
    if anim:
        anim.action = restore_action
    bpy.context.view_layer.update()
    return out


def strip_root_motion(obj, action, root, axes):
    """Flatten world-horizontal travel out of the root bone, keeping its rise.

    Mixamo's "In Place" checkbox does this at download time and is easy to miss
    on even one clip. Doing it here means the checkbox stops mattering: a clip
    that travels slides against physics-driven movement, because the character
    is moved by code, not by the animation.

    Only horizontal axes are touched. Flattening everything over a size
    threshold looked simpler and fixed walk and run, but it also erased the
    0.42m rise out of the jump, because a jump's vertical travel is genuinely
    large. Vertical motion is the animation doing its job and is left alone.
    """
    moved = 0.0
    for fc in fcurves_of(obj, action):
        if not fc.data_path.endswith(".location") or root not in fc.data_path:
            continue
        if fc.array_index not in axes:
            continue
        values = [kp.co[1] for kp in fc.keyframe_points]
        if not values:
            continue
        moved = max(moved, max(values) - min(values))
        for kp in fc.keyframe_points:
            kp.co[1] = values[0]
            kp.handle_left[1] = values[0]
            kp.handle_right[1] = values[0]
    return moved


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
    report_scale(armature)

    if armature.animation_data is None:
        armature.animation_data_create()

    kept = []
    stride = {}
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

        source = next(o for o in added if o.type == "ARMATURE")
        root = root_bone_name(source)
        travel = 0.0
        if root:
            source.animation_data.action = action
            axes = horizontal_axes(source, root)
            curves = [fc.array_index for fc in fcurves_of(source, action)
                      if fc.data_path.endswith(".location") and root in fc.data_path]
            log("  root='%s' horizontal_axes=%s root_location_curves=%s"
                % (root, axes, sorted(curves)))
            travel = strip_root_motion(source, action, root, axes)

        # Read the scale BEFORE deleting the object. Touching it afterwards
        # raises "StructRNA of type Object has been removed", because the
        # Python handle outlives the datablock it points at.
        unit = abs(source.scale[0]) or 1.0

        frames = action.frame_range[1] - action.frame_range[0]
        seconds = frames / bpy.context.scene.render.fps if frames else 0.0
        kept.append(action)
        delete(added)
        travel_world = travel * unit
        # The stride we just removed IS the clip's natural ground speed, which
        # is what a playback rate has to match for the legs not to skate. It is
        # only knowable here, so it is written out rather than guessed later.
        stride[name] = {
            "seconds": round(seconds, 4),
            "travel_m": round(travel_world, 4),
            "speed_mps": round(travel_world / seconds, 4) if seconds > 0.0 else 0.0,
        }
        if travel_world > 0.01:
            log("clip '%s' from %s, stripped %.2fm of root motion"
                % (name, os.path.basename(path), travel_world))
        else:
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

    sidecar = os.path.splitext(args.out)[0] + ".stride.json"
    with open(sidecar, "w") as fh:
        json.dump(stride, fh, indent=2, sort_keys=True)
        fh.write("\n")
    log("wrote %s" % sidecar)
    for name in sorted(stride):
        d = stride[name]
        if d["speed_mps"] > 0.05:
            log("  %-8s %.2fs, %.2fm stride, natural %.2f m/s"
                % (name, d["seconds"], d["travel_m"], d["speed_mps"]))


main()
