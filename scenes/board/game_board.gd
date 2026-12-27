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

const CardScript := preload("res://scenes/cards/card.gd")
## The moments of a hosted start that sound (play_start_sounds): the human
## here is offered the first-player choice, the first player is decided, a
## loaded save resumes.
enum StartMoment { CHOICE_OFFERED, DECIDED, RESUMED }
var card_scene: PackedScene = preload("res://scenes/cards/Card.tscn")

## Test/verify only: the match this board starts instead of
## SessionConfig.from_singletons() (set before the board enters the tree). No
## menu offers an All Together table until local setup
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 25, #234); the verify
## scenario driver seats one with it (`--seats=<n>`).
var session_config_override: SessionConfig = null

# In-flight action feedback (multiplayer client only)
var _pending_indicator: Panel = null
var _pending_indicator_label: Label = null
var _action_submitted_ms: int = 0
const PENDING_INDICATOR_STALL_MS: int = 3000  ## silence after a submit before we call the server unresponsive

## scripts/session/README.md, `game_session.gd` row.
@onready var session: GameSession = $GameSession
# _sync owns the @rpc contract at a stable NodePath
# (GameBoard/GameSession/MultiplayerSync) so RPCs route identically on host
# and client. Board-private: a module finds it with
# BoardModule.find_multiplayer_sync.
@onready var _sync: MultiplayerSync = $GameSession/MultiplayerSync
## scenes/board/modules/README.md, `log_chat.gd` row.
@onready var log_chat: LogChat = $LogChat
## scenes/board/modules/README.md, `turn_tracker.gd` row.
@onready var turn_tracker: TurnTrackerModule = $TurnTrackerModule
@onready var first_player: FirstPlayerUI = $FirstPlayerUI
## scenes/board/modules/README.md, `end_game_controller.gd` row.
@onready var end_game: EndGameController = $EndGameController
## scenes/board/modules/README.md, `reconnect_controller.gd` row.
@onready var reconnect: ReconnectController = $ReconnectController
@onready var effect_router: EffectUIRouter = $GameSession/EffectUIRouter
@onready var _ability_banner: ActiveAbilityBanner = $ActiveAbilityBanner
## scenes/board/modules/README.md, `hand_controller.gd` row.
@onready var hand: HandController = $HandController
## scenes/board/modules/README.md, `action_offers.gd` row.
@onready var action_offers: ActionOffers = $ActionOffers
## scenes/board/modules/README.md, `play_drag.gd` row.
@onready var play_drag: PlayDrag = $PlayDrag
## scenes/board/modules/README.md, `card_previews.gd` row.
@onready var card_previews: CardPreviews = $CardPreviews
## scenes/board/modules/README.md, `choice_panel.gd` row.
@onready var choice_panel: ChoicePanel = $ChoicePanel
## Public (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#184): the one
## place board input becomes a game action. A lesson installs its
## IntentPolicy here (`input_router.policy`) and listens to
## `input_router.intent_refused`.
@onready var input_router: BoardInputRouter = $BoardInputRouter
## The card-flight queue (ADR 0012): a person's action makes it catch up
## (BoardInputRouter, FlightQueue.catch_up), never waits for it.
@onready var flight_queue: FlightQueue = $FlightQueue
## scenes/board/modules/README.md, `mobile_layout.gd` row.
@onready var mobile: MobileLayout = $MobileLayout
## scenes/board/modules/README.md, `effect_stack_panel.gd` row.
@onready var effect_stack: EffectStackPanel = $EffectStackPanel
## scenes/board/modules/README.md, `system_menu_controller.gd` row.
@onready var system_menu: SystemMenuController = $SystemMenuController
## scenes/board/modules/README.md, `board_layout_controller.gd` row.
@onready var layout: BoardLayoutController = $BoardLayoutController
## The All Together table's opponent row (inactive at Head-to-head).
@onready var all_together_layout: AllTogetherLayout = $AllTogetherLayout
## The board's one open ask: the engine prompts
## (hunterdurbin/godzilla-sim-issue-tracker#259) and the play stages
## (hunterdurbin/godzilla-sim-issue-tracker#260). Read `asks.view` /
## `asks.is_open(kind)`.
@onready var asks: BoardAsks = $BoardAsks
## scenes/board/modules/README.md, `effect_highlight_controller.gd` row.
@onready var highlights: EffectHighlightController = $EffectHighlightController
## All the board's looking: zoom, previews, the grid viewers, the minimize
## chip (hunterdurbin/godzilla-sim-issue-tracker#279).
@onready var look: LookController = $LookController
## scenes/board/modules/README.md, `lobby_bot_controller.gd` row.
@onready var lobby_bot: LobbyBotController = $LobbyBotController
## scenes/board/modules/README.md, `gamepad_board_nav.gd` row.
@onready var nav: GamepadBoardNav = $GamepadBoardNav
## scenes/board/modules/README.md, `total_breakdown_badges.gd` row.
@onready var total_breakdown_badges: TotalBreakdownBadges = $TotalBreakdownBadges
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
@onready var deck_search_skip: Button = $DeckSearchOverlay/DeckSearchPanel/VBox/ButtonRow/SkipButton
@onready var deck_search_dont_evolve: Button = $DeckSearchOverlay/DeckSearchPanel/VBox/ButtonRow/DontEvolveButton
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


# State tracking
# What the board waits for the local player to answer — the play stages and
# the engine prompts — is BoardAsks' (`asks.view`).
## A draw / next-turn advance confirmation is shown (`show_advance_confirmation`;
## `close_advance_confirmation` takes it down). Read-only.
var awaiting_confirmation: bool:
	get: return _awaiting_confirmation
var _awaiting_confirmation: bool = false
## The ask view last seen (`_on_ask_view_changed`).
var _announced_view: AskView = null
## Seat answering the shown advance confirmation (BoardInputRouter's
## CONFIRM_ADVANCE), -1 with none shown. Read-only.
var confirmation_seat: int:
	get: return _confirmation_seat
var _confirmation_seat: int = -1
var _leave_dialog: ConfirmationDialog = null


## A game action left this screen and its answer has not come back
## (`before_action_sent` sets it; the next action offer, a rematch and
## `clear_action_pending` clear it): board input is blocked meanwhile.
## Read-only.
var action_pending: bool:
	get: return _action_pending
var _action_pending: bool = false

# Standby choice selection state (for choosing ability resolution order)

# Monster rank-up selection state


# Turn tracker transition queue (delays between phase changes)


## Shows or hides the action rows (and the mobile FAB). Hiding them means
## something holds the board (a choice, the first-player pick), so every
## action button locks too; the next offer enables them again.
func set_action_buttons_visible(vis: bool) -> void:
	action_panel.get_node("Row0").visible = vis
	action_panel.get_node("Row1").visible = vis
	action_panel.get_node("Row2").visible = vis
	if not vis:
		action_offers.disable_action_buttons()
	mobile.fab.set_shown(vis)


func _ready() -> void:
	# Free deck-builder texture cache to reclaim memory for gameplay
	CardScript.clear_texture_cache()

	# Which Table, how each seat is filled and whose side this screen shows
	# (SeatFillPolicy): bound once, before anything asks the view.
	session.bind_table(session_config_override)
	# Game actions and engine-choice answers leave through one port (ADR 0009):
	# a client sends them to the host, a host / solo board to its own engine.
	if session.table.has_remote_seats() and not NetworkManager.is_host():
		session.commands = RemoteMatchCommands.new(_sync)
	else:
		session.commands = LocalMatchCommands.new(session, first_player.chosen_here)
	# The local player reads "You" in the log; a hotseat game (both seats at
	# this screen) names both (hunterdurbin/godzilla-sim-issue-tracker#123 row 10).
	log_view.viewer_seat = GameLog.NO_VIEWER if session.table.plays_every_seat() else session.table.viewer()
	log_view.string_resolver = translated_text

	# Wire hand CardManagers to PlayerBoards; each board lays itself out for
	# the view's viewer (hunterdurbin/godzilla-sim-issue-tracker#286).
	for seat in range(player_boards.size()):
		player_boards[seat].hand_manager = player_hands[seat]
		player_boards[seat].viewer_seat = session.table.viewer()

	# Rearrange layout for client so local player sees their board at bottom
	layout.arrange_for_local_player()

	# Make turn tracker labels clickable to toggle auto settings
	turn_tracker.setup_settings_toggles()

	# MultiplayerSync decodes the RPCs this board receives and calls these
	# ports: the client-bound ones (prompts, state, lifecycle) and the
	# host-bound ones (the client's choices, concede, rematch, chat).
	_sync.client_board = GameBoardClientPort.new(self)
	_sync.host_board = GameBoardHostPort.new(self)

	# Effect prompt router: hooks + per-prompt handlers must be registered
	# BEFORE the session starts so the router binds them on session_started.
	effect_router.translate_prompt = translated_text
	effect_router.on_pre_remote_dispatch = _sync.flush_broadcast
	effect_router.on_view_board_request = look.minimize_prompt
	effect_router.card_zoom_request = look.show_card_zoom
	effect_router.ability_banner_show = _ability_banner.show_ability
	effect_router.ability_banner_hide = _ability_banner.hide_banner
	effect_router.answer_sink = input_router.submit
	_ability_banner.zoom_requested = look.show_card_zoom
	effect_router.register_handler("deck_search", deck_search_overlay.show_prompt)
	effect_router.register_handler("deck_arrange", deck_arrange_overlay.show_prompt)
	effect_router.register_handler("card_select", card_pool_select_overlay.show_prompt)
	effect_router.register_handler("monster_rankup", _show_monster_rankup)
	effect_router.register_handler("cards_revealed", zone_stack_view_overlay.show_revealed)
	# A gallery prompt the engine moved past without its answer hides
	# (hunterdurbin/godzilla-sim-issue-tracker#336).
	effect_router.register_closer("deck_search", _close_stale_gallery.bind(deck_search_overlay,
			deck_search_overlay.close_unanswered))
	effect_router.register_closer("deck_arrange", _close_stale_gallery.bind(deck_arrange_overlay,
			deck_arrange_overlay.close_unanswered))
	effect_router.register_closer("card_select", _close_stale_gallery.bind(card_pool_select_overlay,
			card_pool_select_overlay.close_unanswered))
	effect_router.register_closer("monster_rankup", _close_stale_gallery.bind(monster_deck_view_overlay,
			_close_stale_rankup))
	effect_router.register_closer("cards_revealed", _close_stale_gallery.bind(zone_stack_view_overlay,
			zone_stack_view_overlay.close_revealed_unanswered))
	# Board prompts served by BoardAsks: the router opens a local seat's
	# ask on them and RPCs a remote seat's (hunterdurbin/godzilla-sim-issue-tracker#259,
	# hunterdurbin/godzilla-sim-issue-tracker#278).
	effect_router.board_asks = asks

	if not session.table.has_remote_seats() or NetworkManager.is_host():
		# Host / solo: the host's match flow is MatchHost's (ADR 0014). It
		# seeds, builds and wires each match, routes each seat's events
		# (this screen's seats through GameBoardLocalSeats) and decides the
		# first player; the board redraws and keeps its own wiring
		# (_connect_match_signals, on every match the session builds).
		var host := session.host_match(GameBoardLocalSeats.new(self),
				func(_seat: int) -> bool: return false, # the claimant's opponent hosts: never
				stats_report_details)
		host.log_message.connect(log_chat.append_message)
		host.match_changed.connect(_on_match_changed)
		host.first_player_decided.connect(_on_first_player_decided)
		host.match_resumed.connect(_on_match_resumed)
		host.match_ended.connect(end_game.on_match_ended)
		host.rematch_asked.connect(end_game.on_rematch_asked)
		host.rematch_declined_by.connect(end_game.on_opponent_declined.unbind(1))
		host.rematch_deck_changed.connect(_on_rematch_deck_changed)
		host.rematch_agreed.connect(execute_rematch)
		session.session_started.connect(_connect_match_signals)
		# The Quiet-board gate every bot waits for before each answer
		# (hunterdurbin/godzilla-sim-issue-tracker#256): the card flights and
		# the turn toast; another one-off board effect with a duration
		# watches in here too. Handed over before prepare sets up the bots.
		var gate := PresentationGate.new()
		gate.watch(&"card_flights", flight_queue.busy_changed, flight_queue.is_busy())
		var toast: TurnToast = $TurnToast
		gate.watch(&"turn_toast", toast.showing_changed, toast.is_showing())
		session.presentation_gate = gate
		# A save to resume (Extras, the board editor, a lesson's snapshot).
		var loaded_save: Dictionary = GameSerializer.pending_load
		GameSerializer.pending_load = {}
		session.match_host.prepare(session_config_override, loaded_save)
		_on_hosted_match_prepared()
	else:
		# Client: a blank seat each until the host's first state broadcast
		session.client_match.seat_blanks(session.table.seat_count())
		GameLog.player_names[session.table.viewer()] = GameSettings.player_name
		# If this is a reconnect (is_in_game was set before scene load), the host
		# already sent state before this scene existed — request a fresh broadcast.
		if NetworkManager.is_in_game:
			_sync._rpc_request_resync.rpc_id(NetworkManager.host_peer_id)
			RpcLogger.log_send("send_player_name", GameSettings.player_name.length())
			_sync._rpc_send_player_name.rpc_id(NetworkManager.host_peer_id, GameSettings.player_name)

	# Connect buttons
	action_offers.setup()
	input_router.setup()
	# The open ask re-derives its own offers on `policy_changed` too (BoardAsks).
	input_router.policy_changed.connect(refresh_actions)
	# The controller cursor follows the open ask (mode = AskView.kind).
	asks.view_changed.connect(_on_ask_view_changed)
	session.match_reset.connect(_on_match_reset)

	# Listen for disconnects in multiplayer
	if session.table.has_remote_seats():
		NetworkManager.is_in_game = true
		reconnect.setup()

	# Looking: the minimize chip (restores a "View Board"-minimized prompt),
	# the zoom overlay's hooks, the hands' right-click zoom, the log's card
	# hover and reshuffle links.
	look.setup()
	hand.setup()
	opponent_hand_button_stack.visible = not session.table.has_remote_seats()

	# Lobby-bot mode: show waiting banner + listen for arriving opponent
	if session.table.is_lobby_bot():
		lobby_bot.setup()

	# Server-stall indicator (dedicated server only; relay/LAN games route
	# through a player-host and disconnects are covered by ReconnectController)
	if NetworkManager.mode == NetworkManager.Mode.ONLINE:
		_setup_pending_indicator()

	# The system buttons; Save Game (solo/bot only), or a lesson's menu
	system_menu.setup()

	end_game.setup_rematch_deck_select()
	end_game.end_shown.connect(_on_end_shown)

	# Every board's slot and pile clicks go to BoardInputRouter (`setup`).

	# Hide overlays and prompts
	end_game_panel.visible = false
	action_prompt_panel.visible = false

	# Above the hand fan and the flights (BoardZ)
	end_game_panel.z_index = BoardZ.END_GAME

	# Leave game confirmation dialog
	_leave_dialog = ConfirmationDialog.new()
	_leave_dialog.title = tr("STR_GB_EXIT_LESSON") if session.table.is_lesson() else tr("STR_GB_LEAVE_TITLE")
	# A lesson left partway starts again at step 1
	# (hunterdurbin/godzilla-sim-issue-tracker#152 row 23).
	_leave_dialog.dialog_text = tr("STR_GB_LEAVE_LESSON_PROMPT") if session.table.is_lesson() else tr("STR_GB_LEAVE_PROMPT")
	_leave_dialog.ok_button_text = tr("STR_GB_EXIT_LESSON") if session.table.is_lesson() else tr("STR_GB_LEAVE_OK")
	_leave_dialog.cancel_button_text = tr("STR_COMMON_CANCEL")
	_leave_dialog.confirmed.connect(system_menu.on_main_menu_pressed)
	add_child(_leave_dialog)
	GamepadHelper.register_modal(_leave_dialog)
	GamepadHelper.register_modal(end_game_panel, func() -> Control:
		return btn_rematch if btn_rematch.visible else btn_end_menu)

	# Card hover preview panel (right side of screen)
	look.build_preview_panel()

	# Position hands over hand spaces (deferred so layout is resolved)
	layout.position_hands.call_deferred()

	# Re-position hands whenever player boards resize (stretch ratio changes, etc.)
	for pboard in player_boards:
		pboard.resized.connect(func() -> void: layout.position_hands.call_deferred())

	# Apply mobile layout adjustments (deferred so containers are resolved);
	# All Together has none (row 22).
	if GameSettings.use_mobile_layout and not all_together_layout.active:
		mobile.is_mobile_layout = true
		mobile.apply_mobile_layout.call_deferred()
	else:
		layout.apply_desktop_hand_button_stacks()

	# Action buttons stay disabled until the engine first awaits an action
	# (GameBoardLocalSeats.prompt_action enables the valid ones), so nothing looks
	# pressable before then. The scene's buttons start enabled, and a board
	# loaded at the beginning of the main phase resolves its start-of-main
	# abilities first (e.g. Lesson 13's Evolution search). The mobile FAB
	# (deferred apply_mobile_layout) reparents these same buttons, so it
	# keeps their disabled state.
	action_offers.disable_action_buttons()
	# Begin the match once the board is laid out (host/solo only): MatchHost
	# resumes a loaded save or decides the first player (a choice offered
	# here comes through GameBoardLocalSeats).
	if session.turn_manager:
		session.match_host.begin.call_deferred()


## An All Together table (hunterdurbin/godzilla-sim-issue-tracker#231): a
## PlayerBoard and a hand for every seat past the scene's two, the opponents'
## row (AllTogetherLayout), each seat's auto settings and the N-seat turn
## tracker with its standings (TurnTrackerModule.build_table). Before the boards'
## and hands' signals are connected, which loop `player_boards` and
## `player_hands`.
func _build_all_together_seats(seats: int) -> void:
	if GameSettings.use_mobile_layout:
		push_warning("All Together has no mobile layout (hunterdurbin/godzilla-sim-issue-tracker#211 row 22): the desktop one shows.")
	all_together_layout.build(seats, session.table.viewer())
	turn_tracker.ensure_seat_settings(seats)
	turn_tracker.build_table(seats)


## The board's side of each hosted match MatchHost has just built from
## this board's config (`session_config_override`, else the singletons'),
## the first and every rematch alike: the turn tracker's names and, for a
## table with more seats than the boards built so far (All Together), the
## missing seats' boards, hands and auto settings. Begun a frame later
## (MatchHost.begin, deferred so the board is laid out first).
func _on_hosted_match_prepared() -> void:
	turn_tracker.show_player_names()
	var seats: int = session.turn_manager.game_state.seat_count()
	if seats > player_boards.size():
		_build_all_together_seats(seats)


## The board's own wiring of each hosted match (GameSession.session_started:
## the first match and every rematch, before MatchHost binds its routing):
## the turn's hand and button state and a cancelled play's redraw (the
## effect highlights are EffectHighlightController's own). Redraws on a
## change come from MatchHost's match_changed (_on_match_changed, connected
## once in _ready), which also broadcasts.
func _connect_match_signals() -> void:
	var tm := session.turn_manager
	if tm == null:
		return
	tm.awaiting_player_action.connect(_on_awaiting_action)
	tm.turn_started.connect(_on_turn_started)
	tm.events.play_cancelled.connect(_on_play_cancelled)


## The first player is decided, right before the first turn: the choice UI
## goes, the boards draw the starting monsters.
func _on_first_player_decided(_first: int) -> void:
	if first_player.choosing:
		first_player.finish()
	_apply_gradients_and_sync()
	play_start_sounds(StartMoment.DECIDED)


## This board's part of the stats report (MatchHost's stats details): only a
## relay host reports its match, {} for any other.
static func stats_report_details() -> Dictionary:
	if NetworkManager.mode != NetworkManager.Mode.ONLINE_HOST:
		return {}
	return {"is_public": NetworkManager.is_public_room, "reporter": "host"}


## The match is over on this screen (EndGameController.end_shown): a
## first-player choice still open goes, here and in MatchHost.
func _on_end_shown() -> void:
	if first_player.choosing:
		first_player.finish()
	if session.match_host:
		session.match_host.call_off_start()


## A loaded save resumes at its saved boundary: no first-turn toast, the
## restored boards drawn before the engine moves.
func _on_match_resumed() -> void:
	turn_tracker.suppress_first_toast = true
	_apply_gradients_and_sync()
	play_start_sounds(StartMoment.RESUMED)


## The start sounds, the one rule for every mode, played at each `moment`
## of a hosted start:
## - online: game_start once the first player is decided;
## - Head-to-head with a bot: game_start as the human here is offered the
##   choice, then game_setup as the first player is decided;
## - All Together with a bot: game_start alone, as the drawn first player is
##   decided (its one moment: game_setup would play on top of it);
## - otherwise (hotseat, All Together without a bot): game_setup as the
##   first player is decided;
## - a resumed save: game_setup.
func play_start_sounds(moment: StartMoment) -> void:
	for sound_name in start_sounds(moment, session.table):
		SfxManager.play(sound_name)


## The sounds play_start_sounds plays at `moment` of a start at `table`.
static func start_sounds(moment: StartMoment, table: TableView) -> Array[String]:
	var sounds: Array[String] = []
	if moment == StartMoment.RESUMED:
		sounds.append("game_setup")
		return sounds
	if table.has_remote_seats():
		if moment == StartMoment.DECIDED:
			sounds.append("game_start")
		return sounds
	var with_bot := table.has_kind(TableView.SeatKind.BOT)
	if with_bot and moment == StartMoment.CHOICE_OFFERED:
		sounds.append("game_start")
	elif moment == StartMoment.DECIDED:
		sounds.append("game_start" if with_bot and not table.is_head_to_head() else "game_setup")
	return sounds


func _apply_gradients_and_sync() -> void:
	for i in range(session.turn_manager.game_state.players.size()):
		var player: PlayerState = session.turn_manager.game_state.players[i]
		var board := board_for(i)
		if not player.current_monster.is_empty():
			board.apply_monster_gradient(player.current_monster)
	sync_seat_boards()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		# Before _ready the fields are unset; _ready positions the hands itself.
		if mobile and mobile.is_mobile_layout:
			mobile.safe_area.apply()
		if layout:
			layout.position_hands.call_deferred()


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


## Adds the next seat's board and hand (an All Together table;
## AllTogetherLayout puts `pboard` in the tree first): `board_for` /
## `hand_for` find them from now on. The hand goes after the last hand node.
func add_seat(pboard: Control, seat_hand: CardManager) -> void:
	player_hands[-1].add_sibling(seat_hand)
	player_boards.append(pboard)
	player_hands.append(seat_hand)
	pboard.hand_manager = seat_hand


## Shows or blanks the Cancel / Confirm row. A mandatory prompt with nothing
## to confirm (OpponentChoiceAsk) blanks it rather than show two dead
## buttons; the row keeps its place so the action panel does not shift.
func set_step_buttons_shown(on: bool) -> void:
	action_panel.get_node("Row0").modulate.a = 1.0 if on else 0.0


# --- Action submission (BoardInputRouter sends it through MatchCommands) ---

## UI bookkeeping BoardInputRouter runs right before it sends a PLAY /
## END_MAIN game action: mark it pending and lock the action buttons.
func before_action_sent() -> void:
	_action_pending = true
	_action_submitted_ms = Time.get_ticks_msec()
	action_offers.disable_action_buttons()
	# Clear the hand-card selection border on every submission. In multiplayer the
	# host's _rpc_receive_action_context handles this, but solo never gets that
	# RPC so a clicked-then-played card kept its yellow HighlightOverlay forever.
	action_offers.clear_card_highlight()


## No game action is in flight any more: the game ended, or a resync
## replaces the stream its answer would have come on (EndGameController,
## ReconnectController).
func clear_action_pending() -> void:
	_action_pending = false


# --- Signal handlers from the hosted match (host/solo only) ---

## The match changed (MatchHost's one change source, ADR 0014: a phase
## began or ended, a sub-phase changed, or a player's area did, so a
## mid-effect change such as search_deck adding a card to hand redraws at
## once; the state broadcast is MatchHost's): the boards redraw, and the
## hands turn face up or down, unless an open ask holds a hand (its picks
## live on the hand as it stands). Runs after every per-match handler
## (MatchHost binds last), so TurnTrackerModule has the new sub-phase.
func _on_match_changed() -> void:
	sync_seat_boards()
	if not asks.view.holds_hand:
		layout.update_hand_visibility()


func _on_turn_started(player_id: int) -> void:
	sync_seat_boards()
	layout.update_hand_visibility()
	all_together_layout.on_turn_changed(player_id)
	# Don't broadcast here — current_phase is still END from the previous turn.
	# The subsequent phase_started(START) signal handles the broadcast with correct state.


## The engine awaits the turn seat's action: the boards redraw, and any
## seat's turn but one played here leaves this screen's buttons locked (a
## seat played here gets them from MatchHost: GameBoardLocalSeats.prompt_action).
func _on_awaiting_action(_valid_actions: Array) -> void:
	_action_pending = false
	sync_seat_boards()
	if session.table.kind(session.match.current_seat()) != TableView.SeatKind.LOCAL:
		action_offers.disable_action_buttons()


## Draw / next-turn step for `seat` (the local player answering it). Confirm
## answers it through BoardInputRouter (CONFIRM_ADVANCE), whose executor calls
## close_advance_confirmation — no coroutine waits on the button, so a rematch
## or teardown mid-step leaves nothing behind.
func show_advance_confirmation(prompt: String, seat: int) -> void:
	_awaiting_confirmation = true
	_confirmation_seat = seat
	action_offers.disable_action_buttons()
	btn_confirm.text = translated_text(prompt)
	layout.fit_button_text(btn_confirm)
	_apply_confirmation_offer()


## The advance confirmation's Confirm, enabled when the policy allows it.
func _apply_confirmation_offer() -> void:
	btn_confirm.disabled = not input_router.allows(
			BoardIntent.confirm_advance(_confirmation_seat, BoardIntent.PROBE))


## Take down the shown advance confirmation (no-op when none is shown, e.g. an
## auto-skipped step).
func close_advance_confirmation() -> void:
	if not _awaiting_confirmation:
		return
	_awaiting_confirmation = false
	_confirmation_seat = -1
	btn_confirm.disabled = true
	btn_confirm.add_theme_font_size_override("font_size", 18)


## An engine prompt's or log line's text as shown: a `STR_` key translated,
## else as is. A defensive client-side fallback: log lines and prompts ship
## from the host as already-translated strings (host's `tr()` baked the
## result into the RPC payload). If the host's `tr()` ever returns the key
## literally — e.g. a transient TranslationServer state or a build/version
## drift — the client otherwise displays "STR_..." verbatim. Re-running
## `tr()` on the local side resolves it when the key exists in our
## translation table.
func translated_text(text: String) -> String:
	if not text.begins_with("STR_"):
		return text
	# tr() expects no leading/trailing whitespace to find a match
	var stripped := text.strip_edges()
	var translated := tr(stripped)
	if translated == stripped:
		return text
	return text.replace(stripped, translated)


# --- Action handler visual feedback ---

## A play was cancelled: the boards redraw in case the cost prompt changed
## hand or discard state. A seat played here gets its dragged card back from
## MatchHost (GameBoardLocalSeats.restore_cancelled_play, which redraws after).
func _on_play_cancelled(player_id: int) -> void:
	if session.table.kind(player_id) != TableView.SeatKind.LOCAL:
		sync_seat_boards()


## `player_id`'s dragged card goes back to its slot (GameBoardLocalSeats on a
## host; GameBoardClientPort on a client, whose state arrives by broadcast).
func return_cancelled_play_to_hand(player_id: int) -> void:
	# Reset the dragged card's scale/state and tween it back to its slot.
	action_offers.clear_card_highlight()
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


## A seat's rematch deck passed MatchHost's format check: the next match's
## config (SessionConfig.from_singletons) deals it.
func _on_rematch_deck_changed(seat: int, deck_name: String, monster_entries: Array, main_entries: Array) -> void:
	DecklistManager.set_player_deck_from_entries(seat, deck_name, monster_entries, main_entries)


## A rematch (the session's match_reset): GameBoard's own match state. The
## modules reset theirs on the same signal.
func _on_match_reset() -> void:
	_action_pending = false
	_awaiting_confirmation = false
	_confirmation_seat = -1


## The rematch, on both peers (a host's on MatchHost's rematch_agreed once
## every player asked, or on the press at an IMMEDIATE table; a client's
## when the host tells it to). A host restarts
## through MatchHost (prepare_restart: the session's reset, on whose
## match_reset every module resets itself, the old match torn down, the
## clients told, the next match seeded and built), adds the board's own,
## and begins it a frame later; a client resets the session
## (GameSession.reset_match; hunterdurbin/godzilla-sim-issue-tracker#276) and
## waits for its first state broadcast.
func execute_rematch() -> void:
	if not session.table.has_remote_seats() or NetworkManager.is_host():
		session.match_host.prepare_restart(session_config_override)
		_on_hosted_match_prepared()
		# All Together: no resize left playing, the row laid out afresh.
		all_together_layout.reset()
		asks.close()
		# Begin it a frame later (coin flip for multiplayer, immediate for
		# solo), once the reset's freed nodes have gone.
		await get_tree().process_frame
		session.match_host.begin.call_deferred()
	else:
		session.reset_match()
		action_offers.disable_action_buttons()


# --- Button handlers ---


# --- Card selection flow ---


func _process(_delta: float) -> void:
	_process_pending_indicator()
	# Reconnect overlay display
	reconnect.process_tick()
	if reconnect.is_overlay_active():
		return # Skip normal drag processing while overlay is showing

	play_drag.process_drag()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and chat_input.has_focus():
		if not chat_input.get_global_rect().has_point(event.global_position):
			chat_input.release_focus()

	mobile.chat_bar.close_on_outside_press(event)

	# Card zoom: pinch/pan/magnify/dismiss (LookController, the overlay's)
	if look.handle_input(event):
		get_viewport().set_input_as_handled()
		return

	# Dismiss overlays and skip optional prompts (priority order, topmost first)
	# Uses ui_cancel (ESC on keyboard, B/Circle on controller)
	if event.is_action_pressed("ui_cancel"):
		# Bumper focus (LB log / RB tracker) returns the cursor first — the
		# nav consumes B before the ladder can skip prompts or open dialogs.
		if nav.consume_cancel_for_bumper_return():
			get_viewport().set_input_as_handled()
			return
		# Likewise a Select-toggle roam away from a mandatory choice: B
		# returns the cursor to the choice instead of falling through (B ON
		# the choice still hits the mandatory refusal below).
		if nav.consume_cancel_for_effects_return():
			get_viewport().set_input_as_handled()
			return
		if look.cancel_zoom():
			pass # Closed the zoom
		elif board_editor_overlay.handle_cancel():
			pass # Consumed: cancelled placing / closed inspector / hid the editor
		elif deck_arrange_overlay.visible:
			pass # Mandatory — must confirm
		elif card_pool_select_overlay.visible:
			card_pool_select_overlay.try_skip()
		elif deck_search_overlay.visible:
			# ESC dismisses only when skip is allowed; otherwise the prompt is mandatory.
			deck_search_overlay.try_skip()
		elif look.cancel_viewer():
			pass # A viewer's close (refused during a mandatory rank-up)
		elif look.has_minimized():
			look.restore_minimized()
		elif mobile.is_mobile_layout and mobile.fab.is_expanded():
			mobile.fab.collapse_instant()
		elif input_router.cancel_key():
			pass # Board rungs: prompt skip / refusal, cancel the staged action
		elif not GamepadHelper.is_using_gamepad() and not system_menu.is_leaving():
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


## Re-derive the action-button enables and the advance confirmation from
## the current state and `input_router.policy` (ADR 0009,
## hunterdurbin/godzilla-sim-issue-tracker#184): on `policy_changed` (a new
## policy, a lesson's step moving on) and when card flights finish. The open
## ask re-derives its own offers on the same signals (BoardAsks). Nothing
## runs.
func refresh_actions() -> void:
	if action_offers == null:
		return # Before _ready
	action_offers.refresh_offers()
	if _awaiting_confirmation:
		_apply_confirmation_offer()


# --- UI helpers ---

func sync_seat_boards() -> void:
	# Each seat's board, but the one whose hand an open ask holds (a hand
	# discard): syncing it would rebuild the hand under the picks. The
	# display values come from the session's MatchView, computed once per
	# sync (the mobile tray reuses them).
	var held: int = asks.view.hand_pid if asks.view.holds_hand else -1
	var displays := session.match.seat_displays()
	for seat in range(mini(player_boards.size(), displays.size())):
		if seat == held:
			continue
		player_boards[seat].sync_to_display(displays[seat])
	if mobile.is_mobile_layout:
		mobile.trays.sync_cp(displays)
	layout.position_hands.call_deferred()


# --- Prompt-driven chrome: tracker collapse ---

## Collapse the turn tracker to its one-line chip while the choice prompt or
## the effect-stack panel occupies the right edge.
func update_tracker_collapse() -> void:
	turn_tracker.set_collapsed(asks.view.collapses_tracker or effect_stack.has_rows())


# --- Monster rank-up selection UI ---

## Hide the active-ability banner and drop any stale remote-banner data
## (game end and rematch cleanup — a mid-effect banner must not persist).
func hide_ability_banner() -> void:
	effect_router.set_remote_banner("", "")
	_ability_banner.hide_banner()


## Router handler for monster rank-up (the router plays its off-turn cue):
## board-side button state wraps the viewer's mandatory selection mode.
func _show_monster_rankup(monsters: Array, valid_indices: Array[int], prompt: String, resolve_cb: Callable) -> void:
	action_offers.disable_action_buttons()
	monster_deck_view_overlay.show_rankup(monsters, valid_indices, prompt,
		func(index: int, close: Callable) -> bool:
			return resolve_cb.call(index, func() -> void:
				btn_confirm.disabled = true
				close.call()))


## The rank-up overlay closed unanswered: as its answer's close, Confirm
## off — unless the advance confirmation has it.
func _close_stale_rankup() -> void:
	if not _awaiting_confirmation:
		btn_confirm.disabled = true
	monster_deck_view_overlay.cleanup_rankup()


## EffectUIRouter closer: `close` hides `overlay` unanswered, and the
## minimize chip lets go of it if it holds it.
func _close_stale_gallery(overlay: Control, close: Callable) -> void:
	close.call()
	look.drop_minimized(overlay)


# --- Hooks called by MultiplayerSync while applying received state ---

## Apply monster color gradients from the client's MatchView (first state
## receive on the client).
func apply_client_monster_gradients() -> void:
	for i in range(2):
		var board := board_for(i)
		var player := session.match.player(i)
		if player != null and not player.current_monster.is_empty():
			board.apply_monster_gradient(player.current_monster)


## Sync player names from host (disambiguate from client's perspective).
func apply_remote_player_names(host_names: Array[String]) -> void:
	GameLog.player_names = GameLog.disambiguate(host_names, session.table.viewer())
	turn_tracker.show_player_names()


## Host -> Client: valid actions and playable data (decoded by MultiplayerSync,
## which keeps the playable data on the session's ClientMatchView). `_playable`
## stays unread here: dropping it from ClientBoard.receive_action_context is a
## port change across all three boards (this one, the harness stub, the
## headless board) for no gain.
func offer_remote_actions(actions: Array[int], _playable: Dictionary) -> void:
	_action_pending = false
	# Close a stale hand discard (an ask holding the hand) or play stage
	# before enabling action buttons
	if asks.view.holds_hand:
		asks.close()
	asks.close_stage()
	action_offers.clear_card_highlight()
	action_offers.update_action_buttons(actions)


# --- Client prompt display (called by GameBoardClientPort; MultiplayerSync
# has already decoded the wire arguments and dropped them on the host). The
# engine prompts open through EffectUIRouter.open_board_ask and the gallery
# overlays through the router's show_* (hunterdurbin/godzilla-sim-issue-tracker#278) ---

## Draw / next-turn step: answered at once when the player auto-skips it.
func request_remote_confirmation(prompt: String, setting: String) -> void:
	var seat := session.table.viewer()
	if turn_tracker.player_settings[seat].get(setting, false) \
			and input_router.allows(BoardIntent.confirm_advance(seat, BoardIntent.PROBE)):
		input_router.submit(BoardIntent.confirm_advance(seat, &"auto_skip"))
		return
	show_advance_confirmation(prompt, seat)


## Re-announces the open ask to the controller cursor
## (`selection_context_changed`, which lands it on the prompt's first
## element) — except a redraw that leaves the cursor where it is
## (`AskView.keeps_cursor_from`: a zones target toggle, a choice re-deriving
## its offers). The turn tracker collapses while the ask asks it to
## (`AskView.collapses_tracker`: a choice).
func _on_ask_view_changed(view: AskView) -> void:
	var last := _announced_view
	_announced_view = view
	update_tracker_collapse()
	if view.keeps_cursor_from(last):
		return
	action_offers.announce_prompt(String(view.kind), view.offered, view.board_pid, view.hand_pid)


## Host UI refresh after a remote player's name landed in game_state
## (GameBoardHostPort.player_names_changed).
func refresh_player_names() -> void:
	GameLog.player_names = GameLog.disambiguate(session.turn_manager.game_state.player_names, session.table.viewer())
	# Update host UI (disambiguation may affect both labels)
	turn_tracker.show_player_names()


# --- In-flight action indicator (multiplayer client) ---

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
