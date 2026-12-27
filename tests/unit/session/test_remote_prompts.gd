extends GdUnitTestSuite

## RemotePrompts (hunterdurbin/godzilla-sim-issue-tracker#363): the host's one
## open remote prompt. What each kind puts on the wire is pinned by
## test_remote_prompt_messages; this suite covers what callers see of the
## open prompt, and that every kind has a row there.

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


func test_an_open_prompt_is_readable_by_fact() -> void:
	_prompts.open(&"zone_target", 1, {&"target_player_id": 0, &"valid_zones": [2, 4], &"prompt": "STR_PICK",
			&"allow_skip": false, &"card_id": "", &"source_id": ""})

	assert_bool(_prompts.is_open()).is_true()
	assert_str(String(_prompts.kind())).is_equal("zone_target")
	assert_int(_prompts.seat()).is_equal(1)
	assert_str(_prompts.sent(&"valid_zones")).is_equal("[2,4]")
	assert_bool(_prompts.sent(&"allow_skip")).is_false()
	assert_str(_prompts.describe()).contains("zone_target for seat 1")


func test_the_next_prompt_replaces_the_open_one() -> void:
	_open_discard()
	_prompts.open(&"confirmation", 0, {&"prompt": "STR_DRAW", &"setting": "auto_draw"})
	_sync.sent.clear()

	_prompts.resend(CLIENT_PEER)
	assert_array(_sync.sent).is_empty()

	_prompts.resend(OTHER_PEER)
	assert_array(_sync.sent).is_equal([["peer", OTHER_PEER, "_rpc_confirmation_requested", ["STR_DRAW", "auto_draw"]]])


## What was asked stays as it was sent, whatever the engine does with its own
## arrays afterwards.
func test_a_resend_repeats_the_first_send() -> void:
	var zones: Array[int] = [2, 4]
	_prompts.open(&"zone_target", 1, {&"target_player_id": 0, &"valid_zones": zones, &"prompt": "STR_PICK",
			&"allow_skip": false, &"card_id": "", &"source_id": ""})
	zones.clear()

	_prompts.resend(CLIENT_PEER)

	assert_array(_sync.sent[1][3]).is_equal(_sync.sent[0][3])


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
