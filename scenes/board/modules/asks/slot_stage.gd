class_name SlotStage
extends PlayStage

## A slot pick: the picked card (CardPickStage) waits for the slot of the
## seat's own board to play it into — a zone for a battle card
## (ZoneSlotStage), a strategy slot for a strategy card (StrategySlotStage;
## hunterdurbin/godzilla-sim-issue-tracker#260).
##
## Opening gets the placing seat's hand out of the board's way; each render
## lights the rules' slots (`valid`) the policy lets the card go to
## (`_offers`), and clearing unlights them and expands the hands again. A
## click on a slot of the other kind does nothing while it is open (it opens
## no stack viewer): the view takes zone and strategy slot clicks both.

## The card being played (per-copy id; "" for none).
var card_id: String = ""
## The slots the rules offer (zones, 0-based, or strategy slots).
var valid: Array[int] = []


func _init(player_id: int, played_id: String, valid_slots: Array) -> void:
	super(player_id)
	card_id = played_id
	valid.assign(valid_slots)


func _open(ctx: AskContext) -> void:
	ctx.collapse_hand_for_placement(seat)
	ctx.unlight_hand(seat)


func _render_stage(ctx: AskContext) -> AskView:
	var offered: Array[int] = []
	for slot in valid:
		if _offers(ctx, slot):
			offered.append(slot)
	_light(ctx, offered)
	var view := AskView.new()
	view.kind = _kind()
	view.board_pid = seat
	view.offered = offered
	view.takes_zone_slots = true
	view.takes_strategy_slots = true
	return view


func _clear_stage(ctx: AskContext) -> void:
	var none: Array[int] = []
	_light(ctx, none)
	ctx.restore_hands()


## The stage's kind (AskView.kind).
func _kind() -> StringName:
	return &""


## Whether the policy lets the card go to `slot`.
func _offers(_ctx: AskContext, _slot: int) -> bool:
	return false


## Lights `slots` on the seat's board ([] unlights).
func _light(_ctx: AskContext, _slots: Array[int]) -> void:
	pass
