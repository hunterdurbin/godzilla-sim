extends RefCounted
## An optional deck search is asked first, on the real board
## (hunterdurbin/godzilla-sim-issue-tracker#418), seat 0's main phase:
##   A  an Evolve: the choice panel asks, the deck search stays shut; a click
##      on "Don't evolve" leaves the deck as it is;
##   B  the same Evolve by controller: the cursor lands on Search, A opens the
##      deck search, Skip shuffles;
##   C  Evolves in the monster's zone, the card's own and an effect's: nothing
##      is asked, searched or shuffled, and the log reads "blocked";
##   D  EBP04-072 Sanda ("you may search your deck"): asked, then declined.
## Read the RESULT line. SCENARIO_LOCALE=en|ja, SCENARIO_MOBILE=1.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/search_question.gd <shots>

const LARVA := "ESD02-007"
const SANDA := "EBP04-072"
const PLAYED := "ESD01-005"
const EVOLVER := "EBP01-063"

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

	# --- C: a refused zone ---
	var refused: int = player.monster_zone - 1
	var larva: Dictionary = v.ed.mint_card(LARVA)
	player.push_zone_card(refused, larva)
	deck = _deck_ids()
	for by: Array in [[larva, "on_phase_start"], [v.ed.mint_card(EVOLVER), "on_enter"]]:
		var eid: int = v.h.check_timing.open_ability_entry(0, by[0], by[1])
		await v.h.perform_evolution(0, refused)
		v.h.check_timing.close_ability_entry(eid)
	await v.wait(0.5)
	_expect(not v.board.asks.is_open() and not v.board.deck_search_overlay.visible, "C: something was asked")
	_expect(_shuffles == 1 and _deck_ids() == deck, "C: the deck was touched")
	for line in v.log_tail(3):
		v.note("C log: " + line)
	for line: String in (await _replayed_log()).slice(-3):
		v.note("C replay: " + line)
	await _shot_log("c_refused_zone_log")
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
	_expect(_shuffles == 1 and not v.board.deck_search_overlay.visible, "D: declining searched")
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


## The recorded replay's log as the exported file and the replay viewer read it.
func _replayed_log() -> PackedStringArray:
	var recorder: ReplayRecorder = _v.board.session.replay_recorder
	recorder.on_state_changed()
	await _v.wait(0.2)
	var json: String = recorder.export_compressed().decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP) \
			.get_string_from_utf8()
	var tokens: Array = []
	for snap: Dictionary in JSON.parse_string(json)["snapshots"]:
		tokens.append_array(snap["log_lines"])
	return GameLog.render_plain_lines(tokens, 0)


## A shot with the log in view (a tray in the mobile layout).
func _shot_log(label: String) -> void:
	var tray: bool = _v.board.mobile.is_mobile_layout
	if tray:
		_v.board.mobile.trays.set_log_open(true)
	await _v.wait(0.6)
	RenderingServer.force_draw()
	_v.shot(label)
	if tray:
		_v.board.mobile.trays.set_log_open(false)
		await _v.wait(0.4)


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
