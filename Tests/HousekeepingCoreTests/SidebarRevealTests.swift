import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Sidebar reveal")
struct SidebarRevealTests {
    typealias Event = SidebarReveal.Event
    private static let open = SidebarReveal.openDelay
    private static let close = SidebarReveal.closeDelay

    /// Plays events in order, delivering each deadline when it falls due, as the app does. Returns every change of
    /// `isOpen`, so a flicker shows up as extra entries.
    private func play(_ reveal: inout SidebarReveal, _ events: [(TimeInterval, Event)], until end: TimeInterval) -> [Bool] {
        var changes: [Bool] = []
        func send(_ event: Event, _ time: TimeInterval) {
            let before = reveal.isOpen
            reveal.handle(event, at: time)
            if reveal.isOpen != before { changes.append(reveal.isOpen) }
        }
        for (time, event) in events + [(end, .deadline)] {
            while let deadline = reveal.deadline, deadline <= time { send(.deadline, deadline) }
            send(event, time)
        }
        return changes
    }

    private func opened() -> SidebarReveal {
        var reveal = SidebarReveal()
        _ = play(&reveal, [(0, .pointer(true))], until: 1)
        #expect(reveal.isOpen)
        return reveal
    }

    @Test func opensAfterTheDwellAndNotBefore() {
        var reveal = SidebarReveal()
        reveal.handle(.pointer(true), at: 10)
        #expect(reveal.deadline == 10 + Self.open)
        reveal.handle(.deadline, at: 10 + Self.open - 0.01) // early
        #expect(!reveal.isOpen)
        reveal.handle(.deadline, at: 10 + Self.open)
        #expect(reveal.isOpen)
        #expect(reveal.deadline == nil) // nothing pending while it stays open
    }

    @Test func movingWithinTheRailDoesNotRestartTheDwell() {
        var reveal = SidebarReveal()
        reveal.handle(.pointer(true), at: 0)
        reveal.handle(.pointer(true), at: 0.1)
        #expect(reveal.deadline == Self.open)
    }

    @Test func crossingItFastNeverOpensIt() {
        var reveal = SidebarReveal()
        let crossings: [(TimeInterval, Event)] = (0..<6).flatMap { pass in
            [(Double(pass) * 0.2, Event.pointer(true)), (Double(pass) * 0.2 + 0.08, .pointer(false))]
        }
        #expect(play(&reveal, crossings, until: 3) == [])
        #expect(reveal.deadline == nil)
    }

    @Test func closesAfterTheGraceDelay() {
        var reveal = opened()
        #expect(play(&reveal, [(2, .pointer(false))], until: 2 + Self.close - 0.01) == [])
        #expect(play(&reveal, [], until: 2 + Self.close) == [false])
    }

    @Test func cuttingACornerOutsideKeepsItOpen() {
        var reveal = opened()
        #expect(play(&reveal, [(2, .pointer(false)), (2.2, .pointer(true)), (2.5, .pointer(false)), (2.7, .pointer(true))],
                     until: 5) == [])
        #expect(reveal.isOpen)
    }

    @Test func jitterAtTheBoundaryDoesNotFlicker() {
        let jitter: [(TimeInterval, Event)] = (0..<100).map { (2 + Double($0) * 0.02, .pointer($0.isMultiple(of: 2))) }
        var closed = SidebarReveal()
        #expect(play(&closed, jitter, until: 6) == [])
        var open = opened()
        #expect(play(&open, jitter, until: 6) == [false]) // ends outside: closes once
    }

    @Test func keyboardFocusOpensAtOnceAndHoldsItOpen() {
        var reveal = SidebarReveal()
        reveal.handle(.focus(true), at: 0)
        #expect(reveal.isOpen)
        #expect(play(&reveal, [(1, .pointer(true)), (2, .pointer(false))], until: 5) == [])
        #expect(play(&reveal, [(6, .focus(false))], until: 7) == [false])
    }

    @Test func escapeClosesUntilThePointerComesBack() {
        var reveal = opened()
        #expect(play(&reveal, [(2, .dismiss), (2.5, .pointer(true))], until: 4) == [false])
        #expect(play(&reveal, [(5, .pointer(false)), (5.1, .pointer(true))], until: 6) == [true])
    }

    @Test(arguments: [SidebarReveal.Interruption.menu, .drag])
    func menusAndDragsFreezeIt(reason: SidebarReveal.Interruption) {
        var closed = SidebarReveal()
        #expect(play(&closed, [(0, .interruption(reason, true)), (0.1, .pointer(true)), (2, .pointer(false)),
                               (3, .interruption(reason, false))], until: 5) == [])
        var open = opened()
        #expect(play(&open, [(2, .interruption(reason, true)), (2.1, .pointer(false))], until: 5) == [])
        #expect(open.isOpen)
        #expect(play(&open, [(6, .interruption(reason, false))], until: 7) == [false]) // then the usual grace delay
    }

    @Test func aDragThatStartsDuringTheDwellCancelsIt() {
        var reveal = SidebarReveal()
        #expect(play(&reveal, [(0, .pointer(true)), (0.1, .interruption(.drag, true))], until: 2) == [])
    }

    @Test(arguments: [SidebarReveal.Interruption.palette, .sheet, .inactiveWindow])
    func palettesSheetsAndInactiveWindowsCloseIt(reason: SidebarReveal.Interruption) {
        var reveal = opened()
        #expect(play(&reveal, [(2, .interruption(reason, true)), (2.1, .pointer(false)), (2.2, .pointer(true)),
                               (2.3, .focus(true))], until: 4) == [false])
        // Back to normal with the pointer still there: a fresh dwell, not an instant jump.
        reveal.handle(.focus(false), at: 4)
        reveal.handle(.interruption(reason, false), at: 5)
        #expect(!reveal.isOpen)
        #expect(reveal.deadline == 5 + Self.open)
    }

    @Test func overlappingInterruptionsAllHaveToEnd() {
        var reveal = SidebarReveal()
        #expect(play(&reveal, [(0, .interruption(.menu, true)), (0, .interruption(.inactiveWindow, true)),
                               (0.1, .pointer(true)), (1, .interruption(.menu, false))], until: 3) == [])
        #expect(play(&reveal, [(4, .interruption(.inactiveWindow, false))], until: 5) == [true])
    }

    @Test func compactAndDockedNeverOpenAnOverlay() {
        var reveal = SidebarReveal(overlays: false)
        #expect(play(&reveal, [(0, .pointer(true)), (1, .focus(true))], until: 3) == [])
        var open = opened()
        #expect(play(&open, [(2, .overlays(false))], until: 3) == [false])
    }

    @Test(arguments: [SidebarReveal.Event.pointer(true), .focus(true)])
    func unpinningLeavesARailUntilThePointerOrTheFocusComesBack(held: SidebarReveal.Event) {
        var reveal = SidebarReveal(overlays: false)
        #expect(play(&reveal, [(0, held), (1, .overlays(true)), (1.2, held == .pointer(true) ? held : .pointer(false))], until: 5) == [])
        #expect(play(&reveal, [(6, .pointer(false)), (6.1, .pointer(true))], until: 8) == [true])
    }

    @Test func choosingWithTheKeyboardClosesItAndAnArrowOpensItAgain() {
        var reveal = SidebarReveal()
        #expect(play(&reveal, [(0, .focus(true)), (1, .dismiss)], until: 3) == [true, false])
        #expect(play(&reveal, [(4, .focus(true))], until: 5) == [true])
    }
}
