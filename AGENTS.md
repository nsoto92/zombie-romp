# AGENTS.md

Context and working instructions for AI agents in this repository.
Read this before touching anything.
`README.md` holds the design rules and the full roadmap; this file holds the engineering context and the live status.

## What this project is

A third-person 3D action-platformer in the spirit of Super Mario Odyssey, with zombies as the enemy.

- **Audience:** the owner's 6-year-old son. He plays; he does not build.
- **Ship target:** Windows PC with Xbox One controllers.
- **Dev target:** macOS on Apple Silicon, keyboard for convenience only.
- **Players:** single player now, local co-op kept cheap for later.
- **Experience level:** this is the owner's first game project. Prefer clear, conventional solutions over clever ones.

## Design invariants

Do not break these without the owner explicitly asking.
A change that violates one is a bug, not a tradeoff.

1. **No game over and no lost progress.**
   Hearts and checkpoints only.
   Running out of hearts refills them and returns the player to the last checkpoint.
2. **Nothing hurts the player without warning.**
   Enemies stop, telegraph visibly, then strike.
   A committed enemy must not re-aim or keep chasing, so retreating always works.
   `strike_reach` is longer than `attack_range` on purpose: if they were equal, ignoring the tell would be free and the tell would be decoration.
3. **No gore.**
   Enemies burst into particles.
   One swing defeats exactly one enemy: the nearest to the hitbox centre.
   Area-of-effect hits read as a glitch at this age and remove any reason to position yourself.
4. **Controller first.**
   Every action gets both a keyboard and a gamepad binding, always.
5. **Forgiving movement.**
   Coyote time, jump buffering and asymmetric gravity are intentional, not accidents to optimize away.
6. **Readable at a glance.**
   A six-year-old must be able to tell what is dangerous, where to go, and what just happened.

## Conventions

From the owner's global instructions, and they apply here:

- **Never use an em dash.** Use a plain dash `-`.
- **Never add an agent name as commit co-author.**
- **In long markdown, put each full sentence on its own line.** Preserve normal markdown structure; do not wrap several sentences into one physical line.
- **Never hand-edit auto-generated files.** That means `.godot/`, `*.import` and `*.uid`.
- **Weight quality, simplicity, robustness and long-term maintainability over development cost.**
- **Reproduce bugs end to end before fixing them.**
- **Hold a high bar on engineering hygiene.** If you see a failing test, a lint error, or a warning in the output, fix it even if it is not what you were asked to do. The headless check and the game run should both produce zero warnings.

GDScript specifics:

- Indent with **tabs**. Scripts here were written with spaces and converted via `unexpand -t 4`.
- Use typed declarations (`var x: float := ...`, typed params, typed returns).
- Use `&"action_name"` StringName literals for input actions and groups.
- Document non-obvious intent with `##` doc comments, especially anything tuned for the six-year-old.

## Toolchain

| Tool | Version | Path |
| --- | --- | --- |
| Godot | 4.8.stable | `/opt/homebrew/bin/godot` |
| Blender | 5.3.1 | `/opt/homebrew/bin/blender` |
| git-lfs | 3.8.1 | tracks models, textures, audio |

```sh
godot --path .                                                # play
godot -e --path .                                             # editor
godot --headless --path . res://tests/SliceCheck.tscn         # end-to-end check
./tools/run_checks.sh                                         # every headless suite, in parallel
godot --headless --import --path .                            # reimport assets
godot --headless --path . --export-release "Windows Desktop" export/windows/ZombieRomp.exe
```

## Architecture notes

- `autoload/GameState.gd` is the single source of truth for hearts, invulnerability and the checkpoint transform.
  It is autoloaded as `GameState`.
  Gameplay talks to it through signals (`health_changed`, `player_died`, `player_respawned`) rather than polling.
- `scripts/PlayerInput.gd` is the **only** place that should read the `Input` singleton.
  It holds a `device` id; `-1` means keyboard plus any gamepad.
  Local co-op means instancing a second one with a real id from `Input.get_connected_joypads()`.
  If you find `Input.` calls creeping into `Player.gd`, that is a regression.
- `scenes/player/Player.gd` keeps camera yaw on `CameraPivot` and pitch on `SpringArm3D`, separate from `MeshRoot`, which rotates to face travel direction.
  Movement is camera-relative.
- `GameState.request_respawn()` is what gameplay calls; it waits for the iris to close. `respawn()` is the immediate version.
- A level calls `GameState.begin_area(name, total)` and places its own `Star`s, skipping any `has_star()` already knows. `respawn()` must never touch them.
- A new zombie kind is an inherited scene of `Zombie.tscn` with different exports, like `Runner.tscn`. No new script.
- Physics layers: 1 world, 2 player, 3 enemy, 4 hitbox.

## Hard-won gotchas

These cost real time to find. Do not rediscover them.

- **Blender path must be the executable.**
  Godot's `filesystem/import/blender/blender_path` must be `/Applications/Blender.app/Contents/MacOS/Blender`.
  Both `/Applications/Blender.app` and `.../Contents/MacOS` are rejected as invalid.
  It is a per-machine editor setting, so a fresh machine needs it set again.
- **Tests run as a scene, not a `--script` main loop.**
  A custom main loop does not get the project's autoload globals, so `GameState` fails to resolve and every gameplay script fails to compile.
  That is why `tests/SliceCheck.tscn` exists instead of a bare script.
- **An attack hitbox contains more than one enemy more often than you expect.**
  `_swing()` iterating every overlapping body meant a cluster of zombies all burst from one hit.
  The hitbox is a 1.4-radius sphere, so three zombies walking together fit inside it easily, and they do group up because they all path to the same target.
  It picks the nearest body to the hitbox centre now, and `tests/SliceCheck.tscn` spawns a deliberate cluster to guard it.
- **Do not toggle `Area3D.monitoring` to time a hitbox.**
  Overlaps only refresh on the next physics frame, so enabling it at the moment of a swing misses bodies already standing inside.
  `Player._swing()` sweeps `get_overlapping_bodies()` instead.
- **Navigation mesh must agree with the navigation map.**
  `cell_size` and `cell_height` are 0.25 to match the project default map, and `agent_height` is 1.75 so it lands on a whole number of voxels.
  Mismatches produce rasterization warnings.
- **Deleting an imported Blender object does not delete its action.**
  The action is a separate datablock, so an animation-only FBX leaves its action behind after the armature is removed, and the rig FBX brings its own.
  With `export_animation_mode="ACTIONS"` the glTF exporter emits every action that still has a user, which leaked clips named `Armature_001|Armature|tpose` into Godot alongside the real ones and would have made AnimationTree references ambiguous.
  `tools/mixamo_to_gltf.py` purges every action that is not a named clip, and `tests/PipelineCheck.gd` asserts the clip list matches *exactly* rather than merely containing what it wants.
- **Mixamo's bare character download is FBX 6100, which Blender refuses.**
  Animation downloads are 7700. The fix is to apply any animation to the character and download that With Skin.
  Routing the rig through Godot instead was tried and rejected: Godot reads 6100 fine, but the glb round trip renamed `mixamorig:Hips` to `mixamorig_Hips` and dropped a bone, 83 to 82, which would have orphaned every animation curve.
- **Blender 4.4+ moved fcurves out of Action.**
  `action.fcurves` raises `AttributeError` on 5.x; they now live at `action.layers[].strips[].channelbag(slot).fcurves`.
  `fcurves_of()` in the converter handles both.
- **Never pipe Blender straight into grep for your own log prefix.**
  Blender exits 0 even when a script raises, so a grep for `[mixamo]` hides tracebacks completely.
  This swallowed an `AttributeError` and then a use-after-free, both of which looked like "the step just did nothing".
  `tools/check_pipeline.sh` now captures to a log and greps it for `Traceback` before continuing.
- **A Blender Python handle outlives the datablock it points at.**
  Reading `obj.scale` after `bpy.data.objects.remove(obj)` raises `ReferenceError: StructRNA of type Object has been removed`. Capture what you need before deleting.
- **Root motion is stripped by MEASURED world direction, not by axis index or curve magnitude.**
  Bone location curves are in bone-local space, which lines up with no world axis and differs per rig.
  Picking the vertical axis by index, and then from the bone rest matrix, both got it backwards and flattened the bob while leaving the travel.
  Switching to "strip any axis whose span exceeds 30cm" fixed walk and run but erased the jump's 0.42m rise.
  What works is nudging each axis and measuring where the bone lands in the world.
  **Godot's bone position tracks are NOT a valid place to check this**: they are in parent-bone space with the rest transform factored out, and reading them is what misled two of those attempts.
  Verify in Blender world space, as `tools/check_root_motion.py` does.
- **Mixamo needs no bone-map retargeting.**
  Retargeting moves animation between different skeletons; every Mixamo character shares `mixamorig:` bone names, so actions transfer by direct assignment.
  The roadmap originally budgeted this as the hardest step in the pipeline. It only returns if a Mixamo animation is put on a non-Mixamo rig.
- **These Mixamo models face +Z, not the node's -Z. Measure, never assume.**
  Derived from the skeleton: shoulder to shoulder gives the character's right, and `up x right` gives forward.
  `atan2(-d.x, -d.z)` points them exactly backwards. The symmetric placeholder capsule hid this for two phases, and the old test asserted the node's `-Z` aligned with travel, so **the test agreed with the bug instead of the game**.
  `tests/ModelProbe.gd` now derives facing from the rest pose, and both the player and the zombie are checked against it. Use the REST pose: a playing clip moves the arms and skews the shoulder line.
- **Camera yaw and facing yaw map identically, so behind is facing + PI.**
  At yaw t the camera sits at `(sin t, 0, cos t)` from the pivot and the model's forward is `(sin t, 0, cos t)`, both measured.
  `_begin_recenter` used to set them equal, which was only ever correct because the facing was itself half a turn out; the two errors cancelled, so the camera landed right while the character ran backwards. **Fixing either alone breaks the other.**
  The recenter test used to assert only that the camera converged on its own target, which is true under any convention. It now asserts the camera really ends up behind.
- **An airborne pose must not flip on `velocity.y` crossing zero.**
  Zero is exactly the apex, so the fall clip snapped on at the peak and read as giving up mid-jump.
  The player holds the rise for `fall_anim_delay` then crossfades over `fall_anim_blend`, both in seconds so they can be dialled against what the jump looks like.
  The policy lives on the character, not in `CharacterAnim.select`, which stays a pure rule and just takes a `hold_jump` flag.
- **An animation state must last as long as the clip it plays.**
  The player's attack held for 0.22s against a 1.07s clip and was never time-scaled, so the swing cut back to running partway through the wind-up and the hit was never visible.
  The zombie looked correct only because its clip was scaled to its commit cycle from the start. Clips are now scaled to their window on both, and `attack_cooldown` was raised to 0.55 to match the real clip rather than compress it 2.7x.
- **A scripted edit indented with spaces silently does nothing to a tab-indented file.**
  Every script here is run through `unexpand -t 4`, so a Python `str.replace` written with four spaces matches nothing, reports nothing, and leaves the file as it was.
  This cost four separate edits in one session, including one that left `CharacterAnimator.current` never assigned while the transition itself worked, so the behaviour was right and only the field a test read was stale.
  **Replace by line index after matching on `line.strip()`, and `grep` for the new text immediately.** Never trust a scripted edit that printed nothing.
- **Godot 4.8 `add_blend_point` takes `(node, pos, at_index, name)`.**
  Omitting the name is a deprecation warning per point, which buried real output. Check a signature with `ClassDB.class_get_method_list` rather than guessing it.
- **glTF carries no loop flag**, so Godot imports every clip as one-shot and `idle`, `walk`, `run` and `fall` freeze at their last frame.
  `CharacterAnimator.apply_loops()` marks them at load. The `.import` files are auto-generated, so they are not the place to fix this.
- **Do not build an AnimationTree before the clips exist.**
  One configured against missing animations errors on load and has to be rebuilt anyway.
  `scripts/CharacterAnim.gd` holds the state contract as a pure static function instead, so it is testable with no scene and the tree can be driven from it later without touching the selection rule.
- **Animation thresholds and mechanic thresholds must be the same number.**
  `CharacterAnim.RUN_FRACTION` and `Player.long_jump_speed_fraction` both mean "running".
  If they drift apart he sees a run animation on a jump that does not go long, or the reverse, which teaches him the wrong tell.
  `tests/MovementCheck.tscn` asserts they match.
- **A wired Xbox controller is invisible to Godot on macOS.**
  Wired Xbox pads speak XInput and present as USB class 255 / subclass 71 / protocol 208, not HID, and macOS ships no XInput driver, so no `IOHIDDevice` is ever created and SDL finds nothing.
  Verified on a PowerA "Xbox Series X Wired Controller": present in `system_profiler SPUSBDataType`, zero joypads reported by Godot both windowed and headless.
  Only a genuine Xbox Wireless Controller over Bluetooth works natively here. Wired-only pads cannot be paired.
  Run `godot --path . res://tests/PadProbe.tscn` (WINDOWED; headless never polls joypads) before assuming a pad works.
- **Platform heights are a design constraint, not decoration.**
  Max jump apex is `jump_velocity^2 / (2 * gravity_rise)`, currently 1.84 m.
  `StepHigh` was once at 2.5, needing 136% of apex from the ground.
  `tests/MovementCheck.tscn` budgets any single step at 70% of apex and requires consecutive treads to touch exactly: a hole forces a precision jump, an overlap puts an overhang above the lower tread that blocks jumping up.
  Re-run that suite after moving any level geometry, and after changing `jump_velocity` or `gravity_rise`.
- **Scripts are tab-indented, and `unexpand` also converts comment alignment.**
  A string replacement written with spaces will silently fail to match an already-converted file, and Python's `str.replace` reports nothing when it matches nothing.
  This silently dropped two edits in one session, one of them in a code path with no test coverage.
  Match on a short unique substring and replace by line index, or verify with `grep` immediately after every scripted edit.
- **Code that only runs when something is visible needs its own test.**
  `TuningHUD._report()` builds its text only while the overlay is shown, so a reference to a deleted property passed every suite and the headless run, and would only have failed on an F3 press.
  `tests/MovementCheck.tscn` now calls `_report()` directly.
  Note the limit: a GDScript runtime error aborts the test function rather than failing an assertion, so a break there shows up as the suite hanging without printing its summary, not as a clean FAIL.
- **Never let the camera follow the travel heading.**
  Movement is camera-relative, so a camera that rotates toward the direction of travel rotates that direction too and chases itself forever.
  Holding a strafe spun the view at about 144 deg/s with no convergence.
  Gating it on lateral input makes it inert, because the spiralling cases are the only ones it would act on.
  Camera automation here must target a FIXED yaw, captured once, which is what `_begin_recenter()` does.
  Three regression cases in `tests/MovementCheck.tscn` guard this.
- **Test a jump by jumping.**
  The long jump's reach was asserted from a formula that assumed the boost lasted, and passed for five phases.
  In play, air control braked it back to `max_speed` and it covered 4.5m of a 6m pit from every take-off point.
  `_leaping` now carries the boost until landing, which measures 6.7m, and `ExploreCheck` crosses the pit with real input.
- **Do not connect an autoload's signal to the autoload's own method from a scene.**
  Nothing disconnects it when the scene is freed, so the second level load connects it twice.
- **Materials embedded in `Zombie.tscn` can make a headless import or export report a leaked `DummyShader`.**
  Both the dirt's colour and its particle motion did. Building them in code fixed it; found by bisecting, after two wrong guesses.
- **The player's hitbox was BEHIND him for four phases.**
  `AttackArea` sat at local -Z while the model faces +Z, so a zombie in front was missed and one behind was hit.
  The old check placed its victim to suit the hitbox, so it agreed with the bug.
  Anything placed "in front" of a character goes at **+Z under MeshRoot**, and its test must measure front with `ModelProbe.forward()`.
- **Imported Mixamo materials can arrive fully metallic, which renders black.**
  The zombie had `metallic = 1.0` and no metallic map, so it was a silhouette and a colour tint did nothing.
  Making it non-metallic exposes the blood and wounds painted into its texture, so `scripts/zombie_skin.gdshader` does both jobs. Do not swap it for a plain material.
- **`move_and_slide()` outside a physics frame steps by the render delta.**
  A test that calls it by hand must `await get_tree().physics_frame` first, or the distance walked depends on machine load.
- **A sound still playing at exit is reported as a leak**, and calling `stop()` on `tree_exiting` only sometimes helps, because the audio thread needs one more mix to let go.
  `Sfx` counts plays but starts nothing on the headless `Dummy` driver.
- **Godot's own convention is -Z forward, but the characters here do NOT follow it.** See the +Z entry above; this one applies to cameras and `look_at` only.
- **A long jump that lowers the arc can gain no distance.**
  Cutting jump height shortens airtime, which cancels a horizontal speed boost.
  The first attempt gained 5% reach over a normal running jump, making the mechanic pointless.
  Check reach arithmetically when touching these values; `tests/MovementCheck.tscn` asserts at least a 15% gain.
- **Bake navigation from colliders, not meshes.**
  `geometry_parsed_geometry_type = 1`.
  Parsing visual meshes at runtime pulls geometry back off the GPU and stalls rendering.
- **`export_presets.cfg` is tracked on purpose** so a clean clone can build.
  It holds no signing material for a Windows x86_64 export.
  Revisit only if Android signing or a keystore is added.

## Keeping this file current

**Update the status section below in the same change that does the work, not afterwards.**
A status block that lags the code is worse than none, because it gets trusted.

Rules:

- Move an item from Pending to Accomplished only when it is **verified**, not merely written.
  For gameplay that means the headless check passes or the behavior was observed running.
  For anything about feel, that means the six-year-old actually played it.
- When you move an item, say how it was verified in one short clause.
- Keep Accomplished newest-first.
- If you discover a new constraint or a time-wasting trap, add it to **Hard-won gotchas** above in the same change.
- If a roadmap phase in `README.md` finishes, tick its boxes there too and update its Status line.
- Do not delete pending items because they turned out to be hard. Reword them, or move them to **Not doing** in `README.md` with a reason.
- Record dates as absolute (`2026-12-21`), never relative.

---

# Status

Last updated: 2026-12-27

## Accomplished

- **2026-12-27 - Phase 5 built: reasons to explore.**
  Added `Star`, the `StarCount` goal row, star sounds, a perch off the terrace and five placed stars.
  Fixed the long jump, which could not cross the pit it exists for.
  Verified by `tests/ExploreCheck.tscn` (21 assertions, jumps made with real input) and by rendering and looking.

- **2026-12-27 - Phase 4 built: encounters that vary.**
  Fixed the backwards hitbox, reproduced first with real input.
  Added `SwingArc`, `Sfx`, `Runner.tscn`, `ZombieSpawner`, `RespawnIris` and the zombie skin shader.
  Verified by `tests/EncounterCheck.tscn` (44 assertions) and by rendering each effect and looking at it.
  Rendering caught two things the suite could not: the first arc was edge-on to the camera, and the zombies were black.
  Nobody has listened to the sounds in play yet, and he has not played it.

- **2026-12-23 - Fences and trees are solid (reported: the player walked through fences).**
  `Kit.solid_field` pairs with `Kit.tiles`: one `StaticBody3D` carrying one shape per placement, built from the same transforms as the meshes so the two cannot drift apart.
  A railing you can walk through is worse than no railing, because it reads as a barrier and then lies, at the one edge where falling matters.
  Trees are stopped at a 0.34 trunk box rather than the canopy AABB; ground cover stays walk-through on purpose.
  These bodies are added before `bake_navigation_mesh`, so they are navmesh obstacles too and zombies now path around trees.

  **`MultiMesh.get_instance_transform()` reads back as (0,0,0)** once instances are set this way. My first repro asked the visual where its trees were, got the origin, and tested an empty patch of grass - the collision had in fact been working. Ask the COLLIDER where a decoration is, never the MultiMesh.

- **2026-12-23 - Phase 4 begun: losing a heart is now unmistakable.**
  `Impact` gives trauma-based camera shake (amplitude on trauma squared, so hits accumulate instead of restarting an animation) and a hit-stop freeze whose timer ignores `time_scale`, or it would be slowed by the freeze it is timing.
  `GameState.took_damage(from)` is a NEW signal, distinct from `health_changed`, which also fires on healing and respawn; it carries where the blow came from so the player is knocked away from it.
  `DamageVeil` is a vignette, not a flat wash: full-screen red was unmissable and also hid the zombie that had just hit him.
  The zombie's wind-up now washes hazard red, brightening toward the strike, so the tell carries timing.
  New suite `tests/FeelCheck.tscn`, 25 assertions.

- **Fixed corner gaps between kit blocks (`Kit.SNUG`).**
  Blocks are 1.082 across on a 1.0 grid, so neighbours overlap by 0.041 a side, but the chamfer on a block's top edge is deeper than that. The bevels never closed, leaving a V-notch with dirt visible through it wherever four blocks met: across a floor that reads as regular holes.
  Each tile is widened 1.08 in X and Z only, never Y, so surface heights still match the collision boxes. Measured: 1.04 still shows the notch, 1.08 closes it.

- **Verify visual work by rendering it and looking.** Again. The corner gaps, the earlier tuft rash and the over-strong damage wash were all invisible to a passing suite.

- **2026-12-23 - Phase 3 complete: the level is built from the Kenney Platformer Kit.**
  `Kit` loads pieces, draws repeated tiles as one `MultiMeshInstance3D` draw call, and attaches box or convex collision.
  `TestLevel` generates the world in code: a tiled floor with a real pit, a 1.0-rise staircase, a 0.5-rise ramp and a terrace, plus trees, flowers and a railing round the pit with a gate at the crossing.
  Kept at 1:1 scale deliberately; see README for why scaling to Kenney's own character proportions would make every jump marginal.

- **A baked navmesh floats 0.5 above the floor, and `path_desired_distance` must exceed that.**
  `NavigationAgent3D` decides a waypoint is reached by **3D** distance. With both at 0.5 that distance can never close, so zombies freeze on the spot.
  It stayed hidden while the floor was a single box, because every path was two points long and the last one uses `target_desired_distance` instead.
  The moment the floor became several pieces and paths grew intermediate waypoints, zombies began freezing mid-chase.
  `path_height_offset` is NOT the fix: setting it to -0.5 made things far worse (85 of 90 frames stalled). Guarded by a multi-position check in `CombatCheck`.

- **Spawn points must sit on open floor, not on a geometry boundary.**
  All three zombies were left on the lip of the ramp, the face of the terrace and a tread edge after the rebuild.

- **2026-12-23 - Phase 3 readability: the world now reads.**
  `LandingShadow` projects a marker straight down onto whatever is below, because the directional shadow falls to one side and the character covers it at the apex.
  `Daylight` holds the shared lighting in code: sky-sourced ambient so shadowed faces are not black, SSAO so things sit on the floor rather than hover, distance fog, and a sun off to one side so tops and faces separate.
  `Palette` fixes the colour language (gold means go, red means hurt, climbable is always lighter than the floor) and `Beacon` gives the checkpoint a visible ring and beam.
  New suite `tests/WorldCheck.tscn`, 21 assertions, which asserts the RELATIONSHIPS rather than specific colours so themed areas can re-tint.
  **The Kenney kit must be downloaded by hand**: their pages carry `robots: noai` and `tdm-reservation: 1`, and the download endpoint refuses scripted requests. CC0 to use, but not to fetch automatically.

- **Verify lighting work by looking at it, not only by assertion.**
  Render a few angles to PNG with a throwaway scene and read the images back.
  Three real defects were invisible to the test suite and obvious in a screenshot: a mud-brown horizon band at eye level, a beacon beam that read as a grey slab instead of light, and the landing marker being far too faint at height.
  A Decal whose projection box rests its lower face exactly on the ground does not draw at all; it has to straddle the surface.

- **2026-12-23 - Zombies now visibly react to being hit.**
  A connecting swing read as nothing happening, for two reasons. The hit resolved on the button press at frame 0, so the zombie burst before the arm moved; it now lands at `attack_contact` (0.45 of the swing). And `bonk()` hid the mesh instantly, so there was no flinch at all; a struck zombie now reels for `hit_reaction_time` (0.28s) with knockback, a white `material_overlay` wash, and its `stagger` clip, which had been converted but unused since the art landed.
  `CharacterAnimator` gained a HIT branch that reads over everything, including a swing in progress.
  `_physics_process` no longer returns early while `_dying`, which is what made a hit look like a disappearance: nothing was simulated, so the knockback never carried and the clip never played.
  **Test waits for a zombie's death are now derived from the scene.** Adding 0.28s in front of the poof left a hardcoded 0.9s wait 0.02s short, which presents as the level mysteriously not emptying rather than as a timing problem.

- **2026-12-23 - Added a debug zombie respawn, F5 or RB.**
  `TestLevel.respawn_zombies()` captures each zombie's transform at `_ready` and restores that original set, so the three can be fought repeatedly without restarting the game.
  Gated on `OS.is_debug_build()`, so the exported build ignores it.
  It restores the level's OWN spawns, not whatever is alive, which matters because `SliceCheck` adds zombies of its own earlier in the same run.
  Covered including the awkward case: respawning while a bonked zombie is still sitting in the `await` on its poof, which frees it out from under a pending coroutine.

- **2026-12-21 - Windows build.**
  Export templates 4.8.stable installed after verifying the 1.26 GB archive byte count and zip integrity, and that its `version.txt` matched the target directory.
  `export/windows/ZombieRomp.exe` builds as a single self-contained file, confirmed as `PE32+ executable (GUI) x86-64, for MS Windows`.
  `binary_format/embed_pck` was switched to `true` so there is no separate `.pck` to lose or separate from the executable.
  Not yet run on the PC; that needs the owner.
- **2026-12-21 - Published to GitHub.**
  Public repo `nsoto92/zombie-romp`, with `main` protected: a pull request is required to merge, force pushes and deletions are blocked, and the rule applies to admins.
  Verified by attempting a direct push and getting `GH006`.
  Required approvals is 0 because GitHub does not permit approving your own pull request, so this is what lets the owner merge solo.
- **2026-12-21 - Documentation.**
  `README.md` carries the full ten-phase roadmap with explicit done-when conditions and recorded scope boundaries.
  This file carries engineering context and live status.
- **2026-12-21 - `.blend` import pipeline.**
  Verified end to end by generating a cube through the Blender 5.3.1 CLI, importing it, and loading it as a `PackedScene` with its `MeshInstance3D` intact.
  Verification scaffolding was then removed.
- **2026-12-21 - Game runs clean.**
  Launched on Metal 3.2 with the Forward+ renderer on an M1 Pro, zero errors and zero warnings in the session log.
  Godot 4.8 uses native Metal, not MoltenVK.
- **2026-12-21 - Headless end-to-end check.**
  `tests/SliceCheck.tscn`, 9 assertions covering scene load, navmesh bake, zombie pathing, hitbox overlap, enemy removal, heart loss, i-frames, respawn heal and respawn position.
  All passing.
- **2026-12-21 - Vertical slice gameplay.**
  Third-person controller, camera-relative movement, coyote time, jump buffer, variable jump height, orbiting `SpringArm3D` camera, navigating zombies that poof when bonked, three hearts with i-frames, checkpoint respawn, fall recovery, hearts HUD.
- **2026-12-21 - Project scaffold.**
  `project.godot` with Jolt physics, Forward+, d3d12 Windows driver, named physics layers, and a full input map binding keyboard and gamepad for every action.
  git-lfs tracking set up before any asset landed.
- **2026-12-21 - Toolchain.**
  Godot 4.8.stable and Blender 5.3.1 installed via Homebrew, git-lfs 3.8.1 initialized.
  Blender 2.93.5 from 2021 was preserved as `/Applications/Blender-2.93.app` rather than deleted.
- **2026-12-21 - Windows export preset.**
  `export_presets.cfg` validated: Godot resolves the "Windows Desktop" preset and excludes `tests/*`.

## Pending

Ordered by the roadmap in `README.md`.

### Finishing Phase 0

- Run `export/windows/ZombieRomp.exe` on the Windows PC and confirm it launches, renders, and reads an Xbox controller.
  This is the last item in Phase 0 and it needs the owner; it cannot be verified from macOS.
  The build is not committed, because `export/` is correctly gitignored and a 100 MB binary does not belong in git.
  Use a GitHub Release to hand builds over once that becomes routine.

### Phase 1, movement feel, the current priority

The mechanics are built. What remains is tuning, and all of it is blocked on one thing.

- A controller macOS will actually expose to Godot.
  **This blocks every remaining Phase 1 item.**
  The wired PowerA Xbox pad attached to this machine does not qualify; see the gotcha above.
  A genuine Xbox Wireless Controller over Bluetooth is the cheapest unblock.
  A keyboard sends only 0 or 1, so acceleration curves, run thresholds, camera ramp and deadzones cannot be judged from it.
  Every tuning value in `Player.gd` and `PlayerInput.deadzone` is an untested guess.
  Use the tuning overlay (F3, or Back on a gamepad) to read what the stick actually sends rather than guessing again.
- Retune movement, jump, camera and long-jump values against a real stick, then resize the test level's 6-unit gap to match whatever the long jump can really clear.
- Decide whether a six-year-old will reach for LB to recenter at all, or whether the camera needs position-based framing instead. Watch him before building more camera behaviour.
- Verify the 0.2 deadzone against real resting drift.
- Observe him playing and record where he fights the controls.

### Phase 5, reasons to explore, built

- Watch whether he goes looking without being told. That is the done-when.
- The long jump now goes about 50% further than it did. Check it still feels controllable once there is a real stick.

### Phase 4, combat that reads, built

- Watch him play and ask why he lost each heart. That is the done-when, and it needs him.
- Judge by ear and by hand: the three sounds, runner speed, and the spawners' `max_alive`.
- The zombie model has a cleaver stuck in its head. It is geometry, so the skin shader cannot hide it. Decide whether it is funny or too much.

### Phase 2, character and animation, done

Remaining threads, none blocking:

- Nobody has watched the animation play. Measurement says the feet match the ground; eyes have not confirmed it.

### Superseded notes from when Phase 2 was behaviour-only

- **Download rigged characters from Mixamo by hand.** It requires an Adobe sign-in, so an agent cannot fetch them.
  The exact list, settings and file names are in `assets/models/README.md`. The user chose this route over browser automation on 2026-12-22.
- **Blocked: both rig files need re-downloading.** `player_rig.fbx` and `zombie_rig.fbx` are FBX 6100. Apply any animation to the character and download that With Skin to get 7700.
  The ten animation clips already in `assets/models/*/src/` are fine and need nothing.
- Once the rigs land, run `tools/mixamo_to_gltf.py` per character, then confirm the character's world height looks right. Scale has only been verified on skeletons so far, never on a skinned mesh.
- Build the `AnimationTree` state machine and drive it from `CharacterAnim.State`. The selection logic is already written and tested.
- Replace the capsule meshes, and replace the placeholder scale-based wind-up tell with a real animation. Keep the timing.

### Later phases

Phases 6 through 10 are specified in `README.md` and have not been started.
The largest risk to this project is adding content before the movement feels good, which still depends on a controller.
