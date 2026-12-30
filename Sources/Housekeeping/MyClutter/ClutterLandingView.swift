import HousekeepingCore
import SwiftUI

/// The redesigned landing with the folder to look in (one glass menu) above Start Scan.
struct ClutterLandingView: View {
    let model: ClutterModel
    let flow: ModuleFlow

    var body: some View {
        let style = ModuleStyle.of(.myClutter)
        ScrollView {
            ModuleLanding(style: style, pills: ModuleStyle.pills(of: .myClutter)) {
                target(accent: style.accent)
                LandingScanButton { flow.startScan() }
            }
        }
    }

    /// "Look in <folder>" as one glass menu: Home, the chosen folder, or Choose Folder…
    private func target(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: Metrics.control) {
            Menu {
                Toggle(isOn: Binding(get: { model.isHomeTarget }, set: { if $0 { model.useHome() } })) {
                    Label("Home Folder", systemImage: "house")
                }
                if !model.isHomeTarget {
                    Toggle(isOn: .constant(true)) { Label(model.targetDisplay, systemImage: "folder") }
                }
                Divider()
                Button("Choose Folder…") { model.chooseTarget() }
            } label: {
                Label {
                    Text("Look in ").foregroundStyle(Palette.secondary)
                        + Text(model.targetDisplay).fontWeight(.semibold)
                        + Text("  \(Image(systemName: "chevron.up.chevron.down"))").font(TypeScale.fine).foregroundStyle(Palette.tertiary)
                } icon: {
                    Image(systemName: model.isHomeTarget ? "house" : "folder").foregroundStyle(accent)
                }
                .lineLimit(1)
                .truncationMode(.middle)
            }
            .menuStyle(.button)
            .buttonStyle(SecondaryButtonStyle())
            .fixedSize()
            .frame(maxWidth: 560, alignment: .leading)
            .help("Choose the folder File Explorer scans")
            .accessibilityLabel("Folder to scan")
            .accessibilityValue(model.targetDisplay)
            .accessibilityHint("Opens a menu to use your Home folder or choose another folder")
            LandingPromise(text: "Read-only scan. Review files before moving anything.")
            if let error = model.targetError {
                ErrorStateView(title: "That folder can't be used", message: error, inline: true)
                    .transition(.blurFade)
            }
        }
        .motionAnimation(Motion.spring, value: model.isHomeTarget)
        .motionAnimation(Motion.spring, value: model.targetError)
    }
}
