extends Node

## The deck builder's search box shows its whole example text, in English and
## Japanese, on a 1280x720 canvas and on a phone-wide one (canvas 1560x720),
## and its filter row stays inside its panel with no control over another.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> DeckBuilderSearchBoxTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const DECK_BUILDER := preload("res://scenes/deck_builder/DeckBuilder.tscn")
const LANGUAGES: Array[String] = ["en", "ja"]
## [canvas size, mobile layout]
const SCREENS: Array = [
	[Vector2i(1280, 720), false],
	[Vector2i(1280, 720), true],
	[Vector2i(1560, 720), true],
]

var _failures: Array[String] = []


func _ready() -> void:
	var settings := SettingsOverride.enter_memory_only()
	var locale := TranslationServer.get_locale()
	var canvas := get_window().content_scale_size
	for language in LANGUAGES:
		for screen in SCREENS:
			await _check(language, screen[0], screen[1])
	get_window().content_scale_size = canvas
	TranslationServer.set_locale(locale)
	SettingsOverride.restore(settings)
	if _failures.is_empty():
		print("DECK_BUILDER_SEARCH_BOX_TEST_PASS")
	else:
		for failure in _failures:
			printerr("DECK_BUILDER_SEARCH_BOX_TEST_FAIL: " + failure)
	AppQuit.quit(get_tree(), 0 if _failures.is_empty() else 1)


func _check(language: String, canvas: Vector2i, mobile: bool) -> void:
	TranslationServer.set_locale(language)
	GameSettings.use_mobile_layout = mobile
	get_window().content_scale_size = canvas
	var builder: Control = DECK_BUILDER.instantiate()
	add_child(builder)
	for i in range(5):
		await get_tree().process_frame

	var what := "%s %dx%d %s" % [language, canvas.x, canvas.y,
			"mobile" if mobile else "desktop"]
	var box: LineEdit = builder.search_edit
	var font := box.get_theme_font("font")
	var text_width := font.get_string_size(box.placeholder_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, box.get_theme_font_size("font_size")).x
	var style := box.get_theme_stylebox("normal")
	var inner := box.size.x - style.get_margin(SIDE_LEFT) - style.get_margin(SIDE_RIGHT)
	print("%s: text %.0f, inner %.0f, box %.0f" % [what, text_width, inner, box.size.x])
	if text_width > inner:
		_failures.append("%s: the example is %.0f px, the box holds %.0f"
				% [what, text_width, inner])
	_check_row(box.get_parent(), what)
	builder.queue_free()
	await get_tree().process_frame


## The filter row's controls, left to right, stay inside the row's panel and
## the screen, none over the next.
func _check_row(row: HBoxContainer, what: String) -> void:
	var panel: Control = row.get_parent().get_parent()
	var screen := get_viewport().get_visible_rect()
	if not screen.encloses(panel.get_global_rect()):
		_failures.append("%s: the filter panel %s leaves the screen %s"
				% [what, panel.get_global_rect(), screen.size])
	var right_edge := panel.get_global_rect().position.x
	for child: Control in row.get_children():
		var rect := child.get_global_rect()
		print("    %s %s" % [child.get_class(), rect])
		if rect.position.x < right_edge or not panel.get_global_rect().encloses(rect):
			_failures.append("%s: %s %s overlaps or leaves the row"
					% [what, child.get_class(), rect])
		right_edge = rect.end.x
