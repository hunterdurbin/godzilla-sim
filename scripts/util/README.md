# scripts/util/ — small dependency-light helpers

| File | Role |
|---|---|
| `bug_report.gd` | `BugReport.build_body(board)` — builds the markdown diagnostic body (mode, turn/phase, per-player board state, last 50 log lines) for the in-game bug-report button |
| `fuzzy_match.gd` | `FuzzyMatch.score(needle, haystack)` — VSCode-style subsequence fuzzy scorer (word-boundary/consecutive/case bonuses; -1 = no match); used by the deck list and bot pool searches |
| `app_quit.gd` | `AppQuit.quit(tree, code)` — the one way the app, the server and the test drivers quit (`scripts/tools/check_bare_quit.py`): releases SfxManager's and MusicManager's playbacks (`release_playbacks`), waits for the mixer to drop every one not yet freed, those stopped just before included (each recorded at its start by `track_playback`): no minimum wait, 1 s at most (a playback still registered at quit leaks an `AudioStreamPlaybackWAV` + `AudioStreamWAV`; hunterdurbin/godzilla-sim-issue-tracker#313), then quits. A second call starts no second wait; the highest exit code wins. `finish_first(unfinished, stall_ms)` registers something else every quit waits for meanwhile (a host's last sends): it says how much is left, and the wait ends at 0 or once that has not changed for `stall_ms`; nothing unfinished costs no wait. `is_quitting()` (no new sounds after it); `release_audio()` for a quit that cannot wait (UpdateInstaller.restart) |
| `number_format.gd` | `NumberFormat.thousands(value)` — the one comma thousands-separator formatter (negatives, any int) for CP and threat displays; not locale-aware by design |
| `card_search.gd` | `CardSearch.parse(raw)` / `matches(card, criteria, printing = "en")` — the one card search (comma AND, `!` negate, `cp>2000`-style compares, plain-substring fuzzy over the name and the card text, each in English and in the shown language (a keyword's `<>` left out of the translated text), id, traits with their search aliases, common names); used by the deck builder pool and the F4 board editor pool |
| `search_text.gd` | `SearchText.fold(text)` — text as a typed search compares it, on both sides: no case, full-width characters as half-width, hiragana as katakana (`CardSearch`); `same_width(text)` keeps the case (the deck builder's sort by name) |
| `ui_font.gd` | `UiFont.emboldened(font, amount)` — the theme's font in a heavier weight, its Japanese fallback included (`assets/ui/fonts/README.md`) |

Rule of thumb: something belongs here only if it has no domain home and at
most trivial dependencies.
