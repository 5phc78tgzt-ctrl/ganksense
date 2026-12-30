# Game reviews and history

Open **Game history** with the clock button in the menu bar popover. The window stays available when League is closed.

- **Overview** shows the last 20 non-remake games, the active goal and goal streak, and LP recorded after ranked games. Choose Solo/Duo or Flex. LP is shown within each division. A promotion can lower that number.
- **Games** filters by queue, champion and role. Click a game to open its review outside a live game.
- **Champions** shows your results, CS per minute and deaths per game. Win percentages require ten known results. The CS column includes its sample size.
- **Progress** shows early deaths, CS at ten minutes and goal results over the most recent 20 games. Missing readings leave gaps.

**Import older games** reads the next 20 matches from the local client's current-summoner history. Repeat to go further back until the client runs out of games. The import keeps supported Rift results and skips remakes, games already recorded, and any row where the local participant is ambiguous. It cannot recover old goals, minute checkpoints or death logs. Import is manual, including after deleting history.

## Personal comparisons

The app records CS, estimated gold and vision score independently at each whole minute of a Rift game. A live reading needs a snapshot within five seconds after that minute. Gold uses held gold and the value of equipped items, excluding consumables. The client timeline can also supply CS at 5, 10, 15 and 20 minutes.

In the companion window or game review, use **By minute** to choose a stat and select a minute on the graph. The teal line shows this game. Blue shows your average at that minute across up to 20 earlier games with the same role and queue. The number in parentheses shows how many games contributed. Missing readings leave gaps. Older records may only have points at five-minute intervals. The dashed line estimates the next tier’s pace from full-game rates when available.

The Standard and Everything layouts compare CS with prior games while dead. You can also hold **Tab** while dead. With the gold goal selected the line compares estimated gold. Between checkpoints the app interpolates only when both readings exist in the same game. The line needs five usable games on the same champion and role, or five on that role. The goal picker suggests the next step above your average at supported checkpoints using your last champion and role.

## After a game

The review starts with the last live scoreboard, marked as an estimate. It can update with the client result, LP change, a chart of gold and XP differences to the lane opponent, and your death locations on a schematic Rift map. When the lane opponent cannot be identified uniquely the chart is omitted. Kill-feed explanations remain estimates even when the map is available. You can apply one suggested goal for the next game.

**Next game** compares your final CS, gold earned, CC seconds and vision per minute with the next tier in the same ranked queue and role. A small Solo sample shows its game count. The previous tier target is discarded after a promotion. Your recent rate uses at least five eligible earlier games from the last 20 in that role and queue, favoring the same champion. When no tier rate exists for a metric, your own average can serve as a labeled fallback. The review ranks shortfalls by percentage within each source, tier first, shows up to three and skips CS for support. Missing stats and met targets generate no task.

**Practice priorities** lists up to three moments with replay times and goals. From minute 10, the review checks five-minute marks for the largest relative shortfall in each stat. It uses the next tier’s linear estimate or at least five previous readings. Suggested steps are 5 CS, 250 estimated gold or 2 vision score and never exceed the comparison target. Supports receive no CS goal. Deaths and lane gold deficits can also prompt a review, even without a tier average. These are prompts to review the replay. They do not establish the cause of a gap.

The app retries delayed client data for about a minute. Availability and payloads can vary by patch. The new endpoints still need verification on a live Mac client. These features do not estimate MMR or assign a rating.

## Local data

In addition to the existing game records, the app saves your private notes, KDA, CS, minute samples of CS, gold estimates and vision, queue, official rank and LP readings, gold earned, CC seconds, vision score, aggregate comparison rates, your death coordinates and lane differences when available. It discards raw client payloads, summoner IDs, PUUIDs, match IDs and other players’ positions. The local history is shared by everyone using this Mac user account.

Histories of up to 250 games use the existing records.json. Larger histories use monthly records-YYYY-MM.json files for new writes, while continuing to read the original. **Delete game history and caches** removes these files and their recovery copies.

## Buffs and objectives

For Summoner’s Rift or Practice Tool, hold **Tab** and click **Red** or **Blue** on the timer card when you see the drop. Click **Taken** after collecting it. The controls use **Click cards to pin** and pass clicks through to League. You can also use the menu bar or the companion overview. Optional shortcuts are under **Settings → Overlay → Buff shortcuts**. They do not consume the keys, so avoid conflicts with League key bindings.

| Mark | Red | Blue | What starts |
| --- | --- | --- | --- |
| Drop | Control + Option + R | Control + Option + B | Shared pickup window and camp respawn |
| Taken | Control + Option + V | Control + Option + N | Your held buff, ending the pickup reminder |
| Camp | Menu | Menu | Camp respawn only |
| Clear | Menu | Menu | Clears that color’s marks |

The live feed has no reliable ordinary camp or shared pickup signal. Mark the event when you see it. Use Clear if another player takes the drop. Timers use the in-game clock from the last live update. A held reminder clears on death. You can adjust the default estimates of 240 seconds for pickup, 120 seconds held and 300 seconds for a camp. These are adjustable reminders and can differ by patch or mode.

Pickup reminders stay visible in play. Tab, the death screen and the companion window also show held buffs and camp timers. Public objective kills start optional estimates of five minutes for a regular Dragon and six for Elder or Baron. When the feed cannot identify which team has Dragon Soul, a countdown can be omitted. Use League’s minimap for the exact spawn. No timer is saved across matches.

## Ranked comparisons

Hold **Tab** or enable **Settings → Overlay → Keep pace visible in lane** to see current CS, estimated gold and vision alongside the available targets. Open the **display icon** in the popover for the comparison source and a five-minute lookahead. A gap of −12 CS means 12 below the current target. From minute three the match overview can also show the next tier’s CS rate or the difference against one confirmed lane opponent.

**Linear pace** multiplies a full-game per-minute rate by the current game time. For example, 8 CS per minute gives 100 CS at 12:30 and 140 CS five minutes later. This is a training line. It cannot tell you the measured average at 12:30, especially before the first waves arrive. A tier means Silver to Gold, for example. It does not mean Silver IV to Silver III.

Gold here estimates the wallet plus equipped item value. Starting gold, consumables, sales and free upgrades can distort the gap to a gold-earned rate. The post-game report uses the client's gold earned and CC time when available. The live feed does not supply total crowd control time.

Each stat uses its own source. A missing tier rate falls back to your per-role practice rate in the companion window for CS or gold. Leave either rate at zero for your personal history. Vision uses history directly when the tier rate is missing. A personal pace target needs five usable games within the last 20 in the same role and queue. Between readings, the live target interpolates adjacent minutes in each game, or adjacent five-minute checkpoints on older records. Without a reference you still see current readings.

The review compares per-minute CS, gold earned, seconds spent crowd-controlling other champions and vision score when the client supplies them. A negative ten-minute gap is how far your pace fell short over ten minutes. The review suggests a practice focus based on the largest relative gap. It avoids encouraging support players to farm. Outcomes depend on your champion and game circumstances.

1. For ranked games, ganksense asks the local client for the next tier’s averages for the same position and Solo/Duo or Flex queue. Client versions vary. A missing or mismatched response is ignored.
2. In Solo/Duo, a **Solo sample** can use already-loaded recent games from players in the match who are currently one tier higher. It needs at least five same-role player performances from two or more players. The review gives the sample size. These players may have held a different rank during those games. Individual scout scorelines are discarded.
3. Without a tier reference, your own previous games provide a personal baseline for each metric with at least five usable readings. The review prefers your champion and role, then the same role. With fewer games you see your own readings and no invented target. A dash indicates missing data.
