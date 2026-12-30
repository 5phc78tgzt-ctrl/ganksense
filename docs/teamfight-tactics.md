# Teamfight Tactics

Open Teamfight Tactics from the menu bar. A second window can be moved to another display. Settings → Overlay → Second display can also follow confirmed League-client TFT sessions.

## Choose a reference before playing

1. By default the public set and icons load automatically. Use General to disable automatic TFT updates or images. Set data offers a manual retry. Colored initials and symbols stand in for unavailable art.
2. With Use OP.GG builds enabled, Comps loads public teams. Expand **Build by champions and traits**. Select one or more units and active traits. Exclude units, filter by budget, tempo, difficulty or damage type, then compare matches. Exact matches come first. Partial matches are labeled. Shared traits counts matching decks, not games. A small sample means fewer than 1,000 games. Use the star to save a favorite or My plans to save a named selection for this set.
3. In the builder, Items shows recipes for each selected champion. Override the role to compare carry, support and tank examples. Set a team size, enable Fill team and select Use example for a local roster. Local examples have no OP.GG statistics.
4. Select a comp to pin it. The cost-sorted endboard lists target stars and marks core units. Review recipes, component priorities, item alternatives and other teams sharing core items. With OP.GG on, selecting a public deck requests alternatives for its core units. Formation and leveling are editable or illustrative plans.
5. Choose the overlay edge. Toggle Show pin in TFT to hide or restore the reference. In a confirmed foreground game, Option + T cycles through Board, Items, Plan, Formation and the collapsed header. Change the key in Settings → Overlay. The panel ignores clicks. Only the chosen key and modifiers are sampled while the pinned comp is visible over a foreground TFT match.
6. Items offers a recipe grid and personal notes. Pinning one replaces the selected comp. Practice uses only your hypothetical inputs and pauses during a confirmed game. Its calculated rows cannot be pinned.

## Results and privacy

GankSense uses the local League session and final stats only when a game ID and placement match. Results stores up to 500 of your own finishes in a separate tft-results.json file. Each entry holds the game ID, recording date, available set and plan patch, selected comp, placement, final team, items and missing core choices. No opponent boards, augment statistics or account identifiers are saved. The patch belongs to the selected plan and can be unknown. Results → Delete results and Settings → Delete history and caches remove the file.

A confirmed TFT lobby opens the planner without taking focus if no second display is configured. With automatic updates enabled, a standalone client is also checked for a local TFT session. Only an explicit TFT mode and phase can enable automatic display or a matching result. A running process is insufficient. Use Settings → Status → Check TFT for diagnostic response codes. If the client does not expose a compatible session, prepare the comp before starting the client and leave the reference window open on the other display. No live board, shop, gold, pings or opponent data is read.

See [data sources](tft-planning.md) and [Riot's TFT policy](https://developer.riotgames.com/docs/tft).
