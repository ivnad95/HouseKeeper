# Changelog

Releases are published at <https://github.com/ivnad95/HouseKeeper/releases> under tags of the form `free-X.Y.Z-build-N`.

## 0.2.0

### New

- A glass sidebar on the left replaces the bottom dock. It rests as a narrow rail, opens over the page when the pointer
  rests on it, and magnifies icons near the pointer. Settings offers Automatic, Compact and Always Open. Each
  destination is an engraved line glyph that rides the sliding selection bead; there are no icon tiles.
- The house look: a smoked teal-to-slate gradient with four soft lights drifting across it, the same dark palette in
  every module, each section tinted in its own hue. It is the default appearance; Settings offers Dark and Light.
  The lights stop when the window is hidden or inactive, and with Reduce Motion or Low Power Mode.
- Module landings open on a strata motif: nested contour lines rising to the module's glyph.
- A beam of light follows the edge of the window and of scanning cards while a scan is running.
- The light appearance is a neutral porcelain rather than aqua, with a quiet gradient instead of strong colour.

### Improved

- One scanning page and one landing page for every module. A fraction appears only when the total is known.
- The confirmation sheet shows every category and the reason an item is held back.
- "Estimated movable" now uses the same rule as the confirmation sheet, so the two figures agree.
- Items leave the list only after they have moved to the Bin. Items that stay show the reason on their row.
- Pages fit a 980-point-wide window without cutting off names or actions.
- Glass, text and accent colours keep a contrast of at least 4.5:1 in both appearances.
- "Movable as selected" on the results figures, with a note that Found counts everything the scan measured while the
  movable figure counts only the selection (only recommended items start selected).
- Move Anyway: in the confirmation, items held back only because they are in use can be included after an extra
  warning and a second confirm. Protected, guarded, locked, administrator and last-copy items still stay, and open
  owner apps still ask to quit first.

### Fixed

- The update check finds releases tagged `free-X.Y.Z-build-N`, including a newer build of the same version. It ignores
  drafts, previews, other editions and malformed tags, and explains rate limits and connection problems.
- The Finder service is now called "Show in Storage Atlas", matching the module's name.
