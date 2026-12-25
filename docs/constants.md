# Constants and their basis

Fixed values live in `PocketConstants`; operational values in `PocketTuning` (overridable from
UserDefaults keys `tuning.<name>`, seconds).

"Decision Qn" and "design §n" refer to `docs/design/native-app.md`. "Measured" values come from
probes on an iPhone XS Max and the Passport during development.

| Name | Value | Kind | Basis |
|---|---|---|---|
| `protoMajor` / `protoMinor` | 1 / 3 | fixed | `docs/ble-protocol.md` §7; minor 1 adds WORK, minor 2 adds the APP_STATE language byte, minor 3 the REPLY quiet bit |
| `clientAPIMajor` | 2 | fixed | the channel's client-API major this app speaks; a `ready` with a lower or absent `api` means the channel must be upgraded (`docs/ble-protocol.md` §3). Major 2: every data route needs the device token from pairing, and the token names the room |
| `DeviceAuth.liveCloseCode` | 4401 | fixed | the channel's `/live` close code for a missing or revoked device token (application range 4000-4999); with HTTP 401 `unauthorized` it stops reconnecting until the user pairs again |
| Device token storage | Keychain, after first unlock, this device only | fixed | a Passport press in the background must reach the channel; the token never syncs to other devices |
| PDU header | 4 bytes | fixed | `docs/ble-protocol.md` §6 |
| Fragment payload | ATT value − 4 | derived at runtime | phone: `maximumWriteValueLength(.withoutResponse)`; 512-byte updates measured on an iPhone XS Max |
| `maxMessageBytes` | 4096 | fixed (`docs/ble-protocol.md` §6) | the Passport keeps one reply; its measured minimum free heap is 26.9 KB, so 4 KiB is ~15 %. ≈1,300 CJK chars. Largest device message is one Opus packet (RFC 6716 max 1,275 B) + 4 |
| Audio | 16 kHz mono, 20 ms (320 samples), complexity 0, VBR, DTX off, FEC off | fixed | `docs/ble-protocol.md` §1 |
| Opus bitrate | libopus automatic | — | not set by `docs/ble-protocol.md` §1 |
| Opus packet buffer | 1,275 bytes | fixed | RFC 6716 maximum packet |
| Opus application / signal | `OPUS_APPLICATION_VOIP` / `OPUS_SIGNAL_VOICE` | fixed, **no data** | input is speech only |
| Opus decode buffer | 120 ms of samples | fixed | RFC 6716 longest frame |
| Reply id floor | current Unix time, seconds | derived | unique ids on a Passport across app reinstalls; INFO carries no stored id to seed from; u32 seconds last until 2106 |
| `noReplyID` | 0 | fixed | REPLY_DONE meaning "stopped waiting" (`docs/ble-protocol.md` §7); tracker never emits 0 |
| Live answers kept for dedupe (`reply.memory.delivered`) | until the answer's row arrives | derived | rows arrive once, above the cursor; a connection opened without a cursor drops the list (its rows are below the room's cursor). No count constant |
| Reply wait limit | none | — | `docs/ble-protocol.md` §9: the wait ends on the answer, `turn idle`, a failed delivery or a `/live` socket that cannot be restored; a brain turn can take minutes (168 s observed) |
| `resultDeadline` | 25 s | tuning | PRESS_END → RESULT: the upload's 202, recognition and `message cleaned` over `/live`. Kept at the former upload bound until accept + recognition + judge latency is measured; same iOS background-task basis (≈30 s, margin to send RESULT). Past it RESULT is 3, or 4 with `/live` down |
| `uploadDeadline` | 25 s | tuning | phone voice notes (upload until 202); also the attachment limit below. iOS background task ≈30 s (Apple docs; `backgroundTimeRemaining` was unreadable right after a wake); margin before suspension |
| `uploadBackoffInitial` / `Max` | 0.5 s doubling to 4 s | tuning, **no data** | expected failure is a dead pooled connection after suspension, fixed by an immediate fresh dial; backoff only spaces repeats of a real outage |
| Per-attempt timeout | remaining deadline | derived | no separate constant |
| Retry policy | voice: transport errors, 503, other 5xx retried with the same `Idempotency-Key`; typed: transport errors resent on reconnect, any other non-202 status marks the message failed with no automatic retry, and the user's manual resend reuses the same key; 202 and 4xx final | fixed | `docs/ble-protocol.md` §2 idempotency |
| `connectTimeout` | 8 s | tuning | measured on an iPhone XS Max: wake → socket 180-260 ms, worst stall 2.1 s; a BLE event gives ≈10 s of background time |
| Row replay depth | unbounded | — | `/live?since=` and `/api/imlog?since=` return every row after the cursor, however old; cost is linear in the days missed |
| `pingTimeout` | 3 s | tuning | measured latency max 2.1 s (iPhone XS Max) |
| Keepalive interval | device side, 5 s, no cap (`docs/ble-protocol.md` §7) | device config | must stay below the ≈10 s background window a BLE notification grants, so the app stays awake while a reply is pending |
| Tap threshold (Passport) | none in the app | — | `docs/ble-protocol.md` §7: a press of any length is speech; the device owns its 300 ms threshold |
| `AppModel.holdMinimum` (phone hold-to-talk) | 300 ms | fixed, named | decision Q4 (design §4.6): the same threshold the Passport firmware applies; a shorter release shows 「按住说话」 and sends nothing |
| Max press length | none | — | memory is ~3 KB/s of Opus; presses longer than 15 s must work |
| UI refresh | 1 s, foreground only | display | no effect on link or uploads |
| Go HTTP transport timeouts | Go `DefaultTransport` defaults | inherited | only the dialer is replaced: tsnet, to devices of the tailnet only (`Bridge/tsbridge/dial.go`) |
| `/live` socket read limit | 1 MiB | fixed (Go) | the channel's own WebSocket `maxPayload` (`1 << 20`) |
| `/live` socket close | immediate (`CloseNow`), no closing handshake | fixed | the socket being replaced has usually sat through a suspension; a graceful close waited on coder/websocket's 5 s timeouts for a peer that was gone |
| tsnet hostname | `duoduo-pocket` | fixed | node name shown in the tailnet admin console |
| tsnet status timeout | 2 s | fixed (Go), **no data** | an in-process local-API call; bounds a status read for the UI only |
| `ChannelSettings.defaultPort` / HTTPS default | 443 / on | default setting | `tailscale serve` publishes HTTPS on 443 |
| Session drawer width | 82 % of the screen, at most 340 pt | display | the room behind stays visible as the way back |
| `SessionThreadView.pullToClose` | 90 pt past the top | display, **no data** | iPhone Duo half-folded on a table: pulling a session down past its top closes it; tuned by hand on the iPhone Duo simulator (docs/design/iphone-duo.md) |
| `ListWidth` | 0.28, 0.35 (default) or 0.5 of the width, no width in between; dragged below half of the narrowest, the list is put away | display; three widths up to half are a **user decision**, the two narrower values have **no data** | iPhone Duo open flat in landscape: about 243, 303 and 433 pt. At the narrowest the list's top row still fits its button, the Passport and settings; at the default the conversation keeps about 565 pt, wider than the 466 pt outer display. As a book the system gives each side its half of the fold instead |
| `ListGrip` | touch area 44 × 160 pt, capsule 5 × 56 pt | display; 44 pt is the platform's smallest comfortable target, the rest has **no data** | the grip on the line beside the list; a 16 pt wide area was hard to hit |
| `ThreadTail.page` | 15 rows; a tail past 30 is cut back while the reader is at the end | display, **no data** | the newest rows are laid out together with their real heights; with estimated ones a new width left a long thread blank. More rows make each change of the list's width slower: on the simulator with very long messages 15 took about 150 ms and 40 up to 230 ms. A session opens with this many and adds as many per 更早的 N 条; the room thread adds as many when the reader reaches its top |
| `RoomStrip` | 72 pt high; controls at most 232 pt wide | display, **no data** | iPhone Duo open flat: one line for the mark, two lines of state and three or four labelled 34 pt controls; the list's and a session's title rows share the height so they line up; tuned by hand on the iPhone Duo simulator |
| `AmbientControl` label | shrinks to 0.5 of its size, 4 pt apart from its neighbours | display, **no data** | the round controls' labels share the row evenly; at the largest text sizes a label shrinks in its column instead of being cut, so the four tent controls stay readable beside the mark; tuned by hand on the iPhone Duo simulator at Accessibility XXXL |
| `LogoMark` margin | 0.7 of the frame | display | the outer ring of the frame is left to the halo |
| `LogoMark` halo | strength 0.35–1 by mood and level; 0.95 / 0.5 / 0 opacity at 0.6 / 0.78 / 1 of the radius | display, **no data** | strongest at the coat's edge; tuned by hand on the simulator in both appearances (docs/design/native-app.md §2) |
| `LogoMark` level ease | 80 ms time constant | display, **no data** | audio levels arrive in 100 ms blocks; the ease keeps the halo from stepping |
| `LogoMark` frame timer | none for `idle` / `unavailable` on battery | display, **user decision** | energy: a resting mark draws one still frame unless the phone is charging or full; `UIDevice.batteryState` unknown counts as battery (`MarkMood.animates`) |
| `LogoMark.frameInterval` | 1/30 s while animating | display, **no data** | the fastest motion (voice bars, 1.75 Hz) and the level (100 ms blocks) read smoothly at 30 fps; the display's own rate (120 Hz on ProMotion) is four times the work. To be checked by eye on the device |
| Ambient pill meter | `LevelTrail.interval` while listening; no timer otherwise | display | the meter shows a level only while listening |
| Output level | mixer output RMS, same scale and attack/decay as the mic level | derived | one meter scale for listening and speaking |
| `TryChannel.stepDelay` | 0.9 s | display, **no data** | try-it mode only: spaces the scripted thinking and tool frames so the steps can be read; a real turn's timing comes from the brain |
| Image viewer max zoom | image pixels ÷ fitted screen pixels (≥ 1) | derived | one image pixel per screen pixel; further zoom shows no more detail |
| Location coordinates | 5 decimals | display | about a metre; the inserted line is read by 多多, not used for navigation |
| Quote length | none | — | `<user-quote>` carries the whole quoted message; the bubble draws three lines of it |

## Native app (design `docs/design/native-app.md`)

| Name | Value | Kind | Basis |
|---|---|---|---|
| `AmbientEdge.playedReportMs` | 250 ms | fixed | the web edge's `PLAYED_REPORT_MS`; the watermark is also flushed when the playback queue drains; sent with ambient on only |
| Read aloud request | no deadline | — | the tsnet bring-up is bounded by `connectTimeout`; the stream ends when synthesis completes, the body breaks, or the user's next action (a press, 别说了, a new read, a `speech` declaration, leaving the front) cancels it |
| Playback-only engine lifetime | first scheduled block → last block played | derived | no idle timer; see `docs/design/native-app.md` §7.10 for the alternatives kept in the backlog |
| `AmbientEdge.rate` | 16 kHz | fixed | `docs/ble-protocol.md` §1; `audio_params.rate` is a notification, a different rate stops ambient |
| `RedialBackoff` (`/live` redial) | 1 s, doubling, at most 30 s | tuning, **user decision** | starts at the web edge's reconnect pause (`transport.js`); doubling keeps a long outage from costing a dial (and a tsnet wake) every second. A network path change, the app coming to the front and a press dial at once and reset it. Each dial is bounded by `connectTimeout`; Q9 shows the offline banner after the first failed attempt |
| Ambient offline pause | when the backoff reaches its 30 s cap (about 31 s of failed dials) | derived, **user decision** | ambient mode stops the microphone until the connection is back with the app in front; encoding already stops the moment the socket closes. Shorter outages (a lift, a tunnel) keep the mic open so the room resumes without a new hello |
| tsnet log file | off | default setting | Settings › 诊断 › 记录网络日志. On, Tailscale writes a line per probe and per path change (tens of MB on a phone without a UDP path); its verbose lines are dropped either way. Lines the patches mark `pocket:` always go to the app log |
| `/live` socket write timeout | 5 s | fixed (Go) | one frame on a live tailnet path takes milliseconds; worst measured stall 2.1 s (iPhone XS Max). Writes run on their own queue, so a stalled write never blocks capture |
| Tailscale logout timeout | 10 s | fixed (Go) | bounds the wait for a dead control plane; past it the node is deleted from the phone only |
| `ConversationStore.historyScanDays` | 14 days | fixed, **no data** | days probed backwards per "load earlier" before showing 「N 天没有记录 · 继续找」; each probe is one small `GET /api/imlog` |
| Working bubble after a reconnect | `ready.turn` | channel | the open turn (or none) arrives with `ready`; the channel also repeats `turn thinking` every 2 s while the brain works (`bridge.turn_thinking_interval_ms`); no app timer |
| Catch-up on connect | rows after the stored cursor (`since`) | derived | without a cursor (new room), the newest cached day through today by date; a fetched day replaces its file (server authority); no count constant |
| `VideoFit` sizes | 1080p, 720p, 540p, 480p, then the system's medium quality (568 × 320) | the system's export presets | a video over the upload limit is re-encoded with the limit as `fileLengthLimit`. It gets the largest size that keeps the bytes per pixel the system itself gives its medium quality (`estimatedOutputFileLengthInBytes`). A video that does not fit at medium quality is refused as too long before anything is uploaded: about 3.6 min at a 20 MiB limit. 568 × 320 is the measured output of `AVAssetExportPresetMediumQuality` for a 16:9 source |
| `VideoFit` second pass | aims below the limit by twice the first miss, once per size | derived | the exporter may slightly exceed `fileLengthLimit` (AVAssetExportSession.h); misses measured in the simulator were 0.2 % |
| `VideoFit` progress poll | 200 ms | display | the chip's percentage only |
| `TextImage.width` / `scale` | 390 pt / 3 (1170 px) | fixed, **no data** from WeChat itself | a phone's width, so the text is at reading size on a phone; below the 1280 px to which WeChat is reported (reverse engineering, unofficial) to scale long images down |
| `TextImage.maxPixelHeight` | 16384 px | fixed | the largest texture an iPhone's GPU takes; a longer message continues on the next image, broken between blocks (inside one only when it is taller than a page) |
| `PaperView` type | body 17 pt, tables and the question 15 pt, headings 24 / 20 / 17 pt, code 13 pt; margin 28 pt, 16 pt between blocks, 24 after a table, 10 in a list | display, **no data** | the image fills a phone's width, so these are the sizes read: 17 pt is the system's own body size and sets about 20 Chinese characters a line |
| `PaperTable.wrappedColumns` | 4 | display, **no data** | a table too wide for the page wraps its cells up to this many columns, about 80 pt each; more columns are set as one record per row |
| `LogRetention.days` | 7 days since the last write | fixed, named, **user decision** | long enough to cover a report about the past week; checked at launch and when the app comes to the front. The tsnet log is apart: one file, only while its switch is on |
| Cache retention | everything | — | decision Q13 |
| `ThreadBuilder.separatorGap` | 10 min | display | design §4.3 |
| `ThreadBuilder.heardRunVisible` | 3 rows | display | decision Q6: runs longer than 3 fold |
| `AppModel.refreshSeconds` | 1 s | display | the Tailscale login page's check for a finished login, only while that page is open. The device and tailnet rows are pushed when they change (tsbridge watches the node's state; the engine reports its snapshot), nothing polls them. The ambient view's clock has its own once-a-minute timeline |
| `LevelTrail.interval` / `count` | 50 ms / 48 samples | display | meters sample the mic level only while visible and active; per audio frame the engine only updates one number |
| Meter attack/decay | ×6 gain, 0.82 / 0.18 | display | the web edge's meter (`capture.js`) |
| `Composer.photoJPEGQuality` | 0.9 | fixed, **no data** | HEIC and camera photos become JPEG because the channel renders only PNG/JPEG/GIF/WebP inline; 0.9 is visually lossless for photos |
| Attachment transfer without progress | `uploadDeadline` (25 s) | reused tuning | an upload or download has no total deadline: it fails when no byte moved for this long. A byte sent has moved when the network stack takes it, so its send buffer (1 MiB, up to 4 MiB on a fast path) hides the end: the last bytes and the answer share one such period |
| Upload size limit | `limits.upload_max_bytes` from `/api/state` | server | decision Q8; without the field (older channel) the app sends and maps 413 to 「文件太大」 |
| `ShareInbox.abandonedAfter` | 24 h | fixed, named, **no data** | a share without its manifest is removed after this: the extension ended while copying. A copy takes seconds, minutes when the file comes from iCloud first |
| `DraftFiles.thumbnailPixels` | 384 px | display | the 64 pt chip at 3x, filled by images up to twice as long as they are wide |
| Thread image width | 220 pt, height 0.5–1.4 × width | display | |
| Toast duration | 2 s | display | |
| Text resend after a lost response | same message | — | every outbox item is sent under its fixed `Idempotency-Key`; a resend (lost response, relaunch, the user's manual resend of a failed message) gets the first receipt. A retry after a channel restart that forgot an accepted message with no row runs again, by the channel's rule |
| Hold cancel boundary | the hold button's own frame | derived | the finger outside the 按住说话 bar arms cancel; the recording sheet redraws the bar at that frame, so the boundary is the visible button. No distance constant |
| Composer mode default | hold-to-talk | fixed | product decision: voice first; the last chosen mode is stored under `composer.voice` |
| Outbound attachment fetch | one `channel.file.download` per file, no retry, no size bound | channel | a failed fetch keeps the name without `sha256` (disabled card); the file size is whatever the brain queued |
| `ToolLine.maxChars` | 34 characters | display | same as the Feishu channel's process card (`TOOL_LINE_MAX_CHARS`): widest tool line that never wrapped on its compact card. Counts grapheme clusters (a CJK character is one). The full input stays in the daemon |
| `ToolLine.summaryKeys` | `description`, `command`, `file_path`, `path`, `pattern`, `query`, `url`, `prompt`, `text` | fixed | same as the Feishu channel's `SUMMARY_KEYS`; `description` leads because Bash / Task carry a one-line statement beside the raw command |
| Working card height | phase row + current step row, one line each | display | as the Feishu channel's card: the panel stays collapsed while running. Earlier steps fold into 「+N 步」; no visible-step count constant |
| Opened step list | every step, uncapped | display | the full step list is kept, as in the Feishu channel; the thread scrolls |
| Ambient view step line | 1 line | display | the working card's current step line, one line as on the card; already cut to `ToolLine.maxChars`, so the view only truncates at accessibility text sizes |
| Hold-to-talk tap size | 1,024 frames requested, 4,800 delivered (100 ms at 48 kHz) | iOS | the tap's supported range starts at 100 ms; the request is not honoured below it; the start haptic therefore fires at engine start, not at the first block |
| Background App Refresh interval | none (`earliestBeginDate` nil) | iOS | the system decides when to run; one request is kept pending, re-submitted on each move to the background and each run |
| `BarLayout.sideGap` | 12 pt | display | space between the nav subtitle and a side item's content; the side items draw their glass capsule about 5 pt outside the content (iPhone 17 Pro Max, iOS 26) |
| Thermal note | `ProcessInfo.ThermalState.serious` | display | the state at which Apple asks apps to reduce work; ambient shows a note, no automatic shutdown |
| Answered-turn lookup | the 2 newest cached days | derived | a question before midnight answered after it; matched by `message_ids` |
