# Security policy

## Reporting a vulnerability

Please report security problems **privately, by e-mail**, to **niklas@being.haus**. Use the subject
line `Toque Companion security`. Do not open a public issue, a pull request or a discussion for it.

Include what you found, the steps to reproduce it, the app version (Settings › About and legal), and
the iOS version. If you have a proof of concept, attach it or describe it; do not post a working exploit
for anything that can move the robot until a fix is out.

## What to expect

- An acknowledgement within **one week**. This is a one-person project, so the acknowledgement may come
  from a holiday or a weekend, but it will come.
- A plain answer on whether it is in scope, and, if it is, a rough plan.
- A fix in a new release where one is needed, and credit in the release notes if you want it.

**There is no bug bounty and no payment for reports.** This project cannot offer one. Thank you is what
there is.

## Scope

In scope, for this repository:

- The iOS app in `App/`, `Shared/` and `Widget/`, as built from this repository.
- The `ToqueKit` package in `ToqueKit/`: the protocol client, pairing parser, request signing, and the
  recipe and journal parsing.
- The scripts in `scripts/` and the GitHub workflows in `.github/workflows/`, including how they handle
  signing material and secrets.

Two things matter most to this project, and reports about them get the most attention:

1. **The pairing token and the HMAC proof.** The access token from pairing is stored in the iOS Keychain,
   and every request is signed with an HMAC-SHA256 proof computed in `ToqueKit/Sources/ToqueKit/Proof.swift`.
   Anything that leaks the token, lets another device or a network attacker pair or sign requests, weakens
   the proof, or makes the app accept a forged state from the robot is in scope and serious.
2. **Anything that could command a motor without the robot's own checks.** Every command that moves the
   machine must pass the app's `canCommand` gate and the robot's own `can.*` flags. A way to send a motor
   command that skips either check, or that makes the app report a state the robot does not have, is in
   scope and serious. A bug that only makes a button look wrong is not a security issue; report it as an
   ordinary issue.

## Out of scope

- **The robot's firmware and the Toque software that runs on the robot**, including its pairing server,
  its root setup and its boot scripts. Report those to the Toque project,
  [Wuki60/MrCuisineVibeConnect](https://github.com/Wuki60/MrCuisineVibeConnect), through its own channels.
- **Third-party services**: Apple (StoreKit, iOS, App Store Connect, TestFlight), GitHub and GitHub Pages,
  Lidl and Monsieur Cuisine's web services, and any network the phone uses. Report those to the provider.
- **The robot's network and its router.** Securing your home network is your job; the app works only on
  the local network you give it.
- Problems that need a jailbroken or otherwise compromised phone, or physical access to an unlocked phone.
- Missing features, UI problems and wrong text. Use an ordinary issue.

## Supported versions

Only the latest release of the app is supported. Fixes go into a new release; older builds are not patched.

## Public disclosure

Once a fix is released, you may write about the problem. Please wait until then, or until a week after
the first acknowledgement if no fix is needed. Keep the details that could help someone attack a robot
out of the write-up until users have had time to update.
