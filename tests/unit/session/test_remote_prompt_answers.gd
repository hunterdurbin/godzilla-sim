extends GdUnitTestSuite

## Every remote prompt kind from the host to the client and back
## (hunterdurbin/godzilla-sim-issue-tracker#364): what the host asks arrives
## at the ClientBoard port typed, the answers a client's MatchCommands send
## are taken, and any other answer is refused with a warning, the prompt still
## open. ROWS has one row per kind; a kind without one fails.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const RED_A := "EBP03-030_1_1"
const RED_B := "EBP03-031_1_2"
const BLUE_A := "EBP03-042_1_3"
const BLUE_B := "EBP03-043_1_4"

const CLIENT_PEER := 21
const SEAT := 1
const HAND_SIZE := 3
const AWAITING := TurnManager.FlowState.AWAITING_ACTION
const PASS := CardEnums.ActionType.PASS
const GAIN_RAGE := CardEnums.ActionType.GAIN_RAGE

## JSON that is no index, for every place an answer names one in JSON.
const NOT_INDICES := ["-1", "0.5", "\"0\"", "\"x\"", "true", "null", "[0]", "{}", "1e999", "-1e999", "1e30"]

## Per kind:
##   facts    what the engine asks (`cards` facts by id: `_facts`)
##   shown    what reaches the client's port, in its arguments' order; a card
##            list by its ids (default: the facts' values)
##   legal    [MatchCommands method, its arguments after the seat, what the
##            engine receives]
##   refused  the arguments of the answer RPC
##   source   the resolving card, for the ability banner (optional)
var ROWS := {
	&"action_context": {
		"facts": {&"valid_actions": [GAIN_RAGE, PASS], &"playable": {"rage_cards": [0, 2]}},
		"shown": [[GAIN_RAGE, PASS], {"rage_cards": [0, 2], "valid_actions": [GAIN_RAGE, PASS]}],
		"legal": [
			["submit_action", [PASS], [PASS, {}]],
			["submit_action", [GAIN_RAGE, {"hand_index": 2}], [GAIN_RAGE, {"hand_index": 2}]],
		],
		"refused": [[GAIN_RAGE, ""], [GAIN_RAGE, "nope"], [GAIN_RAGE, "[0]"], [PASS, "null"], [99, ""], [-1, ""]] \
				+ _with_params("hand_index") + _with_params("zone_index") + _with_params("strategy_index"),
	},
	&"confirmation": {
		"facts": {&"prompt": "STR_DRAW", &"setting": "auto_draw"},
		"legal": [["resolve_confirmation", [], null]],
		"refused": [], # an answer without content
	},
	&"deck_search": {
		"facts": {&"matching": [RED_A], &"all_cards": [RED_A, BLUE_A], &"prompt": "P", &"allow_skip": true},
		"legal": [
			["resolve_deck_search", [{"id": RED_A, "name": "sent whole"}], {"id": RED_A}],
			["resolve_deck_search", [{}], {}],
		],
		"refused": [[""], ["nope"], ["null"], ["[]"], ["5"], ["\"%s\"" % RED_A], ['{"id":"%s"}' % BLUE_A],
				['{"id":["%s"]}' % RED_A], ['{"id":null}'], ['{"name":"x"}'], ['{"declined":true}']],
	},
	&"deck_arrange": {
		"facts": {&"cards": [RED_A, RED_B], &"prompt": "P"},
		"legal": [
			["resolve_deck_arrange", [_picks([RED_B, RED_A]), _picks([])],
					{"keep": [{"id": RED_B}, {"id": RED_A}], "discard": []}],
			["resolve_deck_arrange", [_picks([]), _picks([RED_A, RED_B])],
					{"keep": [], "discard": [{"id": RED_A}, {"id": RED_B}]}],
		],
		"refused": [["", ""], ["nope", "[]"], ["[]", "[]"], ["{}", "[]"], ["null", "null"],
				[_ids([RED_A]), "[]"], [_ids([RED_A, RED_A]), "[]"], [_ids([RED_A, RED_B]), _ids([RED_A])],
				[_ids([RED_A, RED_B]), "null"], [_ids([RED_A, 5]), "[]"], [_ids([RED_A, null]), "[]"],
				[_ids([RED_A, [RED_B]]), "[]"], [_ids([RED_A, {"id": RED_B}]), "[]"]],
	},
	&"card_select": {
		"source": "EBP03-011", # up to 1 red and up to 1 blue
		"facts": {&"matching": [RED_A, RED_B, BLUE_A, BLUE_B], &"all_cards": [RED_A, RED_B, BLUE_A, BLUE_B],
				&"prompt": "P", &"min_count": 1, &"max_count": 2},
		"legal": [
			["resolve_card_select", [_picks([RED_B])], [{"id": RED_B}]],
			["resolve_card_select", [_picks([BLUE_A, RED_A])], [{"id": BLUE_A}, {"id": RED_A}]],
			["resolve_card_select", [_picks([])], []],
		],
		"refused": [[""], ["nope"], ["null"], ["{}"], ["0"], [_ids([RED_A, RED_B])], [_ids([BLUE_B, BLUE_A])],
				[_ids([RED_A, RED_A])], [_ids([RED_A, BLUE_A, BLUE_B])], [_ids(["EBP03-030_1_9"])],
				[_ids([5])], [_ids([null])], [_ids([[]])], [_ids([{"id": RED_A}])]],
	},
	&"monster_rankup": {
		"facts": {&"monsters": [RED_A, BLUE_A, BLUE_B], &"valid_indices": [0, 2], &"prompt": "P"},
		"legal": [["resolve_monster_rankup", [2], 2]],
		"refused": [[1], [3], [-1]], # the rank-up is mandatory (5.15.1.2)
	},
	&"choice": {
		"facts": {&"options": ["A", "B"], &"prompt": "P", &"card_ids": ["", RED_A],
				&"source_refs": [{}, {"index": 2, "player_id": 1}], &"named_ids": [RED_A]},
		"legal": [["resolve_choice", [0], 0], ["resolve_choice", [1], 1]],
		"refused": [[-1], [2]],
	},
	&"hand_discard": {
		"facts": {&"count": 2, &"source_id": "S"},
		"legal": [["resolve_hand_discard", [[2, 0] as Array[int]], [2, 0]]],
		"refused": [[""], ["nope"], ["null"], ["{}"], ["2"], ["[]"], ["[0]"], ["[0,1,2]"], ["[0,3]"], ["[1,1]"]] \
				+ _in_lists("1"),
	},
	&"hand_card_selection": {
		"facts": {&"valid_indices": [0, 2], &"prompt": "P", &"allow_skip": true, &"source_id": "S"},
		"legal": [["resolve_hand_card_selection", [2], 2], ["resolve_hand_card_selection", [-1], -1]],
		"refused": [[1], [-2], [3]],
	},
	&"zone_target": {
		"facts": {&"target_player_id": 0, &"valid_zones": [2, 4], &"prompt": "P", &"allow_skip": true,
				&"card_id": "C", &"source_id": "S"},
		"legal": [["resolve_zone_target", [4], 4], ["resolve_zone_target", [-1], -1]],
		"refused": [[3], [-2], [8]],
	},
	&"zones_target": {
		"facts": {&"target_player_id": 0, &"valid_zones": [1, 2, 5], &"count": 2, &"up_to": true, &"prompt": "P",
				&"source_id": "S", &"constraints": {"weights": {1: 2, 2: 3, 5: 4}, "budget": 6}},
		"legal": [
			["resolve_zones_target", [[5, 1] as Array[int]], [5, 1]],
			["resolve_zones_target", [[] as Array[int]], []],
		],
		"refused": [[""], ["nope"], ["null"], ["{}"], ["1"], ["[3]"], ["[1,1]"], ["[1,2,5]"], ["[2,5]"]] \
				+ _in_lists("1"),
	},
	&"strategy_target": {
		"facts": {&"target_player_id": 0, &"valid_indices": [0, 2], &"prompt": "P", &"source_id": "S"},
		"legal": [["resolve_strategy_target", [2], 2]],
		"refused": [[1], [3], [-1]], # the prompt offers no skip
	},
}

## Prompts that offer no skip (or an exact count): kind -> [changed facts,
## the answers refused then].
const NO_SKIP := {
	&"deck_search": [{&"allow_skip": false}, [["{}"]]],
	&"hand_card_selection": [{&"allow_skip": false}, [[-1]]],
	&"zone_target": [{&"allow_skip": false}, [[-1]]],
	&"zones_target": [{&"up_to": false}, [["[]"], ["[1]"]]],
}


## The host's side of the wire: what it sends goes straight to `client`.
class HostSync extends MultiplayerSync:
	var client: MultiplayerSync

	func _remote_sender_id() -> int:
		return CLIENT_PEER

	func send_to_seat(_seat: int, rpc_method: Callable, args: Array = []) -> void:
		client.callv(rpc_method.get_method(), args)

	func send_to_peer(_peer_id: int, rpc_method: Callable, args: Array = []) -> void:
		client.callv(rpc_method.get_method(), args)


## The client's: what it sends goes straight to `host`.
class ClientSync extends MultiplayerSync:
	var host: MultiplayerSync
	## Under way to the host, while `held` is on: [method, args].
	var held: bool = false
	var under_way: Array = []

	func send_to_host(rpc_method: Callable, args: Array = []) -> void:
		if held:
			under_way.append([rpc_method.get_method(), args])
		else:
			host.callv(rpc_method.get_method(), args)

	func arrive() -> void:
		held = false
		for message: Array in under_way:
			host.callv(message[0], message[1])
		under_way.clear()


## Records each prompt as [kind, arguments].
class RecordingPort extends ClientBoard:
	var shown: Array = []

	func receive_action_context(actions: Array[int], playable: Dictionary) -> void:
		shown.append([&"action_context", [actions, playable]])

	func show_confirmation(prompt: String, setting: String) -> void:
		shown.append([&"confirmation", [prompt, setting]])

	func show_deck_search(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool) -> void:
		shown.append([&"deck_search", [matching, all_cards, prompt, allow_skip]])

	func show_deck_arrange(cards: Array[Dictionary], prompt: String) -> void:
		shown.append([&"deck_arrange", [cards, prompt]])

	func show_card_select(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> void:
		shown.append([&"card_select", [matching, all_cards, prompt, min_count, max_count]])

	func show_monster_rankup(monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> void:
		shown.append([&"monster_rankup", [monsters, valid_indices, prompt]])

	func show_choice(options: Array[String], prompt: String, card_ids: Array[String], source_refs: Array[Dictionary],
			named_ids: Array[String]) -> void:
		shown.append([&"choice", [options, prompt, card_ids, source_refs, named_ids]])

	func show_hand_discard(count: int, source_id: String) -> void:
		shown.append([&"hand_discard", [count, source_id]])

	func show_hand_card_selection(valid_indices: Array[int], prompt: String, allow_skip: bool, source_id: String) -> void:
		shown.append([&"hand_card_selection", [valid_indices, prompt, allow_skip, source_id]])

	func show_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, card_id: String, source_id: String) -> void:
		shown.append([&"zone_target", [target_player_id, valid_zones, prompt, allow_skip, card_id, source_id]])

	func show_zones_target(target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, source_id: String, constraints: Dictionary) -> void:
		shown.append([&"zones_target", [target_player_id, valid_zones, count, up_to, prompt, source_id, constraints]])

	func show_strategy_target(target_player_id: int, valid_indices: Array[int], prompt: String, source_id: String) -> void:
		shown.append([&"strategy_target", [target_player_id, valid_indices, prompt, source_id]])


## Records what the engine receives as [kind, seat, answer].
class RecordingInput extends SignalPlayerInput:
	var taken: Array = []

	func _deliver(key: String, seat: int, value: Variant) -> void:
		taken.append([StringName(key), seat, value])


class RecordingTurnManager extends TurnManager:
	var log_to: RecordingInput

	func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
		log_to.taken.append([&"action_context", SEAT, [action, params]])


## GAIN_RAGE takes hand cards 0 and 2, PASS nothing.
class FixedRules extends RulesEngine:
	func validate_action(_state: GameState, action: CardEnums.ActionType, params: Dictionary) -> bool:
		return action == PASS or (action == GAIN_RAGE and int(params.get("hand_index", -1)) in [0, 2])


var _host: HostSync
var _client: ClientSync
var _port: RecordingPort
var _input: RecordingInput
var _tm: RecordingTurnManager
var _commands: RemoteMatchCommands


func before_test() -> void:
	_host = auto_free(HostSync.new())
	_client = auto_free(ClientSync.new())
	_host.client = _client
	_client.host = _host
	_host.net = NetContext.for_room({CLIENT_PEER: SEAT})
	_port = RecordingPort.new()
	_client.client_board = _port
	_client._session = auto_free(GameSession.new())
	_commands = RemoteMatchCommands.new(_client)

	_input = RecordingInput.new()
	_tm = RecordingTurnManager.new()
	_tm.log_to = _input
	_tm.rules_engine = FixedRules.new()
	_tm.flow_state = AWAITING
	var hand: Array = []
	for i in HAND_SIZE:
		hand.append(Cards.battle(1, 5000, "HAND-%d" % i))
	_tm.game_state = States.make_state({"p1": {"hand": hand}})
	var session: GameSession = auto_free(GameSession.new())
	session.player_input = _input
	session._turn_manager = _tm
	_host._session = session


func after_test() -> void:
	_tm.teardown()


static func _picks(ids: Array) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for id: String in ids:
		cards.append({"id": id})
	return cards


static func _ids(ids: Array) -> String:
	return JSON.stringify(ids)


## GAIN_RAGE and PASS, each with `param` as every value that is no index.
static func _with_params(param: String) -> Array:
	var answers: Array = []
	for value: String in NOT_INDICES:
		answers.append([GAIN_RAGE, '{"hand_index":0,"%s":%s}' % [param, value]])
		answers.append([PASS, '{"%s":%s}' % [param, value]])
	return answers


## A list of `good` and each value that is no index.
static func _in_lists(good: String) -> Array:
	return NOT_INDICES.map(func(value: String) -> Array: return ["[%s,%s]" % [good, value]])


func _is_cards(kind: StringName, fact: StringName) -> bool:
	return _host.prompts._kinds[kind].facts[fact] == RemotePrompts._Wire.CARD_IDS


## The row's facts as the engine has them, `changed` over them.
func _facts(kind: StringName, changed: Dictionary = {}) -> Dictionary:
	var facts: Dictionary = ROWS[kind]["facts"].duplicate(true)
	facts.merge(changed, true)
	for fact: StringName in facts:
		if _is_cards(kind, fact):
			facts[fact] = StateCodec.ids_to_cards(facts[fact])
	return facts


func _open(kind: StringName, changed: Dictionary = {}) -> void:
	_input.taken.clear()
	_port.shown.clear()
	_host.prompts.open(kind, SEAT, _facts(kind, changed), {"card_id": ROWS[kind].get("source", ""), "label": ""})


func _answer_rpc(kind: StringName) -> StringName:
	return &"_rpc_submit_action" if kind == &"action_context" else StringName("_rpc_%s_resolved" % kind)


func _assert_refused(kind: StringName, args: Array) -> void:
	var where := "%s %s" % [kind, args]
	var warned: Array = []
	assert_error(func() -> void:
		_host.callv(_answer_rpc(kind), args)
		warned.append(true)).is_push_warning(any())
	assert_array(warned).override_failure_message(where + ": script error").is_equal([true])
	assert_array(_input.taken).override_failure_message(where).is_empty()
	assert_str(String(_host.prompts.kind())).override_failure_message(where).is_equal(String(kind))


func test_every_kind_has_a_row() -> void:
	assert_array(ROWS.keys()).contains_exactly_in_any_order(_host.prompts._kinds.keys())


func test_what_the_host_asks_reaches_the_clients_port_typed() -> void:
	for kind: StringName in ROWS:
		_open(kind)

		assert_int(_port.shown.size()).override_failure_message(kind).is_equal(1)
		if _port.shown.size() != 1:
			continue
		var got: Array = _port.shown[0][1].duplicate()
		var names: Array = ROWS[kind]["facts"].keys()
		for i in got.size():
			if _is_cards(kind, names[i]):
				got[i] = StateCodec.cards_to_ids(got[i])
		assert_str(String(_port.shown[0][0])).is_equal(String(kind))
		# As text: 2 and 2.0 differ there.
		assert_str(str(got)).override_failure_message("%s: %s" % [kind, got]) \
				.is_equal(str(ROWS[kind].get("shown", ROWS[kind]["facts"].values())))


func test_the_host_takes_every_legal_answer() -> void:
	for kind: StringName in ROWS:
		for legal: Array in ROWS[kind]["legal"]:
			_open(kind)

			_commands.callv(legal[0], (legal[1] if kind == &"action_context" else [SEAT] + legal[1]))

			var where := "%s %s: %s" % [kind, legal[1], _input.taken]
			assert_str(str(_input.taken)).override_failure_message(where).is_equal(str([[kind, SEAT, legal[2]]]))
			assert_bool(_host.prompts.is_open()).override_failure_message(where).is_false()


## Every other answer is refused, and the same prompt still takes a legal one.
func test_the_host_refuses_any_other_answer_and_keeps_asking() -> void:
	for kind: StringName in ROWS:
		_open(kind)
		for args: Array in ROWS[kind]["refused"]:
			_assert_refused(kind, args)

		var legal: Array = ROWS[kind]["legal"][0]
		_commands.callv(legal[0], (legal[1] if kind == &"action_context" else [SEAT] + legal[1]))
		assert_int(_input.taken.size()).override_failure_message(kind).is_equal(1)


## An optional hand pick no card fits (hunterdurbin/godzilla-sim-issue-tracker#441).
func test_a_hand_pick_with_nothing_on_offer_takes_only_the_skip() -> void:
	_open(&"hand_card_selection", {&"valid_indices": [] as Array[int]})
	assert_str(str(_port.shown)).is_equal(str([[&"hand_card_selection", [[], "P", true, "S"]]]))
	_assert_refused(&"hand_card_selection", [0])
	_commands.resolve_hand_card_selection(SEAT, -1)
	assert_str(str(_input.taken)).is_equal(str([[&"hand_card_selection", SEAT, -1]]))


func test_a_skip_is_refused_where_the_prompt_offers_none() -> void:
	for kind: StringName in NO_SKIP:
		_open(kind, NO_SKIP[kind][0])
		for args: Array in NO_SKIP[kind][1]:
			_assert_refused(kind, args)


## An answer to another kind, and one from another seat, whatever it says.
func test_only_the_asked_seats_answer_to_the_open_kind_is_taken() -> void:
	for kind: StringName in ROWS:
		var legal: Array = ROWS[kind]["legal"][0]
		var send := func() -> void:
			_commands.callv(legal[0], (legal[1] if kind == &"action_context" else [SEAT] + legal[1]))
		var other: StringName = &"choice" if kind != &"choice" else &"zone_target"
		_open(other)
		assert_error(send).is_push_warning(
				"[Sync] Rejected %s answer: no matching pending prompt" % kind)
		assert_str(String(_host.prompts.kind())).is_equal(String(other))

		_open(kind)
		_host.net.peer_player_map[CLIENT_PEER] = 0
		assert_error(send).is_push_warning(
				"[Sync] Rejected %s answer: sender %d doesn't own the prompt" % [kind, CLIENT_PEER])
		_host.net.peer_player_map[CLIENT_PEER] = SEAT
		assert_str(String(_host.prompts.kind())).is_equal(String(kind))
		assert_array(_input.taken).is_empty()


## The limits belong to the resolving card: without it, any two will do.
func test_a_pick_without_limits_takes_two_of_a_colour() -> void:
	_open(&"card_select")
	_host.prompts.open(&"card_select", SEAT, _facts(&"card_select"))

	_commands.resolve_card_select(SEAT, _picks([RED_A, RED_B]))

	assert_int(_input.taken.size()).is_equal(1)


# --- Long answers ---

## More entries than the prompt can take: refused by the length alone.
func test_a_list_longer_than_the_prompt_can_take_is_refused_as_such() -> void:
	var long := JSON.stringify(range(9000))
	_open(&"hand_discard")
	assert_error(func() -> void: _host._rpc_hand_discard_resolved(long)).is_push_warning(
			"[Sync] Rejected hand_discard: not a list of up to %d distinct indices" % HAND_SIZE)
	_open(&"zones_target")
	assert_error(func() -> void: _host._rpc_zones_target_resolved(long)).is_push_warning(
			"[Sync] Rejected zones_target: not a list of up to %d distinct zones" % _facts(&"zones_target")[&"valid_zones"].size())
	var ids := JSON.stringify(range(9000).map(func(i: int) -> String: return "C-%d" % i))
	_open(&"card_select")
	assert_error(func() -> void: _host._rpc_card_select_resolved(ids)).is_push_warning(
			"[Sync] Rejected card_select: count out of range")
	_open(&"deck_arrange")
	assert_error(func() -> void: _host._rpc_deck_arrange_resolved(ids, ids)).is_push_warning(
			"[Sync] Rejected deck_arrange: returned cards don't match offered set")


## A warning says what was wrong, never the whole answer.
func test_a_refusal_is_short_however_long_the_answer() -> void:
	var text := "x".repeat(5000)
	var texts: Array[String] = [text, JSON.stringify([text]), JSON.stringify({"id": text}),
			JSON.stringify(range(5000)), JSON.stringify({"hand_index": text}), JSON.stringify({text: 1})]
	var answers: Dictionary = {
		&"action_context": texts.map(func(t: String) -> Array: return [GAIN_RAGE, t]),
		&"deck_arrange": texts.map(func(t: String) -> Array: return [t, t]),
	}
	for kind: StringName in [&"deck_search", &"card_select", &"hand_discard", &"zones_target"]:
		answers[kind] = texts.map(func(t: String) -> Array: return [t])
	for kind: StringName in answers:
		_open(kind)
		for args: Array in answers[kind]:
			var judged: Variant = _host.prompts._kinds[kind].judge.call(args)
			assert_bool(judged is String and judged.length() < 300) \
					.override_failure_message("%s: %s" % [kind, str(judged).left(400)]).is_true()


# --- Sent again after its answer (hunterdurbin/godzilla-sim-issue-tracker#412) ---

func _send_legal_answer(kind: StringName) -> void:
	var legal: Array = ROWS[kind]["legal"][0]
	_commands.callv(legal[0], (legal[1] if kind == &"action_context" else [SEAT] + legal[1]))


## The player answers between the client's resync request and the host's reply:
## the reply asks again what the answer on its way settles.
func test_a_prompt_sent_again_while_its_answer_is_under_way_is_not_shown() -> void:
	for kind: StringName in ROWS:
		_open(kind)
		_client.reset_client_stream() # back on a new connection
		_client.held = true
		_send_legal_answer(kind)
		_host.prompts.resend(CLIENT_PEER)

		assert_int(_port.shown.size()).override_failure_message(kind).is_equal(1)
		_client.arrive()
		assert_int(_input.taken.size()).override_failure_message(kind).is_equal(1)

		# The next one is shown, however alike.
		_host.prompts.open(kind, SEAT, _facts(kind))
		assert_int(_port.shown.size()).override_failure_message(kind).is_equal(2)


## The link dropped after the answer, which the host never got.
func test_a_prompt_whose_answer_was_lost_with_the_link_is_shown_again() -> void:
	for kind: StringName in ROWS:
		_open(kind)
		_client.held = true
		_send_legal_answer(kind)
		_client.under_way.clear()
		_client.held = false
		_client.reset_client_stream()
		_host.prompts.resend(CLIENT_PEER)

		assert_int(_port.shown.size()).override_failure_message(kind).is_equal(2)
		_send_legal_answer(kind)
		assert_int(_input.taken.size()).override_failure_message(kind).is_equal(1)


## The host refused the answer and still asks: the next resync shows it, on
## the same connection too, but not one sent before the host had the answer.
func test_a_prompt_whose_answer_was_refused_is_shown_by_the_next_resync() -> void:
	_open(&"zones_target")
	_client.held = true
	_commands.resolve_zones_target(SEAT, [3] as Array[int])
	_host.prompts.resend(CLIENT_PEER)
	assert_int(_port.shown.size()).is_equal(1)
	assert_error(func() -> void: _client.arrive()).is_push_warning(any())

	_host.prompts.resend(CLIENT_PEER)

	assert_int(_port.shown.size()).is_equal(2)
	_send_legal_answer(&"zones_target")
	assert_int(_input.taken.size()).is_equal(1)
