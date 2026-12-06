# CI/CD: TestFlight and App Store

This repo builds in GitHub Actions on a macOS runner. Nothing secret lives in the repo: certificates,
profiles and the App Store Connect key stay in GitHub secrets and in a **private** certificates repo.

| Workflow | Trigger | What it does |
|---|---|---|
| `ci.yml` | PR, push to `main` | XcodeGen, `swift test` in `ToqueKit` (169 tests), unsigned simulator build |
| `beta.yml` | `workflow_dispatch`, tag `v*` | Checks secrets, then `fastlane test`, then `fastlane beta` (TestFlight) |
| `release.yml` | `workflow_dispatch` with `version` (X.Y.Z) | Checks secrets, then `fastlane test`, then `fastlane release` (App Store Connect, **not submitted**) |

## 1. Secrets

| Secret | Used by | What it is |
|---|---|---|
| `ASC_KEY_ID` | beta, release | Key ID of the App Store Connect API key |
| `ASC_ISSUER_ID` | beta, release | Issuer ID (UUID) shown on the App Store Connect *Keys* page |
| `ASC_KEY_CONTENT` | beta, release | The `.p8` file, **base64-encoded** (one line) |
| `MATCH_GIT_URL` | beta, release | URL of the private certificates repo, e.g. `https://github.com/<you>/toque-certs.git` |
| `MATCH_PASSWORD` | beta, release | Passphrase that encrypts the certificates repo. Keep it in a password manager too |
| `MATCH_GIT_BASIC_AUTHORIZATION` | beta, release, **only if needed** | `base64("<github-user>:<token>")` for an HTTPS certificates repo, if the runner cannot clone it otherwise. Optional; not in the required check |

`beta.yml` and `release.yml` stop before touching anything and print the names of **every** missing
required secret (`scripts/require-secrets.sh`). The lanes check again, so a local run fails the same way.

### Set them with `gh`

From the repo folder, after `gh auth login`:

```sh
gh secret set ASC_KEY_ID --body "ABCD123EFG"
gh secret set ASC_ISSUER_ID --body "00000000-0000-0000-0000-000000000000"
base64 -i ~/Secrets/AuthKey_ABCD123EFG.p8 | tr -d '\n' | gh secret set ASC_KEY_CONTENT
gh secret set MATCH_GIT_URL --body "https://github.com/<you>/toque-certs.git"
gh secret set MATCH_PASSWORD        # prompts; do not put it in shell history
# only if the certificates repo needs HTTPS auth:
printf '%s' "<github-user>:<token>" | base64 | tr -d '\n' | gh secret set MATCH_GIT_BASIC_AUTHORIZATION
```

Also create the GitHub environment `appstore-release` (repo *Settings › Environments*) and add yourself
as **required reviewer**. `release.yml` uses it, so every App Store upload waits for your approval.

## 2. Create the certificates repo (once)

1. On GitHub, create a **private** repo, e.g. `toque-certs`. It stores only encrypted files.
2. Locally, with the API key in the environment (never in a file in this repo):
   ```sh
   export ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_CONTENT="$(base64 -i ~/Secrets/AuthKey_XXXX.p8)"
   export MATCH_GIT_URL=https://github.com/<you>/toque-certs.git MATCH_PASSWORD='<passphrase>'
   bundle install
   bundle exec fastlane match appstore
   ```
   This creates the Apple Distribution certificate and the App Store profiles for
   `app.toque.companion` and `app.toque.companion.widget`. Run it once, from one machine, not in CI.
   Later CI runs use `readonly`.

## 3. Create on App Store Connect and the developer portal (owner only)

Nothing here can be created by the repo. Do it once, in this order:

1. **Certificates, Identifiers & Profiles** (developer.apple.com, team `84466DRA78`):
   - App ID `app.toque.companion` (the app) and `app.toque.companion.widget` (the widget extension).
   - Capabilities: **App Groups** and **Time Sensitive Notifications** if the app will use them.
     `App/ToqueCompanion.entitlements` is empty today, so there is nothing to preserve yet.
     If you add a capability later, the App Store profile must be regenerated:
     `bundle exec fastlane match appstore --force` (run locally).
2. **App Store Connect › Users and Access › Integrations › App Store Connect API › Team Keys**: create a
   key with **App Manager** access (upload + metadata). Download the `.p8` **once**. Note its Key ID and
   the Issuer ID.
3. **App Store Connect › Apps › +**: new app, bundle ID `app.toque.companion`, SKU of your choice,
   primary language. The name must be your own (see the naming rule in the product plan, §7).
4. **TestFlight**: create an *internal* group (team members only, no review needed). Add an *external*
   group only once the demo mode exists (see *What cannot work yet*).
5. Fill in `fastlane/metadata/` (see below) before the first `release`.

## 4. Run it

- **CI**: automatic on every PR and on pushes to `main`. Nothing to configure.
- **TestFlight**: Actions › *TestFlight* › *Run workflow*, or `git tag v0.1.0 && git push origin v0.1.0`.
  Build number = the workflow run number (never lower than the latest uploaded build + 1). The upload
  is not waited on (`skip_waiting_for_build_processing`); check App Store Connect › TestFlight after
  Apple finishes processing.
- **App Store**: Actions › *App Store submission* › *Run workflow* › `version` = `X.Y.Z`. Approve the
  environment. The build lands as *Prepare for Submission*. **You press Submit for Review** in App Store
  Connect. The lane never submits.

### Local equivalents

The same lanes run on a Mac with the same environment variables, which you keep outside the repo
(for example `~/.config/toque/asc.env`, sourced by hand; `.env*` is gitignored anyway):

```sh
bundle install
bundle exec fastlane test                      # swift test + simulator build (matches CI)
bundle exec fastlane beta                      # needs the five required variables exported
bundle exec fastlane release version:0.2.0     # uploads, does not submit
```

Without the signing variables, `xcodegen generate` plus the `xcodebuild` line in `ci.yml` is enough to build.

## 5. App Store metadata (`fastlane/metadata/`)

The folder tree is in place, with `TODO` in every text file. I did not write any App Store copy.
`fastlane release` **refuses to run while any `TODO` is left** (except the two empty demo files). Fill in:

- `copyright.txt`, `primary_category.txt` (an App Store category ID, e.g. `FOOD_AND_DRINK`)
- `en-US/`: `name`, `subtitle`, `description`, `keywords`, `promotional_text`, `release_notes`,
  `support_url`, `marketing_url`, `privacy_url`
- `review_information/`: contact fields for App Review; `notes.txt` explains the robot requirement;
  `demo_user.txt` / `demo_password.txt` stay empty until a demo mode exists.

The product plan (§7) rules out the names *Monsieur Cuisine* and *Lidl* in name, subtitle, keywords and icon.

## 6. What this cannot do yet

- **The app talks only to a robot on the user's own LAN.** Without that robot the app does nothing useful.
  **TestFlight testers and App Review reviewers cannot test it** unless they own a Monsieur Cuisine Connect.
- A reviewer needs a **demo mode** (plan §7) before any external TestFlight group or App Store submission.
  It is not built. Until then, `demo_user`/`demo_password` stay empty and the notes must say the app
  needs the user's own robot, which will likely get the build rejected.
- **Internal TestFlight only** is possible now: testers you add in App Store Connect who own the robot.
- TestFlight builds expire after 90 days. Upload a new build to renew.
- Apple's *App Store* review also checks the description and screenshots, which are not in this repo.
  The `screens` lane is a deliberate no-op.

## 7. Things that will fail the first time, until you do them

- `beta.yml` / `release.yml`: fail with *Missing repository secret(s)* until section 1 is done.
- `match`: fails until the certificates repo exists and `fastlane match appstore` has been run once (section 2).
- `upload_to_*`: fails until the App ID and the app record exist (section 3).
- `release`: fails with *Placeholders still present* until `fastlane/metadata/` is filled in.
- `ci.yml` and the `fastlane test` lane are ready to run; they need no secrets.
- The workflows select `Xcode 27.2` if the runner image has it, otherwise they print a warning and use
  the default Xcode. If the default is too old for this project, the build fails there.
- `ruby/setup-ruby` with `bundler-cache: true` needs a committed `Gemfile.lock`. Run `bundle install`
  once locally and commit the lock file.
