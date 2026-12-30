import AppKit
import HousekeepingCore
import SwiftUI

/// The one switch for decorative motion. True only while the window is visible, not miniaturised, the app is active,
/// Reduce Motion (system or the app's own setting) is off and Low Power Mode is off. Every looping decorative effect
/// reads `\.ambientMotionAllowed`; motion that reports a change the user made uses `reduceMotionEffective` instead.
///
/// `ambientActivity(reduceMotion:)` installs it once per window, in `HousekeepingApp`. Event-driven: no polling.
extension EnvironmentValues {
    @Entry var ambientMotionAllowed = false
}

extension View {
    /// Publishes `\.ambientMotionAllowed` for this window. `reduceMotion` is the app's own setting; the system's is
    /// read here.
    func ambientActivity(reduceMotion: Bool) -> some View {
        modifier(AmbientActivity(appReducesMotion: reduceMotion))
    }
}

private struct AmbientActivity: ViewModifier {
    let appReducesMotion: Bool
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @State private var conditions = AmbientConditions()

    func body(content: Content) -> some View {
        var current = conditions
        current.reduceMotion = appReducesMotion || systemReducesMotion
        return content
            .environment(\.ambientMotionAllowed, current.allowsMotion)
            .background(AmbientWindowReader { if conditions != $0 { conditions = $0 } }.accessibilityHidden(true))
    }
}

/// Follows its window's occlusion and miniaturisation, the app's activation and the power state.
private struct AmbientWindowReader: NSViewRepresentable {
    let onChange: @MainActor (AmbientConditions) -> Void

    func makeNSView(context: Context) -> ReaderView { ReaderView() }

    func updateNSView(_ view: ReaderView, context: Context) { view.onChange = onChange }

    static func dismantleNSView(_ view: ReaderView, coordinator: ()) { view.stop() }

    final class ReaderView: NSView {
        var onChange: (@MainActor (AmbientConditions) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            if let window {
                observe([NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                         NSWindow.didDeminiaturizeNotification], object: window)
                observe([NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification], object: NSApp)
                // Posted on any thread; the main queue brings it back here.
                observe([.NSProcessInfoPowerStateDidChange], object: nil)
            }
            report()
        }

        func stop() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }

        private func observe(_ names: [Notification.Name], object: AnyObject?) {
            for name in names {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                })
            }
        }

        /// Reports on the next turn of the run loop: moving into a window happens inside a SwiftUI update, where
        /// state must not change. The conditions are read then, so a burst of notifications ends on the latest.
        private func report() {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                onChange?(AmbientConditions(
                    windowVisible: window?.occlusionState.contains(.visible) ?? false,
                    windowMiniaturised: window?.isMiniaturized ?? false,
                    applicationActive: NSApp.isActive,
                    lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled))
            }
        }
    }
}
