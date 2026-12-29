# ganksense

A small macOS menu bar app for League of Legends. It helps from queue to post-game: it scouts the lobby, suggests runes and builds in champ select, shows a quiet overlay during the game and explains your deaths afterwards.

Works in Summoner's Rift games (draft, ranked, blind, quickplay, Clash), the Practice Tool and ARAM. Other modes, such as Arena, are ignored.

<table align="center">
<tr>
<td valign="top"><img src="docs/images/overlay.png" alt="The in-game overlay" width="280"></td>
<td valign="top"><img src="docs/images/review-defeat.png" alt="The death review after a game" width="340"></td>
</tr>
</table>

## What it does

**In the queue**

- **Queue clock** in the menu bar while you search for a game.
- **Auto-accept** and a **match found notification**, both optional.

**In champ select**

- **Banner above the client** with runes, items and spells. Click Apply to select the ganksense rune page, set spells and replace the ganksense item set for your champion and map. Changes you make to spells during select take priority. Set your Flash key under Settings > General.
- **Draft steps** show three available ban ideas, up to five familiar picks with your local matchup record and likely team damage mix, then the final build and a warning if the active rune page differs. OP.GG rates show the sample size and the patch used for the build cache. Under 150 games, or five for personal records, the banner marks the sample as small.
- **ARAM** uses Howling Abyss builds and spells, with your bench champions’ records in the last 20 client matches. It never swaps champions.
- **Blind pick** estimates the champion’s most played lane from OP.GG role samples, falling back to champion class. Choose another role in the full banner.
- **Swiftplay** offers Prepare runes for each lobby pick in the menu bar. This saves two separate pages as needed. Choose each saved page in its lobby slot yourself.

**On the loading screen**

- **Your plan** shows the goal, starting item and matchup tip when available.
- **Scout card** for both teams: rank and season win rate, plus flags such as likely smurf, one-trick, win or loss streak, new on the champion and duo. Ranks come from your local client. A player's champion pool loads from OP.GG only when you open their row.

**During the game**

The overlay is hidden by default. It appears when something important happens, while you are dead, or while you hold **Tab**. It can show:

- **Next item to buy.** The advice changes when the enemy team builds new items.
- **Enemy damage mix** (AD or AP) and **item gold lead** by lane.
- **Spike alerts** when an enemy completes a major item or reaches level 6, 11 or 16.
- **Enemy jungler line**: where the jungler last showed up, from the kill feed and objectives only (never positions).
- **Your goal** with live progress.
- **ARAM augments** in ARAM games.

**After the game**

- **Death review.** Each death gets a likely cause, for example a jungler gank or a teamfight. Treat it as a hint, not as a fact.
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

To remove the app:

```bash
curl -fsSL https://ganksense.app/uninstall.sh | bash
```

To also delete your settings and game history:

```bash
curl -fsSL https://ganksense.app/uninstall.sh | bash -s -- --purge
```

## Privacy

ganksense only uses Riot's official local APIs and public static data. It does not read game memory, does not press keys or move the mouse, and has no accounts and no telemetry.

- **Stored on your Mac only:** your settings and your game history (date, champion, role, result, goal result, and each death with its time and killer champion). Other players' names are never stored. Folder: `~/Library/Application Support/ganksense`
- **Riot:** public item and champion data from `ddragon.leagueoflegends.com`.
- **ganksense.app:** once a day the app downloads `version.json` to see if a newer version is out. The request contains no data about you or your games, though like any web request it shows your IP address. You can turn it off with "Check for updates" in Settings > General.
- **OP.GG** (only with "Use OP.GG builds" on): your champion, role and game mode for builds; the lane opponent for matchup tips; the ARAM augment list. When you open a player's row on the scout card, that player's Riot ID and region are sent once to load their champion pool. Nothing from OP.GG is cached under a player's name.
- **League client:** the app reads your lobby, champ select and match history from the local client. It writes to the client only to accept a match (if auto-accept is on) and to apply a rune page, spells and an item set on click. Item sets are saved as a collection. The app preserves other sets, checks for concurrent edits and verifies the result. A custom set named ganksense blocks import.
- **Your control:** Settings > General > Privacy has "Show in Finder" and "Delete all data".

## Permissions

ganksense needs no macOS permissions. It does not ask for Input Monitoring, Screen Recording or Accessibility. It may ask to send notifications, which is optional.

- To show the overlay while you hold **Tab**, it reads only whether the Tab key is down. Nothing is recorded.
- To place the overlay and the champ select banner, it reads only the position of the League windows, never their contents or titles.

## Legal

ganksense isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. League of Legends and Riot Games are trademarks or registered trademarks of Riot Games, Inc.
