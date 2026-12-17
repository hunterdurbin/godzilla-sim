class_name AskPrompt
extends RefCounted

## The prompt chrome an engine prompt's ask draws around its picks
## (hunterdurbin/godzilla-sim-issue-tracker#259): the action buttons locked,
## the prompt row with the engine's text (and a status line, when the ask
## has one), and the mini previews of the effect's source card and the card
## being placed above it, shown once when the ask opens. A BoardAsk holds
## one and calls `render` from its own render and `clear` from its own clear;
## what the ask lights (zones, slots, hand cards) and its buttons stay its
## own.

var _text: String = ""
var _source_id: String = ""
## Base id of the card being placed ("" for none).
var _placed_id: String = ""
var _previewed := false


func _init(prompt_text: String, source_id: String = "", placed_id: String = "") -> void:
	_text = prompt_text
	_source_id = source_id
	_placed_id = placed_id


## Locks the action buttons and shows the prompt row (`status` on a second
## line, when given); the previews only on the first call.
func render(ctx: AskContext, status: String = "") -> void:
	ctx.disable_actions()
	var row := ctx.translate(_text)
	ctx.show_prompt_row(row if status.is_empty() else row + "\n" + status)
	if not _previewed:
		_previewed = true
		ctx.show_previews(_source_id, _placed_id)


## Replaces the prompt's text (shown on the next `render`): an ask whose
## line counts down its picks.
func retext(prompt_text: String) -> void:
	_text = prompt_text


## Hides the prompt row and the previews.
func clear(ctx: AskContext) -> void:
	ctx.show_prompt_row("")
	ctx.clear_previews()
