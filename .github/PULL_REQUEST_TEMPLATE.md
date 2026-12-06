## What changed

<!-- One or two sentences. Which files or areas, and what the user sees differently, if anything. -->

## Why

<!-- The problem this solves, or the issue it closes (Fixes #…). -->

## How it was tested

<!--
List what you ran and what you saw. Be specific about anything that only a device can show: the iPhone
model, the iOS version, the robot (Connect or Smart), the Live Activity, the Lock Screen, Counter mode,
the camera scan, notifications. Say "not tested on a device" if that is the case; that is acceptable,
but say it.
-->

## Checklist

- [ ] `cd ToqueKit && swift test` passes locally.
- [ ] `./scripts/check-data.sh` passes locally.
- [ ] Every new or changed string is in `Shared/Localizable.xcstrings` with en, de and fr.
- [ ] No price, currency amount or product claim is hard-coded; prices come from `product.displayPrice`.
- [ ] Anything that moves the robot goes through the existing `canCommand` gate and the robot's `can.*` flags.
- [ ] No secret, token, key, certificate, provisioning profile, pairing code or personal address is in this change.
- [ ] I have said above what was checked only on a device.
