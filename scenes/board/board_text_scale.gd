class_name BoardTextScale
extends RefCounted
## A board label's font size from the size its playmat is drawn at
## (hunterdurbin/godzilla-sim-issue-tracker#337, decisions Q171, Q186-b):
## text scales with its board, so a big board's labels grow in step with the
## zones around them, down to a readable floor on a mini board; a title
## too wide for its place there switches to its short form. PlayerBoard
## applies it on every resize (`PlayerBoard.text_scale`); this is the pure
## arithmetic.
##
## Sizes are canvas units (the 1280×720 base the window stretches from), so
## a 1920×1080 window draws the same layout ×1.5 and a 1280×800 one the same
## layout letterboxed.

## The drawn playmat height (canvas units) at which every label is its base
## size: a Head-to-head board at the 1280×720 base (640 wide, so
## 640 / PlayerBoard.VISIBLE_ASPECT ≈ 295 tall), the size the scene's font
## sizes were tuned at. Your own board at an All Together table draws the
## same 640 wide, so it keeps today's sizes too. Exactly that board's
## height (1728:1008 playmat, 0.79 of it drawn), so a Head-to-head ratio is 1.
const REFERENCE_HEIGHT := 640.0 * 1008.0 * 0.79 / 1728.0
## How far under the reference a board still counts as at it (float error).
const AT_REFERENCE := 0.999
## The smallest size a label is drawn at (Q186-b: readable on a mini
## board, so a mini board's text is larger for its zones than a big
## board's). A label whose base is smaller (the empty-discard placeholder,
## 9) keeps it on a board drawn at least the reference height, so
## Head-to-head draws exactly as tuned; on a smaller board it too is drawn
## at the floor (or hides, as a title that does not fit). A CP or Threat
## value goes under it only where the board has no room for it at the floor
## (`PlayerBoard._fit_totals`).
const FLOOR := 12

## `title_choice` answers.
enum Title { FULL, SHORT, NONE }


## The drawn height over the reference: a label's size is its base × this.
static func ratio(drawn_height: float) -> float:
	return maxf(drawn_height, 0.0) / REFERENCE_HEIGHT


## `base` at `drawn_height`, rounded, never under FLOOR (a base under the
## floor: under itself at or above the reference): every board label's size.
static func px(base: int, drawn_height: float) -> int:
	var r := ratio(drawn_height)
	var lowest := FLOOR if r < AT_REFERENCE else mini(FLOOR, base)
	return maxi(lowest, roundi(base * r))


## Which form of a title fits `available` px: the full one when it fits,
## else the short one (`short_width` < 0: the title has none), else none
## when `keep_short` is false (a title the board can do without); with
## `keep_short` the short form shows even when too wide, so the number
## beside it still says what it is.
static func title_choice(full_width: float, short_width: float, available: float,
		keep_short: bool = false) -> Title:
	if full_width <= available:
		return Title.FULL
	if short_width >= 0.0 and (short_width <= available or keep_short):
		return Title.SHORT
	return Title.NONE


## The largest font size from `max_size` down to `min_size` at which
## `label`'s text fits `available` px (`min_size` when none does).
static func fitting_font_size(label: Label, available: float, max_size: int, min_size: int) -> int:
	var fs := max_size
	while fs > min_size and text_width(label, fs) > available:
		fs -= 1
	return fs


## `label`'s text's width at `size_px`, without its outline.
static func text_width(label: Label, size_px: int) -> float:
	return label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
