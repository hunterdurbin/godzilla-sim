# tests/sim/ — bot self-play simulation

Runs N bot-vs-bot games headlessly and prints per-game `[SimResult]` lines
plus summary stats. Two uses: bot-strength tuning, and **seed-matched
behavioral diffing** — proving a refactor changed no bot-visible behavior.

```bash
<godot> --headless --path . res://tests/sim/BotSimulationRunner.tscn
```

Scene exports (overridable per run with `-- --games= --seed= --p1= --p2= --deck1= --deck2=`):
`num_games` (default 200), `p1_difficulty`/`p2_difficulty` (default HARD),
`p1_deck_name`/`p2_deck_name` (default `@tests/sim/decks/esd01_starter.deck` /
`esd02_starter.deck`, § Decks), `base_seed`
(0 = random; game *i* seeds the global RNG with `base_seed + i`).
Before any game it prints `[SimDeck] p<n> <absolute path>` for the `.deck`
file each player's deck resolved to (§ Decks). A deck that names no file —
an unknown decklist name, a missing `@` file — prints one
`[SimFatal] <reason>` line instead and quits with exit code 1, no game
played: a sim never silently plays another deck. `run_sim_diff.sh` stops
waiting on such a run and reports `FATAL (base|head): <reason>` in place of
that pair's comparison (STATUS 1).

## All Together table (N seats)

`--table=all-together --seats=3|4` plays an All Together table
(hunterdurbin/godzilla-sim-issue-tracker#218; hunterdurbin/godzilla-sim-issue-tracker#211 rows 5 and 21) instead of
Head-to-head. It is a **separate run, not a diff**: it has no baseline yet, and
`run_sim_diff.sh` stays Head-to-head. Without `--table` (or with
`--table=head-to-head`) nothing changes: same code path, RNG use and output.

```bash
tests/sim/run_all_together_sim.sh <godot> [--seats 4] [--games 5] [runner args...]
# or the runner directly (BotSimulationRunner hands off on --table=all-together):
<godot> --headless --path . res://tests/sim/BotSimulationRunner.tscn -- \
    --table=all-together --seats=4 --games=5 --seed=7
```

Runner args (`all_together_sim_runner.gd`): `--games=` (5), `--seats=` (4),
`--seed=` (game *i* seeds the RNG with `seed + i`), `--decks=a,b,...` one deck
spec per seat in seat order, **cycled** when shorter than the table (default:
the ESD01 and ESD02 starters alternate), `--deck1=`..`--deck4=` pin one seat,
`--p1=`..`--p4=` bot difficulty per seat (HARD), `--max-turns=` (100) and
`--game-timeout=` seconds (120). A deck spec is a decklist name or
`@<path>`, as in Head-to-head; an unresolvable one is a `[SimFatal]`. The
runner builds a `SessionConfig` (`table = ALL_TOGETHER`, `seat_count`, one deck
per seat) and one `BotPlayer` per seat; the first player is the engine's seeded
draw (`TurnManager.first_player_id`).

The bots are N-aware (`scripts/bot/README.md` § All Together table;
hunterdurbin/godzilla-sim-issue-tracker#228); a KAIJU seat plays as HARD.
`ERROR` / `SCRIPT ERROR` lines are reported per game, the harness does not
stop on them.

Runner lines: `[SimATGame] game= seed= seats= first=pN` at each start;
`[SimATResult] game= winner=pN|none win_type= turns= first= zones= reason=` at
each end; `[SimATSummary]`; `[SimATDone]`. `win_type` is `invasion` or
`counter-point` (from the engine's game-over reason:
`STR_LOG_REASON_INVASION_VICTORY`, or `CounterResolver.REASON_COUNTER_POINT_VICTORY`
at 10 counter points; the Head-to-head counter victory never happens at this
table, so it maps to `unknown`), `turn-limit` (more than `--max-turns` turns),
`hang` (a game over `--game-timeout` s of wall clock: ended and reported,
the run goes on), `card` (a card made a player win or lose the game:
EBP03-013, EBP04-089), `abandoned` (the game ended with no winner,
`winner=none`: an All Together concession, `TurnManager.concede`;
hunterdurbin/godzilla-sim-issue-tracker#211 row 18 — the bots never concede)
or `unknown` (any other reason).

`run_all_together_sim.sh` runs it, stops it on `[SimATDone]` / `[SimFatal]`
or after `SIM_AT_TIMEOUT` s (default 120 per game + 60; a wedged Godot is
`kill -9`ed, never waited on), keeps the log at `$SIM_AT_LOG`, and prints
`all_together_report.py`'s report: one row per game (winner seat, win type,
turns, first seat, error count, reason), the totals, and the most common
error sources (the `at:` line, or for a `push_error` its first three GDScript
frames). A game with `[SimATGame]` but no result is a `hang`. Exit 0 only when
every game finished with no error line, no hang and no turn-limit.

Self-tests: `tests/sim/test_all_together_sim.sh` (fake Godot, seconds; in
`self-tests.yml`) and `tests/unit/test_all_together_sim_runner.gd` (flag
parsing, deck cycling, win types).

## Seed-matched behavioral diff

Determinism is verified: with a pinned seed, `[SimResult]` lines are
byte-identical across runs — so any diff is a real behavior change.

```bash
./tests/sim/run_sim_diff.sh <godot> [base_ref=main] [games=50] [p1=HARD] [p2=HARD] \
    [deck1=@tests/sim/decks/esd01_starter.deck] [deck2=@tests/sim/decks/esd02_starter.deck] [seed=424242] \
    [--pair "deckA|deckB"]... [--pairs-file <file>]... [--bots "P1[:P2],..."] \
    [--tier smoke|fast|full|auto] [--pairs auto] [--jobs N] [--no-cache] \
    [--stream] [--evidence <file>]
```

Progress: each run writes `.godot/sim_progress/<pid>` (removed on exit);
`tests/sim/sim_statusline.sh` turns it into a bar per running diff
(`sim KAIJU v KAIJU ▓▓▓▓░░░░░░ 38% · pair 3/8 · games 27/40`). Wire it as
the Claude Code status line in `.claude/settings.local.json`:
`"statusLine": {"type": "command", "command": "<repo>/tests/sim/sim_statusline.sh", "refreshInterval": 5}`.

It runs a snapshot of the working tree and a detached worktree of
`base_ref` in parallel, each imported headless once (the base gets the
snapshot's `bot_simulation_runner.gd`, so both run the same harness) and reports differing `[SimResult]` lines, P1 wins,
SCRIPT ERROR counts and KAIJU plan-divergence counts (`kaiju_diverged`,
from the runner's `[SimKaiju]` line; `?` for a base older than it). Under `SPLIT:` it
prints, per game whose turn trace differs, the last `[SimTurn]` line base
and head share (`from`: the last turn start where the games still look the
same; the split happened during that turn, or earlier in state the line
does not carry, such as hand contents) and the first one that differs (`first_divergence.py`). Each line carries both players' zone,
monster base id + rank, rage and hand size. A game
can split and reconverge on the same `[SimResult]`, so a split alone fails
the diff. Under `TRACE game=N` (the first `SIM_TRACE_MAX`, default 3,
split games per pair) it replays that game alone on both trees with
`--only-game=N --trace` and prints the first differing `[SimTrace]` line
(`trace_divergence.py`): a turn-start pile snapshot (hand, discard pile
bottom-first, zone tops), a log token, an ability resolving or a passive
effect applied (`passive:<kind> p<n> <card_id>`). That line
names the cause, often many turns before the `[SimTurn]` split (a
discard-pile order change shows up the turn it happens). Log token types
and passive kinds only one tree has are ignored there. Explain each divergence from it. To
trace one game by hand: `godot --headless --path . res://tests/sim/BotSimulationRunner.tscn
-- --seed=S --deck1=… --deck2=… --only-game=N --trace`.

**When the first differing line is only a renamed card.** Log lines print card
names, so a name corrected after the base hides the real first difference (a
base with ESD04-001 as "Destoroyah Juve...", a head with "Destoroyah
Larv..."). The `piles` and `resolve` lines use card ids and are not affected.
Trace the game on both trees (above; the report's `TRACE` line names its own
logs), give the base log the head's name as the trace prints it, truncation
included, and compare again:

```bash
sed 's/❰Destoroyah Juve\.\.\.❱/❰Destoroyah Larv...❱/g' base.log > base_renamed.log
python3 tests/sim/trace_divergence.py base_renamed.log head.log
```

Rename only names that differ for the same card id between the two commits'
`scripts/cards/sets/` files. To find the commit behind the difference, start
from a base newer than the rename, where the names already match.

Under `EVENTS:` it
prints the rule-event counts that moved base -> head (`[SimEvents]`: each
GameEvents signal, e.g. `monster_countered`, each log token type, e.g.
`log:burst_played`, and each passive kind, e.g. `passive_kind:cannot_move`;
plus each card's `[SimEffects]` ability count as `ability:<card_id>` and its
`[SimPassives]` count as `passive:<card_id>`), each moved line ending in
its delta (`log:card_played 5 -> 7 (+2)`); a moved count fails the diff too,
except that a run whose only moved counts are `log:*` token types gets the
log-only verdict (`STATUS: 3`, below). A signal or token
type only one tree has is listed as `(added)` / `(removed)` and does not. The full table,
`events<n>.txt` in the logs dir, shows whether a changed rule path ran at
all: a semantic PR cites its counts (`grep burst events*.txt`) when results
come back identical, since 0 means the sim never reached it. A KAIJU split that starts
before the changed state exists (e.g. a rank-2 rule diverging while the
monster is rank 1) usually comes from the planner's opponent-reply pass,
which plays the opponent's turn, counter phase included, against the bot:
`scripts/bot/kaiju/README.md` § `kaiju_planner.gd`. The exit code is the
verdict, and the last line, `STATUS: <n> (…)`, repeats it so it survives a
`| grep`: 0 = identical; 1 = differs (results, splits, a moved count other
than `log:*`, script errors, invariant breaks, missing games, a FATAL deck
or a failed import); 2 = unexercised (§ Coverage: a changed card or a
`--cover` id; otherwise clean or log-only); 3 = log-only: every `[SimResult]` identical, no `SPLIT:`, 0
script errors, 0 invariant breaks and 0 KAIJU plan divergences
(`[SimKaiju]`, counted in every run) on this tree, and every moved count a
`log:*` token type (the `EVENTS:` lines list each with its delta) — an
`ability:`, `passive:`, `passive_kind:` or GameEvents signal count that
moved still gives 1 (a base whose `[SimEffects]` / `[SimPassives]` reads
`unavailable` compares none of those per-card counts, for 0 and 3 alike); 4 = bad arguments (nothing ran; an empty `--cover` value or an id no
`scripts/cards/sets/` file declares is one).
`tests/sim/test_sim_verdicts.sh` checks each verdict against a fake Godot
(`fake_godot.sh`, shared with `test_base_cache.sh` and `test_sim_plan.sh`);
run all three after changing the diff tooling. CI runs them (and
`tests/test_import_noise.sh`) on every PR that touches the tooling or a file
they name (the `paths:` list in `.github/workflows/self-tests.yml`): the
`Tooling Self-Tests` workflow, one job per test, not a required check.
Head runs from a snapshot taken at start (HEAD + tracked changes via
`git stash create`, which leaves the stash stack alone, + untracked
non-ignored files; an intent-to-add `git add -N` entry, which it cannot
snapshot, or a failed `stash create` ends the run before any game with
`STATUS: 1` — `git reset` such a file or `git add` it fully), and so does
every helper the diff runs or sources
(`base_cache.py`, `first_divergence.py`, `decklists.py`, …), so editing
the tree during a run does not affect it. That includes `run_sim_diff.sh`
itself: bash reads a script lazily, so its body is one `main` function
called on the last line with `exit` — parsed whole before anything runs.
`scripts/tools/check_shell_main_wrapper.py` keeps it that way.
Both trees are imported with the snapshot's `tests/import.sh`; when either
import fails (crash, timeout, SCRIPT/Parse error) the run prints `FAIL:`
and the import log and ends with `STATUS: 1` before any game. A base
imported late (every main base run cached, then a trace replay misses)
prints the `FAIL:` line in the report of each matchup that needed it, in
place of that pair's or replay's comparison.
Both sides run in their own worktrees, so committing in this tree mid-run
is safe (the pre-commit hook's `trigger_map.gd` regeneration only touches
this tree).
`--pair` (repeatable) runs several deck pairs against one base import —
use it instead of separate invocations; deck1/deck2 are then ignored.
`--pairs-file tests/sim/pairs/<set>.txt` adds a named set of pairs
(`ebp05.txt`; `awakening.txt` = the automatic <Awakening N> cards;
`coverage_followup.txt` = coverage decks for converted cards no deck played;
`control.txt` = non-EBP05 pairs for collateral when shared engine or bot
code changed). `--bots KAIJU,HARD` runs every pair for each
matchup in parallel on one import (one report per matchup, printed when all
finish; logs in `$WORK/<P1>-<P2>/`; card coverage counted over all
matchups) — use it instead of a KAIJU run followed by a HARD run.

**Live reports (`--stream`).** The nightly sweep's mode: a
`STARTED <matchup>, pair i/N` line when a pair starts and its report block
under `=== <matchup>, pair i/N ===` as soon as it finishes; the closing lines
and the `STATUS:` verdict are the same. Without it the report is unchanged. A
sim stopped at `SIM_TIMEOUT` (env, seconds, default 3600) adds a `STUCK:` line
naming the pair, and the game it never finished gets `TRACE game=N skipped`
instead of a replay, with or without the flag. `SIM_BUDGET` (env, seconds,
default none) stops starting pairs that could not end within it
(`NOT COMPARED:`), gives a trace replay at most what is left of it
(`TRACE game=N stopped` / `skipped`) and imports the base up front.

**Parallel pairs (`--jobs N`, env `SIM_JOBS`).** Within each matchup up to N
pairs run at once (base and head of a pair already run side by side, so a
pair holds two Godot processes, and `--bots` matchups run side by side too).
Default: cores / (2 x matchups), at least 1 (12 cores: 6 for one matchup, 3 for two); `--jobs 1` runs the pairs one after
another. A pair's report is written to `$WORK/<P1>-<P2>/pair<n>.out` and
the matchup prints them in input order once all have finished, so the
report, the `STATUS:` line and the exit code do not depend on N
(`test_sim_verdicts.sh` checks `--jobs 1` against `--jobs 3`); each pair's
logs stay `base<n>.log` / `head<n>.log` in the matchup's dir. Wall time
falls about N-fold until `2 x N x matchups` passes the core count; set
N lower on a machine that is also doing other work. The status line's pair
counter shows the latest pair started, so its percentage is approximate
at N > 1.

**Base cache.** The base side only changes when its inputs do, so each
base run's log is cached and a rerun against the same base (the usual
diff after review fixes) replays only the head: base games marked
`(cached)` in the report, and when every pair's base run is cached the base
worktree is not even imported. The closing `Base cache: <hits> hit(s), <n>
base run(s) played (<n> stored) in <dir>; <s>s total` line counts it.
Base and head play in parallel, so on an idle machine the wall time barely
moves (3 pairs × 10 games × `--bots KAIJU,HARD`: 221 s cold, 215 s warm);
what a hit saves is the base's half of the Godot processes, CPU and import
(1 pair × 4 games × `--bots KAIJU,HARD`: 70 s CPU with `--no-cache`, 35 s
cached), which is wall time whenever other sims or test runs share the
machine.
- **Where:** `<main checkout>/.godot/sim_cache/` — the parent of
  `git rev-parse --git-common-dir`, so the main tree, every agent worktree
  and the diff's own temp worktrees share one cache; `.godot/` is ignored
  and disposable (delete it, or the dir, to clear). An entry is one base
  log (~25 KB per 10 games; trace replays more); each store prunes entries
  not replayed for 30 days. `SIM_CACHE_DIR` overrides it.
- **Key** (`base_cache.py`): the base commit SHA (a branch name is pinned
  to its commit at start), the snapshot's `bot_simulation_runner.gd` (the
  base runs that copy), the Godot binary (path, size, mtime), the runner
  args — games, seed, matchup, decks, and `--only-game`/`--trace` for
  trace replays — and each deck's **contents** (an `@` file, or every
  `<name>.deck`, sanitized as `DecklistManager` names files, in any folder
  of the decklists dir Godot reads, and of `$SIM_DECKLIST_DIR` when set;
  `@res://` decks are in the base commit), plus `KAIJU_DEBUG`. Any change
  misses. The Godot binary is the file passed: a wrapper script that execs
  another binary hides an engine upgrade (pass the binary, or `--no-cache`).
- **Stored** only when complete and clean (every game's `[SimResult]`, the
  closing `[SimEffects]`, no TIMEOUT, no SCRIPT ERROR — a wedged import can
  cause one that a rerun heals — and no `[SimFatal]`), never for seed 0 (random), written to a
  temp file and renamed into place, so a killed run or two concurrent runs
  (parallel `--bots` matchups and `--jobs` pairs, two worktrees) never leave a half entry.
  The run's temp dir in a log (snapshot deck paths) is masked on store and
  put back on restore, so a restored log is byte-identical to a fresh one
  (`tests/sim/test_base_cache.sh` checks this against a fake Godot).
- `--no-cache` replays every base game and neither reads nor writes it.

**Smoke tier, auto tier and pairs (`--tier`, `--pairs auto`).** A KAIJU game
takes about 7 s and a HARD game under 1 s, so KAIJU is ~90% of a broad sim's
time; about 15 per-ticket diffs caught zero regressions (unit tests, the
harness and code review caught every real bug). So a ticket runs a small
smoke, and the broad KAIJU + HARD sweep runs nightly on `main`
(§ Nightly sweep). `sim_plan.py` reads the snapshot's change against the base:

- `--tier smoke` = HARD v HARD, **5 games** (an explicit `[games]` wins) on
  `--pairs auto` limited to **one pair per changed card script**
  (`scripts/effects/<set>/*.gd`) **plus the `pairs/control.txt` pairs**. A
  shared engine or bot change adds no other `pairs/*.txt` set in smoke; the
  note says so. Target: 30-90 s for a typical ticket.
- `--tier auto` = `smoke`, always. The report opens with
  `Tier: auto -> smoke (5 games HARD v HARD; <why>)`; when the change reaches
  the KAIJU planner (under `scripts/bot/`, `effect_queries.gd`,
  `rules_engine.gd`, or a card script with an added / removed `bot_*` line;
  `FULL_DIRS`, `FULL_FILES`, `touches_bot_hint` in `sim_plan.py`) the reason
  says KAIJU is left to the nightly sweep. A ticket that wants KAIJU or a
  coverage set now asks for it: `--tier full`, `--pairs-file pairs/<set>.txt`.
- `--tier fast` = `--bots HARD` and `--tier full` = `--bots KAIJU,HARD`, for
  explicit use (50 games by default; they do not imply `--pairs auto`). An
  explicit `--bots` wins over `--tier` (the report says so); `--tier` replaces
  positional p1/p2. With `--bots` given, `--tier smoke|auto` is ignored: 50
  games and no smoke pairs unless `--pairs auto` is passed.
- `--pairs auto` (with fast / full / no tier) adds pairs on top of any
  explicit `--pair` / `--pairs-file` (those run first; a repeated pair runs
  once). From the changed files:
  - each changed card script: its card ids (`card_coverage.py`) and one deck
    that plays them, against a starter (`esd02_starter`, or `esd01_starter`
    when the deck is esd02's). The deck is the committed one
    (`tests/sim/decks/`) with the most copies, else a user decklist; a card an
    already chosen deck plays adds no pair. A changed card keeps its pair
    even when a deck of an explicit `--pair` / `--pairs-file` pair or of a
    control / set pair plays it: a 1-copy control deck may never play the
    card in a smoke run, and that pair is the evidence the run exists for
    (hunterdurbin/godzilla-sim-issue-tracker#212);
  - a shared engine file (`scripts/core/**`, `scripts/effects/*.gd` outside
    the set dirs; `trigger_map.gd` is generated and does not count): every
    pair of `pairs/control.txt` and then of every other `pairs/*.txt`;
  - a `scripts/bot/` change: the `control.txt` pairs;
  - each `--cover <id,...>` id (§ Coverage, Covered cards): a deck by the same rule as a changed
    card's, after theirs (`covers <id>`), except that an id a deck already
    in the run (explicit, control or set pair) plays adds none and prints
    `Pairs: <id> played by <deck>` (smoke's `control.txt` esd01_starter
    covers ESD01-002).
  - a change that touches none of these leaves the default pair.
  Smoke uses the same card rule but always adds `control.txt` and never the
  engine sets.
  When auto adds no pair, `Pairs: auto added none (<why>)` says why: its
  planned pairs were all given already by `--pair` / `--pairs-file`, a deck
  already in the run plays the `--cover` ids, no deck plays the changed cards
  (all UNCOVERED, or their scripts name no card), or no card script or
  engine file changed.
  Each pair prints as `Pairs: + <deckA|deckB> (<why>)`. A changed card no
  deck plays prints `Pairs: UNCOVERED: no deck plays <ids>; add a
  tests/sim/decks/cov_*.deck` **before anything runs**: add the coverage deck
  and rerun, instead of reading `STATUS: 2` at the end. The run still goes on.
  A `--cover` id no deck plays is in the same note (printed without
  `--pairs auto` too). Without `--pairs auto` the ids are also checked
  against the decks of the pairs that will run (explicit or default; each
  deck spec resolved as the game does): an id another deck plays but
  none of theirs prints `Pairs: UNCOVERED: no deck of this run's pairs plays
  <ids>; add a --pair …` before the first game.
  `python3 tests/sim/sim_plan.py uncovered --repo .` lists every card script
  none of whose cards a deck plays (`<script>\t<ids>`), from the same deck
  scan (so your own decklists count too: the list differs per machine).

`./tests/sim/test_sim_plan.sh` checks both against edited scratch worktrees
and the fake Godot; its UNCOVERED cases take the first single-card script
`uncovered` lists, and its smoke cases a card a committed deck but no
`control.txt` deck plays, so adding a deck never breaks them.

**Run the sim once, late.** Iterate on the unit tests. Run the ticket's smoke
(`--tier auto`) once the
design questions are settled and the code-review fixes are in, in the
background (`run_in_background`): a run started before the review is wasted
whenever the review changes code. A rerun after a late fix replays only the
head (the base is cached).

**Decks.** A deck is a decklist name (the user's decklists dir) or
`@<path>` to a `.deck` file — relative paths resolve against this repo, so
the base worktree reads the same file. A name resolves as the game resolves
it (`DecklistManager`): `<name>.deck` with `sanitize_filename` applied
(`Rush: X` is `Rush- X.deck`), at the root of the decklists dir, else in its
alphabetically-first folder (hidden folders are skipped, case follows the
filesystem). `tests/sim/decklists.py` is that resolver for
the sim tools that run before a game (the base-cache key, `decks_with_cards.sh`);
it looks in the dir Godot reads (`user://decklists`), then in
`$SIM_DECKLIST_DIR` when set — the game itself reads only the former, so
`decks_with_cards.sh` lists a deck found only in `$SIM_DECKLIST_DIR` as
`@/abs/path` (its name would go `[SimFatal]`).
The sim's Godot runs never touch the real user dir
(hunterdurbin/godzilla-sim-issue-tracker#306, `tests/README.md` § User
data): `tests/import.sh` gives each snapshot/base tree its own user://,
whose `decklists/` is a fresh copy of the real ones taken at the start of
the run (so names resolve as `decklists.py`, which reads the real dir, says);
`run_all_together_sim.sh` refreshes its tree's copy each run.
`scripts/tools/check_sim_decklists.py` pins it to the GDScript. The coverage
step reads the files the head runs actually loaded (their `[SimDeck]` lines)
and resolves a pair's names itself only when its runs printed none. For rules-engine changes pick decks
that exercise them, and cite the `ability:` or event count that proves the
rule fired (an engine-only change has no UNEXERCISED guard; e.g. a Rage
trigger change must move the watchers' `ability:` counts). Examples:
`king_ghidorah.deck` carries 3 <Revenge> cards and runs Bloody Chainsaw
(EBP02-073), so its control pair moves on any Chainsaw change (the card
script or the bot's Chainsaw heuristics); for
counter or rank-up rules add `--pair "@tests/sim/decks/cov_counter_rules.deck|@tests/sim/decks/king_ghidorah.deck"`,
whose header says what it covers). For
card-script changes, `./tests/sim/decks_with_cards.sh <card_id>...` ranks
the user's decklists and the committed coverage decks by how many of those
cards they run, and ends with `NOT IN ANY DECK: …` for cards nothing plays.
For those, add a coverage deck to `tests/sim/decks/` (`cov_*.deck`, a
`#` header saying which cards it covers and what the opponent must do) —
never a throwaway in the user's decklists dir.
The default decks and every deck of every `pairs/*.txt` set are committed
too, so a sim on a machine with no decklists (the nightly sweep's CI
runner) runs them; `scripts/tools/check_sim_decklists.py` fails on a pairs
file that names a user decklist. `esd01_starter.deck`,
`esd02_starter.deck` and `king_ghidorah.deck` are byte-for-byte copies of
the "ESD01 Starter", "ESD02 Starter" and "King Ghidorah" decklists the
control results were recorded with (not the game's own "Starter Deck - …"
decklists, which `DecklistManager` seeds with other counts), and play the
same games under either spec (hunterdurbin/godzilla-sim-issue-tracker#102).
Likewise `awakening.txt`'s `blue_mech_03.deck`, `shin_02.deck`,
`baragon_115.deck` and `kaizer_of_war.deck` are byte-for-byte copies of the
"03 - Blue Mech", "Shin (02)", "115" and "Kaizer of War" decklists
(hunterdurbin/godzilla-sim-issue-tracker#105).
Keep them byte-identical to those decklists, illegal sizes included (42 and
46 main-deck cards): editing one changes every baseline that uses it.
`decks_with_cards.sh` lists a user decklist with a committed copy once,
under the committed spec.
EBP05 cards: the `cov_ebp05_*.deck` decks hold all 66 revealed ones
(`*_minus_zero` and `blue_maser` carry the second reveal batch;
`test_sim_coverage_decks.gd` fails when one is in no deck). Run KAIJU: the
HARD bot reads every one as a COUNTER deck and invades only for its
monster's payoff (`scripts/bot/README.md` § Card-declared hints), so the
<When Invading> and "invaded this turn" cards resolve a few times per 20
games where KAIJU resolves them dozens of times. Add HARD alongside it:
its counter-deck play reaches the counter-phase and opponent's-turn
cards (EBP05-035, -053, -059) that KAIJU, invading first, meets less, and
counts sum over both:
`./tests/sim/run_sim_diff.sh <godot> <base> 20 --bots KAIJU,HARD --pairs-file tests/sim/pairs/ebp05.txt`.
Every EBP05 card with a triggered ability resolves there; the passive-only
ones (modifiers, engage/advance/destroy/move queries, EBP05-030's <Destroy>
replacement, EBP05-060 / -065's lose-abilities and hand-rank effects) count
through `[SimPassives]`, and the mover pair meets EBP05-044's "cannot be
moved" (`passive_kind:cannot_move`).

**Invariants.** At every turn start the runner takes a census of both
players' cards (every area; tokens and Rage markers excluded) and prints a
`[SimInvariant]` line when a card id was lost, gained or duplicated since the
last census — the first census of a game is the baseline. `run_sim_diff.sh`
shows the count per side and fails (status 1) on any break on this tree;
the runner is copied into the base worktree, so a break already on
`base_ref` shows on both sides.

**Coverage.** An identical diff on decks that never draw the changed cards
proves only "no regression", not the new behaviour — so the diff measures
it: the runner ends with a `[SimEffects] <card_id>=<n> …` line (abilities
that started resolving, live games only, via `GameEvents.effect_resolving`;
`scripts/tools/check_effect_resolution_notes.py` keeps every engine site
announcing) and a `[SimPassives] <card_id>=<n> …` line (passive effects
applied, via `GameEvents.passive_applied`), and `run_sim_diff.sh` prints
base → head counts (abilities + passives) per pair (and a total) for every
card script that differs from `base_ref`. A changed card whose head total
is 0 is **UNEXERCISED** and the script exits 2 (when otherwise clean): add
a pair that plays it. A base older than the effect event shows `?`; one
older than the passive event counts abilities only. Counts are summed over
every `--bots` matchup. A script whose diff is only in public bot hooks
(`bot_*` / `get_bot_*` funcs) or in func headers that only gained trailing
parameters (same body, no inline body) cannot move those counts, so it is
**hint-only**: exercised when a pair's deck runs the card, UNEXERCISED when
none does (`card_coverage.py`). A script whose every changed func is a
public `bot_*` hook with an unchanged body and a header (single- or
multi-line) that only appended parameters which all have a literal default
(`null`, a number, a string, `true`/`false`, `[]`, `{}`) and a name the body
never mentions is **inert**: no caller can tell, so it is exercised whether
or not a deck runs it (#95; `test_effect_smoke` still loads every script).
A body change, a removed, renamed or reordered parameter, a new parameter
without a literal default, or the same edit on a `get_bot_*` / non-hook func
keeps it hint-only. A `_bot_*` helper, a new helper, a changed default value or a
comment inside an effect func is an effect change.

A passive counts where the engine **acts** on it and it changes the
outcome, never where it is merely asked (the board and the bots ask the
same queries constantly; `EffectQueries` stays side-effect-free). The kinds
(`GameEvents.PASSIVE_KINDS`) and where each is noted:

| kind | noted by | when |
|---|---|---|
| `counter_power` / `threat` | `CounterResolver.resolve_counter` (`EffectQueries.get_counter_passive_terms`) | each card with a nonzero CP / threat modifier in the numbers of the counter being resolved (zone, field, monster, strategy; a variable base), decisive or not |
| `cannot_engage` | same | each battle card left out of that counter (5.16.1): the opponent's restricting card, else the card's own `can_engage` — the modifiers on its zone are left out with it |
| `play_rank` | `PlayActions` Play / Activate (`get_play_passive_terms`); `TurnManager` action prompt | each nonzero rank modifier of a play whose printed rank alone would not fit (self, zone battle cards, strategies, strategy hand-rank), or the card itself when its own text ignores its rank (EBP05-060); at the prompt, once per main phase per hand battle card an opponent's rank raise keeps out (EBP05-065) |
| `hosts_play_on_top` | `EnterZone` | a hand play stacked on its host (EBP05-031); its rank modifiers are not counted |
| `destroy_protection` | `DestructionEngine` | the protecting card, when an effect destroy or a destroy prompt skips a card |
| `destroy_replacement` | `DestructionEngine.destroy` | the replaced card (to the deck bottom, 10.2.1.3) |
| `rage_floor` | `RageMover.decrease` | the floor card, when it holds Rage above where the reduction would take it |
| `advance_block` | `MonsterMover.advance_monster_to_zone`, `PhaseActions.execute_end_phase_advance` | the monster an opponent's advance is refused for (EBP05-012); the card whose `can_monster_advance` refuses an effect or end-phase advance (Biollante Rose Form, EBP04-081) |
| `monster_move_block` | `MonsterMover` effect-driven advance / retreat / teleport / move as countered | the card that keeps an opponent's effect from moving the monster (EBP04-076) |
| `invasion_block` | `TurnManager` pass | the card whose block keeps the Invade action out, at every main-phase pass while it is active and the player has not invaded, whatever the hand holds (hunterdurbin/godzilla-sim-issue-tracker#123 row 26): the monster's / strategy's `can_monster_invade` before the opponent's `prevents_opponent_invasion` (EBP02-068) |
| `rage_reduction_block` | `RageMover.decrease` | the card that prevents a Rage reduction (EBP03-004) |
| `cannot_move` | the Moves, `swap_zones`, `EffectHandler.movable_zones` | the card a Move refuses or a move prompt leaves out (EBP05-044) |
| `strategy_lock` | `TurnManager` action prompt and pass, `play_strategy_from_effect` | the locking card, once per main phase per strategy card it keeps out of the action prompt (one the Activate action would otherwise offer), and per effect play it refuses; a lock on every strategy play (EBP02-070) once per main-phase pass while it is active and a strategy zone is empty, whatever the hand holds (hunterdurbin/godzilla-sim-issue-tracker#123 row 26) |
| `discard_return_block` | `CardMover.shuffle_discard_into_deck` | the card that keeps the discard pile (EBP05-020) |
| `lose_abilities` | `TriggerDispatcher.has_trigger`, `EnterZone.play_monster` | the card that makes a topmost monster card lose its abilities (EBP05-060), per ability of the monster the dispatcher skips whose turn / phase filter passes, and when a monster card is played onto an <Overlord> that lost them (the rank-up included) |

Older passive blocks (counter immunity and prevention, …) are not noted yet: add a kind and
a note at their engine site when a change needs their counts. Such an
instrumentation change moves `passive:<card_id>` counts on identical games
(the new kind shows as `(added) passive_kind:<kind>`), so its diff reads
STATUS 1 by design: cite the added kind as the cause. The counter terms are
read from source-tagged breakdowns beside `RulesEngine.counter_numbers`'
sums, not from them: a new CP / threat source there needs its breakdown
entry too, or its card reads 0.

**Covered cards (`--cover <id,...>`).** The UNEXERCISED guard above sees
only changed card scripts. An engine or bot change that depends on specific *unchanged*
cards names them: `--cover EBP04-012,EBP04-033` (repeatable; ids
accumulate). With `--pairs auto` (and `--tier smoke` / `auto`) each id gets
a deck like a changed card's (`Pairs: + … (covers <id>)`), and an id no deck
plays is named `UNCOVERED` before the run, with or without `--pairs auto`
(without it, also an id no deck of the explicit / default pairs plays;
§ Smoke tier, auto tier and pairs). An id a deck already in the
run plays (an explicit pair's, a control pair's) adds no pair
(`Pairs: <id> played by <deck>`); a changed card's id always gets its own.
Coverage is **presence**, not resolution count: a passive such as
`can_play_as_monster` resolves nothing, so `[SimEffects]` reads 0 however
often it applies. The report prints, per matchup and pair, how many head
games had the id in either deck (main or monster; the files of the head
runs' `[SimDeck]` lines; a run that printed none falls back to its pair's
deck specs, while the hint-only check falls back only for a pair none of
whose head runs printed any) and a total; a total of 0 makes the
id UNEXERCISED (`STATUS: 2`, when otherwise clean or log-only; an id both
changed and covered is listed once). Name `--cover` in a ticket
instead of a `decks_with_cards.sh` step. Presence is a precondition, not
evidence that the rule fired: an engine rule change still cites the
`EVENTS:` count that moved (`CODING_STANDARDS.md` § Evidence). An empty value or an id no set
file declares (or an empty field: `"A,"`, `",A"`, `"A,,B"`) is `STATUS: 4`.

**KAIJU replay parity**: run with a KAIJU side and compare `kaiju_diverged`
— the planner's cached plan stopped matching the live game (the runner's
`[SimKaiju] diverged=<n>` line, counted without `KAIJU_DEBUG`). It must not
rise above the base. A base older than the count shows `?`: rerun with
`KAIJU_DEBUG=1` and the report counts its `plan DIVERGED` lines instead.

Ad hoc runs take the same args after `--` (they override the scene exports):
`<godot> --headless --path . res://tests/sim/BotSimulationRunner.tscn -- --games=20 --seed=7 --p2=KAIJU --deck2=@tests/sim/decks/king_ghidorah.deck`

Caveats: bot code must consume the global RNG in identical order for diffs
to be meaningful (see `docs/restructure/conventions.md` → RNG rule). The
`ObjectDB instances leaked` warning at exit is pre-existing noise.

## Nightly sweep

`.github/workflows/nightly-sim.yml` (daily 06:17 UTC, or `workflow_dispatch`
with a `games` input; the `tested_run` input is below) runs
`run_sim_diff.sh godot <base> 20 --tier full`, KAIJU v KAIJU and HARD v HARD,
in the `barichello/godot-ci:4.6` image (python3 and rsync installed in the
job).

- **Jobs:** the plan job computes them
  (`.github/scripts/nightly_sim_plan.py plan`): one sweep per `pairs/*.txt`
  file plus `changed`, the pairs `--pairs auto` picks for the change since the
  base (the changed cards' pairs, and every set on an engine change) **less the
  pairs a set file holds** — those run in that set's sweep of the same run,
  with the same bots, games and seed. A sweep of more than 16 pairs
  (`PAIRS_PER_JOB`; fewer above 20 games, `limits()`) is split into equal jobs, so more pairs add jobs, not time
  to one. Set jobs are `Sweep (control)`, or `Sweep (ebp05 1/2)` once split;
  `changed` is always numbered, `Sweep (changed 1/1)`. With no pair of its own
  it is one job that says "Nothing left to sweep" and passes.
  `scripts/tools/check_nightly_plan.py` checks that no pair is lost.
- **Coverage:** one job holds only part of the pairs, so its STATUS 2 is not
  red. The `Coverage (changed)` job reads every job's
  `sim-evidence-<leg>.json` (`run_sim_diff.sh --evidence`) and fails when a
  changed card was exercised by no pair of `changed` (the ones run in a set
  sweep included; a card exercised only by another set pair does not count). Its
  first step, `Every planned pair has a result`, fails when a job or a pair
  left none: a pair has one when, under both bots, this tree played every game
  of it and its comparison ran to the end (a base run cut short still leaves
  one, so a hang the base alone has can be accepted past).
- **Progress:** jobs run with `--stream`: a `STARTED` line when a pair starts
  and its report as soon as it finishes, in the job log and in the report,
  which is uploaded also when the job is cancelled.
- **Stuck or slow:** a sim still running after `SIM_TIMEOUT` (45 s a game, at
  least 900) is stopped, its pair prints a `STUCK:` line, the game it never
  finished is not replayed, and the job fails. A job starts no pair that could
  not end within `SIM_BUDGET` (9600 s of the sim step): the rest print
  `NOT COMPARED:`, and a trace replay gets only what is left of it, so even with every pair stuck the job ends inside its limit
  with its report and evidence. Both lines are error annotations on the run.
- **Base ref:** the tag `sim-nightly`, the commit the last fully green nightly
  tested. The `advance` job force-moves it to the tested commit only when every
  sweep job ended STATUS 0, 2 or 3 and the coverage job passed, or to an
  accepted red run's head (trace → accept below). No
  tag: the first run records one and runs nothing. Main unmoved since the
  tag: nothing runs. A red night leaves the tag, so the
  next night re-covers the same range.
- **Red = STATUS 1 or 4 (or a crash) in any sweep job, or a failed coverage
  job** (a changed card in a set sweep is judged only there, not per set). The
  run fails, each sweep job uploads its report as artifact `sim-report-<leg>`
  and prints it in the job summary.
  Nothing opens a tracker issue: that needs a token for
  `hunterdurbin/godzilla-sim-issue-tracker`, which `GITHUB_TOKEN` is not and no
  PAT is configured. Triage a red run by hand, then accept it (next item).
- **Trace → accept:** a red night from an intended change (a rules fix, a
  bot heuristic) stays red until the tag moves past it, hiding any later
  regression. Trace each red leg per § Acceptance: every split explained by
  an intended change. A regression found while tracing gets a ticket and is
  **not** accepted. Once every leg is traced, dispatch with `tested_run` =
  that red run's id (the number in its URL):
  `gh workflow run nightly-sim.yml -f tested_run=<run id>`. That run sweeps
  nothing: it moves the tag to the head the red run swept, never past it, so
  commits that landed since are compared the next night
  (hunterdurbin/godzilla-sim-issue-tracker#149). It refuses (fails, tag left)
  unless the run is a completed, failed Nightly Sim run on `main` with every
  part of every sweep listed and run to the end of its sim step (a job that
  failed before it, at checkout or apt-get say, or was cancelled, skipped or
  timed out, compared none or part of the range; a sim that ran and went red is
  fine, the trace explains it), a result for every planned pair (the first step
  of `Coverage (changed)` succeeded) and the cards judged (a red verdict is
  fine), with its head on `main` and strictly past the
  current `sim-nightly` (or no tag yet). A night whose legs never finished
  their sims can't be accepted: re-run it instead. The
  checks live in `.github/scripts/nightly_accept_check.py`. Then it moves the
  tag and writes `old -> new` in its summary. The games per pair are not
  checked: accepting a sweep dispatched with fewer than 20 games accepts a
  weaker comparison, which is your call. The workflow runs only on the
  default branch: a dispatch with `--ref <other branch>` fails in its plan
  job. Check that the accept run ran: it shares the `nightly-sim`
  concurrency group, and GitHub keeps one pending run per group, so a run
  queued behind a live sweep is cancelled by the next one queued (the
  06:17 schedule included). A cancelled accept moved nothing; dispatch it
  again.
- **Time:** a pair (KAIJU + HARD, base and head) takes about 205 s on
  average and up to 360 s for two coverage decks, so a full job of 16 pairs is
  55 to 96 minutes; its limit is 180 (a job may run 6 h). Those are 20 games:
  `games` scales the time, so above 20 a job holds fewer pairs (3 at 100), no
  more than let the last one still start inside `SIM_BUDGET` with every earlier
  one at its slowest; the planner refuses more than 200, and a plan of more
  than 256 jobs (GitHub's matrix limit): dispatch with fewer games.

## Acceptance

When a ticket's sim diff counts as done: the default run is `--tier auto`
(= smoke, § Smoke tier), plus any explicit pair the change needs (an
engine-only change wants decks that exercise it, § Decks: smoke runs
control only, so add a `--pair` / `--pairs-file` when control does not fire
the rule). Done means: a
STATUS 0, 2 (with the card's unit-test-only reason), or 3 as below, or a
traced STATUS 1; 0 SCRIPT ERRORs; and every changed card exercised (or a
unit-test-only reason, per `CODING_STANDARDS.md` § Evidence). The broad
safety net is the nightly sweep, not the ticket.

- **No behaviour change intended** (a refactor, tooling): `STATUS: 0`.
- **Intended behaviour change**: `STATUS: 1` is done when the ticket report
  traces each changed pair to the fixed code path (from its `TRACE`,
  `SPLIT:` and `EVENTS:` lines), the run shows 0 SCRIPT ERRORs, 0 invariant
  breaks and 0 KAIJU plan divergences (`kaiju_diverged`), and every control pair
  (`pairs/control.txt`) is identical. One known exception: a Bloody
  Chainsaw (EBP02-073) change — its card script or the bot's Chainsaw
  heuristics — moves `cov_counter_rules|king_ghidorah` (`king_ghidorah.deck`
  runs it); trace that pair like any other.
- **`STATUS: 3` (log-only)**: done for a ticket whose stated change is
  logging (log tokens, log text, game-log entries); cite the listed `log:*`
  deltas. Any other ticket treats it like `STATUS: 1`: trace it. A logging
  ticket that gets `STATUS: 1` still needs the trace — a moved `ability:`,
  `passive:`, `passive_kind:` or signal count is behaviour, not logging.
- **`STATUS: 2` (UNEXERCISED)**: add a pair or a `cov_*.deck` (§ Decks) and
  rerun. (A card whose only change is defaulted trailing parameters on
  `bot_*` hooks — the case #80 accepted by hand — is no longer flagged:
  `card_coverage.py` classes it **inert** (§ Seed-matched behavioral diff) since
  hunterdurbin/godzilla-sim-issue-tracker#95.)
