---
status: accepted
---

# All Together resolves "your opponent" from a per-card opponent scope

The engine has exactly one opponent per player: `EffectContext.opponent` is `players[1 - owner_id]`. 202 card scripts read it at 412 sites. At an All Together table (three or more players, hunterdurbin/godzilla-sim-issue-tracker#211) "your opponent" has three meanings, taken from the β rules sheet's "Other Special Handling":

- **Target picks** ("<Destroy> 3 of your opponent's rank 4 or lower battle cards"): each card picked may belong to any eligible opponent. The sheet's Ex. ③ for EBP02-071, in the Japanese that settles the wording: 「各対戦相手の等級4以下の交戦カードを、1枚ずつ合計3枚破壊することができる」.
- **Player-directed effects** ("your opponent discards…"): one opponent per effect, for the whole effect. On an opponent's turn it is the turn player, in your counter phase the counter opponent, otherwise the effect controller chooses at resolution.
- **Unselective sweeps** ("all battle cards of both players"): every opponent, on any player's turn (AT-6.2; Ex. ①, EBP01-033), and in a counter phase only the counter opponent (AT-5.4.2).

We decided that each card carries an **opponent scope** in a data table, `SINGLE`, `PICK_ANY` or `EACH`, assigned by a human-approved card ledger. The engine resolves `ctx.opponent` to one player before a `SINGLE` effect resolves, so those scripts stay unchanged. Only `PICK_ANY` and `EACH` scripts move to pool-aware primitives over `ctx.opponents`. Cards that fit no scope are banned at the All Together table until a ruling exists.

We rejected making every card script pool-aware. It touches all 202 scripts, and each one would re-decide the same three-way question in code instead of in one reviewable table.

**Consequences:** at a Head-to-head table the opponent pool always holds exactly one player, so every scope collapses to today's behaviour. A Head-to-head sim diff against `main` must stay identical; that is the check on this invariant. Continuous effects, opponent watchers and `<Opponent's Turn>` are not scoped per card: they apply to every opponent (hunterdurbin/godzilla-sim-issue-tracker#211 row 13). Zone geometry between players is pairwise (hunterdurbin/godzilla-sim-issue-tracker#211 row 9): an effect resolving against opponent X uses the two-player geometry between you and X. When the opponent pool holds one player (an opponent's turn, your counter phase), `ctx.opponent` is that player for every scope, not only `SINGLE`: the scopes differ only over a larger pool (hunterdurbin/godzilla-sim-issue-tracker#421). An unselective sweep chooses no opponent, so the pool does not bound it: it asks `ctx.swept_opponents()`, every opponent on anyone's turn less the isolated players in a counter phase (hunterdurbin/godzilla-sim-issue-tracker#433). A new card needs a scope row before it is legal at an All Together table.
