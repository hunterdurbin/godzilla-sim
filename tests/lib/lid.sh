# Sourced, not run: was the Mac's lid closed during this run? With the lid
# closed a Mac sleeps and its audio mixer stops, so a run can time out or
# report sounds still playing as leaked at exit
# (hunterdurbin/godzilla-sim-issue-tracker#423). The runners print the hint
# beside a leak or timeout verdict; it never changes a pass or a fail.
#
#   lid_run_begin               before the run (or each of its Godots)
#   lid_timeout_line            after a timeout: the hint, or nothing
#   lid_leak_check <log> [<ignore_ere>]
#                               after a leak: sets LID_LINE (the hint, or "")
#                               and LID_RERUN (1 when the lid was closed and
#                               every leaked object is a sound stream or
#                               playback; lines matching <ignore_ere> aside)
#
# The state comes from `ioreg`, the times from `pmset -g log` (seconds of work:
# read only here, after a verdict that needs it, and only when the lid is open
# at both ends of the run). Silent on Linux, on a Mac without a lid, and when
# either tool is missing or fails.
# A lid closed and opened again without the Mac sleeping (an external display)
# leaves no trace and is not seen.
# bash 3.2 and `set -u` safe.

LID_RUN_START=""
LID_AT_START=""
LID_LINE=""
LID_RERUN=0

# The classes of a sound stream or playback in a `Leaked instance:` line.
LID_SOUND_RE='^Leaked instance: (AudioStreamPlayback[A-Za-z0-9]*|AudioStreamWAV|AudioStreamMP3|AudioStreamOggVorbis|OggPacketSequence(Playback)?):'

# Print the lid's state now, Yes (closed) or No; nothing on a Mac with no lid.
# Fails when ioreg does.
lid_state() {
	local out
	out=$(ioreg -r -k AppleClamshellState -d 1 2>/dev/null) || return 1
	echo "$out" | sed -n 's/.*"AppleClamshellState" = \([A-Za-z]*\).*/\1/p' | head -1
}

lid_run_begin() {
	LID_RUN_START=""
	command -v ioreg > /dev/null 2>&1 && command -v pmset > /dev/null 2>&1 || return 0
	LID_AT_START=$(lid_state) || return 0
	[ -n "$LID_AT_START" ] || return 0
	# Local time, as `pmset -g log` writes it: compared as text.
	LID_RUN_START=$(date '+%Y-%m-%d %H:%M:%S')
}

# 0 when the lid was closed at the start, is closed now, or the power log has
# the Mac sleeping for it or waking from it since the start. (powerd's
# "lidopen" assertions go on for minutes after the lid opens: not evidence.)
lid_was_closed() {
	local now status
	[ -n "$LID_RUN_START" ] || return 1
	now=$(lid_state) || return 1
	[ -n "$now" ] || return 1
	[ "$LID_AT_START" = Yes ] || [ "$now" = Yes ] && return 0
	pmset -g log 2>/dev/null | awk -v from="$LID_RUN_START" -v to="$(date '+%Y-%m-%d %H:%M:%S')" '
		/^[0-9][0-9][0-9][0-9]-/ && ($4 == "Sleep" || $4 == "Wake" || $4 == "DarkWake") {
			t = $1 " " $2
			if (t >= from && t <= to && (/Clamshell Sleep/ || / lid[\/ ]/)) found = 1
		}
		END { exit !found }'
	status=("${PIPESTATUS[@]}")
	[ "${status[0]}" = 0 ] && [ "${status[1]}" = 0 ]
}

lid_timeout_line() {
	lid_was_closed || return 0
	echo "LID CLOSED: the Mac's lid was closed during this run, and a sleeping Mac runs into time limits: run it again with the lid open"
}

# 0 when log $1 lists leaked instances and every one (lines matching $2 aside)
# is a sound stream or playback.
lid_leaks_are_sound() {
	local leaks
	leaks=$(grep '^Leaked instance:' "$1")
	[ -z "${2:-}" ] || leaks=$(echo "$leaks" | grep -vE "$2")
	[ -n "$leaks" ] && ! echo "$leaks" | grep -qvE "$LID_SOUND_RE"
}

lid_leak_check() {
	LID_LINE=""
	LID_RERUN=0
	lid_was_closed || return 0
	if lid_leaks_are_sound "$1" "${2:-}"; then
		LID_RERUN=1
		LID_LINE="LID CLOSED: the Mac's lid was closed during this run, the audio mixer stops with it, and every leaked object is a sound: run it again with the lid open"
	else
		LID_LINE="LID CLOSED: the Mac's lid was closed during this run: that explains leaked sounds only, not the other leaked objects"
	fi
}
