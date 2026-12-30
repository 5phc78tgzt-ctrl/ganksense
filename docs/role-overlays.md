# Role cards for Summoner’s Rift

Open **Settings → Overlay → Cards by moment**. The next purchase and the enemy jungler appear in lane by default. Choose Play style and vision to add role-specific prompts. Hold the scoreboard key to click a temporary pin. Clicks pass through to League.

Turning on **Show enemy jungler line** pins it in lane. Use the matrix for Tab, death and shop. The card retains a slot on crowded layouts. An older extra pin or a large timer table may give way. A crossed-out eye means no sighting. The card shows the champion when known and stays neutral after a mark expires. A recent objective can provide location evidence. A takedown identifies the champions involved. Keep checking League’s map for their actual positions.

## Teams during loading and on Tab

The loading card shows each player before all ranks arrive. It closes at 0:12 on the game clock or earlier when you use the scoreboard, shop view or in-game settings. Opening another app hides it. If you connect later, hold the scoreboard key to see the teams in the companion window.

On the team rows, **55% (40)** means 22 wins in 40 ranked Solo/Duo games this season. **↑3** and **↓3** mean three recent Rift wins or losses in a row. These streaks use qualifying Rift games in the last 20 client matches, excluding remakes. They may include several Rift queues. The season percentage needs both win and loss counts. A missing rank or unreliable identity leaves the corresponding value blank. These views reuse the in-memory roster and request no additional OP.GG data.

## Read the card

| Position | Live comparison | What to check next |
| --- | --- | --- |
| Top | CS and level differences against the opposing top laner | When behind, keep the wave close. When ahead with vision, look for a slow push before recalling. Later, compare the side wave with the next objective. |
| Jungle | CS per minute and recorded epic monster events you participated in | Check your exit on the first clear. Before an objective, compare lane priority, ally health and Smite availability in League. |
| Mid | CS difference and kill participation | Cover one flank if pressured. If you have time to push, check whether you can move with your jungler. |
| Bot | CS and level differences against the opposing carry | Check whether your support is alive and can follow before trading. In teamfights, target someone you can reach safely. |
| Support | Vision score and kill participation | Cover your carry. Pressure the enemy carry only with follow-up. Later, consider protecting a living ally with a lead in kills or levels. |

A positive CS or level difference means you lead your role opponent. The app omits ambiguous opponents and missing readings. Kill participation requires a full team with takedown data and at least one team kill. A jungler's recorded assists count toward epic events. This count cannot tell you where an opponent is now.

**Play safe** takes priority with low health, a recent relevant event, an active missing mark, fewer allies alive or a level or item disadvantage. **Look for pressure** requires a healthy player and a lane advantage during the early game. **Play balanced** is the fallback. These are situational prompts, not predictions. Check the actual wave, spacing, vision and cooldowns before acting.

For support, check the gold line on the vision card before a recall or while dead. Finish an affordable item first. With spare gold and space, buy a Control Ward (pink). The price comes from the item catalog when available. Check the support quest slot in the shop if your inventory looks full. If you already carry a pink, the line switches to placement advice.

For a known objective respawn, reset for wards with 61–90 seconds left. With 30–60 seconds left, push with allies and ward their approach. Put a pink in the pit only if your team can defend it. With less than 30 seconds left, ward over a wall from safety. When behind, cover your own entrance first. The app cannot tell which bushes are safe or already warded.

The jungler card defaults to the right. Arrows label the map side of a recent objective event involving the jungler or your own sighting. The event time and age matter. No arrow predicts a gank route. A takedown alone cannot establish map side.

Support gets two ward priorities by default. Early suggestions cover entrances and bot brush. Later, prepare the route toward the objective with a teammate. When pressured, choose cover on your side first. Enable **Ward advice for every role** for other positions. The app cannot see your coordinates, available ward charges or existing enemy wards.

## Why an item is suggested

**Next buy** explains the item against visible builds, champions and the current purchase plan. The **Team builds and damage** card compares estimated physical and magic damage on each side. Its AD and AP percentages describe a model based on champions, items and kills. They are not damage-meter readings. Pin this card or hold Tab with the Standard preset.

When healing is a concern, check who already carries Grievous Wounds. Applying it again to the same target does not stack the reduction. A second source can help if your existing carrier cannot reach another fight or target. Check the application condition in the item tooltip. The app only labels anti-heal missing when it can read all five inventories. Armor, MR, penetration, crit reduction and tenacity prompts are conditional. Tenacity cannot shorten every control effect.

**Defensive tools** shows known items and spells on you and living enemies. It includes passive defenses, which can be unavailable after use. This is a loadout list, not proximity or cooldown detection. At 25% health or below, the role card can remind you to check up to two active items or defensive spells, such as Zhonya’s, Locket, Redemption, Mikael’s, QSS, Heal or Barrier. Check range, cast delays and cooldowns yourself. The app never sends gameplay input.

## Manual reminders

Enable **Lane shortcuts** to use these while League has focus. They never send game input. League may also act on these keys.

| Shortcut | Local effect |
| --- | --- |
| Control + Option + T, M or Y | Record an enemy jungler sighting in top, mid or bot. A same-lane mark gets a short caution. The note expires after 90 seconds or on a newer known event. |
| Control + Option + S | Mark a missing opponent. Check for a missing ping after five seconds. Press again to clear when they return. The note expires after 30 seconds. |
| Control + Option + H | Mark a ward you spotted. A seven-second reminder prompts you to ping enemy vision yourself. |
| Control + Option + C | Clear the marks. |

The separate jungler row shows the game time and age of a confirmed takedown or objective event. A participant fighting a bot laner may be anywhere on the map. A highlighted row is a reason to check the minimap. It does not imply a detected approach. A low-health prompt for Zhonya’s Hourglass shows an inventory slot only. It cannot verify cooldowns or activate the item.

## Sources and limits

- [Rift Companion](https://github.com/mgiu96411/rift-companion#readme) documents pinned builds, matchup information and Tab gold comparisons. [Warden](https://github.com/snacbot/warden-releases#readme) describes objective timers and CS, gold, kill participation and vision benchmarks. These are feature references. The advice above uses GankSense's own heuristics.
- [Jungle Splits](https://github.com/Thiscesarr/jungle-splits#readme) describes timed clears in the Practice Tool. GankSense avoids guessing live enemy routes or clearing times from CS.
- Reports in Riot’s developer tracker describe [missing live bot boots](https://github.com/RiotGames/developer-relations/issues/1238) and [quest and charge limitations in spectator and replay feeds](https://github.com/RiotGames/developer-relations/issues/1211). The Bot stance uses CS context and a level comparison. It excludes item-value leads from the pressure decision because the role slot can be missing. Other item-value cards are estimates.

## Shop budget and build choices

Use the configured shop key or **Gear → HUD → Shop now**. For the fixed gold counter, choose **Set gold button…** and click the middle of the gold amount within eight seconds. The helper accepts a point in the bottom quarter of the playfield. A saved point follows a moved window of the same size and map type. Set it again after changing the HUD, map type or window size. **Forget position** clears it. It cannot identify a moving merchant or see League's shop window. Escape dismisses the view and a 20-second timeout covers mouse-only closes. The scoreboard and death take precedence. Check **Settings → Status → Last shopping view request** for the most recent source and time, then **Cards by view** for the visibility decision.

The shop selects a combination of unowned recipe parts within one gold budget. An earlier recipe branch wins a tie. A queued item can become **Currently unavailable** after a purchase or a build change. It stays in the queue until you buy or remove it, switch players or leave the match.

A full Grievous Wounds item requires a completed core item first. A component can appear as an optional purchase against an equipped healer or one with a kill. Allied coverage reduces its priority. Armor and MR stacking calls for percentage penetration or a reduction effect. Defensive boot overrides are reserved for tanks and fighters.

On Summoner’s Rift, [the Live Client can omit a bot laner’s quest boots](https://github.com/RiotGames/developer-relations/issues/1238). The app carries an observed upgraded pair into the item estimates if it disappears without a corresponding gold increase. This is a local estimate. A simultaneous purchase and sale can obscure the refund. Boots that never appeared in the feed cannot be recovered.

## Visibility and shortcuts

A missed poll dims the current cards for up to three seconds after the last good sample. Timers use the frozen game clock. Missing player identity, loss of foreground and opening the menu bar popover hide the HUD. Windowed play uses the visible intersection with the game window.

In Settings → Overlay match the scoreboard and shop keys to League. In Keys, enable marks and choose a modifier and a letter. Avoid in-game bindings. Use the clickable Marks page on the gear or the companion if registration fails. A missing lane can be marked explicitly and cleared on return. No automatic ping is sent.

A recent objective event and a manual mark are location evidence. A fight involving another champion gives no reliable coordinate. The age beside the last location keeps increasing even after a later fight.

## Moments and timers

| Moment | Default content | Limit |
| --- | --- | --- |
| Lane | Next purchase and jungle report | All selected cards that fit, plus one short alert |
| Shop | Budgeted basket and next item with context | 2 |
| Death | Respawn and wallet, objective, one tip, shopping | 4 |
| Standard Tab | Team item comparison, damage, timers, item and jungle | 6 |
| Everything Tab | All available cards | Space permitting |

In **Gear → Cards** select Lane, Shop, Death or Tab and click a row to change that view. Lane choices and temporary scoreboard pins stay out of the other views. Each side fits cards independently at a readable size. The current view shows which cards are waiting for data or space. A goal needs a configured target, some cards need a specific mode, and an event alert only has content during a trigger. Set the minimap side, League HUD scale and background opacity under Display. Increased Contrast takes precedence.

The [26.1 patch notes](https://www.leagueoflegends.com/en-us/news/game-updates/patch-26-1-notes/) cover the [Swiftplay](https://wiki.leagueoflegends.com/en-us/Swiftplay) changes. Baron first spawns at 20 minutes in Classic and 12 in Swiftplay. In Swiftplay two elemental kills on one team give soul, only two elemental dragons spawn in total, and Elder replaces any remaining dragon at 15 minutes. A zero countdown means the public schedule says the objective is due. Missed events may make this inaccurate. Crest pickups always require your mark. No enemy cooldown is tracked.

The HUD has one brief event slot. Turn **Spike** off under **Gear → Cards → Lane** to suppress it. It can show a public objective, a numbers advantage, a component crossing the wallet threshold, a lane or jungle spike, or a remembered OP.GG skill priority when a point is unspent. The priority is the matching draft order. Disable this hint with Skill priority. No keystroke or ping is sent.

CI exports fixture renders in the macos-preview-screens artifact. These are isolated SwiftUI views with neutral backgrounds. Check them against League on hardware before treating them as proof of window visibility.

## Language and fixture images

The game client supplies the language via its local region and locale response. Override it in General and optionally keep item names in the client language. The last confirmed locale is retained. The interface supports English and German. Unknown translations, some generated lines and third-party text can appear in English. Item and champion comparisons still use IDs.

The macOS CI artifact named macos-preview-screens includes Lane, Shop, Death, Tab, quick settings, Comps, comp detail and TFT reference scenes. It contains light and dark renders at 1440×900, 1512×982, 1920×1080, 2560×1440 and 3440×1440. See the [Mac checks](preview10-checklist.md) for what still needs to be tested with a game open.
