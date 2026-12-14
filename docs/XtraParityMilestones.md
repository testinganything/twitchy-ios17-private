# Xtra Parity — Milestone Plan

Ordered by the maintainer's priorities. Each milestone: implement + unit tests +
source-level checks; device verification only when the maintainer approves it.
No milestone claims parity for features whose underlying function is absent.

## M1 — Playback resilience + third-party emotes foundation ✅ implemented (this change)
- LivePlaybackPolicy (TwitchyPlayback): live-distance + PDT latency
  measurement, stall tracking/metrics, bounded seek-to-live-edge before
  reload, resume-from-pause seek, cooldown/session caps, no rate nudges,
  AVPlayer keeps A/V sync. Integrated into PlaybackController watchdog.
- ThirdPartyEmotes (TwitchyChat): 7TV/BTTV/FFZ global+channel fetch/parse,
  catalog precedence, whole-word tokenisation, animated URL selection,
  per-provider failure isolation, in-memory cache. Rendered in iOS chat
  and ChannelDetail chat.
- Unit tests for both (Swift Testing). Not run: no Swift toolchain here.
- Remaining from M1 scope: animated rendering (ImageIO), provider toggles,
  disk cache, macOS chat renderer integration, zero-width overlay.

## M2 — Chat model + renderer unification ✅ implemented (this change)
- ChatMessage extended: broadcaster/chatter IDs, message_type, cheer,
  reply, channel-points reward ID, server timestamp (envelope metadata),
  deleted state; all optional, legacy payloads still decode.
- Discriminated EventSub payload: message / message_delete / clear /
  clear_user_messages decode independently; unknown events no longer
  fail the envelope. Delete/clear applied in ChatController but NOT
  subscribed yet: moderator scopes unverified (M3).
- One tokeniser (ChatTokeniser) + one ChatMessageView for iOS,
  ChannelDetail and macOS; old Mobile/Mac/MessageFragments renderers
  removed. Third-party emotes now render on macOS too.
- Server timestamps with format pref; username colour deterministic
  fallback + contrast clamp; own-mention + highlighted-message tint;
  keyword/ignored-user filters with prefs + Settings UI (empty = off).
- Cheermotes: fragment decode, Helix bits/cheermotes fetch, tier image.
- Preferences decode old JSON tolerantly. Tests: ChatModelTests
  (written, not run — no Swift toolchain here).
- Remaining: size prefs, reply sending, delete/clear subscription.

## M3 — Chat depth (priority 4) ✅ implemented (this change)
- Autocomplete suggestion strip in both composers over merged
  Twitch + 7TV/BTTV/FFZ + cheermote-prefix catalog; prefix matching,
  recents-first ranking, insertion replaces partial word.
- Emote picker sheet grouped by provider/scope with search + Recent;
  recents persisted in Preferences (tolerant decode, capped 40).
- Reply sending: context-menu Reply, quote bar + cancel, Helix
  reply_parent_message_id through ChatController.send.
- Provider toggles (fetch-time and render-time), emote/badge size
  prefs wired into ChatMessageView, animated-emotes pref.
- AnimatedEmoteImage: ImageIO GIF/WebP frames + delays, NSCache,
  static/name fallback, reduce-motion respected.
- 7TV cosmetics: per-chatter REST fetch/cache, badge + paint
  (gradient when definition embedded, else CDN badge + style
  colour). Full paint definitions need 7TV event API — not yet.
- Delete/clear: scopes re-checked 2026-12-14; no verification that
  user:read:chat suffices for non-moderators, so still unsubscribed
  (documented in EventSubChat.handle). Needs moderator-scope decision.
- Tests: M3ChatTests (written, not run — no Swift toolchain here).
- Remaining: @-mention completion, zero-width overlay, disk cache,
  7TV event-API cosmetics/live sets, device verification.

## M4 — Player controls & background (priorities 1–3, 7) ✅ implemented (this change)
- Speed (0.5–2×, persisted; live drift warning + return-to-live), sleep
  timer (15/30/45/60/end-of-media, countdown + cancel), fill/fit toggle,
  volume slider + existing mute, existing scrubber kept, seek-to-live
  button showing M1 live distance, quality menu kept.
- Audio-only: selects the proxy "Audio only" variant when present;
  otherwise hides video and UI states video still downloads.
- Background audio: pref (default on) replaces pause-after-1.5s;
  AVAudioSession .playback + UIBackgroundModes audio already present.
  Now Playing info + remote commands (play/pause/skip/seek).
  PiP/background/Now Playing: implemented-unverified-device.
- Viewer count from Helix streams in watch details; fullscreen chat
  overlay pref; diagnostics sheet surfacing M1 metrics; customisable
  player buttons (Settings > Playback > Player buttons).
- Tests: M4PlayerTests (written, not run — no Swift toolchain here).
- Remaining: device verification of PiP/background/Now Playing,
  macOS/tvOS player-control parity, viewer list (API limitation).

## M5 — VOD/clips depth (priority 5) ✅ implemented (this change)
- Chapters: Helix has no public game-chapters endpoint (verified
  2026-12-14); stream markers need user:read:broadcast. Not faked.
  Substitute: timestamped ContentBookmarks (create in player, list/
  jump/delete in Downloads, tolerant decode, near-dupe replace);
  favorites revived via channel context menu.
- Clip/VOD search: Helix scopes by game/broadcaster only — Videos/
  Clips search kinds use best-matching category, UI states the limit.
- Followed VODs: fan-out cap 4, failure isolation, dedupe/newest
  merge, Channels section.
- Downloads: FIFO queue + concurrency pref, pause/resume via persisted
  resume data, background URLSession, auto-retry backoff, Wi-Fi-only
  + storage-limit prefs, delete-all-completed, offline savedPosition.
- VOD chat replay: NOT implemented (undocumented GQL); local capture
  deferred — policy decision needed (see matrix).
- Tests: M5VODTests (written, not run — no Swift toolchain here).
- Remaining: device verification (background downloads, resume),
  macOS bookmark entry, bookmark label editing.

## M6 — Browsing depth (priority 6) ✅ implemented (this change)
- Helix stream language/tags/started_at decoded; persisted client-side
  filter (language picker, tag multi-select from present tags, minimum
  viewers) + persisted sorts (streams/channels/categories) applied to
  Home, Top (new tab), followed-games and category lists.
- Local followed games (no Helix endpoint; UI labels it local) with
  live-streams section; saved filter presets CRUD/apply; pin/hide/
  unhide followed channels; recent-search delete/clear/opt-out.
- Teams via Helix teams/channel + teams?name= with members; channel
  About (description, follower total when scope-gated endpoint allows,
  created date, type, language/tags; panels/socials = API limitation,
  stated in UI, not faked).
- Follow/unfollow via Helix channels/followed, gated behind explicit
  confirmation + device re-auth for user:manage:followed_users only;
  existing scopes preserved during re-auth.
- Live notifications: BGAppRefreshTask polling + local notification,
  default off, honest limitations in Settings; Info.plist fetch mode +
  BGTaskSchedulerPermittedIdentifiers. No APNs claims.
- Tests: M6BrowsingTests (written, not run — no Swift toolchain here).
- Remaining: device verification (background refresh timing, follow
  mutation against real account, follower-count scope behaviour).

## M7 — Settings & polish (priorities 7, 10) ✅ implemented (this change)
- Theme system/dark/light with tolerant darkTheme migration (kept in
  sync), 7 accent colours applied as app tint, list density +
  thumbnail size applied to stream grids, channel rows, VOD rows.
- Layout: chat below/right (right only ≥700pt wide), player-controls
  auto-hide delay (never/2/4/6/10s), Home sections reorder + hide
  with reset (HomeView sections now data-driven).
- Searchable settings: SettingsRegistry descriptors + token search,
  results scroll to anchored sections in the existing Form.
- Backup/restore: versioned (v1) JSON via file exporter/importer,
  confirmation summary, tolerant decode, future-version rejection;
  excludes Keychain tokens, source credentials, proxy config and
  Client ID (stated in UI). Apply preserves excluded fields.
- Diagnostics: version, account/chat state, M1 playback metrics,
  source health, download storage, in-memory error log (AppModel
  error didSet + snapshot of playback/chat/source/auth errors),
  copy-to-clipboard credential-free report.
- Accessibility: control labels audited (player/chat/downloads
  already labelled), chat font scales with Dynamic Type, system
  Reduce Motion now also gates animated emotes.
- Tests: M7SettingsTests (written, not run — no Swift toolchain).
- Remaining: device verification (file exporter/importer, chat-right
  layout, accent contrast), localisation only if the maintainer prioritises.

## M8 — Ad handling investigation (priority 9, modular) 🔍 investigation complete
`docs/AdHandlingInvestigation.md` (2026-12-14): current SSAI/signalling,
Nov–Dec 2026 countermeasures (ads on all backup player types, IP-checked
playlist reloads), per-approach assessment, recommended default-off
mute-and-cover module design with M1-metric A/B plan, decision list.
**Implementation awaiting the maintainer's explicit approval — nothing built.**
No third-party proxy credential sharing, no promises.

## Cross-cutting rules
- Independent implementations; Xtra is behavioural reference (AGPL).
- No new dependencies without clear reason; preserve zero-dependency core.
- Preferences additions must decode old JSON (defaults + tolerant decode).
- Stability > feature count; every milestone keeps existing behaviour
  unless a change is documented in the matrix.
