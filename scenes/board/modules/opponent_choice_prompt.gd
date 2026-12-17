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
## choice is mandatory (Esc / B do nothing, `BoardInputRouter.cancel_key`),
## so the Cancel / Confirm row is blanked while it is open.
##
## Two kinds of answer (PlayerInput.OpponentChoice):
##   PLAYER — an effect's SINGLE opponent (EffectModule.resolve_opponent) or
##     the counter opponent among a tie (AT-5.4.1): the board names the
##     player.
##   TARGET_BOARD — the board the next card of a PICK_ANY target pick comes
##     from (AT-6.2.3; DestructionEngine's *_among primitives, e.g. Godzilla
##     vs. King Ghidorah EBP02-071). The cards the pick may take are lit on
##     every candidate's board at once (EffectHandler.target_board_pick, a
##     TargetBoardPick; the cards already picked show selected and the hint
##     counts them), as in the prototype: picking a lit card answers its
##     board AND remembers the card (`take_pre_pick`), which then answers the
##     zone prompt the engine asks next on that board (SelectionController),
##     so one click or one A takes the card. A click elsewhere on a
##     candidate's board answers the board alone and the zone prompt opens
##     on it. Only the boards the engine offers (`choices`) are candidates:
##     zones of any other board in the pick are not lit.
##
## The prompt shows on the host / solo board: All Together is local-only
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 5); no RPC carries it
## (ClientBoard.show_opponent_choice is a stub). Automated seats (bots, a
## lesson's scripted seat) answer through their own listeners.
##
## Talks to the board through its public API (`board_for`, `input_router`,
## `announce_prompt`, `disable_action_buttons`, `translated_text`,
## `set_step_buttons_shown`, `card_select_prompt`, `action_prompt_panel`),
## so a unit test can stand in a fake board
## (tests/unit/board/test_opponent_choice_prompt.gd).

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The zone (0-based) the cursor lands on in a board with no lit zone:
## Zone 3, the middle of a board's line along the screen's top edge.
const LANDING_ZONE := 2
const NO_PICK := Vector2i(-1, -1)

## The GameBoard (a Node: a unit test's fake board has the same API).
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
## TARGET_BOARD: candidate seat -> zones (0-based) the pick may take there.
var lit_zones: Dictionary[int, Array] = {}
## TARGET_BOARD: the cards already picked (Vector2i(seat, zone)), and how
## many the pick takes in all (0: no count to show).
var picked: Array[Vector2i] = []
var pick_count: int = 0
## The candidate ringed bold (pointer hover / controller cursor), -1 none.
var _focused: int = -1
## The lit card the last TARGET_BOARD answer was made on, for the zone
## prompt that follows (`take_pre_pick`); NO_PICK otherwise.
var _pre_pick := NO_PICK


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
	var pick: TargetBoardPick = null
	if choice_kind == PlayerInput.OpponentChoice.TARGET_BOARD:
		pick = _session.turn_manager.effect_handler.target_board_pick
	show_prompt(player_id, choices, prompt, choice_kind, pick)


## Opens the prompt: `player_id` picks one of `choices` (seats); `pick` is a
## TARGET_BOARD pick's cards (null: none to light).
func show_prompt(player_id: int, choices: Array[int], prompt: String,
		choice_kind: PlayerInput.OpponentChoice, pick: TargetBoardPick = null) -> void:
	is_open = true
	chooser = player_id
	candidates = choices.duplicate()
	kind = choice_kind
	lit_zones = {}
	picked = []
	pick_count = 0
	if pick != null:
		for seat in candidates:
			if pick.zones.has(seat):
				lit_zones[seat] = pick.zones[seat].duplicate()
		picked = pick.picked.duplicate()
		pick_count = pick.count
	_focused = -1
	_pre_pick = NO_PICK
	_board.disable_action_buttons()
	_board.set_step_buttons_shown(false)
	_board.card_select_prompt.text = "%s\n%s" % [_board.translated_text(prompt), hint_text()]
	_board.action_prompt_panel.visible = true
	apply_offer()


## The hint line under the engine's prompt: what to select, and for a
## counted TARGET_BOARD pick how many cards are picked so far ("1 / 3").
func hint_text() -> String:
	if kind != PlayerInput.OpponentChoice.TARGET_BOARD:
		return tr("STR_GB_CHOOSE_OPPONENT_HINT")
	var hint := tr("STR_GB_CHOOSE_TARGET_HINT")
	if pick_count > 0:
		hint += " " + tr("STR_GB_PICKED_PROGRESS_FMT") % [picked.size(), pick_count]
	return hint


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
	_board.announce_prompt("opponent_choice", offered)


## Answers with `seat` (a candidate; anything else is ignored): `zone` >= 0
## is the lit card the pick was made on (TARGET_BOARD), which then answers
## the zone prompt on that board. Returns whether the answer went through.
func choose(seat: int, zone: int = -1, source: StringName = &"pad") -> bool:
	if not is_open or seat not in candidates:
		return false
	var lit: Array = lit_zones.get(seat, [])
	var card := Vector2i(seat, zone) if zone in lit else NO_PICK
	# Remembered once the prompt has closed (close() forgets any card) and
	# before the answer runs: the engine asks for the zone inside it.
	return _board.input_router.submit(_answer_intent(seat, source), func() -> void:
		close()
		_pre_pick = card)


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
## Consumed either way: asked once, by the next zone prompt.
func take_pre_pick(board_pid: int, valid: Array[int]) -> int:
	var card := _pre_pick
	_pre_pick = NO_PICK
	if card == NO_PICK or card.x != board_pid or card.y not in valid:
		return -1
	return card.y


## Closes the prompt (its answer was accepted, or a rematch reset) and
## forgets any remembered card.
func close() -> void:
	_pre_pick = NO_PICK
	if not is_open:
		return
	is_open = false
	_focused = -1
	_clear_render()
	candidates.clear()
	offered.clear()
	lit_zones = {}
	picked = []
	pick_count = 0
	_board.action_prompt_panel.visible = false
	_board.set_step_buttons_shown(true)
	_board.announce_prompt("none", [] as Array[int])


func _input(event: InputEvent) -> void:
	if not is_open or not (event is InputEventMouseMotion):
		return
	var seat := seat_at((event as InputEventMouseMotion).global_position, _candidate_rects())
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
## zone of the first seat in `seats` that has one (a TARGET_BOARD pick),
## else the first seat's LANDING_ZONE. Vector2i(seat, zone); (-1, -1) with
## no seat.
static func landing(seats: Array[int], zones: Dictionary[int, Array]) -> Vector2i:
	for seat in seats:
		var lit: Array = zones.get(seat, [])
		if not lit.is_empty():
			var sorted := lit.duplicate()
			sorted.sort()
			return Vector2i(seat, sorted[0])
	return Vector2i(seats[0], LANDING_ZONE) if not seats.is_empty() else NO_PICK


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
		if pboard.zone_drawn_rect(zone).has_point(point):
			return zone
	return -1


func _render() -> void:
	for seat in candidates:
		var pboard: Control = _board.board_for(seat)
		if pboard == null:
			continue
		var ring := PlayerBoardScript.ChoiceRing.NONE
		if seat in offered:
			ring = PlayerBoardScript.ChoiceRing.FOCUSED if seat == _focused else PlayerBoardScript.ChoiceRing.CANDIDATE
		pboard.set_choice_ring(ring)
		var lit: Array[int] = []
		if seat in offered:
			lit.assign(lit_zones.get(seat, []))
		pboard.highlight_valid_zones(lit)
	_show_picked(true)


func _clear_render() -> void:
	for seat in candidates:
		var pboard: Control = _board.board_for(seat)
		if pboard == null:
			continue
		pboard.set_choice_ring(PlayerBoardScript.ChoiceRing.NONE)
		pboard.highlight_valid_zones([] as Array[int])
	_show_picked(false)


## Shows (or clears) the cards a TARGET_BOARD pick has already picked.
func _show_picked(on: bool) -> void:
	for card in picked:
		var pboard: Control = _board.board_for(card.x)
		if pboard:
			pboard.set_zone_picked(card.y, on)
