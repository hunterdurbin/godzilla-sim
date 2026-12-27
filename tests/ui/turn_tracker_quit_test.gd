extends Node

## Leak check for a quit inside a phase transition
## (hunterdurbin/godzilla-sim-issue-tracker#317): quits through AppQuit, with
## no sound to wait for, while TurnTracker's zero-length transition timer is
## still pending. A coroutine that holds the timer it awaits (an inline
## `await get_tree().create_timer(...).timeout`) leaks a SceneTreeTimer here.
##
## Run (no "Leaked instance" line may appear; the run prints
## "TURN TRACKER QUIT: PASS" and quits):
##   tests/ui/run_ui_tests.sh <godot> TurnTrackerQuitTest


## The tracker without its board: only the transition queue runs here.
class BoardlessTracker extends TurnTrackerModule:
	func _ready() -> void:
		pass


func _ready() -> void:
	var tracker := BoardlessTracker.new()
	add_child(tracker)
	# From a timer's callback: a timer made while the tree processes its
	# timers waits for the next frame, so it is still pending at the quit.
	get_tree().create_timer(0.1).timeout.connect(_quit_mid_transition.bind(tracker))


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
