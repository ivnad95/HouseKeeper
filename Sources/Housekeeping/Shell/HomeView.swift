import AppKit
import Foundation
import HousekeepingCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reduceMotionEffective) private var reduceMotion
    @GlassRendering private var rendering
    @State private var lastCleanup: HistoryEntry?
    @State private var historyLoaded = false
    @State private var memory: MemoryFigures?
    @State private var memoryLoaded = false
    @State private var storageReveal: Double = 0
    @State private var refreshingDisk = false
    @State private var hoveredModule: ModuleID?

    /// Under this content width the scan and storage cards stack.
    private static let narrowWidth: CGFloat = 780
    private static let hardwareChip = HomeHardwareInfo.chipLabel()
    private let osVersionLabel: String = HomeHardwareInfo.osVersionLabel()

    var body: some View {
        GeometryReader { bounds in
            let available = bounds.size.height - bounds.safeAreaInsets.bottom
            let compact = available < 680
            // The smallest window: closer spacing keeps most of the page in view without scrolling.
            let dense = available < 580
            let contentWidth = min(1_200, max(0, bounds.size.width - 2 * Metrics.page))
            // At 980 pt wide, the smallest window, the rail and the margins leave about 840: still two columns.
            let narrow = contentWidth < Self.narrowWidth
            let heroLayout = narrow
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metrics.gap))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Metrics.gap))
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: dense ? Metrics.compact : compact ? Metrics.inner : Metrics.card) {
                        HStack(spacing: Metrics.inner) {
                            header
                            systemOverviewButton
                        }
                        heroLayout {
                            commandStage(compact: compact, dense: dense, contentWidth: contentWidth)
                            storagePanel(compact: compact, dense: dense)
                                .frame(width: narrow ? nil : min(460, contentWidth * 0.42))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        HomeProCard()
                        VStack(alignment: .leading, spacing: dense ? Metrics.tight : Metrics.compact) {
                            HStack {
                                sectionTitle("Quick actions")
                                Spacer(minLength: Metrics.compact)
                                Button {
                                    Motion.perform(reduceMotion) { model.navigate(to: .module(.myClutter)) }
                                } label: {
                                    Label("File Explorer", systemImage: "folder")
                                }
                                .buttonStyle(LinkButtonStyle(ink: Palette.secondary))
                                .font(TypeScale.label)
                                .accessibilityHint("Find large files, duplicates and downloads")
                            }
                            quickActionsRow(compact: compact, dense: dense, narrow: narrow)
                        }
                        telemetryStrip(dense: dense)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("Recent activity")
                            .id("home.activity")
                    }
                    .padding(.horizontal, Metrics.page)
                    .padding(.top, Metrics.inset)
                    .padding(.bottom, dense ? Metrics.compact : Metrics.section)
                    .frame(maxWidth: 1_200 + 2 * Metrics.page)
                    .frame(minHeight: max(0, available), alignment: narrow || compact ? .top : .center)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
#if HOUSEKEEPER_DEV
                .task {
                    guard model.roots.isOverridden, Autopilot.scrollToEnd else { return }
                    try? await Task.sleep(for: .milliseconds(900))
                    proxy.scrollTo("home.activity", anchor: .bottom)
                }
#endif
            }
        }
        .reportsDiskSpaceVisibility(model.diskSpace, as: "home")
        .onAppear {
            if reduceMotion {
                storageReveal = 1
            } else {
                Motion.perform(false, Motion.reveal) { storageReveal = 1 }
            }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { Motion.withoutAnimation { storageReveal = 1 } }
        }
        .task {
            if model.diskSpace.snapshot == nil {
                await model.diskSpace.refresh(trash: true)
            }
        }
        .task(id: model.storesWarmedUp) { await loadActivity() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await loadActivity() }
        }
    }

    private func loadActivity() async {
        let history = model.history
        let latest = await runBlocking {
            history.all.filter { ($0.module == .cleanup || $0.module == .smartCare) && $0.batch != nil }
                .max(by: { $0.date < $1.date })
        }
        guard !Task.isCancelled else { return }
        lastCleanup = latest
        historyLoaded = true
        guard !model.roots.isOverridden else {
            memoryLoaded = true
            return
        }
        let figures = await runBlocking { MemoryFigures.read() }
        guard !Task.isCancelled else { return }
        memory = figures
        memoryLoaded = true
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(TypeScale.headline)
            .foregroundStyle(Palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.section) {
            Text("My Mac")
                .font(TypeScale.page)
                .tracking(-0.4)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
            Label([Self.hardwareChip, osVersionLabel].compactMap { $0 }.joined(separator: " · "),
                  systemImage: "laptopcomputer")
                .foregroundStyle(Palette.textSecondary)
                .font(TypeScale.body)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Metrics.compact)
        }
    }

    // MARK: Interactive Mac Command Stage

    private var flow: ModuleFlow? { model.flow(.smartCare) }
    private var phase: ModuleFlow.Phase { flow?.phase ?? .landing }

    private var scanTitle: String {
        switch phase {
        case .landing: "Ready to scan"
        case .scanning: "Scan in progress"
        case .results:
            if flow?.result?.wasCancelled == true { "Scan cancelled" }
            else if flow?.result?.isPartial == true { "First results are ready" }
            else { "Scan results are ready" }
        case .review: "Review in progress"
        case .acting: "Moving files to the \(TrashWording.name)"
        case .summary: "Reclaim summary"
        }
    }

    private var scanMessage: String {
        switch phase {
        case .landing:
            return "Find files to review. You choose what moves to the \(TrashWording.name)."
        case .scanning:
            return "\(Format.items(flow?.itemsVisited ?? 0)) checked so far. Scanning doesn't remove any files."
        case .results:
            if let result = flow?.result {
                if result.wasCancelled { return "Open System Overview to see the results collected before the scan stopped." }
                if result.isPartial { return "Some categories are still being measured. You can review the items found so far." }
                if result.categories.allSatisfy({ $0.items.isEmpty }) { return "No items to review. Open System Overview to see the scan details." }
                return "Review the items found and choose what moves to the \(TrashWording.name)."
            }
            return "Open System Overview to review the results."
        case .review:
            return "Your review and selections are still open in System Overview."
        case .acting:
            if let flow, flow.actTotal > 0 {
                return "\(flow.actDone) of \(Format.items(flow.actTotal)) processed."
            }
            return "Open System Overview to follow the cleanup."
        case .summary:
            return "See what was moved. You can undo moves from Recovery Centre."
        }
    }

    private var scanAction: (title: String, symbol: String) {
        switch phase {
        case .landing: ("Scan Mac", "sparkles")
        case .scanning: ("View Scan", "arrow.right")
        case .results: ("Review Results", "arrow.right")
        case .review: ("Continue Review", "arrow.right")
        case .acting: ("View Progress", "arrow.right")
        case .summary: ("View Summary", "arrow.right")
        }
    }

    private func commandStage(compact: Bool, dense: Bool, contentWidth: CGFloat) -> some View {
        let heroWidth = contentWidth < Self.narrowWidth ? contentWidth : contentWidth - min(460, contentWidth * 0.42) - Metrics.gap
        let macWidth: CGFloat = compact ? min(230, heroWidth * 0.38) : min(320, heroWidth * 0.46)
        return HStack(spacing: Metrics.compact) {
            VStack(alignment: .leading, spacing: compact ? Metrics.compact : Metrics.inner) {
                Text(scanTitle)
                    .font(compact ? TypeScale.title : TypeScale.page)
                    .tracking(-0.3)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(scanMessage)
                    .font(compact ? TypeScale.body : TypeScale.subtitle)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Metrics.compact) { scanActions }
                    VStack(alignment: .leading, spacing: Metrics.inset) { scanActions }
                }
                .padding(.top, Metrics.tight)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            Group {
                if reduceMotion || rendering == .highContrast {
                    HomeMacIllustration()
                        .padding(.horizontal, Metrics.card)
                        .padding(.vertical, Metrics.inner)
                } else {
                    HomeMacScene3D()
                }
            }
            .frame(width: macWidth, height: macWidth * 0.78)
            .background {
                if !rendering.isSolid {
                    RadialGradient(colors: [Palette.pool.opacity(0.18), .clear],
                                   center: .center, startRadius: 4, endRadius: macWidth * 0.39)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(dense ? Metrics.inner : compact ? Metrics.section : Metrics.block)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.glassRadius, tint: Palette.freeAction.opacity(0.08), elevation: .rest)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scan")
    }

    @ViewBuilder
    private var scanActions: some View {
        Button {
            Motion.perform(reduceMotion) {
                let start = phase == .landing
                model.navigate(to: .module(.smartCare))
                if start { model.flow(.smartCare)?.startScan() }
            }
        } label: {
            Label(scanAction.title, systemImage: scanAction.symbol)
                .lineLimit(1)
                .frame(minWidth: 112)
        }
        .buttonStyle(PrimaryButtonStyle())
        .contentShape(.focusEffect, Capsule())
        .accessibilityHint(phase == .landing
                           ? "Scans safely for items to review. Nothing is removed automatically."
                           : "Opens the current state in System Overview.")
        .accessibilityIdentifier("home.scan")

        if phase == .results {
            ReplaceScanButton(title: "Scan Again", symbol: "arrow.clockwise", needsConfirmation: true) {
                model.navigate(to: .module(.smartCare))
                model.flow(.smartCare)?.startScan()
            }
            .buttonStyle(LinkButtonStyle(ink: Palette.secondary))
            .font(TypeScale.label)
            .fixedSize()
        }
    }

    private var systemOverviewButton: some View {
        Button {
            Motion.perform(reduceMotion) {
                model.navigate(to: .module(.smartCare))
            }
        } label: {
            Label("System Overview", systemImage: "gauge.with.dots.needle.33percent")
                .lineLimit(1)
        }
        .buttonStyle(SecondaryButtonStyle())
        .contentShape(.focusEffect, Capsule())
    }

    // MARK: Mac Storage Panel

    private var diskSnapshot: DiskSpaceSnapshot? {
#if HOUSEKEEPER_DEV
        if model.roots.isOverridden,
           ProcessInfo.processInfo.environment["HK_AUTOPILOT"] == "home",
           let state = ProcessInfo.processInfo.environment["HK_HOME_STATE"] {
            switch state {
            case "loading": return nil
            case "unavailable": return DiskSpaceSnapshot()
            case "low":
                return DiskSpaceSnapshot(
                    disk: DiskStatus(name: "Fixture disk", total: 500_000_000_000,
                                     available: 24_000_000_000, plainAvailable: 24_000_000_000),
                    trash: TrashStatus(state: .measured, bytes: 8_000_000_000, items: 4))
            default: break
            }
        }
#endif
        return model.diskSpace.snapshot
    }

    private func storagePanel(compact: Bool, dense: Bool) -> some View {
        let reveal = reduceMotion ? 1.0 : storageReveal
        let snapshot = diskSnapshot
        return VStack(alignment: .leading, spacing: compact ? Metrics.control : Metrics.section) {
            HStack(spacing: Metrics.compact) {
                Label("Mac storage", systemImage: "internaldrive")
                    .font(TypeScale.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Metrics.compact)
                if let disk = snapshot?.disk, disk.total > 0 {
                    Text("\(DiskSpaceFormat.bytes(disk.total)) total")
                        .foregroundStyle(Palette.textSecondary)
                        .font(TypeScale.body)
                        .monospacedDigit()
                }
            }
            if let disk = snapshot?.disk, let percent = DiskSpaceFormat.usedPercent(disk) {
                let low = Double(disk.available) / Double(disk.total) < 0.1
                HStack(alignment: .firstTextBaseline, spacing: Metrics.compact) {
                    HStack(alignment: .firstTextBaseline, spacing: Metrics.inset) {
                        Text(DiskSpaceFormat.bytes(disk.available))
                            .font(compact ? TypeScale.statValue : TypeScale.display)
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                        Text("available")
                            .font(TypeScale.body)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: Metrics.compact)
                    HStack(alignment: .firstTextBaseline, spacing: Metrics.tight) {
                        AnimatedPercentText(percent: Double(percent) * reveal)
                            .font(TypeScale.panelStat)
                            .foregroundStyle(low ? Palette.warning : Palette.textPrimary)
                        Text("used")
                            .font(TypeScale.caption)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Storage used")
                    .accessibilityValue("\(percent) percent" + (low ? ", nearly full" : ""))
                }
                capacityBar(disk: disk, trash: snapshot?.trash, reveal: reveal, height: compact ? 12 : 16, low: low)
                ChipFlowLayout(spacing: Metrics.section) {
                    storageLegend("Used", value: disk.used, color: low ? Palette.warning : Palette.freeAction)
                    storageLegend("Available", value: disk.available, color: Palette.mint)
                    if let trash = snapshot?.trash, trash.state == .measured, trash.bytes > 0 {
                        storageLegend("\(TrashWording.name)", value: trash.bytes, color: Palette.peach)
                            .help("Space used by the \(TrashWording.name) is included in used storage.")
                            .accessibilityLabel("\(TrashWording.name), included in used storage, \(DiskSpaceFormat.bytes(trash.bytes))")
                    }
                }
                if low {
                    Label("Less than a tenth of this disk is available.", systemImage: "exclamationmark.triangle.fill")
                        .font(TypeScale.captionStrong)
                        .foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if snapshot?.trash?.state == .needsFullDiskAccess {
                    Text("The \(TrashWording.name) size needs Full Disk Access.")
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if snapshot == nil {
                HStack(spacing: Metrics.control) {
                    WorkingSpinner(size: 16).accessibilityHidden(true)
                    Text("Reading disk capacity…")
                        .font(TypeScale.body)
                        .foregroundStyle(Palette.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
                .accessibilityElement(children: .combine)
            } else {
                ErrorStateView(
                    title: "Disk capacity unavailable",
                    message: "Couldn't read the startup disk. Try again to refresh the reading.",
                    inline: true,
                    retryTitle: refreshingDisk ? "Reading…" : "Try Again",
                    retry: {
                        guard !refreshingDisk else { return }
                        refreshingDisk = true
                        Task {
                            await model.diskSpace.refresh(trash: true)
                            refreshingDisk = false
                            if let disk = model.diskSpace.disk, DiskSpaceFormat.usedPercent(disk) != nil {
                                Announce.post("Disk capacity updated.")
                            } else {
                                Announce.post("Disk capacity is still unavailable.")
                            }
                        }
                    })
            }
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: Metrics.compact) {
                if let disk = snapshot?.disk, DiskSpaceFormat.usedPercent(disk) != nil,
                   let note = DiskSpaceFormat.purgeableNote(disk) {
                    Text(note)
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button {
                    Motion.perform(reduceMotion) { model.navigate(to: .module(.spaceLens)) }
                } label: {
                    HStack(spacing: Metrics.tight) {
                        Text("Storage Atlas")
                        Image(systemName: "chevron.right")
                            .font(TypeScale.glyph)
                            .accessibilityHidden(true)
                    }
                    .font(TypeScale.label)
                    .foregroundStyle(Palette.pool)
                    .frame(minHeight: Metrics.minimumTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityHint("Shows which folders and files use disk space")
            }
        }
        .padding(dense ? Metrics.inner : compact ? Metrics.section : Metrics.block)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassSurface(cornerRadius: Metrics.glassRadius, elevation: .rest)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mac storage")
    }

    private func storageLegend(_ title: String, value: Int64, color: Color) -> some View {
        HStack(alignment: .top, spacing: Metrics.inset) {
            Circle().fill(color).frame(width: 8, height: 8)
                .overlay {
                    if rendering == .highContrast {
                        Circle().strokeBorder(Palette.cream, lineWidth: 1)
                    }
                }
                .padding(.top, Metrics.tight)
                .accessibilityHidden(true)
            Text(title).font(TypeScale.caption).foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(DiskSpaceFormat.bytes(value))
                .font(TypeScale.captionStrong)
                .foregroundStyle(Palette.textPrimary)
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .motionAnimation(Motion.screen, value: value)
        }
        .accessibilityElement(children: .combine)
    }

    private func quickActionsRow(compact: Bool, dense: Bool, narrow: Bool) -> some View {
        GlassGroup(spacing: Metrics.control) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 148), spacing: Metrics.control), count: narrow ? 2 : 4),
                      spacing: Metrics.control) {
                quickTile(compact, dense, .cleanup, subtitle: "Temporary files and caches",
                          emblem: .cleanup, tint: Palette.freeAction)
                quickTile(compact, dense, .performance, subtitle: "Maintenance and startup items",
                          emblem: .performance, tint: Palette.turquoise)
                quickTile(compact, dense, .protection, subtitle: "Permissions and privacy",
                          emblem: .protection, tint: Palette.vermilion)
                quickTile(compact, dense, .applications, subtitle: "Updates and uninstalling",
                          emblem: .applications, tint: Palette.sunset)
            }
        }
    }

    private func quickTile(
        _ compact: Bool,
        _ dense: Bool,
        _ module: ModuleID,
        subtitle: String,
        emblem: OpticalUtilityEmblem.Kind,
        tint: Color
    ) -> some View {
        let title = ModuleStyle.of(module).title
        let shape = RoundedRectangle(cornerRadius: Metrics.companionRadius, style: .continuous)
        return Button {
            Motion.perform(reduceMotion) { model.navigate(to: .module(module)) }
        } label: {
            HStack(alignment: .center, spacing: Metrics.control) {
                OpticalUtilityEmblem(kind: emblem, accent: tint, size: compact ? 30 : 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Metrics.tight) {
                    Text(title)
                        .font(TypeScale.bodyStrong)
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let badge = model.moduleBadges[module] {
                        Text("Last result: \(badge)")
                            .font(TypeScale.captionStrong)
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(TypeScale.glyph)
                    .foregroundStyle(hoveredModule == module ? tint : Palette.secondary)
                    .offset(x: hoveredModule == module && !reduceMotion ? 3 : 0)
                    .motionAnimation(Motion.spring, value: hoveredModule == module)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, compact ? Metrics.control : Metrics.section)
            .padding(.vertical, dense ? Metrics.inset : compact ? Metrics.control : Metrics.section)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: dense ? 56 : compact ? 68 : 88, maxHeight: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: Metrics.companionRadius, tint: tint.opacity(0.10), interactive: true, elevation: .rest)
            .pressable(in: shape, lift: false)
        }
        .buttonStyle(.plain)
        .contentShape(.focusEffect, shape)
        .onHover { inside in
            if inside { hoveredModule = module }
            else if hoveredModule == module { hoveredModule = nil }
        }
        .help(subtitle)
        .accessibilityLabel(title)
        .accessibilityValue(model.moduleBadges[module].map { "Last result \($0)" } ?? "")
        .accessibilityHint(subtitle)
    }

    // MARK: Recent Activity

    private func telemetryStrip(dense: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Metrics.control) {
                telemetryCards(dense: dense)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Metrics.control) {
                telemetryCards(dense: dense)
            }
        }
    }

    @ViewBuilder
    private func telemetryCards(dense: Bool) -> some View {
        telemetryCard("Latest scan", dense: dense, tint: Palette.mint,
                      symbol: model.settings.lastSmartCare == nil ? "clock" : "checkmark.circle.fill",
                      trailing: nil, hint: "Opens System Overview") {
            Text(model.settings.lastSmartCare.map { "Completed \(Format.date($0))" } ?? "No scan yet")
        } action: {
            model.navigate(to: .module(.smartCare))
        }

        telemetryCard("Last cleanup", dense: dense, tint: Palette.peach, symbol: "paintbrush.pointed.fill",
                      trailing: lastCleanup.map { Format.bytes($0.bytes) },
                      hint: "Opens Recovery Centre") {
            if !historyLoaded {
                Text("Reading cleanup history…")
            } else if model.history.lastError != nil {
                Text("Couldn't read cleanup history")
            } else if let lastCleanup {
                Text("\(Format.date(lastCleanup.date)) · moved to \(TrashWording.name)")
                    .monospacedDigit()
            } else {
                Text("No cleanup yet")
            }
        } action: {
            model.navigate(to: .history)
        }

        telemetryCard("Memory usage", dense: dense, tint: Palette.turquoise, symbol: "memorychip.fill",
                      trailing: memory.map { $0.usedFraction.formatted(.percent.precision(.fractionLength(0))) },
                      hint: "Opens Resource Monitor") {
            if let memory {
                Text("\(Format.bytes(Int64(clamping: memory.used))) of \(Format.bytes(Int64(clamping: memory.physical)))")
                    .monospacedDigit()
            } else if !memoryLoaded {
                Text("Reading memory usage…")
            } else if model.roots.isOverridden {
                Text("Open Resource Monitor")
            } else {
                Text("Memory reading unavailable")
            }
        } action: {
            model.navigate(to: .module(.performance))
        }
    }

    private func telemetryCard<Content: View>(
        _ title: String,
        dense: Bool,
        tint: Color,
        symbol: String,
        trailing: String? = nil,
        hint: String,
        @ViewBuilder content: () -> Content,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous)
        return Button {
            Motion.perform(reduceMotion) { action() }
        } label: {
            HStack(spacing: Metrics.control) {
                Image(systemName: symbol)
                    .font(TypeScale.headline)
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.opacity(0.12)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Metrics.pair) {
                    Text(title).font(TypeScale.bodyStrong).foregroundStyle(Palette.textPrimary)
                    content().font(TypeScale.caption).foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Metrics.tight)
                if let trailing {
                    Text(trailing)
                        .font(TypeScale.bodyStrong)
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, Metrics.inner)
            .padding(.vertical, dense ? Metrics.compact : Metrics.inner)
            .frame(maxWidth: .infinity, minHeight: dense ? 50 : 58, maxHeight: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: Metrics.panelRadius, elevation: .rest)
            .pressable(in: shape, lift: false)
        }
        .buttonStyle(.plain)
        .contentShape(.focusEffect, shape)
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint)
    }

    /// `low`: under a tenth free, so the used fill turns to the caution colour.
    private func capacityBar(disk: DiskStatus, trash: TrashStatus?, reveal: Double, height: CGFloat,
                             low: Bool = false) -> some View {
        let total = max(1.0, Double(disk.total))
        let trashBytes: Double = (trash?.state == .measured && (trash?.bytes ?? 0) > 0)
            ? Double(min(trash!.bytes, disk.used))
            : 0
        let usedOtherBytes = max(0, Double(disk.used) - trashBytes)
        let clampedReveal = min(max(0, reveal), 1)
        let usedFrac = min(1, max(0, (usedOtherBytes / total) * clampedReveal))
        let trashFrac = min(max(0, 1 - usedFrac), max(0, (trashBytes / total) * clampedReveal))

        return GeometryReader { geometry in
            let w = geometry.size.width
            let trashW = trashBytes > 0 ? min(w, max(4 * clampedReveal, w * trashFrac)) : 0
            let usedW = max(0, min(w - trashW, w * usedFrac))
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.mint.opacity(rendering == .highContrast ? 0.35 : 0.24))
                HStack(spacing: 1) {
                    if usedW > 0 {
                        Rectangle()
                            .fill(LinearGradient(colors: low ? [Palette.warning.opacity(0.85), Palette.warning]
                                                     : [Palette.freeAction, Palette.pool],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: usedW)
                    }
                    if trashW > 0 {
                        Rectangle()
                            .fill(Palette.peach)
                            .frame(width: trashW)
                    }
                }
                .clipShape(Capsule())
            }
            .overlay(Capsule().strokeBorder(Palette.cream.opacity(rendering == .highContrast ? 0.8 : 0.32),
                                            lineWidth: rendering == .highContrast ? 1.5 : 0.75))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The used percent, counted up when the panel appears.
///
/// The count-up is decoration: it settles on the shared rule's whole percent (rounded down, so it never claims 100%
/// before the disk is really full), so the number on screen and the accessibility value always agree.
private struct AnimatedPercentText: View, Animatable {
    var percent: Double

    nonisolated var animatableData: Double {
        get { percent }
        set { percent = newValue }
    }

    var body: some View {
        Text("\(Int(max(0, percent).rounded(.down)))%")
            .monospacedDigit()
    }
}

private enum HomeHardwareInfo {
    static func osVersionLabel() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion)"
    }

    static func chipLabel() -> String? {
        guard let raw = sysctlString("machdep.cpu.brand_string")?
            .replacingOccurrences(of: "(R)", with: "")
            .replacingOccurrences(of: "(TM)", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }
}

struct HomeMacIllustration: View {
    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(.black)
                    .overlay {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(LinearGradient(colors: [Color(hex: 0x264B4A), MacArt.turquoise,
                                                          Color(hex: 0x122728), Color(hex: 0x0A1516)],
                                                 startPoint: .bottomLeading, endPoint: .topTrailing))
                            .overlay(alignment: .bottomLeading) {
                                Ellipse().fill(MacArt.pool.opacity(0.45))
                                    .rotationEffect(.degrees(-19))
                                    .offset(x: -w * 0.13, y: h * 0.38)
                            }
                            .clipShape(.rect(cornerRadius: 5))
                            .overlay {
                                Image(systemName: "apple.logo")
                                    .font(.system(size: h * 0.28, weight: .medium))
                                    .foregroundStyle(MacArt.cream)
                            }
                            .padding(3)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.62), lineWidth: 1))
                    .frame(width: w * 0.83, height: h * 0.91)
                UnevenRoundedRectangle(bottomLeadingRadius: 7, bottomTrailingRadius: 7)
                    .fill(LinearGradient(colors: [.white.opacity(0.94), .gray, .black], startPoint: .top, endPoint: .bottom))
                    .frame(width: w, height: h * 0.09)
            }
            .frame(maxWidth: .infinity)
        }
        .elevated(.rest)
        .accessibilityHidden(true)
    }
}
