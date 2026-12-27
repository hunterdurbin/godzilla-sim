extends Node

## Leak check for a quit inside a phase transition
## (hunterdurbin/godzilla-sim-issue-tracker#317): quits through AppQuit while
## TurnTracker's zero-length transition timer is still pending. The test
## stops every sound and the music first, whatever the settings say: a live
## playback makes AppQuit wait a frame or more, and the timer fires in it.
## A coroutine that holds the timer it awaits (an inline
## `await get_tree().create_timer(...).timeout`) leaks a SceneTreeTimer here.
##
## Run (no "Leaked instance" line may appear; the run prints
## "TURN TRACKER QUIT: PASS" and quits):
##   tests/ui/run_ui_tests.sh <godot> TurnTrackerQuitTest


## The tracker without its board: only the transition queue runs here. An
## apply means the timer fired before the quit, so nothing was tested.
class BoardlessTracker extends TurnTrackerModule:
	func _ready() -> void:
		pass

	func apply_turn_tracker(_player_id: int, _phase: CardEnums.GamePhase, _sub_phase: int = 0) -> void:
		print("TURN TRACKER QUIT: FAIL the transition's timer fired before the quit")
		AppQuit.quit(get_tree(), 1)


func _ready() -> void:
	var tracker := BoardlessTracker.new()
	add_child(tracker)
	if not await _silence():
		print("TURN TRACKER QUIT: FAIL a playback outlived AppQuit.MAX_WAIT_MS")
		AppQuit.quit(get_tree(), 1)
		return
	# From a timer's callback: a timer made while the tree processes its
	# timers waits for the next frame, so it is still pending at the quit.
	get_tree().create_timer(0.1).timeout.connect(_quit_mid_transition.bind(tracker))


## Stop every sound and the music (no setting is touched) and wait for the
## mixer to drop their playbacks, so AppQuit has nothing to wait for. False
## when one is still alive after AppQuit.MAX_WAIT_MS.
func _silence() -> bool:
	var playbacks := AppQuit.release_audio()
	var start := Time.get_ticks_msec()
	while playbacks.any(func(ref: WeakRef) -> bool: return ref.get_ref() != null):
		if Time.get_ticks_msec() - start >= AppQuit.MAX_WAIT_MS:
			return false
		await get_tree().process_frame
	return true


func _quit_mid_transition(tracker: TurnTrackerModule) -> void:
	# A Start phase already shown, so the move to Main is a transition.
	tracker._tracker_last_player = 0
	tracker._tracker_last_phase = int(CardEnums.GamePhase.START)
	tracker.queue_phase(0, CardEnums.GamePhase.MAIN)
	if tracker._tracker_draining:
		print("TURN TRACKER QUIT: PASS (quitting mid-transition)")
		AppQuit.quit(get_tree())
	else:
		print("TURN TRACKER QUIT: FAIL no transition pending at quit")
		AppQuit.quit(get_tree(), 1)
