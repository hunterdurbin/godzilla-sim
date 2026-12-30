extends GdUnitTestSuite

## RemotePrompts (hunterdurbin/godzilla-sim-issue-tracker#363): the host's one
## open remote prompt. What each kind puts on the wire is pinned by
## test_remote_prompt_messages, which answers it takes by
## test_remote_prompt_answers; this suite covers what callers see of the
## open prompt, and that every kind has a row in the first.

const Messages := preload("res://tests/unit/session/test_remote_prompt_messages.gd")

const CLIENT_PEER := 21
const OTHER_PEER := 20


## Records what would go on the wire instead of sending it.
class RecordingSync extends MultiplayerSync:
	var sent: Array = []

	func send_to_seat(seat: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append(["seat", seat, String(rpc_method.get_method()), args])

	func send_to_peer(peer_id: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append(["peer", peer_id, String(rpc_method.get_method()), args])


var _sync: RecordingSync
var _prompts: RemotePrompts


func before_test() -> void:
	_sync = auto_free(RecordingSync.new())
	_sync.net = NetContext.for_room({CLIENT_PEER: 1, OTHER_PEER: 0})
	_prompts = _sync.prompts


func _open_discard(seat: int = 1, count: int = 2) -> void:
	_prompts.open(&"hand_discard", seat, {&"count": count, &"source_id": "EBP01-064"})


## What went out since the last call, as [method, args].
func _wire() -> Array:
	var out: Array = _sync.sent.map(func(row: Array) -> Array: return [row[2], row[3]])
	_sync.sent.clear()
	return out


func test_every_kind_has_a_row_in_the_messages_test() -> void:
	var kinds: Array = _prompts._kinds.keys().map(func(kind: StringName) -> String: return String(kind))

	assert_array(kinds).contains_exactly_in_any_order(Messages.ROWS.keys())


func test_a_kinds_facts_line_up_with_its_rpcs_arguments() -> void:
	var arity := {}
	for method: Dictionary in _sync.get_method_list():
		arity[method["name"]] = (method["args"] as Array).size()

	for kind: StringName in _prompts._kinds:
		var definition: RemotePrompts._Kind = _prompts._kinds[kind]
		assert_int(definition.facts.size()).override_failure_message(kind) \
				.is_equal(arity[String(definition.rpc_method.get_method())])


func test_nothing_is_open_at_first() -> void:
	assert_bool(_prompts.is_open()).is_false()
	assert_str(String(_prompts.kind())).is_empty()
	assert_int(_prompts.seat()).is_equal(-1)
	assert_str(_prompts.describe()).is_equal("none")


func test_an_open_prompt_names_its_kind_and_seat() -> void:
	_prompts.open(&"zone_target", 1, {&"target_player_id": 0, &"valid_zones": [2, 4], &"prompt": "STR_PICK",
			&"allow_skip": false, &"card_id": "", &"source_id": ""})

	assert_bool(_prompts.is_open()).is_true()
	assert_str(String(_prompts.kind())).is_equal("zone_target")
	assert_int(_prompts.seat()).is_equal(1)
	assert_str(_prompts.describe()).contains("zone_target for seat 1")


func test_the_next_prompt_replaces_the_open_one() -> void:
	_open_discard()
	_prompts.open(&"confirmation", 0, {&"prompt": "STR_DRAW", &"setting": "auto_draw"})
	_sync.sent.clear()

	_prompts.resend(CLIENT_PEER)
	assert_array(_sync.sent).is_empty()

	_prompts.resend(OTHER_PEER)
	assert_array(_sync.sent).is_equal([
			["peer", OTHER_PEER, "_rpc_prompt_number", [2]],
			["peer", OTHER_PEER, "_rpc_confirmation_requested", ["STR_DRAW", "auto_draw"]]])


## What was asked stays as it was sent, whatever the engine does with its own
## arrays afterwards.
func test_a_resend_repeats_the_first_send() -> void:
	var zones: Array[int] = [2, 4]
	_prompts.open(&"zone_target", 1, {&"target_player_id": 0, &"valid_zones": zones, &"prompt": "STR_PICK",
			&"allow_skip": false, &"card_id": "", &"source_id": ""})
	zones.clear()
	var first := _wire()

	_prompts.resend(CLIENT_PEER)

	assert_array(first).has_size(2)
	assert_array(_wire()).is_equal(first)


func test_a_cleared_prompt_is_not_sent_again() -> void:
	_open_discard()
	_prompts.clear()
	_sync.sent.clear()

	_prompts.resend(CLIENT_PEER)

	assert_bool(_prompts.is_open()).is_false()
	assert_array(_sync.sent).is_empty()


func test_an_unknown_kind_or_wrong_facts_open_nothing() -> void:
	assert_error(func() -> void: _prompts.open(&"riddle", 1, {})) \
			.is_push_error("[RemotePrompts] Unknown prompt kind 'riddle'")
	assert_error(func() -> void: _prompts.open(&"hand_discard", 1, {&"count": 2})) \
			.is_push_error(any())

	assert_bool(_prompts.is_open()).is_false()
	assert_array(_sync.sent).is_empty()


# --- A prompt sent again (hunterdurbin/godzilla-sim-issue-tracker#412) ---

## A client's board: what it was told to show, and whether the prompt shown
## last is still open on it.
class ClientPort extends ClientBoard:
	var shown: Array = []
	var still_open: bool = false
	var asked_about: Array[StringName] = []

	func show_hand_discard(count: int, _source_id: String) -> void:
		shown.append(count)

	func keeps_prompt(kind: StringName) -> bool:
		asked_about.append(kind)
		return still_open


## A client that hears everything the host sends.
func _client_of_the_host() -> Array:
	var client: RecordingSync = auto_free(RecordingSync.new())
	var port := ClientPort.new()
	client.client_board = port
	var hear := func() -> void:
		for message: Array in _wire():
			client.callv(message[0], message[1])
	return [port, hear]


func test_a_prompt_sent_again_while_it_is_open_is_not_shown_again() -> void:
	var client := _client_of_the_host()
	var port: ClientPort = client[0]
	_open_discard()
	client[1].call()
	assert_array(port.shown).is_equal([2])
	assert_array(port.asked_about).is_empty()

	port.still_open = true
	for i in 2:
		_prompts.resend(CLIENT_PEER)
		client[1].call()

	assert_array(port.shown).is_equal([2])
	assert_array(port.asked_about).is_equal([&"hand_discard", &"hand_discard"])


## The answer was lost with the link: the board has closed the prompt.
func test_a_prompt_sent_again_after_its_answer_was_lost_is_shown() -> void:
	var client := _client_of_the_host()
	var port: ClientPort = client[0]
	_open_discard()
	client[1].call()

	_prompts.resend(CLIENT_PEER)
	client[1].call()

	assert_array(port.shown).is_equal([2, 2])


func test_the_next_prompt_is_shown_however_alike_it_is() -> void:
	var client := _client_of_the_host()
	var port: ClientPort = client[0]
	port.still_open = true
	_open_discard()
	client[1].call()

	_prompts.clear()
	_open_discard()
	client[1].call()

	assert_array(port.shown).is_equal([2, 2])
	assert_array(port.asked_about).is_empty()


func test_a_prompt_opened_while_the_client_was_away_is_shown() -> void:
	var client := _client_of_the_host()
	var port: ClientPort = client[0]
	port.still_open = true
	_open_discard()
	client[1].call()

	_open_discard(1, 3)
	_sync.sent.clear() # sent to nobody
	_prompts.resend(CLIENT_PEER)
	client[1].call()

	assert_array(port.shown).is_equal([2, 3])


## A new app process has heard nothing: whatever it is sent is shown.
func test_a_restarted_client_is_shown_the_open_prompt() -> void:
	_open_discard()
	_wire()
	var client := _client_of_the_host()
	var port: ClientPort = client[0]
	port.still_open = true
	_prompts.resend(CLIENT_PEER)
	client[1].call()

	assert_array(port.shown).is_equal([2])


## No number is used twice, over a rematch neither: the board of a client
## stays.
func test_a_rematch_goes_on_counting() -> void:
	_open_discard()
	var first: Array = _wire()[0]
	_sync.reset_for_rematch()
	_open_discard()

	assert_array(_wire()[0]).is_not_equal(first)
