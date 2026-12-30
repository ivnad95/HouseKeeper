import CoreGraphics
import Testing
@testable import HousekeepingCore

@Suite("Beam track")
struct BeamTrackTests {
    private let rect = CGRect(x: 4, y: 4, width: 1112, height: 712)
    private var track: BeamTrack {
        BeamTrack(path: CGPath(roundedRect: rect, cornerWidth: 16, cornerHeight: 16, transform: nil))!
    }

    @Test func measuresTheOutline() {
        let exact = 2 * (rect.width + rect.height) - 8 * 16 + 2 * .pi * 16
        #expect(abs(track.length - exact) < 0.5)
        #expect(BeamTrack(path: CGMutablePath()) == nil)
        #expect(BeamTrack(path: CGPath(rect: .zero, transform: nil)) == nil)
    }

    @Test func runsClockwiseWhicheverWayThePathWasDrawn() {
        let forward = CGMutablePath(), backward = CGMutablePath()
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 10), CGPoint(x: 20, y: 10), CGPoint(x: 20, y: 0)]
        forward.addLines(between: corners); forward.closeSubpath()
        backward.addLines(between: corners.reversed()); backward.closeSubpath()
        for path in [forward, backward] {
            let steps = BeamTrack(path: path)!.lap(count: 60, surge: 0)
            #expect(abs((steps.last!.angle - steps.first!.angle) + 2 * .pi) < 0.001)
        }
    }

    @Test func staysOnTheOutline() {
        let inner = CGPath(roundedRect: rect.insetBy(dx: 0.2, dy: 0.2), cornerWidth: 15.8, cornerHeight: 15.8, transform: nil)
        let outer = CGPath(roundedRect: rect.insetBy(dx: -0.2, dy: -0.2), cornerWidth: 16.2, cornerHeight: 16.2, transform: nil)
        for step in track.lap(count: 700, surge: 0.3) {
            #expect(!inner.contains(step.point) && outer.contains(step.point))
        }
    }

    @Test func oneLapMeetsTheNextWithoutASeam() {
        let count = 720
        let steps = track.lap(count: count, surge: 0.3)
        #expect(hypot(steps[0].point.x - steps[count].point.x, steps[0].point.y - steps[count].point.y) < 0.01)
        func progress(_ index: Int) -> CGFloat { BeamTrack.progress(CGFloat(index) / CGFloat(count), surge: 0.3) }
        let last = progress(count) - progress(count - 1), first = progress(1) - progress(0)
        #expect(abs(last - first) < 1e-6)
        for index in 1...count {
            #expect(progress(index) > progress(index - 1), "the light never stops or turns back")
            #expect(abs(steps[index].angle - steps[index - 1].angle) < .pi / 2)
        }
    }
}
