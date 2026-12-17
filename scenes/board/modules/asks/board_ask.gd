class_name BoardAsk
extends RefCounted

## One kind of ask: what the board is waiting for the local player to answer
## before it goes on (hunterdurbin/godzilla-sim-issue-tracker#259). The seam
## behind BoardAsks: one adapter per prompt kind. BoardAsks holds at most one
## open; an ask reaches the board only through the AskContext it is handed.
##
## Lifecycle: BoardAsks `open`s it and `render`s it (again on every offer
## change); gestures become intents through `intent_for`; an accepted intent
## is `stage`d, which says what comes next; `clear` takes its drawing off
## the board when it closes.


## Draws the ask (lights what the policy allows: probe with `ctx.allows`)
## and returns what it offers. Called on open and on every offer change.
func render(_ctx: AskContext) -> AskView:
	return AskView.new()


## The intent `gesture` makes for this ask, or null when the gesture is not
## this ask's. A query: draws and changes nothing.
func intent_for(_gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	return null


## Runs an intent of this ask that the policy accepted (for an answer,
## right before it is sent). Returns self while the ask stays open, null
## once it is answered, or the ask that follows. A pick that answers at
## once does so through `ctx.answer`, which stages this ask again with the
## answer (closing it) before the answer runs; what the outer call returns
## is then ignored.
func stage(_intent: BoardIntent, _ctx: AskContext) -> BoardAsk:
	return null


## Takes the ask's drawing off the board.
func clear(_ctx: AskContext) -> void:
	pass


## The pointer or controller cursor rests on `gesture`'s element (null: on
## none of the board's): hover feedback only, never an answer.
func point(_gesture: BoardGesture, _ctx: AskContext) -> void:
	pass


## What this ask, once answered, hands on to the ask that follows (the
## opponent choice's picked card, for the zone prompt): null for nothing.
## BoardAsks holds it (`take_handed`).
func handoff() -> Variant:
	return null
