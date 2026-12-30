extends GdUnitTestSuite

## The card search looks through the card text of the shown language
## (hunterdurbin/godzilla-sim-issue-tracker#426).

const NO_KEYWORD := "EBP01-001" # あなたの撃退フェイズ開始時、あなたの山札を上から１枚捨て札にする。…
const DESTROYS := "EBP01-002" # <強襲Ⅰ>… 相手の等級５以下の交戦カードを１枚<破壊>する。
const BURST := "EBP01-005" # <強襲Ⅲ>（…エンドフェイズ開始時…）<出現時>相手は自分の手札を４枚になるよう捨てる。
const NO_JAPANESE_TEXT := "RAGE-MARKER"

var _saved_locale := ""


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)


func _finds(query: String, card_id: String) -> bool:
	return CardSearch.matches(CardData.CARD_TEMPLATES[card_id], CardSearch.parse(query))


func _ids_found(query: String) -> Array:
	var criteria := CardSearch.parse(query)
	return CardData.CARD_TEMPLATES.keys().filter(func(id: String) -> bool:
		return CardSearch.matches(CardData.CARD_TEMPLATES[id], criteria))


func test_a_word_of_the_japanese_text_or_a_part_of_it_finds_the_card_in_japanese() -> void:
	TranslationServer.set_locale("ja")
	assert_bool(_finds("強襲", BURST)).is_true()
	assert_bool(_finds("襲", BURST)).is_true()
	assert_bool(_finds("手札", BURST)).is_true()
	assert_bool(_finds("強襲", NO_KEYWORD)).is_false()
	assert_bool(_finds("!強襲", BURST)).is_false()
	assert_bool(_finds("強襲, 手札", BURST)).is_true()
	assert_bool(_finds("強襲, 手札", DESTROYS)).is_false()


func test_the_width_and_kana_variants_match_in_the_japanese_text() -> void:
	TranslationServer.set_locale("ja")
	for query: String in ["手札を４枚", "手札を4枚", "エンドフェイズ", "えんどふぇいず", "(これは等級Ⅲ", "（これは等級Ⅲ"]:
		assert_bool(_finds(query, BURST)).override_failure_message(query).is_true()


## The card prints a keyword without the angle brackets `cards.csv` puts
## around it, and the game's prompts write it with them.
func test_a_keyword_is_found_with_and_without_its_marks_in_japanese() -> void:
	TranslationServer.set_locale("ja")
	for query: String in ["１枚破壊する", "破壊する", "<破壊>", "<破壊>する", "＜破壊＞", "<強襲", "<強襲Ⅰ>"]:
		assert_bool(_finds(query, DESTROYS)).override_failure_message(query).is_true()
		assert_bool(_finds(query, NO_KEYWORD)).override_failure_message(query).is_false()
	assert_array(_ids_found("<強襲>")).is_equal(_ids_found("強襲"))
	assert_bool(_finds("!<破壊>", DESTROYS)).is_false()
	assert_bool(_finds("!<破壊>", NO_KEYWORD)).is_true()


## Some cards print a keyword and its number with a space between them, some
## without: either way of typing it finds them all.
func test_a_numbered_keyword_is_found_with_and_without_its_space() -> void:
	for pair: Array in [["burst 1", "burst1"], ["burst 2", "Burst2"], ["evolution 5", "evolution5"],
			["awakening 6", "<Awakening6>"]]:
		var with_space := _ids_found(pair[0])
		assert_array(with_space).override_failure_message(str(pair)).is_not_empty()
		assert_array(_ids_found(pair[1])).override_failure_message(str(pair)).is_equal(with_space)
	assert_array(_ids_found("burst 1")).contains(["EBP01-002", "ESD01-005"])
	assert_array(_ids_found("burst 2")).contains(["EBP01-009", "ESD01-006", "EBP05-006"])


func test_a_trait_finds_the_card_that_has_it() -> void:
	assert_array(_ids_found("minus zero")).contains(["EBP05-064", "EBP05-022", "EBP05-014"])


func test_a_mark_alone_finds_the_same_cards_in_both_languages() -> void:
	for query: String in ["<", ">", "<>"]:
		TranslationServer.set_locale("en")
		var in_english := _ids_found(query)
		TranslationServer.set_locale("ja")
		assert_array(_ids_found(query)).override_failure_message(query).is_equal(in_english)


func test_the_text_keys_find_no_card() -> void:
	for locale: String in ["en", "ja"]:
		TranslationServer.set_locale(locale)
		for query: String in ["_desc", "card_"]:
			assert_array(_ids_found(query)).override_failure_message("%s %s" % [locale, query]).is_empty()


func test_every_card_is_found_by_each_sentence_of_its_japanese_text() -> void:
	TranslationServer.set_locale("ja")
	var searched := 0
	var missed: Array[String] = []
	for id: String in CardData.CARD_TEMPLATES:
		var text := Loc.t("CARD_%s_DESC" % id)
		if text in ["CARD_%s_DESC" % id, CardData.CARD_TEMPLATES[id].get("description", "")]:
			continue # no Japanese text
		for sentence in text.replace("<", "").replace(">", "").replace("\n", "。").replace(",", "。").split("。", false):
			searched += 1
			if not _finds(sentence, id):
				missed.append("%s %s" % [id, sentence])
	assert_int(searched).is_greater(900)
	assert_array(missed).is_empty()


func test_every_card_is_found_by_the_words_of_its_english_text_in_both_languages() -> void:
	for locale: String in ["en", "ja"]:
		TranslationServer.set_locale(locale)
		var missed: Array[String] = []
		for id: String in CardData.CARD_TEMPLATES:
			for word in str(CardData.CARD_TEMPLATES[id].get("description", "")).replace(",", " ").split(" ", false):
				if not word.begins_with("!") and not _finds(word, id):
					missed.append("%s %s" % [id, word])
		assert_array(missed).override_failure_message("%s %s" % [locale, missed]).is_empty()


func test_a_card_without_japanese_text_is_found_by_its_english_text() -> void:
	TranslationServer.set_locale("ja")
	assert_array(_ids_found("placeholder representing")).is_equal([NO_JAPANESE_TEXT])


func test_the_searched_text_follows_a_language_change() -> void:
	for _round in range(2):
		TranslationServer.set_locale("ja")
		assert_array(_ids_found("強襲")).contains([DESTROYS, BURST])
		TranslationServer.set_locale("en")
		assert_array(_ids_found("強襲")).is_empty()
