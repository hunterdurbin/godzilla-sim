extends GdUnitTestSuite

## PlayDrag's pickup and drop rules on a fake board
## (hunterdurbin/godzilla-sim-issue-tracker#367): when a drag may start,
## what it lights, and the PLAY each drop makes. The real mouse events and
## the real board: BoardIntentTraceTest and IntentPolicyBoardTest
## (tests/ui/).

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

const PLACE_SIZE := Vector2(100, 100)
## The y of each row of drop places; a place's x is 200 times its index.
const ZONE_Y := 0.0
const STRATEGY_Y := 200.0
const RAGE_AT := Vector2(0, 400)
const DISCARD_AT := Vector2(200, 400)
const NOWHERE := Vector2(5000, 5000)

const MONSTER := CardEnums.CardType.MONSTER
const BATTLE := CardEnums.CardType.BATTLE
const STRATEGY := CardEnums.CardType.STRATEGY


## Records what is submitted; refuses the actions in `refused`.
class FakeRouter extends RefCounted:
	var refused: Array[int] = []
	var submitted: Array[BoardIntent] = []

	func allows(intent: BoardIntent) -> bool:
		return intent.action not in refused

	func submit(intent: BoardIntent) -> bool:
		submitted.append(intent)
		return allows(intent)


class FakeActionOffers extends RefCounted:
	var awaiting := true
	var collapsed: Array[int] = []
	var restored := 0

	func awaits_action() -> bool:
		return awaiting

	func collapse_hand_for_placement(seat: int) -> void:
		collapsed.append(seat)

	func restore_hands() -> void:
		restored += 1


class FakeCard extends Control:
	var card_data: Dictionary = {}
	var is_dragging := true
	var is_snap_previewing := false
	var is_locked_in_zone := false
	var pointer_position := Vector2.ZERO
	var snapped_to := Vector2.INF

	func start_snap_preview(at: Vector2, _scale: Vector2) -> void:
		is_snap_previewing = true
		snapped_to = at

	func end_snap_preview() -> void:
		is_snap_previewing = false


class FakePlayerBoard extends Control:
	var zone_slots: Array[Slot] = []
	var strategy_slots: Array[Slot] = []
	var rage_display := Control.new()
	var discard_display := Control.new()
	var hand_manager := CardManager.new()
	var lit_zones: Array[int] = []
	var rage_lit := false
	var discard_lit := false

	func _init() -> void:
		for i in range(8):
			zone_slots.append(_place(Slot.new(), Vector2(200.0 * i, ZONE_Y)))
		for i in range(2):
			strategy_slots.append(_place(Slot.new(), Vector2(200.0 * i, STRATEGY_Y)))
		_place(rage_display, RAGE_AT)
		_place(discard_display, DISCARD_AT)
		add_child(hand_manager)

	func _place(place: Control, at: Vector2) -> Control:
		add_child(place)
		place.position = at
		place.size = PLACE_SIZE
		return place

	func highlight_valid_zones(zones: Array[int]) -> void:
		lit_zones = zones.duplicate()

	func highlight_rage_zone(on: bool) -> void:
		rage_lit = on

	func highlight_discard_zone(on: bool) -> void:
		discard_lit = on

	func clear_highlights() -> void:
		lit_zones = []
		rage_lit = false
		discard_lit = false


class FakeBoard extends Node:
	var action_offers := FakeActionOffers.new()
	var input_router := FakeRouter.new()
	var pboard := FakePlayerBoard.new()

	func _init() -> void:
		add_child(pboard)

	func board_for(_seat: int) -> Control:
		return pboard


var _board: FakeBoard
var _view: ClientMatchView
var _drag: PlayDrag
var _mode: NetworkManager.Mode


func before_test() -> void:
	_mode = NetworkManager.mode
	NetworkManager.mode = NetworkManager.Mode.SOLO
	var tree := SessionTree.new(self, false, FakeBoard)
	_board = tree.board as FakeBoard
	_view = tree.session.client_match
	_view.seat_blanks(2)
	_drag = PlayDrag.new()
	_board.add_child(_drag)


func after_test() -> void:
	_board.free()
	NetworkManager.mode = _mode


## A card alone in the turn seat's hand, usable for the lists in `lists`
## (`playable()` keys; battle card zones in `zones`).
func _hold(card_type: int, lists: Array[String], zones: Array[int] = []) -> FakeCard:
	var card := FakeCard.new()
	card.size = Vector2(50, 70)
	card.card_data = {"id": "C", "card_type": card_type}
	_board.pboard.hand_manager.add_child(card)
	_board.pboard.hand_manager.managed_cards.assign([card])
	_view.player(0).hand.assign([card.card_data])
	var playable := {"battle_zones": {"C": zones}}
	for list in lists:
		playable[list] = [0]
	_view.receive_playable(playable)
	return card


func _pick_up(card: FakeCard) -> void:
	var pickup := _drag.pickup_intent(_board.pboard.hand_manager, card)
	assert_object(pickup).is_not_null()
	_drag.begin(pickup)


func _zone(index: int) -> Vector2:
	return Vector2(200.0 * index, ZONE_Y) + PLACE_SIZE / 2.0


func _strategy(index: int) -> Vector2:
	return Vector2(200.0 * index, STRATEGY_Y) + PLACE_SIZE / 2.0


## The one PLAY submitted.
func _played() -> BoardIntent:
	assert_array(_board.input_router.submitted).has_size(1)
	return _board.input_router.submitted[0]


# --- Pickup ---

func test_no_pickup_unless_the_board_awaits_an_action() -> void:
	var card := _hold(BATTLE, ["battle_cards"], [1])
	var hand := _board.pboard.hand_manager
	assert_bool(_drag.pickup_intent(hand, card).is_drag_pickup()).is_true()
	_board.action_offers.awaiting = false
	assert_object(_drag.pickup_intent(hand, card)).is_null()


func test_no_pickup_from_another_seats_hand_or_of_a_face_down_card() -> void:
	var card := _hold(BATTLE, ["battle_cards"], [1])
	var other_hand: CardManager = auto_free(CardManager.new())
	assert_object(_drag.pickup_intent(other_hand, card)).is_null()
	card.card_data = {}
	assert_object(_drag.pickup_intent(_board.pboard.hand_manager, card)).is_null()


func test_a_pickup_lights_what_the_policy_offers_and_moves_the_hand_away() -> void:
	_board.input_router.refused = [CardEnums.ActionType.GAIN_RAGE]
	_view.player(0).monster_zone = 3
	_pick_up(_hold(MONSTER, ["monster_cards", "rage_cards", "invade_cards"]))

	assert_array(_board.pboard.lit_zones).contains_exactly([2])
	assert_bool(_board.pboard.rage_lit).is_false()
	assert_bool(_board.pboard.discard_lit).is_true()
	assert_array(_board.action_offers.collapsed).contains_exactly([0])


# --- Drops ---

func test_a_battle_card_plays_into_the_zone_it_is_dropped_on() -> void:
	var card := _hold(BATTLE, ["battle_cards"], [1, 4])
	_pick_up(card)
	_drag.drop(card, _zone(4))

	assert_bool(_played().same_request(
			BoardIntent.play(0, CardEnums.ActionType.PLAY_BATTLE, "C", 4, &"drag"))).is_true()
	assert_bool(card.is_locked_in_zone).is_true()
	assert_bool(_board.pboard.hand_manager.drop_handled).is_true()
	assert_array(_board.pboard.lit_zones).is_empty()
	assert_int(_board.action_offers.restored).is_equal(1)
	assert_object(_drag.current).is_null()


func test_a_monster_card_plays_on_its_monsters_zone_naming_none() -> void:
	_view.player(0).monster_zone = 3
	var card := _hold(MONSTER, ["monster_cards", "rage_cards"])
	_pick_up(card)
	_drag.drop(card, _zone(2))

	assert_bool(_played().same_request(
			BoardIntent.play(0, CardEnums.ActionType.PLAY_MONSTER, "C", -1, &"drag"))).is_true()
	assert_bool(card.is_locked_in_zone).is_true()


func test_a_strategy_card_plays_into_the_free_slot_it_is_dropped_on() -> void:
	var card := _hold(STRATEGY, ["strategy_cards"])
	_pick_up(card)
	_drag.drop(card, _strategy(1))

	assert_bool(_played().same_request(BoardIntent.play_strategy(0, "C", 1, &"drag"))).is_true()
	assert_bool(card.is_locked_in_zone).is_false()


func test_a_strategy_card_is_not_played_on_a_hidden_slot() -> void:
	_board.pboard.strategy_slots[1].visible = false
	var card := _hold(STRATEGY, ["strategy_cards"])
	_pick_up(card)
	_drag.drop(card, _strategy(1))
	assert_array(_board.input_router.submitted).is_empty()


func test_the_rage_and_discard_displays_take_the_cards_that_pay() -> void:
	for place: Array in [[RAGE_AT, CardEnums.ActionType.GAIN_RAGE], [DISCARD_AT, CardEnums.ActionType.INVADE]]:
		_board.input_router.submitted.clear()
		var card := _hold(MONSTER, ["rage_cards", "invade_cards"])
		_pick_up(card)
		_drag.drop(card, place[0] + PLACE_SIZE / 2.0)
		assert_bool(_played().same_request(BoardIntent.play(0, place[1], "C", -1, &"drag"))).is_true()
		assert_bool(card.is_locked_in_zone).is_false()


func test_a_drop_the_rules_do_not_allow_plays_nothing() -> void:
	for at: Vector2 in [_zone(0), _strategy(0), RAGE_AT + PLACE_SIZE / 2.0, DISCARD_AT + PLACE_SIZE / 2.0, NOWHERE]:
		var card := _hold(BATTLE, ["battle_cards"], [1])
		_pick_up(card)
		_drag.drop(card, at)
		assert_bool(_board.pboard.hand_manager.drop_handled).is_false()
		assert_object(_drag.current).is_null()
	assert_array(_board.input_router.submitted).is_empty()


func test_a_drop_the_policy_refuses_gives_the_card_back() -> void:
	_board.input_router.refused = [CardEnums.ActionType.PLAY_BATTLE]
	var card := _hold(BATTLE, ["battle_cards"], [1])
	_pick_up(card)
	assert_array(_board.pboard.lit_zones).is_empty()
	_drag.drop(card, _zone(1))

	assert_int(_played().zone).is_equal(1)
	assert_bool(card.is_locked_in_zone).is_false()
	assert_bool(_board.pboard.hand_manager.drop_handled).is_false()


func test_a_drop_without_a_play_drag_plays_nothing() -> void:
	var card := _hold(BATTLE, ["battle_cards"], [1])
	_drag.drop(card, _zone(1))
	assert_array(_board.input_router.submitted).is_empty()


func test_a_card_that_left_the_hand_plays_nothing() -> void:
	var card := _hold(BATTLE, ["battle_cards"], [1])
	_pick_up(card)
	_view.player(0).hand.clear()
	_drag.drop(card, _zone(1))
	assert_array(_board.input_router.submitted).is_empty()


func test_a_drop_once_the_board_awaits_no_action_plays_nothing() -> void:
	var card := _hold(BATTLE, ["battle_cards"], [1])
	_pick_up(card)
	_board.action_offers.awaiting = false
	_drag.drop(card, _zone(1))
	assert_array(_board.input_router.submitted).is_empty()
	assert_bool(card.is_locked_in_zone).is_false()
	assert_bool(_board.pboard.hand_manager.drop_handled).is_false()


# --- Snap preview and reset ---

func test_the_dragged_card_snaps_only_over_an_offered_target() -> void:
	var card := _hold(BATTLE, ["battle_cards"], [1])
	_pick_up(card)
	card.pointer_position = _zone(0)
	_drag.process_drag()
	assert_bool(card.is_snap_previewing).is_false()
	card.pointer_position = _zone(1)
	_drag.process_drag()
	assert_bool(card.is_snap_previewing).is_true()
	card.pointer_position = NOWHERE
	_drag.process_drag()
	assert_bool(card.is_snap_previewing).is_false()


func test_a_rematch_forgets_the_drag() -> void:
	_pick_up(_hold(BATTLE, ["battle_cards"], [1]))
	assert_object(_drag.current).is_not_null()
	_board.get_node("GameSession").reset_match()
	assert_object(_drag.current).is_null()
