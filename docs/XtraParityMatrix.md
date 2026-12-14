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
| Followed games/categories | **Implemented M6 (local)** | Local follow list (Helix has no endpoint; UI says local), live streams section in Channels | No followed-games API/UI | ui/following/games | Helix has no followed-games endpoint; local follow list (API limitation for sync) |
| Followed VODs | **Implemented M5** | followedVideos fan-out (cap 4, per-channel failure isolation, dedupe/newest merge) + Channels section | ui/following/videos | Cache TTL tuning; pagination beyond first page of follows |
| Channel page + info | **Improved M6** | About: description, follower total when scope allows, created date, type, language/tags, teams+members; panels/socials API limitation stated in UI | ChannelDetail/MobileChannelView: videos/clips; no About/panels/socials | ui/channel/{about,suggestions} | Helix users/channels + panels need GQL (API limitation for panels) |
| VOD/clip browsing per channel | Already | ChannelDetail library, sort recent/views | ui/channel/videos | — |
| Game/category discovery | **Improved M6** | Top tab (top live streams), category sort, local game follow | Categories grid, category streams | ui/games, ui/top | Add Top streams tab |
| Search channels/streams/categories | Already | SearchView segmented kinds | ui/search/* | — |
| Search games/videos/clips | **Partial M5 (API-limited)** | Videos/Clips kinds scoped by best-matching category (Helix has no global text search for videos/clips; UI states this) | ui/search/{games,videos} | Broadcaster-scoped clip search from channel page exists via library |
| Tags & language filtering | **Implemented M6** | language/tags/started_at decoded; persisted language+tag multi-select+min-viewers filter on Home/Top/Channels-games/Category | Tags not decoded/filtered | StreamsSortDialog, FollowedChannelsSortDialog | Decode tags/language in Helix models; client-side filter |
| Sorting options | **Implemented M6** | Persisted stream (viewers/started/name), channel (live/name/followed), category sorts + menus | Channel videos sort only, not persisted | sort dialogs | Persist + extend to streams/followed |
| Teams | **Implemented M6** | Helix teams/channel + teams?name=, About list, team members sheet | No teams API/UI | ui/team | Helix teams endpoints |
| Recent searches | **Implemented M6** | Delete individual/all, opt-out pref honoured at record time | Stored (max 20), shown; no opt-out/delete | ui_store_recent_searches | Add prefs + delete UI |
| Bookmarks/saved | **Implemented M5** | ContentBookmark (timestamped, tolerant decode, near-dupe replace), player menu create, Downloads list/jump/delete; favorites revived via channel context menu | ui/saved/{bookmarks,filters} | Saved filters = M6; bookmark label editing |
| Custom saved filters | **Implemented M6** | Named presets (language/tags/min viewers/sort) save/apply/delete, persisted | — | ui/saved/filters | Saved filter model over stream lists |
| Local organisation (pin/hide channels) | **Implemented M6** | Pin (ordered first)/hide/unhide in followed list, persisted | — | following sort/hide | Local lists in PersonalData |
| Live notifications | **Partial M6 (best-effort local)** | BGAppRefreshTask polling + local notification, default off, limitations stated in Settings; no APNs | No notifications code | LiveNotificationWorker (polling) | iOS: APNs server needed for reliability; BGAppRefresh best-effort only. Do not promise parity |
| Follow/unfollow actions | **Implemented M6 (gated)** | Helix POST/DELETE channels/followed; user:manage:followed_users via explicit confirmation + device re-auth preserving existing scopes | Read-only follows | ui_follow_button | Helix follow mutation needs scope; add |

## B. Chat

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| Chat read (EventSub) | Partial | channel.chat.message only; login+scope required; no guest read | IRC+EventSub+Hermes | Keep EventSub; guest IRC = policy decision |
| Chat send | **Implemented M3** | Helix send, throttle, drop reason, reply_parent_message_id | ChatWrite* | Device verification pending |
| 7TV/BTTV/FFZ emotes | **Implemented M1+M3** | Fetch/parse/catalog/tokenise; provider toggles (fetch + render filter); grouped catalog for picker | ChatViewModel emote aggregation, STVEventApiWebSocket | Remaining: disk cache TTL, live set updates |
| Animated emotes | **Implemented M3** (device-unverified) | AnimatedEmoteImage: ImageIO frames/delays, NSCache, static fallback, animated+reduce-motion prefs | animatedGifEmotes prefs | Verify animated WebP decode on iOS 17.5.1 device |
| Zero-width emotes | Partial (M1) | Flag parsed/preserved; no overlay rendering | chat_zerowidth | Flow-layout overlay |
| Twitch badges | Partial (M3 size pref) | Helix global+channel, 1x, badge size pref wired | TwitchBadge, chat_badge_size | Remaining: scale-aware URLs, toggle/title |
| 7TV badges/paints | Partial (M3) | SevenTVCosmetics: per-chatter REST fetch/cache, badge render, paint gradient/solid; definitions primarily via 7TV event API (not subscribed), REST fallback CDN badge + style colour | STVBadge, NamePaint | Remaining: event-API definitions for full paints; device verification |
| User colours/styling | **Implemented M2** (bold pref still missing) | ChatColour: server colour, deterministic FNV fallback palette, WCAG luminance clamp dark/light | chat_boldnames/randomcolor | Remaining: bold-names pref |
| Autocomplete | **Implemented M3** | Suggestion strip both composers over Twitch+7TV/BTTV/FFZ+cheermote prefixes; prefix match, recents rank first, insertion replaces partial word | EmotesFragment | Remaining: seen-chatter @-completion |
| Emote picker/recent | **Implemented M3** | Picker sheet grouped provider/scope + Recent + search; recents persisted in Preferences (tolerant decode) | EmotesFragment, RecentEmotesDao | Device verification pending |
| Replies | **Implemented M3** | Context-menu Reply both surfaces, quote bar + cancel, Helix reply_parent_message_id send; quote line rendered | Reply.kt | Device verification pending |
| Timestamps | **Implemented M2** | Server timestamp from envelope metadata; short/with-seconds pref; receipt fallback | chat_timestamp_format | Remaining: 12/24h explicit pref (locale-driven now) |
| VOD chat replay | API limitation / external (unchanged M5) | No replay; undocumented GQL deliberately not implemented; local live-capture deferred (needs content-ID mapping live->VOD, not clean) | ChatReplayManager (GQL) | Policy decision required from the maintainer before any data source |
| Recent messages backfill | Requires external service | Starts empty; gaps lost | recent-messages.robotty.de | Opt-in third-party fetch + IRC parser |
| Translation | Platform/API | — | ML Kit | Apple Translation iOS 18+ (unverified floor); cloud key option |
| Filtering/ignored users | **Implemented M2** | ChatFilter keyword + ignored-login, prefs + Settings fields, empty = no filtering | SavedFiltersDao | Remaining: regex/highlight-word filters |
| Highlights/mentions | **Implemented M2** (in-app) | Own-login mention tint + channel-points highlighted tint; pref toggle | NotificationUsersDao | Push needs APNs backend |
| Polls/predictions/raids | API limitation | No subscriptions/models | Poll/Prediction/Raid, Hermes | Verify EventSub scopes; else policy decision |
| Channel points | Partial (M2) | Reward ID + message_type decoded, highlighted rendering; no redemption event subscription | ChannelPointReward, Hermes | Verify EventSub reward scope/subscription |
| Moderation/deleted msgs | Partial (M2, re-checked M3) | Decode + apply implemented; still NOT subscribed: no verification that user:read:chat suffices for non-moderators (moderator authorization documented); subscribing risks working stream | parseClearMessage/ClearChat | Needs deliberate moderator-scope auth flow decision |
| Cheermotes | **Implemented M2** | Cheer fragment + total decoded; Helix bits/cheermotes global+channel, tier image render, text fallback | CheerEmote | Remaining: light-theme images, animated verification on device |
| Sizes/appearance | **Implemented M3** (sizes) | Emote/badge size prefs wired into ChatMessageView all surfaces; font pref | chat_*_size prefs | Remaining: broader appearance prefs (M7) |
| Reconnection | Partial (strong base) | Keepalive watchdog, backoff, migration drain, dedup | autoReconnect | Jitter, backfill, send retry |

M3 done: autocomplete + picker/recents, reply sending, provider toggles,
emote/badge size prefs, ImageIO animated emotes, 7TV cosmetics
(badge/paint, REST-limited), delete/clear scope re-check (still
unsubscribed). Tests written (M3ChatTests), not run — no Swift toolchain.

M2 done: ChatMessage extended (IDs, server timestamp, message_type, cheer,
reply, reward, deleted state), discriminated EventSub payload decode, one
tokeniser + one message view across iOS/ChannelDetail/macOS. Tests written
(ChatModelTests), not run — no Swift toolchain in this environment.

## C. Video player

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| Live/VOD/clip playback | Partial | AVPlayer via configured source/proxy only; no built-in Twitch extraction | ExoPlayer + GQL tokens | Source architecture retained (see E) |
| Quality selection | Partial | Menu quality; proxy variant replaces item | player quality dialogs | preferredPeakBitRate for ABR where applicable |
| Playback speed | **Implemented M4** | 0.5–2× menu + persisted pref; live drift warning + return-to-live | player menu | Device verification |
| Seeking/timeline | Partial (M5 chapters = API limitation) | Scrubber exists; Helix has no public game-chapters endpoint (verified 2026-12-14), stream markers need user:read:broadcast + broadcaster markers; timestamped bookmarks are the substitute | seekbar, chapters | Revisit if Twitch publishes chapters or scope approved |
| Live-edge behaviour | **Improved M1** (was Missing) | LivePlaybackPolicy: distance measurement, bounded seek-to-edge, resume seek | live offset/catch-up prefs | Tune thresholds from device data |
| Stall/freeze recovery | **Improved M1** (was Partial: 25s watchdog) | Stall tracker, seek-before-reload, metrics; bounded recovery existed | buffer prefs | Instrument stall frequency/duration on device |
| A/V sync | Already (delegated) | AVPlayer single pipeline; policy never touches rate/rendering | ExoPlayer | Preserve; measure offset/drift in device tests |
| Latency | Partial | PDT latency + live distance now measured (M1); no playlist rewriting | low-latency modes | Hyper-style rewriting = separate experimental milestone, default off |
| Audio-only | **Implemented M4** | Selects proxy "Audio only" variant when present; else hides video, UI states video still downloads | audio-only mode | Server-source audio variant |
| PiP | Partial | Implemented, unverified on device (M4: background-audio pref covers PiP failure) | PiP | Device verification |
| Background audio | **Implemented M4, unverified-device** | Pref default on; AVAudioSession .playback + audio background mode (already in Info.plist) + Now Playing/remote commands | background audio prefs | Device verification |
| Subtitles | Missing | No legible-rendition handling | subtitles menu | AVPlayer legible media selection if HLS carries it |
| Sleep timer | **Implemented M4** | 15/30/45/60/end-of-media, countdown + cancel, pauses | SleepTimerDialog | — |
| Mini-player/fullscreen | Partial | Minimise/fullscreen exist; not freely movable | miniplayer prefs | Draggable miniplayer |
| Viewer count/list | Partial | Count wired into watch details (M4, Helix streams); no list | PlayerViewerListDialog | Helix chatters (scope limits) |
| Chat overlay/layout | Partial | Fullscreen overlay pref (M4); no opacity/width prefs | chat overlay prefs | Opacity/width prefs |
| Resume positions/history | Already | Resume + watch history + interests ranking | positions | — |
| Bookmarks in player | **Implemented M5** | Watch options menu 'Bookmark this position' (iOS) | bookmark button | macOS/tvOS entry points |
| No restart on navigation | Partial | Controller retained; quality change replaces item/session | — | Preserve item across quality/nav where possible |

## D. Downloads & offline

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| VOD/clip downloads | Partial | Requires Twitchy Server source; offline MP4 playback exists | VideoDownloadService | Source-dependent; no fabricated capability |
| Queue/progress/cancel/retry | **Implemented M5** | FIFO queue + concurrency pref, progress, cancel, auto-retry backoff 5/15/45s for transient errors + manual retry | DownloadDialog | Device verification |
| Offline library/positions/metadata | **Improved M5** | Persisted metadata/thumbnails (existing) + per-download savedPosition saved/restored | downloads UI | Richer metadata (game, date) |
| Storage management | **Implemented M5** | Total + per-item size (existing), delete-all-completed, storage-limit pref enforced at enqueue | download prefs | Eviction policy |
| Pause/resume/background | **Implemented M5, unverified-device** | Pause keeps resume data (persisted), resume uses it, background URLSession per download, relaunch restores paused when resume data exists | StreamDownloadService | Background completion handler in app delegate; device verification |
| Download prefs (Wi-Fi only, concurrency, quality) | **Implemented M5** | Settings > Downloads: concurrency 1-5, Wi-Fi only (allowsCellularAccess), storage limit; quality = existing preferredQuality | download_preferences.xml | — |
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
Status: **Missing — deliberate. M8 investigation complete
(`docs/AdHandlingInvestigation.md`, 2026-12-14); implementation awaiting
the maintainer's explicit approval.**

## G. Interface & customisation

| Feature | Status | Twitchy evidence | Xtra reference | Approach |
|---|---|---|---|---|
| Diagnostics | **Implemented M7** | Settings > Data > Diagnostics: version, account/chat state, M1 playback metrics, source health, download storage, in-memory error log, copyable credential-free report | — | Log is session-only by design |
| Accessibility | **Partial M7** | VoiceOver labels on player/chat/download controls (audited), chat font scales with Dynamic Type, system Reduce Motion respected for animated emotes | — | Remaining: full VoiceOver pass on device, contrast audit per accent |
| Player buttons customisable | Missing | Fixed overlay; menu = quality+mute | 33+17 pref keys, drag reorder | Ordered button pref + render from it |
| Chat customisation depth | Partial | 5 prefs (show/font/timestamps/emotes/autoscroll) | 48 chat keys | Extend Preferences (decode-tolerant) |
| Appearance/themes | **Implemented M7** | Theme system/dark/light (darkTheme migrated), 7 accent colours app-wide tint, list density + thumbnail size applied to grids/channel/VOD rows | theme_preferences (10) | Remaining: custom colour picker, per-surface palettes |
| Layout customisation | **Partial M7** | Home sections reorder/hide, chat below/right (wide screens), controls auto-hide delay, density/thumbnails | ui_preferences (25), tab reorder | Remaining: tab reorder, grid column count |
| Playback prefs depth | Partial | Quality/autoplay/PiP/retry | buffer/player/playback prefs | Cellular quality; buffer knobs are Platform-limited in AVPlayer |
| Search/sorting prefs | Partial | Recents stored; sort not persisted | ui prefs, sort dialogs | Persist + opt-out/delete |
| Notification prefs | Missing/external | — | live notifications | See A |
| Download prefs | Missing | Bytes only | 9 keys | See D |
| Source management UI | Already (strong) | Ordered, enable, test, capabilities | proxy settings | Drag reorder, per-channel rules |
| Searchable settings | **Implemented M7** | SettingsRegistry descriptors (title/keywords/section), search field, tap scrolls to anchored section | SettingsSearchFragment | Registry must gain entries as settings are added |
| Localisation | Missing | Hard-coded English | 17 locales | String Catalog pass (large, defer) |
| Backup/restore | **Implemented M7** | Versioned JSON export/import via file exporter/importer, confirmation summary, tolerant decode; excludes tokens, source credentials, proxy config and Client ID | backup/restore settings | Sources themselves not backed up (credentials) — re-add after restore |
| Update checking | Missing | Static version | update prefs | Optional GitHub release check |

## Twitchy strengths Xtra lacks (preserve)
macOS/tvOS + TV companion; iCloud sync; ordered multi-source failover;
Discord Rich Presence (macOS); AirPlay picker; local watch-history
ranking; guided Twitch app registration + Device Code auth; MIT licence;
zero dependencies.
