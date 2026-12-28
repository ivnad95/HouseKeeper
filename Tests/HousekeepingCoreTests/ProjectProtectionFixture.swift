import Foundation
@testable import HousekeepingCore

/// A synthetic developer workspace. All files are created inside the test's temporary HK_ROOT fixture.
enum ProjectProtectionFixture {
    static let project = "~/Projects/SampleApp"
    static let derived = "~/Library/Developer/Xcode/DerivedData/SampleApp-abc"
    static let markedDerived = "~/Library/Developer/Xcode/DerivedData/MarkedApp-def"

    static func plant(_ fx: Fixture) throws {
        try text(fx, "\(project)/.git/HEAD", "ref: refs/heads/main\n")
        try text(fx, "\(project)/.git/logs/HEAD", "initial commit\n")
        try text(fx, "\(project)/src/App.swift", "import SwiftUI\n")
        try CleanupProjectTests.node(fx, project)

        // A sibling nested repository is discovered separately; repositories inside artefacts block removal.
        try text(fx, "\(project)/nested/.git/HEAD", "ref: refs/heads/main\n")
        try text(fx, "\(project)/nested/src/index.js", "export const nested = true\n")
        try CleanupProjectTests.node(fx, "\(project)/nested")

        try CleanupProjectTests.node(fx, "~/Projects/GitInside")
        try text(fx, "~/Projects/GitInside/node_modules/local-package/.git/HEAD", "ref: refs/heads/main\n")

        try CleanupProjectTests.node(fx, "~/Projects/WorktreeInside")
        try text(fx, "~/Projects/WorktreeInside/node_modules/local-package/.git", "gitdir: /synthetic/worktree\n")

        try CleanupProjectTests.node(fx, "~/Projects/MarkedModules")
        try text(fx, "~/Projects/MarkedModules/node_modules/custom/DO_NOT_DELETE", "Keep these local changes\n")

        try CleanupProjectTests.node(fx, "~/Projects/MarkedApp")
        try text(fx, "~/Projects/MarkedApp/.housekeeper-keep", "Keep this project\n")

        try fx.dir("\(project)/SampleApp.xcodeproj")
        try derivedData(fx, derived, workspace: "\(project)/SampleApp.xcodeproj")
        try derivedData(fx, markedDerived, workspace: "~/Projects/MarkedApp")
        try derivedData(fx, "~/Library/Developer/Xcode/DerivedData/GitInside-ghi", workspace: "~/Projects/GitInside")
        try text(fx, "~/Library/Developer/Xcode/DerivedData/GitInside-ghi/SourcePackages/checkouts/lib/.git/HEAD",
                 "ref: refs/heads/main\n")

        try CleanupProjectTests.ageTree(fx, "~/Projects", days: 90)
        try CleanupProjectTests.ageTree(fx, "~/Library/Developer/Xcode/DerivedData", days: 90)
    }

    static let protectedPaths = [
        "\(project)/.git/HEAD",
        "\(project)/src/App.swift",
        "\(project)/nested/.git/HEAD",
        "\(project)/nested/src/index.js",
        "~/Projects/GitInside/node_modules",
        "~/Projects/WorktreeInside/node_modules",
        "~/Projects/MarkedModules/node_modules",
        "~/Projects/MarkedApp/node_modules",
        markedDerived,
        "~/Library/Developer/Xcode/DerivedData/GitInside-ghi",
    ]

    static let blockedArtefacts = [
        "~/Projects/GitInside/node_modules",
        "~/Projects/WorktreeInside/node_modules",
        "~/Projects/MarkedModules/node_modules",
        "~/Projects/MarkedApp/node_modules",
        markedDerived,
        "~/Library/Developer/Xcode/DerivedData/GitInside-ghi",
    ]

    @discardableResult
    static func text(_ fx: Fixture, _ path: String, _ value: String) throws -> URL {
        try fx.file(path, contents: Data(value.utf8))
    }

    static func derivedData(_ fx: Fixture, _ path: String, workspace: String) throws {
        _ = try fx.plist("\(path)/info.plist", [
            "WorkspacePath": fx.resolve(workspace).path,
            "LastAccessedDate": Date().addingTimeInterval(-90 * 86_400),
        ])
        try fx.file("\(path)/Build/x.o", bytes: 12_000)
    }

    static func trash(_ fx: Fixture) -> TrashService {
        TrashService(pathGuard: PathGuardTests.makeGuard(fx),
                     ledger: TrashLedger(fileURL: fx.roots.appData.appendingPathComponent("trash-ledger.json")))
    }

    static func request(_ fx: Fixture, _ path: String) -> TrashRequest {
        let url = fx.resolve(path)
        return TrashRequest(url: url, allowedRoot: url.deletingLastPathComponent())
    }
}
