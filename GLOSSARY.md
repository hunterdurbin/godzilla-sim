# Godzilla TCG Sim

The game-rules language of the simulator: how card abilities, effects, and
their timing are named. Rule numbers refer to the official Comprehensive Rules
in `comprehensive_rules/`.

## Abilities and effects

**Effect**:
The actions an ability performs when it resolves, from start to finish, as one
uninterrupted unit.
_Avoid_: Action (for the whole effect), resolution step

**Written order**:
The order in which the parts of one effect resolve: the order the card text
states them, in both the English and the Japanese text. A player chooses that
order only where the text says so (as with options chosen from a list,
10.5.2.2.1.2).
_Avoid_: Resolution order (for one effect's parts), player-chosen order

**Automatic ability**:
An ability that triggers when its condition is fulfilled ("when destroyed",
"<Enter>", "<Revenge>", "if this card leaves its zone…"). It never interrupts
the effect that triggered it; it enters standby (10.6.2).
_Avoid_: Trigger effect, triggered effect, on-destroy effect

**Replacement effect**:
An effect worded "when (A) would happen, do (B) instead". It interrupts the
effect in progress at the moment (A) would happen, so (A) never happens
(10.2.1.3).
_Avoid_: Instead-trigger, prevention trigger

**Area-changing trigger**:
The condition of an automatic ability that triggers when a card moves to,
from, or between areas, such as leaving its zone or moving to another zone
(10.6.4).
_Avoid_: Leave-play effect, link trigger

**Printed ability**:
One ability as written on a card, with its own keywords and conditions. Two
printed abilities with the same trigger condition are two automatic abilities:
each triggers, enters standby and resolves on its own (10.6).
_Avoid_: Effect (for the ability), trigger (for the ability)

**Lose abilities**:
A card that has lost its abilities is treated as though all of its effect text
did not exist, for as long as the loss lasts. Keywords written in that text,
<Overlord> included, go with it; <Step N> is a printed value, not effect text,
and stays, as do the card's stats and traits. What its abilities already did keeps applying: a modifier an ability applied before the loss, such as "cannot be countered this turn", lasts its full duration, because it is an effect, not effect text. No official rule or ruling defines this yet (EBP05-060).
_Avoid_: Silence, blank, negate

**Dominate**:
A keyword that makes its ability active only while your invading monster is in
the same zone as, or ahead of, the opponent's (12.10.2). On an automatic
ability it decides whether the ability triggers. An ability already in standby
resolves even if Dominate stops holding (10.6.7). It gates only the printed
ability it is written on.
_Avoid_: Overwhelm

**Awakening**:
A keyword that makes its ability active only while your invading monster is in
zone N or beyond (12.4.2). Like Dominate, on an automatic ability it decides
whether the ability triggers, and an ability already in standby resolves even
if the monster falls back (10.6.7). Each printed ability carries its own
keywords: when a card has two abilities on the same trigger, each keyword gates
only the ability it is printed on.

## Timing

**Standby**:
The state of an automatic ability whose condition has been fulfilled but which
has not resolved yet. It still resolves even if its card has since changed
areas (10.6.7).
_Avoid_: Pending trigger, deferred effect, queue

**Effect controller**:
The player whose card's code is running now, with that card: the player an
ability's effect, a replacement effect or a hook the engine runs belongs to.
"By your opponent's effect" (a <Destroy>, a discard from the hand, a monster
move, a <Rage> reduction) asks whether the effect controller is the opponent; a rule action has
none (docs/adr/0008).
_Avoid_: Active player, resolving player (that is the innermost ability resolution, not the code doing it), cause (a log entry's)

**Check timing**:
The point after the current effect finishes when rule actions resolve first,
then abilities in standby resolve one at a time: the turn player picks one of
theirs while they have any, otherwise the non-turn player picks one of theirs
(at All Together, the next seat clockwise that has any);
rule actions are performed again after each ability (10.4.3).
_Avoid_: After the effect, resolution window

## Rule actions

**Rule action**:
A process the game rules perform on their own, with no player choosing it,
when its condition is met. Rule actions resolve at a check timing, before any
ability in standby (11.1, 10.4.3.1).
_Avoid_: State-based action, cleanup

**"Then,"**:
The card text at which an effect stops to perform rule actions once before it
goes on (5.20.1.1). Abilities those rule actions trigger still wait in standby
for the check timing after the effect.
_Avoid_: Afterwards, mid-effect check timing

**Interrupt rule action**:
A rule action performed the moment its condition is met, even in the middle
of an effect; the effect then continues. The turn player's are performed first
(11.1.2.1). Abilities it triggers still enter standby.
_Avoid_: Immediate rule, instant rule action

**Crush**:
The interrupt rule action that destroys a battle card in the same zone as its
master's monster (11.3). Only the top card of the zone's stack is in the zone
(Q163); a strategy card there is an illegal card (11.4), not crushed.
_Avoid_: Trample, squash

**Overload**:
The non-interrupt rule action that, when a zone holds more than one card not
in a stack, keeps the card placed last and destroys the rest. It is performed
only at a check timing and never triggers <Revenge> (11.5, 12.7.2).
_Avoid_: Replace, overwrite

**Destroy**:
Putting a card from a zone or strategy zone into its owner's discard pile. Effect destroys, Crush and Overload are all destroys (5.12.1.1); only an effect destroy is something "your opponent's effects" protection can stop.
_Avoid_: Kill, remove

## Zones and movement

**Public area**:
An area whose cards every player may see: the zones (4.4.7), the strategy zone, the invading monster zone, the discard pile and the resolution area (4.1.2).
_Avoid_: Open zone, visible area

**Hidden area**:
An area whose cards some player may not see: the deck, the monster deck zone and the hand, which only its owner sees (4.1.2). A card in one is named to another player only if an effect reveals it.
_Avoid_: Private area, secret zone

**Play**:
Placing a battle card on a zone from outside the field, or putting a token into existence in a zone (5.11.1, 5.11.4). Japanese 出現. Evolve is a play from the deck. "Whenever … plays a battle card" abilities watch every play, and EBP02-055's "cannot play" refuses every play (Q270). Playing a monster card means making it the new invading monster (5.11.2), so the rank-up after a counter is a play too (Q288).
_Avoid_: Summon, deploy, enter (for the act itself)

**Leave**:
A card in a zone going to an area that is not a zone: the discard pile, hand, deck, or out of the game. Being destroyed is one way to leave; going to the bottom of the deck instead of being destroyed is another. Abilities that watch a card leaving its zone are area-changing triggers (10.6.4).
_Avoid_: Exit, remove (for the act itself)

**Adjacent**:
Two zones are adjacent when they are one player's zones whose numbers differ by 1, one player's zones in front of and behind each other (8 and 3, 7 and 4, 6 and 5; 4.4.5.1), or a player's zone 8 and the opponent's zone 8 (4.4.5.2; this rule beats the older ruling Q128, ADR 0010). Adjacency only says which zones are meant. The card text decides whose battle cards in them are affected: "your opponent's battle cards" never reaches your own zone 8.
_Avoid_: Neighbouring, next to, nearby

**Move**:
A card in a zone going to another zone, including being put under the card in another zone. It does not leave. "If this card leaves its zone or moves" names both.
_Avoid_: Shift, relocate

**Place under a strategy card**:
Putting a battle card from a zone underneath a strategy card, keeping a stack
stacked (EBP05-058). It is neither a Move nor a Leave, so abilities that watch
a card leaving or moving do not trigger; tokens go too. The placed cards stay
public: both players can see every stack under the strategy card. The rules only define
"place" as moving a card to an area (5.2.1); this reading is provisional until
an official ruling.
_Avoid_: Leave, store, imprison

**Burst**:
Playing a monster card from the hand as though its rank were lower (12.5). At the start of its master's next end phase that card goes to the discard pile wherever it is in the monster's stack, even if another card now covers it (12.5.2.1). If it was topmost, the card under it becomes topmost again without entering (12.5.3, Q107).
_Avoid_: Temporary evolution

**Appear**:
The English rules' word for a play in 5.17.1 (Evolve) and 9.1.2 (tokens). The Japanese rules use one verb, 出現, for all of these, so an appear is a play, not a separate act. Check `comprehensive_rules/rules-ja.txt` when the English wording seems to split them.
_Avoid_: Spawn

**Evolve**:
Playing a new battle card from the deck on top of a battle card on the field, forming a stack (5.17; Q176 "山札から…重ねて出現させる").
_Avoid_: Upgrade, transform

**Advance**:
Moving an invading monster one zone forward; an advance "to" a zone repeats single advances (5.13). An advance is either from an invasion or not, and only an advance from an invasion can trigger <When invading> or win the game.
_Avoid_: Step, push

**Victory through invasion**:
Winning because your invading monster advanced from an invasion out of zone 8 while your opponent's zone 8 held no battle card (5.13.1.1.2).
_Avoid_: Invasion win, breakthrough

## Values

**Value at first application**:
The value a double, reduce-by-half or set-to-0 is computed from: the information's value when that effect was first applied, not its live value (5.19.1–5.19.3). The change is then a fixed increase or decrease, so a later modifier is added to the result, never doubled or halved with it (a 5,000 card doubled, then +3,000, is 13,000). A floor stops a decrease early (5.19.2.1), and the 7.2.4 start-phase Rage reset is a set to 0.
_Avoid_: Multiplier, running total

## Rage

**Rage increase**:
Raising a monster card's <Rage> by one. Raising it by N at once is N increases, so a "whenever … <Rage> is increased" (「【怒り】が増えるたび」) ability triggers N times and each resolves separately (Q381). The Gain Rage action (8.4.1), playing a monster card (8.5.1.1) and an effect's "increase … <Rage> by N" are all increases.
_Avoid_: Rage gain (for one event of N points)

**Once per turn**:
An automatic ability that "can only activate once per turn" (EBP05-013) activates when it is played from standby; after that, in the same turn (either player's), it does not enter standby again, and a copy already in standby ceases to exist (10.6.3.2). A Rage increase of N triggers it once, not N times. It limits only the printed ability it is written on.
_Avoid_: Once per round, limited trigger

## Counter phase and ranking

**Overlord**:
A monster card that no monster card can be played on top of, whatever its rank (12.11). It still fills its rank's slot in the monster deck. While the topmost monster card is an Overlord that has its abilities, its player cannot rank up, so being countered then loses the game, at any rank; an Overlord that has lost its abilities (Lose abilities) no longer blocks.
_Avoid_: Final form, capstone

**Engage**:
A battle card adding its counter power to its master's total in the counter phase. A card that "cannot engage" or "does not engage" keeps its counter power but adds none to that total (5.16.1).
_Avoid_: Contribute, count toward

**Add to your total**:
"Add +N counter power to your total" adds to the player's total counter power, not to the card's own counter power: it is added even when the card does not engage, and a double, a "this card's counter power" check or another card reading it leaves it out (EBP05-022).
_Avoid_: Gains counter power (for a total bonus)

## Game log

**Game log**:
The record of a match as both players read it: every player action and every ability resolution, in the order they happened, each shown inside the action or resolution that caused it.
_Avoid_: History, feed, event list

**Log entry**:
One line of the game log: a player action, an ability resolution, one thing an effect or rule did, a turn banner or a chat line. Both players read the same entry. It names a card that left or entered a public area, or that an effect revealed; a card moving from one hidden area to another unrevealed is only counted ("added 1 card to hand"), even for its owner.
_Avoid_: Log message, log line, token

**Cause**:
The player action or ability resolution a log entry belongs to. An automatic ability's cause is the action or resolution whose effect made it trigger, not the Check timing that resolved it, so an ability in standby is shown inside its cause even though it resolves after that effect has finished.
_Avoid_: Parent, source (for the cause), trigger

**Source card**:
The card whose ability an ability resolution entry resolves, or the card a player action played or moved. Hovering a log entry points at it.
_Avoid_: Origin card, effect card

**Ability resolution entry**:
The log entry that opens one ability's resolution ("◆ A · Enter"). Every resolution gets one, even when the effect changes nothing or its "may" is declined; what the effect did is shown inside it. It names the <Awakening> or <Dominate> keyword that gated the ability ("◆ A · Enter · Awakening 6"). A card an effect tells to evolve gets one only when it can't: "✦ A · Evolution (blocked)", inside the effect's.
_Avoid_: Trigger line, effect header

## Board presentation

**Card flight**:
A card travelling, as the players see it, from one place on the board to another: a play, a draw, a Move, a Leave, a discard or a rage gain. A card a viewer may not see flies face down; cards one operation sends together fly as one group.
_Avoid_: Card move, transfer, animation

**Showcase**:
A card flight that stops in the middle of the board before it lands, so the players can follow a card being played; a card shows once per play.
_Avoid_: Spotlight, preview

**Quiet board**:
The board when no card flight or other board effect is still playing. A bot waits for it before each answer; a person's action never does. A step a player set to automatic waits only for the card flights.
_Avoid_: Idle, settled

**Rage card**:
The game aid that shows an invading monster's rage as a stack of cards in its player's rage area, one card per point of rage (3.4.2, 6.2).
_Avoid_: Rage counter, rage token

**MatchView**:
The match as one screen shows it: each seat's player and the numbers drawn on its board (counter power, threat level, the cost and power modifiers, the badges), whose turn it is, the turn number and phase, and what the turn player can play now. The host's screen reads it from the game it runs; another player's screen from the last state the host sent it. Either way the board asks the same questions.
_Avoid_: Client cache, snapshot (for the whole view), board state

**Total breakdown**:
One seat's counter power or threat total shown as its shares on the board, in board order, each with the total so far, ending at the total itself. It shows how the total adds up; why one card's number is what it is belongs to that card's own modifiers.
_Avoid_: Tooltip, accumulator, total popup

**Share**:
One board location's part of a seat's total in a Total breakdown: a battle card's counter power if it engages (0 if it does not), an "add to your total" bonus, the monster's threat level, the rage. A seat's total is the sum of its shares.
_Avoid_: Contribution (engaging is what adds counter power to the total), term, addend

## Learning

**Tutorial**:
The guided course that teaches a new player the game: an ordered set of lessons.
_Avoid_: Guide, walkthrough, onboarding

**Lesson**:
One guided exercise in the tutorial: an ordered list of steps played on a preset board against a scripted opponent, teaching one idea. The player can take only the game actions its steps ask for.
_Avoid_: Chapter, scenario (taken by board-editor states and test setups), level, puzzle

**Step**:
One instruction in a lesson. An explain step is read and passed with Next or Back; an action step passes only when the player takes the one game action it names. Either can spotlight one or more named board elements, or one card.
_Avoid_: Page, slide, prompt (taken by engine choices)

**Game action**:
Something the player does that the engine resolves: playing a card, gaining rage, invading, ending the main phase, or answering an engine choice (a target, a zone, a pick). Pressing a button or picking a hand card on the way to one is not a game action; looking at cards, piles or the log never is.
_Avoid_: Move, command, intent

**Scripted seat**:
The opponent's seat in a lesson: played by the lesson script, not a bot or a person. Its hand is face down and its engine choices are answered by the script, never shown to the player. With the bot's seat it is an automated seat.
_Avoid_: AI seat, dummy player

**Engine moment**:
A named point in the turn where a lesson can hold the engine until it releases it: the start-phase draw, strategy discard and rage reset, the counter check, the end-phase advance and hand refill, game over, and the scripted seat's next main-phase game action. A step that waits on one narrates what happens there.
_Avoid_: Pause, breakpoint, checkpoint, phase step (a lesson step is an instruction)

## Leaving a match

**Abandoned match**:
A match its players leave before it has ended: by leaving to the menu,
closing the game or disconnecting for good. Nothing that happens in it
afterwards counts or is shown. At an All Together table, conceding abandons
the match too: it ends at once with no winner, since nobody is eliminated.
_Avoid_: Torn-down match, quit mid-turn, dead match

## Tables and formats

**Format**:
Which cards and decks are legal in a match: the card pool, restricted limits and ban list (Rumble West, Unrestricted, …). A format never changes how the game is played.
_Avoid_: Game mode (for a format), ruleset

**Table**:
How many players a match seats and which rules the engine plays by: Head-to-head or All Together. Any format can be played at either table.
_Avoid_: Mode, game mode, format (for a table)

**Head-to-head**:
The table of the comprehensive rules: two players, each the other's only opponent.
_Avoid_: 1v1, duel, standard mode

**All Together**:
The table for three or more players, seated in a circle and taking turns clockwise, played by Bushiroad's ver. β multiplayer rules (みんなで！ゴジカ). Its own ban list sits on top of the match's format.
_Avoid_: Multiplayer mode, free-for-all, FFA

**Previous player**:
At an All Together table, the player to your right, whose turn comes just before yours. Your monster invades into their zone 8, and a battle card there stops a victory through invasion.
_Avoid_: Right opponent, upstream player

**Counter opponent**:
At an All Together table, the one opponent the turn player chooses at the start of their counter phase, from the most advanced opponents. For that counter phase the other opponents' cards lose their abilities and those opponents are treated as not there.
_Avoid_: Counter target (for the player), defender

**Counter point**:
At an All Together table, what a player scores by countering an invading monster: points equal to that monster's rank.
_Avoid_: Kill point, score

**Counter-point victory**:
Winning an All Together match by reaching 10 counter points (撃退勝利). It is not a victory through countering: at an All Together table a monster that cannot rank up only retreats, and nobody loses for it.
_Avoid_: Counter victory, victory through countering (for this)

**Spectator**:
Someone watching a match at a table without a seat. A spectator takes no game action and answers no engine choice, and watches the board from one seated player's side, which they can switch.
_Avoid_: Observer, viewer, audience, spectating player

## Online play

**Rematch**:
A new match between the same two seated players in the same room, started once
both have asked for one after the match is over. A player may change deck for
it when asking.
_Avoid_: Replay (a recorded match), restart

**Match reset**:
Returning the board to a fresh state for the next match of a **Rematch**,
on every screen playing it: GameSession's `match_reset` signal, after
which every module (the end panel, the hands, the log, the open ask, …)
resets its own state. It is not discarding the match: tearing down the
finished match's engine (`discard_match`) is a separate step the host takes
before it starts the next one.
_Avoid_: Clearing the board, new game (for the reset)

**MatchHost**:
The part of the host that runs a match from start to rematch. It builds the
match, flips for the first player, and sends each event addressed to a seat
(the action prompt, an advance confirmation, a cancelled play, the first-player
choice) to the screen that plays that seat: over the network for a remote
player, to the host's own board for a seat played there, and to nobody for a
bot or a lesson's scripted seat. When the match ends it sends the result,
keeps the replay and reports the match before the board hears of it. The
host's board only shows what it hands to the seats played there (ADR 0014).
_Avoid_: Host board (for the flow), game driver, match runner

**Remote prompt**:
What the host is waiting for a remote seat to answer: an engine choice, that
seat's game action, or an advance confirmation. At most one is open at a time.
It stays open until the seat gives a legal answer, and is sent again when that
player reconnects.
_Avoid_: Pending interaction, remote request

**Prompt text**:
What the engine writes for a player to read: a prompt, a choice's options, a
reveal's title, a phase step's button. It names the string and the values in
it, a card by its number, in no language; the screen that shows it puts it
into its own player's language.
_Avoid_: Message, translated prompt

**Declining a rematch**:
Leaving the room once the match is over. There is no other way to refuse: a
player who declines does not return to that room, so no rematch follows.
_Avoid_: Rejecting, cancelling a rematch request

## Releases

**Unstable build**:
A build published for trying out what is new. It may contain modes that are
not ready and known faults that don't stop play.
_Avoid_: Beta, nightly, test build, pre-release

**Preview build**:
A build of one change that isn't on `main` yet, made so its author and testers
can try it before it merges. It is never offered to players.
_Avoid_: Test build, PR build, nightly

**Stable release**:
A build meant for every player. What it offers is ready.
_Avoid_: Full release, production build, live build

**Release-critical**:
Said of a ticket that must be finished before a build goes out: before any
build, or only before the next stable release.
_Avoid_: Release blocker (a blocker is a ticket another ticket waits for), showstopper, must-have
