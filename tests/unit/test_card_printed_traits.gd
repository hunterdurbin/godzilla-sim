extends GdUnitTestSuite
## Cards have the traits that are printed on them, no more
## (hunterdurbin/godzilla-sim-issue-tracker#469). Checked against the printed
## English cards and the official Japanese card list on 2026-12-30.

const T := CardEnums.CardTrait

## Card names that once were given as traits. No card prints them; the values
## stay in CardTrait because saves and replays store traits as numbers.
const NOT_PRINTED_ON_ANY_CARD := [T.GODZILLA_EARTH, T.HIGHER_DIMENSIONAL, T.VALKYRIE]


func test_cards_have_only_their_printed_traits(card_id: String, traits: Array, _test_parameters := [
	["EBP04-031", [T.MONSTER_X]],
	["EBP04-032", [T.MONSTER_X]],
	["EBP04-054", [T.DESTOROYAH]],
	["EBP04-055", [T.GHIDORAH]],
	["EBP04-060", [T.WEAPON]],
	["EBP04-065", [T.GODZILLA]],
	["EBP04-067", [T.GODZILLA]],
	["EBP04-T01", [T.TOKEN, T.GODZILLA]],
	["EBP05-065", []],
]) -> void:
	assert_array(CardData.CARD_TEMPLATES[card_id]["traits"]).contains_exactly_in_any_order(traits)


func test_no_card_has_a_card_name_as_its_trait() -> void:
	var found: Array[String] = []
	for card_id: String in CardData.CARD_TEMPLATES:
		if CardUtils.has_any_trait(CardData.CARD_TEMPLATES[card_id], NOT_PRINTED_ON_ANY_CARD):
			found.append(card_id)
	assert_array(found).is_empty()
