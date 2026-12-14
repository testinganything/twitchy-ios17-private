# Ad handling investigation (Milestone 8 — research only)

Date: 2026-12-14. Status: **investigation complete; implementation awaiting
the maintainer's explicit approval. Nothing in this document is implemented.**
Prior research: `research/xtraplus-ads.md` (2026-12-12, outside this repo).
Labels: **Verified** = source/docs observed; **Reported** = third-party claim
with date; **Inference** = reasoning from verified facts; **Unknown** = not
established. Xtra (AGPL-3.0) and all ad-block projects below are behavioural
references only; no code is copied or translated into Twitchy (MIT).

Bottom line up front: **no method can be promised to remove Twitch ads
reliably.** Twitch actively counter-adapts (Nov–Dec 2026 evidence below).
The only reliable, policy-clean route is Turbo/subscription. Every technical
method trades against the maintainer's higher priorities (A/V sync, no freezing,
latency, live edge) and carries ongoing maintenance. If anything is built,
it must be a default-off, independently toggleable module that degrades to
"ads play normally" and can be kill-switched without touching the player.

## 1. How Twitch delivers ads today

- **Server-side ad insertion (SSAI / "stitched ads").** Ad segments are
  spliced into the same HLS media playlist as content segments; there is no
  separate ad stream for a client to simply not request. Blocking an ad
  domain does not remove stitched segments. (Verified, prior research;
  corroborated by current fork documentation, §2.)
- **Signalling in the playlist.** Breaks are marked in-band. Observed
  signifiers include `EXT-X-DATERANGE` with classes such as
  `twitch-stitched-ad` (and sibling `twitch-stitched-*` variants) and,
  recognised in May 2026, `EXT-X-DATERANGE:CLASS="twitch-trigger"`, which
  fork maintainers logged only during active breaks across many channels.
  Segment URLs for ad media also historically contain a `stitched`
  signifier. `EXT-X-PROGRAM-DATE-TIME` and `EXT-X-TWITCH-LIVE-SEQUENCE`
  provide the timeline anchors other tools align on. (Reported:
  ryanbr/TwitchAdSolutions v66.0.0 notes, 2026-05-09,
  https://newreleases.io/project/github/ryanbr/TwitchAdSolutions/release/v66.0.0;
  scamorza/TwitchAdBlock, Dec 2026, https://github.com/scamorza/TwitchAdBlock.)
  Note: Twitch's exact tag set is undocumented and changes; detection is a
  heuristic over signifiers, not an API contract.
- **Client-side/display ads are separate.** Banner, pause, squeezeback and
  above-chat ads are requested client-side (e.g. `edge.ads.twitch.tv`) and
  are distinct from stitched live ads; VOD ads likewise. A native client
  that never implements those surfaces simply doesn't show them — that is
  absence of a feature, not ad blocking. (Reported: scamorza README,
  Dec 2026; Wibias fork notes, Dec 2026.)
- **Eligibility is decided server-side per viewer/session.** Whether a
  given playlist contains ads depends on account state (Turbo/subscriber),
  geography, player type/context requested, and session. This is the
  property every avoidance technique below exploits — and the one Twitch
  keeps narrowing.

## 2. Twitch countermeasures, as of December 2026

1. **Ads on backup player types.** On 2026-11-24/25 Twitch served ads on
   *every* backup stream VAFT-style tools can request, including the 360p
   `autoplay` one; breaks showed a loading circle until they ended. From
   2026-12-02 this rolled out again for some viewers, mostly on channel-open
   pre-rolls. Forks responded with new backup contexts (e.g. a
   PlayStation-app player type) and signed-out backup tokens.
   (Reported: Helli24/TwitchAdSolutions status note dated 2026-12-03,
   https://github.com/Helli24/TwitchAdSolutions.)
2. **December 2026 changes broke existing splicing.** A maintained fork
   states Twitch's December 2026 changes "required reworking how the script
   blocks ads"; residual behaviour includes some pre-rolls freezing for the
   ad duration and 1440p channels dropping to 1080p during breaks.
   (Reported: scamorza/TwitchAdBlock, published 2026-12-07.)
3. **IP-checked media-playlist reloads.** Xtra's custom m3u8/V1 proxy routes
   were undermined from ~Nov 2026 by Twitch checking that media-playlist
   reloads come from a consistent IP, so a playlist obtained via proxy
   cannot reliably be refreshed directly (Xtra issue #1092, per prior
   research 2026-12-12). Inference: any design that obtains a playlist in
   one network context and reloads it in another is fragile.
4. **Playback-token integrity.** Playback requires a signed access token
   obtained per channel/player-type; unofficial clients obtain these via
   undocumented GraphQL operations whose request shape and integrity checks
   change over time. Twitchy deliberately does not do this today — playback
   comes from user-configured sources (see §3.8) — and this investigation
   does not propose starting. (Verified: Twitchy source architecture;
   prior research.)
5. **Upstream tooling churn.** pixeltris/TwitchAdSolutions (VAFT origin)
   was archived 2026-03-05; maintenance fragmented into forks (Helli24,
   ryanbr, xBandaku, Wibias, scamorza) releasing at high cadence through
   Dec 2026. That cadence is itself evidence of the maintenance treadmill.
   (Verified: prior research; fork pages above, accessed 2026-12-14.)

## 3. Approaches assessed

For each: mechanism, dated effectiveness evidence, iOS/Twitchy feasibility,
maintenance, privacy/consent, policy/account risk. Playback risks are
judged against the M1 policy metrics (`LivePlaybackPolicy`: stall episodes/
duration, live distance, program-date-time latency; AVPlayer owns A/V sync).

### 3.1 Playlist segment stripping via AVAssetResourceLoaderDelegate
- **Mechanism:** intercept playlist loads, delete ad segments (and their
  date-range tags), serve the edited playlist to AVPlayer.
- **Effectiveness:** stripping alone does not create content for the break
  duration — the player freezes/pauses until live segments resume, or
  errors. VAFT uses it only as last resort ("no playback until ad-free
  stream is found", prior research). As a sole method it directly violates
  priority 2 (no recurring freezing).
- **iOS feasibility:** poor as a general interception layer.
  `AVAssetResourceLoaderDelegate` does not receive ordinary http(s) HLS
  segment/playlist requests; a custom scheme must be used for the master
  playlist and rewritten into every variant URL, sub-resource delivery has
  documented failures, and AVPlayer rejects HLS segments delivered through
  the resource loader (CoreMedia -12881), which is why loopback servers
  exist. AirPlay receivers cannot resolve custom schemes. (Reported:
  Aether/PrismCore limitations, accessed 2026-12-14,
  https://www.aetherplayer.com/docs/prismcore/limitations/; prior research
  §7.) Whether repeated variant-playlist reloads reliably reach the
  delegate on iOS 17.5.1 across quality change/PiP/background is
  **Unknown** without device testing.
- **Maintenance/privacy/policy:** signifier list churn; no third party;
  same policy position as all avoidance (§4).
- **Verdict:** not viable as primary mechanism; stripping is only a
  fallback behaviour inside another mechanism, and even then
  freeze-for-break is arguably worse than ads playing.

### 3.2 Loopback HLS proxy (in-app 127.0.0.1 playlist rewriter)
- **Mechanism:** AVPlayer loads `http://127.0.0.1:<port>/master.m3u8`; the
  app fetches upstream playlists itself, rewrites them (strip, splice
  backup segments, renumber media sequence, restate discontinuities/PDT),
  and serves them locally. Segment bytes still flow directly from Twitch
  CDN to AVPlayer. This is the architecture Embr's Hyper mode and
  Swap+-style splicing use conceptually (prior research), and a Dec 2026
  webOS client ships the same pattern natively. (Reported:
  andreswhr/octane-twitch, 2026-12-12, https://github.com/andreswhr/octane-twitch.)
- **Effectiveness:** the rewriter itself removes nothing; effectiveness is
  entirely determined by what it splices in (backup stream §3.4, proxy
  playlist §3.5, or nothing §3.1). It is an enabling layer, not a solution.
- **iOS feasibility:** the only architecture enabling true single-timeline
  splicing with AVPlayer. Costs: (a) server must survive background
  audio/PiP — the app has the audio background mode, but suspension
  behaviour is **Unknown** until device-tested; (b) ATS/local-networking
  exception for cleartext loopback; (c) **AirPlay breaks** — the receiver
  cannot reach 127.0.0.1, so AirPlay needs a direct-URL fallback (ads
  return) or is unavailable while the module is on; (d) splicing is
  realistically single-variant, so ABR is pinned during (and possibly
  around) breaks — quality is capped (1080p60 in current tools) and
  network adaptation is lost exactly when segments change source;
  (e) every splice is a timestamp-discontinuity risk: misaligned
  `EXT-X-TWITCH-LIVE-SEQUENCE`/PDT produces repeats, skips, stalls or
  A/V desync at break boundaries — measurable with M1 stall/live-distance
  metrics, but only on device.
- **Maintenance:** highest of all options — playlist grammar, signifiers,
  sequence renumbering, variant handling, server lifecycle.
- **Verdict:** feasible but heavy; only justified if the maintainer approves a
  splicing design and accepts AirPlay/ABR trade-offs. Must be isolated
  behind the module boundary in §5 so it can never degrade baseline
  playback.

### 3.3 Alternate player types / VAFT-style backup streams
- **Mechanism:** request the same channel's playlist under a different
  player context (embed/popout/autoplay/console-app types, often
  signed-out) that Twitch may not stitch ads into; splice its segments
  (via §3.2) or swap to it (§3.6) during breaks. Quality caps vary by
  type: embed/popout can be source, autoplay is 360p.
- **Effectiveness (dated):** actively eroding. Nov 24–25 2026: ads on
  every backup type. Dec 2026: partial rollout, pre-rolls worst; forks
  keep finding new contexts, each presumably temporary. Current best case
  reported is 360p-with-sound during breaks, full quality sometimes.
  (Helli24 status 2026-12-03; scamorza 2026-12-07.)
- **iOS/Twitchy feasibility:** obtaining backup playlists requires
  Twitch playback-token requests Twitchy does not currently make (its
  sources provide playlists). Adding unofficial token acquisition is a
  new subsystem with integrity-check exposure (§2.4) and is out of scope
  unless the maintainer explicitly approves that direction. Anonymous backup
  requests also forfeit Turbo/subscriber exemption on that copy and add
  a second playlist poll (bandwidth/CPU, priority 8).
- **Maintenance:** weeks-scale churn; signifier + player-type lists.
- **Verdict:** the core dependency of most current tools and the one
  Twitch is closing. Do not build Twitchy playback on it.

### 3.4 Proxy playlist services (Luminous-style / TTV-LOL-style)
- **Mechanism:** a remote service in a region where Twitch serves no (or
  fewer) ads fetches the playlist; the client plays the returned playlist,
  segments direct from CDN. Only playlist requests need proxying.
- **Effectiveness:** historically the most reliable avoidance route and
  still described as such by fork maintainers (Dec 2026), but degraded by
  IP-checked reloads (§2.3), public-proxy downtime (ads or error 2000),
  CDN-edge-distance buffering at high resolution, and quality caps on
  public endpoints. (Prior research; Helli24 "proxies are the most
  reliable", accessed 2026-12-14.)
- **Twitchy-specific state (Verified):** Twitchy already supports
  user-configured proxy sources. `docs/PROXY_RESEARCH.md` (2026-11-03)
  found Luminous EU technically strongest in bounded tests but **no
  public endpoint is bundled or enabled by default** — operator permission
  to bundle was not established, `DefaultProxyConfiguration.verified` is
  `nil`, and ad removal itself was not instrumented/verified. That
  position should not change without operator permission.
- **Privacy/consent:** the proxy learns viewer IP, channel, timing, and
  sees signed playlist URLs. A channel-only template need not receive any
  Twitch credential, and **must never** receive OAuth tokens, cookies or
  account headers — forwarding those would be a credential leak and is
  forbidden in any design here. Silent/automatic use of third-party
  proxies (as XtraPlus v1.4.20 added, prior research) is a consent
  problem: any proxy use must be explicit opt-in with named endpoints.
  Self-hosting removes most trust issues but not region-policy changes.
- **Verdict:** acceptable only as today's model — user-configured,
  explicit, credential-free. No bundled public proxy, no silent fallback.

### 3.5 Video swap (item swapping to a backup stream)
- **Mechanism:** detect ad signifiers by polling the media playlist in-app;
  swap `AVPlayerItem` to a backup master playlist for the break; swap
  back and seek to live edge after.
- **Effectiveness:** bounded by backup availability (§3.3); classic swap
  preserves source quality outside breaks, costs a visible
  rebuffer/quality/latency jump at each boundary. Xtra's video-swap is
  reported leaky at 360p (prior research).
- **iOS feasibility:** simplest to implement (no server, no resource
  loader), PiP/background/AirPlay unaffected in structure, but each swap
  is a player restart — directly against "no unnecessary player restarts"
  and a stall/live-distance regression M1 metrics would show. Still needs
  a backup-playlist source Twitchy doesn't have (§3.3).
- **Verdict:** mechanically simple, experientially worst; not recommended.

### 3.6 Mute-and-cover overlay
- **Mechanism:** detect break via playlist signifiers (app-side polling of
  the same playlist the source provides, or source-reported `ad_break`
  state — Twitchy already surfaces server state `ad_break`, per matrix),
  mute audio and cover video with a countdown/overlay until the break
  ends. Ads still download and play underneath.
- **Effectiveness:** removes the *experience* of ads, not the ads; no
  content is recovered for the break duration. Zero effect on timeline,
  sync, stalls or live edge — the only approach with no playback risk.
  A Dec 2026 Android patch ships exactly this as its fallback ("black
  cover with the sound off"). (Reported: Overhypedcat patches, 2026-12-12.)
- **iOS feasibility:** high. Needs break detection only; detection
  accuracy depends on signifier visibility in source playlists (**Unknown**
  per source) or source `ad_break` signalling. PiP/background: overlay is
  UI-only; muting must respect user mute state and restore correctly.
- **Maintenance:** low–moderate (signifier list; countdown estimation).
- **Policy:** still avoidance-adjacent (§4), but nothing is circumvented
  technically — no playlist is altered and no request is falsified.
- **Verdict:** the only low-risk, low-maintenance option; honest UX is
  "ad break — resuming in ~0:30", not ad removal.

### 3.7 Turbo / channel subscription (legitimate)
- **Mechanism:** account-level entitlement; Twitch simply doesn't stitch
  ads for Turbo viewers, or for subscribers on channels with ad-free
  viewing enabled. Sponsorship segments remain.
- **Effectiveness:** the only reliable method; no maintenance, no
  playback trade-offs, works regardless of client as long as playback is
  associated with the account. Turbo US web price $11.99/month as read
  2026-12-14; channel subs are per-channel and only where the streamer
  enabled ad-free viewing. (Reported: Turbo pricing/help summaries
  checked 2026-11-25 and 2026-12-14.)
- **Caveat for Twitchy:** entitlement only helps if the *source* associates
  playback with the maintainer's account. Anonymous proxy/source playlists won't
  reflect Turbo status. Twitchy must never send account tokens to a
  source/proxy to "activate" this (§3.4) — if a source can't honour the
  entitlement credential-free, that's a source limitation to surface, not
  to work around with credentials.
- **Verdict:** recommend as the baseline answer; document it in-app
  neutrally if the maintainer wants.

### 3.8 Source-server-side handling (existing Twitchy architecture)
- **Mechanism:** Twitchy's configured streaming source resolves playback
  server-side; its capabilities payload already carries an `adHandling`
  field (`StreamingSources.swift`), and server state `ad_break` is
  surfaced in-app (matrix F). Whatever a source does about ads happens
  there, not in the client.
- **Assessment:** this is the current de-facto design and it is
  architecturally clean: credentials never reach the source (Sources/
  Playback have no Auth dependency), the client stays a stable AVPlayer
  front-end, and ad behaviour is a property of a source the maintainer chooses and
  can inspect. Effectiveness is entirely source-dependent and
  **Unknown** per source; the client's job is honest surfacing (ad-break
  state, countdown if provided) rather than promises.
- **Verdict:** keep as the foundation; any client-side module (§5) is
  additive and optional on top of it.

## 4. Policy and account-risk considerations (neutral statement)

- Twitch's Terms of Service (last modified 2026-08-12 per the copy
  reviewed in `docs/PROXY_RESEARCH.md`) prohibit, among other things,
  circumventing/interfering with security-related features and features
  that prevent or restrict use of content, and the developer agreement
  restricts interference with advertising. Public technical access to a
  playlist is not permission to interfere with ad delivery. This document
  is not legal advice or clearance.
- Tool maintainers themselves warn that ad blocking goes against Twitch's
  ToS and carries possible account-suspension risk (scamorza disclaimer,
  Dec 2026). Secondary sources disagree on enforcement practice; no
  reliable evidence was found of mass bans solely for ad blocking, and
  none that it is permitted. **Account risk is therefore real but
  unquantified** — it cannot be stated as zero.
- Nothing proposed here involves DRM circumvention (Twitch live HLS here
  is not FairPlay-encrypted), credential theft, or access-control bypass:
  no tokens/cookies are extracted, shared, or sent anywhere; no paid
  entitlement is forged. Approaches differ in how directly they interfere
  with ad delivery: Turbo/subscription (none — official), mute-and-cover
  (presentation only), source-side handling (delegated to a chosen
  source), proxy/backup/splice/strip (active avoidance). the maintainer should
  choose with that spectrum explicit.
- Creator-revenue impact is a legitimate consideration the maintainer may weigh;
  Turbo viewers still generate creator revenue per Twitch's statements
  (reported Dec 2026), avoidance methods generally do not.

## 5. Recommended modular design IF the maintainer approves implementation

Only the lowest-risk slice is recommended for a first implementation;
everything else stays behind further explicit approval.

**Module boundary.** A new `TwitchyAdHandling` target (or a clearly
bounded folder in TwitchyPlayback if a target is unwanted) with:
- Input: playlist/signifier observations and/or source `ad_break` state,
  via a protocol — no Auth/API dependency, no credential access, ever.
- Output: presentation events only (break started/ended, estimated
  remaining) consumed by the player UI. It cannot touch `AVPlayerItem`,
  playlists, or network requests in phase 1.
- **Default off.** Independent toggle in Settings, off on first install
  and after any update that changes its behaviour. Enabling shows a
  one-time plain-language notice (what it does, that ads still play
  underneath for mute-and-cover, policy note).
- **Degrade-to-ads baseline:** any detection failure, parse error or
  internal fault results in exactly today's behaviour — ads play
  normally. The module must fail open, never freeze or mute permanently;
  mute state is restored on break end, channel change, and module
  disable, and user mute always wins.
- **Kill switch:** single preference + code path removal; disabling
  mid-break restores audio/visibility immediately. No remote config, no
  silent endpoint changes.

**Phase 1 (recommended if approved): mute-and-cover + honest countdown**
(§3.6), driven by source `ad_break` state where available and playlist
signifiers only where the source playlist is already visible to the app.
No playlist rewriting, no backup streams, no proxies beyond today's
user-configured sources.

**Explicitly not recommended now:** loopback splicer (§3.2), backup
player-type acquisition (§3.3), item swapping (§3.5), bundled/silent
proxies (§3.4), segment stripping as a feature (§3.1). Each can be
revisited only with fresh evidence and separate approval.

**A/B measurement plan (using M1 metrics).** Before/after and on/off
comparison on the same channels/network, device-measured:
- Stall episodes, total/longest stall duration (`LivePlaybackPolicy`)
  per viewing hour, split by break vs non-break.
- Live distance and PDT latency at break start/end and +60 s after.
- A/V sync spot checks at break boundaries (repeatable audible/visual
  events; offset and drift, with capture-resolution caveat).
- Break-detection precision/recall against observed breaks; false
  mute/cover events are a release blocker.
- Battery/CPU delta from any playlist polling.
Pass criteria to agree before building: zero false-positive covers in
test sessions, no statistically meaningful stall/live-distance
regression vs module-off, mute always restored. If criteria aren't met,
the module stays off by default or is removed.

## 6. Decision list for the maintainer

1. **Do nothing beyond today** (source-side handling + optional Turbo).
   Trade-off: ads as the source delivers them; zero risk/maintenance.
2. **Approve Phase 1 mute-and-cover module** (default-off, §5).
   Trade-off: breaks become silent countdowns, content still missed;
   small maintenance; policy position in §4 applies.
3. **Approve research spike only** on loopback splicing feasibility
   (device test of server survival in PiP/background, AirPlay fallback,
   splice discontinuity measurement) with no feature commitment.
   Trade-off: time spent; likely confirms high cost; backup-stream
   dependency (§3.3) remains the blocker regardless.
4. **Proxy direction:** keep user-configured-only (recommended), or
   authorise seeking operator permission for a named bundled endpoint.
   Trade-off: permission/privacy/quality-cap issues in §3.4.
5. **Turbo/subscription guidance in-app:** add neutral settings copy
   explaining official ad-free options and the source-entitlement caveat
   (§3.7), or leave unmentioned.
6. **Risk appetite statement:** confirm acceptable position on §4
   (presentation-only vs active avoidance) so future milestones don't
   relitigate it.

## Sources (accessed 2026-12-14 unless dated otherwise)

- Prior research: `research/xtraplus-ads.md` (2026-12-12);
  `docs/PROXY_RESEARCH.md` (2026-11-03); `docs/XtraParityMatrix.md` §F.
- Helli24/TwitchAdSolutions status note 2026-12-03 —
  https://github.com/Helli24/TwitchAdSolutions
- scamorza/TwitchAdBlock (published 2026-12-07) —
  https://github.com/scamorza/TwitchAdBlock
- ryanbr/TwitchAdSolutions v66.0.0 notes (2026-05-09) —
  https://newreleases.io/project/github/ryanbr/TwitchAdSolutions/release/v66.0.0
- Overhypedcat Twitch patches (2026-12-12) —
  https://github.com/Overhypedcat/overhypedcat-twitch-patches
- andreswhr/octane-twitch (2026-12-12) —
  https://github.com/andreswhr/octane-twitch
- Aether/PrismCore known limitations —
  https://www.aetherplayer.com/docs/prismcore/limitations/
- Turbo pricing/help summaries checked 2026-11-25 / read 2026-12-14
  (secondary sources; Twitch's Turbo page is authoritative).
