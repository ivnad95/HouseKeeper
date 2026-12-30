import CoreGraphics
import Testing
@testable import HousekeepingCore

@Suite("Dock magnification")
struct DockMathTests {
    /// The sidebar's column at the smallest and at a comfortable window height.
    static let columns = [DockColumn(count: 12, itemSize: 27, pitch: 38), DockColumn(count: 12, itemSize: 32, pitch: 48)]
    static func pointers(_ column: DockColumn) -> [CGFloat] { Array(stride(from: 0, through: column.length, by: 1.5)) }

    @Test func gaussianPeaksUnderThePointerAndIsSymmetric() {
        #expect(DockMath.magnification(distance: 0, sigma: 50) == DockMath.peakScale)
        let above = DockMath.magnification(distance: -42, sigma: 50)
        #expect(above == DockMath.magnification(distance: 42, sigma: 50))
        #expect(above > 1 && above < DockMath.peakScale)
        #expect(DockMath.magnification(distance: 300, sigma: 50) < 1.001)
        #expect(DockMath.magnification(distance: 0, sigma: 0) == 1)
    }

    @Test(arguments: columns)
    func restLeavesEveryItemInItsSlot(column: DockColumn) {
        let rest = column.arrangement(pointer: 100, strength: 0)
        #expect(rest.scales.allSatisfy { $0 == 1 })
        #expect(rest.centres == (0..<column.count).map(column.restingCentre))
        #expect(rest.gap == column.pitch - column.itemSize)
    }

    @Test(arguments: columns)
    func hoveredItemReachesThePeakAndNeighboursFollow(column: DockColumn) {
        let result = column.arrangement(pointer: column.restingCentre(5), strength: 1)
        #expect(abs(result.scales[5] - 1.55) < 0.001)
        #expect(result.scales[4] > 1.3 && result.scales[6] > 1.3)
        #expect(result.scales[0] < 1.01)
        #expect(result.centres[4] < column.restingCentre(4)) // neighbours move out of the way
        #expect(result.centres[6] > column.restingCentre(6))
    }

    @Test(arguments: columns)
    func gapsStayEvenAndTheLengthIsConstant(column: DockColumn) {
        let margin = (column.pitch - column.itemSize) / 2
        for pointer in Self.pointers(column) {
            for strength in [0.2, 0.6, 1] as [CGFloat] {
                let result = column.arrangement(pointer: pointer, strength: strength)
                let half = result.scales.map { $0 * column.itemSize / 2 }
                #expect(abs(result.centres[0] - half[0] - margin) < 0.001)
                #expect(abs(result.centres[11] + half[11] - (column.length - margin)) < 0.001)
                #expect(result.gap >= DockColumn.minimumGap)
                for index in 1..<column.count {
                    let gap = result.centres[index] - half[index] - result.centres[index - 1] - half[index - 1]
                    #expect(abs(gap - result.gap) < 0.001)
                }
            }
        }
    }

    /// The target comes from the resting slot, so the icon it magnifies must still be under the pointer there.
    @Test(arguments: columns)
    func theItemUnderThePointerStaysUnderIt(column: DockColumn) {
        for index in 0..<column.count {
            let pointer = column.restingCentre(index)
            #expect(column.index(at: pointer) == index)
            let result = column.arrangement(pointer: pointer, strength: 1)
            #expect(abs(result.centres[index] - pointer) < result.scales[index] * column.itemSize / 2)
        }
    }

    /// No jump anywhere along the column, including the ends and the borders between slots.
    @Test(arguments: columns)
    func movesContinuously(column: DockColumn) {
        var previous = column.arrangement(pointer: -20, strength: 1)
        for pointer in stride(from: -19.5 as CGFloat, through: column.length + 20, by: 0.5) {
            let next = column.arrangement(pointer: pointer, strength: 1)
            #expect(zip(previous.centres, next.centres).allSatisfy { abs($0 - $1) < 0.6 })
            previous = next
        }
    }

    @Test func crampedColumnsGrowOnlyAsFarAsTheGapsAllow() {
        let column = DockColumn(count: 5, itemSize: 34, pitch: 38)
        let result = column.arrangement(pointer: 95, strength: 1)
        #expect(abs(result.gap - DockColumn.minimumGap) < 0.001)
        #expect(result.scales[2] > 1 && result.scales[2] < 1.55)
    }

    @Test func springOvershootAndSmallCountsAreSafe() {
        let column = Self.columns[1]
        #expect(column.arrangement(pointer: 80, strength: 1.2) == column.arrangement(pointer: 80, strength: 1))
        #expect(column.arrangement(pointer: 80, strength: -0.1) == column.arrangement(pointer: 80, strength: 0))
        #expect(DockColumn(count: 0, itemSize: 30, pitch: 40).arrangement(pointer: 0, strength: 1).centres.isEmpty)
        #expect(DockColumn(count: 1, itemSize: 30, pitch: 40).arrangement(pointer: 20, strength: 1).centres == [20])
        #expect(column.index(at: -1) == nil)
        #expect(column.index(at: column.length) == nil)
    }

    @Test func indicatorGlidesBetweenItems() {
        let result = Self.columns[1].arrangement(pointer: 120, strength: 1)
        #expect(result.item(at: 3).centre == result.centres[3])
        let between = result.item(at: 3.5)
        #expect(abs(between.centre - (result.centres[3] + result.centres[4]) / 2) < 0.001)
        #expect(result.item(at: 40).centre == result.centres[11])
        #expect(result.item(at: -2).centre == result.centres[0])
    }
}
