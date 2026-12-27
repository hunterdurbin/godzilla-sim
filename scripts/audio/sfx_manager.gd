extends Node

## Sound effect manager. Loads WAV files from assets/audio/sfx/ and plays them
## through a small pool of AudioStreamPlayer nodes.
## To replace a sound, swap the corresponding .wav file in assets/audio/sfx/.

const SFX_DIR := "res://assets/audio/sfx/"
const POOL_SIZE := 4

const SOUND_NAMES := [
	"card_play",
	"card_draw",
	"card_discard",
	"card_evolve",
	"card_destroy",
	"deck_shuffle",
	"turn_start",
	"counter_success",
	"counter_fail",
	"game_setup",
	"game_start",
	"game_win",
	"game_lose",
	"monster_advance",
	"button_click",
	"ui_click",
	"action_required",
	"gain_rage",
]

var _sounds: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
## Every playback started and not yet known freed (AppQuit.track_playback).
var _playbacks: Array[WeakRef] = []


func _ready() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		add_child(player)
		_players.append(player)

	# Handle window-close ourselves: AppQuit.quit, so no playback is still
	# registered with the AudioServer at exit.
	get_tree().auto_accept_quit = false

	for sound_name: String in SOUND_NAMES:
		var path: String = SFX_DIR + sound_name + ".wav"
		var stream: AudioStream = load(path)
		if stream:
			_sounds[sound_name] = stream
		else:
			push_warning("SfxManager: failed to load %s" % path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		AppQuit.quit(get_tree())


## Stop every player and return weak refs to the playbacks started here and
## maybe still held: the AudioServer drops a stopped one on its next mix
## pass, and AppQuit waits for that before quitting (a playback still
## registered at quit leaks).
func release_playbacks() -> Array[WeakRef]:
	stop_all()
	return _playbacks.duplicate()


func stop_all() -> void:
	for player: AudioStreamPlayer in _players:
		player.stop()
		player.stream = null


## How many of the pool's players are playing now.
func playing_count() -> int:
	var count := 0
	for player: AudioStreamPlayer in _players:
		if player.playing:
			count += 1
	return count


## The length in seconds of [param sound_name] (0.0 for an unknown name).
func sound_length(sound_name: String) -> float:
	var stream: AudioStream = _sounds.get(sound_name)
	return stream.get_length() if stream != null else 0.0


func _exit_tree() -> void:
	# Fallback for quit paths that bypass AppQuit (e.g. --quit-after): stops
	# the players, but a playback the mixer has not dropped yet still leaks.
	stop_all()


## Volume level (0 to VolumeLevels.COUNT - 1) to dB mapping.
const _VOLUME_DB := [
	-80.0,  # 0 = OFF
	-12.0,  # 1 = 25%
	-6.0,   # 2 = 50%
	-3.0,   # 3 = 75%
	0.0,    # 4 = 100%
]


func play(sound_name: String) -> void:
	var vol: int = GameSettings.sound_volume
	if vol <= 0 or AppQuit.is_quitting():
		return
	var stream: AudioStream = _sounds.get(sound_name)
	if stream == null:
		return
	var db: float = _VOLUME_DB[mini(vol, VolumeLevels.COUNT - 1)]
	for player: AudioStreamPlayer in _players:
		if not player.playing:
			player.stream = stream
			player.volume_db = db
			player.play()
			AppQuit.track_playback(_playbacks, player)
			return
	# All players busy — skip this sound
