# ganksense

[Install or update](#install) · [Privacy](#privacy)

A small macOS menu bar app for League of Legends. It helps from queue to post-game: it scouts the lobby, suggests runes and builds in champ select, shows a quiet overlay during the game and explains your deaths afterwards.

Works in Summoner's Rift games (draft, ranked, blind, quickplay, Clash), the Practice Tool and ARAM. Other modes, such as Arena, are ignored.

<table align="center">
<tr>
<td valign="top"><img src="docs/images/overlay.png" alt="The in-game overlay" width="280"></td>
<td valign="top"><img src="docs/images/review-defeat.png" alt="The death review after a game" width="340"></td>
</tr>
</table>

**Teamfight Tactics** opens [Comps, Items, Set data, Results and Practice](docs/teamfight-tactics.md) in the same app. Choose several champions or traits to find teams, compare item recipes and pin a static plan before playing. Cycle the reference with Option + T and see it on the second display.

**Language** follows the League client, even when macOS uses another language. Choose Game client, Deutsch or English in Settings → General. GankSense remembers the last confirmed locale and uses English when it has no supported language. Item names can follow the client independently. Some generated lines and public catalog entries are in English.

**Post-game reviews** highlight up to three measurable gaps against the next tier or your own recent results. Use the clock button in the menu bar popover to [review your games](docs/game-progress.md).

**Missing a card?** Expand **Settings → Status → Overlay activity → Cards by view** for the last decision per card in Lane, Tab, Shop and Death.

Open the **display icon** in the menu bar popover for a resizable companion window. See [draft, shopping and overlay controls](docs/companion-comparison.md) and [OP.GG troubleshooting](docs/companion-comparison.md#if-opgg-appears-inactive).

## What it does

**In the queue**

- **Queue clock** in the menu bar while you search for a game.
- **Auto-accept** and a **match found notification**, both optional.

**In champ select**

- **Banner above the client** with runes, items and spells. Click Apply to select the ganksense rune page, set spells and replace the ganksense item set for your champion and map. The app checks your locked pick before each write. An available matchup page can be applied even when the standard page is missing. Item-only saves have their own confirmation. Changes you make to spells during select take priority. Set your Flash key under Settings > General.
- **Apply items** appears when a rune recommendation is unavailable, including with built-in builds. It saves only the ganksense set. In League’s shop, open **Item Sets** and select **ganksense**. The app cannot change which shop tab League opens or buy items for you.
- **Draft steps** show up to three OP.GG counters to a revealed lane opponent even before you hover or after a ban, up to three filtered ban ideas, up to five familiar picks with your local matchup record and likely team damage mix, then the final build and a warning if the active rune page differs. Local draft notes pair ADC and support and summarize damage mix and frontline. OP.GG rates show the sample size and the patch used for the build cache. Under 150 games, or five for personal records, the banner marks the sample as small. Without a sample you may see role examples. Select a revealed opponent in the companion window to compare matchup runes when available.
- **ARAM** uses Howling Abyss builds and spells, with your bench champions’ records in the last 20 client matches. It never swaps champions.
- **Blind pick** estimates the champion’s most played lane from OP.GG role samples, falling back to champion class. Choose another role in the full banner.
- **Swiftplay** offers Prepare runes for each lobby pick in the menu bar. This saves two separate pages as needed. Choose each saved page in its lobby slot yourself.

**On the loading screen**

- **Your plan** shows the goal, starting item and matchup tip when available.
- **Scout card** shows both teams as soon as the local client returns the roster. Ranks and Solo/Duo season win rates fill in as they arrive. The card stays through loading and the first 12 seconds on the game clock. Opening the scoreboard, shop view or HUD settings dismisses it early. The companion also shows both teams during loading. A player's champion pool loads from OP.GG only when you open their row.

**During the game**

Pinned cards stay visible while League has focus. Both sides use one size. Death, **P** and **Tab** bring up additional cards. Automatic layout keeps the jungler on the right.

- **In-game settings** open from the movable gear near the top right or **Option + Command + comma**. Open Marks for clickable lane, vision and buff controls. Keys shows the actual bindings and disabled groups. Under Edit layout choose a card, drag it or resize from its lower right. Choose a profile and optionally separate views by moment. Reset one card, reset all positions or restore all HUD defaults. [Keyboard and display guide](docs/companion-comparison.md)

- **Cards by moment** in Overlay settings controls the lane, shop, death and Tab views. In a match use **Gear → Cards** and choose the view to edit. Lane starts with the next item and the enemy jungler. Additional choices appear as data and space allow on each side. The current view shows the reason for any missing card. An enabled jungle card stays visible between reports. A neutral eye icon means there is no sighting. Hold the scoreboard key to click a temporary pin. Clicks still reach League. Standard Tab covers team comparison, damage mix, timers, the next item and jungle reports. Everything makes every module eligible, subject to screen space. [Review the layout and timer rules](docs/role-overlays.md#moments-and-timers).
- **[Play style and vision](docs/role-overlays.md)** considers your role, health, levels, item lead and respawns. Support gets ward timing, Control Ward buying and placement tips, and an ally to protect or a possible trade target. Check the actual map and cooldowns. Low health with Zhonya’s Hourglass in inventory can show its slot. Only you can activate it.
- **Lane shortcuts** are optional. Hold Control + Option and press T, M or Y for an enemy jungler sighting top, mid or bot. S toggles a missing opponent, H marks a ward and C clears your marks. The companion shows your notes. League exposes no reliable ping, ward position or lane departure feed. Objective and takedown timestamps show participation. Only a clear location event or your own mark gives a map side. Send pings yourself.
- **Role and matchup hints** connect item value differences, visible runes and team threats with the current role on Summoner’s Rift. The next-item card shows a brief prompt. The companion has the longer comparison, champion portraits, equipped items and spell and rune icons when available.
- **Game display** under **Settings → Overlay** follows League automatically. Choose your game monitor there if full-screen mode hides its window. Use **Settings → Status → Death** or **Shop** outside a game to check placement.
- **Shop** shows available gold and a [budgeted shopping list](docs/role-overlays.md#shop-budget-and-build-choices). Unavailable queued items stay in your plan. Match the shop key under **Settings → Overlay** to League (default **P**). Press the key again or **Escape** to dismiss the view. For mouse use, choose **Gear → HUD → Set gold button…** and click your gold amount within eight seconds. **Shop now** shows the cards manually. League does not report shop visibility. Merchant clicks and closing with the mouse can be missed, so cards expire after 20 seconds. Death and Tab take priority. Disable **Show shopping tips** to opt out.
- **While dead**, see respawn seconds, spendable gold, CS/min, kill participation, players alive and the last confirmed killer when available. Hold **Tab** to see more. Check **Settings → Status** if nothing appears. Under **Overlay activity**, check what was visible before switching away from League or preview the death panel, Tab, ARAM, champion select or TFT pin outside a match. Try Borderless mode if fullscreen hides overlays.
- **Live pace** in Everything or a custom layout compares CS, estimated gold and vision independently. Open the companion window for a minute chart with earlier games in the same role and queue. A dashed next-tier line is a projection from full-game rates when available. Use **Cards by moment** to choose when pace and coaching appear.
- **Purchase queue** in the companion window lets you put a suggested item first and track purchases. A temporary gap in player or inventory data hides the list until the same player and match return. This is separate from applying shop sets in draft.
- **Enemy spells** in Everything and in the companion window show equipped spells only. The client does not supply reliable enemy cast times.
- **Second screen** is optional under **Settings → Overlay → Second display**. Select **Automatic** or a specific display. The automatic League window fits the draft and live overview without scrolling. With **Show while holding Tab** enabled, hold **Tab** in League to see both teams, spell and item loadouts, defensive tools and item value. The team rows include the Solo/Duo season win rate (games played) and win ↑ or loss ↓ streaks of at least three recent Rift games. Missing or ambiguous data stays blank. Release Tab for the overview. This works with the game HUD turned off. The manually opened window keeps **Details** for charts and the queue. It shows champ select, live stats or a TFT plan independently of the in-game overlay, and hides if it cannot identify a separate display.
- **Buff timers** use the game clock. Hold **Tab** and click **Red** or **Blue** when a shared buff drops. The default 4:00 window is a manual estimate. Click **Taken** after pickup. You can also use the menu bar or enable **Buff shortcuts**. [Controls and timing assumptions](docs/game-progress.md#buffs-and-objectives)
- **Next item to buy.** The advice changes when the enemy team builds new items.
- **Enemy damage mix** (AD or AP) and **item gold lead** by lane.
- **Spike alerts** when an enemy completes a major item or reaches level 6, 11 or 16.
- **Enemy jungler line** uses takedowns and objectives. Before 14 minutes, a brief gold edge highlights fresh events involving your lane partner or a nearby river objective. You can turn off **Highlight lane events**. The feed cannot show movement or predict a gank.
- **Your goal** with live progress.
- **ARAM augments** in ARAM games.

**After the game**

- **Death review.** Each death gets a likely cause, for example a jungler gank or a teamfight. Treat it as a hint, not as a fact.
- **Review by minute** in the recap. Select a metric and a minute to inspect its measured value and available comparisons. Up to three timestamped practice suggestions focus on the largest gaps or recorded deaths. Gaps in sampling remain blank.
- **Pace per minute** compares CS, gold earned, time crowd-controlling other champions and vision score when available. [How ranked comparisons work](docs/game-progress.md#ranked-comparisons)
- **Your last 10 games.** Patterns across recent games, in the menu bar window.

**Always**

- **One goal per game.** Pick one before the game: deaths before 14:00, CS at 10:00, CS per minute at 20:00, kill participation, deaths this game or gold at 15:00. You can set your own targets.
- **Tilt guard.** A calm break reminder after a loss streak or after a long session.
- **Update notice.** When a newer version is out, the menu bar window offers the install command to copy. The app never updates itself.

<p align="center"><img src="docs/images/settings-goals.png" alt="Goal targets in Settings" width="440"></p>

<table align="center">
<tr>
<td valign="top"><img src="docs/images/popover-in-game.png" alt="The menu bar window during a game" width="300"></td>
<td valign="top"><img src="docs/images/popover-client.png" alt="The menu bar window in the League client" width="300"></td>
</tr>
</table>

Builds come from OP.GG when "Use OP.GG builds" is on (Settings > General). With it off, the app uses its own built-in builds and makes no OP.GG requests. Overlay position, size and the optional lines are in Settings > Overlay.

## Requirements

- macOS 26 or later, Apple Silicon
- League of Legends in any window mode (Full Screen, Borderless or Windowed)

## Install

```bash
curl -fsSL https://ganksense.app/install.sh | bash
```

The script downloads the app, checks it, puts it in `/Applications` and opens it. Look for the eye icon in the menu bar.

The app is not notarized by Apple yet, so a browser download would be blocked. A `curl` download is not. You can read the script first: [`scripts/install.sh`](scripts/install.sh).

To update, run the same install command again. Your settings and history are kept.

To remove the app and keep your data, run this before moving the app to Trash. Supported versions unregister the login item and clear the app’s notifications. If you have an older version, check Login Items and Notifications in System Settings.

```bash
curl -fsSL https://ganksense.app/uninstall.sh | bash
```

For a clean uninstall, this command also permanently deletes the current user’s settings, game history, app-created backups, saved state and caches. This data is shared across installations. It leaves downloaded installers, macOS-managed logs and permission records, and changes you applied in the League client in place.

```bash
curl -fsSL https://ganksense.app/uninstall.sh | bash -s -- --purge
```

## Privacy

Local history excludes identified custom and bot games. Corrupt settings and damaged history files are backed up in the app data folder before recovery. Read more about [client recovery and game identity](docs/client-endpoints.md#recovery-and-game-identity).

ganksense only uses Riot's official local APIs and public static data. It does not read game memory, does not press keys or move the mouse, and has no accounts and no telemetry.

- **Local data** in `~/Library/Application Support/ganksense` includes your settings, date, champion, role, queue, result, goals, KDA, CS, gold estimates, gold earned, crowd control, vision score, aggregate pace comparisons and rank changes. Game records can include minute samples of CS, estimated gold and vision, team champions, spells and positions, event times, deaths, killer champions, death locations and lane gold and XP differences. The app does not extract player names for storage. Your private matchup notes are saved as typed. Avoid personal details on shared Macs.
- **Riot:** public item and champion data from `ddragon.leagueoflegends.com`.
- **TFT** can automatically check CommunityDragon for public set data and artwork. Turn off automatic catalog updates and image loading independently in General. With OP.GG enabled, public comp and item requests send the language or a unit or item ID. Decks are cached for up to 24 hours. Named plan preferences and favorites are saved by set in settings. The current pin and practice board stay in memory. Results stores only your own match summaries locally. Delete them under Results or clear history and caches.
- **ganksense.app** provides the latest public release information once a day. The request contains no data about you or your games, though like any web request it shows your IP address. You can turn it off with "Check for updates" in Settings > General.
- **OP.GG** (only with "Use OP.GG builds" on): your champion, role and game mode for builds; the lane opponent for matchup tips; the ARAM augment list. When you open a player's row on the scout card, that player's Riot ID and region are sent once to load their champion pool. Nothing from OP.GG is cached under a player's name.
- **League client:** the app reads your lobby, champ select and match history from the local client. It writes to the client only to accept a match (if auto-accept is on) and to apply a rune page, spells and an item set on click. Item sets are saved as a collection. The app preserves other sets, checks for concurrent edits and verifies the result. A custom set named ganksense blocks import.
- **Diagnostics** show recent overlay changes and provider activity in memory. Copy diagnostics includes timings, display decisions, roles, request counts and response status without player names, credentials or response bodies.
- **Your control** in Settings → General → Privacy lets you open the data folder or delete game history, notes and caches. Deleting history keeps settings.

## Permissions

Notifications are optional. Depending on macOS privacy settings, observing configured keys may require Input Monitoring. You can use the gear for manual marks without keyboard shortcuts. The app does not read screen pixels.

- During a supported foreground game the app samples shortcut states. With existing Input Monitoring access and shopping tips enabled, it also checks key-down events for the shop key, Enter and Escape to catch brief taps. It never reads typed text. Optional gold-button detection compares left clicks to one saved point for the chosen map and window size. **Forget position** or **Reset overlay** clears it. No click history is saved. Optional mark shortcuts register with macOS during play. The mark editor excludes number keys to avoid self-casting item slots. Do not use the former Option + number bindings. You can still trigger League actions on keys the game uses. With click pinning enabled, a left click on a HUD card while holding the scoreboard key can pin it. Ordinary cards pass clicks to the game. The gear, quick panel and explicit layout editor accept clicks. No typing history is collected or sent to the game.
- To place the overlay and the champ select banner, it checks window bounds and stacking order for League and GankSense. It uses no screen images or window titles.

## Legal

ganksense isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. League of Legends and Riot Games are trademarks or registered trademarks of Riot Games, Inc.

## Building and downloading macOS packages

Run `./scripts/package.sh` followed by `./scripts/dmg.sh` on an Apple Silicon Mac with Xcode 26.
The disk image and the existing installer ZIP contain the same ad hoc signed app.
They are not notarized. Gatekeeper may block opening a browser download.

In GitHub Actions, open a successful **macOS packages** run and download
**ganksense-macos-arm64** under Artifacts. Extract it and run
`shasum -a 256 -c ganksense.dmg.sha256 ganksense.zip.sha256` in the extracted directory.
Only tagged builds pin an exact release URL in the installer. Use the website installer for updates.

Push a tag matching the version in `Resources/Info.plist` (for example `v0.2.1` or
`v0.2.1-preview.2`) to stage a draft GitHub release after the macOS tests and packaging
succeed. Check the files before publishing. Branch, manual and pull request builds only
upload artifacts. This workflow does not update the website or its version feed.

See the [manual Mac checklist](docs/preview10-checklist.md) for display, gameplay, language and client checks.
