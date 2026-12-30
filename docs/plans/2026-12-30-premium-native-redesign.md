# Premium native redesign: plan

Base: `integrate/premium-final` at `b45ebf8` (build 279, 1073 tests passing). Ships as Free 0.2.0, then the
interface work is ported to the private Pro repository.

## Audit findings

| Area | Finding |
| --- | --- |
| Updates | The feed asks `ivnad95/HK` (renamed, answers 301; the fetcher refuses redirects) and accepts only `free-preview-<sha>` prereleases, so it cannot find any `free-X.Y.Z-build-N` release. The version is never compared. |
| Navigation | The sidebar was replaced by a bottom dock. Its magnification was cut from 1.88 to 1.38 and slots became fixed, so neighbours no longer move. `OpticalNavRail` and `SidebarRows` are unused. |
| Edge beam | `WindowWorkEdge` still exists and runs around the window, at constant speed, with no reflection. Nothing follows the edges of the scanning card itself. |
| Background | `AuroraBackdrop` is static after launch. `ribbons` is never called. |
| Appearance | Both scenes force `.dark`; about 240 uses of `Palette.cream` assume a dark window. |
| Power | Ambient effects check occlusion separately, or not at all. Low Power Mode is never read. |
| Website | `update.json`, the download pin and the screenshots describe build 149. |

## Design decisions

- **One navigation surface:** a floating glass sidebar on the leading edge replaces the dock. At rest it is a 68 pt rail.
  In `automatic` it opens over the content after a short dwell, so the page never moves. `expanded` reserves its width.
- **Magnification** is the dock's Gaussian, turned vertical: peak 1.55, neighbours displaced so gaps stay even, rail
  length fixed, targets resolved from resting positions so an icon never slides out from under the pointer.
- **Colour:** `Palette` becomes adaptive (dark values unchanged). Screens keep using the same names.
- **Ambient motion has one switch:** `AmbientActivity` is true only for a visible, active window, without Reduce Motion
  or Low Power Mode. Every looping decorative effect reads it.
- **Honest progress:** the beam shows that real work is running and never implies a percentage. Bars show a fraction only
  when the total is known. Completion plays after the operation reports success.
- **No new dependencies, no private API.** `PathGuard`, `TrashService`, helper and licence code are out of scope.

## Work packages and file ownership

| ID | Package | Owns | Depends on |
| --- | --- | --- | --- |
| F0 | Settings foundation: `NavigationMode`, `AppearancePreference` | `Core/Settings` | none |
| W1 | Update feed and repository links | `Core/Updates`, `Housekeeping/Updates`, `UpdateSettingsSection`, `.github`, repository links in docs | F0 |
| W2 | Sidebar | `Shell/OpticalDock`, `OpticalNavRail`, `Sidebar*`, `RootView`, `AppCommands`, `Core/Shell/DockMath`, `SettingsView`, sidebar part of `AppModel` | F0 |
| W3 | Colour, glass, backgrounds, window beam | `Theme`, `Glass`, `GlassGloss`, `AuroraBackdrop`, `OpticalShaders`, `WindowWorkEdge`, `Motion`, `Components/`, `HousekeepingApp`, `MenuBar`, new `AmbientActivity` | F0 |
| W4 | Scan, results, removal and every module screen | `Flow`, `SmartCare`, `Review`, `History`, `Activity*`, `RadarLayers`, `Home*`, `UtilitiesView`, all module folders | W3 colour names |
| W5 | Visual QA in the real app, performance, accessibility | fixes anywhere | W1–W4 |
| W6 | Free release: version, changelog, notarise, publish, verify the updater | `scripts`, `CHANGELOG` | W5 |
| W7 | Port to Pro, build, notarise, install in `/Applications` | private repository | W6 |
| W8 | Landing page, README, docs, deploy | private repository `landing/`, `README`, `docs` | W6 |

## Acceptance criteria

1. **Updates:** tests cover older, equal and newer versions and builds, a newer build of the same version, drafts, other
   editions, malformed tags, missing assets or digests, later pages, rate limits and offline. An opt-in live test finds
   the newest real release. HTTPS, exact asset URL, SHA-256 digest and redirect checks stay in place.
2. **Sidebar:** all destinations reachable by pointer, keyboard and VoiceOver in the three modes. Crossing the rail
   quickly does not open it. Opening it in `automatic` changes no content frame. The mode survives relaunch.
3. **Colour:** text on every surface is at least 4.5:1 (3:1 for large text) in light and dark, checked by a test.
4. **Backgrounds:** visible slow movement in an active window, distinct per section, still under Reduce Motion, Low
   Power Mode, or when hidden or inactive. Idle CPU of a hidden window under 1 %, of an active one under 5 %.
5. **Beam:** follows the exact rounded path, starts and stops with real work, and is replaced by a static lit edge under
   Reduce Motion.
6. **Removal:** items leave the list only after the move succeeds; failures stay with a reason.
7. **Quality:** full suite passes, no new warnings, release gate passes, screenshots reviewed for every screen in light
   and dark and at the minimum window size.
8. **Release:** tag `free-0.2.0-build-N`, universal, signed, notarised, stapled, accepted by Gatekeeper, found by the
   update check of an older build; website download matches the published checksum.
