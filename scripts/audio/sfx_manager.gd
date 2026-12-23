extends Node

## Sound effect manager. Loads WAV files from assets/sfx/ and plays them
## through a small pool of AudioStreamPlayer nodes.
## To replace a sound, swap the corresponding .wav file in assets/sfx/.

const SFX_DIR := "res://assets/audio/sfx/"
const POOL_SIZE := 4
## The longest quit_after_audio_flush waits for the mixer to release the
## stopped playbacks: a mixer that has stopped (the machine asleep, App Nap)
## never does, and the app must still quit.
const FLUSH_TIMEOUT_MS := 1000
## The shortest it waits, released or not, as the fixed wait before it did:
## work deferred a frame or two (a coroutine awaiting a zero-length timer,
## turn_tracker's PHASE_TRANSITION_DELAY) settles before the quit. A
## coroutine still awaiting a SceneTreeTimer at quit leaks the timer.
const FLUSH_MIN_MS := 50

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


func _ready() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		add_child(player)
		_players.append(player)

	# Handle window-close ourselves: quit_after_audio_flush, so no playback
	# is still registered with the AudioServer at exit.
	get_tree().auto_accept_quit = false

	for sound_name in SOUND_NAMES:
		var path: String = SFX_DIR + sound_name + ".wav"
		var stream: AudioStream = load(path)
		if stream:
			_sounds[sound_name] = stream
		else:
			push_warning("SfxManager: failed to load %s" % path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_after_audio_flush()


## Quit with [param exit_code] once no sound or music playback is left
## registered with the AudioServer. A playback still registered at quit is
## reported as a leaked AudioStreamPlaybackWAV + AudioStreamWAV
## (hunterdurbin/godzilla-sim-issue-tracker#313), and stop() only drops it
## on the NEXT mix pass, so a bare get_tree().quit() while a sound plays
## leaks it. Every quit path calls this: the window close, the app's own
## quits and the test drivers. Waits FLUSH_MIN_MS to FLUSH_TIMEOUT_MS.
func quit_after_audio_flush(exit_code: int = 0) -> void:
	var pending: Array[WeakRef] = []
	for player: AudioStreamPlayer in _audio_players():
		if player.has_stream_playback():
			pending.append(weakref(player.get_stream_playback()))
	stop_all()
	var music: Node = get_node_or_null("/root/MusicManager")
	if music:
		music.stop_playback()
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < FLUSH_MIN_MS \
			or (_any_alive(pending) and Time.get_ticks_msec() - start < FLUSH_TIMEOUT_MS):
		await get_tree().process_frame
	get_tree().quit(exit_code)


## This pool's players and MusicManager's.
func _audio_players() -> Array[AudioStreamPlayer]:
	var players: Array[AudioStreamPlayer] = _players.duplicate()
	var music: Node = get_node_or_null("/root/MusicManager")
	if music:
		for child in music.get_children():
			if child is AudioStreamPlayer:
				players.append(child)
	return players


static func _any_alive(refs: Array[WeakRef]) -> bool:
	for ref in refs:
		if ref.get_ref() != null:
			return true
	return false


func stop_all() -> void:
	for player in _players:
		player.stop()
		player.stream = null


func _exit_tree() -> void:
	# Fallback for quit paths that bypass quit_after_audio_flush (e.g.
	# --quit-after): stops the players, but a playback the mixer has not
	# dropped yet still leaks.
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
	if vol <= 0:
		return
	var stream: AudioStream = _sounds.get(sound_name)
	if stream == null:
		return
	var db: float = _VOLUME_DB[mini(vol, VolumeLevels.COUNT - 1)]
	for player in _players:
		if not player.playing:
			player.stream = stream
			player.volume_db = db
			player.play()
			return
	# All players busy — skip this sound
