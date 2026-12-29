extends GdUnitTestSuite

## A board click's order in BoardInputRouter
## (hunterdurbin/godzilla-sim-issue-tracker#279): the F4 editor's click
## intercept first; then an open ask that takes the slot
## (`AskView.takes_zone_slots` / `takes_strategy_slots`); otherwise a
## read-only INSPECT to LookController, which no policy is asked about or
## may refuse (ADR 0009). Piles are never an ask's; a right-click (the pad's
## Y) is always a zoom.


## Refuses everything; records what it was asked.
class RefuseAllPolicy extends IntentPolicy:
	var asked: Array[BoardIntent] = []

	func allows(intent: BoardIntent) -> bool:
		asked.append(intent)
		return false


## The F4 editor: takes every click while `taking`.
class FakeEditor extends Node:
	var taking := false
	var calls: Array[String] = []

	func intercept_board_click(kind: String, pid: int, index: int) -> bool:
		calls.append("%s %d %d" % [kind, pid, index])
		return taking


## The board's asks: an open ask whose view takes zone / strategy slots.
class FakeAsks extends BoardAsks:
	var pressed: Array[BoardGesture] = []

	func _ready() -> void:
		pass # No board scene, no session.

	func press(gesture: BoardGesture) -> bool:
		pressed.append(gesture)
		return true


## LookController, recording what it was asked to look at.
class FakeLook extends LookController:
	var inspected: Array[BoardIntent] = []

	func _ready() -> void:
		pass # No board scene.

	func inspect(intent: BoardIntent) -> void:
		inspected.append(intent)


## Named GameBoard and holding a GameSession, so the router's
## `BoardModule.find_table` finds the (unbound) TableView: viewer -1.
class FakeBoard extends Node:
	var board_editor_overlay: FakeEditor = null
	var asks: FakeAsks = null
	var look: FakeLook = null

	func _init() -> void:
		name = "GameBoard"
		var session := GameSession.new()
		session.name = "GameSession"
		var sync := MultiplayerSync.new()
		sync.name = "MultiplayerSync"
		session.add_child(sync)
		add_child(session)


var _board: FakeBoard
var _router: BoardInputRouter
var _policy: RefuseAllPolicy
var _refused: Array[BoardIntent] = []


func before_test() -> void:
	_board = auto_free(FakeBoard.new())
	_board.board_editor_overlay = auto_free(FakeEditor.new())
	_board.asks = auto_free(FakeAsks.new())
	_board.look = auto_free(FakeLook.new())
	_router = BoardInputRouter.new()
	_board.add_child(_router)
	_policy = RefuseAllPolicy.new()
	_router.policy = _policy
	_refused.clear()
	_router.intent_refused.connect(func(intent: BoardIntent) -> void: _refused.append(intent))
	add_child(_board)


func after_test() -> void:
	if is_instance_valid(_board) and _board.is_inside_tree():
		remove_child(_board)


func _inspected() -> Array[BoardIntent]:
	return _board.look.inspected


## No asking, no refusing: looking is never refused, whatever the policy.
func _assert_never_asked() -> void:
	assert_array(_policy.asked).override_failure_message(
			"the policy was asked about a look").is_empty()
	assert_array(_refused).is_empty()


# --- Editor intercept first ---

func test_the_editor_takes_a_zone_click_before_an_ask_that_takes_zones() -> void:
	_board.board_editor_overlay.taking = true
	_board.asks.view.takes_zone_slots = true

	_router.zone_slot_clicked(1, 2)

	assert_array(_board.board_editor_overlay.calls).contains_exactly(["zone 1 2"])
	assert_array(_board.asks.pressed).is_empty()
	assert_array(_inspected()).is_empty()


func test_the_editor_takes_a_strategy_click_and_a_pile_click() -> void:
	_board.board_editor_overlay.taking = true

	_router.strategy_slot_clicked(0, 1)
	_router.pile_clicked(1, BoardIntent.PLACE_DISCARD)
	_router.pile_clicked(0, BoardIntent.PLACE_MONSTER_DECK)

	assert_array(_board.board_editor_overlay.calls).contains_exactly(
			["strategy 0 1", "discard 1 -1", "monster_deck 0 -1"])
	assert_array(_inspected()).is_empty()


# --- Then the open ask ---

func test_an_ask_that_takes_zone_slots_gets_the_zone_click() -> void:
	_board.asks.view.takes_zone_slots = true

	_router.zone_slot_clicked(1, 2)

	assert_int(_board.asks.pressed.size()).is_equal(1)
	var gesture: BoardGesture = _board.asks.pressed[0]
	assert_int(gesture.target).is_equal(BoardGesture.Target.ZONE)
	assert_int(gesture.seat).is_equal(1)
	assert_int(gesture.index).is_equal(2)
	assert_array(_inspected()).is_empty()


func test_an_ask_that_takes_strategy_slots_gets_the_strategy_click() -> void:
	_board.asks.view.takes_strategy_slots = true

	_router.strategy_slot_clicked(0, 1)

	assert_int(_board.asks.pressed.size()).is_equal(1)
	assert_int(_board.asks.pressed[0].target).is_equal(BoardGesture.Target.STRATEGY)
	assert_array(_inspected()).is_empty()


## A hand prompt takes neither: the slot's viewer opens under it.
func test_an_ask_taking_only_zones_leaves_a_strategy_click_to_the_viewer() -> void:
	_board.asks.view.takes_zone_slots = true

	_router.strategy_slot_clicked(0, 1)

	assert_array(_board.asks.pressed).is_empty()
	assert_int(_inspected().size()).is_equal(1)


# --- Otherwise the viewer ---

func test_a_zone_click_no_ask_takes_inspects_the_zone() -> void:
	_router.zone_slot_clicked(1, 4)

	assert_array(_board.board_editor_overlay.calls).contains_exactly(["zone 1 4"])
	assert_int(_inspected().size()).is_equal(1)
	var intent: BoardIntent = _inspected()[0]
	assert_int(intent.kind).is_equal(BoardIntent.Kind.INSPECT)
	assert_int(intent.board_pid).is_equal(1)
	assert_str(str(intent.place)).is_equal(str(BoardIntent.PLACE_ZONE))
	assert_int(intent.place_index).is_equal(4)
	assert_bool(intent.zoom).is_false()
	assert_int(intent.seat).is_equal(-1) # the unbound table's viewer
	_assert_never_asked()


func test_a_strategy_click_no_ask_takes_inspects_the_slot() -> void:
	_router.strategy_slot_clicked(0, 1)

	var intent: BoardIntent = _inspected()[0]
	assert_str(str(intent.place)).is_equal(str(BoardIntent.PLACE_STRATEGY))
	assert_int(intent.place_index).is_equal(1)
	assert_int(intent.strategy_idx).is_equal(-1)
	assert_int(intent.zone).is_equal(-1)
	_assert_never_asked()


func test_a_pile_click_inspects_the_pile_even_with_an_ask_open() -> void:
	_board.asks.view.takes_zone_slots = true
	_board.asks.view.takes_strategy_slots = true

	_router.pile_clicked(1, BoardIntent.PLACE_DISCARD)
	_router.pile_clicked(0, BoardIntent.PLACE_MONSTER_DECK)

	assert_array(_board.asks.pressed).is_empty()
	assert_int(_inspected().size()).is_equal(2)
	assert_str(str(_inspected()[0].place)).is_equal(str(BoardIntent.PLACE_DISCARD))
	assert_int(_inspected()[0].board_pid).is_equal(1)
	assert_str(str(_inspected()[1].place)).is_equal(str(BoardIntent.PLACE_MONSTER_DECK))
	_assert_never_asked()


func test_a_right_click_zooms_whatever_is_open() -> void:
	_board.board_editor_overlay.taking = true
	_board.asks.view.takes_zone_slots = true

	_router.place_zoomed(1, BoardIntent.PLACE_ZONE, 3)

	assert_array(_board.board_editor_overlay.calls).is_empty()
	assert_array(_board.asks.pressed).is_empty()
	var intent: BoardIntent = _inspected()[0]
	assert_str(str(intent.place)).is_equal(str(BoardIntent.PLACE_ZONE))
	assert_int(intent.place_index).is_equal(3)
	assert_bool(intent.zoom).is_true()
	assert_object(intent.value).is_null()
	_assert_never_asked()
