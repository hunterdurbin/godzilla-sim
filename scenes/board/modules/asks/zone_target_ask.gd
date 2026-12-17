class_name ZoneTargetAsk
extends BoardAsk

## The zone target prompt (PlayerInput.select_zone): the player picks a zone
## on one board, or skips when the prompt allows it. A BoardAsk of kind
## `zone_target` (hunterdurbin/godzilla-sim-issue-tracker#259).
##
## A press (a click, the pad's A) on a zone the rules offer is its pick
## (PICK_ZONE, staged here), which answers at once (ANSWER `zone_target`):
## the pair BoardIntentTraceTest pins. Zones the policy refuses stay unlit;
## a pick on one is refused (signalled) and the ask stays open.
##
## Skippable when the prompt allows it (`AskView.can_skip`): Skip (the
## Confirm button, shown as Skip and enabled while the policy allows the
## skip), Esc and B make a SKIP gesture, answered with zone -1. Not
## mandatory: with no skip, Esc / B fall through to the next rung.
##
## The card the opponent choice handed on (OpponentChoiceAsk.pre_pick_zone)
## is pressed by GameBoard right after it opens this ask.

const KIND := &"zone_target"

## The seat choosing.
var chooser: int = -1
## Whose board the zones are on.
var board_pid: int = -1
## The zones (0-based) the rules offer.
var valid: Array[int] = []
## The prompt may be skipped (answered with zone -1).
var allow_skip: bool = false

var _prompt: String = ""
## Base id of the card being placed ("" for a zone-only prompt: destroy).
var _card_id: String = ""
var _source_id: String = ""
var _previewed := false


func _init(player_id: int, target_player_id: int, valid_zones: Array, prompt: String,
		skippable: bool = false, card_id: String = "", source_id: String = "") -> void:
	chooser = player_id
	board_pid = target_player_id
	valid.assign(valid_zones)
	_prompt = prompt
	allow_skip = skippable
	_card_id = card_id
	_source_id = source_id


func render(ctx: AskContext) -> AskView:
	ctx.disable_actions()
	ctx.show_prompt_row(ctx.translate(_prompt))
	if not _previewed:
		_previewed = true
		ctx.show_previews(_source_id, _card_id)
	var offered: Array[int] = []
	for zone in valid:
		if ctx.allows(_pick(zone, BoardIntent.PROBE)) and ctx.allows(_answer(zone, BoardIntent.PROBE)):
			offered.append(zone)
	ctx.light_zone_slots(board_pid, offered)
	ctx.show_skip_button(allow_skip, allow_skip and ctx.allows(_answer(-1, BoardIntent.PROBE)))
	var view := AskView.new()
	view.kind = KIND
	view.chooser = chooser
	view.board_pid = board_pid
	view.offered = offered
	view.can_skip = allow_skip
	return view


## A press on a zone the rules offer on the target board is its pick; a
## SKIP gesture is the skip, when the prompt allows one.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target == BoardGesture.Target.SKIP:
		return _answer(-1, gesture.source) if allow_skip else null
	if gesture.seat != board_pid or gesture.zone_index() not in valid:
		return null
	return _pick(gesture.index, gesture.source)


func stage(intent: BoardIntent, ctx: AskContext) -> BoardAsk:
	match intent.kind:
		BoardIntent.Kind.PICK_ZONE:
			ctx.answer(_answer(intent.zone, intent.source))
			return self
		BoardIntent.Kind.ANSWER:
			return null
	return self


func clear(ctx: AskContext) -> void:
	ctx.light_zone_slots(board_pid, [] as Array[int])
	ctx.show_skip_button(false, false)
	ctx.show_prompt_row("")
	ctx.clear_previews()


func _pick(zone: int, source: StringName) -> BoardIntent:
	return BoardIntent.pick_zone(chooser, board_pid, zone, KIND, source)


## The answer naming `zone` (-1: the skip).
func _answer(zone: int, source: StringName) -> BoardIntent:
	var intent := BoardIntent.answer(chooser, KIND, source)
	intent.board_pid = board_pid
	intent.zone = zone
	return intent
