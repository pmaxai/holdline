# Releasing Holdline

This is the technical reference for the TestFlight workflow. The step-by-step guide for the Apple Developer account and App Store Connect lives in the Holdline release guide doc.

## How a build reaches TestFlight

1. **TestFlight** workflow (`.github/workflows/testflight.yml`) starts on its own when **CI** passes on `main`, and builds exactly the commit CI tested. It runs on a macOS 26 runner with Xcode 26.
2. `scripts/check_app_store_connect.rb` checks the setup in a few seconds: the format of the secrets, that Apple accepts the API key, that the app record exists, that the key may manage certificates, and that the App ID has iCloud. Each problem fails the run with a message that says what to change.
3. It generates the Xcode project with XcodeGen.
4. `fastlane ios beta`:
   - reads the bundle ID from `Config/App.xcconfig`;
   - downloads the App Store certificate and provisioning profile with **match** from your private signing repository (on the very first run it creates them);
   - picks the next build number (latest TestFlight build + 1);
   - switches the app target to manual signing with that profile and checks the bundle ID Xcode will use;
   - archives a Release build and exports an `.ipa`;
   - uploads it to App Store Connect with the API key.
5. App Store Connect processes the build (usually 5–30 minutes). Internal testers get it automatically if their group has automatic distribution turned on.

`ITSAppUsesNonExemptEncryption` is `NO` in `Info.plist`, so builds don't wait on the export-compliance question.

## Secrets and variables

Add these in GitHub under **Settings › Secrets and variables › Actions**.

| Name | Kind | Value |
| --- | --- | --- |
| `ASC_KEY_ID` | Secret | Key ID of the App Store Connect API key (10 characters). |
| `ASC_ISSUER_ID` | Secret | Issuer ID shown above the keys list (a UUID). |
| `ASC_KEY_P8` | Secret | The whole contents of `AuthKey_XXXXXXXXXX.p8`, including the BEGIN and END lines. Base64 also works. |
| `APPLE_TEAM_ID` | Variable (or secret) | Your 10-character Team ID from the Membership page. |
| `MATCH_GIT_URL` | Variable (or secret) | HTTPS URL of the private signing repository, for example `https://github.com/pmaxai/holdline-signing.git`. |
| `MATCH_GIT_TOKEN` | Secret | Fine-grained GitHub token with **Contents: Read and write** on the signing repository only. |
| `MATCH_PASSWORD` | Secret | A long random password. match encrypts the certificate and profile with it. Keep a copy in your password manager. |

The API key needs the **Admin** role, because match creates the distribution certificate and profile through the API.

## Running it

- **Automatically:** every change that lands on `main` and passes CI is uploaded. If CI fails, nothing is uploaded. Changes that only touch `docs/` or Markdown files don't run CI, so they don't upload either.
- **By hand:** **Actions › TestFlight › Run workflow.** Optional fields: *What to test* (shown to testers) and *Recreate the provisioning profile* (tick this after you change capabilities on the App ID).
- Or push a tag: `git tag v1.0.0 && git push origin v1.0.0`.

If several changes land while a build is running, the next run builds the newest one and the ones in between are skipped.

To ship a new version to the App Store, raise `MARKETING_VERSION` in `Config/App.xcconfig` first (for example 1.0.1 or 1.1.0). Build numbers go up on their own.

## Troubleshooting

| Error in the log | What to do |
| --- | --- |
| `Missing secrets: …` | Add the listed secrets or variables. Names are case-sensitive. |
| `Couldn't read builds from App Store Connect … Create the app in App Store Connect` | Create the app record with the same bundle ID, then run again. |
| `Could not find App ID with bundle identifier` | Register the bundle ID under Certificates, Identifiers & Profiles. |
| `Provisioning profile … doesn't include the com.apple.developer.ubiquity-kvstore-identifier entitlement` (or `game-center`) | Turn on iCloud and Game Center for the App ID, then run the workflow with *Recreate the provisioning profile* ticked. |
| `You have already reached the maximum allowed number of certificates` | Revoke an unused Apple Distribution certificate in the developer portal, or point match at the existing one. |
| `Authentication credentials are missing or invalid` / 401 | The API key ID, issuer ID or `.p8` contents are wrong, or the key was revoked. |
| `remote: Permission to … denied` from match | The `MATCH_GIT_TOKEN` can't write to the signing repository. |
| `ITMS-90725: SDK version issue` | The runner's Xcode is too old. The workflow uses `macos-26`; check the Xcode version in the log. |

## Signing repository

match keeps the encrypted certificate (`certs/distribution`) and profile (`profiles/appstore`) in the private repository. Anyone with that repository and `MATCH_PASSWORD` can sign builds for your team, so keep both private. The certificate expires after a year; when it does, delete the two folders in the signing repository, revoke the old certificate in the portal, and run the TestFlight workflow again.
