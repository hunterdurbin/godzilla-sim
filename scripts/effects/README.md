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
module calls another module directly (`dispatcher.trigger_enter`,
`queries.should_stack_on_play`); it uses the facade `h` only for what the
facade itself owns — its signals (`log_message`, `card_evolved`, …) and the
player-prompt primitives with their UI state (`select_zone_target`,
`select_choice`, `reveal_cards`, …).

Everything outside the card scripts — core resolvers and TurnManager, the
board UI, the bot, tests — calls the modules too (`effect_handler.queries`,
`.dispatcher`, `.check_timing`, `.destruction`, `.mover`, `.monster_mover`, `.rage_mover`,
`.enter_zone`, `.leave_zone`, `.registry`; the `ActionResolver` base forwards them). A
facade method that no card script calls doesn't belong on the facade:
`scripts/tools/check_effect_handler_card_api.py` (pre-commit + CI) fails on
a public EffectHandler method with no caller under `scripts/effects/<set>/`,
on a card script that reaches past the facade into a module
(`ctx.effect_handler.queries.…`), and on any `effect_handler.<name>` that
names no EffectHandler member (untyped receivers fail only at runtime).

| Module | Role |
|---|---|
| `effect_registry.gd` | Effect/filter loading + caching (test injection point) |
| `trigger_filters.gd` | Pure static `TRIGGER_FILTERS` DSL evaluation |
| `check_timing.gd` | `CheckTiming`: single owner of check timing (10.4.3) — rule actions (crush, illegal cards), the standby pool, the active ability (`get_active_effect_summary`), `run_effect`, `note_effect_resolving`, `note_passive_applied` / `note_passive_terms` |
| `standby_entry.gd` | `StandbyEntry`: one ability in standby (player, card, callback, `still_applies`) |
| `trigger_dispatcher.gd` | `trigger_*`: operations report what happened; each finds the watching abilities (private `_collect_*`, the only `StandbyEntry` builders) and submits them to `check_timing`. Also `apply_rage_reset` |
| `destruction_engine.gd` | The one destroy operation, `destroy(target, zone, cause)` — cause EFFECT / CRUSH / OVERLOAD decides protection (effect only), replacement (all) and <Revenge> (not Overload); on_destroy and the destroyed watchers fire for all three; the card itself leaves through `LeaveZone` (the discard pile, or the deck bottom when replaced); submits the abilities it triggers itself and returns an `Outcome` (card, replaced). Also the effect-driven destroy prompts and strategy destruction |
| `enter_zone.gd` | `EnterZone`: the one "card enters a zone" operation, `enter(player_id, card, zone, source)` — source HAND (the Play action or an effect) / DECK / DISCARD / TOKEN / EVOLUTION; the Moves `move_stack` (a stack to another zone) and `move_under` (a card under another zone's card), which fire `on_zone_changed`; `play_monster(player_id, card, source)` — source HAND (the Play action) / MONSTER_DECK (an effect play or the counter rank-up, a play by 5.11.2 / Q288; refused, returning false, on top of an <Overlord> — `can_play_monster_on_top`, also asked by RulesEngine) — and `play_strategy(player_id, card, source, by_effect, zone_idx)` (the Activate action, by_effect = false, and effect plays). `enter_stack(player_id, stack, zone)` plays a stack placed under a strategy card back, still stacked (EBP05-058). Owns rule legality (`is_rule_legal`, also asked by RulesEngine, which keeps cost legality), stack-on-play or Overload, placement + signals + log, and submits the leave-play, <Enter> and "when played" entries together |
| `leave_zone.gd` | `LeaveZone`: the one "battle card leaves a zone" operation (GLOSSARY: Leave), `leave(player_id, zone, destination)` — destination DISCARD / HAND / DECK_TOP / DECK_BOTTOM. Owns emptying the zone (sole `clear_zone(` caller with EnterZone's Moves, `scripts/tools/check_clear_zone_owner.py`), a token disappearing (9.1.4.2), the cards under it to the discard pile and the `on_leave_play` standby. Destroy, the deck-bottom return and the 11.4 cleanup call it; strategy-zone exits don't. Also `place_under_strategy`, the one way out of a zone that is no Leave (EBP05-058) |
| `card_mover.gd` | Hand/deck/discard traffic, zone prompts, token instances; its play primitives call `EnterZone` |
| `monster_mover.gd` | Monster movement: the sole writer of `monster_zone` during play (advance with `from_invasion`, retreat, teleport, counter retreat) + the effect-facing move entry points |
| `rage_mover.gd` | `RageMover`: the sole writer of Rage during play (`scripts/tools/check_rage_writers.py`). `increase(pid, n, cause)` — cause GAIN_RAGE_ACTION / MONSTER_PLAY / EFFECT picks the log line; every increase emits `rage_gained` and submits the Rage abilities (one per point for increase watchers, Q381). `decrease(pid, n, reducer_id)` — the caller names the reducer (the effect's controller; -1 = a rule), never the resolving ability's player (hunterdurbin/godzilla-sim-issue-tracker#48); it goes to `prevents_rage_reduction`, so EBP03-004 stops only the opponent's effects; leaves the RAGE markers EBP04-089 claims. `reduce_by_half(pid, reducer_id)` / `set_to_zero(pid, reducer_id)` — rule 5.19.2 / 5.19.3 (ValueChange arithmetic) through `decrease`, so the Rage floor (5.19.2.1) and prevention apply. `reset(pid)` — the 7.2.4 start phase, a 5.19.3 set to 0 (reducer -1, a rule), keeping the EBP04-010 intercept. `EffectHandler.gain_rage` / `reduce_rage(pid, n, ctx.owner.player_id)` / `reduce_rage_by_half` / `set_rage_to_zero` forward to it |
| `value_change.gd` | `ValueChange`: rule 5.19 double / reduce by half / set to 0 — each a change by an amount fixed from "the value … at the point in time this effect was first applied". Static arithmetic (`double_increase` 5.19.1 / 5.19.1.1, `half_decrease` 5.19.2, `set_to_zero_change` 5.19.3) for every site, and `double_counter_power_for_turn`: a fixed counter-power increase stamped on each battle card's dict for the rest of the turn (`turn_cp_increases`; EffectQueries adds it as `cp_double`; LeaveZone ends it, 10.8.2; GameSerializer carries it) |
| `effect_queries.gd` | Read-only modifier/blocking aggregation (injected into RulesEngine). `in_counter_view(pid, query)` runs `query` with its queries scoped to that player's counter phase (every `EffectContext` built inside reports that turn and phase; outside a view a context reads the live ones when asked). Card scripts read `ctx.is_own_turn()` / `ctx.phase`, never `game_state` directly (`check_card_turn_phase_reads.py`). It is how `RulesEngine.counter_numbers`, the bots and the board (`ModifierBreakdown.in_cp_view` / `in_threat_view` / `counter_labels`) see a counter from any phase. `cannot_engage(pid, zone)` is the one engagement query (5.16.1: the opponent's rank restriction or the card's own `CardEffect.can_engage`, counter phase of the card's master's turn only): the card keeps its counter power (a `cp_no_engage` breakdown marker), `get_non_engaging_cp` takes it out of the total and `get_counted_zone_cps` is what each zone adds (bots, deck analysis) |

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
`<Dominate>` is active while your monster is in the same zone as, or ahead
of, the opponent's monster (12.10). A continuous <Dominate> ability (a
modifier, a play-rank reduction) reads `ctx.is_dominate()`; an automatic
one declares TRIGGER_FILTERS `"dominate": true` on its method and the
dispatcher checks it when the ability triggers, never at resolution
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
`scripts/tools/check_card_mutations.py` (pre-commit + CI) holds the line,
with no allow-list: it fails on zone / monster-position mutation
(`clear_zone(` / `push_zone_card(` / `banish_or_discard(`, assigning
`monster_zone`, writing `zones[...]`) and on writes to `hand` /
`discard_pile` / `main_deck` / `monster_deck` / `strategy_zones`. Add the
missing primitive instead.

Primitives for the common intents (all on EffectHandler):

| Card text | Primitive |
|---|---|
| "<Destroy> this card / that card" | `destroy_zones` (+ the `destroy_zone_target(s)` prompt variants) |
| "up to X" where the card fixes which ones (e.g. "starting with the lowest-numbered zone") — rule 1.3.6, 0 is legal | `choose_up_to_count` (a `select_choice` of "N" … "0"; the bot scorer reads "destroy N"), then act on that many. Up to X *chosen* targets: the `up_to` of `destroy_zone_targets` |
| "play ... from your discard pile / hand / deck" (overloads, fires <Enter>) | `play_from_discard`, `play_battle_card_from_hand`, `play_battle_card_from_deck` (`stack_on_top` for "play it on top of") |
| "choose a card in your hand" (card stays put) / take it / discard it | `choose_hand_card` / `take_hand_card` / `select_hand_card` |
| "move this card / a battle card to a zone" | `move_zone_stack` (overloads), `swap_zones` |
| "place <card> under this card" (from the discard pile too: "if you sent …, place it underneath this card") | `place_card_under_zone` |
| "place <cards> from your discard pile / monster deck under your monster card" / "underneath this card" (the monster) | `place_cards_under_monster` (bottom of the invading monster's stack; no Leave, fires nothing, logs one line; the stack survives a monster play on top) |
| "add <card> to your hand" / "return it from your discard pile to your hand" | `add_card_to_hand(s)` / `return_discard_to_hand` (fires on_card_returned_from_discard) |
| "send it to your discard pile" (already out of the deck, e.g. revealed) / "discard your (entire) hand" | `discard_cards` / `discard_hand_to(pid, 0)`. Both log one line. Every discard from hand (Gain Rage, invasion cost, effects) goes through the engine-internal `CardMover.discard_from_hand(pid, cards, cause)`, which fires all discard watchers in one batch; card scripts reach it through `select_hand_card` / `discard_hand_to`, never `take_hand_card` + `discard_cards` |
| "look at the top N cards, put any number on top in any order, send the rest to your discard pile" | `arrange_deck_top` |
| "reveal the top N cards of your deck" (the card's own select prompt shows them) / with a reveal overlay | `take_deck_top` / `reveal_deck_top` |
| "reveal the top N cards, add 1 <card> from among them to your hand, return the rest and shuffle" | `reveal_deck_top_add_to_hand` |
| "a battle card with <Revenge>" | `card_has_revenge` |
| "add the counter power of <that battle card>" | `zone_counter_power` |
| "return the rest to your deck and shuffle it" / "then shuffle your deck" | `shuffle_cards_into_deck` |
| "put this card under <card> in your zones" | `move_zone_card_under_zone` (a Move: fires on_zone_changed) |
| "add all cards under this card to your hand" | `return_cards_under_top_to_hand` (sync — safe in replacement hooks) |
| "play / put into play / place … and activate a strategy card" (from deck, discard or hand; 5.9.1 activate = play) | `play_strategy_from_effect` |
| "place a card from your strategy zone under <card>" | `move_strategy_card_under_zone` |
| "place <battle cards in your zones> underneath this card, keeping them stacked" (a strategy card; neither a Move nor a Leave — GLOSSARY: Place under a strategy card) | `place_battle_cards_under_strategy` (stacks kept in `PlayerState.stacks_under_strategy`, keyed by the strategy card's instance id; public, saved and synced) |
| "play each battle card underneath it, keeping them stacked (you choose the zones)" | `play_stacks_under_strategy` (`EnterZone.enter_stack`: rule legality only, the top card's <Enter> fires; a stack with no legal zone goes to the discard pile) |
| "you have N strategy zones" | `ensure_strategy_zone_count` |
| "move your monster" | `advance_monster_to_zone`, `retreat_monster_to_zone`, `teleport_monster` |
| "halve <player>'s <Rage>, rounding up" (5.19.2: a decrease by half the Rage now, rounded down; 5.19.2.1: a Rage floor stops it there, prevention applies) | `reduce_rage_by_half` |
| "set <player>'s <Rage> to 0" (5.19.3: a decrease by the Rage now — floors and prevention apply) | `set_rage_to_zero` |
| "for the rest of the turn, double the counter power of <battle cards>" (5.19.1: a fixed increase equal to the counter power when it resolves; later modifiers add, not double) | `double_counter_power_for_turn` |
| "each player returns all cards in their hand to their deck and shuffles it" (not a discard) | `shuffle_hand_into_deck` (one log line with the count) |
| "draw N cards" | `draw_cards` (the opponent's `on_opponent_draw` watchers enter standby with the drawing effect's card, EBP05-046; `check_card_mutations.py` flags `ctx.owner.draw_cards(`) |
| "send all cards underneath this card to your discard pile" | `send_cards_under_top_to_discard` (no Leave, fires nothing) |
| "add +N counter power to your total" (a battle card) | `get_total_cp_modifier` on the card — the total's, not the card's counter power (EffectQueries.get_zone_total_cp_modifiers; the board badges it via `ModifierBreakdown.zone_total_cp`, Max Counter via `zone_total_mods`) |
| "This ability can only activate once per turn" | TRIGGER_FILTERS `"once_per_turn": true` (on_rage_changed only so far): CheckTiming records the activation (PlayerState.note_ability_activated) |
| "… Then, …" (5.20.1.1: rule actions are performed when the effect reaches "Then,") | `reach_then()` at that point — sync, never prompts; the crush and illegal cards run, their abilities wait in standby for the check timing after the effect. `check_card_then_rule.py` holds every scripted card with "Then," in its text to it |

**Lose abilities is one gate, not a per-card check** (GLOSSARY; ADR 0002).
`EffectQueries.has_abilities(card)` / `ability_remover(card)` ask every
active card's `makes_lose_abilities(ctx, card)` (EBP05-060) whether a
topmost monster card has lost its abilities; `EffectModule.get_effect` /
`has_trigger` consult it, so a card that lost them has no effect for any
module — no trigger is collected, no modifier or restriction is read, and
<Overlord> stops blocking (`EnterZone.can_play_monster_on_top(player, q)`).
Template flags other than `overlord` are not effect text. The dispatcher
notes the remover when it skips an ability (`lose_abilities`). Code that
reads `registry.get_effect` directly (bot heuristics, the serializer) sees
the raw effect. Condition keywords on automatic abilities (<Dominate>,
`TriggerFilters.CONDITION_KEYWORDS`) are gated at the same dispatch point,
`EffectModule.has_trigger`, when the ability triggers (ADR 0004).

Continuous rules a card states about itself or its board are CardEffect
query virtuals the engine asks, never checks in the acting card:
`get_rage_floor` ("Rage cannot be reduced below N", RageMover.decrease),
`can_be_advanced_by_opponent` (MonsterMover.advance_monster_to_zone),
`can_be_moved` (the Moves), `hosts_play_on_top` ("play X from your hand on
top of this card, ignoring rank": RulesEngine + EnterZone),
`prevents_discard_return` (shuffle_discard_into_deck),
`blocks_opponent_strategy_card` (a per-card strategy lock), and the
TRIGGER_FILTERS keys `played_trait` (on_battle_card_played) and
`caused_by_opponent` on on_destroy. Battle cards in zones may lower other
cards' play rank from the hand (`get_hand_play_rank_modifier`, EBP05-023);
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
sites). Queries never note. A new passive hook gets a note at the engine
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
outer ability afterwards. **Operations report; the dispatcher submits.** An
operation (destroy, enter, move, invade, discard) calls
`dispatcher.trigger_X(...)` for what happened; the dispatcher finds the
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
(both players, turn player first, when `player_id < 0`) is the only Crush
entry point: it performs the crush (replacement effects apply at that
moment) and the destroy submits the crushed card's leave-play, crush and
<Revenge> abilities to standby. It is the **zone-write hook**: every engine
operation that writes a player's zones or monster position ends with
`crush_now(<that player>)` (a monster step: both players), right after reporting its own event to
TriggerDispatcher (Crush is an interrupt, 11.1.2.1; the move's own abilities —
"monster advances", <When invading>'s `zone_had_card` — still see the zone
before it), with or without an ActionHandler. That covers monster movement
(per step of an advance or retreat), `teleport` — which crushes only its
destination, e.g. EBP03-068 Godzilla Flies, and the counter retreat, which
crushes before the new monster's <Enter> — the battle-card Moves
(`EnterZone.move_stack` / `move_under`, `CardMover.swap_zones` /
`place_card_under_zone`) and the entries (`EnterZone.enter` / `enter_stack`,
a no-op: legality keeps them out of the monster's zone).
`scripts/tools/check_zone_write_crush.py` fails an engine function that
writes a zone without it. State restores, hypothetical states and the board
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
(Q176). Only the Play action also applies the card's required zones.
`play_battle_card_from_hand` / `_from_deck`, `play_from_discard` and
`create_token_in_zone` refuse an illegal zone and report "not
played" (`false` / `-1`) and the card stays in its area — hand, discard,
or (for a deck card the caller already took out) back on the deck bottom. Card scripts
ask `legal_play_zones(player_id, card, near_zone := -1)` which zones to offer
(`near_zone` keeps only the zones adjacent to it; a fixed-zone offer checks
`zone_idx in legal_play_zones(...)`, EBP04-077) and never compare against
`monster_zone` themselves. The engine's own zone-picking plays (tokens,
`play_battle_cards_in_zones`, `play_from_discard` / `_or_skip`) share one
`CardMover._prompt_zone_and_enter`: legal zones minus the zones this effect
already used (5.11.1.3), prompt, enter.

**Standby is one pool** (`CheckTiming.submit` queues; `CheckTiming.resolve`
runs the pass). Before every ability: rule actions, then merge everything
that entered standby meanwhile, then the turn player picks one of ALL their
entries — or, if they have none, the non-turn player picks one of theirs
(10.4.3.1–10.4.3.4). A turn-player ability triggered mid-way through the
non-turn player's abilities therefore resolves next.

## Conditional phase-start triggers — `phase_start_applies`

Every card whose `TRIGGER_FILTERS` pass at a phase start enters the standby
batch — the Pending Effects list and (with 2+ entries) the 10.6.3.1
order-choice prompt. The optional collection-time gate

```gdscript
func phase_start_applies(ctx: EffectContext, phase: CardEnums.GamePhase) -> bool
```

(consulted in `trigger_dispatcher._collect_phase_entries`; `false` = the
card never enqueues) exists for exactly ONE narrow class, and the default
is to NOT use it:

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
  trigger. They are TRIGGER_FILTERS keys, not `phase_start_applies`
  (ADR 0004).
- **Gate ONLY armed delayed triggers** — "If you do[, then] … at the
  beginning of <phase>" abilities whose arming event is completed and
  CANNOT occur during the current batch. Examples: `epr_016.gd` (armed by
  its own counter-phase placement, recorded as a turn-stamped per-copy
  flag on the card dict) and `ebp01_012.gd` ("if this card invaded this
  turn" — `has_invaded_this_turn` is set only by the main-phase invade
  action, never by effects). An unarmed copy's trigger does not exist, so
  it must not appear in Pending Effects.
- When you do gate: read PUBLIC state only (the pending list is visible to
  both players — hand/deck contents would leak), and keep the body
  re-check.
- The virtual is direct-called (like `serialize_state`): do NOT add it to
  `generate_trigger_map.sh` METHODS — it is exempted in
  `test_effect_smoke.gd` `METHODS_EXEMPT_NAMES`.

## Codegen — trigger_map.gd

`trigger_map.gd` is GENERATED by `generate_trigger_map.sh` (the pre-commit
hook in `githooks/` regenerates it when this dir changes). Rules:

- **NEVER run the script while a headless game/harness is running** — it
  rewrites trigger_map.gd mid-load.
- Adding a new CardEffect virtual? Add it to `METHODS` in
  `generate_trigger_map.sh` too.
- The unit-test smoke suite (`tests/unit/effects/cards/`) FAILS if
  trigger_map.gd is stale — that's the currency gate.

## Testing

Every effect script is covered in `tests/unit/effects/cards/` (smoke +
cluster + bespoke suites; membership ledger in `classification.md` there).
Real card dicts come from `tests/fixtures/real_cards.gd`
(`Real.instance(id)`) — never raw CardData templates. New/changed card
effects require updated tests.
