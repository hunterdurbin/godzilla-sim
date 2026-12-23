extends Node

## Background music manager. Plays a looping track across all scenes.
## Respects GameSettings.music_volume and responds to changes at runtime.

const MUSIC_PATH := "res://assets/audio/music/background.wav"

## Volume level (0 to VolumeLevels.COUNT - 1) to dB mapping.
const _VOLUME_DB := [
	-80.0,  # 0 = OFF
	-18.0,  # 1 = 25%
	-12.0,  # 2 = 50%
	-6.0,   # 3 = 75%
	-3.0,   # 4 = 100%
]

var _player: AudioStreamPlayer


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.bus = "Master"
	add_child(_player)

	var stream: AudioStream = load(MUSIC_PATH)
	if stream:
		_player.stream = stream
	else:
		push_warning("MusicManager: failed to load %s" % MUSIC_PATH)
		return

	if GameSettings.music_volume > 0 and not AppQuit.is_quitting():
		_player.volume_db = _VOLUME_DB[GameSettings.music_volume]
		_player.play()


## Stop the music and return a weak ref to its playback (none when it was
## not playing): the AudioServer drops it on its next mix pass, and AppQuit
## waits for that before quitting (a playback still registered at quit
## leaks). The track stays loaded: set_volume can start it again.
func release_playbacks() -> Array[WeakRef]:
	var released: Array[WeakRef] = []
	if _player == null:
		return released
	if _player.has_stream_playback():
		released.append(weakref(_player.get_stream_playback()))
	_player.stop()
	return released


func stop_playback() -> void:
	# _exit_tree's fallback, for quit paths that bypass AppQuit.
	if _player:
		_player.stop()
		_player.stream = null


func _exit_tree() -> void:
	stop_playback()


func set_volume(level: int) -> void:
	if AppQuit.is_quitting():
		return
	if level <= 0:
		_player.stop()
	elif _player.stream:
		_player.volume_db = _VOLUME_DB[mini(level, VolumeLevels.COUNT - 1)]
		if not _player.playing:
			_player.play()
