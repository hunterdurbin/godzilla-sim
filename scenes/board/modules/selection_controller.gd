class_name SelectionController
extends Node

## Player action-selection concern for the game board: the action buttons
## and the rules' playable lists behind them, the hand hints, the picked
## card's highlight and the placement hand collapse, which BoardAsks' asks
## draw through AskContext. Dragging a card to play it is PlayDrag's, the
## prompt previews CardPreviews', the choice panel ChoicePanel's. The asks
## themselves — the engine prompts
## (hunterdurbin/godzilla-sim-issue-tracker#259) and the play stages, the
## card pick, slot picks and End Main confirmation
## (hunterdurbin/godzilla-sim-issue-tracker#260) — are BoardAsks'.
##
## Function bodies moved verbatim from game_board.gd; the "board bridge"
## section below resolves the identifiers they reference. The bridge thins
## out as later steps move the remaining owners (confirmation).
##
## It binds no engine prompt signal: EffectUIRouter hands each prompt to
## the handler GameBoard registers, which opens its ask.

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

var _board: Node
var _session: GameSession
var _table: TableView

# --- Action-button state ---
## Whether the action buttons show the last `update_action_buttons` set (no
## ask has locked them since): `refresh_offers` re-applies it.
var _buttons_offered: bool = false
var _rules_valid_actions: Array = []
var _highlighted_card: Control = null # Card with selection highlight border (the picked card)

# --- Board bridge: widgets ---
var action_prompt_panel: PanelContainer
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


## Resolve widget refs. Called from the board's _ready; the action buttons,
## Confirm, Cancel and the hands' card_selected and drag signals are
## BoardInputRouter's (ADR 0009), which hands them to BoardAsks and PlayDrag.
func setup() -> void:
	action_prompt_panel = _board.action_prompt_panel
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


## A rematch (the session's match_reset): the action buttons' offer is
## forgotten. The open ask — a play stage too — is BoardAsks' to close (in
## the same breath).
func _on_match_reset() -> void:
	_buttons_offered = false
	_rules_valid_actions = []


# --- Board bridge: state owned elsewhere ---
## The match as this screen shows it (GameSession.match): what the turn
## seat can play, on a host or a client alike.
var _match: MatchView:
	get: return _session.match

# --- Board bridge: helpers still owned by the board ---
## Offer narrowing (hunterdurbin/godzilla-sim-issue-tracker#184): whether
## the router's policy lets `probe` (source BoardIntent.PROBE) through.
func _policy_allows(probe: BoardIntent) -> bool:
	return _board.input_router.allows(probe)


## The END_MAIN or BEGIN_END_MAIN End Main makes for the current seat.
func _end_main_probe() -> BoardIntent:
	var seat := _match.current_seat()
	if _board.turn_tracker.player_settings[seat].get("confirm_main_phase_pass", false):
		return BoardIntent.begin_end_main(seat, BoardIntent.PROBE)
	return BoardIntent.end_main(seat, BoardIntent.PROBE)


# --- Moved bodies (verbatim from game_board.gd) ---

## The hand indices of `seat`'s cards the rules let `action` take now
## (AskContext.playable_hand, for a play stage's card pick; MatchView.playable);
## [] when it is not `seat`'s turn on this screen.
func playable_cards(seat: int, action: int) -> Array[int]:
	var playable: Array[int] = []
	if seat != _match.current_seat() or not NetworkManager.is_local_player_turn(seat):
		return playable
	return HandPlays.cards_for(_match, action)


## The zones (0-based) of `seat`'s board the rules let battle card `card_id`
## be played into ("" for none: the battle-card zones; AskContext.battle_zones).
func battle_zones(seat: int, card_id: String) -> Array[int]:
	return _match.battle_zones(seat, card_id)


## The action buttons come back as the rules offer them (a play stage
## backed out of: AskContext.restore_actions).
func restore_action_buttons() -> void:
	update_action_buttons(_match.playable().get("valid_actions", []))


## Highlights the card `card_id` of `seat`'s hand as the one picked
## (AskContext.highlight_hand_card).
func highlight_hand_card(seat: int, card_id: String) -> void:
	_set_card_highlight(_hand_card_control(seat, card_id))


## The placing seat's hand gets out of the board's way (a slot pick, a
## drag): `seat`'s, when another seat is played here, else the viewer's own.
func collapse_hand_for_placement(seat: int) -> void:
	if _table.is_other_seat_here(seat):
		_board.hand.temporarily_collapse_opponent_hand()
	else:
		_board.hand.temporarily_collapse_hand()


## Every hand a placement collapsed expands again.
func restore_hands() -> void:
	_board.hand.restore_expanded_hand()
	_board.hand.restore_expanded_opponent_hand()


## Re-derive the action buttons' offer from the router's policy
## (GameBoard.refresh_actions, hunterdurbin/godzilla-sim-issue-tracker#184).
## The rules set is kept; only the narrowing is re-applied. The open ask
## re-derives its own (BoardAsks).
func refresh_offers() -> void:
	if btn_play_battle == null:
		return # Before setup
	if _buttons_offered:
		_apply_button_policy_allows()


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
	return action in HandPlays.by_rules(_match, card.card_data) \
			and CardPickStage.offers_pick(_board.asks.ctx, _match.current_seat(), card_id, action)


## The action buttons offer `valid_actions` (the rules'), narrowed by the
## policy: a fresh action prompt, which closes a stale play stage.
func update_action_buttons(valid_actions: Array) -> void:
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
	var seat := _match.current_seat()
	for action: CardEnums.ActionType in HandPlays.LISTS:
		_action_button(action).disabled = action not in _rules_valid_actions \
				or not _policy_allows(BoardIntent.begin_action(seat, action, BoardIntent.PROBE))
	btn_end_main.disabled = not _policy_allows(_end_main_probe())
	_board.mobile.redraw_fab_icons()
	action_buttons_changed.emit()


## The button that takes `action` (one of HandPlays.LISTS).
func _action_button(action: int) -> Button:
	match action:
		CardEnums.ActionType.PLAY_BATTLE: return btn_play_battle
		CardEnums.ActionType.PLAY_STRATEGY: return btn_play_strategy
		CardEnums.ActionType.GAIN_RAGE: return btn_gain_rage
		CardEnums.ActionType.PLAY_MONSTER: return btn_play_monster
	return btn_invade


## Locks every action button (a sent action, a prompt or overlay that holds
## the board, a seat not played here); `update_action_buttons` offers them again.
func disable_action_buttons() -> void:
	_buttons_offered = false
	btn_play_battle.disabled = true
	btn_play_strategy.disabled = true
	btn_gain_rage.disabled = true
	btn_play_monster.disabled = true
	btn_invade.disabled = true
	btn_end_main.disabled = true
	btn_confirm.disabled = true
	btn_cancel.disabled = true
	_board.mobile.redraw_fab_icons()
	action_buttons_changed.emit()


## Whether this screen can take a main-phase action now: a seat played here
## has the turn, the action buttons are offered (`update_action_buttons`, no
## lock since) and nothing is in the way (a sent action, a phase step's
## confirmation, an open ask). While it is false no hand card can be clicked
## to play it, so the hand hints show none and no drag plays one (PlayDrag;
## hunterdurbin/godzilla-sim-issue-tracker#367).
func awaits_action() -> bool:
	return _buttons_offered and not _board.action_pending \
			and not _board.awaiting_confirmation and not _board.asks.is_open() \
			and NetworkManager.is_local_player_turn(_match.current_seat())


## Actions the hovered hand card can take right now — drives the gamepad
## hand-hint cluster (HandHintBar). Empty unless the board awaits one
## (`awaits_action`); the enabled buttons encode the valid actions.
func hand_card_hint_actions(card: Control) -> Array[int]:
	if card == null or not "card_data" in card:
		return []
	if not awaits_action():
		return []
	var card_id := str(card.card_data.get("id", ""))
	# Offer narrowing: only the plays the policy lets this card be picked
	# (and, where the pick commits, played) for — what the card pick offers.
	var offered: Array[int] = []
	for action: int in HandPlays.by_rules(_match, card.card_data):
		if not _action_button(action).disabled \
				and CardPickStage.offers_pick(_board.asks.ctx, _match.current_seat(), card_id, action):
			offered.append(action)
	return offered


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
