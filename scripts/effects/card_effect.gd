class_name CardEffect
extends RefCounted

## Base class for card effect scripts. Override trigger methods to define card abilities.
## Effect scripts are stateless — all state comes from the EffectContext passed to each call.
## One instance serves every copy of the card for both players (EffectRegistry), so a
## script keeps no member state: an "until end of turn" modifier is
## EffectHandler.apply_lasting_modifier, per-copy state goes on the card dict
## (scripts/tools/check_card_lasting_state.py).
##
## # Declarative trigger filters
##
## A subclass declares when a filtered method's abilities trigger (or a query
## virtual is consulted), instead of early-return guards in the method body,
## with one class-level const per method, directly above it (only comment
## lines between): `<METHOD>_ABILITIES`, a list with one dict of filter keys
## per printed ability, in printed order (ADR 0006). TriggerGate is the one
## reader: EffectRegistry.get_abilities hands it the list, and the gate
## evaluates every key against the TriggerEvent the caller built. Each
## matching ability enters standby on its own; the body learns which one
## from ctx.ability (the index into the list).
##
## Shape:
##     const ON_RAGE_CHANGED_ABILITIES := [{"own_turn": true, "direction": "decrease"}]
##     func on_rage_changed(ctx: EffectContext, old_rage: int, new_rage: int) -> void:
##
##     const ON_PHASE_START_ABILITIES := [
##         {"phase": CardEnums.GamePhase.COUNTER, "own_turn": false, "awakening": 4},
##         {"phase": CardEnums.GamePhase.COUNTER, "own_turn": true, "awakening": 8},
##     ]
##     func on_phase_start(ctx: EffectContext, phase: CardEnums.GamePhase) -> void:
##
## No const = one unfiltered ability; a query virtual declares exactly one.
## The registry validates the declarations when it caches the script
## (TriggerGate.validate; scripts/tools/check_ability_declarations.py runs it
## over every script, with the placement rule).
##
## Which keys each method may declare, and the event field each reads, is the
## one table TriggerEvent.SUPPORTED_KEYS; a key a method can't read is a
## validation error, and a key whose event field its caller leaves unset never
## matches. Key meanings:
##   "own_turn":  bool — true = the master's turn; false = the opponent's turn.
##                Every automatic method and every query virtual; a query
##                reads the turn its caller's view sees (a counter view's
##                included, EffectQueries.in_counter_view).
##   "phase":     CardEnums.GamePhase — every automatic method.
##   "direction": "increase" | "decrease" | "both" (= no key) — on_rage_changed /
##                on_opponent_rage_changed. An on_rage_changed "increase"
##                watcher gets one standby entry per point (Q381).
##   "column":    "monster" — on_ally_zone_card_destroyed /
##                on_opponent_zone_card_destroyed; the destroyed zone is in the
##                master's monster column.
##   "card_type": "battle" | "strategy" | "monster" — on_hand_card_discarded;
##                the discarded card's type.
##   "played_from_deck": bool — on_battle_card_played; whether the played card
##                came from the deck.
##   "subject_trait": CardEnums.CardTrait — on_battle_card_played,
##                on_hand_card_discarded; the played / discarded card has the
##                trait (EBP05-024 "each time you play a battle card with
##                <《Godzilla》>"; EBP05-059 "a battle card with
##                <《Destoroyah》> is discarded").
##   "invaded_by_opponent": bool — on_invasion_observed; whose monster
##                invaded (true = the master's opponent's; false = the
##                master's own, EBP04-050 "whenever your monster card invades").
##   "played_from_hand": bool — on_enter; true = only when played from hand,
##                false = only when it entered by an effect (search /
##                evolution / discard / etc.).
##   "played_by_opponent": bool — on_battle_card_played; who played the card
##                (true = the master's opponent). Use it for "your opponent
##                plays..." wording instead of own_turn: opponents can play
##                cards on your turn via effects.
##   "returned_by_opponent": bool — on_card_returned_from_discard; who
##                returned the card (true = the master's opponent).
##   "caused_by_opponent": bool — on_discard_from_hand, on_hand_card_discarded
##                (EBP05-059), on_destroy (EBP05-034 "when this card is
##                <Destroy> by your opponent's effect"), can_be_destroyed,
##                protects_card_from_destruction, on_would_be_destroyed,
##                prevents_opponent_monster_move and prevents_rage_reduction:
##                which player's active effect caused the action (the effect
##                controller, docs/adr/0008). true = the opponent's effect (e.g.
##                EBP04-046 Rodan, EBP04-076 Godzilla's Dormancy, EBP01-075
##                Godzilla KOTM, EBP04-048 Little Godzilla, EBP03-004
##                Godzilla(2001)); false = the
##                master's own. Rules-based actions (Crush, Overload, no active
##                effect) match neither value.
##   "target_is_owner": bool — get_strategy_hand_rank_modifier; whose hand
##                holds the modified strategy. true = the master's own
##                (EBP04-068); false = the opponent's (EBP04-028, EBP04-066).
##   "source_card_type": "battle" | "strategy" | "monster" and "zone": int (1–8) —
##                on_opponent_draw; the drawing effect's card type and the zone
##                the watcher must be in, checked when the draw happens
##                (EBP05-046).
##   "reached_zone": int (1–8) — on_monster_reached_zone; the zone the monster
##                arrived in (EBP01-004 "when this card reaches zone 8").
##   "once_per_turn": bool — every automatic method; "this ability can only
##                activate once per turn" (EBP05-013): it does not trigger once
##                it has activated this turn, a pending copy ceases to exist
##                when another one activates (StandbyEntry.once_per_turn_key),
##                and a Rage increase gets one entry, not one per point.
##   "dominate": true — every automatic method: <Dominate> (12.10). The ability
##                triggers only while its master's monster is in the same zone
##                as, or ahead of, the opponent's; checked when the trigger
##                condition occurs (TriggerGate), never at resolution (10.6.7;
##                ADR 0004). The script does not re-check ctx.is_dominate()
##                (check_card_condition_keyword_gate.py). Continuous
##                <Dominate> abilities keep reading ctx.is_dominate().
##   "awakening": int N — every automatic method (on_* triggers and
##                can_play_from_discard_on_monster_played): <Awakening N>
##                (12.4.2), checked like "dominate"; the script does not
##                re-check ctx.is_awakening(N). Two abilities on one method
##                with different thresholds are two entries (EBP03-002).
##                Continuous <Awakening> abilities (modifiers, play-rank
##                reductions) keep reading ctx.is_awakening(N).
## An empty dict = that ability is unfiltered.


# --- Trigger methods (override in subclasses) ---

func on_enter(_ctx: EffectContext) -> void:
	## Called when this card enters play (battle card placed in zone, strategy played, monster played).
	pass


func on_when_invading(_ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	## Called on the monster card when it invades (once per zone advanced).
	pass


func when_invading_copy_variant(_ctx: EffectContext, _from_zone: int, _to_zone: int) -> String:
	## What makes this step's on_when_invading copy play differently from
	## the invasion's other steps' copies; "" when it plays alike. Copies
	## that agree resolve in step order with no order prompt (Q382, see
	## TriggerDispatcher.trigger_when_invading); a card whose
	## on_when_invading reads its zones or ctx.metadata (the step's crush)
	## returns what it reads. Read at the order prompt, after the step's
	## crush outcome is stamped. The prompt shows it next to the copy, so
	## return a short prompt text (PromptText) naming that step.
	return ""


func on_revenge(_ctx: EffectContext) -> void:
	## Called when this card is destroyed by an effect (<Revenge> / <Destroy>).
	pass


func on_crush(_ctx: EffectContext) -> void:
	## Called when this card is destroyed by the crush rule (monster advancing into its zone).
	pass


func on_discard_from_hand(_ctx: EffectContext) -> void:
	## Called when this card is discarded from hand (e.g., by gain rage or opponent effect).
	pass


func on_burst_discard(_ctx: EffectContext) -> void:
	## Called when this card is discarded by the Burst mechanic at end of turn.
	## The card is already in the discard pile when this triggers.
	pass


func on_rage_changed(_ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
	## Called on active cards when the owner's rage changes.
	## Covers "Whenever this card's <Rage> is increased" and similar triggers.
	pass


func on_opponent_rage_changed(_ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
	## Called on active cards when the opponent's rage changes.
	## Covers "When your opponent's <Rage> is increased" triggers.
	pass


func on_opponent_draw(_ctx: EffectContext, _count: int, _source_card: Dictionary) -> void:
	## Called when this card's master's opponent draws `_count` cards with a
	## card effect (EffectHandler.draw_cards). `_source_card` is the card
	## whose effect drew them. Rule draws (the draw phase, the end-phase draw)
	## do not trigger it. Declaration keys "source_card_type" and "zone"
	## (TriggerGate) state the trigger condition (EBP05-046:
	## "If this card is in zone 8 … with a battle card effect").
	pass


func on_monster_advance(_ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	## Called on active cards when the owner's monster advances, once per zone
	## (5.13.1). Covers "When / whenever this card advances" triggers. A
	## vertical move is no advance: see on_monster_reached_zone.
	pass


func on_monster_reached_zone(_ctx: EffectContext, _zone: int) -> void:
	## Called on active cards when the owner's monster arrives in a zone (1-8)
	## by a move: each step of an advance and a move straight to a zone
	## (MonsterMover.teleport), not a play onto a monster already there (Q222).
	## Covers "When this card reaches zone X" triggers (EC-9,
	## comprehensive_rules/edge-cases.md). Declaration key "reached_zone": X
	## (TriggerGate) states the trigger condition (EBP01-004).
	pass


func on_phase_start(_ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	## Called at the beginning of each phase on all active cards.
	## Covers "At the beginning of your counter/main/end phase" triggers.
	pass


func ability_applies(_ctx: EffectContext, _event: TriggerEvent, _ability: int) -> bool:
	## The card's own last say on whether printed ability `_ability` of
	## `_event.method` triggers (TriggerGate step 5, after its declared keys,
	## condition keywords, once-per-turn record and lose abilities passed).
	## Two uses only. (1) Armed delayed triggers ("If you do, … at the
	## beginning of <phase>": e.g. EPR-016, EBP01-012): an unarmed copy's
	## trigger does not exist, so it must not enter the standby batch /
	## pending-effects UI. Do NOT gate ordinary conditions (board state,
	## targets): those are
	## deliberately checked in the body at resolution time, because an
	## earlier pending effect in the same batch can make them true — a
	## trigger-time gate would wrongly drop the ability entirely. Condition
	## keywords (<Dominate>, <Awakening N>) are declared, not checked here
	## (ADR 0004). Only override when the arming event is completed and cannot
	## occur during the current batch; see scripts/effects/README.md
	## "Conditional triggers". MUST stay synchronous.
	## (2) A trigger-moment condition: checked AT the trigger, never
	## re-checked at resolution (EBP03-067: the 2-color check when the card
	## is discarded, before invasion movement/crush; branch on
	## `_event.method`). No official ruling fixes this timing; it is the
	## engine's reading of the card text. The card is already in the discard
	## pile then.
	## Direct-called by the gate on every ability it matches, so it is
	## intentionally absent from generate_trigger_map.sh METHODS.
	return true


func on_phase_end(_ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	## Called at the end of each phase on all active cards.
	pass


func on_monster_played(_ctx: EffectContext, _old_monster: Dictionary, _new_monster: Dictionary) -> void:
	## Called on active cards when the owner plays a monster card.
	## Covers "<Your Turn> When you play a monster card" triggers.
	pass


func on_battle_card_played(_ctx: EffectContext, _zone_index: int, _played_from_deck: bool = false) -> void:
	## Called on active cards (both players) when a battle card is played.
	## zone_index: 0-indexed zone where the card landed.
	## played_from_deck: true when the card was played directly from the deck (not from hand or discard).
	pass


func on_hand_card_discarded(_ctx: EffectContext, _discarded_card: Dictionary) -> void:
	## Called on ALL active cards when ANY card is discarded from the owner's hand.
	## Covers "Whenever you discard a battle card from hand" triggers.
	pass


func on_counter_success(_ctx: EffectContext) -> void:
	## Called on active cards when the defender successfully counters (CP >= threat).
	## Covers "When you counter the opponent's monster" triggers.
	pass


func on_self_countered(_ctx: EffectContext) -> void:
	## Called on the attacker's monster when it is successfully countered (CP >= threat).
	## Covers "When this card is successfully countered" triggers (e.g. EBP04-022).
	pass


func on_strategy_discarded(_ctx: EffectContext, _strategy_card: Dictionary) -> void:
	## Called on active cards when a strategy card is sent from a strategy zone to discard.
	## Covers "When a strategy card is sent to discard" triggers.
	pass


func on_strategy_area_left(_ctx: EffectContext) -> void:
	## Called on a strategy card itself when it leaves the strategy card area
	## for any reason — discarded at the start phase (7.2.3), destroyed,
	## intercepted (EBP02-012) or put under a battle card — "When this card
	## leaves the strategy card area" (EBP05-058). It resolves after the card
	## changed areas (10.6.7).
	pass


func on_invasion_observed(_ctx: EffectContext, _invading_player_id: int, _from_zone: int, _to_zone: int) -> void:
	## Called on ALL active cards for BOTH players when a monster invades.
	## Covers battle card reactions to invasion events (not the monster's own on_when_invading).
	pass


func on_discarded_for_invasion(_ctx: EffectContext) -> bool:
	## Called on a card after it is discarded for invasion cost.
	## Return true if this card plays itself from the discard pile.
	return false


# --- Replacement/prevention methods ---

func on_would_be_destroyed(_ctx: EffectContext) -> bool:
	## Called when this card would be destroyed. Return true to replace the destruction
	## (e.g., move to deck bottom instead). Returning true skips the normal destroy + revenge.
	return false


func can_be_destroyed(_ctx: EffectContext) -> bool:
	## Return false if this card cannot be destroyed by effects (conditional protection).
	## `ctx.metadata["destroy_source_card"]` is the card whose ability is
	## destroying it ({} = none), for protection worded by source type
	## (EBP05-040 "by your opponent's monster card effects").
	return true


func prevents_rage_reduction(_ctx: EffectContext) -> bool:
	## Return true if this card prevents the owner's Rage from being reduced.
	## Who reduces it is the effect controller (docs/adr/0008): declare
	## "caused_by_opponent" for "by your opponent's effects" (EBP03-004); a
	## rule (the 7.2.4 reset) matches neither value.
	## Declarable keys: own_turn, caused_by_opponent.
	return false


func get_rage_floor(_ctx: EffectContext) -> int:
	## "This card's <Rage> cannot be reduced below N" (EBP05-005): return N
	## while it applies, 0 otherwise. Asked of the Rage owner's active cards
	## (EffectQueries.get_rage_floor); RageMover.decrease never lowers Rage
	## below the highest floor. The start-phase reset (7.2) is not a decrease.
	return 0


func prevents_discard_return(_ctx: EffectContext, _source_card: Dictionary, _source_player_id: int) -> bool:
	## Return true if the owner's discard pile cannot be returned to their
	## deck by the effect of `_source_card`, controlled by `_source_player_id`
	## (EBP05-020: "by your opponent's battle card effects"). Asked of the
	## owner's active cards (EffectQueries.is_discard_return_prevented); the
	## "then shuffle" part still shuffles the deck.
	return false


func on_rage_reset(_ctx: EffectContext) -> int:
	## Called during start phase rage reset. Return the new rage value to override (0 = no override).
	## Used by EBP04-010: may discard 2 cards to set rage to 2 instead of 0.
	return 0


func protects_card_from_destruction(_ctx: EffectContext, _card_data: Dictionary, _zone_idx: int) -> bool:
	## Return true if this strategy card protects the given battle card from destruction.
	## Called on active strategy cards when checking if a zone card can be destroyed.
	return false


# --- Play restriction methods ---

func on_destroy(_ctx: EffectContext, _zone_idx: int) -> void:
	## Called when this card is <Destroy>: by an effect, crushed (11.3.3) or
	## overloaded (11.5.1). Not when a replacement effect moved it instead.
	## The declaration key "caused_by_opponent" gates it on the destroying
	## effect's controller (Crush and Overload match neither value).
	pass


func on_leave_play(_ctx: EffectContext, _zone_idx: int) -> void:
	## Called whenever this card leaves a zone for any reason: destroyed,
	## overloaded, banished, returned to hand/deck. Fires after on_destroy when
	## both apply. Use this for linked-card effects that need to react to any
	## removal (e.g. EBP04-067 + token).
	pass


func on_zone_changed(_ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	## Called when this card is moved between zones while remaining in play.
	pass


func area_change_still_applies(_ctx: EffectContext) -> bool:
	## Resolution-time gate for on_leave_play / on_zone_changed standby
	## entries. Return false when the ability has nothing left to do (rule
	## 10.6.3: an ability in standby that can't be played ceases to exist) —
	## it's dropped before the order prompt instead of showing as a no-op.
	## MUST stay synchronous.
	return true


func can_be_played(_ctx: EffectContext) -> bool:
	## Return false if this card has a play restriction that prevents it from being
	## played, by the Play action or by an effect (Q215): no zone is legal for it
	## then (EnterZone.rule_legal_zones).
	return true


func get_required_play_zones(_ctx: EffectContext) -> Array[int]:
	## Return a non-empty Array of allowed zone indices to restrict which zones this card
	## can be played in, by the Play action or by an effect (EnterZone.rule_legal_zones).
	## Empty array = no restriction (any valid zone allowed).
	return []


func apply_play_cost(_ctx: EffectContext, _zone_index: int) -> bool:
	## Called after a battle card is popped from hand but before placement.
	## Also called for monster cards with alternate play costs (zone_index = -1).
	## Override to prompt the player for an optional cost (e.g., discard a card).
	## Return whether the cost was paid; never re-check the play's rank here.
	## The engine decides what a decline means (PlayActions,
	## hunterdurbin/godzilla-sim-issue-tracker#333): a battle card still plays
	## when its rank fits without its own play-rank reduction
	## (RulesEngine.battle_rank_fits_without_own_reduction), else the play is
	## cancelled (card back to hand); an unpaid monster alternate cost cancels.
	## Contract for a battle card's optional cost: the card's own play-rank
	## modifier (get_play_rank_modifier_for_card on itself) must equal what
	## the cost pays for, and be nonzero only while the cost is payable — the
	## engine offers the play with it and drops exactly it on a decline
	## (EffectQueries.get_own_play_rank_modifier). EBP04-045: -2 only while
	## the hand holds a non-blue battle card to discard.
	## zone_index is the target zone (0-indexed), or -1 for monsters.
	return true


func can_play_as_monster(_ctx: EffectContext) -> bool:
	## Return true if this monster card can be played via an alternate play cost.
	## Checked in addition to normal rank/trait matching in get_playable_monsters.
	## Used by EBP04-012: playable when rank 2 Biollante is current monster.
	return false


# --- Modifier methods (override to alter stats) ---

func get_counter_power_modifier(_ctx: EffectContext) -> int:
	## Return additional counter power for this card (e.g., Awakening bonuses).
	## Called during counter phase calculation on battle cards in zones.
	return 0


func get_total_cp_modifier(_ctx: EffectContext) -> int:
	## Return a flat bonus to the player's total counter power ("add +N
	## counter power to your total"). Asked of strategy cards (EBP02-017)
	## and of the battle card on top of each zone (EBP05-022,
	## EffectQueries.get_zone_total_cp_modifiers) — never the card's own
	## counter power (that is get_counter_power_modifier).
	return 0


func get_field_cp_modifiers(_ctx: EffectContext) -> Dictionary:
	## Return {zone_index: cp_bonus} for bonuses this card grants to OTHER zones.
	## Called on both players' zone tops, monsters and strategy cards during
	## counter power calculation (EffectQueries.get_zone_cp_breakdown). An
	## int key is one of this card's owner's zones; a Vector2i(player_id,
	## zone_idx) key names any player's zone — the opponent's zone 8 that
	## get_adjacent_zone_refs reaches (4.4.5.2, EBP05-041).
	return {}


func get_threat_level_modifier(_ctx: EffectContext) -> int:
	## Return additional threat level for this monster card (e.g., conditional TL boosts).
	return 0


func get_variable_counter_power(_ctx: EffectContext) -> int:
	## Return this card's printed counter power X ("this card's counter power X
	## is equal to ..."). A variable BASE stat, not a modifier: never gated by
	## engagement, and reported in breakdowns even when 0.
	return 0


func get_variable_threat_level(_ctx: EffectContext) -> int:
	## Return this monster's printed threat level X. Variable base stat, not a
	## modifier (see get_variable_counter_power).
	return 0


func can_engage(_ctx: EffectContext) -> bool:
	## Return false if this battle card "does not engage" (its own condition,
	## e.g. EBP05-026). Read only in the counter phase of its master's turn
	## via EffectQueries.cannot_engage: its counter power is not added to the
	## total (5.16.1). Express the condition only.
	return true


func get_engagement_restriction(_ctx: EffectContext) -> int:
	## Return the max rank of opponent battle cards that cannot engage with this monster.
	## -1 means no restriction. E.g., 5 means opponent's rank 5 and lower cannot engage.
	## Queried on the attacker's monster during counter phase.
	return -1


func get_play_rank_modifier_for_card(_ctx: EffectContext, _target_card: Dictionary) -> int:
	## Return rank reduction (negative) for target_card when being played from hand.
	## Called on the card itself (self-modifier) and on active strategy cards.
	return 0


func stacks_on_play(_ctx: EffectContext, _zone_index: int) -> bool:
	## Return true if this card should stack on top of the existing card in the zone
	## instead of destroying it (overload). Used for cards like Godzilla Jr.
	return false


func get_hand_play_rank_modifier(_ctx: EffectContext, _card: Dictionary) -> int:
	## Rank adjustment this battle card, on top of one of its master's zones,
	## gives `_card` played from their hand (EBP05-023 Mothra(larva): -1 for
	## red Godzilla / Rodan battle cards). Asked of every zone top card by
	## EffectQueries.get_play_rank_breakdown. A card's rank change for
	## itself is get_play_rank_modifier_for_card instead.
	return 0


func can_play_ignoring_rank(_ctx: EffectContext) -> bool:
	## Return true while this card, in its master's hand, may be played
	## ignoring its rank ("If <condition>, you may play this card from your
	## hand ignoring its rank.", EBP05-060). Asked of the card itself by
	## EffectQueries.ignores_play_rank: RulesEngine skips the rank cost of the
	## Play / Activate action. Express the condition only.
	return false


func get_opponent_battle_hand_rank_modifier(_ctx: EffectContext, _card: Dictionary) -> int:
	## Rank adjustment this card gives `_card`, a battle card in its
	## master's opponent's hand (EBP05-065 "<Opponent's Turn> All battle
	## cards in your opponent's hand get +1 rank."). Asked of the opponent's
	## active cards by EffectQueries.get_play_rank_breakdown; a card played
	## from the hand is back to its printed rank once it is in a zone.
	return 0


func get_zone_play_rank_modifier(_ctx: EffectContext, _zone_index: int) -> int:
	## Return additional rank reduction (negative) when playing this card in a specific zone.
	## Unlike get_play_rank_modifier_for_card which applies globally, this is zone-specific.
	return 0


func prevents_opponent_invasion(_ctx: EffectContext) -> bool:
	## Return true if this card's presence prevents the opponent from invading.
	return false


func can_monster_advance(_ctx: EffectContext) -> bool:
	## Return false if this monster cannot advance during end phase.
	## Used by cards like Biollante Rose Form (EBP02-024, 025).
	return true


func can_monster_invade(_ctx: EffectContext) -> bool:
	## Return false if this monster's owner cannot invade.
	## Used by cards like Biollante Rose Form (EBP02-024, 025).
	return true


func get_counter_immunity_threshold(_ctx: EffectContext) -> int:
	## Return a CP threshold below which this monster cannot be countered.
	## If defender's total CP <= threshold, monster retreats but does NOT rank up.
	## Return 0 for no immunity. Used by EBP02-027.
	return 0


func prevents_counter(_ctx: EffectContext, _total_cp: int) -> bool:
	## Return true if this effect fully prevents the opponent from countering
	## the invader (no retreat, no rank up — counter just doesn't happen).
	## `total_cp` is the defender's effective counter power so prevention can be
	## CP-conditional (e.g. EBP04-014 prevents only when CP <= 30000).
	## Distinct from get_counter_immunity_threshold, which still retreats the
	## monster (i.e. "moves as though it were countered").
	return false


func get_opponent_zone_cp_modifiers(_ctx: EffectContext) -> Dictionary:
	## Return {zone_index: cp_bonus} for additive bonuses this card grants to
	## the OPPONENT's zones. A doubling is not a modifier query: it is a rule
	## 5.19.1 increase fixed when its effect is first applied
	## (EffectHandler.double_counter_power_for_turn).
	return {}


func get_opponent_doubled_zones(_ctx: EffectContext) -> Array[int]:
	## The opponent's zones this monster's "at the beginning of the counter
	## phase, double …" ability would double (rule 5.19.1) if it resolved now
	## — EBP02-029 (Biollante Plant Beast Form R4): "double the counter power
	## of all of your opponent's battle cards in the same column as this
	## card". Its trigger body applies the doubling to these zones
	## (EffectHandler.double_counter_power_for_turn); EffectQueries only reads
	## this to PROJECT the increase in a counter view before that counter
	## phase begins (bots, board labels), at the zone's value so far.
	return []


func blocks_opponent_strategy_plays(_ctx: EffectContext) -> bool:
	## Return true if this card prevents the opponent from playing strategy cards.
	## Used by EBP02-070.
	return false


func can_intercept_strategy_discard(_ctx: EffectContext) -> bool:
	## Return true if this card can intercept strategy discards during start phase.
	## Intercepted strategies are placed under this card instead of going to discard.
	## Used by EBP02-012.
	return false


func should_intercept_strategy_discard(_ctx: EffectContext, _discarded_card: Dictionary) -> bool:
	## Hook for "may" intercept semantics. Called after can_intercept_strategy_discard
	## has selected this card as the interceptor; return false to let the strategy
	## proceed to the discard pile instead. Default true preserves mandatory
	## replacement. Async-capable so overrides may prompt the player.
	return true


func get_blocked_opponent_zones(_ctx: EffectContext) -> Array[int]:
	## Return opponent zone indices where the opponent cannot play battle cards.
	## Used by cards like SpaceGodzilla R3 (EBP02-055) for column blocking.
	return []


func get_extra_end_phase_advance(_ctx: EffectContext) -> int:
	## Return extra zones to advance during end phase advance.
	## Used by SpaceGodzilla R4 (EBP02-056) for Crystal-based extra advance.
	return 0


func get_opponent_field_rank_modifier(_ctx: EffectContext) -> int:
	## Return rank reduction (negative) for battle cards already in opponent's zones.
	## Different from get_play_rank_modifier_for_card which only affects cards being played.
	return 0


func can_play_from_discard_on_monster_played(_ctx: EffectContext) -> bool:
	## Return true if this card (in the discard pile) can play itself when a monster is played.
	return false


func is_discard_play_optional() -> bool:
	## Return true if playing from discard on monster played is a "may" ability.
	## When true, the player is prompted and can decline.
	return false


func can_replace_invasion_cost(_ctx: EffectContext) -> bool:
	## Return true if this monster can replace the invasion cost (hand discard)
	## with an alternative (e.g. milling from deck).
	return false


func get_invasion_advance_bonus(_ctx: EffectContext, _invasion_icon: int) -> int:
	## Return extra zones to advance during invasion, on top of the card's invasion_icon amount.
	## Called on the invading monster. Used by EBP04-007 (Godzilla 1962): +1 on Invade 1.
	return 0


func blocks_opponent_end_phase_draw(_ctx: EffectContext) -> bool:
	## Return true if this card prevents the opponent from drawing during end phase.
	## Used by EBP04-028 (Gigan R2), EBP04-030 (Modified Gigan).
	return false


func blocks_invade1_invasion_cost(_ctx: EffectContext) -> bool:
	## Return true if this card prevents the opponent from using invade1 cards as invasion cost.
	## Used by EBP04-029 (Gigan R3).
	return false


func can_be_advanced_by_opponent(_ctx: EffectContext) -> bool:
	## Return false if this monster card cannot be advanced by its owner's
	## opponent's effects (EBP05-012). Asked of the invading monster
	## (EffectQueries.is_opponent_advance_blocked) when an effect advances it
	## (MonsterMover.advance_monster_to_zone); retreats are not advances.
	return true


func can_be_moved(_ctx: EffectContext) -> bool:
	## Return false if this battle card cannot be moved to another zone
	## (EBP05-044: "This card does not move. (It can still be
	## <Destroy>.)"). Asked of a zone's top card (EffectQueries.can_zone_card_move)
	## by the Moves: EnterZone.move_stack / move_under and CardMover.swap_zones.
	return true


func hosts_play_on_top(_ctx: EffectContext, _card: Dictionary) -> bool:
	## Return true if `_card` may be played from its master's hand on top of
	## this battle card, ignoring its rank (EBP05-031 Baby Godzilla: "You can
	## play 《Little Godzilla》 battle cards from your hand by ignoring their
	## rank and placing them on top of this card."). Asked of a zone's top card
	## (EffectQueries.is_play_on_top_hosted): RulesEngine skips the rank cost
	## for that zone and EnterZone stacks the card instead of overloading.
	return false


func locked_opponent_strategy_rank(_ctx: EffectContext) -> int:
	## The original rank of the strategy cards the opponent cannot play from
	## their hand right now because of this card, or 0 when it locks none
	## (EBP05-045: its zone number on the opponent's turn while they have no
	## strategy in play). Card-specific sibling of
	## blocks_opponent_strategy_plays. The engine enforces it
	## (EffectQueries.is_opponent_strategy_card_blocked) and logs it at the
	## main-phase pass (EffectQueries.opponent_strategy_rank_locks;
	## hunterdurbin/godzilla-sim-issue-tracker#134), so it reads public state
	## only, without a hand card.
	return 0


func makes_lose_abilities(_ctx: EffectContext, _card: Dictionary) -> bool:
	## Return true while this card makes `_card` — a topmost monster card,
	## either player's — lose its abilities (GLOSSARY: Lose abilities;
	## EBP05-060 "<Opponent's Turn> Your monster card with <《Godzilla》>
	## loses its abilities."). Asked of both players' active cards by
	## EffectQueries.ability_remover, the one query behind every effect read
	## (EffectModule.get_effect / has_trigger, TriggerGate). Express the condition only;
	## it must not depend on `_card`'s own effect.
	return false


func prevents_opponent_monster_move(_ctx: EffectContext) -> bool:
	## Return true if this card prevents the opponent from moving this player's monster via effects.
	## Used by EBP04-076 (Godzilla's Dormancy base strategy).
	return false


func get_strategy_hand_rank_modifier(_ctx: EffectContext, _card: Dictionary, _target_player_id: int) -> int:
	## Return rank adjustment applied to a strategy card while it is in target_player_id's hand.
	## ctx.owner is the card applying the modifier. Use target_player_id to decide who is affected:
	##   target == ctx.owner.player_id → affects own strategies
	##   target != ctx.owner.player_id → affects opponent strategies
	##   always return a value → affects both
	return 0


func on_ally_zone_card_destroyed(_ctx: EffectContext, _destroyed_card: Dictionary, _zone_idx: int) -> void:
	## Called when one of this card's controller's battle cards is destroyed.
	## Used by EBP04-039 (Zilla): moves self to zone adjacent to own monster.
	pass


func on_opponent_zone_card_destroyed(_ctx: EffectContext, _destroyed_card: Dictionary, _zone_idx: int) -> void:
	## Called on the opponent of the player whose battle card was destroyed.
	## Used by EBP04-002 (Godzilla(2004)): triggers when opponent's card in same column is destroyed.
	pass


func on_card_returned_from_discard(_ctx: EffectContext, _card: Dictionary) -> void:
	## Called when the opponent returns a card from their discard pile to their hand.
	## Used by EBP04-073 (Gaira): if this is in zone 1, return own card from discard to hand.
	pass


# --- Property methods (override to declare card mechanics) ---

func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	## Return the categories of effects on this card (10.2).
	## Cards may have multiple effects spanning different categories.
	return []


func get_bot_tags() -> Array[String]:
	## Return strategic tags for bot AI decision-making.
	## Override in card scripts to declare what the effect does at a high level.
	## Supported tags:
	##   "destroys_zone"    — can destroy/remove opponent's battle card(s) from zones
	##   "draws_cards"      — draws cards into hand
	##   "boosts_cp"        — increases counter power (CP modifiers, buffs)
	##   "boosts_threat"    — increases threat level
	##   "disrupts_hand"    — forces opponent to discard from hand
	##   "blocks_zone"      — blocks opponent from playing in certain zones
	##   "blocks_invade"    — prevents opponent from invading
	##   "heals_deck"       — returns cards from discard to deck
	##   "searches_deck"    — searches deck for a specific card
	##   "advances_self"    — advances own monster (extra advance, etc.)
	##   "advances_opponent" — advances opponent's monster
	##   "weakens_opponent" — reduces opponent's CP, rank, or field presence
	##   "zone_dependent"   — effect requires being in a specific zone to activate
	##                        (override get_bot_preferred_zones to specify which zones)
	##   "mill_self"            — sends cards from own deck to own discard
	##   "mill_opponent"        — sends cards from opponent's deck to their discard
	##   "evolves"             — evolves a battle card (searches deck and stacks)
	##   "plays_from_discard"  — plays cards from the discard pile to the field
	##   "evolution"            — this card has Evolution and can be evolved into a stronger form
	##   "column_dependent_battle" — effect is stronger in the same column as opponent's battle card
	##   "column_dependent_monster" — effect depends on opponent's monster being in the same column
	##   "column_dependent_monster_self" — (monster or strategy card) effect reaches the opponent's battle cards in
	##                        own monster's column; the scorer counts destroy targets there
	##   "avoid_own_adjacent" — effect is harmful to own adjacent battle cards (place away from own cards)
	##   "retreats_opponent" — retreats/moves opponent's monster backward
	##   "plays_other_cards" — plays/creates additional cards (tokens, from hand, etc.) onto the field
	##   "wants_empty_hand" — pays off having 0 cards in hand at the owner's counter phase
	##                        (KAIJU builds a hand-dump line when one is on board or in hand)
	return []


func get_bot_preferred_zones() -> Array[int]:
	## Return 0-indexed zone indices where this card's effect works best.
	## Used with "zone_dependent" tag so the bot knows where to place the card.
	## E.g., a card that only activates in zones 6-8 returns [5, 6, 7].
	return []


func get_bot_destroy_max_rank(_owner: PlayerState, _opponent: PlayerState) -> int:
	## Return the maximum rank of cards this effect can destroy.
	## -1 means no rank restriction (can destroy any rank).
	## Override in effect scripts with rank-limited destroy effects.
	return -1


func get_bot_destroy_whose(_prompt: String) -> CardEnums.Whose:
	## Whose battle cards this card's destroy-zone-and-adjacent prompt
	## `_prompt` reaches (the `whose` it passes to
	## EffectHandler.destroy_zone_and_adjacent). The bot's zone pick counts
	## its own cards there as lost (ANY reaches the bot's own zone 8 from
	## the opponent's, 4.4.5.2; no card today).
	return CardEnums.Whose.OPPONENTS


func get_bot_max_advance_zone(_owner: PlayerState, _opponent: PlayerState) -> int:
	## Return the maximum zone this effect would advance a monster to.
	## -1 means no cap (advances relative to current position).
	## Used by bot to evaluate whether the advance has value at current game state.
	return -1


func get_bot_advance_reliability(_owner: PlayerState, _opponent: PlayerState) -> int:
	## Return how reliably this card advances the monster (0-100).
	## 100 = guaranteed, 50 = conditional/RNG, 0 = very unlikely.
	## May factor in current zone — e.g. a card that only works from zone 4+
	## is less reliable when the monster could be pushed back to zone 3.
	## Used by combo system to prefer reliable pieces.
	return 50


func get_bot_effect_costs() -> Array[Dictionary]:
	## Return the hand discard costs required for this card's effect to fire.
	## Each entry: {"card_type": CardEnums.CardType, "count": int}
	## Empty array = no discard cost. Used by combo system to verify effect
	## costs don't consume other combo pieces.
	return []


func bot_prefers_invasion_cost(_owner: PlayerState, _opponent: PlayerState, _cost_card: Dictionary, _effect_handler: EffectHandler = null) -> bool:
	## On the invading monster's effect: true when discarding `_cost_card`
	## from the hand as the invasion cost would make this effect fire (e.g.
	## EBP05-015/-017: "if you discarded a card with 《MINUS ZERO》 for this
	## invasion"). The bot prefers such a cost among the invade cards it
	## would otherwise pick (BotInvasion.invasion_cost_preference).
	## `_effect_handler` (the bot's) answers what the effect itself would ask
	## its queries, e.g. EBP05-015's field rank, EBP05-017's Rage floor.
	return false


func bot_can_fulfill_with_invasion_cost(_owner: PlayerState, _opponent: PlayerState, _cost_card: Dictionary) -> bool:
	## On the invading monster's effect: false when an invasion paid with
	## `_cost_card`, the cost the bot settled on, would not fire the ability
	## bot_can_fulfill_on_when_invading answered for, e.g. EBP01-007 with an
	## Invade 1 card and its battle card two zones ahead. A bot invading only
	## for that payoff then holds (BotInvasion._decide_invade).
	return true


func bot_wants_invasion(_owner: PlayerState, _opponent: PlayerState) -> bool:
	## On the invading monster's effect: true when invading this turn would
	## make an ability of it fire that is not a <When Invading> one (those
	## answer bot_can_fulfill_on_when_invading), e.g. EBP05-001's "if this
	## card invaded this turn". A bot whose playstyle would hold invades for
	## it (BotInvasion.has_invasion_payoff).
	return false


func get_bot_zone_cp_bonus(_owner: PlayerState, _opponent: PlayerState, _zone_idx: int, _effect_handler: EffectHandler = null) -> int:
	## The counter power this card would gain from its own effect if played
	## in own zone `_zone_idx` now, as of the owner's coming counter (e.g.
	## EBP05-044 Godzilla Tower's column bonuses). Non-zero anywhere → the
	## zone picker places the card where the bonus is largest.
	return 0


func bot_prefers_zone(_owner: PlayerState, _opponent: PlayerState, _zone_idx: int) -> bool:
	## True when this card's own effect works best from own zone `_zone_idx`
	## right now, for a reason other than counter power (that is
	## get_bot_zone_cp_bonus), e.g. EBP05-045 Gigan's zone number decides
	## which strategy rank it locks. The zone picker places it there (after a
	## counter-power bonus zone; the proactive zone-8 blocker still wins).
	return false


func get_bot_battle_play_destroys(_owner: PlayerState, _opponent: PlayerState, _zone_idx: int, _effect_handler: EffectHandler = null) -> int:
	## On an own in-play card: how many of the opponent's battle cards its
	## ability would destroy if its owner played a battle card in own zone
	## `_zone_idx` now (e.g. EBP02-073 Bloody Chainsaw: those in that zone's
	## column). Non-zero anywhere → the zone picker places any battle card
	## where it is largest.
	return 0


func get_bot_choice(_owner: PlayerState, _opponent: PlayerState, _card: Dictionary, _options: Array[String], _prompt: String, _effect_handler: EffectHandler = null) -> int:
	## The option this card's effect wants when its own resolving ability
	## asks its owner `select_choice` (`_card` is the instance resolving, as
	## CheckTiming.active_card), e.g. the yes/no of an optional cost. Answer
	## only the card's own prompt (match `_prompt`): any prompt the bot sees
	## while the ability resolves is asked. -1 = no opinion: the bot
	## scores what the options do (select_choice's `facts`). `_effect_handler` is the bot's, for a
	## choice that asks the query its effect asks (EBP05-035:
	## opponent_rage_reducible_now); null outside the bot.
	return -1


func get_bot_zone_target(_owner: PlayerState, _opponent: PlayerState, _card: Dictionary, _target_player_id: int, _valid_zones: Array[int], _prompt: String) -> int:
	## The zone this card's effect wants when its own resolving ability asks
	## its owner `select_zone_target` (one of `_valid_zones`, zones of player
	## `_target_player_id`; `_card` as in get_bot_choice), e.g. EBP05-056's
	## Rodan whose column holds the most opponent cards. Answer only the
	## card's own prompt (match `_prompt`). -1 = no opinion: the bot's zone
	## pickers answer.
	return -1


func bot_wants_hand_card(_owner: PlayerState, _opponent: PlayerState, _card: Dictionary, _prompt: String, _effect_handler: EffectHandler = null) -> bool:
	## Whether what the discard buys is worth a card, when this card's own
	## resolving ability asks its owner for an optional discard from hand
	## (`select_hand_card` with allow_skip; `_card` and `_effect_handler` as
	## in get_bot_choice), e.g. EBP03-034's "You may discard 1 strategy card".
	## Answer only the card's own prompt (match `_prompt`). true: the bot
	## picks as usual. false: it declines, unless a card it may discard would
	## play itself into an empty zone
	## (BotSelections.pick_triggering_discard) — so not for `take_hand_card`
	## or `choose_hand_card`, which discard nothing.
	return true


## Bot fulfill methods — per-trigger activation checks.
## Override in effect scripts to declare when a specific trigger can't fire.
## The bot checks these to skip tag scoring when no trigger can fulfill.
## All return true by default (assume can fulfill).


func bot_can_fulfill_on_enter(_owner: PlayerState, _opponent: PlayerState, _effect_handler: EffectHandler = null) -> bool:
	## `_effect_handler` as in bot_prefers_invasion_cost (e.g. EBP05-062's
	## Rage floor); null when the caller has none.
	return true


func bot_can_fulfill_on_when_invading(_owner: PlayerState, _opponent: PlayerState, _effect_handler: EffectHandler = null) -> bool:
	## `_effect_handler` as in bot_prefers_invasion_cost; null when the
	## caller has none.
	return true


func bot_can_fulfill_on_revenge(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_on_crush(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_on_discard_from_hand(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_on_burst_discard(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_on_rage_changed(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_on_opponent_rage_changed(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_on_monster_advance(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_on_phase_start(_owner: PlayerState, _opponent: PlayerState, _effect_handler: EffectHandler = null) -> bool:
	return true


func bot_can_fulfill_on_monster_played(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_on_invasion_observed(_owner: PlayerState, _opponent: PlayerState, _effect_handler: EffectHandler = null) -> bool:
	## `_effect_handler` as in bot_prefers_invasion_cost; null when the
	## caller has none.
	return true


func bot_can_fulfill_counter_power(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_field_cp(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_total_cp(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_threat_level(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func bot_can_fulfill_counter_success(_owner: PlayerState, _opponent: PlayerState) -> bool:
	return true


func get_burst_rank() -> int:
	## Return the burst rank (1-4) if this card has Burst. Return -1 for no burst.
	## Burst lets a monster card be played from an earlier rank but auto-discards next end phase.
	return -1


func is_base_strategy(card_data: Dictionary) -> bool:
	## Whether this strategy card has <Base> (12.9): exempt from the Start
	## Phase discard rule (7.2.3), destroyed when any monster invades into
	## zones 6-8 (12.9.2). The one source of truth is the card template's
	## `is_base` flag (CardUtils.is_base), which card scripts and the bot read
	## too — so scripts do not override this
	## (hunterdurbin/godzilla-sim-issue-tracker#103). An override is only for
	## a <Base> that depends on a condition, and must be allow-listed in
	## scripts/tools/check_card_base_source.py with its reason.
	return CardUtils.is_base(card_data)


func prevents_self_start_phase_discard(_ctx: EffectContext) -> bool:
	## Return true to exempt this strategy from the Start Phase discard rule (7.2.3)
	## without making it a <Base> card. Unlike Base, such cards are NOT destroyed by
	## invasion to zones 6-8 (12.9.2). Use for cards with custom anti-discard rule
	## text rather than the <Base> keyword.
	return false


# --- Zone utilities ---

func find_zone_of_card(ctx: EffectContext) -> int:
	## Find which zone (0-indexed) this card occupies on the owner's board.
	## Returns -1 if not found in any zone.
	var card_id: String = ctx.card_data.get("id", "")
	for i in range(8):
		if ctx.owner.get_zone_top_card(i).get("id", "") == card_id:
			return i
	return -1


func is_in_opponent_monster_column(ctx: EffectContext) -> bool:
	## "If this card is in the same column as your opponent's monster card"
	## (4.4.5.4): this card is on top of one of the owner's zones, and the
	## opponent's monster stands in a zone facing it (get_opponent_column_zones).
	## False when the card is not in a zone or the opponent has no monster on
	## the board (monster_zone 0). The column is the pairwise one with
	## ctx.opponent, the opponent the effect resolves against
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 9).
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return false
	var opp_monster_idx: int = ctx.opponent.monster_zone - 1
	return opp_monster_idx in get_opponent_column_zones(zone_idx)


# --- Bot hint utilities ---

static func opponent_rage_reducible_now(_owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler) -> bool:
	## For a bot hint (bot_can_fulfill_*, get_bot_choice, an invasion-cost
	## preference) whose effect reduces the opponent's Rage and resolves on
	## this turn: the reduction would lower it now — neither prevented
	## (EBP03-004) nor held at a Rage floor (EBP05-005; 5.19.2.1: 'If, for any
	## reason, this value can only be decreased down to a certain value, the
	## value is decreased until it reaches that value.') —
	## EffectQueries.get_reducible_rage_by_opponent, the cap RageMover
	## applies. Also right for "set to 0" (EBP03-079): set_to_zero is a
	## decrease by the difference through the same cap (5.19.3). Both
	## preventers are <Opponent's Turn> abilities: a hint for an effect that
	## may resolve on the other turn should not ask (EBP03-060). Without a
	## handler, the printed Rage.
	if effect_handler == null:
		return opponent.has_rage()
	## The reduction is the owner's effect: EffectHandler plans it as an
	## opponent's (get_reducible_rage_by_opponent), naming the controller
	## itself, so the answer is the same before and while card code runs.
	return effect_handler.queries.get_reducible_rage_by_opponent(opponent.player_id) > 0


static func has_legal_zone_facing_opponent_monster(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler) -> bool:
	## For the bot hint of a card whose <Enter> needs "the same column as your
	## opponent's monster card" (is_in_opponent_monster_column), asked before
	## a zone is picked: the card may be played into at least one own zone
	## facing it (4.4.5.4 is symmetric) — not our monster's zone, not a
	## blocked one (EffectHandler.legal_play_zones). Occupied zones count
	## (Overload). Without a handler, only that some zone faces it.
	var facing := get_opponent_column_zones(opponent.monster_zone - 1)
	if effect_handler == null:
		return not facing.is_empty()
	var legal := effect_handler.legal_play_zones(owner.player_id, {})
	return facing.any(func(zone_idx: int) -> bool: return zone_idx in legal)


# --- Monster stack utilities ---

static func monster_has_trait(player: PlayerState, trait_id: int) -> bool:
	## True if the player's current monster OR any card under it in the monster stack has the trait.
	if trait_id in player.current_monster.get("traits", []):
		return true
	for card in player.monster_stack:
		if trait_id in card.get("traits", []):
			return true
	return false


static func monster_stack_has_trait(player: PlayerState, trait_id: int) -> bool:
	## True if any card under the current monster (not the current monster itself) has the trait.
	## Use this for "If there is a card with <X> under this card" wording.
	for card in player.monster_stack:
		if trait_id in card.get("traits", []):
			return true
	return false


static func count_monster_stack_matching(player: PlayerState, filter: Callable) -> int:
	## Count cards in the monster stack (under the current monster) that match the filter predicate.
	var n: int = 0
	for card in player.monster_stack:
		if filter.call(card):
			n += 1
	return n


# --- Column utilities ---

static func get_adjacent_zone_refs(player_id: int, zone_idx: int, opponent_ids: Array[int]) -> Array[Vector2i]:
	## Every zone adjacent to `player_id`'s zone `zone_idx` (0-indexed), as
	## (player, zone) pairs: Vector2i(player_id, zone_idx). Rule 4.4.5.2:
	## "Zones that are "adjacent" means that they are either a player's pair
	## of zones that have zone numbers that differ by 1, a player's pair of
	## zones that are in front of or behind each other (4.4.5.1), or a
	## player's zone 8 and their opponent's zone 8." So zone 8 also reaches
	## the opponent's zone 8. The newer rule text beats the older rulings
	## Q128 and Q565 (docs/adr/0010-newer-rules-text-beats-older-rulings.md).
	## For "adjacent to this card/that zone" with no "your"/"opponent's"
	## restriction; get_adjacent_zones is the same player's zones only.
	## `opponent_ids`: the opponents the effect resolves against. Geometry
	## between players is pairwise (hunterdurbin/godzilla-sim-issue-tracker#211
	## row 9): `player_id` and each opponent X use the two-player layout, so
	## zone 8 reaches the zone 8 of every id listed — the one opponent at
	## Head-to-head, ctx.opponent for a resolved or named opponent, the
	## opponent pool's ids for an effect that reaches each opponent.
	## `player_id` itself in the list adds nothing.
	var refs: Array[Vector2i] = []
	for z in get_adjacent_zones(zone_idx):
		refs.append(Vector2i(player_id, z))
	if zone_idx == 7:
		for opponent_id in opponent_ids:
			if opponent_id >= 0 and opponent_id != player_id:
				refs.append(Vector2i(opponent_id, 7))
	return refs


static func get_adjacent_zones(zone_idx: int) -> Array[int]:
	## The SAME player's zones adjacent to zone_idx (0-indexed) — rule
	## 4.4.5.2 without its cross-board pair (zone 8 and the opponent's zone
	## 8). For texts that only reach "your" zones (or only the opponent's);
	## get_adjacent_zone_refs is the whole rule. Q805 (and Q565): "if this card
	## is in Zone 8, it refers to both Zones 3 and 7. If it is in Zone 1, it
	## refers only to Zone 2." Q815: "“Adjacent zones” are zones connected
	## horizontally or vertically. For example, Zone 7 is adjacent to Zones 4,
	## 6, and 8.
	## Back row: [1][2][3][4][5], Front row: [6][7][8]
	## Columns: 3+8, 4+7, 5+6
	match zone_idx:
		0: return [1]           # zone 1 → zone 2
		1: return [0, 2]        # zone 2 → zones 1, 3
		2: return [1, 3, 7]     # zone 3 → zones 2, 4, 8
		3: return [2, 4, 6]     # zone 4 → zones 3, 5, 7
		4: return [3, 5]        # zone 5 → zones 4, 6
		5: return [4, 6]        # zone 6 → zones 5, 7
		6: return [3, 5, 7]     # zone 7 → zones 4, 6, 8
		7: return [2, 6]        # zone 8 → zones 3, 7
	return []


static func get_column_zones(zone_idx: int) -> Array[int]:
	## Get this player's own zone indices in the same column as zone_idx.
	## Columns: 1=[0], 2=[1], 3=[2,7], 4=[3,6], 5=[4,5]
	match zone_idx:
		0: return [0]
		1: return [1]
		2: return [2, 7]
		3: return [3, 6]
		4: return [4, 5]
		5: return [4, 5]
		6: return [3, 6]
		7: return [2, 7]
	return []


static func get_opponent_column_zones(zone_idx: int) -> Array[int]:
	## Get the opponent's zone indices in the same column as the given zone.
	## Accounts for 180° board mirroring between players. Columns between
	## players are pairwise (4.4.5.4; hunterdurbin/godzilla-sim-issue-tracker#211
	## row 9; Q688/Q813: "“Same column” refers to zones aligned vertically. For
	## example, your Zones 3 and 8 correspond to your opponent’s Zones 8 and 3
	## as the same column."): every opponent faces you across this same
	## two-player layout, so
	## the indices hold for any opponent — read them on the board of the
	## opponent the effect resolves against (ctx.opponent once resolved or
	## named; get_opponent_column_zones_with_cards takes that board).
	## Columns: 1=[1], 2=[2], 3=[3,8], 4=[4,7], 5=[5,6]
	## Cross-board: your column 1 faces opponent's column 5, etc.
	match zone_idx:
		0: return [4, 5]   # zone 1 → opponent zones 5, 6
		1: return [3, 6]   # zone 2 → opponent zones 4, 7
		2: return [2, 7]   # zone 3 → opponent zones 3, 8
		3: return [1]      # zone 4 → opponent zone 2
		4: return [0]      # zone 5 → opponent zone 1
		5: return [0]      # zone 6 → opponent zone 1
		6: return [1]      # zone 7 → opponent zone 2
		7: return [2, 7]   # zone 8 → opponent zones 3, 8
	return []


static func get_opponent_column_zones_with_cards(opponent: PlayerState, zone_idx: int) -> Array[int]:
	## The opponent's zone indices in the same column as own zone `zone_idx`
	## (get_opponent_column_zones, 4.4.5.4) that hold a battle card.
	var out: Array[int] = []
	for zi in get_opponent_column_zones(zone_idx):
		if opponent.zone_has_battle_card(zi):
			out.append(zi)
	return out
