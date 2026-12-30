import HousekeepingCore
import SwiftUI

/// One reviewable item. Folders expand (lazily, read-only) down to their folders and files.
struct ItemRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.narrowReviewRows) private var narrow
    let flow: ModuleFlow
    let item: ScanItem
#if HOUSEKEEPER_DEV
    @State private var expanded = Autopilot.reviewExpand != nil
#else
    @State private var expanded = false
#endif

    var body: some View {
        let date = Format.date(item.lastUsed)
        let tier = flow.classification(for: item) // once per render: the chip, tooltip and spoken value share it
        VStack(alignment: .leading, spacing: 0) {
            ListRow(title: item.title, subtitle: subtitle, subtitleTail: narrow && !date.isEmpty ? date : nil,
                    value: Format.bytes(item.allocatedSize),
                    icon: .tile(item.isDirectory ? "folder" : "doc", IconTile.neutral), iconSize: 26,
                    titleTruncation: .middle,
                    classification: narrow ? tier : nil) {
                HStack(spacing: Metrics.inset) {
                    DisclosureChevron(expanded: $expanded, visible: item.isDirectory, label: item.title)
                    TriCheckbox(state: flow.isSelected(item) ? .all : .none, enabled: item.canTrash, label: item.title) {
                        flow.toggle(item)
                    }
                }
            } trailing: {
                if !narrow {
                    ClassificationChip(tier: tier, compact: true)
                        .help(CleaningTierClassifier.explanation(for: item, tier: tier))
                    Text(Format.date(item.lastUsed))
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.tertiary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(width: 84, alignment: .trailing)
                }
            }
            .onTapGesture { flow.toggle(item) }
            .contextMenu { menu }
            // One element per item; the checkbox and chevron become actions.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityValue(spokenValue(tier: tier))
            .accessibilityAddTraits(flow.isSelected(item) ? .isSelected : [])
            .accessibilityAction(.default) { flow.toggle(item) }
            .accessibilityAction(named: item.canTrash ? (flow.isSelected(item) ? "Deselect" : "Select") : "Locked") {
                flow.toggle(item)
            }
            .accessibilityAction(named: expanded ? "Collapse" : "Expand") {
                if item.isDirectory { expanded.toggle() }
            }
            .accessibilityAction(named: "Reveal in Finder") { model.reveal(item.url) }

            if let reason = flow.failureReason(for: item) {
                Label("Not moved: \(reason)", systemImage: "exclamationmark.triangle")
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 64) // under the title
                    .padding(.trailing, Metrics.inner)
                    .padding(.bottom, Metrics.compact)
                    .accessibilityHidden(true) // the row's value reads it
            }

            ProjectItemDetails(item: item, liveActivity: flow.pendingWork.activity(for: item))

            if expanded {
                ChildList(url: item.url, depth: 1)
            }
        }
    }

    /// M18: a noticeable shared part (APFS clones, other hard links) comes first: emptying the Trash frees less.
    private var sharedNote: String? {
        guard item.sharedSize >= 1 << 20, item.sharedSize * 20 >= item.allocatedSize else { return nil }
        return "\(Format.bytes(item.sharedSize)) shared"
    }

    private var subtitle: String {
        [sharedNote, item.detail ?? Format.path(item.url.path, roots: model.roots)].compactMap { $0 }
            .joined(separator: " · ")
    }

    private func spokenValue(tier: CleaningTier) -> String {
        var parts = [Format.bytes(item.allocatedSize)]
        if let sharedNote { parts.append("\(sharedNote) with other files, so emptying the \(TrashWording.name) frees less") }
        parts.append(item.canTrash ? (flow.isSelected(item) ? "selected" : "not selected") : "list only")
        parts.append(tier.title)
        if let reason = flow.failureReason(for: item) { parts.append("not moved: \(reason)") }
        if !Format.date(item.lastUsed).isEmpty { parts.append("last used \(Format.date(item.lastUsed))") }
        parts.append(item.detail ?? Format.path(item.url.path, roots: model.roots))
        parts += ProjectItemDetails.lines(item: item, roots: model.roots,
                                          liveActivity: flow.pendingWork.activity(for: item))
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private var menu: some View {
        Button("Reveal in Finder") { model.reveal(item.url) }
        Divider()
        Button("Ignore This Item") {
            model.addIgnoreRule(IgnoreRule(module: flow.module, target: .pathPrefix(item.url.path)))
        }
        Button("Protect This Item in All Modules") {
            model.protectLocation(item.url.path)
        }
        if let project = item.project, !project.isEmpty {
            Button("Protect This Project in All Modules") {
                let ext = (project as NSString).pathExtension.lowercased()
                model.protectLocation(["xcodeproj", "xcworkspace"].contains(ext)
                                      ? (project as NSString).deletingLastPathComponent : project)
            }
        }
        if let owner = item.ownerBundleID, let name = item.ownerName {
            Button("Ignore Everything from \(name)") {
                model.addIgnoreRule(IgnoreRule(module: flow.module, target: .itemID(owner)))
            }
        }
    }
}

struct DisclosureChevron: View {
    @Binding var expanded: Bool
    let visible: Bool
    let label: String
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        Button {
            Motion.perform(reduceMotion, Motion.quick) { expanded.toggle() }
        } label: {
            Image(systemName: "chevron.right")
                .font(TypeScale.glyph)
                .rotationEffect(.degrees(expanded ? 90 : 0))
                .frame(width: 24, height: 24) // hit target (M22 HT-2)
                .contentShape(Rectangle())
        }
        .buttonStyle(RowIconButtonStyle())
        .foregroundStyle(Palette.tertiary)
        .opacity(visible ? 1 : 0)
        .disabled(!visible)
        .accessibilityLabel(expanded ? "Collapse \(label)" : "Expand \(label)")
        .accessibilityHidden(!visible)
    }
}

/// Read-only listing of a folder's children with measured sizes, loaded on first expansion.
struct ChildList: View {
    let url: URL
    let depth: Int
    @State private var children: [ListedEntry]?

    var body: some View {
        Group {
            if let children {
                if children.isEmpty {
                    Text("Empty or unreadable folder")
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.tertiary)
                        .padding(.leading, indent + 44)
                        .padding(.vertical, Metrics.inset)
                } else {
                    ForEach(children, id: \.url) { child in ChildRow(entry: child, depth: depth) }
                }
            } else {
                // Placeholders while the folder is measured (read-only).
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        SkeletonRow(iconSize: 22, seed: index + depth, minHeight: 34)
                    }
                }
                .padding(.leading, indent + 24)
                .transition(.opacity)
            }
        }
        .task(id: url) {
#if HOUSEKEEPER_DEV
            guard Autopilot.reviewExpand != "skeleton" else { return } // screenshot hook: keep the placeholders
#endif
            let url = url
            children = await Task.detached { DirectoryListing.measuredChildren(of: url) }.value
        }
    }

    private var indent: CGFloat { CGFloat(depth) * 22 }
}

private struct ChildRow: View {
    let entry: ListedEntry
    let depth: Int
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ListRow(title: entry.name, value: Format.bytes(entry.allocatedSize),
                    icon: .tile(entry.isSymlink ? "arrow.turn.up.right" : entry.isDirectory ? "folder" : "doc", IconTile.neutral),
                    iconSize: 22, minHeight: 34, titleTruncation: .middle) {
                DisclosureChevron(expanded: $expanded, visible: entry.isDirectory && !entry.isSymlink, label: entry.name)
            } trailing: {
                EmptyView()
            }
            .padding(.leading, CGFloat(depth) * 24)
            .accessibilityElement(children: .combine)
            if expanded { ChildList(url: entry.url, depth: depth + 1) }
        }
    }
}
