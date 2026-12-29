extends RefCounted
## Turn ends with every automatic setting on and nobody acting
## (hunterdurbin/godzilla-sim-issue-tracker#432; ADR 0012 as amended): each
## step a setting confirms waits for the card flights of the steps before it,
## so the flight queue never holds two steps' flights at once and never speeds
## up because of them. Ends two turns at Normal, Fast and Off, the second with a
## battle card crushed by the advance, each with a refill, and a strategy card,
## rage and a draw at the next turn's start. End Main is pressed on a quiet
## board. Reports for each turn end: how long until the next main phase and
## until the board is quiet, the steps asked, the highest catch-up factor, and
## the flight groups that waited behind another step's (`piled`) or their own
## step's (`own`).
## RESULT line; PASS needs piled=0 at every speed, a factor of 1 wherever no
## step sent several groups itself, and no ceiling hit.
## Runs: hotseat, SCENARIO_BOT=1 and SCENARIO_SEATS=4.
##   SCENARIO_SEED=7 .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/auto_steps_wait.gd <shots>

## Cards that ask nothing at these phases, so no prompt stops the turn end.
const MONSTER := "ESD01-001"
const BATTLE := "ESD01-008"
const STRATEGY := "EBP01-062"
const MODES: Dictionary[String, int] = {
	"Normal": GameSettings.AnimationSpeed.NORMAL,
	"Fast": GameSettings.AnimationSpeed.FAST,
	"Off": GameSettings.AnimationSpeed.OFF,
}
const AUTO: Array[String] = ["auto_phase_advance", "auto_draw", "auto_discard_strategies",
	"auto_reset_rage", "auto_counter_check", "auto_advance"]

var _v: Node
var _queue: FlightQueue
## The step (confirmations asked so far) each flight group was emitted in.
var _step_of: Dictionary[int, int] = {}
var _causes_of: Dictionary[int, String] = {}
var _step: int = 0
var _max_factor: float = 1.0
var _piled: Dictionary[int, bool] = {}
var _own: Dictionary[int, bool] = {}
var _watching: bool = false
var _ok: bool = true


func run(v: Node) -> void:
	_v = v
	_queue = v.board.flight_queue
	var pin: SignalPlayerInput = v.board.session.player_input
	var tree: SceneTree = v.board.get_tree()
	var links: Array[Array] = [
		[tree.process_frame, _on_frame],
		[v.tm.events.card_flight, _on_flight],
		[pin.confirmation_requested, _on_step],
	]
	for link: Array in links:
		(link[0] as Signal).connect(link[1])
	for settings: Dictionary in v.board.turn_tracker.player_settings:
		for key: String in AUTO:
			settings[key] = true
		settings["confirm_main_phase_pass"] = false
	for mode: String in MODES:
		FlightQueue.forced_mode = MODES[mode]
		for crush: bool in [false, true]:
			if not await _end_turn(mode, crush):
				_ok = false
	FlightQueue.forced_mode = -1
	for link: Array in links:
		(link[0] as Signal).disconnect(link[1])
	links.clear()
	var steps: Node = v.board.get("auto_steps")
	var hits: int = steps.ceiling_hits if steps != null else 0
	v.note("RESULT %s ceiling_hits=%d" % ["PASS" if _ok and hits == 0 else "FAIL", hits])


## One turn end, from End Main to the next main phase. False when a step's
## flights waited behind another's.
func _end_turn(mode: String, crush: bool) -> bool:
	var v := _v
	if not await _until_a_person_acts():
		return false
	var seat: int = v.gs.current_player_id
	var next: int = v.gs.next_player(seat)
	_stage(seat, next, crush)
	await v.wait(0.6)
	while _queue.is_busy():
		await v.wait(0.05)
	_step = 0
	_step_of.clear()
	_causes_of.clear()
	_piled.clear()
	_own.clear()
	_max_factor = 1.0
	_watching = true
	var started := Time.get_ticks_msec()
	v.board.btn_end_main.pressed.emit()
	var at_ms := -1
	var shot := false
	for _i in range(1500):
		await v.board.get_tree().process_frame
		if not shot and _queue.is_busy() and Time.get_ticks_msec() - started > 500:
			shot = true
			v.shot("%s_seat%d" % [mode.to_lower(), seat])
		if v.gs.current_player_id != seat and v.gs.current_phase == CardEnums.GamePhase.MAIN \
				and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			at_ms = Time.get_ticks_msec() - started
			break
	while _queue.is_busy() and Time.get_ticks_msec() - started < 20000:
		await v.board.get_tree().process_frame
	var quiet_ms := Time.get_ticks_msec() - started
	_watching = false
	v.note("%s: seat %d's turn end%s: next main phase after %.2f s, board quiet after %.2f s, steps=%d groups=%d max_factor=%.2f piled=%d %s own=%d %s" % [
			mode, seat, " with a crush" if crush else "", at_ms / 1000.0, quiet_ms / 1000.0, _step, _step_of.size(), _max_factor,
			_piled.size(), _named(_piled), _own.size(), _named(_own)])
	return at_ms >= 0 and _piled.is_empty() and (not _own.is_empty() or is_equal_approx(_max_factor, 1.0))


func _until_a_person_acts() -> bool:
	for _i in range(400):
		if _v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION \
				and _v.board.session.table.is_played_here(_v.gs.current_player_id):
			return true
		_v.answer_turn_prompts()
		await _v.wait(0.1)
	_v.note("WARN no seat at this screen got a turn")
	return false


func _stage(seat: int, next: int, crush: bool) -> void:
	var ed: BoardEditor = _v.ed
	for pid: int in range(_v.gs.seat_count()):
		ed.set_current_monster(pid, ed.mint_card(MONSTER), "")
		ed.set_monster_zone(pid, 3 if pid in [seat, next] else 2) # no tie for the counter
	for pid: int in [seat, next]:
		var hand: Array = _v.gs.players[pid].hand
		while hand.size() > 2:
			ed.remove_from_hand(pid, 0)
		ed.set_rage(pid, 3)
	var ahead: int = _v.gs.players[seat].monster_zone # 0-based: the zone it steps into
	for zone: int in range(8):
		while _v.gs.players[seat].zone_has_cards(zone) and zone != ahead - 1:
			if ed.remove_from_zone(seat, zone, 0).is_empty():
				break
	if crush:
		ed.add_to_zone(seat, ahead, ed.mint_card(BATTLE), true)
	ed.set_strategy(next, 0, ed.mint_card(STRATEGY))


func _on_flight(flight: Dictionary) -> void:
	var group := int(flight.get(CardFlight.KEY_GROUP, -1))
	_step_of[group] = _step
	_causes_of[group] = str(flight.get(CardFlight.KEY_CAUSE, ""))


func _on_step(_seat: int, _prompt: String, _setting: String) -> void:
	_step += 1


func _on_frame() -> void:
	if not _watching:
		return
	_max_factor = maxf(_max_factor, _queue.catch_up_factor())
	if _queue._current == null:
		return
	var playing: int = _step_of.get(_queue._current.id, -1)
	for group in _queue._groups:
		if _step_of.get(group.id, -1) == playing:
			_own[group.id] = true
		else:
			_piled[group.id] = true


func _named(groups: Dictionary[int, bool]) -> Array[String]:
	var out: Array[String] = []
	for id: int in groups:
		out.append(_causes_of.get(id, "?"))
	return out
