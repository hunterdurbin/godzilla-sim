#!/bin/bash
# Self-test of the closed-lid hint (tests/lib/lid.sh) and of the leak check's
# use of it, against a stubbed `ioreg` and `pmset` on PATH and a fake Godot:
# no real Godot, and the Mac's lid and power settings are left alone.
#
# Usage: ./tests/test_lid_hint.sh
# Exit 0 when every case passes; prints FAIL lines and exits 1 otherwise.
set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/lid_hint_test.XXXXXX")"
FAILS=0
export LID_STUB="$T/stub"
export HEADFUL_FOCUS=1
mkdir -p "$T/bin" "$T/bare" "$LID_STUB"

# The stubs. ioreg answers $LID_STUB/state (Yes, No, none: a Mac with no lid,
# fail); pmset prints $LID_STUB/pmlog, notes that it was called, and fails
# while $LID_STUB/pmset_fail exists.
cat > "$T/bin/ioreg" <<'FAKE'
#!/bin/bash
state=$(cat "$LID_STUB/state")
case "$state" in
	fail) exit 1 ;;
	none) exit 0 ;;
esac
echo '+-o IOPMrootDomain  <class IOPMrootDomain>'
echo '      "AppleClamshellCausesSleep" = Yes'
echo "      \"AppleClamshellState\" = $state"
FAKE
cat > "$T/bin/pmset" <<'FAKE'
#!/bin/bash
echo "$*" >> "$LID_STUB/pmset_calls"
cat "$LID_STUB/pmlog"
[ ! -e "$LID_STUB/pmset_fail" ]
FAKE
# The runners' caffeinate: nothing is kept awake here.
printf '#!/bin/bash\n:\n' > "$T/bin/caffeinate"
# A fake Godot for leak_check.sh: does $FAKE_DURING while it "runs", then
# prints the driver's last line and $FAKE_LEAKS, or hangs ($FAKE_HANG).
cat > "$T/godot" <<'FAKE'
#!/bin/bash
[ -z "${FAKE_DURING:-}" ] || eval "$FAKE_DURING"
[ -z "${FAKE_HANG:-}" ] || exec sleep 30
echo "[LeakCheck] DONE matches=3"
[ -z "${FAKE_LEAKS:-}" ] || { echo "WARNING: ObjectDB instances leaked at exit"; cat "$FAKE_LEAKS"; }
FAKE
chmod +x "$T/bin/"* "$T/godot"
# A PATH with the tools the helper needs and neither ioreg nor pmset.
for tool in bash date awk sed grep head cat; do
	ln -s "$(command -v "$tool")" "$T/bare/$tool"
done

printf '%s\n' \
	'Leaked instance: AudioStreamWAV:-9223 - Reference count: 1' \
	'Leaked instance: AudioStreamPlaybackWAV:-9222 - Reference count: 1' > "$T/sound.leaks"
{ cat "$T/sound.leaks"; echo 'Leaked instance: RefCounted:-9221 - Reference count: 2'; } > "$T/mixed.leaks"
{ cat "$T/sound.leaks"; echo 'Leaked instance: AudioStreamPlayer:77 - Node name: Sfx'; } > "$T/player.leaks"
{ cat "$T/sound.leaks"; echo 'Leaked instance: GDScriptFunctionState:-9220'; } > "$T/coroutine.leaks"

fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }

now() { date '+%Y-%m-%d %H:%M:%S'; }
# <time> <domain> <message>: one line as `pmset -g log` prints it.
pm_line() { printf '%s -0500 %-20s\t%s\t\n' "$1" "$2" "$3"; }
SLEEP_MSG="Entering DarkWake state due to 'Clamshell Sleep':TCPKeepAlive=active Using AC (Charge:100%)"
OPEN_MSG="Wake from Deep Idle [CDNVA] : due to SMC.OutboxNotEmpty smc.70070000 lid/HID Activity Using AC"

# <state>: a clean stub, lid log empty.
stub() {
	echo "$1" > "$LID_STUB/state"
	: > "$LID_STUB/pmlog"
	rm -f "$LID_STUB/pmset_fail" "$LID_STUB/pmset_calls"
}

# Run bash code after sourcing the helper, stubs first on PATH.
with_stubs() { PATH="$T/bin:$PATH" bash -c 'set -u; . "$0/tests/lib/lid.sh"; '"$1" "$REPO"; }

# <label> <said|silent> <bash code printing a hint or nothing>
expect() {
	local label="$1" want="$2" out
	out=$(with_stubs "$3" 2>&1)
	case "$want" in
		said) case "$out" in "LID CLOSED: "*) ;; *) fail "$label: no hint, got '$out'" ;; esac ;;
		silent) [ -z "$out" ] || fail "$label: expected silence, got '$out'" ;;
	esac
}
RUN='lid_run_begin; lid_timeout_line'

stub No
expect "lid open" silent "$RUN"
stub Yes
expect "closed at the start and still" said "$RUN"
stub Yes
expect "closed at the start, open now" said 'lid_run_begin; echo No > "$LID_STUB/state"; lid_timeout_line'
stub No
expect "closed now" said 'lid_run_begin; echo Yes > "$LID_STUB/state"; lid_timeout_line'
for event in "Sleep|$SLEEP_MSG" "Wake|$OPEN_MSG" "DarkWake|$OPEN_MSG"; do
	stub No
	export EVENT_DOMAIN="${event%%|*}" EVENT_MSG="${event#*|}"
	expect "closed during the run (${event%%|*})" said \
		'lid_run_begin; printf "%s -0500 %-20s\t%s\t\n" "$(date "+%Y-%m-%d %H:%M:%S")" "$EVENT_DOMAIN" "$EVENT_MSG" >> "$LID_STUB/pmlog"; lid_timeout_line'
done
stub No
{ pm_line "2020-01-01 10:00:00" Sleep "$SLEEP_MSG"; pm_line "2020-01-01 10:05:00" Wake "$OPEN_MSG"; } > "$LID_STUB/pmlog"
expect "closed before the run, open again" silent "$RUN"
stub No
# powerd reports "lidopen" for minutes after the lid opened: not a closing.
expect "lidopen assertion in the run" silent \
	'lid_run_begin; printf "%s -0500 Assertions          \tPID 313(powerd) TimedOut UserIsActive \"com.apple.powermanagement.lidopen\"\t\n" "$(date "+%Y-%m-%d %H:%M:%S")" >> "$LID_STUB/pmlog"; lid_timeout_line'
stub No
expect "other sleep in the run" silent \
	'lid_run_begin; printf "%s -0500 Sleep               \tEntering Sleep state due to '\''Idle Sleep'\''\t\n" "$(date "+%Y-%m-%d %H:%M:%S")" >> "$LID_STUB/pmlog"; lid_timeout_line'
stub none
pm_line "$(now)" Sleep "$SLEEP_MSG" > "$LID_STUB/pmlog"
expect "a Mac with no lid" silent "$RUN"
stub fail
expect "ioreg fails" silent "$RUN"
stub Yes
expect "ioreg fails at the verdict" silent 'lid_run_begin; echo fail > "$LID_STUB/state"; lid_timeout_line'
stub No
pm_line "2999-01-01 00:00:00" Sleep "$SLEEP_MSG" > "$LID_STUB/pmlog"
touch "$LID_STUB/pmset_fail"
expect "pmset fails" silent 'lid_run_begin; printf "%s -0500 Sleep               \tClamshell Sleep\t\n" "$(date "+%Y-%m-%d %H:%M:%S")" >> "$LID_STUB/pmlog"; lid_timeout_line'
for missing in ioreg pmset; do
	stub Yes
	mkdir -p "$T/no_$missing"
	cp "$T/bin/"* "$T/no_$missing/"
	rm "$T/no_$missing/$missing"
	out=$(PATH="$T/no_$missing:$T/bare" bash -c 'set -u; . "$0/tests/lib/lid.sh"; '"$RUN" "$REPO" 2>&1)
	[ -z "$out" ] || fail "$missing missing: expected silence, got '$out'"
done
stub No
with_stubs 'lid_run_begin' > /dev/null
[ ! -e "$LID_STUB/pmset_calls" ] || fail "pmset was called with no verdict to explain"

# <label> <leaks file> <want: rerun|closed|silent> [ignored lines ERE]
leak_case() {
	local label="$1" want="$3" out
	export LEAKS="$T/$2" IGNORE="${4:-}"
	out=$(with_stubs 'lid_run_begin; lid_leak_check "$LEAKS" "$IGNORE"; echo "$LID_RERUN|$LID_LINE"' 2>&1)
	case "$want" in
		rerun) case "$out" in "1|LID CLOSED: "*"run it again with the lid open"*) ;; *) fail "$label: got '$out'" ;; esac ;;
		closed) case "$out" in "0|LID CLOSED: "*) ;; *) fail "$label: got '$out'" ;; esac ;;
		silent) [ "$out" = "0|" ] || fail "$label: got '$out'" ;;
	esac
}
stub Yes
leak_case "only sound leaks" sound.leaks rerun
leak_case "mixed leaks" mixed.leaks closed
leak_case "a leaked player node is not a sound" player.leaks closed
leak_case "a coroutine beside the sounds" coroutine.leaks closed
leak_case "an ignored coroutine" coroutine.leaks rerun '^Leaked instance: GDScriptFunctionState:'
: > "$T/none.leaks"
leak_case "no instance lines" none.leaks closed
stub No
leak_case "only sound leaks, lid open" sound.leaks silent

# The leak check end to end. <label> <want status> <leaks file or ""> ;
# FAKE_DURING / FAKE_HANG from the caller. The output is in $T/out.
check_run() {
	local label="$1" want="$2" leaks="${3:+$T/$3}"
	PATH="$T/bin:$PATH" FAKE_LEAKS="$leaks" LOGDIR="$T/check_$label" \
		"$REPO/.claude/skills/verify/leak_check.sh" "$T/godot" > "$T/out" 2>&1
	local got=$?
	[ "$got" = "$want" ] || fail "leak_check $label: exit $got, want $want"$'\n'"$(cat "$T/out")"
}
says() { grep -q -- "$1" "$T/out" || fail "leak_check $2: no '$1' in"$'\n'"$(cat "$T/out")"; }
quiet() { ! grep -q "LID CLOSED\|with the lid" "$T/out" || fail "leak_check $1: speaks of the lid"$'\n'"$(cat "$T/out")"; }

export FAKE_DURING='' FAKE_HANG=''
stub No
check_run clean_open 0 ""
quiet clean_open
stub Yes
check_run clean_closed 0 ""
quiet clean_closed
stub No
check_run sound_open 1 sound.leaks
quiet sound_open
says "a match not torn down" sound_open
stub Yes
check_run sound_closed 1 sound.leaks
says "^LEAK CHECK FAIL (leaked=2 .*run it again with the lid open)$" sound_closed
says "^LID CLOSED: " sound_closed
! grep -q "a match not torn down" "$T/out" || fail "leak_check sound_closed: blames a match"
stub Yes
check_run mixed_closed 1 mixed.leaks
says "^LEAK CHECK FAIL (leaked=3 .*a match not torn down" mixed_closed
says "^LID CLOSED: " mixed_closed
stub No
FAKE_DURING='printf "%s -0500 Sleep               \tClamshell Sleep\t\n" "$(date "+%Y-%m-%d %H:%M:%S")" >> "$LID_STUB/pmlog"' \
	check_run sound_during 1 sound.leaks
says "run it again with the lid open" sound_during
stub Yes
FAKE_HANG=1 LEAK_TIMEOUT=2 check_run timeout_closed 1 ""
says "timeout after 2s" timeout_closed
says "^LID CLOSED: " timeout_closed
stub No
FAKE_HANG=1 LEAK_TIMEOUT=2 check_run timeout_open 1 ""
quiet timeout_open

rm -rf "$T"
if [ "$FAILS" -gt 0 ]; then
	echo "test_lid_hint: $FAILS failure(s)"
	exit 1
fi
echo "test_lid_hint: all cases pass"
