extends SceneTree

## tests/settings_guard.sh: a user dir with no settings.cfg gets the one
## GameSettings writes at startup, so a run's leak shows as a diff from it.


func _process(_delta: float) -> bool:
	var settings: Node = root.get_node_or_null("GameSettings")
	if settings != null:
		settings.save()
		print("SETTINGS_SEED: ", ProjectSettings.globalize_path(settings.SETTINGS_PATH))
	else:
		print("SETTINGS_SEED_FAIL: no GameSettings autoload")
	quit()
	return true
