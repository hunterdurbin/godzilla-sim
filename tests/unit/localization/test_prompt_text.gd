extends GdUnitTestSuite

## PromptText: what the engine packs reads in the reader's own language, and
## text that can't be read is left as it came.

const FORMATS_SOURCE := "res://translations/strings.csv"

var _saved_locale := ""


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)


## `text` as an English and as a Japanese player read it.
func _readings(text: String) -> Array[String]:
	var readings: Array[String] = []
	for language: String in ["en", "ja"]:
		TranslationServer.set_locale(language)
		readings.append(PromptText.shown(text))
	return readings


func test_a_plain_key_reads_in_each_language() -> void:
	assert_array(_readings("STR_EFF_BTN_YES")).is_equal(["Yes", "はい"])


func test_values_fill_the_placeholders_in_each_language() -> void:
	assert_array(_readings(PromptText.of("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT", [6]))).is_equal([
			"Destroy an opponent's Rank 6 or lower battle card:", "相手の等級6以下の交戦カードを<破壊>する:"])


## A number in a %s placeholder has no decimals, though JSON has only floats.
func test_a_whole_number_reads_as_one_everywhere() -> void:
	assert_str(_readings(PromptText.of("STR_EFF_COPY_VARIANT_FMT", ["a", 2]))[0]).is_equal("a (2)")


func test_a_card_is_named_in_each_language() -> void:
	assert_array(_readings(PromptText.of("STR_EFF_PLAY_ZONES_FMT", [PromptText.card({"id": "EBP01-001_0_3"})]))) \
			.is_equal(["Play Godzilla(1954) — choose a zone:", "ゴジラ(1954)を置く — エリアを選ぶ:"])


func test_a_prompt_text_may_be_a_value_of_another() -> void:
	var zones := PromptText.of("STR_EFF_AVAILABLE_ZONES_FMT", ["1, 2"])
	assert_array(_readings(PromptText.of("STR_EFF_WITH_ZONES_FMT", ["STR_EFF_CHOOSE_ONE", zones]))) \
			.is_equal(["Choose one: (available: 1, 2)", "ひとつ選ぶ: （空き: 1, 2）"])


## Values are shown as they are, whatever they hold.
func test_a_value_is_never_read_as_a_placeholder() -> void:
	var odd := "50% \"[%d]\" \\ %s"
	assert_str(_readings(PromptText.of("STR_EFF_COPY_VARIANT_FMT", [odd, "%%"]))[0]).is_equal(odd + " (%%)")


func test_surrounding_space_is_kept() -> void:
	assert_str(_readings("STR_EFF_BTN_YES ")[0]).is_equal("Yes ")


## Anything else is left alone: a finished sentence, an unknown key, and
## values that don't fit the key (their number, their kind, broken JSON).
func test_text_that_cannot_be_read_is_returned_as_it_came() -> void:
	var rank := "STR_EFF_DESTROY_OPP_RANK_LOWER_FMT"
	for text: String in ["", "Pick a card", "Mothra (Zone 1)", "STR_", "STR_NO_SUCH_KEY", "STR_NO_SUCH_KEY[1]",
			rank + "[]", rank + "[1,2]", rank + "[\"six\"]", rank + "[1.5]", rank + "[1e999]", rank + "[null]",
			rank + "[[6]]", rank + "[true]", rank + "[{}]", rank + "[{\"card\":6}]", rank + "[6", rank + "[6]]",
			rank + "[6] more", "STR_EFF_BTN_YES[1]", "[6]"]:
		assert_array(_readings(text)).override_failure_message("'%s' did not stay as it is" % text) \
				.is_equal([text, text])


## A card this game lacks has no name to show; its number stands in.
func test_an_unknown_card_shows_its_number() -> void:
	assert_str(_readings(PromptText.of("STR_EFF_PLAY_ZONES_FMT", [{"card": "XYZ-999"}]))[0]) \
			.is_equal("Play XYZ-999 — choose a zone:")


## `values` go in by position, so every prompt's placeholders come in the same
## order in both languages, and are ones PromptText fills.
func test_every_prompt_takes_the_same_values_in_both_languages() -> void:
	var any_specifier := RegEx.create_from_string("%.?")
	var file := FileAccess.open(FORMATS_SOURCE, FileAccess.READ)
	var checked := 0
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() < 3 or not (row[0].begins_with("STR_EFF_") or row[0].begins_with("STR_AH_")
				or row[0].begins_with("STR_STEP_")):
			continue
		if not row[0].ends_with("_FMT"):
			continue
		var specifiers: Array = []
		for text: String in [row[1], row[2] if not row[2].is_empty() else row[1]]:
			specifiers.append(any_specifier.search_all(text).map(func(m: RegExMatch) -> String: return m.get_string()))
		assert_array(specifiers[1]).override_failure_message("%s: %s in English, %s in Japanese"
				% [row[0], specifiers[0], specifiers[1]]).is_equal(specifiers[0])
		for specifier: String in specifiers[0]:
			assert_array(["%s", "%d", "%%"]).contains([specifier])
		checked += 1
	assert_int(checked).is_greater(30)
