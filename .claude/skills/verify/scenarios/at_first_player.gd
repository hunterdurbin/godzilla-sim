extends RefCounted
## All Together: the first player is the one MatchFactory drew
## (TurnManager.first_player_id; AT-4.2.1, hunterdurbin/godzilla-sim-issue-tracker#269),
## with no go-first chooser, in a solo and a bot game alike; the board records
## it for save/replay (GameBoard._first_player_id). Sweep a few seeds to see
## a non-zero first player:
##   for s in 1 2 3 4 5; do SCENARIO_SEED=$s SCENARIO_SEATS=3 [SCENARIO_BOT=1] \
##     .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/at_first_player.gd; done


func run(v: Node) -> void:
	if v.gs.seat_count() < 3:
		v.note("FAIL needs SCENARIO_SEATS=3 or 4")
		return
	var drawn: int = v.tm.first_player_id
	v.note("first_player drawn=%d recorded=%d turn=%d current=%d" % [
			drawn, v.board._first_player_id, v.gs.turn_number, v.gs.current_player_id])
	if v.board.find_child("FirstPlayerContainer", true, false) != null:
		v.note("FAIL the go-first chooser opened at All Together")
		return
	if v.board._first_player_id != drawn:
		v.note("FAIL the board recorded first player %d, the draw was %d" % [v.board._first_player_id, drawn])
		return
	# The driver waits before run(): a bot seat may have finished turn 1.
	if v.gs.turn_number == 1 and v.gs.current_player_id != drawn:
		v.note("FAIL seat %d took turn 1, the draw was %d" % [v.gs.current_player_id, drawn])
		return
	v.shot("first_turn")
	v.note("ok: seat %d started" % drawn)
