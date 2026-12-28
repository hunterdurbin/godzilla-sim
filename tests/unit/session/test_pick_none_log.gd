extends GdUnitTestSuite

## A pick from hidden cards that takes none logs the same entry whether or
## not one of them could be picked
## (hunterdurbin/godzilla-sim-issue-tracker#436): in the engine's tokens, in
## what the other player's client is sent, in the replay and in the exported
## log. Run on the dedicated server's own board, seat 1 picking, with a
## MultiplayerAPI that records in the network's place.

const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const PEER_0 := 20
const PEER_1 := 21

const LARVA := "ESD02-007_1_0"
const IMAGO := "ESD02-010_1_70"
const OTHER := "ESD01-005_1_71"
const SOURCE := "ESD01-005_1_0"

const SEARCH_ANSWER := &"_rpc_deck_search_resolved"
const HAND_ANSWER := &"_rpc_hand_card_selection_resolved"


## Records every RPC of the board's tree instead of sending it, as
## [peer, method, payload]; `sender` is the peer an answer comes from.
class RecordingApi extends MultiplayerAPIExtension:
	var sent: Array = []
	var sender := 0

	func _rpc(peer: int, _object: Object, method: StringName, args: Array) -> Error:
		sent.append([peer, String(method), args.duplicate(true)])
		return OK

	func _get_unique_id() -> int:
		return 1

	func _get_remote_sender_id() -> int:
		return sender

	func _get_peer_ids() -> PackedInt32Array:
		return PackedInt32Array([PEER_0, PEER_1])

	func _poll() -> Error:
		return OK

	func _object_configuration_add(_object: Object, _config: Variant) -> Error:
		return OK

	func _object_configuration_remove(_object: Object, _config: Variant) -> Error:
		return OK


## What one resolution showed.
class Seen:
	extends RefCounted
	## The engine's log tokens, whole.
	var tokens: Array = []
	## Every message to seat 0's client, a state message as its envelope.
	var messages: Array = []
	## The log tokens among them.
	var received: Array = []
	## The log lines of the replay's snapshots.
	var replayed: Array = []
	## The exported text, as each player and the replay's viewer reads it.
	var exported: Array[String] = []


var _api: RecordingApi
var _board: HeadlessBoard
var _board_path: NodePath
var _session: GameSession
var _sync: MultiplayerSync


func after_test() -> void:
	_close()


## The room GameRoom.setup builds, without the room; seat 1 holds OTHER in
## hand and `deck` as its deck, LARVA in zone 3.
func _open(deck: Array[String]) -> void:
	var net := NetContext.for_room({PEER_0: 0, PEER_1: 1})
	_board = HeadlessBoard.new()
	_board.name = "GameBoard"
	_session = GameSession.new()
	_session.name = "GameSession"
	_sync = MultiplayerSync.new()
	_sync.name = "MultiplayerSync"
	_sync.net = net
	var router := EffectUIRouter.new()
	router.name = "EffectUIRouter"
	router.net = net
	router.bind_all_prompts = true
	_session.add_child(_sync)
	_session.add_child(router)
	_board.add_child(_session)
	_api = RecordingApi.new()
	_board_path = NodePath(str(get_path()) + "/GameBoard")
	get_tree().set_multiplayer(_api, _board_path)
	add_child(_board)
	seed(436)
	_board.start_match(SessionConfig.new())
	_player().main_deck.assign(deck.map(_copy))
	_player().hand.assign([_copy("ESD01-005_1_80")])
	_player().push_zone_card(2, _copy(LARVA))
	_sync.flush_broadcast()
	_api.sent.clear()


func _close() -> void:
	if _board == null:
		return
	_session.discard_match()
	_board.free()
	_board = null
	get_tree().set_multiplayer(null, _board_path)


func _player() -> PlayerState:
	return _session.turn_manager.game_state.players[1]


func _copy(id: String) -> Dictionary:
	var card: Dictionary = Real.instance(id.get_slice("_", 0))
	card["id"] = id
	return card


func _answer(method: StringName, value: Variant) -> void:
	_api.sender = PEER_1
	_sync.call(method, value)
	_api.sender = 0


## Seat 1's `body` (Callable(handler: EffectHandler)) resolves as an ability
## on a fresh board, each prompt answered with `answers` ([method, value]);
## what it showed.
func _resolve(body: Callable, answers: Array, deck: Array[String] = [IMAGO, OTHER]) -> Seen:
	_open(deck)
	var seen := Seen.new()
	var handler := _session.effect_handler
	var recorder := _session.setup_replay_recorder()
	handler.log_message.connect(func(token: Dictionary) -> void: seen.tokens.append(token.duplicate(true)))
	handler.check_timing.run_effect(1, _copy(SOURCE), func() -> void: await body.call(handler), "on_enter")
	for answer: Array in answers:
		_answer(answer[0], answer[1])
	_sync.flush_broadcast()
	for row: Array in _api.sent:
		if row[0] not in [0, PEER_0]:  # 0: to every client
			continue
		if row[1] != "_rpc_receive_state":
			seen.messages.append([row[1], row[2]])
			continue
		var envelope: Dictionary = bytes_to_var(StateCodec.unwrap_state_payload(row[2][0]))
		seen.messages.append([row[1], envelope])
		seen.received.append_array(envelope.get("log", []))
	recorder.on_state_changed()  # finish flushes the pending snapshot
	for snap: Dictionary in recorder.finish(-1, "", 0).snapshots:
		seen.replayed.append_array(snap.get("log_lines", []))
	for shown: Array in [[seen.received, 0], [seen.received, 1], [seen.replayed, GameLog.NO_VIEWER]]:
		var path := GameLogExport.export_log(shown[0], shown[1])
		seen.exported.append(GameLogExport.load_log_text(path))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_bool(handler.check_timing.has_active_effect()).override_failure_message("a prompt is still open").is_false()
	_close()
	return seen


func _assert_same_log(with_match: Seen, without: Seen) -> void:
	assert_array(with_match.tokens).is_equal(without.tokens)
	assert_array(with_match.received).is_equal(without.received)
	assert_array(with_match.replayed).is_equal(without.replayed)
	assert_array(with_match.exported).is_equal(without.exported)


func _results(seen: Seen) -> Array:
	return seen.received.filter(func(t: Dictionary) -> bool: return t.get("type") == "ability_resolved") \
			.map(func(t: Dictionary) -> String: return str(t.get(CauseScope.KEY_RESULT, "")))


func _all(_card: Dictionary) -> bool:
	return true


func _none(_card: Dictionary) -> bool:
	return false


# --- The deck ---

func _search(filter: Callable) -> Callable:
	return func(handler: EffectHandler) -> void: await handler.search_deck(1, filter, "")


## Every message to the other player is compared too: the card flights and
## how many messages there are.
func test_a_search_that_takes_no_card_logs_the_same() -> void:
	var skip := [[SEARCH_ANSWER, "{}"]]
	var with_match: Seen = _resolve(_search(_all), skip)
	var without: Seen = _resolve(_search(_none), skip)

	assert_array(_results(with_match)).is_equal([CauseScope.RESULT_NO_EFFECT])
	assert_array(_results(without)).is_equal([CauseScope.RESULT_NO_EFFECT])
	_assert_same_log(with_match, without)
	assert_array(with_match.messages).is_equal(without.messages)


func test_an_evolve_that_takes_no_card_logs_the_same() -> void:
	var evolve := func(handler: EffectHandler) -> void: await handler.perform_evolution(1, 2)
	var answers := [[&"_rpc_choice_resolved", 0], [SEARCH_ANSWER, "{}"]]
	var with_match: Seen = _resolve(evolve, answers, [IMAGO, OTHER])
	var without: Seen = _resolve(evolve, answers, ["ESD01-005_1_70", OTHER])

	assert_array(_results(with_match)).is_equal([CauseScope.RESULT_NO_EFFECT])
	_assert_same_log(with_match, without)
	assert_array(with_match.messages).is_equal(without.messages)


## The question comes before any card is seen.
func test_a_refused_search_still_reads_declined() -> void:
	var evolve := func(handler: EffectHandler) -> void: await handler.perform_evolution(1, 2)
	var seen: Seen = _resolve(evolve, [[&"_rpc_choice_resolved", 1]])
	assert_array(_results(seen)).is_equal([CauseScope.RESULT_DECLINED])


# --- The hand ---

## Without a card to pick no prompt opens, so its highlight is not sent: only
## the log is compared.
func test_a_hand_pick_that_takes_no_card_logs_the_same(pick: String,
		test_parameters := [["select_hand_card"], ["take_hand_card"], ["choose_hand_card"]]) -> void:
	var body := func(filter: Callable) -> Callable:
		return func(handler: EffectHandler) -> void: await handler.call(pick, 1, filter, "", true)
	var with_match: Seen = _resolve(body.call(_all), [[HAND_ANSWER, -1]])
	var without: Seen = _resolve(body.call(_none), [])

	assert_array(_results(with_match)).is_equal([CauseScope.RESULT_NO_EFFECT])
	_assert_same_log(with_match, without)


# --- A set of cards: hidden, or public ---

const POOL_PICKS := [["select_from_cards", SEARCH_ANSWER, "{}"],
		["select_cards_from_pool", &"_rpc_card_select_resolved", "[]"]]


## `pick` from `pool` (Callable(handler) -> Array[Dictionary]), of which
## `filter` says what may be picked, taking none.
func _pool_pick(pick: String, pool: Callable, filter: Callable) -> Callable:
	return func(handler: EffectHandler) -> void:
		var cards: Array[Dictionary] = []
		cards.assign(pool.call(handler))
		var matching: Array[Dictionary] = cards.filter(filter)
		if pick == "select_from_cards":
			await handler.select_from_cards(1, matching, cards, "", true)
		else:
			await handler.select_cards_from_pool(1, matching, cards, "", 0, 2)


func test_a_pick_from_unrevealed_deck_cards_that_takes_none_logs_the_same(pick: String, method: StringName,
		none: String, test_parameters := POOL_PICKS) -> void:
	var deck := func(_handler: EffectHandler) -> Array: return _player().main_deck
	var with_match: Seen = _resolve(_pool_pick(pick, deck, _all), [[method, none]])
	var without: Seen = _resolve(_pool_pick(pick, deck, _none), [[method, none]])

	assert_array(_results(with_match)).is_equal([CauseScope.RESULT_NO_EFFECT])
	_assert_same_log(with_match, without)
	assert_array(with_match.messages).is_equal(without.messages)


func test_a_pick_from_public_cards_still_reads_declined(pick: String, method: StringName, none: String,
		test_parameters := POOL_PICKS) -> void:
	var revealed := func(handler: EffectHandler) -> Array: return handler.take_deck_top(1, 2)
	var discard := func(handler: EffectHandler) -> Array:
		_player().discard_pile.assign(handler.game_state.players[1].take_deck_top_cards(1))
		return _player().discard_pile
	for pool: Callable in [revealed, discard]:
		var seen: Seen = _resolve(_pool_pick(pick, pool, _all), [[method, none]])
		assert_array(_results(seen)).is_equal([CauseScope.RESULT_DECLINED])


func test_a_skipped_discard_pile_search_still_reads_declined() -> void:
	var seen: Seen = _resolve(func(handler: EffectHandler) -> void:
			_player().discard_pile.assign([_copy("ESD01-005_1_90")])
			await handler.search_discard(1, _all, ""), [[SEARCH_ANSWER, "{}"]])
	assert_array(_results(seen)).is_equal([CauseScope.RESULT_DECLINED])
