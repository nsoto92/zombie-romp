# Zombie Romp

A third-person 3D action-platformer in the spirit of Super Mario Odyssey: themed areas, expressive movement, exploration, with zombies as the enemy.

Built for a 6-year-old to play.
Ships to **Windows PC with Xbox controllers**; developed and tested on macOS.

Working name - rename freely, ideally let him name it.

## Design rules

These are deliberate and should survive refactors.
If a change breaks one of these, the change is wrong, not the rule.

- **No game over and no lost progress.**
  Three hearts, brief invulnerability after a hit, and running out returns the player to the last checkpoint with hearts refilled.
  Nothing else is lost.
  Losing progress is the fastest way to end a play session in tears.
- **No gore.**
  Bonked zombies burst into particles and vanish.
- **Nothing hurts him without warning.**
  Enemies stop, visibly telegraph, and only then strike.
  A committed enemy cannot re-aim, so backing away always works: the escape must be reliable, not skilful.
- **One swing defeats one zombie.**
  Hitting a whole cluster at once reads as a glitch rather than a hit, and removes any reason to position yourself.
  The nearest target to the hitbox centre is the one that takes it.
- **Controller first.**
  Every action is bound to both keyboard and gamepad from the start.
  Keyboard exists for development convenience, not as the real control scheme.
- **Forgiving movement.**
  Coyote time, jump buffering and a faster fall than rise are all tuned generously on purpose.
- **Readable at a glance.**
  A six-year-old should always be able to tell what is dangerous, where to go, and what just happened to them.

## Toolchain

Verified working as of 2026-12-23:

| Tool | Version | Notes |
| --- | --- | --- |
| Godot | 4.8.stable | `brew install --cask godot`, CLI at `/opt/homebrew/bin/godot` |
| Blender | 5.3.1 | `brew install --cask blender`, CLI at `/opt/homebrew/bin/blender` |
| git-lfs | 3.8.1 | Tracks models, textures and audio. See `.gitattributes`. |

Renders on Metal 3.2 with the Forward+ renderer on an M1 Pro.
Godot 4.8 uses native Metal rather than MoltenVK, so Apple Silicon gets the full renderer and not a fallback.

### Blender `.blend` import gotcha

Godot's editor setting `filesystem/import/blender/blender_path` must point at the **executable itself**, not its directory:

```
/Applications/Blender.app/Contents/MacOS/Blender
```

Both `/Applications/Blender.app` and `/Applications/Blender.app/Contents/MacOS` are rejected as invalid.
This is a per-machine editor setting, not project state, so every new machine needs it set again.
With it set, `.blend` files import directly through glTF with no manual export step.

## Commands

```sh
# Play it
godot --path .

# Open the editor
godot -e --path .

# Every headless suite at once, about 20 seconds
./tools/run_checks.sh

# Or one at a time (each exits non-zero on failure)
godot --headless --path . res://tests/SliceCheck.tscn      # slice regression, 14 assertions
godot --headless --path . res://tests/MovementCheck.tscn   # movement, geometry, anim states, 62 assertions
godot --headless --path . res://tests/CombatCheck.tscn     # zombie attack cycle, 19 assertions
godot --headless --path . res://tests/WorldCheck.tscn      # level geometry, lighting, collision, 30 assertions
godot --headless --path . res://tests/FeelCheck.tscn       # damage feedback and telegraphs, 25 assertions
godot --headless --path . res://tests/EncounterCheck.tscn  # swing, runner, spawners, respawn, 44 assertions
godot --headless --path . res://tests/ExploreCheck.tscn    # stars, the goal, the pit jump, 21 assertions
./tools/check_pipeline.sh                                  # asset pipeline, 11 assertions, needs Blender

# What can Godot actually see of an attached controller? Must be WINDOWED.
godot --path . res://tests/PadProbe.tscn

# Reimport assets without opening the editor
godot --headless --import --path .

# Regenerate the sounds
python3 tools/make_sfx.py

# Build the Windows executable
godot --headless --path . --export-release "Windows Desktop" export/windows/ZombieRomp.exe
```

## Controls

| Action | Keyboard | Xbox |
| --- | --- | --- |
| Move | WASD | Left stick |
| Camera | Arrow keys | Right stick |
| Jump | Space | A |
| Attack | J | X |
| Recenter camera | R | LB |
| Tuning overlay | F3 | Back |
| Respawn zombies | F5 | RB |

**Respawn zombies is debug builds only.** Three zombies, each defeated for good, meant restarting the game to try the combat again.
It restores the level's original spawns, resets the spawners and touches nothing else, so hearts and the checkpoint are left alone.
The exported Windows build will not respond to it, so a stray shoulder button cannot summon zombies mid-game.

Keyboard cannot produce partial stick deflection, so **movement and camera feel cannot be judged from it**.
Plug an Xbox controller into the Mac over USB before tuning any movement value.

## Layout

```
autoload/GameState.gd       Hearts, i-frames, checkpoints, respawn, stars found. Autoloaded as GameState.

scripts/PlayerInput.gd      Per-player input, bound to one device id. The ONLY place
                            that reads the Input singleton.
scripts/CharacterAnim.gd    Pure rule picking an animation state from speed and floor
                            state. No nodes, so it is testable on its own.
scripts/CharacterAnimator.gd  Builds the AnimationTree in code and drives it.
scripts/Impact.gd           Camera shake and hit-stop: the feel of a blow landing.
scripts/SwingArc.gd         The visible sweep of the player's swing.
scripts/Sfx.gd              Swing, bonk, hurt and star sounds.
scripts/Star.gd             The collectible: spins, bobs, bursts, and is remembered.
scripts/ZombieSpawner.gd    Populates an area when the player comes near.
scripts/zombie_skin.gdshader  Readable, gore-free zombie skin, with a tint per kind.
scripts/LandingShadow.gd    Projected marker showing where a jump will land.
scripts/Daylight.gd         Sky, sun, fog and tone mapping as one coherent setup.
scripts/Palette.gd          The colours that MEAN something: goal, hazard.
scripts/Beacon.gd           The ring and beam that mark a checkpoint from a distance.
scripts/Kit.gd              Kenney kit loading, tiling, and collision.
scripts/Checkpoint.gd       Area3D that records a respawn point.

scenes/player/              Player.tscn - CharacterBody3D + SpringArm3D camera
scenes/enemies/             Zombie.tscn - CharacterBody3D + NavigationAgent3D
                            Runner.tscn - inherits Zombie: small, fast, violet
scenes/levels/              TestLevel.tscn - proving ground, generated in code
scenes/ui/Hearts.gd         Hearts readout
scenes/ui/StarCount.gd      The goal: one outline per star in the area, filled as found
scenes/ui/DamageVeil.gd     Red vignette when a heart is lost
scenes/ui/RespawnIris.gd    Closes over the world on the way back to a checkpoint
scenes/ui/TuningHUD.gd      Dev overlay for controller tuning, debug builds only

tools/                      Mixamo FBX to glTF pipeline, sound generator, test runner
tests/                      Headless end-to-end checks, run as scenes
assets/models/kit/          Kenney Platformer Kit 4.1, 153 pieces, CC0
assets/                     CC0 art and audio, tracked by git-lfs (168 files)
```

---

# Roadmap

Phases are ordered by dependency, and within that by what gets a playable, enjoyable game in front of him soonest.
Each phase has a **done when** line, because "feels better" is not a finish condition.

Do not start a phase before the one above it is done.
The single biggest risk to this project is piling on content before the movement feels good.

## Phase 0 - Toolchain and vertical slice

**Status: everything built and verified on macOS.
Awaiting confirmation on the Windows PC.**

Prove every tool in the chain works before investing in anything.

- [x] Godot 4.8, Blender 5.3.1, git-lfs installed and verified
- [x] Project scaffolded with Jolt physics and d3d12 Windows driver
- [x] Third-person controller with camera-relative movement, coyote time, jump buffer, variable jump height
- [x] `PlayerInput` wrapper holding a device id, so co-op later is not a rewrite
- [x] Zombie that paths with `NavigationAgent3D` and poofs when bonked
- [x] `GameState` autoload: hearts, i-frames, checkpoint respawn
- [x] Input map binding keyboard and gamepad for every action
- [x] Headless end-to-end check, now 14 assertions
- [x] `.blend` import verified end to end
- [x] Windows export templates installed
- [x] `.exe` built as a single self-contained file
- [ ] Confirmed running on the PC with an Xbox controller

**Done when:** the `.exe` runs on the PC and he can move the character with an Xbox controller.

## Phase 1 - Movement feel

Nothing else matters if this is wrong.
This is the whole game in an Odyssey-like, and it is the phase most likely to be rushed.

**Status: mechanics built, tuning blocked on hardware.**

Built and covered by `tests/MovementCheck.tscn`:

- [x] Camera recenter on one button, swinging the view back behind the character. This replaced an automatic assist that followed the direction of travel; see the note below.
- [x] Long jump: jumping while already running gives a longer, flatter arc, with no extra button to learn
- [x] Tuning overlay on F3 or gamepad Back, reporting raw stick position, deadzone, speed, jump state and assist state
- [x] Test level has two raised platforms and a gap that a normal running jump cannot clear
- [x] Fixed character facing, which was inverted and would have run a real model backwards

Blocked until a controller is attached:

- [ ] **Get a controller macOS will actually expose.** Everything below depends on this. See the note on controllers below; a wired Xbox pad will not do.
- [ ] Retune `max_speed`, `acceleration`, `friction`, `air_acceleration` against a real stick
- [ ] Retune `jump_velocity`, `gravity_rise`, `gravity_fall`, `jump_cut`
- [ ] Tune `camera_speed`, the pitch clamp, and `camera_recenter_speed`
- [ ] Tune `long_jump_boost`, `long_jump_height` and `long_jump_speed_fraction`, then resize the test gap to match
- [ ] Verify the deadzone against the actual controller instead of the 0.2 guess
- [ ] Watch him play and note every place he fights the controls

**Done when:** he can cross the test level and land on a raised platform without help, and chooses to keep moving for fun.

### Wired Xbox controllers do not work on macOS

A wired Xbox pad can be plugged in, powered, enumerated on the USB bus, and completely invisible to Godot.

Wired Xbox controllers speak XInput, a Microsoft protocol, and present as USB class 255 / subclass 71 / protocol 208 rather than as HID.
macOS ships no XInput driver, so it never creates an `IOHIDDevice` for them.
Godot and SDL read controllers through HID, so there is nothing to find.
A PowerA "Xbox Series X Wired Controller" tested on this machine reported zero joypads to Godot, windowed and headless alike, while sitting plainly in `system_profiler SPUSBDataType`.

What does work on macOS is a genuine **Xbox Wireless Controller paired over Bluetooth** (Series X|S, or the 2016-or-later Model 1708), which Apple supports natively.
Wired-only pads have no radio and cannot be paired at all.

Third-party macOS XInput drivers exist but are kernel extensions, largely unmaintained, and heavily restricted on Apple Silicon.
Not worth the risk.

None of this affects shipping: the Windows PC has native XInput, so a wired pad is fine there. It only blocks tuning on the Mac.

Check any controller before trusting it:

```sh
godot --path . res://tests/PadProbe.tscn
```

It prints the device name, GUID, whether Godot has a mapping for it, live stick values, and resting drift, which is the number the deadzone actually has to cover.

### Why there is no automatic camera

The first attempt had the camera ease itself toward the direction of travel.
That cannot work here, and the reason is worth keeping.

Movement is camera-relative, so rotating the camera toward the travel heading rotates the heading as well, and the camera then chases a target it is itself moving.
Holding a strafe spun the view at roughly 144 degrees per second and never converged; a diagonal spun at half that.
Only straight-ahead input was stable, because there the target already equals the current yaw.

Gating the assist on "no lateral input" would have made it do nothing at all, since the only cases it acted on were the ones that spiralled.
A fixed, player-initiated target is the only safe form, which is what the recenter button is.
Three cases in `tests/MovementCheck.tscn` assert the camera never moves on its own again.

## Phase 2 - Character and animation

Grey capsules lose a six-year-old's attention fast.
This is also the roughest part of the pipeline, so budget real time for the first rig.

**Status: behaviour done, art blocked on a manual download.**

Built and covered by tests:

- [x] Animation state selection in `scripts/CharacterAnim.gd`, keyed off speed, floor state and vertical velocity, with the run threshold tied to the long jump's so the visuals and the mechanic cannot disagree
- [x] Zombie attack cycle: chase, visible wind-up, strike, recover, replacing damage-on-contact
- [x] Fixed the zombie's inverted facing, the same bug the player had

Done:

- [x] Rigged player and zombie imported from Mixamo, converted, and driving real animation
- [x] `AnimationTree` built in code and driven from movement, with a blend space calibrated in metres per second
- [x] Capsule meshes replaced, scaled to match their collision capsules
- [x] The zombie's placeholder scale-squash tell replaced by its actual attack clip, time-scaled to the commit cycle

Also built, ahead of the art landing:

- [x] `tools/mixamo_to_gltf.py`, which merges a Mixamo rig plus its animation-only FBX files into one `.glb` whose AnimationPlayer holds every clip under a name we chose
- [x] `tools/check_pipeline.sh`, which proves that path works end to end against a synthetic rig, with no Mixamo download and no login
- [x] `assets/models/README.md`, the exact download list: which clips, which settings, what to name them

Still open:

- [ ] Animation has only been verified headlessly and by measurement. Nobody has watched it move yet.

**Done when:** the character's legs move at the speed he is actually travelling, and the zombie visibly winds up before it hurts him.
The second half of that is done. The first half needs a rig.

### How losing a heart tells you so

Losing a heart used to change a text label from three hearts to two, and nothing else.
If he was looking at his character rather than at the corner of the screen, which he is, the only evidence was that a number had quietly changed.

Four things now happen at once, because any one of them alone can be missed: the shake if he is mid-jump, the vignette if he blinks, the knockback if he was already moving.

- The world **freezes** for a moment, which is what makes a hit feel like it connected with something solid.
- The camera **shakes**, with amplitude on trauma squared, so a light knock is a nudge and a real hit is violent, and two hits in quick succession add up rather than restarting one animation.
- A red **vignette** surges at the edges of the screen. A vignette rather than a flat wash: a full-screen red was certainly unmissable, and it also hid the zombie that had just hit him at exactly the moment he most needs to see where it is.
- He is **knocked away from the blow**, so the cause is spatial rather than numerical.

He then **blinks** for as long as he cannot be hurt. That is driven by `GameState.is_invulnerable()` rather than a timer of its own, so it can never disagree with whether he is actually safe.

The last heart pulses the vignette slowly, so danger is ambient rather than only announced at the moment of a hit.

### How a zombie tells you it is about to swing

The state machine has always had a wind-up, but it lived entirely in the animation: if he was not already watching that particular zombie, nothing told him a swing was coming.

A zombie now washes **hazard red** as it commits, brightening as the strike approaches, so the tell carries its own timing rather than merely announcing itself.
Red because that is the one colour in this game that means you are about to be hurt.

### What is solid, and what is not

Anything that looks solid is solid.
A railing you can walk through is worse than no railing: it reads as a barrier and then lies about it, at the one edge where falling actually matters.

- The **pit railing** blocks, so it protects, and the gap left in it is the deliberate way across. It is only 0.4 high, so a jump still clears it on purpose.
- **Trees** stop you at their trunk rather than at the full span of their canopy. Being blocked by a branch half a metre over your head is maddening.
- **Ground cover does not block.** A six-year-old stopped dead by an invisible flower is worse than one running straight over it.

`Kit.solid_field` builds these from the same placements as the visible tiles, so collision and mesh cannot drift apart.

### The kit, and why the level is generated

The Kenney kit ships GLB, which Godot imports natively, so there is no Blender step here at all.
Every piece is a single surface sharing one 512x512 palette texture, which means the whole world is one material.
Note that the GLBs reference `Textures/colormap.png` as an **external** file rather than embedding it, so that file has to stay beside them.

A kit block is 1.00 unit and sits on its own origin.
The kit is drawn for Kenney's own characters, which are about 0.91 tall, so our 1.6m player is nearly twice their height.
It is kept at 1:1 anyway: a 1.0 block is a comfortable single step against the 1.84m jump apex, and two blocks is a long jump.
Scaling the kit up to match Kenney's proportions would make every jump marginal.

The geometry is **generated in code**, not authored in the scene file.
The floor alone is several hundred tiles, and hand-edited scene files have already cost this project a level-sized checkpoint volume and a staircase nobody could reach.
Tiles are drawn with `MultiMeshInstance3D`, so a field of hundreds is one draw call, and collision is a handful of boxes underneath rather than one body per tile.

The layout gives the two movement affordances a reason to exist:

- A **staircase** of 1.0 rises, which a zombie cannot follow, because the navmesh agent only climbs 0.5.
- A **ramp** of 0.5 rises, which a zombie can. Which way you run is therefore a real decision.
- A **pit** that needs the long jump. The gap pads used to sit on solid ground, so missing the jump cost nothing and the move had no purpose.

### How you know where you will land

The sun casts a real shadow, but a slanted shadow is useless for judging a landing: it falls away to one side, and at the top of a jump the character covers it.
So there is a second marker, projected straight down onto whatever is below, and that is the one you actually aim with.

It is a `Decal` rather than a flat quad, so it follows stair treads and ledges instead of clipping through them.

The marker spreads as you rise but barely fades, which is a deliberate break from how a real soft shadow behaves.
The first version copied the physics and faded it out with height, which made it almost invisible at the top of a jump: exactly the moment when it is the only thing telling you where you are going to come down.

### How the world tells you where to go

Colour means one thing everywhere, because a colour only informs if it is consistent.
Gold is the only gold and always means go here.
Red is the only red and always means this will hurt.
The floor is the darkest, least saturated thing in view, and anything you can climb onto is lighter and warmer than the floor it sits on, so a ledge separates by value before any shadow or outline helps.

Themed areas are expected to re-tint ground and platform freely.
What they must not do is break that lighter-than-the-floor relationship, or spend gold and red on decoration.
`WorldCheck` asserts the relationships rather than the specific colours, for exactly this reason.

The checkpoint used to be an `Area3D` with no mesh at all, so the one thing in the level that **is** "where you are meant to go" was invisible.
It now has a ring on the ground and a tall beam that can be seen from anywhere in the level, gold and gently pulsing while it is still a target, calm green and still once it is yours.

### How a hit tells you it landed

Two things used to make a connecting swing read as nothing happening at all.

The hit resolved on the **button press**, at frame 0 of the swing, so the zombie burst before the arm had begun to move.
It now lands at `attack_contact`, part way through, as the arm comes through.

And `bonk()` hid the mesh instantly, so there was no flinch and no push: the zombie simply ceased to exist.
A struck zombie now reels for `hit_reaction_time` first, during which it is knocked away from the blow, washed briefly white, and plays its `stagger` clip, which until now was downloaded and unused.
Then it bursts, as before.

It leaves the enemy layer the moment it is struck, so a reeling zombie can neither be hit again nor land the strike it was winding up.
The reel is kept short, because the burst is the reward and a six-year-old should not be made to wait for it.

### Why the fall animation waits

Switching the airborne pose on `velocity.y` crossing zero puts the fall clip on at exactly the apex, which reads as the character giving up mid-jump rather than cresting it.

The rise is held for `fall_anim_delay`, then crossfaded into the fall over `fall_anim_blend`.
Both are in seconds and exported, so they can be dialled against what the jump actually looks like, and the F3 overlay shows the live blend.

### Which way a model faces is measured, not assumed

These Mixamo characters face **+Z**, not the `-Z` a Godot node conventionally points along.
Facing is derived from the skeleton: shoulder to shoulder gives the character's right, and `up x right` gives forward.

This mattered because a symmetric placeholder capsule hid an inverted facing for two whole phases, and the test written to catch it asserted the node's `-Z` aligned with travel, which **is** the inverted behaviour.
The test agreed with the bug.

Camera yaw and facing yaw map the same way, so the camera sits behind the character at facing + PI.
Setting them equal was correct only while the facing was itself inverted, and the two errors cancelled.

### Why the AnimationTree is built in code

It is constructed in `scripts/CharacterAnimator.gd`, not authored in the `.tscn`.
A hand-written `AnimationNodeBlendTree` is a large block of opaque sub-resources and node wiring that cannot be reviewed or tested.
Built in code it is ordinary logic with ordinary coverage, and `tests/MovementCheck.tscn` asserts the graph that actually got built.

### Why locomotion is a blend space, not a playback multiplier

Each ground clip is placed on a `BlendSpace1D` at its **own** natural speed, taken from the `.stride.json` the converter measures while stripping root motion.
Driving that blend with real speed in metres per second makes the feet match the ground by construction: at walk's 1.30 m/s the walk clip plays at 1.0, at run's 4.62 m/s the run clip plays at 1.0, and in between the two crossfade.

The obvious alternative, one clip plus a speed multiplier, was tried and rejected by arithmetic.
The walk band runs from 0.15 to 0.75 of `max_speed`, which is 1.05 to 5.25 m/s against a clip authored at 1.30 m/s, so the top of that band needs 4x playback and the legs skate badly.

### Bone-map retargeting turned out to be unnecessary

An earlier version of this roadmap budgeted real time for Godot 4 bone-map retargeting, calling it the roughest step in the pipeline.
It is not needed at all, as long as a character and its animations both come from Mixamo.

Retargeting exists to move animation between *different* skeletons.
Mixamo gives every character identical `mixamorig:` bone names, so an action transfers to another Mixamo rig by direct assignment and the step disappears.
It would come back only if a Mixamo animation were put on a non-Mixamo character.

### Why the zombie telegraphs

The original zombie damaged the player on contact, with no warning at all.
That failed the readability rule outright: he lost a heart with no idea why, and nothing he could have done differently.

Now it stops at `attack_range`, coils for `windup_time`, then strikes out to `strike_reach`.
Because `strike_reach` is deliberately longer than `attack_range`, standing still during the tell still costs a heart, so the tell has to be acted on.
Once committed the zombie stops moving and cannot re-aim, which makes backing away reliable rather than a timing skill.

## Phase 3 - A world that reads

- [x] Bring in a Kenney CC0 environment kit and set up the material pipeline
- [x] Replace the grey 40x40 plane with real geometry: ledges, ramps, a few heights
- [x] Lighting and sky that make depth readable, with shadows that show where you will land
- [x] Visual language for danger versus safe versus goal, consistent everywhere

**The Kenney kit has to be downloaded by hand.**
Their pages are served with `robots: noai` and `tdm-reservation: 1`, an explicit opt-out from automated collection, and the download itself goes through a scripted endpoint that refuses a plain request.
The assets are CC0 and free to use; it is the automated fetching they have asked people not to do, so that step is a manual one like Mixamo was.
Platformer Kit 4.1 is in `assets/models/kit/`, with its licence beside it.

**Done when:** he can tell where he is meant to go without being told.

## Phase 4 - Combat that reads

**Status: everything built and verified on macOS.
Awaiting a playtest, because the done-when is about him and not about the code.**

- [x] Telegraph the zombie's attack with a wind-up he can see coming
- [x] Hit feedback: a flash, a sound, a small screen shake, a pause on impact
- [x] Make the player's swing visible rather than an invisible hitbox
- [x] A second zombie type, slower or faster, so encounters vary
- [x] A spawner so areas can be populated without hand-placing every enemy
- [x] Make losing a heart unmistakable, and the way back to a checkpoint gentle
- [ ] Watch him play and ask him why he lost each heart

**Done when:** he understands why he lost a heart every single time he loses one.

## Phase 5 - Reasons to explore

**Status: everything built and verified on macOS.
Awaiting a playtest, because only he can go off the path on purpose.**

This is what the Odyssey comparison is really about.

- [x] A collectible, placed to reward curiosity and poking at corners
- [x] Persistent count of what has been found, surviving respawn (saving to disk is Phase 8)
- [x] A simple per-area goal he can hold in his head
- [x] Reward feedback worth the effort: sound, particles, a counter ticking up
- [ ] Watch whether he goes looking without being told

**Done when:** he goes off the obvious path on purpose.

## Phase 6 - Audio

Cheap to add, enormous effect on how finished it feels.

- [ ] Footsteps, jump, land, swing, zombie poof, heart lost, collectible from Kenney's CC0 audio packs
- [ ] Background music per area
- [ ] A volume control, because this will be played in your house repeatedly

**Done when:** muting the game makes it feel clearly worse.

## Phase 7 - The first real area

Everything before this was scaffolding.
This is the first thing that is actually the game.

- [ ] Build one themed area end to end, using everything from phases 1 through 6
- [ ] Place checkpoints so no stretch between them is frustrating
- [ ] Playtest with him repeatedly and cut whatever he does not enjoy
- [ ] Retire `TestLevel` as the main scene

**Done when:** he asks to play it again without being prompted.

## Phase 8 - The shell around the game

- [ ] Title screen a six-year-old can navigate on a controller alone, with no reading required
- [ ] Pause menu
- [ ] Save and load of collectibles and area progress
- [ ] Controller disconnect handling that pauses rather than dropping him mid-jump

**Done when:** he can start, play and resume the game without an adult touching anything.

## Phase 9 - Ship it to the PC properly

- [ ] Windows export with a real icon and version metadata, which needs `rcedit` plus Wine on macOS
- [ ] Test on the actual PC with wireless Xbox controllers, not just over USB on the Mac
- [ ] Confirm performance and resolution on the TV or monitor he will really use
- [ ] A repeatable build script so shipping a new version is one command

**Done when:** you can hand him a new build without touching a terminal in front of him.

## Phase 10 - Local co-op

Deliberately last.
The groundwork is already in place, so this stays cheap until it is actually wanted.

- [ ] Second `PlayerInput` with a real device id from `Input.get_connected_joypads()`
- [ ] Decide the camera model: shared camera with bounds, or split screen
- [ ] Revive or tether a player who falls behind, rather than punishing them
- [ ] Second controller on the PC

**Done when:** the two of you can play together and he never gets left off screen.

## Not doing

Scope boundaries, recorded so they do not get relitigated.

- **Voxel terrain and block building.**
  Minecraft came up as a thing he likes, not as a requirement.
  Chunk streaming and a mutable world are months of engine work before there is a game.
- **Online multiplayer.**
  Local co-op only.
- **A Steam release.**
  This is for one player and his dad.
- **Modeling characters from scratch.**
  CC0 asset packs until the game is good, and only then reconsider.

## Current state

As of **2026-12-23**.
`AGENTS.md` carries the running detail and the hard-won gotchas; this is the summary.

### What you can actually play right now

`godot --path .` opens a generated outdoor level and gives you a rigged character you steer in third person with a camera-relative stick or WASD.
He walks, runs, jumps with coyote time and a buffered input, long-jumps out of a run, and his legs move at the speed he is really travelling.
A marker on the ground shows where he will land before he lands.

Zombies path to him around the terrain and the trees, stop, visibly wind up in hazard red, and strike.
Getting hit freezes the world for a beat, shakes the camera, surges a red vignette at the screen edges, and throws him away from the blow; he then blinks for exactly as long as he cannot be hurt.
Swinging back draws a white arc over the ground it really covers, and bonks the single nearest zombie in front of him, which flashes, reels, and bursts into particles.
Small violet runners are faster than the walkers but give just as long a warning.
Two spawners, in the south-east meadow and on the terrace, send zombies climbing out of the ground when he comes near, and stay cleared once beaten.
Five gold stars are out there, and a row of five outlines says so without a word.
Two can be seen from the start and need a jump; the other three have to be looked for.
A found star is never lost, and the last one brings a fanfare.
Three hearts, a checkpoint marked by a gold beacon, and no way to lose progress: at zero hearts an iris closes and opens again at the checkpoint, with the zombies back where they started.

Renders on Metal 3.2 at a clean frame with **zero errors and zero warnings**.

### Phase status

| Phase | State |
| --- | --- |
| 0 - Toolchain and vertical slice | Done except running the `.exe` on the PC |
| 1 - Movement feel | Built and tunable; **blocked** on a controller macOS will expose |
| 2 - Character and animation | Done; nobody has watched the full set move yet |
| 3 - A world that reads | Done |
| 4 - Combat that reads | Built; needs him to play it |
| 5 - Reasons to explore | Built; needs him to play it |
| 6 and later | Not started |

### What is blocked, and on what

- **A controller macOS will actually expose.** Wired Xbox pads speak XInput, which macOS has no driver for, so Godot cannot see the PowerA pad that is plugged in. Every movement tuning value in `Player.gd` and the `0.2` deadzone is still an **unvalidated guess**. This blocks the whole of Phase 1.
- **Running the Windows build.** `ZombieRomp.exe` is built and is a valid self-contained `PE32+` binary, but the `d3d12` path has never executed anywhere.
- **Phase 6 audio.** The combat and star sounds are generated by `tools/make_sfx.py` and are stand-ins. Kenney's packs have to be downloaded by hand, like the kit was.

### Honest limits

- The game has never been in front of the six-year-old it is for. Every judgement about difficulty, camera and readability is currently a guess by an adult.
- Animation and movement are verified headlessly and by measurement, not by watching.
- `TestLevel` is a proving ground, not a designed level. It exists to exercise systems, and Phase 7 retires it.

### Tests

226 assertions, all passing, no known flakes.
Run all but the asset pipeline with `./tools/run_checks.sh`.

| Suite | Assertions | Covers |
| --- | --- | --- |
| `MovementCheck` | 62 | Movement, geometry, camera, animation states |
| `EncounterCheck` | 44 | Swing, runner, spawners, sounds, respawn |
| `WorldCheck` | 30 | Level geometry, lighting, collision, beacons |
| `FeelCheck` | 25 | Damage feedback, telegraphs, hit-stop |
| `CombatCheck` | 19 | Zombie attack cycle and pathing |
| `ExploreCheck` | 21 | Stars, the goal row, crossing the pit |
| `SliceCheck` | 14 | End-to-end slice regression |
| `check_pipeline.sh` | 11 | Mixamo asset pipeline, needs Blender |

They run as **scenes**, never with `--script`, because a `--script` main loop has no autoloads and `GameState` is one.
A GDScript runtime error aborts the test function, so a broken suite shows up as **no summary line printed**, not as a reported failure. Check for the summary, not just for the absence of `FAIL`.
