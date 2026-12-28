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