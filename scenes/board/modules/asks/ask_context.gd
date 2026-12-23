class_name AskContext
extends RefCounted

## What a BoardAsk may touch on the board (hunterdurbin/godzilla-sim-issue-tracker#259):
## the router's policy and submit, the seats' boards and the prompt row; for
## the play stages (hunterdurbin/godzilla-sim-issue-tracker#260) also the
## rules' playable cards and zones, the action buttons, Cancel and the
## picked card's highlight. Injected into BoardAsks (`BoardAsks.ctx`): this
## class is the GameBoard's; a unit test subclasses it with a fake that
## overrides every method its asks call (tests/unit/board/test_board_asks.gd,
## test_board_asks_play_stages.gd), so no ask reaches the board any other
## way.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
## A hand card picked by a hand discard.
const HAND_PICKED_TINT := Color(1.0, 0.5, 0.5, 1.0)

## The BoardAsks this context serves (set by BoardAsks): `answer` stages
## the open ask with it.
var asks: BoardAsks
## The GameBoard (null in a test's fake).
var _board: Node
## The board's session (BoardModule.find_session; null under a test's fake).
var _session: GameSession
## The match as this screen shows it (GameSession.match, read fresh).
var _match: MatchView:
	get: return _session.match


func _init(board: Node) -> void:
	_board = board
	if board != null:
		_session = BoardModule.find_session(board, true)


## Offer narrowing: whether the policy lets `probe` through
## (BoardInputRouter.allows).
func allows(probe: BoardIntent) -> bool:
	return _board.input_router.allows(probe)


## Submits `intent` through BoardInputRouter; `before_run` runs only when
## the policy accepts it.
func submit(intent: BoardIntent, before_run: Callable = Callable()) -> bool:
	return _board.input_router.submit(intent, before_run)


## Submits an ask's answer: the open ask is staged with it (closing it,
## or opening the ask that follows) once the policy accepts, before the
## answer runs — the engine may ask the next prompt inside it. False when
## refused (the ask stays open).
func answer(intent: BoardIntent) -> bool:
	return submit(intent, asks.stage.bind(intent))


## Every seat at the table.
func seats() -> Array[int]:
	var all: Array[int] = []
	for seat in range(_board.player_boards.size()):
		all.append(seat)
	return all


## The gesture a press at `point` (canvas coordinates) makes: a zone of the
## board under it, else that board; null off every board.
func gesture_at(point: Vector2, source: StringName) -> BoardGesture:
	for seat in seats():
		var pboard: Control = _board.board_for(seat)
		if pboard == null or not pboard.is_visible_in_tree() or not pboard.playmat_global_rect().has_point(point):
			continue
		for zone in range(8):
			if pboard.zone_drawn_rect(zone).has_point(point):
				return BoardGesture.zone(seat, zone, source)
		return BoardGesture.board(seat, source)
	return null


## Rings `seat`'s board (PlayerBoard.ChoiceRing).
func set_ring(seat: int, ring: int) -> void:
	var pboard: Control = _board.board_for(seat)
	if pboard:
		pboard.set_choice_ring(ring as PlayerBoardScript.ChoiceRing)


## Lights `zones` (0-based) on `seat`'s board; [] clears.
func light_zones(seat: int, zones: Array[int]) -> void:
	var pboard: Control = _board.board_for(seat)
	if pboard:
		pboard.highlight_valid_zones(zones)


## Lights `zones` (0-based) on `seat`'s board as a zone prompt's targets
## (highlighted and clickable, even when occupied); [] clears.
func light_zone_slots(seat: int, zones: Array[int]) -> void:
	var pboard: Control = _board.board_for(seat)
	if pboard == null:
		return
	pboard.highlight_valid_zones(zones)
	for i in range(pboard.zone_slots.size()):
		var slot: Slot = pboard.zone_slots[i]
		if slot:
			slot.in_selection_mode = i in zones


## Lights `slots` on `seat`'s board (highlighted and clickable); [] clears.
func light_strategy_slots(seat: int, slots: Array[int]) -> void:
	var pboard: Control = _board.board_for(seat)
	if pboard == null:
		return
	for i in range(pboard.strategy_slots.size()):
		var slot: Slot = pboard.strategy_slots[i]
		if slot:
			slot.set_highlighted(i in slots)
			slot.in_selection_mode = i in slots


## Shows (or clears) a card of `seat`'s board as already picked.
func show_picked(seat: int, zone: int, on: bool) -> void:
	var pboard: Control = _board.board_for(seat)
	if pboard:
		pboard.set_zone_picked(zone, on)


## The per-copy ids of the cards at `hand_indices` of `seat`'s hand (the
## engine's order); an index past the hand is dropped.
func hand_card_ids(seat: int, hand_indices: Array[int]) -> Array[String]:
	var hand: Array = _match.player(seat).hand
	var ids: Array[String] = []
	for i in hand_indices:
		if i < hand.size():
			ids.append(hand[i].get("id", ""))
	return ids


## Where `card_ids` sit in `seat`'s hand fan (CardManager.managed_cards
## indices, in `card_ids` order); a card not in the fan is dropped.
func hand_fan_indices(seat: int, card_ids: Array[String]) -> Array[int]:
	var fan: Array[int] = []
	var hand: CardManager = _board.hand_for(seat)
	if hand == null:
		return fan
	for card_id in card_ids:
		for j in range(hand.managed_cards.size()):
			var card: Control = hand.managed_cards[j]
			if "card_data" in card and card.card_data.get("id") == card_id:
				fan.append(j)
				break
	return fan


## The per-copy ids of `seat`'s hand cards, in fan order
## (CardManager.managed_cards).
func hand_fan_ids(seat: int) -> Array[String]:
	var ids: Array[String] = []
	var hand: CardManager = _board.hand_for(seat)
	if hand == null:
		return ids
	for card: Control in hand.managed_cards:
		ids.append(card.card_data.get("id", "") if "card_data" in card else "")
	return ids


## Shows (or clears) the card `card_id` of `seat`'s hand as picked (tinted
## red: a hand discard's pick).
func show_hand_picked(seat: int, card_id: String, on: bool) -> void:
	var hand: CardManager = _board.hand_for(seat)
	if hand == null:
		return
	for card: Control in hand.managed_cards:
		if "card_data" in card and card.card_data.get("id", "") == card_id:
			card.modulate = HAND_PICKED_TINT if on else Color.WHITE
			return


## Puts `seat`'s hand in selection mode with the fan slots `cards`
## selectable (clickable, and the controller cursor's stops); [] makes no
## card selectable.
func light_hand_cards(seat: int, cards: Array[int]) -> void:
	var hand: CardManager = _board.hand_for(seat)
	if hand == null:
		return
	# The manager reads [] as "every card": pass an index no card has. A
	# typed local: `[-1] as Array[int]` arrives untyped
	# (hunterdurbin/godzilla-sim-issue-tracker#293).
	var none: Array[int] = [-1]
	hand.enter_selection_mode(cards if not cards.is_empty() else none)


## Takes `seat`'s hand out of selection mode.
func unlight_hand(seat: int) -> void:
	var hand: CardManager = _board.hand_for(seat)
	if hand:
		hand.exit_selection_mode()


## Turns `seat`'s hand face up, so its owner sees what to pick from.
func reveal_hand(seat: int) -> void:
	var pboard: Control = _board.board_for(seat)
	if pboard:
		pboard.set_hand_face_down(false)


## Puts every hand back face up or down as the turn shows it.
func restore_hand_visibility() -> void:
	_board.layout.update_hand_visibility()


## Shows the prompt row with `text`; "" hides it.
func show_prompt_row(text: String) -> void:
	_board.card_select_prompt.text = text
	_board.action_prompt_panel.visible = not text.is_empty()


## The mini previews above the prompt row: the effect's source card and
## the card being placed ("" for none).
func show_previews(source_id: String, placed_id: String) -> void:
	_board.selection.show_prompt_previews(source_id, placed_id)


func clear_previews() -> void:
	_board.selection.clear_prompt_previews()


## An engine prompt's text as shown: a `STR_` key translated, else as is.
func translate(text: String) -> String:
	return _board.translated_text(text)


## Locks every action button while the ask is open.
func disable_actions() -> void:
	_board.selection.disable_action_buttons()


## Shows Cancel, pressable when `enabled` (a play stage's back-out).
func show_cancel_button(enabled: bool) -> void:
	var btn: Button = _board.btn_cancel
	btn.text = tr("STR_GB_CANCEL")
	btn.disabled = not enabled


## The action buttons come back as the rules offer them (a play stage
## backed out of).
func restore_actions() -> void:
	_board.selection.restore_action_buttons()


## The hand indices of `seat`'s cards the rules let `action`
## (CardEnums.ActionType) take now; [] when it is not `seat`'s turn on this
## screen.
func playable_hand(seat: int, action: int) -> Array[int]:
	return _board.selection.playable_cards(seat, action)


## The zones (0-based) of `seat`'s board the rules let the battle card
## `card_id` be played into ("" for none: the battle-card zones).
func battle_zones(seat: int, card_id: String) -> Array[int]:
	return _board.selection.battle_zones(seat, card_id)


## `seat`'s free strategy zones.
func free_strategy_zones(seat: int) -> Array[int]:
	return _match.player(seat).get_empty_strategy_zone_indices()


## Whether `card_id` is still in `seat`'s hand.
func holds_card(seat: int, card_id: String) -> bool:
	return not find_card(_match.player(seat).hand, card_id).is_empty()


## The card of per-copy id `card_id` in `cards` (a hand); {} when absent or
## `card_id` is "".
static func find_card(cards: Array, card_id: String) -> Dictionary:
	if card_id.is_empty():
		return {}
	for card: Dictionary in cards:
		if card.get("id", "") == card_id:
			return card
	return {}


## Highlights the card `card_id` of `seat`'s hand as the one picked (one at
## a time).
func highlight_hand_card(seat: int, card_id: String) -> void:
	_board.selection.highlight_hand_card(seat, card_id)


## Takes the picked card's highlight off.
func clear_card_highlight() -> void:
	_board.selection.clear_card_highlight()


## The placing seat's hand gets out of the board's way (a slot pick).
func collapse_hand_for_placement(seat: int) -> void:
	_board.selection.collapse_hand_for_placement(seat)


## Every hand a slot pick collapsed expands again.
func restore_hands() -> void:
	_board.selection.restore_hands()


## Shows or blanks the Cancel / Confirm row.
func show_step_buttons(on: bool) -> void:
	_board.set_step_buttons_shown(on)


## Shows the Confirm button as Skip (`shown`), pressable when `enabled`;
## not shown: back to Confirm, disabled.
func show_skip_button(shown: bool, enabled: bool) -> void:
	var btn: Button = _board.btn_confirm
	btn.text = tr("STR_GB_SKIP") if shown else tr("STR_GB_CONFIRM")
	btn.disabled = not (shown and enabled)


## Shows the Confirm button as Confirm, pressable when `enabled`.
func show_confirm_button(enabled: bool) -> void:
	var btn: Button = _board.btn_confirm
	btn.text = tr("STR_GB_CONFIRM")
	btn.disabled = not enabled


## Shows the choice panel (SelectionController's ChoicePanel): a button per
## option in `options` (untranslated), the prompt header, each option's card
## thumb (`card_ids`, "" for none) and the board card it points at on hover
## (`source_refs`, {} for none). The action buttons hide while it is up; its
## buttons press as the open ask's CHOICE_OPTION gestures
## (BoardAsks.choose_option, for its chooser).
func show_choice_panel(options: Array[String], prompt: String, card_ids: Array[String],
		source_refs: Array) -> void:
	_board.selection.open_choice_panel(options, prompt, card_ids, source_refs)


## Enables the choice panel's options at `offered`, disables the rest.
func offer_choice_options(offered: Array[int]) -> void:
	_board.selection.offer_choice_options(offered)


## Takes the choice panel down and brings the action buttons back.
func hide_choice_panel() -> void:
	_board.selection.close_choice_panel()


## The pointer's position (canvas coordinates).
func pointer_position() -> Vector2:
	return _board.get_global_mouse_position()


## Whether the player is on the controller (no pointer hover then).
func using_gamepad() -> bool:
	return GamepadHelper.is_using_gamepad()
