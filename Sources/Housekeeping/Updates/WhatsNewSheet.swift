import AppKit
import HousekeepingCore
import SwiftUI

/// The "What's New" sheet, shown when an update is available or clicked from notifications.
struct WhatsNewSheet: View {
    let release: ReleaseInfo
    let onDownload: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: Metrics.inset) {
                ZStack {
                    Circle()
                        .fill(Palette.amber.opacity(0.2))
                        .frame(width: 72, height: 72)
                        .blur(radius: 16)
                    BrandMark(side: 48)
                }
                .padding(.top, Metrics.block)

                HStack(spacing: Metrics.compact) {
                    Text("What's New in HouseKeeper")
                        .font(TypeScale.title)
                        .accessibilityAddTraits(.isHeader)
                        .foregroundStyle(Palette.cream)
                    Text("v\(release.version)")
                        .font(TypeScale.captionStrong)
                        .foregroundStyle(Palette.onAccent)
                        .padding(.horizontal, Metrics.compact)
                        .padding(.vertical, Metrics.pair)
                        .background(Capsule().fill(Palette.amber))
                }

                if let date = release.published {
                    Text("Published \(date.formatted(date: .abbreviated, time: .omitted))")
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.tertiary)
                }
            }

            // Release Notes Card
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Metrics.control) {
                    Text("Release notes")
                        .font(TypeScale.headline)
                        .foregroundStyle(Palette.secondary)
                        .padding(.bottom, Metrics.pair)

                    ForEach(notesLines, id: \.self) { line in
                        HStack(alignment: .top, spacing: Metrics.control) {
                            Image(systemName: "sparkle")
                                .font(TypeScale.captionStrong)
                                .foregroundStyle(Palette.amber)
                                .padding(.top, Metrics.pair)
                                .accessibilityHidden(true)
                            Text(line)
                                .font(TypeScale.body)
                                .foregroundStyle(Palette.cream)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(Metrics.card)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: Metrics.cardRadius)
                .padding(.horizontal, Metrics.page)
                .padding(.vertical, Metrics.pair)
            }
            .frame(maxHeight: 240)

            // Bottom Actions
            HStack(spacing: Metrics.control) {
                Button("Later") {
                    onDismiss()
                }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button {
                    Haptic.beat()
                    onDownload()
                    onDismiss()
                } label: {
                    HStack(spacing: Metrics.inset) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("View release on GitHub")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Metrics.page)
            .padding(.top, Metrics.pair)
            .padding(.bottom, Metrics.block)
        }
        .frame(width: Metrics.sheetWidthWide)
        .background { SheetBackground() }
        .preferredColorScheme(.dark)
    }

    private var notesLines: [String] {
        let lines = release.notes.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if lines.isEmpty {
            return ["This release has no notes in the app. Open the release page to read about it."]
        }
        return lines
    }
}
