class_name EffectRegistry
extends RefCounted

## Loads and caches CardEffect instances and their declarative metadata.
## Pure lookup layer: no game-state dependency, no signals — trivially
## unit-testable, and tests can inject synthetic effects via register_for_test.

const _TriggerMap = preload("res://scripts/effects/trigger_map.gd")
## A declaration const is `<METHOD>_ABILITIES` (ADR 0006).
const ABILITIES_SUFFIX := "_ABILITIES"

var _effect_cache: Dictionary = {}  # script_path -> CardEffect instance
var _abilities_cache: Dictionary = {}  # script_path -> {method: [ability, ...]} (get_abilities)
var _hand_preview_cache: Dictionary = {}  # script_path -> bool (HAND_CP_PREVIEW const)
var _test_triggers: Dictionary = {}  # script_path -> Array[String] (test-registered override list)


func get_effect(card_data: Dictionary) -> CardEffect:
	## Load and cache a CardEffect for the given card. Returns null if no effect script.
	var script_path: String = card_data.get("effect_script", "")
	if script_path.is_empty():
		return null

	if _effect_cache.has(script_path):
		return _effect_cache[script_path]

	if not ResourceLoader.exists(script_path):
		push_warning("EffectRegistry: Effect script not found: %s" % script_path)
		return null

	var script: GDScript = load(script_path)
	if script == null:
		push_warning("EffectRegistry: Failed to load effect script: %s" % script_path)
		return null

	var effect: CardEffect = script.new()
	_effect_cache[script_path] = effect
	return effect


func has_trigger(card_data: Dictionary, method_name: String) -> bool:
	## Check if a card's effect script actually overrides the given trigger method.
	## Uses a pre-generated trigger map (source_code is stripped in export builds,
	## so runtime introspection cannot detect overrides reliably).
	## Regenerate the map: bash scripts/effects/generate_trigger_map.sh
	var script_path: String = card_data.get("effect_script", "")
	if script_path.is_empty():
		return false
	if _test_triggers.has(script_path):
		return method_name in _test_triggers[script_path]
	var triggers: Array = _TriggerMap.TRIGGERS.get(script_path, [])
	return method_name in triggers


func get_abilities(card_data: Dictionary, method_name: String) -> Array:
	## The card's declarations for `method_name`, one Dictionary of filter keys
	## per printed ability, in printed order (ADR 0006): the script's
	## `<METHOD>_ABILITIES` const. No const = [{}], one unfiltered ability.
	## Only TriggerGate reads them. Caching a script validates its
	## declarations (TriggerGate.validate) and push_errors what is wrong.
	var script_path: String = card_data.get("effect_script", "")
	if script_path.is_empty():
		return [{}]
	if not _abilities_cache.has(script_path):
		var script: Script = load(script_path)
		var declarations := declared_abilities(script) if script else {}
		for error: String in validate_declarations(script_path, declarations):
			push_error("EffectRegistry: %s: %s" % [script_path, error])
		_abilities_cache[script_path] = declarations
	var by_method: Dictionary = _abilities_cache[script_path]
	var abilities: Variant = by_method.get(method_name, [{}])
	return abilities if abilities is Array and not (abilities as Array).is_empty() else [{}]


static func declared_abilities(script: Script) -> Dictionary:
	## A script's declarations, {method: its `<METHOD>_ABILITIES` value}
	## (hunterdurbin/godzilla-sim-issue-tracker#112 row 9): every class-level
	## const named for a method, read through get_script_constant_map
	## (exported builds keep it). Values are as declared; TriggerGate.validate
	## says whether they are well formed.
	var declarations: Dictionary = {}
	var consts := script.get_script_constant_map()
	for const_name: String in consts:
		if const_name.ends_with(ABILITIES_SUFFIX):
			declarations[const_name.trim_suffix(ABILITIES_SUFFIX).to_lower()] = consts[const_name]
	return declarations


static func validate_declarations(script_path: String, declarations: Dictionary) -> PackedStringArray:
	## TriggerGate.validate against the methods the trigger map says
	## `script_path` overrides.
	return TriggerGate.validate(declarations, _TriggerMap.TRIGGERS.get(script_path, []))


func has_hand_cp_preview(card_data: Dictionary) -> bool:
	## Whether the card's effect script opts into the hand-time counter power
	## preview via a class-level `const HAND_CP_PREVIEW := true`. Only effects
	## whose get_counter_power_modifier is placement-independent (rage,
	## awakening, discard counts, ...) should declare it — the value must be
	## correct when evaluated for a card still in hand.
	var script_path: String = card_data.get("effect_script", "")
	if script_path.is_empty():
		return false
	if not _hand_preview_cache.has(script_path):
		var script: Script = load(script_path)
		var consts: Dictionary = script.get_script_constant_map() if script else {}
		_hand_preview_cache[script_path] = bool(consts.get("HAND_CP_PREVIEW", false))
	return _hand_preview_cache[script_path]


func register_for_test(script_path: String, effect: CardEffect, triggers: Array = [], filters: Dictionary = {}) -> void:
	## Test hook: register a synthetic CardEffect under a fake script path so
	## tests can exercise trigger dispatch without effect-script files on disk.
	## `triggers` lists the method names has_trigger() should report for it;
	## `filters` is {method: [ability, ...]}, what get_abilities returns.
	_effect_cache[script_path] = effect
	_test_triggers[script_path] = triggers
	_abilities_cache[script_path] = filters
