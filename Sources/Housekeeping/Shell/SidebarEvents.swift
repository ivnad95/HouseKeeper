import AppKit
import HousekeepingCore
import SwiftUI

/// Everything outside the sidebar that it reacts to: menus, sheets, the palette, the window, drags and key presses.
struct SidebarEvents: ViewModifier {
    let sidebar: Sidebar
    let isActive: Bool

    private static let navigationKeys: [NSEvent.SpecialKey] = [.tab, .backTab, .upArrow, .downArrow, .leftArrow, .rightArrow]

    func body(content: Content) -> some View {
        let presenter = sidebar.presenter
        content
            .onAppear(perform: start)
            .onDisappear(perform: stop)
            .onChange(of: sidebar.reduceMotion) { _, reduced in
                presenter.reduceMotion = reduced
                if reduced { Motion.withoutAnimation { sidebar.lens.strength = 0 } }
            }
            .onChange(of: sidebar.behaviour) { _, behaviour in presenter.send(.overlays(behaviour == .automatic)) }
            .onChange(of: sidebar.isSearchOpen) { _, open in presenter.send(.interruption(.palette, open)) }
            .onChange(of: sidebar.windowHeight) { // the rows moved
                if sidebar.cursor != nil { sidebar.restLens() }
#if HOUSEKEEPER_DEV
                holdAutopilotPointer()
#endif
            }
            .onChange(of: isActive) { _, active in
                presenter.send(.interruption(.inactiveWindow, !active))
                if active { sidebar.syncPointer() } else { sidebar.pointerMoved(to: nil) }
            }
            .onChange(of: sidebar.isFocused) { _, focused in sidebar.focusChanged(focused) }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
                sidebar.menuOpen = true
                presenter.send(.interruption(.menu, true))
            }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
                sidebar.menuOpen = false
                presenter.send(.interruption(.menu, false))
                sidebar.syncPointer()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willBeginSheetNotification)) { note in
                if isOwnWindow(note) { presenter.send(.interruption(.sheet, true)) }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { note in
                guard isOwnWindow(note) else { return }
                presenter.send(.interruption(.sheet, false))
                sidebar.syncPointer()
            }
    }

    private func isOwnWindow(_ note: Notification) -> Bool {
        (note.object as? NSWindow).map { $0 === sidebar.host.window } ?? false
    }

    private func start() {
        let presenter = sidebar.presenter
        presenter.reduceMotion = sidebar.reduceMotion
        presenter.send(.overlays(sidebar.behaviour == .automatic))
        presenter.send(.interruption(.inactiveWindow, !isActive))
        presenter.send(.interruption(.palette, sidebar.isSearchOpen))
        presenter.watchDrags()
        watchKeys()
#if HOUSEKEEPER_DEV
        holdAutopilotPointer()
#endif
    }

#if HOUSEKEEPER_DEV
    private func holdAutopilotPointer() {
        guard let target = SidebarAutopilot.heldTarget else { return }
        sidebar.hovered = target
        if !sidebar.reduceMotion, let index = SidebarTarget.column.firstIndex(of: target) {
            sidebar.lens = SidebarLens(pointer: sidebar.column.restingCentre(index), strength: 1)
        }
    }
#endif

    private func stop() {
        sidebar.presenter.stop()
        sidebar.keyMonitor.map(NSEvent.removeMonitor)
        sidebar.keyMonitor = nil
    }

    /// Notes that the keyboard is in use, and what had the focus when Tab left it, for Escape to return to.
    private func watchKeys() {
        guard sidebar.keyMonitor == nil else { return }
        let model = sidebar.model, returnFocus = sidebar.returnFocus, host = sidebar.host
        sidebar.keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let key = event.specialKey, Self.navigationKeys.contains(key) else { return event }
            MainActor.assumeIsolated {
                if !model.keyboardNavigated { model.keyboardNavigated = true }
                if key == .tab || key == .backTab, let window = event.window, window === host.window {
                    returnFocus.window = window
                    returnFocus.responder = window.firstResponder
                }
            }
            return event
        }
    }
}
