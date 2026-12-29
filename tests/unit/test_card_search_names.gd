extends GdUnitTestSuite

## The card search and the deck builder's sort by name use the card names of
## the shown language (hunterdurbin/godzilla-sim-issue-tracker#404).

const GODZILLA_1954 := "EBP01-001"
const LARVA_1992 := "EBP01-050" # モスラ幼虫(1992)
const CHIBI_GODZILLA := "EBP02-077" # ちびゴジラ
const VS_MEGAGUIRUS := "EBP01-064" # ゴジラｘメガギラス G消滅作戦
const MODIFIED_MASER := "EBP02-031" # 92式メーサー戦車（改）

var _saved_locale := ""


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)


func _finds(query: String, card_id: String) -> bool:
	return CardSearch.matches(CardData.get_card_by_id(card_id), CardSearch.parse(query))


func _ids_found(query: String) -> Array:
	var criteria := CardSearch.parse(query)
	return CardData.CARD_TEMPLATES.keys().filter(func(id: String) -> bool:
		return CardSearch.matches(CardData.CARD_TEMPLATES[id], criteria))


func test_a_japanese_name_or_a_part_of_it_finds_the_card_in_japanese() -> void:
	TranslationServer.set_locale("ja")
	assert_bool(_finds("ゴジラ", GODZILLA_1954)).is_true()
	assert_bool(_finds("ゴジラ(1954)", GODZILLA_1954)).is_true()
	assert_bool(_finds("幼虫", LARVA_1992)).is_true()
	assert_bool(_finds("ゴジラ", LARVA_1992)).is_false()
	assert_bool(_finds("!幼虫", LARVA_1992)).is_false()


func test_an_english_name_finds_the_card_in_both_languages() -> void:
	for locale: String in ["en", "ja"]:
		TranslationServer.set_locale(locale)
		assert_bool(_finds("godzilla(1954)", GODZILLA_1954)).override_failure_message(locale).is_true()
		assert_bool(_finds("Mothra(larva)", LARVA_1992)).override_failure_message(locale).is_true()
		assert_bool(_finds("mothra(larva)", GODZILLA_1954)).override_failure_message(locale).is_false()


func test_full_width_and_half_width_match_each_other() -> void:
	TranslationServer.set_locale("ja")
	assert_bool(_finds("ゴジラ（１９５４）", GODZILLA_1954)).is_true()
	assert_bool(_finds("戦車(改)", MODIFIED_MASER)).is_true()
	assert_bool(_finds("戦車（改）", MODIFIED_MASER)).is_true()
	assert_bool(_finds("ゴジラxメガギラス　ｇ消滅", VS_MEGAGUIRUS)).is_true()
	TranslationServer.set_locale("en")
	assert_bool(_finds("Ｇｏｄｚｉｌｌａ（１９５４）", GODZILLA_1954)).is_true()


func test_hiragana_and_katakana_match_each_other() -> void:
	TranslationServer.set_locale("ja")
	assert_bool(_finds("ごじら", GODZILLA_1954)).is_true()
	assert_bool(_finds("ちびごじら", CHIBI_GODZILLA)).is_true()
	assert_bool(_finds("チビゴジラ", CHIBI_GODZILLA)).is_true()


## The same cards in both languages, by the numbers on the cards alone.
func test_the_number_terms_find_the_same_cards_in_both_languages() -> void:
	for pair: Array in [["cp>1000", "ｃｐ＞１０００"], ["r=3", "ｒ＝３"], ["threat<=5000", "threat＜＝5000"],
			[">7000", "＞７０００"], ["!r=3, cp>1000", "！ｒ＝３，ｃｐ＞１０００"]]:
		TranslationServer.set_locale("en")
		var expected := _ids_found(pair[0])
		assert_array(expected).is_not_empty()
		assert_array(_ids_found(pair[1])).is_equal(expected)
		TranslationServer.set_locale("ja")
		assert_array(_ids_found(pair[0])).is_equal(expected)
		assert_array(_ids_found(pair[1])).is_equal(expected)


func _pool_sorted_by_name(locale: String) -> Array:
	TranslationServer.set_locale(locale)
	var builder: Control = auto_free(load("res://scenes/deck_builder/DeckBuilder.tscn").instantiate())
	add_child(builder)
	builder._format = "unrestricted"
	builder._sort_mode = 1
	builder._apply_filters()
	return builder._filtered_pool_cards


func test_sort_by_name_in_english_is_by_the_english_name_then_the_number() -> void:
	var pool := _pool_sorted_by_name("en")
	var expected := pool.duplicate()
	expected.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return [a["name"], a["id"]] < [b["name"], b["id"]])
	assert_array(pool.map(_id_of)).is_equal(expected.map(_id_of))


func test_sort_by_name_in_japanese_is_by_the_japanese_name() -> void:
	var ids := _pool_sorted_by_name("ja").map(_id_of)
	var in_order := [
		"EBP05-041", # MOTHER
		"EBP01-020", # アンギラス(1968)
		"EBP01-072", # ガイガン(2022)
		GODZILLA_1954, # ゴジラ(1954)
		"EBP01-005", # ゴジラ(1955)
		CHIBI_GODZILLA, # ちびゴジラ, among the katakana names
		LARVA_1992, # モスラ幼虫(1992)
		"EBP01-053", # ラドン(1993)
		"EBP01-076", # 怪獣総進撃, kanji last
	]
	var places := in_order.map(func(id: String) -> int: return ids.find(id))
	var sorted_places := places.duplicate()
	sorted_places.sort()
	assert_array(places).not_contains([-1])
	assert_array(places).is_equal(sorted_places)


func _id_of(card: Dictionary) -> String:
	return card["id"]
