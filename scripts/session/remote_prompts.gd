class_name RemotePrompts
extends RefCounted

## The host's one open remote prompt (GLOSSARY: Remote prompt;
## hunterdurbin/godzilla-sim-issue-tracker#360 rows 3-8): an engine choice,
## the action context or the advance confirmation a remote seat must answer.
## Owned by MultiplayerSync (`prompts`), which has the RPCs, the seat map, the
## resync and the match reset.
##
## Callers name a kind and its facts; how each is written on the wire and read
## back on the client, in which order, which RPC carries it and which answers
## are legal is that kind's one private definition (`_define`;
## hunterdurbin/godzilla-sim-issue-tracker#364). An opened prompt is remembered
## as it was sent, so a resend repeats it exactly; one opened while its player
## is away is sent when they resync. It stays open until a legal `answer`,
## `clear` or the next one opens: a refused answer changes nothing.
##
## Each opened prompt has a number of its own, sent just ahead of it both
## times. The client knows a prompt sent again by it, never by what it asks (two
## discards in a row can ask for the same), and leaves the one its board still
## shows as its player has it (hunterdurbin/godzilla-sim-issue-tracker#412).
## Nor does it show one it has answered since it last connected: that answer
## reaches the host. Refused there, the prompt gets a new number, so the next
## time it is sent it is shown.
##
## Not here, since the host waits on no remote seat for them: reveals,
## highlights, the effect stack. The first-player choice is MatchHost's.

## How a fact is written on the wire (`_encode`) and what the client reads
## back (`_decode`).
enum _Wire {
	AS_IS, ## a string, number or bool
	INTS, ## a JSON array -> Array[int]
	STRINGS, ## a JSON array -> Array[String]
	CARD_IDS, ## cards, as a JSON array of their instance ids -> display cards
	SOURCE_REFS, ## card locations, {} for none, as a JSON array -> Array[Dictionary]
	PLAYABLE, ## the playable card data, a JSON object -> Dictionary
	CONSTRAINTS, ## a ZoneSelectConstraints dictionary, as its JSON
}

## The parameters of an action, each an index.
const _ACTION_PARAMS: Array[String] = ["hand_index", "zone_index", "strategy_index"]
## No list a player picks from is longer.
const _MAX_INDEX := 9999


## One prompt kind.
class _Kind extends RefCounted:
	var rpc_method: Callable ## carries the prompt
	var facts: Dictionary ## fact name -> _Wire, in the RPC's argument order (and ClientBoard's)
	## (args: Array of the answer RPC) -> the arguments its taker gets after
	## the seat (Array) when the answer is legal, else why not (String).
	var judge: Callable
	var has_banner: bool ## the ability banner goes out first
	var display: Callable ## client: (decoded facts: Array) -> void
	var take: Callable ## host: (from_seat: int, judged: Array) -> void


var _sync: MultiplayerSync
var _kinds: Dictionary[StringName, _Kind] = {}

# The open prompt; `_open_kind` is empty while there is none.
var _open_kind: StringName = &""
var _open_seat: int = -1
var _open_facts: Dictionary = {} # what was asked, the host's own copy: what an answer is judged by
var _open_args: Array = [] # the RPC's arguments, as sent
var _open_ability: Dictionary = {} # the banner's {card_id, label}, {} for none
# The last opened prompt's number, from 1. `clear` leaves it: a rematch goes on
# counting, since the client's board stays.
var _open_number: int = 0

# Client: the number of the prompt about to arrive, and of the last that did;
# 0 for none.
var _arriving_number: int = 0
var _received_number: int = 0
# Client: the last prompt received has been answered on this connection.
var _answered: bool = false


func _init(sync: MultiplayerSync) -> void:
	_sync = sync
	_define(&"action_context", sync._rpc_receive_action_context, {
		&"valid_actions": _Wire.INTS, &"playable": _Wire.PLAYABLE}, _judge_action)
	_kinds[&"action_context"].display = _display_action_context
	_kinds[&"action_context"].take = _take_action
	_define(&"confirmation", sync._rpc_confirmation_requested, {
		&"prompt": _Wire.AS_IS, &"setting": _Wire.AS_IS}, _judge_confirmation)
	# The galleries: the ability banner heads their overlay.
	_define(&"deck_search", sync._rpc_deck_search_requested, {
		&"matching": _Wire.CARD_IDS, &"all_cards": _Wire.CARD_IDS, &"prompt": _Wire.AS_IS,
		&"allow_skip": _Wire.AS_IS}, _judge_deck_search, true)
	_define(&"deck_arrange", sync._rpc_deck_arrange_requested, {
		&"cards": _Wire.CARD_IDS, &"prompt": _Wire.AS_IS}, _judge_deck_arrange, true)
	_define(&"card_select", sync._rpc_card_select_requested, {
		&"matching": _Wire.CARD_IDS, &"all_cards": _Wire.CARD_IDS, &"prompt": _Wire.AS_IS,
		&"min_count": _Wire.AS_IS, &"max_count": _Wire.AS_IS}, _judge_card_select, true)
	_define(&"monster_rankup", sync._rpc_monster_rankup_requested, {
		&"monsters": _Wire.CARD_IDS, &"valid_indices": _Wire.INTS, &"prompt": _Wire.AS_IS}, _judge_index, true)
	# The board asks: each names its source card instead.
	_define(&"choice", sync._rpc_choice_requested, {
		&"options": _Wire.STRINGS, &"prompt": _Wire.AS_IS,
		&"card_ids": _Wire.STRINGS, &"source_refs": _Wire.SOURCE_REFS,
		&"named_ids": _Wire.STRINGS}, _judge_choice)
	_define(&"hand_discard", sync._rpc_hand_discard_requested, {
		&"count": _Wire.AS_IS, &"source_id": _Wire.AS_IS}, _judge_hand_discard)
	_define(&"hand_card_selection", sync._rpc_hand_card_selection_requested, {
		&"valid_indices": _Wire.INTS, &"prompt": _Wire.AS_IS,
		&"allow_skip": _Wire.AS_IS, &"source_id": _Wire.AS_IS}, _judge_index)
	_define(&"zone_target", sync._rpc_zone_target_requested, {
		&"target_player_id": _Wire.AS_IS, &"valid_zones": _Wire.INTS, &"prompt": _Wire.AS_IS,
		&"allow_skip": _Wire.AS_IS, &"card_id": _Wire.AS_IS, &"source_id": _Wire.AS_IS}, _judge_index)
	_define(&"zones_target", sync._rpc_zones_target_requested, {
		&"target_player_id": _Wire.AS_IS, &"valid_zones": _Wire.INTS, &"count": _Wire.AS_IS,
		&"up_to": _Wire.AS_IS, &"prompt": _Wire.AS_IS, &"source_id": _Wire.AS_IS,
		&"constraints": _Wire.CONSTRAINTS}, _judge_zones_target)
	_define(&"strategy_target", sync._rpc_strategy_target_requested, {
		&"target_player_id": _Wire.AS_IS, &"valid_indices": _Wire.INTS,
		&"prompt": _Wire.AS_IS, &"source_id": _Wire.AS_IS}, _judge_index)


# --- Host: the open prompt ---

## Ask `for_seat` a prompt of `prompt_kind` and remember it, in place of the one open
## before. `facts` holds every fact of the kind's definition by name, as the
## engine has it. `ability` is the resolving ability's banner ({card_id,
## label}), sent just ahead of a kind that shows it. Sent to the seat's
## client; with none connected it waits for the resync. The caller flushes the
## state broadcast first.
func open(prompt_kind: StringName, for_seat: int, facts: Dictionary, ability: Dictionary = {}) -> void:
	var definition: _Kind = _kinds.get(prompt_kind)
	if definition == null:
		push_error("[RemotePrompts] Unknown prompt kind '%s'" % prompt_kind)
		return
	if facts.size() != definition.facts.size() or not facts.has_all(definition.facts.keys()):
		push_error("[RemotePrompts] '%s' takes %s, got %s" % [prompt_kind, definition.facts.keys(), facts.keys()])
		return
	_open_kind = prompt_kind
	_open_seat = for_seat
	_open_facts = facts.duplicate(true)
	_open_args = _encode(definition, facts)
	_open_ability = ability
	_open_number += 1
	_send(func(rpc_method: Callable, args: Array) -> void: _sync.send_to_seat(for_seat, rpc_method, args))


## Send the open prompt again to the client `peer_id` alone, as it first went
## out. Nothing when none is open or it is another seat's.
func resend(peer_id: int) -> void:
	if not is_open() or peer_id <= 0 or int(_sync.net.peer_player_map.get(peer_id, -1)) != _open_seat:
		return
	_send(func(rpc_method: Callable, args: Array) -> void: _sync.send_to_peer(peer_id, rpc_method, args))


## `from_seat`'s answer to a prompt of `prompt_kind`: `args`, its RPC's
## arguments as they arrived. The engine gets it, and the prompt closes, only
## when that prompt is open for that seat and the kind's rule finds the answer
## legal. Otherwise it is refused with a warning, whatever it holds: the open
## prompt stays and the engine keeps waiting. A malformed answer is never a
## skip.
func answer(prompt_kind: StringName, from_seat: int, args: Array) -> void:
	if _open_kind != prompt_kind:
		push_warning("[Sync] Rejected %s answer: no matching pending prompt" % prompt_kind)
		return
	if from_seat != _open_seat:
		push_warning("[Sync] Rejected %s answer: sender %d doesn't own the prompt" % [
				prompt_kind, _sync._remote_sender_id()])
		return
	var definition := _kinds[prompt_kind]
	var judged: Variant = definition.judge.call(args)
	if judged is String:
		push_warning("[Sync] Rejected %s" % judged)
		_open_number += 1 # the client is done with the old one (see above)
		return
	# Before the engine takes it: that can open the next prompt before it returns.
	clear()
	definition.take.call(from_seat, judged)


## No prompt is open: it was answered, or its match ended or was reset.
func clear() -> void:
	_open_kind = &""
	_open_seat = -1
	_open_facts = {}
	_open_args = []
	_open_ability = {}


func is_open() -> bool:
	return _open_kind != &""


## The open prompt's kind; empty when none is open.
func kind() -> StringName:
	return _open_kind


## The seat the open prompt waits for; -1 when none is open.
func seat() -> int:
	return _open_seat


## The open prompt for a log line.
func describe() -> String:
	return "%s for seat %d %s" % [_open_kind, _open_seat, _open_args] if is_open() else "none"


# --- Client ---

## This client sent the host the answer to the prompt it received last
## (RemoteMatchCommands).
func answer_sent() -> void:
	_answered = true


## This client is back on a new connection: an answer sent on the old one may
## be lost, so its prompt, sent again, is shown.
func forget_answer() -> void:
	_answered = false


## The next prompt to arrive is the host's number `number`.
func expect(number: int) -> void:
	_arriving_number = number


## Show this client's player the prompt of `prompt_kind` the host sent:
## `args`, its RPC's arguments, read back into typed facts and handed to the
## ClientBoard port. One of the wrong shape is dropped with a warning. One
## received before is not shown again while the board keeps it open, nor when
## its answer is on its way; when that was lost with the link, it is.
func receive(prompt_kind: StringName, args: Array) -> void:
	var sent_again := _arriving_number > 0 and _arriving_number == _received_number
	_received_number = _arriving_number
	_arriving_number = 0
	if sent_again and (_answered or _sync.client_board.keeps_prompt(prompt_kind)):
		return
	_answered = false
	var definition := _kinds[prompt_kind]
	var values: Array = []
	for fact: StringName in definition.facts:
		var value: Variant = _decode(definition.facts[fact], args[values.size()])
		if value == null:
			push_warning("[Sync] Dropped a malformed %s prompt: %s" % [prompt_kind, fact])
			return
		values.append(value)
	definition.display.call(values)


# --- The definitions ---

## By default a prompt is shown by the ClientBoard's `show_<kind>` and its
## answer taken by the engine's `resolve_<kind>`.
func _define(prompt_kind: StringName, rpc_method: Callable, facts: Dictionary, judge: Callable, has_banner: bool = false) -> void:
	var definition := _Kind.new()
	definition.rpc_method = rpc_method
	definition.facts = facts
	definition.judge = judge
	definition.has_banner = has_banner
	definition.display = _display_on_board.bind(prompt_kind)
	definition.take = _take_choice.bind(prompt_kind)
	_kinds[prompt_kind] = definition


func _display_on_board(values: Array, prompt_kind: StringName) -> void:
	_sync.client_board.callv("show_%s" % prompt_kind, values)


func _display_action_context(values: Array) -> void:
	var actions: Array[int] = values[0]
	var playable: Dictionary = values[1]
	playable["valid_actions"] = actions.duplicate()
	if _sync._session != null:
		_sync._session.client_match.receive_playable(playable)
	_sync.client_board.receive_action_context(actions, playable)


func _take_choice(from_seat: int, judged: Array, prompt_kind: StringName) -> void:
	_sync._session.player_input.callv("resolve_%s" % prompt_kind, [from_seat] + judged)


func _take_action(_from_seat: int, judged: Array) -> void:
	_sync._session.turn_manager.submit_action(judged[0], judged[1])


# --- Legal answers (_Kind.judge) ---

## A game action, taken only while the engine awaits one: a resync can offer
## the actions while it still resolves the last (MultiplayerSync.resync_client).
## One that isn't valid now is refused, so an honest client whose board is
## behind can still answer.
func _judge_action(args: Array) -> Variant:
	var action: int = args[0]
	var params_json: String = args[1]
	var tm: TurnManager = _sync._session.turn_manager
	if tm.flow_state != TurnManager.FlowState.AWAITING_ACTION:
		return "action %d: the engine awaits none" % action
	var params: Dictionary = {}
	if not params_json.is_empty():
		var parsed: Variant = _parse(params_json)
		if not parsed is Dictionary:
			return "action %d: its params aren't a JSON object" % action
		for param in _ACTION_PARAMS:
			if parsed.has(param):
				var index := _index(parsed[param])
				if index < 0:
					return "action %d: its %s is no index" % [action, param]
				params[param] = index
	if not tm.rules_engine.validate_action(tm.game_state, action as CardEnums.ActionType, params):
		return "invalid action %d from player %d (params=%s)" % [action, _open_seat, params_json.left(200)]
	return [action, params]


## It says only that the player goes on.
func _judge_confirmation(_args: Array) -> Variant:
	return []


## One of the offered cards, by its id; {} = skip, only when offered.
func _judge_deck_search(args: Array) -> Variant:
	var parsed: Variant = _parse(args[0])
	if not parsed is Dictionary:
		return "deck_search: not a JSON object"
	if parsed.is_empty():
		if not _open_facts[&"allow_skip"]:
			return "deck_search skip: skipping not allowed"
		return [{}]
	var id: Variant = parsed.get("id")
	if not id is String or _take_offered(&"matching", [id]).is_empty():
		return "deck_search: card not offered"
	return [{"id": id}]


## The ids of exactly the offered cards, split into kept (top first) and
## discarded.
func _judge_deck_arrange(args: Array) -> Variant:
	var keep: Variant = _parse(args[0])
	var discard: Variant = _parse(args[1])
	if not _is_id_list(keep) or not _is_id_list(discard):
		return "deck_arrange: not two lists of ids"
	var returned: Array = keep + discard
	if returned.size() != _open_facts[&"cards"].size() or _take_offered(&"cards", returned).size() != returned.size():
		return "deck_arrange: returned cards don't match offered set"
	return [_as_picks(keep), _as_picks(discard)]


## The ids of min_count to max_count offered cards, within the resolving
## card's own limits (PickLimits); [] = skip, always allowed.
func _judge_card_select(args: Array) -> Variant:
	var ids: Variant = _parse(args[0])
	if not _is_id_list(ids):
		return "card_select: not a list of ids"
	if ids.is_empty():
		return [_as_picks([])]
	if ids.size() < _open_facts[&"min_count"] or ids.size() > _open_facts[&"max_count"]:
		return "card_select: count out of range"
	var cards := _take_offered(&"matching", ids)
	if cards.size() != ids.size():
		return "card_select: card not offered"
	if not PickLimits.is_valid(PickLimits.of(_open_ability.get("card_id", "")), cards):
		return "card_select: more cards than %s allows" % _open_ability["card_id"]
	return [_as_picks(ids)]


func _judge_choice(args: Array) -> Variant:
	var index: int = args[0]
	if index < 0 or index >= _open_facts[&"options"].size():
		return "choice: index %d out of range" % index
	return [index]


## One of the offered zones or indices; -1 = skip, only where the prompt has
## one. A strategy target and a rank-up have none: the countered player
## "chooses a monster card" (5.15.1.2) and is asked only while one can be
## chosen.
func _judge_index(args: Array) -> Variant:
	var index: int = args[0]
	if index == -1:
		if not _open_facts.get(&"allow_skip", false):
			return "%s skip: skipping not allowed" % _open_kind
		return [index]
	var offered: Array = _open_facts[&"valid_zones" if _open_facts.has(&"valid_zones") else &"valid_indices"]
	if not offered.has(index):
		return "%s: %d not offered" % [_open_kind, index]
	return [index]


## Distinct cards of the hand, exactly as many as asked (all of a smaller hand).
func _judge_hand_discard(args: Array) -> Variant:
	var hand_size: int = _sync._session.turn_manager.game_state.players[_open_seat].hand.size()
	var picked: Variant = _distinct_indices(args[0], hand_size)
	if picked == null:
		return "hand_discard: not a list of up to %d distinct indices" % hand_size
	for index: int in picked:
		if index >= hand_size:
			return "hand_discard: bad index %d" % index
	if picked.size() != mini(_open_facts[&"count"], hand_size):
		return "hand_discard: wrong count %d (requested %d, hand %d)" % [picked.size(), _open_facts[&"count"], hand_size]
	return [picked]


## Distinct offered zones: up to `count` of them (none = declined), or exactly
## `count`, within the selection's rules (ZoneSelectConstraints).
func _judge_zones_target(args: Array) -> Variant:
	var offered: Array = _open_facts[&"valid_zones"]
	var picked: Variant = _distinct_indices(args[0], offered.size())
	if picked == null:
		return "zones_target: not a list of up to %d distinct zones" % offered.size()
	for zone: int in picked:
		if not offered.has(zone):
			return "zones_target: bad zone %d" % zone
	var count: int = _open_facts[&"count"]
	if picked.size() > count or (not _open_facts[&"up_to"] and picked.size() != mini(count, offered.size())):
		return "zones_target: wrong count %d (requested %d, offered %d)" % [picked.size(), count, offered.size()]
	var constraints: Dictionary = _open_facts[&"constraints"]
	if not ZoneSelectConstraints.is_valid(constraints, picked):
		return "zones_target: breaks selection rules %s (picked %s)" % [ZoneSelectConstraints.to_json(constraints), picked]
	return [picked]


# --- Reading an answer's JSON: any value may arrive ---

## The value of a JSON text; null when it is none.
static func _parse(text: String) -> Variant:
	var json := JSON.new() # its parse() reports no engine error, parse_string does
	return json.data if json.parse(text) == OK else null


## A JSON value as an index, -1 when it is none: a whole number from 0 up
## (JSON has only floats).
static func _index(value: Variant) -> int:
	if not (value is float or value is int):
		return -1
	# A NaN fails both comparisons.
	if not (value >= 0 and value <= _MAX_INDEX) or value != floorf(value):
		return -1
	return int(value)


## A JSON list of up to `most` indices, none twice, as Array[int]; null when it
## is anything else.
static func _distinct_indices(text: String, most: int) -> Variant:
	var parsed: Variant = _parse(text)
	if not parsed is Array or parsed.size() > most:
		return null
	var indices: Array[int] = []
	for value: Variant in parsed:
		var index := _index(value)
		if index < 0 or indices.has(index):
			return null
		indices.append(index)
	return indices


static func _is_id_list(value: Variant) -> bool:
	return value is Array and value.all(func(id: Variant) -> bool: return id is String)


## The cards an answer names, as the engine takes them: it maps each back to
## its own card by id (CardMover).
static func _as_picks(ids: Array) -> Array[Dictionary]:
	var picks: Array[Dictionary] = []
	for id: String in ids:
		picks.append({"id": id})
	return picks


## The host's own cards of card fact `fact` that `ids` name, in their order,
## each at most once: fewer than `ids` when one was not offered (or not as
## often). The caller has checked how many `ids` there are.
func _take_offered(fact: StringName, ids: Array) -> Array[Dictionary]:
	var pool: Array = _open_facts[fact].duplicate()
	var cards: Array[Dictionary] = []
	for id: String in ids:
		for i in pool.size():
			if pool[i].get("id", "") == id:
				cards.append(pool.pop_at(i))
				break
	return cards


# --- The wire ---

## The open prompt through `send(rpc_method, args)`, its banner and its number
## first.
func _send(send: Callable) -> void:
	var definition := _kinds[_open_kind]
	if definition.has_banner:
		send.call(_sync._rpc_ability_banner, [_open_ability.get("card_id", ""), _open_ability.get("label", "")])
	send.call(_sync._rpc_prompt_number, [_open_number])
	send.call(definition.rpc_method, _open_args)


static func _encode(definition: _Kind, facts: Dictionary) -> Array:
	var args: Array = []
	for fact: StringName in definition.facts:
		var value: Variant = facts[fact]
		match definition.facts[fact]:
			_Wire.AS_IS:
				args.append(value)
			_Wire.CARD_IDS:
				args.append(JSON.stringify(StateCodec.cards_to_ids(value)))
			_Wire.CONSTRAINTS:
				args.append(ZoneSelectConstraints.to_json(value))
			_:
				args.append(JSON.stringify(value))
	return args


## A fact as the client reads it (JSON's floats back to ints, card ids to
## display cards); null when its JSON has the wrong shape.
static func _decode(wire: _Wire, value: Variant) -> Variant:
	match wire:
		_Wire.AS_IS:
			return value
		_Wire.CONSTRAINTS:
			return ZoneSelectConstraints.from_json(value)
	var parsed: Variant = _parse(value)
	if not (parsed is Dictionary if wire == _Wire.PLAYABLE else parsed is Array):
		return null
	match wire:
		_Wire.INTS:
			var ints: Array[int] = []
			for v: Variant in parsed:
				ints.append(int(v))
			return ints
		_Wire.STRINGS:
			var strings: Array[String] = []
			for v: Variant in parsed:
				strings.append(str(v))
			return strings
		_Wire.CARD_IDS:
			return StateCodec.ids_to_cards(parsed)
		_Wire.SOURCE_REFS:
			# One per option: an empty one keeps the list parallel to them.
			var refs: Array[Dictionary] = []
			for v: Variant in parsed:
				refs.append(MultiplayerSync._int_location(v if v is Dictionary else {}))
			return refs
	# PLAYABLE: its top-level lists come back as ints.
	for key: String in parsed:
		if parsed[key] is Array:
			parsed[key] = parsed[key].map(func(v: Variant) -> Variant: return int(v) if v is float else v)
	return parsed
