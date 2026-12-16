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
