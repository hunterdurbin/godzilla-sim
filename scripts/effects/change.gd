extends RefCounted

## ChangeFinish.Change (ADR 0013, hunterdurbin/godzilla-sim-issue-tracker#261):
## the one record crossing the change-finish seam, what an operation changed.
## Named through ChangeFinish (`ChangeFinish.Change`, a preload alias), so it
## has no class_name of its own. Built only through its kind's factory
## (`ChangeFinish.Change.<kind>(...)`; scripts/tools/check_change_finish.py
## bans `Change.new(` outside this file); `settle` fills the OUT fields.
##
## Every field is typed. The common ones (kind, player, cards, from, to) say
## what moved; the per-kind ones below them are what the kind's report and
## signal read, each set only by the factories that name it.

const Change := preload("res://scripts/effects/change.gd")


## One card flight of a change (CardFlight).
class Leg:
	extends RefCounted
	var cards: Array = []
	var from: Dictionary = {}
	var to: Dictionary = {}
	var cause: String = ""
	## Both players may see the cards (CardFlight KEY_REVEALED).
	var revealed: bool = false
	## A stack leaving: its tokens are removed from the game instead
	## (CardFlight.fly_leaving).
	var leaving: bool = false
	## An activation its card's own play set off (CardFlight KEY_BY_PLAY:
	## the board plays it as no flight).
	var by_play: bool = false


## One top card's Move between zones (ZONE_MOVE, SWAP): what its
## on_zone_changed report names.
class ZoneMoved:
	extends RefCounted
	var card: Dictionary = {}
	var from_zone: int = -1
	var to_zone: int = -1


var kind: ChangeFinish.Kind
var player_id: int = -1
## The cards that moved (the top card first for a stack).
var cards: Array = []
## LogPlace locations: where the cards were and where they went.
var from: Dictionary = {}
var to: Dictionary = {}

## OUT, set by the report: an advance step's <When invading> contexts, for
## the operation to stamp with its crush's outcome (MonsterMover).
var invading: Array[EffectContext] = []
## OUT, set by the crush: player id → DestructionEngine.Outcome of each
## player this change's own crush scope covers (the kind table's `crush`)
## who had a battle card crushed. Its own dictionary: a settle_all's other
## changes get theirs.
var crush_outcomes: Dictionary[int, DestructionEngine.Outcome] = {}

## The log tokens to emit (unstamped GameLog tokens), in order.
var log_tokens: Array[Dictionary] = []
## The card flights. A monster step's are built at settle instead (the kind
## table's `flies_monster_stack`: they read the monster stack then).
var legs: Array[Leg] = []
## The flight group the caller's operation flies this change in (CardFlight
## new_group), when it sends several changes it cannot settle together (the
## start-phase strategy clear, which may prompt between them); -1: the
## settle's own group.
var flight_group: int = -1
## A CAUSE_DECK_SHUFFLE flight follows the legs, and the shuffle's log line
## the change's own (DECK_PUT).
var shuffled: bool = false
## DECK_PUT, a deck search's shuffle: the instance id of the card the search
## took ("" for none), whose line the shuffle's comes after (ChangeFinish).
var found_id: String = ""

## The top card the change is about (ENTER, MONSTER_PLAY, STRATEGY_PLAY,
## LEAVE, DESTROY, STRATEGY_LEFT).
var card: Dictionary = {}
## Its zone index (ENTER, LEAVE, DESTROY); STRATEGY_PLAY: its strategy zone.
var zone: int = -1
## A monster step's zones, 1-8; 9 is past zone 8 (5.13.1.1.2).
var from_zone: int = -1
var to_zone: int = -1
## A monster step past zone 8 (decided once, by the factory): there is no
## zone of its own there, so no advance watcher and no crush, and the stack
## flies into the previous player's zone 8.
var past_zone_8: bool = false
## A monster step's flight cause (its stack is flown at settle).
var monster_flight_cause: String = ""
## ADVANCE_STEP: an advance from an invasion (5.13), which reports
## <When invading> (12.3).
var invasion: bool = false
## ENTER, STRATEGY_PLAY: false only for the Play / Activate action.
## MONSTER_PLAY: a play from the monster deck. DRAW: an effect's draw.
var by_effect: bool = false
## MONSTER_PLAY: the monster card it was played on top of ({} for none),
## and the discard pile before its <Enter> ran: cards milled by <Enter>
## never qualify for its "when your monster card is played" watchers
## (EBP02-048 milling EBP03-063).
var old_monster: Dictionary = {}
var discard_snapshot: Array = []
## ENTER: the "when played" watchers see it; it entered through Evolution;
## it came out of the deck (a deck play or an Evolution).
var fires_played: bool = false
var through_evolution: bool = false
var from_deck: bool = false
## DESTROY: what destroyed it, and whether a replacement effect sent it
## elsewhere instead (10.2.1.3).
var destroy_cause: DestructionEngine.Cause = DestructionEngine.Cause.EFFECT
var replaced: bool = false
## DESTROY: one log line of a replaced destroy, settled on its own around
## its leave (`replaced_destroy_line`): no signal; the destroy's own change
## signals.
var line_only: bool = false
## ZONE_MOVE, SWAP: each moved top card's Move.
var zone_moves: Array[ZoneMoved] = []
## STRATEGY_LEFT: it went to the discard pile (no interceptor took it).
var strategy_discarded: bool = false
## HAND_DISCARD: why the cards were discarded.
var discard_cause: CardMover.DiscardCause = CardMover.DiscardCause.EFFECT
## PILE: a return from the discard pile to the hand, which its watchers see
## (only `return_from_discard` sets it).
var returned_from_discard: bool = false
## RAGE: the Rage before and after.
var old_rage: int = 0
var new_rage: int = 0


static func _make(of: ChangeFinish.Kind, pid: int) -> Change:
	var change := Change.new()
	change.kind = of
	change.player_id = pid
	return change


static func _leg(moved: Array, leg_from: Dictionary, leg_to: Dictionary, cause: String,
		revealed: bool = false, leaving: bool = false) -> Leg:
	var leg := Leg.new()
	leg.cards = moved
	leg.from = leg_from
	leg.to = leg_to
	leg.cause = cause
	leg.revealed = revealed
	leg.leaving = leaving
	return leg


static func _legs_from(moved: Array, leg_from: Dictionary, leg_to: Dictionary, cause: String,
		revealed: bool = false, leaving: bool = false) -> Array[Leg]:
	## One leg of `moved` from `leg_from` (as `_leg`), or none when
	## `leg_from` is {} (no known origin: nothing flies).
	var flown: Array[Leg] = []
	if not leg_from.is_empty():
		flown.append(_leg(moved, leg_from, leg_to, cause, revealed, leaving))
	return flown


static func _zone_moved(moved: Array, from_idx: int, to_idx: int) -> ZoneMoved:
	var move := ZoneMoved.new()
	move.card = moved[0] if not moved.is_empty() else {}
	move.from_zone = from_idx
	move.to_zone = to_idx
	return move


static func _monster_step(of: ChangeFinish.Kind, pid: int, step_from: int, step_to: int, cause: String) -> Change:
	var change := _make(of, pid)
	change.from = LogPlace.location(pid, LogPlace.AREA_MONSTER, step_from - 1)
	change.to = LogPlace.location(pid, LogPlace.AREA_MONSTER, step_to - 1)
	change.log_tokens = [GameLog.monster_moved(pid, step_from, step_to)]
	change.from_zone = step_from
	change.to_zone = step_to
	change.past_zone_8 = step_to > 8
	change.monster_flight_cause = cause
	return change


## One zone of `pid`'s monster advancing from_zone → to_zone (1-8; 9 is
## past zone 8, 5.13.1.1.2). `invasion`: an advance from an invasion
## (5.13), which reports <When invading> (12.3). Its log line folds.
static func advance_step(pid: int, step_from: int, step_to: int, invasion_step: bool) -> Change:
	var change := _monster_step(ChangeFinish.Kind.ADVANCE_STEP, pid, step_from, step_to, CardFlight.CAUSE_ADVANCE)
	change.invasion = invasion_step
	return change


## One zone of `pid`'s monster retreating from_zone → to_zone. Its log
## line folds.
static func retreat_step(pid: int, step_from: int, step_to: int) -> Change:
	return _monster_step(ChangeFinish.Kind.RETREAT_STEP, pid, step_from, step_to, CardFlight.CAUSE_RETREAT)


## `pid`'s monster moved straight from_zone → to_zone, flying as
## `flight_cause` (CAUSE_MONSTER_MOVE, or CAUSE_RETREAT for a counter
## retreat). Its log line folds.
static func teleport(pid: int, step_from: int, step_to: int, flight_cause: String) -> Change:
	return _monster_step(ChangeFinish.Kind.TELEPORT, pid, step_from, step_to, flight_cause)


## `entered` entered `pid`'s zone `zone_idx` from `card_from` (a LogPlace
## location; {} for a token) out of `source`. `effect_play`: false only for
## the Play action (which signals battle_card_played). `played_watchers`:
## the "when played" watchers see it (EnterZone). `log_token`: the play's
## line, {} when it was logged already (before an Overload).
static func enter(pid: int, entered: Dictionary, card_from: Dictionary, zone_idx: int,
		source: EnterZone.Source, effect_play: bool, played_watchers: bool, log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.ENTER, pid)
	change.cards = [entered]
	change.from = card_from
	change.to = LogPlace.location(pid, LogPlace.AREA_ZONE, zone_idx)
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg([entered], card_from, change.to, CardFlight.CAUSE_PLAY_BATTLE)]
	change.card = entered
	change.zone = zone_idx
	change.by_effect = effect_play
	change.fires_played = played_watchers
	change.through_evolution = source == EnterZone.Source.EVOLUTION
	change.from_deck = source == EnterZone.Source.DECK or source == EnterZone.Source.EVOLUTION
	return change


## `played` became `pid`'s invading monster (5.11.2) on top of
## `previous_monster` (old_monster; {} for none), from the hand (the Play
## action) or, `effect_play` (by_effect, as `enter`'s), the monster deck
## (an effect play, the counter rank-up), whose <Enter> is an effect's.
## `snapshot` (discard_snapshot): the discard pile before its <Enter> runs.
## `log_token`: the play's line, or {} when the action announced it
## already. (A parameter never takes its field's name: it would shadow it.)
static func monster_play(pid: int, played: Dictionary, previous_monster: Dictionary, effect_play: bool,
		snapshot: Array, log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.MONSTER_PLAY, pid)
	change.cards = [played]
	change.from = LogPlace.location(pid, LogPlace.AREA_MONSTER_DECK if effect_play else LogPlace.AREA_HAND)
	change.to = LogPlace.location(pid, LogPlace.AREA_MONSTER)
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg([played], change.from, change.to, CardFlight.CAUSE_PLAY_MONSTER)]
	change.card = played
	change.by_effect = effect_play
	change.old_monster = previous_monster
	change.discard_snapshot = snapshot
	return change


## `played` was played from `card_from` (a LogPlace location) into `pid`'s
## strategy zone `strategy_idx`. `effect_play` (by_effect, as `enter`'s):
## false only for the Activate action. `log_token`: the play's line.
static func strategy_play(pid: int, played: Dictionary, card_from: Dictionary, strategy_idx: int, effect_play: bool,
		log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.STRATEGY_PLAY, pid)
	change.cards = [played]
	change.from = card_from
	change.to = LogPlace.location(pid, LogPlace.AREA_STRATEGY, strategy_idx)
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg([played], card_from, change.to, CardFlight.CAUSE_PLAY_STRATEGY)]
	change.card = played
	change.zone = strategy_idx
	change.by_effect = effect_play
	return change


## The stack of `pid`'s zone `zone_idx` (top card first) left the zone:
## the top card for `stack_to`, the cards under it for the discard pile
## (a token removed from the game instead). `flight_cause` "" flies
## nothing. `log_token`: the line for the cards under it, or {};
## `top_log_token`: the top card's own line, logged after it, or {} (the
## caller's operation logs it: a destroy's).
static func leave(pid: int, zone_idx: int, stack: Array, stack_to: Dictionary, flight_cause: String,
		log_token: Dictionary, top_log_token: Dictionary = {}) -> Change:
	var change := _make(ChangeFinish.Kind.LEAVE, pid)
	change.cards = stack
	change.from = LogPlace.location(pid, LogPlace.AREA_ZONE, zone_idx)
	change.to = stack_to
	change.log_tokens = _tokens([log_token, top_log_token])
	var discard := LogPlace.location(pid, LogPlace.AREA_DISCARD)
	if not flight_cause.is_empty():
		if LogPlace.same(stack_to, discard):
			change.legs = [_leg(stack, change.from, discard, flight_cause, false, true)]
		else:
			change.legs = [_leg(stack.slice(0, 1), change.from, stack_to, flight_cause, false, true),
					_leg(stack.slice(1), change.from, discard, flight_cause, false, true)]
	change.card = stack[0] if not stack.is_empty() else {}
	change.zone = zone_idx
	return change


## `destroyed`, the top card of `pid`'s zone `zone_idx`, was destroyed by
## `cause` (it left through a LEAVE change, which flew it). `was_replaced`:
## a replacement effect sent it elsewhere instead (10.2.1.3), so nothing
## is reported. `log_token`: the destroy's line, or {}.
static func destroy(pid: int, destroyed: Dictionary, zone_idx: int, cause: DestructionEngine.Cause,
		was_replaced: bool, log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.DESTROY, pid)
	change.cards = [destroyed]
	change.from = LogPlace.location(pid, LogPlace.AREA_ZONE, zone_idx)
	change.log_tokens = _tokens([log_token])
	change.card = destroyed
	change.zone = zone_idx
	change.destroy_cause = cause
	change.replaced = was_replaced
	return change


## One log line of a replaced destroy (10.2.1.3): `replaced_card`, the top
## card of `pid`'s zone `zone_idx`, would have been destroyed by `cause`,
## but its replacement effect sent it to the deck bottom instead.
## DestructionEngine settles its "would be …" line before the leave and its
## replacement line after it, inside the "would be …" entry's log scope
## (two levels: hunterdurbin/godzilla-sim-issue-tracker#123 row 28), then
## the replaced `destroy` itself (its signal). Nothing is reported, nothing
## signals (`line_only`).
static func replaced_destroy_line(pid: int, replaced_card: Dictionary, zone_idx: int,
		cause: DestructionEngine.Cause, log_token: Dictionary) -> Change:
	var change := destroy(pid, replaced_card, zone_idx, cause, true, log_token)
	change.line_only = true
	return change


## A Move: `moved` (top card first) went from `pid`'s zone `from_idx` to
## `to_idx` (on it, or under its card). `discarded`: cards the Move sent to
## the discard pile with it (the cards under a card moved under another,
## EnterZone.move_under).
static func zone_move(pid: int, moved: Array, from_idx: int, to_idx: int, log_token: Dictionary,
		discarded: Array = []) -> Change:
	var change := _make(ChangeFinish.Kind.ZONE_MOVE, pid)
	change.cards = moved
	change.from = LogPlace.location(pid, LogPlace.AREA_ZONE, from_idx)
	change.to = LogPlace.location(pid, LogPlace.AREA_ZONE, to_idx)
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg(moved, change.from, change.to, CardFlight.CAUSE_MOVE),
			_leg(discarded, change.from, LogPlace.location(pid, LogPlace.AREA_DISCARD),
					CardFlight.CAUSE_EFFECT_DISCARD, false, true)]
	change.zone_moves = [_zone_moved(moved, from_idx, to_idx)]
	return change


## `pid`'s zones `zone_a` and `zone_b` swapped stacks: `now_at_b` came
## from zone_a, `now_at_a` from zone_b (top cards first).
static func swap(pid: int, zone_a: int, zone_b: int, now_at_b: Array, now_at_a: Array,
		log_list: Array[Dictionary]) -> Change:
	var change := _make(ChangeFinish.Kind.SWAP, pid)
	var at_a := LogPlace.location(pid, LogPlace.AREA_ZONE, zone_a)
	var at_b := LogPlace.location(pid, LogPlace.AREA_ZONE, zone_b)
	change.cards = now_at_b + now_at_a
	change.from = at_a
	change.to = at_b
	change.log_tokens = _tokens(log_list)
	change.legs = [_leg(now_at_b, at_a, at_b, CardFlight.CAUSE_MOVE),
			_leg(now_at_a, at_b, at_a, CardFlight.CAUSE_MOVE)]
	change.zone_moves = [_zone_moved(now_at_b, zone_a, zone_b), _zone_moved(now_at_a, zone_b, zone_a)]
	return change


## `placed` went from `cards_from` under the card at `under` (a zone or
## the monster) of its side's player. Under a card is public: it flies
## face up; from {} (no known origin) it flies nothing.
static func place_under(pid: int, placed: Array, cards_from: Dictionary, under: Dictionary,
		log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.PLACE_UNDER, pid)
	change.cards = placed
	change.from = cards_from
	change.to = under
	change.log_tokens = _tokens([log_token])
	change.legs = _legs_from(placed, cards_from, under, CardFlight.CAUSE_PLACE_UNDER, true)
	return change


## The whole stack of `pid`'s zone `zone_idx` (top card first) went under
## the strategy card at `under` (a strategy zone), keeping it stacked
## (GLOSSARY: Place under a strategy card; EBP05-058): neither a Move nor a
## Leave, so nothing is reported, and a token goes too.
static func place_under_strategy(pid: int, zone_idx: int, stack: Array, under: Dictionary,
		log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.PLACE_UNDER_STRATEGY, pid)
	change.cards = stack
	change.from = LogPlace.location(pid, LogPlace.AREA_ZONE, zone_idx)
	change.to = under
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg(stack, change.from, under, CardFlight.CAUSE_PLACE_UNDER_STRATEGY)]
	return change


## `left` left `pid`'s strategy zone `strategy_idx` for `card_to` (the
## discard pile, or under a zone card), flying as `flight_cause`.
## `discarded`: it went to the discard pile (no interceptor took it), which
## the strategy-discarded watchers see. `group`: the caller's flight group
## (CardFlight.new_group) when its operation settles several strategy
## cards one at a time (the 7.2.3 start-phase clear); -1: its own.
static func strategy_left(pid: int, left: Dictionary, strategy_idx: int, card_to: Dictionary,
		flight_cause: String, discarded: bool, log_token: Dictionary, group: int = -1) -> Change:
	var change := _make(ChangeFinish.Kind.STRATEGY_LEFT, pid)
	change.cards = [left]
	change.from = LogPlace.location(pid, LogPlace.AREA_STRATEGY, strategy_idx)
	change.to = card_to
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg([left], change.from, card_to, flight_cause, false, true)]
	change.flight_group = group
	change.card = left
	change.strategy_discarded = discarded
	return change


## `discarded` left `pid`'s hand for the discard pile, by `cause`,
## flying as `flight_cause`. `log_token`: an effect's line, or {}.
static func hand_discard(pid: int, discarded: Array[Dictionary], cause: CardMover.DiscardCause,
		flight_cause: String, log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.HAND_DISCARD, pid)
	change.cards = discarded
	change.from = LogPlace.location(pid, LogPlace.AREA_HAND)
	change.to = LogPlace.location(pid, LogPlace.AREA_DISCARD)
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg(discarded, change.from, change.to, flight_cause)]
	change.discard_cause = cause
	return change


## Hand / deck / discard pile traffic (and the Burst card, from the
## invading monster to the discard pile, 12.5.2.1): `moved` went from
## `cards_from` to `cards_to`, flying as `flight_cause` (face up when
## `revealed`); from {} (no known origin) it flies nothing. It reports
## nothing, whatever the areas: a return from the discard pile that its
## watchers see is `return_from_discard`.
static func pile(moved: Array, cards_from: Dictionary, cards_to: Dictionary, flight_cause: String,
		log_token: Dictionary = {}, revealed: bool = false) -> Change:
	var side := LogPlace.side_of(cards_to) if not cards_to.is_empty() else LogPlace.side_of(cards_from)
	var change := _make(ChangeFinish.Kind.PILE, side)
	change.cards = moved
	change.from = cards_from
	change.to = cards_to
	change.log_tokens = _tokens([log_token])
	change.legs = _legs_from(moved, cards_from, cards_to, flight_cause, revealed)
	return change


## `stack` went from `cards_from` to `pid`'s discard pile with no Leave
## (the cards under a zone card, a stack under a strategy card, an illegal
## card in a strategy zone: 11.4.1), a token
## removed from the game instead (9.1.4.2), flying as `flight_cause`; from
## {} (no known place) it flies nothing. Reports nothing (PILE).
## `log_token`: the discard's line, or {}; a stack of tokens only logs
## nothing, whatever the line: none of it reaches the discard pile.
static func stack_discarded(pid: int, stack: Array, cards_from: Dictionary, flight_cause: String,
		log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.PILE, pid)
	change.cards = stack
	change.from = cards_from
	change.to = LogPlace.location(pid, LogPlace.AREA_DISCARD)
	if not CardMover.discarded_of(stack).is_empty():
		change.log_tokens = _tokens([log_token])
	var face_up := false  # not KEY_REVEALED, as the stack always flew (fly_leaving)
	var tokens_leave := true  # a token is removed from the game (CardFlight.fly_leaving)
	change.legs = _legs_from(stack, cards_from, change.to, flight_cause, face_up, tokens_leave)
	return change


## `returned` went from `pid`'s discard pile to their hand by an effect: a
## return from the discard pile, which its watchers see (PILE). The pile is
## public, so the cards fly face up (CAUSE_ADD_TO_HAND). `cards_from`: where
## they flew from, the discard pile or where a search took them out earlier
## (CardMover.take_origin); {} (no known origin) flies nothing (`pile`),
## the return is still reported. `log_token`: the return's line.
static func return_from_discard(pid: int, returned: Array, cards_from: Dictionary, log_token: Dictionary) -> Change:
	var change := pile(returned, cards_from, LogPlace.location(pid, LogPlace.AREA_HAND), CardFlight.CAUSE_ADD_TO_HAND,
			log_token, true)
	change.returned_from_discard = true
	return change


## `put` went from `cards_from` onto `pid`'s deck, flying as
## `flight_cause` (face up when `revealed`); `then_shuffled`: the deck was
## shuffled after. With no cards it is the shuffle alone ("then shuffle
## your deck" happens either way: a deck search's, an empty return).
static func deck_put(pid: int, put: Array, cards_from: Dictionary, flight_cause: String,
		log_token: Dictionary, then_shuffled: bool = false, revealed: bool = false) -> Change:
	var change := _make(ChangeFinish.Kind.DECK_PUT, pid)
	change.cards = put
	change.from = cards_from
	change.to = LogPlace.location(pid, LogPlace.AREA_DECK)
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg(put, cards_from, change.to, flight_cause, revealed)]
	change.shuffled = then_shuffled
	return change


## `pid`'s deck was shuffled with no card put on it (a deck
## search's, a prevented discard return's): a DECK_PUT of no cards, which
## logs only the shuffle and flies only its CAUSE_DECK_SHUFFLE (no new kind).
## `found`: the card a deck search took ({} for none).
static func deck_shuffle(pid: int, found: Dictionary = {}) -> Change:
	var change := deck_put(pid, [], {}, CardFlight.CAUSE_DECK_SHUFFLE, {}, true)
	change.found_id = str(found.get("id", ""))
	return change


## `pid` drew `drawn`. `effect_draw`: an effect's draw (the draw watchers
## see it, naming the effect controller's card); false for a rule's.
static func draw(pid: int, drawn: Array[Dictionary], effect_draw: bool) -> Change:
	var change := _make(ChangeFinish.Kind.DRAW, pid)
	change.cards = drawn
	change.from = LogPlace.location(pid, LogPlace.AREA_DECK)
	change.to = LogPlace.location(pid, LogPlace.AREA_HAND)
	change.log_tokens = [GameLog.cards_drawn(pid, drawn.size())]
	change.legs = [_leg(drawn, change.from, change.to, CardFlight.CAUSE_DRAW)]
	change.by_effect = effect_draw
	return change


## `shown` were revealed where they are, at `at` (5.10.1).
static func reveal(shown: Array, at: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.REVEAL, LogPlace.side_of(at))
	change.cards = shown
	change.from = at
	change.to = at
	change.legs = [_leg(shown, at, at, CardFlight.CAUSE_REVEAL, true)]
	return change


## `shown`, the card of an ability now resolving, was shown where it sits,
## `at` (a public board place; its side is the change's player), and stays
## there (CardFlight CAUSE_ACTIVATE, from = to;
## CheckTiming.open_ability_entry). Not a reveal (5.10.1: it shows no
## hidden card) and no change of place: no line, report or crush.
## `set_off_by_play`: its card's own play set the ability off (the leg's
## `by_play`).
static func activation(shown: Dictionary, at: Dictionary, set_off_by_play: bool) -> Change:
	var change := _make(ChangeFinish.Kind.ACTIVATION, LogPlace.side_of(at))
	change.cards = [shown]
	change.from = at
	change.to = at
	var leg := _leg([shown], at, at, CardFlight.CAUSE_ACTIVATE)
	leg.by_play = set_off_by_play
	change.legs = [leg]
	return change


## `pid`'s Rage went rage_before → rage_after; its rage cards fly as
## `flight_cause` (a CardFlight rage cause). `log_token`: the line.
static func rage(pid: int, rage_before: int, rage_after: int, flight_cause: String, log_token: Dictionary) -> Change:
	var change := _make(ChangeFinish.Kind.RAGE, pid)
	var stack := LogPlace.location(pid, LogPlace.AREA_RAGE)
	var supply := LogPlace.location(pid, LogPlace.AREA_RAGE_SUPPLY)
	var onto: bool = CardFlight.RAGE_ONTO_STACK.get(flight_cause, rage_after > rage_before)
	if not CardFlight.RAGE_ONTO_STACK.has(flight_cause):
		push_error("[ChangeFinish] '%s' is not a rage cause" % flight_cause)
	var rage_cards: Array = []
	for i in range(absi(rage_after - rage_before)):
		rage_cards.append(CardFlight.RAGE_CARD_ID)
	change.cards = rage_cards
	change.from = supply if onto else stack
	change.to = stack if onto else supply
	change.log_tokens = _tokens([log_token])
	change.legs = [_leg(rage_cards, change.from, change.to, flight_cause)]
	change.old_rage = rage_before
	change.new_rage = rage_after
	return change


## A monster step's flight (the kind table's `flies_monster_stack`): the
## monster's whole `stack`, read at settle, from its zone to `dest`.
func monster_stack_leg(stack: Array, dest: Dictionary) -> Leg:
	return _leg(stack, from, dest, monster_flight_cause)


static func _tokens(given: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for token in given:
		if not token.is_empty():
			out.append(token)
	return out
