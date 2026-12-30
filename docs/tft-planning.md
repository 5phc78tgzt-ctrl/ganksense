# TFT planner data and limitations

See [Teamfight Tactics](teamfight-tactics.md) for the controls, the separate window and the in-game pin.

## What changes with a refresh

Automatic updates read the [CommunityDragon English TFT feed](https://raw.communitydragon.org/latest/cdragon/tft/en_us.json) at startup, on a new detected game data version and about every six hours outside an active match. Set data → Refresh requests a manual check. Public OP.GG comps require Use OP.GG builds. GankSense keeps a validated fallback for up to 24 hours and retries failed requests. A changed set invalidates the displayed decks. The requests send no boards, player names, lobbies or account details. Providers receive ordinary network information such as the IP address. Images are cached by catalog revision. To keep caches empty, turn off downloads before clearing them. Favorites and named filters remain in settings.

| Data | After a successful refresh | Limits |
| --- | --- | --- |
| Units | Display names, listed costs, traits and available roles | Some units can require unlocks or special conditions. Catalog membership does not establish current shop availability. |
| Items | Pairs of recognized components resolved against the same set | Missing, conflicting or unknown recipes are omitted. The separate Library always shows its own dated offline grid. |
| Augments | Set entries and available tooltip text | Unresolved values appear as an ellipsis. Check the in-game tooltip. Keyword matches can miss conditions and trade-offs. |
| Planning examples | The plan uses the new names, costs, traits and recipes | Leveling examples, economy assumptions, item roles and positioning ideas are built into the app. A data refresh cannot revise those rules or measure the strength of a composition. |

The date next to **CommunityDragon** is the server’s last-modified date when available. **Fetched** is the time of this Mac’s successful request. Neither establishes the exact TFT balance patch. CommunityDragon may lag the installed game, especially after hotfixes. Compare the set and tooltips with the client before using the plan.

The [provider’s exporter](https://github.com/CommunityDragon/CDTB/blob/f9d6c179b919752118cc6b3111acc6283b584162/cdtb/tftdata.py) links each set to its champions and the IDs of its items and augments. The app selects the highest numbered set starting with 19, preferring its standard mode when supplied. It rejects ambiguous sets and unexpectedly small tables. A [reported incomplete roster](https://github.com/CommunityDragon/CDTB/issues/121) illustrates why the app checks table sizes. These checks cannot prove full coverage. A lower set number or a missing or older timestamp for an already dated set is rejected. Failed refreshes preserve the last good tables, date and pins. On relaunch the app uses the saved catalog if valid, otherwise the bundled snapshot. The decoder has offline tests against synthetic data. A current live response still needs verification on a Mac.

## Offline coverage

The [bundled reference](../Sources/CompanionCore/Resources/Fixtures/tft-set19.json) targets Set 19, patch 19.2. It contains factual labels and values cross-checked against the [December 28 TFTdle roster](https://github.com/tthung1997/tftdle/blob/86f9508f2ff207e328fdd217f9fd4ee82dfc6e4d/docs/data/19.2026-12-28.json) and [TFT Fight Lab’s 19.2b table](https://github.com/vitalogism/tft-fight-lab/blob/88f0cbc229c0256799d2ba5e6473e886376d6f8d/public/data/set19_schema.json).

- All 94 entries matched by name, cost and trait set, including the two forms of Akali. Role labels appear for 88 entries whose broad class agreed across both sources.
- The two tables share 340 English augment names, preserving distinct plus variants. The planner adds search keywords to 266 entries based on terms in the Fight Lab descriptions. A keyword such as gold can refer to a cost or a reward. These tags have no win-rate or tier meaning.
- The [offline recipe grid](../Sources/CompanionCore/TFT/TFTRecipeBook.swift) uses 36 standard and three Tactician pairs cross-checked against [TFT Copilot’s item facts](https://github.com/tianyixia55/tft-copilot/blob/c9e5dd668fda129ede71fb5df1f1ac53cd991d87/docs/items.json) and the Fight Lab table.

The snapshot includes no third-party artwork, source code, tooltip prose, guides or tier lists. The links document factual sources and do not grant rights to the underlying projects or Riot assets. Teamfight Tactics and its game content belong to Riot Games. GankSense is an independent project.

## What other Mac companions document

| Published example | Features described by its author | GankSense approach |
| --- | --- | --- |
| [TFTLens](https://github.com/franmalth/TFTLens/blob/02a333bc994879d12a80b694186972b7b69d53cf/README.md) | Manual board and component entry, composition guides, carousel priorities, positioning, economy and a match dashboard | Compare your own board, loose components, offers, upgrades and budget in the planner. Pin a selected line during play. The latest confirmed result appears separately. |
| [Mac Tactician](https://github.com/RyoPg/mac-tactician/blob/60ff1fb37955f99f80f5213f56aeeca96bd62c12/README.md) | Composition trends, item holders, side-by-side augment comparisons and automatic screen recognition | Compare entered options and search public set data. No screen recognition, inferred opposing board, fight predictions, automatic purchases or live rankings. |

These are published descriptions. The apps were not installed or tested for this review. [Riot’s open request about TFT live data](https://github.com/RiotGames/developer-relations/issues/373) describes missing shop, bench and battle information. A reliable supported Mac feed for these fields has not been verified. This planner uses manually entered scenarios. Check [Riot’s current TFT developer requirements](https://developer.riotgames.com/docs/tft) before broader distribution.

## Comps

The optional OP.GG MCP requests use the public deck list in English, a selected champion ID for item triples or a selected item ID for holders. They never include account identifiers, a personal board or match data. The last validated list is cached for 24 hours and rechecked against the current set. A changed catalog clears the selection. Items without a verified recipe show only their names. The catalog cache is now tft-catalog-v2.json.

The offline roster includes Set 19.2 portrait paths and trait breakpoints from [the public Set 19 snapshot](https://github.com/AbdyTekin/tft-emblem-tactics/blob/main/lib/data/set19.json) at Git blob 83fe4e69c3c32308b6aa9036f5f9c65b4a7f56a5. Artwork is fetched from CommunityDragon only by explicit request.

The example reroll level follows the intended cost of a three-star core unit. Example placement uses roles and attack range. Neither depends on a live board, opponents, gold, health or a shop. No augment performance data is requested or displayed.

The Set 19 test data contains a reduced [CommunityDragon catalog](../Tests/CompanionCoreTests/Fixtures/tft-set19-sample.json) and [one OP.GG deck](../Tests/CompanionCoreTests/Fixtures/tft-decks-sample.json) from patch 19.2b, December 29, 2026. A deck may contain two copies of a unit at different star levels. Each occurrence gets its own board slot, while the catalog identity stays the same. Unrecognized items, including placeholder emblem IDs, are omitted.
