extends RefCounted
## The plays the engine cancelled in one main phase, so the bot does not offer
## them again (hunterdurbin/godzilla-sim-issue-tracker#334). A play is
## (action, card, zone). The card is its base id, not its instance id: copies
## share a cost, so a second copy would cancel the same way. A turn has one
## main phase, so a lookup for another turn starts empty.

var _turn: int = -1
var _zones_by_play: Dictionary = {}  # "action|base id" -> {zone: true}


func add(turn: int, action: CardEnums.ActionType, card_id: String, zone: int) -> void:
	if turn != _turn:
		_turn = turn
		_zones_by_play.clear()
	_zones_by_play.get_or_add(_key(action, card_id), {})[zone] = true


func has(turn: int, action: CardEnums.ActionType, card_id: String, zone: int) -> bool:
	return has_any_zone(turn, action, card_id) and _zones_by_play[_key(action, card_id)].has(zone)


func has_any_zone(turn: int, action: CardEnums.ActionType, card_id: String) -> bool:
	return turn == _turn and _zones_by_play.has(_key(action, card_id))


func _key(action: CardEnums.ActionType, card_id: String) -> String:
	return "%d|%s" % [action, card_id]
