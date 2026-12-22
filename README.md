# 多多随身 (DuoDuo Pocket)

iPhone client for one ambient room, and the phone side of the Passport push-to-talk accessory.

DuoDuo Pocket puts your DuoDuo in your pocket: hold a button, say what you need, let go, and the
answer comes back to the phone and the Passport screen. Product page:
[openduo.ai/docs/pocket](https://openduo.ai/docs/pocket).

<p align="center">
  <img src="docs/screens/app.png" alt="DuoDuo Pocket on iPhone: a conversation with a voice note from the Passport, hold to talk, ambient mode speaking an answer, and photos and files" width="100%">
</p>
<p align="center">
  <img src="docs/screens/passport.png" alt="The Passport screen: hold OK to talk, listening, thinking with the transcript, and DuoDuo's answer" width="80%">
</p>
<p align="center">
  <img src="docs/screens/duo.png" alt="DuoDuo Pocket on iPhone Duo: open flat with the session list beside an opened session, and half folded on a table with the room above the fold" width="80%">
</p>
<p align="center"><sub>The app with its built-in demo content, on iPhone and on iPhone Duo (simulator), and the Passport running the pocket firmware.</sub></p>

- A native SwiftUI conversation with 多多 for one room: text, photos, videos and files, hold-to-talk,
  and an ambient mode in which the phone listens to the room and speaks the answers
  (`docs/design/native-app.md`). History comes from the channel and is cached for offline reading.
- 多多's other sessions, read-only: which are running and with what tool, who wrote a group message
  and what it answers. A phone paired with the `sessions` scope can view them; with `notify` it can
  also send one a notification.
- On iPhone Duo the session list stays beside the conversation when open flat, at one of three
  widths or put away; half folded or standing, the phone is a display for the room
  (`docs/design/iphone-duo.md`).
- A text message can be shared as text or as an image set for reading, long ones over several pages.
- The app reaches the channel over an embedded Tailscale node (tsnet, userspace); no VPN profile.
  It connects only to devices of your own tailnet.
- The Passport (a FoloToy AI Passport running the `openduo/pocket-passport` firmware) streams
  Opus over BLE while its button is held; the app uploads one voice note per press, tells the
  Passport the transcript, and forwards the answer to its screen.
- Hold-to-talk in the app records with the phone microphone and uses the same voice-note path.
- Optional, off by default: 让多多知道我到了哪 (Let DuoDuo know where I've arrived). iOS visit
  monitoring names the places you arrive at on the phone, and the next message tells your own
  DuoDuo the place name (no coordinates) in an `X-Ambient-Place` header.

## Get the app

DuoDuo Pocket is in TestFlight beta. Apply with the [sign-up form](https://docs.google.com/forms/d/e/1FAIpQLSfIUllzEsHU18l3q_K1SBo8FBx-GztPhzUKotWpp74mYAIH-A/viewform); the TestFlight
invitation arrives by email once the application is approved. Keep automatic updates on for
DuoDuo Pocket in TestFlight: when your ambient at home is upgraded, an older app stops talking to
it and shows 多多随身需要更新 until it is updated. Without a DuoDuo of your own,
tap 先体验 (Try it first) on the first screen to see the app with built-in demo content.

## What it needs

- [duoduo](https://github.com/openduo/duoduo), the DuoDuo daemon, on your host.
- The ambient channel, [`@openduo/channel-ambient`](https://www.npmjs.com/package/@openduo/channel-ambient)
  from [openduo/ambient](https://github.com/openduo/ambient), beside the daemon with a pocket room,
  reachable on your tailnet. The `duoduo-ambient` skill walks your duoduo through it:
  `npx -y skills add https://github.com/openduo/duoduo --skill duoduo-ambient`.
- Optionally, a FoloToy AI Passport running the pocket firmware from
  [openduo/pocket-passport](https://github.com/openduo/pocket-passport).

## Architecture

```
SwiftUI views ◀── AppModel (main actor; snapshots only while active)
                    ▲            ▲              ▲
ConversationStore ──┘  AmbientController ──┘   PocketEngine ──┘
 cache · cursor ·        the /live socket ·     Passport link · voice notes ·
 outbox · turn state     VoiceIO (AVAudioEngine, AEC, Opus)    RESULT · replies
        │                        │                          │
        └──────────── tsnet (Go, gomobile) ─────────────────┴──▶ channel host (tailnet, HTTPS)
                       /api/state · /api/imlog · /api/messages · /api/upload · /api/attachment
                       /live (events; hello + Opus while ambient is on)
Passport ──BLE──▶ PassportLink ─▶ PocketEngine ─▶ RESULT / REPLY / REPLY_DONE / APP_STATE / WORK
```

- Everything dials out through tsnet; nothing listens on the phone.
- One `/live` socket per room: conversation events always; with ambient on, the app says `hello`
  on it to hold the room's capture seat. Turning ambient off closes it and opens a new one without
  `hello`. Each connection resumes from the last row the app holds (`since=<seq>`).
- Typed text and voice notes are messages (`POST /api/messages`, one `Idempotency-Key` each): a
  202 accepts them, and their text, delivery and answer arrive as `/live` events.
- Background budget: per audio frame only O(append) work on audio queues; SwiftUI is updated only
  while the app is active, from coalesced snapshots.
- Background modes: `bluetooth-central` (state restoration relaunches the app for Passport
  traffic), `audio` (ambient mode keeps listening when locked, started and ended by the user) and
  `fetch` (Background App Refresh catches up answers for the Passport). Arrivals need no
  background mode: iOS relaunches the app to deliver a visit.

## Requirements

- Xcode with the iOS 17 SDK or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen), CMake.
- Go and gomobile (`go install golang.org/x/mobile/cmd/gomobile@latest && gomobile init`).
- A channel host from [ambient](https://github.com/openduo/ambient) reachable on your tailnet.

## Setup

1. `scripts/build-opus.sh` and `scripts/build-tsbridge.sh`.
2. `Config/Signing.local.xcconfig` (gitignored) with `DEVELOPMENT_TEAM = <team>`. If your team
   cannot use the bundle id `dev.openduo.pocket`, set `POCKET_BUNDLE_ID = <your id>` there too.
3. `DEVICE_UDID=<udid> scripts/build.sh`. `CONFIGURATION=Release` builds without the Debug
   fixtures and probes.
4. First launch walks through Tailscale login, channel host + room (with a live check) and the
   Passport. Settings keep host, HTTPS/port and room in UserDefaults.
5. Debug builds show design fixtures with `-PocketDemo <screen>` (list in
   `docs/design/native-app.md` §11), e.g. `xcrun devicectl device process launch --device <udid>
   dev.openduo.pocket -- -PocketDemo chat-working -ui.appearance dark`.

## Testing without a Passport

- `Tools/PassportSim/run.sh` runs the device side of the link on a Mac (pairing, INFO, presses of
  synthesized speech in real time, KEEPALIVE until REPLY_DONE). Commands go to `logs/control`.
- `Tools/mock-channel` answers `/api/messages`, `/live`, `/api/imlog` and `/api/state` with fake
  transcripts, for testing the upload/reply path without a channel.
  The app connects only to devices of its tailnet, so listen on the Mac's tailnet address; or, in
  the iOS Simulator without a Tailscale login, build the bridge with
  `scripts/build-tsbridge.sh sim` and pair with `127.0.0.1`. That bridge has a simulator slice
  only: run `scripts/build-tsbridge.sh` again before a device build.
- Use a phone that does not share an Apple ID with the Mac: Continuity holds its own LE link to
  the Mac and can block connects.

## Docs

- `docs/design/native-app.md` — product UI design and decisions.
- `docs/design/iphone-duo.md` — the layouts on iPhone Duo.
- `docs/ble-protocol.md` — the Passport link and voice-note contract, as implemented.
- `docs/constants.md` — every constant with its basis.
- `docs/opus.md` — libopus build choice.
- `docs/design/icon/final/` — the app icon source.

## Security

See `SECURITY.md` and `PRIVACY.md`. The app talks only to a channel on your own tailnet.

## License

The code is FSL-1.1-Apache-2.0 (see `LICENSE`). The app icon,
the 多多 / DuoDuo and OpenDuo names and the design mockups are OpenDuo brand assets with no open
licence; forks must replace them (see `NOTICE`). Bundled third-party code (libopus, Tailscale's
tsnet and its Go dependencies) keeps its own licences; see `THIRD_PARTY_NOTICES.md`.
