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
##   from, to: LogPlace locations ({"side", "area", "index"}); an
##             AREA_MONSTER index is the zone (0-7) the monster left or
##             reached, since a monster flight is one step of a move
##   cause:    one of CAUSES — what the board animates it as
##   group:    the engine operation that sent it; flights sharing a group fly
##             together (row 10)
##   revealed: present (true) only for cards both players may see wherever
##             they go: a reveal (5.10.1) and the moves of a revealed card
##             (`for_viewer` keeps their ids; the board flies them face up)
##   by_play:  present (true) only on a CAUSE_ACTIVATE whose ability its own
##             card's play set off (an <Enter>, a strategy card's placement
##             text): that play's Showcase already showed the card, so the
##             board shows the activation no Showcase of its own
##             (hunterdurbin/godzilla-sim-issue-tracker#239 row 24)

const KEY_CARD_IDS := "card_ids"
const KEY_FROM := "from"
const KEY_TO := "to"
const KEY_CAUSE := "cause"
const KEY_GROUP := "group"
const KEY_REVEALED := "revealed"
const KEY_BY_PLAY := "by_play"

## What moved the cards. The board maps each cause to an animation kind; a
## unit check (tests/unit/board/test_flight_coverage.gd) fails on a cause
## with none (row 7). The engine emits every one; the Animations track's
## tickets each named theirs (row 16; the deck and remaining causes:
## hunterdurbin/godzilla-sim-issue-tracker#248).
const CAUSE_DRAW := "draw"  # deck → hand: start-phase draw, effect draws, end-phase refill
# hand → discard pile, all from CardMover.discard_from_hand
# (hunterdurbin/godzilla-sim-issue-tracker#243):
const CAUSE_RAGE_DISCARD := "rage_discard"  # the Gain Rage action's card (8.4.1)
const CAUSE_INVADE_DISCARD := "invade_discard"  # the invasion cost (8.6.1)
# an effect's discard, either seat's effect (also the cards under a zone
# card, CardMover.send_cards_under_top_to_discard):
const CAUSE_EFFECT_DISCARD := "effect_discard"
# Field moves: the cards stay on the field, and a stack flies together
# (hunterdurbin/godzilla-sim-issue-tracker#246):
const CAUSE_MOVE := "move"  # a Move (GLOSSARY): zone → zone, under a zone card, a swap; a strategy card put under a zone card
const CAUSE_ADVANCE := "advance"  # one zone of an invading monster's advance (5.13.1); past zone 8, into the opponent's zone 8
const CAUSE_RETREAT := "retreat"  # one zone of a retreat (5.13.2), or a counter retreat's jump (5.15.1.1)
const CAUSE_MONSTER_MOVE := "monster_move"  # a monster moved straight to a zone ("move vertically")
const CAUSE_PLACE_UNDER_STRATEGY := "place_under_strategy"  # a zone's stack placed under a strategy card (EBP05-058)
## Plays (EnterZone; hunterdurbin/godzilla-sim-issue-tracker#244): a battle
## card or token into a zone (from the hand, deck, discard pile or under a
## strategy card; Evolve from the deck; a token from nowhere, `from` = {}),
## a strategy card into a strategy zone, a monster card onto the invading
## monster (from the hand, or the monster deck: an effect play or the
## counter rank-up).
const CAUSE_PLAY_BATTLE := "play_battle"
const CAUSE_PLAY_STRATEGY := "play_strategy"
const CAUSE_PLAY_MONSTER := "play_monster"
## A resolving ability's card, from = to = where it sits
## (CheckTiming.open_ability_entry;
## hunterdurbin/godzilla-sim-issue-tracker#244). The engine emits every one;
## one its card's own play set off is marked KEY_BY_PLAY, and the board
## plays that one as no flight (FlightQueue;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 24).
const CAUSE_ACTIVATE := "activate"
# Field → wherever the card really goes, the cards under it with it
# (hunterdurbin/godzilla-sim-issue-tracker#245). The three destroys fly from
# LeaveZone (its top card to a replacement's redirect, the rest to the
# discard pile) and DestructionEngine (a strategy card, to the discard pile
# or under an intercepting zone card):
const CAUSE_OVERLOAD := "overload"  # 11.5, at placement (ADR 0001)
const CAUSE_CRUSH := "crush"  # 11.3, any phase
# an effect's <Destroy>, battle or strategy card, and a replacement's
# redirect (EBP03-052: the cards under it → hand):
const CAUSE_DESTROY := "destroy"
const CAUSE_STRATEGY_CLEAR := "strategy_clear"  # the 7.2.3 start-phase discard, one group
const CAUSE_BURST_DISCARD := "burst_discard"  # 12.5.2.1: the Burst card, from the monster stack
# Rage cards (GLOSSARY), all from RageMover
# (hunterdurbin/godzilla-sim-issue-tracker#247; `fly_rage_cards`):
const CAUSE_RAGE_INCREASE := "rage_increase"  # supply → rage stack: a Rage increase (Gain Rage, a monster play, an effect)
const CAUSE_RAGE_DECREASE := "rage_decrease"  # rage stack → supply: an effect's decrease
const CAUSE_RAGE_RESET := "rage_reset"  # rage stack → supply: the start-phase reset (7.2.4)
# Deck and remaining flights (hunterdurbin/godzilla-sim-issue-tracker#248).
# A card a primitive took out of an area for a later one to put somewhere
# (a deck search, the top of the deck, a hand card taken) flies from the
# area it was taken from (CardMover.take_origin):
const CAUSE_ADD_TO_HAND := "add_to_hand"  # an effect adds it to a hand, not a draw: a deck search, the discard pile, a revealed card
const CAUSE_DECK_MOVE := "deck_move"  # put on the top or bottom of a deck: from a hand, the discard pile, a zone (a Leave)
const CAUSE_SHUFFLE_IN := "shuffle_in"  # shuffled into a deck (a hand, revealed cards); a CAUSE_DECK_SHUFFLE follows
const CAUSE_DECK_REFILL := "deck_refill"  # the whole discard pile into the deck: an empty deck's draw, or an effect's
## The deck is shuffled: no card travels (`card_ids` empty, from = to = the
## deck); the board jostles the deck (`emit_deck_shuffle`).
const CAUSE_DECK_SHUFFLE := "deck_shuffle"
const CAUSE_PLACE_UNDER := "place_under"  # put under a zone card or the monster from off the field (the discard pile, a hand, a deck, the monster deck)
## A token leaving the zones is removed from the game (9.1.4.2): `to` = {},
## the board fades it out where it was (`fly_leaving`).
const CAUSE_REMOVE_FROM_GAME := "remove_from_game"
## "Reveal" (5.10.1): from = to = where the card is (or the area it was
## taken from), always `revealed`; the board flips it in place.
const CAUSE_REVEAL := "reveal"
const CAUSE_ILLEGAL_CARD := "illegal_card"  # 11.4: an illegal card to the discard pile, from a zone or a strategy zone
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
	CAUSE_MOVE, CAUSE_ADVANCE, CAUSE_RETREAT, CAUSE_MONSTER_MOVE, CAUSE_PLACE_UNDER_STRATEGY,
	CAUSE_PLAY_BATTLE, CAUSE_PLAY_STRATEGY, CAUSE_PLAY_MONSTER, CAUSE_ACTIVATE,
	CAUSE_OVERLOAD, CAUSE_CRUSH, CAUSE_DESTROY, CAUSE_STRATEGY_CLEAR, CAUSE_BURST_DISCARD,
	CAUSE_RAGE_INCREASE, CAUSE_RAGE_DECREASE, CAUSE_RAGE_RESET,
	CAUSE_ADD_TO_HAND, CAUSE_DECK_MOVE, CAUSE_SHUFFLE_IN, CAUSE_DECK_REFILL, CAUSE_DECK_SHUFFLE,
	CAUSE_PLACE_UNDER, CAUSE_REMOVE_FROM_GAME, CAUSE_REVEAL, CAUSE_ILLEGAL_CARD,
]


static func make(card_ids: Array, from: Dictionary, to: Dictionary, cause: String, group: int,
		revealed: bool = false, by_play: bool = false) -> Dictionary:
	if not CAUSES.has(cause):
		push_error("[CardFlight] Unknown cause '%s'" % cause)
	var ids: Array[String] = []
	for id: Variant in card_ids:
		ids.append(str(id))
	var flight := {KEY_CARD_IDS: ids, KEY_FROM: from.duplicate(), KEY_TO: to.duplicate(),
			KEY_CAUSE: cause, KEY_GROUP: group}
	if revealed or cause == CAUSE_REVEAL:
		flight[KEY_REVEALED] = true
	if by_play:
		flight[KEY_BY_PLAY] = true
	return flight


## Emit one flight of `cards` (Dictionaries or ids) on `events`, as its own
## group, or as part of `group` (`new_group`) when one operation sends
## several flights that fly together (row 10: a destroyed card and the cards
## under it, the start-phase strategy clear, a swap). `revealed`: both
## players may see the cards (KEY_REVEALED); `by_play`: an activation its
## card's own play set off (KEY_BY_PLAY). Nothing flies for an empty
## `cards` or a null bus (a bare test session).
static func emit(events: GameEvents, cards: Array, from: Dictionary, to: Dictionary, cause: String,
		group: int = -1, revealed: bool = false, by_play: bool = false) -> void:
	if events == null or cards.is_empty():
		return
	var ids: Array = []
	for card: Variant in cards:
		ids.append(str((card as Dictionary).get("id", "")) if card is Dictionary else str(card))
	events.card_flight.emit(make(ids, from, to, cause, group if group >= 0 else events.next_flight_group(),
			revealed, by_play))


## Emit the cards of a stack leaving `from` for `to` (`cause`), as part of
## `group`: a token goes nowhere instead — it is removed from the game
## (9.1.4.2, CAUSE_REMOVE_FROM_GAME, `to` = {}) — in the same group.
static func fly_leaving(events: GameEvents, stack: Array, from: Dictionary, to: Dictionary, cause: String,
		group: int = -1) -> void:
	if events == null:
		return
	var kept: Array = []
	var tokens: Array = []
	for card: Dictionary in stack:
		(tokens if PlayerState.is_token(card) else kept).append(card)
	if group < 0 and not kept.is_empty() and not tokens.is_empty():
		group = events.next_flight_group()
	emit(events, kept, from, to, cause, group)
	emit(events, tokens, from, {}, CAUSE_REMOVE_FROM_GAME, group)


## Emit the shuffle of seat `player_id`'s deck (CAUSE_DECK_SHUFFLE): no card
## travels, the board jostles the deck. Its own group, after whatever flew
## into the deck before it.
static func emit_deck_shuffle(events: GameEvents, player_id: int) -> void:
	if events == null:
		return
	var deck := LogPlace.location(player_id, LogPlace.AREA_DECK)
	events.card_flight.emit(make([], deck, deck, CAUSE_DECK_SHUFFLE, events.next_flight_group()))


## A group for the flights of one engine operation (`emit`'s `group`); -1
## (each its own) with no bus.
static func new_group(events: GameEvents) -> int:
	return events.next_flight_group() if events else -1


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
## leaves and enters hidden areas, unrevealed, keeps its id only for the
## viewer whose hand it leaves or enters — the drawer sees its own draw, the opponent a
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
	if flight.get(KEY_REVEALED, false):
		return true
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
			str(d.get(KEY_CAUSE, "")), int(d.get(KEY_GROUP, -1)), bool(d.get(KEY_REVEALED, false)),
			bool(d.get(KEY_BY_PLAY, false)))
