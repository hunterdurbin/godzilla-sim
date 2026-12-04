extends GdUnitTestSuite

## DeckValidator and <Overlord> (hunterdurbin/godzilla-sim-issue-tracker#54;
## decisions hunterdurbin/godzilla-sim-issue-tracker#52 rows 4 and 7): an
## Overlord fills its rank's slot in the monster deck; warnings flag 2+
## Overlords and an Overlord below rank 4 (no monster card above it can
## ever be played).

## A rank-2 Overlord: no such card is printed yet.
const LOW_OVERLORD := "TEST-OVERLORD-R2"


func before_test() -> void:
	CardData.CARD_TEMPLATES[LOW_OVERLORD] = {
		"id": LOW_OVERLORD,
		"name": "Low Overlord",
		"card_type": CardEnums.CardType.MONSTER,
		"rank": 2,
		"colors": [CardEnums.CardColor.RED],
		"traits": [CardEnums.CardTrait.GODZILLA, CardEnums.CardTrait.MINUS_ZERO],
		"threat_level": 12000,
		"invasion_icon": 1,
		"overlord": true,
	}


func after_test() -> void:
	CardData.CARD_TEMPLATES.erase(LOW_OVERLORD)


func _monsters(ids: Array) -> Array:
	return ids.map(func(id: String) -> Dictionary: return {"card_number": id, "quantity": 1})


func test_an_overlord_fills_its_rank_slot() -> void:
	# EBP05-005 is the rank-4 card: the monster deck is complete at 4 cards.
	var errors := DeckValidator.validate(
			_monsters(["EBP05-001", "EBP05-002", "EBP05-003", "EBP05-005"]), [])
	assert_array(errors).contains_exactly([Loc.t(DeckValidator.ERR_MAIN_COUNT) % 0])


func test_one_rank_4_overlord_gives_no_overlord_warning() -> void:
	var warnings := DeckValidator.warnings(
			_monsters(["EBP05-001", "EBP05-002", "EBP05-003", "EBP05-005"]), [])
	assert_array(warnings).is_empty()


func test_two_overlords_warn_once() -> void:
	var warnings := DeckValidator.warnings(
			_monsters(["EBP05-001", "EBP05-002", "EBP05-003", "EBP05-005", "EBP05-019"]), [])
	assert_array(warnings).contains_exactly([Loc.t(DeckValidator.WARN_MULTIPLE_OVERLORDS) % 2])
	assert_str(warnings[0]).starts_with("2 Overlord")  # translated, not the raw key


func test_two_copies_of_one_overlord_count_as_two() -> void:
	var monsters := _monsters(["EBP05-001", "EBP05-002", "EBP05-003"])
	monsters.append({"card_number": "EBP05-005", "quantity": 2})
	var warnings := DeckValidator.warnings(monsters, [])
	assert_array(warnings).contains([Loc.t(DeckValidator.WARN_MULTIPLE_OVERLORDS) % 2])


func test_an_overlord_below_rank_4_warns() -> void:
	var warnings := DeckValidator.warnings(
			_monsters(["EBP05-001", LOW_OVERLORD, "EBP05-003", "EBP05-004"]), [])
	assert_array(warnings).contains_exactly(
			[Loc.t(DeckValidator.WARN_OVERLORD_BELOW_RANK_4) % ["Low Overlord", 2]])
	assert_str(warnings[0]).starts_with("Low Overlord (rank 2) is an Overlord")
