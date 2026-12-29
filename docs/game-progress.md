# Game reviews and history

Open **Game history** with the clock button in the menu bar popover. The window stays available when League is closed.

- **Overview** shows the last 20 non-remake games, the active goal and goal streak, and LP recorded after ranked games. Choose Solo/Duo or Flex. LP is shown within each division. A promotion can lower that number.
- **Games** filters by queue, champion and role. Click a game to open its review outside a live game.
- **Champions** shows your results, CS per minute and deaths per game. Win percentages require ten known results. The CS column includes its sample size.
- **Progress** shows early deaths, CS at ten minutes and goal results over the most recent 20 games. Missing readings leave gaps.

**Import older games** reads the next 20 matches from the local client's current-summoner history. Repeat to go further back until the client runs out of games. The import keeps supported Rift results and skips remakes, games already recorded, and any row where the local participant is ambiguous. It cannot recover old goals, minute checkpoints or death logs. Import is manual, including after deleting history.

## Personal comparisons

The app records your CS and estimated gold at minutes 5, 10, 15 and 20. A live reading needs a snapshot within five seconds after the checkpoint. Gold uses held gold and the value of equipped items, excluding consumables. Late timeline data can supply missing CS.

While dead, hold **Tab** to compare CS with your own previous games. With the gold goal selected the line compares estimated gold. Between checkpoints the app interpolates only when both readings exist in the same game. The line needs five usable games on the same champion and role, or five on that role. The goal picker suggests the next step above your average at supported checkpoints using your last champion and role.

## After a game

The review starts with the last live scoreboard, marked as an estimate. It can update with the client result, LP change, a chart of gold and XP differences to the lane opponent, and your death locations on a schematic Rift map. When the lane opponent cannot be identified uniquely the chart is omitted. Kill-feed explanations remain estimates even when the map is available. You can apply one suggested goal for the next game.

The app retries delayed client data for about a minute. Availability and payloads can vary by patch. The new endpoints still need verification on a live Mac client. These features do not estimate MMR or assign a rating.

## Local data

In addition to the existing game records, the app saves your KDA, CS, checkpoint gold estimates, queue, official rank and LP readings, your death coordinates and lane differences when available. It discards raw client payloads, summoner IDs, PUUIDs, match IDs and other players’ positions. The local history is shared by everyone using this Mac user account.

Histories of up to 250 games use the existing records.json. Larger histories use monthly records-YYYY-MM.json files for new writes, while continuing to read the original. **Delete all data** removes these files and their recovery copies.
