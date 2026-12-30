extends RefCounted
## An optional hand pick no card fits, on the real board
## (hunterdurbin/godzilla-sim-issue-tracker#441), seat 0's main phase:
## EBP03-012's <Enter> with no blue strategy card in hand. The prompt opens
## with every hand card unselectable; a click on Skip closes it.
## Read the RESULT line. SCENARIO_LOCALE=en|ja, SCENARIO_MOBILE=1.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/hand_pick_only_skip.gd <shots>

const MONSTER := "EBP03-012"
const HAND: Array[String] = ["EBP01-016", "ESD01-005", "ESD01-009", "EBP03-032", "ESD01-006"]


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await v.until_turn(0)
	var player: PlayerState = v.gs.players[0]
	while not player.hand.is_empty():
		v.ed.remove_from_hand(0, 0)
	for id in HAND:
		v.ed.add_to_hand(0, v.ed.mint_card(id))
	var monster: Dictionary = v.ed.mint_card(MONSTER)
	v.ed.set_current_monster(0, monster, "remove")
	await v.wait(0.5)
	v.h.dispatcher.trigger_enter(0, monster)
	v.h.check_timing.resolve() # not awaited: the prompt waits
	await v.wait(0.8)
	RenderingServer.force_draw() # macOS stops drawing a covered window
	v.shot("a_only_skip")
	var asks: BoardAsks = v.board.asks
	var skip: Button = v.board.btn_confirm
	var opened: bool = asks.is_open(HandCardAsk.KIND) and asks.view.offered.is_empty() and not skip.disabled
	v.note("prompt '%s', button '%s'" % [v.board.card_select_prompt.text, v.board.layout.confirm_text])
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = skip.get_global_rect().get_center()
		ev.global_position = ev.position
		v.get_viewport().push_input(ev, true)
	await v.wait(0.5)
	RenderingServer.force_draw()
	v.shot("b_skipped")
	var closed: bool = not asks.is_open() and player.hand.size() == HAND.size()
	for line in v.log_tail(2):
		v.note("log: " + line)
	v.note("RESULT %s" % ("ok" if opened and closed else "FAIL opened=%s closed=%s" % [opened, closed]))
