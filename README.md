# Toque Companion for iOS

<a href="https://apps.apple.com/app/id6843776867"><img src="docs/assets/app-store-badge.svg" alt="Download on the App Store" height="40"></a>

**"App not available in your country"?** Apple keeps the EU storefronts — Germany, France, Austria and the
other 24 — closed until the developer's DSA trader declaration is verified. The US and UK listings are
live, and the app behind them is the same one. It is paperwork with Apple, not a missing build.

Toque Companion is a native iOS app for the Toque software on a Monsieur Cuisine kitchen robot. From an
iPhone it shows what the robot is cooking, pauses, resumes or stops a cook, shows the robot's recipes and
journal, keeps a shopping list, and answers spoken questions while the app is open.

The app talks to the robot over the local network only. It has no account, no server, no analytics and no
tracking. The developer runs nothing that the app contacts.

The tab bar gives **Robot**, **Recipes**, **Shopping list**, and **Settings** their own screens.
Pair or follow the robot in **Robot**, and manage the pairing or open diagnostics in **Settings**.
When no cook is running, **Robot** shows the paired device, its status, any valid temperature reading,
and a shortcut to the activity log.
Recipes come from the paired robot. The shopping list is stored on the phone and remains available
when the robot is off, out of reach, or not paired.

Toque Companion is not affiliated with, endorsed by or supported by Lidl, Silpion or Monsieur Cuisine.

## What it is

- A SwiftUI app (iOS 18 or later, Swift 6). A widget extension provides the Live Activity for a running
  cook on the Lock Screen and in the Dynamic Island. App Intents (Siri, Shortcuts, Action button) pause,
  resume, stop and report the status.
- A Swift package, `ToqueKit`, that holds the protocol client, the pairing code parser, the request
  signing (an HMAC-SHA256 proof, computed with CryptoKit) and the recipe and journal models. It has no
  UI and runs its tests on macOS.
- The app stores its pairing in the iOS Keychain and its shopping list in its own Application Support
  folder. See [privacy](https://niklasbeinghaus.github.io/ToqueCompanion-iOS/legal/privacy.html).

Toque Companion does not run the robot. The robot runs the Toque software, and the robot's own safety rules
decide what it does. If the robot refuses a command, the app cannot override that.

## Try it without a robot

The pairing screen has **Try a demo cook**: a three-minute cook that runs on a synthetic state, through
the same code path as a robot, including the Lock Screen activity. Nothing is sent anywhere, the unlock
is off there because there is no machine to command, and a banner says so. It exists so a reviewer, a
tester or a curious reader can see the app work without owning the hardware.

## Requirements

- An iPhone running iOS 18 or later.
- A Monsieur Cuisine Connect or Smart robot already running Toque, with a Toque version that has the
  companion feature. Install and update Toque from the
  [Toque project on GitHub](https://github.com/Wuki60/MrCuisineVibeConnect). Monsieur Cuisine Smart support
  is still being tested there.
- The phone on the same network as the robot, with the robot switched on. A VPN works if it gives the phone
  an IP route to the robot.
- Local Network access allowed for the app. iOS asks the first time.
- The robot's address as an IP address, for example `192.168.1.50`. Do not use a host name: the robot's
  server refuses a domain name in the `Host` header. The QR code on the robot carries an IPv4 address.

## Build from source

You need a Mac with Xcode 27.2 (the version CI selects; this repository was built with Xcode 27.2,
build 27B52). Xcode 26 and earlier are not tested.

```sh
brew install xcodegen
xcodegen generate
open ToqueCompanion.xcodeproj
```

`ToqueCompanion.xcodeproj` is generated from `project.yml` and is not in git. Run `xcodegen generate` after
every change to `project.yml`.

Before you run it on your own device, change two things in `project.yml`, because the committed values
belong to the project owner's Apple developer account:

- `PRODUCT_BUNDLE_IDENTIFIER` of the app (`app.toque.companion`) and of the widget
  (`app.toque.companion.widget`). Use your own reverse-DNS identifier; the widget identifier must stay
  `<app identifier>.widget`.
- `DEVELOPMENT_TEAM` (`84466DRA78`), set to your own team ID, or leave it empty for a personal team.

Then run `xcodegen generate` again and choose your team under *Signing & Capabilities* for both targets if
Xcode does not pick it up. See [docs/BUILDING.md](docs/BUILDING.md) for signing with a free or paid team,
running on a device and pairing.

Protocol tests (180 tests, no device needed):

```sh
cd ToqueKit
swift test
```

The app target has no unit test target. Its checks are the simulator build in CI and manual runs on a device.

## Free tier and the App Store build

The app is **free to watch and paid once to command**. Reading the robot's state — the cook screen,
the countdown, the Live Activity, recipes, the journal, diagnostics, settings — costs nothing and needs
no purchase. A single non-consumable in-app purchase unlocks everything that moves the machine: pause,
resume and stop, cooking by hand, adjusting a running programme, taring, sending a recipe to the robot,
the scheduled start, and the Lock Screen, Siri and Siri-style intents.

The product identifier is `app.toque.companion.unlock`. `App/ToqueCompanion.storekit` defines it locally
at €4.99 so the flow can be exercised without App Store Connect; the real price is set in App Store
Connect, never in code. Apple's requirements for that unlock (Guideline 3.1.1) mean there is no licence
key and no self-made code: friends and contributors get a free **offer code**, testers get TestFlight.

**Family Sharing** is enabled for this product in App Store Connect, so one purchase covers up to five
additional family members. The entitlement check reads `Transaction.currentEntitlements` without
filtering on `ownershipType`, which is what makes a family-shared unlock count — filtering for
`.purchased` would silently lock out every family member.

## What it cannot do

- It does not follow a cook in the background. iOS suspends the app when it is not on screen, so the Live
  Activity and the timers update when the app is opened, not continuously.
- It cannot start a cook by voice. Counter mode, which listens while the app is open and never in the
  background, can pause, resume or stop the running cook and answer questions about it (status, time left,
  current and next step).
- It has no cloud component and no remote access. It works only on your own network, with a robot that runs
  Toque.
- It only works with a robot that is rooted and runs Toque (see the robot project for how to install it).

## Not affiliated

Toque Companion is not affiliated with, endorsed by or supported by Lidl, Silpion or Monsieur Cuisine.
"Monsieur Cuisine" is used only to name the robot this app works with.

## Links

- [Privacy policy](https://niklasbeinghaus.github.io/ToqueCompanion-iOS/legal/privacy.html) (source: [docs/legal/privacy.html](docs/legal/privacy.html))
- [Support](https://niklasbeinghaus.github.io/ToqueCompanion-iOS/legal/support.html) (source: [docs/legal/support.html](docs/legal/support.html))
- [Toque on the robot](https://github.com/Wuki60/MrCuisineVibeConnect), the robot project this app talks to
- [Building from source](docs/BUILDING.md)

Contributions, security reports and the code of conduct are covered in [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md) and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## Tests and CI

`.github/workflows/ci.yml` runs on every pull request and every push to `main` on a macOS runner. It
generates the project with XcodeGen, runs `swift test` in `ToqueKit` (180 tests) and builds the app for the
iOS Simulator without signing. It needs no secrets.

`beta.yml` (TestFlight) and `release.yml` (App Store Connect, not submitted) need ten signing and upload
secrets, plus the `appstore-release` environment for the release. They are described in
[docs/CI.md](docs/CI.md), which also lists the local `fastlane` lanes and their environment variables.

## Language

The documentation is in English. The app's interface is in English, German and French, from
`Shared/Localizable.xcstrings`.

## Licence

Personal and community use of this app is free. Commercial republishing of this app is not. The source is
licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE): you may read, build, change and share it
for any noncommercial purpose, and you may not sell it or publish a commercial version of it.

To switch the licence, replace [LICENSE](LICENSE) and change this section:

- For maximum openness, use MIT: replace `LICENSE` with the MIT licence text and write "MIT" here.
- For copyleft, use GPL-3.0: replace `LICENSE` with the GPL-3.0 text and write "GPL-3.0" here.

Copyright 2026 Niklas Beinghaus Digitale Produkte Einzelunternehmen.
