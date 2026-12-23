extends SceneTree

## tests/settings_guard.sh, before its snapshot: GameSettings (an autoload)
## has loaded settings.cfg; one save writes it back the way any unchanged
## save would (keys an older file lacks, values repaired on load), so a later
## diff is a value a run changed. GameSettings._ready already saves when
## player_name is empty (a missing file); the explicit save is the safeguard
## that makes every file normalized, not only a missing one.


func _process(_delta: float) -> bool:
	var settings: Node = root.get_node_or_null("GameSettings")
	if settings != null:
		settings.save()
		print("SETTINGS_SEED: ", ProjectSettings.globalize_path(settings.SETTINGS_PATH))
	else:
		print("SETTINGS_SEED_FAIL: no GameSettings autoload")
	quit()
	return true
