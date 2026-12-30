import Darwin
import HousekeepingCore
import SwiftUI

/// The product is called Housekeeper. The Swift package, targets, modules and type names keep the internal name
/// "Housekeeping", as do the bundle ID (app.housekeeping.mac), the helper (app.housekeeping.helper), the logger
/// subsystems and the data folder: changing those would lose settings, permissions and the helper's trust.
/// scripts/bundle.sh ships the `Housekeeping` product as the executable `Housekeeper`.
@main
struct HousekeepingApp: App {
    @State private var model: AppModel
    @MainActor static var launchInterval: BenchSignposts.Interval? = BenchSignposts.begin("app.launch")

    init() {
        _ = Self.launchInterval
        let model = AppModel()
        _model = State(initialValue: model)
        // Never materialise iCloud / File Provider placeholders from this process.
        _ = setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
                           IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        // Before the first window, so it never opens in the wrong appearance.
        AppAppearance.apply(model.settings.appearance)
        // SwiftPM executables launched outside a bundle need an explicit policy to get a Dock icon and menu bar.
        // M6 companion: no Dock icon when the user turned it off (only while the menu-bar icon is shown).
        NSApplication.shared.setActivationPolicy(CompanionModel.activationPolicy(for: model.settings))
    }

    var body: some Scene {
        WindowGroup("HouseKeeper", id: "main") {
            RootView()
                .environment(model)
                .ambientActivity(reduceMotion: model.settings.reduceMotion)
                .appAppearance(model.settings.appearance)
                .frame(minWidth: 980, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 720)
        .commands { AppCommands(model: model) } // M26 D10: Go ⌘1–⌘7, ⌃⌘S, ⌘⌫, ⌘Z

        Settings {
            SettingsView()
                .environment(model)
                .ambientActivity(reduceMotion: model.settings.reduceMotion)
                .appAppearance(model.settings.appearance)
        }

        MenuBarScene(model: model) // M6 companion
    }
}

/// Settings › Appearance, applied to the whole app at once: windows, sheets, alerts, menus and panels all inherit it.
/// The menu-bar companion pins its own window dark, which wins over this (`CompanionWindowReader`).
enum AppAppearance {
    @MainActor static func apply(_ preference: AppearancePreference) {
        let name: NSAppearance.Name? = switch override ?? preference {
        case .system: nil
        case .light: .aqua
        case .dark: .darkAqua
        }
        guard NSApplication.shared.appearance?.name != name else { return }
        NSApplication.shared.appearance = name.flatMap(NSAppearance.init(named:))
    }

    /// Development builds: `HK_APPEARANCE=light` or `dark` for screenshots.
    private static var override: AppearancePreference? {
#if HOUSEKEEPER_DEV
        ProcessInfo.processInfo.environment["HK_APPEARANCE"].flatMap(AppearancePreference.init(rawValue:))
#else
        nil
#endif
    }
}

private extension View {
    /// On both scenes, because either can be the only one open when the setting changes.
    func appAppearance(_ preference: AppearancePreference) -> some View {
        onChange(of: preference) { _, preference in AppAppearance.apply(preference) }
    }
}
