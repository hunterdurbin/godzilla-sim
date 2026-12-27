class_name MatchClock
extends RefCounted

## Each player's think time for the stats report
## (hunterdurbin/godzilla-sim-issue-tracker#44 row 5). Only the host keeps one
## (a relay host or the dedicated server reports; a client's stays at zero):
## MatchHost starts a turn on TurnManager.turn_started.
##
## Times are Time.get_ticks_msec() values; 0 means "not started" / "none
## running".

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
	elif turn_start_ms != 0:
		elapsed_ms[1 - player_id] += now_ms - turn_start_ms
	turn_start_ms = now_ms


## Charge the running turn to `active_player_id` and stop it (game over).
func close_turn(active_player_id: int, now_ms: int) -> void:
	if turn_start_ms != 0:
		elapsed_ms[active_player_id] += now_ms - turn_start_ms
		turn_start_ms = 0


## Milliseconds since the first turn started (0 before it).
func total_ms(now_ms: int) -> int:
	return now_ms - game_start_ms if game_start_ms != 0 else 0


func reset() -> void:
	elapsed_ms = [0, 0]
	game_start_ms = 0
	turn_start_ms = 0
