class_name TriggerMatch
extends RefCounted

## One printed ability TriggerGate.matches found triggering (ADR 0006;
## hunterdurbin/godzilla-sim-issue-tracker#112 row 17). The dispatcher builds
## one StandbyEntry from each (10.6; row 4). The declaration itself never
## leaves the gate.

## Index of the ability in its method's declaration list (0 when there is one).
var ability: int = 0
## The automatic method it plays ("on_enter", …; StandbyEntry.method).
var method: String = ""
## The context its body runs with; ctx.ability == ability.
var ctx: EffectContext
## Non-empty when the ability "can only activate once per turn": the key
## CheckTiming records when it plays the entry (StandbyEntry.once_per_turn_key).
var once_per_turn_key: String = ""
## The condition keywords its declaration gated it with (TriggerGate step 2):
## "awakening" N and / or "dominate" true, {} for none. Shown on its ability
## resolution entry (StandbyEntry.keywords; GameLog.ability_resolved).
var keywords: Dictionary = {}
## An increase watcher on its own Rage: one standby entry per point of the
## increase (Q381: "each time 【Rage】 increases … resolve them one at a time").
var per_step: bool = false
