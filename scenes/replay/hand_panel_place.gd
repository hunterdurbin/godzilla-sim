class_name HandPanelPlace
extends HandPlace

## The replay viewer's hand panel as a seat's hand flight place
## (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265; scripts/replay/README.md
## § Card flights in replays): the viewer's boards have no hand, so a
## seat's hand is its panel's card row.
##
## A flight leaving the hand takes off from the panel card the step before
## showed (`remember`, before the step rebuilds the row; hunterdurbin/godzilla-sim-issue-tracker#248);
## one landing in it lands as the row's card of its id. The row is rebuilt
## before the step's flights are queued, so nothing is claimed late. A card
## the panel did not show lands with no flight (the panel gives no bounds).

## The panel's card row.
var grid: HBoxContainer
## Whether the panel's seat is the replay's viewer's
## (`ReplayViewer.REPLAY_VIEWER_SEAT`; `is_viewers_side`).
var viewers_side: bool
## Where each card the row showed the step before stood, by id; taken by
## the flights leaving the hand.
var _shown: Dictionary[String, FlightPose] = {}


func _init(row: HBoxContainer, on_viewers_side: bool) -> void:
	grid = row
	viewers_side = on_viewers_side


func is_viewers_side() -> bool:
	return viewers_side


## Note where every card the row shows now stands: the step about to render
## flies its hand's departures from there.
func remember() -> void:
	_shown.clear()
	for child in grid.get_children():
		var card := child as Control
		if card and not card.is_queued_for_deletion() and card.is_visible_in_tree() and "card_data" in card:
			_shown[_id_of(card)] = FlightPose.of_card(card)


## Forget the row noted by `remember` (a render that plays no flights).
func forget() -> void:
	_shown.clear()


func _find_departures(card_ids: Array) -> Array[FlightPose]:
	var out: Array[FlightPose] = []
	for raw_id: Variant in card_ids:
		var id := str(raw_id)
		out.append(_shown[id] if _shown.has(id) else FlightPose.new())
		_shown.erase(id)
	return out


func _find_arrival(card_id: String) -> Control:
	for child in grid.get_children():
		var card := child as Control
		if card and not card.is_queued_for_deletion() and "card_data" in card and _id_of(card) == card_id:
			return card
	return null
