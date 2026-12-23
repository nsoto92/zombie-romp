#!/usr/bin/env bash
# Proves the Mixamo asset pipeline works, without needing a Mixamo download.
#
# Generates a rigged, animated FBX set in Blender, runs it through
# tools/mixamo_to_gltf.py, then asserts in Godot that the result imports as a
# scene with a skinned mesh, a skeleton and exactly the clips we named.
#
# Run from the repo root:  ./tools/check_pipeline.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
dest="assets/models/_pipecheck"
mkdir -p "$dest"

echo "==> building fixture"
blender -b -noaudio --python tools/make_fixture.py -- "$work" >/dev/null 2>&1

echo "==> converting"
blender -b -noaudio --python tools/mixamo_to_gltf.py -- \
    --rig "$work/rig.fbx" \
    --out "$dest/test.glb" \
    --anim "idle=$work/clipA.fbx" \
    --anim "walk=$work/clipB.fbx" 2>&1 | grep '\[mixamo\]'

echo "==> importing"
godot --headless --import --path . >/dev/null 2>&1 || true

echo "==> verifying in Godot"
godot --headless --path . res://tests/PipelineCheck.tscn 2>&1 \
    | grep -E "PASS|FAIL|passed|failed"
