import AppKit
import HousekeepingCore
import SwiftUI

/// Runs `SidebarReveal` against the clock: one sleeping task while a dwell or grace delay is pending, nothing otherwise.
@MainActor @Observable
final class SidebarPresenter {
    private(set) var isOpen = false

    @ObservationIgnored private var reveal = SidebarReveal()
    @ObservationIgnored private var pending: (deadline: TimeInterval, task: Task<Void, Never>)?
    @ObservationIgnored private var dragMonitor: Any?
    @ObservationIgnored var reduceMotion = false

    /// Opening keeps a little life; closing is quicker, so the content comes back at once. Both are springs, so a
    /// change of mind halfway continues from where the plate is.
    private static let opening = Animation.spring(response: 0.34, dampingFraction: 0.86)
    private static let closing = Animation.spring(response: 0.26, dampingFraction: 0.95)

    func send(_ event: SidebarReveal.Event) {
        reveal.handle(event, at: ProcessInfo.processInfo.systemUptime)
        if reveal.isOpen != isOpen {
            Motion.perform(reduceMotion, reveal.isOpen ? Self.opening : Self.closing) { isOpen = reveal.isOpen }
        }
        schedule()
    }

    private func schedule() {
        guard pending?.deadline != reveal.deadline else { return }
        pending?.task.cancel()
        pending = reveal.deadline.map { deadline in
            (deadline, Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, deadline - ProcessInfo.processInfo.systemUptime)))
                guard !Task.isCancelled, let self else { return }
                pending = nil
                send(.deadline)
            })
        }
    }

    /// Hover events stop during a drag, so the button's state comes from the drag itself.
    func watchDrags() {
        guard dragMonitor == nil else { return }
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let dragging = event.type == .leftMouseDragged
            MainActor.assumeIsolated { self?.send(.interruption(.drag, dragging)) }
            return event
        }
    }

    func stop() {
        dragMonitor.map(NSEvent.removeMonitor)
        dragMonitor = nil
        pending?.task.cancel()
        pending = nil
    }
}
