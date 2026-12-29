class_name FirstPlayerUI
extends Node

## First-player (coin flip) choice concern: the go-first/go-second prompt,
## the waiting state on the non-choosing side, the starter-monster preview,
## and the client's three RPC bodies.
##
## The game-start flow is MatchHost's (ADR 0014): on a host it offers the
## choice to a seat here through GameBoardLocalSeats (start_choice /
## start_waiting), takes the answer (`chosen_here`, or a client's RPC) and
## the board calls finish() once the first player is decided. The chooser
## opens only at Head-to-head: at All Together the first player is drawn
## (AT-4.2.1; hunterdurbin/godzilla-sim-issue-tracker#269), so "go second"
## names the one opponent.

var _board: Node
var _session: GameSession
var _table: TableView

var choosing: bool = false
var chooser_id: int = -1 # Player who gets to decide
var _buttons: Control = null # the go first / go second row, while it is up


func _ready() -> void:
	_board = get_parent()
	_session = BoardModule.find_session(self)
	_table = BoardModule.find_table(self)
	_session.match_reset.connect(_on_match_reset)


## The next match starts: no coin flip pending, its UI torn down (the action
## buttons back, the prompt row hidden).
func _on_match_reset() -> void:
	chooser_id = -1
	finish()


## Show the go-first/go-second buttons (local chooser).
func start_choice(p_chooser_id: int) -> void:
	chooser_id = p_chooser_id
	choosing = true
	_show_choice()


## Show the waiting prompt (another screen's player chooses).
func start_waiting() -> void:
	choosing = true
	_show_waiting()


## On a host / solo board, when the seat choosing at this screen
## (`chooser_id`) has picked `chosen_id`: MatchHost decides it once the press
## has returned (the first turn starts after the buttons have gone).
func chosen_here(chosen_id: int) -> void:
	_session.match_host.first_player_chosen.call_deferred(chooser_id, chosen_id)


## Tear down the choice UI after the result resolved.
func finish() -> void:
	choosing = false
	_cleanup_ui()


## Locks the board while the first player is decided: the action buttons,
## Concede and the action row.
func _lock_board() -> void:
	_board.action_offers.disable_action_buttons()
	_board.btn_concede.disabled = true
	_board.set_action_buttons_visible(false)


func _show_waiting() -> void:
	_lock_board()
	_board.card_select_prompt.text = tr("STR_GB_COIN_FLIP_WAITING")
	_board.action_prompt_panel.visible = true
	_show_local_starter_monster()


func _show_choice() -> void:
	_lock_board()
	_board.card_select_prompt.text = tr("STR_GB_COIN_FLIP_WON")
	_board.action_prompt_panel.visible = true
	_show_local_starter_monster()
	if _buttons != null:
		return # asked again (a resync) with the row still up

	var container := VBoxContainer.new()
	_buttons = container
	container.name = "FirstPlayerContainer"
	if _board.mobile.is_mobile_layout:
		container.anchor_left = 0.3
		container.anchor_right = 0.7
		container.anchor_top = 1.0
		container.anchor_bottom = 1.0
		container.offset_top = -90.0
		container.offset_bottom = -4.0
		container.z_index = BoardZ.HUD
		_board.add_child(container)
	else:
		_board.action_panel.add_child(container)

	var btn_first := Button.new()
	btn_first.text = tr("STR_GB_GO_FIRST")
	btn_first.custom_minimum_size.x = 325
	btn_first.size_flags_horizontal = Control.SIZE_SHRINK_END if not _board.mobile.is_mobile_layout else Control.SIZE_EXPAND_FILL
	btn_first.pressed.connect(_on_chosen.bind(true))
	container.add_child(btn_first)

	var btn_second := Button.new()
	btn_second.text = tr("STR_GB_GO_SECOND")
	btn_second.custom_minimum_size.x = 325
	btn_second.size_flags_horizontal = Control.SIZE_SHRINK_END if not _board.mobile.is_mobile_layout else Control.SIZE_EXPAND_FILL
	btn_second.pressed.connect(_on_chosen.bind(false))
	container.add_child(btn_second)

	GamepadHelper.register_modal(container, func() -> Control: return btn_first)


## Render only the local player's rank 1 monster into its starting zone so the
## player has visual context during the first/second choice. Does NOT sync hands,
## decks, or any other game state — those become visible once the game starts.
func _show_local_starter_monster() -> void:
	var monster_deck: Array = DecklistManager.get_player_monster_deck(_table.viewer())
	var rank1: Dictionary = {}
	for m in monster_deck:
		if m.get("rank", 0) == 1:
			rank1 = m
			break
	if rank1.is_empty():
		return
	var local_board: Control = _board.board_for(_table.viewer())
	if not local_board:
		return
	if local_board.has_method("apply_monster_gradient"):
		local_board.apply_monster_gradient(rank1)
	var temp_state := PlayerState.new(_table.viewer())
	temp_state.current_monster = rank1
	temp_state.monster_zone = int(rank1.get("start_zone", 1))
	local_board.show_monster_alone(temp_state)


func _cleanup_ui() -> void:
	if _buttons != null:
		_buttons.queue_free()
		_buttons = null
	_board.action_prompt_panel.visible = false
	_board.set_action_buttons_visible(true)
	_board.btn_concede.disabled = false


func _on_chosen(go_first: bool) -> void:
	if not choosing:
		return
	var chosen_id: int = chooser_id if go_first else _table.head_to_head_opponent_seat(chooser_id)

	# Local: `chosen_here` hands it to MatchHost; client: sent to the host. The
	# buttons go once the policy accepts the choice (refused, they stay).
	_board.input_router.submit(BoardIntent.choose_first_player(chooser_id, chosen_id, &"first_player_button"),
			_cleanup_ui)


# --- Client RPC bodies (MultiplayerSync gates the direction; the board's
# ClientBoard adapter calls these; the host's answer goes to MatchHost). The
# host repeats them on a resync, so each may find its state already here. ---

## Host -> Client: tell the client to wait while the host chooses
func rpc_waiting() -> void:
	choosing = true
	_show_waiting()


## Host -> Client: ask the client to choose first/second
func rpc_choice_requested() -> void:
	choosing = true
	chooser_id = _table.viewer()
	_show_choice()


## Host -> Client: tell waiting client to restore action panel after coin flip
func rpc_cleanup() -> void:
	if choosing:
		finish()
