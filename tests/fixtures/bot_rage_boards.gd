extends RefCounted

## Boards for the bot's opponent-Rage hint suites (test_bot_ebp05_hints.gd,
## test_bot_rage_reduction_hints.gd): a wired BotPlayer on the bot's turn,
## and opponents whose <Opponent's Turn> abilities are on then — the EBP05-005
## <Dominate> Rage floor (3, 5.19.2.1) and EBP03-004's <Awakening4> reduction
## prevention (hunterdurbin/godzilla-sim-issue-tracker#92,
## hunterdurbin/godzilla-sim-issue-tracker#110).

const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const GODZILLA_005 := "EBP05-005" # <Opponent's Turn> <Dominate> Rage floor 3
const RAGE_GUARD_004 := "EBP03-004" # opponent's effects cannot reduce its Rage


## Bot is player 1 (BotPlayer default) and the turn player; player 0 is the
## opponent.
static func make_bot(bot_opts: Dictionary, opponent_opts: Dictionary = {}) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	bot.game_state = States.make_state({"current_player_id": 1, "p0": opponent_opts, "p1": bot_opts})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


## The opponent's EBP05-005 in zone 3: it dominates a bot monster in zones
## 1–3, so an effect of the bot's cannot take their Rage below 3.
## `monster` replaces the card (a hand-built one with its effect script).
static func floor_opp(rage: int, monster: Dictionary = {}) -> Dictionary:
	return {"current_monster": monster if not monster.is_empty() else Real.instance(GODZILLA_005),
		"monster_zone": 3, "rage": rage}


## The opponent's EBP03-004 in zone 4 (<Awakening4>): the bot's effects cannot
## reduce their Rage. `monster` as floor_opp.
static func guard_opp(rage: int = 4, monster: Dictionary = {}) -> Dictionary:
	return {"current_monster": monster if not monster.is_empty() else Real.instance(RAGE_GUARD_004),
		"monster_zone": 4, "rage": rage}
