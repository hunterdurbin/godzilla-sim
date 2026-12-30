class_name BoardInputRouter
extends Node

## The one place board input becomes a game action (ADR 0009,
## hunterdurbin/godzilla-sim-issue-tracker#178). Input handlers build a
## BoardIntent and `submit` it; the router asks the IntentPolicy, then hands
## a commit intent to its executor, which sends it through the session's
## MatchCommands port (`scripts/session/README.md` § The send port).
##
## The router does not check legality: the handlers that build intents keep
## today's gates ("is it my turn", "is this zone valid"), and the host keeps
## validating actions. Read-only intents are never refused: an INSPECT runs
## LookController's `inspect` (a viewer, a zoom), a CHROME nothing.
##
## Staging (hunterdurbin/godzilla-sim-issue-tracker#179): the router connects
## once (`setup`) to the action buttons, End Main, Cancel, Confirm and both
## hands' `card_selected` and drag signals (#181: a pickup is a
## PICK_HAND_CARD, a drop on a target its PLAY) and every board's slot and
## pile clicks (`zone_slot_clicked`, `strategy_slot_clicked`, `pile_clicked`,
## `place_zoomed`: the F4 editor's `intercept_board_click`, then an open ask
## that takes the slot, else an INSPECT;
## hunterdurbin/godzilla-sim-issue-tracker#279); GameBoard hands it the board
## rungs of the Esc/B ladder and, from `_input` ahead of GUI picking, the
## pointer press that places a battle card (`pointer_pressed`, #180). Each
## becomes a staging intent that BoardAsks runs (`BoardAsks.stage`: the
## play stages and the engine prompts are its asks,
## hunterdurbin/godzilla-sim-issue-tracker#260) — or, for a
## drag pickup, PlayDrag (`PlayDrag.begin`), or a commit. A press that only
## means something while an ask is open (a click with none open, an invalid
## zone) makes no intent.
##
## Controller (hunterdurbin/godzilla-sim-issue-tracker#182): GamepadBoardNav
## names the element under its cursor and calls the entry points below
## (`press_button`, `pick_hand_card`, `play_hand_card`, the slot clicks), so
## the pad makes the intents the pointer makes there and fakes no press.
## Pad A arrives twice — `pad_confirm` plus GamepadInput's mirrored
## `ui_accept` — so a commit identical to one already submitted this frame
## is dropped before the policy sees it (`_is_twin`).
##
## Policy seam (hunterdurbin/godzilla-sim-issue-tracker#184;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 5, 21): GameBoard
## exposes this module as `input_router`. A lesson sets `policy`, listens
## to `intent_refused`, and calls `policy_answers_changed()` when its
## answers change; the board narrows its offers with `allows` and
## re-derives them on `policy_changed`. An ask
## that closes before its commit passes that cleanup as `submit`'s
## `before_run` (AskContext.answer), so a refusal leaves it open.
##
## Board-only module: the harness stub and HeadlessBoard never load it.

## A commit intent passed the policy and is about to run. Emitted before the
## executor, so a commit that synchronously triggers another (an
## auto-skipped advance confirmation) is announced in causal order.
signal intent_committed(intent: BoardIntent)

## A player gesture's intent the policy refused
## (hunterdurbin/godzilla-sim-issue-tracker#152 row 21): nothing ran — the
## prompt, overlay or play stage it came from stays open. A lesson
## pulses its step dialog on it. Never emitted for a probe (`allows`).
signal intent_refused(intent: BoardIntent)

## The policy changed, or its answers did (`policy_answers_changed`): what
## the board offers re-derives — the action buttons and the advance
## confirmation (GameBoard.refresh_actions) and the open ask (BoardAsks).
signal policy_changed

## The PLAYs a drop puts on the card's place (`_note_drop`).
const DROP_PLAYS: Array[CardEnums.ActionType] = [
	CardEnums.ActionType.PLAY_BATTLE, CardEnums.ActionType.PLAY_STRATEGY, CardEnums.ActionType.PLAY_MONSTER,
]

## A board place (BoardIntent.PLACE_*) → the F4 editor's name for it
## (BoardEditorOverlayUI.intercept_board_click's `kind`).
const EDITOR_KINDS: Dictionary[StringName, String] = {
	BoardIntent.PLACE_ZONE: "zone",
	BoardIntent.PLACE_STRATEGY: "strategy",
	BoardIntent.PLACE_DISCARD: "discard",
	BoardIntent.PLACE_MONSTER_DECK: "monster_deck",
}

## Asked before every intent but those never refused (read-only ones and
## CONCEDE: `BoardIntent.is_never_refused`), and by the board's offer
## narrowing (`allows`). Default: allow everything; null restores that.
## Installing one re-derives what the board offers (`policy_changed`).
var policy: IntentPolicy = IntentPolicy.new():
	set(value):
		policy = value if value != null else IntentPolicy.new()
		policy_answers_changed()

var _board: Node
## The session (BoardModule.find_session, kept from _ready): its commands
## port and its match.
var _session: GameSession
## The session's TableView, kept from _ready: the seat that looks (`viewer`).
var _table: TableView
## The match as this screen shows it (GameSession.match, read fresh: the
## host adapter while an engine runs, the client one otherwise).
var _match: MatchView:
	get: return _session.match
var _offers: ActionOffers
var _drag: PlayDrag
## Router-owned button -> the handler its `pressed` runs; `press_button`
## runs the same handler for the pad.
var _button_handlers: Dictionary = {}
## The last commit submitted and its process frame: the pad-A twin guard.
var _last_commit: BoardIntent = null
var _last_commit_frame: int = -1
## The last refusal signalled and its process frame: one gesture (the pad's
## doubled A included) signals once.
var _last_refused: BoardIntent = null
var _last_refused_frame: int = -1


func _ready() -> void:
	_board = get_parent()
	_session = BoardModule.find_session(self)
	_table = BoardModule.find_table(self)


## Connect the board widgets that make intents. Called from the board's
## _ready right after ActionOffers.setup, before the mobile layout
## connects the FAB's collapse-on-press (which must run after the press).
func setup() -> void:
	_offers = _board.action_offers
	_drag = _board.play_drag
	_button_handlers = {
		_board.btn_play_battle: _on_action_pressed.bind(CardEnums.ActionType.PLAY_BATTLE),
		_board.btn_play_strategy: _on_action_pressed.bind(CardEnums.ActionType.PLAY_STRATEGY),
		_board.btn_gain_rage: _on_action_pressed.bind(CardEnums.ActionType.GAIN_RAGE),
		_board.btn_play_monster: _on_action_pressed.bind(CardEnums.ActionType.PLAY_MONSTER),
		_board.btn_invade: _on_action_pressed.bind(CardEnums.ActionType.INVADE),
		_board.btn_end_main: _on_end_main_pressed,
		_board.btn_cancel: _on_cancel_pressed,
		_board.btn_confirm: _on_confirm_pressed,
	}
	for btn: BaseButton in _button_handlers:
		btn.pressed.connect(_button_handlers[btn])
	for hand: CardManager in _board.player_hands:
		hand.card_selected.connect(_on_hand_card_selected.bind(hand))
		hand.hand_card_drag_started.connect(_on_hand_drag_started.bind(hand))
		hand.hand_card_drag_ended.connect(_on_hand_drag_ended)
	for pboard in _board.player_boards:
		pboard.zone_slot_clicked.connect(func(zone_num: int, pid: int) -> void:
			zone_slot_clicked(pid, zone_num - 1))
		pboard.strategy_slot_clicked.connect(func(idx: int, pid: int) -> void:
			strategy_slot_clicked(pid, idx))
		pboard.discard_clicked.connect(pile_clicked.bind(BoardIntent.PLACE_DISCARD))
		pboard.monster_deck_clicked.connect(pile_clicked.bind(BoardIntent.PLACE_MONSTER_DECK))
		pboard.zone_slot_right_clicked.connect(func(zone_num: int, pid: int) -> void:
			place_zoomed(pid, BoardIntent.PLACE_ZONE, zone_num - 1))
		pboard.strategy_slot_right_clicked.connect(func(idx: int, pid: int) -> void:
			place_zoomed(pid, BoardIntent.PLACE_STRATEGY, idx))


## The policy's answers changed (a lesson's step moved on): the board
## re-derives what it offers (`policy_changed`).
func policy_answers_changed() -> void:
	policy_changed.emit()


## Whether the policy would let `probe` through — read-only intents and
## CONCEDE always (`BoardIntent.is_never_refused`).
## Runs and signals nothing: the board narrows what it offers with it
## (button enables, selectable hand cards, zone and strategy highlights).
## A probe names only what the gesture has chosen so far (a BEGIN_ACTION has
## no card, a PICK_HAND_CARD no zone) and carries source `BoardIntent.PROBE`.
func allows(probe: BoardIntent) -> bool:
	return probe.is_never_refused() or policy.allows(probe)


## A person's game action is never held by the card flights: the queue
## catches up instead (FlightQueue.catch_up;
## hunterdurbin/godzilla-sim-issue-tracker#338, amending
## hunterdurbin/godzilla-sim-issue-tracker#239 row 13). Told on each commit
## but the engine's own auto-skipped confirmations.
func _catch_up_flights(intent: BoardIntent) -> void:
	if intent.source == &"auto_skip":
		return
	var queue := _flight_queue()
	if queue != null:
		queue.catch_up()


## The board's FlightQueue; null on a board without one (tests).
func _flight_queue() -> FlightQueue:
	return _board.get("flight_queue") if _board else null


## Run `intent` unless the policy refuses it. `before_run`, when given, is
## the caller's cleanup (close the prompt, close the play stage — a slot
## pick —, hide the overlay): it runs only once the policy accepted, right
## before the intent — a refused intent leaves the prompt or stage open. Returns false when
## refused (`intent_refused`), or when a PLAY's card is no longer in the hand
## (nothing is sent).
func submit(intent: BoardIntent, before_run: Callable = Callable()) -> bool:
	if _is_covered(intent) or _is_twin(intent):
		return false
	if not allows(intent):
		_refuse(intent)
		return false
	# The ask closes here, before a PLAY's hand-index check below: callers
	# check the card is still in the hand before submitting.
	if before_run.is_valid():
		before_run.call()
	if intent.is_read_only():
		if intent.kind == BoardIntent.Kind.INSPECT:
			var look := _look()
			if look != null:
				look.inspect(intent)
		return true
	if not intent.is_commit():
		var asks := _asks()
		if asks != null and asks.owns(intent):
			asks.stage(intent)
		elif intent.is_drag_pickup():
			_drag.begin(intent)
		return true
	# A PLAY names its card by id: resolve it now, so a commit is never
	# announced that cannot be sent (handlers gate on the hand index first).
	var hand_index := -1
	if intent.kind == BoardIntent.Kind.PLAY:
		hand_index = _hand_index(intent.seat, intent.card_id)
		if hand_index < 0:
			push_warning("[BoardInputRouter] %s: card not in hand" % intent)
			return false
	intent_committed.emit(intent)
	_catch_up_flights(intent)
	_note_drop(intent)
	_execute(intent, hand_index)
	return true


## A PLAY dropped on its place (a zone, a strategy slot, the monster) plays
## as no flight on this board: the card stays where it was dropped
## (FlightQueue.play_as_dropped; hunterdurbin/godzilla-sim-issue-tracker#239
## row 23). A drop on the rage area or discard pile is a discard, and flies.
## Told before the PLAY runs: a host's engine emits its flight at once.
func _note_drop(intent: BoardIntent) -> void:
	if intent.kind != BoardIntent.Kind.PLAY or intent.source != &"drag" or not intent.action in DROP_PLAYS:
		return
	var queue := _flight_queue()
	if queue != null:
		queue.play_as_dropped(intent.card_id)


## Whether `intent` is a player's under the reconnect overlay, where the board
## takes no input (hunterdurbin/godzilla-sim-issue-tracker#412): a press that
## began before the overlay came up can end under it. Nothing runs and nothing
## is signalled; what it came from stays open. The engine's own auto-skipped
## steps go on: a host's match does.
func _is_covered(intent: BoardIntent) -> bool:
	if intent.is_read_only() or intent.source == &"auto_skip":
		return false
	var reconnect: ReconnectController = _board.get("reconnect") if _board else null
	return reconnect != null and reconnect.is_overlay_active()


## True for the pad-A twin: a commit identical but for its source to the
## last one submitted, in the same process frame. One gesture commits once;
## a real second commit always differs (the first changed the state it
## names). Auto-skipped advance confirmations are the engine's, not a press:
## two can legitimately land in one frame.
func _is_twin(intent: BoardIntent) -> bool:
	if not intent.is_commit() or intent.source == &"auto_skip":
		return false
	var frame := int(Engine.get_process_frames())
	if frame == _last_commit_frame and intent.same_request(_last_commit):
		return true
	_last_commit = intent
	_last_commit_frame = frame
	return false


## Signal `intent_refused`, unless the same request was refused this frame
## (the pad-A twin of a staging intent, which `_is_twin` does not drop).
func _refuse(intent: BoardIntent) -> void:
	var frame := int(Engine.get_process_frames())
	if frame == _last_refused_frame and intent.same_request(_last_refused):
		return
	_last_refused = intent
	_last_refused_frame = frame
	intent_refused.emit(intent)


func _execute(intent: BoardIntent, hand_index: int) -> void:
	# The port is named in full on purpose: check_board_intents.py accepts a
	# submit_action only on `<...>session.commands`.
	var commands: MatchCommands = _session.commands
	match intent.kind:
		BoardIntent.Kind.PLAY:
			var params := {"hand_index": hand_index}
			if intent.zone >= 0:
				params["zone_index"] = intent.zone
			if intent.strategy_idx >= 0:
				params["strategy_index"] = intent.strategy_idx
			_board.before_action_sent()
			_session.commands.submit_action(intent.action, params)
		BoardIntent.Kind.END_MAIN:
			var asks := _asks()
			if asks != null:
				asks.close_stage() # End Main's own press, with a stage somehow open
			_board.before_action_sent()
			_session.commands.submit_action(CardEnums.ActionType.PASS)
		BoardIntent.Kind.ANSWER:
			_answer(intent, commands)
		BoardIntent.Kind.CONFIRM_ADVANCE:
			_board.close_advance_confirmation()
			commands.resolve_confirmation(intent.seat)
		BoardIntent.Kind.CHOOSE_FIRST_PLAYER:
			commands.resolve_first_player(int(intent.value))
		BoardIntent.Kind.CONCEDE:
			_board.end_game.concede(intent.seat)


# --- Widget signals -> intents ---

func _on_action_pressed(action: CardEnums.ActionType) -> void:
	submit(BoardIntent.begin_action(_match.current_seat(), action, &"action_button"))


## End Main asks for the pass confirmation when the player's setting says
## so; otherwise it passes.
func _on_end_main_pressed() -> void:
	var seat: int = _match.current_seat()
	if _board.turn_tracker.player_settings[seat].get("confirm_main_phase_pass", false):
		submit(BoardIntent.begin_end_main(seat, &"end_main_button"))
	else:
		submit(BoardIntent.end_main(seat, &"end_main_button"))


func _on_cancel_pressed() -> void:
	submit(BoardIntent.cancel(_match.current_seat(), &"cancel_button"))


## Confirm answers the advance confirmation while one is shown
## (CONFIRM_ADVANCE); shown as Skip, it skips the open ask (BoardAsks.skip: a
## zone target); otherwise it commits the open ask (BoardAsks.confirm: a
## zones target's picks, once their count is met; the End Main
## confirmation's END_MAIN).
func _on_confirm_pressed() -> void:
	if _board.awaiting_confirmation:
		submit(BoardIntent.confirm_advance(_board.confirmation_seat, &"confirm_button"))
		return
	var asks := _asks()
	if asks != null and not asks.skip(&"skip"):
		asks.confirm(&"confirm_button")


## A hand card clicked (or picked by the pad) in a hand in selection mode:
## the open ask's gesture (a card pick's pick, a hand card prompt's pick, a
## hand discard's toggle).
func _on_hand_card_selected(card: Control, _visual_index: int, hand: CardManager) -> void:
	var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
	ask_gesture(BoardGesture.hand_card(_board.player_hands.find(hand), card_id, &"hand_card"))


## A hand card picked up by a drag (mouse or touch): a PICK_HAND_CARD
## (source `drag`) when the board offers drag plays now. A refused pickup
## (signalled) lights no drop target and plays nothing; the drag goes on as
## a reorder of the hand fan, which is never refused.
func _on_hand_drag_started(card: Control, hand: CardManager) -> void:
	var intent := _drag.pickup_intent(hand, card)
	if intent:
		submit(intent)


## A dragged hand card released at `drop_position` (the release event's
## point, never the OS cursor): a drop on a lit target submits its PLAY.
func _on_hand_drag_ended(card: Control, drop_position: Vector2) -> void:
	_drag.drop(card, drop_position)


## A zone slot click (`zone` 0-based) on `board_pid`'s board — a slot's
## click, the pad's A on a zone. In order: the F4 editor's click intercept;
## while the open ask takes zone slots (`AskView.takes_zone_slots`), its
## gesture (a zone target's pick, a zones target's toggle, a battle card's
## placement); otherwise an INSPECT of the zone (its stack viewer).
func zone_slot_clicked(board_pid: int, zone: int) -> void:
	if _editor_intercepts(BoardIntent.PLACE_ZONE, board_pid, zone):
		return
	var asks := _asks()
	if asks != null and asks.view.takes_zone_slots:
		ask_gesture(BoardGesture.zone(board_pid, zone, &"zone_slot"))
		return
	submit(BoardIntent.inspect(_table.viewer(), board_pid, BoardIntent.PLACE_ZONE, zone, &"zone_slot"))


## A discard pile or monster deck click (`place` a BoardIntent.PLACE_*) on
## `board_pid`'s board — the pile's click, the pad's A on it: the F4
## editor's click intercept, else an INSPECT of the pile (its viewer). No
## ask takes a pile.
func pile_clicked(board_pid: int, place: StringName, source: StringName = &"pile") -> void:
	if _editor_intercepts(place, board_pid, -1):
		return
	submit(BoardIntent.inspect(_table.viewer(), board_pid, place, -1, source))


## A right-click on a zone or strategy slot, the pad's Y on a zone, strategy
## slot or discard pile (`index` -1 for a pile): a `look_zoom` of the
## place's top card. The editor and the asks take no right-click.
func place_zoomed(board_pid: int, place: StringName, index: int, source: StringName = &"right_click") -> void:
	submit(BoardIntent.look_zoom(_table.viewer(), board_pid, place, index, source))


## The F4 board editor took the click on `place` (a BoardIntent.PLACE_*,
## named to it through EDITOR_KINDS); it runs ahead of every other reading
## of a board click.
func _editor_intercepts(place: StringName, board_pid: int, index: int) -> bool:
	var editor: Node = _board.get("board_editor_overlay") if _board else null
	return editor != null and editor.intercept_board_click(EDITOR_KINDS[place], board_pid, index)


## The board's LookController; null on a board without one (tests).
func _look() -> LookController:
	return _board.get("look") if _board else null


## A pointer press seen by GameBoard._input, ahead of GUI picking (a card
## on a slot would otherwise take the click). While an ask is open
## (BoardAsks), a left press on a board element is that ask's gesture
## (`ask_gesture`; source `zone_click` on a zone, `board_click` elsewhere):
## the choose-opponent prompt takes a press on a candidate's board, a zone
## target a press on a zone it offers, a battle card's slot pick
## (ZoneSlotStage) a press on any of the rules' zones of its board — its
## PLAY, refused (signalled) on an unlit one, the stage then staying open.
## Hit-tests the event's own position, so a synthetic click places a card.
## True when the press was taken.
func pointer_pressed(event: InputEvent) -> bool:
	var press := event as InputEventMouseButton
	if press == null or press.button_index != MOUSE_BUTTON_LEFT or not press.pressed:
		return false
	# The F4 editor's click intercept runs ahead of the ask, as it does
	# ahead of a zone slot's click (`zone_slot_clicked`).
	var asks := _asks()
	if asks == null or not asks.is_open():
		return false
	var gesture := asks.ctx.gesture_at(press.global_position, &"board_click")
	if gesture != null and gesture.target == BoardGesture.Target.ZONE:
		gesture.source = &"zone_click"
		if _editor_intercepts(BoardIntent.PLACE_ZONE, gesture.seat, gesture.index):
			return true
	return ask_gesture(gesture)


## A gesture (pointer press, controller A) on a board element while an ask
## is open: BoardAsks.press, which submits the open ask's intent back here.
## True when the gesture was the ask's, whether or not the policy accepted it.
func ask_gesture(gesture: BoardGesture) -> bool:
	var asks := _asks()
	return asks != null and asks.press(gesture)


## The board's BoardAsks; null on a board without one (tests).
func _asks() -> BoardAsks:
	return _board.get("asks") if _board else null


## A press on option `index` of the choice panel (its button's click, or the
## pad's A through `press_button`): the open ask's option, for its chooser
## (BoardAsks.choose_option).
func choice_option_pressed(index: int) -> void:
	var asks := _asks()
	if asks != null:
		asks.choose_option(index, &"choice_button")


## A strategy slot click on `board_pid`'s board — a slot's click, the pad's
## A on it — in `zone_slot_clicked`'s order: the F4 editor's intercept; while
## the open ask takes strategy slots, its gesture (a strategy target's pick,
## a strategy card's slot pick); otherwise an INSPECT of the slot (the
## strategy card and what lies under it).
func strategy_slot_clicked(board_pid: int, strategy_idx: int) -> void:
	if _editor_intercepts(BoardIntent.PLACE_STRATEGY, board_pid, strategy_idx):
		return
	var asks := _asks()
	if asks != null and asks.view.takes_strategy_slots:
		ask_gesture(BoardGesture.strategy(board_pid, strategy_idx, &"strategy_slot"))
		return
	submit(BoardIntent.inspect(_table.viewer(), board_pid, BoardIntent.PLACE_STRATEGY, strategy_idx,
			&"strategy_slot"))


# --- Controller entry points (GamepadBoardNav) ---

## A (or the End Main / Confirm button binding) on a button element. A
## router-owned button runs the handler its `pressed` runs, and a choice
## button answers its option — the intents a click makes. Any other button
## is chrome (hand sort and toggles, trays, menus, sound, the FAB toggle):
## no game action, so it is pressed the way the pointer presses it — the one
## press the pad still synthesizes, and only here. A mobile FAB action
## button also collapses the FAB, as its click does (MobileFab wires that
## to the button's own `pressed`, which a handler call skips).
func press_button(btn: BaseButton) -> void:
	var handler: Callable = _button_handlers.get(btn, Callable())
	if handler.is_valid():
		handler.call()
		if _board.mobile.fab.is_action_button(btn):
			_board.mobile.fab.collapse_instant()
		return
	var option: int = _board.choice_panel.option_of(btn)
	if option >= 0:
		# Even a disabled one: the policy refuses it, signalled.
		choice_option_pressed(option)
		return
	if btn.toggle_mode:
		btn.button_pressed = not btn.button_pressed # emits toggled
	btn.pressed.emit()


## A on a hand card while its hand is in selection mode: the pick a click on
## that card makes (CardManager's selectable gate, then its intent).
func pick_hand_card(hand: CardManager, card: Control) -> void:
	var index := hand.managed_cards.find(card)
	if hand.can_select_at(index):
		_on_hand_card_selected(card, index, hand)


## A / LT / RT on a hand card in free browse: play it as `action` — the
## action's BEGIN_ACTION (source `pad`: no button was pressed), then the
## card's pick, the intents of pressing the button and clicking the card.
## False when nothing was picked: an ask is already open, the policy
## refuses the card's pick for `action` (signalled), the card pick would
## not offer `card` (`ActionOffers.offers_hand_play`: the rules, or
## the policy's PLAY for a pick that commits), or the policy refuses the
## BEGIN_ACTION — all decided before any play stage opens. Should the
## opened pick still not offer `card`, the pad backs out of the stage it
## opened itself: staged directly, not asked of the policy, so a policy
## refusing CANCEL cannot leave it open.
func play_hand_card(hand: CardManager, card: Control, action: CardEnums.ActionType) -> bool:
	var asks := _asks()
	if asks == null or asks.is_open():
		return false
	var seat: int = _match.current_seat()
	var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
	var pick := BoardIntent.pick_hand_card(seat, card_id, action, &"", BoardIntent.PROBE)
	if not allows(pick):
		pick.source = &"pad"
		_refuse(pick)
		return false
	if not _offers.offers_hand_play(card, action):
		return false
	submit(BoardIntent.begin_action(seat, action, &"pad"))
	if not asks.is_open(CardPickStage.KIND):
		return false
	if hand.managed_cards.find(card) < 0 or not ("is_selectable" in card and card.is_selectable):
		asks.stage(BoardIntent.cancel(seat, &"pad"))
		return false
	pick_hand_card(hand, card)
	return true


## Esc / B after the overlays and the mobile FAB (GameBoard._input): the
## board rungs, which the open ask decides (`BoardAsks.cancel_key`: a
## mandatory prompt refuses it, an optional one is skipped, a play stage is
## backed out of). True when a rung took the key.
func cancel_key() -> bool:
	var asks := _asks()
	return asks != null and asks.cancel_key()


## The engine-choice answers: the board prompts (BoardAsks' asks) and
## the gallery overlays (EffectUIRouter builds their intents; value shapes in
## its header).
func _answer(intent: BoardIntent, commands: MatchCommands) -> void:
	match intent.prompt:
		&"deck_search":
			commands.resolve_deck_search(intent.seat, intent.value)
		&"card_select":
			commands.resolve_card_select(intent.seat, _cards(intent.value))
		&"deck_arrange":
			commands.resolve_deck_arrange(intent.seat, _cards(intent.value["keep"]), _cards(intent.value["discard"]))
		&"monster_rankup":
			commands.resolve_monster_rankup(intent.seat, int(intent.value))
		&"cards_revealed":
			commands.resolve_cards_revealed(intent.seat)
		&"choice":
			commands.resolve_choice(intent.seat, int(intent.value))
		&"zone_target":
			commands.resolve_zone_target(intent.seat, intent.zone)
		&"zones_target":
			var zones: Array[int] = []
			zones.assign(intent.value)
			commands.resolve_zones_target(intent.seat, zones)
		&"strategy_target":
			commands.resolve_strategy_target(intent.seat, intent.strategy_idx)
		&"opponent_choice":
			commands.resolve_opponent_choice(intent.seat, int(intent.value))
		&"hand_card_selection":
			# "" = skip (-1); an id no longer in the hand also answers -1.
			commands.resolve_hand_card_selection(intent.seat, _hand_index(intent.seat, intent.card_id))
		&"hand_discard":
			commands.resolve_hand_discard(intent.seat, _hand_indices(intent.seat, intent.value))
		_:
			push_error("[BoardInputRouter] no executor for %s" % intent)


## The card's index in the seat's hand at commit time, -1 if absent.
func _hand_index(seat: int, card_id: String) -> int:
	if card_id.is_empty():
		return -1
	var hand: Array = _match.player(seat).hand
	for i in range(hand.size()):
		if hand[i].get("id", "") == card_id:
			return i
	return -1


## A card list as the port's typed Array[Dictionary].
func _cards(cards: Array) -> Array[Dictionary]:
	var typed: Array[Dictionary] = []
	typed.assign(cards)
	return typed


## Each id's hand index, in order; an id matches one hand card at most.
func _hand_indices(seat: int, card_ids: Array) -> Array[int]:
	var hand: Array = _match.player(seat).hand
	var indices: Array[int] = []
	for card_id: String in card_ids:
		for i in range(hand.size()):
			if hand[i].get("id", "") == card_id and i not in indices:
				indices.append(i)
				break
	return indices
