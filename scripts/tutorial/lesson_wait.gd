class_name LessonWait
extends RefCounted

## What an explain step waits for (hunterdurbin/godzilla-sim-issue-tracker#152
## row 26 as amended): a named **engine moment** of a seat, or one of the
## scripted seat's **game actions**. The one place that decides how a wait
## holds the engine and when it is met; LessonRunner only arms it, reaches
## it and feeds it LessonPlayerInput's signals.
##
## A step that waits is shown after its event: the engine is held at the
## moment (LessonPlayerInput.hold) from when the wait is armed until the
## step is reached, so the game does not run past it while earlier steps
## are read; reaching the step lets the moment pass.
##
## - **Moment** (`{"moment": "counter_check", "seat": "P1"}`): met when the
##   engine reaches that moment of that seat (either seat when "seat" is
##   left out). The hold catches the first occurrence after arming.
## - **Scripted game action** (`{"scripted_action": N}`, N counting the
##   lesson's `script` entries from 1): met when the scripted seat takes
##   entry N or a later one (`scripted_action_taken`, as the entry starts),
##   and shown once the engine has settled after it (`settle`: its next
##   main-phase prompt, engine moment or game end), so the step narrates
##   the resolved action. The hold is LessonPlayerInput.SCRIPTED_ACTION:
##   before the scripted seat's next main-phase action, so it keeps the
##   engine at or before entry N. An answer to an engine choice is never
##   held (hunterdurbin/godzilla-sim-issue-tracker#152 row 26 as amended 2026-12-10: it is given inside another
##   action's resolution); a hold it leaves unused is dropped when the wait
##   is met.

## The moment waited for, or &"" for a scripted game action.
var moment: StringName = &""
## The moment's seat (LessonPlayerInput.ANY_SEAT for either), or the
## scripted seat.
var seat: int = LessonPlayerInput.ANY_SEAT
## 0-based script entry index waited for, or -1 for a moment.
var scripted_index: int = -1
## The engine reached the moment / the scripted seat took the entry.
var met: bool = false
## The step that waits has been reached (its hold let go).
var reached: bool = false
## A met scripted game action has resolved: the engine settled after it.
var settled: bool = false


static func for_moment(moment_name: StringName, moment_seat: int) -> LessonWait:
	var w := LessonWait.new()
	w.moment = moment_name
	w.seat = moment_seat
	return w


static func for_scripted_action(scripted_seat: int, index: int) -> LessonWait:
	var w := LessonWait.new()
	w.seat = scripted_seat
	w.scripted_index = index
	return w


func is_scripted_action() -> bool:
	return scripted_index >= 0


## The step can be shown as passed: its event happened (and, for a scripted
## game action, resolved).
func is_done() -> bool:
	return met and (settled or not is_scripted_action())


## The engine settled (a main-phase prompt, an engine moment or the game's
## end): true when that finishes a met scripted game action.
func settle() -> bool:
	if not met or settled or not is_scripted_action():
		return false
	settled = true
	return true


## Start holding the engine at the awaited point. Met at once when the
## scripted entry has already been taken.
func arm(input: LessonPlayerInput) -> void:
	met = false
	reached = false
	settled = false
	if is_scripted_action():
		if input.script_cursor(seat) > scripted_index:
			met = true
			settled = true
			return
		input.hold(LessonPlayerInput.SCRIPTED_ACTION, seat)
	else:
		input.hold(moment, seat)


## The step that waits is reached: let the engine go (resume it if it is
## held here, or disarm the hold not reached yet). Call it last: resuming
## runs the engine on inside this call.
func reach(input: LessonPlayerInput) -> void:
	reached = true
	if is_scripted_action():
		# Met means its hold went unused and was dropped (on_scripted_action).
		if not met:
			input.release(LessonPlayerInput.SCRIPTED_ACTION, seat)
	else:
		# Met before reached means the engine is held here.
		input.release(moment, seat)


## The engine reached `reached_moment` of `moment_seat`: true when that
## meets this wait (the engine is held there unless the step was reached
## first, which disarmed the hold).
func on_moment(reached_moment: StringName, moment_seat: int) -> bool:
	if met or is_scripted_action() or reached_moment != moment:
		return false
	if seat != LessonPlayerInput.ANY_SEAT and seat != moment_seat:
		return false
	met = true
	return true


## The scripted seat took script entry `index`: true when that meets this
## wait. Drops the SCRIPTED_ACTION hold the entry did not use (an answer
## given inside another action, before any scripted main-phase action).
func on_scripted_action(input: LessonPlayerInput, taken_seat: int, index: int) -> bool:
	if met or not is_scripted_action() or taken_seat != seat or index < scripted_index:
		return false
	met = true
	if not reached and input.held_moment().is_empty():
		input.release(LessonPlayerInput.SCRIPTED_ACTION, seat)
	return true

