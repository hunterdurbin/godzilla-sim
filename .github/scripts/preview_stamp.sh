#!/bin/bash
# Give the checkout the version of a Preview build, for preview.yml § export
# (hunterdurbin/godzilla-sim-issue-tracker#482 row 7): project.godot's X.Y.Z
# with `-preview.<PR>.<build>`, in project.godot and in the "Android Preview"
# preset. The other presets keep theirs. Prints the version, and nothing else,
# on stdout.
#
# Usage: .github/scripts/preview_stamp.sh <PR number> <build number>
#
# Run in the repo root. Bash and awk only: the CI image has no Python.
# Exit status: 0 = done, 1 = not. Self-test: scripts/tools/check_preview_build.py.
set -eu -o pipefail

PRESET="Android Preview"
# Android refuses an app whose code is lower than the installed one's. Previews
# of any two PRs install over each other in either order, so all share one.
VERSION_CODE=1

fail() {
	echo "preview_stamp: $1" >&2
	exit 1
}

[[ "$#" -eq 2 && "$1" =~ ^[1-9][0-9]*$ && "$2" =~ ^[1-9][0-9]*$ ]] || fail "usage: preview_stamp.sh <PR number> <build number>"
current="$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)"
[[ "$current" =~ ^([0-9]+\.[0-9]+\.[0-9]+)- ]] || fail "project.godot's version '$current' is not X.Y.Z-<kind>"
version="${BASH_REMATCH[1]}-preview.$1.$2"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
sed "s/^config\/version=.*/config\/version=\"$version\"/" project.godot > "$work/project.godot"
awk -v name="name=\"$PRESET\"" -v version="$version" -v code="$VERSION_CODE" '
	/^\[preset\.[0-9]+\]$/ { section = substr($0, 2, length($0) - 2) }
	/^\[preset\./ { ours = (options != "" && $0 == options) }
	$0 == name { options = "[" section ".options]" }
	ours && /^version\/code=/ { print "version/code=" code; done++; next }
	ours && /^version\/name=/ { print "version/name=\"" version "\""; done++; next }
	{ print }
	END { exit done == 2 ? 0 : 1 }
' export_presets.cfg > "$work/export_presets.cfg" || fail "export_presets.cfg has no preset \"$PRESET\" with a version"
cat "$work/project.godot" > project.godot
cat "$work/export_presets.cfg" > export_presets.cfg
echo "$version"
