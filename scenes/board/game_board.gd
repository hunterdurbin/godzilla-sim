class_name GameBoard
extends Control

## Main game controller. Orchestrates the UI, TurnManager, and both PlayerBoards.
## In multiplayer, the host runs TurnManager and broadcasts state to the client.
## The client receives state via RPC and sends actions back to the host.

## LESSON mode: the player pressed Exit lesson (the Main Menu button, the
## end-game menu button or the leave dialog). The lesson runner wires it; the
## board itself does not leave (hunterdurbin/godzilla-sim-issue-tracker#186).
@warning_ignore("unused_signal") # emitted by SystemMenuController
signal lesson_exit_requested
## LESSON mode: the player pressed Restart: back to the preset board and
## step 1 (hunterdurbin/godzilla-sim-issue-tracker#152 row 19). The lesson
## runner wires it.
@warning_ignore("unused_signal") # emitted by SystemMenuController
signal lesson_restart_requested

## Forwarding property into GameSession (session owns it; only exists on
## host/solo). Kept under the old name during extraction so existing code
## keeps working — reads/writes go through _session.
var turn_manager: TurnManager:
	get: return _session.turn_manager
	set(v): _session.turn_manager = v
const CardScript := preload("res://scenes/cards/card.gd")
var card_scene: PackedScene = preload("res://scenes/cards/Card.tscn")

# Replay recording (owned by GameSession; forwarding property)
var replay_recorder: ReplayRecorder:
	get: return _session.replay_recorder
	set(v): _session.replay_recorder = v
var _loaded_from_save: bool = false

# Bot state (bot_player owned by GameSession; forwarding property)
var bot_player: BotPlayer:
	get: return _session.bot_player
	set(v): _session.bot_player = v
var is_bot_game: bool = false
## Test/verify only: the match this board starts instead of
## SessionConfig.from_singletons() (set before the board enters the tree). No
## menu offers an All Together table until local setup
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 25, #234); the verify
## scenario driver seats one with it (`--seats=<n>`).
var session_config_override: SessionConfig = null
## A tutorial lesson (NetworkManager.Mode.LESSON): the human at seat 0, seat 1
## scripted — no bot, its hand face down, its prompts never shown.
var is_lesson_game: bool = false
## Both seats are played at this screen (plain SOLO): the log names both and
## the shared pad follows the active seat.
var is_hotseat_game: bool:
	get: return not (is_multiplayer_game or is_bot_game or is_lesson_game)
var _bot_seed_was_explicit: bool = false
var _bot_cards_visible: bool = false
var _bot_visibility_button: Button

# Lobby-bot state (Play vs Bot While You Wait)
var _is_lobby_bot: bool = false

# In-flight action feedback (multiplayer client only)
var _pending_indicator: Panel = null
var _pending_indicator_label: Label = null
var _action_submitted_ms: int = 0
const PENDING_INDICATOR_STALL_MS: int = 3000  ## silence after a submit before we call the server unresponsive

# Multiplayer state
var is_multiplayer_game: bool = false
var local_player_id: int = 0 # 0 for host/solo, 1 for client

# Client-side state (populated from host RPCs). Owned by GameSession;
# forwarding properties under the old names during extraction.
var _client_players: Array[PlayerState]:
	get: return _session.client_players
	set(v): _session.client_players = v
var _client_current_player_id: int:
	get: return _session.client_current_player_id
	set(v): _session.client_current_player_id = v
var _client_turn_number: int:
	get: return _session.client_turn_number
	set(v): _session.client_turn_number = v
var _client_phase: CardEnums.GamePhase:
	get: return _session.client_phase
	set(v): _session.client_phase = v
var _client_playable: Dictionary: # Playable card/zone indices from host
	get: return _session.client_playable
	set(v): _session.client_playable = v
var _client_cp_modifiers: Array:
	get: return _session.client_cp_modifiers
	set(v): _session.client_cp_modifiers = v
var _client_threat_modifiers: Array:
	get: return _session.client_threat_modifiers
	set(v): _session.client_threat_modifiers = v
var _client_zone_cp_mods: Array:
	get: return _session.client_zone_cp_mods
	set(v): _session.client_zone_cp_mods = v
var _client_strategy_cp_mods: Array:
	get: return _session.client_strategy_cp_mods
	set(v): _session.client_strategy_cp_mods = v
var _client_zone_rank_mods: Array:
	get: return _session.client_zone_rank_mods
	set(v): _session.client_zone_rank_mods = v
var _client_hand_rank_mods: Array:
	get: return _session.client_hand_rank_mods
	set(v): _session.client_hand_rank_mods = v
var _client_hand_power_mods: Array:
	get: return _session.client_hand_power_mods
	set(v): _session.client_hand_power_mods = v
var _client_monster_cp_mods: Array:
	get: return _session.client_monster_cp_mods
	set(v): _session.client_monster_cp_mods = v
var _client_modifier_breakdowns: Dictionary:
	get: return _session.client_modifier_breakdowns
	set(v): _session.client_modifier_breakdowns = v
var _client_gradients_applied: bool:
	get: return _session.client_gradients_applied
	set(v): _session.client_gradients_applied = v
# Session layer. _sync owns the @rpc contract at a stable NodePath
# (GameBoard/GameSession/MultiplayerSync) so RPCs route identically on host
# and client; its methods forward back here while extraction is in progress.
@onready var _session: GameSession = $GameSession
@onready var _sync: MultiplayerSync = $GameSession/MultiplayerSync
@onready var _log_chat: LogChat = $LogChat
@onready var _tracker: TurnTrackerModule = $TurnTrackerModule
@onready var _first_player: FirstPlayerUI = $FirstPlayerUI
@onready var _end_game: EndGameController = $EndGameController
@onready var _reconnect: ReconnectController = $ReconnectController
@onready var _router: EffectUIRouter = $GameSession/EffectUIRouter
@onready var _ability_banner: ActiveAbilityBanner = $ActiveAbilityBanner
@onready var _hand: HandController = $HandController
@onready var _selection: SelectionController = $SelectionController
## Public (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#184): the one
## place board input becomes a game action. A lesson installs its
## IntentPolicy here (`input_router.policy`) and listens to
## `input_router.intent_refused`.
@onready var input_router: BoardInputRouter = $BoardInputRouter
## The card-flight queue (ADR 0012): BoardInputRouter holds game-action
## input while it plays.
@onready var flight_queue: FlightQueue = $FlightQueue
@onready var _mobile: MobileLayout = $MobileLayout
@onready var _effect_stack: EffectStackPanel = $EffectStackPanel
@onready var _sys_menu: SystemMenuController = $SystemMenuController
@onready var _layout: BoardLayoutController = $BoardLayoutController
## The All Together table's opponent row (inactive at Head-to-head).
@onready var all_together_layout: AllTogetherLayout = $AllTogetherLayout
## The board's one open ask (hunterdurbin/godzilla-sim-issue-tracker#259):
## the prompts migrated off SelectionController's flags, so far the All
## Together choose-opponent prompt.
@onready var asks: BoardAsks = $BoardAsks
@onready var _fx_highlight: EffectHighlightController = $EffectHighlightController
@onready var _zoom_ctl: CardZoomController = $CardZoomController
@onready var _lobby_bot: LobbyBotController = $LobbyBotController
@onready var _nav: GamepadBoardNav = $GamepadBoardNav
## Spotlight / controller-nav name table (public: the lesson runner reads it).
@onready var board_targets: BoardTargets = $BoardTargets
@onready var board_editor_overlay: BoardEditorOverlayUI = $BoardEditorOverlay

# UI references
## Every seat's PlayerBoard, by seat (index = player id;
## hunterdurbin/godzilla-sim-issue-tracker#231). Head-to-head: the scene's
## Player1Board and Player2Board. An All Together table adds one per extra
## seat (`_build_all_together_seats`). Look a seat's board up with
## `board_for`.
@onready var player_boards: Array[Control] = [
	$VBoxContainer/BoardArea/BoardColumn/Player1Board,
	$VBoxContainer/BoardArea/BoardColumn/Player2Board,
]
@onready var action_panel: Control = $ActionPanel
@onready var log_view: GameLogView = $LogPanel/LogVBox/LogView
@onready var chat_input: LineEdit = $LogPanel/LogVBox/ChatRow/ChatInput
@onready var chat_char_count: Label = $LogPanel/LogVBox/ChatRow/CharCount
## Log entries — owned by LogChat (forwarding properties during extraction;
## read by BugReport and SystemMenuController)
@warning_ignore("unused_private_class_variable")
var _log_tokens: Array:
	get: return _log_chat.log_tokens
	set(v): _log_chat.log_tokens = v
@onready var end_game_panel: Control = $EndGamePanel
@onready var btn_rematch: Button = $EndGamePanel/VBox/ButtonRow/RematchButton
@onready var btn_end_menu: Button = $EndGamePanel/VBox/ButtonRow/MenuButton
@onready var action_prompt_panel: PanelContainer = $ActionPrompt
@onready var card_select_prompt: Label = $ActionPrompt/PromptLabel
@onready var btn_bug_report: Button = $BugReportButton
@onready var btn_concede: Button = $ConcedeButton
@onready var btn_main_menu: Button = $MainMenuButton
@onready var btn_sound_toggle: Button = $SoundToggleButton
@onready var btn_music_toggle: Button = $MusicToggleButton
@onready var btn_export_log: Button = $ExportLogButton
## LESSON mode only (null otherwise): built by SystemMenuController in
## Concede's place.
var btn_restart_lesson: Button:
	get: return _sys_menu.restart_lesson_button

# Hand references
## Every seat's hand, by seat (index = player id), as `player_boards`: the
## scene's Player1Hand and Player2Hand, then an All Together table's extra
## seats. Look a seat's hand up with `hand_for`.
@onready var player_hands: Array[CardManager] = [$Player1Hand, $Player2Hand]
## Where each seat's hand fans out (seat → Control; `hand_space_for`): the
## scene's Player1HandSpace / Player2HandSpace for seats 0 and 1. An All
## Together table keeps only the local seat's (`assign_hand_spaces`).
@onready var _hand_spaces: Dictionary[int, Control] = {
	0: $VBoxContainer/BoardArea/BoardColumn/Player1HandSpace,
	1: $VBoxContainer/BoardArea/BoardColumn/Player2HandSpace,
}

# Action buttons
@onready var btn_play_battle: Button = $ActionPanel/Row1/PlayBattle
@onready var btn_play_strategy: Button = $ActionPanel/Row1/PlayStrategy
@onready var btn_gain_rage: Button = $ActionPanel/Row1/GainRage
@onready var btn_play_monster: Button = $ActionPanel/Row2/PlayMonster
@onready var btn_invade: Button = $ActionPanel/Row2/Invade
@onready var btn_end_main: Button = $ActionPanel/Row2/EndMain
@onready var btn_cancel: Button = $ActionPanel/Row0/Cancel
@onready var btn_confirm: Button = $ActionPanel/Row0/Confirm
@onready var confirm_glyph: ControllerGlyph = $ActionPanel/Row0/Confirm/ConfirmGlyph

# Deck search UI references
@onready var deck_search_overlay: DeckSearchOverlayUI = $DeckSearchOverlay
# Internal deck-search widget refs kept ONLY for the mobile styling pass
# (logic lives in deck_search_overlay.gd now)
@onready var deck_search_skip: Button = $DeckSearchOverlay/DeckSearchPanel/VBox/SkipButton
@onready var deck_search_show_all: CheckButton = $DeckSearchOverlay/DeckSearchPanel/VBox/ToggleRow/ShowAllToggle
@onready var deck_search_stacked: CheckButton = $DeckSearchOverlay/DeckSearchPanel/VBox/ToggleRow/StackedToggle
@onready var deck_search_view_board: Button = $DeckSearchOverlay/DeckSearchPanel/VBox/ToggleRow/ViewBoardButton
@onready var hand_toggle_button: Button = $HandButtonStack/HandToggleButton
@onready var sort_hand_button: Button = $HandButtonStack/SortHandButton
@onready var opponent_hand_button_stack: HBoxContainer = $OpponentHandButtonStack
@onready var opponent_hand_toggle_button: Button = $OpponentHandButtonStack/OpponentHandToggleButton
@onready var opponent_sort_hand_button: Button = $OpponentHandButtonStack/OpponentSortHandButton

# Deck arrange overlay UI references
@onready var deck_arrange_overlay: DeckArrangeOverlayUI = $DeckArrangeOverlay
# Internal refs kept ONLY for the mobile styling pass
@onready var deck_arrange_view_board: Button = $DeckArrangeOverlay/DeckArrangePanel/VBox/ButtonRow/ViewBoardButton
@onready var deck_arrange_confirm: Button = $DeckArrangeOverlay/DeckArrangePanel/VBox/ButtonRow/ConfirmButton

# Card select overlay UI references
@onready var card_pool_select_overlay: CardSelectOverlayUI = $CardSelectOverlay
# Internal refs kept ONLY for the mobile styling pass
@onready var card_pool_select_show_all: CheckButton = $CardSelectOverlay/CardSelectPanel/VBox/ToggleRow/ShowAllToggle
@onready var card_pool_select_stacked: CheckButton = $CardSelectOverlay/CardSelectPanel/VBox/ToggleRow/StackedToggle
@onready var card_pool_select_view_board: Button = $CardSelectOverlay/CardSelectPanel/VBox/ToggleRow/ViewBoardButton
@onready var card_pool_select_skip: Button = $CardSelectOverlay/CardSelectPanel/VBox/ButtonRow/SkipButton
@onready var card_pool_select_confirm: Button = $CardSelectOverlay/CardSelectPanel/VBox/ButtonRow/ConfirmButton

# Discard view UI references
@onready var discard_view_overlay: CardGridViewerUI = $DiscardViewOverlay
# Internal refs kept ONLY for the mobile styling pass
@onready var discard_view_close: Button = $DiscardViewOverlay/DiscardViewPanel/VBox/CloseButton
@onready var discard_view_stacked: CheckButton = $DiscardViewOverlay/DiscardViewPanel/VBox/StackedToggle

var _view_board_source_overlay: Control = null
var _minimize_chip: MinimizeChip = null

# Monster deck view UI references
@onready var monster_deck_view_overlay: CardGridViewerUI = $MonsterDeckViewOverlay
# Internal refs kept ONLY for the mobile styling pass
@onready var monster_deck_view_close: Button = $MonsterDeckViewOverlay/MonsterDeckViewPanel/VBox/CloseButton
@onready var monster_deck_view_stacked: CheckButton = $MonsterDeckViewOverlay/MonsterDeckViewPanel/VBox/StackedToggle

# Zone stack view UI references
@onready var zone_stack_view_overlay: CardGridViewerUI = $ZoneStackViewOverlay
# Internal ref kept ONLY for the mobile styling pass
@onready var zone_stack_view_close: Button = $ZoneStackViewOverlay/ZoneStackViewPanel/VBox/CloseButton

# Card zoom overlay
@onready var card_zoom_overlay: CardZoomOverlayUI = $CardZoomOverlay


# Turn tracker: main phase labels [player_id][phase_index]
# Turn tracker labels — owned by TurnTrackerModule (forwarding property for
# the header name updates that remain on the board during extraction)
var _turn_tracker_headers: Array:
	get: return _tracker.headers

# Card hover preview
var _preview_container: Control
var _preview_bg: Panel
var _preview_card: Control


# State tracking
# Selection state — owned by SelectionController (forwarding properties for
# the board _input path, mobile cluster, sync, and rematch reset)
var pending_action: CardEnums.ActionType:
	get: return _selection.pending_action
	set(v): _selection.pending_action = v
var waiting_for_card_select: bool:
	get: return _selection.waiting_for_card_select
	set(v): _selection.waiting_for_card_select = v
var waiting_for_zone_select: bool:
	get: return _selection.waiting_for_zone_select
	set(v): _selection.waiting_for_zone_select = v
@warning_ignore("unused_private_class_variable") # read via _board._x by modules
var _selected_card_data: Dictionary:
	get: return _selection._selected_card_data
	set(v): _selection._selected_card_data = v
var _awaiting_confirmation: bool = false
## The ask view last seen (`_on_ask_view_changed`).
var _announced_view: AskView = null
## Seat answering the shown step confirmation (BoardInputRouter's CONFIRM_STEP).
var _confirmation_seat: int = -1
var _leave_dialog: ConfirmationDialog = null


# Action blocking — prevents input while an action is being processed
var _action_pending: bool = false


# Which player went first (the turn tracker's * indicator, saves, stats).
# Owned by GameSession (forwarding property for the board's modules).
var _first_player_id: int:
	get: return _session.first_player_id
	set(v): _session.first_player_id = v

# Rematch state — owned by EndGameController (forwarding properties for the
# board-side rematch reset and the reconnect cluster during extraction)
var _rematch_requested: bool:
	get: return _end_game.rematch_requested
	set(v): _end_game.rematch_requested = v
var _opponent_rematch_requested: bool:
	get: return _end_game.opponent_rematch_requested
	set(v): _end_game.opponent_rematch_requested = v
var _game_ended_by_disconnect: bool = false
var _rematch_deck_select: VBoxContainer:
	get: return _end_game.rematch_deck_select
	set(v): _end_game.rematch_deck_select = v
var _rematch_deck_changed: bool:
	get: return _end_game.rematch_deck_changed
	set(v): _end_game.rematch_deck_changed = v
var _rematch_deck_name: String:
	get: return _end_game.rematch_deck_name
	set(v): _end_game.rematch_deck_name = v

# Reconnect state — owned by ReconnectController (forwarding properties for
# the main-menu exit, rematch reset, and EndGameController during extraction)
var _reconnect_cumulative_seconds: float:
	get: return _reconnect.cumulative_seconds
	set(v): _reconnect.cumulative_seconds = v
@warning_ignore("unused_private_class_variable") # read via _board._x by modules
var _waiting_for_reconnect: bool:
	get: return _reconnect.waiting_for_reconnect
	set(v): _reconnect.waiting_for_reconnect = v
## In-flight host->client prompt, owned by MultiplayerSync (forwarding
## property — overlay request senders still write it during extraction).
var _pending_interaction: Dictionary:
	get: return _sync._pending_interaction
	set(v): _sync._pending_interaction = v
# Reconnect overlay — owned by ReconnectController
@warning_ignore("unused_private_class_variable") # read via _board._x by modules
var _reconnect_overlay: ColorRect:
	get: return _reconnect.overlay

var _stats_uploaded: bool:
	get: return _end_game.stats_uploaded
	set(v): _end_game.stats_uploaded = v

# Standby choice selection state (for choosing ability resolution order)

# Monster rank-up selection state


# Turn tracker transition queue (delays between phase changes)

# Hand expand toggle
# Hand expand state — owned by HandController (forwarding properties for
# _position_hands and the rematch reset during extraction)
var _hand_expanded: bool:
	get: return _hand.hand_expanded
	set(v): _hand.hand_expanded = v
const HAND_EXPAND_OFFSET: float = 160.0

var _opponent_hand_expanded: bool:
	get: return _hand.opponent_hand_expanded
	set(v): _hand.opponent_hand_expanded = v
const OPPONENT_HAND_EXPAND_OFFSET: float = 195.0

# Mobile layout — owned by MobileLayout (forwarding properties for the
# paths that still read mobile state during extraction)
# (null-guarded: _notification can fire before @onready assigns _mobile)
var _is_mobile_layout: bool:
	get: return _mobile != null and _mobile.is_mobile_layout
	set(v): _mobile.is_mobile_layout = v
@warning_ignore("unused_private_class_variable") # read via _board._x by modules
var _mobile_phase_label: Label:
	get: return _mobile._mobile_phase_label if _mobile else null
var _mobile_chat_bar: PanelContainer:
	get: return _mobile._mobile_chat_bar if _mobile else null
var _fab_main_btn: Button:
	get: return _mobile._fab_main_btn if _mobile else null
@warning_ignore("unused_private_class_variable")
var _fab_container: Control:
	get: return _mobile._fab_container if _mobile else null
@warning_ignore("unused_private_class_variable")
var _fab_action_btns: Array[Button]:
	get: return _mobile._fab_action_btns if _mobile else []


func _set_action_buttons_visible(vis: bool) -> void:
	action_panel.get_node("Row0").visible = vis
	action_panel.get_node("Row1").visible = vis
	action_panel.get_node("Row2").visible = vis
	if _fab_main_btn:
		_fab_main_btn.visible = vis
		btn_end_main.visible = vis
		btn_confirm.visible = vis
		btn_cancel.visible = vis
		btn_confirm.disabled = true
		btn_cancel.disabled = true
		if not vis:
			_collapse_fab_instant()


func _ready() -> void:
	# Free deck-builder texture cache to reclaim memory for gameplay
	CardScript.clear_texture_cache()

	is_multiplayer_game = NetworkManager.is_multiplayer()
	is_bot_game = NetworkManager.mode == NetworkManager.Mode.SOLO_BOT
	is_lesson_game = NetworkManager.mode == NetworkManager.Mode.LESSON
	_is_lobby_bot = NetworkManager.is_lobby_bot_game()
	local_player_id = NetworkManager.get_local_player_id() if is_multiplayer_game else (NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0)
	# Game actions and engine-choice answers leave through one port (ADR 0009):
	# a client sends them to the host, a host / solo board to its own engine.
	if is_multiplayer_game and not NetworkManager.is_host():
		_session.commands = RemoteMatchCommands.new(_sync)
	else:
		_session.commands = LocalMatchCommands.new(_session, func(chosen_id: int) -> void: _first_player.result = chosen_id)
	# The local player reads "You" in the log; a hotseat game (both seats at
	# this screen) names both (hunterdurbin/godzilla-sim-issue-tracker#123 row 10).
	log_view.viewer_seat = GameLog.NO_VIEWER if is_hotseat_game else local_player_id
	log_view.string_resolver = _resolve_translated_text

	# Wire hand CardManagers to PlayerBoards
	for seat in range(player_boards.size()):
		player_boards[seat].hand_manager = player_hands[seat]

	# Rearrange layout for client so local player sees their board at bottom
	_arrange_for_local_player()

	# Make turn tracker labels clickable to toggle auto settings
	_tracker.setup_settings_toggles()

	# MultiplayerSync decodes the RPCs this board receives and calls these
	# ports: the client-bound ones (prompts, state, lifecycle) and the
	# host-bound ones (the client's choices, concede, rematch, chat).
	_sync.client_board = GameBoardClientPort.new(self)
	_sync.host_board = GameBoardHostPort.new(self)

	# Effect prompt router: hooks + per-prompt handlers must be registered
	# BEFORE the session starts so the router binds them on session_started.
	_router.translate_prompt = _resolve_translated_text
	_router.on_pre_remote_dispatch = _flush_broadcast
	_router.on_pending_interaction = func(method: String, args: Array, player_id: int) -> void:
		_pending_interaction = {"method": method, "args": args, "player": player_id}
	_router.on_view_board_request = _on_overlay_view_board
	_router.card_zoom_request = _show_card_zoom
	_router.ability_banner_show = _ability_banner.show_ability
	_router.ability_banner_hide = _ability_banner.hide_banner
	_router.answer_sink = input_router.submit
	_ability_banner.zoom_requested = _show_card_zoom
	card_zoom_overlay.on_hidden = _on_card_zoom_hidden
	card_zoom_overlay.on_source_clicked = _zoom_to_source
	_router.register_handler("deck_search", deck_search_overlay.show_prompt)
	_router.register_handler("deck_arrange", deck_arrange_overlay.show_prompt)
	_router.register_handler("card_select", card_pool_select_overlay.show_prompt)
	_router.register_handler("monster_rankup", _show_monster_rankup)
	_router.register_handler("cards_revealed", zone_stack_view_overlay.show_revealed)
	# Board prompts served by BoardAsks: the router serves a local seat's
	# here and RPCs a remote seat's (hunterdurbin/godzilla-sim-issue-tracker#259).
	_router.register_handler("strategy_target", _open_strategy_target)
	_router.register_handler("zone_target", _open_zone_target)
	_router.register_handler("zones_target", _open_zones_target)
	_router.register_handler("hand_card_selection", _show_local_hand_card_selection)
	_router.register_handler("hand_discard", _show_local_hand_discard)
	_router.register_handler("choice", _open_choice)

	if not is_multiplayer_game or NetworkManager.is_host():
		# Seed RNG: use saved seed if loading, otherwise bot_seed for bot games
		var loaded_seed: int = int(GameSerializer.pending_load.get("game_seed", -1))
		if loaded_seed > 0:
			NetworkManager.bot_seed = loaded_seed
			print("[GameBoard._ready] Using saved game_seed=%d" % loaded_seed)
		if NetworkManager.mode == NetworkManager.Mode.SOLO_BOT:
			_apply_bot_seed()
		elif loaded_seed > 0:
			# Non-bot mode but has a saved seed — apply it for consistency
			seed(loaded_seed)
			print("[GameBoard._ready] Seeded RNG with %d (non-bot mode)" % loaded_seed)

		# Host / solo: create and run TurnManager (construction owned by session)
		var pending_load: Dictionary = GameSerializer.pending_load
		if not pending_load.is_empty():
			_loaded_from_save = true
			_first_player_id = pending_load.get("first_player_id", 0)
			GameSerializer.pending_load = {}
		_session.start_host_session(CardData, local_player_id, pending_load, session_config_override)
		var seats: int = turn_manager.game_state.seat_count()
		if seats > player_boards.size():
			_build_all_together_seats(seats)
		for i in range(2):
			if i < _turn_tracker_headers.size():
				_turn_tracker_headers[i].text = GameLog.player_name(i)

		# Connect turn manager signals
		turn_manager.phase_started.connect(_on_phase_started)
		turn_manager.phase_ended.connect(_on_phase_ended)
		turn_manager.sub_phase_changed.connect(_on_sub_phase_changed)
		turn_manager.awaiting_player_action.connect(_on_awaiting_action)
		turn_manager.turn_started.connect(_on_turn_started)
		turn_manager.player_input.confirmation_requested.connect(_on_confirmation_requested)

		# Connect action handler signals for visual feedback
		turn_manager.events.battle_card_played.connect(_on_battle_card_played)
		turn_manager.events.monster_advanced.connect(_on_monster_advanced)
		turn_manager.events.battle_card_crushed.connect(_on_battle_card_crushed)
		turn_manager.events.counter_succeeded.connect(_on_counter_succeeded)
		turn_manager.events.play_cancelled.connect(_on_play_cancelled)
		turn_manager.events.monster_countered.connect(_on_monster_countered)

		# Connect effect handler signals for player choice UIs
		turn_manager.action_handler.effect_handler.effect_zone_highlighted.connect(_on_effect_zone_highlighted)
		turn_manager.action_handler.effect_handler.effect_zone_unhighlighted.connect(_on_effect_zone_unhighlighted)
		turn_manager.action_handler.effect_handler.effect_card_highlighted.connect(_on_effect_card_highlighted)
		turn_manager.action_handler.effect_handler.effect_card_unhighlighted.connect(_on_effect_card_unhighlighted)

		# Set up replay recorder (a lesson records none: hunterdurbin/godzilla-sim-issue-tracker#152 row 14)
		if not is_lesson_game:
			_setup_replay_recorder()

		# Set up bot player for Solo v Bot mode
		if is_bot_game:
			_setup_bot()

		# Connect player state signals so mid-effect changes (e.g. search_deck adding
		# a card to hand) trigger visual updates immediately
		for player in turn_manager.game_state.players:
			player.hand_changed.connect(_on_state_changed)
			player.zones_changed.connect(_on_state_changed)
			player.rage_changed.connect(_on_state_changed.unbind(1))
			player.monster_changed.connect(_on_state_changed)
			player.discard_changed.connect(_on_state_changed)
			player.deck_changed.connect(_on_state_changed)
			player.strategy_zones_changed.connect(_on_state_changed)
	else:
		# Client: initialize empty client state, wait for host RPCs
		_client_players = [PlayerState.new(0), PlayerState.new(1)]
		GameLog.player_names[local_player_id] = GameSettings.player_name
		# If this is a reconnect (is_in_game was set before scene load), the host
		# already sent state before this scene existed — request a fresh broadcast.
		if NetworkManager.is_in_game:
			_sync._rpc_request_resync.rpc_id(NetworkManager.host_peer_id)
			RpcLogger.log_send("send_player_name", GameSettings.player_name.length())
			_sync._rpc_send_player_name.rpc_id(NetworkManager.host_peer_id, GameSettings.player_name)

	# Connect buttons
	_selection.setup()
	input_router.setup()
	flight_queue.busy_changed.connect(refresh_actions.unbind(1))
	# The controller cursor follows the open ask as it follows
	# SelectionController's prompts (mode = AskView.kind).
	asks.view_changed.connect(_on_ask_view_changed)
	btn_bug_report.pressed.connect(_on_bug_report_pressed)
	btn_concede.pressed.connect(_on_concede_pressed)
	btn_main_menu.pressed.connect(_on_main_menu_pressed)
	btn_sound_toggle.gui_input.connect(_on_sound_gui_input)
	btn_music_toggle.gui_input.connect(_on_music_gui_input)
	btn_export_log.pressed.connect(_on_export_log_pressed)
	_update_sound_button_text()
	_update_music_button_text()
	btn_rematch.pressed.connect(_on_rematch_pressed)
	btn_end_menu.pressed.connect(_on_main_menu_pressed)

	# Connect hand right-click for card zoom (bind player_id to filter opponent's hand)
	for seat in range(player_hands.size()):
		player_hands[seat].hand_card_right_clicked.connect(_on_hand_card_right_clicked.bind(seat))

	# Listen for disconnects in multiplayer
	if is_multiplayer_game:
		NetworkManager.is_in_game = true
		_reconnect.setup()
		# Save reconnect session for app-restart recovery (online only)
		if NetworkManager.mode in [NetworkManager.Mode.ONLINE_HOST, NetworkManager.Mode.ONLINE_CLIENT, NetworkManager.Mode.ONLINE]:
			GameSettings.save_reconnect_session(
				NetworkManager.get_game_code(),
				NetworkManager.is_host(),
				NetworkManager.format,
				NetworkManager.is_public_room,
				NetworkManager.room_token,
			)

	# Minimize chip: restores a "View Board"-minimized selection overlay
	_minimize_chip = MinimizeChip.new()
	_minimize_chip.pressed.connect(_on_minimize_chip_pressed)
	add_child(_minimize_chip)
	# Prompt overlays die silently on game end — drop the chip with them
	end_game_panel.visibility_changed.connect(func() -> void:
		if end_game_panel.visible:
			_clear_minimize_chip())
	_hand.setup()
	opponent_hand_button_stack.visible = not is_multiplayer_game

	# Bot card visibility toggle
	if is_bot_game:
		_setup_bot_visibility_toggle()

	# Lobby-bot mode: show waiting banner + listen for arriving opponent
	if _is_lobby_bot:
		_setup_lobby_bot_ui()

	# Server-stall indicator (dedicated server only; relay/LAN games route
	# through a player-host and disconnects are covered by ReconnectController)
	if NetworkManager.mode == NetworkManager.Mode.ONLINE:
		_setup_pending_indicator()

	# Save game button (solo/bot only); a lesson swaps the system menu instead
	if is_lesson_game:
		_sys_menu.setup_lesson_menu()
	elif not is_multiplayer_game:
		_setup_save_button()

	_setup_rematch_deck_select()

	for pboard in player_boards:
		# Discard view, monster deck view, zone stack view
		pboard.discard_clicked.connect(_on_discard_clicked)
		pboard.monster_deck_clicked.connect(_on_monster_deck_clicked)
		pboard.zone_slot_clicked.connect(_on_zone_slot_clicked)
		pboard.strategy_slot_clicked.connect(_on_strategy_slot_clicked)
		# Card zoom (right-click)
		pboard.zone_slot_right_clicked.connect(_on_zone_slot_right_clicked)
		pboard.strategy_slot_right_clicked.connect(_on_strategy_slot_right_clicked)

	# Log card chips preview on hover; the reshuffle link opens its snapshot.
	log_view.card_hovered.connect(_on_log_card_hovered)
	log_view.card_unhovered.connect(_on_log_card_unhovered)
	log_view.link_clicked.connect(_on_log_link_clicked)

	# Hide overlays and prompts
	end_game_panel.visible = false
	action_prompt_panel.visible = false

	# Ensure overlays render above hand cards (which have incrementing z_index)
	end_game_panel.z_index = 100

	# Leave game confirmation dialog
	_leave_dialog = ConfirmationDialog.new()
	_leave_dialog.title = tr("STR_GB_EXIT_LESSON") if is_lesson_game else tr("STR_GB_LEAVE_TITLE")
	# A lesson left partway starts again at step 1
	# (hunterdurbin/godzilla-sim-issue-tracker#152 row 23).
	_leave_dialog.dialog_text = tr("STR_GB_LEAVE_LESSON_PROMPT") if is_lesson_game else tr("STR_GB_LEAVE_PROMPT")
	_leave_dialog.ok_button_text = tr("STR_GB_EXIT_LESSON") if is_lesson_game else tr("STR_GB_LEAVE_OK")
	_leave_dialog.cancel_button_text = tr("STR_COMMON_CANCEL")
	_leave_dialog.confirmed.connect(_on_main_menu_pressed)
	add_child(_leave_dialog)
	GamepadHelper.register_modal(_leave_dialog)
	GamepadHelper.register_modal(end_game_panel, func() -> Control: return btn_rematch)

	# Card hover preview panel (right side of screen)
	_preview_container = Control.new()
	_preview_container.anchor_left = 0.75
	_preview_container.anchor_right = 0.995
	_preview_container.anchor_top = 0.05
	_preview_container.anchor_bottom = 0.75
	_preview_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_container.z_index = 100
	_preview_container.visible = false
	add_child(_preview_container)

	_preview_bg = Panel.new()
	_preview_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.0, 0.0, 0.0, 0.4)
	bg_style.corner_radius_top_left = 8
	bg_style.corner_radius_top_right = 8
	bg_style.corner_radius_bottom_left = 8
	bg_style.corner_radius_bottom_right = 8
	_preview_bg.add_theme_stylebox_override("panel", bg_style)
	_preview_container.add_child(_preview_bg)

	_preview_card = card_scene.instantiate()
	_preview_card.drag_enabled = false
	_preview_card.hover_scale = 1.0
	_preview_card.hover_lift = 0.0
	_preview_container.add_child(_preview_card)
	_set_mouse_filter_ignore_recursive(_preview_card)

	for pboard in player_boards:
		pboard.card_preview_requested.connect(_show_card_preview)
		pboard.card_preview_cleared.connect(_hide_card_preview)

	# Position hands over hand spaces (deferred so layout is resolved)
	call_deferred("_position_hands")

	# Re-position hands whenever player boards resize (stretch ratio changes, etc.)
	for pboard in player_boards:
		pboard.resized.connect(func(): call_deferred("_position_hands"))

	# Apply mobile layout adjustments (deferred so containers are resolved);
	# All Together has none (row 22).
	if GameSettings.use_mobile_layout and not all_together_layout.active:
		_is_mobile_layout = true
		call_deferred("_apply_mobile_layout")
	else:
		_apply_desktop_hand_button_stacks()

	# Action buttons stay disabled until the engine first awaits an action
	# (_on_awaiting_action enables the valid ones), so nothing looks
	# pressable before then. The scene's buttons start enabled, and a board
	# loaded at the beginning of the main phase resolves its start-of-main
	# abilities first (e.g. Lesson 13's Evolution search). The mobile FAB
	# (deferred _apply_mobile_layout) reparents these same buttons, so it
	# keeps their disabled state.
	_disable_all_buttons()
	# Initial board sync and start (host/solo only)
	if turn_manager:
		call_deferred("_start_game")


# Per-player auto settings — owned by TurnTrackerModule (forwarding property
# for the confirmation-flow readers)
var _player_settings: Array[Dictionary]:
	get: return _tracker.player_settings


## An All Together table (hunterdurbin/godzilla-sim-issue-tracker#231): a
## PlayerBoard and a hand for every seat past the scene's two, the opponents'
## row (AllTogetherLayout) and each seat's auto settings. Before the boards'
## and hands' signals are connected, which loop `player_boards` and
## `player_hands`.
func _build_all_together_seats(seats: int) -> void:
	if GameSettings.use_mobile_layout:
		push_warning("All Together has no mobile layout (hunterdurbin/godzilla-sim-issue-tracker#211 row 22): the desktop one shows.")
	all_together_layout.build(seats, local_player_id)
	_tracker.ensure_seat_settings(seats)


func _start_game() -> void:
	# Loaded from save: skip first-player choice, resume at the saved boundary
	if _loaded_from_save:
		_loaded_from_save = false
		_tracker.suppress_first_toast = true
		_apply_gradients_and_sync()
		SfxManager.play("game_setup")
		# A lesson's runner resumes the match once it has scripted the
		# seat and armed its first wait (LessonRunner.start;
		# hunterdurbin/godzilla-sim-issue-tracker#190).
		if not is_lesson_game:
			turn_manager.resume_game()
		return

	if is_bot_game:
		# Solo v Bot: let the human choose who goes first
		SfxManager.play("game_start")
		_first_player.start_choice(0)

		while _first_player.result < 0:
			await Engine.get_main_loop().process_frame

		_first_player.finish()
		_first_player_id = _first_player.result
		_apply_gradients_and_sync()
		SfxManager.play("game_setup")
		turn_manager.start_game(_first_player.result)
		return

	if not is_multiplayer_game:
		# Solo: no need to choose, player 1 always goes first
		_first_player_id = 0
		_apply_gradients_and_sync()
		SfxManager.play("game_setup")
		turn_manager.start_game(0)
		return

	# Multiplayer: randomly select which player gets to choose who goes first
	var chooser_id := randi() % 2

	_on_log_message(GameLog.coin_flip_won(chooser_id))

	if chooser_id != local_player_id:
		# The chooser is the remote client — send RPC, show waiting state locally
		_first_player.start_waiting()
		_first_player.chooser_id = chooser_id
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == chooser_id:
				RpcLogger.log_send("first_player_choice_requested", 0)
				_sync._rpc_first_player_choice_requested.rpc_id(peer_id)
	else:
		# Host is the chooser — tell the client to wait
		_first_player.start_choice(chooser_id)
		RpcLogger.log_send("first_player_waiting", 0)
		_sync._rpc_first_player_waiting.rpc()

	# Wait for the choice to resolve
	while _first_player.result < 0:
		await Engine.get_main_loop().process_frame

	_first_player.finish()
	# Tell the client to restore its action panel (waiting client never gets cleanup)
	RpcLogger.log_send("cleanup_first_player", 0)
	_sync._rpc_cleanup_first_player.rpc()
	_apply_gradients_and_sync()
	_first_player_id = _first_player.result
	_on_log_message(GameLog.first_player_chose(_first_player.result, true))
	SfxManager.play("game_start")
	turn_manager.start_game(_first_player.result)


func _setup_replay_recorder() -> void:
	_session.setup_replay_recorder(is_bot_game)


func _apply_bot_seed() -> void:
	var s: int = NetworkManager.bot_seed
	print("[_apply_bot_seed] Entry: NetworkManager.bot_seed=%d, _bot_seed_was_explicit=%s" % [s, _bot_seed_was_explicit])
	_bot_seed_was_explicit = s >= 0
	if s < 0:
		# Auto-generate a seed from the current unseeded RNG
		s = randi()
		print("[_apply_bot_seed] Auto-generated seed: %d" % s)
	NetworkManager.bot_seed = s
	seed(s)
	print("[Bot] RNG seed: %d" % s)
	_on_log_message(GameLog.seed_announce(s))


func _setup_bot() -> void:
	_session.setup_bot(local_player_id)
	for i in range(2):
		if i < _turn_tracker_headers.size():
			_turn_tracker_headers[i].text = GameLog.player_name(i)


func _setup_bot_visibility_toggle() -> void:
	_bot_visibility_button = Button.new()
	_bot_visibility_button.text = tr("STR_GB_SHOW_BOT_CARDS")
	_bot_visibility_button.toggle_mode = true
	_bot_visibility_button.custom_minimum_size = Vector2(140, 36)
	_bot_visibility_button.toggled.connect(_on_bot_visibility_toggled)
	add_child(_bot_visibility_button)


func _on_bot_visibility_toggled(toggled_on: bool) -> void:
	_bot_cards_visible = toggled_on
	_bot_visibility_button.text = tr("STR_GB_HIDE_BOT_CARDS") if toggled_on else tr("STR_GB_SHOW_BOT_CARDS")
	_update_hand_visibility(_get_current_pid())


func _setup_save_button() -> void:
	_sys_menu._setup_save_button()


func _on_save_game_pressed() -> void:
	_sys_menu._on_save_game_pressed()


func _apply_gradients_and_sync() -> void:
	for i in range(turn_manager.game_state.players.size()):
		var player: PlayerState = turn_manager.game_state.players[i]
		var board := board_for(i)
		if not player.current_monster.is_empty():
			board.apply_monster_gradient(player.current_monster)
	_sync_boards()


func _arrange_for_local_player() -> void:
	_layout._arrange_for_local_player()


func _position_hands() -> void:
	_layout._position_hands()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		if _is_mobile_layout:
			_mobile._apply_safe_area_insets()
		call_deferred("_position_hands")


func _fit_button_text(btn: Button, base_size: int = 18, min_size: int = 10) -> void:
	_layout._fit_button_text(btn, base_size, min_size)


static func _fmt_num(value: int) -> String:
	var negative := value < 0
	var s := str(absi(value))
	var result := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			result = "," + result
		result = s[i] + result
		count += 1
	return ("-" + result) if negative else result


func _apply_desktop_hand_button_stacks() -> void:
	_layout._apply_desktop_hand_button_stacks()


## The seat whose player sits at this board: its own seat, or in a hotseat
## game (both seats at this screen) the turn player. The controller cursor
## and Concede act for it.
func acting_seat() -> int:
	if not is_hotseat_game:
		return local_player_id # online, bot and lesson: always the human's seat
	return _get_current_pid() # hotseat: the shared pad follows the active seat


func _get_current_pid() -> int:
	if turn_manager:
		return turn_manager.game_state.current_player_id
	return _client_current_player_id


func _get_player_state(pid: int) -> PlayerState:
	if turn_manager:
		return turn_manager.game_state.players[pid]
	return _client_players[pid]


func _get_current_player() -> PlayerState:
	return _get_player_state(_get_current_pid())


func _get_opponent_player() -> PlayerState:
	return _get_player_state(1 - _get_current_pid())


## `seat`'s PlayerBoard (`player_boards`), or null for a seat the table does
## not have.
func board_for(seat: int) -> Control:
	return player_boards[seat] if seat >= 0 and seat < player_boards.size() else null


## `seat`'s hand (`player_hands`), or null for a seat the table does not have.
func hand_for(seat: int) -> CardManager:
	return player_hands[seat] if seat >= 0 and seat < player_hands.size() else null


## `seat`'s hand space (where its hand fans out), or null for a seat with
## none (an All Together table's opponents: their hands fan out over their
## boards, AllTogetherLayout).
func hand_space_for(seat: int) -> Control:
	return _hand_spaces.get(seat, null)


## The scene's two hand-space nodes, whoever they belong to now.
func hand_space_nodes() -> Array[Control]:
	return [$VBoxContainer/BoardArea/BoardColumn/Player1HandSpace,
			$VBoxContainer/BoardArea/BoardColumn/Player2HandSpace] as Array[Control]


## Replaces the seat → hand space map (AllTogetherLayout: only the local
## seat keeps one).
func assign_hand_spaces(spaces: Dictionary[int, Control]) -> void:
	_hand_spaces = spaces


## The other seat at a Head-to-head table (the opponent hand buttons, the
## opponent hand fan); -1 at an All Together table, which has no one
## opponent (its hands: AllTogetherLayout; the buttons stay hidden there,
## hunterdurbin/godzilla-sim-issue-tracker#232).
func head_to_head_opponent_seat() -> int:
	return -1 if all_together_layout.active else 1 - local_player_id


## Adds the next seat's board and hand (an All Together table;
## AllTogetherLayout puts `pboard` in the tree first): `board_for` /
## `hand_for` find them from now on. The hand goes after the last hand node.
func add_seat(pboard: Control, hand: CardManager) -> void:
	player_hands[-1].add_sibling(hand)
	player_boards.append(pboard)
	player_hands.append(hand)
	pboard.hand_manager = hand


## The opponents' row at an All Together table, left to right (the next
## player … the previous player; AllTogetherLayout); [] at Head-to-head.
func opponent_row_seats() -> Array[int]:
	return all_together_layout.row_seats()


## Locks every action button while a module's prompt is open.
func disable_action_buttons() -> void:
	_disable_all_buttons()


## An engine prompt's text as shown: a `STR_` key translated, else as is.
func translated_text(text: String) -> String:
	return _resolve_translated_text(text)


## Shows or blanks the Cancel / Confirm row. A mandatory prompt with nothing
## to confirm (OpponentChoiceAsk) blanks it rather than show two dead
## buttons; the row keeps its place so the action panel does not shift.
func set_step_buttons_shown(on: bool) -> void:
	action_panel.get_node("Row0").modulate.a = 1.0 if on else 0.0


## The seat whose turn it is (host or client state).
func current_seat() -> int:
	return _get_current_pid()


## The Save Game button (solo/bot desktop games), or null.
func save_game_button() -> Button:
	return _sys_menu._save_game_button


## Where the effect stack panel's top edge goes (EffectStackPanel.panel_top).
func set_effect_stack_top(top: float) -> void:
	_effect_stack.panel_top = top


# --- Action submission (BoardInputRouter sends it through MatchCommands) ---

## UI bookkeeping BoardInputRouter runs right before it sends a PLAY /
## END_MAIN game action: mark it pending and lock the action buttons.
func _before_action_sent() -> void:
	_action_pending = true
	_action_submitted_ms = Time.get_ticks_msec()
	_disable_all_buttons()
	# Clear the hand-card selection border on every submission. In multiplayer the
	# host's _rpc_receive_action_context handles this, but solo never gets that
	# RPC so a clicked-then-played card kept its yellow HighlightOverlay forever.
	_clear_card_highlight()


## Tracker shim — display logic lives on TurnTrackerModule (sync and a few
## board paths still call this).
func _update_turn_tracker(player_id: int, phase: CardEnums.GamePhase, sub_phase: int = 0) -> void:
	_tracker.update_turn_tracker(player_id, phase, sub_phase)


# --- Signal handlers from TurnManager (host/solo only) ---

func _on_phase_started(_phase: CardEnums.GamePhase) -> void:
	_sync_boards()
	_broadcast_state()


func _on_phase_ended(_phase: CardEnums.GamePhase) -> void:
	_sync_boards()
	_broadcast_state()


func _on_sub_phase_changed(_sub_index: int) -> void:
	# TurnTrackerModule updates current_sub_phase + display via its own
	# subscription (connected before this handler, so the broadcast below
	# serializes the new sub-phase).
	_broadcast_state()


func _on_turn_started(player_id: int) -> void:
	_sync_boards()
	_update_hand_visibility(player_id)
	all_together_layout.on_turn_changed(player_id)
	# Don't broadcast here — current_phase is still END from the previous turn.
	# The subsequent phase_started(START) signal handles the broadcast with correct state.

	_session.match_clock.turn_started(player_id, Time.get_ticks_msec())


func _on_awaiting_action(valid_actions: Array) -> void:
	_action_pending = false
	_sync_boards()

	if _session.is_automated_seat(_get_current_pid()):
		_disable_all_buttons()
		return

	if is_multiplayer_game:
		_broadcast_state()
		_flush_broadcast() # Action context must arrive after state
		var active_id := turn_manager.game_state.current_player_id

		# Compute playable indices for the active player
		var playable := _sync.compute_playable_data()
		var actions_json := JSON.stringify(valid_actions)
		var playable_json := JSON.stringify(playable)

		if active_id == local_player_id:
			# Host's turn
			_client_playable = playable
			_update_action_buttons(valid_actions)
		else:
			# Client's turn — send context, disable host buttons
			_disable_all_buttons()
			_pending_interaction = {"method": "action_context", "args": [actions_json, playable_json], "player": active_id}
			for peer_id in NetworkManager.peer_player_map:
				if NetworkManager.peer_player_map[peer_id] == active_id:
					RpcLogger.log_send("receive_action_context", actions_json.length() + playable_json.length())
					_sync._rpc_receive_action_context.rpc_id(peer_id, actions_json, playable_json)
	else:
		_update_action_buttons(valid_actions)


func _on_game_ended(winner_id: int, reason_key: String) -> void:
	_end_game.on_game_ended(winner_id, reason_key)


func _on_confirmation_requested(prompt: String, setting: String) -> void:
	var current_pid: int = turn_manager.game_state.current_player_id
	if _session.is_automated_seat(current_pid):
		return
	if is_multiplayer_game and current_pid != local_player_id:
		_flush_broadcast()
		_pending_interaction = {"method": "confirmation", "args": [prompt, setting], "player": current_pid}
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == current_pid:
				RpcLogger.log_send("confirmation_requested", prompt.length() + setting.length())
				_sync._rpc_confirmation_requested.rpc_id(peer_id, prompt, setting)
		return
	# Local player: check their per-player settings. An auto-skip the policy
	# refuses shows the step instead (it is the setting's, not a gesture).
	if _player_settings[current_pid].get(setting, false) \
			and input_router.allows(BoardIntent.confirm_step(current_pid, BoardIntent.PROBE)):
		input_router.submit(BoardIntent.confirm_step(current_pid, &"auto_skip"))
		return
	_show_confirmation(prompt, current_pid)


## Draw / next-turn step for `seat` (the local player answering it). Confirm
## answers it through BoardInputRouter (CONFIRM_STEP), whose executor calls
## _close_step_confirmation — no coroutine waits on the button, so a rematch
## or teardown mid-step leaves nothing behind.
func _show_confirmation(prompt: String, seat: int) -> void:
	_awaiting_confirmation = true
	_confirmation_seat = seat
	_disable_all_buttons()
	btn_confirm.text = _resolve_translated_text(prompt)
	_fit_button_text(btn_confirm)
	_apply_confirmation_offer()


## The step confirmation's Confirm, enabled when the policy allows it.
func _apply_confirmation_offer() -> void:
	btn_confirm.disabled = not input_router.allows(
			BoardIntent.confirm_step(_confirmation_seat, BoardIntent.PROBE))


## Take down the shown step confirmation (no-op when none is shown, e.g. an
## auto-skipped step).
func _close_step_confirmation() -> void:
	if not _awaiting_confirmation:
		return
	_awaiting_confirmation = false
	_confirmation_seat = -1
	btn_confirm.disabled = true
	btn_confirm.add_theme_font_size_override("font_size", 18)


func _on_state_changed() -> void:
	_sync_boards()
	if not asks.view.holds_hand:
		_update_hand_visibility(_get_current_pid())
	_broadcast_state()
	if replay_recorder:
		replay_recorder.on_state_changed()


func _on_log_message(token: Dictionary) -> void:
	_log_chat.append_message(token)


## Defensive client-side fallback: log lines and prompts ship from the host
## as already-translated strings (host's `tr()` baked the result into the RPC
## payload). If the host's `tr()` ever returns the key literally — e.g. a
## transient TranslationServer state or a build/version drift — the client
## otherwise displays "STR_..." verbatim. Re-running `tr()` on the local side
## resolves it when the key exists in our translation table.
func _resolve_translated_text(text: String) -> String:
	if not text.begins_with("STR_"):
		return text
	# tr() expects no leading/trailing whitespace to find a match
	var stripped := text.strip_edges()
	var translated := tr(stripped)
	if translated == stripped:
		return text
	return text.replace(stripped, translated)


func _dispatch_chat(text: String) -> void:
	_log_chat.dispatch_chat(text)


# --- Action handler visual feedback ---

func _on_play_cancelled(player_id: int) -> void:
	if is_multiplayer_game and player_id != local_player_id:
		# The acting player's dragged card lives on their screen — tell that
		# peer to restore it (board state arrives via the snapshot broadcast).
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == player_id:
				RpcLogger.log_send("play_cancelled", 4)
				_sync._rpc_play_cancelled.rpc_id(peer_id, player_id)
	_restore_cancelled_play(player_id)
	# Sync boards in case the cost prompt changed hand/discard state
	_sync_boards()


func _restore_cancelled_play(player_id: int) -> void:
	# Reset the dragged card's scale/state and tween it back to its slot.
	_clear_card_highlight()
	# A dropped card that went back is showcased when played later.
	flight_queue.forget_drop()
	var board: Control = board_for(player_id)
	if board and board.hand_manager:
		for card in board.hand_manager.get_cards():
			card.is_locked_in_zone = false
			if card.is_snap_previewing:
				card.end_snap_preview()
			if card.tween:
				card.tween.kill()
			card.scale = card.original_scale
		board.hand_manager.exit_selection_mode()
		# Drop-handled drag skipped arrange_cards, so the dragged card is still
		# at its drop position. Move only that card back to its slot — leave
		# the rest of the player's hand order untouched.
		board.hand_manager.restore_drop_handled_card_position()


func _on_battle_card_played(_player_id: int, _card: Dictionary, _zone_index: int) -> void:
	_sync_boards()
	_broadcast_state()


func _on_monster_advanced(_player_id: int, _from_zone: int, _to_zone: int) -> void:
	_sync_boards()
	_broadcast_state()


func _on_battle_card_crushed(_player_id: int, _zone_index: int, _card: Dictionary) -> void:
	_sync_boards()
	_broadcast_state()


func _on_counter_succeeded(_player_id: int, _total_cp: int, _threat: int, _rage_threat: int, _effect_threat: int) -> void:
	_sync_boards()
	_broadcast_state()


func _threat_mod_for(pid: int) -> int:
	## The threat label's modifier for a player (bug reports), on both host
	## (ModifierBreakdown.threat_label_mod via the session) and client (the
	## last broadcast).
	if turn_manager and turn_manager.effect_handler:
		return _session.threat_label_mod(pid)
	if pid >= 0 and pid < _client_threat_modifiers.size():
		return int(_client_threat_modifiers[pid])
	return 0


func _on_monster_countered(_player_id: int, _old_monster: Dictionary, _new_monster: Dictionary) -> void:
	_sync_boards()
	_broadcast_state()


# --- Sound toggle ---

const _VOLUME_VALUE_KEYS := ["STR_VOL_OFF", "25%", "50%", "75%", "100%"]

func _on_sound_gui_input(event: InputEvent) -> void:
	_sys_menu._on_sound_gui_input(event)


func _on_sound_toggle_pressed() -> void:
	_sys_menu._on_sound_toggle_pressed()


func _update_sound_button_text() -> void:
	_sys_menu._update_sound_button_text()


func _on_music_gui_input(event: InputEvent) -> void:
	_sys_menu._on_music_gui_input(event)


func _on_music_toggle_pressed() -> void:
	_sys_menu._on_music_toggle_pressed()


func _update_music_button_text() -> void:
	_sys_menu._update_music_button_text()


func _on_bug_report_pressed() -> void:
	_sys_menu._on_bug_report_pressed()


func _build_bug_report_body() -> String:
	return _sys_menu._build_bug_report_body()


func _on_export_log_pressed() -> void:
	_sys_menu._on_export_log_pressed()


func _on_concede_pressed() -> void:
	_sys_menu._on_concede_pressed()


func _on_main_menu_pressed() -> void:
	_sys_menu._on_main_menu_pressed()


func _on_restart_lesson_pressed() -> void:
	_sys_menu._on_restart_lesson_pressed()


func _on_rematch_pressed() -> void:
	_end_game.on_rematch_pressed()


func _execute_rematch() -> void:
	# 1. Hide end game panel and reset rematch flags
	end_game_panel.visible = false
	_rematch_requested = false
	_opponent_rematch_requested = false
	_game_ended_by_disconnect = false
	_rematch_deck_select.visible = false
	_rematch_deck_select.set_disabled(false)
	_rematch_deck_changed = false
	_rematch_deck_name = ""
	_reconnect_cumulative_seconds = 0.0
	_pending_interaction = {}
	# Re-save session with fresh timestamp for the new game
	if is_multiplayer_game and NetworkManager.mode in [NetworkManager.Mode.ONLINE_HOST, NetworkManager.Mode.ONLINE_CLIENT, NetworkManager.Mode.ONLINE]:
		GameSettings.save_reconnect_session(
			NetworkManager.get_game_code(),
			NetworkManager.is_host(),
			NetworkManager.format,
			NetworkManager.is_public_room,
			NetworkManager.room_token,
		)

	# 2. Clear visual state on both boards
	for pboard in player_boards:
		pboard.reset_visuals()

	# 3. Clear hands
	for hand in player_hands:
		hand.clear_cards(true)

	# 4. Reset game_board state variables
	_action_pending = false
	_awaiting_confirmation = false
	_confirmation_seat = -1
	_selection.reset_for_rematch()
	_first_player.choosing = false
	_first_player.chooser_id = -1
	_first_player.result = -1
	_hand_expanded = false
	_opponent_hand_expanded = false
	_sync.reset_for_rematch()
	_client_gradients_applied = false
	_session.reset_match_facts()
	_stats_uploaded = false

	# 5. Restore action panel and hide overlays
	_first_player.finish()
	asks.close()
	# The controller cursor leaves whatever prompt or play stage it was in
	# (a match can end mid card_to_zone / confirm), ask open or not: `close`
	# announces nothing when none is.
	_selection.announce_prompt("none", [])
	_selection._cleanup_prompt_previews()
	_effect_stack.reset()
	_clear_card_attention()
	_update_tracker_collapse()
	_set_action_buttons_visible(true)
	action_prompt_panel.visible = false
	deck_search_overlay.visible = false
	deck_arrange_overlay.visible = false
	card_pool_select_overlay.visible = false
	_clear_minimize_chip()
	discard_view_overlay.visible = false
	monster_deck_view_overlay.visible = false
	zone_stack_view_overlay.visible = false
	card_zoom_overlay.visible = false
	hide_ability_banner()

	# 6. Reset client state
	_client_players = [PlayerState.new(0), PlayerState.new(1)]
	_client_current_player_id = 0
	_client_turn_number = 0
	_client_phase = CardEnums.GamePhase.START
	_client_playable = {}
	_client_cp_modifiers = [0, 0]
	_client_threat_modifiers = [0, 0]
	_client_zone_cp_mods = [[], []]
	_client_strategy_cp_mods = [[], []]
	_client_zone_rank_mods = [[], []]
	_client_hand_rank_mods = [[], []]
	_client_hand_power_mods = [[], []]
	_client_monster_cp_mods = [0, 0]
	_client_modifier_breakdowns = {}

	# 7. Clear game log
	_log_chat.clear()

	# 8. Reset turn tracker display
	_tracker.reset_for_rematch()

	# 9. Recreate TurnManager (host/solo only)
	if not is_multiplayer_game or NetworkManager.is_host():
		# Drop old TurnManager reference (RefCounted — will be GC'd)
		turn_manager = null
		await get_tree().process_frame

		# Solo v Bot: seed RNG for deterministic behavior
		if NetworkManager.mode == NetworkManager.Mode.SOLO_BOT:
			if not _bot_seed_was_explicit:
				NetworkManager.bot_seed = -1
			_apply_bot_seed()
			# Re-pick the bot's deck from its random pool, if configured.
			# Empty pool → picker returns "" and we keep the previous deck.
			if GameSettings.bot_random_deck_enabled and GameSettings.bot_random_deck_on_rematch:
				var picked := GameSettings.pick_weighted_random_deck()
				if not picked.is_empty():
					DecklistManager.select_deck_for_player(1, picked)

		_session.start_host_session(CardData, local_player_id, {}, session_config_override)
		# All Together: no resize left playing, the row laid out afresh.
		all_together_layout.reset()
		asks.close()
		for i in range(2):
			if i < _turn_tracker_headers.size():
				_turn_tracker_headers[i].text = GameLog.player_name(i)

		# Reconnect turn manager signals
		turn_manager.phase_started.connect(_on_phase_started)
		turn_manager.phase_ended.connect(_on_phase_ended)
		turn_manager.sub_phase_changed.connect(_on_sub_phase_changed)
		turn_manager.awaiting_player_action.connect(_on_awaiting_action)
		turn_manager.turn_started.connect(_on_turn_started)
		turn_manager.player_input.confirmation_requested.connect(_on_confirmation_requested)

		# Reconnect action handler signals
		turn_manager.events.battle_card_played.connect(_on_battle_card_played)
		turn_manager.events.monster_advanced.connect(_on_monster_advanced)
		turn_manager.events.battle_card_crushed.connect(_on_battle_card_crushed)
		turn_manager.events.counter_succeeded.connect(_on_counter_succeeded)
		turn_manager.events.play_cancelled.connect(_on_play_cancelled)
		turn_manager.events.monster_countered.connect(_on_monster_countered)

		# Reconnect effect handler signals
		turn_manager.action_handler.effect_handler.effect_zone_highlighted.connect(_on_effect_zone_highlighted)
		turn_manager.action_handler.effect_handler.effect_zone_unhighlighted.connect(_on_effect_zone_unhighlighted)
		turn_manager.action_handler.effect_handler.effect_card_highlighted.connect(_on_effect_card_highlighted)
		turn_manager.action_handler.effect_handler.effect_card_unhighlighted.connect(_on_effect_card_unhighlighted)

		# Reconnect bot player for Solo v Bot mode
		if is_bot_game:
			_setup_bot()

		# Reconnect player state signals
		for player in turn_manager.game_state.players:
			player.hand_changed.connect(_on_state_changed)
			player.zones_changed.connect(_on_state_changed)
			player.rage_changed.connect(_on_state_changed.unbind(1))
			player.monster_changed.connect(_on_state_changed)
			player.discard_changed.connect(_on_state_changed)
			player.deck_changed.connect(_on_state_changed)
			player.strategy_zones_changed.connect(_on_state_changed)

		# Set up replay recorder for the new game
		_setup_replay_recorder()

		# Start game (coin flip for multiplayer, immediate for solo)
		call_deferred("_start_game")
	else:
		# Client: just wait for state broadcasts from host
		_disable_all_buttons()


# --- Rematch deck select ---

func _setup_rematch_deck_select() -> void:
	_end_game.setup_rematch_deck_select()


func _populate_rematch_deck_select() -> void:
	_end_game.populate_rematch_deck_select()


# --- Button handlers ---


# --- Card selection flow ---


func _process(_delta: float) -> void:
	_update_mobile_chat_bar()
	_process_lobby_banner_tick()
	_process_pending_indicator()
	# Reconnect overlay display
	_reconnect.process_tick()
	if _reconnect.is_overlay_active():
		return # Skip normal drag processing while overlay is showing

	_selection.process_drag()


# Keep the floating chat bar docked just above the on-screen keyboard while it is visible.


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and chat_input.has_focus():
		if not chat_input.get_global_rect().has_point(event.global_position):
			chat_input.release_focus()

	# Tap outside the floating mobile chat bar dismisses it.
	if _mobile_chat_bar and _mobile_chat_bar.visible and event is InputEventMouseButton and event.pressed:
		if not _mobile_chat_bar.get_global_rect().has_point(event.global_position):
			_close_mobile_chat_bar()

	# Card zoom: pinch/pan/magnify/dismiss handling lives on the overlay
	if card_zoom_overlay.handle_input(event):
		get_viewport().set_input_as_handled()
		return

	# Dismiss overlays and skip optional prompts (priority order, topmost first)
	# Uses ui_cancel (ESC on keyboard, B/Circle on controller)
	if event.is_action_pressed("ui_cancel"):
		# Bumper focus (LB log / RB tracker) returns the cursor first — the
		# nav consumes B before the ladder can skip prompts or open dialogs.
		if _nav and _nav.consume_cancel_for_bumper_return():
			get_viewport().set_input_as_handled()
			return
		# Likewise a Select-toggle roam away from a mandatory choice: B
		# returns the cursor to the choice instead of falling through (B ON
		# the choice still hits the mandatory refusal below).
		if _nav and _nav.consume_cancel_for_effects_return():
			get_viewport().set_input_as_handled()
			return
		if card_zoom_overlay.visible:
			card_zoom_overlay.hide_zoom()
		elif board_editor_overlay.handle_cancel():
			pass # Consumed: cancelled placing / closed inspector / hid the editor
		elif deck_arrange_overlay.visible:
			pass # Mandatory — must confirm
		elif card_pool_select_overlay.visible:
			card_pool_select_overlay.try_skip()
		elif deck_search_overlay.visible:
			# ESC dismisses only when skip is allowed; otherwise the prompt is mandatory.
			deck_search_overlay.try_skip()
		elif discard_view_overlay.visible:
			discard_view_overlay.try_close()
		elif monster_deck_view_overlay.visible:
			monster_deck_view_overlay.try_close() # Refused during mandatory rank-up
		elif zone_stack_view_overlay.visible:
			zone_stack_view_overlay.try_close()
		elif _minimize_chip.visible:
			_restore_minimized_overlay()
		elif _is_mobile_layout and _mobile.fab_expanded():
			_collapse_fab_instant()
		elif input_router.cancel_key():
			pass # Board rungs: prompt skip / refusal, cancel the staged action
		elif not GamepadHelper.is_using_gamepad():
			# Controller has no path to the leave dialog (it can't be pad-navigated);
			# pad users leave via the on-screen Main Menu button instead.
			_leave_dialog.popup_centered()
		get_viewport().set_input_as_handled()
		return

	# Handle arrange card drag via _input (reparenting breaks gui_input mouse grab)
	if deck_arrange_overlay.handle_drag_input(event):
		get_viewport().set_input_as_handled()
		return

	# Battle-card placement: hit-tested before GUI picking (a card on the
	# slot would otherwise take the click).
	if input_router.pointer_pressed(event):
		get_viewport().set_input_as_handled()


# --- Mobile shims: logic lives on MobileLayout ---

func _apply_mobile_layout() -> void:
	_mobile._apply_mobile_layout()


func _notify_mobile_log_chat() -> void:
	_mobile._notify_mobile_log_chat()


func _update_mobile_chat_bar() -> void:
	_mobile._update_mobile_chat_bar()


func _close_mobile_chat_bar() -> void:
	_mobile._close_mobile_chat_bar()


func _collapse_fab_instant() -> void:
	_mobile._collapse_fab_instant()


func _sync_mobile_cp_tray(labels: Dictionary = {}) -> void:
	_mobile._sync_mobile_cp_tray(labels)


## The board element under the controller cursor, or null while the pad is
## not driving the board (the lesson layer's pad-A pulse check,
## hunterdurbin/godzilla-sim-issue-tracker#190).
func pad_cursor_control() -> Control:
	return _nav.cursor_control() if _nav else null


## True while a board overlay (zoom, a viewer, a gallery prompt) has the
## input (GamepadBoardNav.OVERLAY_PROPS).
func any_overlay_open() -> bool:
	return _nav != null and _nav.any_overlay_open()


## Re-derive what the board offers — action-button enables, the selectable
## hand cards, zone and strategy highlights, the open prompt's picks, the
## step confirmation — from the current state and `input_router.policy`
## (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#184). Installing a
## policy calls it; a lesson calls it when its step changes. Nothing runs.
func refresh_actions() -> void:
	if _selection == null:
		return # Before _ready
	_selection.refresh_offers()
	if _awaiting_confirmation:
		_apply_confirmation_offer()


# --- Selection shims: logic lives on SelectionController ---

func _cancel_selection() -> void:
	_selection._cancel_selection()


func _update_action_buttons(valid_actions: Array) -> void:
	_selection._update_action_buttons(valid_actions)


func _disable_all_buttons() -> void:
	_selection._disable_all_buttons()


func _get_active_player_board() -> Control:
	return _selection._get_active_player_board()


func _clear_card_highlight() -> void:
	_selection._clear_card_highlight()


# --- UI helpers ---

func _sync_boards() -> void:
	# Each seat's board, but the one whose hand an open ask holds (a hand
	# discard): syncing it would rebuild the hand under the picks.
	var held: int = asks.view.hand_pid if asks.view.holds_hand else -1
	# The counter labels/badges, computed once per sync (the mobile tray reuses them).
	var labels: Dictionary = {}
	if turn_manager and turn_manager.game_state:
		var state := turn_manager.game_state
		var eh := turn_manager.effect_handler
		labels = _session.compute_counter_label_mods()
		for seat in range(mini(player_boards.size(), state.players.size())):
			if seat == held:
				continue
			var player: PlayerState = state.players[seat]
			player_boards[seat].sync_to_state(player, _seat_label(labels, "cp", seat, 0),
					_seat_label(labels, "threat", seat, 0), _seat_label(labels, "zone_cp", seat, []),
					_seat_label(labels, "strategy_cp", seat, []),
					eh.queries.get_zone_rank_modifiers(seat) if eh else [],
					_seat_label(labels, "monster_cp", seat, 0),
					_session.compute_hand_rank_mods(player) if eh else [],
					_session.compute_hand_power_mods(player) if eh else [], _host_badge_marks(seat))
	elif not _client_players.is_empty():
		for seat in range(mini(player_boards.size(), _client_players.size())):
			if seat == held:
				continue
			player_boards[seat].sync_to_state(_client_players[seat], _client_cp_modifiers[seat], _client_threat_modifiers[seat], _client_zone_cp_mods[seat], _client_strategy_cp_mods[seat], _client_zone_rank_mods[seat], _client_monster_cp_mods[seat], _client_hand_rank_mods[seat], _client_hand_power_mods[seat], _client_badge_marks(seat))
	if _is_mobile_layout:
		_sync_mobile_cp_tray(labels)
	call_deferred("_position_hands")


## `seat`'s entry of a counter-label list from
## GameSession.compute_counter_label_mods, or `fallback` past its end.
## Silent on purpose until hunterdurbin/godzilla-sim-issue-tracker#233 (the
## All Together counter HUD): ModifierBreakdown.counter_labels is
## Head-to-head only, so seats past 1 show no counter labels or badges.
static func _seat_label(labels: Dictionary, key: String, seat: int, fallback: Variant) -> Variant:
	var per_seat: Array = labels.get(key, [])
	return per_seat[seat] if seat < per_seat.size() else fallback


## Badge marks for PlayerBoard.sync_to_state: resolved variable printed bases
## ("counter power / threat level X") for the plain-value badges, the
## zones whose card does not engage (5.16.1, the greyed CP) and the battle
## cards' "add … to your total" bonuses (EBP05-022). Host reads the
## effect handler directly; clients derive the same values from the
## breakdowns already packed into the state broadcast (no extra sync fields).
## Both read the board's views (ModifierBreakdown.in_cp_view /
## in_threat_view), like the modifiers they are paired with.
func _host_badge_marks(pid: int) -> Dictionary:
	var eh := turn_manager.effect_handler
	if not eh:
		return {}
	var q: EffectQueries = eh.queries
	var zone_cp: Array = ModifierBreakdown.in_cp_view(q, pid, func() -> Array: return q.get_zone_cp_breakdown(pid))
	var threat: Array = ModifierBreakdown.in_threat_view(q, pid, func() -> Array: return q.get_threat_level_breakdown(pid))
	return {
		"zone_cp": ModifierBreakdown.variable_zone_bases(zone_cp),
		"threat": ModifierBreakdown.variable_base(threat, "threat_var_base"),
		"zone_no_engage": ModifierBreakdown.non_engaging_zones(zone_cp),
		"zone_total_cp": ModifierBreakdown.zone_amounts(ModifierBreakdown.zone_total_cp(q, pid)),
	}


func _client_badge_marks(pid: int) -> Dictionary:
	var breakdowns: Dictionary = _session.client_modifier_breakdowns
	var zone_cp: Array = breakdowns.get("zone_cp", [])
	var threat: Array = breakdowns.get("threat", [])
	var zone_total: Array = breakdowns.get("zone_total_cp", [])
	var own_zone_cp: Array = zone_cp[pid] if pid < zone_cp.size() else []
	return {
		"zone_cp": ModifierBreakdown.variable_zone_bases(own_zone_cp),
		"threat": ModifierBreakdown.variable_base(threat[pid] if pid < threat.size() else [], "threat_var_base"),
		"zone_no_engage": ModifierBreakdown.non_engaging_zones(own_zone_cp),
		"zone_total_cp": ModifierBreakdown.zone_amounts(zone_total[pid] if pid < zone_total.size() else []),
	}


func _update_hand_visibility(_active_player_id: int) -> void:
	_layout._update_hand_visibility(_active_player_id)


func _temporarily_collapse_hand() -> void:
	_layout._temporarily_collapse_hand()


func _restore_expanded_hand() -> void:
	_layout._restore_expanded_hand()


func _temporarily_collapse_opponent_hand() -> void:
	_layout._temporarily_collapse_opponent_hand()


func _restore_expanded_opponent_hand() -> void:
	_layout._restore_expanded_opponent_hand()


func _on_overlay_view_board(overlay: Control) -> void:
	# One minimized overlay at a time: re-show any previously stashed one.
	if _view_board_source_overlay and _view_board_source_overlay != overlay:
		_restore_minimized_overlay()
	_view_board_source_overlay = overlay
	var info: Dictionary = overlay.get_minimize_info() if overlay.has_method("get_minimize_info") else {}
	var title: String = str(info.get("title", ""))
	if title.is_empty():
		title = tr("STR_GB_SHOW_CARDS")
	_minimize_chip.show_chip(title, int(info.get("count", 0)), _is_mobile_layout)
	# If the overlay becomes visible by ANY path (chip restore, reconnect
	# re-prompt, a second reveal reusing the same overlay), clear the chip.
	if not overlay.visibility_changed.is_connected(_on_minimized_overlay_visibility_changed):
		overlay.visibility_changed.connect(_on_minimized_overlay_visibility_changed)


## Minimize the open answer prompt — a gallery the engine waits on for a
## game-action answer (rank-up pick, deck search, deck arrange, card
## select; a reveal is looking, not one) — to the minimize chip, as its View
## Board does. A lesson parks a prompt that opens on an explain step until
## the action step that answers it (LessonLayer). True when one was parked.
func park_answer_prompt() -> bool:
	var prompt: Control = null
	if monster_deck_view_overlay.visible and monster_deck_view_overlay.rankup_selecting:
		prompt = monster_deck_view_overlay
	for overlay: Control in [deck_search_overlay, deck_arrange_overlay, card_pool_select_overlay]:
		if prompt == null and overlay.visible:
			prompt = overlay
	if prompt == null:
		return false
	prompt.visible = false
	_on_overlay_view_board(prompt)
	return true


## Show the prompt the minimize chip holds again (a parked or minimized one).
func unpark_answer_prompt() -> void:
	_restore_minimized_overlay()


func _on_minimize_chip_pressed() -> void:
	_restore_minimized_overlay()


func _restore_minimized_overlay() -> void:
	var overlay := _view_board_source_overlay
	_clear_minimize_chip()
	if overlay and is_instance_valid(overlay):
		overlay.visible = true


func _on_minimized_overlay_visibility_changed() -> void:
	if _view_board_source_overlay and _view_board_source_overlay.visible:
		_clear_minimize_chip()


func _clear_minimize_chip() -> void:
	if _minimize_chip:
		_minimize_chip.hide_chip()
	if _view_board_source_overlay and is_instance_valid(_view_board_source_overlay) \
			and _view_board_source_overlay.visibility_changed.is_connected(_on_minimized_overlay_visibility_changed):
		_view_board_source_overlay.visibility_changed.disconnect(_on_minimized_overlay_visibility_changed)
	_view_board_source_overlay = null


# --- Deck arrange overlay UI ---

# --- Card select overlay UI ---

# --- Hand discard selection UI ---


# --- Hand card selection UI (single-select for effects) ---


# --- Zone target selection UI ---


# --- Strategy target selection UI ---


# --- Standby ability order choice UI ---


func _on_effect_zone_highlighted(pid: int, zone_index: int) -> void:
	_fx_highlight._on_effect_zone_highlighted(pid, zone_index)


func _on_effect_zone_unhighlighted(pid: int, zone_index: int) -> void:
	_fx_highlight._on_effect_zone_unhighlighted(pid, zone_index)


func _apply_zone_highlight(pid: int, zone_index: int, highlighted: bool) -> void:
	_fx_highlight._apply_zone_highlight(pid, zone_index, highlighted)


func _on_effect_card_highlighted(pid: int, card_id: String) -> void:
	_fx_highlight._on_effect_card_highlighted(pid, card_id)


func _on_effect_card_unhighlighted(pid: int, card_id: String) -> void:
	_fx_highlight._on_effect_card_unhighlighted(pid, card_id)


func _apply_card_highlight(pid: int, card_id: String, highlighted: bool) -> void:
	_fx_highlight._apply_card_highlight(pid, card_id, highlighted)


func _update_tracker_collapse() -> void:
	_tracker.set_collapsed(asks.view.collapses_tracker or _effect_stack.has_rows())


func set_log_prompt_dim(active: bool) -> void:
	_log_chat.set_prompt_dim(active)


# --- Attention highlight (hovered effect-prompt / stack row) ---

func set_card_attention(loc: Dictionary, on: bool) -> void:
	_fx_highlight.set_card_attention(loc, on)


func _clear_card_attention() -> void:
	_fx_highlight._clear_card_attention()


func _resolve_attention_card(loc: Dictionary) -> Control:
	return _fx_highlight._resolve_attention_card(loc)


func _on_discard_clicked(pid: int) -> void:
	if board_editor_overlay.intercept_board_click("discard", pid, -1):
		return
	var player := _get_player_state(pid)
	var cards: Array[Dictionary] = player.discard_pile.duplicate(true)
	cards.reverse()
	var pname := GameLog.player_name(pid)
	discard_view_overlay.show_cards(cards, tr("STR_GB_DISCARD_TITLE_FMT") % [pname, cards.size()])


# --- Monster deck view UI ---

func _on_monster_deck_clicked(pid: int) -> void:
	if board_editor_overlay.intercept_board_click("monster_deck", pid, -1):
		return
	# Only allow viewing your own monster deck
	if is_multiplayer_game and pid != local_player_id:
		return
	var player := _get_player_state(pid)
	var cards: Array[Dictionary] = player.monster_deck.duplicate(true)
	monster_deck_view_overlay.show_cards(cards, tr("STR_GB_MONSTER_DECK_TITLE_FMT") % cards.size())


# --- Monster rank-up selection UI ---

func _play_action_required_if_not_turn_player(player_id: int) -> void:
	if turn_manager and player_id != turn_manager.game_state.current_player_id:
		SfxManager.play("action_required")


## Hide the active-ability banner and drop any stale remote-banner data
## (game end and rematch cleanup — a mid-effect banner must not persist).
func hide_ability_banner() -> void:
	_router.set_remote_banner("", "")
	_ability_banner.hide_banner()


## Router handler for monster rank-up: board-side button state wraps the
## viewer's mandatory selection mode.
func _show_monster_rankup(monsters: Array, valid_indices: Array[int], prompt: String, resolve_cb: Callable) -> void:
	_play_action_required_if_not_turn_player(local_player_id)
	_disable_all_buttons()
	monster_deck_view_overlay.show_rankup(monsters, valid_indices, prompt,
		func(index: int, close: Callable) -> bool:
			return resolve_cb.call(index, func() -> void:
				btn_confirm.disabled = true
				close.call()))


# --- Zone stack view UI ---

func _stack_view_header(single_key: String, under_key: String, n: int, total: int) -> String:
	## Build a stack view title. When the stack has cards under the top card,
	## use the "{U} Under" variant so the top-vs-under split is explicit.
	if total > 1:
		return tr(under_key) \
			.replace("{N}", str(n)) \
			.replace("{C}", str(total)) \
			.replace("{U}", str(total - 1))
	return tr(single_key).replace("{N}", str(n)).replace("{C}", str(total))


func _on_zone_slot_clicked(zone_num: int, pid: int) -> void:
	if board_editor_overlay.intercept_board_click("zone", pid, zone_num - 1):
		return
	if waiting_for_card_select or waiting_for_zone_select or asks.view.takes_zone_slots:
		input_router.zone_slot_clicked(pid, zone_num - 1)
		return
	var player := _get_player_state(pid)
	var zone_idx: int = zone_num - 1
	if zone_idx < 0 or zone_idx >= 8:
		return
	var stack: Array = player.get_zone_stack(zone_idx)
	# Include the monster card if this is the monster's zone
	var has_monster: bool = not player.current_monster.is_empty() and (player.monster_zone - 1) == zone_idx
	if stack.is_empty() and not has_monster:
		return
	var cards: Array[Dictionary] = []
	if has_monster:
		cards.append(player.current_monster)
		for m in player.monster_stack:
			cards.append(m)
	for card_data in stack:
		cards.append(card_data)
	zone_stack_view_overlay.show_cards(cards, _stack_view_header(
		"STR_GB_ZONE_HEADER_FMT", "STR_GB_ZONE_HEADER_UNDER_FMT", zone_num, cards.size()))


# --- Card zoom (right-click) UI ---

func _on_zone_slot_right_clicked(zone_num: int, pid: int) -> void:
	var player := _get_player_state(pid)
	var zone_idx: int = zone_num - 1
	if zone_idx < 0 or zone_idx >= 8:
		return
	# Show the monster card if this is the monster's zone, otherwise the top battle card
	var card_data: Dictionary = {}
	var zoom_ctx: Dictionary = {}
	if not player.current_monster.is_empty() and (player.monster_zone - 1) == zone_idx:
		card_data = player.current_monster
		zoom_ctx = {"player_id": pid, "location": "monster"}
	elif player.zone_has_cards(zone_idx):
		card_data = player.get_zone_top_card(zone_idx)
		zoom_ctx = {"player_id": pid, "location": "zone", "index": zone_idx}
	if card_data.is_empty():
		return
	_show_card_zoom(card_data, 0, zoom_ctx)


func _on_strategy_slot_right_clicked(strategy_idx: int, pid: int) -> void:
	var player := _get_player_state(pid)
	if strategy_idx < 0 or strategy_idx >= player.strategy_zones.size():
		return
	var card_data: Dictionary = player.strategy_zones[strategy_idx]
	if card_data.is_empty():
		return
	_show_card_zoom(card_data, 0, {"player_id": pid, "location": "strategy", "index": strategy_idx})


func _on_strategy_slot_clicked(strategy_idx: int, pid: int) -> void:
	if board_editor_overlay.intercept_board_click("strategy", pid, strategy_idx):
		return
	if waiting_for_card_select or waiting_for_zone_select or asks.view.takes_strategy_slots:
		input_router.strategy_slot_clicked(pid, strategy_idx)
		return
	var player := _get_player_state(pid)
	if strategy_idx < 0 or strategy_idx >= player.strategy_zones.size():
		return
	var card_data: Dictionary = player.strategy_zones[strategy_idx]
	if card_data.is_empty():
		return
	var stack: Array = []
	if strategy_idx < player.strategy_zone_stacks.size():
		stack = player.strategy_zone_stacks[strategy_idx]
	var cards: Array[Dictionary] = [card_data]
	for c in stack:
		cards.append(c)
	# Battle-card stacks placed under it (EBP05-058), each top first.
	for held: Array in player.get_stacks_under_strategy(str(card_data.get("id", ""))):
		for c: Dictionary in held:
			cards.append(c)
	zone_stack_view_overlay.show_cards(cards, _stack_view_header(
		"STR_GB_STRATEGY_HEADER_FMT", "STR_GB_STRATEGY_HEADER_UNDER_FMT", strategy_idx + 1, cards.size()))


func _on_card_long_press_zoom(card: Control) -> void:
	_zoom_ctl._on_card_long_press_zoom(card)


func _on_hand_card_right_clicked(card: Control, hand_player_id: int) -> void:
	_zoom_ctl._on_hand_card_right_clicked(card, hand_player_id)


func _show_card_zoom(card_data: Dictionary, play_cost_modifier: int = 0, zoom_ctx: Dictionary = {}, power_preview: int = 0) -> void:
	_zoom_ctl._show_card_zoom(card_data, play_cost_modifier, zoom_ctx, power_preview)


func _zoom_player_state(pid: int) -> PlayerState:
	return _zoom_ctl._zoom_player_state(pid)


func _hand_zoom_ctx(card_data: Dictionary, hand_player_id: int) -> Dictionary:
	return _zoom_ctl._hand_zoom_ctx(card_data, hand_player_id)


func _infer_zoom_ctx(card_data: Dictionary) -> Dictionary:
	return _zoom_ctl._infer_zoom_ctx(card_data)


func _zoom_to_source(template_id: String) -> void:
	_zoom_ctl._zoom_to_source(template_id)


func _zoom_entries_for(zoom_ctx: Dictionary) -> Array:
	return _zoom_ctl._zoom_entries_for(zoom_ctx)


func _front_load_variable_base(out: Array) -> void:
	_zoom_ctl._front_load_variable_base(out)


func _on_card_zoom_hidden() -> void:
	_zoom_ctl._on_card_zoom_hidden()


func _show_card_preview(data: Dictionary, play_cost_modifier: int = 0, power_preview: int = 0) -> void:
	_zoom_ctl._show_card_preview(data, play_cost_modifier, power_preview)


func _show_normal_preview() -> void:
	_zoom_ctl._show_normal_preview()


func _show_strategy_preview() -> void:
	_zoom_ctl._show_strategy_preview()


func _hide_card_preview() -> void:
	_zoom_ctl._hide_card_preview()


func _on_log_card_hovered(card_id: String) -> void:
	var data: Dictionary = CardData.get_card_by_id(card_id)
	if not data.is_empty():
		_show_card_preview(data)


func _on_log_card_unhovered() -> void:
	_hide_card_preview()


func _on_log_link_clicked(m: String) -> void:
	if m.begins_with("reshuffle:"):
		_hide_card_preview()
		_show_reshuffle_snapshot(m.substr("reshuffle:".length()))


func _show_reshuffle_snapshot(ids_csv: String) -> void:
	## Reuse the discard-view overlay to show a read-only snapshot of the cards that
	## were shuffled from the discard pile back into the deck. ids_csv is the
	## comma-joined base card ids encoded in the log line's meta.
	var cards: Array[Dictionary] = []
	for id in ids_csv.split(",", false):
		var data: Dictionary = CardData.get_card_by_id(id)
		if not data.is_empty():
			cards.append(data.duplicate(true))
	discard_view_overlay.show_cards(cards, tr("STR_GB_RESHUFFLE_SNAPSHOT_TITLE_FMT") % cards.size())


func _set_mouse_filter_ignore_recursive(node: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		if child is Control:
			_set_mouse_filter_ignore_recursive(child)


# --- Card grid helpers ---

func _set_gallery_hover(card: Control) -> void:
	card.hover_scale = 1.05
	card.hover_lift = 0.0
	card.gui_input.connect(_on_gallery_card_input.bind(card))


func _on_gallery_card_input(event: InputEvent, card: Control) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if "card_data" in card and not card.card_data.is_empty():
			_show_card_zoom(card.card_data)
	elif event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
		# Only treat as double-click if the same card instance was clicked both times.
		# _last_clicked_card is a static var set in card._gui_input (which runs AFTER
		# this signal handler), so it holds the card from the PREVIOUS click.
		var last_card = card._last_clicked_card
		if is_instance_valid(last_card) and last_card == card:
			if "card_data" in card and not card.card_data.is_empty():
				_show_card_zoom(card.card_data)


func _get_card_template_id(card_data: Dictionary) -> String:
	## Extract the template card number from an instance ID.
	## Instance IDs: "EBP01-001_1_0" -> "EBP01-001", Monster IDs: "EBP01-001" -> "EBP01-001"
	var id: String = card_data.get("id", "")
	var parts := id.split("_")
	return parts[0] if not parts.is_empty() else id


func _group_cards(cards: Array[Dictionary], matching_ids: Dictionary = {}) -> Array[Dictionary]:
	## Group cards by template ID. Returns Array of {card_data, count, has_match}.
	var groups: Dictionary = {} # template_id -> {card_data, count, has_match}
	var order: Array[String] = [] # Preserve first-seen order
	for card_data in cards:
		var tid := _get_card_template_id(card_data)
		if groups.has(tid):
			groups[tid]["count"] += 1
			if matching_ids.has(card_data.get("id", "")):
				groups[tid]["has_match"] = true
		else:
			groups[tid] = {
				"card_data": card_data,
				"count": 1,
				"has_match": matching_ids.has(card_data.get("id", "")),
			}
			order.append(tid)

	var result: Array[Dictionary] = []
	for tid in order:
		result.append(groups[tid])
	return result


func _add_count_badge(card: Control, count: int) -> void:
	if count <= 1:
		return
	var badge := Label.new()
	badge.text = "x%d" % count
	badge.add_theme_font_size_override("font_size", 16)
	badge.add_theme_color_override("font_color", Color.YELLOW)
	badge.add_theme_color_override("font_outline_color", Color.BLACK)
	badge.add_theme_constant_override("outline_size", 4)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.offset_left = -40
	badge.offset_right = -4
	badge.offset_top = 10
	card.add_child(badge)


func _clear_grid(grid: GridContainer, click_handler: Callable) -> void:
	for child in grid.get_children():
		if "card_clicked" in child and child.card_clicked.is_connected(click_handler):
			child.card_clicked.disconnect(click_handler)
		child.queue_free()


# --- Multiplayer: State broadcast (host -> client) ---

## Sync shims — state broadcast machinery lives on MultiplayerSync.
## Kept under the old names because dozens of handlers call them (and
## _on_state_changed connects per-PlayerState signals to this path).
func _broadcast_state() -> void:
	_sync.broadcast_state()


func _flush_broadcast() -> void:
	_sync.flush_broadcast()


# --- Hooks called by MultiplayerSync while applying received state ---

## Apply monster color gradients from the client-side state cache (first
## state receive on the client).
func _apply_client_monster_gradients() -> void:
	for i in range(2):
		var board := board_for(i)
		if not _client_players[i].current_monster.is_empty():
			board.apply_monster_gradient(_client_players[i].current_monster)


## Sync player names from host (disambiguate from client's perspective).
func _apply_remote_player_names(host_names: Array[String]) -> void:
	GameLog.player_names = GameLog.disambiguate(host_names, local_player_id)
	for i in range(2):
		if i < _turn_tracker_headers.size():
			_turn_tracker_headers[i].text = GameLog.player_name(i)


## Host -> Client: valid actions and playable data (decoded by MultiplayerSync;
## `playable.valid_actions` feeds the _on_cancel_pressed path).
func _receive_action_context(actions: Array[int], playable: Dictionary) -> void:
	_action_pending = false
	# Close any stale hand discard (an ask holding the hand) / selection state
	# before enabling action buttons
	if asks.view.holds_hand:
		asks.close()
	_clear_card_highlight()
	_cancel_selection()

	_client_playable = playable
	_update_action_buttons(actions)


# --- Client prompt display (called by GameBoardClientPort; MultiplayerSync
# has already decoded the wire arguments and dropped them on the host) ---

func _show_remote_deck_search(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool) -> void:
	_router.show_deck_search(matching, all_cards, prompt, allow_skip)


func _show_remote_deck_arrange(cards: Array[Dictionary], prompt: String) -> void:
	_router.show_deck_arrange(cards, prompt)


func _show_remote_card_select(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> void:
	_router.show_card_select(matching, all_cards, prompt, min_count, max_count)


## The hand card prompt on a client (the RPC): its own off-turn cue, then
## the ask.
func _show_remote_hand_card_selection(valid_indices: Array[int], prompt: String, allow_skip: bool, source_id: String) -> void:
	_play_action_required_if_off_turn()
	_open_hand_card_selection(local_player_id, valid_indices, prompt, allow_skip, source_id)


## The hand card prompt on a host / solo board (EffectUIRouter's handler for
## a local seat): the host's cue for a prompt off `seat`'s turn, then the ask.
func _show_local_hand_card_selection(seat: int, valid_indices: Array, prompt: String, allow_skip: bool,
		source_id: String) -> void:
	_play_action_required_if_not_turn_player(seat)
	_open_hand_card_selection(seat, valid_indices, prompt, allow_skip, source_id)


## Opens the hand card prompt for `seat`; the cue is its caller's
## (`_show_local_hand_card_selection` on a host, `_show_remote_hand_card_selection`
## on a client).
func _open_hand_card_selection(seat: int, valid_indices: Array, prompt: String, allow_skip: bool,
		source_id: String) -> void:
	asks.open(HandCardAsk.new(seat, valid_indices, prompt, allow_skip, source_id))


## Draw / next-turn step: answered at once when the player auto-skips it.
func _show_remote_confirmation(prompt: String, setting: String) -> void:
	if _player_settings[local_player_id].get(setting, false) \
			and input_router.allows(BoardIntent.confirm_step(local_player_id, BoardIntent.PROBE)):
		input_router.submit(BoardIntent.confirm_step(local_player_id, &"auto_skip"))
		return
	_show_confirmation(prompt, local_player_id)


## The hand discard prompt on a client (the RPC): its own off-turn cue,
## then the ask.
func _show_remote_hand_discard(count: int, source_id: String) -> void:
	_play_action_required_if_off_turn()
	_open_hand_discard(local_player_id, count, source_id)


## The hand discard prompt on a host / solo board (EffectUIRouter's handler
## for a local seat): the host's cue for a prompt off `seat`'s turn, then the
## ask.
func _show_local_hand_discard(seat: int, count: int, source_id: String) -> void:
	_play_action_required_if_not_turn_player(seat)
	_open_hand_discard(seat, count, source_id)


## Opens the hand discard prompt for `seat`; the cue is its caller's
## (`_show_local_hand_discard` on a host, `_show_remote_hand_discard` on a
## client).
func _open_hand_discard(seat: int, count: int, source_id: String) -> void:
	asks.open(HandDiscardAsk.new(seat, count, source_id))


func _show_remote_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, card_id: String, source_id: String) -> void:
	_open_zone_target(local_player_id, target_player_id, valid_zones, prompt, allow_skip, card_id, source_id)


## Re-announces the open ask to the controller cursor
## (`selection_context_changed`, which lands it on the prompt's first
## element) — except a redraw that leaves the cursor where it is
## (`AskView.keeps_cursor_from`: a zones target toggle, a choice re-deriving
## its offers). The turn tracker collapses while the ask asks it to
## (`AskView.collapses_tracker`: a choice).
func _on_ask_view_changed(view: AskView) -> void:
	var last := _announced_view
	_announced_view = view
	_update_tracker_collapse()
	if view.keeps_cursor_from(last):
		return
	_selection.announce_prompt(String(view.kind), view.offered, view.board_pid, view.hand_pid)


## Opens the zone target prompt for `seat` (EffectUIRouter's handler on a
## host / solo board; the RPC on a client). A card the opponent choice just
## answered on (OpponentChoiceAsk) answers it too, as a press on it would:
## taken before `open`, which forgets it, and pressed deferred, out of the
## engine's resolve call.
func _open_zone_target(seat: int, target_player_id: int, valid_zones: Array, prompt: String,
		allow_skip: bool, card_id: String, source_id: String) -> void:
	var valid: Array[int] = []
	valid.assign(valid_zones)
	var pre_pick := OpponentChoiceAsk.pre_pick_zone(asks.take_handed(), target_player_id, valid)
	asks.open(ZoneTargetAsk.new(seat, target_player_id, valid, prompt, allow_skip, card_id, source_id))
	if pre_pick >= 0:
		input_router.ask_gesture.call_deferred(BoardGesture.zone(target_player_id, pre_pick, &"zone_slot"))


func _show_remote_zones_target(target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, source_id: String, constraints: Dictionary) -> void:
	_play_action_required_if_off_turn()
	_open_zones_target(local_player_id, target_player_id, valid_zones, count, up_to, prompt, source_id, constraints)


## Opens the multi-zone target prompt for `seat` (EffectUIRouter's handler
## on a host / solo board; the RPC on a client, after its off-turn cue).
func _open_zones_target(seat: int, target_player_id: int, valid_zones: Array, count: int, up_to: bool,
		prompt: String, source_id: String, constraints: Dictionary) -> void:
	asks.open(ZonesTargetAsk.new(seat, target_player_id, valid_zones, count, up_to, prompt, source_id, constraints))


func _show_remote_strategy_target(target_player_id: int, valid_indices: Array[int], prompt: String, source_id: String) -> void:
	_open_strategy_target(local_player_id, target_player_id, valid_indices, prompt, source_id)


## Opens the strategy target prompt for `seat` (EffectUIRouter's handler on a
## host / solo board; the RPC on a client).
func _open_strategy_target(seat: int, target_player_id: int, valid_indices: Array, prompt: String,
		source_id: String) -> void:
	asks.open(StrategyTargetAsk.new(seat, target_player_id, valid_indices, prompt, source_id))


func _show_remote_choice(options: Array[String], prompt: String, card_ids: Array[String], source_refs: Array[Dictionary]) -> void:
	_open_choice(local_player_id, options, prompt, card_ids, source_refs)


## Opens the choice prompt for `seat` (EffectUIRouter's handler on a host /
## solo board; the RPC on a client): `card_ids` / `source_refs` are each
## option's card and board location. No off-turn cue, on either.
func _open_choice(seat: int, options: Array, prompt: String, card_ids: Array, source_refs: Array) -> void:
	asks.open(ChoiceAsk.new(seat, options, prompt, card_ids, source_refs))


func _show_remote_monster_rankup(monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> void:
	_play_action_required_if_off_turn()
	_router.show_monster_rankup(monsters, valid_indices, prompt)


## Display-only: the host already resolved the effect; dismissing only hides
## the local overlay. Routed through the router so the ability banner shows
## above it.
func _show_remote_cards_revealed(cards: Array[Dictionary], title: String) -> void:
	_router.show_cards_revealed(cards, title)


func _show_remote_effect_stack(rows: Array[Dictionary]) -> void:
	if _effect_stack:
		_effect_stack.show_stack(rows)


## A prompt that lands during the opponent's turn gets an audible cue.
func _play_action_required_if_off_turn() -> void:
	if _client_current_player_id != local_player_id:
		SfxManager.play("action_required")


## Host UI refresh after a remote player's name landed in game_state
## (GameBoardHostPort.player_names_changed).
func _on_player_names_updated() -> void:
	GameLog.player_names = GameLog.disambiguate(turn_manager.game_state.player_names, local_player_id)
	# Update host UI (disambiguation may affect both labels)
	for i in range(2):
		if i < _turn_tracker_headers.size():
			_turn_tracker_headers[i].text = GameLog.player_name(i)


# --- Multiplayer: State deserialization (client) ---

# --- Stats upload ---

func _upload_stats(winner_id: int, reason: String, is_disconnect: bool) -> void:
	_end_game.upload_stats(winner_id, reason, is_disconnect)


# --- Multiplayer: Disconnect handling ---

# --- Play vs Bot While Waiting (lobby-bot mode) ---

func _setup_lobby_bot_ui() -> void:
	_lobby_bot._setup_lobby_bot_ui()


func _disconnect_lobby_bot_signals() -> void:
	_lobby_bot._disconnect_lobby_bot_signals()


func _on_lobby_opponent_disconnected(_peer_id: int) -> void:
	_lobby_bot._on_lobby_opponent_disconnected(_peer_id)


func _process_lobby_banner_tick() -> void:
	_lobby_bot._process_lobby_banner_tick()


func _update_lobby_banner_label() -> void:
	_lobby_bot._update_lobby_banner_label()


func _on_lobby_banner_return_pressed() -> void:
	_lobby_bot._on_lobby_banner_return_pressed()


func _on_lobby_opponent_connected(_peer_id: int) -> void:
	_lobby_bot._on_lobby_opponent_connected(_peer_id)


func _show_opponent_found_dialog() -> void:
	_lobby_bot._show_opponent_found_dialog()


func _on_opponent_found_timer_tick() -> void:
	_lobby_bot._on_opponent_found_timer_tick()


func _update_opponent_found_countdown() -> void:
	_lobby_bot._update_opponent_found_countdown()


func _on_opponent_found_start() -> void:
	_lobby_bot._on_opponent_found_start()


func _on_opponent_found_custom_action(action: StringName) -> void:
	_lobby_bot._on_opponent_found_custom_action(action)


func _cleanup_opponent_found_dialog() -> void:
	_lobby_bot._cleanup_opponent_found_dialog()


func _setup_pending_indicator() -> void:
	_pending_indicator = Panel.new()
	_pending_indicator.name = "PendingIndicator"
	_pending_indicator.mouse_filter = Control.MOUSE_FILTER_STOP
	_pending_indicator.visible = false

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.03, 0.02, 0.85)
	bg.set_corner_radius_all(4)
	_pending_indicator.add_theme_stylebox_override("panel", bg)

	_pending_indicator_label = Label.new()
	_pending_indicator_label.anchor_right = 1.0
	_pending_indicator_label.anchor_bottom = 1.0
	_pending_indicator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pending_indicator_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pending_indicator_label.text = tr("STR_GB_ACTION_SENDING")
	_pending_indicator_label.add_theme_font_size_override("font_size", 16)
	_pending_indicator_label.add_theme_color_override("font_color", Color(0.9, 0.6, 0.3, 1))
	_pending_indicator.add_child(_pending_indicator_label)

	# Sibling overlay, not a VBox child: adding it inside ActionPanel would give
	# it its own layout row and bounce the button rows every time it toggles.
	add_child(_pending_indicator)


func _process_pending_indicator() -> void:
	if not _pending_indicator:
		return
	# Show only when the dedicated server looks unresponsive: we submitted an
	# action and NOTHING (state, prompts, even keepalives) has arrived since.
	# Any inbound packet bumps last_received_ms and hides the indicator.
	var stalled := false
	if _action_pending and action_panel.visible and NetworkManager.server_peer:
		var silent_ms := Time.get_ticks_msec() - _action_submitted_ms
		stalled = silent_ms >= PENDING_INDICATOR_STALL_MS \
			and NetworkManager.server_peer.last_received_ms < _action_submitted_ms
	_pending_indicator.visible = stalled
	if stalled:
		_pending_indicator.global_position = action_panel.global_position
		_pending_indicator.size = action_panel.size
