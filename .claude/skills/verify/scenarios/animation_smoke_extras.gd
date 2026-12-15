extends RefCounted
## The animation kinds no per-ticket scenario drives, for animation_smoke.sh
## (hunterdurbin/godzilla-sim-issue-tracker#250):
##   retreat       seat 0's monster retreats zone 6 → 4, one step per zone
##   monster_move  seat 0's monster moves straight to zone 7 ("move vertically")
##   shuffle_in    seat 0's hand shuffled into its deck (then the deck jostles)
## Shots `retreat_mid`, `monster_move_mid`, `shuffle_in_mid`.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/animation_smoke_extras.gd


func _drain(v: Node) -> void:
	for _i in range(80):
		if not v.board.flight_queue.is_busy():
			break
		await v.wait(0.1)
	await v.wait(0.2)


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	await v.wait(1.0)
	v.ed.set_monster_zone(0, 6)
	await v.wait(0.5)

	v.h.retreat_monster_to_zone(0, 4)
	await v.wait(0.2)
	v.shot("retreat_mid")
	await _drain(v)

	v.h.monster_mover.teleport(0, 7)
	await v.wait(0.2)
	v.shot("monster_move_mid")
	await _drain(v)

	v.h.shuffle_hand_into_deck(0)
	await v.wait(0.2)
	v.shot("shuffle_in_mid")
	await _drain(v)
	await v.check_sync(0, "sync_seat0")
