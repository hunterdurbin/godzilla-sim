extends RefCounted
## An optional deck search is asked first, on the real board
## (hunterdurbin/godzilla-sim-issue-tracker#418), seat 0's main phase:
##   A  an Evolve: the choice panel asks, the deck search stays shut; a click
##      on "Don't evolve" leaves the deck as it is;
##   B  the same Evolve by controller: the cursor lands on Search, A opens the
##      deck search, Skip shuffles;
##   C  an Evolve into the monster's zone: the question gives the reason; down
##      and A decline it, Search opens a search with nothing to pick;
##   D  EBP04-072 Sanda ("you may search your deck"): asked, then declined.
## Read the RESULT line. SCENARIO_LOCALE=en|ja, SCENARIO_MOBILE=1.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/search_question.gd <shots>

const LARVA := "ESD02-007"
const SANDA := "EBP04-072"
const PLAYED := "ESD01-005"

var _v: Node
var _failed: PackedStringArray = []
var _shuffles := 0


func run(v: Node) -> void:
	_v = v
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	await v.until_turn(0)
	v.h.events.card_flight.connect(func(flight: Dictionary) -> void:
		if flight[CardFlight.KEY_CAUSE] == CardFlight.CAUSE_DECK_SHUFFLE:
			_shuffles += 1)
	var player: PlayerState = v.gs.players[0]
	var zone: int = 1 if player.monster_zone != 2 else 2
	v.ed.add_to_zone(0, zone, v.ed.mint_card(LARVA), true)
	v.ed.add_to_deck(0, v.ed.mint_card("ESD02-010"), 0)
	await v.wait(0.5)

	# --- A: mouse, declined ---
	var deck := _deck_ids()
	v.h.perform_evolution(0, zone) # not awaited: the prompts wait
	await _asked("a_evolve_question")
	_click(v.board.choice_panel.buttons[1])
	await v.wait(0.5)
	_expect(not v.board.deck_search_overlay.visible, "A: declining opened the search")
	_expect(_deck_ids() == deck and _shuffles == 0, "A: declining touched the deck")

	# --- B: controller, agreed ---
	v.h.perform_evolution(0, zone)
	await v.wait(0.4)
	await _pad(JOY_BUTTON_DPAD_LEFT) # wakes the pad
	await _asked("b_pad_on_search")
	_expect(_cursor() == "choice_0", "B: the pad landed on %s" % _cursor())
	await _pad(JOY_BUTTON_A)
	await v.wait(1.0)
	v.shot("b2_search_open")
	_expect(v.board.deck_search_overlay.visible, "B: Search did not open the deck search")
	v.board.deck_search_skip.pressed.emit()
	await v.wait(0.5)
	_expect(_shuffles == 1, "B: the skipped search shuffled %d times" % _shuffles)

	# --- C: a refused zone, by controller ---
	var refused: int = player.monster_zone - 1
	player.push_zone_card(refused, v.ed.mint_card(LARVA))
	v.h.perform_evolution(0, refused)
	await _asked("c_refused_zone_question")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await v.wait(0.3)
	v.shot("c2_pad_on_dont_evolve")
	_expect(_cursor() == "choice_1", "C: down went to %s" % _cursor())
	await _pad(JOY_BUTTON_A)
	await v.wait(0.5)
	_expect(_shuffles == 1 and not v.board.asks.is_open(), "C: declining shuffled or left the question open")
	v.h.perform_evolution(0, refused)
	await v.wait(0.6)
	_click(v.board.choice_panel.buttons[0])
	await v.wait(1.0)
	v.shot("c3_refused_zone_search")
	_expect(v.board.deck_search_overlay.visible, "C: Search did not open the deck search")
	v.board.deck_search_skip.pressed.emit()
	await v.wait(0.5)
	_expect(_shuffles == 2, "C: the search did not shuffle")
	player.zones[refused].clear()

	# --- D: "you may search your deck" ---
	v.ed.add_to_zone(0, 4, v.ed.mint_card(SANDA), true)
	await v.wait(0.4)
	v.gs.current_player_id = 1 # Sanda watches on the opponent's turn
	v.h.dispatcher.trigger_battle_card_played(1, v.ed.mint_card(PLAYED), 2, true)
	v.h.check_timing.resolve() # not awaited: the prompt waits
	await _asked("d_may_search_question")
	_click(v.board.choice_panel.buttons[1])
	await v.wait(0.5)
	_expect(_shuffles == 2 and not v.board.deck_search_overlay.visible, "D: declining searched")
	for line in v.log_tail(3):
		v.note("log: " + line)
	v.note("RESULT %s" % ("ok" if _failed.is_empty() else "FAIL " + "; ".join(_failed)))


## The question is on screen and no deck card is.
func _asked(label: String) -> void:
	await _v.wait(0.6)
	RenderingServer.force_draw() # macOS stops drawing a covered window
	_v.shot(label)
	var buttons: Array = _v.board.choice_panel.buttons
	_expect(buttons.size() == 2, "%s: %d options" % [label, buttons.size()])
	_expect(not _v.board.deck_search_overlay.visible, "%s: the deck search is open" % label)
	if buttons.size() == 2:
		_v.note("%s: '%s' [%s | %s]" % [label,
				(_v.board.choice_panel.control().get_node("ChoiceInner/ChoiceHeader") as Label).text,
				buttons[0].text, buttons[1].text])


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_failed.append(what)


func _deck_ids() -> Array:
	return _v.gs.players[0].main_deck.map(func(card: Dictionary) -> String: return card["id"])


func _cursor() -> String:
	return str(_v.board.get_node("GamepadBoardNav")._element)


func _click(button: Button) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = button.get_global_rect().get_center()
		ev.global_position = ev.position
		_v.get_viewport().push_input(ev, true)


func _pad(button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _v.wait(0.12)
