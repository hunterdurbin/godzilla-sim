extends GdUnitTestSuite

## The lines from the labels to the fields of a lesson's enlarged card
## (hunterdurbin/godzilla-sim-issue-tracker#458): drawn over the card and
## under the labels, each ending in a mark on its CardAnatomy anchor, clear of
## every printed word and number, of each other and of the other labels.

const VIEW := Vector2(1280, 720)
## The shown card's height: the most there is at VIEW, and a little less than
## the least a lesson shows (the longest step text above the card, Lesson 13).
const CARD_HEIGHTS: Array[float] = [446.4, 400.0]
## A card's foot sits this far above the screen's (LessonLayer._layout_dialog).
const FOOT := 22.0
const LESSON_DIR := "res://assets/tutorial/lessons"

## What is printed on a card, per frame, read off the ESD art in pixels of a
## PRINT_SIZE card: the widest and tallest case among the lessons' cards. A
## name in brackets is no callout.
const PRINT_SIZE := {
	CardEnums.CardType.MONSTER: Vector2(640, 893),
	CardEnums.CardType.BATTLE: Vector2(640, 893),
	CardEnums.CardType.STRATEGY: Vector2(960, 688),
}
const PRINTED := {
	CardEnums.CardType.MONSTER: [
		["rank", Rect2(30, 35, 62, 47)],
		["type", Rect2(540, 20, 70, 38)],
		["name", Rect2(186, 28, 254, 32)],
		["text", Rect2(50, 676, 542, 106)],
		["trait", Rect2(150, 836, 200, 18)],
		["threat_level", Rect2(525, 805, 70, 21)],
		["threat_level", Rect2(485, 838, 141, 35)],
		["invasion_icon", Rect2(45, 800, 12, 14)], # the claw's three upper tips, then its palm
		["invasion_icon", Rect2(66, 808, 9, 14)],
		["invasion_icon", Rect2(35, 822, 38, 50)],
		["(card number)", Rect2(87, 862, 95, 14)],
		["(film)", Rect2(609, 81, 14, 195)],
	],
	CardEnums.CardType.BATTLE: [
		["rank", Rect2(36, 35, 44, 47)],
		["type", Rect2(543, 20, 67, 38)],
		["name", Rect2(107, 798, 372, 24)],
		["text", Rect2(50, 545, 542, 219)],
		["trait", Rect2(150, 836, 292, 18)],
		["counter_power", Rect2(516, 805, 94, 19)],
		["counter_power", Rect2(490, 838, 136, 35)],
		["invasion_icon", Rect2(45, 800, 12, 14)], # the claw's three upper tips, then its palm
		["invasion_icon", Rect2(66, 808, 9, 14)],
		["invasion_icon", Rect2(35, 822, 38, 50)],
		["(card number)", Rect2(87, 862, 95, 14)],
		["(film)", Rect2(609, 66, 14, 195)],
	],
	CardEnums.CardType.STRATEGY: [
		["rank", Rect2(44, 600, 38, 50)],
		["type", Rect2(834, 16, 94, 46)],
		["name", Rect2(230, 612, 472, 34)],
		["text", Rect2(62, 492, 838, 86)],
		["invasion_icon", Rect2(863, 608, 76, 58)],
		["(card number)", Rect2(98, 658, 97, 14)],
		["(film)", Rect2(927, 68, 14, 180)],
	],
}
## One card of each frame.
const FRAME_CARDS := {
	CardEnums.CardType.MONSTER: "ESD02-001",
	CardEnums.CardType.BATTLE: "ESD02-009",
	CardEnums.CardType.STRATEGY: "ESD01-016",
}


func _view(card_id: String, callouts: Array[String], height: float = CARD_HEIGHTS[0]) -> CardCalloutView:
	var view: CardCalloutView = auto_free(CardCalloutView.new())
	view.size = VIEW
	add_child(view)
	view.show_card(card_id, callouts)
	view.layout(_card_rect(view, height))
	return view


func _card_rect(view: CardCalloutView, height: float) -> Rect2:
	var shown := view.shown_size(height)
	return Rect2(Vector2((VIEW.x - shown.x) * 0.5, VIEW.y - FOOT - shown.y), shown)


func _card_type(card_id: String) -> int:
	return int(CardData.get_card_by_id(card_id)["card_type"])


## Every callout list the shipped lessons show, as [card id, callouts], and
## every callout of each frame.
func _shown_cards() -> Array[Array]:
	var out: Array[Array] = []
	for file in DirAccess.get_files_at(LESSON_DIR):
		if file.get_extension() != "json":
			continue
		var lesson: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LESSON_DIR.path_join(file)))
		for step: Dictionary in lesson["steps"]:
			if step.has("card"):
				var callouts: Array[String] = []
				callouts.assign(step["card"]["callouts"])
				out.append([step["card"]["card"], callouts])
	assert_int(out.size()).is_greater(20)
	for card_type: int in FRAME_CARDS:
		var every: Array[String] = []
		every.assign((CardAnatomy.FRAMES[card_type] as Dictionary).keys())
		out.append([FRAME_CARDS[card_type], every])
	return out


## Whether `point` lies in `rect` or nearer to it than `distance`.
func _near(point: Vector2, rect: Rect2, distance: float) -> bool:
	return point.distance_to(point.clamp(rect.position, rect.end)) < distance


## Whether the line through `points`, `half_width` thick on each side, touches `rect`.
func _touches(points: PackedVector2Array, rect: Rect2, half_width: float) -> bool:
	for i in range(points.size() - 1):
		var steps := ceili(points[i].distance_to(points[i + 1]))
		for s in range(steps + 1):
			if _near(points[i].lerp(points[i + 1], float(s) / maxi(steps, 1)), rect, half_width):
				return true
	return false


func test_lines_are_drawn_over_the_card_and_under_the_labels() -> void:
	var view := _view("ESD02-001", ["type", "rank", "trait"])
	var lines := view.lines
	assert_object(lines.get_parent()).is_same(view)
	assert_int(lines.z_index).is_equal(0)
	var labels := 0
	for child: CanvasItem in view.get_children():
		assert_int(child.z_index).is_equal(0) # so the tree order is the draw order
		if child is Label:
			labels += 1
			assert_int(child.get_index()).is_greater(lines.get_index())
		elif child != lines:
			assert_int(child.get_index()).is_less(lines.get_index()) # the card
	assert_int(labels).is_equal(3)


func test_each_mark_lies_on_its_anchor() -> void:
	for shown in _shown_cards():
		var view := _view(shown[0], shown[1])
		var rect := _card_rect(view, CARD_HEIGHTS[0])
		var paths := view.paths()
		assert_int(paths.size()).is_equal((shown[1] as Array).size())
		for callout_name: String in shown[1]:
			var anchor: Vector2 = CardAnatomy.callout(_card_type(shown[0]), callout_name)["anchor"]
			var path: PackedVector2Array = paths[callout_name]
			assert_vector(path[-1]).is_equal_approx(rect.position + rect.size * anchor, Vector2(0.1, 0.1))


func test_lines_and_marks_cover_nothing_printed() -> void:
	for height in CARD_HEIGHTS:
		for shown in _shown_cards():
			var view := _view(shown[0], shown[1], height)
			var rect := _card_rect(view, height)
			var card_type := _card_type(shown[0])
			var scale := rect.size / (PRINT_SIZE[card_type] as Vector2)
			var paths := view.paths()
			for callout_name: String in paths:
				var path: PackedVector2Array = paths[callout_name]
				for printed: Array in PRINTED[card_type]:
					var area: Rect2 = printed[1]
					var on_screen := Rect2(rect.position + area.position * scale, area.size * scale)
					var where := "%s, height %d: '%s' over %s" % [shown[0], height, callout_name, printed[0]]
					assert_bool(_touches(path, on_screen, CardCalloutView.LINE_OUTLINE_WIDTH * 0.5)) \
							.override_failure_message("line of " + where).is_false()
					assert_bool(_near(path[-1], on_screen, CardCalloutView.MARK_OUTLINE_RADIUS)) \
							.override_failure_message("mark of " + where).is_false()


func test_lines_cross_no_other_line_or_label() -> void:
	for height in CARD_HEIGHTS:
		for shown in _shown_cards():
			var view := _view(shown[0], shown[1], height)
			var paths := view.paths()
			for a: String in paths:
				for b: String in paths:
					if a == b:
						continue
					var where := "%s, height %d: '%s' and '%s'" % [shown[0], height, a, b]
					assert_bool(_cross(paths[a], paths[b])).override_failure_message(where).is_false()
					assert_bool(_touches(paths[a], view.label_rect(b), 2.0)) \
							.override_failure_message("label, " + where).is_false()


func _cross(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for i in range(a.size() - 1):
		for j in range(b.size() - 1):
			if Geometry2D.segment_intersects_segment(a[i], a[i + 1], b[j], b[j + 1]) != null:
				return true
	return false


func test_the_labels_stay_on_the_screen() -> void:
	for height in CARD_HEIGHTS:
		for shown in _shown_cards():
			var view := _view(shown[0], shown[1], height)
			for callout_name: String in view.paths():
				assert_bool(Rect2(Vector2.ZERO, VIEW).encloses(view.label_rect(callout_name))) \
						.override_failure_message("%s: '%s'" % [shown[0], callout_name]).is_true()


func test_clear_leaves_no_child_and_the_next_card_draws_its_own_lines() -> void:
	var view := _view("ESD02-001", ["type", "trait"])
	view.clear()
	assert_int(view.get_child_count()).is_equal(0)
	assert_bool(view.paths().is_empty()).is_true()
	assert_bool(view.has_card()).is_false()
	view.show_card("ESD01-016", ["rank"])
	view.layout(_card_rect(view, CARD_HEIGHTS[0]))
	assert_array(view.paths().keys()).is_equal(["rank"])
	assert_object(view.lines.get_parent()).is_same(view)
