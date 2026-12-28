extends GdUnitTestSuite

## HoverPreview: the card fitted into the area its screen gives, an upright
## card centred, a strategy card on its side
## (hunterdurbin/godzilla-sim-issue-tracker#366).

const AREA := Rect2(100, 50, 300, 400)
const BATTLE := "ESD01-008"
const STRATEGY := "EBP05-058"

var _preview: HoverPreview


func before_test() -> void:
	_preview = auto_free(HoverPreview.new())
	_preview.area = func(_sideways: bool) -> Rect2: return AREA
	add_child(_preview)


## The card as drawn, in the preview's parent's coordinates.
func _drawn() -> Rect2:
	return _preview.get_transform() * (_preview.card.get_transform() * Rect2(Vector2.ZERO, _preview.card.size))


func _show(id: String) -> void:
	_preview.show_card(CardData.get_card_by_id(id))


func test_an_upright_card_is_centred_in_its_area() -> void:
	assert_bool(_preview.visible).is_false()
	_show(BATTLE)
	assert_bool(_preview.visible).is_true()
	assert_vector(_drawn().size).is_equal_approx(Vector2(400.0 * 5 / 7, 400), Vector2.ONE * 0.01)
	assert_vector(_drawn().get_center()).is_equal_approx(AREA.get_center(), Vector2.ONE * 0.01)


func test_a_strategy_card_lies_on_its_side() -> void:
	_show(STRATEGY)
	assert_vector(_drawn().size).is_equal_approx(Vector2(300, 300.0 * 5 / 7), Vector2.ONE * 0.01)
	assert_vector(_drawn().get_center()).is_equal_approx(AREA.get_center(), Vector2.ONE * 0.01)


func test_a_sideways_card_can_sit_against_the_right_edge() -> void:
	_preview.sideways_flush_right = true
	_preview.area = func(_sideways: bool) -> Rect2: return Rect2(0, 0, 500, 200)
	_show(STRATEGY)
	assert_vector(_drawn().size).is_equal_approx(Vector2(280, 200), Vector2.ONE * 0.01)
	assert_float(_drawn().end.x).is_equal_approx(500.0, 0.01)


func test_the_area_is_asked_again_for_every_card() -> void:
	_show(BATTLE)
	_preview.area = func(_sideways: bool) -> Rect2: return Rect2(0, 0, 200, 280)
	_show(BATTLE)
	assert_vector(_drawn().size).is_equal_approx(Vector2(200, 280), Vector2.ONE * 0.01)


func test_it_never_takes_the_mouse() -> void:
	_show(BATTLE)
	assert_int(_preview.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	for node: Control in _preview.find_children("*", "Control", true, false):
		assert_int(node.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)


func test_empty_data_shows_nothing() -> void:
	_preview.show_card({})
	assert_bool(_preview.visible).is_false()
