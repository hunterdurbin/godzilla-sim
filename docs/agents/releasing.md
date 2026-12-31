# Releasing: when a build can go out

There are two kinds of release (`GLOSSARY.md` § Releases), told apart by the
version. The tag is `v` plus the version (`.github/workflows/release.yml`).

| Kind | Version |
|---|---|
| Unstable build | `X.Y.Z-unstable.N` |
| Stable release | `X.Y.Z-release`, or `X.Y.Z-release-hotfix.N` |

A Preview build is no release and is offered to nobody (§ Preview builds).

Use no other form: the workflow would publish it as a stable release, but the
in-game updater can't read it, so nobody is offered it.

**Are we ready?** `python3 scripts/tools/release_check.py [unstable|stable]`.

## Release-critical tickets

| Label | Holds back | `Release:` line |
|---|---|---|
| `critical:unstable` | every build, stable releases too | `Release: critical for any build, <why>.` |
| `critical:stable` | the next stable release | `Release: critical for stable, <why>.` |
| neither | nothing | `Release: not critical, <why>.` |

A ticket has one of the two labels or neither, never both.

**Critical for any build:** in normal play a player could meet

- a crash, a hang, or a match that can't start or finish;
- a deck, save or replay that was already saved being lost or damaged;
- cheating or a security problem;
- something that worked in the last build and now doesn't.

**Critical for stable:** in normal play a player could meet

- a card or rule that gives the wrong result;
- a feature the game offers that doesn't work or shows wrong information (a
  replay that is never saved counts here);
- text that can't be read, or in the wrong language in a way that stops
  someone playing.

**Not critical:** weak bot play, a missing convenience, a small display
problem the player can work around, code tidy-ups, test-only problems.

Judge only what a player can reach in that kind of build. A part that isn't
built yet doesn't count, nor does the dedicated server while
`USE_DEDICATED_SERVER` is false. No build offers All Together until it is ready
(hunterdurbin/godzilla-sim-issue-tracker#406 hid it in stable releases,
hunterdurbin/godzilla-sim-issue-tracker#461 in unstable builds too; only a run
from the editor offers it), so its tickets are not critical unless they affect
Head-to-head.

## Who decides

- **Whoever opens a ticket judges it** then and there: the label, if any, and
  the `Release:` line as the last line of the body. That holds for a ticket in
  `needs-triage` too: whether to do it is a separate question.
- An agent that finds a ticket judged too low raises it and says why in a
  comment. **Only the user lowers one:** no agent removes a critical label from
  an open ticket or replaces it with the weaker one.
- The user may label any ticket they want in a certain release.
- A track gets neither label nor line; its sub-issues do.
- A problem noticed without a ticket is invisible to the check: open one.

## Android signing key

Android installs an update only over an app signed with the same key, so every
Android build, stable and unstable, is signed with the project's one key.
**Never replace it with a new key:** no installed app could update any more.
Players would have to uninstall, which deletes their decks, saves and replays.

- **Where it is:** the user keeps the keystore and its password in a safe place
  of their own, outside GitHub, as a stored secret can't be read back. The
  release workflow reads them from two repository secrets,
  `ANDROID_KEYSTORE_BASE64` (the keystore, `base64`) and
  `ANDROID_KEYSTORE_PASSWORD`. Only the user sets these. The key never goes
  into the repo, a log, a ticket or a PR.
- **Its alias must be `godzilla-sim`**, the name `release.yml` asks for. To
  rename it in the keystore (this keeps the key; keytool asks for the
  password): `keytool -changealias -keystore <file> -alias <old name>
  -destalias godzilla-sim`. `keytool -list -keystore <file>` shows the name.
- **What the workflow checks** (`release.yml` § export-android, through
  `scripts/tools/android_signing.sh`): the stored key is there and its
  certificate has the fingerprint in `ANDROID_CERT_SHA256`, then the finished
  `.apk` carries that certificate alone. If not, nothing is published for any
  platform.
- **When it fails:** the message says what is missing or wrong. Store the
  secrets again from the user's copy. Never change `ANDROID_CERT_SHA256` to
  make it pass: it is the certificate of the published builds.

## Preview builds

An Android app of an open PR, to try the change on a phone before it merges
(`.github/workflows/preview.yml`, hunterdurbin/godzilla-sim-issue-tracker#482).

**Use it:**

1. Add the `preview` label to the PR in `hunterdurbin/godzilla-sim`. It builds
   at once, without waiting for the tests, and again after every push. PRs from
   forks never build.
2. Open the link in the PR's comment on the phone and install. The comment
   names the commit. The app is "Godzilla Sim Preview", beside the stable and
   unstable ones and with its own data; a new preview installs over the last
   one and keeps that data.
3. For your decks: Deck Builder → Export All Decks in the usual app copies them
   to the clipboard, then Import All Decks in the preview.
4. Take the label off, or close the PR: the download goes.

**Good to know:**

- There is one download for all PRs, the newest build. When a link has stopped
  working, another PR's preview took its place: take the label off and add it
  again.
- GitHub starts nothing for a PR with a merge conflict. Solve it first; while
  it lasts, taking the label off removes nothing either (closing the PR later
  without a conflict, or the next preview, does).
- Online, a preview meets only the same preview. Its matches are not uploaded
  as stats.
- The key is its own, in the secrets `PREVIEW_KEYSTORE_BASE64` and
  `PREVIEW_KEYSTORE_PASSWORD` (alias `godzilla-sim-preview`), and only the user
  sets them. Losing it costs little: store a new one, then uninstall the
  preview app once and install it again. Never store the project's key there.
- The "Android Preview" preset carries the same version as the others (step 3
  below raises it too); the build replaces it with
  `X.Y.Z-preview.<PR>.<build>`.

**Set up once** (done 2026-12-30; only if the label, tag or release is ever
lost): the `preview` label, then the tag, then the release that holds the
download, published (not a draft), as a pre-release and never the latest.

    git push origin 45d49de28f4942c1b3d3f8146e26f170bbc015b9:refs/tags/preview
    gh release create preview --repo hunterdurbin/godzilla-sim --verify-tag \
      --prerelease --latest=false --title "Preview build (for testing only)" \
      --notes-file <file with the text below>

The tag is on the repo's first commit on purpose. GitHub lists releases by the
date of their commit, and SideStore's source takes the first one listed: a
newer commit would hide the unstable build from iPhones. So the workflow never
makes this release itself, and fails when it is missing. It never edits the
text either:

> **Not the version to play on.** To play the game, get the newest version from the [Releases page](https://github.com/hunterdurbin/godzilla-sim/releases).
>
> This is an Android test build of a change that isn't finished yet. It's here so the change can be tried on a real phone before it goes into the game. It may be broken, and the change may never be released.
>
> **If you're testing it**
> - It installs as a separate app, "Godzilla Sim Preview", next to your normal one. Your decks, saves and replays in the normal app aren't touched.
> - To bring your decks over, use **Export All Decks** in the normal app's Deck Builder, then **Import All Decks** in the preview.
> - Online, you can only play against someone on the same preview build.
> - The file below is replaced by each new preview and removed when testing ends, so there may be nothing to download.
> - The number after `pr` in the file name is the [pull request](https://github.com/hunterdurbin/godzilla-sim/pulls) being tested. Please leave feedback there.

## Checklist

1. `release_check.py` for that kind reports nothing but the version.
2. Read the open reports in `hunterdurbin/godzilla-sim`: the game's Report Bug
   button opens them there, where no label is checked. A real problem gets a
   tracker ticket, judged like any other. If the script says the last Nightly
   Sim is red, read that too (`tests/sim/README.md` § Nightly sweep): changed
   results are fine when intended, a crash or stall gets a ticket.
3. Raise the version in a PR: `config/version` in `project.godot` and every
   version field in `export_presets.cfg`. Only the version keeps different
   builds from playing each other online.
4. On the merged version, play a short online match on two machines, including a reconnect and
   rejoining after an app restart. Always for a stable release; for an unstable
   build when online code changed since the last one (the script says so).
5. Run `release_check.py` again: ready. It prints the commit it checked. If
   that is not the commit the match was played on, `main` has moved: play the
   match again on the new one.
6. The user says go. Tag that commit, not whatever `main` is by then:
   `git tag v<version> <commit>`. Pushing the tag builds and publishes the
   release.
7. iPhone and iPad: the workflow builds no `.ipa`. Build it on a Mac with
   `build_ios.sh` (`--unstable` for an unstable build), upload it to the GitHub
   release, then run `gh workflow run update-sidestore-source.yml`. Without it
   SideStore offers nothing new and those players can't join updated ones
   online.
