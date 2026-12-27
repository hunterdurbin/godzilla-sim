extends GdUnitTestSuite

## The IntentPolicy seam and BoardInputRouter's gate (ADR 0009,
## hunterdurbin/godzilla-sim-issue-tracker#184;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 5, 21). The router
## asks its policy before every intent: a refusal is signalled
## (`intent_refused`) and nothing runs, not even the caller's step cleanup;
## looking (INSPECT, CHROME) and conceding are never refused; `allows`
## probes the policy without running or signalling anything, for the
## board's offer narrowing. The pad's hovered play (`play_hand_card`) opens
## no step for a card the pick would not offer, and backs out of one it
## opened even under a policy refusing CANCEL.


## Refuses every intent of the kinds in `refused`; records what it was asked.
class KindPolicy extends IntentPolicy:
	var refused: Array[int] = []
	var asked: Array[BoardIntent] = []

	func allows(intent: BoardIntent) -> bool:
		asked.append(intent)
		return intent.kind not in refused


class RecordingCommands extends MatchCommands:
	var calls: Array = []

	func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
		calls.append(["submit_action", action, params])

	func resolve_choice(seat: int, index: int) -> void:
		calls.append(["choice", seat, index])


## EndGameController's concede, recorded.
class FakeEndGame extends RefCounted:
	var conceded: Array[int] = []

	func concede(loser_id: int) -> void:
		conceded.append(loser_id)


## The board fields the router's executor reads, and a log of the calls.
class FakeBoard extends Node:
	## The GameSession the router finds (BoardModule.find_session): its
	## commands record, and its match (a client's, no engine) is one blank
	## seat whose turn it is.
	var session: GameSession
	## The session's commands, recorded.
	var commands := RecordingCommands.new()
	var end_game := FakeEndGame.new()
	var trail: Array[String] = []
	## The board's FlightQueue (BoardInputRouter tells it of a drop); null
	## unless a test sets one.
	var flight_queue: FlightQueue = null
	## Seat 0's player state, for a PLAY's hand index.
	var hand_state: PlayerState:
		get: return session.match.player(0)
	## The board's one open ask (BoardAsks): the router stages intents there.
	var asks: BoardAsks = null

	## Named GameBoard and holding a GameSession, so the router's
	## `BoardModule.find_session` / `find_table` find it (its TableView
	## unbound).
	func _init() -> void:
		name = "GameBoard"
		session = GameSession.new()
		session.name = "GameSession"
		session.commands = commands
		session.client_match.seat_blanks(1)
		var sync := MultiplayerSync.new()
		sync.name = "MultiplayerSync"
		session.add_child(sync)
		add_child(session)

	func before_action_sent() -> void:
		trail.append("before_action_sent")

	func close_advance_confirmation() -> void:
		trail.append("close_advance_confirmation")


class RecordingActionOffers extends ActionOffers:
	## What `offers_hand_play` answers (the rules and the policy's PLAY).
	var offers_play: bool = true

	func _ready() -> void:
		pass # No board scene: nothing to resolve.

	func offers_hand_play(_card: Control, _action: CardEnums.ActionType) -> bool:
		return offers_play


## The board's PlayDrag, recorded: the pickups it began.
class RecordingDrag extends PlayDrag:
	var begun: Array[BoardIntent] = []

	func _ready() -> void:
		pass # No board scene, no session.

	func begin(pickup: BoardIntent) -> void:
		begun.append(pickup)


## The board's asks, recorded: a BEGIN_ACTION opens the card pick (a play
## stage), a CANCEL closes it.
class RecordingAsks extends BoardAsks:
	var staged: Array[BoardIntent] = []
	var card_pick_open := false

	func _ready() -> void:
		pass # No board scene, no session.

	func owns(intent: BoardIntent) -> bool:
		return not intent.is_drag_pickup()

	func stage(intent: BoardIntent) -> void:
		staged.append(intent)
		if intent.kind == BoardIntent.Kind.BEGIN_ACTION:
			card_pick_open = true
		elif intent.kind == BoardIntent.Kind.CANCEL:
			card_pick_open = false

	func is_open(kind: StringName = &"") -> bool:
		return card_pick_open and (kind == &"" or kind == CardPickStage.KIND)


## Records the drops the router reports (`play_as_dropped`).
class DropQueue extends FlightQueue:
	var dropped: Array[String] = []

	func play_as_dropped(card_id: String) -> void:
		dropped.append(card_id)


## A queue that is always busy, recording each `catch_up`
## (hunterdurbin/godzilla-sim-issue-tracker#338).
class BusyQueue extends FlightQueue:
	var caught_up: int = 0

	func is_busy() -> bool:
		return true

	func catch_up() -> void:
		caught_up += 1


## A hand card the pad hovers: `is_selectable` is what the opened card
## pick made of it.
class FakeCard extends Control:
	var card_data: Dictionary = {"id": "ESD01-008_0_1"}
	var is_selectable: bool = false


var _board: FakeBoard
var _router: BoardInputRouter
var _offers: RecordingActionOffers
var _drag: RecordingDrag
var _asks: RecordingAsks
var _refused: Array[BoardIntent] = []
var _committed: Array[BoardIntent] = []


func before_test() -> void:
	_board = auto_free(FakeBoard.new())
	_router = BoardInputRouter.new()
	_board.add_child(_router)
	_offers = auto_free(RecordingActionOffers.new())
	_router._offers = _offers
	_drag = auto_free(RecordingDrag.new())
	_router._drag = _drag
	_asks = auto_free(RecordingAsks.new())
	_board.asks = _asks
	_refused.clear()
	_committed.clear()
	_router.intent_refused.connect(func(intent: BoardIntent) -> void: _refused.append(intent))
	_router.intent_committed.connect(func(intent: BoardIntent) -> void: _committed.append(intent))
	add_child(_board)


func after_test() -> void:
	if is_instance_valid(_board) and _board.is_inside_tree():
		remove_child(_board)


## Every staging intent run, in BoardAsks or PlayDrag.
func _staged() -> Array[BoardIntent]:
	var staged: Array[BoardIntent] = []
	staged.append_array(_asks.staged)
	staged.append_array(_drag.begun)
	return staged


func _choice_answer(index: int) -> BoardIntent:
	var intent := BoardIntent.answer(0, &"choice", &"choice_button")
	intent.value = index
	return intent


func _refuse(kinds: Array[int]) -> KindPolicy:
	var policy := KindPolicy.new()
	policy.refused = kinds
	_router.policy = policy
	return policy


# --- IntentPolicy ---

func test_the_default_policy_allows_every_kind() -> void:
	var policy := IntentPolicy.new()
	for kind: int in BoardIntent.Kind.values():
		assert_bool(policy.allows(BoardIntent.new(kind, 0, &"test"))).override_failure_message(
				"default policy refused %s" % BoardIntent.Kind.keys()[kind]).is_true()


# --- The gate ---

func test_under_the_default_policy_an_answer_runs() -> void:
	assert_bool(_router.submit(_choice_answer(2))).is_true()

	assert_array(_board.commands.calls).is_equal([["choice", 0, 2]])
	assert_int(_committed.size()).is_equal(1)
	assert_array(_refused).is_empty()


func test_a_refused_commit_is_signalled_and_nothing_runs() -> void:
	_refuse([BoardIntent.Kind.ANSWER])
	var cleanup_ran := [false]
	var intent := _choice_answer(1)

	var ran := _router.submit(intent, func() -> void: cleanup_ran[0] = true)

	assert_bool(ran).is_false()
	assert_array(_refused).contains_exactly([intent])
	assert_array(_committed).is_empty()
	assert_array(_board.commands.calls).is_empty()
	assert_bool(cleanup_ran[0]).override_failure_message(
			"a refused intent ran its step cleanup (the prompt would close)").is_false()


func test_a_refused_staging_intent_is_signalled_and_not_staged() -> void:
	_refuse([BoardIntent.Kind.BEGIN_ACTION])
	var intent := BoardIntent.begin_action(0, CardEnums.ActionType.PLAY_BATTLE, &"action_button")

	assert_bool(_router.submit(intent)).is_false()

	assert_array(_refused).contains_exactly([intent])
	assert_array(_staged()).is_empty()


func test_a_drag_pickup_starts_a_play_drag_only_when_allowed() -> void:
	var pickup := BoardIntent.pick_hand_card(0, "ESD01-008_0_1", -1, &"", &"drag")
	assert_bool(_router.submit(pickup)).is_true()
	assert_array(_drag.begun).contains_exactly([pickup])
	assert_array(_asks.staged).is_empty()

	_refuse([BoardIntent.Kind.PICK_HAND_CARD])
	assert_bool(_router.submit(pickup)).is_false()
	assert_array(_drag.begun).contains_exactly([pickup])


func test_a_stale_pick_with_no_ask_open_starts_no_drag() -> void:
	_board.asks = null
	_router.submit(BoardIntent.pick_hand_card(0, "ESD01-008_0_1", CardEnums.ActionType.GAIN_RAGE, &"", &"hand_card"))
	assert_array(_drag.begun).is_empty()


func test_an_allowed_intent_runs_its_cleanup_before_the_executor() -> void:
	var order: Array[String] = _board.trail
	var intent := BoardIntent.end_main(0, &"end_main_button")

	_router.submit(intent, func() -> void: order.append("cleanup"))

	assert_array(order).contains_exactly(["cleanup", "before_action_sent"])
	assert_array(_board.commands.calls).is_equal(
			[["submit_action", CardEnums.ActionType.PASS, {}]])


func test_looking_is_never_refused() -> void:
	var every_kind: Array[int] = []
	every_kind.assign(BoardIntent.Kind.values())
	var policy := _refuse(every_kind)
	for kind: BoardIntent.Kind in [BoardIntent.Kind.INSPECT, BoardIntent.Kind.CHROME]:
		var intent := BoardIntent.new(kind, 0, &"test")
		assert_bool(_router.allows(intent)).is_true()
		assert_bool(_router.submit(intent)).is_true()
	assert_array(_refused).is_empty()
	assert_array(policy.asked).override_failure_message(
			"the policy was asked about a read-only intent").is_empty()
	assert_array(_staged()).is_empty()


func test_conceding_is_never_refused_and_concedes_the_intents_seat() -> void:
	var every_kind: Array[int] = []
	every_kind.assign(BoardIntent.Kind.values())
	var policy := _refuse(every_kind)
	var intent := BoardIntent.concede(1, &"concede_button")

	assert_bool(_router.allows(BoardIntent.concede(1, BoardIntent.PROBE))).is_true()
	assert_bool(_router.submit(intent)).is_true()

	assert_array(_board.end_game.conceded).contains_exactly([1])
	assert_array(_committed).contains_exactly([intent])
	assert_array(_refused).is_empty()
	assert_array(policy.asked).override_failure_message(
			"the policy was asked about a concession").is_empty()


func test_a_probe_asks_the_policy_and_runs_and_signals_nothing() -> void:
	var policy := _refuse([BoardIntent.Kind.PLAY])
	var refused_probe := BoardIntent.play(0, CardEnums.ActionType.PLAY_BATTLE, "ESD01-008_0_1", 1, BoardIntent.PROBE)
	var allowed_probe := BoardIntent.begin_action(0, CardEnums.ActionType.PLAY_BATTLE, BoardIntent.PROBE)

	assert_bool(_router.allows(refused_probe)).is_false()
	assert_bool(_router.allows(allowed_probe)).is_true()

	assert_array(policy.asked).contains_exactly([refused_probe, allowed_probe])
	assert_array(_refused).is_empty()
	assert_array(_committed).is_empty()
	assert_array(_staged()).is_empty()


func test_the_pad_a_twin_of_a_refused_commit_is_signalled_once() -> void:
	_refuse([BoardIntent.Kind.ANSWER])
	_router.submit(_choice_answer(0))
	var twin := _choice_answer(0)
	twin.source = &"pad"
	_router.submit(twin)

	assert_int(_refused.size()).is_equal(1)


func test_the_pad_a_twin_of_a_refused_staging_intent_is_signalled_once() -> void:
	_refuse([BoardIntent.Kind.CANCEL])
	_router.submit(BoardIntent.cancel(0, &"cancel_key"))
	_router.submit(BoardIntent.cancel(0, &"pad"))

	assert_int(_refused.size()).override_failure_message(
			"one gesture (the pad's doubled A) signalled twice").is_equal(1)


# --- Installing a policy ---

func test_installing_a_policy_announces_a_policy_change() -> void:
	var changes := [0]
	_router.policy_changed.connect(func() -> void: changes[0] += 1)

	_router.policy = KindPolicy.new()
	_router.policy_answers_changed()

	assert_int(changes[0]).is_equal(2)


func test_a_null_policy_means_allow_all() -> void:
	_refuse([BoardIntent.Kind.ANSWER])
	_router.policy = null

	assert_object(_router.policy).is_not_null()
	assert_bool(_router.submit(_choice_answer(0))).is_true()
	assert_array(_refused).is_empty()


# --- The pad's hovered play (play_hand_card) ---

func _pad_hand(card: Control) -> CardManager:
	var hand: CardManager = auto_free(CardManager.new())
	hand.managed_cards.append(card)
	return hand


func test_a_pad_play_of_a_card_the_pick_would_not_offer_opens_no_step() -> void:
	_refuse([BoardIntent.Kind.CANCEL])
	_offers.offers_play = false
	var card: FakeCard = auto_free(FakeCard.new())

	var played := _router.play_hand_card(_pad_hand(card), card, CardEnums.ActionType.PLAY_BATTLE)

	assert_bool(played).is_false()
	assert_array(_staged()).override_failure_message(
			"a card the pick would not offer opened the card pick").is_empty()
	assert_array(_refused).is_empty()


func test_a_pad_play_backs_out_of_its_step_even_when_the_policy_refuses_cancel() -> void:
	_refuse([BoardIntent.Kind.CANCEL])
	var card: FakeCard = auto_free(FakeCard.new()) # The opened pick does not offer it

	var played := _router.play_hand_card(_pad_hand(card), card, CardEnums.ActionType.PLAY_BATTLE)

	assert_bool(played).is_false()
	assert_bool(_asks.is_open()).override_failure_message(
			"the policy's refused CANCEL left the pad's card pick open").is_false()
	assert_array(_refused).override_failure_message(
			"the pad's own back-out was signalled as a refusal").is_empty()


# --- A drag-and-drop play (hunterdurbin/godzilla-sim-issue-tracker#239 row 23) ---

func _drop_queue() -> DropQueue:
	var queue: DropQueue = auto_free(DropQueue.new())
	_board.flight_queue = queue
	for id: String in ["B", "S", "M", "R", "I"]:
		_board.hand_state.hand.append({"id": id})
	return queue


func test_a_card_dropped_on_its_place_plays_as_dropped_for_this_board() -> void:
	var queue := _drop_queue()

	_router.submit(BoardIntent.play(0, CardEnums.ActionType.PLAY_BATTLE, "B", 2, &"drag"))
	_router.submit(BoardIntent.play_strategy(0, "S", 1, &"drag"))
	_router.submit(BoardIntent.play(0, CardEnums.ActionType.PLAY_MONSTER, "M", -1, &"drag"))

	assert_array(queue.dropped).contains_exactly(["B", "S", "M"])
	assert_int(_board.commands.calls.size()).is_equal(3)


func test_a_discard_drop_a_button_play_or_a_refused_drop_is_no_drop() -> void:
	var queue := _drop_queue()

	_router.submit(BoardIntent.play(0, CardEnums.ActionType.GAIN_RAGE, "R", -1, &"drag"))
	_router.submit(BoardIntent.play(0, CardEnums.ActionType.INVADE, "I", -1, &"drag"))
	_router.submit(BoardIntent.play(0, CardEnums.ActionType.PLAY_BATTLE, "B", 2, &"action_button"))
	_refuse([BoardIntent.Kind.PLAY])
	_router.submit(BoardIntent.play(0, CardEnums.ActionType.PLAY_MONSTER, "M", -1, &"drag"))

	assert_array(queue.dropped).is_empty()


# --- Card flights never hold a person's action (hunterdurbin/godzilla-sim-issue-tracker#338) ---

func _busy_queue() -> BusyQueue:
	var queue: BusyQueue = auto_free(BusyQueue.new())
	_board.flight_queue = queue
	return queue


func test_a_commit_while_flights_play_runs_at_once_and_the_queue_catches_up() -> void:
	var queue := _busy_queue()

	assert_bool(_router.submit(_choice_answer(1))).is_true()
	assert_bool(_router.submit(BoardIntent.end_main(0, &"end_main_button"))).is_true()

	assert_array(_board.commands.calls).is_equal([["choice", 0, 1],
			["submit_action", CardEnums.ActionType.PASS, {}]])
	assert_int(queue.caught_up).is_equal(2)
	assert_array(_refused).is_empty()


func test_offers_are_not_narrowed_while_flights_play() -> void:
	_busy_queue()

	assert_bool(_router.allows(BoardIntent.begin_action(0, CardEnums.ActionType.GAIN_RAGE,
			BoardIntent.PROBE))).is_true()
	assert_bool(_router.allows(BoardIntent.end_main(0, BoardIntent.PROBE))).is_true()


func test_staging_and_an_auto_skipped_confirmation_do_not_catch_up() -> void:
	var queue := _busy_queue()

	_router.submit(BoardIntent.begin_action(0, CardEnums.ActionType.GAIN_RAGE, &"action_button"))
	_router.submit(BoardIntent.confirm_advance(0, &"auto_skip"))

	assert_int(queue.caught_up).is_equal(0)
	assert_int(_asks.staged.size()).is_equal(1)
