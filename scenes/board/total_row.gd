extends Control
## A board total's row or its value (PlayerBoard.tscn's ThreatRow and
## ThreatLabel): hovering it opens the total's breakdown
## (TotalBreakdownBadges). On a small board it is drawn over the strategy
## slots beside it (PlayerBoard._fit_totals); there the pointer is the card's
## under it (hunterdurbin/godzilla-sim-issue-tracker#438).

## Global point -> whether what lies under the text takes the pointer there.
var yields_at: Callable


func _has_point(point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).has_point(point) \
			and not (yields_at.is_valid() and yields_at.call(get_global_transform() * point))
