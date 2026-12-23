class_name DestructionEngine
extends EffectModule

## Card destruction: the single destroy operation (destroy), the
## protection/replacement checks (can_be_destroyed,
## protects_card_from_destruction, on_would_be_destroyed), the effect-driven
## zone and strategy destruction flows, and the destroy logging.
##
## Who destroys: an EFFECT destroy is the effect controller's
## (CheckTiming.effect_controller_id, the card code running now); Crush and
## Overload are rules (-1) whatever scope is open. The "caused_by_opponent"
## gates (protection, replacement, on_destroy) and the destroy log line judge
## that cause — never the player whose ability happens to be resolving
## (CheckTiming.active_player_id): a hook the engine runs outside
## CheckTiming.run_effect has none, and a nested one would lend the innermost
## ability's player (hunterdurbin/godzilla-sim-issue-tracker#49).


## Why a battle card is being destroyed. The cause is destroy()'s only
## behaviour switch:
##   EFFECT   — a card effect's <Destroy>.
##   CRUSH    — the crush rule action (11.3; <Destroy> per 11.3.3).
##   OVERLOAD — a card placed onto an occupied zone (11.5; <Destroy> per
##              11.5.1). Happens at placement, not at the check timing
##              (11.1.2.2): a known deviation,
##              docs/adr/0001-overload-at-placement.md.
enum Cause { EFFECT, CRUSH, OVERLOAD }


## Target prompts: destroy_zone_target(s), their _among variants,
## destroy_chosen_zone and destroy_zones_within_rank_budget offer every
## battle card the effect's own conditions allow, cards that cannot be
## destroyed included, and leave protection to the destroy itself
## (_can_destroy_card): a protected pick destroys nothing, and only then is
## the protecting card noted. Q804 (EBP05-040): "Q: Can you choose a card
## that “cannot be destroyed” as a target for a destroy effect? A: Yes, you
## may choose." Q228 (EBP01-052, EBP01-075, EBP01-080), Q377 (FC01-006),
## Q473 (EBP03-053) and Q606 (EBP04-048, EBP04-085) answer the same; JA
## Q228: 「破壊されない状態のカードを、破壊する効果であえて選択することはできますか？」
## 「はい、選択することはできます。」 (hunterdurbin/godzilla-sim-issue-tracker#322)
##
## True while such a prompt is open (is_destroy_target_prompt_open): each
## zone it offers is a card the pick would <Destroy>, so a chooser that wants
## the destroy to land asks can_destroy_card (the pure query; nothing is
## noted) of each — the bot does
## (BotZonePicker.prefer_destroyable). It lives here, not on the prompt
## request, so the PlayerInput port and its RPC adapters stay unchanged: the
## engine awaits one prompt at a time, and each EffectHandler (a KAIJU
## rollout's scratch one too) has its own. Also true during the All Together
## board prompt before the zone (_pick_target_refs' choose_opponent): the
## board pick is part of choosing the card. Never set around
## destroy_zone_and_adjacent, whose pick is a zone, not a card. Set and
## restored by _open_target_prompt / _close_target_prompt only.
var _destroy_target_prompt_open: bool = false


func is_destroy_target_prompt_open() -> bool:
	## Whether a destroy's target prompt is open (_destroy_target_prompt_open).
	return _destroy_target_prompt_open


func _open_target_prompt() -> bool:
	## Mark a destroy target prompt open; returns the previous value for
	## _close_target_prompt, so a nested prompt never drops an outer one's.
	var saved := _destroy_target_prompt_open
	_destroy_target_prompt_open = true
	return saved


func _close_target_prompt(saved: bool) -> void:
	_destroy_target_prompt_open = saved


## What one destroy() did to one zone.
class Outcome:
	extends RefCounted
	## The top card that left the zone; {} when nothing happened (empty zone,
	## or an effect destroy stopped by protection).
	var card: Dictionary = {}
	## A replacement effect moved the card to the deck bottom instead: it left
	## the zone but was not destroyed.
	var replaced: bool = false




func destroy(target: PlayerState, zone_idx: int, cause: Cause) -> Outcome:
	## Destroy the battle card on top of target's zone `zone_idx` — the one
	## destroy operation behind effect <Destroy>, crush (11.3) and overload
	## (11.5). The cause decides:
	##   - protection (can_be_destroyed / protects_card_from_destruction):
	##     EFFECT only — every protecting card is worded "by your opponent's
	##     effects". A protected card is left in place ({} outcome).
	##   - replacement (on_would_be_destroyed): every cause. The top card goes
	##     to the deck bottom instead and is not destroyed; cards stacked under
	##     it go to the discard (not "destroyed", 5.12.1.1).
	##   - <Revenge>: EFFECT and CRUSH, never OVERLOAD (12.7.2). Only the top
	##     card's: Q807 "Q: If a card with 【Revenge】 is stacked underneath another
	##     card, and the top card is destroyed by an effect or by a monster’s
	##     movement, does the 【Revenge】 of the card underneath activate? A: No,
	##     it does not." Q812 "Q: If a battle card is played into a zone
	##     containing a card with 【Revenge】 and the original card is destroyed,
	##     does 【Revenge】 activate? A: No, it does not activate. [...] It is
	##     destroyed as part of rule-based processing due to overlapping battle
	##     cards." (That is OVERLOAD.)
	##   - on_destroy: an entry for CRUSH and OVERLOAD; EFFECT resolves it on
	##     the spot (_destroy_by_effect).
	## The zone-card-destroyed watchers (ally / opponent) fire for every
	## cause: Crush and Overload are <Destroy> (11.3.3, 11.5.1).
	## Otherwise the stack goes to the discard and the top card counts as
	## destroyed this turn. Either way the card leaves through LeaveZone, which
	## submits its leave-play for every cause.
	## The card leaves through LeaveZone (its own change finish: the
	## flights, the leave-play); then the destroy settles (ChangeFinish, a
	## Change.destroy; ADR 0013): its line (the crush line, the overload
	## line, or an EFFECT's destroy line), its signal (GameEvents.battle_card_crushed
	## for a CRUSH, EffectHandler.card_destroyed for an EFFECT), then the
	## destroy reports above. A replaced card instead logs
	## GameLog.would_be_destroyed with the leave and the replacement
	## (GameLog.destroy_replacement) under it, any cause (_replace_destroy,
	## which owns that log scope); an EFFECT still signals card_destroyed;
	## nothing is reported.
	## GameEvents.passive_applied for the protecting card
	## (destroy_protection) or the replaced one (destroy_replacement).
	## A destroy never crushes (the kind table: a crush destroys through it).
	## Synchronous and never prompts: nothing resolves here — the abilities
	## it triggers enter standby (CheckTiming) for the next check timing.
	var out := Outcome.new()
	var top_card := target.get_zone_top_card(zone_idx)
	if top_card.is_empty():
		return out
	var cause_player_id := _cause_player(cause)
	if cause == Cause.EFFECT and not _can_destroy_card(target, top_card, cause_player_id):
		return out
	out.card = top_card
	# The card leaves the zone either way (LeaveZone submits its leave-play,
	# an area-changing trigger whatever the cause, replaced or not, 10.6.4):
	# to the deck bottom when a replacement effect applies (hunterdurbin/godzilla-sim-issue-tracker#35 row 13), to
	# the discard pile otherwise.
	out.replaced = _applies_destroy_replacement(target, top_card, cause_player_id)
	if out.replaced:
		check_timing.note_passive_applied(target.player_id, top_card, GameEvents.PASSIVE_DESTROY_REPLACEMENT)
		_replace_destroy(target, zone_idx, top_card, cause)
		return out
	leave_zone.leave(target.player_id, zone_idx, LeaveZone.Destination.DISCARD, _FLIGHT_BY[cause])
	target.cards_destroyed_this_turn.append(top_card)
	# Automatic abilities enter standby (10.6.2) and resolve at the next check
	# timing (10.4.3): the destroy reports (ChangeFinish._report_destroy).
	# Crush (11.3.3) and Overload (11.5.1, 5.12.1.1) are <Destroy> too: the
	# card's own on_destroy and every "whenever … is <Destroy>" watcher fire
	# for all three causes. EFFECT resolves on_destroy on the spot instead
	# (_destroy_by_effect).
	change_finish.settle(ChangeFinish.Change.destroy(target.player_id, top_card, zone_idx, cause, false,
			_destroy_line(target.player_id, zone_idx, top_card, cause, cause_player_id)))
	return out


func _destroy_line(target_player_id: int, zone_idx: int, top_card: Dictionary, cause: Cause,
		cause_player_id: int) -> Dictionary:
	## A destroy's line: Crush and Overload have their own (the Play action's
	## entry, announced first, holds an Overload's: CauseScope.announce_action);
	## an EFFECT's names the destroying effect's controller and card (the
	## effect controller scope) — no controller, no line ({}).
	var card_id: String = top_card.get("id", "")
	match cause:
		Cause.CRUSH:
			return GameLog.battle_card_crushed(card_id, target_player_id, zone_idx)
		Cause.OVERLOAD:
			return GameLog.battle_card_overloaded(card_id, target_player_id, zone_idx)
	if cause_player_id < 0:
		return {}
	return GameLog.effect_destroyed_card(cause_player_id, check_timing.effect_controller_card.get("id", ""),
			target_player_id, zone_idx, card_id)


## The card flight each cause flies as (CardFlight; ADR 0012), to the
## card's real destination (LeaveZone): a replaced destroy flies to the deck.
const _FLIGHT_BY: Dictionary[Cause, String] = {
	Cause.EFFECT: CardFlight.CAUSE_DESTROY, Cause.CRUSH: CardFlight.CAUSE_CRUSH,
	Cause.OVERLOAD: CardFlight.CAUSE_OVERLOAD,
}

const _WOULD_BE_BY: Dictionary[Cause, String] = {
	Cause.EFFECT: GameLog.WOULD_BE_DESTROYED, Cause.CRUSH: GameLog.WOULD_BE_CRUSHED,
	Cause.OVERLOAD: GameLog.WOULD_BE_OVERLOADED,
}


func _replace_destroy(target: PlayerState, zone_idx: int, top_card: Dictionary, cause: Cause) -> void:
	## `top_card`'s own replacement effect applies to its destroy (10.2.1.3;
	## the only <Destroy> replacement the engine runs, _applies_destroy_replacement,
	## is the top card's on_would_be_destroyed): the card goes to the deck bottom instead
	## (LeaveZone; the cards under it to the discard pile). Logged as two
	## levels (hunterdurbin/godzilla-sim-issue-tracker#123 row 28): the
	## "would be …" entry, and under it the lines of the move and the
	## replacement entry naming the replacing card (here the card itself); abilities the move triggers
	## (leave-play) are under it too. The scope is this operation's, not
	## the change finish's (settle opens none, ADR 0013): each piece settles
	## on its own — the "would be …" line (before the leave's write, so it
	## names the card in its zone), then, inside that entry's log scope, the
	## leave and the replacement line; the replaced destroy itself (an
	## EFFECT's card_destroyed signal) settles after the scope closes.
	var card_id: String = top_card.get("id", "")
	change_finish.settle(ChangeFinish.Change.replaced_destroy_line(target.player_id, top_card, zone_idx, cause,
			GameLog.would_be_destroyed(card_id, target.player_id, zone_idx, _WOULD_BE_BY[cause])))
	var scope_eid := h.log_scope.push_last_entry()
	# The move is the replacement effect's, whatever caused the destroy (a
	# Crush or Overload names no controller): the line for the cards under it
	# names the replacing card and its owner, not the card code open around
	# the destroy (docs/adr/0008; hunterdurbin/godzilla-sim-issue-tracker#141).
	var saved := check_timing.open_controller(target.player_id, top_card)
	leave_zone.leave(target.player_id, zone_idx, LeaveZone.Destination.DECK_BOTTOM, _FLIGHT_BY[cause])
	check_timing.close_controller(saved)
	change_finish.settle(ChangeFinish.Change.replaced_destroy_line(target.player_id, top_card, zone_idx, cause,
			GameLog.destroy_replacement(card_id, card_id, target.player_id, zone_idx)))
	h.log_scope.pop(scope_eid)
	change_finish.settle(ChangeFinish.Change.destroy(target.player_id, top_card, zone_idx, cause, true, {}))


func _applies_destroy_replacement(target: PlayerState, top_card: Dictionary, cause_player_id: int) -> bool:
	## Run the top card's <Destroy> replacement effect (on_would_be_destroyed,
	## 10.2.1.3). Returns true when it replaced the destruction: the caller
	## then sends the card to the deck bottom instead (LeaveZone). The hook
	## may change the zone itself first (e.g. return the cards under it to
	## the hand); it never moves the top card.
	if not gate.applies(top_card, _destroy_event("on_would_be_destroyed", target.player_id, cause_player_id)):
		return false
	var effect := get_effect(top_card)
	if effect == null:
		return false
	# Card code: the replacing card's own scope (it may move cards itself).
	var saved := check_timing.open_controller(target.player_id, top_card)
	var replaced := effect.on_would_be_destroyed(_build_context(target.player_id, top_card))
	check_timing.close_controller(saved)
	return replaced




func destroy_zone_target(player_id: int, target: PlayerState, filter: Callable, prompt: String) -> Dictionary:
	## Let a player choose one of the target player's battle cards matching filter to destroy.
	## filter receives (card_data: Dictionary) -> bool for each zone's top card.
	## A card that cannot be destroyed is offered too
	## (_destroy_target_prompt_open, Q804); the destroy then stops at its
	## protection (can_be_destroyed), and on_would_be_destroyed replacement
	## effects apply.
	## Returns the destroyed card data, or empty dict if nothing was destroyed.
	var valid_zones: Array[int] = []
	for i in range(8):
		var zone_card := target.get_zone_top_card(i)
		if not zone_card.is_empty() and filter.call(zone_card):
			valid_zones.append(i)

	if valid_zones.is_empty():
		return {}

	var chosen: int = await _select_target_zone(player_id, target.player_id, valid_zones, prompt)
	if chosen < 0:
		return {}

	return await _destroy_one_by_effect(target, chosen)




func destroy_zone_targets(player_id: int, target: PlayerState, filter: Callable, count: int, prompt: String, up_to: bool = false) -> Array[Dictionary]:
	## Let a player choose multiple battle cards matching filter to destroy in
	## one batch (revenge deferred per 10.4.3 via destroy_zones).
	## Exact mode (up_to = false): the player must pick count zones, clamped to
	## the number of valid targets — cards that cannot be destroyed included
	## (_destroy_target_prompt_open, Q804): choosing one spares a destroyable
	## card. Up-to mode: 0..count, [] declines.
	## Returns the destroyed cards ([] when nothing was destroyed).
	var valid_zones: Array[int] = []
	for i in range(8):
		var zone_card := target.get_zone_top_card(i)
		if not zone_card.is_empty() and filter.call(zone_card):
			valid_zones.append(i)

	if valid_zones.is_empty() or count <= 0:
		return []

	var ask_count: int = count if up_to else mini(count, valid_zones.size())
	if ask_count == 1 or valid_zones.size() == 1:
		# Nothing to multi-select — the single-zone click prompt is better UX
		# than click + confirm (up-to declines via its allow_skip button).
		var zone: int = await _select_target_zone(player_id, target.player_id, valid_zones, prompt, up_to)
		if zone < 0:
			return []
		return await destroy_zones(target, [zone])

	var chosen: Array[int] = await _select_target_zones(player_id, target.player_id, valid_zones, ask_count, prompt, up_to)

	# Defensive re-validation (the UI/RPC layer validates too): membership,
	# dedupe, cap at the requested count.
	var cleaned: Array[int] = []
	for zi in chosen:
		if zi in valid_zones and zi not in cleaned:
			cleaned.append(zi)
	if cleaned.size() > ask_count:
		cleaned = cleaned.slice(0, ask_count)
	if cleaned.is_empty():
		return []
	return await destroy_zones(target, cleaned)




func destroy_zone_target_among(player_id: int, targets: Array[PlayerState], filter: Callable, prompt: String) -> Dictionary:
	## destroy_zone_target over several players' boards — a PICK_ANY target
	## pick over the opponent pool (docs/adr/0011;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 6): the card may
	## belong to any of `targets`. `filter` receives (card_data, owner_id).
	## Prompts choose_opponent (only while more than one board has a valid
	## card), then the zone; destroys as destroy_zone_target. Returns the
	## destroyed card, {} for none. One target (Head-to-head): exactly
	## destroy_zone_target.
	if targets.size() == 1:
		return await destroy_zone_target(player_id, targets[0], _filter_for(filter, targets[0].player_id), prompt)
	var refs := await _pick_target_refs(player_id, _target_zones_among(targets, filter), 1, prompt, false)
	if refs.is_empty():
		return {}
	return await _destroy_one_by_effect(game_state.players[refs[0].x], refs[0].y)


func destroy_zone_targets_among(player_id: int, targets: Array[PlayerState], filter: Callable, count: int, prompt: String, up_to: bool = false) -> Array[Dictionary]:
	## destroy_zone_targets over several players' boards — PICK_ANY: each card
	## picked may belong to any of `targets`, `count` in total (AT-6.2.3, JA
	## 「1枚ずつ合計3枚」; hunterdurbin/godzilla-sim-issue-tracker#211 row 6).
	## `filter` receives (card_data, owner_id). One pick at a time: the board
	## (choose_opponent, while more than one still has a valid card), then the
	## zone; the picks are destroyed in one batch, as destroy_zones (their
	## destroy abilities enter standby). Returns the destroyed cards. One
	## target (Head-to-head): exactly destroy_zone_targets.
	if targets.size() == 1:
		return await destroy_zone_targets(player_id, targets[0], _filter_for(filter, targets[0].player_id),
				count, prompt, up_to)
	var valid := _target_zones_among(targets, filter)
	var total: int = 0
	for pid: int in valid:
		total += (valid[pid] as Array).size()
	if total == 0 or count <= 0:
		return []
	var refs := await _pick_target_refs(player_id, valid, count if up_to else mini(count, total), prompt, up_to)
	if refs.is_empty():
		return []
	var batch := await _destroy_zone_refs_batch(refs)
	return batch["results"]


func _filter_for(filter: Callable, owner_id: int) -> Callable:
	## A (card_data, owner_id) filter as the one-board (card_data) filter of `owner_id`'s board.
	return func(card: Dictionary) -> bool: return filter.call(card, owner_id)


func _target_zones_among(targets: Array[PlayerState], filter: Callable) -> Dictionary:
	## player id -> the zones of that player's board holding a battle card
	## `filter` (card_data, owner_id) accepts, in `targets` order — cards that
	## cannot be destroyed included (_destroy_target_prompt_open, Q804).
	var valid: Dictionary = {}
	for target in targets:
		var zones: Array[int] = []
		for i in range(8):
			var zone_card := target.get_zone_top_card(i)
			if not zone_card.is_empty() and filter.call(zone_card, target.player_id):
				zones.append(i)
		valid[target.player_id] = zones
	return valid


func _pick_target_refs(player_id: int, valid: Dictionary, count: int, prompt: String, up_to: bool) -> Array[Vector2i]:
	## _pick_zone_refs as a destroy's target prompt
	## (_destroy_target_prompt_open), its board prompts included.
	var saved := _open_target_prompt()
	var refs := await _pick_zone_refs(player_id, valid, count, prompt, up_to)
	_close_target_prompt(saved)
	return refs


func _select_target_zone(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String,
		allow_skip: bool = false) -> int:
	## EffectHandler.select_zone_target as a destroy's target prompt
	## (_destroy_target_prompt_open).
	var saved := _open_target_prompt()
	var zone: int = await h.select_zone_target(player_id, target_player_id, valid_zones, prompt, allow_skip)
	_close_target_prompt(saved)
	return zone


func _select_target_zones(player_id: int, target_player_id: int, valid_zones: Array[int], count: int,
		prompt: String, up_to: bool, constraints: Dictionary = {}) -> Array[int]:
	## EffectHandler.select_zones_target as a destroy's target prompt
	## (_destroy_target_prompt_open).
	var saved := _open_target_prompt()
	var zones: Array[int] = await h.select_zones_target(player_id, target_player_id, valid_zones, count, prompt,
			up_to, constraints)
	_close_target_prompt(saved)
	return zones


func _pick_zone_refs(player_id: int, valid: Dictionary, count: int, prompt: String, up_to: bool) -> Array[Vector2i]:
	## Up to `count` (player, zone) picks from `valid` (player id -> zones),
	## one at a time: the board first (choose_opponent among the boards with a
	## zone left), then a zone on it. Up-to mode stops at a declined zone.
	## While it asks for the board it writes EffectHandler.target_board_pick
	## (each board's zones, the picks so far, `count`) for the board prompt
	## to light, and clears it once answered (presentation only).
	var refs: Array[Vector2i] = []
	while refs.size() < count:
		var boards: Array[int] = []
		for pid: int in valid:
			if not (valid[pid] as Array).is_empty():
				boards.append(pid)
		if boards.is_empty():
			break
		var by_board: Dictionary[int, Array] = {}
		for pid: int in boards:
			by_board[pid] = (valid[pid] as Array).duplicate()
		var shown := TargetBoardPick.new()
		shown.zones = by_board
		shown.picked = refs.duplicate()
		shown.count = count
		h.target_board_pick = shown
		var board: int = await choose_opponent(player_id, boards, prompt, PlayerInput.OpponentChoice.TARGET_BOARD)
		h.target_board_pick = null
		var zones: Array[int] = valid[board]
		var zone: int = await h.select_zone_target(player_id, board, zones, prompt, up_to)
		if zone not in zones:
			break
		refs.append(Vector2i(board, zone))
		zones.erase(zone)
	return refs




func destroy_zones_within_rank_budget(player_id: int, target: PlayerState, budget: int, prompt_fmt: String = "", filter: Callable = Callable()) -> Array[Dictionary]:
	## "<Destroy> any number of battle cards whose total ranks add up to
	## `budget` or less" (EBP04-024, ESD05-002). One multi-select prompt: the
	## player toggles cards on/off (each costs its effective field rank) and
	## confirms; the UI/bot/MP host keep the selected total within `budget`
	## (ZoneSelectConstraints). Confirming nothing declines. The confirmed
	## cards are destroyed together in one destroy_zones batch — a single
	## <Destroy> action (revenge etc. deferred per 10.4.3). `prompt_fmt` takes
	## the budget as its single %d (defaults to the shared rank-budget prompt);
	## `filter` (card_data) -> bool narrows the eligible cards further. A card
	## that cannot be destroyed is eligible too (_destroy_target_prompt_open,
	## Q804) and,
	## chosen, takes its rank from the budget: the total is of the cards
	## chosen, and choosing it destroys nothing.
	## Returns the destroyed cards ([] when none).
	if prompt_fmt.is_empty():
		prompt_fmt = tr("STR_EFF_DESTROY_RANK_BUDGET_FMT")
	var eligible: Array[int] = []
	var weights: Dictionary = {}
	for i in range(8):
		var zone_card := target.get_zone_top_card(i)
		if zone_card.is_empty():
			continue
		if filter.is_valid() and not filter.call(zone_card):
			continue
		var rank: int = queries.get_effective_field_rank(zone_card, target.player_id)
		if rank > budget:
			continue
		eligible.append(i)
		weights[i] = rank
	if eligible.is_empty():
		return []

	var constraints := ZoneSelectConstraints.rank_budget(weights, budget)
	var chosen: Array[int] = await _select_target_zones(
		player_id, target.player_id, eligible, eligible.size(), prompt_fmt % budget, true, constraints)

	# Defensive re-validation (the UI/RPC layer validates too): membership,
	# dedupe, and the budget — an over-budget answer destroys nothing.
	var picked: Array[int] = []
	for zi in chosen:
		if zi in eligible and zi not in picked:
			picked.append(zi)
	if picked.is_empty() or not ZoneSelectConstraints.is_valid(constraints, picked):
		return []
	return await destroy_zones(target, picked)




func destroy_chosen_zone(player_id: int, target: PlayerState, valid_zones: Array[int], prompt: String) -> Dictionary:
	## Let a player choose one zone from a pre-computed list to destroy.
	## Like destroy_zone_target but with pre-computed valid zones instead of a filter.
	## Offers cards that cannot be destroyed too (_destroy_target_prompt_open, Q804).
	## Returns the destroyed card data, or empty dict if nothing was destroyed.
	var offered: Array[int] = []
	for zi in valid_zones:
		if zi >= 0 and zi < 8 and target.zone_has_battle_card(zi):
			offered.append(zi)

	if offered.is_empty():
		return {}

	var chosen: int = await _select_target_zone(player_id, target.player_id, offered, prompt)
	if chosen < 0:
		return {}

	return await _destroy_one_by_effect(target, chosen)




func destroy_zones(target: PlayerState, zone_indices: Array[int]) -> Array[Dictionary]:
	## Destroy all occupied zones in the given list on the target player's board.
	## Respects can_be_destroyed and on_would_be_destroyed replacement effects
	## (those resolve immediately, mid-destruction).
	## Returns an array of the destroyed top cards (replaced cards included).
	## "When destroyed" automatic abilities (revenge, ally / opponent
	## zone-card-destroyed) enter standby as each card is destroyed and
	## resolve together at the next check timing (10.4.3).
	var batch := await _destroy_zones_batch(target, zone_indices)
	return batch["results"]




func destroy_zones_reporting_destroyed(target: PlayerState, zone_indices: Array[int]) -> Array[Dictionary]:
	## destroy_zones, but returns only the cards that were TRULY destroyed: a
	## card a replacement effect moved elsewhere is not included (tokens are).
	## For effects that count destructions ("If you <Destroy> 3", ESD05-005).
	## Triggers enter standby exactly as in destroy_zones.
	var batch := await _destroy_zones_batch(target, zone_indices)
	return batch["destroyed"]




func _destroy_zones_batch(target: PlayerState, zone_indices: Array[int]) -> Dictionary:
	## Destroy the zones; their abilities enter standby (nothing resolves).
	## Returns {"results": every destroyed-or-replaced top card,
	##          "destroyed": truly destroyed only}.
	## Zones whose card can't be destroyed are skipped (and not reported).
	var refs: Array[Vector2i] = []
	for zi in zone_indices:
		refs.append(Vector2i(target.player_id, zi))
	return await _destroy_zone_refs_batch(refs)


func _destroy_zone_refs_batch(refs: Array[Vector2i]) -> Dictionary:
	## _destroy_zones_batch over (player, zone) pairs — Vector2i(player_id,
	## zone_idx) — so one destroy can span both boards (4.4.5.2's zone 8
	## pair). The targets are the top cards when the destroy starts: a card
	## that lands in a later zone meanwhile (an on_destroy playing a copy,
	## EBP05-034, resolves at once) is not one of them.
	var results: Array[Dictionary] = []
	var destroyed: Array[Dictionary] = []
	var targets: Dictionary = {}
	for ref in refs:
		if ref.y >= 0 and ref.y < 8:
			targets[ref] = game_state.players[ref.x].get_zone_top_card(ref.y).get("id", "")
	for ref in refs:
		if not targets.has(ref):
			continue
		var target: PlayerState = game_state.players[ref.x]
		if target.get_zone_top_card(ref.y).get("id", "") != targets[ref]:
			continue
		var outcome: Outcome = await _destroy_by_effect(target, ref.y)
		if outcome.card.is_empty():
			continue
		results.append(outcome.card)
		if not outcome.replaced:
			destroyed.append(outcome.card)
	return {"results": results, "destroyed": destroyed}




func destroy_zone_and_adjacent(player_id: int, target: PlayerState, valid_zones: Array[int], prompt: String, whose: CardEnums.Whose, max_rank: int = -1) -> Array[Dictionary]:
	## Let a player choose one of `target`'s zones, then destroy the battle
	## cards in that zone and every zone adjacent to it (4.4.5.2, both
	## boards: the opponent's zone 8 is adjacent to yours) that belong to
	## `whose` — relative to `player_id`, the effect's controller. "All of
	## your opponent's battle cards in that zone and zones adjacent to it" is
	## OPPONENTS; ANY reaches your own zone 8 when their zone 8 is chosen.
	## If max_rank > 0, only cards of field rank <= max_rank are destroyed.
	## valid_zones controls which zones can be chosen (e.g. all 8, or column-restricted).
	## The targets are fixed before any is destroyed (Q523); each destroy is
	## destroy_zones' (protection, replacement, the "when destroyed"
	## abilities entering standby), on whichever board the card is.
	## Returns the array of destroyed card data.
	if valid_zones.is_empty():
		return []

	# The rank cap rides on the prompt request so the bot can score zones by
	# what would actually be destroyed.
	var chosen: int = await h.select_zone_target(player_id, target.player_id, valid_zones, prompt, false, "", max_rank)
	if chosen < 0:
		return []

	var affected: Array[Vector2i] = []
	for ref in zone_and_adjacent_refs(player_id, target.player_id, chosen, whose):
		var card := game_state.players[ref.x].get_zone_top_card(ref.y)
		if max_rank > 0 and (card.is_empty() or queries.get_effective_field_rank(card, ref.x) > max_rank):
			continue
		affected.append(ref)
	var batch := await _destroy_zone_refs_batch(affected)
	return batch["results"]


static func zone_and_adjacent_refs(player_id: int, target_player_id: int, zone_idx: int,
		whose: CardEnums.Whose) -> Array[Vector2i]:
	## The zones a destroy_zone_and_adjacent centred on `target_player_id`'s
	## `zone_idx` reaches for `player_id`'s effect: the zone, then its
	## adjacent zones (CardEffect.get_adjacent_zone_refs), kept to `whose`
	## boards. The adjacency is the pairwise geometry between `player_id` and
	## the target, the opponent the effect resolves against
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 9): their zone 8
	## reaches `player_id`'s zone 8 only, never a third player's. Shared with
	## the bot, which scores a pick by them.
	var refs: Array[Vector2i] = []
	for ref: Vector2i in [Vector2i(target_player_id, zone_idx)] \
			+ CardEffect.get_adjacent_zone_refs(target_player_id, zone_idx, [player_id] as Array[int]):
		match whose:
			CardEnums.Whose.OPPONENTS:
				if ref.x == player_id:
					continue
			CardEnums.Whose.YOURS:
				if ref.x != player_id:
					continue
		refs.append(ref)
	return refs




func can_destroy_card(target: PlayerState, card_data: Dictionary) -> bool:
	## Whether no destroy protection stops the effect controller's effect
	## (CheckTiming.effect_controller_id) destroying this card now (see
	## _destruction_protector). A pure query: nothing is noted.
	return _destruction_protector(target, card_data, check_timing.effect_controller_id).is_empty()




func _cause_player(cause: Cause) -> int:
	## Who destroys: the effect controller for EFFECT; -1 for a rule — Crush
	## (11.3.3) and Overload (11.5.1) are rule actions, even inside an
	## effect's scope. Q471 (EBP03-052): "Q: If this card is destroyed when
	## your monster is countered or moved by an opponent’s effect, does its
	## “destroyed by an effect” ability trigger? A: No, it does not."
	return check_timing.effect_controller_id if cause == Cause.EFFECT else -1


func _destroy_event(method_name: String, master_id: int, cause_player_id: int) -> TriggerEvent:
	## The live event of a destroy protection / replacement query for a card
	## of `master_id`'s, destroyed by `cause_player_id`'s effect (-1 for a
	## rule: Crush and Overload match no "caused_by_opponent").
	return _live_event(method_name).for_master(master_id).caused_by(cause_player_id)




func _can_destroy_card(target: PlayerState, card_data: Dictionary, cause_player_id: int) -> bool:
	## Whether an effect destroying this card now may destroy it. A
	## protecting card is noted and logged (CheckTiming.note_passive_stopped
	## destroy_protection): it stopped the destroy. Target prompts do not
	## ask (_destroy_target_prompt_open).
	var protector := _destruction_protector(target, card_data, cause_player_id)
	if protector.is_empty():
		return true
	check_timing.note_passive_stopped(target.player_id, protector, GameEvents.PASSIVE_DESTROY_PROTECTION)
	return false


func _destruction_protector(target: PlayerState, card_data: Dictionary, cause_player_id: int) -> Dictionary:
	## The card whose effect keeps `cause_player_id`'s effect from destroying
	## this card now,
	## or {}: the card's own can_be_destroyed, else any of the owner's active
	## cards (monster, battle zones, strategy zones) whose
	## `protects_card_from_destruction` returns true.
	## `card_data` may be a battle card (zone_idx 0-7) or a strategy card
	## (zone_idx -1 since strategies don't sit in numbered zones).
	var effect := get_effect(card_data)
	if effect and gate.applies(card_data, _destroy_event("can_be_destroyed", target.player_id, cause_player_id)):
		var ctx := _build_context(target.player_id, card_data)
		# The destroying card, for protection worded by source type
		# ("by your opponent's monster card effects", EBP05-040).
		ctx.metadata["destroy_source_card"] = check_timing.effect_controller_card if cause_player_id >= 0 else {}
		if not effect.can_be_destroyed(ctx):
			return card_data

	var card_id: String = card_data.get("id", "")
	var zone_idx: int = -1
	for i in range(8):
		if target.get_zone_top_card(i).get("id", "") == card_id:
			zone_idx = i
			break

	var protects := _destroy_event("protects_card_from_destruction", target.player_id, cause_player_id)
	if gate.applies(target.current_monster, protects):
		var m_effect := get_effect(target.current_monster)
		if m_effect and m_effect.protects_card_from_destruction(
				_build_context(target.player_id, target.current_monster), card_data, zone_idx):
			return target.current_monster
	for i in range(8):
		var zc := target.get_zone_top_card(i)
		if not gate.applies(zc, protects):
			continue
		var ze := get_effect(zc)
		if ze and ze.protects_card_from_destruction(
				_build_context(target.player_id, zc), card_data, zone_idx):
			return zc
	for sz_card in target.strategy_zones:
		if not gate.applies(sz_card, protects):
			continue
		var sz_effect := get_effect(sz_card)
		if sz_effect and sz_effect.protects_card_from_destruction(
				_build_context(target.player_id, sz_card), card_data, zone_idx):
			return sz_card
	return {}




func _destroy_by_effect(target: PlayerState, zone_idx: int) -> Outcome:
	## destroy() with cause EFFECT, plus the destroyed card's own on_destroy
	## hook (resolved on the spot).
	var outcome := destroy(target, zone_idx, Cause.EFFECT)
	if outcome.card.is_empty() or outcome.replaced:
		return outcome
	# "When this card is <Destroy> by your opponent's effect" (EBP05-034):
	# judged by the destroying effect's controller.
	var found := gate.matches(outcome.card,
			_destroy_event("on_destroy", target.player_id, check_timing.effect_controller_id))
	var d_effect := get_effect(outcome.card)
	for found_match: TriggerMatch in found:
		# Resolved on the spot: logged inside the ability destroying it.
		var eid := check_timing.open_ability_entry(target.player_id, outcome.card, "on_destroy",
				CheckTiming.CAUSE_OPEN, -1, found_match.keywords)
		# Its own code runs under its controller, not the destroying effect's.
		var saved := check_timing.open_controller(target.player_id, outcome.card)
		check_timing.note_effect_resolving(target.player_id, outcome.card)
		check_timing.note_ability_activated(target.player_id, found_match.once_per_turn_key)
		@warning_ignore("redundant_await")
		await d_effect.on_destroy(found_match.ctx, zone_idx)
		check_timing.close_controller(saved)
		check_timing.close_ability_entry(eid)
	return outcome




func _destroy_one_by_effect(target: PlayerState, zone_idx: int) -> Dictionary:
	## A single effect destroy (its abilities enter standby). Returns the
	## destroyed/replaced card, or {} when nothing was destroyed.
	var outcome: Outcome = await _destroy_by_effect(target, zone_idx)
	return outcome.card




func get_strategy_discard_interceptor(player_id: int) -> int:
	## Check if any zone card can intercept strategy discards (e.g. EBP02-012 in zone 8).
	## Returns the zone index (0-indexed) of the intercepting card, or -1 if none.
	var player := game_state.players[player_id]
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty():
			var effect := get_effect(zone_card)
			if effect and effect.can_intercept_strategy_discard(_build_context(player_id, zone_card)):
				return i
	return -1




func destroy_strategy_zone(player: PlayerState, zone_index: int) -> Dictionary:
	## Effect-driven destroy of a strategy card. Thin wrapper over
	## discard_strategy_from_zone that takes a PlayerState (ergonomic for card
	## scripts holding ctx.owner / ctx.opponent) and uses default options:
	## interceptor + banish_or_discard + strategy_discarded triggers, with
	## destruction-protection (EBP04-048) honored. Use this instead of raw
	## strategy_zones[i] = {} + discard_pile.append patterns.
	return await discard_strategy_from_zone(player.player_id, zone_index)




func discard_strategy_from_zone(player_id: int, zone_index: int, bypass_protection: bool = false,
		flight_cause: String = CardFlight.CAUSE_DESTROY, flight_group: int = -1) -> Dictionary:
	## Remove a strategy card from a strategy zone, applying replacement effects (10.2.1.3).
	## If an interceptor is active, stacks the card under it instead of discarding.
	## Logs where it went (GameLog.strategy_left).
	## The strategy_discarded abilities (not when intercepted) and the card's
	## own on_strategy_area_left enter standby.
	## When bypass_protection is true, skips the destruction-protection check —
	## set this for rule-driven moves (start phase discard, invasion-base destruction)
	## that aren't <Destroy> by an effect. Effect-driven destroys leave it false so
	## protectors like EBP04-048 (Little Godzilla) take effect.
	## Flies the card (CardFlight `flight_cause`, in `flight_group` when the
	## caller's operation sends several: the start-phase clear) to where it
	## went: the discard pile, or under the intercepting zone card.
	## Returns the removed card (empty dict if zone was already empty or protected).
	var player := game_state.players[player_id]
	var card: Dictionary = player.strategy_zones[zone_index]
	if card.is_empty():
		return {}
	if not bypass_protection and not _can_destroy_card(player, card, check_timing.effect_controller_id):
		return {}
	# Also drops any cards stacked under this strategy (e.g. EBP04-089's RAGE
	# markers): they never enter the discard pile; the only other under-stack
	# user (EBP03-013) never places real cards there.
	player.clear_strategy_zone(zone_index)

	var intercept_zone := get_strategy_discard_interceptor(player_id)
	var intercepted: bool = intercept_zone >= 0
	if intercepted:
		# Let the interceptor card opt out of the replacement (e.g. EBP02-012
		# Frozen Godzilla prompts the player). Default returns true so cards
		# without an override keep mandatory-replacement semantics.
		var interceptor_card: Dictionary = player.get_zone_top_card(intercept_zone)
		var effect := get_effect(interceptor_card)
		if effect:
			var saved := check_timing.open_controller(player_id, interceptor_card)
			@warning_ignore("redundant_await")
			intercepted = await effect.should_intercept_strategy_discard(
				_build_context(player_id, interceptor_card), card)
			check_timing.close_controller(saved)

	if intercepted:
		player.add_card_under_zone(intercept_zone, card)
	else:
		CardMover.banish_or_discard(player, [card])
	# One change finish (ChangeFinish, a Change.strategy_left): where it went
	# (GameLog.strategy_left), its flight (in the caller's group), the
	# strategy_discarded abilities — not when intercepted: it wasn't truly
	# discarded — and on_strategy_area_left (it left the strategy card area
	# either way), then the crush (a no-op: the interceptor's zone holds a
	# card, so it is not the monster's).
	change_finish.settle(ChangeFinish.Change.strategy_left(player_id, card, zone_index,
			LogPlace.location(player_id, LogPlace.AREA_ZONE, intercept_zone) if intercepted
					else LogPlace.location(player_id, LogPlace.AREA_DISCARD),
			flight_cause, not intercepted,
			GameLog.strategy_left(player_id, card.get("id", ""), intercept_zone if intercepted else -1), flight_group))
	return card




func destroy_base_strategies_on_invasion(to_zone: int) -> void:
	## Destroy all <Base> strategy cards when any monster invades into zones 6-8 (12.9.2).
	## Checks every player's strategy zones, in seat order: the <Base> text is
	## "When any monster card invades into zones 6–8, <Destroy> this card", so
	## at an All Together table every seat's
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	## Uses discard_strategy_from_zone for replacement effects.
	if to_zone < 6:
		return
	for pid in range(game_state.seat_count()):
		var player := game_state.players[pid]
		for i in range(player.strategy_zones.size() - 1, -1, -1):
			if not player.strategy_zones[i].is_empty() and queries.is_base_strategy(player.strategy_zones[i]):
				# Rule-driven invasion destruction (12.9.2) — bypass protection.
				await discard_strategy_from_zone(pid, i, true)
