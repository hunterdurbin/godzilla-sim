class_name SelectionController
extends Node

## Player action-selection concern for the game board: the action buttons
## and the rules' playable lists behind them, drag-to-zone with snap
## preview, the picked card's highlight, and some of the asks' drawing: the
## choice panel (ChoicePanel), the prompt previews and the placement hand
## collapse, which BoardAsks' asks draw through AskContext. The asks
## themselves — the engine prompts
## (hunterdurbin/godzilla-sim-issue-tracker#259) and the play stages, the
## card pick, slot picks and End Main confirmation
## (hunterdurbin/godzilla-sim-issue-tracker#260) — are BoardAsks'.
##
## Function bodies moved verbatim from game_board.gd; the "board bridge"
## section below resolves the identifiers they reference. The bridge thins
## out as later steps move the remaining owners (mobile FAB, confirmation).
##
## It binds no engine prompt signal: EffectUIRouter hands each prompt to
## the handler GameBoard registers, which opens its ask. The board's
## _input/_process keep their exact event ordering and delegate into this
## controller.

## Controller navigation (GamepadBoardNav) listens to this to point its
## cursor at whatever the open ask selects from. mode: "none" or the open
## BoardAsks ask's kind — a play stage ("hand_select", "card_to_zone",
## "play_strategy", "confirm") or an engine prompt ("zone_target",
## "zones_target", "strategy_target", "hand_card_selection", "hand_discard",
## "opponent_choice", "choice"); `announce_prompt`.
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
var _table: TableView

## Each main-phase action's playable list (`_hint_playable_lists` key).
const HAND_LISTS := {
	CardEnums.ActionType.PLAY_BATTLE: "battle",
	CardEnums.ActionType.PLAY_STRATEGY: "strategy",
	CardEnums.ActionType.GAIN_RAGE: "rage",
	CardEnums.ActionType.PLAY_MONSTER: "monster",
	CardEnums.ActionType.INVADE: "invade",
}

# --- Action-button state ---
## Whether the action buttons show the last `_update_action_buttons` set (no
## ask has locked them since): `refresh_offers` re-applies it.
var _buttons_offered: bool = false
var _rules_valid_actions: Array = []
var _snap_preview_slot = null # Slot or Control currently being snap-previewed
var _highlighted_card: Control = null # Card with selection highlight border (the picked card)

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

var _prompt_preview_root: Control = null # Mini previews above the helper text (effect source / card being placed)
var _prompt_preview_card: Control = null # The placed-card preview node (choice hover retargets it)
var _stack_hover_preview: Control = null # Sticky preview for the last hovered effect-stack row (joins the prompt row when one is up, else bottom-left); stays until its row leaves the stack
var _stack_hover_id: String = "" # Base id shown in _stack_hover_preview

# The choice panel: ChoiceAsk's drawing (AskContext.show_choice_panel)
const CHOICE_CARD_SCENE := preload("res://scenes/cards/Card.tscn")
const ZONE_PREVIEW_SIZE := Vector2(72, 101) # Small; hover mirrors to the big right-side preview
var _choice_panel: ChoicePanel = null # The open choice's panel (null: none up)
var _choice_card_dicts: Dictionary = {} # base id -> duplicated card dict cache (every preview)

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
	_session = BoardModule.find_session(self)
	_table = BoardModule.find_table(self)
	_session.match_reset.connect(_on_match_reset)
	# Sibling module — its _ready order is not guaranteed relative to ours.
	_connect_nav.call_deferred()


func _connect_nav() -> void:
	var nav: Node = _board.get_node_or_null("GamepadBoardNav")
	if nav:
		nav.nav_state_changed.connect(_refresh_choice_select_hint)


## Resolve widget refs. Called from the board's _ready; the action buttons,
## Confirm, Cancel and the hands' card_selected and drag signals are
## BoardInputRouter's (ADR 0009) — a drag reaches this controller as its
## intents (`stage`, `drop_dragged_card`), the rest BoardAsks.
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


## A prompt another module owns tells the controller cursor about itself
## (BoardAsks: mode = AskView.kind, valid = AskView.offered; `none` once it
## closes).
func announce_prompt(mode: String, valid: Array[int], board_pid: int = -1, hand_pid: int = -1) -> void:
	_emit_ctx(mode, valid, board_pid, hand_pid)


func _emit_ctx(mode: String, valid: Array[int] = [], board_pid: int = -1, hand_pid: int = -1) -> void:
	# Confirm's glyph must advertise the pad button that actually presses it:
	# only the End Main confirmation's jail parks the cursor ON the button (A works
	# there); every other prompt consumes A for selection, so the working
	# path is pad_end_main (GamepadBoardNav._press_primary).
	if confirm_glyph:
		confirm_glyph.action = &"pad_confirm" if mode == "confirm" else &"pad_end_main"
	selection_context_changed.emit({
		"mode": mode, "valid": valid, "board_pid": board_pid, "hand_pid": hand_pid,
	})


## A rematch (the session's match_reset): the prompt previews go and the
## drag and the action buttons' offer are forgotten. The open ask — a play
## stage too — is BoardAsks' to close (in the same breath).
func _on_match_reset() -> void:
	_cleanup_prompt_previews()
	clear_stack_hover_preview()
	_drag_card = null
	_drag_valid_zones.clear()
	_drag_action = CardEnums.ActionType.PASS
	_drag_can_rage = false
	_drag_can_invade = false
	_clear_drag_policy_allows()
	_buttons_offered = false
	_rules_valid_actions = []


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
var _client_playable: Dictionary:
	get: return _board._client_playable
	set(v): _board._client_playable = v
var _action_pending: bool:
	get: return _board._action_pending
	set(v): _board._action_pending = v
var _is_mobile_layout: bool:
	get: return _board._is_mobile_layout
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


func _get_current_pid() -> int:
	return _board._get_current_pid()

func _get_player_state(pid: int) -> PlayerState:
	return _board._get_player_state(pid)

func _get_current_player() -> PlayerState:
	return _board._get_current_player()

func _resolve_translated_text(text: String) -> String:
	return _board._resolve_translated_text(text)

func _temporarily_collapse_hand() -> void:
	_board._hand.temporarily_collapse_hand()

func _restore_expanded_hand() -> void:
	_board._hand.restore_expanded_hand()

func _temporarily_collapse_opponent_hand() -> void:
	_board._hand.temporarily_collapse_opponent_hand()

func _restore_expanded_opponent_hand() -> void:
	_board._hand.restore_expanded_opponent_hand()


func _set_action_buttons_visible(vis: bool) -> void:
	_board._set_action_buttons_visible(vis)


# --- Moved bodies (verbatim from game_board.gd) ---

## The hand indices of `seat`'s cards the rules let `action` take now
## (AskContext.playable_hand, for a play stage's card pick): the rules
## engine on a host / solo board, the synced snapshot on a client; [] when
## it is not `seat`'s turn on this screen.
func playable_cards(seat: int, action: int) -> Array[int]:
	var playable: Array[int] = []
	if seat != _get_current_pid() or not NetworkManager.is_local_player_turn(seat):
		return playable
	var key: String = HAND_LISTS.get(action, "")
	if not key.is_empty():
		playable.assign(_hint_playable_lists()[key])
	return playable


## The zones (0-based) of `seat`'s board the rules let battle card `card_id`
## be played into ("" for none: the battle-card zones; AskContext.battle_zones).
func battle_zones(seat: int, card_id: String) -> Array[int]:
	var valid_zones: Array[int] = []
	if turn_manager:
		var state := turn_manager.game_state
		var player := state.players[seat]
		var opponent := RulesEngine.any_opponent(state, player)
		var card_data := _hand_card_data(seat, card_id)
		if not card_data.is_empty():
			valid_zones = turn_manager.rules_engine.get_valid_zones_for_card(card_data, player, opponent)
		else:
			valid_zones = turn_manager.rules_engine.get_valid_zones_for_battle_card(player, opponent)
	else:
		var zones_data = _client_playable.get("battle_zones", {})
		if zones_data is Dictionary:
			valid_zones.assign(zones_data.get(card_id, []))
		else:
			valid_zones.assign(zones_data)
	return valid_zones


## The card dictionary of `card_id` in `seat`'s hand; {} when absent.
func _hand_card_data(seat: int, card_id: String) -> Dictionary:
	if card_id.is_empty():
		return {}
	for card: Dictionary in _get_player_state(seat).hand:
		if card.get("id", "") == card_id:
			return card
	return {}


## The action buttons come back as the rules offer them (a play stage
## backed out of: AskContext.restore_actions).
func restore_action_buttons() -> void:
	if turn_manager:
		_update_action_buttons(turn_manager.rules_engine.get_valid_actions(turn_manager.game_state))
	else:
		_update_action_buttons(_client_playable.get("valid_actions", []))


## Highlights the card `card_id` of `seat`'s hand as the one picked
## (AskContext.highlight_hand_card).
func highlight_hand_card(seat: int, card_id: String) -> void:
	_set_card_highlight(_hand_card_control(seat, card_id))


## The placing seat's hand gets out of the board's way (a slot pick, a
## drag): `seat`'s, when another seat is played here, else the viewer's own.
func collapse_hand_for_placement(seat: int) -> void:
	if _table.is_other_seat_here(seat):
		_temporarily_collapse_opponent_hand()
	else:
		_temporarily_collapse_hand()


## Every hand a placement collapsed expands again.
func restore_hands() -> void:
	_restore_expanded_hand()
	_restore_expanded_opponent_hand()


## The open choice prompt's panel, or null (BoardTargets `ChoicePanel`,
## GamepadBoardNav's choice_<i> stops).
func choice_panel() -> ChoicePanel:
	return _choice_panel if is_instance_valid(_choice_panel) else null


## A press of the open choice panel's button `btn` (the controller's A):
## the CHOICE_OPTION gesture its click makes, even on a disabled option (the
## policy refuses it, signalled). False when `btn` is no choice button.
func press_choice_button(btn: BaseButton) -> bool:
	var index := choice_panel().option_of(btn) if choice_panel() else -1
	if index < 0:
		return false
	_board.input_router.choice_option_pressed(index)
	return true


## Re-derive what the board offers from the router's policy
## (GameBoard.refresh_actions, hunterdurbin/godzilla-sim-issue-tracker#184):
## the action buttons and the open ask (a play stage or an engine prompt).
## The rules sets are kept; only the narrowing is re-applied.
func refresh_offers() -> void:
	if btn_play_battle == null:
		return # Before setup
	if _buttons_offered:
		_apply_button_policy_allows()
	_board.asks.refresh()


# --- Staging intents (BoardInputRouter, ADR 0009) ---

## Run a staging intent the router let through and BoardAsks does not take
## (`BoardAsks.owns`): a drag pickup starts the drag; anything else (a stale
## pick with no ask open) does nothing.
func stage(intent: BoardIntent) -> void:
	if not intent.is_drag_pickup():
		return
	var card := _hand_card_control(intent.seat, intent.card_id)
	if card:
		_begin_drag(card)


## The Card control for `card_id` in `seat`'s hand fan, null if absent.
func _hand_card_control(seat: int, card_id: String) -> Control:
	if card_id.is_empty():
		return null
	var hand_mgr: CardManager = _board.hand_for(seat)
	for card: Control in hand_mgr.managed_cards:
		if "card_data" in card and card.card_data.get("id", "") == card_id:
			return card
	return null


## Whether the card pick `action` opens (CardPickStage) would offer
## `card`: the rules list it reads has it, and the policy lets it be picked
## for `action` (`CardPickStage.offers_pick`). BoardInputRouter's pad play
## asks before it opens the stage, so a card the pick would not offer opens
## none.
func offers_hand_play(card: Control, action: CardEnums.ActionType) -> bool:
	if not "card_data" in card:
		return false
	var card_id := str(card.card_data.get("id", ""))
	var by_rules := HandHintBar.compute_hint_actions(int(card.card_data.get("card_type", -1)),
			_find_hand_index_by_id(card_id), _hint_playable_lists(), {action: true})
	return action in by_rules and CardPickStage.offers_pick(_board.asks.ctx, _get_current_pid(), card_id, action)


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


## The action buttons offer `valid_actions` (the rules'), narrowed by the
## policy: a fresh action prompt, which closes a stale play stage.
func _update_action_buttons(valid_actions: Array) -> void:
	_board.asks.close_stage()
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
	if _action_pending or _awaiting_confirmation or _board.asks.is_open():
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
		if CardPickStage.offers_pick(_board.asks.ctx, _get_current_pid(), card_id, action):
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
	if _board.asks.is_open():
		return null # A drag starts while no ask is open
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

	collapse_hand_for_placement(_get_current_pid())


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
	restore_hands()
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
	clear_card_highlight()
	if card and card.has_method("set_highlight"):
		card.set_highlight(true)
		_highlighted_card = card


## Takes the picked card's highlight off (a play sent, a cancelled drag, a
## play stage closed: AskContext.clear_card_highlight).
func clear_card_highlight() -> void:
	if _highlighted_card and is_instance_valid(_highlighted_card) and _highlighted_card.has_method("set_highlight"):
		_highlighted_card.set_highlight(false)
	_highlighted_card = null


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


## The prompt row's mini previews for a BoardAsks ask (AskContext):
## `_show_prompt_previews` / `_cleanup_prompt_previews`.
func show_prompt_previews(source_id: String, placed_id: String) -> void:
	_show_prompt_previews(source_id, placed_id)


func clear_prompt_previews() -> void:
	_cleanup_prompt_previews()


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


# --- The choice panel (ChoiceAsk's drawing, through AskContext) ---

## Shows the choice panel (AskContext.show_choice_panel): the action button
## rows hide so only the options show, and the prompt row stays hidden (the
## header is inside the panel). The previews follow the first option's
## card: the sticky pending-effect slot for a pending ability, else the
## placed-card slot. A button press is the open ask's CHOICE_OPTION gesture
## (BoardInputRouter.choice_option_pressed). The panel holds each option's
## card and board location for the hover feedback.
func open_choice_panel(options: Array[String], prompt: String, card_ids: Array[String],
		source_refs: Array) -> void:
	close_choice_panel()
	_set_action_buttons_visible(false)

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

	var texts: Array[String] = []
	for option in options:
		texts.append(_resolve_translated_text(option))
	_choice_panel = ChoicePanel.new()
	_choice_panel.build(_resolve_translated_text(prompt), texts, card_ids, source_refs, bottom_y,
			_is_mobile_layout)
	_choice_panel.option_pressed.connect(_board.input_router.choice_option_pressed)
	_choice_panel.option_hovered.connect(_on_choice_option_hovered)
	_choice_panel.option_unhovered.connect(_on_choice_option_unhovered)
	add_child(_choice_panel)
	_board.set_log_prompt_dim(true)


## Enables the open choice panel's options at `offered`
## (AskContext.offer_choice_options).
func offer_choice_options(offered: Array[int]) -> void:
	if choice_panel():
		_choice_panel.offer(offered)


## Takes the choice panel down (AskContext.hide_choice_panel; nothing when
## none is up) and brings the action button rows back.
func close_choice_panel() -> void:
	if _choice_panel == null:
		return
	# Out of the tree now, so a choice opened in the same frame starts clean.
	if is_instance_valid(_choice_panel):
		remove_child(_choice_panel)
		_choice_panel.queue_free()
	_choice_panel = null
	_cleanup_prompt_previews()
	_choice_card_dicts.clear()
	action_prompt_panel.visible = false
	_board.set_card_attention({}, false)
	_board.set_log_prompt_dim(false)
	_set_action_buttons_visible(true)


## Keeps the choice panel's Select glyph naming its destination
## (GamepadBoardNav.nav_state_changed).
func _refresh_choice_select_hint() -> void:
	if choice_panel() == null:
		return
	var nav: Node = _board.get_node_or_null("GamepadBoardNav")
	_choice_panel.show_select_hint(nav.select_toggle_target() if nav else "")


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


func _on_choice_option_hovered(index: int) -> void:
	if _choice_panel == null:
		return
	var card_id := _choice_panel.card_id(index)
	if not card_id.is_empty():
		_on_choice_option_focused(card_id)
	var ref := _choice_panel.source_ref(index)
	if not ref.is_empty():
		_board.set_card_attention(ref, true)


func _on_choice_option_unhovered(index: int) -> void:
	if _choice_panel == null:
		return
	var ref := _choice_panel.source_ref(index)
	if not ref.is_empty():
		_board.set_card_attention(ref, false)
