# .github/scripts

Helpers that GitHub Actions workflows call. Each one is tested by a self-test in `scripts/tools/`, which `run_checks.sh` runs.

| File | Called by | Role | Self-test |
|---|---|---|---|
| `nightly_accept_check.py` | `nightly-sim.yml`, plan job | The `tested_run` gate (hunterdurbin/godzilla-sim-issue-tracker#149). Given a red run's API JSON, the default-branch head and the `sim-nightly` tag, it prints the head that run swept, or exits 1 with the reason. It accepts only a completed, failed Nightly Sim run on main with every part of every sweep listed and past its sim step, a result for every planned pair and the coverage judged, and whose head is on main and strictly past the tag. The operator steps are in `tests/sim/README.md` § Nightly sweep. | `scripts/tools/check_nightly_accept.py` |
| `nightly_sim_plan.py` | `nightly-sim.yml`, plan and coverage jobs | `plan` splits the sweeps into jobs of at most 16 pairs, fewer above 20 games ("changed" without the pairs a set file holds), and scales `SIM_TIMEOUT` with the games, refusing a matrix over 256 jobs; `results` names a job or pair without a result; `verdict` judges the changed cards' coverage over every job's evidence (`tests/sim/README.md` § Nightly sweep). | `scripts/tools/check_nightly_plan.py` |
