import AppKit
import HousekeepingCore
import SwiftUI

/// The pointer and the keyboard.
extension Sidebar {
    /// Entering and leaving the magnification.
    private static let lensFade = Animation.spring(response: 0.26, dampingFraction: 0.82)
    private var columnRange: Range<CGFloat> { SidebarLayout.padding..<(SidebarLayout.padding + column.length) }

    /// The keyboard's order, without the disk (it has nothing to open) and an absent Bin.
    private var keyboardTargets: [SidebarTarget] {
        SidebarTarget.column + (SidebarBin(model.diskSpace) == nil ? [] : [.bin]) + [.pin]
    }

    /// A row's resting centre, from the plate's top.
    func centre(of target: SidebarTarget) -> CGFloat? {
        if let index = SidebarTarget.column.firstIndex(of: target) {
            return SidebarLayout.padding + column.restingCentre(index)
        }
        let bottom = plateHeight - SidebarLayout.padding
        let hasBin = SidebarBin(model.diskSpace) != nil
        return switch target {
        case .pin: bottom - 16
        case .bin: hasBin ? bottom - 48 : nil
        case .disk: bottom - (hasBin ? 86 : 54)
        default: nil
        }
    }

    /// The row whose resting place holds this point.
    private func target(at point: CGPoint) -> SidebarTarget? {
        guard point.x >= 0, point.x <= plate.maxX else { return nil }
        if let index = column.index(at: point.y - SidebarLayout.padding) { return SidebarTarget.column[index] }
        return [.disk, .bin, .pin].first { target in
            centre(of: target).map { abs(point.y - $0) <= (target == .disk ? 22 : 16) } ?? false
        }
    }

    func pointerMoved(to point: CGPoint?) {
#if HOUSEKEEPER_DEV
        if SidebarAutopilot.holdsPointer { return }
#endif
        let dragging = NSEvent.pressedMouseButtons != 0
        if !dragging { presenter.send(.interruption(.drag, false)) }
        presenter.send(.pointer(point.map { SidebarLayout.isNear($0, plate: plate, isOpen: isOpen) } ?? false))
        guard !menuOpen, !dragging else { return } // the row a menu belongs to stays lit
        let target = point.flatMap(target(at:))
        if target != hovered { Motion.perform(reduceMotion, Motion.quick) { hovered = target } }
        if let point, target != nil, columnRange.contains(point.y) {
            focusLens(at: point.y - SidebarLayout.padding)
        } else {
            restLens()
        }
    }

    /// Follows the pointer, or sits on the keyboard's row.
    private func focusLens(at position: CGFloat) {
        guard !reduceMotion else { return }
        if lens.strength == 0 {
            withAnimation(Self.lensFade) { lens = SidebarLens(pointer: position, strength: 1) }
        } else {
            withAnimation(Motion.dockFollow) { lens.pointer = position }
        }
    }

    func restLens() {
        if let cursor, let index = SidebarTarget.column.firstIndex(of: cursor) {
            focusLens(at: column.restingCentre(index))
        } else if lens.strength != 0 {
            Motion.perform(reduceMotion, Self.lensFade) { lens.strength = 0 }
        }
    }

    /// After a menu, a drag or a switch back to the app no hover event may come, so ask where the pointer is.
    func syncPointer() {
        guard let window = host.window, window.isVisible, let content = window.contentView else { return }
        let location = window.mouseLocationOutsideOfEventStream
        let point = CGPoint(x: location.x, y: content.bounds.height - location.y - SidebarLayout.top)
        let near = SidebarLayout.isNear(point, plate: plate, isOpen: isOpen)
        let onTop = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
        pointerMoved(to: near && onTop ? point : nil)
    }

    // MARK: Keyboard

    func focusChanged(_ focused: Bool) {
        if focused {
            // Only a key brings the ring: a click or the window's first focus does not open the sidebar.
            if NSApp.currentEvent?.type == .keyDown { moveCursor(to: cursor ?? SidebarTarget(model.currentDestination)) }
        } else {
            cursor = nil
            presenter.send(.focus(false))
            if hovered == nil { restLens() }
        }
    }

    private func moveCursor(to target: SidebarTarget) {
        Motion.perform(reduceMotion, Motion.quick) {
            cursor = target
            hovered = nil
        }
        presenter.send(.focus(true))
        restLens()
        // The rows share one Tab stop, so assistive technology hears which one the arrows reached.
        if NSWorkspace.shared.isVoiceOverEnabled {
            Announce.post([spokenLabel(target), spokenValue(target)].filter { !$0.isEmpty }.joined(separator: ", "))
        }
    }

    func keyPressed(_ press: KeyPress) -> KeyPress.Result {
        let targets = keyboardTargets
        let index = cursor.flatMap(targets.firstIndex(of:))
        switch press.key {
        case .tab where cursor == nil && press.modifiers.isEmpty:
            // A new window gives the sidebar the focus without a ring: the first Tab shows it, the next moves on.
            moveCursor(to: SidebarTarget(model.currentDestination))
            return .handled
        case .upArrow, .downArrow:
            guard let index else {
                moveCursor(to: SidebarTarget(model.currentDestination))
                return .handled
            }
            moveCursor(to: targets[min(max(index + (press.key == .upArrow ? -1 : 1), 0), targets.count - 1)])
            return .handled
        case .return, .space:
            guard let cursor else { return .ignored }
            perform(cursor)
            // The new page must not start under the names. The focus stays here, so an arrow opens it again.
            if cursor.destination != nil { presenter.send(.dismiss) }
            return .handled
        case .escape:
            guard cursor != nil else { return .ignored }
            presenter.send(.dismiss)
            isFocused = false
            if let window = returnFocus.window { window.makeFirstResponder(returnFocus.responder) }
            return .handled
        default:
            return .ignored
        }
    }
}
