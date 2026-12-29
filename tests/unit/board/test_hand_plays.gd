extends GdUnitTestSuite

## HandPlays: what a hand card can do by the rules, the one calculation the
## drag (PlayDrag) and the hand hints share
## (hunterdurbin/godzilla-sim-issue-tracker#367).

const PLAY_BATTLE := CardEnums.ActionType.PLAY_BATTLE
const PLAY_STRATEGY := CardEnums.ActionType.PLAY_STRATEGY
const PLAY_MONSTER := CardEnums.ActionType.PLAY_MONSTER
const GAIN_RAGE := CardEnums.ActionType.GAIN_RAGE
const INVADE := CardEnums.ActionType.INVADE

var _view: ClientMatchView
var _monster := {"id": "M", "card_type": CardEnums.CardType.MONSTER}
var _battle := {"id": "B", "card_type": CardEnums.CardType.BATTLE}
var _strategy := {"id": "S", "card_type": CardEnums.CardType.STRATEGY}


func before_test() -> void:
	_view = ClientMatchView.new()
	_view.seat_blanks(2)
	_view.player(0).hand.assign([_monster, _battle, _strategy])


func _by_rules(card: Dictionary, playable: Dictionary) -> Array[int]:
	_view.receive_playable(playable)
	return HandPlays.by_rules(_view, card)


func test_a_monster_card_plays_gains_rage_and_invades() -> void:
	assert_array(_by_rules(_monster, {"monster_cards": [0], "rage_cards": [0], "invade_cards": [0]})) \
			.contains_exactly([PLAY_MONSTER, GAIN_RAGE, INVADE])


func test_each_card_type_reads_its_own_play_list() -> void:
	var every_play := {"monster_cards": [0, 1, 2], "battle_cards": [0, 1, 2], "strategy_cards": [0, 1, 2]}
	assert_array(_by_rules(_monster, every_play)).contains_exactly([PLAY_MONSTER])
	assert_array(_by_rules(_battle, every_play)).contains_exactly([PLAY_BATTLE])
	assert_array(_by_rules(_strategy, every_play)).contains_exactly([PLAY_STRATEGY])


func test_an_unplayable_card_can_still_invade() -> void:
	assert_array(_by_rules(_battle, {"battle_cards": [], "rage_cards": [0], "invade_cards": [1]})) \
			.contains_exactly([INVADE])


func test_a_card_the_lists_leave_out_does_nothing() -> void:
	assert_array(_by_rules(_strategy, {"strategy_cards": [0, 1], "rage_cards": [0], "invade_cards": [0, 1]})).is_empty()


func test_no_lists_no_actions() -> void:
	assert_array(_by_rules(_monster, {})).is_empty()


func test_a_card_not_in_the_turn_seats_hand_does_nothing() -> void:
	var every := {"battle_cards": [0, 1, 2], "invade_cards": [0, 1, 2]}
	assert_array(_by_rules({"id": "gone", "card_type": CardEnums.CardType.BATTLE}, every)).is_empty()
	assert_array(_by_rules({}, every)).is_empty()


func test_cards_for_lists_the_actions_hand_indices() -> void:
	_view.receive_playable({"rage_cards": [0], "battle_cards": [1]})
	assert_array(HandPlays.cards_for(_view, GAIN_RAGE)).contains_exactly([0])
	assert_array(HandPlays.cards_for(_view, PLAY_BATTLE)).contains_exactly([1])
	assert_array(HandPlays.cards_for(_view, INVADE)).is_empty()
	assert_array(HandPlays.cards_for(_view, CardEnums.ActionType.PASS)).is_empty()
