extends RefCounted
## Showcase flights (hunterdurbin/godzilla-sim-issue-tracker#244): each play
## kind flies to the middle of the board, holds, and lands; a resolving
## ability's card leaves its place and comes back. Shots `<kind>_hold`
## (mid-showcase) and `<kind>_landed` for:
##   battle   the Play action, seat 0, hand → Zone 3
##   evolve   Evolve onto Zone 4's Baby Godzilla, deck → zone
##   token    a token (EBP02-T01) appears mid-board → Zone 5; its <Enter>
##            resolves right after, and a card's play shows once
##            (hunterdurbin/godzilla-sim-issue-tracker#239 row 24:
##            `token_enter_settled` shows the board settled)
##   activate an ability used later (the Zone 3 card's, resolved on the
##            spot) leaves its place for the middle and comes back
##   strategy the Activate action, hand → strategy zone (drawn turned)
##   monster  the Play Monster action, hand → invading monster
##   rankup   a monster card from the monster deck (the counter rank-up's
##            primitive) → invading monster
##   opp      seat 1 plays a battle card and a strategy card in one frame:
##            they showcase one after another
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/showcase_plays.gd <shots>

const HOLD_AT := 0.65
const LANDED_AT := 1.6


func _note_flights(v: Node) -> void:
	v.tm.events.card_flight.connect(func(f: Dictionary) -> void:
		v.note("flight %s %s %s → %s" % [f[CardFlight.KEY_CAUSE], f[CardFlight.KEY_CARD_IDS],
				f[CardFlight.KEY_FROM], f[CardFlight.KEY_TO]]))


func _capture(v: Node, kind: String) -> void:
	await v.wait(HOLD_AT)
	v.shot(kind + "_hold")
	await v.wait(LANDED_AT - HOLD_AT)
	await _drained(v)
	v.shot(kind + "_landed")


func _drained(v: Node) -> void:
	for _i in range(60):
		if not v.board.flight_queue.is_busy():
			break
		await v.wait(0.1)
	await v.wait(0.2)
	v.close_overlays()


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	_note_flights(v)
	var p0: PlayerState = v.gs.players[0]
	v.ed.set_monster_zone(1, 7) # every rank is playable
	v.ed.set_monster_zone(0, 1)
	await v.wait(0.5)

	# battle: the Play action
	v.ed.add_to_hand(0, v.ed.mint_card("EBP02-031"))
	await v.wait(0.3)
	v.act(CardEnums.ActionType.PLAY_BATTLE, {"hand_index": p0.hand.size() - 1, "zone_index": 2})
	await _capture(v, "battle")

	# evolve: onto Baby Godzilla in Zone 4
	v.ed.add_to_zone(0, 3, v.ed.mint_card("EBP02-030"), true)
	await v.wait(0.3)
	v.h.enter_zone.enter(0, v.ed.mint_card("EBP02-033"), 3, EnterZone.Source.EVOLUTION)
	await _capture(v, "evolve")

	# token, then its <Enter> resolving (by its play: no showcase)
	v.ed.set_rage(1, 2)
	v.h.create_token_in_zone(p0, "EBP02-T01", 4)
	v.h.check_timing.resolve()
	await v.wait(HOLD_AT)
	v.shot("token_hold")
	await v.wait(2.1 - HOLD_AT) # past the play's showcase (~1.4 s); its <Enter> shows none
	v.shot("token_enter_settled")
	await _drained(v)

	# activate: an ability used later still showcases (row 24)
	v.h.check_timing.run_effect(0, p0.get_zone_top_card(2), func() -> void: pass, "on_phase_start")
	await _capture(v, "activate")

	# strategy: the Activate action (its text resolves after: an activation)
	v.ed.add_to_hand(0, v.ed.mint_card("EBP04-089"))
	await v.wait(0.3)
	v.act(CardEnums.ActionType.PLAY_STRATEGY, {"hand_index": p0.hand.size() - 1})
	await _capture(v, "strategy")

	# monster: the Play Monster action, the next rank from the hand
	var next := _monster_of_rank(p0, int(p0.current_monster.get("rank", 1)) + 1)
	if not next.is_empty():
		v.ed.remove_from_monster_deck(0, p0.monster_deck.find(next))
		v.ed.add_to_hand(0, next)
		await v.wait(0.3)
		v.act(CardEnums.ActionType.PLAY_MONSTER, {"hand_index": p0.hand.size() - 1})
		await _capture(v, "monster")

	# rankup: from the monster deck
	var up := _monster_of_rank(p0, int(p0.current_monster.get("rank", 1)) + 1)
	if not up.is_empty():
		v.tm.action_handler.plays.play_monster_from_effect(v.gs, 0, up)
		await _capture(v, "rankup")

	# opp: two plays in one frame, showcased in order
	var p1: PlayerState = v.gs.players[1]
	v.ed.add_to_hand(1, v.ed.mint_card("EBP02-031"))
	v.ed.add_to_hand(1, v.ed.mint_card("EBP04-089"))
	await v.wait(0.5)
	var battle: Dictionary = p1.hand[p1.hand.size() - 2]
	var strat: Dictionary = p1.hand[p1.hand.size() - 1]
	v.h.enter_zone.enter(1, battle, 1, EnterZone.Source.HAND)
	v.h.enter_zone.play_strategy(1, strat, EnterZone.Source.HAND)
	await v.wait(HOLD_AT)
	v.shot("opp_first_hold")
	await v.wait(1.4)
	v.shot("opp_second_hold")
	await _drained(v)
	v.shot("opp_landed")

	await v.check_sync(0, "sync_seat0")
	await v.check_sync(1, "sync_seat1")


func _monster_of_rank(p: PlayerState, rank: int) -> Dictionary:
	for card: Dictionary in p.monster_deck:
		if int(card.get("rank", 0)) == rank:
			return card
	return {}
