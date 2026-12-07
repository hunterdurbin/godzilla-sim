# One trigger gate; filters declared per printed ability

A card may print two automatic abilities with the same trigger condition and different keywords or conditions. EBP03-002 has <Awakening 4> on the opponent's turn and <Awakening 8> on yours, both on the counter phase. EPR-016 has one ability at the counter phase and one at the end phase. Future cards are expected to put <Awakening> and <Dominate> on one of two such abilities. Each printed ability triggers, enters standby and resolves on its own (10.6), and a keyword gates only the ability it is printed on. ADR 0004 kept one filter dict per method and rejected a dict per ability, because EBP03-002 was then the only card that needed it. With a second card and that expectation, the decision is reversed. hunterdurbin/godzilla-sim-issue-tracker#112 records the grilling, with its row numbers.

Two changes follow, and they are made together.

**The declaration is per printed ability.** A script puts `const <METHOD>_ABILITIES := [ {...}, ... ]` directly above the method it gates. Each dict is one printed ability, in printed order. No const means one ability with no filter. The card body learns which ability triggered from `ctx.ability`, the index into that list. The method still has one body, because Godot can't declare new virtuals per ability. Godot 4.6 rejects user-defined annotations (`@trigger(...)` gives "Unrecognized annotation"). A class-level `const` is the closest form the parser type-checks, and `Script.get_script_constant_map()` reads it, in exported builds too. A doc-comment tag parsed by codegen was rejected, because nothing type-checks it. The registry validates every declaration against a per-method key table when it caches the script: unknown keys, keys on a method that can't read them, and condition keywords on non-automatic methods. A headless check runs the same validation over every script. Under the old dict, an unknown key and a key on the wrong method were ignored silently.

**One module decides whether an ability triggers.** `TriggerGate.matches(card, event)` returns the printed abilities of the event's method that trigger. `TriggerGate.applies(card, event)` answers the same question for the query and protection virtuals that declare filters. Callers describe what happened in a `TriggerEvent`, including the turn player as the caller's view sees it (live for the dispatcher, counter-view-aware for queries), and the gate evaluates every declared key generically. The gate checks, in this order:
1. the static keys;
2. the condition keywords (<Dominate>, <Awakening N>) against the master's zone, at trigger time only, as ADR 0004 decided;
3. once per turn, against the activation record;
4. lose abilities (ADR 0002): the note is recorded only when the ability would otherwise have triggered;
5. the card's `ability_applies` hook, for the conditions only game state can answer, such as EPR-016's "if you do".

Each matched ability becomes its own standby entry. Before this, the answer was spread across a dispatcher override, nine one-line filter wrappers, about fourteen `passes_*` functions and per-collector code. About thirteen collectors honoured only the condition keywords and ignored every other key, and the keyword and lose-abilities gate was rewritten in each of four consecutive PRs.

**Considered options:**
- **A gate that also walks the board (watchers by area):** gives the most leverage per collector, but it fixes one scan order and changes the order-choice prompt. Walking the board stays in the dispatcher.
- **A ports-and-adapters `World` interface for the gate's dependencies:** most of its methods had one adapter, and the registry already has a test seam. The gate takes `GameState`, the registry and the queries directly, plus two callables: the lose-abilities note and the context factory.
- **Reading both the old and new declaration forms during migration:** rejected. All 130 scripts are converted in one mechanical slice.

**Consequences:**
- This supersedes ADR 0004's Consequences on filter shape: the one dict per method, and the per-turn `{"own_turn": N, "opponent_turn": M}` <Awakening> form, which is removed. ADR 0004's decision itself stands, and the gate is now where it lives.
- `once_per_turn` works on any automatic method, not only Rage changes. Its key keeps the saved `"id:method"` format for the first ability.
- Because the turn arrives in the event, a counter view can't mislead a keyword. Keywords stay restricted to automatic abilities because the rules say so, not as a workaround (hunterdurbin/godzilla-sim-issue-tracker#96).
- Only the event factories read the live turn or phase, and a check keeps `current_player_id`, `current_phase` and the master scan out of the gate.
- A new filter key is one row in the gate's key table plus one clause.
