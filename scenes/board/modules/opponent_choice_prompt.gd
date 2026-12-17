class_name OpponentChoicePrompt
extends Node
## The choose-opponent prompt of an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#232; PlayerInput.choose_opponent,
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 7, 16): the player picks a
## player by their board, as the layout prototype does
## (all_together_layout_prototype "Choose opponent").
##
## Every candidate's board is ringed (`PlayerBoard.set_choice_ring`); the one
## under the pointer, or under the controller cursor (`focus_seat`), is ringed
## bold. A click anywhere on a candidate's board (BoardInputRouter.pointer_pressed
## → `press_at`), or A anywhere on it (GamepadBoardNav → `choose`), answers
## the prompt with that seat: an ANSWER intent `opponent_choice` through
## BoardInputRouter, so an IntentPolicy can refuse it (a refused answer keeps
## the prompt open) and lights only the candidates it allows. No Cancel: the
## choice is mandatory (Esc / B do nothing, `BoardInputRouter.cancel_key`).
##
## Two kinds of answer (PlayerInput.OpponentChoice):
##   PLAYER — an effect's SINGLE opponent (EffectModule.resolve_opponent) or
##     the counter opponent among a tie (AT-5.4.1): the board names the
##     player.
##   TARGET_BOARD — the board the next card of a PICK_ANY target pick comes
##     from (AT-6.2.3; DestructionEngine's *_among primitives, e.g. Godzilla
##     vs. King Ghidorah EBP02-071). The cards the pick may take are lit on
##     every candidate's board at once (EffectHandler.target_board_zones; the
##     cards already picked show selected, target_board_picked), as in the
##     prototype: picking a lit card answers its board AND remembers the card
##     (`take_pre_pick`), which then answers the zone prompt the engine asks
##     next on that board (SelectionController), so one click or one A takes
##     the card. A click elsewhere on a candidate's board answers the board
##     alone and the zone prompt opens on it.
##
## The prompt shows on the host / solo board: All Together is local-only
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 5); no RPC carries it
## (ClientBoard.show_opponent_choice is a stub). Automated seats (bots, a
## lesson's scripted seat) answer through their own listeners.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The zone (0-based) the cursor lands on in a board with no lit zone:
## Zone 3, the middle of a board's line along the screen's top edge.
const LANDING_ZONE := 2

var _board: Node
var _session: GameSession

## True while the prompt waits for the player's pick.
var is_open: bool = false
## The seat choosing.
var chooser: int = -1
## The seats the engine offers, and those the IntentPolicy lets through
## (lit, pickable).
var candidates: Array[int] = []
var offered: Array[int] = []
var kind: PlayerInput.OpponentChoice = PlayerInput.OpponentChoice.PLAYER
## TARGET_BOARD: seat -> zones (0-based) the pick may take on that board;
## the cards already picked (Vector2i(seat, zone)).
var lit_zones: Dictionary = {}
var picked: Array[Vector2i] = []
## The candidate ringed bold (pointer hover / controller cursor), -1 none.
var _focused: int = -1
## The lit card a TARGET_BOARD answer was made from (Vector2i(seat, zone));
## (-1, -1) when none.
var _pre_pick := Vector2i(-1, -1)


func _ready() -> void:
	_board = get_parent()
	var session_node := _board.get_node_or_null("GameSession")
	if session_node:
		_session = session_node
		_session.session_started.connect(_bind_session)


func _bind_session() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: All Together is host / solo only.
	var pin: SignalPlayerInput = tm.player_input
	if not pin.opponent_choice_requested.is_connected(_on_opponent_choice_requested):
		pin.opponent_choice_requested.connect(_on_opponent_choice_requested)


func _on_opponent_choice_requested(player_id: int, choices: Array[int], prompt: String,
		choice_kind: PlayerInput.OpponentChoice) -> void:
	if _session.is_automated_seat(player_id):
		return
	var zones: Dictionary = {}
	var already: Array[Vector2i] = []
	if choice_kind == PlayerInput.OpponentChoice.TARGET_BOARD:
		var handler: EffectHandler = _session.turn_manager.effect_handler
		zones = handler.target_board_zones.duplicate(true)
		already = handler.target_board_picked.duplicate()
	show_prompt(player_id, choices, prompt, choice_kind, zones, already)


## Opens the prompt: `player_id` picks one of `choices` (seats); `zones` /
## `already` are a TARGET_BOARD pick's lit and picked cards.
func show_prompt(player_id: int, choices: Array[int], prompt: String,
		choice_kind: PlayerInput.OpponentChoice, zones: Dictionary = {},
		already: Array[Vector2i] = []) -> void:
	is_open = true
	chooser = player_id
	candidates = choices.duplicate()
	kind = choice_kind
	lit_zones = zones
	picked = already
	_focused = -1
	_pre_pick = Vector2i(-1, -1)
	_board._disable_all_buttons()
	var hint := tr("STR_GB_CHOOSE_TARGET_HINT") if kind == PlayerInput.OpponentChoice.TARGET_BOARD \
			else tr("STR_GB_CHOOSE_OPPONENT_HINT")
	_board.card_select_prompt.text = "%s\n%s" % [_board._resolve_translated_text(prompt), hint]
	_board.action_prompt_panel.visible = true
	apply_offer()


## Lights what the policy lets the player pick (offer narrowing,
## hunterdurbin/godzilla-sim-issue-tracker#184) and tells the controller
## cursor (mode `opponent_choice`, valid = the offered seats). Re-run on
## GameBoard.refresh_actions.
func apply_offer() -> void:
	if not is_open:
		return
	offered.clear()
	for seat in candidates:
		if _board.input_router.allows(_answer_intent(seat, BoardIntent.PROBE)):
			offered.append(seat)
	if _focused not in offered:
		_focused = -1
	# The pointer may already rest on a board (the next card of a pick).
	if _focused < 0 and not GamepadHelper.is_using_gamepad():
		_focused = seat_at(_board.get_global_mouse_position(), _candidate_rects())
	_render()
	_board._selection.announce_prompt("opponent_choice", offered)


## Answers with `seat` (a candidate the policy allows; anything else is
## ignored): `zone` >= 0 is the lit card the pick was made on
## (TARGET_BOARD), which then answers the zone prompt on that board.
## Returns whether the answer went through.
func choose(seat: int, zone: int = -1, source: StringName = &"pad") -> bool:
	if not is_open or seat not in candidates:
		return false
	_pre_pick = Vector2i(seat, zone) if zone in (lit_zones.get(seat, []) as Array) else Vector2i(-1, -1)
	var accepted: bool = _board.input_router.submit(_answer_intent(seat, source), close)
	if not accepted:
		_pre_pick = Vector2i(-1, -1)
	return accepted


## A left press at `point` (canvas coordinates; BoardInputRouter.pointer_pressed):
## on a candidate's board it answers the prompt (with the lit card under the
## point, if any). True when the press was taken.
func press_at(point: Vector2) -> bool:
	if not is_open:
		return false
	var seat := seat_at(point, _candidate_rects())
	if seat < 0:
		return false
	choose(seat, _lit_zone_at(seat, point), &"board_click")
	return true


## Rings `seat`'s board bold (the controller cursor is on it); -1 clears.
func focus_seat(seat: int) -> void:
	if not is_open or seat == _focused:
		return
	_focused = seat if seat in candidates else -1
	_render()


## The zone the last TARGET_BOARD answer was picked on, when the engine now
## asks for a zone on `board_pid`'s board among `valid`; -1 otherwise.
## Consumed: asked once.
func take_pre_pick(board_pid: int, valid: Array[int]) -> int:
	var pick := _pre_pick
	_pre_pick = Vector2i(-1, -1)
	if pick.x != board_pid or pick.y not in valid:
		return -1
	return pick.y


## Closes the prompt (the answer was accepted, or a rematch reset).
func close() -> void:
	if not is_open:
		return
	is_open = false
	_focused = -1
	_clear_render()
	candidates.clear()
	offered.clear()
	lit_zones = {}
	picked = []
	_board.action_prompt_panel.visible = false
	_board._selection.announce_prompt("none", [] as Array[int])


func _input(event: InputEvent) -> void:
	if not is_open or not (event is InputEventMouseMotion):
		return
	var seat := seat_at((event as InputEventMouseMotion).position, _candidate_rects())
	if seat != _focused:
		_focused = seat
		_render()


## The seat whose rect (`rects`: seat -> canvas Rect2) holds `point`; -1 for
## none.
static func seat_at(point: Vector2, rects: Dictionary[int, Rect2]) -> int:
	for seat: int in rects:
		if rects[seat].has_point(point):
			return seat
	return -1


## Where the controller cursor lands when the prompt opens: the first lit
## zone of the first candidate in `seats` that has one (a TARGET_BOARD
## pick), else the first candidate's LANDING_ZONE. Vector2i(seat, zone);
## (-1, -1) with no candidate.
static func landing(seats: Array[int], zones: Dictionary) -> Vector2i:
	for seat in seats:
		var lit: Array = zones.get(seat, [])
		if not lit.is_empty():
			var sorted := lit.duplicate()
			sorted.sort()
			return Vector2i(seat, sorted[0])
	return Vector2i(seats[0], LANDING_ZONE) if not seats.is_empty() else Vector2i(-1, -1)


func _answer_intent(seat: int, source: StringName) -> BoardIntent:
	var intent := BoardIntent.answer(chooser, &"opponent_choice", source)
	intent.value = seat
	intent.board_pid = seat
	return intent


## The offered candidates' playmats (canvas rects).
func _candidate_rects() -> Dictionary[int, Rect2]:
	var rects: Dictionary[int, Rect2] = {}
	for seat in offered:
		var pboard: Control = _board.board_for(seat)
		if pboard and pboard.is_visible_in_tree():
			rects[seat] = pboard.playmat_global_rect()
	return rects


## The lit zone of `seat`'s board under `point`, -1 for none.
func _lit_zone_at(seat: int, point: Vector2) -> int:
	var pboard: Control = _board.board_for(seat)
	for zone: int in lit_zones.get(seat, []):
		if zone >= 0 and zone < pboard.zone_slots.size():
			var slot: Control = pboard.zone_slots[zone]
			if slot and PlayerBoardScript.drawn_rect(slot).abs().has_point(point):
				return zone
	return -1


func _render() -> void:
	for seat in candidates:
		var pboard: Control = _board.board_for(seat)
		if pboard == null:
			continue
		var ring: PlayerBoardScript.ChoiceRing = PlayerBoardScript.ChoiceRing.NONE
		if seat in offered:
			ring = PlayerBoardScript.ChoiceRing.FOCUSED if seat == _focused else PlayerBoardScript.ChoiceRing.CANDIDATE
		pboard.set_choice_ring(ring)
		var lit: Array = lit_zones.get(seat, []) if seat in offered else []
		for zone in range(pboard.zone_slots.size()):
			var slot: Slot = pboard.zone_slots[zone]
			if slot:
				slot.set_highlighted(zone in lit)
	for pick in picked:
		var pboard: Control = _board.board_for(pick.x)
		if pboard and pick.y >= 0 and pick.y < pboard.zone_slots.size() and pboard.zone_slots[pick.y]:
			(pboard.zone_slots[pick.y] as Slot).set_selected(true)


func _clear_render() -> void:
	for seat in candidates:
		var pboard: Control = _board.board_for(seat)
		if pboard == null:
			continue
		pboard.set_choice_ring(PlayerBoardScript.ChoiceRing.NONE)
		for slot: Slot in pboard.zone_slots:
			if slot:
				slot.set_highlighted(false)
	for pick in picked:
		var pboard: Control = _board.board_for(pick.x)
		if pboard and pick.y >= 0 and pick.y < pboard.zone_slots.size() and pboard.zone_slots[pick.y]:
			(pboard.zone_slots[pick.y] as Slot).set_selected(false)
