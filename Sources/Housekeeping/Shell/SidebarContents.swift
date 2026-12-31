import HousekeepingCore
import SwiftUI

/// The rows' words and actions, the footer and the floating label.
extension Sidebar {
    func title(_ target: SidebarTarget) -> String {
        switch target {
        case .search: "Search"
        case .disk: model.diskSpace.freeText ?? "Checking disk…"
        case .bin: SidebarBin(model.diskSpace)?.text ?? ""
        case .pin: model.settings.navigationMode.pinTitle
        default: target.destination?.title ?? ""
        }
    }

    func badge(_ target: SidebarTarget) -> String? {
        if case .module(let id) = target { model.moduleBadges[id] } else { nil }
    }

    func isWorking(_ target: SidebarTarget) -> Bool {
        if case .module(let id) = target { model.isWorking(id) } else { false }
    }

    func accessibilityValue(_ target: SidebarTarget) -> String {
        [isWorking(target) ? "Working" : nil, badge(target).map { "Last result \($0)" }, target.shortcut?.spoken]
            .compactMap { $0 }.joined(separator: ", ")
    }

    func spokenLabel(_ target: SidebarTarget) -> String {
        guard target == .bin else { return title(target) }
        return model.diskSpace.emptying ? "Finder is emptying the \(TrashWording.name)"
            : SidebarBin(model.diskSpace)?.spokenLabel ?? ""
    }

    func spokenValue(_ target: SidebarTarget) -> String {
        guard target == .bin else { return accessibilityValue(target) }
        return model.diskSpace.emptying ? "" : SidebarBin(model.diskSpace)?.text ?? ""
    }

    func help(_ target: SidebarTarget) -> String {
        guard behaviour != .compact else { return "" } // the floating label says it
        if target == .bin { return SidebarBin(model.diskSpace)?.help ?? "" }
        return title(target) + (target.shortcut.map { " (\($0.symbols))" } ?? "")
    }

    func perform(_ target: SidebarTarget) {
        Haptic.beat()
        switch target {
        case .search: onOpenSearch()
        case .bin: if !model.diskSpace.emptying { SidebarBin(model.diskSpace)?.perform(model) }
        case .pin: model.toggleSidebarPinned()
        case .disk: break
        default:
            guard let destination = target.destination else { return }
            Motion.perform(reduceMotion, Motion.module) { model.navigate(to: destination) }
        }
    }

    @ViewBuilder
    func contextMenu(_ target: SidebarTarget) -> some View {
        if target.destination != nil {
            Button("Open \(title(target))") { perform(target) }
            if case .module(let id) = target {
                Button("Scan \(title(target))") { model.startDockScan(id) }
                    .disabled(!model.canStartScan(id))
            }
            Divider()
        }
        Button("Search Workspaces…") { onOpenSearch() }
        Divider()
        Picker("Sidebar", selection: Binding(get: { model.settings.navigationMode },
                                             set: { model.chooseNavigation($0) })) {
            ForEach(NavigationMode.allCases, id: \.self) { Text($0.title).tag($0) }
        }
    }

    /// The disk, its Bin button and the pin. Their heights add up to `SidebarLayout.footerHeight`.
    var footer: some View {
        let space = model.diskSpace
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Palette.cream.opacity(rendering == .highContrast ? 0.65 : 0.16))
                .frame(height: 1)
                .padding(.horizontal, Metrics.section)
                .padding(.vertical, Metrics.tight)
                .accessibilityHidden(true)
            SidebarLine(height: 44, width: plate.width, isOpen: isOpen) {
                SidebarDiskRing()
                    .overlay(alignment: .bottom) {
                        if !isOpen, let blip = space.blip {
                            DiskChangeBadge(blip: blip, compact: true).offset(y: 9)
                                .transition(reduceMotion ? .opacity : .diskBlip)
                        }
                    }
            } label: {
                SidebarDiskDetails(space: space)
            }
            .help(behaviour == .compact ? "" : space.explanation)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Startup disk")
            .accessibilityValue(space.explanation)
            if let bin = SidebarBin(space) {
                footerButton(.bin, symbol: space.emptying ? "trash" : bin.locked ? "lock.fill" : "trash.fill",
                             ink: bin.locked ? Palette.warning : Palette.secondary) {
                    SidebarBinDetails(bin: bin, emptying: space.emptying)
                }
                .disabled(space.emptying)
                .accessibilityHint(space.emptying ? "" : bin.hint)
            }
            footerButton(.pin, symbol: model.settings.navigationMode == .expanded ? "pin.fill" : "pin",
                         ink: Palette.secondary) {
                Text(title(.pin)).font(TypeScale.label).foregroundStyle(Palette.secondary).lineLimit(1)
            }
        }
    }

    private func footerButton(_ target: SidebarTarget, symbol: String, ink: Color,
                              @ViewBuilder label: () -> some View) -> some View {
        Button { perform(target) } label: {
            SidebarLine(height: 32, width: plate.width, isOpen: isOpen) {
                Image(systemName: symbol)
                    .font(TypeScale.bodyEmphasis)
                    .foregroundStyle(highlighted == target ? Palette.cream : ink)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            } label: {
                label()
            }
        }
        .modifier(SidebarButton(sidebar: self, target: target))
    }

    /// Beside the highlighted row while the rail cannot open.
    @ViewBuilder
    var floatingLabel: some View {
        if !isOpen, let target = highlighted, showsFloatingLabel, let centre = centre(of: target) {
            let space = model.diskSpace
            SidebarFloatingLabel(title: title(target), detail: target == .disk ? space.trashNote ?? space.totalText : nil,
                                 badge: badge(target), shortcut: target.shortcut?.symbols, accent: target.accent)
                .offset(x: SidebarLayout.railWidth + Metrics.compact, y: centre - 16)
                .motionAnimation(Motion.magneticHover, value: target)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(x: -Metrics.inset)))
        }
    }

    private var showsFloatingLabel: Bool {
#if HOUSEKEEPER_DEV
        if SidebarAutopilot.hover != nil { return true }
#endif
        return behaviour == .compact && !menuOpen
    }
}

/// What every sidebar button shares: press compression, the quiet highlight, the keyboard ring and its words.
struct SidebarButton: ViewModifier {
    let sidebar: Sidebar
    let target: SidebarTarget

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
        // The column's light follows the pointer; the tint is for the footer and for Reduce Motion.
        let tinted = sidebar.highlighted == target
            && (sidebar.reduceMotion || sidebar.rendering.isSolid || !SidebarTarget.column.contains(target))
        content
            .buttonStyle(PressScaleStyle(scale: 0.94))
            .focusable(false) // one Tab stop: the arrows move between the rows
            .background { if tinted { shape.fill(target.accent.opacity(0.20)).padding(.horizontal, Metrics.inset) } }
            .overlay {
                if sidebar.cursor == target {
                    shape.strokeBorder(Palette.cream, lineWidth: 2).padding(.horizontal, Metrics.tight)
                        .allowsHitTesting(false)
                }
            }
            .help(sidebar.help(target))
            .accessibilityLabel(sidebar.spokenLabel(target))
            .accessibilityValue(sidebar.spokenValue(target))
    }
}
