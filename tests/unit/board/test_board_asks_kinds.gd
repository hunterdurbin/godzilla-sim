extends GdUnitTestSuite

## BoardAsks builds the engine prompts' asks (hunterdurbin/godzilla-sim-issue-tracker#278):
## `KINDS` maps every prompt key EffectUIRouter opens to the factory that
## builds its ask and to whether it cues off turn, and `open_kind` opens the
## kind's ask for the seat — the zone target first takes the card an
## answered opponent choice handed on and presses it, deferred.

## Records what it opens and presses instead of rendering it.
class RecordingAsks:
	extends BoardAsks

	var opened: Array[BoardAsk] = []
	var pressed: Array[BoardGesture] = []
	var handed: Variant = null

	func open(ask: BoardAsk) -> void:
		opened.append(ask)

	func press(gesture: BoardGesture) -> bool:
		pressed.append(gesture)
		return true

	func take_handed() -> Variant:
		var value: Variant = handed
		handed = null
		return value


## Sample prompt arguments (seat excluded) per kind.
const _ARGS := {
	"strategy_target": [1, [0, 2], "pick a strategy", "SRC-001"],
	"zone_target": [1, [0, 2], "pick a zone", true, "CARD-001", "SRC-001"],
	"zones_target": [1, [0, 2, 3], 2, false, "pick zones", "SRC-001", {}],
	"hand_card_selection": [[0, 1], "pick a card", false, "SRC-001"],
	"hand_discard": [2, "SRC-001"],
	"choice": [["yes", "no"], "choose", ["", ""], [{}, {}], []],
}

var _asks: RecordingAsks


func before_test() -> void:
	# Not added to the tree: its _ready binds to the GameBoard's session.
	_asks = auto_free(RecordingAsks.new())


func test_every_kind_has_a_factory_and_a_cue_setting() -> void:
	assert_array(BoardAsks.KINDS.keys()).contains_exactly_in_any_order(_ARGS.keys())
	for kind: String in BoardAsks.KINDS:
		var entry: Dictionary = BoardAsks.KINDS[kind]
		assert_bool(_asks.has_method(entry.get("ask", &""))).override_failure_message(
				"%s has no factory" % kind).is_true()
		assert_bool(entry.get("cues_off_turn") is bool).override_failure_message(
				"%s has no cue setting" % kind).is_true()


func test_the_kinds_that_cue_off_turn() -> void:
	var cued: Array[String] = []
	for kind: String in BoardAsks.KINDS:
		if _asks.cues_off_turn(kind):
			cued.append(kind)
	assert_array(cued).contains_exactly_in_any_order(
			["hand_card_selection", "hand_discard", "zones_target"])
	assert_bool(_asks.cues_off_turn("deck_search")).is_false()


func test_each_kind_opens_its_ask_for_the_seat() -> void:
	var kinds := {
		"strategy_target": StrategyTargetAsk,
		"zone_target": ZoneTargetAsk,
		"zones_target": ZonesTargetAsk,
		"hand_card_selection": HandCardAsk,
		"hand_discard": HandDiscardAsk,
		"choice": ChoiceAsk,
	}
	for kind: String in _ARGS:
		_asks.opened.clear()
		_asks.open_kind(kind, 1, _ARGS[kind])
		assert_int(_asks.opened.size()).override_failure_message("%s opened nothing" % kind).is_equal(1)
		if _asks.opened.size() != 1:
			continue
		var ask: BoardAsk = _asks.opened[0]
		assert_bool(is_instance_of(ask, kinds[kind])).override_failure_message(
				"%s opened %s" % [kind, ask]).is_true()
		assert_int(ask.get("chooser")).is_equal(1)


## The client port hands typed arrays; the factories take them untyped.
func test_a_kind_opens_from_typed_arrays() -> void:
	var zones: Array[int] = [0, 2]
	_asks.open_kind("zone_target", 0, [1, zones, "pick a zone", false, "", ""])

	assert_int(_asks.opened.size()).is_equal(1)


func test_a_zone_target_presses_the_card_an_opponent_choice_handed_on() -> void:
	# OpponentChoiceAsk hands on (board seat, zone) of the card it answered on.
	_asks.handed = Vector2i(1, 2)
	_asks.open_kind("zone_target", 0, [1, [0, 2], "pick a zone", false, "", ""])
	assert_array(_asks.pressed).is_empty() # Deferred, out of the engine's resolve call
	await get_tree().process_frame

	assert_int(_asks.pressed.size()).is_equal(1)
	if _asks.pressed.size() == 1:
		assert_int(_asks.pressed[0].seat).is_equal(1)
		assert_int(_asks.pressed[0].index).is_equal(2)
