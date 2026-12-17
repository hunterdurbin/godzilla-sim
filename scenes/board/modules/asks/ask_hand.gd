class_name AskHand
extends RefCounted

## The chooser's own hand an engine prompt's ask picks from (HandCardAsk,
## HandDiscardAsk; hunterdurbin/godzilla-sim-issue-tracker#259): turned face
## up when the ask first renders, and on clear taken out of selection mode
## and put back face up or down as the turn shows it. A BoardAsk holds one
## and calls `reveal` from its own render and `release` from its own clear;
## which cards it lights and how it marks picks stay its own.

## The seat whose hand it is.
var seat: int = -1

var _revealed := false


func _init(chooser: int) -> void:
	seat = chooser


## Turns the hand face up, on the first call only. True on that call: the
## ask's one-time setup on opening.
func reveal(ctx: AskContext) -> bool:
	if _revealed:
		return false
	_revealed = true
	ctx.reveal_hand(seat)
	return true


## Takes the hand out of selection mode and puts every hand back face up or
## down as the turn shows it.
func release(ctx: AskContext) -> void:
	ctx.unlight_hand(seat)
	ctx.restore_hand_visibility()
