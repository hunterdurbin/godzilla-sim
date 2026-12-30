extends GdUnitTestSuite

## Syncs during a play's Showcase, on real PlayerBoards
## (hunterdurbin/godzilla-sim-issue-tracker#456): the place shows what it
## showed before the play until the played card lands, however often its board
## syncs meanwhile — the old monster under a rank-up, the base card under an
## Evolve, nothing under a card played alone — and lets go of it when the
## flight ends, is skipped or is dropped. On both seats' boards, as a host
## (state, then flight) and as a client (flights, then state).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const BoardReads := preload("res://tests/fixtures/board_reads.gd")
const PlayerBoardScriptRef := preload("res://scenes/board/player_board.gd")

## The place a kind of card is played to in these tests.
const MONSTER := LogPlace.AREA_MONSTER
const ZONE := LogPlace.AREA_ZONE
const STRATEGY := LogPlace.AREA_STRATEGY
const CAUSE_BY_AREA := {
	MONSTER: CardFlight.CAUSE_PLAY_MONSTER,
	ZONE: CardFlight.CAUSE_PLAY_BATTLE,
	STRATEGY: CardFlight.CAUSE_PLAY_STRATEGY,
}

const BOARD_SOURCE := """extends Control
var player_boards: Array[Control] = []
"""

var _root: Control
var _queue: FlightQueue
var _seats: Array[Control] = []


func before_test() -> void:
	var script := GDScript.new()
	script.source_code = BOARD_SOURCE
	script.reload()
	_root = auto_free(Control.new())
	_root.set_script(script)
	_root.name = "GameBoard"
	_root.size = Vector2(1600, 1200)
	var session := GameSession.new()
	session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	session.add_child(sync)
	_root.add_child(session)
	_seats.clear()
	for pid in range(2):
		var pb: Control = load("res://scenes/board/PlayerBoard.tscn").instantiate()
		pb.player_id = pid
		pb.is_mirrored = pid == 1
		pb.size = Vector2(1200, 400)
		pb.position = Vector2(0, 420 * (1 - pid))
		var hand: CardManager = load("res://scenes/cards/CardManager.tscn").instantiate()
		_root.add_child(hand)
		pb.hand_manager = hand
		_root.add_child(pb)
		_root.player_boards.append(pb)
		_seats.append(pb)
	_queue = FlightQueue.new()
	_queue.name = "FlightQueue"
	_root.add_child(_queue)
	add_child(_root)
	_queue.speed_override = 4.0


func after_test() -> void:
	if is_instance_valid(_queue):
		_queue.clear()


## `played` go one after another onto `base` (bottom first), then the board
## syncs every frame until the queue is empty. `seen`: what the place draws
## with none of them landed, with the first landed, and so on.
func test_the_place_keeps_its_card_through_every_sync_until_the_play_lands(play: String, area: String,
		base: Array, played: Array, seen: Array, _test_parameters := [
	["rank-up", MONSTER, ["OLD"], ["NEW"], ["OLD", "NEW"]],
	["rank-up over a stack", MONSTER, ["U1", "OLD"], ["NEW"], ["OLD", "NEW"]],
	["two rank-ups", MONSTER, ["OLD"], ["NEW", "NEWER"], ["OLD", "NEW", "NEWER"]],
	["first monster", MONSTER, [], ["NEW"], ["-", "NEW"]],
	["evolve", ZONE, ["OLD"], ["NEW"], ["OLD", "NEW"]],
	["two evolves", ZONE, ["OLD"], ["NEW", "NEWER"], ["OLD", "NEW", "NEWER"]],
	["battle card", ZONE, [], ["NEW"], ["-", "NEW"]],
	["battle card, then its evolve", ZONE, [], ["NEW", "NEWER"], ["-", "NEW", "NEWER"]],
	["strategy card", STRATEGY, [], ["NEW"], ["-", "NEW"]],
]) -> void:
	for seat: int in [0, 1]:
		for as_client: bool in [false, true]:
			await _play(seat, area, base, played, as_client)
			var wrong: Array[String] = []
			for frame in range(1200):
				if not _queue.is_busy():
					break
				# Each play is a group: those waiting and the one playing have not landed.
				var landed := played.size() - mini(_queue.waiting() + 1, played.size())
				if _drawn(seat, area) != seen[landed]:
					wrong.append("frame %d, %d landed: %s" % [frame, landed, _drawn(seat, area)])
				_sync(seat, area, base + played)
				if _drawn(seat, area) != seen[landed]:
					wrong.append("frame %d, %d landed, synced: %s" % [frame, landed, _drawn(seat, area)])
				await get_tree().process_frame
			assert_bool(_queue.is_busy()).is_false()
			assert_array(wrong.slice(0, 3)).override_failure_message("%s, seat %d, client %s, not %s: %s"
					% [play, seat, as_client, seen, wrong.slice(0, 3)]).is_empty()
			_assert_settled(seat, area, base + played)


## However the flight stops, the place shows its own card at once, and still
## does after the next sync.
func test_the_old_card_is_let_go_when_the_flight_stops(how: String, _test_parameters := [
	["cleared"], ["switched off"], ["caught up"], ["taken back"], ["rematch"],
]) -> void:
	for area: String in [MONSTER, ZONE]:
		for as_client: bool in [false, true]:
			await _play(0, area, ["OLD"], ["NEW", "NEWER"], as_client)
			_sync(0, area, ["OLD", "NEW", "NEWER"])
			assert_str(_drawn(0, area)).is_equal("OLD")
			var stack := ["OLD", "NEW", "NEWER"]
			match how:
				"cleared":
					_queue.clear()
				"switched off":
					_queue.speed_override = 0.0
					await _drained()
				"caught up":
					_queue.catch_up()
					await _drained()
				"taken back":
					stack = ["OLD"]
					_sync(0, area, stack)
					assert_str(_drawn(0, area)).is_equal("OLD")
					await _drained()
				"rematch":
					_queue.clear()
					_seats[0].reset_visuals()
					stack = ["FRESH"]
					_sync(0, area, stack)
			_queue.speed_override = 4.0
			_assert_settled(0, area, stack)


func test_a_play_with_flights_off_shows_its_card_at_once() -> void:
	_queue.speed_override = 0.0
	for area: String in [MONSTER, ZONE]:
		for as_client: bool in [false, true]:
			await _play(0, area, ["OLD"], ["NEW"], as_client)
			assert_bool(_queue.is_busy()).is_false()
			_assert_settled(0, area, ["OLD", "NEW"])


func test_a_board_freed_during_a_showcase_takes_its_cards_along() -> void:
	await _play(0, MONSTER, ["OLD"], ["NEW"], false)
	_sync(0, MONSTER, ["OLD", "NEW"])
	await get_tree().process_frame
	await get_tree().process_frame
	var cards: Array[Control] = BoardReads.stand_ins(_root)
	assert_int(cards.size()).is_equal(1)
	cards.append(_seats[0].monster_card)
	_root.free()
	await get_tree().process_frame
	for i in range(cards.size()):
		assert_bool(is_instance_valid(cards[i])).is_false()


## Play `played` onto `base` at `area` of `seat`, each its own flight group:
## a host syncs, then queues, per play; a client queues them all, then syncs.
func _play(seat: int, area: String, base: Array, played: Array, as_client: bool) -> void:
	_queue.clear()
	_seats[seat].reset_visuals()
	_sync(seat, area, base)
	await get_tree().process_frame
	for k in range(played.size()):
		if not as_client:
			_sync(seat, area, base + played.slice(0, k + 1))
		_queue.enqueue(CardFlight.make([played[k]], LogPlace.location(seat, LogPlace.AREA_HAND),
				LogPlace.location(seat, area, 2), CAUSE_BY_AREA[area], k + 1))
	if as_client:
		_sync(seat, area, base + played)


## Sync `seat`'s board with `ids` at `area`, bottom first.
func _sync(seat: int, area: String, ids: Array) -> void:
	var opts := {"monster_zone": 3 if area == MONSTER else 8}
	var player: PlayerState = States.make_state({"p%d" % seat: opts}).players[seat]
	match area:
		MONSTER:
			player.current_monster = {} if ids.is_empty() else Cards.monster(1, 5000, [], ids.back())
			for k in range(ids.size() - 2, -1, -1):
				player.monster_stack.append(Cards.monster(1, 5000, [], ids[k]))
		ZONE:
			for id: String in ids:
				player.push_zone_card(2, Cards.battle(1, 1000, id))
		STRATEGY:
			player.strategy_zones = [{}, {}, {}]
			if not ids.is_empty():
				player.strategy_zones[2] = Cards.strategy(1, ids.back())
	_seats[seat].sync_to_state(player)


## The id of the card drawn at `area` of `seat`, "-" for none (or hidden).
func _drawn(seat: int, area: String) -> String:
	var card := BoardReads.card_at(_seats[seat], area, 2)
	if card == null or PlayerBoardScriptRef.is_in_flight(card):
		return "-"
	return str(card.card_data.get("id", ""))


## The place draws its top card, now and after another sync, and no flying
## card is left on the board.
func _assert_settled(seat: int, area: String, ids: Array) -> void:
	assert_str(_drawn(seat, area)).is_equal(str(ids.back()))
	_sync(seat, area, ids)
	assert_str(_drawn(seat, area)).is_equal(str(ids.back()))
	assert_int(BoardReads.stand_ins(_root).size()).is_equal(0)


func _drained() -> void:
	for _i in range(1200):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")
