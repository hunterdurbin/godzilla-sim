# Coding standards (review)

Judgement calls a reviewer checks on a diff. Anything a pattern can catch is
a check in `scripts/tools/` instead (see its README) and does not belong here.

## Card scripts and engine primitives

- **Behaviour changes are named in the PR.** A card migration or engine
  change that alters what a player sees or what fires lists it: a prompt
  that appears or disappears, a reveal shown differently, a trigger or
  signal that now fires (or stops firing). "Refactor, no behaviour change"
  is a claim the diff must support.
- **A primitive's docstring is its contract.** It says where the card must
  already be (removed from its source by the caller, or taken out by the
  primitive), which GameEvents / EffectHandler signals it emits, which
  triggers it fires, and whether it prompts. `PlayerState` `*_changed`
  signals come from the mutators it calls (`scripts/core/README.md`
  § Contracts), so they go unlisted. A new primitive without that is
  incomplete.
- **Moved calls keep their contracts true.** When a diff moves a call to
  the other side of an operation, or gives a state field a new sole
  writer, the docstrings that describe that order or name the old callers
  (the callee's, the mutator's) are updated in the same diff, and the PR's
  stated reason for the move matches what the code did before it.
- **A primitive serves the intent, not one card.** Its name and parameters
  read as card text ("place cards under your monster"), and the effects
  primitives table (`scripts/effects/PRIMITIVES.md`) gains a row for it.
- **Rule-number citations.** Engine code implementing a comprehensive-rules
  clause cites the number (`10.4.3`) so the next reader can look it up.
- **Rulings match.** A diff that changes a card's behaviour — its script, or
  an engine change whose tests or ticket name the card — is checked against
  that card's rulings (`grep -A2 '<card id>' comprehensive_rules/qa.txt`):
  the behaviour agrees with each one, and a test pinning an edge case cites
  its Q number. Where the English wording decides the outcome, the Japanese
  originals rule (`qa-ja.txt`, `rules-ja.txt`; ids drop the `E`).

## Game log

- **A log line never depends on hidden information.** Whether an entry is
  emitted, and what it says, is decided only from public areas and what an
  effect revealed (GLOSSARY: Public area, Hidden area, Log entry). A
  condition that reads a hand, deck or monster deck to decide whether to log
  leaks that area to the opponent, even when the line names no hidden card
  (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).

## Evidence

- **Sim evidence covers the changed cards.** The per-ticket sim is the smoke
  run (`--tier auto`); the broad KAIJU + HARD sweep is the nightly job
  (`tests/sim/README.md` § Nightly sweep), not a ticket's burden. For
  card-script changes, the `run_sim_diff.sh` output shows each changed card resolving or its
  passive applying on the head side, or the PR says why it can't (no deck
  plays it and a unit test covers it). For an engine rule change, the PR cites
  the `EVENTS:` count (`ability:<card>` or a rule event) that shows the
  rule fired; identical results with that count unmoved are no evidence.
- **Every seed-matched sim difference is explained.** A differing
  `[SimResult]` line, or a game listed under `SPLIT:`, needs a cause in the
  PR (start from its `from` turn): a rule now applied, a trigger
  that now fires, or bot RNG drawn in a different order (adding or removing
  a prompt the bot answers with a shuffle or `randi()` shifts every later
  draw in that game).
- **Tests assert the behaviour the PR claims.** A newly firing trigger or
  emitted signal has an assertion, not just a passing suite.
