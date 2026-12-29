# Teamfight Tactics

Open **Teamfight Tactics** in the ganksense menu bar popover or right-click menu. The library works with the game closed. Search for an item, try a component pair such as `Bow + Tear`, or use the crafting grid. The offline snapshot covers 36 standard recipes and three Tactician items for Set 19, patch 19.2. Check the current client after a patch. Set-specific emblems are excluded.

## Show a reference while playing

1. Select **Pin recipe** or enter a short personal note and choose **Pin note**.
2. Enable **Show pin in TFT** and choose the left or right screen edge.
3. Switch back to the game. The panel ignores clicks and hides when you switch apps. To remove it, turn the switch off or clear the pin in the reference window.

A dedicated Teamfight Tactics window is identified by its foreground bundle ID. The shared League game window additionally requires an in-progress TFT session reported by the local client. If the window or session cannot be identified, use the reference window manually. The app reads window owner IDs and bounds. It does not capture the screen, read memory, inspect the shop or automate play.

## Last finish

When the local League client supplies matching game and end-of-game IDs, **Last finish** shows your placement and available units, stars and items. A delayed or incomplete result may be missing. TFT results stay out of League history, coaching and tilt metrics. The latest result is held in memory until the client disconnects. Pins and personal reference text last until ganksense quits.

The optional local routes are `/lol-gameflow/v1/session` and `/lol-end-of-game/v1/tft-eog-stats`. Both can change with client updates. The dedicated TFT bundle ID and local payloads need confirmation in a live Mac match. This feature is experimental. It does not imply Riot endorsement.
