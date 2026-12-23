# Mixamo download guide

What to download, how to name it, and what happens next.

The converter keys off **file names**, not Mixamo's labels, so you never have to match a clip name exactly.
Grab the closest-looking animation and save it under the name below.

## Download settings

Set these the same way every time.
Getting Format or Skin wrong is the one mistake that costs a re-download.

| Setting | Value | Why |
| --- | --- | --- |
| Format | **FBX Binary (.fbx)** | Blender imports it cleanly. Do not pick "FBX for Unity", which uses different axis conventions. |
| Skin | **With Skin** for the rig file only, **Without Skin** for every animation | The rig carries the mesh once. Animations are skeleton-only so they stay small and share one skeleton. |
| Frames per Second | **30** | 60 doubles the file size with no visible benefit at this scale. |
| Keyframe Reduction | **none** | Reduction introduces foot sliding, which is very visible on a walk cycle. |

### The rig file needs an animation applied

Downloading a character straight from the Characters tab produces **FBX version 6100**, a 2006-era format that Blender refuses outright.
Animation downloads produce 7700, which is fine.

So do not download the bare character.
Open the character, apply **any** animation to it, and download that **With Skin**.
The result is a 7700 file carrying the mesh and skeleton, which is what the rig slot wants.

Godot itself reads 6100 happily, so it is tempting to route the rig through Godot instead.
That was tried and rejected: the round trip renamed every bone from `mixamorig:Hips` to `mixamorig_Hips` and silently dropped a bone, 83 to 82, which would have left the animation curves pointing at bones that no longer existed.

## Player

Pick any humanoid character you both like, then download it **once with skin** as the rig, and each animation **without skin**.

Save into `assets/models/player/`:

| Save as | Search Mixamo for | Notes |
| --- | --- | --- |
| `player_rig.fbx` | your chosen character | **With Skin.** This is the character itself. |
| `idle.fbx` | "Idle" or "Breathing Idle" | Standing still. |
| `walk.fbx` | "Walking" | Must be an in-place loop. |
| `run.fbx` | "Running" | Must be an in-place loop. |
| `jump.fbx` | "Jumping Up" | The rise only, not a full jump arc. |
| `fall.fbx` | "Falling Idle" | Loops while airborne. |
| `attack.fbx` | "Swiping", "Punching" or a hammer swing | Keep it cartoonish, not a weapon kill. |

**The "In Place" checkbox no longer matters.** It used to.
Movement comes from the physics code, so a clip that travels on its own slides against it, and the first batch of downloads had root motion on five clips.
Rather than ask for a re-download, the converter now strips world-horizontal travel from the root bone itself and keeps the vertical rise, so a jump still leaves the ground.
Check or leave the box as you like.

## Zombie

Mixamo has a zombie category with a matching character and clips.

Save into `assets/models/zombie/`:

| Save as | Search Mixamo for | Notes |
| --- | --- | --- |
| `zombie_rig.fbx` | "Zombie" character | **With Skin.** |
| `idle.fbx` | "Zombie Idle" | Used between attacks. |
| `walk.fbx` | "Zombie Walk" | In Place checked. |
| `attack.fbx` | "Zombie Attack" | This becomes the wind-up and strike. Prefer a big, slow, readable swing. |
| `stagger.fbx` | "Zombie Reaction Hit" | Plays when bonked, before the poof. |

Nothing gory.
Skip anything labelled dying, biting or neck-bite.

## What happens after you drop the files in

Nothing automatic.
Tell me they have landed and I run the converter, which merges each rig plus its clips into a single `.glb` whose AnimationPlayer holds every animation under the names above.

Then the `AnimationTree` gets built on top of it and driven from `CharacterAnim.State`, which is already written and tested.

## Why there is no bone-map retargeting

The roadmap originally assumed Godot 4 bone-map retargeting would be needed.
It is not, as long as a character and its animations both come from Mixamo.
Retargeting exists to move animation between *different* skeletons.
Mixamo gives every character the same `mixamorig:` bone naming, so actions transfer by direct assignment and the whole step disappears.

It would come back if you ever mixed a Mixamo animation onto a non-Mixamo character.

## Verifying the pipeline without any of this

`./tools/check_pipeline.sh` builds a synthetic rigged character in Blender, runs it through the real converter, and asserts in Godot that the result imports with a skinned mesh, a skeleton and exactly the clips it named.
It needs no downloads and no login, so it catches Blender or Godot version drift on its own.
