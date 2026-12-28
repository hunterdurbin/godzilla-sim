class_name ChoiceAsk
extends BoardAsk

## The choice prompt (PlayerInput.choose_option): the player picks one of
## the engine's options, shown as buttons in the choice panel. A BoardAsk of
## kind `choice` (hunterdurbin/godzilla-sim-issue-tracker#259).
##
## Opening shows the panel (AskContext.show_choice_panel: the prompt
## header, a button per option with its card thumb, the hover preview and
## board pulse of the card behind it) and locks the action buttons. A press
## on an option (a click, the pad's A) is a CHOICE_OPTION gesture, answered
## at once (ANSWER `choice`, value = the option's index): the line
## BoardIntentTraceTest pins. Options whose answer the policy refuses are
## disabled (`AskView.offered` holds the others); a press on one still
## asks the policy, which refuses it (signalled) and the ask stays open.
## Closing takes the panel down and brings the action buttons back.
##
## Mandatory (`AskView.mandatory`): no skip, Esc / B do nothing.

const KIND := &"choice"

## The seat choosing.
var chooser: int = -1
## The options' texts, as the engine sent them.
var options: Array[String] = []

var _prompt: String = ""
## Each option's card (base id, "" for a text-only option).
var _card_ids: Array[String] = []
## Each option's board location (card_location_ref dict, {} for none).
var _source_refs: Array = []
## The cards the prompt names (base ids).
var _named_ids: Array[String] = []
var _shown := false


func _init(player_id: int, option_texts: Array, prompt: String, card_ids: Array = [],
		source_refs: Array = [], named_ids: Array = []) -> void:
	chooser = player_id
	options.assign(option_texts)
	_prompt = prompt
	_card_ids.assign(card_ids)
	_source_refs = source_refs.duplicate()
	_named_ids.assign(named_ids)


func render(ctx: AskContext) -> AskView:
	ctx.disable_actions()
	if not _shown:
		_shown = true
		ctx.show_choice_panel(_shown_options(), _shown_prompt(), _card_ids, _source_refs)
	var offered: Array[int] = []
	for i in range(options.size()):
		if ctx.allows(_answer(i, BoardIntent.PROBE)):
			offered.append(i)
	ctx.offer_choice_options(offered)
	var view := AskView.new()
	view.kind = KIND
	view.chooser = chooser
	view.options = options.duplicate()
	view.offered = offered
	view.mandatory = true
	view.fixed_stops = true
	view.collapses_tracker = true
	return view


## A press on one of the chooser's options is its answer.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target != BoardGesture.Target.CHOICE_OPTION or gesture.seat != chooser \
			or gesture.index < 0 or gesture.index >= options.size():
		return null
	return _answer(gesture.index, gesture.source)


func stage(intent: BoardIntent, _ctx: AskContext) -> BoardAsk:
	return null if intent.kind == BoardIntent.Kind.ANSWER else self


func clear(ctx: AskContext) -> void:
	ctx.hide_choice_panel()


## The prompt as shown, in this player's language.
func _shown_prompt() -> String:
	var shown := PromptText.shown(_prompt)
	for card_id in _named_ids:
		shown = CardNames.in_text(shown, card_id)
	return shown


## The options as shown, in this player's language.
func _shown_options() -> Array[String]:
	var shown: Array[String] = []
	for i in range(options.size()):
		shown.append(CardNames.in_label(PromptText.shown(options[i]), _card_ids[i] if i < _card_ids.size() else ""))
	return shown


func _answer(option: int, source: StringName) -> BoardIntent:
	var intent := BoardIntent.answer(chooser, KIND, source)
	intent.value = option
	return intent
