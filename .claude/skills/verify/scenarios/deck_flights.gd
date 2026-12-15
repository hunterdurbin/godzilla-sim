extends RefCounted
## Deck and remaining card flights (hunterdurbin/godzilla-sim-issue-tracker#248),
## each for both seats; run with SCENARIO_BOT=1 so seat 1's hand is face down
## (the viewer is seat 0):
##   A: a deck search to the hand, unrevealed: the deck jostles (the search's
##      shuffle), the card flies deck → hand (face down for seat 1's);
##   B: a revealed search: the card flips on the deck, then flies face up
##      (into seat 1's face-down hand, turning face down as it lands);
##   C: a hand card revealed: it flips at the hand;
##   D: a hand card put on the bottom of the deck;
##   E: a discard-pile card returned to the hand, one put on top of the deck;
##   F: the discard pile shuffled into the deck (refill), then the jostle;
##   G: a mill, deck → discard pile;
##   H: a discard-pile card placed under a zone card, and under the monster;
##   I: a token destroyed: removed from the game, it fades where it stood;
##   J: the 11.4 cleanup: a strategy card on a zone flies to the discard pile;
##   K: a strategy card destroyed into an intercepting zone card (EBP02-012)
##      in zone 8 flies under it (the #245 carry-over, board side);
##   L: the board and the engine agree once the queue is empty.
## Run: SCENARIO_BOT=1 .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/deck_flights.gd

const TOKEN := "EBP02-T01"
const INTERCEPTOR := "EBP02-012"


func _pb(v: Node, pid: int) -> Control:
	return v.board.player1_board if pid == 0 else v.board.player2_board


func _state(v: Node, label: String, pid: int) -> void:
	var q: FlightQueue = v.board.flight_queue
	var pb := _pb(v, pid)
	v.note("%s seat%d busy=%s flying=%d deck=%s/%d discard=%s/%d hand=%d" % [
			label, pid, q.is_busy(), q._flying.size(), pb._deck_count_badge.text,
			v.gs.players[pid].main_deck.size(), pb._discard_count_badge.text,
			v.gs.players[pid].discard_pile.size(), v.gs.players[pid].hand.size()])


func _watch(v: Node, label: String, pid: int, shots: Array[float]) -> void:
	_state(v, "%s queued" % label, pid)
	var t := 0.0
	for at in shots:
		await v.wait(at - t)
		t = at
		_state(v, "%s t=%.2f" % [label, at], pid)
		v.shot("%s_t%03d" % [label, int(at * 100)])
	for _i in range(80):
		if not v.board.flight_queue.is_busy():
			break
		await v.wait(0.05)
	v.close_overlays()
	_state(v, "%s drained" % label, pid)
	v.shot("%s_landed" % label)


func _as_effect(v: Node, pid: int, body: Callable) -> void:
	await v.h.check_timing.run_effect(pid, {"id": "SCENARIO"}, body)


## What search_deck / take_hand_card do without their prompt: take a card
## out of an area and note where it came from (CardMover.take_origin).
func _taken(v: Node, pid: int, card: Dictionary, area: String) -> Dictionary:
	v.h.mover._note_taken([card], LogPlace.location(pid, area))
	return card


func _deck_battle(v: Node, pid: int) -> Dictionary:
	var deck: Array = v.gs.players[pid].main_deck
	for i in range(deck.size()):
		if int(deck[i].get("card_type", -1)) == CardEnums.CardType.BATTLE:
			return v.ed.remove_from_deck(pid, i)
	return {}


func _deck_strategy(v: Node, pid: int) -> Dictionary:
	var deck: Array = v.gs.players[pid].main_deck
	for i in range(deck.size()):
		if int(deck[i].get("card_type", -1)) == CardEnums.CardType.STRATEGY:
			return v.ed.remove_from_deck(pid, i)
	return v.ed.mint_card("ESD01-016")


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	await v.wait(1.0)
	for pid in [0, 1]:
		var player: PlayerState = v.gs.players[pid]
		var s := "s%d_" % pid

		# A: an unrevealed deck search.
		var found := _taken(v, pid, _deck_battle(v, pid), LogPlace.AREA_DECK)
		_as_effect(v, pid, func() -> void:
			v.h.shuffle_cards_into_deck(pid, [] as Array[Dictionary])
			v.h.add_card_to_hand(pid, found))
		await _watch(v, s + "a_search", pid, [0.15, 0.55, 0.75])

		# B: a revealed search.
		var shown := _taken(v, pid, _deck_battle(v, pid), LogPlace.AREA_DECK)
		_as_effect(v, pid, func() -> void:
			v.h.reveal([shown] as Array[Dictionary])
			v.h.add_card_to_hand(pid, shown))
		await _watch(v, s + "b_revealed", pid, [0.1, 0.6, 1.2, 1.45])

		# C: a hand card revealed.
		_as_effect(v, pid, func() -> void:
			v.h.reveal([player.hand[0]] as Array[Dictionary]))
		await _watch(v, s + "c_reveal_hand", pid, [0.1, 0.5])

		# D: a hand card to the bottom of the deck.
		var hand_card := _taken(v, pid, v.ed.remove_from_hand(pid, 0), LogPlace.AREA_HAND)
		_as_effect(v, pid, func() -> void: v.h.put_card_on_bottom_of_deck(pid, hand_card))
		await _watch(v, s + "d_hand_to_deck", pid, [0.05, 0.2])

		# E: recursion out of the discard pile.
		v.ed.add_to_discard(pid, _deck_battle(v, pid))
		v.ed.add_to_discard(pid, _deck_battle(v, pid))
		await v.wait(0.3)
		_as_effect(v, pid, func() -> void:
			v.h.return_discard_to_hand(pid, player.discard_pile.back())
			v.h.put_card_on_top_of_deck(pid, player.discard_pile.back()))
		await _watch(v, s + "e_recursion", pid, [0.15, 0.45])

		# F: the discard pile refills the deck.
		for _i in range(3):
			v.ed.add_to_discard(pid, _deck_battle(v, pid))
		await v.wait(0.3)
		_as_effect(v, pid, func() -> void: v.h.shuffle_discard_into_deck(pid))
		await _watch(v, s + "f_refill", pid, [0.15, 0.4, 0.7])

		# G: a mill.
		var ctx := EffectContext.create(v.gs, pid, {"id": "SCENARIO"}, v.h)
		_as_effect(v, pid, func() -> void: await ctx.mill(2, false))
		await _watch(v, s + "g_mill", pid, [0.15, 0.3])

		# H: under a zone card, and under the monster, from the discard pile.
		var zone := 2 if pid == 0 else 4
		v.ed.add_to_zone(pid, zone, _deck_battle(v, pid), true)
		v.ed.add_to_discard(pid, _deck_battle(v, pid))
		v.ed.add_to_discard(pid, _deck_battle(v, pid))
		await v.wait(0.3)
		_as_effect(v, pid, func() -> void:
			v.h.place_card_under_zone(player, player.discard_pile.back(), zone)
			v.h.place_cards_under_monster(pid, [player.discard_pile.back()] as Array[Dictionary]))
		await _watch(v, s + "h_place_under", pid, [0.15, 0.4])

		# I: a token destroyed.
		var token_zone := 5
		_as_effect(v, pid, func() -> void: v.h.create_token_in_zone(player, TOKEN, token_zone))
		await _watch(v, s + "i_token_made", pid, [])
		_as_effect(v, 1 - pid, func() -> void: await v.h.destroy_zones(player, [token_zone] as Array[int]))
		await _watch(v, s + "i_token_removed", pid, [0.1, 0.25])

		# J: the 11.4 cleanup.
		v.ed.add_to_zone(pid, 6, _deck_strategy(v, pid), true)
		await v.wait(0.3)
		v.shot(s + "j_illegal_before")
		v.h.check_timing.perform_rule_actions()
		await _watch(v, s + "j_illegal", pid, [0.1, 0.25])

	# K: a strategy card destroyed into an intercepting zone card: seat 0
	# answers EBP02-012's "may" with Yes.
	v.ed.add_to_zone(0, 7, v.ed.mint_card(INTERCEPTOR), true)  # it intercepts from zone 8
	v.ed.set_strategy(0, 0, _deck_strategy(v, 0))
	await v.wait(0.4)
	v.shot("k_intercept_before")
	_as_effect(v, 1, func() -> void: await v.h.destroy_strategy_zone(v.gs.players[0], 0))
	await v.wait(0.3)
	v.tm.player_input.resolve_choice(0)
	v.close_overlays()
	await _watch(v, "k_intercept", 0, [0.1, 0.25])
	v.note("K zone 8 stack = %d" % v.gs.players[0].get_zone_stack(7).size())

	await v.check_sync(0, "L seat0_sync")
	await v.check_sync(1, "L seat1_sync")
