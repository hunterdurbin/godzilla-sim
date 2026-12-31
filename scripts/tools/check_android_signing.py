#!/usr/bin/env python3
"""Self-test of scripts/tools/android_signing.sh and its place in release.yml
(hunterdurbin/godzilla-sim-issue-tracker#429).

Two throwaway keystores made with the real keytool stand for the project's
key and another one; a stub apksigner prints what the real one prints.
`restore` passes with the right key only and leaves no file when it fails;
`check-apk` passes only when every signer is the expected certificate. No
failure prints the password. In release.yml the export-android job restores
the key, exports, checks the .apk and only then uploads it, and every job
that publishes waits for that job. ~7 s; needs a JDK (skipped without one,
except in CI).
"""
import base64
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
SCRIPT = os.path.join(REPO, "scripts/tools/android_signing.sh")
WORKFLOW = os.path.join(REPO, ".github/workflows/release.yml")
ALIAS = "godzilla-sim"
PASSWORD = "throwaway-secret-1"
FAILS = []

# Stands in for build-tools/<version>/apksigner: prints the file it is given
# (the "apk") and fails when that says it does not verify.
APKSIGNER = '''#!/bin/bash
[ "$1 $2" = "verify --print-certs" ] || { echo "unexpected: $*"; exit 3; }
cat "$3"
! grep -q "DOES NOT VERIFY" "$3"
'''


def check(label, cond, detail=""):
    if not cond:
        FAILS.append("%s%s" % (label, ("\n" + detail) if detail else ""))


def make_key(root, name):
    """A new keystore: its base64 text and its certificate's SHA-256."""
    path = os.path.join(root, name)
    env = dict(os.environ, KS_PASS=PASSWORD)
    store = ["-keystore", path, "-alias", ALIAS, "-storepass:env", "KS_PASS"]
    subprocess.run(["keytool", "-genkeypair", *store, "-keyalg", "RSA", "-dname", "CN=" + name],
                   check=True, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    cert = subprocess.run(["keytool", "-exportcert", *store], check=True, env=env,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout
    with open(path, "rb") as f:
        return base64.encodebytes(f.read()).decode(), hashlib.sha256(cert).hexdigest()


def test_script(root):
    right_key, right = make_key(root, "right")
    wrong_key, wrong = make_key(root, "wrong")
    tools = os.path.join(root, "sdk/build-tools/33.0.2")
    os.makedirs(tools)
    with open(os.path.join(tools, "apksigner"), "w") as f:
        f.write(APKSIGNER)
    os.chmod(os.path.join(tools, "apksigner"), 0o755)

    def run(command, target, **changes):
        env = dict(os.environ, ANDROID_HOME=os.path.join(root, "sdk"), ANDROID_CERT_SHA256=right,
                   ANDROID_KEYSTORE_BASE64=right_key, GODOT_ANDROID_KEYSTORE_DEBUG_USER=ALIAS,
                   GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=PASSWORD)
        env.update(changes)
        p = subprocess.run(["bash", SCRIPT, command, target], env=env, text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        check("%s: the password is not printed" % command, PASSWORD not in p.stdout, p.stdout)
        return p.returncode, p.stdout

    # A Preview build: any key but the project's (here "wrong"), secrets of its own.
    other = {"ANDROID_CERT_SHA256": "", "ANDROID_CERT_NOT_SHA256": wrong, "KEY_SECRETS": "PREVIEW_KEYSTORE"}
    out_path = os.path.join(root, "restored.keystore")
    rc, out = run("restore", out_path, **other)
    check("restore, any key but one: passes and names the certificate", rc == 0 and right in out, out)
    signed_with = dict(other, GODOT_ANDROID_KEYSTORE_DEBUG_PATH=out_path)
    rc, out = run("restore", out_path)
    check("restore, right key: passes", rc == 0 and os.path.exists(out_path), out)
    if os.path.exists(out_path):
        check("restore: only the owner reads the file", os.stat(out_path).st_mode & 0o077 == 0)
        os.remove(out_path)

    for label, says, changes in (
            ("no key secret", "ANDROID_KEYSTORE_BASE64", {"ANDROID_KEYSTORE_BASE64": ""}),
            ("no password secret", "ANDROID_KEYSTORE_PASSWORD", {"GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD": ""}),
            ("another key", wrong, {"ANDROID_KEYSTORE_BASE64": wrong_key}),
            ("not a keystore", "can't be read", {"ANDROID_KEYSTORE_BASE64": "bm90IGEga2V5"}),
            ("not base64", "not base64", {"ANDROID_KEYSTORE_BASE64": "%%%%"}),
            ("wrong password", "can't be read", {"GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD": "nope-nope"}),
            ("another alias", "no key under the alias 'other'", {"GODOT_ANDROID_KEYSTORE_DEBUG_USER": "other"}),
            ("no expected certificate", "ANDROID_CERT_SHA256", {"ANDROID_CERT_SHA256": ""}),
            ("both certificates", "Set one of", {"ANDROID_CERT_NOT_SHA256": wrong}),
            ("the project's own key", "the project's own Android key", dict(other, ANDROID_KEYSTORE_BASE64=wrong_key)),
            ("no key secret of another name", "PREVIEW_KEYSTORE_BASE64", dict(other, ANDROID_KEYSTORE_BASE64="")),
            ("no password of another name", "PREVIEW_KEYSTORE_PASSWORD",
             dict(other, GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=""))):
        rc, out = run("restore", out_path, **changes)
        check("restore, %s: fails and says why" % label, rc == 1 and says in out, out)
        check("restore, %s: points at the docs" % label, "docs/agents/releasing.md" in out, out)
        check("restore, %s: leaves no file" % label, not os.path.exists(out_path))
    run("restore", out_path, **other)

    apk = os.path.join(root, "app.apk")
    line = "Signer #%d certificate DN: CN=x\nSigner #%d certificate SHA-256 digest: %s\n"
    rotated = "Signer (minSdkVersion=33, maxSdkVersion=2147483647) certificate SHA-256 digest: %s\n"
    for label, text, passes in (
            ("right key", line % (1, 1, right), True),
            ("another key", line % (1, 1, wrong), False),
            ("a second signer", line % (1, 1, right) + line % (2, 2, wrong), False),
            ("another key on newer Android", line % (1, 1, right) + rotated % wrong, False),
            ("unsigned", "DOES NOT VERIFY\nERROR: Missing META-INF/MANIFEST.MF\n", False),
            ("no certificate named", "Verifies\n", False)):
        with open(apk, "w") as f:
            f.write(text)
        rc, out = run("check-apk", apk)
        check("check-apk, %s: %s" % (label, "passes" if passes else "fails"),
              rc == (0 if passes else 1), out)
        rc, out = run("check-apk", apk, **signed_with)
        check("check-apk, any key but one, %s: %s" % (label, "passes" if passes else "fails"),
              rc == (0 if passes else 1), out)
    with open(apk, "w") as f:
        f.write(line % (1, 1, wrong))
    with open(os.path.join(root, "wrong"), "rb") as f, open(out_path, "wb") as g:
        g.write(f.read())
    rc, out = run("check-apk", apk, **signed_with)
    check("check-apk, signed with the project's own key: fails", rc == 1 and "project's own" in out, out)
    rc, out = run("check-apk", apk, **dict(signed_with, GODOT_ANDROID_KEYSTORE_DEBUG_PATH=""))
    check("check-apk, no keystore to compare with: fails", rc == 1 and "can't be read" in out, out)
    os.remove(apk)
    rc, out = run("check-apk", apk)
    check("check-apk, no file: fails", rc == 1, out)
    with open(apk, "w") as f:
        f.write(line % (1, 1, right))
    rc, out = run("check-apk", apk, ANDROID_CERT_SHA256="")
    check("check-apk, no expected certificate: fails", rc == 1, out)
    rc, out = run("check-apk", apk, ANDROID_HOME=os.path.join(root, "none"), PATH="/usr/bin:/bin")
    check("check-apk, no apksigner: fails", rc == 1 and "apksigner" in out, out)


def jobs_of(workflow):
    """The text of each job of a workflow file, by its id."""
    return dict(re.findall(r"^  ([\w-]+):\n((?:(?:    .*)?\n)+)", workflow[workflow.index("\njobs:"):], re.M))


def test_workflow():
    with open(WORKFLOW, encoding="utf-8") as f:
        text = f.read()
    jobs = jobs_of(text)
    job = jobs.get("export-android", "")
    steps = ["android_signing.sh restore", "--export-debug", "android_signing.sh check-apk",
             "actions/upload-artifact"]
    at = [job.find(step) for step in steps]
    check("release.yml: export-android restores the key, exports, checks, then uploads",
          -1 not in at and at == sorted(at), str(list(zip(steps, at))))

    def waits_for_android(name):
        needs = re.search(r"^    needs: \[?([^\]\n]*)", jobs[name], re.M)
        names = [n.strip() for n in needs.group(1).split(",")] if needs else []
        return "export-android" in names or any(waits_for_android(n) for n in names)

    for name in jobs:
        if re.search(r"docker push|action-gh-release|ssh-action", jobs[name]):
            check("release.yml: %s publishes, so it waits for export-android" % name, waits_for_android(name))
    check("release.yml: create-release is recognized as publishing",
          "action-gh-release" in jobs.get("create-release", ""))


def main():
    test_workflow()
    if not shutil.which("keytool") or subprocess.run(["keytool", "-help"], capture_output=True).returncode != 0:
        if os.environ.get("GITHUB_ACTIONS") == "true":
            FAILS.append("keytool not found")
        else:
            print("check_android_signing: no JDK (keytool), skipping the key cases (CI runs them)")
    else:
        root = tempfile.mkdtemp(prefix="check_android_signing.")
        try:
            test_script(root)
        finally:
            shutil.rmtree(root, ignore_errors=True)
    if FAILS:
        for f in FAILS:
            print("check_android_signing: FAIL %s" % f)
        return 1
    print("check_android_signing: all cases pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
