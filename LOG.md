# ChesSir log (TLDR)

**Game:** chess × conquest for Android. Capture territories, recruit chess armies, and fight map-specific battles.
**Now:** the 17 chess-style battlefields are in a playable prototype. The surrounding strategic layer is undecided; the current province/economy loop is an experiment, not a settled design.

## Plan

- [x] 1. Chess engine: full orthodox rules, proven with perft
- [x] 2. 17 battle variants on top of the same engine
- [x] 3. AI that understands every variant (easy / normal / hard)
- [x] 4. Android prototype: choose a chess-style battlefield → play
- [ ] 5. Validate balance of the fixed default scenarios (self-play smoke passed; sample too small)
- [x] 6. Android APK
- [ ] 7. **You:** playtest, mark each variant Keep / Maybe / Drop
- [ ] 8. Decide the strategic layer around the chessboard battles with the user

## The 17 variants

| # | Name | Board | Twist | Win by |
|---|------|-------|-------|--------|
| 1 | Classic Field | 8×8 | Full chess rules, the control group | Checkmate |
| 2 | Skirmish | 5×6 | Tiny armies, fast | Checkmate |
| 3 | Breaking Point | 6×6 | No check. Armies have morale | Destroy half their army |
| 4 | River Crossing | 7×7 | River slows and disarms, two bridges | Checkmate |
| 5 | Mountain Pass | 6×7 | Mountains block the way | Pawn or knight survives a turn on their home rank, or mate |
| 6 | Deep Forest | 7×7 | Trees stop charges and give cover | Checkmate |
| 7 | Hold the Hill | 7×7 | One hill in the centre | Hold it 4 turns, or mate |
| 8 | Siege | 7×7 | Big army vs walled fort, White rooks smash walls | Mate in 25 rounds, or hold out |
| 9 | Veterans | 6×7 | A unit that captures is promoted one rank | Checkmate |
| 10 | Fog of War | 7×7 | You only see what your army sees | Capture the king |
| 11 | Double March | 6×7 | Two units move each turn, only the first may attack | Capture the king |
| 12 | Prisoners | 6×6 | Captured units fight for you | Checkmate |
| 13 | Three Checks | 7×7 | Harass the king | Give check 3 times, or mate |
| 14 | Shield Wall | 6×7 | Officers need two hits, pawns one | Kill the king |
| 15 | Dice of War | 6×7 | Risk-style rolls, support adds to the roll | Kill the king |
| 16 | Cannons | 7×7 | Rooks capture by jumping exactly one unit | Checkmate |
| 17 | Land Grab | 7×7 | Marching claims land | 30 squares, or most after 15 rounds, or the king |

An army with only its king left surrenders (not in Classic, Breaking Point and Siege). Where there is check, an army that cannot move has lost (not in Classic). Fewer draws, no dragging endgames.

**Try first:** 7, 3, 9, 10, 12.

## Earlier random-army quality check (AI vs AI, 2026-12-30)

This table predates the fixed player scenarios. It measures generated armies,
not the default formations now shown to players.

| # | White / Black / draw | Median rounds | Comebacks | Thinking pays |
|---|---|---|---|---|
| 1 Classic Field | 6/7/0 | 43 | 54% | 92% of 6 |
| 2 Skirmish | 5/6/2 | 26 | 64% | 83% of 6 |
| 3 Breaking Point | 8/5/0 | 15 | 46% | 100% of 6 |
| 4 River Crossing | 6/5/2 | 56 | 91% | 100% of 6 |
| 5 Mountain Pass | 6/4/3 | 37 | 80% | 92% of 6 |
| 6 Deep Forest | 4/7/2 | 42 | 91% | 100% of 6 |
| 7 Hold the Hill | 8/5/0 | 13 | 69% | 67% of 6 |
| 8 Siege | 52/32/0 | 21 | 38% | 78% of 41 |
| 9 Veterans | 6/5/1 | 29 | 91% | 92% of 6 |
| 10 Fog of War | 21/13/0 | 20 | 65% | 56% of 16 |
| 11 Double March | 6/5/1 | 22 | 36% | 100% of 6 |
| 12 Prisoners | 47/34/2 | 31 | 90% | 98% of 41 |
| 13 Three Checks | 33/48/2 | 18 | 67% | 95% of 41 |
| 14 Shield Wall | 43/33/7 | 30 | 50% | 98% of 41 |
| 15 Dice of War | 22/10/2 | 40 | 50% | 63% of 16 |
| 16 Cannons | 7/5/0 | 35 | 75% | 92% of 6 |
| 17 Land Grab | 5/6/1 | 16 | 36% | 100% of 6 |

- **Comebacks:** wins by a side that was clearly behind. **Thinking pays:** score of a 3-move look-ahead against a 1-move one; 50% would mean skill does not matter.
- Rows with about 13 games only catch broken variants. They cannot prove fine balance.
- Generated-army results are not a quality claim about the fixed scenarios.
- These numbers cannot measure fun. That is your part.

## Progress

2026-12-30

- Project created (Flutter master, Android).
- Engine, 17 variants, AI, screens, test log and self-play tool built.
- Boards cut to 8×8 at most. Modes added: watch two AIs, play the AI, or two people sharing the phone.
- AI pace: about 0.8 s per move, 1.1 s when watching, with pause and ½× to 4× speed.
- Independent design review, then a rework: War Chest and Archers & Catapults replaced by Three Checks and Cannons. Siege, Mountain Pass, Double March, Shield Wall, Dice and Fog changed.
- Siege rebalanced: the old garrison beat a stronger AI 22 to 10 but lost to a weaker one 11 to 22. The smaller one is steady at both.

## Achievements

- Each of the 17 playable battlefields has a hand-built opening and a tactical tip. On the revised Mountain Pass, 23 of 36 evenly matched AI games ended in a breakthrough.
- Chess rules match the published perft counts on 4 standard positions, up to 674,624 leaf positions.
- 118 automated tests pass: chess rules, fixed formations, recruitment, movement, AI turns, saves, battles, and Android phone/landscape layouts.
- All 17 fixed scenarios completed in a short self-play smoke run; the sample is too small to claim balance.
- A 60-second self-play smoke of the previous fixed formations flagged Mountain Pass (2/20 White wins, 15/20 Black, 3 draws), Classic Field (9/20 draws), and Fog of War (44% skill signal).
- Random and mirrored armies are available only in engine tests, not player setup.
- Release APK built (16.6 MB, arm64) with Java/Kotlin 21 bytecode.

The release APK installed and launched on a Moto G06. Widget tests open and start all 17 battles. Human playtesting for balance is still pending.

## Experimental campaign

The Android app opens on the 17 chessboard battlefields. The earlier twelve-province
campaign experiment is reachable from the main menu; it groups provinces across
an 8×8 board and uses chess units as stationed armies. This province layer is
provisional: the user has not settled what sits around the chessboard battlefield.

**A turn:** collect → recruit → march → fight.

| Part | Rule | Why it feels real |
|------|------|-------------------|
| Income | Each province pays 1 to 3 gold | Land is money |
| Recruiting | Province type decides the unit: village = pawn, stable = knight, abbey = bishop, castle = rook, capital = queen | You need the right land for the right army |
| Muster time | Recruits arrive next turn, one per province | No armies out of thin air |
| March | An army moves one province per turn | Chess-like, easy to read |
| Battle | Use stationed units in that map's tactical chess rules, or auto-resolve | No random battle armies |
| After battle | Losses are permanent, survivors move in | Every trade matters |
| Draw | Defender keeps the province | Clear rule, attacker carries the risk |

The experimental campaign saves progress per map and gives one AI rival a
deterministic move each round. Do not extend these strategic mechanics without
confirming the design with the user.

## Parked ideas

- **War Chest** (villages pay gold, recruit mid-battle): whoever earned more always won, 124 of 124 test games. Recruiting fits the campaign map better.
- **Archers & Catapults** (units shoot without moving): 72 of 124 test games drawn, because nobody dared to approach.
- Hidden setup, place your own army, shrinking map, wrap-around map, neutral mercenaries, weather.
