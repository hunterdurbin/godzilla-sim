extends GdUnitTestSuite

## MultiplayerSync decodes each prompt RPC's wire arguments (JSON strings,
## floats for ints, card ids) and hands the ClientBoard port typed values
## (hunterdurbin/godzilla-sim-issue-tracker#35 row 30).


class RecordingPort extends ClientBoard:
	var calls: Array = []

	func show_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, card_id: String, source_id: String) -> void:
		calls.append(["zone_target", target_player_id, valid_zones, prompt, allow_skip, card_id, source_id])

	func show_zones_target(target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, source_id: String, constraints: Dictionary) -> void:
		calls.append(["zones_target", target_player_id, valid_zones, count, up_to, prompt, source_id, constraints])

	func show_choice(options: Array[String], prompt: String, card_ids: Array[String], source_refs: Array[Dictionary],
			named_ids: Array[String]) -> void:
		calls.append(["choice", options, prompt, card_ids, source_refs, named_ids])

	func show_deck_search(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool, decline: PlayerInput.SearchDecline) -> void:
		calls.append(["deck_search", matching, all_cards, prompt, allow_skip, decline])

	func show_deck_arrange(cards: Array[Dictionary], prompt: String) -> void:
		calls.append(["deck_arrange", cards, prompt])

	func show_card_select(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> void:
		calls.append(["card_select", matching, all_cards, prompt, min_count, max_count])

	func show_cards_revealed(cards: Array[Dictionary], title: String) -> void:
		calls.append(["cards_revealed", cards, title])

	func show_monster_rankup(monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> void:
		calls.append(["monster_rankup", monsters, valid_indices, prompt])

	func set_card_highlight(player_id: int, card_id: String, on: bool) -> void:
		calls.append(["card_highlight", player_id, card_id, on])

	func show_effect_stack(rows: Array[Dictionary]) -> void:
		calls.append(["effect_stack", rows])


## A host-mode context, so a test can check that the host ignores prompts.
class HostNet extends NetContext:
	func is_host() -> bool:
		return true


const CARD_ID := "EBP04-067"

var _sync: MultiplayerSync
var _port: RecordingPort


func before_test() -> void:
	_sync = auto_free(MultiplayerSync.new())
	_port = RecordingPort.new()
	_sync.client_board = _port


func test_zone_target_arrives_as_typed_ints() -> void:
	_sync._rpc_zone_target_requested(1, "[2.0, 5.0]", "Pick", true, "C-1", "S-1")

	assert_array(_port.calls).has_size(1)
	var rec: Array = _port.calls[0]
	assert_str(rec[0]).is_equal("zone_target")
	assert_int(rec[1]).is_equal(1)
	var zones: Array[int] = rec[2]
	assert_array(zones).contains_exactly([2, 5])
	assert_str(rec[3]).is_equal("Pick")
	assert_bool(rec[4]).is_true()
	assert_str(rec[5]).is_equal("C-1")
	assert_str(rec[6]).is_equal("S-1")


func test_zones_target_decodes_constraints() -> void:
	_sync._rpc_zones_target_requested(0, "[1, 3, 4]", 2, true, "Pick two", "", '{"budget": 3.0, "weights": {"1": 1.0, "3": 2.0}}')

	var rec: Array = _port.calls[0]
	assert_array(rec[2]).contains_exactly([1, 3, 4])
	assert_int(rec[3]).is_equal(2)
	assert_bool(rec[4]).is_true()
	assert_dict(rec[7]).is_equal({"budget": 3, "weights": {1: 1, 3: 2}})


func test_choice_keeps_one_source_ref_per_option_with_int_fields() -> void:
	_sync._rpc_choice_requested('["First", "Second"]', "Order",
		'["A-1", "B-2"]', '[{"player_id": 1.0, "index": 3.0, "area": "zone"}, null]', '["C-3"]')

	var rec: Array = _port.calls[0]
	assert_array(rec[1]).contains_exactly(["First", "Second"])
	assert_array(rec[3]).contains_exactly(["A-1", "B-2"])
	var refs: Array[Dictionary] = rec[4]
	assert_int(refs.size()).is_equal(2)
	assert_dict(refs[0]).is_equal({"player_id": 1, "index": 3, "area": "zone"})
	assert_dict(refs[1]).is_empty()
	assert_array(rec[5]).contains_exactly(["C-3"])


func test_deck_search_card_ids_become_display_cards() -> void:
	_sync._rpc_deck_search_requested('["%s_0_1"]' % CARD_ID, '["%s_0_1", "NOT-A-CARD"]' % CARD_ID, "Search", false)

	var rec: Array = _port.calls[0]
	var matching: Array[Dictionary] = rec[1]
	assert_int(matching.size()).is_equal(1)
	assert_str(matching[0]["id"]).is_equal("%s_0_1" % CARD_ID)
	assert_str(CardUtils.base_id(matching[0])).is_equal(CARD_ID)
	# Unknown ids are dropped.
	assert_int((rec[2] as Array).size()).is_equal(1)
	assert_bool(rec[4]).is_false()
	assert_int(rec[5]).is_equal(PlayerInput.SearchDecline.NONE)


func test_deck_search_carries_the_decline_offer() -> void:
	_sync._rpc_deck_search_requested("[]", "[]", "Search", true, PlayerInput.SearchDecline.EVOLVE)

	assert_int(_port.calls[0][5]).is_equal(PlayerInput.SearchDecline.EVOLVE)


func test_monster_rankup_indices_arrive_as_ints() -> void:
	_sync._rpc_monster_rankup_requested('["%s"]' % CARD_ID, "[0.0, 2.0]", "Rank up")

	var rec: Array = _port.calls[0]
	var indices: Array[int] = rec[2]
	assert_array(indices).contains_exactly([0, 2])


func test_empty_reveal_is_not_shown() -> void:
	_sync._rpc_cards_revealed_shown("[]", "Revealed")

	assert_array(_port.calls).is_empty()


func test_card_highlight_on_and_off() -> void:
	_sync._rpc_effect_card_highlighted(1, "A-1")
	_sync._rpc_effect_card_unhighlighted(1, "A-1")

	assert_array(_port.calls).contains_exactly([
		["card_highlight", 1, "A-1", true],
		["card_highlight", 1, "A-1", false],
	])


func test_effect_stack_rows_restore_ints_and_drop_empty_rows() -> void:
	_sync._rpc_effect_stack_changed('[{"player_id": 0.0, "location": {"player_id": 1.0, "index": 4.0}}, {}, {"player_id": 1.0}]')

	var rows: Array[Dictionary] = _port.calls[0][1]
	assert_int(rows.size()).is_equal(2)
	assert_int(rows[0]["player_id"]).is_equal(0)
	assert_dict(rows[0]["location"]).is_equal({"player_id": 1, "index": 4})
	# A row without a location stays without one.
	assert_bool(rows[1].has("location")).is_false()


## Sends one of each prompt RPC the host must drop (deck search / arrange /
## card select used to reach GameBoard on the host too).
func _send_prompt_rpcs() -> void:
	var ids := '["%s"]' % CARD_ID
	_sync._rpc_deck_search_requested(ids, ids, "Search", true)
	_sync._rpc_deck_arrange_requested(ids, "Arrange")
	_sync._rpc_card_select_requested(ids, ids, "Select", 1, 1)
	_sync._rpc_zone_target_requested(1, "[2]", "Pick", true, "", "")
	_sync._rpc_effect_card_highlighted(1, "A-1")


func test_client_shows_each_prompt_rpc() -> void:
	_send_prompt_rpcs()

	var kinds: Array = _port.calls.map(func(rec: Array) -> String: return rec[0])
	assert_array(kinds).contains_exactly(["deck_search", "deck_arrange", "card_select", "zone_target", "card_highlight"])


func test_host_ignores_prompt_rpcs() -> void:
	_sync.net = HostNet.new()

	_send_prompt_rpcs()

	assert_array(_port.calls).is_empty()
