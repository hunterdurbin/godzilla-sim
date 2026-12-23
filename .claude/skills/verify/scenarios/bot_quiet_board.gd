extends RefCounted
## Bots wait for a Quiet board before each answer
## (hunterdurbin/godzilla-sim-issue-tracker#256 acceptance): over a few
## rounds at Normal animation speed, every bot answer (a turn action, a
## prompt answer, a draw / next-turn confirmation) starts while the flight
## queue is not busy, unless that bot hit its ceiling (`quiet_board_ceiling_hits`).
## Each bot turn starts with a hand of playable battle and strategy cards, so
## its plays queue flights. Seat 0 (this screen) ends its main phase each
## turn. The check: when the engine first hears from a bot after asking it
## (the answer itself; for a turn action its first log line or flight), the
## queue was quiet at the start of that frame (the bot resumes on a timer,
## after the frame's start). `waited` counts the asks made while the board
## was still busy, the ones the gate held back.
## Runs: SCENARIO_BOT=1 (Solo v Bot) and SCENARIO_BOT=1 SCENARIO_SEATS=4 (a
## table of seat 0 and three bots):
##   SCENARIO_BOT=1 .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/bot_quiet_board.gd <shots>
## RESULT line: answers, violations, waited, ceiling hits; PASS needs no
## violations and at least one waited answer.

const ROUNDS := 3
const BOT_HAND: Array[String] = ["EBP02-031", "EBP02-031", "EBP04-089"]

var _v: Node
var _bot_seats: Array[int] = []
var _busy_at_frame: bool = false
var _asked: bool = false
var _asked_busy: bool = false
var _answers: int = 0
var _violations: int = 0
var _waited: int = 0
var _shots: int = 0
## [Signal, Callable] pairs connected by run, disconnected before it returns.
var _links: Array[Array] = []


func run(v: Node) -> void:
	_v = v
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	var bots := _bots()
	if bots.is_empty():
		v.note("FAIL no bot: run with SCENARIO_BOT=1")
		return
	for bot: BotPlayer in bots:
		_bot_seats.append(bot.bot_player_id)
	var gate: Variant = v.board.session.get("presentation_gate")
	var gated := 0
	for bot: BotPlayer in bots:
		if gate != null and bot.get("presentation_gate") == gate:
			gated += 1
	v.note("bot seats %s seats=%d gated=%d/%d" % [_bot_seats, v.gs.seat_count(), gated, bots.size()])
	var pin: SignalPlayerInput = v.board.session.player_input
	var tree: SceneTree = v.board.get_tree()
	_link(tree.process_frame, _on_frame)
	_link(v.tm.awaiting_player_action, _on_awaiting_action)
	_link(v.tm.turn_started, _on_turn_started)
	for sig: Signal in [pin.monster_rankup_requested, pin.choice_requested,
			pin.hand_discard_requested, pin.deck_search_requested, pin.deck_arrange_requested,
			pin.card_select_requested, pin.hand_card_selection_requested,
			pin.zone_target_requested, pin.zones_target_requested,
			pin.strategy_target_requested, pin.cards_revealed_requested,
			pin.opponent_choice_requested]:
		_link(sig, func(...args: Array) -> void: _ask(args[0]))
	_link(pin.confirmation_requested, _on_confirmation.unbind(2))
	_link(pin._answer_delivered, _on_answer.bind(true))
	_link(v.tm.log_message, _on_answer.bind(false).unbind(1))
	_link(v.tm.events.card_flight, _on_answer.bind(false).unbind(1))
	if v.gs.current_player_id in _bot_seats:
		_stock_bot_hand(v.gs.current_player_id)

	for _round in range(ROUNDS):
		if not await v.until_turn(0, 400):
			break
		await v.wait(1.0)
		v.note("round %d: answers=%d violations=%d waited=%d" % [_round, _answers, _violations, _waited])
		v.board.btn_end_main.pressed.emit()
		await v.wait(0.5)
	await v.until_turn(0, 400)
	for link: Array in _links:
		var sig: Signal = link[0]
		if sig.is_connected(link[1]):
			sig.disconnect(link[1])
	_links.clear() # the callables hold this script: a cycle otherwise
	var hits := 0
	for bot: BotPlayer in _bots():
		if "quiet_board_ceiling_hits" in bot:
			hits += bot.quiet_board_ceiling_hits
	v.shot("end")
	var ok := _violations == 0 and _waited > 0 and _answers > 0 and gated == bots.size()
	v.note("RESULT %s answers=%d violations=%d waited=%d ceiling_hits=%d turn=%d" % [
			"PASS" if ok else "FAIL", _answers, _violations, _waited, hits, v.gs.turn_number])


func _link(sig: Signal, callable: Callable) -> void:
	sig.connect(callable)
	_links.append([sig, callable])


func _bots() -> Array:
	var session: GameSession = _v.board.session
	if "bots" in session:
		return session.get("bots")
	var bot: BotPlayer = session.get("bot_player")
	return [] if bot == null else [bot]


func _on_frame() -> void:
	_busy_at_frame = _v.board.flight_queue.is_busy()


func _on_turn_started(seat: int) -> void:
	if seat in _bot_seats:
		_stock_bot_hand(seat)


## The bot's hand: only cards that ask the other seats nothing.
func _stock_bot_hand(seat: int) -> void:
	_v.ed.set_monster_zone(seat, 6)
	var hand: Array = _v.gs.players[seat].hand
	while not hand.is_empty():
		_v.ed.remove_from_hand(seat, 0)
	for id in BOT_HAND:
		_v.ed.add_to_hand(seat, _v.ed.mint_card(id))


func _ask(seat: int) -> void:
	if seat not in _bot_seats:
		return
	_asked = true
	_asked_busy = _v.board.flight_queue.is_busy()


func _on_awaiting_action(_valid: Array) -> void:
	_ask(_v.gs.current_player_id)


func _on_confirmation() -> void:
	_ask(_v.gs.current_player_id)


## The engine heard from someone; the first time after a bot ask it is that
## bot's answer. `exact`: the answer itself (the queue as it is now); else a
## turn action's first output, its own flights possibly queued already, so
## the queue as it was at the frame's start.
func _on_answer(exact: bool) -> void:
	if not _asked:
		return
	_asked = false
	_answers += 1
	var busy: bool = _v.board.flight_queue.is_busy() if exact else _busy_at_frame
	if _asked_busy:
		_waited += 1
	if busy:
		_violations += 1
		_v.note("VIOLATION answer %d while the flight queue was busy (seat %d turn %d phase %d)" % [
				_answers, _v.gs.current_player_id, _v.gs.turn_number, _v.gs.current_phase])
	elif _asked_busy and _shots < 6:
		_shots += 1
		_v.shot("waited_%02d" % _shots)
