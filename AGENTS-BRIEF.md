# Boo Sort — brief for every build agent (read fully before writing code)

We are turning the designer package in `package/` into a real iPhone app in `app/` (XcodeGen project, `app/project.yml`; every `.swift` under `app/App`, `app/Game`, `app/GameKitLite/Sources` is compiled into the app automatically — new files need no project change).

**Source of truth** (from `package/01_PROMPTS/00-START-HERE.md`): the prototype `package/03_PLAYABLE_PROTOTYPE/` wins on look and feel, `src/engine.js` wins on rules, `package/02_DESIGN/tokens.json` on colors/sizes, `package/02_DESIGN/strings.en.json` (copy in `app/Resources/strings.en.json`) on words. Numbers: `package/02_DESIGN/GAME-DESIGN.md`, `MONETIZATION.md`. Screens: `package/02_DESIGN/SCREENS.md` + pictures `package/06_SCREENS/NN-name.jpg` (look at the ones for your area with the Read tool — it shows images). Developer spec: `package/01_PROMPTS/01-DEVELOPER-AGENT.md` (milestones M0–M7).

## Hard constraints
- **Nobody can compile here** (Windows, no Swift). The integrator compiles on a GitHub Mac afterwards. So write *conservative, boring Swift 5*: iOS 17 APIs only, explicit types where inference is tricky, no result-builder tricks, no macros (`@Observable` is NOT allowed — use `ObservableObject`/`@Published`), no third-party code. Before you call any existing type/func/property, **grep for its exact declaration** and match the signature. Never invent members of existing types — if you need one, add it in an `extension` inside YOUR file.
- `SWIFT_DEFAULT_ACTOR_ISOLATION` is nonisolated, strict concurrency minimal. Mark SwiftUI-facing classes `@MainActor`.
- Only touch the files you own (table below). Need a change elsewhere? Write it in your report under "Needs from others" — do not edit.
- All visible text via `L("key")` / `L("key", n: 3)` / `L("key", ["a": ..])` from `app/Game/App/BooContract.swift`. If a key you need is missing in strings.en.json, use the closest existing one and list the missing key in your report (do not edit the json unless you own it).
- Colors/fonts: `@Environment(\.theme) var theme` (`GameKitLite/Sources/Feel/Theme.swift`, loads tokens.json) — `theme.color(path: "color.x.y")`, `theme.font(.display, size:)`; check tokens.json for real paths. Fonts DynaPuff 700 (display) and Baloo 2.
- Pictures: names from `app/Resources/Assets.xcassets` (see `package/05_ART/sprites.json` for size/use). `Image("name")`. Check the imageset exists (`ls app/Resources/Assets.xcassets | grep name`).
- Navigation and sheets: `app/Game/App/BooContract.swift` (`BooNav`, `BooRoute`, `BooSheet`, `BooPlayRequest`). Every screen: `@EnvironmentObject var nav: BooNav`, `@EnvironmentObject var services: GameServices`, init without arguments (or only the route's value). Do NOT edit BooContract.swift.
- Progress/save model: `app/Game/App/BooProgress.swift` (read it). Saves go through `services.save` (`SaveStore`), coins through `services.economy`, ads through `services.director` (`AdDirector`), purchases through `services.store`.
- American spelling. No analytics/tracking beyond the existing `services.analytics` calls. No ad IDs, prices or text in code.
- Do not run git commands that change state (no commit, no checkout, no stash). The integrator commits.

## Ownership (one owner per file)
| Agent | Owns (create/edit) |
|---|---|
| A shell | `app/Game/App/BooShell.swift` (new), `app/Game/App/BooSortApp.swift`, `app/Game/Screens/Splash*.swift`, `Home*.swift`, `Map*.swift`, `Tutorial*.swift`, `HowToPlay*.swift`, `app/Resources/shot-list.txt`, `app/GameKitLite/Sources/App/AppShell.swift` (may delete its old screens or keep them compiling) |
| B play | `app/Game/Screens/Play*.swift`, `Panels*.swift` (pause, win, fail, need-more, new-twist, endless-over), `AdPlaceholder*.swift` |
| C board | everything in `app/Game/Board/` |
| D rules | everything in `app/Game/Rules/`, `app/GameTests/`, `app/GameKitLite/Tests/` |
| E meta | `app/Game/Screens/House*.swift`, `Families*.swift`, `FamilyCard*.swift`, `Gift*.swift`, `Daily*.swift`, `Endless*.swift` (intro screens 15/16), `app/Game/App/BooProgress.swift`, `app/Game/App/BooMeta*.swift` |
| F money | `app/Game/Screens/Shop*.swift`, `Pass*.swift`, `Settings*.swift`, everything in `app/GameKitLite/Sources/Store/`, `Ads/`, `Core/Economy.swift`, `Core/AdPacer.swift`, `Core/AdRules.swift`, `Core/RemoteConfig.swift`, `app/Resources/remote_config.json`, `app/Resources/Config.plist`, `app/Products.storekit` |
| G feel | everything in `app/GameKitLite/Sources/Feel/`, `app/Game/UI/*.swift` (new shared components: buttons, panels, coin pill, top bar — others may USE them only after they exist; to avoid waiting, others write their own private views) |

## Screenshot hook
The app launched with arguments `-preview -shot <name>` must open directly on that screen with believable data (BooShell implements it). Names: `splash home map play play-late new-twist pause how-to-play win fail need-more daily endless endless-play endless-over house families family-card gift shop pass settings`. Screens owned by others are reached via `nav`; agents B/E/F: make your screen render sensibly with preview data when opened that way.

## Report back (your final message)
1. Files created/changed. 2. What is done vs the spec, honestly. 3. Every existing symbol you relied on (type.member) so the integrator can check. 4. "Needs from others". 5. Missing string keys / images.
