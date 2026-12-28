#!/bin/bash
# The signing key of the Android builds, for release.yml § export-android
# (hunterdurbin/godzilla-sim-issue-tracker#429). Android installs an update
# only over an app signed with the same key: docs/agents/releasing.md
# § Android signing key.
#
# Usage: scripts/tools/android_signing.sh restore <keystore>
#        scripts/tools/android_signing.sh check-apk <apk>
#   restore    write the stored key to <keystore>, after checking that it
#              opens and is the expected one. No file is left on failure.
#   check-apk  check that <apk> is signed, with the expected key only.
#
# Environment:
#   ANDROID_CERT_SHA256         the expected certificate's SHA-256, 64
#                               lowercase hex digits
#   ANDROID_KEYSTORE_BASE64     (restore) the keystore, base64
#   GODOT_ANDROID_KEYSTORE_DEBUG_USER, GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD
#                               (restore) its alias and password, in the
#                               variables Godot's debug export reads
#   ANDROID_HOME                (check-apk) the SDK whose newest build-tools
#                               hold apksigner; else the one on PATH
#
# Bash, a JDK and the Android SDK only: the CI image has no Python.
# Exit status: 0 = good, 1 = not. Self-test: check_android_signing.py.
set -u -o pipefail

fail() {
	local prefix="ERROR: "
	[ "${GITHUB_ACTIONS:-}" = "true" ] && prefix="::error title=Android signing::"
	echo "$prefix$1 See docs/agents/releasing.md, Android signing key."
	exit 1
}

sha256() {
	if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi | cut -d ' ' -f 1
}

restore() {
	local keystore="$1" problem="" found
	[ -n "${ANDROID_KEYSTORE_BASE64:-}" ] \
		|| fail "The repository secret ANDROID_KEYSTORE_BASE64 is not set. Store the project's Android key before releasing."
	[ -n "${GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD:-}" ] \
		|| fail "The repository secret ANDROID_KEYSTORE_PASSWORD is not set. Store the Android key's password before releasing."

	umask 077
	if ! printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 -d > "$keystore" 2> /dev/null || [ ! -s "$keystore" ]; then
		problem="The secret ANDROID_KEYSTORE_BASE64 is not base64."
	elif ! keytool -list -keystore "$keystore" -storepass:env GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD > /dev/null 2>&1; then
		problem="The stored Android key can't be read: the keystore or its password is wrong."
	# Hashing the exported certificate gives its fingerprint; keytool prints
	# its errors to stdout, where they would be hashed, so pipefail decides.
	elif ! found="$(keytool -exportcert -keystore "$keystore" -alias "${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-}" \
			-storepass:env GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD 2> /dev/null | sha256)"; then
		problem="The stored keystore opens but has no key under the alias '${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-}'. Rename the key's alias in it and store it again."
	elif [ "$found" != "$ANDROID_CERT_SHA256" ]; then
		problem="The stored Android key is not the one that signed the published builds: its certificate is $found, expected $ANDROID_CERT_SHA256."
	fi
	if [ -n "$problem" ]; then
		rm -f "$keystore"
		fail "$problem"
	fi
	echo "Android signing key restored, certificate $found"
}

find_apksigner() {
	local newest
	newest="$(printf '%s\n' "${ANDROID_HOME:-}"/build-tools/*/apksigner | sort -V | tail -n 1)"
	if [ -x "$newest" ]; then echo "$newest"; else command -v apksigner; fi
}

check_apk() {
	local apk="$1" apksigner output signers
	[ -f "$apk" ] || fail "$apk does not exist."
	apksigner="$(find_apksigner)" || fail "apksigner not found, so $apk can't be checked."
	output="$("$apksigner" verify --print-certs "$apk" 2>&1)" \
		|| { echo "$output"; fail "$apk is not properly signed."; }
	# One line per signer; an .apk with a rotated key has one per Android range.
	signers="$(sed -n 's/^.*certificate SHA-256 digest: //p' <<< "$output" | sort -u)"
	[ "$signers" = "$ANDROID_CERT_SHA256" ] \
		|| { echo "$output"; fail "$apk is not signed with the project's Android key alone (certificate $ANDROID_CERT_SHA256), so it would not update installed apps."; }
	echo "$apk is signed with the expected certificate $signers"
}

if [ "$#" -ne 2 ]; then
	sed -n '2,/^set -u/{/^set -u/d;p;}' "$0"
	exit 1
fi
[[ "${ANDROID_CERT_SHA256:-}" =~ ^[0-9a-f]{64}$ ]] \
	|| fail "ANDROID_CERT_SHA256 must be the expected certificate's SHA-256, 64 lowercase hex digits."
case "$1" in
	restore) restore "$2" ;;
	check-apk) check_apk "$2" ;;
	*) fail "Unknown command '$1'." ;;
esac
