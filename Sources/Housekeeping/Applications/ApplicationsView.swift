import HousekeepingCore
import SwiftUI

/// Root view of the Applications module: landing → listing → Uninstaller / Updates / Leftovers.
/// Each tab's screen brings its own page header; the tabs are one glass capsule that lives here and sits in that
/// header's switcher slot (M26 D10: the content starts at the same y as every other module), gliding to the next
/// screen's slot on a tab change. Screens without a header (an intro, a progress view) keep it at the top right.
struct ApplicationsView: View {
    @Bindable var model: ApplicationsModel
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        ZStack {
            switch model.phase {
            case .landing: ApplicationsLanding(model: model).transition(.blurFade)
            case .scanning: ApplicationsScanning(path: model.scanPath).transition(.blurFade)
            case .ready: ready.transition(.blurFade)
            }
        }
        .motionAnimation(Motion.screen, value: model.phase)
    }

    private var ready: some View {
        ZStack {
            switch model.tab {
            case .uninstaller: UninstallerView(model: model.uninstaller).transition(.blurFade)
            case .updates: UpdatesView(model: model.updates, apps: model.uninstaller.apps).transition(.blurFade)
            case .leftovers: LeftoversTab(flow: model.leftovers).transition(.blurFade)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .motionAnimation(Motion.screen, value: model.tab)
        .environment(\.headerSwitcher, AnyView(AppsSectionTabs(tab: $model.tab)))
        .overlayPreferenceValue(HeaderSwitcherSlot.self) { slot in
            GeometryReader { proxy in
                let centre = slot.map { CGPoint(x: proxy[$0].midX, y: proxy[$0].midY) }
                SectionTabsPlacement(centre: centre) { AppsSectionTabs(tab: $model.tab) }
                    .motionAnimation(Motion.screen, value: centre)
            }
        }
        .onAppear { model.updateSidebar() }
    }
}

/// Centres the tabs on the header's slot, or puts them at the top right on a screen without one. The tabs are measured
/// in the same layout pass and kept a page margin inside the window, so they can't run off its right edge.
private struct SectionTabsPlacement: Layout {
    let centre: CGPoint?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let furthest = bounds.width - Metrics.inner - size.width / 2
            let point = centre.map { CGPoint(x: min($0.x, furthest), y: $0.y) }
                ?? CGPoint(x: bounds.width - Metrics.page - size.width / 2, y: Metrics.gap + size.height / 2)
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), anchor: .center,
                          proposal: ProposedViewSize(size))
        }
    }
}

private struct ApplicationsLanding: View {
    let model: ApplicationsModel

    /// Short landing pills (design v2: less text). Kept here rather than in the shared `ModuleStyle.pills(of:)`.
    private static let pills: [(symbol: String, text: String)] = [
        ("trash.square", "Complete uninstall"), ("arrow.down.app", "Update check"),
        ("puzzlepiece.extension", "Leftovers & installers"), ("arrow.uturn.backward.circle", "Undo from the \(TrashWording.name)"),
    ]

    var body: some View {
        let style = ModuleStyle.of(.applications)
        VStack(spacing: 0) {
            Spacer(minLength: 16)
            AppsHero(symbol: style.symbol, behind: ["trash.square", "arrow.down.app"], title: style.title,
                     claim: style.claim, pills: Self.pills) {
                ScanButton { model.startScan() }
                    .padding(.top, Metrics.section)
            }
            Spacer(minLength: 16)
        }
        .padding(.horizontal, Metrics.page)
        .padding(.vertical, Metrics.block)
    }
}

private struct ApplicationsScanning: View {
    let path: String
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            WorkingHero(symbol: ModuleStyle.of(.applications).symbol, tint: ModuleStyle.of(.applications).accent)
            Text("Listing apps…")
                .font(TypeScale.title)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 30) // tuned: between stateTop and stateInset
            Group {
                if path.isEmpty { Text("Preparing").workingText() } else { Text(path).contentTransition(.opacity) }
            }
                .motionAnimation(Motion.quick, value: path)
                .font(TypeScale.mono)
                .foregroundStyle(Palette.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 520)
                .padding(.top, Metrics.control)
                .accessibilityLabel("Current app")
                .accessibilityValue(path)
            Spacer()
        }
        .padding(Metrics.stateInset)
        .frame(maxWidth: .infinity)
    }
}

/// Leftovers and unused installers: the standard results → review → Trash flow.
private struct LeftoversTab: View {
    let flow: ModuleFlow
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        ZStack {
            if flow.phase == .landing {
                intro.transition(.blurFade)
            } else {
                ModuleFlowView(flow: flow).transition(.blurFade)
            }
        }
        .motionAnimation(Motion.screen, value: flow.phase == .landing)
    }

    private var intro: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)
            AppsHero(symbol: "puzzlepiece.extension", behind: ["folder", "shippingbox"], tileSize: 76,
                     title: "Find leftovers", titleFont: TypeScale.title,
                     claim: "Support files of removed apps, and installers in Downloads you no longer need.",
                     pills: [("folder", "Support files"), ("shippingbox", "Old installers"),
                             ("arrow.uturn.backward.circle", "Undo from the \(TrashWording.name)")]) {
                Button("Scan for Leftovers") { flow.startScan() }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, Metrics.page)
            }
            Spacer(minLength: 16)
        }
        .padding(.horizontal, Metrics.page)
    }
}

/// App icon from the bundle on disk (loaded off the main thread and cached, M26 P21).
struct AppBundleIcon: View {
    let url: URL
    let size: CGFloat

    var body: some View {
        AsyncAppIcon(source: .path(url.path), size: size, fallback: "app.dashed")
    }
}
