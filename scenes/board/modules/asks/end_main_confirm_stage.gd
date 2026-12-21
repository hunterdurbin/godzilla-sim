class_name EndMainConfirmStage
extends PlayStage

## The End Main confirmation: End Main pressed while the player's
## `confirm_main_phase_pass` setting is on (BEGIN_END_MAIN) asks before the
## main phase passes. A PlayStage of kind `confirm`
## (hunterdurbin/godzilla-sim-issue-tracker#260).
##
## Confirm (the button, the pad's A on it or the End Main / Confirm
## binding) is a CONFIRM gesture whose intent is the END_MAIN; Cancel, Esc
## and B back out (CANCEL). Each is pressable while the policy allows it.
## The controller cursor is jailed on Confirm and Cancel (GamepadBoardNav's
## `confirm` mode), so Confirm's glyph advertises A
## (SelectionController.announce_prompt).

const KIND := &"confirm"


func _prompt_key() -> String:
	return "STR_GB_END_MAIN_QUESTION"


func _render_stage(ctx: AskContext) -> AskView:
	ctx.show_confirm_button(ctx.allows(BoardIntent.end_main(seat, BoardIntent.PROBE)))
	var view := AskView.new()
	view.kind = KIND
	return view


## Confirm is the END_MAIN.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target != BoardGesture.Target.CONFIRM:
		return null
	return BoardIntent.end_main(seat, gesture.source)


func stage(intent: BoardIntent, _ctx: AskContext) -> BoardAsk:
	return null if intent.kind == BoardIntent.Kind.END_MAIN else self


func _clear_stage(ctx: AskContext) -> void:
	ctx.show_confirm_button(false)

