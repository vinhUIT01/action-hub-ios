# Action Hub iOS (TrollStore)

Native iOS companion for [Action Hub](https://github.com/vinhUIT01/action-hub):
instant-delivery websocket to the Cloudflare Worker hub, local notifications
per kind (approval loud / manual+decision sound / info+test silent).
iOS 15 Safari has no Web Push, so this app is the iPhone channel.

- Protocol: `wss://<hub>/ws`, `Authorization: Bearer <APP_TOKEN>`,
  hello `{device, deviceId, since}`, `__ping`/`__pong` keepalive,
  alert dedupe by id, ACK with `shownAt`.
- Background: silent-audio keep-alive (`audio` background mode) so the
  websocket stays resident on TrollStore installs; reconnect with backoff,
  replay from hub covers gaps up to 1h.
- Token: entered once in app, stored in Keychain. Format: 64 chars
  `A-Z a-z 0-9 - _`, same APP_TOKEN as Android/desktop, not RELAY_TOKEN.
- Build: GitHub Actions `build-tipa` (macOS, XcodeGen, unsigned build,
  ldid with entitlements) produces `ActionHub.tipa` for TrollStore.
  No secrets in repo; hub URL/token are runtime config only.

## Inbox and verification

Tap an alert to mark it read or choose **Đọc tất cả**. The gear opens connection
settings, per-kind levels, and a local test. Leave the token field empty to
keep the existing Keychain entry. The last 200 alerts stay in app storage,
separate from the external TrollStore configuration backup.

Run `swift test` for portable model and upgrade tests. See
[the UI checkpoint](CHECKPOINT-UI.md) for simulator checks.

Configure an HTTPS Hub URL without credentials, query, or fragment. The app
uses WSS and declines redirects. Older HTTP settings are preserved offline
until you supply a secure URL. A failed backup leaves the previous external
configuration intact and displays a warning in settings.

The inbox stores IDs, kinds, event times and read flags. The system notification
receives the message text separately. Timestamps outside the supported range
(2000-01-01 UTC through five minutes after receipt) or fractional milliseconds
fall back to receipt time for display and leave the replay cursor unchanged.
