extends GdUnitTestSuite

## CardNames: a card's name as the UI shows it, and engine text that names a
## card shown in the viewer's language
## (hunterdurbin/godzilla-sim-issue-tracker#320).

const States := preload("res://tests/fixtures/states.gd")
const RealCards := preload("res://tests/fixtures/real_cards.gd")

const LARVA := "EBP01-050"
const RODAN := "EBP01-059"

var _saved_locale := ""


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("ja")


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)


func test_a_card_is_named_in_the_locale_by_number_or_instance_id() -> void:
	assert_str(CardNames.of(LARVA)).is_equal("モスラ幼虫(1992)")
	assert_str(CardNames.of(LARVA + "_0_3")).is_equal("モスラ幼虫(1992)")
	TranslationServer.set_locale("en")
	assert_str(CardNames.of(LARVA + "_0_3")).is_equal("Mothra(larva)(1992)")


func test_a_card_with_no_japanese_name_keeps_its_english_one() -> void:
	assert_str(CardNames.of("EBP05-001")).is_equal(str(CardData.get_card_by_id("EBP05-001")["name"]))


func test_an_unknown_card_shows_the_fallback_else_its_number() -> void:
	assert_str(CardNames.of("ZZZ-001_0_1", "Zed")).is_equal("Zed")
	assert_str(CardNames.of("ZZZ-001_0_1")).is_equal("ZZZ-001")
	assert_str(CardNames.of("", "Zed")).is_equal("Zed")


## The engine's own labels, so a change of their wording fails here.
func test_every_place_of_the_engines_location_label_is_shown_in_japanese() -> void:
	var state := States.make_state()
	var p0 := state.players[0]
	var monster := RealCards.instance("EBP01-001")
	p0.current_monster = monster
	var zone := RealCards.instance(LARVA, 1)
	var covered := RealCards.instance(LARVA, 2)
	p0.push_zone_card(0, zone)
	p0.push_zone_card(2, covered)
	p0.push_zone_card(2, RealCards.instance(RODAN, 1))
	var strategy := RealCards.instance("EBP01-061")
	p0.strategy_zones[1] = strategy
	var discarded := RealCards.instance(RODAN, 2)
	p0.discard_pile.append(discarded)
	var gone := RealCards.instance(RODAN, 3)

	var shown := func(card: Dictionary) -> String:
		return CardNames.in_label(CheckTiming.card_location_label(state, 0, card), CardUtils.base_id(card))
	assert_str(shown.call(monster)).is_equal(CardNames.of("EBP01-001") + " (怪獣)")
	assert_str(shown.call(zone)).is_equal("モスラ幼虫(1992) (エリア1)")
	assert_str(shown.call(covered)).is_equal("モスラ幼虫(1992) (エリア3、カードの下)")
	assert_str(shown.call(strategy)).is_equal("鱗粉攻撃 (戦略2)")
	assert_str(shown.call(discarded)).is_equal("ファイヤーラドン (捨て札)")
	assert_str(shown.call(gone)).is_equal("ファイヤーラドン")

	TranslationServer.set_locale("en")
	for card: Dictionary in [monster, zone, covered, strategy, discarded, gone]:
		assert_str(shown.call(card)).is_equal(CheckTiming.card_location_label(state, 0, card))


func test_a_label_keeps_what_the_engine_adds_after_the_place() -> void:
	assert_str(CardNames.in_label("Mothra(larva)(1992) (Zone 1) (能力2)", LARVA)) \
			.is_equal("モスラ幼虫(1992) (エリア1) (能力2)")


func test_text_naming_the_card_shows_its_name() -> void:
	assert_str(CardNames.in_text("Fire Rodanを置く — エリアを選ぶ:", RODAN + "_0_1")) \
			.is_equal("ファイヤーラドンを置く — エリアを選ぶ:")
	assert_str(CardNames.in_label("エリア 3: Fire Rodan", RODAN)).is_equal("エリア 3: ファイヤーラドン")


func test_text_that_names_no_known_card_is_unchanged(card_id: String, test_parameters := [
		[""], ["ZZZ-001"], [LARVA]]) -> void:
	assert_str(CardNames.in_text("Fire Rodan", card_id)).is_equal("Fire Rodan")
	assert_str(CardNames.in_label("Fire Rodan (Zone 1)", card_id)).is_equal("Fire Rodan (Zone 1)")
