# Issue tracker: GitHub (separate repo)

Issues and specs for this project live as GitHub issues in a **separate repo**,
`hunterdurbin/godzilla-sim-issue-tracker` — not in the code repo
`hunterdurbin/godzilla-sim`. Use the `gh` CLI for all operations, and **always
pass `--repo hunterdurbin/godzilla-sim-issue-tracker`**: `gh` otherwise infers
the repo from `git remote`, which points at the code repo.

In the commands below, `$ISSUES` means `hunterdurbin/godzilla-sim-issue-tracker`.

## Conventions

- **Create an issue**: `gh issue create --repo $ISSUES --title "..." --body "..."`. Use a heredoc for multi-line bodies.
- **Cite grilling decisions by their decision-table row**: write `#11 row 7` (the parent ticket's table, row number) inside the tracker; in the code repo (comments, docs, commit messages) write `hunterdurbin/godzilla-sim-issue-tracker#11 row 7` (`scripts/tools/check_tracker_refs.py`). `Q<n>` is reserved for official rulings in `comprehensive_rules/qa.txt`, which agents grep by that number.
- **Judge a new issue for the release**: when you open one, add `critical:unstable` or `critical:stable` if it is release-critical, and end the body with its `Release:` line (`releasing.md` § Release-critical tickets). Tracks are exempt.
- **Read an issue**: `gh issue view <number> --repo $ISSUES --json number,title,body,labels,comments`.
- **List issues**: `gh issue list --repo $ISSUES --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'` with appropriate `--label` and `--state` filters.
- **Make an issue a sub-issue of a parent**: `gh issue create --repo $ISSUES --parent <parent> ...`, or `gh issue edit <parent> --repo $ISSUES --add-sub-issue <child>` afterwards (`gh` 2.94+). Older `gh`: `gh api --method POST repos/$ISSUES/issues/<parent>/sub_issues -F sub_issue_id=<child-db-id>` (database id, as in **Blocking** below). Without sub-issues, put `Part of #<parent>` at the top of the child body.
- **Comment on an issue**: `gh issue comment <number> --repo $ISSUES --body "..."`
- **Apply / remove labels**: `gh issue edit <number> --repo $ISSUES --add-label "..."` / `--remove-label "..."`
- **Close**: `gh issue close <number> --repo $ISSUES --comment "..."`

## Referencing code

Code, commits, and PRs live in `hunterdurbin/godzilla-sim`. A bare `#123`
inside an issue refers to the issue tracker repo, so reference code with
fully-qualified links: `hunterdurbin/godzilla-sim#240` for a PR, or a full
commit URL.

The same holds in the other direction: in a PR body or commit message in the
code repo, a bare `#7` means code-repo PR #7, so write
`hunterdurbin/godzilla-sim-issue-tracker#7`.

## Tracks: which ticket next

Open work is grouped into **tracks**: a parent issue labelled `track`, whose
sub-issues are the queue, worked in sub-issue order. All open tracks:
<https://github.com/hunterdurbin/godzilla-sim-issue-tracker/issues?q=is%3Aissue+is%3Aopen+label%3Atrack>.

- **Next ticket**: `python3 scripts/tools/next_ticket.py <track>` (track =
  parent number or a piece of its title, e.g. `bot`); with no argument it lists
  the tracks and each one's next ticket. The next ticket is the first open
  sub-issue labelled `ready-for-agent` with no open blocker and no assignee;
  when there is none it prints why each one waits and exits 1. `--claim`
  assigns it to you (the claim, as in **Wayfinding operations**).
- **Order** lives in the parent's sub-issue order: drag to reorder on GitHub,
  or `gh api --method PATCH repos/$ISSUES/issues/<parent>/sub_issues/priority
  -F sub_issue_id=<db-id> -F before_id=<db-id>`. A hard "must wait" between
  tickets is a native blocking edge (**Blocking** below), not just order;
  the script reads only native edges, never a `Blocked by:` body line.
- **New ticket**: add it as a sub-issue of its track (see **Make an issue a
  sub-issue of a parent**). New track: an issue titled `Track: <area>`,
  labelled `track`.
- Untriaged tickets sit in a track but are skipped until `/triage` makes them
  `ready-for-agent`; `ready-for-human` ones are skipped for agents.

## Working a ticket

1. **Check blockers.** A ticket with an open blocker waits:
   `gh api repos/$ISSUES/issues/<n> --jq .issue_dependencies_summary.blocked_by`
   (see **Blocking** below).
2. **Branch per ticket.** Each ticket gets its own branch
   (`ticket/<n>-<slug>`) off `origin/main` (run `git fetch origin` first).
   Branch off a `feat/*` branch only when the ticket can't be played on its
   own (§ Landing: main by default). Beside other agents, work it in its own
   worktree per `parallel-agents.md`.
3. **Implement and review.** After implementing, run
   `mattpocock-skills:code-review` (standards + spec, against the ticket).
   Judgement rules live in `CODING_STANDARDS.md`; mechanical ones are checks
   in `scripts/tools/`. When game, engine, bot or card code changed, run the
   sim diff after the design questions are settled and the review fixes are
   in, not before the review: a run started earlier is wasted whenever the
   review changes code. Iterate on the unit tests until then; the one sim
   per ticket is the smoke, `--tier auto` (HARD, 5 games, the changed cards'
   pairs plus control), in the background (`tests/sim/README.md` § Smoke tier,
   auto tier and pairs). Its verdict is read per § Acceptance there. The broad
   KAIJU + HARD sweep is not a per-ticket step: the nightly job runs it on
   `main` (`tests/sim/README.md` § Nightly sweep).
   Before calling a ticket of stacked commits or branches done (and after
   any rebase, restack (`parallel-agents.md` § Restacking a stack of ticket
   branches) or `--no-verify` amend, which skip the pre-commit
   hook), check every commit, not only the tip:
   `scripts/tools/check_each_commit.sh <base>..<ticket-tip> [<godot>]`
   (`<base>` is the branch the stack was cut from; `scripts/tools/README.md`).
   It costs about one `run_checks.sh` per commit.
4. **Stop on a `DESIGN QUESTION`.** When the ticket leaves a decision that is
   the user's (a rules interpretation, a behaviour change with trade-offs,
   scope), stop and report `DESIGN QUESTION:` with the options and your
   recommendation.
5. **Grill, fix, gate.** Grill with the user, apply the review fixes, then
   run the playable gate (§ Playable gate).
6. **PR to `main`.** The body closes its tickets (§ Closing tickets on
   merge) and carries the playable-gate results table. Watch CI in the
   foreground: `gh pr checks <n> --watch` (`main` requires it; auto-merge is
   disabled; never admin-merge). Then, per § Roles:
   `gh pr merge <n> --squash --delete-branch` for a ticket,
   `gh pr merge <n> --merge --delete-branch` for a `feat/*` PR. Before
   merging, run the built-in `/code-review` (skill `code-review`,
   correctness).

## Roles

The coordinator delegates all ticket work to subagents. A subagent opens its
PR and never merges it. The coordinator merges any PR (squash for a ticket,
merge commit for a `feat/*` PR) only after CI is green and the user says OK.

## Landing: main by default

Tickets land on `main` by PR
(hunterdurbin/godzilla-sim-issue-tracker#257, decision:
https://github.com/hunterdurbin/godzilla-sim-issue-tracker/issues/257#issuecomment-7996397205).
Use a `feat/*` branch only when a ticket can't be played on its own (it needs
sibling tickets before the game is playable). Then:

- Tickets branch off the `feat/*` branch and merge into it with
  `merge_ticket.sh` (§ Merging a ticket into a feat/* branch). Push only the
  `feat/*` branch (`git push origin <feat>`): the `ticket/*` branches stay
  local, and pushing opens no PR and runs no CI.
- Open the `feat/*` PR to `main` as soon as the playable gate passes, not
  when the track finishes. Merge it with a **merge commit**, not a squash, so
  the ticket commits stay.
- Once it merges, later tickets of the track branch off `origin/main` again.

## Playable gate

Run after the review fixes and before the PR. Put the results table (one row
per item run: command, pass or fail) in the PR body. A `feat/*` PR always
runs the full set; a docs-only PR runs only the checks row.

| Item | Command / owner | When |
|---|---|---|
| Unit | `tests/run_unit_tests.sh` (`tests/README.md`) | Always |
| UI | `tests/ui/run_ui_tests.sh <godot>` and `tests/ui/run_lesson_playthroughs.sh <godot>` (`tests/README.md` § UI tests) | Always |
| Checks | `scripts/tools/run_checks.sh <godot>` | Always |
| Harness, pilot, listen | `tests/harness/README.md` (it covers keeping the Mac awake) | Session, server or board code changed, the RPC surface included |
| Headful smoke | `.claude/skills/verify/smoke.sh` (the `verify` skill) | Anything under `scenes/` changed |
| Bot self-play | sim diff, no new crashes or stalls (`tests/sim/README.md` § Acceptance) | Engine, cards, rules or bot changed |

For a lone ticket, the bot self-play row is step 3's per-ticket sim; a
`feat/*` PR gets the full sim diff. The user's own playtest is optional.

## Closing tickets on merge

A ticket closes when its PR merges to `main`, and only then: the PR body
carries a closing keyword with the fully-qualified reference, one per
finished ticket: `Closes hunterdurbin/godzilla-sim-issue-tracker#N`.
"Implements", "Part of" or a bare `#N` leave it open. A PR that finishes no
ticket (docs, tooling, a partial step) puts `Tracker: none` on its own line.
The `PR Tracker Link` check (`scripts/tools/check_pr_tracker_link.py`)
enforces this and re-runs when the body is edited; it also warns on a bare
`#N`. Run it on the body file before `gh pr create`:
`python3 scripts/tools/check_pr_tracker_link.py < body.md`.

- A ticket merged into a `feat/*` branch stays open. The `feat/*` PR carries
  a `Closes` line for each of its tickets.
- A track closes through `Closes hunterdurbin/godzilla-sim-issue-tracker#<track>`
  on the PR that lands its last ticket.
- Close by hand only a non-track parent (`Part of #N`), once its last child
  is closed: `gh issue close <parent> --repo $ISSUES --comment "..."`.

`next_ticket.py` reads blockers from native edges, so a blocked ticket waits
until its blocker's PR merges to `main`. That is intended.

## Merging a ticket into a feat/* branch

Several tickets can land on one `feat/*` branch before its PR to `main`, and
CI runs only on that PR — so a ticket that breaks the suite would surface
tickets later. Merge each ticket branch with

    scripts/tools/merge_ticket.sh <ticket-branch> [<godot>]

run in the tree where the `feat/*` branch is checked out, never a bare
`git merge`. It merges `--no-ff` in a temporary worktree, imports it, runs the
full unit suite and `scripts/tools/run_checks.sh` there (Godot never touches
your tree, so an open editor is fine — but it shares user://, so don't play
from the editor meanwhile), and fast-forwards the feat branch to that tested
merge commit only when both pass. A conflict, a failing suite or check, a dirty tree (modified or
staged tracked files) or a non-`feat/*` branch refuses the merge and leaves the
feat branch as it was. The one conflict it resolves itself is generated
`translations/*.translation` files alone (their CSV merged cleanly): it
regenerates them from the merged CSV and goes on. The run takes a minute or
two; don't commit on the feat branch meanwhile (the script refuses if the branch moved).

## Pull requests as a triage surface

**PRs as a request surface: no.** _(PRs live in the code repo
`hunterdurbin/godzilla-sim`, not the issue tracker. Set to `yes` only if
external PRs there should be triaged as requests; `/triage` reads this flag.)_

When set to `yes`, PRs run through the same labels and states as issues, using
the `gh pr` equivalents against `hunterdurbin/godzilla-sim`:

- **Read a PR**: `gh pr view <number> --repo hunterdurbin/godzilla-sim --comments` and `gh pr diff <number> --repo hunterdurbin/godzilla-sim` for the diff.
- **List external PRs for triage**: `gh api --paginate 'repos/hunterdurbin/godzilla-sim/pulls?state=open' --jq '.[] | select(.author_association | IN("OWNER","MEMBER","COLLABORATOR") | not) | {number, title, author: .user.login, author_association, labels: [.labels[].name]}'`.
- **Comment / label / close**: `gh pr comment`, `gh pr edit --add-label`/`--remove-label`, `gh pr close` (each with `--repo hunterdurbin/godzilla-sim`).

## When a skill says "publish to the issue tracker"

Create a GitHub issue in `hunterdurbin/godzilla-sim-issue-tracker`.

## When a skill says "fetch the relevant ticket"

Read it as in **Read an issue** above.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a single issue with **child** issues as tickets.

- **Map**: a single issue labelled `wayfinder:map`, holding the Notes / Decisions-so-far / Fog body. `gh issue create --repo $ISSUES --label wayfinder:map`.
- **Child ticket**: an issue linked to the map as a GitHub sub-issue (see **Make an issue a sub-issue of a parent**). Where sub-issues aren't enabled, add the child to a task list in the map body and put `Part of #<map>` at the top of the child body. Labels: `wayfinder:<type>` (`research`/`prototype`/`grilling`/`task`). Once claimed, the ticket is assigned to the driving dev.
- **Blocking**: GitHub's **native issue dependencies**, the canonical, UI-visible representation. Add an edge with `gh api --method POST repos/$ISSUES/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`, where `<blocker-db-id>` is the blocker's numeric **database id** (`gh api repos/$ISSUES/issues/<n> --jq .id`, _not_ the `#number` or `node_id`). GitHub reports `issue_dependencies_summary.blocked_by` (open blockers only, the live gate). Where dependencies aren't available, fall back to a `Blocked by: #<n>, #<n>` line at the top of the child body. A ticket is unblocked when every blocker is closed.
- **Frontier query**: list the map's open children (`gh issue list --repo $ISSUES --state open`, scoped to the map's sub-issues / task list), drop any with an open blocker (`issue_dependencies_summary.blocked_by > 0`, or an open issue in the `Blocked by` line) or an assignee; first in map order wins.
- **Claim**: `gh issue edit <n> --repo $ISSUES --add-assignee @me`, the session's first write.
- **Resolve**: `gh issue comment <n> --repo $ISSUES --body "<answer>"`, then `gh issue close <n> --repo $ISSUES`, then append a context pointer (gist + link) to the map's Decisions-so-far.
