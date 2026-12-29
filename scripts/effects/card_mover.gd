class_name CardMover
extends EffectModule

## Card traffic between hand / deck / discard / zones: prompt-driven
## searches and discards, plays from discard/hand/deck, tokens, evolution,
## zone-stack manipulation, and the add-to-hand logging helpers.


# Monotonic serial for per-copy token instance ids ("EBP02-T03_tok_1").
# Deterministic across a match: tokens are only created by the authoritative
# engine, in resolution order.
var _token_serial: int = 0

## Where each card a primitive took out of an area, for a later primitive to
## put somewhere, came from: instance id → LogPlace location (`_note_taken`,
## read and forgotten by `take_origin`: every primitive that puts the card
## somewhere, EnterZone's plays included, so no entry outlives its card's
## time out of the areas). A deck search, the top of a deck, a hand card
## taken, a discard search: the card flight that puts it somewhere flies
## from there (CardFlight; hunterdurbin/godzilla-sim-issue-tracker#248).
## Not game state: only where a flight leaves from.
var _taken_from: Dictionary[String, Dictionary] = {}
## The card an effect play is asking its player a zone for (card_asking_zone).
var _card_asking_zone: Dictionary = {}

## Why cards leave the hand for the discard pile (discard_from_hand).
enum DiscardCause {
	## The Gain Rage action (5.12); the action's log line names the card.
	GAIN_RAGE,
	## The invasion cost (5.14); the Invade log line names the card. Only
	## this cause fires the card's on_discarded_for_invasion.
	INVASION_COST,
	## An effect; logged as one line attributed to the active effect.
	EFFECT,
}


# --- Reshuffles ---

func watch_players() -> void:
	## Log every discard-pile reshuffle (PlayerState.discard_reshuffled):
	## an empty-deck draw's and shuffle_discard_into_deck's alike. Called
	## once the match's PlayerStates exist (EffectHandler.setup, and
	## MatchFactory.setup_from_save after it restores them); idempotent.
	for player in game_state.players:
		var on_reshuffled := _log_reshuffle.bind(player.player_id)
		if not player.discard_reshuffled.is_connected(on_reshuffled):
			player.discard_reshuffled.connect(on_reshuffled)


func _log_reshuffle(moved_cards: Array, player_id: int) -> void:
	## Discard pile (public) → deck: named for both players, as a clickable
	## snapshot of what was shuffled in. Settles one shuffled DECK_PUT
	## (ChangeFinish, ADR 0013): the line, the pile flying into the deck
	## (CardFlight.CAUSE_DECK_REFILL, one group), then the deck's shuffle,
	## its own line under that one.
	var ids: Array = []
	for card: Dictionary in moved_cards:
		ids.append(CardUtils.base_id(card))
	change_finish.settle(ChangeFinish.Change.deck_put(player_id, moved_cards,
			LogPlace.location(player_id, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DECK_REFILL,
			GameLog.effect_shuffled_discard_into_deck(player_id, ids), true))


# --- Mill ---

func mill(player_id: int, count: int, flight_cause: String = CardFlight.CAUSE_EFFECT_DISCARD) -> Array[Dictionary]:
	## Send the top `count` cards of a player's deck to the discard pile
	## (PlayerState.mill_cards, no reshuffle) and fly them deck → discard pile
	## (`flight_cause`: an effect's mill, or the invasion cost's
	## CAUSE_INVADE_DISCARD): one PILE change settled (ChangeFinish). Logs
	## nothing: the caller's line names them. Returns the milled cards, top
	## first.
	var milled := game_state.players[player_id].mill_cards(count)
	change_finish.settle(ChangeFinish.Change.pile(milled, LogPlace.location(player_id, LogPlace.AREA_DECK),
			LogPlace.location(player_id, LogPlace.AREA_DISCARD), flight_cause))
	return milled


# --- Card flights of cards taken out and put elsewhere ---

func _note_taken(cards: Array, from: Dictionary) -> void:
	## `cards` just left `from` for no area yet (a primitive took them out):
	## the primitive that puts them somewhere flies them from there.
	for card: Dictionary in cards:
		_taken_from[str(card.get("id", ""))] = from


func take_origin(card: Dictionary) -> Dictionary:
	## Where `card`, taken out of an area by a primitive, came from (and
	## forget it), or {} when no primitive noted it.
	var id := str(card.get("id", ""))
	var from: Dictionary = _taken_from.get(id, {})
	_taken_from.erase(id)
	return from


func is_taken(card_id: String) -> bool:
	## Whether a primitive took the card out of an area and none has put it
	## somewhere yet.
	return _taken_from.has(card_id)


## Where some of the cards just put somewhere fly from (`_put_origins`):
## the cards from one place, revealed alike.
class PutOrigin:
	extends RefCounted
	## A LogPlace location ({} for none: nothing flies).
	var from: Dictionary = {}
	## Both players may see them (CardFlight KEY_REVEALED).
	var revealed: bool = false
	## The cards from there, in the order they were put.
	var cards: Array = []


func _settle_put(cards: Array, to: Dictionary, revealed: Array[bool], known_from: Array[Dictionary],
		change_of: Callable) -> void:
	## Settle `cards`, just put at `to`, as one operation (ChangeFinish
	## settle_all, ADR 0013): one change per `_put_origins` origin, so they
	## fly as one group, built by `change_of` (Callable(origin: PutOrigin,
	## first: bool) -> Change; `first`: the change that carries the
	## operation's log line and its shuffle). With no origin
	## (nothing flies) it is one change of no cards, from {}, for the line.
	var changes: Array[ChangeFinish.Change] = []
	for origin in _put_origins(cards, to, revealed, known_from):
		changes.append(change_of.call(origin, changes.is_empty()))
	if changes.is_empty():
		changes.append(change_of.call(PutOrigin.new(), true))
	change_finish.settle_all(changes)


func _put_origins(cards: Array, to: Dictionary, revealed: Array[bool],
		known_from: Array[Dictionary] = []) -> Array[PutOrigin]:
	## Where `cards`, just put at `to`, fly from: each card from
	## `known_from[i]` when given and set (the primitive took it out of its
	## area itself), else from where a primitive took it (`take_origin`).
	## Cards from one place, revealed alike, share an origin. A card with no
	## known origin, or one put back where it came from (cards a reveal took
	## off the deck, shuffled back in), is in none: it does not fly.
	var origins: Array[PutOrigin] = []
	for i in range(cards.size()):
		var card: Dictionary = cards[i]
		var from: Dictionary = known_from[i] if i < known_from.size() and not known_from[i].is_empty() \
				else take_origin(card)
		if from.is_empty() or LogPlace.same(from, to):
			continue
		var shown: bool = revealed[i] if i < revealed.size() else false
		var origin: PutOrigin = null
		for existing in origins:
			if LogPlace.same(existing.from, from) and existing.revealed == shown:
				origin = existing
				break
		if origin == null:
			origin = PutOrigin.new()
			origin.from = from
			origin.revealed = shown
			origins.append(origin)
		origin.cards.append(card)
	return origins


func _single_origin(card: Dictionary, to: Dictionary, known: Dictionary) -> Dictionary:
	## Where one `card`, just put at `to`, flies from (`_put_origins`):
	## `known` when set, else where a primitive took it; {} when it has no
	## known origin or was put back where it came from (it flies nothing).
	var known_from: Array[Dictionary] = [known]
	var origins := _put_origins([card], to, [true] as Array[bool], known_from)
	return origins[0].from if not origins.is_empty() else {}


func _revealed_now(cards: Array) -> Array[bool]:
	## Per card, whether the effect revealed it (or took it out of a public
	## area): both players see its flight. Read before _consume_hidden.
	var out: Array[bool] = []
	for card: Dictionary in cards:
		out.append(h.log_scope.is_public(card))
	return out


# --- Discard from hand ---

func discard_from_hand(player_id: int, cards: Array[Dictionary], cause: DiscardCause) -> void:
	## THE discard-from-hand operation (hunterdurbin/godzilla-sim-issue-tracker#35
	## row 22): take `cards` out of the hand, put them in the discard pile,
	## then settle one HAND_DISCARD change (ChangeFinish, ADR 0013), in its
	## fixed order: the effect log line (EFFECT only — the action lines
	## already name the card), GameEvents.card_flight once (hand → discard
	## pile, one group; CardFlight cause rage / invade / effect discard, by
	## `cause`), GameEvents.cards_discarded_from_hand once, then every
	## watcher in one standby batch (10.4.3): on_discarded_for_invasion
	## (INVASION_COST only), the card's own on_discard_from_hand and the
	## on_hand_card_discarded watchers. Who discards (the
	## "caused_by_opponent" watchers, EBP04-046) is an effect's controller;
	## Gain Rage and the invasion cost are a player's own action, no effect's
	## (hunterdurbin/godzilla-sim-issue-tracker#49; the finish's report reads
	## it). Never prompts. Engine-internal: card scripts discard through
	## select_hand_card / discard_hand_to. Cards not in the hand are skipped.
	## No-op when nothing is discarded.
	var player := game_state.players[player_id]
	var discarded: Array[Dictionary] = []
	for card in cards:
		if player.remove_from_hand(card):
			discarded.append(card)
	if discarded.is_empty():
		return
	player.add_cards_to_discard(discarded)
	var line: Dictionary = _effect_discard_token(player_id, discarded, true) if cause == DiscardCause.EFFECT else {}
	change_finish.settle(ChangeFinish.Change.hand_discard(player_id, discarded, cause, _discard_flight_cause(cause),
			line))


static func _discard_flight_cause(cause: DiscardCause) -> String:
	## The card-flight cause a hand discard flies as (CardFlight; ADR 0012).
	match cause:
		DiscardCause.GAIN_RAGE:
			return CardFlight.CAUSE_RAGE_DISCARD
		DiscardCause.INVASION_COST:
			return CardFlight.CAUSE_INVADE_DISCARD
	return CardFlight.CAUSE_EFFECT_DISCARD


func _effect_discard_token(player_id: int, cards: Array[Dictionary], from_hand: bool) -> Dictionary:
	## One discard line naming the effect controller and its card (the card
	## code doing it, CheckTiming.effect_controller_id; docs/adr/0008), like
	## the destroy line: an opponent's hook outside run_effect is named too
	## (hunterdurbin/godzilla-sim-issue-tracker#141). With no card code
	## running there is no source to name, so there is no line ({}; nor with
	## no card: a batch of banished tokens). The cards are public now (the
	## discard pile), so the line leaks nothing.
	var controller_card: Dictionary = check_timing.effect_controller_card
	if controller_card.is_empty() or cards.is_empty():
		return {}
	return GameLog.effect_discarded_cards(check_timing.effect_controller_id,
			str(controller_card.get("id", "")), player_id, cards, from_hand)


func reveal(cards: Array[Dictionary]) -> void:
	## "Reveal it / them" (5.10.1): `cards` are public for the rest of the
	## effect, so the line that moves them on names them (CauseScope
	## note_public). Shows no overlay (that is reveal_cards). Each card not
	## revealed yet that sits in a hidden area (a hand, a deck), or was taken
	## out of one, flips in place there (CardFlight.CAUSE_REVEAL): a REVEAL
	## change per place, settled together (ChangeFinish.settle_all: one
	## group, a flight per place).
	var at_place: Array[Array] = []  # [place, cards]
	for card in cards:
		if h.log_scope.is_public(card):
			continue
		var at := _place_of(card)
		if not LogPlace.is_hidden_area(at):
			continue
		var bucket: Array = []
		for b: Array in at_place:
			if LogPlace.same(b[0], at):
				bucket = b
				break
		if bucket.is_empty():
			bucket = [at, []]
			at_place.append(bucket)
		(bucket[1] as Array).append(card)
	var reveals: Array[ChangeFinish.Change] = []
	for b: Array in at_place:
		reveals.append(ChangeFinish.Change.reveal(b[1], b[0]))
	change_finish.settle_all(reveals)
	h.log_scope.note_public(cards)


func _from_public_area(cards: Array[Dictionary]) -> void:
	## `cards` just left a public area (the discard pile, under a zone card):
	## both players know them, so the line that moves them on names them.
	h.log_scope.note_public(cards)


func _place_of(card: Dictionary) -> Dictionary:
	## Where `card` is (LogPlace.place_of), or the area a primitive took it
	## out of; {} when neither is known.
	var at := LogPlace.place_of(card, game_state.players)
	return at if not at.is_empty() else _taken_from.get(str(card.get("id", "")), {})


func _note_pick_declined(pool: Array[Dictionary]) -> void:
	## An optional pick took none of the cards `pool`, handed over by a card
	## script, though one could be picked. Among cards both players see it is
	## a decline (CauseScope.note_declined). Among cards in a hidden area that
	## no effect revealed nothing is noted: the ability reads "(no effect)",
	## as when none could be picked, because a log line never depends on
	## hidden cards (CODING_STANDARDS.md § Game log;
	## hunterdurbin/godzilla-sim-issue-tracker#436). A pick from a known area
	## needs no look: the discard pile's is always a decline
	## (choose_discard_card), a deck search's and a hand's never noted.
	for card in pool:
		if not h.log_scope.is_public(card) and LogPlace.is_hidden_area(_place_of(card)):
			return
	h.log_scope.note_declined()


func _consume_hidden(card: Dictionary) -> bool:
	## Whether `card`, about to enter a hidden area (hand, deck), comes from
	## one unrevealed — the log only counts it (GLOSSARY "Log entry";
	## hunterdurbin/godzilla-sim-issue-tracker#123 row 16). A card the
	## effect revealed or took out of a public area is named. Either way it
	## returns to its own visibility now (5.10.1.1).
	var named := h.log_scope.is_public(card)
	h.log_scope.forget_public(card)
	return not named


# --- Player choice helpers ---

func draw_cards(player_id: int, count: int) -> Array[Dictionary]:
	## "Draw N cards" by the effect now resolving: PlayerState.draw_cards
	## (reshuffling the discard pile into an empty deck), then settles one
	## effect DRAW change (ChangeFinish, ADR 0013): logs the draw, flies it
	## (CardFlight, deck → hand), emits GameEvents.cards_drawn, then the
	## opponent's draw watchers enter standby (TriggerDispatcher.trigger_cards_drawn,
	## naming the effect controller's card as the drawing effect's card). During the end
	## phase an EBP04-030 draw block stops it (Q518: the block covers the
	## end-phase draw "also", so effect draws first; logged like the rule
	## draw). Never prompts. Returns the drawn cards (fewer than `count` when
	## deck and discard pile run out, none when blocked).
	var blocker: Dictionary = queries.opponent_end_phase_draw_blocker(player_id) \
			if game_state.current_phase == CardEnums.GamePhase.END else {}
	if not blocker.is_empty():
		h.log_message.emit(GameLog.end_phase_draw_blocked(str(blocker.get("id", ""))))
		return [] as Array[Dictionary]
	var drawn := game_state.players[player_id].draw_cards(count)
	if not drawn.is_empty():
		var effect_draw := true  # the effect now resolving draws: its draw watchers see it
		change_finish.settle(ChangeFinish.Change.draw(player_id, drawn, effect_draw))
	return drawn


func discard_hand_to(player_id: int, target_count: int) -> Array[Dictionary]:
	## Force a player to discard cards until they have target_count remaining.
	## The player picks which cards via the input layer (UI/RPC/bot); the
	## PlayerInput default discards from the back of hand.
	## Returns the cards that were actually discarded, so callers can react to what
	## left the hand (e.g. EBP03-010 gains rage if a battle card was discarded) without
	## a fragile before/after hand diff. The discard goes through
	## discard_from_hand (EFFECT): one log line, GameEvents.cards_discarded_from_hand
	## and one standby batch of discard watchers.
	var player := game_state.players[player_id]
	var to_discard: int = player.hand.size() - target_count
	if to_discard <= 0:
		return []

	var hand_indices: Array[int] = []
	if to_discard >= player.hand.size():
		# Whole hand goes: there is nothing to choose, so don't prompt.
		for i in range(player.hand.size()):
			hand_indices.append(i)
	else:
		_highlight_active_effect()
		# Not redundant: SignalPlayerInput's override is a coroutine.
		@warning_ignore("redundant_await")
		hand_indices = await input.choose_hand_discards(player_id, to_discard, player.hand.size())
		_unhighlight_active_effect()

	# Highest index first: the discard pile gets the cards in that order.
	var sorted_indices: Array[int] = []
	for idx in hand_indices:
		if idx >= 0 and idx < player.hand.size() and not sorted_indices.has(idx):
			sorted_indices.append(idx)
	sorted_indices.sort()
	sorted_indices.reverse()
	var discarded_cards: Array[Dictionary] = []
	for idx in sorted_indices:
		discarded_cards.append(player.hand[idx])
	discard_from_hand(player_id, discarded_cards, DiscardCause.EFFECT)
	return discarded_cards


func may_search_deck(player_id: int, filter: Callable, prompt: String) -> Dictionary:
	## "You may search your deck …": asks the player whether to search, then
	## search_deck, whose contract holds (the card returned is out of the
	## deck, which is shuffled). Declining is no search: the deck is neither
	## shown nor shuffled (hunterdurbin/godzilla-sim-issue-tracker#418, EC-7
	## in comprehensive_rules/edge-cases.md), and the result is empty as when
	## no card was taken.
	var source := check_timing.effect_controller_card
	if not await _agrees_to_search(player_id, "STR_EFF_ASK_SEARCH", "STR_EFF_BTN_DONT_SEARCH", source):
		return {}
	return await search_deck(player_id, filter, prompt)


func _agrees_to_search(player_id: int, question: String, refusal: String, about: Dictionary) -> bool:
	## Asks `player_id` the prompt text `question` before an optional deck
	## search: Search, or the button `refusal`. Asked whatever the deck holds,
	## and nothing in it hints at that. `about` is the card the question is
	## about, for its picture and its place on the board.
	var card_id := CardUtils.base_id(about)
	var place := CheckTiming.card_location_ref(game_state, player_id, about)
	h.choice_source_refs = [place, place]
	return await h.select_choice(player_id, ["STR_EFF_BTN_SEARCH", refusal], question,
			[card_id, card_id], 1, [{"searches_deck": true}, {}]) == 0


func search_deck(player_id: int, filter: Callable, prompt: String, allow_skip: bool = true) -> Dictionary:
	## Search a player's deck for cards matching filter. Shows UI for player choice.
	## Returns the selected card (already removed from deck, deck shuffled).
	## Settles the shuffle (`_settle_shuffle`: its log line, which comes after
	## the found card's, and its CAUSE_DECK_SHUFFLE flight);
	## the card flies from the deck when a primitive puts it somewhere (take_origin).
	## Returns empty dict if no matches found or (when allow_skip) player skips.
	## Q697/Q796/Q799: with no suitable target left in the deck, "Nothing will
	## happen. Shuffle the deck and continue the game." Q798: a player may
	## choose not to find a valid card (allow_skip).
	## The search itself is not optional here: may_search_deck and
	## perform_evolution ask first.
	var player := game_state.players[player_id]
	var matching: Array[Dictionary] = []
	for card in player.main_deck:
		if filter.call(card):
			matching.append(card)

	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var selected: Dictionary = await input.search_cards(player_id, matching, player.main_deck.duplicate(), prompt,
			allow_skip or matching.is_empty())
	_unhighlight_active_effect()
	# Taking no card is not noted as a decline: the deck is hidden
	# (_note_pick_declined).

	if not selected.is_empty():
		# Look up the original card from the deck (the resolved selection may have come
		# through JSON in multiplayer, which converts enums/ints to floats)
		var card_id: String = selected.get("id", "")
		for i in range(player.main_deck.size()):
			if player.main_deck[i].get("id") == card_id:
				selected = player.remove_deck_card_at(i)
				_note_taken([selected], LogPlace.location(player_id, LogPlace.AREA_DECK))
				break
	player.shuffle_deck()
	_settle_shuffle(player_id, selected)
	return selected


func _settle_shuffle(player_id: int, found: Dictionary = {}) -> void:
	## A shuffle of `player_id`'s deck with no card put on it (a deck
	## search's, which took `found`; shuffle_discard_into_deck's when the
	## return is prevented): a DECK_PUT of no cards, settled (ChangeFinish):
	## its log line (after `found`'s) and its CAUSE_DECK_SHUFFLE flight.
	change_finish.settle(ChangeFinish.Change.deck_shuffle(player_id, found))


func arrange_deck_cards(player_id: int, cards: Array[Dictionary], prompt: String) -> Dictionary:
	## Present cards to the player for reordering and optional discarding.
	## Returns {"keep": Array[Dictionary], "discard": Array[Dictionary]}.
	## "keep" is ordered: first element = top of deck. Both hold the dicts of
	## `cards` themselves (_take_picks): the answer only names them.
	if cards.is_empty():
		return {"keep": [], "discard": []}

	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var result: Dictionary = await input.arrange_deck(player_id, cards, prompt)
	_unhighlight_active_effect()
	var pool: Array[Dictionary] = cards.duplicate()
	return {"keep": _take_picks(pool, result.get("keep", [])), "discard": _take_picks(pool, result.get("discard", []))}


func arrange_deck_top(player_id: int, count: int, prompt: String) -> Dictionary:
	## "Look at the top <count> cards of your deck, put any number of them on
	## top of your deck in any order, and send the rest to your discard pile."
	## Takes up to `count` cards off the top (fewer if the deck is short; no
	## prompt when it is empty), lets the player order / discard them via
	## arrange_deck_cards, puts the kept cards back on top (keep[0] ends up on
	## top) and discards the rest through discard_cards (their card flight:
	## deck → discard pile). The look is private: kept cards are not logged,
	## and do not fly. Returns {"keep": [...], "discard": [...]}.
	var cards := game_state.players[player_id].take_deck_top_cards(count)
	if cards.is_empty():
		return {"keep": [], "discard": []}
	_note_taken(cards, LogPlace.location(player_id, LogPlace.AREA_DECK))
	var result: Dictionary = await arrange_deck_cards(player_id, cards, prompt)
	var player := game_state.players[player_id]
	var keep: Array = result.get("keep", [])
	player.put_cards_on_deck_top(keep)
	for card: Dictionary in keep:
		take_origin(card)  # back where it came from: no flight
	var discard: Array[Dictionary] = []
	discard.assign(result.get("discard", []))
	discard_cards(player_id, discard)
	return {"keep": keep, "discard": discard}


func take_deck_top(player_id: int, count: int) -> Array[Dictionary]:
	## Take up to `count` cards off the top of a player's main deck (fewer if
	## the deck is short) and return them, top card first. Nothing is shown or
	## logged: the caller's own prompt reveals them (e.g. select_from_cards with
	## all_visible), and the caller decides where each card goes (hand via
	## add_card(s)_to_hand, discard via discard_cards, back via
	## shuffle_cards_into_deck).
	## For a reveal overlay use reveal_deck_top instead. "Reveal the top N"
	## (PRIMITIVES.md): the cards are public for the rest of the effect
	## (reveal), so the line that moves each on names it. Emits
	## GameEvents.card_flight: they flip on the deck (reveal, CAUSE_REVEAL),
	## and fly from it when a primitive puts them somewhere (take_origin).
	var cards := game_state.players[player_id].take_deck_top_cards(count)
	_note_taken(cards, LogPlace.location(player_id, LogPlace.AREA_DECK))
	reveal(cards)
	return cards


func reveal_deck_top_add_to_hand(player_id: int, count: int, filter: Callable, prompt: String) -> Dictionary:
	## "Reveal the top <count> cards of your deck. Add 1 <card> from among
	## them to your hand, then return the rest to your deck and shuffle it."
	## Takes up to `count` cards off the top (fewer if the deck is short;
	## nothing happens on an empty deck), shows them all in one select prompt
	## (`select_from_cards`; the pick is mandatory when a card matches
	## `filter`), adds the pick to the hand (`add_card_to_hand`: one log line)
	## and shuffles the rest back (`shuffle_cards_into_deck`). Fires no
	## trigger. Returns the card added, or {} when none matched.
	var revealed := take_deck_top(player_id, count)
	if revealed.is_empty():
		return {}
	var valid: Array[Dictionary] = []
	for card in revealed:
		if filter.call(card):
			valid.append(card)
	var chosen: Dictionary = await select_from_cards(player_id, valid, revealed, prompt, false)
	if chosen.is_empty() and not valid.is_empty():
		chosen = valid[0]  # "Add 1" is mandatory.
	var rest: Array[Dictionary] = []
	for card in revealed:
		if not chosen.is_empty() and card.get("id") == chosen.get("id"):
			add_card_to_hand(player_id, card)
		else:
			rest.append(card)
	shuffle_cards_into_deck(player_id, rest)
	return chosen


func shuffle_cards_into_deck(player_id: int, cards: Array[Dictionary]) -> void:
	## "Return <cards> to your deck and shuffle it": append the cards (already
	## removed from wherever they were, e.g. by take_deck_top or search_deck)
	## to the player's main deck, then shuffle the whole deck with the global
	## RNG (the same stream search_deck's shuffle uses, so seeded sims and
	## replays stay deterministic). With no cards it still shuffles: "then
	## shuffle your deck" happens either way. One log line for the cards
	## (none without): revealed ones named, the others counted
	## (_consume_hidden); the shuffle's own line under it.
	## Settled as shuffled DECK_PUTs (ChangeFinish, ADR 0013): the line, the
	## cards flying in from where they were taken (CardFlight.CAUSE_SHUFFLE_IN,
	## one group; cards taken off this deck stay put), then the deck's shuffle.
	var revealed := _revealed_now(cards)
	_shuffle_into_deck(player_id, cards)
	var line: Dictionary = {}
	if not cards.is_empty():
		var named: Array[Dictionary] = []
		var hidden: Array[Dictionary] = []
		for card in cards:
			if _consume_hidden(card):
				hidden.append(card)
			else:
				named.append(card)
		line = GameLog.effect_shuffled_cards_into_deck(player_id, _controller_source_id(), named, hidden)
	_settle_put(cards, LogPlace.location(player_id, LogPlace.AREA_DECK), revealed, [],
			_deck_put_of(player_id, CardFlight.CAUSE_SHUFFLE_IN, line, true))


func _deck_put_of(player_id: int, flight_cause: String, line: Dictionary, then_shuffled: bool) -> Callable:
	## `_settle_put`'s `change_of` for cards put on `player_id`'s deck: a
	## DECK_PUT per origin, the first carrying `line` and the shuffle.
	return func(origin: PutOrigin, first: bool) -> ChangeFinish.Change:
		return ChangeFinish.Change.deck_put(player_id, origin.cards, origin.from, flight_cause, line if first else {},
				then_shuffled and first, origin.revealed)


func _pile_of(to: Dictionary, flight_cause: String, line: Dictionary) -> Callable:
	## `_settle_put`'s `change_of` for pile traffic to `to` (a hand, a
	## discard pile): a PILE change per origin, the first carrying `line`.
	return func(origin: PutOrigin, first: bool) -> ChangeFinish.Change:
		return ChangeFinish.Change.pile(origin.cards, origin.from, to, flight_cause, line if first else {},
				origin.revealed)


func _place_under_of(player_id: int, under: Dictionary, line: Dictionary) -> Callable:
	## `_settle_put`'s `change_of` for cards put under the card at `under`
	## (a zone or the monster): a PLACE_UNDER change per origin, the first
	## carrying `line`. Under a card is public: they fly face up.
	return func(origin: PutOrigin, first: bool) -> ChangeFinish.Change:
		return ChangeFinish.Change.place_under(player_id, origin.cards, origin.from, under, line if first else {})


func _shuffle_into_deck(player_id: int, cards: Array[Dictionary]) -> void:
	var player := game_state.players[player_id]
	player.put_cards_on_deck_bottom(cards)
	player.shuffle_deck()


func shuffle_hand_into_deck(player_id: int) -> int:
	## "Returns all cards in their hand to their deck and shuffles it"
	## (EBP05-054): the whole hand to the main deck, then shuffle with the
	## global RNG (as shuffle_cards_into_deck). Not a discard, so no discard
	## watchers. Settles one shuffled DECK_PUT (ChangeFinish, ADR 0013): one
	## log line with the count (the hand is private), the hand flying into
	## the deck (CardFlight.CAUSE_SHUFFLE_IN), then the shuffle.
	## Returns the number of cards returned.
	var cards := game_state.players[player_id].take_hand()
	_shuffle_into_deck(player_id, cards)
	change_finish.settle(ChangeFinish.Change.deck_put(player_id, cards, LogPlace.location(player_id, LogPlace.AREA_HAND),
			CardFlight.CAUSE_SHUFFLE_IN,
			GameLog.effect_shuffled_hand_into_deck(player_id, _controller_source_id(), cards.size()), true))
	return cards.size()


func select_cards_from_pool(player_id: int, matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int = -1) -> Array[Dictionary]:
	## Ask a player to select between min_count and max_count cards from the matching pool.
	## If max_count == -1, it defaults to min_count (exact count required).
	## The resolving card's PICK_COLOR_LIMITS const (PickLimits) limits the picks
	## further ("up to 1 red and up to 1 blue"): the overlay offers by it, and
	## the host judges a remote player's answer by it.
	## Player may skip (returns empty array) or must select within the count range to confirm.
	## Returns the selected cards, or empty array if skipped.
	## The caller is responsible for removing selected cards from their source.
	if max_count == -1:
		max_count = min_count
	if matching.size() < min_count:
		return []

	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var result: Array[Dictionary] = await input.select_cards(player_id, matching, all_cards, prompt, min_count, max_count)
	_unhighlight_active_effect()
	if min_count == 0 and result.is_empty() and not matching.is_empty():
		_note_pick_declined(all_cards)
	return _take_picks(matching.duplicate(), result)


func _take_picks(pool: Array[Dictionary], picks: Array) -> Array[Dictionary]:
	## The canonical dicts of `pool` that an answer's `picks` name by per-copy
	## id, in the picks' order, removed from `pool`: remote players answer with
	## minimal {"id": ...} dicts (JSON over RPC), and callers move the returned
	## dicts between zones — a non-canonical dict would leave the original card
	## in place and insert a stub copy. Multiset semantics: duplicate ids
	## consume distinct pool entries; a pick with none left is dropped.
	var canonical: Array[Dictionary] = []
	for pick: Dictionary in picks:
		var pick_id: String = str(pick.get("id", ""))
		for i in range(pool.size()):
			if str(pool[i].get("id", "")) == pick_id:
				canonical.append(pool[i])
				pool.remove_at(i)
				break
	return canonical


func search_discard(player_id: int, filter: Callable, prompt: String, allow_skip: bool = true) -> Dictionary:
	## Search a player's discard pile for cards matching filter. Shows UI for player choice.
	## Returns the selected card (already removed from discard pile); it flies
	## from the discard pile when a primitive puts it somewhere (take_origin).
	## Returns empty dict if no matches found or (when allow_skip) player skips.
	var selected: Dictionary = await choose_discard_card(player_id, filter, prompt, allow_skip)
	if not selected.is_empty():
		if game_state.players[player_id].remove_from_discard(selected):
			_note_taken([selected], LogPlace.location(player_id, LogPlace.AREA_DISCARD))
			_from_public_area([selected])
	return selected


func choose_discard_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = true) -> Dictionary:
	## "Choose a card in your discard pile" (card stays put): the search_discard
	## prompt, WITHOUT moving the card — the caller hands it to a primitive
	## that moves it (e.g. play_strategy_from_effect for "choose … play the
	## chosen card"), so a move the rules stop leaves it where it was.
	## Returns the chosen card (the discard pile's own dict; the answer as
	## given if no pile card has its id), or empty dict if no matches found
	## or (when allow_skip) the player skips.
	var player := game_state.players[player_id]
	var matching: Array[Dictionary] = []
	for card in player.discard_pile:
		if filter.call(card):
			matching.append(card)

	# Force skip when nothing is selectable so the player gets feedback that
	# the search ran but found no valid cards (instead of a soft-locked UI
	# with nothing to click).
	var effective_skip: bool = allow_skip or matching.is_empty()

	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var selected: Dictionary = await input.search_cards(player_id, matching, player.discard_pile.duplicate(), prompt, effective_skip)
	_unhighlight_active_effect()
	if allow_skip and selected.is_empty() and not matching.is_empty():
		h.log_scope.note_declined()

	if selected.is_empty():
		return {}
	# Look up the original card from discard pile by ID (a multiplayer
	# answer comes back through JSON).
	var card_id: String = selected.get("id", "")
	for card in player.discard_pile:
		if card.get("id") == card_id:
			return card
	return selected


func select_hand_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = false) -> Dictionary:
	## Ask a player to choose a card from their hand matching filter.
	## The selected card is discarded through discard_from_hand (EFFECT): one
	## log line, GameEvents.cards_discarded_from_hand and its discard watchers
	## in standby. Returns the selected card, or empty dict if the player
	## skips or nothing can be picked (when it asks: _pick_hand_index).
	var player := game_state.players[player_id]
	var chosen_index: int = await _pick_hand_index(player_id, filter, prompt, allow_skip)
	if chosen_index < 0:
		return {}

	var card: Dictionary = player.hand[chosen_index]
	discard_from_hand(player_id, [card], DiscardCause.EFFECT)
	return card


func take_hand_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = false) -> Dictionary:
	## Ask a player to choose a card from their hand matching filter.
	## Unlike select_hand_card, the card is only removed from hand — it does NOT
	## go to the discard pile and no discard triggers fire; the caller decides
	## where it ends up (e.g. EPR-016 places it under itself); it flies from
	## the hand when a primitive puts it somewhere (take_origin).
	## Returns the selected card, or empty dict if the player skips or nothing
	## can be picked (when it asks: _pick_hand_index).
	var player := game_state.players[player_id]
	var chosen_index: int = await _pick_hand_index(player_id, filter, prompt, allow_skip)
	if chosen_index < 0:
		return {}

	var card := player.remove_hand_card_at(chosen_index)
	_note_taken([card], LogPlace.location(player_id, LogPlace.AREA_HAND))
	return card


func choose_hand_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = false) -> Dictionary:
	## Ask a player to choose a card from their hand matching filter, WITHOUT
	## moving it: the card stays in hand and the caller hands it to a primitive
	## that moves it (e.g. play_battle_card_from_hand for "play 1 ... from your
	## hand"). Returns the chosen card, or empty dict if the player skips or
	## nothing can be picked (when it asks: _pick_hand_index).
	var chosen_index: int = await _pick_hand_index(player_id, filter, prompt, allow_skip)
	if chosen_index < 0:
		return {}
	return game_state.players[player_id].hand[chosen_index]


func _pick_hand_index(player_id: int, filter: Callable, prompt: String, allow_skip: bool) -> int:
	## Shared hand prompt for select/take/choose_hand_card: the chosen hand
	## index, or -1 when the player skips or the answer is not on offer.
	## An optional pick asks whenever the hand holds a card: when none matches
	## there is only Skip, so both players get the same messages either way
	## (hunterdurbin/godzilla-sim-issue-tracker#441). A card script needs no
	## check of the hand before it. An empty hand, and a mandatory pick with
	## no match, ask nothing (-1).
	var player := game_state.players[player_id]
	var valid_indices: Array[int] = []
	for i in range(player.hand.size()):
		if filter.call(player.hand[i]):
			valid_indices.append(i)

	if player.hand.is_empty() or (valid_indices.is_empty() and not allow_skip):
		return -1

	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var chosen_index: int = await input.select_hand_card(player_id, valid_indices, prompt, allow_skip)
	_unhighlight_active_effect()
	# A skip is not noted as a decline: the hand is hidden
	# (_note_pick_declined).

	return chosen_index if chosen_index in valid_indices else -1


func select_from_cards(player_id: int, options: Array[Dictionary], all_visible: Array[Dictionary], prompt: String, allow_skip: bool = true) -> Dictionary:
	## Present a set of revealed cards to the player and let them choose one.
	## Uses the deck_search UI but does NOT modify the deck or shuffle.
	## When `options` is empty the reveal is still shown (the UI defaults to
	## "Show All" and skip is forced so the player can dismiss it) — "reveal"
	## effects must display the cards even with no valid targets. When
	## `allow_skip` is false the player must pick a card unless `options` is
	## empty. Returns the chosen card, or empty dict if no options or
	## (allow_skip) the player skipped.
	if all_visible.is_empty():
		return {}
	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var selected: Dictionary = await input.search_cards(player_id, options, all_visible, prompt, allow_skip or options.is_empty())
	_unhighlight_active_effect()
	if allow_skip and selected.is_empty() and not options.is_empty():
		_note_pick_declined(all_visible)
	# Re-map the resolved selection back to the caller's own dict. In
	# multiplayer the client's pick round-trips through JSON, which converts
	# enums/ints to floats — the returned dict would no longer == the
	# originals, breaking callers that erase()/compare it (e.g. EBP04-079's
	# play-all loop). Match by id so we hand back the canonical reference.
	if not selected.is_empty():
		var selected_id: String = selected.get("id", "")
		for card in options:
			if card.get("id") == selected_id:
				return card
		for card in all_visible:
			if card.get("id") == selected_id:
				return card
	return selected


func reveal_deck_top(player_id: int, count: int, title_key: String = "STR_EFF_REVEALED_FROM_DECK_TOP") -> Array[Dictionary]:
	## Pop up to `count` cards from the top of the player's deck and present them
	## with a reveal overlay. Returns the popped cards — caller decides disposition
	## (discard, partition, play, etc.).
	var revealed := take_deck_top(player_id, count)
	if revealed.is_empty():
		return revealed
	await h.reveal_cards(player_id, revealed, title_key)
	return revealed


static func banish_or_discard(player: PlayerState, stack: Array) -> void:
	## Route cards to banishment (tokens) or discard pile (non-tokens).
	## Tokens are removed from the game entirely; non-tokens go to discard pile.
	player.add_cards_to_discard(discarded_of(stack))


static func discarded_of(stack: Array) -> Array[Dictionary]:
	## The cards of `stack` banish_or_discard sends to the discard pile (the
	## tokens are banished, 9.1.4.2): what a discard log line names.
	var discarded: Array[Dictionary] = []
	for card: Dictionary in stack:
		if not PlayerState.is_token(card):
			discarded.append(card)
	return discarded


func discard_cards(player_id: int, cards: Array[Dictionary]) -> void:
	## Append a batch of cards (already out of wherever they were, e.g. a deck
	## reveal) to the player's discard pile and log them as one line
	## attributed to the effect controller and its card
	## (hunterdurbin/godzilla-sim-issue-tracker#9); outside an effect nothing
	## is logged. No-op when empty. Cards leaving
	## the hand go through discard_from_hand instead; for tokens or mixed
	## batches, use banish_or_discard. Settled as PILE changes (ChangeFinish,
	## ADR 0013): the line, then the cards flying from where a primitive took
	## them (CardFlight.CAUSE_EFFECT_DISCARD, one group).
	if cards.is_empty():
		return
	var revealed := _revealed_now(cards)
	game_state.players[player_id].add_cards_to_discard(cards)
	var discard := LogPlace.location(player_id, LogPlace.AREA_DISCARD)
	_settle_put(cards, discard, revealed, [], _pile_of(discard, CardFlight.CAUSE_EFFECT_DISCARD,
			_effect_discard_token(player_id, cards, false)))


func search_and_discard_deck_top(player_id: int, count: int, filter: Callable, prompt: String) -> Dictionary:
	## Pop up to `count` cards from the top of the player's deck and present them
	## in a search prompt. Filter-matching cards are selectable by default; the
	## non-matching cards are accessible via the "Show All" toggle in the UI so
	## the player can see the full reveal. Everything not picked is discarded.
	## Returns the picked card, or {} if there were no matches or the player skipped.
	var popped := take_deck_top(player_id, count)
	if popped.is_empty():
		return {}

	var matching: Array[Dictionary] = []
	for card in popped:
		if filter.call(card):
			matching.append(card)

	var picked: Dictionary = await select_from_cards(player_id, matching, popped, prompt)

	var rest: Array[Dictionary] = []
	if picked.is_empty():
		rest = popped
	else:
		# Resolve picked back to the actual popped instance (the result may have
		# been round-tripped through JSON in multiplayer, losing reference identity).
		var picked_id: String = picked.get("id", "")
		var matched_one: bool = false
		for card in popped:
			if not matched_one and card.get("id", "") == picked_id:
				picked = card
				matched_one = true
				continue
			rest.append(card)
	discard_cards(player_id, rest)
	return picked


func perform_evolution(player_id: int, zone_idx: int) -> bool:
	## Perform Evolution on the battle card in the given zone.
	## Reads evolution_rank and evolution_trait from the zone's top card,
	## searches deck for a matching battle card, and stacks it on top.
	## Evolve is a play from the deck: it fires <Enter> and the "when played"
	## watchers (played_from_deck=true). Returns true if evolution occurred.
	## The player is asked before the deck is searched, whatever it holds
	## (_agrees_to_search; hunterdurbin/godzilla-sim-issue-tracker#418).
	## Declining is no search and no shuffle (Q124 "Q: At the start of the
	## Main Phase, can I choose not to activate Evolution at all, including
	## the searching and shuffling of my deck? A: Yes, you may." /
	## "Q: メインフェイズ開始時にあえて進化させない、山札も見ず
	## シャッフルもしないということはできますか？ A: はい、できます。"). A search
	## that finds nothing still shuffles (Q798 "If a valid card exists in the
	## deck when searching, can you choose not to find it? A: Yes, you may.";
	## 12.6.2 "探した場合、山札をシャッフルする"). An effect's "evolve" asks too
	## (Q234/Q457 "Since 【Evolution】 itself is optional, …" /
	## "【進化】そのものが任意なので、…").
	## A card that may not be played into this zone is not offered: its own
	## play condition is not met, or its required zones leave this one out.
	## In a zone no card can be played into (the monster's zone, 5.11.1.1; a
	## zone the opponent blocks, Q270 — EnterZone) the Evolve is not allowed:
	## no question, no search and no shuffle, whatever the deck holds, and the
	## log line of its card reads "blocked" (EC-8 in
	## comprehensive_rules/edge-cases.md).
	var player := game_state.players[player_id]
	var zone_card := player.get_zone_top_card(zone_idx)
	if zone_card.is_empty():
		return false

	var evo_rank: int = zone_card.get("evolution_rank", -1)
	var evo_trait: int = zone_card.get("evolution_trait", -1)
	if evo_rank < 0 or evo_trait < 0:
		return false
	if not enter_zone.can_enter(player_id, {}, zone_idx):
		h.log_scope.note_blocked(GameLog.ability_resolved(
				player_id, str(zone_card.get("id", "")), GameLog.ABILITY_EVOLUTION))
		return false
	var question := PromptText.of("STR_EFF_ASK_EVOLVE_FMT", [PromptText.card(zone_card)])
	if not await _agrees_to_search(player_id, question, "STR_EFF_BTN_DONT_EVOLVE", zone_card):
		return false

	var selected := await search_deck(
		player_id,
		func(card: Dictionary) -> bool:
			if card.get("card_type") != CardEnums.CardType.BATTLE:
				return false
			if card.get("rank", 0) > evo_rank:
				return false
			var traits: Array = card.get("traits", [])
			return evo_trait in traits and enter_zone.can_enter(player_id, card, zone_idx),
		PromptText.of("STR_EFF_SEARCH_EVOLVE_FMT", [evo_rank])
	)

	if selected.is_empty():
		return false

	# The evolved card is played on top from the deck (5.17.1, Q176); it
	# marks itself as played through evolution (e.g. ESD02-010) and fires
	# the "when played" watchers as a deck play (EBP04-028, EBP04-072).
	return enter_zone.enter(player_id, selected, zone_idx, EnterZone.Source.EVOLUTION)


func evolve_zones_in_order(player_id: int, eligible_zones: Array[int]) -> void:
	## Run perform_evolution over the given eligible zones, prompting the player to
	## choose order whenever 2+ remain. Single-eligible auto-resolves. Cards
	## whose Evolve is not allowed are left out of the choice and come last.
	var player := game_state.players[player_id]
	var remaining: Array[int] = eligible_zones.duplicate()
	while not remaining.is_empty():
		var open: Array[int] = remaining.filter(func(ez: int) -> bool:
				return enter_zone.can_enter(player_id, {}, ez))
		var zi: int
		if open.is_empty():
			zi = remaining[0]
		elif open.size() == 1:
			zi = open[0]
		else:
			var options: Array[String] = []
			var option_card_ids: Array[String] = []
			var facts: Array[Dictionary] = []
			for ez in open:
				var card := player.get_zone_top_card(ez)
				options.append(PromptText.of("STR_EFF_ZONE_OPTION_FMT", [ez + 1, PromptText.card(card)]))
				option_card_ids.append(CardUtils.base_id(card))
				facts.append({"evolves_zone": ez})
			var chosen: int = await h.select_choice(
				player_id, options, "STR_EFF_CHOOSE_EVOLVE_ZONE", option_card_ids, -1, facts)
			zi = open[chosen]
		remaining.erase(zi)
		await perform_evolution(player_id, zi)


func legal_play_zones(player_id: int, card: Dictionary, near_zone: int = -1) -> Array[int]:
	## The zones an effect may play `card` into for `player_id`: not the zone
	## holding its master's invading monster (5.11.1.1), nor a zone the
	## opponent blocks (EBP02-055), nor one outside the card's required zones
	## (EBP04-067), and none while the card's own play condition is not met
	## (EBP01-073, Q215) — EnterZone owns the rule for every source.
	## near_zone >= 0 keeps only the zones adjacent to it ("in a zone adjacent
	## to this card"). An empty `card` asks for any card.
	var zones := enter_zone.legal_zones(player_id, card)
	if near_zone < 0:
		return zones
	var near: Array[int] = []
	for z in CardEffect.get_adjacent_zones(near_zone):
		if z in zones:
			near.append(z)
	return near


func create_token_in_zone(player: PlayerState, token_id: String, zone_index: int) -> bool:
	## Create a token from CardData template and place it in the given zone.
	## Handles overload if zone is occupied; a battle token fires <Enter> and
	## the "when played" watchers (5.11.4). Returns true if token was placed;
	## false (not played) for the monster's zone (5.11.1.1) or a zone the
	## opponent blocks (EBP02-055).
	# Checked before the template is copied, so a refused token never takes
	# an instance serial.
	if not enter_zone.can_enter(player.player_id, {}, zone_index):
		return false
	var token_data: Dictionary = CardData.get_card_by_id(token_id)
	if token_data.is_empty():
		push_warning("EffectHandler: Token not found: %s" % token_id)
		return false

	# Make a copy so each token instance is independent, and stamp a per-copy
	# instance id: same-id tokens in play break every id-keyed zone lookup
	# (e.g. destruction protection resolved the wrong zone for the third
	# "Crystals" copy). Deck cards get their suffix at deck build; tokens get
	# theirs here. Comparisons must go through CardUtils.base_id, as with any
	# other in-play card.
	token_data = token_data.duplicate()
	_token_serial += 1
	token_data["id"] = "%s_tok_%d" % [token_id, _token_serial]

	# A battle token is a play: it fires the "when played" watchers.
	return enter_zone.enter(player.player_id, token_data, zone_index, EnterZone.Source.TOKEN)


func create_tokens_in_zones(player: PlayerState, token_id: String, count: int, candidate_zones: Array[int] = [], prompt_key: String = "STR_EFF_TOKEN_ZONE_FMT") -> int:
	## Let the player select zones to place up to count tokens. Tokens can overload
	## occupied zones; when placing multiple from one effect each must go to a different
	## zone (rule 5.11.1.3). candidate_zones restricts the offered zones (e.g. adjacency);
	## when empty, any legal zone is allowed. prompt_key is a `STR_` key whose %d is
	## the number of tokens still to place. Returns the number of tokens actually placed.
	var token: Dictionary = {"id": token_id}
	var place := func(z: int) -> bool: return create_token_in_zone(player, token_id, z)
	var placed: int = 0
	var used_zones: Array[int] = []
	for _i in range(count):
		var zone_idx: int = await _prompt_zone_and_enter(player.player_id, token, candidate_zones,
				used_zones, PromptText.of(prompt_key, [count - placed]), false, place)
		if zone_idx < 0:
			break
		used_zones.append(zone_idx)
		placed += 1
	return placed


func play_battle_cards_in_zones(player: PlayerState, cards: Array[Dictionary], pick_prompt: String, candidate_zones: Array[int] = [], from_discard: bool = false, max_count: int = -1) -> Array[Dictionary]:
	## Play battle cards from `cards`, each into a DIFFERENT zone (rule 5.11.1.3).
	## The player is shown the card picker for each card (including the last, so they see
	## what they are placing; only a card with an available zone can be picked) and
	## chooses its zone; the zone prompt lists the still-available zones. Cards may
	## overload occupied zones, but no zone is reused within this call, and the only
	## zone a card still to be played has left is kept for it (`_zones_to_avoid`). candidate_zones restricts the offered zones (e.g.
	## adjacency); empty means any legal zone. from_discard plays each card out of
	## the discard pile instead of the deck. max_count caps how many
	## are played (-1 = no cap). Stops when no card left has an available zone
	## or a zone prompt comes back unanswered.
	## Returns the cards that were not played (caller decides their fate).
	var pid := player.player_id
	var remaining := cards.duplicate()
	var used_zones: Array[int] = []
	var played: int = 0
	while not remaining.is_empty() and (max_count < 0 or played < max_count):
		var playable: Array[Dictionary] = []
		for c: Dictionary in remaining:
			if not _open_zones(pid, c, candidate_zones, used_zones).is_empty():
				playable.append(c)
		if playable.is_empty():
			break
		# Always present the card picker — even for the final card — so the player
		# sees which card they are about to place.
		var card: Dictionary = await select_from_cards(pid, playable, remaining, pick_prompt, false)
		if card.is_empty():
			card = playable[0]   # mandatory pick — fall back to first
		remaining.erase(card)
		var source := EnterZone.Source.DISCARD if from_discard else EnterZone.Source.DECK
		# With a cap, a card left waiting need not be played: hold no zone for it.
		var all_fit: bool = max_count < 0 or remaining.size() < max_count - played
		var waiting: Array[Dictionary] = []
		if all_fit:
			waiting = remaining
		var avoid := _zones_to_avoid(pid, card, waiting, candidate_zones, used_zones)
		var zone_idx: int = await _prompt_zone_and_enter(pid, card, candidate_zones, avoid,
				PromptText.of("STR_EFF_PLAY_ZONES_FMT", [PromptText.card(card)]), false, _enter_at(pid, card, source))
		if zone_idx < 0:
			# Not played; the caller decides its fate — unless a refused deck
			# entry already put it back on the deck bottom (EnterZone).
			if from_discard or not player.main_deck.has(card):
				remaining.append(card)
			break
		used_zones.append(zone_idx)
		played += 1
	return remaining


func _zones_to_avoid(player_id: int, card: Dictionary, waiting: Array[Dictionary],
		candidate_zones: Array[int], used_zones: Array[int]) -> Array[int]:
	## The zones not to offer `card` while the effect still has the `waiting`
	## cards to play: `used_zones`, and any zone that is the only one left for
	## a waiting card (EBP04-067: zone 8), unless `card` has no other. 5.11.1.3:
	## "If multiple battle cards are to be played at the same time, if the
	## zone(s) they are played to can be chosen, they must be played to
	## different zones if possible."
	var avoid: Array[int] = used_zones.duplicate()
	for other: Dictionary in waiting:
		var open := _open_zones(player_id, other, candidate_zones, used_zones)
		if open.size() == 1 and open[0] not in avoid:
			avoid.append(open[0])
	if _open_zones(player_id, card, candidate_zones, avoid).is_empty():
		return used_zones
	return avoid


func _open_zones(player_id: int, card: Dictionary, candidate_zones: Array[int],
		used_zones: Array[int]) -> Array[int]:
	## The legal zones for `card` (restricted to candidate_zones when given)
	## that this effect has not already played into (5.11.1.3).
	var open: Array[int] = []
	for z in legal_play_zones(player_id, card):
		if candidate_zones.is_empty() or z in candidate_zones:
			if z not in used_zones:
				open.append(z)
	return open


func _enter_at(player_id: int, card: Dictionary, source: EnterZone.Source) -> Callable:
	## The `enter_at` step of `_prompt_zone_and_enter` for a card in an area.
	return func(z: int) -> bool: return enter_zone.enter(player_id, card, z, source)


func _prompt_zone_and_enter(player_id: int, card: Dictionary, candidate_zones: Array[int],
		used_zones: Array[int], prompt: String, can_skip: bool, enter_at: Callable) -> int:
	## The one prompt-then-enter step of every effect play that lets the
	## player pick the zone: offer `_open_zones`, ask, then `enter_at(zone)`
	## (Callable(zone_idx: int) -> bool) plays the card there. Returns the
	## zone the card entered, or -1 when no zone was open, the player skipped
	## (can_skip) or the prompt came back unanswered (aborted), or the entry
	## was refused — the card was not played.
	var open := _open_zones(player_id, card, candidate_zones, used_zones)
	if open.is_empty():
		return -1
	prompt = PromptText.of("STR_EFF_WITH_ZONES_FMT", [
			prompt, PromptText.of("STR_EFF_AVAILABLE_ZONES_FMT", [_format_zone_list(open)])])
	_card_asking_zone = card
	var zone_idx: int = await h.select_zone_target(
		player_id, player_id, open, prompt, can_skip, CardUtils.base_id(card))
	_card_asking_zone = {}
	if zone_idx < 0:
		return -1
	return zone_idx if enter_at.call(zone_idx) else -1


func card_asking_zone() -> Dictionary:
	## The card an effect is about to play, while its player is asked for the
	## zone (_prompt_zone_and_enter); {} otherwise. It tells a zone prompt
	## that plays a card from one that targets a card; the bot asks
	## (BotZonePicker.prefer_empty_for_self_play). Not on the prompt request,
	## so the PlayerInput port and its RPC adapters stay unchanged.
	return _card_asking_zone


func _format_zone_list(zones: Array[int]) -> String:
	var labels: Array[String] = []
	for z in zones:
		labels.append(str(z + 1))
	return ", ".join(labels)


func move_zone_card_to_deck_bottom(player: PlayerState, card_data: Dictionary) -> void:
	## Return a battle card on top of one of the player's zones to the bottom
	## of their deck — a Leave (LeaveZone): the cards under it go to the
	## discard pile and its on_leave_play enters standby. Logged, named (it
	## left a public area), inside the Leave's settle (ChangeFinish, ADR 0013):
	## the cards under it, then this card's line; then the flights
	## (CardFlight.CAUSE_DECK_MOVE, the cards under it to the discard pile,
	## one group), then its on_leave_play. No-op when the card is not on top
	## of a zone.
	var card_id: String = card_data.get("id", "")
	for i in range(8):
		if player.get_zone_top_card(i).get("id", "") == card_id:
			# The cards under it are logged first: name the zone it left
			# (LogPlaces).
			leave_zone.leave(player.player_id, i, LeaveZone.Destination.DECK_BOTTOM, CardFlight.CAUSE_DECK_MOVE,
					GameLog.effect_put_card_on_bottom_of_deck(player.player_id, _controller_source_id(), card_id,
							false, LogPlace.location(player.player_id, LogPlace.AREA_ZONE, i)))
			return


func apply_play_cost(player_id: int, card_data: Dictionary, zone_index: int) -> bool:
	## Call the card's apply_play_cost hook. Returns whether the cost was paid
	## (true when the card has none); PlayActions decides what a decline means.
	var effect := get_effect(card_data)
	if not effect:
		return true
	if not has_trigger(card_data, "apply_play_cost"):
		return true
	var ctx := _build_context(player_id, card_data)
	check_timing.note_effect_resolving(player_id, card_data)
	var saved := check_timing.open_controller(player_id, card_data)
	@warning_ignore("redundant_await")
	var paid: bool = await effect.apply_play_cost(ctx, zone_index)
	check_timing.close_controller(saved)
	return paid


func move_zone_stack(player: PlayerState, from_zone: int, to_zone: int) -> void:
	## Move a zone's full stack to another zone, overloading any existing
	## contents at the destination (11.5; at placement, a known deviation:
	## docs/adr/0001-overload-at-placement.md). No-op if the source is empty
	## or from_zone == to_zone.
	## The overloaded card's leave-play and the moved card's on_zone_changed
	## enter standby, so cards like EBP04-067 react to forced movement.
	enter_zone.move_stack(player.player_id, from_zone, to_zone)


func swap_zones(player: PlayerState, zone_a: int, zone_b: int) -> void:
	## Swap two zone stacks, then settle one SWAP change (ChangeFinish, ADR
	## 0013): log each top card that moved, fly them (two CardFlight.CAUSE_MOVE
	## flights of one group), fire each top card's on_zone_changed. A stack
	## swapped into its monster's zone (the other zone empty) is crushed right
	## away (11.3, an interrupt rule action, 11.1.2.1; emits
	## GameEvents.battle_card_crushed).
	## Nothing moves when either top card cannot be moved
	## (EffectQueries.can_zone_card_move, EBP05-044; each refusing card is
	## noted and logged, CheckTiming.note_passive_stopped cannot_move).
	## Q740 "Q: Can this card be moved by “swap zones”? A: No, it cannot.
	## “Swapping the zones” of 2 battle cards also counts as movement, so it
	## cannot be swapped either."
	var movable_a := enter_zone.can_move_now(player.player_id, zone_a)
	var movable_b := enter_zone.can_move_now(player.player_id, zone_b)
	if not movable_a or not movable_b:
		return
	var top_a: Dictionary = player.get_zone_top_card(zone_a)
	var top_b: Dictionary = player.get_zone_top_card(zone_b)
	player.swap_zone_stacks(zone_a, zone_b)
	var lines: Array[Dictionary] = []
	if not top_a.is_empty():
		lines.append(GameLog.zone_card_moved(player.player_id, top_a.get("id", ""), zone_a, zone_b))
	if not top_b.is_empty():
		lines.append(GameLog.zone_card_moved(player.player_id, top_b.get("id", ""), zone_b, zone_a))
	change_finish.settle(ChangeFinish.Change.swap(player.player_id, zone_a, zone_b, player.get_zone_stack(zone_b),
			player.get_zone_stack(zone_a), lines))


# --- Helpers for card placement and movement ---

func play_from_discard(player_id: int, card_data: Dictionary, zone_idx: int = -1) -> int:
	## Play a card from the discard pile into a zone: overload or
	## stack-on-play, then <Enter> and the "when played" watchers.
	## If zone_idx is -1, the player selects a legal zone (the card stays in
	## the discard pile while they choose).
	## Returns the zone index where the card was placed, or -1 — the card
	## stays in the discard pile, or goes back on it when search_discard took
	## it out (EnterZone.return_unplayed) — if zone_idx can't be played into
	## (`legal_play_zones`), or, when prompting, no zone is legal or the
	## prompt comes back unanswered.
	var enter_at := _enter_at(player_id, card_data, EnterZone.Source.DISCARD)
	if zone_idx >= 0:
		return zone_idx if enter_at.call(zone_idx) else -1
	var placed: int = await _prompt_zone_and_enter(player_id, card_data, [], [],
			PromptText.of("STR_EFF_PLAY_FROM_DISCARD_ZONE_FMT", [PromptText.card(card_data)]), false, enter_at)
	if placed < 0:
		enter_zone.return_unplayed(player_id, card_data)
	return placed


func play_from_discard_or_skip(player_id: int, card_data: Dictionary, prompt: String, zone_filter: Callable = Callable()) -> int:
	## 'May'-style helper: prompt the player for a zone (with skip), then play
	## the card from discard there. If the player skips or no zones are valid,
	## -1 is returned and the card stays in the discard pile, or goes back on
	## it when search_discard took it out (EnterZone.return_unplayed).
	## zone_filter is an optional Callable(zone_idx: int) -> bool to restrict
	## the offered zones; if omitted, any legal zone is offered.
	var candidates: Array[int] = []
	if zone_filter.is_valid():
		for i in legal_play_zones(player_id, card_data):
			if zone_filter.call(i):
				candidates.append(i)
		if candidates.is_empty():
			enter_zone.return_unplayed(player_id, card_data)
			return -1
	var placed: int = await _prompt_zone_and_enter(player_id, card_data, candidates, [], prompt, true,
			_enter_at(player_id, card_data, EnterZone.Source.DISCARD))
	if placed < 0:
		enter_zone.return_unplayed(player_id, card_data)
	return placed


func play_battle_card_from_hand(player_id: int, card_data: Dictionary, zone_idx: int) -> bool:
	## Play a battle card from the player's hand into a zone via an effect, then
	## fire enter and on_battle_card_played in the correct order. Handles zone
	## overload and logs the play attributed to the active effect. Use for
	## "add it to your hand... you may play it" effects (e.g. EBP04-077) so the
	## card's hand stop stays observable to sequencing-sensitive triggers —
	## don't stage the card in the discard pile to reuse play_from_discard.
	## Returns false (not played — the card stays in hand) for a zone it may
	## not enter (`legal_play_zones`).
	return enter_zone.enter(player_id, card_data, zone_idx, EnterZone.Source.HAND)


func play_battle_card_from_deck(player_id: int, card_data: Dictionary, zone_idx: int, stack_on_top: bool = false) -> bool:
	## Place a battle card directly from the deck into a zone, then fire enter and
	## on_battle_card_played (with played_from_deck=true) in the correct order.
	## Handles zone overload. Use this instead of manual push+trigger_enter+trigger_battle_card_played
	## so that standby entry ordering is correct when called from within effect callbacks.
	## Pass stack_on_top=true for "play on top of" effects (e.g. Star Falcon placing a
	## Moguera card on top of Land Moguera) so the existing stack is preserved instead of
	## overloaded/discarded.
	## Returns false for a zone it may not enter (`legal_play_zones`): not
	## played, so the card stays in the deck. Callers take it out of the deck
	## first (the play's log line can be written before the card lands, while
	## it is in flight: EnterZone), so it goes back on the bottom (the effect's own shuffle, if any, still follows).
	var played := enter_zone.enter(player_id, card_data, zone_idx, EnterZone.Source.DECK, true, stack_on_top)
	if not played:
		change_finish.found_card_returned()
	return played


func place_card_under_zone(player: PlayerState, card: Dictionary, zone_idx: int) -> void:
	## Place a card under the top card of a zone (into the zone stack below
	## the top). The card is first taken out of the player's discard pile if
	## it is still there ("if you sent a card …, place it underneath this
	## card", EBP05-025); otherwise the caller has already taken it out of
	## its area. Logged, named (under a zone card is a public area). Fires
	## no trigger, never prompts. A battle card placed into
	## its monster's empty zone is crushed at once (11.3, 11.1.2.1; emits
	## GameEvents.battle_card_crushed); a strategy card left alone there is an
	## illegal card for the next rule actions (11.4.1). Settled as a
	## PLACE_UNDER change (ChangeFinish, ADR 0013): the line, then its flight
	## (CAUSE_PLACE_UNDER, from the discard pile or where a primitive took it;
	## named, like its log line), then the crush.
	if zone_idx < 0 or zone_idx >= 8:
		return
	var known: Dictionary = {}
	if player.remove_from_discard(card):
		known = LogPlace.location(player.player_id, LogPlace.AREA_DISCARD)
	player.add_card_under_zone(zone_idx, card)
	# Under a zone card is public: the log names it, so does its flight
	# (Change.place_under: face up). With no known origin it flies nothing;
	# the line and the crush still happen.
	var under := LogPlace.location(player.player_id, LogPlace.AREA_ZONE, zone_idx)
	var from := _single_origin(card, under, known)
	change_finish.settle(ChangeFinish.Change.place_under(player.player_id, [card], from, under,
			GameLog.placed_under_zone(player.player_id, card.get("id", ""), zone_idx)))


func play_strategy_from_effect(player_id: int, card: Dictionary, zone_idx: int = -1) -> int:
	## An effect plays ("activates", 5.9.1: the master plays it) a strategy
	## card, regardless of rank (8.3.1 restricts only the Activate action),
	## through EnterZone.play_strategy: into zone_idx, or the first empty
	## strategy zone when -1. The card is first taken out of the player's
	## hand or discard pile if it is still there; a card in neither came out
	## of the deck (search_deck). Callers that choose the card first
	## (choose_hand_card / choose_discard_card) leave it in place, so a play
	## the rules stop moves nothing.
	## Returns the strategy zone index, or -1 when the play does not happen:
	## - no empty strategy zone (nothing moves) — callers check
	##   has_empty_strategy_zone() before removing the card from a hidden
	##   zone such as the deck;
	## - the opponent locks every strategy play
	##   (EffectQueries.opponent_strategy_plays_blocker, EBP02-070; Q354:
	##   "the portion of its ability that places and activates a strategy
	##   card cannot be carried out"; Q277: "In general, 'cannot' takes
	##   priority.") — the card remains in its original area (the outcome
	##   12.11.3 gives a monster that cannot be stacked): a deck card goes back and the deck is
	##   shuffled again only to hide where, so the log tells one shuffle, the
	##   search's, after the lock's line (hunterdurbin/godzilla-sim-issue-tracker#428);
	## - the opponent forbids playing that card from the hand
	##   (EffectQueries.opponent_strategy_card_blocker, EBP05-045).
	## A lock is noted (GameEvents.passive_applied) and logged inside the
	## resolving ability (CheckTiming.note_passive_stopped strategy_lock).
	var player := game_state.players[player_id]
	var source := EnterZone.Source.DECK
	if card in player.hand:
		source = EnterZone.Source.HAND
	elif card in player.discard_pile:
		source = EnterZone.Source.DISCARD
	var idx: int = zone_idx if zone_idx >= 0 else player.get_first_empty_strategy_zone_index()
	if idx < 0 or idx >= player.strategy_zones.size() or not player.strategy_zones[idx].is_empty():
		return -1  # no room: nothing could be played, so no lock kept it out
	var blocker := queries.opponent_strategy_plays_blocker(player_id)
	if blocker.is_empty() and source == EnterZone.Source.HAND:
		blocker = queries.opponent_strategy_card_blocker(player_id, card)
	if not blocker.is_empty():
		check_timing.note_passive_stopped(queries.active_card_owner(blocker), blocker, GameEvents.PASSIVE_STRATEGY_LOCK)
		if source == EnterZone.Source.DECK:
			# Silently: the card goes back to the hidden deck it never left
			# in the rules' eyes; the stop line explains the missing play.
			take_origin(card)
			_shuffle_into_deck(player_id, [card])
			change_finish.found_card_returned()
		return -1
	return enter_zone.play_strategy(player_id, card, source, true, idx)


func move_strategy_card_under_zone(player: PlayerState, strat_idx: int, zone_idx: int) -> bool:
	## "Place a card from your strategy zone under <battle card>": move the
	## strategy card to the bottom of zone_idx's stack. This is a move, not a
	## discard, so strategy-discarded triggers and the discard interceptor do
	## not apply; the card's own on_strategy_area_left enters standby. Settled
	## as a STRATEGY_LEFT change (ChangeFinish, ADR 0013): logged
	## (GameLog.strategy_left, under the zone), flown (CardFlight.CAUSE_MOVE),
	## reported, then the crush (11.1.2.1). Cards
	## that were stacked under the strategy (RAGE markers) are dropped, as
	## discard_strategy_from_zone does. Returns false (nothing
	## moves) when the strategy zone or the target zone is empty.
	if strat_idx < 0 or strat_idx >= player.strategy_zones.size():
		return false
	var card: Dictionary = player.strategy_zones[strat_idx]
	if card.is_empty() or zone_idx < 0 or zone_idx >= 8 or not player.zone_has_cards(zone_idx):
		return false
	player.clear_strategy_zone(strat_idx)
	player.add_card_under_zone(zone_idx, card)
	change_finish.settle(ChangeFinish.Change.strategy_left(player.player_id, card, strat_idx,
			LogPlace.location(player.player_id, LogPlace.AREA_ZONE, zone_idx), CardFlight.CAUSE_MOVE, false,
			GameLog.strategy_left(player.player_id, card.get("id", ""), zone_idx)))
	return true


func place_cards_under_monster(player_id: int, cards: Array[Dictionary]) -> void:
	## "Place <cards> under your monster card" / "underneath this card" (the
	## invading monster): append them to the bottom of the player's
	## monster_stack, under the topmost card, which stays the invading
	## monster. Each card is first removed from the player's discard pile or
	## monster deck if it is still there (safe to call with cards already
	## taken out, e.g. by search_discard). The invading monster is the whole
	## stack (3.3.2) and stacked cards move together (3.2.4), so a monster
	## played on top keeps them. Going under a card is no Leave (GLOSSARY):
	## fires no trigger, submits nothing to standby, never prompts. Settled
	## as PLACE_UNDER changes (ChangeFinish, ADR 0013): one line
	## (GameLog.effect_placed_under_monster, attributed to the effect
	## controller's card), then the flights (CAUSE_PLACE_UNDER, one group: from
	## the discard pile, the monster deck or where a primitive took each), then
	## the crush (it finds nothing: under the monster is in no zone). No-op
	## when empty.
	if cards.is_empty():
		return
	var player := game_state.players[player_id]
	var known: Array[Dictionary] = []
	var revealed: Array[bool] = []
	for card in cards:
		if player.remove_from_discard(card):
			known.append(LogPlace.location(player_id, LogPlace.AREA_DISCARD))
		elif player.remove_from_monster_deck(card):
			known.append(LogPlace.location(player_id, LogPlace.AREA_MONSTER_DECK))
		else:
			known.append({})
		revealed.append(true)  # under the monster is public: the log names them
	player.add_cards_under_monster(cards)
	var monster := LogPlace.location(player_id, LogPlace.AREA_MONSTER)
	_settle_put(cards, monster, revealed, known, _place_under_of(player_id, monster,
			GameLog.effect_placed_under_monster(player_id, _controller_source_id(), cards)))


func move_zone_card_under_zone(player: PlayerState, from_zone: int, to_zone: int) -> bool:
	## "Put this card under <card> in your zones" — a Move (EnterZone.move_under).
	## Returns false (nothing moves) for the same zone or when either zone is empty.
	return enter_zone.move_under(player.player_id, from_zone, to_zone)


func return_cards_under_top_to_hand(player: PlayerState, zone_idx: int) -> Array[Dictionary]:
	## "Add all cards under this card to your hand": strip the cards under a
	## zone's top card into the owner's hand (logged as one add). The top card
	## stays. Synchronous, so replacement hooks (on_would_be_destroyed) can call
	## it. Returns the cards added, top-of-stack first ([] when none).
	## Settled as PILE traffic (ChangeFinish, ADR 0013): add_cards_to_hand's
	## line, then their flight zone → hand as CardFlight CAUSE_DESTROY: its
	## one caller is a <Destroy> replacement (EBP03-052: the cards under it go
	## to the hand instead; hunterdurbin/godzilla-sim-issue-tracker#245). A
	## caller that is no destroy needs a cause of its own.
	var under: Array[Dictionary] = []
	if zone_idx < 0 or zone_idx >= 8:
		return under
	under.assign(player.remove_cards_under_top(zone_idx))
	if under.is_empty():
		return under
	_from_public_area(under)
	player.add_cards_to_hand(under)
	change_finish.settle(ChangeFinish.Change.pile(under, LogPlace.location(player.player_id, LogPlace.AREA_ZONE, zone_idx),
			LogPlace.location(player.player_id, LogPlace.AREA_HAND), CardFlight.CAUSE_DESTROY,
			_added_to_hand_line(player.player_id, under)))
	return under


func send_cards_under_top_to_discard(player: PlayerState, zone_idx: int) -> Array[Dictionary]:
	## "Send all cards underneath this card to your discard pile"
	## (EBP05-035): strip the cards under a zone's top card to the owner's
	## discard pile (a token is removed from the game instead, 9.1.4.2),
	## logged as one discard line attributed to the effect now resolving. The
	## top card stays; no Leave, fires nothing, never prompts. Settled as
	## PILE traffic (ChangeFinish, ADR 0013): the line, then their flight
	## zone → discard pile (CardFlight CAUSE_EFFECT_DISCARD). Returns the
	## cards stripped, top-of-stack first ([] when none).
	var under: Array[Dictionary] = []
	if zone_idx < 0 or zone_idx >= 8:
		return under
	under.assign(player.remove_cards_under_top(zone_idx))
	if under.is_empty():
		return under
	banish_or_discard(player, under)
	change_finish.settle(ChangeFinish.Change.stack_discarded(player.player_id, under,
			LogPlace.location(player.player_id, LogPlace.AREA_ZONE, zone_idx), CardFlight.CAUSE_EFFECT_DISCARD,
			_effect_discard_token(player.player_id, discarded_of(under), false)))
	return under


func get_cards_under_top(player: PlayerState, zone_idx: int) -> Array:
	## Return the zone stack excluding the top card (cards stacked under).
	if zone_idx < 0 or zone_idx >= 8:
		return []
	var stack: Array = player.zones[zone_idx]
	if stack.size() <= 1:
		return []
	return stack.slice(1)


func place_card_under_strategy_zone(player: PlayerState, card: Dictionary, strat_idx: int) -> void:
	## Place a card under the top card of a strategy zone (into strategy_zone_stacks).
	## Used by EBP04-089 (Inherited Life) to track rage card placements.
	if strat_idx < 0 or strat_idx >= player.strategy_zone_stacks.size():
		return
	player.add_card_under_strategy(strat_idx, card)


func place_battle_cards_under_strategy(player_id: int, zone_indices: Array[int], strategy_card: Dictionary) -> int:
	## "Place <battle cards in your zones> underneath this card, keeping them
	## stacked" (EBP05-058): each listed zone's whole stack goes under
	## `strategy_card` (LeaveZone.place_under_strategy, which settles them:
	## one line, GameLog.effect_placed_under_strategy, attributed to the
	## effect controller's card, then each stack's flight,
	## CardFlight.CAUSE_PLACE_UNDER_STRATEGY, one group) — neither a Move nor
	## a Leave, so it fires nothing; tokens go too. Never prompts. Returns
	## the number of stacks placed.
	return leave_zone.place_under_strategy(player_id, zone_indices, strategy_card).size()


func play_stacks_under_strategy(player_id: int, strategy_card: Dictionary) -> int:
	## "Play each battle card underneath it, keeping them stacked. (You choose
	## the zones they are played in.)" (EBP05-058,
	## hunterdurbin/godzilla-sim-issue-tracker#65 row 4): take every stack
	## placed under `strategy_card` and play each, still stacked
	## (EnterZone.enter_stack): no rank restriction, the top card's <Enter>
	## fires. The owner picks which stack goes next
	## (select_from_cards over the top cards, when more than one is left) and
	## its zone (select_zone), each stack into a different zone if possible
	## (5.11.1.3; `_zones_to_avoid` keeps the only zone a waiting stack has
	## left for it). A stack with no zone it may enter (the monster's zone,
	## outside the top card's required zones — EBP04-067 — or any while the top
	## card's own play condition is not met — EBP01-073; both EC-3 in
	## comprehensive_rules/edge-cases.md — or an opponent's lock — Q270 on
	## EBP02-055: "Q: Does this effect also prevent cards from being played via
	## effects such as 【Evolution】? A: Yes, it does.") goes to the discard pile, tokens removed from
	## the game (9.1.4.2). Prompts; returns the number of stacks played.
	var pid := player_id
	var player := game_state.players[pid]
	var remaining: Array = player.take_stacks_under_strategy(str(strategy_card.get("id", "")))
	var used_zones: Array[int] = []
	var played: int = 0
	while not remaining.is_empty():
		var stack: Array = remaining[0]
		if remaining.size() > 1:
			var tops: Array[Dictionary] = []
			for s: Array in remaining:
				tops.append(s[0])
			var picked: Dictionary = await select_from_cards(pid, tops, tops,
					"STR_EFF_PLAY_STACK_PICK", false)
			for s: Array in remaining:
				if not picked.is_empty() and s[0].get("id", "") == picked.get("id", ""):
					stack = s
					break
		remaining.erase(stack)
		# Where the stack flies from: the strategy card's zone (-1 once it has
		# left the area).
		var strat_idx := player.get_strategy_zone_index_of(str(strategy_card.get("id", "")))
		var top: Dictionary = stack[0]
		# "If possible" (5.11.1.3): with every zone taken all open again; a
		# card whose own zones are taken reuses those alone.
		var waiting: Array[Dictionary] = []
		for s: Array in remaining:
			waiting.append(s[0])
		var avoid: Array[int] = []
		if _open_zones(pid, {}, [], used_zones).is_empty():
			used_zones.clear()
		if not _open_zones(pid, top, [], used_zones).is_empty():
			avoid = _zones_to_avoid(pid, top, waiting, [], used_zones)
		var enter_at := func(z: int) -> bool: return enter_zone.enter_stack(pid, stack, z, strat_idx)
		var zone_idx: int = await _prompt_zone_and_enter(pid, top, [], avoid,
				PromptText.of("STR_EFF_PLAY_ZONES_FMT", [PromptText.card(top)]), false, enter_at)
		if zone_idx < 0:
			banish_or_discard(player, stack)
			# Settled as PILE traffic (ChangeFinish, ADR 0013): the line, then
			# the flight (none once the strategy card has left its zone).
			var stack_from: Dictionary = LogPlace.location(pid, LogPlace.AREA_STRATEGY, strat_idx) \
					if strat_idx >= 0 else {}
			change_finish.settle(ChangeFinish.Change.stack_discarded(pid, stack, stack_from,
					CardFlight.CAUSE_EFFECT_DISCARD, _effect_discard_token(pid, discarded_of(stack), false)))
			continue
		used_zones.append(zone_idx)
		played += 1
	return played


func get_cards_under_strategy_top(player: PlayerState, strat_idx: int) -> Array:
	## Return cards stacked under a strategy zone's top card.
	if strat_idx < 0 or strat_idx >= player.strategy_zone_stacks.size():
		return []
	return player.strategy_zone_stacks[strat_idx]


func return_discard_to_hand(player_id: int, card: Dictionary) -> void:
	## Move a card from a player's discard pile to their hand and fire
	## on_card_returned_from_discard triggers. Safe to call when the card has already
	## been popped from discard (e.g. by search_discard) — the erase becomes a no-op.
	## Settles one return from the discard pile (ChangeFinish, ADR 0013): the
	## return's line, attributed to the effect controller's card, its flight
	## (face up: the pile is public) from the discard pile or where a
	## primitive took it, then the watchers.
	var player := game_state.players[player_id]
	var known: Dictionary = {}
	if player.remove_from_discard(card):
		known = LogPlace.location(player_id, LogPlace.AREA_DISCARD)
	player.add_to_hand(card)
	# {} (no known origin): it flies nothing.
	var from := _single_origin(card, LogPlace.location(player_id, LogPlace.AREA_HAND), known)
	change_finish.settle(ChangeFinish.Change.return_from_discard(player_id, [card], from,
			GameLog.effect_returned_card_to_hand(player_id, _controller_source_id(), card.get("id", ""))))


func add_card_to_hand(player_id: int, card: Dictionary) -> void:
	## Add a card to a player's hand and log it, attributed to the effect controller's
	## card. The card must already be removed from wherever it came from
	## (deck top reveal, search result, etc.). Use this instead of a raw hand.append
	## so the add is visible in the game log. For returns from the discard pile use
	## return_discard_to_hand instead — it also fires on_card_returned_from_discard.
	## A card from a hidden area (a deck search) that the effect did not
	## reveal is only counted in the log (_consume_hidden). Settled as PILE
	## traffic (ChangeFinish, ADR 0013): the line, then its flight
	## (CardFlight.CAUSE_ADD_TO_HAND) from where a primitive took it.
	var revealed := _revealed_now([card])
	game_state.players[player_id].add_to_hand(card)
	var line := GameLog.effect_added_card_to_hand(player_id, _controller_source_id(), card.get("id", ""),
			_consume_hidden(card))
	var hand := LogPlace.location(player_id, LogPlace.AREA_HAND)
	_settle_put([card], hand, revealed, [], _pile_of(hand, CardFlight.CAUSE_ADD_TO_HAND, line))


func add_cards_to_hand(player_id: int, cards: Array[Dictionary]) -> void:
	## Batch variant of add_card_to_hand: append a set of simultaneously-added cards
	## to a player's hand and log them as a single combined line, settled as
	## add_card_to_hand's (their flights one group). No-op when empty.
	if cards.is_empty():
		return
	var revealed := _revealed_now(cards)
	game_state.players[player_id].add_cards_to_hand(cards)
	var line := _added_to_hand_line(player_id, cards)
	var hand := LogPlace.location(player_id, LogPlace.AREA_HAND)
	_settle_put(cards, hand, revealed, [], _pile_of(hand, CardFlight.CAUSE_ADD_TO_HAND, line))


func _added_to_hand_line(player_id: int, cards: Array[Dictionary]) -> Dictionary:
	## add_cards_to_hand's one line: cards that come from a hidden area
	## unrevealed are only counted (_consume_hidden), the others named.
	var named: Array[Dictionary] = []
	var hidden: Array[Dictionary] = []
	for card in cards:
		if _consume_hidden(card):
			hidden.append(card)
		else:
			named.append(card)
	return GameLog.effect_added_cards_to_hand(player_id, _controller_source_id(), named, hidden)


func put_card_on_top_of_deck(player_id: int, card: Dictionary) -> void:
	## Place a card on top of (the front of) a player's main deck and log it,
	## attributed to the effect controller's card. Safe to call when the
	## card has already been popped from discard (e.g. by search_discard) — the
	## erase becomes a no-op. Use this instead of a raw main_deck.push_front
	## so the placement is visible in the game log.
	## From the discard pile (or revealed) the line names the card; from the
	## hand unrevealed it only counts it (_consume_hidden). Settled as a
	## DECK_PUT (ChangeFinish, ADR 0013): the line, then its flight
	## (CardFlight.CAUSE_DECK_MOVE) from where it was.
	var player := game_state.players[player_id]
	var known: Array[Dictionary] = [{}]
	if player.remove_from_discard(card):
		known[0] = LogPlace.location(player_id, LogPlace.AREA_DISCARD)
		_from_public_area([card])
	player.put_on_deck_top(card)
	var revealed := _revealed_now([card])
	var line := GameLog.effect_put_card_on_top_of_deck(player_id, _controller_source_id(), card.get("id", ""),
			_consume_hidden(card))
	_settle_put([card], LogPlace.location(player_id, LogPlace.AREA_DECK), revealed, known,
			_deck_put_of(player_id, CardFlight.CAUSE_DECK_MOVE, line, false))


func put_card_on_bottom_of_deck(player_id: int, card: Dictionary) -> void:
	## Place a card (already removed from wherever it was, e.g. via
	## take_hand_card) on the bottom of (the back of) a player's main deck and
	## log it, attributed to the effect controller's card. The line names the card when
	## it comes from a public area (search_discard) or was revealed ("reveal
	## … and place it on the bottom of your deck", ESD04-001: reveal first);
	## from the hand unrevealed it only counts it (_consume_hidden). Settled
	## as put_card_on_top_of_deck's.
	var revealed := _revealed_now([card])
	game_state.players[player_id].put_on_deck_bottom(card)
	var line := GameLog.effect_put_card_on_bottom_of_deck(player_id, _controller_source_id(), card.get("id", ""),
			_consume_hidden(card))
	_settle_put([card], LogPlace.location(player_id, LogPlace.AREA_DECK), revealed, [],
			_deck_put_of(player_id, CardFlight.CAUSE_DECK_MOVE, line, false))


func shuffle_discard_into_deck(player_id: int) -> int:
	## Return every card from a player's discard pile to their main deck and shuffle.
	## Discard is public and the deck is private, so the move must be logged for both
	## players. Delegates to PlayerState._reshuffle_discard so the move is token-safe
	## and emits the same discard_reshuffled signal as an empty-deck draw, on
	## which `_log_reshuffle` settles one shuffled DECK_PUT (ChangeFinish, ADR
	## 0013): the single (clickable) log entry, the pile flying into the deck
	## (CAUSE_DECK_REFILL), then the deck's shuffle (watch_players). Returns
	## cards moved. Use this instead of a raw main_deck.append_array +
	## discard_pile.clear.
	## When the effect controller may not return this discard pile
	## (EffectQueries.is_discard_return_prevented, EBP05-020) only the deck
	## is shuffled ("then shuffle" still happens: `_settle_shuffle`, its
	## shuffle line and flight alone) and 0 is returned; the preventing card is noted
	## and logged (CheckTiming.note_passive_stopped discard_return_block).
	var preventer := queries.discard_return_preventer(player_id)
	if not preventer.is_empty():
		check_timing.note_passive_stopped(player_id, preventer, GameEvents.PASSIVE_DISCARD_RETURN_BLOCK)
		game_state.players[player_id].shuffle_deck()
		_settle_shuffle(player_id)
		return 0
	return game_state.players[player_id]._reshuffle_discard().size()
