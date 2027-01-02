# Building Toque Companion from source

This is the long version of the build section in the [README](../README.md). It covers what the project
contains, why the bundle identifier and team must change for your own account, how to sign with a free or a
paid team, how to run on a device, how to pair with a robot, and what can only be checked on a device.

## Toolchain

| Item | Value |
|---|---|
| Xcode | 27.2 (the version CI selects; built here with Xcode 27.2, build 27B52, Swift 6.4.2) |
| Swift | 6, strict concurrency `complete`, Swift 6 language mode (`ToqueKit/Package.swift`, `project.yml`) |
| Deployment target | iOS 18.0 (app and widget); the package also declares macOS 15 for its tests |
| XcodeGen | any recent version; `brew install xcodegen` (verified with 2.49.0) |

The Xcode project is not in git. `project.yml` is the source of truth and `xcodegen generate` writes
`ToqueCompanion.xcodeproj`. Never edit the project in Xcode in a way you want to keep: the next
`xcodegen generate` replaces it. Put changes in `project.yml`.

## The project

`project.yml` defines three things:

| Target | Type | Bundle identifier | Sources | Notes |
|---|---|---|---|---|
| `ToqueCompanion` | application | `app.toque.companion` | `App/`, `Shared/` | The app. Embeds the widget. Entitlement: time-sensitive notifications (`App/ToqueCompanion.entitlements`). `App/PrivacyInfo.xcprivacy` is a resource. |
| `ToqueCompanionWidget` | app extension | `app.toque.companion.widget` | `Widget/`, `Shared/` | The Live Activity for a running cook (Lock Screen and Dynamic Island). `SKIP_INSTALL: YES`, embedded by the app. |
| `ToqueKit` | local Swift package | none | `ToqueKit/` | Protocol client, pairing, request signing, recipe and journal models. Its tests are `swift test` in that folder. |

The app target has no unit test target. The 180 tests are in `ToqueKit/Tests/ToqueKitTests`, and they run
without a device or a simulator.

Two things are shared between app and widget: `Shared/` (the Live Activity attributes, the two Live
Activity intents, the pairing store and the localised strings). The App Intents that Siri and Shortcuts use
are compiled into the app only, because the widget does not need them.

No App Group and no keychain access group are used. The pairing is in the app's own keychain item, so you
do not need to create either on the developer portal.

## Why the bundle identifiers and the team must change

An App ID (bundle identifier) belongs to one Apple developer team. Apple will not let a second account
register `app.toque.companion`. The committed `project.yml` names the project owner's identifier and team
(`DEVELOPMENT_TEAM: 84466DRA78`), so a clean build with those values fails at signing on any other account.

Change these in `project.yml`:

```yaml
settings:
  base:
    DEVELOPMENT_TEAM: YOUR_TEAM_ID     # 10 characters, from developer.apple.com > Membership, or empty for a personal team
# ...
targets:
  ToqueCompanion:
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.example.toquecompanion
  ToqueCompanionWidget:
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.example.toquecompanion.widget
```

Keep the widget identifier as `<app identifier>.widget`. Apple requires an extension's identifier to start
with the app's. Then run `xcodegen generate` again.

Two more places hold the owner's values, and a fork should change them too:

- `App/AboutView.swift` (`LegalLinks`) links the privacy policy, the support page and the project to the
  owner's GitHub Pages and repository. A fork that ships those links publishes them as its own.
- `docs/legal/privacy.html`, `support.html` and `impressum.html` name the owner, the repository and the
  contact address; if you fork this app, those pages and `App/AboutView.swift` are yours to replace
  that has to be filled in before any submission.

## Signing: free team or paid team

Xcode › Settings › Accounts: add your Apple ID. Then, for both targets, under *Signing & Capabilities*, choose
the team and keep *Automatically manage signing* on.

**Free (personal) team.** Free to use with any Apple ID, and enough to run on your own iPhone.

- Signing expires after 7 days. After that the app will not start until you run it again from Xcode.
- Apple limits how many App IDs a free team can register in a rolling week; check Apple's current limits if
  you change identifiers often.
- A Personal Team cannot sign the app with the **Time Sensitive Notifications** capability. For a local
  test build, remove `com.apple.developer.usernotifications.time-sensitive` from
  `targets.ToqueCompanion.entitlements.properties` in `project.yml`. If it is the only entry, remove
  the app target's entire `entitlements` block. Editing `App/ToqueCompanion.entitlements` alone is not
  enough: XcodeGen regenerates it from the project spec.
- Run `xcodegen generate` again, then select your **Personal Team** for both the app and the widget in
  Xcode. With automatic signing enabled, Xcode can create development profiles for the local bundle
  identifiers without that capability. Keep this change local; it is not for testing Time Sensitive
  Notifications or for release builds.

**Paid team (Apple Developer Program).** Signing lasts a year, TestFlight and the App Store are available,
and the entitlements work as declared. The release pipeline in [CI.md](CI.md) assumes a paid team.

## Run on a device

1. Connect the iPhone with a cable (or pair it for wireless debugging), unlock it, and trust the Mac.
2. Enable Developer Mode on the iPhone (Settings › Privacy & Security › Developer Mode).
3. In Xcode, select the `ToqueCompanion` scheme and your iPhone as the destination, then Run.
4. On first launch iOS asks for Local Network access. Allow it. If you refused, enable it under Settings ›
   Privacy & Security › Local Network.

The simulator runs the app, and the protocol tests run on the Mac. The simulator cannot reach a robot's
camera, microphone or Live Activity behaviour in the way a device does; see the last section.

## Pair with a robot

The robot must already run Toque with the companion feature. On the robot, open Settings › Phone › **Pair a
phone**. The robot shows a six-digit code and a QR code, valid for two minutes.

In the app, on the pairing screen:

- scan the QR code (the app asks for Camera access the first time), or
- enter the robot's **IP address** and the six-digit code.

Use the IP address (for example `192.168.1.50`), not a host name. The QR code carries an IPv4 address only,
and the robot's server refuses a domain name in the `Host` header. The phone and the robot must be on the
same network, or the phone must reach the robot's IP through a VPN.

Pairing stores the address, the port, the robot's identifier and the access token in the iOS Keychain.
*Forget this robot* in Settings removes them from the phone. The robot keeps the phone in its own list until
you remove it under Phone on the robot.

## StoreKit

There is no StoreKit code and no `.storekit` configuration in this repository, so there is nothing to run
locally for purchases. Every feature in the source is available in a source build.

## Behaviours that only a device shows

These cannot be trusted from the simulator or from the unit tests. Check them on a real iPhone with the robot
running.

- **Local Network prompt.** The first run asks for Local Network access. A refusal leaves the app unable to
  reach the robot. The fix is in iOS Settings, not in the app. Confirm the exact behaviour on a device.
- **Live Activity suspension.** iOS suspends the app when it leaves the foreground. The Live Activity on the
  Lock Screen and in the Dynamic Island updates from the robot's state when the app is running; the
  pause/resume/stop buttons on the card run as Live Activity intents. Check that the card is still correct
  after you lock the phone for several minutes.
- **Camera QR scan.** The scanner needs a camera and a real QR code on the robot's screen. The simulator has
  no camera. Check that a code scans in normal light and that the scanner keeps no image.
- **Counter mode echo.** Counter mode listens while the app is open and speaks its answers. Check on a device,
  with the robot running, whether the recogniser picks up the spoken answer or the robot's own sounds and
  answers the wrong question. Recognition on the device depends on the language; a language the phone cannot
  recognise on the device goes to Apple's speech service, as the privacy policy says.
- **Notifications.** The step-end reminders are local notifications. Check that they fire with the app in
  the background and that the time-sensitive setting behaves as expected.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Signing error: no profile for `app.toque.companion` | The identifier is the owner's. Change it in `project.yml` and regenerate. |
| "Failed to register bundle identifier" | Another Apple account owns that identifier. Choose your own. |
| The app will not start after a week | Free-team signing expired. Run it again from Xcode. |
| The app cannot find the robot | Local Network is denied, the robot is off, or the phone is on another network. |
| Pairing fails | The six-digit code and QR code are valid for two minutes. Open a new one on the robot. |
| `swift test` cannot find the package | Run it inside `ToqueKit/`, where `Package.swift` is. |
