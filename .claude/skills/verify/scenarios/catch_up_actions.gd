extends RefCounted
## The flight queue catches up instead of holding a person's actions
## (hunterdurbin/godzilla-sim-issue-tracker#338 acceptance; ADR 0012 as
## amended), at Normal animation speed, through the real BoardInputRouter:
##   A: seat 0 gains rage three times, 0.1 s apart (much less than a flight):
##      each press is accepted at once (the engine's rage goes up in the same
##      frame), the queue catches up (`catch_up_factor` > 1 while groups
##      wait), and the rage cards launch onto the stack in order, slot by slot.
##   B: (SCENARIO_BOT=1) seat 0 ends its main phase; the bot plays its turn;
##      the moment seat 0 awaits its next action with flights still queued,
##      it plays a battle card: accepted at once, and the queue drains with
##      the card landed in its zone.
## RESULT line: presses accepted, max factor seen, landing order, drain time.
## Run: [SCENARIO_BOT=1] .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/catch_up_actions.gd <shots>

const MONSTER := "ESD01-001"
const BATTLE := "EBP02-031"
const BOT_HAND: Array[String] = ["EBP02-031", "EBP02-031", "EBP04-089"]

var _v: Node
var _max_factor: float = 1.0
var _max_backlog: int = 0
var _launches: Array[float] = []
var _ok: bool = true


func run(v: Node) -> void:
	_v = v
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	var queue: FlightQueue = v.board.flight_queue
	var tree: SceneTree = v.board.get_tree()
	var watch := func() -> void:
		_max_factor = maxf(_max_factor, queue.catch_up_factor())
		_max_backlog = maxi(_max_backlog, queue._groups.size())
	tree.process_frame.connect(watch)
	var on_launch := func(to: Rect2) -> void:
		_launches.append(to.get_center().y)
	queue.rage_card_launched.connect(on_launch)
	# Head-to-head: seat 0; an All Together table (every seat at this
	# screen): whichever seat goes first.
	var seat := 0
	if v.gs.seat_count() > 2:
		for _i in range(160):
			if v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
				break
			v.answer_turn_prompts()
			await v.wait(0.25)
		seat = v.gs.current_player_id
	if not await v.until_turn(seat):
		_fail("seat %d never got a turn" % seat)
	else:
		await v.wait(2.0) # the opening draws' flights
		await _gain_rage_three_times(seat)
		if not v.board.session.bots.is_empty():
			await _play_during_bot_flights()
	tree.process_frame.disconnect(watch)
	queue.rage_card_launched.disconnect(on_launch)
	v.note("RESULT %s max_factor=%.2f max_backlog=%d" % [
			"PASS" if _ok else "FAIL", _max_factor, _max_backlog])


func _gain_rage_three_times(seat: int) -> void:
	var v := _v
	var queue: FlightQueue = v.board.flight_queue
	var p0: PlayerState = v.gs.players[seat]
	var ids: Array[String] = []
	for _i in range(3):
		var card: Dictionary = v.ed.mint_card(MONSTER)
		v.ed.add_to_hand(seat, card)
		ids.append(str(card["id"]))
	await v.wait(1.0)
	await _drain()
	_launches.clear()
	_max_factor = 1.0
	var rage_before := p0.rage
	var started := Time.get_ticks_msec()
	for i in range(3):
		await v._until_awaiting_action()
		var before := p0.rage
		var accepted: bool = v.board.input_router.submit(
				BoardIntent.play(seat, CardEnums.ActionType.GAIN_RAGE, ids[i], -1, &"verify"))
		v.note("A seat %d press %d accepted=%s rage %d -> %d busy=%s groups=%d factor=%.2f" % [
				seat, i + 1, accepted, before, p0.rage, queue.is_busy(), queue._groups.size(),
				queue.catch_up_factor()])
		if not accepted or p0.rage != before + 1:
			_fail("press %d was not taken at once" % (i + 1))
		v.shot("a_press_%d" % (i + 1))
		await v.wait(0.1)
	v.shot("a_catching_up")
	var drained := await _drain()
	var took := (Time.get_ticks_msec() - started) / 1000.0
	v.shot("a_landed")
	# Each card on its own slot up the stack, in order: the launches step one
	# way (up a bottom board, down a mirrored one).
	var in_order := _launches.size() >= 3
	for k in range(1, _launches.size()):
		in_order = in_order and signf(_launches[k] - _launches[k - 1]) == signf(_launches[1] - _launches[0]) \
				and _launches[k] != _launches[k - 1]
	v.note("A rage %d -> %d stack=%d launches=%s in_order=%s max_factor=%.2f drained=%s after %.2fs" % [
			rage_before, p0.rage, v.board.board_for(seat).rage_stack_count(), _launches, in_order,
			_max_factor, drained, took])
	if not in_order:
		_fail("the rage cards did not launch in order up the stack")
	if _max_factor <= 1.0:
		_fail("the queue never caught up")
	if v.board.board_for(seat).rage_stack_count() != p0.rage:
		_fail("the stack shows %d, the state %d" % [v.board.board_for(seat).rage_stack_count(), p0.rage])


func _play_during_bot_flights() -> void:
	var v := _v
	var queue: FlightQueue = v.board.flight_queue
	v.ed.set_monster_zone(0, 1)
	var bot_hand: Array = v.gs.players[1].hand
	while not bot_hand.is_empty():
		v.ed.remove_from_hand(1, 0)
	for id: String in BOT_HAND:
		v.ed.add_to_hand(1, v.ed.mint_card(id))
	var battle: Dictionary = v.ed.mint_card(BATTLE)
	v.ed.add_to_hand(0, battle)
	await v.wait(0.5)
	await _drain()
	v.board.btn_end_main.pressed.emit()
	# Seat 0's next action, the first frame it is awaited.
	var busy_at_turn := false
	for _i in range(2400):
		await v.board.get_tree().process_frame
		v.answer_turn_prompts()
		if v.gs.current_player_id == 0 and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			busy_at_turn = queue.is_busy()
			break
	# Every rank playable, staged in the frame the turn comes (no flight).
	v.ed.set_monster_zone(1, 7)
	v.ed.set_monster_zone(0, 1)
	if not busy_at_turn:
		# The bot waited for a Quiet board before passing
		# (hunterdurbin/godzilla-sim-issue-tracker#256), so its own
		# plays have landed: queue a burst on its board by effect instead.
		v.note("B the queue was quiet when seat 0's turn came: the bot's seat gains 3 rage by effect")
		v.h.gain_rage(1, 3)
	var id := str(battle["id"])
	var zones: Array[int] = v.board.selection.battle_zones(0, id)
	v.note("B seat 0 awaits its action busy=%s (at turn %s) groups=%d zones=%s" % [
			queue.is_busy(), busy_at_turn, queue._groups.size(), zones])
	v.shot("b_bot_flights_queued")
	if zones.is_empty():
		_fail("no zone for the battle card")
		return
	var accepted: bool = v.board.input_router.submit(
			BoardIntent.play(0, CardEnums.ActionType.PLAY_BATTLE, id, zones[0], &"verify"))
	var in_zone: bool = v.gs.players[0].zone_has_cards(zones[0])
	var in_hand := false
	for card: Dictionary in v.gs.players[0].hand:
		in_hand = in_hand or str(card.get("id", "")) == id
	v.note("B log %s in_hand=%s" % [v.log_tail(3), in_hand])
	v.note("B play accepted=%s in_zone=%s busy=%s groups=%d factor=%.2f catching_up=%s" % [
			accepted, in_zone, queue.is_busy(), queue._groups.size(), queue.catch_up_factor(),
			queue._catching_up])
	if not accepted or not in_zone:
		_fail("the play during the bot's flights was not taken at once")
	await v.wait(0.15)
	v.shot("b_catching_up")
	var drained := await _drain()
	v.shot("b_landed")
	await v.check_sync(0, "b_sync_seat0")
	v.note("B drained=%s" % drained)


func _drain() -> bool:
	for _i in range(400):
		if not _v.board.flight_queue.is_busy():
			return true
		await _v.wait(0.025)
	_fail("the queue never drained")
	return false


func _fail(why: String) -> void:
	_ok = false
	_v.note("FAIL " + why)
