extends GdUnitTestSuite

## PickLimits: a card's own limits on a pool pick, by its PICK_COLOR_LIMITS
## const (hunterdurbin/godzilla-sim-issue-tracker#364).

const RED := {"id": "R", "colors": [CardEnums.CardColor.RED]}
const BLUE := {"id": "B", "colors": [CardEnums.CardColor.BLUE]}
const BOTH := {"id": "RB", "colors": [CardEnums.CardColor.RED, CardEnums.CardColor.BLUE]}
const GREEN := {"id": "G", "colors": [CardEnums.CardColor.GREEN]}


func test_one_red_and_one_blue() -> void:
	var limits := PickLimits.of("EBP03-011")

	assert_dict(limits).is_equal({CardEnums.CardColor.RED: 1, CardEnums.CardColor.BLUE: 1})
	for legal: Array in [[], [RED], [BLUE], [BOTH], [RED, BLUE], [BLUE, RED], [RED, BOTH], [BLUE, BOTH]]:
		assert_bool(PickLimits.is_valid(limits, legal)).override_failure_message(str(legal)).is_true()
	# A red/blue card counts towards both colours.
	for too_many: Array in [[RED, RED], [BLUE, BLUE], [BOTH, RED], [BOTH, BOTH], [RED, BLUE, BOTH], [GREEN]]:
		assert_bool(PickLimits.is_valid(limits, too_many)).override_failure_message(str(too_many)).is_false()


func test_a_card_without_limits_and_no_card_limit_nothing() -> void:
	for id: String in ["EBP04-088", "EBP03-042", "", "NOT-A-CARD"]:
		assert_dict(PickLimits.of(id)).override_failure_message(id).is_empty()
	assert_bool(PickLimits.is_valid({}, [RED, RED, GREEN])).is_true()
