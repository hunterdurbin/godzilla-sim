class_name ChangeFinish
extends EffectModule

## The change finish (ADR 0013, hunterdurbin/godzilla-sim-issue-tracker#261):
## the one end of every zone-changing operation. The operation writes the
## change (PlayerState), builds one **Change** record through its kind's
## factory and hands it to `settle`, which runs the rest in a fixed order:
##
##   write (the operation, before settle) → log → card flight → GameEvents
##   signal → report → crush
##
## One exception inside settle: a kind with `ends_fold` (a teleport) closes
## its held log fold after the report and before the crush (`close_fold`),
## so its log entry follows its report. That keeps today's teleport order:
## the move's entry ends (CauseScope.end_move) before the crush (crush_now).
## Two more sit in EnterZone, which logs before its write (ADR 0013): Evolve's
## line, and an effect play's line before the Overload it nests.
##
## Log and flight come before the crush, so a crush's own lines and flights
## follow the change that caused it; the report comes before the crush, so
## the change's own abilities see the zone before it (ADR 0005: the crush
## still never runs on the PlayerState write signal).
##
## The **kind table** (`kinds`, one `KindRow` per kind) decides, per kind,
## which report runs (the TriggerDispatcher `trigger_*` it calls), which
## signal fires, whether the kind crushes and whom (`Crush`), and whether
## its log line folds and it flies the monster stack (a monster step). LEAVE
## and DESTROY never crush: a crush destroys through them, so a crush never
## recurses. What a single change decides beyond its kind is a field on the
## record (a step past zone 8, `Change.past_zone_8`), never a kind test here.
## The announce stage (log, flight, signal) is the ordered `_announce` list
## inside this module, not a public registry: each concern has one consumer
## today. It becomes public when a second one exists (engine sound cues, an
## All Together observer feed).
##
## `settle` opens no cause or effect-controller scope: it runs inside the
## operation's (ADR 0007, ADR 0008) and reads the effect controller itself
## (a discard's cause, a draw's source card). It never awaits and never
## prompts (ADR 0012: the engine never waits for presentation). Report and
## crush results come back on the record (`Change.invading`,
## `Change.crush_outcomes`).
##
## A change that shuffled a deck logs the shuffle, `deck_shuffled`, a line of
## its own (hunterdurbin/godzilla-sim-issue-tracker#428): under the change's
## own line when it has one, else beside what the open scope logged. The one
## exception is a deck search that took a card. It shuffles before the card
## is put anywhere, and the log tells the search's result first, so its line
## waits (`_waiting_shuffle`) for the end of the settle that put the card
## somewhere (under an Evolution's line, else beside the card's). A refused
## play that puts the card back (`found_card_returned`), the next shuffle, or
## the end of the ability (`log_waiting_shuffle`) ends the wait too. The deck's
## shuffle flight never waits.
##
## A monster step's log line is not emitted by settle: the cause scope holds
## it and folds the steps of one move into one `monster_moved` entry
## (CauseScope.hold_move); the operation ends the move with `close_fold`,
## except a kind that is a whole move by itself (`KindRow.ends_fold`: a
## teleport), whose fold settle closes before its crush.

## What changed. One factory per kind builds its Change (`Change.<kind>`).
enum Kind {
	ADVANCE_STEP,  ## one zone of a monster's advance (MonsterMover)
	RETREAT_STEP,  ## one zone of a monster's retreat (MonsterMover)
	TELEPORT,  ## a monster straight to a zone; a counter retreat (MonsterMover)
	ENTER,  ## a battle card enters a zone (EnterZone)
	MONSTER_PLAY,  ## a monster card becomes the invading monster (EnterZone.play_monster)
	STRATEGY_PLAY,  ## a strategy card is played into a strategy zone (EnterZone.play_strategy)
	LEAVE,  ## a battle card leaves a zone, the cards under it with it (LeaveZone)
	DESTROY,  ## a battle card was <Destroy>ed: effect, Crush or Overload (DestructionEngine)
	ZONE_MOVE,  ## a Move: a stack to another zone, or a card under another zone's card
	SWAP,  ## two zone stacks swapped
	PLACE_UNDER,  ## cards put under a zone card or the monster from off the field
	PLACE_UNDER_STRATEGY,  ## a zone's stack put under a strategy card (LeaveZone.place_under_strategy)
	STRATEGY_LEFT,  ## a strategy card left the strategy card area
	HAND_DISCARD,  ## cards discarded from a hand (CardMover.discard_from_hand)
	PILE,  ## hand / deck / discard pile traffic
	DECK_PUT,  ## cards put on a deck, or shuffled into it
	DRAW,  ## cards drawn
	REVEAL,  ## cards revealed where they are (5.10.1)
	ACTIVATION,  ## a resolving ability's card shown where it sits (CheckTiming.open_ability_entry)
	RAGE,  ## a monster's Rage changed (RageMover)
}

## Whom a kind's crush (CheckTiming.crush_now) covers.
enum Crush {
	NONE,  ## no crush: the kind cannot put a battle card in a monster's zone, or is a crush's own
	MOVER,  ## the change's player (crush_now(player_id))
	EVERY_PLAYER,  ## every player, turn player first (crush_now(); a monster step)
}

## A Change (scripts/effects/change.gd): the one record crossing the seam.
const Change := preload("res://scripts/effects/change.gd")


## One kind's row of the kind table. The report and signal are Callables of
## this module (a null Callable: none), so a renamed stage fails at parse.
class KindRow:
	extends RefCounted
	## The report (a `_report_*`): the TriggerDispatcher `trigger_*` it runs.
	var report: Callable
	## The GameEvents signal (a `_signal_*`).
	var emits: Callable
	## Whom its crush covers.
	var crush: Crush = Crush.NONE
	## Its log line is a monster step the cause scope folds into one
	## `monster_moved` entry (CauseScope.hold_move; `close_fold` ends it).
	var folds_log: bool = false
	## It flies the monster's whole stack (3.3.2), read at settle, in place
	## of the change's own legs.
	var flies_monster_stack: bool = false
	## It is a whole monster move by itself (a teleport): settle closes the
	## fold (`close_fold`) before the crush, so the move's one entry comes
	## before the crush's flights and lines. A step's operation closes the
	## fold itself, after its last step.
	var ends_fold: bool = false


## Pushed by `settle_all` when an `ends_fold` change shares its settle with
## another `folds_log` change (it settles nothing then).
const MIXED_FOLD_ERROR := ("ChangeFinish.settle_all: an ends_fold change (a teleport) must settle without any "
		+ "other folds_log change: the log scope holds one move, so its fold would close the other's early")


## The kind table: per kind, its report, its signal, its crush and how it is
## announced (`KindRow`). Built once per module (`_build_kinds`).
var kinds: Dictionary[Kind, KindRow] = {}


func _init() -> void:
	kinds = _build_kinds()
	_announce = [_announce_log, _announce_flight, _announce_signal]


func _build_kinds() -> Dictionary[Kind, KindRow]:
	var none := Callable()
	var table: Dictionary[Kind, KindRow] = {
		Kind.ADVANCE_STEP: _monster_row(_report_advance_step, _signal_monster_advanced, Crush.EVERY_PLAYER),
		Kind.RETREAT_STEP: _monster_row(none, _signal_monster_advanced, Crush.EVERY_PLAYER),
		Kind.TELEPORT: _ends_fold(_monster_row(_report_teleport, _signal_monster_advanced, Crush.MOVER)),
		Kind.ENTER: _row(_report_enter, _signal_battle_card_played, Crush.MOVER),
		Kind.MONSTER_PLAY: _row(_report_monster_play, _signal_monster_played, Crush.NONE),
		Kind.STRATEGY_PLAY: _row(_report_enter, _signal_strategy_card_played, Crush.NONE),
		Kind.LEAVE: _row(_report_leave, none, Crush.NONE),
		Kind.DESTROY: _row(_report_destroy, _signal_destroyed, Crush.NONE),
		Kind.ZONE_MOVE: _row(_report_zone_moves, none, Crush.MOVER),
		Kind.SWAP: _row(_report_zone_moves, none, Crush.MOVER),
		Kind.PLACE_UNDER: _row(none, none, Crush.MOVER),
		Kind.PLACE_UNDER_STRATEGY: _row(none, none, Crush.NONE),
		Kind.STRATEGY_LEFT: _row(_report_strategy_left, none, Crush.MOVER),
		Kind.HAND_DISCARD: _row(_report_hand_discard, _signal_cards_discarded, Crush.NONE),
		Kind.PILE: _row(_report_pile, none, Crush.NONE),
		Kind.DECK_PUT: _row(none, none, Crush.NONE),
		Kind.DRAW: _row(_report_draw, _signal_cards_drawn, Crush.NONE),
		Kind.REVEAL: _row(none, none, Crush.NONE),
		Kind.ACTIVATION: _row(none, none, Crush.NONE),
		Kind.RAGE: _row(_report_rage, _signal_rage_gained_on_increase, Crush.NONE),
	}
	return table


static func _row(report: Callable, emits: Callable, crush: Crush) -> KindRow:
	var row := KindRow.new()
	row.report = report
	row.emits = emits
	row.crush = crush
	return row


## A monster step's row: its log line folds and it flies the monster stack.
static func _monster_row(report: Callable, emits: Callable, crush: Crush) -> KindRow:
	var row := _row(report, emits, crush)
	row.folds_log = true
	row.flies_monster_stack = true
	return row


## `row`, a whole move by itself: settle closes its fold before the crush.
static func _ends_fold(row: KindRow) -> KindRow:
	row.ends_fold = true
	return row


## A deck search's shuffle whose line waits for the card found (null: none),
## and the cause scope it was made in.
var _waiting_shuffle: Change = null
var _waiting_scope: int = -1
## Settles running: a crush settles inside the change that caused it.
var _depth: int = 0


## The announce stage, in order: each runs over every change of a settle.
var _announce: Array[Callable] = []


# --- The interface ---


func settle(change: Change) -> Change:
	## Finish one change: settle_all of it alone. Returns it, with its
	## report and crush results.
	var one: Array[Change] = [change]
	return settle_all(one)[0]


func settle_all(changes: Array[Change]) -> Array[Change]:
	## Finish the changes of one operation together: every change's log
	## lines, then their flights as one group, then their signals, then
	## their reports (one standby batch), then one crush covering every
	## change's (`_crush`) — the fold closed first when a change's kind
	## `ends_fold`. Returns `changes`, each with its report results and its
	## share of the crush's (`_outcomes_for`). An `ends_fold` change shares
	## its settle with no other `folds_log` change: the log scope holds one
	## move, so its closing would end the other's held move too early. Such a
	## batch pushes MIXED_FOLD_ERROR and settles nothing.
	if changes.is_empty():
		return changes
	if _mixes_folds(changes):
		push_error(MIXED_FOLD_ERROR)
		return changes
	_depth += 1
	for stage in _announce:
		stage.call(changes)
	for change in changes:
		var report: Callable = kinds[change.kind].report
		if not report.is_null():
			report.call(change)
	if changes.any(func(change: Change) -> bool: return kinds[change.kind].ends_fold):
		close_fold()
	var crushed := _crush(changes)
	for change in changes:
		change.crush_outcomes = _outcomes_for(change, crushed)
	_depth -= 1
	if _depth == 0 and _found_card_is_down():
		var evolved := changes.any(func(change: Change) -> bool: return change.through_evolution)
		_log_waiting_shuffle(evolved)
	return changes


func _mixes_folds(changes: Array[Change]) -> bool:
	## An `ends_fold` change batched with another change whose log folds.
	var folding := changes.filter(func(change: Change) -> bool: return kinds[change.kind].folds_log)
	return folding.size() > 1 and folding.any(
			func(change: Change) -> bool: return kinds[change.kind].ends_fold)


func close_fold() -> void:
	## End the monster move whose steps the log folds: emit its one held
	## `monster_moved` entry (CauseScope.end_move). Nothing is held, nothing
	## is emitted.
	h.log_scope.end_move()


func found_card_returned() -> void:
	## A play of the card a deck search took was refused and the card is back
	## in the deck, which settles nothing: log the search's shuffle now, if it
	## waited for that card.
	if _found_card_is_down():
		_log_waiting_shuffle(false)


func _found_card_is_down() -> bool:
	## A shuffle waits, and the card it waited for is in an area again.
	return _waiting_shuffle != null and not h.mover.is_taken(_waiting_shuffle.found_id)


func log_waiting_shuffle(scope: int) -> void:
	## The ability `scope` (its entry's eid) finished resolving: log its deck
	## search's shuffle now if it still waits (the card found was put nowhere).
	if _waiting_shuffle != null and _waiting_scope == scope:
		_log_waiting_shuffle(false)


func _log_waiting_shuffle(under_last_entry: bool) -> void:
	if _waiting_shuffle == null:
		return
	var player_id := _waiting_shuffle.player_id
	_waiting_shuffle = null
	h.log_scope.log_aside(GameLog.deck_shuffled(player_id), under_last_entry)


func _log_shuffle(change: Change) -> void:
	if not change.found_id.is_empty() and h.mover.is_taken(change.found_id):
		_waiting_shuffle = change
		_waiting_scope = h.log_scope.current_cause()
		return
	h.log_scope.log_aside(GameLog.deck_shuffled(change.player_id), not change.log_tokens.is_empty())


# --- The announce stage ---


func _announce_log(changes: Array[Change]) -> void:
	for change in changes:
		if change.shuffled:
			_log_waiting_shuffle(false) # an earlier search's comes first
		var folds: bool = kinds[change.kind].folds_log
		for token in change.log_tokens:
			if folds:
				h.log_scope.hold_move(token.duplicate())
			else:
				h.log_message.emit(token.duplicate())
		if change.shuffled:
			_log_shuffle(change)


func _announce_flight(changes: Array[Change]) -> void:
	## Every leg of every change in one group (CardFlight) — a change the
	## caller gave a group flies in that one instead — then each shuffle in
	## its own.
	var settle_group: int = -1
	for change in changes:
		for leg in _legs_of(change):
			if leg.cards.is_empty() or events == null:
				continue
			var group: int = change.flight_group
			if group < 0:
				if settle_group < 0:
					settle_group = CardFlight.new_group(events)
				group = settle_group
			if leg.leaving:
				CardFlight.fly_leaving(events, leg.cards, leg.from, leg.to, leg.cause, group)
			else:
				CardFlight.emit(events, leg.cards, leg.from, leg.to, leg.cause, group, leg.revealed, leg.by_play)
	for change in changes:
		if change.shuffled:
			CardFlight.emit_deck_shuffle(events, change.player_id)


func _legs_of(change: Change) -> Array[Change.Leg]:
	## A kind that flies the monster stack flies its whole stack (3.3.2),
	## read now; past zone 8 into the zone 8 it invaded, the previous
	## player's (5.13.1.1.2; AT-3.1.2).
	if not kinds[change.kind].flies_monster_stack:
		return change.legs
	var dest := change.to
	if change.past_zone_8:
		dest = LogPlace.location(game_state.previous_player(change.player_id), LogPlace.AREA_ZONE, 7)
	var legs: Array[Change.Leg] = [change.monster_stack_leg(
			LogPlace.monster_stack(game_state.players[change.player_id]), dest)]
	return legs


func _announce_signal(changes: Array[Change]) -> void:
	for change in changes:
		var emits: Callable = kinds[change.kind].emits
		if not emits.is_null():
			emits.call(change)


func _signal_monster_advanced(change: Change) -> void:
	if events:
		events.monster_advanced.emit(change.player_id, change.from_zone, change.to_zone)


func _signal_battle_card_played(change: Change) -> void:
	## The Play action's only (an effect play is no battle_card_played).
	if events and not change.by_effect:
		events.battle_card_played.emit(change.player_id, change.card, change.zone)


func _signal_monster_played(change: Change) -> void:
	if events:
		events.monster_played.emit(change.player_id, change.old_monster, change.card)


func _signal_strategy_card_played(change: Change) -> void:
	if events:
		events.strategy_card_played.emit(change.player_id, change.card, change.zone)


func _signal_destroyed(change: Change) -> void:
	## A Crush not replaced: GameEvents.battle_card_crushed; an effect's
	## <Destroy>, replaced or not: EffectHandler.card_destroyed. An Overload
	## signals nothing, nor does a replaced destroy's log line (`line_only`).
	if change.line_only:
		return
	if change.destroy_cause == DestructionEngine.Cause.CRUSH and not change.replaced and events:
		events.battle_card_crushed.emit(change.player_id, change.zone, change.card)
	elif change.destroy_cause == DestructionEngine.Cause.EFFECT:
		h.card_destroyed.emit(change.player_id, change.zone)


func _signal_cards_discarded(change: Change) -> void:
	if events:
		events.cards_discarded_from_hand.emit(change.player_id, change.cards)


func _signal_cards_drawn(change: Change) -> void:
	if events:
		events.cards_drawn.emit(change.player_id, change.cards.size())


func _signal_rage_gained_on_increase(change: Change) -> void:
	## The RAGE row's signal: GameEvents.rage_gained, for an increase only
	## (a decrease signals nothing; the report sees both).
	if events and change.new_rage > change.old_rage:
		events.rage_gained.emit(change.player_id, change.new_rage)


# --- The reports (TriggerDispatcher: the abilities enter standby) ---


func _report_advance_step(change: Change) -> void:
	## <When invading> for an invasion's step (12.3), then the "monster
	## advances" and "reaches a zone" watchers — none past zone 8, where
	## there is no zone.
	if change.invasion:
		change.invading = dispatcher.trigger_when_invading(change.player_id, change.from_zone, change.to_zone)
	if not change.past_zone_8:
		dispatcher.trigger_monster_advance(change.player_id, change.from_zone, change.to_zone)
		dispatcher.trigger_monster_reached_zone(change.player_id, change.to_zone)


func _report_teleport(change: Change) -> void:
	## A move straight to a zone is no advance (5.13.1), but the monster
	## reaches the zone it lands in (EC-9, comprehensive_rules/edge-cases.md).
	dispatcher.trigger_monster_reached_zone(change.player_id, change.to_zone)


func _report_enter(change: Change) -> void:
	## <Enter> (and the leave-play sharing its pool), then the "when played"
	## watchers when the entry fires them (ENTER; a strategy play has none).
	dispatcher.trigger_enter(change.player_id, change.card, change.by_effect, change.through_evolution)
	if change.fires_played:
		dispatcher.trigger_battle_card_played(change.player_id, change.card, change.zone, change.from_deck)


func _report_monster_play(change: Change) -> void:
	## The new monster's <Enter>, then the "when your monster card is played"
	## watchers, against the discard pile as it was before <Enter> ran
	## (`Change.discard_snapshot`).
	dispatcher.trigger_enter(change.player_id, change.card, change.by_effect)
	dispatcher.trigger_monster_played(change.player_id, change.old_monster, change.card, change.discard_snapshot)


func _report_leave(change: Change) -> void:
	## The top card's leave-play (10.6.4), whatever its destination.
	dispatcher.trigger_leave_play(change.player_id, change.card, change.zone)


func _report_destroy(change: Change) -> void:
	## Crush and Overload's own on_destroy (an effect's resolves on the spot,
	## DestructionEngine), <Revenge> and the crush abilities (never for an
	## Overload, 12.7.2), the destroyed watchers. Nothing for a replaced one.
	if change.replaced:
		return
	var cause := change.destroy_cause
	if cause != DestructionEngine.Cause.EFFECT:
		dispatcher.trigger_on_destroy(change.player_id, change.card, change.zone)
	if cause != DestructionEngine.Cause.OVERLOAD:
		dispatcher.trigger_crush_and_revenge(change.player_id, change.card, cause == DestructionEngine.Cause.CRUSH)
	dispatcher.trigger_zone_card_destroyed(change.player_id, change.card, change.zone)


func _report_zone_moves(change: Change) -> void:
	## Each moved top card's on_zone_changed.
	for move in change.zone_moves:
		dispatcher.trigger_zone_changed(change.player_id, move.card, move.from_zone, move.to_zone)


func _report_strategy_left(change: Change) -> void:
	if change.strategy_discarded:
		dispatcher.trigger_strategy_discarded(change.player_id, change.card)
	dispatcher.trigger_strategy_area_left(change.player_id, change.card)


func _report_hand_discard(change: Change) -> void:
	## Every discard watcher in one batch; an effect's discard is its
	## controller's (docs/adr/0008), a player's own action no effect's (-1).
	var cause := change.discard_cause
	var cause_player_id: int = check_timing.effect_controller_id if cause == CardMover.DiscardCause.EFFECT else -1
	dispatcher.trigger_hand_cards_discarded_batch(change.player_id, change.cards, cause, cause_player_id)


func _report_pile(change: Change) -> void:
	## A return from the discard pile to the hand (`Change.return_from_discard`)
	## — only when the operation said so; other pile traffic reports nothing.
	if not change.returned_from_discard:
		return
	for card: Dictionary in change.cards:
		dispatcher.trigger_card_returned_from_discard(change.player_id, card)


func _report_draw(change: Change) -> void:
	## An effect's draw: the draw watchers, naming the effect controller's
	## card as the drawing effect's.
	if change.by_effect:
		dispatcher.trigger_cards_drawn(change.player_id, change.cards.size(), check_timing.effect_controller_card)


func _report_rage(change: Change) -> void:
	dispatcher.trigger_rage_changed(change.player_id, change.old_rage, change.new_rage)


# --- The crush ---


func _crush_scope(change: Change) -> Crush:
	## The kind's crush; a monster step past zone 8 crushes nothing: there
	## is no zone there.
	return Crush.NONE if change.past_zone_8 else kinds[change.kind].crush


func _crush(changes: Array[Change]) -> Dictionary[int, DestructionEngine.Outcome]:
	## One crush for the whole settle (CheckTiming.crush_now, ADR 0005):
	## every player when any change crushes every player (a monster step),
	## else each crushing change's player once, in order.
	var every := false
	var movers: Array[int] = []
	for change in changes:
		var scope := _crush_scope(change)
		if scope == Crush.EVERY_PLAYER:
			every = true
		elif scope == Crush.MOVER and change.player_id not in movers:
			movers.append(change.player_id)
	if every:
		return check_timing.crush_now()
	var crushed: Dictionary[int, DestructionEngine.Outcome] = {}
	for pid in movers:
		crushed.merge(check_timing.crush_now(pid))
	return crushed


func _outcomes_for(change: Change, crushed: Dictionary[int, DestructionEngine.Outcome]) \
		-> Dictionary[int, DestructionEngine.Outcome]:
	## A change's share of the settle's one crush, in its own dictionary:
	## what its own crush scope covers (every player's outcome for a monster
	## step, its player's for a MOVER kind, none for a kind that cannot
	## crush), so a LEAVE settled beside a Move never claims the Move's crush.
	var mine: Dictionary[int, DestructionEngine.Outcome] = {}
	match _crush_scope(change):
		Crush.EVERY_PLAYER:
			mine.assign(crushed)
		Crush.MOVER:
			if crushed.has(change.player_id):
				mine[change.player_id] = crushed[change.player_id]
	return mine
