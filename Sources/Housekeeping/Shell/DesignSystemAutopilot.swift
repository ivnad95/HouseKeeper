#if HOUSEKEEPER_DEV
import HousekeepingCore
import SwiftUI

/// Development-only catalogue of shared components: `HK_AUTOPILOT=design-system`, `design-system:states` or
/// `design-system:light` (surfaces, controls and beams on every section's light).
struct DesignSystemGallery: View {
    @Environment(AppModel.self) private var model
    @GlassRendering private var rendering
    @State private var filter = true
    @State private var otherFilter = false

    static var page: String? {
        guard let step = ProcessInfo.processInfo.environment["HK_AUTOPILOT"] else { return nil }
        if step == "design-system" { return "components" }
        if step == "design-system:states" { return "states" }
        if step == "design-system:light" { return "light" }
        return nil
    }

    let page: String

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.section) {
            HStack(alignment: .firstTextBaseline) {
                Text("Housekeeper Design System").font(TypeScale.page)
                Spacer()
                Text(mode).font(TypeScale.label).foregroundStyle(Palette.textSecondary)
            }
            switch page {
            case "states": states
            case "light": light
            default: components
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metrics.page)
        .padding(.top, 36)
        .padding(.bottom, Metrics.block)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassBackdrop(accent: Palette.freeAction, atmosphere: .home))
        .foregroundStyle(Palette.textPrimary)
    }

    private var mode: String {
        switch rendering {
        case .liquid: "Liquid Glass"
        case .fallback: "macOS 14–25 fallback"
        case .opaque: "Reduce Transparency"
        case .highContrast: "Increase Contrast"
        }
    }

    private var components: some View {
        VStack(alignment: .leading, spacing: Metrics.section) {
            section("Colour and typography") {
                HStack(spacing: Metrics.inner) {
                    swatch("Action", Palette.freeAction)
                    swatch("Recommended", Palette.classificationRecommended)
                    swatch("Review", Palette.classificationReview)
                    swatch("Protected", Palette.classificationProtected)
                    swatch("Critical", Palette.critical)
                    Spacer()
                    VStack(alignment: .trailing, spacing: Metrics.pair) {
                        Text("450.5 MB").font(TypeScale.statValue).monospacedDigit()
                        Text("Primary and secondary text").font(TypeScale.body).foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            section("Buttons and chips") {
                HStack(spacing: Metrics.control) {
                    Button("Review Items") {}.buttonStyle(PrimaryButtonStyle())
                    Button("Cancel") {}.buttonStyle(SecondaryButtonStyle())
                    Button("Empty \(TrashWording.name)") {}.buttonStyle(DestructiveButtonStyle())
                    Button("Scan Again") {}.buttonStyle(LinkButtonStyle())
                    Button("Unavailable") {}.buttonStyle(PrimaryButtonStyle()).disabled(true)
                }
                HStack(spacing: Metrics.compact) {
                    Chip(text: "3 items", symbol: "doc.on.doc")
                    StatusChip(need: .fullDiskAccess)
                    Badge(text: "2.1 GB", tint: Palette.mint)
                    Toggle("Large files", isOn: $filter).toggleStyle(FilterChipStyle())
                    Toggle("Duplicates", isOn: $otherFilter).toggleStyle(FilterChipStyle())
                    Button("Any size") {}.buttonStyle(QuietChipStyle(active: false, showsDisclosure: true))
                }
            }
            section("Classification") {
                HStack(alignment: .top, spacing: Metrics.inner) {
                    ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                        VStack(alignment: .leading, spacing: Metrics.compact) {
                            ClassificationChip(tier: CleaningTierClassifier.tier(for: sample))
                            Text(sample.title).font(TypeScale.bodyEmphasis)
                            Text(CleaningTierClassifier.tier(for: sample).explanation)
                                .font(TypeScale.caption).foregroundStyle(Palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(Metrics.inner)
                        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                        .insetSurface()
                    }
                }
            }
            HStack(alignment: .top, spacing: Metrics.section) {
                CompanionCard {
                    CompanionCardHeader(symbol: "internaldrive", tint: Palette.freeAction, title: "Menu bar card",
                                        subtitle: "Shared opaque companion surface") { Badge(text: "3") }
                }
                CompanionCard(glow: Palette.pool, liquid: true) {
                    CompanionCardHeader(symbol: "sparkles", tint: Palette.pool, title: "Glass card",
                                        subtitle: "Shared glass surface") { EmptyView() }
                }
            }
        }
    }

    private static let atmospheres: [(String, WorkspaceAtmosphere)] =
        [("Home", .home), ("Utilities", .utilities), ("History", .history), ("Settings", .settings)]
        + ModuleID.allCases.map { (ModuleStyle.of($0).title, .of($0)) }

    /// Text sits on the bare backdrop on the left and on a card on the right.
    private var light: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: Metrics.inner), count: 3), spacing: Metrics.inner) {
            ForEach(Self.atmospheres, id: \.0) { name, atmosphere in
                HStack(spacing: Metrics.inner) {
                    VStack(alignment: .leading) {
                        Text(name).font(TypeScale.headline)
                        Text("On the light").font(TypeScale.caption).foregroundStyle(Palette.tertiary)
                    }
                    Spacer()
                    Button("Open") {}.buttonStyle(SecondaryButtonStyle(compact: true))
                        .padding(Metrics.control)
                        .glassSurface(cornerRadius: Metrics.panelRadius)
                        .scanBeam(active: name == "Home" || name == "History", cornerRadius: Metrics.panelRadius, tint: Palette.pool)
                }
                .padding(Metrics.inner)
                .frame(height: 116)
                .background(AuroraBackdrop(atmosphere: atmosphere).clipShape(.rect(cornerRadius: 18)))
            }
        }
    }

    private var states: some View {
        VStack(spacing: Metrics.section) {
            HStack(alignment: .top, spacing: Metrics.section) {
                ModuleEmptyState(symbol: "tray", tint: Palette.mint, title: "Nothing to review", count: "0 items",
                                 message: "Housekeeper found no items in this category.", actionTitle: "Scan Again",
                                 action: {})
                    .frame(height: 260)
                    .glassSurface()
                ErrorStateView(title: "Couldn't read this folder",
                               message: "Check that the folder is available, then try again.", retry: {})
                    .frame(height: 260)
                    .glassSurface()
            }
            LoadingStateView(title: "Still measuring", message: "Results appear as each category finishes.",
                             rows: 2, progress: 0.4, cancel: {})
                .glassSurface()
            ErrorStateView(title: "Couldn't empty the \(TrashWording.name)",
                           message: "Some items are still in use. Close the apps using them and try again.",
                           inline: true, retry: {})
        }
    }

    private var samples: [ScanItem] {
        [
            sample("Browser cache", "userCaches", .safe, true),
            sample("Mail downloads", "mailDownloads", .review, true),
            sample("Package caches", "packageCaches", .review, true),
            sample("System data", "documentVersions", .review, false),
        ]
    }

    private func sample(_ title: String, _ category: String, _ risk: Risk, _ canTrash: Bool) -> ScanItem {
        let root = model.roots.home("Library/Caches")
        return ScanItem(url: root.appendingPathComponent(title), allowedRoot: root, title: title,
                        allocatedSize: 0, logicalSize: 0, category: category, risk: risk,
                        isDirectory: true, canTrash: canTrash)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metrics.inner) {
            SectionCaption(title)
            content()
        }
        .padding(Metrics.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface()
    }

    private func swatch(_ name: String, _ colour: Color) -> some View {
        HStack(spacing: Metrics.inset) {
            Circle().fill(colour).frame(width: 16, height: 16)
            Text(name).font(TypeScale.caption)
        }
    }
}
#endif
