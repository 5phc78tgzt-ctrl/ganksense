# Local League client API

All requests use loopback and the running client's ephemeral credentials. No response payloads or credentials belong in diagnostics.

| Purpose | Verb | Route |
| --- | --- | --- |
| Phase and roster | GET | `/lol-gameflow/v1/gameflow-phase`, `/lol-gameflow/v1/session` |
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
