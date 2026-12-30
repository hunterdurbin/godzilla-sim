# All Together opponent-scope ledger

Draft for review (hunterdurbin/godzilla-sim-issue-tracker#215). At an All
Together table "your opponent" can mean three things, so every card with an
effect script gets an **opponent scope** here
(`docs/adr/0011-all-together-opponent-scope-per-card.md`). This file is the
source. `opponent_scope.gd` next to it and the summary below are generated
from the rows. The engine reads the scopes (`EffectModule.resolve_opponent`,
`scripts/effects/README.md`); no ban is enforced yet.

Edit a row, then run
`python3 scripts/tools/check_all_together_ledger.py --write`.
`scripts/tools/run_checks.sh` runs the same script without `--write`. It
fails when a scripted card in `scripts/cards/sets/` has no row or two rows,
when a `ruled` row has no ruling or a `banned` row no reason, or when the
generated parts are stale.

"Row N" below always means `hunterdurbin/godzilla-sim-issue-tracker#211 row N`.
`AT-n` cites the β rule sheet (`comprehensive_rules/all_together/`).

## Columns

- **Scope**: who "your opponent" is for the card's effects.
  - `SINGLE`: player-directed. One opponent for the whole effect: the turn
    player on an opponent's turn, the counter opponent in your counter phase,
    otherwise chosen by the effect's controller at resolution, or at targeting
    if it targets (rows 6, 7). Each copy of a 【When Invading】 ability picks
    its own opponent (AT-6.2.2).
  - `PICK_ANY`: target picks. Each card picked may belong to any opponent in
    the pool (row 6; AT-6.2.3, JA 「1枚ずつ合計3枚」).
  - `EACH`: every opponent, with no choice. A sweep of each player's cards
    covers every player on anyone's turn (row 6; AT-6.2); a card that says
    "your opponent" reads the pool.
  - `NONE`: no opponent anywhere in the card's text.
- **Status**: `works` (the scope and rows 6–18 settle the card), `ruled`
  (needs the proposed All Together ruling in the last column), `banned`
  (too ambiguous for N players; the last column says why).
- **Flags**: the cards the ticket asks to surface, listed again in the
  summary. A flag alone does not make a row `ruled`: a row stays `works` when
  a decision row already settles the flagged reading.
  - `LOSE`: makes a player lose or win the game (row 18).
  - `RANKUP`: counters a monster card, so a monster that cannot rank up only
    retreats and the effect's controller scores the counter points (rows 11, 17).
  - `COUNT`: counts or compares against "your opponent". Dominate and "the
    zone your opponent's monster card is in" comparisons are settled by row 14.
  - `GEOM`: uses a column, a same-numbered zone, left/right, or the
    adjacency of the two zone 8s (4.4.5.2) relative to an opponent. Settled
    pairwise by row 9: the geometry between you and the opponent the effect
    resolves against.
- **Deciding text**: the phrase of the English card text that decided the
  scope; `—` when the text names no opponent.

## How the scope was decided

The card text decides, not the script. The opponent pool is all opponents on
your own turn, only the turn player on an opponent's turn, and only the
counter opponent in your counter phase (row 6).

1. "*N* of your opponent's … cards", "an opponent's monster card",
   "any number of your opponent's battle cards …": a target pick, `PICK_ANY`.
2. "Your opponent discards / draws …", "reduce / set your opponent's
   【Rage】", "advance / retreat your opponent's monster card",
   "choose 1 of your opponent's zones", and conditions on "your opponent's"
   board: player-directed, `SINGLE`. So is "【Destroy】 **all** of your
   opponent's … battle cards": the Japanese sheet's unselective case is a card
   that affects each player *without choosing an opponent* (AT-6.2,
   「相手を選ばずに」); Ex. ① is 「決着」, "all battle cards of every player". A
   card that says "your opponent" names one opponent, so its sweep covers that
   opponent's cards only.
3. "Both players", "each player", "all battle cards in each player's zones":
   an unselective sweep, `EACH`. It chooses no opponent, so the pool does not
   bound it: every player on anyone's turn, less the isolated players in a
   counter phase (row 6, AT-5.4.2). § Cards that affect each player.
4. Continuous abilities, opponent watchers ("when … by your opponent's
   effect", "whenever your opponent …", "when any monster card invades") and
   【Opponent's Turn】 abilities are not scoped per card: they apply to every
   opponent (row 13). A card whose only opponent references are of this kind
   is `EACH`. A card that also has a resolving effect takes that effect's
   scope, and its hook parts still apply to every opponent.
   "Every opponent" says on whose turns the ability works. When it then
   resolves on "your opponent's" cards, that is the turn player alone, the
   pool on an opponent's turn (AT-6.1.1), and in your counter phase the
   counter opponent (AT-6.1.2).
5. Counter power is read in your counter phase, where the pool holds only the
   counter opponent, so "+X counter power if this card is in the same column as
   your opponent's monster card" and the like are `works`. Threat level can be
   read on your own turn, so a threat level that counts something of "your
   opponent" is `ruled`.
6. When one card mixes scopes in resolving effects (a modal card, or two
   abilities), the row takes the scope of the first or main effect and is
   `ruled`, the ruling giving each part its scope.

The Japanese card text was not fetched for this draft. The cards in the next
section were checked against it since. Other rows whose ruling turns on
English wording need the Japanese checked before the ruling is approved.

## Cards that affect each player

Checked for hunterdurbin/godzilla-sim-issue-tracker#433: every card text that
says "each player", "all players" or "both players", in Japanese
「各プレイヤー」. No card says 「すべてのプレイヤー」 or 「お互い」, and none
sweeps cards without naming whose they are. Such an effect chooses no opponent
(AT-6.2), so its script asks `EffectContext.swept_opponents` (or
`you_and_opponents`) for the players it covers.

| Card | Japanese text | Verdict |
|---|---|---|
| EBP01-004 | 「各プレイヤーの交戦カードをすべて【破壊】する」 | Every player, on anyone's turn: `swept_opponents` (EC-6) |
| EBP01-033 | 「各プレイヤーの交戦カードをすべて【破壊】する」 | Every player (AT-6.2.1): `swept_opponents` |
| EBP03-029 | 「各プレイヤーの交戦カードをすべて【破壊】する」 / 「各プレイヤーは自分の手札を２枚になるよう捨てる」 / 「各プレイヤーの怪獣カードの【怒り】を２減らす」 | Every player, in all three modes: `you_and_opponents`. 【When Invading】, so on your own turn only |
| EBP05-005 | 「あなたの撃退フェイズ開始時、…各プレイヤーの《ゴジラ》を持たない交戦カードをすべて【破壊】し」 | You and the counter opponent, as it resolves only in your counter phase (AT-5.4.2): `ctx.opponent` is that player |
| ESD03-002 | 「各プレイヤーの等級３以下の交戦カードをすべて【破壊】する」 | Every player, on anyone's turn: `swept_opponents` |
| EBP05-054 | 「各プレイヤーは自分の手札をすべて山札に戻してシャッフルする。その後、相手は手札が３枚になるよう引く」 | `ruled`, unchanged until approved (hunterdurbin/godzilla-sim-issue-tracker#216, hunterdurbin/godzilla-sim-issue-tracker#225): the return affects each player, the draw is "your opponent" |
| ESD03-008 | 「各プレイヤーは自分のエリアにいる交戦カードを1枚選び、それら以外の交戦カードをすべて【破壊】する」 / 「相手は自分の手札を２枚になるよう捨てる」 | `ruled`, unchanged until approved (hunterdurbin/godzilla-sim-issue-tracker#216, hunterdurbin/godzilla-sim-issue-tracker#225): the destroy affects each player, the discard is "your opponent" |

## EACH scripts that read `ctx.opponent`

Checked for hunterdurbin/godzilla-sim-issue-tracker#421. `ctx.opponent` is
the pool's one player on an opponent's turn and in your counter phase, and
the opponent an event or a hook names; on your own turn it is only the
previous player, so an `EACH` script may read it where one of these reasons
holds. Reads through `is_in_opponent_monster_column` and
`ctx.get_opponent_column_zones_with_cards` count too.

| Reason it is right | Cards |
|---|---|
| Resolves only on an opponent's turn: the turn player | EBP01-006, EBP02-029, EBP02-070, EBP03-028, EBP04-001, EBP04-009, EBP04-075, EBP05-053, EFC01-006, ESD03-003 |
| Read when your monster is countered: the turn player | EBP02-027, EBP04-031, EBP04-032 |
| Counter power, counted in your counter phase: the counter opponent (a projection before that phase: hunterdurbin/godzilla-sim-issue-tracker#321) | EBP01-056, EBP01-071, EBP02-015, EBP02-016, EBP02-060, EBP02-067, EBP02-068, EBP03-040, EBP03-053, EBP03-056, EBP04-054, EBP04-065, EBP04-069, EBP04-070, EBP04-071, EBP05-044, ESC01-001, ESD02-012 |
| Resolves only in your counter phase: the counter opponent, the others being isolated (AT-5.4.2) | EBP05-005 |
| The engine names the opponent the event or hook is about | EBP02-068, EBP04-002, EBP04-005, EBP04-028, EBP04-056, EBP05-041, EBP05-045 |
| "By your opponent's effect": the engine names the opponent whose effect it was | EBP01-059, EBP04-052, EBP05-038 |

Open: these `ruled` rows still read the previous player on your own turn.
Their ruling waits for approval (hunterdurbin/godzilla-sim-issue-tracker#216,
hunterdurbin/godzilla-sim-issue-tracker#225): EBP01-080, EBP02-045,
EBP02-051, EBP02-060 (its 【Revenge】), EBP03-053 (its protection), EBP04-023,
EBP05-054, ESD02-006, ESD03-008.

## Summary

<!-- BEGIN SUMMARY: generated by python3 scripts/tools/check_all_together_ledger.py --write; do not edit by hand -->

**461 cards** with an effect script, one row each.

| Scope | works | ruled | banned | Total |
|---|---:|---:|---:|---:|
| SINGLE | 106 | 10 | 0 | 116 |
| PICK_ANY | 35 | 8 | 0 | 43 |
| EACH | 92 | 13 | 0 | 105 |
| NONE | 197 | 0 | 0 | 197 |
| **Total** | **430** | **31** | **0** | **461** |

### Flags

| Flag | Marks | Count | Cards |
|---|---|---:|---|
| LOSE | makes a player lose or win the game (row 18) | 2 | EBP03-013, EBP04-089 |
| RANKUP | counters a monster, so a monster that cannot rank up only retreats (rows 11, 17) | 2 | EBP02-012, EBP04-027 |
| COUNT | counts or compares against "your opponent" (row 14 for Dominate and comparisons) | 29 | EBP01-056, EBP02-045, EBP02-051, EBP03-053, EBP04-016, EBP04-017, EBP04-018, EBP04-019, EBP04-023, EBP04-031, EBP04-032, EBP04-054, EBP04-062, EBP05-001, EBP05-005, EBP05-028, EBP05-030, EBP05-036, EBP05-042, EBP05-044, EBP05-050, EBP05-055, EFC01-004, ESD02-006, ESD03-003, ESD03-007, ESD04-001, ESD04-004, ESD05-003 |
| GEOM | uses a column, a same-numbered zone, left/right or zone 8 adjacency relative to an opponent (row 9) | 56 | EBP01-006, EBP01-010, EBP01-011, EBP01-021, EBP01-045, EBP01-056, EBP01-071, EBP01-072, EBP02-008, EBP02-015, EBP02-016, EBP02-029, EBP02-055, EBP02-057, EBP02-060, EBP02-068, EBP02-073, EBP02-078, EBP03-008, EBP03-009, EBP03-035, EBP03-040, EBP03-041, EBP03-047, EBP03-053, EBP03-056, EBP03-072, EBP03-073, EBP03-078, EBP04-001, EBP04-002, EBP04-005, EBP04-009, EBP04-013, EBP04-023, EBP04-051, EBP04-056, EBP04-062, EBP04-065, EBP04-069, EBP04-070, EBP04-071, EBP04-075, EBP04-084, EBP05-041, EBP05-044, EBP05-056, EBP05-066, EPR-004, EPR-005, EPR-014, ESC01-001, ESD01-007, ESD01-016, ESD02-012, ESD03-003 |

### Ruled: proposed rulings for review (31)

| Card | Name | Scope | Proposed ruling |
|---|---|---|---|
| EBP01-011 | Godzilla(Fest Godzilla) | SINGLE | The trigger checks each opponent pairwise, and the monster advanced is that of an opponent whose column this card entered (the controller picks one if several). |
| EBP01-064 | Godzilla vs. Megaguirus | PICK_ANY | Each mode keeps its own scope: the first mode picks from any opponent, the zone mode hits one zone (and its adjacent zones) of one opponent chosen at resolution. |
| EBP01-080 | Godzilla and Little Godzilla on Birth Island | EACH | The rank reduction applies if any opponent in the pool has a strategy card in play; the protection holds against every opponent's effects (row 13). |
| EBP02-045 | King Ghidorah(1964) | EACH | Read it against the turn player on an opponent's turn (row 6); on your own turn, use the highest-rank monster card among your opponents, as AT-5.3.1 does for the draw. |
| EBP02-049 | King Ghidorah(1991) | PICK_ANY | Each mode keeps its own scope: the destroy mode picks each card from any opponent, the discard mode makes one opponent chosen at resolution discard. |
| EBP02-050 | Mecha-King Ghidorah | PICK_ANY | Each mode keeps its own scope: the destroy mode picks each card from any opponent, the discard mode makes one opponent chosen at resolution discard. |
| EBP02-051 | Mecha-King Ghidorah | EACH | Read it against the turn player on an opponent's turn (row 6); on your own turn, count the opponent with the most unoccupied zones. |
| EBP02-060 | Gigan(2004) | EACH | The 【Revenge】 condition holds if any opponent in the pool has its monster card in zones 1-5; the counter power reads the counter opponent (row 6). |
| EBP03-013 | Godzilla(1995) | EACH | When this would make you lose, the turn player wins the game instead (one winner, row 18); the script's own `1 - owner` must then name the turn player. |
| EBP03-017 | Godzilla(2003) | SINGLE | The discard trigger reduces the Rage of one opponent chosen per trigger (row 7) and checks Rage 0 on that opponent; the 【Enter】 destroy picks from any opponent. |
| EBP03-046 | Land Moguera | PICK_ANY | Each mode keeps its own scope: the destroy mode picks a strategy card of any opponent, the Rage mode reduces one opponent chosen at resolution. |
| EBP03-053 | Super Mechagodzilla | EACH | The protection holds against an opponent's effect while that opponent's Rage is 0; the counter power counts the counter opponent's Rage (row 6). |
| EBP03-066 | Thousand-Year Dragon King Ghidorah | PICK_ANY | The rank reduction applies if any opponent in the pool has 2 or more strategy cards in play; the 【Enter】 destroy picks from any opponent. |
| EBP03-067 | Monster X | SINGLE | Choose one opponent at resolution (row 7), then destroy up to 1 of that opponent's lowest ranked battle cards; ranks are not compared across opponents. |
| EBP04-002 | Godzilla(2004) | EACH | The opponent who discards is the owner of the destroyed battle card, and the column is the one this card shares with that opponent (row 9). |
| EBP04-005 | Godzilla(2004) | EACH | The follow-up destroy hits only the owner of the destroyed battle card, in the column this card shares with that opponent (row 9). |
| EBP04-014 | Godzilla(2002) | SINGLE | Choose one opponent whose Rage is 0 at resolution (row 7) and destroy 1 of that opponent's rank 4 or lower battle cards. |
| EBP04-015 | Godzilla(2003) | SINGLE | Choose one opponent whose Rage is 0 at resolution (row 7) and destroy 1 of that opponent's rank 6 or lower battle cards. |
| EBP04-023 | Godzilla Terrestris | EACH | Read it against the turn player on an opponent's turn (row 6); on your own turn, count the opponent with the most battle cards in this card's column (pairwise, row 9). |
| EBP04-025 | Godzilla Ultima | PICK_ANY | The 【Enter】 destroy picks a strategy card of any opponent; the 【When Invading】 discard makes one opponent per copy discard (AT-6.2.2). |
| EBP04-027 | Gigan(2004) | EACH | On your turn the self-counter scores no counter points; on an opponent's turn the turn player who discarded scores them (read with row 17). |
| EBP04-051 | Super Mechagodzilla | SINGLE | The retreated monster card must belong to an opponent whose monster card shares this card's column (pairwise, row 9), chosen at resolution. |
| EBP04-062 | Anguirus(2021) | SINGLE | Count the battle cards of one opponent chosen at resolution (the turn player on an opponent's turn) in the column that opponent shares with your monster card (row 9). |
| EBP04-089 | Inherited Life | SINGLE | The 15th- and 22nd-card effects each hit one opponent chosen at resolution (row 7), and the 30th card makes you the one winner (row 18). |
| EBP05-039 | Godzilla Jr. | PICK_ANY | The one-card version picks a strategy card of any opponent; the "all" version destroys every strategy card of one opponent chosen at resolution. |
| EBP05-054 | Gaze of Godzilla | EACH | Every player returns their hand, then every opponent draws until they have 3 cards, since "your opponent" refers back to the players the sweep hit. |
| EBP05-057 | Operation Freezing Maser! | PICK_ANY | Each mode keeps its own scope: the zone mode hits one zone (and its adjacent zones) of one opponent chosen at resolution, the other mode picks from any opponent. |
| EBP05-063 | Destruction Beam | SINGLE | Choose one opponent at resolution (row 7), then destroy 1 of that opponent's lowest ranked battle cards; ranks are not compared across opponents. |
| EFC01-004 | Hedorah(2021) | SINGLE | When playing it, choose one opponent in the pool and count that opponent's battle cards. |
| ESD02-006 | Godzilla(1995) | EACH | Read it against the turn player on an opponent's turn (row 6); on your own turn, count the opponent with the most strategy cards in play. |
| ESD03-008 | Humanity's Crime and Punishment | EACH | Every player keeps one battle card, declared from you clockwise (AT-6.3.1), and the discard hits one opponent chosen at resolution (row 7). |

### Banned: for review (0)

None.

<!-- END SUMMARY -->

## Set EBP01

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| EBP01-001 | Godzilla(1954) | NONE | works | — | — | — |
| EBP01-002 | Godzilla(1954) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 5 or lower battle cards` | — |
| EBP01-003 | Godzilla(1954) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 6 or lower battle cards` | — |
| EBP01-004 | Godzilla(1954) | EACH | works | — | `<Destroy> all battle cards in each player's zones` | — |
| EBP01-005 | Godzilla(1955) | SINGLE | works | — | `Your opponent discards cards until they have 4 cards` | — |
| EBP01-006 | Godzilla(1974) | EACH | works | GEOM | `<Opponent's Turn> ... all of your opponent's rank 5 or lower battle cards in the same column` | — |
| EBP01-007 | Godzilla(1975) | SINGLE | works | — | `reduce your opponent's <Rage> by 2` | — |
| EBP01-008 | Godzilla(2004) | SINGLE | works | — | `Advance your opponent's monster card by 1 zone` | — |
| EBP01-009 | Godzilla(2023) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 6 or lower battle cards` | — |
| EBP01-010 | Godzilla(2023) | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as this card` | — |
| EBP01-011 | Godzilla(Fest Godzilla) | SINGLE | ruled | GEOM | `advances into the same column as your opponent's monster card, advance your opponent's monster card` | The trigger checks each opponent pairwise, and the monster advanced is that of an opponent whose column this card entered (the controller picks one if several). |
| EBP01-012 | Godzilla(Fest Godzilla) | SINGLE | works | — | `advance your opponent's monster card by 1 zone` | — |
| EBP01-013 | Godzilla(Fest Godzilla) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP01-014 | Godzilla(Fest Godzilla) | EACH | works | — | `<Opponent's Turn> ... all of your opponent's rank 5 or lower battle cards cannot engage` | — |
| EBP01-015 | Godzilla(Fest Godzilla) | NONE | works | — | — | — |
| EBP01-017 | Kumonga(2004) | NONE | works | — | — | — |
| EBP01-018 | Mechagodzilla(1974) | NONE | works | — | — | — |
| EBP01-019 | Kamacuras(1967) | NONE | works | — | — | — |
| EBP01-020 | Anguirus(1968) | NONE | works | — | — | — |
| EBP01-021 | Rodan(1968) | SINGLE | works | GEOM | `in the same column as your opponent's monster card` | — |
| EBP01-022 | Titanosaurus | NONE | works | — | — | — |
| EBP01-023 | Mechagodzilla(1975) | NONE | works | — | — | — |
| EBP01-024 | Minilla(2004) | SINGLE | works | — | `Reduce your opponent's <Rage> by 1` | — |
| EBP01-025 | King Caesar(1974) | NONE | works | — | — | — |
| EBP01-026 | Jet Jaguar(2023) | NONE | works | — | — | — |
| EBP01-027 | Hedorah(1971) | NONE | works | — | — | — |
| EBP01-028 | Godzilla vs. Mechagodzilla | EACH | works | — | `<Opponent's Turn> All of your opponent's rank 3 or lower battle cards cannot engage` | — |
| EBP01-029 | Unthinkable Destruction | SINGLE | works | — | `Choose 1 of your opponent's zones. <Destroy> all ... in that zone and zones adjacent to it` | — |
| EBP01-030 | Godzilla Landing | SINGLE | works | — | `Advance the opponent's monster card by 1 zone` | — |
| EBP01-031 | Space Beam | SINGLE | works | — | `your opponent discards cards until they have 2 cards` | — |
| EBP01-032 | Heat Ray Charge | NONE | works | — | — | — |
| EBP01-033 | Final Showdown | EACH | works | — | `<Destroy> all battle cards of both players` | — |
| EBP01-034 | Godzilla(1989) | NONE | works | — | — | — |
| EBP01-035 | Godzilla(1989) | NONE | works | — | — | — |
| EBP01-036 | Godzilla(1992) | NONE | works | — | — | — |
| EBP01-037 | Godzilla(1995) | NONE | works | — | — | — |
| EBP01-038 | Godzilla(1995) | EACH | works | — | `<Opponent's Turn> ... it only moves as though it were countered` | — |
| EBP01-039 | Godzilla(1999) | SINGLE | works | — | `<Destroy> all of your opponent's rank 5 or lower battle cards in zones 1-5` | — |
| EBP01-040 | Godzilla(1999) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 7 or lower battle cards` | — |
| EBP01-041 | Godzilla(2000) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 4 or lower battle cards` | — |
| EBP01-042 | Godzilla(2000) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP01-043 | Godzilla(2000) | SINGLE | works | — | `When you successfully counter your opponent's monster card ... <Destroy> all of your opponent's rank 6 or lower battle cards` | — |
| EBP01-044 | Mothra(egg)(1992) | NONE | works | — | — | — |
| EBP01-045 | Meganula | SINGLE | works | GEOM | `same column as your opponent's monster card ... reduce your opponent's <Rage> by 1` | — |
| EBP01-046 | MBT-MB92 | NONE | works | — | — | — |
| EBP01-047 | Orga | NONE | works | — | — | — |
| EBP01-048 | Biollante Rose Form | NONE | works | — | — | — |
| EBP01-049 | Destoroyah Aggregate Form | NONE | works | — | — | — |
| EBP01-050 | Mothra(larva)(1992) | NONE | works | — | — | — |
| EBP01-051 | Orga Phase II | NONE | works | — | — | — |
| EBP01-052 | Megaguirus | EACH | works | — | `cannot be <Destroy> by your opponent's effects` | — |
| EBP01-054 | Destoroyah Flying Form | NONE | works | — | — | — |
| EBP01-055 | Battra(imago) | NONE | works | — | — | — |
| EBP01-056 | Super X2 | EACH | works | COUNT, GEOM | `same column as your opponent's monster card, this card gains +3000 counter power for each of your opponent's <Rage>` | — |
| EBP01-057 | Mothra(imago)(1992) | NONE | works | — | — | — |
| EBP01-058 | Biollante Plant Beast Form | NONE | works | — | — | — |
| EBP01-059 | Fire Rodan | EACH | works | — | `discarded from your hand by your opponent's effect, and their monster card is in zones 4-8` | — |
| EBP01-060 | Destoroyah Perfect Form | NONE | works | — | — | — |
| EBP01-061 | Scale Attack | SINGLE | works | — | `If your opponent has 5 or more <Rage>, reduce their <Rage> by 3` | — |
| EBP01-062 | Godzilla vs. Destoroyah | NONE | works | — | — | — |
| EBP01-063 | Guardians Awaken | NONE | works | — | — | — |
| EBP01-064 | Godzilla vs. Megaguirus | PICK_ANY | ruled | — | `<Destroy> 1 of your opponent's ... / choose 1 of your opponent's zones and <Destroy> all battle cards in that zone` | Each mode keeps its own scope: the first mode picks from any opponent, the zone mode hits one zone (and its adjacent zones) of one opponent chosen at resolution. |
| EBP01-065 | Godzilla vs. Destoroyah | SINGLE | works | — | `<Destroy> all of your opponent's battle cards in zones 1-5` | — |
| EBP01-066 | Godzilla vs. Biollante | EACH | works | — | `discarded from your hand by your opponent's effect / <Opponent's Turn> Your monster card cannot be countered` | — |
| EBP01-067 | Gorosaurus | NONE | works | — | — | — |
| EBP01-068 | Manda(1968) | NONE | works | — | — | — |
| EBP01-069 | Varan | NONE | works | — | — | — |
| EBP01-070 | Baragon(1968) | NONE | works | — | — | — |
| EBP01-071 | Giant Condor | EACH | works | GEOM | `same column as your opponent's monster card / When your opponent's <Rage> is increased, <Destroy> this card` | — |
| EBP01-072 | Gigan(2022) | SINGLE | works | GEOM | `same column as your opponent's monster card ... move your opponent's monster card ... backward by 1 zone` | — |
| EBP01-073 | Godzilla Against Mechagodzilla | SINGLE | works | — | `set your opponent's <Rage> to 0` | — |
| EBP01-074 | King Ghidorah(2024) | NONE | works | — | — | — |
| EBP01-075 | Godzilla, King of the Monsters | EACH | works | — | `cannot be <Destroy> by your opponent's effects` | — |
| EBP01-076 | Destroy All Monsters | PICK_ANY | works | — | `<Destroy> 1 of your opponent's battle cards` | — |
| EBP01-077 | Oxygen Destroyer | SINGLE | works | — | `move your opponent's monster card as though it were countered` | — |
| EBP01-078 | Godzilla Attacks | NONE | works | — | — | — |
| EBP01-079 | Gravity Beam | SINGLE | works | — | `Your opponent discards cards until they have 3 cards` | — |
| EBP01-080 | Godzilla and Little Godzilla on Birth Island | EACH | ruled | — | `If your opponent has a strategy card in play, you can play this from your hand with its rank reduced by 2` | The rank reduction applies if any opponent in the pool has a strategy card in play; the protection holds against every opponent's effects (row 13). |

## Set EBP02

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| EBP02-001 | Giant Unknown Creature | EACH | works | — | `<Opponent's Turn> At the beginning of the counter phase` | — |
| EBP02-002 | Godzilla(2016) 2nd Form | NONE | works | — | — | — |
| EBP02-003 | Godzilla(2016) 2nd Form | NONE | works | — | — | — |
| EBP02-004 | Godzilla(2016) 3rd Form | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 6 or lower battle cards for each strategy card` | — |
| EBP02-005 | Godzilla(2016) 3rd Form | SINGLE | works | — | `your opponent discards cards until they have 3 cards` | — |
| EBP02-006 | Godzilla(2016) 4th Form | SINGLE | works | — | `<Destroy> all of your opponent's rank 6 or lower battle cards` | — |
| EBP02-007 | Godzilla(2016) 4th Form | NONE | works | — | — | — |
| EBP02-008 | Godzilla(1969) | SINGLE | works | GEOM | `<Destroy> all of your opponent's rank 6 or lower battle cards in the zone with the same number` | — |
| EBP02-009 | Godzilla(2023) | SINGLE | works | — | `Your opponent discards cards until they have 3 cards` | — |
| EBP02-010 | King Caesar(2004) | NONE | works | — | — | — |
| EBP02-011 | Gabara | NONE | works | — | — | — |
| EBP02-012 | Godzilla(2016) Frozen | SINGLE | works | RANKUP | `counter your opponent's monster card` | — |
| EBP02-013 | Minilla(1969) | NONE | works | — | — | — |
| EBP02-014 | Cabinet Helicopter | NONE | works | — | — | — |
| EBP02-015 | Rodan(2004) | EACH | works | GEOM | `in a zone with the same number as the zone that your opponent's monster card occupies` | — |
| EBP02-016 | Anguirus(2004) | EACH | works | GEOM | `in the same column as the opponent's monster card` | — |
| EBP02-017 | Operation Taba | NONE | works | — | — | — |
| EBP02-018 | Despair | PICK_ANY | works | — | `<Destroy> 1 of your opponent's battle cards that is occupying a zone at or before` | — |
| EBP02-019 | There is no danger of the creature coming ashore. | NONE | works | — | — | — |
| EBP02-020 | Operation Yashiori -Conductorless train bombers- | NONE | works | — | — | — |
| EBP02-021 | Godzilla(1993) | NONE | works | — | — | — |
| EBP02-022 | Godzilla(1994) | NONE | works | — | — | — |
| EBP02-023 | Godzilla(1999) | PICK_ANY | works | — | `1 of your opponent's monster cards with 50,000 or less threat level retreats` | — |
| EBP02-024 | Biollante Rose Form | NONE | works | — | — | — |
| EBP02-025 | Biollante Rose Form | NONE | works | — | — | — |
| EBP02-026 | Biollante Plant Beast Form | SINGLE | works | — | `choose 1 of your opponent's zones. <Destroy> all ... in that zone and zones adjacent to it` | — |
| EBP02-027 | Biollante Plant Beast Form | EACH | works | — | `<Opponent's Turn> ... If your opponent has a strategy card in play, this card cannot be countered` | — |
| EBP02-028 | Biollante Plant Beast Form | NONE | works | — | — | — |
| EBP02-029 | Biollante Plant Beast Form | EACH | works | GEOM | `<Opponent's Turn> ... double the counter power of all of your opponent's battle cards in the same column` | — |
| EBP02-030 | Baby Godzilla | NONE | works | — | — | — |
| EBP02-031 | MBT-MB92 modified | NONE | works | — | — | — |
| EBP02-032 | Biollante Rose Form | NONE | works | — | — | — |
| EBP02-033 | Little Godzilla | NONE | works | — | — | — |
| EBP02-034 | Super X3 | NONE | works | — | — | — |
| EBP02-035 | Biollante Plant Beast Form | SINGLE | works | — | `return all cards in your opponent's discard pile to their deck` | — |
| EBP02-036 | Godzilla(1994) | PICK_ANY | works | — | `1 of your opponent's monster cards with 40,000 or less threat level retreats` | — |
| EBP02-037 | Destoroyah Perfect Form | NONE | works | — | — | — |
| EBP02-038 | Godzilla 2000: Millennium | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 5 or lower battle cards / 1 of your opponent's battle cards in zone 8` | — |
| EBP02-039 | Lake Ashi Monster | NONE | works | — | — | — |
| EBP02-040 | Interception Operation | NONE | works | — | — | — |
| EBP02-041 | Gigan(1972) | NONE | works | — | — | — |
| EBP02-042 | Gigan(1972) | SINGLE | works | — | `reduce your opponent's <Rage> by 2 / if your opponent's monster card is in zone 1-5` | — |
| EBP02-043 | Gigan(2004) | NONE | works | — | — | — |
| EBP02-044 | Modified Gigan | SINGLE | works | — | `If your opponent's monster card is in zones 6-8, reduce their <Rage> by 2` | — |
| EBP02-045 | King Ghidorah(1964) | EACH | ruled | COUNT | `+3000 threat level for each rank of your opponent's monster` | Read it against the turn player on an opponent's turn (row 6); on your own turn, use the highest-rank monster card among your opponents, as AT-5.3.1 does for the draw. |
| EBP02-046 | King Ghidorah(1965) | NONE | works | — | — | — |
| EBP02-047 | King Ghidorah(1991) | NONE | works | — | — | — |
| EBP02-048 | King Ghidorah(1991) | PICK_ANY | works | — | `<Destroy> 3 of your opponent's rank 4 or lower battle cards` | — |
| EBP02-049 | King Ghidorah(1991) | PICK_ANY | ruled | — | `<Destroy> 3 of your opponent's rank 5 or lower ... / Your opponent discards cards` | Each mode keeps its own scope: the destroy mode picks each card from any opponent, the discard mode makes one opponent chosen at resolution discard. |
| EBP02-050 | Mecha-King Ghidorah | PICK_ANY | ruled | — | `<Destroy> 3 of your opponent's rank 6 or lower ... / Your opponent discards cards` | Each mode keeps its own scope: the destroy mode picks each card from any opponent, the discard mode makes one opponent chosen at resolution discard. |
| EBP02-051 | Mecha-King Ghidorah | EACH | ruled | COUNT | `+3000 threat level for each of your opponent's unoccupied zones` | Read it against the turn player on an opponent's turn (row 6); on your own turn, count the opponent with the most unoccupied zones. |
| EBP02-052 | SpaceGodzilla Flying Form | NONE | works | — | — | — |
| EBP02-053 | SpaceGodzilla | NONE | works | — | — | — |
| EBP02-054 | SpaceGodzilla | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 5 or lower battle cards for each "Crystals"` | — |
| EBP02-055 | SpaceGodzilla | EACH | works | GEOM | `your opponent cannot play battle cards in zones in the same column as this card` | — |
| EBP02-056 | SpaceGodzilla | NONE | works | — | — | — |
| EBP02-057 | SpaceGodzilla Flying Form | PICK_ANY | works | GEOM | `Move 1 of your opponent's battle cards in the same column as this card to an unoccupied zone` | — |
| EBP02-058 | Dorat | NONE | works | — | — | — |
| EBP02-059 | Godzillasaurus | NONE | works | — | — | — |
| EBP02-060 | Gigan(2004) | EACH | ruled | GEOM | `same column as your opponent's monster card / <Revenge> If your opponent's monster card is in zones 1-5` | The 【Revenge】 condition holds if any opponent in the pool has its monster card in zones 1-5; the counter power reads the counter opponent (row 6). |
| EBP02-061 | Godzilla(1972) | NONE | works | — | — | — |
| EBP02-062 | SpaceGodzilla | NONE | works | — | — | — |
| EBP02-064 | Gigan(1972) | NONE | works | — | — | — |
| EBP02-065 | Godzilla(1991) | NONE | works | — | — | — |
| EBP02-066 | King Ghidorah(1964) | NONE | works | — | — | — |
| EBP02-067 | M.O.G.U.E.R.A. | EACH | works | — | `If your opponent has a <《Godzilla》> card in their zones, this card gains +5000 counter power` | — |
| EBP02-068 | Mecha-King Ghidorah | EACH | works | GEOM | `same column as your opponent's monster card, they cannot invade` | — |
| EBP02-069 | Godzilla vs. SpaceGodzilla | SINGLE | works | — | `Choose 2 of your opponent's battle cards in their zones and swap their positions` | — |
| EBP02-070 | Godzilla vs. SpaceGodzilla | EACH | works | — | `<Opponent's Turn> Your opponent cannot play strategy cards` | — |
| EBP02-071 | Godzilla vs. King Ghidorah | PICK_ANY | works | — | `<Destroy> 3 of your opponent's rank 4 or lower battle cards` | — |
| EBP02-072 | God of Destruction's Counterattack | NONE | works | — | — | — |
| EBP02-073 | Bloody Chainsaw | SINGLE | works | GEOM | `<Destroy> all of your opponent's rank 6 or lower battle cards in the same column as that battle card` | — |
| EBP02-074 | Bite Attack | SINGLE | works | — | `for each rank of your opponent's monster` | — |
| EBP02-075 | Chibi Mothra | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP02-076 | Chibi Mechagodzilla | NONE | works | — | — | — |
| EBP02-077 | Chibi Godzilla | NONE | works | — | — | — |
| EBP02-078 | Mothra(imago)(2003) | SINGLE | works | GEOM | `same column as your opponent's monster card` | — |
| EBP02-079 | Destructive Impulse | SINGLE | works | — | `<Destroy> all of your opponent's rank N or lower battle cards` | — |
| EBP02-080 | Joint Struggle | NONE | works | — | — | — |
| EBP02-T01 | Conductorless Train Bombers | SINGLE | works | — | `Reduce your opponent's <Rage> by 1` | — |
| EBP02-T03 | Crystals | NONE | works | — | — | — |
| EBP02-T04 | Chibi Godzilla 2nd Form | NONE | works | — | — | — |

## Set EBP03

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| EBP03-001 | Godzilla(2001) | NONE | works | — | — | — |
| EBP03-002 | Godzilla(2001) | EACH | works | — | `<Opponent's Turn> <Awakening4> At the beginning of the counter phase` | — |
| EBP03-003 | Godzilla(2001) | SINGLE | works | — | `At the beginning of your counter phase ... <Destroy> all of your opponent's rank 6 or lower battle cards` | — |
| EBP03-004 | Godzilla(2001) | EACH | works | — | `<Opponent's Turn> ... cannot be reduced by your opponent's effects` | — |
| EBP03-005 | Godzilla(2001) | SINGLE | works | — | `At the beginning of your counter phase ... <Destroy> all of your opponent's rank 7 or lower battle cards` | — |
| EBP03-007 | Multi-purpose Fighting System-3 | SINGLE | works | — | `equal to the rank of your opponent's monster card` | — |
| EBP03-008 | Multi-purpose Fighting System-3 | PICK_ANY | works | GEOM | `<Destroy> 1 of your opponent's rank 5 or lower battle cards / <Opponent's Turn> ... in the same column` | — |
| EBP03-009 | Multi-purpose Fighting System-3 | SINGLE | works | GEOM | `Choose 1 of your opponent's zones in the same column as this card` | — |
| EBP03-010 | Multi-purpose Fighting System-3 | SINGLE | works | — | `your opponent discards cards until they have 4 cards` | — |
| EBP03-011 | Multi-purpose Fighting System-3 | SINGLE | works | — | `equal to the rank of your opponent's monster card` | — |
| EBP03-012 | Godzilla(1993) | NONE | works | — | — | — |
| EBP03-013 | Godzilla(1995) | EACH | ruled | LOSE | `<Opponent's Turn> ... if there are no cards in your strategy zones, you lose the game` | When this would make you lose, the turn player wins the game instead (one winner, row 18); the script's own `1 - owner` must then name the turn player. |
| EBP03-014 | Godzilla(2002) | NONE | works | — | — | — |
| EBP03-015 | Godzilla(2002) | SINGLE | works | — | `Whenever you discard a battle card from your hand, reduce your opponent's <Rage> by 1` | — |
| EBP03-016 | Godzilla(2003) | SINGLE | works | — | `reduce your opponent's <Rage> by 1. If your opponent's <Rage> is 0` | — |
| EBP03-017 | Godzilla(2003) | SINGLE | ruled | — | `reduce your opponent's <Rage> by 1 / <Enter> ... <Destroy> 1 of your opponent's rank 6 or lower battle cards` | The discard trigger reduces the Rage of one opponent chosen per trigger (row 7) and checks Rage 0 on that opponent; the 【Enter】 destroy picks from any opponent. |
| EBP03-019 | Mothra(larva)(1996) | SINGLE | works | — | `When you successfully counter your opponent's monster card` | — |
| EBP03-020 | Mothra Leo | PICK_ANY | works | — | `<Destroy> 1 opponent's rank 7 or lower battle card` | — |
| EBP03-021 | Rainbow Mothra | NONE | works | — | — | — |
| EBP03-022 | Aqua Mothra | NONE | works | — | — | — |
| EBP03-023 | Armor Mothra | SINGLE | works | — | `retreat your opponent's monster card back to zone 1` | — |
| EBP03-025 | Mothra(imago)(2001) | SINGLE | works | — | `<Your Turn> Reduce the rank of all battle cards in your opponent's zones / advance your opponent's monster card to zone 5` | — |
| EBP03-026 | Mothra(imago)(2001) | SINGLE | works | — | `<Your Turn> ... reduce the rank of all battle cards in your opponent's zones / reduce your opponent's <Rage> by 1` | — |
| EBP03-027 | Ghidorah(2001) | SINGLE | works | — | `<Your Turn> ... reduce the rank of all battle cards in your opponent's zones / your opponent discards cards` | — |
| EBP03-028 | Thousand-Year Dragon King Ghidorah | EACH | works | — | `<Your Turn> ... all battle cards in your opponent's zones / <Opponent's Turn> ... <Destroy> all rank 5 or lower battle cards in your opponent's zones 1-5` | — |
| EBP03-029 | Thousand-Year Dragon King Ghidorah | EACH | works | — | `<Destroy> all battle cards of both players / Each player discards / Reduce each player's monster card's <Rage>` | — |
| EBP03-030 | SHIRASAGI : AC-3 | NONE | works | — | — | — |
| EBP03-031 | MBT-MB90 | NONE | works | — | — | — |
| EBP03-032 | Mechagodzilla(1974) | NONE | works | — | — | — |
| EBP03-033 | Mechagodzilla(1975) | NONE | works | — | — | — |
| EBP03-034 | Jet Jaguar(1973) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP03-035 | Satsuma | SINGLE | works | GEOM | `in the same column as your opponent's monster card` | — |
| EBP03-036 | Moguera | NONE | works | — | — | — |
| EBP03-037 | Godzilla(2001) | NONE | works | — | — | — |
| EBP03-038 | Multi-purpose Fighting System-3 | SINGLE | works | — | `At the beginning of your counter phase, if your opponent has 2 or more <Rage>` | — |
| EBP03-039 | Godzilla(2016) 4th Form | NONE | works | — | — | — |
| EBP03-040 | Mechagodzilla(1975) | EACH | works | GEOM | `in the same column as your opponent's monster card, this card gains +3000 counter power` | — |
| EBP03-041 | Godzilla(2023) | SINGLE | works | GEOM | `same column as your opponent's monster card ... reduce your opponent's <Rage> by 2` | — |
| EBP03-042 | Ghogo | NONE | works | — | — | — |
| EBP03-043 | Star Falcon | NONE | works | — | — | — |
| EBP03-044 | Mothra(larva)(1992) | NONE | works | — | — | — |
| EBP03-045 | Mothra(larva)(2003) | NONE | works | — | — | — |
| EBP03-046 | Land Moguera | PICK_ANY | ruled | — | `<Destroy> 1 of your opponent's strategy cards / Reduce your opponent's <Rage> by 1` | Each mode keeps its own scope: the destroy mode picks a strategy card of any opponent, the Rage mode reduces one opponent chosen at resolution. |
| EBP03-047 | Garuda | SINGLE | works | GEOM | `At the beginning of your counter phase, if this card is in the same column as your opponent's monster card` | — |
| EBP03-048 | Mechagodzilla(1993) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP03-049 | Godzilla(2002) | NONE | works | — | — | — |
| EBP03-050 | Rainbow Mothra | PICK_ANY | works | — | `an opponent's monster card with 20,000 or less threat level retreats` | — |
| EBP03-051 | Godzilla Jr. | NONE | works | — | — | — |
| EBP03-052 | M.O.G.U.E.R.A. | EACH | works | — | `When this card would be <Destroy> by an opponent's effect` | — |
| EBP03-053 | Super Mechagodzilla | EACH | ruled | COUNT, GEOM | `While your opponent's <Rage> is 0, this card cannot be <Destroy> by opponent's effects / +3000 counter power for each of your opponent's <Rage>` | The protection holds against an opponent's effect while that opponent's Rage is 0; the counter power counts the counter opponent's Rage (row 6). |
| EBP03-054 | Eternal Mothra | PICK_ANY | works | — | `an opponent's monster card with 60,000 or less threat level retreats` | — |
| EBP03-055 | Primitive Mothra | NONE | works | — | — | — |
| EBP03-056 | Manda(2004) | EACH | works | GEOM | `in the same column as your opponent's monster card, this card gains +3000 counter power` | — |
| EBP03-057 | Desghidorah | SINGLE | works | — | `If your opponent has 3 or more unoccupied zones, <Destroy> 1 of your opponent's strategy cards` | — |
| EBP03-058 | Zilla | NONE | works | — | — | — |
| EBP03-059 | Cretaceous King Ghidorah(1998) | NONE | works | — | — | — |
| EBP03-060 | Mothra(imago)(1961) | SINGLE | works | — | `<Revenge> Reduce your opponent's <Rage> by 1` | — |
| EBP03-061 | Dagahra | NONE | works | — | — | — |
| EBP03-062 | Baragon(2001) | EACH | works | — | `When your opponent's monster card invades, <Destroy> this card` | — |
| EBP03-063 | King Ghidorah(1998) | NONE | works | — | — | — |
| EBP03-064 | Mothra(imago)(2001) | SINGLE | works | — | `If an opponent's battle card was <Destroy> this turn` | — |
| EBP03-065 | King Ghidorah(1998) | NONE | works | — | — | — |
| EBP03-066 | Thousand-Year Dragon King Ghidorah | PICK_ANY | ruled | — | `If your opponent has 2 or more strategy cards in play, you may play this card ... with its rank reduced by 2 / <Destroy> 1 of your opponent's strategy cards` | The rank reduction applies if any opponent in the pool has 2 or more strategy cards in play; the 【Enter】 destroy picks from any opponent. |
| EBP03-067 | Monster X | SINGLE | ruled | — | `<Destroy> up to 1 of your opponent's lowest ranked battle cards in their zones` | Choose one opponent at resolution (row 7), then destroy up to 1 of that opponent's lowest ranked battle cards; ranks are not compared across opponents. |
| EBP03-068 | Godzilla Flies | NONE | works | — | — | — |
| EBP03-069 | Space Beam | SINGLE | works | — | `Your opponent discards ... Then, ... <Destroy> all opponent's rank 5 or lower battle cards` | — |
| EBP03-070 | Mechagodzilla Hangar | EACH | works | — | `When any monster card invades into zones 6-8, <Destroy> this card` | — |
| EBP03-071 | Godzilla's Skeleton | NONE | works | — | — | — |
| EBP03-072 | Petit Railgun | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as your monster card` | — |
| EBP03-073 | All-Weapon Attack | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in zones whose numbers match ... your opponent's monster card retreats` | — |
| EBP03-074 | A Journey of 130 Million Years | NONE | works | — | — | — |
| EBP03-075 | Yakusugi | EACH | works | — | `When any monster card invades into zones 6-8, <Destroy> this card` | — |
| EBP03-076 | The Battle at Fukuoka Tower | EACH | works | — | `<Opponent's Turn> For each monster or battle card in your zones 1, 5, and 8` | — |
| EBP03-077 | Rebirth of Mothra 3 | NONE | works | — | — | — |
| EBP03-078 | Megalon and Gigan:Villain Tag Team | SINGLE | works | GEOM | `battle cards in your opponent's zones, <Destroy> 1 ... from the rightmost and 1 from the leftmost position` | — |
| EBP03-079 | Godzilla Captured! | SINGLE | works | — | `Set your opponent's <Rage> to 0` | — |
| EBP03-080 | Odo Island | EACH | works | — | `When any monster card invades into zones 6-8, <Destroy> this card` | — |

## Set EBP04

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| EBP04-001 | Godzilla(2004) | EACH | works | GEOM | `<Opponent's Turn> ... if your opponent has no battle cards in the same column as this card` | — |
| EBP04-002 | Godzilla(2004) | EACH | ruled | GEOM | `Whenever an opponent's battle card in the same column as this card is <Destroy> ... your opponent discards` | The opponent who discards is the owner of the destroyed battle card, and the column is the one this card shares with that opponent (row 9). |
| EBP04-003 | Godzilla(2004) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 6 or lower battle cards` | — |
| EBP04-004 | Godzilla(2004) | NONE | works | — | — | — |
| EBP04-005 | Godzilla(2004) | EACH | ruled | GEOM | `Whenever an opponent's battle card in the same column as this card is <Destroy> ... <Destroy> all of your opponent's battle cards ... in the same column` | The follow-up destroy hits only the owner of the destroyed battle card, in the column this card shares with that opponent (row 9). |
| EBP04-006 | Godzilla(2004) | EACH | works | — | `<Opponent's Turn> ... all of your opponent's rank 5 or lower battle cards cannot engage` | — |
| EBP04-007 | Godzilla(1962) | NONE | works | — | — | — |
| EBP04-008 | Godzilla(2001) | SINGLE | works | — | `At the beginning of your counter phase, your opponent discards cards` | — |
| EBP04-009 | Godzilla(2016) 3rd Form | EACH | works | GEOM | `<Opponent's Turn> ... <Destroy> all of your opponent's rank 6 or lower battle cards in the same column` | — |
| EBP04-010 | Godzilla(2023) | NONE | works | — | — | — |
| EBP04-011 | Multi-purpose Fighting System-3 | NONE | works | — | — | — |
| EBP04-012 | Biollante Plant Beast Form | NONE | works | — | — | — |
| EBP04-013 | Godzilla(2000) | SINGLE | works | GEOM | `<Destroy> all battle cards in your opponent's zones with numbers matching ... retreat your opponent's monster card` | — |
| EBP04-014 | Godzilla(2002) | SINGLE | ruled | — | `if your opponent's <Rage> is 0, <Destroy> 1 of your opponent's rank 4 or lower battle cards` | Choose one opponent whose Rage is 0 at resolution (row 7) and destroy 1 of that opponent's rank 4 or lower battle cards. |
| EBP04-015 | Godzilla(2003) | SINGLE | ruled | — | `if your opponent's <Rage> is 0, <Destroy> 1 of your opponent's rank 6 or lower battle cards` | Choose one opponent whose Rage is 0 at resolution (row 7) and destroy 1 of that opponent's rank 6 or lower battle cards. |
| EBP04-016 | Godzilla(Fest GodzillaⅡ) | EACH | works | COUNT | `greater than the number of the zone the opponent's monster card is in` | — |
| EBP04-017 | Godzilla(Fest GodzillaⅡ) | EACH | works | COUNT | `greater than the number of the zone the opponent's monster card is in` | — |
| EBP04-018 | Godzilla(Fest GodzillaⅡ) | PICK_ANY | works | COUNT | `<Destroy> 1 of your opponent's rank 6 or lower battle cards / greater than or equal to the number of the zone the opponent's monster card occupies` | — |
| EBP04-019 | Godzilla(Fest GodzillaⅡ) | EACH | works | COUNT | `greater than or equal to the number of the zone the opponent's monster card occupies` | — |
| EBP04-020 | Aqua Mothra | SINGLE | works | — | `<Destroy> all of your opponent's battle cards in zones adjacent to your opponent's monster card` | — |
| EBP04-021 | Godzilla Aquatilis | SINGLE | works | — | `At the beginning of your counter phase ... your opponent discards cards` | — |
| EBP04-022 | Godzilla Amphibia | PICK_ANY | works | — | `When this card is countered ... <Destroy> 1 of your opponent's battle cards with 6000 or lower counter power` | — |
| EBP04-023 | Godzilla Terrestris | EACH | ruled | COUNT, GEOM | `+10,000 threat level for each battle card your opponent has in the same column as this card` | Read it against the turn player on an opponent's turn (row 6); on your own turn, count the opponent with the most battle cards in this card's column (pairwise, row 9). |
| EBP04-024 | Godzilla Ultima | PICK_ANY | works | — | `<Destroy> any number of your opponent's battle cards whose total ranks add up to 7 or less` | — |
| EBP04-025 | Godzilla Ultima | PICK_ANY | ruled | — | `<Destroy> 1 of your opponent's strategy cards / your opponent discards cards` | The 【Enter】 destroy picks a strategy card of any opponent; the 【When Invading】 discard makes one opponent per copy discard (AT-6.2.2). |
| EBP04-026 | SpaceGodzilla | NONE | works | — | — | — |
| EBP04-027 | Gigan(2004) | EACH | ruled | RANKUP | `counter this card / <Opponent's Turn> ... your opponent may discard 1 card with <Step 2> ... If they do, counter this card` | On your turn the self-counter scores no counter points; on an opponent's turn the turn player who discarded scores them (read with row 17). |
| EBP04-028 | Gigan(2004) | EACH | works | — | `<Opponent's Turn> All strategy cards in your opponent's hand gain +3 rank / Whenever your opponent plays a battle card from their deck` | — |
| EBP04-029 | Gigan(2004) | SINGLE | works | — | `Your opponent cannot discard cards with <Step 1> / If your opponent's monster card is in zones 1-5` | — |
| EBP04-030 | Modified Gigan | PICK_ANY | works | — | `<Opponent's Turn> During the end phase, your opponent cannot draw cards / <Destroy> 1 of your opponent's battle cards in zones 1-5` | — |
| EBP04-031 | Monster X | EACH | works | COUNT | `If your opponent's zones have 1 or fewer battle cards, this card cannot be countered` | — |
| EBP04-032 | Monster X | EACH | works | COUNT | `If your opponent's zones have 1 or fewer battle cards, this card cannot be countered` | — |
| EBP04-033 | Kaizer Ghidorah | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP04-034 | Kaizer Ghidorah | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 5 or lower battle cards` | — |
| EBP04-035 | Kaizer Ghidorah | SINGLE | works | — | `Starting with the battle card in your opponent's zone with the lowest number, <Destroy> battle cards one by one` | — |
| EBP04-036 | Kaizer Ghidorah | NONE | works | — | — | — |
| EBP04-037 | Minilla(2004) | NONE | works | — | — | — |
| EBP04-038 | Kamacuras(2004) | NONE | works | — | — | — |
| EBP04-039 | Zilla | EACH | works | — | `<Opponent's Turn> Whenever one of your non-red battle cards is <Destroy>` | — |
| EBP04-040 | Anguirus(2004) | NONE | works | — | — | — |
| EBP04-041 | The New Gotengo | NONE | works | — | — | — |
| EBP04-042 | Mothra(imago)(2004) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP04-043 | Multi-purpose Fighting System-3 | NONE | works | — | — | — |
| EBP04-044 | Hedorah(2004) | NONE | works | — | — | — |
| EBP04-045 | Manda(2004) | NONE | works | — | — | — |
| EBP04-046 | Rodan(2004) | EACH | works | — | `When this card is discarded from your hand by your opponent's effect` | — |
| EBP04-047 | Monster X | NONE | works | — | — | — |
| EBP04-048 | Little Godzilla | EACH | works | — | `cannot be <Destroy> by your opponent's effects` | — |
| EBP04-049 | Ebirah(2004) | SINGLE | works | — | `At the beginning of your counter phase ... reduce your opponent's <Rage> by 2` | — |
| EBP04-050 | Battra(larva) | SINGLE | works | — | `Discard 1 card from your hand. If you do, reduce your opponent's <Rage> by 1` | — |
| EBP04-051 | Super Mechagodzilla | SINGLE | ruled | GEOM | `same column as your opponent's monster card, retreat 1 of your opponent's monster cards with 30,000 or lower threat level` | The retreated monster card must belong to an opponent whose monster card shares this card's column (pairwise, row 9), chosen at resolution. |
| EBP04-052 | Mothra(imago)(1992) | EACH | works | — | `discarded from your hand by your opponent's effect, if your opponent's monster card is in zones 4-8 / Whenever your opponent's effect causes you to discard` | — |
| EBP04-053 | M.O.G.U.E.R.A. | NONE | works | — | — | — |
| EBP04-054 | Destoroyah Perfect Form | EACH | works | COUNT | `For each strategy card your opponent has in play, this card gets -5000 counter power` | — |
| EBP04-055 | Void Ghidorah | NONE | works | — | — | — |
| EBP04-056 | Kumonga(2004) | EACH | works | GEOM | `same column as your opponent's monster card and your opponent's <Rage> is 0, your opponent cannot invade` | — |
| EBP04-057 | King Caesar(2004) | NONE | works | — | — | — |
| EBP04-058 | Servum | NONE | works | — | — | — |
| EBP04-059 | Rodan(2021) | NONE | works | — | — | — |
| EBP04-060 | Vulture | NONE | works | — | — | — |
| EBP04-061 | Mechagodzilla(2018) | NONE | works | — | — | — |
| EBP04-062 | Anguirus(2021) | SINGLE | ruled | COUNT, GEOM | `increase your monster card's <Rage> by 1 for each opponent's battle card in the same column as your monster card` | Count the battle cards of one opponent chosen at resolution (the turn player on an opponent's turn) in the column that opponent shares with your monster card (row 9). |
| EBP04-063 | Godzilla Filius | NONE | works | — | — | — |
| EBP04-064 | Jet Jaguar(2021) | SINGLE | works | — | `At the beginning of your counter phase ... reduce your opponent's <Rage> by 3` | — |
| EBP04-065 | Godzilla Earth | EACH | works | GEOM | `in the same column as your opponent's monster card, this card gains +3000 counter power` | — |
| EBP04-066 | Gigan(2004) | EACH | works | — | `<Opponent's Turn> ... all strategy cards in your opponent's hand gain +2 rank` | — |
| EBP04-067 | Godzilla Earth | NONE | works | — | — | — |
| EBP04-068 | Kaizer Ghidorah | NONE | works | — | — | — |
| EBP04-069 | Gezora | EACH | works | GEOM | `in the same column as your opponent's blue monster card, this card gains +5000 counter power` | — |
| EBP04-070 | Ganimes | EACH | works | GEOM | `in the same column as your opponent's green monster card, this card gains +5000 counter power` | — |
| EBP04-071 | Kamoebas(1970) | EACH | works | GEOM | `in the same column as your opponent's red monster card, this card gains +5000 counter power` | — |
| EBP04-072 | Sanda | EACH | works | — | `<Opponent's Turn> Whenever your opponent plays a battle card from their deck` | — |
| EBP04-073 | Gaira | EACH | works | — | `<Opponent's Turn> Whenever your opponent returns a card from their discard pile to their hand` | — |
| EBP04-074 | Rodan(1956) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's strategy cards` | — |
| EBP04-075 | Spiral heat ray | EACH | works | GEOM | `<Opponent's Turn> ... <Destroy> 1 of your opponent's battle cards in the same column as your monster card` | — |
| EBP04-076 | Godzilla's Dormancy | EACH | works | — | `Your monster card cannot be moved by your opponent's effects` | — |
| EBP04-077 | Akane Yashiro, The MFS-3 Unit | NONE | works | — | — | — |
| EBP04-078 | The Slithering Disaster | PICK_ANY | works | — | `Move an opponent's monster card in zones 3-5 vertically` | — |
| EBP04-079 | Godzilla Final Wars | NONE | works | — | — | — |
| EBP04-080 | The Bond Between Mothra and its Child | NONE | works | — | — | — |
| EBP04-081 | Entangling Fear | NONE | works | — | — | — |
| EBP04-082 | Xilien Mothership | EACH | works | — | `When any monster card invades into zones 6-8, <Destroy> this card` | — |
| EBP04-083 | Godzilla vs. Destoroyah | SINGLE | works | — | `<Destroy> all of your opponent's battle cards in zones 6-8` | — |
| EBP04-084 | Atomic Breath | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as your monster card` | — |
| EBP04-085 | The Golden Demise | EACH | works | — | `<Opponent's Turn> "Void Ghidorah" ... cannot be <Destroy> by your opponent's effects` | — |
| EBP04-086 | Mechagodzilla City | EACH | works | — | `When any monster card invades into zones 6-8, <Destroy> this card` | — |
| EBP04-087 | Together / The Two of the Beginning | PICK_ANY | works | — | `<Destroy> up to 1 red, 1 blue, 1 green, and 1 white battle card in your opponent's zones 1-5` | — |
| EBP04-088 | Abducted Monsters | NONE | works | — | — | — |
| EBP04-089 | Inherited Life | SINGLE | ruled | LOSE | `<Destroy> all of your opponent's battle cards / your opponent discards their entire hand / When you place the 30th card, you win the game` | The 15th- and 22nd-card effects each hit one opponent chosen at resolution (row 7), and the 30th card makes you the one winner (row 18). |
| EBP04-T01 | Godzilla Earth | NONE | works | — | — | — |

## Set EBP05

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| EBP05-001 | Godzilla(2026) | SINGLE | works | COUNT | `<Dominate> ... advance your opponent's monster card by 1 zone` | — |
| EBP05-002 | Godzilla(2026) | NONE | works | — | — | — |
| EBP05-003 | Godzilla(2026) | NONE | works | — | `<Destroy> all battle cards in your zones` | — |
| EBP05-004 | Godzilla(2026) | NONE | works | — | — | — |
| EBP05-005 | Godzilla(2026) | EACH | works | COUNT | `At the beginning of your counter phase ... <Destroy> all battle cards that do not have 《Godzilla》 in each player's zones / <Opponent's Turn> <Dominate>` | — |
| EBP05-006 | Godzilla(2023) | NONE | works | — | — | — |
| EBP05-007 | Godzilla(1993) | NONE | works | — | — | — |
| EBP05-008 | Godzilla(1994) | NONE | works | — | — | — |
| EBP05-009 | Godzilla(1995) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP05-010 | Godzilla(1995) | SINGLE | works | — | `reduce your opponent's <Rage> by 1 for each blue battle card in your zones` | — |
| EBP05-011 | Destoroyah Aggregate Form | NONE | works | — | — | — |
| EBP05-012 | Destoroyah Perfect Form | EACH | works | — | `This card does not advance by your opponent's effects` | — |
| EBP05-013 | Ghidorah | NONE | works | — | — | — |
| EBP05-014 | King Ghidorah(2026) | NONE | works | — | — | — |
| EBP05-015 | King Ghidorah(2026) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 6 or lower battle cards` | — |
| EBP05-016 | King Ghidorah(2026) | NONE | works | — | — | — |
| EBP05-017 | King Ghidorah(2026) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP05-018 | King Ghidorah(2026) | SINGLE | works | — | `your opponent discards cards until they have 2 cards` | — |
| EBP05-019 | King Ghidorah(2026) | PICK_ANY | works | — | `<Destroy> 3 of your opponent's battle cards` | — |
| EBP05-020 | King Ghidorah(1965) | EACH | works | — | `Your discard pile cannot be returned to your deck by your opponent's battle card effects` | — |
| EBP05-021 | King Ghidorah(1972) | NONE | works | — | — | — |
| EBP05-022 | RESTRICTED ZONE GINZA, TOKYO | NONE | works | — | — | — |
| EBP05-023 | Mothra(larva)(1964) | NONE | works | — | — | — |
| EBP05-024 | Anguirus(1972) | NONE | works | — | — | — |
| EBP05-025 | Godzilla(1972) | NONE | works | — | — | — |
| EBP05-026 | Rodan(1964) | EACH | works | — | `this card cannot engage with your opponent's monster card` | — |
| EBP05-027 | Godzilla(2026) | NONE | works | — | — | — |
| EBP05-028 | Godzilla & Rodan(1965) | EACH | works | COUNT | `<Dominate> This card gains +3000 counter power` | — |
| EBP05-029 | Godzilla(1964) | EACH | works | — | `this card cannot engage with your opponent's monster card` | — |
| EBP05-030 | Godzilla(2023) | EACH | works | COUNT | `<Dominate> You can play this card from your hand with its rank reduced by 1` | — |
| EBP05-031 | Baby Godzilla | NONE | works | — | — | — |
| EBP05-032 | Rodan(1993) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| EBP05-033 | Little Godzilla | NONE | works | — | — | — |
| EBP05-034 | Destoroyah Aggregate Form | EACH | works | — | `When this card is <Destroy> by your opponent's effect` | — |
| EBP05-035 | Super X3 | SINGLE | works | — | `At the beginning of your counter phase ... reduce your opponent's <Rage> by 3` | — |
| EBP05-036 | Mechagodzilla(1993) | EACH | works | COUNT | `<Dominate> This card gains +5000 counter power` | — |
| EBP05-037 | Destoroyah Flying Form | NONE | works | — | — | — |
| EBP05-038 | Fire Rodan | EACH | works | — | `discarded from your hand by your opponent's effect, if your opponent's monster card is in zones 4-8` | — |
| EBP05-039 | Godzilla Jr. | PICK_ANY | ruled | — | `<Destroy> 1 of your opponent's strategy cards. If there is a card under this card, <Destroy> all of your opponent's strategy cards instead` | The one-card version picks a strategy card of any opponent; the "all" version destroys every strategy card of one opponent chosen at resolution. |
| EBP05-040 | Destoroyah Perfect Form | EACH | works | — | `cannot be <Destroy> by your opponent's effects` | — |
| EBP05-041 | MOTHER | EACH | works | GEOM | `All green battle cards in zones adjacent to this card` (from zone 8 that reaches each opponent's zone 8, 4.4.5.2) | — |
| EBP05-042 | KIDS | EACH | works | COUNT | `<Dominate> This card gains +3000 counter power` | — |
| EBP05-043 | Ghidorah | NONE | works | — | — | — |
| EBP05-044 | Godzilla Tower | EACH | works | COUNT, GEOM | `same column as your opponent's monster card / the counter power of the closest opponent's battle card in the same column` | — |
| EBP05-045 | Gigan(1972) | EACH | works | — | `<Opponent's Turn> If your opponent does not have a strategy card in play, your opponent cannot play strategy cards` | — |
| EBP05-046 | King Ghidorah(2026) | EACH | works | — | `whenever your opponent draws cards by a battle card's effect` | — |
| EBP05-047 | Godzilla(1991) | NONE | works | — | — | — |
| EBP05-048 | G Ghidorah | NONE | works | — | — | — |
| EBP05-049 | Mecha-King Ghidorah | NONE | works | — | — | — |
| EBP05-050 | Godzilla(2026) | EACH | works | COUNT | `<Dominate> ... you can play this card from your hand with its rank reduced by 2` | — |
| EBP05-051 | Investigate the Anomaly! | NONE | works | — | — | — |
| EBP05-052 | Cocoon Threads Across the Sky | EACH | works | — | `<Opponent's Turn> ... all of your opponent's rank 6 or lower battle cards cannot engage with your monster card` | — |
| EBP05-053 | Pulse of Destruction | EACH | works | — | `<Opponent's Turn> At the beginning of the counter phase ... <Destroy> 1 of your opponent's battle cards` | — |
| EBP05-054 | Gaze of Godzilla | EACH | ruled | — | `Each player returns all the cards in their hand to their deck and shuffles. Then, your opponent draws cards until they have 3 cards in their hand` | Every player returns their hand, then every opponent draws until they have 3 cards, since "your opponent" refers back to the players the sweep hit. |
| EBP05-055 | Final Battle | SINGLE | works | COUNT | `<Destroy> all of your opponent's battle cards in zones with numbers equal to or lower than ... / <Dominate>` | — |
| EBP05-056 | Uranium Heat Beam | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as that card` | — |
| EBP05-057 | Operation Freezing Maser! | PICK_ANY | ruled | — | `Choose 1 of your opponent's zones. <Destroy> all ... / <Destroy> 1 of your opponent's 《Destoroyah》 battle cards in their zones` | Each mode keeps its own scope: the zone mode hits one zone (and its adjacent zones) of one opponent chosen at resolution, the other mode picks from any opponent. |
| EBP05-058 | Crystal Prison | NONE | works | — | — | — |
| EBP05-059 | Relentless Menace | EACH | works | — | `<Opponent's Turn> When you discard a 《Destoroyah》 battle card from your hand by your opponent's effect` | — |
| EBP05-060 | Bonds of Kinship | EACH | works | — | `<Opponent's Turn> Your 《Godzilla》 monster cards lose their abilities` | — |
| EBP05-061 | King Ghidorah Emerges | NONE | works | — | — | — |
| EBP05-062 | Gravity Beam | SINGLE | works | — | `Your opponent's <Rage> becomes half its current value, rounded up` | — |
| EBP05-063 | Destruction Beam | SINGLE | ruled | — | `<Destroy> 1 of your opponent's lowest ranked battle cards` | Choose one opponent at resolution (row 7), then destroy 1 of that opponent's lowest ranked battle cards; ranks are not compared across opponents. |
| EBP05-064 | Operation Narukami | NONE | works | — | — | — |
| EBP05-065 | M Space Hunter Nebula Aliens' Trap | EACH | works | — | `<Opponent's Turn> All battle cards in your opponent's hand gain +1 rank` | — |
| EBP05-066 | Heat Ray | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as your monster card. If you <Destroy> 2 cards this way` | — |
| EBP05-067 | Operation Yahata | SINGLE | works | — | `Advance your opponent's monster card to zone 8` | — |

## Set EFC01

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| EFC01-001 | Godzilla(Gojika Festival) | NONE | works | — | — | — |
| EFC01-002 | Gigan(Gojika Festival) | NONE | works | — | — | — |
| EFC01-003 | Jet Jaguar(Gojika Festival) | NONE | works | — | — | — |
| EFC01-004 | Hedorah(2021) | SINGLE | ruled | COUNT | `reduce its rank by 1 for each battle card in your opponent's zones` | When playing it, choose one opponent in the pool and count that opponent's battle cards. |
| EFC01-005 | Godzilla Appears in Godzilla Festival | NONE | works | — | — | — |
| EFC01-006 | King Ghidorah's Defense | EACH | works | — | `<Opponent's Turn> If the opponent has 2 or less battle cards in their zones ... cannot be destroyed by your opponent's effects` | — |

## Set EPR

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| EPR-004 | Heat Ray | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as your monster card` | — |
| EPR-005 | Godzilla's Bite | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as your monster card` | — |
| EPR-014 | Anti-Gravity Beam | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as your monster card` | — |
| EPR-015 | Godzilla(GODZILLA THE RIDE: GREAT CLASH) | NONE | works | — | — | — |
| EPR-016 | KIJU Type 0 -G BREAKER- | NONE | works | — | — | — |
| EPR-017 | Godzilla(GODZILLA THE RIDE: GREAT CLASH) | NONE | works | — | — | — |
| EPR-018 | GODZILLA THE RIDE: GREAT CLASH | NONE | works | — | — | — |
| EPR-019 | Gravity Beam | SINGLE | works | — | `Your opponent discards cards until they have 3 cards` | — |
| EPR-020 | Godzilla(2003) | SINGLE | works | — | `reduce your opponent's <Rage> by 1 / <Your Turn> When your opponent's <Rage> becomes 0` | — |

## Set ESC01

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| ESC01-001 | Godzilla(1954) | EACH | works | GEOM | `same column as your opponent's monster card, this card gains +3000 counter power / When you successfully counter your opponent's monster card` | — |
| ESC01-002 | Godzilla(1995) | NONE | works | — | — | — |
| ESC01-003 | Godzilla(2016) 4th Form | NONE | works | — | — | — |
| ESC01-004 | Godzilla(2023) | NONE | works | — | — | — |
| ESC01-005 | King Ghidorah(1991) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's battle cards with rank equal to or lower than` | — |
| ESC01-006 | Mothra(imago)(1992) | NONE | works | — | — | — |

## Set ESD01

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| ESD01-002 | Godzilla(2023) | NONE | works | — | — | — |
| ESD01-003 | Godzilla(2023) | NONE | works | — | — | — |
| ESD01-004 | Godzilla(2023) | SINGLE | works | — | `your opponent discards cards until they have 2 cards` | — |
| ESD01-005 | Godzilla(2023) | SINGLE | works | — | `Your opponent discards cards until they have 4 cards` | — |
| ESD01-006 | Godzilla(2023) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 4 or lower battle cards` | — |
| ESD01-007 | Godzilla(2023) | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as this card` | — |
| ESD01-009 | Reinforcements | NONE | works | — | — | — |
| ESD01-010 | City of Tokyo | NONE | works | — | — | — |
| ESD01-011 | Godzilla(2023) | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| ESD01-012 | Godzilla(2023) | NONE | works | — | — | — |
| ESD01-013 | Ginza Annihilated | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 6 or lower battle cards` | — |
| ESD01-014 | Godzilla Emerges | NONE | works | — | — | — |
| ESD01-015 | Operation Wadatsumi | SINGLE | works | — | `Your opponent discards cards until they have 2 cards` | — |
| ESD01-016 | Heat Ray | SINGLE | works | GEOM | `<Destroy> all of your opponent's battle cards in the same column as your monster card` | — |

## Set ESD02

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| ESD02-002 | Godzilla(1989) | PICK_ANY | works | — | `<Destroy> 1 of your opponent's rank 4 or lower battle cards` | — |
| ESD02-003 | Godzilla(1992) | NONE | works | — | — | — |
| ESD02-004 | Godzilla(1994) | SINGLE | works | — | `<Destroy> all of your opponent's battle cards with a rank equal to or lower than the discarded card's rank` | — |
| ESD02-005 | Godzilla(1993) | SINGLE | works | — | `Reduce your opponent's <Rage> by 1` | — |
| ESD02-006 | Godzilla(1995) | EACH | ruled | COUNT | `For each strategy card your opponent has in play, this card gains +5000 threat level` | Read it against the turn player on an opponent's turn (row 6); on your own turn, count the opponent with the most strategy cards in play. |
| ESD02-007 | Mothra(larva)(1992) | NONE | works | — | — | — |
| ESD02-008 | Battra(larva) | NONE | works | — | — | — |
| ESD02-009 | Super-X | SINGLE | works | — | `reduce your opponent's <Rage> by 1` | — |
| ESD02-010 | Mothra(imago)(1992) | NONE | works | — | — | — |
| ESD02-011 | Battra(imago) | NONE | works | — | — | — |
| ESD02-012 | Mechagodzilla(1993) | EACH | works | GEOM | `If your opponent's monster card is rank IV or higher / same column as your opponent's monster card ... counter power` | — |
| ESD02-014 | The Legend of Infant Island | NONE | works | — | — | — |
| ESD02-015 | Burning Godzilla's Rampage | SINGLE | works | — | `Choose 1 of your opponent's zones. <Destroy> all of your opponent's battle cards in that zone and zones adjacent to it` | — |

## Set ESD03

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| ESD03-001 | Godzilla(2026) | NONE | works | — | — | — |
| ESD03-002 | Godzilla(2026) | EACH | works | — | `<Destroy> All rank 3 or lower battle cards of both players` | — |
| ESD03-003 | Godzilla(2026) | EACH | works | COUNT, GEOM | `<Opponent's Turn> <Dominate> ... <Destroy> all of your opponent's rank 6 or lower battle cards in the same column` | — |
| ESD03-004 | Godzilla(2026) | NONE | works | — | — | — |
| ESD03-005 | Godzilla(2026) | NONE | works | — | — | — |
| ESD03-006 | Godzilla(2023) | SINGLE | works | — | `Reduce your opponent's rank I monster card's <Rage> by 1` | — |
| ESD03-007 | Godzilla(2026) | EACH | works | COUNT | `<Dominate> ... you can play this card from your hand with its rank reduced by 1` | — |
| ESD03-008 | Humanity's Crime and Punishment | EACH | ruled | — | `each player chooses 1 battle card in their zones, and <Destroy> all other battle cards / your opponent discards cards until they have 2 cards` | Every player keeps one battle card, declared from you clockwise (AT-6.3.1), and the discard hits one opponent chosen at resolution (row 7). |

## Set ESD04

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| ESD04-001 | Destoroyah Larva Form | EACH | works | COUNT | `<Dominate> At the beginning of your end phase` | — |
| ESD04-002 | Destoroyah Aggregate Form | NONE | works | — | — | — |
| ESD04-003 | Destoroyah Flying Form | NONE | works | — | — | — |
| ESD04-004 | Destoroyah Perfect Form | SINGLE | works | COUNT | `reduce your opponent's <Rage> by 1 / <Dominate>` | — |
| ESD04-005 | Godzilla(1995) | EACH | works | — | `<Opponent's Turn> At the beginning of the counter phase ... <Destroy> all battle cards in your zones` | — |
| ESD04-006 | Godzilla vs. Destoroyah | EACH | works | — | `<Opponent's Turn> Your monster card gains +5000 threat level` | — |

## Set ESD05

| Card | Name | Scope | Status | Flags | Deciding text | Proposed ruling / reason |
|---|---|---|---|---|---|---|
| ESD05-001 | King Ghidorah(1991) | NONE | works | — | — | — |
| ESD05-002 | King Ghidorah(1991) | PICK_ANY | works | — | `choose any number of battle cards in your opponent's zones whose total rank is less than or equal to ... and <Destroy> them` | — |
| ESD05-003 | Dorat | EACH | works | COUNT | `<Dominate> <Enter> Send the top 3 cards of your deck` | — |
| ESD05-004 | Godzillasaurus | NONE | works | — | — | — |
| ESD05-005 | Engineered Future | NONE | works | — | — | — |
