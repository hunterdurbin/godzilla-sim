extends Node

## Leak check for a quit right after audio was stopped
## (hunterdurbin/godzilla-sim-issue-tracker#317): stops a playing sound and
## the music, then quits through AppQuit in the same frame. A stopped player
## has already let go of its playback, but the AudioServer drops it only on
## its next mix pass: AppQuit must still wait for it, or it leaks.
##
## Run (no "Leaked instance" line may appear; the run prints
## "STOPPED AUDIO QUIT: PASS" and quits):
##   tests/ui/run_ui_tests.sh <godot> StoppedAudioQuitTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const SOUND := "game_win"


func _ready() -> void:
	# In memory only (scripts/settings/README.md § Memory-only runs).
	var settings: Dictionary = SettingsOverride.enter_memory_only()
	GameSettings.sound_volume = 4
	MusicManager.set_volume(4)
	SfxManager.play(SOUND)
	await get_tree().process_frame
	SettingsOverride.restore(settings)
	var playing := SfxManager.playing_count()
	MusicManager.set_volume(0)
	SfxManager.stop_all()
	# Still the same frame: the server has freed neither, so AppQuit must
	# be handed both to wait for.
	var held := AppQuit.release_audio().filter(
			func(ref: WeakRef) -> bool: return ref.get_ref() != null).size()
	if playing != 1 or held != 2:
		print("STOPPED AUDIO QUIT: FAIL %d sounds played, %d of 2 stopped playbacks held" % [playing, held])
		AppQuit.quit(get_tree(), 1)
		return
	print("STOPPED AUDIO QUIT: PASS (quitting just after the stop)")
	AppQuit.quit(get_tree())
