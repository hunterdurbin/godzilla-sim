# scripts/settings/ — user preferences

Two files. `volume_levels.gd` — `VolumeLevels`, the sound/music volume level table
(`COUNT`, `label(level)`, `step(level, d)`) every volume UI reads. `game_settings.gd` —
**autoload `GameSettings`**. Persists all user
preferences via ConfigFile at `user://settings.cfg`: player name, locale
(applies `TranslationServer.set_locale()` on boot), card-art locale,
auto-play toggles, visual/turn-indicator options, card-flight `animation_speed` (Off/Fast/Normal), sound/music volume, bot
difficulty/deck weights, applied artwork fixes, and the online reconnect
session (`save_reconnect_session()` / `has_valid_reconnect_session()`,
90-minute window; when it is saved and cleared: `scripts/session/README.md`
§ The host's match flow).

Also provides `pick_weighted_random_deck()` (bot deck sampling) and
`get_custom_base_path()` (per-OS custom-content dir: Android external
storage, iOS `~/Documents/custom`, else `user://custom`).

Call `GameSettings.save()` after mutating any persisted field — nothing
autosaves.

## Memory-only runs

`save()` writes every value held in memory, so a run that changes a setting
in memory only (a mobile UI test setting `use_mobile_layout`, a verify
scenario pinning `turn_outline_effect`) persists it into the real
settings.cfg the moment anything saves: a Sound press, a GamepadInput
rebind, a deck deletion. That is how the 2026-12-22 leak happened
(hunterdurbin/godzilla-sim-issue-tracker#308). While
`GameSettings.saves_disabled` is true every save is skipped with one log
line (`GameSettings: save skipped (saves_disabled): ...`) and settings.cfg
keeps what it held (hunterdurbin/godzilla-sim-issue-tracker#314). The flag
is never saved.

UI tests and verify drivers set it through `tests/ui/settings_override.gd`:
`SettingsOverride.enter_memory_only()` before the first override returns a
snapshot, `SettingsOverride.restore(snapshot)` puts the layout and the flag
back. The verify scenario driver enters it on every run, so scenarios need
nothing. `scripts/tools/check_settings_override_saves.py` enforces this in
`tests/ui/` and `.claude/skills/`. Unit suites restore what they change
instead. The settings.cfg guard (`tests/README.md` § settings.cfg guard)
stays the backstop.
