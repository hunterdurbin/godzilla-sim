class_name TriggerFilters
extends RefCounted

## Pure clauses of the trigger-filter keys that need more than an equality,
## for TriggerGate (which reads the declarations, the event and the board).
## Every function is static and takes its inputs explicitly, so each clause
## is table-testable. No turn or phase is read here
## (scripts/tools/check_trigger_gate_reads.py).


## The condition keywords an automatic ability may declare. Each is a
## continuous ability that makes the automatic ability active only while its
## condition holds (10.3.3), so the ability triggers only then (10.6.2).
## TriggerGate checks them when the trigger condition occurs, against the
## master's monster zone, and never again: an ability already in standby
## resolves after the condition stops holding (10.6.7; ADR 0004). A new
## keyword is a row in TriggerEvent.AUTOMATIC_KEYS and a clause in
## TriggerGate._keywords_pass.


## "caused_by_opponent": true = only when the opponent's active effect is
## the cause; false = only when the master's own effect is. A rule (no
## active effect, `cause_player_id` -1: Crush, Overload) matches neither.
static func cause_matches(caused_by_opponent: bool, cause_player_id: int, master_id: int) -> bool:
	if cause_player_id < 0:
		return false
	return (cause_player_id != master_id) == caused_by_opponent


## "direction": "increase" / "decrease" against a value change; any other
## value ("both") passes.
static func direction_matches(direction: String, old_value: int, new_value: int) -> bool:
	match direction:
		"increase":
			return new_value > old_value
		"decrease":
			return new_value < old_value
	return true


## "card_type" / "source_card_type": "battle" | "strategy" | "monster".
static func card_is_type(card: Dictionary, card_type: String) -> bool:
	match card_type:
		"battle":
			return CardUtils.is_battle(card)
		"strategy":
			return CardUtils.is_strategy(card)
		"monster":
			return CardUtils.is_monster(card)
	return false


## "column": "monster" — zone `zone_idx` is in the column of the master's
## monster (zone number `monster_zone`; 0 = no anchor, fails). `cross_board`:
## the zone is on the opponent's board (on_opponent_zone_card_destroyed): the
## column the master shares with that opponent, the one the event names
## (pairwise, hunterdurbin/godzilla-sim-issue-tracker#211 row 9).
static func in_monster_column(monster_zone: int, zone_idx: int, cross_board: bool) -> bool:
	var anchor: int = monster_zone - 1
	if anchor < 0:
		return false
	if cross_board:
		return zone_idx in CardEffect.get_opponent_column_zones(anchor)
	return zone_idx in CardEffect.get_column_zones(anchor)


## <Dominate> (12.10.2), the one definition: the zone number of your invading
## monster is equal to or greater than the opponent's. EffectContext.is_dominate
## (continuous abilities) and TriggerGate (automatic ones) read it through
## dominate_holds.
static func is_dominate(own_zone: int, opponent_zone: int) -> bool:
	return own_zone >= opponent_zone


## Whether <Dominate> holds for `player_id` in `turn_player_id`'s `phase`:
## is_dominate against the most advanced monster of the opponent pool
## (GameState.opponent_pool, AT-6.1). PROVISIONAL at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 14): the β rules predate
## Dominate, so it compares against every opponent the pool holds — on your
## turn the most advanced opponent, on an opponent's turn the turn player, in
## your counter phase the counter opponent. A later "you choose a player"
## ruling changes only this function. At Head-to-head the pool is the one
## opponent, so it is the 12.10.2 comparison. An unset turn (-1) counts as
## `player_id`'s own. `live`: whether that turn is the live one, as the
## caller's view decides (GameState.opponent_pool; a trigger event is live,
## so it keeps the live counter opponent and isolation whatever its turn).
static func dominate_holds(state: GameState, player_id: int, turn_player_id: int,
		phase: CardEnums.GamePhase, live: bool) -> bool:
	var turn: int = turn_player_id if turn_player_id >= 0 else player_id
	return is_dominate(state.players[player_id].monster_zone,
			state.most_advanced_zone(state.opponent_pool(player_id, turn, phase, live)))
