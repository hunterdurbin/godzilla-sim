extends GdUnitTestSuite

## EnterZone ends every entry, play and Move with one change finish (ADR
## 0013, hunterdurbin/godzilla-sim-issue-tracker#262): the write, then
## ChangeFinish.settle of a Change.enter / monster_play / strategy_play /
## zone_move, which runs log → card flight → signal → report → crush. The
## Play action's battle_card_played, monster_played and strategy_card_played
## now follow their log line (they used to come before it).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const FinishSpy := preload("res://tests/fixtures/change_finish_spy.gd")

const Source := EnterZone.Source
const MonsterSource := EnterZone.MonsterSource

const MONSTER_ZONE_IDX := 3  # p0's monster in zone 4
const ZONE := 5


## Records each crush the finish asks for (-1: every player) and crushes
## nothing.
class CrushTrace:
	extends CheckTiming
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		trace = into

	func crush_now(player_id: int = -1) -> Dictionary[int, DestructionEngine.Outcome]:
		trace.append("crush:%d" % player_id)
		var none: Dictionary[int, DestructionEngine.Outcome] = {}
		return none


## A session over p0 (`p0` merged into its options, the monster in zone 4)
## tracing log lines, card flights (with their group) and battle_card_played,
## with every operation's change finish spied on (FinishSpy, its reports on
## a ReportSpy: nothing really enters standby).
func _traced(p0: Dictionary = {}) -> Dictionary:
	var opts: Dictionary = {"monster_zone": MONSTER_ZONE_IDX + 1}
	opts.merge(p0)
	var state := States.make_state({"p0": opts})
	var s := States.make_session(state)
	s["state"] = state
	var handler: EffectHandler = s["effect_handler"]
	var trace: Array[String] = []
	var groups: Array[int] = []
	s["trace"] = trace
	s["groups"] = groups
	handler.log_message.connect(func(token: Dictionary) -> void:
		trace.append("log:%s" % token.get("type")))
	handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		groups.append(int(flight[CardFlight.KEY_GROUP]))
		trace.append("flight:%s" % flight[CardFlight.KEY_CAUSE]))
	handler.events.battle_card_played.connect(func(pid: int, card: Dictionary, zone: int) -> void:
		trace.append("signal:battle_card_played(%d,%s,%d)" % [pid, card.get("id"), zone]))
	handler.events.monster_played.connect(func(pid: int, old: Dictionary, new: Dictionary) -> void:
		trace.append("signal:monster_played(%d,%s,%s)" % [pid, old.get("id", ""), new.get("id")]))
	handler.events.strategy_card_played.connect(func(pid: int, card: Dictionary, idx: int) -> void:
		trace.append("signal:strategy_card_played(%d,%s,%d)" % [pid, card.get("id"), idx]))
	var finish_spy := FinishSpy.new(trace)
	finish_spy.wire(handler)
	finish_spy.dispatcher = FinishSpy.ReportSpy.new(trace)
	for module: EffectModule in [handler.enter_zone, handler.leave_zone, handler.destruction]:
		module.change_finish = finish_spy
	s["spy"] = finish_spy
	return s


func _teardown(s: Dictionary) -> void:
	(s["spy"] as FinishSpy).unwire()
	(s["action_handler"] as ActionHandler).teardown()
	(s["effect_handler"] as EffectHandler).teardown()


func test_the_play_action_logs_before_it_signals() -> void:
	var s := _traced()
	var handler: EffectHandler = s["effect_handler"]

	assert_bool(handler.enter_zone.enter(0, Cards.battle(1, 5000, "NEW"), ZONE, Source.HAND, false)).is_true()

	assert_array(s["trace"]).is_equal(["settle:ENTER", "log:played_battle", "flight:play_battle",
			"signal:battle_card_played(0,NEW,%d)" % ZONE, "report:enter(0,NEW,false,false)",
			"report:battle_card_played(0,NEW,%d,false)" % ZONE, "settled:ENTER"])
	_teardown(s)


func test_an_effect_play_from_the_deck_settles_its_entry() -> void:
	var s := _traced()
	var handler: EffectHandler = s["effect_handler"]
	var saved := handler.check_timing.open_controller(0, {"id": "SRC"})

	assert_bool(handler.enter_zone.enter(0, Cards.battle(1, 5000, "NEW"), ZONE, Source.DECK)).is_true()

	handler.check_timing.close_controller(saved)
	# An effect play signals nothing (battle_card_played is the Play action's).
	assert_array(s["trace"]).is_equal(["settle:ENTER", "log:effect_played_card", "flight:play_battle",
			"report:enter(0,NEW,true,false)", "report:battle_card_played(0,NEW,%d,true)" % ZONE, "settled:ENTER"])
	_teardown(s)


func test_an_effect_play_onto_a_stack_logs_first_and_settles_no_line() -> void:
	# Its line comes before the Overload, which nests under it
	# (_overload_logging_play_first); the entry's settle logs nothing more.
	var s := _traced({"zone_cards": {ZONE: Cards.battle(1, 5000, "OLD")}})
	var handler: EffectHandler = s["effect_handler"]
	var saved := handler.check_timing.open_controller(0, {"id": "SRC"})

	assert_bool(handler.enter_zone.enter(0, Cards.battle(1, 5000, "NEW"), ZONE, Source.DISCARD)).is_true()

	handler.check_timing.close_controller(saved)
	var trace: Array[String] = s["trace"]
	assert_str(trace[0] if not trace.is_empty() else "").is_equal("log:effect_played_card")
	assert_array(trace.slice(trace.find("settle:ENTER"))).is_equal(["settle:ENTER", "flight:play_battle",
			"report:enter(0,NEW,true,false)", "report:battle_card_played(0,NEW,%d,false)" % ZONE, "settled:ENTER"])
	assert_bool(trace.find("settled:DESTROY") < trace.find("settle:ENTER")).is_true()
	_teardown(s)


func test_evolve_announces_before_it_lands_and_settles_no_line() -> void:
	var s := _traced({"zone_cards": {ZONE: Cards.battle(1, 5000, "UNDER")}})
	var handler: EffectHandler = s["effect_handler"]
	var saved := handler.check_timing.open_controller(0, {"id": "SRC"})

	assert_bool(handler.enter_zone.enter(0, Cards.battle(2, 5000, "NEW"), ZONE, Source.EVOLUTION)).is_true()

	handler.check_timing.close_controller(saved)
	assert_array(s["trace"]).is_equal(["log:evolution", "settle:ENTER", "flight:play_battle",
			"report:enter(0,NEW,true,true)", "report:battle_card_played(0,NEW,%d,true)" % ZONE, "settled:ENTER"])
	_teardown(s)


func test_a_stack_from_under_a_strategy_card_settles_its_top_cards_entry() -> void:
	var s := _traced()
	var handler: EffectHandler = s["effect_handler"]
	var saved := handler.check_timing.open_controller(0, {"id": "SRC"})

	assert_bool(handler.enter_zone.enter_stack(0, [Cards.battle(1, 5000, "TOP"), Cards.battle(1, 5000, "UNDER")],
			ZONE, 1)).is_true()

	handler.check_timing.close_controller(saved)
	assert_array(s["trace"]).is_equal(["settle:ENTER", "log:effect_played_card", "flight:play_battle",
			"report:enter(0,TOP,true,false)", "report:battle_card_played(0,TOP,%d,false)" % ZONE, "settled:ENTER"])
	assert_array((s["state"] as GameState).players[0].zones[ZONE].map(func(c: Dictionary) -> String:
		return c.get("id"))).is_equal(["TOP", "UNDER"])
	_teardown(s)


func test_a_stack_moved_into_its_monsters_zone_crushes_after_its_report() -> void:
	var s := _traced({"zone_cards": {1: Cards.battle(1, 5000, "TOP")}})
	var handler: EffectHandler = s["effect_handler"]

	assert_bool(handler.enter_zone.move_stack(0, 1, MONSTER_ZONE_IDX)).is_true()

	var trace: Array[String] = s["trace"]
	assert_array(trace.slice(0, 4)).is_equal(["settle:ZONE_MOVE", "log:zone_card_moved", "flight:move",
			"report:zone_changed(0,TOP,1,%d)" % MONSTER_ZONE_IDX])
	# The crush (the move's last stage) destroys it: its leave and destroy
	# settle inside the move's settle.
	assert_array(trace.slice(4)).is_equal(["settle:LEAVE", "flight:crush",
			"report:leave_play(0,TOP,%d)" % MONSTER_ZONE_IDX, "settled:LEAVE", "settle:DESTROY",
			"log:battle_card_crushed", "report:on_destroy(0,TOP,%d)" % MONSTER_ZONE_IDX,
			"report:crush_and_revenge(0,TOP,true)", "report:zone_card_destroyed(0,TOP,%d)" % MONSTER_ZONE_IDX,
			"settled:DESTROY", "settled:ZONE_MOVE"])
	_teardown(s)


func test_a_card_put_under_another_settles_one_flight_group() -> void:
	var s := _traced({"zone_cards": {1: Cards.battle(1, 5000, "UNDER"), ZONE: Cards.battle(1, 5000, "HOST")}})
	var handler: EffectHandler = s["effect_handler"]
	var p0: PlayerState = (s["state"] as GameState).players[0]
	p0.push_zone_card(1, Cards.battle(1, 5000, "MOVED"))

	assert_bool(handler.enter_zone.move_under(0, 1, ZONE)).is_true()

	assert_array(s["trace"]).is_equal(["settle:ZONE_MOVE", "log:zone_card_moved", "flight:move",
			"flight:effect_discard", "report:zone_changed(0,MOVED,1,%d)" % ZONE, "settled:ZONE_MOVE"])
	var groups: Array[int] = s["groups"]
	assert_int(groups.size()).is_equal(2)
	if groups.size() == 2:
		assert_int(groups[1]).is_equal(groups[0])
	_teardown(s)


## The finish's crush stage traced instead of run (CrushTrace).
func _trace_crushes(s: Dictionary) -> void:
	(s["spy"] as FinishSpy).check_timing = CrushTrace.new(s["trace"])


func test_the_play_monster_action_logs_before_it_signals_and_crushes_nothing() -> void:
	var s := _traced({"current_monster": Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "OLD")})
	_trace_crushes(s)
	var handler: EffectHandler = s["effect_handler"]

	assert_bool(handler.enter_zone.play_monster(0, Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "NEW"),
			MonsterSource.HAND)).is_true()

	assert_array(s["trace"]).is_equal(["settle:MONSTER_PLAY", "log:played_monster", "flight:play_monster",
			"signal:monster_played(0,OLD,NEW)", "report:enter(0,NEW,false,false)", "report:monster_played(0,OLD,NEW,0)",
			"settled:MONSTER_PLAY"])
	_teardown(s)


func test_a_monster_deck_play_reports_against_the_discard_pile_before_its_enter() -> void:
	var played := Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "NEW")
	var s := _traced({"current_monster": Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "OLD"),
			"monster_deck": [played]})
	(s["state"] as GameState).players[0].add_cards_to_discard([Cards.battle(1, 5000, "D1")])
	_trace_crushes(s)
	var handler: EffectHandler = s["effect_handler"]

	assert_bool(handler.enter_zone.play_monster(0, played, MonsterSource.MONSTER_DECK)).is_true()

	assert_array(s["trace"]).is_equal(["settle:MONSTER_PLAY", "log:monster_deck_played", "flight:play_monster",
			"signal:monster_played(0,OLD,NEW)", "report:enter(0,NEW,true,false)", "report:monster_played(0,OLD,NEW,1)",
			"settled:MONSTER_PLAY"])
	_teardown(s)


func test_the_activate_action_logs_before_it_signals_and_crushes_nothing() -> void:
	var strategy := Cards.strategy(1, "STRAT")
	var s := _traced({"hand": [strategy]})
	_trace_crushes(s)
	var handler: EffectHandler = s["effect_handler"]

	assert_int(handler.enter_zone.play_strategy(0, strategy, Source.HAND, false)).is_equal(0)

	assert_array(s["trace"]).is_equal(["settle:STRATEGY_PLAY", "log:played_strategy", "flight:play_strategy",
			"signal:strategy_card_played(0,STRAT,0)", "report:enter(0,STRAT,false,false)", "settled:STRATEGY_PLAY"])
	_teardown(s)
