import HousekeepingCore
import SwiftUI

/// State machine for one module: landing → scanning → results → review → acting → summary.
@MainActor @Observable
final class ModuleFlow {
    enum Phase: Equatable { case landing, scanning, results, review, acting, summary }
    enum SortKey: String, CaseIterable { case size = "Size", name = "Name", date = "Date" }
    enum SelectionState { case none, some, all }

    let module: ModuleID
    /// Presentation override for a flow that reuses a module's scanner (Space Plan uses Smart Care's).
    var style: ModuleStyle?
    private let scanner: @Sendable (ScanProgress) async -> ModuleResult
    private let trash: TrashService
    private let history: HistoryStore

    var phase: Phase = .landing {
        didSet {
            if phase == .review, oldValue != .review { refreshClassificationPaths() }
        }
    }
    var result: ModuleResult? {
        didSet {
            index = ResultIndex(result)
            categoriesByID = Dictionary((result?.categories ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            summary = SelectionSummary(index: index, selection: selection)
            recomputeHeld()
            refreshClassificationPaths()
            if let result { onResultChange?(result) }
        }
    }
    /// Display-only path checks, computed in the background. Reading a row's classification never touches the disk.
    private(set) var classificationPaths = CleaningPathValidation()
    @ObservationIgnored private var classificationTask: Task<Void, Never>?
    @ObservationIgnored private var classificationNeedsRefresh = false
    @ObservationIgnored private var classificationEpoch = 0
    /// M26 P19: per-result and per-selection caches behind `selectedItems`, `items(in:)`, `state(ofGroup:)` and
    /// friends; rebuilt in the `didSet`s above and below, read by the screens (see ModuleFlowSelection.swift).
    private(set) var index = ResultIndex.empty
    /// Every row asks for its category to show its classification, so the lookup is built once per result.
    private(set) var categoriesByID: [String: CategoryResult] = [:]
    private(set) var summary = SelectionSummary.empty
    /// The selection split by `MoveEligibility`, the rule the confirmation uses, so the headline never promises more
    /// than the sheet. The checks read the disk and `lsof`, so they run in the background; until the first answer
    /// for a selection `isKnown` is false and the screens say "Checking…" instead of a number.
    struct SelectionReadiness: Equatable, Sendable {
        var isKnown = false
        var movableCount = 0
        var movableSize: Int64 = 0
        var heldCount = 0
        var heldSize: Int64 = 0
    }
    private(set) var readiness = SelectionReadiness()
    var selectedMovableSize: Int64 { readiness.movableSize }
    var selectedMovableCount: Int { readiness.movableCount }
    /// Pre-check results for items already looked at, and what the Mac was doing at the last read.
    @ObservationIgnored private var moveChecks = MoveChecks()
    @ObservationIgnored private var signalsTask: Task<Void, Never>?
    @ObservationIgnored private var readinessTask: Task<Void, Never>?
    @ObservationIgnored private var readinessIsStale = false
    @ObservationIgnored private var readinessEpoch = 0
    /// Called whenever there's a new or changed result (a scan finished, or items moved to the Trash were
    /// dropped); not when Done clears it. AppModel uses it for the sidebar's badge.
    var onResultChange: (@MainActor (ModuleResult) -> Void)?
    /// Called only for a current scanner's final result, never for progress, restored data or cancelled work.
    var onScanCompleted: (@MainActor () -> Void)?
    var selection: Set<String> = [] {
        didSet {
            if let selectionConstraint {
                let allowed = selectionConstraint(oldValue, selection)
                if allowed != selection { selection = allowed }
            }
            summary = summary.updated(index: index, from: oldValue, to: selection) // O(changed), M26 P19
            recomputeHeld()
        }
    }
    /// Optional rule applied to every selection change: gets the old and the proposed selection and
    /// returns what's allowed (M3: never select every copy of a duplicate set).
    var selectionConstraint: (@MainActor (_ old: Set<String>, _ proposed: Set<String>) -> Set<String>)?
    /// Optional act-time check, run after confirmation and right before moving. Returns items that
    /// must stay, each with a reason; they're reported in the summary (M3: keep one copy of each set).
    var holdBack: (@MainActor (_ items: [ScanItem]) -> [(item: ScanItem, reason: String)])?
    var currentPath = ""
    var itemsVisited = 0
    var categoryStatuses: [ScanCategoryStatus] = []
    /// The user asked to stop and keep the categories that finished; waiting for the scanner to settle.
    private(set) var stoppingScan = false

    var usesScanExperience: Bool { style == nil && (module == .cleanup || module == .smartCare) }
    var focusedGroupID: String?
    var focusedCategoryID: String?
    var sort: SortKey = .size
    var search = ""
    /// Classification filter in the Reclaim and System Overview review.
    var reviewTier: CleaningTier?
    /// Items awaiting confirmation; non-nil shows the confirmation sheet.
    var pendingTrash: [ScanItem]?
    /// M18: the sheet's read-only pre-check of `pendingTrash`; nil while it runs.
    var pendingCheck: PendingCheck?
    /// M24: where the user is working, read for the confirm sheet (its Move button waits for `pendingCheck`, so
    /// this is set by then); `holdBack` reads it when Move is pressed. Cleared with the sheet.
    private(set) var pendingWork = WorkSignals()
    /// M24b: what processes have open, read with `pendingWork` and used the same way.
    private(set) var pendingOpen = OpenFileSet()
    /// M24: one token per `requestTrash`; the pre-check and the quit task act only on the request they started for
    /// (the same items asked for again after a Cancel is a new request).
    private var pendingToken = UUID()
    private(set) var refreshingConfirmation = false
    /// M18: "Quit and Move" is waiting for apps to close.
    var quittingOwners = false
    /// True when the user chose "Unlock and move" in the confirm sheet: lock flags this account may clear don't
    /// hold the selected items back.
    private(set) var pendingUnlock = false
    /// True when the user chose "Restore access and Move": owner write this account may restore doesn't hold items back.
    private(set) var pendingRestoreAccess = false
    /// True when the user chose "Move Anyway" for items that were in use: active projects and open files no longer
    /// hold them back for this one confirmation. Protected, guarded, locked and owner-held items still do.
    private(set) var pendingForceInUse = false
    var actDone = 0
    var actTotal = 0
    var actCurrent = ""
    var outcome: TrashOutcome?
    /// Selected vs moved vs left behind, and about what emptying the Bin gives back (for the summary screen).
    var receipt: CleanupReceipt?
    var undoOutcome: UndoOutcome?
    /// What each item that stayed behind said when it was asked to move, by path. Shown on its row until the item
    /// moves, disappears from the result, or a new scan starts.
    private(set) var failureReasons: [String: String] = [:]
    /// The total before the last move, for the one roll to what is left when the results come back.
    @ObservationIgnored private var foundBeforeMove: Int64?
    /// The results have been on screen since the last scan, so their entrance doesn't play again.
    @ObservationIgnored var resultsWereShown = false
    /// An Undo is running: the button is disabled and a second click does nothing (M22 D2).
    var undoing = false
    /// What the last move dropped from `result`; Undo lists what came back again, so the badge follows (M22).
    private var trashedItems: [ScanItem] = []

    private var progress: ScanProgress?
    private var scanTask: Task<Void, Never>?

    init(module: ModuleID, trash: TrashService, history: HistoryStore,
         scanner: @escaping @Sendable (ScanProgress) async -> ModuleResult) {
        self.module = module
        self.trash = trash
        self.history = history
        self.scanner = scanner
    }

    // MARK: Classification

    func classification(for item: ScanItem, category: CategoryResult?, openApps: Set<String>? = nil,
                        block: TrashBlock? = nil) -> CleaningTier {
        classificationPaths.tier(for: item, category: category, work: pendingWork, openApps: openApps, block: block)
    }

    func classification(for item: ScanItem) -> CleaningTier {
        classification(for: item, category: categoriesByID[item.category])
    }

    /// Coalesces repeated requests so a scan that publishes partial results can't keep cancelling the checks.
    func refreshClassificationPaths() {
        guard result != nil || pendingTrash != nil else {
            classificationEpoch &+= 1
            classificationTask?.cancel()
            classificationTask = nil
            classificationNeedsRefresh = false
            if classificationPaths != CleaningPathValidation() {
                classificationPaths = CleaningPathValidation()
            }
            return
        }
        guard classificationTask == nil else {
            classificationNeedsRefresh = true
            return
        }
        let epoch = classificationEpoch
        classificationTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.classificationEpoch == epoch else { return }
                self.classificationNeedsRefresh = false
                var items = self.result?.categories.flatMap(\.items) ?? []
                if let pending = self.pendingTrash { items += pending }
                let snapshot = items
                let pathGuard = self.trash.pathGuard
                let checked = await Task.detached(priority: .utility) {
                    CleaningPathValidation(items: snapshot, pathGuard: pathGuard)
                }.value
                guard !Task.isCancelled, self.classificationEpoch == epoch else { return }
                if self.classificationPaths != checked {
                    self.classificationPaths = checked
                }
                if !self.classificationNeedsRefresh {
                    self.classificationTask = nil
                    return
                }
            }
        }
    }

    // MARK: Scanning

    func startScan() {
        progress?.cancel() // a scan still filling in a partial result stops here
        let progress = ScanProgress()
        self.progress = progress
        currentPath = ""
        itemsVisited = 0
        categoryStatuses = []
        stoppingScan = false
        signalsTask?.cancel() // a read for the previous result says nothing about this one
        signalsTask = nil
        forgetMoveChecks()
        moveChecks.reset()
        phase = .scanning
        let scanner = scanner
        scanTask = Task {
            let poller = Task { @MainActor in
                var shownVersion = 0
                var shownCategories = 0
                while !Task.isCancelled {
                    guard self.progress === progress else { return }
                    self.currentPath = progress.currentPath
                    self.itemsVisited = progress.itemsVisited
                    let categoryVersion = progress.categoryStatusVersion
                    if categoryVersion != shownCategories {
                        shownCategories = categoryVersion
                        self.categoryStatuses = progress.categoryStatuses
                    }
                    if !self.stoppingScan, let partial = progress.partial, partial.version != shownVersion {
                        shownVersion = partial.version
                        self.showPartial(partial.result)
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            let result = await scanner(progress)
            poller.cancel()
            guard self.progress === progress else { return }
            self.categoryStatuses = progress.categoryStatuses
            if self.stoppingScan {
                self.stoppingScan = false
                self.progress = nil
                self.scanTask = nil
                self.finishStoppedScan(result)
                return
            }
            guard !result.wasCancelled else {
                if self.usesScanExperience {
                    self.progress = nil
                    self.finishStoppedScan(result)
                }
                return
            }
            if self.result?.isPartial == true, self.phase != .scanning {
                self.fill(from: result)
            } else {
                self.show(result)
            }
            if !result.isPartial { self.onScanCompleted?() }
        }
    }

    /// Stop was confirmed by the user: discard the partial scan and go back to the landing page.
    func stopScan() {
        progress?.cancel()
        progress = nil // a scan ending right now can't show its results after Stop (M22 D25)
        scanTask = nil
        stoppingScan = false
        categoryStatuses = []
        phase = .landing
    }

    /// Stops scanning and keeps only categories that completed. The scanner settles before its result is shown.
    func stopAndKeepResults() {
        guard usesScanExperience, !stoppingScan else { return }
        guard let progress else {
#if HOUSEKEEPER_DEV
            // Screenshot previews have no running scanner.
            if let result { show(result.completedCategoriesOnly) } else { phase = .landing }
#endif
            return
        }
        stoppingScan = true
        progress.cancel()
        categoryStatuses = progress.categoryStatuses
    }

    private func finishStoppedScan(_ scanned: ModuleResult) {
        let completed = scanned.completedCategoriesOnly
        if let current = result, current.isPartial, phase != .scanning {
            let before = index.ids
            let kept = current.stopped(keeping: scanned)
            result = kept
            let ids = index.ids
            selection.formIntersection(ids)
            selection.formUnion(kept.preselectedIDs.subtracting(before).intersection(ids))
            Announce.post("Scan stopped. Completed categories are ready to review.")
        } else {
            show(completed)
        }
    }

    func show(_ result: ModuleResult) {
        self.result = result
        reviewTier = nil
        failureReasons = [:]
        foundBeforeMove = nil
        resultsWereShown = false
        selection = result.preselectedIDs
        focusedGroupID = result.groups.first { group in result.categories(in: group).contains { !$0.items.isEmpty } }?.id
            ?? result.groups.first?.id
        focusedCategoryID = nil
        refreshMoveSignals()
        phase = .results
        Announce.scanned(result)
    }

    /// M18: slow categories still measuring. The first partial opens the results; later ones fill in.
    private func showPartial(_ partial: ModuleResult) {
        switch phase {
        case .scanning: show(partial)
        case .results, .review, .acting, .summary: fill(from: partial)
        case .landing: break
        }
    }

    /// Takes over only the categories that were still measuring; their recommended items join the selection.
    private func fill(from newer: ModuleResult) {
        guard let current = result, current.isPartial else { return }
        let before = index.ids
        let filled = current.filling(from: newer)
        result = filled
        selection.formUnion(filled.preselectedIDs.subtracting(before))
    }

    func startOver() {
        progress?.cancel()
        progress = nil // as in stopScan: an abandoned scan never shows up later
        stoppingScan = false
        categoryStatuses = []
        result = nil
        selection = []
        outcome = nil
        undoOutcome = nil
        failureReasons = [:]
        foundBeforeMove = nil
        phase = .landing
    }

    // MARK: Review navigation

    func review(group: CategoryGroup? = nil) {
        if let group { focusedGroupID = group.id }
        focusedCategoryID = nil
        reviewTier = nil
        phase = .review
    }

    /// Opens the first category containing this classification and shows only matching items.
    func review(tier: CleaningTier) {
        guard let result else { return }
        for category in result.categories {
            if category.items.contains(where: { classification(for: $0, category: category) == tier }) {
                focusedGroupID = category.info.group.id
                focusedCategoryID = category.id
                search = ""
                reviewTier = tier
                phase = .review
                return
            }
        }
    }

    var focusedGroup: CategoryGroup? {
        result?.groups.first { $0.id == focusedGroupID } ?? result?.groups.first
    }

    var focusedCategory: CategoryResult? {
        guard let result, let group = focusedGroup else { return nil }
        let categories = result.categories(in: group)
        return categories.first { $0.id == focusedCategoryID }
            ?? categories.first { !$0.items.isEmpty } ?? categories.first
    }

    /// Items of a category after search and sort.
    func visibleItems(of category: CategoryResult) -> [ScanItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        var filtered = query.isEmpty ? category.items : category.items.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.url.path.localizedCaseInsensitiveContains(query)
                || ($0.ownerName?.localizedCaseInsensitiveContains(query) ?? false)
        }
        if usesScanExperience, let reviewTier {
            // The same classification the rows show, so a filter never lists a row marked as something else.
            filtered = filtered.filter { classification(for: $0, category: category) == reviewTier }
        }
        switch sort {
        case .size: return filtered.sorted { $0.allocatedSize > $1.allocatedSize }
        case .name: return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .date: return filtered.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        }
    }

    /// Removes items from the current result (moved to the Trash, or an ignore rule was added); returns them.
    @discardableResult
    func drop(where predicate: (ScanItem) -> Bool) -> [ScanItem] {
        guard var result else { return [] }
        var dropped: [ScanItem] = []
        for index in result.categories.indices {
            dropped += result.categories[index].items.filter(predicate)
            result.categories[index].items.removeAll(where: predicate)
        }
        selection.subtract(dropped.map(\.id)) // once, not per category: each write rebuilds the summary (M26 P19)
        self.result = result
        return dropped
    }

    /// The total before the last move, once: the results roll from it to what is left.
    func takeFoundBeforeMove() -> Int64? {
        defer { foundBeforeMove = nil }
        return foundBeforeMove
    }

    /// Listed items the last move left where they are.
    var stayedBehindCount: Int {
        failureReasons.isEmpty ? 0 : (result?.allItems.filter { failureReasons[$0.url.path] != nil }.count ?? 0)
    }

    /// Why this item stayed behind at the last move, if it did.
    func failureReason(for item: ScanItem) -> String? {
        failureReasons.isEmpty ? nil : failureReasons[item.url.path]
    }

    // MARK: Acting

    struct PendingCheck {
        /// Items with a known blocker. They are excluded from the confirmed move and reported in the summary.
        var blocked: [(item: ScanItem, block: TrashBlock)]
        /// Apps that are open now and own some of the items (held back unless they quit first).
        var openApps: [(bundleID: String, name: String)]
        /// Bytes that may stay on disk after the Trash is emptied (clones, other hard links).
        var sharedBytes: Int64
        /// M24: items in a project being worked on right now, or (M24b) that a process has open (held back unless
        /// that stops).
        var working: [(item: ScanItem, reason: String)] = []
        /// Everything above as the shared rule reads it.
        var conditions = MoveEligibility.Conditions()
    }

    /// What Move takes, by the rule behind `readiness`; nil while the pre-check runs.
    func pendingEligibility(of items: [ScanItem]) -> MoveEligibility? {
        pendingCheck.map { MoveEligibility(items, conditions: $0.conditions) }
    }

    /// The confirmation just looked: its answer is the newest one for the headline too. A check made for "Unlock and
    /// Move" or "Restore access and Move" ignores those blocks, so it says nothing about moving things as they are.
    private func adopt(_ check: PendingCheck, of items: [ScanItem], asIs: Bool) {
        if asIs {
            moveChecks.adopt(blocks: check.conditions.blocks, of: ScanItemFolding.outermost(items).map(\.id))
        }
        adopt(work: check.conditions.work, open: check.conditions.open)
    }

    /// Asks for a new `readiness`. Coalesced: a burst of selection changes ends in one pass over the latest, and an
    /// item is looked at on disk once per result.
    private func recomputeHeld() {
        guard !selection.isEmpty else {
            stopReadinessPass()
            if readiness != SelectionReadiness(isKnown: true) { readiness = SelectionReadiness(isKnown: true) }
            return
        }
        // The last figures stay up while a changed selection is checked, but "nothing selected" is no answer for one.
        let figuresAreForNothing = readiness.movableCount + readiness.heldCount == 0
        if readiness.isKnown, !moveChecks.signalsRead || figuresAreForNothing { readiness = SelectionReadiness() }
        readinessIsStale = true
        guard moveChecks.signalsRead, readinessTask == nil else { return } // `refreshMoveSignals` comes back here
        let epoch = readinessEpoch
        readinessTask = Task { [weak self] in
            while let self, self.readinessEpoch == epoch, self.readinessIsStale {
                self.readinessIsStale = false
                await self.updateReadiness(epoch: epoch)
            }
            if let self, self.readinessEpoch == epoch { self.readinessTask = nil }
        }
    }

    private func updateReadiness(epoch: Int) async {
        let items = selectedItems
        let trash = trash
        let module = module
        moveChecks.adopt(openApps: CleanupScanSetup.openAppsNow())
        let known = moveChecks
        let (next, looked, blocks) = await runBlocking {
            let folded = ScanItemFolding.outermost(items)
            let unchecked = folded.filter { !known.checked.contains($0.id) }
            var blocks: [String: TrashBlock] = [:]
            for item in unchecked {
                blocks[item.id] = trash.blocker(for: item.url, within: item.allowedRoot, module: module,
                                                checkDescendants: true)
            }
            var now = known
            now.record(blocks: blocks, of: unchecked.map(\.id))
            let split = MoveEligibility(folded, conditions: now.conditions)
            return (SelectionReadiness(isKnown: true, movableCount: split.movable.count, movableSize: split.movableBytes,
                                       heldCount: split.held.count, heldSize: split.heldBytes),
                    unchecked.map(\.id), blocks)
        }
        guard readinessEpoch == epoch else { return }
        moveChecks.record(blocks: blocks, of: looked)
        if readiness != next { readiness = next }
    }

    /// Reads where the user is working and what is open, then recomputes. Read-only; one read at a time.
    /// `recheckingFiles`: the user was in another app, perhaps unlocking a file, so the items are looked at again too.
    func refreshMoveSignals(recheckingFiles: Bool = false) {
        guard result != nil else { return }
        if recheckingFiles {
            stopReadinessPass()
            moveChecks.forgetFiles()
        }
        guard signalsTask == nil else { return }
        let roots = trash.pathGuard.roots
        signalsTask = Task { [weak self] in
            async let work = CleanupScanSetup.workNow(roots: roots)
            async let open = CleanupScanSetup.openFilesNow()
            let (signals, files) = await (work, open)
            guard let self, !Task.isCancelled else { return }
            self.signalsTask = nil
            self.adopt(work: signals, open: files)
        }
    }

    private func adopt(work: WorkSignals, open: OpenFileSet) {
        moveChecks.adopt(work: work, open: open)
        recomputeHeld()
    }

    /// The files changed (a new scan, a move, an Undo): what was learnt about them no longer holds.
    private func forgetMoveChecks() {
        stopReadinessPass()
        moveChecks.forgetFiles()
        if readiness.isKnown { readiness = SelectionReadiness() }
    }

    private func stopReadinessPass() {
        readinessEpoch &+= 1
        readinessTask?.cancel()
        readinessTask = nil
    }

    func requestTrash(_ items: [ScanItem], unlockLocked: Bool = false, restoringAccess: Bool = false,
                      forcingInUse: Bool = false) {
        let actionable = items.filter(\.canTrash)
        guard !actionable.isEmpty else { return }
        pendingTrash = actionable
        pendingUnlock = unlockLocked
        pendingRestoreAccess = restoringAccess
        pendingForceInUse = forcingInUse
        pendingCheck = nil
        pendingWork = WorkSignals()
        pendingOpen = OpenFileSet()
        let token = UUID()
        pendingToken = token
        refreshClassificationPaths()
        refreshingConfirmation = false
        let initialOpenApps = CleanupScanSetup.openAppsNow()
        let trash = trash
        let module = module
        Task {
            async let work = CleanupScanSetup.workNow(roots: trash.pathGuard.roots)
            async let open = CleanupScanSetup.openFilesNow() // M24b
            let blocked = await runBlocking {
                ScanItemFolding.outermost(actionable).compactMap { item in
                    trash.blocker(for: item.url, within: item.allowedRoot, module: module,
                                  unlockingLocked: unlockLocked, restoringAccess: restoringAccess,
                                  checkDescendants: true).map { (item: item, block: $0) }
                }
            }
            let (signals, openFiles) = await (work, open)
            guard self.pendingToken == token else { return } // cancelled or replaced meanwhile
            let openApps = usesScanExperience ? CleanupScanSetup.openAppsNow() : initialOpenApps
            self.pendingWork = signals
            self.pendingOpen = openFiles
            // Owner apps have their own list (and "Quit and Move"), so they're not part of `working`.
            let check = Self.check(actionable, blocked: blocked, openApps: openApps, work: signals, open: openFiles,
                                   forcingInUse: forcingInUse)
            self.pendingCheck = check
            self.adopt(check, of: actionable, asIs: !unlockLocked && !restoringAccess)
        }
    }

    private static func check(_ items: [ScanItem], blocked: [(item: ScanItem, block: TrashBlock)], openApps: Set<String>,
                              work: WorkSignals, open: OpenFileSet, forcingInUse: Bool = false) -> PendingCheck {
        PendingCheck(blocked: blocked, openApps: OpenOwners.apps(of: items, openApps: openApps),
                     sharedBytes: items.reduce(0) { $0 + $1.sharedSize },
                     working: forcingInUse ? [] : InUse.heldBack(items, openApps: [], work: work, open: open),
                     conditions: .init(blocks: Dictionary(blocked.map { ($0.item.id, $0.block) }) { first, _ in first },
                                       openApps: openApps, work: work, open: open, ignoresOpenUse: forcingInUse))
    }

    /// Refreshes the open confirmation without clearing its contents. The move itself checks everything again.
    func refreshConfirmation() async {
        guard usesScanExperience, let actionable = pendingTrash, pendingCheck != nil,
              !quittingOwners, !refreshingConfirmation else { return }
        let token = pendingToken
        refreshingConfirmation = true
        defer {
            if pendingToken == token || pendingTrash == nil { refreshingConfirmation = false }
        }
        let trash = trash
        let module = module
        let unlock = pendingUnlock
        let restore = pendingRestoreAccess
        async let work = CleanupScanSetup.workNow(roots: trash.pathGuard.roots)
        async let open = CleanupScanSetup.openFilesNow()
        let blocked = await runBlocking {
            ScanItemFolding.outermost(actionable).compactMap { item in
                trash.blocker(for: item.url, within: item.allowedRoot, module: module,
                              unlockingLocked: unlock, restoringAccess: restore,
                              checkDescendants: true).map { (item: item, block: $0) }
            }
        }
        let (signals, openFiles) = await (work, open)
        guard pendingToken == token, pendingTrash != nil, pendingCheck != nil, !quittingOwners else { return }
        let openApps = CleanupScanSetup.openAppsNow()
        let previous = Set((pendingCheck?.working ?? []).map(\.item.id))
            .union((pendingCheck?.blocked ?? []).map(\.item.id))
        let previousApps = Set((pendingCheck?.openApps ?? []).map(\.bundleID))
        let next = Self.check(actionable, blocked: blocked, openApps: openApps, work: signals, open: openFiles,
                              forcingInUse: pendingForceInUse)
        pendingWork = signals
        pendingOpen = openFiles
        pendingCheck = next
        adopt(next, of: actionable, asIs: !unlock && !restore)
        let current = Set(next.working.map(\.item.id)).union(next.blocked.map(\.item.id))
        if previous != current || previousApps != Set(next.openApps.map(\.bundleID)) {
            Announce.post("The confirmation changed because open apps, active projects or file access changed.")
        }
    }

    func cancelTrash() {
        pendingTrash = nil
        pendingUnlock = false
        pendingRestoreAccess = false
        pendingForceInUse = false
        pendingCheck = nil
        pendingWork = WorkSignals()
        pendingOpen = OpenFileSet()
        pendingToken = UUID()
    }

    /// M18 "Quit and Move": asks the open owner apps to quit, waits for them, then moves. Whatever is still open then
    /// is held back (`holdBack`) and reported. After the quit, open files are read again so an item that is no longer
    /// in use can move on this same confirmation.
    func quitOwnersThenConfirm() {
        guard let apps = pendingCheck?.openApps, !apps.isEmpty else { return confirmTrash() }
        quittingOwners = true
        let token = pendingToken
        Task {
            _ = await AppQuitter.quit(bundleIDs: apps.map(\.bundleID))
            quittingOwners = false
            guard pendingToken == token else { return } // cancelled (or replaced) while apps quit
            confirmTrash()
        }
    }

    /// The sheet's Move waits for `pendingCheck` (and so for `pendingWork`); the development autopilots call this
    /// straight after `requestTrash`, where a fixture root never matches a real workplace anyway.
    func confirmTrash() {
        guard let confirmed = pendingTrash else { return }
        let preflightBlocked = pendingCheck?.blocked ?? []
        let blockedIDs = Set(preflightBlocked.map(\.item.id))
        pendingTrash = nil
        pendingCheck = nil
        let unlockLocked = pendingUnlock
        pendingUnlock = false
        let restoreAccess = pendingRestoreAccess
        pendingRestoreAccess = false
        let forceInUse = pendingForceInUse
        pendingForceInUse = false
        actDone = 0
        actTotal = confirmed.count
        actCurrent = "Checking what's open…"
        phase = .acting
        // The scan's start is the earliest any size could have been measured, so the reuse window errs towards measuring again.
        let measuredAt = result?.startedAt
        let trash = trash
        let module = module
        let roots = trash.pathGuard.roots
        Task {
            // M24b review: the work and open-file signals are read again now, right before moving, not when the sheet
            // opened (it can sit open for minutes); the act-time read gets a longer timeout than the sheet's.
            async let work = CleanupScanSetup.workNow(roots: roots)
            async let open = CleanupScanSetup.openFilesNow(timeout: CleanupScanSetup.actTimeout)
            let (signals, openFiles) = await (work, open)
            // "Move Anyway" reads the act-time signals as empty, so only owner apps, blocks and hold-back rules hold.
            pendingWork = forceInUse ? WorkSignals() : signals
            pendingOpen = forceInUse ? OpenFileSet() : openFiles
            let held = holdBack?(confirmed) ?? []
            let heldIDs = Set(held.map(\.item.id)).union(blockedIDs)
            // Fold before filtering: a child of a selected but blocked parent must not move separately.
            let items = ScanItemFolding.outermost(confirmed).filter { !heldIDs.contains($0.id) }
            let heldFailures = preflightBlocked.map {
                TrashFailure(path: $0.item.url.path, reason: $0.block.reason, block: $0.block)
            } + held.filter { !blockedIDs.contains($0.item.id) }.map {
                TrashFailure(path: $0.item.url.path, reason: $0.reason)
            }
            actTotal = items.count
            actCurrent = ""
            let requests = items.map {
                TrashRequest(url: $0.url, allowedRoot: $0.allowedRoot, knownBytes: $0.allocatedSize, measuredAt: measuredAt)
            }
            let outcome = await Task.detached {
                trash.moveToTrash(requests, module: module, unlockLocked: unlockLocked, restoreAccess: restoreAccess) { done, total, current in
                    Task { @MainActor in
                        self.actDone = done
                        self.actTotal = total
                        self.actCurrent = current
                    }
                }
            }.value
            history.append(HistoryEntry(module: module, action: "Moved to Trash",
                                        count: outcome.moved.count, bytes: outcome.bytesFreed, batch: outcome.batch))
            if !outcome.moved.isEmpty { FeedbackSound.play(.movedToTrash) }
            let movedPaths = Set(outcome.moved.map(\.original))
            foundBeforeMove = outcome.moved.isEmpty ? nil : result?.totalSize
            forgetMoveChecks()
            trashedItems = drop { Self.isListed($0, in: movedPaths) }
            self.outcome = TrashOutcome(batch: outcome.batch, moved: outcome.moved,
                                        failures: heldFailures + outcome.failures,
                                        persistenceWarning: outcome.persistenceWarning)
            let reasons = Dictionary((heldFailures + outcome.failures).map { ($0.path, $0.reason) }) { first, _ in first }
            for item in confirmed {
                failureReasons[item.url.path] = reasons[item.url.path] ?? PathUtils.location(item.url.path).flatMap { reasons[$0] }
            }
            receipt = CleanupReceipt(selected: confirmed.map(CleanupReceipt.Line.init), outcome: self.outcome ?? outcome)
            undoOutcome = nil
            phase = .summary
            Announce.moved(outcome)
        }
    }

    func undo() {
        guard let outcome, !undoing else { return }
        undoing = true
        let trash = trash
        Task {
            let undo = await Task.detached { trash.undo(batch: outcome.batch) }.value
            history.append(HistoryEntry(module: module, action: "Put back from Trash",
                                        count: undo.restored.count, bytes: undo.restored.reduce(0) { $0 + $1.bytes },
                                        restoredBatch: outcome.batch))
            if !undo.restored.isEmpty { FeedbackSound.play(.putBack) }
            forgetMoveChecks()
            relist(trashedItems.filter { Self.isListed($0, in: Set(undo.restored.map(\.original))) })
            recomputeHeld() // nothing may have come back, and then the result didn't change
            foundBeforeMove = nil
            undoOutcome = undo
            undoing = false
            Announce.putBack(undo)
        }
    }

    /// An item is (or sits inside) one of `paths`, as the ledger records them.
    private static func isListed(_ item: ScanItem, in paths: Set<String>) -> Bool {
        paths.contains(item.url.path) || paths.contains(PathUtils.location(item.url.path) ?? "")
    }

    /// Puts items that came back from the Trash into their categories again.
    private func relist(_ items: [ScanItem]) {
        guard var result, !items.isEmpty else { return }
        for item in items {
            guard let index = result.categories.firstIndex(where: { $0.id == item.category }) else { continue }
            result.categories[index].items.append(item)
        }
        self.result = result
    }

    var ledgerError: String? { trash.ledger.lastError }
}
