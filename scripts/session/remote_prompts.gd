class_name RemotePrompts
extends RefCounted

## The host's one open remote prompt (GLOSSARY: Remote prompt;
## hunterdurbin/godzilla-sim-issue-tracker#360 rows 3-8): an engine choice,
## the action context or the advance confirmation a remote seat must answer.
## Owned by MultiplayerSync (`prompts`), which has the RPCs, the seat map, the
## resync and the match reset.
##
## Callers name a kind and its facts; how each is written on the wire, in which
## order, and which RPC carries it is that kind's one private definition
## (`_define`). An opened prompt is remembered as it was sent, so a resend
## repeats it exactly; one opened while its player is away is sent when they
## resync. It stays open until `clear` or until the next one opens.
##
## Not here, since the host waits on no remote seat for them: reveals,
## highlights, the effect stack. The first-player choice is MatchHost's.

## How a fact is written on the wire.
enum _Wire {
	AS_IS, ## a string, number or bool
	JSON_TEXT, ## any value, as JSON
	CARD_IDS, ## cards, as a JSON array of their instance ids
	CONSTRAINTS, ## a ZoneSelectConstraints dictionary, as its JSON
}


## One prompt kind: the RPC that carries it, its facts in the RPC's argument
## order (fact name -> _Wire), and whether the ability banner goes out first.
class _Kind extends RefCounted:
	var rpc_method: Callable
	var facts: Dictionary
	var has_banner: bool

	func _init(p_rpc_method: Callable, p_facts: Dictionary, p_has_banner: bool) -> void:
		rpc_method = p_rpc_method
		facts = p_facts
		has_banner = p_has_banner


var _sync: MultiplayerSync
var _kinds: Dictionary[StringName, _Kind] = {}

# The open prompt; `_open_kind` is empty while there is none.
var _open_kind: StringName = &""
var _open_seat: int = -1
var _open_args: Array = [] # the RPC's arguments, as sent
var _open_ability: Dictionary = {} # the banner's {card_id, label}, {} for none


func _init(sync: MultiplayerSync) -> void:
	_sync = sync
	_define(&"action_context", sync._rpc_receive_action_context, {
		&"valid_actions": _Wire.JSON_TEXT, &"playable": _Wire.JSON_TEXT})
	_define(&"confirmation", sync._rpc_confirmation_requested, {
		&"prompt": _Wire.AS_IS, &"setting": _Wire.AS_IS})
	# The galleries: the ability banner heads their overlay.
	_define(&"deck_search", sync._rpc_deck_search_requested, {
		&"matching": _Wire.CARD_IDS, &"all_cards": _Wire.CARD_IDS, &"prompt": _Wire.AS_IS,
		&"allow_skip": _Wire.AS_IS, &"decline": _Wire.AS_IS}, true)
	_define(&"deck_arrange", sync._rpc_deck_arrange_requested, {
		&"cards": _Wire.CARD_IDS, &"prompt": _Wire.AS_IS}, true)
	_define(&"card_select", sync._rpc_card_select_requested, {
		&"matching": _Wire.CARD_IDS, &"all_cards": _Wire.CARD_IDS, &"prompt": _Wire.AS_IS,
		&"min_count": _Wire.AS_IS, &"max_count": _Wire.AS_IS}, true)
	_define(&"monster_rankup", sync._rpc_monster_rankup_requested, {
		&"monsters": _Wire.CARD_IDS, &"valid_indices": _Wire.JSON_TEXT, &"prompt": _Wire.AS_IS}, true)
	# The board asks: each names its source card instead.
	_define(&"choice", sync._rpc_choice_requested, {
		&"options": _Wire.JSON_TEXT, &"prompt": _Wire.AS_IS,
		&"card_ids": _Wire.JSON_TEXT, &"source_refs": _Wire.JSON_TEXT})
	_define(&"hand_discard", sync._rpc_hand_discard_requested, {
		&"count": _Wire.AS_IS, &"source_id": _Wire.AS_IS})
	_define(&"hand_card_selection", sync._rpc_hand_card_selection_requested, {
		&"valid_indices": _Wire.JSON_TEXT, &"prompt": _Wire.AS_IS,
		&"allow_skip": _Wire.AS_IS, &"source_id": _Wire.AS_IS})
	_define(&"zone_target", sync._rpc_zone_target_requested, {
		&"target_player_id": _Wire.AS_IS, &"valid_zones": _Wire.JSON_TEXT, &"prompt": _Wire.AS_IS,
		&"allow_skip": _Wire.AS_IS, &"card_id": _Wire.AS_IS, &"source_id": _Wire.AS_IS})
	_define(&"zones_target", sync._rpc_zones_target_requested, {
		&"target_player_id": _Wire.AS_IS, &"valid_zones": _Wire.JSON_TEXT, &"count": _Wire.AS_IS,
		&"up_to": _Wire.AS_IS, &"prompt": _Wire.AS_IS, &"source_id": _Wire.AS_IS,
		&"constraints": _Wire.CONSTRAINTS})
	_define(&"strategy_target", sync._rpc_strategy_target_requested, {
		&"target_player_id": _Wire.AS_IS, &"valid_indices": _Wire.JSON_TEXT,
		&"prompt": _Wire.AS_IS, &"source_id": _Wire.AS_IS})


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
	_open_args = _encode(definition, facts)
	_open_ability = ability
	_send(func(rpc_method: Callable, args: Array) -> void: _sync.send_to_seat(for_seat, rpc_method, args))


## Send the open prompt again to the client `peer_id` alone, as it first went
## out. Nothing when none is open or it is another seat's.
func resend(peer_id: int) -> void:
	if not is_open() or peer_id <= 0 or int(_sync.net.peer_player_map.get(peer_id, -1)) != _open_seat:
		return
	_send(func(rpc_method: Callable, args: Array) -> void: _sync.send_to_peer(peer_id, rpc_method, args))


## No prompt is open: it was answered, or its match ended or was reset.
func clear() -> void:
	_open_kind = &""
	_open_seat = -1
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


## Fact `fact` of the open prompt, as its client received it (JSON text for a
## list or cards): what an answer is checked against.
func sent(fact: StringName) -> Variant:
	if is_open():
		var index := _kinds[_open_kind].facts.keys().find(fact)
		if index >= 0:
			return _open_args[index]
	push_error("[RemotePrompts] The open prompt '%s' has no fact '%s'" % [_open_kind, fact])
	return null


## The open prompt for a log line.
func describe() -> String:
	return "%s for seat %d %s" % [_open_kind, _open_seat, _open_args] if is_open() else "none"


func _define(prompt_kind: StringName, rpc_method: Callable, facts: Dictionary, has_banner: bool = false) -> void:
	_kinds[prompt_kind] = _Kind.new(rpc_method, facts, has_banner)


## The open prompt through `send(rpc_method, args)`, its banner first.
func _send(send: Callable) -> void:
	var definition := _kinds[_open_kind]
	if definition.has_banner:
		send.call(_sync._rpc_ability_banner, [_open_ability.get("card_id", ""), _open_ability.get("label", "")])
	send.call(definition.rpc_method, _open_args)


static func _encode(definition: _Kind, facts: Dictionary) -> Array:
	var args: Array = []
	for fact: StringName in definition.facts:
		var value: Variant = facts[fact]
		match definition.facts[fact]:
			_Wire.JSON_TEXT:
				args.append(JSON.stringify(value))
			_Wire.CARD_IDS:
				args.append(JSON.stringify(StateCodec.cards_to_ids(value)))
			_Wire.CONSTRAINTS:
				args.append(ZoneSelectConstraints.to_json(value))
			_:
				args.append(value)
	return args
