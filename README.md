# Holdline

Holdline is a single-player idle lane-defense game for iPhone and iPad. Summoned wardens march out of a crystal Citadel along one lane and hold it against creatures pouring from a void rift. Every run makes the army permanently stronger. Runs last 3–8 minutes, the game works fully offline, and it earns money only from in-app purchases.

This repository holds the first playable: one battlefield (Outpost), three troop types, the void creatures plus the Colossus boss, the Forge (permanent upgrades), the Arcanum (research), offline patrol, daily missions, the store, iCloud saves, a Game Center leaderboard, and English and German text.

## Layout

| Path | What it is |
| --- | --- |
| `Packages/HoldlineCore` | Every game rule in pure Swift with no UI: `balance.json`, the 30-tick lane simulation, progression, economy, unit tests and the balancing bot. Builds on macOS, iOS and Linux. |
| `App/` | The iOS app: SwiftUI menus, SpriteKit battle renderer, StoreKit 2, Game Center, notifications, synthesized audio. |
| `UITests/` | A launch smoke test and the App Store screenshot generator. |
| `project.yml` | XcodeGen project definition. The `.xcodeproj` is generated, not committed. |
| `Config/` | `App.xcconfig` (bundle ID, version) and the StoreKit test configuration. |
| `fastlane/` | Signing (match) and TestFlight upload lanes. |
| `.github/workflows/` | CI, TestFlight, and the balance lab. |
| `docs/` | Privacy policy, support page and landing page for GitHub Pages; `RELEASING.md`. |
| `scripts/` | App icon, string catalog and balance-variant generators. |

## Build locally

You need a Mac with Xcode 26 or later.

```sh
brew install xcodegen
xcodegen generate
open Holdline.xcodeproj
```

To run on a device, create `Config/Signing.local.xcconfig` with `DEVELOPMENT_TEAM = <your team ID>`. The Run scheme uses `Config/Holdline.storekit`, so purchases work in the simulator without App Store Connect.

Game rules can be tested on any machine with Swift:

```sh
cd Packages/HoldlineCore
swift test
swift run -c release BalanceBot --runs 1000
```

## Balancing

All numbers live in `Packages/HoldlineCore/Sources/HoldlineCore/Resources/balance.json`. The balancing bot plays simulated weeks for idle, active and paying players and checks the pacing targets from the design document (session 1: wave 10–12, day 1: about 20, day 3: 35–40, day 7: 50) within ±20%. CI fails if the active free player misses a target.

To compare alternatives, edit `scripts/make_balance_variants.py` and run the **Balance lab** workflow. Each variant gets its own report.

The app can also load a newer balance file without an app update from `https://pmaxai.github.io/holdline/balance.json` (put it in `docs/balance.json`). It must have the same `schema`, a higher `version`, and pass validation, otherwise the app ignores it. It applies from the next run.

## CI and TestFlight

- **CI** runs on every pull request and every push to `main`: game-rule tests and the balancing bot on Linux, then two iPhone builds and an iPad build with a UI smoke test, plus App Store screenshots in English and German (artifacts `screenshots-iphone-6.3` (required by App Store Connect), `screenshots-iphone-6.9` (optional) and `screenshots-ipad-13`).
- **TestFlight** builds a signed release and uploads it. It runs on its own after every successful CI run on `main`. You can also start it from the Actions tab with **Run workflow**, or push a tag such as `v1.0.0`. One-time setup is in [`docs/RELEASING.md`](docs/RELEASING.md).

## Languages

Strings are in `App/Resources/Localizable.xcstrings` (English source, German). German text lives in `scripts/strings_de.py`; run `python3 scripts/make_strings.py` after changing it.
