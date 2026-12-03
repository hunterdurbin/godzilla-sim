class_name MatchClock
extends RefCounted

## Each player's think time for the stats report
## (hunterdurbin/godzilla-sim-issue-tracker#44 row 5). The host's board starts
## a turn on TurnManager.turn_started; a client reads the host's numbers from
## the state broadcast (read_wire) and reports from those.
##
## Times are Time.get_ticks_msec() values of the HOST's process; a client
## comparing them with its own clock is
## hunterdurbin/godzilla-sim-issue-tracker#50.

## Think time per player id, finished turns only (close_turn adds the
## running one).
var elapsed_ms: Array[int] = [0, 0]
## When the first turn started (0 = not started).
var game_start_ms: int = 0
## When the running turn started (0 = none running).
var turn_start_ms: int = 0


## `player_id`'s turn starts at `now_ms`; the turn before it (the other
## player's) is charged to that player.
func turn_started(player_id: int, now_ms: int) -> void:
	if game_start_ms == 0:
		game_start_ms = now_ms
	elif turn_start_ms > 0:
		elapsed_ms[1 - player_id] += now_ms - turn_start_ms
	turn_start_ms = now_ms


## Charge the running turn to `active_player_id` and stop it (game over).
func close_turn(active_player_id: int, now_ms: int) -> void:
	if turn_start_ms > 0:
		elapsed_ms[active_player_id] += now_ms - turn_start_ms
		turn_start_ms = 0


## Milliseconds since the first turn started (0 before it).
func total_ms(now_ms: int) -> int:
	return now_ms - game_start_ms if game_start_ms > 0 else 0


func reset() -> void:
	elapsed_ms = [0, 0]
	game_start_ms = 0
	turn_start_ms = 0


## Add this clock to a state-broadcast dictionary.
func write_wire(data: Dictionary) -> void:
	data["stats_elapsed_ms"] = Array(elapsed_ms)
	data["stats_game_start_ms"] = game_start_ms
	data["stats_turn_start_ms"] = turn_start_ms


## Read the host's clock from a received state; missing keys keep their value.
func read_wire(data: Dictionary) -> void:
	if data.has("stats_elapsed_ms"):
		var arr: Array = data["stats_elapsed_ms"]
		if arr.size() >= 2:
			elapsed_ms = [int(arr[0]), int(arr[1])]
	if data.has("stats_game_start_ms"):
		game_start_ms = int(data["stats_game_start_ms"])
	if data.has("stats_turn_start_ms"):
		turn_start_ms = int(data["stats_turn_start_ms"])
