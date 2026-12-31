import Foundation

/// Decides when the automatic sidebar opens over the content and when it closes. Pure: the caller passes the time
/// with each event and sends `.deadline` once `deadline` has passed, so nothing runs while nothing is pending.
public struct SidebarReveal: Equatable, Sendable {
    /// What stops the sidebar from reacting to the pointer.
    public struct Interruption: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// These freeze the sidebar as it is: a context menu keeps its row, and a drag never opens or closes it.
        public static let menu = Interruption(rawValue: 1 << 0)
        public static let drag = Interruption(rawValue: 1 << 1)
        /// These close it at once.
        public static let palette = Interruption(rawValue: 1 << 2)
        public static let sheet = Interruption(rawValue: 1 << 3)
        public static let inactiveWindow = Interruption(rawValue: 1 << 4)

        static let closing: Interruption = [.palette, .sheet, .inactiveWindow]
    }

    public enum Event: Equatable, Sendable {
        /// The pointer is near the sidebar, or not. Repeating the same value changes nothing.
        case pointer(Bool)
        /// Keyboard focus reached or moved within the sidebar, or left it.
        case focus(Bool)
        case interruption(Interruption, Bool)
        /// Whether the sidebar opens as an overlay at all (the automatic behaviour).
        case overlays(Bool)
        /// The user is done with it: Escape, or a destination chosen with the keyboard.
        case dismiss
        /// The time in `deadline` was reached.
        case deadline
    }

    /// Long enough that crossing the rail on the way somewhere else does not open it.
    public static let openDelay: TimeInterval = 0.18
    /// Long enough to cut a corner outside the sidebar and come back.
    public static let closeDelay: TimeInterval = 0.36

    public private(set) var isOpen = false
    /// When to send `.deadline`; nil while nothing is pending.
    public private(set) var deadline: TimeInterval?

    private var overlays: Bool
    private var pointerNear = false
    private var focused = false
    private var interruptions: Interruption = []
    /// Closed on request with the pointer still there: the pointer has to leave before it can open it again.
    private var dismissed = false

    public init(overlays: Bool = true) { self.overlays = overlays }

    public mutating func handle(_ event: Event, at now: TimeInterval) {
        switch event {
        case .pointer(let near):
            guard near != pointerNear else { return }
            pointerNear = near
            if !near { dismissed = false }
            reschedule(now)
        case .focus(let inside):
            focused = inside
            if inside {
                dismissed = false
                if overlays, interruptions.isEmpty {
                    isOpen = true
                    deadline = nil
                    return
                }
            }
            reschedule(now)
        case .interruption(let reason, let active):
            let before = interruptions
            if active { interruptions.formUnion(reason) } else { interruptions.subtract(reason) }
            guard interruptions != before else { return }
            if !interruptions.isDisjoint(with: .closing) { close() } else { reschedule(now) }
        case .overlays(let allowed):
            guard allowed != overlays else { return }
            overlays = allowed
            // It was unpinned under the pointer or the focus: it stays a rail until one of them comes back.
            dismissed = pointerNear
            close()
        case .dismiss:
            dismissed = pointerNear
            close()
        case .deadline:
            guard let deadline, now >= deadline else { return }
            isOpen.toggle()
            self.deadline = nil
        }
    }

    private mutating func close() {
        isOpen = false
        focused = false // opens again only when focus moves, not because it is still there
        deadline = nil
    }

    private mutating func reschedule(_ now: TimeInterval) {
        let wanted = focused || (pointerNear && !dismissed)
        guard overlays, interruptions.isEmpty, wanted != isOpen else {
            deadline = nil
            return
        }
        deadline = now + (wanted ? Self.openDelay : Self.closeDelay)
    }
}
