extends RefCounted
## In-memory GameSettings overrides for a UI test or a verify run: nothing
## saved while one is entered (scripts/settings/README.md § Memory-only runs).


## Turns every GameSettings save off and returns what `restore` puts back.
## Call it before the run overrides any setting.
static func enter_memory_only() -> Dictionary:
	var snapshot := {
		"saves_disabled": GameSettings.saves_disabled,
		"use_mobile_layout": GameSettings.use_mobile_layout,
	}
	GameSettings.saves_disabled = true
	return snapshot


## Puts back the layout and the save switch `enter_memory_only` found; an
## empty snapshot (never entered) is a no-op.
static func restore(snapshot: Dictionary) -> void:
	if snapshot.is_empty():
		return
	GameSettings.use_mobile_layout = snapshot["use_mobile_layout"]
	GameSettings.saves_disabled = snapshot["saves_disabled"]
