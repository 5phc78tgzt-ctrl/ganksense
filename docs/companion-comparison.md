# Companion features and controls

## Where to look

Open the **display icon** in the menu bar popover to keep a resizable window on any screen. **Settings → Overlay → Second display** opens an additional panel automatically for detected League drafts, matches and TFT sessions. It hides when it cannot identify another display. Move the regular window yourself if you want to keep it open between games.

| Phase | Companion window | In or above League | Changes you control |
| --- | --- | --- | --- |
| Lobby and queue | Goal, recent form, history, Swiftplay picks when available | Ready notification if enabled | Prepare a rune page per Swiftplay pick, configure ready checks and notifications under General |
| Draft | Local pick history, ban ideas, opponent selection, rune page, spells, skill order, item plan and matchup notes | Banner changes with ban, pick or finalization. A local pick intent or active pick can preview a champion before lock-in. | Choose a revealed opponent or keep Automatic. Use the matchup page when available or select standard. Click Apply after lock-in. Flash preference is in General. |
| Live | Teams, spell loadouts, keystones, KDA, CS, items, pace targets, purchase queue, components and contextual tips | Tab for detail, P for shopping, automatic death panel, optional persistent pace, goal or tip, quiet event highlights | Add up to six available suggestions to a local purchase queue. Purchases leave the list. The overlay skips unavailable choices and respects starter items. The queue resets each game. |
| Review | Open the last game or browse history, role comparisons, goals and notes | Post-game review | Change the next goal or record a private reminder |
| TFT | [Manual economy, shop, formation, trait, item and augment planner](teamfight-tactics.md) | One click-through reference pin | Choose the pin, side and catalog refresh preference. Check the [data limitations](tft-planning.md). |

**Counterpicks** use OP.GG only when enabled. The banner queries the opponent in your role, even with no pick intent. It filters bans, unavailable picks and allied hovers, requires at least 150 games and a win rate above 50%, and labels uncertain lane assignments. With multiple plausible opponents use the opponent menu. Role examples and personal results remain separate. No pick is applied.

**Duo and team fit** use the assigned ADC and support positions, including allied intent. Ambiguous assignments leave the pair blank. Damage and frontline notes use the known champions’ Data Dragon tags and damage profiles. They do not measure pair win rates. Expand the draft banner or look on the second display.

**Second display** uses a compact draft or live overview without a tab bar in League. Hold Tab in the foreground game for both teams, KDA, CS, spells, runes, items and defensive tools. Release Tab to return. The automatic panel works even when drawing over the game is disabled. Enable **Show while holding Tab** in Overlay settings. Command-Tab does not switch the view. The window opened from the menu bar also has a **Details** view for charts and editing the queue.

**Game display** in Overlay settings can pin the HUD to a particular monitor. Automatic follows the League process and remembers its last visible display while the same game is running. The companion window has a separate display preference. The recent overlay history under Status shows the display number.

**In-game settings** open with the gear or **Option + Command + comma**. While open, hold Option + Command and press R to restore the HUD, U to toggle it, T to toggle Tab or P to show shopping advice. Shop must be enabled. Command + Escape remains available to macOS. Keys shows active bindings, registration failures and controls for optional lane and buff shortcuts. Use the test field in the desktop settings. macOS can require Input Monitoring for key state. League may still act on keys it uses.

Drag the gear to move it. **Edit layout** temporarily captures clicks inside the game window. Pick any card in the toolbar, including cards with no data. Drag it to a new position, resize at the corner or use Size. Switch profiles 1–3, choose a shared layout or enable By moment. Positions use the game display, window dimensions and map. Reset card returns a single card to automatic placement. Reset positions clears all custom profiles and the gear location. Choose Done to restore click-through. Reset overlay restores all HUD preferences, keeping your language, download choices, practice targets and saved plans.

**If only the companion responds to Tab**, select your League monitor under **Settings → Overlay → Game display**. Choose **Restore HUD** to enable the game overlay, Tab, the jungle line and the three suggested pins. It keeps both display selections and any extra pins. Outside a game it also previews the layout. With League in front, hold Tab for both side panels and release for pinned cards. If they stay hidden, check **Settings → Status → Overlay activity → Recent changes** for the last game display and any covered panels. Switching to the regular Settings window hides the live HUD. The in-game panel stays in the game Space. Try Borderless if exclusive fullscreen prevents other windows from appearing.

**Cards by view** in Status retains the last foreground layout for each moment in this session. Expand Tab after releasing the key. A card may be switched off, waiting for data, unsupported, beyond the card limit, out of room at readable size, or on an unavailable or covered panel. Custom positions are identified separately. macOS window visibility is a signal, not proof the game displayed the pixels. Preview layouts are marked and kept separate. Copy diagnostics includes card decisions but no player names.

**Shopping cards** toggle on the configured shop key (default P) while League is in front. You can also [set up the fixed gold counter](role-overlays.md#shop-budget-and-build-choices) or choose **Shop now**. Escape dismisses the cards. The 20-second timeout covers missed closes because the live feed has no shop-window flag. The death view takes priority and keeps shopping advice available until respawn. Try the Death and Shop previews under Status outside a match.

**The League shop** has its own Item Sets tab. Applying a set in draft updates the ganksense set for that map and champion. The local purchase queue never clicks, buys, changes the shop tab or edits the client's current shopping queue.

**A hover** means League sent a champion ID. Moving the pointer across icons without declaring an intent may send nothing. Built-in role examples cover a few common choices. They filter known bans, locked picks and allied intents, but cannot establish ownership, counter win rates or patch strength. Use the actual League selection screen for availability. A confirmed live role supersedes draft estimates.

## If OP.GG appears inactive

1. Check **Settings → General → Builds**. When enabled, the setting allows online requests. Individual recommendations can still use built-in templates. Check the build label in the companion window.
2. Open **Settings → Status → OP.GG activity**. The first line explains the current draft or game state. Expand the list for recent hovers, assigned or estimated roles, requests, HTTP status, unavailable recommendations and item sources. A role lookup in blind pick can check several lanes. The draft and game counts exclude manual tests. Totals since launch include them.
3. **Cache hit** means a patch-specific response was reused within a day. **Cache fallback** means an older copy from that patch was still available after a failed refresh. An HTTP 200 response may lack a valid rune page or qualifying counters. The activity list shows which fields were usable.
4. **Test OP.GG** sends three uncached queries for Jinx ADC items, advice and a matchup with Ashe. It uses no account information. These test rows are marked separately. **Retry OP.GG** in the companion window retries the current selection or live build.
5. If the test works but gameplay triggers no activity, check the client and live connection rows. A missing selection, unsupported mode or unknown player can prevent requests. **Copy diagnostics** includes the totals and up to 48 recent events. The activity list lives in memory and excludes player names, game IDs, request arguments and response text.

## Comparison research

The comparison uses publisher documentation, package metadata and product reports available for this review. No competing app was installed or tested here. Windows coverage can differ from macOS. Direct vendor pages were inaccessible during the review.

| Product | Overlay | Separate window and setup | Evidence |
| --- | --- | --- | --- |
| Rift Companion | Pinned build and matchup panels, shop shortcut, Tab comparisons and layout controls | Setup, study, local history, patch comparison, confirmed runes and item import or export | [Publisher repository](https://github.com/mgiu96411/rift-companion), [Mac layout notes](https://github.com/mgiu96411/rift-companion/releases/tag/v1.5.2), [history](https://github.com/mgiu96411/rift-companion/releases/tag/v1.7.0) |
| Warden | Lane HUD, purchase shortfall, additional information on Tab, death and shop | Role-aware imports, Flash slot, draft, scout, review, trends and history | [Publisher](https://github.com/snacbot/warden-releases), [Windows HUD](https://github.com/snacbot/warden-releases/releases/tag/v0.64.13), [role checks](https://github.com/snacbot/warden-releases/releases/tag/v0.68.19) |
| Blitz | Live benchmarking reported by other developers | Reports mention builds, spells and rune imports. Exact fields and Mac availability are unverified. | [Reports on benchmarking](https://github.com/ilyanfraimbault/TrueMain/issues/1912), [imports](https://github.com/5phc78tgzt-ctrl/ganksense/issues/17) |
| OP.GG Desktop | Reports mention Tab expansion and lane comparisons | Game records, champion analysis, compact positioning and imports are reported. The public data API documents analysis and matchup tools. | [Window report](https://github.com/ilyanfraimbault/TrueMain/issues/1914), [import report](https://github.com/ilyanfraimbault/TrueMain/issues/1908), [publisher API](https://github.com/opgginc/opgg-mcp) |

The [Live Client Data API](https://developer.riotgames.com/docs/lol) supplies equipped spell names. It does not expose a reliable enemy cast timestamp and remaining cooldown. GankSense never assumes a spell is ready. See also the cooldown tracking restrictions discussed in [patch 25.17](https://www.leagueoflegends.com/en-us/news/game-updates/patch-25-17-notes/) and [the upstream comparison](https://github.com/5phc78tgzt-ctrl/ganksense/issues/24). Neither public kill events nor assigned roles establish a player's current location.
