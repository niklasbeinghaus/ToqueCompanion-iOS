# CI/CD: TestFlight and App Store

This repo builds in GitHub Actions on a macOS runner. Nothing secret lives in the repo. The signing
certificate, the two provisioning profiles and the App Store Connect key are **GitHub secrets**; the
workflow imports them into a temporary keychain for the job and deletes that keychain at the end.

| Workflow | Trigger | What it does |
|---|---|---|
| `ci.yml` | PR, push to `main` | XcodeGen, `swift test` in `ToqueKit` (180 tests), unsigned simulator build. No secrets. |
| `beta.yml` | `workflow_dispatch`, tag `v*` | Checks secrets, `fastlane test`, imports signing, `fastlane beta` (TestFlight) |
| `release.yml` | `workflow_dispatch` with `version` (X.Y.Z) | Checks secrets, `fastlane test`, imports signing, `fastlane release` (App Store Connect, **not submitted**) |

### Why there is no certificates repo any more

Earlier the signing material lived in a private git repo managed by `fastlane match`. That is gone.
The certificate and the two profiles are now exported once and stored as secrets, so there is no
second repository to create, no `match` passphrase, and nothing to keep in sync by hand between the
portal, the certificates repo and GitHub. Apple's rules are unchanged: a distribution certificate and
App Store profiles last about a year, and they must be renewed then (see *Rotation* below).

## 1. Secrets

| Secret | What it is | How to produce it |
|---|---|---|
| `BUILD_CERTIFICATE_BASE64` | The *Apple Distribution* certificate **and its private key**, as a base64 `.p12` | Export the `.p12` from Keychain Access (below), then `base64 -i cert.p12 \| pbcopy` |
| `P12_PASSWORD` | The password you set when exporting the `.p12` | Chosen at export time; keep it in a password manager |
| `KEYCHAIN_PASSWORD` | Password of the temporary keychain the job creates. Any long random string; it only lives for one job | `openssl rand -base64 32` |
| `PROFILE_APP_BASE64` | App Store provisioning profile for `app.toque.companion`, base64 | Download from the portal, then `base64 -i <file>.mobileprovision \| pbcopy` |
| `PROFILE_WIDGET_BASE64` | App Store provisioning profile for `app.toque.companion.widget`, base64 | Same, for the widget |
| `PROFILE_NAME_APP` | The profile's **Name** in the portal (e.g. `Toque Companion App Store`). Checked against the file | Shown in the portal profile list; or `security cms -D -i <file>.mobileprovision \| plutil -extract Name raw -` |
| `PROFILE_NAME_WIDGET` | The widget profile's **Name** | Same |
| `ASC_KEY_ID` | Key ID of the App Store Connect API key | App Store Connect › Users and Access › Integrations › Team Keys |
| `ASC_ISSUER_ID` | Issuer ID (UUID) shown on the same page | Same page |
| `ASC_KEY_CONTENT` | The `.p8` key file, **base64-encoded** (one line) | `base64 -i AuthKey_XXXX.p8 \| tr -d '\n'` |

`beta.yml` and `release.yml` run `scripts/require-secrets.sh` as their **first** build step. It lists
**every** missing secret by name and stops before anything is built or uploaded. The same list is
checked again inside the fastlane lanes, so a local run fails the same way.

### Producing the certificate (`BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`)

On a Mac that holds the *Apple Distribution* certificate (Xcode › Settings › Accounts › Manage
Certificates, or created on the portal and installed by double-click):

1. Find it: `security find-identity -v -p codesigning` and look for `Apple Distribution: … (84466DRA78)`.
2. Keychain Access › *My Certificates* › right-click the **Apple Distribution** entry (the one with the
   disclosure arrow, so the private key comes with it) › *Export* › format **Personal Information Exchange (.p12)**.
   Set a strong password: that is `P12_PASSWORD`.
3. Encode and store it without writing a file into the repo:
   ```sh
   base64 -i ~/Secrets/distribution.p12 | tr -d '\n' | gh secret set BUILD_CERTIFICATE_BASE64
   ```
   Then delete the exported `.p12` (`rm -P ~/Secrets/distribution.p12`). Only the secret keeps it.

### Producing the profiles (`PROFILE_*`)

On developer.apple.com › Certificates, Identifiers & Profiles › Profiles, create (or open) the two
**App Store** profiles for `app.toque.companion` and `app.toque.companion.widget`, each tied to the
Apple Distribution certificate above. Download both `.mobileprovision` files, then:

```sh
base64 -i ~/Secrets/Toque_Companion_App_Store.mobileprovision | tr -d '\n' | gh secret set PROFILE_APP_BASE64
base64 -i ~/Secrets/Toque_Companion_Widget_App_Store.mobileprovision | tr -d '\n' | gh secret set PROFILE_WIDGET_BASE64
gh secret set PROFILE_NAME_APP --body "Toque Companion App Store"
gh secret set PROFILE_NAME_WIDGET --body "Toque Companion Widget App Store"
```

The import script reads each profile's UUID from the file itself and installs it under
`<uuid>.mobileprovision`, where Xcode looks for it. It refuses a profile whose name differs from
`PROFILE_NAME_*`.

### Set the rest with `gh`

From the repo folder, after `gh auth login`:

```sh
openssl rand -base64 32 | gh secret set KEYCHAIN_PASSWORD
gh secret set P12_PASSWORD          # prompts; do not put it in shell history
gh secret set ASC_KEY_ID --body "ABCD123EFG"
gh secret set ASC_ISSUER_ID --body "00000000-0000-0000-0000-000000000000"
base64 -i ~/Secrets/AuthKey_ABCD123EFG.p8 | tr -d '\n' | gh secret set ASC_KEY_CONTENT
```

Also create the GitHub environment `appstore-release` (repo *Settings › Environments*) and add yourself
as **required reviewer**. `release.yml` uses it, so every App Store upload waits for your approval.

## 2. What the workflow does with the material

`beta.yml` and `release.yml` run these steps, in this order:

1. `scripts/require-secrets.sh`: all ten secrets present, or stop with the names.
2. `fastlane test` (no signing).
3. `scripts/install-signing.sh`:
   - creates `build.keychain-db` in `$RUNNER_TEMP/toque-signing/`, sets it as the default and the first
     keychain in the search list, unlocks it (`KEYCHAIN_PASSWORD`), sets the auto-lock to 6 h;
   - decodes `BUILD_CERTIFICATE_BASE64` with `base64 --decode` to a temporary `.p12`, imports it with
     `P12_PASSWORD` (`-T /usr/bin/codesign -T /usr/bin/security`, so only those tools may use the key),
     deletes the `.p12`;
   - `security set-key-partition-list -S apple-tool:,apple:` so codesign runs without a UI prompt;
   - fails unless `security find-identity -v -p codesigning` lists an *Apple Distribution* identity;
   - decodes each profile, reads its `UUID` and `Name` (`security cms -D -i … | plutil -extract …`),
     fails if the name differs from `PROFILE_NAME_*`, and copies it to
     `~/Library/MobileDevice/Provisioning Profiles/<uuid>.mobileprovision`.
4. `fastlane beta` / `fastlane release`: sets the project to manual signing (below), builds, uploads.
5. `scripts/cleanup-signing.sh` (`if: always()`): deletes the keychain, removes the two profiles it
   installed, restores the keychain search list, removes the temporary directory.

Nothing is written into the repository. The only files created are in the runner's temporary area,
which is discarded with the job anyway.

### How fastlane signs (`fastlane/Fastfile`)

- `update_code_signing_settings` (both targets): `use_automatic_signing: false`, `team_id: 84466DRA78`,
  `code_sign_identity: "Apple Distribution"`, `profile_name` from `PROFILE_NAME_APP` /
  `PROFILE_NAME_WIDGET`.
- `build_app` (gym), explicit and no portal access:
  ```ruby
  build_app(
    scheme: "ToqueCompanion", project: "ToqueCompanion.xcodeproj", clean: true, output_directory: "build",
    export_method: "app-store",
    export_options: {
      method: "app-store",
      signingStyle: "manual",
      teamID: "84466DRA78",
      provisioningProfiles: {
        "app.toque.companion"        => ENV["PROFILE_NAME_APP"],
        "app.toque.companion.widget" => ENV["PROFILE_NAME_WIDGET"]
      }
    }
  )
  ```
  There is **no `-allowProvisioningUpdates`**. CI never talks to the developer portal while building, so
  a missing or wrong profile fails loudly at the build instead of being silently re-created.

## 3. Rotation: what a renewed certificate costs now

Apple's distribution certificate and App Store profiles expire after about a year. Renewing them means
**updating secrets, not a repository**:

1. Create (or renew) the Apple Distribution certificate and the two App Store profiles on the portal.
2. Export the new `.p12` (§1), then update `BUILD_CERTIFICATE_BASE64` and `P12_PASSWORD` if the password changed.
3. Download the two new profiles and update `PROFILE_APP_BASE64` and `PROFILE_WIDGET_BASE64`. Update
   `PROFILE_NAME_*` only if you renamed them.
4. Run `beta` once. A wrong piece shows up at the import step with a clear message.

That is four secrets, roughly ten minutes, and nothing to merge. Note that a profile is tied to its
certificate: if you create a new certificate, both profiles must be recreated against it.

Adding a capability to the app or widget (for example App Groups) changes the profile too: regenerate
it on the portal and update `PROFILE_*`.

## 4. The App Store Connect API key

- Create a **Team Key** with **App Manager** access (upload and metadata). Download the `.p8` **once**.
- It is used for uploads only (`app_store_connect_api_key` in the lanes), through `ASC_KEY_ID`,
  `ASC_ISSUER_ID` and `ASC_KEY_CONTENT`. Nothing signs with it.
- Rotating it is the same as above: create a new key, update the three secrets, revoke the old key.

## 5. Run it

- **CI**: automatic on every PR and on pushes to `main`. Nothing to configure.
- **TestFlight**: Actions › *TestFlight* › *Run workflow*, or `git tag v0.1.0 && git push origin v0.1.0`.
  Build number = the workflow run number (never lower than the latest uploaded build + 1). The upload
  is not waited on (`skip_waiting_for_build_processing`); check App Store Connect › TestFlight after
  Apple finishes processing.
- **App Store**: Actions › *App Store submission* › *Run workflow* › `version` = `X.Y.Z`. Approve the
  environment. The build lands as *Prepare for Submission*. **You press Submit for Review** in App Store
  Connect. The lane never submits.

### Local equivalents

The lanes run on a Mac with the same environment variables, kept outside the repo (for example
`~/.config/toque/asc.env`, sourced by hand; `.env*` is gitignored anyway). Locally the signing
identity and profiles are normally already installed, so the import script is not needed: set the
variables so the lane's check passes, and the lane signs with what Xcode finds.

```sh
bundle install
bundle exec fastlane test                      # swift test + simulator build (matches CI)
bundle exec fastlane beta                      # needs all ten variables exported
bundle exec fastlane release version:0.2.0     # uploads, does not submit
```

Without the signing variables, `xcodegen generate` plus the `xcodebuild` line in `ci.yml` is enough to build.

`bundle install` needs `Gemfile.lock`, which is committed. It was generated with a recent Bundler on a
Mac; if `ruby/setup-ruby` complains about the `BUNDLED WITH` version, run `bundle lock --update` on
your machine and commit the result.

## 6. App Store metadata (`fastlane/metadata/`)

German and English copy is written and lives in `fastlane/metadata`; it is uploaded to App Store Connect
with the API rather than by hand. `fastlane release` still refuses to run while any `TODO` is left.
`fastlane release` **refuses to run while any `TODO` is left** (except the two empty demo files). Fill in:

- `copyright.txt`, `primary_category.txt` (an App Store category ID, e.g. `FOOD_AND_DRINK`)
- `en-US/`: `name`, `subtitle`, `description`, `keywords`, `promotional_text`, `release_notes`,
  `support_url`, `marketing_url`, `privacy_url`
- `review_information/`: contact fields for App Review; `notes.txt` explains the robot requirement;
  `demo_user.txt` / `demo_password.txt` stay empty until a demo mode exists.

The product plan rules out the names *Monsieur Cuisine* and *Lidl* in the app name, subtitle, keywords and icon;
the description may name the robot as a compatibility fact, with the non-affiliation sentence.

## 7. What this cannot do yet

- **The app talks only to a robot on the user's own LAN.** Without that robot the app does nothing useful.
  **TestFlight testers and App Review reviewers cannot test it** unless they own a Monsieur Cuisine Connect.
- A reviewer needs a **demo mode** to review anything at all; it ships in the app as *Try a demo cook*.
  It is not built. Until then, `demo_user`/`demo_password` stay empty and the notes must say the app
  needs the user's own robot, which will likely get the build rejected.
- **Internal TestFlight only** is possible now: testers you add in App Store Connect who own the robot.
- TestFlight builds expire after 90 days. Upload a new build to renew.
- Apple's *App Store* review also checks the description and screenshots, which are not in this repo.
  The `screens` lane is a deliberate no-op.

## 8. Things that will fail the first time, until you do them

- `beta.yml` / `release.yml`: fail at *Check required secrets* with the list of names until §1 is done.
- `install-signing.sh`: *no valid 'Apple Distribution' identity* means the `.p12` or its password is
  wrong, or the Apple intermediate certificate is missing from the export.
- *profile is named '…' but PROFILE_NAME expects '…'*: the secret `PROFILE_NAME_*` does not match the
  profile's Name in the portal.
- `upload_to_*`: fails until the App IDs `app.toque.companion` and `app.toque.companion.widget` and the app record
  exist on the portal and in App Store Connect.
- `release`: fails with *Placeholders still present* until `fastlane/metadata/` is filled in.
- `ci.yml` and the `fastlane test` lane are ready to run; they need no secrets.
- The workflows select `Xcode 27.2` if the runner image has it, otherwise they print a warning and use
  the default Xcode. If the default is too old for this project, the build fails there.
- Verified on a real macOS runner: the keychain import, the profile UUID extraction, the manual export, the
  export. The first `beta` run is the test. The cleanup step runs even when an earlier step failed.

## Family Sharing (App Store Connect, not CI)

The unlock product is shared with the buyer's family: In-App Purchases › the product › Family Sharing ›
Turn On. It is **irreversible** for that product and applies to the product, not to the app.

Nothing in the build changes: `Transaction.currentEntitlements` already includes family-shared purchases,
and the entitlement check deliberately does not filter on `ownershipType`.
