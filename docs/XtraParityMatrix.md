# Xtra Feature-Parity Matrix — Twitchy (native iOS) vs Xtra for Twitch

Source-audited 2026-12-14. Twitchy: this repo (phase-0a tip content).
Xtra: `crackededed/Xtra` HEAD aceb1ef (2026-12-01), AGPL-3.0 — behavioural
reference only; no Xtra code copied or translated. Statuses:
**Already** / **Partial** / **Missing** / **Platform limitation** /
**API limitation** / **Requires external service**.
Scale context: Twitchy ≈11.1k lines Swift, 11 persisted preferences,
zero third-party dependencies. Xtra ≈67k lines Kotlin, 221 preference keys.

## A. Browsing & discovery

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| Followed live streams | Already | RootView/AppModel, Helix `streams/followed` | ui/following | — |
| Followed channels (offline list) | Partial | `channels/followed` fetched; offline presentation thin | ui/following/channels | Offline section + sort |
| Followed games/categories | Missing | No followed-games API/UI | ui/following/games | Helix has no followed-games endpoint; local follow list (API limitation for sync) |
| Followed VODs | Missing | No aggregation | ui/following/videos | Client-side fan-out over followed channels (rate-limit aware) |
| Channel page + info | Partial | ChannelDetail/MobileChannelView: videos/clips; no About/panels/socials | ui/channel/{about,suggestions} | Helix users/channels + panels need GQL (API limitation for panels) |
| VOD/clip browsing per channel | Already | ChannelDetail library, sort recent/views | ui/channel/videos | — |
| Game/category discovery | Already | Categories grid, category streams | ui/games, ui/top | Add Top streams tab |
| Search channels/streams/categories | Already | SearchView segmented kinds | ui/search/* | — |
| Search games/videos/clips | Missing | No Helix search/videos or clips search | ui/search/{games,videos} | Add Helix endpoints + kinds |
| Tags & language filtering | Missing | Tags not decoded/filtered | StreamsSortDialog, FollowedChannelsSortDialog | Decode tags/language in Helix models; client-side filter |
| Sorting options | Partial | Channel videos sort only, not persisted | sort dialogs | Persist + extend to streams/followed |
| Teams | Missing | No teams API/UI | ui/team | Helix teams endpoints |
| Recent searches | Partial | Stored (max 20), shown; no opt-out/delete | ui_store_recent_searches | Add prefs + delete UI |
| Bookmarks/saved | Missing | favorites model exists, no UI (dead code); history/resume exist | ui/saved/{bookmarks,filters} | Bookmark model w/ timestamp + UI; revive favorites |
| Custom saved filters | Missing | — | ui/saved/filters | Saved filter model over stream lists |
| Local organisation (pin/hide channels) | Missing | — | following sort/hide | Local lists in PersonalData |
| Live notifications | Requires external service / Platform | No notifications code | LiveNotificationWorker (polling) | iOS: APNs server needed for reliability; BGAppRefresh best-effort only. Do not promise parity |
| Follow/unfollow actions | Missing | Read-only follows | ui_follow_button | Helix follow mutation needs scope; add |

## B. Chat

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| Chat read (EventSub) | Partial | channel.chat.message only; login+scope required; no guest read | IRC+EventSub+Hermes | Keep EventSub; guest IRC = policy decision |
| Chat send | Partial | Helix send, throttle, drop reason; no replies | ChatWrite* | Add reply parent |
| 7TV/BTTV/FFZ emotes | **Implemented M1** (was Missing) | ThirdPartyEmotes.swift: fetch global+channel, parse, catalog precedence, tokenise; rendered iOS + ChannelDetail | ChatViewModel emote aggregation, STVEventApiWebSocket | Remaining: provider toggles, disk cache TTL, macOS renderer, live set updates |
| Animated emotes | Partial (M1) | Animated URLs selected; AsyncImage shows static frame (unverified device) | animatedGifEmotes prefs | ImageIO animated view + cache; verify WebP decode iOS 17.5.1 |
| Zero-width emotes | Partial (M1) | Flag parsed/preserved; no overlay rendering | chat_zerowidth | Flow-layout overlay |
| Twitch badges | Partial | Helix global+channel, 1x, fixed size, no toggle/title | TwitchBadge, chat_badge_size | Scale-aware URLs, size pref, title |
| 7TV badges/paints | Missing | Chatter ID now retained (M2); no cosmetics fetch | STVBadge, NamePaint | Retain chatter ID; 7TV cosmetics fetch |
| User colours/styling | **Implemented M2** (bold pref still missing) | ChatColour: server colour, deterministic FNV fallback palette, WCAG luminance clamp dark/light | chat_boldnames/randomcolor | Remaining: bold-names pref |
| Autocomplete | Missing | Plain TextField; Helix emotes() dead code | EmotesFragment | Suggestion strip over merged catalog + seen chatters |
| Emote picker/recent | Missing | — | EmotesFragment, RecentEmotesDao | Picker sheet + PersonalData recents |
| Replies | Partial (M2) | Reply decoded + quote line rendered; sending a reply not implemented | Reply.kt | Send parent ID (Helix reply_parent_message_id), tap-to-reply UI |
| Timestamps | **Implemented M2** | Server timestamp from envelope metadata; short/with-seconds pref; receipt fallback | chat_timestamp_format | Remaining: 12/24h explicit pref (locale-driven now) |
| VOD chat replay | API limitation / external | Explicitly no replay | ChatReplayManager (GQL) | Policy decision: undocumented GQL vs local capture |
| Recent messages backfill | Requires external service | Starts empty; gaps lost | recent-messages.robotty.de | Opt-in third-party fetch + IRC parser |
| Translation | Platform/API | — | ML Kit | Apple Translation iOS 18+ (unverified floor); cloud key option |
| Filtering/ignored users | **Implemented M2** | ChatFilter keyword + ignored-login, prefs + Settings fields, empty = no filtering | SavedFiltersDao | Remaining: regex/highlight-word filters |
| Highlights/mentions | **Implemented M2** (in-app) | Own-login mention tint + channel-points highlighted tint; pref toggle | NotificationUsersDao | Push needs APNs backend |
| Polls/predictions/raids | API limitation | No subscriptions/models | Poll/Prediction/Raid, Hermes | Verify EventSub scopes; else policy decision |
| Channel points | Partial (M2) | Reward ID + message_type decoded, highlighted rendering; no redemption event subscription | ChannelPointReward, Hermes | Verify EventSub reward scope/subscription |
| Moderation/deleted msgs | Partial (M2) | Delete/clear/clear-user events decode + apply (mark deleted, rendered as deleted); NOT subscribed — moderator scopes unverified, subscribing risks revocation | parseClearMessage/ClearChat | Verify scopes, then subscribe in M3 |
| Cheermotes | **Implemented M2** | Cheer fragment + total decoded; Helix bits/cheermotes global+channel, tier image render, text fallback | CheerEmote | Remaining: light-theme images, animated verification on device |
| Sizes/appearance | Partial (M2) | One ChatMessageView + ChatTokeniser for iOS/ChannelDetail/macOS; font pref; emote/badge sizes still fixed per surface | chat_*_size prefs | Scale prefs |
| Reconnection | Partial (strong base) | Keepalive watchdog, backoff, migration drain, dedup | autoReconnect | Jitter, backfill, send retry |

M2 done: ChatMessage extended (IDs, server timestamp, message_type, cheer,
reply, reward, deleted state), discriminated EventSub payload decode, one
tokeniser + one message view across iOS/ChannelDetail/macOS. Tests written
(ChatModelTests), not run — no Swift toolchain in this environment.

## C. Video player

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| Live/VOD/clip playback | Partial | AVPlayer via configured source/proxy only; no built-in Twitch extraction | ExoPlayer + GQL tokens | Source architecture retained (see E) |
| Quality selection | Partial | Menu quality; proxy variant replaces item | player quality dialogs | preferredPeakBitRate for ABR where applicable |
| Playback speed | Missing | No rate control | player menu | AVPlayer rate (VOD; live limited) |
| Seeking/timeline | Partial | ±10s VOD; no scrubber chapters | seekbar, chapters | Scrubber + chapters (API) |
| Live-edge behaviour | **Improved M1** (was Missing) | LivePlaybackPolicy: distance measurement, bounded seek-to-edge, resume seek | live offset/catch-up prefs | Tune thresholds from device data |
| Stall/freeze recovery | **Improved M1** (was Partial: 25s watchdog) | Stall tracker, seek-before-reload, metrics; bounded recovery existed | buffer prefs | Instrument stall frequency/duration on device |
| A/V sync | Already (delegated) | AVPlayer single pipeline; policy never touches rate/rendering | ExoPlayer | Preserve; measure offset/drift in device tests |
| Latency | Partial | PDT latency + live distance now measured (M1); no playlist rewriting | low-latency modes | Hyper-style rewriting = separate experimental milestone, default off |
| Audio-only | Missing | — | audio-only mode | Audio rendition selection / video track disable |
| PiP | Partial | Implemented, unverified on device; background pauses if PiP fails | PiP | Device verification |
| Background audio | Partial/Missing | Pauses on background without PiP | background audio prefs | AVAudioSession + background mode + Now Playing |
| Subtitles | Missing | No legible-rendition handling | subtitles menu | AVPlayer legible media selection if HLS carries it |
| Sleep timer | Missing | — | SleepTimerDialog | Timer + pause |
| Mini-player/fullscreen | Partial | Minimise/fullscreen exist; not freely movable | miniplayer prefs | Draggable miniplayer |
| Viewer count/list | Partial | Count in metadata; no list | PlayerViewerListDialog | Helix chatters (scope limits) |
| Chat overlay/layout | Partial | Side/below chat; no overlay opacity/width prefs | chat overlay prefs | Overlay mode + prefs |
| Resume positions/history | Already | Resume + watch history + interests ranking | positions | — |
| Bookmarks in player | Missing | — | bookmark button | See A bookmarks |
| No restart on navigation | Partial | Controller retained; quality change replaces item/session | — | Preserve item across quality/nav where possible |

## D. Downloads & offline

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| VOD/clip downloads | Partial | Requires Twitchy Server source; offline MP4 playback exists | VideoDownloadService | Source-dependent; no fabricated capability |
| Queue/progress/cancel/retry | Partial | Downloads.swift + DownloadsView retry/cancel/remove | DownloadDialog | Queue limits, clearer states |
| Offline library/positions/metadata | Partial | Library + resume; metadata thin | downloads UI | Thumbnails/metadata enrichment |
| Storage management | Partial | Stored bytes shown | download prefs | Per-item size, delete-all, cap |
| Pause/resume/background | Missing | — | StreamDownloadService | URLSession background config, resume data |
| Download prefs (Wi-Fi only, concurrency, quality) | Missing | — | download_preferences.xml | URLSessionConfiguration knobs |
| Live recording | Requires external service | — | live download w/ waits | Source-dependent |

## E. Sources, proxies, reliability

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| Multiple sources, priority, fallback | Already (strong) | Ordered failover server+proxy, health probe, capabilities | proxy lists | Per-channel rules are the gap |
| Source health checking | Already | probe + availability | — | Periodic re-check |
| Recovery after failure | Already/Partial | Bounded recovery (limit 3), failure policy; M1 adds seek-before-reload | — | Tune with data |
| Network interruption recovery | Partial | Watchdog + recovery; no reachability-driven resume | — | NWPathMonitor trigger |
| HLS handling/quality adaptation | Partial | AVPlayer ABR; proxy pinned variants | ExoPlayer ABR | preferredPeakBitRate caps |
| Custom headers/per-channel proxy | Missing | Explicitly no forward proxies | CustomProxySettings | Policy/security review first |
| Video-swap/ad proxy lists | Missing | — | VideoSwapSettings | See F; consent/privacy first |

## F. Ad handling (research/inventory only this milestone)

Current state: Twitchy has no ad handling; server state `ad_break` is
surfaced. Xtra routes (custom m3u8/V1 proxies, video swap/VAFT-like,
hide-segments) are degraded since late 2026 by Twitch IP-checking media
playlist reloads; VAFT upstream archived. No method can be promised
reliable. Design constraints for any future milestone: modular,
default-off, explicit opt-in, no credential/token sharing with third-party
proxies, no DRM/access-control circumvention, degrade to ads-play
baseline, playlist rewriting (resource-loader) kept independent from
player policy so A/V sync and stall behaviour can be A/B measured.
Status: **Missing — deliberate, pending policy/technical decision.**

## G. Interface & customisation

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| Player buttons customisable | Missing | Fixed overlay; menu = quality+mute | 33+17 pref keys, drag reorder | Ordered button pref + render from it |
| Chat customisation depth | Partial | 5 prefs (show/font/timestamps/emotes/autoscroll) | 48 chat keys | Extend Preferences (decode-tolerant) |
| Appearance/themes | Partial | Force-dark toggle, fixed palette/accent | theme_preferences (10) | Preference-driven theme values |
| Layout customisation | Missing | Fixed 5 destinations/grids | ui_preferences (25), tab reorder | Density/columns first; tabs later |
| Playback prefs depth | Partial | Quality/autoplay/PiP/retry | buffer/player/playback prefs | Cellular quality; buffer knobs are Platform-limited in AVPlayer |
| Search/sorting prefs | Partial | Recents stored; sort not persisted | ui prefs, sort dialogs | Persist + opt-out/delete |
| Notification prefs | Missing/external | — | live notifications | See A |
| Download prefs | Missing | Bytes only | 9 keys | See D |
| Source management UI | Already (strong) | Ordered, enable, test, capabilities | proxy settings | Drag reorder, per-channel rules |
| Searchable settings | Missing | One Form sheet, 11 prefs | SettingsSearchFragment | Settings registry when count grows |
| Localisation | Missing | Hard-coded English | 17 locales | String Catalog pass (large, defer) |
| Backup/restore | Missing | JSON + CloudKit only | backup/restore settings | JSON export excluding Keychain secrets |
| Update checking | Missing | Static version | update prefs | Optional GitHub release check |

## Twitchy strengths Xtra lacks (preserve)
macOS/tvOS + TV companion; iCloud sync; ordered multi-source failover;
Discord Rich Presence (macOS); AirPlay picker; local watch-history
ranking; guided Twitch app registration + Device Code auth; MIT licence;
zero dependencies.
