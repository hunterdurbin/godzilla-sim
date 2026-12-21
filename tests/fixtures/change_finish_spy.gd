extends ChangeFinish

## A ChangeFinish (ADR 0013) that records each change handed to it
## ("settle:<KIND>" … "settled:<KIND>" around its finish) and each fold it
## closes ("close_fold") into `trace`, then finishes them as the real one
## does: what lies between the two markers is that settle's work. Preload it
## (`const FinishSpy := preload(...)`), `wire(handler)` it, set it as the
## operation's `change_finish` and `unwire()` it at teardown. Give it a
## `ReportSpy` dispatcher to see the reports it makes: set on the spy only,
## a report in the trace came through settle.

var trace: Array[String]


func _init(into: Array[String]) -> void:
	super()
	trace = into


func settle_all(changes: Array[Change]) -> Array[Change]:
	for change in changes:
		trace.append("settle:%s" % ChangeFinish.Kind.keys()[change.kind])
	var out := super(changes)
	for change in changes:
		trace.append("settled:%s" % ChangeFinish.Kind.keys()[change.kind])
	return out


func close_fold() -> void:
	trace.append("close_fold")
	super()


## The entry, play, Move, leave, destroy and strategy reports, in order.
class ReportSpy:
	extends TriggerDispatcher
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		trace = into

	func trigger_enter(player_id: int, card_data: Dictionary, from_effect: bool = false,
			through_evolution: bool = false, _by_play: bool = true) -> void:
		trace.append("report:enter(%d,%s,%s,%s)" % [player_id, card_data.get("id"), from_effect, through_evolution])

	func trigger_battle_card_played(player_id: int, card_data: Dictionary, zone_index: int,
			played_from_deck: bool = false) -> void:
		trace.append("report:battle_card_played(%d,%s,%d,%s)" % [player_id, card_data.get("id"), zone_index,
				played_from_deck])

	func trigger_monster_played(player_id: int, old_monster: Dictionary, new_monster: Dictionary,
			discard_snapshot: Array = []) -> void:
		trace.append("report:monster_played(%d,%s,%s,%d)" % [player_id, old_monster.get("id", ""),
				new_monster.get("id"), discard_snapshot.size()])

	func trigger_zone_changed(player_id: int, moved_card: Dictionary, from_zone: int, to_zone: int) -> void:
		trace.append("report:zone_changed(%d,%s,%d,%d)" % [player_id, moved_card.get("id"), from_zone, to_zone])

	func trigger_leave_play(player_id: int, leaving_card: Dictionary, zone_index: int) -> void:
		trace.append("report:leave_play(%d,%s,%d)" % [player_id, leaving_card.get("id"), zone_index])

	func trigger_on_destroy(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
		trace.append("report:on_destroy(%d,%s,%d)" % [player_id, destroyed_card.get("id"), zone_idx])

	func trigger_crush_and_revenge(player_id: int, card_data: Dictionary, crushed: bool) -> void:
		trace.append("report:crush_and_revenge(%d,%s,%s)" % [player_id, card_data.get("id"), crushed])

	func trigger_zone_card_destroyed(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
		trace.append("report:zone_card_destroyed(%d,%s,%d)" % [player_id, destroyed_card.get("id"), zone_idx])

	func trigger_strategy_discarded(player_id: int, strategy_card: Dictionary) -> void:
		trace.append("report:strategy_discarded(%d,%s)" % [player_id, strategy_card.get("id")])

	func trigger_strategy_area_left(player_id: int, strategy_card: Dictionary) -> void:
		trace.append("report:strategy_area_left(%d,%s)" % [player_id, strategy_card.get("id")])
