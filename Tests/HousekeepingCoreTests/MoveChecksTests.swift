import Testing
@testable import HousekeepingCore

@Suite struct MoveChecksTests {
    @Test func aPassThatStartedEarlierDoesNotUndoTheConfirmation() {
        var checks = MoveChecks()
        checks.adopt(blocks: [:], of: ["a"]) // the confirmation found the block gone
        checks.record(blocks: ["a": .locked, "b": .locked], of: ["a", "b"])
        #expect(checks.conditions.blocks.keys.sorted() == ["b"])
        #expect(checks.checked == ["a", "b"])
    }

    @Test func theConfirmationReplacesAnOlderBlock() {
        var checks = MoveChecks()
        checks.record(blocks: ["a": .locked], of: ["a"])
        checks.adopt(blocks: [:], of: ["a"])
        #expect(checks.conditions.blocks.isEmpty)
    }

    @Test func forgettingTheFilesLooksAtThemAgainAndKeepsTheSignals() {
        var checks = MoveChecks()
        checks.adopt(work: WorkSignals(), open: OpenFileSet())
        checks.record(blocks: ["a": .locked], of: ["a"])
        checks.forgetFiles()
        #expect(checks.checked.isEmpty)
        #expect(checks.conditions.blocks.isEmpty)
        #expect(checks.signalsRead)
    }

    @Test func aNewScanWaitsForNewSignals() {
        var checks = MoveChecks()
        checks.adopt(work: WorkSignals(), open: OpenFileSet())
        checks.adopt(openApps: ["app.example"])
        checks.reset()
        #expect(!checks.signalsRead)
        #expect(checks.conditions.openApps.isEmpty)
    }
}
