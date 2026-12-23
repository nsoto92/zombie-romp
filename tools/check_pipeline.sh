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
rm -f "$dest/test.glb"
# Captured rather than piped straight into grep: Blender exits 0 even when a
# script raises, so a grep for our own prefix silently hides tracebacks.
conv_log="$work/convert.log"
blender -b -noaudio --python tools/mixamo_to_gltf.py -- \
    --rig "$work/rig.fbx" \
    --out "$dest/test.glb" \
    --anim "idle=$work/clipA.fbx" \
    --anim "walk=$work/clipB.fbx" >"$conv_log" 2>&1 || true
grep '\[mixamo\]' "$conv_log" || true
if grep -qE "Traceback|Error:" "$conv_log"; then
    echo "FAIL  converter raised:"
    grep -E "Traceback|Error|File \"" "$conv_log" | head -20
    exit 1
fi
if [ ! -f "$dest/test.glb" ]; then
    echo "FAIL  converter produced no output"
    exit 1
fi

echo "==> checking root motion"
blender -b -noaudio --python tools/check_root_motion.py -- "$dest/test.glb" idle 2>&1 \
    | grep -E "PASS|FAIL|passed|failed"

echo "==> importing"
godot --headless --import --path . >/dev/null 2>&1 || true

echo "==> verifying in Godot"
godot --headless --path . res://tests/PipelineCheck.tscn 2>&1 \
    | grep -E "PASS|FAIL|passed|failed"
