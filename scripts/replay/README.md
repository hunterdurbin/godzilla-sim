# scripts/replay/ — replays, saves, game log

The match-record domain: recording games, saving/loading state, and the
structured log both features share.

| File | Role |
|---|---|
| `replay_data.gd` | `ReplayData` — replay model + disk manager: per-turn full-state snapshots + log tokens under `user://replays/<version>/recent|favorites/` (max 50 recent, favorites exempt); `save_to_file`/`load_from_file`/`list_replays`/`toggle_favorite`; static `pending_replay` hands off to the viewer (`scenes/replay/ReplayViewer.tscn`); `flights_of(snapshot)` decodes a snapshot's recorded card flights (`[]` for a replay recorded before flights existed); `totals_of(snapshot, seat)` reads its recorded totals (§ Totals in replays); an All Together file (version 2, hunterdurbin/godzilla-sim-issue-tracker#344) adds `table`, `seat_count`, `format` and per-seat `bot_difficulties`, every seat's names / decks / PlayerState a per-snapshot `counter_opponent_id` and, when known, `human_seat` (hunterdurbin/godzilla-sim-issue-tracker#346); a file naming no table is Head-to-head, written key for key as version 1 |
| `replay_seats.gd` | `ReplaySeats` — pure seat questions the replay viewer asks of a replay (hunterdurbin/godzilla-sim-issue-tracker#346): `recorder_seat` (an All Together replay opens from its `human_seat`, else the seat no bot played; Head-to-head seat 0), `seat_count`, `display_names` (an All Together clash told apart, `GameLog.disambiguate` for no viewer), `standings(replay, snap)` (per seat: counter points, turn, first player, the counter opponent's VS, `is_isolated` from the snapshot via `GameState.is_isolated`; a snapshot before the counter choice names no opponent, so no one is isolated) and `play_from_here_save(replay, snap, seat)` (Head-to-head: the solo save as before; All Together: a full table save — table, counter opponent, per-seat bot difficulties with `seat` the one human and the vacated seat at a given difficulty, `human_seat`, format; no deck picks, a replay records none — for `LocalTableSetup.apply_save`) |
| `replay_recorder.gd` | `ReplayRecorder` — host-side capture: debounced per-frame snapshots + synchronous phase-boundary snapshots (a load that comes back to the pause after a phase's work records a plain one: Play From Here starts at a sub-phase's entry); `start()` → `finish(winner…)` → `save()`, and `export_compressed()` (the client's copy, gzip-compressed JSON); MatchHost runs the last three at the match end. Takes log tokens before `start()`: MatchHost opens it (`GameSession.open_replay_recorder`) before announcing the seed, so the replay records MatchHost's lines (seed, coin flip, first player chosen / drawn) too |
| `game_serializer.gd` | `GameSerializer` — (de)serializes PlayerState/GameState to card-ID dicts, shared by replays AND the save/load feature (`user://saves/<version>/…`, same recent/favorites scheme); `card_to_id`/`id_to_card` via `CardData.get_card_by_id()`; static `pending_load` handoff. A save holds every seat; one made at the pause after a phase's work has `sub_phase_done` (true), which the load goes on from (hunterdurbin/godzilla-sim-issue-tracker#417; a save without it runs its sub-phase from the entry); one made in a bot game has `bot_playstyle` (`GameSession.save_data`; -1 = automatic; hunterdurbin/godzilla-sim-issue-tracker#452); an All Together save adds `table`, `counter_opponent_id`, `bot_difficulties`, `format` and each seat's `deck_picks` (entries; hunterdurbin/godzilla-sim-issue-tracker#342), read back by the pure `deck_picks_from_save` (`LocalTableSetup.apply_save` puts them into DecklistManager), a seat with counter points its `counter_points` (hunterdurbin/godzilla-sim-issue-tracker#268), and `human_seat` (the human's seat, read by `human_seat_of_save`: the key, else the first seat no bot played, else 0; Extras' Load and `local_table_from_save` seat the human there; hunterdurbin/godzilla-sim-issue-tracker#346). Absent keys read as Head-to-head, so a Head-to-head save is unchanged. `local_table_from_save` rebuilds an All Together save's `LocalTableSetup` for Extras' load; `save_metadata` names every seat and the table for the save lists |
| `game_log.gd` | `GameLog` — structured log tokens (static constructors like `played_battle`, `invaded`, `counter_succeeded`) + locale-aware BBCode `render()` so each client renders the shared log in its own language; also chat BBCode. Loads effect icons from `res://assets/effects/icons/<en\|ja>/…`. Engine tokens carry the optional cause-scope fields `eid` / `cause` / `from` (and `result` on `ability_resolved`), stamped by `CauseScope` (ADR 0007); a token without `cause` sits at depth 0. `render(token, viewer_seat)` reads "You" for the viewer's seat (`NO_VIEWER` in replays); `KIND_BY_TYPE` / `kind_of` give each entry its kind (icon + accent in the view; `scripts/tools/check_log_kinds.py` fails on a constructor type missing from it); `render_plain_lines(entries, viewer_seat)` is the shared plain-text path (export, bug report): 2 spaces per depth, banners, `from` captions. Every shuffle of a deck during a match is one `deck_shuffled` entry (hunterdurbin/godzilla-sim-issue-tracker#428); a line about cards going into the deck says so itself only without `shuffle_line`, in a log older than that entry. Hidden information (hunterdurbin/godzilla-sim-issue-tracker#123 rows 16–18): a card that moved hidden → hidden unrevealed carries `hidden: true` (`hidden_ids` on a multi-card token) and renders as a count ("1 card") on both seats; `render(…, names_hidden = true)` (the replay viewer's GameLogView) names it as a dimmed `hidden:` chip; `for_broadcast` is the copy the host sends, its hidden ids blanked |
| `log_place.gd` | `LogPlace` — the location format of a log token's card `places` (`{side, area, index}`; areas zone / strategy / monster / discard / hand / deck / monster_deck, the last three hidden) keyed by the token's card field (`CARD_FIELDS`), `index_all` (every card's location by instance id) and `place_of` (where one card Dictionary is). Stamped by `LogPlaces` (`scripts/effects/`); a hidden card's places name areas only, so `for_broadcast` keeps them (hunterdurbin/godzilla-sim-issue-tracker#131) |
| `log_locator.gd` | `LogLocator` — pure: a log row's or chip's outline targets (`row_targets` / `chip_targets`; an ability resolution entry → its Source card) and `resolve(target, players)` against the PlayerStates shown → card (still the visible card there) or area (buried there — no badge, hunterdurbin/godzilla-sim-issue-tracker#123 row 29 — gone, a hidden area, or missing from a replay snapshot) — hunterdurbin/godzilla-sim-issue-tracker#131 rows H1, H2, H4, H5, H8. Chip metas carry the card's instance id (`card_link`), so a chip knows its copy |
| `game_log_layout.gd` | `GameLogLayout` — pure layout of an append-only log: depth by following `cause` (indent capped at 4, deeper rows badge), `from` entry, phase dividers held back until their phase has an entry. Shared by `GameLogView` (`scenes/board/hud/`) and `render_plain_lines` |
| `game_log_export.gd` | `GameLogExport.export_log()` — dumps the log as plain text (`GameLog.render_plain_lines`) to `user://game_logs/game_log_<timestamp>.txt` |
| `old_log_marks.gd` | `OldLogMarks.replaced(text)` — today's marks in the text of an older version (an exported file read back in Extras, a String entry of an old replay): the shipped fonts lack ❰ ❱ ✦ ⤷ (`assets/ui/fonts/README.md` § Symbols) |

## Card flights in replays

`ReplayRecorder.on_card_flight` stores each flight (full ids) on the snapshot
that shows where it landed (`flights`). The viewer owns a `FlightQueue`
and gives it its places (`FlightQueue.places` = `_flight_place`): each
board's `PlayerBoard.flight_place`, except a hand, which is the viewer's
hand panel, a `HandPanelPlace` (`scenes/replay/hand_panel_place.gd`, a
HandPlace, docs/architecture/maintainability-patterns.md § T4; at an All
Together table only the watched seat's hand has a panel, every other seat's
place has no row and its hand cards take off and land with no flight): a flight
landing in the hand lands as the panel card of its id, and one leaving it
takes off from the panel card the step before showed (`remember`, before
the step rebuilds the row; `forget` on a render with no flights): a one-step play (Next,
auto-play) queues `ReplayData.flights_of(snapshot)` after the snapshot
renders, at the Animation speed setting; every other render (Prev, turn
jumps, the slider, Play From Here) first `clear()`s the queue and shows the
end state with nothing flying. Auto-play waits for the queue before the next
step. Old replays have no `flights` key and play as before, never back-filled
(hunterdurbin/godzilla-sim-issue-tracker#239 row 14).

## Totals in replays

Each snapshot holds every seat's real counter power total and threat level
(`totals`: `[[counter power, threat level], …]` by seat), summed from the
Total breakdowns the live board shows (`ModifierBreakdown.board_totals`,
`MatchView.shown_total`), so the viewer's CP and threat labels match the
board's at that moment, at either table. `GameSession.setup_replay_recorder`
gives the recorder the match's EffectHandler for it. The counter phase's
first boundary snapshot is taken before the "at the beginning of the counter
phase" abilities resolve: its totals keep the doubling the board projected
until then (`EffectQueries.before_counter_phase_start`), its players do not
have it yet. A total that changes with no area signal (a 5.19.1 double or a
lasting modifier applied, a lasting modifier ending with the turn) gets a
snapshot of its own, unless another one that frame shows it
(`ReplayRecorder.TOTAL_CHANGE_TOKENS`: a new silent change of a total adds
its log entry's type). The viewer runs no
effects: `ReplayData.totals_of` feeds `PlayerBoard.sync_to_state`, and `[]`
(a replay recorded before the totals) shows the printed ones. Only the two
sums are stored, not the Shares: the cards keep their printed numbers with
no modifier badges, and hovering a total opens no Total breakdown. A save
made from a replay (`play_from_here_save`) carries none
(hunterdurbin/godzilla-sim-issue-tracker#359).

## Pipeline

One log entry, from the engine to the hover outline:

```text
log_message.emit(token)                  # TurnManager / EffectHandler primitives, never card scripts
  CauseScope (scripts/effects/)          # eid, cause, from, result; action/resolution scopes (ADR 0007)
    LogPlaces (scripts/effects/)         # origin / dest / at per named card (LogPlace format)
  LogChat.append_message (board) / HeadlessBoard
    GameLog.for_broadcast                # host blanks hidden→hidden ids, then the state envelope
                                         # (after a reconnect: scripts/session/README.md § Resync requests)
  ReplayRecorder.on_log_message          # keeps the full token
                                         # (and MatchHost.log_message's: seed, coin flip, first player)
GameLogView (scenes/board/hud/)          # GameLogLayout depth, GameLog.render(token, viewer_seat)
  log_targets_changed → LogLocator.resolve → LogOutlineOverlay
                                         # board: modules/log_outline.gd; replay: replay_viewer.gd
```

Design note: the log is transmitted as token Dictionaries, not rendered
strings — rendering happens client-side per locale. When adding a log event,
add a token constructor here, its kind in `GameLog.KIND_BY_TYPE`, and a
`STR_LOG_*` key in `translations/strings.csv`.

Remote text (chat lines, player names) goes into the BBCode through
`GameLog.escape_bbcode`; `to_plain_text` reverses it.
`LogChat.CHAT_MAX_LENGTH` caps the chat fields and every received line.
Received text is cleaned where it arrives: chat in `LogChat.receive_chat`,
names through `ChatFilter.sanitize_name`. A host's raw log line is escaped
(`LogChat.receive_log`), its non-token envelope entries are dropped
(`append_remote_entry`), and token strings that reach BBCode are escaped or
refused in `GameLog.render` (card ids in `card_link` and the reshuffle link,
unknown card labels, the exported file name). The replay a host sends loses
its non-token `log_lines` and gets a plain file name before it is saved
(`EndGameController.rpc_receive_replay`). A local replay file's String
`log_lines` are the exception: they stay BBCode, because replays from before
tokens hold rendered BBCode lines.
