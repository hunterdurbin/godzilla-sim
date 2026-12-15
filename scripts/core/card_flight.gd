class_name CardFlight
extends RefCounted

## A **card flight** (GLOSSARY): cards one engine operation moved from one
## place to another, as the board animates it (ADR 0012,
## hunterdurbin/godzilla-sim-issue-tracker#239 rows 2, 9, 10). The engine's
## zone-mutation primitives emit one on `GameEvents.card_flight` (`emit`);
## card scripts never do, since they never mutate zones. The engine never
## waits for it: the board queues flights and plays them behind the engine.
##
## A flight is a Dictionary, so it rides the state envelope and the replay
## as-is:
##   card_ids: Array[String] — instance ids, in the order they fly; "" is a
##             card this viewer may not see (`for_viewer`)
##   from, to: LogPlace locations ({"side", "area", "index"})
##   cause:    one of CAUSES — what the board animates it as
##   group:    the engine operation that sent it; flights sharing a group fly
##             together (row 10)

const KEY_CARD_IDS := "card_ids"
const KEY_FROM := "from"
const KEY_TO := "to"
const KEY_CAUSE := "cause"
const KEY_GROUP := "group"

## What moved the cards. The board maps each cause to an animation kind; a
## unit check (tests/unit/board/test_flight_coverage.gd) fails on a cause
## with none (row 7). DRAW, the three hand discards and the three rage
## causes are emitted so far: the other names are provisional, and the
## track's later tickets that emit them own their final names (row 16).
const CAUSE_DRAW := "draw"  # deck → hand: start-phase draw, effect draws, end-phase refill
# hand → discard pile, all from CardMover.discard_from_hand
# (hunterdurbin/godzilla-sim-issue-tracker#243):
const CAUSE_RAGE_DISCARD := "rage_discard"  # the Gain Rage action's card (8.4.1)
const CAUSE_INVADE_DISCARD := "invade_discard"  # the invasion cost (8.6.1)
const CAUSE_EFFECT_DISCARD := "effect_discard"  # an effect's discard, either seat's effect
const CAUSE_PLAY_BATTLE := "play_battle"
const CAUSE_PLAY_STRATEGY := "play_strategy"
const CAUSE_PLAY_MONSTER := "play_monster"
const CAUSE_ACTIVATE := "activate"
const CAUSE_OVERLOAD := "overload"
const CAUSE_CRUSH := "crush"
const CAUSE_DESTROY := "destroy"
const CAUSE_STRATEGY_CLEAR := "strategy_clear"
const CAUSE_FIELD_MOVE := "field_move"
# Rage cards (GLOSSARY), all from RageMover
# (hunterdurbin/godzilla-sim-issue-tracker#247; `fly_rage_cards`):
const CAUSE_RAGE_INCREASE := "rage_increase"  # supply → rage stack: a Rage increase (Gain Rage, a monster play, an effect)
const CAUSE_RAGE_DECREASE := "rage_decrease"  # rage stack → supply: an effect's decrease
const CAUSE_RAGE_RESET := "rage_reset"  # rage stack → supply: the start-phase reset (7.2.4)
const CAUSE_DECK_REFILL := "deck_refill"
const CAUSE_DECK_MOVE := "deck_move"
## The id each rage card of a flight flies as: rage cards are a game aid
## with no instance (3.4.2.1), all alike, and public.
const RAGE_CARD_ID := "rage"
## The rage causes, and whether each puts cards onto the stack (else it
## takes them off).
const RAGE_ONTO_STACK: Dictionary[String, bool] = {
	CAUSE_RAGE_INCREASE: true, CAUSE_RAGE_DECREASE: false, CAUSE_RAGE_RESET: false,
}
const CAUSES: Array[String] = [
	CAUSE_DRAW, CAUSE_RAGE_DISCARD, CAUSE_INVADE_DISCARD, CAUSE_EFFECT_DISCARD,
	CAUSE_PLAY_BATTLE, CAUSE_PLAY_STRATEGY, CAUSE_PLAY_MONSTER, CAUSE_ACTIVATE,
	CAUSE_OVERLOAD, CAUSE_CRUSH, CAUSE_DESTROY, CAUSE_STRATEGY_CLEAR, CAUSE_FIELD_MOVE,
	CAUSE_RAGE_INCREASE, CAUSE_RAGE_DECREASE, CAUSE_RAGE_RESET, CAUSE_DECK_REFILL, CAUSE_DECK_MOVE,
]


static func make(card_ids: Array, from: Dictionary, to: Dictionary, cause: String, group: int) -> Dictionary:
	if not CAUSES.has(cause):
		push_error("[CardFlight] Unknown cause '%s'" % cause)
	var ids: Array[String] = []
	for id: Variant in card_ids:
		ids.append(str(id))
	return {KEY_CARD_IDS: ids, KEY_FROM: from.duplicate(), KEY_TO: to.duplicate(),
			KEY_CAUSE: cause, KEY_GROUP: group}


## Emit one flight of `cards` (Dictionaries or ids) on `events`, as its own
## group. Nothing flies for an empty `cards` or a null bus (a bare test
## session).
static func emit(events: GameEvents, cards: Array, from: Dictionary, to: Dictionary, cause: String) -> void:
	if events == null or cards.is_empty():
		return
	var ids: Array = []
	for card: Variant in cards:
		ids.append(str((card as Dictionary).get("id", "")) if card is Dictionary else str(card))
	events.card_flight.emit(make(ids, from, to, cause, events.next_flight_group()))


## Emit the draw of `cards` by seat `player_id`: deck → hand, one group.
## Every draw primitive calls it (the start-phase draw, the end-phase
## refill, CardMover.draw_cards).
static func emit_draw(events: GameEvents, player_id: int, cards: Array) -> void:
	emit(events, cards, LogPlace.location(player_id, LogPlace.AREA_DECK),
			LogPlace.location(player_id, LogPlace.AREA_HAND), CAUSE_DRAW)


## Emit `amount` rage cards of seat `player_id` as one group: onto its
## rage stack from its supply for CAUSE_RAGE_INCREASE, off the stack back
## to the supply for a decrease or the reset. RageMover (the one Rage
## writer) calls it for every change; nothing flies for `amount` <= 0.
static func fly_rage_cards(events: GameEvents, player_id: int, amount: int, cause: String) -> void:
	if not RAGE_ONTO_STACK.has(cause):
		push_error("[CardFlight] '%s' is not a rage cause" % cause)
		return
	var cards: Array = []
	for i in range(amount):
		cards.append(RAGE_CARD_ID)
	var stack := LogPlace.location(player_id, LogPlace.AREA_RAGE)
	var supply := LogPlace.location(player_id, LogPlace.AREA_RAGE_SUPPLY)
	if RAGE_ONTO_STACK[cause]:
		emit(events, cards, supply, stack, cause)
	else:
		emit(events, cards, stack, supply, cause)


## The flight as `viewer` (a seat; -1 for none) receives it: a card that
## leaves and enters hidden areas keeps its id only for the viewer whose
## hand it leaves or enters — the drawer sees its own draw, the opponent a
## blank (hunterdurbin/godzilla-sim-issue-tracker#239 row 9; the log's rule,
## GameLog.for_broadcast). Returns a copy.
static func for_viewer(flight: Dictionary, viewer: int) -> Dictionary:
	var out := flight.duplicate(true)
	if _visible_to(flight, viewer):
		return out
	var blanks: Array[String] = []
	blanks.resize((out[KEY_CARD_IDS] as Array).size())
	blanks.fill("")
	out[KEY_CARD_IDS] = blanks
	return out


static func _visible_to(flight: Dictionary, viewer: int) -> bool:
	var from: Dictionary = flight.get(KEY_FROM, {})
	var to: Dictionary = flight.get(KEY_TO, {})
	if not LogPlace.is_hidden_area(from) or not LogPlace.is_hidden_area(to):
		return true
	for loc: Dictionary in [from, to]:
		if LogPlace.area_of(loc) == LogPlace.AREA_HAND and LogPlace.side_of(loc) == viewer and viewer >= 0:
			return true
	return false


## A flight decoded off the wire or a replay file: ints restored (JSON turns
## them into floats), ids as strings. {} for anything that isn't a flight.
static func from_wire(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var d: Dictionary = raw
	if not (d.get(KEY_CARD_IDS) is Array and d.get(KEY_FROM) is Dictionary and d.get(KEY_TO) is Dictionary) \
			or not CAUSES.has(str(d.get(KEY_CAUSE, ""))):
		return {}
	var from: Dictionary = d[KEY_FROM]
	var to: Dictionary = d[KEY_TO]
	return make(d[KEY_CARD_IDS],
			LogPlace.location(LogPlace.side_of(from), LogPlace.area_of(from), LogPlace.index_of(from)),
			LogPlace.location(LogPlace.side_of(to), LogPlace.area_of(to), LogPlace.index_of(to)),
			str(d.get(KEY_CAUSE, "")), int(d.get(KEY_GROUP, -1)))
