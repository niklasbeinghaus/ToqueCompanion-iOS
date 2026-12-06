# Contributing to Toque Companion

Thank you for looking at this. Toque Companion is one developer's app for one kitchen robot, so
contributions are welcome but reviewed slowly and with care. This file says what a change needs
before it can be merged. [docs/BUILDING.md](docs/BUILDING.md) explains how to build the project, and
[docs/CI.md](docs/CI.md) explains the workflows.

## What you need

- A Mac with Xcode 27.2, as in [docs/BUILDING.md](docs/BUILDING.md). Other Xcode versions are not tested.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The Xcode project is
  generated from `project.yml`, and it is not in git.
- Ruby and Bundler, only if you touch `fastlane/`.
- A real iPhone and, for anything that moves the machine, a robot. The simulator and the unit tests
  cannot show what a robot or Live Activity actually does.

## Before you open a pull request

Run these two commands from the repository root. Both must pass locally, because CI runs the same two
things:

```sh
cd ToqueKit && swift test          # protocol and model tests, no device needed
cd .. && ./scripts/check-data.sh   # localisation, plists, StoreKit file, project wiring, shell and Ruby syntax
```

`check-data.sh` needs macOS (it uses `plutil` and `ruby`). It checks that every key in
`Shared/Localizable.xcstrings` has a non-empty value in **en, de and fr**; that is the check that
enforces the three languages. It does not check that a translation is good.

The app target has **no unit test target**. If your change touches the interface, the Live Activity,
the widget, the pairing flow or anything that talks to a robot, say in the pull request what you tried
on a device: the iPhone model, the iOS version, the robot (Connect or Smart) and what you saw. A
screenshot or a short description is enough. "Builds in CI" does not cover these.

## Code rules

- **Swift 6 with strict concurrency.** `App/`, `Shared/` and `Widget/` build in Swift 6 language mode with
  `SWIFT_STRICT_CONCURRENCY: complete` (see `project.yml`). `ToqueKit/` is Swift 6 as well. Do not add
  `@unchecked Sendable`, `nonisolated(unsafe)` or a warning suppression to get past a compile error
  without a comment that says why it is safe.
- **Localisation.** Every user-facing string goes through `tr(...)` or `String(localized:)` and has an entry
  in `Shared/Localizable.xcstrings` with **en, de and fr**. A key without all three fails `check-data.sh`.
  Use the same tone as the existing strings: short, plain, no exclamation marks.
- **Prices and entitlements come from StoreKit.** Show a price with `product.displayPrice`. Never write
  an amount, a currency symbol or a "free" or "paid" claim into the code or the strings. Unlock state
  comes from `PurchaseModel`; do not add a second flag.
- **Safety-relevant commands go through the existing gate.** Every command that moves the machine
  (pause, resume, stop, manual cooking, adjusting a running programme, taring, sending a recipe, the
  scheduled start) must pass the existing `canCommand` check in `PurchaseModel` and the robot's own
  `can.*` flags, which say what the robot allows right now. Do not add a second rulebook in the app that
  decides for the robot, and do not add a path to the motor base that skips either check. If you think a
  check is wrong, open an issue and explain it. Do not work around it.
- **No secrets in the repository.** No access tokens, pairing codes, keys, certificates, profiles or
  personal addresses, in code, tests, fixtures, screenshots or the diagnostics text. Test data must be
  invented.
- **Store and legal copy.** Nothing in the app, the documentation or the store copy may tell a user to
  break a manufacturer's terms, to bypass a licence, or to run the robot outside its own safety rules.
  Modifying a robot is a matter for the robot's own project, and this repository only describes how the
  app talks to a robot that already runs Toque.

## What will be rejected

- Changes that skip, weaken or work around the `canCommand` gate, the robot's `can.*` checks, or the
  motor-safety behaviour in `ToqueKit`, without a test and a clear reason.
- A new language, or a string added in only one or two languages.
- A hard-coded price, product name or currency amount.
- Features that send data off the phone, add an analytics or tracking SDK, add an account, or add a
  server the app depends on. The privacy policy says there is none, and a change must keep it true or
  change the policy in the same pull request.
- Code that the app or widget does not need, and dependency additions without a reason in the pull
  request.
- Changes to `project.yml` that point the repository at a different developer account, team or bundle
  identifier.
- Pull requests that mix a refactor with a behaviour change. Split them.
- UI changes with no description of what was tried on a device.

## Branches and pull requests

1. Fork the repository, or, if you have write access, create a branch. Branch names are free; a short
   description of the change is enough.
2. Make the change, and run the two commands above.
3. Open a pull request into `main`. Fill in the template; name every behaviour that only a device can show.
4. CI runs two jobs: **Tests and data checks** and **App build (simulator, unsigned)**. Both must be green
   before the pull request can be merged. Branch protection enforces this.
5. The pull request is **squash-merged**. The branch is deleted automatically after the merge. Do not
   merge commits into `main` yourself, and do not rebase a branch that someone else is reviewing without
   saying so.

Review is done by one person, in spare time. Expect it to take days, not hours.

## Commit messages

Follow what `git log` already shows. Each subject line names the area and then says what changed, in
plain English, with no full stop:

```
Screenshot hook: work with a robot paired, and fix its compile error
Unlock sheet: full-height sheet with a navigation bar
Fastlane: run from the repository root
```

Keep the subject under about 72 characters. Use the body to say why, especially when the change is not
obvious from the diff or touches a safety rule. Squash-merge uses the pull request title, so write that
title as you would want it in the history.

## Licence

The source is under the PolyForm Noncommercial License 1.0.0 (see [LICENSE](LICENSE)). By opening a pull
request you agree that your contribution is published under the same licence. Do not submit code you do
not have the right to contribute.

## Security

Do not report security problems in a public issue or pull request. See [SECURITY.md](SECURITY.md).

## Conduct

Everyone who takes part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md).
