#!/bin/bash
# Self-test of tests/import.sh's fresh-checkout font-noise handling, against
# a fake Godot that prints a canned import log and exits — no real import.
# Each case runs import.sh on an empty project dir, with or without the
# font's .fontdata under .godot/imported/.
#
# Usage: ./tests/test_import_noise.sh
# Exit 0 when every case passes; prints FAIL lines and exits 1 otherwise.
set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/import_noise_test.XXXXXX")"
FAILS=0

# Fake Godot: prints $FAKE_IMPORT_LOG, then the import's final step.
cat > "$T/godot" <<'FAKE'
#!/bin/bash
cat "$FAKE_IMPORT_LOG"
echo "[ DONE ] loading_editor_layout"
exit 0
FAKE
chmod +x "$T/godot"

PARSE='ERROR: res://assets/ui/fonts/default_theme.tres:5 - Parse Error: [ext_resource] referenced non-existent resource at: res://assets/ui/fonts/NotoSans-Regular.ttf'

fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }
# <label> <want_status> <log line> <imported: 1|0>
case_run() {
	local label="$1" want="$2" line="$3" imported="$4"
	local proj="$T/$label"
	mkdir -p "$proj/.godot/imported"
	[ "$imported" = 1 ] && : > "$proj/.godot/imported/NotoSans-Regular.ttf-0123abcd.fontdata"
	printf '%s\n' "$line" > "$T/$label.log"
	AGENT_USER_DIR=0 FAKE_IMPORT_LOG="$T/$label.log" IMPORT_TIMEOUT=10 "$REPO/tests/import.sh" "$T/godot" "$proj" > "$T/$label.out" 2>&1
	local got=$?
	rm -f "$(sed -n 's/^Full log: //p' "$T/$label.out")"
	[ "$got" = "$want" ] || fail "$label: exit $got, want $want"$'\n'"$(cat "$T/$label.out")"
}

# The known noise, font imported: OK.
case_run noise_imported 0 "$PARSE." 1
# The known noise, font not imported: fails.
case_run noise_missing 1 "$PARSE." 0
# Noise the path sed cannot read (a reworded tail: no closing period):
# fails, rather than checking no font at all.
case_run noise_unparsed 1 "$PARSE (reworded)" 1
# Any other Parse Error fails.
case_run other_parse 1 'ERROR: res://x.tscn:1 - Parse Error: something else' 1

rm -rf "$T"
if [ "$FAILS" -gt 0 ]; then
	echo "test_import_noise: $FAILS failure(s)"
	exit 1
fi
echo "test_import_noise: all cases pass"
