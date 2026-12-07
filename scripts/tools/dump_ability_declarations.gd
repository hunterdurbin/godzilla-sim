extends SceneTree

## Loads every per-card effect script (scripts/effects/<set>/*.gd), runs
## TriggerGate.validate over its `<METHOD>_ABILITIES` declarations (the same
## call EffectRegistry makes when it caches a script) and prints one
## `ABILITY_DECLARATION_ERROR <path>: <error>` line per problem, then
## DUMP_ABILITY_DECLARATIONS_DONE <count>. Driven by
## check_ability_declarations.py, which parses the output.
##
## Usage: <godot> --headless --path . --script scripts/tools/dump_ability_declarations.gd

const ROOT := "res://scripts/effects"
## Loaded in the first frame, not named: a class_name reference would compile
## this script before the autoloads its dependencies name exist.
const REGISTRY_PATH := "res://scripts/effects/effect_registry.gd"
const ERROR_PREFIX := "ABILITY_DECLARATION_ERROR"
const DONE_MARKER := "DUMP_ABILITY_DECLARATIONS_DONE"


var _done := false


func _process(_delta: float) -> bool:
	# First frame: autoloads are registered by now, so scripts that name them
	# compile.
	if _done:
		return true
	_done = true
	var registry: GDScript = load(REGISTRY_PATH)
	var count := 0
	for set_dir in DirAccess.get_directories_at(ROOT):
		for file in DirAccess.get_files_at(ROOT.path_join(set_dir)):
			if not file.ends_with(".gd"):
				continue
			var path := ROOT.path_join(set_dir).path_join(file)
			count += 1
			var script := load(path) as Script
			if script == null:
				print("%s %s: does not load" % [ERROR_PREFIX, path])
				continue
			var declarations: Dictionary = registry.call("declared_abilities", script)
			var errors: PackedStringArray = registry.call("validate_declarations", path, declarations)
			for error: String in errors:
				print("%s %s: %s" % [ERROR_PREFIX, path, error])
	print("%s %d" % [DONE_MARKER, count])
	quit(0)
	return true
