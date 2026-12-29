# Teamfight Tactics

Open Teamfight Tactics from the menu bar. A second window can be moved to another display. Settings → Overlay → Second display can also follow confirmed League-client TFT sessions.

## Choose a reference before playing

1. Open Set data and refresh the CommunityDragon catalog. Load item art and portraits if desired. Until then, colored initials and item symbols identify entries.
2. With Use OP.GG builds enabled, open Comps and choose Load comps. Filter by tier, name, trait or champion. Stars beside a row mark favorites for the session. A small sample means fewer than 1,000 games.
3. Select a comp. The cost-sorted endboard lists target stars and marks core units. Review recipes, component priorities, item alternatives and other comps that share core items. Select two cells to swap them. The example formation and leveling plan are local practice heuristics.
4. Choose Use this comp and an edge. In a confirmed foreground game, Option + T cycles through Board, Items, Plan, Formation and the collapsed header. Change the key in Settings → Overlay. The panel ignores clicks. Only the chosen key and modifiers are sampled while the pinned comp is visible over a foreground TFT match.
5. Items offers a recipe grid and personal notes. Pinning one replaces the selected comp. Practice uses only your hypothetical inputs and pauses during a confirmed game. Its calculated rows cannot be pinned.

## Results and privacy

GankSense uses the local League session and final stats only when a game ID and placement match. Results stores up to 500 of your own finishes in a separate tft-results.json file. Each entry holds the game ID, recording date, available set and plan patch, selected comp, placement, final team, items and missing core choices. No opponent boards, augment statistics or account identifiers are saved. The patch belongs to the selected plan and can be unknown. Results → Delete results and Settings → Delete history and caches remove the file.

Use Settings → Status → Check TFT to inspect a standalone client. This reads only the local session and final-stats response codes and displays no credentials or names. A process alone cannot distinguish the lobby from gameplay. A standalone client without a confirmed session cannot automatically show a pin or import results. In that case prepare the plan before opening the client and keep the reference window on the other screen.

See [data sources](tft-planning.md) and [Riot's TFT policy](https://developer.riotgames.com/docs/tft).
