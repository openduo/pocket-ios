# Security

## Reporting a vulnerability

Use GitHub's private vulnerability reporting on this repository (Security › Report a
vulnerability). Do not open a public issue for a vulnerability.

## Network model

- The app embeds a Tailscale node (tsnet, userspace networking). It joins the user's own tailnet
  after an interactive Tailscale login; no VPN profile is installed.
- Every connection to the channel dials out from the phone, inside the WireGuard tunnel, to a device
  of that tailnet. The app resolves the host, requires the address to belong to a node of the
  tailnet, and refuses any other target before sending anything; addresses behind a subnet router
  or an exit node are refused too (`Bridge/tsbridge/dial.go`). Nothing listens on the phone.
- The channel is reached over HTTPS or HTTP, as the pairing link says. Without HTTPS the tunnel is
  the only encryption, and the pairing page says so.
- Do not expose the channel host with Tailscale Funnel or any other public ingress. A tailnet ACL
  can limit the phone's node to the channel host's port.

## Pairing

- A phone pairs with a single-use code from the channel and receives its own device token, bound to
  one room. The app sends the token only to the host it was paired with, and nothing but the health
  check and the pairing request without one.
- The pairing page shows the host, and names the room of the current pairing that a new one
  replaces.
- To take a phone's access away, revoke the device on the channel and remove its node
  (`duoduo-pocket`) in the Tailscale admin console.

## Passport link

- BLE with LE Secure Connections, bonding and numeric comparison. Both characteristics require an
  encrypted link (`docs/ble-protocol.md` §5).

## Data on the phone

- Settings (channel host, port, room), the text of the latest answer, and which sessions were opened
  and when they were last active are in UserDefaults.
- The device token and the push key are in the Keychain, readable after the first unlock and never
  moved to another device. iOS keeps Keychain items when an app is deleted; revoke the device on the
  channel to end their use.
- The conversation cache and outbox are in `Library/Application Support/rooms`, the Tailscale node
  state in `Library/Application Support/tsnet`. Both are excluded from iCloud and computer backups.
  Settings › 退出登录 logs the node out.
- App logs are in `Documents/logs`, visible in the Files app (`UIFileSharingEnabled`) so a user can
  share them, and removed after 7 days. They can name the channel host and the room; they hold no
  message text and no credentials. The Tailscale log is written only while its switch in Settings is
  on, and deleted when it is turned off.
- Attachments you sent or opened are cached in `Library/Caches/attachments`. iOS may delete them and
  does not back them up.
- A file shared to the app waits in its App Group container until the app is next opened; an
  incomplete one is removed after a day.
- Attachments of an unsent draft are in the app's temporary directory until they are uploaded.
- Images made to share a message are in the app's temporary directory until the next launch.
- Audio: a phone voice note waiting to be sent is kept in the outbox (Opus packets) until it is
  uploaded or cancelled. Passport presses and ambient audio are streamed and not stored.
