extends GdUnitTestSuite

## A pick from hidden cards that takes none logs the same entry whether or
## not one of them could be picked
## (hunterdurbin/godzilla-sim-issue-tracker#436): in the engine's tokens, in
## what the other player's client is sent, in the replay and in the exported
## log. The messages to the other player's client are the same too, prompts
## and highlights included: an optional pick from a hand that holds a card
## always asks (hunterdurbin/godzilla-sim-issue-tracker#441). Run on the
## dedicated server's own board, seat 1 picking unless a test says seat 0,
## with a MultiplayerAPI that records in the network's place.

const Real := preload("res://tests/fixtures/real_cards.gd")
const States := preload("res://tests/fixtures/states.gd")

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
	## Every message to the other seat's client, a state message as its envelope.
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
## The seat that picks, and the cards in its hand.
var _seat := 1
var _hand: Array[String] = ["ESD01-005_1_80"]


func before_test() -> void:
	_seat = 1
	_hand = ["ESD01-005_1_80"]


func after_test() -> void:
	_close()


## The room GameRoom.setup builds, without the room; the picking seat holds
## `_hand` in hand and `deck` as its deck, LARVA in zone 3.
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
	_player().hand.assign(_hand.map(_copy))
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
	return _session.turn_manager.game_state.players[_seat]


func _copy(id: String) -> Dictionary:
	var card: Dictionary = Real.instance(id.get_slice("_", 0))
	card["id"] = id
	return card


func _answer(method: StringName, value: Variant) -> void:
	_api.sender = [PEER_0, PEER_1][_seat]
	_sync.call(method, value)
	_api.sender = 0


## The picking seat's `body` (Callable(handler: EffectHandler)) resolves as an ability
## on a fresh board, each prompt answered with `answers` ([method, value]);
## what it showed.
func _resolve(body: Callable, answers: Array, deck: Array[String] = [IMAGO, OTHER]) -> Seen:
	_open(deck)
	var seen := Seen.new()
	var handler := _session.effect_handler
	var recorder := _session.setup_replay_recorder()
	handler.log_message.connect(func(token: Dictionary) -> void: seen.tokens.append(token.duplicate(true)))
	handler.check_timing.run_effect(_seat, _copy(SOURCE), func() -> void: await body.call(handler), "on_enter")
	for answer: Array in answers:
		_answer(answer[0], answer[1])
	_sync.flush_broadcast()
	for row: Array in _api.sent:
		if row[0] not in [0, [PEER_1, PEER_0][_seat]]:  # 0: to every client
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


## The deck was searched and shuffled: the shuffle's line under the ability,
## which reads no result then, in every copy of the log
## (hunterdurbin/godzilla-sim-issue-tracker#428).
func _assert_shuffle_alone(seen: Seen) -> void:
	assert_array(_results(seen)).is_equal([""])
	for entries: Array in [seen.tokens, seen.received, seen.replayed]:
		assert_array(entries.map(func(t: Dictionary) -> String: return t["type"])) \
				.is_equal(["ability_resolved", "deck_shuffled"])
		assert_int(int(entries[1][CauseScope.KEY_CAUSE])).is_equal(int(entries[0][CauseScope.KEY_EID]))
	# As seat 0, seat 1 (whose deck it is) and a replay with no viewer export it.
	var theirs := "  %s shuffled their deck\n" % GameLog.player_name(1)
	assert_array(seen.exported.map(func(text: String) -> String: return text.substr(text.find("\n") + 1))) \
			.is_equal([theirs, "  You shuffled your deck\n", theirs])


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

	_assert_shuffle_alone(with_match)
	_assert_shuffle_alone(without)
	_assert_same_log(with_match, without)
	assert_array(with_match.messages).is_equal(without.messages)


## A found strategy card that EBP02-070 keeps from being played: the other
## player gets the engine's lines, one shuffle after what stopped the play
## (hunterdurbin/godzilla-sim-issue-tracker#428).
func test_a_locked_play_of_the_found_card_sends_one_shuffle_line() -> void:
	var plan := "EBP01-061_1_72"
	var seen: Seen = _resolve(func(handler: EffectHandler) -> void:
			handler.game_state.current_player_id = 1  # it locks its opponent's turn
			handler.game_state.players[0].place_strategy(0, _copy("EBP02-070_0_0"), 0)
			handler.play_strategy_from_effect(1, await handler.search_deck(1, _all, "")),
			[[SEARCH_ANSWER, JSON.stringify({"id": plan})]], [plan, OTHER])

	for entries: Array in [seen.tokens, seen.received, seen.replayed]:
		assert_array(entries.map(func(t: Dictionary) -> String: return t["type"])) \
				.is_equal(["ability_resolved", "continuous_stop", "deck_shuffled"])
		for i in [1, 2]:
			assert_int(int(entries[i][CauseScope.KEY_CAUSE])).is_equal(int(entries[0][CauseScope.KEY_EID]))
	assert_str(seen.exported[0]).ends_with("  %s shuffled their deck\n" % GameLog.player_name(1))
	assert_str(seen.exported[1]).ends_with("  You shuffled your deck\n")


func test_an_evolve_that_takes_no_card_logs_the_same() -> void:
	var evolve := func(handler: EffectHandler) -> void: await handler.perform_evolution(1, 2)
	var answers := [[&"_rpc_choice_resolved", 0], [SEARCH_ANSWER, "{}"]]
	var with_match: Seen = _resolve(evolve, answers, [IMAGO, OTHER])
	var without: Seen = _resolve(evolve, answers, ["ESD01-005_1_70", OTHER])

	_assert_shuffle_alone(with_match)
	_assert_same_log(with_match, without)
	assert_array(with_match.messages).is_equal(without.messages)


## The question comes before any card is seen.
func test_a_refused_search_still_reads_declined() -> void:
	var evolve := func(handler: EffectHandler) -> void: await handler.perform_evolution(1, 2)
	var seen: Seen = _resolve(evolve, [[&"_rpc_choice_resolved", 1]])
	assert_array(_results(seen)).is_equal([CauseScope.RESULT_DECLINED])


# --- The hand ---

const HAND_PICKS := [["select_hand_card", 0], ["select_hand_card", 1], ["take_hand_card", 0],
		["take_hand_card", 1], ["choose_hand_card", 0], ["choose_hand_card", 1]]
const HAND_SKIP := [[HAND_ANSWER, -1]]


func _hand_pick(pick: String, filter: Callable, allow_skip: bool = true) -> Callable:
	return func(handler: EffectHandler) -> void: await handler.call(pick, _seat, filter, "", allow_skip)


## The highlight messages the other player's client got.
func _highlights(seen: Seen) -> Array:
	return seen.messages.map(func(message: Array) -> String: return message[0]) \
			.filter(func(method: String) -> bool: return method.ends_with("_highlighted"))


func test_a_hand_pick_that_takes_no_card_shows_the_same(pick: String, seat: int,
		test_parameters := HAND_PICKS) -> void:
	_seat = seat
	var with_match: Seen = _resolve(_hand_pick(pick, _all), HAND_SKIP)
	var without: Seen = _resolve(_hand_pick(pick, _none), HAND_SKIP)

	assert_array(_results(with_match)).is_equal([CauseScope.RESULT_NO_EFFECT])
	_assert_same_log(with_match, without)
	assert_array(with_match.messages).is_equal(without.messages)
	assert_array(_highlights(without)).is_not_empty()


## An empty hand is public: nothing is asked (`_resolve` fails on an open prompt).
func test_an_optional_pick_from_an_empty_hand_asks_nothing(pick: String, seat: int,
		test_parameters := HAND_PICKS) -> void:
	_seat = seat
	_hand = []
	assert_array(_highlights(_resolve(_hand_pick(pick, _all), []))).is_empty()


## The cards that looked at the hand themselves: [card, hook, a hand with a
## card that fits (or pays off), one without].
const OWN_CHECKS := [
	["EBP03-012", "on_enter", "EBP01-061_1_80", "ESD01-005_1_80"],
	["EBP05-043", "on_revenge", "EBP05-013_1_80", "ESD01-005_1_80"],
	["EBP04-045", "apply_play_cost", "EBP01-016_1_80", "ESD01-005_1_80"],
	["ESC01-001", "apply_play_cost", "ESD01-005_1_80", "EBP01-061_1_80"],
]


func test_a_card_asks_whatever_the_hand_holds(card_id: String, hook: String, fitting: String, other: String,
		seat: int, test_parameters := _own_check_rows()) -> void:
	_seat = seat
	var use := func(handler: EffectHandler) -> void:
		var card := _copy("%s_%d_95" % [card_id, _seat])
		if hook == "apply_play_cost":
			await handler.mover.apply_play_cost(_seat, card, 2)
		else:
			await handler.get_effect(card).call(hook, EffectContext.create(handler.game_state, _seat, card, handler))
	_hand = [fitting]
	var with_match: Seen = _resolve(use, HAND_SKIP)
	_hand = [other]
	var without: Seen = _resolve(use, HAND_SKIP)

	_assert_same_log(with_match, without)
	assert_array(with_match.messages).is_equal(without.messages)
	assert_array(_highlights(without)).is_not_empty()
	_hand = []
	assert_array(_highlights(_resolve(use, []))).is_empty()


static func _own_check_rows() -> Array:
	var rows: Array = []
	for row: Array in OWN_CHECKS:
		for seat in range(2):
			rows.append(row + [seat])
	return rows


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


# --- The same id on several sides ---
# In these fixtures other seats, or another area of the same side, may hold a
# card of the same id (in a match they never do, MatchFactory): the result goes
# by the very card.

const MONSTER := "EBP03-011"


## The result logged when `picker` takes none in `body`
## (Callable(handler: EffectHandler, picker: PlayerState)).
func _result_of(state: GameState, picker: int, body: Callable) -> String:
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{}], "select_cards": [[]]}
	var session := States.make_session(state, input)
	var handler: EffectHandler = session["effect_handler"]
	var results: Array[String] = []
	handler.log_message.connect(func(token: Dictionary) -> void:
		results.append(str(token.get(CauseScope.KEY_RESULT, ""))))
	await handler.check_timing.run_effect(picker, _copy(SOURCE),
			func() -> void: await body.call(handler, state.players[picker]), "on_enter")
	(session["action_handler"] as ActionHandler).teardown()
	handler.teardown()
	assert_int(input.calls.size()).override_failure_message("the pick was not asked").is_equal(1)
	return results[0] if results.size() == 1 else str(results)


## A table where every seat but `picker` holds MONSTER in `others`, and
## `picker` holds it in each area of `own`.
func _table(seats: int, picker: int, own: Array[String], others: String) -> GameState:
	var opts: Dictionary = {}
	for pid in range(seats):
		var areas: Dictionary = {}
		for area: String in (own if pid == picker else [others]):
			areas[area] = [_copy(MONSTER)]
		opts["p%d" % pid] = areas
	var state := States.make_table(seats, opts)
	for pid in range(seats):
		if "discard" in (own if pid == picker else [others]):
			state.players[pid].discard_pile.append(_copy(MONSTER))
	return state


func _pick_from(area: String, pick: String) -> Callable:
	return func(handler: EffectHandler, picker: PlayerState) -> void:
		var pid := picker.player_id
		var pool: Array[Dictionary] = (picker.get(area) as Array[Dictionary]).duplicate()
		match pick:
			"search_discard":
				await handler.search_discard(pid, _all, "")
			"select_from_cards":
				await handler.select_from_cards(pid, pool, pool, "", true)
			"select_cards_from_pool":
				await handler.select_cards_from_pool(pid, pool, pool, "", 0, 2)


func test_a_discard_pile_pick_reads_declined_whoever_holds_the_same_monster_card(seats: int,
		test_parameters := [[2], [3], [4]]) -> void:
	for picker in range(seats):
		for pick: String in ["search_discard", "select_from_cards", "select_cards_from_pool"]:
			for own: Array[String] in [["discard"] as Array[String], ["discard", "monster_deck"] as Array[String]]:
				for others: String in ["monster_deck", "discard"]:
					var result: String = await _result_of(_table(seats, picker, own, others), picker,
							_pick_from("discard_pile", pick))
					assert_str(result).override_failure_message("seat %d of %d, %s, own %s, others %s: %s"
							% [picker, seats, pick, own, others, result]).is_equal(CauseScope.RESULT_DECLINED)


func test_a_hidden_pick_reads_no_effect_whoever_holds_the_same_monster_card(area: String,
		test_parameters := [["main_deck"], ["monster_deck"], ["hand"]]) -> void:
	for seats in [2, 4]:
		for picker in range(seats):
			for pick: String in ["select_from_cards", "select_cards_from_pool"]:
				for own: Array[String] in [[area] as Array[String], [area, "discard"] as Array[String]]:
					var result: String = await _result_of(_table(seats, picker, own, "discard"), picker,
							_pick_from(area, pick))
					assert_str(result).override_failure_message("seat %d of %d, %s, own %s: %s"
							% [picker, seats, pick, own, result]).is_equal(CauseScope.RESULT_NO_EFFECT)
