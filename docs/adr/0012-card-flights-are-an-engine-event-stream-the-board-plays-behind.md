---
status: accepted
---

# Card flights are an engine event stream the board plays behind the engine

Players could not follow game actions: a card simply appeared where the next state snapshot put it (hunterdurbin/godzilla-sim-issue-tracker#239). Every **card flight** (GLOSSARY) needs a cause (a crush, a destroy and an overload look different), the place it left and the place it lands. It also has to reach multiplayer clients, which only see state snapshots with log tokens and sound names piggybacked on them, and it has to reach replays.

The engine's zone-mutation primitives emit a **flight** event: the cards, where they come from, where they go, the cause, and the operation that groups them (rows 2, 10). Card scripts never emit one, because they never mutate zones. The host blanks hidden cards the same way it blanks them in log entries (row 9), sends flights in the state envelope next to the log and the sounds, and the replay recorder keeps them (row 14). The engine never waits for presentation (row 3). The board queues flights and plays them in order. A card in flight is hidden at its destination, and the count of the pile or rage stack it lands on is held, until it lands (row 11). A person's game action is never held. The queue speeds up to catch up (by backlog, and fully when a person acts). An automated seat still waits for a Quiet board (row 13, as amended below). Animation speed Off plays nothing (row 6).

**Amended 2026-12-23** (hunterdurbin/godzilla-sim-issue-tracker#256): Bots are input too: an automated seat waits for a Quiet board before each answer, capped at about 3 s; the engine still never waits. The board hands its GameSession a presentation gate (`PresentationGate`: the card flights and the turn toast, and any later one-off board effect with a duration; with turn alerts off there is no toast to wait for); without a board (the sims, the headless server, the tests) there is no gate and a bot never waits for one.

**Amended 2026-12-23** (hunterdurbin/godzilla-sim-issue-tracker#338, decisions Q178–Q181): "Game-action input waits for the queue to empty" is replaced: a person's game action is never held. The queue speeds up to catch up (by backlog, and fully when a person acts). An automated seat still waits for a Quiet board (#256 above, unchanged). The backlog speeds every group up by the groups waiting behind it, capped; a person's action while flights play sends everything queued to that cap, Showcases cut short, until the queue drains; the group playing with nothing behind it plays at the user's Animation speed, so the last card still visibly lands. Looking at the board stays live, as before.

**Considered options:**
- **Drive flights from the log tokens' origin and destination** (`LogPlaces`). Those tokens already reach clients and replays, already blank hidden cards, and come only from engine primitives. Rejected because the log folds or omits moves players should see (a deck refill, the cards under a monster, a hidden-to-hidden draw is only counted), and widening log entries to describe every move would change what the log says.
- **Diff state snapshots on the board.** Needs no engine work, but it cannot tell a crush from a destroy from an overload, and it cannot follow a replacement effect's redirect.
- **The engine awaits each flight**, the way it awaits `PlayerInput`. Rejected because it puts presentation timing into RulesEngine and TurnManager, and slows the headless server, the bot sim and the tests, which would all need a no-op presenter.
- **Render each flight group's following state snapshot when it lands**, so every number matches the cards. Rejected for now because the board reads live `PlayerState` in many places. Holding only the landing pile's count covers what players watch.

**Consequences:** A new zone-mutation primitive must emit a flight. A unit check fails when a flight cause has no animation kind. The board's numbers (CP, threat) can briefly lead the cards that are still flying. Replays recorded before this play without flights. Decided 2026-12-14 (hunterdurbin/godzilla-sim-issue-tracker#239).
