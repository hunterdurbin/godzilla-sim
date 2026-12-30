extends GdUnitTestSuite

## Confirm's desktop label (hunterdurbin/godzilla-sim-issue-tracker#425): on
## one line at its size, else smaller, else on two lines, never under
## ButtonLabelFit.MIN_SIZE.

## The desktop Confirm button's 80 px less its margins.
const WIDTH := 72.0
const BASE := 18

var _font: Font


func before() -> void:
	_font = (load("res://assets/ui/fonts/default_theme.tres") as Theme).default_font


func _fit(label: String, width: float = WIDTH) -> Dictionary:
	return ButtonLabelFit.fit(label, width, _font, BASE)


func test_a_label_that_fits_keeps_its_size() -> void:
	for label: String in ["Confirm", "Skip", "Advance", "決定", "スキップ", "撃退確認", "前進"]:
		assert_dict(_fit(label)).is_equal({"text": label, "size": BASE})


func test_a_slightly_wide_label_shrinks_on_one_line() -> void:
	for label: String in ["Next Turn", "End Phase", "Main Phase", "次のターン", "1枚ドロー"]:
		var fitted := _fit(label)
		assert_str(fitted["text"]).is_equal(label)
		assert_int(fitted["size"]).is_between(ButtonLabelFit.MIN_SIZE, BASE - 1)
		assert_float(ButtonLabelFit.text_width(label, _font, fitted["size"])).is_less_equal(WIDTH)


func test_a_long_label_takes_two_lines() -> void:
	var lines := {
		"Discard Strategies": "Discard\nStrategies",
		"Counter Phase": "Counter\nPhase",
		"Draw 10 card(s)": "Draw 10\ncard(s)",
		"戦略カード廃棄": "戦略カード\n廃棄", # not 戦略カー / ド
		"メインフェイズ": "メイン\nフェイズ", # no line starts with a small ェ
		"エンドフェイズ": "エンド\nフェイズ",
	}
	for label: String in lines:
		var fitted := _fit(label)
		assert_str(fitted["text"]).is_equal(lines[label])
		assert_int(fitted["size"]).is_between(ButtonLabelFit.MIN_SIZE, ButtonLabelFit.TWO_LINE_SIZE)
		assert_float(ButtonLabelFit.text_width(fitted["text"], _font, fitted["size"])).is_less_equal(WIDTH)


func test_a_label_too_wide_for_two_lines_stops_at_the_floor() -> void:
	var fitted := _fit("Incomprehensibilities")
	assert_dict(fitted).is_equal({"text": "Incomprehensibilities", "size": ButtonLabelFit.MIN_SIZE})


func test_one_line_size_is_the_largest_that_fits_or_none() -> void:
	assert_int(ButtonLabelFit.one_line_size("Skip", WIDTH, _font, BASE)).is_equal(BASE)
	var size := ButtonLabelFit.one_line_size("キャンセル", WIDTH, _font, 16)
	assert_int(size).is_between(ButtonLabelFit.MIN_SIZE, 15)
	assert_float(ButtonLabelFit.text_width("キャンセル", _font, size + 1)).is_greater(WIDTH)
	assert_int(ButtonLabelFit.one_line_size("Discard Strategies", WIDTH, _font, BASE)).is_equal(0)
