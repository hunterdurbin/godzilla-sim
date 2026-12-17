class_name StrategyTargetAsk
extends BoardAsk

## The strategy target prompt (PlayerInput.select_strategy): the
## player picks a strategy slot on one board. A BoardAsk of kind
## `strategy_target` (hunterdurbin/godzilla-sim-issue-tracker#259).
##
## A click (or the pad's A) on a slot the rules offer is its pick
## (PICK_STRATEGY, staged here), which answers at once (ANSWER
## `strategy_target`): the pair BoardIntentTraceTest pins. Slots the policy
## refuses stay unlit; a pick on one is refused (signalled) and the ask stays
## open. Not mandatory, not skippable: Esc / B fall through to the next rung.

const KIND := &"strategy_target"

## The seat choosing.
var chooser: int = -1
## Whose board the slots are on.
var board_pid: int = -1
## The slots the rules offer.
var valid: Array[int] = []

var _prompt: String = ""
var _source_id: String = ""
var _previewed := false


func _init(player_id: int, target_player_id: int, valid_indices: Array, prompt: String,
		source_id: String = "") -> void:
	chooser = player_id
	board_pid = target_player_id
	valid.assign(valid_indices)
	_prompt = prompt
	_source_id = source_id


func render(ctx: AskContext) -> AskView:
	ctx.disable_actions()
	ctx.show_prompt_row(ctx.translate(_prompt))
	if not _previewed:
		_previewed = true
		ctx.show_previews(_source_id, "")
	var offered: Array[int] = []
	for idx in valid:
		if ctx.allows(_pick(idx, BoardIntent.PROBE)) and ctx.allows(_answer(idx, BoardIntent.PROBE)):
			offered.append(idx)
	ctx.light_strategy_slots(board_pid, offered)
	var view := AskView.new()
	view.kind = KIND
	view.chooser = chooser
	view.board_pid = board_pid
	view.offered = offered
	return view


## A press on a slot the rules offer on the target board is its pick.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target != BoardGesture.Target.STRATEGY or gesture.seat != board_pid \
			or gesture.index not in valid:
		return null
	return _pick(gesture.index, gesture.source)


func stage(intent: BoardIntent, ctx: AskContext) -> BoardAsk:
	match intent.kind:
		BoardIntent.Kind.PICK_STRATEGY:
			ctx.answer(_answer(intent.strategy_idx, intent.source))
			return self
		BoardIntent.Kind.ANSWER:
			return null
	return self


func clear(ctx: AskContext) -> void:
	ctx.light_strategy_slots(board_pid, [] as Array[int])
	ctx.show_prompt_row("")
	ctx.clear_previews()


func _pick(idx: int, source: StringName) -> BoardIntent:
	return BoardIntent.pick_strategy(chooser, board_pid, idx, KIND, source)


func _answer(idx: int, source: StringName) -> BoardIntent:
	var intent := BoardIntent.answer(chooser, KIND, source)
	intent.board_pid = board_pid
	intent.strategy_idx = idx
	return intent
