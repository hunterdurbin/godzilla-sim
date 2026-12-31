#!/bin/bash
# The signing key of the Android builds, for release.yml § export-android
# (hunterdurbin/godzilla-sim-issue-tracker#429) and preview.yml § export
# (hunterdurbin/godzilla-sim-issue-tracker#482). Android installs an update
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
#   Exactly one of these, a certificate's SHA-256 in 64 lowercase hex digits:
#   ANDROID_CERT_SHA256         the expected one: no other key will do
#   ANDROID_CERT_NOT_SHA256     (Preview builds) the project's, which must not
#                               sign: any other key will do, and check-apk
#                               expects the one in the keystore Godot signed
#                               with, GODOT_ANDROID_KEYSTORE_DEBUG_PATH
#   ANDROID_KEYSTORE_BASE64     (restore) the keystore, base64
#   GODOT_ANDROID_KEYSTORE_DEBUG_USER, GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD
#                               its alias and password, in the variables
#                               Godot's debug export reads
#   KEY_SECRETS                 how the messages name the repository secrets:
#                               <this>_BASE64 and <this>_PASSWORD
#                               (default ANDROID_KEYSTORE)
#   ANDROID_HOME                (check-apk) the SDK whose newest build-tools
#                               hold apksigner; else the one on PATH
#
# Bash, a JDK and the Android SDK only: the CI image has no Python.
# Exit status: 0 = good, 1 = not. Self-test: check_android_signing.py.
set -u -o pipefail
KEY_SECRETS="${KEY_SECRETS:-ANDROID_KEYSTORE}"

fail() {
	local prefix="ERROR: "
	[ "${GITHUB_ACTIONS:-}" = "true" ] && prefix="::error title=Android signing::"
	echo "$prefix$1 See docs/agents/releasing.md, Android signing key."
	exit 1
}

sha256() {
	if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi | cut -d ' ' -f 1
}

# cert_of <keystore>: the SHA-256 of the certificate under the alias. Hashing
# the exported certificate gives it; keytool prints its errors to stdout, where
# they would be hashed, so pipefail decides.
cert_of() {
	keytool -exportcert -keystore "$1" -alias "${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-}" \
		-storepass:env GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD 2> /dev/null | sha256
}

restore() {
	local keystore="$1" problem="" found
	[ -n "${ANDROID_KEYSTORE_BASE64:-}" ] \
		|| fail "The repository secret ${KEY_SECRETS}_BASE64 is not set. Store the Android key first."
	[ -n "${GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD:-}" ] \
		|| fail "The repository secret ${KEY_SECRETS}_PASSWORD is not set. Store the Android key's password first."

	umask 077
	if ! printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 -d > "$keystore" 2> /dev/null || [ ! -s "$keystore" ]; then
		problem="The secret ${KEY_SECRETS}_BASE64 is not base64."
	elif ! keytool -list -keystore "$keystore" -storepass:env GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD > /dev/null 2>&1; then
		problem="The stored Android key can't be read: the keystore or its password is wrong."
	elif ! found="$(cert_of "$keystore")"; then
		problem="The stored keystore opens but has no key under the alias '${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-}'. Rename the key's alias in it and store it again."
	elif [ "$found" = "${ANDROID_CERT_NOT_SHA256:-}" ]; then
		problem="${KEY_SECRETS}_BASE64 holds the project's own Android key, which must not sign this build."
	elif [ -n "${ANDROID_CERT_SHA256:-}" ] && [ "$found" != "$ANDROID_CERT_SHA256" ]; then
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
	local apk="$1" expected="${ANDROID_CERT_SHA256:-}" apksigner output signers
	[ -f "$apk" ] || fail "$apk does not exist."
	if [ -z "$expected" ]; then
		expected="$(cert_of "${GODOT_ANDROID_KEYSTORE_DEBUG_PATH:-}")" \
			|| fail "The key in GODOT_ANDROID_KEYSTORE_DEBUG_PATH can't be read, so $apk can't be checked."
		[ "$expected" != "$ANDROID_CERT_NOT_SHA256" ] \
			|| fail "$apk was exported with the project's own Android key, which must not sign this build."
	fi
	apksigner="$(find_apksigner)" || fail "apksigner not found, so $apk can't be checked."
	output="$("$apksigner" verify --print-certs "$apk" 2>&1)" \
		|| { echo "$output"; fail "$apk is not properly signed."; }
	# One line per signer; an .apk with a rotated key has one per Android range.
	signers="$(sed -n 's/^.*certificate SHA-256 digest: //p' <<< "$output" | sort -u)"
	[ "$signers" = "$expected" ] \
		|| { echo "$output"; fail "$apk is not signed with the expected Android key alone (certificate $expected), so it would not update installed apps."; }
	echo "$apk is signed with the expected certificate $signers"
}

if [ "$#" -ne 2 ]; then
	sed -n '2,/^set -u/{/^set -u/d;p;}' "$0"
	exit 1
fi
# With both set the pair is too long, with neither it is empty: both fail.
[[ "${ANDROID_CERT_SHA256:-}${ANDROID_CERT_NOT_SHA256:-}" =~ ^[0-9a-f]{64}$ ]] \
	|| fail "Set one of ANDROID_CERT_SHA256 and ANDROID_CERT_NOT_SHA256, a certificate's SHA-256 in 64 lowercase hex digits."
case "$1" in
	restore) restore "$2" ;;
	check-apk) check_apk "$2" ;;
	*) fail "Unknown command '$1'." ;;
esac
