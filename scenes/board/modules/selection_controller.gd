class_name SelectionController
extends Node

## Player action-selection concern for the game board: the action buttons
## and the rules' playable lists behind them, the hand hints, the picked
## card's highlight, and some of the asks' drawing: the choice panel
## (ChoicePanel), the prompt previews and the placement hand collapse, which
## BoardAsks' asks draw through AskContext. Dragging a card to play it is
## PlayDrag's. The asks themselves — the engine prompts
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

## Emitted whenever the prompt-preview row is (re)built or freed, or the
## sticky pending-effect slot joins/leaves it — GamepadBoardNav re-resolves
## the hint_<i> element under its cursor (indices shift with the row).
signal prompt_previews_changed

var _board: Node
var _session: GameSession
var _table: TableView

# --- Action-button state ---
## Whether the action buttons show the last `update_action_buttons` set (no
## ask has locked them since): `refresh_offers` re-applies it.
var _buttons_offered: bool = false
var _rules_valid_actions: Array = []
var _highlighted_card: Control = null # Card with selection highlight border (the picked card)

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
	_connect_layout.call_deferred()


## All Together: the previews follow the left column when it re-arranges
## (a resize, the rematch pick, the preview room itself). Deferred: the
## board's `all_together_layout` is bound after its children's _ready.
func _connect_layout() -> void:
	var at: AllTogetherLayout = _board.get("all_together_layout")
	if at and not at.chrome_arranged.is_connected(_on_chrome_arranged):
		at.chrome_arranged.connect(_on_chrome_arranged)


func _connect_nav() -> void:
	var nav: Node = _board.get_node_or_null("GamepadBoardNav")
	if nav:
		nav.nav_state_changed.connect(_refresh_choice_select_hint)


## Resolve widget refs. Called from the board's _ready; the action buttons,
## Confirm, Cancel and the hands' card_selected and drag signals are
## BoardInputRouter's (ADR 0009), which hands them to BoardAsks and PlayDrag.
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
## action buttons' offer is forgotten. The open ask — a play
## stage too — is BoardAsks' to close (in the same breath).
func _on_match_reset() -> void:
	_cleanup_prompt_previews()
	clear_stack_hover_preview()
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
	row.z_index = BoardZ.CHOICE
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
	caption.z_index = BoardZ.CAPTION
	return caption


## Pin the previews' bottom-left just above the prompt panel (deferred one
## frame so the panel's rect reflects the new prompt text and any mobile
## re-anchoring).
func _position_prompt_previews() -> void:
	await get_tree().process_frame
	if _prompt_preview_root == null or not is_instance_valid(_prompt_preview_root):
		return
	_prompt_preview_root.global_position = _preview_position(_prompt_preview_root)
	_prompt_preview_root.visible = true


## Where a preview node (the prompt row, or the sticky slot standing alone)
## goes: its bottom-left 6 above the prompt panel, left-aligned with it. At
## an All Together table the counter-point standings fill that space, so it
## sits above them instead, the log making room
## (AllTogetherLayout.reserve_preview_room;
## hunterdurbin/godzilla-sim-issue-tracker#332).
func _preview_position(node: Control) -> Vector2:
	var rect: Rect2 = action_prompt_panel.get_global_rect()
	var at: AllTogetherLayout = _board.all_together_layout
	if at and at.has_preview_room():
		at.set_preview_room(node.size.y)
		return Vector2(rect.position.x, at.preview_bottom() - node.size.y)
	return Vector2(rect.position.x, rect.position.y - node.size.y - 6.0)


## AllTogetherLayout placed its chrome again: a preview on screen moves to
## the standings' new top (never fires at Head-to-head).
func _on_chrome_arranged() -> void:
	var node := _live_preview_node()
	if node == null or not node.visible:
		return
	var at: AllTogetherLayout = _board.all_together_layout
	if at.has_preview_room():
		node.global_position.y = at.preview_bottom() - node.size.y


## The preview node on screen: the prompt row, else the sticky slot standing
## alone; null when neither (or it is going).
func _live_preview_node() -> Control:
	if _prompt_preview_root != null and is_instance_valid(_prompt_preview_root) \
			and not _prompt_preview_root.is_queued_for_deletion():
		return _prompt_preview_root
	var node := _stack_hover_root()
	if node != null and node.get_parent() == self and not node.is_queued_for_deletion():
		return node
	return null


## Deferred after a preview node goes: with none left, an All Together
## table's log takes back the room it made (`_preview_position`).
func _release_preview_room() -> void:
	# Deferred: the board may be on its way out by now.
	if not is_inside_tree() or not is_instance_valid(_board):
		return
	var at: AllTogetherLayout = _board.all_together_layout
	if is_instance_valid(at) and _live_preview_node() == null:
		at.set_preview_room(0.0)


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
		_board.look.hide_card_preview()
	_prompt_preview_root = null
	_prompt_preview_card = null
	if had_row:
		prompt_previews_changed.emit()
		_release_preview_room.call_deferred()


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
		box.z_index = BoardZ.CHOICE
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
		_board.look.hide_card_preview()
		if was_in_row:
			prompt_previews_changed.emit() # The row lost its last hint_<i> slot
		else:
			_release_preview_room.call_deferred()
	_stack_hover_preview = null


## Deferred one frame so the preview has a laid-out size to pin by; created
## hidden, so it first draws already in place (no top-left flash).
func _position_stack_hover_preview() -> void:
	await get_tree().process_frame
	var node := _stack_hover_root()
	if node == null or node.get_parent() != self:
		return # Gone, or riding in the prompt row (which positions itself)
	node.global_position = _preview_position(node)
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
	_board.set_action_buttons_visible(false)

	# Bottom edge: clear the mobile bottom bar AND always sit above the hand
	# toggle/sort buttons. Check the BUTTONS themselves — the desktop layout
	# hides HandButtonStack and reparents the buttons to the board root, so
	# the container's rect says nothing about where they actually are.
	var viewport_h: float = _board.get_viewport_rect().size.y
	var bottom_y: float = viewport_h - (130.0 if _board.mobile.is_mobile_layout else 12.0)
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
		texts.append(_board.translated_text(option))
	_choice_panel = ChoicePanel.new()
	_choice_panel.build(_board.translated_text(prompt), texts, card_ids, source_refs, bottom_y,
			_board.mobile.is_mobile_layout)
	_choice_panel.option_pressed.connect(_board.input_router.choice_option_pressed)
	_choice_panel.option_hovered.connect(_on_choice_option_hovered)
	_choice_panel.option_unhovered.connect(_on_choice_option_unhovered)
	add_child(_choice_panel)
	_board.log_chat.set_prompt_dim(true)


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
	_board.highlights.set_card_attention({}, false)
	_board.log_chat.set_prompt_dim(false)
	_board.set_action_buttons_visible(true)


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
	OverlayGridUtil.set_gallery_hover(card, _board.look.show_card_zoom)
	card.card_clicked.connect(func(c: Control) -> void:
		_board.look.show_card_zoom(c.card_data, 0))
	# Hover mirrors the card to the big right-side preview panel (no-op on
	# mobile, which uses tap-to-zoom instead).
	card.mouse_entered.connect(func() -> void:
		_board.look.show_card_preview(card.card_data, 0))
	card.mouse_exited.connect(_board.look.hide_card_preview)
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
	var stack: EffectStackPanel = _board.effect_stack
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
		_board.highlights.set_card_attention(ref, true)


func _on_choice_option_unhovered(index: int) -> void:
	if _choice_panel == null:
		return
	var ref := _choice_panel.source_ref(index)
	if not ref.is_empty():
		_board.highlights.set_card_attention(ref, false)
