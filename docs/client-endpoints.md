# Local League client API

All requests use loopback and the running client's ephemeral credentials. No response payloads or credentials belong in diagnostics.

| Purpose | Verb | Route |
| --- | --- | --- |
| Phase and roster | GET | `/lol-gameflow/v1/gameflow-phase`, `/lol-gameflow/v1/session` |
| Swiftplay picks | GET | `/lol-lobby/v2/lobby` |
| Apply spells | PATCH | `/lol-champ-select/v1/session/my-selection` |
| Inspect and apply item sets | GET / PUT | `/lol-item-sets/v1/item-sets/{summonerId}/sets` |
| Game review | GET | `/lol-match-history/v1/games/{gameID}`, `/lol-match-history/v1/game-timelines/{gameID}` |
| Optional higher-tier role averages | GET | `/lol-career-stats/v1/position-averages/{position}/{tier}/{queue}` |
| Ranked result | GET | `/lol-ranked/v1/current-lp-change-notification`, `/lol-ranked/v1/current-ranked-stats` |
| Picks | GET | `/lol-champ-select/v1/session` |
| Queue | GET | `/lol-matchmaking/v1/search` |
| Optional auto-accept | POST | `/lol-matchmaking/v1/ready-check/accept` |
| Runes | GET | `/lol-perks/v1/pages`, `/lol-perks/v1/inventory` |
| Apply runes | POST / PUT | `/lol-perks/v1/pages`, `/lol-perks/v1/pages/{id}`, `/lol-perks/v1/currentpage` |
| Current player | GET | `/lol-summoner/v1/current-summoner` |
| History | GET | `/lol-match-history/v1/products/lol/{current-summoner or puuid}/matches` |
| Rank | GET | `/lol-ranked/v1/ranked-stats/{puuid}` |
| Game snapshot (port 2999) | GET | `/liveclientdata/allgamedata` |

The optional WAMP subscription listens to phase, draft, `/lol-matchmaking/v1/ready-check` and
`/lol-end-of-game/v1/eog-stats-block` on the same local client port. Active draft updates
suppress redundant reads for six seconds. Silence or disconnect restores regular polling.
Ready-check writes always use a fresh REST response. Verify topic delivery, client relaunch
and polling fallback with a live client when updating the adapter.

## Recovery and game identity

A timeout keeps the previous draft visible until a successful poll, a 404 or a phase change.
History retries after 5, 15 and then 60 seconds. A refused local connection or an authorization
failure invalidates the cached connection. An endpoint returning 503 leaves other services running.
OP.GG item builds retry independently after 2, 5 and 15 seconds, then at most once per minute.
Changing the selection, disabling online builds or ending the session cancels pending requests.

Match history uses the client game ID when available. Live recordings can also match by champion,
team rosters and approximate start time. Local records retain notes and minute samples across reconnects.
The live feed may omit queue and bot flags, so detection depends on the fields the client exposes.
Only a supported League mode in a fresh ready check can use optional auto-accept. This includes KIWI.

The app can read the locale from /riotclient/region-locale for the shopping HUD. It downloads the corresponding Data Dragon item names by patch. Internal item comparisons keep the original catalog and IDs. Missing localization falls back to English.
