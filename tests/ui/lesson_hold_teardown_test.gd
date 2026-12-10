extends Node

## Leak check for a lesson torn down mid-hold
## (hunterdurbin/godzilla-sim-issue-tracker#187): a LESSON match with a
## LessonPlayerInput and a ScriptedSeatDriver, torn down while the engine is
## held at each moment (LessonPlayerInput.MOMENTS: the phase steps, the
## scripted seat's next game action, game over), and once with nothing held.
## Teardown must free the whole engine graph: the abandoned held coroutines
## keep nothing alive.
##
## Run (no "Leaked instance" line may appear; the run prints
## "LESSON HOLD TEARDOWN: PASS" and quits):
##   godot --headless --verbose --path . res://tests/ui/LessonHoldTeardownTest.tscn

const Cards := preload("res://tests/fixtures/cards.gd")


func _ready() -> void:
	var modes: Array[String] = ["none"]
	for moment: StringName in LessonPlayerInput.MOMENTS:
		modes.append(str(moment))
	for mode: String in modes:
		await _run(mode)
	print("LESSON HOLD TEARDOWN: PASS")
	get_tree().quit()


func _run(mode: String) -> void:
	var cfg := SessionConfig.new()
	cfg.is_lesson = true
	cfg.scripted_seats = [1] as Array[int]
	for i in range(2):
		var deck: Array = []
		for n in range(12):
			deck.append(Cards.battle(1, 1000, "DECK-%d-%d" % [i, n]))
		cfg.decks[i] = {
			"monster_deck": [
				Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "T-MON-R1"),
				Cards.monster(2, 8000, [CardEnums.CardTrait.GODZILLA], "T-MON-R2"),
			],
			"main_deck": deck,
		}
	var tm := TurnManager.new()
	var input := LessonPlayerInput.new()
	tm.player_input = input
	tm.setup(CardData, cfg)
	input.bind_match(tm)
	var driver := ScriptedSeatDriver.new(tm, input, 1)
	driver.start()
	if mode != "none":
		input.hold(StringName(mode))
	if mode == "game_over":
		# The human counters a scripted seat with no rank left: it loses.
		tm.game_state.players[0].push_zone_card(2, Cards.battle(1, 50000, "BIG"))
		tm.game_state.players[1].set_monster_deck([] as Array[Dictionary])
	tm.start_game(0)
	tm.submit_action(CardEnums.ActionType.PASS)
	for i in range(3):
		await get_tree().process_frame
	var held := input.held_moment()
	var want: StringName = &"" if mode == "none" else StringName(mode)
	assert(held.get("moment", &"") == want, "%s: held at %s" % [mode, str(held)])
	print("LESSON HOLD TEARDOWN: %s held=%s" % [mode, str(held)])
	driver.stop()
	tm.teardown()
	await get_tree().process_frame
