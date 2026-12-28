import Darwin
import Foundation

/// Adds project context to File Explorer results without changing unrelated personal files.
enum ProjectAnnotations {
    private struct FolderInfo {
        var project: String?
        var protection: String?
    }

    static func annotate(_ report: ClutterReport, roots: Roots, work: WorkSignals) -> ClutterReport {
        var report = report
        var cache: [String: FolderInfo] = [:]
        let home = PathUtils.resolvePartially(roots.home.path)

        func info(_ folder: String) -> FolderInfo {
            if let cached = cache[folder] { return cached }
            var value = FolderInfo()
            let boundary = roots.isOverridden ? roots.root.path : "/"
            if folder != home && folder != boundary && folder != "/" {
                let parent = (folder as NSString).deletingLastPathComponent
                let inherited = parent == folder ? FolderInfo() : info(parent)
                value = inherited
                if ProjectProtection.isProjectFolder(folder) { value.project = folder }
                if ProjectProtection.hasMarker(in: folder) { value.protection = ProjectProtection.keepReason }
            } else if folder == home, ProjectProtection.hasMarker(in: folder) {
                value.protection = ProjectProtection.keepReason
            }
            cache[folder] = value
            return value
        }

        for c in report.result.categories.indices {
            for i in report.result.categories[c].items.indices {
                var item = report.result.categories[c].items[i]
                let path = item.url.path
                let folder = (path as NSString).deletingLastPathComponent
                var context = info(folder)
                if item.isDirectory {
                    if ProjectProtection.isProjectFolder(path) { context.project = path }
                    if ProjectProtection.hasMarker(in: path) { context.protection = ProjectProtection.keepReason }
                }
                if ProjectProtection.isKeepMarker(item.url.lastPathComponent) {
                    context.protection = ProjectProtection.keepReason
                }
                if item.project == nil, let project = context.project {
                    let logicalHome = PathUtils.normalize(roots.home.path)
                    if home != logicalHome, PathUtils.isInside(project, home) {
                        item.project = logicalHome + project.dropFirst(home.count)
                    } else {
                        item.project = project
                    }
                }
                if let project = context.project, item.rebuildHint == nil {
                    item.rebuildHint = rebuildHint(for: path, project: project)
                }
                if let activity = work.activity(for: path) {
                    item.activityReason = activity
                    item.selected = false
                    item.risk = .review
                }
                if let protection = context.protection {
                    item.canTrash = false
                    item.selected = false
                    item.risk = .review
                    item.detail = "Protected: \(protection)"
                }
                report.result.categories[c].items[i] = item
            }
        }
        return report
    }

    /// Only generated artefacts get a rebuild hint; source files and personal documents can't necessarily be rebuilt.
    static func rebuildHint(for path: String, project: String) -> String? {
        guard PathUtils.isStrictlyInside(path, project, caseInsensitive: true) else { return nil }
        let relative = path.dropFirst(project.count).split(separator: "/").map(String.init)
        guard let first = relative.first else { return nil }
        if first == "DerivedData" { return "Xcode rebuilds on next build" }
        let kinds = CleanupSources.dependencyKinds.filter { $0.folder == first }
        var entries: [String]?
        for kind in kinds {
            let matches = kind.needs.allSatisfy { group in
                group.contains { name in
                    if name.hasPrefix("*") {
                        if entries == nil {
                            entries = ((try? DirectoryListing.list(URL(fileURLWithPath: PathUtils.resolvePartially(project))).get()) ?? [])
                                .map(\.name)
                        }
                        return CleanupSources.hasAny(of: [name], in: entries ?? [])
                    }
                    return PathUtils.lstatError(PathUtils.join(project, name)) == 0
                }
            }
            if matches {
                if relative.count == 1 { return kind.rebuildHint }
                return "Part of \(first), which \(kind.rebuildHint.prefix(1).lowercased() + kind.rebuildHint.dropFirst())"
            }
        }
        return nil
    }
}
