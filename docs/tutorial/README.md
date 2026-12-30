# docs/tutorial/ — lesson scripts

Draft scripts for every **lesson** of the **tutorial**
(hunterdurbin/godzilla-sim-issue-tracker#155, under the parent spec
hunterdurbin/godzilla-sim-issue-tracker#152). Terms as in `GLOSSARY.md`
§ Learning: a *tutorial* is the course, a *lesson* one guided exercise on a
preset board against a scripted opponent, a *step* one instruction (explain
or action).

Status: **draft for maintainer review.** The wording is a placeholder; the
maintainer rewrites it (hunterdurbin/godzilla-sim-issue-tracker#152 row 28).
**Step text lives only in `translations/strings.csv`** (hunterdurbin/godzilla-sim-issue-tracker#197):
in the scripts of shipped lessons (those with a file in
`assets/tutorial/lessons/`) each step names its key
(`STR_TUTORIAL_LNN_STEP_MM`) instead of quoting the text, so the wording pass
edits one file. The scripts of lessons not shipped yet keep their
draft text until their lesson ticket adds the CSV rows and swaps it for keys.
`scripts/tools/check_tutorial_step_keys.py` enforces this.
After review, one "Lesson: <name>" child ticket per file is filed under the
parent (hunterdurbin/godzilla-sim-issue-tracker#152 row 30, item G). These files are
the input for the UI prototype (hunterdurbin/godzilla-sim-issue-tracker#156)
and the board-rework scope (hunterdurbin/godzilla-sim-issue-tracker#157).

## Lesson order

Recommended order (hunterdurbin/godzilla-sim-issue-tracker#152 row 10: every lesson is open from the start). Core lessons
follow hunterdurbin/godzilla-sim-issue-tracker#152 row 8; the two tour lessons come first (hunterdurbin/godzilla-sim-issue-tracker#152 row 20).

| # | Lesson | You vs opponent | Goal | Kind |
|---|---|---|---|---|
| 01 | [Board tour](01-board-tour.md) | ESD02 vs ESD01 | Name every board area; the two ways to win or lose | tour |
| 02 | [Card types](02-card-types.md) | ESD02 vs ESD01 | Read monster, battle and strategy cards and the invasion icon | tour |
| 03 | [Turn flow](03-turn-flow.md) | ESD02 vs ESD01 | The four phases and what each does by itself | core |
| 04 | [Gain rage](04-gain-rage.md) | ESD02 vs ESD01 | Discard a monster for +1 rage and survive the opponent's counter | core |
| 05 | [Battle card](05-battle-card.md) | ESD02 vs ESD01 | Play a battle card within the rank limit and counter | core |
| 06 | [Strategy card](06-strategy-card.md) | ESD02 vs ESD01 | Activate a strategy card within your own zone limit | core |
| 07 | [Monster card and rank-up](07-monster-card-and-rank-up.md) | ESD02 vs ESD01 | Play a monster from hand; rank up only when countered | core |
| 08 | [Counter phase](08-counter-phase.md) | ESD02 vs ESD01 | Sum counter power with bonuses vs threat with rage; win by countering | core |
| 09 | [Advance, retreat and the invasion win](09-advance-and-invasion-win.md) | ESD02 vs ESD01 | Clear zone 8 and invade past it to win | core |
| 10 | [Enter](10-enter.md) | ESD01 vs ESD02 | An ability that happens when its card is played | keyword |
| 11 | [Awakening](11-awakening.md) | ESD01 vs ESD04 | An ability that needs your monster in zone N or beyond | keyword |
| 12 | [Burst](12-burst.md) | ESD01 vs ESD02 | Play a higher-rank monster for one turn | keyword |
| 13 | [Evolution](13-evolution.md) | ESD02 vs ESD01 | A battle card stacks a stronger one from the deck | keyword |
| 14 | [Revenge](14-revenge.md) | ESD05 vs ESD01 | An ability that happens when its card is destroyed | keyword |
| 15 | [Dominate](15-dominate.md) | ESD03 vs ESD04 | An ability that needs your monster level with or ahead of theirs | keyword |
| 16 | [When Invading](16-when-invading.md) | ESD02 vs ESD01 | An ability that happens after your monster invades | keyword |

Core lessons all use ESD02 for you and ESD01 for the opponent, so the board
looks the same from lesson to lesson: ESD02's battle cards cover ranks 2–8
with round numbers, and ESD01's monster deck has no 【Enter】 that would
disturb the board when the opponent ranks up. Keyword lessons use the
starter deck that shows the keyword best (hunterdurbin/godzilla-sim-issue-tracker#152 row 13).

## Conventions

**Players.** You are P1 (`Player1Board`, bottom, player id 0) and went
first; the opponent is P2 (`Player2Board`, top). P1's turns are the odd turn
numbers.

**Spotlight targets** name real nodes (hunterdurbin/godzilla-sim-issue-tracker#152 row 22), never coordinates:

- `P1.<Node>` / `P2.<Node>` = `Player1Board` / `Player2Board` →
  `LayoutContainer/<Node>`: `Zone1`…`Zone8` (the invading monster is shown
  in the zone it occupies), `Strategy1`, `Strategy2` (`Strategy3` exists but
  is hidden), `MonsterInfo` (monster deck), `DeckInfo`, `DiscardInfo`,
  `RageDisplay` (rage and threat level), `CPDisplay` (total counter power;
  only its text is lit, its box reaches behind Zones 6 and 7).
- `Player1Hand`, `Player2Hand`; `ActionPanel/Row1/PlayBattle|PlayStrategy|GainRage`,
  `ActionPanel/Row2/PlayMonster|Invade|EndMain`; `TurnTracker` and its phase
  nodes (`P1Start`, `P1StartDraw`, `P1StartDiscard`, `P1StartReset`,
  `P1Main`, `P1Counter`, `P1CounterCheck`, `P1End`, `P1EndAdvance`,
  `P1EndRefill`); `LogPanel`.
- A **card** spotlight: `card <id> @ <where>`, shown enlarged with the listed
  callouts (hunterdurbin/godzilla-sim-issue-tracker#152 row 11).
- `A + B` lights two elements at once; `A → B` moves the light from A to B
  as the step's event happens (see the consolidated questions below).

These names resolve through `BoardTargets` (`scenes/board/modules/board_targets.gd`,
the table shared with controller navigation; also `A…B` for a numbered run such
as `P1.Zone1…P1.Zone8`; `A → B` is the runner's sequencing, so each side
resolves on its own). `P1`/`P2` name the seat (player id 0/1), drawn at the
bottom when it is the local seat. `tests/ui/BoardTargetsTest.tscn` resolves every
name here and in the step lines (up to their *waits for:*) on desktop, mobile and with P2 local.

**Dialog position:** top, centre or bottom, chosen so it never covers the
spotlight (hunterdurbin/godzilla-sim-issue-tracker#152 row 11): top when the light is on your board, hand or action
panel; bottom when it is on the opponent's board.

**Action steps** name exactly one allowed engine action
(`CardEnums.ActionType`: `PLAY_BATTLE`, `PLAY_STRATEGY`, `GAIN_RAGE`,
`PLAY_MONSTER`, `INVADE`, `PASS`) with its card, plus the fixed answer to
every prompt the action opens (hunterdurbin/godzilla-sim-issue-tracker#152 row 27). Everything else is blocked (hunterdurbin/godzilla-sim-issue-tracker#152 row 21).

**Explain steps that wait** say what they wait for (hunterdurbin/godzilla-sim-issue-tracker#152 row 26): an opponent move
from the lesson's "Scripted opponent moves" list, or an engine event (a
counter check, an end-phase advance, game over).

**Lesson files.** A script becomes a JSON lesson file read by the step
engine (hunterdurbin/godzilla-sim-issue-tracker#158): format, waits and the
"wait on the following step to narrate a moment before it happens" rule in
`scripts/tutorial/README.md` § Lesson file. Shipped lessons live in
`assets/tutorial/lessons/NN_<name>.json`, their preset boards in
`assets/tutorial/boards/lesson_NN_<name>.json` (`assets/README.md`).

### Building a lesson file (one "Lesson: <name>" ticket)

Use the two shared helpers; a lesson's own files state only what is
specific to it. Lesson 05 (hunterdurbin/godzilla-sim-issue-tracker#165) is
the shortest worked example of both.

1. **Board.** Write `.claude/skills/verify/scenarios/build_lesson_NN_snapshot.gd`
   as a board spec (`const SPEC`: path, label, turn, turn player, phase,
   sub-phase, first player, seed, and per player the stack bottom → top,
   zone, monster deck, hand, discard pile, deck top → bottom, zones,
   strategy zones, rage) and one call,
   `await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)`.
   The builder (`.claude/skills/verify/lesson_board_builder.gd`, its header
   documents the spec) drives the F4 editor in the build order below,
   saves the lesson and writes `assets/tutorial/boards/lesson_NN_<name>.json`.
   Run the scenario with `.claude/skills/verify/scenario.sh` and look at its
   shots. Never hand-edit the snapshot; a rerun differs only in its
   `timestamp` (card instance ids follow the builder's fixed mint order, so
   keep the spec's lists in the order the board was first built).
2. **Lesson file.** One step per script step, in order: `spotlight` names
   as the script writes them (`A + B` → both in the list), `card` for an
   enlarged card, `dialog`, `action` (+ `answers`) on action steps, and the
   opponent's moves in `script`. Text keys are
   `STR_TUTORIAL_LNN_STEP_MM`; a step the lesson file adds beyond the script
   (Lesson 07's rank-up answer) takes the next number, and the script maps
   its own steps to the keys.
3. **Waits.** A waiting step is shown after its event and lets the engine
   go when reached. A step that narrates an engine moment *as it is about
   to happen* (Lesson 05 step 8, "Counter!") takes no wait; the next step
   waits on that moment, which holds the board still while it is read.
   Narrating the results of a moment over several steps: put the wait for
   the next moment on the step after them (Lesson 05's goal waits on the
   end-phase advance so steps 9–10 read a still board). Record each such
   move in the script's Open questions.
4. **Strings.** Add the rows to `translations/strings.csv`, English and
   Japanese (terms: [ja-glossary.md](ja-glossary.md); a shipped step
   without `ja` fails `test_lesson_course.gd`); `[b]…[/b]` for the
   script's bold, the same tags in both columns. Run `tests/import.sh` so
   the `.translation` files are rebuilt.
   **Then replace the script's quoted draft text with the keys** (one per
   step, keeping the step's structure, rules citations and open questions):
   from then on the CSV is the only copy of the wording, and
   `check_tutorial_step_keys.py` fails if the script quotes text again or a
   key is missing.
5. **Headless test.** `tests/unit/tutorial/test_lesson_NN_<name>.gd` on
   the shared lesson-test helper `tests/fixtures/lesson_play.gd`
   (`LessonPlay`): `check_file` (the file reads clean), `explain_through` /
   `expect_explain` and `expect_action_step` (every step allows exactly its
   game action and answers: the exhaustive main-action and answer probes),
   `expect_goal` (the goal completes, no divergence) and
   `check_back_stops_at` (the Back rules), plus the shared moves and reads
   `play_monster`, `invade`, `answer_zone_pick_with` (each zone pick the
   engine opens, optionally recorded), `base_ids` (of a pile) and
   `counter_numbers`. The test adds only the lesson's
   own checks: the preset board, and the board each waiting step's text
   describes. A preset board that opens a prompt as it loads (Lesson 13's
   Evolution search) passes `LessonPlay.new(path, on_built)` to connect
   the board's listener before the game resumes.
6. **Board run.** `tests/ui/LessonPlaythroughTest.tscn` with
   `LESSON_PATH` / `LESSON_NUMBER`, headful with `VERIFY_SHOT_DIR`, once
   with the mouse and once with `LESSON_TEST_INPUT=pad` (and
   `LESSON_TEST_MOBILE=1`; `LESSON_TEST_INPUT=drag` drags card plays);
   `--headless --verbose` is the leak check. It drives PLAY_BATTLE,
   PLAY_STRATEGY, GAIN_RAGE, PLAY_MONSTER, INVADE and PASS, an action
   step's fixed answers (`_answer_fixed`: `select_zone`, on the board the
   engine asks about; `search_cards`, the deck search pick) and an answer
   step's engine choice (`_answer_choice`: the rank-up pick, the deck search
   pick); add the lesson's other game actions to its
   `_play_action`, other fixed answers to `_answer_fixed` and other answer
   steps to `_answer_choice`.
7. **Register** the lesson with the lesson menu
   (hunterdurbin/godzilla-sim-issue-tracker#159).

**Text.** The wording is in `translations/strings.csv`; the script of a
shipped lesson cites each step's rules after its key. Each sentence that states a rule ends with its citation: rule
numbers from `comprehensive_rules/rules.txt` (v1.3) and Q&A numbers from
`comprehensive_rules/qa.txt`; every Q&A cited is quoted verbatim under the
lesson's "Rules cited". Japanese rulings (`qa-ja.txt`) are quoted where the
English one is missing or wrong.

**Japanese.** The `ja` column of the step rows uses the Japanese rules'
terms, the Japanese card names and the board's `ja` button labels; the
terms, their sources and the wording the rules have no term for are in
[ja-glossary.md](ja-glossary.md) (hunterdurbin/godzilla-sim-issue-tracker#200).
A new or reworded step updates its `ja` cell too
(`tests/unit/tutorial/test_lesson_course.gd` fails on a step without
Japanese). `LESSON_TEST_LOCALE=ja` runs the board test in Japanese.

**Preset boards** list, per player: the invading monster stack (bottom →
top) and its zone, rage, monster deck, each zone's cards, both strategy
zones, hand, discard pile and the full deck order (top → bottom), plus turn,
turn player, phase and sub-phase. Card ids are from
`scripts/cards/sets/card_set_*.gd`; stats in brackets were read from there.

### Building a preset in the F4 board editor

The editor (`scenes/board/overlays/board_editor_overlay.gd`, engine
`scripts/tools/board_editor.gd`) applies no rules, so the legality of each
board is this document's job. Build order matters:

1. Start a SOLO match with the two starter decks; open F4.
2. Set each monster's zone **first** (`Zone` spinner). The editor moves the
   monster the way the engine does and crushes battle cards at the
   destination.
3. Build the monster stacks and monster decks, then zones, strategy zones,
   hands and discard piles; then reorder each deck to the listed order.
4. Before placing a strategy card, set **Strategy placed turn** to the turn
   the lesson says it was played: the editor stamps
   `strategy_zone_turn_placed` with it (**Now** = the game's current turn;
   7.2.3 discards only cards placed before the current turn).
5. Set rage last (`Rage` spinner) and leave both turn flags false.
6. **Save lesson…** with the lesson's turn, turn player, phase, sub-phase
   and first player, and its `game_seed` (default 1). The snapshot's mode
   is `lesson`: P2 is the scripted seat, no bot. It lands in
   `user://saves/<version>/recent/` and ships with the lesson
   (hunterdurbin/godzilla-sim-issue-tracker#152 row 24). **Turn…** takes
   the same fields but reloads the match instead, for trying the board out.

Every lesson board is built this way through the editor's dialogs by
`.claude/skills/verify/lesson_board_builder.gd` (e.g.
`.claude/skills/verify/scenarios/build_lesson_05_snapshot.gd`, saved as
`assets/tutorial/boards/lesson_05_battle_card.json`). A START preset is
saved straight from the built board, every field set in **Save lesson…**:
the **Turn…** reload would run the start phase first. Controls and build
order in full: `scenes/board/overlays/README.md` § Board editor.

### Legality checks applied to every board

- Every card is in that player's named starter list, with no more copies
  than the list holds, and the areas add up to the full 54 cards (checked by script). ESD01/ESD02
  lists: `scripts/cards/decklist_manager.gd`; ESD03–05: the list seeded by hunterdurbin/godzilla-sim-issue-tracker#154 (`DecklistManager.default_decklist_texts()` on `feat/tutorial`).
- Invading stack: rank I at the bottom; each higher rank from the monster
  deck (5.15.1.2) or a same-rank card from hand (8.5.1). The monster deck
  holds exactly the ranks not yet reached (6.1.1.1).
- No battle card in its own monster's zone (11.3.3); at most one card per
  zone (11.5.1); at most two strategy cards (4.5.2).
- Every battle card's rank is at most a zone the opposing monster could have
  stood in when it was played (8.2.1); every strategy card's rank at most its
  own monster's zone (8.3.1).
- Positions fit the turn number: a monster that was never countered stands at
  least one zone further per completed own turn (7.5.2), more after
  invasions (8.6.1).
- The turn player's rage is 0 at the start of their turn (7.2.4); the
  opponent's rage is what they gained on their own turn.
- Hand size at the turn player's main phase is 5 plus the opponent's rank
  (7.5.4, 7.2.2); the opponent holds at least 5 (refilled at their end phase).

## Maintainer decisions (settled 2026-12-10)

Course-content trade-offs found while drafting, as the maintainer settled
them in review. Each was also raised under its lesson's Open questions.

1. **Course length:** 16 lessons. When Invading (Lesson 16) stays, as an
   optional keyword lesson after Dominate (beyond
   hunterdurbin/godzilla-sim-issue-tracker#152 row 8's list, because ESD01
   and ESD02 both lean on it).
2. **Your deck in core lessons:** ESD02 for you, ESD01 for the opponent.
3. **Tour lessons (01, 02) end on Next**, with no action step.
4. **Lesson 07 counters you on purpose**, to show your own rank-up and the
   empty monster deck. It is the only lesson that teaches rank-up.
5. **Lessons 05 and 08 both stay**: basic counter, then bonuses, rage and
   the counter win.
6. **Lessons 11 and 15 both stay**: the shared "invade, then counter" shape
   contrasts Awakening with Dominate.
7. **Lesson 14 crushes your own Dorat** to show Revenge, so no extra
   opponent move is scripted.
8. **Lesson 09 narrates retreat** without an action step: no starter card
   retreats a monster by effect.
9. **Lesson 12 says what Burst is for:** its 【Enter】 and the +1 rage, which
   stays after the Burst card leaves (3.4.1, 12.5.2; checked in the engine).
10. **End Main, not End Turn.** The board button is End Main and the rest of
    the turn runs by itself; hunterdurbin/godzilla-sim-issue-tracker#152
    row 21 is amended to match.
11. **ESD04 stays the opponent in Lessons 11 and 15**, because its rank-ups
    have no 【Enter】 to disturb your board.

## Engine and board limits found (input for hunterdurbin/godzilla-sim-issue-tracker#157)

1. **Waiting on engine events, not only opponent moves.** Many explain steps
   narrate the player's own start, counter and end phases (03, 04, 05, 07–09,
   11, 12, 15, 16). hunterdurbin/godzilla-sim-issue-tracker#152 row 26 only waits on opponent moves. TurnManager already
   pauses at `_await_confirmation` before the draw, strategy discard, rage
   reset, counter check, advance and refill when the matching auto-settings
   (`auto_draw`, `auto_discard_strategies`, `auto_reset_rage`,
   `auto_counter_check`, `auto_advance`) are off; the runner could drive
   those, and must not let the user's own settings change a lesson's pacing.
2. **Group and cross-board spotlights.** Several steps light a zone row, a
   column across both boards, or two elements (01, 06, 08). hunterdurbin/godzilla-sim-issue-tracker#152 row 18 says one
   element.
3. **Prompts outside the action step.** Rank-up choice on the opponent's
   turn (07), the opponent's discard choice on your turn (12), the Revenge
   pick that opens after the invasion resolves (14), and the Evolution prompt
   that the engine opens at the start of the main phase (13).
4. **Random shuffle.** Evolution (13) shuffles the deck and then draws. hunterdurbin/godzilla-sim-issue-tracker#152 row 24
   forbids randomness; seed the global RNG from the snapshot's `game_seed`
   (`PlayerState.shuffle_deck` uses the global RNG) or add a lesson
   no-shuffle mode.
5. **Strategy zone is auto-picked** (no prompt), unlike 10.5.2.1.3.
   Settled 2026-12-10: the player will choose the strategy zone (its own
   ticket, outside the tutorial).
6. **Strategy3** is rendered but hidden; it must stay hidden in lessons.
7. **One monster play per turn** is enforced by the engine
   (`has_played_monster_this_turn`), and it is a rule: the English 8.5 omits
   it, but rules-ja.txt 8.5.2: 「この行動は各ターン中に 1 回のみ実行できます。」 ("This action can be performed only once per turn"; the English 8.5 omits it). Settled 2026-12-10: Lesson 07 teaches it.
8. **Game over inside a lesson** (08, 09): `EndGamePanel` must give way to the
   lesson-complete screen.
9. **Live numbers.** `CPDisplay` and `RageDisplay` must update right after an
   action (11, 15, 16), and a per-zone counter-power preview while placing a
   battle card would help (08).
10. **Callout anchors** on enlarged cards (rank, threat level, counter power,
    trait, invasion icon, text) need positions on the card art (02).
11. **F4 editor:** had no first-player control (snapshots inherited the
    match's), Turn… always set sub-phase 0, strategy placement stamped the
    current turn, and the snapshot's `mode` was SOLO/SOLO_BOT; the lesson
    runner must keep the bot off (hunterdurbin/godzilla-sim-issue-tracker#152 row 4).
    Settled by hunterdurbin/godzilla-sim-issue-tracker#188: first player,
    sub-phase and strategy turn controls, and Save lesson… (mode `lesson`,
    fixed `game_seed`).
12. **ESD03–05 lists** (11, 14, 15) come from the decklists seeded by
    hunterdurbin/godzilla-sim-issue-tracker#154 on `feat/tutorial`; the
    lessons need that branch's ready-made decks (hunterdurbin/godzilla-sim-issue-tracker#152 row 16) to load.
