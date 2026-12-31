import AppKit
import HousekeepingCore
import SwiftUI

/// The app's navigation: one floating glass plate on the leading edge. A rail of icons that magnify under the pointer;
/// open, the same icons with their names. All pointer state lives here, so moving the mouse never touches the screens.
struct Sidebar: View {
    @Environment(AppModel.self) var model
    @Environment(\.reduceMotionEffective) var reduceMotion
    @Environment(\.controlActiveState) private var windowState
    @GlassRendering var rendering
    let behaviour: SidebarBehaviour
    /// The window's height, title bar included.
    let windowHeight: CGFloat
    let isSearchOpen: Bool
    let onOpenSearch: () -> Void

    @State var presenter = SidebarPresenter()
    @State var lens = SidebarLens()
    @State var hovered: SidebarTarget?
    /// The row the keyboard is on; nil until a key brings the focus here.
    @State var cursor: SidebarTarget?
    @FocusState var isFocused: Bool
    @State var menuOpen = false
    @State var keyMonitor: Any?
    @State var returnFocus = WeakResponder()
    /// This sidebar's own window: a second main window has its own sidebar.
    @State var host = WeakResponder()

    var isOpen: Bool {
#if HOUSEKEEPER_DEV
        if SidebarAutopilot.showsOverlay, behaviour == .automatic { return true }
#endif
        return behaviour == .docked || (behaviour == .automatic && presenter.isOpen)
    }

    var highlighted: SidebarTarget? { hovered ?? cursor }
    var plateHeight: CGFloat { SidebarLayout.plateHeight(window: windowHeight) }
    var column: DockColumn { SidebarLayout.column(plateHeight: plateHeight) }

    /// The plate in this view's coordinates, whose origin is the window's leading edge at the plate's top.
    var plate: CGRect {
        CGRect(x: SidebarLayout.margin, y: 0,
               width: isOpen ? SidebarLayout.openWidth : SidebarLayout.railWidth, height: plateHeight)
    }

    var body: some View {
        @Bindable var model = model
        plateView
            .motionAnimation(Motion.screen, value: behaviour) // with the page's inset, in RootView
            .background(HostWindowReader(host: host).accessibilityHidden(true))
            .overlay(alignment: .topLeading) { floatingLabel }
            .padding(.leading, SidebarLayout.margin)
            .padding(.bottom, SidebarLayout.margin)
            .padding(.trailing, isOpen ? Metrics.gap : SidebarLayout.contentGap)
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point): pointerMoved(to: point)
                case .ended: pointerMoved(to: nil)
                }
            }
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled() // the row under the keyboard draws its own ring
            .onKeyPress(keys: [.tab, .upArrow, .downArrow, .return, .space, .escape], action: keyPressed)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sidebar")
            .sheet(isPresented: $model.showingEmptyTrash) { // M24: the Bin button's confirm
                if let trash = model.diskSpace.trash { EmptyTrashSheet(trash: trash) }
            }
            .reportsDiskSpaceVisibility(model.diskSpace, as: "sidebar")
            .modifier(SidebarEvents(sidebar: self, isActive: windowState != .inactive))
    }

    private var plateView: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        let floats = isOpen && behaviour == .automatic
        return VStack(alignment: .leading, spacing: 0) {
            columnView
            Spacer(minLength: 0)
            footer
        }
        .padding(.vertical, SidebarLayout.padding)
        .frame(width: plate.width, height: plateHeight, alignment: .topLeading)
        .clipShape(shape)
        // Over the page, the names must not compete with the text behind the glass.
        .background(shape.fill(Palette.backgroundBottom.opacity(floats ? 0.97 : 0)))
        .glassSurface(cornerRadius: Metrics.cardRadius, elevation: floats ? .floating : .raised)
    }

    private var columnView: some View {
        let selected = SidebarTarget(model.currentDestination)
        let selectedIndex = SidebarTarget.column.firstIndex(of: selected) ?? 0
        return SidebarMagnifier(lens: lens, column: column) { arrangement, lens in
            ZStack(alignment: .topLeading) {
                SidebarHoverLight(lens: lens, accent: highlighted?.accent ?? selected.accent)
                SidebarSelection(index: CGFloat(selectedIndex), arrangement: arrangement, itemSize: column.itemSize,
                                 accent: selected.accent, width: plate.width)
                    .motionAnimation(Motion.spring, value: selectedIndex)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(SidebarTarget.column.enumerated()), id: \.element) { index, target in
                        row(target, scale: arrangement.scales[index],
                            shift: arrangement.centres[index] - column.restingCentre(index), selected: target == selected)
                    }
                }
            }
        }
        .frame(width: plate.width, height: column.length, alignment: .topLeading)
    }

    private func row(_ target: SidebarTarget, scale: CGFloat, shift: CGFloat, selected: Bool) -> some View {
        Button { perform(target) } label: {
            SidebarRow(target: target, title: title(target), badge: badge(target), selected: selected,
                       highlighted: highlighted == target, working: isWorking(target), column: column,
                       scale: scale, shift: shift, width: plate.width, isOpen: isOpen)
        }
        .modifier(SidebarButton(sidebar: self, target: target))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu { contextMenu(target) }
    }
}

/// A reference that never keeps the previous first responder alive.
final class WeakResponder {
    weak var responder: NSResponder?
    weak var window: NSWindow?
}

/// Notes which window the sidebar is in.
private struct HostWindowReader: NSViewRepresentable {
    let host: WeakResponder

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.host = host
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {}

    final class ReaderView: NSView {
        var host: WeakResponder?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            host?.window = window
        }
    }
}
