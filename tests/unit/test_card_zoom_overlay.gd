extends GdUnitTestSuite

## CardZoomOverlayUI modifier-sources panel: a battle card's "add … counter
## power to your total" (cp_total, EBP05-022) gets its own section — it is
## the total's counter power, not the card's
## (hunterdurbin/godzilla-sim-issue-tracker#93).

const Real := preload("res://tests/fixtures/real_cards.gd")
const ZOOM_SCENE := preload("res://scenes/board/overlays/CardZoomOverlay.tscn")

var _zoom: CardZoomOverlayUI


func before_test() -> void:
	var parent: Control = auto_free(Control.new())
	add_child(parent)
	parent.size = Vector2(1280, 720)
	_zoom = ZOOM_SCENE.instantiate()
	parent.add_child(_zoom)


func _panel_texts() -> Array[String]:
	var out: Array[String] = []
	for label: Label in _zoom._sources_list.find_children("*", "Label", true, false):
		out.append(label.text)
	return out


func test_total_cp_bonus_has_its_own_section() -> void:
	var card: Dictionary = Real.instance("EBP05-022")
	var entry := ModifierBreakdown.entry("cp_total", 4000, card, 2, 0, BoardLocation.zone(0, 2))
	_zoom.show_card(card, 0, [entry])
	await await_idle_frame()

	assert_bool(_zoom._sources_panel.visible).is_true()
	var texts := _panel_texts()
	assert_array(texts).contains([tr("STR_ZOOM_MOD_SEC_TOTAL").to_upper(), "+4000",
		tr("STR_ZOOM_MOD_OWN_EFFECT")])
	# Not listed as the card's own counter power.
	assert_array(texts).not_contains([tr("STR_ZOOM_MOD_SEC_POWER").to_upper()])
	_zoom.hide_zoom()


func test_negative_total_bonus_reads_as_a_loss() -> void:
	var card: Dictionary = Real.instance("EBP05-022")
	_zoom.show_card(card, 0, [ModifierBreakdown.entry("cp_total", -2000, card, 2, 0, BoardLocation.zone(0, 2))])
	await await_idle_frame()

	var amount: Label = null
	for label: Label in _zoom._sources_list.find_children("*", "Label", true, false):
		if label.text == "-2000":
			amount = label
	assert_object(amount).is_not_null()
	if amount == null:
		return
	assert_that(amount.get_theme_color("font_color")).is_equal(CardZoomOverlayUI.AMOUNT_BAD)
	_zoom.hide_zoom()
