# scripts/bot/ — bot AI

## Files

| File | Role |
|---|---|
| `bot_player.gd` | `BotPlayer` — the decision brain. Subscribes to the same `SignalPlayerInput` request signals a human UI uses and resolves them (`_on_*` handlers), orchestrates main-phase action choice, owns combo integration. Delegates detail work to the helpers below |
| `bot_scoring.gd` | Card/trigger/synergy scoring, rank-up + choice-option scoring, card sort/pick utilities |
| `bot_zone_picker.gd` | Battle-zone priority and own/opponent zone-target picking |
| `bot_invasion.gd` | Invade decisions: which card, when blocked by rage/cost, best/worst invade picks |
| `bot_selections.gd` | Discard-index and evolution-card picking |
| `bot_cancelled_plays.gd` | The (action, card base id, zone) plays the engine cancelled this main phase; `BotPlayer` and the KAIJU candidates leave them out (§ Cancelled plays) |
| `bot_config.gd` | `BotConfig` — difficulty presets (`Difficulty` enum incl. `KAIJU`), tuning knobs, and the `kaiju_eval_weights` per-phase evaluation weights |
| `bot_combo.gd` | Combo planning base (multi-turn play sequences) |
| `bot_combo_shin.gd` | The Shin counter-retreat setup combo (see `docs/combos/shin-combo-paths.md`) |
| `kaiju/` | KAIJU-tier turn-plan search: beam search over own-turn action sequences on cloned scratch matches (see `kaiju/README.md`). Gated on `config.use_planner`; EASY/NORMAL/HARD never enter it |

## How decisions flow

The bot is just another `PlayerInput` consumer: the engine emits
`choice_requested` / `zone_target_requested` / … on `SignalPlayerInput`, the
bot computes an answer and calls the matching `resolve_*()`. Main-phase
action choice runs through card scoring (`_score_card` + trigger/synergy
bonuses), invasion decisions, and zone priority; combos override greedy
choices when a plan is viable. Decision-path diagrams:
`docs/bot-decisioning-paths/`.

Pacing (hunterdurbin/godzilla-sim-issue-tracker#256): every answer (turn
action, prompt answer, draw / next-turn confirmation) first awaits
`_delay()`, only with a `scene_tree`. It waits for a Quiet board first: the
board's `PresentationGate` (`presentation_gate`, handed over by
`GameSession.setup_bots`), woken by `PresentationGate.wait_change` and
capped by `quiet_board_ceiling` (about 3 s), after which the bot acts anyway,
warns (`quiet_board_ceiling_hit`) and counts `quiet_board_ceiling_hits`.
Then it pauses for `config.action_delay`. A match that ends (or is torn
down) during the wait skips the pause.

No timer is made inline in an `await` (`_timeout_after`,
`PresentationGate.wait_change`): the coroutine would hold it, and a quit
before it fires leaks both. The bot never reads `scenes/`; without a gate
(the sims, KAIJU rollouts, unit tests, the headless server) it never waits.

Helper pattern: each helper is `RefCounted` holding a **weakref**-backed
`_bot: BotPlayer` property (a strong back-ref would form an uncollectable
RefCounted cycle with the bot's strong ref to the helper). Method bodies were
moved verbatim; `bot_player.gd` keeps one-line delegates, so every call site
— and therefore the global-RNG call order — is unchanged.

## Card-declared hints

Card scripts tell the bot what they want through CardEffect bot virtuals
(`scripts/effects/card_effect.gd`): `get_bot_tags`, `bot_can_fulfill_*`,
`get_bot_destroy_max_rank`, … `bot_can_fulfill_on_enter`, `_on_when_invading`,
`_on_phase_start` and `_on_invasion_observed` also take the bot's
EffectHandler (optional, last), so a hint can ask the query its effect asks
(EBP05-062 Gravity Beam:
`get_half_reducible_rage_by_opponent`, the Rage floor and reduction
prevention, judged as the opponent's effect since no card code runs yet).
Hints that read Rage for an opponent-Rage reduction resolving on the bot's
own turn answer through `CardEffect.opponent_rage_reducible_now` (or
`get_half_reducible_rage_by_opponent` for a halving), never `has_rage()`
or `.rage > 0`, and keep the card's own condition or
cost (EBP04-042's discard pile, EBP03-034's strategy card in hand); one that
can resolve on the other turn reads the printed Rage (EBP03-060, the
allowlist of `scripts/tools/check_bot_hint_rage_reads.py`). The scorer's
list is `BotScoring._HANDLER_FULFILL_METHODS`. Two of them steer a choice directly:

- `bot_prefers_invasion_cost(owner, opponent, cost_card, effect_handler)` on the invading
  monster — the cost that makes its own effect fire (EBP05-015 / -017 / -019
  want a 《MINUS ZERO》 card, `CardUtils.is_minus_zero_cost`). The hint asks the
  queries the effect asks (EBP05-015 the field rank, -017
  `CardEffect.opponent_rage_reducible_now`), so hint and effect cannot drift. `BotInvasion.invasion_cost_preference`;
  HARD prefers it within the icon count it would pick anyway, KAIJU adds it as an extra INVADE
  candidate so the search weighs the effect against the cheapest cost.
- `bot_can_fulfill_on_when_invading(owner, opponent, effect_handler)` / `bot_wants_invasion(owner, opponent)`
  on the invading monster — the invasion payoff: a <When Invading> ability
  that can fire now, or one that needs this turn's invasion (EBP05-001's
  "if this card invaded this turn"). A COUNTER bot, and a BALANCED one off
  its zone schedule, otherwise never invade before the win; with a payoff
  they invade for it (`BotInvasion.has_invasion_payoff`, config
  `invade_for_payoff`, off on EASY), paying with the cost the monster
  prefers. The hint is asked before the cost is picked;
  `bot_can_fulfill_with_invasion_cost(owner, opponent, cost_card)` then judges the
  picked one (EBP01-007: does an invasion of that many zones crush an own
  battle card), and the bot holds when it answers `false`. The default `bot_can_fulfill_*` is `true`, so a <When Invading>
  monster whose hint is not narrowed reads as a payoff on every turn.
  The heuristic (non-KAIJU) invade paths keep the rage guard
  (`_invasion_blocked_by_rage`: no step into zone 7+ with fewer than 2
  monster cards left to gain Rage with); a monster card paid as the cost
  is not counted, and a preferred cost never replaces a card the guard
  lets through with one it refuses.
- `get_bot_zone_cp_bonus(owner, opponent, zone_idx, effect_handler)` — the
  counter power the card would gain in that zone (EBP05-044 Godzilla Tower's
  column bonuses); `_pick_battle_zone` places it where that is largest
  (gated on `consider_column_tags`; the proactive zone-8 blocker still wins).

- `bot_prefers_zone(owner, opponent, zone_idx)` — a zone the card's effect
  wants for a reason other than counter power (EBP05-045 Gigan: the zone
  number is the strategy rank it locks — the highest rank the opponent can
  play next turn that their discard pile shows, else their monster's zone). `_pick_battle_zone` takes it after a CP-bonus zone, same gate and
  same zone-8 yield.
- `get_bot_battle_play_destroys(owner, opponent, zone_idx, effect_handler)` —
  on an own **in-play** card: how many opponent battle cards its ability
  destroys when its owner plays a battle card in that zone (EBP02-073 Bloody
  Chainsaw: rank 6 or lower in the column, 4.4.5.4 — the same helper its
  effect uses). `_pick_battle_zone` keeps only the zones where the sum over
  own monster, strategy and zone cards (live `on_battle_card_played` only)
  is largest, then picks among them as usual (the card's own hints, zone
  priority); same gate, and not while zone 8 needs its proactive blocker.
  Such a zone is not reserved for a zone-preferring card in the hand.
- `get_bot_choice(owner, opponent, card, options, prompt, effect_handler)` — the answer to
  the card's own resolving ability's `select_choice` prompt (CheckTiming's
  active card, the bot's side only; the card matches its own prompt, since
  any prompt shown while it resolves is asked); -1 leaves it to the option
  scorer (§ Choice prompts; `BotScoring._declared_choice`). EBP05-001 pays its Rage only where
  `bot_wants_invasion` would arm it; EBP05-025 mills only with nothing
  underneath yet and a <Step 2> card left in the deck; EBP05-057 takes its
  Destoroyah mode when the best zone pick would destroy at most one card;
  EBP05-035 spends its under-cards only while `opponent_rage_reducible_now`
  (the bot's EffectHandler, passed last, as for the handler hints above);
  while it is false, EBP03-046 destroys a strategy card, EBP04-050 draws
  and EBP04-064 skips, rather than take their Rage option, and EBP03-029
  destroys all battle cards when the bot has no more of them than the
  opponent, else discards to 2 when the bot loses no more cards than the
  opponent (none at all included), else takes its Rage option.
- `get_bot_zone_target(owner, opponent, card, target_player_id, valid_zones, prompt)`
  — the same for the card's own `select_zone_target` prompt
  (`BotPlayer.pick_zone_target`, live and in KAIJU rollouts; -1 leaves it
  to the opponent-zone pick / zone priority): EBP05-056 picks the Rodan
  whose column holds the most opponent cards; EBP05-057's zone mode
  centres where it destroys most (the count its mode choice uses).
- `bot_wants_hand_card(owner, opponent, card, prompt, effect_handler)` — `false`
  when the card's own optional discard (`select_hand_card` with allow_skip)
  buys nothing (`BotPlayer.declines_hand_card`, live and in KAIJU rollouts).
  The default, `true`, picks a card whenever one is valid. EBP01-042,
  EBP02-042, EBP03-034 and ESD04-004 answer `false` while their Rage
  reduction would take nothing (`opponent_rage_reducible_now`). On `false`
  the bot declines, unless a valid card would play itself into an empty zone
  (EBP03-067 Monster X): it discards that one
  (`BotSelections.pick_triggering_discard`), never a combo-reserved card or
  the last 2-step one. That takes the `plays_from_discard` tag, the engine's
  gate (`EffectQueries.triggers_on_discard_from_hand`) and an empty zone among
  `legal_play_zones`; any other payoff of a discard, `on_hand_card_discarded`
  watchers included, counts as none. When a card asks for the zone to play
  itself into, the bot takes an empty one if there is one
  (`BotZonePicker.prefer_empty_for_self_play`).

Card-play and rank-up scoring share one activation check
(`BotScoring._unfulfilled_trigger_penalty`, config `use_activation_check`):
a penalty per trigger whose `bot_can_fulfill_*` hint is false. Rank-up
scoring adds a gate pre-filter (`_trigger_filters_pass`): TriggerGate's
declared filters — <Awakening N>, <Dominate>, turn, phase — must pass in
the zone the candidate ranks up in, in some planned event
(`_planned_events`: the rank-up now, or any seat's later turn and phase;
`EffectQueries.ability_filters_pass`), so a monster's hint holds only the
conditions beyond its declared keyword, never a copied threshold
(hunterdurbin/godzilla-sim-issue-tracker#109). Battle and strategy hints
still copy theirs; card play passes no pre-filter.

The `wants_empty_hand` tag (EBP05-005, -030) makes KAIJU try a hand-dump
line (`kaiju/README.md`).

Three engine hooks are read generically, with no bot hint:

- `hosts_play_on_top` (EBP05-031 Baby Godzilla): while a card it hosts is
  in the hand or deck, its zone is kept for it — `_pick_battle_zone` and
  KAIJU's cycling dump overwrite another zone when one will do
  (`BotZonePicker._is_zone_kept_for_hosted`).
- `get_hand_play_rank_modifier` (EBP05-023 Mothra Larva): `_score_card`
  adds `hand_unlock_bonus` per hand battle card the play brings within the
  rank cost (`BotScoring._hand_unlock_count`, via
  `EffectQueries.get_hand_play_rank_modifier_from`).
- `get_opponent_battle_hand_rank_modifier` (EBP05-065 Hunter Nebula):
  KAIJU's projection of the opponent's next-turn counter power unlocks that
  many fewer of their hand ranks (`KaijuEvaluator._opp_hand_rank_raise`).

## Choice prompts

A `select_choice` prompt is answered by the resolving card's
`get_bot_choice`, else from what each option does:
`EffectHandler.choice_option_facts`, one dictionary per option, passed by the
caller as `select_choice`'s last argument (keys: `CHOICE_FACT_KEYS`).
`BotScoring._score_option_facts` gives each a value on the current board;
an Evolve order goes to `BotZonePicker._pick_evolve_choice`. Asked whether to
search its deck (`searches_deck`), a bot of any difficulty agrees unless
nothing found could be played (`BotScoring.deck_search_answer`). The bot
never reads the option texts: a new choose-one card declares
facts for its options, since an option without any is worth 0 and a prompt
without any takes its first option. A prompt for the order of its waiting
abilities carries card ids instead: `BotScoring.RESOLVES_FIRST`'s cards go
first, else the first listed.

## Cancelled plays

The engine offers no play it will cancel, and the bot declines no payable
cost. Should a card break that, the bot would re-offer the cancelled play
forever, so it remembers each one (`GameEvents.play_cancelled` after its own
submit) until the next turn and leaves it out
(hunterdurbin/godzilla-sim-issue-tracker#334). A new main-phase chooser asks
`is_play_cancelled` / `open_zones`; one that does not is caught by
`_refuse_cancelled`, which warns and passes. KAIJU rollouts run on scratch
matches, so `kaiju_planner.gd` filters candidates through the live bot's
memory and drops its cached plan on a cancel.

## All Together table

At an All Together table (hunterdurbin/godzilla-sim-issue-tracker#211 row 20)
the bot plays any seat (`bot_player_id`) and names its opponents through
`BotPlayer`:

- `primary_opponent()` — the opponent its plans, scoring and counter numbers
  are made against: the one closest to winning
  (`GameState.closest_to_winning`: furthest monster zone, then most
  counter points, then clockwise order). In the bot's counter phase that is
  the counter opponent (the isolated players leave `get_opponents`). At
  Head-to-head, the opponent — so Head-to-head play is unchanged.
- `invasion_defender()` — the previous player, whose zone-8 battle card is
  the only one that blocks the bot's invasion victory (AT-3.1.2;
  `z8_blocked`).
- `pick_opponent(candidates, kind)` answers `PlayerInput.choose_opponent`
  by its `PlayerInput.OpponentChoice` kind: `PLAYER` (an effect's SINGLE
  opponent, the counter-opponent tie) gets the candidate closest to winning;
  `TARGET_BOARD` (a PICK_ANY target pick's board) gets `pick_target_board`
  (each board's battle cards scored by the opponent-zone pick; the previous
  player's blocking zone 8 near a win first, then counted CP, then closest
  to winning).
- A zone-target prompt scores the prompt's target player's board.
- KAIJU plays Head-to-head only: `adapt_config_to_table()` — a setup step
  a bot owner that may seat it at an All Together table calls once the
  table is wired, before `analyze_deck` (GameSession, the AT sim runner) —
  swaps in the HARD preset there (one `[Bot]` log line); a no-op
  Head-to-head.

## Behavioral invariants

- Bot code consumes the **global RNG** (sim seeds it per game). Refactors
  must preserve RNG call order or seed-matched runs diverge.
- "Forced" optional triggers in sim output are usually the choice scorer, not
  an effect bug: Skip scores 0 in `_score_choice_options`, so action options
  with unmodeled costs always win.

## Verifying bot changes

Seed-matched behavioral diff via `tests/sim/` (see its README): pin
`base_seed`, run 50 games before/after, diff `[SimResult]` lines. Intentional
behavior changes show as diffs to review; refactors must diff empty.
Unit coverage: `tests/unit/test_bot_*.gd` and `tests/unit/test_kaiju_*.gd`.

KAIJU games are deterministic per seed too (diff two same-seed runs), but not
comparable against HARD baselines — the planner re-seeds the RNG around each
deliberation. `KAIJU_DEBUG=1` in the environment prints each deliberation
(chosen plan, root candidates with depth-1 scores, counter numbers). Strength
runs must use MIRRORED decks: the ESD02 starter beats ESD01 ~80/20 at equal
difficulty, which otherwise swamps the difficulty signal. Weight tuning runs
through the replay-stats loop (`scripts/tools/replay_stats/README.md`).
