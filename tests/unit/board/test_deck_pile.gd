extends GdUnitTestSuite

## DeckPile, the main deck's and the monster deck's drawing
## (hunterdurbin/godzilla-sim-issue-tracker#481): a still pile has one
## clipped card back whatever its count, and draws nothing at 0. The jostle
## through FlightQueue: test_flight_queue_deck.gd, test_flight_place_contract.gd.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

var _board: Control


func before_test() -> void:
	_board = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
	_board.player_id = 0
	_board.size = Vector2(1200, 400)
	add_child(_board)


## Sync the board with `count` cards in the main deck and in the monster deck.
func _sync(count: int) -> void:
	var deck: Array = []
	var monsters: Array = []
	for i in range(count):
		deck.append(Cards.battle(1, 1000, "D%d" % i))
		monsters.append(Cards.battle(1, 1000, "M%d" % i))
	var player: PlayerState = States.make_state({"p0": {"main_deck": deck}}).players[0]
	player.monster_deck.assign(monsters)
	_board.sync_to_state(player)


## The items under `node` that clip their children and are shown.
func _clipped(node: Node) -> int:
	var count := 0
	var item := node as CanvasItem
	if item and item.clip_children != CanvasItem.CLIP_CHILDREN_DISABLED and item.is_visible_in_tree():
		count += 1
	for child in node.get_children():
		count += _clipped(child)
	return count


func test_a_still_pile_has_one_clipped_card_at_any_count_above_0() -> void:
	for count: int in [1, 2, 7, 20, 50, 0, 3]:
		_sync(count)
		for display: Control in [_board.deck_display(), _board.monster_info_display]:
			assert_int(_clipped(display)) \
					.override_failure_message("%s with %d cards" % [display.name, count]) \
					.is_equal(mini(count, 1))


func test_a_jostles_loose_cards_exist_only_while_it_plays() -> void:
	var pile: DeckPile = _board.deck_pile()
	var ended := {"n": 0}
	pile.settled.connect(func() -> void: ended["n"] += 1)
	for count: int in [1, 5, 20]:
		_sync(count)
		var done := pile.jostle(5.0)
		assert_bool(done.is_null()).is_false()
		assert_int(_clipped(pile)) \
				.override_failure_message("%d cards jostling" % count) \
				.is_equal(mini(count, DeckPile.JOSTLE_LAYERS))
		pile.stop_jostle()
		assert_int(_clipped(pile)) \
				.override_failure_message("%d cards, jostle cut short" % count).is_equal(1)
	assert_int(ended["n"]).is_equal(3)
	pile.stop_jostle()
	assert_int(ended["n"]).override_failure_message("nothing played: nothing settles").is_equal(3)


func test_a_count_changed_mid_jostle_shows_and_the_pile_settles_on_it() -> void:
	var pile: DeckPile = _board.deck_pile()
	_sync(10)
	pile.jostle(5.0) # its loose cards: the 3rd to the 10th
	_sync(6)
	assert_int(_clipped(pile)).is_equal(4)
	_sync(1)
	assert_int(_clipped(pile)).override_failure_message("the top card, under the loose ones").is_equal(1)
	_sync(0)
	assert_int(_clipped(pile)).is_equal(0)
	_sync(12)
	assert_int(_clipped(pile)).override_failure_message("the loose cards and the new top one").is_equal(9)
	pile.stop_jostle()
	assert_int(_clipped(pile)).is_equal(1)
