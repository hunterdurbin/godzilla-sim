extends Node

## Leak check for the audio flush at quit
## (hunterdurbin/godzilla-sim-issue-tracker#313): quits while two sounds are
## still playing, through SfxManager.quit_after_audio_flush. A playback
## still registered with the AudioServer at quit is reported as a leaked
## AudioStreamPlaybackWAV + AudioStreamWAV, so a bare get_tree().quit() here
## leaks both sounds every time; the flush must leave none. Headless is
## enough: the Dummy audio driver mixes too.
##
## Run (no "Leaked instance" line may appear; the run prints
## "AUDIO QUIT FLUSH: PASS" and quits):
##   tests/ui/run_ui_tests.sh <godot> AudioQuitFlushTest

## Both 0.5 s long, so both still play when the test quits.
const SOUNDS: Array[String] = ["action_required", "game_win"]

const SettingsOverride := preload("res://tests/ui/settings_override.gd")


func _ready() -> void:
	# In memory only (scripts/settings/README.md § Memory-only runs).
	var settings: Dictionary = SettingsOverride.enter_memory_only()
	GameSettings.sound_volume = 4
	for sound_name in SOUNDS:
		SfxManager.play(sound_name)
	await get_tree().process_frame
	SettingsOverride.restore(settings)
	var playing := _playing_count()
	if playing != SOUNDS.size():
		print("AUDIO QUIT FLUSH: FAIL %d of %d sounds playing at quit" % [playing, SOUNDS.size()])
		SfxManager.quit_after_audio_flush(1)
		return
	print("AUDIO QUIT FLUSH: PASS (quitting with %d sounds playing)" % playing)
	SfxManager.quit_after_audio_flush(0)


func _playing_count() -> int:
	var count := 0
	for child in SfxManager.get_children():
		if child is AudioStreamPlayer and (child as AudioStreamPlayer).playing:
			count += 1
	return count
