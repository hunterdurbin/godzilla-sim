class_name MatchClock
extends RefCounted

## Each player's think time for the stats report
## (hunterdurbin/godzilla-sim-issue-tracker#44 row 5). The host's board starts
## a turn on TurnManager.turn_started; a client reads the host's numbers from
## the state broadcast (read_wire) and reports from those.
##
## Times are Time.get_ticks_msec() values of the process holding the clock.
## Each state packet carries the sender's tick time on its envelope (not in
## the state, whose deltas would then never be empty), and read_wire moves
## the times onto the receiver's clock
## (hunterdurbin/godzilla-sim-issue-tracker#50; one packet's network delay is
## ignored). A moved time can be negative: only 0 means "not started" /
## "none running".

## Think time per player id, finished turns only (close_turn adds the
## running one).
var elapsed_ms: Array[int] = [0, 0]
## When the first turn started (0 = not started).
var game_start_ms: int = 0
## When the running turn started (0 = none running).
var turn_start_ms: int = 0

## read_wire's sender_now_ms for a packet without one (tick times are >= 0).
const NO_SENDER_TIME: int = -1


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


## Add this clock to a state-broadcast dictionary.
func write_wire(data: Dictionary) -> void:
	data["stats_elapsed_ms"] = Array(elapsed_ms)
	data["stats_game_start_ms"] = game_start_ms
	data["stats_turn_start_ms"] = turn_start_ms


## Read the host's clock from a received state; missing keys keep their value.
## `sender_now_ms` is the host's tick time when it sent the state and `now_ms`
## this process's: the times move by their difference. NO_SENDER_TIME (an
## older host's packet) reads them as they are.
func read_wire(data: Dictionary, now_ms: int, sender_now_ms: int) -> void:
	var offset: int = now_ms - sender_now_ms if sender_now_ms != NO_SENDER_TIME else 0
	if data.has("stats_elapsed_ms"):
		var arr: Array = data["stats_elapsed_ms"]
		if arr.size() >= 2:
			elapsed_ms = [int(arr[0]), int(arr[1])]
	if data.has("stats_game_start_ms"):
		game_start_ms = _shifted(int(data["stats_game_start_ms"]), offset)
	if data.has("stats_turn_start_ms"):
		turn_start_ms = _shifted(int(data["stats_turn_start_ms"]), offset)


## A sender time on this clock. 0 ("none") stays 0; a started time the offset
## lands on 0 moves 1 ms back so it still reads as started.
static func _shifted(sender_ms: int, offset: int) -> int:
	if sender_ms == 0:
		return 0
	var local_ms: int = sender_ms + offset
	return local_ms if local_ms != 0 else -1
