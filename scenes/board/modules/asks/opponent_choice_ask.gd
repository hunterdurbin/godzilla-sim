class_name OpponentChoiceAsk
extends BoardAsk

## The choose-opponent prompt of an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#232; PlayerInput.choose_opponent,
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 7, 16): the player picks a
## player by their board, as the layout prototype does
## (all_together_layout_prototype "Choose opponent"). A BoardAsk of kind
## `opponent_choice` (hunterdurbin/godzilla-sim-issue-tracker#259).
##
## Every offered candidate's board is ringed; the one under the pointer or
## the controller cursor (`point`) is ringed bold. A press anywhere on an
## offered candidate's board answers with that seat: an ANSWER intent
## `opponent_choice` (value = seat), so an IntentPolicy can refuse it (the
## ask stays open) and lights only the candidates it allows. Mandatory: no
## Cancel, so the Cancel / Confirm row is blanked while it is open.
##
## Two kinds of answer (PlayerInput.OpponentChoice):
##   PLAYER — an effect's SINGLE opponent (EffectModule.resolve_opponent) or
##     the counter opponent among a tie (AT-5.4.1): the board names the
##     player.
##   TARGET_BOARD — the board the next card of a PICK_ANY target pick comes
##     from (AT-6.2.3; DestructionEngine's *_among primitives, e.g. Godzilla
##     vs. King Ghidorah EBP02-071). The cards the pick may take are lit on
##     every candidate's board at once (a TargetBoardPick; the cards already
##     picked show selected and the hint counts them). A press on a lit card
##     answers its board and puts the card in the answer (`zone`); the ask
##     hands it on (`handoff`) to the zone prompt the engine asks next on
##     that board, which takes it (`pre_pick_zone`), so one click or one A
##     takes the card. Only the boards the engine offers (`choices`) are
##     candidates: zones of any other board in the pick are not lit.
##
## Shown on the host / solo board only: All Together is local-only
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 5).

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

const KIND := &"opponent_choice"
## The zone (0-based) the cursor lands on in a board with no lit zone:
## Zone 3, the middle of a board's line along the screen's top edge.
const LANDING_ZONE := 2
const NO_PICK := Vector2i(-1, -1)

## The seat choosing.
var chooser: int = -1
## The seats the engine offers.
var candidates: Array[int] = []
var choice_kind: PlayerInput.OpponentChoice = PlayerInput.OpponentChoice.PLAYER
## TARGET_BOARD: candidate seat -> zones (0-based) the pick may take there.
var lit_zones: Dictionary[int, Array] = {}
## TARGET_BOARD: the cards already picked (Vector2i(seat, zone)), and how
## many the pick takes in all (0: no count to show).
var picked: Array[Vector2i] = []
var pick_count: int = 0

var _prompt: String = ""
## The candidates the policy lets through (lit, pickable).
var _offered: Array[int] = []
## The candidate ringed bold, -1 none.
var _focused: int = -1
## The card the accepted answer was made on, handed on; NO_PICK for none.
var _answered_card := NO_PICK


## `player_id` picks one of `choices` (seats); `pick` is a TARGET_BOARD
## pick's cards (null: none to light).
func _init(player_id: int, choices: Array[int], prompt: String,
		kind: PlayerInput.OpponentChoice, pick: TargetBoardPick = null) -> void:
	chooser = player_id
	candidates = choices.duplicate()
	choice_kind = kind
	_prompt = prompt
	if pick != null:
		for seat in candidates:
			if pick.zones.has(seat):
				lit_zones[seat] = pick.zones[seat].duplicate()
		picked = pick.picked.duplicate()
		pick_count = pick.count


func render(ctx: AskContext) -> AskView:
	ctx.disable_actions()
	ctx.show_step_buttons(false)
	ctx.show_prompt_row("%s\n%s" % [PromptText.shown(_prompt), hint_text()])
	_offered.clear()
	for seat in candidates:
		if ctx.allows(_answer(seat, -1, BoardIntent.PROBE)):
			_offered.append(seat)
	if _focused not in _offered:
		_focused = -1
	# The pointer may already rest on a board (the next card of a pick).
	if _focused < 0 and not ctx.using_gamepad():
		_focused = _offered_seat(ctx.gesture_at(ctx.pointer_position(), &"pointer"))
	_draw(ctx)
	var view := AskView.new()
	view.kind = KIND
	view.chooser = chooser
	view.offered = _offered.duplicate()
	for seat in _offered:
		if lit_zones.has(seat):
			view.lit[seat] = lit_zones[seat].duplicate()
	view.mandatory = true
	return view


## A press on an offered candidate's board answers with that seat (with
## the lit card pressed, if any).
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	var seat := _offered_seat(gesture)
	if seat < 0:
		return null
	var zone := gesture.zone_index()
	return _answer(seat, zone if zone in lit_zones.get(seat, []) else -1, gesture.source)


func stage(intent: BoardIntent, _ctx: AskContext) -> BoardAsk:
	if intent.kind != BoardIntent.Kind.ANSWER:
		return self
	_answered_card = Vector2i(int(intent.value), intent.zone) if intent.zone >= 0 else NO_PICK
	return null


func clear(ctx: AskContext) -> void:
	for seat in candidates:
		ctx.set_ring(seat, PlayerBoardScript.ChoiceRing.NONE)
		ctx.light_zones(seat, [] as Array[int])
	_show_picked(ctx, false)
	ctx.show_prompt_row("")
	ctx.show_step_buttons(true)


func point(gesture: BoardGesture, ctx: AskContext) -> void:
	var seat := _offered_seat(gesture)
	if seat != _focused:
		_focused = seat
		_draw(ctx)


## The card the answer was made on (Vector2i(seat, zone)), or null.
func handoff() -> Variant:
	if _answered_card == NO_PICK:
		return null
	return _answered_card


## The hint line under the engine's prompt: what to select, and for a
## counted TARGET_BOARD pick how many cards are picked so far ("1 / 3").
func hint_text() -> String:
	if choice_kind != PlayerInput.OpponentChoice.TARGET_BOARD:
		return tr("STR_GB_CHOOSE_OPPONENT_HINT")
	var hint := tr("STR_GB_CHOOSE_TARGET_HINT")
	if pick_count > 0:
		hint += " " + tr("STR_GB_PICKED_PROGRESS_FMT") % [picked.size(), pick_count]
	return hint


## The zone a card handed on by an answered opponent choice (`handed`, from
## BoardAsks.take_handed) answers in the zone prompt now asked on
## `board_pid`'s board among `valid`; -1 when it is not for that prompt.
static func pre_pick_zone(handed: Variant, board_pid: int, valid: Array[int]) -> int:
	if not (handed is Vector2i):
		return -1
	var card: Vector2i = handed
	return card.y if card.x == board_pid and card.y in valid else -1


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


## The offered candidate `gesture` is on, -1 for none.
func _offered_seat(gesture: BoardGesture) -> int:
	if gesture == null or gesture.target not in [BoardGesture.Target.BOARD, BoardGesture.Target.ZONE]:
		return -1 # Skip / Confirm name the chooser, not a board
	return gesture.seat if gesture.seat in _offered else -1


## The answer naming `seat` (and the lit card `zone`, -1 none).
func _answer(seat: int, zone: int, source: StringName) -> BoardIntent:
	var intent := BoardIntent.answer(chooser, KIND, source)
	intent.value = seat
	intent.board_pid = seat
	intent.zone = zone
	return intent


func _draw(ctx: AskContext) -> void:
	for seat in candidates:
		var ring := PlayerBoardScript.ChoiceRing.NONE
		if seat in _offered:
			ring = PlayerBoardScript.ChoiceRing.FOCUSED if seat == _focused else PlayerBoardScript.ChoiceRing.CANDIDATE
		ctx.set_ring(seat, ring)
		var lit: Array[int] = []
		if seat in _offered:
			lit.assign(lit_zones.get(seat, []))
		ctx.light_zones(seat, lit)
	_show_picked(ctx, true)


## Shows (or clears) the cards a TARGET_BOARD pick has already picked.
func _show_picked(ctx: AskContext, on: bool) -> void:
	for card in picked:
		ctx.show_picked(card.x, card.y, on)
