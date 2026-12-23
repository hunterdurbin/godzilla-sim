extends Node

## Leak check for the audio wait at quit
## (hunterdurbin/godzilla-sim-issue-tracker#313): quits through AppQuit
## while two sounds still play. A playback still registered with the
## AudioServer at quit is reported as a leaked AudioStreamPlaybackWAV +
## AudioStreamWAV, so a bare get_tree().quit() here leaks both sounds every
## time; AppQuit must leave none. Headless is enough: the Dummy audio
## driver mixes too.
##
## Run (no "Leaked instance" line may appear; the run prints
## "AUDIO QUIT FLUSH: PASS" and quits):
##   tests/ui/run_ui_tests.sh <godot> AudioQuitFlushTest

## How many sounds play at quit.
const SOUNDS := 2

const SettingsOverride := preload("res://tests/ui/settings_override.gd")


func _ready() -> void:
	# In memory only (scripts/settings/README.md § Memory-only runs).
	var settings: Dictionary = SettingsOverride.enter_memory_only()
	GameSettings.sound_volume = 4
	var sounds := _longest_sounds(SOUNDS)
	for sound_name: String in sounds:
		SfxManager.play(sound_name)
	await get_tree().process_frame
	SettingsOverride.restore(settings)
	var playing := SfxManager.playing_count()
	if playing != SOUNDS:
		print("AUDIO QUIT FLUSH: FAIL %d of %d sounds playing at quit (%s)" % [playing, SOUNDS, sounds])
		AppQuit.quit(get_tree(), 1)
		return
	print("AUDIO QUIT FLUSH: PASS (quitting with %s playing)" % [sounds])
	AppQuit.quit(get_tree())


## The [param count] longest of SfxManager's sounds, so they still play a
## frame after they start.
func _longest_sounds(count: int) -> Array[String]:
	var names: Array[String] = []
	for sound_name: String in SfxManager.SOUND_NAMES:
		names.append(sound_name)
	names.sort_custom(func(a: String, b: String) -> bool:
		return SfxManager.sound_length(a) > SfxManager.sound_length(b))
	return names.slice(0, count)
