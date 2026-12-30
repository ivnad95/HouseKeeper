import HousekeepingCore
import SwiftUI

/// Everything the sidebar holds, from top to bottom.
enum SidebarTarget: Hashable, Identifiable {
    case search, home, module(ModuleID), utilities, history, settings
    case disk, bin, pin

    var id: Self { self }

    /// The magnifying column, with the modules in the order of their shortcuts (⌘1–⌘7).
    static let column: [SidebarTarget] = [.search, .home]
        + ModuleSection.allCases.flatMap(\.modules).map { .module($0) }
        + [.utilities, .history, .settings]

    var destination: ShellDestination? {
        switch self {
        case .home: .home
        case .module(let id): .module(id)
        case .utilities: .utilities
        case .history: .history
        case .settings: .settings
        case .search, .disk, .bin, .pin: nil
        }
    }

    init(_ destination: ShellDestination) {
        self = switch destination {
        case .home: .home
        case .module(let id): .module(id)
        case .utilities: .utilities
        case .history: .history
        case .settings: .settings
        }
    }

    var accent: Color {
        switch self {
        case .home, .utilities: Palette.freeAction
        case .module(let id): ModuleStyle.of(id).accent
        case .history: Palette.mint
        case .settings: Palette.turquoise
        case .search, .disk, .bin, .pin: Palette.accentCyan
        }
    }

    /// The module shortcuts (⌘1–⌘7) and the two commands that live in the sidebar.
    @MainActor var shortcut: (symbols: String, spoken: String)? {
        switch self {
        case .search: ("⌘K", "Command K")
        case .pin: ("⌃⌘S", "Control Command S")
        case .module(let id):
            AppCommands.modules.firstIndex(of: id).map { ("⌘\($0 + 1)", "Command \($0 + 1)") }
        default: nil
        }
    }
}

extension NavigationMode {
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .compact: "Compact"
        case .expanded: "Always open"
        }
    }

    /// The pin button and its menu item (⌃⌘S).
    var pinTitle: String { self == .expanded ? "Let Sidebar Retract" : "Keep Sidebar Open" }
}
