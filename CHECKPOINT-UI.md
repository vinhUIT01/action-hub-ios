# iOS inbox · 2026-12-29

Branch `ui/ios-inbox`, based on `b3616c5`. The app previously retained only one
alert, looked for `message` instead of the Worker’s `body`, and allowed canceled
tasks to reconnect. It now keeps 200 alerts in local defaults, sorted by server
milliseconds descending and ID ascending on ties, grouped by local day. Missing
timestamps use receipt time for display only. A tap marks a row read. Local tests
do not advance the replay cursor, change last Hub alert time, or send an ACK.

The status card shows last successful hello and latest remote alert across
launches. Retry count and last matched ACK round trip are session metrics.
Only the current task can schedule a retry. A hello or pong timeout takes
20 seconds. Existing device ID, levels, seen IDs, cursor, Keychain service and
external 0600 backup location/format remain in use. No Worker change.

Linux verification uses Swift 6.0.3, `swift test` and
`swiftc -parse Sources/*.swift Sources/Core/*.swift`. The PR job builds Release
and Debug on macOS and captures simulated online and retry states with sample
alerts. Inspect the `ios-inbox-simulator` artifact before merging. Real iPhone
delivery, background audio and TrollStore reinstall remain device checks.
The main-only release workflow is unchanged.

## Security and timing review

Six Swift tests pass locally. Reconnect and settings use the same HTTPS-only
validation. Redirects are refused. Backup replacement uses a private staged
file and atomic rename. History stores bell metadata only. Valid legacy
`last_ts` initializes the latest remote event on upgrade. Only integral epoch
milliseconds since 2000 through receipt plus five minutes advance replay.
Overlapping ACKs with the same ID are excluded from RTT until all ambiguous
replies drain. Disconnect clears pending measurements and the displayed RTT.

## Partial recovery

Seven Swift tests pass locally. Restoring a missing token requires a matching
saved socket endpoint. Restoring an absent URL requires a matching surviving
token or successful insertion of the backup token. Unavailable Keychain access
and mismatches leave settings untouched. Screenshot mode disables settings
because the preview has no network session.

## Launch screen

Simulator screenshots from PR run `52590748211` showed black bars above and
below both inbox states. The plist named an empty launch storyboard and
XcodeGen could regenerate the file. The target now uses the checked-in plist
directly with an iOS 15-compatible `UILaunchScreen` dictionary and an explicit
executable name. The PR job checks the built Release plist for the launch
declaration, bundle ID and background modes.

Run `52592810553` confirmed full-height rendering online, but the fixed wait
captured the white launch screen during retry. The PR job now samples up to
ten frames per state at four-second intervals. It saves a frame only when
the navy card and the expected mint or orange indicator appear in the
full-height layout. The job fails if either state never appears.
