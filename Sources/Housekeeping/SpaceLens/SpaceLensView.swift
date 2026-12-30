import HousekeepingCore
import SwiftUI

/// Space Lens root: routes the phase to its screen and owns the review sheet.
struct SpaceLensView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.reduceMotionEffective) private var reduceMotion
    @Bindable var model: SpaceLensModel

    var body: some View {
        ZStack {
            switch model.phase {
            case .landing: SpaceLandingView(model: model).transition(.blurFade)
            case .scanning: SpaceScanningView(model: model).transition(.blurFade)
            case .map: SpaceMapScreen(model: model).transition(.blurFade)
            case .acting: SpaceActingView(model: model).transition(.blurFade)
            case .summary: SpaceSummaryView(model: model).transition(.blurFade)
            }
        }
        .motionAnimation(Motion.screen, value: model.phase)
        .sheet(isPresented: $model.isReviewing) {
            SpaceReviewSheet(model: model)
        }
        .onAppear {
            // Sidebar badge: the size of what the last map holds (kept while a new scan runs).
            let host = app
            model.onTreeChange = { [weak host] tree in host?.moduleBadges[.spaceLens] = BadgeText.bytes(tree.root.size) }
        }
    }
}

/// Space Lens colours: folders in cool tones, files in pale ice, grouped items neutral.
enum LensColors {
    static let accent = Palette.lagoon
    static let folderHues: [Color] = [
        Color(ColourToken(0x5FC3D6, light: 0x0E627A)), Color(ColourToken(0x7FD1B9, light: 0x1B6B53)),
        Color(ColourToken(0x7AA7E0, light: 0x2A5A9A)), Color(ColourToken(0x4FB3A6, light: 0x0F665C)),
        Color(ColourToken(0x93B7E6, light: 0x3C5F92)), Color(ColourToken(0x66CBB0, light: 0x14694F)),
    ]
    /// The map's fifth tone, between lagoon and pool.
    static let slate = Color(ColourToken(0x569DAA, light: 0x235F6C))
    /// Files are the pale ice tone: the folders keep the saturated mid-tones, so a file tile still reads as a
    /// leaf rather than a folder, without the warm gold the identity doesn't use.
    static let file = Palette.scanHighlight
    static let neutral = Palette.cream

    /// Protected tiles keep their colour (a lock badge marks them) so the map stays readable.
    static func fill(for node: SpaceNode, index: Int) -> Color {
        if node.status != .complete { return Palette.warning }
        switch node.kind {
        case .smallerFiles: return neutral
        case .file: return file
        case .directory: return folderHues[index % folderHues.count]
        }
    }

    static func symbol(for node: SpaceNode) -> String {
        switch node.kind {
        case .directory:
            if node.status == .unreadable { return "folder.badge.questionmark" }
            return node.name.hasSuffix(".app") ? "app" : "folder"
        case .file: return "doc"
        case .smallerFiles: return "square.stack.3d.up"
        }
    }
}

extension SpaceNode {
    /// "Smaller files" nodes show their count.
    var displayName: String {
        guard kind == .smallerFiles else { return name }
        return fileCount == 1 ? "1 small file" : "\(fileCount.formatted()) small files"
    }

    var kindLabel: String {
        switch kind {
        case .directory: "folder"
        case .file: "file"
        case .smallerFiles: "group of small files"
        }
    }
}
