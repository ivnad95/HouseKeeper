import AppKit
import HousekeepingCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
#if HOUSEKEEPER_DEV
    @Environment(\.openSettings) private var openSettings // the autopilot's `settings` step
#endif

    var body: some View {
        GeometryReader { windowGeo in
            ZStack(alignment: .bottom) {
                VStack(spacing: Metrics.inset) {
                    if showsBannerRow {
                        HStack(spacing: Metrics.compact) {
#if HOUSEKEEPER_DEV
                            if model.roots.isOverridden && DevRootBanner.isShown {
                                DevRootBanner(path: model.roots.root.path)
                            }
#endif
                            if !model.storageProblems.isEmpty {
                                StorageProblemBanner(problems: model.storageProblems)
                            }
                            if access == .banner { OnboardingAccessBanner().transition(reduceMotion ? .identity : .blurFade) }
                            if model.access.justGranted { OnboardingGrantedNote().transition(reduceMotion ? .identity : .blurFade) }
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 78) // clear top-left window traffic lights cleanly
                        .padding(.trailing, Metrics.inner)
                        .padding(.top, Metrics.compact)
                    }
                    if access == .card {
                        OnboardingAccessCard()
                            .padding(.horizontal, Metrics.inner)
                            .padding(.top, showsBannerRow ? 0 : 28)
                            .transition(reduceMotion ? .identity : .blurFade)
                    }
                    GeometryReader { geometry in
                        content
                            .safeAreaPadding(.bottom, Self.dockInset(collapsed: model.sidebarCollapsedByUser))
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                            .mask { Self.dockEdgeMask(collapsed: model.sidebarCollapsedByUser) }
                            .clipped()
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { areaHeight = $0 }
                    }
                }
                .padding(.top, showsBannerRow || access == .card ? 0 : 22)
                .motionAnimation(Motion.spring, value: access)
                .motionAnimation(Motion.spring, value: model.access.justGranted)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(currentDestination.title)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { columnHeight = $0 }
                .onChange(of: access == .card && contentHeight > areaHeight + 1) { _, cardOverflows in
                    if cardOverflows { blockCardIfStillOverflowing() }
                }

                OpticalDock(
                    availableWidth: windowGeo.size.width,
                    isWorkActive: model.windowWorkActive,
                    isSearchOpen: showCommandPalette
                ) {
                    showCommandPalette = true
                }
                .zIndex(15)
            }
            .disabled(showCommandPalette)
            .accessibilityHidden(showCommandPalette)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .background(GlassBackdrop(accent: backdropAccent, atmosphere: currentAtmosphere))
        .tint(Palette.freeAction)
        .foregroundStyle(Palette.cream)
        .environment(\.reduceMotionEffective, reduceMotion)
#if HOUSEKEEPER_DEV
        .task { await SidebarAutopilot.apply(model) }
        .task { await Autopilot.run(model, openSettings: openSettings) }
        .task { await ModuleSwitchBench.drive(model) }
        .onChange(of: model.selectedModule) { old, new in ModuleSwitchBench.switched(from: old, to: new) }
#endif
        .task { model.access.check() }
        .task {
            if let interval = HousekeepingApp.launchInterval {
                HousekeepingApp.launchInterval = nil
                BenchSignposts.end("app.launch", interval)
            }
            model.warmUpAfterFirstPaint()
        } // M26: store reads and system registrations, after first paint
        // Re-check whenever Housekeeper comes back, e.g. from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.access.check()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openCommandPalette)) { _ in
            showCommandPalette = true
        }
        .onChange(of: currentDestination) { _, destination in
            Announce.post(destination.title)
        }
        .onChange(of: model.storageProblems) { old, problems in
            let added = problems.filter { !old.contains($0) }
            if !added.isEmpty { Announce.post(added.joined(separator: ". ")) }
        }
#if !APP_STORE
        .onReceive(NotificationCenter.default.publisher(for: .openProComparison)) { _ in
            showProComparison = true
        }
        .sheet(isPresented: $showProComparison) { ProComparisonView() }
#endif
        // Access granted (or taken away): the leftovers offer retries watching the Trash (M22 D17).
        .onChange(of: model.access.status) {
            model.applications?.trashOffer.apply(enabled: model.settings.offerLeftoversOnTrash)
        }
        .overlayPreferenceValue(WorkingLensVisible.self) { showingLens in
#if HOUSEKEEPER_DEV
            if Self.edgeEnabled { windowEdge(softened: showingLens) }
#else
            windowEdge(softened: showingLens)
#endif
        }
#if HOUSEKEEPER_DEV
        .overlay {
            if model.roots.isOverridden, let page = DesignSystemGallery.page {
                DesignSystemGallery(page: page)
                    .environment(\.reduceMotionEffective, reduceMotion)
            }
        }
#endif
        .overlay {
            if showCommandPalette {
                CommandPaletteOverlay(isPresented: $showCommandPalette)
                    .transition(reduceMotion ? .identity : .opacity)
                    .zIndex(30)
            }
        }
        .sheet(isPresented: Bindable(model).showingUpdateSheet) {
            if let release = model.availableUpdate {
                WhatsNewSheet(release: release) {
                    model.releaseUpdates?.openDownload(release)
                } onDismiss: {
                    model.showingUpdateSheet = false
                }
            }
        }
    }

#if HOUSEKEEPER_DEV
    private static let edgeEnabled = ProcessInfo.processInfo.environment["HK_DISABLE_WINDOW_EDGE"] != "1"
#endif
    private func windowEdge(softened: Bool) -> some View {
        WindowWorkEdge(active: model.windowWorkActive, reduced: reduceMotion, softened: softened)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Where the Full Disk Access reminder goes: a card on landing pages, a slim banner elsewhere,
    /// and the slim banner on a landing page that doesn't fit with the card (its Scan button stays visible).
    private enum AccessPlacement { case none, card, banner }

    private var showsBannerRow: Bool {
#if HOUSEKEEPER_DEV
        if model.roots.isOverridden && DevRootBanner.isShown { return true }
#endif
        return !model.storageProblems.isEmpty || access == .banner || model.access.justGranted
    }

    private var access: AccessPlacement {
        guard model.access.showsReminder else { return .none }
        guard model.isShowingLandingPage else { return .banner }
        if let blocked = cardBlocked, blocked.module == model.selectedModule, columnHeight <= blocked.height + 1 {
            return .banner // tried at this height; retried once the window is taller
        }
        return .card
    }

    /// Waits for screen transitions to settle (both screens overlap while they cross-fade), then blocks the
    /// card for this landing page and window height if the page still runs past the bottom.
    private func blockCardIfStillOverflowing() {
        let module = model.selectedModule
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard access == .card, module == model.selectedModule, contentHeight > areaHeight + 1 else { return }
            cardBlocked = (module, columnHeight)
        }
    }

    private var reduceMotion: Bool {
#if HOUSEKEEPER_DEV
        return systemReduceMotion || model.settings.reduceMotion || SidebarAutopilot.forceReduceMotion
#else
        return systemReduceMotion || model.settings.reduceMotion
#endif
    }

    /// Room kept clear for the dock below every screen. While the dock hides itself, its "Navigation" button still
    /// sits at the bottom centre (24 pt tall, 20 pt from the edge), so content and page footers stop above that.
    static func dockInset(collapsed: Bool) -> CGFloat { collapsed ? 48 : 98 }

    /// Content that scrolls past the dock's top edge fades out over a few points and is hidden behind it, so text
    /// never shows through the dock's glass (most visible in the macOS 14–25 fallback). Screens lay out above the
    /// inset, so nothing at rest is affected.
    static func dockEdgeMask(collapsed: Bool) -> some View {
        let inset = dockInset(collapsed: collapsed)
        let fade: CGFloat = 8 // shorter than a page footer's own bottom padding
        return VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: fade)
            Color.clear.frame(height: inset)
        }
    }

    @State private var contentHeight: CGFloat = 0
    @State private var areaHeight: CGFloat = 0
    @State private var columnHeight: CGFloat = 0
    @State private var cardBlocked: (module: ModuleID, height: CGFloat)?
    @State private var showCommandPalette = false
#if !APP_STORE
    @State private var showProComparison = false
#endif

    private var backdropAccent: Color {
        if model.showingHome { return Palette.peach }
        if model.showingUtilities { return Palette.freeAction }
        if model.showingHistory { return Palette.mint }
        if model.showingSettings { return Palette.turquoise }
        return ModuleStyle.of(model.selectedModule).accent
    }

    private var currentAtmosphere: WorkspaceAtmosphere {
        if model.showingHome { return .home }
        if model.showingUtilities { return .utilities }
        if model.showingHistory { return .history }
        if model.showingSettings { return .settings }
        return .of(model.selectedModule)
    }

    private var content: some View {
        let destination = currentDestination
        let isModule = if case .module = destination { true } else { false }
        return ZStack {
            ForEach(model.mountedModules, id: \.self) { module in
                ModuleRouter(module: module)
                    .environment(\.animateEntrance, !model.seenModules.contains(module))
                    .onAppear {
                        model.seenModules.insert(module)
                        model.touchMountedModule(module)
                    }
                    .opacity(destination == .module(module) ? 1 : 0)
                    .allowsHitTesting(destination == .module(module))
                    // A parked tree keeps its state, but nothing in it may take focus, press or key equivalents.
                    .disabled(destination != .module(module))
                    .accessibilityHidden(destination != .module(module))
                    .zIndex(destination == .module(module) ? 1 : 0)
            }
            if !isModule {
                Group {
                    switch destination {
                    case .utilities: UtilitiesView()
                    case .history: HistoryView()
                    case .settings: SettingsView(embedded: true)
                    default: HomeView()
                    }
                }
                .id(destination)
                .transition(reduceMotion ? .identity : .screenSwitch)
                .zIndex(2)
            }
        }
        .motionAnimation(Motion.screen, value: destination)
    }

    private var currentDestination: ShellDestination {
        if model.showingUtilities { return .utilities }
        if model.showingHistory { return .history }
        if model.showingSettings { return .settings }
        if model.showingHome { return .home }
        return .module(model.selectedModule)
    }
}

#if HOUSEKEEPER_DEV
/// Development builds: shown whenever HK_ROOT re-bases all paths into a fixture tree.
struct DevRootBanner: View {
    /// `HK_MARKETING=1` leaves the chip out of website captures. The fixture root itself stays active.
    static let isShown = ProcessInfo.processInfo.environment["HK_MARKETING"] != "1"
    let path: String
    var body: some View {
        Banner(symbol: "testtube.2", text: "Development root: \(path)", tint: Palette.mint)
    }
}
#endif

struct Banner: View {
    let symbol: String
    let text: String
    let tint: Color
    var body: some View {
        HStack(spacing: Metrics.inset) {
            // The tint on the icon and the fill; the text in cream passes contrast on the tinted glass (M22 CT-5).
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            Text(text).lineLimit(1).truncationMode(.middle)
        }
        .help(text)
        .accessibilityElement(children: .combine)
        .font(TypeScale.caption)
        .foregroundStyle(Palette.cream)
        .padding(.horizontal, Metrics.inner)
        .padding(.vertical, Metrics.inset)
        .glassCapsule(tint: tint.opacity(0.18))
    }
}

/// Storage errors can be read in full, even when the banner truncates them.
private struct StorageProblemBanner: View {
    let problems: [String]
    @State private var showingDetails = false

    var body: some View {
        Button {
            showingDetails.toggle()
        } label: {
            Banner(symbol: "exclamationmark.triangle",
                   text: problems.count == 1 ? problems[0] : "\(problems.count) problems reading or saving app data",
                   tint: Palette.warning)
        }
        .buttonStyle(.plain)
        .contentShape(.focusEffect, Capsule())
        .accessibilityLabel(problems.joined(separator: ". "))
        .accessibilityHint("Shows the full details")
        .popover(isPresented: $showingDetails, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: Metrics.inner) {
                Text("App data problems")
                    .font(TypeScale.headline)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    VStack(alignment: .leading, spacing: Metrics.control) {
                        ForEach(problems, id: \.self) { problem in
                            Label {
                                Text(problem)
                                    .foregroundStyle(Palette.textPrimary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "exclamationmark.triangle")
                                    .foregroundStyle(Palette.warning)
                                    .accessibilityHidden(true)
                            }
                            .font(TypeScale.body)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 240)
                HStack {
                    Spacer()
                    Button("Close") { showingDetails = false }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(Metrics.card)
            .frame(width: 400)
            .foregroundStyle(Palette.textPrimary)
            .background(Palette.backgroundBottom)
        }
    }
}

private struct ReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// System "Reduce motion" or the app's own setting.
    var reduceMotionEffective: Bool {
        get { self[ReduceMotionKey.self] }
        set { self[ReduceMotionKey.self] = newValue }
    }
}

/// ⌘K Command Palette for instant keyboard search and navigation across all workspaces.
private struct CommandPaletteOverlay: View {
    @Environment(AppModel.self) private var model
    @GlassRendering private var rendering
    @Binding var isPresented: Bool
    @State private var query = ""
    @State private var highlighted: String?
    @FocusState private var searchFocused: Bool
    @AccessibilityFocusState private var searchAccessibilityFocused: Bool

    private struct WorkspaceItem: Identifiable {
        let destination: ShellDestination
        let keywords: String
        var id: String { destination.title }
        var title: String { destination.title }
        var symbol: String { destination.symbol }

        @MainActor var detail: String {
            switch destination {
            case .home: "Scan your Mac and check storage"
            case .module(let module): ModuleStyle.of(module).claim
            case .utilities: "Open additional maintenance tools"
            case .history: "Review cleanup history and put items back"
            case .settings: "Change scanning, exclusions and accessibility settings"
            }
        }

        @MainActor var shortcut: String? {
            guard case .module(let module) = destination,
                  let index = AppCommands.modules.firstIndex(of: module) else { return nil }
            return "⌘\(index + 1)"
        }
    }

    private static let items: [WorkspaceItem] = [
        WorkspaceItem(destination: .home, keywords: "dashboard start"),
        WorkspaceItem(destination: .module(.smartCare), keywords: "scan smart care"),
        WorkspaceItem(destination: .module(.spaceLens), keywords: "disk space storage map"),
        WorkspaceItem(destination: .module(.myClutter), keywords: "files duplicates large downloads"),
        WorkspaceItem(destination: .module(.cleanup), keywords: "clean cleanup cache junk"),
        WorkspaceItem(destination: .module(.performance), keywords: "performance memory cpu maintenance"),
        WorkspaceItem(destination: .module(.protection), keywords: "privacy security permissions"),
        WorkspaceItem(destination: .module(.applications), keywords: "apps uninstall update"),
        WorkspaceItem(destination: .utilities, keywords: "tools"),
        WorkspaceItem(destination: .history, keywords: "history undo restore put back"),
        WorkspaceItem(destination: .settings, keywords: "preferences accessibility exclusions")
    ]

    private var filtered: [WorkspaceItem] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return Self.items }
        let matches = Self.items.filter { item in
            let text = [item.title, item.keywords, item.detail].joined(separator: " ")
            return terms.allSatisfy { text.localizedStandardContains($0) }
        }
        // Title matches come before matches in descriptions or keywords.
        let query = terms.joined(separator: " ")
        return matches.filter { $0.title.localizedStandardContains(query) }
            + matches.filter { !$0.title.localizedStandardContains(query) }
    }

    private var current: ShellDestination {
        if model.showingUtilities { return .utilities }
        if model.showingHistory { return .history }
        if model.showingSettings { return .settings }
        if model.showingHome { return .home }
        return .module(model.selectedModule)
    }

    private var selected: WorkspaceItem? {
        filtered.first(where: { $0.id == highlighted }) ?? filtered.first
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(rendering.isSolid ? 0.72 : 0.52)
                    .ignoresSafeArea()
                    .onTapGesture { isPresented = false }
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    HStack(spacing: Metrics.control) {
                        Image(systemName: "magnifyingglass")
                            .font(TypeScale.headline)
                            .foregroundStyle(Palette.textSecondary)
                            .accessibilityHidden(true)
                        TextField("Search workspaces…", text: $query, prompt: Text(""))
                            .textFieldStyle(.plain)
                            .overlay(alignment: .leading) {
                                if query.isEmpty {
                                    Text("Search workspaces…")
                                        .font(TypeScale.columnTitle)
                                        .foregroundStyle(Palette.textSecondary)
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                }
                            }
                            .font(TypeScale.columnTitle)
                            .focused($searchFocused)
                            .accessibilityFocused($searchAccessibilityFocused)
                            .accessibilityLabel("Search workspaces")
                            .accessibilityHint("Use the up and down arrow keys to choose a workspace, then press Return to open it.")
                            .onSubmit {
                                if let selected { select(selected) }
                            }
                            .onKeyPress(.downArrow) { move(1); return .handled }
                            .onKeyPress(.upArrow) { move(-1); return .handled }
                        Button { isPresented = false } label: {
                            Text("Esc")
                                .font(TypeScale.captionStrong)
                                .foregroundStyle(Palette.textSecondary)
                                .padding(.horizontal, Metrics.compact)
                                .frame(minWidth: 32, minHeight: Metrics.minimumTarget)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.panelStrong))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel("Close command palette")
                    }
                    .padding(Metrics.card)
                    Divider().overlay(Palette.hairline)
                    if filtered.isEmpty {
                        VStack(spacing: Metrics.compact) {
                            Image(systemName: "magnifyingglass")
                                .font(TypeScale.title)
                                .foregroundStyle(Palette.textTertiary)
                                .accessibilityHidden(true)
                            Text("No workspaces found")
                                .font(TypeScale.headline)
                                .foregroundStyle(Palette.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                            Text("Try another name, such as storage, apps or settings.")
                                .font(TypeScale.body)
                                .foregroundStyle(Palette.textSecondary)
                                .multilineTextAlignment(.center)
                            Button("Clear Search") {
                                query = ""
                                searchFocused = true
                            }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                            .padding(.top, Metrics.tight)
                        }
                        .padding(Metrics.block)
                        .frame(maxWidth: .infinity)
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                VStack(spacing: Metrics.pair) {
                                    ForEach(filtered) { item in
                                        row(item).id(item.id)
                                    }
                                }
                                .padding(Metrics.compact)
                            }
                            .scrollClipDisabled(false)
                            .frame(height: min(CGFloat(filtered.count) * 48 + Metrics.section,
                                               max(160, geometry.size.height - 180), 392))
                            .clipped()
                            .contentShape(Rectangle())
                            .onChange(of: highlighted) { _, id in
                                guard let id else { return }
                                Motion.withoutAnimation { proxy.scrollTo(id) }
                            }
                        }
                    }
                    Divider().overlay(Palette.hairline)
                    HStack(spacing: Metrics.section) {
                        Text("↑↓ Choose")
                        Text("↩ Open")
                        Spacer()
                        Text(filtered.count == 1 ? "1 workspace" : "\(filtered.count) workspaces")
                            .monospacedDigit()
                    }
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .padding(.horizontal, Metrics.card)
                    .padding(.vertical, Metrics.control)
                    .background(Palette.backgroundBottom)
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: Metrics.cardRadius,
                                                      bottomTrailingRadius: Metrics.cardRadius, style: .continuous))
                    .zIndex(1)
                }
                .frame(width: min(Metrics.sheetWidthWide, max(0, geometry.size.width - 2 * Metrics.page)))
                .background {
                    RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                        .fill(Palette.backgroundBottom.opacity(rendering.isSolid ? 1 : 0.92))
                }
                .glassSurface(cornerRadius: Metrics.cardRadius, elevation: .floating)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Command palette")
                .accessibilityAddTraits(.isModal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
#if HOUSEKEEPER_DEV
            if model.roots.isOverridden,
               ProcessInfo.processInfo.environment["HK_AUTOPILOT"] == "home:palette",
               let initial = ProcessInfo.processInfo.environment["HK_PALETTE_QUERY"] {
                query = initial
            }
#endif
            searchFocused = true
            searchAccessibilityFocused = true
        }
        .task {
            // Wait until the background has been disabled and the overlay is in the window.
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            searchFocused = true
        }
        .onChange(of: query) {
            highlighted = filtered.first?.id
            if filtered.isEmpty {
                Announce.post("No workspaces found")
            }
        }
    }

    private func row(_ item: WorkspaceItem) -> some View {
        let active = selected?.id == item.id
        let isCurrent = current == item.destination
        let shape = RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
        return Button { select(item) } label: {
            HStack(spacing: Metrics.control) {
                Image(systemName: item.symbol)
                    .font(TypeScale.bodyEmphasis)
                    .foregroundStyle(active ? Palette.freeAction : Palette.textSecondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Metrics.pair) {
                    Text(item.title)
                        .font(active ? TypeScale.bodyStrong : TypeScale.bodyEmphasis)
                        .foregroundStyle(Palette.textPrimary)
                    Text(item.detail)
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: Metrics.compact)
                if isCurrent {
                    Text("Current")
                        .font(TypeScale.captionStrong)
                        .foregroundStyle(Palette.textSecondary)
                }
                if let shortcut = item.shortcut {
                    Text(shortcut)
                        .font(TypeScale.caption.monospaced())
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .padding(.horizontal, Metrics.control)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background {
                shape.fill(active ? Palette.freeAction.opacity(0.14) : .clear)
            }
            .overlay {
                if active {
                    shape.strokeBorder(rendering == .highContrast ? Palette.cream : Palette.freeAction.opacity(0.45),
                                       lineWidth: rendering == .highContrast ? 1.5 : 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { highlighted = item.id }
        }
        .accessibilityLabel(item.title)
        .accessibilityValue(isCurrent ? "Current workspace" : "")
        .accessibilityHint(item.detail)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func move(_ offset: Int) {
        let items = filtered
        guard !items.isEmpty else { return }
        let index = selected.flatMap { value in items.firstIndex(where: { $0.id == value.id }) } ?? 0
        let next = (index + offset + items.count) % items.count
        highlighted = items[next].id
        Announce.post(items[next].title)
    }

    private func select(_ item: WorkspaceItem) {
        Motion.withoutAnimation {
            if case .module(let module) = item.destination { model.seenModules.insert(module) }
            model.navigate(to: item.destination)
            isPresented = false
        }
    }
}
