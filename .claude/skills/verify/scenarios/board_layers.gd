extends RefCounted
## Board draw layers (BoardZ; hunterdurbin/godzilla-sim-issue-tracker#255).
##   A  seat 1 plays a battle card (a Showcase from its hand stand-in) and,
##      in the same frame, an effect destroys two of seat 0's zone cards near
##      the board's middle (zones 6-8): the follow-up stand-ins, made after
##      the Showcase's, must draw under it. Shots `a_t020`, `a_t035`, `a_t050`.
##   B  a deck search opens while a Showcase and a destroy still play: the
##      search overlay draws over every flight card. Shots `b_search_*`.
##   C  a card zoom opens while a Showcase holds: the zoom draws over it.
##      Shot `c_zoom`.
## Each part prints `RESULT <part> ...` and `FAIL ...` on a broken order
## (z read off the live nodes; a top_level flight card wins a tie).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/board_layers.gd <shots>
## (SCENARIO_MOBILE=1 for the mobile layout; SCENARIO_SEATS=4 SCENARIO_LOCAL=0 for All
## Together, seat 0 drawn at the bottom).
## Assumes the viewer is seat 0, drawn at the bottom: part A's destroyed
## zones (6-8, indices 5-7) are picked to sit near the middle of that
## layout, and part B's search_deck(0, ...) is not awaited, so its overlay
## must open on the viewer's own board. With another seat at the bottom the
## parts still run but no longer test what they name (Q323).

const DRAINED_TICKS := 80


func _as_effect(v: Node, pid: int, body: Callable) -> void:
	await v.h.check_timing.run_effect(pid, {"id": "SCENARIO"}, body)


func _take(v: Node, pid: int) -> Dictionary:
	var deck: Array = v.gs.players[pid].main_deck
	for i in range(deck.size()):
		if int(deck[i].get("card_type", -1)) == CardEnums.CardType.BATTLE:
			return v.ed.remove_from_deck(pid, i)
	return {}


func _flight_cards(v: Node) -> Array[Control]:
	var out: Array[Control] = []
	for node in v.board.get_tree().get_nodes_in_group(FlightQueue.FLIGHT_CARD_GROUP):
		if is_instance_valid(node) and not node.is_queued_for_deletion() and node.visible:
			out.append(node as Control)
	return out


func _drained(v: Node) -> void:
	for _i in range(DRAINED_TICKS):
		if not v.board.flight_queue.is_busy():
			break
		await v.wait(0.1)
	await v.wait(0.2)
	v.close_overlays()
	await v.wait(0.3)


## The Showcase (the largest flight card, scaled up mid-board) over every
## other flight card: 1 when it is, -1 when a flight card draws over it, 0
## when no Showcase is mid-board.
func _check_showcase(v: Node, label: String) -> int:
	var cards := _flight_cards(v)
	var showcase: Control = null
	for c in cards:
		if showcase == null or c.scale.x > showcase.scale.x:
			showcase = c
	if showcase == null or showcase.scale.x < 1.2:
		v.note("RESULT %s no Showcase mid-board" % label)
		return 0
	var under := 0
	for c in cards:
		if c == showcase:
			continue
		var over: bool = showcase.z_index > c.z_index \
				or (showcase.z_index == c.z_index and showcase.get_index() > c.get_index())
		if not over:
			under += 1
			v.note("FAIL %s Showcase z %d idx %d under a flight card z %d idx %d" % [label,
					showcase.z_index, showcase.get_index(), c.z_index, c.get_index()])
	v.note("RESULT %s flight_cards=%d showcase_z=%d others_over_it=%d" % [label, cards.size(),
			showcase.z_index, under])
	return 1 if under == 0 else -1


## `overlay` strictly over every flight card (a tie goes to a top_level card).
func _check_over(v: Node, label: String, overlay: Control) -> bool:
	var cards := _flight_cards(v)
	var bad := 0
	for c in cards:
		if overlay.z_index <= c.z_index:
			bad += 1
	v.note("RESULT %s visible=%s overlay_z=%d flight_cards=%d over_it=%d" % [label,
			overlay.visible, overlay.z_index, cards.size(), bad])
	if bad > 0 or not overlay.visible:
		v.note("FAIL %s" % label)
	return bad == 0 and overlay.visible


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	var p0: PlayerState = v.gs.players[0]
	var p1: PlayerState = v.gs.players[1]
	v.ed.set_monster_zone(1, 7)
	v.ed.set_monster_zone(0, 1)
	await v.wait(0.8)
	var ok := true

	# --- A: a Showcase and its follow-up destroy, queued in one frame ---
	# Zones 6-8: the row nearest the board's middle, under the Showcase.
	v.ed.add_to_zone(0, 5, _take(v, 0), true)
	v.ed.add_to_zone(0, 6, _take(v, 0), true)
	v.ed.add_to_zone(0, 7, _take(v, 0), true)
	v.ed.add_to_hand(1, v.ed.mint_card("EBP02-031"))
	await v.wait(0.6)
	var battle: Dictionary = p1.hand[p1.hand.size() - 1]
	v.h.enter_zone.enter(1, battle, 2, EnterZone.Source.HAND)
	_as_effect(v, 1, func() -> void: await v.h.destroy_zones(p0, [5, 6, 7] as Array[int]))
	var seen := false
	for t in ["a_t020", "a_t035", "a_t050"]:
		await v.wait(0.15 if t != "a_t020" else 0.2)
		v.shot(t)
		var state := _check_showcase(v, t)
		seen = seen or state != 0
		ok = state >= 0 and ok
	if not seen:
		v.note("FAIL A no shot caught the Showcase mid-board")
		ok = false
	await _drained(v)

	# --- B: a deck search opening while flights play ---
	v.ed.add_to_zone(1, 1, _take(v, 1), true)
	v.ed.add_to_zone(1, 3, _take(v, 1), true)
	v.ed.add_to_hand(1, v.ed.mint_card("EBP02-031"))
	await v.wait(0.6)
	var battle2: Dictionary = p1.hand[p1.hand.size() - 1]
	v.h.enter_zone.enter(1, battle2, 4, EnterZone.Source.HAND)
	_as_effect(v, 0, func() -> void: await v.h.destroy_zones(p1, [1, 3] as Array[int]))
	# Nothing matches: the overlay shows the deck with Skip, which
	# close_overlays presses (search_deck_no_match_skip.gd).
	var never := func(_card: Dictionary) -> bool: return false
	var search := func() -> void:
		await v.h.search_deck(0, never, "Board layers: search while flights play", false)
	search.call() # not awaited: the overlay waits
	await v.wait(0.5)
	v.shot("b_search_mid")
	ok = _check_over(v, "B", v.board.deck_search_overlay) and ok
	await v.wait(0.4)
	v.shot("b_search_late")
	await _drained(v)
	if v.board.deck_search_overlay.visible:
		v.board.deck_search_skip.pressed.emit()
		await v.wait(0.5)
	v.note("B search closed=%s" % (not v.board.deck_search_overlay.visible))

	# --- C: a zoom while a Showcase holds ---
	v.ed.add_to_hand(1, v.ed.mint_card("EBP02-031"))
	await v.wait(0.6)
	var battle3: Dictionary = p1.hand[p1.hand.size() - 1]
	v.h.enter_zone.enter(1, battle3, 1, EnterZone.Source.HAND)
	await v.wait(0.55)
	var zoom: CardZoomOverlayUI = v.board.card_zoom_overlay
	zoom.show_card(battle3)
	await v.wait(0.1)
	v.shot("c_zoom")
	ok = _check_over(v, "C", zoom) and ok
	zoom.hide_zoom()
	await _drained(v)

	v.note("RESULT board_layers %s" % ("PASS" if ok else "FAIL"))
