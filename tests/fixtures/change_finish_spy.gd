extends ChangeFinish

## A ChangeFinish (ADR 0013) that records each change handed to it
## ("settle:<KIND>" … "settled:<KIND>" around its finish) and each fold it
## closes ("close_fold") into `trace`, then finishes them as the real one
## does: what lies between the two markers is that settle's work. Preload it
## (`const FinishSpy := preload(...)`), `wire(handler)` it, set it as the
## operation's `change_finish` and `unwire()` it at teardown. Give it a
## `ReportSpy` dispatcher to see the reports it makes: set on the spy only,
## a report in the trace came through settle. A `CrushSpy` check timing
## traces its crush stage instead of running it. Both also serve a plain
## ChangeFinish (test_change_finish, test_rage_mover).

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


## Every change report the finish makes (the kind table's `trigger_*`), in
## order, made into `trace` instead of entering standby.
class ReportSpy:
	extends TriggerDispatcher
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		trace = into

	func trigger_when_invading(player_id: int, from_zone: int, to_zone: int) -> Array[EffectContext]:
		trace.append("report:when_invading(%d,%d,%d)" % [player_id, from_zone, to_zone])
		return [] as Array[EffectContext]

	func trigger_monster_advance(player_id: int, from_zone: int, to_zone: int) -> void:
		trace.append("report:monster_advance(%d,%d,%d)" % [player_id, from_zone, to_zone])

	func trigger_monster_reached_zone(player_id: int, zone: int) -> void:
		trace.append("report:monster_reached_zone(%d,%d)" % [player_id, zone])

	## by_play is not traced: the finish never passes it (always its default).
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

	func trigger_leave_play(player_id: int, leaving_card: Dictionary, zone_index: int) -> void:
		trace.append("report:leave_play(%d,%s,%d)" % [player_id, leaving_card.get("id"), zone_index])

	func trigger_on_destroy(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
		trace.append("report:on_destroy(%d,%s,%d)" % [player_id, destroyed_card.get("id"), zone_idx])

	func trigger_crush_and_revenge(player_id: int, card_data: Dictionary, crushed: bool) -> void:
		trace.append("report:crush_and_revenge(%d,%s,%s)" % [player_id, card_data.get("id"), crushed])

	func trigger_zone_card_destroyed(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
		trace.append("report:zone_card_destroyed(%d,%s,%d)" % [player_id, destroyed_card.get("id"), zone_idx])

	func trigger_zone_changed(player_id: int, moved_card: Dictionary, from_zone: int, to_zone: int) -> void:
		trace.append("report:zone_changed(%d,%s,%d,%d)" % [player_id, moved_card.get("id"), from_zone, to_zone])

	func trigger_strategy_discarded(player_id: int, strategy_card: Dictionary) -> void:
		trace.append("report:strategy_discarded(%d,%s)" % [player_id, strategy_card.get("id")])

	func trigger_strategy_area_left(player_id: int, strategy_card: Dictionary) -> void:
		trace.append("report:strategy_area_left(%d,%s)" % [player_id, strategy_card.get("id")])

	func trigger_hand_cards_discarded_batch(player_id: int, cards: Array, cause: CardMover.DiscardCause,
			cause_player_id: int) -> void:
		trace.append("report:hand_cards_discarded_batch(%d,%d,%d,%d)" % [player_id, cards.size(), cause,
				cause_player_id])

	func trigger_card_returned_from_discard(returning_player_id: int, card: Dictionary) -> void:
		trace.append("report:card_returned_from_discard(%d,%s)" % [returning_player_id, card.get("id")])

	func trigger_cards_drawn(player_id: int, count: int, source_card: Dictionary) -> void:
		trace.append("report:cards_drawn(%d,%d,%s)" % [player_id, count, source_card.get("id", "")])

	func trigger_rage_changed(player_id: int, old_rage: int, new_rage: int) -> void:
		trace.append("report:rage_changed(%d,%d,%d)" % [player_id, old_rage, new_rage])


## Records the crushes the finish asks for ("crush:<player id>", -1 for
## every player) and crushes nothing.
class CrushSpy:
	extends CheckTiming
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		trace = into

	func crush_now(player_id: int = -1) -> Dictionary[int, DestructionEngine.Outcome]:
		trace.append("crush:%d" % player_id)
		var none: Dictionary[int, DestructionEngine.Outcome] = {}
		return none
