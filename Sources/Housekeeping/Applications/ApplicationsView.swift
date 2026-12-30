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
            case .scanning: ApplicationsScanning(model: model).transition(.blurFade)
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
/// in the same layout pass and kept a page margin inside the window, so they can't run off either edge.
private struct SectionTabsPlacement: Layout {
    let centre: CGPoint?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let furthest = bounds.width - Metrics.inner - size.width / 2
            let point = centre.map { CGPoint(x: max(Metrics.inner + size.width / 2, min($0.x, furthest)), y: $0.y) }
                ?? CGPoint(x: bounds.width - Metrics.page - size.width / 2, y: Metrics.gap + size.height / 2)
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), anchor: .center,
                          proposal: ProposedViewSize(size))
        }
    }
}

private struct ApplicationsLanding: View {
    let model: ApplicationsModel

    var body: some View {
        ScrollView {
            ModuleLanding(style: .of(.applications), pills: ModuleStyle.pills(of: .applications)) {
                LandingPromise()
                LandingScanButton { model.startScan() }
            }
        }
    }
}

private struct ApplicationsScanning: View {
    let model: ApplicationsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LoadingStateView(title: "Listing apps…", rows: 5)
            ScanPathLabel(roots: model.roots, read: { model.scanPath })
                .padding(.horizontal, Metrics.section)
                .padding(.bottom, Metrics.section)
        }
        .glassSurface(cornerRadius: Metrics.cardRadius)
        .frame(maxWidth: 640)
        .padding(Metrics.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Leftovers and unused installers: the standard landing → results → review → Bin flow, in its own words
/// (`ApplicationsModel.leftoversStyle`).
private struct LeftoversTab: View {
    let flow: ModuleFlow

    var body: some View {
        ModuleFlowView(flow: flow)
            // The shared landing has no page header, so it starts below the section tabs.
            .padding(.top, flow.phase == .landing ? Metrics.stateInset : 0)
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
