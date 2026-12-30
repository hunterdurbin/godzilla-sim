extends GdUnitTestSuite

## An optional deck search on a hosted match
## (hunterdurbin/godzilla-sim-issue-tracker#418): the client is asked first,
## and is sent the deck's cards only once its player agrees; a resync while the
## question is open asks it again. Run on the dedicated server's own board,
## with a MultiplayerAPI that records in the network's place, and the client's
## answers given as it sends them.

const Real := preload("res://tests/fixtures/real_cards.gd")

const PEER_0 := 20
const PEER_1 := 21

const LARVA := "ESD02-007_1_0"
## The deck, copies found nowhere else in the match.
const DECK: Array[String] = ["ESD02-010_1_70", "ESD02-010_1_71", "ESD01-005_1_72"]

## The question's payload, the place of the card left out.
const QUESTION: Array = ['["STR_EFF_BTN_SEARCH","STR_EFF_BTN_DONT_EVOLVE"]',
		'STR_EFF_ASK_EVOLVE_FMT[{"card":"ESD02-007"}]', '["ESD02-007","ESD02-007"]']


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


var _api: RecordingApi
var _board: HeadlessBoard
var _board_path: NodePath
var _session: GameSession
var _sync: MultiplayerSync


## The room GameRoom.setup builds, without the room; seat 1's
## Mothra(larva)(1992) in zone 3 evolves.
func before_test() -> void:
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
	_board.start_match(SessionConfig.new())
	_player().main_deck.assign(DECK.map(_copy))
	_player().push_zone_card(2, _copy(LARVA))
	_api.sent.clear()


func after_test() -> void:
	_session.discard_match()
	_board.free()
	get_tree().set_multiplayer(null, _board_path)


func _player() -> PlayerState:
	return _session.turn_manager.game_state.players[1]


func _copy(id: String) -> Dictionary:
	var card: Dictionary = Real.instance(id.get_slice("_", 0))
	card["id"] = id
	return card


## Seat 1's client answers the question (0 Search, 1 Don't evolve).
func _answer(index: int) -> void:
	_api.sender = PEER_1
	_sync._rpc_choice_resolved(index)
	_api.sender = 0


## The prompts sent to seat 1, as [method, payload].
func _prompts() -> Array:
	return _api.sent.filter(func(row: Array) -> bool:
			return row[0] == PEER_1 and row[1] in ["_rpc_choice_requested", "_rpc_deck_search_requested"]) \
			.map(func(row: Array) -> Array: return [row[1], row[2]])


func _assert_only_the_question(where: String) -> void:
	var prompts := _prompts()
	assert_int(prompts.size()).override_failure_message("%s: %s" % [where, prompts]).is_equal(1)
	if prompts.size() == 1:
		assert_str(prompts[0][0]).is_equal("_rpc_choice_requested")
		assert_array((prompts[0][1] as Array).slice(0, 3)).is_equal(QUESTION)
	_assert_no_deck_card(where)


## No message to either player names a card of the deck.
func _assert_no_deck_card(where: String) -> void:
	var wire := JSON.stringify(_api.sent)
	for id in DECK:
		assert_bool(wire.contains(id)).override_failure_message("%s: sent %s" % [where, id]).is_false()


func test_the_deck_is_sent_only_after_the_player_agrees() -> void:
	_session.effect_handler.perform_evolution(1, 2)
	_assert_only_the_question("asked")

	_api.sent.clear()
	_answer(0)

	var searches := _prompts()
	assert_int(searches.size()).is_equal(1)
	if searches.size() == 1:
		assert_str(searches[0][0]).is_equal("_rpc_deck_search_requested")
		assert_array(JSON.parse_string(searches[0][1][0])).is_equal(DECK.slice(0, 2))
		assert_array(JSON.parse_string(searches[0][1][1])).is_equal(DECK)


## With the first player chosen: the client is told that too, ahead of the
## question (hunterdurbin/godzilla-sim-issue-tracker#420).
func test_a_resync_during_the_question_asks_it_again() -> void:
	var host: MatchHost = _session.match_host
	host.first_player_chosen(host.chooser(), 0)
	_session.effect_handler.perform_evolution(1, 2)
	_api.sent.clear()

	_sync.resync_client(PEER_1)

	_assert_only_the_question("resync")
	assert_array(_api.sent.filter(func(row: Array) -> bool: return row[0] == PEER_1) \
			.map(func(row: Array) -> String: return row[1])) \
			.is_equal(["_rpc_receive_state", "_rpc_cleanup_first_player", "_rpc_prompt_number",
			"_rpc_choice_requested"])


func test_a_declined_search_sends_no_deck_card() -> void:
	_session.effect_handler.perform_evolution(1, 2)
	_api.sent.clear()

	_answer(1)

	assert_array(_prompts()).is_empty()
	_assert_no_deck_card("declined")
	assert_array(_player().main_deck.map(func(card: Dictionary) -> String: return card["id"])).is_equal(DECK)


## Nothing is asked, and both players get the line that says why.
func test_a_blocked_evolve_sends_only_its_log_line() -> void:
	_player().monster_zone = 3
	_session.effect_handler.perform_evolution(1, 2)
	_sync.flush_broadcast()

	assert_array(_prompts()).is_empty()
	for peer: int in [PEER_0, PEER_1]:
		var lines: Array = []
		for row: Array in _api.sent:
			if row[0] != peer or row[1] != "_rpc_receive_state":
				continue
			var envelope: Dictionary = bytes_to_var(StateCodec.unwrap_state_payload(row[2][0]))
			for entry: Dictionary in envelope.get("log", []):
				lines.append([entry["type"], entry["card_id"], entry.get("result")])
		assert_array(lines).override_failure_message("peer %d: %s" % [peer, lines]) \
				.is_equal([["ability_resolved", LARVA, "blocked"]])
