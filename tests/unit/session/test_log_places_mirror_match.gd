extends GdUnitTestSuite

## A log line's card places name the side its card is on, whoever else holds
## a card of the same number and wherever they hold it
## (hunterdurbin/godzilla-sim-issue-tracker#442): in the engine's tokens, in
## what every client is sent and in the replay. Real matches on the dedicated
## server's own board, every seat with the same deck.

const PickNoneLog := preload("res://tests/unit/session/test_pick_none_log.gd")

const FIRST_PEER := 20
## The card every seat's monster deck holds, rank IV.
const CARD := "EBP03-011"
## Where the other copies are.
const PLACES: Array[String] = ["monster_deck", "discard_pile", "current_monster"]

var _api: PickNoneLog.RecordingApi
var _board: HeadlessBoard
var _board_path: NodePath
var _session: GameSession
var _sync: MultiplayerSync


func after_test() -> void:
	_close()


## A match of `seats` equal decks whose monster decks hold `copies` of CARD.
func _open(seats: int, copies: int) -> void:
	var peers: Dictionary = {}
	var config := SessionConfig.new()
	config.seat_count = seats
	config.table = GameState.Table.HEAD_TO_HEAD if seats == 2 else GameState.Table.ALL_TOGETHER
	config.decks = []
	for seat in range(seats):
		peers[FIRST_PEER + seat] = seat
		config.decks.append(DecklistManager.build_deck_from_entries(seat, [
				{"card_number": "ESD01-001", "quantity": 1}, {"card_number": "ESD01-002", "quantity": 1},
				{"card_number": "ESD01-003", "quantity": 1}, {"card_number": CARD, "quantity": copies}],
				[{"card_number": "ESD01-008", "quantity": 46}, {"card_number": CARD, "quantity": 4}]))
	var net := NetContext.for_room(peers)
	_board = HeadlessBoard.new()
	_board.name = "GameBoard"
	_session = GameSession.new()
	_session.name = "GameSession"
	_sync = MultiplayerSync.new()
	_sync.name = "MultiplayerSync"
	_sync.net = net
	var router := EffectUIRouter.new()
	router.name = "EffectUIRouter"
	router.net = net
	router.bind_all_prompts = true
	_session.add_child(_sync)
	_session.add_child(router)
	_board.add_child(_session)
	_api = PickNoneLog.RecordingApi.new()
	_board_path = NodePath(str(get_path()) + "/GameBoard")
	get_tree().set_multiplayer(_api, _board_path)
	add_child(_board)
	seed(442)
	_board.start_match(config)


func _close() -> void:
	if _board == null:
		return
	_session.discard_match()
	_board.free()
	_board = null
	get_tree().set_multiplayer(null, _board_path)


## The first CARD of `player`'s monster deck, put in `area`.
func _put(player: PlayerState, area: String) -> Dictionary:
	var at := player.monster_deck.find_custom(func(c: Dictionary) -> bool: return CardUtils.base_id(c) == CARD)
	var card: Dictionary = player.monster_deck[at]
	if area == "monster_deck":
		return card
	player.monster_deck.remove_at(at)
	if area == "discard_pile":
		player.discard_pile.append(card)
	else:
		player.current_monster = card
	return card


func _moved(seat: int, from: String, to: String) -> Dictionary:
	return {LogPlace.KEY_ORIGIN: LogPlace.location(seat, from), LogPlace.KEY_DEST: LogPlace.location(seat, to)}


## `seat`'s `act` with a copy of CARD while the copies of the others are in
## `others`, and `seat`'s own second copy in `own` ("" for none): [what the
## engine's token says, what each client is sent, what the replay keeps], as
## the places of the first `type` entry.
func _places_of(seats: int, seat: int, others: String, own: String, act: Dictionary) -> Array:
	_open(seats, 1 if own.is_empty() else 2)
	var players := _session.turn_manager.game_state.players
	if not own.is_empty() and own != "monster_deck":
		_put(players[seat], own)
	var card := _put(players[seat], act["area"])
	for player in players:
		if player.player_id != seat:
			_put(player, others)
	var handler := _session.effect_handler
	handler.log_places.setup(_session.turn_manager.game_state)
	_sync.flush_broadcast()
	_api.sent.clear()
	var tokens: Array = []
	handler.log_message.connect(func(token: Dictionary) -> void: tokens.append(token.duplicate(true)))
	var recorder := _session.setup_replay_recorder()

	await (act["run"] as Callable).call(handler, seat, card)

	_sync.flush_broadcast()
	var logs: Array = [tokens]
	for peer in range(FIRST_PEER, FIRST_PEER + seats):
		var received: Array = []
		for row: Array in _api.sent:
			if row[0] in [0, peer] and row[1] == "_rpc_receive_state":  # 0: to every client
				received.append_array((bytes_to_var(StateCodec.unwrap_state_payload(row[2][0])) as Dictionary) \
						.get("log", []))
		logs.append(received)
	recorder.on_state_changed()  # finish flushes the pending snapshot
	var replayed: Array = []
	for snap: Dictionary in recorder.finish(-1, "", 0).snapshots:
		replayed.append_array(snap.get("log_lines", []))
	logs.append(replayed)
	_close()
	return logs.map(func(entries: Array) -> Variant: return _first_places(entries, act["type"]))


func _first_places(entries: Array, type: String) -> Variant:
	for entry: Variant in entries:
		if entry is Dictionary and entry.get("type") == type:
			return entry.get(LogPlace.KEY_PLACES)
	return "no %s entry" % type


## Every act, and what its entry's places must be for a seat.
func _acts() -> Dictionary[String, Dictionary]:
	return {
		"return to hand": {"area": "discard_pile", "type": "effect_returned_card_to_hand",
			"run": func(handler: EffectHandler, seat: int, card: Dictionary) -> void:
				handler.return_discard_to_hand(seat, card),
			"places": func(seat: int) -> Dictionary:
				return {"returned_id": _moved(seat, LogPlace.AREA_DISCARD, LogPlace.AREA_HAND)}},
		"place under the monster": {"area": "discard_pile", "type": "effect_placed_under_monster",
			"run": func(handler: EffectHandler, seat: int, card: Dictionary) -> void:
				handler.mover.place_cards_under_monster(seat, [card] as Array[Dictionary]),
			"places": func(seat: int) -> Dictionary:
				return {"card_ids": [_moved(seat, LogPlace.AREA_DISCARD, LogPlace.AREA_MONSTER)]}},
		"play from the monster deck": {"area": "monster_deck", "type": "monster_deck_played",
			"run": func(handler: EffectHandler, seat: int, card: Dictionary) -> void:
				handler.enter_zone.play_monster(seat, card, EnterZone.MonsterSource.MONSTER_DECK),
			"places": func(seat: int) -> Dictionary:
				return {"card_id": _moved(seat, LogPlace.AREA_MONSTER_DECK, LogPlace.AREA_MONSTER)}},
		"ability of the current monster": {"area": "current_monster", "type": "ability_resolved",
			"run": func(handler: EffectHandler, seat: int, card: Dictionary) -> void:
				await handler.check_timing.run_effect(seat, card, func() -> void: pass, "on_phase_start"),
			"places": func(seat: int) -> Dictionary:
				return {"card_id": {LogPlace.KEY_AT: LogPlace.location(seat, LogPlace.AREA_MONSTER)}}},
		# Its token names no seat.
		"block by the current monster": {"area": "current_monster", "type": "invade1_blocked",
			"run": func(handler: EffectHandler, _seat: int, card: Dictionary) -> void:
				handler.log_message.emit(GameLog.invade1_blocked(card["id"])),
			"places": func(seat: int) -> Dictionary:
				return {"card_id": {LogPlace.KEY_AT: LogPlace.location(seat, LogPlace.AREA_MONSTER)}}},
	}


func _assert_places(seats: int, act_name: String, others: String, own: String = "") -> void:
	var act: Dictionary = _acts()[act_name]
	for seat in range(seats):
		var right: Dictionary = (act["places"] as Callable).call(seat)
		var seen: Array = await _places_of(seats, seat, others, own, act)
		assert_array(seen).override_failure_message("%s, seat %d of %d, others' %s, own %s: %s\nnot %s"
				% [act_name, seat, seats, others, own, seen, right]) \
				.is_equal(range(seen.size()).map(func(_i: int) -> Dictionary: return right))


func test_places_name_the_right_side_whoever_holds_the_same_card(seats: int,
		test_parameters := [[2], [3], [4]]) -> void:
	for act_name: String in _acts():
		for others in PLACES:
			await _assert_places(seats, act_name, others)


func test_places_name_the_right_copy_of_two_on_one_side(seats: int, test_parameters := [[2], [4]]) -> void:
	for act_name: String in _acts():
		for own in PLACES:
			if own != "current_monster" or _acts()[act_name]["area"] != "current_monster":
				await _assert_places(seats, act_name, "monster_deck", own)
