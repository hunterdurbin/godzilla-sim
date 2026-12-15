class_name LeaveZone
extends EffectModule

## The one "card leaves a zone" operation (GLOSSARY: Leave), the mirror of
## EnterZone. A battle card in one of the eight zones goes to an area that is
## not a zone: the discard pile, the hand, or the top or bottom of the deck.
## Every engine path that takes a battle card out of a zone runs `leave(...)`:
## Destroy (after its replacement and protection checks), a replacement that
## sends the card to the deck bottom instead, effects that return a card to
## the deck, and the 11.4 illegal-card cleanup. Being put under the card in
## another zone keeps the card in play, so it is a Move
## (`EnterZone.move_under`), not a Leave. `leave` owns:
##   1. emptying the zone (the only `PlayerState.clear_zone(` caller besides
##      EnterZone's moves — scripts/tools/check_clear_zone_owner.py);
##   2. routing the top card to the destination; a token disappears instead
##      (9.1.4.1–9.1.4.2: a battle token may exist only in zones);
##   3. sending the cards under it to the discard pile, tokens banished (they
##      are not destroyed, 5.12.1.1);
##   4. submitting the top card's on_leave_play to standby — an
##      area-changing trigger, whatever the destination (10.6.4);
##   5. the card flights (CardFlight, ADR 0012) when the caller names a
##      cause: the top card to where it really went, the cards under it to
##      the discard pile, one group (a token flies nowhere).
## Destroy-specific parts (replacement effects, on_destroy, <Revenge>, the
## destroyed watchers) stay in DestructionEngine. Strategy-zone exits are not
## battle-zone leaves and stay where they are.
## `place_under_strategy` is the one way out of a zone that is no Leave
## (GLOSSARY: Place under a strategy card): it lives here because this
## module owns emptying a zone.

## Where the leaving card goes.
enum Destination { DISCARD, HAND, DECK_TOP, DECK_BOTTOM }

## The LogPlace area each destination is (the card flight's `to`).
const _AREA_BY_DESTINATION: Dictionary[Destination, String] = {
	Destination.DISCARD: LogPlace.AREA_DISCARD, Destination.HAND: LogPlace.AREA_HAND,
	Destination.DECK_TOP: LogPlace.AREA_DECK, Destination.DECK_BOTTOM: LogPlace.AREA_DECK,
}


func leave(player_id: int, zone_idx: int, destination: Destination,
		flight_cause: String = "") -> Dictionary:
	## The top card of `player_id`'s zone `zone_idx` leaves it for
	## `destination`, taking the cards under it out too (to the discard pile).
	## Logs the cards under it when the top card does not go to the discard
	## pile with them. Never prompts; fires on_leave_play, which only enters standby
	## (CheckTiming.submit). `flight_cause` (a CardFlight cause) flies the
	## stack (`_fly`); "" flies nothing — the deck-bottom return and the 11.4
	## cleanup have no animation yet (hunterdurbin/godzilla-sim-issue-tracker#248).
	## Returns the card that left, or {} (nothing happens) for an empty zone.
	var player := game_state.players[player_id]
	var top_card := player.get_zone_top_card(zone_idx)
	if top_card.is_empty():
		return {}
	var stack: Array = player.clear_zone(zone_idx)
	# 10.8.2: an effect of a non-continuous ability ends for each card leaving
	# for another area, covered ones included (a 5.19.1 doubling, EBP02-029;
	# a lasting modifier, EBP03-032).
	for card: Dictionary in stack:
		_end_effects_on_leaving(card)
	if destination == Destination.DISCARD:
		CardMover.banish_or_discard(player, stack)
	else:
		_send_top_card(player, top_card, destination)
		CardMover.banish_or_discard(player, stack.slice(1))
		var discarded := CardMover.discarded_of(stack.slice(1))
		if not discarded.is_empty():
			# The cards under it go to the discard pile (5.12.1.1; tokens are
			# banished): named, from a public area. The top card's line is
			# its caller's. The line names the effect controller and its card
			# (the card code moving it, docs/adr/0008), like the destroy line
			# (hunterdurbin/godzilla-sim-issue-tracker#141).
			h.log_message.emit(GameLog.effect_discarded_cards(check_timing.effect_controller_id,
					str(check_timing.effect_controller_card.get("id", "")), player_id, discarded, false))
	if not flight_cause.is_empty():
		_fly(player_id, zone_idx, stack, destination, flight_cause)
	dispatcher.trigger_leave_play(player_id, top_card, zone_idx)
	return top_card


func _fly(player_id: int, zone_idx: int, stack: Array, destination: Destination,
		cause: String) -> void:
	## The flights of a leaving stack (top card first), one group
	## (hunterdurbin/godzilla-sim-issue-tracker#239 row 10): the top card to
	## `destination` — where it really goes, a replacement's redirect
	## included — and the cards under it to the discard pile. Tokens fly
	## nowhere (9.1.4.2, 5.12.1.1).
	var from := LogPlace.location(player_id, LogPlace.AREA_ZONE, zone_idx)
	var discard := LogPlace.location(player_id, LogPlace.AREA_DISCARD)
	var group := CardFlight.new_group(events)
	if destination == Destination.DISCARD:
		CardFlight.emit(events, CardMover.discarded_of(stack), from, discard, cause, group)
	else:
		CardFlight.emit(events, CardMover.discarded_of(stack.slice(0, 1)), from,
				LogPlace.location(player_id, _AREA_BY_DESTINATION[destination]), cause, group)
		CardFlight.emit(events, CardMover.discarded_of(stack.slice(1)), from, discard, cause, group)


func _send_top_card(player: PlayerState, card: Dictionary, destination: Destination) -> void:
	## Put the leaving top card into its non-discard destination; a token
	## disappears instead (9.1.4.2).
	if PlayerState.is_token(card):
		return
	match destination:
		Destination.HAND:
			player.add_to_hand(card)
		Destination.DECK_TOP:
			player.put_on_deck_top(card)
		Destination.DECK_BOTTOM:
			player.put_on_deck_bottom(card)


func place_under_strategy(player_id: int, zone_idx: int, strategy_card: Dictionary) -> Array:
	## Place the whole stack of `player_id`'s zone `zone_idx` under
	## `strategy_card`, keeping it stacked (GLOSSARY: Place under a strategy
	## card; EBP05-058, hunterdurbin/godzilla-sim-issue-tracker#65 rows 2–3).
	## Neither a Move nor a Leave: no area-changing trigger enters standby,
	## and a token goes too. The cards leave the zones, so effects of
	## non-continuous abilities on them end (10.8.2). Never prompts, fires
	## nothing. Returns the placed stack (top first), or [] for an empty zone.
	var player := game_state.players[player_id]
	if not player.zone_has_cards(zone_idx):
		return []
	var stack: Array = player.clear_zone(zone_idx)
	for card: Dictionary in stack:
		_end_effects_on_leaving(card)
	player.place_stack_under_strategy(str(strategy_card.get("id", "")), stack)
	return stack


static func _end_effects_on_leaving(card: Dictionary) -> void:
	## 10.8.2: the effects of non-continuous abilities on a card leaving the
	## zones end — a 5.19.1 doubling and a lasting modifier.
	ValueChange.end_on_leaving_the_zones(card)
	LastingModifier.end_on_leaving_the_zones(card)
