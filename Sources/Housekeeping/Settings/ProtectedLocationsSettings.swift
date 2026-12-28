import AppKit
import HousekeepingCore
import SwiftUI

struct ProtectedLocationsSettings: View {
    @Environment(AppModel.self) private var model
    @State private var showBuiltIn = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            SettingsCard("Your protected locations",
                         footer: "Applies to every module. HouseKeeper won't move these files or folders, anything inside them, or a folder that contains them. Removing a location here allows it to appear in future scans.") {
                if model.settings.protectedLocations.isEmpty {
                    Text("No protected locations added. Add a project or file to keep it safe across all modules.")
                        .font(TypeScale.body).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(model.settings.protectedLocations, id: \.self) { path in
                    HStack {
                        Label(Format.path(path, roots: model.roots), systemImage: "lock.shield")
                            .font(TypeScale.body).lineLimit(1).truncationMode(.middle)
                            .help(path)
                        Spacer()
                        Button {
                            model.updateSettings { $0.protectedLocations.removeAll { $0 == path } }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Stop protecting \(Format.path(path, roots: model.roots))")
                    }
                }
                Button("Protect File or Folder…", action: add).buttonStyle(SecondaryButtonStyle())
            }

            SettingsCard("Built-in protection",
                         footer: "To keep a project or a folder inside it, create a file named .housekeeper-keep or DO_NOT_DELETE in that folder. Dependency and build folders containing Git repositories are also kept.") {
                DisclosureGroup("Locations HouseKeeper always protects", isExpanded: $showBuiltIn) {
                    VStack(alignment: .leading, spacing: Metrics.compact) {
                        ForEach(PathGuard(roots: model.roots).protectedLocationNames, id: \.self) { name in
                            Label(name, systemImage: "lock.fill")
                                .font(TypeScale.body).foregroundStyle(Palette.secondary)
                        }
                        Label("Photos libraries (*.photoslibrary)", systemImage: "lock.fill")
                            .font(TypeScale.body).foregroundStyle(Palette.secondary)
                    }
                    .padding(.top, Metrics.compact)
                }
                Text("Active projects are left in place while a terminal or developer tool is working in them, or when an editor opened them in the last seven days.")
                    .font(TypeScale.caption).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, Metrics.gap)
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Protect"
        panel.directoryURL = model.roots.home
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { model.protectLocation(url.path) }
    }
}
