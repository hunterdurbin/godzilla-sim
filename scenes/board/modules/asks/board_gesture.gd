class_name BoardGesture
extends RefCounted

## A player's gesture on a board element, before it means anything: "pressed
## seat 2's Zone 5", "pressed seat 3's board". The open ask decides what it
## means (`BoardAsks.intent_for`): an intent, or nothing. Every gesture names
## the seat whose element it is on, so an ask works the same on any board of
## an All Together table (hunterdurbin/godzilla-sim-issue-tracker#259).
##
## Pointer, touch and controller make the same gesture on the same element;
## `source` is diagnostic only, carried into the intent it makes.

enum Target {
	BOARD, ## anywhere on `seat`'s playmat
	ZONE, ## `seat`'s zone `index` (0-based)
	STRATEGY, ## `seat`'s strategy slot `index`
	SKIP, ## the open ask's Skip: the Skip button, Esc, B (`seat` = the chooser)
	CONFIRM, ## the open ask's Confirm: the Confirm button, the pad's binding (`seat` = the chooser)
	HAND_CARD, ## the card `card_id` in `seat`'s hand (a click, the pad's A)
	CHOICE_OPTION, ## option `index` of the choice panel (`seat` = the chooser; a click, the pad's A)
}

var target: Target
## The seat whose element the gesture is on.
var seat: int = -1
## ZONE: the zone (0-based); STRATEGY: the strategy slot; CHOICE_OPTION:
## the option (0-based); -1 otherwise.
var index: int = -1
## HAND_CARD: the card's per-copy id; "" otherwise.
var card_id: String = ""
var source: StringName = &""


func _init(gesture_target: Target = Target.BOARD, gesture_seat: int = -1, gesture_source: StringName = &"") -> void:
	target = gesture_target
	seat = gesture_seat
	source = gesture_source


static func board(board_seat: int, board_source: StringName) -> BoardGesture:
	return BoardGesture.new(Target.BOARD, board_seat, board_source)


static func zone(zone_seat: int, zone_idx: int, zone_source: StringName) -> BoardGesture:
	var gesture := BoardGesture.new(Target.ZONE, zone_seat, zone_source)
	gesture.index = zone_idx
	return gesture


static func strategy(strategy_seat: int, slot: int, strategy_source: StringName) -> BoardGesture:
	var gesture := BoardGesture.new(Target.STRATEGY, strategy_seat, strategy_source)
	gesture.index = slot
	return gesture


static func skip(skip_seat: int, skip_source: StringName) -> BoardGesture:
	return BoardGesture.new(Target.SKIP, skip_seat, skip_source)


static func confirm(confirm_seat: int, confirm_source: StringName) -> BoardGesture:
	return BoardGesture.new(Target.CONFIRM, confirm_seat, confirm_source)


static func hand_card(hand_seat: int, hand_card_id: String, hand_source: StringName) -> BoardGesture:
	var gesture := BoardGesture.new(Target.HAND_CARD, hand_seat, hand_source)
	gesture.card_id = hand_card_id
	return gesture


static func choice_option(choice_seat: int, option: int, choice_source: StringName) -> BoardGesture:
	var gesture := BoardGesture.new(Target.CHOICE_OPTION, choice_seat, choice_source)
	gesture.index = option
	return gesture


## The zone pressed, or -1 for a gesture on no zone.
func zone_index() -> int:
	return index if target == Target.ZONE else -1


func _to_string() -> String:
	return "BoardGesture(%s seat=%d index=%d card=%s %s)" % [Target.keys()[target], seat, index, card_id, source]
