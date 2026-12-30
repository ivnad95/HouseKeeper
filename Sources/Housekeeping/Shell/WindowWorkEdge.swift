import SwiftUI

extension AppModel {
    var windowWorkActive: Bool {
        switch companion?.cleaner.phase {
        case .scanning, .cleaning, .undoing: return true
        default: break
        }
        let uninstall = applications?.uninstaller
        return activity != nil || flows.values.contains(where: { $0.undoing })
            || spaceLens?.undoing == true
            || uninstall?.step == .preparing || uninstall?.step == .quitting || uninstall?.step == .moving || uninstall?.undoing == true
            || applications?.updates.isChecking == true || historyScreen?.workingEntry != nil
            || performance?.runningTask != nil || performance?.busyItem != nil
            || performance?.undoing == true || protection?.isWorking == true
    }
}

/// The light that runs around the window while Housekeeper works. See `EdgeBeamView` for how it is drawn.
struct WindowWorkEdge: View {
    let active: Bool
    let reduced: Bool
    /// True while a screen shows its own scanning light, which this one should not compete with.
    let softened: Bool

    var body: some View {
        EdgeBeam(active: active, cornerRadius: Self.cornerRadius, inset: 2.5, delay: .milliseconds(300),
                 strength: softened ? 0.44 : 1, reduced: reduced, restingRim: true)
    }

    /// AppKit doesn't publish a window's corner radius. These match a window without a toolbar.
    private static var cornerRadius: CGFloat {
        if #available(macOS 26.0, *) { 16 } else { 10 }
    }
}
