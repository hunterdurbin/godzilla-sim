# scripts/effects/ — the card-effect system

⚠️ **This directory is PATH-FROZEN.** The card set files (`scripts/cards/sets/`) embed ~368
`"effect_script": "res://scripts/effects/…"` strings and the generated
`trigger_map.gd` embeds the same set; EffectRegistry loads by these strings
and the pre-commit hook / codegen reference this path. Never move or rename
files here without regenerating everything and migrating card data.

## Architecture

`effect_handler.gd` is the **card-script interface** — a facade whose
public methods are exactly the primitives the per-card scripts
(`scripts/effects/<set>/`) call through `ctx.effect_handler`. The
implementation lives in the modules below. `EffectHandler.setup` wires each
one once (`EffectModule.wire`) with direct references to the others, so a
module calls another module directly (`change_finish.settle`,
`queries.should_stack_on_play`); it uses the facade `h` only for what the
facade itself owns — its signals (`log_message`, `card_evolved`, …) and the
player-prompt primitives with their UI state (`select_zone_target`,
`select_choice`, `reveal_cards`, …).

Everything outside the card scripts — core resolvers and TurnManager, the
board UI, the bot, tests — calls the modules too (`effect_handler.queries`,
`.dispatcher`, `.check_timing`, `.destruction`, `.mover`, `.monster_mover`, `.rage_mover`,
`.enter_zone`, `.leave_zone`, `.change_finish`, `.registry`; the `ActionResolver` base forwards them). A
facade method that no card script calls doesn't belong on the facade:
`scripts/tools/check_effect_handler_card_api.py` (pre-commit + CI) fails on
a public EffectHandler method with no caller under `scripts/effects/<set>/`,
on a card script that reaches past the facade into a module
(`ctx.effect_handler.queries.…`), and on any `effect_handler.<name>` that
names no EffectHandler member (untyped receivers fail only at runtime).

| Module | Role |
|---|---|
| `effect_registry.gd` | Effect loading + caching; `get_abilities(card, method)`: a method's declarations, one dict per printed ability (`register_for_test` is the test injection point, filters `{method: [ability, …]}`) |
| `trigger_gate.gd` | `TriggerGate`: the one answer to "does this printed ability trigger now?" (ADR 0006). `matches(card, event)` → `Array[TriggerMatch]` for automatic abilities, `applies(card, event)` for the eight filtered query / protection virtuals, `filters_pass(card, event)` for planning (steps 1–3 only: a card not in play yet, whose `ability_applies` judges a moment still to come; `EffectQueries.ability_filters_pass`, the bot's rank-up pick). Per ability: static keys, condition keywords (<Dominate>, <Awakening N>), once per turn, lose abilities (noted for automatic abilities only), then `CardEffect.ability_applies`. Synchronous; reads no live turn or phase (`check_trigger_gate_reads.py`). Every module holds one (`EffectModule.gate`) |
| `trigger_event.gd` | `TriggerEvent`: what happened, as a filtered method sees it (master, turn, phase, cause, …; chained setters). Built by `EffectModule._live_event(method)` (live turn and phase) and `EffectQueries._view_event(method)` (the counter view's); the exceptions are the bot's planners, which build hypothetical events: `bot_zone_picker.gd` (its own turn, MAIN) to plan a play, `bot_scoring.gd` (`_planned_events`: the rank-up now, every later turn and phase) to plan a rank-up. `KEY_TYPES`: the type each key's value must have; `KEY_VALUES`: the closed value sets `validate` checks. `SUPPORTED_KEYS`: the keys each method may declare and the event field each reads |
| `trigger_match.gd` | `TriggerMatch`: one matched ability — `ability` (index), `ctx` (`ctx.ability` set), `once_per_turn_key`, `per_step` (Q381 per-point Rage split) |
| `trigger_filters.gd` | Pure static clauses of the filter keys (cause, direction, card type, monster column, <Dominate>) for TriggerGate |
| `check_timing.gd` | `CheckTiming`: single owner of check timing (10.4.3) — rule actions (crush, illegal cards: a zone's through `LeaveZone.leave`, a strategy zone's settled as a `Change.stack_discarded`), the standby pool, the active ability (`get_active_effect_summary`), `run_effect`, `note_effect_resolving`, `note_passive_applied` / `note_passive_stopped` / `note_passive_terms` |
| `standby_entry.gd` | `StandbyEntry`: one ability in standby (player, card, callback, `still_applies`; `method`, and the game log `cause` / `from` CheckTiming.submit captures). `copy_key` lists pending copies of one ability once in the order prompt, so they resolve in order with no prompt (Q381 Rage copies; Q382 【When Invading】 copies). Every per-zone copy of one 【When Invading】 ability from one invasion shares a `copy_key`; copies count as different (and prompt for order) only when the card overrides `CardEffect.when_invading_copy_variant()`, whose result becomes the entry's `copy_variant` (EBP05-002: its step into zone 6; EBP01-007: its step's crush). The variant is a short translated phrase (`tr`): the order prompt appends it to that copy's label, and `STR_EFF_COPY_VARIANT_OTHER` ("other step") to a copy with none, so the listed copies read apart. `check_when_invading_copy_variant.py` flags a card whose `on_when_invading` reads its zone params or `ctx.metadata` without declaring a variant, but it cannot see reads done through helper functions or board state: a card author doing that must declare a variant (maintainer decision, hunterdurbin/godzilla-sim-issue-tracker#176) |
| `cause_scope.gd` | `CauseScope` (`EffectHandler.log_scope`, ADR 0007): the game log's cause scope. First listener of both `log_message` signals; stamps every token in place with `eid`, `cause` and (ability resolution entries) `from`. TurnManager opens a player action's scope (`begin_action` / `end_action`, opened by the action's own line); CheckTiming opens each ability resolution (`open_ability_entry` / `close_ability_entry`, also called by the on-the-spot on_destroy / rage-reset resolutions) and reopens the last one's scope for the rule actions after it. An entry whose operation logs lines under it opens their scope on itself (`push_last_entry` / `pop`): a replaced destroy's "would be …" entry, and an effect play onto a stack, logged before its Overload (`pop_to_entry`, hunterdurbin/godzilla-sim-issue-tracker#136). A deck's shuffle nests under the line that put cards into the deck the same way (`log_aside`, which leaves that line the last one). The `ability_resolved` entry is emitted just before its first child, or at the end marked `declined` (the prompt primitives call `note_declined`) / `no_effect`; an optional pick that takes none is `declined` only when both players see the cards picked from: from a deck or a hand it is `no_effect`, whatever is there (`CardMover._note_pick_declined`, hunterdurbin/godzilla-sim-issue-tracker#436); an Evolve that is not allowed is `blocked` (`note_blocked`: on the card's own 【Evolution】 entry, else on an entry for that card inside the effect's); it carries the condition keywords that gated the ability (`TriggerMatch.keywords` → "· Awakening 6", "· Dominate"). MonsterMover hands each step to `hold_move`, which folds the consecutive steps of one move into one `monster_moved` entry (`steps` keeps them; `end_move` or the next entry emits it). Every log line is the engine's own (crush, counter and reshuffle included), so no listener builds or stamps a copy. Also tracks the cards in the public state while an effect goes on (`note_public` / `is_public` / `forget_public`, 5.10.1): CardMover counts, rather than names, a card moving hidden → hidden that no effect revealed (`GameLog.KEY_HIDDEN`, hunterdurbin/godzilla-sim-issue-tracker#123 row 16) |
| `log_places.gd` | `LogPlaces` (`EffectHandler.log_places`, hunterdurbin/godzilla-sim-issue-tracker#131): stamps the `places` of every card a log token names (`LogPlace`, `scripts/replay/`) — its origin (where the card was when the previous token was stamped) and destination (where it is now), or `at` for a card that did not move (an ability resolution entry's Source card when it starts resolving). Implicit like the cause scope: `CauseScope` calls it on each new token and resolution entry; token types whose `zone_index` names the zone left override the index (a line logged before its move or after another line of the same operation), and an emit site may name an origin itself (`GameLog.effect_put_card_on_bottom_of_deck`'s `origin`) |
| `trigger_dispatcher.gd` | `trigger_*`: what happened is reported; each finds the watching abilities (private `_collect_*`, the only `StandbyEntry` builders) and submits them to `check_timing`. The change reports (a card changed place) are ChangeFinish's private reports: only its kind table calls them (`check_change_finish.py`, strict; tests may call them); the others are called by their operations: phase start / end, counter success, invasion observed and EBP04-041's <Enter> re-trigger report no change of place, and the Burst discard's report awaits (its on_burst_discard resolves on the spot; the finish never awaits), so `PhaseActions` runs it after the discard's settle. Also `apply_rage_reset` |
| `destruction_engine.gd` | The one destroy operation, `destroy(target, zone, cause)` — cause EFFECT / CRUSH / OVERLOAD decides protection (effect only), replacement (all) and <Revenge> (not Overload); on_destroy and the destroyed watchers fire for all three; the card itself leaves through `LeaveZone` (the discard pile, or the deck bottom when replaced), then the destroy settles (`ChangeFinish`, `Change.destroy`: its line, signal, reports). A replaced destroy owns its log scope (settle opens none): it settles its "would be …" line (`Change.replaced_destroy_line`), opens that entry's scope (`push_last_entry`), lets the leave settle and settles the replacement line under it, pops, then settles the replaced `Change.destroy` (an EFFECT's `card_destroyed`). It returns an `Outcome` (card, replaced). Also the effect-driven destroy prompts and strategy destruction (`discard_strategy_from_zone` settles a `Change.strategy_left`, in the caller's flight group: the start-phase clear). An EFFECT destroy is the effect controller's (`CheckTiming.effect_controller_id`), Crush and Overload a rule's (-1) whatever scope is open: the `caused_by_opponent` protection / replacement / on_destroy gates and the destroy log line judge that (hunterdurbin/godzilla-sim-issue-tracker#49) |
| `enter_zone.gd` | `EnterZone`: the one "card enters a zone" operation, `enter(player_id, card, zone, source)` — source HAND (the Play action or an effect) / DECK / DISCARD / TOKEN / EVOLUTION; the Moves `move_stack` (a stack to another zone) and `move_under` (a card under another zone's card), which fire `on_zone_changed`; `play_monster(player_id, card, source)` — source HAND (the Play action) / MONSTER_DECK (an effect play or the counter rank-up, a play by 5.11.2 / Q288; refused, returning false, on top of an <Overlord> — `can_play_monster_on_top`, also asked by RulesEngine) — and `play_strategy(player_id, card, source, by_effect, zone_idx)` (the Activate action, by_effect = false, and effect plays). `enter_stack(player_id, stack, zone)` plays a stack placed under a strategy card back, still stacked (EBP05-058). Owns rule legality (`is_rule_legal`, also asked by RulesEngine, which keeps cost legality), stack-on-play or Overload and placement; then `enter`, `enter_stack` and the Moves end with one change finish (`ChangeFinish.settle` of a `Change.enter` / `Change.zone_move`, ADR 0013): log line → flight → `battle_card_played` (the Play action) → the <Enter> and "when played" reports (one pool with the overloaded stack's leave-play entries) or `on_zone_changed` → crush; `play_monster` and `play_strategy` settle a `Change.monster_play` / `Change.strategy_play` (log → flight → `monster_played` / `strategy_card_played` → <Enter>, then for a monster the "when your monster card is played" watchers against the discard pile before <Enter>; no crush) |
| `leave_zone.gd` | `LeaveZone`: the one "battle card leaves a zone" operation (GLOSSARY: Leave), `leave(player_id, zone, destination)` — destination DISCARD / HAND / DECK_TOP / DECK_BOTTOM. Owns emptying the zone (sole `clear_zone(` caller with EnterZone's Moves, `scripts/tools/check_clear_zone_owner.py`), a token disappearing (9.1.4.2), the cards under it to the discard pile, then one change finish (`ChangeFinish.settle` of a `Change.leave`, ADR 0013): the line for the cards under it, the card flights when the caller names a cause (Destroy's Overload / Crush / effect destroy, the deck-bottom return's `deck_move`, the 11.4 cleanup's `illegal_card`) — the top card to its real destination, the rest to the discard pile, tokens removed from the game, one group (ADR 0012) — and the `on_leave_play` standby. Destroy, the deck-bottom return and the 11.4 cleanup call it; strategy-zone exits don't. `leave` also takes the caller's `top_log_token` for the top card (the deck-bottom return's), logged after the line for the cards under it. Also `place_under_strategy(player_id, zones, strategy_card)`, the one way out of a zone that is no Leave (EBP05-058): it empties each zone and settles a `Change.place_under_strategy` per stack (kind PLACE_UNDER_STRATEGY: no report, no crush), one line, one flight group |
| `change_finish.gd` | `ChangeFinish` (ADR 0013, hunterdurbin/godzilla-sim-issue-tracker#261): the one finish of every zone-changing operation. The operation writes, then hands one `ChangeFinish.Change` (`change.gd`, a preload alias: a typed record built only by its kind's factory: `advance_step`, `retreat_step`, `teleport`, `enter`, `monster_play`, `strategy_play`, `leave`, `destroy`, `replaced_destroy_line` (one log line of a replaced destroy: no signal, no report), `zone_move`, `swap`, `place_under`, `place_under_strategy`, `strategy_left`, `hand_discard`, `pile`, `return_from_discard` (the one PILE change that reports the return from the discard pile), `stack_discarded` (a PILE change of a stack to the discard pile with no Leave, tokens removed from the game), `deck_put`, `deck_shuffle` (a DECK_PUT of no cards: the shuffle alone, naming the card a deck search took), `draw` (an effect's or a rule's: the phase draws), `reveal`, `activation` (kind ACTIVATION: a resolving ability's card shown where it sits, `CheckTiming.open_ability_entry`; flight only, `KEY_BY_PLAY` on its leg), `rage`) to `settle(change)` / `settle_all(changes)`, which runs log → card flight → GameEvents signal → report → crush in that fixed order (ADR 0005 addendum), except that a kind with `ends_fold` (TELEPORT) closes its held log fold after the report, before the crush (today's teleport order). The kind table `kinds` (a `KindRow` per kind, its report and signal Callables of the module) decides each kind's report (the `trigger_*` it runs), its signal, its crush (`Crush`: none, the change's player, every player; LEAVE and DESTROY never crush) and whether it is a monster step (`folds_log`, `flies_monster_stack`); what one change decides beyond its kind is a record field (`past_zone_8`). `settle_all` logs every change, flies them as one group (a change carrying the caller's `flight_group` flies in that one: the start-phase strategy clear), signals, reports (one standby batch), then crushes once. A change that shuffled a deck logs `deck_shuffled` too, one line per shuffle: under the change's own line, else beside the ability's others; a deck search's waits for the line of the card it took (`found_id`), and goes under an Evolution's (hunterdurbin/godzilla-sim-issue-tracker#428). Results come back on the record: `invading` (an advance step's <When invading> contexts), `crush_outcomes` (player id → `DestructionEngine.Outcome`, each change's own share: the players its crush scope covers). A monster step's log line is held by the cause scope's fold; `close_fold()` emits it (`CauseScope.end_move`) — for a kind that is a whole move by itself (`ends_fold`: TELEPORT) `settle` calls it after the report, just before the crush; an `ends_fold` change never shares a `settle_all` with another `folds_log` change (`MIXED_FOLD_ERROR`, nothing settles). Opens no scope (an operation whose log is two levels opens it around its settles: the replaced destroy, `destruction_engine.gd`), reads the effect controller itself, never awaits. The operations moved onto it in T2a (RageMover, MonsterMover, LeaveZone/DestructionEngine) and T2b (EnterZone, CardMover, the activation flight and 11.4 cleanup, the phase draws and Burst discard); `scripts/tools/check_change_finish.py` holds that strictly, no allowlist (hunterdurbin/godzilla-sim-issue-tracker#262 step 5): a write is followed by `settle(`; `crush_now(`, the `CardFlight` emitters and the change reports are called only here; no card script settles; no `await` here |
| `card_mover.gd` | Hand/deck/discard traffic, zone prompts, token instances; its play primitives call `EnterZone`. Its pile traffic (hand discard, draw, mill, reveal, adds to the hand, discards, deck puts, shuffles into the deck, the discard-pile reshuffle) ends with one `ChangeFinish` settle (`hand_discard`, `draw`, `pile`, `return_from_discard`, `deck_put`, `deck_shuffle`, `reveal`; a put from several places is one `settle_all`, `_settle_put`), so its line comes before its flight; so do its zone operations (T2b step 3: `swap_zones` a `swap`, `place_card_under_zone` / `place_cards_under_monster` a `place_under` each, `move_strategy_card_under_zone` a `strategy_left`, `return_cards_under_top_to_hand` a `pile`, `send_cards_under_top_to_discard` and a stack under a strategy card with no zone to enter a `stack_discarded`, `move_zone_card_to_deck_bottom` its line inside the Leave's settle), each through its crush (hunterdurbin/godzilla-sim-issue-tracker#262) |
| `pick_limits.gd` | `PickLimits`: a card's own limits on a pool pick, by its `PICK_COLOR_LIMITS` const (EBP03-011: up to 1 red and up to 1 blue); pure and static, read by the card select overlay and by the host for a remote player's answer (hunterdurbin/godzilla-sim-issue-tracker#364) |
| `monster_mover.gd` | Monster movement: the sole writer of `monster_zone` during play (advance with `from_invasion`, retreat, teleport, counter retreat) + the effect-facing move entry points. Each step (a teleport: the move) is written, then settled (`ChangeFinish`); advance and retreat `close_fold()` when they return |
| `rage_mover.gd` | `RageMover`: the sole writer of Rage during play (`scripts/tools/check_rage_writers.py`). `increase(pid, n, cause)` — cause GAIN_RAGE_ACTION / MONSTER_PLAY / EFFECT picks the log line; every increase emits `rage_gained` and submits the Rage abilities (one per point for increase watchers, Q381). `decrease(pid, n)` — an effect's: the reducer is the effect controller (`CheckTiming.effect_controller_id`, docs/adr/0008; hunterdurbin/godzilla-sim-issue-tracker#144), never the resolving ability's player; the gated `prevents_rage_reduction` judges it (`caused_by_opponent`), so EBP03-004 stops only the opponent's effects; leaves the RAGE markers EBP04-089 claims. `reduce_by_half(pid)` / `set_to_zero(pid)` — rule 5.19.2 / 5.19.3 (ValueChange arithmetic) through `decrease`, so the Rage floor (5.19.2.1) and prevention apply. `reset(pid)` — the 7.2.4 start phase, a 5.19.3 set to 0 by a rule (no controller, whatever scope is open), keeping the EBP04-010 intercept. Every change writes the Rage and ends with `change_finish.settle(ChangeFinish.Change.rage(...))` (ADR 0013): log line → its rage cards as one flight group (`rage_increase` / `rage_decrease` / `rage_reset`; ADR 0012) → `rage_gained` (an increase only) → the Rage report. `EffectHandler.gain_rage` / `reduce_rage(pid, n)` / `reduce_rage_by_half` / `set_rage_to_zero` forward to it; bot hints plan with `CardEffect.opponent_rage_reducible_now` (`EffectQueries.get_reducible_rage_by_opponent`) / `get_half_reducible_rage_by_opponent` |
| `value_change.gd` | `ValueChange`: rule 5.19 double / reduce by half / set to 0 — each a change by an amount fixed from "the value … at the point in time this effect was first applied". Static arithmetic (`double_increase` 5.19.1 / 5.19.1.1, `half_decrease` 5.19.2, `set_to_zero_change` 5.19.3) for every site, and `double_counter_power_for_turn`: a fixed counter-power increase stamped on each battle card's dict for the rest of the turn (`turn_cp_increases`; EffectQueries adds it as `cp_double`; LeaveZone ends it, 10.8.2; GameSerializer and StateCodec carry it) |
| `lasting_modifier.gd` | `LastingModifier`: an ability's "until end of turn" / "this turn" modifier (`Stat` COUNTER_POWER: +N on a battle card in the zones; COUNTER_PREVENTION: the monster card cannot be countered by N or lower; `Duration` END_OF_TURN), applied through `EffectHandler.apply_lasting_modifier` (hunterdurbin/godzilla-sim-issue-tracker#129, hunterdurbin/godzilla-sim-issue-tracker#123 row 23). Stored per copy on the target card's dict (`KEY`, never on the shared effect instance), read by EffectQueries (`get_zone_cp_breakdown` as a `cp` entry naming the source; `is_counter_prevented`) in the live turn only, logged when applied (`counter_power_increased` / `counter_prevention_granted`, inside the resolving ability), ended at 7.5.6 (`end_turn`, called by TurnManager after the end phase's 7.5.5 check timing) and, on a battle card, when it leaves the zones (10.8.2, LeaveZone). GameSerializer and StateCodec carry it (`per_copy_state_to_dict`). `check_card_lasting_state.py` keeps card scripts from storing their own |
| `effect_queries.gd` | Read-only modifier/blocking aggregation (injected into RulesEngine). `before_counter_phase_start(query)` keeps EBP02-029's projected doubling in the counter phase's first step, for the replay recorder only. `in_counter_view(pid, query)` runs `query` with its queries scoped to that player's counter phase (every `EffectContext` built inside reports that turn and phase; outside a view a context reads the live ones when asked). Card scripts read `ctx.is_own_turn()` / `ctx.phase`, never `game_state` directly (`check_card_turn_phase_reads.py`). It is how `RulesEngine.counter_numbers`, the bots and the board (`ModifierBreakdown.in_cp_view` / `in_threat_view` / `board_totals`) see a counter from any phase. `cannot_engage(pid, zone)` is the one engagement query (5.16.1: the opponent's rank restriction or the card's own `CardEffect.can_engage`, counter phase of the card's master's turn only): the card keeps its counter power (a `cp_no_engage` breakdown marker), and its Total breakdown Share adds 0 |
| `total_breakdown.gd` | `TotalBreakdown` (`EffectHandler.totals`, hunterdurbin/godzilla-sim-issue-tracker#238): the one answer to "what adds up to a seat's CP / threat total". `cp(seat)` / `threat(seat)` → ordered Shares (GLOSSARY: Share; a plain Dictionary: `loc` a `BoardLocation`, `kind`, source card, `printed`, `modifier`, `engages`, its ModifierBreakdown `entries`), built from EffectQueries' per-source breakdowns in the view the caller sets. CP: monster card's modifier, zones 1→8 (each battle card's counter power, 0 when it cannot engage, then its "add … to your total"), strategy zones 1→3. Threat: monster card, rage, zones, strategy zones. `RulesEngine.counter_numbers` sums them (through `q.totals`), `get_counter_passive_terms` names their sources, the bots read `zone_cps`, `MaxCounterState.breakdown(seat)` and the board (MatchView) read the Shares; static readers (`amount`, `sum`, `zone_cps`, `zone_cp_mods`, `zone_bonuses`, `non_engaging_zones`, `strategy_cp_mods`, `monster_cp_mod`, `printed_threat`, `variable_base`, `printed_*_shares`, `normalize`) work on either side of the wire |

Facade delegate rule: a delegate containing `await` becomes a coroutine —
keep query delegates sync. When calling the facade dynamically, hoist
a typed var first (`var handler: EffectHandler = s["effect_handler"]`) —
typed-array params + dynamic calls can silently abort coroutines.

## Per-card scripts

One script per card in per-set dirs (`ebp01/`–`ebp04/`, `esd01/`–`esd05/`,
`esc01/`, `efc01/`, `epr/`), named by card id (`ebp04_090.gd`). Each extends
the CardEffect base and overrides trigger virtuals; awakening effects key off
**monster_zone** (`AwakeningN` = `monster_zone >= N`), not rage.
Which cards override a hook, with their text and rulings:
`python3 scripts/tools/cards_with_hook.py <hook>`.

**Trigger filters are declared per printed ability** (ADR 0006): a
`const <METHOD>_ABILITIES := [{...}, ...]` directly above the method it
gates (only comment lines between), one dict of filter keys per printed
ability, in printed order. No const = one unfiltered ability; a query
virtual has exactly one entry. Keys per method: `TriggerEvent.SUPPORTED_KEYS`
(meanings in the `card_effect.gd` header). The registry validates a script's
declarations when it caches it (`TriggerGate.validate`: unknown key, a
method the script doesn't override, a condition keyword or `once_per_turn`
on a query virtual, more than one entry on a query virtual, a value of the
wrong type (`TriggerEvent.KEY_TYPES`), a value outside `TriggerEvent.KEY_VALUES`); a method whose
declaration fails matches nothing (fail closed, never unfiltered), and
`scripts/tools/check_ability_declarations.py` runs the same validation and
the placement rule over every script.
`<Dominate>` is active while your monster is in the same zone as, or ahead
of, the opponent's monster (12.10). A continuous <Dominate> ability (a
modifier, a play-rank reduction) reads `ctx.is_dominate()`; an automatic
one declares `"dominate": true` in its method's `<METHOD>_ABILITIES` and
TriggerGate checks it when the ability triggers, never at resolution
(10.6.7; ADR 0004, `check_card_condition_keyword_gate.py`). `<Awakening N>`
(12.4.2) works the same way: continuous abilities read
`ctx.is_awakening(N)`, automatic ones declare `"awakening": N`.

**Card scripts express intent; the engine enforces the rules.** A card script
should read like its card text: "move my monster to zone 8", "play this card
into zone 8", "destroy that card". It calls an EffectHandler primitive for
that intent, and the primitive applies every rule that follows from it:
crush, overload, play-zone legality, replacement effects, Revenge and other
automatic abilities entering standby. Card scripts never mutate zones or the
monster's position directly (`clear_zone`, `push_zone_card`,
`banish_or_discard`, assigning `monster_zone`), and never fire trigger bodies
by hand. If no primitive fits, add one to the engine instead of hand-coding
the rule in the card, so every card gets the rule the same way. Hand-coded
rule logic in a card script is where rules bugs come from.
The same goes for the game log: the primitive writes the line for what it
did (hunterdurbin/godzilla-sim-issue-tracker#123 row 20), so a card script
never calls `log_message.emit` (`scripts/tools/check_card_log_emits.py`;
its `ALLOWED` names the card-specific lines no primitive knows).
`scripts/tools/check_card_mutations.py` (pre-commit + CI) holds the line,
with no allow-list: it fails on zone / monster-position mutation
(`clear_zone(` / `push_zone_card(` / `banish_or_discard(`, assigning
`monster_zone`, writing `zones[...]`) and on writes to `hand` /
`discard_pile` / `main_deck` / `monster_deck` / `strategy_zones`. Add the
missing primitive instead.

A modifier an ability applies for a while ("this card gains +1000 counter
power for the rest of the turn", "cannot be countered … this turn") is the
engine's too: `apply_lasting_modifier` stores it on the card, logs it and
ends it. A card script keeps no state of its own — one effect instance
serves every copy for both players
(`scripts/tools/check_card_lasting_state.py`: no script-level `var`, no
card-dict turn stamp; its `ALLOWED` names the exceptions).
**A prompt is a key, not a sentence**: a script passes `"STR_EFF_…"`, or
`PromptText.of("STR_EFF_…_FMT", [n, PromptText.card(card)])` when it holds
values, for every prompt, option and reveal title, and compares prompts with
keys (`get_bot_choice`); the reader's screen translates
(`scripts/localization/README.md`, `scripts/tools/check_prompt_texts.py`).
**An effect is mandatory unless its text says otherwise** (Q333 "Q: Is this
effect mandatory? A: Yes."). A prompt offers a skip (`allow_skip`, `up_to`,
a `min_count` of 0) only when the card says "may" / "up to" (JA てよい /
N枚まで) or pays a "by doing X" cost (Q165: "For effects that say "by doing
X, do Y," you may choose not to do X."); otherwise it passes
`allow_skip = false` while a legal choice exists, and asks nothing (nothing
happens) when none does. Mind the primitives whose `allow_skip` defaults to
`true` (`search_discard`, `choose_discard_card`, `select_from_cards`).
`search_deck` may always fail to find (5.8.1.2; Q462 "Q: If a valid card
exists in the deck when searching, can you choose not to find it? A: Yes,
you may.").
`scripts/tools/check_card_mandatory_prompts.py` flags a skip on a card
without optional wording (hunterdurbin/godzilla-sim-issue-tracker#140).

Primitives by card-text intent, one row each: [PRIMITIVES.md](PRIMITIVES.md).
Find the row before writing a card script; add one with a new primitive.

**"Your opponent" at an All Together table: the opponent pool and the
card's opponent scope** (docs/adr/0011;
hunterdurbin/godzilla-sim-issue-tracker#211 rows 6, 7, 12). `ctx.opponents`
is the **opponent pool** (`GameState.opponent_pool`, AT-6.1): every opponent
on the owner's own turn, only the turn player on an opponent's turn, only
the counter opponent (`GameState.counter_opponent_id`, set by the counter
phase) in the owner's counter phase. It is read when asked, in the turn and
phase the context is evaluated in: a counter view of another seat's counter
phase has chosen no counter opponent yet, so every opponent, none isolated
(hunterdurbin/godzilla-sim-issue-tracker#271). At Head-to-head it is always
`[ctx.opponent]`. Each card's **opponent scope** is a row of the ledger
(`scripts/cards/all_together/ledger.md` → `AllTogetherOpponentScope`):

- `SINGLE` (player-directed): the script keeps reading `ctx.opponent`. The
  engine resolves it before the ability resolves
  (`EffectModule.resolve_opponent`, on every standby entry and the Burst
  discard: `TriggerDispatcher._resolving_opponent`). A pool of one is that
  player; a larger pool asks the effect controller
  `PlayerInput.choose_opponent(pid, candidates, prompt, OpponentChoice.PLAYER)`
  (row 7; the `*_among` target picks ask with `TARGET_BOARD`), inside the
  ability's resolution entry and before any target prompt. An opponent the
  triggering event already named (an opponent watcher's
  `TriggerEvent.against`, an `*opponent*` hook asked about one opponent:
  `EffectContext.name_opponent` / `opponent_named`) is kept — no prompt and
  no pool overwrite. A card with no
  ledger row counts as `SINGLE` and a run prints `[AllTogether] unscoped
  <id>` once.
- `PICK_ANY` (target picks): each card picked may belong to any opponent in
  the pool (AT-6.2.3). The script passes `ctx.opponents` to a pool-aware
  primitive (`destroy_zone_target(s)_among`). While it asks for the board
  (`TARGET_BOARD`), `EffectHandler.target_board_pick` (a `TargetBoardPick`:
  each board's pickable zones, the cards picked so far, the count) lets the
  board light every candidate's cards at once, so a click on a card answers
  both the board and the zone (OpponentChoiceAsk, a BoardAsks ask;
  hunterdurbin/godzilla-sim-issue-tracker#232). It is presentation only —
  the engine never reads it back — and lives beside the port rather than in
  it because `choose_opponent` names candidates only (bots, scripted input
  and every PlayerInput would otherwise carry a payload they ignore).
- `EACH` (unselective sweeps): "both players" / "each player" chooses no
  opponent, so it covers every player on anyone's turn, not only the pool
  (AT-6.2); in a counter phase the isolated players are left out (AT-5.4.2).
  The script loops `ctx.swept_opponents()` (after its own player), or
  `ctx.you_and_opponents()` for all of them in seat order. An `EACH` script
  that asks about "your opponent" reads `ctx.opponents`, the pool.
- `NONE`: the card never names an opponent.

Whatever the scope, `ctx.opponent` is the pool's one player when the pool
holds one: the turn player on an opponent's turn, the counter opponent in
the owner's counter phase. So an `EACH` script whose ability works only then
(<Opponent's Turn>, your counter phase, counter power) reads `ctx.opponent`
(hunterdurbin/godzilla-sim-issue-tracker#421). An ability declared
`"caused_by_opponent": true` names the controller of that effect as its
opponent (`TriggerGate._context`), like a watcher's event. Otherwise, on the
owner's own turn, until it is resolved and for every scope but `SINGLE`, it
is the previous player, so an unmigrated `PICK_ANY` / `EACH` script still
runs. Which `EACH` scripts read it, and why that is right:
`scripts/cards/all_together/ledger.md` § EACH scripts that read `ctx.opponent`.
Abilities resolved on the spot (an effect destroy's `on_destroy`, the
Rage-reset and destroy replacements, play costs) are not resolved yet: no
`SINGLE` card reads its opponent there today. Head-to-head never asks
`choose_opponent` (`tests/unit/effects/test_all_together_opponent_pool.gd`).

**Continuous `*opponent*` hooks, opponent watchers, <Opponent's Turn> and
<Dominate> are not scoped per card: they apply to every opponent**
(hunterdurbin/godzilla-sim-issue-tracker#211 rows 13, 14; ADR 0011).
EffectQueries asks a lock or modifier (`blocks_opponent_strategy_plays`,
`get_opponent_zone_cp_modifiers`, `get_opponent_field_rank_modifier`,
`prevents_opponent_invasion`, …) of every opponent of the affected player,
clockwise from their left, each with the affected player as its
`ctx.opponent` (`_build_context_against`); several opponents' modifiers add
up, the first blocker found is the one named (`active_card_owner` gives its
seat). TriggerDispatcher sends `on_opponent_rage_changed`, `on_opponent_draw`,
`on_opponent_zone_card_destroyed` and the opponent side of
`on_battle_card_played` to every opponent's cards, the event naming the
opponent it is about (`TriggerEvent.against`), who becomes the match's
`ctx.opponent` (a `SINGLE` card still resolves its opponent from the pool).
`ctx.is_opponent_turn()` is any turn that is not the owner's;
`ctx.is_opponent(pid)` any other seat. <Dominate> compares against the
opponent pool's most advanced monster (`TriggerFilters.dominate_holds`, the
one definition, read by `ctx.is_dominate()` and TriggerGate): your turn the
most advanced opponent, an opponent's turn the turn player, your counter
phase the counter opponent — provisional (row 14). No `1 - pid` seat
arithmetic in `scripts/effects/` (`check_effects_seat_arithmetic.py`; mark
documented Head-to-head-only code `# Head-to-head only`). Zone geometry
between players (columns 4.4.5.4, the zone 8 pair 4.4.5.2, left/right
4.4.5.5) is pairwise (row 9): you and each opponent X use the two-player
layout, and an effect reads it with the opponent it resolves against —
`ctx.opponent` once resolved or named (`is_in_opponent_monster_column`,
`ctx.get_opponent_column_zones_with_cards`), the opponent ids passed to
`get_adjacent_zone_refs`, the target of `destroy_zone_and_adjacent`
(`tests/unit/effects/test_all_together_pairwise_geometry.gd`).

**Lose abilities is one gate, not a per-card check** (GLOSSARY; ADR 0002).
`EffectQueries.has_abilities(card)` / `ability_remover(card)` ask every
active card's `makes_lose_abilities(ctx, card)` (EBP05-060) whether a
topmost monster card has lost its abilities; in an All Together counter
phase every card of an isolated opponent has lost them too
(`is_isolated_card`, AT-5.4.2: a rule, so no remover and no note; only in
the live turn, `is_isolated_in_view`,
hunterdurbin/godzilla-sim-issue-tracker#271);
`EffectModule.get_effect` / `has_trigger` and `TriggerGate` consult it, so a card that lost them has no
effect for any module — no trigger is collected, no modifier or restriction
is read, and <Overlord> stops blocking
(`EnterZone.can_play_monster_on_top(player, q)`). Template flags other than
`overlord` are not effect text. The gate notes the remover when it skips an
automatic ability that would otherwise have triggered (`lose_abilities`);
queries never note. Code that reads `registry.get_effect` directly (bot
heuristics, the serializer) sees the raw effect. Condition keywords on
automatic abilities (<Dominate>, <Awakening N>: `TriggerEvent.AUTOMATIC_KEYS`) are
gated by the same TriggerGate, when the ability triggers (ADR 0004, ADR 0006).

Continuous rules a card states about itself or its board are CardEffect
query virtuals the engine asks, never checks in the acting card:
`get_rage_floor` ("Rage cannot be reduced below N", RageMover.decrease),
`can_be_advanced_by_opponent` (MonsterMover.advance_monster_to_zone),
`can_be_moved` (the Moves), `hosts_play_on_top` ("play X from your hand on
top of this card, ignoring rank": RulesEngine + EnterZone),
`prevents_discard_return` (shuffle_discard_into_deck),
`locked_opponent_strategy_rank` (a per-card strategy lock on one original
rank; the main-phase pass logs it), and the
declaration keys (`TriggerEvent.SUPPORTED_KEYS` lists which
methods take which: e.g. `subject_trait` on on_battle_card_played /
on_hand_card_discarded, `caused_by_opponent` on on_destroy,
`invaded_by_opponent` on on_invasion_observed). Battle cards in zones may lower
other cards' play rank from the hand (`get_hand_play_rank_modifier`, EBP05-023);
the opponent's active cards may change battle cards in your hand
(`get_opponent_battle_hand_rank_modifier`, EBP05-065); a card may be played
from the hand ignoring its rank by its own text (`can_play_ignoring_rank`,
EBP05-060, `EffectQueries.ignores_play_rank`). A strategy card's
`on_strategy_area_left` fires whenever it leaves the strategy card area
(EBP05-058).
Where the engine acts on such a rule or modifier and it changes the outcome
(a refused move, a term of the counter being resolved, a rank modifier a
play used), it notes the card — `check_timing.note_passive_applied` /
`note_passive_terms` → `GameEvents.passive_applied`, the bot sim's
`[SimPassives]` counts (`tests/sim/README.md` § Coverage has the kinds and
sites). When the passive stops something — a protection, prevention or block
(`GameEvents.STOP_KINDS`) — the site calls `check_timing.note_passive_stopped`
instead, which also logs a rule-action line naming the card
(`GameLog.continuous_stop`) inside the cause scope open there, so it sits in the
ability or action it stopped (hunterdurbin/godzilla-sim-issue-tracker#123 row 22).
A yes/no block names its card through the query beside it that returns the
card (`monster_advance_blocker`, `opponent_monster_move_blocker`,
`own_invasion_blocker` / `invasion_blocker`; `rage_reduction_preventer_for`
takes the controller it judges, docs/adr/0008;
hunterdurbin/godzilla-sim-issue-tracker#130); the `is_*` form stays for the
board and the bots. An Invade block is noted where the main phase passes
(`TurnManager`, `RulesEngine.invasion_blocker`), and so is a lock on every
strategy play (EBP02-070, `opponent_strategy_plays_blocker`,
`RulesEngine.strategy_lock_blocker`): at every pass while the block is active,
whatever the hand holds, since a line that depended on the hidden hand would
reveal it; only public state gates them (not yet invaded; an empty strategy
zone) (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
The blocks that log their own line name their card the same way
(hunterdurbin/godzilla-sim-issue-tracker#132): `counter_prevented`
(`counter_preventer`: a lasting modifier's source, else a printed
`prevents_counter`), `end_phase_draw_blocked`
(`opponent_end_phase_draw_blocker`), `invade1_blocked`
(`invade1_cost_blocker`); an older token without the card renders the
card-less text.
Queries never note. A new passive hook gets a note at the engine
site that enforces it, or a changed card using only that hook reads
UNEXERCISED in every sim diff.

`scripts/tools/check_card_monster_zone_checks.py` (pre-commit + CI) holds
the line for play-zone legality: card scripts get legal zones from the
engine instead of comparing against the monster's zone index.
`scripts/tools/check_card_duplicate_helpers.py` (pre-commit + CI) fails on
a private helper copied into a second card script: a helper two cards
share goes in `CardUtils` or behind an EffectHandler primitive.

## Check timing — automatic abilities never interrupt an effect

Terms per `GLOSSARY.md`. `CheckTiming` (`effect_handler.check_timing`; `check_timing` in the modules) owns all of it.
Engine code runs an ability through `check_timing.run_effect(owner, card,
callback)`: it marks the ability active (read-only `active_player_id` /
`active_card`), announces it (`note_effect_resolving`) and restores the
outer ability afterwards. It also opens the **effect controller scope**
(`effect_controller_id` / `effect_controller_card`: whose card code is
running), which every other engine site that runs card code outside it opens
too (`open_controller` / `close_controller`: an on_destroy resolved on the
spot, a play cost, a Rage-reset replacement, a strategy-discard intercept, a
destroy replacement; `scripts/tools/check_effect_controller_scope.py`). Who
caused a destroy, a discard from the hand, a monster move or a Rage
reduction is read there (and the destroy / discard log lines and EBP05-020's
discard-return gate name it, hunterdurbin/godzilla-sim-issue-tracker#141; so
do the deck, shuffle, hand and placed-under lines,
hunterdurbin/godzilla-sim-issue-tracker#144; so do the effect-play line, the
lasting-modifier source and the on_opponent_draw source card,
hunterdurbin/godzilla-sim-issue-tracker#146), never from
`active_player_id` — that is -1 outside `run_effect` and the innermost
ability resolution's player when nested
(hunterdurbin/godzilla-sim-issue-tracker#49). A rule operation (Crush,
Overload, the Gain Rage / invasion cost discard, the start-phase Rage reset)
names no controller. `active_card` / `active_player_id` stay only for "which ability is
resolving" (the prompt highlight and summary, the bot's own-prompt card). **Operations report; the dispatcher submits.** An
operation that changes where cards are (destroy, enter, move, discard)
settles its Change, and the change finish's kind table calls the
dispatcher's change report (`dispatcher.trigger_X(...)`, ADR 0013); any
other operation (a phase, invade, a counter) calls its `trigger_X` itself.
Either way the dispatcher finds the
watching abilities and submits them (`check_timing.submit(entries)`,
synchronous). Operations never handle `StandbyEntry` arrays and nothing
resolves on the spot.
Entries resolve at the next check timing (rule 10.4.3) — `check_timing.resolve()`
after the current action or phase step (the TurnManager sites, 10.4.4.1 /
7.x), or between two abilities of a running pass. So one play's leave-play,
<Enter> and "when played" entries share one pool, the turn player picks
first, and rule actions (crush) run before any of them. Per 10.6.7 an entry
resolves even after its card changed areas (crushed, evolved over,
discarded); the only way one is dropped is its `still_applies` gate
(10.6.3.2). Code that drives the engine outside TurnManager (tests, bot
rollouts) calls `check_timing.resolve()` itself after the action. Only the
dispatcher's private `_collect_*` functions build `StandbyEntry` objects
(`scripts/tools/check_standby_entry_builders.py`). Never call a
trigger body directly from engine code. `submit` stamps each entry with a
submission sequence number (`StandbyEntry.seq`); the order-choice prompt
lists a player's abilities in that order. `submit` only marks the stack
changed: `GameEvents.effect_stack_changed` is published when `resolve()`
starts and between abilities of a pass.
This covers revenge and zone-card-destroyed watchers (single AND batch
destroys, Crush and Overload), on_discard_from_hand, and the area-changing hooks on_leave_play /
on_zone_changed (EBP04-067 link). One exception: an effect destroy resolves
the destroyed card's own `on_destroy` on the spot (`_destroy_by_effect`),
because queueing it would make `destroy_zones` a non-coroutine and trip
REDUNDANT_AWAIT at its ~100 awaiting call sites; Crush and Overload queue it.
**Replacement effects**
(`on_would_be_destroyed`, `can_be_destroyed`) are the exception: they resolve
at the moment of the action. An area-changing entry that has nothing left to
do when it comes up is dropped before the order prompt via
`area_change_still_applies` (10.6.3).

**Crush has one path** (why it runs after the report, not on the write: [ADR 0005](../../docs/adr/0005-crush-runs-after-the-operation-reports.md)). Outside a check timing, `CheckTiming.crush_now(player_id)`
(every player, turn player first — clockwise from them at All Together — when `player_id < 0`) is the only Crush
entry point: it performs the crush (replacement effects apply at that
moment) and the destroy submits the crushed card's leave-play, crush and
<Revenge> abilities to standby. It is the **zone-write hook**: every engine
operation that writes a player's zones or monster position ends with
`crush_now(<that player>)` (a monster step: both players), right after reporting its own event to
TriggerDispatcher (Crush is an interrupt, 11.1.2.1; the move's own abilities —
"monster advances", "reaches zone X" — still see the zone before it), with or without an
ActionHandler. `crush_now` returns each crushed player's destroy `Outcome`;
an invasion step stamps its <When invading> contexts with
`crush_destroyed_battle_card` (destroyed, not replaced) from it. That covers monster movement
(per step of an advance or retreat), `teleport` — which crushes only its
destination, e.g. EBP03-068 Godzilla Flies, and the counter retreat, which
crushes before the new monster's <Enter> — the battle-card Moves
(`EnterZone.move_stack` / `move_under`, `CardMover.swap_zones` /
`place_card_under_zone`) and the entries (`EnterZone.enter` / `enter_stack`,
a no-op: legality keeps them out of the monster's zone).
`scripts/tools/check_zone_write_crush.py` fails an engine function that
writes a zone without it, or that reports to TriggerDispatcher after it has
crushed (directly or through a same-file helper). Only a **battle card** on
top of the monster's zone is crushed (11.3.3; Q163: cards stacked underneath
are not in the zone): a strategy or monster card on top there is an illegal card, which
the next rule actions discard with its stack (11.4.1). State restores, hypothetical states and the board
editor (which crushes on a monster move only) write outside play and do not
crush. `check_timing.resolve()` runs the same crush as a rule action.

**"Then," is the one mid-effect rule-action point** (5.20.1.1). A card
script calls `reach_then()` where its text says "Then,": CheckTiming's
`perform_rule_actions` runs once there, the same step a check timing starts
with (10.4.3.1). In practice only illegal cards (11.4) can be waiting at that
point — crush is an interrupt the monster moves already perform, Overload happens at
placement (ADR 0001) and the reshuffle happens inside a draw — but the card
does not need to know which. Nothing in standby resolves at "Then,".

**Play-zone legality is enforced by the play primitives** (5.11.1.1),
through `EnterZone` — the one owner of rule legality (`EnterZone.rule_legal_zones`).
Every play (JA 出現: the Play action, effect plays from hand / deck /
discard, tokens and Evolve) refuses the monster zone and a zone the
opponent blocks (EBP02-055, Q270), stacks a stack-on-play card (Godzilla
Jr.), and fires the "when played" watchers — Evolve as a play from the deck
(Q176). An Evolve in a refused zone is not allowed: no question, no search and
no shuffle, whatever the deck holds, and the log shows it as `blocked`
(`CauseScope.note_blocked`; assumed, EC-8 in
`comprehensive_rules/edge-cases.md`).
Every play, an effect's like the Play action, also needs the card's own play
condition (`can_be_played`: EBP01-073, "This card cannot be played if you have
7 or fewer monster cards in your discard pile.";
hunterdurbin/godzilla-sim-issue-tracker#393): while it is not met, no zone is
legal for the card. And every play keeps to the card's required zones
(`get_required_play_zones`: EBP04-067, "This card can only be played in zone
8."; hunterdurbin/godzilla-sim-issue-tracker#387). Q215 (EBP01-073) settles the
condition; no ruling covers the zone limit, and Q215 is the closest (what an
effect does instead is EC-1 to EC-3, `comprehensive_rules/edge-cases.md`):
"Q: Even when played by another effect or swapped with a card
in hand, must this card still meet its appearance conditions? A: Yes, it does."
/ 「他のカードの効果による出現や「手札とエリアのカードを入れ替える」といった
効果の場合でも、このカードの条件を満たしていないと出現できないのですか？」
「はい、そうです。」, with Q269 (EBP02-055): "Q: If there is a mandatory effect
to “play” a card and another effect that says it “cannot be played,” what
happens? A: It cannot be played. In general, “cannot” takes priority." /
「「出現させる」という強制効果と、「出現できない」という効果がある場合、結果として
はどうなりますか？」「出現できません。 基本的には「できない」が優先されます。」
A battle card left with no legal zone is not listed as playable
(`RulesEngine.get_playable_battle_cards`;
hunterdurbin/godzilla-sim-issue-tracker#381), and an effect that picks the card
to play asks `can_card_be_played(player_id, card)` (some zone is legal, so its
own play condition is met: EBP03-080, EBP02-T04) or `legal_play_zones` before
it offers the card.

**An optional deck search is asked first**
(hunterdurbin/godzilla-sim-issue-tracker#418): "Search your deck to evolve
<card>?" before every Evolve that is allowed, "Search your deck?" before a
"you may search your deck" (`may_search_deck`: EBP04-072). The question comes
whether or not the deck holds a valid card, and says nothing about it; no
deck card is shown, or sent to an online player, before they agree. Declining
is no search: no shuffle, and nothing that depends on the search (Q124 for
Evolution; for EBP04-072 our assumption, EC-7 in
`comprehensive_rules/edge-cases.md`). Agreeing and then skipping is a search
that found nothing, so the deck is shuffled (Q798).

*Rules note — "Don't evolve" on an effect's evolve.* An effect that evolves
one named target (The Legend of Infant Island ESD02-014, Yakusugi EBP03-075,
Destoroyah Aggregate Form ESD04-002, Ghogo EBP03-042, Godzilla(1995)
ESC01-002) offers "Don't evolve" too: no ruling covers the single-target
case, so it rests on Q234/Q457 "A: No. Since 【Evolution】 itself is
optional, you may choose to evolve only one of the cards, even if there are
multiple." / 「【進化】そのものが任意なので、例えば２枚のうち１枚だけ
進化させることもできます。」 Every evolve goes through `perform_evolution`,
so every one offers it.
`play_battle_card_from_hand` / `_from_deck`, `play_from_discard` and
`create_token_in_zone` refuse an illegal zone and report "not
played" (`false` / `-1`) and the card stays in its area — hand, discard
(back on the pile when `search_discard` had taken it out,
`EnterZone.return_unplayed`), or (for a deck card the caller already took out)
back on the deck bottom. Card scripts
ask `legal_play_zones(player_id, card, near_zone := -1)` which zones to offer
(`near_zone` keeps only the zones adjacent to it; a fixed-zone offer checks
`zone_idx in legal_play_zones(...)`, EBP04-077) and never compare against
`monster_zone` themselves. The engine's own zone-picking plays (tokens,
`play_battle_cards_in_zones`, `play_from_discard` / `_or_skip`) share one
`CardMover._prompt_zone_and_enter`: legal zones minus the zones this effect
already used (5.11.1.3), prompt, enter. An effect that plays several given
cards (`play_battle_cards_in_zones`, `play_stacks_under_strategy`) also keeps
the only zone a waiting card has left for that card, while the card being
played has another (`_zones_to_avoid`).

**Standby is one pool** (`CheckTiming.submit` queues; `CheckTiming.resolve`
runs the pass). Before every ability: rule actions, then merge everything
that entered standby meanwhile, then the turn player picks one of ALL their
entries — or, if they have none, the non-turn player picks one of theirs
(10.4.3.1–10.4.3.4). At an All Together table the picker is the first seat
with an entry, clockwise from the turn player (AT-6.3.1,
hunterdurbin/godzilla-sim-issue-tracker#211 row 15). A turn-player ability
triggered mid-way through another player's abilities therefore resolves next.

## Conditional triggers — `ability_applies`

Every ability whose declared keys pass when its trigger occurs enters
the standby batch — the Pending Effects list and (with 2+ entries) the
10.6.3.1 order-choice prompt. The optional trigger-time gate

```gdscript
func ability_applies(ctx: EffectContext, event: TriggerEvent, ability: int) -> bool
```

(TriggerGate's last step, for every filtered method — check
`event.method`; `false` = that printed ability never enqueues) exists for
exactly TWO narrow classes, and the default is to NOT use it:

- **Do not gate ordinary conditions** (board-state "if" clauses, target
  availability). Conditions are checked in the body at RESOLUTION time on
  purpose: an earlier pending effect in the same batch can make them true —
  e.g. a card played into your zones by another standby effect still counts
  for an "if you have 2 or more battle cards" ability. A collection-gated
  card would never have entered the batch, so gating changes gameplay, not
  just UI. Condition keywords (<Dominate>, <Awakening N>) are the
  exception: they make the ability active, so they decide whether it
  triggers (10.3.3, 10.6.2). A monster advanced into zone 4 by another
  standby effect does not get an <Awakening 4> ability that did not
  trigger. They are declaration keys, not `ability_applies`
  (ADR 0004).
- **Gate ONLY armed delayed triggers** — "If you do[, then] … at the
  beginning of <phase>" abilities whose arming event is completed and
  CANNOT occur during the current batch. Examples: `epr_016.gd` (armed by
  its own counter-phase placement, recorded as a turn-stamped per-copy
  flag on the card dict) and `ebp01_012.gd` ("if this card invaded this
  turn" — `has_invaded_this_turn` is set only by the main-phase invade
  action, never by effects). An unarmed copy's trigger does not exist, so
  it must not appear in Pending Effects.
- **Trigger-moment conditions:** a condition checked once, when the
  trigger occurs, and never re-checked at resolution — `ebp03_067.gd` (the
  2-color check when it is discarded from hand, e.g. as an invasion cost:
  evaluated before invasion movement/crush mutate the board). No official
  Q&A fixes this timing (EBP03-067's Q383 — playing via effects regardless
  of the monster zone — and Q425, Q431, Q437 and Q483 rule on other points);
  it is the engine's reading of the "When …, if …" text. Branch on
  `event.method`; the body does not re-check. This replaces the former `discard_from_hand_condition` virtual.
- When you do gate: read PUBLIC state only (the pending list is visible to
  both players — hand/deck contents would leak), and keep the body
  re-check (except for a trigger-moment condition above).
- The virtual is direct-called, so it is not in METHODS (§ Codegen).

## Codegen — trigger_map.gd

`trigger_map.gd` is GENERATED by `generate_trigger_map.sh` (the pre-commit
hook in `githooks/` regenerates it when this dir changes). Rules:

- **NEVER run the script while a headless game/harness is running** — it
  rewrites trigger_map.gd mid-load.
- Adding a new CardEffect virtual? Add it to `METHODS` in
  `generate_trigger_map.sh` too — unless it is **direct-called**: bound and
  called by the engine, never gated by `has_trigger()`. A direct-called
  virtual is NOT added to METHODS; it is exempted in
  `tests/unit/effects/cards/test_effect_smoke.gd` `METHODS_EXEMPT_NAMES`
  instead. Today: `ability_applies` (TriggerGate's trigger-time gate),
  `area_change_still_applies` (10.6.3 resolution-time gate) and
  `when_invading_copy_variant` (order-prompt key of a 【When Invading】
  copy, see the `standby_entry.gd` row above).
- The unit-test smoke suite (`tests/unit/effects/cards/`) FAILS if
  trigger_map.gd is stale — that's the currency gate.

## Testing

Every effect script is covered in `tests/unit/effects/cards/` (smoke +
cluster + bespoke suites; membership ledger in `classification.md` there).
Real card dicts come from `tests/fixtures/real_cards.gd`
(`Real.instance(id)`) — never raw CardData templates. New/changed card
effects require updated tests.
