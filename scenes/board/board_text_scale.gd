class_name BoardTextScale
extends RefCounted
## A board label's font size from the size its playmat is drawn at
## (hunterdurbin/godzilla-sim-issue-tracker#337, decisions Q171/Q172): text
## scales with its board, so a big board's labels grow and a mini board's
## shrink, in step with the zones around them. PlayerBoard applies it on
## every resize (`PlayerBoard.text_scale`); this is the pure arithmetic.
##
## Sizes are canvas units (the 1280×720 base the window stretches from), so
## a 1920×1080 window draws the same layout ×1.5 and a 1280×800 one the same
## layout letterboxed.

## The drawn playmat height (canvas units) at which every label is its base
## size: a Head-to-head board at the 1280×720 base (640 wide, so
## 640 / PlayerBoard.VISIBLE_ASPECT ≈ 295 tall), the size the scene's font
## sizes were tuned at. Your own board at an All Together table draws the
## same 640 wide, so it keeps today's sizes too.
const REFERENCE_HEIGHT := 295.0
## The smallest size a label is drawn at (Q172): a number never goes under
## it, and a secondary title ("Rage Zone", "CP:", "Threat:") that would
## hides instead.
const FLOOR := 9


## The drawn height over the reference: a label's size is its base × this.
static func ratio(drawn_height: float) -> float:
	return maxf(drawn_height, 0.0) / REFERENCE_HEIGHT


## `base` at `drawn_height`, rounded, never under FLOOR: the size of a
## label that always shows (a number, a zone label, a badge).
static func px(base: int, drawn_height: float) -> int:
	return maxi(FLOOR, _scaled(base, drawn_height))


## Whether a secondary title of size `base` shows at `drawn_height`: only
## when its scaled size reaches FLOOR (it is then drawn at `px`).
static func secondary_shown(base: int, drawn_height: float) -> bool:
	return _scaled(base, drawn_height) >= FLOOR


static func _scaled(base: int, drawn_height: float) -> int:
	return roundi(base * ratio(drawn_height))
