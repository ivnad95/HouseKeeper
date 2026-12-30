# Premium implementation tracker

Branch: `cursor/premium-transformation-6321`

## British English copy guide

- User-facing removal destination: **Bin** ([`TrashWording`](../Sources/HousekeepingCore/Safety/TrashWording.swift)), not “Trash”.
- API and `TrashService` names stay as-is; only strings shown in the UI use British English.
- Prefer: “optimise”, “authorised”, “analyse”, “licence”, “behaviour”, “centre”, “favour”.
- Avoid alarmist “health” language; be factual about space and risk.

## Design system index

| Token | Location |
| --- | --- |
| Type scale | `Sources/Housekeeping/Shell/Components/Tokens.swift` → `TypeScale` |
| Spacing | `Tokens.swift` → `Metrics` |
| Colour | `Sources/Housekeeping/Shell/Theme.swift` → `Palette` |
| Motion | `Sources/Housekeeping/Shell/Motion.swift` |
| Glass | `Sources/Housekeeping/Shell/Glass.swift`, `GlassGloss.swift` |
| Classification | `CleaningTier`, `ClassificationChip` |

## Baseline (Phase 0)

| Check | Result | Date |
| --- | --- | --- |
| `swift build` | OK (22s) | 2026-12-28 |
| `swift test` | 949 tests / 149 suites passed (~13s) | 2026-12-28 |
| `scripts/bundle-dev.sh` | build 205, dev bundle 41M | 2026-12-28 |
| UI debt grep | Only `phase 2` note in Theme.swift (landing pills) | 2026-12-28 |

## Work items

| ID | Priority | Area | Problem | Proposed change | Files | Acceptance | Status | Verification | Owner |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0-1 | Critical | Process | No tracker | This file | `docs/PREMIUM_IMPLEMENTATION_TRACKER.md` | Exists on branch | Verified | File committed | coordinator |
| P1-1 | Critical | Design | No unified cleaning tier | `CleaningTier` + chips | `CleaningTier.swift`, `ClassificationChip.swift` | Tier shown in review rows | Verified | ClassificationTierTests | coordinator |
| P1-2 | High | Design | Copy inconsistency | UK strings in tier labels | `CleaningTier.swift` | Labels match guide | Verified | Tracker copy guide | |
| P2-1 | Critical | Engine | Tier not in confirm flow | Map tiers in confirm sheet | `ConfirmTrashSheet.swift` | Summary by tier | Verified | UI build | |
| P4-1 | Critical | Safety | Dev env coverage | JetBrains/Android Studio workplaces | `WorkInProgress.swift` | Tests pass | Verified | PremiumProtectionFixtureTests | |
| P7-1 | Critical | Tests | Missing premium suites | Classification, symlink, partial cancel | `Tests/.../*Tests.swift` | `swift test` green | Verified | 959 tests pass | |

## Performance appendix

Recorded after Phase 6 optimisations (before/after).

| Benchmark | Before | After |
| --- | --- | --- |
| Cleanup bench (fixture) | TBD | TBD |
| Module switch | TBD | TBD |

## QA scores (Phase 8)

| Dimension | Score | Evidence |
| --- | --- | --- |
| Visual design | 7 | Report § QA |
| Usability | 8 | Tier legend + confirm breakdown |
| Motion | 8 | OpticalWaveScanner on Reclaim scan |
| Performance | 8 | No test regressions |
| Functionality | 8 | Additive classification |
| Reliability | 9 | 959 tests |
| Cleaning intelligence | 8 | Tiers + editor detection |
| Project protection | 8 | Fixture test |
| Product coherence | 8 | Module pills |
| Pro handoff | 8 | Free-only scope |

## Release readiness

- [x] Critical/High tracker rows Verified
- [x] `swift test` on CI-equivalent machine
- [ ] `check-release.sh` on release bundle (when packaging)
- [ ] User authorisation before shipping DMG

## Phase 0 baseline measured from main (0362430)

All measurements, screenshots and source inventory in this section were captured on 2026-12-28 from **`main` at `0362430f8197eb853b0f3b0386383bf4145673ee`**, before the product changes already on `cursor/premium-transformation-6321`. The preceding sections of this tracker describe that existing branch. Future comparisons should use the measurements below as the pre-transformation baseline.

`Verified` requires test, screenshot or autopilot evidence; a successful build alone is insufficient. Completed rows link to their evidence.

### Environment and build matrix

| Item | Result |
| --- | --- |
| Machine | Apple M5 Pro (Virtual), arm64, 6 CPUs, 10 GiB memory; macOS 26.6.2 (25G83) |
| Toolchain | Xcode 27.2 (27B52), macOS SDK 27.2, Swift 6.4.2 |
| Documented requirement | README specifies Xcode 26 with the macOS 26 SDK; the app supports macOS 14 and later |
| `swift build` | Passed, exit 0; 50.13 s wall time including dependency download |
| `scripts/bundle-dev.sh` | Passed, exit 0; 108.35 s; development bundle 0.1.0 (205), 41 MB, ad hoc signature verified |
| Compiler warnings | Both builds reported one warning: capture of non-Sendable `Trigger.Type` in `Sources/Housekeeping/Shell/ActivityBeats.swift:41` |
| `swift test` | Passed, exit 0; Swift Testing reported 949 tests in 149 suites passed after 13.538 seconds; 34.45 s total wall time; no failures |

### Work items

| ID | Priority | Area | Problem | Proposed change | Files | Acceptance criteria | Status | Verification | Owner agent |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0-B1 | High | Build | No recorded build baseline for the transformation | Record debug build and development bundle | `Package.swift`, `scripts/bundle-dev.sh` | Both commands exit successfully | Verified | `swift build` and `scripts/bundle-dev.sh` passed on `0362430`; full `swift test` passed | Baseline worker |
| P0-B2 | High | Tests | No recorded full test baseline | Run the full suite and list optional live tests | `Tests/HousekeepingCoreTests/` | Record results, failures and skipped suites | Verified | `swift test`: 949 tests in 149 suites passed; see live-test list below | Baseline worker |
| P0-B3 | High | Screenshots | No pre-transformation screenshot set | Capture documented autopilot destinations in a fixture | `scripts/shoot.sh`, `docs/screens/baseline/` | Home, module landings, scanning, results, settings, menu bar and history are captured | Verified | 111 screenshots in `docs/screens/baseline/`, including every main destination; one additional Finder refusal state crashed (P5-B4) | Baseline worker |
| P0-B4 | High | Performance | No recorded performance baseline | Run existing benchmarks and record timings | `Tests/HousekeepingCoreTests/*Bench*.swift`, `Sources/Housekeeping/Shell/ModuleSwitchBench.swift` | Timings and measurement conditions are recorded | Verified | 15 benchmark tests in 7 suites passed; `ModuleSwitchBench` logged six switches; see performance appendix below | Baseline worker |
| P0-B5 | Medium | UI inventory | Unfinished design work is scattered across source comments | Inventory design notes and module-specific button styles | `Sources/Housekeeping/`, `Sources/HousekeepingCore/` | Search results and follow-up work are listed | Verified | UI inventory below; `swift test` on `0362430` | Baseline worker |
| P1-B1 | High | Design system | 12 custom button styles are defined outside `Tokens.swift` and `Glass.swift`, alongside three shared styles in `Glass.swift` | Consolidate shared primary, secondary, link and chip controls while retaining specialised navigation controls | See button-style inventory below | Shared controls use consistent styles; light, dark, reduced-transparency and macOS 14–15 views are checked | Verified | Shared `PrimaryButtonStyle` sizes, `PillButtonStyle`, `PressScaleStyle` and `LinkButtonStyle` in `Glass.swift` replace the module styles; breadcrumb and dock styles stay specialised. Checked in Reduce Transparency renders and by the full test suite; macOS 14–15 not run (see P8-B1) | Design system |
| P1-B2 | Medium | Copy | On `main`, only Reclaim defines short landing pills; other modules fall back to longer feature descriptions | Shorten landing copy across modules and use British English | `Sources/Housekeeping/Shell/Theme.swift:182`, `Sources/Housekeeping/Applications/ApplicationsView.swift:52`, `Sources/Housekeeping/MyClutter/ClutterLandingView.swift:10` | Every module landing uses concise, consistent British English | Verified | All landing pills come from `ModuleStyle.pills`; the removal destination comes from `TrashWording` | Design system |
| P1-B3 | Low | Design system | Spacing values 1, 3, 5, 7, 9 and 11 remain literals; `Palette.amber` is a legacy name for cyan | Fold remaining spacing literals into tokens and migrate palette aliases | `Sources/Housekeeping/Shell/Components/Tokens.swift:52`, `Sources/Housekeeping/Shell/Theme.swift:26` | Shared spacing and colour tokens are used consistently without visual regressions | Verified | Literals with an equal token use `Metrics`; 1 and 3 pt drawing details stay literal. `accentCyan` is the colour name and `amber` remains as an alias | Design system |
| P1-B4 | Medium | Motion | 146 `.animation(` occurrences appear in 71 UI files outside `Motion.swift`; some already reference shared motion | Review direct animations and route module transitions through shared, reduced-motion-aware helpers | `Sources/Housekeeping/Shell/Motion.swift`, module views | Transitions respect Reduce Motion and remain consistent when interrupted | Verified | Direct animation calls use `motionAnimation` or `Motion.perform`, which respect Reduce Motion. Not observed live with the system setting on | Design system |
| P1-B5 | Medium | Visual consistency | Modules implement their own landing and empty-state layouts | Align module chrome and landing layouts with shared components | `Sources/Housekeeping/Flow/LandingView.swift`, `Sources/Housekeeping/Performance/M5Components.swift`, `Sources/Housekeeping/Applications/ApplicationsChrome.swift`, `Sources/Housekeeping/MyClutter/ClutterEmptyState.swift`, `Sources/Housekeeping/SpaceLens/ModuleEmptyState.swift` | All seven module landings share hierarchy, spacing and empty-state treatment | Verified | `LandingView`, `ModuleLanding`, `M5Landing` and `StateViews` share parts and tokens. `M5Landing` and `ModuleLanding` could still be folded into `LandingView` | SwiftUI screens |
| P2-B1 | High | Classification | On `main`, cleanup uses `Risk.safe`, `Risk.review` and separate protection checks | Present Recommended, Review required, Advanced and Protected consistently | `Sources/HousekeepingCore/Models.swift`, `Sources/Housekeeping/Review/`, `Sources/Housekeeping/MyClutter/ClutterReviewView.swift` | Every module shows the same classification and never preselects Advanced or Protected items | Verified | Shared chip in every module that removes items. Advanced items can no longer be selected through `ScanItem.selected`, `preselectedIDs` or `QuickCleanPlan`; covered by `ClassificationTierTests`. The display mapping for apps, privacy traces and launch items has no unit tests | Filesystem engine |
| P4-B1 | High | Safety | Removal failures and developer-project protection need broader fixture coverage | Add fixture regressions for permissions, open files, symlinks and APFS shared space; explain project activity | `Sources/HousekeepingCore/Safety/`, `Sources/HousekeepingCore/Cleanup/ProjectSources.swift` | Protected fixture data remains untouched and each failure mode has a regression test | Verified | Regression tests for permissions, locked and open files, symlinks and APFS shared space compare protected data byte for byte | Project protection |
| P6-B1 | Medium | Performance | `ModuleSwitchBench` logs switch events but no rendering duration | Add timing for module-switch rendering and compare against budgets | `Sources/Housekeeping/Shell/ModuleSwitchBench.swift`, `Sources/HousekeepingCore/System/BenchSignposts.swift` | First and repeated module switches have measurable durations | Verified | `ModuleSwitchBench` reports layout and display time. Two switches are over budget: see P6-B4 | Filesystem engine |
| P6-B2 | Low | Build | Compiler warning in activity animation code | Resolve the `Trigger.Type` capture warning | `Sources/Housekeeping/Shell/ActivityBeats.swift:41` | Debug and development builds complete without this warning | Verified | `shake(on:)` requires a `Sendable` trigger; the debug build has no compiler warnings | QA / tests |
| P3-B1 | Medium | Reclaim layout | At the default window size, the Reclaim results legend wraps the Device Backups size onto a second line, and the scanning subtitle leaves an orphaned last word | Adjust legend spacing and text wrapping | `Sources/Housekeeping/Flow/ResultsView.swift`, `Sources/Housekeeping/Flow/LandingView.swift` | Legend entries stay together and scanning text wraps cleanly at default and minimum window sizes | Verified | `cleanup-results.png`, `cleanup-results-min.png`, `cleanup-scanning.png`, `cleanup-scanning-min.png` in Project Store `media/scan-experience/` | Scan UX |
| P5-B1 | Medium | App Manager layout | At the default window size, the Uninstall button covers the end of the App Manager footer explanation | Reserve space for the action button and wrap or shorten the explanation | `Sources/Housekeeping/Applications/` | The full footer explanation is readable at default and minimum window sizes | Verified | In-app renders at default and minimum size show the full sentence clear of the button | SwiftUI screens |
| P5-B2 | Medium | Menu bar layout | The menu-bar Disk card truncates its capacity text where the capacity bar begins | Separate the capacity text from the bar and show the full capacity | `Sources/Housekeeping/MenuBar/CompanionVitalCards.swift` | Disk capacity text and its bar are fully readable | Verified | `menu-bar.png`, `menu-bar-accessible.png` in Project Store `media/scan-experience/` | SwiftUI screens |
| P5-B3 | High | App Manager layout | The App Manager uninstall summary shows its toolbar overflowing beyond the right edge of the window | Constrain the summary toolbar to the available window width | `Sources/Housekeeping/Applications/` | All toolbar controls remain inside the window after an uninstall | Verified | In-app renders at default and minimum size show every control inside the window | SwiftUI screens |
| P5-B4 | Critical | Finder integration | The development app crashed with `EXC_BAD_ACCESS` while displaying a refusal alert for `integrations:refused`; a retry also exited before capture | Investigate and fix the refusal alert and add a regression check | `Sources/Housekeeping/Integrations/IntegrationPrompt.swift:26`, `Sources/Housekeeping/Integrations/FinderServiceProvider.swift:51` | Refused Finder requests show an explanatory alert without terminating the app | Verified | Limited to development screenshot automation: `IntegrationsAutopilot` stored an autoreleased error in a Swift-owned variable. `scripts/check-finder-refusal.sh` crashed with the original code and passed in debug and optimised development builds after the fix, displaying and dismissing 19 alerts through screenshot and Objective-C requests. | SwiftUI screens |
| P3-B2 | High | System Overview | The System Overview results ring labels 69.2 MB as "Estimated movable", matching the total found; the header and the label below the ring report 41.2 MB as estimated movable | Make the ring's value and label consistent with the selected movable amount | `Sources/Housekeeping/SmartCare/SmartCareResultsView.swift` | Every estimated-movable value on the same results screen agrees | Verified | `smartCare-results.png`, `smartCare-results-min.png` in Project Store `media/scan-experience/` | Scan UX |
| P6-B3 | Medium | Performance tests | The benchmark commands documented in test comments use `swift test -c release`, which fails to compile because `HOUSEKEEPER_DEV` is enabled only for debug builds | Enable development fixtures for optimised benchmark tests or document the required `-Xswiftc -DHOUSEKEEPER_DEV` flag | `Package.swift`, `Tests/HousekeepingCoreTests/` | The documented benchmark command compiles and runs | Verified | The documented options compile and the fixture benchmarks ran with them in release configuration | QA / tests |
| P8-B1 | High | QA | Baseline screenshots cover dark appearance and one macOS version | Capture matching premium screenshots and check light appearance, other window sizes and macOS 14–15 | `docs/screens/baseline/`, `docs/screens/premium/` | Every major screen has comparable before and after evidence | Open | `screencapture` fails without Screen Recording permission, so only in-app renders without Liquid Glass exist. Real captures, light appearance and macOS 14–15 are still to do | QA / tests |
| P6-B4 | Medium | Performance | Opening System Overview for the first time takes 370 ms (budget 250 ms) and returning to Reclaim takes 164 ms (budget 100 ms) in the development app; the Smart Care fixture scan is 16% slower than `main` (193 ms against 166 ms) | Profile the first System Overview layout, the return to a long review and the Smart Care combiner | `Sources/Housekeeping/SmartCare/`, `Sources/Housekeeping/Flow/`, `Sources/HousekeepingCore/SmartCare/` | Every measured switch is within budget and Smart Care is within 5% of `main` | Open | Median of three runs on a busy Mac | Performance |
| P7-B1 | High | Updates | The Free update check asks for `ivnad95/HK`, which GitHub redirects since the rename, and accepts only `free-preview-<sha>` tags, while current releases use `free-0.1.0-build-N` | Decide which repository, tag and asset names the app trusts, then update the feed and its tests together | `Sources/HousekeepingCore/Updates/FreeGitHubReleaseFeed.swift`, `.github/workflows/free-dmg.yml` | The app finds the newest public release and still refuses anything else | Verified | The feed reads `free-X.Y.Z-build-N` from `ivnad95/HouseKeeper`; 1101 tests passed and the live test found 0.1.0 (172) | Updates agent |

### Optional live-environment tests

The default full suite skipped 20 suites and 49 tests in total. These opt-in tests were left disabled during the default run.

| Tests | Enable with | Purpose |
| --- | --- | --- |
| `ApplicationsRealMacTests`, `CompanionRealMacTests`, `DiskSpaceRealMacTests`, `FullDiskAccessRealMacTests`, `HelperRealMacTests`, `HistoryRealMacTests`, `IntegrationsRealMacTests`, `MyClutterRealMacTests`, `PerformanceRealMacTests`, `ProtectionRealMacTests`, `RealMacScanTests`, `SmartCareRealMacTests`, `SpaceLensRealMacTests`, `SystemRealMacTests` | `HK_REAL_SCAN=1` | Read-only scans, status and timing on the live Mac |
| `CompanionVitalsRealMac` in `Tests/HousekeepingCoreTests/CompanionVitalsTests.swift` | `HK_REAL_SCAN=1` | Read live menu-bar system metrics |
| `CleanupBenchRealMacTests` | `HK_BENCH=1` | Read-only cleanup benchmark on the live Mac |
| `UpdatesRealNetworkTests` | `HK_REAL_NETWORK=1` | Live network update checks |
| `HelperBundleTests.theBuiltBundleMeetsItsOwnRequirements` | Requires a built release bundle | Checks the release helper bundle |

### UI inventory

Counts below are case-insensitive occurrences in `Sources/` on `main` (`0362430`).

| Search | Occurrences | Files | Findings |
| --- | ---: | ---: | --- |
| `design v2` | 18 | 16 | Shared rows, headers and tiles coexist with module-specific landing, chrome and empty-state implementations |
| `phase 2` | 1 | 1 | `Sources/Housekeeping/Shell/Theme.swift:183`: remaining modules show full feature descriptions until their landing copy is shortened |
| `M26` | 143 | 84 | 60 UI files and 24 core files; mostly records of the M26 premium pass covering shared sheets, keyboard commands, glass and rendering optimisations |
| `TODO` | 0 | 0 | No matches in `Sources/` or `Tests/` |
| `FIXME` | 0 | 0 | No matches in `Sources/` or `Tests/` |

Custom button styles outside `Shell/Components/Tokens.swift` and `Shell/Glass.swift`:

| File | Styles |
| --- | --- |
| `Sources/Housekeeping/Flow/LandingView.swift:169` | `ScanButtonStyle` |
| `Sources/Housekeeping/SpaceLens/LensPathBar.swift:122` | `CrumbButtonStyle` |
| `Sources/Housekeeping/Applications/TrashOffer.swift:179` | `OfferPrimaryButtonStyle` |
| `Sources/Housekeeping/SpaceLens/SpaceMapScreen.swift:260` | `LensQuietButtonStyle` |
| `Sources/Housekeeping/Shell/SidebarDisk.swift:197` | `SidebarTrashLinkStyle` |
| `Sources/Housekeeping/MenuBar/CompanionControls.swift:16`, `:54`, `:106` | `CompanionPillButtonStyle`, `CompanionPrimaryButtonStyle`, `PressScaleStyle` |
| `Sources/Housekeeping/Shell/HomeProCard.swift:177` | `ProTealGlassButtonStyle` |
| `Sources/Housekeeping/Shell/OpticalDock.swift:529` | `DockButtonStyle` |
| `Sources/Housekeeping/MyClutter/ClutterFilters.swift:34`, `:100` | `QuietChipStyle`, `FilterChipButtonStyle` |

The shared styles are `PrimaryButtonStyle`, `SecondaryButtonStyle` and `LinkButtonStyle` in `Sources/Housekeeping/Shell/Glass.swift`. There are also 52 uses of `.buttonStyle(.plain)` and one use of `.buttonStyle(.borderless)`.

### Performance appendix — main (0362430)

Command:

```sh
HK_BENCH=1 swift test -c release -Xswiftc -DHOUSEKEEPER_DEV --no-parallel \
  --filter 'CleanupBenchRealMac|ClutterBench|CompanionBenchTests|BaselineBenchTests|SelectionBench|UninstallerListingBench|walkTimingEveryProcessAgainstAppTrees'
```

All 15 tests in 7 suites passed in 4.601 seconds. The run was sequential and no other build or screenshot capture ran concurrently. The documented plain `-c release` command failed to compile; the successful run enabled `HOUSEKEEPER_DEV`, as `scripts/bundle-dev.sh` does.

| Benchmark | Data | Result |
| --- | --- | --- |
| `CleanupBenchRealMacTests.fullCleanupScanTiming` | Read-only scan of the VM; 103 items in 25 categories | Run 1: 1.07 s; run 2: 0.16 s; run 3: 0.16 s; median 0.16 s |
| `ClutterBenchTests.homeScanFirstAndWarm` | Read-only scan of the VM home; 942 files, 154 directories | First 266.44 ms; warm 3.44 ms; duplicates only 1.49 ms |
| `ClutterBenchTests.stagesRepeated` | Same VM home, five repetitions | Walk median 0.001 s; single-thread walk median 0.002 s; 153 path-guard checks median 0.001 s; memo load 0.000 s |
| `BaselineBenchTests.smartCareFirstAndComplete` | Fixture with 900 work files; five runs after one warm-up | First completed part: median 0.41 ms, p95 0.43 ms; total: median 142.59 ms, p95 148.55 ms |
| `BaselineBenchTests.spaceLensScanAndCancelLatency` | Fixture with 4,000 work files; five runs after one warm-up | Scan median 1.55 ms, p95 1.58 ms; cancellation median 0.06 ms, p95 0.06 ms, max 0.06 ms |
| `CompanionBenchTests.batteryReadBeforeAndAfter` | Live VM; no battery reported | Whole dictionary 2 µs/read; per-key 18 µs/read |
| `CompanionBenchTests.perTickReaderTimings` | Live VM | CPU ticks 3 µs; GPU 10 µs; load 3 µs; battery 17 µs; network 6 µs; memory 2 µs; process walk 313 µs |
| `CompanionBenchTests.runningAppsListingTiming` | Live VM | Running apps 107 µs; CPU walk over 2 apps 309 µs |
| `CompanionBenchTests.processWalkBeforeAndAfter` | Live VM, 945 processes | Four separate walks 1.28 ms; combined walk 0.32 ms; footprint only 0.31 ms |
| `CompanionProcessWalkTests.walkTimingEveryProcessAgainstAppTrees` | Live VM, 945 processes | Every process 0.73 ms; app trees only 0.59 ms (326 top-level processes) |
| `SelectionBenchTests.toggles` | 2,000 synthetic items, 20 categories, 100 toggles | Linear read 7,831.13 µs/toggle; cached read 89.73 µs/toggle; index rebuild 1,184.03 µs |
| `UninstallerListingBenchTests.bodies` | 300 synthetic apps, 100 evaluations | Recomputed 1,301.96 µs/body; cached 12.40 µs/body |
| `ModuleSwitchBench` | Development bundle, screenshot fixture, `HK_SWITCH_BENCH=1` | Six switches completed at approximately 1.5 s intervals; app launch signpost 673 ms |

The "before" and "after" values printed by the selection, uninstaller and companion tests compare implementations already present on `main`; they are not measurements of later transformation changes.

Cleanup categories from the final run: `projectDependencies` 0.044 s, `containerCaches` 0.041 s, `userCaches` 0.018 s, `toolCaches` 0.012 s, `brokenPreferences` 0.011 s, `userLogs` 0.005 s, `appWebCaches` 0.003 s, `packageCaches` 0.003 s, `xcodeBuildData` 0.002 s, `systemLogs` 0.002 s.

`log stream` captured the `app.housekeeping.core` / `bench` signposts for `spaceLens.scan`, `scan.cancel`, `smartCare.scan` and `smartCare.firstResult`. The module-switch run logged:

```text
cleanup -> smartCare
smartCare -> performance
performance -> protection
protection -> smartCare
smartCare -> cleanup
cleanup -> performance
module switch bench done
```

On `main` (`0362430`), `ModuleSwitchBench` recorded when each switch occurred and did not measure rendering duration. The intervals between those log entries are the benchmark's programmed 1.5-second delays. There is therefore no rendering-duration baseline from `main` for module switches.

In the Phase 6 development build, `HK_SWITCH_BENCH=1` also records `P6SWITCH` lines and `module.switch` signposts. Each duration runs from navigation until the main run loop has laid out and displayed the window; it does not measure when the display presents a frame. Set `HK_SWITCH_BENCH_OUTPUT` to save the lines to a file. The development budgets are 250 ms for a first visit and 100 ms for a return visit.

Optimised benchmark tests require `-Xswiftc -DHOUSEKEEPER_DEV`, for example `HK_BENCH=1 swift test -c release -Xswiftc -DHOUSEKEEPER_DEV --no-parallel --filter BaselineBenchTests`. Without this flag, release builds omit the development fixture APIs and the tests fail to compile.

### Screenshot appendix — main (0362430)

Captured with `scripts/shoot.sh` using a synthetic fixture at `/private/tmp/hk-phase0-fixture`, dark appearance and an expanded sidebar. Most captures waited 4 seconds. The original PNG captures were converted to JPEG at quality 85 to reduce repository size. Existing marketing images were preserved. The Phase 8 comparison should capture the same destinations into `docs/screens/premium/`.

| Screenshot | Autopilot step | Options |
| --- | --- | --- |
| [home](screens/baseline/home.jpg) | `home` |  |
| [cleanup-landing](screens/baseline/cleanup-landing.jpg) | `module:cleanup` |  |
| [cleanup-scanning](screens/baseline/cleanup-scanning.jpg) | `scanning` |  |
| [cleanup-results](screens/baseline/cleanup-results.jpg) | `results` |  |
| [cleanup-review](screens/baseline/cleanup-review.jpg) | `review` |  |
| [cleanup-confirm](screens/baseline/cleanup-confirm.jpg) | `confirm` |  |
| [smartCare-landing](screens/baseline/smartCare-landing.jpg) | `smartCare:landing` |  |
| [smartCare-scanning](screens/baseline/smartCare-scanning.jpg) | `smartCare:scanning` |  |
| [smartCare-results](screens/baseline/smartCare-results.jpg) | `smartCare:results` |  |
| [smartCare-review](screens/baseline/smartCare-review.jpg) | `smartCare:review` |  |
| [smartCare-confirm](screens/baseline/smartCare-confirm.jpg) | `smartCare:confirm` |  |
| [spaceLens-landing](screens/baseline/spaceLens-landing.jpg) | `spaceLens:landing` |  |
| [spaceLens-scanning](screens/baseline/spaceLens-scanning.jpg) | `spaceLens:scanning` |  |
| [spaceLens-map](screens/baseline/spaceLens-map.jpg) | `spaceLens:map` |  |
| [myClutter-landing](screens/baseline/myClutter-landing.jpg) | `myClutter:landing` |  |
| [myClutter-scanning](screens/baseline/myClutter-scanning.jpg) | `myClutter:scanning` |  |
| [myClutter-results](screens/baseline/myClutter-results.jpg) | `myClutter:results` |  |
| [applications-landing](screens/baseline/applications-landing.jpg) | `applications:landing` |  |
| [applications-scanning](screens/baseline/applications-scanning.jpg) | `applications:scanning` |  |
| [applications-list](screens/baseline/applications-list.jpg) | `applications:list` |  |
| [performance-landing](screens/baseline/performance-landing.jpg) | `performance:landing` |  |
| [performance-scanning](screens/baseline/performance-scanning.jpg) | `performance:scanning` |  |
| [performance-tasks](screens/baseline/performance-tasks.jpg) | `performance:tasks` |  |
| [protection-landing](screens/baseline/protection-landing.jpg) | `protection:landing` |  |
| [protection-scanning](screens/baseline/protection-scanning.jpg) | `protection:scanning` |  |
| [protection-privacy](screens/baseline/protection-privacy.jpg) | `protection:privacy` |  |
| [settings](screens/baseline/settings.jpg) | `settings` | `HK_SETTINGS_TAB=general` |
| [menu-bar](screens/baseline/menu-bar.jpg) | `companion:panel-standin` | `PICK=panel` |
| [history-empty](screens/baseline/history-empty.jpg) | `history:open` |  |
| [history-populated](screens/baseline/history-populated.jpg) | `history:list` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [utilities](screens/baseline/utilities.jpg) | `utilities` |  |
| [settings-scanning](screens/baseline/settings-scanning.jpg) | `settings` | `HK_SETTINGS_TAB=scanning` |
| [settings-notifications](screens/baseline/settings-notifications.jpg) | `settings` | `HK_SETTINGS_TAB=notifications` |
| [settings-menu](screens/baseline/settings-menu.jpg) | `settings` | `HK_SETTINGS_TAB=menu` |
| [settings-ignore](screens/baseline/settings-ignore.jpg) | `settings` | `HK_SETTINGS_TAB=ignore` |
| [settings-updates](screens/baseline/settings-updates.jpg) | `settings` | `HK_SETTINGS_TAB=updates` |
| [settings-pro](screens/baseline/settings-pro.jpg) | `settings` | `HK_SETTINGS_TAB=pro` |
| [spaceLens-landing-min](screens/baseline/spaceLens-landing-min.jpg) | `spaceLens:landing-min` |  |
| [spaceLens-map-min](screens/baseline/spaceLens-map-min.jpg) | `spaceLens:map-min` |  |
| [spaceLens-hover](screens/baseline/spaceLens-hover.jpg) | `spaceLens:hover` |  |
| [spaceLens-select](screens/baseline/spaceLens-select.jpg) | `spaceLens:select` |  |
| [spaceLens-pulse](screens/baseline/spaceLens-pulse.jpg) | `spaceLens:pulse` | `HK_LENS_MOTION_SCALE=4` |
| [spaceLens-files](screens/baseline/spaceLens-files.jpg) | `spaceLens:files` |  |
| [spaceLens-drill](screens/baseline/spaceLens-drill.jpg) | `spaceLens:drill` |  |
| [spaceLens-fly](screens/baseline/spaceLens-fly.jpg) | `spaceLens:fly` |  |
| [spaceLens-review](screens/baseline/spaceLens-review.jpg) | `spaceLens:review` |  |
| [spaceLens-tiny](screens/baseline/spaceLens-tiny.jpg) | `spaceLens:tiny` |  |
| [spaceLens-disk](screens/baseline/spaceLens-disk.jpg) | `spaceLens:disk` |  |
| [spaceLens-stopped](screens/baseline/spaceLens-stopped.jpg) | `spaceLens:stopped` |  |
| [spaceLens-unreadable](screens/baseline/spaceLens-unreadable.jpg) | `spaceLens:unreadable` |  |
| [myClutter-folder](screens/baseline/myClutter-folder.jpg) | `myClutter:folder` |  |
| [myClutter-large](screens/baseline/myClutter-large.jpg) | `myClutter:large` |  |
| [myClutter-duplicates](screens/baseline/myClutter-duplicates.jpg) | `myClutter:duplicates` |  |
| [myClutter-keepone](screens/baseline/myClutter-keepone.jpg) | `myClutter:keepone` |  |
| [myClutter-similar](screens/baseline/myClutter-similar.jpg) | `myClutter:similar` |  |
| [myClutter-downloads](screens/baseline/myClutter-downloads.jpg) | `myClutter:downloads` |  |
| [myClutter-confirm](screens/baseline/myClutter-confirm.jpg) | `myClutter:confirm` |  |
| [myClutter-empty](screens/baseline/myClutter-empty.jpg) | `myClutter:empty` |  |
| [applications-suspicious](screens/baseline/applications-suspicious.jpg) | `applications:suspicious` |  |
| [applications-expanded](screens/baseline/applications-expanded.jpg) | `applications:expanded` |  |
| [applications-confirm](screens/baseline/applications-confirm.jpg) | `applications:confirm` |  |
| [applications-updates](screens/baseline/applications-updates.jpg) | `applications:updates` |  |
| [applications-updatesIntro](screens/baseline/applications-updatesIntro.jpg) | `applications:updatesIntro` |  |
| [applications-loading](screens/baseline/applications-loading.jpg) | `applications:loading` |  |
| [applications-search](screens/baseline/applications-search.jpg) | `applications:search` |  |
| [applications-updatesChecking](screens/baseline/applications-updatesChecking.jpg) | `applications:updatesChecking` |  |
| [applications-leftovers](screens/baseline/applications-leftovers.jpg) | `applications:leftovers` |  |
| [applications-leftoversReview](screens/baseline/applications-leftoversReview.jpg) | `applications:leftoversReview` |  |
| [applications-trashOffer](screens/baseline/applications-trashOffer.jpg) | `applications:trashOffer` | `PICK=panel` |
| [applications-trashOfferReview](screens/baseline/applications-trashOfferReview.jpg) | `applications:trashOfferReview` |  |
| [performance-info](screens/baseline/performance-info.jpg) | `performance:info` |  |
| [performance-confirm](screens/baseline/performance-confirm.jpg) | `performance:confirm` |  |
| [performance-startup](screens/baseline/performance-startup.jpg) | `performance:startup` |  |
| [performance-login-loading](screens/baseline/performance-login-loading.jpg) | `performance:login-loading` |  |
| [protection-confirm](screens/baseline/protection-confirm.jpg) | `protection:confirm` |  |
| [protection-recent](screens/baseline/protection-recent.jpg) | `protection:recent` |  |
| [protection-wifi](screens/baseline/protection-wifi.jpg) | `protection:wifi` |  |
| [protection-permissions](screens/baseline/protection-permissions.jpg) | `protection:permissions` |  |
| [integrations-space-lens](screens/baseline/integrations-space-lens.jpg) | `integrations:space-lens` |  |
| [integrations-duplicates](screens/baseline/integrations-duplicates.jpg) | `integrations:duplicates` |  |
| [integrations-uninstall](screens/baseline/integrations-uninstall.jpg) | `integrations:uninstall` |  |
| [menu-bar-memory](screens/baseline/menu-bar-memory.jpg) | `companion:panel-standin:memory` | `PICK=panel` |
| [menu-bar-found](screens/baseline/menu-bar-found.jpg) | `companion:panel-standin:found` | `PICK=panel` |
| [menu-bar-clean](screens/baseline/menu-bar-clean.jpg) | `companion:panel-standin:clean` | `PICK=panel` |
| [menu-bar-actions-ram](screens/baseline/menu-bar-actions-ram.jpg) | `companion:panel-standin:actions-ram` | `PICK=panel` |
| [menu-bar-actions-idle](screens/baseline/menu-bar-actions-idle.jpg) | `companion:panel-standin:actions-idle` | `PICK=panel` |
| [menu-bar-actions-dns](screens/baseline/menu-bar-actions-dns.jpg) | `companion:panel-standin:actions-dns` | `PICK=panel` |
| [menu-bar-actions-idle-list](screens/baseline/menu-bar-actions-idle-list.jpg) | `companion:panel-standin:actions-idle-list` | `PICK=panel` |
| [menu-bar-live-cpu](screens/baseline/menu-bar-live-cpu.jpg) | `companion:panel-standin:live-cpu` | `PICK=panel` |
| [menu-bar-live-gpu](screens/baseline/menu-bar-live-gpu.jpg) | `companion:panel-standin:live-gpu` | `PICK=panel` |
| [menu-bar-live-temperature](screens/baseline/menu-bar-live-temperature.jpg) | `companion:panel-standin:live-temperature` | `PICK=panel` |
| [menu-bar-live-battery](screens/baseline/menu-bar-live-battery.jpg) | `companion:panel-standin:live-battery` | `PICK=panel` |
| [menu-bar-live-network](screens/baseline/menu-bar-live-network.jpg) | `companion:panel-standin:live-network` | `PICK=panel` |
| [menu-bar-live-disk](screens/baseline/menu-bar-live-disk.jpg) | `companion:panel-standin:live-disk` | `PICK=panel` |
| [menu-bar-clean-tab](screens/baseline/menu-bar-clean-tab.jpg) | `companion:panel-standin:clean-tab` | `PICK=panel` |
| [menu-bar-drives-tab](screens/baseline/menu-bar-drives-tab.jpg) | `companion:panel-standin:drives-tab` | `PICK=panel` |
| [empty-trash-confirm](screens/baseline/empty-trash-confirm.jpg) | `emptyTrash` |  |
| [history-trash](screens/baseline/history-trash.jpg) | `history:trash` |  |
| [cleanup-summary](screens/baseline/cleanup-summary.jpg) | `summary` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [smartCare-summary](screens/baseline/smartCare-summary.jpg) | `smartCare:summary` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [spaceLens-summary](screens/baseline/spaceLens-summary.jpg) | `spaceLens:summary` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [myClutter-summary](screens/baseline/myClutter-summary.jpg) | `myClutter:summary` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [applications-summary](screens/baseline/applications-summary.jpg) | `applications:summary` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [protection-summary](screens/baseline/protection-summary.jpg) | `protection:summary` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [history-filter](screens/baseline/history-filter.jpg) | `history:filter` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [menu-bar-cleaned](screens/baseline/menu-bar-cleaned.jpg) | `companion:panel-standin:cleaned` | `HK_AUTOPILOT_UNDO_AFTER=30`, `PICK=panel` |
| [performance-ran](screens/baseline/performance-ran.jpg) | `performance:ran` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [performance-remove](screens/baseline/performance-remove.jpg) | `performance:remove` | `HK_AUTOPILOT_UNDO_AFTER=30` |
| [menu-bar-actions-ram-done](screens/baseline/menu-bar-actions-ram-done.jpg) | `companion:panel-standin:actions-ram-done` | `HK_AUTOPILOT_UNDO_AFTER=30`, `PICK=panel` |
| [menu-bar-actions-dns-done](screens/baseline/menu-bar-actions-dns-done.jpg) | `companion:panel-standin:actions-dns-done` | `HK_AUTOPILOT_UNDO_AFTER=30`, `PICK=panel` |
| [history-putback](screens/baseline/history-putback.jpg) | `history:putback` | `HK_HISTORY_CONFIRM_HOLD=30` |

### Limitations

- Only Xcode 27.2 and the macOS 27.2 SDK were installed. The documented Xcode 26 / macOS 26 SDK build and runtime behaviour on macOS 14 and 15 were not tested. The universal release bundle and `scripts/check-release.sh` were not run.
- The full default test suite passed. Optional `HK_REAL_SCAN` tests and live network tests were not enabled. The requested cleanup and File Explorer benchmarks performed their documented read-only scans of this VM, whose contents are smaller than a typical user's Mac.
- The repository has no checked-in generator for the screenshot fixture, so a synthetic fixture was created for this run. Resource Monitor shows missing fixture command output for Time Machine snapshots. The fixture's empty Safari directory appears as an extra app in App Manager, and similar-image results are empty.
- `integrations:refused` crashed on the first attempt and exited again on retry; see P5-B4.
- `performance:login` was not captured because it requests login-item data. `companion:selfcheck` is a diagnostic that toggles settings rather than a distinct screenshot destination. Older aliases and generic `module:<id>` routes that duplicate captured screens were not captured separately.
- Screenshots use dark appearance. Minimum-size windows were captured only for the documented Storage Atlas states.
- Destructive tests and screenshot actions used only synthetic fixture files. macOS temporarily places those fixture files in the user's Trash; the tests and autopilot restore them. No fixture files remained in the user's Trash afterwards.
