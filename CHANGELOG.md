# Changelog

Releases are published at <https://github.com/ivnad95/HouseKeeper/releases> under tags of the form `free-X.Y.Z-build-N`.

## 0.2.0

### New

- A glass sidebar on the left replaces the bottom dock. It rests as a narrow rail, opens over the page when the pointer
  rests on it, and magnifies icons near the pointer. Settings offers Automatic, Compact and Always Open.
- Light appearance. Settings offers System, Light and Dark.
- Each section has its own slowly moving backdrop light. It stops when the window is hidden or inactive, and with
  Reduce Motion or Low Power Mode.
- A beam of light follows the edge of the window and of scanning cards while a scan is running.

### Improved

- One scanning page and one landing page for every module. A fraction appears only when the total is known.
- The confirmation sheet shows every category and the reason an item is held back.
- "Estimated movable" now uses the same rule as the confirmation sheet, so the two figures agree.
- Items leave the list only after they have moved to the Bin. Items that stay show the reason on their row.
- Pages fit a 980-point-wide window without cutting off names or actions.
- Glass, text and accent colours keep a contrast of at least 4.5:1 in both appearances.

### Fixed

- The update check finds releases tagged `free-X.Y.Z-build-N`, including a newer build of the same version. It ignores
  drafts, previews, other editions and malformed tags, and explains rate limits and connection problems.
- The Finder service is now called "Show in Storage Atlas", matching the module's name.
