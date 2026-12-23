#!/bin/bash
# One-command animation smoke (hunterdurbin/godzilla-sim-issue-tracker#250):
# runs the per-ticket flight scenarios named in animation_smoke_plan.json at
# Normal speed (each on a fresh real GameBoard, via scenario.sh) and writes
# one screenshot per animation kind (CardFlight cause) as <out>/<cause>.png.
# Every scenario's own shots stay in <out>/<scenario>/.
#
# Usage: .claude/skills/verify/animation_smoke.sh [godot_binary] [out_dir]
#   godot_binary  default: $GODOT_BIN, then `godot`
#   out_dir       default: a new temp dir (printed)
#
# Exit status: 0 = every scenario passed, every cause was emitted at least
# once and has its capture; 1 = otherwise (the missing ones are listed).
# Takes a few minutes (one board boot per scenario). Look at the captures
# before reporting: the check proves they exist, not that they look right.
set -u

GODOT="${1:-${GODOT_BIN:-godot}}"
OUT="${2:-$(mktemp -d "${TMPDIR:-/tmp}/animation_smoke.XXXXXX")}"
HERE="$(cd "$(dirname "$0")" && pwd)"
PLAN="$HERE/animation_smoke_plan.json"
mkdir -p "$OUT"
FAIL=0

while IFS=$'\t' read -r NAME SCRIPT BOT; do
	echo "== scenario $NAME ($SCRIPT)"
	if [ "$BOT" = "1" ]; then export SCENARIO_BOT=1; else unset SCENARIO_BOT; fi
	LOG="$OUT/$NAME.log"
	if ! "$HERE/scenario.sh" "$GODOT" "$HERE/scenarios/$SCRIPT" "$OUT/$NAME" > "$LOG" 2>&1; then
		echo "   FAILED, see $LOG"
		FAIL=1
	fi
done < <(python3 -I -c '
import json, sys
for s in json.load(open(sys.argv[1]))["scenarios"]:
    print("\t".join([s["name"], s["script"], "1" if s["bot"] else "0"]))
' "$PLAN")

python3 -I - "$PLAN" "$OUT" <<'PY' || FAIL=1
import json, os, shutil, sys
plan = json.load(open(sys.argv[1]))
out = sys.argv[2]
emitted = set()
for s in plan["scenarios"]:
    path = os.path.join(out, s["name"], "causes.txt")
    if os.path.exists(path):
        emitted |= {line.strip() for line in open(path) if line.strip()}
bad = []
for cause, ref in sorted(plan["shots"].items()):
    src = os.path.join(out, ref["scenario"], ref["shot"] + ".png")
    if cause not in emitted:
        bad.append("%s: the engine never emitted it" % cause)
    elif not os.path.exists(src):
        bad.append("%s: no capture %s" % (cause, src))
    else:
        shutil.copyfile(src, os.path.join(out, cause + ".png"))
if bad:
    print("MISSING:")
    for b in bad:
        print("  " + b)
    sys.exit(1)
print("%d kinds captured and emitted" % len(plan["shots"]))
PY

if [ "$FAIL" = 0 ]; then echo "ANIMATION SMOKE PASS"; else echo "ANIMATION SMOKE FAIL"; fi
echo "Captures: $OUT"
exit "$FAIL"
