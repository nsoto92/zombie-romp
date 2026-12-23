"""Assert the converted glb has no world-horizontal root travel left.

Measured in world space on purpose. Bone-local curve axes line up with no
world axis, and Godot's bone position tracks are in parent-bone space with the
rest transform factored out, so neither is a trustworthy place to check this.
Evaluating the pose and watching where the root bone actually lands is.

    blender -b -noaudio --python tools/check_root_motion.py -- <file.glb> <rise_clip>
"""
import sys

import bpy

args = sys.argv[sys.argv.index("--") + 1:]
path, rise_clip = args[0], args[1]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=path)
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
root = next(b.name for b in arm.data.bones if b.parent is None)

failures = []


def drift(action):
    arm.animation_data.action = action
    f0, f1 = (int(round(v)) for v in action.frame_range)
    pts = []
    for f in range(f0, f1 + 1):
        bpy.context.scene.frame_set(f)
        pts.append((arm.matrix_world @ arm.pose.bones[root].head).copy())
    base = pts[0]
    return (max((p - base).xy.length for p in pts),
            max(abs(p.z - base.z) for p in pts))


for action in bpy.data.actions:
    horiz, vert = drift(action)
    ok = horiz < 0.02
    print("  %s  clip '%s' world horizontal drift %.4f m (vertical %.4f m)"
          % ("PASS " if ok else "FAIL ", action.name, horiz, vert))
    if not ok:
        failures.append("%s travels %.3f m" % (action.name, horiz))
    if action.name == rise_clip:
        kept = vert > 0.05
        print("  %s  clip '%s' kept its vertical rise (%.4f m)"
              % ("PASS " if kept else "FAIL ", action.name, vert))
        if not kept:
            failures.append("%s lost its rise" % action.name)

if failures:
    print("\n%d failed: %s" % (len(failures), ", ".join(failures)))
    sys.exit(1)
print("\nRoot motion checks passed.")
