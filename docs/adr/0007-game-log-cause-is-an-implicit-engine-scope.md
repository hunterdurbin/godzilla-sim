---
status: proposed
---

# A log entry's cause comes from an implicit engine scope, not a parameter

The game log shows each log entry inside its cause: the player action or ability resolution that produced it (see GLOSSARY "Cause"). The engine keeps a cause scope. A player action or an ability resolution entry opens it, and every log entry emitted while it is open records it. When an automatic ability enters standby, its standby entry captures the scope open at that moment. When the ability resolves at check timing, that scope is reopened, so the ability shows inside the action or resolution whose effect made it trigger, not inside whatever was resolving just before. Rule actions take the scope of the resolution whose effect has just finished. That fits ADR 0005: crush runs after the operation reports.

The log is append-only, and entries keep the order they happened in. An ability inside its cause comes after that cause's own lines, because it resolves after the effect finishes. When the turn player resolves a sibling first at check timing, the ability still shows at its cause's depth and adds a "from …" caption naming the entry that triggered it. It is never moved up the log.

Rejected: **an explicit `cause` argument on every log call.** About 50 emit sites and every primitive that logs would have to thread it through. A card script that forgot it would show its lines at the wrong depth without any error. Card scripts only express intent (CLAUDE.md). Also rejected: **a fully causal tree that inserts rows above lines already shown.** It answers "why" better, but a live log that grows upward is hard to follow, and the extreme case went seven levels deep.

**Consequences:** an engine path that resolves an ability without going through the standby entry loses its cause and logs at the current scope. Something that resolves a stored callback later (a delayed or "until end of turn" effect) has to capture the scope itself.
