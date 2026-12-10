# .github/scripts

Helpers that GitHub Actions workflows call. Each one is tested by a self-test in `scripts/tools/`, which `run_checks.sh` runs.

| File | Called by | Role | Self-test |
|---|---|---|---|
| `nightly_accept_check.py` | `nightly-sim.yml`, plan job | The `tested_run` gate (hunterdurbin/godzilla-sim-issue-tracker#149). Given a red run's API JSON, the default-branch head and the `sim-nightly` tag, it prints the head that run swept, or exits 1 with the reason. It accepts only a completed, failed Nightly Sim run whose sweep legs all ran, and whose head is on main and strictly past the tag. The operator steps are in `tests/sim/README.md` § Nightly sweep. | `scripts/tools/check_nightly_accept.py` |
