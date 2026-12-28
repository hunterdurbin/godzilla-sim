extends GdUnitTestSuite

## The theme's font (assets/ui/fonts/README.md): Japanese text has its glyphs
## in the game, without a font of the player's system
## (hunterdurbin/godzilla-sim-issue-tracker#431).

const JAPANESE := "怪獣が進攻する。「ゴジラ」、等級Ⅳ・撃退力"
const LATIN := "Your Godzilla advances to zone 3."


func _theme_font() -> Font:
	return ThemeDB.get_project_theme().default_font


## `font` as it draws on a system with no fonts installed.
func _without_system_fonts(font: Font) -> Font:
	var copy: Font = font.duplicate()
	if copy is FontFile:
		(copy as FontFile).allow_system_fallback = false
	elif copy is FontVariation:
		(copy as FontVariation).base_font = _without_system_fonts((font as FontVariation).base_font)
	var fallbacks: Array[Font] = []
	for fallback: Font in font.fallbacks:
		fallbacks.append(_without_system_fonts(fallback))
	copy.fallbacks = fallbacks
	return copy


func _glyphs(font: Font, text: String) -> Array[Dictionary]:
	var line := TextLine.new()
	line.add_string(text, font, 16)
	return TextServerManager.get_primary_interface().shaped_text_get_glyphs(line.get_rid())


## How many glyphs of `text` show as an empty box.
func _boxes(font: Font, text: String) -> int:
	return _glyphs(font, text).filter(func(glyph: Dictionary) -> bool:
		return not (glyph["font_rid"] as RID).is_valid()).size()


func test_japanese_needs_no_system_font() -> void:
	var font := _without_system_fonts(_theme_font())

	assert_int(_boxes(font, JAPANESE)).is_equal(0)
	assert_int(_boxes(font, LATIN)).is_equal(0)
	assert_int(_boxes(font, "🦖")).is_equal(1) # the count sees what no font has


func test_other_scripts_still_use_the_system_font() -> void:
	for font: Font in [(_theme_font() as FontVariation).base_font] + _theme_font().fallbacks:
		assert_bool((font as FontFile).allow_system_fallback).is_true()


func test_latin_text_keeps_its_font_and_line_height() -> void:
	var latin: Font = load("res://assets/ui/fonts/NotoSans-Regular.ttf")
	for glyph in _glyphs(_theme_font(), LATIN):
		assert_that(glyph["font_rid"]).is_equal(latin.get_rids()[0])
	for px in range(6, 65):
		assert_float(_theme_font().get_ascent(px)).is_equal(latin.get_ascent(px))
		assert_float(_theme_font().get_height(px)).is_equal(latin.get_height(px))


func test_japanese_lines_are_as_tall_as_latin_ones() -> void:
	for px in range(6, 65):
		assert_float(_theme_font().get_string_size(JAPANESE, HORIZONTAL_ALIGNMENT_LEFT, -1, px).y) \
				.is_equal(_theme_font().get_string_size(LATIN, HORIZONTAL_ALIGNMENT_LEFT, -1, px).y)


func test_emboldened_thickens_japanese_too() -> void:
	var server := TextServerManager.get_primary_interface()
	var bold := UiFont.emboldened(_theme_font(), 0.9)
	var glyphs := _glyphs(bold, "Zone 3 怪獣")
	assert_int(glyphs.size()).is_equal(9)
	for glyph in glyphs:
		assert_float(server.font_get_embolden(glyph["font_rid"])).is_equal_approx(0.9, 0.001)
