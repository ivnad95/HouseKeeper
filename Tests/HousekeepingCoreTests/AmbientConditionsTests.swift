import Testing
@testable import HousekeepingCore

@Suite("Ambient motion")
struct AmbientConditionsTests {
    private let running = AmbientConditions(windowVisible: true, applicationActive: true)

    @Test("Runs only in a visible window of the active app")
    func runs() {
        #expect(running.allowsMotion)
        #expect(!AmbientConditions().allowsMotion, "nothing moves before the window has reported itself")
    }

    @Test("Each condition stops motion on its own", arguments: 0..<5)
    func stops(index: Int) {
        var conditions = running
        switch index {
        case 0: conditions.windowVisible = false
        case 1: conditions.windowMiniaturised = true
        case 2: conditions.applicationActive = false
        case 3: conditions.reduceMotion = true
        default: conditions.lowPowerMode = true
        }
        #expect(!conditions.allowsMotion)
    }
}
