class_name PlayDrag
extends Node

## Dragging a hand card to play it, from the pickup to a play intent
## (docs/architecture/maintainability-patterns.md § T1;
## hunterdurbin/godzilla-sim-issue-tracker#367), public as
## `GameBoard.play_drag`: which places the card may be dropped on, their
## light, the snap preview over them, and the PLAY a drop makes. That PLAY is
## the one a click makes (ADR 0009), submitted through BoardInputRouter, and
## a drag starts, and plays, only while a click could play the card
## (`ActionOffers.awaits_action`). The hand fan's reorder, which goes
## on under every drag, is CardManager's.
##
## What the card can do comes from HandPlays, as the hand hints' does. The
## policy narrows what is lit and snapped to; a drop tests the rules'
## targets, so a drop on an unlit one is a refused (signalled) PLAY.
##
## The board members it may touch are capped
## (scripts/tools/check_board_member_caps.py).


## One picked-up card and the places it may be dropped on.
class Drag extends RefCounted:
	var card: Control
	## The card's play when the rules allow it (PASS: none).
	var action: CardEnums.ActionType = CardEnums.ActionType.PASS
	## By the rules: the zones (0-based) of a battle card, or the monster's
	## for a monster card, and whether the rage and discard displays take it.
	var zones: Array[int] = []
	var can_rage: bool = false
	var can_invade: bool = false
	## The targets above whose PLAY the policy allows: lit and snapped to.
	var offered_zones: Array[int] = []
	var offered_strategy: Array[int] = []
	var offers_rage: bool = false
	var offers_invade: bool = false

	func _init(dragged: Control) -> void:
		card = dragged

	func card_id() -> String:
		return str(card.card_data.get("id", ""))

	## The PLAY on zone `zone`: a monster card's names no zone.
	func zone_play(seat: int, zone: int, source: StringName) -> BoardIntent:
		var play_zone := -1 if action == CardEnums.ActionType.PLAY_MONSTER else zone
		return BoardIntent.play(seat, action, card_id(), play_zone, source)


## The card being dragged to play; null when none is (a refused pickup, a
## fan reorder). Only this module sets it.
var current: Drag = null

var _board: Node
var _session: GameSession
## The match as this screen shows it (GameSession.match, read fresh).
var _match: MatchView:
	get: return _session.match
## The slot or display the dragged card is snapped to.
var _snap_target: Control = null


func _ready() -> void:
	_board = get_parent()
	_session = BoardModule.find_session(self)
	_session.match_reset.connect(_on_match_reset)


## A rematch (the session's match_reset): the drag is forgotten.
func _on_match_reset() -> void:
	current = null


## The staging intent a pickup of `card` from `hand` makes (a PICK_HAND_CARD
## with no action and no prompt, source `drag`), or null when the board
## offers no drag play now — the card then only reorders the fan.
func pickup_intent(hand: CardManager, card: Control) -> BoardIntent:
	if not _board.action_offers.awaits_action():
		return null
	var seat := _match.current_seat()
	var card_data: Dictionary = card.card_data if "card_data" in card else {}
	if card_data.is_empty():
		return null
	var pboard := _turn_board()
	if not pboard or pboard.hand_manager != hand:
		return null
	return BoardIntent.pick_hand_card(seat, card_data.get("id", ""), -1, &"", &"drag")


## A pickup the router let through (`pickup_intent`): finds where the card
## may be dropped, lights what the policy offers and moves the hand out of
## the way.
func begin(pickup: BoardIntent) -> void:
	var pboard := _turn_board()
	var card := _hand_card(pboard, pickup.card_id)
	if card == null:
		return
	_snap_target = null
	current = Drag.new(card)
	_find_targets(current)
	_offer_targets(current, pboard)
	if not current.offered_zones.is_empty():
		pboard.highlight_valid_zones(current.offered_zones)
	for strategy_idx: int in current.offered_strategy:
		pboard.strategy_slots[strategy_idx].set_highlighted(true)
	if current.offers_rage:
		pboard.highlight_rage_zone(true)
	if current.offers_invade:
		pboard.highlight_discard_zone(true)
	_board.action_offers.collapse_hand_for_placement(_match.current_seat())


## The snap preview, once a frame (GameBoard._process, which skips it under
## the reconnect overlay).
func process_drag() -> void:
	if current == null or not is_instance_valid(current.card) or not current.card.is_dragging:
		if _snap_target:
			_end_snap_preview()
		return
	var target := _snap_target_at(current.card.pointer_position)
	if target == _snap_target:
		return
	if _snap_target:
		_end_snap_preview()
	if target:
		_start_snap_preview(target)


## The drag of `card` ended at `drop_position` (BoardInputRouter): a drop
## on a target the drag may play it on by the rules submits that PLAY
## through the router; anywhere else, or when the policy refuses the PLAY
## (an unlit target), the hand fan takes it back (a reorder).
func drop(card: Control, drop_position: Vector2) -> void:
	_end_snap_preview()
	var pboard := _turn_board()
	if pboard:
		pboard.clear_highlights()
	var play: BoardIntent = null
	if pboard and current != null and current.card == card:
		play = _play_at(drop_position)
	if play:
		pboard.hand_manager.drop_handled = true
		# A battle or monster card dropped on a zone stays there while it plays.
		if play.zone >= 0 or play.action == CardEnums.ActionType.PLAY_MONSTER:
			card.is_locked_in_zone = true
	current = null
	_board.action_offers.restore_hands()
	if play and not _board.input_router.submit(play):
		# Refused: the hand fan takes the card back.
		pboard.hand_manager.drop_handled = false
		card.is_locked_in_zone = false


## The PLAY a drop of the current drag at `point` makes: the first of its
## rules targets (lit or not — the policy judges the PLAY) under the point,
## in the order rage display, discard display, free visible strategy slot /
## zone; null for none, once the card has left the turn seat's hand, or
## once the board awaits no action (locked since the pickup).
func _play_at(point: Vector2) -> BoardIntent:
	if current == null or not _board.action_offers.awaits_action() \
			or HandPlays.hand_index(_match, current.card_id()) < 0:
		return null
	var pboard := _turn_board()
	var seat := _match.current_seat()
	if current.can_rage and _covers(pboard.rage_display, point):
		return BoardIntent.play(seat, CardEnums.ActionType.GAIN_RAGE, current.card_id(), -1, &"drag")
	if current.can_invade and _covers(pboard.discard_display, point):
		return BoardIntent.play(seat, CardEnums.ActionType.INVADE, current.card_id(), -1, &"drag")
	# Strategy cards go into the free strategy slot they are dropped on
	# (10.5.2.1.3).
	if current.action == CardEnums.ActionType.PLAY_STRATEGY:
		var strategy_idx := _free_strategy_slot_at(pboard, point)
		return BoardIntent.play_strategy(seat, current.card_id(), strategy_idx, &"drag") if strategy_idx >= 0 else null
	for zone: int in current.zones:
		if _covers(pboard.zone_slots[zone], point):
			return current.zone_play(seat, zone, &"drag")
	return null


# --- The targets ---

## Where the rules let the dragged card go (HandPlays).
func _find_targets(drag: Drag) -> void:
	var seat := _match.current_seat()
	for action: int in HandPlays.by_rules(_match, drag.card.card_data):
		match action:
			CardEnums.ActionType.GAIN_RAGE:
				drag.can_rage = true
			CardEnums.ActionType.INVADE:
				drag.can_invade = true
			CardEnums.ActionType.PLAY_BATTLE:
				drag.action = CardEnums.ActionType.PLAY_BATTLE
				drag.zones = _match.battle_zones(seat, drag.card_id())
			CardEnums.ActionType.PLAY_STRATEGY:
				drag.action = CardEnums.ActionType.PLAY_STRATEGY
			CardEnums.ActionType.PLAY_MONSTER:
				var monster_zone := _match.player(seat).monster_zone - 1
				if monster_zone >= 0 and monster_zone < 8:
					drag.action = CardEnums.ActionType.PLAY_MONSTER
					drag.zones = [monster_zone]


## Narrows the rules' targets to those whose PLAY the policy allows
## (hunterdurbin/godzilla-sim-issue-tracker#184).
func _offer_targets(drag: Drag, pboard: Control) -> void:
	var seat := _match.current_seat()
	for zone: int in drag.zones:
		if _allows(drag.zone_play(seat, zone, BoardIntent.PROBE)):
			drag.offered_zones.append(zone)
	if drag.action == CardEnums.ActionType.PLAY_STRATEGY:
		# The slots PlayerBoard.highlight_strategy_zones lights: empty ones.
		for strategy_idx: int in range(pboard.strategy_slots.size()):
			var slot: Slot = pboard.strategy_slots[strategy_idx]
			if slot and not slot.has_card() \
					and _allows(BoardIntent.play_strategy(seat, drag.card_id(), strategy_idx, BoardIntent.PROBE)):
				drag.offered_strategy.append(strategy_idx)
	drag.offers_rage = drag.can_rage and _allows(
			BoardIntent.play(seat, CardEnums.ActionType.GAIN_RAGE, drag.card_id(), -1, BoardIntent.PROBE))
	drag.offers_invade = drag.can_invade and _allows(
			BoardIntent.play(seat, CardEnums.ActionType.INVADE, drag.card_id(), -1, BoardIntent.PROBE))


func _allows(probe: BoardIntent) -> bool:
	return _board.input_router.allows(probe)


## The turn seat's PlayerBoard.
func _turn_board() -> Control:
	return _board.board_for(_match.current_seat())


## The Card control of `card_id` in `pboard`'s hand fan, null if absent.
func _hand_card(pboard: Control, card_id: String) -> Control:
	for card: Control in pboard.hand_manager.managed_cards:
		if "card_data" in card and card.card_data.get("id", "") == card_id:
			return card
	return null


## The empty strategy zone whose (shown) slot on `pboard` is under `point`,
## else -1: where a dragged strategy card would go.
func _free_strategy_slot_at(pboard: Control, point: Vector2) -> int:
	for strategy_idx: int in _match.player(_match.current_seat()).get_empty_strategy_zone_indices():
		var slot: Slot = pboard.strategy_slots[strategy_idx]
		if slot and slot.visible and _covers(slot, point):
			return strategy_idx
	return -1


static func _covers(place: Control, point: Vector2) -> bool:
	return place != null and Rect2(place.global_position, place.size).has_point(point)


# --- The snap preview ---

## The offered target under `point`, null for none.
func _snap_target_at(point: Vector2) -> Control:
	var pboard := _turn_board()
	if not pboard:
		return _snap_target
	for zone: int in current.offered_zones:
		if zone < pboard.zone_slots.size() and _covers(pboard.zone_slots[zone], point):
			return pboard.zone_slots[zone]
	if current.action == CardEnums.ActionType.PLAY_STRATEGY:
		var strategy_idx := _free_strategy_slot_at(pboard, point)
		if strategy_idx in current.offered_strategy:
			return pboard.strategy_slots[strategy_idx]
	if current.offers_rage and _covers(pboard.rage_display, point):
		return pboard.rage_display
	if current.offers_invade and _covers(pboard.discard_display, point):
		return pboard.discard_display
	return null


## Shows the dragged card fitted into `target`, centred.
func _start_snap_preview(target: Control) -> void:
	_snap_target = target
	var target_rect := Rect2(target.global_position, target.size)
	if target is Slot:
		# The slot's content rect: its card-shaped area.
		var content_rect: Rect2 = target._content_rect
		target_rect = Rect2(target.global_position + content_rect.position, content_rect.size)
	var card_size: Vector2 = current.card.size
	var fit_scale := minf(target_rect.size.x / card_size.x, target_rect.size.y / card_size.y)
	var target_pos := target_rect.position + (target_rect.size - card_size * fit_scale) / 2.0
	current.card.start_snap_preview(target_pos, Vector2(fit_scale, fit_scale))


func _end_snap_preview() -> void:
	_snap_target = null
	if current != null and is_instance_valid(current.card) and current.card.is_snap_previewing:
		current.card.end_snap_preview()
