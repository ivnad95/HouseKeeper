import Foundation
import Testing
@testable import HousekeepingCore

/// `CleaningTierCatalog`: items in advanced categories are never selected for the user, whichever path builds the selection.
@Suite("Preselection contract")
struct PreselectionContractTests {
    private func item(_ path: String, category: String = CleanupCatalog.userCaches.id, risk: Risk = .safe,
                      canTrash: Bool = true) -> ScanItem {
        let url = URL(fileURLWithPath: path)
        return ScanItem(url: url, allowedRoot: url.deletingLastPathComponent(), allocatedSize: 1_000, logicalSize: 1_000,
                        category: category, risk: risk, isDirectory: true, canTrash: canTrash)
    }

    private func result(_ categories: [CategoryResult]) -> ModuleResult {
        ModuleResult(module: .cleanup, categories: categories, startedAt: Date(), finishedAt: Date())
    }

    /// The same category with removal enabled, as when the helper is installed.
    private func actionable(_ info: CategoryInfo) -> CategoryInfo {
        CategoryInfo(id: info.id, group: info.group, title: info.title, symbol: info.symbol,
                     explanation: info.explanation, actionable: true)
    }

    @Test(arguments: CleaningTierCatalog.advancedCategories.sorted())
    func missingAccessNeverSoftensAnAdvancedCategory(id: String) throws {
        let info = actionable(try #require(CleanupCatalog.all.first { $0.id == id }))
        for permission in [PermissionNeed.fullDiskAccess, .administrator] {
            for category in [id, CleanupCatalog.userCaches.id] {
                let subject = item("/Users/me/x", category: category)
                let listed = CategoryResult(info: info, items: [subject], needsPermission: permission)
                #expect(CleaningTierClassifier.tier(for: subject, category: listed, work: WorkSignals()) == .advanced)
                #expect(listed.cleaningTier(of: subject) == .advanced)
                #expect(CleaningTierClassifier.tier(for: subject, category: listed, work: WorkSignals(),
                                                    block: .needsFullDiskAccess) == .advanced)
                // Protection still wins over both.
                #expect(CleaningTierClassifier.tier(for: item("/Users/me/x", category: category, canTrash: false),
                                                    category: listed, work: WorkSignals()) == .protected)
                #expect(CleaningTierClassifier.tier(for: subject, category: listed, work: WorkSignals(),
                                                    block: .protectedByMacOS) == .protected)
            }
        }
    }

    @Test func advancedItemsCannotBeMarkedSelected() {
        for id in CleaningTierCatalog.advancedCategories.flatMap({ [$0, "cleanup.\($0)"] }) {
            var subject = item("/Users/me/x", category: id)
            #expect(!subject.selected, "\(id)")
            subject.selected = true
            #expect(!subject.selected, "\(id)")
        }
        var ordinary = item("/Users/me/x", risk: .review)
        ordinary.selected = true
        #expect(ordinary.selected)
    }

    @Test func theListingCategoryCountsEvenWhenTheItemNamesAnother() {
        let subject = item("/Users/me/x")
        #expect(subject.selected)
        let listed = result([CategoryResult(info: actionable(CleanupCatalog.packageCaches), items: [subject])])
        #expect(listed.preselectedIDs.isEmpty)
        #expect(QuickCleanPlan(result: listed).isEmpty)
    }

    @Test func aCautiousListingElsewhereVetoesTheSameItem() {
        let path = "/Users/me/Library/Caches/tool"
        let other = item("/Users/me/Library/Caches/other")
        let safe = CategoryResult(info: CleanupCatalog.userCaches, items: [item(path), other])
        let cautious = [
            CategoryResult(info: actionable(CleanupCatalog.packageCaches),
                           items: [item(path, category: CleanupCatalog.packageCaches.id)]),
            CategoryResult(info: CleanupCatalog.userLogs,
                           items: [item(path, category: CleanupCatalog.userLogs.id, risk: .review)]),
            CategoryResult(info: CleanupCatalog.mailAttachments,
                           items: [item(path, category: CleanupCatalog.mailAttachments.id)]),
        ]
        for listing in cautious {
            for categories in [[safe, listing], [listing, safe]] {
                let combined = result(categories)
                #expect(combined.preselectedIDs == [other.id], "\(listing.id)")
                #expect(QuickCleanPlan(result: combined).items.map(\.id) == [other.id], "\(listing.id)")
            }
        }
    }

    /// Moving a folder takes everything in it along, so a cautious item inside keeps the folder unselected.
    @Test func aFolderHoldingACautiousItemIsNotPreselected() {
        let folder = item("/Users/me/Library/Caches/tool")
        let sibling = item("/Users/me/Library/Caches/tool-old")
        let model = item("/Users/me/Library/Caches/tool/models/one", category: CleanupCatalog.aiModels.id)
        let categories = [
            CategoryResult(info: CleanupCatalog.userCaches, items: [folder, sibling]),
            CategoryResult(info: actionable(CleanupCatalog.aiModels), items: [model]),
        ]
        #expect(result(categories).preselectedIDs == [sibling.id])
        #expect(QuickCleanPlan(result: result(categories)).items.map(\.id) == [sibling.id])

        // System Overview lists only the folder; it must remember why it isn't selected.
        let output = SmartCareCombiner.combine([.cleanup: SmartCarePartResult(categories: categories)],
                                               startedAt: Date(), finishedAt: Date())
        #expect(output.nested == 1)
        #expect(output.result.preselectedIDs == [sibling.id])
        let kept = output.result.allItems.first { $0.id == folder.id }
        #expect(kept?.cleaningTier == .advanced)
        #expect(kept?.selected == false)
    }

    @Test func itemsShownAsReviewForMissingAccessAreNotPreselected() {
        let subject = item("/Users/me/Library/Caches/tool")
        let listed = CategoryResult(info: CleanupCatalog.userCaches, items: [subject], needsPermission: .fullDiskAccess)
        #expect(CleaningTierClassifier.tier(for: subject, category: listed, work: WorkSignals()) == .reviewRequired)
        #expect(result([listed]).preselectedIDs.isEmpty)
    }
}
