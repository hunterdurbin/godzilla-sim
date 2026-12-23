# Parallel agents

Rules for an agent working a ticket beside other agents and the user's open
Godot editor. A brief may just say "follow `docs/agents/parallel-agents.md`".
Each rule carries its reason; the commands live in the READMEs linked.

## Your workspace

- **One worktree per ticket**, under `.claude/worktrees/<name>`, on its
  ticket branch (`issue-tracker.md` § Working a ticket). Work, build and
  test only there; another agent's worktree and the main checkout are
  someone else's live tree. The one exception is the merge (§ Merging).
- **A fresh worktree has no import cache**: run `tests/import.sh <godot>`
  before the first headless run (`tests/README.md`), or class names fail to
  resolve.
- **The agent cap is the coordinator's call.** A subagent does not spawn
  more agents unless its brief says so.

## Toolchain

- The Godot binary: `tests/README.md`. `godot` is only a zsh alias, absent
  in agent shells.
- macOS has no `timeout` and no `jq`: let the runners bound their own runs
  (they poll their logs and kill their own PIDs) and parse JSON with
  `python3`.
- Headless Godot can wedge at exit: poll the log for the verdict line and
  `kill -9` the PID you started, rather than waiting on the exit.

## Logs: one path per run

The unit runner, the harness runners and the verify wrappers each write to
a fresh `mktemp` path and print it. Read the logs there. When you redirect
a runner's stdout, give it a file in a folder of your own (your brief's log
folder, or `mktemp -d`), never a fixed name in a shared scratchpad: two
agents writing one `unit.log` read each other's results, and one killed its
own run that way.

## Harness ports

Leave `PORT` unset when runs may overlap (`tests/harness/README.md`).

## Processes

Kill only the PIDs you started, with `kill -9 <pid>`. Never `pkill` or
`killall` by pattern: the user's Godot editor and the other agents' runs
match the same pattern.

## Git

- **Undo an edit with the inverse edit.** `git checkout <file>` and
  `git restore` wipe every uncommitted change in the file, including fixes
  that are not yours to lose.
- **Commit WIP to the ticket branch instead of stashing.** The user keeps
  WIP stashes; a stash plus pop that stashed nothing pops theirs into your
  tree.
- **Rebase rule** (user decision, 2026-12-22): never rebase or amend a
  commit that is pushed or merged into a `feat/*` branch. Restacking a
  local, unmerged stack is allowed (§ Restacking a stack of ticket
  branches).
- **Trigger map:** never run `generate_trigger_map.sh`, or commit, while a
  headless game runs in your tree (CLAUDE.md § Codegen & data invariants).
- **Commit, push, merge, open PRs and comment on the tracker only when your
  brief says so.** The user approves each outward action, and an approval
  does not carry over to follow-up work.

## Restacking a stack of ticket branches

A stack is ticket branches built on each other (`ticket/a` <- `ticket/b` <-
`ticket/c`). Restack to fix an early branch or to catch up with a moved
`feat/*`, only while every branch in it is local and unmerged (§ Git, rebase
rule). Local git is 2.39, where `--autosquash` works only with `-i`, and you
cannot run an interactive editor, so always use:

    GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash --update-refs <base>

`<base>` is the `feat/*` branch (or `main` for a lone stack); run it with the
stack's tip checked out. `--update-refs` moves every branch in the stack, not
only the tip. Fixing an early branch: stay on the tip, commit the fix with
`git commit --fixup=<sha of the commit to fix>`, then run the line above.

- **Free every stack branch first.** A branch checked out in another
  worktree is skipped without an error and is left on the old commits. Check
  `git worktree list` first, and that each branch tip moved afterwards.
- **Resolve a conflict as it stops you**, then `git rebase --continue`;
  `git rebase --abort` returns every branch to where it was.
- **Check every commit afterward.** A restack skips the pre-commit hook:
  `scripts/tools/check_each_commit.sh <feat>..<tip> [<godot>]`
  (hunterdurbin/godzilla-sim-issue-tracker#290, `scripts/tools/README.md`).
- **Merge in stack order** with `merge_ticket.sh` (§ Merging). Once a branch
  is merged or pushed it is off limits to this section.

## Merging

Merge only with `scripts/tools/merge_ticket.sh`
(`issue-tracker.md` § Merging a ticket into a feat/* branch). It runs where
the `feat/*` branch is checked out: the
`.claude/worktrees/feat-maintainability` worktree for that track, never
your ticket worktree. When your brief does not hand you the merge, it is
the coordinator's job.

1. Catch the ticket branch up with the `feat/*` branch first (merge it in),
   so any conflict is resolved in your ticket worktree.
2. On "moved while the suite ran", rerun the merge; catch up again only if
   the rerun then conflicts.
3. On a refusal over one failing test, rerun with `MERGE_TICKET_KEEP=1` and
   run that suite alone in the kept worktree
   (`tests/run_unit_tests.sh <godot> <suite>`) before debugging: a lone
   failure may be a flake or a race with another run.

## User data

Godot's `user://` (`~/Library/Application Support/Godot/app_userdata/Unofficial Godzilla Sim/`)
is the user's real game data. The game keeps the 50 most recent replays and
saves, so every run that writes one there deletes one of the user's oldest,
permanently.

**Work from a worktree, never the main checkout.** Every agent tree gets
its own user dir through an untracked `override.cfg`
(`tests/agent_user_dir.sh`, hunterdurbin/godzilla-sim-issue-tracker#306):
the test, verify, harness, sim, import, check and merge runners make sure of
it before Godot starts and print `agent user dir: <path>`. Before a Godot
you start yourself (a `tests/ui/` scene, a driver scene), run
`tests/agent_user_dir.sh`. Never export from a worktree. Rules, opt-out and
`--prune`: `tests/README.md` § User data.

## Hand-back

End with one report to your caller holding:

- the branch, the commit SHA(s), and whether anything is uncommitted;
- each check run and its verdict line (`HARNESS PASS`, the unit summary,
  `run_checks.sh`'s result), with the log path;
- any `DESIGN QUESTION:` with options and a recommendation;
- what is left undone, and anything you started that is still running
  (PIDs, monitors).
