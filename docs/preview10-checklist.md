# Preview 10 manual checks

Record the build, macOS version, League or TFT patch, resolution, monitor arrangement and display settings. These are manual checks. Generated fixture images do not verify game window behavior.

- [ ] Fullscreen and Borderless with League on the external Dell and GankSense on the other display. Repeat with automatic and explicit display selection.
- [ ] Hold Tab and release it several times. Confirm that the companion changes views and the HUD stays on League. Inspect the last detected key in Status.
- [ ] Die, open and close the shop with the assigned key and respawn. Check the right-side purchase panel and the size of both sides. Test opening and closing by mouse separately. League exposes no reliable mouse-shop event. Check the manual Shop command too.
- [ ] Cmd-Tab while loading, return through the Dock and wait at least a minute. Check the foreground requirement for the scout card and the quick panel. Check the first click and Q, W, E and R while open.
- [ ] Test a brief live-feed interruption. Verify frozen timers, dimmed panels and recovery. Let another interruption exceed three seconds.
- [ ] Check the minimap on both sides, the target frame, chat, notch, increased contrast and readable text at 1440×900, 1512×982, 1920×1080, 2560×1440 and 3440×1440.
- [ ] German League client with Zerschmettern and Heilen, localized item names, bot-lane quest boots, ADC inventory and sale behavior.
- [ ] Swiftplay objectives and soul progression, ARAM Mayhem ready check, an unknown queue and a bot/custom game excluded from history.
- [ ] Check foreign ranked results with zero reported losses, an idle lobby websocket and the career position averages route. Profile a full match with Instruments before optimizing.
- [ ] Refresh Set data and load portraits before a TFT game. Select a comp and cycle its static pages. Confirm no lobby pin, no changing suggestions during play, and correct local results and deletion afterward.
- [ ] With League closed, check the standalone TFT process under Status in both lobby and game. Record only the two HTTP status codes. Confirm no League polling, other boards or TFT gold probes.

## Jungler and player overview follow-up

- [ ] Start on the Rift with the enemy jungler visible on the right before their first event. Mark a lane, wait for the mark to expire, then test Tab, shop and death with each matrix option on and off. Check a small screen with a long timer list. ARAM should have no jungler card.
- [ ] Open a match with slow or unavailable ranks. Check the game and companion during loading, then the 0:12 cutoff. On separate starts try Tab, the shop shortcut and the gear. Returning from another app should show only a still-current card.
- [ ] Hold Tab and compare names, Solo/Duo rates, game counts and streak arrows with the client, including two players with the same name and different tags. Check a seven-item row in English and German and the no-art setting.

## Preview 10 additions

- [ ] Set macOS to English and League to German, then reverse them. Check the detected locale, both manual overrides, item names and the offline fallback.
- [ ] Drag the gear, mark all lanes, clear them and verify the companion updates. Test Control + Option mark keys, registration failures and the clickable fallback. Check the League key bindings before playing.
- [ ] Move and resize a card in each profile. Switch Tab, shop and death views, restart, then reset one and all cards. Confirm ordinary cards still pass clicks through. Hold Tab over moved timers and check pickup marks.
- [ ] Confirm champion, rune, spell and item images on the second screen. Disable automatic images, reset the overlay and check the download preference is unchanged.
- [ ] In TFT choose two traits and several units, exclude a champion, inspect a recipe and save a plan. Check the lobby, a confirmed match and a missing API. Verify the pinned team stays static, both surfaces show art and the next set discards old decks.
