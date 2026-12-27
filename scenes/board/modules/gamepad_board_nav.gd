class_name GamepadBoardNav
extends Node
## Controller navigation for the game board (presentation-only module).
##
## ONE directional graph, ONE cursor: playmat slots, hand cards, action-panel
## buttons, hand-button stacks, system buttons, the log/chat panel, tracker
## labels, choice buttons and the prompt-preview mini cards (hint_<i>, the
## "Effect source" row) are all nodes of the BoardNavGraph adjacency map
## (CursorMap resolves it, tie-breaking multi-target directions by the
## last-10-visited history). Cards, slots AND buttons keep their pointer
## picking and never receive Godot focus — on pad_confirm this module names
## the element under the cursor to BoardInputRouter, which makes the intent
## a click there makes (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#182);
## it fakes no pointer press (check_board_intents.py).
##
## THE FOCUS INVARIANT: while the board is the top focus context, NO control
## holds real focus (the context provider always answers null) — otherwise
## the mirrored ui_* events would double-drive the focused control. Real
## focus exists only inside registered modals/menus and, deliberately, the
## chat LineEdit while typing (fenced by GamepadInput's text-editing guard).
##
## SelectionController.selection_context_changed picks where the cursor
## lands and which elements confirm acts on; hand/choice/confirm prompts
## still jail movement to their own elements, but zone/strategy targeting
## leaves the WHOLE board walkable so the player can inspect any state
## mid-decision (validity gates confirm, not movement). The map's
## skip-through rule keeps movement spatial between valid stops. The
## bumpers jump to the peripheral modules (LB = game log/chat, RB = turn
## tracker) and work DURING prompts — any active jail is suspended while
## bumper focus is active and restored on return.
##
## Select cycles the cursor between the effects area (choice buttons +
## pending-effect stack rows) and the board. During a mandatory choice the
## board side of the cycle is a READ-ONLY roam (dpad + Y; A opens the
## pile/stack viewers like the mouse, but card plays, buttons and End Main
## are gated) — Select or B returns to the choice. When no effects area is
## up, Select keeps its chat binding.
##
## Overlays suspend the module (same visibility set as game_board's
## ui_cancel ladder); registered modal dialogs suspend it via the focus
## context stack.
##
## Never loaded by the harness stub or headless server board — no RPC-surface
## impact.

## Emitted on every cursor move, context change and bumper transition —
## consumed by NavDebugOverlay and the UI tests.
signal nav_state_changed

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
const CURSOR_COLOR := Color(0.35, 1.0, 0.55, 0.95)
const CURSOR_PAD := 4.0
const DEFAULT_ELEMENT := "bot_z2"
## Where the cursor first lands when the gamepad takes over in free browse.
const BROWSE_DEFAULT := "ap_end_main"
## Zone-index prompts: _ctx_valid carries zone indices that _ctx_valid_ids
## maps to <side>_z<n> element ids (strategy_target maps its own ids).
const ZONE_SLOT_MODES: Array[String] = ["card_to_zone", "zone_target", "zones_target"]
## Frames after the device flips to gamepad mode during which pad_* actions
## are swallowed: the physical press that switched modes injects its logical
## twin a frame later, which must not activate the element the cursor just
## landed on (with buttons as graph nodes, that twin would e.g. press End
## Main). The switching press only wakes the cursor.
const TAKEOVER_GRACE_FRAMES := 2

## Board overlay properties whose visibility suspends the module (same set as
## the ui_cancel ladder in game_board._input). Most also register_modal; the
## card zoom does not, so its visibility_changed is watched directly.
const OVERLAY_PROPS: Array[String] = ["card_zoom_overlay", "deck_arrange_overlay",
		"card_pool_select_overlay", "deck_search_overlay",
		"discard_view_overlay", "monster_deck_view_overlay",
		"zone_stack_view_overlay"]

var _board: Node
## The board's session (BoardModule.find_session, kept from _ready).
var _session: GameSession
var _table: TableView
## Current graph node id ("" = cursor parked; pointer is the active device).
var _element: String = ""
var _map: CursorMap = CursorMap.new({})
var _mode: String = "none"
var _ctx_valid: Array[int] = []
var _ctx_board_pid: int = -1
var _ctx_hand_pid: int = -1
## Landing/validity set for zone/strategy modes: element ids the prompt
## belongs to (initial landing + confirm gating). Movement is NOT restricted
## to it — the cursor roams the whole board during these prompts.
var _ctx_elements: Dictionary = {}
var _cursor: Panel = null
var _previewing_card: bool = false
## Card under the hand cursor — survives reorders (sorting rewrites the
## numeric index but the card ref stays valid).
var _cursor_card: Control = null
## Hand card currently raised by the cursor (drives the same hover tween the
## mouse uses via card._on_mouse_entered/_on_mouse_exited).
var _hovered_card: Control = null
## Choice button under the cursor (synthesized mouse_entered/exited drive the
## same preview-retarget handlers the pointer path uses).
var _hovered_choice: Button = null
## Pending-effect row hbox under the cursor (synthesized mouse signals drive
## the same attention pulse + sticky preview the pointer path uses).
var _hovered_stack: Control = null
## Prompt-preview mini card under the cursor (synthesized mouse signals drive
## the same big right-side preview the pointer path uses).
var _hovered_hint: Control = null
## Pile display (deck/discard/monster deck) under the cursor (synthesized
## mouse signals drive the count badge + discard top-card preview).
var _hovered_pile: Control = null
## Select-toggle memory: the element on the far side of the last jump ("" =
## none). Swapped on every toggle so Select bounces between the same two spots.
var _select_return: String = ""
## True while the cursor roams the board away from a mandatory choice — the
## jail is suspended; confirm only opens the read-only viewers and
## play/end-main are gated.
var _choice_roaming := false
## Armed by a hand-initiated play: when the selection context clears, the
## cursor returns to the hand (left neighbor -> right neighbor -> Sort)
## instead of staying on the action panel.
var _pending_hand_return := false
var _play_origin_index := 0
var _play_origin_card: Control = null
## Bumper focus state: {"element": id to return to, "target": "log"|"tracker"}.
## Empty = no bumper focus active.
var _bumper_return: Dictionary = {}
## True while a modal/overlay blocks the board (focus context or overlay).
var _modal_suspended := false
## Where to restore the cursor when the modal closes:
## {"element": String, "card": Control|null, "mode": String}. Empty = nothing saved.
var _suspend_return: Dictionary = {}
## Whether RB temporarily un-collapsed a prompt-collapsed tracker.
var _tracker_uncollapsed := false
## Process frame of the last pointer->gamepad switch (see TAKEOVER_GRACE_FRAMES).
var _takeover_frame := -TAKEOVER_GRACE_FRAMES - 1
## What each kind of element does (`_define_kinds`): the `_resolve` kind, or
## the id of a button with its own A, to its definition.
var _kinds: Dictionary[String, ElementKind] = _define_kinds()


func _ready() -> void:
	_board = get_parent()
	_session = BoardModule.find_session(self)
	_table = BoardModule.find_table(self)
	GamepadHelper.gamepad_detected.connect(_on_gamepad_detected)
	GamepadHelper.pointer_detected.connect(_on_pointer_detected)
	GamepadHelper.context_stack_changed.connect(_on_context_stack_changed)
	# THE FOCUS INVARIANT: the board's focus context always answers null.
	GamepadHelper.push_focus_context(_board, func() -> Control: return null)
	var selection: SelectionController = _board.get_node_or_null("SelectionController")
	if selection:
		selection.selection_context_changed.connect(_on_selection_context_changed)
		selection.action_buttons_changed.connect(_on_action_buttons_changed)
		selection.prompt_previews_changed.connect(_on_prompt_previews_changed)
	# By node, not `_board.mobile`: the board's @onready fields are still
	# unset while its children run _ready.
	var mobile := _board.get_node_or_null("MobileLayout") as MobileLayout
	if mobile:
		mobile.fab.toggled.connect(_on_fab_toggled)
	# The board's @onready refs (its hands, `effect_stack`) resolve after
	# this module's _ready (children ready first) — connect once the board
	# has finished.
	_connect_board_signals.call_deferred()


func _connect_board_signals() -> void:
	_effect_stack().rows_changed.connect(_on_stack_rows_changed)
	for hand: CardManager in _board.player_hands:
		if hand:
			hand.cards_reordered.connect(_on_hand_reordered.bind(hand))
	# The card zoom never registers a modal (no focus-context push), so watch
	# every suspending overlay's visibility directly; for the registered ones
	# this doubles the context-stack signal, which the transition guard eats.
	for prop in OVERLAY_PROPS:
		var overlay: CanvasItem = _board.get(prop)
		if overlay:
			overlay.visibility_changed.connect(_on_context_stack_changed)
	_modal_suspended = _modal_blocked()
	# Entering a match with the pad already active (menus navigated by pad)
	# never fires gamepad_detected — that's a transition signal — so without
	# this the board shows no cursor until some press happens to wake it.
	if GamepadHelper.is_using_gamepad():
		_on_gamepad_detected()


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(_board)


func _unhandled_input(event: InputEvent) -> void:
	if not _is_active():
		return
	if int(Engine.get_process_frames()) <= _takeover_frame + TAKEOVER_GRACE_FRAMES:
		return # The mode-switching press only wakes the cursor.
	if event.is_action_pressed("pad_focus_log"):
		_bumper("log")
	elif event.is_action_pressed("pad_focus_tracker"):
		_bumper("tracker")
	elif event.is_action_pressed("pad_end_main"):
		if not _choice_roaming: # Roaming is inspect-only
			_press_primary()
	elif event.is_action_pressed("pad_play_card_invasion"):
		_try_play_hovered(CardEnums.ActionType.INVADE)
	elif event.is_action_pressed("pad_play_card_rage"):
		_try_play_hovered(CardEnums.ActionType.GAIN_RAGE)
	elif event.is_action_pressed("pad_chat"):
		# Select cycles cursor <-> effects area when one is up; chat otherwise.
		if not _handle_select_toggle():
			_open_chat()
	elif event.is_action_pressed("pad_nav_left"):
		_move("left")
	elif event.is_action_pressed("pad_nav_right"):
		_move("right")
	elif event.is_action_pressed("pad_nav_up"):
		_move("up")
	elif event.is_action_pressed("pad_nav_down"):
		_move("down")
	elif event.is_action_pressed("pad_confirm"):
		_confirm()
	elif event.is_action_pressed("pad_inspect"):
		_inspect()
	else:
		return
	get_viewport().set_input_as_handled()


func _is_active() -> bool:
	if not GamepadHelper.is_using_gamepad():
		return false
	if not GamepadHelper.is_top_context(_board):
		return false
	return not any_overlay_open()


## Same overlay set (and priority meaning) as the ui_cancel ladder in
## game_board._input — any of these open means the board is not in control.
## Public: the lesson layer lifts its dim and pulses nothing while one is
## open (hunterdurbin/godzilla-sim-issue-tracker#190).
func any_overlay_open() -> bool:
	for prop in OVERLAY_PROPS:
		var overlay: CanvasItem = _board.get(prop)
		if overlay and overlay.visible:
			return true
	return false


# --- Graph lifecycle ---

## Rebuild the adjacency map from the live board (hand size, choice buttons,
## layout). Cheap (~70 small dict entries), runs at the top of every input
## action; CursorMap keeps its visited history across swaps.
func _rebuild_map() -> void:
	_map.set_map(BoardNavGraph.build(_graph_ctx()))


## The ONE BoardNavGraph.build ctx — shared by the live map and
## debug_graph() so the F3 overlay can never drift from what the cursor
## actually walks.
func _graph_ctx() -> Dictionary:
	return {
		"mobile": _board.mobile.is_mobile_layout,
		"hand_count": _hand_mgr().managed_cards.size() if _hand_mgr() else 0,
		"opp_hand_count": _opp_hand_mgr().managed_cards.size() if _opp_hand_mgr() else 0,
		"hand_at_top": _hand_at_top(),
		"tracker_count": _tracker_labels().size(),
		"choice_count": _choice_buttons().size(),
		"stack_count": _stack_row_count(),
		"hint_count": _hint_count(),
		"zone_jail_side": _zone_jail_side(),
		"rect_of": _rect_of,
		"row_boards": _targets().row_board_count(),
	}


## Free roam: zone prompts no longer seal the graph — always "". The
## ZONE_JAIL_EDGES machinery in BoardNavGraph stays dormant behind this.
func _zone_jail_side() -> String:
	return ""


func _rect_of(id: String) -> Rect2:
	var control := _resolve_control(id)
	return control.get_global_rect() if control and control.is_inside_tree() else Rect2()


# --- Device / context transitions ---

func _on_gamepad_detected() -> void:
	_takeover_frame = int(Engine.get_process_frames())
	if _modal_suspended:
		return # The modal's own context grabs focus; no ring behind it.
	_rebuild_map()
	if _mode != "none":
		_apply_context()
	elif _element != "" and _element_valid(_element):
		_update_cursor()
	else:
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])


func _on_pointer_detected() -> void:
	_pending_hand_return = false
	_bumper_return.clear()
	_select_return = ""
	_choice_roaming = false
	_suspend_return.clear()
	_element = ""
	_hide_cursor()
	nav_state_changed.emit()


## A modal took over or released the board (focus-context push/pop or one of
## the suspending overlays toggling visibility): park the cursor on the way
## in, restore it on the way out. Transition-guarded — nested modals and
## duplicate notifications are no-ops.
func _on_context_stack_changed() -> void:
	if not is_inside_tree():
		return # Teardown pop from _exit_tree.
	var blocked := _modal_blocked()
	if blocked == _modal_suspended:
		return
	_modal_suspended = blocked
	if not GamepadHelper.is_using_gamepad():
		_suspend_return.clear() # The pointer path parks/restores on its own.
		return
	if blocked:
		_suspend_cursor()
	else:
		_resume_cursor()


func _modal_blocked() -> bool:
	return not GamepadHelper.is_top_context(_board) or any_overlay_open()


## Park like _on_pointer_detected, but keep the roam/bumper/select state —
## the modal is temporary and the cursor comes back where it was.
func _suspend_cursor() -> void:
	if _element != "":
		_suspend_return = {"element": _element, "card": _cursor_card, "mode": _mode}
	_element = ""
	_hide_cursor()
	nav_state_changed.emit()


func _resume_cursor() -> void:
	var saved_element: String = _suspend_return.get("element", "")
	var saved_card: Control = _suspend_return.get("card", null)
	var saved_mode: String = _suspend_return.get("mode", "none")
	_suspend_return.clear()
	_rebuild_map()
	# The selection context changed under the modal (an effect resolved behind
	# a viewer): the saved spot is stale — let the new prompt place the cursor.
	if saved_mode != _mode or (saved_element == "" and _mode != "none"):
		_apply_context()
		return
	# Same trick as _on_hand_reordered: the fan may have been sorted or
	# shrunk while suspended — rebind the index to the remembered card ref.
	if _is_fan_element(saved_element) and is_instance_valid(saved_card):
		var on_opp := saved_element.begins_with("opp_hand_")
		var hand := _opp_hand_mgr() if on_opp else _hand_mgr()
		var prefix := "opp_hand" if on_opp else "hand"
		var idx := hand.managed_cards.find(saved_card) if hand else -1
		if idx >= 0 and _element_valid("%s_%d" % [prefix, idx]):
			place_cursor("%s_%d" % [prefix, idx])
			return
	if saved_element != "" and _element_valid(saved_element):
		place_cursor(saved_element)
		return
	_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])


func _on_selection_context_changed(ctx: Dictionary) -> void:
	_mode = ctx.get("mode", "none")
	_ctx_valid = ctx.get("valid", [] as Array[int])
	_ctx_board_pid = ctx.get("board_pid", -1)
	_ctx_hand_pid = ctx.get("hand_pid", -1)
	_rebuild_ctx_elements()
	# While a modal is up, record the mode but don't repaint the ring behind
	# it — _resume_cursor sees the mode mismatch on close and applies then.
	if not GamepadHelper.is_using_gamepad() or _modal_suspended:
		return
	_apply_context()


## The action-button set changed under the cursor (enable/disable/visibility
## churn after every action) — revalidate instead of yanking focus around.
func _on_action_buttons_changed() -> void:
	if not GamepadHelper.is_using_gamepad() or _element == "":
		return
	_rebuild_map()
	if not _element_valid(_element):
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])
	else:
		_update_cursor()


## Mobile FAB expand/collapse: the grid buttons are only mapped while
## expanded — move the cursor in on expand, back out on collapse.
func _on_fab_toggled(expanded: bool) -> void:
	if not _is_active():
		return
	_rebuild_map()
	if expanded:
		for id in ["ap_play_battle", "ap_play_monster", "ap_play_strategy", "ap_gain_rage", "ap_invade"]:
			if _element_valid(id):
				place_cursor(id)
				return
		place_cursor("ap_fab_main")
	elif not _element_valid(_element):
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])


## Translate the prompt context into the set of map elements the prompt
## belongs to (zone/strategy modes only). Feeds initial landing,
## _ctx_valid_ids and the card_to_zone confirm gate — movement itself is
## unrestricted during these prompts.
func _rebuild_ctx_elements() -> void:
	_ctx_elements.clear()
	match _mode:
		"card_to_zone", "zone_target", "zones_target":
			# All eight target-board zones count as prompt elements;
			# _ctx_valid only decides where the cursor first lands and (via
			# the selection layer) which zones confirm acts on.
			var side := _side_for_pid(_ctx_board_pid)
			for zone_num in range(1, 9):
				_ctx_elements["%s_z%d" % [side, zone_num]] = true
		"strategy_target", "play_strategy":
			var side := _side_for_pid(_ctx_board_pid)
			for strat_idx in _ctx_valid:
				_ctx_elements["%s_strategy_%d" % [side, strat_idx]] = true


func _apply_context() -> void:
	# A context change while bumper focus is active force-returns first — the
	# new prompt decides where the cursor lands (and, for jailed modes, where
	# it may sit). The Select-toggle memory resets for the same reason.
	if not _bumper_return.is_empty():
		_bumper_exit(false)
	_select_return = ""
	_choice_roaming = false
	_rebuild_map()
	match _mode:
		"hand_select", HandDiscardAsk.KIND, HandCardAsk.KIND:
			var valid := _hand_valid_indices()
			if valid.is_empty():
				_hide_cursor()
			elif _element.begins_with("hand_") and _hand_index() in valid:
				_update_cursor() # already on a selectable card (a re-announce): stay
			else:
				place_cursor("hand_%d" % valid[0])
		"card_to_zone", "zone_target", "zones_target", "strategy_target", "play_strategy":
			var first := _first_ctx_element()
			if first != "":
				place_cursor(first)
		"opponent_choice":
			_enter_opponent_choice()
		"choice":
			if not _choice_buttons().is_empty():
				place_cursor("choice_0")
		"confirm":
			place_cursor("ap_confirm")
		_:
			if _pending_hand_return:
				_pending_hand_return = false
				_return_cursor_to_hand_after_play()
			elif _element == "" or not _element_valid(_element):
				_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])
			else:
				_update_cursor()
	nav_state_changed.emit()


## The choose-opponent prompt (All Together; OpponentChoiceAsk): the
## whole board stays walkable, the cursor lands on the first lit card of a
## target pick or mid-board on the first candidate, and the candidate under
## it is ringed bold.
func _enter_opponent_choice() -> void:
	var asks := _asks()
	var lit: Dictionary[int, Array] = asks.view.lit if asks else ({} as Dictionary[int, Array])
	# Still on a candidate's board (the next card of a pick): stay on that
	# board, on its first lit card when the cursor is not on one.
	var here := _resolve(_element) if _element != "" else {}
	var seats: Array[int] = _ctx_valid.duplicate()
	var here_pid := int(here.get("pid", -1))
	if here_pid in seats:
		var here_lit: Array = lit.get(here_pid, [])
		if here_lit.is_empty() or (here.get("kind", "") == "zone" and int(here["idx"]) in here_lit):
			place_cursor(_element)
			return
		seats.erase(here_pid)
		seats.push_front(here_pid)
	var land := OpponentChoiceAsk.landing(seats, lit)
	if land.x < 0:
		return
	var id := BoardTargets.element_id(_side_for_pid(land.x), "z%d" % (land.y + 1))
	if _element_valid(id):
		place_cursor(id)


## The board's open ask (BoardAsks); null on a board without one.
func _asks() -> BoardAsks:
	return _board.get("asks")


## The gesture the cursor's element `entry` (a `_resolve` result) makes on
## its board: its zone, or the board itself; null off every board.
func _board_gesture(entry: Dictionary) -> BoardGesture:
	var pid := int(entry.get("pid", -1))
	if pid < 0:
		return null
	if entry.get("kind", "") == "zone":
		return BoardGesture.zone(pid, int(entry["idx"]), &"pad")
	return BoardGesture.board(pid, &"pad")


func _first_ctx_element() -> String:
	# Keep the cursor where it is when it's already on a prompt element.
	if _ctx_elements.has(_element):
		return _element
	# Battle-card play parks the cursor on the player's own monster zone —
	# a stray confirm there can't misplay into an unintended zone.
	if _mode == "card_to_zone":
		var monster_id := _monster_zone_id()
		if monster_id != "" and _ctx_elements.has(monster_id) and _element_valid(monster_id):
			return monster_id
	# Wake up on a prompt-actionable element first — the prompt set spans all
	# eight zones, but landing on one the prompt rejects would read as broken.
	var preferred: Array = _ctx_valid_ids()
	preferred.sort()
	var rest: Array = _ctx_elements.keys().filter(
			func(id: String) -> bool: return id not in preferred)
	rest.sort()
	for id: String in preferred + rest:
		if _element_valid(id):
			return id
	return ""


## Element id of the ctx board's monster-zone slot, "" if none. Reads the
## synced Slot.has_monster_marker rather than game state so it also works on
## the multiplayer client (no turn_manager there).
func _monster_zone_id() -> String:
	var side := _side_for_pid(_ctx_board_pid)
	var board := _board_for_side(side)
	if board == null:
		return ""
	for i in range(board.zone_slots.size()):
		var slot: Slot = board.zone_slots[i]
		if slot and slot.has_monster_marker:
			return "%s_z%d" % [side, i + 1]
	return ""


## Element ids the prompt actually accepts — in zone modes a subset of
## _ctx_elements (which spans all eight zones); elsewhere the set itself.
func _ctx_valid_ids() -> Array:
	if _mode not in ZONE_SLOT_MODES:
		return _ctx_elements.keys()
	var side := _side_for_pid(_ctx_board_pid)
	return _ctx_valid.map(func(zone_idx: int) -> String:
		return "%s_z%d" % [side, zone_idx + 1])


## Deterministic relocation when the element under the cursor disappears:
## most recent valid history entry, then any spatial neighbor, then the
## given fallbacks. Never grabs real focus.
func _relocate_cursor(fallbacks: Array) -> void:
	var hist := _map.visited()
	for i in range(hist.size() - 1, -1, -1):
		if hist[i] != _element and _element_valid(hist[i]):
			place_cursor(hist[i])
			return
	if _element != "":
		for dir in ["right", "left", "up", "down"]:
			var target := _map.next(_element, dir, _element_valid)
			if target != "":
				place_cursor(target)
				return
	for id: String in fallbacks:
		if _element_valid(id):
			place_cursor(id)
			return
	_hide_cursor()


# --- Movement ---

func _move(dir: String) -> void:
	_rebuild_map()
	if _element == "":
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])
		return
	# On the log panel up/down step through the rows (each previews its
	# first card chip) and left/right through a row's chips; past the
	# row's chips, left/right (and the graph edges) leave the panel
	# (hunterdurbin/godzilla-sim-issue-tracker#123 row 15).
	if _element == "log_panel":
		var view := _log_view()
		if view and (dir == "up" or dir == "down"):
			view.pad_step_row(-1 if dir == "up" else 1)
			_refresh_preview()
			return
		if view and view.pad_step_chip(-1 if dir == "left" else 1):
			_refresh_preview()
			return
	var target := _map.next(_element, dir, _element_valid)
	if target == "":
		return
	# Walking out of the bumper region resumes normal browsing: B goes back
	# to meaning "cancel". (During prompts bumper focus can't walk out —
	# _jail_allows.)
	if not _bumper_return.is_empty() and not _in_bumper_region(target):
		_bumper_exit_cleanup()
	place_cursor(target)


## Puts the cursor on element `id`. The one way it moves to another element
## (dpad, prompts, returns), and how the UI tests place it. It checks no
## validity or jail itself, and it presses nothing: only pad_confirm names
## the element to BoardInputRouter (ADR 0009).
func place_cursor(id: String) -> void:
	_clear_preview()
	_element = id
	var view := _log_view()
	if view:
		if id == "log_panel":
			view.pad_step_row(0) # lands on the newest row
		else:
			view.pad_clear()
	_map.push_visited(id)
	if _mode == "opponent_choice":
		var asks := _asks()
		if asks:
			asks.point(_board_gesture(_resolve(id)))
	# Landing back on the effects area by any route ends the roam.
	if _choice_roaming and _in_effects_region(id):
		_choice_roaming = false
	_update_cursor()
	_scroll_element_into_view(id)
	nav_state_changed.emit()


## Jailed columns can scroll: bring the entered row/button into its
## ScrollContainer's viewport (the per-frame follow tracks the motion).
func _scroll_element_into_view(id: String) -> void:
	if id.begins_with("stack_"):
		var stack := _effect_stack()
		if stack:
			stack.ensure_row_visible(_id_index(id))
		return
	if not id.begins_with("choice_"):
		return
	var control := _resolve_control(id)
	if control == null or not control.is_inside_tree():
		return
	var ancestor := control.get_parent()
	while ancestor and not (ancestor is ScrollContainer):
		ancestor = ancestor.get_parent()
	if ancestor:
		(ancestor as ScrollContainer).ensure_control_visible(control)


# --- Validity ---

## Whether the cursor may rest on `id`: the active jail (prompt mode or
## bumper focus) first, then the element's own visibility/enabled state.
func _element_valid(id: String) -> bool:
	return _jail_allows(id) and _element_usable(id)


func _jail_allows(id: String) -> bool:
	# Bumper focus suspends the prompt jail but restricts movement to the
	# bumper region's own nodes; in free browse the rest of the graph stays
	# open (walking out simply clears the return point).
	if not _bumper_return.is_empty():
		if _in_bumper_region(id):
			return true
		if _mode != "none":
			return false
	# Select-toggle roam suspends the choice jail entirely (inspect-only —
	# activation is gated in the input handlers, not here).
	if _choice_roaming:
		return true
	match _mode:
		"hand_select", HandDiscardAsk.KIND, HandCardAsk.KIND:
			return id.begins_with("hand_")
		"choice":
			# The pending-effect rows are part of the effects area — the dpad
			# may travel choice <-> stack while the prompt is up. The hint_<i>
			# preview cards are deliberately NOT admitted: the choice buttons
			# already retarget the preview, and roam (Select) reaches them.
			return id.begins_with("choice_") or id.begins_with("stack_")
		"confirm":
			return id == "ap_confirm" or id == "ap_cancel"
	# Zone/strategy targeting included: the cursor roams the whole board so
	# any state can be inspected mid-decision — validity gates confirm.
	return true


func _element_usable(id: String) -> bool:
	var entry := _resolve(id)
	return not entry.is_empty() and _kind_of(id, entry).is_usable(entry)


func _hand_valid_indices() -> Array[int]:
	var out: Array[int] = []
	var hand := _hand_mgr()
	if hand == null:
		return out
	if hand.selection_mode and not hand.selectable_indices.is_empty():
		# A pick the IntentPolicy narrowed to nothing selects index -1
		# (AskContext.light_hand_cards): no card.
		for i: int in hand.selectable_indices:
			if i >= 0 and i < hand.managed_cards.size():
				out.append(i)
		return out
	for i in range(hand.managed_cards.size()):
		out.append(i)
	return out


func _opp_hand_valid_indices() -> Array[int]:
	var out: Array[int] = []
	var opp := _opp_hand_mgr()
	for i in range(opp.managed_cards.size() if opp else 0):
		out.append(i)
	return out


# --- Bumper jumps (LB = log/chat, RB = turn tracker) ---

func _bumper(target: String) -> void:
	if not _bumper_return.is_empty():
		if _bumper_return.get("target", "") == target:
			_bumper_exit(true)
			return
		# The other bumper switches targets; the return point is preserved.
		_bumper_return["target"] = target
		_leave_bumper_region(_other_bumper(target))
		_enter_bumper_region(target)
		return
	_bumper_return = {"element": _element, "target": target}
	_enter_bumper_region(target)


## B (via the board's ui_cancel ladder) returns the cursor from bumper focus.
## Returns false when there is nothing to consume.
func consume_cancel_for_bumper_return() -> bool:
	if _bumper_return.is_empty() or not _is_active():
		return false
	_bumper_exit(true)
	return true


func _enter_bumper_region(target: String) -> void:
	if target == "log":
		if _board.mobile.is_mobile_layout:
			_board.mobile.trays.set_log_open(true)
		_board.log_chat.set_cursor_hover(true)
		_rebuild_map()
		place_cursor("log_panel")
		return
	# Turn tracker: temporarily un-collapse a prompt-collapsed tracker so RB
	# never feels dead; restored on return.
	if _board.mobile.is_mobile_layout:
		_board.mobile.trays.set_tracker_open(true)
	elif _board.turn_tracker.is_collapsed():
		_board.turn_tracker.set_collapsed(false)
		_tracker_uncollapsed = true
	_rebuild_map()
	var labels := _tracker_labels()
	if labels.is_empty():
		return
	# Re-enter at the last visited label (history), else the top one.
	var hist := _map.visited()
	for i in range(hist.size() - 1, -1, -1):
		if hist[i].begins_with("trk_") and _element_valid(hist[i]):
			place_cursor(hist[i])
			return
	place_cursor("trk_0")


func _bumper_exit(move_back: bool) -> void:
	var back: String = _bumper_return.get("element", "")
	_bumper_exit_cleanup()
	if not move_back:
		return
	_rebuild_map()
	if back != "" and _element_valid(back):
		place_cursor(back)
	else:
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])
	nav_state_changed.emit()


## Close trays / restore collapse without moving the cursor.
func _bumper_exit_cleanup() -> void:
	var target: String = _bumper_return.get("target", "")
	_bumper_return.clear()
	_leave_bumper_region(target)


func _leave_bumper_region(target: String) -> void:
	if target == "log":
		_board.log_chat.set_cursor_hover(false)
		if _board.mobile.is_mobile_layout:
			_board.mobile.trays.set_log_open(false)
	elif target == "tracker":
		if _board.mobile.is_mobile_layout:
			_board.mobile.trays.set_tracker_open(false)
		elif _tracker_uncollapsed:
			_tracker_uncollapsed = false
			_board.update_tracker_collapse()


func _in_bumper_region(id: String) -> bool:
	return id == "log_panel" or id.begins_with("trk_")


func _other_bumper(target: String) -> String:
	return "tracker" if target == "log" else "log"


# --- Select toggle (effects area <-> board) ---

func _in_effects_region(id: String) -> bool:
	return id.begins_with("choice_") or id.begins_with("stack_")


## The toggle exists while a choice prompt is up or (in free browse) while
## the pending-effects panel has rows. Other prompt modes don't offer it —
## Select falls through to chat there.
func _effects_toggle_available() -> bool:
	if _mode == "choice":
		return not _choice_buttons().is_empty()
	return _mode == "none" and _stack_row_count() > 0


## Select cycles the cursor between the effects area (choice buttons +
## pending-effect rows) and the board. The two sides swap through
## _select_return, so repeated presses bounce between the same two spots.
## Returns false when unavailable — the caller falls back to opening chat.
func _handle_select_toggle() -> bool:
	_rebuild_map()
	if not _effects_toggle_available():
		return false
	# Bumper focus is a separate state machine — restore trays/collapse
	# before jumping (without moving the cursor; the jump does that).
	if not _bumper_return.is_empty():
		_bumper_exit_cleanup()
	var back := _select_return
	_select_return = _element
	if _in_effects_region(_element):
		# Effects -> board. During a mandatory choice this is an inspect-only
		# roam; set the flag BEFORE validity checks so the jail opens up.
		_choice_roaming = _mode == "choice"
		if back != "" and not _in_effects_region(back) and _element_valid(back):
			place_cursor(back)
			return true
		var hist := _map.visited()
		for i in range(hist.size() - 1, -1, -1):
			if hist[i] != _element and not _in_effects_region(hist[i]) and _element_valid(hist[i]):
				place_cursor(hist[i])
				return true
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])
		return true
	# Board -> effects.
	_choice_roaming = false
	if back != "" and _in_effects_region(back) and _element_valid(back):
		place_cursor(back)
		return true
	if _mode == "choice" and _element_valid("choice_0"):
		place_cursor("choice_0")
	elif _element_valid("stack_0"):
		place_cursor("stack_0")
	return true


## B while roaming the board away from a mandatory choice returns the cursor
## to the effects element it left (via the board's ui_cancel ladder, like the
## bumper return). Returns false when there is nothing to consume — B on the
## choice itself stays refused by the ladder (mandatory prompt).
func consume_cancel_for_effects_return() -> bool:
	if not _choice_roaming or not _is_active():
		return false
	_handle_select_toggle()
	return true


## Destination of the next Select press, for the glyph hint rows: "board"
## while the cursor is on the effects area, "effects" while it is anywhere
## else, "" when the toggle is unavailable. Consumed by EffectStackPanel and
## SelectionController's choice panel.
func select_toggle_target() -> String:
	if not _is_active() or not _effects_toggle_available():
		return ""
	return "board" if _in_effects_region(_element) else "effects"


## The stack panel rebuilt its rows (every effect_stack_changed): re-resolve
## so the ring and synthesized hover bind to the NEW row instances, clamping
## to the nearest surviving element when the focused row left the stack.
func _on_stack_rows_changed() -> void:
	if not GamepadHelper.is_using_gamepad() or not _element.begins_with("stack_"):
		return
	_rebuild_map()
	if _element_valid(_element):
		_update_cursor()
		nav_state_changed.emit()
		return
	var count := _stack_row_count()
	if count > 0:
		place_cursor("stack_%d" % (count - 1))
	elif _mode == "choice" and _element_valid("choice_0"):
		place_cursor("choice_0")
	else:
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])


## The prompt-preview row was (re)built/freed or the sticky slot joined/left
## it: re-resolve so the ring and synthesized hover bind to the NEW card
## instances, clamping to the last surviving hint when the focused one left.
func _on_prompt_previews_changed() -> void:
	if not GamepadHelper.is_using_gamepad() or not _element.begins_with("hint_"):
		return
	_rebuild_map()
	if _element_valid(_element):
		_update_cursor()
		nav_state_changed.emit()
		return
	var count := _hint_count()
	if count > 0:
		place_cursor("hint_%d" % (count - 1))
	else:
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])


# --- Element resolution ---

func _board_for_side(side: String) -> Control:
	return _targets().board_for_side(side)


func _side_for_pid(pid: int) -> String:
	return _targets().side_for_pid(pid)


## id -> {kind, control, idx, pid}; {} for unknown ids. The module-owned
## dynamic lists (the kinds with a `prefix`) resolve here; the playmat,
## button and log ids through the board's one name table (BoardTargets).
func _resolve(id: String) -> Dictionary:
	for kind_name in _kinds:
		var kind := _kinds[kind_name]
		if kind.prefix.is_empty() or not id.begins_with(kind.prefix):
			continue
		var idx := _id_index(id)
		var control: Control = kind.control_at.call(idx)
		var pid: int = kind.seat.call() if kind.seat.is_valid() else -1
		return {"kind": kind_name, "control": control, "idx": idx, "pid": pid} if control else {}
	return _targets().resolve_id(id)


func _targets() -> BoardTargets:
	return _board.board_targets


func _resolve_control(id: String) -> Control:
	return _resolve(id).get("control") as Control


# --- Element kinds ---

## One kind of element: when the cursor may rest on it, and what A and Y do
## there. The callables take the element's `_resolve` entry. The mode it is
## pressed in is the definition's business, but for two rules `_confirm`
## applies to every kind: the read-only roam (`on_a_looks`) and the
## choose-opponent prompt (`on_playmat`).
class ElementKind extends RefCounted:
	## A dynamic list's id prefix (`<prefix><i>`), "" for a kind BoardTargets
	## resolves; the i-th control (null past the end) and the list's seat.
	var prefix: String = ""
	var control_at: Callable
	var seat: Callable
	## On a player's board: in the choose-opponent prompt A picks that player.
	var is_playmat: bool = false
	## A looks (a viewer, a zoom) when no prompt takes the element, so it stays
	## live in the read-only roam.
	var a_looks: bool = false
	var _usable: Callable
	var _a: Callable
	var _y: Callable

	static func listed(id_prefix: String, control_of_index: Callable, seat_of_list := Callable()) -> ElementKind:
		var kind := ElementKind.new()
		kind.prefix = id_prefix
		kind.control_at = control_of_index
		kind.seat = seat_of_list
		return kind

	static func on_playmat() -> ElementKind:
		var kind := ElementKind.new()
		kind.is_playmat = true
		return kind

	## Replaces the default test, "drawn, and not a disabled button".
	func usable_when(test: Callable) -> ElementKind:
		_usable = test
		return self

	func on_a(action: Callable) -> ElementKind:
		_a = action
		return self

	func on_a_looks(action: Callable) -> ElementKind:
		a_looks = true
		return on_a(action)

	func on_y(action: Callable) -> ElementKind:
		_y = action
		return self

	func is_usable(entry: Dictionary) -> bool:
		if _usable.is_valid():
			return _usable.call(entry)
		var control: Control = entry["control"]
		if control == null or not control.is_visible_in_tree():
			return false
		return not (control is BaseButton and (control as BaseButton).disabled)

	func press_a(entry: Dictionary) -> void:
		if _a.is_valid():
			_a.call(entry)

	func press_y(entry: Dictionary) -> void:
		if _y.is_valid():
			_y.call(entry)


## Every kind the cursor can rest on. A new kind is one entry here (and its
## ids in BoardNavGraph); a kind with no `on_a` / `on_y` does nothing there.
func _define_kinds() -> Dictionary[String, ElementKind]:
	return {
		# Read-only in every mode: plays and picks belong to the hand_<i> row.
		"opp_hand": ElementKind.listed("opp_hand_", _opp_hand_card, _opp_hand_pid)
			.usable_when(func(entry: Dictionary) -> bool:
				return not PlayerBoardScript.is_in_flight(entry["control"]))
			.on_a_looks(_zoom_opp_hand).on_y(_zoom_opp_hand),
		# A card still flying in (FlightQueue) is not there yet: never zoomed early.
		"hand": ElementKind.listed("hand_", _hand_card, _hand_pid)
			.usable_when(func(entry: Dictionary) -> bool:
				return int(entry["idx"]) in _hand_valid_indices() \
						and not PlayerBoardScript.is_in_flight(entry["control"]))
			.on_a(_pick_or_play_hand_card).on_y(_zoom_hand),
		"tracker": ElementKind.listed("trk_", func(i: int) -> Control: return _at(_tracker_labels(), i))
			.on_a(func(entry: Dictionary) -> void:
				_board.turn_tracker.toggle_label(entry["control"] as Label)),
		"choice": ElementKind.listed("choice_", func(i: int) -> Control: return _at(_choice_buttons(), i))
			.on_a(_activate_button),
		"stack": ElementKind.listed("stack_", _stack_row).on_y(_zoom_stack_row),
		# The prompt's preview cards: A never selects there.
		"hint": ElementKind.listed("hint_", _hint_card).on_a_looks(_zoom_hint).on_y(_zoom_hint),
		"button": ElementKind.new().on_a(_activate_button),
		# A on a mobile tray toggle = the bumper path (slide the tray in, enter
		# it, B returns to the toggle), not a bare press that would open the
		# tray while the cursor stays stranded outside it.
		"sys_log": ElementKind.new().on_a(func(_entry: Dictionary) -> void: _bumper("log")),
		"sys_turns": ElementKind.new().on_a(func(_entry: Dictionary) -> void: _bumper("tracker")),
		# Mobile: always reachable, the bumper slides the tray in.
		"log": ElementKind.new()
			.usable_when(func(entry: Dictionary) -> bool:
				return _board.mobile.is_mobile_layout or entry["control"].is_visible_in_tree())
			.on_a(func(_entry: Dictionary) -> void: _open_chat()),
		"zone": ElementKind.on_playmat().on_a_looks(_click_zone).on_y(_zoom_place.bind(BoardIntent.PLACE_ZONE)),
		"strategy": ElementKind.on_playmat()
			.on_a_looks(func(entry: Dictionary) -> void:
				_router().strategy_slot_clicked(int(entry["pid"]), int(entry["idx"])))
			.on_y(_zoom_place.bind(BoardIntent.PLACE_STRATEGY)),
		"discard": ElementKind.on_playmat()
			.on_a_looks(_click_pile.bind(BoardIntent.PLACE_DISCARD))
			.on_y(_zoom_place.bind(BoardIntent.PLACE_DISCARD)),
		"monster_deck": ElementKind.on_playmat().on_a_looks(_click_pile.bind(BoardIntent.PLACE_MONSTER_DECK)),
		# Nothing to activate, as with the mouse.
		"deck": ElementKind.on_playmat(),
		"rage": ElementKind.on_playmat(),
		"cp": ElementKind.on_playmat(),
		"total": ElementKind.on_playmat(),
	}


## The definition of element `id`, resolved to `entry`.
func _kind_of(id: String, entry: Dictionary) -> ElementKind:
	return _kinds[id if _kinds.has(id) else entry["kind"]]


# --- Activation ---

## Play the hovered hand card via the given action — the intents of
## pressing the action button and clicking the card (the router and the
## action's handler do all gating). No-op outside free hand browsing.
func _try_play_hovered(action: CardEnums.ActionType) -> void:
	if not _element.begins_with("hand_") or _mode != "none":
		return
	var index := _hand_index()
	var card := _hand_card(index)
	if card == null:
		return
	# Unhover before any reparent the play may trigger (hover tween gotcha).
	_set_hovered_card(null)
	if _router().play_hand_card(_hand_mgr(), card, action):
		_pending_hand_return = true
		_play_origin_index = index
		_play_origin_card = card
	else:
		_update_cursor() # rejected: re-hover in place


func _confirm() -> void:
	_rebuild_map()
	var entry := _resolve(_element)
	if entry.is_empty():
		return
	var kind := _kind_of(_element, entry)
	# Inspect-only roam: A opens the read-only viewers and zooms, the same
	# left-click paths the mouse keeps during a mandatory choice. Everything
	# else (plays, buttons, prompt actions) stays dead.
	if _choice_roaming and not kind.a_looks:
		return
	# Choose-opponent prompt: A anywhere on a candidate's board picks that
	# player (on a lit card, the card too) — the click there.
	if _mode == "opponent_choice" and kind.is_playmat and _router().ask_gesture(_board_gesture(entry)):
		return
	kind.press_a(entry)


func _inspect() -> void:
	var entry := _resolve(_element)
	if not entry.is_empty():
		_kind_of(_element, entry).press_y(entry)


## A on a card of the acting hand: a pick while a prompt has the hand in
## selection mode; in free browse, a play of the card according to its type.
func _pick_or_play_hand_card(entry: Dictionary) -> void:
	var card: Control = entry["control"]
	var hand := _hand_mgr()
	if hand.selection_mode:
		_router().pick_hand_card(hand, card)
	elif _mode == "none" and "card_data" in card:
		match int(card.card_data.get("card_type", -1)):
			CardEnums.CardType.MONSTER:
				_try_play_hovered(CardEnums.ActionType.PLAY_MONSTER)
			CardEnums.CardType.BATTLE:
				_try_play_hovered(CardEnums.ActionType.PLAY_BATTLE)
			CardEnums.CardType.STRATEGY:
				_try_play_hovered(CardEnums.ActionType.PLAY_STRATEGY)


## A on a zone: the click the pointer makes there, through BoardInputRouter
## (the F4 editor, an ask that takes the slot, else an INSPECT: its viewer).
func _click_zone(entry: Dictionary) -> void:
	var pid := int(entry["pid"])
	var idx := int(entry["idx"])
	if _mode == "card_to_zone":
		# Free roam: the zone's gesture names its board, so an off-board zone
		# at the same index never misplays (ZoneSlotStage takes only its own
		# board's zones).
		_router().ask_gesture(BoardGesture.zone(pid, idx, &"pad"))
		return
	var picking := _mode == "zone_target" or _mode == "zones_target"
	_router().zone_slot_clicked(pid, idx)
	if picking:
		_update_cursor() # zones_target keeps selecting after a toggle


func _click_pile(entry: Dictionary, place: StringName) -> void:
	_router().pile_clicked(int(entry["pid"]), place, &"pad")


## Press a button element: the router does what its click does
## (BoardInputRouter.press_button) — never grab_focus (THE FOCUS INVARIANT).
func _activate_button(entry: Dictionary) -> void:
	var btn := entry["control"] as BaseButton
	if btn and btn.is_visible_in_tree() and not btn.disabled:
		_router().press_button(btn)


## pad_end_main: Confirm while a prompt shows it, otherwise End Main.
func _press_primary() -> void:
	var confirm: BaseButton = _board.btn_confirm
	var end_main: BaseButton = _board.btn_end_main
	if confirm.visible and not confirm.disabled:
		_router().press_button(confirm)
	elif end_main.visible and not end_main.disabled:
		_router().press_button(end_main)


## Y on a zone, strategy slot or discard pile: the top card's zoom, as a
## right-click there.
func _zoom_place(entry: Dictionary, place: StringName) -> void:
	var index := -1 if place == BoardIntent.PLACE_DISCARD else int(entry["idx"])
	_router().place_zoomed(int(entry["pid"]), place, index, &"pad")


func _zoom_hand(entry: Dictionary) -> void:
	var card: Control = entry["control"]
	if "card_data" in card:
		_board.look.show_card_zoom(card.card_data)


## The opponent's hand card (A and Y are both read-only here). Face-down
## fans (multiplayer, bot with hidden hand) stay roamable but zoom nothing.
func _zoom_opp_hand(entry: Dictionary) -> void:
	var card: Control = entry["control"]
	if "card_data" in card and not card.is_face_down:
		_board.look.show_card_zoom(card.card_data)


## The same view the pending-effect row's right-click opens.
func _zoom_stack_row(entry: Dictionary) -> void:
	var dict: Dictionary = CardData.get_card_by_id(_effect_stack().nav_row_base_id(int(entry["idx"])))
	if not dict.is_empty():
		_board.look.show_card_zoom(dict.duplicate(true), 0)


## The prompt-preview card: the exact call its pointer click makes (A and Y
## are both read-only here).
func _zoom_hint(entry: Dictionary) -> void:
	var data: Dictionary = _selection_ctrl().prompt_preview_card_data(int(entry["idx"]))
	if not data.is_empty():
		_board.look.show_card_zoom(data, 0)


func _open_chat() -> void:
	_board.log_chat.focus_chat()


# --- Cursor visual ---

## Sorting/reordering rewrites managed_cards; keep the cursor on the SAME
## card by rebinding the numeric index to the remembered card ref. Works for
## whichever fan row the cursor is on (both managers are connected).
func _on_hand_reordered(hand: CardManager) -> void:
	if not _is_fan_element(_element):
		return
	var on_opp := _element.begins_with("opp_hand_")
	if hand != (_opp_hand_mgr() if on_opp else _hand_mgr()):
		return
	var prefix := "opp_hand" if on_opp else "hand"
	# arrange_cards re-stamps fan z-indexes over the raised card — drop the
	# hover so _update_cursor re-applies it cleanly on the rebound card.
	_set_hovered_card(null)
	_rebuild_map()
	if is_instance_valid(_cursor_card):
		var idx := hand.managed_cards.find(_cursor_card)
		if idx >= 0:
			_element = "%s_%d" % [prefix, idx]
			_map.push_visited(_element)
			_update_cursor()
			nav_state_changed.emit()
			return
	# The cursor's card left the fan (played/discarded): move to the card on
	# its LEFT, else the one that slid into its slot from the right, else a
	# stop on the fan's PHYSICAL side (opp sort is hidden in multiplayer —
	# relocate skips invalid fallbacks).
	var valid := _opp_hand_valid_indices() if on_opp else _hand_valid_indices()
	if valid.is_empty():
		if on_opp != _hand_at_top(): # the emptied row's fan sits at the top
			_relocate_cursor(["ap_opp_sort_hand", "top_z3", DEFAULT_ELEMENT])
		else:
			place_cursor("ap_sort_hand")
		return
	var origin := _id_index(_element)
	var left := origin - 1
	while left >= 0 and left not in valid:
		left -= 1
	if left >= 0:
		place_cursor("%s_%d" % [prefix, left])
		return
	var right := origin
	while right < hand.managed_cards.size() and right not in valid:
		right += 1
	place_cursor("%s_%d" % [prefix, right if right in valid else valid[0]])


## After a hand-initiated play resolves: back into the hand on the played
## card's LEFT neighbor, else the card that slid into its slot, else the
## Sort button. If the card is somehow still in the hand (play cancelled or
## the visual removal lags), the cursor sits back on it and the
## cards_reordered rule finishes the job when it actually leaves.
func _return_cursor_to_hand_after_play() -> void:
	var hand := _hand_mgr()
	_rebuild_map()
	if hand == null:
		_relocate_cursor([BROWSE_DEFAULT, DEFAULT_ELEMENT])
		return
	var idx := hand.managed_cards.find(_play_origin_card) if is_instance_valid(_play_origin_card) else -1
	if idx < 0:
		if hand.managed_cards.is_empty():
			if _hand_at_top(): # hotseat P2 turn: the hand fan is the top one
				_relocate_cursor(["ap_opp_sort_hand", "top_z3", DEFAULT_ELEMENT])
			else:
				place_cursor("ap_sort_hand")
			return
		if _play_origin_index > 0:
			idx = mini(_play_origin_index - 1, hand.managed_cards.size() - 1)
		else:
			idx = mini(_play_origin_index, hand.managed_cards.size() - 1)
	place_cursor("hand_%d" % idx)


func _update_cursor() -> void:
	var target := _cursor_target()
	if target == null:
		_hide_cursor()
		return
	if _cursor == null:
		_cursor = Panel.new()
		_cursor.name = "GamepadCursor"
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0, 0, 0, 0)
		style.border_color = CURSOR_COLOR
		style.set_border_width_all(3)
		style.set_corner_radius_all(6)
		_cursor.add_theme_stylebox_override("panel", style)
		_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cursor.z_index = BoardZ.GAMEPAD_CURSOR
		_board.add_child(_cursor)
	_cursor_card = target if _is_fan_element(_element) else null
	_set_hovered_card(_cursor_card)
	_set_hovered_choice(target as Button if _element.begins_with("choice_") else null)
	var stack_hover: Control = null
	if _element.begins_with("stack_"):
		var stack := _effect_stack()
		stack_hover = stack.nav_row_hover(_id_index(_element)) if stack else null
	_set_hovered_stack(stack_hover)
	_set_hovered_hint(target if _element.begins_with("hint_") else null)
	var pile_hover: Control = null
	if _element.ends_with("_deck") or _element.ends_with("_discard") or _element.ends_with("_monster_deck"):
		pile_hover = target
	_set_hovered_pile(pile_hover)
	var rect := target.get_global_rect()
	_cursor.visible = true
	_cursor.global_position = rect.position - Vector2(CURSOR_PAD, CURSOR_PAD)
	_cursor.size = rect.size + Vector2(CURSOR_PAD, CURSOR_PAD) * 2.0
	_refresh_preview()


## The controller cursor raises the hovered hand card exactly like the mouse
## does — same enter/exit handlers, same tween, same restore.
func _set_hovered_card(card: Control) -> void:
	if card == _hovered_card:
		return
	if is_instance_valid(_hovered_card):
		_hovered_card._on_mouse_exited()
	_hovered_card = card
	if is_instance_valid(card):
		card._on_mouse_entered()


## Choice buttons keep their pointer hover handlers (preview retarget +
## board pulse) — the cursor synthesizes the same enter/exit signals.
func _set_hovered_choice(btn: Button) -> void:
	if btn == _hovered_choice:
		return
	if is_instance_valid(_hovered_choice):
		_hovered_choice.mouse_exited.emit()
	_hovered_choice = btn
	if is_instance_valid(btn):
		btn.mouse_entered.emit()


## Pending-effect rows likewise keep their pointer hover handlers (attention
## pulse + sticky stack preview) — synthesize the same enter/exit signals.
func _set_hovered_stack(row: Control) -> void:
	if row == _hovered_stack:
		return
	if is_instance_valid(_hovered_stack):
		_hovered_stack.mouse_exited.emit()
	_hovered_stack = row
	if is_instance_valid(row):
		row.mouse_entered.emit()


## Prompt-preview mini cards keep their pointer hover handlers (big
## right-side preview) — synthesize the same enter/exit signals. The exit
## guard matters: a card freed mid-hover never fires mouse_exited (the
## cleanup path force-hides the preview itself).
func _set_hovered_hint(card: Control) -> void:
	if card == _hovered_hint:
		return
	if is_instance_valid(_hovered_hint):
		_hovered_hint.mouse_exited.emit()
	_hovered_hint = card
	if is_instance_valid(card):
		card.mouse_entered.emit()


## Pile zones (deck/discard/monster deck) keep their pointer hover handlers
## (count badge + discard top-card preview) — the cursor synthesizes the same
## enter/exit signals.
func _set_hovered_pile(pile: Control) -> void:
	if pile == _hovered_pile:
		return
	if is_instance_valid(_hovered_pile):
		_hovered_pile.mouse_exited.emit()
	_hovered_pile = pile
	if is_instance_valid(pile):
		pile.mouse_entered.emit()


## Elements move under the cursor — hand cards tween on hover/sort, the
## choice panel shrink-wraps itself a frame after it appears and its column
## scrolls, stack rows rebuild — so track the ring to the live rect every
## frame while the cursor sits on one.
func _process(_delta: float) -> void:
	if _cursor == null or not _cursor.visible:
		return
	var target: Control = null
	if _is_fan_element(_element):
		target = _cursor_card if is_instance_valid(_cursor_card) else null
	elif _element.begins_with("choice_") or _element.begins_with("stack_") \
			or _element.begins_with("hint_"):
		target = _resolve_control(_element)
	elif _element.begins_with("ap_") or _element.begins_with("sys_"):
		# Mobile chrome tweens under the cursor (CP tray slide, FAB collapse
		# repositioning) — keep the ring glued to the button.
		target = _resolve_control(_element)
	if target == null or not target.is_inside_tree():
		return
	var rect := target.get_global_rect()
	_cursor.global_position = rect.position - Vector2(CURSOR_PAD, CURSOR_PAD)
	_cursor.size = rect.size + Vector2(CURSOR_PAD, CURSOR_PAD) * 2.0


func _hide_cursor() -> void:
	_clear_preview()
	var view := _log_view()
	if view:
		view.pad_clear()
	_set_hovered_card(null)
	_set_hovered_choice(null)
	_set_hovered_stack(null)
	_set_hovered_hint(null)
	_set_hovered_pile(null)
	if _cursor:
		_cursor.visible = false


func _cursor_target() -> Control:
	return _resolve_control(_element) if _element != "" else null


## Mirror the pointer hover behavior: the card under the cursor shows in the
## big right-side preview panel (top card of zone / strategy slots and the
## discard pile; hand cards raise in place instead).
func _refresh_preview() -> void:
	var data := _cursor_preview_data()
	if data.is_empty():
		_clear_preview()
		return
	_board.look.show_card_preview(data)
	_previewing_card = true


func _cursor_preview_data() -> Dictionary:
	var entry := _resolve(_element)
	match entry.get("kind", ""):
		"zone", "strategy":
			var held: Control = (entry["control"] as Slot).held_card
			if held and "card_data" in held and not held.is_face_down:
				return held.card_data
		"discard":
			var player: Variant = _session.match.player(int(entry["pid"]))
			if player and not player.discard_pile.is_empty():
				return player.discard_pile.back()
		"log":
			var view := _log_view()
			var card_id := view.pad_card_id() if view else ""
			if not card_id.is_empty():
				return CardData.get_card_by_id(card_id)
	return {}


func _log_view() -> GameLogView:
	var view: GameLogView = _board.log_view
	return view if is_instance_valid(view) else null


func _clear_preview() -> void:
	if _previewing_card:
		_board.look.hide_card_preview()
		_previewing_card = false


# --- Lookups ---

func _id_index(id: String) -> int:
	return id.get_slice("_", id.get_slice_count("_") - 1).to_int()


## Either fanned-card row (the cursor raises fan cards via the hover tween
## and ring-follows them per frame).
func _is_fan_element(id: String) -> bool:
	return id.begins_with("hand_") or id.begins_with("opp_hand_")


## The hand index under the cursor (0 when the cursor is not on the hand).
func _hand_index() -> int:
	return _id_index(_element) if _element.begins_with("hand_") else 0


func _hand_pid() -> int:
	if _mode != "none" and _ctx_hand_pid >= 0:
		return _ctx_hand_pid
	return _table.acting_seat() # hotseat: the shared pad follows the active seat


func _hand_mgr() -> CardManager:
	return _board.hand_for(_hand_pid())


func _hand_card(index: int) -> Control:
	var hand := _hand_mgr()
	if hand == null or index < 0 or index >= hand.managed_cards.size():
		return null
	return hand.managed_cards[index]


## The opp_hand_<i> row is always the seat-relative complement of hand_<i>
## (the hand seat's Head-to-head opponent) — the two rows can never alias
## one CardManager, including while a prompt repoints _ctx_hand_pid. None
## (-1) at an All Together table: its opponents' hands fan above their own
## boards and are no cursor stops (BoardNavGraph row_boards;
## hunterdurbin/godzilla-sim-issue-tracker#232).
func _opp_hand_pid() -> int:
	return _table.head_to_head_opponent_seat(_hand_pid())


## Whether the acting hand's fan physically sits above the TOP playmat
## (hotseat P2 turn, or a prompt repointing hand_pid at the top seat) —
## drives the graph's geometric slot assignment (BoardNavGraph hand_at_top).
func _hand_at_top() -> bool:
	return _side_for_pid(_hand_pid()) == "top"


func _opp_hand_mgr() -> CardManager:
	return _board.hand_for(_opp_hand_pid())


func _opp_hand_card(index: int) -> Control:
	var hand := _opp_hand_mgr()
	if hand == null or index < 0 or index >= hand.managed_cards.size():
		return null
	return hand.managed_cards[index]



## `controls[index]`, null past the end.
func _at(controls: Array, index: int) -> Control:
	return controls[index] if index >= 0 and index < controls.size() else null


func _tracker_labels() -> Array[Label]:
	var tracker: Node = _board.get_node_or_null("TurnTrackerModule")
	if tracker == null:
		return [] as Array[Label]
	return tracker.interactive_labels()


func _router() -> BoardInputRouter:
	return _board.input_router


func _selection_ctrl() -> SelectionController:
	return _board.get_node_or_null("SelectionController") as SelectionController


## The open choice panel's option buttons (ChoiceAsk; [] with none up).
func _choice_buttons() -> Array[Button]:
	var selection := _selection_ctrl()
	var panel: ChoicePanel = selection.choice_panel() if selection else null
	if panel == null:
		return [] as Array[Button]
	return panel.buttons


func _hint_card(index: int) -> Control:
	var selection := _selection_ctrl()
	return selection.prompt_preview_control(index) if selection else null


func _hint_count() -> int:
	var selection := _selection_ctrl()
	return selection.prompt_preview_count() if selection else 0


func _effect_stack() -> EffectStackPanel:
	return _board.effect_stack


func _stack_row(index: int) -> Control:
	var stack := _effect_stack()
	return stack.nav_row_control(index) if stack else null


func _stack_row_count() -> int:
	var stack := _effect_stack()
	return stack.nav_row_count() if stack else 0


## The hand card hovered in free browse; null while any prompt is up (the
## cursor may rest on hand cards mid-prompt, but plays are gated so the
## hint bar stays hidden), parked off the hand, or the module is suspended.
## Consumed by HandHintBar.
func browse_hovered_hand_card() -> Control:
	if _mode != "none" or not _element.begins_with("hand_") or not _is_active():
		return null
	return _hand_card(_hand_index())


## Puts the visible ring round `rect` (global) for the current element, as
## TotalBreakdownBadges does while its pill covers the focused total label.
## The next _update_cursor sizes it from the element again.
func fit_cursor(rect: Rect2) -> void:
	if _cursor == null or not _cursor.visible:
		return
	_cursor.global_position = rect.position - Vector2(CURSOR_PAD, CURSOR_PAD)
	_cursor.size = rect.size + Vector2(CURSOR_PAD, CURSOR_PAD) * 2.0


## The control under the cursor while the module is in control, else null
## (pointer mode, another focus context on top, an overlay open). The lesson
## layer compares it with the step's targets on pad A
## (hunterdurbin/godzilla-sim-issue-tracker#190).
func cursor_control() -> Control:
	if _element.is_empty() or not _is_active():
		return null
	return _resolve_control(_element)


## The cursor at one moment (snapshot()): a copy, so it neither follows the
## cursor nor changes it.
class Snapshot extends RefCounted:
	## Graph id under the cursor; "" while parked (pointer mode, a modal up).
	var element: String = ""
	## The prompt the cursor serves (selection_context_changed's "mode");
	## "none" in free browse.
	var mode: String = "none"
	## Whether pad input drives the board now.
	var active: bool = false
	## The hand card (either fan) the cursor raises; null off the hands.
	var hovered_card: Control = null


func snapshot() -> Snapshot:
	var now := Snapshot.new()
	now.element = _element
	now.mode = _mode
	now.active = _is_active()
	now.hovered_card = _hovered_card if is_instance_valid(_hovered_card) else null
	return now


# --- Debug accessors (read-only; consumed by NavDebugOverlay and the UI tests) ---

## snapshot() plus the navigation internals the overlay prints.
func debug_state() -> Dictionary:
	var now := snapshot()
	return {
		"element": now.element,
		"mode": now.mode,
		"ctx": _ctx_elements.keys(),
		"pending_hand_return": _pending_hand_return,
		"bumper_return": _bumper_return.duplicate(),
		"select_return": _select_return,
		"choice_roaming": _choice_roaming,
		"active": now.active,
	}


## The live graph annotated per node with its rect and validity — everything
## the overlay needs to paint without re-deriving nav rules.
func debug_graph() -> Dictionary:
	_rebuild_map()
	var graph := BoardNavGraph.build(_graph_ctx())
	var out := {}
	for id: String in graph:
		out[id] = {
			"edges": graph[id],
			"rect": _rect_of(id),
			"usable": _element_usable(id),
			"jailed_out": not _jail_allows(id),
		}
	return out
