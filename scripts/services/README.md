# scripts/services/ — app/platform services

Autoloaded singletons for everything that isn't gameplay: content delivery,
telemetry, updates, input mode.

| File | Role |
|---|---|
| `artwork_downloader.gd` | **Autoload `ArtworkDownloader`** — downloads per-locale card art from `https://api.godzillatcg.com` (single `GET /media/by-number/<n>?locale=` or batch-zip `POST /media/by-number/batch`) into `user://CardContent/Artwork/<locale>/<set>/`; cache counting/clearing; `apply_fix_pool()` invalidates stale art via `CardArtworkFixPool` (`scripts/cards/pools/`); signals `progress_updated`, `download_complete` |
| `stats_uploader.gd` | **Autoload `StatsUploader`** — POSTs the full game-result payload (players, decks, final board) to `https://api.godzillatcg.com/game-results` after online matches, one retry; never from a Preview build. MatchHost is its one caller (once per match, where the board reports it: `scripts/session/README.md` § The host's match flow) and hands it everything the game state does not hold (`details`: format, visibility, reporter, decks). `win_condition` is `disconnect`, `invasion`, `counter`, `counter_point`, `concede`, `no_strategies`, `inherited_life` or, for any other reason, the raw `STR_LOG_REASON_*` key; the schema is godzilla-api `cards/design/game_results.go`, which lacks `counter_point` so far (hunterdurbin/godzilla-sim-issue-tracker#236 tracks it) |
| `update_checker.gd` | **Autoload `UpdateChecker`** — GitHub Releases check on startup; `find_offers()` builds `pending_update` = `{current, same_channel, channel_switch}` (see Channels below), each offer carrying `url`/`size`/`sha256` (from the asset `digest`); `skip_key()` for "Skip This Version"; `recheck()` after the opt-in toggle changes; signal `update_available(update)`; `is_unstable_build()` is true for an `-unstable.N` version or any run from the editor (nothing in the game asks it now: it is kept so that a mode that is not ready can be offered in unstable builds again, `AllTogetherSetup.is_offered()`); `offers_developer_tools()` is the one answer to "are the developer tools (F4 board editor, F3 nav overlay) offered" (runs from the editor only, never an export; not `OS.is_debug_build()`, true in a debug export too), and All Together is offered by the same answer; boots `UpdateInstaller.cleanup_leftovers()` |
| `update_installer.gd` | **`UpdateInstaller`** (not an autoload; the main-menu update dialog creates it) — in-app updater for desktop zip builds and the Android `.apk`. See below |
| `touch_helper.gd` | **Autoload `TouchHelper`** — `is_touch_device()` (runtime touch-vs-mouse tracking, forced on mobile, `--mobile` CLI override); bridges Android back button to `ui_cancel` |

These talk to `GameSettings` for preferences (locales, applied fixes,
opt-outs) and never to the game engine directly.

## Channels

Tags look like `v<major>.<minor>.<patch>-unstable.N`, `-release`, or
`-release-hotfix.N`.

- **Release builds** are offered the newest newer release or hotfix. They
  never see unstable builds.
- **Unstable builds** are offered the newest newer unstable build, in any
  series (`0.1.12-unstable.13` → `0.1.13-unstable.1`).
- **Stable switch.** Unstable builds are also offered the newest stable
  release whose `major.minor.patch` is at least their own: the series they
  were heading toward, or a later one (never an older one, which would be a
  downgrade). The dialog shows "Switch to Stable" alongside "Update Now".
- **Opt-in unstable.** Release builds with Options → Advanced → "Receive
  Unstable Updates" (`GameSettings.receive_unstable_updates`, shown only on
  release builds) are also offered the newest unstable build of a *later*
  series, as "Switch to Unstable". An unstable build of their own series
  predates its release, so it is never offered. After switching, the build
  is unstable and the unstable rules apply, including being offered stable
  again.
- **Data on a switch.** Desktop zip builds of both channels share one
  `user://` dir (same `config/name`, no custom user dir), so a switch keeps
  decks, settings and saves. Flatpak and Android channels have separate app
  ids and sandboxes, so the dialog warns that data won't carry over
  (`channel_switch_keeps_data()`). An export/import tool for those platforms
  is a planned follow-up.
- **Skipping.** "Skip This Version" stores the tags of every offer shown.
  The dialog comes back as soon as either offer changes.
- **Preview builds** (`X.Y.Z-preview.<PR>.<build>`, `is_preview_build()`) are
  offered nothing, and their release, tagged `preview`, is offered to nobody:
  `parse_version()` reads neither.
- **No prompts:** iOS (SideStore delivers its updates) and Web.

## In-app updates (`UpdateInstaller`)

"Update Now" installs in place when `UpdateInstaller.can_self_update()` is
true. That means an exported Windows/macOS/Linux zip build, outside Flatpak,
whose install dir is writable, or an exported Android build (§ Android).
`can_install(offer)` adds the offer: on Android the other channel is a separate
app, so it stays in the browser. Every other case (Flatpak, iOS, editor,
read-only dir, or any install failure) falls back to opening the download in
the browser.

**macOS App Translocation.** A quarantined, ad-hoc-signed bundle launched
from where it was unzipped (e.g. `~/Downloads`) runs from a read-only nullfs
mount at `$TMPDIR/AppTranslocation/<UUID>/d/X.app`. `install_target()` maps
that back to the original bundle via the `mount` table
(`translocated_original()`), so the swap targets the real install. The
replacement bundle is written by the game (no quarantine xattr), so the
relaunched build isn't translocated again. The table keeps the path the bundle
was opened from: once the player has moved it, `can_replace()` and `swap_in()`
refuse, and the update goes through the browser.

1. **Download.** Fetch the platform zip to `<install dir>/.update_staging/pkg.zip`.
   Staging lives next to the install, so the final rename stays on one filesystem.
2. **Verify.** Check the size, and the sha256 when GitHub supplies a `digest`.
3. **Extract.** Unpack with `ZIPReader`, rejecting unsafe paths, then restore
   exec bits (ZIPReader drops Unix modes).
4. **Swap.** On "Restart Now", move the target (the exe, or the `.app` bundle
   on macOS) into `.update_staging/replaced/`, then move the payload to its
   final path. Roll back every move if one fails. Then relaunch (`open -n` on
   macOS, `create_process` elsewhere) and quit.
   - **Final path, same channel:** the running file's own path, so a renamed
     exe keeps its name.
   - **Final path, channel switch:** the payload's own name
     (`godzilla_tcg_sim.exe` / `.app`) in the same dir. A stale copy already
     at that name is moved aside first.
5. **Cleanup.** On the next boot, `cleanup_leftovers()` deletes the staging dir
   (including whatever was replaced), plus any legacy `<target>.old`.

The swap waits until the restart click on purpose. Godot reads the PCK lazily
by path, so once the running exe or bundle has been replaced, any resource that
isn't cached yet would load from the wrong file.

**Android.** Steps 1, 2 and 5 are the same, with `user://.update_staging/update.apk`
as the file; there is no extract or swap. "Install" (`open_package()`) hands the
file to Android's installer, which asks the player, and the game keeps running:
the dialog stays, and "Install" opens the same file again after a cancel there.
If Android opens nothing for it, the dialog offers the browser download. What it
rests on (Godot 4.6):

- `OS.shell_open()` with an absolute path goes through Godot's own FileProvider
  (`GodotIO.openURI`), which covers the app's files folder (`user://`) and takes
  the MIME type from the `.apk` extension.
  The exported manifest gives a second provider (androidx.startup) the same
  authority; Android uses the first one listed, which is Godot's FileProvider.
- The presets of the stable and unstable Android builds ask for `android.permission.REQUEST_INSTALL_PACKAGES`
  (`permissions/custom_permissions`). Without it Android's installer closes at
  once and reports nothing to the game. The preset's own `install_packages` is
  another permission, for system apps only.
- The first time, Android asks the player to allow installs from the game. Some
  versions close the game when that is allowed; the installer works from its own
  copy of the file.
- The new `.apk` must carry the installed one's key
  (`docs/agents/releasing.md` § Android signing key).

Flatpak users still update through the browser. Flathub distribution (which
handles updates itself) is a planned follow-up.
