extends Node

## Minimal client board for headless protocol tests against the dedicated
## server. Pairs with the REAL GameSession + MultiplayerSync chain (node must
## be named "GameBoard" so the server's branch-relative RPC paths resolve).
## Its ClientBoard adapter turns prompts and lifecycle events into signals
## (with the port's typed arguments) so a test driver can answer them; it is
## never a host, so MultiplayerSync keeps the no-op HostBoard.

# Emitted by the inner Port, not this class.
@warning_ignore_start("unused_signal")
signal action_context_received(actions: Array[int], playable: Dictionary)
signal prompt_received(kind: String, args: Array)
signal state_applied
signal match_ended(winner_id: int, reason_key: String)
signal rematch_executed
@warning_ignore_restore("unused_signal")

## The session's view: whose side this client watches from is its
## `viewer()`, which the driver binds when the server seats it
## (GameSession.bind_seated_table); -1 until then.
var table: TableView

## The match's log as received.
var log_entries: Array = []


## The stub's ClientBoard adapter: every decoded prompt becomes
## prompt_received(kind, typed args); the lifecycle events a driver needs get
## their own signals.
class Port extends ClientBoard:
	var _board: Node

	func _init(board: Node) -> void:
		_board = board

	func _emit(kind: String, args: Array) -> void:
		_board.prompt_received.emit(kind, args)

	func show_choice(options: Array[String], prompt: String, card_ids: Array[String], _source_refs: Array[Dictionary],
			_named_ids: Array[String]) -> void:
		_emit("choice", [options, prompt, card_ids])

	func show_deck_search(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool) -> void:
		_emit("deck_search", [matching, all_cards, prompt, allow_skip])

	func show_card_select(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> void:
		_emit("card_select", [matching, all_cards, prompt, min_count, max_count])

	func show_hand_discard(count: int, _source_id: String) -> void:
		_emit("hand_discard", [count])

	func show_hand_card_selection(valid_indices: Array[int], prompt: String, allow_skip: bool, _source_id: String) -> void:
		_emit("hand_card_selection", [valid_indices, prompt, allow_skip])

	func show_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, _card_id: String, _source_id: String) -> void:
		_emit("zone_target", [target_player_id, valid_zones, prompt, allow_skip])

	func show_zones_target(target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, _source_id: String, constraints: Dictionary) -> void:
		_emit("zones_target", [target_player_id, valid_zones, count, up_to, prompt, constraints])

	func show_strategy_target(target_player_id: int, valid_indices: Array[int], prompt: String, _source_id: String) -> void:
		_emit("strategy_target", [target_player_id, valid_indices, prompt])

	func show_opponent_choice(candidates: Array[int], prompt: String, kind: PlayerInput.OpponentChoice) -> void:
		_emit("opponent_choice", [candidates, prompt, kind])

	func show_deck_arrange(cards: Array[Dictionary], prompt: String) -> void:
		_emit("deck_arrange", [cards, prompt])

	func show_cards_revealed(cards: Array[Dictionary], title: String) -> void:
		_emit("cards_revealed_shown", [cards, title])

	func show_monster_rankup(monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> void:
		_emit("monster_rankup", [monsters, valid_indices, prompt])

	func show_confirmation(prompt: String, setting: String) -> void:
		_emit("confirmation", [prompt, setting])

	func receive_action_context(actions: Array[int], playable: Dictionary) -> void:
		_board.action_context_received.emit(actions, playable)

	func apply_state(_current_player_id: int, _phase: CardEnums.GamePhase, _sub_phase: int) -> void:
		_board.state_applied.emit()

	func first_player_waiting() -> void:
		_emit("first_player_waiting", [])

	func first_player_choice_requested() -> void:
		_emit("first_player_choice", [])

	func game_ended(winner_id: int, reason_key: String) -> void:
		_board.match_ended.emit(winner_id, reason_key)

	func rematch_executed() -> void:
		_board.rematch_executed.emit()

	## The host blanks hidden cards' ids before broadcasting a log token
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 17): one that still
	## carries one fails the run (the runner counts DESYNC lines).
	## The host blanks the ids of flying cards this seat may not see
	## (CardFlight.for_viewer, hunterdurbin/godzilla-sim-issue-tracker#239
	## row 9): a flight that still carries one fails the run. Each flight
	## received prints a [Flights] line.
	func play_flights(flights: Array[Dictionary]) -> void:
		for flight in flights:
			var ids: Array = flight[CardFlight.KEY_CARD_IDS]
			if CardFlight.for_viewer(flight, _board.table.viewer())[CardFlight.KEY_CARD_IDS] != ids:
				print("DESYNC: hidden card id in a broadcast card flight: %s" % str(flight))
			print("[Flights] seat %d got %s %d card(s)" % [_board.table.viewer(),
					flight[CardFlight.KEY_CAUSE], ids.size()])

	func append_log_entry(entry: Variant) -> void:
		_board.log_entries.append(entry)
		if entry is Dictionary and GameLog.has_hidden(entry) and GameLog.hidden_ids_kept(entry):
			print("DESYNC: hidden card id in a broadcast log token: %s" % str(entry))


func _ready() -> void:
	table = (get_node("GameSession") as GameSession).table
	var sync: MultiplayerSync = get_node("GameSession/MultiplayerSync")
	sync.client_board = Port.new(self)
