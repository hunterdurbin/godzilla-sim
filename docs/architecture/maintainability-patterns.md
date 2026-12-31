# Maintainability patterns: is ECS the right shape?

Investigation for hunterdurbin/godzilla-sim-issue-tracker#254 (2026-12-16).
The question: which architecture patterns, ECS among them, would make the codebase easier to change for game-driven work? It looks at two kinds of friction:

- **(b)** large presentation files that are hard to change safely
- **(c)** new game modes and features that are hard to plug in

This doc only reports findings and recommends. It changes no code. Each adopted pattern becomes a ticket under the track issue linked at the end.

The CLAUDE.md invariants are treated as fixed:
- logic never depends on presentation
- PlayerInput is the one decision port
- EffectHandler is the card-script interface
- card scripts express intent
- all RPCs live in `multiplayer_sync.gd`
- effect script paths are frozen

The card Dictionary stays as it is.

## Summary

1. **A literal ECS is not recommended, for any layer.** Its benefits (cache-friendly iteration over thousands of entities, systems you can add and remove freely) don't apply to a game with about 100 cards on the table. Its costs would hit every invariant above. The board already has an ECS-like split in the places where one helps (see § 1).
2. **The best-supported pattern is explicit state machines for board prompts** (§ 4). `SelectionController` keeps 8 mutually exclusive `_x_selecting` flags, each with its own copy of `player_id` / `board_pid` / `allow_skip`. `game_board.gd` mirrors 7 of them. Every new prompt (All Together's choose-opponent prompt, for one) adds another set.
3. **The second is an explicit Table and seat model for the board** (§ 5, view-model). Today the Table, who fills each seat and the layout are boolean flags read across 30+ files, and adding a seat (All Together) touched ~20 board modules.
4. **A typed card accessor is not worth a module** (§ 3). It fails the deletion test (§ Deepening candidates): it would only pass reads through to the Dictionary. Its check on per-copy flags is kept.
5. **The evidence contradicts part of the ticket's premise.** Since the 2026-07 restructure, most churn and co-change is in the **effects-engine operation modules**, not the large board files (§ Evidence). A new cross-cutting concern, such as card flights or the game log, has to be added by hand to every zone-moving operation. This was outside the agreed focus, so it was raised as a design question (§ 7). The follow-up review adopted it (§ Deepening candidates).

## Evidence

### Method

- **Change coupling.** Taken from the 154 first-parent (squash-merged PR) commits since the restructure (`52594ed4..main`), with renames followed (`-M`). Card set data, `trigger_map.gd`, tests and `.claude/` are excluded. Per-card effect scripts are counted, but only one (`ebp04_050.gd`, 8 PRs) makes the top 30. The script used is reproduced in § Appendix.
- **Size and responsibility counts.** Counted with `grep` (top-level `func` / `var` / `bool` members).
- **Worked examples.** Three recent tracks, plus the two All Together feature branches that haven't merged yet.

### Where change happens

The most-changed code files (number of PRs that touched each):

| PRs | File |
|---|---|
| 36 | `scripts/effects/card_mover.gd` |
| 36 | `scripts/effects/effect_handler.gd` |
| 26 | `scripts/effects/check_timing.gd` |
| 26 | `scripts/effects/trigger_dispatcher.gd` |
| 25 | `scripts/effects/destruction_engine.gd` |
| 22 | `scripts/effects/card_effect.gd` |
| 21 | `scripts/effects/enter_zone.gd` |
| 18 | `scripts/effects/effect_queries.gd` |
| 16 | `scenes/board/game_board.gd` |
| 15 | `scripts/core/player_state.gd`, `scripts/effects/monster_mover.gd`, `scripts/effects/effect_module.gd` |

The strongest co-change pairs are all inside that engine cluster. `card_mover` changed together with `effect_handler` in 19 PRs, `check_timing` with `destruction_engine` in 13, and `card_mover` with each of `check_timing`, `destruction_engine`, `enter_zone` and `trigger_dispatcher` in 11. The first presentation pair is `game_board` with `game_session` / `multiplayer_sync` (7 PRs each).

The largest presentation files change much less often than they are big. `selection_controller.gd` (2,635 lines) isn't in the top 30. The friction they cause doesn't show up as change frequency. It shows up as **how many places one feature has to touch** (below) and as the **shared state** that modules reach through `_board._x` (about 370 reads across the modules).

### Size and responsibilities

| File | Lines | `func` | `var` | `bool` vars |
|---|---|---|---|---|
| `scenes/board/modules/selection_controller.gd` | 2,635 | 152 | 94 | 21 |
| `scenes/deck_builder/deck_builder.gd` | 2,442 | 122 | 77 | 3 |
| `scenes/board/game_board.gd` | 2,307 | 176 | 75 | 27 |
| `scenes/board/player_board.gd` | 2,278 | 99 | 48 | 0 |
| `scenes/board/modules/mobile_layout.gd` | 1,822 | 79 | 93 | 8 |
| `scenes/menus/extras.gd` | 1,676 | 47 | 24 | 4 |
| `scenes/board/modules/gamepad_board_nav.gd` | 1,564 | 98 | 26 | 1 |
| `scenes/menus/options.gd` | 1,449 | 59 | 3 | 0 |

### Worked examples: how far one feature reaches

| Feature | Non-test code files | Areas | Where the spread came from |
|---|---|---|---|
| Animations hunterdurbin/godzilla-sim-issue-tracker#239 (PR #373) | 31 | 28 | **9 engine operation modules** each emit flights by hand (`card_mover`, `enter_zone`, `leave_zone`, `monster_mover`, `destruction_engine`, `rage_mover`, `check_timing`, `standby_entry`, `trigger_dispatcher`), plus the session, replay and three board ports |
| Tutorial hunterdurbin/godzilla-sim-issue-tracker#152 (PR #342) | 40 | 32 | A lesson mode threaded through `game_board`, 8 board modules (layout, nav, targets, selection, mobile, end game, system menu), the menus, and a new `is_lesson_game` flag |
| Intent router, ADR 0009 (PR #343) | 30 | 22 | A one-time consolidation, after which board input has one way in |
| All Together board (`feat/all-together-board`) | about 20 board modules | n/a | Every module that assumed exactly two seats: 266 added lines mention seats or opponents |
| All Together engine (`feat/all-together-engine`) | 128 files | n/a | `1 - player_id` opponent idioms: 61 left on `main`, mostly in the bot (26) and effects (23) |

The one-time consolidations (ADR 0009's router, the trigger gate PR #314, the game-log revamp PR #318) are wide on purpose and are a cost already paid. What matters is the **repeated** spread: the same set of places touched again for every mode, prompt or engine concern.

## Patterns

Each pattern is described under the same headings: what it means here, where it fits, where it doesn't, a worked example, cost, risk, and the invariants it touches.

### 1. Literal ECS (baseline)

**What.** Entities are ids. Components are plain data stores keyed by entity. Systems iterate over the entities that have a given set of components. In Godot this would be a custom framework (Godot has no native ECS) or an addon, replacing card Dictionaries, `PlayerState` zones and the node-based board.

**Fits.** Nowhere, as a framework. Each part of the *idea* is already present where it pays off:
- **Data apart from behaviour.** Cards are Dictionaries; effect instances are shared and stateless (one per script path, reading board state).
- **Systems that react to state changes.** `GameEvents` subscribers, and the board modules that subscribe to it.
- **Composition over inheritance.** Board modules, HUD `BoundLabel` widgets, `SeatContainer`.

**Doesn't fit.**
- **Scale.** ECS's performance benefit needs thousands of homogeneous entities updated every frame. A match has about 100 cards and changes state a few times per player action.
- **Rule order.** The rules engine is ordered and synchronous (RulesEngine is pure; CheckTiming follows 10.6.7; ADR 0005's write → report → crush order). ECS systems are unordered by default, and forcing an order onto them gives back the explicit call order the engine already has.
- **Scripts that await.** Per-card scripts are sequential coroutines that `await` PlayerInput. That shape doesn't map onto per-frame systems.

**Worked example.** Animations hunterdurbin/godzilla-sim-issue-tracker#239 under an ECS would have added a `Flight` component and a flight system, but the engine still has to say *which operation* moved *which cards* and *why* (cause, group). That knowledge lives in the operation, so the nine operation modules still change. The friction comes from the operations, not from how state is stored.

**Cost.** Rewriting `scripts/core/`, `scripts/effects/` (~370 frozen card scripts that read Dictionaries), the replay and wire formats (`StateCodec` is byte-identical by contract), and the board. Months of work, plus a full re-validation of the sim baselines.

**Risk.** Very high: rules regressions across every card, and replay compatibility broken.

**Invariants touched.** All of them: card scripts, EffectHandler, the card Dictionary, StateCodec, frozen paths.

**Verdict.** Rejected as a framework. Keep the ideas, which are already in use.

### 2. Node composition (behaviour as child component nodes)

**What.** Instead of a 976-line `card.gd` or 2,278-line `player_board.gd`, behaviours (hover/zoom, badges, drag source, highlight pulse, flight stand-in) become child nodes that find their host and attach to it. This is Godot's native answer to ECS.

**Fits.**
- **`PlayerBoard` and `Card`.** Their responsibilities are separable visual behaviours: rage-stack rendering, pile counts and holds, `drawn_rect`, claiming flight arrivals and departures, badges.
- **The HUD widgets already work this way.** Drop in a `BoundLabel` and it binds itself. This is proven in-tree (`docs/game-board-architecture.md` § Adding a HUD widget).

**Doesn't fit.**
- **Behaviour spanning several nodes or the whole board.** Selection flow and the Table's seats are board-wide state, not attached to one node. Splitting them into child nodes would scatter shared state further, which is the `_board._x` problem.
- **The engine.** It is `RefCounted` and has no nodes.

**Worked example.** `FlightQueue` (1,127 lines) reaches into `PlayerBoard` through about 10 methods (`claim_hand_arrivals`, `hold_count`, `hold_arrivals`, `hold_departures`, `rage_flight_places`, `jostle_deck`, …). A `FlightHost` component on each pile and slot would own its own hold/claim state, so `PlayerBoard` would lose that bookkeeping and `FlightQueue` would talk to the destination directly.

**Cost.** Medium per node type, and it can be done one behaviour at a time. Every extraction runs into the Phase 8 binding traps (`scenes/board/modules/README.md` § Extraction lessons) and needs a headful `verify` run, because unit tests and the harness don't execute the real board's `_ready`.

**Risk.** Medium: visual regressions only the `verify` skill catches, and z-order/input-picking traps (high `z_index` ≠ input priority).

**Invariants touched.** None, as long as components stay in the presentation layer.

**Verdict.** **Adopt, scoped.** Start with `PlayerBoard`'s flight bookkeeping. Only do the rest if the first extraction pays off.

### 3. Typed card state (an accessor over the card Dictionary)

**What.** A static accessor class, for example `Card.rank(card)`, `Card.type(card)`, `Card.traits(card)`, with typed returns, defaults in one place, and the key strings as constants. The Dictionary underneath is unchanged, so wire, replay and test formats stay the same. Callers can move to it gradually.

**Fits.**
- **Repeated string-key reads.** 586 reads of the form `card.get("x")` / `card["x"]` in `scripts/` and `scenes/`. The keys after `id` are `card_type` (60), `rank` (51), `name` (44), `invasion_icon` (26), `traits` (16) and `counter_power` (13).
- **The id reads are already solved the same way.** Most of the 314 `"id"` reads are instance-id comparisons, and `CardUtils.base_id` already handles that one key.
- **A misspelled key silently reads as `null`.** That kind of bug passes the suites and only fails in play.

**Doesn't fit.**
- **Replacing the Dictionary with a Resource or class (option (a), costed but not planned).** It would touch every card script, `StateCodec`, `GameSerializer`, the replay recorder, the bot's hypothetical states and every fixture. That is roughly the cost of pattern 1 for the data layer. The only gain over the accessor would be in-editor autocompletion on the card object itself.
- **Card scripts.** They read cards through EffectHandler queries. The accessor is for the engine, the bot and presentation.

**Worked example.** `played_through_evolution` (5 reads), `played_from_effect` (4) and `is_face_down` (5) are per-copy flags written by the engine and read in several layers. With an accessor, each flag gets one documented definition plus a `scripts/tools/` check that bans raw-key reads of those flags outside the accessor. That is the same move this repo already made for zone writers (`check_monster_zone_writers.py`, `check_rage_writers.py`).

**Cost.** Low: one class plus a check. Call sites can migrate gradually or opportunistically.

**Risk.** Low. A sim diff confirms behaviour didn't change.

**Invariants touched.** None. The Dictionary and the formats stay.

**Verdict.** **The module is rejected; the check is kept.** The follow-up review's deletion test (§ Deepening candidates) found the accessor is a pass-through: deleting it moves complexity, not concentrates it. The raw-read check on the per-copy flags stands alone as T5.

### 4. Explicit state machines for board flows

**What.** Board prompts move from flag-per-mode to one active prompt object. A `BoardPrompt` base class holds `chooser`, `board_pid`, `allow_skip`, `offer()`, `pick()` and `cancel()`, with one subclass per prompt kind (hand discard, hand card, zone target, multi-zone target, strategy target, choice, confirm pass). `SelectionController` holds at most one, so "which prompt is open" becomes a single field instead of 8 booleans.

**Fits, and this pattern has the strongest evidence.**
- **`SelectionController` is a hand-rolled state machine.** It has 8 mutually exclusive mode flags: `waiting_for_card_select`, `waiting_for_zone_select`, `_discard_selecting`, `_hand_card_selecting`, `_zone_target_selecting`, `_zones_target_selecting`, `_strategy_target_selecting`, `_choice_selecting`. It also has `_confirming_pass`.
- **Each mode carries its own copy of the same fields.** For example `_zone_target_player_id`, `_zone_target_board_pid`, `_zone_target_allow_skip` and `_zones_target_player_id`, `_zones_target_board_pid`, `_zones_target_up_to`.
- **The flags leak outside the controller.** `game_board.gd` re-exposes 7 of them as forwarding properties, and other files read them: `waiting_for_*` from 7 files each, `_choice_selecting` from 5.
- **Offer narrowing (hunterdurbin/godzilla-sim-issue-tracker#184) runs over all of them.** One `_apply_*_offer` per kind, re-applied through `refresh_offers`.
- **The architecture doc already calls this unfinished.** Its § Known transitional state says the five inline prompts "still use their legacy RPC routing rather than router handlers".

**Doesn't fit.**
- **The match-level turn and phase flow.** It belongs to the engine (`TurnManager`, FlowState) and is already explicit.
- **Overlays registered with `EffectUIRouter`.** They already follow one-handler-per-key.

**Worked example.** The All Together choose-opponent prompt (`OpponentChoicePrompt` on `feat/all-together-board`) already went the right way: it is its own prompt object with `is_open`, `apply_offer()` and `close()`, so it is the precedent for this pattern. Because there is no common prompt interface, it still had to be special-cased:
- in the gamepad nav's `_mode` string switch (`"opponent_choice"`, `_enter_opponent_choice`)
- in SelectionController's open-prompt checks (`_choice_selecting or _board.opponent_choice.is_open`)
- in the offer refresh
- as an `@onready` field on `game_board.gd`

As a `BoardPrompt` subclass it would be registered once, and the controller, the nav jail and the offer refresh would handle it like any other prompt.

**Cost.** Medium to high:
- SelectionController is the largest file. The intent router's golden trace (`BoardIntentTraceTest`), `IntentPolicyBoardTest` and the pad-nav UI tests are the safety net.
- Prompts can be migrated one at a time behind the existing flags: a flag becomes a computed property `active_prompt is ZoneTargetPrompt` until its last reader is gone.

**Risk.** Medium:
- Prompt RPCs go through the `ClientBoard` port, so port changes must reach all three adapters.
- Run the multiplayer harness and `verify` once per migrated prompt.

**Invariants touched.** The board RPC port (the RPCs themselves stay in `multiplayer_sync.gd`). ADR 0009's router stays the single way in.

**Verdict.** **Adopt, first priority.** It is the most concentrated presentation friction, it removes a set of forwarding properties from `game_board.gd`, and it makes the next All Together prompt cheap.

### 5. View-model split: an explicit Table and seat model

**What.** One read-only object owned by the session (call it the Table view) that answers the questions modules currently answer from scattered fields. Which Table is this (Head-to-head or All Together)? Which seats exist, and how is each filled (local, remote, bot, Scripted seat)? Which seat is local, which are opponents? Is the layout mobile? Is the board busy? Modules read it instead of `_board._x`. Bot, lesson, lobby-bot and hotseat are seat kinds, not Tables (GLOSSARY: Table, _Avoid: mode, game mode_), so the flags become the Table plus one seat kind per seat.

**Fits.**
- **Seat and layout flags are read everywhere.** `is_multiplayer_game` 52 references in 12 files; `_is_mobile_layout` 51 in 14; `is_bot_game` 14 in 5; `is_lesson_game` 14 in 5; `_is_lobby_bot` 6 in 3; `is_hotseat_game` 3.
- **Modules reach through the board for shared state.** About 370 `_board._x` reads across the modules, the heaviest from `card_zoom_controller` (54) and `board_layout_controller` (49). `docs/game-board-architecture.md` already plans to shrink these forwarders.
- **Every new mode repeats the cost.** The Tutorial added `is_lesson_game` across 8 modules. All Together needed a seat model in about 20 modules. Both are the problem this pattern fixes.

**Doesn't fit.**
- **The engine.** All Together's engine already models N players (pairwise geometry, `opponent_of`).
- **A full MVVM rewrite of the board.** Not recommended. The board's views bind directly to `PlayerState` signals through `BoundLabel`, and that works. The view-model here is limited to match-level facts.

**Worked example.** `SeatContainer` (role LOCAL / OPPONENT / PLAYER_N) already resolves a widget's seat without wiring. A Table view generalises it: `table_view.opponents_of(local_seat)` replaces two-seat idioms in board modules, asking whether any seat's kind is bot replaces `is_bot_game or _is_lobby_bot`, and a new seat kind (say, a live spectator) is one value instead of a flag across 5–12 files.

**Cost.**
- Medium. Should land **after the All Together board track merges** to `main`, so it doesn't conflict with ~20 modules in flight.
- Migration is per flag: add the view, point readers at it, delete the forwarder.

**Risk.** Low to medium:
- Mostly mechanical.
- Rematch reset (`execute_rematch`) and reconnect rebuild client `PlayerState` objects, so the view must be rebuilt on `session_started` / `client_state_applied`, as `BoundLabel` is.

**Invariants touched.** None.

**Verdict.** **Adopt, second board priority.** It builds on All Together's seats once T0 lands them on `main`.

### 6. Data-driven definitions (tables or Resources in place of code)

**What.** Move definitions that are really data out of code paths: the nav graph tables, layout constants, cause→animation maps, menu rows.

**Fits, partly; much is already done.**
- **Already data.** Tutorial lessons (`assets/tutorial/**/*.json`), `FlightQueue.KIND_BY_CAUSE`, `board_nav_graph.gd`'s edit-the-tables design, and the intent router's `BoardIntent` kinds (with `check_board_intents.py`).
- **Remaining candidate: `options.gd`.** 1,449 lines and 59 functions, about 20 of them per-setting `_on_x_selected` handlers or row builders. It already has `_add_toggle_row` / `_add_option_row`. A settings table (key, label key, kind, options, section) driving those builders would turn adding a setting into adding one row. `GameSettings` would stay the store.
- **Also a candidate: `extras.gd` (1,676 lines).**

**Doesn't fit.**
- **Card data as Resources.** `card_set_*.gd` is already data, and `generate_card_csv.py` parses it, so moving to `.tres` would break that tooling for no gain.
- **The nav graph as `.tres`.** The tables in code are already easy to review in diffs.

**Worked example.** The Animations track added an "Animation speed" option: a handler in `options.gd`, a row builder call and a `GameSettings` field. With a table it would be the `GameSettings` field plus one row.

**Cost.** Low to medium, limited to the menus.

**Risk.** Low. The menu UI tests and a `verify` screenshot cover it.

**Invariants touched.** None.

**Verdict.** **Dropped.** `options.gd` isn't among the 30 most-changed files, so a settings table would deepen a module nobody is changing. Reopen it only if settings start changing often. `extras.gd` and `deck_builder.gd` need their own look, driven by churn, before any pattern is picked for them.

### Patterns already in use: are they applied consistently?

| Pattern | Where | How consistently |
|---|---|---|
| Event bus | `GameEvents` | Consistent. Card flights (ADR 0012) and the game log ride it. |
| Command / intent router | `BoardInputRouter`, `MatchCommands` (ADR 0009) | Consistent. `check_board_intents.py` enforces it. |
| Ports | `PlayerInput`, `ClientBoard` / `HostBoard` | Consistent. The harness catches adapters that drift. |
| Overlay handler registry | `EffectUIRouter.register_handler` | **Partial.** SelectionController's inline prompts bypass it (pattern 4 closes this). |
| Forwarding properties | `game_board.gd` → modules | **Transitional by design.** Pattern 5 retires most of them. |
| Mechanical rules as checks | ~45 `scripts/tools/check_*.py` | Consistent. It's this repo's strongest maintainability tool, and each adopted pattern should end with a check that keeps it in place. |

## 7. Design question: the engine operation fan-out

Outside the agreed focus (presentation plus the card-state shape), but it is where the git history shows the most churn.

Every zone-moving operation does, by hand and in order:
1. the write
2. the game-log entry
3. the card flight
4. the GameEvents signal
5. the report to the trigger dispatcher
6. `CheckTiming.crush_now`

Log and flight come before the crush, so a crush's own lines and flights follow the move that caused it (`monster_mover.gd`: write, `_emit_advanced`, reports, `crush_now`). Not every operation follows this order today: EnterZone sends its GameEvents signal before logging, and discard logs before its signal.

How often each module mentions these concerns:

| Module | Lines | Flight | Log | Standby / report | Crush |
|---|---|---|---|---|---|
| `card_mover.gd` | 1,582 | 66 | 40 | 10 | 8 |
| `enter_zone.gd` | 543 | 23 | 25 | 6 | 9 |
| `destruction_engine.gd` | 677 | 6 | 15 | 11 | 20 |
| `monster_mover.gd` | 250 | 7 | 5 | 7 | 21 |
| `rage_mover.gd` | 170 | 10 | 4 | 5 | 1 |
| `leave_zone.gd` | 135 | 8 | 1 | 3 | 0 |

Card flights (hunterdurbin/godzilla-sim-issue-tracker#239) had to be added to 9 modules. The game-log revamp (PR #318) touched 51 areas. ADR 0005 keeps step 6 in place with a check rather than a write hook, for reasons that still hold: the operation must report before it crushes, and restores, hypothetical states and the board editor write `PlayerState` outside play.

The ECS-flavoured fix that respects ADR 0005:
- Each operation builds one **change record** (cards, from, to, cause, group, revealed). It isn't called a "move": in GLOSSARY, **Move** is one specific game action.
- It hands the record to a single finish step that runs log → flight → signal → report → crush in the fixed order.

The order stays explicit and is still called by the operation, never by the write. A future concern (sound cues from the engine, spectator diffs, an All Together observer feed) is then added in one place, not nine.

**Options:**
- **(a)** leave as is; the checks keep it correct
- **(b)** open a ticket to design the change record and its finish step (it would need its own ADR, since it changes how ADR 0005's order is enforced)
- **(c)** fold it into the next engine track that adds a cross-cutting concern

**Recommendation: (b), filed `needs-triage` under the same track,** so you can weigh it against the presentation work. It needs a sim diff and touches `scripts/effects/`, but not the frozen per-card scripts.

## Deepening candidates

A follow-up architecture review (2026-12-17) re-read the patterns above in seam terms. It asked where a **module** is shallow (its interface nearly as large as its implementation), where knowledge leaks across a **seam**, and whether a candidate passes the **deletion test**: if the module were deleted, would complexity concentrate somewhere, or just move? Seams count as real only with two or more adapters. Track: **Maintainability** (hunterdurbin/godzilla-sim-issue-tracker#257): T0 hunterdurbin/godzilla-sim-issue-tracker#258, T1a hunterdurbin/godzilla-sim-issue-tracker#259 / T1b hunterdurbin/godzilla-sim-issue-tracker#260, T2a hunterdurbin/godzilla-sim-issue-tracker#261 / T2b hunterdurbin/godzilla-sim-issue-tracker#262, T3a hunterdurbin/godzilla-sim-issue-tracker#263 / T3b hunterdurbin/godzilla-sim-issue-tracker#264, T4a hunterdurbin/godzilla-sim-issue-tracker#265 / T4b hunterdurbin/godzilla-sim-issue-tracker#266, T5 hunterdurbin/godzilla-sim-issue-tracker#267.

```mermaid
flowchart LR
  subgraph inv["Investigation patterns"]
    P1[§1 Literal ECS]
    P2[§2 Node composition]
    P3[§3 Typed card accessor]
    P4[§4 State machines]
    P5[§5 View-model]
    P6[§6 Data-driven]
    P7[§7 Engine fan-out]
  end
  subgraph track["Track: Maintainability"]
    T0[T0 Land All Together on main]
    T1[T1 Board prompts]
    T2[T2 Change finish]
    T3[T3 Table view]
    T4[T4 Card-flight landing]
    T5[T5 Per-copy flag check]
  end
  X[Rejected / dropped]
  P1 --> X
  P6 --> X
  P4 --> T1
  P7 --> T2
  P5 --> T3
  P2 --> T4
  P3 -->|module fails deletion test| T5
  T0 --> T1 & T2 & T3 & T4
```

All Together (hunterdurbin/godzilla-sim-issue-tracker#211) is paused for this track. T0 first lands its finished work on `main`: nothing of it is reachable from a menu, and the gate is an unchanged Head-to-head. T1–T4 then design against All Together's prompt and seat shapes rather than against two seats.

### T1 · Board prompts: one open prompt (§ 4) · Strong

```mermaid
flowchart LR
  subgraph before["Before: 8 flags as the interface"]
    SC[SelectionController<br/>8 _x_selecting flags<br/>+ per-flag pid / board_pid / skip]
    SC -.-> GB[GameBoard: 7 forwarders]
    SC -.-> NAV["pad nav: _mode == 'opponent_choice'"]
    SC -.-> OC[OpponentChoicePrompt special cases]
  end
  subgraph after["After: one open prompt"]
    BP[["Board prompt module<br/>offer narrowing · nav jail · RPC · confirm/skip"]]
    A1[zone / zones / strategy target] --> BP
    A2[hand card · discard · choice] --> BP
    A3[OpponentChoicePrompt] --> BP
    A4[overlays via EffectUIRouter] --> BP
  end
```

- **Shallow today.** SelectionController's interface is its flags. Every new prompt widens it, and the board, the pad nav and the tests all read it.
- **Real seam.** Four kinds of prompt already sit behind it, so it has more than two adapters.
- **Wins.** Locality: the next prompt changes one place. The 7 forwarders on `game_board.gd` are deleted. Tests drive a prompt through its interface.
- **ADR 0009 stays.** The intent router remains the one way in.

**Decided interface (2026-12-17 design session).** Three designs were compared (smallest interface, most extensible, simplest for the common caller). The result is a hybrid:

```gdscript
class_name BoardAsks extends Node          # scenes/board/modules/board_asks.gd
signal view_changed(view: AskView)
var view: AskView                          # read-only snapshot, never null
func open(ask: BoardAsk) -> void           # null closes everything (rematch reset)
func intent_for(gesture: BoardGesture) -> BoardIntent   # null = this gesture isn't the open ask's
func stage(intent: BoardIntent) -> void    # the router calls it once the policy accepts
func is_open(kind: StringName = &"") -> bool            # sugar over view.kind

class AskView:  kind, chooser, board_pid, hand_pid, offered, can_skip, mandatory

class_name BoardAsk extends RefCounted     # the seam: one adapter per kind
func render(ctx: AskContext) -> AskView    # probes ctx.allows; lights slots / hand / buttons
func intent_for(g: BoardGesture, ctx: AskContext) -> BoardIntent
func stage(i: BoardIntent, ctx: AskContext) -> BoardAsk  # self = stays open, null = closed, other = next ask
func clear(ctx: AskContext) -> void
```

- **Vocabulary.** An **ask** is whatever the board is waiting for the local player to answer before it goes on. It is either a **prompt** (an engine choice, GLOSSARY) or a **play stage** (card pick, slot pick, End Main confirmation). "Staged step" is retired from the code because **Step** is a lesson step: `CONFIRM_STEP` becomes `CONFIRM_STAGE`. "Ask" and "play stage" are implementation words, so they stay out of GLOSSARY.md.
- **Rules.**
  - At most one ask is open. Opening a prompt over another prompt is a `push_error`, then the old one closes. Opening a prompt over a play stage closes the stage quietly.
  - An answer goes through `router.submit(intent, close)`, so a refused answer leaves the ask open (ADR 0009).
  - Offers are re-derived inside the module, on a policy change or on `busy_changed`. `refresh_offers` is no longer something callers do.
  - A value one ask hands to the next (the opponent-choice pre-pick) is held by the module.
- **Targets.** Every `BoardGesture` names a seat, so N-seat targeting is built in from the start.
- **Dependencies.** `AskContext` is injected (`allows`, `submit`, `board_for`, `hand_for`, `prompt_row`). GameBoard supplies the real one and tests supply a fake. The remote-seat dispatch, today copied into every `_on_X_requested`, moves to one place shared with EffectUIRouter's remote dispatch. The ClientBoard/HostBoard port signatures and the RPCs don't change.
- **Outside the module.**
  - **Drag:** a small `PlayDrag` helper. It starts while no ask is open, and a drop produces the same play intent as a click.
  - **EffectUIRouter overlays:** they keep their own seam, which has two adapters.
- **Migration.**
  - **T1a:** `BoardAsks`, then OpponentChoicePrompt, then strategy → zone → zones target → hand card → discard → choice. Each flag becomes a read-only shim over `is_open` until its last reader is gone.
  - **T1b:** the play stages, the `CONFIRM_STAGE` rename, deleting the shims and the `game_board.gd` mirrors, and a `check_board_intents` rule that bans `_selecting` / `waiting_for_` reads outside the module.
- **Safety net, per PR.** The unit suite, the UI tests (`tests/ui/run_ui_tests.sh`: `BoardIntentTraceTest`, `IntentPolicyBoardTest`, the pad-nav tests), the multiplayer harness and `verify`. Flag-reading tests are rewritten as `view` assertions, not kept alongside (replace, don't layer).

### T2 · Change finish: one module ends every zone-changing operation (§ 7) · Strong

```mermaid
flowchart LR
  subgraph before["Before: each operation runs the finish"]
    CM[CardMover] --> R[report] & X[crush_now] & L[log entry] & F[card flight]
    EZ[EnterZone] --> R & X & L & F
    MM[MonsterMover] --> R & X & F
    DE[DestructionEngine] --> R & X & L & F
  end
  subgraph after["After: settle(change)"]
    O[operations write zones,<br/>then hand over one Change] --> MF[["ChangeFinish<br/>log → card flight → signal → report → crush"]]
  end
```

- **Shallow today.** Every mover has to know the finishing order (log entry → card flight → signal → report → crush). A new concern, as with card flights in hunterdurbin/godzilla-sim-issue-tracker#239, has to be added to 9 modules.
- **Wins.** Locality: one place owns the order. Leverage: one interface serves every mover. Tests assert the Change record instead of four separate side effects.
- **ADR 0005.** Its order stays, and so does its rejection of crush on the write signal: the operation still calls `settle`, never the zone write. Only *how* the order is enforced changes, which needs a follow-up ADR, written in T2's design step.

**Decided interface (2026-12-17 design session).** Three designs were compared. The result is the smallest-interface design, plus the common-caller design's one-line pile factory and an announce stage that stays internal:

```gdscript
class_name ChangeFinish extends EffectModule      # scripts/effects/change_finish.gd
func settle(change: Change) -> Change              # == settle_all([change])[0]
func settle_all(changes: Array[Change]) -> Array[Change]  # one flight group, one standby batch, one crush
func close_fold() -> void                          # emits the held, folded monster-move log entry

class Change:                                      # ChangeFinish.Change: the one record crossing the seam
	var kind: Kind                                 # ADVANCE_STEP, RETREAT_STEP, TELEPORT, ENTER, LEAVE, DESTROY,
	                                               # ZONE_MOVE, SWAP, PLACE_UNDER, STRATEGY_LEFT, HAND_DISCARD,
	                                               # PILE (hand / deck / discard traffic), DECK_PUT, DRAW, REVEAL, RAGE
	var player_id: int; var cards: Array; var from: Dictionary; var to: Dictionary  # LogPlace locations
	var invading: Array[EffectContext]             # OUT: set by the report
	var crush: Dictionary                          # OUT: player id → DestructionEngine.Outcome
	static func advance_step(p, from_z, to_z, invasion) -> Change   # one factory per kind; the only constructors
	static func cards(cards, from, to, flight_cause, log_token := {}) -> Change  # PILE: the most common shape
```

- **Order, fixed.** Write (by the operation, before `settle`) → log → card flight → GameEvents signal → report → crush. The two operations that deviate today (EnterZone, discard) are brought into line. Each migrated operation gets a `--tier full` sim diff plus the harness, and a shift there stops at a `DESIGN QUESTION`.
- **Kind table.** A table keyed by kind decides which report runs, whether the kind can crush (LEAVE and DESTROY can't, so a crush never recurses), and which signal fires. Operations no longer call any of the ~15 `trigger_*` methods; they become private to the module.
- **Announce stage.** An ordered list (log, flight, signal) inside the module, not a public registry. Each concern has one production consumer today, so a public seam would be hypothetical. It becomes public when a second consumer exists, such as engine sound cues or an All Together observer feed.
- **Scopes.** `settle` opens no cause or effect-controller scope. It runs inside the operation's scopes (ADR 0007/0008) and reads the effect controller itself. It never awaits (ADR 0012).
- **ADRs.** A new ADR 0013, "Operations end with one change finish", lands in T2a. ADR 0005 gets an addendum: its rule becomes "every zone, monster or rage write is followed by `settle(`". The write-signal rejection is unchanged.
- **Migration.**
  - **T2a:** the module, the kind table and its tests (every kind needs a row), then RageMover → MonsterMover → LeaveZone/DestructionEngine, plus ADR 0013.
  - **T2b:** EnterZone, then the CardMover clusters (pile traffic, then zone operations), then CheckTiming's activation flight and the `phase_actions` draws. Then the checks go strict: writes are followed by `settle(`; `crush_now(`, `CardFlight.emit` and `trigger_*` are called only inside the module; no `settle(` in card scripts; no `await` in the module. Until then, the checks run in ratchet mode. (Done: strict since hunterdurbin/godzilla-sim-issue-tracker#262 step 5; the reports stay named `trigger_*`, private by the check, ADR 0013.)

### T3 · Table view: the Table and its seats (§ 5) · Worth exploring

- **Shallow today.** Which Table this is, how each seat is filled (local, remote, bot, Scripted seat) and the board's layout are booleans that ~30 files read through the board.
- **After.** One module owned by the session answers seat questions in GLOSSARY terms: the Table (Head-to-head or All Together), the seats, each seat's kind, and `opponents_of`.
- **Wins.** Leverage: one question, ~30 readers. A new seat kind changes one module. Tests build a Table instead of a board.

**Decided interface (2026-12-17 design session).** Three designs were compared (three enum queries, occupants plus capabilities, and the questions callers ask). The result names the questions callers actually ask, because the enum design only renamed the flags (`holds(Is.ONLINE)`), which fails the deletion test:

```gdscript
class_name TableView extends RefCounted     # scripts/session/table_view.gd; owned by GameSession as `table`
enum SeatKind { LOCAL, REMOTE, BOT, SCRIPTED }   # hotseat = two LOCAL seats; lobby bot = a tag on a BOT fill
enum Rematch { NONE, IMMEDIATE, NEGOTIATED }
signal changed                              # only when the Table, a seat's kind or the viewer actually changed
func viewer() -> int                        # the seat this screen watches from (a Spectator has no seat of their own)
func acting_seat() -> int                   # the seat the pad drives: the viewer, or the turn seat in hotseat; -1 for a Spectator
func opponents_of(seat: int = viewer()) -> Array[int]   # from GameState (seat order, isolation); never contains seat
func is_remote(seat: int) -> bool           # its engine choices open on another screen
func has_remote_seats() -> bool
func shows_hand(seat: int) -> bool          # this screen may show that seat's hand
func kind(seat: int) -> SeatKind
func is_lesson() -> bool
func rematch() -> Rematch
func table() -> GameState.Table
func seat_count() -> int
static func for_fills(state: GameState, fills: Array, viewer: int) -> TableView  # tests and the replay viewer
```

- **Questions, not facts.** `is_remote(pid)` replaces `is_multiplayer_game and pid != local_player_id` at about 20 sites, so the rule lives in one place. Seat geometry is read from GameState on every call, never copied (presentation → session → core).
- **Sources.** `SeatFillPolicy` is the only code that reads `NetworkManager` / `SessionConfig` / the bot or scripted seats; it builds the fills. Calls before binding return `-1` / `[]` / `false` with no error.
- **Spectators** (GLOSSARY) are planned for, not built.
  - A Spectator's screen has a `viewer()` and no seat of its own.
  - `acting_seat()` is `-1`, and `is_remote` is true for every seat.
  - Whether `shows_hand` lets a Spectator see hidden cards is a rules decision for later, and it lives in that one function.
  - `SeatContainer`'s side swap moves the viewer.
- **Kept out.**
  - **Host or client:** the ~10 "send to peers" sites keep asking `NetContext.is_host()`, since network topology isn't a seat question. Moving "broadcast if any seat is remote" into MultiplayerSync is possible later.
  - **The wire format:** clients assume Head-to-head until online All Together (hunterdurbin/godzilla-sim-issue-tracker#236) adds a `table` key to the state broadcast. T3 leaves StateCodec unchanged.
  - **Mobile layout:** none of the 51 `_is_mobile_layout` reads asks a seat question, so they stay with MobileLayout. No ticket.
- **Adapters.** The harness stub and `headless_board` already own a GameSession, so they get the view without a new port. The dedicated server's fills are every seat REMOTE, with `viewer()` = -1.
- **Migration.**
  - **T3a:** each seat flag becomes a forwarding getter over the view. Readers then move one flag at a time (`_is_lobby_bot` → `is_hotseat_game` → `is_lesson_game` → `is_bot_game` → `is_multiplayer_game`), followed by the `1 - x` idioms and game_board's seat functions (`acting_seat`, `current_seat`, `head_to_head_opponent_seat`, `opponent_row_seats`).
  - **T3b:** `local_player_id` (144 reads) moves to `viewer()`.
  - **Check:** a ratchet over `_board.(is_multiplayer_game|is_bot_game|is_lesson_game|is_hotseat_game|_is_lobby_bot|local_player_id)` and `1 - …player_id` in scenes/ that only shrinks, and becomes a ban at 0.

### T4 · Card-flight landing: 12 PlayerBoard methods behind one seam (§ 2) · Worth exploring

- **Shallow before.** FlightQueue drove the hold → claim → land → release order itself, through 12 PlayerBoard methods (`claim_hand_arrivals`, `hold_count`, `hold_arrivals`, `land_arrival`, `release_departure`, …).
- **After.** A place takes cards off and lands them behind three calls (depart, arrive, land). FlightQueue keeps the timing, the stagger and the Showcase; each place keeps its own holds.
- **Real seam.** PlayerBoard and the replay viewer (`claim_hand_departures`) are two adapters.
- **ADR 0012 stays.** Card flights still play behind the engine. `verify/animation_smoke.sh` is required.

**Decided interface (2026-12-17 design session).** Three designs were compared (two calls per place, an extensible resolver with a Stage seam, and a one-call `Trip`). The result is the two-call place seam, with the one-call design's naming and the extensible design's contract test:

```gdscript
class_name FlightPlace extends RefCounted      # one per board place: hand, deck, discard, zone i, strategy i, monster, rage
func hold(leg: FlightLeg) -> FlightHold        # at enqueue, in the same frame: start holding this end
func reset() -> void                           # drop every hold, show everything (FlightQueue.clear)

class_name LeavingHold extends FlightHold      # the end a card takes off from
func pose(k: int) -> FlightPose                # where card k is now
func take_off(k: int) -> Control               # card k leaves; returns its stand-in, or null
class_name ArrivingHold extends FlightHold     # the end a card lands on
func pose(k: int) -> FlightPose                # read live while landing (follows the fan, the field card)
func land(k: int) -> void                      # card k landed: show it, counts catch up

class FlightPose: xf, size, follow (live Control), card_data, face_down, alpha, shown,
                 animate (in-place motion: func(duration) -> Signal)
```

- **Seam.** FlightQueue gets places through one injected `places: Callable` (location → FlightPlace). It keeps the choreography: timing, groups, stagger, Showcase, flips, `Entry.next`, speed and `is_busy`. Its per-flight pairing of the two ends is a private `Trip` helper.
- **Adapters.**
  - `PlayerBoard.flight_place(area, index)` (production). All Together seats resolve to their own board's places.
  - The replay viewer's `HandPanelPlace`, which replaces the `claim_hand` / `claim_hand_departures` `Callable`s.
  - `FakePlace` in tests.
- **What lives in places:** the hand's frame lists, late claim and placeholders; the pile counts and the jostle; the discard's leaving and arriving cards; the field's incoming cards, `show_under`, stand-in depth and −90° fit. A pose carries its own fit, so the queue fits no card where a Showcase lands: it lands at `FlightPose.card_xf` of its landing pose (a field place's fitted pose, the discard pile's card-shaped rect for an activation coming back). Two leaving-side fits stay in the queue, through `FlightQueue.card_rect_in`: `_take_off_flip` (a reveal's card in its place's rect) and `_take_off_showcase`'s leaving branch (a Showcase from a place that is not on the field, such as the deck). The queue keeps no hold bookkeeping: no `holds_source` (the monster's cross-seat victory step), `_rage_airborne` or `_stand_ins_at` scan.
  - **In-place motion** (hunterdurbin/godzilla-sim-issue-tracker#266). `FlightPose.animate` is a `Callable`, `func(duration: float) -> Signal`, or empty for a pose that does not move. The place plays the motion, and the signal reports its end (an empty Signal: nothing plays). The queue passes the duration, so speed and timing stay in the queue. The one motion today is the deck's jostle: `DeckPile.jostle` (hunterdurbin/godzilla-sim-issue-tracker#481), its shuffle pose's `animate`, which the queue plays for `JOSTLE_TIME / speed`. `DeckPlace.reset` stops it.
  - **Piles** (hunterdurbin/godzilla-sim-issue-tracker#266). The deck, the discard pile and the rage stack build on one `PilePlace`: the incoming cards (keyed by flight and index), the leaving count, `changed`, the comes-back rule and both hold classes. What differs stays in each: the deck's jostle, the discard's leaving cards and stand-ins, the rage stack's slots, supply pose and stand-ins. A rage card lands on the slot read live from its order among the incoming cards (`RagePlace`), which replaces `_rage_airborne`. The supply is a no-hold `RageSupplyPlace`, posed by the stack toward the seat at alpha 0.
  - **Field** (hunterdurbin/godzilla-sim-issue-tracker#266). A `FieldPlace` per zone and strategy zone, over one `FieldHolds` per board: the cards flying to each field place (an index of -1 holds the whole area; the monster is one place) and each place's synced cards, which the board draws on `changed` (the held card hidden, or the card under it for a Showcase's play, and the strategy badge). Each place makes its own stand-ins when its leaving hold starts, counts their depth through `FieldHolds` (a later flight's stand under; across the area, as a stand-in at index -1 stands over every place of it), reads its slot's card through the `Slot` the board gives it (`slot_card`, the one such read), and poses a card fitted in its slot (−90° in a landscape one). A rematch's `reset_visuals` resets the field places and clears `FieldHolds`, cleared queue or not. A field move a pending flight takes on (`FlightLeg.taken_on`) stands nothing in. The monster is a `MonsterPlace`, the one FieldPlace subclass: one place whatever zone a flight names, posing and standing in at the zone the flight names. The victory step (onto the other seat's board) hides the monster at its own place until it lands there: `LeavingHold.landed(k)`, a hook that does nothing by default and that the queue calls after the arriving end's `land`. It replaces the queue's `holds_source`. The monster deck is a no-hold, rect-only `MonsterDeckPlace`.
- **Rules.**
  - Each `k` takes off at most once and lands once. A second call, or a call after `reset`, does nothing (epoch).
  - At speed Off nothing is held. If speed drops to Off mid-queue, the queue calls `take_off` then `land` without asking for a pose.
  - A place that isn't shown returns `shown = false`, and the card lands with no flight.
  - An in-place motion plays only from a shown pose, and never at Off (no pose is asked). A motion that `reset` cuts short lands nothing (epoch).
  - A stand-in made when a hold starts waits in its place (`FlightPlace._wait`) and follows it as the board is laid out again: while busy, the queue calls every used place's `follow_layout` each frame, which re-poses each waiting stand-in (a field place from `pose_for`, a hand relative to its anchor). The layout never waits for the queue (an All Together turn change, a window resize; hunterdurbin/godzilla-sim-issue-tracker#335). A card in flight follows too: the queue aims each end at its hold's `pose` read every frame (`FlightQueue.Aim`), so a leaving pose is also asked after take-off, and an arriving pose all flight long.
  - Every card drawn for a flight is in `FlightQueue.FLIGHT_CARD_GROUP`. A frame after the queue drains, one still under the stage is loose: the queue frees it with a warning naming its origin (the Quiet board's safety net, `FlightQueue._sweep_loose`).
- **Tests.** A shared contract test (`test_flight_place_contract.gd`) that every real place must pass, built on bare `PlayerBoard.tscn` nodes without GameBoard. Queue tests use `FakePlace`.
- **Not built: a Stage seam** (2D tweens vs VR 3D). It has no second adapter until the VR layer plays flights, so it would be hypothetical.
- **Built** in two tickets: T4a (hunterdurbin/godzilla-sim-issue-tracker#265: the seam, the hand's two adapters, discard, deck) and T4b (hunterdurbin/godzilla-sim-issue-tracker#266: in-place motion, the piles, zones and strategy zones, the monster, rage; then the migration's stopgap and the 12 methods were deleted).
  - Every LogPlace area has its own place; `PlayerBoard.flight_place` reports any other area as an error and returns null (no place: the queue flies nothing to or from it). The 12 PlayerBoard methods are gone.
  - **A change to a place:** the `test_flight_queue_*` suites, `test_replay_viewer_flights`, `test_flight_coverage`, the contract test, that place kind's verify flight scenarios and `animation_smoke.sh`; the harness too for the hand (the client's arrivals).
  - **Check:** `check_flight_place_methods.py` bans the 12 method names outside `player_board.gd`, with an empty allowlist.

### T5 · Per-copy flag check (§ 3, reduced)

- A `scripts/tools/` check that bans raw reads of `played_through_evolution`, `played_from_effect` and `is_face_down` outside the engine modules that own them.
- **No accessor module.** It fails the deletion test: it would only pass reads through to the Dictionary, so deleting it moves complexity instead of concentrating it.

### Considered, not adopted

| Candidate | Why not (a future review should not re-suggest it without new evidence) |
|---|---|
| Literal ECS (§ 1) | Rejected: no seam it introduces has a second adapter, and its costs hit every CLAUDE.md invariant |
| Table-driven Options (§ 6) | Dropped: `options.gd` has low churn, so deepening it buys no locality anyone would use |
| Mobile layout in the Table view (T3) | None of the 51 `_is_mobile_layout` reads asks a seat question. It's a screen fact that stays with MobileLayout, the composer that hunterdurbin/godzilla-sim-issue-tracker#310 left after splitting off `GameBoard.mobile.fab` / `.trays` / `.chat_bar` / `.safe_area` |
| A Stage seam for card flights (T4) | One adapter until the VR layer plays flights; add it then |
| Typed card accessor module (§ 3) | Fails the deletion test (pass-through); only its check survives (T5) |
| Deepening EffectHandler | 75 of its 101 functions are pass-throughs, which is shallow, but it passes the deletion test: removing it spreads module knowledge across ~370 card scripts, and it is the card-script seam CLAUDE.md fixes. Its co-change with CardMover (19 PRs) mostly goes away with T2 |

## Second deepening round (2026-12-26)

A second review, weighted to the last 150 commits (mostly `scenes/board/` and `scripts/session/`). Track: hunterdurbin/godzilla-sim-issue-tracker#360, whose decision table is cited here by row. The track is frozen at these tickets (row 1).

| Module | Decided shape | Rows | Ticket |
|---|---|---|---|
| Card search | `CardSearch` takes the format's printing and matches trait aliases; the deck builder's copy goes | 15 | hunterdurbin/godzilla-sim-issue-tracker#362 |
| `RemotePrompts` | See below | 3–13 | hunterdurbin/godzilla-sim-issue-tracker#363, hunterdurbin/godzilla-sim-issue-tracker#364 |
| Match end | MatchHost runs it, then announces `match_ended` (ADR 0014, addendum) | 16–20 | hunterdurbin/godzilla-sim-issue-tracker#365 |
| Looking in the replay | The replay mounts the board's zoom and card-list overlays; `PlaceContent` (`scenes/board/place_content.gd`) and `HoverPreview` (`scenes/cards/hover_preview.gd`) are shared; LookController stays board-only | 14, 21–24 | hunterdurbin/godzilla-sim-issue-tracker#361, hunterdurbin/godzilla-sim-issue-tracker#366 |
| SelectionController | Splits into `PlayDrag` (T1's drag helper), `CardPreviews` and `ChoicePanel`'s own opening and closing; the rest is renamed `ActionOffers` | 25–28 | hunterdurbin/godzilla-sim-issue-tracker#367, hunterdurbin/godzilla-sim-issue-tracker#368, hunterdurbin/godzilla-sim-issue-tracker#369 |
| Pad cursor | One public snapshot and one way to place it; then one definition per element kind | 29, 30 | hunterdurbin/godzilla-sim-issue-tracker#370, hunterdurbin/godzilla-sim-issue-tracker#371 |
| `CardBadges` | PlayerBoard takes a `SeatDisplay` whole; one module draws a card's badges. After hunterdurbin/godzilla-sim-issue-tracker#238 | 31 | hunterdurbin/godzilla-sim-issue-tracker#372 |
| Extras lists | One list module for replays, saves and online saves | 34, 35 | hunterdurbin/godzilla-sim-issue-tracker#373 |
| `DeckDraft` | Owns the deck being edited and returns why a change is refused. Waits for the next deck builder feature | 32, 33 | hunterdurbin/godzilla-sim-issue-tracker#374 |

### RemotePrompts

- **Before.** A prompt kind's argument order was known by its sender, its resend, its RPC and its answer check.
- **Covers** everything the host waits on a remote seat for (GLOSSARY: Remote prompt): engine choices, the action context and the advance confirmation. Reveals, highlights and the effect stack stay out, since nobody waits for them.
- **Interface.** Callers open a prompt, pass on an answer, resend or clear; a client's RPCs pass on what they receive. Each kind has one private definition: encode, RPC, decode, legal answer.
- **Owner.** MultiplayerSync, which has the RPCs, the seat map, the resync and the match reset. The RPC functions stay there as thin entries, with the sender guard as their first statement.
- **Wire unchanged.** A test records the messages from before the change and must still pass after it. One exception, in an answer: a deck search names its card by id alone (hunterdurbin/godzilla-sim-issue-tracker#364).

### SelectionController limits

Moving code without cutting its dependence on the board only adds shallow modules. A check caps `PlayDrag` and `CardPreviews` at 5 board members each and the remaining controller at 25 (42 before): `scripts/tools/check_board_member_caps.py`, which holds the counting rule.

### Considered, not adopted (second round)

| Candidate | Why not |
|---|---|
| One LookController for the board and the replay | The overlays are already standalone scenes, so mounting them shares more with less |
| A separate match-end module beside MatchHost | A pass-through: MatchHost already owns start and restart |
| One public class per remote prompt kind | Widens the interface; no caller needs a kind's class |
| Gallery overlays as BoardAsks asks | T1 keeps their seam. Look again once `RemotePrompts` has taken the remote half |
| Splitting BotPlayer's helpers further | The current split preserves the order of random draws; high risk with no behaviour gain |

## Appendix: change-coupling script

Run from the repository root with `python3 -I`:

```python
import subprocess, collections, itertools
BASE = "52594ed4"  # Feature/restructure (#222) merge
out = subprocess.run(["git", "log", "--first-parent", "-M", "--name-only",
		"--format=@@%h %s", f"{BASE}..HEAD"], capture_output=True, text=True).stdout
commits, cur = [], None
for line in out.splitlines():
	if line.startswith("@@"):
		cur = [line[2:], []]; commits.append(cur)
	elif line.strip():
		cur[1].append(line.strip())
def code(f):
	return (f.endswith(".gd") and not f.startswith(("tests/", ".claude"))
			and "/effects/cards/" not in f and "card_set_" not in f and "trigger_map" not in f)
freq, pair = collections.Counter(), collections.Counter()
for _msg, files in commits:
	cf = sorted({f for f in files if code(f)})
	freq.update(cf)
	if len(cf) <= 40:
		for a, b in itertools.combinations(cf, 2):
			pair[(a, b)] += 1
for f, n in freq.most_common(30): print(n, f)
for (a, b), n in pair.most_common(30): print(n, a, "<->", b)
```
