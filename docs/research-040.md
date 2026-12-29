# Outro iOS 0.4.0 — research

Scope: SwiftUI Navidrome client, iOS 17+, LiveContainer sideload. No Party/casting.
Public sources only; patterns, no copied code/assets. Verdicts first.

## 0. Ship / don't ship

| Feature | Verdict |
|---|---|
| Apple-Music-style library/mini-player/queue/lyrics UX | **Ship** — pure SwiftUI, low risk |
| Crossfade | **Ship opt-in, default off** — dual-deck, not single `AVQueuePlayer` |
| ReplayGain attenuation-only | **Ship** — safe via volume/audioMix |
| ReplayGain boost + EQ via `MTAudioProcessingTap` | **Ship behind toggle, default off**, device-test matrix below |
| Real waveform for streamed tracks | **Don't claim it** — real peaks only for downloaded files; placeholder/progressive otherwise |
| Background downloads in LiveContainer | **Don't promise** — foreground/resumable queue; background session only as opportunistic bonus |
| Lyrics | Server `getLyricsBySongId` first, lrclib fallback, cache both hits and misses |

---

## 1. Apple Music UX patterns → SwiftUI iOS 17+

Adopt the *structure*, not Apple's assets/branding/colours.

### Library hub
- Pattern: Library tab is a hub list (Playlists, Artists, Albums, Songs, Genres,
  Favourites/Starred, Downloaded) with Recently Added artwork grid below; Home is
  shelves (recent/frequent/newest/starred), Search is its own tab.
- SwiftUI: `TabView` (Home / Library / Search / Settings), one `NavigationStack`
  per tab with value-based `navigationDestination(for:)` (Album/Artist/Playlist/
  Genre IDs) so stacks survive tab switches. Hub = `List` of `NavigationLink`s;
  Recently Added = `LazyVGrid` (2–3 cols, `containerRelativeFrame` for square art).
  Shelves = horizontal `ScrollView` + `LazyHStack`, `.scrollTargetBehavior(.viewAligned)`.
- Keep Playlists inside Library, not a separate tab.

### Mini-player
- Pattern: persistent bar above tab bar — artwork, title/artist, play/pause, next;
  tap or swipe-up expands to Now Playing; hidden when nothing loaded.
- SwiftUI iOS 17: `.safeAreaInset(edge: .bottom)` on the `TabView` content (or a
  `ZStack(alignment:.bottom)` overlay + matching bottom padding on scroll content).
  Do **not** use `tabViewBottomAccessory` as the base path — that's iOS 26; gate it
  with `if #available(iOS 26, *)` only if/when deployment target allows testing it.
- Expand: `.fullScreenCover` (or sheet with `.presentationDetents([.large])` +
  drag indicator) + `matchedGeometryEffect` on artwork for continuity; swipe-down
  to dismiss. Add horizontal swipe on mini-player for next/previous only if it
  doesn't fight the expand gesture — test on device.

### Queue / Up Next
- Pattern: Now Playing has three panes — artwork/controls, lyrics, queue — toggled
  by bottom icons; queue shows current + upcoming, shuffle/repeat/autoplay controls,
  drag to reorder, swipe to remove, Clear.
- SwiftUI: pane switch = `@State` enum + `TabView(.page)` or conditional views with
  animation (page style fights vertical lyric scrolling; conditional is safer).
  Queue = `List` with `.onMove` / `.onDelete`, `EditButton` or always-on drag handles
  via `editMode` environment. Distinguish user-queued ("Play Next" insertions) from
  context queue visually only if the player model tracks it — don't fake sections.
- Context actions everywhere: Play Next / Add to Queue on songs, albums, playlists.

### Synced lyrics focus
- Pattern: current line large/bright, neighbours dimmed (and slightly blurred),
  auto-scroll keeps current line centred, tap a line to seek; manual scroll pauses
  auto-follow briefly, then resumes.
- SwiftUI: `ScrollViewReader` + `LazyVStack`; on current-line change
  `withAnimation { proxy.scrollTo(id, anchor: .center) }`. Current line:
  larger font/`fontWeight`, `.opacity(1)`, neighbours `.opacity(0.35)` + optional
  `.blur(radius:)` scaled by distance (cap blur — expensive over many rows; apply
  only within ±3 lines). Drive current line from the player's periodic time observer
  (binary search over line starts), not a separate timer. Detect user drag via
  `DragGesture`/`onScrollPhaseChange` (iOS 18; on 17 use a simultaneous gesture)
  to suspend auto-scroll ~4 s. Empty/instrumental/unsynced states are first-class.
- Background: artwork-derived blurred gradient behind Now Playing/lyrics — extract
  average/dominant colour from artwork already downloaded (Core Image
  `CIAreaAverage`), darken for contrast; never ship a light background with white text.

### Context menus & swipe actions
- Every song/album/artist/playlist row: `.contextMenu` with preview (artwork card)
  — Play, Play Next, Add to Queue, Add to Playlist…, Favourite/Star, Download/Remove
  Download, Go to Album, Go to Artist; destructive last, separated by `Divider`.
- `.swipeActions(edge:.leading)`: Play Next (or Favourite). Trailing: Add to Queue /
  Download; destructive (Remove from Playlist / Delete Download) trailing with
  `allowsFullSwipe` only for the destructive one. Keep swipe set a subset of the
  context menu, same order/icons (`Label` + SF Symbols).
- Long-press must not conflict with list scrolling/reorder — standard modifiers handle it.

### Material / blur
- `.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius:))` for
  mini-player and floating controls; `.regularMaterial` for bars/sheets. Materials
  give blur + vibrancy + Dark Mode for free; use `.foregroundStyle(.primary/.secondary)`
  on them, never white-opacity hacks. Content (artwork, lyrics, lists) stays un-glassed;
  glass/material belongs to the navigation/control layer.
- Respect Dynamic Type and Reduce Transparency (`accessibilityReduceTransparency`
  → fall back to opaque surface). Test mini-player at largest Dynamic Type sizes.

---

## 2. Audio: crossfade, EQ/ReplayGain tap, waveform

### 2a. Crossfade — feasible, dual-deck only
- A single `AVQueuePlayer` **cannot** overlap two items; it plays one at a time
  (that's what makes it gapless). Crossfade needs **two players/decks**, each an
  `AVQueuePlayer`/`AVPlayer`: preload next item on the idle deck ~15–20 s before
  end, start it `fadeDuration` before current ends, ramp volumes against each other.
- Ramp: equal-power (`out = cos(θ)`, `in = sin(θ)`, θ: 0→π/2) to avoid a loudness dip;
  drive from a 30–60 Hz task/time-observer while fading, set `player.volume` each tick
  (volume isn't smoothly animatable via SwiftUI animation). Cap fade at 12 s and at
  half the shorter track; **never fade consecutive tracks of the same album**
  (gapless instead — use same-deck queueing when fade is off or album-continuous).
- Safety/state risks (the real work): pause/seek/skip/repeat-one/shuffle during a fade;
  interruption (call, Siri) and route change mid-fade; next item not ready (buffering)
  when fade should start → abort fade, fall back to hard/gapless transition, never
  fade into silence; Now Playing info + scrobble/queue index switch at fade *start*;
  double bandwidth during overlap (two streams); transcoded streams have fuzzy
  durations — trigger off item duration minus fade, tolerate drift. Keep one
  authoritative queue model; decks are renderers, not state owners.
- Alternative `AVMutableComposition` + audio-mix volume ramps works for local files,
  not a live streaming queue — don't use it here.

### 2b. EQ / ReplayGain via `MTAudioProcessingTap`
Approach (keeps `AVQueuePlayer`, streaming, background audio, lock screen):
1. Per item: `await item.asset.loadTracks(withMediaType:.audio).first`, build
   `AVMutableAudioMix` → `AVMutableAudioMixInputParameters(track:)` →
   `parameters.audioTapProcessor = tap` → `item.audioMix = mix`. Attach **before**
   enqueueing where possible; attaching to the playing item can restart its audio queue.
2. Tap callbacks (`MTAudioProcessingTapCallbacks`): `init`/`finalize` manage a retained
   context (`Unmanaged.passRetained` in `clientInfo`, released in `finalize`);
   `prepare` receives the `AudioStreamBasicDescription` — allocate filter state there;
   `process` calls `MTAudioProcessingTapGetSourceAudio`, then runs DSP in place on the
   `AudioBufferList`; `unprepare` frees format-dependent state.
3. Chain order: EQ biquads → per-track gain (ReplayGain) → soft limiter/clamp.
   Settings shared via a lock-free/atomic snapshot read by the audio thread;
   ramp gain changes over a buffer to avoid clicks.
4. ReplayGain data: OpenSubsonic `song.replayGain = {trackGain, albumGain, trackPeak,
   albumPeak, baseGain?, fallbackGain?}` (dB gains, linear peaks). Modes Off/Track/
   Album/Auto (album when playing album context), pre-amp, peak-limit:
   `gainDB = min(modeGain + preAmp, -20*log10(peak))` if clipping protection on.

Risks:
- **Realtime thread**: `process` must not allocate, lock, log, or call ObjC/Swift
  runtime-heavy code. Preallocate; plain float buffers in/out.
- **Format**: only process 32-bit float; anything else passes through unchanged
  (EQ silently off for that item — surface nothing, just don't crash/garble).
- **Gapless regression**: per-item tap can make AVFoundation restart its audio queue
  at transitions → small gap where gapless was clean. Mitigation: no tap at all when
  EQ *and* ReplayGain-boost are off (default path byte-identical to today).
- **High sample rates**: reports of tap outputting silence above ~96 kHz on some
  formats. Mitigation: skip tap when source rate > 96 kHz (needs `samplingRate` from
  server metadata or format in `prepare` → passthrough flag).
- **Boost clipping**: tap gain can exceed 1.0 (unlike `AVPlayer.volume`, capped at 1);
  without peak limiting, positive ReplayGain/EQ boosts clip. Ship limiter or peak cap.
- **Routes**: verify on speaker, Bluetooth, wired; AirPlay rendering happens
  receiver-side in some paths — tap effect there is unverified (out of scope: no casting).
- Cheaper safe subset: **attenuation-only ReplayGain** (gain ≤ 0 dB) via
  `AVPlayer.volume`/audio-mix volume — no tap, no gapless risk. Ship that first;
  tap only for EQ/boost, default off, with the matrix above tested on device
  (streamed + downloaded, MP3/AAC/FLAC transcode vs raw, gapless album, >96 kHz file).

### 2c. Waveform peaks from streamed audio — not really
- Real peaks require decoding the **whole file** to PCM and bucketing max/RMS.
  `AVAssetReader` + `AVAssetReaderTrackOutput` (linear PCM) does this well for
  **local files**; for HTTP assets it's unreliable and effectively re-downloads the
  entire track, competing with playback bandwidth and breaking with transcoded
  streams (unknown/estimated length, no stable duration).
- The tap (§2b) can accumulate peaks *as audio plays* — progressive fill behind the
  playhead, nothing ahead of it. That's honest but not a full waveform.
- Verdict: downloaded tracks → compute peaks once (background task, ~200–400 buckets,
  cache keyed by song ID + file size/mtime, store `[Float]`); streamed tracks →
  deterministic placeholder bars (seeded by song ID, clearly a scrubber, not data)
  or progressive tap fill. Never present placeholder as real. If a track later
  downloads, replace placeholder with real peaks.

---

## 3. lrclib API (fallback lyrics)

Base `https://lrclib.net`, no key/auth. Send a descriptive `User-Agent`
(e.g. `Outro/0.4.0 (iOS)`). Cache hits **and** misses per track; don't hammer on replay.

### `GET /api/get` — best match by exact signature
Required query: `track_name`, `artist_name`, `album_name`, `duration` (seconds).
Duration must match within **±2 s** or it 404s. May consult external sources on a
new signature → slow/variable latency; set a timeout (~10 s) and don't block playback.
`GET /api/get-cached` — same params/response, internal DB only, fast; prefer this
first, fall back to `/api/get` only if still missing (or just use `/api/get` once
and cache — decide by latency testing).

### `GET /api/search` — loose candidates
At least one of `q` (keyword across title/artist/album) or `track_name`;
optional `artist_name`, `album_name`. Max 20 results, no pagination.
Use when `/api/get` 404s (duration/album spelling mismatch): score candidates by
normalised title/artist similarity + duration closeness, prefer `syncedLyrics != nil`,
reject if duration differs by more than a few seconds.

### Response (both; search returns an array of these)
```json
{ "id": 3396226, "trackName": "…", "artistName": "…", "albumName": "…",
  "duration": 233, "instrumental": false,
  "plainLyrics": "line\nline", "syncedLyrics": "[00:17.12] line\n[03:20.31] line" }
```
`plainLyrics`/`syncedLyrics` nullable. 404 body: `{"code":404,"name":"TrackNotFound","message":"…"}`.
Parse LRC `[mm:ss.xx]` lines (allow multiple timestamps per line, empty-text lines =
instrumental gaps); `instrumental:true` → show instrumental state, don't search further.

Order of sources in Outro: 1) server `getLyricsBySongId` (embedded/sidecar, §4),
2) lrclib `/api/get-cached` → `/api/get`, 3) lrclib `/api/search`, 4) plain-only fallback.

---

## 4. Subsonic / Navidrome endpoints (verified vs public docs)

All calls: `GET {server}/rest/{method}` (+ common `u`, `t=md5(password+salt)`, `s`,
`v`, `c`, `f=json`). Repeated params = repeat the key (`songId=a&songId=b`); where the
server advertises OpenSubsonic `formPost`, POST form body avoids URL-length limits
for long ID lists — check `getOpenSubsonicExtensions` once at login and cache capabilities.

| Endpoint | Params | Returns / notes |
|---|---|---|
| `createPlaylist` | `name` (creating) **xor** `playlistId` (updating/replacing); `songId` ×N optional | Created/updated playlist (≥1.14). With `playlistId` + `songId`s it **replaces** contents — that's the reorder/full-rewrite path. |
| `updatePlaylist` | `playlistId` req; `name?`, `comment?`, `public?` (bool), `songIdToAdd` ×N, `songIndexToRemove` ×N (**0-based indexes**, not IDs) | Empty OK. Owner only. Remove indexes refer to pre-update positions — send all removals in one call, descending order not required but don't mix add+remove index math in one call without testing on Navidrome. |
| `getSimilarSongs2` | `id` (artist ID) req, `count=50` | `similarSongs2.song[]`. ID3 variant; artist-radio source. May be empty if server has no similar-artist data — handle empty. |
| `getArtistInfo2` | `id` (artist ID) req, `count=20`, `includeNotPresent=false` | `artistInfo2`: biography, image URLs, `similarArtist[]`. External metadata may be absent on Navidrome depending on config — all fields optional in decoding. |
| `getTopSongs` | `artist` (**name string**, not ID) req, `count=50` | `topSongs.song[]`. Name-based is fragile (homonyms); if server advertises OpenSubsonic `topSongsByArtistId`, prefer ID form when available. |
| `getGenres` | none | `genres.genre[]` = `{value: name, songCount, albumCount}` (name is the element value, JSON key `value`). |
| `getSongsByGenre` | `genre` (name from `getGenres`) req, `count=10` (max 500), `offset=0`, `musicFolderId?` | `songsByGenre.song[]`. Page with offset until short page. |
| `getStarred2` | `musicFolderId?` | `starred2: {artist[], album[], song[]}` — one call powers Favourites hub. |
| `getAlbumList2` | `type` req, `size=10` (max 500), `offset=0`, `musicFolderId?`; `fromYear`+`toYear` req if `byYear`; `genre` req if `byGenre` | `albumList2.album[]`. Types: `random`, `newest`, `frequent`, `recent`, `starred`, `alphabeticalByName`, `alphabeticalByArtist`, `byYear`, `byGenre`. Note: **`highest` is only in `getAlbumList` (v1), not `getAlbumList2`** per official docs — don't rely on it. |
| `scrobble` | `id` req (×N allowed), `time?` (ms epoch, per id), `submission=true` default | `submission=false` = now-playing ping at track start; `true` = play count/last-played + Last.fm/ListenBrainz if configured server-side. Send submission once per play (e.g. at ≥50% or on completion — pick one, guard against seek/repeat double-count), queue offline scrobbles with original `time` and flush later. |
| `savePlayQueue` | `id` ×N (queue song IDs), `current?` (**song ID** of current), `position?` (ms in current) | Empty OK. Pair `getPlayQueue` → `playQueue{entry[], current, position, changedBy, changed}`. Classic API identifies current by ID (ambiguous with duplicate songs); OpenSubsonic `indexBasedQueue` adds `savePlayQueueByIndex`/`getPlayQueueByIndex` — use if advertised. Debounce saves (track change + pause + periodic position), don't save on every tick. Empty ID list clears queue on some servers — verify before sending. |
| `getLyricsBySongId` (OpenSubsonic `songLyrics`) | `id` (song ID) req; `enhanced?` (v2: word cues/translations — skip for 0.4.0) | `lyricsList.structuredLyrics[]`: `{displayArtist?, displayTitle?, lang, offset? (ms), synced, line:[{start (ms, if synced), value}]}`. Pick first `synced==true`, else first; fold `offset` into starts; `lang:"xxx"` = unspecified. Gate on `songLyrics` in `getOpenSubsonicExtensions`; legacy fallback `getLyrics?artist=&title=` (plain text only). |

Decoding rule for all: Navidrome/OpenSubsonic add fields freely — every non-ID field
optional, ignore unknowns, tolerate single-object-vs-array quirks in JSON lists.

---

## 5. Background downloads in LiveContainer

Limits (LiveContainer documented): guest app **entitlements are not applied** to the
host; app extensions unsupported; permissions global across guests; guests not
sandboxed from each other; effectively one guest runs at a time. Consequences:
- No `BGTaskScheduler`/background-processing entitlement of your own, no extension
  to receive events, and the process/bundle identity iOS sees is **LiveContainer's**,
  not Outro's.
- A background `URLSession` (`URLSessionConfiguration.background(withIdentifier:)`)
  hands transfers to the system daemon and normally relaunches the app via
  `application(_:handleEventsForBackgroundURLSession:completionHandler:)`. In a guest,
  that relaunch wakes the **host**; whether/when the guest is started and receives
  delegate events is not guaranteed — completion handling may be delayed until the
  user next opens Outro, and the session identifier lives in the host's namespace
  (collision risk with other guests). Force-quitting the host cancels transfers anyway.
  Treat background-session completion as **unverified until tested on the actual
  device/LiveContainer version**; never let correctness depend on it.

Best pattern for 0.4.0:
1. **Foreground-first resumable queue**: downloads run while Outro is foreground or
   while audio is playing (existing `audio` background mode keeps the process alive
   during playback — use that window, don't fake silent-audio keepalive).
2. Chunked/range requests (`Range: bytes=N-`) or `downloadTask` with resume data;
   persist queue state (song ID, URL/auth params regenerated on resume — tokens
   expire, so store song ID not signed URL, bytes done, destination) to disk on
   every state change; verify size/checksum-ish (content-length) before marking done;
   write to temp file, atomic move into library.
3. On backgrounding without playback: pause cleanly, show "will resume when you
   return / while music plays"; resume automatically on foreground. Cap concurrency
   (2–3), respect cellular setting, surface per-track + overall progress and failures
   with retry — no silent stuck queue.
4. Optionally *also* register a background session with a unique identifier and
   reconcile on every launch (`getAllTasks`, match `taskDescription` = song ID) —
   if the host delivers events, downloads finish sooner; if not, pattern 1–3 still
   completes them. Reconcile-first design makes the bonus safe.
5. Same treatment for artwork/lyrics prefetch: opportunistic, cache-backed, resumable.

---

## Sources (public)
- Subsonic API: https://subsonic.org/pages/api.jsp
- OpenSubsonic endpoints / getLyricsBySongId / structuredLyrics:
  https://opensubsonic.github.io/docs/endpoints/ ·
  https://opensubsonic.github.io/docs/endpoints/getlyricsbysongid/ ·
  https://opensubsonic.github.io/docs/responses/structuredlyrics/ ·
  https://opensubsonic.github.io/docs/endpoints/getgenres/
- lrclib API docs (mirror): https://github.com/leshicodes/lrclib-fetcher-ts/blob/HEAD/docs/lrclib-api.md
- LiveContainer limitations: https://github.com/LiveContainer/LiveContainer
- Apple background downloads: https://developer.apple.com/documentation/foundation/downloading-files-in-the-background
- Crossfade dual-deck / tap EQ field reports (patterns only):
  https://git.sand.town/sand_head/hearr-mobile/raw/branch/main/README.md ·
  https://git.vainnor.com/vainnor/wren/src/commit/6e74536c216502e3d0668693eda750816585d1d8/docs/specs/p4/03-equalizer-apple.md ·
  https://gitea.daltcore.com/rsmit/Jeller/src/branch/player-improvements/CHANGELOG.md
- Waveform offline decode: https://socket.dev/npm/package/expo-audio-waveform ·
  https://scriptingapp.github.io/guide/Changelog/3.1.0/AVAsset Reader / Writer / Export
