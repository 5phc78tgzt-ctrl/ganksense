# Teamfight Tactics

Open **Teamfight Tactics** in the ganksense menu bar popover or right-click menu. The planner and library work even with League closed. To use another monitor, move this window or select **Settings → Overlay → Second display**. When the client identifies a TFT lobby or game and a separate display is available, the automatic panel shares your plan with the regular window.

## Try a plan

The planner starts with example values. Enter your own choices to compare scenarios. No board, shop, augment, opponent or round is read from the game.

| Page | Enter | What to compare |
| --- | --- | --- |
| **Economy** | Strategy, stage, round, HP, level, remaining XP, gold and reserve | Illustrative level timings, interest, rolls that fit the reserve and leveling costs. Leave XP at zero if unknown. Adjust for modifiers in your game. |
| **Team** | Carry, tank, opposing threat, board, bench, shop and wish list | Upgrade copies, trait overlap, possible swaps, individual shop costs and matchup ideas. Each purchase assumes the same starting gold. |
| **Formation** | Select a unit, then another cell to move or swap it | A four-row sketch facing the opponent. Positions initially follow your Board entries. Replacing a name keeps its slot. Reset layout to restore list order. |
| **Items** | Carry type, loose components and carousel or anvil offers | Complete recipes, missing pieces, example holders and matchup trade-offs. Try an offer like `Ahri + Sword`. Recipes can compete for the same components. |
| **Augments** | Names or broad effects like `reroll, XP, tank` | How different effect categories could fit the entered strategy, health, upgrades and holders. Check the in-game tooltip for restrictions. |

Type names separated by commas or add them from **Set data**. Enter repeats for individual copies and use `Ahri*2` for a two-star unit or `Ahri*3` for three stars on the board or bench. A semicolon or line break makes commas part of names for that whole field. Each field supports up to 24 labels of 40 characters each. **New plan** clears the planner and its pinned line. The plan lasts until you quit.

## Set data and library

**Set data** starts with a bundled reference. Search for champions by trait, role or name. Use **Add to** to choose a destination. Add items to offers or augments to the list of choices.

**Refresh** requests public English data from [CommunityDragon](https://raw.communitydragon.org/latest/cdragon/tft/en_us.json). **Daily until quit** refreshes immediately and every 24 hours while enabled for this launch. Both are optional. No game inputs are sent. If the request fails or the tables are incomplete, the planner keeps the most recent validated download, including across launches. The bundled snapshot is the fallback when no usable cache exists. Check the set and date against your client. Level routes, spending assumptions and strategic examples are illustrative and can become outdated. See [data coverage and sources](tft-planning.md).

**Library** always uses its offline snapshot. Search an item or a pair such as `Bow + Tear`, or use the crafting grid. It covers 36 standard recipes and three Tactician items for Set 19, patch 19.2. Set-specific emblems are excluded.

### Item icons

The planner, recipes, crafting grid, catalog and pinned recipes include offline symbols. Use the item name and the two component names to confirm a recipe.

To load artwork for a refreshed set, open **Set data → Refresh**. When the feed contains image paths, choose **Load item art**. This optional request downloads all available item and component images for the set from CommunityDragon. The choice of images is independent of your board, shop, searches and pins. Images stay in memory until the catalog changes, you clear the cache or you quit. Missing images keep their offline symbols.

## Show a reference while playing

1. Click the pin beside a plan line or catalog recipe. In **Library**, select **Pin recipe** or enter a short personal note and choose **Pin note**.
2. Enable **Show pin in TFT** and choose the left or right screen edge.
3. Switch back to the game. The panel ignores clicks and hides when you switch apps. To remove it, turn the switch off or clear the pin in the reference window.

The pin is a snapshot. Edit the plan and pin the new line to update it. Changing the catalog clears plan and catalog pins. Personal notes and library pins remain.

A dedicated Teamfight Tactics window is identified by its foreground bundle ID. The shared League game window additionally requires an in-progress TFT session reported by the local client. If the window or session cannot be identified, use the reference window manually. The app reads window owner IDs and bounds. It does not capture the screen, read memory, inspect the shop or automate play.

## Last finish

When the local League client supplies matching game and end-of-game IDs, **Last finish** shows your placement and available units, stars and items. A delayed or incomplete result may be missing. TFT results stay out of League history, coaching and tilt metrics. The latest result is held in memory until the client disconnects. Pins and personal reference text last until ganksense quits.

The optional local routes are `/lol-gameflow/v1/session` and `/lol-end-of-game/v1/tft-eog-stats`. Both can change with client updates. The dedicated TFT bundle ID and local payloads need confirmation in a live Mac match. This feature is experimental. It does not imply Riot endorsement.
