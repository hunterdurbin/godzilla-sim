# scripts/core/ — pure match engine

Everything here is `RefCounted`, UI-free, and synchronous unless it awaits
player input. Cards are plain `Dictionary`s (templates from `CardData`,
per-copy instance ids like `EBP04-067_0_3` — compare with
`CardUtils.base_id(card)`, never raw `id ==`).

## Files

| File | Role |
|---|---|
| `game_state.gd` | Match-level state container: one PlayerState per seat and the table (§ Table and seats) |
| `player_state.gd` | Per-player state + zone/deck helpers + the mutators (§ Mutators) that are the engine's only way to change a player's areas. Zone-occupancy semantics are split: `is_zone_empty`/`get_empty_zone_indices` for placement (the monster zone is never "empty"); `zone_has_battle_card`/`get_battle_card_zone_indices` for "has a battle card" (the top card is one — Q163, stacked cards are not in the zone); `zone_has_cards` for "not empty" |
| `rules_engine.gd` | Pure validation (`valid_actions`, `validate_action`); depends only on injected `EffectQueries` (`rules_engine.queries`); gates server-side action validation. Owns COST legality of a battle-card play (incl. static `battle_rank_fits_without_own_reduction`: whether a declined optional play cost still lets the play go ahead — PlayActions asks it, the card's `apply_play_cost` only reports paid / declined, hunterdurbin/godzilla-sim-issue-tracker#333); asks `EnterZone.is_rule_legal` for RULE legality. Owns the counter rules too: static `counter_numbers(q, counterer, defender, projected_cp)` — the one sum of CP and threat (the Total breakdown's Shares, `q.totals`: `TotalBreakdown`; a non-engaging card, `EffectQueries.cannot_engage` 5.16.1, adds 0), immunity and prevention (plus `gap` / `lands`), evaluated as of the counterer's counter phase from any phase or turn, read by CounterResolver (via `compute_counter_numbers`, the current player's), the bots and, through the same Shares, the board's labels, badges and chips (`ModifierBreakdown.board_totals`, via `GameSession.compute_total_breakdowns` and MatchView) — and `get_rank_up_candidates` (CounterResolver applies their outcome) |
| `board_location.gd` | `BoardLocation` — a place on one seat's board, `{seat, area: zone\|monster\|strategy\|rage, index}` (plain Dictionary: survives var_to_bytes, the delta codec and JSON via `read`), made only by its static constructors (`zone`, `monster`, `strategy`, `rage`, `of_card`). ModifierBreakdown entries' `src_loc` and Total breakdown Shares carry one (hunterdurbin/godzilla-sim-issue-tracker#238) |
| `turn_manager.gd` | Phase state machine; exposes `flow_state` (IDLE / AWAITING_ACTION / PROCESSING_ACTION / ADVANCING_PHASES / GAME_OVER) and `can_save()`: whether a save taken now holds the whole match, the one answer to "is a card effect unresolved?" for saving (an ability in standby counts, `CheckTiming.has_unresolved()`; false too for the action or step around it, the counter's rank-up and before the first turn; hunterdurbin/godzilla-sim-issue-tracker#411). `resume_game()` starts a load at the saved sub-phase's entry, or, saved at the pause after a phase's work (`GameState.sub_phase_done`: "Main Phase", "End Phase", "Next Turn"), at that pause, with nothing run again (hunterdurbin/godzilla-sim-issue-tracker#417) |
| `match_factory.gd` | Builds + wires a match (`setup` / `setup_from_save`); TurnManager delegates to it. Gives every monster deck card an instance id of its own, `<card number>_<seat>_m<copy>`: decks (`SessionConfig.decks`), and saves and lesson boards from before hunterdurbin/godzilla-sim-issue-tracker#442, name it by its card number alone, which several seats may hold. Seats `SessionConfig.seat_count` players at `SessionConfig.table`; at All Together draws the first player (§ Table and seats). `setup_from_save` seats one per saved player at the saved table and restores the counter opponent, so a counter-phase resume does not ask again (hunterdurbin/godzilla-sim-issue-tracker#272); `sub_phase_done` counts only as `true` at a phase's last sub-phase, anything else resumes from the sub-phase's entry |
| `game_events.gd` | Gameplay notification bus — UI/sync/sfx subscribe |
| `card_flight.gd` | `CardFlight` — the card-flight event (ADR 0012): cards, from / to (LogPlace locations), cause (`CAUSES`), group. Zone-mutation operations emit one per operation on `GameEvents.card_flight`, every one through the change finish (ADR 0013: LeaveZone, DestructionEngine, MonsterMover, RageMover, EnterZone, CardMover's pile traffic and zone operations, the `PhaseActions` draws and Burst discard, CheckTiming's activation and illegal-card flights, hunterdurbin/godzilla-sim-issue-tracker#262): they fly through `ChangeFinish.settle` (the Change's legs) and no operation calls `CardFlight.emit` / `fly_leaving` itself (the flights: draws — the start-phase draw, the end-phase refill, `CardMover.draw_cards` — hand discards — `CardMover.discard_from_hand`: rage, invade and effect discards — and field → discard: Overload, Crush and effect destroys from `LeaveZone.leave` (the stack, top card to its real destination, one group: `CardFlight.new_group`), strategy destroys and the start-phase clear from `DestructionEngine.discard_strategy_from_zone`, the cards under a zone card from `CardMover.send_cards_under_top_to_discard` / `return_cards_under_top_to_hand` (EBP03-052's destroy replacement), the Burst discard from `PhaseActions` (`Change.pile`), the 11.4 illegal-card cleanup (`CAUSE_ILLEGAL_CARD`: a zone's stack through `LeaveZone.leave`, a strategy zone's card as a `Change.stack_discarded`), a token leaving the zones removed from the game (`fly_leaving`: `CAUSE_REMOVE_FROM_GAME`, to = {}) — the deck and remaining moves (hunterdurbin/godzilla-sim-issue-tracker#248) from CardMover: a card added to a hand (`add_to_hand`: deck search, revealed deck top, discard return), put on top / bottom of a deck (`deck_move`, also the zone card a Leave returns there), shuffled in (`shuffle_in`), the discard pile refilling the deck (`deck_refill`, on `PlayerState.discard_reshuffled`), each deck shuffle (`emit_deck_shuffle`: no cards, the board jostles the deck), mills and unpicked deck-top cards (`effect_discard`; the invasion-cost mill `invade_discard`), a card put under a zone card or the monster from off the field (`place_under`), a zone's stack put under a strategy card (`place_under_strategy`, from `LeaveZone.place_under_strategy`), a reveal (`reveal`: from = to = its hidden place, a flip); a card a primitive takes out of an area (`search_deck`, `take_deck_top`, `take_hand_card`, `search_discard`) flies from there when a later one puts it somewhere (`CardMover.take_origin`), and `KEY_REVEALED` flights (a reveal, a revealed card's move) keep their ids for every viewer — plays — `EnterZone.enter` / `enter_stack` / `play_strategy` / `play_monster`: battle cards, Evolve, tokens (from `{}`), strategy cards, monster cards incl. the counter rank-up — and every Rage change, as rage cards, from `RageMover` through `ChangeFinish.settle` (`Change.rage`)). One flight is not a zone mutation: `CheckTiming.open_ability_entry` settles a `Change.activation` (kind ACTIVATION: no line, report or crush), which flies `CAUSE_ACTIVATE` (from = to = where the resolving ability's card sits, looked up on its master's side first) so the board showcases the card (hunterdurbin/godzilla-sim-issue-tracker#244), marked `KEY_BY_PLAY` when its card's own play set the ability off (an <Enter>, a strategy's placement text: `StandbyEntry.by_play` from `TriggerDispatcher.trigger_enter`), which the board plays as no flight, as the play's Showcase showed the card (hunterdurbin/godzilla-sim-issue-tracker#239 row 24); `for_viewer` blanks the ids a seat may not see; `from_wire` decodes the envelope / replay form |
| `actions/` | `ActionHandler` (dispatcher) + resolvers: `play_actions`, `invasion_resolver`, `counter_resolver`, `phase_actions` (check-timing rule actions live in `scripts/effects/check_timing.gd`; every monster move goes through `scripts/effects/monster_mover.gd`) |
| `input/` | PlayerInput decision port: `player_input.gd` (sync defaults), `signal_player_input.gd` (live UI/RPC/bot — re-exposes `choice_requested`, `zone_target_requested`, … + `resolve_*()` callbacks; resolving during the request emit is safe), `scripted_player_input.gd` (queued answers for tests), `lesson_player_input.gd` (a lesson's: answers the scripted seat from its script, holds named engine moments until released — `scripts/tutorial/README.md`). Whether to search the deck at all is a `choose_option` before `search_cards` (`CardMover.may_search_deck`, `perform_evolution`), so no deck card reaches a player who declines |

## Table and seats

A match seats N players at a **table** (GLOSSARY: Table), a separate axis
from the format (hunterdurbin/godzilla-sim-issue-tracker#211 row 2):
`GameState.Table.HEAD_TO_HEAD` (2 seats, the comprehensive rules) or
`ALL_TOGETHER` (3+ seats; the engine is written for N, the product supports
3–4: hunterdurbin/godzilla-sim-issue-tracker#211 row 4). The session sets
`SessionConfig.table` and `seat_count`; `MatchFactory` builds
`GameState.new(seats, table)`, where `players[i].player_id == i`.

Seats sit in a circle and turns go clockwise 0→1→2→3→0 (TurnManager's turn
switch is `next_player`). The `GameState` helpers
(hunterdurbin/godzilla-sim-issue-tracker#211 rows 10, 15):

| Helper | Returns | Head-to-head |
|---|---|---|
| `next_player(pid) -> int` | `(pid+1) % n`, the player to pid's left, whose turn is next | the opponent |
| `previous_player(pid) -> int` | `(pid-1+n) % n`, the player to pid's right (GLOSSARY: Previous player): pid invades into their zone 8 | the opponent |
| `get_opponents(pid) -> Array[PlayerState]`, `every_opponent(pid)` | every other player, clockwise from pid's left: `[pid+1, …, pid-1]`; `get_opponents` less the isolated players in a counter phase (`is_isolated`, AT-5.4.2: they drop out of every query and target, row 16), `every_opponent` with them — a projected turn's opponents. GameState knows no views: `EffectQueries.view_opponents` picks one per `view_is_live_turn` (hunterdurbin/godzilla-sim-issue-tracker#271) | `[opponent]` |
| `most_advanced_zone(players) -> int`, `most_advanced(players) -> Array[PlayerState]` | the highest monster zone among `players` (0 for none) / the players at it, in the given order — the rank limit, the counter opponent, <Dominate>, `closest_to_winning` | |
| `closest_to_winning(ids) -> int` | of `ids`, the most advanced, then the most counter points, then the first in `ids`' order (-1 for none) — a bot heuristic (row 20: `BotPlayer.primary_opponent` / `pick_opponent`), not a rule: the counter-opponent tie is the turn player's choice | |
| `seat_order_from(pid) -> Array[int]` | `[pid, pid+1, …]`: "the turn player first, then the non-turn player" orders | `[pid, opponent]` |
| `opponent_pool(pid, turn_pid, phase, live) -> Array[PlayerState]` | the opponent pool (row 6, AT-6.1): every opponent on pid's turn, only the turn player on another's, only `counter_opponent_id` (-1 = none chosen; the counter phase sets it) in pid's counter phase. `live` comes from the caller's view (`EffectQueries.is_live_view`; a trigger event is live): a projected counter phase of another seat has chosen none, so every opponent, none isolated (hunterdurbin/godzilla-sim-issue-tracker#271). Card scripts read it as `ctx.opponents` (`scripts/effects/README.md`) | `[opponent]` |
| `seat_count()`, `is_all_together()` | | `2`, `false` |

`get_opponent(pid)` / `get_opponent_of_current()` are Head-to-head
helpers: at an All Together table they `push_error`
(`GameState.NO_SINGLE_OPPONENT_ERROR`) and return the previous player, so a
call site no ticket has migrated yet is loud in a sim instead of silently
wrong. New engine code says which player it means with the helpers above;
never `1 - pid`.

Turn flow at an All Together table
(hunterdurbin/godzilla-sim-issue-tracker#219): `RulesEngine`'s statics
`start_phase_draw_count` (highest rank among the opponents' monsters,
AT-5.3.1 / 7.2.2), `battle_rank_limit` (the most advanced opponent's zone,
AT-5.3.2.1 / 8.2.1) and `end_phase_hand_size` (5, or the monster's zone in
zones 6–8, AT-5.3.3 / 7.5.4) reduce to the two-player numbers at
Head-to-head. The Play / Invade rules (`get_valid_actions`,
`get_playable_battle_cards`, `get_discardable_cards_for_invade`,
`invasion_blocker`, …) and `EnterZone`'s rule legality read every
opponent's (`get_opponents`) monster zone, zone locks and invasion locks
there, whichever `opponent` a caller passes (`RulesEngine.any_opponent`
names one for callers that hold the state)
(hunterdurbin/godzilla-sim-issue-tracker#211 row 13); an invasion past zone 8
checks only the previous player's zone 8 (`MonsterMover`,
`check_win_condition`; AT-3.1.2).

End of the game at an All Together table
(hunterdurbin/godzilla-sim-issue-tracker#227;
hunterdurbin/godzilla-sim-issue-tracker#211 row 18, AT-3.3): one winner,
nobody eliminated, and the first win ends the match (`_on_game_over` ignores
any later one). `check_win_condition` checks the seats clockwise from the turn
player, so simultaneous wins go to the first of them. `TurnManager.concede(pid)`
is the one concession entry point (board, server): the opponent wins at
Head-to-head; at All Together the match is abandoned (GLOSSARY) and
`game_ended` carries `TurnManager.NO_WINNER` (-1) with the concede reason.
An effect that makes a player win or lose calls `EffectHandler.win_game` /
`lose_game`; `RulesEngine.winner_when_player_loses` names the winner of a
loss (the turn player at All Together). Online disconnects stay
Head-to-head-only until phase 3.

Counter phase at an All Together table
(hunterdurbin/godzilla-sim-issue-tracker#221;
hunterdurbin/godzilla-sim-issue-tracker#211 rows 10, 11, 16, 17): before the 7.4.1 check timing TurnManager sets
`GameState.counter_opponent_id` to the most advanced opponent
(`counter_opponent_candidates(pid)`; the turn player picks among a tie
through `PlayerInput.choose_opponent`, kind `OpponentChoice.PLAYER`; `GameEvents.counter_opponent_chosen`)
and clears it when the counter phase ends or the game does (AT-5.4.1). While
it is set, `GameState.is_isolated(pid)` marks the other opponents: their
cards lose their abilities through the Lose-abilities gate
(`EffectQueries.is_isolated_card`, read by `has_abilities` and
`TriggerGate`; ADR 0002) and `get_opponents` — so the opponent pool, the
rank limit, the zone blocks and the `*opponent*` hook loops — leaves them
out (AT-5.4.2). Only in the live turn: under a counter view of another
seat (`EffectQueries.view_is_live_turn` false) `is_isolated_in_view` and
`view_opponents` isolate no one, as that later counter phase has chosen no
counter opponent yet (hunterdurbin/godzilla-sim-issue-tracker#271).
The counter hits `GameState.get_counter_opponent()`. CounterResolver
credits counter points (`PlayerState.counter_points`, the countered
monster's printed rank; `GameEvents.counter_points_scored`) to the turn
player, or to a `force_counter`'s `counterer_id`, and ends the game at 10
with `CounterResolver.REASON_COUNTER_POINT_VICTORY` (AT-5.4.3, AT-5.4.4). A
monster that cannot rank up only retreats and nobody loses (AT-5.4.5). At
Head-to-head the counter opponent is the opponent, nobody is isolated or
scores, and an impossible rank-up still wins (5.15.1.2.1).

First player: at Head-to-head the session's first-player flow decides and
passes it to `start_game` (MatchFactory draws nothing, so seeded games keep
their RNG order). At All Together MatchFactory draws it from the match's
seeded RNG into `TurnManager.first_player_id`
(hunterdurbin/godzilla-sim-issue-tracker#211 row 26), and the board starts
that seat with no chooser (`MatchHost.begin`;
hunterdurbin/godzilla-sim-issue-tracker#269). Test fixtures:
`States.make_table(n, opts)` beside `make_state` (`tests/README.md`).

## Contracts

- **PlayerState mutators emit immediately**: engine code (`scripts/core/`,
  `scripts/effects/`) changes hand / deck / discard / zones / strategy zones /
  monster / rage only through `PlayerState` mutators (`push_zone_card`,
  `add_to_discard`, `place_strategy`, `set_current_monster`, `set_rage`, …).
  Each call emits its `*_changed` signal before it returns (a bulk mutator
  emits once for its batch), so callers never emit by hand or hold a signal
  back. A missing mutator gets added to `player_state.gd`.
  Enforced by `scripts/tools/check_card_mutations.py` (engine scope).
  `set_monster_zone` is MonsterMover's alone (`check_monster_zone_writers.py`).
- **Teardown**: every TurnManager owner MUST call `teardown()` when done or
  the cyclic engine graph leaks. Check it with
  `.claude/skills/verify/leak_check.sh <godot>` (rematches on a real board
  under `--verbose`, failing on any leaked instance but suspended
  coroutines; `--bot`, `--seats N`, `--headless-board`: the verify skill's
  SKILL.md § Leak check).
  An abandoned match (GLOSSARY.md) may be torn down with a decision open
  (#192): teardown first disconnects every listener on the match's signals
  (TurnManager, GameEvents, EffectHandler, GameState / PlayerState, the
  PlayerInput's public signals), then the input resumes each open decision
  with its PlayerInput default — a suspended await chain holds itself and
  the engine, so it must finish to be freed. The effect it returns into runs
  to its end on that match's state, heard by no one; any decision asked
  after teardown answers at once with its default. Engine code awaits only
  `input.*` and engine coroutines: a timer or frame await would resume after
  the modules are unwired (`scripts/tools/check_engine_awaits.py`).
- **Prompt signatures**: changing a prompt's parameters touches every implementation:
  `player_input.gd`, `scripted_player_input.gd`, `signal_player_input.gd`
  (signal + emit), `scripts/bot/kaiju/kaiju_rollout_input.gd`, test doubles
  (`grep -rn "func <method>(" tests`), and each `*_requested` handler
  (`scripts/bot/bot_player.gd`, `scenes/board/modules/action_offers.gd`,
  `scripts/session/effect_ui_router.gd`).
  `scripts/tools/check_player_input_contract.py` fails on any one missed.
- **Seat-matched answers**: every SignalPlayerInput `resolve_*` takes the
  answering seat first; a pending decision remembers the seat it asked (the
  request's `player_id`; `confirm_step`'s turn player) and drops an answer
  from any other seat with a warning, instead of matching by kind
  (hunterdurbin/godzilla-sim-issue-tracker#336). Taking an answer emits
  `decision_settled(kind, seat)` (callers: `scripts/session/README.md` §
  The send port).
- Engine code awaits `input.*` — base PlayerInput methods are sync,
  SignalPlayerInput / LessonPlayerInput overrides are coroutines, so
  `await input.*` sites carry `@warning_ignore("redundant_await")`. Besides
  the decisions, the port has two pacing hooks that ask nothing of a live
  player: `confirm_step` (a phase confirmation) and `step_reached` (a phase
  step reached, e.g. the end-phase refill; only LessonPlayerInput waits
  there, to hold a lesson's engine). TurnManager re-checks `is_game_over`
  after each, since teardown can resume them.
- Rule references in comments (e.g. "rule 10.4.3" for standby resolution)
  point into `comprehensive_rules/`.
