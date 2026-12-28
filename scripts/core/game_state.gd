class_name GameState
extends RefCounted

## Emitted by action_handler when a player wins; subscribed by turn_manager.
@warning_ignore("unused_signal")
signal game_over(winner_id: int, reason: String)

## How many players a match seats and which rules the engine plays by
## (GLOSSARY: Table). A separate axis from the format
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 2): HEAD_TO_HEAD seats
## exactly two, ALL_TOGETHER three or more (the engine is written for N
## seats, the product supports 3–4: hunterdurbin/godzilla-sim-issue-tracker#211 row 4).
enum Table { HEAD_TO_HEAD, ALL_TOGETHER }

## Pushed by get_opponent / get_opponent_of_current at an All Together table,
## where no player has a single opponent: the call site is unmigrated.
const NO_SINGLE_OPPONENT_ERROR := ("GameState.get_opponent: no single opponent at an All Together table; "
		+ "use get_opponents / previous_player (hunterdurbin/godzilla-sim-issue-tracker#217)")

## One PlayerState per seat; players[i].player_id == i. Seats sit in a
## circle and turns go clockwise 0→1→2→…: next_player is to your left,
## previous_player to your right (AT-4.2.2, AT-3.1.2;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 10).
var players: Array[PlayerState] = []
var table: Table = Table.HEAD_TO_HEAD
var current_player_id: int = 0
var current_phase: CardEnums.GamePhase = CardEnums.GamePhase.START
var current_sub_phase: int = 0
## The work of the current sub-phase, its phase's last, is done and the match
## waits at the pause after it ("Main Phase", "End Phase", "Next Turn") or was
## saved there: a load goes on from the pause
## (hunterdurbin/godzilla-sim-issue-tracker#417). TurnManager sets and clears it.
var sub_phase_done: bool = false
var turn_number: int = 0
var player_names: Array[String] = []
## The counter opponent of the counter phase under way (GLOSSARY: Counter
## opponent; hunterdurbin/godzilla-sim-issue-tracker#211 row 16), -1 while
## none is chosen. The counter phase sets and clears it; opponent_pool reads it.
var counter_opponent_id: int = -1


func _init(seats: int = 2, seat_table: Table = Table.HEAD_TO_HEAD) -> void:
	if (seat_table == Table.HEAD_TO_HEAD) != (seats == 2):
		push_error("GameState: %d seats do not fit the %s table" % [seats, Table.keys()[seat_table]])
	table = seat_table
	for pid in range(seats):
		players.append(PlayerState.new(pid))
		player_names.append("Player %d" % (pid + 1))


func seat_count() -> int:
	return players.size()


func is_all_together() -> bool:
	return table == Table.ALL_TOGETHER


## The seat whose turn comes after pid's: the player to pid's left.
func next_player(player_id: int) -> int:
	return (player_id + 1) % players.size()


## The seat whose turn comes just before pid's: the player to pid's right,
## whose zone 8 pid's monster invades into (GLOSSARY: Previous player;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 10). At Head-to-head,
## the opponent.
func previous_player(player_id: int) -> int:
	return (player_id - 1 + players.size()) % players.size()


## Every seat in turn order starting with pid: [pid, pid+1, …]. The order
## for "the turn player first, then the non-turn player" rules
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 15).
func seat_order_from(player_id: int) -> Array[int]:
	var order: Array[int] = []
	for offset in range(players.size()):
		order.append((player_id + offset) % players.size())
	return order


## pid's opponents, clockwise from pid's left: [pid+1, pid+2, …, pid-1],
## less the isolated players (is_isolated): in a counter phase they drop out
## of every query and target until it ends (AT-5.4.2;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 16). At Head-to-head,
## the one opponent. A projected turn keeps the isolated players
## (every_opponent).
func get_opponents(player_id: int) -> Array[PlayerState]:
	var opponents: Array[PlayerState] = []
	for player in every_opponent(player_id):
		if not is_isolated(player.player_id):
			opponents.append(player)
	return opponents


## pid's opponents, clockwise from pid's left, the isolated players
## included: the opponents of a projected turn, which the live counter phase
## does not isolate anyone in — EffectQueries.view_opponents picks between
## this and get_opponents (hunterdurbin/godzilla-sim-issue-tracker#271). At
## Head-to-head, the one opponent.
func every_opponent(player_id: int) -> Array[PlayerState]:
	var opponents: Array[PlayerState] = []
	for offset in range(1, players.size()):
		opponents.append(players[(player_id + offset) % players.size()])
	return opponents


## The highest monster zone number among `among` (0 for none): the most
## advanced monster's zone (AT-5.3.2.1, AT-5.4.1, <Dominate> 12.10.2).
func most_advanced_zone(among: Array[PlayerState]) -> int:
	var zone: int = 0
	for player in among:
		zone = maxi(zone, player.monster_zone)
	return zone


## The players of `among` whose monster is the most advanced
## (most_advanced_zone), in `among`'s order: a tie keeps every one.
func most_advanced(among: Array[PlayerState]) -> Array[PlayerState]:
	var zone := most_advanced_zone(among)
	var tied: Array[PlayerState] = []
	for player in among:
		if player.monster_zone == zone:
			tied.append(player)
	return tied


## The player of `player_ids` closest to winning: the most advanced monster
## (most_advanced: the nearest to an invasion victory, AT-3.1.2), the most
## counter points among a tie (the nearest to a counter-point victory,
## AT-5.4.4), the first in `player_ids`' order (clockwise) after that. -1 for
## none. A bot's heuristic (hunterdurbin/godzilla-sim-issue-tracker#211 row
## 20), not a rule: the counter opponent among a tie is the turn player's
## choice (counter_opponent_candidates, AT-5.4.1).
func closest_to_winning(player_ids: Array[int]) -> int:
	var among: Array[PlayerState] = []
	for pid in player_ids:
		among.append(players[pid])
	var best: PlayerState = null
	for player in most_advanced(among):
		if best == null or player.counter_points > best.counter_points:
			best = player
	return best.player_id if best else -1


## pid's opponent pool in `turn_player_id`'s `phase`, the opponents "your
## opponent" can mean (hunterdurbin/godzilla-sim-issue-tracker#211 row 6,
## AT-6.1; docs/adr/0011): only
## the turn player on an opponent's turn, only the counter opponent in pid's
## own counter phase (every opponent while none is chosen), otherwise every
## opponent, clockwise from pid's left. At Head-to-head, the one opponent.
## `live`: whether `turn_player_id`'s `phase` is the live turn, as the
## caller's view decides it (EffectQueries.is_live_view, the one definition;
## a trigger event is live). counter_opponent_id is the live turn player's
## choice and isolates only in the live turn: a projected counter phase of
## another seat has not chosen yet, so its pool is every opponent, none
## isolated (AT-5.4.1: chosen at the beginning of that counter phase;
## hunterdurbin/godzilla-sim-issue-tracker#271).
func opponent_pool(player_id: int, turn_player_id: int, phase: CardEnums.GamePhase,
		live: bool) -> Array[PlayerState]:
	if turn_player_id != player_id:
		return [players[turn_player_id]] as Array[PlayerState]
	if not live:
		return every_opponent(player_id)
	if phase == CardEnums.GamePhase.COUNTER and counter_opponent_id >= 0 \
			and counter_opponent_id != player_id:
		return [players[counter_opponent_id]] as Array[PlayerState]
	return get_opponents(player_id)


## The opponents `player_id` may choose as its counter opponent: the most
## advanced ones by monster zone number, clockwise from its left (AT-5.4.1;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 16). At Head-to-head, the
## opponent.
func counter_opponent_candidates(player_id: int) -> Array[int]:
	var candidates: Array[int] = []
	for opponent in most_advanced(get_opponents(player_id)):
		candidates.append(opponent.player_id)
	return candidates


## The player the turn player counters (5.15): the counter opponent once the
## counter phase chose it (AT-5.4.1), else the Head-to-head opponent
## (get_opponent_of_current, loud at an All Together table).
func get_counter_opponent() -> PlayerState:
	if counter_opponent_id >= 0:
		return players[counter_opponent_id]
	return get_opponent_of_current()


## Whether `player_id` is isolated: in the turn player's counter phase at an
## All Together table, an opponent other than the counter opponent. Its cards
## lose their abilities and it is treated as not there until the counter
## phase ends (AT-5.4.2; hunterdurbin/godzilla-sim-issue-tracker#211 row 16).
## Never at Head-to-head.
func is_isolated(player_id: int) -> bool:
	return counter_opponent_id >= 0 and table == Table.ALL_TOGETHER \
			and current_phase == CardEnums.GamePhase.COUNTER \
			and player_id != current_player_id and player_id != counter_opponent_id


func get_current_player() -> PlayerState:
	return players[current_player_id]


## Head-to-head only (see get_opponent).
func get_opponent_of_current() -> PlayerState:
	return get_opponent(current_player_id)


## pid's one opponent, at Head-to-head. At an All Together table there is
## none: pushes NO_SINGLE_OPPONENT_ERROR and returns the previous player, so
## an unmigrated call site is loud in sims rather than silently wrong.
func get_opponent(player_id: int) -> PlayerState:
	if table != Table.HEAD_TO_HEAD:
		push_error(NO_SINGLE_OPPONENT_ERROR)
	return players[previous_player(player_id)]
