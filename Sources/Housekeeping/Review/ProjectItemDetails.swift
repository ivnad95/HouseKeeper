import HousekeepingCore
import SwiftUI

/// Project context shown beneath a review or File Explorer row.
struct ProjectItemDetails: View {
    @Environment(AppModel.self) private var model
    let item: ScanItem
    var liveActivity: String?

    static func lines(item: ScanItem, roots: Roots, liveActivity: String?) -> [String] {
        var lines: [String] = []
        if let project = item.project, !project.isEmpty {
            let folder = projectFolder(project)
            lines.append("Project: \(Format.path(folder, roots: roots))")
        }
        if let hint = item.rebuildHint, !hint.isEmpty { lines.append(hint) }
        if let activity = liveActivity ?? item.activityReason, !activity.isEmpty {
            lines.append("Active work: \(activity)")
        }
        return lines
    }

    private static func projectFolder(_ project: String) -> String {
        let ext = (project as NSString).pathExtension.lowercased()
        return ["xcodeproj", "xcworkspace"].contains(ext) ? (project as NSString).deletingLastPathComponent : project
    }

    var body: some View {
        let lines = Self.lines(item: item, roots: model.roots, liveActivity: liveActivity)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Metrics.pair) {
                if let project = item.project, !project.isEmpty {
                    Text("Project: \(Format.path(Self.projectFolder(project), roots: model.roots))")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(project)
                }
                if let hint = item.rebuildHint, !hint.isEmpty {
                    Text(hint).fixedSize(horizontal: false, vertical: true)
                }
                if let activity = liveActivity ?? item.activityReason, !activity.isEmpty {
                    Label("Active work: \(activity)", systemImage: "clock")
                        .foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(TypeScale.caption)
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 44)
            .padding(.trailing, Metrics.control)
            .padding(.bottom, Metrics.compact)
            .accessibilityHidden(true)
        }
    }
}
