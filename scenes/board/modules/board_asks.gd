class_name BoardAsks
extends Node

## The board's one open ask (hunterdurbin/godzilla-sim-issue-tracker#259,
## docs/architecture/maintainability-patterns.md § T1): whatever the board is
## waiting for the local player to answer before it goes on. Each kind is a
## BoardAsk adapter; this module holds at most one open, re-derives its
## offers, turns gestures into its intents and runs the ones the policy
## accepted. Readers ask `view` / `is_open`, never the open adapter (an
## adapter's static helpers, e.g. OpponentChoiceAsk.landing, are pure and
## free to call).
##
## Rules:
## - At most one ask is open. Opening one over another is a push_error, and
##   the old one closes first.
## - A gesture's intent goes through BoardInputRouter (`press` →
##   `ctx.submit`; an answer with `stage` as its step cleanup), so a refused
##   answer leaves the ask open (ADR 0009).
## - A value one ask hands to the next (the opponent choice's picked card,
##   for the zone prompt that follows) is held here: `take_handed`.
##
## The AskContext is injected (`ctx`): GameBoard's by default, a fake in
## tests (tests/unit/board/test_board_asks.gd).
##
## Engine prompts: EffectUIRouter opens each one through `open_kind`
## (hunterdurbin/godzilla-sim-issue-tracker#278): `KINDS` maps the prompt's
## key to the factory that builds its ask from the seat and the prompt's
## arguments, and says whether it cues off turn (`cues_off_turn`; the router
## plays the cue, by its one rule). The module opens the opponent choice itself on
## `opponent_choice_requested` (host / solo board; no RPC — All Together is
## local-only, hunterdurbin/godzilla-sim-issue-tracker#211 row 5; automated
## seats answer through their own listeners).
##
## Migration: every engine prompt is an ask (T1a). The play stages are
## still SelectionController's (T1b), so its `refresh_offers`
## (GameBoard.refresh_actions: a policy change, card flights done) calls
## `refresh`.

## The open ask's offers changed, or it opened or closed.
signal view_changed(view: AskView)

## The engine prompts' asks, by prompt key (`open_kind`): `ask`, the factory
## that builds the kind's ask from the seat and the prompt's arguments, and
## `cues_off_turn`, whether opening it plays the action-required cue when
## its seat is not the turn seat. Cueing: hand card, hand discard, zones
## target; quiet: zone target, strategy target, choice.
const KINDS := {
	"strategy_target": {"ask": &"_strategy_target_ask", "cues_off_turn": false},
	"zone_target": {"ask": &"_zone_target_ask", "cues_off_turn": false},
	"zones_target": {"ask": &"_zones_target_ask", "cues_off_turn": true},
	"hand_card_selection": {"ask": &"_hand_card_ask", "cues_off_turn": true},
	"hand_discard": {"ask": &"_hand_discard_ask", "cues_off_turn": true},
	"choice": {"ask": &"_choice_ask", "cues_off_turn": false},
}

## What the open ask offers (kind `none` when none is open). Never null;
## replaced, never mutated.
var view: AskView = AskView.new()

## What the asks may touch. Set before the node enters the tree to inject a
## fake; GameBoard's otherwise.
var ctx: AskContext

var _ask: BoardAsk = null
var _handed: Variant = null
var _session: GameSession


func _ready() -> void:
	if ctx == null:
		ctx = AskContext.new(get_parent())
	ctx.asks = self
	var session_node := get_parent().get_node_or_null("GameSession")
	if session_node is GameSession:
		_session = session_node
		_session.session_started.connect(_bind_session)
		_session.match_reset.connect(_on_match_reset)


func _bind_session() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: All Together is host / solo only.
	var pin: SignalPlayerInput = tm.player_input
	if not pin.opponent_choice_requested.is_connected(_on_opponent_choice_requested):
		pin.opponent_choice_requested.connect(_on_opponent_choice_requested)


func _on_opponent_choice_requested(player_id: int, choices: Array[int], prompt: String,
		kind: PlayerInput.OpponentChoice) -> void:
	if _session.is_automated_seat(player_id):
		return
	var pick: TargetBoardPick = null
	if kind == PlayerInput.OpponentChoice.TARGET_BOARD:
		pick = _session.turn_manager.effect_handler.target_board_pick
	open(OpponentChoiceAsk.new(player_id, choices, prompt, kind, pick))


## Opens `ask` (null: as `close`). Forgets any handed value.
func open(ask: BoardAsk) -> void:
	if ask == null:
		close()
		return
	_handed = null
	if _ask != null:
		push_error("[BoardAsks] %s opened over an open ask: %s" % [ask, view])
	_close()
	_ask = ask
	_render()


## Opens the ask of engine prompt `kind` (a `KINDS` key) for `seat`:
## EffectUIRouter's one opener, for a local seat's prompt on a host / solo
## board and for a prompt RPC'd to this peer (the viewer's seat). `args` are
## the prompt's arguments after the seat (EffectUIRouter's handler table).
## Untyped: the factory is called dynamically (`callv`), and the client port
## hands typed arrays.
func open_kind(kind: String, seat: int, args: Array) -> void:
	if not KINDS.has(kind):
		push_error("[BoardAsks] Not an ask kind: '%s'" % kind)
		return
	var factory := Callable(self, KINDS[kind]["ask"])
	open(factory.callv([seat] + args))


## Whether opening `kind`'s ask plays the action-required cue when its seat
## is not the turn seat (`KINDS`; false for an unknown kind). The caller
## plays it (EffectUIRouter's one cue rule).
func cues_off_turn(kind: String) -> bool:
	return KINDS.has(kind) and KINDS[kind]["cues_off_turn"]


## Closes whatever ask is open, unanswered (the rematch's reset; a stale one
## the host has moved past): it clears what it drew and `view_changed`
## announces kind `none` (nothing when none is open). Forgets any handed
## value.
func close() -> void:
	_handed = null
	_close()


## A rematch (the session's match_reset): the open ask closes unanswered,
## and kind `none` is announced even with none open, so the controller
## cursor also leaves a play stage the match ended in (which is
## SelectionController's, not an ask: hunterdurbin/godzilla-sim-issue-tracker#276).
func _on_match_reset() -> void:
	_handed = null
	if _ask != null:
		_close()
	else:
		view_changed.emit(view)


## Whether an ask is open — of `kind` (AskView.kind), when given.
func is_open(kind: StringName = &"") -> bool:
	return _ask != null and (kind == &"" or view.kind == kind)


## The intent `gesture` makes for the open ask; null when no ask is open or
## the gesture is not its. Draws and changes nothing.
func intent_for(gesture: BoardGesture) -> BoardIntent:
	if _ask == null or gesture == null:
		return null
	return _ask.intent_for(gesture, ctx)


## A gesture on a board element (BoardInputRouter.ask_gesture: a pointer
## press, controller A): the open ask's intent, submitted through the router
## (`ctx.submit`). An answer stages the ask (closing it, or opening the ask
## that follows) as its step cleanup, so a refused answer leaves the ask
## open; a staging intent reaches `stage` through the router (`owns`). True
## when the gesture was the ask's, whether or not the policy accepted it.
func press(gesture: BoardGesture) -> bool:
	var intent := intent_for(gesture)
	if intent == null:
		return false
	if intent.is_commit():
		ctx.answer(intent)
	else:
		ctx.submit(intent)
	return true


## Skip, Esc or B: the open ask's skip, when it may be skipped
## (`view.can_skip`), submitted as `press` submits it (a refused skip is
## signalled and leaves the ask open). True when the ask took the key.
func skip(source: StringName) -> bool:
	return _ask != null and view.can_skip and press(BoardGesture.skip(view.chooser, source))


## Confirm (the button, the pad's End Main / Confirm binding): the open
## ask's commit, when it has one now (a zones target with its picks made),
## submitted as `press` submits it (a refused answer is signalled and leaves
## the ask open). True when the ask took the press.
func confirm(source: StringName) -> bool:
	return _ask != null and press(BoardGesture.confirm(view.chooser, source))


## A press on option `index` of the choice panel (a click, the pad's A:
## BoardInputRouter.choice_option_pressed): the open ask's CHOICE_OPTION
## gesture for its chooser (`view.chooser`), submitted as `press` submits
## it. True when the ask took the press.
func choose_option(index: int, source: StringName) -> bool:
	return _ask != null and press(BoardGesture.choice_option(view.chooser, index, source))


## Whether `intent` is the open ask's (its prompt is the ask's kind): the
## router stages it here, not in SelectionController.
func owns(intent: BoardIntent) -> bool:
	return _ask != null and intent.prompt == view.kind


## Runs an intent of the open ask the policy accepted (BoardInputRouter, as
## a staging intent or as an answer's step cleanup).
func stage(intent: BoardIntent) -> void:
	if _ask == null:
		return
	var asked := _ask
	var next := asked.stage(intent, ctx)
	if _ask != asked:
		return # The ask answered itself inside (ctx.answer): already closed.
	if next == asked:
		_render()
		return
	var handed: Variant = asked.handoff()
	_close()
	_handed = handed
	_ask = next
	if _ask != null:
		_render()


## The pointer or controller cursor rests on `gesture`'s element (null: on
## no board element): hover feedback for the open ask.
func point(gesture: BoardGesture) -> void:
	if _ask != null:
		_ask.point(gesture, ctx)


## Re-derives the open ask's offers (a policy change, card flights done:
## GameBoard.refresh_actions).
func refresh() -> void:
	if _ask != null:
		_render()


## The value the last answered ask handed on, consumed: asked once.
func take_handed() -> Variant:
	var handed: Variant = _handed
	_handed = null
	return handed


# The factories (`KINDS.ask`): each builds its kind's ask from the seat and
# the prompt's arguments. Untyped array parameters: they are called
# dynamically (`callv`), and the client port hands typed ones.

func _strategy_target_ask(seat: int, target_player_id: int, valid_indices: Array, prompt: String,
		source_id: String) -> BoardAsk:
	return StrategyTargetAsk.new(seat, target_player_id, valid_indices, prompt, source_id)


## A card the opponent choice just answered on (OpponentChoiceAsk) answers
## the zone target too, as a press on it would: taken before the ask opens
## (`open` forgets it) and pressed deferred, once it is open and out of the
## engine's resolve call.
func _zone_target_ask(seat: int, target_player_id: int, valid_zones: Array, prompt: String,
		allow_skip: bool, card_id: String, source_id: String) -> BoardAsk:
	var valid: Array[int] = []
	valid.assign(valid_zones)
	var pre_pick := OpponentChoiceAsk.pre_pick_zone(take_handed(), target_player_id, valid)
	if pre_pick >= 0:
		press.call_deferred(BoardGesture.zone(target_player_id, pre_pick, &"zone_slot"))
	return ZoneTargetAsk.new(seat, target_player_id, valid, prompt, allow_skip, card_id, source_id)


func _zones_target_ask(seat: int, target_player_id: int, valid_zones: Array, count: int, up_to: bool,
		prompt: String, source_id: String, constraints: Dictionary) -> BoardAsk:
	return ZonesTargetAsk.new(seat, target_player_id, valid_zones, count, up_to, prompt, source_id, constraints)


func _hand_card_ask(seat: int, valid_indices: Array, prompt: String, allow_skip: bool,
		source_id: String) -> BoardAsk:
	return HandCardAsk.new(seat, valid_indices, prompt, allow_skip, source_id)


func _hand_discard_ask(seat: int, count: int, source_id: String) -> BoardAsk:
	return HandDiscardAsk.new(seat, count, source_id)


## `card_ids` / `source_refs`: each option's card and board location.
func _choice_ask(seat: int, options: Array, prompt: String, card_ids: Array, source_refs: Array) -> BoardAsk:
	return ChoiceAsk.new(seat, options, prompt, card_ids, source_refs)


func _input(event: InputEvent) -> void:
	if _ask == null or not (event is InputEventMouseMotion):
		return
	point(ctx.gesture_at((event as InputEventMouseMotion).global_position, &"pointer"))


func _render() -> void:
	view = _ask.render(ctx)
	view_changed.emit(view)


func _close() -> void:
	if _ask == null:
		return
	var closing := _ask
	_ask = null
	closing.clear(ctx)
	view = AskView.new()
	view_changed.emit(view)
