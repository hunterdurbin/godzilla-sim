class_name PlayStage
extends BoardAsk

## A play stage: a stage of the local player's own main-phase play, as an
## ask (hunterdurbin/godzilla-sim-issue-tracker#260,
## docs/architecture/maintainability-patterns.md § T1). The card pick
## (CardPickStage), the slot pick of a battle card (ZoneSlotStage) or a
## strategy card (StrategySlotStage), and the End Main confirmation
## (EndMainConfirmStage). Unlike an engine prompt, nothing waits on its
## answer: the player backs out of it with Cancel / Esc / B (CANCEL), and
## the action buttons come back (BoardAsks.stage).
##
## The base draws what every play stage shares: the action buttons locked
## when it opens, its prompt row (`_prompt_key`) and Cancel, pressable while
## the policy allows the CANCEL. A stage that hands on to the next one (the
## card pick to its slot pick) keeps the picked card highlighted; any other
## close takes the highlight off. Subclasses draw the rest in `_render_stage`
## and take it off in `_clear_stage`.
##
## Its view says `play_stage`: BoardAsks lets a prompt open over it quietly
## and routes it the staging intents named by no prompt (CANCEL, the card
## pick's PICK_HAND_CARD).

## The seat playing (the turn seat).
var seat: int = -1

var _opened := false
var _handed_on := false


func _init(player_id: int) -> void:
	seat = player_id


func render(ctx: AskContext) -> AskView:
	if not _opened:
		_opened = true
		ctx.disable_actions()
		_open(ctx)
	ctx.show_prompt_row(PromptText.shown(_prompt_key()))
	ctx.show_cancel_button(ctx.allows(BoardIntent.cancel(seat, BoardIntent.PROBE)))
	var view := _render_stage(ctx)
	view.chooser = seat
	view.play_stage = true
	return view


func clear(ctx: AskContext) -> void:
	_clear_stage(ctx)
	ctx.show_prompt_row("")
	ctx.show_cancel_button(false)
	if not _handed_on:
		ctx.clear_card_highlight()


## The stage that follows this one (BoardAsks opens it): the picked card
## stays highlighted.
func hand_on(next: PlayStage) -> PlayStage:
	_handed_on = true
	return next


## The prompt row's text: a `STR_` key.
func _prompt_key() -> String:
	return ""


## One-time setup on the first render, after the action buttons lock.
func _open(_ctx: AskContext) -> void:
	pass


## Draws the stage's picks and returns its view (`chooser` and
## `play_stage` are set by the base).
func _render_stage(_ctx: AskContext) -> AskView:
	return AskView.new()


## Takes the stage's picks off the board.
func _clear_stage(_ctx: AskContext) -> void:
	pass
