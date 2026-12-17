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
## Log and flight come before the crush, so a crush's own lines and flights
## follow the change that caused it; the report comes before the crush, so
## the change's own abilities see the zone before it (ADR 0005: the crush
## still never runs on the PlayerState write signal).
##
## The **kind table** (`KINDS`) decides, per kind, which report runs (the
## TriggerDispatcher `trigger_*` it calls), which signal fires, and whether
## the kind crushes and whom (`Crush`). LEAVE and DESTROY never crush: a
## crush destroys through them, so a crush never recurses.
## The announce stage (log, flight, signal) is the ordered `_ANNOUNCE` list
## inside this module, not a public registry: each concern has one consumer
## today. It becomes public when a second one exists (engine sound cues, an
## All Together observer feed).
##
## `settle` opens no cause or effect-controller scope: it runs inside the
## operation's (ADR 0007, ADR 0008) and reads the effect controller itself
## (a discard's cause, a draw's source card). It never awaits and never
## prompts (ADR 0012: the engine never waits for presentation). Report and
## crush results come back on the record (`Change.invading`, `Change.crush`).
##
## A monster step's log line is not emitted by settle: the cause scope holds
## it and folds the steps of one move into one `monster_moved` entry
## (CauseScope.hold_move); the operation ends the move with `close_fold`.

## What changed. One factory per kind builds its Change (`Change.<kind>`).
enum Kind {
	ADVANCE_STEP,  ## one zone of a monster's advance (MonsterMover)
	RETREAT_STEP,  ## one zone of a monster's retreat (MonsterMover)
	TELEPORT,  ## a monster straight to a zone; a counter retreat (MonsterMover)
	ENTER,  ## a battle card enters a zone (EnterZone)
	LEAVE,  ## a battle card leaves a zone, the cards under it with it (LeaveZone)
	DESTROY,  ## a battle card was <Destroy>ed: effect, Crush or Overload (DestructionEngine)
	ZONE_MOVE,  ## a Move: a stack to another zone, or a card under another zone's card
	SWAP,  ## two zone stacks swapped
	PLACE_UNDER,  ## cards put under a zone card or the monster from off the field
	STRATEGY_LEFT,  ## a strategy card left the strategy card area
	HAND_DISCARD,  ## cards discarded from a hand (CardMover.discard_from_hand)
	PILE,  ## hand / deck / discard pile traffic
	DECK_PUT,  ## cards put on a deck, or shuffled into it
	DRAW,  ## cards drawn
	REVEAL,  ## cards revealed where they are (5.10.1)
	RAGE,  ## a monster's Rage changed (RageMover)
}

## Whom a kind's crush (CheckTiming.crush_now) covers.
enum Crush {
	NONE,  ## no crush: the kind cannot put a battle card in a monster's zone, or is a crush's own
	MOVER,  ## the change's player (crush_now(player_id))
	EVERY_PLAYER,  ## every player, turn player first (crush_now(); a monster step)
}

const ROW_REPORT := &"report"
const ROW_SIGNAL := &"signal"
const ROW_CRUSH := &"crush"
const _NONE := &""

## The kind table: per kind, its report (a `_report_*` of this module, or
## none), its signal (a `_signal_*`, or none) and its crush.
const KINDS: Dictionary[Kind, Dictionary] = {
	Kind.ADVANCE_STEP: {ROW_REPORT: &"_report_advance_step", ROW_SIGNAL: &"_signal_monster_advanced",
			ROW_CRUSH: Crush.EVERY_PLAYER},
	Kind.RETREAT_STEP: {ROW_REPORT: _NONE, ROW_SIGNAL: &"_signal_monster_advanced", ROW_CRUSH: Crush.EVERY_PLAYER},
	Kind.TELEPORT: {ROW_REPORT: _NONE, ROW_SIGNAL: &"_signal_monster_advanced", ROW_CRUSH: Crush.MOVER},
	Kind.ENTER: {ROW_REPORT: &"_report_enter", ROW_SIGNAL: &"_signal_battle_card_played", ROW_CRUSH: Crush.MOVER},
	Kind.LEAVE: {ROW_REPORT: &"_report_leave", ROW_SIGNAL: _NONE, ROW_CRUSH: Crush.NONE},
	Kind.DESTROY: {ROW_REPORT: &"_report_destroy", ROW_SIGNAL: &"_signal_destroyed", ROW_CRUSH: Crush.NONE},
	Kind.ZONE_MOVE: {ROW_REPORT: &"_report_zone_moves", ROW_SIGNAL: _NONE, ROW_CRUSH: Crush.MOVER},
	Kind.SWAP: {ROW_REPORT: &"_report_zone_moves", ROW_SIGNAL: _NONE, ROW_CRUSH: Crush.MOVER},
	Kind.PLACE_UNDER: {ROW_REPORT: _NONE, ROW_SIGNAL: _NONE, ROW_CRUSH: Crush.MOVER},
	Kind.STRATEGY_LEFT: {ROW_REPORT: &"_report_strategy_left", ROW_SIGNAL: _NONE, ROW_CRUSH: Crush.MOVER},
	Kind.HAND_DISCARD: {ROW_REPORT: &"_report_hand_discard", ROW_SIGNAL: &"_signal_cards_discarded",
			ROW_CRUSH: Crush.NONE},
	Kind.PILE: {ROW_REPORT: &"_report_pile", ROW_SIGNAL: _NONE, ROW_CRUSH: Crush.NONE},
	Kind.DECK_PUT: {ROW_REPORT: _NONE, ROW_SIGNAL: _NONE, ROW_CRUSH: Crush.NONE},
	Kind.DRAW: {ROW_REPORT: &"_report_draw", ROW_SIGNAL: &"_signal_cards_drawn", ROW_CRUSH: Crush.NONE},
	Kind.REVEAL: {ROW_REPORT: _NONE, ROW_SIGNAL: _NONE, ROW_CRUSH: Crush.NONE},
	Kind.RAGE: {ROW_REPORT: &"_report_rage", ROW_SIGNAL: &"_signal_rage_gained", ROW_CRUSH: Crush.NONE},
}

## The announce stage, in order: each runs over every change of a settle.
const _ANNOUNCE: Array[StringName] = [&"_announce_log", &"_announce_flight", &"_announce_signal"]

## A flight leg's keys (Change.legs).
const _LEG_CARDS := "cards"
const _LEG_FROM := "from"
const _LEG_TO := "to"
const _LEG_CAUSE := "cause"
const _LEG_REVEALED := "revealed"
## A leg whose tokens are removed from the game (CardFlight.fly_leaving).
const _LEG_LEAVING := "leaving"


## The one record crossing the seam: what an operation changed. Built only
## through its kind's factory (`scripts/tools/check_change_finish.py` bans
## `Change.new(` outside this file); `settle` fills the OUT fields.
class Change:
	extends RefCounted
	var kind: Kind
	var player_id: int = -1
	## The cards that moved (the top card first for a stack).
	var cards: Array = []
	## LogPlace locations: where the cards were and where they went.
	var from: Dictionary = {}
	var to: Dictionary = {}
	## OUT, set by the report: an advance step's <When invading> contexts,
	## for the operation to stamp with its crush's outcome (MonsterMover).
	var invading: Array[EffectContext] = []
	## OUT, set by the crush: player id → DestructionEngine.Outcome of each
	## player who had a battle card crushed.
	var crush: Dictionary[int, DestructionEngine.Outcome] = {}
	## The log tokens to emit (unstamped GameLog tokens), in order.
	var log_tokens: Array[Dictionary] = []
	## The log token is a monster step the cause scope folds (hold_move).
	var folds: bool = false
	## The card flights, one group per settle: {cards, from, to, cause,
	## revealed, leaving}. A monster step's are built at settle (they read
	## the monster stack).
	var legs: Array[Dictionary] = []
	## A CAUSE_DECK_SHUFFLE flight follows the legs (DECK_PUT).
	var shuffled: bool = false
	## What the kind's report and signal read (per factory).
	var args: Dictionary = {}

	static func _make(of: Kind, pid: int) -> Change:
		var change := Change.new()
		change.kind = of
		change.player_id = pid
		return change

	static func _leg(moved: Array, leg_from: Dictionary, leg_to: Dictionary, cause: String,
			revealed: bool = false, leaving: bool = false) -> Dictionary:
		return {_LEG_CARDS: moved, _LEG_FROM: leg_from, _LEG_TO: leg_to, _LEG_CAUSE: cause,
				_LEG_REVEALED: revealed, _LEG_LEAVING: leaving}

	static func _monster_step(of: Kind, pid: int, from_zone: int, to_zone: int, cause: String) -> Change:
		var change := _make(of, pid)
		change.from = LogPlace.location(pid, LogPlace.AREA_MONSTER, from_zone - 1)
		change.to = LogPlace.location(pid, LogPlace.AREA_MONSTER, to_zone - 1)
		change.log_tokens = [GameLog.monster_moved(pid, from_zone, to_zone)]
		change.folds = true
		change.args = {"from_zone": from_zone, "to_zone": to_zone, "flight_cause": cause}
		return change

	## One zone of `pid`'s monster advancing from_zone → to_zone (1-8; 9 is
	## past zone 8, 5.13.1.1.2). `invasion`: an advance from an invasion
	## (5.13), which reports <When invading> (12.3). Its log line folds.
	static func advance_step(pid: int, from_zone: int, to_zone: int, invasion: bool) -> Change:
		var change := _monster_step(Kind.ADVANCE_STEP, pid, from_zone, to_zone, CardFlight.CAUSE_ADVANCE)
		change.args["invasion"] = invasion
		return change

	## One zone of `pid`'s monster retreating from_zone → to_zone. Its log
	## line folds.
	static func retreat_step(pid: int, from_zone: int, to_zone: int) -> Change:
		return _monster_step(Kind.RETREAT_STEP, pid, from_zone, to_zone, CardFlight.CAUSE_RETREAT)

	## `pid`'s monster moved straight from_zone → to_zone, flying as
	## `flight_cause` (CAUSE_MONSTER_MOVE, or CAUSE_RETREAT for a counter
	## retreat). Its log line folds.
	static func teleport(pid: int, from_zone: int, to_zone: int, flight_cause: String) -> Change:
		return _monster_step(Kind.TELEPORT, pid, from_zone, to_zone, flight_cause)

	## `card` entered `pid`'s zone `zone_idx` from `card_from` (a LogPlace
	## location; {} for a token) out of `source`. `by_effect`: false only for
	## the Play action (which signals battle_card_played). `fires_played`:
	## the "when played" watchers see it (EnterZone). `log_token`: the
	## play's line, {} when it was logged already (before an Overload).
	static func enter(pid: int, card: Dictionary, card_from: Dictionary, zone_idx: int,
			source: EnterZone.Source, by_effect: bool, fires_played: bool, log_token: Dictionary) -> Change:
		var change := _make(Kind.ENTER, pid)
		change.cards = [card]
		change.from = card_from
		change.to = LogPlace.location(pid, LogPlace.AREA_ZONE, zone_idx)
		change.log_tokens = _tokens([log_token])
		change.legs = [_leg([card], card_from, change.to, CardFlight.CAUSE_PLAY_BATTLE)]
		change.args = {"card": card, "zone": zone_idx, "by_effect": by_effect, "fires_played": fires_played,
				"through_evolution": source == EnterZone.Source.EVOLUTION,
				"from_deck": source == EnterZone.Source.DECK or source == EnterZone.Source.EVOLUTION}
		return change

	## The stack of `pid`'s zone `zone_idx` (top card first) left the zone:
	## the top card for `stack_to`, the cards under it for the discard pile
	## (a token removed from the game instead). `flight_cause` "" flies
	## nothing. `log_token`: the line for the cards under it, or {}.
	static func leave(pid: int, zone_idx: int, stack: Array, stack_to: Dictionary, flight_cause: String,
			log_token: Dictionary) -> Change:
		var change := _make(Kind.LEAVE, pid)
		change.cards = stack
		change.from = LogPlace.location(pid, LogPlace.AREA_ZONE, zone_idx)
		change.to = stack_to
		change.log_tokens = _tokens([log_token])
		var discard := LogPlace.location(pid, LogPlace.AREA_DISCARD)
		if not flight_cause.is_empty():
			if LogPlace.same(stack_to, discard):
				change.legs = [_leg(stack, change.from, discard, flight_cause, false, true)]
			else:
				change.legs = [_leg(stack.slice(0, 1), change.from, stack_to, flight_cause, false, true),
						_leg(stack.slice(1), change.from, discard, flight_cause, false, true)]
		change.args = {"card": stack[0] if not stack.is_empty() else {}, "zone": zone_idx}
		return change

	## `card`, the top card of `pid`'s zone `zone_idx`, was destroyed by
	## `cause` (it left through a LEAVE change, which flew it). `replaced`:
	## a replacement effect sent it elsewhere instead (10.2.1.3), so nothing
	## is reported. `log_token`: the destroy's line, or {}.
	static func destroy(pid: int, card: Dictionary, zone_idx: int, cause: DestructionEngine.Cause, replaced: bool,
			log_token: Dictionary) -> Change:
		var change := _make(Kind.DESTROY, pid)
		change.cards = [card]
		change.from = LogPlace.location(pid, LogPlace.AREA_ZONE, zone_idx)
		change.log_tokens = _tokens([log_token])
		change.args = {"card": card, "zone": zone_idx, "replaced": replaced,
				"by_effect": cause == DestructionEngine.Cause.EFFECT,
				"crushed": cause == DestructionEngine.Cause.CRUSH,
				"overload": cause == DestructionEngine.Cause.OVERLOAD}
		return change

	## A Move: `moved` (top card first) went from `pid`'s zone `from_zone`
	## to `to_zone` (on it, or under its card). `discarded`: cards the Move
	## sent to the discard pile with it (the cards under a card moved under
	## another, EnterZone.move_under).
	static func zone_move(pid: int, moved: Array, from_zone: int, to_zone: int, log_token: Dictionary,
			discarded: Array = []) -> Change:
		var change := _make(Kind.ZONE_MOVE, pid)
		change.cards = moved
		change.from = LogPlace.location(pid, LogPlace.AREA_ZONE, from_zone)
		change.to = LogPlace.location(pid, LogPlace.AREA_ZONE, to_zone)
		change.log_tokens = _tokens([log_token])
		change.legs = [_leg(moved, change.from, change.to, CardFlight.CAUSE_MOVE),
				_leg(discarded, change.from, LogPlace.location(pid, LogPlace.AREA_DISCARD),
						CardFlight.CAUSE_EFFECT_DISCARD, false, true)]
		change.args = {"moves": [[moved[0] if not moved.is_empty() else {}, from_zone, to_zone]]}
		return change

	## `pid`'s zones `zone_a` and `zone_b` swapped stacks: `now_at_b` came
	## from zone_a, `now_at_a` from zone_b (top cards first).
	static func swap(pid: int, zone_a: int, zone_b: int, now_at_b: Array, now_at_a: Array,
			log_list: Array[Dictionary]) -> Change:
		var change := _make(Kind.SWAP, pid)
		var at_a := LogPlace.location(pid, LogPlace.AREA_ZONE, zone_a)
		var at_b := LogPlace.location(pid, LogPlace.AREA_ZONE, zone_b)
		change.cards = now_at_b + now_at_a
		change.from = at_a
		change.to = at_b
		change.log_tokens = _tokens(log_list)
		change.legs = [_leg(now_at_b, at_a, at_b, CardFlight.CAUSE_MOVE),
				_leg(now_at_a, at_b, at_a, CardFlight.CAUSE_MOVE)]
		change.args = {"moves": [[now_at_b[0] if not now_at_b.is_empty() else {}, zone_a, zone_b],
				[now_at_a[0] if not now_at_a.is_empty() else {}, zone_b, zone_a]]}
		return change

	## `placed` went from `cards_from` under the card at `under` (a zone or
	## the monster) of its side's player. Under a card is public: it flies
	## face up.
	static func place_under(pid: int, placed: Array, cards_from: Dictionary, under: Dictionary,
			log_token: Dictionary) -> Change:
		var change := _make(Kind.PLACE_UNDER, pid)
		change.cards = placed
		change.from = cards_from
		change.to = under
		change.log_tokens = _tokens([log_token])
		change.legs = [_leg(placed, cards_from, under, CardFlight.CAUSE_PLACE_UNDER, true)]
		return change

	## `card` left `pid`'s strategy zone `strategy_idx` for `card_to` (the
	## discard pile, or under a zone card), flying as `flight_cause`.
	## `discarded`: it went to the discard pile (no interceptor took it),
	## which the strategy-discarded watchers see.
	static func strategy_left(pid: int, card: Dictionary, strategy_idx: int, card_to: Dictionary,
			flight_cause: String, discarded: bool, log_token: Dictionary) -> Change:
		var change := _make(Kind.STRATEGY_LEFT, pid)
		change.cards = [card]
		change.from = LogPlace.location(pid, LogPlace.AREA_STRATEGY, strategy_idx)
		change.to = card_to
		change.log_tokens = _tokens([log_token])
		change.legs = [_leg([card], change.from, card_to, flight_cause, false, true)]
		change.args = {"card": card, "discarded": discarded}
		return change

	## `discarded` left `pid`'s hand for the discard pile, by `cause`,
	## flying as `flight_cause`. `log_token`: an effect's line, or {}.
	static func hand_discard(pid: int, discarded: Array[Dictionary], cause: CardMover.DiscardCause,
			flight_cause: String, log_token: Dictionary) -> Change:
		var change := _make(Kind.HAND_DISCARD, pid)
		change.cards = discarded
		change.from = LogPlace.location(pid, LogPlace.AREA_HAND)
		change.to = LogPlace.location(pid, LogPlace.AREA_DISCARD)
		change.log_tokens = _tokens([log_token])
		change.legs = [_leg(discarded, change.from, change.to, flight_cause)]
		change.args = {"cause": cause}
		return change

	## Hand / deck / discard pile traffic: `moved` went from `cards_from`
	## to `cards_to`, flying as `flight_cause` (face up when `revealed`). A
	## move from the discard pile to the hand is a return from the discard
	## pile, which its watchers see.
	static func pile(moved: Array, cards_from: Dictionary, cards_to: Dictionary, flight_cause: String,
			log_token: Dictionary = {}, revealed: bool = false) -> Change:
		var side := LogPlace.side_of(cards_to) if not cards_to.is_empty() else LogPlace.side_of(cards_from)
		var change := _make(Kind.PILE, side)
		change.cards = moved
		change.from = cards_from
		change.to = cards_to
		change.log_tokens = _tokens([log_token])
		change.legs = [_leg(moved, cards_from, cards_to, flight_cause, revealed)]
		return change

	## `put` went from `cards_from` onto `pid`'s deck, flying as
	## `flight_cause`; `then_shuffled`: the deck was shuffled after.
	static func deck_put(pid: int, put: Array, cards_from: Dictionary, flight_cause: String,
			log_token: Dictionary, then_shuffled: bool = false) -> Change:
		var change := _make(Kind.DECK_PUT, pid)
		change.cards = put
		change.from = cards_from
		change.to = LogPlace.location(pid, LogPlace.AREA_DECK)
		change.log_tokens = _tokens([log_token])
		change.legs = [_leg(put, cards_from, change.to, flight_cause)]
		change.shuffled = then_shuffled
		return change

	## `pid` drew `drawn`. `by_effect`: an effect's draw (the draw watchers
	## see it, naming the effect controller's card); false for a rule's.
	static func draw(pid: int, drawn: Array[Dictionary], by_effect: bool) -> Change:
		var change := _make(Kind.DRAW, pid)
		change.cards = drawn
		change.from = LogPlace.location(pid, LogPlace.AREA_DECK)
		change.to = LogPlace.location(pid, LogPlace.AREA_HAND)
		change.log_tokens = [GameLog.cards_drawn(pid, drawn.size())]
		change.legs = [_leg(drawn, change.from, change.to, CardFlight.CAUSE_DRAW)]
		change.args = {"by_effect": by_effect}
		return change

	## `shown` were revealed where they are, at `at` (5.10.1).
	static func reveal(shown: Array, at: Dictionary) -> Change:
		var change := _make(Kind.REVEAL, LogPlace.side_of(at))
		change.cards = shown
		change.from = at
		change.to = at
		change.legs = [_leg(shown, at, at, CardFlight.CAUSE_REVEAL, true)]
		return change

	## `pid`'s Rage went old_rage → new_rage; its rage cards fly as
	## `flight_cause` (a CardFlight rage cause). `log_token`: the line.
	static func rage(pid: int, old_rage: int, new_rage: int, flight_cause: String, log_token: Dictionary) -> Change:
		var change := _make(Kind.RAGE, pid)
		var stack := LogPlace.location(pid, LogPlace.AREA_RAGE)
		var supply := LogPlace.location(pid, LogPlace.AREA_RAGE_SUPPLY)
		var onto: bool = CardFlight.RAGE_ONTO_STACK.get(flight_cause, new_rage > old_rage)
		if not CardFlight.RAGE_ONTO_STACK.has(flight_cause):
			push_error("[ChangeFinish] '%s' is not a rage cause" % flight_cause)
		var rage_cards: Array = []
		for i in range(absi(new_rage - old_rage)):
			rage_cards.append(CardFlight.RAGE_CARD_ID)
		change.cards = rage_cards
		change.from = supply if onto else stack
		change.to = stack if onto else supply
		change.log_tokens = _tokens([log_token])
		change.legs = [_leg(rage_cards, change.from, change.to, flight_cause)]
		change.args = {"old_rage": old_rage, "new_rage": new_rage}
		return change

	static func _tokens(given: Array[Dictionary]) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for token in given:
			if not token.is_empty():
				out.append(token)
		return out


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
	## change's (`_crush`). Returns `changes`, each with its report results
	## and the crush's.
	if changes.is_empty():
		return changes
	for stage in _ANNOUNCE:
		call(stage, changes)
	for change in changes:
		var report: StringName = KINDS[change.kind][ROW_REPORT]
		if report != _NONE:
			call(report, change)
	var crushed := _crush(changes)
	for change in changes:
		change.crush = crushed
	return changes


func close_fold() -> void:
	## End the monster move whose steps the log folds: emit its one held
	## `monster_moved` entry (CauseScope.end_move). Nothing is held, nothing
	## is emitted.
	h.log_scope.end_move()


# --- The announce stage ---


func _announce_log(changes: Array[Change]) -> void:
	for change in changes:
		for token in change.log_tokens:
			if change.folds:
				h.log_scope.hold_move(token.duplicate())
			else:
				h.log_message.emit(token.duplicate())


func _announce_flight(changes: Array[Change]) -> void:
	## Every leg of every change in one group (CardFlight), then each
	## shuffle in its own.
	var group: int = -1
	for change in changes:
		for leg in _legs_of(change):
			var moved: Array = leg[_LEG_CARDS]
			if moved.is_empty() or events == null:
				continue
			if group < 0:
				group = CardFlight.new_group(events)
			if leg[_LEG_LEAVING]:
				CardFlight.fly_leaving(events, moved, leg[_LEG_FROM], leg[_LEG_TO], leg[_LEG_CAUSE], group)
			else:
				CardFlight.emit(events, moved, leg[_LEG_FROM], leg[_LEG_TO], leg[_LEG_CAUSE], group,
						leg[_LEG_REVEALED])
	for change in changes:
		if change.shuffled:
			CardFlight.emit_deck_shuffle(events, change.player_id)


func _legs_of(change: Change) -> Array[Dictionary]:
	## A monster step flies the monster's whole stack (3.3.2), read now;
	## past zone 8 into the zone 8 it invaded, the previous player's
	## (5.13.1.1.2; AT-3.1.2).
	if not change.folds:
		return change.legs
	var to_zone: int = change.args["to_zone"]
	var dest := change.to
	if to_zone > 8:
		dest = LogPlace.location(game_state.previous_player(change.player_id), LogPlace.AREA_ZONE, 7)
	var legs: Array[Dictionary] = [Change._leg(LogPlace.monster_stack(game_state.players[change.player_id]),
			change.from, dest, change.args["flight_cause"])]
	return legs


func _announce_signal(changes: Array[Change]) -> void:
	for change in changes:
		var signal_stage: StringName = KINDS[change.kind][ROW_SIGNAL]
		if signal_stage != _NONE:
			call(signal_stage, change)


func _signal_monster_advanced(change: Change) -> void:
	if events:
		events.monster_advanced.emit(change.player_id, change.args["from_zone"], change.args["to_zone"])


func _signal_battle_card_played(change: Change) -> void:
	## The Play action's only (an effect play is no battle_card_played).
	if events and not change.args["by_effect"]:
		events.battle_card_played.emit(change.player_id, change.args["card"], change.args["zone"])


func _signal_destroyed(change: Change) -> void:
	## A Crush not replaced: GameEvents.battle_card_crushed; an effect's
	## <Destroy>, replaced or not: EffectHandler.card_destroyed. An Overload
	## signals nothing.
	if change.args["crushed"] and not change.args["replaced"] and events:
		events.battle_card_crushed.emit(change.player_id, change.args["zone"], change.args["card"])
	elif change.args["by_effect"]:
		h.card_destroyed.emit(change.player_id, change.args["zone"])


func _signal_cards_discarded(change: Change) -> void:
	if events:
		events.cards_discarded_from_hand.emit(change.player_id, change.cards)


func _signal_cards_drawn(change: Change) -> void:
	if events:
		events.cards_drawn.emit(change.player_id, change.cards.size())


func _signal_rage_gained(change: Change) -> void:
	## An increase only.
	var new_rage: int = change.args["new_rage"]
	if events and new_rage > int(change.args["old_rage"]):
		events.rage_gained.emit(change.player_id, new_rage)


# --- The reports (TriggerDispatcher: the abilities enter standby) ---


func _report_advance_step(change: Change) -> void:
	## <When invading> for an invasion's step (12.3), then the "monster
	## advances" watchers — none past zone 8, where there is no zone.
	var from_zone: int = change.args["from_zone"]
	var to_zone: int = change.args["to_zone"]
	if change.args["invasion"]:
		change.invading = dispatcher.trigger_when_invading(change.player_id, from_zone, to_zone)
	if to_zone <= 8:
		dispatcher.trigger_monster_advance(change.player_id, from_zone, to_zone)


func _report_enter(change: Change) -> void:
	## <Enter> (and the leave-play sharing its pool), then the "when played"
	## watchers when the entry fires them.
	var card: Dictionary = change.args["card"]
	dispatcher.trigger_enter(change.player_id, card, change.args["by_effect"], change.args["through_evolution"])
	if change.args["fires_played"]:
		dispatcher.trigger_battle_card_played(change.player_id, card, change.args["zone"], change.args["from_deck"])


func _report_leave(change: Change) -> void:
	## The top card's leave-play (10.6.4), whatever its destination.
	dispatcher.trigger_leave_play(change.player_id, change.args["card"], change.args["zone"])


func _report_destroy(change: Change) -> void:
	## Crush and Overload's own on_destroy (an effect's resolves on the spot,
	## DestructionEngine), <Revenge> and the crush abilities (never for an
	## Overload, 12.7.2), the destroyed watchers. Nothing for a replaced one.
	if change.args["replaced"]:
		return
	var card: Dictionary = change.args["card"]
	var zone: int = change.args["zone"]
	if not change.args["by_effect"]:
		dispatcher.trigger_on_destroy(change.player_id, card, zone)
	if not change.args["overload"]:
		dispatcher.trigger_crush_and_revenge(change.player_id, card, change.args["crushed"])
	dispatcher.trigger_zone_card_destroyed(change.player_id, card, zone)


func _report_zone_moves(change: Change) -> void:
	## Each moved top card's on_zone_changed.
	for move: Array in change.args["moves"]:
		dispatcher.trigger_zone_changed(change.player_id, move[0], move[1], move[2])


func _report_strategy_left(change: Change) -> void:
	var card: Dictionary = change.args["card"]
	if change.args["discarded"]:
		dispatcher.trigger_strategy_discarded(change.player_id, card)
	dispatcher.trigger_strategy_area_left(change.player_id, card)


func _report_hand_discard(change: Change) -> void:
	## Every discard watcher in one batch; an effect's discard is its
	## controller's (docs/adr/0008), a player's own action no effect's (-1).
	var cause: CardMover.DiscardCause = change.args["cause"]
	var cause_player_id: int = check_timing.effect_controller_id if cause == CardMover.DiscardCause.EFFECT else -1
	dispatcher.trigger_hand_cards_discarded_batch(change.player_id, change.cards, cause, cause_player_id)


func _report_pile(change: Change) -> void:
	## A return from the discard pile to the hand; other pile traffic
	## reports nothing.
	if LogPlace.area_of(change.from) != LogPlace.AREA_DISCARD or LogPlace.area_of(change.to) != LogPlace.AREA_HAND:
		return
	for card: Dictionary in change.cards:
		dispatcher.trigger_card_returned_from_discard(change.player_id, card)


func _report_draw(change: Change) -> void:
	## An effect's draw: the draw watchers, naming the effect controller's
	## card as the drawing effect's.
	if change.args["by_effect"]:
		dispatcher.trigger_cards_drawn(change.player_id, change.cards.size(), check_timing.effect_controller_card)


func _report_rage(change: Change) -> void:
	dispatcher.trigger_rage_changed(change.player_id, change.args["old_rage"], change.args["new_rage"])


# --- The crush ---


func _crush(changes: Array[Change]) -> Dictionary[int, DestructionEngine.Outcome]:
	## One crush for the whole settle (CheckTiming.crush_now, ADR 0005):
	## every player when any change crushes every player (a monster step),
	## else each crushing change's player once, in order. A step past zone 8
	## crushes nothing: there is no zone there.
	var every := false
	var movers: Array[int] = []
	for change in changes:
		var scope: Crush = KINDS[change.kind][ROW_CRUSH]
		if change.kind == Kind.ADVANCE_STEP and int(change.args["to_zone"]) > 8:
			scope = Crush.NONE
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
