import HousekeepingCore
import os
import SwiftUI

/// The menu-bar Clean: runs the Cleanup scan in place, shows the safe junk, asks for confirmation inside the
/// window, moves only `safe && selected` items through `TrashService` (module Cleanup, one History batch) and
/// offers Undo. The steps live in Core (`QuickClean`), so nothing can move without the confirmation step.
@MainActor @Observable
final class CompanionCleaner {
    private(set) var clean = QuickClean()
    private(set) var itemsVisited = 0
    private(set) var categoryStatuses: [ScanCategoryStatus] = []
    private(set) var scanWasCancelled = false

    struct HeldItem: Identifiable, Sendable {
        var id: String { item.id }
        let item: ScanItem
        let reason: String
    }
    /// Items the latest confirmation check found in use or blocked; nil while the first check runs.
    private(set) var confirmationHeld: [HeldItem]?
    private(set) var checkingConfirmation = false
    @ObservationIgnored private var confirmationID = UUID()
    @ObservationIgnored private var confirmationTask: Task<Void, Never>?
    /// When the current step started; a stale scan is dropped when the window reopens.
    private(set) var phaseDate = Date()

    @ObservationIgnored private let roots: Roots
    @ObservationIgnored private let trash: TrashService
    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored weak var companion: CompanionModel?
    @ObservationIgnored private var progress: ScanProgress?
    @ObservationIgnored private var scanID = UUID()
    private static let log = Logger(subsystem: "app.housekeeping", category: "companion")

    /// Found junk older than this is scanned again rather than cleaned from a stale list.
    static let staleAfter: TimeInterval = 5 * 60

    init(roots: Roots, trash: TrashService, history: HistoryStore, settingsStore: SettingsStore) {
        self.roots = roots
        self.trash = trash
        self.history = history
        self.settingsStore = settingsStore
    }

    var phase: QuickClean.Phase { clean.phase }

    private func update(_ change: (inout QuickClean) -> Void) {
        change(&clean)
        phaseDate = Date()
    }

    /// The window opened: forget a scan result that's gone stale (Undo results stay).
    func windowOpened() {
        switch clean.phase {
        case .found, .confirming:
            if Date().timeIntervalSince(phaseDate) > Self.staleAfter {
                stopConfirmationChecks()
                update { $0 = QuickClean() }
            }
        default:
            break
        }
    }

    // MARK: Scan (read-only)

    func scan() {
        guard clean.startScan() else { return }
        phaseDate = Date()
        let progress = ScanProgress()
        let id = UUID()
        self.progress = progress
        scanID = id
        itemsVisited = 0
        categoryStatuses = []
        scanWasCancelled = false
        stopConfirmationChecks()
        let roots = roots
        let ignore = settingsStore.settings.ignoreRules
        let cleanupSettings = settingsStore.settings.cleanup
        let helper = trash.helper
        Task {
            // M18: the same options as Cleanup and Smart Care (helper, Full Disk Access, open apps).
            let scanner = CleanupScanner(roots: roots, ignore: ignore,
                                         options: await CleanupScanSetup.options(roots: roots, helper: helper,
                                                                                 settings: cleanupSettings),
                                         skipping: CleanupScanner.reviewOnlySlow)
            let poller = Task { @MainActor in
                var version = -1
                while !Task.isCancelled, self.scanID == id {
                    self.itemsVisited = progress.itemsVisited
                    let next = progress.categoryStatusVersion
                    if next != version {
                        version = next
                        self.categoryStatuses = progress.categoryStatuses
                    }
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }
            let started = Date()
            let result = await scanner.scan(progress: progress, partialAfter: .seconds(3))
            poller.cancel()
            guard scanID == id else { return } // cancelled and replaced
            itemsVisited = progress.itemsVisited
            categoryStatuses = progress.categoryStatuses
            Self.log.notice("menu-bar clean scan: \(result.allItems.count) items in \(Date().timeIntervalSince(started), format: .fixed(precision: 2)) s")
            if result.wasCancelled {
                scanWasCancelled = true
                let kept = result.completedCategoriesOnly
                update { $0.finishCancelledScan(kept) }
                Announce.post("Scan stopped. Only completed categories were kept.")
            } else {
                update { $0.finishScan(result) }
                Announce.post("Scan finished")
            }
        }
    }

    func cancelScan() {
        progress?.cancel()
        scanID = UUID()
        categoryStatuses = []
        scanWasCancelled = true
        update { $0.cancelScan() }
        Announce.post("Scan stopped")
    }

    /// Waits for the scanner to discard interrupted categories, then shows the completed ones.
    func stopAndKeepResults() {
        guard clean.phase == .scanning, let progress else { return }
        progress.cancel()
        categoryStatuses = progress.categoryStatuses
        scanWasCancelled = true
    }

    // MARK: Confirm and act

    func requestClean() {
        update { _ = $0.requestConfirmation() }
        guard case .confirming(let plan) = clean.phase else { return }
        startConfirmationChecks(plan)
    }

    func cancelConfirmation() {
        stopConfirmationChecks()
        update { $0.cancelConfirmation() }
    }

    func recheckConfirmation() {
        guard case .confirming(let plan) = clean.phase else { return }
        startConfirmationChecks(plan)
    }

    private func stopConfirmationChecks() {
        confirmationID = UUID()
        confirmationTask?.cancel()
        confirmationTask = nil
        confirmationHeld = nil
        checkingConfirmation = false
    }

    private func startConfirmationChecks(_ plan: QuickCleanPlan) {
        stopConfirmationChecks()
        let id = confirmationID
        let roots = roots
        let trash = trash
        confirmationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.confirmationID == id else { return }
                self.checkingConfirmation = true
                async let work = CleanupScanSetup.workNow(roots: roots)
                async let open = CleanupScanSetup.openFilesNow()
                let blocked = await runBlocking {
                    plan.items.compactMap { item -> HeldItem? in
                        trash.blocker(for: item.url, within: item.allowedRoot, module: .cleanup,
                                      checkDescendants: true).map { HeldItem(item: item, reason: $0.reason) }
                    }
                }
                let (signals, openFiles) = await (work, open)
                guard !Task.isCancelled, self.confirmationID == id,
                      case .confirming = self.clean.phase else { return }
                var held = blocked
                var seen = Set(blocked.map(\.id))
                for entry in InUse.heldBack(plan.items, openApps: CleanupScanSetup.openAppsNow(),
                                            work: signals, open: openFiles) {
                    if seen.insert(entry.item.id).inserted {
                        held.append(HeldItem(item: entry.item, reason: entry.reason))
                    }
                }
                let previous = self.confirmationHeld.map { Set($0.map(\.id)) }
                self.confirmationHeld = held
                self.checkingConfirmation = false
                if let previous, previous != Set(held.map(\.id)) {
                    Announce.post("The confirmation changed. \(Format.items(held.count)) will stay in place.")
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// The confirmation's "Move to Trash" button. The only way anything moves.
    func confirm() {
        var token: ConfirmedQuickClean?
        update { token = $0.confirm() }
        guard let confirmed = token else { return }
        stopConfirmationChecks()
        let trash = trash
        let history = history
        Self.log.notice("menu-bar clean confirmed: \(confirmed.plan.count) items")
        Task {
            async let work = CleanupScanSetup.workNow(roots: roots) // M24
            async let open = CleanupScanSetup.openFilesNow(timeout: CleanupScanSetup.actTimeout) // M24b
            let (signals, openFiles) = await (work, open)
            let openApps = CleanupScanSetup.openAppsNow()
            let outcome = await runBlocking {
                QuickCleanAction.perform(confirmed, trash: trash, history: history, openApps: openApps, work: signals,
                                         open: openFiles)
            }
            update { $0.finishCleaning(outcome) }
            Announce.moved(outcome)
            if !outcome.moved.isEmpty { FeedbackSound.play(.movedToTrash) }
            let moved = Set(outcome.moved.map(\.original))
            // Keep open Cleanup and Smart Care results in the main window honest: those items are in the Trash now.
            for module in [ModuleID.cleanup, .smartCare] {
                companion?.hostModel?.flow(module)?.drop { moved.contains($0.url.path) }
            }
            await companion?.refresh(remeasureTrash: true)
        }
    }

    func undo() {
        var started: QuickCleanReceipt?
        update { started = $0.startUndo() }
        guard let receipt = started else { return }
        let trash = trash
        let history = history
        Task {
            let outcome = await runBlocking { QuickCleanAction.undo(receipt, trash: trash, history: history) }
            update { $0.finishUndo(outcome) }
            Announce.putBack(outcome)
            if !outcome.restored.isEmpty { FeedbackSound.play(.putBack) }
            await companion?.refresh(remeasureTrash: true)
        }
    }

    func done() {
        stopConfirmationChecks()
        update { $0.reset() }
    }

    var ledgerError: String? { trash.ledger.lastError }
}
