# Zombie Romp

A third-person 3D action-platformer in the spirit of Super Mario Odyssey: themed areas, expressive movement, exploration, with zombies as the enemy.

Built for a 6-year-old to play.
Ships to **Windows PC with Xbox controllers**; developed and tested on macOS.

Working name - rename freely.

## Design rules

These are deliberate and should survive refactors.

- **No game over and no lost progress.**
  Three hearts, brief invulnerability after a hit, and running out returns the player to the last checkpoint with hearts refilled.
  Nothing else is lost.
- **No gore.**
  Bonked zombies burst into particles and vanish.
- **Controller first.**
  Every action is bound to both keyboard and gamepad from the start.
  Keyboard exists for development convenience, not as the real control scheme.
- **Forgiving movement.**
  Coyote time, jump buffering and a faster fall than rise are all tuned generously on purpose.

## Toolchain

Verified working as of 2026-12-21:

| Tool | Version | Notes |
| --- | --- | --- |
| Godot | 4.8.stable | `brew install --cask godot`, CLI at `/opt/homebrew/bin/godot` |
| Blender | 5.3.1 | `brew install --cask blender`, CLI at `/opt/homebrew/bin/blender` |
| git-lfs | 3.8.1 | Tracks models, textures and audio. See `.gitattributes`. |

### Blender `.blend` import gotcha

Godot's editor setting `filesystem/import/blender/blender_path` must point at the **executable itself**, not its directory:

```
/Applications/Blender.app/Contents/MacOS/Blender
```

Both `/Applications/Blender.app` and `/Applications/Blender.app/Contents/MacOS` are rejected as invalid.
This is a per-machine editor setting, not project state, so every new machine needs it set again.
With it set, `.blend` files import directly through glTF with no manual export step.

## Layout

```
autoload/GameState.gd     Hearts, checkpoints, respawn. Autoloaded as GameState.
scripts/PlayerInput.gd    Per-player input, bound to one device id.
scripts/Checkpoint.gd     Area3D that records a respawn point.
scenes/player/            Player.tscn - CharacterBody3D + SpringArm3D camera
scenes/enemies/           Zombie.tscn - CharacterBody3D + NavigationAgent3D
scenes/levels/            TestLevel.tscn - throwaway proving ground
scenes/ui/                HUD.tscn - hearts readout
tests/                    Headless end-to-end checks
assets/                   CC0 art and audio, tracked by git-lfs
```

## Controls

| Action | Keyboard | Xbox |
| --- | --- | --- |
| Move | WASD | Left stick |
| Camera | Arrow keys | Right stick |
| Jump | Space | A |
| Attack | J | X |

Keyboard cannot produce partial stick deflection, so **movement and camera feel cannot be judged from it**.
Plug an Xbox controller into the Mac over USB before tuning any movement value.

## Local co-op later

`PlayerInput` holds a `device` id and is the only thing that reads the `Input` singleton.
`device = -1` means keyboard plus any gamepad, the single-player default.
Adding player two means instancing a second `PlayerInput` with a real id from `Input.get_connected_joypads()` and giving it to a second player node.
No controller code changes.

## Commands

```sh
# Open the editor
godot --path .

# Run the game
godot --path . res://scenes/levels/TestLevel.tscn

# Headless end-to-end check (exits non-zero on failure)
godot --headless --path . res://tests/SliceCheck.tscn

# Reimport assets without opening the editor
godot --headless --import --path .

# Build the Windows executable
godot --headless --path . --export-release "Windows Desktop" export/windows/ZombieRomp.exe
```

## Next steps

- Replace capsule placeholders with CC0 art from [Kenney](https://kenney.nl) and rigged characters from [Mixamo](https://mixamo.com).
- Set up Godot 4 bone-map retargeting for the Mixamo skeleton once, then reuse it for every character.
- Build the first themed area to replace `TestLevel`.
- Consider camera assist: manual camera control is often harder for a young player than movement is.
