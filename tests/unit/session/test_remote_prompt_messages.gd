extends GdUnitTestSuite

## What the host sends for each remote prompt (GLOSSARY: Remote prompt): the
## RPC, the peer it goes to and its exact payload, when the prompt opens and
## again when its player resyncs, with the prompt's number just ahead of it. Written against the code before RemotePrompts
## (hunterdurbin/godzilla-sim-issue-tracker#360 row 12), so it pins the wire:
## a change here is a protocol change.
##
## Run on the real dedicated-server board, whose own wiring opens the prompts.
## The engine's request signals are emitted by hand, and a MultiplayerAPI that
## records takes the network's place, so whatever path a send takes is seen.

const PEER_0 := 20
const PEER_1 := 21

const CARD_A := "EBP04-067_1_3"
const CARD_B := "EBP04-089_1_7"
const ACTIVE_CARD := "EBP01-064_1_2"
const ACTIVE_ID := "EBP01-064"

const ACTION_CONTEXT := "action_context"

## Per kind, what the engine asks (the request signal's arguments after the
## seat), the RPC that carries it, its payload, and whether the ability banner
## goes out just before it. The action context has no request signal and its
## playable data is the running match's (`_expected_payload`).
const ROWS := {
	"deck_search": {
		"ask": [[{"id": CARD_A}], [{"id": CARD_A}, {"id": CARD_B}], "STR_SEARCH", true, PlayerInput.SearchDecline.EVOLVE],
		"rpc": "_rpc_deck_search_requested",
		"payload": ['["EBP04-067_1_3"]', '["EBP04-067_1_3","EBP04-089_1_7"]', "STR_SEARCH", true, 1],
		"banner": true,
	},
	"deck_arrange": {
		"ask": [[{"id": CARD_A}, {"id": CARD_B}], "STR_ARRANGE"],
		"rpc": "_rpc_deck_arrange_requested",
		"payload": ['["EBP04-067_1_3","EBP04-089_1_7"]', "STR_ARRANGE"],
		"banner": true,
	},
	"card_select": {
		"ask": [[{"id": CARD_B}], [{"id": CARD_A}, {"id": CARD_B}], "STR_SELECT", 1, 2],
		"rpc": "_rpc_card_select_requested",
		"payload": ['["EBP04-089_1_7"]', '["EBP04-067_1_3","EBP04-089_1_7"]', "STR_SELECT", 1, 2],
		"banner": true,
	},
	"monster_rankup": {
		"ask": [[{"id": CARD_A}, {"id": CARD_B}], [1], "STR_RANKUP"],
		"rpc": "_rpc_monster_rankup_requested",
		"payload": ['["EBP04-067_1_3","EBP04-089_1_7"]', "[1]", "STR_RANKUP"],
		"banner": true,
	},
	"choice": {
		"ask": [["STR_YES", "STR_NO"], "STR_CHOOSE"],
		"rpc": "_rpc_choice_requested",
		"payload": ['["STR_YES","STR_NO"]', "STR_CHOOSE", '["EBP04-067",""]', '[{"index":2,"player_id":1},{}]', '["EBP02-012"]'],
		"banner": false,
	},
	"hand_discard": {
		"ask": [2],
		"rpc": "_rpc_hand_discard_requested",
		"payload": [2, ACTIVE_ID],
		"banner": false,
	},
	"hand_card_selection": {
		"ask": [[0, 3], "STR_PICK_HAND", true],
		"rpc": "_rpc_hand_card_selection_requested",
		"payload": ["[0,3]", "STR_PICK_HAND", true, ACTIVE_ID],
		"banner": false,
	},
	"zone_target": {
		"ask": [0, [2, 4], "STR_PICK_ZONE", false, 5],
		"rpc": "_rpc_zone_target_requested",
		"payload": [0, "[2,4]", "STR_PICK_ZONE", false, "EBP04-067", ACTIVE_ID],
		"banner": false,
	},
	"zones_target": {
		"ask": [0, [1, 2, 5], 2, true, "STR_PICK_ZONES", {"weights": {1: 2, 2: 3, 5: 4}, "budget": 6}],
		"rpc": "_rpc_zones_target_requested",
		"payload": [0, "[1,2,5]", 2, true, "STR_PICK_ZONES", ACTIVE_ID, '{"budget":6,"weights":{"1":2,"2":3,"5":4}}'],
		"banner": false,
	},
	"strategy_target": {
		"ask": [0, [1], "STR_PICK_STRATEGY"],
		"rpc": "_rpc_strategy_target_requested",
		"payload": [0, "[1]", "STR_PICK_STRATEGY", ACTIVE_ID],
		"banner": false,
	},
	"confirmation": {
		"ask": ["STR_DRAW", "auto_draw"],
		"rpc": "_rpc_confirmation_requested",
		"payload": ["STR_DRAW", "auto_draw"],
		"banner": false,
	},
	ACTION_CONTEXT: {
		"ask": [],
		"rpc": "_rpc_receive_action_context",
		"payload": [],
		"banner": false,
	},
}

## `_rpc_*_requested` RPCs that open no remote prompt.
const NOT_PROMPTS := {
	"_rpc_first_player_choice_requested": "MatchHost's first-player choice (hunterdurbin/godzilla-sim-issue-tracker#360 row 3)",
	"_rpc_rematch_requested": "a player asking for a rematch",
}


## Records every RPC of the board's tree instead of sending it, as
## [peer, method, payload].
class RecordingApi extends MultiplayerAPIExtension:
	var sent: Array = []

	func _rpc(peer: int, _object: Object, method: StringName, args: Array) -> Error:
		sent.append([peer, String(method), args.duplicate(true)])
		return OK

	func _get_unique_id() -> int:
		return 1

	func _get_remote_sender_id() -> int:
		return 0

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
var _peers: Dictionary = {}
var _asked: int = 0 # prompts opened so far: the open one's number


## The room GameRoom.setup builds, without the room.
func before_test() -> void:
	_peers = {PEER_0: 0, PEER_1: 1}
	var net := NetContext.for_room(_peers)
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
	var eh: EffectHandler = _session.effect_handler
	eh.check_timing._active_card = {"id": ACTIVE_CARD}
	eh.check_timing._active_player_id = 1
	eh.choice_card_ids.assign(["EBP04-067", ""])
	eh.choice_source_refs.assign([{"player_id": 1, "index": 2}, {}])
	eh.choice_named_ids.assign(["EBP02-012"])
	eh.zone_target_card_id = "EBP04-067"
	_session.turn_manager.game_state.current_player_id = 1
	_asked = _sync.prompts._open_number
	_api.sent.clear()


func after_test() -> void:
	_session.discard_match()
	_board.free()
	get_tree().set_multiplayer(null, _board_path)


## The engine asks seat 1 for `kind`.
func _ask(kind: String) -> void:
	_asked += 1
	var tm := _session.turn_manager
	if kind == ACTION_CONTEXT:
		tm.awaiting_player_action.emit([CardEnums.ActionType.PASS])
		return
	(tm.player_input as SignalPlayerInput).callv(&"emit_signal", [kind + "_requested", 1] + ROWS[kind]["ask"])


func _expected_payload(kind: String) -> Array:
	if kind == ACTION_CONTEXT:
		return [JSON.stringify([CardEnums.ActionType.PASS]), JSON.stringify(_session.match.playable())]
	return ROWS[kind]["payload"]


## Every message `kind` puts on the wire, in order.
func _expected(kind: String) -> Array:
	var out: Array = []
	if ROWS[kind]["banner"]:
		var summary := _session.effect_handler.check_timing.get_active_effect_summary()
		out.append([PEER_1, "_rpc_ability_banner", [ACTIVE_ID, summary["label"]]])
	out.append([PEER_1, "_rpc_prompt_number", [_asked]])
	out.append([PEER_1, ROWS[kind]["rpc"], _expected_payload(kind)])
	return out


## What went out since the last call, state broadcasts left out, and what a
## resync says of the first-player choice (test_match_host.gd).
func _take_sent() -> Array:
	var out := _api.sent.filter(func(row: Array) -> bool:
		return row[1] not in ["_rpc_receive_state", "_rpc_first_player_choice_requested", "_rpc_first_player_waiting"])
	_api.sent.clear()
	return out


func test_each_prompt_kind_sends_these_messages_when_it_opens() -> void:
	for kind: String in ROWS:
		_ask(kind)
		assert_array(_take_sent()).override_failure_message("open %s" % kind).is_equal(_expected(kind))


func test_a_resync_sends_the_same_messages_again() -> void:
	for kind: String in ROWS:
		_ask(kind)
		_take_sent()

		_sync.resync_client(PEER_1)
		var resent := _take_sent()

		assert_array(resent).override_failure_message("resend %s: %s" % [kind, resent]).is_equal(_expected(kind))


func test_the_state_goes_out_before_the_prompt() -> void:
	for kind: String in ROWS:
		for resend: bool in [false, true]:
			_api.sent.clear()
			if resend:
				_sync.resync_client(PEER_1)
			else:
				_sync.force_full_broadcast(PEER_1) # settle, then queue a change
				_api.sent.clear()
				_sync.queue_log_token(GameLog.coin_flip_won(0))
				_ask(kind)
			var methods: Array = _api.sent.filter(func(row: Array) -> bool: return row[0] == PEER_1) \
					.map(func(row: Array) -> String: return row[1])
			var where := "%s (resend=%s): %s" % [kind, resend, methods]
			assert_str(methods.front()).override_failure_message(where).is_equal("_rpc_receive_state")
			assert_str(methods.back()).override_failure_message(where).is_equal(ROWS[kind]["rpc"])


func test_a_prompt_opened_while_its_player_is_away_waits_for_the_resync() -> void:
	for kind: String in ROWS:
		_peers.erase(PEER_1)
		_ask(kind)
		assert_array(_take_sent()).override_failure_message("away %s" % kind).is_empty()

		_peers[PEER_1] = 1
		_sync.resync_client(PEER_1)
		var resent := _take_sent()

		assert_array(resent).override_failure_message("back %s: %s" % [kind, resent]).is_equal(_expected(kind))


func test_the_other_players_resync_sends_no_prompt() -> void:
	for kind: String in ROWS:
		_ask(kind)
		_take_sent()

		_sync.resync_client(PEER_0)

		assert_array(_take_sent()).override_failure_message(kind).is_empty()


## A kind added without a row here fails.
func test_every_prompt_rpc_has_a_row() -> void:
	var covered: Array = ROWS.values().map(func(row: Dictionary) -> String: return row["rpc"])
	var missing: Array[String] = []
	for method: Dictionary in _sync.get_script().get_script_method_list():
		var rpc_name: String = method["name"]
		if rpc_name.begins_with("_rpc_") and rpc_name.ends_with("_requested") \
				and not covered.has(rpc_name) and not NOT_PROMPTS.has(rpc_name):
			missing.append(rpc_name)
	assert_array(missing).is_empty()
