class_name LessonDialogPlacement
extends RefCounted

## Where the step dialog sits (hunterdurbin/godzilla-sim-issue-tracker#152
## row 11 and its hunterdurbin/godzilla-sim-issue-tracker#157 amendment): a step names a preferred position (top,
## centre or bottom, horizontally centred); the dialog moves off the
## spotlights on desktop and mobile. Pure geometry, unit-tested
## (tests/unit/tutorial/test_lesson_dialog_placement.gd).

## Order tried after the preferred position: the screen edges before the
## middle of the board.
const FALLBACK_ORDER: Array[String] = [LessonStep.DIALOG_TOP, LessonStep.DIALOG_BOTTOM, LessonStep.DIALOG_CENTRE]


## The dialog's rect: the `preferred` position when it covers none of
## `avoid` (empty rects are ignored), else the first free one in
## FALLBACK_ORDER, else the one covering the least area. A dialog wider
## than the view is narrowed to fit inside `margin`.
static func place(preferred: String, dialog_size: Vector2, view: Rect2, avoid: Array[Rect2], margin: float) -> Rect2:
	var dialog := Vector2(minf(dialog_size.x, view.size.x - 2.0 * margin), dialog_size.y)
	var order: Array[String] = [preferred]
	for position_name in FALLBACK_ORDER:
		if position_name not in order:
			order.append(position_name)
	var best := Rect2()
	var best_cover := INF
	for position_name in order:
		var rect := rect_at(position_name, dialog, view, margin)
		var cover := _covered_area(rect, avoid)
		if cover <= 0.0:
			return rect
		if cover < best_cover:
			best_cover = cover
			best = rect
	return best


## The dialog's rect at a named position, horizontally centred.
static func rect_at(position_name: String, dialog: Vector2, view: Rect2, margin: float) -> Rect2:
	var x := view.position.x + (view.size.x - dialog.x) * 0.5
	var y := view.position.y + margin
	match position_name:
		LessonStep.DIALOG_CENTRE:
			y = view.position.y + (view.size.y - dialog.y) * 0.5
		LessonStep.DIALOG_BOTTOM:
			y = view.end.y - dialog.y - margin
	return Rect2(Vector2(x, y), dialog)


static func _covered_area(rect: Rect2, avoid: Array[Rect2]) -> float:
	var total := 0.0
	for light in avoid:
		if not light.has_area():
			continue
		var overlap := rect.intersection(light)
		total += overlap.get_area()
	return total
