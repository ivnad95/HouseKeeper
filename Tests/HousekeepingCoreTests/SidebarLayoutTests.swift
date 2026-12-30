import CoreGraphics
import Testing
@testable import HousekeepingCore

@Suite("Sidebar layout")
struct SidebarLayoutTests {
    private let rail = CGRect(x: 10, y: 30, width: 68, height: 580)
    private let open = CGRect(x: 10, y: 30, width: 240, height: 580)

    @Test func behaviourFollowsTheModeAndTheWindow() {
        for width in [980, 1_400] as [CGFloat] {
            #expect(SidebarBehaviour(mode: .automatic, windowWidth: width) == .automatic)
            #expect(SidebarBehaviour(mode: .compact, windowWidth: width) == .compact)
        }
        #expect(SidebarBehaviour(mode: .expanded, windowWidth: 1_120) == .docked)
        #expect(SidebarBehaviour(mode: .expanded, windowWidth: 980) == .automatic) // too narrow: opens on demand
    }

    @Test func contentMakesRoomOnlyForADockedSidebar() {
        #expect(SidebarLayout.contentInset(.automatic) == SidebarLayout.contentInset(.compact))
        #expect(SidebarLayout.contentInset(.automatic) == 84)
        #expect(SidebarLayout.contentInset(.docked) == 256)
    }

    @Test func rowsFillTheHeightWithinTheirRange() {
        #expect(SidebarLayout.pitch(height: 480, count: 12) == 40)
        #expect(SidebarLayout.pitch(height: 900, count: 12) == 48)
        #expect(SidebarLayout.pitch(height: 300, count: 12) == 36)
        #expect(SidebarLayout.iconSize(pitch: 48) == 32)
        #expect(SidebarLayout.iconSize(pitch: 40) == 29)
    }

    /// Nothing scrolls: every row and the footer fit in the smallest window, and the magnified icon stays on the rail.
    @Test(arguments: [640, 720, 1_080] as [CGFloat])
    func everythingFits(windowHeight: CGFloat) {
        let plate = SidebarLayout.plateHeight(window: windowHeight)
        let column = SidebarLayout.column(plateHeight: plate)
        #expect(column.length + SidebarLayout.footerHeight + 2 * SidebarLayout.padding <= plate)
        #expect(column.pitch >= 36)
        #expect(column.itemSize * column.maxScale < SidebarLayout.railWidth - 12)
        let hovered = column.arrangement(pointer: column.restingCentre(5), strength: 1)
        #expect(abs(hovered.scales[5] - DockMath.peakScale) < 0.001) // the gaps leave room for the full peak
    }

    @Test func nearCoversTheWindowEdgeButNotTheWindowButtons() {
        #expect(SidebarLayout.isNear(CGPoint(x: 0, y: 300), plate: rail, isOpen: false))
        #expect(SidebarLayout.isNear(CGPoint(x: 80, y: 300), plate: rail, isOpen: false))
        #expect(!SidebarLayout.isNear(CGPoint(x: 90, y: 300), plate: rail, isOpen: false))
        #expect(!SidebarLayout.isNear(CGPoint(x: 30, y: 14), plate: rail, isOpen: false))
        #expect(!SidebarLayout.isNear(CGPoint(x: -1, y: 300), plate: rail, isOpen: false))
    }

    /// The boundary that opens is well inside the one that closes, and the closed boundary never reaches the content.
    @Test func boundariesHaveHysteresis() {
        let edge = CGPoint(x: 260, y: 300)
        #expect(SidebarLayout.isNear(edge, plate: open, isOpen: true))
        #expect(!SidebarLayout.isNear(edge, plate: rail, isOpen: false))
        #expect(!SidebarLayout.isNear(CGPoint(x: SidebarLayout.contentInset(.automatic), y: 300), plate: rail, isOpen: false))
    }
}
