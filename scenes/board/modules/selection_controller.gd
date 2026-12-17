class_name SelectionController
extends Node

## Player action-selection concern for the game board: the action buttons,
## click-based card/zone selection, drag-to-zone with snap preview, the pass
## confirmation, and the inline effect prompts that select from the hand or
## board (hand discard, hand card selection, zone target, strategy target,
## choice buttons).
##
## Function bodies moved verbatim from game_board.gd; the "board bridge"
## section below resolves the identifiers they reference. The bridge thins
## out as later steps move the remaining owners (mobile FAB, confirmation).
##
## Effect-prompt request signals bind on session_started (idempotent,
## rematch-safe). The board's _input/_process keep their exact event
## ordering and delegate into this controller.

## Controller navigation (GamepadBoardNav) listens to this to point its
## cursor at whatever the active prompt selects from. mode: "none" |
## "hand_select" | "hand_discard" | "card_to_zone" | "zone_target" |
## "zones_target" | "strategy_target" | "choice" | "confirm".
## valid = selectable indices (visual hand indices or 0-based zone/strategy
## indices); board_pid = whose board the zones are on; hand_pid = whose hand.
signal selection_context_changed(ctx: Dictionary)

## Emitted whenever the action-button set is re-enabled/disabled — the
## controller cursor revalidates the button it sits on instead of having
## focus yanked around (the old refocus() path).
signal action_buttons_changed

## Emitted whenever the prompt-preview row is (re)built or freed, or the
## sticky pending-effect slot joins/leaves it — GamepadBoardNav re-resolves
## the hint_<i> element under its cursor (indices shift with the row).
signal prompt_previews_changed

var _board: Node
var _session: GameSession

# --- Selection state (moved wholesale — one state machine) ---
var pending_action: CardEnums.ActionType = CardEnums.ActionType.PASS
var waiting_for_card_select: bool = false
var waiting_for_zone_select: bool = false
var selected_card_id: String = ""
var _selected_card_data: Dictionary = {} # Card data dict for the selected card
var _confirming_pass: bool = false
var _zone_select_valid: Array[int] = []
## The strategy slot step of a strategy play (rule 10.5.2.1.3): the free
## strategy zones offered, while waiting_for_zone_select with pending_action
## PLAY_STRATEGY. Empty otherwise.
var _strategy_slot_valid: Array[int] = []
## The hand indices the open card pick of the action flow takes by the
## rules (before offer narrowing): `_apply_card_select_offer` re-narrows them.
var _card_select_valid: Array[int] = []
## Whether the action buttons show the last `_update_action_buttons` set (no
## step or prompt has locked them since): `refresh_offers` re-applies it.
var _buttons_offered: bool = false
var _rules_valid_actions: Array = []
var _snap_preview_slot = null # Slot or Control currently being snap-previewed
var _highlighted_card: Control = null # Card with selection highlight border
# The hand each hand-pick step takes picks from (null = none open). The
# router hears every hand's card_selected once and asks hand_pick_intent.
var _card_pick_hand: CardManager = null # Action flow (button -> card)
var _discard_hand: CardManager = null # Hand discard prompt
var _hand_pick_hand: CardManager = null # Hand-card selection prompt

# Drag-to-zone state
var _drag_card: Control = null
var _drag_valid_zones: Array[int] = []
var _drag_action: CardEnums.ActionType = CardEnums.ActionType.PASS
var _drag_can_rage: bool = false
var _drag_can_invade: bool = false
# What the drag offers (lit, snap-previewed): the targets above whose PLAY
# the router's policy allows. A drop hit-tests the rules targets, so a drop
# on an unlit one is a refused (signalled) PLAY.
var _drag_offered_zones: Array[int] = []
var _drag_offered_strategy: Array[int] = []
var _drag_offers_rage: bool = false
var _drag_offers_invade: bool = false

# Hand discard selection state
var _discard_selecting: bool = false
var _discard_player_id: int = -1
var _discard_count: int = 0
var _discard_selected_cards: Array[Control] = []

# Hand card selection state (single-select for effects like ESD02-004)
var _hand_card_selecting: bool = false
var _hand_card_player_id: int = -1
var _hand_card_allow_skip: bool = false
var _hand_card_valid: Array[int] = [] # Visual indices the rules allow

# Zone target selection state (for effects that let the player pick a zone)
var _zone_target_selecting: bool = false
var _zone_target_player_id: int = -1 # Who is choosing
var _zone_target_board_pid: int = -1 # Whose board the zones are on
var _zone_target_valid_zones: Array[int] = []
var _zone_target_allow_skip: bool = false

# Multi-zone target selection state (batch destroy prompts): click toggles a
# zone between valid (blue) and selected (red); Confirm commits the batch.
var _zones_target_selecting: bool = false
var _zones_target_player_id: int = -1 # Who is choosing
var _zones_target_board_pid: int = -1 # Whose board the zones are on
var _zones_target_valid_zones: Array[int] = []
var _zones_target_count: int = 0 # Required picks (exact) or max picks (up_to)
var _zones_target_up_to: bool = false
var _zones_target_selected: Array[int] = []
var _zones_target_prompt: String = ""
var _zones_target_constraints: Dictionary = {} # ZoneSelectConstraints (e.g. rank budget)
var _prompt_preview_root: Control = null # Mini previews above the helper text (effect source / card being placed)
var _prompt_preview_card: Control = null # The placed-card preview node (choice hover retargets it)
var _stack_hover_preview: Control = null # Sticky preview for the last hovered effect-stack row (joins the prompt row when one is up, else bottom-left); stays until its row leaves the stack
var _stack_hover_id: String = "" # Base id shown in _stack_hover_preview

# Strategy target selection state
var _strategy_target_selecting: bool = false
var _strategy_target_player_id: int = -1
var _strategy_target_board_pid: int = -1
var _strategy_target_valid_indices: Array[int] = []

# Choice button selection state
const CHOICE_CARD_SCENE := preload("res://scenes/cards/Card.tscn")
const ZONE_PREVIEW_SIZE := Vector2(72, 101) # Small; hover mirrors to the big right-side preview
var _choice_selecting: bool = false
var _choice_player_id: int = -1
var _choice_buttons: Array[Button] = []
var _choice_container: VBoxContainer = null
var _choice_panel: PanelContainer = null # Mobile wrapper panel
var _choice_card_dicts: Dictionary = {} # base id -> duplicated card dict cache
var _choice_option_card_ids: Array[String] = [] # base ids parallel to the open options
var _choice_source_refs: Array = [] # card_location_ref dicts parallel to the open options
var _choice_hint_row: OverlayHintRow = null # Select-toggle glyph hint (freed with the panel)
var _choice_hint_target: String = "?" # last rendered select_toggle_target()

# --- Board bridge: widgets ---
var action_panel: Control
var action_prompt_panel: PanelContainer
var card_select_prompt: Label
var btn_play_battle: Button
var btn_play_strategy: Button
var btn_gain_rage: Button
var btn_play_monster: Button
var btn_invade: Button
var btn_end_main: Button
var btn_cancel: Button
var btn_confirm: Button
var confirm_glyph: ControllerGlyph

func _ready() -> void:
	_board = get_parent()
	var session_node := _board.get_node_or_null("GameSession")
	if session_node:
		_session = session_node
		_session.session_started.connect(_bind_session)
	# Sibling module — its _ready order is not guaranteed relative to ours.
	_connect_nav.call_deferred()


func _connect_nav() -> void:
	var nav: Node = _board.get_node_or_null("GamepadBoardNav")
	if nav:
		nav.nav_state_changed.connect(_refresh_choice_select_hint)


## Resolve widget refs. Called from the board's _ready; the action buttons,
## Confirm, Cancel and the hands' card_selected and drag signals are
## BoardInputRouter's (ADR 0009) — they reach this state machine as intents
## (`stage`, `drop_dragged_card`).
func setup() -> void:
	action_panel = _board.action_panel
	action_prompt_panel = _board.action_prompt_panel
	card_select_prompt = _board.card_select_prompt
	btn_play_battle = _board.btn_play_battle
	btn_play_strategy = _board.btn_play_strategy
	btn_gain_rage = _board.btn_gain_rage
	btn_play_monster = _board.btn_play_monster
	btn_invade = _board.btn_invade
	btn_end_main = _board.btn_end_main
	btn_cancel = _board.btn_cancel
	btn_confirm = _board.btn_confirm
	confirm_glyph = _board.confirm_glyph


func _bind_session() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: prompts arrive via the MultiplayerSync forwarders
	var pin: SignalPlayerInput = tm.player_input
	_connect_once(pin.hand_discard_requested, _on_hand_discard_requested)
	_connect_once(pin.hand_card_selection_requested, _on_hand_card_selection_requested)
	_connect_once(pin.zone_target_requested, _on_zone_target_requested)
	_connect_once(pin.zones_target_requested, _on_zones_target_requested)
	_connect_once(pin.strategy_target_requested, _on_strategy_target_requested)
	_connect_once(pin.choice_requested, _on_choice_requested)


func _connect_once(sig: Signal, callback: Callable) -> void:
	if not sig.is_connected(callback):
		sig.connect(callback)


## A prompt another module owns tells the controller cursor about itself
## (BoardAsks: mode = AskView.kind, valid = AskView.offered; `none` once it
## closes).
func announce_prompt(mode: String, valid: Array[int]) -> void:
	_emit_ctx(mode, valid)


func _emit_ctx(mode: String, valid: Array[int] = [], board_pid: int = -1, hand_pid: int = -1) -> void:
	# Confirm's glyph must advertise the pad button that actually presses it:
	# only the pass-confirmation jail parks the cursor ON the button (A works
	# there); every other prompt consumes A for selection, so the working
	# path is pad_end_main (GamepadBoardNav._press_primary).
	if confirm_glyph:
		confirm_glyph.action = &"pad_confirm" if mode == "confirm" else &"pad_end_main"
	selection_context_changed.emit({
		"mode": mode, "valid": valid, "board_pid": board_pid, "hand_pid": hand_pid,
	})


## Reset all selection state for a rematch (called from the board's
## rematch reset).
func reset_for_rematch() -> void:
	_confirming_pass = false
	_discard_selecting = false
	_discard_player_id = -1
	_discard_count = 0
	_discard_selected_cards.clear()
	_hand_card_selecting = false
	_hand_card_player_id = -1
	_hand_card_allow_skip = false
	_hand_card_valid.clear()
	_zone_target_selecting = false
	_zone_target_player_id = -1
	_zone_target_board_pid = -1
	_zone_target_valid_zones.clear()
	_zone_target_allow_skip = false
	_zones_target_selecting = false
	_zones_target_player_id = -1
	_zones_target_board_pid = -1
	_zones_target_valid_zones.clear()
	_zones_target_count = 0
	_zones_target_up_to = false
	_zones_target_selected.clear()
	_zones_target_prompt = ""
	_zones_target_constraints = {}
	_strategy_target_selecting = false
	_strategy_target_player_id = -1
	_strategy_target_board_pid = -1
	_strategy_target_valid_indices.clear()
	_choice_selecting = false
	_choice_player_id = -1
	_choice_option_card_ids = []
	_choice_source_refs = []
	clear_stack_hover_preview()
	waiting_for_card_select = false
	waiting_for_zone_select = false
	selected_card_id = ""
	_selected_card_data = {}
	_zone_select_valid.clear()
	_strategy_slot_valid.clear()
	_drag_card = null
	_drag_valid_zones.clear()
	_drag_action = CardEnums.ActionType.PASS
	_drag_can_rage = false
	_drag_can_invade = false
	_clear_drag_policy_allows()
	_card_select_valid.clear()
	_buttons_offered = false
	_rules_valid_actions = []
	pending_action = CardEnums.ActionType.PASS
	_card_pick_hand = null
	_discard_hand = null
	_hand_pick_hand = null


## Per-frame drag snap preview (called from the board's _process so the
## reconnect-overlay early-return ordering is preserved).
func process_drag() -> void:
	if not _drag_card or not _drag_card.is_dragging:
		if _snap_preview_slot:
			_end_snap_preview()
		return
	_update_snap_preview()


# --- Board bridge: state owned elsewhere ---
var turn_manager: TurnManager:
	get: return _board.turn_manager
var is_multiplayer_game: bool:
	get: return _board.is_multiplayer_game
var local_player_id: int:
	get: return _board.local_player_id
var _client_playable: Dictionary:
	get: return _board._client_playable
	set(v): _board._client_playable = v
var _pending_interaction: Dictionary:
	get: return _board._pending_interaction
	set(v): _board._pending_interaction = v
var _action_pending: bool:
	get: return _board._action_pending
	set(v): _board._action_pending = v
var _is_mobile_layout: bool:
	get: return _board._is_mobile_layout
var _sync: MultiplayerSync:
	get: return _board._sync
var _awaiting_confirmation: bool:
	get: return _board._awaiting_confirmation
var _fab_container: Control:
	get: return _board._fab_container
var _fab_action_btns: Array[Button]:
	get: return _board._fab_action_btns

# --- Board bridge: helpers still owned by the board ---
## Every game action and board-prompt answer goes through the board's
## BoardInputRouter (ADR 0009). `close_step` is the step cleanup the intent
## ends (BoardInputRouter.submit's `before_run`): it runs only when the
## policy accepts, so a refused intent leaves the prompt or step open.
## False when the router refused it.
func _submit_intent(intent: BoardIntent, close_step: Callable = Callable()) -> bool:
	return _board.input_router.submit(intent, close_step)


## Offer narrowing (hunterdurbin/godzilla-sim-issue-tracker#184): whether
## the router's policy lets `probe` (source BoardIntent.PROBE) through.
func _policy_allows(probe: BoardIntent) -> bool:
	return _board.input_router.allows(probe)


## The END_MAIN or BEGIN_END_MAIN End Main makes for the current seat.
func _end_main_probe() -> BoardIntent:
	var seat := _get_current_pid()
	if _board._player_settings[seat].get("confirm_main_phase_pass", false):
		return BoardIntent.begin_end_main(seat, BoardIntent.PROBE)
	return BoardIntent.end_main(seat, BoardIntent.PROBE)


## An ANSWER probe for `prompt` by `seat`.
func _answer_probe(seat: int, prompt: StringName) -> BoardIntent:
	return BoardIntent.answer(seat, prompt, BoardIntent.PROBE)


## `hand.enter_selection_mode` with the `offered` subset of the rules'
## `valid` visual indices selectable. The manager reads an empty list as
## "every card", so a pick the policy narrowed to nothing passes an index no
## card has.
func _enter_hand_selection(hand: CardManager, valid: Array[int], offered: Array[int]) -> void:
	if offered.is_empty() and not valid.is_empty():
		var none: Array[int] = [-1]
		hand.enter_selection_mode(none)
	else:
		hand.enter_selection_mode(offered)

func _get_current_pid() -> int:
	return _board._get_current_pid()

func _get_player_state(pid: int) -> PlayerState:
	return _board._get_player_state(pid)

func _get_current_player() -> PlayerState:
	return _board._get_current_player()

func _flush_broadcast() -> void:
	_board._flush_broadcast()

func _resolve_translated_text(text: String) -> String:
	return _board._resolve_translated_text(text)

func _update_hand_visibility(active_player_id: int) -> void:
	_board._update_hand_visibility(active_player_id)

func _temporarily_collapse_hand() -> void:
	_board._hand.temporarily_collapse_hand()

func _restore_expanded_hand() -> void:
	_board._hand.restore_expanded_hand()

func _temporarily_collapse_opponent_hand() -> void:
	_board._hand.temporarily_collapse_opponent_hand()

func _restore_expanded_opponent_hand() -> void:
	_board._hand.restore_expanded_opponent_hand()

func _play_action_required_if_not_turn_player(player_id: int) -> void:
	_board._play_action_required_if_not_turn_player(player_id)

func _on_log_message(token: Dictionary) -> void:
	_board._on_log_message(token)

func _set_action_buttons_visible(vis: bool) -> void:
	_board._set_action_buttons_visible(vis)


# --- Moved bodies (verbatim from game_board.gd) ---

func _on_play_battle_pressed() -> void:
	if not NetworkManager.is_local_player_turn(_get_current_pid()):
		return

	var playable: Array[int] = []
	if turn_manager:
		var state := turn_manager.game_state
		var player := state.get_current_player()
		playable = turn_manager.rules_engine.get_playable_battle_cards(player, RulesEngine.any_opponent(state, player))
	else:
		playable.assign(_client_playable.get("battle_cards", []))
	if playable.is_empty():
		return

	pending_action = CardEnums.ActionType.PLAY_BATTLE
	_enter_card_selection(tr("STR_GB_SELECT_BATTLE_TO_PLAY"), playable)


func _on_play_strategy_pressed() -> void:
	if not NetworkManager.is_local_player_turn(_get_current_pid()):
		return

	var playable: Array[int] = []
	if turn_manager:
		playable = turn_manager.rules_engine.get_playable_strategy_cards(turn_manager.game_state.get_current_player())
	else:
		playable.assign(_client_playable.get("strategy_cards", []))
	if playable.is_empty():
		return

	pending_action = CardEnums.ActionType.PLAY_STRATEGY
	_enter_card_selection(tr("STR_GB_SELECT_STRATEGY_TO_ACTIVATE"), playable)


func _on_gain_rage_pressed() -> void:
	if not NetworkManager.is_local_player_turn(_get_current_pid()):
		return

	var playable: Array[int] = []
	if turn_manager:
		playable = turn_manager.rules_engine.get_monster_cards_for_rage(turn_manager.game_state.get_current_player())
	else:
		playable.assign(_client_playable.get("rage_cards", []))
	if playable.is_empty():
		return

	pending_action = CardEnums.ActionType.GAIN_RAGE
	_enter_card_selection(tr("STR_GB_SELECT_RAGE_CARD"), playable)


func _on_play_monster_pressed() -> void:
	if not NetworkManager.is_local_player_turn(_get_current_pid()):
		return

	var playable: Array[int] = []
	if turn_manager:
		playable = turn_manager.rules_engine.get_playable_monsters(turn_manager.game_state.get_current_player())
	else:
		playable.assign(_client_playable.get("monster_cards", []))
	if playable.is_empty():
		return

	pending_action = CardEnums.ActionType.PLAY_MONSTER
	_enter_card_selection(tr("STR_GB_SELECT_MONSTER_TO_PLAY"), playable)


func _on_invade_pressed() -> void:
	if not NetworkManager.is_local_player_turn(_get_current_pid()):
		return

	var playable: Array[int] = []
	if turn_manager:
		var state := turn_manager.game_state
		var player := state.get_current_player()
		playable = turn_manager.rules_engine.get_discardable_cards_for_invade(player, RulesEngine.any_opponent(state, player))
	else:
		playable.assign(_client_playable.get("invade_cards", []))
	if playable.is_empty():
		return

	pending_action = CardEnums.ActionType.INVADE
	_enter_card_selection(tr("STR_GB_SELECT_INVASION_CARD"), playable)


## BoardInputRouter's END_MAIN executor, before the pass is sent (End Main
## with the pass confirmation off, or Confirm on it): drop whatever is staged.
func clear_for_end_main() -> void:
	_confirming_pass = false
	_clear_card_highlight()
	_cancel_selection()


## Confirm outside a step confirmation (BoardInputRouter answers that one
## itself): commits what the open step staged — the pass, a skip, the picks.
func confirm_staged() -> void:
	if _confirming_pass:
		_submit_intent(BoardIntent.end_main(_get_current_pid(), &"confirm_button"))
		return
	if _hand_card_selecting and _hand_card_allow_skip:
		_skip_hand_card_selection()
		return
	if _zone_target_selecting and _zone_target_allow_skip:
		_skip_zone_target()
		return
	if _zones_target_selecting:
		if _zones_target_up_to or _zones_target_selected.size() == _zones_target_count:
			_finish_zones_target()
		return
	if _discard_selecting and _discard_selected_cards.size() == _discard_count:
		_confirm_hand_discard()
		return


## Controller path for the card→zone placement step: the same placement
## as the router's pointer hit-test (`BoardInputRouter.pointer_pressed`).
## False when `zone_index` is no valid zone of an open step.
func play_selected_card_to_zone(zone_index: int) -> bool:
	if not waiting_for_zone_select or zone_index not in _zone_select_valid:
		return false
	place_selected_card(zone_index, &"pad")
	return true


## The valid zone (0-based) of the open card→zone placement step whose slot
## on the active board contains board position `at`; -1 when none does or
## no battle card waits for its zone.
func placement_zone_at(at: Vector2) -> int:
	if not waiting_for_zone_select:
		return -1
	var board := _get_active_player_board()
	if board == null:
		return -1
	for zone: int in _zone_select_valid:
		var slot: Slot = board.zone_slots[zone]
		if Rect2(slot.global_position, slot.size).has_point(at):
			return zone
	return -1


## Places the staged battle card in `zone`: submits its PLAY, which ends
## the placement step once the policy accepts it — refused, the step stays
## open (hunterdurbin/godzilla-sim-issue-tracker#184). A card that has left
## the hand just ends the step.
func place_selected_card(zone: int, source: StringName) -> void:
	var card_id := selected_card_id
	if _find_hand_index_by_id(card_id) < 0:
		_cancel_selection()
		return
	_submit_intent(BoardIntent.play(_get_current_pid(), CardEnums.ActionType.PLAY_BATTLE,
			card_id, zone, source), _cancel_selection)


## The open choice prompt's panel, or null (BoardTargets `ChoicePanel`).
func choice_panel() -> Control:
	return _choice_panel if is_instance_valid(_choice_panel) else null


## Whether a step of the action flow is open (a card or zone pick, the
## pass confirmation): the controller's hovered play starts none then.
func has_staged_step() -> bool:
	return waiting_for_card_select or waiting_for_zone_select or _confirming_pass


## A press of the open choice's button `btn` (the controller's A): the
## answer its click makes. False when `btn` is no choice button.
func press_choice_button(btn: BaseButton) -> bool:
	var index := _choice_buttons.find(btn)
	if index < 0:
		return false
	_on_choice_button_pressed(index)
	return true


## Re-derive what the board offers from the router's policy
## (GameBoard.refresh_actions, hunterdurbin/godzilla-sim-issue-tracker#184):
## the action buttons, the open action-flow step (card pick, zone or
## strategy slot, pass confirmation) and the open engine prompt. The rules
## sets are kept; only the narrowing is re-applied.
func refresh_offers() -> void:
	if btn_play_battle == null:
		return # Before setup
	if _confirming_pass:
		_apply_pass_offer()
	elif waiting_for_card_select:
		_apply_card_select_offer()
	elif waiting_for_zone_select:
		if pending_action == CardEnums.ActionType.PLAY_STRATEGY:
			_apply_strategy_slot_offer()
		else:
			_apply_zone_offer()
	elif _buttons_offered:
		_apply_button_policy_allows()
	if _discard_selecting:
		_apply_discard_offer()
	if _hand_card_selecting:
		_apply_hand_card_offer()
	if _zone_target_selecting:
		_apply_zone_target_offer()
	if _zones_target_selecting:
		_apply_zones_target_offer()
	if _strategy_target_selecting:
		_apply_strategy_target_offer()
	if _choice_selecting:
		_apply_choice_offer()
	_board.asks.refresh()


# --- Staging intents (BoardInputRouter, ADR 0009) ---

## Run a staging intent the router let through: the handler the widget
## signal used to reach directly, body unchanged.
func stage(intent: BoardIntent) -> void:
	match intent.kind:
		BoardIntent.Kind.BEGIN_ACTION:
			match intent.action:
				CardEnums.ActionType.PLAY_BATTLE:
					_on_play_battle_pressed()
				CardEnums.ActionType.PLAY_STRATEGY:
					_on_play_strategy_pressed()
				CardEnums.ActionType.GAIN_RAGE:
					_on_gain_rage_pressed()
				CardEnums.ActionType.PLAY_MONSTER:
					_on_play_monster_pressed()
				CardEnums.ActionType.INVADE:
					_on_invade_pressed()
		BoardIntent.Kind.BEGIN_END_MAIN:
			_enter_pass_confirmation()
		BoardIntent.Kind.CANCEL:
			_on_cancel_pressed()
		BoardIntent.Kind.PICK_HAND_CARD:
			var card := _hand_card_control(intent.seat, intent.card_id)
			if card == null:
				return
			if intent.is_drag_pickup():
				_begin_drag(card)
			elif intent.prompt == &"hand_card_selection":
				_on_hand_card_clicked(card, -1)
			else:
				_on_hand_card_selected(card, -1)
		BoardIntent.Kind.TOGGLE_PICK:
			if intent.prompt == &"hand_discard":
				var card := _hand_card_control(intent.seat, intent.card_id)
				if card:
					_on_discard_card_selected(card, -1)
			elif intent.prompt == &"zones_target":
				_on_zones_target_slot_clicked(intent.zone + 1, intent.board_pid)
		BoardIntent.Kind.PICK_ZONE:
			_on_zone_target_slot_clicked(intent.zone + 1, intent.board_pid)
		BoardIntent.Kind.PICK_STRATEGY:
			if intent.prompt == &"play_strategy":
				_play_strategy_in_slot(intent.strategy_idx)
			else:
				_on_strategy_target_slot_clicked(0, intent.board_pid, intent.strategy_idx)


## The staging intent a pick of `card` in `hand` makes, or null when no open
## step takes picks from that hand. The steps never overlap: the action flow
## is cancelled before any game action, and the hand prompts are the
## engine's, one at a time.
func hand_pick_intent(hand: CardManager, card: Control) -> BoardIntent:
	var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
	if waiting_for_card_select and hand == _card_pick_hand:
		return BoardIntent.pick_hand_card(_get_current_pid(), card_id, pending_action, &"", &"hand_card")
	if _discard_selecting and hand == _discard_hand:
		return BoardIntent.toggle_hand_pick(_discard_player_id, &"hand_discard", card_id, &"hand_card")
	if _hand_card_selecting and hand == _hand_pick_hand:
		return BoardIntent.pick_hand_card(_hand_card_player_id, card_id, -1,
				&"hand_card_selection", &"hand_card")
	return null


## The staging intent a click on zone `zone` (0-based) of `board_pid`'s
## board makes: a valid zone of the open zone / multi-zone prompt, else null.
func zone_pick_intent(board_pid: int, zone: int) -> BoardIntent:
	if _zone_target_selecting and board_pid == _zone_target_board_pid \
			and zone in _zone_target_valid_zones:
		return BoardIntent.pick_zone(_zone_target_player_id, board_pid, zone, &"zone_target", &"zone_slot")
	if _zones_target_selecting and board_pid == _zones_target_board_pid \
			and zone in _zones_target_valid_zones:
		return BoardIntent.toggle_zone_pick(_zones_target_player_id, &"zones_target", board_pid, zone,
				&"zone_slot")
	return null


## The staging intent a click on strategy slot `strategy_idx` of
## `board_pid`'s board makes: a valid slot of the open prompt, else null.
func strategy_pick_intent(board_pid: int, strategy_idx: int) -> BoardIntent:
	if waiting_for_zone_select and pending_action == CardEnums.ActionType.PLAY_STRATEGY \
			and board_pid == _get_current_pid() and strategy_idx in _strategy_slot_valid:
		return BoardIntent.pick_strategy(_get_current_pid(), board_pid, strategy_idx,
				&"play_strategy", &"strategy_slot")
	if _strategy_target_selecting and board_pid == _strategy_target_board_pid \
			and strategy_idx in _strategy_target_valid_indices:
		return BoardIntent.pick_strategy(_strategy_target_player_id, board_pid, strategy_idx,
				&"strategy_target", &"strategy_slot")
	return null


## The Card control for `card_id` in `seat`'s hand fan, null if absent.
func _hand_card_control(seat: int, card_id: String) -> Control:
	if card_id.is_empty():
		return null
	var hand_mgr: CardManager = _board.hand_for(seat)
	for card: Control in hand_mgr.managed_cards:
		if "card_data" in card and card.card_data.get("id", "") == card_id:
			return card
	return null


## The board rungs of the Esc/B ladder (BoardInputRouter.cancel_key).
## Returns true when a rung took the key: a mandatory prompt refuses it, an
## optional one is skipped (its ANSWER), a staged action or the pass
## confirmation is cancelled (CANCEL).
func cancel_key() -> bool:
	if _choice_selecting or (_board.asks.is_open() and _board.asks.view.mandatory):
		return true # Mandatory — must pick an option / an opponent
	if _hand_card_selecting and _hand_card_allow_skip:
		_skip_hand_card_selection()
		return true
	if _zone_target_selecting and _zone_target_allow_skip:
		_skip_zone_target()
		return true
	if _zones_target_selecting:
		return true # Mandatory — up-to prompts decline via Confirm, not ESC
	if waiting_for_card_select or waiting_for_zone_select or _confirming_pass:
		_submit_intent(BoardIntent.cancel(_get_current_pid(), &"cancel_key"))
		return true
	return false


func _on_cancel_pressed() -> void:
	if _confirming_pass:
		_cancel_pass_confirmation()
		return
	if waiting_for_card_select or waiting_for_zone_select:
		_clear_card_highlight()
		_cancel_selection()
		if turn_manager:
			_update_action_buttons(turn_manager.rules_engine.get_valid_actions(turn_manager.game_state))
		else:
			_update_action_buttons(_client_playable.get("valid_actions", []))
		return


func _enter_pass_confirmation() -> void:
	_confirming_pass = true
	_disable_all_buttons()
	action_prompt_panel.visible = true
	card_select_prompt.text = tr("STR_GB_END_MAIN_QUESTION")
	btn_confirm.text = tr("STR_GB_CONFIRM")
	btn_cancel.text = tr("STR_GB_CANCEL")
	_apply_pass_offer()
	_emit_ctx("confirm")


## The pass confirmation's Confirm (the pass) and Cancel, as the policy
## allows them.
func _apply_pass_offer() -> void:
	var seat := _get_current_pid()
	btn_confirm.disabled = not _policy_allows(BoardIntent.end_main(seat, BoardIntent.PROBE))
	btn_cancel.disabled = not _policy_allows(BoardIntent.cancel(seat, BoardIntent.PROBE))


func _cancel_pass_confirmation() -> void:
	_confirming_pass = false
	action_prompt_panel.visible = false
	btn_confirm.disabled = true
	btn_cancel.disabled = true
	_emit_ctx("none")
	if turn_manager:
		_update_action_buttons(turn_manager.rules_engine.get_valid_actions(turn_manager.game_state))
	else:
		_update_action_buttons(_client_playable.get("valid_actions", []))


func _enter_card_selection(prompt_text: String, valid_indices: Array[int]) -> void:
	waiting_for_card_select = true
	_card_select_valid = valid_indices
	card_select_prompt.text = _resolve_translated_text(prompt_text)
	action_prompt_panel.visible = true
	_disable_all_buttons()
	btn_cancel.text = tr("STR_GB_CANCEL")
	_apply_card_select_offer()


## The card pick of the action flow: the rules' playable cards the policy
## lets the player pick for `pending_action` (and, for an action the pick
## commits at once, play), and Cancel.
func _apply_card_select_offer() -> void:
	var seat := _get_current_pid()
	btn_cancel.disabled = not _policy_allows(BoardIntent.cancel(seat, BoardIntent.PROBE))
	var board := _get_active_player_board()
	if board and board.hand_manager:
		var visual_indices := _hand_indices_to_visual(_card_select_valid, board)
		var offered: Array[int] = []
		var cards: Array[Control] = board.hand_manager.get_cards()
		for visual: int in visual_indices:
			if _offers_card_pick(str(cards[visual].card_data.get("id", "")), pending_action):
				offered.append(visual)
		_enter_hand_selection(board.hand_manager, visual_indices, offered)
		_card_pick_hand = board.hand_manager
		_emit_ctx("hand_select", offered, -1, seat)


## Whether picking `card_id` for `action` gets through: its PICK_HAND_CARD
## and, when the pick commits at once, the PLAY it makes.
func _offers_card_pick(card_id: String, action: CardEnums.ActionType) -> bool:
	var seat := _get_current_pid()
	if not _policy_allows(BoardIntent.pick_hand_card(seat, card_id, action, &"", BoardIntent.PROBE)):
		return false
	match action:
		CardEnums.ActionType.GAIN_RAGE, CardEnums.ActionType.PLAY_MONSTER, CardEnums.ActionType.INVADE:
			return _policy_allows(BoardIntent.play(seat, action, card_id, -1, BoardIntent.PROBE))
		CardEnums.ActionType.PLAY_STRATEGY:
			# One free strategy zone: the pick plays the card there.
			var free := _get_current_player().get_empty_strategy_zone_indices()
			if free.size() == 1:
				return _policy_allows(BoardIntent.play_strategy(seat, card_id, free[0], BoardIntent.PROBE))
	return true


## Whether the card pick `action` opens (its button's handler) would offer
## `card`: the rules list that handler reads has it, and the policy lets it
## be picked for `action` (`_offers_card_pick`). BoardInputRouter's pad play
## asks before it opens the step, so a card the pick would not offer opens
## none.
func offers_hand_play(card: Control, action: CardEnums.ActionType) -> bool:
	if not "card_data" in card:
		return false
	var card_id := str(card.card_data.get("id", ""))
	var by_rules := HandHintBar.compute_hint_actions(int(card.card_data.get("card_type", -1)),
			_find_hand_index_by_id(card_id), _hint_playable_lists(), {action: true})
	return action in by_rules and _offers_card_pick(card_id, action)


func _on_hand_card_selected(card: Control, _visual_index: int) -> void:
	if not waiting_for_card_select:
		return

	_selected_card_data = card.card_data if "card_data" in card else {}
	selected_card_id = _selected_card_data.get("id", "")
	if selected_card_id.is_empty():
		return

	_set_card_highlight(card)

	match pending_action:
		CardEnums.ActionType.PLAY_BATTLE:
			_enter_zone_selection()
		CardEnums.ActionType.PLAY_STRATEGY:
			# 10.5.2.1.3: the player indicates the strategy zone; with one
			# free zone there is nothing to choose.
			var free := _get_current_player().get_empty_strategy_zone_indices()
			if free.size() > 1:
				_enter_strategy_slot_selection(free)
			else:
				_play_selected_strategy(free[0] if not free.is_empty() else -1, &"hand_card")
		CardEnums.ActionType.GAIN_RAGE, CardEnums.ActionType.PLAY_MONSTER, CardEnums.ActionType.INVADE:
			var card_id := selected_card_id
			if _find_hand_index_by_id(card_id) < 0:
				_cancel_selection()
				return
			var intent := BoardIntent.play(_get_current_pid(), pending_action, card_id, -1, &"hand_card")
			if not _submit_intent(intent, _cancel_selection):
				_unpick_card()


func _enter_zone_selection() -> void:
	waiting_for_card_select = false
	waiting_for_zone_select = true
	card_select_prompt.text = tr("STR_GB_SELECT_ZONE")
	var active_pid := _get_current_pid()
	if not is_multiplayer_game and active_pid != local_player_id:
		_temporarily_collapse_opponent_hand()
	else:
		_temporarily_collapse_hand()

	var valid_zones: Array[int] = []
	if turn_manager:
		var state := turn_manager.game_state
		var player := state.get_current_player()
		var opponent := RulesEngine.any_opponent(state, player)
		if not _selected_card_data.is_empty():
			valid_zones = turn_manager.rules_engine.get_valid_zones_for_card(_selected_card_data, player, opponent)
		else:
			valid_zones = turn_manager.rules_engine.get_valid_zones_for_battle_card(player, opponent)
	else:
		var card_id: String = _selected_card_data.get("id", "")
		var zones_data = _client_playable.get("battle_zones", {})
		if zones_data is Dictionary:
			valid_zones.assign(zones_data.get(card_id, []))
		else:
			valid_zones.assign(zones_data)

	_zone_select_valid = valid_zones

	var board := _get_active_player_board()
	if board:
		board.hand_manager.exit_selection_mode()
	_apply_zone_offer()


## The zone step of a battle-card play: lights the valid zones the policy
## lets the card be played into. A click on another valid zone still makes
## its PLAY (`placement_zone_at` hit-tests every valid zone), which the
## policy refuses.
func _apply_zone_offer() -> void:
	var seat := _get_current_pid()
	btn_cancel.disabled = not _policy_allows(BoardIntent.cancel(seat, BoardIntent.PROBE))
	var offered: Array[int] = []
	for zone: int in _zone_select_valid:
		if _policy_allows(BoardIntent.play(seat, CardEnums.ActionType.PLAY_BATTLE, selected_card_id, zone, BoardIntent.PROBE)):
			offered.append(zone)
	var board := _get_active_player_board()
	if board:
		board.highlight_valid_zones(offered)
		for i in range(board.zone_slots.size()):
			var slot: Slot = board.zone_slots[i]
			slot.in_selection_mode = i in offered
			if i in offered:
				slot.accept_cards = true
				if not slot.hover_started.is_connected(_on_zone_hover_clicked):
					slot.hover_started.connect(_on_zone_hover_clicked.bind(i))
	_emit_ctx("card_to_zone", offered, seat)


## The strategy slot step of a strategy play: the free strategy slots of
## the player's own board are the pick targets (BoardInputRouter hands their
## clicks to strategy_pick_intent; the pad sees a "strategy_target" step).
func _enter_strategy_slot_selection(free: Array[int]) -> void:
	waiting_for_card_select = false
	waiting_for_zone_select = true
	_strategy_slot_valid = free
	card_select_prompt.text = tr("STR_GB_SELECT_STRATEGY_ZONE")
	var active_pid := _get_current_pid()
	if not is_multiplayer_game and active_pid != local_player_id:
		_temporarily_collapse_opponent_hand()
	else:
		_temporarily_collapse_hand()
	var board := _get_active_player_board()
	if board:
		board.hand_manager.exit_selection_mode()
	_apply_strategy_slot_offer()


## The strategy slot step: lights the free strategy zones the policy lets
## the card be played into (its PICK_STRATEGY and its PLAY).
func _apply_strategy_slot_offer() -> void:
	var seat := _get_current_pid()
	btn_cancel.disabled = not _policy_allows(BoardIntent.cancel(seat, BoardIntent.PROBE))
	var offered: Array[int] = []
	for idx: int in _strategy_slot_valid:
		if _policy_allows(BoardIntent.pick_strategy(seat, seat, idx, &"play_strategy", BoardIntent.PROBE)) \
				and _policy_allows(BoardIntent.play_strategy(seat, selected_card_id, idx, BoardIntent.PROBE)):
			offered.append(idx)
	var board := _get_active_player_board()
	if board:
		for i in range(board.strategy_slots.size()):
			var slot: Slot = board.strategy_slots[i]
			if slot:
				slot.set_highlighted(i in offered)
				slot.in_selection_mode = i in offered
	_emit_ctx("strategy_target", offered, seat)


## Runs the PICK_STRATEGY of the strategy slot step: plays the selected card
## into slot `strategy_idx`.
func _play_strategy_in_slot(strategy_idx: int) -> void:
	if not waiting_for_zone_select or strategy_idx not in _strategy_slot_valid:
		return
	_play_selected_strategy(strategy_idx, &"strategy_slot")


## Ends the action flow and plays the selected strategy card into strategy
## zone `strategy_idx`.
## Refused, the step it came from stays open: the strategy slot step, or
## the card pick (one free zone), which drops the pick.
func _play_selected_strategy(strategy_idx: int, source: StringName) -> void:
	var card_id := selected_card_id
	if _find_hand_index_by_id(card_id) < 0:
		_cancel_selection()
		return
	var intent := BoardIntent.play_strategy(_get_current_pid(), card_id, strategy_idx, source)
	if not _submit_intent(intent, _cancel_selection) and waiting_for_card_select:
		_unpick_card()


## A refused play from the card pick: the pick stays open, nothing picked.
func _unpick_card() -> void:
	selected_card_id = ""
	_selected_card_data = {}
	_clear_card_highlight()


func _on_zone_hover_clicked(_zone_index: int) -> void:
	if not waiting_for_zone_select:
		return
	pass


func _update_snap_preview() -> void:
	var board := _get_active_player_board()
	if not board:
		return

	var mouse_pos: Vector2 = _drag_card.pointer_position
	var hovered_slot = null # Slot or Control

	# Check zone slots (only the offered targets snap)
	for i in _drag_offered_zones:
		if i < 0 or i >= board.zone_slots.size():
			continue
		var slot: Slot = board.zone_slots[i]
		if slot and Rect2(slot.global_position, slot.size).has_point(mouse_pos):
			hovered_slot = slot
			break

	# Check strategy slots
	if not hovered_slot and _drag_action == CardEnums.ActionType.PLAY_STRATEGY:
		var strategy_idx := _free_strategy_slot_at(board, mouse_pos)
		if strategy_idx in _drag_offered_strategy:
			hovered_slot = board.strategy_slots[strategy_idx]

	# Check rage zone
	if not hovered_slot and _drag_offers_rage and board.rage_display:
		if Rect2(board.rage_display.global_position, board.rage_display.size).has_point(mouse_pos):
			hovered_slot = board.rage_display

	# Check discard zone
	if not hovered_slot and _drag_offers_invade and board.discard_display:
		if Rect2(board.discard_display.global_position, board.discard_display.size).has_point(mouse_pos):
			hovered_slot = board.discard_display

	if hovered_slot == _snap_preview_slot:
		return # No change

	if _snap_preview_slot and hovered_slot != _snap_preview_slot:
		_end_snap_preview()

	if hovered_slot:
		_start_snap_preview(hovered_slot)


## The empty strategy zone whose (shown) slot on `board` is under `pos`,
## else -1: where a dragged strategy card would go.
func _free_strategy_slot_at(board: Control, pos: Vector2) -> int:
	for strategy_idx in _get_current_player().get_empty_strategy_zone_indices():
		var slot: Slot = board.strategy_slots[strategy_idx]
		if slot and slot.visible and Rect2(slot.global_position, slot.size).has_point(pos):
			return strategy_idx
	return -1


func _start_snap_preview(target) -> void:
	_snap_preview_slot = target

	# Compute snap position and scale based on target type
	var target_rect: Rect2
	if target is Slot:
		# Use the slot's content rect (card aspect ratio area) for precise positioning
		var content_rect: Rect2 = target._content_rect
		target_rect = Rect2(target.global_position + content_rect.position, content_rect.size)
	else:
		# For non-slot targets (rage/discard display), use the full control rect
		target_rect = Rect2(target.global_position, target.size)

	# Calculate scale to fit card in the target area (maintain aspect ratio)
	var card_size: Vector2 = _drag_card.size # Base card size (150x210)
	var scale_x := target_rect.size.x / card_size.x
	var scale_y := target_rect.size.y / card_size.y
	var fit_scale := minf(scale_x, scale_y)
	var target_scale := Vector2(fit_scale, fit_scale)

	# Position: center the scaled card within the target rect
	var scaled_size := card_size * fit_scale
	var target_pos := target_rect.position + (target_rect.size - scaled_size) / 2.0

	_drag_card.start_snap_preview(target_pos, target_scale)


func _end_snap_preview() -> void:
	_snap_preview_slot = null
	if _drag_card and _drag_card.is_snap_previewing:
		_drag_card.end_snap_preview()


func _cancel_selection() -> void:
	waiting_for_card_select = false
	waiting_for_zone_select = false
	_emit_ctx("none")
	selected_card_id = ""
	_selected_card_data = {}
	_zone_select_valid = []
	_strategy_slot_valid = []
	action_prompt_panel.visible = false
	btn_confirm.disabled = true
	btn_cancel.disabled = true
	_restore_expanded_hand()
	_restore_expanded_opponent_hand()

	_card_pick_hand = null
	for board in _board.player_boards:
		if board and board.hand_manager:
			board.hand_manager.exit_selection_mode()
		if board:
			board.clear_highlights()
			for slot in board.strategy_slots:
				if slot:
					slot.in_selection_mode = false
			for slot in board.zone_slots:
				slot.in_selection_mode = false
				if slot.hover_started.is_connected(_on_zone_hover_clicked):
					slot.hover_started.disconnect(_on_zone_hover_clicked)


func _update_action_buttons(valid_actions: Array) -> void:
	_confirming_pass = false
	_buttons_offered = true
	_rules_valid_actions = valid_actions.duplicate()
	btn_invade.text = tr("STR_GB_INVADE")
	btn_end_main.visible = true
	btn_confirm.disabled = true
	btn_cancel.disabled = true
	action_prompt_panel.visible = false
	_apply_button_policy_allows()


## The action buttons the rules' valid actions enable, narrowed to those
## whose press the policy allows (End Main: the END_MAIN or BEGIN_END_MAIN
## it makes). Re-applied by `refresh_offers`.
func _apply_button_policy_allows() -> void:
	var seat := _get_current_pid()
	var buttons := {
		CardEnums.ActionType.PLAY_BATTLE: btn_play_battle,
		CardEnums.ActionType.PLAY_STRATEGY: btn_play_strategy,
		CardEnums.ActionType.GAIN_RAGE: btn_gain_rage,
		CardEnums.ActionType.PLAY_MONSTER: btn_play_monster,
		CardEnums.ActionType.INVADE: btn_invade,
	}
	for action: CardEnums.ActionType in buttons:
		var btn: Button = buttons[action]
		btn.disabled = action not in _rules_valid_actions \
				or not _policy_allows(BoardIntent.begin_action(seat, action, BoardIntent.PROBE))
	btn_end_main.disabled = not _policy_allows(_end_main_probe())
	# Redraw FAB icons to reflect enabled/disabled state
	if _fab_container:
		for btn: Button in _fab_action_btns:
			btn.queue_redraw()
	action_buttons_changed.emit()


func _disable_all_buttons() -> void:
	_buttons_offered = false
	btn_play_battle.disabled = true
	btn_play_strategy.disabled = true
	btn_gain_rage.disabled = true
	btn_play_monster.disabled = true
	btn_invade.disabled = true
	btn_end_main.disabled = true
	btn_confirm.disabled = true
	btn_cancel.disabled = true
	if _fab_container:
		for btn: Button in _fab_action_btns:
			btn.queue_redraw()
	action_buttons_changed.emit()


func _get_active_player_board() -> Control:
	return _board.board_for(_get_current_pid())


func _hand_indices_to_visual(hand_indices: Array[int], board: Control, player_id: int = -1) -> Array[int]:
	var player := _get_player_state(player_id) if player_id >= 0 else _get_current_player()
	var visual: Array[int] = []
	var cards: Array[Control] = board.hand_manager.get_cards()
	for hand_idx in hand_indices:
		if hand_idx >= player.hand.size():
			continue
		var card_id: String = player.hand[hand_idx].get("id", "")
		for j in range(cards.size()):
			if "card_data" in cards[j] and cards[j].card_data.get("id") == card_id:
				visual.append(j)
				break
	return visual


func _find_hand_index_by_id(card_id: String) -> int:
	var player := _get_current_player()
	for i in range(player.hand.size()):
		if player.hand[i].get("id") == card_id:
			return i
	return -1


## Actions the hovered hand card can take right now — drives the gamepad
## hand-hint cluster (HandHintBar). Empty unless the local side is awaiting
## a main-phase action with nothing pending (mirrors the guards of the
## _on_*_pressed handlers; the button-enabled map encodes valid_actions).
func hand_card_hint_actions(card: Control) -> Array[int]:
	if card == null or not "card_data" in card:
		return []
	if _action_pending or _awaiting_confirmation or _confirming_pass \
			or waiting_for_card_select or waiting_for_zone_select:
		return []
	if not NetworkManager.is_local_player_turn(_get_current_pid()):
		return []
	var card_data: Dictionary = card.card_data
	var card_id := str(card_data.get("id", ""))
	var logical := _find_hand_index_by_id(card_id)
	var actions := HandHintBar.compute_hint_actions(
		int(card_data.get("card_type", -1)), logical, _hint_playable_lists(), {
			CardEnums.ActionType.PLAY_BATTLE: not btn_play_battle.disabled,
			CardEnums.ActionType.PLAY_STRATEGY: not btn_play_strategy.disabled,
			CardEnums.ActionType.PLAY_MONSTER: not btn_play_monster.disabled,
			CardEnums.ActionType.GAIN_RAGE: not btn_gain_rage.disabled,
			CardEnums.ActionType.INVADE: not btn_invade.disabled,
		})
	# Offer narrowing: only the plays the policy lets this card be picked
	# (and, where the pick commits, played) for — what the card pick offers.
	var offered: Array[int] = []
	for action: int in actions:
		if _offers_card_pick(card_id, action):
			offered.append(action)
	return offered


## The five playable-index lists (logical hand indices) — rules engine on
## the host/solo side, the synced _client_playable snapshot on clients.
func _hint_playable_lists() -> Dictionary:
	if turn_manager:
		var state := turn_manager.game_state
		var player := state.get_current_player()
		var opponent := RulesEngine.any_opponent(state, player)
		var rules := turn_manager.rules_engine
		return {
			"battle": rules.get_playable_battle_cards(player, opponent),
			"strategy": rules.get_playable_strategy_cards(player),
			"monster": rules.get_playable_monsters(player),
			"rage": rules.get_monster_cards_for_rage(player),
			"invade": rules.get_discardable_cards_for_invade(player, opponent),
		}
	return {
		"battle": _client_playable.get("battle_cards", []),
		"strategy": _client_playable.get("strategy_cards", []),
		"monster": _client_playable.get("monster_cards", []),
		"rage": _client_playable.get("rage_cards", []),
		"invade": _client_playable.get("invade_cards", []),
	}


## The staging intent a drag pickup of `card` from `hand` makes (a
## PICK_HAND_CARD with no action and no prompt, source `drag`), or null when
## the board offers no drag play now — the card then only reorders the fan.
func drag_pick_intent(hand: CardManager, card: Control) -> BoardIntent:
	if _action_pending:
		return null
	if waiting_for_card_select or waiting_for_zone_select:
		return null
	if not NetworkManager.is_local_player_turn(_get_current_pid()):
		return null
	var card_data: Dictionary = card.card_data if "card_data" in card else {}
	if card_data.is_empty():
		return null
	var board := _get_active_player_board()
	if not board or board.hand_manager != hand:
		return null
	return BoardIntent.pick_hand_card(_get_current_pid(), card_data.get("id", ""), -1, &"", &"drag")


## A drag pickup the router let through: find where the card may be dropped
## (zones, strategy slots, the rage and discard displays) and light them.
func _begin_drag(card: Control) -> void:
	var card_data: Dictionary = card.card_data
	var player := _get_current_player()
	var board := _get_active_player_board()
	var card_type = card_data.get("card_type", -1)
	_drag_card = card
	_drag_valid_zones = []
	_drag_action = CardEnums.ActionType.PASS
	_drag_can_rage = false
	_drag_can_invade = false
	_snap_preview_slot = null

	if card_type == CardEnums.CardType.BATTLE:
		var card_id: String = card_data.get("id", "")
		var hand_idx := _find_hand_index_by_id(card_id)
		if hand_idx >= 0:
			var playable_battle: Array[int] = []
			var valid_zones: Array[int] = []
			if turn_manager:
				var opponent := RulesEngine.any_opponent(turn_manager.game_state, player)
				playable_battle = turn_manager.rules_engine.get_playable_battle_cards(player, opponent)
				valid_zones = turn_manager.rules_engine.get_valid_zones_for_card(card_data, player, opponent)
			else:
				playable_battle.assign(_client_playable.get("battle_cards", []))
				var zones_data = _client_playable.get("battle_zones", {})
				if zones_data is Dictionary:
					valid_zones.assign(zones_data.get(card_id, []))
				else:
					valid_zones.assign(zones_data)
			if hand_idx in playable_battle:
				_drag_valid_zones = valid_zones
				_drag_action = CardEnums.ActionType.PLAY_BATTLE

	elif card_type == CardEnums.CardType.MONSTER:
		var card_id: String = card_data.get("id", "")
		var hand_idx := _find_hand_index_by_id(card_id)
		if hand_idx >= 0:
			# Check if this monster can be played onto the current monster
			var playable_monsters: Array[int] = []
			if turn_manager:
				playable_monsters = turn_manager.rules_engine.get_playable_monsters(player)
			else:
				playable_monsters.assign(_client_playable.get("monster_cards", []))
			if hand_idx in playable_monsters:
				var monster_zone_idx: int = player.monster_zone - 1
				if monster_zone_idx >= 0 and monster_zone_idx < 8:
					_drag_valid_zones = [monster_zone_idx]
					_drag_action = CardEnums.ActionType.PLAY_MONSTER
			# Any monster card can also be discarded for rage
			var rage_cards: Array[int] = []
			if turn_manager:
				rage_cards = turn_manager.rules_engine.get_monster_cards_for_rage(player)
			else:
				rage_cards.assign(_client_playable.get("rage_cards", []))
			if hand_idx in rage_cards:
				_drag_can_rage = true

	elif card_type == CardEnums.CardType.STRATEGY:
		var card_id: String = card_data.get("id", "")
		var hand_idx := _find_hand_index_by_id(card_id)
		if hand_idx >= 0:
			var playable_strategy: Array[int] = []
			if turn_manager:
				playable_strategy = turn_manager.rules_engine.get_playable_strategy_cards(player)
			else:
				playable_strategy.assign(_client_playable.get("strategy_cards", []))
			if hand_idx in playable_strategy:
				_drag_action = CardEnums.ActionType.PLAY_STRATEGY

	# Any card with invasion_icon > 0 can be discarded for invasion
	if card_data.get("invasion_icon", 0) > 0:
		var card_id: String = card_data.get("id", "")
		var hand_idx := _find_hand_index_by_id(card_id)
		if hand_idx >= 0:
			var invade_cards: Array[int] = []
			if turn_manager:
				invade_cards = turn_manager.rules_engine.get_discardable_cards_for_invade(player,
						RulesEngine.any_opponent(turn_manager.game_state, player))
			else:
				invade_cards.assign(_client_playable.get("invade_cards", []))
			if hand_idx in invade_cards:
				_drag_can_invade = true

	_offer_drag_targets(board, str(card_data.get("id", "")))
	if not _drag_offered_zones.is_empty():
		board.highlight_valid_zones(_drag_offered_zones)
	for strategy_idx: int in _drag_offered_strategy:
		board.strategy_slots[strategy_idx].set_highlighted(true)
	if _drag_offers_rage:
		board.highlight_rage_zone(true)
	if _drag_offers_invade:
		board.highlight_discard_zone(true)

	var active_pid := _get_current_pid()
	if not is_multiplayer_game and active_pid != local_player_id:
		_temporarily_collapse_opponent_hand()
	else:
		_temporarily_collapse_hand()


## The drop targets of the drag of `card_id` the policy lets it be played
## on: its PLAY there is allowed.
func _offer_drag_targets(board: Control, card_id: String) -> void:
	_clear_drag_policy_allows()
	var seat := _get_current_pid()
	for zone: int in _drag_valid_zones:
		var play_zone := -1 if _drag_action == CardEnums.ActionType.PLAY_MONSTER else zone
		if _policy_allows(BoardIntent.play(seat, _drag_action, card_id, play_zone, BoardIntent.PROBE)):
			_drag_offered_zones.append(zone)
	if _drag_action == CardEnums.ActionType.PLAY_STRATEGY:
		# The slots PlayerBoard.highlight_strategy_zones lights: empty ones.
		for strategy_idx: int in range(board.strategy_slots.size()):
			var slot: Slot = board.strategy_slots[strategy_idx]
			if slot and not slot.has_card() \
					and _policy_allows(BoardIntent.play_strategy(seat, card_id, strategy_idx, BoardIntent.PROBE)):
				_drag_offered_strategy.append(strategy_idx)
	_drag_offers_rage = _drag_can_rage and _policy_allows(
			BoardIntent.play(seat, CardEnums.ActionType.GAIN_RAGE, card_id, -1, BoardIntent.PROBE))
	_drag_offers_invade = _drag_can_invade and _policy_allows(
			BoardIntent.play(seat, CardEnums.ActionType.INVADE, card_id, -1, BoardIntent.PROBE))


func _clear_drag_policy_allows() -> void:
	_drag_offered_zones = []
	_drag_offered_strategy = []
	_drag_offers_rage = false
	_drag_offers_invade = false


## The drag of `card` ended at `drop_position` (BoardInputRouter): a drop
## on a target the drag may play it on by the rules submits that PLAY
## through the router; anywhere else, or when the policy refuses the PLAY
## (an unlit target), the hand fan takes it back (a reorder).
func drop_dragged_card(card: Control, drop_position: Vector2) -> void:
	_end_snap_preview()
	var board := _get_active_player_board()
	if board:
		board.clear_highlights()
	var intent: BoardIntent = null
	if board and _drag_card == card:
		intent = _drop_intent(board, card, drop_position)
	# A battle or monster card dropped on a zone stays there while it plays.
	var into_zone: bool = intent != null and (intent.zone >= 0
			or intent.action == CardEnums.ActionType.PLAY_MONSTER)
	if intent:
		board.hand_manager.drop_handled = true
		if into_zone:
			card.is_locked_in_zone = true
	_drag_card = null
	_drag_valid_zones = []
	_drag_can_rage = false
	_drag_can_invade = false
	_clear_drag_policy_allows()
	_restore_expanded_hand()
	_restore_expanded_opponent_hand()
	if intent == null:
		return
	if not _submit_intent(intent):
		# Refused: the hand fan takes the card back.
		board.hand_manager.drop_handled = false
		card.is_locked_in_zone = false


## The PLAY dropping `card` at `drop_position` makes: the first rules target
## of the drag (lit or not — the policy judges the PLAY) that contains the
## point, in the order rage display, discard display, free visible strategy
## slot / zone; null for none.
func _drop_intent(board: Control, card: Control, drop_position: Vector2) -> BoardIntent:
	var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
	if _find_hand_index_by_id(card_id) < 0:
		return null
	var seat := _get_current_pid()
	if _drag_can_rage and board.rage_display \
			and Rect2(board.rage_display.global_position, board.rage_display.size).has_point(drop_position):
		return BoardIntent.play(seat, CardEnums.ActionType.GAIN_RAGE, card_id, -1, &"drag")
	if _drag_can_invade and board.discard_display \
			and Rect2(board.discard_display.global_position, board.discard_display.size).has_point(drop_position):
		return BoardIntent.play(seat, CardEnums.ActionType.INVADE, card_id, -1, &"drag")
	# Strategy cards go into the free strategy slot they are dropped on
	# (10.5.2.1.3).
	if _drag_action == CardEnums.ActionType.PLAY_STRATEGY:
		var strategy_idx := _free_strategy_slot_at(board, drop_position)
		if strategy_idx < 0:
			return null
		return BoardIntent.play_strategy(seat, card_id, strategy_idx, &"drag")
	for i in _drag_valid_zones:
		var slot: Slot = board.zone_slots[i]
		if Rect2(slot.global_position, slot.size).has_point(drop_position):
			var zone := -1 if _drag_action == CardEnums.ActionType.PLAY_MONSTER else i
			return BoardIntent.play(seat, _drag_action, card_id, zone, &"drag")
	return null


func _set_card_highlight(card: Control) -> void:
	_clear_card_highlight()
	if card and card.has_method("set_highlight"):
		card.set_highlight(true)
		_highlighted_card = card


func _clear_card_highlight() -> void:
	if _highlighted_card and is_instance_valid(_highlighted_card) and _highlighted_card.has_method("set_highlight"):
		_highlighted_card.set_highlight(false)
	_highlighted_card = null


## Base id of the resolving effect's source card ("" when no effect is
## active — e.g. turn-flow prompts — or on the multiplayer client, which
## receives the id via the prompt RPC instead).
func _get_effect_source_id() -> String:
	if turn_manager == null:
		return ""
	var summary: Dictionary = turn_manager.action_handler.effect_handler.check_timing.get_active_effect_summary()
	return summary.get("card_id", "")


func _on_hand_discard_requested(player_id: int, discard_count: int) -> void:
	if _session.is_automated_seat(player_id):
		return
	var source_id := _get_effect_source_id()
	if is_multiplayer_game and player_id != local_player_id:
		_flush_broadcast()
		_pending_interaction = {"method": "hand_discard", "args": [discard_count, source_id], "player": player_id}
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == player_id:
				RpcLogger.log_send("hand_discard_requested", 4)
				_sync._rpc_hand_discard_requested.rpc_id(peer_id, discard_count, source_id)
		return
	_play_action_required_if_not_turn_player(player_id)
	_show_hand_discard_selection(player_id, discard_count, source_id)


func _show_hand_discard_selection(player_id: int, discard_count: int, source_id: String = "") -> void:
	_discard_selecting = true
	_discard_player_id = player_id
	_discard_count = discard_count
	_discard_selected_cards.clear()

	# Flip target player's hand face-up so they can see their cards
	var board: Control = _board.board_for(player_id)
	board.set_hand_face_down(false)

	_discard_hand = _board.hand_for(player_id)

	_disable_all_buttons()
	card_select_prompt.text = tr("STR_GB_SELECT_DISCARD_FMT").replace("{N}", str(discard_count))
	action_prompt_panel.visible = true
	_show_prompt_previews(source_id, "")
	btn_confirm.disabled = true
	_apply_discard_offer()


## The hand discard prompt: every hand card whose pick the policy allows is
## selectable; Confirm once the count is picked and the answer allowed.
func _apply_discard_offer() -> void:
	var all_indices: Array[int] = []
	var offered: Array[int] = []
	for i in range(_discard_hand.managed_cards.size()):
		all_indices.append(i)
		var card: Control = _discard_hand.managed_cards[i]
		var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
		if card in _discard_selected_cards or _policy_allows(BoardIntent.toggle_hand_pick(
				_discard_player_id, &"hand_discard", card_id, BoardIntent.PROBE)):
			offered.append(i)
	_enter_hand_selection(_discard_hand, all_indices, offered)
	if not _discard_selected_cards.is_empty():
		_update_discard_confirm()
	_emit_ctx("hand_discard", offered, -1, _discard_player_id)


## Confirm of the hand discard prompt: enabled once the count is picked and
## the policy allows that answer (re-checked on every pick; the prompt opens
## with it disabled).
func _update_discard_confirm() -> void:
	if _discard_selected_cards.size() < _discard_count:
		btn_confirm.disabled = true
		return
	var probe := _answer_probe(_discard_player_id, &"hand_discard")
	probe.value = _discard_selected_ids()
	btn_confirm.disabled = not _policy_allows(probe)


func _discard_selected_ids() -> Array[String]:
	var card_ids: Array[String] = []
	for card in _discard_selected_cards:
		if "card_data" in card:
			card_ids.append(card.card_data.get("id", ""))
	return card_ids


func _on_discard_card_selected(card: Control, _index: int) -> void:
	if not _discard_selecting:
		return

	# Toggle selection: if already selected, deselect; otherwise select
	if card in _discard_selected_cards:
		_discard_selected_cards.erase(card)
		card.modulate = Color.WHITE
	else:
		if _discard_selected_cards.size() < _discard_count:
			_discard_selected_cards.append(card)
			card.modulate = Color(1.0, 0.5, 0.5, 1.0)

	# Update prompt and confirm button
	var remaining: int = _discard_count - _discard_selected_cards.size()
	if remaining > 0:
		card_select_prompt.text = tr("STR_GB_SELECT_MORE_DISCARD_FMT").replace("{N}", str(remaining))
	else:
		card_select_prompt.text = tr("STR_GB_PRESS_CONFIRM_DISCARD")
		btn_confirm.text = tr("STR_GB_CONFIRM")
	_update_discard_confirm()


func _confirm_hand_discard() -> void:
	# The selected cards by id; the router resolves their hand indices.
	var card_ids := _discard_selected_ids()
	if is_multiplayer_game and _discard_player_id != local_player_id:
		_close_hand_discard()
		return
	var intent := BoardIntent.answer(_discard_player_id, &"hand_discard", &"confirm_button")
	intent.value = card_ids
	_submit_intent(intent, _close_hand_discard)


## Ends the hand discard prompt (its answer was accepted).
func _close_hand_discard() -> void:
	var hand_mgr: CardManager = _board.hand_for(_discard_player_id)
	# Reset visual state
	for card in _discard_selected_cards:
		card.modulate = Color.WHITE
	_discard_selected_cards.clear()
	_discard_selecting = false

	hand_mgr.exit_selection_mode()
	_discard_hand = null
	action_prompt_panel.visible = false
	btn_confirm.disabled = true
	_cleanup_prompt_previews()
	_emit_ctx("none")

	# Restore hand visibility
	_update_hand_visibility(_get_current_pid())


func _force_cleanup_discard_selection() -> void:
	## Emergency cleanup of discard selection state (e.g. when receiving new action context).
	for card in _discard_selected_cards:
		if is_instance_valid(card):
			card.modulate = Color.WHITE
	_discard_selected_cards.clear()
	_discard_selecting = false
	_discard_player_id = -1
	_discard_count = 0

	_discard_hand = null
	for hand_mgr in _board.player_hands:
		hand_mgr.exit_selection_mode()

	action_prompt_panel.visible = false
	btn_confirm.disabled = true
	_cleanup_prompt_previews()
	_emit_ctx("none")

	_update_hand_visibility(_get_current_pid())


func _on_hand_card_selection_requested(player_id: int, valid_indices: Array[int], prompt: String, allow_skip: bool) -> void:
	if _session.is_automated_seat(player_id):
		return
	var source_id := _get_effect_source_id()
	if is_multiplayer_game and player_id != local_player_id:
		_flush_broadcast()
		var indices_json := JSON.stringify(valid_indices)
		_pending_interaction = {"method": "hand_card_selection", "args": [indices_json, prompt, allow_skip, source_id], "player": player_id}
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == player_id:
				RpcLogger.log_send("hand_card_selection_requested", indices_json.length() + prompt.length() + 1)
				_sync._rpc_hand_card_selection_requested.rpc_id(peer_id, indices_json, prompt, allow_skip, source_id)
		return
	_play_action_required_if_not_turn_player(player_id)
	_show_hand_card_selection(player_id, valid_indices, prompt, allow_skip, source_id)


func _show_hand_card_selection(player_id: int, valid_indices: Array[int], prompt: String, allow_skip: bool, source_id: String = "") -> void:
	_hand_card_selecting = true
	_hand_card_player_id = player_id
	_hand_card_allow_skip = allow_skip

	# Flip target player's hand face-up so they can see their cards
	var board: Control = _board.board_for(player_id)
	board.set_hand_face_down(false)

	# Translate player.hand indices to visual managed_cards indices
	_hand_card_valid = _hand_indices_to_visual(valid_indices, board, player_id)
	_hand_pick_hand = _board.hand_for(player_id)

	_disable_all_buttons()
	card_select_prompt.text = _resolve_translated_text(prompt)
	action_prompt_panel.visible = true
	_show_prompt_previews(source_id, "")

	if allow_skip:
		btn_confirm.text = tr("STR_GB_SKIP")
	_apply_hand_card_offer()


## The hand card selection prompt: the valid cards whose pick (and the
## answer it makes) the policy allows, and Skip when allowed.
func _apply_hand_card_offer() -> void:
	var seat := _hand_card_player_id
	var offered: Array[int] = []
	for visual: int in _hand_card_valid:
		if visual >= _hand_pick_hand.managed_cards.size():
			continue
		var card: Control = _hand_pick_hand.managed_cards[visual]
		var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
		var answer := _answer_probe(seat, &"hand_card_selection")
		answer.card_id = card_id
		if _policy_allows(BoardIntent.pick_hand_card(seat, card_id, -1, &"hand_card_selection", BoardIntent.PROBE)) \
				and _policy_allows(answer):
			offered.append(visual)
	_enter_hand_selection(_hand_pick_hand, _hand_card_valid, offered)
	btn_confirm.disabled = not (_hand_card_allow_skip
			and _policy_allows(_answer_probe(seat, &"hand_card_selection")))
	_emit_ctx("hand_select", offered, -1, seat)


func _on_hand_card_clicked(card: Control, _index: int) -> void:
	if not _hand_card_selecting:
		return

	# Single-select: find the hand index and resolve immediately
	var hand_mgr: CardManager = _board.hand_for(_hand_card_player_id)
	# Named by id; the router resolves the hand index (-1 when not found).
	var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""

	if is_multiplayer_game and _hand_card_player_id != local_player_id:
		_cleanup_hand_card_selection(hand_mgr)
		return
	var intent := BoardIntent.answer(_hand_card_player_id, &"hand_card_selection", &"hand_card")
	intent.card_id = card_id
	_submit_intent(intent, _cleanup_hand_card_selection.bind(hand_mgr))


func _skip_hand_card_selection() -> void:
	var hand_mgr: CardManager = _board.hand_for(_hand_card_player_id)
	if is_multiplayer_game and _hand_card_player_id != local_player_id:
		_cleanup_hand_card_selection(hand_mgr)
		return
	_submit_intent(BoardIntent.answer(_hand_card_player_id, &"hand_card_selection", &"skip"),
			_cleanup_hand_card_selection.bind(hand_mgr))


func _cleanup_hand_card_selection(hand_mgr: CardManager) -> void:
	_hand_card_selecting = false
	_emit_ctx("none")
	hand_mgr.exit_selection_mode()
	_hand_pick_hand = null
	action_prompt_panel.visible = false
	btn_confirm.text = tr("STR_GB_CONFIRM")
	btn_confirm.disabled = true
	_cleanup_prompt_previews()
	_update_hand_visibility(_get_current_pid())


func _on_zone_target_requested(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, _max_rank: int = -1) -> void:
	# A PICK_ANY pick answered on a lit card (OpponentChoiceAsk): that card
	# answers this zone prompt too, as a click on it would. Taken (and so
	# forgotten) on every path, used only by the local prompt below.
	var pre_pick := OpponentChoiceAsk.pre_pick_zone(_board.asks.take_handed(), target_player_id, valid_zones)
	if _session.is_automated_seat(player_id):
		return
	# Base id of the card being placed ("" for zone-only prompts like destroy).
	var card_id := ""
	if turn_manager:
		card_id = turn_manager.action_handler.effect_handler.zone_target_card_id
	var source_id := _get_effect_source_id()
	if is_multiplayer_game and player_id != local_player_id:
		_flush_broadcast()
		var zones_json := JSON.stringify(valid_zones)
		_pending_interaction = {"method": "zone_target", "args": [target_player_id, zones_json, prompt, allow_skip, card_id, source_id], "player": player_id}
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == player_id:
				RpcLogger.log_send("zone_target_requested", 4 + zones_json.length() + prompt.length() + 1)
				_sync._rpc_zone_target_requested.rpc_id(peer_id, target_player_id, zones_json, prompt, allow_skip, card_id, source_id)
		return
	_show_zone_target_selection(player_id, target_player_id, valid_zones, prompt, allow_skip, card_id, source_id)
	# Deferred: out of the engine's resolve call.
	if pre_pick >= 0:
		_board.input_router.zone_slot_clicked.call_deferred(target_player_id, pre_pick)


func _show_zone_target_selection(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool = false, card_id: String = "", source_id: String = "") -> void:
	_zone_target_selecting = true
	_zone_target_player_id = player_id
	_zone_target_board_pid = target_player_id
	_zone_target_valid_zones = valid_zones
	_zone_target_allow_skip = allow_skip

	_disable_all_buttons()
	card_select_prompt.text = _resolve_translated_text(prompt)
	action_prompt_panel.visible = true

	_show_prompt_previews(source_id, card_id)

	if allow_skip:
		btn_confirm.text = tr("STR_GB_SKIP")
	_apply_zone_target_offer()


## The zone target prompt: lights the valid zones whose pick (and answer)
## the policy allows, and Skip when allowed.
func _apply_zone_target_offer() -> void:
	var seat := _zone_target_player_id
	var board_pid := _zone_target_board_pid
	var offered: Array[int] = []
	for zone: int in _zone_target_valid_zones:
		var answer := _answer_probe(seat, &"zone_target")
		answer.zone = zone
		answer.board_pid = board_pid
		if _policy_allows(BoardIntent.pick_zone(seat, board_pid, zone, &"zone_target", BoardIntent.PROBE)) \
				and _policy_allows(answer):
			offered.append(zone)
	var skip := _answer_probe(seat, &"zone_target")
	skip.board_pid = board_pid
	btn_confirm.disabled = not (_zone_target_allow_skip and _policy_allows(skip))
	# Highlight valid zones on the target player's board
	var board: Control = _board.board_for(board_pid)
	board.highlight_valid_zones(offered)
	for i in range(board.zone_slots.size()):
		var slot: Slot = board.zone_slots[i]
		if slot:
			slot.in_selection_mode = i in offered
	_emit_ctx("zone_target", offered, board_pid)


func _on_zone_target_slot_clicked(zone_num: int, _pid: int) -> void:
	if not _zone_target_selecting:
		return
	var zone_idx: int = zone_num - 1
	if zone_idx not in _zone_target_valid_zones:
		return
	_finish_zone_target(zone_idx)


func _skip_zone_target() -> void:
	_finish_zone_target(-1)


## Answers the zone target prompt with `zone_idx` (-1 = skip); the prompt
## closes once the policy accepts the answer.
func _finish_zone_target(zone_idx: int) -> void:
	var intent := BoardIntent.answer(_zone_target_player_id, &"zone_target",
			&"zone_slot" if zone_idx >= 0 else &"skip")
	intent.zone = zone_idx
	intent.board_pid = _zone_target_board_pid
	_submit_intent(intent, _close_zone_target)


func _close_zone_target() -> void:
	# Clean up UI
	var board: Control = _board.board_for(_zone_target_board_pid)
	board.clear_highlights()
	for i in range(board.zone_slots.size()):
		var slot: Slot = board.zone_slots[i]
		if slot:
			slot.in_selection_mode = false

	_zone_target_selecting = false
	_zone_target_allow_skip = false
	action_prompt_panel.visible = false
	btn_confirm.disabled = true
	_cleanup_prompt_previews()
	_emit_ctx("none")


func _on_zones_target_requested(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, constraints: Dictionary = {}) -> void:
	if _session.is_automated_seat(player_id):
		return
	var source_id := _get_effect_source_id()
	if is_multiplayer_game and player_id != local_player_id:
		_flush_broadcast()
		var zones_json := JSON.stringify(valid_zones)
		var constraints_json := ZoneSelectConstraints.to_json(constraints)
		_pending_interaction = {"method": "zones_target", "args": [target_player_id, zones_json, count, up_to, prompt, source_id, constraints_json], "player": player_id}
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == player_id:
				RpcLogger.log_send("zones_target_requested", 4 + zones_json.length() + prompt.length() + constraints_json.length() + 2)
				_sync._rpc_zones_target_requested.rpc_id(peer_id, target_player_id, zones_json, count, up_to, prompt, source_id, constraints_json)
		return
	_show_zones_target_selection(player_id, target_player_id, valid_zones, count, up_to, prompt, source_id, constraints)


func _show_zones_target_selection(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, source_id: String = "", constraints: Dictionary = {}) -> void:
	_zones_target_selecting = true
	_zones_target_player_id = player_id
	_zones_target_board_pid = target_player_id
	_zones_target_valid_zones = valid_zones
	_zones_target_count = count
	_zones_target_up_to = up_to
	_zones_target_selected = []
	_zones_target_prompt = _resolve_translated_text(prompt)
	_zones_target_constraints = constraints

	_disable_all_buttons()
	action_prompt_panel.visible = true

	_show_prompt_previews(source_id, "")
	_apply_zones_target_offer()


## The multi-zone prompt: lights the valid zones whose toggle the policy
## allows; Confirm also asks the policy about the answer.
func _apply_zones_target_offer() -> void:
	var offered := _zones_target_offered()
	# Highlight valid zones on the target player's board
	var board: Control = _board.board_for(_zones_target_board_pid)
	board.highlight_valid_zones(offered)
	for i in range(board.zone_slots.size()):
		var slot: Slot = board.zone_slots[i]
		if slot:
			slot.in_selection_mode = i in offered
	_refresh_zones_target_highlights()
	_update_zones_target_confirm()
	_emit_ctx("zones_target", offered, _zones_target_board_pid)


func _zones_target_offered() -> Array[int]:
	var offered: Array[int] = []
	for zone: int in _zones_target_valid_zones:
		if _policy_allows(BoardIntent.toggle_zone_pick(_zones_target_player_id, &"zones_target",
				_zones_target_board_pid, zone, BoardIntent.PROBE)):
			offered.append(zone)
	return offered


func _on_zones_target_slot_clicked(zone_num: int, _pid: int) -> void:
	if not _zones_target_selecting:
		return
	var zone_idx: int = zone_num - 1
	if zone_idx not in _zones_target_valid_zones:
		return
	var board: Control = _board.board_for(_zones_target_board_pid)
	var slot: Slot = board.zone_slots[zone_idx]
	if zone_idx in _zones_target_selected:
		_zones_target_selected.erase(zone_idx)
		slot.set_selected(false)
		# Lowest-first: unmarking a low pick also unmarks the higher picks
		# that depended on it.
		var kept: Array = ZoneSelectConstraints.prune(_zones_target_constraints, _zones_target_selected)
		for z in _zones_target_selected.duplicate():
			if z not in kept:
				_zones_target_selected.erase(z)
				board.zone_slots[z].set_selected(false)
	elif _zones_target_selected.size() < _zones_target_count \
			and ZoneSelectConstraints.can_add(_zones_target_constraints, _zones_target_selected, zone_idx):
		_zones_target_selected.append(zone_idx)
		slot.set_selected(true)
	# At-cap (count, rank budget, or not-yet-lowest rank) clicks on unselected
	# zones are ignored — unselect one first.
	_refresh_zones_target_highlights()
	_update_zones_target_confirm()


func _refresh_zones_target_highlights() -> void:
	## Lowest-first prompts glow only the zones pickable right now (blue);
	## picks show red via set_selected. Other prompts keep the static
	## all-valid highlight set when the prompt opened.
	if not ZoneSelectConstraints.has_lowest_first(_zones_target_constraints):
		return
	var board: Control = _board.board_for(_zones_target_board_pid)
	var pickable: Array[int] = []
	if _zones_target_selected.size() < _zones_target_count:
		for z in _zones_target_offered():
			if z not in _zones_target_selected \
					and ZoneSelectConstraints.can_add(_zones_target_constraints, _zones_target_selected, z):
				pickable.append(z)
	board.highlight_valid_zones(pickable)


func _update_zones_target_confirm() -> void:
	var status: String
	if ZoneSelectConstraints.has_budget(_zones_target_constraints):
		status = tr("STR_GB_RANK_TOTAL_FMT") \
			.replace("{N}", str(ZoneSelectConstraints.total(_zones_target_constraints, _zones_target_selected))) \
			.replace("{MAX}", str(ZoneSelectConstraints.budget(_zones_target_constraints)))
	else:
		status = tr("STR_GB_SELECTED_FMT") \
			.replace("{N}", str(_zones_target_selected.size())) \
			.replace("{MAX}", str(_zones_target_count))
	card_select_prompt.text = _zones_target_prompt + "\n" + status
	btn_confirm.text = tr("STR_GB_CONFIRM")
	var answer := _answer_probe(_zones_target_player_id, &"zones_target")
	answer.board_pid = _zones_target_board_pid
	answer.value = _zones_target_selected.duplicate()
	btn_confirm.disabled = (not _zones_target_up_to
			and _zones_target_selected.size() != _zones_target_count) or not _policy_allows(answer)


## Answers the multi-zone prompt with the picks; the prompt closes once the
## policy accepts the answer.
func _finish_zones_target() -> void:
	var intent := BoardIntent.answer(_zones_target_player_id, &"zones_target", &"confirm_button")
	intent.board_pid = _zones_target_board_pid
	intent.value = _zones_target_selected.duplicate()
	_submit_intent(intent, _close_zones_target)


func _close_zones_target() -> void:
	# Clean up UI
	var board: Control = _board.board_for(_zones_target_board_pid)
	board.clear_highlights()
	for i in range(board.zone_slots.size()):
		var slot: Slot = board.zone_slots[i]
		if slot:
			slot.in_selection_mode = false

	_zones_target_selecting = false
	_zones_target_valid_zones = []
	_zones_target_count = 0
	_zones_target_up_to = false
	_zones_target_selected = []
	_zones_target_prompt = ""
	_zones_target_constraints = {}
	action_prompt_panel.visible = false
	btn_confirm.disabled = true
	_cleanup_prompt_previews()
	_emit_ctx("none")


## Small previews above the helper text: the resolving effect's source card
## and/or the card being placed (both off-screen otherwise). When both show,
## the source sits on the LEFT with an "Effect source" caption and the card
## being placed on the RIGHT. Hover mirrors either to the big right-side
## preview; click/tap zooms. Identical ids collapse to a single preview.
func _show_prompt_previews(source_id: String, placed_id: String) -> void:
	_cleanup_prompt_previews()
	if source_id == placed_id:
		source_id = ""
	var source_ok := not source_id.is_empty() and not _resolve_choice_card(source_id).is_empty()
	var placed_ok := not placed_id.is_empty() and not _resolve_choice_card(placed_id).is_empty()
	if not source_ok and not placed_ok:
		return

	var row := HBoxContainer.new()
	row.name = "PromptPreviews"
	row.add_theme_constant_override("separation", 8)
	row.z_index = 56
	# Hidden until the deferred positioner pins it (no top-left flash)
	row.visible = false
	if source_ok:
		var source_card := _make_card_preview(source_id, ZONE_PREVIEW_SIZE)
		# Caption only needed to disambiguate when the placed card also shows.
		if placed_ok:
			source_card.add_child(_make_preview_caption("STR_GB_EFFECT_SOURCE"))
		row.add_child(source_card)
	if placed_ok:
		_prompt_preview_card = _make_card_preview(placed_id, ZONE_PREVIEW_SIZE)
		row.add_child(_prompt_preview_card)
	add_child(row)
	_prompt_preview_root = row
	# A sticky pending-effect slot joins the new row as its last slot
	_mount_stack_hover_slot()
	_position_prompt_previews.call_deferred()
	prompt_previews_changed.emit()


func _make_preview_caption(text_key: String) -> Label:
	var caption := Label.new()
	caption.text = tr(text_key)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 10)
	caption.add_theme_color_override("font_color", Color.WHITE)
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	caption.add_theme_constant_override("outline_size", 4)
	# Full-width strip across the top of the mini card
	caption.anchor_left = 0.0
	caption.anchor_right = 1.0
	caption.offset_top = 2.0
	caption.z_index = 1
	return caption


## Pin the previews' bottom-left just above the prompt panel (deferred one
## frame so the panel's rect reflects the new prompt text and any mobile
## re-anchoring).
func _position_prompt_previews() -> void:
	await get_tree().process_frame
	if _prompt_preview_root == null or not is_instance_valid(_prompt_preview_root):
		return
	var rect: Rect2 = action_prompt_panel.get_global_rect()
	_prompt_preview_root.global_position = Vector2(
		rect.position.x, rect.position.y - _prompt_preview_root.size.y - 6.0)
	_prompt_preview_root.visible = true


func _cleanup_prompt_previews() -> void:
	var had_row := _prompt_preview_root != null and is_instance_valid(_prompt_preview_root)
	if had_row:
		# A sticky pending-effect slot riding in the row dies with it; remount
		# it afterwards (deferred no-ops if a new prompt row re-adopted it).
		if _stack_hover_preview and is_instance_valid(_stack_hover_preview) \
				and _stack_hover_preview.get_parent() == _prompt_preview_root:
			_stack_hover_preview = null
			_mount_stack_hover_slot.call_deferred()
		_prompt_preview_root.queue_free()
		# A preview freed mid-hover never fires mouse_exited
		_board._hide_card_preview()
	_prompt_preview_root = null
	_prompt_preview_card = null
	if had_row:
		prompt_previews_changed.emit()


## --- Prompt-preview nav registry (controller-cursor stops: hint_<i>) ---

## Live preview cards, left to right — the sticky pending-effect slot rides
## as the last entry while mounted in the row. Counted regardless of the
## row's one-frame hidden window (the deferred positioner), so the nav graph
## gains the nodes immediately; GamepadBoardNav gates usability on
## is_visible_in_tree.
func _prompt_preview_cards() -> Array[Control]:
	var out: Array[Control] = []
	if _prompt_preview_root == null or not is_instance_valid(_prompt_preview_root) \
			or _prompt_preview_root.is_queued_for_deletion():
		return out
	for child in _prompt_preview_root.get_children():
		if child is Control and not child.is_queued_for_deletion() and "card_data" in child:
			out.append(child)
	return out


func prompt_preview_count() -> int:
	return _prompt_preview_cards().size()


func prompt_preview_control(index: int) -> Control:
	var cards := _prompt_preview_cards()
	if index < 0 or index >= cards.size():
		return null
	return cards[index]


func prompt_preview_card_data(index: int) -> Dictionary:
	var card := prompt_preview_control(index)
	if card == null:
		return {}
	return card.card_data


## Sticky mini preview for the last hovered effect-stack row. While a
## prompt's own previews are up, it joins their row as an extra captioned
## slot (never retargeting the placed-card slot); otherwise it pins a
## standalone card bottom-left. It is NOT cleared on hover-exit — it stays
## until its row leaves the stack (prune_stack_hover_preview).
func show_stack_hover_preview(base_id: String) -> void:
	if base_id.is_empty():
		return
	var dict := _resolve_choice_card(base_id)
	if dict.is_empty():
		return
	_stack_hover_id = base_id
	# Swap the card data in place when the slot is already mounted — a
	# destroy/respawn here would flash at (0,0) on every hover move.
	if _stack_hover_mounted_in_place():
		_stack_hover_preview.set_card_data_dict(dict)
		return
	_free_stack_hover_node()
	_mount_stack_hover_slot()


## Whether the hover slot exists and sits in the correct container for the
## current state: the prompt-preview row when one is up, else the wrapper box.
func _stack_hover_mounted_in_place() -> bool:
	if _stack_hover_preview == null or not is_instance_valid(_stack_hover_preview) \
			or _stack_hover_preview.is_queued_for_deletion():
		return false
	var in_row := _prompt_preview_root != null and is_instance_valid(_prompt_preview_root)
	var parent := _stack_hover_preview.get_parent()
	if in_row:
		return parent == _prompt_preview_root
	return parent != null and parent.has_meta("stack_hover_box")


## (Re)creates the slot for _stack_hover_id in the current container: the
## prompt-preview row when one is up, else standalone above the prompt panel.
## No-op when the slot already sits in the right place.
func _mount_stack_hover_slot() -> void:
	if _stack_hover_mounted_in_place():
		return
	_free_stack_hover_node()
	if _stack_hover_id.is_empty() or _resolve_choice_card(_stack_hover_id).is_empty():
		return
	var card := _make_card_preview(_stack_hover_id, ZONE_PREVIEW_SIZE)
	card.add_child(_make_preview_caption("STR_GB_PENDING_EFFECT"))
	if _prompt_preview_root != null and is_instance_valid(_prompt_preview_root):
		_prompt_preview_root.add_child(card)
	else:
		# A bare Card control re-derives its default 150x210 size when it
		# enters the tree outside a container; a wrapper box re-forces the
		# mini slot size the same way the prompt row does. Hidden until the
		# deferred positioner pins it, so it never draws at (0,0).
		var box := HBoxContainer.new()
		box.name = "StackHoverBox" # May be auto-renamed; identity is the meta
		box.set_meta("stack_hover_box", true)
		box.z_index = 56
		box.visible = false
		box.add_child(card)
		add_child(box)
		_position_stack_hover_preview.call_deferred()
	_stack_hover_preview = card
	if card.get_parent() == _prompt_preview_root:
		prompt_previews_changed.emit() # New last hint_<i> slot in the row


## The node to position/free for the hover slot: the standalone wrapper box
## when mounted alone, else the card itself (parented in the prompt row).
func _stack_hover_root() -> Control:
	if _stack_hover_preview == null or not is_instance_valid(_stack_hover_preview):
		return null
	var parent := _stack_hover_preview.get_parent()
	if parent is Control and parent.has_meta("stack_hover_box"):
		return parent
	return _stack_hover_preview


func _free_stack_hover_node() -> void:
	var node := _stack_hover_root()
	if node:
		var was_in_row := _prompt_preview_root != null \
				and is_instance_valid(_prompt_preview_root) \
				and node.get_parent() == _prompt_preview_root
		node.queue_free()
		# A preview freed mid-hover never fires mouse_exited
		_board._hide_card_preview()
		if was_in_row:
			prompt_previews_changed.emit() # The row lost its last hint_<i> slot
	_stack_hover_preview = null


## Deferred one frame so the preview has a laid-out size to pin by; created
## hidden, so it first draws already in place (no top-left flash).
func _position_stack_hover_preview() -> void:
	await get_tree().process_frame
	var node := _stack_hover_root()
	if node == null or node.get_parent() != self:
		return # Gone, or riding in the prompt row (which positions itself)
	var rect: Rect2 = action_prompt_panel.get_global_rect()
	node.global_position = Vector2(
		rect.position.x, rect.position.y - node.size.y - 6.0)
	node.visible = true


## Drop the slot when its row is no longer in the stack (effect resolved or
## the stack emptied). Called by EffectStackPanel on every stack rebuild.
func prune_stack_hover_preview(base_ids: Array) -> void:
	if not _stack_hover_id.is_empty() and not base_ids.has(_stack_hover_id):
		clear_stack_hover_preview()


func clear_stack_hover_preview() -> void:
	_free_stack_hover_node()
	_stack_hover_id = ""


func _on_strategy_target_requested(player_id: int, target_player_id: int, valid_indices: Array[int], prompt: String) -> void:
	if _session.is_automated_seat(player_id):
		return
	var source_id := _get_effect_source_id()
	if is_multiplayer_game and player_id != local_player_id:
		_flush_broadcast()
		var indices_json := JSON.stringify(valid_indices)
		_pending_interaction = {"method": "strategy_target", "args": [target_player_id, indices_json, prompt, source_id], "player": player_id}
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == player_id:
				RpcLogger.log_send("strategy_target_requested", 4 + indices_json.length() + prompt.length())
				_sync._rpc_strategy_target_requested.rpc_id(peer_id, target_player_id, indices_json, prompt, source_id)
		return
	_show_strategy_target_selection(player_id, target_player_id, valid_indices, prompt, source_id)


func _show_strategy_target_selection(player_id: int, target_player_id: int, valid_indices: Array[int], prompt: String, source_id: String = "") -> void:
	_strategy_target_selecting = true
	_strategy_target_player_id = player_id
	_strategy_target_board_pid = target_player_id
	_strategy_target_valid_indices = valid_indices

	_disable_all_buttons()
	card_select_prompt.text = _resolve_translated_text(prompt)
	action_prompt_panel.visible = true
	_show_prompt_previews(source_id, "")
	_apply_strategy_target_offer()


## The strategy target prompt: lights the valid slots whose pick (and
## answer) the policy allows.
func _apply_strategy_target_offer() -> void:
	var seat := _strategy_target_player_id
	var board_pid := _strategy_target_board_pid
	var offered: Array[int] = []
	for idx: int in _strategy_target_valid_indices:
		var answer := _answer_probe(seat, &"strategy_target")
		answer.board_pid = board_pid
		answer.strategy_idx = idx
		if _policy_allows(BoardIntent.pick_strategy(seat, board_pid, idx, &"strategy_target", BoardIntent.PROBE)) \
				and _policy_allows(answer):
			offered.append(idx)
	# Highlight valid strategy slots on the target player's board
	var board: Control = _board.board_for(board_pid)
	for i in range(board.strategy_slots.size()):
		var slot: Slot = board.strategy_slots[i]
		if slot:
			slot.set_highlighted(i in offered)
			slot.in_selection_mode = i in offered
	_emit_ctx("strategy_target", offered, board_pid)


func _on_strategy_target_slot_clicked(_zone_num: int, _pid: int, strategy_idx: int) -> void:
	if not _strategy_target_selecting:
		return
	if strategy_idx not in _strategy_target_valid_indices:
		return
	_finish_strategy_target(strategy_idx)


## Answers the strategy target prompt; the prompt closes once the policy
## accepts the answer.
func _finish_strategy_target(strategy_idx: int) -> void:
	var intent := BoardIntent.answer(_strategy_target_player_id, &"strategy_target", &"strategy_slot")
	intent.board_pid = _strategy_target_board_pid
	intent.strategy_idx = strategy_idx
	_submit_intent(intent, _close_strategy_target)


func _close_strategy_target() -> void:
	# Clean up UI
	var board: Control = _board.board_for(_strategy_target_board_pid)
	for i in range(board.strategy_slots.size()):
		var slot: Slot = board.strategy_slots[i]
		if slot:
			slot.set_highlighted(false)
			slot.in_selection_mode = false

	_strategy_target_selecting = false
	action_prompt_panel.visible = false
	btn_confirm.disabled = true
	_cleanup_prompt_previews()
	_emit_ctx("none")


func _on_choice_requested(player_id: int, options: Array[String], prompt: String) -> void:
	if _session.is_automated_seat(player_id):
		return
	# Card art + source location behind each option (parallel to options;
	# ""/{} = text-only option with no board card to point at).
	var card_ids: Array[String] = []
	var source_refs: Array = []
	if turn_manager:
		card_ids = turn_manager.action_handler.effect_handler.choice_card_ids
		source_refs = turn_manager.action_handler.effect_handler.choice_source_refs
	if is_multiplayer_game and player_id != local_player_id:
		_flush_broadcast()
		var options_json := JSON.stringify(options)
		var card_ids_json := JSON.stringify(card_ids)
		var source_refs_json := JSON.stringify(source_refs)
		_pending_interaction = {"method": "choice", "args": [options_json, prompt, card_ids_json, source_refs_json], "player": player_id}
		for peer_id in NetworkManager.peer_player_map:
			if NetworkManager.peer_player_map[peer_id] == player_id:
				RpcLogger.log_send("choice_requested", options_json.length() + prompt.length())
				_sync._rpc_choice_requested.rpc_id(peer_id, options_json, prompt, card_ids_json, source_refs_json)
		return
	_show_choice_selection(player_id, options, prompt, card_ids, source_refs)


func _show_choice_selection(player_id: int, options: Array[String], prompt: String, card_ids: Array[String] = [], source_refs: Array = []) -> void:
	_choice_selecting = true
	_choice_player_id = player_id
	_choice_option_card_ids = card_ids
	_choice_source_refs = source_refs

	_disable_all_buttons()
	# Hide the normal action button rows so only choice buttons show
	_set_action_buttons_visible(false)

	# One unified panel on the right edge: opaque background with the prompt
	# header INSIDE it (no more helper text split off to the bottom-left),
	# anchored above the hand toggle/sort buttons. The button list scrolls
	# when there are more options than fit.
	_choice_panel = PanelContainer.new()
	_choice_panel.name = "ChoicePanel"
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.06, 0.07, 0.10, 0.9)
	panel_style.set_corner_radius_all(8)
	panel_style.content_margin_left = 10
	panel_style.content_margin_right = 10
	panel_style.content_margin_top = 10
	panel_style.content_margin_bottom = 10
	_choice_panel.add_theme_stylebox_override("panel", panel_style)
	_choice_panel.z_index = 56

	# Bottom edge: clear the mobile bottom bar AND always sit above the hand
	# toggle/sort buttons. Check the BUTTONS themselves — the desktop layout
	# hides HandButtonStack and reparents the buttons to the board root, so
	# the container's rect says nothing about where they actually are.
	var viewport_h: float = _board.get_viewport_rect().size.y
	var bottom_y: float = viewport_h - (130.0 if _is_mobile_layout else 12.0)
	for hb in [_board.hand_toggle_button, _board.sort_hand_button]:
		var hb_btn := hb as Control
		if hb_btn and is_instance_valid(hb_btn) and hb_btn.visible:
			bottom_y = minf(bottom_y, hb_btn.get_global_rect().position.y - 8.0)
	# Explicitly position the rect with its BOTTOM edge at bottom_y — do not
	# rely on grow directions (a min-size overflow expands DOWNWARD from the
	# anchor point, which is how the panel ended up over/below the screen).
	var panel_width := 380.0 # 360 scroll + 20 stylebox margins
	var panel_margins := 20.0
	var header_est := 30.0
	var per_btn: float = 64.0

	# Small preview above the helper text of the card the choice belongs to,
	# following the hovered/focused option (same widget as the other prompts).
	var first_card_id := ""
	for cid in card_ids:
		if not cid.is_empty():
			first_card_id = cid
			break
	if _stack_has(first_card_id):
		# Pending-ability options seed the sticky pending-effect slot instead
		# of the placed-card slot; hover/focus keeps it in sync from there.
		show_stack_hover_preview(first_card_id)
	else:
		_show_prompt_previews("", first_card_id)

	var max_height: float = bottom_y - 120.0 # room for the header + top margin
	var est_height: float = minf(options.size() * per_btn + 12.0, max_height)
	_choice_panel.anchor_left = 1.0
	_choice_panel.anchor_right = 1.0
	_choice_panel.anchor_top = 0.0
	_choice_panel.anchor_bottom = 0.0
	_choice_panel.offset_left = -6.0 - panel_width
	_choice_panel.offset_right = -6.0
	_choice_panel.offset_top = bottom_y - (est_height + header_est + panel_margins)
	_choice_panel.offset_bottom = bottom_y

	var inner := VBoxContainer.new()
	inner.name = "ChoiceInner"
	inner.add_theme_constant_override("separation", 6)
	_choice_panel.add_child(inner)

	var header := Label.new()
	header.name = "ChoiceHeader"
	header.text = _resolve_translated_text(prompt)
	header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_theme_font_size_override("font_size", 15)
	header.add_theme_color_override("font_color", Color(1.0, 1.0, 0.5))
	inner.add_child(header)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(360.0, est_height)
	inner.add_child(scroll)

	# Controller affordance: Select cycles the cursor between the choice
	# column and the board (self-hides in pointer/mobile mode).
	_choice_hint_row = OverlayHintRow.new()
	_choice_hint_row.name = "SelectHintRow"
	inner.add_child(_choice_hint_row)
	_choice_hint_target = "?"
	# After the first layout pass, shrink-wrap to the buttons' real (wrapped)
	# height — no gap under the last button — and re-pin the bottom edge.
	_fit_choice_panel.call_deferred(scroll, bottom_y, max_height)

	_choice_container = VBoxContainer.new()
	_choice_container.name = "ChoiceContainer"
	_choice_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_choice_container.add_theme_constant_override("separation", 4)
	scroll.add_child(_choice_container)
	add_child(_choice_panel)
	_board._update_tracker_collapse()
	_board.set_log_prompt_dim(true)

	for i in range(options.size()):
		var btn := Button.new()
		btn.text = _resolve_translated_text(options[i])
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.custom_minimum_size.x = 340
		btn.custom_minimum_size.y = 60 if _is_mobile_layout else 0
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _is_mobile_layout:
			btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		# Card art thumb (deck-list-style top crop; strategy = upright center
		# square) so the player can see WHICH card each ability belongs to.
		if i < card_ids.size() and not card_ids[i].is_empty():
			var thumb := OverlayGridUtil.get_choice_thumb(card_ids[i])
			if thumb:
				btn.icon = thumb
				btn.expand_icon = true
				btn.add_theme_constant_override("icon_max_width", 48)
				btn.custom_minimum_size.y = maxf(btn.custom_minimum_size.y, 56.0)
		# Preview retarget + board attention pulse follow the hovered/focused
		# option (both no-op when the option has no card/location behind it).
		btn.mouse_entered.connect(_on_choice_option_hovered.bind(i))
		btn.focus_entered.connect(_on_choice_option_hovered.bind(i))
		btn.mouse_exited.connect(_on_choice_option_unhovered.bind(i))
		btn.focus_exited.connect(_on_choice_option_unhovered.bind(i))
		btn.pressed.connect(_on_choice_button_pressed.bind(i))
		_choice_container.add_child(btn)
		_choice_buttons.append(btn)
	_apply_choice_offer()

	# Controller: the ctx change jails the virtual cursor onto the option
	# column (choice_0..n) — the buttons never take real focus. The nav's
	# state change re-enters here and fills the Select hint row.
	_emit_ctx("choice")


## Keep the choice panel's Select glyph naming its DESTINATION ("Board" from
## the choice column, "Effects" while roaming). Fired on every nav move —
## only rebuild the row when the destination actually flips.
func _refresh_choice_select_hint() -> void:
	if _choice_hint_row == null or not is_instance_valid(_choice_hint_row):
		return
	var nav: Node = _board.get_node_or_null("GamepadBoardNav")
	var target: String = nav.select_toggle_target() if nav else ""
	if target == _choice_hint_target:
		return
	_choice_hint_target = target
	if target.is_empty():
		_choice_hint_row.set_hints([] as Array[Dictionary])
		_choice_hint_row.visible = false
		return
	var key := "STR_GB_HINT_BOARD" if target == "board" else "STR_GB_HINT_EFFECTS"
	_choice_hint_row.set_hints([{"action": &"pad_chat", "text": tr(key)}] as Array[Dictionary])


## Deferred: match the scroll viewport to the laid-out button column so the
## panel hugs its content (capped at max_height — beyond that it scrolls),
## keeping the BOTTOM edge pinned at bottom_y so the panel grows upward.
func _fit_choice_panel(scroll: ScrollContainer, bottom_y: float, max_height: float) -> void:
	# Wait for a layout pass so the buttons have real (wrapped) sizes; the
	# combined minimum size is the floor in case layout hasn't settled.
	await get_tree().process_frame
	if not is_instance_valid(scroll) or _choice_container == null or not is_instance_valid(_choice_container):
		return
	if _choice_panel == null or not is_instance_valid(_choice_panel):
		return
	var measured: float = maxf(_choice_container.size.y, _choice_container.get_combined_minimum_size().y)
	var content_h: float = minf(measured + 2.0, max_height)
	scroll.custom_minimum_size.y = content_h
	# Panel height = header + scroll content + margins/separation, all covered
	# by the PanelContainer's combined minimum once the scroll min is set.
	var panel_h: float = _choice_panel.get_combined_minimum_size().y
	_choice_panel.offset_top = bottom_y - panel_h
	_choice_panel.offset_bottom = bottom_y


## Display-only Card.tscn instance for the choice / zone-target previews;
## click/tap (or the gallery right-click/double-click wiring) opens the
## full-screen zoom.
func _make_card_preview(base_id: String, preview_size: Vector2) -> Control:
	var card: Control = CHOICE_CARD_SCENE.instantiate()
	card.skip_effect_load = true
	card.drag_enabled = false
	card.click_on_release = true
	card.is_selectable = true
	if card.has_method("set_card_data_dict"):
		card.set_card_data_dict(_resolve_choice_card(base_id))
	card.custom_minimum_size = preview_size
	card.size = preview_size
	OverlayGridUtil.set_gallery_hover(card, _board._show_card_zoom)
	card.card_clicked.connect(func(c: Control) -> void:
		_board._show_card_zoom(c.card_data, 0))
	# Hover mirrors the card to the big right-side preview panel (no-op on
	# mobile, which uses tap-to-zoom instead).
	card.mouse_entered.connect(func() -> void:
		_board._show_card_preview(card.card_data, 0))
	card.mouse_exited.connect(_board._hide_card_preview)
	return card


## Base id -> full card dict (duplicated — CardData templates are shared).
func _resolve_choice_card(base_id: String) -> Dictionary:
	if _choice_card_dicts.has(base_id):
		return _choice_card_dicts[base_id]
	var dict: Dictionary = CardData.get_card_by_id(base_id)
	dict = dict.duplicate(true) if not dict.is_empty() else {}
	_choice_card_dicts[base_id] = dict
	return dict


## Whether base_id is currently a row in the pending-effects stack panel.
func _stack_has(base_id: String) -> bool:
	if base_id.is_empty():
		return false
	var stack = _board._effect_stack
	return stack != null and stack.stack_base_ids().has(base_id)


func _on_choice_option_focused(base_id: String) -> void:
	# Options that are pending abilities (the "choose which ability to
	# resolve" prompt) preview in the sticky pending-effect slot, exactly
	# like hovering their stack row.
	if _stack_has(base_id):
		show_stack_hover_preview(base_id)
		return
	if _prompt_preview_card == null or not is_instance_valid(_prompt_preview_card):
		return
	var dict := _resolve_choice_card(base_id)
	if not dict.is_empty():
		_prompt_preview_card.set_card_data_dict(dict)


func _choice_source_ref(index: int) -> Dictionary:
	if index < 0 or index >= _choice_source_refs.size():
		return {}
	var ref = _choice_source_refs[index]
	return ref if ref is Dictionary else {}


func _on_choice_option_hovered(index: int) -> void:
	if index < _choice_option_card_ids.size() and not _choice_option_card_ids[index].is_empty():
		_on_choice_option_focused(_choice_option_card_ids[index])
	var ref := _choice_source_ref(index)
	if not ref.is_empty():
		_board.set_card_attention(ref, true)


func _on_choice_option_unhovered(index: int) -> void:
	var ref := _choice_source_ref(index)
	if not ref.is_empty():
		_board.set_card_attention(ref, false)


## The choice panel: the options whose answer the policy refuses are
## disabled.
func _apply_choice_offer() -> void:
	for i in range(_choice_buttons.size()):
		var probe := _answer_probe(_choice_player_id, &"choice")
		probe.value = i
		_choice_buttons[i].disabled = not _policy_allows(probe)


func _on_choice_button_pressed(index: int) -> void:
	if not _choice_selecting:
		return
	var intent := BoardIntent.answer(_choice_player_id, &"choice", &"choice_button")
	intent.value = index
	_submit_intent(intent, _cleanup_choice_selection)


func _cleanup_choice_selection() -> void:
	_choice_selecting = false
	_choice_buttons.clear()
	_choice_option_card_ids = []
	_choice_source_refs = []
	_choice_hint_row = null # Freed with the panel below
	_choice_hint_target = "?"
	if _choice_panel:
		# Reparent-free immediately so a subsequent choice_requested in the
		# same frame gets a clean state.
		remove_child(_choice_panel)
		_choice_panel.queue_free()
		_choice_panel = null
		_choice_container = null
	elif _choice_container:
		_choice_container.queue_free()
		_choice_container = null
	_cleanup_prompt_previews()
	_choice_card_dicts.clear()
	action_prompt_panel.visible = false
	_board.set_card_attention({}, false)
	_board._update_tracker_collapse()
	_board.set_log_prompt_dim(false)
	# Restore normal action button rows
	_set_action_buttons_visible(true)
	_emit_ctx("none")
