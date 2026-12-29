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

- **Banner above the client** with the rune page (one click applies it), the core build and summoner spells for your pick.
- **Lane matchup** against your likely opponent, ban ideas, your own record on the champion and into that opponent, and team composition warnings.

**On the loading screen**

- **Scout card** for both teams: rank and season win rate, plus flags such as likely smurf, one-trick, win or loss streak, new on the champion and duo. Ranks come from your local client. A player's champion pool loads from OP.GG only when you open their row.

**During the game**

Pinned cards stay visible while League has focus. Press **P** for shopping or hold **Tab** to expand the view. Death also brings up spending advice. Both edges share one scale and automatic placement keeps the jungler on the right.

- **Option + Command + comma** opens or closes in-game settings. Inside the panel use **Option + Command** with **1** to restore the HUD, **2** to toggle it, **3** to toggle Tab and **4** to show shopping advice for 20 seconds. Disable this shortcut under **Settings → Overlay**. System dialogs and links can still switch apps.
- For support, check the **Control Ward** line for a purchase or placement tip. Watch for known objective respawns. Reset for wards 61–90 seconds before, ward approaches with cover 30–60 seconds before, and use safe over-wall vision in the final seconds. A map-side cue on the jungle card labels a recent objective event or a manual mark. No live location or approach route is available.

- **Always visible** under **Settings → Overlay → Arrange overlay** lets you pin cards independently of Tab. The suggested pins are play style and vision, the next item and recent enemy jungler events. Click one visible card to keep it until you click again or its data disappears. Clicks pass through to League. Disable **Click cards to pin** to stop checking the left mouse button.
- **[Play style and vision](docs/role-overlays.md)** considers your role, health, levels, item lead and respawns. Support gets ward priorities and an ally to protect or a possible trade target. Check the actual map and cooldowns. Low health with Zhonya’s Hourglass in inventory can show its slot. Only you can activate it.
- **Lane shortcuts** are optional. While playing, hold Option and press 5, 6 or 7 to mark a jungler sighting top, mid or bot. Option + S marks a missing opponent and reminds you after five seconds. Press it again on return. Option + H marks an enemy ward for a short reminder. Option + 0 clears your marks. Send any pings yourself. League can still act on these shortcuts. No player coordinates, ward visibility or lane departures are available in the live feed. Objective and takedown timestamps describe participation, never proximity.
- **Game display** under **Settings → Overlay** follows League automatically. Choose your game monitor there if full-screen mode hides its window. Use **Settings → Status → Death** or **Shop** outside a game to check placement.
- **Shop** shows available gold and purchase guidance. Press **P** again or **Escape** to dismiss the shopping view. It times out after 20 seconds. League does not report shop visibility, so opening it with a mouse or a remapped key can be missed. While dead, the respawn view stays up independently. Disable **Show shopping tips on P** in Overlay settings to opt out.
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
- **League client:** the app reads your lobby, champ select and match history from the local client. It writes to the client only to accept a match (if auto-accept is on) and to save a rune page when you click apply.
- **Your control:** Settings > General > Privacy has "Show in Finder" and "Delete all data".

## Permissions

ganksense needs no macOS permissions. It does not ask for Input Monitoring, Screen Recording or Accessibility. It may ask to send notifications, which is optional.

- During a supported game with League in front, enabled shortcuts check Tab, modifiers, P, Escape and Enter for display, dismissal and chat. Quick settings check Option + Command + comma and, while open, 1–4 with the same modifiers. Lane marks use Option + 5/6/7, S, H or 0. Click pinning checks the left mouse button over the HUD. Nothing is recorded.
- To place the overlay and the champ select banner, it checks the bounds and order of League and GankSense windows. It uses no screen images or window titles.

## Legal

ganksense isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. League of Legends and Riot Games are trademarks or registered trademarks of Riot Games, Inc.
