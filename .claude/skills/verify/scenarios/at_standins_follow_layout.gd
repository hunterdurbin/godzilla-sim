extends RefCounted
## All Together: stand-ins waiting behind earlier flights follow their places
## when the row is laid out again (hunterdurbin/godzilla-sim-issue-tracker#335).
## At the first main phase (whoever goes first), Normal speed: a few blocking
## reveal groups on another seat's deck, then one opponent's flights (the
## flying seat: a row seat whose turn it is not) queued behind them — four
## zone destroys, a strategy clear and two hand discards, each stood in at
## its place — then the row is laid out for the flying seat's turn (its board
## grows) and for another opponent's (it shrinks) while those stand-ins
## still wait. After each layout every
## waiting stand-in must lie in its place's current rect (a zone or strategy
## slot; a hand card over its board, `check_waiting`).
## Shots: a_queued, b_grown, c_shrunk, d_drained.
## The blocking reveals are in flight meanwhile, held at their deck: each
## must lie in its deck's current rect too (review of
## hunterdurbin/godzilla-sim-issue-tracker#335).
## RESULT line: `checked=<n> outside=<n> flying_checked=<n>
## flying_outside=<n> loose=<n> left=<n>` (pass: both outside counts, loose
## and left 0, checked and flying_checked > 0).
## Run: SCENARIO_SEED=7 SCENARIO_RES=1920x1080 SCENARIO_SEATS=4 \
##   .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/at_standins_follow_layout.gd <shots>

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
const BATTLE := "EBP01-016"
const STRATEGY := "ESD01-016"
const BLOCKING_GROUPS := 6

var _checked := 0
var _outside := 0
var _flying_checked := 0
var _flying_outside := 0
var _loose := 0


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await v.wait(1.0)
	if not await v.until_turn(v.gs.current_player_id):
		v.note("FAIL never reached a main phase")
		return
	var queue: FlightQueue = v.board.flight_queue
	var layout: AllTogetherLayout = v.board.all_together_layout
	var row: Array[int] = layout.row_seats()
	row.erase(v.gs.current_player_id)
	var flier: int = row[0]
	var other: int = row[1] if row.size() > 1 else v.gs.current_player_id
	var blocker: int = v.gs.current_player_id
	v.note("turn=%d flier=%d other=%d row=%s" % [v.gs.current_player_id, flier, other, layout.row_seats()])
	queue.loose_card_freed.connect(func(origin: String) -> void:
		_loose += 1
		v.note("LOOSE %s" % origin))
	# The flier's field: battle cards in zones 0-3 and a strategy card.
	var zone_ids: Array[String] = []
	for zone in range(4):
		var card: Dictionary = v.ed.mint_card(BATTLE)
		v.ed.add_to_zone(flier, zone, card, true)
		zone_ids.append(str(card["id"]))
	var strategy: Dictionary = v.ed.mint_card(STRATEGY)
	v.ed.set_strategy(flier, 0, strategy)
	await v.wait(0.6)
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL

	# Blocking groups first: the turn seat's deck cards revealed, one group
	# each.
	var deck: Array = v.gs.players[blocker].main_deck
	for g in range(mini(BLOCKING_GROUPS, deck.size())):
		var deck_loc := LogPlace.location(blocker, LogPlace.AREA_DECK)
		queue.enqueue(CardFlight.make([str(deck[g]["id"])], deck_loc, deck_loc,
				CardFlight.CAUSE_REVEAL, 9000 + g))
	# The flier's flights behind them, each in its own group.
	var discard := LogPlace.location(flier, LogPlace.AREA_DISCARD)
	var group := 9100
	for zone in range(4):
		queue.enqueue(CardFlight.make([zone_ids[zone]], LogPlace.location(flier, LogPlace.AREA_ZONE, zone),
				discard, CardFlight.CAUSE_DESTROY, group))
		group += 1
	queue.enqueue(CardFlight.make([str(strategy["id"])], LogPlace.location(flier, LogPlace.AREA_STRATEGY, 0),
			discard, CardFlight.CAUSE_STRATEGY_CLEAR, group))
	group += 1
	var hand: Array = v.gs.players[flier].hand
	for i in range(mini(2, hand.size())):
		queue.enqueue(CardFlight.make([str(hand[i]["id"])], LogPlace.location(flier, LogPlace.AREA_HAND),
				discard, CardFlight.CAUSE_EFFECT_DISCARD, group))
		group += 1
	await v.wait(0.1)
	_check(v, "a_queued", blocker)
	v.shot("a_queued")

	layout.on_turn_changed(flier)
	await v.wait(0.6)
	_check(v, "b_grown", blocker)
	v.shot("b_grown")

	layout.on_turn_changed(other)
	await v.wait(0.6)
	_check(v, "c_shrunk", blocker)
	v.shot("c_shrunk")

	layout.on_turn_changed(v.gs.current_player_id)
	for _i in range(120):
		if not queue.is_busy():
			break
		await v.wait(0.1)
	await v.wait(0.5)
	var left := _flight_cards(v).size()
	v.note("drained busy=%s flight cards left=%d" % [queue.is_busy(), left])
	v.shot("d_drained")
	v.note("RESULT checked=%d outside=%d flying_checked=%d flying_outside=%d loose=%d left=%d" % [
			_checked, _outside, _flying_checked, _flying_outside, _loose, left])
	FlightQueue.forced_mode = -1


## Every waiting stand-in checked against its place's rect now, and every
## card in flight (here: the blocking reveals, held at `blocker`'s deck)
## against its target's rect now; notes each.
func _check(v: Node, label: String, blocker: int) -> void:
	var result := check_waiting(v.board, label, v.note)
	_checked += result.x
	_outside += result.y
	v.note("%s waiting stand-ins checked=%d outside=%d" % [label, result.x, result.y])
	var deck_rects: Array[Rect2] = v.board.board_for(blocker).log_location_rects(LogPlace.AREA_DECK, -1, false)
	var deck := FlightQueue.card_rect_in(deck_rects[0]) if not deck_rects.is_empty() else Rect2()
	for card in _flight_cards(v):
		if not str(card.get_meta(FlightQueue.META_ORIGIN, "")).begins_with("a flying card"):
			continue
		var drawn := PlayerBoardScript.drawn_rect(card)
		var ok := deck.grow(2.0).encloses(drawn)
		_flying_checked += 1
		if not ok:
			_flying_outside += 1
		v.note("%s %s flying reveal drawn=%s deck=%s" % [label, "ok" if ok else "OUTSIDE", drawn, deck])


## Every stand-in waiting at a field or hand place of every seat's board
## (`FlightPlace.waiting_stand_ins`), checked against where its place is
## drawn now: inside a zone's or strategy slot's rect (the area's slots
## merged for index -1, any zone for the monster), and a hand card's
## middle over its board's width (a card's width to spare), within one and
## a half cards' height above or below it.
## `note(msg)` hears each one. Returns (checked, outside). Shared with
## at_bot_flights/at_bot_flights_driver.gd.
static func check_waiting(board: Node, label: String, note: Callable) -> Vector2i:
	var checked := 0
	var outside := 0
	for pboard: PlayerBoardScript in board.player_boards:
		for at in _places_of():
			var area: String = at[0]
			var index: int = at[1]
			var place := pboard.flight_place(area, index)
			for card in place.waiting_stand_ins():
				var drawn := PlayerBoardScript.drawn_rect(card)
				var rect := _place_rect(pboard, area, index, drawn)
				var ok := rect.grow(2.0).encloses(drawn) if area != LogPlace.AREA_HAND \
						else rect.has_point(drawn.get_center())
				checked += 1
				if not ok:
					outside += 1
				note.call("%s %s seat=%d %s/%d drawn=%s place=%s" % [label, "ok" if ok else "OUTSIDE",
						pboard.player_id, area, index, drawn, rect])
	return Vector2i(checked, outside)


## The [area, index] of every place that stands cards in while they wait.
static func _places_of() -> Array:
	var out: Array = [[LogPlace.AREA_HAND, -1], [LogPlace.AREA_MONSTER, -1],
			[LogPlace.AREA_STRATEGY, -1]]
	for zone in range(8):
		out.append([LogPlace.AREA_ZONE, zone])
	for slot in range(3):
		out.append([LogPlace.AREA_STRATEGY, slot])
	return out


static func _place_rect(pboard: PlayerBoardScript, area: String, index: int, drawn: Rect2) -> Rect2:
	if area == LogPlace.AREA_HAND:
		# A hand fans over its board's width, above an opponent's board and
		# below yours, and the card left the fan (the rest closed up): its
		# board as drawn now, a card's width to each side and one and a half
		# cards' height above and below.
		return pboard.get_global_rect().grow_individual(drawn.size.x, drawn.size.y * 1.5,
				drawn.size.x, drawn.size.y * 1.5)
	# The monster stands in for the zone its flight names (MonsterPlace
	# .pose_for), not where it stands now: any zone of the grid.
	var rects: Array[Rect2] = []
	if area == LogPlace.AREA_MONSTER:
		for zone in range(8):
			rects.append_array(pboard.log_location_rects(LogPlace.AREA_ZONE, zone, false))
	else:
		rects = pboard.log_location_rects(area, index, false)
	var out := Rect2()
	if not rects.is_empty():
		out = rects[0]
		for r in rects:
			out = out.merge(r)
	return out


static func _flight_cards(v: Node) -> Array[Control]:
	var out: Array[Control] = []
	for node: Node in v.board.get_tree().get_nodes_in_group(FlightQueue.FLIGHT_CARD_GROUP):
		if node is Control and not node.is_queued_for_deletion() and v.board.is_ancestor_of(node):
			out.append(node as Control)
	return out
