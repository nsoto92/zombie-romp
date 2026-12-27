#!/bin/bash
# Runs every headless suite at once and reports each one.
#
#	./tools/run_checks.sh					all suites
#	./tools/run_checks.sh FeelCheck			just the ones named
#
# A GDScript runtime error aborts a suite without a FAIL line, so a suite only
# counts as passing if it exits 0, prints its summary, AND logs no error or
# warning. The asset pipeline check needs Blender and is separate.
cd "$(dirname "$0")/.." || exit 1
LIMIT=150
suites=("$@")
[ ${#suites[@]} -eq 0 ] && suites=(SliceCheck MovementCheck CombatCheck WorldCheck FeelCheck EncounterCheck ExploreCheck)

logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT

pids=()
for s in "${suites[@]}"; do
	# macOS has no timeout(1); perl's alarm survives the exec.
	perl -e 'alarm shift; exec @ARGV' "$LIMIT" \
		godot --headless --path . "res://tests/$s.tscn" >"$logs/$s" 2>&1 &
	pids+=($!)
done

bad=0
for i in "${!suites[@]}"; do
	s=${suites[$i]}
	wait "${pids[$i]}"
	code=$?
	if [ $code -eq 0 ] && grep -q '^All checks passed' "$logs/$s" \
			&& ! grep -qE 'ERROR|WARNING' "$logs/$s"; then
		printf 'ok    %-16s %s assertions\n' "$s" "$(grep -c 'PASS  ' "$logs/$s")"
	else
		bad=1
		printf 'FAIL  %-16s exit %s\n' "$s" "$code"
		grep -E -A3 'FAIL|ERROR|WARNING' "$logs/$s" || tail -5 "$logs/$s"
	fi
done
exit $bad
