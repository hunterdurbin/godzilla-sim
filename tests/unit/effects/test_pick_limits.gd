extends GdUnitTestSuite

## PickLimits: a card's own limits on a pool pick, by its PICK_COLOR_LIMITS
## const (hunterdurbin/godzilla-sim-issue-tracker#364).

const RED := {"id": "R", "colors": [CardEnums.CardColor.RED]}
const BLUE := {"id": "B", "colors": [CardEnums.CardColor.BLUE]}
const BOTH := {"id": "RB", "colors": [CardEnums.CardColor.RED, CardEnums.CardColor.BLUE]}
const GREEN := {"id": "G", "colors": [CardEnums.CardColor.GREEN]}


## A red/blue card is taken as either (EC-4), so the order never matters.
func test_one_red_and_one_blue() -> void:
	var limits := PickLimits.of("EBP03-011")

	assert_dict(limits).is_equal({CardEnums.CardColor.RED: 1, CardEnums.CardColor.BLUE: 1})
	for legal: Array in [[], [RED], [BLUE], [BOTH], [RED, BLUE], [BLUE, RED],
			[RED, BOTH], [BOTH, RED], [BLUE, BOTH], [BOTH, BLUE], [BOTH, BOTH]]:
		assert_bool(PickLimits.is_valid(limits, legal)).override_failure_message(str(legal)).is_true()
	for illegal: Array in [[RED, RED], [BLUE, BLUE], [RED, BLUE, BOTH], [BOTH, RED, BLUE], [RED, BOTH, BLUE],
			[BOTH, BOTH, RED], [BOTH, BOTH, BOTH], [GREEN], [RED, GREEN], [GREEN, BOTH]]:
		assert_bool(PickLimits.is_valid(limits, illegal)).override_failure_message(str(illegal)).is_false()


## What the overlay offers next is what the host would take.
func test_a_card_may_join_when_the_picks_stay_legal() -> void:
	var limits := PickLimits.of("EBP03-011")

	assert_bool(PickLimits.can_add(limits, [BOTH], RED)).is_true()
	assert_bool(PickLimits.can_add(limits, [BOTH], BLUE)).is_true()
	assert_bool(PickLimits.can_add(limits, [BOTH], BOTH)).is_true()
	assert_bool(PickLimits.can_add(limits, [RED], RED)).is_false()
	assert_bool(PickLimits.can_add(limits, [RED, BOTH], BLUE)).is_false()
	assert_bool(PickLimits.can_add(limits, [], GREEN)).is_false()


func test_a_card_without_limits_and_no_card_limit_nothing() -> void:
	for id: String in ["EBP04-088", "EBP03-042", "", "NOT-A-CARD"]:
		assert_dict(PickLimits.of(id)).override_failure_message(id).is_empty()
	assert_bool(PickLimits.is_valid({}, [RED, RED, GREEN])).is_true()
