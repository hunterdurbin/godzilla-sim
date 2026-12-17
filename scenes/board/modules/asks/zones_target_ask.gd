class_name ZonesTargetAsk
extends BoardAsk

## The multi-zone target prompt (PlayerInput.select_zones: batch destroys
## and the like): the player picks up to `count` zones on one board, then
## Confirm answers with the picks. A BoardAsk of kind `zones_target`
## (hunterdurbin/godzilla-sim-issue-tracker#259).
##
## A press (a click, the pad's A) on a zone the rules offer toggles its pick
## (TOGGLE_PICK, staged here); the ask stays open and redraws (`stage`
## returns self). A press that would pass the count, or that the
## ZoneSelectConstraints refuse (a rank budget, lowest-first order), is
## ignored: unpick one first. Unpicking under lowest-first also unpicks the
## picks that depended on it (`ZoneSelectConstraints.prune`).
##
## Confirm (a CONFIRM gesture: the Confirm button, the pad's End Main /
## Confirm binding) answers with the picks (ANSWER `zones_target`, value =
## the zones in pick order) once there are exactly `count`, or any number for
## an "up to" prompt; below that it is not the ask's. Mandatory: Esc / B do
## nothing, and an "up to" prompt is declined by confirming no picks.

const KIND := &"zones_target"

## The seat choosing.
var chooser: int = -1
## Whose board the zones are on.
var board_pid: int = -1
## The zones (0-based) the rules offer.
var valid: Array[int] = []
## Picks required (exact) or allowed at most (`up_to`).
var count: int = 0
## "Up to": Confirm answers with any number of picks (none declines).
var up_to: bool = false

## The zones picked so far, in pick order.
var _picked: Array[int] = []
var _prompt: String = ""
var _source_id: String = ""
## ZoneSelectConstraints (rank budget, lowest-first); {} for none.
var _constraints: Dictionary = {}
var _previewed := false


func _init(player_id: int, target_player_id: int, valid_zones: Array, pick_count: int,
		pick_up_to: bool, prompt: String, source_id: String = "", constraints: Dictionary = {}) -> void:
	chooser = player_id
	board_pid = target_player_id
	valid.assign(valid_zones)
	count = pick_count
	up_to = pick_up_to
	_prompt = prompt
	_source_id = source_id
	_constraints = constraints


func render(ctx: AskContext) -> AskView:
	ctx.disable_actions()
	ctx.show_prompt_row(ctx.translate(_prompt) + "\n" + _status())
	if not _previewed:
		_previewed = true
		ctx.show_previews(_source_id, "")
	var offered: Array[int] = []
	for zone in valid:
		if ctx.allows(_toggle(zone, BoardIntent.PROBE)):
			offered.append(zone)
	ctx.light_zone_slots(board_pid, offered)
	# Lowest-first prompts glow only the zones pickable right now; others
	# keep every offered zone lit.
	if ZoneSelectConstraints.has_lowest_first(_constraints):
		var pickable: Array[int] = []
		if _picked.size() < count:
			for zone in offered:
				if zone not in _picked and ZoneSelectConstraints.can_add(_constraints, _picked, zone):
					pickable.append(zone)
		ctx.light_zones(board_pid, pickable)
	for zone in valid:
		ctx.show_picked(board_pid, zone, zone in _picked)
	ctx.show_confirm_button(_count_met() and ctx.allows(_answer(BoardIntent.PROBE)))
	var view := AskView.new()
	view.kind = KIND
	view.chooser = chooser
	view.board_pid = board_pid
	view.offered = offered
	view.picked = _picked.duplicate()
	view.count = count
	view.up_to = up_to
	view.mandatory = true
	return view


## A press on a zone the rules offer on the target board toggles its pick;
## Confirm answers once the count is met.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target == BoardGesture.Target.CONFIRM:
		return _answer(gesture.source) if _count_met() else null
	if gesture.seat != board_pid or gesture.zone_index() not in valid:
		return null
	return _toggle(gesture.index, gesture.source)


func stage(intent: BoardIntent, _ctx: AskContext) -> BoardAsk:
	match intent.kind:
		BoardIntent.Kind.TOGGLE_PICK:
			_toggle_pick(intent.zone)
			return self
		BoardIntent.Kind.ANSWER:
			return null
	return self


func clear(ctx: AskContext) -> void:
	for zone in valid:
		ctx.show_picked(board_pid, zone, false)
	ctx.light_zone_slots(board_pid, [] as Array[int])
	ctx.show_confirm_button(false)
	ctx.show_prompt_row("")
	ctx.clear_previews()


func _toggle_pick(zone: int) -> void:
	if zone in _picked:
		_picked.erase(zone)
		var kept: Array = ZoneSelectConstraints.prune(_constraints, _picked)
		_picked.assign(kept)
	elif _picked.size() < count and ZoneSelectConstraints.can_add(_constraints, _picked, zone):
		_picked.append(zone)


func _count_met() -> bool:
	return up_to or _picked.size() == count


## "Selected (N/MAX)", or the rank total against a budget.
func _status() -> String:
	if ZoneSelectConstraints.has_budget(_constraints):
		return tr("STR_GB_RANK_TOTAL_FMT") \
			.replace("{N}", str(ZoneSelectConstraints.total(_constraints, _picked))) \
			.replace("{MAX}", str(ZoneSelectConstraints.budget(_constraints)))
	return tr("STR_GB_SELECTED_FMT") \
		.replace("{N}", str(_picked.size())) \
		.replace("{MAX}", str(count))


func _toggle(zone: int, source: StringName) -> BoardIntent:
	return BoardIntent.toggle_zone_pick(chooser, KIND, board_pid, zone, source)


## The answer naming the picks.
func _answer(source: StringName) -> BoardIntent:
	var intent := BoardIntent.answer(chooser, KIND, source)
	intent.board_pid = board_pid
	intent.value = _picked.duplicate()
	return intent
