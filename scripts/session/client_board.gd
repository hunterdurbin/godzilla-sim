class_name ClientBoard
extends RefCounted

## The board a multiplayer CLIENT shows the host's prompts on
## (hunterdurbin/godzilla-sim-issue-tracker#35 row 30), plus everything else a
## client receives: the action context, applied state, log, chat, first-player
## choice, rematch and game end (hunterdurbin/godzilla-sim-issue-tracker#44).
## MultiplayerSync drops these RPCs on the host, decodes the wire arguments
## (JSON strings, floats for ints) and calls one of these methods with typed
## values. What the host receives goes to HostBoard instead.
## Every method is a no-op here: the dedicated server's HeadlessBoard uses
## this base as-is (it is never a client). GameBoard and the harness stub
## each hold an adapter subclass that forwards to their own UI / driver.
##
## One `show_<kind>` per SignalPlayerInput `<kind>_requested` prompt signal —
## scripts/tools/check_player_input_contract.py fails on a missing one; the
## `show_` prefix is reserved for those prompts. Answers go back through
## MultiplayerSync's `_rpc_*_resolved` RPCs, not through this port.
##
## Card lists arrive as display copies (StateCodec.ids_to_cards).


# --- PlayerInput prompts ---

func show_choice(_options: Array[String], _prompt: String, _card_ids: Array[String], _source_refs: Array[Dictionary],
		_named_ids: Array[String]) -> void:
	pass


func show_deck_search(_matching: Array[Dictionary], _all_cards: Array[Dictionary], _prompt: String, _allow_skip: bool, _decline: PlayerInput.SearchDecline) -> void:
	pass


func show_card_select(_matching: Array[Dictionary], _all_cards: Array[Dictionary], _prompt: String, _min_count: int, _max_count: int) -> void:
	pass


func show_hand_discard(_count: int, _source_id: String) -> void:
	pass


func show_hand_card_selection(_valid_indices: Array[int], _prompt: String, _allow_skip: bool, _source_id: String) -> void:
	pass


func show_zone_target(_target_player_id: int, _valid_zones: Array[int], _prompt: String, _allow_skip: bool, _card_id: String, _source_id: String) -> void:
	pass


## `constraints` is a ZoneSelectConstraints dictionary ({} = none).
func show_zones_target(_target_player_id: int, _valid_zones: Array[int], _count: int, _up_to: bool, _prompt: String, _source_id: String, _constraints: Dictionary) -> void:
	pass


func show_strategy_target(_target_player_id: int, _valid_indices: Array[int], _prompt: String, _source_id: String) -> void:
	pass


## Choose one of `candidates` (player ids) as the opponent of an effect
## (PlayerInput.choose_opponent; `kind` says what the answer names). Asked only at an All Together table, which
## is local-only until phase 3 (hunterdurbin/godzilla-sim-issue-tracker#211
## row 5): no RPC delivers it yet.
func show_opponent_choice(_candidates: Array[int], _prompt: String, _kind: PlayerInput.OpponentChoice) -> void:
	pass


## Reorder / discard `cards` (first = top of deck).
func show_deck_arrange(_cards: Array[Dictionary], _prompt: String) -> void:
	pass


## Display-only: the host already resolved the reveal; dismissing it answers
## nothing.
func show_cards_revealed(_cards: Array[Dictionary], _title: String) -> void:
	pass


func show_monster_rankup(_monsters: Array[Dictionary], _valid_indices: Array[int], _prompt: String) -> void:
	pass


## `setting` is the auto-skip settings key; the board may answer it itself.
func show_confirmation(_prompt: String, _setting: String) -> void:
	pass


## The host sent the last prompt again (a resync), one of `kind`: true when it
## is still open on this board, as its player left it, and need not be shown
## again. A board that keeps no prompt open (the harness stub answers each as it
## is shown) says false, and gets its `show_<kind>` again.
func keeps_prompt(_kind: StringName) -> bool:
	return false


# --- Effect-resolution display ---

func set_zone_highlight(_player_id: int, _zone_index: int, _on: bool) -> void:
	pass


func set_card_highlight(_player_id: int, _card_id: String, _on: bool) -> void:
	pass


## Pending standby abilities, top first. Each row carries `player_id` and a
## `location` {player_id, index, ...} with ints restored.
func show_effect_stack(_rows: Array[Dictionary]) -> void:
	pass


# --- Turn flow and applied state ---

## The host awaits this client's action. Top-level arrays of `playable`
## (StateCodec playable data) hold ints; `playable.valid_actions` = `actions`.
func receive_action_context(_actions: Array[int], _playable: Dictionary) -> void:
	pass


## A received state broadcast has been applied to GameSession's client cache.
func apply_state(_current_player_id: int, _phase: CardEnums.GamePhase, _sub_phase: int) -> void:
	pass


## The first applied state: colour the monsters from the client cache.
func apply_monster_gradients() -> void:
	pass


## The host's player names, in seat order.
func set_player_names(_names: Array[String]) -> void:
	pass


# --- Card flights ---

## Card flights (CardFlight, decoded and blanked for this seat by the host)
## piggybacked on a state broadcast, in order. They arrive before that
## broadcast's state is applied.
func play_flights(_flights: Array[Dictionary]) -> void:
	pass


# --- Log and chat ---

## A broadcast GameLog token (Dictionary) or legacy raw String.
func append_log_entry(_entry: Variant) -> void:
	pass


## Legacy raw-string log line.
func receive_log(_text: String) -> void:
	pass


## The opponent's chat line (a client's only peer is its opponent).
func receive_chat(_text: String) -> void:
	pass


# --- First-player choice ---

## The opponent is choosing who goes first.
func first_player_waiting() -> void:
	pass


## This client chooses who goes first (answer: _rpc_first_player_choice_resolved).
func first_player_choice_requested() -> void:
	pass


## The choice is made; restore the action panel.
func first_player_cleanup() -> void:
	pass


# --- Rematch and game end ---

func rematch_requested() -> void:
	pass


## The opponent asks for a rematch with a changed deck (which deck, only the
## host hears: HostBoard.rematch_with_deck).
func rematch_with_deck() -> void:
	pass


func rematch_declined() -> void:
	pass


## The host restarts the match: reset the board.
func rematch_executed() -> void:
	pass


func game_ended(_winner_id: int, _reason_key: String) -> void:
	pass


## The host's gzip-compressed replay JSON.
func replay_received(_compressed: PackedByteArray) -> void:
	pass


## The host has sent every replay it held for this client.
func replays_sent() -> void:
	pass


## The host cancelled `player_id`'s pending play (cost declined / invasion
## aborted): put the dragged card back in the hand.
func play_cancelled(_player_id: int) -> void:
	pass
