extends GdUnitTestSuite

## EffectUIRouter opens each board ask itself (hunterdurbin/godzilla-sim-issue-tracker#278):
## `_BOARD_ASK_KEYS` maps every board prompt key to the factory that builds
## its ask and to whether it cues off turn, and `open_board_ask` is the one
## opener the host's local route and the client port share. The cue plays
## when the ask's seat is not the turn seat (`turn_seat`).

## Records what the router opens instead of rendering it.
class FakeAsks extends BoardAsks:
	var opened: Array[BoardAsk] = []
	var handed: Variant = null

	func open(ask: BoardAsk) -> void:
		opened.append(ask)

	func take_handed() -> Variant:
		var value: Variant = handed
		handed = null
		return value


## Sample prompt arguments (seat excluded) per board ask key.
const _ARGS := {
	"strategy_target": [1, [0, 2], "pick a strategy", "SRC-001"],
	"zone_target": [1, [0, 2], "pick a zone", true, "CARD-001", "SRC-001"],
	"zones_target": [1, [0, 2, 3], 2, false, "pick zones", "SRC-001", {}],
	"hand_card_selection": [[0, 1], "pick a card", false, "SRC-001"],
	"hand_discard": [2, "SRC-001"],
	"choice": [["yes", "no"], "choose", ["", ""], [{}, {}]],
}

var _router: EffectUIRouter
var _asks: FakeAsks
var _turn := 0
var _gestures: Array[BoardGesture] = []


func before_test() -> void:
	# Not added to the tree: its _ready binds to a GameSession parent.
	_router = auto_free(EffectUIRouter.new())
	_asks = auto_free(FakeAsks.new())
	_router.board_asks = _asks
	_router.turn_seat = func() -> int: return _turn
	_gestures.clear()
	_router.ask_gesture = func(gesture: BoardGesture) -> bool:
		_gestures.append(gesture)
		return true


func test_every_board_ask_key_has_a_factory_and_a_cue_setting() -> void:
	assert_int(EffectUIRouter._BOARD_ASK_KEYS.size()).is_equal(_ARGS.size())
	for key: String in EffectUIRouter._BOARD_ASK_KEYS:
		var entry: Dictionary = EffectUIRouter._BOARD_ASK_KEYS[key]
		assert_bool(_router.has_method(entry.get("ask", &""))).override_failure_message(
				"%s has no factory" % key).is_true()
		assert_bool(entry.get("cues_off_turn") is bool).override_failure_message(
				"%s has no cue setting" % key).is_true()


func test_the_cue_column_keeps_todays_behaviour() -> void:
	var cued: Array[String] = []
	for key: String in EffectUIRouter._BOARD_ASK_KEYS:
		if EffectUIRouter._BOARD_ASK_KEYS[key]["cues_off_turn"]:
			cued.append(key)
	assert_array(cued).contains_exactly_in_any_order(
			["hand_card_selection", "hand_discard", "zones_target"])


func test_each_key_opens_its_ask_for_the_seat() -> void:
	var kinds := {
		"strategy_target": StrategyTargetAsk,
		"zone_target": ZoneTargetAsk,
		"zones_target": ZonesTargetAsk,
		"hand_card_selection": HandCardAsk,
		"hand_discard": HandDiscardAsk,
		"choice": ChoiceAsk,
	}
	for key: String in _ARGS:
		_asks.opened.clear()
		_router.open_board_ask(key, 1, _ARGS[key])
		assert_int(_asks.opened.size()).override_failure_message("%s opened nothing" % key).is_equal(1)
		if _asks.opened.size() != 1:
			continue
		var ask: BoardAsk = _asks.opened[0]
		assert_bool(is_instance_of(ask, kinds[key])).override_failure_message(
				"%s opened %s" % [key, ask]).is_true()
		assert_int(ask.get("chooser")).is_equal(1)


func test_a_cueing_ask_cues_only_off_its_seats_turn() -> void:
	_turn = 0
	assert_bool(_router._cues_off_turn("hand_discard", 1)).is_true()
	assert_bool(_router._cues_off_turn("hand_discard", 0)).is_false()


func test_a_quiet_ask_never_cues() -> void:
	_turn = 0
	for key: String in ["zone_target", "strategy_target", "choice"]:
		assert_bool(_router._cues_off_turn(key, 1)).override_failure_message(key).is_false()


func test_no_turn_seat_means_no_cue() -> void:
	_router.turn_seat = Callable()
	assert_bool(_router._cues_off_turn("hand_discard", 1)).is_false()


func test_a_local_seats_engine_prompt_opens_its_ask() -> void:
	_router.session = auto_free(GameSession.new()) # No effect resolving: no source card
	_router._on_hand_discard_requested(0, 2)

	assert_int(_asks.opened.size()).is_equal(1)
	if _asks.opened.size() == 1:
		assert_bool(_asks.opened[0] is HandDiscardAsk).is_true()


func test_a_zone_target_presses_the_card_an_opponent_choice_handed_on() -> void:
	# OpponentChoiceAsk hands on (board seat, zone) of the card it answered on.
	_asks.handed = Vector2i(1, 2)
	_router.open_board_ask("zone_target", 0, [1, [0, 2], "pick a zone", false, "", ""])
	assert_array(_gestures).is_empty() # Deferred, out of the engine's resolve call
	await get_tree().process_frame

	assert_int(_gestures.size()).is_equal(1)
	if _gestures.size() == 1:
		assert_int(_gestures[0].seat).is_equal(1)
		assert_int(_gestures[0].index).is_equal(2)
